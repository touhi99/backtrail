use super::{clip, content_words, update};
use crate::clock::now;
use crate::db::{logw, rows};
use crate::kg::said_by::TURN_START;
use rusqlite::{Connection, params};

const KEEP_TYPES: &[&str] = &["decision", "rationale", "state"];

fn inserted_turn(text: &str) -> bool {
    let t = text.trim_start();
    t.starts_with("This session is being continued")
        || t.starts_with('<')
        || t.starts_with("[Request interrupted")
}

pub fn keep(c: &Connection, id: &str) -> bool {
    let fact = rows(
        c,
        &format!(
            "SELECT c.type, ifnull(c.thread,'') AS thread, c.title, c.speaker, c.stated, ifnull(c.asserted_at,'') AS said,
                    ifnull(c.quote,'') AS quote, k.role, ifnull({TURN_START}, k.text) AS text
             FROM claims c LEFT JOIN chunks k ON k.id=c.chunk_id
             WHERE c.id=?1 AND c.state='proposed'"
        ),
        &[&id],
    );
    let Some(f) = fact.first() else { return false };
    let get = |key: &str| f[key].as_str().unwrap_or("");
    let typed = get("role") == "user" && !inserted_turn(get("text"));
    if !KEEP_TYPES.contains(&get("type"))
        || get("speaker") != "owner"
        || get("stated") != "stated"
        || !typed
    {
        return false;
    }
    let mine = content_words(get("title"));
    let earlier = rows(
        c,
        "SELECT id, title, ifnull(quote,'') AS quote FROM claims
         WHERE type=?1 AND ifnull(thread,'')=?2 AND id!=?3 AND state!='rejected' AND ifnull(asserted_at,'')<=?4",
        &[&get("type"), &get("thread"), &id, &get("said")],
    );
    let quote = get("quote").trim();
    let repeat = earlier.iter().find(|e| {
        (!quote.is_empty() && e["quote"].as_str().unwrap_or("").trim() == quote)
            || mine
                .intersection(&content_words(e["title"].as_str().unwrap_or("")))
                .count()
                >= 3
    });
    if let Some(e) = repeat {
        let why = format!(
            "held|may repeat or change {}: {}",
            e["id"].as_str().unwrap_or(""),
            e["title"].as_str().unwrap_or("")
        );
        c.execute(
            "UPDATE claims SET review=?2 WHERE id=?1",
            params![id, clip(&why, 200)],
        )
        .ok();
        return false;
    }
    settle(c, id)
}

pub const HELD: &str =
    "state='proposed' AND review LIKE 'held|%' AND ifnull(stale,'') NOT LIKE 'superseded%'";

pub fn settle_held(c: &Connection, id: &str) -> bool {
    crate::db::count(
        c,
        &format!("SELECT COUNT(*) FROM claims WHERE id=?1 AND type='decision' AND {HELD}"),
        &[&id],
    ) > 0
        && settle(c, id)
}

fn settle(c: &Connection, id: &str) -> bool {
    let kept = update(
        c,
        "UPDATE claims SET state='settled', review='auto', updated=?2,
                stale=CASE WHEN stale LIKE 'superseded%' OR stale LIKE 'done|%' THEN stale END
         WHERE id=?1 AND state='proposed'",
        &[&id, &now()],
    );
    if kept {
        let title: String = c
            .query_row("SELECT title FROM claims WHERE id=?1", [id], |r| r.get(0))
            .unwrap_or_default();
        logw(c, "auto", "keep", id, &title);
    }
    kept
}

pub fn keep_all(c: &Connection) -> usize {
    let ids = crate::db::strings(
        c,
        "SELECT id FROM claims WHERE state='proposed' ORDER BY ifnull(asserted_at,''), id",
        &[],
    );
    ids.iter().filter(|id| keep(c, id)).count()
}

pub fn skip_session(c: &Connection, source: i64, actor: &str) -> bool {
    let ok = c
        .execute(
            "INSERT OR IGNORE INTO source_review(source_id,ts,actor)
         SELECT o.id, ?2, ?3 FROM sources s JOIN sources o
           ON o.kind='session' AND o.title IS s.title AND o.thread IS s.thread
         WHERE s.id=?1 AND s.kind='session'",
            rusqlite::params![source, now(), actor],
        )
        .unwrap_or(0)
        > 0;
    if ok {
        logw(
            c,
            actor,
            "skip-session",
            &source.to_string(),
            "nothing to file",
        );
    }
    ok
}
