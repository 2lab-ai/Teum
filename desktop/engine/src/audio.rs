// Staging belongs to one revision. A rejected merge must not leak recordings or
// remove files which were already installed before this attempt.
use super::*;
use std::os::unix::fs::MetadataExt;

pub(crate) struct Downloads<'a> {
    home: &'a Path,
    staged: BTreeMap<String, PathBuf>,
    added: Vec<(PathBuf, PathBuf)>,
}

fn digest(bytes: &[u8]) -> String {
    format!("{:x}", Sha256::digest(bytes))
}

fn filename(hash: &str, ext: &str) -> Result<String> {
    if hash.len() != 64 || !hash.bytes().all(|c| c.is_ascii_hexdigit()) {
        return Err(MISSING.into());
    }
    let mut id = u128::from_str_radix(&hash[..32], 16)?.to_be_bytes();
    id[6] = (id[6] & 15) | 0x80;
    id[8] = (id[8] & 63) | 0x80;
    let h = format!("{:032X}", u128::from_be_bytes(id));
    Ok(format!(
        "{}-{}-{}-{}-{}.{}",
        &h[..8],
        &h[8..12],
        &h[12..16],
        &h[16..20],
        &h[20..],
        ext
    ))
}

impl<'a> Downloads<'a> {
    pub(crate) fn new(home: &'a Path) -> Self {
        Self {
            home,
            staged: BTreeMap::new(),
            added: Vec::new(),
        }
    }

    fn cached(&self, name: &str, size: u64, hash: &str) -> Result<bool> {
        let path = match self.staged.get(name) {
            Some(p) => p.clone(),
            None => attachment(self.home, name)?,
        };
        if !path.try_exists()? {
            return Ok(false);
        }
        let meta = path.symlink_metadata()?;
        if !meta.is_file()
            || meta.len() != size
            || !digest(&fs::read(path)?).eq_ignore_ascii_case(hash)
        {
            return Err(MISSING.into());
        }
        Ok(true)
    }

    pub(crate) fn fetch(
        &mut self,
        ext: &str,
        size: u64,
        hash: Option<&str>,
        load: impl FnOnce() -> Result<Vec<u8>>,
    ) -> Result<Option<String>> {
        if !(1..=100_000_000).contains(&size) || self.home.join("attachments").is_symlink() {
            return Err(MISSING.into());
        }
        // Unsupported codecs remain referenced in the encrypted row and on GitHub.
        if attachment(self.home, &filename(&"0".repeat(64), ext)?).is_err() {
            return Ok(None);
        }
        if let Some(hash) = hash {
            let name = filename(hash, ext)?;
            if self.cached(&name, size, hash)? {
                return Ok(Some(name));
            }
        }
        let bytes = load()?;
        let actual = digest(&bytes);
        if bytes.len() as u64 != size || hash.is_some_and(|h| !h.eq_ignore_ascii_case(&actual)) {
            return Err(MISSING.into());
        }
        let name = filename(&actual, ext)?;
        if !self.cached(&name, size, &actual)? {
            let path = self
                .home
                .join("attachments")
                .join(format!(".pull-{}", uuid()?));
            let mut out = fs::OpenOptions::new()
                .write(true)
                .create_new(true)
                .mode(0o600)
                .open(&path)?;
            self.staged.insert(name.clone(), path);
            out.write_all(&bytes)?;
            out.sync_all()?;
        }
        Ok(Some(name))
    }

    pub(crate) fn install(&mut self, db: &Db) -> Result<()> {
        let used: std::collections::BTreeSet<_> = db
            .notes
            .values()
            .flat_map(|n| n.audio.iter().chain(n.photos.values()).map(String::as_str))
            .collect();
        for (name, path) in &self.staged {
            if !used.contains(name.as_str()) {
                continue;
            }
            let dest = attachment(self.home, name)?;
            // Hard-link creation fails if anything has appeared at the destination.
            fs::hard_link(path, &dest)?;
            self.added.push((dest, path.clone()));
        }
        Ok(())
    }

    pub(crate) fn finish(&mut self) {
        self.added.clear();
    }
}

impl Drop for Downloads<'_> {
    fn drop(&mut self) {
        for (dest, src) in &self.added {
            if let (Ok(a), Ok(b)) = (dest.symlink_metadata(), src.symlink_metadata()) {
                if a.dev() == b.dev() && a.ino() == b.ino() {
                    let _ = fs::remove_file(dest);
                }
            }
        }
        for path in self.staged.values() {
            let _ = fs::remove_file(path);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn verified_cache_rollback_and_no_overwrite() -> Result<()> {
        let home = std::env::temp_dir().join(uuid()?);
        let folder = home.join("attachments");
        fs::create_dir_all(&folder)?;
        let hash = digest(b"voice");
        let name = filename(&hash, "m4a")?;
        let dest = attachment(&home, &name)?;
        let mut db = Db::default();
        db.notes.insert(
            uuid()?,
            Note {
                row: json!({}),
                date: 0,
                audio: Some(name.clone()),
                audio_local: false,
                photos: BTreeMap::new(),
                deleted: None,
            },
        );
        for keep in [false, true] {
            let mut tx = Downloads::new(&home);
            assert!(tx
                .fetch("m4a", 5, Some(&hash), || Ok(b"other".to_vec()))
                .is_err());
            assert_eq!(
                tx.fetch("m4a", 5, Some(&hash), || Ok(b"voice".to_vec()))?,
                Some(name.clone())
            );
            assert!(!dest.exists());
            tx.install(&db)?;
            assert_eq!(fs::read(&dest)?, b"voice");
            if keep {
                tx.finish();
            }
            drop(tx);
            assert_eq!(dest.exists(), keep);
        }
        let mut tx = Downloads::new(&home);
        assert_eq!(
            tx.fetch("m4a", 5, Some(&hash), || panic!("cache should be reused"))?,
            Some(name)
        );
        fs::write(&dest, b"other")?;
        assert!(tx
            .fetch("m4a", 5, Some(&hash), || panic!("never overwrite"))
            .is_err());
        assert_eq!(fs::read(&dest)?, b"other");
        assert_eq!(fs::read_dir(&folder)?.count(), 1);
        drop(tx);
        fs::remove_dir_all(home)?;
        Ok(())
    }
}
