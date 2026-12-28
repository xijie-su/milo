//! The icon, the version and the manifest of both programs, compiled with windres.
use std::{env, fs, path::Path, process::Command};

fn main() {
    println!("cargo:rerun-if-changed=res");
    if env::var("CARGO_CFG_WINDOWS").is_err() {
        return;
    }
    let version = env::var("CARGO_PKG_VERSION").unwrap();
    let numbers = version.replace('.', ",") + ",0";
    let out = env::var("OUT_DIR").unwrap();
    for (bin, name) in [("Milo", "Milo"), ("setup", "Milo Setup")] {
        let rc = Path::new(&out).join(format!("{bin}.rc"));
        fs::write(
            &rc,
            format!(
                r#"#pragma code_page(65001)
1 ICON "res/milo.ico"
1 24 "res/milo.manifest"
1 VERSIONINFO FILEVERSION {numbers} PRODUCTVERSION {numbers} FILEOS 0x40004 FILETYPE 1
BEGIN
  BLOCK "StringFileInfo" BEGIN BLOCK "040904b0" BEGIN
    VALUE "ProductName", "Milo"
    VALUE "FileDescription", "{name}"
    VALUE "FileVersion", "{version}"
    VALUE "ProductVersion", "{version}"
    VALUE "OriginalFilename", "{bin}.exe"
    VALUE "LegalCopyright", "Milo License (Personal Free / >$1M Commercial)"
  END END
  BLOCK "VarFileInfo" BEGIN VALUE "Translation", 0x409, 1200 END
END
"#
            ),
        )
        .unwrap();
        let object = Path::new(&out).join(format!("{bin}.o"));
        let windres = env::var("WINDRES").unwrap_or_else(|_| "x86_64-w64-mingw32-windres".into());
        let done = Command::new(&windres).arg("-i").arg(&rc).arg("-o").arg(&object).status();
        assert!(done.is_ok_and(|s| s.success()), "{windres} failed (it comes with mingw-w64)");
        println!("cargo:rustc-link-arg-bin={bin}={}", object.display());
    }
}
