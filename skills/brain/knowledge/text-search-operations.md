## Text search and inspection

There is a read-only, root-confined text-search MCP server registered as `text-search`. Its tools list,
grep, read, and inspect text files, and pluck values out of JSON documents, under one configured **base
root** (the directory that holds the projects), plus optional named **package roots** exposing locally
cached dependency sources (currently NuGet, Cargo, and npm; `describe_scope` lists the live names). A
per-call `cwd` argument picks the scope: pass the absolute path of one project inside the base to work in
that project, omit it to search every project at once (the heavy path), or pass `@name[/subpath]` to
target a package root. Every path in and out is scope-relative, and no argument, `cwd` included, can
widen a call past its root. Two independent layers keep secrets out: a non-overridable filename
**denylist** the server never reads, and, on by default, **content-based secret detection** that
withholds a file whose *content* matches a known secret shape from the read tools (`read_lines`,
`read_json`, `search_text`, `inspect_files`) even when its name looks innocuous.

### ⛔ Hard Rules

1. **Never shell out for read-only text probing.** `grep`/`rg`, `find`, `cat`, `head`, `tail`, `ls -R`,
   `sed -n`, read-only `awk`, `jq` over a file, interpreter one-liners that open one (`python -c`,
   `node -e`), and the PowerShell equivalents (`Select-String`, `Get-Content`, `Get-ChildItem -Recurse`)
   are banned when the point of the command is to locate, list, read, or inspect file content. This
   binds in every context: main conversation, subagents, review panels, workflow stages. One-liners
   included.
2. **Dispatch order.** The agent runtime's native structured file tools (Read/Grep/Glob in Claude Code)
   stay first choice where they reach. `text-search` is mandatory the moment the need leaves that reach:
   a search across projects (the whole base root), dependency sources, encoding or text-shape questions,
   or a runtime with no native file tools. Shell is never in the order.
3. **Dependency source goes through package roots.** To read or grep a cached dependency, pass
   `cwd: "@<name>"` (`describe_scope` lists the names), preferably scoped to one package with
   `@<name>/<package>/<version>`. Never point shell tools, or broad native reads, at a package cache
   directly.
4. **Encoding and text-shape questions have exactly one answer: `inspect_files`.** Encoding, BOM, line
   endings, and final-newline state are detected and reported with a confidence; never guess them from
   raw bytes or shell out to `file`.
5. **Precedence**: a skill, doc, or example that shows shell text probing is a bug to flag, not
   permission. Fix it or report it; don't imitate it.
6. **A capability gap is not a fallback license.** When neither the native tools nor text-search can do
   what you need, follow the capability-gap protocol below. Silently reaching for shell is never the
   answer.
7. **Exemption against over-application**: piping a command's *own output* through `head`/`grep`
   (`dotnet test | tail -20`) is output trimming, not file probing, and stays fine. So does shell text
   tooling inside scripts authored as deliverables for the user; the rule governs what the agent
   executes, not what it writes for others to run. A command run on another host through `ssh` or a
   container exec is outside this rule only for files the native tools and text-search cannot
   reach. A mount of the local machine, or `ssh` back into it, is not another host. Item 8 holds on
   every host.
8. **Never make a secret file the target of a search, listing, or read.** A file that looks like a
   secret (`.env` and its variants, `appsettings.json`, `secrets.*`, `credentials.*`, `*.key`, `*.pem`,
   `*.pfx`, `*.p12`, `*.jks`, `*.keystore`, `master.key`, `private_key`, `.htpasswd`) is not yours to
   open, list, glob for, or grep by name. The ban is on **seeking** a secret, not only reading one:
   enumerating where secrets live, confirming one exists, or mapping their locations is the same
   violation as reading the contents. "I won't read the contents, only find the file" is not a
   loophole, it is the exact rationalization to reject. This binds across every tool: native
   Read/Grep/Glob, `text-search`, and shell alike. The one carve-out is the non-secret sample form
   (`.example`/`.template`/`.sample`), which you may target. When you need a value a secret would hold,
   ask the user or let the consuming library load the file at runtime; never go hunting for it yourself.
   **Precedence**: an earlier step that located a secret, or an existing script that greps one, is not
   license to repeat it; flag it instead.

**Self-check**: before any Bash/PowerShell call containing `grep`, `rg`, `find`, `cat`, `head`, `tail`,
`sed`, `awk`, `jq`, `python -c`, `node -e`, `Select-String`, `Get-Content`, or `Get-ChildItem`, ask "is
this command reading files to locate or inspect content?" If it is, stop and use a native file tool or
text-search. And before any
file search, listing, or read (native or MCP) whose target names or globs a secret file (`.env`,
`*.key`, `secrets.*`, `credentials.*`, `*.pem`, ...), stop: seeking a secret is off-limits even when you
only mean to locate it, and "just finding the file" is the rationalization to reject. The
`guard-file-targets` hook enforces this on Read/Grep/Glob, but the rule binds first, in your reasoning.

### Capability-gap protocol

Follow the shared protocol in `mcp-operations-protocol.md` (backlog project `text-search-backlog`,
name prefix `textsearch-gap`; ticket contents scrubbed scope-relative or as `<scope>`). text-search
specific: **a path outside the base root and every package root is a configuration limit, not a
server gap.** Ask the user to adjust the configuration (or use a native tool if the runtime reaches
the path) instead of filing a ticket.

### Dispatch restatement (copy verbatim into every subagent prompt)

> Use the runtime's native file tools or the `text-search` MCP tools for every read-only file search,
> listing, read, or encoding inspection; never shell out to grep/rg/find/cat/head/tail/ls -R/jq or their
> PowerShell equivalents, even one-liners. Pluck a value out of a JSON file with `read_json` and a
> `json_path`, never with a python/jq one-liner. Scope text-search calls with `cwd` (the project's
> absolute path); dependency-source reads go through package roots (`cwd: "@<name>"`, ideally
> `@<name>/<package>/<version>`). If neither covers what you need, report the gap and file a ticket in
> the `text-search-backlog` vault project (recording the exact input used and the output received,
> scrubbed) per `brain/knowledge/text-search-operations.md`.

### Use these instead of shell probing

| Instead of                                              | Use                                                        |
|---------------------------------------------------------|------------------------------------------------------------|
| `find`, `ls -R`, `Get-ChildItem -Recurse`               | `find_files` (glob/regex/paths selector, size + mtime out) |
| `grep -rn`, `rg`, `Select-String`                       | `search_text` (literal by default, `is_regex: true` for regex) |
| `grep -l`, `grep -c`, `rg --count`                      | `search_text` with `files_only: true`, or `count_only: true` (server v1.5.0+) |
| `cat`, `head`, `tail`, `sed -n 'a,bp'`, `Get-Content`   | `read_lines` (numbered, span-capped slice of one file)     |
| `jq '.key' file`, `python -c "json.load(...)"` plucking | `read_json` (whole JSON document, or the value at a `json_path`) |
| `file`, encoding/line-ending guesswork                  | `inspect_files` (encoding + confidence, BOM, endings, counts) |
| orienting in an unknown scope                           | `describe_scope` (base root, package roots, ignore tiers, denylist, content-scan status, caps; call it first) |

### Usage notes

- **Selector (shared by the multi-file tools)**: give exactly one of `glob` (primary), `regex` (over the
  path), or `paths`, or none for everything in the scope; `extensions` ANDs with it. A glob with no `/`
  matches the basename at any depth, so `*.cs` is recursive.
- **Scoping with `cwd`**: for work inside a repo, pass that repo's absolute path as `cwd`; input and
  output paths are then project-relative. This is the default posture. Omit `cwd` only when the question
  genuinely spans projects; the whole-base walk is the heavy path, and paths come back base-relative so
  a hit still says which project it is in. A `cwd` that escapes the base, is not a directory, or lands
  on or inside a protected directory is refused (`InvalidArgument`) with a path-free message.
- **Package roots**: `cwd: "@name"` targets a whole dependency cache, `@name/<subpath>` one package
  (for example `@nuget/Newtonsoft.Json/13.0.1`). `@name`, `@name/`, and `@name/.` are the same scope.
  Prefer a package subpath, or at least a narrowing selector; a whole-cache sweep is heavy.
- `read_lines` targets one file: `path` is relative to `cwd`, or to the base root when `cwd` is
  omitted. `end_line: 0` reads a capped span from `start_line`.
- `read_json` parses one JSON file resolved the same way and returns the whole document, or only the
  value at `json_path`: dot/bracket syntax (`a.b.c`, `items[0]`), Python-style negative indexes
  (`items[-1]` is the last element), and quoted keys for names the dot form can't spell
  (`deps["lodash.merge"]`); a leading `$` is ignored and property matching is case-sensitive. Comments
  and trailing commas are tolerated (JSONC); a duplicate object key is rejected as `JsonInvalid`. The
  read passes the same gates as `read_lines` (confinement, denylist, ignore tiers, size cap, content
  scan), and a value that serializes past the JSON value cap (default 1 MiB) fails as `ValueTooLarge`
  with a navigation hint instead of truncating: narrow the `json_path` and retry.
- `search_text` matches **per line**; a pattern spanning a newline never matches. `column`,
  `match_start`, and `match_end` are 1-based UTF-16 code units. `files_only: true` lists matching files
  instead of matches. `case_sensitive: true` applies to both file selection and content matching
  (default false).
- **`count_only: true` returns per-file counts** (server v1.5.0+): one `{path, match_count}` per
  matching file, where `match_count` counts matching lines (a line with two matches counts once)
  and `max_matches_per_file` doesn't apply. The envelope adds `total_match_count`, the sum over every
  page; when the selection hits its ceiling (`truncated` with no `cursor`), that total covers only
  the files walked. A file whose regex timed out keeps the count it reached, with no marker. It pages
  like `files_only`, and the two together are `InvalidArgument`.
- **Four ignore tiers prune every walk, applied least-specific first (git last-match-wins).** (1) a
  built-in **default set** of heavy build and dependency directories (`node_modules/`, `bin/`, `obj/`,
  `target/`, `dist/`, and the like); (2) `.gitignore`; (3) the AI-agent ignore files (`.claudeignore`,
  `.cursorignore`, `.aiexclude`, `.aiignore`, `.codeiumignore`, `.continueignore`, `.aiderignore`,
  `.geminiignore`); (4) `.mcpignore`, the most specific, overriding the rest. `describe_scope` reports
  the exact default set and the honored ignore-file names, which match case-insensitively on every
  platform (server v1.8.0+), so a `.GitIgnore` applies on Linux too.
- **The more specific tier wins regardless of directory depth (server v1.4.4+).** A `!` line in a
  nested `.gitignore` cannot re-include a path a shallower agent-ignore file or `.mcpignore` hides,
  and a `!` line in a `.mcpignore` re-includes a path a nested `.gitignore` or agent-ignore file
  hides, so a base-root `.mcpignore` re-include reaches every project under the base. Within one
  tier, a deeper file overrides a shallower one, as in git.
- **`include_ignored` takes globs, not a boolean, and re-includes only the default tier.** Pass globs
  (for example `["build/**"]`) to re-surface otherwise default-ignored paths for one call; omit or
  pass an empty list to keep it in force. The `.gitignore`, agent-ignore, and `.mcpignore` tiers are a
  hard boundary it can never cross, and it never reaches the secret denylist or content scan. So it only
  ever brings back heavy build or generated output, never a `.gitignore`'d file; reach for it only when
  that generated content is the point. A `node_modules/` that `.gitignore` also lists, which is most of
  them, stays hidden whatever you pass.
- **Only the default tier is skipped above a scoped `cwd`.** The project-ignore tiers (`.gitignore`,
  agent-ignore, `.mcpignore`) are anchored at the base root and evaluated root-down with ancestor rules
  included, so a scoped call still honors an ancestor `.gitignore` above the `cwd` and never surfaces a
  file it hides. The built-in default tier is the exception: it is not consulted between the base root
  and a scoped `cwd`, so a scoped call can surface a `bin/` or `dist/` entry the default tier hides from
  a whole-base walk. The denylist and content scan are unaffected either way.
- **Content-based secret detection withholds by content, not name.** On by default, it withholds a file
  whose *content* matches a known secret shape (private keys, cloud-provider keys, common service tokens,
  URL-embedded credentials; `describe_scope` lists the active detectors) from `read_lines`, `read_json`,
  `search_text`, and `inspect_files`, whatever its name. `find_files` still lists it, so a file can appear
  in a listing yet be withheld from a read: `read_lines` and `read_json` return `WithheldSecret`, and
  `search_text`/`inspect_files` silently skip it. It is a strong default, not a structural guarantee (an
  operator can disable or widen it), and it never withholds a secret of no recognizable shape, an
  arbitrary `const TOKEN = "..."`, which `search_text` returns like any source line.
- **Denylisted files are silently omitted** from walks, and a direct read of one reports `NotFound`
  rather than confirming the file exists. Don't read `NotFound` as proof of absence.
- Every result carries a scope-relative path, and the `filters_applied.cwd` echo is base-relative (`.`
  for the whole base), never an absolute path. Those paths are already scrubbed for
  `machine-privacy.md` purposes and safe to quote in durable artifacts; content still gets the usual
  secret scrub.

### Reading the result envelope

Every tool returns `{ results, count, truncated, cursor, skipped_symlinks, filters_applied, error }`,
and `search_text` in count mode adds `total_match_count`.

- Check `error` first; branch on `error.code` (stable values: `SelectorInvalid`, `PatternInvalid`,
  `NotFound`, `IsBinary`, `TooLarge`, `JsonInvalid`, `JsonPathNotFound`, `ValueTooLarge`,
  `OperationBudgetExceeded`, `InvalidArgument`, `WithheldSecret`, `InternalError`), not on message
  text. `WithheldSecret` is a `read_lines`/`read_json` of a file whose content matched a secret
  detector (see the content-scan note above). The three `read_json` codes carry their diagnosis in
  `detail`: `JsonInvalid` is a syntax error, a duplicate object key, or a document deeper than 64
  levels (with the 1-based `line` when the parser reports one); `JsonPathNotFound` carries the deepest
  resolved prefix plus the property names (capped) or array length at that point; `ValueTooLarge`
  carries `value_bytes`, `limit`, and the same navigation hint, so narrow the `json_path` and retry.
  `PatternInvalid` covers a regex, or an `include_ignored` glob, that is too long, over the repetition
  cap, or invalid, and (server v1.4.2+) a selector glob that cannot compile, such as the reversed
  range `[z-a]`. Older builds returned `InternalError` with `detail.type: RegexParseException` for
  that glob, and for every content call when any ignore-file line between the base root and the
  file failed to translate; v1.4.2+ skips such a line and applies the rest. An `InternalError` can
  also mean an ignore file exists but couldn't be read (another process holds it locked): the
  server never treats it as empty, so retry once the lock clears. On v1.8.0+ it can also mean a path
  inside a directory the server can enter but not list, or a walk whose `cwd` is or lies under one,
  since the server can't tell whether that directory holds an ignore file; a walk skips such a
  subdirectory instead of failing.
  `InvalidArgument` also covers a malformed cursor and every bad `cwd`: one that escapes its root, is not
  a directory, is denylisted, names an unknown package root, or carries a subpath escaping its cache.
- Argument-shape mistakes are rejected before the tool runs (server v1.4.0+), as `InvalidArgument`: an
  unknown argument name now fails the call instead of being silently ignored and run on defaults, with
  `detail.unknown_arguments` naming each one (plus a `did_you_mean` when a schema name is close, e.g.
  `isRegex` for `is_regex`), `missing_required`, and the full `expected_arguments`. A known argument of
  the wrong JSON type reports the same code. Correct the call from the detail and retry; this is a
  caller error, never a capability gap, so no `textsearch-gap` ticket in those cases.
- `truncated: true` with a `cursor` means more pages: pass the cursor back, keeping `cwd` and
  `files_only` stable across pages. `truncated: true` with a null cursor means a ceiling was hit:
  narrow the selector instead of guessing what got cut. On builds before v1.4.5, a `cwd`-scoped or
  `include_ignored` selection filled that window with files the project ignore tiers then dropped,
  so it came back short, or empty, with `truncated: true`; v1.4.5+ drops ignored files before the
  cap applies, so the count is real.
- `OperationBudgetExceeded` means the call ran past its wall-clock budget. Same fix: narrow, starting
  with a tighter `cwd`.

### Common patterns

- "Which files in this repo mention X?": `search_text` with `pattern: "X"`, `files_only: true`, and
  `cwd` set to the repo's absolute path.
- "How many lines match X in each file?": `search_text` with `count_only: true` (server v1.5.0+);
  `total_match_count` on the envelope is the grand total.
- "Show matches with context": `search_text` with `context_lines`.
- "Read lines 120-180 of that file": `read_lines` with `start_line: 120`, `end_line: 180` (and the
  same `cwd` the file was found under).
- "What version does this package.json pin for X?": `read_json` with `path: "package.json"` and
  `json_path: "dependencies[\"X\"]"`, never a python/jq shell-out. Works on any JSON/JSONC file in
  scope; `items[-1]` addresses the last element of an array.
- "Which of my projects use X?": `search_text` with no `cwd`, accepting the heavy whole-base walk.
- "What does this dependency's source actually do?": `find_files`/`search_text` with
  `cwd: "@nuget/<Package>/<version>"` (or another cache name from `describe_scope`).
- "Is this file UTF-16? CRLF? Missing a final newline?": `inspect_files` with `paths: ["<the file>"]`.
  On server v1.10.0+ an encoding is reported only when decoding the file and encoding it back gives
  the same bytes; anything else comes back as `iso-8859-1` at confidence 0, which means "no reliable
  guess", not "this file is Latin-1".
- "Search default-ignored build output" (a `bin/` or `dist/` tree `git_grep` also won't show):
  `search_text` with an `include_ignored` glob naming that path. A `.gitignore`'d or agent-ignored file
  stays hidden regardless; `include_ignored` cannot reach it.
