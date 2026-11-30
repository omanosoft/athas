<#
.SYNOPSIS
  Measures startup time, memory, idle CPU, spawned processes and console windows of Athas.

.DESCRIPTION
  Starts athas.exe on -Workspace with ATHAS_LOG=debug, then:
    startupWindowMs    process start -> first visible top-level window
    firstFrameMs       Athas's own "[startup] workbench:first-frame" milestone
    repoScan           Athas's "[git] repository scan found N repositories in X ms"
    workingSetMB / privateMB  after -SettleSeconds
    idleCpuPercent     CPU of athas.exe over -IdleSeconds, as % of one core (and of the machine)
    spawned processes and visible console windows during the idle period (monitor-processes.ps1)
  Writes a JSON report to -Out.
#>
param(
    [string]$Exe = "$env:LOCALAPPDATA\Programs\AthasCustom\current\athas.exe",
    [Parameter(Mandatory)] [string]$Workspace,
    [int]$SettleSeconds = 20,
    [int]$IdleSeconds = 60,
    [string]$Out = '',
    [switch]$KeepRunning
)
$ErrorActionPreference = 'Stop'
if (Get-Process athas -ErrorAction SilentlyContinue) { throw 'Close all Athas windows first (a running instance would receive the folder instead).' }

$log = Join-Path $env:LOCALAPPDATA 'dev.athas.app\logs\Athas.log'
$logStart = if (Test-Path $log) { (Get-Item $log).Length } else { 0 }

Add-Type -TypeDefinition @"
using System; using System.Runtime.InteropServices;
public static class AthasMeasureNative {
  public delegate bool EnumWindowsProc(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] public static extern bool EnumWindows(EnumWindowsProc cb, IntPtr l);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  public static bool HasVisibleWindow(int pid) {
    bool found = false;
    EnumWindows((h, l) => { uint p; GetWindowThreadProcessId(h, out p); if (p == pid && IsWindowVisible(h)) { found = true; return false; } return true; }, IntPtr.Zero);
    return found;
  }
}
"@

$env:ATHAS_LOG = 'debug'
$sw = [Diagnostics.Stopwatch]::StartNew()
$proc = Start-Process $Exe -ArgumentList "`"$Workspace`"" -PassThru
$windowMs = $null
while ($sw.ElapsedMilliseconds -lt 30000) {
    if ([AthasMeasureNative]::HasVisibleWindow($proc.Id)) { $windowMs = $sw.ElapsedMilliseconds; break }
    Start-Sleep -Milliseconds 10
}
Remove-Item Env:\ATHAS_LOG
Start-Sleep -Seconds $SettleSeconds

$proc.Refresh()
$workingSetMB = [math]::Round($proc.WorkingSet64 / 1MB, 1)
$privateMB = [math]::Round($proc.PrivateMemorySize64 / 1MB, 1)
$peakMB = [math]::Round($proc.PeakWorkingSet64 / 1MB, 1)

$cpuBefore = $proc.TotalProcessorTime
$wall = [Diagnostics.Stopwatch]::StartNew()
$monitorOut = [IO.Path]::GetTempFileName()
& "$PSScriptRoot\monitor-processes.ps1" -Seconds $IdleSeconds -RootPid $proc.Id -Out $monitorOut | Out-Null
$proc.Refresh()
$cpuSeconds = ($proc.TotalProcessorTime - $cpuBefore).TotalSeconds
$elapsed = $wall.Elapsed.TotalSeconds
$cores = [Environment]::ProcessorCount
$monitor = Get-Content $monitorOut -Raw | ConvertFrom-Json

$logText = if (Test-Path $log) {
    $fs = [IO.File]::Open($log, 'Open', 'Read', 'ReadWrite'); $fs.Seek($logStart, 'Begin') | Out-Null
    $reader = New-Object IO.StreamReader($fs); $text = $reader.ReadToEnd(); $reader.Close(); $text
} else { '' }
$firstFrame = [regex]::Match($logText, 'workbench:first-frame elapsedMs=(\d+)').Groups[1].Value
$scan = [regex]::Match($logText, 'repository scan found (\d+) repositories in (\d+) ms')

$report = [ordered]@{
    exe = $Exe
    workspace = $Workspace
    startupWindowMs = $windowMs
    firstFrameMs = if ($firstFrame) { [int]$firstFrame } else { $null }
    repositoriesFound = if ($scan.Success) { [int]$scan.Groups[1].Value } else { $null }
    repoScanMs = if ($scan.Success) { [int]$scan.Groups[2].Value } else { $null }
    workingSetMB = $workingSetMB
    privateMB = $privateMB
    peakWorkingSetMB = $peakMB
    idleSeconds = [math]::Round($elapsed, 1)
    idleCpuPercentOfOneCore = [math]::Round(100 * $cpuSeconds / $elapsed, 2)
    idleCpuPercentOfMachine = [math]::Round(100 * $cpuSeconds / $elapsed / $cores, 3)
    childProcessesDuringIdle = $monitor.descendantProcesses
    childProcessesByName = $monitor.descendantsByName
    visibleConsoleWindowsDuringIdle = $monitor.visibleConsoleWindows
}
if (-not $KeepRunning) { Stop-Process -Id $proc.Id -Force; Start-Sleep 1 }
$json = $report | ConvertTo-Json -Depth 5
if ($Out) { [IO.File]::WriteAllText($Out, $json) }
$json
