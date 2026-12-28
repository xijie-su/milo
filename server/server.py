"""Milo's own small server: a daily counter, and a letter box for the developer.

POST /v1/used  {"p": platform, "v": version, "l": language}                            adds one to today's number
POST /v1/note  the same, and "t": up to 500 characters, "c": how to answer, optional   keeps the note for the developer

Neither carries an account or a device id, and no address is written down. To stop floods, notes are limited per address (kept in
memory as a keyed hash, until the day ends) when the proxy sends X-Milo-From, and in number per day.
Run: MILO_DB=counts.sqlite3 python3 server.py   (127.0.0.1:8768, behind a TLS proxy)
"""
import hashlib
import json
import os
import re
import secrets
import sqlite3
import threading
import unicodedata
from datetime import datetime, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

PLATFORMS = {"android", "mac", "ios", "windows"}
LANGUAGES = {"en", "zh", "ja", "ko", "es", "fr", "de", "ru", "ar"}
VERSION = re.compile(r"\d{1,4}(\.\d{1,4}){0,3}")
TEXT, CONTACT = 500, 100     # characters
PER_ADDRESS, PER_DAY = 3, 500  # notes a day; the apps send one, but a family shares an address
KEEP_DAYS = 365
LOCK = threading.Lock()


def open_db(path):
    db = sqlite3.connect(path, check_same_thread=False)
    db.execute("CREATE TABLE IF NOT EXISTS used (day TEXT, platform TEXT, version TEXT, language TEXT, n INTEGER, PRIMARY KEY (day, platform, version, language)) WITHOUT ROWID")
    db.execute("CREATE TABLE IF NOT EXISTS note (id INTEGER PRIMARY KEY, at TEXT, platform TEXT, version TEXT, language TEXT, text TEXT, contact TEXT)")
    return db


def now():
    return datetime.now(timezone.utc).strftime("%Y-%m-%d %H:%M")


def read(body):
    """The JSON object and the three words worth counting, or None when it is not Milo talking."""
    try:
        d = json.loads(body)
        p, v, lang = str(d["p"]), str(d["v"]), str(d.get("l", ""))
    except (ValueError, KeyError, TypeError, RecursionError):
        return None
    if p not in PLATFORMS or not VERSION.fullmatch(v):
        return None
    return d, (p, v, lang if lang in LANGUAGES else "other")


def plain(text):
    """Without control, invisible and direction-changing characters: this is shown in a terminal later."""
    text = str(text).replace("\r\n", "\n").replace("\r", "\n").replace("\t", " ")
    return "".join(c for c in text if c == "\n" or unicodedata.category(c) not in ("Cc", "Cf", "Cs", "Co", "Cn", "Zl", "Zp") or c == "\u200d").strip()


def count(db, what, day=None):
    with LOCK, db:
        db.execute("INSERT INTO used VALUES (?, ?, ?, ?, 1) ON CONFLICT DO UPDATE SET n = n + 1", (day or now()[:10], *what))


class Notes:
    """Keeps the notes, and who sent how many today."""

    def __init__(self, db):
        self.db, self.day, self.salt, self.sent = db, "", b"", {}

    def add(self, d, what, sender, at=None):
        """The HTTP status to answer with."""
        at = at or now()
        text, contact = plain(d.get("t") or ""), plain(d.get("c") or "").replace("\n", " ")
        if not text or len(text) > TEXT or len(contact) > CONTACT:
            return 400
        with LOCK, self.db:
            if self.day != at[:10]:
                self.day, self.salt, self.sent = at[:10], secrets.token_bytes(16), {}
                self.db.execute("DELETE FROM note WHERE at < datetime(?, ?)", (at, f"-{KEEP_DAYS} days"))
            who = hashlib.blake2b(sender.encode(), key=self.salt, digest_size=8).digest() if sender else None
            today = self.db.execute("SELECT COUNT(*) FROM note WHERE at >= ?", (at[:10],)).fetchone()[0]
            if today >= PER_DAY or (who and self.sent.get(who, 0) >= PER_ADDRESS):
                return 429
            self.db.execute("INSERT INTO note (at, platform, version, language, text, contact) VALUES (?, ?, ?, ?, ?, ?)", (at, *what, text, contact))
            if who:
                self.sent[who] = self.sent.get(who, 0) + 1
        return 204


class Handler(BaseHTTPRequestHandler):
    timeout = 10
    db = notes = None

    def do_POST(self):
        size, most = self.headers.get("Content-Length", ""), {"/v1/used": 200, "/v1/note": 8000}.get(self.path, 0)
        got = read(self.rfile.read(int(size))) if size.isdigit() and int(size) <= most else None
        status = 400
        if got and self.path == "/v1/used":
            count(self.db, got[1])
            status = 204
        elif got:
            status = self.notes.add(*got, self.headers.get("X-Milo-From", "")[:64])
        self.send_response(status)
        self.send_header("Content-Length", "0")
        self.end_headers()

    def log_message(self, *args):  # nothing about a visitor is written down
        pass


if __name__ == "__main__":
    Handler.db = open_db(os.environ.get("MILO_DB", "counts.sqlite3"))
    Handler.notes = Notes(Handler.db)
    ThreadingHTTPServer(("127.0.0.1", 8768), Handler).serve_forever()
