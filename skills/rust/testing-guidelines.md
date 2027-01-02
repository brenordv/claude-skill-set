# Rust testing guidelines

Framework-specific testing patterns for Rust projects. These complement the general testing principles in `brain/knowledge/testing.md`.

## Unit tests

Place unit tests at the bottom of each source file:

```rust
#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parse_config_valid_toml_returns_config() {
        let input = r#"
            [server]
            port = 8080
        "#;

        let config = parse_config(input).unwrap();

        assert_eq!(config.server.port, 8080);
    }
}
```

## Integration tests

Integration tests exercise the crate through its public API only, the way an external caller would. They live in a top-level `tests/` directory next to `src/`.

- Each file directly under `tests/` compiles as its own separate crate, and cargo lists it separately in the test output. No `#[cfg(test)]` is needed; cargo only builds `tests/` under `cargo test`.
- They reach only your public API. Anything private stays covered by the in-file `#[cfg(test)]` unit tests above.
- Shared helper code goes in `tests/common/mod.rs`, not `tests/common.rs`. The `mod.rs` form tells cargo `common` is a helper module, not a test crate, so it stays out of the test output. Pull it in with `mod common;` and call `common::setup()`.
- Files in subdirectories of `tests/` are not compiled as separate test crates. Only files placed directly in `tests/` become test binaries.
- Integration tests need something to import. A binary-only crate (just `src/main.rs`, no `src/lib.rs`) exposes nothing, so keep the logic in `lib.rs` and let `main.rs` stay a thin shell; both unit and integration tests can then reach it.

Reference: The Rust Programming Language, ch. 11.3 ["Test Organization"](https://doc.rust-lang.org/book/ch11-03-test-organization.html).

### No mirrored test tree

Do not build a separate test project that mirrors `src/`'s folder layout (the C# and pytest convention). It does not fit Rust: unit tests already sit in-file next to the code, and integration tests are organized by the public behavior they exercise, not by the internal module that implements it. Mirroring `src/foo/bar.rs` into `tests/foo/bar.rs` also breaks discovery, since a file inside a `tests/` subdirectory is not compiled as a test crate.

## File-based tests

Use `tempfile::tempdir()` for tests that interact with the filesystem:

```rust
#[test]
fn write_output_creates_file_with_content() {
    let dir = tempfile::tempdir().unwrap();
    let file_path = dir.path().join("output.txt");

    write_output(&file_path, "hello").unwrap();

    let content = std::fs::read_to_string(&file_path).unwrap();
    assert_eq!(content, "hello");
}
```

## Test fixtures

Use helper functions to build test data:

```rust
#[cfg(test)]
mod tests {
    use super::*;

    fn sample_user() -> User {
        User {
            id: 1,
            name: "Alice".to_string(),
            email: "alice@example.com".to_string(),
            active: true,
        }
    }

    #[test]
    fn deactivate_user_sets_active_false() {
        let mut user = sample_user();

        user.deactivate();

        assert!(!user.active);
    }
}
```

## Enum variant assertions

Use `assert!(matches!(...))` for checking enum variants:

```rust
#[test]
fn parse_invalid_input_returns_error() {
    let result = parse_command("invalid gibberish");

    assert!(matches!(result, Err(ParseError::UnknownCommand(_))));
}

#[test]
fn state_after_start_is_running() {
    let mut machine = StateMachine::new();

    machine.start();

    assert!(matches!(machine.state(), State::Running { .. }));
}
```

## Failure paths

Every error arm you add has a test that drives it (`brain/knowledge/testing.md` ⛔ Hard Rule 1,
SKILL.md Hard Rule 6). The fake returns the crate's own error type (an `anyhow` error here; the
`thiserror` type in a published library, asserted with `matches!`), and the test checks both that
the error reached the caller and that the success side effect never happened:

```rust
use std::cell::RefCell;

struct FailingStore;

impl OrderStore for FailingStore {
    fn save(&self, _order: &Order) -> anyhow::Result<()> {
        anyhow::bail!("store unavailable")
    }
}

#[derive(Default)]
struct RecordingPublisher {
    published: RefCell<Vec<OrderEvent>>,
}

impl Publisher for RecordingPublisher {
    fn publish(&self, event: OrderEvent) {
        self.published.borrow_mut().push(event);
    }
}

#[test]
fn complete_order_save_fails_returns_error_and_publishes_nothing() {
    let publisher = RecordingPublisher::default();
    let service = OrderService::new(&FailingStore, &publisher);

    let result = service.complete_order(&sample_order());

    assert!(result.is_err());
    assert!(publisher.published.borrow().is_empty());
}
```

## What to test

- **Happy paths**: the primary use case works correctly
- **Error conditions**: invalid input, missing files, network failures
- **Meaningful boundary values**: empty strings, zero, MAX values where relevant

Do **not** add tests purely for coverage numbers. Every test should validate meaningful behavior.

## Running tests

While iterating, scope the run to the crate you are changing. This run is for your own feedback
and is never the verify record's tests row:

```bash
cargo test -p <crate>
```

Before handoff, run the full suite, unscoped, with the command the baseline used
(`brain/knowledge/task-workflows.md` Stage 2). That is `cargo test`, or `cargo test --workspace`
where the root manifest is also a package and plain `cargo test` would select only that root crate
([cargo test, package selection](https://doc.rust-lang.org/cargo/commands/cargo-test.html)):

```bash
cargo test --workspace
```

Report what the run shows. A red test is fixed in the code or reported red; it is never ignored,
deleted, or loosened to make the run pass (`brain/knowledge/testing.md` ⛔ Hard Rule 2).

## Test-weakening tells

`brain/knowledge/testing.md` ⛔ Hard Rules 2 and 3 govern any change to an existing test, and
`brain/knowledge/review-heuristics.md` §Testing ("Test integrity") lists the moves. In Rust they
look like this, on a line the diff adds or changes:

- `#[ignore]` on a test: it still compiles, and the harness doesn't run it by default.
- `#[should_panic]` added to a test that used to assert a value, or its `expected` string
  removed.
- `--skip <filter>` after `--` on the `cargo test` command; it drops every test whose name
  contains the filter.
- The one-crate command above where the baseline ran the workspace.
- `--cov-threshold` or `--exclude` passed to the quality gate where the baseline had none.
  `--skip-mutants` at handoff is this skill's own documented flow and is no tell.

Each is a ledger entry with a disposition and a ground, or it doesn't happen. Reference: the
test attributes at <https://doc.rust-lang.org/reference/attributes/testing.html> and the harness
flags at <https://doc.rust-lang.org/rustc/tests/index.html>.

## New-code quality gate

`scripts/rust_quality_gate.py` in this skill folder gates the lines a branch adds, diffing the
merge base against the working tree so uncommitted work is checked too. It runs a file-size check
and two tool-backed gates:

- A **file-size phase** grades new and cap-crossing production files against the per-language tiers
  in `brain/knowledge/coding-general.md` §3 (Rust: warn at 700 lines, fail at the 1,500 cap). It
  subtracts the trailing `#[cfg(test)]` module so co-located unit tests never inflate the count,
  keeps test files warn-only, folds in untracked `.rs` files as new, and needs only git and the
  filesystem, so it runs first and reports even where cargo is absent. New files and pre-existing
  files a change pushes to the cap fail; an already-oversized file only warns, with a message to
  route new code into a new module. See `brain/knowledge/coding-general.md` §3 for the tiers and
  the split-don't-refactor policy.
- `cargo llvm-cov` answers quantity: which added lines execute under tests. The script intersects
  its lcov output with the added lines and enforces a threshold, default 80% of new coverable
  lines.
- `cargo mutants --in-diff` answers quality: it mutates only the added code and fails when a
  mutant survives, meaning the code could be broken without any test noticing.

The threshold is a detection signal, and this file's standing rule holds: do not add tests purely
to move the number. A failing gate means "look at what is untested and decide", never "pad until
green". The decision is between writing the missing test and reporting the gap to the user;
lowering `--cov-threshold` or adding an `--exclude` to pass is a weakening move that needs a
ledger entry and a ground (`brain/knowledge/testing.md` ⛔ Hard Rule 3).

The two halves run at different times. While iterating, after each fix, and at handoff, run only
the coverage half (`--skip-mutants`). The mutation half is the last step of a medium or large
change, never part of each round: offer it once, in the final handoff of a full-work task
(`brain/knowledge/task-workflows.md`, "Choosing a workflow") after the review has come back clean,
and don't raise it on a lightweight change unless the user asks. Clean means APPROVED, or CONCERNS
resting only on findings marked for the user. The handoff carries one line beside its Verify
block, `mutation: not run: <reason>` (for the offer, `offered, waiting for the user`); a run after
the user's yes replaces that line with the gate's own result. It runs only on the user's yes and
on committed work. The commit follows `brain/knowledge/coding-general.md` §9: it is the user's
unless they granted it, and it is never made just to satisfy the gate. Then run the gate without
`--skip-mutants`. A surviving mutant is fixed with a test or a code change, which is a new diff:
the verify gate and the review run on it again.

### Install

The script is Python 3, standard library only. The two cargo tools install once per machine:

```bash
cargo +stable install cargo-llvm-cov --locked
cargo install --locked cargo-mutants
```

`--locked` pins each tool's dependency tree, not its version: a CI job rerunning the install still
fetches the current release. Add `--version X.Y.Z` where reproducibility matters.

Both installs are the user's act: when a tool is missing, hand the user these commands instead of
running them yourself (`coding-general.md` ⛔ Hard Rule 7).

### Running the gate

Run it from anywhere inside the target repo; `<skill-set>` is the folder this skill set lives in,
the one holding `skills/`:

```bash
python <skill-set>/skills/rust/scripts/rust_quality_gate.py
```

The base ref defaults to `origin/HEAD`, then `main`, then `master`; `--base <ref>` overrides it.
`--skip-mutants` runs only the coverage gate (the file-size phase always runs), for quick
iteration. `--cov-threshold <pct>` and the repeatable `--exclude <glob>` adjust the coverage policy
(test files and `tests/` paths are excluded by default); `--exclude` also drops a file from the
file-size gate, the escape hatch for a legitimately long generated file. `--lcov-file <path>`
consumes a pre-generated lcov file instead of running
`cargo llvm-cov` itself; that is the escape hatch for projects whose coverage needs a different
producer invocation (feature flags, nextest, and the like).

### Exit codes

| Code | Meaning |
|------|---------|
| 0 | all gates pass |
| 2 | coverage gate failed |
| 3 | mutation gate failed |
| 4 | file-size gate failed (a new or cap-crossing production file hit the 1,500-line cap) |
| 64 | usage error |
| 70 | an underlying tool ran and failed: broken build, red baseline suite, diff mismatch |
| 78 | environment not ready: tool missing, not a git repo, base ref unresolvable |

All phases run and report before the process exits; when several fail the precedence is 2
(coverage) > 3 (mutation) > 4 (file size). Codes 2, 3, and 4 mean the new code is undertested or
oversized; 70 means the build or suite is broken. A CI consumer should keep those remediation
paths separate.

### Runtime and caveats

- Mutation testing runs a build plus a test run per mutant: minutes, not seconds, even scoped to
  the diff. Iterate with `--skip-mutants`; the full gate waits for the user's yes and committed work.
- cargo-mutants enforces a per-mutant timeout. The coverage phase has no equivalent, so a
  deadlocked test suite hangs the coverage run.
- A diff touching only test code produces zero mutants; the script reports that as informational.
- Doctests do not count as coverage: cargo-llvm-cov's `--doctests` flag is nightly-only and the
  gate does not pass it. Code exercised only by doc examples reads as uncovered.
- Untracked files are invisible to `git diff` and so to both gates. The preflight warning names
  them; making them visible takes a git write (a commit, or `git add -N <file>`), which is the
  user's to run, so ask them first.
- In a workspace where a lib crate is tested through another member's integration tests, set
  `test_workspace = true` in the target repo's `.cargo/mutants.toml`. By default each mutant runs
  only the tests of the package being mutated
  ([cargo-mutants workspaces](https://mutants.rs/workspaces.html)), so those cross-crate tests
  would otherwise never get the chance to catch a mutant.
- Child-process output streams to stderr raw and unsanitized, by design; only the script's own
  report on stdout strips control sequences from echoed source lines.
- When the gate exits 2, 3, or 70, the temp directory (diff files, lcov output, mutants output) is retained and its
  path printed. Delete it freely once inspected; CI runners should clean these up between runs.

### Trust boundary

Running the gate builds and runs the target repo's code: build scripts, proc macros, tests, and
repo-local cargo config all execute on your machine. Point it only at a repo you would run
`cargo test` in; for untrusted code, use an isolated environment (the cargo-mutants
[cautions chapter](https://mutants.rs/cautions.html) covers why).

## Key principles

- Keep `#[cfg(test)] mod tests` at the bottom of the file, after all production code
- Always `use super::*` to bring parent module items into test scope
- Prefer `unwrap()` in tests -- panics give clear failure messages
- Use `assert_eq!` for value comparisons (better error messages than `assert!`)
- Use `assert!(matches!(...))` for enum/pattern checks
- Name tests descriptively: `<function>_<scenario>_<expected_behavior>`
