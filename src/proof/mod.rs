mod gate;
mod report;
mod run;

pub use gate::gate;
pub use report::{report, table, table_of};
pub use run::{Repo, of_branch, run};

use crate::clock::now;
use crate::db::{count, id64, logw, rows, s, source_id, strings};
use rusqlite::{Connection, params};
use serde_json::Value;

const MAX_CLAIM: usize = 200;
const MIN_QUOTE: usize = 8;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Kind {
    Merge,
    Live,
    Eyes,
}

impl Kind {
    fn name(self) -> &'static str {
        match self {
            Kind::Merge => "merge",
            Kind::Live => "live",
            Kind::Eyes => "eyes",
        }
    }
}

pub struct NewCheck {
    pub claim: String,
    pub kind: Kind,
    pub command: String,
    pub picture: Option<String>,
    pub place: String,
    pub step: Option<String>,
}

pub fn session() -> String {
    ["BACKTRAIL_SESSION", "CLAUDE_CODE_SESSION_ID"]
        .iter()
        .find_map(|key| std::env::var(key).ok())
        .unwrap_or_default()
}

pub fn add(c: &Connection, new: &NewCheck) -> anyhow::Result<String> {
    let claim = new.claim.trim();
    if claim.is_empty() || claim.chars().count() > MAX_CLAIM {
        anyhow::bail!("--claim must be 1..{MAX_CLAIM} characters");
    }
    if new.kind == Kind::Eyes && new.place.trim().is_empty() {
        anyhow::bail!("--eyes needs the place to look and what a good result is");
    }
    if new.kind != Kind::Eyes && new.command.trim().is_empty() {
        anyhow::bail!("--run needs a command");
    }
    if crate::ingest::redact(&new.command) != new.command {
        anyhow::bail!(
            "the command holds a secret; read it from the environment or the keychain instead"
        );
    }
    if let Some(step) = &new.step
        && count(
            c,
            "SELECT COUNT(*) FROM claims WHERE id=?1 AND type='step'",
            &[step],
        ) == 0
    {
        anyhow::bail!("no such step: {step}");
    }
    let place = if new.kind == Kind::Merge {
        Some(run::Repo::here()?)
    } else {
        run::Repo::here().ok()
    };
    let id = format!("k-{}", id64(&format!("{claim}{}{}", new.command, now())));
    c.execute(
        "INSERT INTO checks(id,claim,kind,command,picture,place,step,repo,branch,session,created,folder)
         VALUES(?1,?2,?3,?4,?5,?6,?7,?8,?9,?10,?11,?12)",
        params![
            id,
            claim,
            new.kind.name(),
            new.command,
            new.picture,
            new.place,
            new.step,
            place.as_ref().map(|r| r.name.clone()),
            place.as_ref().map(|r| r.branch.clone()),
            session(),
            now(),
            std::env::current_dir()?.to_string_lossy()
        ],
    )?;
    logw(c, "agent", "check-add", &id, claim);
    if let Some(step) = &new.step {
        settle(c, step);
    }
    Ok(id)
}

pub fn drop_check(c: &Connection, id: &str, reason: &str) -> anyhow::Result<bool> {
    if reason.trim().is_empty() {
        anyhow::bail!("--reason is required");
    }
    let step = step_of(c, id);
    let n = c.execute(
        "UPDATE checks SET dropped=?2 WHERE id=?1 AND dropped IS NULL",
        params![id, reason],
    )?;
    if n == 1 {
        logw(c, "agent", "check-drop", id, reason);
        logw(
            c,
            "proof",
            "taken-back",
            id,
            &format!("{} {reason}", session()),
        );
        if let Some(step) = step {
            settle(c, &step);
        }
    }
    Ok(n == 1)
}

fn step_of(c: &Connection, check: &str) -> Option<String> {
    strings(
        c,
        "SELECT step FROM checks WHERE id=?1 AND step IS NOT NULL",
        &[&check],
    )
    .into_iter()
    .next()
}

pub fn label(c: &Connection, step: &str) -> String {
    strings(c, "SELECT label FROM step_stat WHERE id=?1", &[&step])
        .into_iter()
        .next()
        .unwrap_or_default()
}

fn of_step(c: &Connection, step: &str) -> Vec<Value> {
    rows(
        c,
        "SELECT * FROM check_stat WHERE step=?1 ORDER BY created, id",
        &[&step],
    )
}

pub fn attach(c: &Connection, item: &mut Value) {
    let found = of_step(c, s(item, "id"));
    if !found.is_empty() {
        item["checks"] = Value::from(found);
    }
}

pub fn missing(c: &Connection, step: &str) -> String {
    let checks = of_step(c, step);
    if checks.is_empty() {
        return "it has no check; state one with `bt prove add --step`".into();
    }
    if !checks.iter().any(|k| s(k, "kind") != "merge") {
        return "no check looks at the running program; add one with --live or --eyes".into();
    }
    let left: Vec<String> = checks
        .iter()
        .filter(|k| s(k, "state") != "passed")
        .map(|k| format!("{} ({})", s(k, "claim"), s(k, "state")))
        .collect();
    if left.is_empty() {
        "a live check is older than the last merge check; run it again".into()
    } else {
        format!("not proven: {}", left.join("; "))
    }
}

pub fn settle(c: &Connection, step: &str) {
    let label = label(c, step);
    let passed = label == "proven";
    let sql = if passed {
        "UPDATE claims SET state='done', done_by='proof', stale=NULL, updated=?2,
                answer=(SELECT group_concat(claim,'; ') FROM check_stat WHERE step=?1)
         WHERE id=?1 AND type='step' AND NOT (state='done' AND done_by IN ('proof','owner'))
           AND state NOT IN ('superseded','rejected','parked')"
    } else {
        "UPDATE claims SET state='open', done_by=NULL, answer=NULL, updated=?2
         WHERE id=?1 AND type='step' AND state IN ('done','looks_done')
           AND (SELECT label FROM step_stat WHERE id=?1) IN ('open','eyes')"
    };
    if c.execute(sql, params![step, now()]).unwrap_or(0) == 1 {
        let action = if passed { "done" } else { "reopen" };
        let why = if passed {
            "every check passed".into()
        } else {
            missing(c, step)
        };
        logw(c, "proof", action, step, &why);
    }
}

fn waits_for_user(c: &Connection, id: &str) -> bool {
    count(
        c,
        "SELECT COUNT(*) FROM checks WHERE id=?1 AND kind='eyes' AND dropped IS NULL",
        &[&id],
    ) > 0
}

fn owner_word(c: &Connection, id: &str, verdict: Verdict, words: &str) -> bool {
    let kept = c
        .execute(
            "INSERT INTO proofs(check_id,clean,exit,output,owner,session,ts) VALUES(?1,1,?2,?3,1,?4,?5)",
            params![id, i64::from(verdict == Verdict::Broken), words, session(), now()],
        )
        .is_ok();
    if let Some(step) = step_of(c, id) {
        settle(c, &step);
    }
    kept
}

pub fn ask_again(c: &Connection, id: &str, reason: &str) -> anyhow::Result<bool> {
    if reason.trim().is_empty() {
        anyhow::bail!("--reason is required: what changed since the user looked");
    }
    let n = c.execute(
        "UPDATE checks SET asked=(SELECT MAX(id) FROM proofs WHERE check_id=?1)
         WHERE id=?1 AND id IN (SELECT id FROM check_stat WHERE kind='eyes' AND state='failed')",
        params![id],
    )?;
    if n == 1 {
        logw(c, "agent", "ask-again", id, reason);
        if let Some(step) = step_of(c, id) {
            settle(c, &step);
        }
    }
    Ok(n == 1)
}

pub fn clicked(c: &Connection, id: &str, verdict: Verdict) -> bool {
    let words = if verdict == Verdict::Works {
        "clicked: it works"
    } else {
        "clicked: it does not work"
    };
    let ok = waits_for_user(c, id) && owner_word(c, id, verdict, words);
    if ok {
        logw(c, "owner", "seen", id, words);
    }
    ok
}

pub fn picture(c: &Connection, proof: i64) -> Option<Vec<u8>> {
    let path = strings(
        c,
        "SELECT picture FROM proofs WHERE id=?1 AND picture IS NOT NULL",
        &[&proof],
    )
    .into_iter()
    .next()?;
    std::fs::read(path).ok()
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Verdict {
    Works,
    Broken,
}

pub fn seen(
    c: &Connection,
    id: &str,
    source: &str,
    quote: &str,
    verdict: Verdict,
) -> anyhow::Result<()> {
    if !waits_for_user(c, id) {
        anyhow::bail!("{id} is not a check that waits for the user");
    }
    let since = strings(c, "SELECT created FROM checks WHERE id=?1", &[&id]);
    owner_said(c, source, quote, since.first().map_or("", String::as_str))?;
    if owner_word(c, id, verdict, quote.trim()) {
        logw(
            c,
            "owner",
            "seen",
            id,
            &format!("{source}: {}", quote.trim()),
        );
    }
    Ok(())
}

pub fn owner_said(c: &Connection, source: &str, quote: &str, since: &str) -> anyhow::Result<()> {
    if quote.trim().chars().count() < MIN_QUOTE {
        anyhow::bail!("--quote needs at least {MIN_QUOTE} characters of what the user wrote");
    }
    let Some(sid) = source_id(c, source) else {
        anyhow::bail!("no such source: {source}; run `bt ingest` first");
    };
    let Some(passage) = crate::db::find_quote(c, sid, quote) else {
        anyhow::bail!("quote not found in {source}");
    };
    if crate::kg::said_by::speaker(c, passage.chunk_id, quote) != "owner" {
        anyhow::bail!("the user did not write that line");
    }
    if passage.ts.as_deref().unwrap_or("") <= since {
        anyhow::bail!("the user wrote that before this was filed, so it says nothing about it");
    }
    Ok(())
}
