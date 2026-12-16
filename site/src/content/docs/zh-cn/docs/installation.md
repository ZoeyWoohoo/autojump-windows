---
title: 安装
description: 通过 Chocolatey、Scoop、WinGet、手动安装器安装 autojump-windows，或从源码构建。
---

## 环境要求

- Windows x64。
- **Windows PowerShell 5.1 或 PowerShell 7**，推荐使用 PowerShell 7。
- 通过 Chocolatey 安装时，要求 Chocolatey 2.3.0 或更新版本。

请自行禁用冲突的目录跳转工具后，重开终端。安装器不会修改 profile，也不会导入其他工具的历史。

将对应加载行添加到 `$PROFILE`，放在提示符或主题初始化**之后**，然后重开 PowerShell。

## 包管理器

### Chocolatey

使用默认 Chocolatey 安装目录时，请在管理员 PowerShell 中运行安装命令：

```powershell
choco install autojump-windows
```

Profile 加载行：

```powershell
. "$env:ChocolateyInstall\lib\autojump-windows\tools\autojump-windows-init.ps1"
```

### Scoop

首次安装先添加本项目的 bucket，再安装：

```powershell
scoop bucket add autojump-windows https://github.com/ZoeyWoohoo/autojump-windows
scoop install autojump-windows/autojump-windows
```

默认 Scoop 安装的 profile 加载行：

```powershell
. "$HOME\scoop\apps\autojump-windows\current\autojump-windows-init.ps1"
```

### WinGet（等待审核）

WinGet 收录申请正在等待审核，下方命令需要已有可用软件包。通过 `winget search autojump-windows` 查找真实包 ID，并替换 `<actual-package-id>`：

```powershell
winget install --id <actual-package-id> --exact --scope user --location "$env:LOCALAPPDATA\autojump-windows\bin"
```

Profile 加载行：

```powershell
. "$env:LOCALAPPDATA\autojump-windows\bin\autojump-windows-init.ps1"
```

## 手动安装

从 [Releases](https://github.com/ZoeyWoohoo/autojump-windows/releases) 下载 `autojump-windows-<版本>-windows-x64.zip`，解压后在解压目录打开 PowerShell，执行：

```powershell
.\install.ps1
```

安装器复制程序到 `%LOCALAPPDATA%\autojump-windows\bin`，自动追加用户和当前会话的 PATH，并输出以下 profile 加载行：

```powershell
. "$env:LOCALAPPDATA\autojump-windows\bin\autojump-windows-init.ps1"
```

将它添加到 `$PROFILE` 中提示符或主题初始化之后，重开 PowerShell，或在当前终端执行这一行即可启用。不需要管理员权限，也不用手工配置环境变量。

再次安装会更新文件，不会重复添加 PATH。可用 `-Destination` 指定其他目录，安装器会输出对应加载行：

```powershell
.\install.ps1 -Destination 'D:\tools\autojump-windows'
```

Profile 不存在时，先创建，不覆盖已有内容：

```powershell
New-Item -ItemType Directory -Path (Split-Path -Parent $PROFILE) -Force | Out-Null
if (-not (Test-Path -LiteralPath $PROFILE)) { New-Item -ItemType File -Path $PROFILE | Out-Null }
notepad $PROFILE
```

使用脚本完整路径加载，升级后无需更改配置。Windows PowerShell 5.1 下，包含中文等非 ASCII 文本的 profile 应保存为带 BOM 的 UTF-8。

## 执行策略

仅在 PowerShell 提示脚本未签名、阻止安装或加载时，确认下载来源可信后，执行与你的安装方式对应的解锁命令，无需全部执行。

手动安装到默认目录：

```powershell
Unblock-File -LiteralPath "$env:LOCALAPPDATA\autojump-windows\bin\autojump-windows-init.ps1"
```

WinGet 未指定 `--location`，使用默认的用户级安装目录：

```powershell
Unblock-File -LiteralPath "$env:LOCALAPPDATA\Microsoft\WinGet\Packages\ZoeyWoohoo.autojump-windows__DefaultSource\autojump-windows-init.ps1"
```

Chocolatey：

```powershell
Unblock-File -LiteralPath "$env:ChocolateyInstall\lib\autojump-windows\tools\autojump-windows-init.ps1"
```

默认 Scoop 安装：

```powershell
Unblock-File -LiteralPath "$HOME\scoop\apps\autojump-windows\current\autojump-windows-init.ps1"
```

自定义安装目录时，使用对应 profile 加载行中的脚本路径。解锁后重新执行加载行，或保存 profile 后重开 PowerShell；不要将解锁命令写入 profile。

手动安装如果在执行 `install.ps1` 时被阻止，可在 ZIP 文件属性中解除锁定后重新解压；如果已经解压，在解压目录执行以下命令后重试安装：

```powershell
Unblock-File -LiteralPath .\install.ps1
Unblock-File -LiteralPath .\autojump-windows-init.ps1
```

这些命令仅解除指定文件的来源锁定。不要仅为安装或加载本工具降低系统执行策略。

## 源码构建

构建需要稳定版 Rust 1.89 或更新版本。Windows GNU 目标使用 Rust 工具链附带的链接器和 CRT，无需另外安装 Visual Studio 或 GCC。

在仓库目录执行：

```powershell
rustup toolchain install stable-x86_64-pc-windows-gnu
rustup override set stable-x86_64-pc-windows-gnu
.\scripts\build.ps1
.\dist\install.ps1
```

构建产物位于 `dist`，随后按上方安装说明将安装器输出的加载行加入 profile。
