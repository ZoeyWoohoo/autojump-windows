---
title: FAQ
description: Answers to common questions about autojump-windows.
---

## Is autojump-windows a replacement for autojump or ZLocation?

It is a new Windows implementation inspired by both projects. Command behavior, matching, and weighting follow [autojump](https://github.com/wting/autojump), while recording the current directory on every PowerShell prompt follows [ZLocation](https://github.com/vors/ZLocation). ZLocation is not bundled, and autojump-windows keeps its own independent history.

## Does it run a background process or service?

No. The backend is a native executable invoked by the PowerShell integration. There is no background daemon or resident process.

## Does loading the integration script slow down PowerShell startup?

Loading the script defines the `j`, `jc`, `jo`, and `jco` commands and the prompt hook. It does not launch the backend or read history during initialization. Actual latency depends on hardware, antivirus, filesystem, PowerShell version, and other prompt integrations.

## Why does PowerShell report that the script is not digitally signed?

If PowerShell execution policy blocks a downloaded script, the script may be treated as untrusted. Verify that you trust the download source, then unblock only the integration script with `Unblock-File` as shown in [Execution policy](../installation/#execution-policy). Do not lower the system execution policy just to install or load this tool, and do not add unblocking commands to your profile.

## Does installation edit my profile or import other tools' history?

No. The manual installer adds the app to your user and current-session PATH and prints a loading line, but does not edit `$PROFILE`. Package managers manage their own PATH entries. Installation never imports history from another navigation tool.

## Does it scan Explorer, Quick Access, or my drives?

No. A new installation starts with empty history. Only directories visited while the integration script is active are recorded, and the home directory is not automatically recorded.

## How do I import existing history?

Use `autojump-windows --import FILE` with UTF-8 rows in `weight<TAB>path` format. Import is always explicit; installers never import history. See [Data and configuration](../configuration/).

## How does matching work?

Lowercase queries are case-insensitive; uppercase characters enable smartcase. Matching prefers trailing directory components, then a similar final component, then ordered substrings in the full path. Weights accumulate quadratically, following autojump. If nothing matches, your location does not change. See [Usage](../usage/) for details.

## Why does `jc` not find a directory that `j` finds?

`jc` and `jco` only search descendants of the current directory. `j` and `jo` search your recorded directories. Use `j` or `jo` when the target is not under your current location.

## Does history grow forever or slow queries down?

Large journals are compacted automatically during writes, and weights are maintained using autojump's quadratic accumulation. Use `autojump-windows --purge` to remove missing directories and compact history, and `j -d N` to decrease the current directory's weight. See [Usage](../usage/).

## Can I use several terminals at once?

Yes. Concurrent terminals serialize writes, and incomplete trailing records are recovered on the next write. Writes use the operating system's file cache and do not guarantee persistence across sudden power loss. See [Data and configuration](../configuration/).

## Which PowerShell versions are supported?

Windows PowerShell 5.1 and PowerShell 7 on Windows x64 are supported; PowerShell 7 is recommended. When using Windows PowerShell 5.1, save profiles containing non-ASCII text as UTF-8 with BOM.

## How do I change the history directory or backend executable?

Set `AUTOJUMP_WINDOWS_DATA_DIR` to use a different history directory, or `AUTOJUMP_WINDOWS_EXE` to override the backend used by the PowerShell integration. Neither variable is needed for normal use. See [Data and configuration](../configuration/).

## How do I uninstall it?

Remove the loading line from your profile, then uninstall with the package manager you used, or delete the installation directory and its PATH entry for manual installations. History is left in place unless you explicitly delete it. See [Uninstall](../uninstall/).
