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

fn told(c: &Connection) -> Lines {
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

type Lines = HashMap<(String, String), String>;

struct Found<'a> {
    at: &'a str,
    day: &'a str,
    title: &'a str,
    repo: String,
    sha: &'a str,
    number: i64,
    hosted: bool,
    own_number: bool,
}

impl Found<'_> {
    fn change(self, told: &Lines) -> Option<Change> {
        let request = self.number > 0 && self.own_number;
        let reference = if request {
            format!("#{}", self.number)
        } else {
            self.sha.to_string()
        };
        let key = (self.repo.to_lowercase(), reference);
        let line = told.get(&key);
        if line.is_none() && is_upkeep(self.title) {
            return None;
        }
        let url = match (self.hosted, request) {
            (false, _) => String::new(),
            (true, false) => format!("https://github.com/{}/commit/{}", self.repo, self.sha),
            (true, true) => format!("https://github.com/{}/pull/{}", self.repo, self.number),
        };
        Some(Change {
            at: self.at.to_string(),
            day: self.day.to_string(),
            upkeep: line.is_some_and(String::is_empty),
            line: line
                .filter(|x| !x.is_empty())
                .cloned()
                .unwrap_or_else(|| plain(self.title)),
            title: number_of(self.title)
                .map_or(self.title, |x| x.0)
                .to_string(),
            url,
            repo: key.0,
            reference: key.1,
            number: self.number,
        })
    }
}

pub fn of(c: &Connection, family: &[String]) -> Vec<Change> {
    let homes: Vec<crate::prs::Home> = crate::prs::homes(c)
        .into_iter()
        .filter(|h| family.contains(&h.thread))
        .collect();
    let told = told(c);
    let requests = rows(
        c,
        "SELECT repo, number, IFNULL(title,'') AS title, merged_at AS at FROM pr_state
         WHERE state='MERGED' AND merged_at IS NOT NULL ORDER BY merged_at DESC",
        &[],
    );
    let mut origins: HashMap<(i64, String), Vec<&str>> = HashMap::new();
    for r in requests
        .iter()
        .filter(|r| homes.iter().any(|h| h.repo == s(r, "repo")))
    {
        let key = (r["number"].as_i64().unwrap_or(0), plain(s(r, "title")));
        origins.entry(key).or_default().push(s(r, "repo"));
    }
    let mut same = HashSet::new();
    let mut titles: HashMap<String, Option<usize>> = HashMap::new();
    let mut numbers = HashSet::new();
    let mut all: Vec<Change> = Vec::new();
    for r in &rows(
        c,
        &format!(
            "SELECT s.ref AS ref, k.text AS text, strftime('%Y-%m-%dT%H:%M:%SZ', k.ts) AS at
             FROM chunks k JOIN sources s ON s.id=k.source_id
             WHERE s.kind='commit' AND k.seq>0 AND s.thread IN ({})
             ORDER BY julianday(k.ts) DESC, k.source_id, k.seq",
            crate::recap::in_family(family)
        ),
        &[],
    ) {
        let mut words = s(r, "text").splitn(3, ' ');
        let (Some(sha), Some(day), Some(title)) = (words.next(), words.next(), words.next()) else {
            continue;
        };
        let folder = s(r, "ref").rsplit([':', '/']).next().unwrap_or("");
        if !same.insert((s(r, "at").to_string(), title.to_string())) {
            continue;
        }
        let number = number_of(title).map_or(0, |x| x.1);
        let here = homes
            .iter()
            .find(|h| h.folder == folder)
            .map(|h| h.repo.as_str());
        let repo = here.map(|repo| match origins.get(&(number, plain(title))) {
            Some(from) if !from.contains(&repo) => from[0],
            _ => repo,
        });
        let own_number = repo.is_none_or(|repo| numbers.insert((repo.to_string(), number)));
        let repo = if own_number { repo } else { here };
        let found = Found {
            at: s(r, "at"),
            day,
            title,
            repo: repo.unwrap_or(folder).to_string(),
            sha: sha.get(..SHORT_SHA).unwrap_or(sha),
            number,
            hosted: repo.is_some(),
            own_number,
        }
        .change(&told);
        titles.insert(plain(title), found.as_ref().map(|_| all.len()));
        all.extend(found);
    }
    for r in &requests {
        let (repo, number, title) = (
            s(r, "repo"),
            r["number"].as_i64().unwrap_or(0),
            s(r, "title"),
        );
        if !homes.iter().any(|h| h.repo == repo) || numbers.contains(&(repo.to_string(), number)) {
            continue;
        }
        if let Some(at) = titles.get(&plain(title)) {
            if let Some(change) = at.and_then(|i| all.get_mut(i)).filter(|x| x.number == 0) {
                change.number = number;
                change.url = format!("https://github.com/{repo}/pull/{number}");
            }
            continue;
        }
        titles.insert(plain(title), None);
        all.extend(
            Found {
                at: s(r, "at"),
                day: s(r, "at").get(..10).unwrap_or(""),
                title,
                repo: repo.to_string(),
                sha: "",
                number,
                hosted: true,
                own_number: true,
            }
            .change(&told),
        );
    }
    all.sort_by(|a, b| (&b.day, &b.at).cmp(&(&a.day, &a.at)));
    all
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
