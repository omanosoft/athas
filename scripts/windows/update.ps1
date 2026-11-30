<#
.SYNOPSIS
  Rebuilds and reinstalls the customized Athas, optionally on top of a newer upstream release.

.DESCRIPTION
  1. Refuses to run with uncommitted changes (nothing is ever lost or stashed silently).
  2. With -UpstreamTag (e.g. v0.20.0) or -LatestUpstream: fetches upstream, creates the branch
     custom/windows-<tag> from custom/windows and rebases it onto the tag. On conflicts it stops
     and tells you which files to fix; your current branch and install are untouched.
  3. Runs the custom tests, builds the release, installs it (the previous version stays
     available: install.ps1 -Rollback).

.EXAMPLE
  .\update.ps1                         # rebuild + reinstall the current branch
  .\update.ps1 -LatestUpstream         # move the custom changes onto the newest upstream release
  .\update.ps1 -UpstreamTag v0.20.0
#>
param(
    [string]$UpstreamTag = '',
    [switch]$LatestUpstream,
    [switch]$SkipTests,
    [switch]$Push
)
$ErrorActionPreference = 'Stop'
$repo = (Resolve-Path "$PSScriptRoot\..\..").Path
Set-Location $repo

function Git([string[]]$GitArgs) {
    & git @GitArgs
    if ($LASTEXITCODE -ne 0) { throw "git $($GitArgs -join ' ') failed" }
}

if (git status --porcelain --untracked-files=no) { throw 'The working tree has uncommitted changes; commit them first.' }

if ($LatestUpstream -or $UpstreamTag) {
    Git @('fetch', 'upstream', '--tags')
    if ($LatestUpstream) {
        # Newest stable tag (no -beta/-rc).
        $UpstreamTag = git tag --list 'v*' --sort=-v:refname | Where-Object { $_ -notmatch '-' } | Select-Object -First 1
    }
    # The upstream release the custom commits currently sit on is recorded in UPSTREAM_BASE.
    $baseFile = Join-Path $repo 'docs\custom\UPSTREAM_BASE'
    $from = (Get-Content $baseFile -TotalCount 1).Trim()
    if ($from -eq $UpstreamTag) { Write-Host "Already based on $UpstreamTag." }
    $branch = "custom/windows-$UpstreamTag"
    Write-Host "Moving the custom commits ($from..custom/windows) onto $UpstreamTag in $branch"
    Git @('checkout', '-B', $branch, 'custom/windows')
    & git rebase --onto $UpstreamTag $from $branch
    if ($LASTEXITCODE -ne 0) {
        Write-Warning "Conflicts while rebasing onto $UpstreamTag. Fix the files git lists, then 'git rebase --continue' and run update.ps1 again (or 'git rebase --abort'). See docs/custom/UPSTREAM-SYNC.md."
        exit 1
    }
    # The version shown in the app.
    $version = $UpstreamTag.TrimStart('v')
    $toml = (Get-Content Cargo.toml -Raw) -replace '(?m)(\[workspace\.package\][\s\S]*?\nversion = ")[^"]+(")', "`${1}$version`${2}"
    [IO.File]::WriteAllText((Join-Path $repo 'Cargo.toml'), $toml, (New-Object Text.UTF8Encoding($false)))
    [IO.File]::WriteAllText($baseFile, "$UpstreamTag`n", (New-Object Text.UTF8Encoding($false)))
    Git @('commit', '-am', "[custom] Based on upstream $UpstreamTag")
    Write-Host "Branch $branch builds next. When it works: git checkout custom/windows; git reset --hard $branch (or merge), then push."
}

if (-not $SkipTests) { & "$PSScriptRoot\test.ps1"; if ($LASTEXITCODE -ne 0) { throw 'Tests failed; nothing was installed.' } }
& "$PSScriptRoot\build.ps1"
& "$PSScriptRoot\install.ps1"
if ($Push) { Git @('push', 'origin', 'HEAD') }
Write-Host 'Done. Roll back with: scripts\windows\install.ps1 -Rollback'
