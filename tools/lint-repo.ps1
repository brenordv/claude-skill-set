#requires -Version 5
# Repo lint: keeps the prose rulebase healthy. Why each check exists is documented in
# tools/README.md; the short version is that this repo's regression class is dead pointers and
# prose that violates its own style rules, and every check below has caught a real instance.
#
# Checks over every .md file (excluding .git):
#   [link]    relative markdown link targets resolve
#   [ref]     backticked, slash-containing *.md path references resolve (tried against the repo
#             root, skills/<path> for the brain/... convention, and the referencing file's folder;
#             bare filenames without a slash are skipped as unresolvable by convention)
#   [style]   no em-dash character (exemption: writing-style.md, which quotes it to ban it)
#   [privacy] no machine-identifying path shapes (Users/<name>, AppData/Local/Temp)
#
# Check over every file git tracks, and its name:
#   [hidden]  no bidirectional control, zero-width, or tag character, no byte order mark past the
#             start of a file, and no zero byte in a file with a text suffix (any other file
#             holding a zero byte is skipped as binary)
#
# Exit 0 = clean, 1 = findings. Windows implementation of lint-repo.sh; keep both in sync.

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$script:fail = $false

function Report([string]$msg) {
    Write-Output $msg
    $script:fail = $true
}

$emDash = [string][char]0x2014

$mdFiles = Get-ChildItem -Path $root -Recurse -Filter '*.md' -File |
    Where-Object { $_.FullName -notmatch '[\\/]\.git[\\/]' }

foreach ($file in $mdFiles) {
    $dir = $file.DirectoryName
    $rel = $file.FullName.Substring($root.Length + 1) -replace '\\', '/'
    $isWritingStyle = $rel -eq 'skills/brain/knowledge/writing-style.md'
    $lines = @(Get-Content -Path $file.FullName -Encoding UTF8)

    $inFence = $false
    for ($i = 0; $i -lt $lines.Count; $i++) {
        $line = $lines[$i]
        $n = $i + 1

        # Fenced code blocks are exempt from the link/ref checks: code samples (a regex like
        # `](Users|home)`) would otherwise parse as links. Style/privacy checks still apply.
        if ($line -match '^\s*```') { $inFence = -not $inFence }
        $proseLine = if ($inFence -or $line -match '^\s*```') { '' } else { $line }

        foreach ($m in [regex]::Matches($proseLine, '\]\(([^)]+)\)')) {
            $target = $m.Groups[1].Value
            if ($target -match '^(https?://|mailto:|#)') { continue }
            $t = ($target -split '#')[0]
            if (-not $t) { continue }
            if (-not (Test-Path (Join-Path $dir $t))) {
                Report "${rel}:${n}: [link] relative link target not found: $target"
            }
        }

        foreach ($m in [regex]::Matches($proseLine, '`([A-Za-z0-9._/-]+\.md)`')) {
            $p = $m.Groups[1].Value
            if ($p -notmatch '/') { continue }
            $ok = (Test-Path (Join-Path $root $p)) -or
                  (Test-Path (Join-Path $root (Join-Path 'skills' $p))) -or
                  (Test-Path (Join-Path $dir $p))
            if (-not $ok) { Report "${rel}:${n}: [ref] backticked path not found: $p" }
        }

        if (-not $isWritingStyle -and $line.Contains($emDash)) {
            Report "${rel}:${n}: [style] em-dash found"
        }

        if ($line -cmatch '[/\\]Users[/\\][A-Za-z0-9._-]+' -or $line -cmatch 'AppData[/\\]+Local[/\\]+Te?mp') {
            Report "${rel}:${n}: [privacy] machine-identifying path shape"
        }
    }
}

# [hidden] The pattern is built from code points so this file stays ASCII. A tag character
# (U+E0000 to U+E007F) is a surrogate pair in a .NET string.
$hiddenPattern = '[{0}-{1}{2}-{3}{4}{5}-{6}{7}]|{8}[{9}-{10}]' -f `
    [char]0x200B, [char]0x200F, [char]0x202A, [char]0x202E, [char]0x2060, `
    [char]0x2066, [char]0x2069, [char]0xFEFF, [char]0xDB40, [char]0xDC00, [char]0xDC7F
$hiddenRegex = New-Object System.Text.RegularExpressions.Regex $hiddenPattern
$hiddenMessage = '[hidden] bidirectional control, zero-width, or tag character'
$zeroMessage = '[hidden] zero byte in a text file (re-save it as UTF-8)'
# A name ending in one of these suffixes, in any letter case, is text: a zero byte in it is a
# finding, and the file is still read for hidden characters. Any other file holding a zero byte
# is skipped as binary.
$textName = '\.(md|sh|ps1|py|json|yml|yaml|toml|tsv|txt|html|css|js|xml|iml|lock|gitignore|gitattributes|editorconfig)$'
$utf8 = New-Object System.Text.UTF8Encoding $false

# git writes UTF-8 paths; Windows PowerShell decodes native output with the console encoding.
$tracked = $null
$consoleEncoding = [Console]::OutputEncoding
try {
    [Console]::OutputEncoding = $utf8
    if (Test-Path -LiteralPath (Join-Path $root '.git')) {
        $raw = & git -C $root ls-files -z
        if ($LASTEXITCODE -eq 0) {
            $tracked = @((@($raw) -join "`n").Split([char]0) | Where-Object { $_ })
        }
    }
}
catch {
    $listError = $_.Exception.Message
    Write-Output "lint-repo: $listError"
    $tracked = $null
}
finally {
    [Console]::OutputEncoding = $consoleEncoding
}

if ($null -eq $tracked) {
    Report 'lint-repo: [hidden] could not list files (git ls-files failed)'
}
else {
    foreach ($path in $tracked) {
        if ($hiddenRegex.IsMatch($path)) {
            Report "${path}: $hiddenMessage in the file name"
        }
        $full = Join-Path $root $path
        if (-not (Test-Path -LiteralPath $full -PathType Leaf)) { continue }
        $isLink = ([IO.File]::GetAttributes($full) -band [IO.FileAttributes]::ReparsePoint) -ne 0
        if ($isLink) { continue }
        $bytes = [IO.File]::ReadAllBytes($full)
        if ([Array]::IndexOf($bytes, [byte]0) -ge 0) {
            if ($path -notmatch $textName) { continue }
            Report "${path}: $zeroMessage"
        }
        $text = $utf8.GetString($bytes)
        if ($text.Length -gt 0 -and $text[0] -eq [char]0xFEFF) { $text = $text.Substring(1) }
        $textLines = $text.Split("`n")
        for ($i = 0; $i -lt $textLines.Length; $i++) {
            if ($hiddenRegex.IsMatch($textLines[$i])) {
                $n = $i + 1
                Report "${path}:${n}: $hiddenMessage"
            }
        }
    }
}

if ($script:fail) {
    Write-Output 'lint-repo: findings above'
    exit 1
}
Write-Output 'lint-repo: clean'
exit 0
