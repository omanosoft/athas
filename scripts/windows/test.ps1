<#
.SYNOPSIS
  Runs the unit tests of the crates the customization touches.
#>
param([switch]$All)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\env.ps1"
Set-Location (Resolve-Path "$PSScriptRoot\..\..").Path
$crates = if ($All) { @('--workspace') } else { @('-p', 'athas-project', '-p', 'athas-version-control', '-p', 'git_panel', '-p', 'settings') }
$ErrorActionPreference = 'Continue'
& cmd /c "cargo test -Zgit=shallow-deps $($crates -join ' ') --lib 2>&1"
exit $LASTEXITCODE
