use crate::clock::now;
use crate::db::{rows, s, strings};
use crate::recap::{clip, family, in_family};
use rusqlite::Connection;
use serde_json::{Value, json};
use std::collections::HashSet;

const CARDS: usize = 6;
const CHAPTERS: usize = 4;
const NOW_LEN: usize = 90;
const NEXT_LEN: usize = 70;
const LABEL_LEN: usize = 26;

fn latest_work(c: &Connection, fam: &str) -> String {
    rows(
        c,
        &format!(
            "SELECT MAX(d) AS d FROM (
               SELECT MAX(last_ts) AS d FROM sources WHERE thread IN ({fam}) AND kind IN ('session','owner')
               UNION ALL SELECT MAX(asserted_at) FROM claims WHERE thread IN ({fam}) AND state!='rejected')"
        ),
        &[],
    )
    .first()
    .map(|r| s(r, "d").to_string())
    .unwrap_or_default()
}

fn open_step(c: &Connection, id: &str) -> Option<String> {
    strings(
        c,
        "SELECT n.title FROM claims n JOIN step_stat p ON p.id=n.id WHERE n.id=?1 AND p.label IN ('open','doing','eyes','suggested')",
        &[&id],
    )
    .into_iter()
    .next()
}

fn next_line(c: &Connection, recap: &Value) -> String {
    let todo = recap["todo"].as_str().unwrap_or("");
    let ids: Vec<&str> = recap["next"]
        .as_array()
        .map(|a| a.iter().filter_map(Value::as_str).collect())
        .unwrap_or_default();
    let Some(first) = ids.first() else {
        return clip(todo, NEXT_LEN);
    };
    if !todo.is_empty() && open_step(c, first).is_some() {
        return clip(todo, NEXT_LEN);
    }
    ids.iter()
        .find_map(|id| open_step(c, id))
        .map(|title| clip(&title, NEXT_LEN))
        .unwrap_or_default()
}

fn first_step(c: &Connection, thread: &str) -> String {
    strings(
        c,
        "SELECT title FROM claims WHERE thread=?1 AND type='step' AND state IN ('doing','open') ORDER BY asserted_at DESC LIMIT 1",
        &[&thread],
    )
    .first()
    .map(|title| clip(title, NEXT_LEN))
    .unwrap_or_default()
}

fn now_line(recap: &Value) -> String {
    let short = recap["now"].as_str().filter(|x| !x.is_empty());
    let stands = recap["stands"].as_str().unwrap_or("");
    let text = short.unwrap_or_else(|| stands.split(". ").next().unwrap_or(""));
    clip(text, NOW_LEN)
}

fn trail(recap: &Value) -> Vec<Value> {
    let all = recap["chapters"].as_array().cloned().unwrap_or_default();
    all.iter()
        .skip(all.len().saturating_sub(CHAPTERS))
        .map(|ch| {
            let label = ch["label"].as_str().filter(|x| !x.is_empty());
            let title = label.or_else(|| ch["title"].as_str()).unwrap_or("");
            json!({"from": ch["from"], "label": clip(title, LABEL_LEN)})
        })
        .collect()
}

fn cards(c: &Connection) -> Vec<Value> {
    let threads = rows(
        c,
        "SELECT t.name, IFNULL(NULLIF(t.parent,''), t.name) AS family, r.recap
         FROM threads t LEFT JOIN thread_recap r ON r.thread=t.name
         WHERE t.name!='Unsorted' AND IFNULL(t.kind,'') NOT IN ('discussion','idea')
           AND IFNULL(t.state,'') NOT IN ('parked','dropped')
           AND NOT EXISTS (SELECT 1 FROM threads k JOIN thread_recap kr ON kr.thread=k.name WHERE k.parent=t.name)",
        &[],
    );
    let mut list: Vec<((bool, String), String, Value)> = threads
        .iter()
        .filter_map(|row| {
            let name = s(row, "name");
            let recap: Value = serde_json::from_str(s(row, "recap")).unwrap_or_else(|_| json!({}));
            if recap["status"] == "dropped" {
                return None;
            }
            let latest = latest_work(c, &in_family(&family(c, name)));
            if latest.is_empty() {
                return None;
            }
            let next = if recap.get("status").is_some() {
                next_line(c, &recap)
            } else {
                first_step(c, name)
            };
            let card = json!({"thread": name, "last": latest.get(..10).unwrap_or(""),
                              "now": now_line(&recap), "next": next,
                              "chapters": trail(&recap)});
            let written = recap.get("status").is_some();
            Some(((written, latest), s(row, "family").to_string(), card))
        })
        .collect();
    list.sort_by(|a, b| b.0.cmp(&a.0));
    let mut shown = HashSet::new();
    list.into_iter()
        .filter(|(_, family, _)| shown.insert(family.clone()))
        .take(CARDS)
        .map(|x| x.2)
        .collect()
}

pub fn home(c: &Connection) -> Value {
    json!({"today": &now()[..10], "cards": cards(c)})
}
