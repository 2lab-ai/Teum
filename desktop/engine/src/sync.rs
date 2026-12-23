//! GitHub Git Data API. All reads are pinned to a tree. Unchanged blobs survive intact.
//! Push only after a successful read, validation and three-way reconciliation.
use super::*;
use base64::{engine::general_purpose::STANDARD, Engine};
use sha2::{Digest, Sha256};
use zeroize::Zeroizing;
const MARKER: &str = ".2lab-backup.json";
const MISSING: &str = "백업을 검증할 수 없습니다. 기기의 기록을 유지합니다.";
const EXPIRED: &str = "토큰이 올바르지 않거나 만료됐어요. 새 토큰으로 다시 시도하세요.";
struct Git<'a> {
    agent: ureq::Agent,
    token: &'a str,
    repo: &'a str,
}
#[path = "onboarding.rs"]
mod onboarding;
pub(super) use onboarding::{discover, finish_creation, prepare};

#[derive(Debug)]
pub(super) enum CreateError {
    Pending(String),
    Recover,
}
impl std::fmt::Display for CreateError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Self::Pending(reason) => write!(
                f,
                "저장소는 생성됐지만 첫 동기화를 마치지 못했어요. {reason}"
            ),
            Self::Recover => f.write_str(
                "저장소에 백업이 있어요. 기존 백업을 다시 검색하고 보관한 복구 문구로 연결하세요.",
            ),
        }
    }
}
impl std::error::Error for CreateError {}

/// States of a connected device's saved token. Setup keeps its plain messages.
#[derive(Debug)]
pub(super) enum TokenError {
    Expired,
    Replaced(String),
}
impl std::fmt::Display for TokenError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Self::Expired => f.write_str(EXPIRED),
            Self::Replaced(reason) => {
                write!(f, "토큰은 바꿨어요. 아직 동기화하지 못했어요. {reason}")
            }
        }
    }
}
impl std::error::Error for TokenError {}

impl<'a> Git<'a> {
    fn new(token: &'a str, repo: &'a str) -> Self {
        Self {
            agent: ureq::AgentBuilder::new()
                .timeout(std::time::Duration::from_secs(40))
                .redirects(0)
                .build(),
            token,
            repo,
        }
    }
    fn request(&self, method: &str, path: &str, body: Option<Value>) -> Result<Value> {
        self.api(
            method,
            &format!("/repos/{}{}", self.repo, path),
            body,
            false,
        )
    }
    fn api(
        &self,
        method: &str,
        path: &str,
        body: Option<Value>,
        allow_missing: bool,
    ) -> Result<Value> {
        let uri = format!("https://api.github.com{path}");
        let req = self
            .agent
            .request(method, &uri)
            .set("Accept", "application/vnd.github+json")
            .set("User-Agent", "Teum-Desktop")
            .set("Authorization", &format!("Bearer {}", self.token));
        #[cfg(test)]
        let response = offline_sync::send(&req, body);
        #[cfg(not(test))]
        let response = match body {
            Some(v) => req.send_json(v),
            None => req.call(),
        };
        let res = response.or_else(|error| -> Result<ureq::Response> {
            match error {
                ureq::Error::Status(404, response) if allow_missing => Ok(response),
                ureq::Error::Status(409, response) if allow_missing && method == "GET" && !path.ends_with(MARKER) => Ok(response),
                ureq::Error::Status(401, _) => Err(EXPIRED.into()),
                ureq::Error::Status(403, response) if response.header("X-RateLimit-Remaining") == Some("0") || response.header("Retry-After").is_some() => {
                    Err("GitHub API 요청 한도에 도달했어요. 잠시 뒤 다시 시도하세요.".into())
                }
                // GitHub hides this endpoint with a 404 from classic tokens without the repo scope.
                ureq::Error::Status(403 | 404, _) if method == "POST" && path == "/user/repos" => {
                    Err("이 토큰으로는 새 저장소를 만들 수 없어요. 토큰 발급하기로 새 토큰을 만들어 바꿔 주세요.".into())
                }
                ureq::Error::Status(403, _) => {
                    Err("해당 비공개 저장소에 토큰으로 접근할 수 있는지, Contents 읽기·쓰기가 허용됐는지 확인하세요.".into())
                }
                ureq::Error::Status(429, _) => {
                    Err("GitHub API 요청 한도에 도달했어요. 잠시 뒤 다시 시도하세요.".into())
                }
                ureq::Error::Status(404, _) => {
                    Err("비공개 저장소를 찾지 못했어요. 토큰의 접근 범위를 확인하세요.".into())
                }
                ureq::Error::Status(422, _) if path == "/user/repos" => {
                    Err("저장소 이름이 이미 사용 중이거나 생성이 제한됐어요. 기존 백업을 다시 검색한 뒤 이름과 계정 제한을 확인하세요.".into())
                }
                _ => Err("GitHub에 연결하지 못했어요. 네트워크와 권한을 확인하세요.".into()),
            }
        })?;
        if allow_missing && matches!(res.status(), 404 | 409) {
            return Ok(Value::Null);
        }
        if !(200..300).contains(&res.status()) {
            return Err(MISSING.into());
        }
        Ok(serde_json::from_reader(
            res.into_reader().take(160_000_000),
        )?)
    }
    fn unchanged(&self, db: &mut Db) -> Result<bool> {
        let Some(head) = db.head.as_ref() else {
            return Ok(false);
        };
        let url = format!(
            "https://api.github.com/repos/{}/commits?per_page=1",
            self.repo
        );
        let mut req = self
            .agent
            .get(&url)
            .set("Accept", "application/vnd.github+json")
            .set("User-Agent", "Teum-Desktop")
            .set("Authorization", &format!("Bearer {}", self.token));
        let previous = db.validator.as_ref().filter(|(id, _)| id == head);
        if let Some((_, tag)) = previous {
            req = req.set("If-None-Match", tag);
        }
        #[cfg(test)]
        let response = offline_sync::send(&req, None);
        #[cfg(not(test))]
        let response = req.call();
        let res = response.map_err(|error| match error {
            ureq::Error::Status(401, _) => EXPIRED,
            _ => "GitHub 변경 확인에 실패했습니다.",
        })?;
        if res.status() == 304 {
            return Ok(previous.is_some());
        }
        if res.status() != 200 {
            return Err(MISSING.into());
        }
        let tag = res.header("ETag").map(str::to_owned);
        let body: Value = serde_json::from_reader(res.into_reader().take(2_000_000))?;
        if body[0]["sha"].as_str() != Some(head) {
            return Ok(false);
        }
        db.validator = tag.map(|value| (head.clone(), value));
        Ok(true)
    }
    fn get(&self, path: &str) -> Result<Value> {
        self.request("GET", path, None)
    }
    /// GitHub's POST /user/repos can return before the repository's first
    /// GET/ref is visible. Retry only those GETs, never a write.
    fn get_eventually(&self, path: &str) -> Result<Value> {
        const ATTEMPTS: usize = 7;
        for attempt in 0..ATTEMPTS {
            let value = self.api("GET", &format!("/repos/{}{}", self.repo, path), None, true)?;
            if !value.is_null() {
                return Ok(value);
            }
            if attempt + 1 < ATTEMPTS {
                std::thread::sleep(std::time::Duration::from_millis(100 * (attempt as u64 + 1)));
            }
        }
        Err("저장소가 아직 준비되지 않았거나 접근할 수 없어요. 토큰의 저장소 범위와 Contents 읽기·쓰기를 확인하고 잠시 뒤 다시 시도하세요.".into())
    }
    fn post(&self, path: &str, data: Value) -> Result<Value> {
        self.request("POST", path, Some(data))
    }
    fn blob(&self, sha: &str) -> Result<Vec<u8>> {
        if sha.len() != 40 || !sha.bytes().all(|c| c.is_ascii_hexdigit()) {
            return Err(MISSING.into());
        }
        let v = self.get(&format!("/git/blobs/{sha}"))?;
        if v["encoding"] != "base64" {
            return Err(MISSING.into());
        }
        let data = STANDARD.decode(require(&v, "content")?.replace(['\n', '\r'], ""))?;
        if v["size"].as_u64() != Some(data.len() as u64) {
            return Err(MISSING.into());
        }
        Ok(data)
    }
    fn put(&self, diff: &mut Vec<Value>, path: &str, bytes: Vec<u8>) -> Result<()> {
        let v = self.post(
            "/git/blobs",
            json!({"encoding":"base64","content":STANDARD.encode(bytes)}),
        )?;
        diff.push(json!({"path":path,"mode":"100644","type":"blob","sha":require(&v,"sha")?}));
        Ok(())
    }
}
fn crypt(key: &[u8], mut bytes: Vec<u8>, seal: bool) -> Result<Vec<u8>> {
    if seal {
        bytes.resize(bytes.len() + 60, 0);
    }
    // The slice is allocated for the full envelope, and the key is separately owned.
    if unsafe {
        teum::teum_backup_crypt(
            seal as i32,
            key.as_ptr(),
            key.len(),
            bytes.as_mut_ptr(),
            bytes.len(),
        )
    } != 1
    {
        return Err(MISSING.into());
    }
    if !seal {
        bytes.truncate(bytes.len() - 60)
    }
    Ok(bytes)
}
fn fingerprint(n: &Note) -> Result<String> {
    let mut row = n.row.clone();
    row["date"] = json!(n.date);
    Ok(format!("{:x}", Sha256::digest(serde_json::to_vec(&row)?)))
}
fn snapshot(notes: &BTreeMap<String, Note>) -> Result<BTreeMap<String, String>> {
    notes
        .iter()
        .filter(|(_, n)| n.deleted.is_none())
        .map(|(k, n)| Ok((k.clone(), fingerprint(n)?)))
        .collect()
}
// Older nonempty backups predate the atomic index. Require a matching
// index before interpreting any missing note as an intentional deletion.
fn verify_index(
    base: &BTreeMap<String, String>,
    paths: &BTreeMap<String, String>,
    index: Option<&Value>,
) -> Result<()> {
    let missing = base.keys().any(|id| !paths.contains_key(id));
    let required =
        missing || paths.is_empty() || index.is_some_and(|v| v["syncType"] == "single_commit");
    if index.is_some_and(|v| !v.is_object())
        || (required
            && !index.is_some_and(|v| {
                v["version"] == "3.0" && v["noteCount"].as_u64() == Some(paths.len() as u64)
            }))
    {
        return Err(
            "백업의 메모 개수가 맞지 않아 동기화를 중단했어요. 이 기기에는 변경 사항이 없어요."
                .into(),
        );
    }
    Ok(())
}

fn reconcile(
    db: &mut Db,
    mut remote: BTreeMap<String, Note>,
) -> Result<(Vec<String>, Vec<String>)> {
    let plan = teum::dispatch(
        json!({"op":"sync.plan","base":serde_json::to_string(&db.base)?,
        "local":serde_json::to_string(&snapshot(&db.notes)?)?,"remote":serde_json::to_string(&snapshot(&remote)?)?}),
    )?;
    let (mut writes, mut deletes) = (vec![], vec![]);
    for action in plan["actions"].as_array().ok_or(MISSING)? {
        let id = require(action, "id")?;
        let kind = require(action, "kind")?;
        match kind {
            "absent" => (),
            "same" => {
                // A previous desktop build may have saved the references alone.
                if let (Some(local), Some(incoming)) = (db.notes.get_mut(id), remote.remove(id)) {
                    local.photos = incoming.photos;
                }
            }
            "pull" | "conflict" => {
                if kind == "conflict" {
                    let copy = require(action, "copy")?.to_string();
                    let mut original = db.notes.get(id).ok_or(MISSING)?.clone();
                    photos::fork(&mut original)?;
                    if original.row["audioRecordingIds"]
                        .as_array()
                        .is_some_and(|a| a.len() > 1)
                    {
                        return Err("첨부가 있는 메모가 양쪽에서 변경됐습니다. 모바일에서 먼저 동기화하세요.".into());
                    }
                    original.row["id"] = json!(copy);
                    if original.audio.is_some() {
                        // A local file (or a shared cache entry) is not a globally
                        // unique track. iOS assigns each ID to exactly one note.
                        let new_id = uuid()?;
                        let mut track = original.track().cloned().unwrap_or_else(|| json!({}));
                        track["id"] = json!(new_id);
                        if track.get("noteId").is_some() {
                            track["noteId"] = json!(copy);
                        }
                        original.row["audioRecordingIds"] = json!([new_id]);
                        original.row["audioMetadata"] = json!([track]);
                        original.audio_local = true;
                    }
                    if db.notes.insert(copy.clone(), original).is_some() {
                        return Err(MISSING.into());
                    }
                    writes.push(copy);
                }
                db.notes
                    .insert(id.into(), remote.remove(id).ok_or(MISSING)?);
            }
            "push" => {
                if let (Some(local), Some(incoming)) = (db.notes.get_mut(id), remote.remove(id)) {
                    for (photo, name) in incoming.photos {
                        if local.row["mediaAttachmentIds"]
                            .as_array()
                            .is_some_and(|ids| {
                                ids.iter()
                                    .any(|value| value.as_str() == Some(photo.as_str()))
                            })
                        {
                            local.photos.entry(photo).or_insert(name);
                        }
                    }
                }
                writes.push(id.into());
            }
            "delete" => deletes.push(id.into()),
            "trash" => {
                db.notes.get_mut(id).ok_or(MISSING)?.deleted = Some(Utc::now().timestamp_millis())
            }
            _ => return Err(MISSING.into()),
        }
    }
    Ok((writes, deletes))
}
#[path = "audio.rs"]
mod audio;
#[path = "sync_media.rs"]
mod media;
pub(super) use audio::Downloads;
fn remote_note(
    git: &Git<'_>,
    files: &BTreeMap<String, String>,
    key: &[u8],
    downloads: &mut Downloads<'_>,
    durations: &mut BTreeMap<String, f64>,
    path: &str,
    sha: &str,
) -> Result<Note> {
    let packet: Value = serde_json::from_slice(&crypt(key, git.blob(sha)?, false)?)?;
    let rows = packet["notes"].as_array().ok_or(MISSING)?;
    if packet["version"] != "2.0"
        || rows.len() != 1
        || packet["ddays"].as_array().is_some_and(|x| !x.is_empty())
    {
        return Err(MISSING.into());
    }
    let mut row = rows[0].clone();
    let id = require(&row, "id")?.to_uppercase();
    if !valid_id(&id)
        || !path
            .to_lowercase()
            .ends_with(&format!("/{}.enc", id.to_lowercase()))
    {
        return Err(MISSING.into());
    }
    row["id"] = json!(id);
    let date = DateTime::parse_from_rfc3339(require(&row, "date")?)?.timestamp_millis();
    require(&row, "text")?;
    let mut audio = None;
    if !row["audioRecordingIds"].is_null() {
        for raw in row["audioRecordingIds"].as_array().ok_or(MISSING)? {
            let rec = raw.as_str().filter(|s| valid_id(s)).ok_or(MISSING)?;
            let suffix = format!("/{id}/{rec}.json").to_ascii_lowercase();
            let (meta_path, meta_sha) = files
                .iter()
                .rev()
                .find(|(p, _)| p.starts_with("audio/") && p.to_ascii_lowercase().ends_with(&suffix))
                .ok_or(MISSING)?;
            let meta: Value = serde_json::from_slice(&git.blob(meta_sha)?)?;
            let file = require(&meta, "fileName")?;
            let size = meta["fileSize"]
                .as_u64()
                .filter(|n| (1..=100_000_000).contains(n))
                .ok_or(MISSING)?;
            if !require(&meta, "id")?.eq_ignore_ascii_case(rec)
                || !require(&meta, "noteId")?.eq_ignore_ascii_case(&id)
                || file.contains(['/', '\\'])
                || file.chars().any(char::is_control)
            {
                return Err(MISSING.into());
            }
            let remote_path = format!("{}/{}", meta_path.rsplit_once('/').ok_or(MISSING)?.0, file);
            let blob = files.get(&remote_path).ok_or(MISSING)?;
            // The desktop player uses one track. Retain all other references verbatim.
            if audio.is_none() {
                let ext = file.rsplit_once('.').ok_or(MISSING)?.1.to_ascii_lowercase();
                let hash = meta["sha256Hash"].as_str().filter(|s| !s.is_empty());
                if photos::is_photo(&ext) {
                    return Err(MISSING.into());
                }
                audio = downloads.fetch(&ext, size, hash, || crypt(key, git.blob(blob)?, false))?;
                if let (Some(name), Some(duration)) =
                    (&audio, meta["duration"].as_f64().filter(|d| *d > 0.0))
                {
                    durations.insert(name.clone(), duration);
                }
            }
        }
    }
    Ok(Note {
        row,
        date,
        audio,
        audio_local: false,
        photos: BTreeMap::new(),
        deleted: None,
    })
}
// This JSON is public to repository readers. Only the encrypted note contains speech.
fn audio_sidecar(
    n: &Note,
    rec: &str,
    id: &str,
    name: &str,
    data: &[u8],
    durations: &BTreeMap<String, f64>,
) -> Value {
    let duration = n.duration(durations).unwrap_or(0.0);
    json!({"id":rec,"noteId":id,"fileName":name,"duration":duration,"fileSize":data.len(),
        "createdAt":(n.date as f64/1000.)-978307200., "transcription":"",
        "sha256Hash":format!("{:x}",Sha256::digest(data))})
}

// A recording cached from an earlier backup is not present in the next
// repository. A new note there must include its audio and JSON together.
fn needs_audio_upload(n: &Note, home: &Path) -> Result<bool> {
    let refs = &n.row["audioRecordingIds"];
    if refs.is_null() && n.audio.is_none() {
        return Ok(false);
    }
    let tracks = refs.as_array().ok_or(MISSING)?;
    if tracks.is_empty() && n.audio.is_none() {
        return Ok(false);
    }
    if tracks.len() != 1 || !tracks[0].as_str().is_some_and(valid_id) || n.audio.is_none() {
        return Err("모든 녹음 원본이 있는 모바일 기기에서 먼저 백업을 연결하세요.".into());
    }
    let file = attachment(home, n.audio.as_deref().ok_or(MISSING)?)?;
    let info = fs::metadata(file).map_err(|_| MISSING)?;
    if !info.is_file() || !(1..=100_000_000).contains(&info.len()) {
        return Err(MISSING.into());
    }
    Ok(true)
}

fn publish_note(
    git: &Git<'_>,
    key: &[u8],
    diff: &mut Vec<Value>,
    n: &Note,
    home: &Path,
    path: &str,
    durations: &BTreeMap<String, f64>,
) -> Result<()> {
    if n.audio_local {
        let name = n.audio.as_deref().ok_or(MISSING)?;
        let data = fs::read(attachment(home, name)?)?;
        if !(1..=100_000_000).contains(&data.len()) {
            return Err("Invalid recording size".into());
        }
        let rec = n.single_recording_id().ok_or(MISSING)?;
        let id = require(&n.row, "id")?;
        let dir = format!("audio/{}/{id}", local(n.date)?.format("%Y/%m"));
        let ext = name.rsplit_once('.').ok_or(MISSING)?.1;
        let filename = format!("{rec}.{ext}");
        let meta = audio_sidecar(n, rec, id, &filename, &data, durations);
        git.put(diff, &format!("{dir}/{filename}"), crypt(key, data, true)?)?;
        git.put(
            diff,
            &format!("{dir}/{rec}.json"),
            serde_json::to_vec(&meta)?,
        )?;
    }
    let v = json!({"version":"2.0","timestamp":iso(n.date)?,"notes":[n.row],"ddays":[],
        "hasAudioContent":n.audio.is_some(),"hasMediaContent":n.media_count()>0});
    git.put(diff, path, crypt(key, serde_json::to_vec(&v)?, true)?)
}
fn verify_account(git: &Git<'_>) -> Result<Value> {
    let user = git.api("GET", "/user", None, false)?;
    if !require(&user, "login")?.eq_ignore_ascii_case(git.repo.split('/').next().ok_or(MISSING)?) {
        return Err(
            "연결할 백업과 다른 계정의 토큰이에요. 백업을 만든 계정에서 발급하세요.".into(),
        );
    }
    Ok(user)
}

fn verify_repository<'a>(repo: &str, info: &'a Value) -> Result<&'a str> {
    let branch = require(info, "default_branch")?;
    if info["private"] != true
        || info["archived"] == true
        || info["disabled"] == true
        || info["permissions"]["push"] == false
        || !require(info, "full_name")?.eq_ignore_ascii_case(repo)
        || !branch
            .bytes()
            .all(|c| c.is_ascii_alphanumeric() || b"_.-".contains(&c))
    {
        return Err(MISSING.into());
    }
    Ok(branch)
}

fn backup_key(login: &Value) -> Result<Zeroizing<Vec<u8>>> {
    let keydata = teum::dispatch(json!({"op":"backup.derive","seed":login["seed"]}))?;
    Ok(Zeroizing::new(STANDARD.decode(require(&keydata, "key")?)?))
}

fn open_marker(key: &[u8], sealed: Vec<u8>) -> Result<()> {
    let bytes = crypt(key, sealed, false)
        .map_err(|_| "복구 문구로 백업을 열지 못했어요. 단어와 순서를 확인하세요.")?;
    let marker: Value = serde_json::from_slice(&bytes)?;
    if marker["encryption"]["algorithm"] != "AES-256-GCM"
        || marker["encryption"]["keyDerivation"] != "BIP39"
        || marker["version"] != "3.0"
    {
        return Err(MISSING.into());
    }
    Ok(())
}

/// Read-only until the new token has opened this device's own backup. The saved
/// token has usually expired, so nothing here is sent to GitHub with it.
fn replace_token(db: &Db, v: &Value) -> Result<()> {
    let repo = db.repo.as_deref().ok_or("먼저 GitHub 백업을 연결하세요.")?;
    let token = onboarding::token(v)?;
    let mut login: Value = serde_json::from_slice(&vault::get()?)?;
    if login["repo"] != repo {
        return Err(MISSING.into());
    }
    let git = Git::new(token, repo);
    verify_account(&git)?;
    let info = git.get("")?;
    if db.repo_id.is_some_and(|id| info["id"].as_u64() != Some(id)) {
        return Err("지금 연결된 백업과 다른 저장소예요. 토큰을 바꾸지 않았어요.".into());
    }
    if info["permissions"]["push"] != true {
        return Err(
            "이 토큰으로는 백업에 쓸 수 없어요. 토큰 발급하기로 새 토큰을 만들어 주세요.".into(),
        );
    }
    verify_repository(repo, &info)?;
    let marker = git.get(&format!("/contents/{MARKER}"))?;
    let sealed = git.blob(require(&marker, "sha")?)?;
    open_marker(&backup_key(&login)?, sealed)
        .map_err(|_| "백업이 이 기기의 복구 문구와 맞지 않아요. 토큰을 바꾸지 않았어요.")?;
    login["token"] = json!(token);
    vault::set(&Zeroizing::new(serde_json::to_vec(&login)?))
}

pub fn run(db: &mut Db, v: &Value, home: &Path, downloads: &mut Downloads<'_>) -> Result<()> {
    let op = require(v, "op")?;
    if op == "disconnect" {
        if db.repo.is_some() {
            vault::clear()?;
        }
        db.base.clear();
        db.head = None;
        db.media_ready = false;
        db.validator = None;
        db.verified_at = None;
        db.repo = None;
        db.repo_id = None;
        db.marker = None;
        return Ok(());
    }
    if op == "githubToken" {
        replace_token(db, v)?;
        // The new login is saved from here on, so a failed sync is not a refused token.
        return run(db, &json!({"op":"sync"}), home, downloads)
            .map_err(|error| TokenError::Replaced(error.to_string()).into());
    }
    let creating = op == "githubCreate";
    let new_link = matches!(op, "connect" | "githubConnect" | "githubCreate");
    if new_link && db.repo.is_some() {
        return Err("먼저 기존 연결을 해제하세요.".into());
    }
    if !new_link && db.repo.is_none() {
        return Ok(());
    }
    let login: Value = if op == "githubConnect" || creating {
        onboarding::credentials(v)?
    } else if new_link {
        teum::dispatch(json!({"op":"pair.open","packet":v["packet"],"code":v["code"]}))?
    } else {
        serde_json::from_slice(&vault::get()?)?
    };
    let repo = require(&login, "repo")?;
    let token = require(&login, "token")?;
    if db.repo.as_ref().is_some_and(|name| name != repo) {
        return Err(MISSING.into());
    }
    let git = Git::new(token, repo);
    let owner = if new_link {
        verify_account(&git)?["id"].as_u64().filter(|id| *id > 0)
    } else {
        None
    };
    // Only a connected device can offer to replace its saved token.
    let expired = |error: Box<dyn std::error::Error>| {
        if !new_link && error.to_string() == EXPIRED {
            TokenError::Expired.into()
        } else {
            error
        }
    };
    let now = Utc::now().timestamp();
    if !new_link
        && !db.dirty
        && db.media_ready
        && v["probe"] == true
        && db
            .verified_at
            .is_some_and(|time| (0..300).contains(&now.saturating_sub(time)))
        && git.unchanged(db).map_err(expired)?
    {
        return Ok(());
    }
    // A missing marker is allowed only for this account's verified creation.
    let creation = if creating {
        for note in db.notes.values().filter(|n| n.deleted.is_none()) {
            needs_audio_upload(note, home)?;
        }
        Some(onboarding::create(&git, home, owner.ok_or(MISSING)?)?)
    } else {
        None
    };
    sync_repository(db, &git, &login, home, downloads, creation.as_ref(), now).map_err(|error| {
        if creating && !error.is::<CreateError>() {
            CreateError::Pending(error.to_string()).into()
        } else {
            expired(error)
        }
    })
}

fn sync_repository(
    db: &mut Db,
    git: &Git<'_>,
    login: &Value,
    home: &Path,
    downloads: &mut Downloads<'_>,
    creation: Option<&onboarding::Creation>,
    now: i64,
) -> Result<()> {
    let repo = git.repo;
    let new_link = db.repo.is_none();
    let creating = creation.is_some();
    let info = if creating {
        git.get_eventually("")?
    } else {
        git.get("")?
    };
    let identity = info["id"].as_u64().ok_or(MISSING)?;
    if creation.is_some_and(|receipt| !receipt.matches(&info))
        || db.repo_id.is_some_and(|id| id != identity)
    {
        return Err(MISSING.into());
    }
    let branch = verify_repository(repo, &info)?;
    let reference = if creating {
        git.get_eventually(&format!("/git/ref/heads/{branch}"))?
    } else {
        git.get(&format!("/git/ref/heads/{branch}"))?
    };
    let head = require(&reference["object"], "sha")?;
    db.verified_at = Some(now);
    if db.media_ready && db.head.as_deref() == Some(head) && !db.dirty && !new_link {
        return Ok(());
    }
    let commit = git.get(&format!("/git/commits/{head}"))?;
    let tree = require(&commit["tree"], "sha")?;
    let listing = git.get(&format!("/git/trees/{tree}?recursive=1"))?;
    if listing["truncated"] != false {
        return Err(MISSING.into());
    }
    let mut files = BTreeMap::new();
    for item in listing["tree"].as_array().ok_or(MISSING)? {
        if item["type"] == "tree" {
            continue;
        }
        if item["type"] != "blob"
            || item["mode"] != "100644"
            || files
                .insert(
                    require(item, "path")?.to_owned(),
                    require(item, "sha")?.to_owned(),
                )
                .is_some()
        {
            return Err(MISSING.into());
        }
    }
    // A previous PATCH may have landed even if the connection failed. Then continue
    // as an ordinary connection. Never initialize over unrelated user data.
    let initializing = creating && !files.contains_key(MARKER);
    if initializing
        && (files.len() != 1
            || !files.contains_key("README.md")
            || !commit["parents"].as_array().is_some_and(Vec::is_empty))
    {
        return Err(MISSING.into());
    }
    let key = backup_key(login)?;
    let mut diff = vec![];
    let marker_sha = if initializing {
        let data = serde_json::to_vec(&onboarding::marker()?)?;
        git.put(&mut diff, MARKER, crypt(&key, data, true)?)?;
        require(&diff[0], "sha")?.to_owned()
    } else {
        let sha = files.get(MARKER).ok_or(MISSING)?;
        let sealed = git.blob(sha)?;
        open_marker(&key, sealed).map_err(|error| {
            if creating {
                CreateError::Recover.into()
            } else {
                error
            }
        })?;
        sha.clone()
    };
    if db.marker.as_deref() != Some(&marker_sha) {
        db.base.clear();
    }
    let manifest = match files.get(media::PATH) {
        Some(sha) => media::Manifest::parse(&git.blob(sha)?)?,
        None => media::Manifest::default(),
    };
    let mut remote = BTreeMap::new();
    let mut paths = BTreeMap::new();
    for (path, sha) in files
        .iter()
        .filter(|(path, _)| path.starts_with("notes/") && path.ends_with(".enc"))
    {
        let mut n = remote_note(
            git,
            &files,
            &key,
            downloads,
            &mut db.audio_durations,
            path,
            sha,
        )?;
        manifest.download(git, &files, &key, downloads, &mut n)?;
        let id = require(&n.row, "id")?.to_string();
        if paths.insert(id.clone(), path.clone()).is_some() {
            return Err(MISSING.into());
        }
        remote.insert(id, n);
    }
    let index: Option<Value> = match files
        .get("metadata.json")
        .or_else(|| files.get("manifest.json"))
    {
        Some(sha) => Some(serde_json::from_slice(&git.blob(sha)?)?),
        None => None,
    };
    if !initializing {
        verify_index(&db.base, &paths, index.as_ref())?;
    }
    let (writes, deletes) = reconcile(db, remote)?;
    downloads.install(db)?;
    for id in writes {
        let n = db.notes.get_mut(&id).ok_or(MISSING)?;
        if !paths.contains_key(&id) {
            n.audio_local = needs_audio_upload(n, home)?;
        }
        let path = paths.get(&id).cloned().unwrap_or(format!(
            "notes/{}/{}.enc",
            local(n.date)?.format("%Y/%m"),
            id.to_lowercase()
        ));
        publish_note(git, &key, &mut diff, n, home, &path, &db.audio_durations)?;
        n.audio_local = false;
    }
    for id in deletes {
        diff.push(
            json!({"path":paths.get(&id).ok_or(MISSING)?,"mode":"100644","type":"blob","sha":null}),
        );
    }
    let base = snapshot(&db.notes)?;
    let mut final_head = head.to_string();
    if !diff.is_empty() {
        if files.contains_key(media::PATH)
            || db
                .notes
                .values()
                .any(|n| n.deleted.is_none() && n.media_count() > 0)
        {
            let record = manifest.rebuild(db, home, |path, bytes| {
                git.put(&mut diff, path, crypt(&key, bytes, true)?)
            })?;
            git.put(&mut diff, media::PATH, serde_json::to_vec(&record)?)?;
        }
        let metadata = json!({"version":"3.0","noteCount":base.len(),"syncDate":iso(Utc::now().timestamp_millis())?,"syncType":"single_commit"});
        git.put(&mut diff, "metadata.json", serde_json::to_vec(&metadata)?)?;
        let tree = git.post("/git/trees", json!({"base_tree":tree,"tree":diff}))?;
        let commit = git.post(
            "/git/commits",
            json!({"parents":[head],"message":"Teum sync","tree":require(&tree,"sha")?}),
        )?;
        final_head = require(&commit, "sha")?.to_string();
        git.request(
            "PATCH",
            &format!("/git/refs/heads/{branch}"),
            Some(json!({"sha":final_head,"force":false})),
        )?;
    } else {
        // A pull can take several seconds. Do not advance the local baseline
        // if another device has replaced this revision in the meantime.
        let current = git.get(&format!("/git/ref/heads/{branch}"))?;
        if require(&current["object"], "sha")? != head {
            return Err("다른 기기에서 백업을 변경했어요. 다음 동기화에서 다시 시도해요.".into());
        }
    }
    if new_link {
        vault::set(&Zeroizing::new(serde_json::to_vec(login)?))?;
    }
    db.repo_id = Some(identity);
    db.marker = Some(marker_sha);
    db.repo = Some(repo.to_string());
    db.base = base;
    db.head = Some(final_head);
    db.dirty = false;
    db.media_ready = true;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    const A: &str = "17B61CEF-B6D0-4A1E-8C70-E4C6BA36A2FD";
    const B: &str = "FD81CCD9-EBA0-463A-ABC4-00DFF13B811D";
    fn note(id: &str, text: &str) -> Note {
        Note {
            row: json!({"id":id,"text":text,"date":"2026-12-18T00:00:00Z"}),
            date: 1797552000000,
            deleted: None,
            audio: None,
            audio_local: false,
            photos: BTreeMap::new(),
        }
    }
    #[test]
    fn clear_sidecar_has_no_speech_or_recognition_state() {
        let mut n = note(A, "private words");
        n.row["audioRecordingIds"] = json!([B]);
        n.row["audioMetadata"] = json!([{"id":A,"duration":2},{"id":B,"duration":13,
            "transcription":"private words","transcriptionError":"private error","transcriptionStatus":"permission"}]);
        let value = audio_sidecar(&n, B, A, "take.m4a", &[1, 2, 3], &BTreeMap::new());
        assert_eq!(value["transcription"], "");
        assert_eq!(value["duration"], 13.0);
        assert!(value.get("transcriptionStatus").is_none());
        assert!(value.get("transcriptionError").is_none());
        assert!(!value.to_string().contains("private"));
        assert_eq!(n.track().unwrap()["transcription"], "private words");
    }

    #[test]
    fn partial_tree_cannot_remove_a_local_note() {
        let mut remote = BTreeMap::from([(A.to_string(), "note".to_string())]);
        let empty = BTreeMap::new();
        let index = json!({"version":"3.0","syncType":"single_commit","noteCount":1});
        assert!(verify_index(&empty, &remote, None).is_ok());
        assert!(verify_index(&empty, &empty, None).is_err());
        assert!(verify_index(&remote, &empty, Some(&index)).is_err());
        let mut base = remote.clone();
        base.insert(B.to_string(), "second".to_string());
        assert!(verify_index(&base, &remote, None).is_err());
        assert!(verify_index(&base, &remote, Some(&index)).is_ok());
        remote.insert(B.to_string(), "second".to_string());
        assert!(verify_index(&empty, &remote, Some(&index)).is_err());
    }

    #[test]
    fn initial_union_then_confirmed_remote_delete() {
        let mut db = Db::default();
        db.notes.insert(A.into(), note(A, "이 기기"));
        let other = BTreeMap::from([(B.to_string(), note(B, "다른 기기"))]);
        let (uploads, removals) = reconcile(&mut db, other.clone()).unwrap();
        assert_eq!(uploads, [A]);
        assert!(removals.is_empty());
        assert_eq!(db.notes[B].text(), "다른 기기");
        db.base = snapshot(&db.notes).unwrap();
        assert_eq!(reconcile(&mut db, other).unwrap(), (vec![], vec![]));
        assert!(db.notes[A].deleted.is_some());
        assert!(db.notes[B].deleted.is_none());
    }
    #[test]
    fn simultaneous_edit_preserves_both_and_converges() {
        let mut db = Db::default();
        db.base
            .insert(A.into(), fingerprint(&note(A, "초안")).unwrap());
        db.notes.insert(A.into(), note(A, "Mac"));
        let mut remote = BTreeMap::from([(A.to_string(), note(A, "Android"))]);
        let (writes, removals) = reconcile(&mut db, remote.clone()).unwrap();
        assert!(removals.is_empty());
        assert_eq!(writes.len(), 1);
        assert_ne!(writes[0], A);
        assert_eq!(db.notes[&writes[0]].text(), "Mac");
        assert_eq!(db.notes[A].text(), "Android");
        remote.insert(writes[0].clone(), db.notes[&writes[0]].clone());
        db.base = snapshot(&db.notes).unwrap();
        assert_eq!(reconcile(&mut db, remote).unwrap(), (vec![], vec![]));
        assert_eq!(db.notes.len(), 2);
    }
}
