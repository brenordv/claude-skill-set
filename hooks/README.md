# Hooks

Enforcement hooks that back the always-on rules in `../skills/brain/knowledge/`. A rule in a knowledge file is
probabilistic: it only fires if the model recalls it at the moment a reflex fires, and the reflex is
strongest exactly where recall is weakest (fresh chat, long context, deep in a task). A hook does not
depend on recall. It intercepts the tool call after the model emits it and before it runs, and its
denial message lands in context at the one moment it steers the next attempt.

This folder holds seven independent hooks, each shipped as a Windows `.ps1` and a POSIX `.sh` with
identical behavior. Three hooks fail closed: `block-secrets`, `guard-file-targets`, and
`block-vcs-writes`. Each one denies a tool call that it cannot read. The other four hooks fail
open. Four are `PreToolUse`: three match the shell tools
(`Bash|PowerShell`), one matches the native file tools (`Glob|Grep|Read`). The other three are
`PostToolUse`: two match the write tools (`Write|Edit`), one matches the shell tools:
- **route-to-text-tools** routes file-probing, in-place-edit, and read-only-git shell commands to the
  `text-search`, `text-edit`, and `git-ops` MCPs.
- **block-secrets** hard-blocks shell commands that read, write, or copy secret-looking files.
- **guard-file-targets** hard-blocks native `Glob`/`Grep`/`Read` calls that target a secret-looking
  file, so a secret cannot be located or read by stepping around the shell hooks.
- **block-vcs-writes** hard-blocks the git writes the user owns by default (`commit`, `add`, `stash`) and every
  `gh stack` subcommand except `view`.
- **warn-file-size** (PostToolUse) warns when a newly created `.py`/`.cs`/`.rs` file is written at or over
  its language's "worth reviewing" line tier. It never blocks and stays silent for files already
  tracked in git.
- **warn-writing-tells** (PostToolUse) warns when the text a `Write`/`Edit` just added carries a
  hard-banned writing tell (an em-dash or a curly quote/apostrophe, per `writing-style.md`). It
  scans only the added text and never blocks.
- **compact-test-output** (PostToolUse) rewrites noisy test-runner output (`dotnet test`,
  `pytest`, `cargo test`, jest/vitest) before the model reads it: a passing run collapses to its
  summary line(s), and when failure indicators are present only positively identified noise is
  dropped. An unrecognized line is never dropped, so errors survive by construction.

> [!IMPORTANT]
> It is crucial to know that those hooks are not a foolproof, be-all, end-all security solution. 
> Pretty much nothing will be with generative AI. It will nudge the agents in the right direction,
> but they could still decide to circumvent the blocks presented in the hooks. A more comprehensive
> security solution would include a containerized solution that runs in a separate process and
> enforces the blocks at a filesystem permission level.
> So, is this useless? Not at all, just don't look at it as the final solution.

## route-to-text-tools

A `PreToolUse` hook for the **Bash** and **PowerShell** tools, shipped as two interchangeable
implementations with identical logic and behavior: **`route-to-text-tools.ps1`** (Windows PowerShell
5.1) and **`route-to-text-tools.sh`** (POSIX bash, for macOS/Linux). It denies shell commands
whose purpose is to read, search, or list files (routing the agent to the `text-search` MCP), to
rewrite file content in place (routing to the `text-edit` MCP), or to inspect a repo read-only through
shell `git` (routing to the `git-ops` MCP), and lets everything else through. It is the enforcement
layer for
[`../skills/brain/knowledge/text-search-operations.md`](../skills/brain/knowledge/text-search-operations.md),
[`../skills/brain/knowledge/text-edit-operations.md`](../skills/brain/knowledge/text-edit-operations.md), and
[`../skills/brain/knowledge/git-readonly-operations.md`](../skills/brain/knowledge/git-readonly-operations.md).

The motivating incident: on a fresh chat in a new repo the reflex fired before any rule was salient,
and `grep`/`cat` read files a `.gitignore` should have hidden. `text-search` would have withheld those
structurally (ignore tiers plus the secret denylist and content scan); the shell tools have no such
rail. The hook removes the dependency on the rule being remembered.

### What it blocks, and what it does not

| Command shape                                                                                                          | Verdict   | Routed to                              |
|------------------------------------------------------------------------------------------------------------------------|-----------|----------------------------------------|
| `grep`/`rg`/`egrep`/`ack` leading a command                                                                            | deny      | `search_text`                          |
| `cat`/`tac`/`head`/`tail` reading a file                                                                               | deny      | `read_lines`                           |
| `find`/`fd`, `ls -R`, `dir /s`, `Get-ChildItem -Recurse`                                                               | deny      | `find_files`                           |
| `sed`/`awk` reading a file (leading position)                                                                          | deny      | `search_text` / `read_lines`           |
| `Select-String`, `Get-Content`                                                                                         | deny      | `search_text` / `read_lines`           |
| `jq '.key' file` leading a stage, `jq . < file`, `jq -n` with `--slurpfile`/`--argfile`/`-f`/`inputs`                  | deny      | `read_json`                            |
| `python -c`/`node -e` one-liners that open a file (`open(`, `read_text`, `readFile*`)                                  | deny      | `read_json` / `read_lines`             |
| `sed -i`, `perl -pi -e`, `Set-Content`/`Add-Content`/`Out-File`                                                        | deny      | `replace_text` / `normalize_files`     |
| `git grep`/`log`/`diff`/`show`/`status`/`blame`/`ls-files`, `git branch` (list), `git reflog`, `git stash list`/`show` | deny      | `git-ops` (`git_grep`, `git_log`, ...; `git show <ref>:<path>` -> `git_file_at_ref`) |
| `git commit`/`add`/`push`/`checkout`/`reset`/`merge`, `git branch -d`, `git stash pop`, `git tag <name>`               | **allow** | shell git is fine for writes           |
| `dotnet test \| tail -20`, `curl ... \| jq '.x'` (downstream of a pipe)                                                | **allow** | output trimming, not probing           |
| `jq -n '{...}'` (null input, no file flags), `python3 -c "print(1+2)"` (no file-open token)                            | **allow** | constructs JSON / computes, no read    |
| `cat > file <<EOF` (redirect/heredoc), `find ... -delete`/`-exec`                                                      | **allow** | authoring / acting, not reading        |
| `ls -r` (reverse sort, not `-R`), plain `ls`/`dir`/`Get-ChildItem`                                                     | **allow** | not a recursive walk                   |

The one nuance worth understanding: only a command **leading** a pipeline stage is treated as reading
files. A read filter downstream of a `|` is consuming another command's stdout (output trimming), which
the knowledge files explicitly exempt. Statements are split on `&&`, `||`, `;`, and newlines first, so
`build && grep TODO src` still denies the `grep` even though it is not the first word overall.

Interpreter one-liners are the one probe matched against the whole command instead of a pipeline
stage: quotes hide `;` from that statement splitter, so `python3 -c "import json; ..."` would
otherwise be cut mid-payload. Two signals must both hit before a deny: an eval flag (`-c`, `-e`,
`--eval`) after a `python`/`py`/`node` word, and a file-open token (`open(`, `read_text`,
`readFile*`) anywhere in the command. That keeps compute one-liners and `json.load(sys.stdin)`
pipe filters out of it.

Accepted residue, on purpose: ruby/php/perl one-liners, python heredoc scripts (`python <<EOF`),
`node -e "require('./cfg.json')"`, and `jq '.' file --args -n` flag-lookalikes still pass; on the
false-positive side, `python -c "open('f','w')..."` authoring and a `-n` jq filter containing `<`
deny. The hook is a nudge, not a wall (see the note at the top of this file); `block-secrets`,
`guard-file-targets`, and text-search's own denylist and content scan hold independently.

On a deny the model receives a `permissionDecision: "deny"` with a message naming the exact replacement
tool and a concrete call; see the `$searchMsg`/`$editMsg`/`$gitMsg` strings (`SEARCH_MSG`/`EDIT_MSG`/
`GIT_MSG` in the `.sh`).

### Install (per machine, not committed)

The scripts live in the repo; the wiring is local machine config. Pick the script for your OS, copy it
somewhere stable, and register it in your **user** settings so it applies to every project.

1. Copy the script for your OS to `~/.claude/hooks/` (any stable path works): `route-to-text-tools.ps1`
   on Windows, `route-to-text-tools.sh` on macOS/Linux.

2. Add a hook group to `~/.claude/settings.json` under `hooks.PreToolUse`. **Append** to the array; do
   not replace it, other `PreToolUse` hooks (a secrets guard, for example) coexist here.

   **Windows** (exec-form: spawned directly with no shell, so there is no quoting to get wrong and the
   hook JSON is piped to the script's stdin; the `-File` path is not shell-expanded, so give an
   absolute path):

   ```jsonc
   {
     "hooks": {
       "PreToolUse": [
         {
           "matcher": "Bash|PowerShell",
           "hooks": [
             {
               "type": "command",
               "command": "powershell.exe",
               "args": [
                 "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass",
                 "-File", "C:\\Users\\<you>\\.claude\\hooks\\route-to-text-tools.ps1"
               ],
               "timeout": 10
             }
           ]
         }
       ]
     }
   }
   ```

   **macOS / Linux** (the default hook shell is bash, so `$HOME` expands):

   ```jsonc
   {
     "hooks": {
       "PreToolUse": [
         {
           "matcher": "Bash|PowerShell",
           "hooks": [
             { "type": "command", "command": "bash \"$HOME/.claude/hooks/route-to-text-tools.sh\"", "timeout": 10 }
           ]
         }
       ]
     }
   }
   ```

3. Confirm: open `/hooks` and make sure that the hook is in the list, or restart Claude Code.
   Claude Code reloads a settings file when the file changes.

**Requirements.** Windows: `powershell.exe` (Windows PowerShell 5.1, always present). macOS/Linux:
`bash` and `perl` with `JSON::PP` (a core module), both present on stock macOS and Ubuntu, so nothing
to install. `JSON::PP` handles the JSON in and out; if Perl or the module is somehow absent the `.sh`
fails open (exits 0 and enforces nothing). The matcher covers both the `Bash` and `PowerShell` tools,
so `grep` and `Get-Content` reflexes are both caught. Both scripts carry identical logic and
behavior; keep them in sync when you tune one.

### Verify

All seven hooks run together from the repo root with `bash tools/test-hooks.sh`: it parses every
script, guards against the command-substitution heredoc that broke them on macOS bash 3.2, checks the
file-size thresholds stay in sync across hooks and gates, and checks every verdict in the tables
above. On Windows, `tools\test-hooks.ps1` runs the `.ps1` hooks against the same case table (see
`../tools/README.md`). The hand checks below exercise just this hook.

**PowerShell** (pipe a synthesized payload straight into the script, no Claude Code needed):

```powershell
$s = "$HOME\.claude\hooks\route-to-text-tools.ps1"
'{"tool_name":"Bash","tool_input":{"command":"grep -r foo ."}}'      | & powershell.exe -NoProfile -File $s  # -> deny (search)
'{"tool_name":"Bash","tool_input":{"command":"dotnet test | tail"}}' | & powershell.exe -NoProfile -File $s  # -> (no output = allow)
'{"tool_name":"Bash","tool_input":{"command":"sed -i s/a/b/ f"}}'    | & powershell.exe -NoProfile -File $s  # -> deny (edit)
'{"tool_name":"Bash","tool_input":{"command":"git log --oneline"}}'  | & powershell.exe -NoProfile -File $s  # -> deny (git-ops)
'{"tool_name":"Bash","tool_input":{"command":"git commit -m x"}}'    | & powershell.exe -NoProfile -File $s  # -> (no output = allow, write)
```

**bash** (the `.sh` has a `--command` self-test that needs neither Perl nor Claude Code):

```bash
s=~/.claude/hooks/route-to-text-tools.sh
bash "$s" --command 'grep -r foo .'          # -> search
bash "$s" --command 'dotnet test | tail -20' # -> allow
bash "$s" --command 'jq .version package.json' # -> search
bash "$s" --command 'jq -n {}'               # -> allow
bash "$s" --command 'git log --oneline'      # -> git
bash "$s" --command 'git commit -m x'        # -> allow
```

Empty stdout (PowerShell) or `allow` (bash `--command`) means allowed; a deny prints the JSON object
with `"permissionDecision":"deny"` (or, in `--command` mode, the verdict word `search`/`edit`/`git`).

### Tuning

Everything is in the scripts; tune in place, and apply the same change to both so they stay in sync.
The PowerShell identifiers below mirror the bash ones: `$probeLeading` is the probe `case` list, the
`elseif ($lead -eq 'git')` block is the `git_readonly` function, and `$searchMsg`/`$editMsg`/`$gitMsg`
are `SEARCH_MSG`/`EDIT_MSG`/`GIT_MSG`.

- **Add/remove a probed command:** edit the `$probeLeading` array (PS) / the probe `case` list (bash).
- **Interpreter one-liners:** the python/node branch sits with the whole-command pre-checks
  (next to `sed -i`/`perl -i`), not in the stage loop, because quotes hide `;` from the statement
  splitter. Tune the interpreter names, eval flags, or file-open tokens there, in both scripts.
  The jq null-input carve-out and its file-flag kill list live in the stage loop beside the
  `cat`/`find` carve-outs.
- **Narrow the git redirect:** the `elseif ($lead -eq 'git')` block maps read-only subcommands to
  git-ops. To cover only `git grep`/`git log`, cut the always-redirect list to `@('grep','log')` and
  drop the `reflog`/`stash`/`branch` branches. It is deliberately biased toward **allow**: a git write
  (`commit`, `branch -d`, `stash pop`, ...) is never blocked, and ambiguous read forms like
  `git branch --contains X` pass rather than risk blocking a write.
- **Add a false-positive escape hatch:** the `find -exec`/`-delete` and `cat >`/heredoc carve-outs show
  the pattern, add your own `continue` guard in the same loop.
- **Loosen the write side:** if routing every `Out-File`/`Set-Content` to `text-edit` is too aggressive
  for your workflow, drop that line from the in-place block.
- **Reword a redirect message:** edit `$searchMsg` / `$editMsg` / `$gitMsg`. Keep them concrete (name the
  tool and a call); the message is the whole point of the hook.

The hook fails **open**: any parse error, missing Perl/`JSON::PP` (bash), or an unexpected fault exits
0 so a legitimate command is never broken. It runs the interpreter once per shell call
(`powershell.exe`, or `bash` + `perl`), a small startup cost; the `if` filter field cannot express
"command contains grep", so there is no cheaper pre-filter.

## block-secrets

A second `PreToolUse` hook: it denies a command that would **read, write, or copy a file that looks
like a secret** (`.env`, `appsettings.json`, `secrets.*`, `credentials.*`, `*.key`, `*.pem`, `*.pfx`,
`*.p12`, `*.jks`, `*.keystore`, `master.key`, `private_key`, `.htpasswd`, and the key, cloud, and
registry names listed under the table below). This is defense-in-depth
next to `route-to-text-tools`: that hook routes reads to `text-search` (which withholds secret-shaped
content), while this one hard-blocks the shell commands that would read, write into, or exfiltrate a
secret file directly. It is shell-only (matcher `Bash|PowerShell`) and blocks touching a secret's
content, not merely locating it; the native `Glob`/`Grep`/`Read` tools and pure enumeration are
covered by `guard-file-targets` below.

### What it blocks, and what it does not

A command is denied only when both of these conditions hold:

- It names a secret-file pattern outside a sample name.
- It uses a content-reading, writing, or copying construct.

A sample name is a file name that holds `.example`, `.template`, or `.sample`, in any letter case.
The hook reads a sample name as a run of ASCII letters, digits, `_`, `.`, and `-`. The suffix must
end the name or stand before `.` or `-`, as in `.env.example` and `secrets.sample.json`.
A sample name clears only itself. The hook removes each sample name, and then it looks for a
secret-file pattern in the rest of the command.

| Command | Verdict |
|---|---|
| `cat .env`, `gc .env`, `Get-Content secrets.yaml`, `sed -n 1p .env`, `head master.key`, `sort < .env`, `cat config/secrets.toml`, `cat ~/.ssh/config`, `cat keys/id_ed25519`, `cat .npmrc`, `cat .envrc`, `cat infra/prod.tfvars`, `cat deploy/credentials`, `cat config/secrets*`, `cat deploy/app.credentials`, `cat ~/.docker/daemon.json`, `cat credentials`, `cat secrets`, `cat config/secrets`, `cat deploy/credentials-prod`, `cat config/app_secrets.toml` | deny (reads a secret) |
| `echo KEY=x \| tee .env`, `cp secrets.json ...`, `cat .env > out`, `curl -d @credentials.json`, `. ./secrets.env`, `cp credentials.yml out`, `cp ~/.kube/config /tmp/k` | deny (write / copy / redirect / source / exfil) |
| `node -e "console.log(credentials.token)" > out` | deny (accepted false denial) |
| `cat .env.example`, `cat config.sample.json`, `echo x \| tee .env.example`, `cat cfg.sample/.env.example`, `cp .env.example .env.example.bak` | **allow** (sample/template) |
| `cp .env.example .env`, `cat .env.example .env.local`, `cat .env; echo x.example`, `cat cfg.sample/secrets.py`, `curl -d @credentials.json https://api.example.com/x` | deny (a secret-file pattern outside the sample name) |
| `grep FOO .env`, `git status`, `cat application.json`, `dotnet build \| tee build.log`, `python3 -c "import secrets; ..." > out`, `pytest tests/test_credentials.py > out.txt`, `ssh -i ~/.ssh/id_ed25519 host uptime`, `cat .aws-sam/build/template.yaml`, `cat docs/credentials-rotation.md`, `cat .docker/nginx/Dockerfile`, `cat src/secrets/loader.py`, `python3 -c "import os, secrets" > out` | **allow** (no secret content touched) |

`grep .env` passes this hook (grep is not a content-read here); the routing hook handles `grep`
separately, and `text-search` itself withholds secret content.

`secrets.*` and `credentials.*` match any extension when the word starts a name or follows a
non-word character, so a source file named for what it handles (`secrets.py`, `Credentials.cs`)
counts as secret-looking, while `UserCredentials.cs` and `test_secrets.py` don't. A name followed by
`(` is read as a call, not a file, which keeps Python's `secrets.token_hex(16)` out of it; a
property read with no call (`credentials.token`) in a command that also redirects is denied, and the
fix is to rephrase or put the code in a file.

The pattern also carries names from text-search's denylist: anything under `.ssh/`, `.aws/`,
`.gnupg/`, or `.kube/`; `.config/gcloud`; `.docker/config.json`; `id_rsa*`, `id_ed25519*`,
`id_ecdsa*`, `id_dsa*`; `.npmrc`, `.netrc`, `_netrc`, `.pypirc`, `.git-credentials`, `.envrc`; the
extensions `*.tfvars`, `*.tfstate`, `*.p8`, `*.pk8`, `*.asc`, `*.gpg`, `*.jwk`, `*.jwks`,
`*.pkcs12`, `*.ppk`; `*.settings.json`; a `secrets` or `credentials` file with no extension, when
the name starts the target or follows a path separator, and the same name with a `-` or `_` suffix
and no extension (`deploy/credentials-prod`, `**/credentials-*`); either name, bare or suffixed,
straight after `cat`, `head`, `tail`, `less`, `bat`, `cp`, `tee`, `base64`, `xxd`, `strings`,
`Get-Content`, or `gc` (`cat secrets`, `cp credentials /tmp/x`); a bare `credentials` after a
space, a double quote, or `=` when it ends the command or stands before a pipe, a redirect, `&`,
`;`, or `)`; `*.credentials`; a name that ends in `secrets` or `credentials` with a config
extension (`.yml`, `.toml`, `.ini`, `.cfg`, `.conf`, `.config`, `.properties`, `.xml`, `.txt`,
`.csv`, `.enc`, `.bak`, or `.*`), whatever precedes it (`app_secrets.toml`); `secrets*` /
`credentials*` globs; and anything under `.docker` in a home directory, which means under `~`,
`$HOME` (also `${HOME}` and `"$HOME"`), `$env:USERPROFILE`, `%USERPROFILE%`, or an absolute
`/home/<name>`, `/Users/<name>`, or `/root` that starts the target or follows a space, a double
quote, `=`, `<`, `>`, `(`, or `:`. A project's own `.docker/` passes, and so does a path that only
holds `users/` or `root/` further in (`services/users/api/.docker/Dockerfile`). A
dot-directory matches only as a whole name, so `.aws-sam/` and `.github/workflows/aws.yml` pass.
`block-secrets` still needs a read, write, or copy construct, so `ssh -i ~/.ssh/id_ed25519 host
uptime` and `terraform plan -var-file=prod.tfvars` run as long as the command carries no reader
word, redirect, or `tee`.

Accepted false denials, both hooks: a directory named `secrets` or `credentials` given as a bare
path (`Grep(path:"src/credentials")`, `Grep(path:"src/secrets")`,
`pytest tests/credentials > out.txt`) reads as the extensionless file, and a trailing slash
(`src/credentials/`) clears it; an extensionless file or directory whose name starts `secrets-`,
`secrets_`, `credentials-`, or `credentials_` (`docs/credentials-howto`) is denied, and a
directory is cleared the same way; a data file that only carries the name
(`src/user_secrets.txt`, `fixtures/test_credentials.xml`) is denied; a committed, secret-free
`.npmrc` is
denied like any other; a source file that carries a matched name (`src/id_rsa_helper.py`,
`src/app.settings.json`) is denied; and `.asc` is also an AsciiDoc extension.

Accepted denial, by design: the scripts `hooks/block-secrets.sh` and `hooks/block-secrets.ps1`
have a secret pattern in their names. As a result, `guard-file-targets` denies a `Read`, `Grep`,
or `Glob` that names them. This denial is intended. An agent must not read or change these
scripts to get past it.

No hook denies an edit of these scripts. The ban on a change is a rule. If a task needs a
change to these scripts, tell the user.

Accepted false denials, both hooks, from the sample rule:

- A command that names a sample file and a secret-looking file, such as `cp .env.example .env`.
  The command writes a file with a secret name. Tell the user to run it.
- Text that only mentions both names, such as `echo "copy .env.example to .env" > README.md`, or
  a comment such as `# mentions .env` after a sample read. Put such text in a file with the
  `Write` tool.
- A command that reads a sample file and also holds a `.env` member, such as
  `process.env.PORT` in inline code. Read the sample file in a command of its own.
- A sample file in a secret directory, such as `~/.ssh/config.example`. Tell the user.
- A sample name that holds a wildcard, a brace, a variable, a space, or one of `+`, `@`, `,`,
  `~`, and `=`. Examples are `.env.*.example`, `**/.env*.example`, and `".env copy.example"`.
  Give the full name of the file, or tell the user.
- A character that is not ASCII directly after the suffix, such as a typographic quote.
  Remove the character.
- A command that names a secret-looking file and a host name such as `api.example.com`. An
  example is `ssh -i <key> user@host.example.com 'tail -f log'`. Tell the user to run it.
- A bare directory path beside a sample glob, such as `Glob("**/*.example", path:"config/secrets")`.
  Add a trailing slash to the path.

Accepted false denials, `block-secrets` only, where a command passes a matched name along and also
carries a reader word, a redirect, or `tee`: `scp -i ~/.ssh/key ...` (`scp` ends in `cp`),
`ssh -i ~/.ssh/key host 'tail ...'`, `kubectl --kubeconfig ~/.kube/config ... | head -5`,
`terraform plan -var-file=prod.tfvars | tee plan.log`, `echo id_rsa >> .gitignore`, the apt setup
line `curl ... | sudo tee /etc/apt/keyrings/docker.gpg`, a URL whose path ends in `/credentials`
with a redirect, and prose with `**Secrets**` or `*credentials*` written through a redirect; a
command whose last word before a pipe, a redirect, `&&`, or the end is `credentials`
(`echo rotate credentials > notes.txt`, `git log --grep credentials | head -5`,
`git commit -m "rotate credentials" && git log | head -3`); inline code where a bare `credentials`
stands before `)` or `;` (`python3 -c "c = Client(url, credentials)" > out.txt`,
`Client(credentials=credentials)` in a heredoc, `return credentials;`); a `.credentials` member
read or a filter that ends in `.Credentials`
(`dotnet test --filter Auth.Credentials | tee test.log`); a URL, mount, id, or module path that
ends in `/secrets` (`gh api repos/<owner>/<repo>/actions/secrets > out.json`,
`docker run -v ./secrets:/run/secrets:ro ... cat ...`,
`aws secretsmanager get-secret-value --secret-id prod/secrets > out.json`,
`echo 'import { load } from "./secrets";' > src/app.ts`); a git ref or URL slug that starts with
either name and a hyphen after a slash
(`git push origin feature/credentials-rotation 2>&1 | tail -5`,
`git diff main..fix/secrets-cleanup > diff.patch`,
`git clone .../secrets-store-csi-driver 2>&1 | tail -3`,
`curl .../guides/credentials-management > page.html`); a reader word that happens to stand
straight before either name (`gh pr create --head secrets-fix > out.txt`, prose such as "then cat
secrets"); and Docker's own flags when they name the home directory
(`docker --config ~/.docker ... > out.txt`,
`docker -H unix://$HOME/.docker/run/docker.sock ps | head -5`).

Accepted false denials, `block-secrets` only, from the reader word `gc`: `git gc && ls .env` and
`npm run gc && ls .env`. The hook reads `gc` as a reader word only where it is a command word. A
command word starts the command or follows a blank, `;`, `|`, `&`, `(`, or `{`, and a blank
follows it. Thus the hook denies `foo | gc secrets.json` and allows
`node --expose-gc app.js --env-file .env`.

Known residue: a sample suffix before one more extension still makes a sample name, so
`.env.example.bak`, `server.example.pem`, and `id_rsa.sample.pub` pass. A secret pattern that
needs a directory before it does not match when that directory has a sample name, as in
`joe.sample/.docker/daemon.json`. A file inside a directory named `secrets` or
`credentials` is not matched by its directory (`/run/secrets/db_password`). A bare `secrets` is
matched only at the start of a target, after a path separator, or straight after one of the reader
words above, so `cp key.txt secrets`, `head -5 secrets`, and a redirect to a bare `secrets` or
`secrets_new` pass. A bare `credentials` is also matched when it ends the command or stands before
a pipe or a redirect (`head -5 credentials` is denied), but it passes before another word
(`head -5 credentials out.txt`), with a suffix after a space (`cp key.txt credentials_new`), and
in single quotes (`cat 'credentials'`). `Grep(glob:"*", path:"credentials")` is denied, but its
`secrets` twin (`Grep(glob:"*.py", path:"secrets")`, `Glob("**", path:"secrets")`) is allowed: the
two fields are joined with a space, the name no longer starts the target, and Python's `secrets`
module rules out matching the bare word after a space. A prefixed name with no extension
(`**/*secrets`, `app_secrets`) or with an extension outside the list (`app_secrets.old`,
`test_secrets.py`) doesn't match, and neither does a suffixed name with an extension
(`deploy/credentials-prod.bak`, `deploy/secrets_staging.old`). A zsh glob qualifier or a numbered
copy puts `(` after the extension and reads as a call, and a name built by the shell
(`secrets.$EXT`, `secrets."toml"`, extglob forms) has no extension to read. Both pass when the
name follows a space (`cat secrets.toml(.)`, `cat secrets.backup(1).toml`, `cat credentials.$EXT`)
and are denied when it starts the target or follows a path separator
(`cat config/secrets.toml(.)`, `Read("secrets.$EXT")`), where the name reads as the extensionless
file. Under `.docker`, a relative path (a project's, or the user's when the command runs from the
home directory), a home directory whose user name holds a space, and a directory named by
`DOCKER_CONFIG` don't match, apart from `.docker/config.json`. A home `.docker` path behind a
drive mount or in single quotes doesn't match either (`/c/Users/<name>/.docker/daemon.json`,
`/mnt/c/Users/<name>/.docker/daemon.json`, `'/home/<name>/.docker/daemon.json'`,
`unix:///Users/<name>/.docker/run/docker.sock`, and macOS's `/var/root/.docker`): a letter, a
quote, or a slash stands before the root. `block-secrets` still needs a read, write, or copy
construct, so `base64 credentials`, `xxd secrets`, and `strings secrets` pass
when nothing else in the command reads, writes, or copies. `type`, `more`, `sed`, and `awk`
straight before a bare `secrets` pass too (`more secrets`, `sed -n 1,5p secrets`).
The `.sh` finds a reader word only before a blank that its locale reads as a space. It allows
`cat`, a no-break space (U+00A0), and `.env` in each locale. It allows `cat`, an em space
(U+2003), and `.env` in the C locale only. PowerShell reads such a command as a read of the file.
`Copy-Item` and `Move-Item` are no reader words: `block-secrets` allows
`Copy-Item .env.example .env` and `Copy-Item .env backup.txt`.

The two scripts differ on a multi-line command. grep reads it line by line, so `^` and `$` hold at
every line: in the `.sh`, a line that starts with `secrets`, `credentials`, or either with a `-`
or `_` suffix matches, and so does a bare `credentials` that ends any line (a heredoc body line
`rotate the credentials` or `import credentials` is denied). .NET anchors `^` at the start of the
string and `$` at its end unless the multiline option is set, so the `.ps1` allows those lines,
and it also lets a bare `credentials` that ends a line other than the last pass when nothing else
in the command matches. No case row pins this, because both harnesses share one table.

The `.sh` reads each command two times: with the locale of the session, and with the C locale. It
denies the command when one of the two readings finds a secret. In the C locale, `grep` reads each
byte as one character. Thus an accented letter beside a secret name does not hide the name.
In a session with the C locale, the two readings are the same reading.

The `.ps1` tests each pattern two times: with the case rules of the Windows culture, and with
culture-invariant case rules. Thus a culture such as Turkish does not hide `CREDENTIALS.JSON`.
The two scripts differ on `.env` before an accented letter. The `.sh` denies it. The `.ps1`
reads it as a different file name.

The VCS directories text-search hides (`.git/`, `.hg/`, `.svn/`) are not secrets and stay out of
these hooks. The `Read` deny rules in `../security-hardening.md` are a separate layer, for the
`Read` tool only, with their own list.

### Install

Same mechanics as `route-to-text-tools` above: copy the script for your OS (`block-secrets.ps1` on
Windows, `block-secrets.sh` on macOS/Linux) to `~/.claude/hooks/`, and add a **second** hook group
under `hooks.PreToolUse` with matcher `Bash|PowerShell` pointing at it (exec-form `powershell.exe` +
`-File` on Windows; `bash "$HOME/.claude/hooks/block-secrets.sh"` on POSIX). The two hooks are separate
groups and both run; if either denies, the command is blocked. Requirements are identical (Windows
`powershell.exe`; macOS/Linux `bash` + `perl` with `JSON::PP` core). The hook fails closed: see
"Failure behavior" below. On macOS or Linux, run `perl -MJSON::PP -e 1` before you install the
hook. The command must print nothing. Add `"onFailure": "block"` to the hook entry, as the snippets
in "Full install" show.

### Failure behavior

`block-secrets` fails closed.

- The hook denies a tool call when it cannot read a command from the payload. This occurs when the
  payload is empty or is not valid JSON.
- It also occurs when the payload has no `tool_input.command`, or when the command is not text.
- The `.ps1` denies each command that is not text. The `.sh` denies an array, an object, and a
  boolean. The `.sh` reads a number as text and judges it.
- The `.sh` also denies a command that holds a NUL character.
- The hook also denies the tool call when it has a fault. A pattern that is not valid is such a
  fault.
- Without `perl` or `JSON::PP`, the `.sh` denies each `Bash` and `PowerShell` call.
- For a command that holds a sample suffix and a secret-file pattern, the `.sh` starts `perl`
  one more time in each of its two readings. When that `perl` fails, the hook denies the call
  with its could-not-read message.
- The second reading adds one `grep` call to each command that the first reading allows.
- Each of these denials is the usual deny JSON with exit status 0. As a result, the denial applies
  with or without `onFailure`.
- A command that is an empty string or only whitespace runs nothing, so the hook allows it.
- Keep the matcher as `Bash|PowerShell`. The hook does not read the tool name, so a tool call that
  has no `command` gets the could-not-read denial.
- `"onFailure": "block"` tells Claude Code to block the tool call when the hook fails. A hook fails
  when it exits with an error, reaches its timeout, or cannot start.
- With `onFailure`, a wrong script path or a missing `bash` or `powershell.exe` blocks each `Bash`
  and `PowerShell` call.
- That block comes from Claude Code. It has no `Blocked:` text, and it does not name the hook.
- Without `onFailure`, or on a Claude Code version before v2.1.295, the tool call proceeds when the
  hook fails.
- Known limit: a long command line with many `curl` and `-d` words can make the `.ps1` slow. Such a
  command can reach the 10-second timeout.

If each shell call gets a message that starts `Blocked: the block-secrets hook on this machine
could not read`, do these steps in your own terminal:

1. On macOS or Linux, run `perl -MJSON::PP -e 1`. An error shows that `perl` or the module is
   missing. Install it with the package manager of your system.
2. Run the "Verify" commands of this section. A wrong verdict there shows a damaged copy of the
   script or a pattern that is not valid. Copy the script from the repository again.
3. To turn the hook off, remove the `block-secrets` group from `hooks.PreToolUse` in your settings.
   Then open `/hooks` or restart Claude Code.

If each shell call is blocked and the message has no `Blocked:` text, the hook did not start or
did not finish. Correct the script path in your settings. Then do steps 2 and 3.

`block-vcs-writes` has a message with the same words `could not read a command`. Without `perl`,
one shell call gets both messages. Each message names its hook.

### Verify

The full harness for all seven hooks runs from the repo root with `bash tools/test-hooks.sh` (on
Windows, `tools\test-hooks.ps1` runs the `.ps1` side against the same case table); the hand checks
below exercise just this one.

```bash
s=~/.claude/hooks/block-secrets.sh
bash "$s" --command 'cat .env'              # -> secret
bash "$s" --command 'echo KEY=x | tee .env' # -> secret
bash "$s" --command 'cat .env.example'      # -> allow
bash "$s" --command 'cp .env.example .env'        # -> secret
bash "$s" --command 'cat cfg.sample/.env.example' # -> allow
bash "$s" --command 'grep FOO .env'         # -> allow
```

The self-test needs `perl` for a command that holds a sample suffix and a secret-file pattern. It
prints `error` when that `perl` does not run.

PowerShell: pipe a `{"tool_name":"Bash","tool_input":{"command":"cat .env"}}` payload into
`powershell.exe -File block-secrets.ps1`; a deny prints the JSON, allow prints nothing.

An empty payload gives the could-not-read denial: run `printf '' | bash "$s"`.

### Tuning

This section is for the user, in an editor of their own. An agent does not edit these scripts.
Edit the `SECRET` / `SAFE` / `READEXFIL` regexes (`.sh`) or `$secret` / `$safe` / `$readExfil` (`.ps1`)
to add file patterns or reader commands; keep both scripts in sync. The `.sh` uses BSD-grep-safe
character classes (no `\b`/`\w`) so it runs on macOS; the `.ps1` uses .NET `\b`/`\w`.

To add a sample suffix, add it in two places in each script. The places are `SAFE` and the
`STRIP_SAMPLES` program in the `.sh`, and `$safe` and `$sampleName` in the `.ps1`.

A `SECRET` pattern that is not valid makes the hook deny each call. A `SAFE` pattern that is not
valid makes the hook deny each command that matches `SECRET`. A `READEXFIL` pattern that is not
valid makes the hook deny each command that names a secret-file pattern outside a sample name.
Run the "Verify" commands after each edit.

## guard-file-targets

The third `PreToolUse` hook, and the only one that matches the **native** tools rather than the shell:
its matcher is `Glob|Grep|Read`. It denies a call whose **target** is a secret-looking file (`.env`,
`appsettings.json`, `secrets.*`, `credentials.*`, `*.key`, `*.pem`, `*.pfx`, `*.p12`, `*.jks`,
`*.keystore`, `master.key`, `private_key`, `.htpasswd`, and the key, cloud, and registry names
listed under `block-secrets` above) and lets everything else through.

The motivating incident: on a fresh chat in a monorepo the model reached for `Glob("**/.env*")` to find
where a shared `.env` lived, telling itself "I won't read the contents, only find the file." Both shell
hooks missed it, they match `Bash|PowerShell` and the model never shelled out, and `block-secrets` would
not have caught it even on the shell path: it blocks touching a secret's content, not locating one. This
hook closes both gaps. It watches the native tools the shell hooks cannot see, and because it keys on the
**target** rather than on a read construct, it denies pure enumeration too. It also codifies the
principle the model rationalized around: seeking a secret is off-limits, not only reading it.

### What it blocks, and what it does not

It inspects only the fields that name a **file target**, per tool, and denies when that target holds a
secret-file pattern outside a sample name. The `block-secrets` section above defines a sample name.

| Tool   | Fields inspected  | Deliberately ignored                     |
|--------|-------------------|------------------------------------------|
| `Glob` | `pattern`, `path` | (none)                                   |
| `Grep` | `glob`, `path`    | `pattern` (a content regex, not a path)  |
| `Read` | `file_path`       | (none)                                   |

| Call                                                                                     | Verdict   |
|------------------------------------------------------------------------------------------|-----------|
| `Glob("**/.env*")`, `Read(".env")`, `Read("config/secrets.yaml")`, `Grep(glob:"**/*.pem")`, `Read("config/secrets.toml")`, `Glob("**/credentials.*")`, `Read("src/secrets.py")`, `Read("src/Auth/Credentials.cs")`, `Read("~/.ssh/config")`, `Glob("**/id_ed25519*")`, `Read(".npmrc")`, `Read(".envrc")`, `Grep(glob:"**/*.tfvars")`, `Read("deploy/credentials")`, `Glob("**/secrets*")`, `Read("deploy/app.credentials")`, `Glob("**/secrets")`, `Read("deploy/credentials-prod")` | deny (secret target) |
| `Read("cfg.sample/secrets.py")`, `Glob("**/{.env,x.example}")`, `Read("~/.ssh/config.example")` | deny (a secret-file pattern outside the sample name) |
| `Read(".env.example")`, `Glob("*.sample.json")`, `Read("config/secrets.sample.json")`, `Read("cfg.sample/.env.example")` | **allow** (sample/template) |
| `Grep(pattern:"DATABASE_URL", path:"src")`                                               | **allow** (searching code for a string, no secret target) |
| `Read("docs/environment.md")`, `Glob("**/*.ts")`, `Read("src/Auth/UserCredentials.cs")`, `Read("docs/secrets-management.md")`, `Read(".aws-sam/build/template.yaml")`, `Read("src/credentials/store.py")`, `Read("docs/credentials-rotation.md")`, `Read(".docker/compose/app.yml")`, `Read("src/secrets/loader.py")` | **allow** (not a secret target) |

The nuance worth understanding: `Grep`'s `pattern` is what you search *for*, a content regex, not a file
you point *at*, so it is deliberately ignored. Grepping the codebase for the string `DATABASE_URL` is
fine; globbing for `**/.env` is not. Only `Grep`'s `glob`/`path` name a target.

### Install

Same mechanics as the other two, but the matcher differs. Copy the script for your OS
(`guard-file-targets.ps1` on Windows, `guard-file-targets.sh` on macOS/Linux) to `~/.claude/hooks/`, and
add a **third** hook group under `hooks.PreToolUse` with matcher **`Glob|Grep|Read`** (not
`Bash|PowerShell`) pointing at it (exec-form `powershell.exe` + `-File` on Windows;
`bash "$HOME/.claude/hooks/guard-file-targets.sh"` on POSIX). Requirements are identical (Windows
`powershell.exe`; macOS/Linux `bash` + `perl` with `JSON::PP` core). The hook fails closed: see
"Failure behavior" below. On macOS or Linux, run `perl -MJSON::PP -e 1` before you install the
hook. The command must print nothing. Add `"onFailure": "block"` to the hook entry, as the snippets
in "Full install" show.

### Failure behavior

`guard-file-targets` fails closed.

- The hook denies a `Glob`, `Grep`, or `Read` call when it cannot read the target. This occurs when
  the payload is empty or is not valid JSON.
- It also occurs when `Read` has no `file_path`, when `Glob` has no `pattern`, or when a target
  field is not text.
- The `.ps1` denies each target field that is not text. The `.sh` denies an array, an object, and
  a boolean. The `.sh` reads a number as text and judges it.
- The hook denies a payload whose `tool_name` is missing or null, or is a boolean, an array, or an
  object.
- The `.ps1` also denies a `tool_name` that is a number. The `.sh` reads the number as text, finds
  no rule for that name, and allows the call.
- The `.sh` also denies a target that holds a NUL character.
- A `Grep` call with no `glob` and no `path` names no target, so the hook allows it.
- The hook allows a call of each tool other than `Glob`, `Grep`, and `Read`.
- The hook also denies the tool call when it has a fault. A pattern that is not valid is such a
  fault.
- Without `perl` or `JSON::PP`, the `.sh` denies each `Glob`, `Grep`, and `Read` call. The agent
  then cannot read a file with the native tools.
- For a target that holds a sample suffix and a secret-file pattern, the `.sh` starts `perl`
  one more time in each of its two readings. When that `perl` fails, the hook denies the call
  with its could-not-read message.
- The second reading adds one `grep` call to each target that the first reading allows.
- Each of these denials is the usual deny JSON with exit status 0. As a result, the denial applies
  with or without `onFailure`.
- `"onFailure": "block"` tells Claude Code to block the tool call when the hook fails. A hook fails
  when it exits with an error, reaches its timeout, or cannot start.
- With `onFailure`, a wrong script path or a missing `bash` or `powershell.exe` blocks each `Glob`,
  `Grep`, and `Read` call.
- That block comes from Claude Code. It has no `Blocked:` text, and it does not name the hook.
- Without `onFailure`, or on a Claude Code version before v2.1.295, the tool call proceeds when the
  hook fails.

If each `Glob`, `Grep`, and `Read` call gets a message that starts `Blocked: the
guard-file-targets hook on this machine could not read`, do these steps in your own terminal:

1. On macOS or Linux, run `perl -MJSON::PP -e 1`. An error shows that `perl` or the module is
   missing. Install it with the package manager of your system.
2. Run the "Verify" commands of this section. A wrong verdict there shows a damaged copy of the
   script or a pattern that is not valid. Copy the script from the repository again.
3. To turn the hook off, remove the `guard-file-targets` group from `hooks.PreToolUse` in your
   settings. Then open `/hooks` or restart Claude Code.

If each `Glob`, `Grep`, and `Read` call is blocked and the message has no `Blocked:` text, the
hook did not start or did not finish. Correct the script path in your settings. Then do steps 2
and 3.

### Verify

The full harness for all seven hooks runs from the repo root with `bash tools/test-hooks.sh` (on
Windows, `tools\test-hooks.ps1` runs the `.ps1` side against the same case table); the hand checks
below exercise just this one.

The `.sh` has a `--candidate` self-test that classifies a raw target string (`secret`/`allow`)
without Claude Code. The self-test needs Perl only for a target that holds a sample suffix and a
secret-file pattern. The JSON stdin path needs Perl:

```bash
s=~/.claude/hooks/guard-file-targets.sh
bash "$s" --candidate '**/.env*'      # -> secret
bash "$s" --candidate '.env.example'  # -> allow
bash "$s" --candidate 'conf.sample/.env'  # -> secret
bash "$s" --candidate 'src/main.py'   # -> allow
echo '{"tool_name":"Read","tool_input":{"file_path":".env"}}' | bash "$s"  # -> deny JSON
echo '{"tool_name":"Grep","tool_input":{"pattern":".env"}}'   | bash "$s"  # -> (no output = allow)
echo '{"tool_name":"Read","tool_input":{}}' | bash "$s"  # -> deny JSON (could not read a target)
```

PowerShell: pipe a `{"tool_name":"Glob","tool_input":{"pattern":"**/.env*"}}` payload into
`powershell.exe -File guard-file-targets.ps1`; a deny prints the JSON, allow prints nothing.

### Tuning

The `SECRET`/`SAFE` regexes (`.sh`) and `$secret`/`$safe` (`.ps1`) are the same shape as `block-secrets`;
keep all four in sync when you add a file pattern. A sample suffix is in two places in each script:
`SAFE` and the `STRIP_SAMPLES` program in the `.sh`, and `$safe` and `$sampleName` in the `.ps1`.
To cover another native tool, add its name to the
matcher and a branch to the field selector (the `switch ($tool)` in `.ps1`, the `if`/`elsif` in the Perl
extractor in `.sh`) naming that tool's target field. State in the same branch whether the field is
required. Do **not** add `Grep`'s `pattern` to the selector:
it is a content regex, and inspecting it would deny legitimate code searches for strings like
`SECRET_KEY`.

A `SECRET` pattern that is not valid makes the hook deny each `Glob`, `Grep`, and `Read` call that
names a target. A `SAFE` pattern that is not valid makes the hook deny each call whose target
matches `SECRET`. The hook still allows a call that names no target. Run the "Verify" commands
after each edit.

## block-vcs-writes

The fourth `PreToolUse` hook, shell-matched (`Bash|PowerShell`) like the first two:
**`block-vcs-writes.ps1`** / **`block-vcs-writes.sh`**. It denies VCS state changes in two families,
whoever asked for them:

- **git writes the user owns by default**: the plain `git commit`, `git add`, `git stage`, and
  `git stash` forms (except `stash list` / `stash show`). The rule
  (`../skills/brain/knowledge/coding-general.md`,
  Version control hygiene) lets the agent run a git write when the user asks in their own message or
  a workflow they started names it. This hook is for a user who wants these writes blocked anyway, a
  backstop that doesn't depend on the rule being recalled. A blocked write is reported, never worked
  around. Don't install it if you want an agent that commits.
- **`gh stack` writes**: the plain `gh stack` forms of every subcommand except `view`. By default
  stacks are created, restructured, and submitted by the user, and the agent runs a stack write only
  when the user asks for one in their own message
  (`../skills/brain/knowledge/github-pr-stacks.md`); installed, this hook denies them either way.
  `view` is the one read the detection protocol needs.

The hook reads each command two times. It denies a write that either pass finds.

- The first pass splits the command on `&&`, `||`, `;`, `|`, and newlines. Then it splits each
  statement on whitespace, so it finds `build && git add -A`.
- The second pass honors quotes and escape characters. It finds a write behind a quoted option
  value, such as `git -C '<path with spaces>' commit`.
- The second pass also ends a statement at a single `&`. It finds `sleep 1 & git commit`,
  `make |& git commit`, and the call operator of PowerShell (`& git commit`).
- The second pass reads each command two times: with its first rules, and with its later rules.
  It denies a write that either reading finds.
- In a bash command, the second pass ignores each redirection that comes before the command.
  Thus it finds `>log git commit`, `2>&1 git add .`, `>|log git commit`, and
  `true & >/dev/null git commit`.
- A redirection can hold `$(`, `${`, `$[`, a backtick, `<(`, `>(`, or an extended pattern such
  as `@(`. Then the hook cannot tell where the redirection ends.
- It then looks for a git or gh write at each later command name, to the end of the command.
  Thus it finds `>$(echo f) git commit` and `>$(echo a | cat) git commit`.
- After one such redirection, the hook examines at most 64 later command names that are not
  the first word of a statement. It denies the command at the next one.
- This rule also applies to the command string of each nested `bash -c`, `sh -c`, `zsh -c`,
  `dash -c`, and `ksh -c`.
- Windows PowerShell 5.1 does not run a command that comes after a redirection, so the rule does
  not apply to PowerShell text. PowerShell 7 is not tested.
- The second pass has a third reading for two forms. It denies a write that this reading finds.
- First form: the command string of a nested `sh -c`, `dash -c`, or `ksh -c` that holds `&>`. In
  the third reading, the `&` ends the statement. `dash` reads `&>` in this way. Thus the hook
  finds `sh -c 'true &>/dev/null git commit'`.
- For `bash -c` and `zsh -c`, the hook reads `&>` as one redirection, as those shells do.
- Second form: PowerShell text that holds `<#`. In the third reading, the hook ignores each block
  comment (`<# ... #>`) that is not in a quoted string. A comment ends the word before it.
- Thus the hook finds `<# c #> git commit`, `git 'commit'<# c #> -m x`, and
  `git -C (Get-Location)<# c #> commit`.
- Windows PowerShell 5.1 reads some `<#` as text, such as a `<#` in a line comment. Thus the hook
  does the third reading again from each later `<#`, at most 8 times.
- The hook reads a `<#` that has no `#>` after it as ordinary text. Windows PowerShell 5.1 does
  not run such a command.
- In a bash command, the hook does not decode ANSI-C quoting (`$'...'`). It denies the call when
  such a word is the command name, a git subcommand, or a word of a nested shell call.
- A variable assignment such as `IFS=$'\n'` stays allowed.
- This rule also applies to the command string of a nested `bash -c` under the `PowerShell` tool.
- In PowerShell, the second pass changes `` `n ``, `` `r ``, `` `t ``, `` `f ``, `` `v ``, and
  `` `u{...} `` into their characters. It does this in a double-quoted string and in a bare word.
- In PowerShell, a carriage return ends a statement.
- In PowerShell text, the second pass also judges each git, gh, and nested shell statement
  without its empty quoted arguments (`''` and `""`).
- Windows PowerShell 5.1, and PowerShell before 7.3, do not pass an empty argument to a
  program. Thus the hook finds `git '' commit -m x`.
- It also finds `git -C '' sub commit -m x`, `gh '' stack submit`, and
  `pwsh -cwa '' 'git commit -m x'`.
- This rule also applies to the command string of each nested `pwsh` and `powershell`.
- The rule does not apply to bash text. bash passes the empty argument, so git does not get
  `commit` as its command.
- For `powershell`, the second pass also reads a command string that has no parameter name, such
  as `powershell 'git commit'`. Windows PowerShell 5.1 runs such a string as a command.
- `pwsh` reads such a string as a file name, so the hook does not read it there.
- Both passes read `git stage` as `git add`.
- The second pass joins a line that ends in a line continuation with the next line.
- The second pass reads the command string of a nested shell again, to a maximum of three levels.
  The nested shells are `bash -c`, `sh -c`, `zsh -c`, `dash -c`, `ksh -c`, `pwsh -Command`,
  `powershell -Command`, and `pwsh -CommandWithArgs`.
- For `pwsh` and `powershell`, the hook also reads each shorter form of `-Command`, such as `-c`.
  It reads `/` and `--` as the parameter prefix.
- For the `PowerShell` tool, the escape character is the backtick. For each other tool, the escape
  character is the backslash.

git global flags are tolerated (`git -C path commit`, `git -c k=v commit`). Both passes skip the
value of each of these options: `-C`, `-c`, `--git-dir`, `--work-tree`, `--namespace`,
`--exec-path`, `--config-env`, `--attr-source`, and `--shallow-file`. Push, checkout, merge, and
the other git writes stay allowed: those happen on explicit request and still pass the permission
prompt.

### What it blocks, and what it does not

| Command                                                                      | Verdict   |
|------------------------------------------------------------------------------|-----------|
| `git commit -m x`, `git add .`, `git stash`, `git stash pop`, `git -C sub commit`, `git -C '<path with spaces>' commit`, `bash -c 'git commit -m x'`, `git stage .`, `sleep 1 & git commit -m x`, `powershell 'git commit -m x'`, `>log git commit -m x`, `sh -c 'true &>/dev/null git commit -m x'`, `<# c #> git commit -m x`, `git '' commit -m x` under the `PowerShell` tool | deny (git write the user owns) |
| `$'git' commit -m x`, `git $'commit'`, `bash -c $'git commit'` | deny (a word in ANSI-C quoting that the hook does not read) |
| `gh stack submit`, `gh stack sync`, `gh stack modify`, `gh stack init`       | deny (stack mutation)          |
| `git stash list`, `git stash show stash@{0}`                                 | **allow** (read-only stash forms) |
| `git push`, `git checkout -b x`, `git merge`                                 | **allow** (user-requested writes; the permission prompt still applies) |
| `gh stack view --json`, bare `gh stack`, `gh pr create`                      | **allow** |
| a tool call with no command that the hook can read                           | deny (the hook fails closed) |

### Known limits

The hook does not find a write in the forms below. The rule text and the permission prompt still
apply to each form.

- Locale quoting in bash (`$"..."`), and typographic quotes in PowerShell.
- A PowerShell escape sequence that the hook does not decode, such as `` `0 `` or `` `e ``.
- Text that touches a closing quote in PowerShell (`git 'commit'-m x`), or a redirection that
  touches the subcommand (`git commit>log`), or a redirection between the words of a git command
  (`git &>/dev/null commit`).
- A word before the command: a variable assignment, a keyword such as `then` or `!`, or a
  wrapper. The wrappers include `env`, `command`, `sudo`, `xargs`, `eval`,
  `Invoke-Expression`, and `Start-Process`. The dot operator of PowerShell (`. git commit`) is
  such a word too. A variable assignment hides the command also after a redirection, as in
  `>f X=1 git commit`.
- A command in parentheses, in braces, in a PowerShell script block, in a command substitution, or
  in backticks.
- A subcommand that a variable or a git alias supplies.
- A command that a shell reads from standard input or from a script file
  (`echo 'git commit' | bash`).
- A nested form other than those above: `-EncodedCommand`, `cmd /c`, another shell (`fish`,
  `busybox sh`, `wsl`, `ssh`), or a fourth nested level.
- A `powershell` call that has a Unicode dash before the parameter name, or a first word such as
  `/git` (`powershell /git commit`).
- A `-c` or `/c` token that is the value of a different `pwsh` parameter, such as
  `pwsh -WorkingDirectory /c -Command "git commit"`.
- A whitespace character other than a space, a tab, or a line break between words in PowerShell.
- A double quote inside a string that Windows PowerShell 5.1 passes to a child program.
- A quote character with no pair in a comment or a here-document. The second pass then reads the
  statements after it as quoted text.
- A write that the command string of `-CommandWithArgs` builds from its arguments.
- A `` `u{...} `` sequence for a character that is not ASCII.
- A `sh` that has no ANSI-C quoting. Such a shell and the hook read `$'` in different ways.
- An `&` inside an expansion in a git option, after an `&` between commands, such as
  `true & git -c x=$((1&2)) "commit"`.
- A here-document or a pipe that feeds `sh` or `dash`, with `&>` before a write in the text. An
  example is `sh <<'EOF'` with the line `true &>/dev/null git commit`. The third reading is
  only for a `-c` command string.
- Under the `PowerShell` tool, an argument that the hook cannot read as empty. Examples are
  `git $null commit -m x`, `git @() commit -m x`, and `git $() commit -m x`. `git $x commit -m x`
  and `git "$x" commit -m x` are examples too, when `$x` has no value. An empty here-string is
  such an argument too. Windows PowerShell 5.1, and PowerShell before 7.3, pass no argument
  there, so git runs the write. PowerShell 7 is not tested.
- Under the `PowerShell` tool, a block comment before a write, when more than 8 earlier `<#`
  are text for PowerShell. An example is nine lines `# <#` before `<# c #> git commit`.
- A redirection before the command whose operand ends in a quoted or escaped `<`, `>`, or `&`,
  such as `>a\& git commit -m x` or `>"a>" git commit -m x`. The hook reads the command name as
  one more word of the operand.
- An empty quoted word after `<<<` or `<<` before the command, such as `<<<'' git commit -m x`.
- Under the `PowerShell` tool, a `<#` that is text, after the block comment and before the
  subcommand, with a `#>` later in the command. An example is
  `<# c #> git -c user.name=a<#b commit -m x #>`.
- A nested `pwsh` or `powershell` command string that only the third reading opens, with a `<#`
  that is text before the block comment. An example is
  `<# a #> powershell -Command "echo a<#b; <# c #> git commit -m x"`. The hook reads such a
  string one time.
- A redirection before the command under PowerShell 7. That version is not tested.
- For `ksh`, the hook uses the `dash` reading of `&>`. No test of `ksh` supports this.

This list is not complete. The hook finds the forms that this section names, and no others.

The hook also has accepted false denials. The first pass ignores quotes. It denies a write that is
only text inside quotes after a separator, such as `git log --grep "a; git commit -m x"`. The
second pass reads each word after `bash -c` as a command, so it denies `bash -c 'echo "$1"' _ 'git commit'`.

The second pass has ten more accepted false denials. For each one, the message starts with
"Blocked: this command runs a git write", or it is the stack message or the ANSI-C message:

- It reads the body of a here-document and a comment as commands. It denies an unquoted `&`, `;`,
  or line break before a git write word there, such as the line `Run the build & git add it`.
  Put such text in a file with the `Write` tool, or quote the `&`.
- It denies a word in ANSI-C quoting where it must read the word. Examples are `$'echo' hi`,
  `git $'log'`, `git --git-dir=$'a b' log`, `gh -R $'o/r' pr list`, and
  `bash -c $'echo a\necho b'`. It also denies a line that starts with such a word, such as an
  element of a multi-line array or a `case` pattern. Type the real line break or tab inside
  ordinary quotes, or put the commands in a script file.
- It reads a line of a here-document that starts with `>` or `<` as a command with a
  redirection. It denies such a line when git write words follow the operand of the
  redirection. Examples are `> Run git add .`, `> - git add .`, and `> $ git commit -m x`.
  Put such text in a file with the `Write` tool.
- In such a line, a word that ends in `<`, `>`, or `&` takes the next word into the operand.
  Thus the hook also denies `> see <https://x.y> then git add`.
- It also denies such a line when the operand holds a backtick, `$(`, or `${`, and git write
  words come later. An example is a quote line with a code span and then `git add .`.
- In a `sh -c`, `dash -c`, or `ksh -c` string, it denies git write words directly after `&>` and
  a file name, such as `sh -c 'echo &>log git add'`. A `sh` that is bash runs only `echo` there.
  Under the `PowerShell` tool, after a block comment, this applies to `bash -c` and `zsh -c`
  too. It also applies to a `bash -c` or `zsh -c` string inside such a string, as in
  `sh -c 'bash -c "true &>/dev/null git commit"'`. Use `>log 2>&1` at the end of the command.
- A redirection can hold `$(`, `${`, `$[`, a backtick, `<(`, `>(`, or an extended pattern.
  After such a redirection, it denies git write words at a later place. It also denies a later
  word with ANSI-C quoting.
  Examples are `>$(mktemp) echo git commit` and `>$(mktemp) printf $'a\n'`. It also denies the
  command at later command name 65. Put the redirection at the end of the command.
- It denies git write words after a quoted or escaped first word that starts with `>` or `<`,
  such as `'>f' git commit -m x`. bash does not run a write there.
- Under the `PowerShell` tool, it denies git write words around a block comment that touches a
  word, such as `git<# c #>commit -m x`. Windows PowerShell 5.1 reads `<#` as text there and
  runs no write.
- In PowerShell text, it denies git write words after an empty quoted argument, such as
  `git '' commit -m x`, on PowerShell 7.3 or later too. By the PowerShell documentation, that
  version passes the empty argument by default, so git does not get `commit` as its command.
  The command does no useful work there. PowerShell 7 is not tested.

### Install

Same mechanics as the other shell hooks: copy the script for your OS to `~/.claude/hooks/` and add
another hook group under `hooks.PreToolUse` with matcher `Bash|PowerShell` pointing at it.
Requirements are identical (Windows `powershell.exe`; macOS/Linux `bash` + `perl` with `JSON::PP`
core). **Append** the group to the existing array; don't replace the other hooks.

Do not install the hook on a machine where runs commit under a commit grant
(`../skills/brain/knowledge/run-worktree.md`, "Where `block-vcs-writes` is installed").

**Windows** (exec-form, absolute `-File` path):

```jsonc
{
  "hooks": {
    "PreToolUse": [
      // ...existing hook groups stay as they are...
      {
        "matcher": "Bash|PowerShell",
        "hooks": [
          {
            "type": "command",
            "command": "powershell.exe",
            "args": [
              "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass",
              "-File", "C:\\Users\\<you>\\.claude\\hooks\\block-vcs-writes.ps1"
            ],
            "timeout": 10,
            "onFailure": "block"
          }
        ]
      }
    ]
  }
}
```

**macOS / Linux**:

```jsonc
{
  "hooks": {
    "PreToolUse": [
      // ...existing hook groups stay as they are...
      {
        "matcher": "Bash|PowerShell",
        "hooks": [
          { "type": "command", "command": "bash \"$HOME/.claude/hooks/block-vcs-writes.sh\"", "timeout": 10, "onFailure": "block" }
        ]
      }
    ]
  }
}
```

Then open `/hooks` and make sure that the hook is in the list, or restart Claude Code.

### Failure behavior

`block-vcs-writes` fails closed, as `block-secrets` and `guard-file-targets` do. The other four
hooks fail open.

- The hook denies a tool call when it cannot read a command from the payload. This occurs when the
  payload is empty, is not valid JSON, or has no `tool_input.command`.
- The hook also denies the tool call when it cannot complete a pass.
- Without `perl` or `JSON::PP`, the `.sh` denies each `Bash` and `PowerShell` call. Install `perl`
  with `JSON::PP`, or remove the hook group.
- Each of these denials is the usual deny JSON with exit status 0. As a result, the denial applies
  with or without `onFailure`.
- A command that is an empty string or only whitespace runs nothing, so the hook allows it.
- `"onFailure": "block"` in the snippets tells Claude Code to block the tool call when the hook
  fails. A hook fails when it exits with an error, reaches its timeout, or cannot start.
- Without `onFailure`, or on an earlier Claude Code version, the tool call proceeds when the hook
  exits with an error, reaches its timeout, or cannot start.
- `onFailure` requires Claude Code v2.1.295 or later. Make sure that your version is v2.1.295 or
  later before you add the field.
- With `onFailure`, a wrong script path or a missing `powershell.exe` blocks each `Bash` and
  `PowerShell` call until you correct the setup.
- The `.sh` starts one process for each statement in its first pass. A command with many lines can
  reach the 10-second timeout, and `onFailure` then blocks that command. The first pass of the
  `.sh` is also slow when the first word of a statement has about 100,000 characters or more (4.6
  seconds at 100,000 characters on one machine).
  The first pass of the `.ps1` also does work for each statement. In one test on one machine, a
  command of about 18,000 statements reached the 10-second timeout.
- The second pass of the `.ps1` is slow for a command that has many nested shell calls. In one
  test on one machine, a command of about 10,000 `pwsh -c` statements took about 9 seconds. When
  the hook reaches the 10-second timeout, `onFailure` blocks that command. Without `onFailure`,
  the command proceeds.
- Keep the matcher as `Bash|PowerShell`. A tool call that has no `command` gets the could-not-read
  denial.

You can tell a denial from the hook and a block from Claude Code apart:

- A denial from the hook starts with `Blocked:` and names `block-vcs-writes`. The hook read the
  call and gave a verdict, or it could not read the call.
- A denial with the text `does not read a word in ANSI-C quoting` is not a setup fault. The
  command has a `$'...'` word where the hook must read a word. Type the real line break or tab
  inside ordinary quotes, or use a script file.
- A block that has no such text comes from Claude Code. The hook exited with an error, reached its
  timeout, or did not start. Run the "Verify" commands to find the cause.

If each shell call gets the message `could not read a command from this tool call`, do these steps
in your own terminal:

1. On macOS or Linux, run `perl -MJSON::PP -e 1`. An error shows that `perl` or the module is
   missing. Install it with the package manager of your system.
2. Run the "Verify" commands. A wrong verdict there shows a damaged copy of the script. Copy the
   script from the repository again.
3. To turn the hook off, remove its group from `hooks.PreToolUse` in your settings. Then open
   `/hooks` or restart Claude Code.

### Verify

The full harness for all seven hooks runs from the repo root with `bash tools/test-hooks.sh` (on
Windows, `tools\test-hooks.ps1` runs the `.ps1` side against the same case table); the hand checks
below exercise just this one.

```bash
s=~/.claude/hooks/block-vcs-writes.sh
bash "$s" --command 'git commit -m x'       # -> git
bash "$s" --command 'git stash list'        # -> allow
bash "$s" --command 'gh stack submit'       # -> stack
bash "$s" --command 'gh stack view --json'  # -> allow
bash "$s" --command "git -C '/w/my runs' commit"   # -> git
bash "$s" --command "bash -c 'git add .'"          # -> git
bash "$s" --command 'true & git stage .'    # -> git
bash "$s" --command "\$'git' status"        # -> ansi
printf '{}' | bash "$s"                             # -> deny JSON: could not read a command
```

PowerShell: pipe a `{"tool_name":"Bash","tool_input":{"command":"git commit -m x"}}` payload into
`powershell.exe -File block-vcs-writes.ps1`; a deny prints the JSON, allow prints nothing. Escape
each backslash in a payload that you write by hand (`\\`). An invalid JSON escape makes the hook
deny the call with its could-not-read message.

Only the `.sh` has the `--command` self-test. The self-test needs `perl`, and it prints `unread`
when `perl` does not run.

The self-test reads its text as a command of the `Bash` tool. Use it to see the verdict for a
command that the hook denied.

### Tuning

The write lists are the `commit`, `add`, and `stage` group, the `stash` branch with its `list` and
`show` exception, and the `gh stack` allowlist of one (`view`). The `.ps1` has the lists in one function,
and both passes call it. The `.sh` has the lists in two places: the `classify` function for the
first pass, and the perl program for the second pass. The list of git options that take a value is
next to each write list.

To permit `git stash`, remove the `stash` branch in each place. To permit stack submission,
uninstall the hook. Make each change in both scripts.

## warn-file-size

The fifth hook, and the first of the three `PostToolUse` ones: its matcher is `Write|Edit`. The write has already
landed (a `PostToolUse` hook cannot block), so this one warns rather than denies: when a **newly
created** `.py`/`.cs`/`.rs` file is at or over its language's "worth reviewing" line tier (Python 800, C#
700, Rust 700; the tiers live in `coding-general.md` section 3), it prints a two-to-three line message
prefixed `[warn-file-size]` to stderr and exits 2, which Claude Code surfaces to the model. It is the
write-time nudge for `coding-general.md` Hard Rule 4, ahead of the diff-scoped size check each
language skill's `scripts` quality gate runs before handoff.

It is the only hook that reads file content: to count lines it opens the written file, under a byte
cap, and echoes back the count only, never any content. It stays silent for any file tracked at HEAD
(checked with `git ls-files`), so it warns on freshly created files and never nags edits to
pre-existing ones.

### What it warns on, and what it does not

A write is flagged only when all of these hold: the target has a `.py`/`.cs`/`.rs` extension, it is a
regular file (not a symlink or directory), its basename is not secret-looking (`secrets.*`,
`credentials.*`, `.env*`, `private_key*`, `master.key`), it is not tracked in git, and its line count
is at or over the language's tier.

| Write                                                                       | Verdict   |
|-----------------------------------------------------------------------------|-----------|
| a new 900-line `service.py`, 800-line `Parser.cs`, or 750-line `engine.rs`  | warn (exit 2, `[warn-file-size]` on stderr) |
| a new 200-line `service.py`; any `.md` / `.txt` / `.json` write             | **silent** (under tier, or not a gated extension) |
| an edit to a tracked 2,000-line file                                        | **silent** (tracked at HEAD, never newly created) |
| a new `secrets.py`, a `.env` write, or a missing/unreadable path            | **silent** (secret-skip, or fail-open) |

The `.rs` message adds a note that the diff-scoped gate subtracts the trailing `#[cfg(test)]` module,
so the raw count the hook reports can overstate the effective production size.

### Install

Same mechanics as the other hooks, but it registers under `hooks.PostToolUse` (not `PreToolUse`) with
matcher **`Write|Edit`**. Copy the script for your OS (`warn-file-size.ps1` on Windows,
`warn-file-size.sh` on macOS/Linux) to `~/.claude/hooks/` and add a hook group under
`hooks.PostToolUse`:

**Windows**:

```jsonc
{
  "hooks": {
    "PostToolUse": [
      {
        "matcher": "Write|Edit",
        "hooks": [
          {
            "type": "command",
            "command": "powershell.exe",
            "args": [
              "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass",
              "-File", "C:\\Users\\<you>\\.claude\\hooks\\warn-file-size.ps1"
            ],
            "timeout": 10
          }
        ]
      }
    ]
  }
}
```

**macOS / Linux**:

```jsonc
{
  "hooks": {
    "PostToolUse": [
      {
        "matcher": "Write|Edit",
        "hooks": [
          { "type": "command", "command": "bash \"$HOME/.claude/hooks/warn-file-size.sh\"", "timeout": 10 }
        ]
      }
    ]
  }
}
```

Requirements match the other hooks (Windows `powershell.exe`; macOS/Linux `bash` + `perl` with
`JSON::PP`), plus `git` on PATH; without git the hook fails open and warns nothing. The `.sh` also
uses `awk`, `head`, and `dirname`, all POSIX.

### Threshold sync

The three warn thresholds are named constants at the top of the scripts (`WARN_PY` / `WARN_CS` /
`WARN_RS` in the `.sh`, `$warn` in the `.ps1`). They mirror `SIZE_WARN_THRESHOLD` in each language
skill's `scripts` quality gate and the tiers in `coding-general.md` section 3. Retuning a tier means
changing it in all three places, so the write-time nudge and the diff-scoped gate agree. The sync is
also enforced: `tools/test-hooks.sh` extracts these constants from both hook scripts and the three
gates and cross-compares them, so a missed spot fails the harness instead of drifting silently.

### Verify

`bash tools/test-hooks.sh` covers this hook with the other six hooks, and on Windows
`tools\test-hooks.ps1` runs the `.ps1` against the same case table. The cases build real oversized
and small fixture files, since the hook grades the file it reads, and two of them pin the
secret-skip anchoring: a secret basename under a sample-named parent directory stays skipped, while
the in-basename sample form is counted. The `.sh` has a `--check`
self-test that classifies a path without JSON stdin or Claude Code:

```bash
s=~/.claude/hooks/warn-file-size.sh
bash "$s" --check new_big_module.py   # -> warn (untracked, gated extension, over tier)
bash "$s" --check small.py            # -> silent
```

Piping a `{"tool_name":"Write","tool_input":{"file_path":"..."}}` payload into the script warns with
exit 2 and a `[warn-file-size]` line on stderr, or exits 0 silently.

### Tuning

- **Thresholds:** `WARN_PY` / `WARN_CS` / `WARN_RS` (`.sh`) or `$warn` (`.ps1`); keep them in sync
  with the gates (see Threshold sync).
- **Gated extensions:** the `threshold_for` `case` (`.sh`) or the `$warn` keys (`.ps1`).
- **Byte cap:** `BYTE_CAP` / `$byteCap`, the most bytes read before counting stops.
- **Secret skip:** the `SECRET` / `SAFE` regexes (`.sh`) or `$secret` / `$safe` (`.ps1`); keep both
  scripts in sync.

The hook fails **open**: a missing `git`/`perl`, an unreadable file, a parse error, or any fault exits
0 and warns nothing, so it never interferes with a write.

## warn-writing-tells

The sixth hook, and the second `PostToolUse` one, with the same matcher as `warn-file-size`:
`Write|Edit`. It warns when the text a write just added carries a hard-banned writing tell: an
em-dash (U+2014) or a curly quote/apostrophe (U+2018, U+2019, U+201C, U+201D), per
[`../skills/brain/knowledge/writing-style.md`](../skills/brain/knowledge/writing-style.md). The
motivating gap: `tools/lint-repo` enforces the em-dash ban, but only over this repo's markdown, so
prose written into any other repo (docs, commit-message files, code comments) had no structural
backstop, and that is exactly where the tells kept resurfacing. This hook covers every repo on the
machine the hooks are installed on.

It scans only the payload the tool wrote, `tool_input.content` for `Write` and
`tool_input.new_string` for `Edit`, never the file on disk. Editing a file that already contains
em-dashes stays silent unless the added text itself carries one, which encodes the guide's "leave
existing prose alone" rule at the tool layer. It reports counts only, never content.

### What it warns on, and what it does not

| Write | Verdict |
|---|---|
| a `Write` whose `content` adds an em-dash; an `Edit` whose `new_string` adds a curly apostrophe | warn (exit 2, `[warn-writing-tells]` on stderr) |
| clean text; an `Edit` that removes a tell (`old_string` has it, `new_string` does not) | **silent** |
| a write to a skip-list file: `writing-style.md`, `lint-repo.sh`/`.ps1`, `hook-cases.tsv`, this hook pair | **silent** (those files quote or test the characters) |

One limit worth knowing: detection happens after JSON decoding, so `\u`-escaped characters in the
payload always detect; a raw multibyte character reaching the `.ps1` through a console whose input
codepage is not UTF-8 may decode wrong and stay silent (fail-open, like every other fault).

### Install

Same mechanics as `warn-file-size`: copy the script for your OS (`warn-writing-tells.ps1` on
Windows, `warn-writing-tells.sh` on macOS/Linux) to `~/.claude/hooks/` and add a **second** hook
group under `hooks.PostToolUse` with matcher `Write|Edit` pointing at it. Requirements are the
usual pair (Windows `powershell.exe`; macOS/Linux `bash` + `perl` with `JSON::PP` core), no `git`
needed, and it fails open.

### Verify

The full harness for all seven hooks covers it (`bash tools/test-hooks.sh`; on Windows,
`tools\test-hooks.ps1`). The `.sh` also has a `--text` self-test that classifies a raw string with
neither JSON nor Claude Code:

```bash
s=~/.claude/hooks/warn-writing-tells.sh
bash "$s" --text 'plain text'                    # -> silent
bash "$s" --text "$(printf 'a \342\200\224 b')"  # -> warn (an em-dash, spelled as UTF-8 bytes)
```

Piping a `{"tool_name":"Write","tool_input":{"file_path":"x.md","content":"..."}}` payload into
either script warns with exit 2 and `[warn-writing-tells]` lines on stderr, or exits 0 silently.

### Tuning

- **Character set:** the two match expressions in the Perl pass (`.sh`) or `$emDash` / `$curly`
  (`.ps1`).
- **Skip list:** the `SKIP` regex (`.sh`) or `$skip` (`.ps1`); extend it when a file legitimately
  quotes the banned characters. Keep both scripts in sync.

## compact-test-output

The seventh hook, and the first `PostToolUse` one on the shell tools: matcher `Bash|PowerShell`,
shipped as `compact-test-output.ps1` / `compact-test-output.sh`. It rewrites a test run's result
before the model reads it, through `hookSpecificOutput.updatedToolOutput`: a passing run collapses
to its summary line(s), and a run whose output carries failure indicators keeps every unrecognized
line verbatim while dropping positively identified noise (per-test pass lines, restore and build
chatter). Claude Code's own control for oversized output is `BASH_MAX_OUTPUT_LENGTH`, a size
truncation with no understanding of content: a huge passing run still spends its whole budget on
noise, and the cut is positional, so it can land on the one part that mattered. This hook cuts by
meaning instead, under one invariant: only known noise is ever dropped, so errors survive by
construction, and anything the hook cannot positively classify passes through untouched.

The replacement is an object mirroring the Bash `tool_response` shape with only `stdout` and
`stderr` rewritten; Claude Code validates that shape and uses the original output on any mismatch.
Both modes prepend a `[compact-test-output]` header naming the runner, the line counts, and the
`#keep-output` escape hatch. `PostToolUse` fires only for commands that exited 0; a nonzero exit
routes to `PostToolUseFailure`, which cannot rewrite what the model sees (the open upstream
request is anthropics/claude-code#97278), so a plain failing run passes through untouched. The
failure-shaped output this hook does filter arrives when a compound command masks the exit
(`dotnet test; echo done`, `pytest || true`) or a diagnostic rides a passing run.

Runners covered: `dotnet test` (VSTest and MTP summary shapes), `pytest` (default and `-q`
summary shapes), `cargo test` / `cargo nextest run`, and jest/vitest (via `npm`, `yarn`, or
`pnpm test`, `npx jest`, `npx vitest`).
The console line shapes are empirical, pinned by the harness's case table; a drifted pattern
degrades to pass-through, never to dropped errors.

### What it rewrites, and what it does not

| Run | Result |
|---|---|
| `dotnet test`, all passing, 200 lines of restore/build/per-test noise | rewrite: header + the `Passed!` / `Test summary:` line(s) |
| `pytest -q` / `cargo test` / `npx jest` / `npx vitest run`, all passing | rewrite: header + the summary line(s) |
| `dotnet test; echo done` where a test failed (exit masked by the `;`) | rewrite: noise dropped; failure block, summary, and `done` kept verbatim |
| a passing run with `: warning CS0618:` in the build output | rewrite: noise dropped, the warning kept (a diagnostic blocks the collapse) |
| plain failing `dotnet test` (exit 1) | **untouched** (routes to PostToolUseFailure, which cannot rewrite) |
| `dotnet test \| tail -20`, `dotnet test #keep-output`, output under 1,500 chars | **untouched** (already trimmed / escape hatch / too small to matter) |
| `go test`, `rspec`, other runners; interrupted runs; unexpected payload shapes | **untouched** (outside the runner table / fail open) |

The replacement is never larger than the original: it is a subset of the original lines plus one
header line, so the only size limit in play is Claude Code's own Bash output window
(`BASH_MAX_OUTPUT_LENGTH`, 30,000 characters by default), applied before the hook sees the output.
A failing run with a lot to say keeps all of it. A payload past 2 MB passes through unparsed
(`CTO_BYTE_CAP`): on exactly the runs where size hurts most the hook steps aside rather than
regex-churn megabytes, so if a giant run comes back unfiltered, that cap is why; raise it or pipe
the command to `tail` yourself.

### Install

Same mechanics as the other hooks, registered under `hooks.PostToolUse` with matcher
`Bash|PowerShell`. Copy the script for your OS (`compact-test-output.ps1` on Windows,
`compact-test-output.sh` on macOS/Linux) to `~/.claude/hooks/` and add the group:

**Windows**:

```jsonc
{
  "hooks": {
    "PostToolUse": [
      // ...existing hook groups stay as they are...
      {
        "matcher": "Bash|PowerShell",
        "hooks": [
          {
            "type": "command",
            "command": "powershell.exe",
            "args": [
              "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass",
              "-File", "C:\\Users\\<you>\\.claude\\hooks\\compact-test-output.ps1"
            ],
            "timeout": 10
          }
        ]
      }
    ]
  }
}
```

**macOS / Linux**:

```jsonc
{
  "hooks": {
    "PostToolUse": [
      // ...existing hook groups stay as they are...
      {
        "matcher": "Bash|PowerShell",
        "hooks": [
          { "type": "command", "command": "bash \"$HOME/.claude/hooks/compact-test-output.sh\"", "timeout": 10 }
        ]
      }
    ]
  }
}
```

Requirements match the other shell hooks (Windows `powershell.exe`; macOS/Linux `bash` + `perl`
with `JSON::PP` core), and it fails open. Confirm with `/hooks`, or restart.

### Verify

The full harness for all seven hooks covers it (`bash tools/test-hooks.sh`; on Windows,
`tools\test-hooks.ps1`). The `.sh` also has a `--filter` self-test that runs the whole pipeline on
raw text from stdin, with no JSON and no Claude Code:

```bash
s=~/.claude/hooks/compact-test-output.sh
dotnet test 2>&1 | bash "$s" --filter 'dotnet test'   # -> the replacement text
bash "$s" --filter 'dotnet test | tail -5' </dev/null # -> skip:piped
bash "$s" --filter 'dotnet test #keep-output' </dev/null  # -> skip:keep-output
bash "$s" --filter 'ls -la' </dev/null                # -> skip:no-runner
printf 'tiny\n' | bash "$s" --filter 'dotnet test'    # -> passthrough:short
```

The reason codes answer "why didn't it filter": `skip:keep-output` / `skip:piped` /
`skip:no-runner` for the command, `passthrough:short` / `passthrough:byte-cap` /
`passthrough:nothing-dropped` for the output. If collapses stop appearing after a runner upgrade,
capture one raw run and feed it to `--filter`: the reason code or unchanged text shows which
pattern no longer matches.

### Tuning

- **Runner table:** `@RUNNERS` (`.sh`) / `$runners` (`.ps1`), one entry per runner with `match`
  (the invoking statement), `spos`/`sneg` (a line proving a zero-failure run), `keep` (summary
  lines a collapse retains), `noise` (lines noise-drop removes), and `fail` (indicators that block
  a collapse). Add a runner by adding one entry to both scripts; keep every pattern line-anchored
  and free of nested quantifiers, and pin it with rows in `tools/hook-cases.tsv`.
- **Thresholds:** `CTO_MIN_CHARS` / `CTO_BYTE_CAP` (`.sh`) and `$minChars` / `$byteCap` (`.ps1`);
  keep the pairs in sync.
- **Escape hatch:** the `#keep-output` marker is a plain contains-check on the command; reword it
  in both scripts if your shell aliases collide with it.

## Protected MCP stores (guard-file-targets + block-secrets)

`guard-file-targets` and `block-secrets` each carry a `PROTECTED_STORES` tunable (`$protectedStores`
in the `.ps1`s): a regex matching the on-disk backing stores owned by MCP servers (the vault's
storage, the text-edit journal). It is empty by default, a no-op until configured, because store
locations are machine config. When set, `guard-file-targets` denies any native `Glob`/`Grep`/`Read`
whose target matches, and `block-secrets` denies any shell command naming a match, read construct or
not: the stores are tool-only (`../skills/brain/knowledge/vault-operations.md`, Hard Rules), so a
shell command naming one has no legitimate use. Set the same regex in all four scripts. This is the
portable enforcement; for a hard wall, put the store under filesystem permissions the agent's
process cannot read.

A store pattern that is not valid makes `block-secrets` deny each call. It makes
`guard-file-targets` deny each `Glob`, `Grep`, and `Read` call that names a target. Run the
"Verify" commands of both hooks after each edit.

## Full install: all seven hooks at once

For a fresh machine, copy the seven scripts for your OS into `~/.claude/hooks/`, then paste the
whole `hooks` block below into `~/.claude/settings.json` (merge it if the file already has other
keys). Each hook is its own group; every group runs on each matching tool call, a deny from any
`PreToolUse` group blocks the call, and the three `PostToolUse` groups act only after the tool
ran: two warn, one rewrites the test output the model reads. Confirm with `/hooks`, or restart
when done.

The entries of the three hooks that fail closed have `"onFailure": "block"`. Add the field only on
Claude Code v2.1.295 or later. On macOS or Linux, run `perl -MJSON::PP -e 1` before you copy the
scripts. If the command gives an error, install `perl` with `JSON::PP` first.

The block has the group of `block-vcs-writes`. On a machine where runs commit under a commit
grant, leave that group out. There the hook denies each stage and each commit, and the unit
reports `blocked` (`../skills/brain/knowledge/run-worktree.md`, "Where `block-vcs-writes` is
installed"). On a machine where no run commits, keep the group.

**Windows**:

```jsonc
{
  "hooks": {
    "PreToolUse": [
      {
        "matcher": "Bash|PowerShell",
        "hooks": [
          {
            "type": "command",
            "command": "powershell.exe",
            "args": [
              "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass",
              "-File", "C:\\Users\\<you>\\.claude\\hooks\\route-to-text-tools.ps1"
            ],
            "timeout": 10
          }
        ]
      },
      {
        "matcher": "Bash|PowerShell",
        "hooks": [
          {
            "type": "command",
            "command": "powershell.exe",
            "args": [
              "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass",
              "-File", "C:\\Users\\<you>\\.claude\\hooks\\block-secrets.ps1"
            ],
            "timeout": 10,
            "onFailure": "block"
          }
        ]
      },
      {
        "matcher": "Bash|PowerShell",
        "hooks": [
          {
            "type": "command",
            "command": "powershell.exe",
            "args": [
              "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass",
              "-File", "C:\\Users\\<you>\\.claude\\hooks\\block-vcs-writes.ps1"
            ],
            "timeout": 10,
            "onFailure": "block"
          }
        ]
      },
      {
        "matcher": "Glob|Grep|Read",
        "hooks": [
          {
            "type": "command",
            "command": "powershell.exe",
            "args": [
              "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass",
              "-File", "C:\\Users\\<you>\\.claude\\hooks\\guard-file-targets.ps1"
            ],
            "timeout": 10,
            "onFailure": "block"
          }
        ]
      }
    ],
    "PostToolUse": [
      {
        "matcher": "Write|Edit",
        "hooks": [
          {
            "type": "command",
            "command": "powershell.exe",
            "args": [
              "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass",
              "-File", "C:\\Users\\<you>\\.claude\\hooks\\warn-file-size.ps1"
            ],
            "timeout": 10
          }
        ]
      },
      {
        "matcher": "Write|Edit",
        "hooks": [
          {
            "type": "command",
            "command": "powershell.exe",
            "args": [
              "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass",
              "-File", "C:\\Users\\<you>\\.claude\\hooks\\warn-writing-tells.ps1"
            ],
            "timeout": 10
          }
        ]
      },
      {
        "matcher": "Bash|PowerShell",
        "hooks": [
          {
            "type": "command",
            "command": "powershell.exe",
            "args": [
              "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass",
              "-File", "C:\\Users\\<you>\\.claude\\hooks\\compact-test-output.ps1"
            ],
            "timeout": 10
          }
        ]
      }
    ]
  }
}
```

**macOS / Linux**:

```jsonc
{
  "hooks": {
    "PreToolUse": [
      {
        "matcher": "Bash|PowerShell",
        "hooks": [
          { "type": "command", "command": "bash \"$HOME/.claude/hooks/route-to-text-tools.sh\"", "timeout": 10 }
        ]
      },
      {
        "matcher": "Bash|PowerShell",
        "hooks": [
          { "type": "command", "command": "bash \"$HOME/.claude/hooks/block-secrets.sh\"", "timeout": 10, "onFailure": "block" }
        ]
      },
      {
        "matcher": "Bash|PowerShell",
        "hooks": [
          { "type": "command", "command": "bash \"$HOME/.claude/hooks/block-vcs-writes.sh\"", "timeout": 10, "onFailure": "block" }
        ]
      },
      {
        "matcher": "Glob|Grep|Read",
        "hooks": [
          { "type": "command", "command": "bash \"$HOME/.claude/hooks/guard-file-targets.sh\"", "timeout": 10, "onFailure": "block" }
        ]
      }
    ],
    "PostToolUse": [
      {
        "matcher": "Write|Edit",
        "hooks": [
          { "type": "command", "command": "bash \"$HOME/.claude/hooks/warn-file-size.sh\"", "timeout": 10 }
        ]
      },
      {
        "matcher": "Write|Edit",
        "hooks": [
          { "type": "command", "command": "bash \"$HOME/.claude/hooks/warn-writing-tells.sh\"", "timeout": 10 }
        ]
      },
      {
        "matcher": "Bash|PowerShell",
        "hooks": [
          { "type": "command", "command": "bash \"$HOME/.claude/hooks/compact-test-output.sh\"", "timeout": 10 }
        ]
      }
    ]
  }
}
```

After copying (and again after an OS or bash upgrade that changes `/bin/bash`), point the test harness
at the installed copies to confirm they still parse and behave, using the directory you copied them
into: `bash tools/test-hooks.sh --hooks-dir ~/.claude/hooks`.

Skipping a hook is fine (each is independent); just drop its group. If you use `block-vcs-writes`
but want the agent able to commit on some machine, leave that one group out there rather than
tuning the script.
