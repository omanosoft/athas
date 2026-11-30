<#
.SYNOPSIS
  Simulates an AI agent changing files in several repositories while Athas is open, and checks
  that Athas refreshes exactly those repositories (from its debug log) without starting processes
  or console windows.

.DESCRIPTION
  Starts Athas on -Workspace (a folder made by new-test-workspace.ps1) with ATHAS_LOG=debug, then:
    1. edits a file in Backend (a nested repository the root's .gitignore lists)
    2. creates a file in Services/ServiceA
    3. commits in Documentation with the git CLI (HEAD/index change)
    4. touches a file in Frontend/node_modules (must not refresh anything)
  and reads the "[git] watcher batch" / "reload of" log lines that follow each step.
#>
param(
    [string]$Exe = "$env:LOCALAPPDATA\Programs\AthasCustom\current\athas.exe",
    [Parameter(Mandatory)] [string]$Workspace,
    [string]$Out = ''
)
$ErrorActionPreference = 'Stop'
if (Get-Process athas -ErrorAction SilentlyContinue) { throw 'Close all Athas windows first.' }
$log = Join-Path $env:LOCALAPPDATA 'dev.athas.app\logs\Athas.log'

function Read-LogSince([long]$Offset) {
    $fs = [IO.File]::Open($log, 'Open', 'Read', 'ReadWrite'); $fs.Seek($Offset, 'Begin') | Out-Null
    $r = New-Object IO.StreamReader($fs); $t = $r.ReadToEnd(); $r.Close(); $t
}
function Wait-Quiet([int]$Ms) { Start-Sleep -Milliseconds $Ms }

$env:ATHAS_LOG = 'debug'
$proc = Start-Process $Exe -ArgumentList "`"$Workspace`"" -PassThru
Remove-Item Env:\ATHAS_LOG
Start-Sleep -Seconds 12

$monitorOut = [IO.Path]::GetTempFileName()
$monitor = Start-Job -ScriptBlock { param($s, $p, $o) & $s -Seconds 40 -RootPid $p -Out $o | Out-Null } -ArgumentList "$PSScriptRoot\monitor-processes.ps1", $proc.Id, $monitorOut

$steps = @(
    @{ name = 'edit Backend/app.txt'; repo = 'Backend'; act = { Add-Content (Join-Path $Workspace 'Backend\app.txt') "agent edit $(Get-Date -Format o)" } },
    @{ name = 'new file Services/ServiceA/new.rs'; repo = 'ServiceA'; act = { Set-Content (Join-Path $Workspace 'Services\ServiceA\new.rs') 'fn main() {}' } },
    @{ name = 'commit in Documentation (git CLI)'; repo = 'Documentation'; act = {
            $ErrorActionPreference = 'Continue'
            $d = Join-Path $Workspace 'Documentation'
            Add-Content (Join-Path $d 'README.md') 'agent line'
            & git -C $d add README.md 2>&1 | Out-Null; & git -C $d commit -q -m 'Agent commit' 2>&1 | Out-Null } },
    @{ name = 'touch Frontend/node_modules/pkg/x.js (must be ignored)'; repo = ''; act = { Set-Content (Join-Path $Workspace 'Frontend\node_modules\pkg\x.js') 'x' } }
)
$results = @()
Start-Sleep -Seconds 3
foreach ($step in $steps) {
    $offset = (Get-Item $log).Length
    $sw = [Diagnostics.Stopwatch]::StartNew()
    & $step.act
    $text = ''
    $seenMs = $null
    while ($sw.ElapsedMilliseconds -lt 5000) {
        Wait-Quiet 50
        $text = Read-LogSince $offset
        if ($step.repo -and $text -match "reload of [^\r\n]*$([regex]::Escape($step.repo))") { $seenMs = $sw.ElapsedMilliseconds; break }
    }
    if (-not $step.repo) { Start-Sleep -Seconds 2; $text = Read-LogSince $offset }
    $reloads = [regex]::Matches($text, '\[git\] (\w+) reload of ([^\r\n]+?) took (\d+) ms') | ForEach-Object { '{0} {1} ({2} ms)' -f $_.Groups[1].Value, (Split-Path $_.Groups[2].Value -Leaf), $_.Groups[3].Value }
    $results += [pscustomobject]@{
        step = $step.name
        refreshedWithinMs = $seenMs
        reloads = ($reloads | Select-Object -Unique) -join '; '
    }
    Start-Sleep -Seconds 3
}
Wait-Job $monitor | Out-Null; Remove-Job $monitor
$m = Get-Content $monitorOut -Raw | ConvertFrom-Json
Stop-Process -Id $proc.Id -Force
$report = [ordered]@{ steps = $results; childProcesses = $m.descendantProcesses; visibleConsoleWindows = $m.visibleConsoleWindows }
$json = $report | ConvertTo-Json -Depth 5
if ($Out) { [IO.File]::WriteAllText($Out, $json) }
$results | Format-Table -AutoSize -Wrap | Out-String -Width 220
"child processes during test: $($m.descendantProcesses); visible console windows: $($m.visibleConsoleWindows)"
