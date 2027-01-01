#!/usr/bin/env bash
# PreToolUse hook for the NATIVE Glob/Grep/Read tools: deny when the target of a file search, listing,
# or read is a secret-looking file (.env, appsettings.json, secrets.*, credentials.*, *.key/*.pem,
# master.key, .htpasswd, ...). POSIX port of guard-file-targets.ps1 (Windows uses the .ps1). Perl with
# JSON::PP, a core module present on stock macOS and Ubuntu, reads the payload, so there is nothing to
# install. The script prints fixed JSON.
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
# A sample name (a name with .example, .template, or .sample) clears only itself: a secret-looking
# name in the rest of the target is denied. The hook reads each target two times, with the locale
# of the session and with the C locale, and a denial from either reading stands.
#
# Fails CLOSED: when the payload cannot be read, when Perl with JSON::PP does not run, or when
# the hook has a fault, the hook denies the call with its could-not-read message. Every path
# exits 0. "onFailure": "block" in the hook registration covers what the script cannot answer:
# a timeout and a failure to start. A call of a tool other than Glob, Grep, and Read is allowed.
# Self-test:  bash guard-file-targets.sh --candidate "**/.env"
# The self-test needs Perl only for a candidate that holds a sample suffix and a secret pattern.
# See hooks/README.md for install and tuning.

# The three denials are complete JSON objects. No message holds a double quote, a backslash, or a
# control character, so each one sits in its JSON string unescaped.
IFS= read -r -d '' SECRET_DENY <<'JSON'
{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"Blocked: this Glob/Grep/Read targets a secret-looking file (.env, .envrc, appsettings.json, *.settings.json, secrets.*, credentials.*, secrets* and credentials* globs, *.credentials, a secrets or credentials file with no extension or with a - or _ suffix (a path or URL that ends in /secrets or /credentials counts), a name ending in secrets or credentials with a config extension, *.key, *.pem, *.pfx, *.p12, *.jks, *.keystore, *.tfvars, *.tfstate, *.p8, *.pk8, *.asc, *.gpg, *.jwk, *.jwks, *.pkcs12, *.ppk, master.key, private_key, id_rsa, id_ed25519, id_ecdsa, id_dsa, .htpasswd, .npmrc, .netrc, _netrc, .pypirc, .git-credentials, .docker/config.json, anything under .docker in a home directory, .config/gcloud, anything under .ssh/, .aws/, .gnupg/, .kube/). Seeking a secret file is off-limits, not only reading one: its existence and location are not yours to map, and opening it pulls secret material into context. If you need a non-secret sample, target its .example/.template/.sample instead. A sample name clears only itself: a secret-looking name in the same pattern or path stays denied. Give the full name of the sample file, with no wildcard and no brace. If the sample file is in a secret directory such as .ssh, tell the user. A source file that only carries the name (secrets.py, Credentials.cs) is denied too: tell the user, and do not reach it another way. A directory named secrets or credentials given as a bare path is denied too: give it a trailing slash (src/credentials/). hooks/README.md lists the accepted false denials. See brain/knowledge/text-search-operations.md."}}
JSON
SECRET_DENY=${SECRET_DENY%$'\n'}

# A file that looks like a secret. BSD-grep-safe (no \b/\w): word end is (non-word-char | end-of-line).
SECRET='(\.env([^A-Za-z0-9_]|$)|appsettings\.json|appsettings\.[A-Za-z0-9_]+\.json|secrets\.(json|yaml|yml)|credentials\.(json|yaml)|(^|[^A-Za-z0-9_])(secrets|credentials)\.(\*|\?|\{|\[|[A-Za-z0-9_]+([^A-Za-z0-9_(]|$))|\.key([^A-Za-z0-9_]|$)|\.pem([^A-Za-z0-9_]|$)|\.pfx([^A-Za-z0-9_]|$)|\.p12([^A-Za-z0-9_]|$)|\.jks([^A-Za-z0-9_]|$)|\.keystore([^A-Za-z0-9_]|$)|master\.key|private_key|\.htpasswd|(^|[^A-Za-z0-9_])\.(ssh|aws|gnupg|kube)([^-A-Za-z0-9_]|$)|\.config[/\\]gcloud|\.docker[/\\]config\.json|(^|[^A-Za-z0-9_])id_(rsa|ed25519|ecdsa|dsa)|(^|[^A-Za-z0-9_])(\.npmrc|\.netrc|_netrc|\.pypirc|\.git-credentials|\.envrc)([^A-Za-z0-9_]|$)|\.(tfvars|tfstate|p8|pk8|asc|gpg|jwk|jwks|pkcs12|ppk)([^A-Za-z0-9_]|$)|\.settings\.json|(^|[/\\])credentials([^-A-Za-z0-9_/\\]|$)|(^|[^A-Za-z0-9_])(secrets|credentials)\*|\.credentials([^A-Za-z0-9_(]|$)|(~|\$[{]?HOME[}]?"?|\$env:USERPROFILE|%USERPROFILE%|(^|[ "=<>(:])[/\\]((home|Users)[/\\][^/\\ ]+|root))[/\\]\.docker([^-A-Za-z0-9_]|$)|(^|[/\\])secrets([^-A-Za-z0-9_/\\]|$)|(^|[ "=])credentials"?( *$| *(\||&|<|>|\)|;))|(^|[/\\])(secrets|credentials)[-_][A-Za-z0-9_-]*([^-A-Za-z0-9_./\\]|$)|(^|[^A-Za-z0-9_])(cat|head|tail|less|bat|cp|tee|base64|xxd|strings|Get-Content|gc) +"?(secrets|credentials)([-_][A-Za-z0-9_-]*)?([^-A-Za-z0-9_./\\(]|$)|(secrets|credentials)\.(\*|yml|toml|ini|cfg|conf|config|properties|xml|txt|csv|enc|bak)([^A-Za-z0-9_(]|$))'
# A sample suffix. A candidate with no sample suffix holds no sample name.
SAFE='\.(example|template|sample)([^A-Za-z0-9_]|$)'
# Backing stores owned by MCP servers (vault storage, text-edit journal): tool-only access, never
# direct file targeting. MACHINE CONFIG: set to a regex matching THIS machine's store locations,
# e.g. '\.file-vault([/\\]|$)|\.text-edit-journal([/\\]|$)'. Empty string = check disabled.
# Keep in sync with the same setting in block-secrets.
PROTECTED_STORES=''

IFS= read -r -d '' STORE_DENY <<'JSON'
{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"Blocked: this Glob/Grep/Read targets the backing store of an MCP server (vault storage, text-edit journal, or similar). Those stores are tool-only: use the owning server's MCP tools (vault_list, vault_get, ...) instead of touching its files, and report a failing tool call rather than working around it through the filesystem. See brain/knowledge/vault-operations.md, Hard Rules."}}
JSON
STORE_DENY=${STORE_DENY%$'\n'}

IFS= read -r -d '' UNREAD_DENY <<'JSON'
{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"Blocked: the guard-file-targets hook on this machine could not read a target from this tool call, so the hook did not judge the target and denies the call. Possible causes: the payload did not parse, a target field was missing or was not text, perl with the JSON::PP module did not run, a pattern in the script is not valid, or the hook had a fault. Tell the user to run perl -MJSON::PP -e 1 in a terminal, and to read the guard-file-targets section, Failure behavior, in hooks/README.md of the claude-skill-set repository. To turn the hook off, the user removes the guard-file-targets group from hooks.PreToolUse in the Claude Code settings and restarts Claude Code. Do not retry the call, and do not reach the same file another way."}}
JSON
UNREAD_DENY=${UNREAD_DENY%$'\n'}

# The perl program reads the payload from stdin and prints one word, a line feed, and the
# candidate: "skip" (with no candidate) for a tool other than Glob, Grep, and Read, and "ok" for
# those three. The candidate is the target fields that are defined and not empty, joined with one
# space: Glob -> pattern + path; Grep -> glob + path; Read -> file_path. Grep's pattern is a content
# regex, not a path, so it is excluded. The candidate goes out with no encode step: one byte for
# each character when every character is below U+0100, and UTF-8 otherwise.
# The program exits non-zero and prints nothing when the payload is not valid JSON, its top level
# or the tool_input of a judged tool is not an object, tool_name is missing, null, or not a
# scalar, a required field (Read file_path, Glob pattern) is missing or null, or a target field
# is not a scalar or holds a NUL.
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
exit 1 unless ref($payload) eq 'HASH';
my $tool = $payload->{tool_name};
exit 1 unless defined $tool && !ref($tool);

my @names;
my $required = '';
if    ($tool eq 'Glob') { @names = ('pattern', 'path'); $required = 'pattern'; }
elsif ($tool eq 'Grep') { @names = ('glob', 'path'); }
elsif ($tool eq 'Read') { @names = ('file_path'); $required = 'file_path'; }
else { print "skip\n"; exit 0; }

my $input = $payload->{tool_input};
exit 1 unless ref($input) eq 'HASH';
my @fields;
for my $name (@names) {
    my $value = $input->{$name};
    if (!defined $value) {
        exit 1 if $name eq $required;
        next;
    }
    exit 1 if ref($value) || index($value, "\0") >= 0;
    push @fields, $value if length $value;
}
my $candidate = join(' ', @fields);
{
    no warnings 'utf8';
    print "ok\n", $candidate;
}
PERL

# The perl program reads a text from stdin and prints it with each sample name replaced by one
# space. A sample name is a longest run of ASCII letters, digits, "_", ".", and "-" that holds a
# sample suffix: .example, .template, or .sample, in any letter case, at the end of the text or
# before an ASCII character that is not a letter, a digit, or "_". The text is bytes, so a
# character that is not ASCII is one or more bytes from \x80 to \xFF. The assertion at the start
# lets a match begin only where a run begins, which keeps the time linear on a long run.
# Keep the three suffix words in sync with SAFE.
IFS= read -r -d '' STRIP_SAMPLES <<'PERL'
BEGIN { @INC = grep { $_ ne "." } @INC }
use strict;
use warnings;

binmode(STDIN);
binmode(STDOUT);
local $/;
my $text = <STDIN>;
$text =~ s/(?<![A-Za-z0-9_.-])[A-Za-z0-9_.-]*\.(?:example|template|sample)(?![A-Za-z0-9_\x80-\xFF])[A-Za-z0-9_.-]*/ /gi;
print $text;
PERL

# Prints "allow", "secret", "store", or "error". A sample name clears only itself: when the
# candidate holds a sample suffix, the secret pattern is tested again on the candidate without its
# sample names. A grep exit status above 1 is a fault, and so is a perl exit status other than 0.
classify() {
    local candidate="$1" rc rest
    [ -n "$candidate" ] || { echo allow; return; }
    if [ -n "$PROTECTED_STORES" ]; then
        printf '%s' "$candidate" | grep -qiE "$PROTECTED_STORES" 2>/dev/null; rc=$?
        case "$rc" in
            0) echo store; return ;;
            1) ;;
            *) echo error; return ;;
        esac
    fi
    printf '%s' "$candidate" | grep -qiE "$SECRET" 2>/dev/null; rc=$?
    case "$rc" in
        0) ;;
        1) echo allow; return ;;
        *) echo error; return ;;
    esac
    printf '%s' "$candidate" | grep -qiE "$SAFE" 2>/dev/null; rc=$?
    case "$rc" in
        0) ;;
        1) echo secret; return ;;
        *) echo error; return ;;
    esac
    rest="$(printf '%s' "$candidate" | perl -e "$STRIP_SAMPLES" 2>/dev/null)"
    rc=$?
    [ "$rc" -eq 0 ] || { echo error; return; }
    printf '%s' "$rest" | grep -qiE "$SECRET" 2>/dev/null; rc=$?
    case "$rc" in
        0) echo secret ;;
        1) echo allow ;;
        *) echo error ;;
    esac
}

# Prints the verdict of two readings of the candidate. The first reading uses the locale of the
# session. When it allows, the second reading uses the C locale, where grep reads each byte as one
# character, so a byte that is not valid in the locale of the session cannot hide a name. The
# command substitution is a subshell, so the C locale ends with it. A result of "secret", "store",
# or "error" from either reading stands, and an empty result counts as "error".
judge() {
    local v
    v="$(classify "$1")"
    if [ "$v" = allow ]; then
        v="$(LC_ALL=C; export LC_ALL; classify "$1")"
    fi
    printf '%s\n' "${v:-error}"
}

NL=$'\n'

# --- main ---
if [ "$1" = "--candidate" ]; then
    judge "$2"
    exit 0
fi

out="$(perl -e "$READ_PAYLOAD" 2>/dev/null)"
status=$?
if [ "$status" -ne 0 ]; then
    printf '%s\n' "$UNREAD_DENY"
    exit 0
fi

# Command substitution strips trailing line feeds, so an empty candidate leaves only the word.
case "$out" in
    *"$NL"*) word="${out%%"$NL"*}"; candidate="${out#*"$NL"}" ;;
    *)       word="$out"; candidate="" ;;
esac

case "$word" in
    skip) exit 0 ;;
    ok)   ;;
    *)    printf '%s\n' "$UNREAD_DENY"; exit 0 ;;
esac

case "$(judge "$candidate")" in
    allow)  ;;
    secret) printf '%s\n' "$SECRET_DENY" ;;
    store)  printf '%s\n' "$STORE_DENY" ;;
    *)      printf '%s\n' "$UNREAD_DENY" ;;
esac
exit 0
