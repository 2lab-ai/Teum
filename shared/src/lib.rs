mod backup;
pub use backup::teum_backup_crypt;
mod domain;
mod pair;
mod sync;
pub use domain::*;
use serde_json::{json, Value};
use std::ffi::{c_char, CStr, CString};
pub fn dispatch(v: Value) -> Result<Value, String> {
    let op = v["op"].as_str().ok_or("missing operation")?;
    match op {
        "pair.create" | "pair.open" => pair::dispatch(op, &v),
        "sync.plan" => sync::plan(&v),
        op if op.starts_with("backup.") => backup::dispatch(op, &v),
        "count" => Ok(json!({"value":count(v["text"].as_str().ok_or("missing text")?)})),
        _ => Err("unknown operation".into()),
    }
}
/// # Safety
/// request is a valid NUL-terminated UTF-8 JSON string. Caller owns the result.
#[no_mangle]
pub unsafe extern "C" fn teum_call(request: *const c_char) -> *mut c_char {
    let result = if request.is_null() {
        Err("empty input".to_string())
    } else {
        serde_json::from_slice(CStr::from_ptr(request).to_bytes())
            .map_err(|_| "invalid JSON".to_string())
            .and_then(dispatch)
    };
    let body = result.unwrap_or_else(|e| json!({"error":e}));
    CString::new(body.to_string())
        .expect("JSON escapes NUL")
        .into_raw()
}
/// # Safety
/// p is null or was returned by teum_call and has not yet been freed.
#[no_mangle]
pub unsafe extern "C" fn teum_free(p: *mut c_char) {
    if !p.is_null() {
        drop(CString::from_raw(p))
    }
}
