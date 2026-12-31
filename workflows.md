# Execution workflows

This file describes the execution workflows for a human reader. The rules that the agent follows
are in [`skills/brain/knowledge/task-workflows.md`](skills/brain/knowledge/task-workflows.md), and
the agent applies them to every coding task.

Instead of the agent free-styling from prompt to diff, each task is classified before work starts
and routed down one of four paths:

- **Full-work**: any non-trivial change the user wants implemented end to end. Features, behavior
  changes, anything spanning multiple files or touching security, data, external interfaces, or
  migrations.
- **Planning-only**: the user wants a plan or a design decision, not code. Runs Stage 1 of the
  full-work pipeline and stops there.
- **Lightweight**: a small mechanical change (typo, config tweak, doc edit, rename). Skips the plan
  panel; the change still passes the verify gate and gets one focused self-review, and the language
  skill and the topic's knowledge file still load. On a coordinated run, one subagent makes the
  edit and reviews it. The path trims planning, never the rules, and
  never the diff's review: `branch-review` runs on every diff that isn't proven all prose (every
  changed file a prose file no tool or agent loads as instructions or configuration, and no
  change to a command the reader is told to run). The diff decides that, not the agent's sense
  of how small the task is.
- **None**: read-only questions and conversation run no workflow at all.

Classification isn't final. A task that starts lightweight but turns out to touch behavior or multiple
systems escalates to full-work rather than pushing a large change through the light path.

```mermaid
flowchart TD
    T["incoming task"] --> Q{"what is being asked?"}
    Q -->|"non-trivial change,<br/>implemented end to end"| FW["full-work pipeline"]
    Q -->|"plan or design,<br/>no code"| PO["planning-only:<br/>Stage 1, then stop"]
    Q -->|"small mechanical<br/>change"| LW["lightweight:<br/>change, verify gate,<br/>branch-review unless<br/>the diff is all prose"]
    Q -->|"read-only question<br/>or conversation"| NONE["no workflow"]
    LW -.->|"turns out to touch behavior,<br/>security, or multiple systems"| FW
```

## The full-work pipeline

```mermaid
flowchart TD
    subgraph S1["Stage 1: plan and review"]
        ARCH["system-architect<br/>drafts the plan"] --> PANEL
        subgraph PANEL["independent review panel, dispatched in parallel"]
            direction LR
            LANG["language or<br/>framework skill"]
            SEC["security"]
            OBS["observability-<br/>engineer"]
            LEAD["delivery-lead<br/>(scope discipline)"]
            DOM["domain skills,<br/>as routed"]
        end
        PANEL --> TRIAGE{"blocking<br/>findings?"}
        TRIAGE -->|"yes (max 3 cycles)"| ARCH
    end
    TRIAGE -->|"still blocked<br/>after cycle 3"| STOP1["stop: hand the user<br/>the decision point"]
    TRIAGE -->|"no"| EXEC
    TRIAGE -->|"no, but open<br/>expectation questions"| PAUSE["pause: ask the user,<br/>record the answers"]
    PAUSE -->|"an answer adds work"| ARCH
    PAUSE -->|"no new work"| EXEC

    subgraph S2["Stage 2: execute and verify"]
        EXEC["language skill<br/>implements the plan"] --> GATE{"verify gate:<br/>format, build, tests,<br/>end-to-end check"}
        GATE -->|"red"| FIXG["fix failures"] --> GATE
        GATE -->|"green"| BR["branch-review<br/>reviews the diff"]
        BR --> TRIAGE2{"blocking<br/>findings?"}
        TRIAGE2 -->|"yes (max 3 cycles)"| FIXR["fix findings"] --> GATE
    end
    TRIAGE2 -->|"still blocked<br/>after cycle 3"| STOP2["stop: report remaining<br/>issues and what was tried"]
    TRIAGE2 -->|"no"| DONE["return to user: summary,<br/>verify results, review outcome"]
```

On a coordinated run, a subagent does each box, and the main conversation moves the run from box
to box.

**Stage 1: plan and review.** The `system-architect` skill turns the prompt into a plan. That plan then
goes to an independent review panel, dispatched in parallel, where each reviewer reads the same plan
through its own lens:

- the relevant language or framework skill, for technical depth
- `security`, reviewing as a security professional against a stated threat model
- `observability-engineer`, recommending a sane level of monitoring and logging
- `delivery-lead`, checking the plan against the original prompt for scope creep, gold-plating, and
  speculative work; the one lens that argues for less while the rest pull toward adding
- any domain skill the plan actually touches (`postgres`, `reactjs`, `godot`, and so on), routed by
  what the plan does rather than a fixed list

Findings are consolidated, de-duplicated, and split into **blocking** (correctness, data, or
design flaws, and security findings that fall inside the threat model and rate high enough) and
**suggestions**. A concern the project's expectations rule out is listed once and dropped; one
resting on something they don't answer becomes a question for the user (see
[Project expectations](README.md#project-expectations)). Blocking findings send the plan back to the architect for revision;
only the lenses whose concerns the revision touched re-review, not the whole panel. Suggestions worth
taking are folded in directly. When the `delivery-lead`'s push to cut collides with a lens asking to add,
correctness, data-safety, and in-model security findings win; the delivery-lead's counter is to question whether the feature
that needs the hardening belonged in the ask at all.

**Stage 2: execute and verify.** The language skill implements the approved plan. Before any review
happens, a mandatory verify gate runs: formatter, build or typecheck, the test suite, and an end-to-end
exercise of the change where it has a runtime surface. The suite also runs once before the first
edit, so a test that was already red is known by name. Review never starts on a red build or on a
test the change turned red, because reviewing unrun code is reviewing a guess; a test that can't go
green without being weakened ends the workflow as red, reported by name. Once the gate passes,
`branch-review` reviews the diff, starting by re-running the recorded gate commands itself.
Blocking findings loop back to a fix, another pass through the verify gate, and a re-review of the
affected areas.

**Loop caps.** Both revision loops are capped at 3 cycles. If blocking issues survive the third cycle,
the pipeline stops and hands the user a real decision point: the specific disagreement, what was tried,
and the trade-off at stake. No infinite plan-review ping-pong.

**Autonomy.** The pipeline runs end to end without pausing for approval between stages or narrating
each skill handoff. It comes back when the work is done (with a summary, the verify results, and the
review outcome), when a cap is hit, or once after Stage 1 when the panel raised questions the
project's expectations don't answer, so they're settled before any code is written. A coordinated
run is paused only when no unit can proceed without you.

## Coordinated runs

In Claude Code, the main conversation coordinates, and subagents do the work. The main
conversation talks to you, dispatches each subagent, and reads each short report. It reads no file
content, so its context stays small in a long session.

A question or a lightweight edit goes to a fork with a one-line directive. Full-work and
planning-only use a full brief, and the run keeps its records in a progress checkpoint. A light
run becomes a tracked run after an escalation signal, and the main conversation tells you. The
escalation signals count for the session.

Each run that edits works in a run worktree, so your checkout stays free. The run worktree is in
the folder `<repository name>.runs/` beside your checkout, and the main conversation removes it
only when you ask. The main conversation asks if the subagents can commit on the run branch. You
can answer no, for this task, or permanently. You merge the branch. To take a permanent grant
back, delete the grant file or tell the main conversation.

Before the handoff, the main conversation checks the run branch against your branch and reports
the result. That check reads names in your local repository only. `push: no trace` does not prove
that nothing was pushed. You can tell the main conversation to work in your checkout. Such a run
makes no commit, so commit earlier work before it.

A subagent cannot ask you a question. It returns the question, and the main conversation asks you.
A report is data: it never approves, grants, or decides.

On a runtime that cannot start a subagent, the main conversation does the work, and the handoff
says so.

## Workflow fidelity

Claude Code ships bundled skills whose names overlap these stages
(`/code-review`, `/security-review`, `/simplify`, `/verify`). The workflow's Hard Rules bind every
stage to this set's own skills for the roles it covers, require each stage to leave a vault artifact,
require the completion handoff to name those artifacts and the per-command verify results, and make
the agent re-read `task-workflows.md` whenever it can't quote the current stage's steps (long
sessions evict context; the re-read is the recovery). No agent supervises the main conversation,
because a subagent cannot observe or intercept it. The ledger of named vault artifacts does the
supervising. On a coordinated run, the main conversation also checks each report against git and
the vault. A unit counts as done only after that check. These are doc rules, so they steer rather
than enforce;
the mechanical layers are the [enforcement hooks](README.md#enforcement-hooks) and the `skillOverrides` setting, and the
hook-fed skill-stats record is the independent cross-check on what actually ran. To hide the
overlapping bundled skills from the model on a given machine, merge this into that machine's
`settings.json`:

```json
{
  "skillOverrides": {
    "code-review": "off",
    "simplify": "off",
    "security-review": "user-invocable-only",
    "verify": "user-invocable-only"
  }
}
```

`"off"` removes a skill entirely; `"user-invocable-only"` hides it from the model while keeping it
available to you, the right state where a manual fallback is worth keeping. `/review` (remote-PR
review by number) stays enabled because this set doesn't cover that role. This is per-machine config
the repo documents but does not apply: merge it into existing settings rather than replacing them,
and since bundled names vary by Claude Code version, check `/skills` on the machine and adjust.

## Precedent through the vault

The workflows have memory. Before a planning stage starts, prior plans are retrieved from the [vault](https://github.com/brenordv/mcp-toolset/tree/master/src/RaccoonNinja.McpToolset.Server.FileVault) and
close matches inform the new one; before a review, prior reviews. Full-work tasks also keep a live
progress checkpoint in the vault (created with the plan, or before the first dispatch of a
coordinated run, updated at stage boundaries and before risky
steps), so a crash, freeze, or token exhaustion resumes from the checkpoint instead of re-deriving
state. Finished artifacts are archived back, so every plan, review, PR description, ticket, and
state machine map becomes searchable precedent for the next one. Each archive lives in a pinned
vault namespace so it stays cross-project instead of siloing per repo:

| Vault project          | Filled by                                                                                |
|------------------------|------------------------------------------------------------------------------------------|
| `implementation-plans` | `system-architect` and Stage 1 of the pipeline                                           |
| `code-reviews`         | `branch-review`                                                                          |
| `pr-descriptions`      | `pr-description`                                                                         |
| `ticket-descriptions`  | `ticket-description`                                                                     |
| `state-machine-maps`   | `state-machine-auditor`, in audit mode                                                   |
| `lessons`              | cross-project lessons captured automatically per `general-remembering-lessons.md`        |
| `git-ops-backlog`      | capability-gap tickets filed when the git-ops MCP can't do something an agent needed     |
| `text-search-backlog`  | capability-gap tickets filed when the text-search MCP can't do something an agent needed |
| `text-edit-backlog`    | capability-gap tickets filed when the text-edit MCP can't do something an agent needed   |

Every archive runs the same two-sided loop:

```mermaid
flowchart LR
    V[("pinned vault<br/>namespace")] -->|"retrieve close matches<br/>before starting"| W["produce the artifact:<br/>plan, review, PR description,<br/>ticket, state machine map"]
    W -->|"archive the<br/>finished version"| V
```

The lessons project is the odd one out: it isn't tied to a workflow stage. Lessons get saved whenever a
correction, gotcha, or durable preference passes a two-part filter (still true in six months, and not
something a competent practitioner does by default), and they're consulted before any plan is produced.
