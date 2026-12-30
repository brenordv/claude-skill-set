#requires -Version 5
# PreToolUse hook for the NATIVE Glob/Grep/Read tools: deny when the target of a file search, listing,
# or read is a secret-looking file (.env, appsettings.json, secrets.*, credentials.*, *.key/*.pem,
# master.key, .htpasswd, ...). Windows implementation; macOS/Linux use guard-file-targets.sh.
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
# name in the rest of the target is denied. The secret pattern and the protected-store pattern
# are each tested with the case rules of the thread culture and with the culture-invariant case
# rules, and a match of either counts. The sample-suffix test uses the case rules of the thread
# culture only.
#
# Fails CLOSED: when the payload cannot be read, or when the hook has a fault, the hook denies
# the call with its could-not-read message. Every path exits 0. "onFailure": "block" in the hook
# registration covers what the script cannot answer: a timeout and a failure to start. A call of
# a tool other than Glob, Grep, and Read is allowed.
# See hooks/README.md for install and tuning.

$ErrorActionPreference = 'Stop'
# Strict mode turns a missing property and an unset variable into an exception, which the catch
# below answers with a denial.
Set-StrictMode -Version Latest

# The three denials are complete JSON objects. No message holds a double quote, a backslash, or a
# control character, so each one sits in its JSON string unescaped.
$secretDeny = @'
{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"Blocked: this Glob/Grep/Read targets a secret-looking file (.env, .envrc, appsettings.json, *.settings.json, secrets.*, credentials.*, secrets* and credentials* globs, *.credentials, a secrets or credentials file with no extension or with a - or _ suffix (a path or URL that ends in /secrets or /credentials counts), a name ending in secrets or credentials with a config extension, *.key, *.pem, *.pfx, *.p12, *.jks, *.keystore, *.tfvars, *.tfstate, *.p8, *.pk8, *.asc, *.gpg, *.jwk, *.jwks, *.pkcs12, *.ppk, master.key, private_key, id_rsa, id_ed25519, id_ecdsa, id_dsa, .htpasswd, .npmrc, .netrc, _netrc, .pypirc, .git-credentials, .docker/config.json, anything under .docker in a home directory, .config/gcloud, anything under .ssh/, .aws/, .gnupg/, .kube/). Seeking a secret file is off-limits, not only reading one: its existence and location are not yours to map, and opening it pulls secret material into context. If you need a non-secret sample, target its .example/.template/.sample instead. A sample name clears only itself: a secret-looking name in the same pattern or path stays denied. Give the full name of the sample file, with no wildcard and no brace. If the sample file is in a secret directory such as .ssh, tell the user. A source file that only carries the name (secrets.py, Credentials.cs) is denied too: tell the user, and do not reach it another way. A directory named secrets or credentials given as a bare path is denied too: give it a trailing slash (src/credentials/). hooks/README.md lists the accepted false denials. See brain/knowledge/text-search-operations.md."}}
'@

$storeDeny = @'
{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"Blocked: this Glob/Grep/Read targets the backing store of an MCP server (vault storage, text-edit journal, or similar). Those stores are tool-only: use the owning server's MCP tools (vault_list, vault_get, ...) instead of touching its files, and report a failing tool call rather than working around it through the filesystem. See brain/knowledge/vault-operations.md, Hard Rules."}}
'@

$unreadDeny = @'
{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"Blocked: the guard-file-targets hook on this machine could not read a target from this tool call, so the hook did not judge the target and denies the call. Possible causes: the payload did not parse, a target field was missing or was not text, a pattern in the script is not valid, the copy of the script is damaged, or the hook had a fault. Tell the user to copy guard-file-targets.ps1 from the claude-skill-set repository again, and to read the guard-file-targets section, Failure behavior, in hooks/README.md of that repository. To turn the hook off, the user removes the guard-file-targets group from hooks.PreToolUse in the Claude Code settings and restarts Claude Code. Do not retry the call, and do not reach the same file another way."}}
'@

# A file that looks like a secret.
$secret = '\.env\b|appsettings\.json|appsettings\.\w+\.json|secrets\.(json|yaml|yml)|credentials\.(json|yaml)|(^|[^A-Za-z0-9_])(secrets|credentials)\.(\*|\?|\{|\[|[A-Za-z0-9_]+([^A-Za-z0-9_(]|$))|\.key\b|\.pem\b|\.pfx\b|\.p12\b|\.jks\b|\.keystore\b|master\.key|private_key|\.htpasswd|(^|[^A-Za-z0-9_])\.(ssh|aws|gnupg|kube)([^-A-Za-z0-9_]|$)|\.config[/\\]gcloud|\.docker[/\\]config\.json|(^|[^A-Za-z0-9_])id_(rsa|ed25519|ecdsa|dsa)|(^|[^A-Za-z0-9_])(\.npmrc|\.netrc|_netrc|\.pypirc|\.git-credentials|\.envrc)([^A-Za-z0-9_]|$)|\.(tfvars|tfstate|p8|pk8|asc|gpg|jwk|jwks|pkcs12|ppk)([^A-Za-z0-9_]|$)|\.settings\.json|(^|[/\\])credentials([^-A-Za-z0-9_/\\]|$)|(^|[^A-Za-z0-9_])(secrets|credentials)\*|\.credentials([^A-Za-z0-9_(]|$)|(~|\$[{]?HOME[}]?"?|\$env:USERPROFILE|%USERPROFILE%|(^|[ "=<>(:])[/\\]((home|Users)[/\\][^/\\ ]+|root))[/\\]\.docker([^-A-Za-z0-9_]|$)|(^|[/\\])secrets([^-A-Za-z0-9_/\\]|$)|(^|[ "=])credentials"?( *$| *(\||&|<|>|\)|;))|(^|[/\\])(secrets|credentials)[-_][A-Za-z0-9_-]*([^-A-Za-z0-9_./\\]|$)|(^|[^A-Za-z0-9_])(cat|head|tail|less|bat|cp|tee|base64|xxd|strings|Get-Content|gc) +"?(secrets|credentials)([-_][A-Za-z0-9_-]*)?([^-A-Za-z0-9_./\\(]|$)|(secrets|credentials)\.(\*|yml|toml|ini|cfg|conf|config|properties|xml|txt|csv|enc|bak)([^A-Za-z0-9_(]|$)'
# A sample suffix. A candidate with no sample suffix holds no sample name.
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
# Backing stores owned by MCP servers (vault storage, text-edit journal): tool-only access, never
# direct file targeting. MACHINE CONFIG: set to a regex matching THIS machine's store locations,
# e.g. '\.file-vault([\\/]|$)|\.text-edit-journal([\\/]|$)'. Empty string = check disabled.
# Keep in sync with the same setting in block-secrets.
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
    $toolName = $payload.PSObject.Properties['tool_name']
    if (($null -ne $toolName) -and ($toolName.Value -is [string])) {
        $tool = $toolName.Value
        # The target fields of each judged tool. Grep's pattern is a content regex, not a path, so
        # it is excluded. Read needs file_path and Glob needs pattern; each other field is optional.
        $fieldNames = $null
        $requiredName = ''
        switch ($tool) {
            'Glob' { $fieldNames = @('pattern', 'path'); $requiredName = 'pattern' }
            'Grep' { $fieldNames = @('glob', 'path') }
            'Read' { $fieldNames = @('file_path'); $requiredName = 'file_path' }
        }
        if ($null -eq $fieldNames) {
            $verdict = 'allow'
        }
        else {
            $toolInput = $payload.PSObject.Properties['tool_input']
            if (($null -ne $toolInput) -and ($toolInput.Value -is [System.Management.Automation.PSCustomObject])) {
                $readable = $true
                $parts = New-Object 'System.Collections.Generic.List[string]'
                foreach ($name in $fieldNames) {
                    $field = $toolInput.Value.PSObject.Properties[$name]
                    if (($null -eq $field) -or ($null -eq $field.Value)) {
                        if ($name -ceq $requiredName) { $readable = $false }
                    }
                    elseif ($field.Value -is [string]) {
                        if ($field.Value.Length -gt 0) { [void]$parts.Add($field.Value) }
                    }
                    else {
                        $readable = $false
                    }
                }
                if ($readable) {
                    $candidate = $parts.ToArray() -join ' '
                    # A sample name clears only itself: when the candidate holds a sample suffix,
                    # the secret pattern is tested again on the candidate without its sample names.
                    if ([string]::IsNullOrWhiteSpace($candidate)) {
                        $verdict = 'allow'
                    }
                    elseif ($protectedStores -and (Test-AnyCase $candidate $protectedStores)) {
                        $verdict = 'store'
                    }
                    elseif ((Test-AnyCase $candidate $secret) -and (($candidate -notmatch $safe) -or (Test-AnyCase ($candidate -creplace $sampleName, ' ') $secret))) {
                        $verdict = 'secret'
                    }
                    else {
                        $verdict = 'allow'
                    }
                }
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
