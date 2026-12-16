---
name: kb
description: "How to use apra-fleet's knowledge bank (the mcp__apra-fleet__kb_* tools) well in an interactive session: when to kb_query, kb_query versus kb_session_prime, how to write a good kb_capture and what never to capture, what to do when an entry is wrong, and what each kb_* error means (E-SELF-NOT-A-REPO, E-SELF-NO-REMOTE, E-KB-HTTP-AUTH, E-KB-HTTP-UNREACHABLE, E-KB-HTTP-UNSUPPORTED, E-NO-BASIS, E-BASIS-MISSING-FILES and others). Also explains kb_setup and KB scope. Use when the user asks about the knowledge bank, KB recall or capture, a kb_* tool fails, or before capturing an entry."
---

# Using the apra-fleet knowledge bank

The session-start note from this plugin gives the short rules and this session's KB scope. This
guide is the detail behind them. If the user's own instructions (CLAUDE.md or the prompt) give a
KB procedure, that procedure wins.

## Check apra-fleet first

**Requires apra-fleet 0.4.6 or later.** Call `mcp__apra-fleet__version` once. It answers like
`apra-fleet v0.4.6_<build>`. If the tool is missing, or the version is below 0.4.6, stop: tell the
user to install or upgrade apra-fleet
(https://github.com/Apra-Labs/apra-fleet/blob/main/docs/install.md) and do not work around it.

## Scope: which KB a call uses

No kb_* tool takes a repository or path argument. Passing `repo`, `repo_path` or
`repo_remote_url` is refused with `E-SCOPE-KEY-REMOVED`. Fleet decides the scope from the session:

1. An interactive session is scoped to the folder Claude Code was opened in: the git repository
   that folder sits in, at its top level, which must have an `origin` remote. A subfolder of a
   repository works.
2. A folder that is in no git repository fails every kb_* call with `E-SELF-NOT-A-REPO`. A
   repository without `origin` fails with `E-SELF-NO-REMOTE`. A parent folder that is itself
   inside a repository is scoped, without any error, to that outer repository.
3. `cd` inside the session does not change the scope. One session serves one repository; to work
   on several, open one session per repository (`claude agents` shows them side by side).
4. Over a remote HTTP KB provider, fleet sends the repository as its normalised origin
   (`host/path`, no credentials), plus the current commit and branch. Reads are usually limited to
   that repository by the provider.
5. Sessions that fleet dispatches to members (`execute_prompt`) are scoped to the member's work
   folder and read differently: an INFERRED read there returns only that member's own captures.

Never "fix" a scope error by running `git init` or adding a remote. Tell the user.

## Recall

1. At the start of a code task (not a trivial edit), before exploring, call `kb_query` once:
   `query` = the topic in a few words, `confidence: ["CONFIRMED","INFERRED"]`, `limit: 5`.
2. Why those arguments: with no `confidence`, `kb_query` returns CONFIRMED, undisputed entries
   only; with no `limit` it returns 20 rows plus the full content of the top 5, which is large.
3. CONFIRMED entries were reviewed. INFERRED entries were captured by a session and not reviewed:
   use them as leads and check them in the code before relying on them.
4. Name the entries you used (id and title) in your answer, so the user can judge them.
5. Query again only when stuck or surprised, not on every step.
6. Narrow by file or symbol with `files` (repo-relative paths; a folder matches files under it)
   or `symbols`. A remote provider may not support these filters: then the call fails with
   `E-KB-HTTP-UNSUPPORTED` and nothing is read; repeat without the filter.
7. `kb_context {files}` says which of the given files have a fresh, stale or missing summary
   (default tiers CONFIRMED and INFERRED). Useful before re-reading large files, not for recall.
8. `kb_session_prime` takes no task text, so it cannot rank by what you are doing; prefer
   `kb_query` for recall. On apra-fleet 0.4.6, do not pass `hint_symbols` to it: that makes it
   ask the code-intelligence provider about every symbol and wait for it.

## Capture: rarely, and only what will help the next developer

Capture when you were misled, or you found a trap that spans files and will mislead the next
developer, and you know the fix; or a rule several files follow that nothing enforces.

Before capturing:

1. **One-file self-check.** Would one minute in any single cited file reveal it? If yes, do not
   capture: the code already says it.
2. **Duplicate check.** `kb_query` the claim itself (a new query, even if you queried the topic).
   If an entry already says it, do not capture.

A good entry:

| # | Field | What to put |
|---|---|---|
| 1 | `type` | `learning` for a trap you hit, `knowledge` for a standing rule |
| 2 | `title` | one line, under about 80 characters, naming the trap |
| 3 | `summary` | 2-4 sentences: symptom, cause, fix |
| 4 | `content` | the detail: what you saw, why it happens, the fix, how to check it (cut at 4,000 characters) |
| 5 | `source_files` | 3-6 repo-relative files that show it, committed and pushed (a remote provider checks them at your pushed commit) |
| 6 | `symbols` | the functions or classes it is about |

Leave `confidence` unset (captures are stored as INFERRED at most), leave `scope` unset
(`project`), and leave `supersedes` unset unless you mean to retire a specific entry. One claim per
entry.

Never capture: task status, plans, guesses, anything you did not check in the code, restatements
of what one file plainly says, secrets, tokens, credentials, personal data, or customer data. Do
not use `type: "user-directive"` unless the user asks for a standing instruction; it is stored as a
pending proposal for a human to approve. Never pass `scope: "global"` to share an entry: the global
KB is a local file on this machine, even when the project KB is remote.

The answer is `{id, audn_decision, confidence_clamped}`. `audn_decision` `none` means a duplicate
was skipped; `update` means it was linked to a related entry; `flagged` means it contradicts an
entry and both are marked for review. Report `flagged` to the user.

If a capture is refused, report the code and message as they are. Do not push commits, drop cited
files, or reword the entry to get it admitted.

## When an entry is wrong

1. Correcting an entry is not a capture: do not write a counter-entry.
2. Call `kb_feedback {id, reason}` with the entry id and what the code actually does. It marks the
   entry stale and flagged for human review and never changes its confidence.
3. If `kb_feedback` answers `E-KB-HTTP-UNSUPPORTED` (the remote provider does not take feedback)
   or `E-MEMBER-VIEW-READ-ONLY` (a member session), tell the user the entry id and the correction
   instead.
4. Never flag an entry only because it is incomplete.
5. Never call `kb_promote`: trust is raised by review, not by the session that wrote or used the
   entry. Leave `kb_demote`, `kb_invalidate {ids}`, `kb_resolve_contradiction`, `kb_import` and
   `kb_setup` to the user.

## Errors on apra-fleet 0.4.6

Fleet's messages end with a `Remediation:` sentence. Relay it; do not try to work around it.

| # | Code | Meaning | What to do |
|---|---|---|---|
| 1 | `E-SELF-NOT-A-REPO` | The session's folder is in no git repository | Stop using kb_* here; the user opens Claude Code inside the repository |
| 2 | `E-SELF-NO-REMOTE` | The repository has no `origin` remote | Stop using kb_* here; tell the user. Code tools still work |
| 3 | `E-SELF-NO-WORKFOLDER` | Fleet could not read the session's folders, or none is on this machine | If the message says asking the client failed, retry once; otherwise tell the user |
| 4 | `E-SCOPE-KEY-REMOVED` | A call passed `repo`, `repo_path` or `repo_remote_url` | Drop the key; scope comes from the session |
| 5 | `E-NO-BASIS` | The capture cites no `source_files` | Cite the files that show the claim, or do not capture |
| 6 | `E-BASIS-MISSING-FILES` | A cited file does not resolve (locally: not in the work tree; a remote provider may also need it committed and pushed) | Fix the paths if wrong; if the commit is not pushed, tell the user. Never push yourself |
| 7 | `E-PATH-TRAVERSAL` | A file list has an absolute path or `..` | Use repo-relative paths |
| 8 | `E-KB-HTTP-AUTH` | The remote KB rejected or could not get its token. The message names the reason (`missing`, `expired`, `unreadable`, `rejected`) and the fleet secret, never the value | Tell the user to refresh the token in their own terminal (the remediation names the command, for example `apra-fleet secret --set <NAME> --persist -y`). Never ask for, read or handle a token |
| 9 | `E-KB-HTTP-UNREACHABLE` | The remote KB did not answer: connection failure, a timeout (default 5,000 ms of silence), a 5xx on a read, or a 429 rate limit (then it names Retry-After) | Retry once later; nothing was read or written. A slow server looks unreachable: the user can raise `request_timeout_ms` (up to 120000) with kb_setup. Continue without the KB |
| 10 | `E-KB-HTTP-SERVER-ERROR` | A write got a 5xx; whether it was stored is unknown | `kb_query` for it before repeating the capture |
| 11 | `E-KB-HTTP-UNSUPPORTED` | The remote provider does not serve this route or filter (for example feedback, a files/symbols filter, invalidate by id) | Do without it; for feedback, tell the user the id and correction |
| 12 | `E-KB-HTTP-PROJECT-MISMATCH` | The remote KB serves a different project | Tell the user; their KB setup points at the wrong server |
| 13 | `E-MEMBER-VIEW-READ-ONLY` | `kb_feedback` in a member session | Tell the user the id and correction |

## kb_setup (describe it; never run it)

`kb_setup` is the user's job, done once per machine. Explain it when asked; do not call it.

1. It writes one machine-wide setting in the fleet data folder (`~/.apra-fleet/data/knowledge/`
   by default): every repository, session and fleet member on that install uses it.
2. `provider`: `sqlite` (the default, a local KB per repository) or `http` with `remote` (the
   URL of a remote KB provider speaking memory-contract v1; use https for any non-local host).
3. `token`: either a literal (stored encrypted) or exactly `{{secret.NAME}}`, a reference to a
   fleet secret that is read on every request, so a refreshed secret takes effect at once. The
   user creates the secret in their own terminal (`apra-fleet secret --set NAME --persist -y`);
   the agent never sees or types it.
4. `request_timeout_ms` (1000-120000, default 5000): how long a silent server is waited for.
5. `tool_profile`: `full` (every kb_* tool), `developer` (prime, query, context, capture,
   feedback) or `custom`. Also settable with `apra-fleet kb profile`. A usability setting, not a
   security boundary.
6. Run as a tool, it also installs a fleet post-commit hook and a merge driver in the repository it
   was run from.
