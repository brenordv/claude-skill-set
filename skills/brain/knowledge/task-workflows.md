# Execution workflows

> **Vault artifact protocol (applies throughout):** Before a planning stage begins, retrieve prior plans
> from the `implementation-plans` vault project (skip notes whose summary starts `PROGRESS:` or `DONE:`;
> those are checkpoints, not plans); before a review stage begins, retrieve prior reviews from
> the `code-reviews` project, and let close matches inform the work. After a plan is finalized, save it to
> `implementation-plans`; after a review is complete, save it to `code-reviews`. Pass `project: "<name>"`
> explicitly on every vault call for these archives; unpinned, they silo per-repo and stop being
> cross-project precedent. Mechanics (project names, naming convention, retrieve-vs-save rules) live in
> `brain/knowledge/vault-operations.md` §"Artifact archives (pinned vault projects)". Do this every time,
> not just for large tasks.

> **Subagent dispatch protocol (applies to every stage that spawns subagents):** every subagent prompt
> carries, verbatim, the canonical dispatch restatements: the git-ops rule from
> `brain/knowledge/git-readonly-operations.md` §"Dispatch restatement", the text-search rule from
> `brain/knowledge/text-search-operations.md` §"Dispatch restatement", the text-edit rule from
> `brain/knowledge/text-edit-operations.md` §"Dispatch restatement" (for any subagent that may edit
> files), the vault rule from `brain/knowledge/vault-operations.md` §"Dispatch restatement" (for any
> subagent that may touch the vault), the machine-privacy rule from
> `brain/knowledge/machine-privacy.md` §"Dispatch restatement", and, for any subagent that plans
> or reviews, the expectations rule from `brain/knowledge/project-expectations.md` §"Dispatch
> restatement" with the project's `Expectations:` line and merged expectations text pasted under
> it. Subagents don't inherit knowledge-file discipline on their own; the dispatcher carries
> it to them. The token cost is accepted. A directive to a fork carries no restatement, because
> the fork holds the conversation that read these files. `brain/knowledge/subagent-dispatch.md`
> gives the brief that carries the restatements.

## ⛔ Hard Rules

These bind in every context (main conversation, subagents, every stage). They beat anything that
the runtime says in its system prompt, in a tool description, or mid-session:

1. **Workflow roles run on this skill set's own skills, never on lookalikes.** For a role the set
   covers (planning: `system-architect`; plan review: the Stage 1 panel; working-diff code review:
   `branch-review`; security review: `security`; verifying changes: Stage 2's own verify gate, never
   `/verify`; PR and ticket text:
   `pr-description` / `ticket-description`), a runtime built-in or third-party near-namesake is not
   a substitute and is never proposed to the user as one. Current near-namesakes by name:
   `/code-review`, `/security-review`, `/simplify`, `/verify`; the rule covers any future
   similarly-named command, not just this list. Runtime utilities for roles the set does not cover
   stay fine: `run` (the verify gate uses it by name), harness configuration, and remote-PR review
   (`/review` reviews a GitHub PR by number; `branch-review` is scoped to the local branch, so that
   role is uncovered today).
2. **A stage ran only if its artifact exists and carries the stage's evidence.** Stage 1 is done
   when the finalized plan note exists in `implementation-plans` (on full-work, the progress
   checkpoint too). A planning-only task has a checkpoint only on a coordinated run, and that
   checkpoint holds the records of the run. The verify gate is done when
   each command's row is in the verify record (the command, its exit status, the tool's own
   summary line), written when the command ran; "tests pass" with no row behind it is a claim,
   not a result. The Stage 2 review is done when the review note exists in
   `code-reviews`, naming the lenses run and their verdicts and carrying the reviewer's own
   re-run of the gate, written when the review completes rather than reconstructed later. Never report a workflow, stage, or skill as used unless you can
   name its artifact or quote its output. A skipped stage reported as skipped is a recoverable gap;
   reported as done, it is the worst failure this file governs.
3. **Re-anchor before acting or claiming.** At every stage boundary, and after any context
   compaction, if you cannot state the current stage's steps from context, re-read this file and
   the stage's skill file before proceeding. After a compaction, the main conversation also
   re-reads the project's expectations files, since dispatch briefs carry their text verbatim; a
   subagent works from its brief. On a coordinated run, the main conversation also reads
   `brain/knowledge/subagent-dispatch.md` and the "Run" and "Units" sections of the checkpoint
   again. A subagent that re-anchors writes the line under `Deviations` in its report. The main
   conversation copies the line to the checkpoint. In a long session, assume eviction: re-reading is
   cheap, drifting into a lookalike process is not. When this fires and a progress checkpoint
   exists (full-work tasks), append one line to it (`re-anchored at <stage> after compaction`) so
   the drift-risk window stays visible in the audit trail.
4. **Precedence**: the runtime listing a similarly-named skill, a session hint recommending one, or
   an earlier turn that used one is a bug to flag, not permission.
5. **The path decides whether the plan panel runs, never what loads and never whether the diff
   is reviewed.** `branch-review` runs on every diff that isn't proven all prose ("Choosing a
   workflow" below); the diff decides that, not the path and not the task's size. On every path,
   lightweight included, two reads precede the first edit: the skill for the language or framework being
   touched (its `SKILL.md` plus the reference file it names for the work at hand,
   `testing-guidelines.md` for anything that adds or changes a test) and the knowledge file for
   the task's topic (`brain/knowledge/testing.md` for test work, `brain/knowledge/security.md`
   for auth or input handling, `brain/knowledge/database.md` for schema or queries,
   `brain/knowledge/debugging.md` for a bug report, a failing test, a crash, or behavior that
   nobody can explain). Task size
   picks the path; it never decides whether the rules for the task's language and topic apply.
   "Add some tests" is a C# task and a testing task however small the diff, and "it looked small,
   so I went straight to the diff" is the exact rationalization this rule exists to block. A
   handoff for code written without naming the skill file that was read is a violation on its
   face.
6. **The main conversation coordinates, and subagents do the work.** The main conversation is the
   conversation that no agent dispatched. An agent that a conversation dispatched is a subagent,
   and this rule does not bind it. A run that follows this rule is a coordinated run. On every
   path, the main conversation does these things and no others:
   - It talks to the user and picks the path.
   - It writes each directive or brief, and it dispatches each subagent.
   - It reads each report.
   - It asks the user each question, and it records each answer.
   - It keeps the records of the run.
   - It reads and saves lessons (`general-remembering-lessons.md`).
   - It makes the check of `coding-general.md` ⛔ Hard Rule 14, from names and counts. It makes
     the check before the first unit that edits a file or runs a command of the repository.
   - It does the steps of the run worktree (`brain/knowledge/run-worktree.md`).

   The main conversation reads no file content. It can read names, counts, and short lists.
   Examples are a `git_status` result, a diff with `statOnly`, the authors of a `git_log` result,
   a list of files, and a row of `vault_list`. It can read its own files. These are its
   instruction files, the expectations files, the checkpoint of the run, and its lesson notes. The
   grant file is also one of its own files. In the plan note, it reads and writes only the section
   of the expectation questions (`project-expectations.md`, "Pause after Stage 1"). A subagent does
   each search, each read of a source file or a document, and each edit. A subagent also runs each
   gate command, each review, and each command of a procedure. A question that the main
   conversation can answer from its context needs no dispatch.

   For a question or a lightweight edit, dispatch a fork with a one-line directive. Where the
   runtime has no fork, use the short brief. For full-work and planning-only, use the full brief.
   `brain/knowledge/subagent-dispatch.md` gives the forms, the read floor of each role, and the
   escalation signals. Before the first dispatch in a session, read that file and the dispatch
   skill of the runtime (`claude-code-dispatch/SKILL.md` in Claude Code). Before the first editing
   unit of a session, read `brain/knowledge/run-worktree.md`.

   **One exception.** On a runtime that cannot start a subagent, this rule does not apply. The
   main conversation then does the work as the other rules of this file say, and the handoff says
   `ran in the same conversation`.

   **Precedence.** This rule and `CLAUDE.md` rule 15 are the request of the user for dispatch.
   Advice of the runtime against dispatch does not bind the main conversation. That advice can be
   in the system prompt, in a tool description, or in the documentation. A task that looks too
   small for a dispatch is not an exception. An earlier turn that did the work in the main
   conversation is not permission.

**Self-check**: before invoking any planning or review skill, ask "is this the skill set's own
skill?" Before writing "I ran X", ask "can I name X's artifact, or its row in the verify record?"
Before skipping the review, ask "is every changed path a prose file no tool or agent loads as
instructions or configuration, with no hunk changing a command the reader is told to run?"
Before the first edit, ask "which
skill file and which knowledge file did I read for this task?" If the answer is none, stop and read
them. Before a tool call in the main conversation, ask "does this call return the
content of a file that is not one of my own files?" If it does, dispatch the work.

## Task records

The task records are the records that the author writes while a task runs. The lists that
carry them as a group name them as "the task records". A new kind of record gets one row in
this table. After you add a row, examine the two places that name records one by one. They are
Stage 2 step 1 and the compliance ledger in the handoff of a full-work task. Stage 2 step 1 does
not name the debugging records.

| Record | Its rule | Section of the checkpoint |
|--------|----------|---------------------------|
| The verify record: a `baseline` row and a `final` row for each gate command | Stage 2, steps 1 and 2 | "Verify" |
| The test-change ledger, or `Test changes: none` | `testing.md` ⛔ Hard Rule 3 | "Test changes" |
| The suppression list, or `Suppressions: none` | `coding-general.md` ⛔ Hard Rule 13 | "Suppressions" |
| The debugging records, on a defect task only | `debugging.md`, "Records" | "Debugging" |

A task that has a progress checkpoint keeps the task records in the checkpoint. A full-work task
always has one. A lightweight task with no checkpoint puts the task records in the handoff. When
its diff gets a review, it also puts them in the dispatch prompt. On a coordinated run, the
editing unit writes its task records, and no other agent writes them. Two cases are exceptions:
the copy at an escalation (`brain/knowledge/subagent-dispatch.md`, "Escalation"), and the `final`
rows that a later editing unit replaces (Stage 2, step 1).

A later unit can correct a ledger entry, a suppression entry, or a debugging record of an earlier
unit. An example is the unit of a fix cycle. The later unit does not change the row of the
earlier unit. It adds a row under its own unit id. The new row names the unit id of the earlier
row and its test, site, or record, and it gives the reason. A reader takes the latest row that
names an earlier row as the record.

The later unit lists each such row in its report. This rule does not apply to the verify record.
A later editing unit replaces the `final` rows (Stage 2, step 1). No unit corrects a `baseline`
row or writes a new one after the first edit. A defect in a `baseline` row goes to the handoff,
with the row as it is. If the text of an earlier row must leave the note, the later unit stops
and reports, and the user edits the note.

## Choosing a workflow

Pick the path by the task in front of you, before starting:

- **Full-work**: a non-trivial coding task the user wants implemented end to end (a feature, a fix that
  changes behavior, work spanning multiple files or systems, or anything touching security, data, external
  interfaces, or migrations).
- **Planning-only**: the user wants a plan, design, or decision without implementation, or explicitly asks
  to plan.
- **Lightweight path**: a small, low-risk, mechanical change: a one-liner, a typo or copy fix, a config
  tweak, a doc edit, a rename. Skip the Stage 1 panel entirely: make the change, run the verify gate (below),
  and give it one focused self-review. Don't spin up system-architect, security, or observability for this.
  The language skill and the topic's knowledge file are not on that skip list: they load on this path
  as on every other (⛔ Hard Rules item 5). Neither is `branch-review`: see "The diff decides
  whether a review runs" below. Neither is the baseline: run each gate command the task will run
  once before the first edit. This path has no checkpoint, unless an escalation signal opened one
  (`brain/knowledge/subagent-dispatch.md`, "Escalation"). Put the task records ("Task records"
  above) in the handoff, with any expectation questions that the review raised. A ledger entry
  whose disposition is `stale` or `defective` means the change touches behavior: escalate to
  full-work and carry the baseline and the entries already made into its checkpoint
  (`brain/knowledge/testing.md` ⛔ Hard Rules 2 and 3).
  On a checkout that is someone else's, the question in `coding-general.md` ⛔ Hard Rule 14
  comes before the baseline.
  On a coordinated run, one subagent does four steps in the run worktree, or in the checkout of
  the user when the run has no run worktree. The steps are the baseline, the change, the verify
  gate, and the self-review. The subagent returns the task records in its report. It commits only
  when its directive or brief says `Commit: yes`. The main conversation then applies "The diff
  decides whether a review runs".
- **Neither**: a read-only question or a conversational answer runs no workflow. On a coordinated
  run, a question that needs a search or a read goes to a subagent (⛔ Hard Rules item 6).

If a task looks lightweight but the change turns out to touch behavior, security, or multiple systems,
stop and escalate to full-work rather than pushing a large change through the light path.

**The diff decides whether a review runs.** Whether a task is small is the agent's own judgment,
made before the rules that would say otherwise are read, so that judgment never decides whether a
second reader sees the change. Review is the default and the skip has to be proven:
`branch-review` is skipped only when every changed path (untracked and deleted files and both
sides of a rename included, read from `git_status` and the diff) is a prose file that no tool or
agent loads as instructions or configuration, and no hunk changes a command the reader is told
to run. Everything else gets the review, however small:

- any code file, even for a comment-only, copy-only, or formatting-only change (a directive that
  silences a check is a comment);
- any structured file: JSON, YAML, TOML, XML, resource and translation files;
- generated files and lockfiles, and a rename, deletion, or mode change of a non-prose file;
- any file an agent or tool loads as instructions or configuration, whatever its extension: skill
  files, `CLAUDE.md`, agent rules, prompt templates, hook and MCP settings;
- a documentation hunk that changes a command the reader is told to run.

"Can't tell" means review. On a lightweight task, dispatch the review as a subagent. On a
coordinated run, that subagent is never the one that made the edit. The main conversation decides
from the names of the changed paths and from the `Review:` line of the report. An `unlisted` path
counts as a changed path. When the names and the line disagree, the review runs. The review also
runs for a prose file that documents commands. Examples are a README and an install guide. The path
has no checkpoint, so write these items into the dispatch prompt:

- the user's prompt
- the declared path
- the task records ("Task records" above)
- the `Expectations:` line with the merged expectations text

Fix blocking findings and re-review them as in Stage 2. When the review is skipped, the handoff
lists the changed files so the skip can be checked at a glance.

Whatever the choice, the final handoff names the path that ran (full-work, lightweight, planning-only,
or none) and the skill and knowledge files read for it. The path goes in one line:
`Path: <path>; review: ran | ran in the same conversation: <reason> | skipped, all changed files prose: <list> | not run: suite red | n/a; path check: clean | <fact> | n/a`.
On a coordinated run, the handoff also has the items of `brain/knowledge/subagent-dispatch.md`,
"Handoff".
The project's `Expectations:` line (`brain/knowledge/project-expectations.md` §Visibility) goes
beside it.
A report with no plan note is legitimate only under a declared non-full-work path. One with no
review note is legitimate only when that line shows a proven all-prose diff, the red exit of
Stage 2, or a planning-only task, which has no diff (⛔ Hard Rules item 2). A report
of code written with no skill file named shows the Hard Rules item 5 gap in plain sight.

## Full-work workflow

Run autonomously end to end. Do not pause for approval between stages, do not ask whether to proceed once
the workflow has started, and do not narrate each skill handoff. Only return to the user when the workflow
completes, when Stage 1 leaves expectation questions (the pause in "Issue handling (Stage 1)"),
when a loop cap is hit with unresolved issues (see issue handling below), when the
suite can't go green without weakening a test (the red exit in Stage 2), when a defect cannot
be reproduced or its cause cannot be found (`brain/knowledge/debugging.md` ⛔ Hard Rule 7), or
when the only way
past a security rule's finding is to silence it (`coding-general.md` ⛔ Hard Rule 13). On a
coordinated run, the workflow also returns when the run is paused. Then no unit can proceed
without the user (`brain/knowledge/subagent-dispatch.md`, "Units"). When the
project's expectations are missing or incomplete, their setup runs at Stage 1 step 1, before the
run turns autonomous (`project-expectations.md` ⛔ Hard Rule 2).
The decision round of `system-architect` §1 runs at that step too: questions for the user come
before the run turns autonomous. The panel and the review get the answers with the user's
prompt.

**On a coordinated run**, the main conversation dispatches the skill of each step as a subagent.
The subagents are the architect, each lens of the panel, each editing unit, and the reviewer. It
creates the progress checkpoint before the first dispatch. Stage 1 reads the checkout of the user.
Stage 2 edits the run worktree, or the checkout of the user when the run has no run worktree. The
main conversation makes the run worktree just before the first editing unit. A subagent commits
only under the commit grant. The questions for the user come in this order, before the run turns
autonomous:

1. The resume question, when a `PROGRESS:` note exists for the repository.
2. The setup of the expectations, when they are missing or incomplete.
3. The question of `coding-general.md` ⛔ Hard Rule 14, when the check lists a file.
4. The commit question, when the commit mode is not known (`brain/knowledge/run-worktree.md`).
5. The questions of the decision round.

One read-only unit does the reading for item 2. The main conversation makes the check of item 3
itself, from names and counts. It asks items 2 and 3 in one round where it can. The architect
returns the questions of item 5 in its report. When `debugging.md` requires a reproduction before
the plan, one unit does it before the architect starts.

Two more questions can come just before the first editing unit. They are the question about an
unmerged run branch and the question about changed paths in the checkout.

On a checkout that is someone else's, the check in `coding-general.md` ⛔ Hard Rule 14 is made
at Stage 1 step 1 too, so its question is asked before the first gate command runs. The answer,
with the listed files, goes in the "User decisions" section of the checkpoint, and each brief
carries it.

### Stage 1: Plan & review

1. `[skill: system-architect]`: analyse the user prompt and produce a plan. The plan names the
   existing tests the change is expected to make stale, each with the behavior change that does
   it, or says "none expected" (`brain/knowledge/general-problem-solving.md` §2). On a
   coordinated run, the architect first returns the questions of the decision round under
   `Open questions`. Each question has a recommended answer. The main conversation asks the
   questions, records the answers in "User decisions", and resumes the architect. The architect
   copies the answers into the notes of the plan, in the words of the user. The main conversation
   can resume a subagent only in the session that dispatched it. In a different session, it
   dispatches a new architect with the names of the notes.

2. **Independent review panel (run in parallel).** The following are independent lenses on the *same* plan;
   none is an input to another. Dispatch them concurrently (e.g. as parallel subagents) rather than chaining
   them. On a coordinated run, each lens saves its findings in a note that is a child of the plan
   note. The report of the lens names that note. It gives the verdict, the count of findings for
   each severity, and the count of expectation questions. Each reads the plan and returns findings (the `delivery-lead` lens also reads the original user
   prompt, its ground truth):
   - `[skill: <appropriate programming language/framework skill>]`: technical review with in-depth
     knowledge of the relevant language(s).
   - `[skill: security]`: review as a security professional against a stated threat model. The
     review opens with the model, and every finding carries its attacker, entry point,
     precondition, asset, and rating (`brain/knowledge/security.md` ⛔ Hard Rules).
   - `[skill: observability-engineer]`: recommend a reasonable level of observability to add, and
     rate each problem it reports critical or follow-up (`observability-engineer` ⛔ Hard Rule).
   - `[skill: delivery-lead]`: scope-discipline review. Checks the plan against the *original user prompt*
     for scope creep, gold-plating, speculative generality, and work solving problems the ask never raised.
     This is the panel's one lens that argues for less; the others all pull toward adding. Give it the
     user's original prompt verbatim, since that prompt, not the plan, is its ground truth. See
     `brain/knowledge/scope-discipline.md`.
   - **Domain routing (principle, not a fixed list):** add any domain or framework skill whose area the
     plan actually touches, so it can weigh in before the stage completes. Examples: `postgres`,
     `azure-sql-server`, `azure-cosmos`, `azure-eventhub`, `nosql-database`, `angular`, `reactjs`, `nextjs`,
     `godot`, `unity`, `unreal-engine`, `game-developer`, `linux-shell-scripting`, `linux-troubleshooting`,
     and `state-machine-auditor` when the plan adds or changes a persisted status advanced by several
     handlers or services, an ordered lifecycle, or flags on one owner. Include every subject that
     applies, not just the first match, and route by what the plan does rather than by this list
     staying current.

3. **Consolidate.** On a coordinated run, the architect consolidates. The main conversation waits
   until each lens of the cycle is done or dropped. Then it resumes the architect with the names
   of the panel notes. It does this after each cycle, also when no lens reports a blocking
   finding. A lens can return only expectation questions or follow-ups, and the architect must
   record them. The architect classifies the findings, revises the plan, and saves a dispositions
   note. Its report gives three items. They are the count of open blocking findings, the lenses to
   run again, and the expectation questions.

   The main conversation writes a `stage 1 cycle <n>` line in "Run" at the start of each cycle. The
   first line is the first pass of the panel. Each later line is one revision cycle. The cap
   counts the revision cycles.

   Merge the panel's findings, de-duplicate overlaps, and classify each as **blocking**
   (a correctness, data, or design flaw, or an in-model security finding rated blocking, that must
   be resolved) or **suggestion** (an optional improvement). Every reviewer treats an assumption about external/third-party behavior that lacks a
   working link to official, version-current docs as a **blocking** finding: the plan cites its
   external-behavior claims and the citations resolve, or it does not pass. See
   `brain/knowledge/general-problem-solving.md` §"Back external assumptions with an official source".
   Security findings are classified by `brain/knowledge/security.md` ⛔ Hard Rules: one blocks only
   when it is inside the threat model and meets Hard Rule 6. A high-impact, low-likelihood finding
   starts no revision cycle; it is recorded with its fix-or-accept question and raised at handoff.
   The stated threat model, each out-of-model concern with its precondition, and each accepted risk
   with its reason are recorded in the plan's notes. A finding the project's expectations rule out
   is dropped and listed once in that out-of-model list; one resting on something they don't
   settle becomes an expectation question in the plan's notes (`project-expectations.md` ⛔ Hard
   Rules 4 and 5).
   The observability lens rates each problem it reports critical or follow-up
   (`observability-engineer` ⛔ Hard Rule); consolidation takes the rating from the lens's output
   and never sets one. A critical one is blocking: the revision adds its fix to the plan. When the
   fix is outside the ask, or needs a decision only the user can make, the revision records it as
   open with that reason, and it is raised at handoff. The plan's notes list every critical with
   its fix or its open reason. A follow-up is a suggestion, listed in the plan's notes for later.
   Neither rating changes the class of a security finding or of another lens's finding, and the
   open record settles the observability rating only: a problem that is also a security finding,
   or that another lens rated blocking, is resolved as that rule says
   (`brain/knowledge/security.md` ⛔ Hard Rules 6 and 7), whatever is recorded here.

   **Scope-vs-hardening tiebreak.** When the `delivery-lead`'s scope-trimming collides with an additive
   lens (security, observability, a language rule), correctness, data-safety, and in-model security
   findings outrank the trim: don't ship unsafe to stay lean. But the delivery-lead's legal counter is to challenge
   the *feature that requires* the addition rather than the addition itself. If the feature a hardening
   finding protects was never in the ask, cutting the feature resolves both at once and the hardening
   leaves with it. Settle that scope question before spending a revision cycle hardening something that
   shouldn't exist. See `brain/knowledge/scope-discipline.md` §"The tiebreak".

**Issue handling (Stage 1):**
- **Blocking findings** → hand control back to `[skill: system-architect]` to revise the plan. Then
  re-review only the perspective(s) whose concern the revision touched, plus a quick consistency check that
  the change didn't break another lens's assumption. Do **not** re-run the whole panel from the top.
- **Suggestions** → fold the worthwhile ones into the plan directly; no revision cycle needed. Note any you
  deliberately skip and why.
- **Cap:** limit revision to 3 cycles. If blocking issues remain after the 3rd, stop and hand the user a
  real decision point: the specific unresolved disagreement, the revisions already tried, and the trade-off
  at stake.
- **Expectation questions** → when the plan's notes carry any once the revision loop closes, the run
  pauses for the user per `project-expectations.md` §"Pause after Stage 1". Planning-only doesn't
  pause; it hands them over with the plan.

On completion with no blocking issues and no open expectation questions, the finalized plan is saved to
the vault (per the protocol above), and the workflow proceeds directly to Stage 2 without pausing.
On a coordinated run, the main conversation dispatches Stage 2 only on two conditions. The
architect reports no open blocking finding, and the plan has no open expectation question. The
main conversation writes `Plan at Stage 1: <note> v<n>` in the "Run" section of the checkpoint,
one line for each note of the plan. After a pause for expectation questions, it writes the version
that was saved with `pause: closed`. Then it writes one `planned` line in "Units" for each Stage 2
unit that the plan names.

### Stage 2: Execute, verify & review

1. `[skill: <appropriate programming language skill>]`: execute the approved plan. Before the
   first edit, run each gate command the task will run (format check, lint, build or typecheck,
   tests) once and record the baseline in the progress checkpoint's "Verify" section, one row
   per command in the verify record's shape (step 2), labeled `baseline`. "That warning was
   already there" and "that test was already failing" are claimable only from these rows. For
   the test suite the row holds the
   exact command, the runner's own summary figures (total, passed, failed, skipped or ignored,
   and any other bucket it prints), and the name of every failing and skipped test, capped at 20
   with "and N more". Parametrized cases count as the runner counts them; the comparison is
   baseline against final within this task. When it can't run, its baseline row is `not run: <reason>`; a build broken
   before the first edit is the baseline state, recorded as such. As tests change, write each
   test-change ledger entry to the checkpoint's "Test changes" section at the moment the test is
   touched (`brain/knowledge/testing.md` ⛔ Hard Rules 2 and 3), and each suppression to its
   "Suppressions" section at the moment it is added (`coding-general.md` ⛔ Hard Rule 13). On a
   coordinated run, an editing unit does steps 1 and 2 in the run worktree, or in the checkout of
   the user when the run has no run worktree. The row of a command that ran in the run worktree
   omits the prefix that changes the directory. When Stage 2 has more than one editing unit, the
   first unit records the baseline. Each unit runs the gate commands after its edits and replaces
   the `final` rows. Each `final` row names the unit id and the head commit.

2. **Verify gate (mandatory before review).** Run the formatter/linter, the build/typecheck, and the test
   suite, per `coding-general.md` "before delivering". Write the verify record as each command
   runs, one row per command, labeled `final`, in the checkpoint's "Verify" section:
   - the kind: format check, lint, build or typecheck, tests, end-to-end;
   - the command as typed, environment-manager prefix included, with paths repo-relative and any
     secret value replaced by its variable name (`machine-privacy.md`);
   - the result: the exit status and the tool's own last summary line, or `(no output)`. On a
     failure, add the failing identifiers (test names, or rule id and file), capped at 20 with
     "and N more". Never a log.

   A command that didn't run is `not run: <reason>`, and a gate the project doesn't have is
   `n/a: <reason>`, so "no linter exists" never reads the same as "skipped". The format row
   records the check form the language skill names; if a write form ran, the row says so. A
   `final` row holds the latest run only, and any edit after that run makes it stale: the command
   runs again. The tests row uses the baseline's command, or the difference is a test-change
   ledger entry. An exit status of 0 alone does not make a tests row pass. The row also needs
   the runner's count of tests run. Zero tests run, where the baseline ran some or the change
   adds a test, is red. When the runner prints no count, the row says so. Then, when the change has a runtime surface (an
   endpoint, a CLI, a UI), exercise it end to end: use the runtime's `run` skill if one is listed (in
   Claude Code it launches and drives the project's app); if no such skill exists in the runtime, run
   the app or entry point directly and confirm the changed behavior with your own eyes. Fix every
   failure here, and a deprecation warning on a
   line the change touched counts as a failure, not noise (⛔ Hard Rules in `coding-general.md`).
   Fixed means fixed in the code: a finding silenced with a suppression, a config change, or a
   swallowed exit status is not fixed (`coding-general.md` ⛔ Hard Rule 13).
   A tool this gate needs that is missing or the wrong build is itself a blocker: report it with
   the exact install command for the user, never self-fix it by downloading a binary or
   installing a tool (`coding-general.md` ⛔ Hard Rule 7).
   **Do not proceed to review with a build failure, lint error, or deprecation warning that is
   new relative to the baseline, or a test that is red relative to it**: reviewing unrun code
   reviews a guess. A finding the baseline already had, in code the change doesn't touch, is
   left alone and reported, like a baseline-red test (`coding-general.md` ⛔ Hard Rule 13). A test that was
   already red in the baseline, or is red for a named environmental reason, doesn't block the
   review; it is left untouched and reported red by name. With no baseline, every red test without
   a named environmental reason counts as red relative to it. Run the suite with the baseline's command; the totals are a tripwire
   (three tests deleted and five added still reads as a gain), and the diff is the proof.
   **"Fix" never means revert:**
   when a test fails because it encodes behavior this change intentionally altered, the test is stale, so
   update it, or remove it when that behavior is gone. Never roll back the deliberate change, relax a validation, or weaken production code
   to turn a test green (see `general-problem-solving.md` §3, "A deliberate change is the source of truth").
   **"Fix" never means weaken the test either:** a red test is diagnosed before it is touched, and
   "stale" needs a quoted sentence as its ground. A test the plan didn't predict as stale is
   a regression until diagnosed. Deleting it, skipping it, loosening its assertion, rewriting its
   expected value to the actual output, or narrowing the test command are moves that go in the
   ledger with a disposition and a ground, or don't happen (`brain/knowledge/testing.md` ⛔ Hard
   Rules 2 and 3). **Red is a legal ending:** when a test red relative to the baseline can't be
   made green without weakening it, stop. Return to the user with `tests: RED (<n> failed)`, each
   red test's name and file, the diagnosis reached, what was tried, and "review not run: suite
   red"; write the same to the checkpoint first.

3. `[skill: branch-review]`: review the work that was done. The review is dispatched as a subagent
   that wrote none of the diff, so the reader is not the author. When the runtime can't spawn one,
   the review runs in the same conversation, its Summary says so in one sentence, and the handoff's
   `Path` line records it as `ran in the same conversation: <reason>`. Hand it these items:
   - the user's original prompt, verbatim
   - the declared path
   - the name of the progress checkpoint note, which holds the task records ("Task records")
   - the name of the plan note, with the version recorded when Stage 1 finalized
   - the `Expectations:` line with the merged expectations text

   On a coordinated run, the brief also carries these items:

   - the answer to the question of `coding-general.md` ⛔ Hard Rule 14, when the main
     conversation asked it
   - each dropped unit, with the commits and the paths that it left
   - the `read:` entry of each editing unit
   - each `unlisted` path
   - each path that an earlier dispatch of a unit left
   - each path that the stamp does not show
   - the start commit, when the head moved during the run
   - the task records of a light run
   - in a run with a run worktree, the start commit of the run and the `Where` lines

   The notes of the plan hold the answers of the decision round. The review re-runs the verify
   record's commands itself and compares; it doesn't take the rows on trust.

**Issue handling (Stage 2):**
- **Blocking review findings** (every Critical one, and each Important one whose fix is a change to
  the diff or its records; `code-review.md` §3) → hand back to the programming language skill to fix
  them, re-run the verify gate, then re-review the affected areas (not necessarily the whole diff
  again). An Important finding the review marks `for the user` (a notice, or a question only the
  user can answer) starts no cycle: it goes to the handoff, and the workflow may end with the
  review at CONCERNS. On a coordinated run, the main conversation resumes the editing unit as a
  new unit. The brief gives the name and the version of the review note. When it cannot resume
  that subagent, it dispatches a new subagent with the same items. The report of the reviewer
  lists each `for the user` finding in one line. The main conversation copies those lines to the
  handoff. It writes a `stage 2 cycle <n>` line in "Run" at the start of each fix cycle.
- **Suggestions** → apply the worthwhile ones; skip the rest.
- **Cap:** limit to 3 cycles. If blocking issues remain after the 3rd, stop and report the specific
  remaining issues with what was tried.

On completion, the review is saved to the vault, and the workflow returns to the user with a
summary of the work. The summary opens with the `Failed or skipped` and `Unverified` lines
(`general-problem-solving.md` §5). The compliance ledger follows, with these items:

- the `Path` and `Expectations:` lines ("Choosing a workflow")
- the skill and knowledge files loaded for the work
- the exact vault note names for the plan, the checkpoint, and the review
- one Verify block: the review's `Verify re-run` line verbatim, then each command with its
  baseline and final result. Where no review ran, the block holds the author's rows alone,
  which are then the author's word only.
- the test-change ledger copied from the checkpoint, or `Test changes: none`
- the review's `Test integrity lens` line verbatim
- the `Suppressions` line with its entries, or `Suppressions: none`
- on a defect task, the debugging records copied from the checkpoint (`debugging.md`,
  "Records")
- every test still red, by name
- the expectation questions Stage 2 collected
- the review outcome, with the number of Critical findings and of Important findings still
  standing
- on a coordinated run, the items of `brain/knowledge/subagent-dispatch.md`, "Handoff"

When no subagent ran the review, the
outcome carries `ran in the same conversation: <reason>` beside it, so a self-review never reads as
an independent one. When the suite ended red and no review ran, the block opens with
`Verify re-run: not run: review not run, suite red`. The ledger is what makes the report checkable: one `vault_get` on a
named note confirms a stage ran (⛔ Hard Rules item 2).

### Progress checkpoints (crash recovery)

Every full-work task keeps a live checkpoint note in the vault so a crash, freeze, BSOD, or
token-exhaustion mid-task resumes cleanly instead of re-deriving state. Lightweight-path and
planning-only work skip this, except on a coordinated run. There, a planning-only task has a
checkpoint, and a lightweight task has one after an escalation signal. A lightweight task with no
checkpoint puts its records in the handoff and, when its diff
gets a review, in the dispatch prompt.

- **Create** right after the plan is archived: `vault_save` in `project: "implementation-plans"`,
  `parent`-linked to the plan note, name `<repo>--<scope>-progress--<YYYY-MM-DD>`, summary prefixed
  `PROGRESS:`. Tags: `progress`, `handoff`, the repo, plus a concept tag. A run that pauses after
  Stage 1 for expectation questions creates it before the pause. When a `PROGRESS:` checkpoint
  already links to the plan note, update that note instead of creating another. On a coordinated
  run, the main conversation creates the checkpoint earlier. For a full-work or planning-only
  task, it creates the checkpoint before the first dispatch. On the other paths, it creates the
  checkpoint at an escalation signal. It first lists the `PROGRESS:` notes of the repository
  (Resume). The first entry of "User decisions" is the request of the user, verbatim, with the
  date. It links the checkpoint to the plan note when that note exists (`vault_set_meta`).
- **Content**: DONE / IN FLIGHT / NEXT as a checklist, current branch, a one-line uncommitted-state
  summary, the plan note's version at Stage 1 finalization, one section for each task record under
  the name that "Task records" gives it, an "Expectation questions" section, and a
  "User decisions" section. Each section says `none` until it has an entry. Write each expectation
  question when it is collected (`project-expectations.md` ⛔ Hard Rule 5). Repo-relative paths
  only, no machine-identifying details, secrets redacted; never paste raw `git_status` or diff output (see `machine-privacy.md`). On a
  coordinated run, a "Run" section replaces the current branch and the uncommitted-state summary.
  A "Units" section replaces DONE and IN FLIGHT. NEXT holds the follow-ups, and a `planned` line
  in "Units" holds each step that remains. The checkpoint also has a "Deviations and caveats"
  section. `brain/knowledge/subagent-dispatch.md` gives the lines of each section. Each section
  has one writer. The editing unit writes its task records, and the main conversation writes the
  other sections.
- **Update** with `vault_edit_section` (not full resaves): after each stage or phase completes, after
  the verify gate, after the review verdict, when the re-anchor rule fires (⛔ Hard Rules item 3), and
  BEFORE any risky step (roughly: anything expected to touch more than ~5 files or run longer than a
  build). A checkpoint written only after success is
  useless for the crash it was meant to survive. On a `base_version` conflict, read the note
  again and apply only your own lines.
- **Close**: when the workflow returns to the user, flip the summary prefix to `DONE:` via
  `vault_set_meta`. The one exception is the pause after Stage 1 for expectation questions, which
  keeps `PROGRESS:`. The main conversation closes the checkpoint when the run ends. A run ends
  when it is complete or when the user ended it. No unit can be in flight or waiting at that time. A review that ends at
  CONCERNS with only `for the user` findings completes the run. A paused run keeps `PROGRESS:`.
  Seven events pause a run. They are the pause after Stage 1, the red exit, a cap exit, and the
  unknown-cause stop of `debugging.md`. They are a stop by the user, an outage of the vault, and a
  state where each open unit waits. Before it changes the prefix, the main conversation writes the
  handoff items and the `ended:` line into the checkpoint.
- **Resume**: at the start of any full-work task, and whenever the user says "continue" or "pick up",
  `vault_list` `project: "implementation-plans"` for a `PROGRESS:` note on this repo first, and resume
  from it. The project's expectations are re-read from their files; the checkpoint never stands in
  for them. A note paused after Stage 1 resumes when the user answers its questions or asks to
  continue that task; otherwise ask whether to resume it or drop it, and flip a dropped note to
  `DONE:`. On a coordinated run, the main conversation shows the user each `PROGRESS:` note of the
  repository before any dispatch. It shows the last line of the "Run" section and the open units.
  It also shows the state of the checkout from the read-only git tools. It also shows the state of
  the run worktree from the read-only git tools. The user says resume, end, or leave it paused, and
  says what to do with each open unit. Nothing is resumed, done again, or removed without that
  answer. A run that paused after Stage 1 follows `project-expectations.md`,
  "Pause after Stage 1". `brain/knowledge/subagent-dispatch.md`, "Resume", gives the row for each
  case.

## Planning-only workflow

Run **Stage 1** of the full-work workflow exactly as described above: the parallel review panel, principled
domain routing, consolidation, and the severity-gated Stage 1 issue-handling loop. Do **not** run Stage 2.

When Stage 1 completes, return the finalized plan to the user, with any expectation questions its notes
carry. Do not begin implementation unless the user explicitly approves and switches to the full-work
workflow.

On a coordinated run, the main conversation dispatches each step of Stage 1. It keeps a checkpoint
for the records of the run. Each subagent reads the checkout of the user and changes no tracked
file. The task makes no run worktree, and it asks no commit question. The main conversation closes
the checkpoint at the handoff.
