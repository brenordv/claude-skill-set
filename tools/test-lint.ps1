#requires -Version 5
# Failing-case harness for tools/lint-repo.ps1; tools/test-lint.sh runs the same cases, bar the
# last, against tools/lint-repo.sh. The repo's own lint run only sees a clean tree, so nothing else executes a
# [hidden] finding line or the arms that report a failed file listing. The lint takes the
# directory above its own as the repo root, so this harness copies it into a scratch directory
# and runs the copy four times:
#
#   1. no-git:         the root holds no .git and sits inside another git work tree, where git
#                      by itself would list nothing and succeed. Expect the listing finding,
#                      exit 1.
#   2. findings:       a git repository whose tracked files hold characters from the [hidden]
#                      set, beside files the check stays silent on. Expect exactly the lines
#                      below, exit 1.
#   3. bad-git:        .git replaced by a file git rejects. Expect the listing finding, exit 1.
#   4. no-git-on-path: git is not on PATH. Expect the lint's own error line, then the listing
#                      finding, exit 1.
#
# Fixtures are built from code points, so this file stays ASCII. The lint's output is read back
# from a file written in the console code page, so the one line that carries a non-ASCII file
# name is matched by its start and its end. The cases are declared here and again in
# test-lint.sh on purpose; keep both in sync.
#
#   powershell.exe -NoProfile -ExecutionPolicy Bypass -File tools\test-lint.ps1
#
# Exit codes: 0 all cases green, 1 a case failed, 2 harness/setup error.

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

function Fail-Setup([string]$problem) {
    [Console]::Error.WriteLine("test-lint: $problem")
    exit 2
}

$lint = Join-Path $PSScriptRoot 'lint-repo.ps1'
if (-not (Test-Path -LiteralPath $lint -PathType Leaf)) { Fail-Setup "lint script not found: $lint" }
if ($null -eq (Get-Command git -ErrorAction SilentlyContinue)) { Fail-Setup 'git not found on PATH' }
if ($null -eq (Get-Command powershell.exe -ErrorAction SilentlyContinue)) { Fail-Setup 'powershell.exe not found on PATH' }

$scratch = Join-Path ([System.IO.Path]::GetTempPath()) ('test-lint-' + [Guid]::NewGuid().ToString('N'))
if ($scratch.Contains('"')) { Fail-Setup "path contains a double quote, refusing: $scratch" }
$root = Join-Path $scratch 'outer\repo'
$lintCopy = Join-Path $root 'tools\lint-repo.ps1'
$outFile = Join-Path $scratch 'stdout.txt'
$errFile = Join-Path $scratch 'stderr.txt'

$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
$message = '[hidden] bidirectional control, zero-width, or tag character'
$zero = '[hidden] zero byte in a text file (re-save it as UTF-8)'
$listing = 'lint-repo: [hidden] could not list files (git ls-files failed)'
$findings = 'lint-repo: findings above'
$nameEnd = "me.txt: $message in the file name"
$nameLine = "na<U+202E>$nameEnd"
$script:failCount = 0

function Invoke-Redirected([string]$file, [string[]]$arguments) {
    $proc = Start-Process -FilePath $file -ArgumentList $arguments -WorkingDirectory $root `
        -RedirectStandardOutput $outFile -RedirectStandardError $errFile -NoNewWindow -PassThru -Wait
    return $proc.ExitCode
}

function Invoke-Git([string[]]$arguments) {
    $rc = Invoke-Redirected 'git' $arguments
    if ($rc -ne 0) {
        $joined = $arguments -join ' '
        $detail = [System.IO.File]::ReadAllText($errFile)
        Fail-Setup "git $joined exited ${rc}: $detail"
    }
}

function Write-Fixture([string]$relative, [string]$text) {
    [System.IO.File]::WriteAllBytes((Join-Path $root $relative), $utf8NoBom.GetBytes($text))
}

# $extraMin and $extraMax bound the lines that start with 'lint-repo: ' and are neither the
# listing finding nor the closing line: the lint's catch arm prints one.
function Test-Case([string]$name, [string[]]$expected, [int]$extraMin, [int]$extraMax) {
    $arguments = @('-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File', ('"{0}"' -f $lintCopy))
    $rc = Invoke-Redirected 'powershell.exe' $arguments
    $out = [System.IO.File]::ReadAllText($outFile)
    $err = [System.IO.File]::ReadAllText($errFile)
    $got = New-Object System.Collections.Generic.List[string]
    $extra = 0
    foreach ($line in $out.Split("`n")) {
        $text = $line.TrimEnd([char]"`r")
        if ($text -eq '') { continue }
        if ($text.StartsWith('na', [StringComparison]::Ordinal) -and $text.EndsWith($nameEnd, [StringComparison]::Ordinal)) {
            $got.Add($nameLine)
        } elseif ($text.StartsWith('lint-repo: ', [StringComparison]::Ordinal) -and $text -cne $listing -and $text -cne $findings) {
            $extra++
        } else {
            $got.Add($text)
        }
    }
    $gotSorted = $got.ToArray()
    [Array]::Sort($gotSorted, [StringComparer]::Ordinal)
    $wantSorted = [string[]]$expected.Clone()
    [Array]::Sort($wantSorted, [StringComparer]::Ordinal)
    $gotText = $gotSorted -join "`n"
    $wantText = $wantSorted -join "`n"
    $reason = ''
    if ($rc -ne 1) { $reason = 'exit' }
    elseif ($gotText -cne $wantText) { $reason = 'lines' }
    elseif ($extra -lt $extraMin -or $extra -gt $extraMax) { $reason = 'count' }
    if ($reason -ne '') {
        $script:failCount++
        [Console]::Out.WriteLine("tools/lint-repo.ps1: [lint-case] case `"$name`": ${reason}: expected exit 1, $extraMin to $extraMax error lines, and:")
        [Console]::Out.WriteLine($wantText)
        [Console]::Out.WriteLine("    got exit $rc, $extra error lines, and:")
        [Console]::Out.WriteLine($gotText)
        [Console]::Out.WriteLine('    stderr: ' + ($err -replace "[`r`n]+", ' '))
    }
}

try {
    [void](New-Item -ItemType Directory -Path (Join-Path $root 'tools') -Force)
    [void](New-Item -ItemType Directory -Path (Join-Path $root 'sub dir') -Force)
    Copy-Item -LiteralPath $lint -Destination $lintCopy
    Invoke-Git @('-C', '..', 'init', '-q')

    Test-Case 'no-git' @($listing, $findings) 0 0

    Invoke-Git @('init', '-q')
    Write-Fixture 'bidi.txt' ("plain`n{0} rtl override`n{1} isolate`n" -f [char]0x202E, [char]0x2066)
    Write-Fixture 'zero-width.txt' ("zero{0}width`n" -f [char]0x200B)
    Write-Fixture 'tag.txt' ("plain`ntag {0}{1}`n" -f [char]0xDB40, [char]0xDC41)
    Write-Fixture 'bom-mid.txt' ("a{0}b`n" -f [char]0xFEFF)
    Write-Fixture 'sub dir\deep file.md' ("mark {0}`n" -f [char]0x200F)
    Write-Fixture '-dash.txt' ("joiner {0}`n" -f [char]0x200D)
    Write-Fixture ('na{0}me.txt' -f [char]0x202E) "clean`n"
    Write-Fixture 'bom-lead.txt' ("{0}leading mark only`n" -f [char]0xFEFF)
    # binary.bin holds a zero byte under a name with no text suffix, so it is skipped whatever
    # else it holds. The four files after it hold one under a text name: each is a finding,
    # zero.txt is still read for the hidden character on its second line, and NOTES.MD shows
    # that the suffix matches in any letter case.
    Write-Fixture 'binary.bin' ("{0}{1}binary`n" -f [char]0x202E, [char]0)
    Write-Fixture 'zero.txt' ("plain`n{0} after{1}zero`n" -f [char]0x202E, [char]0)
    Write-Fixture 'zero-only.json' ('{"a":"' + [char]0 + '"}' + "`n")
    Write-Fixture 'sub dir\.editorconfig' ("root = true{0}`n" -f [char]0)
    Write-Fixture 'NOTES.MD' ("upper{0}case`n" -f [char]0)
    Write-Fixture 'neighbours.txt' ("{0} {1} {2} {3} {4} {5} {6} {7} {8}{9}`n" -f `
        [char]0x200A, [char]0x2010, [char]0x2029, [char]0x202F, [char]0x2061, `
        [char]0x2065, [char]0x206A, [char]0xFEFE, [char]0xDB40, [char]0xDC80)
    Invoke-Git @('-c', 'core.autocrlf=false', 'add', '-A')
    Write-Fixture 'untracked.txt' ("{0}`n" -f [char]0x202E)

    Test-Case 'findings' @(
        "-dash.txt:1: $message",
        "bidi.txt:2: $message",
        "bidi.txt:3: $message",
        "bom-mid.txt:1: $message",
        "sub dir/deep file.md:1: $message",
        "tag.txt:2: $message",
        "zero-width.txt:1: $message",
        "NOTES.MD: $zero",
        "sub dir/.editorconfig: $zero",
        "zero-only.json: $zero",
        "zero.txt: $zero",
        "zero.txt:2: $message",
        $nameLine,
        $findings
    ) 0 0

    Remove-Item -LiteralPath (Join-Path $root '.git') -Recurse -Force
    Write-Fixture '.git' "gitdir: no-such-directory`n"

    Test-Case 'bad-git' @($listing, $findings) 0 1

    $savedPath = $env:PATH
    try {
        $env:PATH = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0'
        Test-Case 'no-git-on-path' @($listing, $findings) 1 1
    } finally {
        $env:PATH = $savedPath
    }

    [Console]::Out.WriteLine("test-lint: 4 cases, $($script:failCount) failed")
    if ($script:failCount -gt 0) { exit 1 }
    exit 0
} catch {
    $problem = $_.Exception.Message
    [Console]::Error.WriteLine("test-lint: unexpected error: $problem")
    exit 2
} finally {
    if (Test-Path -LiteralPath $scratch) {
        Remove-Item -LiteralPath $scratch -Recurse -Force -ErrorAction SilentlyContinue
    }
}
