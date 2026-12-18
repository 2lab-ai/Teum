//! A user transfers the encrypted file and reads the independent code to their other
//! device. No server receives a link secret. Expiry is enforced by the importing app.
use aes_gcm::{
    aead::{rand_core::RngCore, AeadInPlace, OsRng},
    Aes256Gcm, KeyInit, Nonce, Tag,
};
use base64::{engine::general_purpose::STANDARD, Engine};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use sha2::{Digest, Sha256};
use std::time::{SystemTime, UNIX_EPOCH};
use zeroize::{Zeroize, Zeroizing};

const TTL: u64 = 600;
const AAD: &[u8] = b"Teum: authorized device transfer";
const INVALID: &str = "Invalid or expired Teum link";
const ALPHABET: &[u8; 32] = b"0123456789ABCDEFGHJKMNPQRSTVWXYZ";

#[derive(Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
struct Link {
    token: String,
    seed: String,
    repo: String,
    created: u64,
}
impl Drop for Link {
    fn drop(&mut self) {
        self.seed.zeroize();
        self.token.zeroize();
    }
}
impl Link {
    fn validate(&self, now: u64) -> Result<(), String> {
        let (owner, name) = self.repo.split_once('/').ok_or(INVALID)?;
        let suffix = name.strip_prefix("mono-backup-").ok_or(INVALID)?;
        if !(1..=39).contains(&owner.len())
            || !owner
                .bytes()
                .all(|c| c.is_ascii_alphanumeric() || c == b'-')
            || suffix.is_empty()
            || name.len() > 100
            || !suffix
                .bytes()
                .all(|c| c.is_ascii_alphanumeric() || b"_-.".contains(&c))
            || !(1..=1024).contains(&self.token.len())
            || !self.token.bytes().all(|b| b.is_ascii_graphic())
            || !super::backup::valid(&self.seed)
            || self.created > now.saturating_add(30)
            || self.created.saturating_add(TTL) <= now
        {
            return Err(INVALID.into());
        }
        Ok(())
    }
}
fn cipher(input: &str) -> Result<Aes256Gcm, String> {
    let mut code = Zeroizing::new(Vec::new());
    for c in input
        .bytes()
        .filter(|b| !b.is_ascii_whitespace() && *b != b'-')
    {
        let c = match c.to_ascii_uppercase() {
            b'O' => b'0',
            b'I' | b'L' => b'1',
            other => other,
        };
        if !ALPHABET.contains(&c) {
            return Err(INVALID.into());
        }
        code.push(c);
    }
    if code.len() != 26 {
        return Err(INVALID.into());
    }
    let mut key = Sha256::new()
        .chain_update(AAD)
        .chain_update(&*code)
        .finalize();
    let cipher = Aes256Gcm::new(&key);
    key.as_mut_slice().zeroize();
    Ok(cipher)
}
pub fn dispatch(op: &str, req: &Value) -> Result<Value, String> {
    let now = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map_err(|_| INVALID)?
        .as_secs();
    at(op, req, now)
}
fn at(op: &str, req: &Value, now: u64) -> Result<Value, String> {
    let get = |key: &str| req[key].as_str().ok_or(INVALID);
    match op {
        "pair.create" => {
            let link = Link {
                token: get("token")?.into(),
                seed: super::backup::normalize(get("seed")?),
                repo: get("repo")?.into(),
                created: now,
            };
            link.validate(now)?;
            let mut entropy = Zeroizing::new([0u8; 38]);
            OsRng
                .try_fill_bytes(&mut *entropy)
                .map_err(|_| "Randomness unavailable")?;
            let mut code = Zeroizing::new(String::with_capacity(31));
            for (i, &v) in entropy[..26].iter().enumerate() {
                if i > 0 && i % 5 == 0 && i != 25 {
                    code.push('-')
                }
                code.push(ALPHABET[(v & 31) as usize] as char)
            }
            let nonce = Nonce::from_slice(&entropy[26..]);
            let mut bytes = Zeroizing::new(serde_json::to_vec(&link).map_err(|_| INVALID)?);
            let tag = cipher(&code)?
                .encrypt_in_place_detached(nonce, AAD, &mut bytes)
                .map_err(|_| INVALID)?;
            let packet = [nonce.as_slice(), bytes.as_slice(), tag.as_slice()].concat();
            Ok(json!({"code":code.as_str(),"packet":STANDARD.encode(packet),"expires":now+TTL}))
        }
        "pair.open" => {
            let raw = get("packet")?.trim();
            if !(40..=8192).contains(&raw.len()) {
                return Err(INVALID.into());
            }
            let mut data = Zeroizing::new(STANDARD.decode(raw).map_err(|_| INVALID)?);
            if data.len() <= 28 {
                return Err(INVALID.into());
            }
            let (nonce, rest) = data.split_at_mut(12);
            let (body, tag) = rest.split_at_mut(rest.len() - 16);
            cipher(get("code")?)?
                .decrypt_in_place_detached(
                    Nonce::from_slice(nonce),
                    AAD,
                    body,
                    Tag::from_slice(tag),
                )
                .map_err(|_| INVALID)?;
            let link: Link = serde_json::from_slice(body).map_err(|_| INVALID)?;
            link.validate(now)?;
            Ok(
                json!({"token":link.token,"seed":link.seed,"repo":link.repo,"expires":link.created+TTL}),
            )
        }
        _ => Err(INVALID.into()),
    }
}
#[cfg(test)]
mod tests {
    use super::*;
    fn input() -> Value {
        json!({"repo":"example/mono-backup-123abc","token":"synthetic_only","seed":vec!["abandon";20].join(" ")})
    }
    #[test]
    fn bound_to_time_code_and_packet() {
        let original = input();
        let a = at("pair.create", &original, 100).unwrap();
        let b = at("pair.create", &original, 100).unwrap();
        assert_ne!(a, b);
        assert!(!a.to_string().contains("synthetic_only"));
        assert_eq!(
            at("pair.open", &a, 699).unwrap()["token"],
            original["token"]
        );
        assert!(at("pair.open", &a, 700).is_err());
        assert!(at(
            "pair.open",
            &json!({"packet":a["packet"],"code":b["code"]}),
            100
        )
        .is_err());
        let mut file = STANDARD.decode(a["packet"].as_str().unwrap()).unwrap();
        file[22] ^= 1;
        assert!(at(
            "pair.open",
            &json!({"packet":STANDARD.encode(file),"code":a["code"]}),
            100
        )
        .is_err());
    }
    #[test]
    fn rejects_non_teum_and_missing_input() {
        for path in [
            "owner/other",
            "owner/mono-backup-../file",
            "///",
            "../mono-backup-x",
        ] {
            let mut bad = input();
            bad["repo"] = json!(path);
            assert!(at("pair.create", &bad, 1).is_err());
        }
        assert!(at("pair.open", &json!({"code":"1","packet":"no"}), 99).is_err());
    }
}
