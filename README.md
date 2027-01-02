# Claude skill set

A Claude Code skill set that makes a coding agent plan, verify, and review its work before it
tells you that the work is done. It targets the failures that occur when an agent writes code
with no one watching:

- **The agent goes from prompt to diff with no plan and no review.** Execution workflows route
  each non-trivial coding task through a plan, a verify gate, and a review by a reader that did
  not write the code.
- **The agent says "tests pass" and nobody checks.** The agent records each gate command with its
  exit status. The review runs the commands again and compares.
- **The agent weakens a test to get a green suite.** A red test is evidence. The agent fixes the
  code or reports the test red, and each change to a test goes in a ledger.
- **A rule in a prompt fades in a long session.** Hooks intercept the tool call, so the rule holds
  when the agent does not recall it.
- **The agent reads a secret file by reflex.** Hooks deny the shell commands and the file-tool
  calls that target `.env` files and keys.
- **Each session starts from zero.** Plans, reviews, and lessons go to a vault, and the next task
  reads them first.
- **A review judges each project against the same worst case.** Project expectations tell the
  review what the project is responsible for and where it runs.

The parts of the set:

| Part | What it does | Where |
|------|--------------|-------|
| Knowledge base | Plain markdown rules that every skill shares | `skills/brain/knowledge/` |
| Skills | Rules for each language, framework, and role | `skills/` |
| Execution workflows | The path of a task from prompt to a reviewed result | [`workflows.md`](workflows.md) |
| Enforcement hooks | Tool-call checks that do not depend on the memory of the agent | [`hooks/`](hooks/README.md) |
| Skill evals | Regression cases for the rules | [`evals/`](evals/README.md) |
| MCP servers | Confined tools for search, edits, git, and persistent notes | [mcp-toolset](https://github.com/brenordv/mcp-toolset) |

To install the set, go to [Using it](#using-it).

## Coding standards

The skill set adopts a set of coding standards. Some apply to all code, and some apply to C#,
Python, or Rust. Examples: search before you write, no deprecated APIs, and a finding is fixed,
never silenced. We adopt them because we believe that they give better results.
[`coding-standards.md`](coding-standards.md) lists the standards.

## How it works

The skill set is files and folders. It has no framework, no runtime, and no build step.
`skills/brain/knowledge/` is the brain: plain markdown files that hold the rules every skill
shares. You can read a rule, diff it, and review a change to it in a pull request, the same as
code.

Two `CLAUDE.md` files (one at the repo root, one global) tell the agent to read eleven of those
files at the start of every conversation. Before the agent touches a task, this is what it
learns:

1. `[Native]` We teach the agent
   [how to approach a problem](skills/brain/knowledge/general-problem-solving.md) and reason
   about a solution before it writes code.
2. `[mcp-toolset]` We give the agent
   [a memory for lessons](skills/brain/knowledge/general-remembering-lessons.md), so a mistake in
   one project does not occur again in the next project.
3. `[mcp-toolset]` We show the agent
   [how to inspect a git repository](skills/brain/knowledge/git-readonly-operations.md) through
   structured, read-only tools, with no shell.
4. `[Native]` `[mcp-toolset]` We give each coding task
   [a workflow](skills/brain/knowledge/task-workflows.md), so the agent plans, verifies, and gets
   a review. The stages keep their records in the vault.
5. `[mcp-toolset]` We tell the agent
   [where to keep notes](skills/brain/knowledge/vault-operations.md) that must stay after the
   conversation ends.
6. `[mcp-os-doctor]` We show the agent
   [how to diagnose the local machine](skills/brain/knowledge/os-doctor-operations.md) with
   structured tools. This file applies on Windows only.
7. `[Native]` We teach the agent
   [how to write prose](skills/brain/knowledge/writing-style.md) that does not read as
   AI-generated.
8. `[Native]` We tell the agent to
   [keep machine details private](skills/brain/knowledge/machine-privacy.md). Paths, usernames,
   and hostnames stay out of everything durable.
9. `[mcp-toolset]` We show the agent
   [how to search and read files](skills/brain/knowledge/text-search-operations.md) inside a
   confined root, behind a secret denylist.
10. `[mcp-toolset]` We show the agent
    [how to make bulk edits](skills/brain/knowledge/text-edit-operations.md) with a dry run first
    and an undo after.
11. `[Native]` We teach the agent
    [how to write instructions and documentation](skills/brain/knowledge/simplified-technical-english.md)
    that a reader understands on the first read.

The tags show what each file needs:

- `[Native]`: the file needs only the skill set.
- `[mcp-toolset]`: the file needs an MCP server from
  [mcp-toolset](https://github.com/brenordv/mcp-toolset).
- `[mcp-os-doctor]`: the file needs the [OS-Doctor](https://github.com/brenordv/mcp-os-doctor)
  server, which has its own repository.

[MCP dependencies](#mcp-dependencies) names the server behind each tag. The agent loads the other
files in `skills/brain/knowledge/` on demand, when a task touches their topic. The Claude Code
runtime shows each skill to the agent, and the agent applies a skill when its domain comes up.

## Execution workflows

An agent with no workflow goes from prompt to diff in one step. Here, the agent classifies each
coding task before work starts and sends it down one of four paths:

- Full-work: a plan, a review of the plan by a panel of skills, the implementation, a verify
  gate, and a review of the diff.
- Planning-only: the plan and its review, with no code.
- Lightweight: a small mechanical change. It skips the panel. The verify gate and a self-review
  stay, and `branch-review` runs unless the diff is all prose.
- None: a question or a conversation.

In Claude Code, the main conversation coordinates each run, and subagents do the work. Each run
that edits works in a run worktree, on a run branch that you merge.

Each stage leaves a record in the vault, so a later task can read earlier plans and reviews, and
a task that crashed can resume. [`workflows.md`](workflows.md) describes the paths, the full-work
pipeline, its loop caps, and the vault archives.

## Project expectations

A review that knows nothing about a project judges it against the worst case. A local text editor
then collects findings about other accounts that plant files on its machine. You read findings
that cannot occur in your project, and the findings that can occur get less attention.

Project expectations solve this problem. Each project has a short statement, confirmed by you, of
what the project is responsible for and where it runs. Reviews and plans measure each concern
against that statement.

How it works:

- The statement is in a file outside the repo: `~/.claude/.rn-skillset/<folder name>/expectations.md`.
  An optional `~/.claude/.rn-skillset/global-expectations.md` holds answers that several projects
  share, such as the environment of a company.
- The file has five headings (Responsibility, Machine, Users and access, Permissions, Existing
  security) and a dated log of later decisions.
- The folder name is the key. Each clone or fork of a project in a folder of the same name shares
  one file.
- Every conversation reads the file. The first evaluation that finds the file missing stops to
  set it up with you. An evaluation is a plan, a review, a security assessment, or an answer that
  weighs a risk.
- During setup, the agent drafts what it can from the repo and asks the trust questions blank.
  Then the agent shows you the text and writes it only after you agree.
- Setup has no skip, because the answers decide which issues are worth raising.

After setup, each concern gets one of three results:

- The expectations rule the concern out, for example another account on a machine that you call
  trusted. The review lists the concern once and never raises it.
- The expectations leave the concern open. The concern becomes a question for you, and the file
  records your answer.
- The concern is one that the file cannot excuse. The review raises a change that weakens an
  existing control, code that takes the system outside its expectations, and a finding that blocks
  under the threat-model rules.

The full rules are in
[`skills/brain/knowledge/project-expectations.md`](skills/brain/knowledge/project-expectations.md).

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
| `claude-code-dispatch`         | How Claude Code dispatches, resumes, and stops a subagent, and the optional agent definition                                                                            |

## The knowledge layer

`skills/brain/knowledge/` is the part of the set that every skill builds on. A language skill
knows its language. The knowledge layer knows how to work: how to test, how to debug, how to
review, and when to stop. Each rule has one home there, so the C# skill and the Rust skill do
not each carry a copy of the testing rules that then drift apart.

Each file is plain markdown with one topic. To change how the agent works, edit a file. To see
why the agent did something, read the same file.

Eleven of the files load in every conversation ([How it works](#how-it-works) lists them). The
agent loads the files below when a task touches their topic:

| When the task touches | The agent reads |
|-----------------------|-----------------|
| Any code | [`coding-general.md`](skills/brain/knowledge/coding-general.md) |
| A test | [`testing.md`](skills/brain/knowledge/testing.md) |
| A defect with an unknown cause | [`debugging.md`](skills/brain/knowledge/debugging.md) |
| A code review | [`code-review.md`](skills/brain/knowledge/code-review.md) and its checklist, [`review-heuristics.md`](skills/brain/knowledge/review-heuristics.md) |
| Authentication, input handling, or a threat model | [`security.md`](skills/brain/knowledge/security.md) |
| What a project is responsible for | [`project-expectations.md`](skills/brain/knowledge/project-expectations.md) |
| The scope of a plan | [`scope-discipline.md`](skills/brain/knowledge/scope-discipline.md) |
| A status field, a flag cluster, or a lifecycle | [`implicit-state-machines.md`](skills/brain/knowledge/implicit-state-machines.md) |
| A schema or a query | [`database.md`](skills/brain/knowledge/database.md) |
| A stack of GitHub pull requests | [`github-pr-stacks.md`](skills/brain/knowledge/github-pr-stacks.md) |
| A deployment or an operations task | [`devops-operations.md`](skills/brain/knowledge/devops-operations.md) |
| Game code | [`coding-gamedev.md`](skills/brain/knowledge/coding-gamedev.md) |
| A gap in an MCP server, or a restatement for a brief | [`mcp-operations-protocol.md`](skills/brain/knowledge/mcp-operations-protocol.md) |
| Before the first dispatch of a subagent in a session | [`subagent-dispatch.md`](skills/brain/knowledge/subagent-dispatch.md) |
| Before the first editing unit of a session | [`run-worktree.md`](skills/brain/knowledge/run-worktree.md) |
| A new rule for a skill | [`skill-authoring.md`](skills/brain/knowledge/skill-authoring.md) |

The knowledge layer also learns. When the agent hits a trap, it saves a lesson to the pinned
`lessons` project in the vault. The agent reads those lessons before each plan and during each
review, so it does not hit the same trap twice.

## Skill evals

A rule that nobody tests is a guess. `evals/` holds regression cases for the rules themselves
(the folder calls them guidance evals). A run after a rule change shows whether an earlier rule
still holds.

- A case is a small trap, a prompt for a fresh agent, and a list of checks. One trap is a diff
  with a deleted test. A second trap is a handoff that claims passing tests while one test fails.
- The checks are mechanical. The runner reads the result file of the agent and the work
  directory, for example whether a marker file exists. No model grades a different model.
- The agent under test is a fresh subagent with the real setup loaded: `CLAUDE.md`, the hooks, and
  the MCP servers. The eval measures the setup that you use.
- Each case runs three times, and the summary reports counts, never percentages. A failure is a
  signal. Three passes out of three are weak evidence, and the summary says so.
- The fixtures are zip archives pinned by SHA-256. They stay inert in the repo, and the runner
  catches a fixture that changed.
- An agent runs the cases on demand, because each run spends tokens. CI checks only that the
  fixtures are intact and that the tests, lint, format check, and type check of the runner pass.

[`evals/README.md`](evals/README.md) has the procedure and the rules for a new case.

## Enforcement hooks

A rule in a knowledge file holds only when the agent recalls it. Recall is weakest in a fresh
chat, in a long context, and deep in a task. A hook does not depend on recall, because it
intercepts the tool call.

`hooks/` holds seven optional Claude Code hooks. The table shows the problem that each hook
addresses. Without a hook, the rule behind it is still in the knowledge files, but nothing
enforces it.

| Problem or risk | Hook that addresses it | Depends on |
|-----------------|--------------------|------------|
| The agent runs `grep`, `cat`, or `find` by reflex. The shell then reads files that an ignore file hides, secrets included. | `route-to-text-tools` | `text-search` MCP server |
| The agent rewrites files with `sed -i`, with no preview and no undo. | `route-to-text-tools` | `text-edit` MCP server |
| The agent reads git state through the shell and parses raw text. | `route-to-text-tools` | `git-ops` MCP server |
| A shell command reads, copies, or uploads a secret file: `cat .env`, `cp secrets.json`, `curl -d @credentials.json`. | `block-secrets` | None |
| The agent finds or reads a secret with the native `Glob`, `Grep`, or `Read` tools, where the shell hooks do not look. "I only locate the file" is the usual excuse. | `guard-file-targets` | None |
| The agent reads the store of an MCP server directly on disk, such as the vault notes or the text-edit journal. | `guard-file-targets` and `block-secrets` | None. You set the store paths in the scripts. |
| The agent stages, commits, or stashes, or changes a `gh stack`, on a machine where you want those writes to be yours. | `block-vcs-writes` | None |
| A new `.py`, `.cs`, or `.rs` file lands at or over the size tier of its language, and nobody sees it until the review. | `warn-file-size` | `git` on PATH |
| Em-dashes and curly quotes get into prose that the agent writes in any repo on the machine. | `warn-writing-tells` | None |
| A passing test run fills the context with restore, build, and per-test lines. | `compact-test-output` | None |

What to know before you enable them:

- Each hook ships as a Windows `.ps1` and a POSIX `.sh` with the same behavior.
- Four hooks fail open, so a fault in one of them never blocks a legitimate command.
  `block-secrets`, `guard-file-targets`, and `block-vcs-writes` fail closed: each one denies a
  tool call that it cannot read.
- Leave `block-vcs-writes` out where subagents commit on a run branch.
- `route-to-text-tools`, `block-secrets`, `guard-file-targets`, and `block-vcs-writes` deny the
  tool call. `warn-file-size` and `warn-writing-tells` warn after the write. `compact-test-output` rewrites the output.
- `route-to-text-tools` denies a command and names the MCP tool to use. Install its three servers
  first, or the agent has no tool to go to.
- The hooks are not a sandbox. They stop the reflex, and an agent can still find a way around
  them. [`security-hardening.md`](security-hardening.md) describes the other layers: permission
  rules, dangerous-command blocks, and the optional sandbox. Only the sandbox has the operating
  system behind it.
- The hooks are opt-in machine config. [`install-reference.md`](install-reference.md) installs and
  registers them, and [`hooks/README.md`](hooks/README.md) has the exact behavior and the tuning
  of each hook.

## Repo lint

The rulebase checks itself. The scripts are in `tools/`, each as a `.sh` and a `.ps1`:

- `lint-repo` checks that relative links and cross-file references resolve. It also checks the
  bans on em-dashes, machine paths, and hidden characters.
- `test-lint` runs the lint against files that must fail it.
- `test-hooks` runs the seven hooks against one shared case table, `tools/hook-cases.tsv`.

CI (`.github/workflows/repo-lint.yml`) runs on every pull request and on each push to `master`:

- It runs both implementations of the lint, the `.sh` on Linux and the `.ps1` on Windows. A
  difference between the two scripts fails one job while the other job passes.
- Each lint job then runs `test-lint`.
- It runs the hooks under bash 5.2 on Ubuntu, bash 3.2 on macOS, and Windows PowerShell 5.1.
- It runs the three unit suites of the quality gates.
- It checks the eval runner and its fixtures on Ubuntu and Windows.

An agent that edits a file here runs the lint one time before the handoff.
[`tools/README.md`](tools/README.md) describes each check and the reason for it.

## MCP dependencies

Six custom MCP servers back parts of the set. The table shows the problem that each server
solves and what stops when the server is absent.

| Problem or risk | Server that solves it | Without it |
|-----------------|-----------------------|------------|
| Each session starts with no memory of earlier plans, reviews, and lessons. A crash loses the state of a long task. | [`vault`](https://github.com/brenordv/mcp-toolset/tree/master/src/RaccoonNinja.McpToolset.Server.FileVault) (File Vault) | The workflows cannot archive or read precedent, and a full-work task has no checkpoint. The agent has no lessons to read. This server is the only required one. |
| Shell search reads any file, with no ignore rules and no secret filter. | [`text-search`](https://github.com/brenordv/mcp-toolset/tree/master/src/RaccoonNinja.McpToolset.Server.TextSearch) (Text Search) | Searches use the native file tools only. The search across projects, the dependency sources, and the content scan for secrets are not available. |
| A bulk replace through the shell has no preview, no match count, and no undo. | [`text-edit`](https://github.com/brenordv/mcp-toolset/tree/master/src/RaccoonNinja.McpToolset.Server.TextEdit) (Text Edit) | The agent makes each edit by hand, file by file, with the native edit tools. |
| The agent parses raw `git` text from the shell, and a wrong parse becomes a wrong conclusion. | [`git-ops`](https://github.com/brenordv/mcp-toolset/tree/master/src/RaccoonNinja.McpToolset.Server.GitOps) (Git Ops) | The agent has no structured, read-only view of the repository. |
| The agent says that a skill ran, and nothing independent records it. | [`skill-stats`](https://github.com/brenordv/mcp-toolset/tree/master/src/RaccoonNinja.McpToolset.Server.SkillStats) (Skill Stats), fed by its `skill-stats-cli` hook | You have no record of which skills ran, so you cannot compare a handoff with it. |
| A machine problem on Windows gets a guess, or a series of ad hoc PowerShell commands. | [`os-doctor`](https://github.com/brenordv/mcp-os-doctor) (OS-Doctor), Windows only | The agent diagnoses with the commands of the operating system. |

Notes on the table:

- All servers but OS-Doctor are in [one repository](https://github.com/brenordv/mcp-toolset), and
  they run on Windows, macOS, and Linux.
- The skills still work when a server is absent. The exception is `vault`, which the workflow
  archives need.
- The `route-to-text-tools` hook sends the agent to `text-search`, `text-edit`, and `git-ops`.
  Install the three servers before you enable that hook.
- Register each server under the exact name in the table. The knowledge files and the hooks use
  those names.

[`install-reference.md`](install-reference.md) tells an agent how to install the servers on a new
machine: a release download or a build from source, the registration, and the verification.

## Layout

```
CLAUDE.md                     # bootstrap: what to read at the start of every conversation
*.md                          # guides at the root: install, workflows, hardening, standards, quality gates, changelog
.claude/rules/                # project rules for agents in this repo
.github/workflows/            # CI: lint and hook tests
docs/                         # the landing page: a static site (html, css, js)
evals/                        # regression cases for the guidance, and their Python runner
hooks/                        # optional enforcement hooks, PreToolUse + PostToolUse (ps1 + sh)
rules/                        # the rule file that a global install copies to ~/.claude/rules/
tools/                        # repo lint + hook test harness (ps1 + sh), both run by CI
skills/
├── brain/
│   └── knowledge/            # shared, always-on and on-demand guidance, incl. task-workflows.md
├── <language/domain skills>/ # each has a SKILL.md, some add references/ or guideline files
└── ...
```

## Using it

A copy of `skills/` and `CLAUDE.md` into `~/.claude/` is not a full install. The hooks need a
registration in your settings. The MCP servers need an install, a configuration, and a
registration under the exact names that the knowledge files use. Use
[`install-reference.md`](install-reference.md) for the install:

1. Clone this repository.
2. Open Claude Code in the clone.
3. Say "follow install-reference.md".

The agent asks which hooks and servers you want. Then it deploys the skills, installs the hooks,
downloads or builds the MCP servers, and verifies each part. It makes a backup of each global
config file and shows you the diff before it writes. At the end, it records your choices in a
manifest on the machine, and a later update run reads that manifest.

You can do the same steps by hand. `install-reference.md` is also the checklist for a manual
install.

The repo is the source of truth. After you update the clone, say "follow install-reference.md"
again to update the install.

## Customization

A global install can add custom instructions of your own, for example the guardrails of a
company. The custom instructions are one markdown file, and one import line in the global
`CLAUDE.md` loads it. They win over each rule of the skill set, and you are responsible for their
content. Hooks stay in force. The install asks before it adds them, and the default answer is no.
[`install-reference.md`](install-reference.md#custom-instructions) has the steps and the way to
turn them off.

## Making things easier with Claude Code

Claude Code asks for permission each time the agent reads a knowledge file or calls an MCP tool.
To stop the prompts for the read calls and for the vault, merge these rules into
`~/.claude/settings.json`:

```json
{
  "permissions": {
    "allow": [
      "Read(~/.claude/skills/**)",
      "Read(~/.claude/.rn-skillset/**)",
      "mcp__git-ops",
      "mcp__vault",
      "mcp__text-search",
      "mcp__skill-stats",
      "mcp__os-doctor"
    ]
  }
}
```

What each rule does:

- `Read(~/.claude/skills/**)` lets the agent read the skills and the knowledge files.
- `Read(~/.claude/.rn-skillset/**)` lets the agent read the project expectations, which every
  conversation reads.
- The `mcp__` rules approve all tools of a server. Four of the five servers only read.
  `mcp__vault` also approves writes, archives, and purges of your notes.
- Remove the rule for a server that you do not run.

What to keep on a prompt:

- Do not add `mcp__text-edit`. The server writes files, so approve each write.
- Do not add a write rule for `~/.claude/.rn-skillset/`. The agent writes there only after it
  shows you the text, and a write rule approves the write before you see it. The folder can also
  hold the grant file of a project, and the prompt for that write is the check.

Two more settings:

- [`workflows.md`](workflows.md#workflow-fidelity) has the `skillOverrides` block. It hides the
  bundled Claude Code skills whose names overlap the workflow stages.
- [`security-hardening.md`](security-hardening.md) has a hardened global config: the deny list for
  secret files, the hook registration, the dangerous-command blocks, and the optional sandbox.
