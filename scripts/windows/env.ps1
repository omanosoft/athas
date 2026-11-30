<#
.SYNOPSIS
  Dot-source to get the same Cargo environment build.ps1 uses (for cargo check / cargo test).

.EXAMPLE
  . .\scripts\windows\env.ps1
  cargo test -Zgit=shallow-deps -p git_panel --lib
#>
param([string]$BuildRoot = '')
if (-not $BuildRoot) {
    $BuildRoot = if (Test-Path 'G:\') { 'G:\athas-build' } else { Join-Path (Resolve-Path "$PSScriptRoot\..\..").Path '.build' }
}
$env:Path = "$env:USERPROFILE\.cargo\bin;" + [Environment]::GetEnvironmentVariable('Path', 'Machine') + ';' + [Environment]::GetEnvironmentVariable('Path', 'User')
$env:CARGO_HOME = "$BuildRoot\cargo-home"
$env:CARGO_TARGET_DIR = "$BuildRoot\target"
$env:CARGO_NET_RETRY = '10'
$env:CARGO_NET_GIT_FETCH_WITH_CLI = 'true'
$env:ATHAS_IDENTITY = 'release'
if (Test-Path 'C:\Strawberry\perl\bin\perl.exe') { $env:OPENSSL_SRC_PERL = 'C:\Strawberry\perl\bin\perl.exe' }

# rayon-core's build script is empty (it exists only for `links = "rayon-core"`). Kaspersky
# Endpoint Security blocks that freshly linked exe even inside an excluded folder, so the build
# script is overridden: Cargo then never builds or runs it. Nothing else changes.
New-Item -ItemType Directory -Force $env:CARGO_HOME | Out-Null
$cargoConfig = Join-Path $env:CARGO_HOME 'config.toml'
if (-not (Test-Path $cargoConfig) -or -not (Select-String -Path $cargoConfig -Pattern 'rayon-core' -Quiet)) {
    Add-Content -Path $cargoConfig -Value "`n[target.x86_64-pc-windows-msvc.rayon-core]`nrustc-cfg = []`n"
}
