-- Tables and indexes. Created on open when missing; changes to existing stores are migrations in db.rs.
PRAGMA busy_timeout=8000;

PRAGMA journal_mode=WAL;

PRAGMA synchronous=NORMAL;

CREATE TABLE IF NOT EXISTS sources(
  id INTEGER PRIMARY KEY,
  ref TEXT UNIQUE NOT NULL,
  kind TEXT NOT NULL,
  title TEXT,
  project TEXT,
  thread TEXT,
  first_ts TEXT,
  last_ts TEXT,
  mtime INTEGER,
  path TEXT,
  nchunks INTEGER DEFAULT 0,
  -- sessions only: how far the file has been read, a hash of the 256 bytes before that point, turns stored
  bytes INTEGER NOT NULL DEFAULT 0,
  tail TEXT,
  nturns INTEGER NOT NULL DEFAULT 0,
  prs_read INTEGER NOT NULL DEFAULT 0,
  pushes_read INTEGER NOT NULL DEFAULT 0,
  -- sessions from a tool other than Claude Code: antigravity, codex, or the name in an inbox file
  harness TEXT,
  -- Claude Code sessions: the entrypoint field, "cli" when typed in a terminal, "sdk-cli" for claude -p
  entry TEXT
);

CREATE TABLE IF NOT EXISTS source_prs(
  source_id INTEGER NOT NULL,
  repo TEXT NOT NULL,
  number INTEGER NOT NULL,
  url TEXT NOT NULL,
  ts TEXT,
  PRIMARY KEY(source_id, url)
);

-- Pull request state as GitHub reports it through `gh pr list`. A PR with no row here is unchecked.
CREATE TABLE IF NOT EXISTS pr_state(
  repo TEXT NOT NULL,
  number INTEGER NOT NULL,
  title TEXT,
  state TEXT NOT NULL,
  created_at TEXT,
  merged_at TEXT,
  closed_at TEXT,
  head TEXT,
  base TEXT,
  checked_at TEXT NOT NULL,
  PRIMARY KEY(repo, number)
);

-- A push to `main` or `master` seen in a session's tool output, with the repo from the `To` line.
CREATE TABLE IF NOT EXISTS source_pushes(
  source_id INTEGER NOT NULL,
  repo TEXT NOT NULL,
  branch TEXT NOT NULL,
  sha TEXT NOT NULL,
  ts TEXT,
  PRIMARY KEY(source_id, repo, sha)
);

-- Whether a pushed commit is still on its branch, as GitHub's compare API reports it:
-- ON_MAIN, OFF_MAIN (no longer an ancestor) or GONE (GitHub has no such commit). No row means unchecked.
CREATE TABLE IF NOT EXISTS push_state(
  repo TEXT NOT NULL,
  sha TEXT NOT NULL,
  state TEXT NOT NULL,
  checked_at TEXT NOT NULL,
  PRIMARY KEY(repo, sha)
);

-- The last `gh pr list` call per repo and its error, if it failed.
CREATE TABLE IF NOT EXISTS pr_repos(
  repo TEXT PRIMARY KEY,
  checked_at TEXT NOT NULL,
  error TEXT
);

CREATE INDEX IF NOT EXISTS sources_thread ON sources(thread, last_ts);

CREATE INDEX IF NOT EXISTS idx_sources_path ON sources(path);

-- Sessions the owner or Claude read and decided hold nothing to file. They leave the pending list.
CREATE TABLE IF NOT EXISTS source_review(
  source_id INTEGER PRIMARY KEY,
  ts TEXT NOT NULL,
  actor TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS chunks(
  id INTEGER PRIMARY KEY,
  source_id INTEGER NOT NULL,
  seq INTEGER,
  locator TEXT,
  role TEXT,
  ts TEXT,
  text TEXT NOT NULL,
  -- hash of the text; the key of its embedding in `vec`
  hash TEXT
);

CREATE INDEX IF NOT EXISTS chunks_src ON chunks(source_id, seq);

CREATE INDEX IF NOT EXISTS chunks_hash ON chunks(hash);

CREATE INDEX IF NOT EXISTS idx_chunks_source_role_ts ON chunks(source_id, role, ts);

-- One embedding per distinct passage text.
CREATE TABLE IF NOT EXISTS vec(
  hash TEXT PRIMARY KEY,
  model TEXT NOT NULL,
  v BLOB NOT NULL
);

-- One embedding per graph claim (decision, state, rationale, relation); `hash` is of the embedded text, so an edited
-- claim is embedded again.
CREATE TABLE IF NOT EXISTS claim_vec(
  claim_id TEXT PRIMARY KEY,
  hash TEXT NOT NULL,
  model TEXT NOT NULL,
  v BLOB NOT NULL
);

CREATE VIRTUAL TABLE IF NOT EXISTS fts USING fts5(text, tokenize='porter unicode61');

-- One table of claims: decisions, steps, questions, turns (items) and rationale, state and relation claims.
-- `thread` is the project the claim came from. `state` is the review and work state in one column:
-- proposed, settled, rejected, superseded (any type); open, doing, looks_done, done, parked (steps);
-- open, answered (questions). Whether a finished step is proven comes from checks and proofs, see step_stat.
-- State claims are from before version 5. One quote from one source supports each claim.
-- `text` and `status` are read-only names the knowledge-graph queries use: text is title, status is state
-- as proposed, active, retracted or superseded.
CREATE TABLE IF NOT EXISTS claims(
  id TEXT PRIMARY KEY,
  type TEXT NOT NULL,
  thread TEXT,
  title TEXT NOT NULL,
  body TEXT,
  state TEXT NOT NULL DEFAULT 'proposed',
  origin TEXT NOT NULL DEFAULT 'compiled',
  speaker TEXT,
  asserted_at TEXT,
  valid_to TEXT,
  superseded_by TEXT,
  done_by TEXT,
  answer TEXT,
  tag TEXT,
  stale TEXT,
  source_id INTEGER,
  chunk_id INTEGER,
  quote TEXT,
  stated TEXT NOT NULL DEFAULT 'stated',
  -- 'auto' when the keep rule kept the fact, 'held|<reason>' when it left it for review
  review TEXT,
  -- for a step the owner must confirm: where to look and what a good result is
  check_how TEXT,
  created TEXT,
  updated TEXT,
  text TEXT GENERATED ALWAYS AS (title) VIRTUAL,
  status TEXT GENERATED ALWAYS AS (
    CASE
      WHEN state='rejected' THEN 'retracted'
      WHEN state='superseded' OR stale LIKE 'superseded%' THEN 'superseded'
      WHEN state='proposed' THEN 'proposed'
      ELSE 'active'
    END
  ) VIRTUAL
);

CREATE INDEX IF NOT EXISTS claims_thread ON claims(thread, type);

CREATE INDEX IF NOT EXISTS claims_type ON claims(type, state, asserted_at);

CREATE INDEX IF NOT EXISTS claims_source ON claims(source_id);

-- A project. Facts name their thread; the entity of the same name carries claims about the project.
CREATE TABLE IF NOT EXISTS threads(
  name TEXT PRIMARY KEY,
  state TEXT,
  area TEXT,
  kind TEXT,
  body TEXT,
  parent TEXT,
  origin TEXT NOT NULL DEFAULT 'seed',
  created TEXT,
  updated TEXT
);

CREATE TABLE IF NOT EXISTS doc_stale(
  source_id INTEGER PRIMARY KEY,
  stale INTEGER NOT NULL,
  reason TEXT,
  by_refs TEXT,
  mtime INTEGER,
  checked TEXT
);

CREATE TABLE IF NOT EXISTS artifact_meta(
  id TEXT PRIMARY KEY,
  title TEXT,
  updated TEXT
);

CREATE TABLE IF NOT EXISTS scanned(
  path TEXT PRIMARY KEY,
  mtime INTEGER
);

CREATE TABLE IF NOT EXISTS overrides(
  ref TEXT PRIMARY KEY,
  thread TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS log(
  id INTEGER PRIMARY KEY,
  ts TEXT,
  actor TEXT,
  action TEXT,
  target TEXT,
  detail TEXT
);

CREATE INDEX IF NOT EXISTS log_target ON log(target);

CREATE INDEX IF NOT EXISTS idx_log_target_action ON log(target, action, ts);

-- What a claim is about. Entities have aliases; a relation has a subject and an object.
CREATE TABLE IF NOT EXISTS entities(
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  kind TEXT,
  created TEXT
);

CREATE TABLE IF NOT EXISTS entity_aliases(
  alias TEXT PRIMARY KEY,
  entity_id TEXT NOT NULL
);

CREATE INDEX IF NOT EXISTS entity_aliases_e ON entity_aliases(entity_id);

CREATE TABLE IF NOT EXISTS claim_about(
  claim_id TEXT NOT NULL,
  entity_id TEXT NOT NULL,
  role TEXT NOT NULL DEFAULT 'subject',
  PRIMARY KEY(claim_id, entity_id, role)
);

CREATE INDEX IF NOT EXISTS claim_about_e ON claim_about(entity_id, claim_id);

CREATE TABLE IF NOT EXISTS claim_links(
  a TEXT NOT NULL,
  b TEXT NOT NULL,
  kind TEXT NOT NULL CHECK(kind IN ('changed','restates','because')),
  reason TEXT,
  actor TEXT,
  created TEXT,
  PRIMARY KEY(a, b, kind)
);

CREATE INDEX IF NOT EXISTS claim_links_b ON claim_links(b);

-- Claim-to-claim edges beyond changed/restates/because: a considered alternative and step dependencies.
CREATE TABLE IF NOT EXISTS claim_edges(
  a TEXT NOT NULL,
  b TEXT NOT NULL,
  kind TEXT NOT NULL,
  reason TEXT,
  source_id INTEGER,
  chunk_id INTEGER,
  quote TEXT,
  actor TEXT,
  created TEXT,
  PRIMARY KEY(a, b, kind)
);

CREATE INDEX IF NOT EXISTS claim_edges_b ON claim_edges(b);

CREATE TABLE IF NOT EXISTS kg_overrides(
  target TEXT NOT NULL,
  field TEXT NOT NULL,
  value TEXT,
  by TEXT,
  ts TEXT,
  PRIMARY KEY(target, field)
);

CREATE TABLE IF NOT EXISTS turn_tags(
  chunk_id INTEGER PRIMARY KEY,
  correction INTEGER NOT NULL,
  model TEXT,
  ts TEXT,
  kind TEXT
);

-- A short written recap of a thread, made by a small model from the thread's own items. `fingerprint` names the
-- state it was written from, so a changed thread gets a new one.
CREATE TABLE IF NOT EXISTS thread_recap(
  thread TEXT PRIMARY KEY,
  recap TEXT NOT NULL,
  fingerprint TEXT NOT NULL,
  as_of TEXT NOT NULL,
  updated TEXT
);

CREATE TABLE IF NOT EXISTS setup_scan(
  path TEXT PRIMARY KEY,
  mtime INTEGER NOT NULL,
  size INTEGER NOT NULL,
  model TEXT,
  first_ts TEXT
);

CREATE TABLE IF NOT EXISTS setup_edits(
  path TEXT NOT NULL,
  ts TEXT NOT NULL,
  file TEXT NOT NULL,
  PRIMARY KEY(path, ts, file)
);

-- What has to be true for a piece of work to count as finished, stated before the work. `kind` is `merge` (a command run
-- in the repository, for one exact commit), `live` (a command run against the installed, running program) or `eyes`
-- (only the user can see or hear it; `place` says where). Checks are written by the command line only.
CREATE TABLE IF NOT EXISTS checks(
  id TEXT PRIMARY KEY,
  claim TEXT NOT NULL,
  kind TEXT NOT NULL CHECK(kind IN ('merge','live','eyes')),
  command TEXT,
  picture TEXT,
  place TEXT,
  folder TEXT,
  step TEXT,
  repo TEXT,
  branch TEXT,
  session TEXT,
  created TEXT NOT NULL,
  asked INTEGER NOT NULL DEFAULT 0,
  dropped TEXT
);

CREATE INDEX IF NOT EXISTS checks_step ON checks(step);

-- What one finished change means for the person who uses the app, in one plain sentence. `ref` is `#N` for a pull request
-- or the first seven characters of a commit. Home and the project pages show it in place of the commit's title.
CREATE TABLE IF NOT EXISTS change_lines(
  repo TEXT NOT NULL,
  ref TEXT NOT NULL,
  line TEXT NOT NULL,
  created TEXT NOT NULL,
  PRIMARY KEY(repo, ref)
);

-- One run of a check, written by the program that ran it. `clean` is 0 when the repository had unsaved changes.
-- `owner` is 1 when the user said it, with their words in `output`.
CREATE TABLE IF NOT EXISTS proofs(
  id INTEGER PRIMARY KEY,
  check_id TEXT NOT NULL,
  sha TEXT,
  clean INTEGER NOT NULL DEFAULT 0,
  exit INTEGER NOT NULL,
  seconds REAL NOT NULL DEFAULT 0,
  output TEXT,
  picture TEXT,
  owner INTEGER NOT NULL DEFAULT 0,
  session TEXT,
  ts TEXT NOT NULL
);

CREATE INDEX IF NOT EXISTS proofs_check ON proofs(check_id, id);
