# Prints the current item table or regenerates the catalog with -Write.
[CmdletBinding()]
param([string]$Filter = '', [string]$Godot = 'godot', [switch]$Write)
$ErrorActionPreference = 'Stop'
$utf8 = [Text.UTF8Encoding]::new($false)
[Console]::OutputEncoding = $utf8
$root = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
if ($Write -and $Filter) {
    throw '-Filter is only supported when printing to stdout.'
}
if (-not (Test-Path -LiteralPath (Join-Path $root '.godot/global_script_class_cache.cfg'))) {
    throw 'Import the project in Godot or run scripts/test.ps1 before running the item index.'
}
$executable = (Get-Command $Godot -ErrorAction Stop).Source
$lines = @(& $executable --headless --no-header --path $root -s 'res://scripts/agent/item_index.gd' -- $Filter | Write-Output)
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
if ($lines.Count -eq 0) { throw 'Godot produced no item table.' }
if ($Write) {
    $catalog = Join-Path $root 'docs/systems/item-catalog.md'
    [IO.File]::WriteAllText($catalog, ($lines -join "`n") + "`n", $utf8)
} else {
    $lines | Write-Output
}
