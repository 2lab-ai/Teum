//! The one GitHub backup wire format, shared by the iOS and Android clients.
//! The independent Node reader and byte fixtures are under ios/contract.
use aes_gcm::{
    aead::{rand_core::RngCore, AeadInPlace, OsRng},
    Aes256Gcm, KeyInit, Nonce, Tag,
};
use base64::{engine::general_purpose::STANDARD, Engine};
use hmac::{Hmac, Mac};
use serde_json::{json, Value};
use sha2::{Digest, Sha256};
use std::sync::OnceLock;
use zeroize::{Zeroize, Zeroizing};

const WORD_LIST: &str = include_str!("../resources/bip39-english.txt");
const WORD_COUNT: usize = 20;
const SALT: &[u8] = b"mono-github-sync-2025";
const ROUNDS: usize = 100_000;
const NONCE_LEN: usize = 12;
const HASH_LEN: usize = 32;
const TAG_LEN: usize = 16;
const OVERHEAD: usize = NONCE_LEN + HASH_LEN + TAG_LEN;
const INVALID_FILE: &str = "backup authentication failed";

fn word_list() -> &'static [&'static str] {
    static WORDS: OnceLock<Vec<&str>> = OnceLock::new();
    WORDS.get_or_init(|| WORD_LIST.lines().collect())
}

pub(super) fn normalize(input: &str) -> String {
    // The Swift input fields also accept a byte-order mark pasted between words.
    let mut seed = input
        .split(|c: char| c.is_whitespace() || c == '\u{feff}')
        .filter(|w| !w.is_empty())
        .collect::<Vec<_>>()
        .join(" ");
    seed.make_ascii_lowercase();
    seed
}

pub(super) fn valid(seed: &str) -> bool {
    let words = word_list();
    words.len() == 2048
        && seed.split(' ').count() == WORD_COUNT
        && seed
            .split(' ')
            .all(|word| words.binary_search(&word).is_ok())
}

fn random<const N: usize>() -> Result<[u8; N], &'static str> {
    let mut bytes = [0; N];
    OsRng
        .try_fill_bytes(&mut bytes)
        .map_err(|_| "random source unavailable")?;
    Ok(bytes)
}

fn generate() -> Result<String, &'static str> {
    let words = word_list();
    if words.len() != 2048 {
        return Err("invalid backup word list");
    }
    // 2^11 words, so the low eleven bits select a word without modulo bias.
    let entropy = Zeroizing::new(random::<{ WORD_COUNT * 2 }>()?);
    Ok(entropy
        .as_chunks::<2>()
        .0
        .iter()
        .map(|b| words[usize::from(u16::from_be_bytes(*b) & 2047)])
        .collect::<Vec<_>>()
        .join(" "))
}

// Teum uses an eight-byte big-endian block number, including on 32-bit devices.
// A standard four-byte PBKDF2 index would produce a different key.
fn derive(
    password: &[u8],
    salt: &[u8],
    rounds: usize,
    output: &mut [u8],
) -> Result<(), &'static str> {
    let keyed =
        <Hmac<Sha256> as Mac>::new_from_slice(password).map_err(|_| "invalid backup seed")?;
    for (i, chunk) in output.chunks_mut(HASH_LEN).enumerate() {
        let mut first = keyed.clone();
        first.update(salt);
        first.update(&((i as u64) + 1).to_be_bytes());
        let mut u = first.finalize().into_bytes();
        chunk.copy_from_slice(&u[..chunk.len()]);
        for _ in 1..rounds {
            let mut mac = keyed.clone();
            mac.update(&u);
            u = mac.finalize().into_bytes();
            for (out, byte) in chunk.iter_mut().zip(&u) {
                *out ^= byte;
            }
        }
        u.as_mut_slice().zeroize();
    }
    Ok(())
}

// nonce || AES-256-GCM(SHA256(payload) || payload) || tag, without associated data.
// Only the private test harness can supply a fixed nonce. Public calls use OS entropy.
fn seal(cipher: &Aes256Gcm, file: &mut [u8], nonce: [u8; NONCE_LEN]) -> Result<(), &'static str> {
    let payload_len = file.len().checked_sub(OVERHEAD).ok_or(INVALID_FILE)?;
    file.copy_within(..payload_len, NONCE_LEN + HASH_LEN);
    let (prefix, body) = file.split_at_mut(NONCE_LEN);
    prefix.copy_from_slice(&nonce);
    let (message, tag_out) = body.split_at_mut(HASH_LEN + payload_len);
    let (checksum, payload) = message.split_at_mut(HASH_LEN);
    checksum.copy_from_slice(&Sha256::digest(payload));
    let tag = cipher
        .encrypt_in_place_detached(&Nonce::from(nonce), &[], message)
        .map_err(|_| "backup encryption failed")?;
    tag_out.copy_from_slice(&tag);
    Ok(())
}

fn open<'a>(cipher: &Aes256Gcm, file: &'a mut [u8]) -> Result<&'a [u8], &'static str> {
    if file.len() < OVERHEAD {
        return Err(INVALID_FILE);
    }
    let (body, tag) = file.split_at_mut(file.len() - TAG_LEN);
    let (nonce, message) = body.split_at_mut(NONCE_LEN);
    cipher
        .decrypt_in_place_detached(Nonce::from_slice(nonce), &[], message, Tag::from_slice(tag))
        .map_err(|_| INVALID_FILE)?;
    let (checksum, payload) = message.split_at(HASH_LEN);
    if Sha256::digest(payload)[..] != *checksum {
        return Err(INVALID_FILE);
    }
    Ok(payload)
}

/// In-place binary bridge. Large media never goes through a JSON or Base64 string.
///
/// # Safety
/// `key` must point to `key_len` readable bytes. `buffer` must be a separate,
/// exclusively writable allocation of `len` bytes with the input at offset zero.
/// The last OVERHEAD bytes may be uninitialized when encrypting.
#[no_mangle]
pub unsafe extern "C" fn teum_backup_crypt(
    encrypt: i32,
    key: *const u8,
    key_len: usize,
    buffer: *mut u8,
    len: usize,
) -> i32 {
    if key.is_null()
        || key_len != 32
        || buffer.is_null()
        || !(OVERHEAD..=isize::MAX as usize).contains(&len)
        || !matches!(encrypt, 0 | 1)
    {
        return 0;
    }
    let Ok(cipher) = Aes256Gcm::new_from_slice(unsafe { std::slice::from_raw_parts(key, key_len) })
    else {
        return 0;
    };
    let plain_len = len - OVERHEAD;
    if encrypt == 1 {
        // JNI may allocate the output with malloc and copy in only the plaintext.
        unsafe {
            buffer.add(plain_len).write_bytes(0, OVERHEAD);
        }
    }
    let file = unsafe { std::slice::from_raw_parts_mut(buffer, len) };
    let result = if encrypt == 1 {
        random().and_then(|nonce| seal(&cipher, file, nonce))
    } else {
        open(&cipher, file).map(|_| ())
    };
    if result.is_err() {
        file.zeroize();
        return 0;
    }
    if encrypt == 0 {
        file.copy_within(NONCE_LEN + HASH_LEN..len - TAG_LEN, 0);
        file[plain_len..].zeroize();
    }
    1
}

pub fn dispatch(op: &str, request: &Value) -> Result<Value, String> {
    let field = |name: &str| request[name].as_str().ok_or("missing backup input");
    match op {
        "backup.generate" => Ok(json!({"seed": generate()?})),
        "backup.validate" => {
            let seed = normalize(field("seed")?);
            Ok(json!({"valid": valid(&seed), "seed": seed}))
        }
        "backup.derive" => {
            let seed = Zeroizing::new(normalize(field("seed")?));
            if !valid(&seed) {
                return Err("invalid backup seed".into());
            }
            let mut key = Zeroizing::new([0; 32]);
            derive(seed.as_bytes(), SALT, ROUNDS, &mut *key)?;
            Ok(json!({"key": STANDARD.encode(key.as_slice())}))
        }
        _ => Err("unknown backup operation".into()),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn vectors() -> Value {
        serde_json::from_str(include_str!("../../ios/contract/vectors/backup.json")).unwrap()
    }

    fn hex(value: &Value) -> Vec<u8> {
        let s = value.as_str().unwrap();
        (0..s.len())
            .step_by(2)
            .map(|i| u8::from_str_radix(&s[i..i + 2], 16).unwrap())
            .collect()
    }

    fn sentence(words: &Value) -> String {
        words
            .as_array()
            .unwrap()
            .iter()
            .map(|w| w.as_str().unwrap())
            .collect::<Vec<_>>()
            .join(" ")
    }

    #[test]
    fn one_word_list_and_normalization_rule() {
        let v = vectors();
        assert_eq!(
            word_list().len(),
            v["wordList"]["count"].as_u64().unwrap() as usize
        );
        assert_eq!(Sha256::digest(WORD_LIST)[..], hex(&v["wordList"]["sha256"]));
        assert!(word_list().windows(2).all(|pair| pair[0] < pair[1]));
        for words in v["seeds"]["valid"].as_array().unwrap() {
            let seed = sentence(words);
            let typed = seed.to_ascii_uppercase().replace(' ', "\u{feff}\u{85}\t ");
            assert_eq!(
                dispatch("backup.validate", &json!({"seed": typed})).unwrap(),
                json!({"seed": seed, "valid": true})
            );
        }
        for words in v["seeds"]["invalid"].as_array().unwrap() {
            let request = json!({"seed": sentence(words)});
            assert_eq!(
                dispatch("backup.validate", &request).unwrap()["valid"],
                false
            );
            assert!(dispatch("backup.derive", &request).is_err());
        }
        for _ in 0..50 {
            let generated = dispatch("backup.generate", &json!({})).unwrap();
            assert!(valid(generated["seed"].as_str().unwrap()));
        }
    }

    #[test]
    fn eight_byte_block_numbers_and_full_seed_keys() {
        let v = vectors();
        for case in v["pbkdf2Index8"].as_array().unwrap() {
            let mut bytes = vec![0; case["keyByteCount"].as_u64().unwrap() as usize];
            derive(
                case["passwordUtf8"].as_str().unwrap().as_bytes(),
                case["saltUtf8"].as_str().unwrap().as_bytes(),
                case["iterations"].as_u64().unwrap() as usize,
                &mut bytes,
            )
            .unwrap();
            assert_eq!(bytes, hex(&case["outputHex"]));
        }
        for key in v["keys"].as_object().unwrap().values() {
            let result = dispatch(
                "backup.derive",
                &json!({"seed": sentence(&key["seedWords"])}),
            )
            .unwrap();
            let derived = STANDARD.decode(result["key"].as_str().unwrap()).unwrap();
            assert_eq!(Sha256::digest(derived).to_vec(), hex(&key["sha256"]));
        }
    }

    #[test]
    fn files_match_node_byte_for_byte_and_reject_corruption() {
        let v = vectors();
        for e in v["envelopes"].as_array().unwrap() {
            let seed = sentence(&v["keys"][e["key"].as_str().unwrap()]["seedWords"]);
            let derived = dispatch("backup.derive", &json!({"seed": seed})).unwrap();
            let key = STANDARD.decode(derived["key"].as_str().unwrap()).unwrap();
            let cipher = Aes256Gcm::new_from_slice(&key).unwrap();
            let payload = hex(&e["payloadHex"]);
            let mut file = payload.clone();
            file.resize(payload.len() + OVERHEAD, 0);
            seal(&cipher, &mut file, hex(&e["nonceHex"]).try_into().unwrap()).unwrap();
            assert_eq!(file, hex(&e["fileHex"]));
            assert_eq!(open(&cipher, &mut file.clone()).unwrap(), payload);
            let wrong = Aes256Gcm::new_from_slice(&[0; 32]).unwrap();
            assert_eq!(open(&wrong, &mut file.clone()), Err(INVALID_FILE));
            for i in [0, NONCE_LEN, file.len() - 1] {
                let mut tampered = file.clone();
                tampered[i] ^= 1;
                assert_eq!(open(&cipher, &mut tampered), Err(INVALID_FILE));
            }
        }
    }

    #[test]
    fn invalid_inner_hash_and_truncated_input_are_rejected() {
        let cipher = Aes256Gcm::new_from_slice(&[42; 32]).unwrap();
        let nonce = Nonce::from([0; NONCE_LEN]);
        let mut bytes = vec![0; NONCE_LEN + HASH_LEN];
        let tag = cipher
            .encrypt_in_place_detached(&nonce, &[], &mut bytes[NONCE_LEN..])
            .unwrap();
        bytes.extend_from_slice(&tag);
        for n in 0..=bytes.len() {
            assert_eq!(open(&cipher, &mut bytes[..n]), Err(INVALID_FILE));
        }
    }

    #[test]
    fn bridge_uses_fresh_nonces_and_preserves_binary_content() {
        let key = [42u8; 32];
        let call = |encrypt, bytes: &mut [u8]| unsafe {
            teum_backup_crypt(
                encrypt,
                key.as_ptr(),
                key.len(),
                bytes.as_mut_ptr(),
                bytes.len(),
            )
        };
        for n in [0, 1, 1024 * 1024 + 1] {
            let plaintext: Vec<u8> = (0..n).map(|i| i as u8).collect();
            let mut a = plaintext.clone();
            a.resize(n + OVERHEAD, 0);
            let mut b = a.clone();
            assert_eq!(call(1, &mut a), 1);
            assert_eq!(call(1, &mut b), 1);
            assert_ne!(a, b);
            assert_eq!(call(0, &mut a), 1);
            assert_eq!(&a[..n], plaintext);
            b[0] ^= 1;
            assert_eq!(call(0, &mut b), 0);
            assert!(b.iter().all(|&b| b == 0));
        }
        assert_eq!(call(0, &mut [0; OVERHEAD - 1]), 0);
        assert_eq!(call(1, &mut [0; OVERHEAD - 1]), 0);
        assert_eq!(call(2, &mut [0; OVERHEAD]), 0);
    }
}
