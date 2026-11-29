<#
.SYNOPSIS
Runs one read-only Codex web research task and writes its final answer to a file.

.DESCRIPTION
Finds the Codex CLI that ships with the Codex desktop app, then runs
`codex exec` with live web search, a read-only sandbox and no saved session,
inside an empty folder outside the repository. The brief is read from a file
and sent on stdin as UTF-8, so quotes and non-ASCII text survive Windows
PowerShell 5.1.

Writes into -OutDir:
  answer.md   Codex's final message
  codex.log   full console output (search queries, warnings, errors)

Exit code: 0 on success; Codex's own exit code, or 1 for a setup error.

.EXAMPLE
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/agent/codex-research.ps1 -BriefFile <scratchpad>\brief.md -OutDir <scratchpad>\codex-run1
#>
param(
    [Parameter(Mandatory = $true)][string]$BriefFile,
    [Parameter(Mandatory = $true)][string]$OutDir,
    [string]$Model,
    [ValidateSet('', 'low', 'medium', 'high', 'xhigh')][string]$Effort = '',
    [switch]$Locate
)

$ErrorActionPreference = 'Stop'

function Find-CodexCli {
    $onPath = Get-Command codex -ErrorAction SilentlyContinue
    if ($onPath) { return $onPath.Source }
    # The desktop app unpacks its CLI under a hash-named folder that changes on updates: take the newest.
    $unpacked = Get-ChildItem "$env:LOCALAPPDATA\OpenAI\Codex\bin\*\codex.exe" -ErrorAction SilentlyContinue |
        Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if ($unpacked) { return $unpacked.FullName }
    $pkg = Get-AppxPackage OpenAI.Codex -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($pkg) {
        $packaged = Join-Path $pkg.InstallLocation 'app\resources\codex.exe'
        if (Test-Path $packaged) { return $packaged }
    }
    return $null
}

$codex = Find-CodexCli
if (-not $codex) {
    Write-Error 'Codex CLI not found. Install or open the Codex desktop app once, or install the codex CLI on PATH.'
    exit 1
}
if ($Locate) { Write-Output $codex; exit 0 }

if (-not (Test-Path $BriefFile)) { Write-Error "Brief file not found: $BriefFile"; exit 1 }

$OutDir = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutDir)
$repoRoot = (git -C $PSScriptRoot rev-parse --show-toplevel 2>$null)
if ($repoRoot) {
    $repoFull = [System.IO.Path]::GetFullPath(($repoRoot -replace '/', '\')).TrimEnd('\') + '\'
    if (($OutDir.TrimEnd('\') + '\').StartsWith($repoFull, [System.StringComparison]::OrdinalIgnoreCase)) {
        Write-Error "OutDir must be outside the repository ($repoFull). Use the session scratchpad."
        exit 1
    }
}
if ((Test-Path $OutDir) -and (Get-ChildItem $OutDir -Force | Select-Object -First 1)) {
    Write-Error "OutDir must be empty or new: $OutDir"
    exit 1
}
New-Item -ItemType Directory -Force $OutDir | Out-Null

$answer = Join-Path $OutDir 'answer.md'
$log = Join-Path $OutDir 'codex.log'

$codexArgs = @(
    'exec',
    '-c', 'web_search="live"',
    '-s', 'read-only',
    '--ephemeral',
    '--skip-git-repo-check',
    '--color', 'never',
    '-C', $OutDir,
    '-o', $answer
)
if ($Model) { $codexArgs += @('-m', $Model) }
if ($Effort) { $codexArgs += @('-c', "model_reasoning_effort=`"$Effort`"") }
$codexArgs += '-'

$OutputEncoding = [System.Text.UTF8Encoding]::new($false)
[Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)

Push-Location $OutDir
try {
    $ErrorActionPreference = 'Continue'  # Codex writes progress to stderr
    Get-Content -Raw -Encoding utf8 $BriefFile | & $codex @codexArgs 2>&1 |
        ForEach-Object { "$_" } | Out-File -Encoding utf8 $log
    $code = $LASTEXITCODE
} finally {
    Pop-Location
}

if ($code -ne 0 -or -not (Test-Path $answer) -or -not (Get-Content -Raw $answer)) {
    Write-Output "Codex failed (exit $code). Last log lines from ${log}:"
    Get-Content $log -Tail 20
    if ($code -eq 0) { $code = 1 }
    exit $code
}

Write-Output "Codex: $codex"
Write-Output "Answer: $answer"
Write-Output "Log: $log"
Write-Output "Searches:"
Select-String -Path $log -Pattern '^web search: .+' | ForEach-Object { '  ' + $_.Line }
exit 0
