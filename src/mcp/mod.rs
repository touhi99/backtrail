use std::collections::BTreeSet;
use std::io::{BufRead, Write};

use rusqlite::{Connection, OpenFlags, params};
use serde_json::{Value, json};

use crate::coverage;
use crate::db::{self, s};
use crate::search::{self, Filters};
use crate::views;

const LEGACY_VERSIONS: [&str; 3] = ["2025-03-26", "2025-06-18", "2025-11-25"];
const MODERN_VERSION: &str = "2026-07-28";
const SEARCH_LIMIT: i64 = 20;
const RECENT_LIMIT: i64 = 20;

pub fn serve() {
    let c = open_read_only();
    let stdin = std::io::stdin();
    let mut out = std::io::stdout().lock();
    for line in stdin.lock().lines() {
        let Ok(line) = line else { break };
        if line.trim().is_empty() {
            continue;
        }
        let Some(reply) = answer(&c, &line) else {
            continue;
        };
        let mut text = reply.to_string();
        text.push('\n');
        if out
            .write_all(text.as_bytes())
            .and_then(|()| out.flush())
            .is_err()
        {
            break;
        }
    }
}

fn open_read_only() -> Connection {
    let path = db::home().join("backtrail.db");
    let c = Connection::open_with_flags(
        &path,
        OpenFlags::SQLITE_OPEN_READ_ONLY | OpenFlags::SQLITE_OPEN_NO_MUTEX,
    )
    .expect("open the Backtrail database read-only");
    c.execute_batch("PRAGMA busy_timeout=8000;")
        .expect("busy timeout");
    c.execute_batch(include_str!("../sql/views.sql"))
        .expect("views");
    c
}

fn answer(c: &Connection, line: &str) -> Option<Value> {
    let Ok(request) = serde_json::from_str::<Value>(line) else {
        return Some(error(&Value::Null, -32700, "Parse error"));
    };
    let id = request.get("id")?.clone();
    let params = request.get("params").cloned().unwrap_or(Value::Null);
    Some(match request["method"].as_str().unwrap_or("") {
        "initialize" => result(&id, &initialize(&params)),
        "server/discover" => result(&id, &discover()),
        "ping" => result(&id, &json!({})),
        "tools/list" => result(&id, &json!({"tools": tools(), "resultType": "complete"})),
        "tools/call" => call(c, &id, &params),
        _ => error(&id, -32601, "Method not found"),
    })
}

fn result(id: &Value, body: &Value) -> Value {
    json!({"jsonrpc": "2.0", "id": id, "result": body})
}

fn error(id: &Value, code: i64, message: &str) -> Value {
    json!({"jsonrpc": "2.0", "id": id, "error": {"code": code, "message": message}})
}

fn server_info() -> Value {
    json!({"name": "backtrail", "version": env!("CARGO_PKG_VERSION")})
}

fn initialize(params: &Value) -> Value {
    let asked = params["protocolVersion"].as_str().unwrap_or("");
    let version = LEGACY_VERSIONS
        .iter()
        .find(|v| **v == asked)
        .copied()
        .unwrap_or(LEGACY_VERSIONS[LEGACY_VERSIONS.len() - 1]);
    json!({
        "protocolVersion": version,
        "capabilities": {"tools": {}},
        "serverInfo": server_info(),
        "instructions": "Read-only view of Backtrail: projects/threads, decisions, steps, questions, PRs, stale docs, sessions, and indexing status."
    })
}

fn discover() -> Value {
    json!({
        "resultType": "complete",
        "supportedVersions": [MODERN_VERSION],
        "capabilities": {"tools": {}},
        "_meta": {"io.modelcontextprotocol/serverInfo": server_info()}
    })
}

fn tools() -> Value {
    let read_only = json!({"readOnlyHint": true, "openWorldHint": false});
    json!([
        {
            "name": "brief",
            "title": "Projects in motion",
            "description": "Where each project in motion stands: open items and the next step. With a project name, that project's next step, answers and stale items.",
            "inputSchema": {"type": "object", "properties": {"project": {"type": "string", "description": "A project (thread) name; leave out for all"}}},
            "annotations": read_only
        },
        {
            "name": "search",
            "title": "Search items",
            "description": "Decisions, steps and questions that match some words, newest relevant first, each with its id.",
            "inputSchema": {"type": "object", "properties": {
                "query": {"type": "string"},
                "limit": {"type": "integer", "minimum": 1, "maximum": 30}
            }, "required": ["query"]},
            "annotations": read_only
        },
        {
            "name": "item",
            "title": "One item",
            "description": "One decision, step or question by its id: title, body, state, project and dates.",
            "inputSchema": {"type": "object", "properties": {"id": {"type": "string"}}, "required": ["id"]},
            "annotations": read_only
        },
        {
            "name": "recent",
            "title": "Recent items",
            "description": "The latest decisions, steps or questions, optionally filtered by project (with sub-projects), type, and state.",
            "inputSchema": {"type": "object", "properties": {
                "project": {"type": "string"},
                "type": {"type": "string", "enum": ["decision", "step", "question"]},
                "state": {"type": "string", "description": "Optional state filter: open, suggested, done (proven or confirmed by the user), said (said done, nothing checked it), settled, answered"},
                "limit": {"type": "integer", "minimum": 1, "maximum": 50}
            }},
            "annotations": read_only
        },
        {
            "name": "threads",
            "title": "All projects and threads",
            "description": "The projects active now, by name, then every project and thread with state, kind, parent, open item count and latest change.",
            "inputSchema": {"type": "object", "properties": {
                "state": {"type": "string", "description": "Optional state filter: active (in development), built, parked, dropped or open"}
            }},
            "annotations": read_only
        },
        {
            "name": "prs",
            "title": "Session PRs",
            "description": "GitHub pull requests opened in coding sessions with repo, number, state (OPEN/MERGED/CLOSED), title, and dates.",
            "inputSchema": {"type": "object", "properties": {
                "repo": {"type": "string", "description": "Optional repo name filter (substring)"},
                "state": {"type": "string", "enum": ["OPEN", "MERGED", "CLOSED"]},
                "limit": {"type": "integer", "minimum": 1, "maximum": 50}
            }},
            "annotations": read_only
        },
        {
            "name": "stale",
            "title": "Stale notes and docs",
            "description": "Notes and artifacts flagged as outdated in Backtrail, with the reason and superseding refs.",
            "inputSchema": {"type": "object", "properties": {
                "limit": {"type": "integer", "minimum": 1, "maximum": 50}
            }},
            "annotations": read_only
        },
        {
            "name": "sessions",
            "title": "Recent coding sessions",
            "description": "Recent indexed coding-agent sessions and notes, optionally for one project/thread.",
            "inputSchema": {"type": "object", "properties": {
                "project": {"type": "string", "description": "Optional project/thread name"},
                "limit": {"type": "integer", "minimum": 1, "maximum": 50}
            }},
            "annotations": read_only
        },
        {
            "name": "status",
            "title": "Trail status",
            "description": "Backtrail coverage and health: sessions read, pending, running, failed, plus total threads, PRs, and stale docs.",
            "inputSchema": {"type": "object", "properties": {}},
            "annotations": read_only
        }
    ])
}

fn call(c: &Connection, id: &Value, params: &Value) -> Value {
    let args = &params["arguments"];
    let arg = |name: &str| args[name].as_str().unwrap_or("").trim().to_string();
    let num = |name: &str, default: i64, max: i64| -> i64 {
        args[name].as_i64().unwrap_or(default).clamp(1, max)
    };
    let text = match params["name"].as_str().unwrap_or("") {
        "brief" => brief(c, &arg("project")),
        "search" => find(
            c,
            &arg("query"),
            usize::try_from(num("limit", SEARCH_LIMIT, 30)).unwrap_or(1),
        ),
        "item" => item(c, &arg("id")),
        "recent" => recent(
            c,
            &arg("project"),
            &arg("type"),
            &arg("state"),
            num("limit", RECENT_LIMIT, 50),
        ),
        "threads" => threads(c, &arg("state")),
        "prs" => prs(c, &arg("repo"), &arg("state"), num("limit", 25, 50)),
        "stale" => stale(c, num("limit", 25, 50)),
        "sessions" => sessions(c, &arg("project"), num("limit", 20, 50)),
        "status" => status(c),
        _ => return error(id, -32602, "Unknown tool"),
    };
    result(
        id,
        &json!({"content": [{"type": "text", "text": text}], "isError": false, "resultType": "complete"}),
    )
}

fn brief(c: &Connection, project: &str) -> String {
    if project.is_empty() {
        views::brief(c, None, views::Detail::Short)
    } else if db::thread_exists(c, project) {
        views::brief(c, Some(project), views::Detail::Full)
    } else {
        format!("No project called {project}.")
    }
}

fn line(row: &Value) -> String {
    format!(
        "{} [{}] {} {} {}: {}{}",
        s(row, "id"),
        s(row, "thread"),
        s(row, "type"),
        search::shown_state(row),
        s(row, "day"),
        s(row, "title"),
        search::newer_note(row)
    )
}

fn find(c: &Connection, query: &str, limit: usize) -> String {
    if query.is_empty() {
        return "Give some words to search for.".into();
    }
    let items = search::search_items(c, query, &Filters::default(), limit);
    let lines: Vec<String> = items.iter().map(line).collect();
    if lines.is_empty() {
        format!("No items match {query}.")
    } else {
        lines.join("\n")
    }
}

fn item(c: &Connection, id: &str) -> String {
    let rows = db::rows(
        c,
        "SELECT id, type, thread, title, body, state, speaker, answer, created, updated FROM claims WHERE id = ?1",
        params![id],
    );
    rows.first().map_or_else(
        || format!("No item {id}."),
        |row| without_home(&serde_json::to_string_pretty(row).unwrap_or_default()),
    )
}

fn without_home(text: &str) -> String {
    match std::env::var("HOME") {
        Ok(home) if !home.is_empty() => text.replace(&home, "~"),
        _ => text.to_string(),
    }
}

fn recent(c: &Connection, project: &str, kind: &str, state: &str, limit: i64) -> String {
    let rows = db::rows(
        c,
        "SELECT id, type, thread, title, state, label,
                (SELECT substr(COALESCE(NULLIF(c.asserted_at,''), c.created, ''),1,10) FROM claims c WHERE c.id=item.id) AS day,
                (SELECT ifnull(c.speaker,'') FROM claims c WHERE c.id=item.id) AS speaker
         FROM item
         WHERE superseded_by IS NULL AND type != 'turn'
           AND (?1 = '' OR thread = ?1 OR thread IN (SELECT name FROM threads WHERE parent = ?1))
           AND (?2 = '' OR type = ?2)
           AND (?3 = '' OR ifnull(label, state) = ?3 OR (state = ?3 AND ?3 IN ('proposed','rejected','parked','superseded')) OR (?3 = 'done' AND label IN ('proven','confirmed','quoted'))
             OR (?3 = 'open' AND label IN ('doing','eyes')))
         ORDER BY COALESCE(updated, created) DESC LIMIT ?4",
        params![project, kind, state, limit],
    );
    if rows.is_empty() {
        "Nothing found.".into()
    } else {
        rows.iter().map(line).collect::<Vec<_>>().join("\n")
    }
}

fn threads(c: &Connection, state: &str) -> String {
    let state = if state.eq_ignore_ascii_case("active") {
        "moving"
    } else {
        state
    };
    let rows = db::rows(
        c,
        "SELECT t.name, COALESCE(t.state, '') AS state, COALESCE(t.kind, '') AS kind,
                COALESCE(t.parent, '') AS parent, MAX(COALESCE(t.updated, t.created, ''), COALESCE((SELECT MAX(COALESCE(i.updated, i.created)) FROM item i WHERE i.thread = t.name), '')) AS updated,
                (SELECT COUNT(*) FROM item i WHERE i.thread = t.name AND i.superseded_by IS NULL AND (i.label IN ('open','doing','eyes','suggested') OR (i.type = 'question' AND i.state = 'open'))) AS open_items
         FROM threads t
         WHERE (?1 = '' OR LOWER(COALESCE(t.state, '')) = LOWER(?1))
         ORDER BY open_items DESC, updated DESC, t.name ASC",
        params![state],
    );
    if rows.is_empty() {
        return if state.is_empty() {
            "No threads found.".into()
        } else {
            format!("No project is {state}. A project is active, built, parked, dropped or open.")
        };
    }
    let active: BTreeSet<&str> = rows
        .iter()
        .filter(|r| s(r, "state") == "moving")
        .map(|r| match s(r, "parent") {
            "" => s(r, "name"),
            parent => parent,
        })
        .collect();
    let names = active.into_iter().collect::<Vec<_>>();
    let lead = (!names.is_empty())
        .then(|| format!("Active now, {} projects: {}", names.len(), names.join(", ")));
    let lines = rows.iter().map(|r| {
        let parent = s(r, "parent");
        let parent_tag = if parent.is_empty() {
            String::new()
        } else {
            format!(" (under {parent})")
        };
        let open = r["open_items"].as_i64().unwrap_or(0);
        format!(
            "{}{} [{} {}]: {} open · updated {}",
            s(r, "name"),
            parent_tag,
            s(r, "kind"),
            s(r, "state"),
            open,
            s(r, "updated")
        )
    });
    lead.into_iter().chain(lines).collect::<Vec<_>>().join("\n")
}

fn prs(c: &Connection, repo: &str, state: &str, limit: i64) -> String {
    let rows = db::rows(
        c,
        "SELECT repo, number, COALESCE(title, '') AS title, state,
                COALESCE(merged_at, closed_at, created_at, checked_at, '') AS at
         FROM pr_state
         WHERE (?1 = '' OR LOWER(repo) LIKE '%' || LOWER(?1) || '%')
           AND (?2 = '' OR UPPER(state) = UPPER(?2))
         ORDER BY COALESCE(merged_at, closed_at, created_at, checked_at) DESC, number DESC
         LIMIT ?3",
        params![repo, state, limit],
    );
    if rows.is_empty() {
        return "No matching PRs found.".into();
    }
    rows.iter()
        .map(|r| {
            let num = r["number"].as_i64().unwrap_or(0);
            let at = s(r, "at");
            let date_part = at.get(..10).unwrap_or(at);
            format!(
                "{}#{} [{}] ({}): {}",
                s(r, "repo"),
                num,
                s(r, "state"),
                date_part,
                s(r, "title")
            )
        })
        .collect::<Vec<_>>()
        .join("\n")
}

fn stale(c: &Connection, limit: i64) -> String {
    let rows = db::rows(
        c,
        "SELECT COALESCE(src.path, src.ref, '') AS target,
                COALESCE(src.thread, '') AS thread,
                COALESCE(d.reason, '') AS reason,
                COALESCE(d.by_refs, '') AS by_refs
         FROM doc_stale d
         JOIN sources src ON src.id = d.source_id
         WHERE d.stale = 1
         ORDER BY COALESCE(d.checked, '') DESC, d.source_id DESC
         LIMIT ?1",
        params![limit],
    );
    if rows.is_empty() {
        return "No stale notes or docs.".into();
    }
    let out = rows
        .iter()
        .map(|r| {
            let by = s(r, "by_refs");
            let by_tag = if by.is_empty() {
                String::new()
            } else {
                format!(" [by {by}]")
            };
            format!(
                "[{}] {}: {}{}",
                s(r, "thread"),
                s(r, "target"),
                s(r, "reason"),
                by_tag
            )
        })
        .collect::<Vec<_>>()
        .join("\n");
    without_home(&out)
}

fn sessions(c: &Connection, project: &str, limit: i64) -> String {
    let rows = db::rows(
        c,
        "SELECT ref, kind, COALESCE(harness, '') AS harness,
                COALESCE(thread, project, '') AS thread,
                COALESCE(title, '') AS title,
                nturns, COALESCE(last_ts, first_ts, '') AS last_ts
         FROM sources
         WHERE (?1 = '' OR thread = ?1 OR project = ?1 OR thread IN (SELECT name FROM threads WHERE parent = ?1))
         ORDER BY COALESCE(last_ts, first_ts) DESC, id DESC
         LIMIT ?2",
        params![project, limit],
    );
    if rows.is_empty() {
        return "No sessions found.".into();
    }
    let out = rows
        .iter()
        .map(|r| {
            let turns = r["nturns"].as_i64().unwrap_or(0);
            let ts = s(r, "last_ts");
            let date_part = ts.get(..16).unwrap_or(ts);
            let h = s(r, "harness");
            let kind = if h.is_empty() { s(r, "kind") } else { h };
            format!(
                "{} [{} · {}] ({}, {}t): {}",
                s(r, "ref"),
                s(r, "thread"),
                kind,
                date_part,
                turns,
                s(r, "title")
            )
        })
        .collect::<Vec<_>>()
        .join("\n");
    without_home(&out)
}

fn status(c: &Connection) -> String {
    let summary = coverage::one_line(c);
    let list = coverage::sessions(c);
    let tally = coverage::tally(&list)
        .into_iter()
        .map(|(st, n)| format!("{}: {n}", st.label()))
        .collect::<Vec<_>>()
        .join(", ");
    let count = |sql: &str| -> i64 { c.query_row(sql, [], |r| r.get(0)).unwrap_or(0) };
    let n_threads = count("SELECT COUNT(*) FROM threads");
    let n_prs = count("SELECT COUNT(*) FROM pr_state");
    let n_open_prs = count("SELECT COUNT(*) FROM pr_state WHERE UPPER(state) = 'OPEN'");
    let n_stale = count("SELECT COUNT(*) FROM doc_stale WHERE stale = 1");
    format!(
        "{summary}\nSessions ({} total): {tally}\nThreads: {n_threads} · PRs: {n_prs} ({n_open_prs} open) · Stale docs: {n_stale}",
        list.len()
    )
}
