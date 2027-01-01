#requires -Version 5
# PreToolUse hook for the Bash and PowerShell tools: block VCS state changes for a user who wants
# them blocked whoever asks. Two families: git writes the user owns (commit, add, stash except
# list/show), and every `gh stack` subcommand other than `view` (stack creation/mutation is the
# user's responsibility).
# Windows implementation; macOS/Linux use block-vcs-writes.sh.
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
# Fails CLOSED: when no command can be read from the payload, or when a pass cannot finish,
# the hook denies the call with its could-not-read message. Every path exits 0.
# "onFailure": "block" in the hook registration covers what the script cannot answer: a timeout
# and a failure to start.
# See hooks/README.md for install and tuning.

$ErrorActionPreference = 'Stop'
# Strict mode turns an index past the end, a missing property, and an unset variable into an
# exception, which the catch below answers with a denial.
Set-StrictMode -Version Latest

# The three denials are complete JSON objects. No message holds a double quote, a backslash, or a
# control character, so each one sits in its JSON string unescaped.
$gitDeny = @'
{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"Blocked: this command runs a git write (commit, add, or stash), and the block-vcs-writes hook on this machine denies those whoever asked. While it is installed: never stage, never commit, never stash; leave the working tree exactly as your file edits made it, tell the user the write was blocked, and do not reach the same write another way. The user runs it or removes the hook. Read-only inspection goes through the git-ops MCP. See brain/knowledge/coding-general.md, Version control hygiene."}}
'@

$stackDeny = @'
{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"Blocked: every gh stack subcommand except 'view' creates, restructures, or submits PR stacks, and the block-vcs-writes hook on this machine denies the plain gh stack forms of those whoever asked. By default stack management is the user's responsibility; while the hook is installed the only permitted call is 'gh stack view' (stack detection). Tell the user the write was blocked, and do not reach it another way. See brain/knowledge/github-pr-stacks.md, Hard Rules."}}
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

# Returns the token without its directory part and without a trailing .exe, in lower case.
function Get-LeadWord([string]$token) {
    $lead = $token.Substring($token.LastIndexOfAny($pathSeparators) + 1).ToLowerInvariant()
    if ($lead.EndsWith('.exe', [System.StringComparison]::Ordinal)) {
        return $lead.Substring(0, $lead.Length - 4)
    }
    return $lead
}

# Returns 'git', 'stack', or 'allow' for the tokens of one statement.
function Get-StatementVerdict([string[]]$tokens) {
    $lead = Get-LeadWord $tokens[0]
    if ($lead -ceq 'git') {
        $i = 1
        while ($i -lt $tokens.Count) {
            if ($tokens[$i] -in $gitValueOpts) { $i += 2; continue }
            if ($tokens[$i].StartsWith('-', [System.StringComparison]::Ordinal)) { $i += 1; continue }
            break
        }
        if ($i -lt $tokens.Count) {
            $sub = $tokens[$i].ToLowerInvariant()
            if ($sub -ceq 'commit' -or $sub -ceq 'add') { return 'git' }
            if ($sub -ceq 'stash') {
                $next = ''
                if ($i + 1 -lt $tokens.Count) { $next = $tokens[$i + 1].ToLowerInvariant() }
                if ($next -cne 'list' -and $next -cne 'show') { return 'git' }
            }
        }
    }
    elseif ($lead -ceq 'gh') {
        $i = 1
        while ($i -lt $tokens.Count -and $tokens[$i].StartsWith('-', [System.StringComparison]::Ordinal)) { $i += 1 }
        if ($i -lt $tokens.Count -and $tokens[$i] -ieq 'stack') {
            $j = $i + 1
            while ($j -lt $tokens.Count -and $tokens[$j].StartsWith('-', [System.StringComparison]::Ordinal)) { $j += 1 }
            if ($j -lt $tokens.Count -and $tokens[$j].ToLowerInvariant() -cne 'view') { return 'stack' }
        }
    }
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

# Returns the verdict for the command string of a nested shell in the statement, or 'allow'.
#   - bash, sh, zsh, dash, ksh: each token after the first option that is one dash and letters
#     with a lower-case c is read again in bash mode.
#   - pwsh, powershell: the tokens after the first -Command parameter, joined with spaces, are
#     read again in PowerShell mode. The parameter is a token that starts with --, -, or / and
#     whose rest is c or a longer prefix of command, in any case.
function Get-NestedVerdict([string[]]$tokens, [int]$level) {
    $lead = Get-LeadWord $tokens[0]
    if ($posixShells -ccontains $lead) {
        $i = 1
        while ($i -lt $tokens.Count -and -not ($tokens[$i] -cmatch '\A-[A-Za-z]+\z' -and $tokens[$i].Contains('c'))) { $i += 1 }
        for ($j = $i + 1; $j -lt $tokens.Count; $j += 1) {
            $verdict = Get-SecondPassVerdict $tokens[$j] $false ($level + 1)
            if ($verdict -cne 'allow') { return $verdict }
        }
    }
    elseif ($lead -ceq 'pwsh' -or $lead -ceq 'powershell') {
        for ($i = 1; $i -lt $tokens.Count; $i += 1) {
            $token = $tokens[$i]
            $prefixLength = 0
            if ($token.StartsWith('--', [System.StringComparison]::Ordinal)) { $prefixLength = 2 }
            elseif ($token.StartsWith('-', [System.StringComparison]::Ordinal) -or $token.StartsWith('/', [System.StringComparison]::Ordinal)) { $prefixLength = 1 }
            $nameLength = $token.Length - $prefixLength
            if ($prefixLength -eq 0 -or $nameLength -lt 1 -or $nameLength -gt 7) { continue }
            $name = $token.Substring($prefixLength).ToLowerInvariant()
            if (-not 'command'.StartsWith($name, [System.StringComparison]::Ordinal)) { continue }
            $rest = [string]::Join(' ', $tokens, $i + 1, $tokens.Count - $i - 1)
            return (Get-SecondPassVerdict $rest $true ($level + 1))
        }
    }
    return 'allow'
}

# The second pass. Returns 'git', 'stack', or 'allow' for a command text, scanned one time,
# left to right:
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
#   - The payload's command is level 0. A nested shell string is read at levels 1 to 3, and a
#     shell string found at level 3 is not read.
function Get-SecondPassVerdict([string]$text, [bool]$powerShellMode, [int]$level) {
    $escape = [char]92
    if ($powerShellMode) { $escape = [char]96 }
    $bareStops = [char[]]@(' ', "`t", "`r", "`n", ';', '|', '&', "'", '"', $escape)
    $quotedStops = [char[]]@('"', $escape)
    $tokens = New-Object 'System.Collections.Generic.List[string]'
    $current = New-Object System.Text.StringBuilder
    $inToken = $false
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

        if ($c -ceq ' ' -or $c -ceq "`t" -or $c -ceq "`r") {
            if ($inToken) { [void]$tokens.Add($current.ToString()); [void]$current.Clear(); $inToken = $false }
            $i += 1
        }
        elseif ($c -ceq "`n" -or $c -ceq ';' -or $c -ceq '|' -or ($c -ceq '&' -and $hasNext -and $text[$i + 1] -ceq '&')) {
            if ($inToken) { [void]$tokens.Add($current.ToString()); [void]$current.Clear(); $inToken = $false }
            if ($tokens.Count -gt 0) {
                $statement = $tokens.ToArray()
                $verdict = Get-StatementVerdict $statement
                if ($verdict -ceq 'allow' -and $level -lt $maxNestedLevel) { $verdict = Get-NestedVerdict $statement $level }
                if ($verdict -cne 'allow') { return $verdict }
                [void]$tokens.Clear()
            }
            if ($c -ceq '&') { $i += 2 } else { $i += 1 }
        }
        elseif ($c -ceq '&') {
            [void]$current.Append($c)
            $inToken = $true
            $i += 1
        }
        elseif ($c -ceq $escape) {
            if (-not $hasNext) { $i += 1 }
            elseif ($text[$i + 1] -ceq "`n") { $i += 2 }
            elseif ($powerShellMode -and $text[$i + 1] -ceq "`r" -and ($i + 2) -lt $length -and $text[$i + 2] -ceq "`n") { $i += 3 }
            else { [void]$current.Append($text[$i + 1]); $inToken = $true; $i += 2 }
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
                elseif ($powerShellMode) { [void]$current.Append($text[$i + 1]); $i += 2 }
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
            if ($verdict -ceq 'allow') { $verdict = Get-SecondPassVerdict $command $powerShellMode 0 }
        }
    }
} catch {
    $verdict = 'unread'
}

if ($verdict -ceq 'git') { $gitDeny }
elseif ($verdict -ceq 'stack') { $stackDeny }
elseif ($verdict -cne 'allow') { $unreadDeny }
exit 0
