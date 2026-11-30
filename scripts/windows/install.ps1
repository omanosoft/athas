<#
.SYNOPSIS
  Installs (or rolls back) the customized Athas build for the current user. No admin rights.

.DESCRIPTION
  Layout (per user, never touched by the official installer, which uses %LOCALAPPDATA%\Athas):

    %LOCALAPPDATA%\Programs\AthasCustom\
      versions\<version>-<commit>\athas.exe, athas-cli.exe, managed-by-package-manager
      current  -> junction to the active version
      uninstall.ps1

  - "managed-by-package-manager" next to athas.exe turns Athas's own updater off, so an
    upstream release can never replace this build.
  - Start Menu and Desktop shortcuts point at current\athas.exe.
  - The last 5 versions are kept; -Rollback switches "current" back to the previous one.
  - Settings stay in %APPDATA%\dev.athas.app (shared with the official build).

.EXAMPLE
  .\install.ps1                       # install dist\athas-*-custom-windows-x64 (newest)
  .\install.ps1 -Source path\to\dir   # install a specific build folder
  .\install.ps1 -Rollback             # back to the previously installed version
  .\install.ps1 -List
#>
param(
    [string]$Source = '',
    [switch]$Rollback,
    [switch]$List,
    [switch]$NoShortcuts,
    [int]$Keep = 5
)
$ErrorActionPreference = 'Stop'
$base = Join-Path $env:LOCALAPPDATA 'Programs\AthasCustom'
$versions = Join-Path $base 'versions'
$current = Join-Path $base 'current'
New-Item -ItemType Directory -Force $versions | Out-Null

function Get-Versions { Get-ChildItem $versions -Directory | Sort-Object CreationTime -Descending }
function Get-CurrentTarget {
    if (Test-Path $current) { (Get-Item $current).Target | Select-Object -First 1 } else { $null }
}
function Set-Current([string]$Target) {
    if (Test-Path $current) { cmd /c rmdir "$current" | Out-Null }
    cmd /c mklink /J "$current" "$Target" | Out-Null
    Write-Host "Active version: $(Split-Path $Target -Leaf)"
}
function Stop-Athas {
    Get-CimInstance Win32_Process | Where-Object { $_.ExecutablePath -and $_.ExecutablePath -like "$base\*" } | ForEach-Object {
        Write-Host "Stopping $($_.Name) ($($_.ProcessId))"
        Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue
    }
}

if ($List) {
    $active = Get-CurrentTarget
    Get-Versions | ForEach-Object { '{0} {1}' -f $(if ($_.FullName -eq $active) { '*' } else { ' ' }), $_.Name }
    return
}

if ($Rollback) {
    $active = Get-CurrentTarget
    $previous = Get-Versions | Where-Object { $_.FullName -ne $active } | Select-Object -First 1
    if (-not $previous) { throw 'No earlier version to roll back to.' }
    Stop-Athas
    Set-Current $previous.FullName
    # Make it the newest so a second rollback goes further back, not forth.
    (Get-Item $previous.FullName).CreationTime = Get-Date
    return
}

if (-not $Source) {
    $repo = (Resolve-Path "$PSScriptRoot\..\..").Path
    $Source = Get-ChildItem (Join-Path $repo 'dist') -Directory -Filter 'athas-*-custom-windows-x64' | Sort-Object LastWriteTime -Descending | Select-Object -First 1 -ExpandProperty FullName
    if (-not $Source) { throw 'No build found in dist\ (run scripts\windows\build.ps1 first).' }
}
if (-not (Test-Path (Join-Path $Source 'athas.exe'))) { throw "athas.exe not found in $Source" }

$info = Get-Content (Join-Path $Source 'BUILD-INFO.json') -Raw -ErrorAction SilentlyContinue | ConvertFrom-Json
$name = if ($info) { "$($info.version)-$($info.commit)" } else { Get-Date -Format 'yyyyMMdd-HHmmss' }
$target = Join-Path $versions $name
if (Test-Path $target) { $target = "$target-$(Get-Date -Format 'HHmmss')" }

Stop-Athas
Copy-Item $Source $target -Recurse
# Athas's updater stays off for this install (see crates/platform/src/updater.rs).
Set-Content -Encoding ascii (Join-Path $target 'managed-by-package-manager') 'Customized build: update with scripts\windows\update.ps1 in the fork.'
Set-Current $target

# Prune old versions (never the active one).
Get-Versions | Select-Object -Skip $Keep | Where-Object { $_.FullName -ne $target } | ForEach-Object {
    Remove-Item -Recurse -Force $_.FullName -ErrorAction SilentlyContinue
}

$exe = Join-Path $current 'athas.exe'
if (-not $NoShortcuts) {
    $shell = New-Object -ComObject WScript.Shell
    $places = @(
        (Join-Path ([Environment]::GetFolderPath('Programs')) 'Athas (Custom).lnk'),
        (Join-Path ([Environment]::GetFolderPath('Desktop')) 'Athas (Custom).lnk')
    )
    foreach ($lnk in $places) {
        $s = $shell.CreateShortcut($lnk)
        $s.TargetPath = $exe
        $s.WorkingDirectory = $current
        $s.IconLocation = "$exe,0"
        $s.Description = 'Athas editor - customized Windows build (multi-repository Git, no console popups)'
        $s.Save()
        Write-Host "Shortcut: $lnk"
    }
}

# An entry in Settings > Apps, so it can be removed like any other program.
$uninstall = Join-Path $base 'uninstall.ps1'
@"
`$ErrorActionPreference = 'Stop'
Get-CimInstance Win32_Process | Where-Object { `$_.ExecutablePath -like '$base\*' } | ForEach-Object { Stop-Process -Id `$_.ProcessId -Force }
Remove-Item -Force '$((Join-Path ([Environment]::GetFolderPath('Programs')) 'Athas (Custom).lnk'))' -ErrorAction SilentlyContinue
Remove-Item -Force '$((Join-Path ([Environment]::GetFolderPath('Desktop')) 'Athas (Custom).lnk'))' -ErrorAction SilentlyContinue
Remove-Item -Recurse -Force 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\AthasCustom' -ErrorAction SilentlyContinue
cmd /c rmdir '$current'
Remove-Item -Recurse -Force '$base'
Write-Host 'Athas (Custom) removed. Settings in %APPDATA%\dev.athas.app were kept.'
"@ | Set-Content -Encoding utf8 $uninstall
$key = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\AthasCustom'
New-Item -Force $key | Out-Null
Set-ItemProperty $key DisplayName 'Athas (Custom)'
Set-ItemProperty $key DisplayVersion $(if ($info) { "$($info.version)+$($info.commit)" } else { $name })
Set-ItemProperty $key Publisher 'Custom build of athasdev/athas (AGPL-3.0)'
Set-ItemProperty $key InstallLocation $base
Set-ItemProperty $key DisplayIcon "$exe,0"
Set-ItemProperty $key UninstallString "powershell.exe -NoProfile -ExecutionPolicy Bypass -File `"$uninstall`""
Set-ItemProperty $key NoModify 1 -Type DWord
Set-ItemProperty $key NoRepair 1 -Type DWord

Write-Host "Installed: $exe"
