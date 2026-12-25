use super::threads;
use crate::clock::now;
use crate::db::{rows, s};
use rusqlite::Connection;
use serde_json::{Value, json};

pub fn today(c: &Connection) -> Value {
    json!({"threads": threads(c), "date": now()})
}

pub fn decided(c: &Connection, thread: &str, limit: i64) -> Vec<Value> {
    let today = now()[..10].to_string();
    let mut found = rows(
        c,
        "SELECT c.id, c.title, c.thread, c.review, k.role AS role, c.source_id, c.chunk_id,
                substr(COALESCE(NULLIF(c.asserted_at,''), s.first_ts, ''), 1, 10) AS day
         FROM claims c LEFT JOIN chunks k ON k.id=c.chunk_id LEFT JOIN sources s ON s.id=c.source_id
         WHERE c.type='decision' AND c.state='settled' AND c.thread=?1
           AND IFNULL(c.stale,'') NOT LIKE 'superseded%' AND IFNULL(c.superseded_by,'')=''
           AND (IFNULL(c.valid_to,'')='' OR c.valid_to>=?2)
         ORDER BY day DESC, c.id LIMIT ?3",
        &[&thread, &today, &limit],
    );
    for d in &mut found {
        let how = if s(d, "review") == "auto" {
            "owner-stated"
        } else if matches!(s(d, "role"), "note" | "artifact") {
            "from a note"
        } else {
            "owner-accepted"
        };
        let day = Some(s(d, "day"))
            .filter(|x| !x.is_empty())
            .unwrap_or("undated")
            .to_string();
        d["how"] = json!(how);
        d["day"] = json!(day);
        let id = s(d, "id").to_string();
        let also = rows(
            c,
            "SELECT b.id, b.title, b.body, b.state, k.reason
             FROM claim_edges k JOIN claims b ON b.id=k.b
             WHERE k.a=?1 AND k.kind='considered' ORDER BY b.title",
            &[&id],
        );
        if !also.is_empty() {
            d["also"] = json!(also);
        }
    }
    found
}
