# autojump-windows

[English](README.md) | [官网与文档](https://zoeywoohoo.github.io/autojump-windows/zh-cn/)

**使用 Rust 编写、面向 Windows PowerShell 5.1 和 PowerShell 7 的 [autojump](https://github.com/wting/autojump) 替代工具。** 自动学习你访问的目录，用少量关键词跳转，省去反复输入完整路径。

一个静态 PowerShell 脚本提供 `j`、`jc`、`jo`、`jco` 和原生 Tab 补全。初始化不启动后端、不读取历史；每次提示符记录当前目录，同时保留已有提示符和 `$LASTEXITCODE`。原生可执行文件无需额外运行时，也没有后台常驻进程。

![使用 j notification 跳转到层级很深的目录](docs/images/jump-demo.png)

## 环境要求

- Windows x64，**Windows PowerShell 5.1 或 PowerShell 7**，推荐使用 PowerShell 7。
- Chocolatey 安装要求 Chocolatey 2.3.0 或更新版本。
- 自行禁用冲突的目录跳转工具后重开终端。安装器不会修改 profile 或导入其他工具的历史。

## 安装

### 包管理器（推荐）

WinGet 的收录申请**正在等待审核**，对应安装命令需要已有可用软件包。如果包管理器找不到本工具，请使用手动安装。

将对应加载行添加到 `$PROFILE`，放在提示符或主题初始化**之后**，然后重开 PowerShell。

#### WinGet（等待审核）

通过 `winget search autojump-windows` 查找真实包 ID，并替换下方 `<actual-package-id>`。

```powershell
winget install --id <actual-package-id> --exact --scope user --location "$env:LOCALAPPDATA\autojump-windows\bin"
```

Profile 加载行：

```powershell
. "$env:LOCALAPPDATA\autojump-windows\bin\autojump-windows-init.ps1"
```

#### Chocolatey

```powershell
choco install autojump-windows
```

Profile 加载行：

```powershell
. "$env:ChocolateyInstall\lib\autojump-windows\tools\autojump-windows-init.ps1"
```

#### Scoop

首次安装先添加本项目的 bucket，再安装：

```powershell
scoop bucket add autojump-windows https://github.com/ZoeyWoohoo/autojump-windows
scoop install autojump-windows/autojump-windows
```

默认 Scoop 安装的 profile 加载行：

```powershell
. "$HOME\scoop\apps\autojump-windows\current\autojump-windows-init.ps1"
```

### 手动安装

解压 `autojump-windows-<版本>-windows-x64.zip`，在解压目录打开 PowerShell，执行：

```powershell
.\install.ps1
```

安装器复制程序到 `%LOCALAPPDATA%\autojump-windows\bin`，自动追加用户和当前会话的 PATH，并输出以下 profile 加载行：

```powershell
. "$env:LOCALAPPDATA\autojump-windows\bin\autojump-windows-init.ps1"
```

将它添加到 `$PROFILE` 中提示符或主题初始化之后，重开 PowerShell，或在当前终端执行这一行即可启用。不需要管理员权限，也不用手工配置环境变量。再次安装会更新文件，不会重复添加 PATH；可用 `-Destination` 指定其他目录，安装器会输出对应加载行。

Profile 不存在时，先创建，不覆盖已有内容：

```powershell
New-Item -ItemType Directory -Path (Split-Path -Parent $PROFILE) -Force | Out-Null
if (-not (Test-Path -LiteralPath $PROFILE)) { New-Item -ItemType File -Path $PROFILE | Out-Null }
notepad $PROFILE
```

使用脚本完整路径加载，升级后无需更改配置。Windows PowerShell 5.1 下，包含中文等非 ASCII 文本的 profile 应保存为带 BOM 的 UTF-8。

### 执行策略

仅在 PowerShell 提示脚本未签名、阻止安装或加载时，确认下载来源可信后，执行与你的安装方式对应的解锁命令，无需全部执行。

按上方 WinGet 命令安装，或手动安装到默认目录：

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

## 使用

先正常访问一些目录，每次提示符都会在本工具的历史中记录一次访问。

```powershell
cd C:\work\my-project
j project                 # 跳转到匹配目录
j work project            # 多个关键词
jc project                # 只跳转到当前目录的子孙目录
jo project                # 在资源管理器打开匹配目录，不改变终端位置
jco project               # 在资源管理器打开匹配的子孙目录
j project<Tab>            # 用 Tab 切换完整路径候选
j 'C:\work\my-project'     # 精确选择已有目录
j -- '-leading'           # 将开头的连字符作为关键词
```

`<Tab>` 表示按 Tab 键。支持路径中的空格、中文、单引号和方括号；多关键词下选中补全候选，也会精确使用所选路径。使用数组展开（splatting）时，将 `--` 放入同一个参数数组，不要放在两个展开数组之间。

小写查询不区分大小写，出现大写字符时启用 smartcase。优先匹配末尾目录组件，其次匹配相似末级目录名，最后匹配完整路径中的有序子串。权重采用 autojump 的平方累计方式。主目录不会自动记录，没有匹配时不会改变当前位置。

```powershell
autojump-windows --stat      # 查看权重与数据库位置
autojump-windows --increase  # 增加当前目录权重
j -d 5                      # 减少当前目录权重，不跳转
autojump-windows --purge     # 删除已不存在的目录并压缩历史
autojump-windows --help
```

## 数据与可选配置

默认历史位置为 `%LOCALAPPDATA%\autojump-windows\history.log`。新安装从空历史开始，不扫描资源管理器或快速访问，不自动导入其他工具的数据。

正常安装和使用无需设置下面任何变量：

| 环境变量 | 用途 |
| --- | --- |
| `AUTOJUMP_WINDOWS_DATA_DIR` | 自定义历史目录。 |
| `AUTOJUMP_WINDOWS_EXE` | 自定义 PowerShell 集成调用的后端程序。 |

多个终端写入时使用锁串行化。下一次写入会恢复未完成的日志尾行；过大的历史会自动压缩，并保留并发新增的访问。写入使用操作系统文件缓存，不承诺突然断电时的数据持久性。

`autojump-windows --import FILE` 可显式导入 UTF-8 编码的 `权重<TAB>路径` 行，安装器不会导入历史。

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

## 测试与性能验收

参考测量环境：Windows x64、5,000 条目录数据，每个 PowerShell 版本使用 30 个全新进程。

| 操作 | PowerShell 7.6.11 | Windows PowerShell 5.1 |
| --- | --- | --- |
| 静态脚本加载 | 最大 20.37 ms | 最大 43.20 ms |
| 启动至首次提示符的累计增量，包含目录记录 | P95 51.34 ms；最大 68.14 ms | P95 55.44 ms；最大 68.35 ms |
| 后续提示符，包含目录记录 | P95 9.04 ms | P95 10.01 ms |
| 目录查询 | P95 17.45 ms | P95 18.55 ms |
| `j` 查询并跳转 | P95 35.38 ms | P95 28.00 ms |
| Tab 补全 | P95 18.10 ms | P95 17.90 ms |
| 50,000 次访问后的查询与压缩 | P95 27.12 ms | P95 27.26 ms |

参考测量不代表所有环境。硬件、杀毒软件、文件系统、PowerShell 版本和其他提示符集成都会影响延迟。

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

基准脚本使用隔离的临时数据、全新进程、真实 Tab 补全和 50,000 次访问后的查询，输出中位数、P95 和最大耗时。`-BaselineScriptPath` 可在各隔离进程中加载基线脚本，不会修改真实 profile。

打包测试默认离线运行，不会安装或发布软件包。已安装 WinGet 时，可追加 `-ValidateWinGet` 验证生成的清单。安装测试只使用临时目录和进程级 PATH，不修改你的持久环境变量或 profile。

## 卸载

先从 profile 删除加载行，再使用原包管理器卸载：

```powershell
winget uninstall --id <actual-package-id> --exact
choco uninstall autojump-windows
scoop uninstall autojump-windows
```

手动或源码安装时，删除安装目录，并在 Windows 环境变量设置中移除对应用户 PATH 项。包管理器若留下失效 PATH 项，也应移除。历史保留在 `%LOCALAPPDATA%\autojump-windows`，只有你明确删除时才移除；不会更改其他跳转工具。

## 许可证与致谢

采用 GPL-3.0-or-later，见 [LICENSE](LICENSE)、[NOTICE](NOTICE)。

- [autojump](https://github.com/wting/autojump)：命令行为、匹配和权重算法的参考。
- [ZLocation](https://github.com/vors/ZLocation)：每次 PowerShell 提示符记录当前目录的行为参考。本项目不包含 ZLocation。
