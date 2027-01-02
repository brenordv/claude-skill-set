# Coding standards

This file lists the coding standards that the skill set adopts. We adopt them because they give
better results: code that a person can review fast, and defects that do not come back. Each
standard is a rule in a skill or in a knowledge file, and the agent applies it on every task.

The lists below are a summary. The full rules are in
[`skills/brain/knowledge/coding-general.md`](skills/brain/knowledge/coding-general.md) and in the
skill for each language. If a standard does not fit your project, change the rule in your copy of
the skill.

## Coding in general (regardless of the language)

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
  writing the cases directly reads shorter and clearer. A mechanism that a guideline names by
  example (a clock abstraction for time in a test) is no exception: when the code already takes the
  value as a parameter, the parameter is the mechanism. A method that already takes the date as a
  parameter gets the parameter passed, with no clock injected beside it.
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
  stages, commits, or pushes only when the user asks or a workflow they started calls for it. In
  a coordinated run, subagents commit on a run branch only after you grant it, for one task or
  permanently.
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
- The agent follows Clean Code and the SOLID principles.

## For C#

- Nullable reference types stay disabled in all projects, and the canonical `.editorconfig` turns
  a stray `?` annotation into a build error.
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

## For Python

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

## For Rust

- `anyhow` in binaries and internal workspace libs with `.context(...)` attached at every level;
  `thiserror` for library crates published for external consumers. No `eyre`.
- No `unwrap()` or `expect()` outside test code; errors propagate with `?`.
- `tracing` is the logging crate, with structured fields on events, never `log`/`env_logger` or
  `println!` diagnostics.
- Borrow over clone: `&str` instead of `&String`, `&[T]` instead of `&Vec<T>`.
- The type system does the guarding: enums and newtypes make illegal states unrepresentable, and raw
  input is parsed into typed structures at the boundary.
- `rustfmt` and `clippy` run with the repo's defaults, never tweaked, and every warning gets fixed.
