import json
import threading
import unittest
import urllib.error
import urllib.request
from http.server import ThreadingHTTPServer

import server as s

BASE = {"p": "mac", "v": "1.0.0", "l": "zh"}


class NotesTest(unittest.TestCase):
    def setUp(self):
        self.db = s.open_db(":memory:")
        self.notes = s.Notes(self.db)

    def add(self, sender="a", at="2026-12-27 10:00", **d):
        got = s.read(json.dumps({**BASE, "t": "你好", **d}))
        return self.notes.add(*got, sender, at)

    def rows(self):
        return self.db.execute("SELECT text, contact FROM note ORDER BY id").fetchall()

    def test_length(self):
        self.assertEqual(204, self.add(t="字" * 500, c="微" * 100))
        for d in ({"t": "字" * 501}, {"t": ""}, {"t": " \n "}, {"t": None}, {"c": "微" * 101}):
            self.assertEqual(400, self.add(**d), d)
        self.assertEqual(1, len(self.rows()))

    def test_nothing_that_can_move_a_terminal(self):
        self.add(t="a\x1b[2J\x07b\u202ec\u2028d\n第二行👩\u200d⚕️", c="x\ny\x9b1m")
        self.assertEqual([("a[2Jbcd\n第二行👩\u200d⚕️", "x y1m")], self.rows())

    def test_three_a_day_from_one_address(self):
        self.assertEqual([204, 204, 204, 429], [self.add() for _ in range(4)])
        self.assertEqual(204, self.add(sender="b"))
        self.assertEqual(204, self.add(at="2026-12-28 00:00"))
        self.assertNotIn("a", str(self.notes.sent))

    def test_a_full_day_and_old_notes(self):
        self.db.executemany("INSERT INTO note (at, text) VALUES (?, 'x')", [("2026-12-27 09:00",)] * s.PER_DAY + [("2025-12-01 09:00",)])
        self.assertEqual(429, self.add(sender=""))
        self.assertEqual(s.PER_DAY, len(self.rows()))

    def test_not_milo(self):
        for bad in ("", "[]", "3", '{"p":"mac"}', '{"p":"tv","v":"1"}', '{"p":"mac","v":"1; drop"}', "[" * 9000):
            self.assertIsNone(s.read(bad), bad[:20])


class HttpTest(unittest.TestCase):
    def test_both_addresses(self):
        class H(s.Handler):
            db = s.open_db(":memory:")
        H.notes = s.Notes(H.db)
        web = ThreadingHTTPServer(("127.0.0.1", 0), H)
        threading.Thread(target=web.serve_forever, daemon=True).start()

        def post(path, body):
            try:
                return urllib.request.urlopen(urllib.request.Request(f"http://127.0.0.1:{web.server_port}{path}", body, {"X-Milo-From": "1.2.3.4"})).status
            except urllib.error.HTTPError as e:
                return e.code
        self.assertEqual(204, post("/v1/used", json.dumps(BASE).encode()))
        self.assertEqual(204, post("/v1/note", json.dumps({**BASE, "t": "好用", "c": "微信 abc"}).encode()))
        self.assertEqual(400, post("/v1/used", b"x" * 201))
        self.assertEqual(400, post("/v1/note", b"x" * 8001))
        self.assertEqual(400, post("/else", json.dumps(BASE).encode()))
        self.assertEqual([("mac", 1)], H.db.execute("SELECT platform, n FROM used").fetchall())
        self.assertEqual([("好用", "微信 abc")], H.db.execute("SELECT text, contact FROM note").fetchall())
        web.shutdown()
        web.server_close()


if __name__ == "__main__":
    unittest.main()
