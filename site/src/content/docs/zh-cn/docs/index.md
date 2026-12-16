---
title: 概览
description: 了解 autojump-windows 的功能与文档结构。
---

**autojump-windows** 是用 Rust 编写、面向 Windows PowerShell 5.1 和 PowerShell 7 的 [autojump](https://github.com/wting/autojump) 替代工具。它会学习你访问过的目录，让你用少量关键词跳转回去。

一个静态 PowerShell 脚本提供 `j`、`jc`、`jo`、`jco` 和原生 Tab 补全。初始化不会启动后端，也不会读取历史；每次提示符都会记录当前目录，同时保留你已有的提示符和 `$LASTEXITCODE`。原生可执行文件无需额外运行时，也没有后台常驻进程。

## 核心特性

- **快速启动** — 集成脚本只定义命令和提示符钩子。
- **原生可执行文件** — 匹配、权重和历史由单个 Rust 可执行文件处理。
- **原生 Tab 补全** — 为 `j`、`jc`、`jo` 和 `jco` 循环切换完整路径候选。
- **并发安全的历史** — 多个终端写入时会串行化，未完成的尾行会被恢复，过大的历史会自动压缩。
- **不隐式导入数据** — 新安装从空历史开始，不扫描资源管理器或快速访问。

## 环境要求

- Windows x64。
- **Windows PowerShell 5.1 或 PowerShell 7**，推荐使用 PowerShell 7。
- 通过 Chocolatey 安装时，要求 Chocolatey 2.3.0 或更新版本。
- 自行禁用冲突的目录跳转工具后，重开终端。

## 文档导航

- [安装](installation/) — 包管理器、手动安装、执行策略和源码构建。
- [使用方法](usage/) — 命令、Tab 补全、匹配规则和权重。
- [数据与配置](configuration/) — 历史位置、环境变量、导入和并发行为。
- [卸载](uninstall/) — 移除 profile 加载行并清理安装。
- [常见问题](faq/) — 启动、历史、匹配和脚本拦截等常见问题。

第一次使用？从[安装](installation/)开始。
