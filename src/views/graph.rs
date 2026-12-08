use crate::config::cfg;
use crate::db::{rows, s};
use rusqlite::Connection;
use serde_json::{Value, json};
use std::collections::BTreeMap;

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

pub(super) fn thread_edges(c: &Connection) -> Vec<Value> {
    thread_local! {
        static CACHE: std::cell::RefCell<Option<(String, Vec<Value>)>> = const { std::cell::RefCell::new(None) };
    }
    const MIN_MENTIONS: i64 = 12;
    let version = format!(
        "{}-{}",
        crate::db::count(c, "PRAGMA data_version", &[]),
        c.total_changes()
    );
    if let Some(edges) = CACHE.with_borrow(|cache| {
        cache
            .as_ref()
            .filter(|(cached, _)| *cached == version)
            .map(|(_, edges)| edges.clone())
    }) {
        return edges;
    }
    let mut mentions: BTreeMap<(String, String), i64> = BTreeMap::new();
    for name in crate::db::strings(c, "SELECT name FROM threads WHERE name!='Unsorted'", &[]) {
        let mut names = vec![name.to_lowercase()];
        names.extend(cfg().aliases.get(&name).into_iter().flatten().cloned());
        let query = names
            .iter()
            .map(|a| format!("\"{}\"", a.replace('"', "")))
            .collect::<Vec<_>>()
            .join(" OR ");
        let hits = rows(
            c,
            "SELECT s.thread AS other, COUNT(DISTINCT s.id) AS n
             FROM fts JOIN chunks ch ON ch.id=fts.rowid JOIN sources s ON s.id=ch.source_id
             WHERE fts MATCH ?1 AND s.thread IS NOT NULL AND s.thread NOT IN ('Unsorted', ?2)
             GROUP BY s.thread",
            &[&query, &name],
        );
        for h in hits {
            let other = s(&h, "other").to_string();
            let pair = if name <= other {
                (name.clone(), other)
            } else {
                (other, name.clone())
            };
            *mentions.entry(pair).or_insert(0) += h["n"].as_i64().unwrap_or(0);
        }
    }
    let mut edges: Vec<Value> = mentions
        .into_iter()
        .filter(|(_, n)| *n >= MIN_MENTIONS)
        .map(|((a, b), n)| json!({"a": format!("T:{a}"), "b": format!("T:{b}"), "kind": "mentions", "w": n}))
        .collect();
    edges.extend(rows(
        c,
        "SELECT 'T:'||ea.name AS a, 'T:'||eb.name AS b, substr(f.type, 10) AS kind, 1 AS w, f.quote, f.asserted_at AS ts,
                CASE f.status WHEN 'proposed' THEN 'proposed' END AS state, f.chunk_id, f.source, f.source_title, f.source_id
         FROM fact f
         JOIN claim_about sa ON sa.claim_id=f.id AND sa.role='subject' JOIN entities ea ON ea.id=sa.entity_id
         JOIN claim_about ob ON ob.claim_id=f.id AND ob.role='object' JOIN entities eb ON eb.id=ob.entity_id
         WHERE f.type IN ('relation:spun out of','relation:forked from','relation:built on','relation:replaced by')
           AND f.status!='retracted'",
        &[],
    ));
    CACHE.set(Some((version, edges.clone())));
    edges
}
