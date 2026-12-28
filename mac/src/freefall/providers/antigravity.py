"""`antigravity:<model>` in the settings. Google's agent does whole tasks itself (../antigravity.py), so nothing asks it for one turn."""

from __future__ import annotations

from .base import ProviderError


class AntigravityProvider:
    coordinate_space = "pixels"
    timing = None

    def __init__(self, model: str = ""):
        self.name = f"antigravity:{model}" if model else "antigravity"

    def stream(self, *args, **kwargs):
        raise ProviderError("Antigravity does whole tasks only. For this, pick another model.")
