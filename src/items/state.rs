use super::{MAX_BODY, clip, update};
use crate::clock::now;
use crate::db::{logw, rows, thread_exists};
use rusqlite::{Connection, params};

pub fn tick(c: &Connection, id: &str) -> bool {
    let ok = update(
        c,
        "UPDATE claims SET state=CASE WHEN state='done' AND done_by='owner' THEN 'open' ELSE 'done' END, done_by='owner', updated=?2
         WHERE id=?1 AND type='step'",
        &[&id, &now()],
    );
    if ok {
        logw(c, "owner", "tick", id, "");
    }
    ok
}

pub fn toggle_doing(c: &Connection, id: &str) -> bool {
    let ok = update(
        c,
        "UPDATE claims SET state=CASE state WHEN 'doing' THEN 'open' ELSE 'doing' END, updated=?2
         WHERE id=?1 AND type='step' AND state IN ('open','doing')",
        &[&id, &now()],
    );
    if ok {
        logw(c, "owner", "doing", id, "");
    }
    ok
}

pub fn not_yet(c: &Connection, id: &str) -> bool {
    let ok = update(
        c,
        "UPDATE claims SET state='open', done_by=NULL, answer=NULL, updated=?2 WHERE id=?1 AND state IN ('looks_done','done')",
        &[&id, &now()],
    );
    if ok {
        logw(c, "owner", "not-yet", id, "dismissed said-done");
    }
    ok
}

pub fn still_wanted(c: &Connection, id: &str) -> bool {
    let open = crate::db::count(
        c,
        "SELECT COUNT(*) FROM claims WHERE id=?1 AND type='step' AND state IN ('open','doing')",
        &[&id],
    ) > 0;
    if open {
        logw(c, "owner", "still-wanted", id, "");
    }
    open
}

pub fn answer(c: &Connection, id: &str, text: &str) -> anyhow::Result<bool> {
    if text.is_empty() || text.chars().count() > MAX_BODY {
        anyhow::bail!("answer must be 1..320 chars");
    }
    let ok = update(
        c,
        "UPDATE claims SET state='answered', answer=?2, updated=?3 WHERE id=?1 AND type='question'",
        &[&id, &text, &now()],
    );
    if ok {
        logw(c, "owner", "answer", id, text);
    }
    Ok(ok)
}

pub fn reply(c: &Connection, id: &str, text: &str) -> anyhow::Result<bool> {
    let text = clip(text, 600);
    if text.trim().is_empty() {
        anyhow::bail!("--text is required");
    }
    let ok = update(
        c,
        "UPDATE claims SET state='answered', answer=?2, done_by='claude', updated=?3
         WHERE id=?1 AND type='question' AND origin='owner' AND state='open'",
        &[&id, &text, &now()],
    );
    if ok {
        logw(c, "claude", "reply", id, &text);
    }
    Ok(ok)
}

pub fn move_to(c: &Connection, id: &str, thread: &str) -> bool {
    if !thread_exists(c, thread) {
        return false;
    }
    let from: String = c
        .query_row(
            "SELECT ifnull(thread,'') FROM claims WHERE id=?1",
            params![id],
            |r| r.get(0),
        )
        .unwrap_or_default();
    let ok = update(
        c,
        "UPDATE claims SET thread=?2, updated=?3 WHERE id=?1 AND type IN ('decision','step','question','turn')",
        &[&id, &thread, &now()],
    );
    if ok {
        c.execute(
            "UPDATE sources SET thread=?2 WHERE kind='owner' AND id=(SELECT source_id FROM claims WHERE id=?1)",
            params![id, thread],
        )
        .ok();
        crate::kg::entities::move_claim(c, id, &from);
        logw(c, "owner", "move", id, thread);
    }
    ok
}

pub fn rehome(c: &Connection) -> usize {
    let moves = rows(
        c,
        "SELECT c.id, c.thread AS source, min(e.name) AS target
         FROM claims c
         JOIN threads cur ON cur.name=c.thread
         JOIN claim_about a ON a.claim_id=c.id
         JOIN entities e ON e.id=a.entity_id AND e.kind='project'
         JOIN threads t ON t.name=e.name
         WHERE c.type IN ('decision','step','question','turn')
           AND c.state NOT IN ('superseded','rejected')
           AND ifnull(cur.kind,'') IN ('','discussion','idea')
           AND c.id NOT IN (SELECT target FROM log WHERE action IN ('move','rehome'))
         GROUP BY c.id
         HAVING count(DISTINCT e.id)=1",
        &[],
    );
    for m in &moves {
        let (id, target) = (
            m["id"].as_str().unwrap_or(""),
            m["target"].as_str().unwrap_or(""),
        );
        c.execute(
            "UPDATE claims SET thread=?2, updated=?3 WHERE id=?1",
            params![id, target, now()],
        )
        .expect("write to database");
        crate::kg::entities::move_claim(c, id, m["source"].as_str().unwrap_or(""));
        logw(c, "derive", "rehome", id, target);
    }
    moves.len()
}

pub fn supersede(c: &Connection, id: &str, reason: &str) -> bool {
    let reason = clip(reason, 200);
    let why = if reason.trim().is_empty() {
        "marked replaced in the app"
    } else {
        reason.trim()
    };
    let ok = update(
        c,
        "UPDATE claims SET stale=?2, updated=?3 WHERE id=?1 AND type='decision' AND state='settled'",
        &[&id, &format!("superseded|{why}"), &now()],
    );
    if ok {
        logw(c, "owner", "supersede", id, &reason);
    }
    ok
}

pub fn done(c: &Connection, id: &str) -> anyhow::Result<bool> {
    match crate::proof::label(c, id).as_str() {
        "" => Ok(false),
        "proven" => {
            crate::proof::settle(c, id);
            Ok(true)
        }
        "confirmed" | "quoted" => Ok(true),
        _ => anyhow::bail!("{}", crate::proof::missing(c, id)),
    }
}

pub fn quoted(c: &Connection, id: &str, source: &str, quote: &str) -> anyhow::Result<bool> {
    let since = crate::db::strings(
        c,
        "SELECT min(n.created, ifnull(h.ts,n.created)) FROM claims n LEFT JOIN chunks h ON h.id=n.chunk_id WHERE n.id=?1",
        &[&id],
    );
    crate::proof::owner_said(c, source, quote, since.first().map_or("", String::as_str))?;
    let ok = update(
        c,
        "UPDATE claims SET state='done', done_by='quote', answer=?2, stale=NULL, updated=?3 WHERE id=?1 AND type='step'",
        &[&id, &quote.trim(), &now()],
    );
    if ok {
        logw(
            c,
            "owner",
            "done",
            id,
            &format!("{source}: {}", quote.trim()),
        );
        logw(
            c,
            "proof",
            "quoted",
            id,
            &format!("{} {}", crate::proof::session(), quote.trim()),
        );
    }
    Ok(ok)
}

pub fn said_done(c: &Connection, id: &str, by: &str, words: &str) -> bool {
    let ok = update(
        c,
        "UPDATE claims SET state='looks_done', done_by=?2, answer=?3, updated=?4
         WHERE id=?1 AND type='step' AND state IN ('open','doing','proposed')",
        &[&id, &by, &words, &now()],
    );
    if ok {
        logw(c, by, "said-done", id, words);
        crate::proof::settle(c, id);
    }
    ok
}

pub fn reopen(c: &Connection, id: &str, reason: &str) -> anyhow::Result<bool> {
    let reason = clip(reason, 200);
    if reason.trim().is_empty() {
        anyhow::bail!("--reason is required");
    }
    if crate::proof::label(c, id) == "proven" {
        anyhow::bail!(
            "every check of it passed. State a check that shows what is still broken: `bt prove add --step {id}`"
        );
    }
    let ok = update(
        c,
        "UPDATE claims SET state=CASE state WHEN 'proposed' THEN 'proposed' ELSE 'open' END,
                stale=CASE state WHEN 'proposed' THEN 'live|'||?2 END, done_by=NULL, answer=NULL, updated=?3
         WHERE id=?1 AND type='step' AND ifnull(done_by,'')!='owner'
           AND (state IN ('done','looks_done') OR (state='proposed' AND stale LIKE 'done|%'))",
        &[&id, &reason, &now()],
    );
    if ok {
        logw(c, "agent", "reopen", id, &reason);
    }
    Ok(ok)
}

pub fn retire(
    c: &Connection,
    id: &str,
    replaced_by: Option<&str>,
    reason: &str,
) -> anyhow::Result<bool> {
    let ts = now();
    let Some(new) = replaced_by else {
        let ok = update(
            c,
            "UPDATE claims SET state='rejected', answer=?2, updated=?3
             WHERE id=?1 AND type IN ('decision','step','question','turn','state','rationale') AND state!='rejected'",
            &[&id, &reason, &ts],
        );
        if ok {
            logw(c, "owner", "retire", id, reason);
        }
        return Ok(ok);
    };
    if id == new || crate::db::count(c, "SELECT COUNT(*) FROM claims WHERE id=?1", &[&new]) == 0 {
        anyhow::bail!("--by must name another existing item");
    }
    let earlier = crate::db::strings(
        c,
        "SELECT superseded_by FROM claims WHERE id=?1 AND ifnull(superseded_by,'')!=''",
        &[&id],
    );
    let ok = update(
        c,
        "UPDATE claims SET state='superseded', answer=?2, superseded_by=?3, valid_to=?4, updated=?4
         WHERE id=?1 AND type IN ('decision','step','question','turn','state','rationale')
           AND NOT (state='superseded' AND ifnull(superseded_by,'')=?3)",
        &[&id, &reason, &new, &ts],
    );
    if ok {
        for old in &earlier {
            c.execute(
                "DELETE FROM claim_links WHERE a=?1 AND b=?2 AND kind IN ('changed','restates')",
                [old.as_str(), id],
            )?;
        }
        logw(
            c,
            "owner",
            "retire",
            id,
            &format!("{reason} (replaced by {new})"),
        );
    }
    Ok(ok)
}
