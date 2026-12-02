[CmdletBinding()]
param(
    [ValidateSet('all','route','f9')][string]$Mode = 'all',
    [ValidateRange(1, 20)][int]$Runs = 3,
    [string]$Godot = 'godot'
)
$ErrorActionPreference = 'Stop'
$project = Split-Path $PSScriptRoot -Parent
$engine = (Get-Command $Godot).Source
$runDir = Join-Path $project ('.godot/worldgen-bench/' + (Get-Date -Format 'yyyyMMdd-HHmmss-fff') + '-' + $PID)
New-Item -ItemType Directory -Force $runDir | Out-Null
$batch = Split-Path $runDir -Leaf
$rows = @()
function Invoke-Trial([string]$Name, [string]$Script, [string]$Options, [string]$Marker, [bool]$Headless) {
    $log = Join-Path $runDir "$Name.log"
    $display = if ($Headless) { '--headless' } else { '--windowed --rendering-method forward_plus --resolution 1024x720' }
    $arguments = "$display --path `"$project`" --log-file `"$log`" --script $Script -- $Options"
    $process = Start-Process -WindowStyle Hidden -PassThru -FilePath $engine -ArgumentList $arguments
    try {
        if (-not $process.WaitForExit(240000)) {
            $process.Kill()
            $process.WaitForExit()
            throw "Timed out: $log"
        }
        $result = @(Select-String -LiteralPath $log -Pattern "^$Marker " | ForEach-Object Line)
        $errors = @(Select-String -LiteralPath $log -Pattern '^(SCRIPT ERROR|ERROR):')
        if ($process.ExitCode -ne 0 -or $result.Count -ne 1 -or $errors.Count) {
            throw "Invalid trial: $log"
        }
        Write-Host "$Name $result"
        $metrics = [ordered]@{}
        foreach ($pair in [regex]::Matches($result[0], '(\w+)=([\d.]+)')) {
            $metrics[$pair.Groups[1].Value] = [double]::Parse($pair.Groups[2].Value, [cultureinfo]::InvariantCulture)
        }
        return [pscustomobject]@{ trial = $Name; metrics = $metrics }
    } finally { $process.Dispose() }
}
$commit = (git -C $project rev-parse HEAD | Out-String).Trim()
Write-Host "Worldgen benchmark $commit | $runDir"
if ($Mode -ne 'route') {
    Invoke-Trial 'fixtures' 'scripts/benchmark_worldgen_f9.gd' "--fixtures $batch" 'F9_FIXTURES' $true | Out-Null
}
for ($i = 1; $i -le $Runs; $i++) {
    if ($Mode -ne 'f9') {
        $rows += Invoke-Trial "route-$i" 'scripts/benchmark_streaming.gd' '--route' 'ROUTE_RESULT' $false
    }
    if ($Mode -ne 'route') {
        foreach ($station in @(675, 60075, 180075)) {
            $rows += Invoke-Trial "f9-$station-$i" 'scripts/benchmark_worldgen_f9.gd' "$station $batch" 'F9_RESULT' $false
        }
    }
    $rows | ConvertTo-Json | Set-Content (Join-Path $runDir 'trials.json')
}
function Get-Median([double[]]$Values) {
    [array]::Sort($Values)
    $middle = [int][math]::Floor($Values.Count / 2)
    if ($Values.Count % 2) { return $Values[$middle] }
    return ($Values[$middle - 1] + $Values[$middle]) / 2
}
$medians = [ordered]@{}
foreach ($group in ($rows | Group-Object { $_.trial -replace '-\d+$', '' })) {
    $metrics = [ordered]@{}
    foreach ($key in $group.Group[0].metrics.Keys) {
        $values = @(foreach ($entry in $group.Group) { $entry.metrics[$key] })
        $metrics[$key] = Get-Median $values
    }
    $medians[$group.Name] = $metrics
}
$metadata = [ordered]@{
    commit = $commit; os = [Environment]::OSVersion.VersionString
    engine = (& $engine --version | Out-String).Trim()
    machine = (Select-String -Path (Join-Path $runDir ($rows[0].trial + '.log')) -Pattern '^BENCH_MACHINE').Line
    trials = $rows; medians = $medians
}
$metadata | ConvertTo-Json -Depth 5 | Set-Content (Join-Path $runDir 'baseline.json')
$medians | ConvertTo-Json
