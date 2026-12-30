#requires -Version 5
# PreToolUse hook for the Bash and PowerShell tools: block commands that READ, WRITE, or COPY a
# file that looks like a secret (.env, appsettings.json, secrets.*, credentials.*, *.key/*.pem,
# master.key, .htpasswd, ...). Windows implementation; macOS/Linux use block-secrets.sh. Companion
# to route-to-text-tools (shell probing) and guard-file-targets (native Glob/Grep/Read); the three
# hooks are independent and all run on PreToolUse. This one is shell-only: it sees Bash|PowerShell,
# not the native tools, and it blocks touching a secret's content, not merely locating one.
#
# A sample name (a name with .example, .template, or .sample) clears only itself: a secret-looking
# name in the rest of the command is judged as usual. The secret pattern, the read, write, or copy
# pattern, and the protected-store pattern are each tested with the case rules of the thread
# culture and with the culture-invariant case rules, and a match of either counts. The
# sample-suffix test uses the case rules of the thread culture only.
#
# Fails CLOSED: when the payload cannot be read, or when the hook has a fault, the hook denies
# the call with its could-not-read message. Every path exits 0. "onFailure": "block" in the hook
# registration covers what the script cannot answer: a timeout and a failure to start.
# See hooks/README.md for install and tuning.

$ErrorActionPreference = 'Stop'
# Strict mode turns a missing property and an unset variable into an exception, which the catch
# below answers with a denial.
Set-StrictMode -Version Latest

# The three denials are complete JSON objects. No message holds a double quote, a backslash, or a
# control character, so each one sits in its JSON string unescaped.
$secretDeny = @'
{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"Blocked: this command reads, writes, or copies a file matching a secret-file pattern (.env, .envrc, appsettings.json, *.settings.json, secrets.*, credentials.*, secrets* and credentials* globs, *.credentials, a secrets or credentials file with no extension or with a - or _ suffix (a path or URL that ends in /secrets or /credentials counts), a name ending in secrets or credentials with a config extension, *.key, *.pem, *.pfx, *.p12, *.jks, *.keystore, *.tfvars, *.tfstate, *.p8, *.pk8, *.asc, *.gpg, *.jwk, *.jwks, *.pkcs12, *.ppk, master.key, private_key, id_rsa, id_ed25519, id_ecdsa, id_dsa, .htpasswd, .npmrc, .netrc, _netrc, .pypirc, .git-credentials, .docker/config.json, anything under .docker in a home directory, .config/gcloud, anything under .ssh/, .aws/, .gnupg/, .kube/), which would pull secret material into context or alter a secret file. If you need a non-secret sample, point at its .example/.template/.sample. A sample name clears only itself: a command that also names a secret-looking file stays denied. To read a sample file, give its full name with no wildcard, in a command of its own. If the command writes or copies to a secret-looking file, or the sample file is in a secret directory such as .ssh, tell the user to run it. If the target is a source file that only carries the name (secrets.py, Credentials.cs), tell the user and do not reach it another way. If the target is a directory named secrets or credentials, give it a trailing slash; if it is a file, tell the user. If the command only mentions the name (prose that ends in credentials before a pipe or a redirect, a .credentials member in inline code, a branch or URL that carries the name), rephrase it or put the text in a file; hooks/README.md lists the accepted false denials. If the command only passes a key or config path to a tool (ssh -i, scp -i, kubectl --kubeconfig, terraform -var-file) and carries a redirect, a pipe to tee, or a reader word such as tail or cp, run it without that part or tell the user. If this is inline code that names secrets.<name> or credentials.<name> with no call, rephrase it or put the code in a file. For reads of other, non-secret files prefer the text-search MCP, which withholds secret-shaped content on its own. Locating or enumerating secret files is equally off-limits, not only reading them; the ban is on seeking a secret, and the native Glob/Grep/Read tools are covered by the guard-file-targets hook. See brain/knowledge/text-search-operations.md."}}
'@

$storeDeny = @'
{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"Blocked: this command targets the backing store of an MCP server (vault storage, text-edit journal, or similar). Those stores are tool-only: use the owning server's MCP tools (vault_list, vault_get, ...) instead of touching its files, and report a failing tool call rather than working around it through the filesystem. See brain/knowledge/vault-operations.md, Hard Rules."}}
'@

$unreadDeny = @'
{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"Blocked: the block-secrets hook on this machine could not read a command from this tool call, so the hook did not judge the command and denies the call. Possible causes: the payload did not parse or carried no command text, a pattern in the script is not valid, the copy of the script is damaged, or the hook had a fault. Tell the user to copy block-secrets.ps1 from the claude-skill-set repository again, and to read the block-secrets section, Failure behavior, in hooks/README.md of that repository. To turn the hook off, the user removes the block-secrets group from hooks.PreToolUse in the Claude Code settings and restarts Claude Code. Do not retry the call, and do not reach the same command another way."}}
'@

# A file that looks like a secret.
$secret = '\.env\b|appsettings\.json|appsettings\.\w+\.json|secrets\.(json|yaml|yml)|credentials\.(json|yaml)|(^|[^A-Za-z0-9_])(secrets|credentials)\.(\*|\?|\{|\[|[A-Za-z0-9_]+([^A-Za-z0-9_(]|$))|\.key\b|\.pem\b|\.pfx\b|\.p12\b|\.jks\b|\.keystore\b|master\.key|private_key|\.htpasswd|(^|[^A-Za-z0-9_])\.(ssh|aws|gnupg|kube)([^-A-Za-z0-9_]|$)|\.config[/\\]gcloud|\.docker[/\\]config\.json|(^|[^A-Za-z0-9_])id_(rsa|ed25519|ecdsa|dsa)|(^|[^A-Za-z0-9_])(\.npmrc|\.netrc|_netrc|\.pypirc|\.git-credentials|\.envrc)([^A-Za-z0-9_]|$)|\.(tfvars|tfstate|p8|pk8|asc|gpg|jwk|jwks|pkcs12|ppk)([^A-Za-z0-9_]|$)|\.settings\.json|(^|[/\\])credentials([^-A-Za-z0-9_/\\]|$)|(^|[^A-Za-z0-9_])(secrets|credentials)\*|\.credentials([^A-Za-z0-9_(]|$)|(~|\$[{]?HOME[}]?"?|\$env:USERPROFILE|%USERPROFILE%|(^|[ "=<>(:])[/\\]((home|Users)[/\\][^/\\ ]+|root))[/\\]\.docker([^-A-Za-z0-9_]|$)|(^|[/\\])secrets([^-A-Za-z0-9_/\\]|$)|(^|[ "=])credentials"?( *$| *(\||&|<|>|\)|;))|(^|[/\\])(secrets|credentials)[-_][A-Za-z0-9_-]*([^-A-Za-z0-9_./\\]|$)|(^|[^A-Za-z0-9_])(cat|head|tail|less|bat|cp|tee|base64|xxd|strings|Get-Content|gc) +"?(secrets|credentials)([-_][A-Za-z0-9_-]*)?([^-A-Za-z0-9_./\\(]|$)|(secrets|credentials)\.(\*|yml|toml|ini|cfg|conf|config|properties|xml|txt|csv|enc|bak)([^A-Za-z0-9_(]|$)'
# A sample suffix. A command with no sample suffix holds no sample name.
$safe = '\.(example|template|sample)\b'
# A sample name: a longest run of ASCII letters, digits, "_", ".", and "-" that holds a sample
# suffix (.example, .template, or .sample, in any letter case) at the end of the text or before an
# ASCII character that is not a letter, a digit, or "_". Use it with -creplace: the classes list
# both letter cases, so they match ASCII only in each culture. The group (?i:...) follows the
# culture of the thread. The three suffix words hold no letter i, so each culture matches them the
# same way. A suffix word with the letter i does not match under a culture such as tr-TR, and a
# miss gives a denial. The assertion at the start lets a match begin only where a run begins,
# which keeps the time linear on a long run. Keep the three suffix words in sync with $safe.
$sampleName = '(?<![A-Za-z0-9_.-])[A-Za-z0-9_.-]*\.(?i:example|template|sample)(?![A-Za-z0-9_]|[^\x00-\x7F])[A-Za-z0-9_.-]*'
# The command reads file content, writes it (tee, redirection either direction), copies it, or
# exfiltrates it. gc, the PowerShell alias of Get-Content, counts only as a command word: at the
# start of the text or after whitespace, ";", "|", "&", "(", or "{", and before whitespace.
$readExfil = '(cat|head|tail|less|more|type|Get-Content|bat|sed|awk|source|tee)\s|(^|[\s;|&({])gc\s|(^|\s)\.\s|cp\s|copy\s|[<>]|curl.*-d.*@|xargs'
# Backing stores owned by MCP servers (vault storage, text-edit journal): tool-only access. Any
# shell command naming the store path is denied, no read construct required, because the store has
# no legitimate shell use. MACHINE CONFIG: set to a regex matching THIS machine's store locations,
# e.g. '\.file-vault([\\/]|$)|\.text-edit-journal([\\/]|$)'. Empty string = check disabled.
# Keep in sync with the same setting in guard-file-targets.
$protectedStores = ''

# True when the pattern matches the text without regard to letter case, with the case rules of the
# thread culture or with the culture-invariant case rules. Under a culture such as tr-TR, the
# first test does not match the pattern letter i with I, and the second test does.
$invariantIgnoreCase = [System.Text.RegularExpressions.RegexOptions]::IgnoreCase -bor [System.Text.RegularExpressions.RegexOptions]::CultureInvariant
function Test-AnyCase([string]$text, [string]$pattern) {
    return (($text -imatch $pattern) -or [regex]::IsMatch($text, $pattern, $invariantIgnoreCase))
}

# The verdict is 'allow', 'secret', 'store', or 'unread'. Only 'allow' prints nothing.
$verdict = 'unread'
try {
    $utf8 = New-Object System.Text.UTF8Encoding $false
    $reader = New-Object System.IO.StreamReader -ArgumentList ([Console]::OpenStandardInput()), $utf8
    $payload = $reader.ReadToEnd() | ConvertFrom-Json
    $toolInput = $payload.PSObject.Properties['tool_input']
    if (($null -ne $toolInput) -and ($toolInput.Value -is [System.Management.Automation.PSCustomObject])) {
        $commandField = $toolInput.Value.PSObject.Properties['command']
        if (($null -ne $commandField) -and ($commandField.Value -is [string])) {
            $command = $commandField.Value
            # A sample name clears only itself: when the command holds a sample suffix, the secret
            # pattern is tested again on the command without its sample names. The read, write, or
            # copy test stays on the whole command.
            if ($protectedStores -and (Test-AnyCase $command $protectedStores)) {
                $verdict = 'store'
            }
            elseif ((Test-AnyCase $command $secret) -and (($command -notmatch $safe) -or (Test-AnyCase ($command -creplace $sampleName, ' ') $secret)) -and (Test-AnyCase $command $readExfil)) {
                $verdict = 'secret'
            }
            else {
                $verdict = 'allow'
            }
        }
    }
} catch {
    $verdict = 'unread'
}

if ($verdict -ceq 'secret') { $secretDeny }
elseif ($verdict -ceq 'store') { $storeDeny }
elseif ($verdict -cne 'allow') { $unreadDeny }
exit 0
