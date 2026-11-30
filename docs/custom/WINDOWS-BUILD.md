# Building the custom Athas on Windows 11

## One-time setup

```powershell
winget install --id Rustlang.Rustup -e
winget install --id StrawberryPerl.StrawberryPerl -e   # OpenSSL (vendored by libssh2) needs it
winget install --id Git.Git -e
winget install --id GitHub.cli -e                       # only for releases
```

Visual Studio 2022 (or the Build Tools) with the **Desktop development with C++** workload and a
Windows 10/11 SDK. The Rust toolchain is pinned in `rust-toolchain.toml` (a nightly); rustup
installs it on the first build.

Disk: a release build needs about 20-25 GB. `build.ps1` puts the Cargo cache and `target\` on
`G:\athas-build` when a G: drive exists, else in `.build\` inside the repository. Pass
`-BuildRoot X:\somewhere` to choose another place.

## Build

```powershell
.\scripts\windows\build.ps1            # release build -> dist\athas-<version>-custom-windows-x64(.zip)
.\scripts\windows\test.ps1             # unit tests of the touched crates
.\scripts\windows\install.ps1          # install the newest dist\ build, shortcuts, rollback
```

* Git dependencies are fetched shallow (`-Zgit=shallow-deps`); a full clone of the zed repository
  (GPUI) is several GB and failed repeatedly on a slow connection.
* `ATHAS_IDENTITY=release` gives the build the shipping identity: settings in
  `%APPDATA%\dev.athas.app`, logs in `%LOCALAPPDATA%\dev.athas.app\logs`.
* First build: about an hour on a 20-thread laptop (thin LTO, one codegen unit). Later builds
  recompile only the workspace crates.

## Check the result

```powershell
# Counts processes and visible console windows while Athas runs (no admin needed).
$p = Start-Process "$env:LOCALAPPDATA\Programs\AthasCustom\current\athas.exe" -PassThru
.\scripts\windows\monitor-processes.ps1 -Seconds 60 -RootPid $p.Id
```

`visibleConsoleWindows` must be 0.
