use crate::Result;
use zeroize::Zeroizing;
const SERVICE: &str = "ai.twolab.teum.desktop";
const ACCOUNT: &str = "github-sync";

#[cfg(target_os = "macos")]
pub fn get() -> Result<Zeroizing<Vec<u8>>> {
    Ok(Zeroizing::new(
        security_framework::passwords::get_generic_password(SERVICE, ACCOUNT)?,
    ))
}
#[cfg(target_os = "macos")]
pub fn set(bytes: &[u8]) -> Result<()> {
    security_framework::passwords::set_generic_password(SERVICE, ACCOUNT, bytes)?;
    Ok(())
}
#[cfg(target_os = "macos")]
pub fn clear() -> Result<()> {
    security_framework::passwords::delete_generic_password(SERVICE, ACCOUNT)?;
    Ok(())
}

// Use the user's Secret Service session. Never fall back to a file or process arguments.
#[cfg(target_os = "linux")]
fn command(action: &str) -> std::process::Command {
    let mut c = std::process::Command::new("/usr/bin/secret-tool");
    c.arg(action);
    if action == "store" {
        c.arg("--label=Teum GitHub sync");
    }
    c.args(["service", SERVICE, "account", ACCOUNT]);
    c
}
#[cfg(target_os = "linux")]
pub fn set(bytes: &[u8]) -> Result<()> {
    use std::io::Write;
    let mut child = command("store")
        .stdin(std::process::Stdio::piped())
        .stdout(std::process::Stdio::null())
        .spawn()?;
    child
        .stdin
        .take()
        .ok_or("Keyring unavailable")?
        .write_all(bytes)?;
    if !child.wait()?.success() {
        return Err("Secret Service unavailable".into());
    }
    Ok(())
}
#[cfg(target_os = "linux")]
pub fn get() -> Result<Zeroizing<Vec<u8>>> {
    let out = command("lookup").output()?;
    if !out.status.success() {
        return Err("Secret Service unavailable".into());
    }
    Ok(Zeroizing::new(out.stdout))
}
#[cfg(target_os = "linux")]
pub fn clear() -> Result<()> {
    if !command("clear").output()?.status.success() {
        return Err("Could not remove saved connection".into());
    }
    Ok(())
}
