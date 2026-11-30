<#
.SYNOPSIS
  Reproducible Windows build of the customized Athas (athas.exe + athas-cli.exe).

.DESCRIPTION
  - Uses the toolchain pinned in rust-toolchain.toml (rustup installs it on first use).
  - Puts the Cargo cache and the build output wherever -BuildRoot says (default: G:\athas-build
    when G: exists, else .\.build) because a release build of the GPUI app needs ~20-25 GB.
  - Builds OpenSSL (vendored by libssh2/git2) with Strawberry Perl, as upstream's release workflow does.
  - Uses the shipping identity (ATHAS_IDENTITY=release): data in %APPDATA%\dev.athas.app,
    the same folder the official installer uses, so existing settings carry over.
  - Copies the result to .\dist\athas-<version>-custom-windows-x64\ and zips it (portable build).

.EXAMPLE
  .\scripts\windows\build.ps1               # release build + portable zip
  .\scripts\windows\build.ps1 -Profile dev   # quick unoptimized build (no zip)
  .\scripts\windows\build.ps1 -Check         # cargo check only
#>
param(
    [ValidateSet('release', 'dev')]
    [string]$Profile = 'release',
    [string]$BuildRoot = '',
    [switch]$Check,
    [switch]$NoZip
)

$ErrorActionPreference = 'Stop'
$repo = (Resolve-Path "$PSScriptRoot\..\..").Path
Set-Location $repo

if (-not $BuildRoot) {
    $BuildRoot = if (Test-Path 'G:\') { 'G:\athas-build' } else { Join-Path $repo '.build' }
}
New-Item -ItemType Directory -Force "$BuildRoot\target", "$BuildRoot\cargo-home" | Out-Null

# The Cargo environment (cache and target on the build drive, Strawberry Perl, the rayon-core
# build script override) comes from env.ps1, shared with test.ps1.
. "$PSScriptRoot\env.ps1" -BuildRoot $BuildRoot
$env:CARGO_INCREMENTAL = if ($Profile -eq 'dev') { '1' } else { '0' }
if (-not $env:OPENSSL_SRC_PERL) { Write-Warning 'Strawberry Perl not found (winget install StrawberryPerl.StrawberryPerl); OpenSSL may fail to build.' }

foreach ($tool in 'cargo', 'rustup', 'git') {
    if (-not (Get-Command $tool -ErrorAction SilentlyContinue)) { throw "$tool is not installed (see docs/custom/WINDOWS-BUILD.md)" }
}

# Git dependencies (GPUI lives in the very large zed repository) are fetched shallow: a full
# clone of zed is several GB and fails on slow or flaky connections. Needs the pinned nightly.
$cargoArgs = @()
if ($Check) { $cargoArgs = @('check', '-Zgit=shallow-deps', '-p', 'athas', '-p', 'cli') }
else {
    $cargoArgs = @('build', '-Zgit=shallow-deps', '-p', 'athas', '-p', 'cli')
    if ($Profile -eq 'release') { $cargoArgs += '--release' }
}

Write-Host "cargo $($cargoArgs -join ' ')  (target: $env:CARGO_TARGET_DIR)"
$sw = [Diagnostics.Stopwatch]::StartNew()
# cargo reports progress on stderr; Windows PowerShell would turn each line into a terminating
# error under 'Stop', so run it through cmd and merge the streams.
# The app shows the upstream release it is based on (as upstream's release workflow sets it from
# the tag); Cargo.toml in git keeps upstream's placeholder, so merges never conflict on it.
$baseTag = (Get-Content "$repo\docs\custom\UPSTREAM_BASE" -TotalCount 1).Trim()
$tomlPath = "$repo\Cargo.toml"
$tomlOriginal = [IO.File]::ReadAllText($tomlPath)
$lockPath = "$repo\Cargo.lock"
$lockOriginal = [IO.File]::ReadAllText($lockPath)
$tomlVersioned = [regex]::Replace($tomlOriginal, '(?s)(\[workspace\.package\].*?\nversion = ")[^"]+(")', "`${1}$($baseTag.TrimStart('v'))`${2}")
[IO.File]::WriteAllText($tomlPath, $tomlVersioned)
$ErrorActionPreference = 'Continue'
try {
    & cmd /c "cargo $($cargoArgs -join ' ') 2>&1"
    $cargoExit = $LASTEXITCODE
} finally {
    [IO.File]::WriteAllText($tomlPath, $tomlOriginal)
    [IO.File]::WriteAllText($lockPath, $lockOriginal)
}
$ErrorActionPreference = 'Stop'
if ($cargoExit -ne 0) { throw "cargo failed with exit code $cargoExit" }
Write-Host ("Build finished in {0:N1} min" -f $sw.Elapsed.TotalMinutes)
if ($Check) { return }

$outDir = Join-Path $env:CARGO_TARGET_DIR $(if ($Profile -eq 'release') { 'release' } else { 'debug' })
$version = $baseTag.TrimStart('v')
$commit = (git -C $repo rev-parse --short HEAD).Trim()
$name = "athas-$version-custom-windows-x64"
$dist = Join-Path $repo "dist\$name"
Remove-Item -Recurse -Force $dist -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Force $dist | Out-Null
Copy-Item "$outDir\athas.exe", "$outDir\athas-cli.exe" $dist
Copy-Item "$repo\LICENSE" "$dist\LICENSE.txt"
Copy-Item "$repo\docs\custom\README-CUSTOM.md" "$dist\README-CUSTOM.md" -ErrorAction SilentlyContinue
@{ version = $version; commit = $commit; built = (Get-Date).ToString('s'); profile = $Profile } | ConvertTo-Json | Set-Content -Encoding utf8 "$dist\BUILD-INFO.json"

if (-not $NoZip -and $Profile -eq 'release') {
    $zip = "$dist.zip"
    Remove-Item $zip -ErrorAction SilentlyContinue
    Compress-Archive -Path "$dist\*" -DestinationPath $zip
    Write-Host "Portable zip: $zip"
}
Write-Host "Output: $dist"
