#!/usr/bin/env python3
"""Builds Milo-Setup.exe on a Mac or Linux computer.

    python3 windows/pack.py OUT          OUT/Milo-Setup.exe
    python3 windows/pack.py OUT --files  only the folder it installs, OUT/Milo

Needs Rust with the target x86_64-pc-windows-gnu, mingw-w64 and uv. It downloads the embeddable
Python from python.org and the brain's packages from PyPI; every file is checked by its SHA-256
(mac/clients/windows/packaging/build-msi.ps1, mac/scripts/brain-lock*.txt). It uploads nothing.
The runner's Python must be 3.13, like the one it packs, to compile the brain ahead of time.
"""

import hashlib
import json
import lzma
import os
import re
import shutil
import struct
import subprocess
import sys
import urllib.request
import zipfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
MAC = HERE.parent / "mac"
TARGET = "x86_64-pc-windows-gnu"
CARGO = os.environ.get("MILO_CARGO", "cargo")
PYPI = os.environ.get("MILO_PYPI", "https://pypi.org/simple")
# Listening on this computer: what onnx-asr and ONNX Runtime import when they run.
SPEECH = ["onnx-asr", "onnxruntime", "numpy", "flatbuffers", "protobuf", "packaging"]
# ONNX Runtime needs the Visual C++ library, which a clean Windows does not have. Microsoft's own files, packed for pip.
RUNTIME = "msvc-runtime==14.51.36231 --hash=sha256:f3c3ac4f733a774f6ae209567e533bfde6f72dc1c10977733bfe09ce01e5b624\n"
# Never used by the brain; as PRUNE_SITE in mac/scripts/dmg_brain.py and the list in build-msi.ps1.
PRUNE = """setuptools setuptools-*.dist-info _distutils_hack distutils-precedence.pth bin Scripts *140*.dll msvc_runtime.*.pyd adodbapi isapi pythonwin win32com
win32comext pythoncom.py PyWin32.chm win32/Demos win32/test win32/scripts win32/include win32/libs pywin32_system32/pythoncom*.dll
onnxruntime/tools onnxruntime/transformers onnxruntime/quantization onnxruntime/datasets numpy/**/tests numpy/_core/lib numpy/f2py"""
WIN32 = {"win32api.pyd", "win32job.pyd", "_win32sysloader.pyd"}


def run(*args, **more):
    subprocess.run([str(a) for a in args], check=True, **more)


def program(out: Path) -> None:
    """Milo.exe, the uninstaller and WebView2Loader.dll, with no path of this computer inside."""
    home = os.environ.get("CARGO_HOME", str(Path.home() / ".cargo"))
    flags = f"-C target-feature=+crt-static --remap-path-prefix={HERE.parent}=milo --remap-path-prefix={home}=cargo"
    env = dict(os.environ, RUSTFLAGS=flags)
    run(CARGO, "build", "--locked", "--release", "--target", TARGET, cwd=HERE, env=env)
    found = subprocess.run([CARGO, "metadata", "--no-deps", "--format-version", "1"], cwd=HERE, env=env, check=True, capture_output=True)
    built = Path(json.loads(found.stdout)["target_directory"]) / TARGET / "release"
    shutil.copy2(built / "Milo.exe", out)
    shutil.copy2(built / "setup.exe", out / "Uninstall.exe")
    loader = max(built.glob("build/webview2-com-sys-*/out/x64/WebView2Loader.dll"), key=lambda p: p.stat().st_mtime)
    shutil.copy2(loader, out)


def licences(out: Path) -> None:
    """The licence texts of the Rust packages inside Milo.exe, each text once."""
    found = subprocess.run(
        [CARGO, "metadata", "--locked", "--format-version", "1", "--filter-platform", TARGET], cwd=HERE, check=True, capture_output=True
    )
    texts = {(HERE / "res/WebView2-LICENSE.txt").read_text(encoding="utf-8").strip(): ["WebView2Loader.dll"]}
    bare = []
    for p in json.loads(found.stdout)["packages"]:
        files = [f for f in Path(p["manifest_path"]).parent.iterdir() if re.match(r"(?i)(licen[cs]e|copying|notice)", f.name) and f.is_file()]
        name = f"{p['name']} {p['version']}"
        for f in sorted(files) if p["source"] else []:
            texts.setdefault(f.read_text(encoding="utf-8", errors="replace").strip(), []).append(name)
        if p["source"] and not files:
            bare.append(f"{name}: {p['license']}, {p['repository']}")
    line = "\n\n" + "=" * 78 + "\n"
    (out / "LICENSES.txt").write_text(line.join(", ".join(sorted(set(n))) + "\n\n" + t for t, n in texts.items()) + line + "\n".join(bare), encoding="utf-8")


def brain(out: Path, cache: Path) -> None:
    script = (MAC / "clients/windows/packaging/build-msi.ps1").read_text(encoding="utf-8")
    version = re.search(r'\$PythonVersion = "([\d.]+)"', script)[1]
    want = re.search(r'\$PythonSha256 = "(\w+)"', script)[1]
    archive = cache / f"python-{version}-embed-amd64.zip"
    if not archive.exists():
        with urllib.request.urlopen(f"https://www.python.org/ftp/python/{version}/{archive.name}") as r:
            archive.write_bytes(r.read())
    if hashlib.sha256(archive.read_bytes()).hexdigest() != want.lower():
        archive.unlink()
        raise SystemExit("the Python archive has another SHA-256 than expected")
    py = out / "python"
    zipfile.ZipFile(archive).extractall(py)
    pth = next(py.glob("python*._pth"))
    pth.write_text(f"{pth.stem}.zip\n.\nLib\\site-packages\nimport site\n", encoding="ascii")
    site = py / "Lib/site-packages"
    locked = (MAC / "scripts/brain-lock.txt").read_text(encoding="utf-8")
    speech = cache / "speech-lock.txt"
    speech.write_text("".join(re.search(rf"^{n}==.*?(?=^\S|\Z)", locked, re.S | re.M)[0] for n in SPEECH) + RUNTIME, encoding="utf-8")
    run(
        *"uv pip install --quiet --no-config --python-platform x86_64-pc-windows-msvc --require-hashes --no-deps".split(),
        *["--only-binary", ":all:", "--python-version", ".".join(version.split(".")[:2]), "--index-url", PYPI],
        *["--target", site, "-r", MAC / "scripts/brain-lock-windows.txt", "-r", speech],
    )
    for name in ("vcruntime140.dll", "vcruntime140_1.dll", "msvcp140.dll", "msvcp140_1.dll"):
        shutil.copy2(site / "Scripts" / name, py)
    for pattern in PRUNE.split():
        for p in site.glob(pattern):
            shutil.rmtree(p) if p.is_dir() else p.unlink()
    for p in (site / "win32").glob("*.*"):
        if p.suffix in (".pyd", ".exe", ".dll") and p.name not in WIN32:
            p.unlink()
    shutil.copytree(MAC / "src/freefall", site / "freefall", ignore=shutil.ignore_patterns("__pycache__"))
    shutil.copy2(MAC / "LICENSE", out)
    for p in list(site.rglob("__pycache__")):
        shutil.rmtree(p)
    run(
        *[sys.executable, "-I", "-B", "-m", "compileall", "-f", "-q", "-j", "0", "--invalidation-mode", "unchecked-hash"],
        *["-s", py, "-p", "python", py / "Lib"],
    )


def pack(files: Path, setup: Path, version: str) -> None:
    raw = bytearray()
    for p in sorted(p for p in files.rglob("*") if p.is_file()):
        name = p.relative_to(files).as_posix().encode()
        raw += struct.pack("<H", len(name)) + name + struct.pack("<Q", p.stat().st_size) + p.read_bytes()
    raw += b"\0\0"
    stream = lzma.compress(bytes(raw), lzma.FORMAT_ALONE, preset=9)
    tail = struct.pack("<16sQQ8s", version.encode(), len(stream), len(raw), b"MILOPACK")
    setup.write_bytes((files / "Uninstall.exe").read_bytes() + stream + tail)
    print(f"{setup}  {setup.stat().st_size / 1e6:.0f} MB, installed {len(raw) / 1e6:.0f} MB")
    print("SHA-256", hashlib.sha256(setup.read_bytes()).hexdigest())


def main() -> None:
    if sys.version_info[:2] != (3, 13):
        raise SystemExit("run it with Python 3.13")
    out = Path(sys.argv[1]).resolve()
    files, cache = out / "Milo", out / "cache"
    if files.exists():
        shutil.rmtree(files)
    files.mkdir(parents=True)
    cache.mkdir(exist_ok=True)
    program(files)
    licences(files)
    brain(files / "brain", cache)
    shutil.copytree(HERE.parent / "shared/secretaries", files / "secretaries", ignore=shutil.ignore_patterns(".*"))
    shutil.copy2(HERE.parent / "LICENSE", files)
    if "--files" not in sys.argv:
        version = re.search(r'^version = "([\d.]+)"', (HERE / "Cargo.toml").read_text(), re.M)[1]
        pack(files, out / "Milo-Setup.exe", version)


main()
