"""Local change: tokens are counted by day and model, and nothing is written until a brain keeps them."""

import json
import tempfile
from pathlib import Path
from unittest import TestCase

from freefall import usage


class Tokens(TestCase):
    def setUp(self):
        self.dir = tempfile.TemporaryDirectory()
        self.addCleanup(self.dir.cleanup)
        self.addCleanup(usage.keep_in, None)

    def saved(self):
        return json.loads(Path(self.dir.name, usage.FILE_NAME).read_text())

    def test_what_each_vendor_says(self):
        self.assertEqual(usage.read({"usage": {"prompt_tokens": 7, "completion_tokens": 3}}), (7, 3))
        self.assertEqual(usage.read({"response": {"usage": {"input_tokens": 7, "output_tokens": 3}}}), (7, 3))
        self.assertEqual(usage.read({"message": {"usage": {"input_tokens": 7, "output_tokens": 1}}}), (7, 1))
        told = {"usageMetadata": {"promptTokenCount": 7, "candidatesTokenCount": 3, "thoughtsTokenCount": 4}}
        self.assertEqual(usage.read(told), (7, 7))
        for nothing in ({}, {"usage": None}, {"choices": []}, {"message": "hi"}, {"usage": {"prompt_tokens": None}}):
            self.assertEqual(usage.read(nothing), (0, 0))

    def test_adds_up_by_day_and_model(self):
        usage.keep_in(self.dir.name)
        noon = 1_798_171_200.0
        usage.add("qwen4:35b", 10, 2, noon)
        usage.add("qwen4:35b", 5, 1, noon)
        usage.add("muse", 1, 1, noon + 86_400)
        days = self.saved()
        self.assertEqual([list(d) for d in days.values()], [["qwen4:35b"], ["muse"]])
        self.assertEqual(list(days.values())[0]["qwen4:35b"], {"input": 15, "output": 3, "requests": 2})

    def test_old_days_and_a_broken_file_go(self):
        usage.keep_in(self.dir.name)
        Path(self.dir.name, usage.FILE_NAME).write_text("not json")
        usage.add("a", 1, 1, 1_700_000_000)
        usage.add("a", 1, 1, 1_700_000_000 + 401 * 86_400)
        self.assertEqual(len(self.saved()), 1)

    def test_nothing_without_a_folder_or_tokens(self):
        usage.add("a", 1, 1)
        usage.keep_in(self.dir.name)
        usage.add("a", 0, 0)
        self.assertEqual(list(Path(self.dir.name).iterdir()), [])

    def test_what_a_model_is_for_and_how_long_it_took(self):
        usage.keep_in(self.dir.name)
        with usage.as_role("expert"):
            usage.add("big", 10, 2, 1_798_171_200.0, role=usage.role(), first=0.5, took=2.25)
        usage.add("big", 10, 2, 1_798_171_200.0, first=0.25, took=0.75)
        self.assertEqual(usage.role(), "")
        kept = {"input": 20, "output": 4, "requests": 2, "role": "expert", "first": 750, "took": 3000, "timed": 2}
        self.assertEqual(list(self.saved().values())[0]["big"], kept)
