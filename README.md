# Backtrail

![Backtrail banner](docs/banner.svg)

Backtrail is a local, shared memory layer for coding agents (Claude Code, Antigravity, Codex CLI, and any MCP client). It reads session transcripts and notes, records facts, decisions, open steps, and questions (each tied to the verbatim line it came from), and loads them into the next session across harnesses.

![Backtrail home: what changed in each project, a 14-day strip of finished changes, and the next step](docs/demo/home.png)

Walkthrough: [Backtrail intro](https://claude.ai/artifact/TarXiyewr2Uys2R2uPaU8a).

## Why

- Each coding agent keeps its own transcripts; switching tools or returning to a project weeks later loses what was already settled.
- Plain search returns raw matches without distinguishing active decisions from ones later reversed.
- Hand-maintained notes (`CLAUDE.md`, `MEMORY.md`, project docs) drift from what actually happened in sessions.

## Example

At session start, connected harnesses receive the active project brief:

```text
Backtrail · 2026-12-20
Projects in motion (detail for one: `bt brief --thread "<name>"`, everything: `bt brief --all`):
  - api-server: 1 open, 14 done · next: move session tokens off localStorage
  - mobile-app: 0 open, 9 done
Before changing something a project already decided, and when asked what was decided or why, run `bt search <words>` for the decision and the line it came from.
```

Looking up a settled decision with `bt search`:

```text
$ bt search "token storage"
mode: hybrid
ITEM [api-server] decision settled 2026-11-12: Store refresh tokens in HttpOnly cookies, not localStorage
ITEM [api-server] decision superseded 2026-10-28: Keep JWT in localStorage for faster prototype
session:a91f0c | turn 14 | api-server | cited by settled decision
    Let's move refresh tokens to HttpOnly cookies so XSS can't read them...
```

## How it works

1. **Ingest:** Backtrail indexes local session transcripts, configured Markdown notes, and git repos into a local SQLite database (FTS5 plus optional embeddings). Secrets are redacted before storage.
2. **Extract:** After a session ends, the configured agent CLI (`claude`, `agy`, or `codex`) extracts decisions, reasons, steps, and questions. Each claim must quote a verbatim line from the indexed source; claims without a matching quote are rejected.
3. **Link and track state:** A second model pass links repeats, answers to open questions, reversals, and completed steps. Reversals require a confirmation call; steps a session reports finished show as "Said done".
4. **Auto-keep and review:** Decisions and reasons stated directly by the user are kept automatically unless they overlap an existing claim. A proposed next step has Keep and Skip buttons on its project page; other proposed items open from search. Untouched ones are parked after 14 days.
5. **Prove:** `bt prove add` states what has to be true and the command that shows it. Backtrail runs the command, keeps the output and the commit, and marks a step "Proven" only when its checks pass on the running app. `bt prove gate` tells a hook or a script whether a commit is proven.
6. **Lookup:** New sessions start with `bt brief`. Agents and users query `bt search <words>`, which ranks settled items above proposed or superseded ones.

![Components](docs/architecture.svg)

Once a day, notes and artifacts are checked against newer decisions and marked stale (`bt stale`).

Details: [`docs/architecture.md`](docs/architecture.md).

## Harnesses

| Harness | Session reader | Integration | Extraction CLI | Status |
| --- | --- | --- | --- | --- |
| Claude Code | Incremental + PR/push/tool signals + memory notes | `SessionStart`, `SessionEnd`, plugin | `claude` | Tested |
| Antigravity (`agy`) | `transcript_full.jsonl` / `transcript.jsonl` | `SessionStart` | `agy` | Tested |
| Codex CLI | `rollout-*.jsonl` | `SessionStart` | `codex` | Untested on real sessions |
| Other / MCP clients | Custom converters via `inbox/` | Read-only stdio MCP (`backtrail mcp`) | Custom `command` | Available |

Per-agent setup: [`docs/harnesses.md`](docs/harnesses.md).

## Requirements

- Required: a coding agent CLI for session extraction (`claude`, `agy`, or `codex`; uses the CLI's existing login)
- Optional: an OpenAI-compatible embedding server for semantic search; without one `bt search` matches keywords ([setup](docs/reference.md#embeddings))
- Optional: [`gh`](https://cli.github.com) for verifying finished steps against PRs and pushes to `main`

## Install

Homebrew (macOS and Linux):

```bash
brew tap touhi99/backtrail https://github.com/touhi99/backtrail
brew trust --formula touhi99/backtrail/backtrail
brew install touhi99/backtrail/backtrail
bt hooks install --harness claude
brew services start backtrail
bt build
```

For semantic search, [set up an embedding server](docs/reference.md#embeddings), then run `bt embed`.

From source (Rust 1.89+, plus Node.js 22+ for the web UI or Swift for the Mac app):

```bash
./install.sh
bt build
```

`install.sh` asks which frontend to build (`web`, `mac`, or `both`; set `BT_FRONTEND` to pre-select) and which agents to connect, installs hooks and skills, and on macOS registers a LaunchAgent for `backtrail serve`. See [`docs/reference.md`](docs/reference.md).

Claude Code can install the plugin instead of running `bt hooks install`:

```text
/plugin install backtrail --marketplace touhi99/backtrail
```

Any MCP client can connect read-only via stdio:

```json
{"mcpServers": {"backtrail": {"command": "backtrail", "args": ["mcp"]}}}
```

## Usage

- Web UI at `http://127.0.0.1:8799` (and `mac/Backtrail.app` on macOS source builds with the Mac frontend).
- `bt build` indexes all sessions and notes; the background server extracts them using one small-model call per session plus confirmation calls for reversals or completed steps. Set `compile.daily_cap` in `config.json` to cap daily extraction runs.
- `bt search <words>` searches claims and transcripts with cited sources.
- `bt brief [--thread <name> | --all]` prints active threads, settled decisions, and open steps.
- `bt status` shows indexed, read, running, and failed sessions.
- `bt hooks install --harness <agent>` connects another agent (`claude`, `antigravity`, `codex`). `bt agent <agent>` switches the extraction CLI.

## Data

- Reads local session folders for Claude Code, Antigravity, and Codex CLI, an optional `inbox/` folder for custom converters, and note folders / git repos configured in `config.json`.
- Writes to the local data directory (SQLite DB `0600` inside `0700` dir, daily backups, logs), hooks/skills for connected agents, and a LaunchAgent on macOS.

## Limits

- Codex CLI support follows its documentation and has not been run on real sessions.
- Antigravity and Codex CLI do not have a `SessionEnd` hook; sessions are read by the background sweep after 30 minutes of inactivity.
- Quote verification checks that the quoted line exists verbatim in the source, not that the extracted title interprets it accurately.

## License

MIT
