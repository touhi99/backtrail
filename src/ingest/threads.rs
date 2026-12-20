use crate::clock::now;
use crate::config::cfg;
use crate::db::{fxhash, logw, norm, resolve_ref, strings, thread_exists};
use regex::Regex;
use rusqlite::{Connection, params};
use std::collections::{HashMap, HashSet};

pub const UNSORTED: &str = "Unsorted";

const UPSERT_THREAD: &str = "INSERT INTO threads(name,state,area,body,origin,created,updated)
     VALUES(?1,?2,?3,?4,'seed',?5,?5)
     ON CONFLICT(name) DO UPDATE SET area=?3";

fn case_insensitive(pattern: &str) -> Regex {
    static COMPILED: std::sync::LazyLock<
        std::sync::Mutex<std::collections::HashMap<String, Regex>>,
    > = std::sync::LazyLock::new(Default::default);
    COMPILED
        .lock()
        .expect("regex cache lock")
        .entry(pattern.to_string())
        .or_insert_with(|| {
            Regex::new(&format!(
                "(?i){}",
                if pattern.is_empty() { "$^" } else { pattern }
            ))
            .expect("config regexes are checked when the config loads")
        })
        .clone()
}

pub fn seed(c: &Connection) -> bool {
    let existing: HashMap<String, (String, String, String)> = c
        .prepare("SELECT name, ifnull(area,''), ifnull(kind,''), ifnull(parent,'') FROM threads")
        .expect("prepare query")
        .query_map([], |r| {
            Ok((
                r.get::<_, String>(0)?,
                (
                    r.get::<_, String>(1)?,
                    r.get::<_, String>(2)?,
                    r.get::<_, String>(3)?,
                ),
            ))
        })
        .expect("run query")
        .map(|row| row.expect("decode query row"))
        .collect();
    let entity_ids: HashSet<String> = strings(c, "SELECT id FROM entities", &[])
        .into_iter()
        .collect();
    let entity_aliases: HashSet<String> = strings(c, "SELECT alias FROM entity_aliases", &[])
        .into_iter()
        .collect();
    let desired_parent: HashMap<&str, &str> = cfg()
        .threads
        .iter()
        .filter(|t| !t.parent.is_empty())
        .map(|t| (t.name.as_str(), t.parent.as_str()))
        .collect();

    let mut parent_changes: Vec<(String, Option<&str>)> = vec![];
    for (name, (_, _, cur_parent)) in &existing {
        let want = desired_parent.get(name.as_str()).copied().unwrap_or("");
        if cur_parent != want {
            parent_changes.push((name.clone(), (!want.is_empty()).then_some(want)));
        }
    }
    let mut needs_write =
        !parent_changes.is_empty() || existing.get(UNSORTED).is_none_or(|(a, _, _)| a != "Other");
    for t in &cfg().threads {
        let key = norm(&t.name);
        let eid = format!("e-{:x}", fxhash(&key));
        let row = existing.get(&t.name);
        if row.is_none_or(|(a, k, _)| a != &t.area || (!t.kind.is_empty() && k.is_empty()))
            || !entity_ids.contains(&eid)
            || !entity_aliases.contains(&key)
        {
            needs_write = true;
        }
        if row.is_none() && !t.parent.is_empty() {
            parent_changes.push((t.name.clone(), Some(t.parent.as_str())));
        }
    }
    if !needs_write {
        return false;
    }

    let ts = now();
    c.execute_batch("BEGIN IMMEDIATE")
        .expect("write to database");
    for t in &cfg().threads {
        c.execute(
            UPSERT_THREAD,
            params![t.name, t.state, t.area, t.summary, ts],
        )
        .expect("write to database");
        if !t.kind.is_empty() {
            c.execute(
                "UPDATE threads SET kind=?2 WHERE name=?1 AND (kind IS NULL OR kind='')",
                params![t.name, t.kind],
            )
            .ok();
        }
        let kind = if t.kind == "build" || t.kind == "plan" {
            "project"
        } else {
            "topic"
        };
        crate::kg::entities::ensure(c, &t.name, kind, &ts);
    }
    for (name, parent) in parent_changes {
        c.execute(
            "UPDATE threads SET parent=?2 WHERE name=?1",
            params![name, parent],
        )
        .expect("write to database");
    }
    c.execute(
        UPSERT_THREAD,
        params![
            UNSORTED,
            "unsorted",
            "Other",
            "Sources no rule matched.",
            ts
        ],
    )
    .expect("write to database");
    c.execute_batch("COMMIT").expect("write to database");
    true
}

pub struct SessionRules(Vec<(&'static str, Regex)>);

impl SessionRules {
    pub fn load() -> Self {
        SessionRules(
            cfg()
                .threads
                .iter()
                .map(|t| (t.name.as_str(), case_insensitive(&t.regex)))
                .collect(),
        )
    }

    fn matching(&self, text: &str) -> Option<String> {
        let text = text.to_lowercase();
        self.0
            .iter()
            .find(|(_, re)| re.is_match(&text))
            .map(|(name, _)| name.to_string())
    }

    pub fn thread_for(&self, project: &str, title: &str, passages: i64) -> String {
        let untitled = title.is_empty() || title.starts_with("Untitled session");
        if untitled && passages <= 3 {
            return UNSORTED.into();
        }
        if !untitled && let Some(name) = self.matching(title) {
            return name;
        }
        if cfg().generic_projects.iter().any(|g| g == project) {
            return UNSORTED.into();
        }
        if let Some(name) = self.matching(project) {
            return name;
        }
        if self.0.is_empty() && !project.is_empty() {
            return project.into();
        }
        UNSORTED.into()
    }
}

pub fn assign_sessions(c: &Connection) -> bool {
    let rules = SessionRules::load();
    let sessions = crate::db::rows(
        c,
        "SELECT s.id, s.project, ifnull(s.title,'') AS title, s.nchunks, ifnull(s.thread,'') AS cur_thread, o.thread AS pinned
         FROM sources s LEFT JOIN overrides o ON o.ref=s.ref WHERE s.kind='session'",
        &[],
    );
    let auto_mode = cfg().threads.is_empty();
    let existing_threads: HashSet<String> = if auto_mode {
        strings(c, "SELECT name FROM threads", &[])
            .into_iter()
            .collect()
    } else {
        HashSet::new()
    };
    let existing_entities: HashSet<String> = if auto_mode {
        strings(c, "SELECT id FROM entities", &[])
            .into_iter()
            .collect()
    } else {
        HashSet::new()
    };
    let mut new_threads: HashSet<String> = HashSet::new();
    let mut updates: Vec<(i64, String)> = vec![];
    for s in sessions {
        let project = s["project"].as_str().unwrap_or("");
        let thread = match s["pinned"].as_str() {
            Some(pinned) => pinned.to_string(),
            None => rules.thread_for(
                project,
                s["title"].as_str().unwrap_or(""),
                s["nchunks"].as_i64().unwrap_or(0),
            ),
        };
        if auto_mode && thread == project {
            let eid = format!("e-{:x}", fxhash(&norm(&thread)));
            if !existing_threads.contains(&thread) || !existing_entities.contains(&eid) {
                new_threads.insert(thread.clone());
            }
        }
        if s["cur_thread"].as_str().unwrap_or("") != thread {
            updates.push((s["id"].as_i64().unwrap_or(0), thread));
        }
    }
    let promote = auto_mode
        && crate::db::count(
            c,
            "SELECT COUNT(*) FROM threads WHERE origin='seed' AND state='open' AND name IN
             (SELECT thread FROM sources WHERE kind='session' AND last_ts >= date('now','-14 days'))",
            &[],
        ) > 0;
    if new_threads.is_empty() && updates.is_empty() && !promote {
        return false;
    }
    let ts = now();
    c.execute_batch("BEGIN IMMEDIATE")
        .expect("write to database");
    for thread in &new_threads {
        c.execute(
            UPSERT_THREAD,
            params![
                thread,
                "open",
                "Other",
                "Sessions from this project folder.",
                ts
            ],
        )
        .expect("write to database");
        crate::kg::entities::ensure(c, thread, "project", &ts);
    }
    for (id, thread) in &updates {
        c.execute(
            "UPDATE sources SET thread=?2 WHERE id=?1",
            params![id, thread],
        )
        .expect("write to database");
    }
    if auto_mode {
        c.execute(
            "UPDATE threads SET state='moving' WHERE origin='seed' AND state='open' AND name IN
             (SELECT thread FROM sources WHERE kind='session' AND last_ts >= date('now','-14 days'))",
            [],
        )
        .expect("write to database");
    }
    c.execute_batch("COMMIT").expect("write to database");
    true
}

pub fn thread_for_document(kind: &str, key: &str) -> String {
    let key = key.to_lowercase();
    let config = cfg();
    let rules = if kind == "note" {
        &config.note_rules
    } else {
        &config.artifact_rules
    };
    let hit = if rules.is_empty() {
        config
            .threads
            .iter()
            .find(|t| !t.regex.is_empty() && case_insensitive(&t.regex).is_match(&key))
            .map(|t| t.name.clone())
    } else {
        rules
            .iter()
            .find(|(_, re)| case_insensitive(re).is_match(&key))
            .map(|(name, _)| name.clone())
    };
    hit.unwrap_or_else(|| UNSORTED.into())
}

pub fn pin(c: &Connection, session_ref: &str, thread: &str) -> anyhow::Result<bool> {
    if !thread_exists(c, thread) {
        anyhow::bail!("no such thread");
    }
    let session_ref = resolve_ref(c, session_ref);
    let found = c
        .execute(
            "UPDATE sources SET thread=?2 WHERE ref=?1 AND kind='session'",
            params![session_ref, thread],
        )
        .unwrap_or(0)
        == 1;
    if found {
        c.execute(
            "INSERT OR REPLACE INTO overrides(ref,thread) VALUES(?1,?2)",
            params![session_ref, thread],
        )
        .expect("write to database");
        logw(c, "claude", "assign", &session_ref, thread);
    }
    Ok(found)
}

pub fn suggest(c: &Connection) {
    let projects = crate::db::rows(
        c,
        "SELECT project, COUNT(*) AS n FROM sources WHERE kind='session' AND thread=?1 AND project!='' GROUP BY project ORDER BY n DESC",
        &[&UNSORTED],
    );
    let threads: Vec<String> =
        crate::db::rows(c, "SELECT name FROM threads WHERE name!=?1", &[&UNSORTED])
            .iter()
            .filter_map(|r| r["name"].as_str().map(String::from))
            .collect();
    let flat = |s: &str| -> String {
        s.to_lowercase()
            .chars()
            .filter(|ch| ch.is_alphanumeric())
            .collect()
    };
    let mut shown = 0;
    for p in projects {
        let project = p["project"].as_str().unwrap_or("");
        let n = p["n"].as_i64().unwrap_or(0);
        let by_vote = crate::db::rows(
            c,
            "SELECT thread, COUNT(*) AS n FROM sources WHERE kind='session' AND project=?1 AND thread!=?2 GROUP BY thread ORDER BY n DESC",
            &[&project, &UNSORTED],
        );
        let total: i64 = by_vote.iter().filter_map(|r| r["n"].as_i64()).sum();
        let vote = by_vote.first().and_then(|r| {
            let (t, k) = (r["thread"].as_str()?, r["n"].as_i64()?);
            (total >= 3 && k * 10 >= total * 6)
                .then(|| format!("{k} of {total} sorted sessions of this folder"))
                .map(|why| (t.to_string(), why))
        });
        let named = || {
            threads
                .iter()
                .find(|t| flat(t).len() >= 4 && flat(project).contains(&flat(t)))
                .map(|t| {
                    (
                        t.clone(),
                        "the folder name contains the thread name".to_string(),
                    )
                })
        };
        match vote.or_else(named) {
            Some((t, why)) => {
                shown += 1;
                println!("{project}: {n} unsorted -> {t} ({why})");
                for r in crate::db::rows(
                    c,
                    "SELECT ref FROM sources WHERE kind='session' AND thread=?1 AND project=?2 ORDER BY id",
                    &[&UNSORTED, &project],
                ) {
                    println!("  bt assign {} \"{t}\"", r["ref"].as_str().unwrap_or(""));
                }
            }
            None => println!("{project}: {n} unsorted, no suggestion"),
        }
    }
    if shown == 0 {
        println!("no suggestions");
    }
}
