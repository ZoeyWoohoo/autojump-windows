---
title: 卸载
description: 移除 profile 加载行，并按安装方式卸载 autojump-windows。
---

## 移除 profile 加载行

打开 `$PROFILE`，删除 autojump-windows 的加载行：

```powershell
. "$env:LOCALAPPDATA\autojump-windows\bin\autojump-windows-init.ps1"
. "$env:ChocolateyInstall\lib\autojump-windows\tools\autojump-windows-init.ps1"
. "$HOME\scoop\apps\autojump-windows\current\autojump-windows-init.ps1"
```

通常只会有对应安装方式的一行；如果使用自定义目录，则是安装器输出的对应加载行。

然后新开 PowerShell 窗口或重开终端。

## 按安装方式卸载

### Chocolatey

```powershell
choco uninstall autojump-windows
```

如果 Chocolatey 使用默认安装目录，请在管理员 PowerShell 中运行。

### Scoop

```powershell
scoop uninstall autojump-windows
```

### WinGet

已有可用软件包时：

```powershell
winget uninstall --id <actual-package-id> --exact
```

### 手动或源码安装

手动或源码安装时，删除安装目录（例如 `%LOCALAPPDATA%\autojump-windows\bin` 或传给 `-Destination` 的自定义目录），并在 Windows 环境变量设置中移除对应用户 PATH 项。

包管理器若留下失效 PATH 项，也应一并移除。

## 历史与其他工具

除非你明确删除，历史会保留在 `%LOCALAPPDATA%\autojump-windows`（或自定义的 `AUTOJUMP_WINDOWS_DATA_DIR`）。卸载 autojump-windows 不会修改其他跳转工具的配置或历史。
