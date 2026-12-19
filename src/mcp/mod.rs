use std::io::{BufRead, Write};

use rusqlite::{Connection, OpenFlags, params};
use serde_json::{Value, json};

use crate::db::{self, s};
use crate::search::{self, Filters, Mode};
use crate::views;

const LEGACY_VERSIONS: [&str; 3] = ["2025-03-26", "2025-06-18", "2025-11-25"];
const MODERN_VERSION: &str = "2026-07-28";
const SEARCH_LIMIT: usize = 12;
const RECENT_LIMIT: i64 = 10;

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
        "instructions": "Read-only view of Backtrail: projects in motion, decisions, steps and questions."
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
            "inputSchema": {"type": "object", "properties": {"query": {"type": "string"}}, "required": ["query"]},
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
            "description": "The latest decisions, steps or questions, optionally for one project (with its sub-projects) and one type.",
            "inputSchema": {"type": "object", "properties": {
                "project": {"type": "string"},
                "type": {"type": "string", "enum": ["decision", "step", "question"]}
            }},
            "annotations": read_only
        }
    ])
}

fn call(c: &Connection, id: &Value, params: &Value) -> Value {
    let args = &params["arguments"];
    let arg = |name: &str| args[name].as_str().unwrap_or("").trim().to_string();
    let text = match params["name"].as_str().unwrap_or("") {
        "brief" => brief(c, &arg("project")),
        "search" => find(c, &arg("query")),
        "item" => item(c, &arg("id")),
        "recent" => recent(c, &arg("project"), &arg("type")),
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
        "{} [{}] {} {}: {}",
        s(row, "id"),
        s(row, "thread"),
        s(row, "type"),
        s(row, "state"),
        s(row, "title")
    )
}

fn find(c: &Connection, query: &str) -> String {
    if query.is_empty() {
        return "Give some words to search for.".into();
    }
    let filters = Filters {
        thread: String::new(),
        kind: String::new(),
        state: String::new(),
        from: String::new(),
        to: String::new(),
    };
    let found = search::search(c, query, &filters, Mode::Semantic);
    let lines: Vec<String> = found["items"]
        .as_array()
        .map(|items| items.iter().take(SEARCH_LIMIT).map(line).collect())
        .unwrap_or_default();
    if lines.is_empty() {
        format!("No items match {query}.")
    } else {
        lines.join("\n")
    }
}

fn item(c: &Connection, id: &str) -> String {
    let rows = db::rows(
        c,
        "SELECT id, type, thread, title, body, state, answer, created, updated FROM item WHERE id = ?1",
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

fn recent(c: &Connection, project: &str, kind: &str) -> String {
    let rows = db::rows(
        c,
        "SELECT id, type, thread, title, state FROM item
         WHERE superseded_by IS NULL AND type != 'turn'
           AND (?1 = '' OR thread = ?1 OR thread IN (SELECT name FROM threads WHERE parent = ?1))
           AND (?2 = '' OR type = ?2)
         ORDER BY COALESCE(updated, created) DESC LIMIT ?3",
        params![project, kind, RECENT_LIMIT],
    );
    if rows.is_empty() {
        "Nothing found.".into()
    } else {
        rows.iter().map(line).collect::<Vec<_>>().join("\n")
    }
}
