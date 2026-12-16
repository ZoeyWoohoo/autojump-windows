---
title: Installation
description: Install autojump-windows with Chocolatey, Scoop, WinGet, the manual installer, or build from source.
---

## Requirements

- Windows x64.
- **Windows PowerShell 5.1 or PowerShell 7**. PowerShell 7 is recommended.
- Chocolatey 2.3.0 or newer when installing through Chocolatey.

Disable conflicting directory-jumping integrations yourself, then open a new terminal. Installation does not edit your profile or import another tool's history.

Add the loading line to `$PROFILE` **after** any prompt or theme initialization, then restart PowerShell.

## Package managers

### Chocolatey

Run the install command from an elevated PowerShell when installing into the default Chocolatey location:

```powershell
choco install autojump-windows
```

Profile loading line:

```powershell
. "$env:ChocolateyInstall\lib\autojump-windows\tools\autojump-windows-init.ps1"
```

### Scoop

Add the project's bucket once, then install:

```powershell
scoop bucket add autojump-windows https://github.com/ZoeyWoohoo/autojump-windows
scoop install autojump-windows/autojump-windows
```

Profile loading line for a default Scoop installation:

```powershell
. "$HOME\scoop\apps\autojump-windows\current\autojump-windows-init.ps1"
```

### WinGet (awaiting approval)

The WinGet submission is awaiting approval; the command below requires an available package. Find the actual package ID with `winget search autojump-windows`, then replace `<actual-package-id>`:

```powershell
winget install --id <actual-package-id> --exact --scope user --location "$env:LOCALAPPDATA\autojump-windows\bin"
```

Profile loading line:

```powershell
. "$env:LOCALAPPDATA\autojump-windows\bin\autojump-windows-init.ps1"
```

## Manual installation

Download `autojump-windows-<version>-windows-x64.zip` from [Releases](https://github.com/ZoeyWoohoo/autojump-windows/releases), extract it, open PowerShell in the extracted directory, and run:

```powershell
.\install.ps1
```

The installer copies the app to `%LOCALAPPDATA%\autojump-windows\bin`, adds it to your user and current-session PATH, and prints the profile loading line:

```powershell
. "$env:LOCALAPPDATA\autojump-windows\bin\autojump-windows-init.ps1"
```

Add it to `$PROFILE` after prompt or theme initialization, then restart PowerShell or run the line in the current terminal. No administrator privileges or manual environment-variable setup are needed.

Reinstalling updates files without duplicating PATH entries. Use `-Destination` to select a custom directory; the installer prints the corresponding loading line:

```powershell
.\install.ps1 -Destination 'D:\tools\autojump-windows'
```

If your profile does not exist, create it without overwriting existing content:

```powershell
New-Item -ItemType Directory -Path (Split-Path -Parent $PROFILE) -Force | Out-Null
if (-not (Test-Path -LiteralPath $PROFILE)) { New-Item -ItemType File -Path $PROFILE | Out-Null }
notepad $PROFILE
```

Use the script's full path for loading; the path stays stable across upgrades. When using Windows PowerShell 5.1, save profiles containing non-ASCII text, such as Chinese characters, as UTF-8 with BOM.

## Execution policy

Only if PowerShell reports an unsigned script and blocks installation or loading, verify that you trust the download source, then run the command for your installation method. You do not need to run every command below.

For a manual installation in the default directory:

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

For a custom installation directory, use the script path from the corresponding profile loading line. After unblocking, run the loading line again, or save your profile and restart PowerShell. Do not add the unblocking commands to your profile.

If `install.ps1` is blocked during manual installation, unblock the ZIP in its file properties and extract it again. If it is already extracted, run these commands in the extracted directory, then retry installation:

```powershell
Unblock-File -LiteralPath .\install.ps1
Unblock-File -LiteralPath .\autojump-windows-init.ps1
```

These commands remove the source block only from the specified files. Do not lower the system execution policy just to install or load this tool.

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
