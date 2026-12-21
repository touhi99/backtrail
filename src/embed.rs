use crate::config::cfg;
use crate::db::{id64, logw};
use anyhow::Context;
use rusqlite::{Connection, params};
use serde_json::{Value, json};
use std::cmp::{Ordering, Reverse};
use std::collections::BinaryHeap;
use std::time::{Duration, Instant};

const BATCH: usize = 32;
const MAX_CHARS: usize = 3000;

fn fill_hashes(c: &Connection) {
    let todo: Vec<(i64, String)> = c
        .prepare("SELECT id, text FROM chunks WHERE hash IS NULL")
        .expect("prepare query")
        .query_map([], |r| Ok((r.get(0)?, r.get(1)?)))
        .expect("run query")
        .map(|row| row.expect("decode query row"))
        .collect();
    if todo.is_empty() {
        return;
    }
    c.execute_batch("BEGIN IMMEDIATE").ok();
    for (id, t) in todo {
        c.execute(
            "UPDATE chunks SET hash=?2 WHERE id=?1",
            params![id, id64(&t)],
        )
        .ok();
    }
    c.execute_batch("COMMIT").ok();
}

fn make_agent(secs: u64) -> ureq::Agent {
    ureq::Agent::config_builder()
        .timeout_global(Some(Duration::from_secs(secs)))
        .http_status_as_error(false)
        .build()
        .into()
}

#[expect(
    clippy::cast_possible_truncation,
    reason = "embeddings are stored as f32"
)]
fn call(agent: &ureq::Agent, texts: &[String], prefix: &str) -> anyhow::Result<Vec<Vec<f32>>> {
    let e = &cfg().embeddings;
    let input: Vec<String> = texts
        .iter()
        .map(|t| format!("{prefix}{}", t.chars().take(MAX_CHARS).collect::<String>()))
        .collect();
    let endpoint = if e.url.ends_with("/v1") {
        format!("{}/embeddings", e.url)
    } else {
        format!("{}/v1/embeddings", e.url)
    };
    let mut resp = agent
        .post(&endpoint)
        .send_json(json!({"model": e.model, "input": input}))?;
    let status = resp.status();
    if !status.is_success() {
        let body: Value = resp.body_mut().read_json().unwrap_or_default();
        let message = body["error"]["message"].as_str().unwrap_or("no message");
        anyhow::bail!("the embedding server answered {status}: {message}");
    }
    let v: Value = resp.body_mut().read_json()?;
    let rows: Vec<&Value> = if let Some(data) = v["data"].as_array() {
        let mut items: Vec<(usize, &Value)> = data
            .iter()
            .enumerate()
            .map(|(i, item)| {
                let idx = item["index"]
                    .as_u64()
                    .and_then(|n| usize::try_from(n).ok())
                    .unwrap_or(i);
                (idx, &item["embedding"])
            })
            .collect();
        items.sort_by_key(|(idx, _)| *idx);
        items.into_iter().map(|(_, emb)| emb).collect()
    } else if let Some(arr) = v["embeddings"].as_array() {
        arr.iter().collect()
    } else {
        anyhow::bail!("no embeddings in reply");
    };
    if rows.len() != texts.len() {
        anyhow::bail!("embedding count mismatch");
    }
    Ok(rows
        .into_iter()
        .map(|row| {
            let mut f: Vec<f32> = row
                .as_array()
                .map(|a| a.iter().map(|x| x.as_f64().unwrap_or(0.0) as f32).collect())
                .unwrap_or_default();
            let n = f.iter().map(|x| x * x).sum::<f32>().sqrt();
            if n > 0.0 {
                for x in &mut f {
                    *x /= n;
                }
            }
            f
        })
        .collect())
}

#[expect(
    clippy::cast_possible_truncation,
    reason = "each value is scaled into -127..=127 before the cast"
)]
pub fn blob(f: &[f32]) -> Vec<u8> {
    let scale = f.iter().fold(0.0_f32, |m, x| m.max(x.abs()));
    let mut out = scale.to_le_bytes().to_vec();
    out.extend(f.iter().map(|x| {
        let q = if scale > 0.0 {
            (x / scale * 127.0).round()
        } else {
            0.0
        };
        (q as i8).to_le_bytes()[0]
    }));
    out
}

pub fn unblob_f32(b: &[u8]) -> Vec<f32> {
    b.as_chunks::<4>()
        .0
        .iter()
        .map(|x| f32::from_le_bytes([x[0], x[1], x[2], x[3]]))
        .collect()
}

fn score(b: &[u8], q: &[f32]) -> Option<f32> {
    let (head, vals) = b.split_at_checked(4)?;
    if vals.len() != q.len() {
        return None;
    }
    let scale = f32::from_le_bytes(head.try_into().ok()?);
    let dot: f32 = vals
        .iter()
        .zip(q)
        .map(|(v, x)| f32::from(i8::from_le_bytes([*v])) * x)
        .sum();
    Some(dot * scale / 127.0)
}

struct Hit(f32, String);

impl PartialEq for Hit {
    fn eq(&self, o: &Self) -> bool {
        self.0.total_cmp(&o.0) == Ordering::Equal
    }
}
impl Eq for Hit {}
impl PartialOrd for Hit {
    fn partial_cmp(&self, o: &Self) -> Option<Ordering> {
        Some(self.cmp(o))
    }
}
impl Ord for Hit {
    fn cmp(&self, o: &Self) -> Ordering {
        self.0.total_cmp(&o.0)
    }
}

pub fn coverage(c: &Connection) -> (i64, i64) {
    let have = c
        .query_row(
            "SELECT COUNT(*) FROM chunks ch JOIN vec v ON v.hash=ch.hash",
            [],
            |r| r.get(0),
        )
        .unwrap_or(0);
    let all = c
        .query_row("SELECT COUNT(*) FROM chunks", [], |r| r.get(0))
        .unwrap_or(0);
    (have, all)
}

const CLAIM_TEXT: &str = "title||CASE WHEN ifnull(body,'')='' THEN '' ELSE ' '||body END";
const GRAPH_TYPES: &str = "(type IN ('decision','state','rationale') OR type LIKE 'relation:%')";

fn run_claims(c: &Connection, agent: &ureq::Agent, limit: usize) -> anyhow::Result<usize> {
    let e = &cfg().embeddings;
    c.execute(
        "DELETE FROM claim_vec WHERE model!=?1 OR claim_id NOT IN (SELECT id FROM claims)",
        params![e.model],
    )
    .ok();
    let have: std::collections::HashMap<String, String> = c
        .prepare("SELECT claim_id, hash FROM claim_vec")
        .expect("prepare query")
        .query_map([], |r| Ok((r.get(0)?, r.get(1)?)))
        .expect("run query")
        .map(|row| row.expect("decode query row"))
        .collect();
    let todo: Vec<(String, String, String)> = c
        .prepare(&format!(
            "SELECT id, {CLAIM_TEXT} FROM claims WHERE {GRAPH_TYPES}"
        ))
        .expect("prepare query")
        .query_map([], |r| Ok((r.get::<_, String>(0)?, r.get::<_, String>(1)?)))
        .expect("run query")
        .map(|row| row.expect("decode query row"))
        .map(|(id, text)| {
            let h = id64(&text);
            (id, text, h)
        })
        .filter(|(id, _, h)| have.get(id) != Some(h))
        .take(limit)
        .collect();
    for group in todo.chunks(BATCH) {
        let texts: Vec<String> = group.iter().map(|g| g.1.clone()).collect();
        let vs = call(agent, &texts, &e.document_prefix)?;
        c.execute_batch("BEGIN IMMEDIATE").ok();
        for ((id, _, h), v) in group.iter().zip(vs) {
            c.execute(
                "INSERT OR REPLACE INTO claim_vec(claim_id,hash,model,v) VALUES(?1,?2,?3,?4)",
                params![id, h, e.model, blob(&v)],
            )
            .ok();
        }
        c.execute_batch("COMMIT").ok();
    }
    Ok(todo.len())
}

fn run_passages(c: &Connection, agent: &ureq::Agent, limit: usize) -> anyhow::Result<(usize, i64)> {
    let e = &cfg().embeddings;
    fill_hashes(c);
    c.execute("DELETE FROM vec WHERE model!=?1", params![e.model])
        .ok();
    c.execute(
        "DELETE FROM vec WHERE hash NOT IN (SELECT hash FROM chunks WHERE hash IS NOT NULL)",
        [],
    )
    .ok();
    let todo: Vec<(String, String)> = c
        .prepare("SELECT hash, MIN(text) FROM chunks WHERE hash IS NOT NULL AND hash NOT IN (SELECT hash FROM vec) GROUP BY hash LIMIT ?1")
        .expect("prepare query")
        .query_map(params![crate::db::sql_int(limit)], |r| Ok((r.get(0)?, r.get(1)?)))
        .expect("run query")
        .map(|row| row.expect("decode query row"))
        .collect();
    let mut done = 0;
    for group in todo.chunks(BATCH) {
        let texts: Vec<String> = group.iter().map(|g| g.1.clone()).collect();
        let vs = call(agent, &texts, &e.document_prefix)?;
        c.execute_batch("BEGIN IMMEDIATE").ok();
        for ((h, _), v) in group.iter().zip(vs) {
            c.execute(
                "INSERT OR REPLACE INTO vec(hash,model,v) VALUES(?1,?2,?3)",
                params![h, e.model, blob(&v)],
            )
            .ok();
        }
        c.execute_batch("COMMIT").ok();
        done += group.len();
    }
    let pending: i64 = c
        .query_row(
            "SELECT COUNT(DISTINCT hash) FROM chunks WHERE hash NOT IN (SELECT hash FROM vec)",
            [],
            |r| r.get(0),
        )
        .unwrap_or(0);
    Ok((done, pending))
}

pub fn run(c: &Connection, limit: usize) -> anyhow::Result<(usize, i64)> {
    let agent = make_agent(120);
    run_claims(c, &agent, limit)?;
    run_passages(c, &agent, limit)
}

pub fn run_cli(c: &Connection, limit: usize) {
    let t = Instant::now();
    let agent = make_agent(120);
    match run_claims(c, &agent, limit)
        .and_then(|k| run_passages(c, &agent, limit).map(|(n, left)| (k, n, left)))
    {
        Ok((k, n, left)) => {
            println!(
                "embedded {k} claims and {n} passages in {:.1}s, {left} passages pending",
                t.elapsed().as_secs_f32()
            );
            if n > 0 {
                logw(
                    c,
                    "embed",
                    "embed",
                    &cfg().embeddings.model,
                    &format!("{n} passages"),
                );
            }
        }
        Err(e) => {
            eprintln!("embed: {e}");
            std::process::exit(1);
        }
    }
}

pub fn query_vec(q: &str) -> anyhow::Result<Vec<f32>> {
    static AGENT: std::sync::OnceLock<ureq::Agent> = std::sync::OnceLock::new();
    let agent = AGENT.get_or_init(|| make_agent(4));
    call(agent, &[q.to_string()], &cfg().embeddings.query_prefix)?
        .pop()
        .context("empty reply")
}

fn best(c: &Connection, sql: &str, qv: &[f32], k: usize) -> anyhow::Result<Vec<(String, f32)>> {
    let mut best: BinaryHeap<Reverse<Hit>> = BinaryHeap::with_capacity(k + 1);
    let mut st = c.prepare(sql)?;
    let mut rows = st.query([])?;
    while let Some(r) = rows.next()? {
        let Some(s) = score(r.get_ref(1)?.as_blob()?, qv) else {
            continue;
        };
        if best.len() < k || best.peek().is_some_and(|w| s > w.0.0) {
            best.push(Reverse(Hit(s, r.get_ref(0)?.as_str()?.to_string())));
            if best.len() > k {
                best.pop();
            }
        }
    }
    let mut out: Vec<(String, f32)> = best
        .into_iter()
        .map(|Reverse(Hit(s, key))| (key, s))
        .collect();
    out.sort_by(|a, b| b.1.total_cmp(&a.1));
    Ok(out)
}

pub fn claim_similarity(c: &Connection, id: &str, qv: &[f32]) -> Option<f32> {
    let b: Vec<u8> = c
        .query_row(
            "SELECT v FROM claim_vec WHERE claim_id=?1",
            params![id],
            |r| r.get(0),
        )
        .ok()?;
    score(&b, qv)
}

pub fn passage_similarity(c: &Connection, chunk: i64, qv: &[f32]) -> Option<f32> {
    let b: Vec<u8> = c
        .query_row(
            "SELECT v.v FROM chunks ch JOIN vec v ON v.hash=ch.hash WHERE ch.id=?1",
            params![chunk],
            |r| r.get(0),
        )
        .ok()?;
    score(&b, qv)
}

pub fn nearest_claims(c: &Connection, qv: &[f32], k: usize) -> anyhow::Result<Vec<(String, f32)>> {
    best(c, "SELECT claim_id, v FROM claim_vec", qv, k)
}

pub fn nearest(c: &Connection, q: &str, k: usize) -> anyhow::Result<Vec<(i64, f32)>> {
    let qv = query_vec(q)?;
    let mut lookup = c.prepare_cached("SELECT id FROM chunks WHERE hash=?1")?;
    let mut scored = vec![];
    for (hash, s) in best(c, "SELECT hash, v FROM vec", &qv, k)? {
        for id in lookup.query_map(params![hash], |r| r.get::<_, i64>(0))? {
            scored.push((id?, s));
        }
    }
    scored.sort_by(|a, b| b.1.total_cmp(&a.1));
    scored.truncate(k);
    Ok(scored)
}
