<#
.SYNOPSIS
  Applies the "review workstation" profile to Athas's settings.json: Git, files, Markdown and
  diffs on; AI, language servers, Docker, debugger, remote and GitHub polling off.

.DESCRIPTION
  Every value can be switched back in Settings (or by editing settings.json). A copy of the
  settings file is written next to it before anything changes (settings.json.bak-<timestamp>).
  Run with -Revert to restore the newest copy.

.EXAMPLE
  .\apply-lean-profile.ps1
  .\apply-lean-profile.ps1 -Revert
#>
param(
    [string]$SettingsDir = "$env:APPDATA\dev.athas.app",
    [switch]$Revert
)
$ErrorActionPreference = 'Stop'
$file = Join-Path $SettingsDir 'settings.json'

if ($Revert) {
    $latest = Get-ChildItem $SettingsDir -Filter 'settings.json.bak-*' | Sort-Object Name -Descending | Select-Object -First 1
    if (-not $latest) { throw "No backup found in $SettingsDir" }
    Copy-Item $latest.FullName $file -Force
    Write-Host "Restored $($latest.Name)"
    return
}

New-Item -ItemType Directory -Force $SettingsDir | Out-Null
$settings = [ordered]@{}
if (Test-Path $file) {
    Copy-Item $file "$file.bak-$(Get-Date -Format 'yyyyMMdd-HHmmss')"
    $parsed = Get-Content $file -Raw | ConvertFrom-Json
    foreach ($p in $parsed.PSObject.Properties) { $settings[$p.Name] = $p.Value }
}

$features = [ordered]@{}
if ($settings.Contains('coreFeatures') -and $settings['coreFeatures']) {
    foreach ($p in $settings['coreFeatures'].PSObject.Properties) { $features[$p.Name] = $p.Value }
}
# What a review workstation uses.
$features['git'] = $true
$features['search'] = $true
$features['terminal'] = $true
$features['breadcrumbs'] = $true
# Background features it does not.
$features['github'] = $false            # PR/issue/actions panels poll `gh` every 15-60 s
$features['remote'] = $false            # SSH/WSL remote projects
$features['debugger'] = $false
$features['docker'] = $false            # polls the Docker CLI every 4 s while open
$features['aiChat'] = $false            # built-in agents (Claude Desktop / Codex are used instead)
$features['teamCollaboration'] = $false
$settings['coreFeatures'] = [pscustomobject]$features

$lean = [ordered]@{
    languageServers            = $false   # no language server processes
    aiCompletion               = $false   # no inline AI completion requests
    claudeCodeIdeIntegration   = $false   # its bridge wakes every 150 ms while on
    aiAgentNotifications       = $false
    aiAgentFinishNotifications = $false
    autoCheckForUpdates        = $false   # the custom build is updated with scripts/windows
    telemetry                  = $false
    showGitHubPullRequests     = $false
    showGitHubIssues           = $false
    showGitHubActions          = $false
    showGitHubReleases         = $false
    showGitHubDeployments      = $false
    githubActionNotifications  = $false
    gitMultiRepository         = $true
    autoRefreshGitStatus       = $true
    openDiffOnClick            = $true
    showUntrackedFiles         = $true
    gitAutoFetchInterval       = 0
}
foreach ($k in $lean.Keys) { $settings[$k] = $lean[$k] }
if (-not $settings.Contains('gitRepositoryScanDepth')) { $settings['gitRepositoryScanDepth'] = 6 }

# UTF-8 without a byte order mark, as Athas writes it.
$json = ([pscustomobject]$settings) | ConvertTo-Json -Depth 10
[System.IO.File]::WriteAllText($file, $json, (New-Object System.Text.UTF8Encoding($false)))
Write-Host "Lean profile applied to $file"
