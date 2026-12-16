---
title: 数据与配置
description: 历史位置、环境变量、导入方式与并发行为。
---

## 历史位置

默认历史位置为：

```text
%LOCALAPPDATA%\autojump-windows\history.log
```

新安装从空历史开始，不扫描资源管理器或快速访问，也不自动导入其他工具的数据。

## 可选环境变量

正常安装和使用无需设置下面任何变量：

| 环境变量 | 用途 |
| --- | --- |
| `AUTOJUMP_WINDOWS_DATA_DIR` | 自定义历史目录。 |
| `AUTOJUMP_WINDOWS_EXE` | 自定义 PowerShell 集成调用的后端程序。 |

## 导入历史

`autojump-windows --import FILE` 可显式导入 UTF-8 编码的 `权重<TAB>路径` 行。安装器不会导入历史。

## 多终端并发与持久性

- 多个终端写入时使用锁串行化。
- 下一次写入会恢复未完成的日志尾行。
- 过大的历史会自动压缩，并保留并发新增的访问。
- 写入使用操作系统文件缓存，不承诺突然断电时的数据持久性。
