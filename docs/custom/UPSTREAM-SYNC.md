# Keeping up with upstream without losing the custom fixes

Remotes: `origin` = your fork (`omanosoft/athas`), `upstream` = `athasdev/athas`.
The custom work lives on **`custom/windows`**: upstream release tag + a small stack of
`[custom]` commits. [`UPSTREAM_BASE`](UPSTREAM_BASE) records which tag the stack sits on.

## Automatic

```powershell
.\scripts\windows\update.ps1 -LatestUpstream      # newest stable upstream tag
.\scripts\windows\update.ps1 -UpstreamTag v0.20.0 # a specific one
```

It refuses to run with uncommitted changes. It creates `custom/windows-<tag>` from `custom/windows`
and rebases the custom commits onto the tag. Then it records the new base, runs the tests, builds
and installs. `custom/windows` itself is not touched, and neither is the previous install
(`install.ps1 -Rollback`). When the new build works:

```powershell
git checkout custom/windows
git reset --hard custom/windows-v0.20.0
git push --force-with-lease origin custom/windows
```

## When the rebase stops on a conflict

Upstream changed a line a custom commit also changes. `git status` lists the files. The custom
parts are marked `[custom]`; keep upstream's new code and re-apply the custom change on top:

* **`CREATE_NO_WINDOW`**: every background `Command::new` gets
  `#[cfg(windows)] std::os::windows::process::CommandExt::creation_flags(&mut command, 0x0800_0000);`
  (or `athas_wsl::hide_console_window(&mut command)` in `core/`). To find new spawn sites that
  upstream added:
  `git grep -n "Command::new" -- crates core ':!core/ai' ':!core/lsp' ':!core/terminal' ':!core/remote' ':!core/extensions' ':!core/tooling' ':!core/debugger'`
* **git_panel**: the multi-repository code is almost all in `multi_repo.rs` (new file, never
  conflicts). `git_panel.rs` and `view.rs` have small hooks: the fields at the end of
  `GitPanel`, `build()`/`embedded()`, `scan_repositories`, `refresh`, `run_command`, and the
  `Render` dispatch.
* **watcher**: `core/project/src/watcher/ignore_rules.rs` (`classify`, `is_nested_repository`)
  and `batch.rs` (`git_paths`).
* **settings**: four fields and their defaults and schema rows (`languageServers`,
  `gitMultiRepository`, `gitRepositoryScanDepth`, `gitRepositoryScanExclude`).

Then `git add <files>`, `git rebase --continue`, and run `update.ps1` again without arguments.
`git rebase --abort` puts everything back.

## If upstream fixes something itself

If upstream adds `CREATE_NO_WINDOW` centrally or ships multi-repository support, drop the custom
commit that covers it: `git rebase -i <tag>` and delete its line. Keep the tests (they are
still valid), then build and run `monitor-processes.ps1`.
