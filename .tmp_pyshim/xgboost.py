"""Minimal xgboost shim for environments where native wheels are unavailable."""

from __future__ import annotations

from typing import Any


class DMatrix:
    def __init__(self, data: Any):
        self.data = data


class Booster:
    def __init__(self) -> None:
        self._params: dict[str, Any] = {}

    def set_param(self, params: dict[str, Any]) -> None:
        self._params.update(params)

    def load_model(self, path: str) -> None:
        # No-op in shim mode.
        return None

    def predict(self, dmatrix: DMatrix) -> list[float]:
        # Default to concatenate behavior in parser fallback.
        return [1.0]
