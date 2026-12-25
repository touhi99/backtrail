---
name: backtrail
description: File decisions, steps and questions into the Backtrail store from real sessions and notes, as suggestions the user accepts or rejects. Use when asked to update Backtrail, read recent sessions, or review what a thread is waiting on.
---

# Backtrail thinking job

Backtrail indexes coding-agent sessions (Claude Code, Antigravity, Codex CLI, and any tool with a converter), notes
and artifact snapshots. Claims are filed against threads and must
cite an indexed source with a verbatim quote. The store is read through the `backtrail` binary (also `bt`) on the
PATH. Never write status into notes.

## Cheap path (default)

Extraction is one single-shot call per session, so a small model is enough. `skill/extract.sh <session ref>...` (or `--session ID`,
`--limit N`, `--entity NAME`) runs one single-shot call per session on a small model through `skill/ask.py`, which uses the agent CLI set with
`bt agent` (`claude` by default, with `BACKTRAIL_COMPILE_MODEL`, default `haiku`), with no tools and no saved session. It pipes `backtrail extract-input <ref>` in and
`backtrail import -` out, then records the cost with `extract-log`. One call returns decisions, steps, questions,
rationale claims and relations, so a session is read once. `skill/session-end.sh` is the SessionEnd hook
body: it runs `ingest`, marks the session ended and starts `skill/sweep.sh` in the background unless
`BACKTRAIL_COMPILE_ON_END=0`. The sweep reads every queued session (`bt status` lists them) and checks every proposed item.
While `BACKTRAIL_COMPILE` is set, `brief` and the hook exit at once, so an extraction run cannot start another. The
coding session does not file claims; the session-end sweep does.

`skill/finish.sh [--dry] [--limit N] [id...]` closes open steps, answered questions and proposed decisions that a later
session, note or commit shows finished. A model names a passage and a verbatim quote, a second model confirms it, and
`backtrail finish` checks the quote against the source before writing. An item judged and left open is skipped for 7 days.
Each sweep runs it for 15 items.

Other commands for keeping the store accurate without raw SQL:
- `backtrail flag <id> --as live|in_effect|superseded|done --reason "..."` labels a proposed item after checking it
  against later items, notes and the current code. Flag only with evidence; when unsure, flag `live`.
- `backtrail retire <id> --by <new id> --reason "..."` marks an item replaced. It also takes a `rationale` claim, or a `state` claim from before these were dropped: when a stored fact turns out wrong, retire it with the reason (`backtrail kg find` shows the fact, the MCP `search` tool its id). Record a reversal as a Turn
  (`add turn`) with the old and new state in the body.
- `backtrail assign <session ref> <thread>` pins a session to a thread.

## Steps (manual path)

1. `backtrail ingest` to pick up new sources. Artifacts are read with the Artifact tool and saved to
   `<data dir>/artifacts/<id>/index.html` first.
2. `backtrail status` lists sessions not yet read, with the reason for each.
3. `backtrail show <ref>` prints a source. Read it before filing anything.
4. File each finding with
   `backtrail add <decision|step|question|turn> --thread "<thread>" --title "<=110 chars" --body "<=320 chars" --entities "<main subject>,<others>" --source "<ref>" --quote "<verbatim text from that source>" --origin suggested --state proposed`
   or several at once with `backtrail import facts.json` (also takes `rationale` and `relation` items with `entities`, and `alternative`/`depends` items that become graph edges). Every item names at least one entity (`bt kg entity` lists them) and the thread follows the entity. Add `--valid-to YYYY-MM-DD` for an item that names a relative day. After filing, the command lists existing items that may already settle the new one; if one does, run `backtrail resolve <new id> --by <existing id> --reason "..."`. The command rejects a missing source, a quote not
   found in the source, or text over the limit.
5. A step is done when a check on the running app passed, or when the user said so. Typed text closes nothing.
   - `backtrail prove add --step <id> --live --claim "<what has to be true>" --run "<command>"` states a check and runs it
     once, so it is on record that it failed before the work. `--picture <file>` keeps a screenshot the command writes.
   - `backtrail prove add --step <id> --eyes "<where to look and what a good result is>" --claim "..."` is for what only
     the user can see or hear. It shows under "Needs your eyes". After a fix for one the user said does not work,
     `backtrail prove ask <check id> --reason "..."` asks again.
   - `backtrail prove run <check id>` runs it again. The step closes by itself when every check of it passes and one of
     them ran on the live app, and opens again when a later run fails.
   - `backtrail done <id> --source session:<id> --quote "<the user's own words>"` closes a step on what the user said.
   - `backtrail reopen <id> --reason "..."` opens a step that turned out not to be finished.
   The SessionEnd pass labels a step a session reported finished as "Said done", which does not count as proven.
5a. A pull request is proven per commit: `backtrail prove add --claim "..." --run "..."` before the work,
    `backtrail prove line --pr N --text "..."` for what the change means to the person who uses the app (`--upkeep` when
    they see nothing of it), `backtrail prove run` on the pushed commit, and
    `backtrail prove gate --repo OWNER/NAME --branch B --sha SHA --pr N` says
    whether every check of the branch passed on it. The command runs from the repository's root; a `--live` one runs from the folder it was stated in.
6. `backtrail check` reports lost quotes, orphan threads, notes nothing cites, stale work. `backtrail check --pairs`
   lists item pairs that may contradict each other; judge each and record a turn or decision for real conflicts.
6a'. `skill/resolve.sh --reverses [--dry]` judges settled decisions: whether a newer one reverses older ones on the same subject. A second model must confirm each reversal; `backtrail unresolve <id>` puts a replaced decision back to settled.
6a. `backtrail resolve-queue` lists proposed items no model has judged yet; `skill/resolve.sh` judges them (entities, thread, `valid_to`, whether the store already settles them), one call per item.
7. `backtrail match` compares open steps with commits and marks likely matches "Said done".
8. Artifacts: run the Artifact tool's `list`, save `[{id,title,updated}]` to a file, run `backtrail artifacts --manifest <file>`.
   Re-read each missing or stale artifact with `action read, path index.html, out_dir <data dir>/artifacts/<id>` (use a
   subagent when there are many, to keep page text out of the main context), then `backtrail ingest`.
9. `backtrail search <words>` answers a question from the store with cited sources. When an answer is worth
   keeping, file it back as a decision or turn with `backtrail add`, so it is found next time.
10. `backtrail link <A> <B> "built on"` records a relation between two threads. `backtrail log` shows the
    append-only change log.

## Rules

- File suggestions as `--state proposed`. The binary keeps a decision or rationale claim on its own when the quote
  is a turn the user typed and says it directly, and it is not a likely repeat of an earlier claim; everything else stays
  `proposed` until the user accepts it in the app.
- Cite a session as `session:<session id>`, or a unique prefix of it (`session:<first 8 characters>`).
- A step the user must confirm by hand carries `--check "<where to look and what a good result is>"` (a screen, URL, file path or command). The app shows it as "How to check".
- A title is a fair reading of the quote, not a guess. If the source does not say it, do not file it.
- Questions are things only the user can decide. Do not file a question the sources already answer.
- Nothing about buying or ordering is filed as a task.
- Model work stays in this skill. The `backtrail` binary never calls a model.
