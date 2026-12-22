//! Exercise the JSON entry point and real journal, codecs, and attachment staging.
//! This test-only transport and vault never open a socket or the system keychain.
use super::*;
use base64::{engine::general_purpose::STANDARD, Engine};
use std::cell::RefCell;
use zeroize::Zeroizing;

const TOKEN: &str = "synthetic_teum_fixture";
const CONTENTS_TOKEN: &str = "synthetic_contents_only";
const NEW_TOKEN: &str = "synthetic_replacement";
const WORDS: &str = "합성 음성 전사문";
const ERROR: &str = "합성 음성 오류";
const BODY: &str = "제목은 그대로";
const MARKER: &str = ".2lab-backup.json";
const IMAGE: &str =
    "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=";
// A one-channel PCM WAV with four 16-bit samples.
const AUDIO: &[u8] = b"RIFF,\0\0\0WAVEfmt \x10\0\0\0\x01\0\x01\0\x40\x1f\0\0\x80\x3e\0\0\x02\0\x10\0data\x08\0\0\0\0\0\xff\x7f\0\0\0\x80";

thread_local! {
    static DEVICE: RefCell<PathBuf> = RefCell::default();
    static REMOTE: RefCell<Remote> = RefCell::default();
    static KEYS: RefCell<BTreeMap<PathBuf, Zeroizing<Vec<u8>>>> = RefCell::default();
}

pub(super) fn home() -> PathBuf {
    DEVICE.with_borrow(Clone::clone)
}

pub(super) mod vault {
    use super::*;

    pub(crate) fn set(bytes: &[u8]) -> Result<()> {
        KEYS.with_borrow_mut(|keys| keys.insert(home(), Zeroizing::new(bytes.to_vec())));
        Ok(())
    }

    pub(crate) fn get() -> Result<Zeroizing<Vec<u8>>> {
        KEYS.with_borrow(|keys| {
            keys.get(&home())
                .cloned()
                .ok_or("No test credentials".into())
        })
    }

    pub(crate) fn clear() -> Result<()> {
        KEYS.with_borrow_mut(|keys| keys.remove(&home()));
        Ok(())
    }
}

struct Device(PathBuf);
impl Device {
    fn new() -> Result<Self> {
        let path = std::env::temp_dir().join(uuid()?);
        fs::create_dir(&path)?;
        fs::create_dir(path.join("attachments"))?;
        Ok(Self(path))
    }

    fn call(&self, request: &Value) -> Result<Value> {
        DEVICE.set(self.0.clone());
        handle(request)
    }

    fn rejected(&self, request: &Value) -> Result<()> {
        let journal = self.0.join("journal.json");
        let before = fs::read(&journal).ok();
        let writes = REMOTE.with_borrow(|r| r.writes);
        let err = self
            .call(request)
            .expect_err("Rejected setup changed the device");
        assert!(!err.to_string().contains(TOKEN));
        assert_eq!(fs::read(journal).ok(), before);
        assert_eq!(REMOTE.with_borrow(|r| r.writes), writes);
        assert!(vault::get().is_err());
        assert_eq!(fs::read_dir(self.0.join("attachments"))?.count(), 0);
        Ok(())
    }

    fn login(&self) -> Result<Vec<u8>> {
        DEVICE.set(self.0.clone());
        Ok(vault::get()?.to_vec())
    }

    // A refused token must leave a connected device exactly as it was.
    fn keeps_login(&self, token: &str, expected: &str) -> Result<()> {
        let journal = self.0.join("journal.json");
        let before = (self.login()?, fs::read(&journal)?);
        let writes = REMOTE.with_borrow(|r| r.writes);
        let reply = error_reply(
            self.call(&json!({"op":"githubToken","token":token}))
                .expect_err("Accepted a token for another backup"),
        );
        let err = require(&reply, "error")?;
        assert!(err.contains(expected), "{err}");
        assert!(!err.contains(token) && !err.contains(TOKEN));
        assert!(reply.get("code").is_none());
        assert_eq!((self.login()?, fs::read(&journal)?), before);
        assert_eq!(REMOTE.with_borrow(|r| r.writes), writes);
        Ok(())
    }
}

impl Drop for Device {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.0);
    }
}

#[derive(Default)]
struct Remote {
    info: Value,
    head: String,
    commits: BTreeMap<String, String>,
    trees: BTreeMap<String, BTreeMap<String, String>>,
    blobs: BTreeMap<String, Vec<u8>>,
    writes: usize,
    deny: bool,
    create_status: Option<u16>,
    consistency_failures: usize,
    ref_failures: usize,
    post_count: usize,
    user_id: Option<u64>,
    login: Option<&'static str>,
    revoked: bool,
    denial_header: Option<&'static str>,
    deny_contents: bool,
    lose_patch_ack: bool,
}

impl Remote {
    fn files(&self) -> &BTreeMap<String, String> {
        &self.trees[&self.commits[&self.head]]
    }

    fn respond(&mut self, req: &ureq::Request, payload: Option<Value>) -> (u16, Value) {
        let path = req.url().strip_prefix("https://api.github.com").unwrap();
        assert_eq!(req.header("Accept"), Some("application/vnd.github+json"));
        assert!(!path.contains(TOKEN));
        let contents_only =
            req.header("Authorization") == Some(&format!("Bearer {CONTENTS_TOKEN}"));
        let replacement = req.header("Authorization") == Some(&format!("Bearer {NEW_TOKEN}"));
        let original =
            !self.revoked && req.header("Authorization") == Some(&format!("Bearer {TOKEN}"));
        if !contents_only && !replacement && !original {
            return (401, Value::Null);
        }
        if self.deny {
            return (403, Value::Null);
        }
        let body = payload.unwrap_or_default();
        let method = req.method();
        if method != "GET" {
            self.writes += 1;
        }
        let sha = format!("{:040x}", self.writes);
        match (method, path) {
            ("GET", "/user") => {
                return (
                    200,
                    json!({"login":self.login.unwrap_or("tester"),"id":self.user_id.unwrap_or(17)}),
                )
            }
            (
                "GET",
                "/user/repos?visibility=private&affiliation=owner&sort=updated&per_page=100&page=1",
            ) => {
                return (
                    200,
                    if self.info.is_null() {
                        json!([])
                    } else {
                        json!([self.info])
                    },
                );
            }
            ("POST", "/user/repos") => {
                self.post_count += 1;
                if contents_only {
                    return (403, Value::Null);
                }
                if !self.info.is_null() {
                    // A refused name is an attempt, not a write.
                    self.writes -= 1;
                    return (422, json!({"message":"name already exists"}));
                }
                if let Some(status) = self.create_status {
                    return (
                        status,
                        json!({"message":"Resource not accessible by integration"}),
                    );
                }
                assert_eq!(body["private"], true);
                assert_eq!(body["auto_init"], true);
                let name = body["name"].as_str().unwrap();
                assert!(name.starts_with("mono-backup-"));
                self.info = json!({"id":314,"full_name":format!("tester/{name}"),"private":true,
                    "owner":{"login":"tester","id":17},"permissions":{"push":true},"default_branch":"trunk"});
                let initial = "0".repeat(40);
                // GitHub's auto_init creates a README which later commits must preserve.
                let readme = "f".repeat(40);
                self.blobs
                    .insert(readme.clone(), b"# New repository".to_vec());
                self.trees.insert(
                    initial.clone(),
                    BTreeMap::from([("README.md".to_string(), readme)]),
                );
                self.commits.insert(sha.clone(), initial);
                self.head = sha;
                return (201, self.info.clone());
            }
            _ => {}
        }
        if method == "GET" && path.starts_with("/repos/") && self.consistency_failures > 0 {
            self.consistency_failures -= 1;
            return (404, json!({"message":"Repository is being initialized"}));
        }
        let prefix = format!("/repos/{}", self.info["full_name"].as_str().unwrap());
        let suffix = path.strip_prefix(&prefix).expect("Unexpected repository");
        let response = match (method, suffix) {
            ("GET", "") => self.info.clone(),
            ("GET", "/contents/.2lab-backup.json") => {
                let Some(id) = self.files().get(MARKER) else {
                    return (404, Value::Null);
                };
                json!({"type":"file","size":self.blobs[id].len(),"sha":id})
            }
            ("GET", "/git/ref/heads/trunk") if self.ref_failures > 0 => {
                self.ref_failures -= 1;
                return (409, json!({"message":"Git Repository is empty."}));
            }
            ("GET", "/git/ref/heads/trunk") => json!({"object":{"sha":self.head}}),
            ("GET", "/commits?per_page=1") => json!([{"sha":self.head}]),
            ("GET", s) if s.starts_with("/git/commits/") => {
                let id = s.strip_prefix("/git/commits/").unwrap();
                json!({"tree":{"sha":self.commits[id]},"parents":[]})
            }
            ("GET", s) if s.starts_with("/git/trees/") => {
                let id = s
                    .strip_prefix("/git/trees/")
                    .unwrap()
                    .strip_suffix("?recursive=1")
                    .unwrap();
                let rows: Vec<_> = self.trees[id]
                    .iter()
                    .map(|(path, sha)| json!({"type":"blob","mode":"100644","path":path,"sha":sha}))
                    .collect();
                json!({"truncated":false,"tree":rows})
            }
            ("GET", s) if s.starts_with("/git/blobs/") => {
                let blob = &self.blobs[s.strip_prefix("/git/blobs/").unwrap()];
                json!({"encoding":"base64","content":STANDARD.encode(blob),"size":blob.len()})
            }
            ("POST", "/git/blobs") if self.deny_contents => return (403, Value::Null),
            ("POST", "/git/blobs") => {
                assert_eq!(body["encoding"], "base64");
                let bytes = STANDARD.decode(body["content"].as_str().unwrap()).unwrap();
                self.blobs.insert(sha.clone(), bytes);
                json!({"sha":sha})
            }
            ("POST", "/git/trees") => {
                assert_eq!(body["base_tree"], self.commits[&self.head]);
                let mut entries = self.files().clone();
                for item in body["tree"].as_array().unwrap() {
                    assert_eq!(item["type"], "blob");
                    assert_eq!(item["mode"], "100644");
                    let path = item["path"].as_str().unwrap();
                    let id = item["sha"].as_str().unwrap();
                    assert!(self.blobs.contains_key(id));
                    entries.insert(path.to_owned(), id.to_owned());
                }
                self.trees.insert(sha.clone(), entries);
                json!({"sha":sha})
            }
            ("POST", "/git/commits") => {
                assert_eq!(body["parents"], json!([self.head]));
                let id = body["tree"].as_str().unwrap();
                assert!(self.trees.contains_key(id));
                self.commits.insert(sha.clone(), id.to_owned());
                json!({"sha":sha})
            }
            ("PATCH", "/git/refs/heads/trunk") => {
                assert_eq!(body["force"], false);
                let id = body["sha"].as_str().unwrap();
                assert!(self.commits.contains_key(id));
                self.head = id.to_owned();
                if self.lose_patch_ack {
                    return (502, Value::Null);
                }
                json!({"object":{"sha":id}})
            }
            _ => panic!("Unexpected offline GitHub request"),
        };
        (if method == "POST" { 201 } else { 200 }, response)
    }
}

#[expect(
    clippy::result_large_err,
    reason = "Match ureq::Request so the actual status handling runs in tests"
)]
pub(super) fn send(
    req: &ureq::Request,
    body: Option<Value>,
) -> std::result::Result<ureq::Response, ureq::Error> {
    let (status, result) = REMOTE.with_borrow_mut(|r| r.respond(req, body));
    let response = if let Some(header) = REMOTE
        .with_borrow(|r| r.denial_header)
        .filter(|_| status == 403)
    {
        format!("HTTP/1.1 403 fixture\r\n{header}\r\n\r\n{result}").parse()?
    } else {
        ureq::Response::new(status, "fixture", &result.to_string())?
    };
    if status >= 400 {
        Err(ureq::Error::Status(status, response))
    } else {
        Ok(response)
    }
}

fn setup(device: &Device) -> Result<Value> {
    REMOTE.set(Remote::default());
    KEYS.set(BTreeMap::new());
    let discovery = device.call(&json!({"op":"githubDiscover","token":TOKEN}))?;
    assert_eq!(
        discovery,
        json!({"login":"tester","repositories":[],"unavailable":0})
    );
    let draft = device.call(&json!({"op":"githubPrepare"}))?;
    assert_eq!(
        draft["seed"].as_str().unwrap().split_whitespace().count(),
        20
    );
    assert_eq!(REMOTE.with_borrow(|r| r.writes), 0);
    assert!(vault::get().is_err());
    let repo = format!("tester/{}", draft["name"].as_str().unwrap());
    Ok(
        json!({"login":discovery["login"],"repo":repo,"token":TOKEN,"seed":draft["seed"],"confirmed":true,"op":"githubCreate"}),
    )
}

#[test]
fn create_discover_restore_and_update_encrypted_note_with_attachments() -> Result<()> {
    let source = Device::new()?;
    let target = Device::new()?;
    let mut request = setup(&source)?;
    let name = format!("{}.wav", uuid()?);
    fs::write(attachment(&source.0, &name)?, AUDIO)?;
    let saved = source.call(
        &json!({"op":"save","text":BODY,"audio":name,"duration":0.0005,
        "audioStatus":"error","audioTranscript":WORDS,"audioError":ERROR,"images":[IMAGE]}),
    )?;
    let original = &saved["notes"][0];
    let connected = source.call(&request)?;
    assert_eq!(connected["repo"], request["repo"]);
    assert_eq!(connected["pending"], false);
    assert!(vault::get().is_ok());
    let seed = request["seed"].as_str().unwrap();
    for text in [
        connected.to_string(),
        fs::read_to_string(source.0.join("journal.json"))?,
    ] {
        assert!(!text.contains(TOKEN) && !text.contains(seed));
    }
    let uploads = REMOTE.with_borrow(|r| {
        assert_eq!(r.blobs[&r.files()["README.md"]], b"# New repository");
        assert!(r
            .files()
            .keys()
            .any(|p| p.starts_with("notes/") && p.ends_with(".enc")));
        assert!(r
            .files()
            .keys()
            .any(|p| p.starts_with("audio/") && p.ends_with(".wav")));
        assert!(r
            .files()
            .keys()
            .any(|p| p.starts_with("media/") && p.ends_with(".png")));
        assert!(r.files().contains_key(MARKER));
        assert!(r.files().contains_key(".2lab-manifest.json"));
        let metadata: Value =
            serde_json::from_slice(&r.blobs[&r.files()["metadata.json"]]).unwrap();
        assert_eq!(metadata["version"], "3.0");
        assert_eq!(metadata["noteCount"], 1);
        let mut sidecars = 0;
        for (path, sha) in r.files() {
            let bytes = &r.blobs[sha];
            for secret in [
                TOKEN,
                seed,
                BODY,
                WORDS,
                ERROR,
                "transcriptionError",
                "transcriptionStatus",
            ] {
                assert!(!bytes
                    .windows(secret.len())
                    .any(|part| part == secret.as_bytes()));
            }
            if path.starts_with("audio/") && path.ends_with(".json") {
                let meta: Value = serde_json::from_slice(bytes).unwrap();
                assert_eq!(meta["transcription"], "");
                assert_eq!(meta["fileName"], name);
                assert_eq!(meta["fileSize"], AUDIO.len());
                sidecars += 1;
            }
            if path.ends_with(".wav") {
                assert_ne!(bytes, AUDIO);
            }
            if path.ends_with(".png") {
                assert_ne!(bytes, &STANDARD.decode(IMAGE).unwrap());
            }
        }
        assert_eq!(sidecars, 1);
        r.writes
    });
    let found = target.call(&json!({"op":"githubDiscover","token":TOKEN}))?;
    assert_eq!(found["repositories"], json!([request["repo"]]));
    assert!(vault::get().is_err());
    request["op"] = json!("githubConnect");
    let mut wrong = request.clone();
    wrong["seed"] = target.call(&json!({"op":"githubPrepare"}))?["seed"].clone();
    target.rejected(&wrong)?;
    let restored = target.call(&request)?;
    assert!(vault::get().is_ok());
    assert_eq!(restored["notes"].as_array().unwrap().len(), 1);
    let row = &restored["notes"][0];
    assert_eq!(row["id"], original["id"]);
    assert_eq!(row["text"], BODY);
    assert_eq!(row["audioTranscript"], WORDS);
    assert_eq!(row["audioError"], ERROR);
    assert_eq!(row["audioStatus"], "error");
    assert_eq!(row["photoIds"], original["photoIds"]);
    assert_eq!(
        fs::read(attachment(&target.0, require(row, "audio")?)?)?,
        AUDIO
    );
    let photo =
        target.call(&json!({"op":"photo","noteId":row["id"],"photoId":row["photoIds"][0]}))?;
    assert_eq!(photo["image"], format!("data:image/png;base64,{IMAGE}"));
    assert_eq!(
        target.call(&json!({"op":"state"}))?["notes"],
        restored["notes"]
    );
    assert_eq!(REMOTE.with_borrow(|r| r.writes), uploads);
    source.call(
        &json!({"op":"save","noteId":original["id"],"text":BODY,"ifText":BODY,"ifAudio":name,
        "audioTranscript":"revised fixture","audioStatus":"done"}),
    )?;
    source.call(&json!({"op":"sync"}))?;
    let refreshed = target.call(&json!({"op":"sync"}))?;
    assert_eq!(refreshed["notes"][0]["text"], BODY);
    assert_eq!(refreshed["notes"][0]["audioTranscript"], "revised fixture");
    assert!(refreshed["notes"][0]["audioError"].is_null());
    REMOTE.with_borrow(|r| {
        assert!(r
            .blobs
            .values()
            .all(|b| !String::from_utf8_lossy(b).contains("revised fixture")));
    });
    Ok(())
}

#[test]
fn rejected_setup_never_writes_credentials_files_or_remote_data() -> Result<()> {
    let first = Device::new()?;
    let other = Device::new()?;
    let mut request = setup(&first)?;
    request["confirmed"] = json!(false);
    first.rejected(&request)?;
    request["confirmed"] = json!(true);
    let mut expired = request.clone();
    expired["token"] = json!("expired-fixture");
    first.rejected(&expired)?;
    assert!(!first.0.join("journal.json").exists());
    first.call(&request)?;
    request["op"] = json!("githubConnect");
    other.call(&json!({"op":"save","text":"keep this local note"}))?;
    let mut wrong = request.clone();
    wrong["repo"] = json!("someone-else/mono-backup-other");
    wrong["login"] = json!("someone-else");
    other.rejected(&wrong)?;
    REMOTE.with_borrow_mut(|r| r.deny = true);
    other.rejected(&request)?;
    other.rejected(&json!({"op":"githubDiscover","token":TOKEN}))?;
    REMOTE.with_borrow_mut(|r| {
        r.deny = false;
        r.info["private"] = json!(false);
    });
    other.rejected(&request)?;
    REMOTE.with_borrow_mut(|r| {
        r.info["private"] = json!(true);
        r.info["permissions"]["push"] = json!(false);
    });
    other.rejected(&request)?;
    REMOTE.with_borrow_mut(|r| r.info["permissions"]["push"] = json!(true));
    let authorized = other.call(&request)?;
    assert_eq!(authorized["notes"][0]["text"], "keep this local note");
    Ok(())
}

#[test]
fn incomplete_index_rolls_back_staged_audio_and_photos() -> Result<()> {
    let first = Device::new()?;
    let other = Device::new()?;
    let mut request = setup(&first)?;
    let name = format!("{}.wav", uuid()?);
    fs::write(attachment(&first.0, &name)?, AUDIO)?;
    first.call(
        &json!({"op":"save","text":"remote","audio":name,"duration":0.0005,"images":[IMAGE]}),
    )?;
    first.call(&request)?;
    request["op"] = json!("githubConnect");
    other.call(&json!({"op":"save","text":"local"}))?;
    // The engine obtains the index after downloading attachments into its stage.
    REMOTE.with_borrow_mut(|r| {
        let index = r.files()["metadata.json"].clone();
        r.blobs.insert(
            index,
            json!({"syncType":"single_commit","version":"3.0","noteCount":2})
                .to_string()
                .into_bytes(),
        );
    });
    other.rejected(&request)?;
    assert_eq!(
        other.call(&json!({"op":"state"}))?["notes"][0]["text"],
        "local"
    );
    Ok(())
}

#[test]
fn explicit_clear_preserves_the_note_and_audio_through_sync() -> Result<()> {
    let source = Device::new()?;
    let target = Device::new()?;
    let mut request = setup(&source)?;
    let name = format!("{}.wav", uuid()?);
    fs::write(attachment(&source.0, &name)?, AUDIO)?;
    let saved = source.call(
        &json!({"op":"save","text":BODY,"audio":name,"duration":0.0005,
        "audioStatus":"error","audioTranscript":WORDS,"audioError":ERROR}),
    )?;
    let id = &saved["notes"][0]["id"];
    let path = source.0.join("journal.json");
    let mut record: Value = serde_json::from_slice(&fs::read(&path)?)?;
    let row = &mut record["notes"][id.as_str().unwrap()]["row"];
    row["transcriptionStatus"] = json!("failed");
    row["audioMetadata"][0]["transcriptionLanguage"] = json!("ko");
    fs::write(&path, serde_json::to_vec(&record)?)?;
    source.call(&request)?;
    request["op"] = json!("githubConnect");
    let original = target.call(&request)?;
    assert_eq!(original["notes"][0]["audioTranscript"], WORDS);

    // Empty hypotheses or unrelated edits must never erase a saved transcript.
    for value in [Value::Null, json!(""), json!("   ")] {
        let snap = source.call(
            &json!({"op":"save","noteId":id,"text":BODY,"ifText":BODY,"ifAudio":name,
           "audioTranscript":value,"audioStatus":"error","audioError":ERROR}),
        )?;
        assert_eq!(snap["notes"][0]["audioTranscript"], WORDS);
    }
    let clear = json!({"op":"save","noteId":id,"text":BODY,"ifText":BODY,"ifAudio":name,"clearAudioTranscript":true});
    let before = fs::read(&path)?;
    for (field, value) in [
        ("ifText", Value::Null),
        ("ifAudio", Value::Null),
        ("text", json!("mutated")),
        ("ifAudio", json!("changed.wav")),
        ("ifText", json!("stale")),
        ("audioTranscript", json!("replacement")),
        ("audioStatus", json!("done")),
        ("images", json!([IMAGE])),
        ("transcribedAudio", json!(name)),
    ] {
        let mut bad = clear.clone();
        bad[field] = value;
        assert!(
            source.call(&bad).is_err(),
            "unchecked clear accepted field {field}"
        );
        assert_eq!(fs::read(&path)?, before);
    }
    let cleared = source.call(&clear)?;
    assert_eq!(cleared["notes"][0]["text"], BODY);
    assert_eq!(cleared["notes"][0]["audioTranscript"], "");
    assert_eq!(cleared["notes"][0]["audioStatus"], "pending");
    assert!(cleared["notes"][0]["audioError"].is_null());
    source.call(&json!({"op":"sync"}))?;
    let next = target.call(&json!({"op":"sync"}))?;
    let entry = &next["notes"][0];
    assert_eq!(entry["id"], *id);
    assert_eq!(entry["text"], BODY);
    assert_eq!(entry["audioTranscript"], "");
    assert_eq!(entry["audioStatus"], "pending");
    assert!(entry["audioError"].is_null());
    let db: Db = serde_json::from_slice(&fs::read(target.0.join("journal.json"))?)?;
    let n = &db.notes[id.as_str().unwrap()];
    assert!(n.track().unwrap()["transcriptionLanguage"].is_null());
    assert!(n.row["transcriptionStatus"].is_null());
    assert_eq!(
        fs::read(attachment(&target.0, require(entry, "audio")?)?)?,
        AUDIO
    );
    Ok(())
}

#[test]
fn relinking_downloaded_recording_to_another_backup_republishes_its_bytes() -> Result<()> {
    let first = Device::new()?;
    let middle = Device::new()?;
    let last = Device::new()?;
    let mut old = setup(&first)?;
    let name = format!("{}.wav", uuid()?);
    fs::write(attachment(&first.0, &name)?, AUDIO)?;
    first.call(&json!({"op":"save","text":BODY,"audio":name,"duration":0.0005,"audioStatus":"done","audioTranscript":WORDS}))?;
    first.call(&old)?;
    // Mobile exports store duration only in the JSON next to the audio.
    let path = first.0.join("journal.json");
    let mut db: Db = serde_json::from_slice(&fs::read(&path)?)?;
    db.notes.values_mut().next().unwrap().row["audioMetadata"][0]
        .as_object_mut()
        .unwrap()
        .remove("duration");
    db.dirty = true;
    fs::write(path, serde_json::to_vec(&db)?)?;
    first.call(&json!({"op":"sync"}))?;
    old["op"] = json!("githubConnect");
    let restored = middle.call(&old)?;
    assert_eq!(restored["notes"][0]["audioDuration"], 0.0005);
    assert_ne!(restored["notes"][0]["audio"], name);
    middle.call(&json!({"op":"disconnect"}))?;
    assert!(vault::get().is_err());

    // Switch to a completely independent repository, key, and commit history.
    let mut new = setup(&middle)?;
    middle.call(&new)?;
    REMOTE.with_borrow(|r| {
        assert!(
            r.files()
                .keys()
                .any(|p| p.starts_with("audio/") && p.ends_with(".wav")),
            "new backup has no recording bytes"
        );
        assert!(
            r.files()
                .keys()
                .any(|p| p.starts_with("audio/") && p.ends_with(".json")),
            "new backup has no recording metadata"
        );
    });
    new["op"] = json!("githubConnect");
    let copy = last.call(&new)?;
    let note = &copy["notes"][0];
    assert_eq!(note["id"], restored["notes"][0]["id"]);
    assert_eq!(note["text"], BODY);
    assert_eq!(note["audioTranscript"], WORDS);
    assert_eq!(note["audioDuration"], 0.0005);
    assert_eq!(
        fs::read(attachment(&last.0, require(note, "audio")?)?)?,
        AUDIO
    );
    Ok(())
}

#[test]
fn refuse_new_repository_before_writes_when_recordings_are_incomplete() -> Result<()> {
    let device = Device::new()?;
    let request = setup(&device)?;
    let name = format!("{}.wav", uuid()?);
    let path = attachment(&device.0, &name)?;
    fs::write(&path, AUDIO)?;
    let saved = device.call(&json!({"op":"save","text":BODY,"audio":name,"duration":0.0005}))?;
    let note = require(&saved["notes"][0], "id")?;
    let journal = device.0.join("journal.json");
    let original = fs::read(&journal)?;
    fs::remove_file(&path)?;
    device.rejected(&request)?;
    fs::write(&path, AUDIO)?;
    let mut multi: Value = serde_json::from_slice(&original)?;
    multi["notes"][note]["row"]["audioRecordingIds"]
        .as_array_mut()
        .unwrap()
        .push(json!(uuid()?));
    let before = serde_json::to_vec(&multi)?;
    fs::write(&journal, &before)?;
    assert!(device.call(&request).is_err());
    assert!(vault::get().is_err());
    assert_eq!(fs::read(&journal)?, before);
    assert_eq!(fs::read(&path)?, AUDIO);
    assert_eq!(REMOTE.with_borrow(|r| r.writes), 0);
    Ok(())
}

#[test]
fn conflict_forks_the_recording_and_repeated_sync_preserves_both_takes() -> Result<()> {
    let source = Device::new()?;
    let second = Device::new()?;
    let third = Device::new()?;
    let mut request = setup(&source)?;
    let recording = uuid()?;
    let name = format!("{recording}.wav");
    fs::write(attachment(&source.0, &name)?, AUDIO)?;
    let saved = source.call(&json!({"op":"save","text":BODY,"audio":name,
        "duration":0.0005,"audioStatus":"done","audioTranscript":WORDS}))?;
    let id = require(&saved["notes"][0], "id")?;
    source.call(&request)?;
    request["op"] = json!("githubConnect");
    let other = second.call(&request)?;
    let remote_name = require(&other["notes"][0], "audio")?;
    for (device, file, text, speech) in [
        (&source, name.as_str(), "local edit", "local speech"),
        (&second, remote_name, "remote edit", "remote speech"),
    ] {
        device.call(&json!({"op":"save","noteId":id,"ifText":BODY,"text":text}))?;
        device.call(&json!({"op":"save","noteId":id,"ifText":text,"text":text,
                            "ifAudio":file,"audioStatus":"done","audioTranscript":speech}))?;
    }
    // The original device still uses the recording UUID as its local file stem.
    // A stale, unrelated metadata row before the actual track must not become
    // the copy's transcript or remain as an unowned record in the new note.
    let path = source.0.join("journal.json");
    let mut db: Db = serde_json::from_slice(&fs::read(&path)?)?;
    let row = &mut db.notes.get_mut(id).unwrap().row;
    row["audioMetadata"][0]["id"] = json!(recording.to_ascii_lowercase());
    row["audioMetadata"]
        .as_array_mut()
        .unwrap()
        .insert(0, json!({"id":uuid()?,"transcription":"unrelated"}));
    fs::write(&path, serde_json::to_vec(&db)?)?;
    second.call(&json!({"op":"sync"}))?;
    source.call(&json!({"op":"sync"}))?;
    let original: Db = serde_json::from_slice(&fs::read(&path)?)?;
    assert_eq!(original.notes.len(), 2);
    let (copy_id, copy) = original
        .notes
        .iter()
        .find(|(key, _)| key.as_str() != id)
        .unwrap();
    let copy_recording = copy.row["audioRecordingIds"][0].as_str().unwrap();
    assert!(valid_id(copy_recording));
    assert!(
        !copy_recording.eq_ignore_ascii_case(&recording),
        "a fork must own a different recording UUID"
    );
    let writes = REMOTE.with_borrow(|r| r.writes);
    third.call(&request)?;
    for device in [&source, &second, &third, &third] {
        device.call(&json!({"op":"sync"}))?;
        let journal: Db = serde_json::from_slice(&fs::read(device.0.join("journal.json"))?)?;
        assert_eq!(journal.notes.len(), 2);
        for (note_id, recording_id, body, speech) in [
            (id, recording.as_str(), "remote edit", "remote speech"),
            (
                copy_id.as_str(),
                copy_recording,
                "local edit",
                "local speech",
            ),
        ] {
            let note = &journal.notes[note_id];
            assert_eq!(note.text(), body);
            assert_eq!(note.row["audioRecordingIds"], json!([recording_id]));
            assert_eq!(note.row["audioMetadata"].as_array().unwrap().len(), 1);
            let track = &note.row["audioMetadata"][0];
            assert_eq!(track["id"], recording_id);
            assert_eq!(track["transcription"], speech);
            assert_eq!(track["duration"], 0.0005);
            assert_eq!(
                fs::read(attachment(&device.0, note.audio.as_deref().unwrap())?)?,
                AUDIO
            );
            REMOTE.with_borrow(|r| {
                let tail = format!("/{note_id}/{recording_id}.json");
                let (meta_path, sha) = r
                    .files()
                    .iter()
                    .find(|(key, _)| key.ends_with(&tail))
                    .unwrap();
                let meta: Value = serde_json::from_slice(&r.blobs[sha]).unwrap();
                assert_eq!(meta["noteId"], note_id);
                assert_eq!(meta["id"], recording_id);
                assert_eq!(meta["transcription"], "");
                assert_eq!(meta["fileName"], format!("{recording_id}.wav"));
                let dir = meta_path.rsplit_once('/').unwrap().0;
                assert!(r.files().contains_key(&format!("{dir}/{recording_id}.wav")));
            });
        }
    }
    assert_eq!(REMOTE.with_borrow(|r| r.writes), writes);
    Ok(())
}

#[test]
fn multiple_recordings_do_not_edit_the_first_when_only_the_second_plays() -> Result<()> {
    let source = Device::new()?;
    let second = Device::new()?;
    let mut request = setup(&source)?;
    let name = format!("{}.wav", uuid()?);
    fs::write(attachment(&source.0, &name)?, AUDIO)?;
    let saved=source.call(&json!({"op":"save","text":"","audio":name,"duration":0.0005,"audioStatus":"done","audioTranscript":WORDS}))?;
    source.call(&request)?;
    let id = require(&saved["notes"][0], "id")?;
    let unsupported = uuid()?;
    let path = source.0.join("journal.json");
    let mut db: Db = serde_json::from_slice(&fs::read(&path)?)?;
    let row = &mut db.notes.get_mut(id).unwrap().row;
    row["audioRecordingIds"]
        .as_array_mut()
        .unwrap()
        .insert(0, json!(unsupported));
    row["audioMetadata"].as_array_mut().unwrap().insert(
        0,
        json!({"id":unsupported,"transcription":"first transcript"}),
    );
    db.dirty = true;
    fs::write(&path, serde_json::to_vec(&db)?)?;
    source.call(&json!({"op":"sync"}))?;
    REMOTE.with_borrow_mut(|r| {
        let revision=&r.commits[&r.head];
        let tree=r.trees.get_mut(revision).unwrap();
        let dir=format!("audio/2026/12/{id}");
        let file = format!("{unsupported}.unsupported");
        let sidecar=json!({"id":unsupported,"noteId":id,"fileName":file,"duration":7.5,"fileSize":AUDIO.len()});
        let sha="a".repeat(40);
        r.blobs.insert(sha.clone(),serde_json::to_vec(&sidecar).unwrap());
        tree.insert(format!("{dir}/{unsupported}.json"),sha);
        let blob=tree.iter().find(|(path,_)|path.ends_with(".wav")).unwrap().1.clone();
        tree.insert(format!("{dir}/{file}"),blob);
    });
    request["op"] = json!("githubConnect");
    let restored = second.call(&request)?;
    let view = &restored["notes"][0];
    let playable = require(view, "audio")?;
    assert_eq!(fs::read(attachment(&second.0, playable)?)?, AUDIO);
    assert_eq!(view["audioReadOnly"], true);
    assert_ne!(view["audioTranscript"], "first transcript");
    let journal = second.0.join("journal.json");
    let before = fs::read(&journal)?;
    for mutation in [
        json!({"op":"save","noteId":id,"text":"","ifText":"","ifAudio":playable,"clearAudioTranscript":true}),
        json!({"op":"save","noteId":id,"text":"","ifText":"","ifAudio":playable,"audioStatus":"done","audioTranscript":"wrong track"}),
        json!({"op":"save","noteId":id,"text":"wrong track","ifText":"","transcribedAudio":playable}),
    ] {
        assert!(second.call(&mutation).is_err());
        assert_eq!(fs::read(&journal)?, before);
    }
    second.call(&json!({"op":"save","noteId":id,"text":"updated title","ifText":""}))?;
    let edited: Db = serde_json::from_slice(&fs::read(journal)?)?;
    assert_eq!(edited.notes[id].text(), "updated title");
    assert_eq!(
        edited.notes[id].row["audioMetadata"],
        db.notes[id].row["audioMetadata"]
    );
    Ok(())
}

#[test]
fn create_permission_and_quota_errors_do_not_expose_secrets_or_start_sync() -> Result<()> {
    let device = Device::new()?;
    let request = setup(&device)?;
    for (status, header, expected) in [
        (401, None, "만료"),
        (429, None, "요청 한도"),
        (403, Some("X-RateLimit-Remaining: 0"), "요청 한도"),
        (403, Some("Retry-After: 30"), "요청 한도"),
        (422, None, "이름"),
        (403, None, "토큰 발급하기"),
        (404, None, "토큰 발급하기"),
    ] {
        REMOTE.with_borrow_mut(|r| {
            r.create_status = Some(status);
            r.denial_header = header;
        });
        let reply = error_reply(device.call(&request).unwrap_err());
        assert!(reply.get("code").is_none());
        let err = require(&reply, "error")?;
        assert!(err.contains(expected), "status {status}: {err}");
        if matches!(status, 403 | 404) && header.is_none() {
            assert_eq!(err, "이 토큰으로는 새 저장소를 만들 수 없어요. 토큰 발급하기로 새 토큰을 만들어 바꿔 주세요.");
        }
        assert!(!err.contains(TOKEN) && !err.contains(require(&request, "seed")?));
        assert!(vault::get().is_err());
        assert!(!device.0.join("journal.json").exists());
    }
    Ok(())
}

#[test]
fn create_waits_for_both_repo_and_first_ref_without_repeating_post() -> Result<()> {
    let device = Device::new()?;
    let request = setup(&device)?;
    REMOTE.with_borrow_mut(|r| {
        r.consistency_failures = 2;
        r.ref_failures = 2;
    });
    let connected = device.call(&request)?;
    assert_eq!(connected["repo"], request["repo"]);
    assert_eq!(REMOTE.with_borrow(|r| r.post_count), 1);
    Ok(())
}

#[test]
fn create_retry_waiting_for_repository_uses_contents_token_and_never_reposts() -> Result<()> {
    let device = Device::new()?;
    let mut request = setup(&device)?;
    device.call(&json!({"op":"save","text":BODY}))?;
    let journal = device.0.join("journal.json");
    let before = fs::read(&journal)?;
    REMOTE.with_borrow_mut(|r| r.consistency_failures = 100);
    let reply = error_reply(device.call(&request).unwrap_err());
    assert_eq!(reply["code"], "githubCreatePending");
    assert!(require(&reply, "error")?.contains("준비"));
    let receipt = device.0.join(".github-create.json");
    let contents = fs::read_to_string(&receipt)?;
    use std::os::unix::fs::PermissionsExt;
    assert_eq!(fs::metadata(&receipt)?.permissions().mode() & 0o777, 0o600);
    for secret in [TOKEN, require(&request, "seed")?, BODY] {
        assert!(!contents.contains(secret));
        assert!(!reply.to_string().contains(secret));
    }
    assert_eq!(fs::read(&journal)?, before);
    assert!(vault::get().is_err());
    REMOTE.with_borrow_mut(|r| {
        assert!(r.consistency_failures > 0);
        r.consistency_failures = 0;
    });
    request["token"] = json!(CONTENTS_TOKEN);
    let connected = device.call(&request);
    assert_eq!(
        REMOTE.with_borrow(|r| r.post_count),
        1,
        "retry posted a second repository"
    );
    let connected = connected?;
    assert!(!receipt.exists());
    assert_eq!(connected["repo"], request["repo"]);
    assert_eq!(connected["notes"][0]["text"], BODY);
    assert!(REMOTE.with_borrow(|r| r.files().contains_key(MARKER)));
    let other = Device::new()?;
    request["op"] = json!("githubConnect");
    let restored = other.call(&request)?;
    assert_eq!(restored["notes"][0]["text"], BODY);
    assert_eq!(restored["notes"][0]["id"], connected["notes"][0]["id"]);
    Ok(())
}

#[test]
fn create_retry_refuses_changed_identity_privacy_or_unexpected_content() -> Result<()> {
    let device = Device::new()?;
    let request = setup(&device)?;
    REMOTE.with_borrow_mut(|r| r.deny_contents = true);
    let err = device.call(&request).unwrap_err().to_string();
    assert!(err.contains("Contents") && err.contains("생성"), "{err}");
    let original = REMOTE.with_borrow(|r| r.info.clone());
    REMOTE.with_borrow_mut(|r| r.deny_contents = false);
    for (key, edited) in [
        ("id", json!(987)),
        ("private", json!(false)),
        ("archived", json!(true)),
        ("owner", json!({"login":"other","id":17})),
        ("owner", json!({"login":"tester","id":19})),
        ("permissions", json!({"push":false})),
        ("default_branch", json!("different")),
    ] {
        REMOTE.with_borrow_mut(|r| r.info[key] = edited);
        device.rejected(&request)?;
        REMOTE.with_borrow_mut(|r| r.info = original.clone());
    }
    REMOTE.with_borrow_mut(|r| r.user_id = Some(19));
    device.rejected(&request)?;
    REMOTE.with_borrow_mut(|r| {
        r.user_id = None;
        let tree = &r.commits[&r.head];
        r.trees
            .get_mut(tree)
            .unwrap()
            .insert("foreign.md".into(), "f".repeat(40));
    });
    device.rejected(&request)?;
    // Only the recreated account asked again, and GitHub refused the taken name.
    assert_eq!(REMOTE.with_borrow(|r| r.post_count), 2);
    Ok(())
}

#[test]
fn create_retry_after_lost_ack_continues_without_writing_again() -> Result<()> {
    let device = Device::new()?;
    let request = setup(&device)?;
    device.call(&json!({"op":"save","text":BODY}))?;
    REMOTE.with_borrow_mut(|r| r.lose_patch_ack = true);
    assert!(device.call(&request).is_err());
    REMOTE.with_borrow_mut(|r| {
        r.lose_patch_ack = false;
        assert!(r.files().contains_key(MARKER));
    });
    let writes = REMOTE.with_borrow(|r| r.writes);

    // Other recovery words must not take over the backup that is already there.
    let mut other = request.clone();
    other["seed"] = device.call(&json!({"op":"githubPrepare"}))?["seed"].clone();
    let reply = error_reply(device.call(&other).unwrap_err());
    assert_eq!(reply["code"], "githubCreateRecover");
    assert!(require(&reply, "error")?.contains("기존 백업"));
    assert!(vault::get().is_err());

    let connected = device.call(&request)?;
    assert_eq!(connected["repo"], request["repo"]);
    assert_eq!(connected["notes"].as_array().unwrap().len(), 1);
    assert_eq!(
        REMOTE.with_borrow(|r| (r.writes, r.post_count)),
        (writes, 1)
    );
    assert!(!device.0.join(".github-create.json").exists());
    Ok(())
}

#[test]
fn creation_receipt_never_blocks_and_never_adopts_a_redirected_file() -> Result<()> {
    let device = Device::new()?;
    let request = setup(&device)?;
    REMOTE.with_borrow_mut(|r| r.deny_contents = true);
    assert!(device.call(&request).is_err());
    REMOTE.with_borrow_mut(|r| r.deny_contents = false);
    let receipt = device.0.join(".github-create.json");
    let original = fs::read(&receipt)?;
    let outside = device.0.join("redirected.json");
    fs::rename(&receipt, &outside)?;
    std::os::unix::fs::symlink(&outside, &receipt)?;
    // The name is taken, and nothing else proves that this device created it.
    device.rejected(&request)?;
    assert_eq!(fs::read(&outside)?, original);
    fs::remove_file(&receipt)?;
    fs::write(&receipt, b"not a receipt")?;
    device.rejected(&request)?;

    // The user goes back and starts a new backup, which has its own name.
    let mut fresh = setup(&device)?;
    fresh["op"] = json!("githubCreate");
    assert_eq!(device.call(&fresh)?["repo"], fresh["repo"]);
    assert_eq!(fs::read(&outside)?, original);
    assert!(!receipt.exists());
    Ok(())
}

#[test]
fn expired_token_is_replaced_and_the_next_sync_uses_it() -> Result<()> {
    let device = Device::new()?;
    let other = Device::new()?;
    let mut request = setup(&device)?;
    device.call(&json!({"op":"save","text":BODY}))?;
    let connected = device.call(&request)?;
    let before: Value = serde_json::from_slice(&device.login()?)?;
    REMOTE.with_borrow_mut(|r| r.revoked = true);
    // An idle check and a full sync both have to say that the token expired.
    for sync in [json!({"op":"sync","probe":true}), json!({"op":"sync"})] {
        let reply = error_reply(device.call(&sync).unwrap_err());
        assert_eq!(reply["code"], "githubTokenExpired");
        assert!(require(&reply, "error")?.contains("만료"));
    }
    device.call(&json!({"op":"save","text":"written while expired"}))?;

    let replaced = device.call(&json!({"op":"githubToken","token":NEW_TOKEN}))?;
    assert_eq!(replaced["repo"], connected["repo"]);
    assert_eq!(replaced["pending"], false);
    let after: Value = serde_json::from_slice(&device.login()?)?;
    assert_eq!(after["token"], NEW_TOKEN);
    assert_eq!(after["seed"], before["seed"]);
    assert_eq!(after["repo"], before["repo"]);
    for text in [
        replaced.to_string(),
        fs::read_to_string(device.0.join("journal.json"))?,
    ] {
        assert!(!text.contains(NEW_TOKEN) && !text.contains(require(&before, "seed")?));
    }

    device.call(&json!({"op":"save","text":"written after"}))?;
    assert_eq!(device.call(&json!({"op":"sync"}))?["pending"], false);
    request["op"] = json!("githubConnect");
    request["token"] = json!(NEW_TOKEN);
    let restored = other.call(&request)?;
    let mut texts: Vec<_> = restored["notes"]
        .as_array()
        .unwrap()
        .iter()
        .map(|n| n["text"].as_str().unwrap())
        .collect();
    texts.sort_unstable();
    let mut expected = [BODY, "written while expired", "written after"];
    expected.sort_unstable();
    assert_eq!(texts, expected);
    Ok(())
}

#[test]
fn refused_replacement_keeps_the_saved_login_and_connection() -> Result<()> {
    let device = Device::new()?;
    let request = setup(&device)?;
    device.rejected(&json!({"op":"githubToken","token":NEW_TOKEN}))?;
    device.call(&json!({"op":"save","text":BODY}))?;
    device.call(&request)?;
    let (info, marker) = REMOTE.with_borrow(|r| {
        let id = r.files()[MARKER].clone();
        (r.info.clone(), (id.clone(), r.blobs[&id].clone()))
    });

    device.keeps_login("expired-fixture", "만료")?;
    device.keeps_login("bad\nvalue", "GitHub에서 발급한 토큰")?;
    REMOTE.with_borrow_mut(|r| r.login = Some("someone-else"));
    device.keeps_login(NEW_TOKEN, "다른 계정")?;
    REMOTE.with_borrow_mut(|r| r.login = None);
    for (key, edited, expected) in [
        ("id", json!(987), "다른 저장소"),
        ("permissions", json!({"push":false}), "쓸 수 없어요"),
        // An absent flag is not proof of write access.
        ("permissions", Value::Null, "쓸 수 없어요"),
        ("private", json!(false), "검증"),
        ("archived", json!(true), "검증"),
    ] {
        REMOTE.with_borrow_mut(|r| r.info[key] = edited);
        device.keeps_login(NEW_TOKEN, expected)?;
        REMOTE.with_borrow_mut(|r| r.info = info.clone());
    }
    // The repository matches but its contents belong to other recovery words.
    REMOTE.with_borrow_mut(|r| r.blobs.insert(marker.0.clone(), vec![7; 200]));
    device.keeps_login(NEW_TOKEN, "복구 문구와 맞지 않아요")?;
    REMOTE.with_borrow_mut(|r| r.blobs.insert(marker.0, marker.1));

    // The original token still works and was never replaced.
    device.call(&json!({"op":"save","text":"still connected"}))?;
    assert_eq!(device.call(&json!({"op":"sync"}))?["pending"], false);
    Ok(())
}

#[test]
fn failed_sync_after_a_verified_replacement_reports_the_saved_token() -> Result<()> {
    let device = Device::new()?;
    let request = setup(&device)?;
    device.call(&json!({"op":"save","text":BODY}))?;
    device.call(&request)?;
    device.call(&json!({"op":"save","text":"pending"}))?;
    REMOTE.with_borrow_mut(|r| {
        r.revoked = true;
        r.deny_contents = true;
    });
    let reply = error_reply(
        device
            .call(&json!({"op":"githubToken","token":NEW_TOKEN}))
            .unwrap_err(),
    );
    assert_eq!(reply["code"], "githubTokenReplaced");
    assert!(require(&reply, "error")?.contains("토큰은 바꿨어요"));
    assert!(!reply.to_string().contains(NEW_TOKEN));
    let login: Value = serde_json::from_slice(&device.login()?)?;
    assert_eq!(login["token"], NEW_TOKEN);
    REMOTE.with_borrow_mut(|r| r.deny_contents = false);
    assert_eq!(device.call(&json!({"op":"sync"}))?["pending"], false);
    Ok(())
}
