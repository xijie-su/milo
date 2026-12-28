# Milo for Mac

Built on [Freefall](https://github.com/walidboulanouar/freefall) (MIT). Some names inside still say Freefall: the
executable, the Python package, `~/.freefall` and the keychain service. Because of that, don't run both at once.

| Folder | What it is |
|---|---|
| `app/` | The Mac app (Swift). `app/Sources/FreefallClient/Look` is shared with the iPhone app |
| `src/freefall/` | The brain (Python): plans, checks and asks before risky steps |
| `protocol/` | What the app and the brain say to each other |
| `clients/` | Freefall's Rust client. [Milo for Windows](../windows) is built on it; the Linux part is not tested by Milo |
| `tools/i18n.py` | Checks and merges the translations |

```sh
make app         # brain + app/build/Milo.app, signed with a stable identity of your own
make dmg         # dist/Milo.dmg with the brain inside
make dmg-check   # mount it and prove that it runs
make test        # Python and Swift tests; set MILO_LANG=en for the Swift ones
```

Text in the code is Chinese and is looked up in `app/Resources/i18n/<language>.tsv` and `src/freefall/i18n/<language>.tsv`.
To fix a translation, edit the right-hand column there.

`scripts/relay_service.py` is optional: it lets your own computers and phone hand tasks to each other. Its first lines
explain the settings file it needs.

A phone reaches the relay at `<your AI address>/computers`. Behind the same TLS proxy as your model, forward that path to
`~/.freefall/relay-net.sock`; the phone sends the same key as for the model.
