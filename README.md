# autojump-windows

[简体中文](README.zh-CN.md)

A Rust-powered alternative to [autojump](https://github.com/wting/autojump) for Windows and PowerShell. It learns the directories you visit and lets you jump to them with a few keywords.

One static PowerShell script provides `j`, `jc`, `jo`, `jco`, and native Tab completion. Initialization does not launch the backend or read history; each prompt records the current directory while preserving your existing prompt and `$LASTEXITCODE`. The native executable needs no additional runtime or background daemon.

![Jumping to a deeply nested directory with j notification](docs/images/jump-demo.png)

## Requirements

- Windows x64, **Windows PowerShell 5.1 or PowerShell 7**. PowerShell 7 is recommended.
- Chocolatey 2.3.0 or newer when installing through Chocolatey.
- Disable conflicting directory-jumping integrations yourself, then open a new terminal. Installation does not edit your profile or import another tool's history.

## Install

### Package managers (recommended)

WinGet and Chocolatey submissions are **awaiting approval**; their installation commands require an available package. Scoop installation uses the project's own bucket and does not require official catalog inclusion. If your package manager cannot find the app, use manual installation.

Add the corresponding loading line to `$PROFILE` **after** any prompt/theme initialization, then restart PowerShell.

#### WinGet

Find the actual package ID with `winget search autojump-windows`; replace `<actual-package-id>` below.

```powershell
winget install --id <actual-package-id> --exact --scope user --location "$env:LOCALAPPDATA\autojump-windows\bin"
```

Profile line:

```powershell
. "$env:LOCALAPPDATA\autojump-windows\bin\autojump-windows-init.ps1"
```

#### Chocolatey

```powershell
choco install autojump-windows
```

Profile line:

```powershell
. "$env:ChocolateyInstall\lib\autojump-windows\tools\autojump-windows-init.ps1"
```

#### Scoop

Add the project's bucket once, then install:

```powershell
scoop bucket add autojump-windows https://github.com/ZoeyWoohoo/autojump-windows
scoop install autojump-windows/autojump-windows
```

Profile line for a default Scoop installation:

```powershell
. "$HOME\scoop\apps\autojump-windows\current\autojump-windows-init.ps1"
```

### Manual install

Extract `autojump-windows-<version>-windows-x64.zip`, open PowerShell in the extracted directory, and run:

```powershell
.\install.ps1
```

The installer copies the app to `%LOCALAPPDATA%\autojump-windows\bin`, adds it to your user and current-session PATH, and prints this profile line:

```powershell
. "$env:LOCALAPPDATA\autojump-windows\bin\autojump-windows-init.ps1"
```

Add it to `$PROFILE` after prompt/theme initialization, then restart PowerShell or run the line in the current terminal. No administrator privileges or manual environment-variable setup are needed. Reinstalling upgrades files without duplicating PATH entries; `-Destination` selects a custom directory and prints its loading line.

If your profile does not exist, create it without overwriting existing content:

```powershell
New-Item -ItemType Directory -Path (Split-Path -Parent $PROFILE) -Force | Out-Null
if (-not (Test-Path -LiteralPath $PROFILE)) { New-Item -ItemType File -Path $PROFILE | Out-Null }
notepad $PROFILE
```

Use the script's full path for loading; the path stays stable across upgrades. Save profiles containing non-ASCII text as UTF-8 with BOM when using Windows PowerShell 5.1.

### Execution policy

Only if PowerShell reports an unsigned script and blocks installation or loading, verify that you trust the download source, then run the command for your installation method. You do not need to run every command below.

For the WinGet command above or a manual installation in the default directory:

```powershell
Unblock-File -LiteralPath "$env:LOCALAPPDATA\autojump-windows\bin\autojump-windows-init.ps1"
```

For a default per-user WinGet installation without `--location`:

```powershell
Unblock-File -LiteralPath "$env:LOCALAPPDATA\Microsoft\WinGet\Packages\ZoeyWoohoo.autojump-windows__DefaultSource\autojump-windows-init.ps1"
```

Chocolatey:

```powershell
Unblock-File -LiteralPath "$env:ChocolateyInstall\lib\autojump-windows\tools\autojump-windows-init.ps1"
```

Default Scoop installation:

```powershell
Unblock-File -LiteralPath "$HOME\scoop\apps\autojump-windows\current\autojump-windows-init.ps1"
```

For a custom installation directory, use the script path from the corresponding profile line. After unblocking, run the loading line again, or save your profile and restart PowerShell. Do not add the unblocking commands to your profile.

If `install.ps1` is blocked during manual installation, unblock the ZIP in its file properties and extract it again. If already extracted, run these commands in the extracted directory, then retry installation:

```powershell
Unblock-File -LiteralPath .\install.ps1
Unblock-File -LiteralPath .\autojump-windows-init.ps1
```

These commands remove the source block only from the specified files. Do not lower the system execution policy just to install or load this tool.

## Usage

Visit some directories normally first. Every prompt records a visit in this tool's own history.

```powershell
cd C:\work\my-project
j project                 # Jump to a matching directory
j work project            # Multiple keywords
jc project                # Jump only to a descendant of the current directory
jo project                # Open a match in File Explorer without changing location
jco project               # Open a descendant in File Explorer
j project<Tab>            # Cycle through full-path candidates
j 'C:\work\my-project'     # Select an exact existing directory
j -- '-leading'           # Treat a leading hyphen as a keyword
```

`<Tab>` means press the Tab key. Paths with spaces, Unicode, apostrophes, and brackets are supported; selected completions use the exact path, including with multiple keywords. When splatting, include `--` in one argument array rather than placing it between two splatted arrays.

Lowercase queries are case-insensitive; uppercase characters enable smartcase. Matching prefers trailing directory components, then a similar final component, then ordered substrings in the full path. Weights accumulate quadratically, following autojump. The home directory is not automatically recorded, and no match leaves your location unchanged.

```powershell
autojump-windows --stat      # Inspect weights and the database location
autojump-windows --increase  # Increase the current directory's weight
j -d 5                      # Decrease its weight without jumping
autojump-windows --purge     # Remove missing directories and compact history
autojump-windows --help
```

## Data and optional configuration

History defaults to `%LOCALAPPDATA%\autojump-windows\history.log`. A new installation starts with empty history; it does not scan Explorer or Quick Access, or automatically import other tools' data.

Neither variable below is needed for normal installation or use:

| Variable | Purpose |
| --- | --- |
| `AUTOJUMP_WINDOWS_DATA_DIR` | Override the history directory. |
| `AUTOJUMP_WINDOWS_EXE` | Override the backend used by the PowerShell integration. |

Concurrent terminals serialize writes. Incomplete trailing records are recovered on the next write; large journals are compacted without discarding concurrent visits. Writes use the operating system's file cache and do not guarantee persistence across sudden power loss.

`autojump-windows --import FILE` explicitly imports UTF-8 `weight<TAB>path` rows. Installers never import history.

## Build from source

Building requires stable Rust 1.89 or newer. The Windows GNU target uses the Rust toolchain's bundled linker and CRT; no Visual Studio or separate GCC installation is needed.

Run in the repository directory:

```powershell
rustup toolchain install stable-x86_64-pc-windows-gnu
rustup override set stable-x86_64-pc-windows-gnu
.\scripts\build.ps1
.\dist\install.ps1
```

The build produces `dist`. Add the installer-provided loading line to your profile as described above.

## Tests and performance

Reference measurements on Windows x64 with 5,000 directory records and 30 fresh processes per shell:

| Operation | PowerShell 7.6.11 | Windows PowerShell 5.1 |
| --- | --- | --- |
| Static script load | Maximum 20.37 ms | Maximum 43.20 ms |
| Startup increment through the first prompt, including recording | P95 51.34 ms; maximum 68.14 ms | P95 55.44 ms; maximum 68.35 ms |
| Subsequent prompt, including recording | P95 9.04 ms | P95 10.01 ms |
| Directory query | P95 17.45 ms | P95 18.55 ms |
| `j` including navigation | P95 35.38 ms | P95 28.00 ms |
| Tab completion | P95 18.10 ms | P95 17.90 ms |
| Query and compaction after 50,000 visits | P95 27.12 ms | P95 27.26 ms |

These measurements are not guarantees. Hardware, antivirus, filesystem, shell version, and prompt integrations affect latency.

```powershell
cargo fmt --check
cargo clippy --locked --all-targets -- -D warnings
cargo test --locked --release
.\scripts\build.ps1
pwsh -NoProfile -File .\tests\powershell.tests.ps1
powershell.exe -NoProfile -File .\tests\powershell.tests.ps1
pwsh -NoProfile -File .\tests\packaging.tests.ps1
powershell.exe -NoProfile -File .\tests\packaging.tests.ps1
.\scripts\benchmark.ps1
```

The benchmark reports median, P95, and maximum latency using isolated temporary data, fresh processes, real Tab completion, and a query after 50,000 visits. `-BaselineScriptPath` optionally loads a baseline script in each isolated process without editing your profile.

Packaging tests run offline without installing or publishing packages. Add `-ValidateWinGet` when WinGet is available to validate generated manifests. Installation tests use temporary directories and process-only PATH changes, not your persistent environment or profile.

## Uninstall

Remove the loading line from your profile, then use the same package manager:

```powershell
winget uninstall --id <actual-package-id> --exact
choco uninstall autojump-windows
scoop uninstall autojump-windows
```

For manual/source installations, delete the installation directory and remove its user PATH entry in Windows environment-variable settings. If a package manager leaves a stale PATH entry, remove it too. History remains under `%LOCALAPPDATA%\autojump-windows` unless you explicitly delete it. No other navigation tool is changed.

## License and acknowledgments

GPL-3.0-or-later; see [LICENSE](LICENSE) and [NOTICE](NOTICE).

- [autojump](https://github.com/wting/autojump): command behavior, matching, and weighting inspiration.
- [ZLocation](https://github.com/vors/ZLocation): inspiration for recording the current directory on every PowerShell prompt. ZLocation is not bundled.
