use super::{Session, Turn, env_dir, home_dir, jsonl};
use rusqlite::{Connection, OpenFlags};
use serde_json::Value;
use std::io::{BufRead, BufReader};
use std::path::{Path, PathBuf};

const PRODUCTS: [&str; 3] = ["antigravity-cli", "antigravity", "antigravity-ide"];

fn root() -> PathBuf {
    env_dir("GEMINI_CLI_HOME")
        .unwrap_or_else(home_dir)
        .join(".gemini")
}

pub fn files() -> Vec<PathBuf> {
    let mut out = vec![];
    let base = root();
    for product in PRODUCTS {
        let brain = base.join(product).join("brain");
        for conv in std::fs::read_dir(&brain).into_iter().flatten().flatten() {
            let logs = conv.path().join(".system_generated/logs");
            let full = logs.join("transcript_full.jsonl");
            let compact = logs.join("transcript.jsonl");
            if full.is_file() {
                out.push(full);
            } else if compact.is_file() {
                out.push(compact);
            }
        }
    }
    out
}

fn conversation_id(p: &Path) -> Option<String> {
    let conv_dir = p.parent()?.parent()?.parent()?;
    let id = conv_dir.file_name()?.to_string_lossy().to_string();
    (!id.is_empty()).then_some(id)
}

fn product_dir(p: &Path) -> Option<&Path> {
    p.parent()?.parent()?.parent()?.parent()?.parent()
}

fn percent_decode(s: &str) -> String {
    let bytes = s.as_bytes();
    let mut out = Vec::with_capacity(bytes.len());
    let mut i = 0;
    while i < bytes.len() {
        if bytes[i] == b'%'
            && i + 2 < bytes.len()
            && let Some(hex) = std::str::from_utf8(&bytes[i + 1..i + 3])
                .ok()
                .and_then(|h| u8::from_str_radix(h, 16).ok())
        {
            out.push(hex);
            i += 3;
            continue;
        }
        out.push(bytes[i]);
        i += 1;
    }
    String::from_utf8(out).unwrap_or_else(|_| s.to_string())
}

fn first_workspace(uris_json: &str) -> String {
    let Ok(Value::Array(arr)) = serde_json::from_str::<Value>(uris_json) else {
        return String::new();
    };
    let Some(uri) = arr.first().and_then(Value::as_str) else {
        return String::new();
    };
    let path = uri.strip_prefix("file://").unwrap_or(uri);
    percent_decode(path)
}

struct Summary {
    title: String,
    cwd: String,
    is_subagent: bool,
}

fn summary_from_db(product: &Path, id: &str) -> Option<Summary> {
    let db_path = product.join("conversation_summaries.db");
    if !db_path.is_file() {
        return None;
    }
    let flags = OpenFlags::SQLITE_OPEN_READ_ONLY | OpenFlags::SQLITE_OPEN_NO_MUTEX;
    let conn = Connection::open_with_flags(&db_path, flags).ok()?;
    let _ = conn.busy_timeout(std::time::Duration::from_millis(250));
    conn.query_row(
        "SELECT ifnull(title, ''), ifnull(workspace_uris, '[]'), ifnull(parent_conversation_id, ''), ifnull(nesting_depth, 0)
         FROM conversation_summaries WHERE conversation_id = ?1",
        [id],
        |r| {
            let title: String = r.get(0)?;
            let uris: String = r.get(1)?;
            let parent: String = r.get(2)?;
            let depth: i64 = r.get(3)?;
            Ok(Summary {
                title,
                cwd: first_workspace(&uris),
                is_subagent: !parent.is_empty() || depth > 0,
            })
        },
    )
    .ok()
}

fn cwd_from_history(product: &Path, id: &str) -> String {
    let Ok(raw) = std::fs::read_to_string(product.join("history.jsonl")) else {
        return String::new();
    };
    jsonl(&raw)
        .filter(|e| e["conversationId"].as_str() == Some(id))
        .last()
        .and_then(|e| e["workspace"].as_str().map(str::to_string))
        .unwrap_or_default()
}

fn user_text(content: &str) -> &str {
    if let Some((_, after)) = content.split_once("<USER_REQUEST>") {
        after
            .split_once("</USER_REQUEST>")
            .map_or(after, |(inner, _)| inner)
            .trim()
    } else {
        content.trim()
    }
}

pub fn parse(p: &Path) -> Option<Session> {
    let id = conversation_id(p)?;
    let product = product_dir(p);
    let summary = product.and_then(|d| summary_from_db(d, &id));
    if summary.as_ref().is_some_and(|s| s.is_subagent) {
        return None;
    }
    let title = summary
        .as_ref()
        .map_or_else(String::new, |s| s.title.clone());
    let mut cwd = summary.map_or_else(String::new, |s| s.cwd);
    if cwd.is_empty()
        && let Some(d) = product
    {
        cwd = cwd_from_history(d, &id);
    }

    let file = std::fs::File::open(p).ok()?;
    let mut turns = vec![];
    for line in BufReader::new(file).lines().map_while(Result::ok) {
        if !line.contains("\"USER_INPUT\"") && !line.contains("\"PLANNER_RESPONSE\"") {
            continue;
        }
        let Ok(v) = serde_json::from_str::<Value>(&line) else {
            continue;
        };
        let ts = v["created_at"].as_str().unwrap_or("");
        match v["type"].as_str() {
            Some("USER_INPUT") => {
                let from_user = v["source"].as_str().is_none_or(|s| s.starts_with("USER"));
                if from_user && let Some(content) = v["content"].as_str() {
                    turns.extend(Turn::new("user", ts, user_text(content)));
                }
            }
            Some("PLANNER_RESPONSE") => {
                if let Some(content) = v["content"].as_str() {
                    turns.extend(Turn::new("assistant", ts, content));
                }
            }
            _ => {}
        }
    }
    if turns.is_empty()
        || turns
            .first()
            .is_some_and(|t| t.role == "user" && t.text.starts_with("BACKTRAIL-CALL"))
    {
        return None;
    }
    Some(Session {
        harness: "antigravity".into(),
        id,
        cwd,
        title,
        turns,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn unwraps_user_request_tags() {
        let raw = "<USER_REQUEST>\nTrack all agy sessions in Backtrail\n</USER_REQUEST>\n<ADDITIONAL_METADATA>\nThe current local time is: 2026-12-20T01:34:29+01:00.\n</ADDITIONAL_METADATA>";
        assert_eq!(user_text(raw), "Track all agy sessions in Backtrail");
    }

    #[test]
    fn falls_back_to_plain_user_text() {
        assert_eq!(
            user_text("  Plain prompt without tags  "),
            "Plain prompt without tags"
        );
    }

    #[test]
    fn parses_file_uri_and_decodes_spaces() {
        assert_eq!(
            first_workspace(r#"["file:///Users/dev/My%20Projects/backtrail"]"#),
            "/Users/dev/My Projects/backtrail"
        );
    }

    #[test]
    fn parses_transcript_with_summary_and_skips_subagent() {
        let tmp = std::env::temp_dir().join(format!("bt-agy-test-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&tmp);
        let prod = tmp.join("antigravity-cli");
        let conv = prod.join("brain/11111111-2222-3333-4444-555555555555/.system_generated/logs");
        let sub = prod.join("brain/aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee/.system_generated/logs");
        std::fs::create_dir_all(&conv).unwrap();
        std::fs::create_dir_all(&sub).unwrap();

        let db = Connection::open(prod.join("conversation_summaries.db")).unwrap();
        db.execute_batch(
            "CREATE TABLE conversation_summaries (
                conversation_id TEXT PRIMARY KEY,
                title TEXT NOT NULL DEFAULT '',
                workspace_uris TEXT NOT NULL DEFAULT '[]',
                parent_conversation_id TEXT NOT NULL DEFAULT '',
                nesting_depth INTEGER NOT NULL DEFAULT 0
            );
            INSERT INTO conversation_summaries VALUES
                ('11111111-2222-3333-4444-555555555555', 'Add Antigravity reader', '[\"file:///Users/dev/Desktop/coding/backtrail\"]', '', 0),
                ('aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee', 'Subagent task', '[\"file:///Users/dev/Desktop/coding/backtrail\"]', '11111111-2222-3333-4444-555555555555', 1);",
        )
        .unwrap();

        let body = concat!(
            "{\"step_index\":0,\"source\":\"USER_EXPLICIT\",\"type\":\"USER_INPUT\",\"created_at\":\"2026-12-20T00:34:29Z\",\"content\":\"<USER_REQUEST>\\nPlease track Antigravity sessions in Backtrail\\n</USER_REQUEST>\\n<ADDITIONAL_METADATA>ignored</ADDITIONAL_METADATA>\"}\n",
            "{\"step_index\":1,\"source\":\"MODEL\",\"type\":\"PLANNER_RESPONSE\",\"created_at\":\"2026-12-20T00:34:30Z\",\"thinking\":\"hidden reasoning\",\"tool_calls\":[{\"name\":\"read_file\"}]}\n",
            "{\"step_index\":2,\"source\":\"MODEL\",\"type\":\"GENERIC\",\"created_at\":\"2026-12-20T00:34:31Z\",\"content\":\"tool output that should be ignored\"}\n",
            "{\"step_index\":3,\"source\":\"SYSTEM\",\"type\":\"SYSTEM_MESSAGE\",\"created_at\":\"2026-12-20T00:34:32Z\",\"content\":\"system message that should be ignored\"}\n",
            "{\"step_index\":4,\"source\":\"MODEL\",\"type\":\"PLANNER_RESPONSE\",\"created_at\":\"2026-12-20T00:34:35Z\",\"thinking\":\"more reasoning\",\"content\":\"Added a native Antigravity reader to Backtrail.\"}\n"
        );
        let main_log = conv.join("transcript_full.jsonl");
        let sub_log = sub.join("transcript_full.jsonl");
        std::fs::write(&main_log, body).unwrap();
        std::fs::write(&sub_log, body).unwrap();

        let parsed = parse(&main_log).expect("main session should parse");
        assert_eq!(parsed.harness, "antigravity");
        assert_eq!(parsed.id, "11111111-2222-3333-4444-555555555555");
        assert_eq!(parsed.title, "Add Antigravity reader");
        assert_eq!(parsed.cwd, "/Users/dev/Desktop/coding/backtrail");
        assert_eq!(parsed.turns.len(), 2);
        assert_eq!(parsed.turns[0].role, "user");
        assert_eq!(
            parsed.turns[0].text,
            "Please track Antigravity sessions in Backtrail"
        );
        assert_eq!(parsed.turns[1].role, "assistant");
        assert_eq!(
            parsed.turns[1].text,
            "Added a native Antigravity reader to Backtrail."
        );

        assert!(parse(&sub_log).is_none(), "subagent should be skipped");

        let internal_dir =
            prod.join("brain/bbbbbbbb-cccc-dddd-eeee-ffffffffffff/.system_generated/logs");
        std::fs::create_dir_all(&internal_dir).unwrap();
        let internal_log = internal_dir.join("transcript_full.jsonl");
        std::fs::write(
            &internal_log,
            "{\"step_index\":0,\"source\":\"USER_EXPLICIT\",\"type\":\"USER_INPUT\",\"created_at\":\"2026-12-20T00:48:00Z\",\"content\":\"<USER_REQUEST>\\nBACKTRAIL-CALL\\nExtract claims\\n</USER_REQUEST>\"}\n",
        )
        .unwrap();
        assert!(
            parse(&internal_log).is_none(),
            "internal BACKTRAIL-CALL session should be skipped"
        );

        let _ = std::fs::remove_dir_all(&tmp);
    }
}
