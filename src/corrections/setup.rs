use crate::db::{rows, s};
use rusqlite::{Connection, params};
use serde_json::{Value, json};
use std::io::{BufRead, BufReader};
use std::time::UNIX_EPOCH;

const WINDOW_DAYS: i64 = 7;
const MIN_TURNS: i64 = 20;
const MERGE_DAYS: i64 = 3;
const MIN_AFTER_DAYS: i32 = 3;

fn day_number(day: &str) -> i64 {
    let mut it = day.splitn(3, '-').map(|p| p.parse::<i64>().unwrap_or(0));
    let (y, m, d) = (
        it.next().unwrap_or(0),
        it.next().unwrap_or(1),
        it.next().unwrap_or(1),
    );
    let (y, m) = if m <= 2 { (y - 1, m + 12) } else { (y, m) };
    365 * y + y / 4 - y / 100 + y / 400 + (153 * (m - 3) + 2) / 5 + d
}

fn is_setup_file(path: &str) -> bool {
    let name = path.rsplit('/').next().unwrap_or("");
    matches!(name, "CLAUDE.md" | "AGENTS.md" | "SKILL.md")
        || (path.contains("/.claude/settings")
            && std::path::Path::new(name)
                .extension()
                .is_some_and(|ext| ext.eq_ignore_ascii_case("json")))
        || path.contains("/.claude/hooks/")
}

fn label(path: &str) -> String {
    let home = std::env::var("HOME").unwrap_or_default();
    let short = path
        .strip_prefix(&home)
        .map_or(path.to_string(), |p| format!("~{p}"));
    let parts: Vec<&str> = short.split('/').collect();
    if short.ends_with("/SKILL.md") && parts.len() >= 2 {
        let dir = parts[parts.len() - 2];
        let name = if dir == "skill" && parts.len() >= 3 {
            parts[parts.len() - 3]
        } else {
            dir
        };
        return format!("{name} skill");
    }
    if let Some(rest) = short.strip_prefix("~/.claude/") {
        return rest.strip_prefix("hooks/").unwrap_or(rest).to_string();
    }
    parts[parts.len().saturating_sub(2)..].join("/")
}

struct Scan {
    model: Option<String>,
    first_ts: Option<String>,
    edits: Vec<(String, String)>,
}

fn scan_file(path: &str) -> Option<Scan> {
    let file = std::fs::File::open(path).ok()?;
    let mut out = Scan {
        model: None,
        first_ts: None,
        edits: Vec::new(),
    };
    for line in BufReader::new(file).lines().map_while(Result::ok) {
        if !line.contains("\"type\":\"assistant\"") {
            continue;
        }
        let wants_model = out.model.is_none();
        let wants_edit = line.contains("\"tool_use\"")
            && [
                "CLAUDE.md",
                "AGENTS.md",
                "SKILL.md",
                "/.claude/settings",
                "/.claude/hooks/",
            ]
            .iter()
            .any(|t| line.contains(t));
        if !wants_model && !wants_edit {
            continue;
        }
        let Ok(rec) = serde_json::from_str::<Value>(&line) else {
            continue;
        };
        let ts = s(&rec, "timestamp").to_string();
        if wants_model {
            let model = s(&rec["message"], "model");
            if !model.is_empty() && model != "<synthetic>" {
                out.model = Some(model.to_string());
                out.first_ts = Some(ts.clone());
            }
        }
        if wants_edit {
            for block in rec["message"]["content"].as_array().into_iter().flatten() {
                let tool = s(block, "name");
                let file = s(&block["input"], "file_path");
                if s(block, "type") == "tool_use"
                    && matches!(tool, "Edit" | "Write" | "MultiEdit")
                    && is_setup_file(file)
                {
                    out.edits.push((ts.clone(), file.to_string()));
                }
            }
        }
    }
    Some(out)
}

pub fn refresh(c: &Connection) {
    let paths: Vec<String> = rows(
        c,
        "SELECT path FROM sources WHERE kind='session' AND path LIKE '%/.claude/projects/%'
           AND last_ts >= strftime('%Y-%m-%dT%H:%M:%fZ','now','-60 days')",
        &[],
    )
    .iter()
    .map(|r| s(r, "path").to_string())
    .collect();
    for path in paths {
        let Ok(meta) = std::fs::metadata(&path) else {
            continue;
        };
        let mtime = meta
            .modified()
            .ok()
            .and_then(|t| t.duration_since(UNIX_EPOCH).ok())
            .map_or(0, |d| i64::try_from(d.as_secs()).unwrap_or(0));
        let size = i64::try_from(meta.len()).unwrap_or(0);
        let seen: Option<(i64, i64)> = c
            .query_row(
                "SELECT mtime, size FROM setup_scan WHERE path=?1",
                params![path],
                |r| Ok((r.get(0)?, r.get(1)?)),
            )
            .ok();
        if seen == Some((mtime, size)) {
            continue;
        }
        let Some(found) = scan_file(&path) else {
            continue;
        };
        c.execute("DELETE FROM setup_edits WHERE path=?1", params![path])
            .ok();
        for (ts, file) in &found.edits {
            c.execute(
                "INSERT OR IGNORE INTO setup_edits(path, ts, file) VALUES(?1,?2,?3)",
                params![path, ts, file],
            )
            .ok();
        }
        c.execute(
            "INSERT OR REPLACE INTO setup_scan(path, mtime, size, model, first_ts) VALUES(?1,?2,?3,?4,?5)",
            params![path, mtime, size, found.model, found.first_ts],
        )
        .ok();
    }
}

fn window(c: &Connection, from: &str, to: &str) -> (i64, i64) {
    c.query_row(
        "SELECT COUNT(*), ifnull(SUM(t.correction),0) FROM turn_tags t JOIN chunks u ON u.id=t.chunk_id
         WHERE u.ts >= ?1 AND u.ts < ?2",
        params![from, to],
        |r| Ok((r.get(0)?, r.get(1)?)),
    )
    .unwrap_or((0, 0))
}

fn verdict(before: (i64, i64), after: (i64, i64)) -> &'static str {
    if before.0 < MIN_TURNS {
        return "no_baseline";
    }
    if after.0 < MIN_TURNS {
        return "too_early";
    }
    let (n1, c1, n2, c2) = (
        i128::from(before.0),
        i128::from(before.1),
        i128::from(after.0),
        i128::from(after.1),
    );
    let (n, hits) = (n1 + n2, c1 + c2);
    let gap = c2 * n1 - c1 * n2;
    if gap * gap * n < 4 * hits * (n - hits) * n1 * n2 {
        "no_change"
    } else if gap < 0 {
        "fewer"
    } else {
        "more"
    }
}

fn shift(c: &Connection, ts: &str, days: i64) -> String {
    c.query_row(
        "SELECT strftime('%Y-%m-%dT%H:%M:%fZ', ?1, ?2 || ' days')",
        params![ts, days],
        |r| r.get(0),
    )
    .unwrap_or_default()
}

fn model_name(m: &str) -> String {
    m.trim_start_matches("claude-").to_string()
}

pub fn changes(c: &Connection, since_day: &str) -> Vec<Value> {
    let mut groups: Vec<(String, String, Vec<String>)> = Vec::new();
    for r in rows(
        c,
        "SELECT date(ts,'localtime') AS day, MIN(ts) AS ts, group_concat(DISTINCT file) AS files
         FROM setup_edits WHERE date(ts,'localtime') >= ?1 GROUP BY day ORDER BY day",
        &[&since_day],
    ) {
        let mut labels: Vec<String> = s(&r, "files").split(',').map(label).collect();
        labels.sort();
        labels.dedup();
        groups.push((s(&r, "day").to_string(), s(&r, "ts").to_string(), labels));
    }
    let mut prev: Option<String> = None;
    let mut last_day = String::new();
    for r in rows(
        c,
        "SELECT date(x.first_ts,'localtime') AS day, x.model, SUM(src.nturns) AS n, MIN(x.first_ts) AS ts
         FROM setup_scan x JOIN sources src ON src.path = x.path
         WHERE x.model IS NOT NULL AND x.first_ts IS NOT NULL AND src.nturns >= 3
         GROUP BY day, x.model ORDER BY day, n DESC",
        &[],
    ) {
        let day = s(&r, "day").to_string();
        if day == last_day {
            continue;
        }
        last_day.clone_from(&day);
        let model = s(&r, "model").to_string();
        if let Some(p) = &prev
            && *p != model
            && day.as_str() >= since_day
        {
            let text = format!("model {} → {}", model_name(p), model_name(&model));
            match groups.iter_mut().find(|g| g.0 == day) {
                Some(g) => g.2.push(text),
                None => groups.push((day.clone(), s(&r, "ts").to_string(), vec![text])),
            }
        }
        prev = Some(model);
    }
    groups.sort_by(|a, b| a.0.cmp(&b.0));
    let mut merged: Vec<(String, String, Vec<String>)> = Vec::new();
    for g in groups {
        match merged.last_mut() {
            Some(m) if day_number(&g.0) - day_number(&m.0) < MERGE_DAYS => {
                m.2.extend(g.2);
                m.2.sort();
                m.2.dedup();
            }
            _ => merged.push(g),
        }
    }
    let groups = merged;
    let now: String = c
        .query_row("SELECT strftime('%Y-%m-%dT%H:%M:%fZ','now')", [], |r| {
            r.get(0)
        })
        .unwrap_or_default();
    let starts: Vec<String> = groups.iter().map(|g| g.1.clone()).collect();
    groups
        .into_iter()
        .enumerate()
        .map(|(i, (day, ts, files))| {
            let before = window(c, &shift(c, &ts, -WINDOW_DAYS), &ts);
            let mut end = shift(c, &ts, WINDOW_DAYS);
            if let Some(next) = starts.get(i + 1) {
                end = end.min(next.clone());
            }
            end = end.min(now.clone());
            let after = window(c, &ts, &end);
            let span: f64 = c
                .query_row(
                    "SELECT julianday(?2) - julianday(?1)",
                    params![ts, end],
                    |r| r.get(0),
                )
                .unwrap_or(0.0);
            let verdict = if span < f64::from(MIN_AFTER_DAYS) {
                "too_early"
            } else {
                verdict(before, after)
            };
            json!({
                "day": day, "ts": ts, "end": end, "files": files,
                "before": {"turns": before.0, "corrections": before.1},
                "after": {"turns": after.0, "corrections": after.1},
                "verdict": verdict,
            })
        })
        .collect()
}
