#!/usr/bin/python3
"""How many devices used Milo each day, and the latest notes.   report.py [days] [--json]"""
import json
import sqlite3
import sys

db = sqlite3.connect("file:/var/lib/private/milo-stats/counts.sqlite3?mode=ro", uri=True)
days = next((int(a) for a in sys.argv[1:] if a.isdigit()), 14)
used = db.execute("SELECT day, platform, version, language, n FROM used WHERE day > date('now', ?) ORDER BY day DESC", (f"-{days} days",)).fetchall()
notes = db.execute("SELECT at, platform, version, language, text, contact FROM note ORDER BY id DESC LIMIT 200").fetchall()
if "--json" in sys.argv:
    print(json.dumps({"used": used, "notes": notes}))
else:
    for day in sorted({r[0] for r in used}, reverse=True):
        print(day, *(f"{p} {sum(r[4] for r in used if r[:2] == (day, p))}" for p in ("android", "mac", "ios", "windows")), sep="   ")
    for at, platform, version, language, text, contact in notes[:20]:
        print(f"\n{at} UTC   {platform} {version} {language}   {contact or '-'}\n{text}")
