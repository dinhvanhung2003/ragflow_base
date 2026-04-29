"""Lightweight fallback shim for ormsgpack on Python runtimes without wheel support."""

from __future__ import annotations

import json
from typing import Any

OPT_SERIALIZE_PYDANTIC = 1


def _normalize(obj: Any) -> Any:
    if hasattr(obj, "model_dump"):
        return obj.model_dump()
    if isinstance(obj, dict):
        return {k: _normalize(v) for k, v in obj.items()}
    if isinstance(obj, (list, tuple)):
        return [_normalize(v) for v in obj]
    return obj


def packb(obj: Any, option: int | None = None) -> bytes:
    normalized = _normalize(obj)
    return json.dumps(normalized, ensure_ascii=False).encode("utf-8")
