#requires -Version 5
# PreToolUse hook for the Bash and PowerShell tools: block commands that READ, WRITE, or COPY a
# file that looks like a secret (.env, appsettings.json, secrets.*, credentials.*, *.key/*.pem,
# master.key, .htpasswd, ...). Windows implementation; macOS/Linux use block-secrets.sh. Companion
# to route-to-text-tools (shell probing) and guard-file-targets (native Glob/Grep/Read); the three
# hooks are independent and all run on PreToolUse. This one is shell-only: it sees Bash|PowerShell,
# not the native tools, and it blocks touching a secret's content, not merely locating one.
#
# Fails OPEN: any parse error or unexpected fault exits 0 so a legitimate command is never broken.
# See hooks/README.md for install and tuning.

$ErrorActionPreference = 'Stop'

try {
    $raw = [Console]::In.ReadToEnd()
    if ([string]::IsNullOrWhiteSpace($raw)) { exit 0 }
    $command = [string]($raw | ConvertFrom-Json).tool_input.command
    if ([string]::IsNullOrWhiteSpace($command)) { exit 0 }
} catch {
    exit 0
}

function Deny([string]$reason) {
    $out = [pscustomobject]@{
        hookSpecificOutput = [pscustomobject]@{
            hookEventName            = 'PreToolUse'
            permissionDecision       = 'deny'
            permissionDecisionReason = $reason
        }
    }
    $out | ConvertTo-Json -Depth 5 -Compress
    exit 0
}

# A file that looks like a secret.
$secret = '\.env\b|appsettings\.json|appsettings\.\w+\.json|secrets\.(json|yaml|yml)|credentials\.(json|yaml)|(^|[^A-Za-z0-9_])(secrets|credentials)\.(\*|\?|\{|\[|[A-Za-z0-9_]+([^A-Za-z0-9_(]|$))|\.key\b|\.pem\b|\.pfx\b|\.p12\b|\.jks\b|\.keystore\b|master\.key|private_key|\.htpasswd|(^|[^A-Za-z0-9_])\.(ssh|aws|gnupg|kube)([^-A-Za-z0-9_]|$)|\.config[/\\]gcloud|\.docker[/\\]config\.json|(^|[^A-Za-z0-9_])id_(rsa|ed25519|ecdsa|dsa)|(^|[^A-Za-z0-9_])(\.npmrc|\.netrc|_netrc|\.pypirc|\.git-credentials|\.envrc)([^A-Za-z0-9_]|$)|\.(tfvars|tfstate|p8|pk8|asc|gpg|jwk|jwks|pkcs12|ppk)([^A-Za-z0-9_]|$)|\.settings\.json|(^|[/\\])credentials([^-A-Za-z0-9_/\\]|$)|(^|[^A-Za-z0-9_])(secrets|credentials)\*|\.credentials([^A-Za-z0-9_(]|$)|(~|\$[{]?HOME[}]?"?|\$env:USERPROFILE|%USERPROFILE%|(^|[ "=<>(:])[/\\]((home|Users)[/\\][^/\\ ]+|root))[/\\]\.docker([^-A-Za-z0-9_]|$)|(^|[/\\])secrets([^-A-Za-z0-9_/\\]|$)|(^|[ "=])credentials"?( *$| *(\||&|<|>|\)|;))|(^|[/\\])(secrets|credentials)[-_][A-Za-z0-9_-]*([^-A-Za-z0-9_./\\]|$)|(^|[^A-Za-z0-9_])(cat|head|tail|less|bat|cp|tee|base64|xxd|strings|Get-Content|gc) +"?(secrets|credentials)([-_][A-Za-z0-9_-]*)?([^-A-Za-z0-9_./\\(]|$)|(secrets|credentials)\.(\*|yml|toml|ini|cfg|conf|config|properties|xml|txt|csv|enc|bak)([^A-Za-z0-9_(]|$)'
# A non-secret sample that matches a pattern above but is safe to read.
$safe = '\.(example|template|sample)\b'
# The command reads file content, writes it (tee, redirection either direction), copies it, or
# exfiltrates it.
$readExfil = '(cat|head|tail|less|more|type|Get-Content|bat|sed|awk|source|tee)\s|(^|\s)\.\s|cp\s|copy\s|[<>]|curl.*-d.*@|xargs'
# Backing stores owned by MCP servers (vault storage, text-edit journal): tool-only access. Any
# shell command naming the store path is denied, no read construct required, because the store has
# no legitimate shell use. MACHINE CONFIG: set to a regex matching THIS machine's store locations,
# e.g. '\.file-vault([\\/]|$)|\.text-edit-journal([\\/]|$)'. Empty string = check disabled.
# Keep in sync with the same setting in guard-file-targets.
$protectedStores = ''

$storeMsg = @'
Blocked: this command targets the backing store of an MCP server (vault storage, text-edit journal, or similar). Those stores are tool-only: use the owning server's MCP tools (vault_list, vault_get, ...) instead of touching its files, and report a failing tool call rather than working around it through the filesystem. See brain/knowledge/vault-operations.md, Hard Rules.
'@

$msg = @'
Blocked: this command reads, writes, or copies a file matching a secret-file pattern (.env, .envrc, appsettings.json, *.settings.json, secrets.*, credentials.*, secrets* and credentials* globs, *.credentials, a secrets or credentials file with no extension or with a - or _ suffix (a path or URL that ends in /secrets or /credentials counts), a name ending in secrets or credentials with a config extension, *.key, *.pem, *.pfx, *.p12, *.jks, *.keystore, *.tfvars, *.tfstate, *.p8, *.pk8, *.asc, *.gpg, *.jwk, *.jwks, *.pkcs12, *.ppk, master.key, private_key, id_rsa, id_ed25519, id_ecdsa, id_dsa, .htpasswd, .npmrc, .netrc, _netrc, .pypirc, .git-credentials, .docker/config.json, anything under .docker in a home directory, .config/gcloud, anything under .ssh/, .aws/, .gnupg/, .kube/), which would pull secret material into context or alter a secret file. If you need a non-secret sample, point at its .example/.template/.sample. If the target is a source file that only carries the name (secrets.py, Credentials.cs), tell the user and do not reach it another way. If the target is a directory named secrets or credentials, give it a trailing slash; if it is a file, tell the user. If the command only mentions the name (prose that ends in credentials before a pipe or a redirect, a .credentials member in inline code, a branch or URL that carries the name), rephrase it or put the text in a file; hooks/README.md lists the accepted false denials. If the command only passes a key or config path to a tool (ssh -i, scp -i, kubectl --kubeconfig, terraform -var-file) and carries a redirect, a pipe to tee, or a reader word such as tail or cp, run it without that part or tell the user. If this is inline code that names secrets.<name> or credentials.<name> with no call, rephrase it or put the code in a file. For reads of other, non-secret files prefer the text-search MCP, which withholds secret-shaped content on its own. Locating or enumerating secret files is equally off-limits, not only reading them; the ban is on seeking a secret, and the native Glob/Grep/Read tools are covered by the guard-file-targets hook. See brain/knowledge/text-search-operations.md.
'@

if ($protectedStores -and ($command -imatch $protectedStores)) {
    Deny $storeMsg
}

if (($command -imatch $secret) -and ($command -notmatch $safe) -and ($command -imatch $readExfil)) {
    Deny $msg
}

exit 0
