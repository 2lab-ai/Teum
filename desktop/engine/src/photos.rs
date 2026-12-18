//! Attachments are addressed by note and attachment IDs, never raw paths.
use super::*;
use base64::{engine::general_purpose::STANDARD, Engine};

pub(crate) fn is_photo(ext: &str) -> bool {
    matches!(
        ext,
        "png" | "jpeg" | "jpg" | "webp" | "gif" | "heic" | "heif"
    )
}

pub(crate) fn get(db: &Db, home: &Path, request: &Value) -> Result<Value> {
    let note = require(request, "noteId")?;
    let photo = require(request, "photoId")?;
    let name = db
        .notes
        .get(note)
        .filter(|n| n.deleted.is_none())
        .and_then(|n| n.photos.get(photo))
        .ok_or("첨부 이미지를 찾을 수 없어요.")?;
    let (_, ext) = name.rsplit_once('.').ok_or("Invalid image")?;
    let path = attachment(home, name)?;
    if !is_photo(ext) || !path.is_file() || path.metadata()?.len() > 32_000_000 {
        return Err("이미지를 미리 볼 수 없어요.".into());
    }
    let mime = if ext == "jpg" { "jpeg" } else { ext };
    let encoded = STANDARD.encode(fs::read(path)?);
    Ok(json!({"image":format!("data:image/{mime};base64,{encoded}")}))
}

pub(crate) fn edit(note: &mut Note, v: &Value, stage: &mut sync::Downloads<'_>) -> Result<()> {
    let new = v["images"].as_array().map_or(&[][..], Vec::as_slice);
    let removed = v["removePhotos"].as_array().map_or(&[][..], Vec::as_slice);
    if new.is_empty() && removed.is_empty() {
        return Ok(());
    }
    let mut ids = note.row["mediaAttachmentIds"]
        .as_array()
        .cloned()
        .unwrap_or_default();
    if v["noteId"].is_string() && v["ifPhotos"].as_array() != Some(&ids) {
        return Err("첨부 목록이 변경되었어요. 메모를 다시 열어 주세요.".into());
    }
    let mut meta = note.row["mediaMetadata"]
        .as_array()
        .cloned()
        .unwrap_or_default();
    for item in removed {
        let id = item.as_str().ok_or("Invalid image")?;
        note.photos.remove(id).ok_or("이미지를 찾을 수 없어요.")?;
        ids.retain(|value| value != item);
        meta.retain(|value| &value["id"] != item);
    }
    if !new.is_empty() && ids.len() + new.len() > 10 {
        return Err("이미지를 10장까지 첨부할 수 있어요.".into());
    }
    for item in new {
        let data = STANDARD.decode(item.as_str().ok_or("Invalid image")?)?;
        if data.len() < 45
            || data.len() > 12_000_000
            || !data.starts_with(b"\x89PNG\r\n\x1a\n\0\0\0\rIHDR")
            || !data.ends_with(b"IEND\xaeB\x60\x82")
        {
            return Err("올바른 PNG 이미지가 아니에요.".into());
        }
        let file = stage
            .fetch("png", data.len() as u64, None, || Ok(data))?
            .ok_or("이미지를 저장할 수 없어요.")?;
        let id = uuid()?;
        ids.push(json!(id));
        meta.push(json!({"id":id,"type":"image","mimeType":"image/png",
            "createdAt":iso(Utc::now().timestamp_millis())?}));
        note.photos.insert(id, file);
    }
    note.row["mediaCount"] = json!(ids.len());
    note.row["mediaAttachmentIds"] = json!(ids);
    note.row["mediaMetadata"] = json!(meta);
    Ok(())
}

// Mobile metadata is keyed by attachment ID, so a conflict copy needs new
// identities even if it shares a cached file with the original on this device.
pub(crate) fn fork(note: &mut Note) -> Result<()> {
    if note.media_count() == 0 {
        return Ok(());
    }
    let mut ids = Vec::new();
    let mut photos = BTreeMap::new();
    let mut meta = note.row["mediaMetadata"]
        .as_array()
        .cloned()
        .unwrap_or_default();
    for item in note.row["mediaAttachmentIds"]
        .as_array()
        .ok_or("Invalid attachment list")?
    {
        let old = item.as_str().ok_or("Invalid image")?;
        let file = note
            .photos
            .get(old)
            .ok_or("원본 파일이 없는 첨부는 모바일에서 먼저 동기화하세요.")?;
        let id = uuid()?;
        if let Some(info) = meta.iter_mut().find(|info| info["id"] == old) {
            info["id"] = json!(id);
        }
        ids.push(json!(id));
        photos.insert(id, file.clone());
    }
    note.row["mediaAttachmentIds"] = json!(ids);
    note.row["mediaMetadata"] = json!(meta);
    note.photos = photos;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn image_only_roundtrip_and_stale_edit() -> Result<()> {
        let home = std::env::temp_dir().join(uuid()?);
        fs::create_dir_all(home.join("attachments"))?;
        let mut db = Db::default();
        let png = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=";
        let mut stage = sync::Downloads::new(&home);
        db.apply(
            &json!({"op":"save","text":"","images":[png]}),
            &home,
            &mut stage,
        )?;
        stage.install(&db)?;
        stage.finish();
        drop(stage);
        let view = db.view("")?;
        let row = &view["notes"][0];
        let request = json!({"noteId":row["id"],"photoId":row["photoIds"][0]});
        assert_eq!(row["mediaCount"], 1);
        assert_eq!(
            get(&db, &home, &request)?["image"],
            format!("data:image/png;base64,{png}")
        );
        let mut copy = db.notes.values().next().unwrap().clone();
        fork(&mut copy)?;
        let new_id = require(&copy.row["mediaMetadata"][0], "id")?;
        assert!(copy.photos.contains_key(new_id));
        assert_ne!(row["photoIds"][0], new_id);
        let mut change = json!({"op":"save","noteId":row["id"],"text":"caption",
            "removePhotos":row["photoIds"],"ifPhotos":[]});
        assert!(db.update(&change, &home).is_err());
        change["ifPhotos"] = row["photoIds"].clone();
        db.update(&change, &home)?;
        assert!(get(&db, &home, &request).is_err());
        assert_eq!(db.view("")?["notes"][0]["mediaCount"], 0);
        assert!(db
            .update(&json!({"op":"save","text":"","images":["invalid"]}), &home)
            .is_err());
        fs::remove_dir_all(home)?;
        Ok(())
    }
}
