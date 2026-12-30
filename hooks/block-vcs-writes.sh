#!/usr/bin/env bash
# PreToolUse hook for the Bash and PowerShell tools: block VCS state changes for a user who wants
# them blocked whoever asks. Two families: git writes the user owns (commit, add, stash except
# list/show), and every `gh stack` subcommand other than `view` (stack creation/mutation is the
# user's responsibility).
# POSIX port of block-vcs-writes.ps1 (Windows uses the .ps1). JSON input is handled by Perl with
# JSON::PP, a core module present on stock macOS and Ubuntu, so there is nothing to install. The
# second pass runs in the same perl process that decodes the payload.
#
# route-to-text-tools routes read-only git to the git-ops MCP and deliberately allows all git
# writes. This hook, once installed, denies `git commit`, `git add`, and `git stash` (and the
# `gh stack` writes) even when the user asked the agent for them. It reads each command twice:
# once split on whitespace, and once with quotes, escape characters, and line continuations
# honored, where the command string of a nested `bash -c` or `pwsh -Command` is read again, up to
# three levels deep. A write that either pass finds is denied. Wrapper words, aliases, and the
# other forms listed in hooks/README.md are not read. Don't install it if you want the agent
# making commits. Other git writes (push, checkout, merge, ...) are untouched; those happen on
# explicit request and still pass the permission prompt.
#
# Fails CLOSED: when no command can be read from the payload, when Perl with JSON::PP does not
# run, or when a pass cannot finish, the hook denies the call with its could-not-read message.
# Every path exits 0. "onFailure": "block" in the hook registration covers what the script cannot
# answer: a timeout and a failure to start.
# Self-test:  bash block-vcs-writes.sh --command "git commit -m x"
# See hooks/README.md for install and tuning.

set -f  # no glob expansion while tokenizing untrusted command text

# The three denials are complete JSON objects. No message holds a double quote, a backslash, or a
# control character, so each one sits in its JSON string unescaped.
IFS= read -r -d '' GIT_DENY <<'JSON'
{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"Blocked: this command runs a git write (commit, add, or stash), and the block-vcs-writes hook on this machine denies those whoever asked. While it is installed: never stage, never commit, never stash; leave the working tree exactly as your file edits made it, tell the user the write was blocked, and do not reach the same write another way. The user runs it or removes the hook. Read-only inspection goes through the git-ops MCP. See brain/knowledge/coding-general.md, Version control hygiene."}}
JSON
GIT_DENY=${GIT_DENY%$'\n'}

IFS= read -r -d '' STACK_DENY <<'JSON'
{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"Blocked: every gh stack subcommand except 'view' creates, restructures, or submits PR stacks, and the block-vcs-writes hook on this machine denies the plain gh stack forms of those whoever asked. By default stack management is the user's responsibility; while the hook is installed the only permitted call is 'gh stack view' (stack detection). Tell the user the write was blocked, and do not reach it another way. See brain/knowledge/github-pr-stacks.md, Hard Rules."}}
JSON
STACK_DENY=${STACK_DENY%$'\n'}

IFS= read -r -d '' UNREAD_DENY <<'JSON'
{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"Blocked: the block-vcs-writes hook on this machine could not read a command from this tool call, so the hook did not judge the command and denies the call whoever asked. Possible causes: the payload did not parse or carried no command, perl with the JSON::PP module did not run, or the hook had a fault. Tell the user to run perl -MJSON::PP -e 1 in a terminal and to read hooks/README.md, block-vcs-writes, Failure behavior. Do not retry the call, and do not reach the same command another way. The user fixes the setup or removes the hook."}}
JSON
UNREAD_DENY=${UNREAD_DENY%$'\n'}

# The perl program reads the payload from stdin (or, with the argument "env", the command text
# from BVW_COMMAND), runs the second pass, and prints one verdict word ("git", "stack", or
# "-"), a line feed, and the command as UTF-8 bytes. It exits non-zero and prints nothing when the
# payload is not valid JSON, holds no command string, or holds a command with a NUL byte.
#
# The second pass scans the command one time, left to right, as bytes:
#   - Statements end at &&, ||, ;, |, and a line feed, only outside quotes. A single & is an
#     ordinary character. Tokens end at a space, a tab, and a carriage return, only outside quotes.
#   - A quoted span joins the token it touches and starts a token even when the span is empty. The
#     two quote characters are dropped. A quote of the other kind inside a span is kept. A span
#     still open at the end of the text closes there. An escape character at the end of the text
#     is dropped.
#   - Bash mode (every tool but PowerShell, and each nested POSIX shell string): the escape
#     character is the backslash. Outside quotes, a backslash and a line feed are both dropped,
#     and a backslash before any other character is dropped while that character is kept as an
#     ordinary character. A single-quoted span is literal. Inside double quotes a backslash
#     escapes only $, the backtick, the double quote, the backslash, and a line feed.
#   - PowerShell mode (the PowerShell tool, and each nested pwsh or powershell string): the escape
#     character is the backtick, and a backslash is an ordinary character. Outside quotes, a
#     backtick and a line break (LF or CR LF) are all dropped. Inside double quotes a backtick is
#     dropped and the next character is kept, a line break included. A doubled quote inside a
#     span of the same kind is one literal quote.
#   - Nested shell strings: for bash, sh, zsh, dash, and ksh, each token after the first option
#     that is one dash and letters with a lower-case c is read again in bash mode. For pwsh and
#     powershell, the tokens after the first -Command parameter, joined with spaces, are read
#     again in PowerShell mode. The parameter is a token that starts with --, -, or / and whose
#     rest is c or a longer prefix of command, in any case. The payload's command is level 0,
#     nested text is read at levels 1 to 3, and a shell string found at level 3 is not read.
#
# The hook runs in the session directory, so the BEGIN line makes perl load its modules from its
# own directories only.
IFS= read -r -d '' SECOND_PASS <<'PERL'
BEGIN { @INC = grep { $_ ne "." } @INC }
use JSON::PP;
use strict;
use warnings;

my %VALUE_OPTION = map { $_ => 1 }
    qw(-C -c --git-dir --work-tree --namespace --exec-path --config-env --attr-source --shallow-file);
my %POSIX_SHELL = map { $_ => 1 } qw(bash sh zsh dash ksh);
my $BACKSLASH = chr(92);
my $BACKTICK = chr(96);
my $MAX_NESTED_LEVEL = 3;

# Runs of characters with no special meaning: outside quotes, and inside double quotes.
my $BARE_SH = qr/\G[^ \t\r\n;|&'"\\]+/;
my $BARE_PS = qr/\G[^ \t\r\n;|&'"\x60]+/;
my $QUOTED_SH = qr/\G[^"\\]+/;
my $QUOTED_PS = qr/\G[^"\x60]+/;

sub classify_text;

# Returns "git", "stack", or "-" for the tokens of one statement.
sub classify_statement {
    my ($tok, $level) = @_;
    my $last = $#$tok;
    return '-' if $last < 0;
    my $slash = rindex($tok->[0], '/');
    my $backslash = rindex($tok->[0], $BACKSLASH);
    my $lead = lc substr($tok->[0], ($slash > $backslash ? $slash : $backslash) + 1);
    $lead =~ s/\.exe\z//;

    if ($lead eq 'git') {
        my $i = 1;
        while ($i <= $last) {
            if ($VALUE_OPTION{$tok->[$i]}) { $i += 2; next; }
            last if substr($tok->[$i], 0, 1) ne '-';
            $i++;
        }
        return '-' if $i > $last;
        my $sub = lc($tok->[$i]);
        return 'git' if $sub eq 'commit' || $sub eq 'add';
        if ($sub eq 'stash') {
            my $next = $i < $last ? lc($tok->[$i + 1]) : '';
            return 'git' if $next ne 'list' && $next ne 'show';
        }
        return '-';
    }
    if ($lead eq 'gh') {
        my $i = 1;
        $i++ while $i <= $last && substr($tok->[$i], 0, 1) eq '-';
        return '-' if $i > $last || lc($tok->[$i]) ne 'stack';
        $i++;
        $i++ while $i <= $last && substr($tok->[$i], 0, 1) eq '-';
        return 'stack' if $i <= $last && lc($tok->[$i]) ne 'view';
        return '-';
    }

    return '-' if $level >= $MAX_NESTED_LEVEL;
    if ($POSIX_SHELL{$lead}) {
        my $i = 1;
        $i++ while $i <= $last
            && !($tok->[$i] =~ /\A-[A-Za-z]+\z/ && index($tok->[$i], 'c') >= 0);
        for my $j ($i + 1 .. $last) {
            my $verdict = classify_text($tok->[$j], 0, $level + 1);
            return $verdict if $verdict ne '-';
        }
        return '-';
    }
    if ($lead eq 'pwsh' || $lead eq 'powershell') {
        for my $i (1 .. $last) {
            my $t = $tok->[$i];
            my $name;
            if (substr($t, 0, 2) eq '--') { $name = substr($t, 2); }
            elsif (substr($t, 0, 1) eq '-' || substr($t, 0, 1) eq '/') { $name = substr($t, 1); }
            else { next; }
            next if length($name) < 1 || length($name) > 7 || index('command', lc($name)) != 0;
            return classify_text(join(' ', @$tok[$i + 1 .. $last]), 1, $level + 1);
        }
    }
    return '-';
}

# Returns "git", "stack", or "-" for a command text. The end of the text closes the last
# statement the way a line feed does.
sub classify_text {
    my ($s, $powershell, $level) = @_;
    my $escape = $powershell ? $BACKTICK : $BACKSLASH;
    my $bare = $powershell ? $BARE_PS : $BARE_SH;
    my $quoted = $powershell ? $QUOTED_PS : $QUOTED_SH;
    my $len = length $s;
    my @tok;
    my $cur = '';
    my $in_token = 0;
    my $i = 0;
    while ($i <= $len) {
        pos($s) = $i;
        if ($s =~ /$bare/gc) {
            $cur .= substr($s, $i, pos($s) - $i);
            $in_token = 1;
            $i = pos($s);
            next;
        }
        my $c = $i < $len ? substr($s, $i, 1) : "\n";
        my $n = $i + 1 < $len ? substr($s, $i + 1, 1) : '';
        if ($c eq ' ' || $c eq "\t" || $c eq "\r") {
            if ($in_token) { push @tok, $cur; $cur = ''; $in_token = 0; }
            $i++;
        }
        elsif ($c eq "\n" || $c eq ';' || $c eq '|' || ($c eq '&' && $n eq '&')) {
            if ($in_token) { push @tok, $cur; $cur = ''; $in_token = 0; }
            my $verdict = classify_statement(\@tok, $level);
            return $verdict if $verdict ne '-';
            @tok = ();
            $i += $c eq '&' ? 2 : 1;
        }
        elsif ($c eq '&') {
            $cur .= $c;
            $in_token = 1;
            $i++;
        }
        elsif ($c eq $escape) {
            if ($n eq '') { $i++; }
            elsif ($n eq "\n") { $i += 2; }
            elsif ($powershell && $n eq "\r" && $i + 2 < $len && substr($s, $i + 2, 1) eq "\n") { $i += 3; }
            else { $cur .= $n; $in_token = 1; $i += 2; }
        }
        elsif ($c eq "'") {
            $in_token = 1;
            $i++;
            while (1) {
                my $end = index($s, "'", $i);
                if ($end < 0) { $cur .= substr($s, $i); $i = $len; last; }
                $cur .= substr($s, $i, $end - $i);
                $i = $end + 1;
                last unless $powershell && $i < $len && substr($s, $i, 1) eq "'";
                $cur .= "'";
                $i++;
            }
        }
        else {
            $in_token = 1;
            $i++;
            while ($i < $len) {
                pos($s) = $i;
                if ($s =~ /$quoted/gc) {
                    $cur .= substr($s, $i, pos($s) - $i);
                    $i = pos($s);
                    next;
                }
                my $q = substr($s, $i, 1);
                my $m = $i + 1 < $len ? substr($s, $i + 1, 1) : '';
                if ($q eq '"') {
                    $i++;
                    last unless $powershell && $m eq '"';
                    $cur .= '"';
                    $i++;
                }
                elsif ($m eq '') { $i++; }
                elsif ($powershell) { $cur .= $m; $i += 2; }
                elsif ($m eq "\n") { $i += 2; }
                elsif ($m eq '$' || $m eq $BACKTICK || $m eq '"' || $m eq $BACKSLASH) { $cur .= $m; $i += 2; }
                else { $cur .= $q . $m; $i += 2; }
            }
        }
    }
    return '-';
}

binmode(STDIN);
binmode(STDOUT);
my $command;
my $powershell = 0;
if (@ARGV && $ARGV[0] eq 'env') {
    $command = $ENV{BVW_COMMAND};
    exit 1 unless defined $command;
}
else {
    local $/;
    my $payload = decode_json(scalar <STDIN>);
    exit 1 unless ref($payload) eq 'HASH' && ref($payload->{tool_input}) eq 'HASH';
    $command = $payload->{tool_input}{command};
    exit 1 unless defined $command && !ref($command);
    my $tool = $payload->{tool_name};
    $powershell = 1 if defined $tool && !ref($tool) && $tool eq 'PowerShell';
    utf8::encode($command);
}
exit 1 if index($command, "\0") >= 0;
print classify_text($command, $powershell, 0), "\n", $command;
PERL

lower() { printf '%s' "$1" | tr 'A-Z' 'a-z'; }

# The first pass. Prints "git", "stack", or nothing. A write anywhere in the command (any
# statement or pipeline stage) counts.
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
                    -C|-c|--git-dir|--work-tree|--namespace|--exec-path|--config-env|--attr-source|--shallow-file)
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

NL=$'\n'

# $1 = the perl program's exit status, $2 = its output. Sets SECOND (the second pass's verdict)
# and COMMAND. Returns 1 when perl failed or its first line is not a verdict word. Command
# substitution strips trailing line feeds, so a blank command leaves only the verdict word.
split_output() {
    [ "$1" -eq 0 ] || return 1
    case "$2" in
        *"$NL"*) SECOND="${2%%"$NL"*}"; COMMAND="${2#*"$NL"}" ;;
        *)       SECOND="$2"; COMMAND="" ;;
    esac
    case "$SECOND" in
        git|stack|-) return 0 ;;
    esac
    return 1
}

# Prints "git", "stack", or "allow". The first pass's verdict comes first.
verdict() {
    local first
    first="$(classify "$COMMAND")"
    if [ -n "$first" ]; then
        printf '%s\n' "$first"
    elif [ "$SECOND" != - ]; then
        printf '%s\n' "$SECOND"
    else
        printf 'allow\n'
    fi
}

# --- main ---
if [ "$1" = "--command" ]; then
    out="$(BVW_COMMAND="$2" perl -e "$SECOND_PASS" env </dev/null 2>/dev/null)"
    status=$?
    if split_output "$status" "$out"; then verdict; else printf 'unread\n'; fi
    exit 0
fi

out="$(perl -e "$SECOND_PASS" 2>/dev/null)"
status=$?
if ! split_output "$status" "$out"; then
    printf '%s\n' "$UNREAD_DENY"
    exit 0
fi

case "$(verdict)" in
    git)   printf '%s\n' "$GIT_DENY" ;;
    stack) printf '%s\n' "$STACK_DENY" ;;
esac
exit 0
