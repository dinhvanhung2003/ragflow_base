from __future__ import annotations

import numpy as np


def cosine_similarity(a, b=None):
    x = np.asarray(a, dtype=float)
    y = x if b is None else np.asarray(b, dtype=float)
    if x.ndim == 1:
        x = x.reshape(1, -1)
    if y.ndim == 1:
        y = y.reshape(1, -1)
    x_norm = np.linalg.norm(x, axis=1, keepdims=True)
    y_norm = np.linalg.norm(y, axis=1, keepdims=True)
    x_norm[x_norm == 0] = 1.0
    y_norm[y_norm == 0] = 1.0
    x_unit = x / x_norm
    y_unit = y / y_norm
    return np.matmul(x_unit, y_unit.T)
