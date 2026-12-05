#!/usr/bin/env bash
# PreToolUse hook for the Bash and PowerShell tools: block VCS state changes for a user who wants
# them blocked whoever asks. Two families: git writes the user owns (commit, add, stash except
# list/show), and every `gh stack` subcommand other than `view` (stack creation/mutation is the
# user's responsibility).
# POSIX port of block-vcs-writes.ps1 (Windows uses the .ps1). JSON in/out is handled by Perl with
# JSON::PP, a core module present on stock macOS and Ubuntu, so there is nothing to install.
#
# route-to-text-tools routes read-only git to the git-ops MCP and deliberately allows all git
# writes. This hook, once installed, denies the plain `git commit`, `git add`, and `git stash` forms
# even when the user asked the agent for them. Don't install it if you want the agent making commits.
# Other git writes (push, checkout, merge, ...) are untouched; those happen on explicit request and
# still pass the permission prompt.
#
# Fails OPEN: missing Perl/JSON::PP, a parse error, or any fault exits 0 so a legitimate command is
# never broken. Self-test:  bash block-vcs-writes.sh --command "git commit -m x"
# See hooks/README.md for install and tuning.

set -f  # no glob expansion while tokenizing untrusted command text

IFS= read -r -d '' GIT_MSG <<'MSG'
Blocked: this command runs a git write (commit, add, or stash), and the block-vcs-writes hook on this machine denies those whoever asked. While it is installed: never stage, never commit, never stash; leave the working tree exactly as your file edits made it, tell the user the write was blocked, and do not reach the same write another way. The user runs it or removes the hook. Read-only inspection goes through the git-ops MCP. See brain/knowledge/coding-general.md, Version Control Hygiene.
MSG
GIT_MSG=${GIT_MSG%$'\n'}

IFS= read -r -d '' STACK_MSG <<'MSG'
Blocked: every gh stack subcommand except 'view' creates, restructures, or submits PR stacks, and the block-vcs-writes hook on this machine denies the plain gh stack forms of those whoever asked. By default stack management is the user's responsibility; while the hook is installed the only permitted call is 'gh stack view' (stack detection). Tell the user the write was blocked, and do not reach it another way. See brain/knowledge/github-pr-stacks.md, Hard Rules.
MSG
STACK_MSG=${STACK_MSG%$'\n'}

lower() { printf '%s' "$1" | tr 'A-Z' 'a-z'; }

# Prints "git", "stack", or nothing. A write anywhere in the command (any statement or pipeline
# stage) counts.
classify() {
    local command="$1" frags frag lead sub next i
    frags="${command//&&/$'\n'}"
    frags="${frags//||/$'\n'}"
    frags="${frags//;/$'\n'}"
    frags="${frags//|/$'\n'}"
    while IFS= read -r frag; do
        # shellcheck disable=SC2086
        set -- $frag
        [ $# -ge 1 ] || continue
        lead="${1##*/}"; lead="${lead%.exe}"; lead="$(lower "$lead")"
        if [ "$lead" = git ]; then
            shift
            while [ $# -ge 1 ]; do
                case "$1" in
                    -C|-c|--git-dir|--work-tree|--namespace|--exec-path)
                        if [ $# -ge 2 ]; then shift 2; else shift; fi ;;
                    -*) shift ;;
                    *) break ;;
                esac
            done
            [ $# -ge 1 ] || continue
            sub="$(lower "$1")"
            case "$sub" in
                commit|add) echo git; return ;;
                stash)
                    next=""; [ $# -ge 2 ] && next="$(lower "$2")"
                    case "$next" in
                        list|show) ;;
                        *) echo git; return ;;
                    esac ;;
            esac
        elif [ "$lead" = gh ]; then
            shift
            while [ $# -ge 1 ]; do case "$1" in -*) shift ;; *) break ;; esac; done
            if [ $# -ge 1 ] && [ "$(lower "$1")" = stack ]; then
                shift
                while [ $# -ge 1 ]; do case "$1" in -*) shift ;; *) break ;; esac; done
                if [ $# -ge 1 ] && [ "$(lower "$1")" != view ]; then
                    echo stack; return
                fi
            fi
        fi
    done <<EOF
$frags
EOF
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
    git)   emit_deny "$GIT_MSG" ;;
    stack) emit_deny "$STACK_MSG" ;;
esac
exit 0
