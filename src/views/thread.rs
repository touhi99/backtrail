use super::{decided, gist};
use crate::config::cfg;
use crate::db::{rows, s, strings};
use regex::Regex;
use rusqlite::{Connection, ToSql};
use serde_json::{Map, Value, json};
use std::collections::{BTreeMap, HashMap, HashSet};
use std::sync::{LazyLock, Mutex, OnceLock};

const OPEN: [&str; 4] = ["eyes", "doing", "open", "suggested"];
const FINISHED: [&str; 4] = ["proven", "confirmed", "quoted", "said"];
const PAGE_MADE: usize = 12;
const PAGE_CHANGES: usize = 5;
const CHAPTER_CHANGES: usize = 8;

struct Light {
    id: String,
    kind: String,
    state: String,
    label: String,
    title: String,
    origin: String,
    stale: String,
    created: String,
    updated: Option<String>,
    source_ts: Option<String>,
    has_answer: bool,
}

impl Light {
    fn day(&self) -> &str {
        day(self.source_ts.as_deref().unwrap_or(&self.created))
    }
    fn open(&self) -> Option<usize> {
        OPEN.iter().position(|x| *x == self.label)
    }
    fn finished(&self) -> Option<usize> {
        FINISHED.iter().position(|x| *x == self.label)
    }
    fn built_on<'a>(&'a self, last: &'a str) -> &'a str {
        let u = day(self.updated.as_deref().unwrap_or(&self.created));
        if !last.is_empty() && u > last {
            last
        } else {
            u
        }
    }
}

fn day(t: &str) -> &str {
    t.get(..10).unwrap_or(t)
}

fn opt<'a>(v: &'a Value, key: &str) -> Option<&'a str> {
    v[key].as_str()
}

fn words(t: &str) -> HashSet<String> {
    t.to_lowercase()
        .split(|ch: char| !ch.is_alphanumeric())
        .filter(|w| w.chars().count() > 2)
        .map(str::to_string)
        .collect()
}

fn similar(a: &str, b: &str) -> f64 {
    let (a, b) = (words(a), words(b));
    let shared = a.intersection(&b).count() as f64;
    shared / a.len().min(b.len()).max(1) as f64
}

fn is_you(speaker: &str) -> bool {
    speaker == "owner" || speaker == "you"
}

fn ids(v: &Value) -> Vec<&str> {
    v.as_array()
        .map(|a| a.iter().filter_map(Value::as_str).collect())
        .unwrap_or_default()
}

fn window<T: Clone>(all: &[T], offset: usize, limit: usize) -> Vec<T> {
    all.iter().skip(offset).take(limit).cloned().collect()
}

#[derive(Clone, Copy)]
enum Claims {
    All,
    Superseded,
}

struct Project<'a> {
    c: &'a Connection,
    name: &'a str,
    family: Vec<String>,
}

impl<'a> Project<'a> {
    fn new(c: &'a Connection, name: &'a str) -> Self {
        let mut family = vec![name.to_string()];
        family.extend(strings(
            c,
            "SELECT name FROM thread_stat WHERE parent=?1 ORDER BY last DESC",
            &[&name],
        ));
        Project { c, name, family }
    }

    fn gather(&self, sql: &str) -> Vec<Value> {
        self.family
            .iter()
            .flat_map(|t| {
                let mut v = rows(self.c, sql, &[t]);
                if t != self.name {
                    for r in &mut v {
                        r["sub"] = json!(t);
                    }
                }
                v
            })
            .collect()
    }

    fn light(&self) -> Vec<Light> {
        let mut st = self
            .c
            .prepare(
                "SELECT n.id, n.type, n.state, n.title, n.origin, ifnull(n.stale,''), ifnull(n.created,''),
                        n.updated, s.last_ts, n.answer IS NOT NULL, ifnull(p.label,'')
                 FROM claims n LEFT JOIN sources s ON s.id=n.source_id LEFT JOIN step_stat p ON p.id=n.id
                 WHERE n.thread=?1 AND n.type IN ('decision','step','question','turn')",
            )
            .expect("light items query");
        let mut out = Vec::new();
        for t in &self.family {
            let found = st
                .query_map([t], |r| {
                    Ok(Light {
                        id: r.get(0)?,
                        kind: r.get(1)?,
                        state: r.get(2)?,
                        title: r.get(3)?,
                        origin: r.get(4)?,
                        stale: r.get(5)?,
                        created: r.get(6)?,
                        updated: r.get(7)?,
                        source_ts: r.get(8)?,
                        has_answer: r.get(9)?,
                        label: r.get(10)?,
                    })
                })
                .expect("run light items");
            out.extend(found.map(|x| x.expect("decode light item")));
        }
        out.sort_by(|a, b| a.created.cmp(&b.created));
        out
    }

    fn full(&self, want: &[&str]) -> Vec<Value> {
        if want.is_empty() {
            return Vec::new();
        }
        let mut by: HashMap<String, Value> = HashMap::new();
        for chunk in want.chunks(400) {
            let marks = vec!["?"; chunk.len()].join(",");
            let args: Vec<&dyn ToSql> = chunk.iter().map(|x| x as &dyn ToSql).collect();
            for r in rows(
                self.c,
                &format!("SELECT * FROM item WHERE id IN ({marks})"),
                &args,
            ) {
                by.insert(s(&r, "id").to_string(), r);
            }
            for e in rows(
                self.c,
                &format!(
                    "SELECT k.a AS a, k.kind AS kind, k.reason AS reason, b.id AS id, b.title AS title,
                            b.body AS body, b.state AS state
                     FROM claim_edges k JOIN claims b ON b.id=k.b
                     WHERE k.a IN ({marks}) AND k.kind IN ('considered','depends_on')
                     ORDER BY b.title"
                ),
                &args,
            ) {
                let Some(it) = by.get_mut(s(&e, "a")) else {
                    continue;
                };
                let key = if s(&e, "kind") == "considered" { "also" } else { "blocked_by" };
                if !it[key].is_array() {
                    it[key] = json!([]);
                }
                if let Some(list) = it[key].as_array_mut() {
                    list.push(json!({"id": s(&e, "id"), "title": s(&e, "title"), "body": s(&e, "body"),
                                     "state": s(&e, "state"), "reason": s(&e, "reason")}));
                }
            }
        }
        want.iter()
            .filter_map(|id| by.get(*id).cloned())
            .map(|mut r| {
                crate::proof::attach(self.c, &mut r);
                let t = s(&r, "thread").to_string();
                if t != self.name {
                    r["sub"] = json!(t);
                }
                r
            })
            .collect()
    }

    fn sources(&self) -> Vec<Value> {
        let mut v = self.gather(
            "SELECT id, ref, kind, title, first_ts, last_ts, nchunks FROM sources WHERE thread=?1",
        );
        v.sort_by(|a, b| {
            s(b, "last_ts")
                .cmp(s(a, "last_ts"))
                .then_with(|| a["id"].as_i64().cmp(&b["id"].as_i64()))
        });
        v
    }

    fn claims(&self, which: Claims) -> Vec<Value> {
        let only = match which {
            Claims::All => "",
            Claims::Superseded => "AND f.status='superseded'",
        };
        let marks = vec!["?"; self.family.len()].join(",");
        let args: Vec<&dyn ToSql> = self.family.iter().map(|t| t as &dyn ToSql).collect();
        let mut v = rows(
            self.c,
            &format!(
                "SELECT DISTINCT f.id, f.type, f.status, f.speaker, substr(f.asserted_at,1,10) AS d, f.text, f.quote AS q,
                        (SELECT title FROM claims WHERE id=f.superseded_by) AS newer, src.thread AS t
                 FROM entities e JOIN claim_about a ON a.entity_id=e.id JOIN fact f ON f.id=a.claim_id
                 JOIN sources src ON src.id=f.source_id
                 WHERE e.name IN ({marks}) AND src.thread=e.name
                   AND f.type='decision' AND f.status!='retracted' {only}"
            ),
            &args,
        );
        for r in &mut v {
            let t = s(r, "t").to_string();
            if t != self.name {
                r["sub"] = json!(t);
            }
        }
        v.sort_by(|a, b| {
            s(a, "d")
                .cmp(s(b, "d"))
                .then_with(|| s(a, "id").cmp(s(b, "id")))
        });
        v
    }

    fn artifacts(&self) -> Vec<Value> {
        let mut v: Vec<Value> = self
            .family
            .iter()
            .flat_map(|t| cached_artifacts(self.c, t))
            .collect();
        v.sort_by(|a, b| {
            s(b, "ts")
                .cmp(s(a, "ts"))
                .then_with(|| s(a, "id").cmp(s(b, "id")))
        });
        v
    }

    fn prs(&self) -> Vec<Value> {
        let owned: Vec<String> = crate::prs::homes(self.c)
            .into_iter()
            .filter(|h| self.family.contains(&h.thread))
            .map(|h| h.repo)
            .collect();
        if owned.is_empty() {
            return Vec::new();
        }
        let marks = vec!["?"; owned.len()].join(",");
        let args: Vec<&dyn ToSql> = owned.iter().map(|r| r as &dyn ToSql).collect();
        let mut seen = HashSet::new();
        rows(
            self.c,
            &format!(
                "SELECT repo, number, url, ts, source, ifnull(state,'') AS state, ifnull(merged_on,'') AS merged_on,
                        ifnull(title,'') AS title, opened_here
                 FROM session_pr
                 WHERE repo IN ({marks})
                 ORDER BY ts DESC"
            ),
            &args,
        )
        .into_iter()
        .filter(|p| seen.insert(s(p, "url").to_string()))
        .collect()
    }
}

#[derive(Clone, Copy)]
enum Said<'a> {
    Decision(&'a str),
    Answer(&'a str),
    Claim(&'a Value),
}

#[derive(Clone)]
struct Settled<'a> {
    text: String,
    said: Said<'a>,
    you: bool,
    ok: bool,
    day: String,
}

fn settled<'a>(items: &'a [Light], claims: &'a [Value]) -> Vec<Settled<'a>> {
    let mut out: Vec<Settled<'a>> = Vec::new();
    let mut seen = HashSet::new();
    let mut add = |x: Settled<'a>| {
        if seen.insert(x.text.to_lowercase()) {
            out.push(x);
        }
    };
    let live: Vec<&Light> = items
        .iter()
        .filter(|i| !matches!(i.state.as_str(), "proposed" | "rejected" | "parked"))
        .collect();
    for i in live
        .iter()
        .filter(|i| i.kind == "decision" && !i.stale.starts_with("superseded"))
    {
        add(Settled {
            text: i.title.clone(),
            said: Said::Decision(&i.id),
            you: i.origin == "owner",
            ok: true,
            day: day(&i.created).to_string(),
        });
    }
    for i in live
        .iter()
        .filter(|i| i.kind == "question" && i.state != "open" && i.has_answer)
    {
        add(Settled {
            text: i.title.clone(),
            said: Said::Answer(&i.id),
            you: i.origin != "owner",
            ok: true,
            day: day(&i.created).to_string(),
        });
    }
    let decisions = || claims.iter().filter(|c| s(c, "type") == "decision");
    for c in decisions().filter(|c| s(c, "status") == "active") {
        add(Settled {
            text: s(c, "text").to_string(),
            said: Said::Claim(c),
            you: is_you(s(c, "speaker")),
            ok: true,
            day: s(c, "d").to_string(),
        });
    }
    let mut proposed: Vec<&Value> = decisions()
        .filter(|c| s(c, "status") == "proposed")
        .collect();
    proposed.sort_by(|a, b| {
        is_you(s(b, "speaker"))
            .cmp(&is_you(s(a, "speaker")))
            .then_with(|| s(b, "d").cmp(s(a, "d")))
    });
    for c in proposed {
        add(Settled {
            text: s(c, "text").to_string(),
            said: Said::Claim(c),
            you: is_you(s(c, "speaker")),
            ok: false,
            day: s(c, "d").to_string(),
        });
    }
    out
}

fn settled_rows(p: &Project<'_>, list: &[Settled<'_>]) -> Vec<Value> {
    let want: Vec<&str> = list
        .iter()
        .filter_map(|x| match x.said {
            Said::Decision(id) | Said::Answer(id) => Some(id),
            Said::Claim(_) => None,
        })
        .collect();
    let full: HashMap<String, Value> = p
        .full(&want)
        .into_iter()
        .map(|r| (s(&r, "id").to_string(), r))
        .collect();
    list.iter()
        .map(|x| {
            let (quote, answer, item) = match x.said {
                Said::Decision(id) => {
                    let it = full.get(id).cloned().unwrap_or(Value::Null);
                    (it["quote"].clone(), false, it)
                }
                Said::Answer(id) => (full.get(id).map_or(Value::Null, |it| it["answer"].clone()), true, Value::Null),
                Said::Claim(c) => (c["q"].clone(), false, Value::Null),
            };
            json!({"text": x.text, "quote": quote, "you": x.you, "ok": x.ok, "day": x.day, "answer": answer, "item": item})
        })
        .collect()
}

fn version_parts(version: &str) -> Vec<u64> {
    version.split('.').filter_map(|x| x.parse().ok()).collect()
}

fn releases(merged: &[&Value]) -> Vec<Value> {
    let mut sizes: BTreeMap<&str, usize> = BTreeMap::new();
    for p in merged {
        *sizes.entry(s(p, "repo")).or_default() += 1;
    }
    let main = sizes
        .into_iter()
        .find(|x| x.1 * 2 > merged.len())
        .map_or("", |x| x.0);
    let mut last_of_day: BTreeMap<&str, (Vec<u64>, &str)> = BTreeMap::new();
    for p in merged.iter().rev().filter(|p| s(p, "repo") == main) {
        let title = opt(p, "raw").unwrap_or_else(|| s(p, "title"));
        if let Some(version) = release_version(title) {
            last_of_day.insert(day(s(p, "merged_on")), (version_parts(version), title));
        }
    }
    let mut top = Vec::new();
    let mut flags = Vec::new();
    for (on, (version, title)) in last_of_day {
        if version > top {
            let tag = version
                .iter()
                .map(u64::to_string)
                .collect::<Vec<_>>()
                .join(".");
            flags.push(json!({"day": on, "tag": format!("v{tag}"), "title": title}));
            top = version;
        }
    }
    flags.reverse();
    flags
}

fn merged(done: &[crate::changes::Change], opened: Vec<Value>) -> Vec<Value> {
    let known: HashSet<&str> = done.iter().map(|x| x.url.as_str()).collect();
    let rest = opened
        .into_iter()
        .filter(|p| !known.contains(s(p, "url")) && !crate::changes::is_upkeep(s(p, "title")));
    let mut all: Vec<Value> = done
        .iter()
        .filter(|x| !x.url.is_empty())
        .map(crate::changes::Change::merged)
        .chain(rest)
        .collect();
    all.sort_by(|a, b| s(b, "merged_on").cmp(s(a, "merged_on")));
    all
}

fn made(sources: &[Value]) -> Vec<Value> {
    let mut v: Vec<Value> = sources
        .iter()
        .filter(|x| matches!(s(x, "kind"), "artifact" | "commit"))
        .filter_map(|x| {
            let (a, b) = if s(x, "kind") == "commit" { ("last_ts", "first_ts") } else { ("first_ts", "last_ts") };
            let t = opt(x, a).or_else(|| opt(x, b))?;
            Some(json!({"day": day(t), "title": s(x, "title"), "id": x["id"], "kind": s(x, "kind"), "n": x["nchunks"].as_i64().unwrap_or(0)}))
        })
        .collect();
    v.sort_by(|a, b| {
        s(b, "day")
            .cmp(s(a, "day"))
            .then_with(|| a["id"].as_i64().cmp(&b["id"].as_i64()))
    });
    v
}

fn list_ids<'a>(items: &'a [Light], list: &str) -> Vec<&'a str> {
    let mut v: Vec<&Light> = match list {
        "open" => items.iter().filter(|i| i.open().is_some()).collect(),
        "done" => items.iter().filter(|i| i.finished().is_some()).collect(),
        "asks" => items
            .iter()
            .filter(|i| i.kind == "question" && i.state == "open" && i.origin == "owner")
            .collect(),
        "proposed" => items
            .iter()
            .filter(|i| i.state == "proposed" && i.finished().is_none())
            .collect(),
        "rejected" => items
            .iter()
            .filter(|i| {
                matches!(i.state.as_str(), "rejected" | "parked")
                    || (i.state == "superseded" && i.kind != "decision")
            })
            .collect(),
        _ => Vec::new(),
    };
    match list {
        "open" => v.sort_by_key(|i| i.open()),
        "done" => v.sort_by(|a, b| {
            a.finished().cmp(&b.finished()).then_with(|| {
                b.updated
                    .as_deref()
                    .unwrap_or("")
                    .cmp(a.updated.as_deref().unwrap_or(""))
            })
        }),
        "proposed" => v.sort_by(|a, b| {
            let t = |i: &Light| i.source_ts.clone().unwrap_or_else(|| i.created.clone());
            t(b).cmp(&t(a))
        }),
        _ => {}
    }
    v.into_iter().map(|i| i.id.as_str()).collect()
}

fn chapter_of(chs: &[Value], d: &str) -> Option<usize> {
    if chs.is_empty() || d.is_empty() {
        return None;
    }
    if let Some(k) = chs
        .iter()
        .position(|c| d >= s(c, "from") && d <= s(c, "to"))
    {
        return Some(k);
    }
    Some(chs.iter().rposition(|c| s(c, "from") <= d).unwrap_or(0))
}

fn release_version(title: &str) -> Option<&str> {
    static OWN_RELEASE: LazyLock<Regex> = LazyLock::new(|| {
        Regex::new(
            r"(?x)
            ^(?:[\w-]+\s)?v?(\d+\.\d+\.\d+)(?::|$)
            | (?i:\brelease)\s+v?(\d+\.\d+\.\d+)$
            | [(;,]\s*v?(\d+\.\d+\.\d+)\)$",
        )
        .expect("regex literal is valid")
    });
    let found = OWN_RELEASE.captures(title.trim())?;
    found.iter().skip(1).flatten().next().map(|m| m.as_str())
}

fn climb(
    items: &[Light],
    away: &HashSet<&str>,
    prs: &[Value],
    sources: &[Value],
    recap: &Value,
    last: &str,
) -> Value {
    fn add(m: &mut BTreeMap<String, i64>, d: &str) {
        if d > "2000" {
            *m.entry(d.to_string()).or_default() += 1;
        }
    }
    let mut made: BTreeMap<String, i64> = BTreeMap::new();
    let mut decided: BTreeMap<String, i64> = BTreeMap::new();
    for i in items.iter().filter(|i| !away.contains(i.id.as_str())) {
        if i.finished().is_some() {
            add(&mut made, i.built_on(last));
        }
        if i.kind == "decision" && i.state == "settled" {
            add(&mut decided, i.day());
        }
    }
    let merged: Vec<&Value> = prs
        .iter()
        .filter(|p| s(p, "state") == "MERGED" && !s(p, "merged_on").is_empty() && p["number"] != 0)
        .collect();
    for p in &merged {
        add(&mut made, day(s(p, "merged_on")));
    }
    for x in sources
        .iter()
        .filter(|x| s(x, "kind") == "session" && s(x, "first_ts") > "2000")
    {
        add(&mut made, day(s(x, "first_ts")));
    }
    let releases = releases(&merged);
    let first = Some(s(recap, "first"))
        .filter(|x| !x.is_empty())
        .map(str::to_string)
        .or_else(|| made.keys().next().cloned())
        .unwrap_or_else(|| last.to_string());
    json!({"first": first, "last": last, "made": made, "decided": decided, "releases": releases})
}

fn pick_next<'a>(items: &'a [Light], r: &Value, away: &HashSet<&str>) -> Vec<&'a str> {
    let by: HashMap<&str, &Light> = items.iter().map(|i| (i.id.as_str(), i)).collect();
    let wanted: Vec<&Light> = ids(&r["next"])
        .into_iter()
        .filter_map(|id| by.get(id).copied())
        .filter(|i| i.open().is_some() || (i.kind != "step" && i.state == "proposed"))
        .collect();
    let picked: HashSet<&str> = wanted.iter().map(|i| i.id.as_str()).collect();
    let typed = |i: &Light| i.origin == "owner";
    let mut rest: Vec<&Light> = items
        .iter()
        .filter(|i| i.open().is_some_and(|at| OPEN[at] != "suggested"))
        .filter(|i| !away.contains(i.id.as_str()) && !picked.contains(i.id.as_str()))
        .collect();
    rest.sort_by(|a, b| {
        (a.state != "doing")
            .cmp(&(b.state != "doing"))
            .then_with(|| b.created.cmp(&a.created))
    });
    let mut all: Vec<&Light> = wanted.into_iter().chain(rest).collect();
    all.sort_by_key(|i| !typed(i));
    all.into_iter().take(3).map(|i| i.id.as_str()).collect()
}

fn refs(r: &Value) -> Vec<&str> {
    let mut v = Vec::new();
    for p in r["parts"].as_array().into_iter().flatten() {
        v.extend(ids(&p["steps"]));
        v.extend(ids(&p["decisions"]));
    }
    for k in ["rules", "elsewhere"] {
        v.extend(
            r[k].as_array()
                .into_iter()
                .flatten()
                .filter_map(|x| opt(x, "id")),
        );
    }
    v.extend(ids(&r["next"]));
    v.extend(
        r["chapters"]
            .as_array()
            .into_iter()
            .flatten()
            .filter_map(|c| opt(c, "turn"))
            .filter(|t| !t.is_empty()),
    );
    let mut seen = HashSet::new();
    v.retain(|id| seen.insert(*id));
    v
}

fn focus_of(p: &Project<'_>, items: &[Light], id: &str) -> Value {
    let Some(i) = items.iter().find(|i| i.id == id) else {
        return Value::Null;
    };
    let at = |list: &str| {
        list_ids(items, list)
            .iter()
            .position(|x| *x == id)
            .unwrap_or(0)
    };
    let (tab, list, at) = if i.state == "proposed" && i.finished().is_none() && i.open().is_none() {
        ("suggestions", "proposed", at("proposed"))
    } else if matches!(i.state.as_str(), "rejected" | "parked")
        || (i.state == "superseded" && i.kind != "decision")
    {
        ("suggestions", "rejected", at("rejected"))
    } else if i.kind == "decision" {
        let claims = p.claims(Claims::All);
        let k = settled(items, &claims)
            .iter()
            .position(|x| matches!(x.said, Said::Decision(d) if d == id))
            .unwrap_or(0);
        ("decisions", "settled", k)
    } else if i.kind == "step" {
        let list = if i.finished().is_some() {
            "done"
        } else {
            "open"
        };
        ("steps", list, at(list))
    } else {
        ("steps", "asks", at("asks"))
    };
    json!({"tab": tab, "list": list, "at": at, "id": id})
}

pub fn page(c: &Connection, name: &str, item: &str) -> Value {
    let Some(thread) = rows(c, "SELECT * FROM thread_stat WHERE name=?1", &[&name])
        .into_iter()
        .next()
    else {
        return json!({"thread": null});
    };
    let p = Project::new(c, name);
    let children = rows(
        c,
        "SELECT * FROM thread_stat WHERE parent=?1 ORDER BY last DESC",
        &[&name],
    );
    let recap = crate::recap::view(c, name);
    let r = &recap["recap"];
    let last = Some(s(&recap, "last"))
        .filter(|x| !x.is_empty())
        .unwrap_or_else(|| day(s(&thread, "last")))
        .to_string();
    let away: HashSet<&str> = r["elsewhere"]
        .as_array()
        .into_iter()
        .flatten()
        .filter_map(|e| opt(e, "id"))
        .collect();
    let items = p.light();
    let sources = p.sources();
    let done = crate::changes::of(c, &p.family);
    let prs = merged(&done, p.prs());
    let written = s(&recap, "written");
    let newer = !written.is_empty() && done.first().is_some_and(|x| x.at.as_str() > written);
    let artifacts = p.artifacts();
    let claims = p.claims(Claims::Superseded);

    let start = Some(s(&recap, "first"))
        .filter(|x| !x.is_empty())
        .map(str::to_string)
        .or_else(|| {
            let sessions = sources
                .iter()
                .filter(|x| s(x, "kind") == "session" && s(x, "first_ts") > "2000")
                .map(|x| day(s(x, "first_ts")));
            let decided = items
                .iter()
                .filter(|i| i.kind == "decision" && i.state == "settled")
                .map(Light::day)
                .filter(|d| *d > "2000");
            sessions.chain(decided).min().map(str::to_string)
        });

    let chs: Vec<Value> = r["chapters"].as_array().cloned().unwrap_or_default();
    let mut groups: Vec<(Vec<&str>, Vec<&str>)> = vec![(Vec::new(), Vec::new()); chs.len()];
    for i in items.iter().filter(|i| !away.contains(i.id.as_str())) {
        let Some(k) = chapter_of(&chs, i.day()) else {
            continue;
        };
        if i.finished().is_some() {
            groups[k].0.push(&i.id);
        }
        if i.kind == "decision" && i.state == "settled" && i.id != s(&chs[k], "turn") {
            groups[k].1.push(&i.id);
        }
    }
    let chapters: Vec<Value> = groups
        .iter()
        .enumerate()
        .map(|(k, (built, decided))| {
            let in_k = |d: &str| chapter_of(&chs, day(d)) == Some(k);
            let merged: Vec<&Value> = prs
                .iter()
                .filter(|x| s(x, "state") == "MERGED")
                .filter(|x| {
                    in_k(
                        Some(s(x, "merged_on"))
                            .filter(|m| !m.is_empty())
                            .unwrap_or_else(|| s(x, "ts")),
                    )
                })
                .collect();
            let arts: Vec<Value> = artifacts
                .iter()
                .filter(|a| !s(a, "title").is_empty() && in_k(s(a, "ts")))
                .take(6)
                .cloned()
                .collect();
            json!({
                "built": {"n": built.len(), "top": p.full(&built[..built.len().min(6)])},
                "decided": {"n": decided.len(), "top": p.full(&decided[..decided.len().min(6)])},
                "prs": merged.iter().take(CHAPTER_CHANGES).collect::<Vec<_>>(), "merged": merged.len(), "arts": arts,
            })
        })
        .collect();

    let turns: Vec<Value> = claims
        .iter()
        .filter(|x| s(x, "type") == "decision" && s(x, "status") == "superseded")
        .filter(|x| opt(x, "newer").is_some_and(|n| similar(s(x, "text"), n) < 0.6))
        .map(|x| json!({"day": s(x, "d"), "old": s(x, "text"), "new": s(x, "newer")}))
        .collect::<Vec<_>>()
        .into_iter()
        .rev()
        .take(4)
        .collect();

    let refs: Map<String, Value> = p
        .full(&refs(r))
        .into_iter()
        .map(|x| (s(&x, "id").to_string(), x))
        .collect();
    let made = made(&sources);
    let count = |list: &str| list_ids(&items, list).len();
    let counts = json!({
        "steps": items.iter().filter(|i| i.open().is_some() || i.finished().is_some()).count(),
        "done": items.iter().filter(|i| matches!(i.label.as_str(), "proven" | "confirmed" | "quoted")).count(),
        "said": items.iter().filter(|i| i.label == "said").count(), "open": count("open"), "asks": count("asks"),
        "proposed": count("proposed"), "rejected": count("rejected"),
        "sources": sources.len(), "artifacts": artifacts.len(), "made": made.len(),
    });
    let fallback = r.is_null() || r["rules"].as_array().is_none_or(Vec::is_empty);
    let mut decisions: Vec<Value> = p
        .family
        .iter()
        .filter(|_| fallback)
        .flat_map(|t| {
            let mut v = decided(c, t, 8);
            if t != name {
                for x in &mut v {
                    x["sub"] = json!(t);
                }
            }
            v
        })
        .collect();
    decisions.sort_by(|a, b| s(b, "day").cmp(s(a, "day")));
    decisions.truncate(8);

    json!({
        "thread": thread, "children": children, "agent": agent_start(name), "decided": decisions,
        "recap": recap, "last": last, "start": start, "refs": refs,
        "next": p.full(&pick_next(&items, r, &away)),
        "climb": climb(&items, &away, &prs, &sources, &recap, &last),
        "chapters": chapters, "turns": turns,
        "made": window(&made, 0, PAGE_MADE), "counts": counts,
        "changes": {"total": done.len(), "newer": newer,
                    "top": done.iter().filter(|x| !x.upkeep).take(PAGE_CHANGES).map(crate::changes::Change::row).collect::<Vec<_>>()},
        "focus": if item.is_empty() { Value::Null } else { focus_of(&p, &items, item) },
    })
}

pub fn list(c: &Connection, name: &str, list: &str, offset: usize, limit: usize) -> Value {
    let p = Project::new(c, name);
    let limit = limit.clamp(1, 500);
    let (total, out) = match list {
        "open" | "done" | "asks" | "proposed" | "rejected" => {
            let items = p.light();
            let all = list_ids(&items, list);
            (all.len(), p.full(&window(&all, offset, limit)))
        }
        "settled" => {
            let items = p.light();
            let claims = p.claims(Claims::All);
            let all = settled(&items, &claims);
            let ok = all.iter().filter(|x| x.ok).count();
            let part = window(&all, offset, limit);
            return json!({"total": all.len(), "ok": ok, "rows": settled_rows(&p, &part)});
        }
        "sources" => {
            let all = p.sources();
            (all.len(), window(&all, offset, limit))
        }
        "artifacts" => {
            let all = p.artifacts();
            (all.len(), with_about(c, window(&all, offset, limit)))
        }
        "made" => {
            let all = made(&p.sources());
            (all.len(), window(&all, offset, limit))
        }
        "changes" => {
            let all = crate::changes::of(c, &p.family);
            let rows = all
                .iter()
                .skip(offset)
                .take(limit)
                .map(crate::changes::Change::row);
            (all.len(), rows.collect())
        }
        _ => (0, Vec::new()),
    };
    json!({"total": total, "rows": out})
}

fn agent_start(thread: &str) -> Value {
    let escaped = thread.replace('\'', "'\\''");
    let brief = format!("\"$(backtrail brief --thread '{escaped}')\"");
    let (name, start) = match cfg().agent.as_str() {
        "codex" => ("Codex", format!("codex {brief}")),
        "antigravity" => (
            "Antigravity",
            format!("backtrail brief --thread '{escaped}'"),
        ),
        "command" => (
            "the coding agent",
            format!("backtrail brief --thread '{escaped}'"),
        ),
        _ => ("Claude Code", format!("claude {brief}")),
    };
    json!({"name": name, "start": start})
}

type ArtifactCache = Mutex<HashMap<String, (String, Vec<Value>)>>;

fn cached_artifacts(c: &Connection, name: &str) -> Vec<Value> {
    static CACHE: OnceLock<ArtifactCache> = OnceLock::new();
    let key = strings(
        c,
        "SELECT (SELECT count(*) || '|' || ifnull(max(mtime),'') || '|' || ifnull(max(last_ts),'') FROM sources WHERE thread=?1)
                || '|' || (SELECT count(*) || '|' || ifnull(max(last_ts),'') FROM sources WHERE kind='artifact')
                || '|' || (SELECT count(*) || '|' || ifnull(max(updated),'') FROM artifact_meta)",
        &[&name],
    )
    .concat();
    let cache = CACHE.get_or_init(Mutex::default);
    if let Some((k, v)) = cache.lock().ok().and_then(|m| m.get(name).cloned())
        && k == key
    {
        return v;
    }
    let v = thread_artifacts(c, name);
    if let Ok(mut m) = cache.lock() {
        m.insert(name.to_string(), (key, v.clone()));
    }
    v
}

fn thread_artifacts(c: &Connection, name: &str) -> Vec<Value> {
    let link = regex::Regex::new(r"claude\.ai/artifact/([A-Za-z0-9]{20,24})")
        .expect("regex literal is valid");
    let mut found: HashMap<String, (String, String, Option<i64>)> = HashMap::new();
    for r in rows(
        c,
        "SELECT id, substr(ref, 10) AS aid, title, last_ts FROM sources WHERE kind='artifact' AND thread=?1",
        &[&name],
    ) {
        found.insert(
            s(&r, "aid").to_string(),
            (
                s(&r, "title").to_string(),
                s(&r, "last_ts").to_string(),
                r["id"].as_i64(),
            ),
        );
    }
    for r in rows(
        c,
        "SELECT ch.text AS text, s.last_ts AS ts FROM chunks ch JOIN sources s ON s.id=ch.source_id
         WHERE s.thread=?1 AND s.kind!='artifact' AND ch.text LIKE '%claude.ai/artifact/%'",
        &[&name],
    ) {
        for m in link.captures_iter(s(&r, "text")) {
            let e = found
                .entry(m[1].to_string())
                .or_insert((String::new(), String::new(), None));
            if s(&r, "ts") > e.1.as_str() && e.2.is_none() {
                e.1 = s(&r, "ts").to_string();
            }
        }
    }
    let mut out: Vec<Value> = found
        .into_iter()
        .map(|(id, (title, ts, source_id))| {
            let meta = rows(
                c,
                "SELECT title, updated FROM artifact_meta WHERE id=?1",
                &[&id],
            );
            let (title, ts, source_id) = if source_id.is_some() {
                (title, ts, source_id)
            } else {
                let copy = rows(
                    c,
                    "SELECT id, title, last_ts FROM sources WHERE kind='artifact' AND ref=?1",
                    &[&format!("artifact:{id}")],
                );
                match copy.first() {
                    Some(r) => (
                        s(r, "title").to_string(),
                        s(r, "last_ts").to_string(),
                        r["id"].as_i64(),
                    ),
                    None => (title, ts, None),
                }
            };
            let title = if title.is_empty() {
                meta.first()
                    .map(|m| s(m, "title").to_string())
                    .unwrap_or_default()
            } else {
                title
            };
            let ts = meta
                .first()
                .map(|m| s(m, "updated").to_string())
                .filter(|u| !u.is_empty())
                .unwrap_or(ts);
            json!({"id": id, "title": title, "ts": ts, "source_id": source_id,
                   "url": format!("https://claude.ai/artifact/{id}")})
        })
        .collect();
    out.sort_by(|a, b| {
        s(b, "ts")
            .cmp(s(a, "ts"))
            .then_with(|| s(a, "id").cmp(s(b, "id")))
    });
    out
}

fn with_about(c: &Connection, mut v: Vec<Value>) -> Vec<Value> {
    for a in &mut v {
        let about = a["source_id"]
            .as_i64()
            .map(|sid| {
                strings(
                    c,
                    "SELECT text FROM chunks WHERE source_id=?1 ORDER BY seq LIMIT 5",
                    &[&sid],
                )
                .iter()
                .map(|text| gist(text))
                .find(|g| g.chars().count() >= 40)
                .unwrap_or_default()
            })
            .unwrap_or_default();
        a["about"] = json!(about);
    }
    v
}
