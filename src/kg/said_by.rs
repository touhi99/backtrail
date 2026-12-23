use crate::db::{logw, rows, s};
use rusqlite::{Connection, params};

const MIN_WORDS: usize = 6;
const TOOL_TURNS: &[&str] = &[
    "This session is being continued",
    "[Request interrupted",
    "<bash-stdout",
    "<bash-stderr",
    "<task-notification",
    "<system-reminder",
    "<artifact-content",
    "<local-command",
];

pub const TURN_START: &str = "(SELECT f.text FROM chunks f WHERE f.source_id=k.source_id AND f.role=k.role AND f.ts IS k.ts ORDER BY f.seq LIMIT 1)";

pub fn not_checked(speaker: &str, state: &str) -> bool {
    speaker != "owner" && state == "proposed"
}

fn words(text: &str) -> Vec<String> {
    text.split(|ch: char| !ch.is_alphanumeric())
        .filter(|w| !w.is_empty())
        .map(str::to_lowercase)
        .collect()
}

fn holds(text: &str, quote: &[String]) -> bool {
    words(text).windows(quote.len()).any(|w| w == quote)
}

pub fn speaker(c: &Connection, chunk: i64, quote: &str) -> &'static str {
    let found = c.query_row(
        &format!("SELECT ifnull(k.role,''), ifnull(k.ts,''), k.text, ifnull({TURN_START}, k.text) FROM chunks k WHERE k.id=?1"),
        [chunk],
        |r| {
            Ok((
                r.get::<_, String>(0)?,
                r.get::<_, String>(1)?,
                r.get::<_, String>(2)?,
                r.get::<_, String>(3)?,
            ))
        },
    );
    let Ok((role, ts, text, turn_start)) = found else {
        return "unknown";
    };
    match role.as_str() {
        "assistant" => return "assistant",
        "user" => {}
        _ => return "unknown",
    }
    let start = turn_start.trim_start();
    if TOOL_TURNS.iter().any(|t| start.starts_with(t)) {
        return "unknown";
    }
    let quote = words(quote);
    if quote.is_empty() {
        return "owner";
    }
    if quote.len() >= MIN_WORDS && first_said_by_assistant(c, &quote, &ts) {
        return "assistant";
    }
    match text.split_once(" == ") {
        Some((pasted, _)) if holds(pasted, &quote) => "unknown",
        _ => "owner",
    }
}

fn first_said_by_assistant(c: &Connection, quote: &[String], ts: &str) -> bool {
    let phrase = format!("\"{}\"", quote.join(" "));
    c.prepare(
        "SELECT k.role, k.text FROM fts JOIN chunks k ON k.id=fts.rowid
         WHERE fts MATCH ?1 AND k.role IN ('user','assistant') AND ifnull(k.ts,'')!='' AND k.ts<=?2
         ORDER BY k.ts",
    )
    .expect("prepare query")
    .query_map(params![phrase, ts], |r| {
        Ok((r.get::<_, String>(0)?, r.get::<_, String>(1)?))
    })
    .expect("run query")
    .map(|row| row.expect("decode query row"))
    .find(|(_, text)| holds(text, quote))
    .is_some_and(|(role, _)| role == "assistant")
}

pub fn correct_stored(c: &Connection) -> anyhow::Result<usize> {
    let filed = rows(
        c,
        "SELECT id, title, chunk_id, ifnull(quote,'') AS quote FROM claims
         WHERE speaker='owner' AND origin!='owner' AND chunk_id IS NOT NULL
           AND (type IN ('state','rationale') OR type LIKE 'relation:%')",
        &[],
    );
    let mut changed = 0;
    for f in &filed {
        let who = speaker(c, f["chunk_id"].as_i64().unwrap_or(0), s(f, "quote"));
        if who == "owner" {
            continue;
        }
        c.execute(
            "UPDATE claims SET speaker=?2,
                    state=CASE WHEN state='settled' AND review='auto' THEN 'proposed' ELSE state END,
                    review=CASE WHEN review='auto' THEN NULL ELSE review END
             WHERE id=?1",
            params![s(f, "id"), who],
        )?;
        logw(
            c,
            "auto",
            "said-by",
            s(f, "id"),
            &format!("owner to {who}: {}", s(f, "title")),
        );
        changed += 1;
    }
    Ok(changed)
}
