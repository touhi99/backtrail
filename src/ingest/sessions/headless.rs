use crate::clock::now;
use crate::db::{logw, rows, s};
use rusqlite::{Connection, params};
use serde_json::Value;
use std::io::{BufRead, BufReader};

pub const HEADLESS_ENTRY: &str = "sdk-cli";
pub const HEADLESS_MAX_TURNS: i64 = 2;
const HEAD_LINES: usize = 50;

fn entry_of(path: &str) -> String {
    let Ok(f) = std::fs::File::open(path) else {
        return String::new();
    };
    BufReader::new(f)
        .lines()
        .take(HEAD_LINES)
        .map_while(Result::ok)
        .find_map(|l| {
            serde_json::from_str::<Value>(&l)
                .ok()
                .and_then(|v| v["entrypoint"].as_str().map(String::from))
        })
        .unwrap_or_default()
}

pub(super) fn backfill_entry(c: &Connection) {
    for row in rows(
        c,
        "SELECT id, path FROM sources WHERE kind='session' AND entry IS NULL AND ifnull(path,'')!=''",
        &[],
    ) {
        c.execute(
            "UPDATE sources SET entry=?2 WHERE id=?1",
            params![row["id"].as_i64(), entry_of(s(&row, "path"))],
        )
        .expect("write to database");
    }
}

pub(super) fn retire_claims(c: &Connection) {
    let found = rows(
        c,
        "SELECT c.id, c.title FROM claims c JOIN sources s ON s.id=c.source_id
         WHERE s.entry=?1
           AND (SELECT COUNT(DISTINCT k.ts) FROM chunks k WHERE k.source_id=s.id AND k.role='user') <= ?2
           AND (c.state='proposed' OR (c.state='settled' AND c.review='auto'))",
        &[&HEADLESS_ENTRY, &HEADLESS_MAX_TURNS],
    );
    let ts = now();
    for f in &found {
        let id = s(f, "id");
        c.execute(
            "UPDATE claims SET state='rejected', answer='filed from a headless claude -p run', updated=?2 WHERE id=?1",
            params![id, ts],
        )
        .expect("write to database");
        logw(c, "auto", "reject-headless", id, s(f, "title"));
    }
}
