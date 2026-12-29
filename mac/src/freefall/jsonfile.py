"""A small file of lists that the brain and the app both change (lessons, the long memory, automations): private, one writer
at a time, never half written. A missing or broken file counts as empty."""

from __future__ import annotations

import json
import os
import tempfile
from contextlib import contextmanager
from pathlib import Path
from typing import Any, ClassVar

try:
    import fcntl
except ImportError:  # Windows
    fcntl = None


class JsonFile:
    NAME: ClassVar[str]

    def __init__(self, path: str | Path):
        self.path = Path(path).expanduser()

    @classmethod
    def in_data_dir(cls, data_dir: str | Path):
        return cls(Path(data_dir).expanduser() / cls.NAME)

    def read(self) -> dict[str, Any]:
        try:
            d = json.loads(self.path.read_text(encoding="utf-8"))
        except (OSError, ValueError):
            return {}
        return d if isinstance(d, dict) else {}

    def rows(self, d: dict[str, Any], key: str, *needs: str) -> list[dict[str, Any]]:
        """The entries of one list that have what every entry needs."""
        found = d.get(key)
        return [x for x in found if isinstance(x, dict) and all(k in x for k in needs)] if isinstance(found, list) else []

    @contextmanager
    def locked(self):
        """The app takes the same lock (Swift: MiloFile)."""
        self.path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
        fd = os.open(self.path.with_name(self.path.name + ".lock"), os.O_CREAT | os.O_RDWR, 0o600)
        try:
            if fcntl is not None:
                fcntl.flock(fd, fcntl.LOCK_EX)
            yield
        finally:
            os.close(fd)

    def write(self, d: dict[str, Any]) -> None:
        fd, tmp = tempfile.mkstemp(dir=self.path.parent, prefix=self.path.name + ".", suffix=".tmp")
        try:
            with os.fdopen(fd, "w", encoding="utf-8") as fh:  # mkstemp makes it 0600
                json.dump({"version": 1, **d}, fh, ensure_ascii=False, indent=1)
            os.replace(tmp, self.path)
        except BaseException:
            Path(tmp).unlink(missing_ok=True)
            raise
