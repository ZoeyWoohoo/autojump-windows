use crate::storage::Entry;
use std::collections::HashSet;
use std::path::Path;

pub fn path_key(path: &str) -> String {
    path.replace('/', "\\").to_lowercase()
}

pub fn is_child(path: &str, parent: &str) -> bool {
    let path = path_key(path);
    let mut prefix = path_key(parent);
    if !prefix.ends_with('\\') {
        prefix.push('\\');
    }
    path.starts_with(&prefix) && path.len() > prefix.len()
}

fn consecutive(path: &str, needles: &[String]) -> bool {
    let components: Vec<_> = path.split(['/', '\\']).collect();
    components.len() >= needles.len()
        && components[components.len() - needles.len()..]
            .iter()
            .zip(needles)
            .all(|(component, needle)| component.contains(needle))
}

fn ordered(path: &str, needles: &[String]) -> bool {
    let mut remaining = path;
    for needle in needles {
        match remaining.find(needle) {
            Some(index) => remaining = &remaining[index + needle.len()..],
            None => return false,
        }
    }
    true
}

fn similarity(left: &str, right: &str) -> f64 {
    let left: Vec<_> = left.chars().collect();
    let right: Vec<_> = right.chars().collect();
    if left.is_empty() && right.is_empty() {
        return 1.0;
    }
    let mut regions = vec![(0, left.len(), 0, right.len())];
    let mut matched = 0;
    while let Some((a_start, a_end, b_start, b_end)) = regions.pop() {
        let mut best = (0, 0, 0);
        let mut previous = vec![0; b_end - b_start + 1];
        for (a, left_char) in left.iter().enumerate().take(a_end).skip(a_start) {
            let mut current = vec![0; previous.len()];
            for (b, right_char) in right.iter().enumerate().take(b_end).skip(b_start) {
                if left_char == right_char {
                    let length = previous[b - b_start] + 1;
                    current[b - b_start + 1] = length;
                    if length > best.2 {
                        best = (a + 1 - length, b + 1 - length, length);
                    }
                }
            }
            previous = current;
        }
        let (a, b, length) = best;
        if length == 0 {
            continue;
        }
        matched += length;
        if a_start < a && b_start < b {
            regions.push((a_start, a, b_start, b));
        }
        if a + length < a_end && b + length < b_end {
            regions.push((a + length, a_end, b + length, b_end));
        }
    }
    (2 * matched) as f64 / (left.len() + right.len()) as f64
}

pub fn ranked<'a>(
    entries: &'a [Entry],
    needles: &[String],
    cwd: &str,
    child: bool,
) -> Vec<&'a Entry> {
    let ignore_case = !needles
        .iter()
        .any(|needle| needle.chars().any(char::is_uppercase));
    let needles: Vec<_> = needles
        .iter()
        .filter(|needle| !needle.is_empty())
        .map(|needle| {
            let needle = needle.replace('/', "\\");
            if ignore_case {
                needle.to_lowercase()
            } else {
                needle
            }
        })
        .collect();
    let cwd_key = path_key(cwd);
    let mut matches = Vec::new();
    for entry in entries {
        if path_key(&entry.path) == cwd_key || (child && !is_child(&entry.path, cwd)) {
            continue;
        }
        let path = entry.path.replace('/', "\\");
        let path = if ignore_case {
            path.to_lowercase()
        } else {
            path
        };
        let priority = if needles.is_empty() || consecutive(&path, &needles) {
            0
        } else if similarity(
            needles.last().unwrap(),
            path.rsplit('\\').next().unwrap_or(&path),
        ) >= 0.6
        {
            1
        } else if ordered(&path, &needles) {
            2
        } else {
            continue;
        };
        matches.push((priority, entry));
    }
    matches.sort_unstable_by(|(a_priority, a), (b_priority, b)| {
        a_priority
            .cmp(b_priority)
            .then_with(|| b.weight.total_cmp(&a.weight))
            .then_with(|| b.path.cmp(&a.path))
    });
    let mut seen = HashSet::new();
    matches
        .into_iter()
        .filter_map(|(_, entry)| seen.insert(path_key(&entry.path)).then_some(entry))
        .collect()
}

pub fn best<'a>(
    entries: &'a [Entry],
    needles: &[String],
    cwd: &str,
    child: bool,
) -> Option<&'a Entry> {
    ranked(entries, needles, cwd, child)
        .into_iter()
        .find(|entry| Path::new(&entry.path).is_dir())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn child_checks_a_path_component_boundary() {
        assert!(is_child("C:\\work\\project", "C:\\work"));
        assert!(!is_child("C:\\worker\\project", "C:\\work"));
        assert!(!is_child("C:\\work", "C:\\work"));
        assert!(is_child("C:\\work", "C:\\"));
        assert!(is_child("\\\\server\\share\\work", "\\\\server\\share"));
    }

    #[test]
    fn sequence_matching_uses_ordered_matching_blocks() {
        assert_eq!(similarity("abcd", "bcde"), 0.75);
        assert_eq!(similarity("", ""), 1.0);
        assert_eq!(similarity("abc", "xyz"), 0.0);
        assert!(similarity("porject", "project") >= 0.6);
    }

    #[test]
    fn match_classes_take_precedence_over_weight() {
        let entries = vec![
            Entry {
                path: "C:\\foo\\bar\\baz".into(),
                weight: 100.0,
            },
            Entry {
                path: "C:\\foo\\baz".into(),
                weight: 1.0,
            },
        ];
        let needles = vec!["foo".into(), "baz".into()];
        assert_eq!(
            ranked(&entries, &needles, "C:\\", false)[0].path,
            "C:\\foo\\baz"
        );
    }
}
