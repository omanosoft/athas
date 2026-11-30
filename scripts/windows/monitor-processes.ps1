<#
.SYNOPSIS
  Records every process started while it runs, and every console window that becomes visible.

.DESCRIPTION
  Used to verify that Athas does not flash console (CMD / Windows Terminal) windows and to measure
  how often it spawns background processes. Polls the process list every ~15 ms (short-lived
  processes such as git.exe live 30+ ms on Windows) and enumerates top-level windows for the
  console window classes. Needs no administrator rights.

.EXAMPLE
  .\monitor-processes.ps1 -Seconds 60 -Out result.json
#>
param(
    [int]$Seconds = 60,
    [string]$Out = "",
    [int]$RootPid = 0
)

$ErrorActionPreference = 'Stop'

Add-Type -TypeDefinition @"
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;

public static class AthasMonitorNative {
    public delegate bool EnumWindowsProc(IntPtr hWnd, IntPtr lParam);
    [DllImport("user32.dll")] public static extern bool EnumWindows(EnumWindowsProc cb, IntPtr lParam);
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr hWnd);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetClassName(IntPtr hWnd, StringBuilder sb, int max);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetWindowText(IntPtr hWnd, StringBuilder sb, int max);
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint pid);

    [StructLayout(LayoutKind.Sequential)]
    struct PROCESS_BASIC_INFORMATION { public IntPtr r1; public IntPtr PebBase; public IntPtr r2a; public IntPtr r2b; public IntPtr UniqueProcessId; public IntPtr InheritedFromUniqueProcessId; }
    [DllImport("ntdll.dll")] static extern int NtQueryInformationProcess(IntPtr h, int cls, ref PROCESS_BASIC_INFORMATION pbi, int len, out int ret);
    [DllImport("kernel32.dll")] static extern IntPtr OpenProcess(uint access, bool inherit, int pid);
    [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr h);

    public static int ParentOf(int pid) {
        IntPtr h = OpenProcess(0x1000, false, pid); // PROCESS_QUERY_LIMITED_INFORMATION
        if (h == IntPtr.Zero) return -1;
        try {
            var pbi = new PROCESS_BASIC_INFORMATION(); int ret;
            if (NtQueryInformationProcess(h, 0, ref pbi, Marshal.SizeOf(pbi), out ret) != 0) return -1;
            return pbi.InheritedFromUniqueProcessId.ToInt32();
        } finally { CloseHandle(h); }
    }

    static readonly string[] ConsoleClasses = { "ConsoleWindowClass", "CASCADIA_HOSTING_WINDOW_CLASS", "PseudoConsoleWindow" };

    public static List<string> VisibleConsoleWindows() {
        var found = new List<string>();
        EnumWindows((h, l) => {
            if (!IsWindowVisible(h)) return true;
            var cls = new StringBuilder(256); GetClassName(h, cls, 256);
            if (Array.IndexOf(ConsoleClasses, cls.ToString()) < 0) return true;
            var title = new StringBuilder(512); GetWindowText(h, title, 512);
            uint pid; GetWindowThreadProcessId(h, out pid);
            found.Add(h.ToInt64() + "|" + cls + "|" + pid + "|" + title);
            return true;
        }, IntPtr.Zero);
        return found;
    }
}
"@

$baselineWindows = @{}
foreach ($w in [AthasMonitorNative]::VisibleConsoleWindows()) { $baselineWindows[$w.Split('|')[0]] = $true }
$known = @{}
foreach ($p in [System.Diagnostics.Process]::GetProcesses()) { $known[$p.Id] = $true }

$events = New-Object System.Collections.Generic.List[object]
$windows = New-Object System.Collections.Generic.List[object]
$seenWindows = @{}
$sw = [System.Diagnostics.Stopwatch]::StartNew()
$deadline = $Seconds * 1000

while ($sw.ElapsedMilliseconds -lt $deadline) {
    foreach ($p in [System.Diagnostics.Process]::GetProcesses()) {
        if ($known.ContainsKey($p.Id)) { continue }
        $known[$p.Id] = $true
        $parent = [AthasMonitorNative]::ParentOf($p.Id)
        $parentName = ''
        try { if ($parent -gt 0) { $parentName = [System.Diagnostics.Process]::GetProcessById($parent).ProcessName } } catch { }
        $events.Add([pscustomobject]@{ ms = $sw.ElapsedMilliseconds; pid = $p.Id; name = $p.ProcessName; parent = $parent; parentName = $parentName })
    }
    foreach ($w in [AthasMonitorNative]::VisibleConsoleWindows()) {
        $handle = $w.Split('|')[0]
        if ($baselineWindows.ContainsKey($handle) -or $seenWindows.ContainsKey($handle)) { continue }
        $seenWindows[$handle] = $true
        $parts = $w.Split('|')
        $windows.Add([pscustomobject]@{ ms = $sw.ElapsedMilliseconds; class = $parts[1]; pid = $parts[2]; title = $parts[3] })
    }
    Start-Sleep -Milliseconds 15
}

# Descendants of RootPid (when given), resolved from the recorded parent links.
$tree = @{}
if ($RootPid -gt 0) {
    $tree[$RootPid] = $true
    $changed = $true
    while ($changed) {
        $changed = $false
        foreach ($e in $events) { if ($tree.ContainsKey([int]$e.parent) -and -not $tree.ContainsKey([int]$e.pid)) { $tree[[int]$e.pid] = $true; $changed = $true } }
    }
}
$descendants = @($events | Where-Object { $RootPid -le 0 -or $tree.ContainsKey([int]$_.pid) })

$summary = [pscustomobject]@{
    seconds = $Seconds
    rootPid = $RootPid
    newProcesses = $events.Count
    descendantProcesses = $descendants.Count
    descendantsByName = @($descendants | Group-Object name | Sort-Object Count -Descending | ForEach-Object { [pscustomobject]@{ name = $_.Name; count = $_.Count } })
    visibleConsoleWindows = $windows.Count
    windows = $windows
    events = $events
}
if ($Out) { $summary | ConvertTo-Json -Depth 5 | Set-Content -Encoding utf8 $Out }
$summary | Select-Object seconds, rootPid, newProcesses, descendantProcesses, visibleConsoleWindows | Format-List
$summary.descendantsByName | Format-Table -AutoSize
if ($windows.Count) { $windows | Format-Table -AutoSize }
