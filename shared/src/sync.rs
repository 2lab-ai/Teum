//! A plan is pure. Neither client advances its baseline until both stores agree.
use serde_json::{json, Value};
use sha2::{Digest, Sha256};
use std::collections::{BTreeMap, BTreeSet};

type Snapshot = BTreeMap<String, String>;

fn snapshot(req: &Value, field: &str) -> Result<Snapshot, String> {
    let text = req[field].as_str().ok_or("missing sync snapshot")?;
    let items: Snapshot = serde_json::from_str(text).map_err(|_| "invalid sync snapshot")?;
    let mut checked = Snapshot::new();
    for (key, fingerprint) in items {
        let id = key.to_ascii_uppercase();
        if id.len() != 36
            || !id.bytes().enumerate().all(|(i, ch)| {
                if [8, 13, 18, 23].contains(&i) {
                    ch == b'-'
                } else {
                    ch.is_ascii_hexdigit()
                }
            })
            || fingerprint.is_empty()
            || fingerprint.len() > 4096
            || checked.insert(id, fingerprint).is_some()
        {
            return Err("malformed or repeated sync identity".into());
        }
    }
    Ok(checked)
}

// Use the same identity after a retry, even if a device lost connectivity just
// after writing a conflict copy. The copy holds the local side of the conflict.
fn copy_id(id: &str, fingerprint: &str) -> String {
    let mut h = Sha256::new();
    h.update(b"teum/conflict/");
    h.update(id);
    h.update(fingerprint);
    let mut b = h.finalize();
    b[6] = (b[6] & 15) | 0x80;
    b[8] = (b[8] & 63) | 0x80;
    let mut result = String::with_capacity(36);
    for (i, ch) in b.iter().take(16).enumerate() {
        if [4, 6, 8, 10].contains(&i) {
            result.push('-')
        }
        result.push_str(&format!("{ch:02X}"))
    }
    result
}

fn action(base: Option<&String>, local: Option<&String>, remote: Option<&String>) -> &'static str {
    match (local, remote) {
        (None, None) => "absent",
        (Some(a), Some(b)) if a == b => "same",
        (None, Some(_)) if base == remote => "delete",
        (Some(_), None) if base == local => "trash",
        (None, Some(_)) => "pull",
        (Some(_), None) => "push",
        _ if base == local => "pull",
        _ if base == remote => "push",
        _ => "conflict",
    }
}

pub fn plan(req: &Value) -> Result<Value, String> {
    let base = snapshot(req, "base")?;
    let local = snapshot(req, "local")?;
    let remote = snapshot(req, "remote")?;
    let ids: BTreeSet<_> = base
        .keys()
        .chain(local.keys())
        .chain(remote.keys())
        .collect();
    let mut actions = Vec::with_capacity(ids.len());
    for id in ids {
        let kind = action(base.get(id), local.get(id), remote.get(id));
        let mut item = json!({"kind":kind,"id":id});
        if kind == "conflict" {
            let copy = copy_id(id, &local[id]);
            if local.contains_key(&copy) || remote.contains_key(&copy) {
                return Err("conflict copy already exists with a pending change".into());
            }
            item["copy"] = json!(copy);
        }
        actions.push(item);
    }
    Ok(json!({"actions":actions}))
}

#[cfg(test)]
mod tests {
    use super::*;
    const ID: &str = "9B1FDACE-2B66-4EBF-BC0B-3A5591E2FC2B";
    #[test]
    fn first_connection_never_deletes() {
        let x = String::from("x");
        let y = String::from("y");
        for local in [None, Some(&x), Some(&y)] {
            for remote in [None, Some(&x), Some(&y)] {
                assert!(!matches!(action(None, local, remote), "delete" | "trash"));
            }
        }
    }
    #[test]
    fn edit_wins_over_concurrent_deletion() {
        let a = String::from("a");
        let b = String::from("b");
        let c = String::from("c");
        for (l, r, kind) in [
            (None, None, "absent"),
            (None, Some(&a), "delete"),
            (Some(&a), None, "trash"),
            (Some(&b), None, "push"),
            (None, Some(&b), "pull"),
            (Some(&b), Some(&c), "conflict"),
            (Some(&a), Some(&b), "pull"),
            (Some(&b), Some(&a), "push"),
            (Some(&c), Some(&c), "same"),
        ] {
            assert_eq!(action(Some(&a), l, r), kind);
        }
    }
    #[test]
    fn stable_conflict_id_and_case_insensitive_input() {
        let req = json!({"base":"{}","local":json!({(ID):"abc"}).to_string(),"remote":json!({(ID.to_lowercase()):"xyz"}).to_string()});
        let result = plan(&req).unwrap();
        assert_eq!(result, plan(&req).unwrap());
        assert_eq!(result["actions"].as_array().unwrap().len(), 1);
        let item = &result["actions"][0];
        assert_eq!(item["kind"], "conflict");
        assert_eq!(item["id"], ID);
        assert_ne!(item["copy"], ID);
        assert_eq!(item["copy"].as_str().unwrap().len(), 36);
    }
    #[test]
    fn malformed_input_does_not_mean_empty() {
        for bad in [r#"{"bad":"digest"}"#, "null", "[]", ""] {
            assert!(plan(&json!({"base":"{}","local":"{}","remote":bad})).is_err());
        }
    }
}
