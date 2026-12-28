# Backtrail commands

The complete CLI and the scripts that call it. Hooks, `skill/*.sh` and agents call most of these. Everyday commands are in
[`reference.md`](reference.md#commands).

## All commands

| Command | Purpose |
| --- | --- |
| `ingest [--force]` | Read new or changed sources (new lines only, for a session file that grew) and re-link claims whose chunk changed. `--force` reads every session again in full (after a change to the chunking rule); sessions whose file is gone are kept |
| `serve [--port N]` | Run the app |
| `brief [--thread T \| --all]` | Rescan, then print. With no flag: one line per thread in motion (open and done steps, steps said done but not proven, what waits on the user, the next step) and the questions the user asked. `--thread T`: open questions, next step, recent answers, the latest five settled decisions still in force (each with its date and who confirmed it: `owner-stated`, `owner-accepted` or `from a note`) of one thread. `--all`: the same detail for every thread. A question the user asked and Claude answered is labelled "user asked, Claude answered" |
| `add <type> --thread --title --entities A,B --source --quote [--body --state --origin --valid-to]` | File one decision, step, question or turn. At least one entity is required; the thread follows the entity. Lists existing items that may already settle it |
| `resolve <id> --by <id> --reason T` | Settle an item with an existing one: a question becomes `answered`, a step or decision `superseded`, `superseded_by` names the settling item |
| `unresolve <id>` | Put a resolved or expired item back to `proposed`; a settled decision that a reversal replaced goes back to `settled`, and the same newer decision does not replace it again |
| `resolve --expired` | Items whose `valid_to` has passed leave the queue (also done by `resolve-queue`). Model proposals and open questions whose session is more than 14 days old and that are still unconfirmed are parked the same way: state `superseded`, reason in `answer`, `unresolve` brings one back. `bt serve` runs this every 5 minutes. Proposals on a thread whose state is `built`, `dropped` or `parked` are parked the same way. Parking applies to model-proposed items; items the user filed stay as they are |
| `answer <question id> --text T` | Record the user's reply to a question Claude asked; the brief lists open questions with their ids |
| `keep` | Correct who said each stored `rationale` and `relation` claim, and each older `state` claim, then run the keep rule over every proposed claim |
| `resolve-queue [--limit N]`, `resolve-packet <id>`, `resolve-apply <file\|->` | The three halves of `skill/resolve.sh`: unjudged proposed items, the text a model reads for one, and applying its model output. `resolve-queue --reverses` settles held decisions that have nothing older to compare; `--dry` only lists. With `--reverses` (`resolve-queue`, `resolve-packet`) they work on held decisions, oldest first, then settled ones. A held decision is settled when its model output is applied, and up to eight newer settled decisions on its subject are queued for another check. For each one the prompt lists the older settled decisions on the same subject (best word and chunk matches, then those sharing the newest decision's most specific entities), and a model output `{"id", "replaces": [..], "reason"}` marks each named older decision `superseded` by the new one. `resolve.sh --reverses` asks a second model to confirm each reversal before it is applied |
| `import <facts.json>` or `import -` | File many claims through the same rule. Decisions, steps, questions and turns need a thread (taken from the source when missing); `rationale` and `relation` items name entities. A `state` item is refused: how something is now is read from the system itself. `alternative` and `depends` items link a rejected option to its decision, or a step to the step it waits for |
| `prove add --claim T --run CMD [--live] [--picture FILE] [--step ID] [--later]` | State what has to be true and the command that shows it, then run it once (`--later` skips the run). Without `--live` it belongs to the current branch and its commit; with `--live` it is a check on the running app. `--picture` keeps the image the command writes |
| `prove add --claim T --eyes "<where to look, what a good result is>" [--step ID]` | State something only the user can see or hear; it waits on Home until the user answers |
| `prove run [ID...]` | Run these checks, or every check of the current branch, side by side, and keep the exit code, output, time and commit of each. Exits 1 when one fails |
| `prove list [--step ID]` | Claims with their proof, as a table |
| `prove line --pr N\|--commit SHA --text T [--repo OWNER/NAME]` | What the change means for the person who uses the app, in one plain sentence of at most 90 characters. Home and the project pages show it instead of the commit title. `--upkeep` in place of `--text` keeps a change off Home |
| `prove gate --repo OWNER/NAME --branch B --sha SHA [--pr N]` | Exits 0 only when the branch has checks and all of them passed on that commit with nothing unsaved. With `--pr` the pull request also needs its `prove line` |
| `prove seen <check id> --source REF --quote Q [--broken]` | Record what the user said about a check only they can see, in their own words |
| `prove ask <check id> --reason T` | Ask the user to look again, after a fix for what they said does not work |
| `prove report --session ID [--changed FOLDER]...` | What was stated and run in a session since the last report, the user's words that closed a step, checks taken back, and each changed repository that nothing checked |
| `prove drop <check id> --reason T` | Take a check back |
| `done <step id> [--source REF --quote Q]` | Close a step whose checks all passed, or one a line of the user, written after the step was filed, says is finished. Refused otherwise |
| `reopen <step id> --reason T` | Open a closed step again |
| `flag <id> --as live\|in_effect\|superseded\|done --reason "..."` | Label a proposed item |
| `retire <id> [--by <id>] --reason "..."` | Retire an item, or a `state` or `rationale` claim, as `rejected`; with `--by` it becomes `superseded` by that item, also when it was already rejected, parked or replaced by another item |
| `set-thread <name> --state --summary` | Change a thread's state or summary |
| `link <A> <B> <kind>` | Record a thread-to-thread relation by the user, without a quote |
| `assign <session ref> <thread>` | Pin a session to a thread |
| `search <words> [--thread T] [--kind session\|note\|artifact\|commit] [--state S] [--from DATE] [--to DATE] [--text]` | Search with filters. `--state` keeps chunks whose source has a filed item in that state. `--text` forces keyword-only |
| `embed [--limit N]` | Embed claims and chunks that have no vector yet (needs the embedding server; see the `embeddings` key) |
| `show <ref>` | Print a source's chunks |
| `check [--pairs]` | Report the last 7 days of filing (items filed, how many the user moved to another project or retired, how many `rehome` moved), lost quotes, session files not indexed yet, orphan threads, stale work, PR counts by GitHub state, done steps whose session's PRs all closed unmerged, and claims that a PR merged which GitHub contradicts; `--pairs` lists candidate contradictions |
| `prs [--all]` | Read the GitHub state of PRs that sessions linked (`gh pr list`, one call per repo). Without `--all`, only repos with an open or unchecked PR whose last read is over an hour old. Then checks unchecked pushes to `main` (and on-main ones a week old) with the compare API; the sweep runs this |
| `match` | Mark open steps that a later commit seems to complete as "Said done" (word-overlap heuristic; it marks unrelated steps that share a phrase, so it runs only when called) |
| `status [--all]` | Session states and graph gaps; lists every session that is not complete or excluded (`--all`: every session). Exits 1 when a session failed or an item has no entity |
| `ended <session id>` | Mark a session ended (the SessionEnd hook runs it) |
| `home` | Print the data directory |
| `artifacts [--manifest list.json]` | Record publish dates and report missing or stale snapshots |
| `stale [--all]` | Notes and artifacts a model marked stale, with the reason and the item or newer doc that outdates each; `--all` also lists the ones marked current. `check` prints the counts |
| `stale-queue [--limit N] [--again]`, `stale-packet <ref>`, `stale-apply` | Docs to judge (new, edited, or their thread changed since the last verdict), the packet for one, and the verdict JSON on stdin. A stale verdict must cite an item or doc from the packet |
| `extract-input <ref>` | Print one session for a model: the thread's existing items, the open steps of every thread with their ids, the entity names, and the turns |
| `finish <step> --source REF --quote Q [--verified] [--dry]` | Close an open step from a quote found in the source. It closes only with `--verified` (a second model agreed the chunk shows the step finished); without, it is refused. `--dry` prints the model output only |
| `finish-input <step>` | Print a step and the ten chunks written after it that are most like it, for `skill/finish.sh` |
| `finish-evidence <step> --source REF --quote Q` | Print a step and the chunk holding the quote, for the confirming model |
| `finish-queue` | List steps open for more than a day |
| `extract-queue [--session ID] [--limit N] [--entity E] [--no-cap]` | List unread and behind sessions (at most `daily_cap` a day when set, unless `--no-cap`) |
| `extract-log <ref> [--failed 1] --detail "..."` | Record one extraction run and its cost |
| `log [--n N]` | Print the append-only change log |
| `backup` | Copy the database to `<data dir>/backups` (also daily on rescan, newest 3 kept) |
| `kg` | Print claim and entity counts |
| `kg find "<question>"` | Router for history questions: lineage trace, entity page, claims matched by words and by vector (each with what replaced it and why), then the hybrid search (claims that cite the best chunks, else the chunks). Prints "no record" on a miss or when nothing found is related. When claims about an entity are newer than any shown, a line gives the latest date |
| `kg page <entity> [--budget N]` | Entity page within a token budget: newest claims in full, older ones rolled up by month |
| `--as-of YYYY-MM-DD` on `kg find`, `page`, `trace` and `neighbors` | Answer from the claims in force that day: said by then, not ended yet. A claim ends on the earliest of its `valid_to`, the day its replacement was said and its `retire` log entry. Claims show as `in force then`; "newer claims exist" notes and chunks dated after the day are left out. A claim marked superseded with none of those ends on its last update (proposals parked after 14 days) or on the day of the resolver's `stale` check: the day the system noticed, not the day the world changed |
| `kg trace <entity>` / `kg why <words>` / `kg neighbors <entity>` / `kg passage <words>` | Dated lineage, claim lookup by words, shared-claim neighbours (`neighbors --depth 1-3`, default 1; fan-out capped per hop, hubs ranked down, about 2500 tokens, cuts counted; logged as `kg-query`), the hybrid search routed to claims |
| `kg path <entity A> <entity B>` | Shortest chain of claims between two entities (up to 5 links; the strongest link first among equal chains), each link with its newest claim, date, speaker and quote. Takes `--as-of`; prints "no record" when no chain exists |
| `kg suggest` / `kg entity add <name> [--kind K --alias A]` | Suggest new entities and alias spellings (nothing is written); add one by hand |
| `kg state` | Thread state suggested from session activity alone (nothing is changed) |
| `kg merge <keep id> <drop id>` | Merge a duplicate claim into another: its entities move over and the duplicate is closed as superseded |
| `kg lint` | Graph checks (also part of `check`) |
| `kg export --graph <file>` | Entity graph, not a backup: nodes are entities with kind and claims in force; a link joins two entities when a claim in force names both (weight, first and last day, newest claim). `.graphml` writes GraphML, any other name JSON in NetworkX node-link form. Takes `--as-of` |
| `kg export <file>` / `kg restore <file>` | Backup of entities and all claims as JSONL; each quote is re-located by source on restore |
| `build` | Ingest all sources, create the configured entities (`config.json` key `entities`) and embed (first run), then print how many sessions wait to be read |
| `hooks [status\|install\|remove] [--harness claude,codex,antigravity]` | Show, add or remove each agent's hooks and skill link (default `claude`; `status` shows all); the old hooks file is copied to `<name>.bak-backtrail` first. Paths and events: [`harnesses.md`](harnesses.md) |
| `agent [claude\|codex\|antigravity\|command]` | Print or set the CLI that reads sessions (`config.json` key `agent.cli`) |

`relate <A> <B> <kind> --source <ref> --quote "..." [--state proposed]` files a relation between two threads
(`spun out of`, `forked from`, `built on`, `replaced by`) with a quote from a source. It is stored as a relation claim.
`extract.sh` proposes relations in the same pass as decisions and steps.

## Scripts

| Script | Usage |
| --- | --- |
| `skill/session-end.sh` | SessionEnd hook; reads the hook JSON (`session_id`) on stdin, runs `ingest`, `ended <id>`, then `sweep.sh` in the background |
| `skill/sweep.sh` | One sweep under `<data dir>/sweep.lock`: `ingest`, `embed`, extraction of every queued session, `resolve.sh` and `resolve.sh --reverses` until their queues are empty, `finish.sh --limit 15`, `howto.sh --limit 15`, `recap.sh --limit 5`, `corrections.sh --batches 3`. Logs to `<data dir>/logs/sweep.log`. `BACKTRAIL_COMPILE_ON_END=0` skips it |
| `skill/extract.sh [--entity NAME] [--limit N] [--session ID] [--no-cap] \| <session ref>...` | One single-shot model call per session; the answer goes through `bt import -` |
| `skill/resolve.sh [--dry] [--reverses] [--limit N] \| [--dry] [--reverses] <item id>...` | One call per proposed item (`BACKTRAIL_RESOLVE_MODEL`, default sonnet). `--reverses` judges settled decisions, and a second model confirms each reversal |
| `skill/finish.sh [--dry] [--limit N] [step id...]` | Backlog sweep over items older than a day and not judged in the last 7 days |
| `skill/close-step.sh <step id> <source ref> <quote> [--dry]` | Checks the quote with `bt finish --dry`, asks a second model, then closes the item with `--verified` |
| `skill/howto.sh [--dry] [--again] [--limit N] \| [--dry] <step id>...` | Writes the check text for steps waiting on the user; `--again` includes steps judged to need none |
| `skill/recap.sh [--dry] [--limit N] \| [--dry] <thread>...` | Writes the recap at the top of a project page: a start-to-now headline, what it grew from and into, dated chapters with what each added and removed, where it stands and next steps. One call per thread (`BACKTRAIL_RECAP_MODEL`, default sonnet) on the thread's sessions, steps, decisions, facts, PRs and previous chapters. With no thread it takes the threads whose items changed since their last recap (`bt recap-queue`). The answer goes through `bt recap-apply <thread>`, which drops any id that is not the thread's own |
| `skill/stale.sh [--dry] [--again] [--limit N] \| [--dry] <doc ref>...` | Marks notes and artifacts stale or current: one call per doc (`BACKTRAIL_STALE_MODEL`, default haiku) on the doc text, the thread's items changed since its date and newer docs on the thread |
| `skill/corrections.sh [--dry] [--batches N] [--size N]` | Tags user turns as correction or not, `N` turns per model call (`BACKTRAIL_CORRECTIONS_MODEL`, default haiku). `bt corrections [--weeks N]` prints the weekly rate |
| `install.sh` | Builds the binary and, on macOS with Swift, the Mac app, and links `bt`; `BT_NO_MAC_APP=1` skips the Mac app, `BT_NO_AGENT=1` skips the LaunchAgent |
| `mac/build.sh` | Builds the Mac app and its icon into `mac/Backtrail.app` |

`--dry` prints each model output as a JSON line and applies nothing. The model scripts set `BACKTRAIL_COMPILE=1`, so the
hooks of the sessions they start exit at once, and run in an empty temporary folder, so no project `CLAUDE.md` is
loaded.
