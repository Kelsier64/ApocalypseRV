<#
.SYNOPSIS
Delegates one task to the Codex CLI and prints Codex's final report.

.DESCRIPTION
Finds the Codex CLI that ships with the Codex desktop app and runs `codex exec`
non-interactively with live web search. The brief is read from a file and sent
on stdin as UTF-8, so quotes and non-ASCII text survive Windows PowerShell 5.1.
A mode-specific delegation contract is appended to the brief, so the caller
only writes the task itself.

Modes:
  research  Read-only, ephemeral, inside the empty -OutDir (no repo access).
  read      Read-only, ephemeral, inside the repository root: exploration, review.
  write     Workspace-write, inside the worktree .godot/agent-work/<Topic> on
            branch codex/<Topic> (created from a fresh origin/main if missing).
            Codex tests, commits and pushes to origin/main itself, or stops and
            reports. The session is saved so it can be resumed with -Resume.

-Resume refuses a session that has already used more than 150k tokens, because
every turn resends it; start a fresh run instead, or pass -ForceResume.
The printed header includes the run's token total.

Writes into -OutDir (new or empty, outside the repository):
  answer.md   Codex's final message (also printed)
  codex.log   full console output

Model defaults to gpt-6.2-sol. -Effort (medium, high or xhigh) is required, so
the caller picks it per task instead of inheriting ~/.codex/config.toml;
with -Model gpt-6-luna it defaults to xhigh.

Exit code: 0 when Codex finished; otherwise Codex's exit code, or 1 for a setup error.

.EXAMPLE
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/agent/codex-task.ps1 -Mode write -Topic dust-fix -Effort high -BriefFile <scratchpad>\codex-dust-fix\brief.md -OutDir <scratchpad>\codex-dust-fix\run1
#>
param(
    [ValidateSet('research', 'read', 'write')][string]$Mode = 'research',
    [string]$BriefFile,
    [string]$OutDir,
    [string]$Topic,
    [string]$Resume,
    [string]$Model = 'gpt-6.2-sol',
    [ValidateSet('', 'medium', 'high', 'xhigh')][string]$Effort = '',
    [switch]$ForceResume,
    [switch]$Locate
)

# A resume resends the whole earlier session on every turn, so past this size a fresh run is cheaper.
$resumeTokenLimit = 150000

$ErrorActionPreference = 'Stop'

function Find-CodexCli {
    $onPath = Get-Command codex -ErrorAction SilentlyContinue
    if ($onPath) { return $onPath.Source }
    # Candidates: CLIs the desktop app unpacked under hash-named folders, and the one inside the
    # app package. An unpacked copy can be left behind by an app update (2026-11-30: unpacked
    # 0.167 from 11-10 against packaged 0.171), and the server hides newer models from old
    # clients, so take the newest file of all of them.
    $candidates = @(Get-ChildItem "$env:LOCALAPPDATA\OpenAI\Codex\bin\*\codex.exe" -ErrorAction SilentlyContinue)
    $pkg = Get-AppxPackage OpenAI.Codex -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($pkg) {
        $packaged = Join-Path $pkg.InstallLocation 'app\resources\codex.exe'
        if (Test-Path $packaged) { $candidates += Get-Item $packaged }
    }
    $newest = $candidates | Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if ($newest) { return $newest.FullName }
    return $null
}

function Stop-Setup([string]$message) {
    Write-Output "codex-task: $message"
    exit 1
}

# Tokens a saved session has billed so far (non-cached input plus output), or $null when unknown.
function Get-SessionTokens([string]$sessionId) {
    $file = Get-ChildItem "$env:USERPROFILE\.codex\sessions" -Recurse -Filter "rollout-*$sessionId.jsonl" -ErrorAction SilentlyContinue |
        Select-Object -First 1
    if (-not $file) { return $null }
    $last = Select-String -Path $file.FullName -SimpleMatch '"total_token_usage"' | Select-Object -Last 1
    if (-not $last) { return $null }
    $usage = ($last.Line | ConvertFrom-Json).payload.info.total_token_usage
    return [int64]$usage.input_tokens - [int64]$usage.cached_input_tokens + [int64]$usage.output_tokens
}
$codex = Find-CodexCli
if (-not $codex) { Stop-Setup 'Codex CLI not found. Install or open the Codex desktop app once, or put codex on PATH.' }
if ($Locate) { Write-Output $codex; exit 0 }

if (-not $BriefFile -or -not (Test-Path $BriefFile)) { Stop-Setup "brief file not found: $BriefFile" }
if (-not $OutDir) { Stop-Setup '-OutDir is required.' }
if (-not $Effort -and $Model -eq 'gpt-6-luna') { $Effort = 'xhigh' }
if (-not $Effort) { Stop-Setup '-Effort medium|high|xhigh is required: pick it for this task.' }
if ($Resume -and -not $ForceResume) {
    $spent = Get-SessionTokens $Resume
    if ($spent -gt $resumeTokenLimit) {
        Stop-Setup ("session $Resume has already used {0:N0} tokens (limit {1:N0}). Start a fresh run whose brief quotes what the earlier run found, or pass -ForceResume." -f $spent, $resumeTokenLimit)
    }
}

$repoRoot = (git -C $PSScriptRoot rev-parse --show-toplevel 2>$null)
if (-not $repoRoot) { Stop-Setup 'cannot find the repository root.' }
$repoRoot = $repoRoot -replace '/', '\'

$OutDir = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutDir)
$repoPrefix = $repoRoot.TrimEnd('\') + '\'
if (($OutDir.TrimEnd('\') + '\').StartsWith($repoPrefix, [System.StringComparison]::OrdinalIgnoreCase)) {
    Stop-Setup "OutDir must be outside the repository ($repoRoot). Use the session scratchpad."
}
if ((Test-Path $OutDir) -and (Get-ChildItem $OutDir -Force | Select-Object -First 1)) {
    Stop-Setup "OutDir must be empty or new: $OutDir"
}
New-Item -ItemType Directory -Force $OutDir | Out-Null

$common = @"


---
Delegation contract (from the agent that sent this task):
- You are a delegate. The user is not available to answer questions during this run. Make reasonable choices, and list each assumption in your report.
- End with a final report under 300 words. It is the only part the sending agent reads, so put every result there.
- Keep turns few: every tool call resends this whole conversation. Start from the files the brief names, batch several reads into one command, and read beyond them only when the task needs it.
- Run long commands (tests, Godot imports) in the foreground with a timeout long enough for them to finish. Never start one in the background and poll its logs or result files.
"@

switch ($Mode) {
    'research' {
        $workDir = $OutDir
        $contract = @"
- Use live web search. Do not read or change local files.
- Report findings as bullets. Give each one a source URL, the source's date when shown, and a short verbatim quote (under 25 words) that supports it. Mark anything you could not confirm as unconfirmed, and name conflicts between sources instead of silently picking one.
"@
    }
    'read' {
        $workDir = $repoRoot
        $contract = @"
- Read-only task in this repository. Do not change, stage or commit anything.
- Back every claim about the code with a file:line reference. Mark guesses as guesses.
"@
    }
    'write' {
        if (-not $Topic -or $Topic -notmatch '^[a-z0-9][a-z0-9-]{1,40}$') {
            Stop-Setup 'write mode needs -Topic: lowercase letters, digits and dashes.'
        }
        $workDir = Join-Path $repoRoot ".godot\agent-work\$Topic"
        $branch = "codex/$Topic"
        if (-not (Test-Path $workDir)) {
            if ($Resume) { Stop-Setup "worktree to resume is missing: $workDir" }
            git -C $repoRoot fetch --quiet origin
            if ($LASTEXITCODE -ne 0) { Stop-Setup 'git fetch failed.' }
            git -C $repoRoot worktree add --quiet $workDir -b $branch origin/main
            if ($LASTEXITCODE -ne 0) { Stop-Setup "git worktree add failed for $workDir ($branch)." }
            Write-Output "Created worktree $workDir on $branch (first Godot run there imports from scratch)."
        }
        $contract = @"
- The user approved this delegation, including working in this worktree ($workDir, branch $branch) and landing on origin/main without a PR. This run is the active session for its task: it does the scene integration and verification the task needs. Do not create other worktrees or switch branches.
- Follow AGENTS.md: project rules, smallest tests that cover the change, ISSUES.md for problems you leave behind, one topic per commit with only its own paths staged.
- Test with scripts/test.ps1 -TestFilter for the tests that cover the change. Run the full suite at most once, as the last check before committing, and only when the change touches shared code (core/, save or checkpoint code, world generation) or the brief asks for it. When a full run fails, rerun only the failing tests while you fix them.
- When done and verified: commit, git fetch, rebase onto origin/main, git push origin HEAD:main.
- Do not push, and report instead, when a relevant test fails, the rebase conflicts, the task needs a design decision or a large architecture change, or it would change a save format or a version constant (generation_version, VERSION).
- Report format:
  Status: LANDED | BLOCKED | NEEDS_DECISION
  Commits: hash and subject of each
  Changed: files, one line each on what changed
  Beyond the brief: each behavior you changed that the brief did not ask for (to make tests pass or fix something you found), player-visible changes first (names, values, controls, UI text); otherwise "none"
  Tests: each command run and its pass/fail result
  Not verified: what still needs checking, including a hands-on checklist for the user when feel or visuals changed
  Risks: shared contracts, save data or version constants touched; otherwise "none"
  Assumptions and ISSUES.md entries
"@
    }
}

$briefPath = Join-Path $OutDir 'brief-sent.md'
$brief = (Get-Content -Raw -Encoding utf8 $BriefFile).TrimEnd() + $common + "`n" + $contract
[System.IO.File]::WriteAllText($briefPath, $brief, [System.Text.UTF8Encoding]::new($false))

$answer = Join-Path $OutDir 'answer.md'
$log = Join-Path $OutDir 'codex.log'

$sandbox = if ($Mode -eq 'write') { 'workspace-write' } else { 'read-only' }
# Godot writes its user and cache data under AppData, outside the worktree, so the write sandbox must
# allow it. Git writes (index.lock, commits, push) stay protected by Codex and go through automatic
# approval review, which approved them in the 2026-11-29 smoke test.
$extraRoots = @("$env:APPDATA\Godot", "$env:LOCALAPPDATA\Godot")
if ($Resume) {
    $codexArgs = @('exec', 'resume', $Resume, '-c', "sandbox_mode=`"$sandbox`"")
    if ($Mode -eq 'write') {
        $roots = ($extraRoots + $workDir | ForEach-Object { "'" + $_ + "'" }) -join ', '
        $codexArgs += @('-c', 'approvals_reviewer="guardian_subagent"', '-c', "sandbox_workspace_write.writable_roots=[$roots]")
    }
} elseif ($Mode -eq 'write') {
    # --approve-for-me implies the workspace-write sandbox and routes escalations to automatic review.
    $codexArgs = @('exec', '--approve-for-me', '-C', $workDir)
    foreach ($root in $extraRoots) {
        New-Item -ItemType Directory -Force $root | Out-Null
        $codexArgs += @('--add-dir', $root)
    }
} else {
    $codexArgs = @('exec', '-s', $sandbox, '-C', $workDir)
}
$codexArgs += @('-c', 'web_search="live"', '--skip-git-repo-check', '-o', $answer)
if ($Mode -ne 'write') { $codexArgs += '--ephemeral' }
if ($Model) { $codexArgs += @('-m', $Model) }
if ($Effort) { $codexArgs += @('-c', "model_reasoning_effort=`"$Effort`"") }
$codexArgs += '-'

$OutputEncoding = [System.Text.UTF8Encoding]::new($false)
[Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)

Push-Location $workDir
try {
    $ErrorActionPreference = 'Continue'  # Codex writes progress to stderr
    Get-Content -Raw -Encoding utf8 $briefPath | & $codex @codexArgs 2>&1 |
        ForEach-Object { "$_" } | Where-Object { $_ -ne 'System.Management.Automation.RemoteException' } |
        Out-File -Encoding utf8 $log
    $code = $LASTEXITCODE
} finally {
    Pop-Location
}

$header = Select-String -Path $log -Pattern '^(model|reasoning effort|session id): ' | ForEach-Object { $_.Line }
$searches = @(Select-String -Path $log -Pattern '^web search: .+').Count
# Codex prints "tokens used" and the running session total (non-cached input plus output) on the next line.
$tokens = Select-String -Path $log -Pattern '^tokens used' -Context 0, 1 | Select-Object -Last 1 |
    ForEach-Object { ($_.Context.PostContext -join '').Trim() }
if (-not $tokens) { $tokens = 'unknown' }
Write-Output ("Codex {0} | {1} | tokens used: {2} | web searches: {3} | log: {4}" -f $Mode, ($header -join ' | '), $tokens, $searches, $log)

if ($code -ne 0 -or -not (Test-Path $answer) -or -not (Get-Content -Raw $answer)) {
    Write-Output "Codex failed (exit $code). Last log lines:"
    Get-Content $log -Tail 20
    if ($code -eq 0) { $code = 1 }
    exit $code
}

Get-Content -Raw -Encoding utf8 $answer
exit 0
