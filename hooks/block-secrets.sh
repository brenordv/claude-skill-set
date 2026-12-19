#!/usr/bin/env bash
# PreToolUse hook for the Bash and PowerShell tools: block commands that READ, WRITE, or COPY a
# file that looks like a secret (.env, appsettings.json, secrets.*, credentials.*, *.key/*.pem,
# master.key, .htpasswd, ...). POSIX port of block-secrets.ps1 (Windows uses the .ps1). JSON in/out
# is handled by Perl with JSON::PP, a core module present on stock macOS and Ubuntu, so there is
# nothing to install. Companion to route-to-text-tools (shell probing) and guard-file-targets
# (native Glob/Grep/Read); the three hooks are independent and all run on PreToolUse. This one is
# shell-only: it sees Bash|PowerShell, not the native tools, and it blocks touching a secret's
# content, not merely locating one.
#
# Fails OPEN: missing Perl/JSON::PP, a parse error, or any fault exits 0 so a legitimate command is
# never broken. Self-test:  bash block-secrets.sh --command "cat .env"
# See hooks/README.md for install and tuning.

IFS= read -r -d '' DENY_MSG <<'MSG'
Blocked: this command reads, writes, or copies a file matching a secret-file pattern (.env, .envrc, appsettings.json, *.settings.json, secrets.*, credentials.*, secrets* and credentials* globs, *.credentials, a secrets or credentials file with no extension or with a - or _ suffix (a path or URL that ends in /secrets or /credentials counts), a name ending in secrets or credentials with a config extension, *.key, *.pem, *.pfx, *.p12, *.jks, *.keystore, *.tfvars, *.tfstate, *.p8, *.pk8, *.asc, *.gpg, *.jwk, *.jwks, *.pkcs12, *.ppk, master.key, private_key, id_rsa, id_ed25519, id_ecdsa, id_dsa, .htpasswd, .npmrc, .netrc, _netrc, .pypirc, .git-credentials, .docker/config.json, anything under .docker in a home directory, .config/gcloud, anything under .ssh/, .aws/, .gnupg/, .kube/), which would pull secret material into context or alter a secret file. If you need a non-secret sample, point at its .example/.template/.sample. If the target is a source file that only carries the name (secrets.py, Credentials.cs), tell the user and do not reach it another way. If the target is a directory named secrets or credentials, give it a trailing slash; if it is a file, tell the user. If the command only mentions the name (prose that ends in credentials before a pipe or a redirect, a .credentials member in inline code, a branch or URL that carries the name), rephrase it or put the text in a file; hooks/README.md lists the accepted false denials. If the command only passes a key or config path to a tool (ssh -i, scp -i, kubectl --kubeconfig, terraform -var-file) and carries a redirect, a pipe to tee, or a reader word such as tail or cp, run it without that part or tell the user. If this is inline code that names secrets.<name> or credentials.<name> with no call, rephrase it or put the code in a file. For reads of other, non-secret files prefer the text-search MCP, which withholds secret-shaped content on its own. Locating or enumerating secret files is equally off-limits, not only reading them; the ban is on seeking a secret, and the native Glob/Grep/Read tools are covered by the guard-file-targets hook. See brain/knowledge/text-search-operations.md.
MSG
DENY_MSG=${DENY_MSG%$'\n'}

# A file that looks like a secret. BSD-grep-safe (no \b/\w): word end is (non-word-char | end-of-line).
SECRET='(\.env([^A-Za-z0-9_]|$)|appsettings\.json|appsettings\.[A-Za-z0-9_]+\.json|secrets\.(json|yaml|yml)|credentials\.(json|yaml)|(^|[^A-Za-z0-9_])(secrets|credentials)\.(\*|\?|\{|\[|[A-Za-z0-9_]+([^A-Za-z0-9_(]|$))|\.key([^A-Za-z0-9_]|$)|\.pem([^A-Za-z0-9_]|$)|\.pfx([^A-Za-z0-9_]|$)|\.p12([^A-Za-z0-9_]|$)|\.jks([^A-Za-z0-9_]|$)|\.keystore([^A-Za-z0-9_]|$)|master\.key|private_key|\.htpasswd|(^|[^A-Za-z0-9_])\.(ssh|aws|gnupg|kube)([^-A-Za-z0-9_]|$)|\.config[/\\]gcloud|\.docker[/\\]config\.json|(^|[^A-Za-z0-9_])id_(rsa|ed25519|ecdsa|dsa)|(^|[^A-Za-z0-9_])(\.npmrc|\.netrc|_netrc|\.pypirc|\.git-credentials|\.envrc)([^A-Za-z0-9_]|$)|\.(tfvars|tfstate|p8|pk8|asc|gpg|jwk|jwks|pkcs12|ppk)([^A-Za-z0-9_]|$)|\.settings\.json|(^|[/\\])credentials([^-A-Za-z0-9_/\\]|$)|(^|[^A-Za-z0-9_])(secrets|credentials)\*|\.credentials([^A-Za-z0-9_(]|$)|(~|\$[{]?HOME[}]?"?|\$env:USERPROFILE|%USERPROFILE%|(^|[ "=<>(:])[/\\]((home|Users)[/\\][^/\\ ]+|root))[/\\]\.docker([^-A-Za-z0-9_]|$)|(^|[/\\])secrets([^-A-Za-z0-9_/\\]|$)|(^|[ "=])credentials"?( *$| *(\||&|<|>|\)|;))|(^|[/\\])(secrets|credentials)[-_][A-Za-z0-9_-]*([^-A-Za-z0-9_./\\]|$)|(^|[^A-Za-z0-9_])(cat|head|tail|less|bat|cp|tee|base64|xxd|strings|Get-Content|gc) +"?(secrets|credentials)([-_][A-Za-z0-9_-]*)?([^-A-Za-z0-9_./\\(]|$)|(secrets|credentials)\.(\*|yml|toml|ini|cfg|conf|config|properties|xml|txt|csv|enc|bak)([^A-Za-z0-9_(]|$))'
# A non-secret sample that matches a pattern above but is safe to read.
SAFE='\.(example|template|sample)([^A-Za-z0-9_]|$)'
# The command reads file content, writes it (tee, redirection either direction), copies it, or
# exfiltrates it.
READEXFIL='((cat|head|tail|less|more|type|Get-Content|bat|sed|awk|source|tee)[[:space:]]|(^|[[:space:]])\.[[:space:]]|cp[[:space:]]|copy[[:space:]]|[<>]|curl.*-d.*@|xargs)'
# Backing stores owned by MCP servers (vault storage, text-edit journal): tool-only access. Any
# shell command naming the store path is denied, no read construct required, because the store has
# no legitimate shell use. MACHINE CONFIG: set to a regex matching THIS machine's store locations,
# e.g. '\.file-vault([/\\]|$)|\.text-edit-journal([/\\]|$)'. Empty string = check disabled.
# Keep in sync with the same setting in guard-file-targets.
PROTECTED_STORES=''

IFS= read -r -d '' STORE_MSG <<'MSG'
Blocked: this command targets the backing store of an MCP server (vault storage, text-edit journal, or similar). Those stores are tool-only: use the owning server's MCP tools (vault_list, vault_get, ...) instead of touching its files, and report a failing tool call rather than working around it through the filesystem. See brain/knowledge/vault-operations.md, Hard Rules.
MSG
STORE_MSG=${STORE_MSG%$'\n'}

classify() {
    local command="$1"
    if [ -n "$PROTECTED_STORES" ] && printf '%s' "$command" | grep -qiE "$PROTECTED_STORES"; then
        echo store; return
    fi
    printf '%s' "$command" | grep -qiE "$SECRET" || return
    printf '%s' "$command" | grep -qiE "$SAFE" && return
    printf '%s' "$command" | grep -qiE "$READEXFIL" && { echo secret; return; }
}

emit_deny() {
    MSG="$1" perl -MJSON::PP -e 'print encode_json({hookSpecificOutput=>{hookEventName=>"PreToolUse",permissionDecision=>"deny",permissionDecisionReason=>$ENV{MSG}}});' 2>/dev/null
}

# --- main ---
if [ "$1" = "--command" ]; then
    v="$(classify "$2")"
    printf '%s\n' "${v:-allow}"
    exit 0
fi

cmd="$(perl -MJSON::PP -0777 -ne 'my $d=eval{decode_json($_)}; exit unless $d; my $c=$d->{tool_input}{command}; print $c if defined $c;' 2>/dev/null)"
[ -n "$cmd" ] || exit 0

case "$(classify "$cmd")" in
    secret) emit_deny "$DENY_MSG" ;;
    store)  emit_deny "$STORE_MSG" ;;
esac
exit 0
