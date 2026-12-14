use crate::matching::path_key;
use std::collections::BTreeMap;
use std::env;
use std::fs::{self, File, OpenOptions};
use std::io::{self, Read, Seek, SeekFrom, Write};
use std::path::{Component, Path, PathBuf};

#[derive(Clone, Debug)]
pub struct Entry {
    pub path: String,
    pub weight: f64,
}

pub struct Database {
    directory: PathBuf,
}

pub fn absolute_path(path: &Path, cwd: &Path) -> io::Result<String> {
    let absolute = if path.is_absolute() {
        path.to_path_buf()
    } else {
        cwd.join(path)
    };
    let mut normalized = PathBuf::new();
    for component in absolute.components() {
        match component {
            Component::CurDir => {}
            Component::ParentDir => {
                normalized.pop();
            }
            component => normalized.push(component.as_os_str()),
        }
    }
    let path = normalized
        .into_os_string()
        .into_string()
        .map_err(|_| io::Error::other("Directory path is not valid Unicode"))?;
    if path.contains(['\t', '\r', '\n', '\0']) {
        return Err(io::Error::other(
            "Directory path contains a control character",
        ));
    }
    Ok(path)
}

impl Database {
    pub fn from_environment() -> io::Result<Self> {
        let directory = match env::var_os("AUTOJUMP_WINDOWS_DATA_DIR") {
            Some(directory) if !directory.is_empty() => PathBuf::from(directory),
            _ => env::var_os("LOCALAPPDATA")
                .or_else(|| env::var_os("APPDATA"))
                .map(|home| PathBuf::from(home).join("autojump-windows"))
                .ok_or_else(|| {
                    io::Error::other("LOCALAPPDATA is not set; set AUTOJUMP_WINDOWS_DATA_DIR")
                })?,
        };
        Ok(Self { directory })
    }

    pub fn path(&self) -> PathBuf {
        self.directory.join("history.log")
    }

    fn lock(&self) -> io::Result<File> {
        fs::create_dir_all(&self.directory)?;
        let file = OpenOptions::new()
            .read(true)
            .write(true)
            .create(true)
            .truncate(false)
            .open(self.directory.join("database.lock"))?;
        file.lock()?;
        Ok(file)
    }

    fn read_bytes_unlocked(&self) -> io::Result<Vec<u8>> {
        let mut bytes = Vec::new();
        match File::open(self.path()) {
            Ok(mut file) => {
                file.read_to_end(&mut bytes)?;
            }
            Err(error) if error.kind() == io::ErrorKind::NotFound => {}
            Err(error) => return Err(error),
        }
        Ok(bytes)
    }

    fn parse_history(bytes: &[u8]) -> io::Result<BTreeMap<String, Entry>> {
        let committed_len = bytes
            .iter()
            .rposition(|&byte| byte == b'\n')
            .map_or(0, |index| index + 1);
        let text = std::str::from_utf8(&bytes[..committed_len])
            .map_err(|error| io::Error::new(io::ErrorKind::InvalidData, error))?;
        let mut entries = BTreeMap::<String, Entry>::new();
        for (index, line) in text.lines().enumerate() {
            let mut columns = line.splitn(3, '\t');
            let operation = columns.next().unwrap_or("");
            let weight = columns
                .next()
                .and_then(|weight| weight.parse::<f64>().ok())
                .filter(|weight| weight.is_finite() && *weight >= 0.0);
            let path = columns.next().filter(|path| !path.is_empty());
            let (Some(weight), Some(path)) = (weight, path) else {
                return Err(io::Error::other(format!(
                    "Invalid directory history at line {}",
                    index + 1
                )));
            };
            let entry = entries.entry(path_key(path)).or_insert_with(|| Entry {
                path: path.into(),
                weight: 0.0,
            });
            entry.weight = match operation {
                "A" => entry.weight.hypot(weight),
                "D" => (entry.weight - weight).max(0.0),
                "S" => weight,
                _ => {
                    return Err(io::Error::other(format!(
                        "Unknown directory history operation at line {}",
                        index + 1
                    )));
                }
            };
        }
        Ok(entries)
    }

    fn should_compact(journal_len: usize, entries: &BTreeMap<String, Entry>) -> bool {
        let snapshot_size = entries.values().fold(0usize, |size, entry| {
            size.saturating_add(entry.path.len().saturating_add(32))
        });
        journal_len > (256 * 1024).max(snapshot_size.saturating_mul(4))
    }

    pub fn entries(&self) -> io::Result<Vec<Entry>> {
        if !self.directory.exists() {
            return Ok(Vec::new());
        }
        let lock = self.lock()?;
        let bytes = self.read_bytes_unlocked()?;
        drop(lock);
        let journal_len = bytes.len();
        let mut entries = Self::parse_history(&bytes)?;
        if Self::should_compact(journal_len, &entries) {
            let _lock = self.lock()?;
            // Replacement must include additions committed after the initial snapshot.
            let latest = self.read_bytes_unlocked()?;
            if latest != bytes {
                entries = Self::parse_history(&latest)?;
            }
            if Self::should_compact(latest.len(), &entries) {
                self.replace_unlocked(&entries)?;
            }
        }
        Ok(entries.into_values().collect())
    }

    pub fn add(&self, path: &str, weight: f64) -> io::Result<()> {
        let _lock = self.lock()?;
        self.append_unlocked("A", path, weight)
    }

    fn append_unlocked(&self, operation: &str, path: &str, weight: f64) -> io::Result<()> {
        let record = format!("{operation}\t{weight}\t{path}\n");
        let mut file = OpenOptions::new()
            .read(true)
            .write(true)
            .create(true)
            .truncate(false)
            .open(self.path())?;
        let mut length = file.metadata()?.len();
        if length > 0 {
            file.seek(SeekFrom::Start(length - 1))?;
            let mut last = [0u8; 1];
            file.read_exact(&mut last)?;
            if last[0] != b'\n' {
                let mut end = length - 1;
                let mut buffer = [0u8; 4096];
                length = loop {
                    if end == 0 {
                        break 0;
                    }
                    let start = end.saturating_sub(buffer.len() as u64);
                    let chunk = &mut buffer[..(end - start) as usize];
                    file.seek(SeekFrom::Start(start))?;
                    file.read_exact(chunk)?;
                    if let Some(index) = chunk.iter().rposition(|&byte| byte == b'\n') {
                        break start + index as u64 + 1;
                    }
                    end = start;
                };
                file.set_len(length)?;
            }
        }
        file.seek(SeekFrom::End(0))?;
        if let Err(error) = file.write_all(record.as_bytes()) {
            let _ = file.set_len(length);
            return Err(error);
        }
        Ok(())
    }

    pub fn adjust(&self, path: &str, weight: f64, decrease: bool) -> io::Result<Entry> {
        let _lock = self.lock()?;
        let entries = Self::parse_history(&self.read_bytes_unlocked()?)?;
        let old = entries
            .get(&path_key(path))
            .map_or(0.0, |entry| entry.weight);
        let new = if decrease {
            (old - weight).max(0.0)
        } else {
            old.hypot(weight)
        };
        self.append_unlocked(if decrease { "D" } else { "A" }, path, weight)?;
        Ok(Entry {
            path: path.into(),
            weight: new,
        })
    }

    fn replace_unlocked(&self, entries: &BTreeMap<String, Entry>) -> io::Result<()> {
        let temporary = self
            .directory
            .join(format!("history.{}.tmp", std::process::id()));
        let result = (|| {
            let mut file = File::create(&temporary)?;
            for entry in entries.values() {
                writeln!(file, "S\t{}\t{}", entry.weight, entry.path)?;
            }
            drop(file);
            fs::rename(&temporary, self.path())
        })();
        if result.is_err() {
            let _ = fs::remove_file(temporary);
        }
        result
    }

    pub fn purge(&self) -> io::Result<usize> {
        let invalid: BTreeMap<String, f64> = self
            .entries()?
            .into_iter()
            .filter(|entry| !Path::new(&entry.path).is_dir())
            .map(|entry| (path_key(&entry.path), entry.weight))
            .collect();
        let _lock = self.lock()?;
        let mut entries = Self::parse_history(&self.read_bytes_unlocked()?)?;
        let old_len = entries.len();
        entries.retain(|key, entry| {
            invalid
                .get(key)
                .is_none_or(|weight| entry.weight != *weight)
        });
        self.replace_unlocked(&entries)?;
        Ok(old_len - entries.len())
    }

    pub fn import(&self, source: &Path, cwd: &Path) -> io::Result<usize> {
        let text = fs::read_to_string(source)?;
        let mut imported = Vec::new();
        for (index, line) in text.trim_start_matches('\u{feff}').lines().enumerate() {
            if line.trim().is_empty() {
                continue;
            }
            let Some((weight, path)) = line.split_once('\t') else {
                return Err(io::Error::other(format!(
                    "Invalid import at line {}",
                    index + 1
                )));
            };
            let weight = weight
                .parse::<f64>()
                .ok()
                .filter(|weight| weight.is_finite() && *weight >= 0.0)
                .ok_or_else(|| {
                    io::Error::other(format!("Invalid import weight at line {}", index + 1))
                })?;
            imported.push(Entry {
                path: absolute_path(Path::new(path), cwd)?,
                weight,
            });
        }
        let count = imported.len();
        let _lock = self.lock()?;
        let mut entries = Self::parse_history(&self.read_bytes_unlocked()?)?;
        for entry in imported {
            entries
                .entry(path_key(&entry.path))
                .and_modify(|existing| existing.weight = existing.weight.max(entry.weight))
                .or_insert(entry);
        }
        self.replace_unlocked(&entries)?;
        Ok(count)
    }
}
