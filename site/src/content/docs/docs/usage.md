---
title: Usage
description: Commands, Tab completion, matching rules, and weights in autojump-windows.
---

Visit some directories normally first. Every prompt records a visit in this tool's own history.

## Commands

```powershell
cd C:\work\my-project
j project                 # Jump to a matching directory
j work project            # Multiple keywords
jc project                # Jump only to a descendant of the current directory
jo project                # Open a match in File Explorer without changing location
jco project               # Open a descendant in File Explorer
j project<Tab>            # Cycle through full-path candidates
j 'C:\work\my-project'     # Select an exact existing directory
j -- '-leading'           # Treat a leading hyphen as a keyword
```

`<Tab>` means press the Tab key. Paths with spaces, Unicode characters, apostrophes, and brackets are supported. A selected completion uses the exact path, including with multiple keywords.

When splatting arguments, include `--` in one argument array rather than placing it between two splatted arrays.

## Admin commands

```powershell
autojump-windows --stat      # Inspect weights and the database location
autojump-windows --increase  # Increase the current directory's weight
j -d 5                      # Decrease the current directory's weight without jumping
autojump-windows --purge     # Remove missing directories and compact history
autojump-windows --help
```

`autojump-windows --import FILE` explicitly imports history from a file. See [Data and configuration](../configuration/) for the file format.

## Shell integration

- Loading the integration script defines `j`, `jc`, `jo`, `jco`, and native Tab completion. It does not launch the backend or read history during initialization.
- Each prompt records the current directory while preserving your existing prompt and `$LASTEXITCODE`.
- Place the loading line in `$PROFILE` after any prompt or theme initialization. See [Installation](../installation/) for the exact line for your installation method.

## Matching and weights

- Lowercase queries are case-insensitive; uppercase characters enable smartcase.
- Matching prefers trailing directory components, then a similar final component, then ordered substrings in the full path.
- Weights accumulate quadratically, following autojump.
- The home directory is not automatically recorded.
- If nothing matches, your location does not change.

`jc` and `jco` search only descendants of the current directory. `jo` and `jco` open a matching directory in File Explorer without changing the terminal's location.
