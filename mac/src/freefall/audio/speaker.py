"""Whose voice it is (local change): after someone has called the assistant by name, what the same person says next
needs no name (live/local.py).

CAM++ of 3D-Speaker (Alibaba, Apache-2.0; speaker.onnx, 14 MB) turns a few seconds of speech into 192 numbers; two
pieces by one person point the same way. It runs on this computer in about 0.1 s. A voice is kept in memory only,
until somebody else calls or the app closes; it is never written down or sent anywhere.

Measured with one man's lectures and nine other voices, clean and as a laptop hears them from a distance: a person's
own next sentence scores 0.5 to 0.7, somebody else's 0.1 to 0.35.
"""

from __future__ import annotations

from functools import cache
from pathlib import Path

RATE = 16_000
SAME, SAME_SHORT, SHORT_S = 0.35, 0.30, 1.5
LONGEST_S = 6
MODEL = Path(__file__).with_name("speaker.onnx")


@cache
def _model():
    """None where the brain has no ONNX Runtime (Windows): then every voice counts as the same."""
    try:
        import numpy as np
        import onnxruntime as ort

        o = ort.SessionOptions()
        o.intra_op_num_threads, o.log_severity_level = 2, 3
        run = ort.InferenceSession(str(MODEL), o, providers=["CPUExecutionProvider"])
    except Exception:
        return None

    def mel(f):
        return 1127 * np.log(1 + f / 700)

    low, high = mel(20.0), mel(RATE / 2)
    step = (high - low) / 81
    left = low + np.arange(80)[:, None] * step
    at = mel(np.arange(256) * RATE / 512)
    bank = np.maximum(0, np.minimum((at - left) / step, (left + 2 * step - at) / step)).astype(np.float32)
    window = (0.5 - 0.5 * np.cos(2 * np.pi * np.arange(400) / 399)) ** 0.85
    return np, run, bank, window


def print_of(pcm: bytes, rate: int):
    """The voice in this mono PCM16, or None: nothing to hear, or no model."""
    m = _model()
    if m is None:
        return None
    np, run, bank, window = m
    y = np.frombuffer(pcm[: len(pcm) // 2 * 2], np.int16).astype(np.float64) / 32768
    if rate != RATE:
        # Averaging over one step of the new rate is filter enough for speech.
        n = int(len(y) * RATE / rate)
        sums = np.concatenate([[0], np.cumsum(y)])
        edge = np.interp(np.arange(n + 1) * rate / RATE, np.arange(len(sums)), sums)
        y = np.diff(edge) * RATE / rate
    frames = y[: len(y) // 320 * 320].reshape(-1, 320)
    level = np.sqrt((frames**2).mean(1)) if len(frames) else np.zeros(1)
    y = frames[level > level.max() * 0.08].reshape(-1)[: LONGEST_S * RATE] if len(frames) else y  # pauses say nothing about who speaks
    if len(y) < 0.3 * RATE:
        return None
    x = np.lib.stride_tricks.sliding_window_view(y, 400)[::160]
    x = x - x.mean(1, keepdims=True)
    x = np.concatenate([x[:, :1] * 0.03, x[:, 1:] - 0.97 * x[:, :-1]], 1) * window
    power = np.abs(np.fft.rfft(x, 512))[:, :256] ** 2
    f = np.log(np.maximum(power @ bank.T, np.finfo(np.float32).eps)).astype(np.float32)
    v = run.run(None, {"x": (f - f.mean(0))[None]})[0][0]
    return v / np.linalg.norm(v), len(y) / RATE


class Voice:
    """The person the assistant is talking with."""

    def __init__(self) -> None:
        self.sum = None

    def is_same(self, heard) -> bool:
        """True also when there is nothing to compare."""
        return heard is None or self.sum is None or self.likeness(heard) >= (SAME if heard[1] >= SHORT_S else SAME_SHORT)

    def likeness(self, heard) -> float:
        return float(self.sum @ heard[0] / float(self.sum @ self.sum) ** 0.5)

    def learn(self, heard, *, calling: bool = False) -> None:
        """Another sentence of this person makes the voice surer. Who calls by name is the person from then on."""
        if heard is None:
            return
        v = heard[0] * min(heard[1], 3.0)
        self.sum = v if self.sum is None or calling and not self.is_same(heard) else self.sum + v
