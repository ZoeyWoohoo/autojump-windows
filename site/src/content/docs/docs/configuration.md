---
title: Data and configuration
description: History location, environment variables, imports, and concurrency behavior.
---

## History location

History defaults to:

```text
%LOCALAPPDATA%\autojump-windows\history.log
```

A new installation starts with empty history. It does not scan Explorer or Quick Access and does not automatically import other tools' data.

## Optional environment variables

Neither variable below is needed for normal installation or use:

| Variable | Purpose |
| --- | --- |
| `AUTOJUMP_WINDOWS_DATA_DIR` | Override the history directory. |
| `AUTOJUMP_WINDOWS_EXE` | Override the backend used by the PowerShell integration. |

## Importing history

`autojump-windows --import FILE` explicitly imports UTF-8 rows in `weight<TAB>path` format. Installers never import history.

## Concurrent terminals and durability

- Concurrent terminals serialize writes.
- Incomplete trailing records are recovered on the next write.
- Large journals are compacted without discarding concurrent visits.
- Writes use the operating system's file cache and do not guarantee persistence across sudden power loss.
