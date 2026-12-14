mod matching;
mod storage;

use std::env;
use std::io::{self, Write};
use std::path::Path;
use std::process::ExitCode;
use storage::{Database, absolute_path};

const HELP: &str = "autojump-windows - low-latency directory jumping for PowerShell

Usage: autojump-windows [OPTIONS] [--] [DIRECTORY ...]

  -a, --add DIRECTORY       Record a directory visit (weight 10)
  -i, --increase [WEIGHT]   Increase current directory weight (default 10)
  -d, --decrease [WEIGHT]   Decrease current directory weight (default 15)
  -s, --stat                Show directory weights and database statistics
      --child               Match only descendants of the current directory
      --complete            Print full paths for PowerShell Tab completion
      --init                Print a standalone PowerShell initialization script
      --purge               Remove missing directories and compact history
      --import FILE         Merge UTF-8 weight<TAB>path entries without duplicates
  -v, --version             Show version
  -h, --help                Show help

PowerShell commands: j, jc, jo, jco
Data: %LOCALAPPDATA%\\autojump-windows\\history.log
Override with AUTOJUMP_WINDOWS_DATA_DIR.
";

#[derive(Debug)]
enum Action {
    Query,
    Add(String),
    Increase(f64),
    Decrease(f64),
    Stat,
    Purge,
    Import(String),
    Init,
    Help,
    Version,
}

struct Arguments {
    action: Action,
    child: bool,
    complete: bool,
    needles: Vec<String>,
}

fn set_action(current: &mut Action, next: Action) -> Result<(), String> {
    if !matches!(current, Action::Query) {
        return Err("Only one database operation can be requested".into());
    }
    *current = next;
    Ok(())
}

fn parse_arguments() -> Result<Arguments, String> {
    let mut arguments = Arguments {
        action: Action::Query,
        child: false,
        complete: false,
        needles: Vec::new(),
    };
    let mut values = env::args().skip(1).peekable();
    while let Some(argument) = values.next() {
        if argument == "--" {
            arguments.needles.extend(values);
            break;
        }
        let (option, inline) = argument
            .split_once('=')
            .map_or((argument.as_str(), None), |(option, value)| {
                (option, Some(value))
            });
        match option {
            "--child" | "-c" if inline.is_none() => arguments.child = true,
            "--complete" if inline.is_none() => arguments.complete = true,
            "--init" if inline.is_none() => set_action(&mut arguments.action, Action::Init)?,
            "--help" | "-h" if inline.is_none() => set_action(&mut arguments.action, Action::Help)?,
            "--version" | "-v" if inline.is_none() => {
                set_action(&mut arguments.action, Action::Version)?
            }
            "--stat" | "-s" if inline.is_none() => set_action(&mut arguments.action, Action::Stat)?,
            "--purge" if inline.is_none() => set_action(&mut arguments.action, Action::Purge)?,
            "--add" | "-a" | "--import" => {
                let value = match inline {
                    Some(value) => value.to_owned(),
                    None => values
                        .next()
                        .ok_or_else(|| format!("{option} requires a path"))?,
                };
                if value.is_empty() {
                    return Err(format!("{option} requires a nonempty path"));
                }
                let action = if option == "--import" {
                    Action::Import(value)
                } else {
                    Action::Add(value)
                };
                set_action(&mut arguments.action, action)?;
            }
            "--increase" | "-i" | "--decrease" | "-d" => {
                let decrease = matches!(option, "--decrease" | "-d");
                let value = inline.map(str::to_owned).or_else(|| {
                    values
                        .peek()
                        .filter(|value| !value.starts_with('-'))
                        .map(|_| ())
                        .and_then(|_| values.next())
                });
                let weight = match value {
                    Some(value) => value
                        .parse::<u32>()
                        .map_err(|_| format!("{option} expects a nonnegative integer"))?
                        as f64,
                    None if decrease => 15.0,
                    None => 10.0,
                };
                set_action(
                    &mut arguments.action,
                    if decrease {
                        Action::Decrease(weight)
                    } else {
                        Action::Increase(weight)
                    },
                )?;
            }
            _ if argument.starts_with('-') => return Err(format!("Unknown option: {argument}")),
            _ => arguments.needles.push(argument),
        }
    }
    if !matches!(
        arguments.action,
        Action::Query | Action::Help | Action::Version
    ) && (!arguments.needles.is_empty() || arguments.complete || arguments.child)
    {
        return Err("Database operations cannot be combined with directory queries".into());
    }
    Ok(arguments)
}

fn is_home(path: &str, cwd: &Path) -> bool {
    env::var_os("USERPROFILE")
        .or_else(|| env::var_os("HOME"))
        .and_then(|home| absolute_path(Path::new(&home), cwd).ok())
        .is_some_and(|home| matching::path_key(&home) == matching::path_key(path))
}

fn run() -> Result<(), Box<dyn std::error::Error>> {
    let arguments = parse_arguments().map_err(io::Error::other)?;
    match arguments.action {
        Action::Init => {
            let script = include_str!("../powershell/autojump-windows-init.ps1");
            println!(
                "#requires -Version 5.1\n. {{\n{script}\n}} -ExecutablePath $(if ($env:AUTOJUMP_WINDOWS_EXE) {{ $env:AUTOJUMP_WINDOWS_EXE }} else {{ 'autojump-windows.exe' }})"
            );
            return Ok(());
        }
        Action::Help => {
            print!("{HELP}");
            return Ok(());
        }
        Action::Version => {
            println!("autojump-windows {}", env!("CARGO_PKG_VERSION"));
            return Ok(());
        }
        _ => {}
    }
    let cwd = env::current_dir()?;
    let cwd_text = absolute_path(&cwd, &cwd)?;
    let database = Database::from_environment()?;
    match arguments.action {
        Action::Add(path) => {
            let path = absolute_path(Path::new(&path), &cwd)?;
            if !is_home(&path, &cwd) {
                database.add(&path, 10.0)?;
            }
        }
        Action::Increase(weight) => {
            if is_home(&cwd_text, &cwd) {
                println!("0\t{cwd_text}");
            } else {
                let entry = database.adjust(&cwd_text, weight, false)?;
                println!("{:.2}\t{}", entry.weight, entry.path);
            }
        }
        Action::Decrease(weight) => {
            let entry = database.adjust(&cwd_text, weight, true)?;
            println!("{:.2}\t{}", entry.weight, entry.path);
        }
        Action::Stat => {
            let mut entries = database.entries()?;
            entries.sort_unstable_by(|a, b| {
                a.weight
                    .total_cmp(&b.weight)
                    .then_with(|| a.path.cmp(&b.path))
            });
            let total: f64 = entries.iter().map(|entry| entry.weight).sum();
            let current = entries
                .iter()
                .find(|entry| matching::path_key(&entry.path) == matching::path_key(&cwd_text))
                .map_or(0.0, |entry| entry.weight);
            for entry in &entries {
                println!("{:.2}\t{}", entry.weight, entry.path);
            }
            println!(
                "________________________________________\n\n{total:.2}:\t total weight\n{}:\t number of entries\n{current:.2}:\t current directory weight\n\ndata:\t {}",
                entries.len(),
                database.path().display()
            );
        }
        Action::Purge => println!("Purged {} entries.", database.purge()?),
        Action::Import(path) => println!(
            "Imported {} entries.",
            database.import(Path::new(&path), &cwd)?
        ),
        Action::Query => {
            if !arguments.complete
                && let Some(needle) = arguments.needles.last()
                && Path::new(needle).is_absolute()
            {
                let path = absolute_path(Path::new(needle), &cwd)?;
                if Path::new(&path).is_dir()
                    && (!arguments.child || matching::is_child(&path, &cwd_text))
                {
                    println!("{path}");
                } else {
                    println!(".");
                }
                return Ok(());
            }
            let entries = database.entries()?;
            if arguments.complete {
                let mut stdout = io::BufWriter::new(io::stdout().lock());
                for entry in
                    matching::ranked(&entries, &arguments.needles, &cwd_text, arguments.child)
                        .into_iter()
                        .take(9)
                {
                    writeln!(stdout, "{}", entry.path)?;
                }
            } else {
                println!(
                    "{}",
                    matching::best(&entries, &arguments.needles, &cwd_text, arguments.child)
                        .map_or(".", |entry| entry.path.as_str())
                );
            }
        }
        Action::Init | Action::Help | Action::Version => unreachable!(),
    }
    Ok(())
}

fn main() -> ExitCode {
    match run() {
        Ok(()) => ExitCode::SUCCESS,
        Err(error) => {
            eprintln!("autojump-windows: {error}");
            ExitCode::FAILURE
        }
    }
}
