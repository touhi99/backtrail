# Changelog

## Unreleased

- The Mac app is the only app. The web app is removed; its last version is on the `web` branch. `install.sh` no longer
  needs Node.js, and `BT_FRONTEND` is gone.
- Backtrail installs from a clone with `./install.sh`. The Homebrew formula, the prebuilt release archives and the GitHub
  Actions workflows are removed.
- The MCP tool `threads` understands `active`, which its own description suggested and which always answered "No threads
  found". For a state that does not exist it names the ones that do. Its first line names the
  projects active now, and the date of each project is its latest change.
- The apps have three places: Home, Read and Memory. Home shows what changed in each project, a 14-day strip of finished
  changes, what waits on the user and the next step they typed. Read lists the pages named in `config.json` under
  `reading`. Memory holds Search, Decisions over time, Day by day and Corrections.
- A project and its parts are one entry on Home. Each part keeps its own page.
- Project pages list every finished change back to the first commit, and each chapter shows the work merged in it. The
  list stopped at the newest 20 for a project with all its parts, so early chapters looked empty.
- `bt prove line` stores what a change means in one plain sentence, and `bt prove gate --pr N` asks for it.
- The project map and the Mentions tab and the Keep and Park rows on Home are removed, with `/api/keep`, `/api/focus`, `/api/kg`, `/api/kg/graph`, `/api/kg/claims` and
  `/api/kg/lineage`. `bt kg` keeps the same history questions.
- Git history is read back to 4000 commits per repository instead of 400. Database version 6 adds `change_lines`.
- `bt prove`: state what has to be true and the command that shows it. Backtrail runs the command and keeps the exit code,
  output, picture, time and commit. A step closes when all its checks pass and one ran on the live app, and opens again
  when a later run fails.
- `bt prove gate` exits 0 only when every check of a branch passed on the named commit, for a hook that guards merges.
- Steps show one label everywhere: Proven, You confirmed, Said done, Needs your eyes, In progress, To do or Suggested. A
  step that only an agent, a session or a commit reports finished is "Said done" and is counted apart.
- `bt done` closes a step only when it is proven or the user's own quoted words say so. `bt built` and the typed
  `--proof` are removed; `bt reopen` is new.
- Home asks for the checks only the user can see, with Works and Doesn't, instead of every step that looks done.
- The brief counts suggested steps as open. It left them out and could say "0 open".
- Notes about how something is now (`state` claims) are no longer collected. Database version 5 parks the unconfirmed
  ones, after a backup.
- A `state`, `rationale` or `relation` claim counts as said by the user only when the user said it. Assistant text pasted
  back into a turn counts as the assistant's, and text from a session summary or tool notice as `unknown`. `bt keep`
  corrects stored claims the same way; the ones kept automatically go back to `proposed`.
- `kg find`, `bt search`, the MCP tools and the recap packet label a proposed claim the user did not say as
  `not checked`, and list it after the user's own proposed claims.
- Extraction files the corrected fact when the assistant takes back an earlier statement in the same session.
- `bt retire` also takes `state` and `rationale` claims.
- A decision held because it may change an earlier one is judged by the reverse check, then settled. It used to wait for
  a manual accept while the earlier decision stayed in force.
- `bt search` and the MCP `search` and `recent` tools show the day each item was said, and a settled decision names a
  newer held one that may change it, a superseded one its replacement.
- `bt retire --by` marks the item `superseded` instead of `rejected`.
- A reversal whose second check fails is left for the next sweep, and a usage limit in a second check stops the sweep.
- A decision put back with `bt unresolve` is not replaced again by the same newer decision.
- `skill/resolve.sh --dry --reverses` changes nothing; it used to settle held decisions while listing them.
- A reversal without a reason is refused before the held decision is settled.
- `bt retire --by` works on parked items and corrects a wrong replacement.
- The brief tells agents to run `bt search` when asked what was decided or why, as well as before changing a decision.
- `bt recall` and `bt hooks install --recall` are removed: too few of the decisions shown on a prompt were relevant.
  `bt hooks install` and `bt hooks remove` delete a hook left by an older version, which does nothing until then.

## 0.3.1

- A search hit on a filed item opens it on the project page in the Mac app, including suggestions.
- A Claude usage-limit message is caught even when the CLI also writes warnings.

## 0.3.0

- Home is one card per project: its chapters, where it stands and the next step, with search and Jot above and a
  Needs you panel only when something waits.
- The project page drops the Rules view and the Coding agent shelf, and shows Suggestions only when a link leads there.
- Search falls back to any-word matching when no item holds every word, and reports why semantic search is off.
- Model scripts stop on a quota or usage limit and leave the sessions queued; the sweep checks for stale notes once
  a day.
- The default embedding server is any OpenAI-compatible one on `127.0.0.1:8010`; `install.sh` no longer pulls a
  model.
- Corrections is back in the web and Mac apps, with a daily rate against the usual range and flags on days the agent
  setup changed, each with the rate before and after.
- `install.sh` asks which frontend to build, web, mac or both (`BT_FRONTEND`). Node.js is needed only for web and
  Swift only for mac. `scripts/check` skips tsc and eslint when `app/node_modules` is missing.

## 0.2.0

- Install with Homebrew from this repository: `brew tap touhi99/backtrail https://github.com/touhi99/backtrail`, then
  `brew install touhi99/backtrail/backtrail`. Release archives hold the binary and `skill/` for macOS
  (Apple silicon and Intel) and Linux x86_64.
- `backtrail --version`.
- A fresh install files items from its first session read: each project thread gets an entity, and a project with a
  session in the last 14 days is in motion.
- Hooks point at Homebrew's `opt/` path, so they keep working after `brew upgrade`.
- Open steps get a "How to check" line after each session read.
- Claude Code plugin; the hooks can come from `/plugin install backtrail --marketplace touhi99/backtrail`.
- Corrections: owner pushback is tagged per turn, with a weekly rate and the messages filtered by kind, thread and week.
- Notes and artifacts are marked stale when a newer item on their thread outdates them.
- Per-prompt decisions are off by default; the agent runs `bt search` instead.
- A parent thread page rolls up its sub-threads, and each trail lane has its own row.
- Minimum Rust version is 1.89, as rusqlite 0.42 requires.

## 0.1.0

First release.
