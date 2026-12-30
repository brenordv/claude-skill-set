#!/usr/bin/env bash
# PreToolUse hook for the Bash and PowerShell tools: block commands that READ, WRITE, or COPY a
# file that looks like a secret (.env, appsettings.json, secrets.*, credentials.*, *.key/*.pem,
# master.key, .htpasswd, ...). POSIX port of block-secrets.ps1 (Windows uses the .ps1). Perl with
# JSON::PP, a core module present on stock macOS and Ubuntu, reads the payload, so there is
# nothing to install. The script prints fixed JSON. Companion to route-to-text-tools (shell
# probing) and guard-file-targets (native Glob/Grep/Read); the three hooks are independent and all run on PreToolUse. This one is
# shell-only: it sees Bash|PowerShell, not the native tools, and it blocks touching a secret's
# content, not merely locating one.
#
# Fails CLOSED: when the payload cannot be read, when Perl with JSON::PP does not run, or when
# the hook has a fault, the hook denies the call with its could-not-read message. Every path
# exits 0. "onFailure": "block" in the hook registration covers what the script cannot answer:
# a timeout and a failure to start.
# Self-test:  bash block-secrets.sh --command "cat .env"
# See hooks/README.md for install and tuning.

# The three denials are complete JSON objects. No message holds a double quote, a backslash, or a
# control character, so each one sits in its JSON string unescaped.
IFS= read -r -d '' SECRET_DENY <<'JSON'
{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"Blocked: this command reads, writes, or copies a file matching a secret-file pattern (.env, .envrc, appsettings.json, *.settings.json, secrets.*, credentials.*, secrets* and credentials* globs, *.credentials, a secrets or credentials file with no extension or with a - or _ suffix (a path or URL that ends in /secrets or /credentials counts), a name ending in secrets or credentials with a config extension, *.key, *.pem, *.pfx, *.p12, *.jks, *.keystore, *.tfvars, *.tfstate, *.p8, *.pk8, *.asc, *.gpg, *.jwk, *.jwks, *.pkcs12, *.ppk, master.key, private_key, id_rsa, id_ed25519, id_ecdsa, id_dsa, .htpasswd, .npmrc, .netrc, _netrc, .pypirc, .git-credentials, .docker/config.json, anything under .docker in a home directory, .config/gcloud, anything under .ssh/, .aws/, .gnupg/, .kube/), which would pull secret material into context or alter a secret file. If you need a non-secret sample, point at its .example/.template/.sample. If the target is a source file that only carries the name (secrets.py, Credentials.cs), tell the user and do not reach it another way. If the target is a directory named secrets or credentials, give it a trailing slash; if it is a file, tell the user. If the command only mentions the name (prose that ends in credentials before a pipe or a redirect, a .credentials member in inline code, a branch or URL that carries the name), rephrase it or put the text in a file; hooks/README.md lists the accepted false denials. If the command only passes a key or config path to a tool (ssh -i, scp -i, kubectl --kubeconfig, terraform -var-file) and carries a redirect, a pipe to tee, or a reader word such as tail or cp, run it without that part or tell the user. If this is inline code that names secrets.<name> or credentials.<name> with no call, rephrase it or put the code in a file. For reads of other, non-secret files prefer the text-search MCP, which withholds secret-shaped content on its own. Locating or enumerating secret files is equally off-limits, not only reading them; the ban is on seeking a secret, and the native Glob/Grep/Read tools are covered by the guard-file-targets hook. See brain/knowledge/text-search-operations.md."}}
JSON
SECRET_DENY=${SECRET_DENY%$'\n'}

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

IFS= read -r -d '' STORE_DENY <<'JSON'
{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"Blocked: this command targets the backing store of an MCP server (vault storage, text-edit journal, or similar). Those stores are tool-only: use the owning server's MCP tools (vault_list, vault_get, ...) instead of touching its files, and report a failing tool call rather than working around it through the filesystem. See brain/knowledge/vault-operations.md, Hard Rules."}}
JSON
STORE_DENY=${STORE_DENY%$'\n'}

IFS= read -r -d '' UNREAD_DENY <<'JSON'
{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"Blocked: the block-secrets hook on this machine could not read a command from this tool call, so the hook did not judge the command and denies the call. Possible causes: the payload did not parse or carried no command text, perl with the JSON::PP module did not run, a pattern in the script is not valid, or the hook had a fault. Tell the user to run perl -MJSON::PP -e 1 in a terminal, and to read the block-secrets section, Failure behavior, in hooks/README.md of the claude-skill-set repository. To turn the hook off, the user removes the block-secrets group from hooks.PreToolUse in the Claude Code settings and restarts Claude Code. Do not retry the call, and do not reach the same command another way."}}
JSON
UNREAD_DENY=${UNREAD_DENY%$'\n'}

# The perl program reads the payload from stdin and prints the word "ok", a line feed, and the
# command. The command goes out with no encode step: one byte for each character when every
# character is below U+0100, and UTF-8 otherwise. The program exits non-zero and prints nothing
# when the payload is not valid JSON, its top level or its tool_input is not an object, the
# command is missing, null, or not a scalar, or the command holds a NUL.
# The hook runs in the session directory, so the BEGIN line makes perl load its modules from its
# own directories only.
IFS= read -r -d '' READ_PAYLOAD <<'PERL'
BEGIN { @INC = grep { $_ ne "." } @INC }
use strict;
use warnings;
use JSON::PP;

binmode(STDIN);
binmode(STDOUT);
local $/;
my $payload = decode_json(scalar <STDIN>);
exit 1 unless ref($payload) eq 'HASH' && ref($payload->{tool_input}) eq 'HASH';
my $command = $payload->{tool_input}{command};
exit 1 unless defined $command && !ref($command);
exit 1 if index($command, "\0") >= 0;
{
    no warnings 'utf8';
    print "ok\n", $command;
}
PERL

# Prints "allow", "secret", "store", or "error". A grep exit status above 1 is a fault.
classify() {
    local command="$1" rc
    if [ -n "$PROTECTED_STORES" ]; then
        printf '%s' "$command" | grep -qiE "$PROTECTED_STORES" 2>/dev/null; rc=$?
        case "$rc" in
            0) echo store; return ;;
            1) ;;
            *) echo error; return ;;
        esac
    fi
    printf '%s' "$command" | grep -qiE "$SECRET" 2>/dev/null; rc=$?
    case "$rc" in
        0) ;;
        1) echo allow; return ;;
        *) echo error; return ;;
    esac
    printf '%s' "$command" | grep -qiE "$SAFE" 2>/dev/null; rc=$?
    case "$rc" in
        0) echo allow; return ;;
        1) ;;
        *) echo error; return ;;
    esac
    printf '%s' "$command" | grep -qiE "$READEXFIL" 2>/dev/null; rc=$?
    case "$rc" in
        0) echo secret ;;
        1) echo allow ;;
        *) echo error ;;
    esac
}

NL=$'\n'

# --- main ---
if [ "$1" = "--command" ]; then
    v="$(classify "$2")"
    printf '%s\n' "${v:-error}"
    exit 0
fi

out="$(perl -e "$READ_PAYLOAD" 2>/dev/null)"
status=$?
if [ "$status" -ne 0 ]; then
    printf '%s\n' "$UNREAD_DENY"
    exit 0
fi

# Command substitution strips trailing line feeds, so an empty command leaves only the word.
case "$out" in
    *"$NL"*) word="${out%%"$NL"*}"; cmd="${out#*"$NL"}" ;;
    *)       word="$out"; cmd="" ;;
esac

if [ "$word" != ok ]; then
    printf '%s\n' "$UNREAD_DENY"
    exit 0
fi

case "$(classify "$cmd")" in
    allow)  ;;
    secret) printf '%s\n' "$SECRET_DENY" ;;
    store)  printf '%s\n' "$STORE_DENY" ;;
    *)      printf '%s\n' "$UNREAD_DENY" ;;
esac
exit 0
