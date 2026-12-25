-- Read models. Each screen and command filters one of these views instead of repeating the joins.
-- They are TEMP views, created on every connection, so they always match the binary and need no migration.

-- A check with its latest run. `state` is passed, failed, unsaved (it passed, with uncommitted changes), unrun or eyes
-- (waits for the user, also again after `bt prove ask`). `since` is the first run that passed on the same commit.
-- `failed_before` is 1 when an earlier run of the same check failed.
CREATE TEMP VIEW IF NOT EXISTS check_stat AS
SELECT
  k.id, k.claim, k.kind, k.command, k.place, k.step, k.repo, k.branch, k.session, k.created,
  p.id AS proof_id, p.ts AS checked_at, p.sha, p.exit, p.seconds, p.output, p.owner, p.picture IS NOT NULL AS pictured,
  CASE WHEN p.id IS NULL THEN CASE k.kind WHEN 'eyes' THEN 'eyes' ELSE 'unrun' END
       WHEN p.exit!=0 THEN 'failed'
       WHEN k.kind='merge' AND p.clean=0 THEN 'unsaved'
       ELSE 'passed' END AS state,
  (SELECT MIN(y.id) FROM proofs y WHERE y.check_id=k.id AND y.sha=p.sha AND y.exit=0) AS since,
  EXISTS(SELECT 1 FROM proofs f WHERE f.check_id=k.id AND f.id<p.id AND f.exit NOT IN (0,126,127)) AS failed_before
FROM checks k
LEFT JOIN proofs p ON p.id=(SELECT MAX(x.id) FROM proofs x WHERE x.check_id=k.id AND x.id>k.asked)
WHERE k.dropped IS NULL;

-- Where a step stands, in one word that every screen, count and command uses:
--   proven     every check passed, one of them on the running program, in a run after the commit first passed. The user's
--              own answer stands whatever is merged later
--   confirmed  the user ticked it
--   quoted     an agent closed it on the user's words, which the screens show
--   said       an agent, a session or a commit says it is finished, and it has no check. With a check, only the check counts
--   eyes       only a check the user has to look at is left
--   doing, open, suggested, closed
CREATE TEMP VIEW IF NOT EXISTS step_stat AS
SELECT n.id, n.thread,
  CASE
    WHEN n.state IN ('superseded','rejected','parked') OR (n.state='proposed' AND n.stale LIKE 'superseded%') THEN 'closed'
    WHEN n.state='done' AND n.done_by='owner' THEN 'confirmed'
    WHEN n.state='done' AND n.done_by='quote' AND ifnull(k.failed,0)=0 THEN 'quoted'
    WHEN k.n=k.passed AND k.real>0 AND ifnull(k.first_live,k.merged+1)>k.merged THEN 'proven'
    WHEN k.eyes>0 AND k.passed+k.eyes=k.n THEN 'eyes'
    WHEN k.n IS NULL AND (n.state IN ('done','looks_done') OR (n.state='proposed' AND n.stale LIKE 'done|%')) THEN 'said'
    WHEN n.state='doing' THEN 'doing'
    WHEN n.state='proposed' THEN 'suggested'
    ELSE 'open'
  END AS label
FROM claims n
LEFT JOIN (
  SELECT step, COUNT(*) AS n, SUM(state='passed') AS passed, SUM(state='eyes') AS eyes, SUM(state='failed') AS failed, SUM(kind!='merge') AS real,
    MIN(CASE WHEN kind='live' THEN proof_id END) AS first_live, ifnull(MAX(CASE WHEN kind='merge' THEN since END),0) AS merged
  FROM check_stat WHERE step IS NOT NULL GROUP BY step) k ON k.step=n.id
WHERE n.type='step';

-- A work item: a decision, step, question or turn, with the source it cites and who last changed it.
CREATE TEMP VIEW IF NOT EXISTS item AS
SELECT
  n.id, n.type, n.thread, n.title, n.body, n.state, n.origin, n.tag, n.done_by, n.answer, n.stale, n.review, n.check_how,
  n.quote, n.created, n.updated, n.superseded_by, n.source_id, n.chunk_id,
  (SELECT p.label FROM step_stat p WHERE p.id=n.id) AS label,
  s.ref AS source_ref, s.title AS source_title, s.kind AS source_kind, s.last_ts AS source_ts,
  (SELECT l.actor FROM log l WHERE l.target=n.id ORDER BY l.id DESC LIMIT 1) AS by_actor
FROM claims n
LEFT JOIN sources s ON s.id=n.source_id
WHERE n.type IN ('decision','step','question','turn');

-- The `fact` view: claims about named entities, as the graph shows them — a decision, state or rationale claim, or a relation.
-- `entities` lists the entity names, subject before object (then by entity id), separated by char(31).
CREATE TEMP VIEW IF NOT EXISTS fact AS
SELECT
  c.id, c.type, c.thread, c.text, c.body, c.state, c.status, c.origin, c.speaker, c.asserted_at, c.quote, c.stated,
  c.superseded_by, c.source_id, c.chunk_id,
  s.ref AS source, s.title AS source_title, s.kind AS source_kind, s.first_ts AS source_first_ts,
  (SELECT group_concat(name, char(31)) FROM (
     SELECT e.name FROM claim_about x JOIN entities e ON e.id=x.entity_id
     WHERE x.claim_id=c.id ORDER BY x.role='object', x.entity_id)) AS entities
FROM claims c
LEFT JOIN sources s ON s.id=c.source_id
WHERE c.type IN ('decision','state','rationale') OR c.type LIKE 'relation:%';

-- A thread (project) with its counts. `first` and `last` span every source; the `session_` pair spans sessions only.
CREATE TEMP VIEW IF NOT EXISTS thread_stat AS
SELECT
  t.name, t.area, t.state, t.kind, t.body AS summary, t.parent,
  (SELECT COUNT(*) FROM sources s WHERE s.thread=t.name) AS sources,
  (SELECT MIN(s.first_ts) FROM sources s WHERE s.thread=t.name AND s.first_ts>'2000') AS first,
  (SELECT MAX(s.last_ts) FROM sources s WHERE s.thread=t.name) AS last,
  (SELECT MIN(s.first_ts) FROM sources s WHERE s.thread=t.name AND s.kind='session') AS session_first,
  (SELECT MAX(s.last_ts) FROM sources s WHERE s.thread=t.name AND s.kind='session') AS session_last,
  (SELECT COUNT(*) FROM claims q WHERE q.thread=t.name AND q.type='question' AND q.state='open') AS open_questions,
  (SELECT COUNT(*) FROM claims q WHERE q.thread=t.name AND q.type='question' AND q.state='open' AND q.origin!='owner') AS open_q,
  (SELECT COUNT(*) FROM step_stat q WHERE q.thread=t.name AND q.label IN ('open','doing','eyes','suggested')) AS open_s,
  (SELECT COUNT(*) FROM step_stat q WHERE q.thread=t.name AND q.label='suggested') AS suggested_s,
  (SELECT COUNT(*) FROM step_stat q WHERE q.thread=t.name AND q.label='eyes') AS eyes_s,
  (SELECT COUNT(*) FROM step_stat q WHERE q.thread=t.name AND q.label IN ('proven','confirmed','quoted')) AS done_s,
  (SELECT COUNT(*) FROM step_stat q WHERE q.thread=t.name AND q.label='said') AS said_s
FROM threads t;

-- A source with the number of work items that cite it.
CREATE TEMP VIEW IF NOT EXISTS source_stat AS
SELECT
  s.id, s.ref, s.kind, s.title, s.project, s.thread, s.first_ts, s.last_ts, s.nchunks,
  (SELECT COUNT(*) FROM claims n WHERE n.source_id=s.id AND n.type IN ('decision','step','question','turn')) AS cited,
  (SELECT COUNT(*) FROM source_review r WHERE r.source_id=s.id) AS reviewed
FROM sources s;

-- An entity with its other spellings and the number of claims about it.
CREATE TEMP VIEW IF NOT EXISTS entity_stat AS
SELECT
  e.id, e.name, e.kind,
  (SELECT group_concat(alias, ', ') FROM entity_aliases a WHERE a.entity_id=e.id AND a.alias!=lower(e.name)) AS aliases,
  (SELECT COUNT(*) FROM claim_about x WHERE x.entity_id=e.id) AS claims
FROM entities e;

-- A pull request a session linked, with its GitHub state. `opened_here` is 1 when GitHub dates the PR inside the
-- session's span (10 minutes of slack either side). `state` is null when the repo was never read.
CREATE TEMP VIEW IF NOT EXISTS session_pr AS
SELECT
  p.source_id, s.ref AS source, s.thread, p.repo, p.number, p.url, p.ts,
  g.title, g.state, g.created_at, substr(g.merged_at,1,10) AS merged_on, g.head, g.base,
  CASE WHEN g.created_at IS NOT NULL
        AND julianday(g.created_at) BETWEEN julianday(s.first_ts) - 10.0/1440 AND julianday(s.last_ts) + 10.0/1440
       THEN 1 ELSE 0 END AS opened_here
FROM source_prs p
JOIN sources s ON s.id=p.source_id
LEFT JOIN pr_state g ON g.repo=p.repo AND g.number=p.number;

-- A push to `main` or `master` a session made, with whether the commit is still there (`state` null: unchecked).
CREATE TEMP VIEW IF NOT EXISTS session_push AS
SELECT p.source_id, s.ref AS source, s.thread, p.repo, p.branch, p.sha, p.ts, g.state
FROM source_pushes p
JOIN sources s ON s.id=p.source_id
LEFT JOIN push_state g ON g.repo=p.repo AND g.sha=p.sha;
