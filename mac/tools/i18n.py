#!/usr/bin/env python3
"""The app's words in other languages.

The code says everything in Chinese: `L("还剩 \\(n) 步")` in Swift, `say("学会了，{0}", name)` in Python. This reads those
texts out of the code and compares them with the tables, one per language, `text<TAB>translation`:

  app/Resources/i18n/<code>.tsv    the Mac app, and the iPhone app beside it (../ios)
  src/freefall/i18n/<code>.tsv     the brain

  tools/i18n.py keys               every text the code uses
  tools/i18n.py missing [code]     texts without a translation
  tools/i18n.py check              what is missing, unused, or lost a {0}
  tools/i18n.py merge code f.json  {"text": "translation"} into the tables, in the order of the code
"""

import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CODES = ["en", "ja", "ko", "es", "fr", "de", "ru"]
SWIFT = [ROOT / "app/Sources", ROOT.parent / "ios/Milo"]
SETS = {"app": ROOT / "app/Resources/i18n", "brain": ROOT / "src/freefall/i18n"}


def literal(s: str, i: int) -> tuple[str, int, int]:
    """The Swift string that starts at s[i]: its text with {0} for what is filled in, how many there are, where it ends."""
    out, holes, i = [], 0, i + 1
    while s[i] != '"':
        if s[i] == "\\":
            if s[i + 1] == "(":
                depth, i = 1, i + 2
                while depth:
                    if s[i] == '"':
                        i = literal(s, i)[2]
                        continue
                    depth += (s[i] == "(") - (s[i] == ")")
                    i += 1
                out.append(f"{{{holes}}}")
                holes += 1
                continue
            out.append({"n": "\n", "t": "\t"}.get(s[i + 1], s[i + 1]))
            i += 2
        else:
            out.append(s[i])
            i += 1
    return "".join(out), holes, i + 1


def swift_keys() -> dict[str, str]:
    keys: dict[str, str] = {}
    for base in SWIFT:
        for f in sorted(base.rglob("*.swift")) if base.exists() else []:
            s = f.read_text("utf-8")
            for m in re.finditer(r'(?<![\w.])(?:(?:Words\.)?(?:L|shown)\(|Provider\(name:)\s*(?=")', s):
                if s[s.rfind("\n", 0, m.start()) + 1 : m.start()].lstrip().startswith("//"):
                    continue
                text, holes, i = literal(s, m.end())
                while n := re.match(r'\s*\+\s*(?=")', s[i:]):  # a long sentence over several lines
                    more, k, i = literal(s, i + n.end())
                    text += re.sub(r"\{(\d)\}", lambda x: f"{{{int(x[1]) + holes}}}", more)
                    holes += k
                if re.search(r"[\u3400-\u9fff]", text) or text == "、":
                    keys.setdefault(text, f.name)
    return keys


def brain_keys() -> dict[str, str]:
    import ast

    keys: dict[str, str] = {}
    for f in sorted((ROOT / "src/freefall").rglob("*.py")):
        for n in ast.walk(ast.parse(f.read_text("utf-8"))):
            if isinstance(n, ast.Call) and getattr(n.func, "id", "") == "say" and n.args and isinstance(n.args[0], ast.Constant):
                keys.setdefault(n.args[0].value, f.name)
    from_learn = re.search(r"^KINDS = \{(.*)\}", (ROOT / "src/freefall/learn.py").read_text("utf-8"), re.M)
    for v in re.findall(r': "([^"]+)"', from_learn[1]):
        keys.setdefault(v, "learn.py")
    return keys


KEYS = {"app": swift_keys, "brain": brain_keys}


def plain(s: str) -> str:
    return re.sub(r"\\(.)", lambda m: {"n": "\n", "t": "\t"}.get(m[1], m[1]), s)


def escaped(s: str) -> str:
    return s.replace("\\", "\\\\").replace("\n", "\\n").replace("\t", "\\t")


def read(part: str, code: str) -> dict[str, str]:
    p = SETS[part] / f"{code}.tsv"
    lines = p.read_text("utf-8").splitlines() if p.exists() else []
    return {plain(a): plain(b) for a, b in (x.split("\t", 1) for x in lines if "\t" in x)}


def holes(s: str) -> list[str]:
    return sorted(set(re.findall(r"\{\d\}", s)))


def main(argv: list[str]) -> int:
    what = argv[0] if argv else "check"
    found = {part: f() for part, f in KEYS.items()}
    if what == "keys":
        for part, keys in found.items():
            for k, where in keys.items():
                print(json.dumps({"k": k, "part": part, "where": where}, ensure_ascii=False))
    elif what == "missing":
        for code in argv[1:] or CODES:
            for part, keys in found.items():
                have = read(part, code)
                for k in keys:
                    if k not in have:
                        print(f"{code}\t{part}\t{escaped(k)}")
    elif what == "merge":
        code, new = argv[1], json.loads(Path(argv[2]).read_text("utf-8"))
        for part, keys in found.items():
            have = {**read(part, code), **{k: v for k, v in new.items() if k in keys}}
            SETS[part].mkdir(exist_ok=True)
            (SETS[part] / f"{code}.tsv").write_text("".join(f"{escaped(k)}\t{escaped(have[k])}\n" for k in keys if k in have), "utf-8")
            print(code, part, sum(k in have for k in keys), "/", len(keys))
    else:
        bad = 0
        for code in CODES:
            for part, keys in found.items():
                have = read(part, code)
                missing = [k for k in keys if k not in have]
                lost = [k for k in keys if k in have and holes(k) != holes(have[k])]
                unused = [k for k in have if k not in keys]
                bad += len(missing) + len(lost)
                print(f"{code} {part}: {len(keys)} texts, {len(missing)} missing, {len(lost)} with a wrong {{0}}, {len(unused)} unused")
                for k in (missing + lost)[:5]:
                    print("   ", escaped(k)[:100])
        return 1 if bad else 0
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
