---
title: Uninstall
description: Remove the profile loading line and uninstall autojump-windows for each installation method.
---

## Remove the profile loading line

Open your `$PROFILE` file and remove the autojump-windows loading line:

```powershell
. "$env:LOCALAPPDATA\autojump-windows\bin\autojump-windows-init.ps1"
. "$env:ChocolateyInstall\lib\autojump-windows\tools\autojump-windows-init.ps1"
. "$HOME\scoop\apps\autojump-windows\current\autojump-windows-init.ps1"
```

Only one of these lines should be present for your installation method, unless you use a custom directory with its own loading path.

Then open a new PowerShell window or restart your terminal.

## Uninstall by installation method

### Chocolatey

```powershell
choco uninstall autojump-windows
```

Run from an elevated PowerShell if your Chocolatey installation uses the default location.

### Scoop

```powershell
scoop uninstall autojump-windows
```

### WinGet

When a WinGet package is available:

```powershell
winget uninstall --id <actual-package-id> --exact
```

### Manual or source installation

If you installed manually or from source, delete the installation directory (for example, `%LOCALAPPDATA%\autojump-windows\bin` or the custom directory passed to `-Destination`) and remove the corresponding user PATH entry in Windows environment-variable settings.

If a package manager leaves a stale PATH entry, remove it as well.

## History and other tools

History remains in `%LOCALAPPDATA%\autojump-windows` (or your custom `AUTOJUMP_WINDOWS_DATA_DIR`) unless you explicitly delete it. No other navigation tool's configuration or history is changed by uninstalling autojump-windows.
