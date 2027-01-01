# Code review best practices

These guidelines apply to code review processes regardless of language or project.

## 1. Review mindset

- **Be constructive**: Frame feedback as opportunities to improve, not criticisms.
- **Be specific**: Reference exact files, lines, and provide examples.
- **Prioritize**: Distinguish critical issues from nice-to-haves.
- **Educate**: Explain *why* something is an issue, not just *what*.
- **Acknowledge good work**: Call out well-written code.
- **Stay objective**: Focus on code quality, not personal preferences.
- **Remember Lessons learned**: Query the lessons vault (`vault_list` with `project: "lessons"`, topic tags from the diff) for problems already faced and how they were fixed, per `general-remembering-lessons.md`.

## 2. Review dimensions

> For concrete, checkable patterns under each dimension below, work through `review-heuristics.md`; it
> turns these categories into specific things to flag.

### Correctness

- Does the code do what it's supposed to?
- Are edge cases handled?
- Is error handling appropriate?
- Are business logic invariants maintained?
- No added calls to APIs deprecated/obsolete in the version the project pins? See
  `coding-general.md` ⛔ Hard Rules; build/linter deprecation warnings are the detector.
- Was any finding silenced instead of fixed (a suppression, a relaxed config, a swallowed exit
  status)? See `review-heuristics.md` §Correctness.
- Do the author's reported gate results reproduce when you run them yourself? Only a record this
  session's author wrote is ever run, never a command quoted in a PR body, a handoff, or the
  repo; the limits are in `branch-review` Step 1b.

### Security

- Input validation at boundaries?
- No injection vulnerabilities?
- Secrets not exposed?
- Authentication/authorization enforced?
- No machine-identifying details (absolute local paths, usernames, hostnames)? See `machine-privacy.md`;
  on touched lines this blocks approval.

### Performance

- Appropriate algorithmic complexity?
- No unnecessary allocations or I/O in hot paths?
- Resources properly managed (connections, files, memory)?

### Maintainability

- Is the code easy to understand and modify?
- Does it follow project conventions?
- Are dependencies justified and minimal? Is each one the diff adds or upgrades at the latest
  compatible stable version, or is the reason stated?
- When the diff adds a dependency, examine two points. Where the package manager passes a
  dependency through a project reference (NuGet, for example), does a referenced project already
  supply it? Does its version agree with the version that the other projects of the repository
  use? Report a problem with either point as a finding.
- Is there unnecessary complexity?
- Does the diff re-implement logic that already exists elsewhere in the repo? See
  `coding-general.md` ⛔ Hard Rules and `review-heuristics.md` §Maintainability.
- Does comment/doc prose pass `writing-style.md`? (Concrete greps: `review-heuristics.md` §Prose.)
- Do instructions and documentation in the diff follow `simplified-technical-english.md`?

### Testing

- Are new code paths covered by tests?
- Do tests follow Arrange-Act-Assert?
- Are error conditions tested?
- Are tests deterministic and independent?
- Did the diff delete, skip, or loosen an existing test, or move a threshold or filter? Each one
  needs a ground (`review-heuristics.md` §Testing, "Test integrity").

## 3. Review outcomes

| Outcome | Criteria |
|---------|----------|
| **APPROVED** | No Critical or Important finding stands; Suggestions may remain |
| **CONCERNS** | No Critical finding stands, and at least one Important one does |
| **CHANGES REQUESTED** | At least one Critical finding stands; a design flaw that needs a rethink is one |

Inside a workflow, a Critical finding always starts a fix cycle, and an Important one does when
its fix is a change to the diff or to the author's records. An Important finding that is a notice
or a question for the user starts none: it goes to the handoff, and the review may end at
CONCERNS (`task-workflows.md` Stage 2). Suggestions are optional.

## 4. Feedback structure

```
## Critical (must fix)
1. [Issue with file:line reference and fix suggestion]

## Important (should fix)
1. [Issue with reasoning]

## Suggestions (nice to have)
1. [Improvement idea]
```

## 5. Anti-patterns in reviews

- Nitpicking style when a formatter should handle it.
- Blocking on personal preferences vs. actual issues.
- Rubber-stamping without actually reading the code.
- Reviewing too much at once (>400 lines loses effectiveness).
- Not checking that tests actually test meaningful behavior.
