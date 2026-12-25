use super::label;
use crate::db::{logw, rows, s, strings};
use rusqlite::Connection;
use serde_json::Value;
use std::collections::BTreeSet;
use std::fmt::Write;

fn verdict(k: &Value) -> &'static str {
    match s(k, "state") {
        "passed" => "proven",
        "eyes" => "needs your eyes",
        _ => "not proven",
    }
}

fn shown(k: &Value) -> String {
    let took = k["seconds"].as_f64().unwrap_or(0.0);
    let last = s(k, "output")
        .lines()
        .rev()
        .find(|l| !l.trim().is_empty())
        .unwrap_or("")
        .trim()
        .chars()
        .take(110)
        .collect::<String>();
    let on = s(k, "sha").get(..7).map_or(String::new(), |x| {
        if s(k, "kind") == "merge" {
            format!(" on commit {x}")
        } else {
            String::new()
        }
    });
    let text = match s(k, "state") {
        "eyes" => s(k, "place").to_string(),
        "unrun" => "the check has not run".into(),
        "unsaved" => "it ran with unsaved changes".into(),
        "failed" => format!("the check failed: {last}"),
        _ if k["owner"] == 1 => format!("you said \"{last}\""),
        _ if k["failed_before"] == 1 => {
            format!("failed before, passes now{on} in {took:.1} s: {last}")
        }
        _ => format!("passes{on} in {took:.1} s, never seen failing: {last}"),
    };
    text.trim_end_matches([' ', ':']).to_string()
}

pub fn table(c: &Connection, step: Option<&str>) -> String {
    draw(&rows(
        c,
        "SELECT * FROM check_stat WHERE (?1='' OR step=?1) ORDER BY created DESC, id LIMIT 60",
        &[&step.unwrap_or("")],
    ))
}

pub fn table_of(c: &Connection, ids: &[String]) -> String {
    let checks: Vec<Value> = ids
        .iter()
        .flat_map(|id| rows(c, "SELECT * FROM check_stat WHERE id=?1", &[id]))
        .collect();
    draw(&checks)
}

fn draw(checks: &[Value]) -> String {
    let mut out = String::from("| Claim | Proof | State | Check |\n|---|---|---|---|");
    for k in checks {
        let cell = |t: &str| t.replace('|', "\\|");
        let _ = write!(
            out,
            "\n| {} | {} | {} | {} |",
            cell(s(k, "claim")),
            cell(&shown(k)),
            verdict(k),
            s(k, "id")
        );
    }
    out
}

fn since_told(c: &Connection, session: &str, action: &str, named: &str) -> Vec<Value> {
    rows(
        c,
        &format!(
            "SELECT n.name, substr(l.detail, length(?1)+2) AS words FROM log l JOIN ({named}) n ON n.id=l.target
             WHERE l.actor='proof' AND l.action=?2 AND substr(l.detail, 1, length(?1)+1)=?1||' '
               AND l.id>(SELECT ifnull(MAX(id),0) FROM log WHERE actor='proof' AND action='told' AND target=?1)
             ORDER BY l.id"
        ),
        &[&session, &action],
    )
}

pub fn report(c: &Connection, session: &str, changed: &[String]) -> Option<String> {
    if session.is_empty() {
        return None;
    }
    let quoted = since_told(c, session, "quoted", "SELECT id, title AS name FROM claims");
    let taken = since_told(
        c,
        session,
        "taken-back",
        "SELECT id, claim AS name FROM checks",
    );
    let unchecked: Vec<String> = changed
        .iter()
        .filter(|repo| {
            crate::db::count(
                c,
                "SELECT COUNT(*) FROM checks WHERE session=?1 AND ifnull(repo,?2)=?2",
                &[&session, repo],
            ) == 0
        })
        .map(|repo| format!("Nothing was checked for the changes in {repo}."))
        .collect();
    let told = strings(
        c,
        "SELECT detail FROM log WHERE actor='proof' AND action='told' AND target=?1 ORDER BY id DESC LIMIT 1",
        &[&session],
    );
    let (check, proof) = told
        .first()
        .and_then(|t| t.split_once(' '))
        .map_or((0, 0), |(a, b)| {
            (a.parse().unwrap_or(0), b.parse().unwrap_or(0))
        });
    let new = rows(
        c,
        "SELECT v.* FROM check_stat v JOIN checks k ON k.id=v.id
         WHERE (k.session=?1 AND k.rowid>?2)
            OR EXISTS(SELECT 1 FROM proofs p WHERE p.check_id=k.id AND p.session=?1 AND p.id>?3)
         ORDER BY k.rowid",
        &[&session, &check, &proof],
    );
    if new.is_empty() && quoted.is_empty() && taken.is_empty() && unchecked.is_empty() {
        return None;
    }
    let mut lines = vec!["Proof, written by Backtrail from what it ran:".to_string()];
    for k in &new {
        let mark = match verdict(k) {
            "proven" => "✓",
            "needs your eyes" => "◉",
            _ => "✗",
        };
        lines.push(format!("{mark} {}\n    {}", s(k, "claim"), shown(k)));
        let command = s(k, "command");
        if !command.is_empty() {
            lines.push(format!(
                "    ran: {}",
                command.chars().take(140).collect::<String>()
            ));
        }
    }
    let steps: BTreeSet<&str> = new
        .iter()
        .map(|k| s(k, "step"))
        .filter(|x| !x.is_empty())
        .collect();
    for step in steps {
        let title = strings(c, "SELECT title FROM claims WHERE id=?1", &[&step]);
        let stands = match label(c, step).as_str() {
            "proven" | "confirmed" | "quoted" => "Done",
            _ => "Still open",
        };
        lines.push(format!(
            "{stands}: {}",
            title.first().map_or("", String::as_str)
        ));
    }
    for q in &quoted {
        lines.push(format!(
            "Closed on your words: {}\n    \"{}\"",
            s(q, "name"),
            s(q, "words")
        ));
    }
    for t in &taken {
        lines.push(format!(
            "Taken back, so it no longer counts: {}\n    {}",
            s(t, "name"),
            s(t, "words")
        ));
    }
    lines.extend(unchecked);
    let last = |table: &str| {
        crate::db::count(c, &format!("SELECT ifnull(MAX(rowid),0) FROM {table}"), &[])
    };
    logw(
        c,
        "proof",
        "told",
        session,
        &format!("{} {}", last("checks"), last("proofs")),
    );
    Some(lines.join("\n"))
}
