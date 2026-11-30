# Custom modifications (fork `omanosoft/athas`, branch `custom/windows`)

Every change is marked `[custom]` in the code, so `git grep -n "\[custom\]"` lists them all.
They are grouped so that each can be dropped or re-applied on its own when upstream changes.
Upstream base: see [`UPSTREAM_BASE`](UPSTREAM_BASE).

## 1. No console windows from background processes (Windows)

**Root cause of the CMD/Terminal popup loop.** Release builds of Athas are GUI-subsystem
programs (`#![windows_subsystem = "windows"]`). Windows gives every console program such a
process starts (git.exe, gh.exe, language servers, docker.exe, ...) a console window of its own
unless the process is created with `CREATE_NO_WINDOW`. On Windows 11 that window is a Windows
Terminal window, and it takes the focus.

The Source Control panel reloaded *everything* each time the Athas window became active. A full
reload ran `git stash list` and `git worktree list --porcelain` as processes. Each process
opened a terminal window. The window stole the focus, closed again, and Athas became active again,
which started the next full reload: **a feedback loop of about 1.4 git processes per second,
forever** (measured: 133 git.exe and 131 visible terminal windows in 75 s with `D:\Projekti\WR`
open). Nested repositories made it more likely to start and keep it going, because more
repositories meant more reloads.

Fix, at the cause and not by hiding windows:

| Change | Files |
|---|---|
| Local `git stash list` / `git worktree list` read with libgit2 (in-process); the CLI stays for WSL repositories | `core/version-control/src/git/stash.rs`, `worktree.rs` |
| Coming back to the front rereads the working tree at most every 2 s and the full state at most once a minute (was: full reload on every activation) | `crates/git_panel/src/multi_repo.rs` (`on_window_activated`) |
| The 4 s status poll only runs when the file watcher could not start | `crates/git_panel/src/git_panel.rs` |
| `CREATE_NO_WINDOW` on every *background* process: the central `GitCommand`, gh, docker, language servers, MCP servers, agents (ACP), formatters/linters, extension tools, debug adapters/debuggee (output is captured), notebook runtimes, athas_server git | `core/wsl/src/lib.rs` (`hide_console_window` now public), `core/version-control/src/git/host.rs`, `core/github/src/{gh_cli,api}.rs`, `core/docker/src/process.rs`, `core/runtime/src/notebook.rs`, `crates/lsp_client/src/server.rs`, `crates/ai_mcp/src/client.rs`, `crates/agent_ui/src/**`, `crates/tooling/src/{format,extension_command}.rs`, `crates/dap/src/{adapters,session}.rs`, `crates/docker_view/src/runtime.rs`, `crates/athas_server/src/**`, `crates/ai_tools/src/workspace_changes.rs` |

The integrated terminal is a ConPTY pseudo console, not a `Command`, so it is unaffected. The
launcher (`crates/cli`) and the installer started by the updater keep their own behavior.

## 2. File watcher respects repository boundaries

* A nested repository is its own world: the parent's `.gitignore` and `.git/info/exclude` no
  longer apply inside it. Before, `D:\Projekti\WR\.gitignore` listing `/vvr/` meant *no*
  change inside `vvr` (a repository of its own) ever reached the file tree, open editors or
  Source Control.
* State changes of nested repositories (`backend/.git/HEAD`, `index`, `refs/...`), submodules
  (`.git/modules/<name>/...`) and linked worktrees (`.git/worktrees/<name>/...`) are reported, with
  the path (`WorkspaceFileChanges::git_paths`), so only the repository that moved is refreshed.

Files: `core/project/src/watcher/{ignore_rules,batch,types}.rs` (+ tests).

## 3. Multi-repository Source Control

* The workspace's Source Control finds every repository inside the folder (breadth-first,
  `gitRepositoryScanDepth` levels, default 6): regular repositories, submodules (`.git` file ->
  `modules/`), linked worktrees (`.git` file -> `worktrees/`). It never enters
  `gitRepositoryScanExclude` folders (default: node_modules, bin, obj, target, vendor, build,
  dist, out, .venv, ...), symlinks or junctions.
* Each repository is a collapsible section: name (path inside the workspace), branch, and
  staged / changed / untracked counts, ahead/behind. Expanded, it is a full Source Control: branch
  menu and Fetch/Pull/Push button, commit box, staged/unstaged/untracked rows. Clicking a row
  opens its diff, and stage/unstage works per file and per hunk in the diff.
* One file watcher for the workspace refreshes only the repositories whose files or `.git`
  state changed. An idle window does no Git work.
* The repositories and folded sections are remembered per workspace
  (`%APPDATA%\dev.athas.app\custom-git-repositories.json`), so a reopened project shows them
  at once while a fresh scan runs.
* `git.*` commands (palette/keys) act on the workspace repository, or on the first section when
  the folder itself is not a repository.
* Setting `gitMultiRepository: false` restores the upstream single-repository panel.

Files: `crates/git_panel/src/multi_repo.rs` (new), `crates/git_panel/src/git_panel.rs`,
`crates/git_panel/src/view.rs` (embedded section rendering), `crates/git_panel/Cargo.toml`.

## 4. Lean profile and switches

* New setting `languageServers` (Settings > Editor): off means no language server process
  starts (`crates/lsp_client/src/store.rs`).
* New settings `gitMultiRepository`, `gitRepositoryScanDepth`, `gitRepositoryScanExclude`
  (`crates/settings/src/{settings,schema}.rs`).
* `scripts/windows/apply-lean-profile.ps1` turns off what a review workstation does not need:
  AI chat/completion, the Claude Code IDE bridge (wakes every 150 ms), language servers, Docker,
  debugger, remote, GitHub panels (poll `gh`), update checks, telemetry. Each one is a normal
  setting and can be switched back on. `-Revert` restores the previous settings file.

Code defaults are upstream's; the profile is applied to your settings file, which keeps the code
diff small.

## 5. Build, install, update (Windows)

`scripts/windows/`: `build.ps1`, `env.ps1`, `test.ps1`, `install.ps1` (versioned install with
rollback), `update.ps1` (rebase onto a new upstream release, test, build, install),
`apply-lean-profile.ps1`, `new-test-workspace.ps1`, `monitor-processes.ps1` (counts spawned
processes and visible console windows), `measure.ps1`.

The installed build has a `managed-by-package-manager` marker next to `athas.exe`, which turns
Athas's own updater off, so an official release can never replace it.
