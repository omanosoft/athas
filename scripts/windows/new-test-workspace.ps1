<#
.SYNOPSIS
  Creates a throwaway workspace for testing multi-repository Source Control.

.DESCRIPTION
  MyProject/                       root repository
    Backend/                       nested repository (ignored by the root's .gitignore, like D:\Projekti\WR)
    Frontend/                      nested repository
    Documentation/                 nested repository with Markdown docs
    Services/ServiceA/             nested repository, 2 levels down
    Services/ServiceB/             nested repository, 2 levels down
    Deep/l1/l2/l3/DeepRepo/        nested repository, 5 levels down
    libs/shared/                   submodule (of the root)
    Backend-feature/               linked worktree of Backend
    Frontend/node_modules/pkg/     repository inside node_modules (must NOT be listed)
    Backend/bin/Debug/stale/       repository inside bin (must NOT be listed)
    junction-to-backend            directory junction back into the tree (must not loop)
    big/                           a large source tree (-LargeFiles files)

  Every repository gets staged, unstaged and untracked changes. No remotes point anywhere real;
  "origin" remotes are local bare repositories under ..\remotes so push/pull/fetch work offline.
#>
param(
    [Parameter(Mandatory)] [string]$Path,
    [int]$LargeFiles = 3000
)
$ErrorActionPreference = 'Stop'
if (Test-Path $Path) { Remove-Item -Recurse -Force $Path }
New-Item -ItemType Directory -Force $Path | Out-Null
$root = Join-Path $Path 'MyProject'
$remotes = Join-Path $Path 'remotes'
New-Item -ItemType Directory -Force $root, $remotes | Out-Null

function Invoke-Git([string]$Dir, [string[]]$GitArgs) {
    # Windows PowerShell turns native stderr into errors under 'Stop'; check the exit code instead.
    $ErrorActionPreference = 'Continue'
    $output = & git -C $Dir @GitArgs 2>&1
    if ($LASTEXITCODE -ne 0) { throw "git $($GitArgs -join ' ') in $Dir failed: $output" }
}

function New-Repo([string]$Dir, [string]$Name, [switch]$WithRemote) {
    New-Item -ItemType Directory -Force $Dir | Out-Null
    Invoke-Git $Dir @('init', '-q', '-b', 'main')
    Invoke-Git $Dir @('config', 'user.name', 'Athas Test')
    Invoke-Git $Dir @('config', 'user.email', 'test@example.invalid')
    Invoke-Git $Dir @('config', 'commit.gpgsign', 'false')
    Set-Content -Encoding utf8 (Join-Path $Dir 'README.md') "# $Name`n`nTest repository.`n"
    Set-Content -Encoding utf8 (Join-Path $Dir 'app.txt') "line 1`nline 2`nline 3`n"
    Set-Content -Encoding utf8 (Join-Path $Dir 'staged.txt') "original`n"
    Invoke-Git $Dir @('add', '.')
    Invoke-Git $Dir @('commit', '-q', '-m', "Initial commit of $Name")
    if ($WithRemote) {
        $bare = Join-Path $remotes "$($Name -replace '[\\/]', '_').git"
        Invoke-Git $remotes @('init', '-q', '--bare', $bare)
        Invoke-Git $Dir @('remote', 'add', 'origin', $bare)
        Invoke-Git $Dir @('push', '-q', '-u', 'origin', 'main')
    }
}

function Add-Changes([string]$Dir) {
    Add-Content -Encoding utf8 (Join-Path $Dir 'app.txt') "unstaged change $(Get-Random)"
    Add-Content -Encoding utf8 (Join-Path $Dir 'staged.txt') "staged change"
    Invoke-Git $Dir @('add', 'staged.txt')
    Set-Content -Encoding utf8 (Join-Path $Dir 'untracked.txt') "new file"
}

$sw = [Diagnostics.Stopwatch]::StartNew()
New-Repo $root 'MyProject' -WithRemote
Set-Content -Encoding utf8 (Join-Path $root '.gitignore') "/Backend/`n/Frontend/`n/Services/`n/Deep/`n/Backend-feature/`n*.log`n"
Set-Content -Encoding utf8 (Join-Path $root 'AGENTS.md') "# Agents`n`n- Keep changes small.`n- Run the tests.`n`n``````powershell`nGet-ChildItem`n```````n"
Invoke-Git $root @('add', '.gitignore', 'AGENTS.md')
Invoke-Git $root @('commit', '-q', '-m', 'Ignore nested repositories')

foreach ($nested in 'Backend', 'Frontend', 'Documentation', 'Services\ServiceA', 'Services\ServiceB', 'Deep\l1\l2\l3\DeepRepo') {
    New-Repo (Join-Path $root $nested) $nested -WithRemote
}
# Documentation: Markdown with tables, code and links.
$docs = Join-Path $root 'Documentation'
$md = @"
# Architecture

| Service | Port | Owner |
|---------|-----:|-------|
| ServiceA | 8080 | team-a |
| ServiceB | 8081 | team-b |

## Code

``````rust
fn main() {
    println!("hello");
}
``````

- [x] Done item
- [ ] Open item

> A quote with **bold** and *italic* and ``code``.

See [the README](README.md).
"@
Set-Content -Encoding utf8 (Join-Path $docs 'ARCHITECTURE.md') $md
Invoke-Git $docs @('add', 'ARCHITECTURE.md')
Invoke-Git $docs @('commit', '-q', '-m', 'Architecture notes')

# Repositories that must not be listed.
New-Repo (Join-Path $root 'Frontend\node_modules\pkg') 'pkg'
New-Repo (Join-Path $root 'Backend\bin\Debug\stale') 'stale'

# A submodule of the root and a linked worktree of Backend.
$lib = Join-Path $Path 'shared-lib'
New-Repo $lib 'shared-lib'
Invoke-Git $root @('-c', 'protocol.file.allow=always', 'submodule', 'add', '-q', $lib, 'libs/shared')
Invoke-Git $root @('commit', '-q', '-m', 'Add shared submodule')
Invoke-Git (Join-Path $root 'Backend') @('worktree', 'add', '-q', '-b', 'feature', (Join-Path $root 'Backend-feature'))

# A junction that points back into the tree (D:\Projekti\WR has two of these).
cmd /c mklink /J (Join-Path $root 'junction-to-backend') (Join-Path $root 'Backend') | Out-Null

# A large source tree in Backend.
$big = Join-Path $root 'Backend\src\big'
New-Item -ItemType Directory -Force $big | Out-Null
for ($i = 0; $i -lt $LargeFiles; $i++) {
    $dir = Join-Path $big ("mod{0:D3}" -f ($i % 100))
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory $dir | Out-Null }
    [IO.File]::WriteAllText((Join-Path $dir "file$i.rs"), "pub fn f$i() -> usize {`n    $i`n}`n")
}
Invoke-Git (Join-Path $root 'Backend') @('add', '.')
Invoke-Git (Join-Path $root 'Backend') @('commit', '-q', '-m', 'Large source tree')

# Changes everywhere: staged, unstaged, untracked.
foreach ($repo in '.', 'Backend', 'Frontend', 'Documentation', 'Services\ServiceA', 'Services\ServiceB', 'Deep\l1\l2\l3\DeepRepo', 'libs\shared', 'Backend-feature') {
    Add-Changes (Join-Path $root $repo)
}
Write-Host ("Test workspace ready at {0} in {1:N1} s" -f $root, $sw.Elapsed.TotalSeconds)
