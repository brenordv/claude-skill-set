#!/usr/bin/env bash
# PreToolUse hook for the NATIVE Glob/Grep/Read tools: deny when the target of a file search, listing,
# or read is a secret-looking file (.env, appsettings.json, secrets.*, credentials.*, *.key/*.pem,
# master.key, .htpasswd, ...). POSIX port of guard-file-targets.ps1 (Windows uses the .ps1). JSON in/out
# is handled by Perl with JSON::PP, a core module present on stock macOS and Ubuntu, nothing to install.
#
# This is the native-tool companion to block-secrets and route-to-text-tools, which only match the
# Bash|PowerShell tools. The model can enumerate or open a secret with Glob("**/.env*") or Read(".env")
# without ever shelling out, and no shell hook watches those calls. This hook closes that seam. Unlike
# block-secrets it blocks LOCATING a secret file, not only reading it: the existence and location of a
# secret are not ours to map. It keys on the target field, so pure enumeration is denied too.
#
# Field selection per tool: Glob -> pattern + path; Grep -> glob + path (NOT pattern, which is a content
# regex, not a path); Read -> file_path. Keep the secret/safe regexes in sync with block-secrets.
#
# Fails OPEN: missing Perl/JSON::PP, a parse error, or any fault exits 0 so a legitimate call is never
# broken. Self-test:  bash guard-file-targets.sh --candidate "**/.env"
# See hooks/README.md for install and tuning.

IFS= read -r -d '' DENY_MSG <<'MSG'
Blocked: this Glob/Grep/Read targets a secret-looking file (.env, .envrc, appsettings.json, *.settings.json, secrets.*, credentials.*, secrets* and credentials* globs, *.credentials, a secrets or credentials file with no extension or with a - or _ suffix (a path or URL that ends in /secrets or /credentials counts), a name ending in secrets or credentials with a config extension, *.key, *.pem, *.pfx, *.p12, *.jks, *.keystore, *.tfvars, *.tfstate, *.p8, *.pk8, *.asc, *.gpg, *.jwk, *.jwks, *.pkcs12, *.ppk, master.key, private_key, id_rsa, id_ed25519, id_ecdsa, id_dsa, .htpasswd, .npmrc, .netrc, _netrc, .pypirc, .git-credentials, .docker/config.json, anything under .docker in a home directory, .config/gcloud, anything under .ssh/, .aws/, .gnupg/, .kube/). Seeking a secret file is off-limits, not only reading one: its existence and location are not yours to map, and opening it pulls secret material into context. If you need a non-secret sample, target its .example/.template/.sample instead. A source file that only carries the name (secrets.py, Credentials.cs) is denied too: tell the user, and do not reach it another way. A directory named secrets or credentials given as a bare path is denied too: give it a trailing slash (src/credentials/). hooks/README.md lists the accepted false denials. See brain/knowledge/text-search-operations.md.
MSG
DENY_MSG=${DENY_MSG%$'\n'}

# A file that looks like a secret. BSD-grep-safe (no \b/\w): word end is (non-word-char | end-of-line).
SECRET='(\.env([^A-Za-z0-9_]|$)|appsettings\.json|appsettings\.[A-Za-z0-9_]+\.json|secrets\.(json|yaml|yml)|credentials\.(json|yaml)|(^|[^A-Za-z0-9_])(secrets|credentials)\.(\*|\?|\{|\[|[A-Za-z0-9_]+([^A-Za-z0-9_(]|$))|\.key([^A-Za-z0-9_]|$)|\.pem([^A-Za-z0-9_]|$)|\.pfx([^A-Za-z0-9_]|$)|\.p12([^A-Za-z0-9_]|$)|\.jks([^A-Za-z0-9_]|$)|\.keystore([^A-Za-z0-9_]|$)|master\.key|private_key|\.htpasswd|(^|[^A-Za-z0-9_])\.(ssh|aws|gnupg|kube)([^-A-Za-z0-9_]|$)|\.config[/\\]gcloud|\.docker[/\\]config\.json|(^|[^A-Za-z0-9_])id_(rsa|ed25519|ecdsa|dsa)|(^|[^A-Za-z0-9_])(\.npmrc|\.netrc|_netrc|\.pypirc|\.git-credentials|\.envrc)([^A-Za-z0-9_]|$)|\.(tfvars|tfstate|p8|pk8|asc|gpg|jwk|jwks|pkcs12|ppk)([^A-Za-z0-9_]|$)|\.settings\.json|(^|[/\\])credentials([^-A-Za-z0-9_/\\]|$)|(^|[^A-Za-z0-9_])(secrets|credentials)\*|\.credentials([^A-Za-z0-9_(]|$)|(~|\$[{]?HOME[}]?"?|\$env:USERPROFILE|%USERPROFILE%|(^|[ "=<>(:])[/\\]((home|Users)[/\\][^/\\ ]+|root))[/\\]\.docker([^-A-Za-z0-9_]|$)|(^|[/\\])secrets([^-A-Za-z0-9_/\\]|$)|(^|[ "=])credentials"?( *$| *(\||&|<|>|\)|;))|(^|[/\\])(secrets|credentials)[-_][A-Za-z0-9_-]*([^-A-Za-z0-9_./\\]|$)|(^|[^A-Za-z0-9_])(cat|head|tail|less|bat|cp|tee|base64|xxd|strings|Get-Content|gc) +"?(secrets|credentials)([-_][A-Za-z0-9_-]*)?([^-A-Za-z0-9_./\\(]|$)|(secrets|credentials)\.(\*|yml|toml|ini|cfg|conf|config|properties|xml|txt|csv|enc|bak)([^A-Za-z0-9_(]|$))'
# A non-secret sample that matches a pattern above but is safe to target.
SAFE='\.(example|template|sample)([^A-Za-z0-9_]|$)'
# Backing stores owned by MCP servers (vault storage, text-edit journal): tool-only access, never
# direct file targeting. MACHINE CONFIG: set to a regex matching THIS machine's store locations,
# e.g. '\.file-vault([/\\]|$)|\.text-edit-journal([/\\]|$)'. Empty string = check disabled.
# Keep in sync with the same setting in block-secrets.
PROTECTED_STORES=''

IFS= read -r -d '' STORE_MSG <<'MSG'
Blocked: this Glob/Grep/Read targets the backing store of an MCP server (vault storage, text-edit journal, or similar). Those stores are tool-only: use the owning server's MCP tools (vault_list, vault_get, ...) instead of touching its files, and report a failing tool call rather than working around it through the filesystem. See brain/knowledge/vault-operations.md, Hard Rules.
MSG
STORE_MSG=${STORE_MSG%$'\n'}

classify() {
    local candidate="$1"
    [ -n "$candidate" ] || return
    if [ -n "$PROTECTED_STORES" ] && printf '%s' "$candidate" | grep -qiE "$PROTECTED_STORES"; then
        echo store; return
    fi
    printf '%s' "$candidate" | grep -qiE "$SECRET" || return
    printf '%s' "$candidate" | grep -qiE "$SAFE" && return
    echo secret
}

emit_deny() {
    MSG="$1" perl -MJSON::PP -e 'print encode_json({hookSpecificOutput=>{hookEventName=>"PreToolUse",permissionDecision=>"deny",permissionDecisionReason=>$ENV{MSG}}});' 2>/dev/null
}

# --- main ---
if [ "$1" = "--candidate" ]; then
    v="$(classify "$2")"
    printf '%s\n' "${v:-allow}"
    exit 0
fi

# Extract only the target fields per tool. Grep's `pattern` is a content regex, not a path, so it is
# excluded; Grep's `glob`/`path` do name targets.
candidate="$(perl -MJSON::PP -0777 -ne '
    my $d = eval { decode_json($_) }; exit unless $d;
    my $t = $d->{tool_name} // "";
    my $in = $d->{tool_input} // {};
    my @f;
    if    ($t eq "Glob") { @f = ($in->{pattern}, $in->{path}); }
    elsif ($t eq "Grep") { @f = ($in->{glob}, $in->{path}); }
    elsif ($t eq "Read") { @f = ($in->{file_path}); }
    print join(" ", grep { defined && length } @f);
' 2>/dev/null)"
[ -n "$candidate" ] || exit 0

case "$(classify "$candidate")" in
    secret) emit_deny "$DENY_MSG" ;;
    store)  emit_deny "$STORE_MSG" ;;
esac
exit 0
