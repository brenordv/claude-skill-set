#!/usr/bin/env bash
# PreToolUse hook for the Bash and PowerShell tools: block VCS state changes for a user who wants
# them blocked whoever asks. Two families: git writes the user owns (commit, add, stage, stash
# except list/show), and every `gh stack` subcommand other than `view` (stack creation/mutation is
# the user's responsibility).
# POSIX port of block-vcs-writes.ps1 (Windows uses the .ps1). JSON input is handled by Perl with
# JSON::PP, a core module present on stock macOS and Ubuntu, so there is nothing to install. The
# second pass runs in the same perl process that decodes the payload.
#
# route-to-text-tools routes read-only git to the git-ops MCP and deliberately allows all git
# writes. This hook, once installed, denies `git commit`, `git add`, `git stage`, and `git stash`
# (and the `gh stack` writes) even when the user asked the agent for them. It has two passes. The
# first pass splits the command on whitespace. The second pass honors quotes, escape characters,
# and line continuations, and reads the command string of a nested shell again, up to three levels
# deep. The second pass reads the command two times, with two sets of tokenizer rules, and has a
# third reading for a nested sh, dash, or ksh string that holds &> and for PowerShell text that
# holds <#. The perl program below states each reading. A write that any reading finds is denied.
# A word in ANSI-C quoting that stands where the second pass must read a word is denied with its
# own message.
# Wrapper words, aliases, and the other forms listed in hooks/README.md are not read. Don't
# install it if you want the agent making commits. Other git writes (push, checkout, merge, ...)
# are untouched; those happen on explicit request and still pass the permission prompt.
#
# Fails CLOSED: when no command can be read from the payload, when Perl with JSON::PP does not
# run, or when a pass cannot finish, the hook denies the call with its could-not-read message.
# Every path exits 0. "onFailure": "block" in the hook registration covers what the script cannot
# answer: a timeout and a failure to start.
# Self-test:  bash block-vcs-writes.sh --command "git commit -m x"
# See hooks/README.md for install and tuning.

set -f  # no glob expansion while tokenizing untrusted command text

# The four denials are complete JSON objects. No message holds a double quote, a backslash, or a
# control character, so each one sits in its JSON string unescaped.
IFS= read -r -d '' GIT_DENY <<'JSON'
{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"Blocked: this command runs a git write (commit, add, stage, or stash), and the block-vcs-writes hook on this machine denies those whoever asked. While it is installed: never stage, never commit, never stash; leave the working tree exactly as your file edits made it, tell the user the write was blocked, and do not reach the same write another way. The user runs it or removes the hook. Read-only inspection goes through the git-ops MCP. See brain/knowledge/coding-general.md, Version control hygiene."}}
JSON
GIT_DENY=${GIT_DENY%$'\n'}

IFS= read -r -d '' STACK_DENY <<'JSON'
{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"Blocked: every gh stack subcommand except 'view' creates, restructures, or submits PR stacks, and the block-vcs-writes hook on this machine denies the plain gh stack forms of those whoever asked. By default stack management is the user's responsibility; while the hook is installed the only permitted call is 'gh stack view' (stack detection). Tell the user the write was blocked, and do not reach it another way. See brain/knowledge/github-pr-stacks.md, Hard Rules."}}
JSON
STACK_DENY=${STACK_DENY%$'\n'}

IFS= read -r -d '' ANSI_DENY <<'JSON'
{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"Blocked: the block-vcs-writes hook on this machine does not read a word in ANSI-C quoting (a dollar sign before a single-quoted string). This command has such a word as a command name, before or at a git or gh subcommand, or as a word of a nested shell call, so the hook denies the call whoever asked. Type the real line break or tab inside ordinary quotes, or put the commands in a script file, and run the command again. A git commit, add, stage, or stash stays denied in each form: tell the user, and do not reach the write another way."}}
JSON
ANSI_DENY=${ANSI_DENY%$'\n'}

IFS= read -r -d '' UNREAD_DENY <<'JSON'
{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"Blocked: the block-vcs-writes hook on this machine could not read a command from this tool call, so the hook did not judge the command and denies the call whoever asked. Possible causes: the payload did not parse or carried no command, perl with the JSON::PP module did not run, or the hook had a fault. Tell the user to run perl -MJSON::PP -e 1 in a terminal and to read hooks/README.md, block-vcs-writes, Failure behavior. Do not retry the call, and do not reach the same command another way. The user fixes the setup or removes the hook."}}
JSON
UNREAD_DENY=${UNREAD_DENY%$'\n'}

# The perl program reads the payload from stdin (or, with the argument "env", the command text
# from BVW_COMMAND), runs the second pass, and prints one verdict word ("git", "stack", "ansi", or
# "-"), a line feed, and the command as UTF-8 bytes. It exits non-zero and prints nothing when the
# payload is not valid JSON, holds no command string, or holds a command with a NUL byte.
#
# The second pass reads the command two times, each time in one scan, left to right, as bytes.
# The first reading uses the base rules. When it finds no write, the second reading uses the base
# rules with the changes listed after them. A third reading follows for two kinds of text. The
# first verdict other than "-" ends the pass.
#
# Base rules:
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
#
# Changes in the second reading:
#   - An & outside quotes ends a statement. It stays in its token when > follows it at once, or
#     when > or < stands at once before it: that & is part of a redirection. A > or < with an
#     odd count of escape characters at once before it is escaped, and is no redirection.
#   - Bash mode: outside quotes, a dollar sign and a single quote open an ANSI-C span, and two
#     dollar signs are two ordinary characters. Inside the span a backslash and the next character
#     are one pair, and the first single quote outside a pair ends the span. The span is not
#     decoded: it adds no text to its token, and the token is opaque. An opaque token is equal to
#     no name.
#   - PowerShell mode: in a double-quoted span and in a bare word, a backtick with n, r, t, f, v,
#     or u{x} (one to six hex digits) becomes a line feed, a carriage return, a tab, a space, a
#     space, or the character of that value (a question mark when the value is not 1 to 127). The
#     character stays in the token as text. Outside quotes, a carriage return ends a statement,
#     and a backtick and a lone carriage return are both dropped.
#   - Bash mode, redirection words: when a statement gets no verdict and starts with redirection
#     words, the words after them are checked as a statement of their own. A redirection word is
#     a word with no ANSI-C span that starts with a redirection operator, with an optional file
#     descriptor before it. A word that is only the operator takes the next word as its operand,
#     and an operand that ends in <, >, or & takes one more word. A statement that follows >|
#     after a statement of redirection words only starts with the operand of that operator.
#   - Bash mode, open redirection: a redirection is open when one of its words holds $(, ${, $[,
#     a backtick, <(, >(, or an extended pattern opener (?(, *(, +(, @(, !( ). From there to the
#     end of the text, each later start of each statement is checked as a statement of its own.
#     A later start is a word after the first checked word that is opaque or that names git, gh,
#     or a nested shell. One text gets at most 64 such checks, and one more later start gives
#     the verdict "git".
#
# The third reading uses the rules of the second reading with one change for each mode. It runs
# only when the second reading of the same text finds no write:
#   - For the command string of a nested sh, dash, or ksh that holds &>. Bash mode: an & outside
#     quotes that > follows at once, with no > or < at once before it, ends a statement.
#   - For PowerShell-mode text that holds <#. Outside quotes, each <# that has a #> at or after
#     the second character behind the < starts a block comment. The comment is dropped up to
#     and including that #>, and it ends the open token. An & at once after a comment is no part
#     of a redirection. After the first <# with no #> after it, a <# is two ordinary characters.
#     When the scan finds no write, it runs again with the first <# outside quotes read as two
#     ordinary characters, then the first two, up to 8 such scans, and never more scans than
#     the text has <#.
#   - A nested string that the third reading finds is read one time, with its rules.
#
# Each reading checks each statement in the same way:
#   - git: commit, add, stage, and stash (but not stash list or stash show) are writes.
#   - gh: each stack subcommand but view is a write.
#   - An opaque token gives the verdict "ansi" when it is the lead word, a token of a git
#     statement up to and including the subcommand (but not the value of a value option), a
#     token of a gh statement up to the token after stack, or any token of a nested shell call.
#     An opaque lead word that starts as a variable assignment (a name, an optional subscript, an
#     optional +, and =, all before the first span) gives no verdict. A git or stack verdict in
#     the same statement comes first.
#   - Nested shell strings: for bash, sh, zsh, dash, and ksh, each token after the first option
#     that is one dash and letters with a lower-case c is read again in bash mode. For pwsh and
#     powershell, three rules run in sequence, each one when the rule before it gives no denial,
#     and each reads its text again in PowerShell mode. A parameter is a token that starts with
#     --, -, or / and is named by its rest, in any case. First, the tokens after the first
#     parameter that is c or a longer prefix of command, joined with spaces. Second, the one
#     token after the first parameter that is commandwithargs or cwa. Third, for powershell
#     only, the tokens from the first one that is no parameter, joined with spaces: a parameter
#     that takes a value is skipped with its value, a token whose rest is empty or not letters
#     only is no parameter, and a prefix of file or of command ends this rule with no verdict.
#   - A nested string is read with the rules of the reading that found it. The payload's command
#     is level 0, nested text is read at levels 1 to 3, and a shell string found at level 3 is
#     not read.
#   - PowerShell mode, empty tokens: when a statement gets no verdict and a token after the first
#     has length 0, the statement is checked again without those tokens. The first token stays.
#     Windows PowerShell 5.1 passes no empty argument to a program. Bash passes it, so bash-mode
#     text gets no second check.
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
# powershell parameters that take a value: each full name, and the short names that are no prefix
# of a full name.
my @HOST_VALUE_PARAMETER = qw(psconsolefile version inputformat outputformat windowstyle
    encodedarguments encodedcommand configurationname executionpolicy);
my %HOST_VALUE_ALIAS = map { $_ => 1 } qw(ep ec ea if of);
my %BACKTICK_CHAR = (n => "\n", r => "\r", t => "\t", f => ' ', v => ' ');
my $BACKSLASH = chr(92);
my $BACKTICK = chr(96);
my $MAX_NESTED_LEVEL = 3;
my $MAX_LATER_STARTS = 64;
my $MAX_COMMENT_RESTARTS = 8;
my %LEAD_WORD = map { $_ => 1 } qw(git gh pwsh powershell bash sh zsh dash ksh);

# A redirection word: an optional file descriptor, an operator, and the rest of the word.
my $REDIRECTION = qr/\A(?:[0-9]+|\{[A-Za-z_][A-Za-z0-9_]*\})?(?:&>>?|<<<|<<-?|<>|>>|>\||[<>]&|[<>])(.*)\z/s;
# Text in a redirection word that lets the shell read more words as part of the operand.
my $OPEN_OPERAND = qr/\$[({\[]|\x60|[<>?*+@!]\(/;
my $ENDS_IN_OPERATOR = qr/[<>&]\z/;

# Runs of characters with no special meaning: outside quotes, inside double quotes, and inside an
# ANSI-C span.
my $BARE_SH = qr/\G[^ \t\r\n;|&'"\\]+/;
my $BARE_SH_ANSI = qr/\G[^ \t\r\n;|&'"\\\$]+/;
my $BARE_PS = qr/\G[^ \t\r\n;|&'"\x60]+/;
my $BARE_PS_COMMENT = qr/\G[^ \t\r\n;|&'"\x60<]+/;
my $QUOTED_SH = qr/\G[^"\\]+/;
my $QUOTED_PS = qr/\G[^"\x60]+/;
my $ANSI_RUN = qr/\G[^'\\]+/;
my $UNICODE_ESCAPE = qr/\Gu\{([0-9A-Fa-f]{1,6})\}/;
my $ASSIGNMENT = qr/\A[A-Za-z_][A-Za-z0-9_]*(?:\[.*\])?\+?=/s;

sub classify_text;

# Returns the verdict for the command strings of a pwsh or powershell statement, or "-".
sub classify_host {
    my ($tok, $lead, $level, $new_rules) = @_;
    my $last = $#$tok;
    my @name;
    for my $i (1 .. $last) {
        my $t = $tok->[$i];
        if (substr($t, 0, 2) eq '--') { $name[$i] = lc substr($t, 2); }
        elsif (substr($t, 0, 1) eq '-' || substr($t, 0, 1) eq '/') { $name[$i] = lc substr($t, 1); }
    }

    for my $i (1 .. $last) {
        my $name = $name[$i];
        next if !defined $name || length($name) < 1 || length($name) > 7 || index('command', $name) != 0;
        my $verdict = classify_text(join(' ', @$tok[$i + 1 .. $last]), 1, $level + 1, $new_rules);
        return $verdict if $verdict ne '-';
        last;
    }

    for my $i (1 .. $last) {
        my $name = $name[$i];
        next if !defined $name || ($name ne 'commandwithargs' && $name ne 'cwa');
        if ($i < $last) {
            my $verdict = classify_text($tok->[$i + 1], 1, $level + 1, $new_rules);
            return $verdict if $verdict ne '-';
        }
        last;
    }

    return '-' if $lead ne 'powershell';
    my $i = 1;
    while ($i <= $last) {
        my $name = $name[$i];
        last if !defined $name || $name !~ /\A[a-z]+\z/;
        return '-' if index('file', $name) == 0 || index('command', $name) == 0;
        if ($HOST_VALUE_ALIAS{$name} || grep { index($_, $name) == 0 } @HOST_VALUE_PARAMETER) { $i += 2; }
        else { $i++; }
    }
    return '-' if $i > $last;
    return classify_text(join(' ', @$tok[$i .. $last]), 1, $level + 1, $new_rules);
}

# Returns the word without its directory part and without a trailing .exe, in lower case.
sub lead_name {
    my ($word) = @_;
    my $slash = rindex($word, '/');
    my $backslash = rindex($word, $BACKSLASH);
    my $lead = lc substr($word, ($slash > $backslash ? $slash : $backslash) + 1);
    $lead =~ s/\.exe\z//;
    return $lead;
}

# Returns "git", "stack", "ansi", or "-" for the tokens of one statement, judged by its first
# token. $opq marks each opaque token. $lead_text is the text of an opaque lead token before its
# first span.
sub classify_words {
    my ($tok, $opq, $lead_text, $level, $new_rules) = @_;
    my $last = $#$tok;
    return '-' if $last < 0;
    if ($opq->[0]) { return $lead_text =~ $ASSIGNMENT ? '-' : 'ansi'; }
    my $lead = lead_name($tok->[0]);
    my $ansi = 0;

    if ($lead eq 'git') {
        my $i = 1;
        while ($i <= $last) {
            my $option = substr($tok->[$i], 0, 1) eq '-';
            if ($opq->[$i]) {
                last if !$option;
                $ansi = 1;
            }
            elsif ($VALUE_OPTION{$tok->[$i]}) { $i += 2; next; }
            last if !$option;
            $i++;
        }
        return ($ansi ? 'ansi' : '-') if $i > $last;
        return 'ansi' if $opq->[$i];
        my $sub = lc($tok->[$i]);
        return 'git' if $sub eq 'commit' || $sub eq 'add' || $sub eq 'stage';
        if ($sub eq 'stash') {
            my $next = $i < $last && !$opq->[$i + 1] ? lc($tok->[$i + 1]) : '';
            return 'git' if $next ne 'list' && $next ne 'show';
        }
        return $ansi ? 'ansi' : '-';
    }
    if ($lead eq 'gh') {
        my $i = 1;
        while ($i <= $last && substr($tok->[$i], 0, 1) eq '-') { $ansi = 1 if $opq->[$i]; $i++; }
        return ($ansi ? 'ansi' : '-') if $i > $last;
        return 'ansi' if $opq->[$i];
        return ($ansi ? 'ansi' : '-') if lc($tok->[$i]) ne 'stack';
        $i++;
        while ($i <= $last && substr($tok->[$i], 0, 1) eq '-') { $ansi = 1 if $opq->[$i]; $i++; }
        return 'stack' if $i <= $last && ($opq->[$i] || lc($tok->[$i]) ne 'view');
        return $ansi ? 'ansi' : '-';
    }

    my $host = $lead eq 'pwsh' || $lead eq 'powershell';
    return '-' if !$host && !$POSIX_SHELL{$lead};
    if ($level < $MAX_NESTED_LEVEL) {
        if ($host) {
            my $verdict = classify_host($tok, $lead, $level, $new_rules);
            return $verdict if $verdict ne '-';
        }
        else {
            my $i = 1;
            $i++ while $i <= $last
                && !($tok->[$i] =~ /\A-[A-Za-z]+\z/ && index($tok->[$i], 'c') >= 0);
            my $ampersand_shell = $lead eq 'sh' || $lead eq 'dash' || $lead eq 'ksh';
            for my $j ($i + 1 .. $last) {
                my $verdict = classify_text($tok->[$j], 0, $level + 1, $new_rules);
                $verdict = classify_text($tok->[$j], 0, $level + 1, 2)
                    if $verdict eq '-' && $new_rules == 1 && $ampersand_shell && index($tok->[$j], '&>') >= 0;
                return $verdict if $verdict ne '-';
            }
        }
    }
    for my $i (1 .. $last) { return 'ansi' if $opq->[$i]; }
    return '-';
}

# Returns "git", "stack", "ansi", or "-" for the tokens of one statement. $opq marks each opaque
# token, and $pre holds the text of each token before its first ANSI-C span. $st is the state
# that one scan keeps between its statements: clobber (this statement follows >| after a
# statement of redirection words only), redir_only (this statement is redirection words only),
# carry (an open redirection came before), and starts (the count of later starts checked).
sub classify_statement {
    my ($tok, $opq, $pre, $level, $new_rules, $powershell, $st) = @_;
    my $after_clobber = $st->{clobber};
    $st->{clobber} = 0;
    $st->{redir_only} = 0;
    my $last = $#$tok;
    return '-' if $last < 0;
    my $verdict = classify_words($tok, $opq, $pre->[0], $level, $new_rules);
    if ($verdict eq '-' && $powershell && grep { !length $_ } @$tok[1 .. $last]) {
        my @keep = (0, grep { length $tok->[$_] } 1 .. $last);
        $verdict = classify_words([@$tok[@keep]], [@$opq[@keep]], $pre->[0], $level, $new_rules);
    }
    return $verdict if $verdict ne '-' || !$new_rules || $powershell;
    my $i = 0;
    if (!$st->{carry}) {
        my $open = 0;
        # Moves $i past the operand that starts at token $i.
        my $skip_operand = sub {
            while ($i <= $last) {
                $open = 1 if $tok->[$i] =~ $OPEN_OPERAND;
                my $more = $tok->[$i] =~ $ENDS_IN_OPERATOR;
                $i++;
                last if !$more;
            }
        };
        $skip_operand->() if $after_clobber;
        while ($i <= $last && !$opq->[$i] && $tok->[$i] =~ $REDIRECTION) {
            $i++ if !length($1);
            $skip_operand->();
        }
        return '-' if $i == 0;
        if ($i > $last) { $st->{redir_only} = 1; }
        else {
            $verdict = classify_words([@$tok[$i .. $last]], [@$opq[$i .. $last]], $pre->[$i], $level, $new_rules);
            return $verdict if $verdict ne '-';
        }
        return '-' if !$open;
        $st->{carry} = 1;
    }
    for my $j ($i + 1 .. $last) {
        next if !$opq->[$j] && !$LEAD_WORD{lead_name($tok->[$j])};
        return 'git' if ++$st->{starts} > $MAX_LATER_STARTS;
        $verdict = classify_words([@$tok[$j .. $last]], [@$opq[$j .. $last]], $pre->[$j], $level, $new_rules);
        return $verdict if $verdict ne '-';
    }
    return '-';
}

sub scan_text;

# Returns "git", "stack", "ansi", or "-" for a command text. $new_rules is 0 for the first
# reading, 1 for the second, and 2 for the third. A PowerShell-mode text that holds <# and gets
# no verdict from the second reading gets the third reading here, one scan for each count of
# leading <# that the scan reads as ordinary characters.
sub classify_text {
    my ($s, $powershell, $level, $new_rules) = @_;
    my $verdict = scan_text($s, $powershell, $level, $new_rules, 0);
    return $verdict if $verdict ne '-' || $new_rules != 1 || !$powershell || index($s, '<#') < 0;
    my $openers = () = $s =~ /<#/g;
    for my $skip (0 .. $MAX_COMMENT_RESTARTS) {
        last if $skip >= $openers;
        $verdict = scan_text($s, 1, $level, 2, $skip);
        return $verdict if $verdict ne '-';
    }
    return '-';
}

# Returns "git", "stack", "ansi", or "-" for one scan of a command text. $comment_skip is the
# count of <# outside quotes that the third reading reads as ordinary characters before it
# reads a block comment. The end of the text closes the last statement the way a line feed does.
sub scan_text {
    my ($s, $powershell, $level, $new_rules, $comment_skip) = @_;
    my $ansi_mode = $new_rules && !$powershell;
    my $decode_mode = $new_rules && $powershell;
    my $split_mode = $new_rules == 2 && !$powershell;
    my $comment_mode = $new_rules == 2 && $powershell;
    my $escape = $powershell ? $BACKTICK : $BACKSLASH;
    my $bare = $comment_mode ? $BARE_PS_COMMENT : $powershell ? $BARE_PS : $ansi_mode ? $BARE_SH_ANSI : $BARE_SH;
    my $quoted = $powershell ? $QUOTED_PS : $QUOTED_SH;
    my $len = length $s;
    my (@tok, @opq, @pre);
    my %st = (clobber => 0, redir_only => 0, carry => 0, starts => 0);
    my $cur = '';
    my $in_token = 0;
    my $opaque = 0;
    my $lead_text = '';
    my $no_comment_end = 0;
    my $after_comment = -1;
    my $i = 0;

    my $end_token = sub {
        return if !$in_token;
        push @tok, $cur;
        push @opq, $opaque;
        push @pre, $lead_text;
        $cur = '';
        $in_token = 0;
        $opaque = 0;
        $lead_text = '';
    };

    # Decodes the backtick sequence at $i into the token and moves $i past it. Returns false,
    # with nothing changed, when the text at $i is no sequence of the table.
    my $decode_backtick = sub {
        my $letter = substr($s, $i + 1, 1);
        if (exists $BACKTICK_CHAR{$letter}) { $cur .= $BACKTICK_CHAR{$letter}; $i += 2; return 1; }
        pos($s) = $i + 1;
        return 0 if $s !~ /$UNICODE_ESCAPE/gc;
        my $value = hex($1);
        $cur .= $value >= 1 && $value <= 127 ? chr($value) : '?';
        $i = pos($s);
        return 1;
    };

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

        # The count of characters that end the statement here, or 0.
        my $ends = 0;
        if ($c eq "\n" || $c eq ';' || $c eq '|') { $ends = 1; }
        elsif ($c eq '&' && !$new_rules) { $ends = 2 if $n eq '&'; }
        elsif ($c eq '&') {
            my $p = $i > 0 && $i != $after_comment ? substr($s, $i - 1, 1) : '';
            if ($p eq '>' || $p eq '<') {
                my $k = $i - 2;
                $k-- while $k >= 0 && substr($s, $k, 1) eq $escape;
                $p = '' if ($i - 2 - $k) % 2;
            }
            $ends = 1 if ($n ne '>' || $split_mode) && $p ne '>' && $p ne '<';
        }
        elsif ($c eq "\r" && $decode_mode) { $ends = 1; }

        if ($ends) {
            $end_token->();
            my $verdict = classify_statement(\@tok, \@opq, \@pre, $level, $new_rules, $powershell, \%st);
            return $verdict if $verdict ne '-';
            @tok = ();
            @opq = ();
            @pre = ();
            $st{clobber} = $c eq '|' && $st{redir_only} && substr($s, $i - 1, 1) eq '>';
            $i += $ends;
        }
        elsif ($c eq ' ' || $c eq "\t" || $c eq "\r") {
            $end_token->();
            $i++;
        }
        elsif ($c eq '&') {
            $cur .= $c;
            $in_token = 1;
            $i++;
        }
        elsif ($c eq '$' && $ansi_mode) {
            $in_token = 1;
            if ($n eq '$') { $cur .= '$$'; $i += 2; }
            elsif ($n ne "'") { $cur .= $c; $i++; }
            else {
                $lead_text = $cur if !$opaque;
                $opaque = 1;
                $i += 2;
                while ($i < $len) {
                    pos($s) = $i;
                    if ($s =~ /$ANSI_RUN/gc) { $i = pos($s); next; }
                    if (substr($s, $i, 1) eq "'") { $i++; last; }
                    $i += 2;
                }
                $i = $len if $i > $len;
            }
        }
        elsif ($c eq $escape) {
            if ($n eq '') { $i++; }
            elsif ($n eq "\n") { $i += 2; }
            elsif ($powershell && $n eq "\r" && $i + 2 < $len && substr($s, $i + 2, 1) eq "\n") { $i += 3; }
            elsif ($decode_mode && $n eq "\r") { $i += 2; }
            elsif ($decode_mode && $decode_backtick->()) { $in_token = 1; }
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
        elsif ($c eq '<' && $comment_mode) {
            my $end = -1;
            if ($n eq '#' && $comment_skip > 0) { $comment_skip--; }
            elsif ($n eq '#' && !$no_comment_end) {
                $end = index($s, '#>', $i + 2);
                $no_comment_end = 1 if $end < 0;
            }
            if ($end >= 0) { $end_token->(); $i = $end + 2; $after_comment = $i; }
            else { $cur .= $c; $in_token = 1; $i++; }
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
                elsif ($decode_mode && $decode_backtick->()) { }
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
my $verdict = classify_text($command, $powershell, 0, 0);
$verdict = classify_text($command, $powershell, 0, 1) if $verdict eq '-';
print $verdict, "\n", $command;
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
                commit|add|stage) echo git; return ;;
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
        git|stack|ansi|-) return 0 ;;
    esac
    return 1
}

# Prints "git", "stack", "ansi", or "allow". The first pass's verdict comes first.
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
    ansi)  printf '%s\n' "$ANSI_DENY" ;;
esac
exit 0
