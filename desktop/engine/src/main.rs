//! One local JSON request on stdin, one public UI snapshot on stdout.
//! The shell never receives the keychain entry or raw GitHub token.
mod photos;
mod sync;
mod vault;
use chrono::{DateTime, Local, NaiveDate, SecondsFormat, Timelike, Utc};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use std::{
    collections::BTreeMap,
    fs,
    io::{Read, Write},
    os::unix::{fs::OpenOptionsExt, io::AsRawFd},
    path::{Path, PathBuf},
};

type Result<T> = std::result::Result<T, Box<dyn std::error::Error>>;
#[derive(Default, Serialize, Deserialize)]
struct Db {
    notes: BTreeMap<String, Note>,
    ddays: BTreeMap<String, Day>,
    repo: Option<String>,
    repo_id: Option<u64>,
    marker: Option<String>,
    head: Option<String>,
    validator: Option<(String, String)>,
    verified_at: Option<i64>,
    base: BTreeMap<String, String>,
    #[serde(default)]
    dirty: bool,
    #[serde(default)]
    media_ready: bool,
}
#[derive(Clone, Serialize, Deserialize)]
struct Note {
    row: Value, // Keep iOS and Android attachment references when changing the body.
    date: i64,
    deleted: Option<i64>,
    audio: Option<String>,
    #[serde(default)]
    audio_local: bool,
    #[serde(default)]
    photos: BTreeMap<String, String>,
}
#[derive(Serialize, Deserialize)]
struct Day {
    title: String,
    day: NaiveDate,
}
fn require<'a>(v: &'a Value, key: &str) -> Result<&'a str> {
    v[key]
        .as_str()
        .ok_or_else(|| format!("Missing {key}").into())
}
fn uuid() -> Result<String> {
    let mut b = [0u8; 16];
    getrandom::getrandom(&mut b).map_err(|_| "Randomness unavailable")?;
    b[6] = (b[6] & 15) | 64;
    b[8] = (b[8] & 63) | 128;
    let x = u128::from_be_bytes(b);
    let hex = format!("{x:032X}");
    Ok(format!(
        "{}-{}-{}-{}-{}",
        &hex[..8],
        &hex[8..12],
        &hex[12..16],
        &hex[16..20],
        &hex[20..]
    ))
}
fn valid_id(id: &str) -> bool {
    id.len() == 36
        && id.bytes().enumerate().all(|(i, c)| {
            if [8, 13, 18, 23].contains(&i) {
                c == b'-'
            } else {
                c.is_ascii_hexdigit()
            }
        })
}
fn local(stamp: i64) -> Result<DateTime<Local>> {
    let date = DateTime::<Utc>::from_timestamp_millis(stamp).ok_or("Invalid date")?;
    Ok(date.with_timezone(&Local))
}
fn epoch(day: NaiveDate) -> i32 {
    day.signed_duration_since(NaiveDate::from_ymd_opt(1970, 1, 1).unwrap())
        .num_days() as i32
}
fn iso(stamp: i64) -> Result<String> {
    Ok(local(stamp)?
        .with_timezone(&Utc)
        .to_rfc3339_opts(SecondsFormat::Millis, true))
}
fn save(path: &Path, bytes: &[u8]) -> Result<()> {
    let temp = path.with_extension(format!("{}.tmp", uuid()?));
    let mut f = fs::OpenOptions::new()
        .write(true)
        .create_new(true)
        .mode(0o600)
        .open(&temp)?;
    f.write_all(bytes)?;
    f.sync_all()?;
    fs::rename(&temp, path)?;
    Ok(())
}
fn attachment(home: &Path, name: &str) -> Result<PathBuf> {
    let (id, ext) = name.rsplit_once('.').ok_or("Invalid recording")?;
    if !valid_id(id)
        || (!photos::is_photo(ext)
            && !matches!(
                ext,
                "wav"
                    | "m4a"
                    | "mp3"
                    | "aac"
                    | "caf"
                    | "ogg"
                    | "opus"
                    | "webm"
                    | "mp4"
                    | "flac"
                    | "3gp"
                    | "amr"
                    | "oga"
                    | "aiff"
                    | "m4b"
            ))
    {
        return Err("Invalid recording".into());
    }
    let path = home.join("attachments").join(name);
    if home.join("attachments").is_symlink() || path.is_symlink() {
        return Err("Invalid recording".into());
    }
    Ok(path)
}
impl Note {
    fn text(&self) -> &str {
        self.row["text"].as_str().unwrap_or("")
    }
    fn media_count(&self) -> usize {
        self.row["mediaAttachmentIds"]
            .as_array()
            .map_or(0, Vec::len)
    }

    fn audio_status(&self) -> (&str, Option<&str>) {
        let track = self.row["audioMetadata"]
            .as_array()
            .and_then(|tracks| tracks.first());
        let transcription = track
            .and_then(|item| item["transcription"].as_str())
            .unwrap_or("");
        let status = track
            .and_then(|item| item["transcriptionStatus"].as_str())
            .unwrap_or(if transcription.is_empty() {
                "pending"
            } else {
                "done"
            });
        let error = track.and_then(|item| item["transcriptionError"].as_str());
        (status, error)
    }
}

fn update_audio_status(note: &mut Note, status: &str, error: Option<&str>) -> Result<()> {
    if !matches!(
        status,
        "pending" | "queued" | "processing" | "done" | "silent" | "error"
    ) {
        return Err("Invalid transcription status".into());
    }
    let rec = note.row["audioRecordingIds"][0]
        .as_str()
        .ok_or("Missing audio")?
        .to_string();
    let mut metadata = note.row["audioMetadata"]
        .as_array()
        .cloned()
        .unwrap_or_default();
    if let Some(track) = metadata.iter_mut().find(|item| item["id"] == rec) {
        track["transcriptionStatus"] = json!(status);
        track["transcriptionError"] = match error.filter(|message| !message.is_empty()) {
            Some(message) => json!(message),
            None => Value::Null,
        };
    } else {
        metadata.push(json!({
            "id": rec,
            "transcription": "",
            "transcriptionStatus": status,
            "transcriptionError": error.filter(|message| !message.is_empty()).unwrap_or("")
        }));
    }
    note.row["audioMetadata"] = json!(metadata);
    Ok(())
}
impl Db {
    #[cfg(test)]
    fn update(&mut self, v: &Value, home: &Path) -> Result<()> {
        self.apply(v, home, &mut sync::Downloads::new(home))
    }

    fn apply(&mut self, v: &Value, home: &Path, stage: &mut sync::Downloads<'_>) -> Result<()> {
        let now = Utc::now().timestamp_millis();
        let op = require(v, "op")?;
        match op {
            "save" => {
                let text = require(v, "text")?;
                if text.len() > 1_000_000 {
                    return Err("Note too large".into());
                }
                let requested = v["noteId"].as_str().filter(|s| !s.is_empty());
                let id = match requested {
                    Some(s) => s.to_uppercase(),
                    None => uuid()?,
                };
                let mut note = if requested.is_some() {
                    self.notes
                        .get(&id)
                        .filter(|n| n.deleted.is_none())
                        .cloned()
                        .ok_or("Note no longer available")?
                } else {
                    let stamp = v["date"].as_i64().unwrap_or(now);
                    Note {
                        row: json!({"id":id,"date":iso(stamp)?}),
                        date: stamp,
                        deleted: None,
                        audio: None,
                        audio_local: false,
                        photos: BTreeMap::new(),
                    }
                };
                if let Some(original) = v["ifText"].as_str() {
                    if note.text() != original {
                        return Err("메모가 바뀌었어요. 다시 열어 확인하세요.".into());
                    }
                }
                if let Some(name) = v["transcribedAudio"].as_str() {
                    if note.audio.as_deref() != Some(name)
                        || v["ifText"] != ""
                        || !note.text().is_empty()
                    {
                        return Err("녹음이나 메모가 변경되어 전사문을 덮어쓰지 않았어요.".into());
                    }
                    let rec = note.row["audioRecordingIds"][0]
                        .as_str()
                        .ok_or("Missing audio")?
                        .to_string();
                    let mut metadata = note.row["audioMetadata"]
                        .as_array()
                        .cloned()
                        .unwrap_or_default();
                    if let Some(track) = metadata.iter_mut().find(|item| item["id"] == rec) {
                        track["transcription"] = json!(text);
                        track["transcriptionStatus"] = json!("done");
                        track["transcriptionError"] = Value::Null;
                    } else {
                        metadata.push(json!({"id":rec,"transcription":text,
                            "transcriptionStatus":"done","transcriptionError":Value::Null}));
                    }
                    note.row["audioMetadata"] = json!(metadata);
                }
                if let Some(name) = v["audio"].as_str().filter(|s| !s.is_empty()) {
                    let path = attachment(home, name)?;
                    if name
                        .rsplit_once('.')
                        .is_some_and(|(_, ext)| photos::is_photo(ext))
                        || !path.is_file()
                        || fs::metadata(path)?.len() == 0
                        || note.audio.is_some()
                    {
                        return Err("Invalid or duplicate recording".into());
                    }
                    let rec = name.split('.').next().unwrap().to_uppercase();
                    note.row["audioRecordingIds"] = json!([rec]);
                    if let Some(duration) = v["duration"].as_f64().filter(|n| *n > 0.0) {
                        note.row["audioMetadata"] =
                            json!([{"id":rec,"duration":duration,"transcription":""}]);
                    }
                    note.audio = Some(name.into());
                    note.audio_local = true;
                }
                if let Some(status) = v["audioStatus"].as_str() {
                    update_audio_status(&mut note, status, v["audioError"].as_str())?;
                }
                photos::edit(&mut note, v, stage)?;
                let chars = teum::count(text);
                if teum::teum_note_visible(
                    chars,
                    note.audio.is_some() as i32,
                    note.media_count() as i32,
                    0,
                ) == 0
                {
                    return Err("메모 내용을 입력하세요.".into());
                }
                note.row["text"] = json!(text);
                note.row["charCount"] = json!(chars);
                self.notes.insert(id, note);
                self.dirty = true;
            }
            "trash" | "restore" | "purge" => {
                let id = require(v, "noteId")?.to_uppercase();
                let n = self.notes.get_mut(&id).ok_or("Note not found")?;
                if op == "purge" {
                    if n.deleted.is_none() {
                        return Err("Only trashed notes can be purged".into());
                    }
                    self.notes.remove(&id);
                } else {
                    n.deleted = (op == "trash").then_some(now)
                }
                self.dirty = true;
            }
            "dday" => {
                let day = require(v, "day")?.parse::<NaiveDate>()?;
                let title = require(v, "title")?.trim().to_string();
                if title.is_empty() {
                    return Err("D-Day 이름을 입력하세요.".into());
                }
                let id = match v["dayId"].as_str().filter(|s| !s.is_empty()) {
                    Some(id) if self.ddays.contains_key(id) => id.to_string(),
                    Some(_) => return Err("D-Day not found".into()),
                    None => uuid()?,
                };
                self.ddays.insert(id, Day { title, day });
            }
            "removeDay" => {
                self.ddays.remove(require(v, "dayId")?);
            }
            "state" | "search" => (),
            "connect" | "sync" | "disconnect" => sync::run(self, v, home, stage)?,
            _ => return Err("Unknown operation".into()),
        }
        Ok(())
    }
    fn view(&self, query: &str) -> Result<Value> {
        let now = Local::now();
        let today = epoch(now.date_naive());
        let mut days = vec![];
        let mut voice_days = vec![];
        let mut notes = vec![];
        for (id, n) in &self.notes {
            let day = local(n.date)?.date_naive();
            if n.deleted.is_none() {
                days.push(epoch(day));
                if n.row["audioRecordingIds"]
                    .as_array()
                    .is_some_and(|a| !a.is_empty())
                {
                    voice_days.push(epoch(day));
                }
            }
            let text = n.text();
            let (audio_status, audio_error) = n.audio_status();
            // Both string slices are valid for the entire call.
            if !query.is_empty()
                && unsafe {
                    teum::teum_contains(text.as_ptr(), text.len(), query.as_ptr(), query.len())
                } == 0
            {
                continue;
            }
            notes.push(json!({"id":id,"date":n.date,"day":day.to_string(),"text":text,"deletedAt":n.deleted,
                "photoIds":n.row["mediaAttachmentIds"],"availablePhotos":n.photos.keys().collect::<Vec<_>>(),
                "audio":n.audio,"audioStatus":audio_status,"audioError":audio_error,
                "mediaCount":n.media_count(),"charCount":teum::count(text)}));
        }
        notes.sort_by_key(|n| std::cmp::Reverse(n["date"].as_i64()));
        let mut ddays: Vec<_> = self
            .ddays
            .iter()
            .map(|(id, d)| {
                let diff = teum::teum_dday(today, epoch(d.day));
                let label = match diff.cmp(&0) {
                    std::cmp::Ordering::Equal => "D-Day".to_string(),
                    std::cmp::Ordering::Greater => format!("D-{diff}"),
                    _ => format!("D+{}", -diff),
                };
                json!({"id":id,"title":d.title,"day":d.day.to_string(),"label":label})
            })
            .collect();
        ddays.sort_by_key(|d| d["day"].as_str().unwrap_or_default().to_string());
        let stats = teum::streak(days, today);
        let voice = teum::streak(voice_days, today);
        Ok(
            json!({"notes":notes,"ddays":ddays,"stats":{"voiceStreak":voice[0],"current":stats[0],"longest":stats[1],"slot":teum::teum_day_slot(now.hour() as i32,now.minute() as i32,15)},"repo":self.repo,"pending":self.dirty}),
        )
    }
}
fn handle(v: &Value) -> Result<Value> {
    let home = PathBuf::from(std::env::var_os("TEUM_HOME").ok_or("TEUM_HOME required")?);
    if !home.is_absolute() || home.is_symlink() {
        return Err("Invalid data path".into());
    }
    fs::create_dir_all(home.join("attachments"))?;
    let lock = fs::OpenOptions::new()
        .create(true)
        .truncate(false)
        .write(true)
        .mode(0o600)
        .open(home.join(".lock"))?;
    // Only one desktop process at a time may read-modify-write the journal.
    if unsafe { libc::flock(lock.as_raw_fd(), libc::LOCK_EX) } != 0 {
        return Err("Journal is busy".into());
    }
    let path = home.join("journal.json");
    let mut db: Db = match fs::read(&path) {
        Ok(data) => serde_json::from_slice(&data)
            .map_err(|_| "기존 메모를 읽을 수 없어 변경을 중단했습니다.")?,
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => Db::default(),
        Err(e) => return Err(e.into()),
    };
    if v["op"] == "photo" {
        return photos::get(&db, &home, v);
    }
    let now = Utc::now().timestamp() as f64;
    let old = db.notes.len();
    let mut garbage = vec![];
    db.notes.retain(|_, n| {
        let expired = n
            .deleted
            .is_some_and(|stamp| teum::teum_should_purge(stamp as f64 / 1000., now) != 0);
        if expired {
            garbage.extend(n.audio.clone());
            garbage.extend(n.photos.values().cloned());
        }
        !expired
    });
    if matches!(require(v, "op")?, "save" | "purge" | "connect" | "sync") {
        // Only collect files previously owned by a journal entry. A recorder can
        // still be writing to another file in this directory.
        for n in db.notes.values() {
            garbage.extend(n.photos.values().cloned());
            if v["op"] == "purge" {
                garbage.extend(n.audio.clone());
            }
        }
    }
    let mut stage = sync::Downloads::new(&home);
    db.apply(v, &home, &mut stage)?;
    if v["op"] == "save" {
        stage.install(&db)?;
    }
    if old != db.notes.len() || !matches!(require(v, "op")?, "state" | "search") {
        save(&path, &serde_json::to_vec(&db)?)?;
    }
    stage.finish();
    let used: std::collections::BTreeSet<_> = db
        .notes
        .values()
        .flat_map(|n| n.audio.iter().chain(n.photos.values()))
        .collect();
    for name in garbage {
        if !used.contains(&name) {
            if let Ok(p) = attachment(&home, &name) {
                let _ = fs::remove_file(p);
            }
        }
    }
    db.view(v["query"].as_str().unwrap_or(""))
}
fn main() {
    unsafe {
        libc::umask(0o077);
    }
    let res = serde_json::from_reader(std::io::stdin().lock().take(20_000_000))
        .map_err(|_| "Invalid request".into())
        .and_then(|v| handle(&v));
    println!("{}", res.unwrap_or_else(|e| json!({"error":e.to_string()})));
}

#[cfg(test)]
mod desktop_tests {
    use super::*;
    #[test]
    fn voice_streak_and_late_transcript_protect_local_edits() {
        let root = std::env::temp_dir().join(uuid().unwrap());
        fs::create_dir_all(root.join("attachments")).unwrap();
        let name = format!("{}.wav", uuid().unwrap());
        fs::write(root.join("attachments").join(&name), [1, 2, 3]).unwrap();
        let mut db = Db::default();
        db.update(
            &json!({"op":"save","text":"","audio":name,"duration":301.5}),
            &root,
        )
        .unwrap();
        let id = db.notes.keys().next().unwrap().clone();
        assert_eq!(db.view("").unwrap()["stats"]["voiceStreak"], 1);
        let speech =
            json!({"op":"save","noteId":id,"ifText":"","transcribedAudio":name,"text":"녹음 메모"});
        db.update(&speech, &root).unwrap();
        let track = &db.notes[&id].row["audioMetadata"][0];
        assert_eq!(track["transcription"], "녹음 메모");
        assert_eq!(track["transcriptionStatus"], "done");
        assert_eq!(track["duration"], 301.5);
        db.update(
            &json!({"op":"save","noteId":id,"text":"직접 수정","ifText":"녹음 메모",
                "audioStatus":"error","audioError":"입력 장치를 확인하세요."}),
            &root,
        )
        .unwrap();
        let status = db.view("").unwrap()["notes"][0].clone();
        assert_eq!(status["audioStatus"], "error");
        assert_eq!(status["audioError"], "입력 장치를 확인하세요.");
        db.update(&json!({"op":"save","noteId":id,"text":"직접 수정"}), &root)
            .unwrap();
        assert!(db.update(&speech, &root).is_err());
        assert_eq!(db.notes[&id].text(), "직접 수정");
        db.update(&json!({"op":"trash","noteId":id}), &root)
            .unwrap();
        assert!(db.update(&speech, &root).is_err());
        assert_eq!(db.view("").unwrap()["stats"]["voiceStreak"], 0);
        fs::remove_dir_all(root).unwrap();
    }
}
