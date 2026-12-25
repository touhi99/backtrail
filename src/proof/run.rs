use super::{session, settle, step_of};
use crate::clock::now;
use crate::db::{rows, s};
use anyhow::Context;
use rusqlite::{Connection, params};
use serde_json::Value;
use std::fs::File;
use std::os::unix::process::CommandExt;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::time::{Duration, Instant, SystemTime};

const LIMIT: Duration = Duration::from_secs(900);
const POLL: Duration = Duration::from_millis(50);
const KEPT_OUTPUT: usize = 1500;
const STOPPED: i32 = 124;

fn git(args: &[&str]) -> anyhow::Result<String> {
    let done = Command::new("git").args(args).output().context("git")?;
    if !done.status.success() {
        anyhow::bail!("git {}: not a repository with this", args.join(" "));
    }
    Ok(String::from_utf8_lossy(&done.stdout).trim().to_string())
}

pub struct Repo {
    pub name: String,
    pub branch: String,
}

impl Repo {
    pub fn at(folder: &str) -> Option<String> {
        git(&["-C", folder, "config", "remote.origin.url"])
            .ok()
            .map(|url| name_of(&url))
    }

    pub fn folder() -> anyhow::Result<String> {
        let at = root().context("not inside a repository")?;
        Repo::at(&at.to_string_lossy())
            .or_else(|| Some(at.file_name()?.to_string_lossy().to_lowercase()))
            .context("the repository has no name")
    }

    pub fn here() -> anyhow::Result<Self> {
        let branch = git(&["rev-parse", "--abbrev-ref", "HEAD"])?;
        if branch == "HEAD" {
            anyhow::bail!("check out a branch first");
        }
        Ok(Repo {
            name: name_of(&git(&["config", "remote.origin.url"])?),
            branch,
        })
    }
}

fn name_of(url: &str) -> String {
    let path = url.trim_end_matches('/').trim_end_matches(".git");
    let mut parts = path.rsplit(['/', ':']);
    let repo = parts.next().unwrap_or("");
    let owner = parts.next().unwrap_or("");
    format!("{owner}/{repo}").to_lowercase()
}

#[derive(PartialEq, Eq)]
struct Tree {
    sha: String,
    clean: bool,
}

pub fn root() -> Option<PathBuf> {
    git(&["rev-parse", "--show-toplevel"])
        .ok()
        .map(PathBuf::from)
}

fn tree() -> Option<Tree> {
    Some(Tree {
        sha: git(&["rev-parse", "HEAD"]).ok()?,
        clean: git(&["status", "--porcelain"]).ok()?.is_empty(),
    })
}

struct Ran {
    exit: i32,
    seconds: f64,
    output: String,
    picture: Option<PathBuf>,
}

fn tail(text: &str) -> String {
    let text = crate::ingest::redact(text.trim());
    let skip = text.chars().count().saturating_sub(KEPT_OUTPUT);
    let kept: String = text.chars().skip(skip).collect();
    match std::env::var("HOME") {
        Ok(home) if !home.is_empty() => kept.replace(&home, "~"),
        _ => kept,
    }
}

fn execute(check: &Value, root: Option<&Path>, logs: &Path) -> anyhow::Result<Ran> {
    let command = s(check, "command");
    let log = logs.join(format!("{}-{}.log", s(check, "id"), std::process::id()));
    let place = match root {
        Some(root) => root.to_path_buf(),
        None => PathBuf::from(s(check, "folder")),
    };
    if !place.is_dir() {
        anyhow::bail!(
            "the folder {} of {} is gone",
            place.display(),
            s(check, "id")
        );
    }
    let out = File::create(&log)?;
    crate::db::private(&log, 0o600);
    let (began, clock) = (SystemTime::now(), Instant::now());
    let mut child = Command::new("/bin/sh")
        .args(["-c", command])
        .current_dir(&place)
        .process_group(0)
        .stdin(Stdio::null())
        .stdout(out.try_clone()?)
        .stderr(out)
        .spawn()?;
    let exit = loop {
        if let Some(status) = child.try_wait()? {
            break status.code().unwrap_or(STOPPED);
        }
        if clock.elapsed() > LIMIT {
            Command::new("/bin/kill")
                .args(["-KILL", "--", &format!("-{}", child.id())])
                .status()
                .ok();
            child.wait().ok();
            break STOPPED;
        }
        std::thread::sleep(POLL);
    };
    let output = String::from_utf8_lossy(&std::fs::read(&log)?).into_owned();
    std::fs::remove_file(&log).ok();
    let fresh = |p: &PathBuf| {
        std::fs::metadata(p)
            .and_then(|m| m.modified())
            .is_ok_and(|at| at >= began)
    };
    let picture = check["picture"].as_str().map(|p| place.join(p));
    let missing = picture.as_ref().filter(|p| !fresh(p));
    let (exit, output) = match missing {
        Some(p) if exit == 0 => (
            1,
            format!("{output}\nthe command made no picture at {}", p.display()),
        ),
        _ => (exit, output),
    };
    Ok(Ran {
        exit,
        seconds: clock.elapsed().as_secs_f64(),
        output: tail(&output),
        picture: picture.filter(fresh),
    })
}

fn folder() -> anyhow::Result<PathBuf> {
    let dir = crate::db::home().join("proofs");
    std::fs::create_dir_all(&dir)?;
    crate::db::private(&dir, 0o700);
    Ok(dir)
}

fn keep(c: &Connection, check: &Value, tree: Option<&Tree>, ran: &Ran) -> anyhow::Result<()> {
    c.execute(
        "INSERT INTO proofs(check_id,sha,clean,exit,seconds,output,session,ts) VALUES(?1,?2,?3,?4,?5,?6,?7,?8)",
        params![
            s(check, "id"),
            tree.map(|t| t.sha.clone()),
            tree.is_some_and(|t| t.clean),
            ran.exit,
            ran.seconds,
            ran.output,
            session(),
            now()
        ],
    )?;
    let id = c.last_insert_rowid();
    if let Some(from) = &ran.picture {
        let to = folder()?.join(format!("{id}.png"));
        std::fs::copy(from, &to)?;
        crate::db::private(&to, 0o600);
        c.execute(
            "UPDATE proofs SET picture=?2 WHERE id=?1",
            params![id, to.to_string_lossy()],
        )?;
    }
    Ok(())
}

pub fn of_branch(c: &Connection) -> anyhow::Result<Vec<String>> {
    let here = Repo::here()?;
    let ids = crate::db::strings(
        c,
        "SELECT id FROM checks WHERE kind='merge' AND repo=?1 AND branch=?2 AND dropped IS NULL",
        &[&here.name, &here.branch],
    );
    if ids.is_empty() {
        anyhow::bail!("no checks for {} on {}", here.name, here.branch);
    }
    Ok(ids)
}

pub fn run(c: &Connection, ids: &[String]) -> anyhow::Result<bool> {
    let mut checks = vec![];
    for id in ids {
        let found = rows(
            c,
            "SELECT id, kind, command, picture, folder, repo, claim FROM checks WHERE id=?1 AND dropped IS NULL",
            &[id],
        );
        let check = found
            .into_iter()
            .next()
            .with_context(|| format!("no such check: {id}"))?;
        if s(&check, "kind") == "eyes" {
            anyhow::bail!("{id} waits for the user; record their words with `bt prove seen`");
        }
        if s(&check, "kind") == "merge" && Repo::here()?.name != s(&check, "repo") {
            anyhow::bail!("{id} belongs to {}; run it there", s(&check, "repo"));
        }
        checks.push(check);
    }
    checks.sort_by_key(|k| s(k, "kind") != "merge");
    let root = root();
    let folder = folder()?;
    let before = tree();
    let ran: Vec<anyhow::Result<Ran>> = std::thread::scope(|scope| {
        let started: Vec<_> = checks
            .iter()
            .map(|k| {
                let root = root.as_deref().filter(|_| s(k, "kind") == "merge");
                let folder = &folder;
                scope.spawn(move || execute(k, root, folder))
            })
            .collect();
        started
            .into_iter()
            .map(|t| {
                t.join()
                    .unwrap_or_else(|_| anyhow::bail!("the run crashed"))
            })
            .collect()
    });
    let after = tree();
    if before != after {
        anyhow::bail!("the repository changed while the checks ran; nothing was recorded");
    }
    let mut all = true;
    let mut broke = None;
    for (check, ran) in checks.iter().zip(ran) {
        let ran = match ran {
            Ok(ran) => ran,
            Err(e) => {
                broke = Some(e);
                continue;
            }
        };
        all &= ran.exit == 0;
        keep(c, check, after.as_ref(), &ran)?;
        if let Some(step) = step_of(c, s(check, "id")) {
            settle(c, &step);
        }
    }
    broke.map_or(Ok(all), Err)
}
