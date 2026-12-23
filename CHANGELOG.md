# Changelog

## Unreleased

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
