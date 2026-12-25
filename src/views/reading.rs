use crate::config::cfg;
use crate::db::home;
use serde_json::{Value, json};
use std::path::PathBuf;

const PICTURE_LIMIT: u64 = 4 * 1024 * 1024;

fn in_home(path: &str) -> PathBuf {
    match (path.strip_prefix("~/"), std::env::var_os("HOME")) {
        (Some(rest), Some(user)) => PathBuf::from(user).join(rest),
        _ => home().join(path),
    }
}

fn pages() -> Vec<Value> {
    if cfg().reading.is_empty() {
        return Vec::new();
    }
    std::fs::read_to_string(in_home(&cfg().reading))
        .ok()
        .and_then(|text| serde_json::from_str::<Vec<Value>>(&text).ok())
        .unwrap_or_default()
        .into_iter()
        .filter(|p| p["url"].as_str().is_some_and(|u| u.starts_with("https://")))
        .collect()
}

pub fn reading() -> Value {
    json!(
        pages()
            .iter()
            .enumerate()
            .map(|(id, p)| json!({
                "id": id, "title": p["title"], "about": p["about"], "project": p["project"], "url": p["url"],
                "picture": p["cover"].as_str().is_some_and(|x| !x.is_empty()),
            }))
            .collect::<Vec<_>>()
    )
}

pub fn cover(id: i64) -> Option<Vec<u8>> {
    let pages = pages();
    let file = in_home(pages.get(usize::try_from(id).ok()?)?["cover"].as_str()?);
    let known = file.extension().is_some_and(|x| x == "png");
    (known && file.metadata().ok()?.len() <= PICTURE_LIMIT)
        .then(|| std::fs::read(file).ok())
        .flatten()
}
