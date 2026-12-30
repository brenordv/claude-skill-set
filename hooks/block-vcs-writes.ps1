#requires -Version 5
# PreToolUse hook for the Bash and PowerShell tools: block VCS state changes for a user who wants
# them blocked whoever asks. Two families: git writes the user owns (commit, add, stage, stash
# except list/show), and every `gh stack` subcommand other than `view` (stack creation/mutation is
# the user's responsibility).
# Windows implementation; macOS/Linux use block-vcs-writes.sh.
#
# route-to-text-tools routes read-only git to the git-ops MCP and deliberately allows all git
# writes. This hook, once installed, denies `git commit`, `git add`, `git stage`, and `git stash`
# (and the `gh stack` writes) even when the user asked the agent for them. It has two passes. The
# first pass splits the command on whitespace. The second pass honors quotes, escape characters,
# and line continuations, and reads the command string of a nested shell again, up to three levels
# deep. The second pass reads the command two times, with two sets of tokenizer rules, and the
# comment above Get-SecondPassVerdict states both. A write that any reading finds is denied. A
# word in ANSI-C quoting that stands where the second pass must read a word is denied with its own
# message. Wrapper words, aliases, and the other forms listed in hooks/README.md are not read.
# Don't install it if you want the agent making commits. Other git writes (push, checkout, merge,
# ...) are untouched; those happen on explicit request and still pass the permission prompt.
#
# Fails CLOSED: when no command can be read from the payload, or when a pass cannot finish,
# the hook denies the call with its could-not-read message. Every path exits 0.
# "onFailure": "block" in the hook registration covers what the script cannot answer: a timeout
# and a failure to start.
# See hooks/README.md for install and tuning.

$ErrorActionPreference = 'Stop'
# Strict mode turns an index past the end, a missing property, and an unset variable into an
# exception, which the catch below answers with a denial.
Set-StrictMode -Version Latest

# The four denials are complete JSON objects. No message holds a double quote, a backslash, or a
# control character, so each one sits in its JSON string unescaped.
$gitDeny = @'
{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"Blocked: this command runs a git write (commit, add, stage, or stash), and the block-vcs-writes hook on this machine denies those whoever asked. While it is installed: never stage, never commit, never stash; leave the working tree exactly as your file edits made it, tell the user the write was blocked, and do not reach the same write another way. The user runs it or removes the hook. Read-only inspection goes through the git-ops MCP. See brain/knowledge/coding-general.md, Version control hygiene."}}
'@

$stackDeny = @'
{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"Blocked: every gh stack subcommand except 'view' creates, restructures, or submits PR stacks, and the block-vcs-writes hook on this machine denies the plain gh stack forms of those whoever asked. By default stack management is the user's responsibility; while the hook is installed the only permitted call is 'gh stack view' (stack detection). Tell the user the write was blocked, and do not reach it another way. See brain/knowledge/github-pr-stacks.md, Hard Rules."}}
'@

$ansiDeny = @'
{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"Blocked: the block-vcs-writes hook on this machine does not read a word in ANSI-C quoting (a dollar sign before a single-quoted string). This command has such a word as a command name, before or at a git or gh subcommand, or as a word of a nested shell call, so the hook denies the call whoever asked. Type the real line break or tab inside ordinary quotes, or put the commands in a script file, and run the command again. A git commit, add, stage, or stash stays denied in each form: tell the user, and do not reach the write another way."}}
'@

$unreadDeny = @'
{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"Blocked: the block-vcs-writes hook on this machine could not read a command from this tool call, so the hook did not judge the command and denies the call whoever asked. Possible causes: the payload did not parse or carried no command, or the hook had a fault. Tell the user to read hooks/README.md, block-vcs-writes, Failure behavior. Do not retry the call, and do not reach the same command another way. The user fixes the setup or removes the hook."}}
'@

# git global options that consume a following value token.
$gitValueOpts = @('-C', '-c', '--git-dir', '--work-tree', '--namespace', '--exec-path',
    '--config-env', '--attr-source', '--shallow-file')
$posixShells = @('bash', 'sh', 'zsh', 'dash', 'ksh')
$pathSeparators = [char[]]@('/', '\')
$maxNestedLevel = 3

# The lead words that give a statement a verdict in the second pass.
$leadWords = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::Ordinal)
foreach ($word in @('git', 'gh', 'bash', 'sh', 'zsh', 'dash', 'ksh', 'pwsh', 'powershell')) {
    [void]$leadWords.Add($word)
}

# powershell parameters that take a value: each full name, and the short names that are no prefix
# of a full name.
$hostValueParameters = @('psconsolefile', 'version', 'inputformat', 'outputformat', 'windowstyle',
    'encodedarguments', 'encodedcommand', 'configurationname', 'executionpolicy')
$hostValueAliases = @('ep', 'ec', 'ea', 'if', 'of')

# The letter of each backtick sequence, and the character it becomes at the same index.
$backtickLetters = 'nrtfv'
$backtickCharacters = [char[]]@(10, 13, 9, 32, 32)
$hexDigits = '0123456789abcdefABCDEF'
$ansiStops = [char[]]@([char]39, [char]92)

# A variable assignment at the start of a word: a name, an optional subscript, an optional +, and =.
$assignmentPattern = '(?s)\A[A-Za-z_][A-Za-z0-9_]*(\[.*\])?\+?='

# Returns the token without its directory part and without a trailing .exe, in lower case.
function Get-LeadWord([string]$token) {
    $lead = $token.Substring($token.LastIndexOfAny($pathSeparators) + 1).ToLowerInvariant()
    if ($lead.EndsWith('.exe', [System.StringComparison]::Ordinal)) {
        return $lead.Substring(0, $lead.Length - 4)
    }
    return $lead
}

# Returns 'git', 'stack', 'ansi', or 'allow' for the tokens of one statement. $opaque marks each
# token that holds an ANSI-C span, and is null when no token can hold one. An opaque token is
# equal to no name. It gives 'ansi' when it is a token of a git statement up to and including the
# subcommand (but not the value of a value option), or a token of a gh statement up to the token
# after stack. A git or stack verdict comes first.
function Get-StatementVerdict([string[]]$tokens, [bool[]]$opaque) {
    $marked = $null -ne $opaque
    $ansi = $false
    $lead = Get-LeadWord $tokens[0]
    if ($lead -ceq 'git') {
        $i = 1
        while ($i -lt $tokens.Count) {
            $isOption = $tokens[$i].StartsWith('-', [System.StringComparison]::Ordinal)
            if ($marked -and $opaque[$i]) {
                if (-not $isOption) { break }
                $ansi = $true
            }
            elseif ($tokens[$i] -in $gitValueOpts) { $i += 2; continue }
            if (-not $isOption) { break }
            $i += 1
        }
        if ($i -lt $tokens.Count) {
            if ($marked -and $opaque[$i]) { return 'ansi' }
            $sub = $tokens[$i].ToLowerInvariant()
            if ($sub -ceq 'commit' -or $sub -ceq 'add' -or $sub -ceq 'stage') { return 'git' }
            if ($sub -ceq 'stash') {
                $next = ''
                if ($i + 1 -lt $tokens.Count -and -not ($marked -and $opaque[$i + 1])) { $next = $tokens[$i + 1].ToLowerInvariant() }
                if ($next -cne 'list' -and $next -cne 'show') { return 'git' }
            }
        }
    }
    elseif ($lead -ceq 'gh') {
        $i = 1
        while ($i -lt $tokens.Count -and $tokens[$i].StartsWith('-', [System.StringComparison]::Ordinal)) {
            if ($marked -and $opaque[$i]) { $ansi = $true }
            $i += 1
        }
        if ($i -lt $tokens.Count) {
            if ($marked -and $opaque[$i]) { return 'ansi' }
            if ($tokens[$i] -ieq 'stack') {
                $j = $i + 1
                while ($j -lt $tokens.Count -and $tokens[$j].StartsWith('-', [System.StringComparison]::Ordinal)) {
                    if ($marked -and $opaque[$j]) { $ansi = $true }
                    $j += 1
                }
                if ($j -lt $tokens.Count -and (($marked -and $opaque[$j]) -or $tokens[$j].ToLowerInvariant() -cne 'view')) { return 'stack' }
            }
        }
    }
    if ($ansi) { return 'ansi' }
    return 'allow'
}

# The first pass: statements and pipeline stages split on whitespace, with quotes ignored.
function Get-FirstPassVerdict([string]$command) {
    foreach ($frag in ($command -split '(&&|\|\||;|\||\r?\n)')) {
        $tokens = @($frag.Trim() -split '\s+' | Where-Object { $_ })
        if ($tokens.Count -eq 0) { continue }
        $verdict = Get-StatementVerdict $tokens
        if ($verdict -cne 'allow') { return $verdict }
    }
    return 'allow'
}

# Returns the verdict for the command strings of a pwsh or powershell statement, or 'allow'. Three
# rules run in sequence, each one when the rule before it gives no denial, and each reads its text
# again in PowerShell mode. A parameter is a token that starts with --, -, or / and is named by
# its rest, in any case.
#   1. The tokens after the first parameter that is c or a longer prefix of command, joined with
#      spaces.
#   2. The one token after the first parameter that is commandwithargs or cwa.
#   3. For powershell only, the tokens from the first one that is no parameter, joined with
#      spaces. A parameter that takes a value is skipped with its value, a token whose rest is
#      empty or not letters only is no parameter, and a prefix of file or of command ends this
#      rule with no verdict.
function Get-HostVerdict([string[]]$tokens, [string]$lead, [int]$level, [bool]$newRules) {
    $names = New-Object 'string[]' $tokens.Count
    for ($i = 1; $i -lt $tokens.Count; $i += 1) {
        $token = $tokens[$i]
        if ($token.StartsWith('--', [System.StringComparison]::Ordinal)) { $names[$i] = $token.Substring(2).ToLowerInvariant() }
        elseif ($token.StartsWith('-', [System.StringComparison]::Ordinal) -or $token.StartsWith('/', [System.StringComparison]::Ordinal)) { $names[$i] = $token.Substring(1).ToLowerInvariant() }
    }

    for ($i = 1; $i -lt $tokens.Count; $i += 1) {
        $name = $names[$i]
        if ($null -eq $name -or $name.Length -lt 1 -or $name.Length -gt 7) { continue }
        if (-not 'command'.StartsWith($name, [System.StringComparison]::Ordinal)) { continue }
        $rest = [string]::Join(' ', $tokens, $i + 1, $tokens.Count - $i - 1)
        $verdict = Get-SecondPassVerdict $rest $true ($level + 1) $newRules
        if ($verdict -cne 'allow') { return $verdict }
        break
    }

    for ($i = 1; $i -lt $tokens.Count; $i += 1) {
        $name = $names[$i]
        if ($name -cne 'commandwithargs' -and $name -cne 'cwa') { continue }
        if ($i + 1 -lt $tokens.Count) {
            $verdict = Get-SecondPassVerdict $tokens[$i + 1] $true ($level + 1) $newRules
            if ($verdict -cne 'allow') { return $verdict }
        }
        break
    }

    if ($lead -cne 'powershell') { return 'allow' }
    $i = 1
    while ($i -lt $tokens.Count) {
        $name = $names[$i]
        if ($null -eq $name -or $tokens[$i] -cnotmatch '\A(--|-|/)[A-Za-z]+\z') { break }
        if ('file'.StartsWith($name, [System.StringComparison]::Ordinal) -or 'command'.StartsWith($name, [System.StringComparison]::Ordinal)) { return 'allow' }
        $takesValue = $hostValueAliases -ccontains $name
        foreach ($parameter in $hostValueParameters) {
            if ($parameter.StartsWith($name, [System.StringComparison]::Ordinal)) { $takesValue = $true }
        }
        if ($takesValue) { $i += 2 } else { $i += 1 }
    }
    if ($i -ge $tokens.Count) { return 'allow' }
    $rest = [string]::Join(' ', $tokens, $i, $tokens.Count - $i)
    return (Get-SecondPassVerdict $rest $true ($level + 1) $newRules)
}

# Returns the verdict for a nested shell call in the statement, or 'allow'.
#   - bash, sh, zsh, dash, ksh: each token after the first option that is one dash and letters
#     with a lower-case c is read again in bash mode.
#   - pwsh, powershell: the rules of Get-HostVerdict.
#   - A nested string is read at levels 1 to 3, and a shell string found at level 3 is not read.
#   - When no nested string gives a verdict, an opaque token anywhere in the statement gives 'ansi'.
function Get-NestedVerdict([string[]]$tokens, [bool[]]$opaque, [int]$level, [bool]$newRules) {
    $lead = Get-LeadWord $tokens[0]
    $isPosixShell = $posixShells -ccontains $lead
    if (-not $isPosixShell -and $lead -cne 'pwsh' -and $lead -cne 'powershell') { return 'allow' }
    if ($level -lt $maxNestedLevel) {
        if ($isPosixShell) {
            $i = 1
            while ($i -lt $tokens.Count -and -not ($tokens[$i] -cmatch '\A-[A-Za-z]+\z' -and $tokens[$i].Contains('c'))) { $i += 1 }
            for ($j = $i + 1; $j -lt $tokens.Count; $j += 1) {
                $verdict = Get-SecondPassVerdict $tokens[$j] $false ($level + 1) $newRules
                if ($verdict -cne 'allow') { return $verdict }
            }
        }
        else {
            $verdict = Get-HostVerdict $tokens $lead $level $newRules
            if ($verdict -cne 'allow') { return $verdict }
        }
    }
    for ($i = 1; $i -lt $tokens.Count; $i += 1) {
        if ($opaque[$i]) { return 'ansi' }
    }
    return 'allow'
}

# Decodes a `u{x} sequence, where $at is the index of its backtick and x is one to six hex digits.
# Appends the character of that value to $current, or a question mark when the value is not 1 to
# 127. Returns the length of the sequence, or 0 with nothing appended when the text is no sequence.
function Add-UnicodeEscape([string]$text, [int]$at, [System.Text.StringBuilder]$current) {
    $j = $at + 2
    if ($j -ge $text.Length -or $text[$j] -cne '{') { return 0 }
    $j += 1
    $value = 0
    $digitCount = 0
    while ($j -lt $text.Length -and $digitCount -lt 7) {
        $digit = $hexDigits.IndexOf($text[$j])
        if ($digit -lt 0) { break }
        if ($digit -gt 15) { $digit -= 6 }
        $value = $value * 16 + $digit
        $digitCount += 1
        $j += 1
    }
    if ($digitCount -lt 1 -or $digitCount -gt 6 -or $j -ge $text.Length -or $text[$j] -cne '}') { return 0 }
    if ($value -ge 1 -and $value -le 127) { [void]$current.Append([char]$value) }
    else { [void]$current.Append('?') }
    return ($j + 1 - $at)
}

# The second pass. Returns 'git', 'stack', 'ansi', or 'allow' for a command text, scanned one
# time, left to right. The scan uses the base rules. $newRules adds the changes listed after them.
#
# Base rules:
#   - Statements end at &&, ||, ;, |, and a line feed, only outside quotes. A single & is an
#     ordinary character. Tokens end at a space, a tab, and a carriage return, only outside quotes.
#     The end of the text closes the last statement the way a line feed does.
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
#   - The payload's command is level 0. A nested shell string is read with the rules of the
#     reading that found it.
#
# Changes with $newRules:
#   - An & outside quotes ends a statement. It stays in its token when > follows it at once, or
#     when > or < stands at once before it: that & is part of a redirection. A > or < with an
#     odd count of escape characters at once before it is escaped, and is no redirection.
#   - Bash mode: outside quotes, a dollar sign and a single quote open an ANSI-C span, and two
#     dollar signs are two ordinary characters. Inside the span a backslash and the next character
#     are one pair, and the first single quote outside a pair ends the span. The span is not
#     decoded: it adds no text to its token, and the token is opaque.
#   - PowerShell mode: in a double-quoted span and in a bare word, a backtick with n, r, t, f, v,
#     or u{x} becomes a line feed, a carriage return, a tab, a space, a space, or the character of
#     that value. The character stays in the token as text. Outside quotes, a carriage return ends
#     a statement, and a backtick and a lone carriage return are both dropped.
#
# A statement gets a verdict only when its lead word is in $leadWords or is opaque. An opaque lead
# word gives 'ansi', but no verdict when its text before the first span starts as a variable
# assignment.
function Get-SecondPassVerdict([string]$text, [bool]$powerShellMode, [int]$level, [bool]$newRules) {
    $ansiMode = $newRules -and -not $powerShellMode
    $decodeMode = $newRules -and $powerShellMode
    $escape = [char]92
    if ($powerShellMode) { $escape = [char]96 }
    $bareStops = [char[]]@(' ', "`t", "`r", "`n", ';', '|', '&', "'", '"', $escape)
    if ($ansiMode) { $bareStops = [char[]]@(' ', "`t", "`r", "`n", ';', '|', '&', "'", '"', $escape, '$') }
    $quotedStops = [char[]]@('"', $escape)
    $tokens = New-Object 'System.Collections.Generic.List[string]'
    $opaqueFlags = New-Object 'System.Collections.Generic.List[bool]'
    $current = New-Object System.Text.StringBuilder
    $inToken = $false
    $opaqueToken = $false
    $leadText = ''
    $length = $text.Length
    $i = 0
    while ($i -le $length) {
        $c = [char]10
        if ($i -lt $length) {
            $stop = $text.IndexOfAny($bareStops, $i)
            if ($stop -lt 0) { $stop = $length }
            if ($stop -gt $i) {
                [void]$current.Append($text, $i, $stop - $i)
                $inToken = $true
                $i = $stop
                continue
            }
            $c = $text[$i]
        }
        $hasNext = ($i + 1) -lt $length
        $next = [char]0
        if ($hasNext) { $next = $text[$i + 1] }

        # The count of characters that end the statement here, or 0.
        $ends = 0
        if ($c -ceq "`n" -or $c -ceq ';' -or $c -ceq '|') { $ends = 1 }
        elseif ($c -ceq '&' -and -not $newRules) {
            if ($next -ceq '&') { $ends = 2 }
        }
        elseif ($c -ceq '&') {
            $previous = [char]0
            if ($i -gt 0) { $previous = $text[$i - 1] }
            if ($previous -ceq '>' -or $previous -ceq '<') {
                $k = $i - 2
                while ($k -ge 0 -and $text[$k] -ceq $escape) { $k -= 1 }
                if ((($i - 2 - $k) % 2) -eq 1) { $previous = [char]0 }
            }
            if ($next -cne '>' -and $previous -cne '>' -and $previous -cne '<') { $ends = 1 }
        }
        elseif ($c -ceq "`r" -and $decodeMode) { $ends = 1 }

        if ($ends -gt 0) {
            if ($inToken) {
                [void]$tokens.Add($current.ToString()); [void]$opaqueFlags.Add($opaqueToken)
                [void]$current.Clear(); $inToken = $false; $opaqueToken = $false
            }
            if ($tokens.Count -gt 0) {
                $verdict = 'allow'
                if ($opaqueFlags[0]) {
                    if ($leadText -cnotmatch $assignmentPattern) { $verdict = 'ansi' }
                }
                else {
                    $leadToken = $tokens[0]
                    $lead = $leadToken.Substring($leadToken.LastIndexOfAny($pathSeparators) + 1).ToLowerInvariant()
                    if ($lead.EndsWith('.exe', [System.StringComparison]::Ordinal)) { $lead = $lead.Substring(0, $lead.Length - 4) }
                    if ($leadWords.Contains($lead)) {
                        $statement = $tokens.ToArray()
                        $statementOpaque = $opaqueFlags.ToArray()
                        $verdict = Get-StatementVerdict $statement $statementOpaque
                        if ($verdict -ceq 'allow') { $verdict = Get-NestedVerdict $statement $statementOpaque $level $newRules }
                    }
                }
                if ($verdict -cne 'allow') { return $verdict }
                [void]$tokens.Clear()
                [void]$opaqueFlags.Clear()
            }
            $i += $ends
        }
        elseif ($c -ceq ' ' -or $c -ceq "`t" -or $c -ceq "`r") {
            if ($inToken) {
                [void]$tokens.Add($current.ToString()); [void]$opaqueFlags.Add($opaqueToken)
                [void]$current.Clear(); $inToken = $false; $opaqueToken = $false
            }
            $i += 1
        }
        elseif ($c -ceq '&') {
            [void]$current.Append($c)
            $inToken = $true
            $i += 1
        }
        elseif ($ansiMode -and $c -ceq '$') {
            $inToken = $true
            if ($next -ceq '$') { [void]$current.Append('$$'); $i += 2 }
            elseif ($next -cne "'") { [void]$current.Append($c); $i += 1 }
            else {
                if (-not $opaqueToken -and $tokens.Count -eq 0) { $leadText = $current.ToString() }
                $opaqueToken = $true
                $i += 2
                while ($i -lt $length) {
                    $stop = $text.IndexOfAny($ansiStops, $i)
                    if ($stop -lt 0) { $i = $length; break }
                    if ($text[$stop] -ceq "'") { $i = $stop + 1; break }
                    $i = $stop + 2
                }
                if ($i -gt $length) { $i = $length }
            }
        }
        elseif ($c -ceq $escape) {
            if (-not $hasNext) { $i += 1 }
            elseif ($next -ceq "`n") { $i += 2 }
            elseif ($powerShellMode -and $next -ceq "`r" -and ($i + 2) -lt $length -and $text[$i + 2] -ceq "`n") { $i += 3 }
            elseif ($decodeMode -and $next -ceq "`r") { $i += 2 }
            else {
                $used = 0
                if ($decodeMode) {
                    $letter = $backtickLetters.IndexOf($next)
                    if ($letter -ge 0) { [void]$current.Append($backtickCharacters[$letter]); $used = 2 }
                    elseif ($next -ceq 'u') { $used = Add-UnicodeEscape $text $i $current }
                }
                if ($used -eq 0) { [void]$current.Append($next); $used = 2 }
                $inToken = $true
                $i += $used
            }
        }
        elseif ($c -ceq "'") {
            $inToken = $true
            $i += 1
            while ($true) {
                $end = $text.IndexOf([char]39, $i)
                if ($end -lt 0) { [void]$current.Append($text, $i, $length - $i); $i = $length; break }
                [void]$current.Append($text, $i, $end - $i)
                $i = $end + 1
                if (-not ($powerShellMode -and $i -lt $length -and $text[$i] -ceq "'")) { break }
                [void]$current.Append([char]39)
                $i += 1
            }
        }
        else {
            $inToken = $true
            $i += 1
            while ($i -lt $length) {
                $stop = $text.IndexOfAny($quotedStops, $i)
                if ($stop -lt 0) { $stop = $length }
                if ($stop -gt $i) {
                    [void]$current.Append($text, $i, $stop - $i)
                    $i = $stop
                    continue
                }
                $hasNext = ($i + 1) -lt $length
                if ($text[$i] -ceq '"') {
                    $i += 1
                    if (-not ($powerShellMode -and $hasNext -and $text[$i] -ceq '"')) { break }
                    [void]$current.Append([char]34)
                    $i += 1
                }
                elseif (-not $hasNext) { $i += 1 }
                elseif ($powerShellMode) {
                    $escaped = $text[$i + 1]
                    $used = 0
                    if ($decodeMode) {
                        $letter = $backtickLetters.IndexOf($escaped)
                        if ($letter -ge 0) { [void]$current.Append($backtickCharacters[$letter]); $used = 2 }
                        elseif ($escaped -ceq 'u') { $used = Add-UnicodeEscape $text $i $current }
                    }
                    if ($used -eq 0) { [void]$current.Append($escaped); $used = 2 }
                    $i += $used
                }
                else {
                    $escaped = $text[$i + 1]
                    if ($escaped -ceq '$' -or $escaped -ceq [char]96 -or $escaped -ceq '"' -or $escaped -ceq [char]92) {
                        [void]$current.Append($escaped)
                    }
                    elseif ($escaped -cne "`n") { [void]$current.Append($text, $i, 2) }
                    $i += 2
                }
            }
        }
    }
    return 'allow'
}

$verdict = 'unread'
try {
    $utf8 = New-Object System.Text.UTF8Encoding $false
    $reader = New-Object System.IO.StreamReader -ArgumentList ([Console]::OpenStandardInput()), $utf8
    $payload = $reader.ReadToEnd() | ConvertFrom-Json
    $command = $payload.tool_input.command
    if ($command -is [string]) {
        if ([string]::IsNullOrWhiteSpace($command)) {
            $verdict = 'allow'
        }
        else {
            $toolName = $payload.PSObject.Properties['tool_name']
            $powerShellMode = ($null -ne $toolName) -and ($toolName.Value -ceq 'PowerShell')
            $verdict = Get-FirstPassVerdict $command
            # The second pass reads the command two times: with the base rules, and, when that
            # reading finds no write, with the changes of $newRules.
            if ($verdict -ceq 'allow') { $verdict = Get-SecondPassVerdict $command $powerShellMode 0 $false }
            if ($verdict -ceq 'allow') { $verdict = Get-SecondPassVerdict $command $powerShellMode 0 $true }
        }
    }
} catch {
    $verdict = 'unread'
}

if ($verdict -ceq 'git') { $gitDeny }
elseif ($verdict -ceq 'stack') { $stackDeny }
elseif ($verdict -ceq 'ansi') { $ansiDeny }
elseif ($verdict -cne 'allow') { $unreadDeny }
exit 0
