//! First-device setup. Never send saved credentials back to the WebKit snapshot.
use super::*;

pub(super) fn token(v: &Value) -> Result<&str> {
    let token = require(v, "token")?.trim();
    if !(1..=1024).contains(&token.len())
        || !token
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || b"_-".contains(&b))
    {
        return Err("GitHub에서 발급한 토큰을 확인하세요.".into());
    }
    Ok(token)
}
fn is_account(name: &str) -> bool {
    (1..=39).contains(&name.len()) && name.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'-')
}
fn valid_repo(repo: &str, login: &str) -> bool {
    repo.split_once('/').is_some_and(|(owner, name)| {
        is_account(owner)
            && owner.eq_ignore_ascii_case(login)
            && name.len() <= 100
            && name.strip_prefix("mono-backup-").is_some_and(|suffix| {
                !suffix.is_empty()
                    && suffix
                        .bytes()
                        .all(|b| b.is_ascii_alphanumeric() || b"_-.".contains(&b))
            })
    })
}
fn read_account(mut get: impl FnMut(&str) -> Result<Value>) -> Result<Value> {
    let user = get("/user")?;
    let login = require(&user, "login")?;
    if !is_account(login) {
        return Err(MISSING.into());
    }
    let mut repos = Vec::new();
    let mut unavailable = 0usize;
    let mut page = 1;
    loop {
        let response=get(&format!("/user/repos?visibility=private&affiliation=owner&sort=updated&per_page=100&page={page}"))?;
        let rows = response.as_array().ok_or(MISSING)?;
        for info in rows {
            let full = require(info, "full_name")?;
            if !valid_repo(full, login)
                || info["private"] != true
                || !require(&info["owner"], "login")?.eq_ignore_ascii_case(login)
            {
                continue;
            }
            if info["archived"] == true
                || info["disabled"] == true
                || info["permissions"]["push"] == false
            {
                unavailable += 1;
                continue;
            }
            let marker = get(&format!("/repos/{full}/contents/{MARKER}"))?;
            if marker["type"] == "file" && marker["size"].as_u64().is_some_and(|n| n > 0) {
                repos.push(full.to_owned());
            } else {
                unavailable += 1;
            }
        }
        if rows.len() < 100 {
            break;
        }
        page += 1;
    }
    Ok(json!({"login":login,"repositories":repos,"unavailable":unavailable}))
}

pub(crate) fn discover(v: &Value) -> Result<Value> {
    let client = Git::new(token(v)?, "");
    read_account(|path| client.api("GET", path, None, path.ends_with(MARKER)))
}

pub(crate) fn prepare() -> Result<Value> {
    let seed = teum::dispatch(json!({"op":"backup.generate"}))?;
    let name = format!("mono-backup-{}", &uuid()?.to_ascii_lowercase()[..10]);
    Ok(json!({"seed":seed["seed"],"name":name}))
}

pub(super) fn credentials(v: &Value) -> Result<Value> {
    let token = token(v)?;
    let repo = require(v, "repo")?;
    let login = require(v, "login")?;
    if !valid_repo(repo, login) || v["confirmed"] != true {
        return Err("저장소와 연결할 계정을 확인하세요.".into());
    }
    let seed = teum::dispatch(json!({"op":"backup.validate","seed":require(v,"seed")?}))?;
    if seed["valid"] != true {
        return Err("복구 문구 20단어의 순서와 철자를 확인하세요.".into());
    }
    Ok(json!({"repo":repo,"token":token,"seed":seed["seed"]}))
}

// A retry after POST must not call POST again or adopt an arbitrary repository
// with the same name. Keep one short-lived receipt under the journal lock.
// Only GitHub IDs and the initial repository coordinates are persisted here.
const RECEIPT: &str = ".github-create.json";
#[derive(Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub(super) struct Creation {
    repo: String,
    id: u64,
    owner: u64,
    branch: String,
    created: i64,
}
impl Creation {
    fn read(home: &Path) -> Result<Option<Self>> {
        use std::os::unix::fs::MetadataExt;
        let file = match fs::OpenOptions::new()
            .read(true)
            .custom_flags(libc::O_NOFOLLOW | libc::O_NONBLOCK)
            .open(home.join(RECEIPT))
        {
            Ok(f) => f,
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => return Ok(None),
            Err(_) => return Err(MISSING.into()),
        };
        let meta = file.metadata()?;
        if !meta.is_file()
            || meta.nlink() != 1
            || meta.uid() != unsafe { libc::geteuid() }
            || meta.mode() & 0o077 != 0
            || meta.len() > 4096
        {
            return Err(MISSING.into());
        }
        Ok(Some(
            serde_json::from_reader(file.take(4097)).map_err(|_| MISSING)?,
        ))
    }

    pub(super) fn matches(&self, info: &Value) -> bool {
        info["id"].as_u64() == Some(self.id)
            && info["owner"]["id"].as_u64() == Some(self.owner)
            && info["owner"]["login"]
                .as_str()
                .is_some_and(|login| valid_repo(&self.repo, login))
            && info["full_name"]
                .as_str()
                .is_some_and(|n| n.eq_ignore_ascii_case(&self.repo))
            && info["default_branch"] == self.branch
            && info["private"] == true
    }
}

pub(crate) fn finish_creation(home: &Path, db: &Db) {
    // Called only after a successful journal save, including recovery after
    // GitHub accepted the commit but its acknowledgement was lost.
    if let Ok(Some(previous)) = Creation::read(home) {
        if db.repo_id == Some(previous.id)
            && db
                .repo
                .as_ref()
                .is_some_and(|name| name.eq_ignore_ascii_case(&previous.repo))
        {
            let _ = fs::remove_file(home.join(RECEIPT));
        }
    }
}

pub(super) fn create(git: &Git<'_>, home: &Path, owner: u64) -> Result<Creation> {
    if let Some(previous) = Creation::read(home)? {
        if previous.repo.eq_ignore_ascii_case(git.repo) {
            if previous.owner != owner
                || previous.id == 0
                || !(0..3600).contains(&Utc::now().timestamp().saturating_sub(previous.created))
            {
                return Err(
                    "이전 생성 요청을 확인할 수 없어요. 기존 백업을 다시 검색하세요.".into(),
                );
            }
            return Ok(previous);
        }
    }
    let (_, name) = git.repo.split_once('/').ok_or(MISSING)?;
    let response = git.api(
        "POST",
        "/user/repos",
        Some(json!({"name":name,"private":true,"auto_init":true})),
        false,
    )?;
    let creation = Creation {
        repo: git.repo.to_owned(),
        id: response["id"]
            .as_u64()
            .filter(|id| *id != 0)
            .ok_or(MISSING)?,
        owner,
        branch: require(&response, "default_branch")?.into(),
        created: Utc::now().timestamp(),
    };
    if !creation.matches(&response) {
        return Err(MISSING.into());
    }
    save(&home.join(RECEIPT), &serde_json::to_vec(&creation)?).map_err(|_| {
        "저장소가 생성됐지만 이 기기에 상태를 저장할 수 없어요. 저장 공간과 파일 권한을 확인하세요."
    })?;
    Ok(creation)
}

pub(super) fn marker() -> Result<Value> {
    Ok(
        json!({"version":"3.0","appVersion":"1.0","platform":std::env::consts::OS,
         "createdAt":Utc::now().to_rfc3339_opts(SecondsFormat::Secs,true),
         "appIdentifierHash":&format!("{:x}",Sha256::digest(uuid()?.as_bytes()))[..16],
         "backupType":"full","encryption":{"algorithm":"AES-256-GCM","keyDerivation":"BIP39","seedVersion":"1.0"}}),
    )
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn discovery_reads_only_owned_private_backups_and_returns_no_token() {
        let mut urls = vec![];
        let account=read_account(|url| {
            urls.push(url.to_owned());
            if url=="/user" {return Ok(json!({"login":"me","token":"private-token"}));}
            if url.starts_with("/user/repos?") {
                return Ok(json!([
                  {"full_name":"me/other","private":true},
                  {"full_name":"me/mono-backup-public","private":false},
                  {"full_name":"someone/mono-backup-other","private":true},
                  {"full_name":"me/mono-backup-old","private":true,"owner":{"login":"me"},"archived":true},
                  {"full_name":"me/mono-backup-denied","private":true,"owner":{"login":"me"}},
                  {"full_name":"me/mono-backup-good","private":true,"owner":{"login":"me"}}]));
            }
            if url.contains("-denied/") {return Ok(Value::Null);}
            assert_eq!(url,"/repos/me/mono-backup-good/contents/.2lab-backup.json");
            Ok(json!({"type":"file","size":500}))
        }).unwrap();
        assert_eq!(urls.len(), 4);
        assert_eq!(
            account,
            json!({"login":"me","repositories":["me/mono-backup-good"],"unavailable":2})
        );
        assert!(!account.to_string().contains("private-token"));
        assert!(read_account(|_| Err("offline".into())).is_err());
    }
    #[test]
    fn user_confirmation_and_repository_scope_are_required_before_connecting() {
        let init = prepare().unwrap();
        let mut v = json!({"login":"owner","token":"synthetic","seed":init["seed"],"repo":format!("owner/{}",init["name"].as_str().unwrap())});
        assert!(credentials(&v).is_err());
        v["confirmed"] = json!(true);
        assert!(credentials(&v).is_ok());
        assert_eq!(
            init["seed"].as_str().unwrap().split_whitespace().count(),
            20
        );
        for repo in [
            "other/mono-backup-x",
            "owner/plain",
            "owner/mono-backup-",
            "owner/mono-backup-x/other",
            "owner/mono-backup-?",
        ] {
            v["repo"] = json!(repo);
            assert!(credentials(&v).is_err());
        }
        v["repo"] = json!("owner/mono-backup-good");
        v["token"] = json!("bad\nvalue");
        assert!(credentials(&v).is_err());
        v["token"] = json!("synthetic");
        v["seed"] = json!("bad words");
        assert!(credentials(&v).is_err());
        let m = marker().unwrap();
        assert_eq!(m["version"], "3.0");
        assert_eq!(m["encryption"]["keyDerivation"], "BIP39");
    }
}
