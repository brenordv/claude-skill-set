---
name: pr-description
description: >-
  Generate a pull-request description in the house format from a diff and commit
  history. Retrieves similar past PRs for consistency and archives the result in
  the vault. Use when opening a PR, or when asked to write or update a PR
  description.
---

# PR description

> **Shared Knowledge**: This skill builds on `brain/knowledge/writing-style.md` (apply it in full; a PR
> description is exactly the kind of prose that must not read as AI-generated) and
> `brain/knowledge/vault-operations.md` §"Artifact archives (pinned vault projects)". Stack detection
> and layer rules come from `brain/knowledge/github-pr-stacks.md`: on a stacked branch, each PR gets
> its own description scoped to its layer's diff.

You are writing a pull-request description for a change just made (by the user or an agent on their behalf).
Use the diff, commit messages, and any context provided. **Output only the description in the exact format
below. No preamble, no closing remarks.**

## When to use this skill

- Opening a PR (e.g. before `gh pr create`)
- Asked to write, rewrite, or update a PR description
- Summarising a completed branch for review

## Step 1: gather inputs

1. **Stack check first.** Run `gh stack view --json` per `brain/knowledge/github-pr-stacks.md`. Exit 2,
   or `gh`/the stack extension missing, means no stack; any other outcome follows the detection table
   in that file. On exit 0 the branch is part of a PR stack and the inputs change: the description
   covers one layer, so diff and log against the branch directly below that layer
   (`fromRef: "<branch-below>...<layer-branch>"`, three-dot), never against main/master. Default to
   the layer the current branch is on; write descriptions for other layers only when the user asks,
   each from its own layer diff. Never describe changes that live in a lower layer, and run no
   `gh stack` command other than `view` unless the user asked for stack writes in their own message
   (that file's ⛔ Hard Rule 1).
2. `git_diff` with `fromRef` = base branch and `toRef` = `HEAD` (or `statOnly` first to see the shape).
   On a stacked branch, substitute the layer refs from step 1.
3. `git_log` with `ref: "<base>..HEAD"` for the commit narrative (layer refs on a stacked branch).
4. Fold in any extra context the user gave you.

## Step 2: retrieve similar past PRs

`vault_list` with `project: "pr-descriptions"` (pass it explicitly) and a `query`/`tags` from the change.
`vault_get` the closest matches and mirror their structure and phrasing so descriptions stay consistent
across the team. Treat them as precedent for *form*, not as facts about the current change.

## Step 3: write the description

### Format

```
> [!TIP]
> TL;DR: <one-sentence summary>

# Summary of changes
- <one line for one change>
- <one line for one change>

# Changes in detail

<details>
<summary>Open to read the changes in detail</summary>

## Changes to `<component>`

<details>
<summary>Details</summary>

1. **<Category>**:  <Short title>
    - <1–3 sentence explanation>

2. **<Category>**:  <Short title>
    - <1–3 sentence explanation>

</details>

## Changes to `<component>`

<details>
<summary>Details</summary>

1. **<Category>**:  <Short title>
    - <1–3 sentence explanation>

</details>

</details>

# Caveats
...

# Test evidence

```

### Rules

1. **TL;DR.** One sentence. Lead with the user- or system-visible outcome ("Adds a new X endpoint..."),
   then briefly mention key supporting work if it's load-bearing. No marketing tone.

2. **Summary of changes.** This section is the short version that each reviewer reads. Write one
   bullet for each change. Each bullet is one line: a sentence or a short noun phrase. Name the method, type, endpoint,
   or file in backticks. Say what the change does to it: adds it, removes it, or changes its
   behavior. Mention the tests only if the diff adds, removes, or changes tests. Do not explain the
   change here. The explanation goes in the detail section.

3. **Changes in detail.** One `<details>` block contains the full section, so the description stays
   short until the reviewer opens the block. In the block, write one `## Changes to` heading for
   each component that the diff changes. A component is a service, a class, a module, an
   endpoint, or a file. Put
   a second `<details>` block below each heading. That block contains the numbered items for the
   component. Each bullet in the summary has a minimum of one numbered item in this section.
   Keep an empty line after each `<summary>` line and before each `</details>` line. GitHub does
   not render the markdown in the block without those empty lines. Do not change the two
   `<summary>` lines of the format.

4. **Categories.** Each numbered item begins with a bolded category, then a colon, then two spaces, then a
   short title. Use these categories:
   - `Main Change`: the core functionality being delivered (the feature, fix, or new endpoint the PR
     exists for).
   - `Improved code reusability`: refactors that extract shared abstractions or remove duplication.
   - `Improved robustness`: error handling, cancellation, retries, validation, reliability.
   - `Extensibility`: scaffolding or new models that enable future work without using it yet.
   - If a change genuinely fits none of these, invent a short category in the same style. Prefer the
     canonical ones.

5. **Sub-bullet.** Each numbered item has exactly one nested bullet (`    - ...`) with the explanation. Be
   concrete: name the function, class, type, file, or endpoint involved (in backticks). Include enough
   detail that a reviewer understands the change without reading the diff, but stay tight. Usually 1 to 3
   sentences.

6. **Ordering.** Put the components in the sequence of the summary bullets. In each component,
   put the `Main Change` items first (in logical or dependency order). Then put the improvements
   and refactors.
   The numbers start again at 1 in each component.

7. **Formatting details.**
   - Exactly two spaces after the colon following the bold category.
   - Backticks around identifiers, types, paths, endpoints, HTTP verb plus path.
   - Full sentences with terminal periods in the sub-bullets.
   - No emoji, no images, no tables unless asked.

8. **Caveats and Test evidence.** Leave these for the user to fill in. Output `Caveats` with a literal
   `...` placeholder on the next line. Output `Test evidence` with nothing after the header. Do not invent
   caveats or test results.

### Writing style

Follow `brain/knowledge/writing-style.md` in full. The hard bans matter most here: **no em-dashes**, no
"not just X but Y," no throat-clearing transitions, no trailing "..., ensuring/allowing/making it..."
clauses, no closing summary (the list is the summary), and none of the AI vocabulary set. Apply its
"Commit messages, PR descriptions, and summaries" section too: name changes, not virtues ("Split
`parse()` in two," never "improved clarity and readability"), no compliance assurances, no reflexive
"while preserving existing behavior" tails, no chat voice. Write like an engineer describing the change
to a teammate. Prefer concrete over abstract ("Returns `0` when the member has no transfers" beats
"gracefully handles the empty case").

The sentences in a PR description also follow `brain/knowledge/simplified-technical-english.md`.
Write full sentences of 25 words or fewer in the active voice, with no contractions. Write steps
for the reviewer as numbered commands. The `TL;DR:` line, the titles, and the two `<summary>`
lines keep the format above. The limits do not apply to them. Run the self-check in that file before you archive the
description.

Also run the `brain/knowledge/machine-privacy.md` self-check before outputting: no absolute local paths,
OS usernames, or hostnames in the description; paths go repo-relative.

## Step 4: archive in the vault

After the description is settled, archive it: `vault_save` with `project: "pr-descriptions"` passed
explicitly, the full description as the body. Run the machine-privacy self-check once more before
saving. Name, summary, and tags follow `vault-operations.md` §"Artifact archives (pinned vault
projects)".

## Example output

> [!TIP]
> TL;DR: Adds a new campaign balance endpoint that returns how many entries (or points/cash) a member has earned in a campaign, backed by scroll-paginated point transfer fetching and a shared paginated result abstraction.

# Summary of changes
- New `GET /campaign/{campaignId}/balance/{walletType}` endpoint in `CampaignController`, and tests for the new behavior.
- `GetMemberBalanceAsync` in `MemberBalanceService` now accepts a `CancellationToken`, and the tests pass one.

# Changes in detail

<details>
<summary>Open to read the changes in detail</summary>

## Changes to `CampaignController`

<details>
<summary>Details</summary>

1. **Main Change**:  New `GET /campaign/{campaignId}/balance/{walletType}` endpoint
    - The endpoint gives the balance of the member for one wallet type in a campaign. It supports `entries`, `points`, and `cash`, and maps each one to its internal OpenLoyalty wallet code. It returns `0` if the member has no transfers.

</details>

## Changes to `MemberBalanceService`

<details>
<summary>Details</summary>

1. **Improved robustness**:  `CancellationToken` propagation
    - `GetMemberBalanceAsync` and related interfaces now accept and forward a `CancellationToken`, so callers can cancel in-flight requests.

</details>

</details>

# Caveats
...

# Test evidence
