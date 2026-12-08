use crate::db::{rows, s};
use rusqlite::Connection;
use serde_json::{Value, json};
use std::collections::{BTreeSet, HashMap, HashSet};

const DAY: &str = "substr(COALESCE(NULLIF(c.asserted_at,''), (SELECT first_ts FROM sources WHERE id=c.source_id), c.created),1,10)";

fn decision_rows(c: &Connection, filter: &str, args: &[&dyn rusqlite::ToSql]) -> Vec<Value> {
    decision_rows_in(c, "('settled','superseded')", filter, args)
}

fn decision_rows_in(
    c: &Connection,
    states: &str,
    filter: &str,
    args: &[&dyn rusqlite::ToSql],
) -> Vec<Value> {
    rows(
        c,
        &format!(
            "SELECT c.id, c.title, c.thread, c.state, ifnull(c.quote,'') AS quote, c.source_id, c.chunk_id,
                    ifnull(c.superseded_by,'') AS superseded_by, {DAY} AS day,
                    (SELECT group_concat(e.name, char(31)) FROM claim_about a JOIN entities e ON e.id=a.entity_id
                      WHERE a.claim_id=c.id) AS subjects
             FROM claims c
             WHERE c.type='decision' AND c.state IN {states} AND {filter}
             ORDER BY day, c.id"
        ),
        args,
    )
    .into_iter()
    .map(|mut r| {
        let subjects: Vec<String> = s(&r, "subjects")
            .split('\u{1f}')
            .filter(|x| !x.is_empty())
            .map(String::from)
            .collect();
        r["subjects"] = json!(subjects);
        r
    })
    .collect()
}

fn links_among(c: &Connection, ids: &[String]) -> Vec<Value> {
    let list = json!(ids).to_string();
    rows(
        c,
        "SELECT k.a, k.b, k.kind, ifnull(k.reason,'') AS reason FROM claim_links k
         WHERE k.kind IN ('changed','restates')
           AND (k.a IN (SELECT value FROM json_each(?1)) OR k.b IN (SELECT value FROM json_each(?1)))",
        &[&list],
    )
}

fn reasons_for(c: &Connection, ids: &[String]) -> HashMap<String, Vec<Value>> {
    let list = json!(ids).to_string();
    let mut out: HashMap<String, Vec<Value>> = HashMap::new();
    for r in rows(
        c,
        "SELECT k.a AS decision, r.id, r.title, ifnull(r.quote,'') AS quote, r.source_id, r.chunk_id
         FROM claim_links k JOIN claims r ON r.id=k.b
         WHERE k.kind='because' AND k.a IN (SELECT value FROM json_each(?1))",
        &[&list],
    ) {
        out.entry(s(&r, "decision").to_string()).or_default().push(r);
    }
    out
}

fn project_rows(c: &Connection, name: &str) -> (Vec<Value>, Vec<Value>) {
    let mine = decision_rows(
        c,
        "(c.thread=?1 OR c.id IN (SELECT a.claim_id FROM claim_about a JOIN entities e ON e.id=a.entity_id WHERE e.name=?1))",
        &[&name],
    );
    let ids: Vec<String> = mine.iter().map(|d| s(d, "id").to_string()).collect();
    let links = links_among(c, &ids);
    let outside: Vec<String> = links
        .iter()
        .flat_map(|l| [s(l, "a").to_string(), s(l, "b").to_string()])
        .filter(|x| !ids.contains(x))
        .collect::<BTreeSet<_>>()
        .into_iter()
        .collect();
    let list = json!(outside).to_string();
    let others = decision_rows(c, "c.id IN (SELECT value FROM json_each(?1))", &[&list]);
    let mut all = mine;
    for mut o in others {
        o["outside"] = json!(true);
        all.push(o);
    }
    (all, links)
}

fn is_live(d: &Value) -> bool {
    s(d, "state") == "settled" && s(d, "superseded_by").is_empty()
}

fn group_heads(all: &[Value], links: &[Value]) -> Vec<usize> {
    let index: HashMap<&str, usize> = all
        .iter()
        .enumerate()
        .map(|(i, d)| (s(d, "id"), i))
        .collect();
    let mut parent: Vec<usize> = (0..all.len()).collect();
    let root = |parent: &mut Vec<usize>, mut x: usize| {
        while parent[x] != x {
            parent[x] = parent[parent[x]];
            x = parent[x];
        }
        x
    };
    for l in links.iter().filter(|l| s(l, "kind") == "restates") {
        if let (Some(&a), Some(&b)) = (index.get(s(l, "a")), index.get(s(l, "b"))) {
            let (ra, rb) = (root(&mut parent, a), root(&mut parent, b));
            parent[ra] = rb;
        }
    }
    let mut members: HashMap<usize, Vec<usize>> = HashMap::new();
    for i in 0..all.len() {
        let r = root(&mut parent, i);
        members.entry(r).or_default().push(i);
    }
    let mut head = vec![0; all.len()];
    for mut group in members.into_values() {
        group.sort_by(|&x, &y| s(&all[x], "day").cmp(s(&all[y], "day")));
        let top = group
            .iter()
            .copied()
            .find(|&m| is_live(&all[m]))
            .unwrap_or(group[group.len() - 1]);
        for m in group {
            head[m] = top;
        }
    }
    head
}

fn linked_from(start: &str, links: &[Value]) -> BTreeSet<String> {
    let mut seen = BTreeSet::new();
    let mut stack = vec![start.to_string()];
    while let Some(cur) = stack.pop() {
        if !seen.insert(cur.clone()) {
            continue;
        }
        for l in links {
            if s(l, "a") == cur {
                stack.push(s(l, "b").to_string());
            }
            if s(l, "b") == cur {
                stack.push(s(l, "a").to_string());
            }
        }
    }
    seen
}

pub fn project(c: &Connection, name: &str, focus: &str) -> Value {
    const STRANDS: usize = 6;
    let (all, links) = project_rows(c, name);
    let index: HashMap<&str, usize> = all
        .iter()
        .enumerate()
        .map(|(i, d)| (s(d, "id"), i))
        .collect();
    let head = group_heads(&all, &links);
    let mut heads: Vec<usize> = vec![];
    for &h in &head {
        if !heads.contains(&h) {
            heads.push(h);
        }
    }
    let arcs: Vec<(usize, usize)> = links
        .iter()
        .filter(|l| s(l, "kind") == "changed")
        .filter_map(|l| {
            let from = head[*index.get(s(l, "b"))?];
            let to = head[*index.get(s(l, "a"))?];
            (from != to).then_some((from, to))
        })
        .collect();
    let chained: HashSet<usize> = arcs.iter().flat_map(|&(a, b)| [a, b]).collect();
    let mut rank: HashMap<&str, usize> = HashMap::new();
    for d in &all {
        for x in d["subjects"]
            .as_array()
            .into_iter()
            .flatten()
            .filter_map(Value::as_str)
        {
            if x != name {
                *rank.entry(x).or_default() += 1;
            }
        }
    }
    let strand_of = |i: usize| -> &str {
        let mut best: Option<&str> = None;
        for x in all[i]["subjects"]
            .as_array()
            .into_iter()
            .flatten()
            .filter_map(Value::as_str)
        {
            if x != name && best.is_none_or(|b| rank[x] > rank[b]) {
                best = Some(x);
            }
        }
        best.unwrap_or(name)
    };
    let subj: HashMap<usize, &str> = heads.iter().map(|&h| (h, strand_of(h))).collect();
    let mut score: Vec<(&str, usize, usize)> = vec![];
    for &h in &heads {
        let k = subj[&h];
        let at = score.iter().position(|x| x.0 == k).unwrap_or_else(|| {
            score.push((k, 0, 0));
            score.len() - 1
        });
        score[at].2 += 1;
        if chained.contains(&h) {
            score[at].1 += 1;
        }
    }
    let newest = links
        .iter()
        .filter(|l| s(l, "kind") == "changed")
        .filter_map(|l| index.get(s(l, "a")).copied())
        .filter(|&i| all[i]["outside"] != json!(true))
        .fold(None::<usize>, |best, i| match best {
            Some(b) if s(&all[b], "day") >= s(&all[i], "day") => Some(b),
            _ => Some(i),
        })
        .map(|i| s(&all[i], "id").to_string());
    let focus = match focus {
        "-" => None,
        "" => newest,
        id => Some(id.to_string()),
    };
    let lit = focus.as_deref().map(|f| linked_from(f, &links));
    let lit_heads: HashSet<usize> = lit
        .iter()
        .flatten()
        .filter_map(|m| index.get(m.as_str()).map(|&i| head[i]))
        .collect();
    let in_lit = |i: usize| lit.as_ref().is_some_and(|l| l.contains(s(&all[i], "id")));
    let on = |i: usize| lit.is_none() || in_lit(i) || lit_heads.contains(&i);
    let mut must: Vec<&str> = vec![];
    for &h in heads.iter().filter(|&&h| lit.is_some() && on(h)) {
        if !must.contains(&subj[&h]) {
            must.push(subj[&h]);
        }
    }
    score.sort_by(|a, b| b.1.cmp(&a.1).then(b.2.cmp(&a.2)));
    let mut strands = must.clone();
    strands.extend(score.iter().map(|x| x.0).filter(|k| !must.contains(k)));
    strands.truncate(STRANDS.max(must.len()));
    let mut nodes: Vec<(usize, &str, bool)> = vec![];
    for &st in &strands {
        let current = heads
            .iter()
            .copied()
            .filter(|&h| subj[&h] == st && all[h]["outside"] != json!(true) && is_live(&all[h]))
            .fold(None::<usize>, |best, h| match best {
                Some(b) if s(&all[b], "day") >= s(&all[h], "day") => Some(b),
                _ => Some(h),
            });
        for &h in heads
            .iter()
            .filter(|&&h| subj[&h] == st && chained.contains(&h))
        {
            nodes.push((h, st, Some(h) == current));
        }
        if let Some(cur) = current.filter(|cur| !chained.contains(cur)) {
            nodes.push((cur, st, true));
        }
    }
    let shown: HashSet<usize> = nodes.iter().map(|n| n.0).collect();
    json!({
        "name": name,
        "focus": focus,
        "strands": strands,
        "nodes": nodes.iter().map(|&(i, strand, now)| {
            let d = &all[i];
            json!({
                "id": d["id"], "title": d["title"], "day": d["day"], "live": is_live(d),
                "outside": d["outside"] == json!(true), "strand": strand, "now": now,
                "on": on(i), "lit": in_lit(i),
            })
        }).collect::<Vec<_>>(),
        "arcs": arcs.iter().filter(|(a, b)| shown.contains(a) && shown.contains(b))
            .map(|&(a, b)| json!({"from": all[a]["id"], "to": all[b]["id"]})).collect::<Vec<_>>(),
    })
}

pub fn chain(c: &Connection, id: &str) -> Value {
    let mut seen: BTreeSet<String> = BTreeSet::from([id.to_string()]);
    let mut frontier = vec![id.to_string()];
    let mut links: Vec<Value> = vec![];
    while let Some(cur) = frontier.pop() {
        for l in rows(
            c,
            "SELECT a, b, kind, ifnull(reason,'') AS reason FROM claim_links
             WHERE kind IN ('changed','restates') AND (a=?1 OR b=?1)",
            &[&cur],
        ) {
            for end in [s(&l, "a"), s(&l, "b")] {
                if seen.insert(end.to_string()) {
                    frontier.push(end.to_string());
                }
            }
            if !links
                .iter()
                .any(|x| x["a"] == l["a"] && x["b"] == l["b"] && x["kind"] == l["kind"])
            {
                links.push(l);
            }
        }
    }
    let ids: Vec<String> = seen.into_iter().collect();
    let list = json!(ids).to_string();
    let mut decisions = decision_rows_in(
        c,
        "('settled','superseded','proposed','rejected')",
        "c.id IN (SELECT value FROM json_each(?1))",
        &[&list],
    );
    let reasons = reasons_for(c, &ids);
    for d in &mut decisions {
        d["because"] = json!(reasons.get(s(d, "id")).cloned().unwrap_or_default());
    }
    json!({"focus": id, "decisions": decisions, "links": links})
}

const LANE_ROWS: usize = 90;

struct Lane {
    id: String,
    title: String,
    thread: String,
    quote: String,
    source_id: Value,
    chunk_id: Value,
    superseded_by: String,
    day: String,
    live: bool,
}

fn moving_projects(c: &Connection) -> Vec<String> {
    rows(
        c,
        "SELECT DISTINCT t.name FROM threads t JOIN entities e ON e.name=t.name AND e.kind='project'
         WHERE t.state='moving'
           AND (EXISTS (SELECT 1 FROM claims c WHERE c.type='decision' AND c.state='settled' AND c.thread=t.name)
             OR EXISTS (SELECT 1 FROM claim_about a JOIN entities x ON x.id=a.entity_id JOIN claims c ON c.id=a.claim_id
                         WHERE x.name=t.name AND c.type='decision' AND c.state='settled'))",
        &[],
    )
    .iter()
    .map(|r| s(r, "name").to_string())
    .collect()
}

fn lane_rows(c: &Connection, threads: &[String]) -> Vec<Lane> {
    let list = json!(threads).to_string();
    rows(
        c,
        &format!(
            "SELECT c.id, c.title, c.thread, c.state, ifnull(c.quote,'') AS quote, c.source_id, c.chunk_id,
                    ifnull(c.superseded_by,'') AS superseded_by, {DAY} AS day
             FROM claims c
             WHERE c.type='decision' AND c.state IN ('settled','superseded')
               AND c.thread IN (SELECT value FROM json_each(?1))"
        ),
        &[&list],
    )
    .into_iter()
    .filter(|r| !s(r, "day").is_empty())
    .map(|r| Lane {
        id: s(&r, "id").to_string(),
        title: s(&r, "title").to_string(),
        thread: s(&r, "thread").to_string(),
        quote: s(&r, "quote").to_string(),
        source_id: r["source_id"].clone(),
        chunk_id: r["chunk_id"].clone(),
        superseded_by: s(&r, "superseded_by").to_string(),
        day: s(&r, "day").to_string(),
        live: s(&r, "state") == "settled" && s(&r, "superseded_by").is_empty(),
    })
    .collect()
}

fn find<'b>(parent: &HashMap<&'b str, &'b str>, x: &'b str) -> &'b str {
    let mut r = x;
    while let Some(&p) = parent.get(r) {
        if p == r {
            break;
        }
        r = p;
    }
    r
}

fn restate_heads<'a>(all: &'a [Lane], links: &'a [Value]) -> HashMap<&'a str, &'a str> {
    let mut parent: HashMap<&str, &str> = all
        .iter()
        .filter(|d| d.live)
        .map(|d| (d.id.as_str(), d.id.as_str()))
        .collect();
    for l in links.iter().filter(|l| s(l, "kind") == "restates") {
        let (a, b) = (s(l, "a"), s(l, "b"));
        if parent.contains_key(a) && parent.contains_key(b) {
            let (ra, rb) = (find(&parent, a), find(&parent, b));
            parent.insert(ra, rb);
        }
    }
    let mut top: HashMap<&str, &Lane> = HashMap::new();
    for d in all.iter().filter(|d| d.live) {
        let root = find(&parent, &d.id);
        let better = top
            .get(root)
            .is_none_or(|t| (d.day.as_str(), d.id.as_str()) < (t.day.as_str(), t.id.as_str()));
        if better {
            top.insert(root, d);
        }
    }
    all.iter()
        .map(|d| {
            let h = if d.live {
                top[find(&parent, &d.id)].id.as_str()
            } else {
                d.id.as_str()
            };
            (d.id.as_str(), h)
        })
        .collect()
}

pub enum Replaced {
    Show,
    Hide,
}

pub fn lanes(c: &Connection, only: &str, replaced: &Replaced) -> Value {
    let moving = moving_projects(c);
    let all = lane_rows(c, &moving);
    let ids: Vec<String> = all.iter().map(|d| d.id.clone()).collect();
    let links = links_among(c, &ids);
    let head = restate_heads(&all, &links);
    let mut why: HashMap<(&str, &str), &str> = HashMap::new();
    for l in links
        .iter()
        .filter(|l| s(l, "kind") == "changed" && !s(l, "reason").is_empty())
    {
        why.entry((s(l, "a"), s(l, "b"))).or_insert(s(l, "reason"));
    }
    let by_id: HashMap<&str, &Lane> = all.iter().map(|d| (d.id.as_str(), d)).collect();
    let next_of = |d: &'_ Lane| -> Option<String> {
        (!d.superseded_by.is_empty()).then(|| {
            head.get(d.superseded_by.as_str())
                .map_or(d.superseded_by.clone(), |h| (*h).to_string())
        })
    };
    let mut older: HashMap<String, Vec<&Lane>> = HashMap::new();
    for d in &all {
        if let Some(n) = next_of(d) {
            older.entry(n).or_default().push(d);
        }
    }
    let mut heads: Vec<&Lane> = all
        .iter()
        .filter(|d| head.get(d.id.as_str()) == Some(&d.id.as_str()))
        .collect();
    heads.sort_by(|a, b| b.day.cmp(&a.day).then_with(|| b.id.cmp(&a.id)));
    let mut seen = BTreeSet::new();
    let order: Vec<&str> = heads
        .iter()
        .map(|d| d.thread.as_str())
        .filter(|t| seen.insert(*t))
        .collect();
    let shown: Vec<&&Lane> = heads
        .iter()
        .filter(|d| {
            (only.is_empty() || d.thread == only) && (matches!(replaced, Replaced::Show) || d.live)
        })
        .collect();
    let brief = |d: &Lane| json!({"id": d.id, "title": d.title, "day": d.day});
    let rows: Vec<Value> = shown
        .iter()
        .take(LANE_ROWS)
        .map(|d| {
            let next = next_of(d);
            let reason = next.as_deref().and_then(|n| {
                why.get(&(d.superseded_by.as_str(), d.id.as_str())).or_else(|| why.get(&(n, d.id.as_str()))).copied()
            });
            let mut old: Vec<&Lane> = older.get(&d.id).cloned().unwrap_or_default();
            old.sort_by(|a, b| a.day.cmp(&b.day).then_with(|| a.id.cmp(&b.id)));
            json!({
                "id": d.id, "title": d.title, "thread": d.thread, "day": d.day, "quote": d.quote,
                "source_id": d.source_id, "chunk_id": d.chunk_id, "live": d.live,
                "next": next, "newer": next.as_deref().and_then(|n| by_id.get(n)).map(|n| brief(n)), "why": reason,
                "older": old.iter().map(|o| json!({"id": o.id, "title": o.title, "day": o.day,
                    "why": why.get(&(d.id.as_str(), o.id.as_str()))})).collect::<Vec<_>>(),
            })
        })
        .collect();
    json!({"order": order, "total": shown.len(), "rows": rows})
}
