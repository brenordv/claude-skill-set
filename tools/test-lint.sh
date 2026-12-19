#!/usr/bin/env bash
# Failing-case harness for tools/lint-repo.sh; tools/test-lint.ps1 runs the same cases, and one
# of its own, against tools/lint-repo.ps1. The repo's own lint run only sees a clean tree, so nothing else executes a
# [hidden] finding line or the arm that reports a failed file listing. The lint takes the
# directory above its own as the repo root, so this harness copies it into a scratch directory
# and runs the copy three times:
#
#   1. no-git:   the root holds no .git and sits inside another git work tree, where git by
#                itself would list nothing and succeed. Expect the listing finding, exit 1.
#   2. findings: a git repository whose tracked files hold characters from the [hidden] set,
#                beside files the check stays silent on. Expect exactly the lines below, exit 1.
#   3. bad-git:  .git replaced by a file git rejects. Expect the listing finding, exit 1.
#
# Fixture bytes are written with printf escapes, so this file stays ASCII and passes the check it
# tests. The cases are declared here and again in test-lint.ps1 on purpose; keep both in sync.
#
#   bash tools/test-lint.sh
#
# Exit codes: 0 all cases green, 1 a case failed, 2 harness/setup error.

: "${BASH:?test-lint: must run under bash (BASH is unset)}"
set -u

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
LINT="$SCRIPT_DIR/lint-repo.sh"
[ -f "$LINT" ] || { printf 'test-lint: lint script not found: %s\n' "$LINT" >&2; exit 2; }
command -v git >/dev/null 2>&1 || { printf 'test-lint: git not found on PATH\n' >&2; exit 2; }

SCRATCH="$(mktemp -d)" || { printf 'test-lint: mktemp failed\n' >&2; exit 2; }
trap 'rm -rf "$SCRATCH"' EXIT
OUTER="$SCRATCH/outer"
ROOT="$OUTER/repo"

setup() {
    "$@" > "$SCRATCH/setup.txt" 2>&1 && return 0
    printf 'test-lint: setup failed: %s\n' "$*" >&2
    cat "$SCRATCH/setup.txt" >&2
    exit 2
}

setup mkdir -p "$ROOT/tools" "$ROOT/sub dir"
setup git -C "$OUTER" init -q
setup cp "$LINT" "$ROOT/tools/lint-repo.sh"

FAILCOUNT=0
MESSAGE='[hidden] bidirectional control, zero-width, or tag character'
ZERO='[hidden] zero byte in a text file (re-save it as UTF-8)'
LISTING='lint-repo: [hidden] could not list files (git ls-files failed)'
FINDINGS='lint-repo: findings above'
RTL=$'\xe2\x80\xae'

show() { printf '%s\n' "$1" | LC_ALL=C sed "s/$RTL/<U+202E>/g"; }

run_case() {
    # $1 = case name, $2 = expected exit status, $3 = expected stdout lines in any order.
    rc_want="$2"
    want="$(printf '%s\n' "$3" | LC_ALL=C sort)"
    got="$("$BASH" "$ROOT/tools/lint-repo.sh" 2> "$SCRATCH/stderr.txt")"
    rc_got=$?
    got="$(printf '%s\n' "$got" | LC_ALL=C sort)"
    reason=''
    if [ "$rc_got" -ne "$rc_want" ]; then
        reason='exit'
    elif [ "$got" != "$want" ]; then
        reason='lines'
    fi
    if [ -n "$reason" ]; then
        FAILCOUNT=$((FAILCOUNT + 1))
        printf 'tools/lint-repo.sh: [lint-case] case "%s": %s: expected exit %s with:\n' "$1" "$reason" "$rc_want"
        show "$want"
        printf '    got exit %s with:\n' "$rc_got"
        show "$got"
        printf '    stderr: %s\n' "$(tr '\n' ' ' < "$SCRATCH/stderr.txt")"
    fi
}

run_case 'no-git' 1 "$LISTING
$FINDINGS"

setup git -C "$ROOT" init -q
printf 'plain\n\xe2\x80\xae rtl override\n\xe2\x81\xa6 isolate\n' > "$ROOT/bidi.txt"
printf 'zero\xe2\x80\x8bwidth\n' > "$ROOT/zero-width.txt"
printf 'plain\ntag \xf3\xa0\x81\x81\n' > "$ROOT/tag.txt"
printf 'a\xef\xbb\xbfb\n' > "$ROOT/bom-mid.txt"
printf 'mark \xe2\x80\x8f\n' > "$ROOT/sub dir/deep file.md"
printf 'joiner \xe2\x80\x8d\n' > "$ROOT/-dash.txt"
printf 'clean\n' > "$ROOT/na${RTL}me.txt"
printf '\xef\xbb\xbfleading mark only\n' > "$ROOT/bom-lead.txt"
# binary.bin holds a zero byte under a name with no text suffix, so it is skipped whatever else
# it holds. The four files after it hold one under a text name: each is a finding, zero.txt is
# still read for the hidden character on its second line, and NOTES.MD shows that the suffix
# matches in any letter case.
printf '\xe2\x80\xae\000binary\n' > "$ROOT/binary.bin"
printf 'plain\n\xe2\x80\xae after\000zero\n' > "$ROOT/zero.txt"
printf '{"a":"\000"}\n' > "$ROOT/zero-only.json"
printf 'root = true\000\n' > "$ROOT/sub dir/.editorconfig"
printf 'upper\000case\n' > "$ROOT/NOTES.MD"
printf '\xe2\x80\x8a \xe2\x80\x90 \xe2\x80\xa9 \xe2\x80\xaf \xe2\x81\xa1 \xe2\x81\xa5 \xe2\x81\xaa \xef\xbb\xbe \xf3\xa0\x82\x80\n' > "$ROOT/neighbours.txt"
setup git -C "$ROOT" -c core.autocrlf=false add -A
printf '\xe2\x80\xae\n' > "$ROOT/untracked.txt"

run_case 'findings' 1 "-dash.txt:1: $MESSAGE
bidi.txt:2: $MESSAGE
bidi.txt:3: $MESSAGE
bom-mid.txt:1: $MESSAGE
sub dir/deep file.md:1: $MESSAGE
tag.txt:2: $MESSAGE
zero-width.txt:1: $MESSAGE
NOTES.MD: $ZERO
sub dir/.editorconfig: $ZERO
zero-only.json: $ZERO
zero.txt: $ZERO
zero.txt:2: $MESSAGE
na${RTL}me.txt: $MESSAGE in the file name
$FINDINGS"

setup rm -rf "$ROOT/.git"
printf 'gitdir: no-such-directory\n' > "$ROOT/.git"

run_case 'bad-git' 1 "$LISTING
$FINDINGS"

printf 'test-lint: 3 cases, %s failed\n' "$FAILCOUNT"
[ "$FAILCOUNT" -eq 0 ] || exit 1
exit 0
