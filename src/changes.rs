use crate::clock::now;
use crate::db::{logw, rows, s};
use rusqlite::{Connection, params};
use serde_json::{Value, json};
use std::collections::{BTreeMap, HashMap, HashSet};

const MAX_LINE: usize = 90;
const SHORT_SHA: usize = 7;

pub struct Change {
    pub at: String,
    pub day: String,
    pub line: String,
    title: String,
    repo: String,
    reference: String,
    pub number: i64,
    pub url: String,
    pub upkeep: bool,
}

impl Change {
    pub fn row(&self) -> Value {
        json!({"id": format!("{} {}", self.repo, self.reference), "day": self.day, "line": self.line, "url": self.url})
    }

    pub fn merged(&self) -> Value {
        json!({"repo": self.repo, "number": self.number, "url": self.url, "ts": self.at, "source": "", "state": "MERGED",
               "merged_on": self.day, "title": self.line, "raw": self.title, "opened_here": 0})
    }
}

pub fn is_upkeep(title: &str) -> bool {
    let t = title.trim().to_lowercase();
    let starts = |marks: &[&str]| marks.iter().any(|m| t.starts_with(m));
    (starts(&["bump ", "update "]) && t.contains(" from ") && t.contains(" to "))
        || starts(&[
            "chore(deps",
            "build(deps",
            "refresh uv.lock",
            "merge branch",
            "merge pull request",
            "merge remote-tracking",
        ])
        || t.contains("refresh stats")
}

fn number_of(title: &str) -> Option<(&str, i64)> {
    let (text, rest) = title.trim_end().rsplit_once(" (#")?;
    Some((text, rest.strip_suffix(')')?.parse().ok()?))
}

fn plain(title: &str) -> String {
    let text = number_of(title).map_or(title, |x| x.0).trim();
    let text = match text.split_once(": ") {
        Some((kind, rest))
            if kind.len() < 24
                && [
                    "feat", "fix", "chore", "docs", "refactor", "perf", "test", "style", "ci",
                    "build",
                ]
                .iter()
                .any(|k| {
                    kind.strip_prefix(k)
                        .is_some_and(|x| x.is_empty() || x.starts_with(['(', '!']))
                }) =>
        {
            rest
        }
        _ => text,
    };
    let mut chars = text.chars();
    chars
        .next()
        .map(|first| first.to_uppercase().chain(chars).collect())
        .unwrap_or_default()
}

fn told(c: &Connection) -> HashMap<(String, String), String> {
    rows(c, "SELECT repo, ref, line FROM change_lines", &[])
        .iter()
        .map(|r| {
            (
                (s(r, "repo").to_string(), s(r, "ref").to_string()),
                s(r, "line").to_string(),
            )
        })
        .collect()
}

pub fn of(c: &Connection, family: &[String]) -> Vec<Change> {
    let homes: HashMap<String, String> = crate::prs::homes(c)
        .into_iter()
        .map(|h| (h.folder, h.repo))
        .collect();
    let told = told(c);
    let mut seen = HashSet::new();
    rows(
        c,
        &format!(
            "SELECT s.ref AS ref, k.text AS text, strftime('%Y-%m-%dT%H:%M:%SZ', k.ts) AS at
             FROM chunks k JOIN sources s ON s.id=k.source_id
             WHERE s.kind='commit' AND k.seq>0 AND s.thread IN ({})
             ORDER BY julianday(k.ts) DESC, k.source_id, k.seq",
            crate::recap::in_family(family)
        ),
        &[],
    )
    .iter()
    .filter_map(|r| {
        let mut words = s(r, "text").splitn(3, ' ');
        let (sha, day, title) = (words.next()?, words.next()?, words.next()?);
        let folder = s(r, "ref").rsplit([':', '/']).next()?;
        let repo = homes.get(folder);
        let number = number_of(title).map_or(0, |x| x.1);
        let sha = sha.get(..SHORT_SHA).unwrap_or(sha);
        let reference = if number > 0 {
            format!("#{number}")
        } else {
            sha.to_string()
        };
        let key = (
            repo.map_or(folder, String::as_str).to_lowercase(),
            reference,
        );
        let line = told.get(&key);
        if (line.is_none() && is_upkeep(title))
            || !seen.insert((s(r, "at").to_string(), title.to_string()))
        {
            return None;
        }
        Some(Change {
            at: s(r, "at").to_string(),
            day: day.to_string(),
            upkeep: line.is_some_and(String::is_empty),
            line: line
                .filter(|x| !x.is_empty())
                .cloned()
                .unwrap_or_else(|| plain(title)),
            title: number_of(title).map_or(title, |x| x.0).to_string(),
            url: repo.map_or_else(String::new, |name| match number {
                0 => format!("https://github.com/{name}/commit/{sha}"),
                n => format!("https://github.com/{name}/pull/{n}"),
            }),
            repo: key.0,
            reference: key.1,
            number,
        })
    })
    .collect()
}

pub fn per_day(changes: &[Change]) -> BTreeMap<&str, usize> {
    let mut days = BTreeMap::new();
    for change in changes {
        *days.entry(change.day.as_str()).or_default() += 1;
    }
    days
}

pub enum Told<'a> {
    Line(&'a str),
    Upkeep,
}

pub fn tell(c: &Connection, repo: &str, reference: &str, told: &Told<'_>) -> anyhow::Result<()> {
    let line = match told {
        Told::Line(text) => text.trim(),
        Told::Upkeep => "",
    };
    if matches!(told, Told::Line(_)) && (line.is_empty() || line.chars().count() > MAX_LINE) {
        anyhow::bail!("the line must be 1..{MAX_LINE} characters");
    }
    if line.contains('`') || line.contains("(#") || plain(line) != line {
        anyhow::bail!(
            "write what is different for the person who uses it, as a plain sentence: a capital first, no `feat:`, no code, no number"
        );
    }
    let reference = match reference.trim().trim_start_matches('#') {
        n if !n.is_empty() && n.len() < SHORT_SHA && n.bytes().all(|b| b.is_ascii_digit()) => {
            format!("#{n}")
        }
        sha if sha.len() >= SHORT_SHA && sha.bytes().all(|b| b.is_ascii_hexdigit()) => {
            sha[..SHORT_SHA].to_string()
        }
        _ => anyhow::bail!("name the change with --pr NUMBER or --commit SHA"),
    };
    let repo = repo.to_lowercase();
    c.execute(
        "INSERT INTO change_lines(repo, ref, line, created) VALUES(?1,?2,?3,?4)
         ON CONFLICT(repo, ref) DO UPDATE SET line=?3, created=?4",
        params![repo, reference, line, now()],
    )?;
    logw(
        c,
        "agent",
        "change-line",
        &format!("{repo} {reference}"),
        line,
    );
    Ok(())
}

pub fn is_told(c: &Connection, repo: &str, number: i64) -> bool {
    crate::db::count(
        c,
        "SELECT COUNT(*) FROM change_lines WHERE repo=?1 AND ref=?2",
        &[&repo.to_lowercase(), &format!("#{number}")],
    ) > 0
}
