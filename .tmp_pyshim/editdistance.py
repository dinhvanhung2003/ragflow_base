"""Pure-Python fallback for editdistance package."""

from __future__ import annotations


def eval(a, b):
    sa = str(a)
    sb = str(b)
    if sa == sb:
        return 0
    if not sa:
        return len(sb)
    if not sb:
        return len(sa)

    prev = list(range(len(sb) + 1))
    for i, ca in enumerate(sa, start=1):
        curr = [i]
        for j, cb in enumerate(sb, start=1):
            ins = curr[j - 1] + 1
            delete = prev[j] + 1
            subs = prev[j - 1] + (0 if ca == cb else 1)
            curr.append(min(ins, delete, subs))
        prev = curr
    return prev[-1]
