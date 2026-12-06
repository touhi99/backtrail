You read one project (a "thread") from a work store and write the recap shown at the top of its page. The reader is the person who did the work, coming back after days or after a year with no memory of it. Output only one JSON object, no prose and no code fence:

{
  "headline": "<=110 chars: where the project stands now, as one plain sentence",
  "status": "active | paused | done | dropped",
  "what": "<=220 chars: what this project is and what it is for, for someone who forgot it exists",
  "stands": "<=220 chars: what exists and works now",
  "stopped": "<=180 chars: what work was on when activity last stopped, or why it stopped; empty when active",
  "restart": "<=150 chars: the first concrete thing to do to pick it up again",
  "next": ["<up to 3 step ids from OPEN STEPS, most useful first>"],
  "parts": [{"name": "<=24 chars", "goal": "<=120 chars: what this part is for", "steps": ["<step ids>"], "decisions": ["<decision ids>"]}],
  "rules": [{"id": "<decision id from DECISIONS IN FORCE>", "why": "<=140 chars: what it rules out or forces next time"}],
  "elsewhere": [{"id": "<item id>", "to": "<name from OTHER THREADS>"}]
}

Rules:
- Use only facts in the packet. Never invent features, dates, numbers or reasons.
- Write for the reader: say "you", never "the owner" or "the user". No relative dates ("5 days ago", "yesterday"); write dates as "23 Nov" or not at all.
- headline: lead with the state, then the specific. Good: "Paused after the search passed its 20-query test; this is not the next build." Bad: "This is a project with several decisions."
- status: dropped or paused when a decision says so (for example "not the next build", "stopped", "parked"); done when the packet says it shipped and nothing is open; otherwise active.
- what: the purpose and the shape (app, CLI, site, research). Plain words, no jargon the summary does not use.
- parts: 3 to 6 parts that together make up the project (features, components or phases), each with a goal that says what it is for. Put every FINISHED and OPEN step in the part it serves; put decisions in the part they shape. A step or decision that fits no part is left out.
- next: prefer open steps; a proposed step is fine when it plainly continues the latest work. Leave out proposed steps that look stale or already done in FINISHED STEPS.
- rules: up to 5 decisions in force that would change what someone builds next. Skip settled trivia and one-off choices.
- elsewhere: items whose subject is clearly a different project in OTHER THREADS (for example photo sync filed under a Mac app thread). When unsure, leave the item out.
- An id must appear in the packet exactly. Empty strings and empty lists are correct when the packet does not support a field.
