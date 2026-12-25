use crate::clock::now;
use crate::db::{count, logw, rows, s, strings};
use anyhow::Context;
use rusqlite::{Connection, params};
use serde_json::{Value, json};
use std::collections::HashSet;
use std::fmt::Write as _;

const STATUSES: [&str; 4] = ["active", "paused", "done", "dropped"];

fn ids_out(text: &str) -> String {
    static RE: std::sync::OnceLock<regex::Regex> = std::sync::OnceLock::new();
    let re = RE
        .get_or_init(|| regex::Regex::new(r"\s*\(?\b[sd]-[0-9a-f]{8,}\b\)?").expect("id pattern"));
    re.replace_all(&text.replace('`', ""), "").to_string()
}

pub(crate) fn clip(text: &str, max: usize) -> String {
    let clean = ids_out(text);
    let t = clean.trim();
    if t.chars().count() <= max {
        return t.to_string();
    }
    let cut: String = t.chars().take(max).collect();
    match cut.rfind(' ') {
        Some(i) if i > max / 2 => format!("{}…", &cut[..i]),
        _ => format!("{cut}…"),
    }
}

pub(crate) fn family(c: &Connection, thread: &str) -> Vec<String> {
    std::iter::once(thread.to_string())
        .chain(strings(
            c,
            "SELECT name FROM threads WHERE parent=?1 ORDER BY name",
            &[&thread],
        ))
        .collect()
}

pub(crate) fn in_family(fam: &[String]) -> String {
    fam.iter()
        .map(|t| format!("'{}'", t.replace('\'', "''")))
        .collect::<Vec<_>>()
        .join(",")
}

pub fn last_active(c: &Connection, thread: &str) -> String {
    let fam = in_family(&family(c, thread));
    rows(
        c,
        &format!(
            "SELECT MAX(d) AS d FROM (
               SELECT MAX(last_ts) AS d FROM sources WHERE thread IN ({fam}) AND kind IN ('session','commit','artifact','owner')
               UNION ALL SELECT MAX(COALESCE(NULLIF(asserted_at,''), created)) FROM claims
                 WHERE thread IN ({fam}) AND type IN ('decision','step') AND state NOT IN ('rejected','parked'))"
        ),
        &[],
    )
    .first()
    .map(|r| s(r, "d").get(..10).unwrap_or("").to_string())
    .unwrap_or_default()
}

pub fn first_active(c: &Connection, thread: &str) -> String {
    let fam = in_family(&family(c, thread));
    rows(
        c,
        &format!(
            "SELECT MIN(first_ts) AS d FROM sources WHERE thread IN ({fam}) AND kind IN ('session','commit','artifact')"
        ),
        &[],
    )
    .first()
    .map(|r| s(r, "d").get(..10).unwrap_or("").to_string())
    .unwrap_or_default()
}

fn day(v: &Value) -> Option<String> {
    let d = v.as_str()?.get(..10)?;
    (d.len() == 10 && d.as_bytes()[4] == b'-' && d.as_bytes()[7] == b'-').then(|| d.to_string())
}

fn chapters(v: &Value, first: &str, last: &str, is_turn: &dyn Fn(&str) -> bool) -> Vec<Value> {
    let mut list: Vec<(String, String, Value)> = v
        .as_array()
        .map(|a| {
            a.iter()
                .filter_map(|ch| {
                    let title = clip(ch["title"].as_str().unwrap_or(""), 40);
                    let mut from = day(&ch["from"])?;
                    let mut to = day(&ch["to"]).unwrap_or_else(|| from.clone());
                    if !first.is_empty() && from.as_str() < first {
                        from = first.to_string();
                    }
                    if !last.is_empty() && to.as_str() > last {
                        to = last.to_string();
                    }
                    if title.is_empty() || to < from {
                        return None;
                    }
                    let turn = ch["turn"].as_str().filter(|id| is_turn(id)).unwrap_or("");
                    let things = |key: &str, max: usize| -> Vec<Value> {
                        ch[key]
                            .as_array()
                            .map(|a| {
                                a.iter()
                                    .filter_map(|x| {
                                        let name = clip(x["name"].as_str().or(x.as_str())?, 28);
                                        let part = clip(x["part"].as_str().unwrap_or(""), 24);
                                        (!name.is_empty()).then(|| json!({"name": name, "part": part}))
                                    })
                                    .take(max)
                                    .collect()
                            })
                            .unwrap_or_default()
                    };
                    Some((
                        from.clone(),
                        to.clone(),
                        json!({"from": from, "to": to, "title": title,
                               "label": clip(ch["label"].as_str().unwrap_or(""), 26),
                               "result": clip(ch["result"].as_str().unwrap_or(""), 90), "turn": turn,
                               "added": things("added", 5), "removed": things("removed", 3)}),
                    ))
                })
                .collect()
        })
        .unwrap_or_default();
    list.sort_by(|a, b| a.0.cmp(&b.0));
    let mut out: Vec<Value> = Vec::new();
    let mut end = String::new();
    for (from, to, ch) in list {
        if from <= end {
            continue;
        }
        end = to;
        out.push(ch);
        if out.len() == 6 {
            break;
        }
    }
    if let Some(l) = out.last_mut().filter(|_| !last.is_empty()) {
        l["to"] = json!(last);
    }
    out
}

pub fn fingerprint(c: &Connection, thread: &str) -> String {
    let fam = in_family(&family(c, thread));
    let r = rows(
        c,
        &format!(
            "SELECT (SELECT COUNT(*) FROM sources WHERE thread IN ({fam}) AND kind IN ('session','commit','artifact')) AS n,
                    (SELECT COUNT(*) FROM claims WHERE thread IN ({fam}) AND type='decision' AND state='settled') AS k"
        ),
        &[],
    );
    let r = r.first().cloned().unwrap_or(Value::Null);
    format!("v2|{}|{}|{}", r["n"], r["k"], last_active(c, thread))
}

pub fn queue(c: &Connection, limit: usize) {
    let mut n = 0;
    for t in strings(
        c,
        "SELECT name FROM thread_stat WHERE name!='Unsorted' ORDER BY last DESC",
        &[],
    ) {
        if n >= limit {
            break;
        }
        let has_items = count(
            c,
            "SELECT COUNT(*) FROM claims WHERE thread=?1 AND type IN ('decision','step')",
            &[&t],
        ) > 0;
        let stored = strings(
            c,
            "SELECT fingerprint FROM thread_recap WHERE thread=?1",
            &[&t],
        );
        if has_items && stored.first().map(String::as_str) != Some(fingerprint(c, &t).as_str()) {
            println!("{t}");
            n += 1;
        }
    }
}

fn line(out: &mut String, r: &Value, fields: &[&str]) {
    let parts: Vec<String> = fields
        .iter()
        .map(|f| match r[*f].as_array() {
            Some(a) => a
                .iter()
                .filter_map(|x| x["name"].as_str())
                .collect::<Vec<_>>()
                .join(", "),
            None => s(r, f).replace('\n', " "),
        })
        .filter(|v| !v.is_empty())
        .collect();
    let _ = writeln!(out, "- {}", parts.join(" | "));
}

pub fn packet(c: &Connection, thread: &str) {
    let th = rows(c, "SELECT * FROM thread_stat WHERE name=?1", &[&thread]);
    let Some(th) = th.first() else {
        eprintln!("no such thread");
        std::process::exit(1)
    };
    let fam = family(c, thread);
    let f = in_family(&fam);
    let mut out = String::new();
    let _ = writeln!(
        out,
        "BACKTRAIL-RECAP\nTHREAD {thread}\nSUMMARY {}\nKIND {}\nPARENT {}\nSUB-THREADS {}\nFIRST ACTIVITY {}\nLAST ACTIVITY {}\nTODAY {}",
        s(th, "summary"),
        s(th, "kind"),
        s(th, "parent"),
        fam[1..].join(", "),
        first_active(c, thread),
        last_active(c, thread),
        &now()[..10]
    );
    let section = |out: &mut String, head: &str, sql: &str, fields: &[&str]| {
        let rs = rows(c, sql, &[]);
        if rs.is_empty() {
            return;
        }
        let _ = writeln!(out, "\n{head}:");
        for r in &rs {
            line(out, r, fields);
        }
    };
    section(
        &mut out,
        "SESSIONS, oldest first (date | title)",
        &format!(
            "SELECT substr(first_ts,1,10) AS d, title FROM sources WHERE thread IN ({f}) AND kind='session'
             ORDER BY first_ts LIMIT 200"
        ),
        &["d", "title"],
    );
    section(
        &mut out,
        "RECENT COMMITS, latest first (date | subject); work named here is finished",
        &format!(
            "SELECT substr(k.ts,1,10) AS d, substr(k.text, 1, 120) AS subject FROM chunks k JOIN sources s ON s.id=k.source_id
             WHERE s.thread IN ({f}) AND s.kind='commit' AND k.role='git' ORDER BY k.ts DESC LIMIT 40"
        ),
        &["d", "subject"],
    );
    section(
        &mut out,
        "OPEN STEPS (id | state | thread | title | detail); suggested = by Claude, not yet accepted; eyes = built, waits for the user to look",
        &format!(
            "SELECT n.id, p.label AS state, n.thread, n.title, substr(ifnull(n.body,''),1,160) AS body
             FROM claims n JOIN step_stat p ON p.id=n.id
             WHERE n.thread IN ({f}) AND p.label IN ('open','doing','eyes','suggested')
             ORDER BY n.created DESC LIMIT 40"
        ),
        &["id", "state", "thread", "title", "body"],
    );
    section(
        &mut out,
        "FINISHED STEPS, latest first (id | how sure | date | thread | title); said = nothing checked it",
        &format!(
            "SELECT n.id, p.label, substr(COALESCE(NULLIF(n.asserted_at,''), n.created),1,10) AS d, n.thread, n.title
             FROM claims n JOIN step_stat p ON p.id=n.id
             WHERE n.thread IN ({f}) AND p.label IN ('proven','confirmed','quoted','said')
             ORDER BY d DESC LIMIT 200"
        ),
        &["id", "label", "d", "thread", "title"],
    );
    section(
        &mut out,
        "DECISIONS IN FORCE (id | date | thread | title | quote)",
        &format!(
            "SELECT * FROM (SELECT id, substr(COALESCE(NULLIF(asserted_at,''), created),1,10) AS d, thread, title,
                    substr(ifnull(quote,''),1,140) AS quote FROM claims
             WHERE thread IN ({f}) AND type='decision' AND state='settled'
               AND IFNULL(stale,'') NOT LIKE 'superseded%' AND IFNULL(superseded_by,'')=''
             ORDER BY d DESC LIMIT 70) ORDER BY d"
        ),
        &["id", "d", "thread", "title", "quote"],
    );
    section(
        &mut out,
        "DECISIONS LATER REPLACED (date | old | replaced by)",
        &format!(
            "SELECT substr(COALESCE(NULLIF(o.asserted_at,''), o.created),1,10) AS d, o.title AS old, n.title AS new
             FROM claims o JOIN claims n ON n.id=o.superseded_by
             WHERE o.thread IN ({f}) AND o.type='decision' ORDER BY d DESC LIMIT 12"
        ),
        &["d", "old", "new"],
    );
    section(
        &mut out,
        "FACTS STATED (date | who | text)",
        &format!(
            "SELECT substr(asserted_at,1,10) AS d, CASE WHEN speaker!='owner' AND state='proposed' THEN speaker||', not checked' ELSE speaker END AS speaker, title FROM claims
             WHERE thread IN ({f}) AND (type='rationale' OR (type='state' AND state='settled')) AND state!='rejected'
             ORDER BY asserted_at DESC LIMIT 25"
        ),
        &["d", "speaker", "title"],
    );
    section(
        &mut out,
        "PULL REQUESTS (date | repo#number | state | title)",
        &format!(
            "SELECT substr(ts,1,10) AS d, repo || '#' || number AS pr, ifnull(state,'') AS state, ifnull(title,'') AS title
             FROM session_pr WHERE thread IN ({f})
             GROUP BY url ORDER BY ts DESC LIMIT 60"
        ),
        &["d", "pr", "state", "title"],
    );
    let previous: Vec<Value> = rows(
        c,
        "SELECT recap FROM thread_recap WHERE thread=?1",
        &[&thread],
    )
    .first()
    .and_then(|r| serde_json::from_str::<Value>(s(r, "recap")).ok())
    .and_then(|v| v["chapters"].as_array().cloned())
    .unwrap_or_default();
    if !previous.is_empty() {
        let _ = writeln!(
            out,
            "\nPREVIOUS CHAPTERS (from | to | title | result | turn | added | removed); keep their titles, ranges and names unless the packet contradicts them:"
        );
        for ch in &previous {
            line(
                &mut out,
                ch,
                &["from", "to", "title", "result", "turn", "added", "removed"],
            );
        }
    }
    section(
        &mut out,
        "OTHER THREADS (name | summary), for items filed here by mistake",
        &format!(
            "SELECT name, substr(ifnull(body,''),1,90) AS body FROM threads WHERE name NOT IN ({f}) AND name!='Unsorted' ORDER BY name"
        ),
        &["name", "body"],
    );
    print!("{out}");
}

fn ids(v: &Value, ok: &dyn Fn(&str) -> bool, max: usize) -> Vec<String> {
    let mut seen = HashSet::new();
    v.as_array()
        .map(|a| {
            a.iter()
                .filter_map(|x| x.as_str().or_else(|| x["id"].as_str()))
                .filter(|id| ok(id) && seen.insert((*id).to_string()))
                .take(max)
                .map(str::to_string)
                .collect()
        })
        .unwrap_or_default()
}

pub fn apply(c: &Connection, thread: &str, v: &Value) -> anyhow::Result<String> {
    let fam = family(c, thread);
    let f = in_family(&fam);
    let known: Vec<Value> = rows(
        c,
        &format!(
            "SELECT n.id, n.type, n.state, n.thread, IFNULL(n.stale,'') AS stale, IFNULL(n.superseded_by,'') AS sup, IFNULL(p.label,'') AS label
             FROM claims n LEFT JOIN step_stat p ON p.id=n.id WHERE n.thread IN ({f})"
        ),
        &[],
    );
    let find = |id: &str| known.iter().find(|k| s(k, "id") == id);
    let is_step = |id: &str| find(id).is_some_and(|k| s(k, "type") == "step");
    let is_next = |id: &str| {
        find(id).is_some_and(|k| matches!(s(k, "label"), "open" | "doing" | "eyes" | "suggested"))
    };
    let is_rule = |id: &str| {
        find(id).is_some_and(|k| {
            s(k, "type") == "decision"
                && s(k, "state") == "settled"
                && !s(k, "stale").starts_with("superseded")
                && s(k, "sup").is_empty()
        })
    };
    let is_decision = |id: &str| find(id).is_some_and(|k| s(k, "type") == "decision");
    let away: HashSet<&str> = v["elsewhere"]
        .as_array()
        .map(|a| a.iter().filter_map(|e| e["id"].as_str()).collect())
        .unwrap_or_default();
    let is_turn = |id: &str| {
        !away.contains(id)
            && find(id).is_some_and(|k| {
                s(k, "type") == "decision" && matches!(s(k, "state"), "settled" | "superseded")
            })
    };
    let threads: HashSet<String> = strings(c, "SELECT name FROM threads", &[])
        .into_iter()
        .collect();
    let headline = clip(v["headline"].as_str().unwrap_or(""), 160);
    anyhow::ensure!(!headline.is_empty(), "no headline");
    let status = v["status"]
        .as_str()
        .filter(|x| STATUSES.contains(x))
        .unwrap_or("active");
    let parts: Vec<Value> = v["parts"]
        .as_array()
        .map(|a| {
            a.iter()
                .filter_map(|p| {
                    let name = clip(p["name"].as_str().unwrap_or(""), 28);
                    let steps = ids(&p["steps"], &is_step, 40);
                    let decisions = ids(&p["decisions"], &is_decision, 60);
                    (!name.is_empty() && (!steps.is_empty() || !decisions.is_empty())).then(|| {
                        json!({"name": name, "goal": clip(p["goal"].as_str().unwrap_or(""), 130),
                               "steps": steps, "decisions": decisions})
                    })
                })
                .take(6)
                .collect()
        })
        .unwrap_or_default();
    let rules: Vec<Value> = v["rules"]
        .as_array()
        .map(|a| {
            let mut seen = HashSet::new();
            a.iter()
                .filter_map(|r| {
                    let id = r["id"].as_str()?;
                    (is_rule(id) && seen.insert(id.to_string())).then(
                        || json!({"id": id, "why": clip(r["why"].as_str().unwrap_or(""), 150)}),
                    )
                })
                .take(5)
                .collect()
        })
        .unwrap_or_default();
    let elsewhere: Vec<Value> = v["elsewhere"]
        .as_array()
        .map(|a| {
            a.iter()
                .filter_map(|e| {
                    let id = e["id"].as_str()?;
                    let to = e["to"].as_str().unwrap_or("");
                    let k = find(id)?;
                    (threads.contains(to) && to != s(k, "thread"))
                        .then(|| json!({"id": id, "to": to}))
                })
                .take(40)
                .collect()
        })
        .unwrap_or_default();
    let recap = json!({
        "now": clip(v["now"].as_str().unwrap_or(""), 90), "todo": clip(v["todo"].as_str().unwrap_or(""), 70),
        "headline": headline,
        "status": status,
        "what": clip(v["what"].as_str().unwrap_or(""), 240),
        "stands": clip(v["stands"].as_str().unwrap_or(""), 240),
        "grew": clip(v["grew"].as_str().unwrap_or(""), 220),
        "stopped": clip(v["stopped"].as_str().unwrap_or(""), 200),
        "restart": clip(v["restart"].as_str().unwrap_or(""), 160),
        "next": ids(&v["next"], &is_next, 3),
        "chapters": chapters(&v["chapters"], &first_active(c, thread), &last_active(c, thread), &is_turn),
        "parts": parts,
        "rules": rules,
        "elsewhere": elsewhere,
    });
    let as_of = last_active(c, thread);
    c.execute(
        "INSERT INTO thread_recap(thread, recap, fingerprint, as_of, updated) VALUES(?1,?2,?3,?4,?5)
         ON CONFLICT(thread) DO UPDATE SET recap=excluded.recap, fingerprint=excluded.fingerprint,
           as_of=excluded.as_of, updated=excluded.updated",
        params![thread, recap.to_string(), fingerprint(c, thread), as_of, now()],
    )?;
    logw(
        c,
        "recap",
        "recap",
        thread,
        v["_cost"].as_str().unwrap_or(""),
    );
    Ok(format!(
        "recap: {headline} ({} chapters, {} parts, {} rules, {} elsewhere)",
        recap["chapters"].as_array().map_or(0, Vec::len),
        recap["parts"].as_array().map_or(0, Vec::len),
        recap["rules"].as_array().map_or(0, Vec::len),
        recap["elsewhere"].as_array().map_or(0, Vec::len)
    ))
}

pub fn apply_cli(c: &Connection, thread: &str) {
    let mut raw = String::new();
    std::io::Read::read_to_string(&mut std::io::stdin(), &mut raw).ok();
    match serde_json::from_str::<Value>(&raw)
        .map_err(anyhow::Error::from)
        .and_then(|v| apply(c, thread, &v))
    {
        Ok(m) => println!("{m}"),
        Err(e) => {
            logw(c, "recap", "recap-failed", thread, &e.to_string());
            eprintln!("rejected: {e}");
            std::process::exit(1)
        }
    }
}

pub fn view(c: &Connection, thread: &str) -> Value {
    let stored = rows(
        c,
        "SELECT recap, fingerprint, as_of, updated FROM thread_recap WHERE thread=?1",
        &[&thread],
    );
    let cutoff = crate::clock::iso(crate::clock::secs() - 300);
    let running = rows(
        c,
        "SELECT action, ts FROM log WHERE target=?1 AND action IN ('recap-start','recap','recap-failed') ORDER BY id DESC LIMIT 1",
        &[&thread],
    )
    .first()
    .is_some_and(|r| s(r, "action") == "recap-start" && s(r, "ts") > cutoff.as_str());
    let last = last_active(c, thread);
    let first = first_active(c, thread);
    match stored.first() {
        None => {
            json!({"recap": null, "fresh": false, "running": running, "first": first, "last": last})
        }
        Some(r) => json!({
            "recap": serde_json::from_str::<Value>(s(r, "recap")).unwrap_or(Value::Null),
            "fresh": s(r, "fingerprint") == fingerprint(c, thread),
            "as_of": s(r, "as_of"),
            "written": s(r, "updated"),
            "running": running,
            "first": first,
            "last": last,
        }),
    }
}

pub fn start(c: &Connection, thread: &str) -> anyhow::Result<Value> {
    anyhow::ensure!(
        count(c, "SELECT COUNT(*) FROM threads WHERE name=?1", &[&thread]) > 0,
        "no such thread"
    );
    let exe = std::env::current_exe().and_then(|p| p.canonicalize())?;
    let script = exe
        .ancestors()
        .map(|a| a.join("skill/recap.sh"))
        .find(|p| p.exists())
        .context("skill/recap.sh not found next to the build")?;
    let log = std::env::temp_dir().join("backtrail-recap.log");
    let out = std::fs::OpenOptions::new()
        .create(true)
        .append(true)
        .open(&log)?;
    let mut child = std::process::Command::new(script)
        .arg(thread)
        .stdin(std::process::Stdio::null())
        .stdout(out.try_clone()?)
        .stderr(out)
        .spawn()?;
    std::thread::spawn(move || child.wait());
    logw(c, "owner", "recap-start", thread, "");
    Ok(json!({"ok": true}))
}
