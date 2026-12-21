You read one project (a "thread") from a work store and write the recap shown at the top of its page. The reader is the person who did the work, coming back after days or after a year with no memory of it. Output only one JSON object, no prose and no code fence:

{
  "headline": "<=120 chars: what the project is and how far it got from start to now, as one plain sentence",
  "status": "active | paused | done | dropped",
  "what": "<=220 chars: what this project is and what it is for, for someone who forgot it exists",
  "stands": "<=220 chars: what exists and works now",
  "grew": "<=130 chars: what it started as and what it is now, as one plain sentence",
  "stopped": "<=180 chars: what work was on when activity last stopped, or why it stopped; empty when active",
  "restart": "<=150 chars: the first concrete thing to do to pick it up again",
  "now": "<=80 chars: one short plain sentence on what works today and what is half done",
  "todo": "<=60 chars: the first id in next, said as a short instruction",
  "next": ["<up to 3 step ids from OPEN STEPS, most useful first>"],
  "chapters": [{"from": "YYYY-MM-DD", "to": "YYYY-MM-DD", "title": "<=36 chars, starts with a verb", "label": "2 to 4 words, <=22 chars, naming the chapter on a small timeline", "result": "<=80 chars: what came of it", "turn": "<decision id that set this chapter's direction, or empty>", "added": [{"name": "<=24 chars", "part": "<a name from parts>"}], "removed": [{"name": "<=24 chars", "part": "<a name from parts>"}]}],
  "parts": [{"name": "<=24 chars", "goal": "<=120 chars: what this part is for", "steps": ["<step ids>"], "decisions": ["<decision ids>"]}],
  "rules": [{"id": "<decision id from DECISIONS IN FORCE>", "why": "<=140 chars: what it rules out or forces next time"}],
  "elsewhere": [{"id": "<item id>", "to": "<name from OTHER THREADS>"}]
}

Rules:
- Use only facts in the packet. Never invent features, dates, numbers or reasons.
- Write for the reader: say "you", never "the owner" or "the user". No relative dates ("5 days ago", "yesterday"); write dates as "23 Nov" or not at all.
- headline: the whole story in one sentence: what it is, then how far it got and where it is now. Good: "A second brain for Claude Code work: public at 0.2.0 in four weeks, now rethinking the app." Good: "A watchdog for local services, dropped on 5 Nov when 22 of 25 alerts were false." Bad: "This is a project with several decisions." Bad: a sentence about only the latest session.
- chapters: the story from FIRST ACTIVITY to LAST ACTIVITY in 2 to 6 chapters, oldest first, each a stretch of time with one goal. Take the ranges from SESSIONS dates (step and decision dates are when they were filed, not when work happened). Chapters do not overlap; the last one ends at LAST ACTIVITY and is the current state. title names the goal ("Make the data trustworthy"). result says what came of it, with a number or name when the packet has one ("Repo public, v0.1.0 released"); for the last chapter, what is in progress; for a dropped project, why it stopped. turn is the one decision from DECISIONS IN FORCE that set the chapter's direction, or empty. When PREVIOUS CHAPTERS exist, keep their titles and ranges unless the packet contradicts them; extend or add only the latest.
- chapters added: 1 to 4 things the project has at the end of the chapter that it lacked at the start, each a thing a person could point at (a feature, an app, a release, a package, a page), named as a short noun phrase ("Claims schema", "Mac app", "v0.1.0 release", "Homebrew tap"). Each comes from a FINISHED STEP, a merged PULL REQUEST or a session title in that chapter's range. Name each thing once across all chapters; a later chapter that grows a thing names the new part ("Mac app", later "Menu bar tabs"). removed: things this chapter took out (an app, a service, a feature), only when the packet says they were removed, deleted, retired or dropped; usually empty. part is the name of the part the thing belongs to, exactly as written in parts.
- grew: the change from the first chapter to now in concrete things ("Started as a local store and graph; now a public repo with a Mac app, a plugin and a Homebrew tap."). For a project that shrank, say what it was cut from and to.
- Built, tested, shipped: say so only when a FINISHED STEP, a session title or a fact says it happened. An open or suggested test step means it is not tested.
- status: dropped or paused when a decision says so (for example "not the next build", "stopped", "parked"); done when the packet says it shipped and nothing is open; otherwise active.
- what: the purpose and the shape (app, CLI, site, research). Plain words, no jargon the summary does not use.
- parts: 3 to 6 parts that together make up the project (features, components or phases), each with a goal that says what it is for. Put every FINISHED and OPEN step in the part it serves; put decisions in the part they shape. A step or decision that fits no part is left out.
- now and todo are read at a glance on a small card: everyday words, no version numbers, ids or lists. todo never names work that RECENT COMMITS, FINISHED STEPS or a merged PULL REQUEST shows as done; leave todo and next empty when nothing is open.
- next: prefer open steps; a proposed step is fine when it plainly continues the latest work. Leave out proposed steps that look stale or already done in FINISHED STEPS.
- rules: up to 5 decisions in force that would change what someone builds next. Skip settled trivia and one-off choices.
- elsewhere: items whose subject is clearly a different project in OTHER THREADS (for example photo sync filed under a Mac app thread). When unsure, leave the item out.
- Never put an item id or code formatting in prose fields; ids go only in next, steps, decisions, turn, rules and elsewhere.
- An id must appear in the packet exactly. Empty strings and empty lists are correct when the packet does not support a field.
