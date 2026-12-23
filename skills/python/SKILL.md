---
name: python
description: >-
  Write production-quality Python code following PEP 8, type safety, and
  comprehensive testing standards. Use for any Python coding task including
  new features, refactoring, debugging, or building complete applications.
---

# Python

## Instructions

> **Shared Knowledge**: This skill builds on `brain/knowledge/general-problem-solving.md`, `brain/knowledge/coding-general.md`, and `brain/knowledge/testing.md`. Always apply those principles alongside the language-specific guidance below.
> **Language-Specific Testing**: See `testing-guidelines.md` in this skill folder for framework-specific testing patterns.

### ⛔ Hard Rules: Non-Negotiable

These bind every line of Python you add or modify. They are the ONE exception to "match the
repository's conventions": when the repo itself violates one of them, the rule still wins for the
code you write. Leave existing violations in untouched code alone (never mass-refactor), but nothing
new may break these. Softer conflicts between repo patterns and this skill go to the user per
`brain/knowledge/coding-general.md` §2, "When the repo and the guidelines disagree". Re-read this
list before writing code, and walk it again at handoff (§5).

1. **The toolchain is ruff, ruff format, and mypy, and all of it runs green before handoff.**
   `ruff check`, `ruff format --check`, `mypy`, and `pytest` clean on the code you touched, even in
   a repo configured for black/isort/flake8/pylint (run those too if the repo's CI does; they don't
   replace this gate). Never silence a finding to get there: a `# noqa` or `# type: ignore` is a
   violation, not a fix, unless it names the specific rule code, the finding is wrong for that
   line or sits on a line you touched with a fix that needs code outside the change, the reason
   sits beside it, and it is in the
   handoff's suppression list (`brain/knowledge/coding-general.md` ⛔ Hard Rule 13, which also
   covers config relaxations and the other ways a finding is made to disappear).
2. **Type hints on every function signature you write**, parameters and return type, public or
   private, in modern syntax: `list[str]`, `dict[str, int]`, `X | None`. Never import `List`,
   `Dict`, `Optional`, or `Union` from `typing` for new code unless the project pins a Python
   version that still needs them (below 3.10).
3. **Docstrings on every public module, class, and function** (Google or NumPy style, matching the
   repo's), with `Args:`, `Returns:`, and `Raises:` where they apply. Each describes the unit
   itself, never its callers or the services it travels through
   (`brain/knowledge/coding-general.md` ⛔ Hard Rule 9).
4. **Test files mirror the source package layout under `tests/`; never flatten them to the root.**
   A test for `src/app/services/orders.py` lives at `tests/services/test_orders.py`, and you create
   the folders as you add each file. Scaffolding the suite yourself is not an exception: an empty
   `tests/` directory is exactly where files end up dumped at the root.
5. **Pickle-format model and data files are untrusted code, not data.** `torch.load`,
   `joblib.load`, and fairseq-style checkpoints execute arbitrary code at load time: load only from
   trusted sources, prefer safetensors, and pass `weights_only=True` where the call supports it.
6. **File size: split new code into a new module; never mass-refactor an existing file for size.** A
   `.py` file you create, or a pre-existing one your change grows across 1,500 lines (the hard cap;
   the warn tier starts at 800), goes into a new cohesive module instead of sailing past the cap. The
   per-language tier table is in `brain/knowledge/coding-general.md` §3 (File size). This binds your
   code only: a file already over the cap stays untouched for size; route your addition into a new
   module and name the oversized file in the handoff. Test files (`tests/` trees, `test_*.py`,
   `*_test.py`, `conftest.py`) are warn-only, never a hard failure. The new-code quality gate (§5)
   enforces the cap.
7. **Toolchain commands run through the project's environment manager, never a guessed
   interpreter.** Detect the manager from the lockfile and prefix every tool invocation with its
   runner: `uv run` when `uv.lock` is present (`uv run mypy src/`), `poetry run` for `poetry.lock`,
   `pipenv run` for `Pipfile.lock`. With none of those, use the project venv's interpreter as
   `python -m <tool>`. Never call a tool's entry-point binary out of `.venv/Scripts` or `.venv/bin`
   by path, never fall back to a globally installed copy, and never install into whichever
   environment happens to be active: a missing tool is added through the manager (`uv add --dev`,
   `poetry add --group dev`) or surfaced to the user.
8. **A handled failure never ends on the success path, and every `except` you add has a test that
   drives it.** This is `brain/knowledge/coding-general.md` ⛔ Hard Rule 10 in Python terms: an
   `except` re-raises, raises the repo's error with `raise OrderStoreError(...) from e`, returns a
   documented sentinel, recovers for real, or reports at a boundary (a CLI exits non-zero, a
   request handler returns a generic error response). The swallow shapes are an `except` that logs and
   falls through, `contextlib.suppress` around work whose failure matters, an `__exit__` that
   returns `True`, and a `return`, `break`, or `continue` inside `finally`, which discards the
   in-flight exception ([try statement](https://docs.python.org/3/reference/compound_stmts.html)).
   The shape that regresses is the broad `except` of an SDK's base error that handles the expected
   status and lets the rest fall through (an `except CosmosHttpResponseError` that returns `None`
   on a 404 and only logs the others): end the others with a bare `raise`, or raise the repo's
   error from it. Never a bare `except:` or an `except BaseException` that doesn't re-raise: it
   absorbs cancellation (`asyncio.CancelledError`) along with everything else. The test follows
   `brain/knowledge/testing.md` ⛔ Hard Rule 1 and `testing-guidelines.md` §"Failure paths".
9. **A state type you create is an `Enum` or a `Literal` union, and dispatch you write on one
   ends in `assert_never`.** This is `brain/knowledge/coding-general.md` ⛔ Hard Rule 12 in
   Python terms. A `match` or `if`/`elif` chain you write over a state names every member
   (compare `Enum` members with `is`, `Literal` strings with `==`), and its last branch is
   `case _: assert_never(state)` or `else: assert_never(state)`. mypy (Hard Rule 1) then reports
   any member no branch handles, and the call raises if a value from outside the type reaches it
   at runtime; keep it even where mypy's `exhaustive-match` error code is on, since a `match`
   with no default lets that value fall through. A grouping predicate (`is_terminal`) is a full
   `match`, or an `if`/`elif` chain, ending in `assert_never` too. Import it from `typing` on
   Python 3.11 and later, from `typing_extensions` (4.1.0 or later) below that, declared through
   the environment manager (Hard Rule 7) when the project doesn't already depend on it. A last
   branch that returns, logs, or raises anything else hides the new member from mypy and is the
   shape that regresses. The rule governs dispatch over a state that is already an `Enum` or
   `Literal` union, or one the change creates: an existing `str` status is never converted for
   it (the scope bound in `coding-general.md` ⛔ Hard Rule 12), and an existing dispatch you
   extend that ends in `case _` or a catch-all `else` keeps its form, gets the case, and goes in
   the handoff.

### 1. Code Style & Standards

**PEP 8 Compliance:**
- 4 spaces for indentation (never tabs)
- Maximum line length: 88 characters (the ruff format default)
- Two blank lines between top-level definitions
- Imports: standard library, third-party, local (separated by blank lines; `ruff check` enforces the ordering via its isort rules)

**Naming Conventions:**
- `snake_case` for functions, variables, modules
- `PascalCase` for classes
- `UPPER_CASE` for constants

**Type Hints** (modern syntax; Hard Rule 2):
```python
def process_data(
    items: list[str],
    config: dict[str, int],
    timeout: float | None = None,
) -> dict[str, int | str]:
    """Process items according to configuration."""
    ...
```

**Documentation:**
- Use Google or NumPy style docstrings
- Document all public APIs (classes, functions, modules)
- Include: purpose, parameters (`Args:`), return values (`Returns:`), exceptions (`Raises:`), and an example where useful
- Describe the unit itself; never name who calls it or the services it passes through (Hard Rule 3)

### 2. Implementation Guidelines

**Error Handling:**
```python
# Use specific exceptions
raise ValueError(f"Invalid user_id: {user_id}")

# Add context by wrapping, keeping the original as the cause
try:
    result = risky_operation()
except SpecificError as e:
    raise OperationError(f"Operation failed for user {user_id}") from e

# Bad: the failure is logged and the caller carries on as if the save worked
try:
    container.upsert_item(order)
except CosmosHttpResponseError:
    logger.exception("Saving order %s failed", order["id"])
```

Every `except` ends the way Hard Rule 8 says; logging alone is not an ending.

**Resource Management:**
```python
# Use context managers (built-in, or @contextlib.contextmanager for custom resources)
with open(file_path) as f:
    data = f.read()
```

**Common Utilities:**
If the project has shared utility libraries (retry, logging, caching helpers), prefer them over reimplementing common patterns.

**ML model files:**
Weight files in pickle-based formats (`torch.load`, `joblib.load`, fairseq checkpoints) execute
arbitrary code at load time. Treat them as untrusted code, not data: load only from trusted sources,
prefer safetensors, and pass `weights_only=True` to `torch.load` where the call supports it.

### 3. Performance

**Caching:**
```python
from functools import cache, lru_cache

@cache  # For functions with hashable arguments
def fibonacci(n: int) -> int:
    if n < 2:
        return n
    return fibonacci(n-1) + fibonacci(n-2)

@lru_cache(maxsize=128)  # For size-limited cache
def expensive_computation(param: str) -> dict:
    ...
```

**Efficient Data Structures:**
- Use generators for large datasets: `(x for x in range(1000000))`
- Choose appropriate collections: `set` for membership, `deque` for queues
- Use `collections.defaultdict` and `collections.Counter` where appropriate

**Profiling Critical Code:**
- Profile with `cProfile` + `pstats` (sort by `'cumulative'`) before optimizing.

### 4. Testing

Use **pytest** with the Arrange-Act-Assert structure. Test happy paths, error conditions, and boundary values; aim for >80% coverage on critical modules. Test files mirror the source package layout under a top-level `tests/` directory and are never dumped flat at the `tests/` root, even in a suite you created yourself. See `testing-guidelines.md` in this skill folder for the test layout, fixtures, parametrization, mocking, and coverage detail. The new-code quality gate at `scripts/python_quality_gate.py` checks diff coverage before handoff (run it with `--skip-mutants`); its mutation half is offered once, as the last step of a full-work task, and runs only on the user's yes and on committed work. See `testing-guidelines.md` §"New-code quality gate".

### 5. Quality Validation & Completion Checklist

Run these checks before marking work complete:

- [ ] **Walk the ⛔ Hard Rules block at the top item by item against your diff.** These are the rules that regress; verify them by looking, not by assuming.
- [ ] Every `except` the diff adds ends per Hard Rule 8 and has a test that drives it
- [ ] No lint errors: `ruff check .` (ruff carries the flake8, isort, pylint-style, and bandit-style rule sets)
- [ ] Formatting clean: `ruff format --check .` (run `ruff format .` to fix)
- [ ] Type checking clean: `mypy src/`
- [ ] Tests pass with coverage (>=80% for critical paths): `pytest --cov=src --cov-report=term-missing`. A red test is fixed in the code or reported red, never skipped, deleted, or loosened to tick this box (`brain/knowledge/testing.md` ⛔ Hard Rule 2)
- [ ] Every command above ran through the project's environment manager (`uv run` / `poetry run` / `pipenv run`, or the venv's `python -m`), not a `.venv` binary by path or a global install (Hard Rule 7)
- [ ] Coverage half of the new-code quality gate run where the toolchain is available (`scripts/python_quality_gate.py --skip-mutants` in this skill folder). The mutation half is not part of this checklist: on a full-work task, offer it once in the final handoff; it runs on the user's yes and on committed work (see `testing-guidelines.md` §"New-code quality gate")
- [ ] File-size gate clean: no new or cap-crossing production file hits the 1,500-line cap (warn at 800), and new code goes into a new module rather than growing a file past the cap (Hard Rule 6). The gate reports exit code 4 on a cap crossing and runs on git and the filesystem alone, so it works even where pytest is absent. Ruff has no file- or module-length rule; a greenfield project wanting a related lint signal can enable the function-level PLR0915 (too-many-statements) and C901 (complexity), but neither caps a file.
- [ ] Test files mirror the source package layout under `tests/`, not dumped flat at the root (Hard Rule 4)
- [ ] Documentation complete (docstrings on every public API; Hard Rule 3)
- [ ] Performance profiled if applicable
- [ ] Code reviewed with the `branch-review` skill
- [ ] Summarize the changes to the user, alongside any problems and caveats you can see with the new code.

## When to Use This Skill

- Writing new Python modules, classes, or functions
- Refactoring existing Python code
- Debugging Python applications
- Setting up Python project structure
- Creating API endpoints, CLI tools, or python packages
- Building data processing pipelines
- Implementing algorithms or business logic

## Related Skills

- `branch-review`: For reviewing all changes in the branch before merging
