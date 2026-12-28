//! The files behind Milo-Setup.exe, as pack.sh puts them there: an LZMA stream of
//! `u16 name length, name, u64 size, bytes` for each file (a length of 0 ends it), then a tail:
//! `16 bytes version, u64 size of the stream, u64 size unpacked, "MILOPACK"`.
#![cfg_attr(not(windows), allow(dead_code))]

use std::fs::{self, File};
use std::io::{self, BufReader, Read, Seek, SeekFrom, Write};
use std::path::{Path, PathBuf};

pub struct Pack {
    file: File,
    packed: u64,
    pub size: u64,
    pub version: String,
}

const TAIL: u64 = 40;

impl Pack {
    /// None: there is nothing behind the program.
    pub fn open(program: &Path) -> io::Result<Option<Pack>> {
        let mut file = File::open(program)?;
        let end = file.metadata()?.len();
        if end < TAIL {
            return Ok(None);
        }
        let mut tail = [0; TAIL as usize];
        file.seek(SeekFrom::Start(end - TAIL))?;
        file.read_exact(&mut tail)?;
        if &tail[32..] != b"MILOPACK" {
            return Ok(None);
        }
        let number = |i: usize| u64::from_le_bytes(tail[i..i + 8].try_into().unwrap_or_default());
        let packed = number(16);
        file.seek(SeekFrom::Start((end - TAIL).saturating_sub(packed)))?;
        let version = String::from_utf8_lossy(&tail[..16]).trim_end_matches('\0').into();
        Ok(Some(Pack { file, packed, size: number(24), version }))
    }
}

/// Writes every file under `to`; `progress` hears how many bytes are out.
pub fn unpack(pack: Pack, to: &Path, progress: impl FnMut(u64)) -> Result<(), String> {
    let mut from = BufReader::with_capacity(1 << 20, pack.file.take(pack.packed));
    let mut out = Files { to: to.into(), progress, bytes: 0, head: Vec::new(), file: None, left: 0, ended: false };
    lzma_rs::lzma_decompress(&mut from, &mut out).map_err(|e| match e {
        lzma_rs::error::Error::IoError(e) => e.to_string(),
        e => format!("{e:?}"),
    })?;
    if out.ended { Ok(()) } else { Err("the package is cut short".into()) }
}

struct Files<P> {
    to: PathBuf,
    progress: P,
    bytes: u64,
    /// The bytes of a name and size so far.
    head: Vec<u8>,
    file: Option<File>,
    left: u64,
    ended: bool,
}

impl<P: FnMut(u64)> Write for Files<P> {
    fn write(&mut self, all: &[u8]) -> io::Result<usize> {
        let mut b = all;
        while !b.is_empty() && !self.ended {
            if let Some(f) = &mut self.file {
                let n = b.len().min(usize::try_from(self.left).unwrap_or(usize::MAX));
                f.write_all(&b[..n])?;
                (self.left, b) = (self.left - n as u64, &b[n..]);
            } else {
                let length = if self.head.len() < 2 { None } else { Some(u16::from_le_bytes([self.head[0], self.head[1]]) as usize) };
                let want = length.map_or(2, |n| 2 + n + 8);
                let n = b.len().min(want - self.head.len());
                self.head.extend_from_slice(&b[..n]);
                b = &b[n..];
                if self.head == [0, 0] {
                    self.ended = true;
                } else if let Some(n) = length
                    && self.head.len() == want
                {
                    let name = std::str::from_utf8(&self.head[2..2 + n]).map_err(io::Error::other)?;
                    if name.split('/').any(|p| p.is_empty() || p == ".." || p.contains(['\\', ':'])) {
                        return Err(io::Error::other("a bad name in the package"));
                    }
                    let path = name.split('/').fold(self.to.clone(), |d, p| d.join(p));
                    fs::create_dir_all(path.parent().unwrap_or(&self.to))?;
                    self.file = Some(File::create(path)?);
                    self.left = u64::from_le_bytes(self.head[2 + n..].try_into().unwrap_or_default());
                    self.head.clear();
                }
            }
            if self.left == 0 {
                self.file = None;
            }
        }
        self.bytes += all.len() as u64;
        (self.progress)(self.bytes);
        Ok(all.len())
    }

    fn flush(&mut self) -> io::Result<()> {
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn it_puts_back_what_was_packed() {
        let dir = std::env::temp_dir().join(format!("milo-pack-{}", std::process::id()));
        fs::create_dir_all(&dir).unwrap();
        let files: [(&str, Vec<u8>); 3] = [("a.txt", b"one".to_vec()), ("b/c/empty", vec![]), ("b/big.bin", (0..300_000u32).map(|i| (i * 7 % 251) as u8).collect())];
        let mut raw = Vec::new();
        for (name, data) in &files {
            raw.extend((name.len() as u16).to_le_bytes());
            raw.extend(name.as_bytes());
            raw.extend((data.len() as u64).to_le_bytes());
            raw.extend(data);
        }
        raw.extend([0, 0]);
        let mut lzma = Vec::new();
        lzma_rs::lzma_compress(&mut &raw[..], &mut lzma).unwrap();
        let write = |stream: &[u8]| {
            let mut exe = b"MZ the program".to_vec();
            exe.extend(stream);
            exe.extend(b"1.2.3\0\0\0\0\0\0\0\0\0\0\0");
            exe.extend((stream.len() as u64).to_le_bytes());
            exe.extend((raw.len() as u64).to_le_bytes());
            exe.extend(b"MILOPACK");
            fs::write(dir.join("setup.exe"), exe).unwrap();
            Pack::open(&dir.join("setup.exe")).unwrap().unwrap()
        };
        let pack = write(&lzma);
        assert_eq!((pack.version.as_str(), pack.size), ("1.2.3", raw.len() as u64));
        let mut last = 0;
        unpack(pack, &dir.join("out"), |n| last = n).unwrap();
        assert_eq!(last, raw.len() as u64);
        for (name, data) in &files {
            assert_eq!(&fs::read(dir.join("out").join(name)).unwrap(), data);
        }
        assert!(unpack(write(&lzma[..lzma.len() / 2]), &dir.join("cut"), |_| ()).is_err());
        assert!(Pack::open(&dir.join("out/a.txt")).unwrap().is_none());
        fs::remove_dir_all(dir).unwrap();
    }
}
