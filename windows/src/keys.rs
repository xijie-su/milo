//! API keys in the Windows Credential Manager (Control Panel > Credential Manager > "Milo/…").
//! A key goes from the page to here once and to the brain's environment; it is never shown again.

use windows::Win32::Security::Credentials::{
    CRED_PERSIST_LOCAL_MACHINE, CRED_TYPE_GENERIC, CREDENTIALW, CredDeleteW, CredFree, CredReadW, CredWriteW,
};
use windows::core::{HSTRING, PWSTR};

use crate::settings::PROVIDERS;

fn target(name: &str) -> HSTRING {
    HSTRING::from(format!("Milo/{name}"))
}

/// Only the names the program knows, so a page can never read or write another credential.
pub fn known(name: &str) -> bool {
    PROVIDERS.iter().any(|p| p.key == name && !name.is_empty())
}

pub fn get(name: &str) -> Option<String> {
    let mut found: *mut CREDENTIALW = std::ptr::null_mut();
    // SAFETY: `found` is set on success, holds a blob of the size it names, and is freed once.
    unsafe {
        CredReadW(&target(name), CRED_TYPE_GENERIC, None, &mut found).ok()?;
        let c = &*found;
        let blob = std::slice::from_raw_parts(c.CredentialBlob, c.CredentialBlobSize as usize).to_vec();
        CredFree(found as *const _);
        String::from_utf8(blob).ok().filter(|k| !k.is_empty())
    }
}

/// Saves the key; an empty one removes it.
pub fn set(name: &str, key: &str) -> Result<(), String> {
    let (target, mut blob) = (target(name), key.trim().as_bytes().to_vec());
    // SAFETY: every pointer outlives the call.
    unsafe {
        if blob.is_empty() {
            let _ = CredDeleteW(&target, CRED_TYPE_GENERIC, None);
            return Ok(());
        }
        let c = CREDENTIALW {
            Type: CRED_TYPE_GENERIC,
            TargetName: PWSTR(target.as_ptr() as *mut _),
            CredentialBlobSize: blob.len() as u32,
            CredentialBlob: blob.as_mut_ptr(),
            Persist: CRED_PERSIST_LOCAL_MACHINE,
            ..Default::default()
        };
        CredWriteW(&c, 0).map_err(|e| e.message())
    }
}
