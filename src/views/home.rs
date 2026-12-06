use crate::clock::{iso, now};
use crate::db::{rows, s};
use rusqlite::Connection;
use serde_json::{Value, json};

const DEFAULT_DAYS: i64 = 3;
const MAX_DAYS: i64 = 14;

fn valid_day(d: &str) -> bool {
    d.len() == 10
        && d.bytes().enumerate().all(|(i, b)| {
            if i == 4 || i == 7 {
                b == b'-'
            } else {
                b.is_ascii_digit()
            }
        })
}

fn day_before(days: i64) -> String {
    let secs = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map_or(0, |d| i64::try_from(d.as_secs()).unwrap_or(i64::MAX));
    iso(secs - days * 86_400)[..10].to_string()
}

pub fn home(c: &Connection, since: &str) -> Value {
    let floor = day_before(MAX_DAYS);
    let since = if valid_day(since) {
        since.max(floor.as_str()).to_string()
    } else {
        day_before(DEFAULT_DAYS)
    };
    let mut changes = rows(
        c,
        "SELECT id, thread, title, source_id, chunk_id, substr(coalesce(updated, created),1,10) AS d,
                CASE WHEN type='decision' THEN 'decided' WHEN type='question' THEN 'answered' ELSE 'finished' END AS kind
         FROM item
         WHERE substr(coalesce(updated, created),1,10) >= ?1 AND thread IS NOT NULL AND thread!='Unsorted'
           AND ((type='step' AND state IN ('done','looks_done'))
             OR (type='decision' AND state='settled' AND IFNULL(stale,'') NOT LIKE 'superseded%' AND IFNULL(superseded_by,'')='')
             OR (type='question' AND state IN ('answered','done')))",
        &[&since],
    );
    changes.extend(rows(
        c,
        "SELECT '' AS id, thread, title, id AS source_id, NULL AS chunk_id, substr(last_ts,1,10) AS d, 'session' AS kind
         FROM sources
         WHERE kind='session' AND thread IS NOT NULL AND thread!='Unsorted' AND title NOT LIKE 'Untitled%'
           AND substr(last_ts,1,10) >= ?1",
        &[&since],
    ));
    for mut commit in rows(
        c,
        "SELECT '' AS id, s.thread, k.text AS title, s.id AS source_id, k.id AS chunk_id, substr(k.ts,1,10) AS d, 'commit' AS kind
         FROM chunks k JOIN sources s ON s.id=k.source_id
         WHERE s.kind='commit' AND k.role='git' AND s.thread IS NOT NULL AND s.thread!='Unsorted'
           AND k.ts!='' AND substr(k.ts,1,10) >= ?1",
        &[&since],
    ) {
        let text = s(&commit, "title").splitn(3, ' ').nth(2).unwrap_or("").to_string();
        commit["title"] = json!(text);
        changes.push(commit);
    }
    changes.sort_by(|a, b| s(b, "d").cmp(s(a, "d")));
    let weeks = rows(
        c,
        "SELECT date(u.ts, 'weekday 0', '-6 days') AS week, COUNT(*) AS turns, SUM(t.correction) AS corrections
         FROM turn_tags t JOIN chunks u ON u.id=t.chunk_id
         GROUP BY week ORDER BY week DESC LIMIT 8",
        &[],
    );
    let top = weeks.first().map_or(String::new(), |w| {
        rows(
            c,
            "SELECT t.kind FROM turn_tags t JOIN chunks u ON u.id=t.chunk_id
             WHERE t.correction=1 AND t.kind IS NOT NULL AND date(u.ts, 'weekday 0', '-6 days')=?1
             GROUP BY t.kind ORDER BY COUNT(*) DESC LIMIT 1",
            &[&s(w, "week").to_string()],
        )
        .first()
        .map_or(String::new(), |k| s(k, "kind").to_string())
    });
    json!({"since": since, "today": &now()[..10], "changes": changes, "weeks": weeks, "top_kind": top})
}
