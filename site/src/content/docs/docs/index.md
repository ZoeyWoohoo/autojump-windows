---
title: Overview
description: Learn what autojump-windows does and how its documentation is organized.
---

**autojump-windows** is a Rust-powered alternative to [autojump](https://github.com/wting/autojump) for Windows PowerShell 5.1 and PowerShell 7. It learns the directories you visit and lets you jump back with a few keywords.

One static PowerShell script provides `j`, `jc`, `jo`, `jco`, and native Tab completion. Initialization does not launch the backend or read history; each prompt records the current directory while preserving your existing prompt and `$LASTEXITCODE`. The native executable needs no additional runtime or background daemon.

## Highlights

- **Fast shell startup** — the integration script only defines the commands and prompt hook.
- **Native executable** — matching, weights, and history are handled by a single executable built in Rust.
- **Native Tab completion** — cycle through full-path candidates for `j`, `jc`, `jo`, and `jco`.
- **Safe concurrent history** — concurrent terminals serialize writes, incomplete trailing records are recovered, and large journals are compacted automatically.
- **No hidden data import** — a new installation starts with empty history and never scans Explorer or Quick Access.

## Requirements

- Windows x64.
- **Windows PowerShell 5.1 or PowerShell 7**. PowerShell 7 is recommended.
- Chocolatey 2.3.0 or newer when installing through Chocolatey.
- Disable conflicting directory-jumping integrations yourself, then open a new terminal.

## Documentation map

- [Installation](installation/) — package managers, manual setup, execution policy, and building from source.
- [Usage](usage/) — commands, Tab completion, matching, and weights.
- [Data and configuration](configuration/) — history location, environment variables, imports, and concurrency.
- [Uninstall](uninstall/) — remove the profile line and clean up your installation.
- [FAQ](faq/) — common questions about startup, history, matching, and script blocking.

New here? Start with [Installation](installation/).
