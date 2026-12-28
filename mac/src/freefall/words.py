"""The brain's own words in the app's language: what it says aloud and writes in its messages.

The code says them in Chinese, `say("学会了")`, and other languages look them up by that text in
`i18n/<code>.tsv` (the same way as the app's Words.swift, checked by tools/i18n.py). The app passes its
language as MILO_LANG.
"""

from __future__ import annotations

import os
import re
from functools import cache
from pathlib import Path

CODES = {
    "zh": "Chinese", "en": "English", "ja": "Japanese", "ko": "Korean",
    "es": "Spanish", "fr": "French", "de": "German", "ru": "Russian",
}  # fmt: skip


def code() -> str:
    c = os.environ.get("MILO_LANG", "zh")
    return c if c in CODES else "en"


def language() -> str:
    """Its English name, for a prompt."""
    return CODES[code()]


def search_address() -> str:
    """Where a web search goes, up to the words: Google cannot be reached from mainland China, Baidu reads little but Chinese."""
    return "https://www.baidu.com/s?wd=" if code() == "zh" else "https://www.google.com/search?q="


@cache
def _table(lang: str) -> dict[str, str]:
    try:
        lines = (Path(__file__).parent / "i18n" / f"{lang}.tsv").read_text("utf-8").splitlines()
    except OSError:
        return {}
    return dict(x.replace("\\n", "\n").split("\t", 1) for x in lines if "\t" in x)


def say(text: str, *values: object) -> str:
    """`text` in the app's language, with {0}, {1} … filled in."""
    lang = code()
    text = text if lang == "zh" else _table(lang).get(text, text)
    return re.sub(r"\{(\d)\}", lambda m: str(values[int(m[1])]), text) if values else text
