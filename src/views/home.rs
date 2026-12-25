use super::{waiting_for_eyes, waiting_on_owner};
use crate::changes;
use crate::clock::now;
use crate::db::{rows, s, strings};
use crate::recap::{family, in_family};
use rusqlite::Connection;
use serde_json::{Value, json};

const LATEST: usize = 2;
const CLIPPED: usize = 110;

fn whole_words(title: &str) -> String {
    match title.rsplit_once(' ') {
        Some((kept, _)) if title.chars().count() >= CLIPPED => format!("{kept}…"),
        _ => title.to_string(),
    }
}

fn typed_next(c: &Connection, fam: &str) -> Option<Value> {
    rows(
        c,
        &format!(
            "SELECT n.id, n.title, n.thread, substr(n.created,1,10) AS day FROM claims n JOIN step_stat p ON p.id=n.id
             WHERE n.thread IN ({fam}) AND n.origin='owner' AND p.label IN ('open','doing')
             ORDER BY p.label!='doing', n.created DESC LIMIT 1"
        ),
        &[],
    )
    .into_iter()
    .next()
    .map(|mut n| {
        n["title"] = json!(whole_words(s(&n, "title")));
        n
    })
}

fn worked_on(c: &Connection, fam: &str, since: &str) -> Option<Value> {
    rows(
        c,
        &format!(
            "SELECT title, substr(last_ts,1,10) AS day FROM sources
             WHERE kind='session' AND thread IN ({fam}) AND title NOT LIKE 'Untitled%' AND substr(last_ts,1,10) > ?1
               AND last_ts > strftime('%Y-%m-%dT%H:%M:%SZ','now','-14 days')
             ORDER BY last_ts DESC LIMIT 1"
        ),
        &[&since],
    )
    .into_iter()
    .next()
}

fn last_chapter(c: &Connection, name: &str) -> Value {
    strings(
        c,
        "SELECT recap FROM thread_recap WHERE thread=?1",
        &[&name],
    )
    .first()
    .and_then(|text| serde_json::from_str::<Value>(text).ok())
    .and_then(|recap| recap["chapters"].as_array()?.last().cloned())
    .map_or(
        Value::Null,
        |ch| json!({"day": ch["to"], "line": ch["title"], "url": ""}),
    )
}

fn product(c: &Connection, name: &str, needs: &[Value]) -> Option<Value> {
    let members = family(c, name);
    let fam = in_family(&members);
    let done = changes::of(c, &members);
    let mut visible = done.iter().filter(|x| !x.upkeep).peekable();
    let latest: Vec<Value> = match visible.peek().map(|x| x.day.clone()) {
        Some(first) => visible
            .take_while(|x| x.day == first)
            .take(LATEST)
            .map(changes::Change::row)
            .collect(),
        None => Some(last_chapter(c, name))
            .filter(|x| !x.is_null())
            .into_iter()
            .collect(),
    };
    let last = latest.first().map_or("", |x| s(x, "day")).to_string();
    let open = worked_on(c, &fam, &last);
    if last.is_empty() && open.is_none() {
        return None;
    }
    let mine: Vec<&Value> = needs
        .iter()
        .filter(|n| members.iter().any(|m| m == s(n, "thread")))
        .collect();
    Some(json!({
        "thread": name, "last": last, "latest": latest, "days": changes::per_day(&done), "total": done.len(),
        "next": typed_next(c, &fam), "needs": mine, "open": open,
    }))
}

fn needs(c: &Connection) -> Vec<Value> {
    let asks = waiting_on_owner(c)
        .into_iter()
        .map(|q| json!({"id": q["id"], "kind": "ask", "text": q["title"], "place": "", "thread": q["thread"]}));
    let eyes = waiting_for_eyes(c)
        .into_iter()
        .map(|k| json!({"id": k["id"], "kind": "eyes", "text": k["claim"], "place": k["place"], "thread": k["thread"]}));
    asks.chain(eyes).collect()
}

pub fn home(c: &Connection) -> Value {
    let needs = needs(c);
    let names = strings(
        c,
        "SELECT name FROM threads WHERE name!='Unsorted' AND IFNULL(parent,'')=''
           AND IFNULL(kind,'') NOT IN ('discussion','idea') AND IFNULL(state,'') NOT IN ('parked','dropped')",
        &[],
    );
    let mut products: Vec<Value> = names
        .iter()
        .filter_map(|name| product(c, name, &needs))
        .collect();
    let waits = |p: &Value| p["needs"].as_array().is_some_and(|x| !x.is_empty());
    products.sort_by(|a, b| {
        waits(b)
            .cmp(&waits(a))
            .then_with(|| s(b, "last").cmp(s(a, "last")))
            .then_with(|| b["total"].as_u64().cmp(&a["total"].as_u64()))
    });
    let placed = |n: &Value| {
        products
            .iter()
            .any(|p| p["needs"].as_array().is_some_and(|x| x.contains(n)))
    };
    let other: Vec<&Value> = needs.iter().filter(|n| !placed(n)).collect();
    json!({"today": &now()[..10], "projects": products, "needs": other})
}
