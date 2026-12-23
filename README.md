# Claude skill set

My personal skill set for Claude Code: a bootstrap file, a shared knowledge base, a catalog of
per-domain skills, and a set of execution workflows that turn the whole thing into a pipeline. The
skills tell the agent how to write good code in each stack; the workflows decide how a task moves
from prompt to a reviewed, verified result. The workflows are the part you won't find in most skill
collections, so they get the longest section below.

## This is opinionated
...but not unreasonable.

I have preferred setups when working with certain programming languages, like Rust, C#, and Python, and to help keep
code quality, and allow for better, fast collaboration with other humans (and machines), I made a few choices. 
While I admit that they fall into "opinionated" territory, they will probably fit a lot of people setups also.

As a high level, here are some examples:

### Coding in general (regardless of the language)
- Search before writing: before adding any helper, mapper, or constant, the agent looks for an existing
  implementation to reuse or extend. Duplicating logic the repo already has counts as a defect, even
  when the new copy works.
- The language skill and the topic's knowledge file load before the first edit, on every workflow
  path. "Add some tests" is a C# task and a testing task however small the diff; task size picks the
  path, never whether the rules apply.
- No deprecated APIs, ever. A deprecation warning on a line the agent touched blocks delivery; it's a
  failure to fix, not noise to scroll past.
- A deliberate change is the source of truth. When it breaks an old test, the test gets updated; the
  agent never reverts the change or relaxes a validation just to go green.
- The tests get the same protection. A red test is diagnosed before it is touched, and "stale"
  needs a sentence the user wrote that changed the behavior. Without one the agent fixes the code
  or reports the test red; it never deletes, skips, or loosens the test. Every change to an
  existing test lands in a ledger in the handoff, and the branch review rebuilds that list from
  the diff with a subagent that didn't write the code.
- "Lint clean, tests pass" is checked, not trusted. The author records each gate command with its
  exit status, and the review re-runs those commands itself and compares; a mismatch blocks.
- A finding is fixed, never silenced. A suppression, a relaxed tool setting, or a swallowed exit
  status needs one of three stated grounds and lands in a list in the handoff.
- Minimal diffs with a contained blast radius: solve what was asked, tighten only the thing being
  tightened, leave the rest alone.
- File size follows per-language tiers. New code that would push a file past the "worth reviewing"
  line (Python 800, C#/Rust 700) goes into a new cohesive module; a diff-scoped gate fails a new or
  cap-crossing file at 1,500 lines, and an already-oversized file is grown into, never mass-refactored
  to satisfy the gate. A PostToolUse hook echoes the same warning the moment an oversized new file lands.
- The mechanism matches the cases at hand. Two known settings behind a condition get an if/else,
  not an accumulator array built for future entries; the test is whether deleting the mechanism and
  writing the cases directly reads shorter and clearer. A guideline naming a mechanism by example
  (`TimeProvider`) doesn't change that: a method that already takes the date as a parameter gets the
  parameter passed, with no clock injected beside it.
- Documentation describes the thing it sits on. A message model's summary says what the message is,
  never which services relay it or who consumes it; that context goes at the code doing the wiring.
- A handled failure never ends on the success path. A catch rethrows, wraps with context, returns a
  failure the caller has to check, recovers for real, or reports at a boundary; outside best-effort
  work and SDK error callbacks, a catch that only logs is a defect. Every catch a change adds gets a test that makes the dependency fail and checks
  that the caller sees it.
- Credentials live in the client's configuration. A static key is a default header set where the
  client is built, never a method parameter or a query string. And when a request gives a reason
  ("for security"), the reason decides which way of doing the step counts as done.
- Git writes are the user's by default. The agent inspects freely through a read-only MCP, and
  stages, commits, or pushes only when the user asks or a workflow they started calls for it.
- Version numbers move only at release time. A project that has never shipped keeps its initial
  version no matter how much lands, so the first release goes out as 1.0.0, not an accumulated
  1.4.9 that no consumer ever saw.
- Installing software is the user's act. A missing or mismatched tool gets reported with the
  exact install command to run; the agent never downloads a release or installer and executes it
  to unblock itself.
- Someone else's branch gets a question first. Before the agent runs a script, hook, or task
  definition on a branch it knows is someone else's, or whose commits past the default branch
  are all another author's, it lists the scripts and agent files those commits changed and asks
  once. A branch that holds a commit of yours, a shared branch you commit on, and the default
  branch are never asked about, and a commit that carries your name counts as yours. A fresh
  branch cut from other people's unmerged work is asked about until your first commit on it.
  Nothing enforces it; it is a rule the agent follows.
- Pushes the agents to follow Clean Code, best practices, SOLID, etc.

### For C#
- Nullable reference types stay disabled in all projects (which should be the default, IMO), and the
  canonical `.editorconfig` turns a stray `?` annotation into a build error.
- One public type per file, even when neighboring files disagree.
- `init` over `set`: properties are immutable after construction unless mutation is a genuine
  requirement of the flow.
- No Moq, no FluentAssertions. Tests assert with native xUnit `Assert` and replace mocks with small
  hand-rolled fakes.
- No AutoMapper.
- Every test body carries `// Arrange`, `// Act`, `// Assert` and no other comment; a test that seems
  to need more commentary is too clever and gets rewritten.
- No "just in case" defaults (`string.Empty`, `?? string.Empty`), and enum members get explicit values
  starting at 1, so a `0` always means "bug: never assigned".
- Test files mirror the source folder structure instead of piling up at the test project root.

### For Python
- Type hints everywhere, and docstrings (Google or NumPy style) on every public API.
- Done means the toolchain passes: `ruff check`, `ruff format`, `mypy`, and `pytest` with coverage,
  all clean before work is called complete.
- Every tool runs through the project's environment manager, detected from the lockfile (`uv run`,
  `poetry run`, `pipenv run`, or the venv's `python -m`), never a `.venv` binary called by path or a
  global install.
- Tests use pytest with Arrange-Act-Assert and mirror the source package layout under `tests/`, never
  dumped flat at the root.
- Pickle-based model weights (`torch.load`, `joblib`) are treated as untrusted code, not data: trusted
  sources only, prefer safetensors, and `weights_only=True` where the call supports it.

### For Rust
- `anyhow` in binaries and internal workspace libs with `.context(...)` attached at every level;
  `thiserror` for library crates published for external consumers. No `eyre`.
- No `unwrap()` or `expect()` outside test code; errors propagate with `?`.
- `tracing` is the logging crate, with structured fields on events, never `log`/`env_logger` or
  `println!` diagnostics.
- Borrow over clone: `&str` instead of `&String`, `&[T]` instead of `&Vec<T>`.
- The type system does the guarding: enums and newtypes make illegal states unrepresentable, and raw
  input is parsed into typed structures at the boundary.
- `rustfmt` and `clippy` run with the repo's defaults, never tweaked, and every warning gets fixed.

## How it works

Two `CLAUDE.md` files (one at the repo root, one global) tell the agent to read a short list of foundational
knowledge files at the start of every conversation:

1. `general-problem-solving.md`: reasoning and planning approach
2. `general-remembering-lessons.md`: the cross-project lessons vault protocol
3. `git-readonly-operations.md`: how to use the read-only git MCP
4. `task-workflows.md`: the execution workflows described below
5. `vault-operations.md`: when and how to use the vault MCP
6. `os-doctor-operations.md`: local machine diagnostics via the os-doctor MCP
7. `writing-style.md`: how to write prose that doesn't read as AI-generated
8. `machine-privacy.md`: keep machine-identifying details (paths, usernames, hostnames) out of anything durable
9. `text-search-operations.md`: read-only file search, reading, and inspection via the text-search MCP
10. `text-edit-operations.md`: bulk text mutation with journaled undo via the text-edit MCP
11. `simplified-technical-english.md`: the Simplified Technical English writing rules for instructions and documentation

Everything else in `skills/brain/knowledge/` is loaded on demand when a task relates to it. Individual
skills are surfaced by the Claude Code runtime and applied when their domain comes up.

## Execution workflows

Defined in `skills/brain/knowledge/task-workflows.md` and applied to every coding task. Instead of the
agent free-styling from prompt to diff, each task is classified before work starts and routed down one
of four paths:

- **Full-work**: any non-trivial change the user wants implemented end to end. Features, behavior
  changes, anything spanning multiple files or touching security, data, external interfaces, or
  migrations.
- **Planning-only**: the user wants a plan or a design decision, not code. Runs Stage 1 of the
  full-work pipeline and stops there.
- **Lightweight**: a small mechanical change (typo, config tweak, doc edit, rename). Skips the plan
  panel; the change still passes the verify gate and gets one focused self-review, and the language
  skill and the topic's knowledge file still load. The path trims planning, never the rules, and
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

### The full-work pipeline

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
resting on something they don't answer becomes a question for the user (see "Project
expectations" below). Blocking findings send the plan back to the architect for revision;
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
project's expectations don't answer, so they're settled before any code is written.

**Workflow fidelity.** Claude Code ships bundled skills whose names overlap these stages
(`/code-review`, `/security-review`, `/simplify`, `/verify`). The workflow's Hard Rules bind every
stage to this set's own skills for the roles it covers, require each stage to leave a vault artifact,
require the completion handoff to name those artifacts and the per-command verify results, and make
the agent re-read `task-workflows.md` whenever it can't quote the current stage's steps (long
sessions evict context; the re-read is the recovery). An orchestrator agent was considered for this
job and declined: a subagent can't observe or intercept the main conversation, so the ledger of named
vault artifacts does the supervising instead. These are doc rules, so they steer rather than enforce;
the mechanical layers are the enforcement hooks (below) and the `skillOverrides` setting, and the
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

### Precedent through the vault

The workflows have memory. Before a planning stage starts, prior plans are retrieved from the [vault](https://github.com/brenordv/mcp-toolset/tree/master/src/RaccoonNinja.McpToolset.Server.FileVault) and
close matches inform the new one; before a review, prior reviews. Full-work tasks also keep a live
progress checkpoint in the vault (created with the plan, updated at stage boundaries and before risky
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

### Project expectations

Without context, a review judges every project against the same worst case, and a local text
editor collects findings about other accounts planting files on its machine. So each project
carries a short statement, confirmed by you, of what it is responsible for and where it runs. It lives outside the
repo at `~/.claude/.rn-skillset/<folder name>/expectations.md`, and an optional
`~/.claude/.rn-skillset/global-expectations.md` holds answers several projects share (a company's
environment, say). It has five headings (Responsibility, Machine, Users and access, Permissions,
Existing security) plus a dated log of later decisions. The folder name is the key, so every clone
or fork of a project in a folder of the same name shares one file.

Every conversation reads the file. The first evaluation that finds it missing (a plan, a review, a
security assessment, or an answer that weighs a risk) stops to set it up with you: the agent drafts
what it can from the repo, asks the trust questions blank, shows the result, and writes it only on
your yes. There is no skip, since the answers decide which issues are worth raising.

Reviews and plans then measure each concern against it. A concern the expectations rule out
(another account on a machine you call trusted, several users in a single-user tool) is listed once
and never raised. One they leave open becomes a question for you, recorded in the file once
answered. Some things are raised whatever the file says: a change that weakens an existing control,
code that takes the system outside its expectations, and a finding that blocks under the
threat-model rules. Full rules in `skills/brain/knowledge/project-expectations.md`.

## Skill catalog

| Skill                          | What it covers                                                                                                                                                          |
|--------------------------------|-------------------------------------------------------------------------------------------------------------------------------------------------------------------------|
| `csharp`                       | Production C#: formatting, naming, async, DI, xUnit; nullable disabled, one public type per file                                                                        |
| `python`                       | Production Python: PEP 8, type safety, testing                                                                                                                          |
| `rust`                         | Idiomatic Rust: `anyhow`-by-default error handling, borrow over clone, clippy-clean                                                                                     |
| `angular`                      | Angular v22: Signals, standalone components, zoneless, SSR/hydration, RxJS                                                                                              |
| `reactjs`                      | React 19+/TypeScript: hooks, component architecture, state, performance, a11y                                                                                           |
| `nextjs`                       | Next.js App Router: Server/Client Components, Server Actions, deployment                                                                                                |
| `game-developer`               | Game design and system architecture, applied before any game code is written                                                                                            |
| `godot`                        | Godot 4.6.1: GDScript/C#, scenes and nodes, physics, shaders, export                                                                                                    |
| `unity`                        | Unity 6.x: C#, ECS/DOTS, URP/HDRP, Netcode for GameObjects                                                                                                              |
| `unreal-engine`                | Unreal 5.7: C++/Blueprints, Nanite, Lumen, GAS, replication                                                                                                             |
| `postgres`                     | PostgreSQL 16+: schema, indexing, query optimization, partitioning, replication                                                                                         |
| `azure-sql-server`             | Azure SQL: T-SQL optimization, security, HA, migrations, IaC                                                                                                            |
| `azure-cosmos`                 | Cosmos DB NoSQL: data modeling, polyglot SDKs (Python/Java/TS/Rust)                                                                                                     |
| `nosql-database`               | NoSQL architecture: document, key-value, wide-column, graph, vector; query-first modeling                                                                               |
| `azure-eventhub`               | Event Hubs: high-throughput streaming, polyglot SDKs                                                                                                                    |
| `linux-shell-scripting`        | Production shell-script templates for Linux administration                                                                                                              |
| `linux-troubleshooting`        | A workflow for diagnosing system, performance, and service issues                                                                                                       |
| `windows-powershell-scripting` | Windows PowerShell 5.1 and 7+: operator and null-handling pitfalls, strict mode, arrays, JSON, encoding                                                                 |
| `observability-engineer`       | Monitoring, logging, tracing; SLI/SLO management; incident response                                                                                                     |
| `system-architect`             | Architecture planning: ADRs, C4 diagrams, roadmaps. Never writes implementation code                                                                                    |
| `security`                     | Security and pentest entry point: SAST, dependency scanning, compliance, threat modeling                                                                                |
| `branch-review`                | Reviews the current branch against main across correctness, security, performance, maintainability, testing; also checks prose style and blocks on machine-detail leaks |
| `delivery-lead`                | Scope-discipline lens on a drafted plan: flags scope creep, gold-plating, speculative work, and problems the ask never raised; the review panel's one voice for less    |
| `state-machine-auditor`        | Finds implicit state machines (status fields, flag clusters, nullable-as-state, call-order lifecycles); checks a diff or plan against every reader and writer of the state it touches, maps machines on request, never edits code |
| `pr-description`               | Generates a PR description in the house format from the diff; retrieves precedent and archives it                                                                       |
| `ticket-description`           | Drafts a ticket title and description from a branch or via Q&A; retrieves precedent and archives it                                                                     |
| `visual-design`                | High-end visual design: premium/Apple-like pages, UIs, and motion, plus preset artifact themes |
| `startup-founder`              | Startup strategy: idea validation, user interviews, product briefs, personas, competitor analysis, MVP scoping, pricing, metrics, go-to-market, launch copy, pitch decks, fundraising |

## The knowledge layer

`skills/brain/knowledge/` holds the shared, language-agnostic guidance every skill builds on. Beyond the
eleven always-on files listed above, it covers general coding conventions, testing, debugging, code review and its
heuristic checklist, GitHub PR stacks (detection, plus layer-by-layer review and PR-description
rules), the shared MCP operations protocol (capability-gap tickets, dispatch restatements),
scope discipline, implicit state machines (detection signals and a flaw catalog), game-dev
coding, databases, DevOps operations, security, project expectations, and how to author skill rules
that stick. These
load on demand when a task touches their topic.

Traps already hit live as lessons in the vault MCP (the pinned `lessons` project described above),
consulted before planning and during reviews so the same trap isn't hit twice.

## Guidance evals

`evals/` holds regression cases for the rules themselves. A case is a small trap (for example a
diff with a deleted test, or a project whose handoff claims passing tests while one fails), a
prompt for a fresh agent, and mechanical checks on what that agent did. The fixtures are zip
archives pinned by SHA-256, so they stay inert in the repo and a changed fixture is caught. An
agent runs them on demand in a normal session, with the real setup loaded, and reports counts per
case. CI checks only that the fixtures are intact and that the runner's own tests, lint, format
check, and type check pass. The
procedure and the rules for adding a case are in `evals/README.md`.

## Enforcement hooks

`hooks/` (at the repo root) holds optional Claude Code hooks that enforce the always-on rules
the knowledge files describe, so they hold even when a reflex fires before the rule is salient (a fresh
chat, a long context, deep in a task). A knowledge rule is a nudge the model can forget mid-task; a
hook intercepts the tool call and does not depend on recall. Seven are included, each shipped as a Windows
`.ps1` and a POSIX `.sh` with identical behavior, each failing open so a fault never blocks a legitimate
command:

- **route-to-text-tools** denies shell commands that read or search files, rewrite files in place, or
  inspect a repo read-only through `git`, and points the agent at the `text-search`, `text-edit`, and
  `git-ops` MCPs instead.
- **block-secrets** hard-blocks shell commands that read, write, or copy secret-looking files (`.env`,
  `secrets.*`, `*.key`, and the like), `tee` and redirection in either direction included.
- **guard-file-targets** hard-blocks native `Glob`/`Grep`/`Read` calls that target a secret-looking
  file, so a secret can't be located or read by stepping around the shell hooks.
- **block-vcs-writes** hard-blocks the plain `git commit`, `add`, and `stash` forms and every
  `gh stack` subcommand except `view`, for a user who wants those blocked whoever asks.
- **warn-file-size** is a `PostToolUse` hook: after a `Write`/`Edit` lands a newly created
  `.py`/`.cs`/`.rs` file at or over its language's "worth reviewing" line tier, it tells the model to
  split new code into a new module, the same policy the quality gates enforce at handoff. It never
  blocks and stays silent for files already tracked in git.
- **warn-writing-tells** is the second `PostToolUse` hook: it warns when the text a `Write`/`Edit`
  just added carries a hard-banned writing tell (an em-dash or a curly quote/apostrophe, per
  `writing-style.md`). The repo lint enforces that ban only inside this repo; the hook extends it to
  prose written anywhere on the machine. It scans only the added text and never blocks.
- **compact-test-output** is the third `PostToolUse` hook, matching the shell tools: it rewrites
  noisy test-runner output (`dotnet test`, `pytest`, `cargo test`, jest, vitest) before the model
  reads it.
  A passing run collapses to its summary line(s); when failure indicators are present only
  positively identified noise is dropped, and an unrecognized line is never dropped, so errors
  survive by construction. The replacement is never larger than the original, and `#keep-output`
  on the command skips it.

They are opt-in machine config, not auto-loaded like the knowledge files: copy the script for your OS
into `~/.claude/hooks/` and register it in your settings, the first four under `hooks.PreToolUse` and
the other three under `hooks.PostToolUse`. They need only a stock interpreter (`powershell.exe` on
Windows; `bash` plus `perl` on macOS/Linux), plus `git` on PATH for `warn-file-size`, nothing to
install. `hooks/README.md` has the per-OS install, the exact block and allow behavior, and tuning.

For setting up a hardened global config from scratch (an MCP allow list and secret deny list, the
enforcement hooks, dangerous-command blocks, the non-functional keys to avoid, and an optional
sandbox), see [`security-hardening.md`](security-hardening.md).

## Repo lint

The rulebase checks itself: `tools/lint-repo.sh` (and its `.ps1` twin) verifies that relative links
and cross-file references resolve, and that the prose obeys its own em-dash and machine-privacy
bans. CI runs both implementations on every PR and on pushes to `master` (`.github/workflows/repo-lint.yml`), the
`.sh` on Linux and the `.ps1` on Windows, so an OS quirk or a drift between the two hand-synced
scripts fails one job while the other passes. Each lint job then runs its lint against files
that must fail it (`tools/test-lint.sh`, `tools/test-lint.ps1`). The same workflow also exercises the hooks
(`tools/test-hooks.sh` under Ubuntu's bash 5.2 and macOS's bash 3.2, `tools/test-hooks.ps1` under
Windows PowerShell 5.1, both against the shared `tools/hook-cases.tsv` case table), runs the
three quality-gate unit suites, and checks the eval runner and its fixtures on Ubuntu and
Windows. Agents run the lint once before handing off, after editing any file here.
[`tools/README.md`](tools/README.md) has the what and the why.

## MCP dependencies

Six custom MCP servers back parts of this set:

1. OS-Doctor: https://github.com/brenordv/mcp-os-doctor
2. File Vault: https://github.com/brenordv/mcp-toolset/tree/master/src/RaccoonNinja.McpToolset.Server.FileVault
3. Git Ops: https://github.com/brenordv/mcp-toolset/tree/master/src/RaccoonNinja.McpToolset.Server.GitOps
4. Text Search: https://github.com/brenordv/mcp-toolset/tree/master/src/RaccoonNinja.McpToolset.Server.TextSearch
5. Text Edit: https://github.com/brenordv/mcp-toolset/tree/master/src/RaccoonNinja.McpToolset.Server.TextEdit
6. Skill Stats: https://github.com/brenordv/mcp-toolset/tree/master/src/RaccoonNinja.McpToolset.Server.SkillStats

> [!NOTE]
> With the exception of OS-Doctor, all other MCP servers live in [a single repo](https://github.com/brenordv/mcp-toolset), and are all cross-platform.


> OS-Doctor is Windows-only and used only on my personal machine. The skills degrade gracefully without
> a given server, but the vault-backed precedent archives above need the File Vault server to do
> anything.

[`install-reference.md`](install-reference.md) covers having an agent install these servers on a
new machine: release download or build from source, registration, and verification.

## Layout

```
CLAUDE.md                     # bootstrap: what to read at the start of every conversation
hooks/                        # optional enforcement hooks, PreToolUse + PostToolUse (ps1 + sh)
tools/                        # repo lint + hook test harness (ps1 + sh), both run by CI
skills/
├── brain/
│   └── knowledge/            # shared, always-on and on-demand guidance, incl. task-workflows.md
├── <language/domain skills>/ # each has a SKILL.md, some add references/ or guideline files
└── ...
```

## Using it

Point Claude Code at this repo (or deploy `skills/` and `CLAUDE.md` into your `~/.claude/` setup). The root
`CLAUDE.md` bootstraps the knowledge base per project; the global one applies everywhere. The repo is the
source of truth; deploying it to the global location is a manual step.

To have an agent do the setup instead, open Claude Code in a fresh clone and say "follow
install-reference.md": [`install-reference.md`](install-reference.md) walks it through deploying the
skills, installing the hooks, fetching or building the MCP servers, and recording the choices in a
machine-local manifest that later update runs read.

## Making things easier with Claude Code

To speed things up, you can allow the agents to read the Knowledge files without asking you for permissions all the time,
by updating the `.claude/settings.json` file:
```json
{
  "permissions": {
    "allow": [
      "Read(~/.claude/skills/brain/**)"
    ]
  }    
}
```

Every conversation also reads the project's expectations file. If reading it asks you each time,
add `"Read(~/.claude/.rn-skillset/**)"` to the same `allow` list. Don't add a write rule for that
folder: the agent writes there only after showing you the text, and leaving writes off the list
keeps them from being pre-approved.