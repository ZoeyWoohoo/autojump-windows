---
title: 使用方法
description: autojump-windows 的命令、Tab 补全、匹配规则和权重。
---

先正常访问一些目录，每次提示符都会在本工具的历史中记录一次访问。

## 命令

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

`<Tab>` 表示按 Tab 键。支持路径中的空格、中文、单引号和方括号；多关键词下选中补全候选，也会精确使用所选路径。

使用数组展开（splatting）时，将 `--` 放入同一个参数数组，不要放在两个展开数组之间。

## 管理命令

```powershell
autojump-windows --stat      # 查看权重与数据库位置
autojump-windows --increase  # 增加当前目录权重
j -d 5                      # 减少当前目录权重，不跳转
autojump-windows --purge     # 删除已不存在的目录并压缩历史
autojump-windows --help
```

`autojump-windows --import FILE` 可显式从文件导入历史，格式见[数据与配置](../configuration/)。

## Shell 集成

- 加载集成脚本会定义 `j`、`jc`、`jo`、`jco` 和原生 Tab 补全。初始化不会启动后端，也不会读取历史。
- 每次提示符会记录当前目录，同时保留已有提示符和 `$LASTEXITCODE`。
- 将加载行放在 `$PROFILE` 中提示符或主题初始化之后。各安装方式对应的加载行见[安装](../installation/)。

## 匹配与权重

- 小写查询不区分大小写；出现大写字符时启用 smartcase。
- 优先匹配末尾目录组件，其次匹配相似末级目录名，最后匹配完整路径中的有序子串。
- 权重采用 autojump 的平方累计方式。
- 主目录不会自动记录。
- 没有匹配时不会改变当前位置。

`jc` 和 `jco` 只在当前目录的子孙目录中查找。`jo` 和 `jco` 在资源管理器中打开匹配目录，不改变终端位置。
