use super::{Args, fail};
use crate::proof::{self, Kind, NewCheck, Verdict};
use rusqlite::Connection;

const USAGE: &str = "bt prove add --claim \"what has to be true\" --run \"command\" [--live] [--picture FILE] [--step ID] [--later]
bt prove add --claim \"...\" --eyes \"where to look and what a good result is\" [--step ID]
bt prove run [ID...]          run these checks, or every check of the current branch
bt prove list [--step ID]     claims with their proof, as a table
bt prove line --pr N|--commit SHA --text \"what is different now\"|--upkeep [--repo OWNER/NAME]
bt prove gate --repo OWNER/NAME --branch B --sha SHA [--pr N]
bt prove seen ID --source REF --quote \"the user's words\" [--broken]
bt prove ask ID --reason R     ask the user to look again after a fix
bt prove drop ID --reason R";

fn run(c: &Connection, ids: &[String]) -> bool {
    proof::run(c, ids).unwrap_or_else(|e| fail(&e))
}

pub(super) fn command(c: &Connection, a: &Args) {
    match a.0.get(1).map_or("", String::as_str) {
        "add" => {
            let kind = match (a.has("--eyes"), a.has("--live")) {
                (true, _) => Kind::Eyes,
                (_, true) => Kind::Live,
                _ => Kind::Merge,
            };
            let check = NewCheck {
                claim: a.text("--claim"),
                kind,
                command: a.text("--run"),
                picture: a.opt("--picture"),
                place: a.text("--eyes"),
                step: a.opt("--step"),
            };
            let id = proof::add(c, &check).unwrap_or_else(|e| fail(&e));
            println!("ok {id}");
            if kind != Kind::Eyes && !a.has("--later") {
                let now = if run(c, std::slice::from_ref(&id)) {
                    "passes already"
                } else {
                    "fails now, before the work"
                };
                println!("{now}");
            }
        }
        "run" => {
            let mut ids: Vec<String> = a.0.iter().skip(2).cloned().collect();
            if ids.is_empty() {
                ids = proof::of_branch(c).unwrap_or_else(|e| fail(&e));
            }
            let all = run(c, &ids);
            println!("{}", proof::table_of(c, &ids));
            if !all {
                std::process::exit(1);
            }
        }
        "list" => println!("{}", proof::table(c, a.opt("--step").as_deref())),
        "line" => {
            let repo = a
                .opt("--repo")
                .map_or_else(proof::Repo::folder, Ok)
                .unwrap_or_else(|e| fail(&e));
            let change = a.opt("--commit").unwrap_or_else(|| a.text("--pr"));
            let text = a.text("--text");
            let told = if a.has("--upkeep") {
                crate::changes::Told::Upkeep
            } else {
                crate::changes::Told::Line(&text)
            };
            match crate::changes::tell(c, &repo, &change, &told) {
                Ok(()) => println!("ok"),
                Err(e) => fail(&e),
            }
        }
        "gate" => match proof::gate(
            c,
            &a.text("--repo"),
            &a.text("--branch"),
            &a.text("--sha"),
            a.num("--pr", 0),
        ) {
            Ok(n) => println!("{n} checks prove this commit"),
            Err(why) => fail(why),
        },
        "seen" => {
            let verdict = if a.has("--broken") {
                Verdict::Broken
            } else {
                Verdict::Works
            };
            match proof::seen(
                c,
                &a.at(2, "check id"),
                &a.text("--source"),
                &a.text("--quote"),
                verdict,
            ) {
                Ok(()) => println!("ok"),
                Err(e) => fail(&e),
            }
        }
        "ask" => super::dispatch::report_or_fail(
            proof::ask_again(c, &a.at(2, "check id"), &a.text("--reason")),
            "the user has not said that this check does not work",
        ),
        "drop" => super::dispatch::report_or_fail(
            proof::drop_check(c, &a.at(2, "check id"), &a.text("--reason")),
            "no such check",
        ),
        "report" => {
            let changed: Vec<String> =
                a.0.windows(2)
                    .filter(|w| w[0] == "--changed")
                    .filter_map(|w| proof::Repo::at(&w[1]))
                    .collect();
            if let Some(text) = proof::report(c, &a.text("--session"), &changed) {
                println!("{text}");
            }
        }
        _ => println!("{USAGE}"),
    }
}
