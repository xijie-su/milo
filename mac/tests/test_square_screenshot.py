"""Qwen4 gets its one screenshot as a 1000x1000 picture: pixels and the 0-1000 grid are then the same numbers."""

import base64
import io
import unittest

from PIL import Image

from freefall.providers.openai_compatible import OpenAICompatibleProvider
from freefall.types import Frame, Message


def frame(w: int, h: int) -> Frame:
    out = io.BytesIO()
    Image.new("RGB", (w, h), "white").save(out, "JPEG")
    return Frame(out.getvalue(), w, h, 0.0)


def turn(w: int, h: int) -> list[Message]:
    return [
        Message("system", "s"),
        Message("user", f"Task: Screenshot: 5x5 px is what I typed\nScreenshot: {w}x{h} px of display 1 (1710x1112 pt), captured"),
    ]


def sent(model: str, w: int, h: int, space: str = "norm1000", n: int = 1):
    p = OpenAICompatibleProvider(model, None, "http://127.0.0.1:1/v1")
    p.coordinate_space = space
    frames, messages = [frame(w, h) for _ in range(n)], turn(w, h)
    parts = p.payload(messages, frames, 100)["messages"][-1]["content"]
    url = next(x["image_url"]["url"] for x in parts if x["type"] == "image_url")
    size = Image.open(io.BytesIO(base64.b64decode(url.split(",", 1)[1]))).size
    # The caller's own turn is not touched: a click is still converted with the real size.
    assert (frames[0].width, frames[0].height) == (w, h) and messages[-1].content == turn(w, h)[-1].content
    return size, next(x["text"] for x in parts if x["type"] == "text")


class SquareScreenshotTests(unittest.TestCase):
    def test_qwen4_gets_a_square_and_the_text_says_so(self):
        for model in ("qwen4-35b-a3b", "Qwen4-35B-A3B-Uncensored-oQ4e-mtp"):
            for w, h in ((1280, 832), (1280, 960), (872, 776), (832, 1280)):
                size, text = sent(model, w, h)
                self.assertEqual(size, (1000, 1000))
                self.assertIn("\nScreenshot: 1000x1000 px of display 1 (1710x1112 pt)", text)
                self.assertIn("Screenshot: 5x5 px is what I typed", text)

    def test_everything_else_is_sent_as_it_is(self):
        for args in (
            ("qwen4-35b-a3b", 1280, 536),  # an ultrawide display
            ("Qwen3.5-4B-MLX-4bit", 1280, 832),
            ("qwen4-35b-a3b", 1280, 832, "pixels"),
            ("qwen4-35b-a3b", 1280, 832, "norm1000", 2),
        ):
            size, text = sent(*args)
            self.assertEqual(size, args[1:3])
            self.assertIn(f"\nScreenshot: {args[1]}x{args[2]} px", text)

    def test_a_broken_picture_is_passed_on(self):
        p = OpenAICompatibleProvider("qwen4-35b-a3b", None, "http://127.0.0.1:1/v1")
        p.coordinate_space = "norm1000"
        parts = p.payload(turn(1280, 832), [Frame(b"abc", 1280, 832, 0.0)], 100)["messages"][-1]["content"]
        self.assertIn("1280x832", parts[-1]["text"])


if __name__ == "__main__":
    unittest.main()
