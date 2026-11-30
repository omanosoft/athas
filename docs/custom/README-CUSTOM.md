# Athas — customized Windows build

A personal build of [Athas](https://github.com/athasdev/athas) (AGPL-3.0, © the Athas
contributors). It is tuned for one job on Windows 11: **reviewing what AI agents (Claude Desktop,
ChatGPT/Codex) changed, across many nested Git repositories, and committing what is approved**,
with low memory and no idle CPU.

Upstream base: [`UPSTREAM_BASE`](UPSTREAM_BASE) · branch `custom/windows` · every change is
listed in [CUSTOMIZATIONS.md](CUSTOMIZATIONS.md) and marked `[custom]` in the code.

## What is different

* **No more CMD / Windows Terminal popups.** The loop that opened a terminal window about every
  0.7 s is fixed at its cause (see CUSTOMIZATIONS.md §1), and every background process starts
  without a console window.
* **All repositories in one Source Control panel.** Open a folder and every repository inside
  it appears as its own collapsible section, including nested repositories at any depth,
  submodules and worktrees. Each section shows its branch, staged, changed and untracked counts,
  ahead/behind, its own commit box and Fetch / Pull / Push. Clicking a file opens its diff, where
  hunks can be staged, unstaged or discarded.
* **Refreshes on change, not on a timer.** One file watcher. Edits by external agents show up in
  the right repository within about a second, and an idle window runs no Git.
* **Nested repositories are no longer invisible to the watcher** when the parent's
  `.gitignore` lists them (as `D:\Projekti\WR` does).
* **Lean profile:** AI features, language servers, Docker, debugger, remote and GitHub polling
  are off (each one can be turned back on in Settings).
* **Updates only when you decide.** Athas's own updater is disabled for this install, so an
  upstream release can never overwrite it.

## Install / update / roll back

```powershell
cd D:\Projekti\Expansion\System\athas
.\scripts\windows\build.ps1        # release build -> dist\
.\scripts\windows\install.ps1      # %LOCALAPPDATA%\Programs\AthasCustom\current\athas.exe
.\scripts\windows\install.ps1 -Rollback
.\scripts\windows\update.ps1 -LatestUpstream   # move onto the newest upstream release
```

Shortcuts: Start Menu and Desktop **Athas (Custom)**. Uninstall from Settings > Apps.
Settings: `%APPDATA%\dev.athas.app\settings.json` (lean profile:
`scripts\windows\apply-lean-profile.ps1`, undo with `-Revert`).

## Settings added by this build

| Setting | Default | Meaning |
|---|---|---|
| `gitMultiRepository` | `true` | One section per repository in the workspace folder |
| `gitRepositoryScanDepth` | `6` | Folder levels searched for repositories |
| `gitRepositoryScanExclude` | node_modules, bin, obj, target, vendor, build, dist, out, … | Folders never searched |
| `languageServers` | `true` (lean profile: `false`) | Start language servers for open files |

## More

* [Building on Windows](WINDOWS-BUILD.md)
* [Keeping up with upstream](UPSTREAM-SYNC.md)
* [Test and measurement results](TEST-RESULTS.md)

## License

AGPL-3.0-or-later, like upstream ([LICENSE](../../LICENSE)). The source of this build is the
public fork https://github.com/omanosoft/athas (branch `custom/windows`).
