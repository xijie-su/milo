# The daily counter and the letter box

Two questions: how many devices used Milo today, and what do people want to tell the developer? The counter stores nothing but numbers per
day, platform, version and language. A note is stored with its text and the contact its writer gave. See [PRIVACY.md](../PRIVACY.md).

Two of them run, the same code: Beijing for mainland China, Tokyo for everybody else. The app picks by time zone.

```sh
sudo mkdir -p /opt/milo-stats && sudo cp server.py report.py /opt/milo-stats/
sudo cp milo-stats.service /etc/systemd/system/ && sudo systemctl enable --now milo-stats
sudo python3 /opt/milo-stats/report.py 14     # the last 14 days, then the newest notes
python3 test_server.py
```

It listens on 127.0.0.1:8768. Put a TLS proxy in front, pass on `/v1/used` and `/v1/note`, and keep its access log off for them, or you will
record visitors' IP addresses after all. If the proxy sets `X-Milo-From` to the visitor's address, the server takes three notes a day from
one; without it, limit that in the proxy. Notes come from strangers: never run or open what is in them.

Running a fork? Change the addresses in `DeveloperNote.kt`, `DeveloperNote.swift` and `daily.rs` to your own.
