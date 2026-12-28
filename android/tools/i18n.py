#!/usr/bin/env python3
"""The words of the app's other languages: app/src/main/resources/i18n/<code>.tsv (read by i18n/Phrasebook.kt).

  tools/i18n.py keys            every text the code passes to tr(...) and cn(...), as JSON lines {k, zh?, ko?}
  tools/i18n.py missing [code]  texts a language has no translation for
  tools/i18n.py check           what is missing, what no longer exists, and placeholders that do not match; exits 1 if any
  tools/i18n.py merge code f    adds {"text": "translation"} from a JSON file

tr("English {0}") languages: ja es fr de ru.  cn("中文") languages: those and en ko ar.
"""
import json, os, re, sys

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "app", "src", "main")
CODE = os.path.join(ROOT, "java", "com", "phoneuse")
OUT = os.path.join(ROOT, "resources", "i18n")
FILES = ["ja", "es", "fr", "de", "ru"]
FROM_ZH = FILES + ["en", "ko", "ar"]
ESC = {"n": "\n", "t": "\t", '"': '"', "\\": "\\", "$": "$", "'": "'", "r": "\r", "b": "\b"}


def skip(s, i):
    """Past the bracket, string or character that starts at i."""
    c = s[i]
    if c == '"':
        if s.startswith('"""', i):
            return s.index('"""', i + 3) + 3
        i += 1
        while s[i] != '"':
            if s[i] == "\\":
                i += 2
            elif s.startswith("${", i):
                i = skip(s, i + 1)
            else:
                i += 1
        return i + 1
    if c == "'":
        return i + (4 if s[i + 1] == "\\" else 3)
    end = {"(": ")", "{": "}", "[": "]"}[c]
    i += 1
    while s[i] != end:
        i = skip(s, i) if s[i] in "\"'({[" else i + 1
    return i + 1


def args(s, i):
    """The arguments of the call whose '(' is at i."""
    end, out, start = skip(s, i) - 1, [], i + 1
    j = start
    while j < end:
        if s[j] in "\"'({[":
            j = skip(s, j)
        elif s[j] == ",":
            out.append(s[start:j].strip()); j += 1; start = j
        else:
            j += 1
    last = s[start:end].strip()
    return out + ([last] if last else [])


def pieces(lit):
    """A string literal as text and ${code} parts."""
    if lit.startswith('"""'):
        lit = lit[3:-3]; raw = True
    else:
        lit = lit[1:-1]; raw = False
    out, buf, i = [], "", 0
    while i < len(lit):
        c = lit[i]
        if c == "\\" and not raw:
            if lit[i + 1] == "u":
                buf += chr(int(lit[i + 2:i + 6], 16)); i += 6
            else:
                buf += ESC[lit[i + 1]]; i += 2
        elif lit.startswith("${", i):
            j = skip(lit, i + 1); out += [buf, (lit[i + 2:j - 1].strip(),)]; buf = ""; i = j
        elif c == "$" and i + 1 < len(lit) and re.match(r"[A-Za-z_]", lit[i + 1]):
            m = re.match(r"\w+", lit[i + 1:]); out += [buf, (m.group(0),)]; buf = ""; i += 1 + m.end()
        else:
            buf += c; i += 1
    return [p for p in out + [buf] if p != ""]


def cut(s, sep):
    """Splits at sep outside brackets and strings."""
    out, start, i = [], 0, 0
    while i < len(s):
        if s[i] in "\"'({[":
            i = skip(s, i)
        elif s.startswith(sep, i):
            out.append(s[start:i].strip()); i += len(sep); start = i
        else:
            i += 1
    return out + [s[start:].strip()]


def branches(e):
    """if (c) A else B  ->  [A, B]"""
    e = e.strip()
    m = re.match(r"if\s*\(", e)
    if not m:
        return None
    rest = e[skip(e, m.end() - 1):].strip()
    parts = cut(rest, " else ")
    return [parts[0], " else ".join(parts[1:])] if len(parts) > 1 else None


def values(e, consts):
    """Every text the expression can be: lists of str and (code,) parts. None when it is not text we can see."""
    e = e.strip().rstrip(",").strip()
    if e.startswith("//"):
        e = e.split("\n", 1)[1].strip() if "\n" in e else ""
    b = branches(e)
    if b:
        got = [values(x, consts) for x in b]
        return None if None in got else got[0] + got[1]
    parts = cut(e, "+")
    if len(parts) > 1:
        out = [[]]
        for p in parts:
            v = values(p, consts)
            if v is None:
                return None
            out = [o + x for o in out for x in v]
        return out
    if e.startswith("(") and skip(e, 0) == len(e):
        return values(e[1:-1], consts)
    if e.startswith('"') and skip(e, 0) == len(e):
        out = [[]]
        for p in pieces(e):
            if isinstance(p, tuple):
                b = branches(p[0])
                v = [values(x, consts) for x in b] if b else [None]
                if p[0] in consts:
                    alts = [[consts[p[0]]]]
                else:
                    alts = [[p]] if None in v else v[0] + v[1]
                out = [o + a for o in out for a in alts]
            else:
                out = [o + [p] for o in out]
        return out
    name = e.split(".")[-1]
    return [[consts[name]]] if re.fullmatch(r"[\w.]+", e) and name in consts else None


def template(parts, order=None):
    """Parts as one text with {0}, {1}…; the same code gets the same number."""
    order = [] if order is None else order
    out = ""
    for p in parts:
        if isinstance(p, tuple):
            if p[0] not in order:
                order.append(p[0])
            out += "{%d}" % order.index(p[0])
        else:
            out += p
    return out, order


def sources():
    for d, _, fs in os.walk(CODE):
        for f in sorted(fs):
            if f.endswith(".kt") and not re.match(r"(Arabic|Chinese)\w*\.kt|Lang\.kt|Phrasebook\.kt", f):
                yield os.path.relpath(os.path.join(d, f), CODE), open(os.path.join(d, f)).read()


def chinese():
    s = open(os.path.join(CODE, "i18n", "ChineseStrings.kt")).read()
    out = {}
    for m in re.finditer(r"put\(", s):
        a = args(s, m.end() - 1)
        k, v = (template(values(x, {})[0])[0] for x in a[:2])
        out[k] = v
    return out


def keys(show=False):
    """{text: {zh, ko}} for tr and for cn."""
    zh, tr, cn, blind = chinese(), {}, {}, []
    consts = {}
    files = list(sources())
    for _, s in files:
        for m in re.finditer(r'const val (\w+)\s*=\s*("(?:[^"\\$]|\\.)*")\s*\n', s):
            consts[m.group(1)] = pieces(m.group(2))[0] if len(m.group(2)) > 2 else ""
    for k, v in zh.items():
        tr[k] = {"zh": v}
    for path, s in files:
        for m in re.finditer(r"(?<![\w.])(?:com\.phoneuse\.i18n\.)?(tr|cn)\(", s):
            a = args(s, m.end() - 1)
            v = values(a[0], consts)
            if v is None:
                blind.append(f"{path}: {m.group(1)}({a[0][:90]}")
                continue
            rest = [values(x, consts) for x in a[1:3]]
            for i, parts in enumerate(v):
                k, order = template(parts)
                if not re.search(r"[^\W\d_]", re.sub(r"\{\d\}", "", k)):
                    continue
                known = {}
                for lang, r in zip(("ko", "zh"), rest):
                    if r:
                        t, o2 = template(r[min(i, len(r) - 1)], list(order))
                        if len(o2) == len(order):
                            known[lang] = t
                (tr if m.group(1) == "tr" else cn).setdefault(k, {}).update({x: y for x, y in known.items() if y and x not in tr.get(k, {})})
        # The secretaries' names and characters, and the greetings kept in lists.
        if path.endswith("Secretary.kt"):
            for m in re.finditer(r'^    [A-Z]+\("([^"]+)", "([^"]+)", (?:true|false)', s, re.M):
                cn.setdefault(m.group(1), {}); cn.setdefault(m.group(2), {})
    if show:
        print("\n".join(blind), file=sys.stderr)
    return tr, cn


def enc(t):
    return t.replace("\\", "\\\\").replace("\n", "\\n").replace("\t", "\\t")


def dec(t):
    return re.sub(r"\\(.)", lambda m: {"n": "\n", "t": "\t"}.get(m.group(1), m.group(1)), t)


def load(code):
    p = os.path.join(OUT, code + ".tsv")
    if not os.path.exists(p):
        return {}
    return {dec(a): dec(b) for a, b in (l.split("\t", 1) for l in open(p).read().split("\n") if "\t" in l)}


def save(code, d):
    os.makedirs(OUT, exist_ok=True)
    with open(os.path.join(OUT, code + ".tsv"), "w") as f:
        for k in sorted(d):
            f.write(enc(k) + "\t" + enc(d[k]) + "\n")


def wanted(code):
    tr, cn = keys()
    return {**(tr if code in FILES else {}), **cn}


holes = lambda t: sorted(set(re.findall(r"\{\d\}", t)))

if __name__ == "__main__":
    what = sys.argv[1] if len(sys.argv) > 1 else "check"
    if what == "keys":
        tr, cn = keys(True)
        for kind, d in (("en", tr), ("zh", cn)):
            for k, v in d.items():
                print(json.dumps({"from": kind, "k": k, **v}, ensure_ascii=False))
    elif what == "missing":
        for code in sys.argv[2:] or FROM_ZH:
            have = load(code)
            for k in wanted(code):
                if k not in have:
                    print(code, enc(k), sep="\t")
    elif what == "merge":
        code = sys.argv[2]; have = load(code); need = wanted(code)
        have.update({k: v for k, v in json.load(open(sys.argv[3])).items() if k in need})
        save(code, {k: v for k, v in have.items() if k in need})
    else:
        bad = 0
        for code in FROM_ZH:
            have, need = load(code), wanted(code)
            for k in need:
                if k not in have:
                    print(code, "missing:", enc(k)[:100]); bad += 1
                elif holes(k) != holes(have[k]):
                    print(code, "placeholders:", enc(k)[:80], "->", enc(have[k])[:80]); bad += 1
            for k in have.keys() - need.keys():
                print(code, "no longer used:", enc(k)[:100]); bad += 1
        print("ok" if not bad else f"{bad} to fix")
        sys.exit(bad > 0)
