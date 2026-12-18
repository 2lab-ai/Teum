//! GitHub Git Data API. All reads are pinned to a tree. Unchanged blobs survive intact.
//! Push only after a successful read, validation and three-way reconciliation.
use super::*;
use base64::{engine::general_purpose::STANDARD, Engine};
use sha2::{Digest, Sha256};
use zeroize::Zeroizing;
const MARKER: &str = ".2lab-backup.json";
const MISSING: &str = "백업을 검증할 수 없습니다. 기기의 기록을 유지합니다.";
struct Git<'a> {
    agent: ureq::Agent,
    token: &'a str,
    repo: &'a str,
}
impl Git<'_> {
    fn request(&self, method: &str, path: &str, body: Option<Value>) -> Result<Value> {
        let uri = if path == "@owner" {
            "https://api.github.com/user".into()
        } else {
            format!("https://api.github.com/repos/{}{}", self.repo, path)
        };
        let req = self
            .agent
            .request(method, &uri)
            .set("Accept", "application/vnd.github+json")
            .set("User-Agent", "Teum-Desktop")
            .set("Authorization", &format!("Bearer {}", self.token));
        let res = match body {
            Some(v) => req.send_json(v),
            None => req.call(),
        }
        .map_err(|_| "GitHub에 연결하지 못했습니다. 권한과 원격 변경을 확인하세요.")?;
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
        let res = req.call().map_err(|_| "GitHub 변경 확인에 실패했습니다.")?;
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
            "same" | "absent" => (),
            "pull" | "conflict" => {
                if kind == "conflict" {
                    let copy = require(action, "copy")?.to_string();
                    let mut original = db.notes.get(id).ok_or(MISSING)?.clone();
                    if original.media_count() != 0
                        || original.row["audioRecordingIds"]
                            .as_array()
                            .is_some_and(|a| a.len() > 1)
                    {
                        return Err("첨부가 있는 메모가 양쪽에서 변경됐습니다. 모바일에서 먼저 동기화하세요.".into());
                    }
                    original.row["id"] = json!(copy);
                    if let Some(name) = &original.audio {
                        original.audio_local = true;
                        let new_id = name.split('.').next().ok_or(MISSING)?.to_uppercase();
                        original.row["audioRecordingIds"] = json!([new_id]);
                        if let Some(a) = original.row["audioMetadata"]
                            .as_array_mut()
                            .and_then(|xs| xs.first_mut())
                        {
                            a["id"] = json!(new_id)
                        }
                    }
                    if db.notes.insert(copy.clone(), original).is_some() {
                        return Err(MISSING.into());
                    }
                    writes.push(copy);
                }
                db.notes
                    .insert(id.into(), remote.remove(id).ok_or(MISSING)?);
            }
            "push" => writes.push(id.into()),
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
pub(super) use audio::Downloads;
fn remote_note(
    git: &Git<'_>,
    files: &BTreeMap<String, String>,
    key: &[u8],
    downloads: &mut Downloads<'_>,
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
                audio = downloads.fetch(&ext, size, hash, || crypt(key, git.blob(blob)?, false))?;
            }
        }
    }
    Ok(Note {
        row,
        date,
        audio,
        audio_local: false,
        deleted: None,
    })
}
fn publish_note(
    git: &Git<'_>,
    key: &[u8],
    diff: &mut Vec<Value>,
    n: &Note,
    home: &Path,
    path: &str,
) -> Result<()> {
    if n.audio_local {
        let name = n.audio.as_deref().ok_or(MISSING)?;
        let data = fs::read(attachment(home, name)?)?;
        if data.len() > 100_000_000 {
            return Err("Recording too large".into());
        }
        let rec = n.row["audioRecordingIds"][0].as_str().ok_or(MISSING)?;
        let id = require(&n.row, "id")?;
        let dir = format!("audio/{}/{id}", local(n.date)?.format("%Y/%m"));
        let duration = n.row["audioMetadata"][0]["duration"]
            .as_f64()
            .unwrap_or(0.0);
        let meta = json!({"id":rec,"noteId":id,"fileName":name,"duration":duration,"fileSize":data.len(),
            "createdAt":(n.date as f64/1000.)-978307200.,"transcription":"","sha256Hash":format!("{:x}",Sha256::digest(&data))});
        git.put(diff, &format!("{dir}/{name}"), crypt(key, data, true)?)?;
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
pub fn run(db: &mut Db, v: &Value, home: &Path) -> Result<()> {
    let op = require(v, "op")?;
    if op == "disconnect" {
        if db.repo.is_some() {
            vault::clear()?;
        }
        db.base.clear();
        db.head = None;
        db.validator = None;
        db.verified_at = None;
        db.repo = None;
        db.repo_id = None;
        db.marker = None;
        return Ok(());
    }
    let new_link = op == "connect";
    if new_link && db.repo.is_some() {
        return Err("먼저 기존 연결을 해제하세요.".into());
    }
    if !new_link && db.repo.is_none() {
        return Ok(());
    }
    let login: Value = if new_link {
        teum::dispatch(json!({"op":"pair.open","packet":v["packet"],"code":v["code"]}))?
    } else {
        serde_json::from_slice(&vault::get()?)?
    };
    let repo = require(&login, "repo")?;
    let token = require(&login, "token")?;
    if db.repo.as_ref().is_some_and(|name| name != repo) {
        return Err(MISSING.into());
    }
    let git = Git {
        agent: ureq::AgentBuilder::new()
            .timeout(std::time::Duration::from_secs(40))
            .redirects(0)
            .build(),
        repo,
        token,
    };
    if new_link {
        let user = git.get("@owner")?;
        if !require(&user, "login")?.eq_ignore_ascii_case(repo.split('/').next().ok_or(MISSING)?) {
            return Err(MISSING.into());
        }
    }
    let now = Utc::now().timestamp();
    if !new_link
        && !db.dirty
        && v["probe"] == true
        && db
            .verified_at
            .is_some_and(|time| (0..300).contains(&now.saturating_sub(time)))
        && git.unchanged(db)?
    {
        return Ok(());
    }
    let info = git.get("")?;
    let identity = info["id"].as_u64().ok_or(MISSING)?;
    if db.repo_id.is_some_and(|id| id != identity) {
        return Err(MISSING.into());
    }
    let branch = require(&info, "default_branch")?;
    if info["private"] != true
        || !require(&info, "full_name")?.eq_ignore_ascii_case(repo)
        || !branch
            .bytes()
            .all(|c| c.is_ascii_alphanumeric() || b"_.-".contains(&c))
    {
        return Err(MISSING.into());
    }
    let reference = git.get(&format!("/git/ref/heads/{branch}"))?;
    let head = require(&reference["object"], "sha")?;
    db.verified_at = Some(now);
    if db.head.as_deref() == Some(head) && !db.dirty && !new_link {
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
    let marker_sha = files.get(MARKER).ok_or(MISSING)?;
    if db.marker.as_deref() != Some(marker_sha) {
        db.base.clear();
    }
    let keydata = teum::dispatch(json!({"op":"backup.derive","seed":login["seed"]}))?;
    let key = Zeroizing::new(STANDARD.decode(require(&keydata, "key")?)?);
    let marker: Value = serde_json::from_slice(&crypt(
        &key,
        git.blob(files.get(MARKER).ok_or(MISSING)?)?,
        false,
    )?)?;
    if marker["encryption"]["algorithm"] != "AES-256-GCM"
        || marker["encryption"]["keyDerivation"] != "BIP39"
        || marker["version"] != "3.0"
    {
        return Err(MISSING.into());
    }
    let mut downloads = Downloads::new(home);
    let mut remote = BTreeMap::new();
    let mut paths = BTreeMap::new();
    for (path, sha) in files
        .iter()
        .filter(|(path, _)| path.starts_with("notes/") && path.ends_with(".enc"))
    {
        let n = remote_note(&git, &files, &key, &mut downloads, path, sha)?;
        let id = require(&n.row, "id")?.to_string();
        if paths.insert(id.clone(), path.clone()).is_some() {
            return Err(MISSING.into());
        }
        remote.insert(id, n);
    }
    if paths.is_empty() {
        let info: Value =
            serde_json::from_slice(&git.blob(files.get("metadata.json").ok_or(MISSING)?)?)?;
        if info["version"] != "3.0" || info["noteCount"] != 0 {
            return Err(MISSING.into());
        }
    }
    let (writes, deletes) = reconcile(db, remote)?;
    downloads.install(db)?;
    let mut diff = vec![];
    for id in writes {
        let n = db.notes.get_mut(&id).ok_or(MISSING)?;
        let path = paths.get(&id).cloned().unwrap_or(format!(
            "notes/{}/{}.enc",
            local(n.date)?.format("%Y/%m"),
            id.to_lowercase()
        ));
        publish_note(&git, &key, &mut diff, n, home, &path)?;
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
    }
    if new_link {
        vault::set(&Zeroizing::new(serde_json::to_vec(&login)?))?;
    }
    db.repo_id = Some(identity);
    db.marker = Some(marker_sha.clone());
    db.repo = Some(repo.to_string());
    db.base = base;
    db.head = Some(final_head);
    db.dirty = false;
    downloads.finish();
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
        }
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
