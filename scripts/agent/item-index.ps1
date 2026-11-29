# Prints the current item table. The optional filter matches item name or scene path.
[CmdletBinding()]
param([string]$Filter = '', [string]$Godot = 'godot')
$ErrorActionPreference = 'Stop'
$utf8 = [Text.UTF8Encoding]::new($false)
[Console]::OutputEncoding = $utf8
$root = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
if (-not (Test-Path -LiteralPath (Join-Path $root '.godot/global_script_class_cache.cfg'))) {
    throw 'Import the project in Godot or run scripts/test.ps1 before running the item index.'
}
$executable = (Get-Command $Godot -ErrorAction Stop).Source
& $executable --headless --no-header --path $root -s 'res://scripts/agent/item_index.gd' -- $Filter | Write-Output
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
