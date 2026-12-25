use crate::db::rows;
use rusqlite::Connection;
use serde_json::{Value, json};

pub fn trail(c: &Connection, since: &str) -> Value {
    json!({
        "sources": rows(
            c,
            "SELECT id, thread, kind, title, substr(first_ts,1,10) AS d
             FROM sources
             WHERE kind='session' AND thread IS NOT NULL AND first_ts IS NOT NULL AND substr(first_ts,1,10) >= ?1
             ORDER BY d",
            &[&since],
        ),
        "items": rows(
            c,
            "SELECT thread, type, title, substr(coalesce(updated, created),1,10) AS d FROM item
             WHERE type='decision' AND state='settled' AND substr(coalesce(updated, created),1,10) >= ?1",
            &[&since],
        ),
    })
}
