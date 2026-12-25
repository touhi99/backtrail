use crate::items::{self, Verdict};
use crate::proof::Verdict as Seen;
use crate::search::Filters;
use crate::{db, kg, search, views};
use rusqlite::Connection;
use serde_json::{Value, json};
use std::sync::{Mutex, PoisonError};
use std::time::Duration;
use tiny_http::{Header, Method, Request, Response, Server};

type Reply = Response<std::io::Cursor<Vec<u8>>>;

const WORKERS: usize = 4;

#[derive(rust_embed::RustEmbed)]
#[folder = "app/dist/"]
#[allow_missing = true]
struct Assets;

fn png_reply(bytes: Vec<u8>) -> Reply {
    Response::from_data(bytes).with_header(
        Header::from_bytes("Content-Type", "image/png").expect("static header is valid"),
    )
}

fn asset(path: &str) -> Option<Reply> {
    let name = path.trim_start_matches('/');
    let name = if name.is_empty() { "index.html" } else { name };
    let file = match Assets::get(name) {
        Some(file) => file,
        None if name.starts_with("assets/") => return None,
        None => Assets::get("index.html")?,
    };
    let mime = match name.rsplit('.').next().unwrap_or("") {
        "js" => "text/javascript",
        "css" => "text/css",
        "svg" => "image/svg+xml",
        "png" => "image/png",
        "woff2" => "font/woff2",
        "json" => "application/json",
        _ => "text/html; charset=utf-8",
    };
    let cache = if name.starts_with("assets/") {
        "public, max-age=31536000, immutable"
    } else {
        "no-cache"
    };
    Some(
        Response::from_data(file.data.to_vec())
            .with_header(Header::from_bytes("Content-Type", mime).expect("static header is valid"))
            .with_header(
                Header::from_bytes("Cache-Control", cache).expect("static header is valid"),
            ),
    )
}

fn json_reply(v: &Value) -> Reply {
    Response::from_string(v.to_string()).with_header(
        Header::from_bytes("Content-Type", "application/json").expect("static header is valid"),
    )
}

fn error_reply(status: u16, message: &str) -> Reply {
    json_reply(&json!({"error": message})).with_status_code(status)
}

#[expect(
    clippy::fn_params_excessive_bools,
    reason = "private helper; every call passes another function's result"
)]
fn done(ok: bool) -> Value {
    json!({"ok": ok})
}

fn done_or_error(result: anyhow::Result<Value>) -> Value {
    result.unwrap_or_else(|error| json!({"ok": false, "error": error.to_string()}))
}

fn url_decode(text: &str) -> String {
    let bytes = text.as_bytes();
    let mut out = vec![];
    let mut i = 0;
    while i < bytes.len() {
        let hex = (bytes[i] == b'%').then(|| text.get(i + 1..i + 3)).flatten();
        match (bytes[i], hex.and_then(|h| u8::from_str_radix(h, 16).ok())) {
            (_, Some(byte)) => {
                out.push(byte);
                i += 2;
            }
            (b'+', _) => out.push(b' '),
            (byte, _) => out.push(byte),
        }
        i += 1;
    }
    String::from_utf8_lossy(&out).to_string()
}

struct Query(Vec<(String, String)>);

impl Query {
    fn parse(url: &str) -> Self {
        let query = url.split_once('?').map_or("", |x| x.1);
        Query(
            query
                .split('&')
                .filter_map(|kv| kv.split_once('='))
                .map(|(k, v)| (k.to_string(), url_decode(v)))
                .collect(),
        )
    }
    fn get(&self, key: &str) -> String {
        self.0
            .iter()
            .find(|(k, _)| k == key)
            .map(|(_, v)| v.clone())
            .unwrap_or_default()
    }
    fn id(&self, key: &str) -> i64 {
        self.get(key).parse().unwrap_or(0)
    }
}

fn loopback(value: &str) -> bool {
    let rest = value.strip_prefix("http://").unwrap_or(value);
    let host = match rest.strip_prefix('[') {
        Some(v6) => v6.split(']').next(),
        None => rest.split(':').next(),
    };
    matches!(host, Some("127.0.0.1" | "localhost" | "::1"))
}

fn from_this_machine(rq: &Request) -> bool {
    let header = |name: &'static str| {
        rq.headers()
            .iter()
            .find(|h| h.field.equiv(name))
            .map(|h| h.value.as_str())
    };
    header("Host").is_some_and(loopback) && header("Origin").is_none_or(loopback)
}

fn get(c: &Connection, path: &str, q: &Query) -> Option<Value> {
    Some(match path {
        "/api/today" => views::today(c),
        "/api/corrections" => crate::corrections::view(c),
        "/api/corrections/messages" => {
            crate::corrections::messages(c, &q.get("kind"), &q.get("thread"), &q.get("week"))
        }
        "/api/thread/page" => views::page(c, &q.get("name"), &q.get("item")),
        "/api/thread/list" => views::list(
            c,
            &q.get("name"),
            &q.get("list"),
            usize::try_from(q.id("offset")).unwrap_or(0),
            usize::try_from(q.id("limit")).unwrap_or(0),
        ),
        "/api/focus" => views::focus(c, &q.get("thread")),
        "/api/items" => views::items(
            c,
            &q.get("type"),
            &q.get("state"),
            &q.get("thread"),
            &q.get("kind"),
        ),
        "/api/source" => views::source(c, q.id("id")),
        "/api/source_raw" => views::source_file(c, q.id("id")),
        "/api/source_id" => json!({"id": db::source_id(c, &q.get("ref")).unwrap_or(0)}),
        "/api/trail" => views::trail(c, &q.get("since")),
        "/api/home" => views::home(c),
        "/api/log" => json!(db::rows(
            c,
            "SELECT ts, actor, action, target, detail FROM log ORDER BY id DESC LIMIT 80",
            &[]
        )),
        "/api/search" => {
            let filters = Filters {
                thread: q.get("thread"),
                kind: q.get("kind"),
                state: q.get("state"),
                from: q.get("from"),
                to: q.get("to"),
            };
            search::search(
                c,
                &q.get("q"),
                &filters,
                if q.get("mode") == "text" {
                    search::Mode::Text
                } else {
                    search::Mode::Semantic
                },
            )
        }
        "/api/kg" => kg::screen::entities(c),
        "/api/kg/graph" => kg::screen::graph(c),
        "/api/kg/lineage" => kg::screen::lineage(c),
        "/api/kg/lanes" => {
            let replaced = if q.get("replaced") == "0" {
                kg::decisions::Replaced::Hide
            } else {
                kg::decisions::Replaced::Show
            };
            kg::decisions::lanes(c, &q.get("only"), &replaced)
        }
        "/api/kg/decisions" => kg::decisions::project(c, &q.get("project"), &q.get("d")),
        "/api/kg/chain" => kg::decisions::chain(c, &q.get("id")),
        "/api/kg/claims" => kg::screen::claims(
            c,
            &q.get("entity"),
            &q.get("q"),
            &q.get("status"),
            &q.get("speaker"),
        ),
        _ => return None,
    })
}

fn post(c: &Connection, path: &str, body: &Value) -> Option<Value> {
    let text = |key: &str| body[key].as_str().unwrap_or("");
    let flag = |key: &str| body[key].as_bool() == Some(true);
    let id = text("id");
    Some(match path {
        "/api/tick" => done(items::tick(c, id)),
        "/api/doing" => done(items::toggle_doing(c, id)),
        "/api/skip_session" => done(items::skip_session(
            c,
            body["id"].as_i64().unwrap_or(0),
            "owner",
        )),
        "/api/notyet" => done(items::not_yet(c, id)),
        "/api/seen" => {
            let verdict = if flag("works") {
                Seen::Works
            } else {
                Seen::Broken
            };
            done(crate::proof::clicked(c, id, verdict))
        }
        "/api/keep" => done(items::still_wanted(c, id)),
        "/api/answer" => done_or_error(items::answer(c, id, text("text").trim()).map(done)),
        "/api/add" => {
            let kind = body["type"].as_str().unwrap_or("step");
            let added = items::capture(
                c,
                text("thread"),
                kind,
                text("tag"),
                text("text").trim(),
                text("body").trim(),
            );
            done_or_error(added.map(|id| json!({"ok": true, "id": id})))
        }
        "/api/idea" => done_or_error(
            items::idea(c, text("text").trim()).map(|thread| json!({"ok": true, "thread": thread})),
        ),
        "/api/review" => {
            let verdict = match (flag("accept"), flag("park")) {
                (true, _) => Verdict::Accept,
                (false, true) => Verdict::Park,
                (false, false) => Verdict::Reject,
            };
            done(items::review(c, id, verdict, text("reason")))
        }
        "/api/relation" => done(items::review_relation(
            c,
            text("a"),
            text("b"),
            text("kind"),
            if flag("accept") {
                items::RelationVerdict::Accept
            } else {
                items::RelationVerdict::Reject
            },
        )),
        "/api/move" => done(items::move_to(c, id, text("thread"))),
        "/api/recap" => done_or_error(crate::recap::start(c, text("thread"))),
        "/api/supersede" => done(items::supersede(c, id, text("reason"))),
        "/api/kg/entity" => {
            let name = text("name").trim();
            let kind = body["kind"].as_str().unwrap_or("project");
            let target = match (name.is_empty(), kind, text("alias_of")) {
                (true, _, _) => None,
                (_, "ignore", _) => {
                    kg::entities::ignore_suggestion(c, name);
                    return Some(done(true));
                }
                (_, "unignore", _) => {
                    return Some(done(kg::entities::unignore_suggestion(c, name)));
                }
                (_, _, "") => {
                    kg::entities::add(c, name, kind, &[name.to_lowercase()]);
                    Some(name)
                }
                (_, _, entity) => kg::entities::add_alias(c, entity, name).then_some(entity),
            };
            match target.and_then(|t| kg::entities::find(c, t)) {
                None => done(false),
                Some((id, ename)) => json!({
                    "ok": true,
                    "entity": ename,
                    "linked": db::count(c, "SELECT COUNT(*) FROM claim_about WHERE entity_id=?1", &[&id]),
                    "unread": kg::extract::unread(c, &ename),
                    "calls_each": kg::extract::calls_each(c),
                }),
            }
        }
        "/api/kg/extract" => {
            let entity = text("entity");
            let limit = body["limit"].as_u64().unwrap_or(10).clamp(1, 40);
            done_or_error(kg::extract::start_in_background(c, entity, limit as usize))
        }
        _ => return None,
    })
}

fn handle(c: &Connection, rq: &mut Request) -> Reply {
    if !from_this_machine(rq) {
        return error_reply(403, "forbidden");
    }
    let url = rq.url().to_string();
    let path = url.split('?').next().unwrap_or("/");
    let reply = match rq.method() {
        Method::Get if !path.starts_with("/api/") => {
            return asset(path).unwrap_or_else(|| {
                let message = if Assets::get("index.html").is_none() {
                    "the web app is not installed in this build; run install.sh with the web frontend"
                } else {
                    "not found"
                };
                error_reply(404, message)
            });
        }
        Method::Get if path == "/api/proof/picture" => {
            return crate::proof::picture(c, Query::parse(&url).id("id"))
                .map_or_else(|| error_reply(404, "not found"), png_reply);
        }
        Method::Get => get(c, path, &Query::parse(&url)),
        Method::Post => {
            let mut raw = String::new();
            rq.as_reader().read_to_string(&mut raw).ok();
            post(c, path, &serde_json::from_str(&raw).unwrap_or(Value::Null))
        }
        _ => None,
    };
    reply.map_or_else(|| error_reply(404, "not found"), |v| json_reply(&v))
}

fn background_scan() {
    let mut warned = false;
    loop {
        let pass = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
            let c = db::open();
            crate::ingest::rescan(&c);
            crate::resolve::expire(&c);
            crate::kg::entities::apply_aliases(&c);
            match crate::embed::run(&c, crate::config::cfg().embeddings.batch_cap) {
                Err(e) if !warned => {
                    warned = true;
                    eprintln!("embed: {e} (further errors are not printed)");
                }
                Ok(_) => warned = false,
                Err(_) => {}
            }
            start_sweep(&c);
        }));
        if pass.is_err() {
            eprintln!("background scan failed; retrying in 5 minutes");
        }
        std::thread::sleep(Duration::from_secs(300));
    }
}

fn start_sweep(c: &Connection) {
    let queued = crate::coverage::sessions(c)
        .iter()
        .any(|x| x.state.queued())
        || crate::coverage::graph(c).unresolved > 0;
    if !queued {
        return;
    }
    let script = std::env::current_exe()
        .and_then(|p| p.canonicalize())
        .ok()
        .and_then(|exe| {
            exe.ancestors()
                .map(|a| a.join("skill/sweep.sh"))
                .find(|p| p.exists())
        });
    match script {
        Some(path) => {
            match std::process::Command::new(path)
                .stdin(std::process::Stdio::null())
                .stdout(std::process::Stdio::null())
                .stderr(std::process::Stdio::null())
                .spawn()
            {
                Ok(mut child) => {
                    std::thread::spawn(move || child.wait());
                }
                Err(e) => eprintln!("sweep: cannot start: {e}"),
            }
        }
        None => eprintln!("sweep: skill/sweep.sh not found next to the build"),
    }
}

pub fn serve(c: &Connection, port: u16) {
    let server = Server::http(format!("127.0.0.1:{port}")).unwrap_or_else(|e| {
        eprintln!("cannot listen on 127.0.0.1:{port}: {e}. Another `bt serve` (or the login agent) probably holds the port; stop it first.");
        std::process::exit(1);
    });
    println!("backtrail on http://127.0.0.1:{port}");
    if !db::is_demo() {
        std::thread::spawn(background_scan);
    }
    let more: Vec<Connection> = (1..WORKERS).map(|_| db::open()).collect();
    let search = Mutex::new(db::open());
    std::thread::scope(|scope| {
        for conn in more {
            let (server, search) = (&server, &search);
            scope.spawn(move || answer(&conn, search, server));
        }
        answer(c, &search, &server);
    });
}

fn answer(c: &Connection, search: &Mutex<Connection>, server: &Server) {
    for mut rq in server.incoming_requests() {
        let reply = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
            if rq.url().split('?').next() == Some("/api/search") {
                let c = search.lock().unwrap_or_else(PoisonError::into_inner);
                handle(&c, &mut rq)
            } else {
                handle(c, &mut rq)
            }
        }))
        .unwrap_or_else(|_| error_reply(500, "internal error"));
        rq.respond(reply).ok();
    }
}
