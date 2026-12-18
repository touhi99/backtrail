# Backtrail

![Backtrail banner](docs/banner.svg)

Backtrail records the decisions made in Claude Code, Codex, Gemini CLI and Antigravity sessions, each with the line it
came from. A new session starts with the project's next step and settled decisions, and the agent looks up a decision
with `bt search` before changing what it settled.

![Backtrail demo](docs/demo/demo.gif)

Walkthrough of how it works: [Backtrail intro](https://claude.ai/artifact/TarXiyewr2Uys2R2uPaU8a).

## Problem

Coding agents make it easy to work on many projects in parallel, and faster.

- Each agent keeps its own transcripts. Notes live in other files.
- A project left alone for a couple of weeks takes time to pick up again.
- Search returns matches, not what was decided, why, or what it replaced. Reading notes or session history instead is
  more than one person can follow across many long-running projects.
- A new session does not know what earlier sessions settled, so the agent asks again or undoes it.

## How it works

1. When a session ends, Backtrail indexes it and a model reads it. The model proposes decisions,
   steps and questions, each with the line it came from; a claim whose line is not in the session is refused.
2. A model links each new claim to earlier ones: repeats, answers to open questions, and decisions it reverses. A
   second model call must confirm each reversal.
3. The user settles decisions. Claims nobody confirms are parked after 14 days.
4. A step is marked done when a model finds it finished in a session and a second model call confirms it. The proof
   names that session's pull requests and pushes to `main`, with their state on GitHub.
5. The next session starts with the open steps of the projects in motion. The agent runs `bt search` before changing
   something a project already decided.

![Components](docs/architecture.svg)

Detail: [`docs/architecture.md`](docs/architecture.md). Per-agent setup: [`docs/harnesses.md`](docs/harnesses.md).

## Requirements

- A coding agent CLI for the model that reads sessions: `claude`, `gemini`, `codex` or `agy`
- Ollama with `embeddinggemma-2:270m`, embeddings for semantic search
- gh

## Install

```
brew tap touhi99/backtrail https://github.com/touhi99/backtrail
brew install touhi99/backtrail/backtrail
ollama pull embeddinggemma-2:270m
bt hooks install --harness claude
brew services start backtrail
bt build
```

From source, with Rust 1.89+, plus Node.js 22+ for the web app or Swift for the Mac app:

```
./install.sh
bt build
```

`install.sh` asks which frontend to build (web, mac or both; `BT_FRONTEND` answers it ahead of time) and which agents
to connect, adds Backtrail's hooks and skill to each, and on macOS installs a LaunchAgent that runs the server. More:
[`docs/reference.md`](docs/reference.md).

Claude Code can use the plugin in place of `bt hooks install`:

```
/plugin install backtrail --marketplace touhi99/backtrail
```

## Usage

- Web app at `http://127.0.0.1:8799`. A source build with the Mac frontend has a Mac app at `mac/Backtrail.app`.
- `bt build` indexes all sessions and notes. The server then has the model read them in the background, one small-model
  call per session plus one for each item that may reverse or finish an earlier one, and the brief fills as it does.
- `bt search <words>` searches with sources. `bt brief` prints what was decided and what is next.
- `bt hooks install --harness <agent>` connects another agent. `bt agent <agent>` changes which CLI reads sessions.

## Data

- Reads the session folders of Claude Code, Codex CLI and Gemini CLI, an inbox folder for other tools, and the notes
  folders and git repos listed in `config.json`.
- Writes the data directory (database, backups, logs), the hooks and skill of each connected agent, and on macOS a
  LaunchAgent.

## Limits

- Gemini CLI, Codex CLI and Antigravity support follows their documentation and has not been run on real sessions. Antigravity sessions need a converter ([`docs/harnesses.md`](docs/harnesses.md#adding-a-tool)).
- The quote check confirms the quoted line exists, not that the claim's title reads it correctly.

## License

MIT
