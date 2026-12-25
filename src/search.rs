use crate::config::cfg;
use crate::db::{rows, s};
use crate::kg::said_by::not_checked;
use rusqlite::{Connection, ToSql};
use serde_json::{Value, json};
use std::collections::HashMap;

#[derive(Default)]
pub struct Filters {
    pub thread: String,
    pub kind: String,
    pub state: String,
    pub from: String,
    pub to: String,
}

const CANDIDATES: usize = 200;
const RESULTS: usize = 40;
const RRF_K: f64 = 60.0;

const PASSAGE: &str = "ch.id AS chunk_id, s.id AS source_id, s.ref, s.kind, s.title, s.thread, s.last_ts, ch.locator, ch.text AS body";
const PASSAGE_FILTER: &str = "(?2='' OR s.thread=?2) AND (?3='' OR s.kind=?3)
    AND (?4='' OR substr(s.last_ts,1,10)>=?4) AND (?5='' OR substr(s.last_ts,1,10)<=?5)
    AND (?6='' OR EXISTS(SELECT 1 FROM item i WHERE i.source_id=s.id AND i.state=?6))";

fn fts_query(q: &str) -> String {
    let groups: Vec<Vec<String>> = cfg()
        .aliases
        .iter()
        .map(|(name, aliases)| {
            std::iter::once(name)
                .chain(aliases)
                .map(|x| x.to_lowercase())
                .collect()
        })
        .collect();
    q.split(|ch: char| !ch.is_alphanumeric())
        .filter(|word| !word.is_empty())
        .map(|word| {
            let lower = word.to_lowercase();
            let mut alternatives = vec![format!("\"{word}\"*")];
            for group in groups.iter().filter(|g| g.contains(&lower)) {
                alternatives.extend(
                    group
                        .iter()
                        .filter(|x| **x != lower)
                        .map(|x| format!("\"{}\"", x.replace('"', ""))),
                );
            }
            if alternatives.len() == 1 {
                alternatives.remove(0)
            } else {
                format!("({})", alternatives.join(" OR "))
            }
        })
        .collect::<Vec<_>>()
        .join(" AND ")
}

fn any_word_query(q: &str) -> String {
    q.split(|ch: char| !ch.is_alphanumeric())
        .filter(|word| word.chars().count() >= 3)
        .map(|word| format!("\"{word}\"*"))
        .collect::<Vec<_>>()
        .join(" OR ")
}

fn refresh_item_index(c: &Connection) {
    let version: String = c
        .query_row(
            "SELECT COUNT(*)||'-'||IFNULL(MAX(updated),'')||'-'||IFNULL(MAX(created),'') FROM claims",
            [],
            |r| r.get(0),
        )
        .unwrap_or_default();
    let built: String = c
        .query_row("SELECT v FROM temp.item_fts_built", [], |r| r.get(0))
        .unwrap_or_default();
    if built == version {
        return;
    }
    c.execute_batch(
        "CREATE VIRTUAL TABLE IF NOT EXISTS temp.item_fts USING fts5(title, body, tokenize='porter unicode61');
         DELETE FROM temp.item_fts;
         INSERT INTO temp.item_fts(rowid, title, body)
           SELECT rowid, title, IFNULL(body,'') FROM claims WHERE type IN ('decision','step','question','turn');
         CREATE TEMP TABLE IF NOT EXISTS item_fts_built(v TEXT);
         DELETE FROM temp.item_fts_built;",
    )
    .ok();
    c.execute("INSERT INTO temp.item_fts_built(v) VALUES (?1)", [&version])
        .ok();
}

fn escape_html(text: &str) -> String {
    text.replace('&', "&amp;")
        .replace('<', "&lt;")
        .replace('>', "&gt;")
}

pub fn plain_snippet(html: &str) -> String {
    html.replace("<mark>", "[")
        .replace("</mark>", "]")
        .replace("&amp;", "&")
        .replace("&lt;", "<")
        .replace("&gt;", ">")
}

const KEPT: &[&str] = &["settled", "done", "open", "answered", "looks_done", "doing"];

struct Citing<'a> {
    item: &'a Value,
    dead: bool,
    kept: bool,
    direct: bool,
}

fn weigh(passage: &Value, thread_state: &str, citing: &[Citing<'_>]) -> (f64, Vec<&'static str>) {
    let mut factor = 1.0;
    let mut why = vec![];
    let mut apply = |f: f64, reason: &'static str| {
        factor *= f;
        why.push(reason);
    };
    match thread_state {
        "dropped" => apply(0.6, "thread dropped"),
        "parked" => apply(0.85, "thread parked"),
        _ => {}
    }
    let direct: Vec<&Citing<'_>> = citing.iter().filter(|x| x.direct).collect();
    if direct.iter().any(|x| x.kept) {
        apply(1.3, "cited by a kept item");
    } else if !direct.is_empty() && direct.iter().all(|x| x.dead) {
        apply(0.5, "cited only by rejected or replaced items");
    } else if !direct.is_empty() {
        apply(1.1, "cited by a suggestion");
    } else if citing.iter().any(|x| x.kept) {
        apply(1.1, "same source has a kept item");
    }
    if matches!(passage["kind"].as_str(), Some("note" | "artifact")) {
        factor *= 1.15;
    }
    (factor, why)
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Mode {
    Semantic,
    Text,
}

pub fn search(c: &Connection, q: &str, f: &Filters, mode: Mode) -> Value {
    fn filters<'a>(text: &'a dyn ToSql, f: &'a Filters) -> [&'a dyn ToSql; 6] {
        [text, &f.thread, &f.kind, &f.from, &f.to, &f.state]
    }
    let fts = fts_query(q);
    let (embedded, passages) = crate::embed::coverage(c);
    let mut res = json!({"results": [], "items": [], "mode": "text", "note": "", "embedded": embedded, "passages": passages});
    if fts.is_empty() {
        return res;
    }

    let keyword_sql = format!(
        "SELECT {PASSAGE}, snippet(fts, 0, char(1), char(2), '…', 28) AS snip, bm25(fts) AS score
         FROM fts JOIN chunks ch ON ch.id=fts.rowid JOIN sources s ON s.id=ch.source_id
         WHERE fts MATCH ?1 AND {PASSAGE_FILTER} ORDER BY score, ch.id LIMIT {CANDIDATES}"
    );
    let mut by_keyword = rows(c, &keyword_sql, &filters(&fts, f));
    if by_keyword.is_empty() && fts.contains(' ') {
        let any_word = any_word_query(q);
        if !any_word.is_empty() {
            by_keyword = rows(c, &keyword_sql, &filters(&any_word, f));
        }
    }
    let mut candidates: HashMap<i64, Value> = HashMap::new();
    let mut fused: HashMap<i64, f64> = HashMap::new();
    for (rank, row) in by_keyword.into_iter().enumerate() {
        let id = row["chunk_id"]
            .as_i64()
            .expect("keyword rows carry chunk_id");
        *fused.entry(id).or_insert(0.0) += 1.0 / (RRF_K + rank as f64 + 1.0);
        candidates.insert(id, row);
    }

    if mode == Mode::Text {
        res["note"] = json!("keyword search only (requested)");
    } else {
        match crate::embed::nearest(c, q, CANDIDATES) {
            Err(e) => {
                res["note"] = json!(format!(
                    "keyword search only: the embedding server did not answer ({e}). Check your configured OpenAI-compatible embedding server."
                ));
            }
            Ok(nearest) => {
                res["mode"] = json!("hybrid");
                if embedded < passages {
                    res["note"] =
                        json!(format!("{embedded} of {passages} passages embedded so far"));
                }
                let ids = json!(nearest.iter().map(|x| x.0).collect::<Vec<_>>()).to_string();
                let found = rows(
                    c,
                    &format!(
                        "SELECT {PASSAGE}, '' AS snip FROM chunks ch JOIN sources s ON s.id=ch.source_id
                         WHERE ch.id IN (SELECT value FROM json_each(?1)) AND {PASSAGE_FILTER}"
                    ),
                    &filters(&ids, f),
                );
                let mut by_id: HashMap<i64, Value> = found
                    .into_iter()
                    .map(|r| {
                        (
                            r["chunk_id"].as_i64().expect("chunk rows carry chunk_id"),
                            r,
                        )
                    })
                    .collect();
                let mut rank = 0.0;
                for (id, _) in nearest {
                    if let Some(row) = by_id.remove(&id) {
                        rank += 1.0;
                        *fused.entry(id).or_insert(0.0) += 1.0 / (RRF_K + rank);
                        candidates.entry(id).or_insert(row);
                    }
                }
            }
        }
    }

    let thread_state: HashMap<String, String> = rows(c, "SELECT name, state FROM threads", &[])
        .iter()
        .map(|r| (s(r, "name").to_string(), s(r, "state").to_string()))
        .collect();
    let mut source_ids: Vec<i64> = candidates
        .values()
        .filter_map(|r| r["source_id"].as_i64())
        .collect();
    source_ids.sort_unstable();
    source_ids.dedup();
    let citing_items = rows(
        c,
        "SELECT id, type, title, state, IFNULL(stale,'') AS stale, source_id, chunk_id FROM item
         WHERE source_id IN (SELECT value FROM json_each(?1))",
        &[&json!(source_ids).to_string()],
    );
    let mut ranked: Vec<(f64, i64, Value)> = vec![];
    for (id, mut row) in candidates {
        let source = row["source_id"].as_i64();
        let mut citing: Vec<Citing<'_>> = citing_items
            .iter()
            .filter(|item| item["source_id"].as_i64() == source)
            .map(|item| {
                let dead =
                    s(item, "state") == "rejected" || s(item, "stale").starts_with("superseded");
                Citing {
                    item,
                    dead,
                    kept: !dead && KEPT.contains(&s(item, "state")),
                    direct: item["chunk_id"].as_i64() == Some(id),
                }
            })
            .collect();
        citing.sort_by_key(|x| !x.direct);
        let state = thread_state
            .get(s(&row, "thread"))
            .map_or("", |x| x.as_str());
        let (factor, why) = weigh(&row, state, &citing);
        let snippet = if s(&row, "snip").is_empty() {
            escape_html(&s(&row, "body").chars().take(240).collect::<String>())
        } else {
            escape_html(s(&row, "snip"))
                .replace('\u{1}', "<mark>")
                .replace('\u{2}', "</mark>")
        };
        row["snip"] = json!(snippet);
        row["thread_state"] = json!(state);
        row["why"] = json!(why);
        row["items"] = citing
            .iter()
            .take(3)
            .map(|x| json!({"id": x.item["id"], "type": x.item["type"], "title": x.item["title"], "state": x.item["state"], "dead": x.dead}))
            .collect();
        row.as_object_mut()
            .expect("result row is a JSON object")
            .remove("body");
        ranked.push((fused[&id] * factor, id, row));
    }
    ranked.sort_by(|a, b| b.0.total_cmp(&a.0).then(a.1.cmp(&b.1)));
    res["results"] = ranked.into_iter().take(RESULTS).map(|x| x.2).collect();

    res["items"] = json!(search_items(c, q, f, 20));
    res
}

pub fn search_items(c: &Connection, q: &str, f: &Filters, limit: usize) -> Vec<Value> {
    let fts = fts_query(q);
    if fts.is_empty() {
        return Vec::new();
    }
    refresh_item_index(c);
    let lim = crate::db::sql_int(limit);
    let matching = |fts: &str| {
        let args: [&dyn ToSql; 7] = [&fts, &f.thread, &f.kind, &f.from, &f.to, &f.state, &lim];
        rows(
        c,
        "SELECT n.id, n.type, n.title, n.thread, n.state, (SELECT p.label FROM step_stat p WHERE p.id=n.id) AS label, IFNULL(n.stale,'') AS stale, n.review, IFNULL(n.speaker,'') AS speaker,
                substr(COALESCE(NULLIF(n.asserted_at,''), s.first_ts, n.created, ''),1,10) AS day,
                CASE n.state
                  WHEN 'settled' THEN (SELECT 'may be changed by '||substr(COALESCE(NULLIF(h.asserted_at,''), h.created, ''),1,10)||': '||h.title
                    FROM claims h WHERE h.type='decision' AND h.state='proposed' AND h.review LIKE 'held|%change '||n.id||':%'
                    ORDER BY COALESCE(NULLIF(h.asserted_at,''), h.created) DESC LIMIT 1)
                  WHEN 'superseded' THEN (SELECT 'replaced by '||substr(COALESCE(NULLIF(h.asserted_at,''), h.created, ''),1,10)||': '||h.title
                    FROM claims h WHERE h.id=n.superseded_by)
                END AS newer
         FROM temp.item_fts f JOIN claims n ON n.rowid=f.rowid LEFT JOIN sources s ON s.id=n.source_id
         WHERE item_fts MATCH ?1 AND (?2='' OR n.thread=?2) AND (?3='' OR s.kind=?3)
           AND (?4='' OR substr(IFNULL(s.last_ts,n.created),1,10)>=?4)
           AND (?5='' OR substr(IFNULL(s.last_ts,n.created),1,10)<=?5)
           AND (?6='' OR n.state=?6) AND (n.state!='rejected' OR ?6='rejected')
         ORDER BY (CASE WHEN n.state IN ('settled','done','open','answered','looks_done','doing')
                         AND IFNULL(n.stale,'') NOT LIKE 'superseded%' THEN 0
                        WHEN n.state='proposed' AND IFNULL(n.speaker,'')!='owner' THEN 2 ELSE 1 END),
                  bm25(item_fts, 3.0, 1.0) LIMIT ?7",
        &args,
        )
    };
    let every_word = matching(&fts);
    let any_word = any_word_query(q);
    if every_word.is_empty() && fts.contains(' ') && !any_word.is_empty() {
        return matching(&any_word);
    }
    every_word
}

pub fn shown_state(item: &Value) -> &str {
    match s(item, "label") {
        "" => {}
        "said" => return "said done, not proven",
        "eyes" => return "built, waits for the user to look",
        label => return label,
    }
    if not_checked(s(item, "speaker"), s(item, "state")) {
        "not checked"
    } else {
        s(item, "state")
    }
}

pub fn newer_note(item: &Value) -> String {
    match s(item, "newer") {
        "" => String::new(),
        newer => format!("\n    {newer}"),
    }
}

pub fn print(c: &Connection, q: &str, f: &Filters, mode: Mode) {
    let r = search(c, q, f, mode);
    let note = Some(s(&r, "note"))
        .filter(|n| !n.is_empty())
        .map(|n| format!(" ({n})"))
        .unwrap_or_default();
    println!("mode: {}{note}", s(&r, "mode"));
    for i in r["items"].as_array().expect("search result has items") {
        println!(
            "ITEM [{}] {} {} {}: {}{}",
            s(i, "thread"),
            s(i, "type"),
            if s(i, "stale").starts_with("done|") {
                "done"
            } else {
                shown_state(i)
            },
            s(i, "day"),
            s(i, "title"),
            newer_note(i)
        );
    }
    for x in r["results"]
        .as_array()
        .expect("search result has results")
        .iter()
        .take(10)
    {
        let why: Vec<&str> = x["why"]
            .as_array()
            .into_iter()
            .flatten()
            .filter_map(|w| w.as_str())
            .collect();
        let why = if why.is_empty() {
            String::new()
        } else {
            format!(" | {}", why.join("; "))
        };
        println!(
            "{} | {} | {}{why}\n    {}",
            s(x, "ref"),
            s(x, "locator"),
            x["thread"].as_str().unwrap_or("-"),
            plain_snippet(s(x, "snip")).replace('\n', " ")
        );
    }
}
