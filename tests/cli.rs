use std::collections::BTreeMap;
use std::fs;
use std::path::{Path, PathBuf};
use std::process::{Command, Output, Stdio};
use std::sync::Barrier;
use std::sync::atomic::{AtomicU64, Ordering};
use std::time::{Duration, SystemTime, UNIX_EPOCH};

static NEXT_TEMP: AtomicU64 = AtomicU64::new(0);

struct Sandbox {
    root: PathBuf,
    data: PathBuf,
    home: PathBuf,
    cwd: PathBuf,
}

impl Sandbox {
    fn new() -> Self {
        let base = std::env::temp_dir();
        let base = if base.is_absolute() {
            base
        } else {
            std::env::current_dir().unwrap().join(base)
        };
        let stamp = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        let root = loop {
            let counter = NEXT_TEMP.fetch_add(1, Ordering::Relaxed);
            let candidate = base.join(format!(
                "autojump-cli-{}-{stamp}-{counter}",
                std::process::id()
            ));
            match fs::create_dir(&candidate) {
                Ok(()) => break candidate,
                Err(error) if error.kind() == std::io::ErrorKind::AlreadyExists => continue,
                Err(error) => panic!("cannot create sandbox {}: {error}", candidate.display()),
            }
        };
        let sandbox = Self {
            data: root.join("data"),
            home: root.join("home"),
            cwd: root.join("work"),
            root,
        };
        fs::create_dir(&sandbox.home).unwrap();
        fs::create_dir(&sandbox.cwd).unwrap();
        sandbox
    }

    fn dir(&self, relative: &str) -> PathBuf {
        let path: PathBuf = self.root.join(relative).components().collect();
        fs::create_dir_all(&path).unwrap();
        path
    }

    fn command(&self) -> Command {
        let mut command = Command::new(env!("CARGO_BIN_EXE_autojump-windows"));
        command
            .current_dir(&self.cwd)
            .env("AUTOJUMP_WINDOWS_DATA_DIR", &self.data)
            .env("HOME", &self.home)
            .env("USERPROFILE", &self.home)
            .env("APPDATA", self.root.join("appdata"))
            .env("LOCALAPPDATA", self.root.join("localappdata"))
            .env("XDG_DATA_HOME", self.root.join("xdg-data"))
            .env("XDG_CONFIG_HOME", self.root.join("xdg-config"))
            .env("XDG_CACHE_HOME", self.root.join("xdg-cache"))
            .stdin(Stdio::null())
            .stdout(Stdio::piped())
            .stderr(Stdio::piped());
        command
    }

    fn run(&self, args: &[&str]) -> Output {
        self.command()
            .args(args)
            .output()
            .expect("cannot launch CLI")
    }

    fn ok(&self, args: &[&str]) -> String {
        successful(self.run(args))
    }

    fn query(&self, args: &[&str], expected: &Path) {
        assert_eq!(
            self.ok(args).lines().collect::<Vec<_>>(),
            vec![text(expected)]
        );
    }

    fn complete(&self, args: &[&str]) -> Vec<String> {
        let mut command = self.command();
        command.arg("--complete").args(args);
        successful(command.output().unwrap())
            .lines()
            .map(str::to_owned)
            .collect()
    }

    fn add(&self, flag: &str, path: &Path) {
        let output = self.command().arg(flag).arg(path).output().unwrap();
        assert_eq!(successful(output), "", "add must be silent");
    }

    fn import(&self, entries: &[(f64, &Path)], bom: bool) {
        let file = self.root.join("import.txt");
        let mut contents = if bom {
            "\u{feff}".to_owned()
        } else {
            String::new()
        };
        for (weight, path) in entries {
            contents.push_str(&format!("{weight}\t{}\r\n", text(path)));
        }
        fs::write(&file, contents).unwrap();
        successful(self.command().arg("--import").arg(file).output().unwrap());
    }

    fn weights(&self) -> BTreeMap<String, f64> {
        let report = self.ok(&["--stat"]);
        let entries = entries(&report);
        let mut weights = BTreeMap::new();
        for (weight, path) in entries {
            assert!(
                weights.insert(path.clone(), weight).is_none(),
                "duplicate stat entry: {path}"
            );
        }
        weights
    }

    fn weight(&self, path: &Path, expected: f64) {
        let weights = self.weights();
        match weights.get(text(path)) {
            Some(actual) => close(*actual, expected),
            None if expected == 0.0 => {}
            None => panic!("missing entry {} in {weights:?}", path.display()),
        }
    }

    fn adjustment(&self, args: &[&str], expected: f64) {
        let report = self.ok(args);
        assert_eq!(
            report.lines().count(),
            1,
            "unexpected adjustment output: {report:?}"
        );
        let rows = entries(&report);
        assert_eq!(rows.len(), 1, "expected weight<TAB>path: {report:?}");
        assert_eq!(rows[0].1, text(&self.cwd));
        close(rows[0].0, expected);
        self.weight(&self.cwd, expected);
    }

    fn snapshot(&self) -> BTreeMap<PathBuf, Vec<u8>> {
        let mut files = BTreeMap::new();
        collect_files(&self.data, &self.data, &mut files);
        files
    }
}

impl Drop for Sandbox {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.root);
    }
}

fn text(path: &Path) -> &str {
    path.to_str().expect("test path must be UTF-8")
}

fn successful(output: Output) -> String {
    assert!(
        output.status.success(),
        "CLI failed ({:?}); stdout={:?}; stderr={:?}",
        output.status.code(),
        String::from_utf8_lossy(&output.stdout),
        String::from_utf8_lossy(&output.stderr)
    );
    String::from_utf8(output.stdout).expect("stdout must be UTF-8")
}

fn entries(report: &str) -> Vec<(f64, String)> {
    report
        .lines()
        .filter_map(|line| {
            let (weight, path) = line.split_once('\t')?;
            let weight = weight.parse::<f64>().ok()?;
            if !Path::new(path).is_absolute() {
                return None;
            }
            assert!(
                weight.is_finite() && weight >= 0.0,
                "invalid weight: {line:?}"
            );
            Some((weight, path.to_owned()))
        })
        .collect()
}

fn close(actual: f64, expected: f64) {
    assert!(
        (actual - expected).abs() <= 0.011,
        "expected weight {expected}, got {actual}"
    );
}

fn collect_files(base: &Path, directory: &Path, files: &mut BTreeMap<PathBuf, Vec<u8>>) {
    if !directory.exists() {
        return;
    }
    for entry in fs::read_dir(directory).unwrap() {
        let entry = entry.unwrap();
        let kind = entry.file_type().unwrap();
        if kind.is_dir() {
            collect_files(base, &entry.path(), files);
        } else if kind.is_file() {
            files.insert(
                entry.path().strip_prefix(base).unwrap().to_owned(),
                fs::read(entry.path()).unwrap(),
            );
        }
    }
}

fn assert_history_tail_recovery(sandbox: &Sandbox, path: &Path, tail: &[u8]) {
    sandbox.add("--add", path);
    let journal = sandbox.data.join("history.log");
    let committed = fs::read(&journal).unwrap();
    let mut interrupted = committed.clone();
    interrupted.extend_from_slice(tail);
    fs::write(&journal, interrupted).unwrap();

    sandbox.query(&[], path);
    sandbox.weight(path, 10.0);
    sandbox.add("--add", path);
    sandbox.query(&[], path);
    sandbox.weight(path, 10.0_f64.hypot(10.0));
    assert_eq!(sandbox.weights().len(), 1);

    let mut recovered = committed;
    recovered.extend_from_slice(format!("A\t10\t{}\n", text(path)).as_bytes());
    assert_eq!(
        fs::read(&journal).unwrap(),
        recovered,
        "append must discard only the uncommitted tail"
    );
}

#[test]
fn empty_database_has_successful_dot_queries_and_empty_completion() {
    let sandbox = Sandbox::new();
    sandbox.query(&[], Path::new("."));
    sandbox.query(&["nothing-could-match-this"], Path::new("."));
    assert!(sandbox.complete(&[]).is_empty());
    assert!(sandbox.complete(&["nothing-could-match-this"]).is_empty());
    assert!(sandbox.weights().is_empty());
}

#[test]
fn help_version_and_init_do_not_create_data_or_fallback_directories() {
    for flag in ["--help", "-h", "--version", "-v", "--init"] {
        let sandbox = Sandbox::new();
        let output = sandbox.ok(&[flag]);
        assert!(!output.trim().is_empty(), "{flag} should provide output");
        assert!(
            output.contains("autojump-windows"),
            "unexpected {flag}: {output:?}"
        );
        assert!(!sandbox.data.exists(), "{flag} created the data directory");
        for fallback in [
            "appdata",
            "localappdata",
            "xdg-data",
            "xdg-config",
            "xdg-cache",
        ] {
            assert!(
                !sandbox.root.join(fallback).exists(),
                "{flag} created {fallback}"
            );
        }
        assert_eq!(fs::read_dir(&sandbox.home).unwrap().count(), 0);
    }
}

#[test]
fn adding_home_never_increases_its_weight() {
    let sandbox = Sandbox::new();
    for flag in ["--add", "-a", "--add"] {
        sandbox.add(flag, &sandbox.home);
    }
    let output = sandbox
        .command()
        .current_dir(&sandbox.home)
        .args(["--add", "."])
        .output()
        .unwrap();
    assert_eq!(successful(output), "");
    assert!(
        sandbox
            .weights()
            .get(text(&sandbox.home))
            .copied()
            .unwrap_or(0.0)
            == 0.0
    );
    let tracked = sandbox.dir("tracked-not-home");
    sandbox.add("--add", &tracked);
    sandbox.weight(&tracked, 10.0);
}

#[test]
fn add_is_silent_uses_quadratic_weight_and_is_immediately_queryable() {
    let sandbox = Sandbox::new();
    let path = sandbox.dir("tracked-directory");
    sandbox.add("--add", &path);
    sandbox.weight(&path, 10.0);
    sandbox.query(&["tracked-directory"], &path);
    sandbox.add("-a", &path);
    sandbox.weight(&path, 200.0_f64.sqrt());
    sandbox.add("--add", &path);
    sandbox.weight(&path, 300.0_f64.sqrt());
    assert_eq!(sandbox.weights().len(), 1);
}

#[test]
fn relative_add_resolves_against_the_subprocess_cwd() {
    let sandbox = Sandbox::new();
    let path = sandbox.dir("work/relative-target");
    sandbox.add("-a", Path::new("relative-target"));
    sandbox.query(&["relative-target"], &path);
    sandbox.weight(&path, 10.0);
}

#[test]
fn increase_and_decrease_defaults_explicit_amounts_and_zero() {
    let sandbox = Sandbox::new();
    sandbox.adjustment(&["--increase"], 10.0);
    sandbox.adjustment(&["-i", "6"], 136.0_f64.sqrt());
    sandbox.adjustment(&["--increase", "0"], 136.0_f64.sqrt());
    sandbox.adjustment(&["--decrease", "2"], 136.0_f64.sqrt() - 2.0);
    sandbox.adjustment(&["-d"], 0.0);
    sandbox.adjustment(&["-i", "12"], 12.0);
    sandbox.adjustment(&["--decrease", "0"], 12.0);
    sandbox.adjustment(&["-d", "999"], 0.0);
    sandbox.adjustment(&["--increase", "5"], 5.0);
    assert_eq!(sandbox.weights().len(), 1);
    sandbox.adjustment(&["--decrease"], 0.0);
}

#[test]
fn short_increase_uses_default_amount_and_decrease_on_empty_stays_zero() {
    let sandbox = Sandbox::new();
    sandbox.adjustment(&["-i"], 10.0);
    let empty = Sandbox::new();
    empty.adjustment(&["--decrease"], 0.0);
}

#[test]
fn stat_aliases_include_weight_tab_path_rows_and_a_summary() {
    let sandbox = Sandbox::new();
    let first = sandbox.dir("stat-first");
    let second = sandbox.dir("stat-second");
    sandbox.import(&[(12.5, &first), (30.0, &second)], false);
    for flag in ["--stat", "-s"] {
        let report = sandbox.ok(&[flag]);
        let rows = entries(&report);
        assert_eq!(rows.len(), 2, "unexpected stat output: {report:?}");
        for (weight, path) in &rows {
            if path == text(&first) {
                close(*weight, 12.5);
            } else {
                assert_eq!(path, text(&second));
                close(*weight, 30.0);
            }
        }
        let summary = report
            .lines()
            .any(|line| !line.trim().is_empty() && entries(line).is_empty());
        assert!(summary, "stat must include a summary: {report:?}");
    }
}

#[test]
fn suffix_matches_outrank_heavier_fuzzy_and_ordered_substring_matches() {
    let sandbox = Sandbox::new();
    let suffix = sandbox.dir("prefixalpha/postbeta");
    let fuzzy = sandbox.dir("unrelated/beta");
    let anywhere = sandbox.dir("alpha/middle/beta/zzzz");
    sandbox.import(
        &[(1.0, &suffix), (500.0, &fuzzy), (1000.0, &anywhere)],
        false,
    );
    sandbox.query(&["alpha", "beta"], &suffix);
    assert_eq!(
        sandbox.complete(&["alpha", "beta"]),
        vec![text(&suffix), text(&fuzzy), text(&anywhere)]
    );
}

#[test]
fn fuzzy_last_component_ignores_previous_keywords_and_outranks_fallback() {
    let sandbox = Sandbox::new();
    let first = sandbox.dir("elsewhere-one/beta");
    let second = sandbox.dir("elsewhere-two/beta");
    let heavy = sandbox.dir("elsewhere-low/beta");
    let anywhere = sandbox.dir("alpha/betta/zzzz");
    sandbox.import(
        &[
            (2.0, &first),
            (2.0, &second),
            (3.0, &heavy),
            (900.0, &anywhere),
        ],
        false,
    );
    sandbox.query(&["alpha", "betta"], &heavy);
    assert_eq!(
        sandbox.complete(&["alpha", "betta"]),
        vec![text(&heavy), text(&second), text(&first), text(&anywhere)]
    );
}

#[test]
fn fuzzy_sequence_matcher_threshold_includes_point_six_but_not_point_four() {
    let sandbox = Sandbox::new();
    let threshold = sandbox.dir("elsewhere/abcxy");
    let below = sandbox.dir("elsewhere/abxyz");
    let fallback = sandbox.dir("lost/abcde/zzzz");
    sandbox.import(
        &[(2.0, &threshold), (500.0, &below), (900.0, &fallback)],
        false,
    );
    sandbox.query(&["lost", "abcde"], &threshold);
    assert_eq!(
        sandbox.complete(&["lost", "abcde"]),
        vec![text(&threshold), text(&fallback)]
    );
    fs::remove_dir(&threshold).unwrap();
    sandbox.ok(&["--purge"]);
    sandbox.query(&["lost", "abcde"], &fallback);
}

#[test]
fn fallback_requires_keywords_in_order_anywhere_in_the_path() {
    let sandbox = Sandbox::new();
    let first = sandbox.dir("red/middle/blue/zzzz");
    let second = sandbox.dir("red/other/blue/yyyy");
    let heavy = sandbox.dir("red/third/blue/xxxx");
    let reversed = sandbox.dir("blue/middle/red/zzzz");
    sandbox.import(
        &[
            (2.0, &first),
            (2.0, &second),
            (3.0, &heavy),
            (900.0, &reversed),
        ],
        false,
    );
    sandbox.query(&["red", "blue"], &heavy);
    assert_eq!(
        sandbox.complete(&["red", "blue"]),
        vec![text(&heavy), text(&second), text(&first)]
    );
    sandbox.query(&["blue", "red"], &reversed);
}

#[test]
fn weight_then_descending_path_orders_queries_and_completion() {
    let sandbox = Sandbox::new();
    let alpha = sandbox.dir("rank-aaa");
    let middle = sandbox.dir("rank-mmm");
    let omega = sandbox.dir("rank-zzz");
    let heavy = sandbox.dir("rank-bbb");
    sandbox.import(
        &[
            (10.0, &alpha),
            (10.0, &omega),
            (20.0, &heavy),
            (10.0, &middle),
        ],
        false,
    );
    sandbox.query(&["rank"], &heavy);
    assert_eq!(
        sandbox.complete(&["rank"]),
        vec![text(&heavy), text(&omega), text(&middle), text(&alpha)]
    );
    sandbox.import(&[(20.0, &omega)], false);
    sandbox.query(&["rank"], &omega);
}

#[test]
fn lowercase_is_case_insensitive_but_uppercase_enables_smartcase() {
    let sandbox = Sandbox::new();
    let mixed = sandbox.dir("left/TeStMark");
    let lower = sandbox.dir("right/testmark");
    sandbox.import(&[(5.0, &mixed), (50.0, &lower)], false);
    sandbox.query(&["testmark"], &lower);
    assert_eq!(
        sandbox.complete(&["testmark"]),
        vec![text(&lower), text(&mixed)]
    );
    sandbox.query(&["TeStMark"], &mixed);
    assert_eq!(
        sandbox.complete(&["TeStMark"]),
        vec![text(&mixed), text(&lower)]
    );
    sandbox.query(&["TESTMARK"], Path::new("."));
}

#[test]
fn uppercase_in_any_keyword_makes_every_keyword_case_sensitive() {
    let sandbox = Sandbox::new();
    let mixed = sandbox.dir("left/MiXeD/targetword");
    let lower = sandbox.dir("right/mixed/targetword");
    sandbox.import(&[(5.0, &mixed), (50.0, &lower)], false);
    sandbox.query(&["mixed", "targetword"], &lower);
    sandbox.query(&["MiXeD", "targetword"], &mixed);
    assert_eq!(
        sandbox.complete(&["MiXeD", "targetword"]),
        vec![text(&mixed), text(&lower)]
    );
}

#[test]
fn child_only_matches_real_descendants_not_cwd_siblings_or_ancestors() {
    let mut sandbox = Sandbox::new();
    sandbox.cwd = sandbox.dir("scope");
    let direct = sandbox.dir("scope/childmark");
    let nested = sandbox.dir("scope/nested/childmark");
    let prefix_sibling = sandbox.dir("scope-other/childmark");
    let sibling = sandbox.dir("elsewhere/childmark");
    sandbox.import(
        &[
            (10.0, &direct),
            (20.0, &nested),
            (1000.0, &prefix_sibling),
            (900.0, &sibling),
            (800.0, &sandbox.cwd),
            (700.0, &sandbox.root),
        ],
        false,
    );
    sandbox.query(&["--child", "childmark"], &nested);
    assert_eq!(
        sandbox.complete(&["--child", "childmark"]),
        vec![text(&nested), text(&direct)]
    );
    assert_eq!(
        sandbox.complete(&["--child"]),
        vec![text(&nested), text(&direct)]
    );
    sandbox.query(&["--child"], &nested);
    sandbox.query(&["--child", "no-such-descendant"], Path::new("."));
    sandbox.query(&["childmark"], &prefix_sibling);
}

#[test]
fn normal_queries_exclude_cwd_missing_directories_and_regular_files() {
    let mut sandbox = Sandbox::new();
    sandbox.cwd = sandbox.dir("current/pickmark");
    let valid = sandbox.dir("valid/pickmark");
    let missing = sandbox.root.join("missing/pickmark");
    let file_parent = sandbox.dir("file");
    let regular_file = file_parent.join("pickmark");
    fs::write(&regular_file, b"not a directory").unwrap();
    sandbox.import(
        &[
            (1000.0, &sandbox.cwd),
            (900.0, &missing),
            (800.0, &regular_file),
            (10.0, &valid),
        ],
        false,
    );
    sandbox.query(&["pickmark"], &valid);
    sandbox.query(&[], &valid);
    fs::remove_dir(&valid).unwrap();
    sandbox.query(&["pickmark"], Path::new("."));
    sandbox.query(&[], Path::new("."));
}

#[test]
fn unicode_spaces_quotes_and_brackets_round_trip_without_shell_escaping() {
    let sandbox = Sandbox::new();
    let path = sandbox.dir("中文 空格/O'Brien [项目]");
    sandbox.add("--add", &path);
    sandbox.query(&["中文", "O'Brien"], &path);
    sandbox.query(&["[项目]"], &path);
    sandbox.query(&["O'Brien [项目]"], &path);
    assert_eq!(sandbox.complete(&["中文", "[项目]"]), vec![text(&path)]);
    sandbox.weight(&path, 10.0);
}

#[test]
fn option_terminator_allows_leading_dash_keywords() {
    let sandbox = Sandbox::new();
    let path = sandbox.dir("-dash-directory");
    sandbox.add("--add", &path);
    sandbox.query(&["--", "-dash"], &path);
    sandbox.query(&["--", "-dash-directory"], &path);
    assert_eq!(sandbox.complete(&["--", "-dash"]), vec![text(&path)]);
    assert!(!sandbox.run(&["-dash"]).status.success());
    sandbox.weight(&path, 10.0);
    let reserved = sandbox.dir("--help");
    sandbox.add("--add", &reserved);
    sandbox.query(&["--", "--help"], &reserved);
    assert_eq!(sandbox.complete(&["--", "--help"]), vec![text(&reserved)]);
}

#[test]
fn completion_returns_all_full_paths_once_including_nonexistent_imports() {
    let sandbox = Sandbox::new();
    let first = sandbox.dir("complete-one");
    let second = sandbox.dir("complete-two");
    let missing = sandbox.root.join("complete-missing");
    sandbox.import(
        &[
            (10.0, &first),
            (20.0, &second),
            (30.0, &missing),
            (5.0, &first),
            (25.0, &missing),
        ],
        false,
    );
    sandbox.import(&[(10.0, &first), (20.0, &second)], false);
    for keywords in [&[][..], &["complete"][..]] {
        let results = sandbox.complete(keywords);
        assert_eq!(results, vec![text(&missing), text(&second), text(&first)]);
        for result in &results {
            assert!(Path::new(result).is_absolute());
            assert!(
                !result.contains('\t'),
                "completion must not include weights"
            );
        }
        assert_eq!(
            results
                .iter()
                .collect::<std::collections::BTreeSet<_>>()
                .len(),
            results.len()
        );
    }
}

#[test]
fn import_accepts_bom_and_duplicate_imports_merge_by_maximum_weight() {
    let sandbox = Sandbox::new();
    let first = sandbox.dir("导入 路径/first");
    let second = sandbox.dir("import-second");
    sandbox.add("--add", &first);
    sandbox.import(
        &[
            (25.5, &first),
            (3.0, &first),
            (9.0, &second),
            (11.0, &second),
        ],
        true,
    );
    sandbox.weight(&first, 25.5);
    sandbox.weight(&second, 11.0);
    let initial = sandbox.weights();
    sandbox.import(
        &[
            (25.5, &first),
            (3.0, &first),
            (9.0, &second),
            (11.0, &second),
        ],
        true,
    );
    assert_eq!(sandbox.weights(), initial);
    sandbox.import(&[(1.0, &first), (40.0, &second)], false);
    sandbox.weight(&first, 25.5);
    sandbox.weight(&second, 40.0);
    assert_eq!(sandbox.weights().len(), 2);
    sandbox.query(&["first"], &first);
}

#[test]
fn purge_removes_missing_entries_compacts_stale_history_and_allows_new_adds() {
    let sandbox = Sandbox::new();
    let kept = sandbox.dir("purge-kept");
    let removed = sandbox.dir("purged-vanishing-marker");
    sandbox.add("--add", &kept);
    for _ in 0..16 {
        sandbox.add("--add", &removed);
    }
    fs::remove_dir(&removed).unwrap();
    sandbox.query(&["purged-vanishing-marker"], Path::new("."));
    sandbox.ok(&["--purge"]);
    let weights = sandbox.weights();
    assert_eq!(weights.len(), 1);
    sandbox.weight(&kept, 10.0);
    assert!(sandbox.complete(&["purged-vanishing-marker"]).is_empty());
    let marker = b"purged-vanishing-marker";
    for (path, bytes) in sandbox.snapshot() {
        assert!(
            !bytes.windows(marker.len()).any(|window| window == marker),
            "purge left stale path data in {}",
            path.display()
        );
    }
    sandbox.ok(&["--purge"]);
    assert_eq!(sandbox.weights(), weights);
    fs::create_dir(&removed).unwrap();
    sandbox.add("-a", &removed);
    sandbox.query(&["purged-vanishing-marker"], &removed);
    sandbox.weight(&removed, 10.0);
}

#[test]
fn eight_concurrent_processes_add_without_losing_updates() {
    let sandbox = Sandbox::new();
    let path = sandbox.dir("concurrent-target");
    let barrier = Barrier::new(8);
    std::thread::scope(|scope| {
        let mut workers = Vec::new();
        for _ in 0..8 {
            workers.push(scope.spawn(|| {
                let mut command = sandbox.command();
                command.arg("--add").arg(&path);
                barrier.wait();
                assert_eq!(successful(command.output().unwrap()), "");
            }));
        }
        for worker in workers {
            worker.join().expect("concurrent CLI invocation failed");
        }
    });
    sandbox.weight(&path, 800.0_f64.sqrt());
    assert_eq!(sandbox.weights().len(), 1);
    sandbox.query(&["concurrent-target"], &path);
    assert_eq!(sandbox.complete(&["concurrent-target"]), vec![text(&path)]);
}

#[test]
fn absolute_completion_path_selects_exactly_that_directory() {
    let sandbox = Sandbox::new();
    let parent = sandbox.dir("exact-directory");
    let child = sandbox.dir("exact-directory/child");
    sandbox.import(&[(1.0, &parent), (1000.0, &child)], false);
    sandbox.query(&[text(&parent)], &parent);
    let unrecorded = sandbox.dir("unrecorded-directory");
    sandbox.query(&[text(&unrecorded)], &unrecorded);
}

#[test]
fn multiple_keywords_select_the_last_absolute_path_exactly() {
    let sandbox = Sandbox::new();
    let target = sandbox.dir("explicit-target");
    let heavier_child = sandbox.dir("explicit-target/heavier-child");
    let earlier_absolute = sandbox.dir("earlier-absolute-target");
    sandbox.import(
        &[
            (1.0, &target),
            (1000.0, &heavier_child),
            (500.0, &earlier_absolute),
        ],
        false,
    );
    sandbox.query(&["unmatched", "previous-keyword", text(&target)], &target);
    sandbox.query(
        &[text(&earlier_absolute), "unmatched", text(&target)],
        &target,
    );
    let unrecorded = sandbox.dir("unrecorded-explicit-target");
    sandbox.query(
        &["unmatched", "previous-keyword", text(&unrecorded)],
        &unrecorded,
    );
    assert_eq!(sandbox.weights().len(), 3);
}

#[test]
fn invalid_last_absolute_paths_never_fall_back_to_other_directories() {
    let sandbox = Sandbox::new();
    let missing = sandbox.root.join("explicit-missing");
    let missing_fallback = sandbox.dir("explicit-missing-suffix");
    let regular_file = sandbox.root.join("explicit-file");
    fs::write(&regular_file, b"not a directory").unwrap();
    let file_fallback = sandbox.dir("explicit-file-suffix");
    sandbox.import(
        &[(100.0, &missing_fallback), (200.0, &file_fallback)],
        false,
    );
    sandbox.query(&["explicit-missing"], &missing_fallback);
    sandbox.query(&["explicit-file"], &file_fallback);
    for rejected in [&missing, &regular_file] {
        sandbox.query(&[text(rejected)], Path::new("."));
        sandbox.query(
            &["unmatched", "previous-keyword", text(rejected)],
            Path::new("."),
        );
    }
}

#[test]
fn child_absolute_paths_reject_outside_cwd_without_falling_back() {
    let mut sandbox = Sandbox::new();
    sandbox.cwd = sandbox.dir("absolute-scope");
    let inside = sandbox.dir("absolute-scope/child-explicit-target");
    let outside = sandbox.dir("absolute-scope-other/child-explicit-target");
    sandbox.import(
        &[
            (10.0, &inside),
            (1000.0, &outside),
            (900.0, &sandbox.cwd),
            (800.0, &sandbox.root),
        ],
        false,
    );
    sandbox.query(&["--child", "child-explicit-target"], &inside);
    sandbox.query(
        &["--child", "unmatched", "previous-keyword", text(&inside)],
        &inside,
    );
    for rejected in [&outside, &sandbox.cwd, &sandbox.root] {
        sandbox.query(&["--child", text(rejected)], Path::new("."));
        sandbox.query(
            &["--child", "child-explicit-target", text(rejected)],
            Path::new("."),
        );
    }
    let unrecorded = sandbox.dir("absolute-scope/unrecorded-child");
    sandbox.query(&["--child", "unmatched", text(&unrecorded)], &unrecorded);
}

#[test]
fn unterminated_ascii_history_tails_are_ignored_and_repaired_by_add() {
    for complete_format in [true, false] {
        let sandbox = Sandbox::new();
        let path = sandbox.dir("ascii-tail-recovery");
        let tail = if complete_format {
            // All fields are valid, but a record is not committed without a newline.
            format!("A\t1000\t{}", text(&path))
        } else {
            "A\t1000\t".to_owned()
        };
        assert_history_tail_recovery(&sandbox, &path, tail.as_bytes());
    }
}

#[test]
fn incomplete_utf8_history_tail_is_ignored_and_repaired_by_add() {
    let sandbox = Sandbox::new();
    let path = sandbox.dir("utf8-tail-recovery-尾");
    let mut tail = format!("A\t1000\t{}", text(&path)).into_bytes();
    tail.pop();
    assert!(std::str::from_utf8(&tail).is_err());
    assert_history_tail_recovery(&sandbox, &path, &tail);
}

#[test]
fn query_compacts_large_append_history_without_changing_weights() {
    let sandbox = Sandbox::new();
    let first = sandbox.dir("compact-first");
    let second = sandbox.dir("compact-second");
    sandbox.add("--add", &first);
    sandbox.add("--add", &second);
    let journal = sandbox.data.join("history.log");
    let mut history = fs::read(&journal).unwrap();
    let first_record = format!("A\t10\t{}\n", text(&first));
    let second_record = format!("A\t10\t{}\n", text(&second));
    const EXTRA_VISITS: usize = 6_000;
    // Seed 12,000 real append records without launching 12,000 processes.
    for _ in 0..EXTRA_VISITS {
        history.extend_from_slice(first_record.as_bytes());
        history.extend_from_slice(second_record.as_bytes());
    }
    fs::write(&journal, history).unwrap();
    let before = fs::metadata(&journal).unwrap().len();
    let threshold = (256 * 1024).max((text(&first).len() + text(&second).len() + 64) * 4);
    assert!(before > threshold as u64);

    sandbox.query(&["compact-first"], &first);
    let after = fs::metadata(&journal).unwrap().len();
    assert!(
        after < before / 4,
        "query did not compact history: {before} bytes became {after} bytes"
    );
    let expected = 10.0 * ((EXTRA_VISITS + 1) as f64).sqrt();
    let weights = sandbox.weights();
    assert_eq!(weights.len(), 2);
    close(weights[text(&first)], expected);
    close(weights[text(&second)], expected);
    sandbox.add("--add", &first);
    sandbox.add("--add", &second);
    sandbox.weight(&first, expected.hypot(10.0));
    sandbox.weight(&second, expected.hypot(10.0));
}

#[test]
fn add_waits_for_external_database_lock_until_released() {
    let sandbox = Sandbox::new();
    let path = sandbox.dir("locked-add-target");
    sandbox.add("--add", &path);
    let lock = fs::OpenOptions::new()
        .read(true)
        .write(true)
        .open(sandbox.data.join("database.lock"))
        .unwrap();
    lock.lock().unwrap();
    let mut child = sandbox.command().arg("--add").arg(&path).spawn().unwrap();
    // Allow the child to reach the blocked write.
    std::thread::sleep(Duration::from_millis(250));
    let early_status = child.try_wait().unwrap();
    drop(lock);
    assert_eq!(successful(child.wait_with_output().unwrap()), "");
    assert!(
        early_status.is_none(),
        "add exited while the test process still held database.lock: {early_status:?}"
    );
    sandbox.weight(&path, 10.0_f64.hypot(10.0));
    assert_eq!(sandbox.weights().len(), 1);
}

#[test]
fn concurrent_queries_purges_imports_and_adds_preserve_every_visit() {
    let sandbox = Sandbox::new();
    let first = sandbox.dir("mixed-concurrent-first");
    let second = sandbox.dir("mixed-concurrent-second");
    let imported = sandbox.dir("mixed-imported");
    let vanished = sandbox.dir("mixed-vanished");
    sandbox.add("--add", &first);
    sandbox.add("--add", &second);
    sandbox.add("--add", &vanished);
    fs::remove_dir(&vanished).unwrap();
    const INITIAL_EXTRA_VISITS: usize = 2_000;
    let journal = sandbox.data.join("history.log");
    let mut history = fs::read(&journal).unwrap();
    let record = format!("A\t10\t{}\nA\t10\t{}\n", text(&first), text(&second));
    for _ in 0..INITIAL_EXTRA_VISITS {
        history.extend_from_slice(record.as_bytes());
    }
    assert!(history.len() > 256 * 1024);
    fs::write(&journal, history).unwrap();
    let import_file = sandbox.root.join("concurrent-import.txt");
    // Lower weights make max-merge order independent of concurrent visits.
    fs::write(
        &import_file,
        format!(
            "1\t{}\n1\t{}\n7\t{}\n",
            text(&first),
            text(&second),
            text(&imported)
        ),
    )
    .unwrap();
    const ADD_WORKERS: usize = 4;
    const ROUNDS: usize = 8;
    let barrier = Barrier::new(ADD_WORKERS + 3);
    std::thread::scope(|scope| {
        let mut workers = Vec::new();
        for _ in 0..ADD_WORKERS {
            workers.push(scope.spawn(|| {
                barrier.wait();
                for _ in 0..ROUNDS {
                    sandbox.add("--add", &first);
                    sandbox.add("--add", &second);
                }
            }));
        }
        workers.push(scope.spawn(|| {
            barrier.wait();
            for _ in 0..ROUNDS {
                sandbox.query(&["mixed-concurrent-first"], &first);
            }
        }));
        workers.push(scope.spawn(|| {
            barrier.wait();
            for _ in 0..ROUNDS {
                sandbox.ok(&["--purge"]);
            }
        }));
        workers.push(scope.spawn(|| {
            barrier.wait();
            for _ in 0..ROUNDS {
                successful(
                    sandbox
                        .command()
                        .arg("--import")
                        .arg(&import_file)
                        .output()
                        .unwrap(),
                );
            }
        }));
        for worker in workers {
            worker
                .join()
                .expect("mixed concurrent CLI invocation failed");
        }
    });
    let initial_weight = 10.0 * ((INITIAL_EXTRA_VISITS + 1) as f64).sqrt();
    let expected = (0..ADD_WORKERS * ROUNDS).fold(initial_weight, |weight, _| weight.hypot(10.0));
    let weights = sandbox.weights();
    assert_eq!(weights.len(), 3, "unexpected final entries: {weights:?}");
    close(weights[text(&first)], expected);
    close(weights[text(&second)], expected);
    close(weights[text(&imported)], 7.0);
    assert!(!weights.contains_key(text(&vanished)));
}

#[test]
fn completion_returns_only_the_top_nine_ranked_full_paths() {
    let sandbox = Sandbox::new();
    let paths: Vec<_> = (0..12)
        .map(|index| sandbox.dir(&format!("completion-cap-{index:02}")))
        .collect();
    let imported: Vec<_> = paths
        .iter()
        .enumerate()
        .map(|(index, path)| ((index + 1) as f64, path.as_path()))
        .collect();
    sandbox.import(&imported, false);
    let expected: Vec<_> = paths.iter().rev().take(9).map(|path| text(path)).collect();
    assert_eq!(sandbox.complete(&[]), expected);
    assert_eq!(sandbox.complete(&["completion-cap"]), expected);
    assert_eq!(sandbox.weights().len(), 12);
}

#[test]
fn invalid_arguments_fail_without_modifying_an_existing_database() {
    let sandbox = Sandbox::new();
    let path = sandbox.dir("invalid-args-target");
    sandbox.add("--add", &path);
    let baseline = sandbox.snapshot();
    let cases: &[&[&str]] = &[
        &["--unknown-option"],
        &["-x"],
        &["--add"],
        &["-a"],
        &["--import"],
        &["--increase", "-1"],
        &["-i", "1.5"],
        &["--increase", "not-a-number"],
        &[
            "--increase",
            "9999999999999999999999999999999999999999999999999999999999999999999999999999999999999999999999999999",
        ],
        &["--decrease", "-1"],
        &["-d", "1.5"],
        &["--decrease", "NaN"],
        &["--increase", "1", "2"],
        &["--decrease", "1", "2"],
    ];
    for args in cases {
        let output = sandbox.run(args);
        assert!(
            !output.status.success(),
            "invalid arguments succeeded: {args:?}"
        );
        assert_eq!(
            sandbox.snapshot(),
            baseline,
            "invalid arguments changed data: {args:?}"
        );
    }
    let output = sandbox
        .command()
        .arg("--add")
        .arg(&path)
        .arg("--unknown-option")
        .output()
        .unwrap();
    assert!(!output.status.success());
    assert_eq!(
        sandbox.snapshot(),
        baseline,
        "option validation must precede writes"
    );
    sandbox.weight(&path, 10.0);
}

#[test]
fn unknown_options_on_empty_database_do_not_create_the_data_directory() {
    let sandbox = Sandbox::new();
    let output = sandbox.run(&["--unknown-option"]);
    assert!(!output.status.success());
    assert!(!sandbox.data.exists());
    assert_eq!(sandbox.snapshot(), BTreeMap::new());
}
