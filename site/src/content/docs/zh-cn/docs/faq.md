---
title: 常见问题
description: autojump-windows 常见问题解答。
---

## autojump-windows 是 autojump 或 ZLocation 的替代品吗？

它是受两者启发的新 Windows 实现。命令行为、匹配和权重参考 [autojump](https://github.com/wting/autojump)，每次 PowerShell 提示符记录当前目录的行为参考 [ZLocation](https://github.com/vors/ZLocation)。项目不包含 ZLocation，autojump-windows 使用自己独立的历史。

## 会运行后台进程或服务吗？

不会。后端是由 PowerShell 集成调用的原生可执行文件，没有后台常驻进程或服务。

## 加载集成脚本会拖慢 PowerShell 启动吗？

加载脚本只定义 `j`、`jc`、`jo`、`jco` 命令和提示符钩子，初始化期间不会启动后端，也不会读取历史。实际耗时取决于硬件、杀毒软件、文件系统、PowerShell 版本和其他提示符集成。

## 为什么 PowerShell 提示脚本未进行数字签名？

如果 PowerShell 执行策略拦截下载的脚本，脚本可能被视为不受信任。确认下载来源可信后，按[执行策略](../installation/#执行策略)只对集成脚本执行 `Unblock-File`。不要仅为安装或加载本工具降低系统执行策略，也不要把解锁命令写入 profile。

## 安装会修改 profile 或导入其他工具的历史吗？

不会。手动安装器会把程序加入用户和当前会话 PATH，并输出加载行，但不会修改 `$PROFILE`。包管理器管理各自的 PATH。安装过程不会导入其他跳转工具的历史。

## 会扫描资源管理器、快速访问或磁盘吗？

不会。新安装从空历史开始。只有集成脚本启用期间访问过的目录会被记录，主目录不会自动记录。

## 如何导入已有历史？

使用 `autojump-windows --import FILE` 导入 UTF-8 编码的 `权重<TAB>路径` 行。导入必须显式执行，安装器不会自动导入。详见[数据与配置](../configuration/)。

## 匹配规则是什么？

小写查询不区分大小写；出现大写字符时启用 smartcase。优先匹配末尾目录组件，其次匹配相似末级目录名，最后匹配完整路径中的有序子串。权重采用 autojump 的平方累计方式。没有匹配时不会改变当前位置。详见[使用方法](../usage/)。

## 为什么 `jc` 找不到 `j` 能找到的目录？

`jc` 和 `jco` 只在当前目录的子孙目录中查找；`j` 和 `jo` 搜索已记录的目录。目标不在当前目录下时，请使用 `j` 或 `jo`。

## 历史会无限增长或拖慢查询吗？

过大的历史会在写入时自动压缩，权重按 autojump 的平方累计方式维护。可以用 `autojump-windows --purge` 删除已不存在的目录并压缩历史，用 `j -d N` 减少当前目录的权重。详见[使用方法](../usage/)。

## 可以同时使用多个终端吗？

可以。多个终端写入时会使用锁串行化，下一次写入会恢复未完成的尾行。写入使用操作系统文件缓存，不承诺突然断电时的数据持久性。详见[数据与配置](../configuration/)。

## 支持哪些 PowerShell 版本？

支持 Windows x64 上的 Windows PowerShell 5.1 和 PowerShell 7，推荐使用 PowerShell 7。Windows PowerShell 5.1 下，包含非 ASCII 文本的 profile 应保存为带 BOM 的 UTF-8。

## 如何修改历史目录或后端程序？

设置 `AUTOJUMP_WINDOWS_DATA_DIR` 可自定义历史目录，设置 `AUTOJUMP_WINDOWS_EXE` 可覆盖 PowerShell 集成调用的后端程序。正常使用无需设置这两个变量。详见[数据与配置](../configuration/)。

## 如何卸载？

先从 profile 删除加载行，再用对应包管理器卸载；手动安装则删除安装目录并移除 PATH 项。除非你明确删除，历史会保留。详见[卸载](../uninstall/)。
