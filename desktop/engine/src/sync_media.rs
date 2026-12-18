//! The Apple encoder represents UUID dictionaries as alternating keys and
//! values. Encrypt image bytes individually and keep captions in the note.
use super::*;

pub(super) const PATH: &str = ".2lab-manifest.json";

#[derive(Default)]
pub(super) struct Manifest {
    by_note: BTreeMap<String, Vec<Value>>,
    overlays: BTreeMap<String, String>,
}

impl Manifest {
    pub(super) fn parse(data: &[u8]) -> Result<Self> {
        let root: Value = serde_json::from_slice(data)?;
        if root["version"] != "1.0.0" {
            return Err(MISSING.into());
        }
        let mut index = Self::default();
        for field in ["noteMediaMap", "textOverlays"] {
            let items = root[field]
                .as_array()
                .filter(|a| a.len() % 2 == 0)
                .ok_or(MISSING)?;
            for pair in items.as_chunks::<2>().0 {
                let id = pair[0]
                    .as_str()
                    .filter(|s| valid_id(s))
                    .ok_or(MISSING)?
                    .to_uppercase();
                if field == "noteMediaMap" {
                    let entries = pair[1].as_array().ok_or(MISSING)?;
                    if index.by_note.insert(id, entries.clone()).is_some() {
                        return Err(MISSING.into());
                    }
                } else {
                    index
                        .overlays
                        .insert(id, pair[1].as_str().ok_or(MISSING)?.to_owned());
                }
            }
        }
        Ok(index)
    }

    fn entries(&self, note: &str, id: &str) -> impl Iterator<Item = &Value> {
        let id = id.to_owned();
        self.by_note
            .get(note)
            .into_iter()
            .flatten()
            .filter(move |entry| {
                entry["attachmentId"]
                    .as_str()
                    .is_some_and(|s| s.eq_ignore_ascii_case(&id))
            })
    }

    pub(super) fn download(
        &self,
        repo: &Git<'_>,
        tree: &BTreeMap<String, String>,
        key: &[u8],
        stage: &mut Downloads<'_>,
        n: &mut Note,
    ) -> Result<()> {
        let note = require(&n.row, "id")?;
        if n.row["mediaAttachmentIds"].is_null() {
            return Ok(());
        }
        for item in n.row["mediaAttachmentIds"].as_array().ok_or(MISSING)? {
            let id = item.as_str().filter(|s| valid_id(s)).ok_or(MISSING)?;
            let mut originals = self
                .entries(note, id)
                .filter(|e| e["version"] == "original");
            let entry = originals.next().ok_or(MISSING)?;
            if originals.next().is_some() {
                return Err(MISSING.into());
            }
            let path = require(entry, "remotePath")?;
            if !path.starts_with("media/") {
                return Err(MISSING.into());
            }
            let sha = tree.get(path).ok_or(MISSING)?;
            let ext = path.rsplit_once('.').ok_or(MISSING)?.1.to_ascii_lowercase();
            if !photos::is_photo(&ext) {
                continue; // Retain video entries without decoding them as images.
            }
            let hash = require(entry, "hash")?;
            let size = entry["fileSize"].as_u64().ok_or(MISSING)?;
            let name = stage
                .fetch(&ext, size, Some(hash), || {
                    crypt(key, repo.blob(sha)?, false)
                })?
                .ok_or(MISSING)?;
            if n.photos.insert(id.to_string(), name).is_some() {
                return Err(MISSING.into());
            }
        }
        Ok(())
    }

    pub(super) fn rebuild(
        &self,
        db: &Db,
        home: &Path,
        mut upload: impl FnMut(&str, Vec<u8>) -> Result<()>,
    ) -> Result<Value> {
        let now = Utc::now().to_rfc3339_opts(SecondsFormat::Secs, true);
        let mut map = vec![];
        let mut overlays = vec![];
        let mut hashes = serde_json::Map::new();
        let mut count = 0usize;
        let mut total = 0u64;
        for (note_id, note) in db
            .notes
            .iter()
            .filter(|(_, n)| n.deleted.is_none() && n.media_count() > 0)
        {
            let mut entries = vec![];
            for item in note.row["mediaAttachmentIds"].as_array().ok_or(MISSING)? {
                let id = item.as_str().filter(|s| valid_id(s)).ok_or(MISSING)?;
                let mut current = self.entries(note_id, id).cloned().collect::<Vec<_>>();
                if !current.iter().any(|e| e["version"] == "original") {
                    let name = note
                        .photos
                        .get(id)
                        .ok_or("기기에 원본 사진이 없어요. 사진을 복원한 뒤 다시 시도하세요.")?;
                    let ext = name.rsplit_once('.').ok_or(MISSING)?.1;
                    if !photos::is_photo(ext) {
                        return Err(MISSING.into());
                    }
                    let bytes = fs::read(attachment(home, name)?)?;
                    let hash = format!("{:x}", Sha256::digest(&bytes));
                    let size = bytes.len();
                    let path = if let Some(entry) = hashes.get(&hash) {
                        require(entry, "remotePath")?.to_string()
                    } else {
                        let path =
                            format!("media/{}/{hash}.{ext}", local(note.date)?.format("%Y/%m"));
                        upload(&path, bytes)?;
                        path
                    };
                    current.push(json!({
                        "attachmentId":id, "version":"original", "hash":hash, "remotePath":path,
                        "originalFileName":format!("{id}.{ext}"), "fileSize":size
                    }));
                }
                for entry in current {
                    let hash = require(&entry, "hash")?;
                    let path = require(&entry, "remotePath")?;
                    let size = entry["fileSize"].as_u64().ok_or(MISSING)?;
                    if !hashes.contains_key(hash) {
                        total = total.checked_add(size).ok_or(MISSING)?;
                    }
                    let info = hashes.entry(hash).or_insert_with(|| {
                        json!({
                            "hash":hash, "remotePath":path, "firstSeenDate":now,
                            "fileSize":size, "referenceCount":0
                        })
                    });
                    info["referenceCount"] =
                        json!(info["referenceCount"].as_u64().ok_or(MISSING)? + 1);
                    count += 1;
                    entries.push(entry);
                }
                if let Some(text) = self.overlays.get(&id.to_uppercase()) {
                    overlays.extend([json!(id), json!(text)]);
                }
            }
            map.extend([json!(note_id), json!(entries)]);
        }
        Ok(json!({
            "version":"1.0.0", "createdAt":now, "updatedAt":now, "noteMediaMap":map,
            "textOverlays":overlays, "hashMap":hashes,
            "stats":{"totalEntries":count, "uniqueFiles":hashes.len(),
                "duplicateReferences":count-hashes.len(), "totalSize":total}
        }))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn repeated_photo_is_one_upload_and_keeps_both_ids() -> Result<()> {
        let home = std::env::temp_dir().join(uuid()?);
        fs::create_dir_all(home.join("attachments"))?;
        let mut db = Db::default();
        let name = format!("{}.png", uuid()?);
        fs::write(attachment(&home, &name)?, b"image")?;
        let (note, a, b) = (uuid()?, uuid()?, uuid()?);
        db.notes.insert(
            note.clone(),
            Note {
                row: json!({"id":note, "mediaAttachmentIds":[a,b]}),
                date: 0,
                deleted: None,
                audio: None,
                audio_local: false,
                photos: BTreeMap::from([(a.clone(), name.clone()), (b.clone(), name)]),
            },
        );
        let mut uploads = vec![];
        let doc = Manifest::default().rebuild(&db, &home, |path, bytes| {
            assert_eq!(bytes, b"image");
            uploads.push(path.to_string());
            Ok(())
        })?;
        assert_eq!(uploads.len(), 1);
        assert_eq!(doc["stats"]["uniqueFiles"], 1);
        assert_eq!(doc["stats"]["duplicateReferences"], 1);
        let decoded = Manifest::parse(&serde_json::to_vec(&doc)?)?;
        for id in [a, b] {
            let entry = decoded.entries(&note, &id).next().ok_or(MISSING)?;
            assert_eq!(entry["remotePath"], uploads[0]);
        }
        let again = decoded.rebuild(&db, &home, |_, _| panic!("unexpected upload"))?;
        assert_eq!(again["noteMediaMap"], doc["noteMediaMap"]);
        fs::remove_dir_all(home)?;
        Ok(())
    }
}
