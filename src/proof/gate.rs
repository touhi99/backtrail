use crate::db::{rows, s};
use rusqlite::Connection;

pub fn gate(
    c: &Connection,
    repo: &str,
    branch: &str,
    sha: &str,
    number: i64,
) -> Result<usize, String> {
    let checks = rows(
        c,
        "SELECT claim, state, ifnull(sha,'') AS sha FROM check_stat WHERE kind='merge' AND repo=?1 AND branch=?2",
        &[&repo.to_lowercase(), &branch],
    );
    if checks.is_empty() {
        return Err(format!(
            "no check was stated for {repo} on {branch}. State what has to be true with `bt prove add --claim \"...\" --run \"...\"`, then `bt prove run`."
        ));
    }
    let open: Vec<String> = checks
        .iter()
        .filter_map(|k| {
            let why = match (s(k, "state"), s(k, "sha") == sha) {
                ("passed", true) => return None,
                ("passed", false) => "passed on another commit",
                ("unsaved", _) => "ran with unsaved changes",
                ("failed", _) => "failed",
                _ => "was not run",
            };
            Some(format!("  - {}: {why}", s(k, "claim")))
        })
        .collect();
    if open.is_empty() && number > 0 && !crate::changes::is_told(c, repo, number) {
        return Err(format!(
            "the checks pass, but nothing says what #{number} changes for the person who uses it. Write one plain sentence for Home: `bt prove line --pr {number} --text \"...\"`, or `--upkeep` when nothing they see changes."
        ));
    }
    if open.is_empty() {
        return Ok(checks.len());
    }
    Err(format!(
        "{} of {} checks do not prove commit {}:\n{}\nRun `bt prove run` on that commit.",
        open.len(),
        checks.len(),
        sha.get(..7).unwrap_or(sha),
        open.join("\n")
    ))
}
