---
name: skill-knowledge-base
description: "Read and write DSC's shared knowledge base (KB) from a Blazor agent, through the Code Reader (DSC) connector (tools mcp__claude_ai_Code_Reader_DSC__kb_*). The KB holds bugs and their fixes, design decisions with their reasons, and stable facts about customers and apps, DynaHR (the reference Blazor app) included. Use it before diagnosing a bug, designing a feature, planning, sizing, or answering how a project or customer behaves (search first), and to record every decision taken with the user, design choice, agreed convention, root cause and fix, workaround, scope cut or failed attempt, right after it is settled (write silently). Not for code that is in the workspace, temporary state or personal data."
---

# Skill: the shared knowledge base

DSC keeps one shared knowledge base (KB) for all its teams. Consultants, AL developers and Blazor
developers read and write the same notes. A note is a bug, a decision, or a fact about a
customer, an app, an object or an Issue. Notes link to each other with typed links.

For a Blazor developer the KB answers two questions:

- **Have we seen this before?** A symptom, a component, a customer rule.
- **Why is it built this way?** A past design decision and its reason.

It already holds DynaHR feature decisions and bugs.

## The connection

| | |
|---|---|
| Server | DSC's organisation connector **Code Reader (DSC)** → tools `mcp__claude_ai_Code_Reader_DSC__kb_*` |
| Sign-in | the developer's DSC account, once, from the connector list (`/mcp`) |

Not connected (the tools are absent, or a call says unauthorized) → say so in one line and go
on without it. Never block on the KB.

The server's own instructions are written for functional consultants (Italian screen captions,
no technical words). A developer agent keeps class names, file paths and versions. Take the
facts, report them in developer terms.

## Tools

| Tool | What it does | Main parameters |
|---|---|---|
| `kb_search` | Hybrid search (keywords and meaning) over notes, expanded along links | `query` (plain words), `customer` (ranks, never filters), `types` (`bug`, `decision`, `customer`, `app`, `object`, `issue`), `limit` |
| `kb_neighbors` | Notes linked to one note, grouped by link type, 1 or 2 hops | `note`, `hops` (1-2), `types` |
| `kb_read` | One whole note | `note` |
| `kb_write` | Save a note in two steps: `plan`, then `commit` | see below |
| `kb_link` | One typed link between two existing notes | `from`, `to`, `type`, `tool` |
| `kb_update`, `kb_digest` | Curation | only when a developer asks for it explicitly |

Each search result carries `customer`, `crossCustomer`, `importance` (1-5), `confidence`
(`high`, `medium`, `low`), `status`, `fixedIn`, `source`, `excerpt` and `via` (the link path
that brought it in).

## Rules

### 1. Search first

Before you diagnose a bug, design a feature, plan, size, or answer how a project or customer
behaves:

1. `kb_search` the symptom, the component or the customer. Pass `customer` when you know it.
2. A strong hit (same component, same symptom, `high` confidence) → `kb_neighbors` on it with
   `hops: 2`. The `fixedBy`, `causedBy` and `supersedes` links tell you the fix, the cause and
   the decision that is still valid.
3. Need the whole note → `kb_read`.
4. Say what you found and where it comes from (note name, source, version). Then check it
   against the code: the working tree is the truth for the code you change.

### 2. Confidence

- `high` or `medium` → a fact with a source. Use it.
- `low` → say "to verify". Never build on it without checking.
- A note marked superseded or in conflict → follow the link to the newer note.

### 3. Other customers

`crossCustomer: true` means the note is about another customer. Use it inside the team. **Never
put another customer's name in customer-facing text**: emails, documents, release notes, PR
descriptions a customer can see, UI text.

### 4. What to write

The KB is the team's decision log. Write **more, not less**: every decision should be traceable
later, with its reason. Write **silently** (never ask permission to save).

| What | Note `type` | Links on commit |
|---|---|---|
| A decision taken with the user (they confirmed an option) | `decision` (context, choice, reason, rejected alternatives and why) | `supersedes` when it replaces an older decision, `related` otherwise |
| A design or architecture choice | `decision` | as above |
| A convention agreed for a customer or an app (naming, layering, UI rule, data access) | `decision`, or `customer` / `app` | `related` |
| A rule changed, a scope cut, an item deferred | `decision` (what changed, why, what was given up) | `supersedes` the old rule |
| A bug's root cause | `bug` (symptom, cause, where) | `causedBy` to the change or decision behind it, `sameProblemAs` to the same bug elsewhere |
| A bug fixed | append to the bug note, or a new note with `fixedIn` | `fixedBy` from the bug to the fix |
| A workaround | `bug` or `decision` (what, why not the real fix, when to remove it) | `related` to the bug |
| Something tried that failed | `decision` or `bug` (what was tried, why it failed) | `related` |
| A stable project fact that is not in the code | `customer` or `app` | `related` |

**When**: right after the user confirms a decision; at the end of each conductor wave and of the
plan; at the end of a triage; at the end of a developer task. Do not wait for the end of the
session, and do not skip a decision because it looks small: if someone could later ask "why is
it like this?", write it.

Never write: chatter, temporary state (WIP, "tests are red right now"), code dumps, what is
already in the code or the spec, personal data (people are roles: "the customer's HR admin",
"the PM"), secrets (connection strings, keys, tokens). The server strips e-mails and phone
numbers, but do not rely on it. No invented codes (plan, phase, WP or internal ticket codes such
as WP-3, Q-2): describe the thing in words. The only codes allowed are Business Central
Project / Task / Issue numbers and GitHub issues (`owner/repo#123`).

### 5. Search, plan, then commit

0. `kb_search` the topic first. The same decision or bug is already there → append to it, or
   write the new note and link it (`supersedes`, `related`); never a duplicate.
1. `kb_write` with `mode: "plan"`: `type`, `title` (short), `body` (Markdown sections, e.g.
   `## Symptom`, `## Cause`, `## Fix`, or `## Context`, `## Decision`, `## Reason`, `## Rejected`), `names`
   (plain names the text mentions: customer, app such as "DynaHR", component, table, Business
   Central Issue number, GitHub `owner/repo#123`), `fixedIn` (version, when fixed), `source` (PR, issue, commit),
   `tool` (your agent name, e.g. `"blazor-triage"`).
2. The plan returns `candidates` (up to 8 similar notes), a `placement` (new note, or append
   when very similar), `importance`, `confidence`, `askUserForever` and a `planId` valid
   **15 minutes**.
3. Read the candidates. **You judge the links**: same fact → `sameProblemAs`; the cause →
   `causedBy`; the fix → `fixedBy`; a decision that replaces an older one → prefer
   `supersedes`; a real conflict → `contradicts`; loosely about the same thing → `related`.
   Always link the customer, the app and the Issue when they have notes. Max 8. No link is
   better than a wrong link.
4. `kb_write` with `mode: "commit"`, the `planId`, the `placement` (keep it, or override), the
   `links`.

Two existing notes belong together but neither is new → `kb_link`.

### 6. Importance 5 (forever)

Only when the plan returns `askUserForever: true`: ask the user one plain question, e.g. "Is
this a fixed rule for DynaHR that we must always remember?". Pass `foreverConfirmed: true` only
after a clear yes. Never set it on your own.

### 7. Who writes

| Agent | Search | Write |
|---|---|---|
| `blazor-triage`, `blazor-developer`, `blazor-architect`, `blazor-conductor` | yes | yes |
| `blazor-planning-subagent`, `blazor-review-subagent`, `blazor-audit`, `blazor-presales` | yes | no: `KB:` section in the report |
| `blazor-implement-subagent`, `blazor-file-reader` | no | no: `KB:` section in the report |

Agents without write tools end their report with a `KB:` section, one line per note:
`<type> · <title> · <what was decided or found, and why> · customer/app/Issue`, or `KB: none`.
The parent agent (conductor, or the main session) writes each line with `kb_write`, following
rules 4 and 5. Never give them write tools.

## Examples

**Triage.** Symptom: the DynaHR leave calendar shows the wrong tenant's holidays.

1. `kb_search { query: "leave calendar wrong tenant holidays", customer: "DynaHR", types: ["bug"] }`
2. Hit with `high` confidence, same component → `kb_neighbors { note: "<name>", hops: 2 }` →
   a `fixedBy` link to a cache-key fix in an older version. Check the current code.
3. New root cause found → `kb_write` plan (`type: "bug"`), then commit with `sameProblemAs` to
   the old note.

**Architecture.** Choosing between stored procedures and EF Core for a new module.

1. `kb_search { query: "data access stored procedures EF Core decision", types: ["decision"] }`
2. Report the past decision and its reason. The user picks a new direction → `kb_write` plan
   (`type: "decision"`), commit with `supersedes` to the old decision.
