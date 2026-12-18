# Changelog

## Unreleased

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
