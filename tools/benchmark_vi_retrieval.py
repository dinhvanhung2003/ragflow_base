#!/usr/bin/env python3
"""Benchmark Vietnamese retrieval snapshots before/after tokenizer or re-index changes.

Usage examples:
1) Take baseline snapshot:
   python tools/benchmark_vi_retrieval.py snapshot \
     --api-base http://127.0.0.1:9380 \
     --beta-token <TOKEN> \
     --kb-id 72c0285e37bc11f1835159d270b68634 \
     --questions-file test_docs/questions_vi.txt \
     --output test_docs/vi_snapshot_before.json

2) Take after snapshot (after patch + re-ingest):
   python tools/benchmark_vi_retrieval.py snapshot ... --output test_docs/vi_snapshot_after.json

3) Compare:
   python tools/benchmark_vi_retrieval.py compare \
     --before test_docs/vi_snapshot_before.json \
     --after test_docs/vi_snapshot_after.json
"""

from __future__ import annotations

import argparse
import importlib
import json
import re
import statistics
import sys
import urllib.error
import urllib.request
from dataclasses import dataclass
from pathlib import Path
from typing import Any

from rag.nlp import rag_tokenizer as patched_rag_tokenizer


def _read_questions(path: Path) -> list[str]:
    lines = [ln.strip() for ln in path.read_text(encoding="utf-8").splitlines()]
    return [ln for ln in lines if ln and not ln.startswith("#")]


def _post_json(url: str, payload: dict[str, Any], token: str, timeout_sec: int = 60) -> dict[str, Any]:
    req = urllib.request.Request(url)
    req.method = "POST"
    req.add_header("Authorization", f"Bearer {token}")
    req.add_header("Content-Type", "application/json; charset=utf-8")
    body = json.dumps(payload, ensure_ascii=False).encode("utf-8")
    try:
        with urllib.request.urlopen(req, data=body, timeout=timeout_sec) as resp:
            return json.loads(resp.read().decode("utf-8"))
    except urllib.error.HTTPError as exc:
        err_body = exc.read().decode("utf-8", errors="replace")
        raise RuntimeError(f"HTTP {exc.code}: {err_body}") from exc


def _fragment_ratio(tokens: str) -> float:
    arr = [t for t in tokens.split() if t]
    if not arr:
        return 0.0
    alpha = [t for t in arr if re.search(r"[A-Za-zÀ-ỹà-ỹ]", t)]
    if not alpha:
        return 0.0
    one_char = [t for t in alpha if len(t) == 1]
    return len(one_char) / len(alpha)


@dataclass
class Chunk:
    chunk_id: str
    doc_name: str
    similarity: float
    vector_similarity: float
    term_similarity: float


def _to_chunk(chunk: dict[str, Any]) -> Chunk:
    return Chunk(
        chunk_id=str(chunk.get("chunk_id", "")),
        doc_name=str(chunk.get("docnm_kwd", "")),
        similarity=float(chunk.get("similarity", 0.0) or 0.0),
        vector_similarity=float(chunk.get("vector_similarity", 0.0) or 0.0),
        term_similarity=float(chunk.get("term_similarity", 0.0) or 0.0),
    )


def _snapshot(args: argparse.Namespace) -> int:
    questions = _read_questions(Path(args.questions_file))
    if not questions:
        print("No questions found.", file=sys.stderr)
        return 2

    try:
        legacy_mod = importlib.import_module("infinity.rag_tokenizer")
        legacy = legacy_mod.RagTokenizer()
    except ModuleNotFoundError as exc:
        raise RuntimeError(
            "Missing dependency 'infinity'. Run this script inside RagFlow runtime/container."
        ) from exc
    output: dict[str, Any] = {
        "meta": {
            "api_base": args.api_base,
            "kb_id": args.kb_id,
            "size": args.size,
            "top_k": args.top_k,
            "similarity_threshold": args.similarity_threshold,
            "vector_similarity_weight": args.vector_similarity_weight,
            "question_count": len(questions),
        },
        "items": [],
    }

    for idx, q in enumerate(questions, start=1):
        payload = {
            "kb_id": [args.kb_id],
            "question": q,
            "size": args.size,
            "top_k": args.top_k,
            "similarity_threshold": args.similarity_threshold,
            "vector_similarity_weight": args.vector_similarity_weight,
        }
        resp = _post_json(
            f"{args.api_base.rstrip('/')}/api/v1/searchbots/retrieval_test",
            payload,
            args.beta_token,
            timeout_sec=args.timeout,
        )
        chunks = [_to_chunk(c) for c in (resp.get("data", {}) or {}).get("chunks", [])]

        legacy_tks = legacy.tokenize(q)
        patched_tks = patched_rag_tokenizer.tokenize(q)

        output["items"].append(
            {
                "question": q,
                "question_tokens_legacy": legacy_tks,
                "question_tokens_patched": patched_tks,
                "legacy_fragment_ratio": round(_fragment_ratio(legacy_tks), 6),
                "patched_fragment_ratio": round(_fragment_ratio(patched_tks), 6),
                "chunks": [
                    {
                        "chunk_id": c.chunk_id,
                        "doc_name": c.doc_name,
                        "similarity": c.similarity,
                        "vector_similarity": c.vector_similarity,
                        "term_similarity": c.term_similarity,
                    }
                    for c in chunks
                ],
            }
        )
        print(f"[{idx}/{len(questions)}] done")

    Path(args.output).write_text(json.dumps(output, ensure_ascii=False, indent=2), encoding="utf-8")
    print(f"Saved snapshot: {args.output}")
    return 0


def _compare(args: argparse.Namespace) -> int:
    before = json.loads(Path(args.before).read_text(encoding="utf-8"))
    after = json.loads(Path(args.after).read_text(encoding="utf-8"))

    b_map = {it["question"]: it for it in before.get("items", [])}
    a_map = {it["question"]: it for it in after.get("items", [])}

    common = [q for q in b_map.keys() if q in a_map]
    if not common:
        print("No overlapping questions between before and after snapshots.", file=sys.stderr)
        return 2

    overlaps = []
    top1_changed = 0
    legacy_frag_before = []
    patched_frag_after = []

    for q in common:
        b = b_map[q]
        a = a_map[q]
        b_ids = [c.get("chunk_id", "") for c in b.get("chunks", [])]
        a_ids = [c.get("chunk_id", "") for c in a.get("chunks", [])]

        b_set = set(b_ids[: args.k])
        a_set = set(a_ids[: args.k])
        denom = max(1, len(b_set))
        overlaps.append(len(b_set & a_set) / denom)

        b_top1 = b_ids[0] if b_ids else ""
        a_top1 = a_ids[0] if a_ids else ""
        if b_top1 != a_top1:
            top1_changed += 1

        legacy_frag_before.append(float(b.get("legacy_fragment_ratio", 0.0)))
        patched_frag_after.append(float(a.get("patched_fragment_ratio", 0.0)))

    print("=== Benchmark Summary ===")
    print(f"questions_compared: {len(common)}")
    print(f"avg_overlap@{args.k}: {statistics.mean(overlaps):.4f}")
    print(f"top1_changed_ratio: {top1_changed / len(common):.4f}")
    print(f"avg_legacy_fragment_ratio(before): {statistics.mean(legacy_frag_before):.4f}")
    print(f"avg_patched_fragment_ratio(after): {statistics.mean(patched_frag_after):.4f}")

    return 0


def _build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(description="Vietnamese retrieval benchmark helper")
    sub = parser.add_subparsers(dest="cmd", required=True)

    p_snap = sub.add_parser("snapshot", help="Run retrieval_test and save a snapshot")
    p_snap.add_argument("--api-base", required=True)
    p_snap.add_argument("--beta-token", required=True)
    p_snap.add_argument("--kb-id", required=True)
    p_snap.add_argument("--questions-file", required=True)
    p_snap.add_argument("--output", required=True)
    p_snap.add_argument("--size", type=int, default=8)
    p_snap.add_argument("--top-k", type=int, default=128)
    p_snap.add_argument("--similarity-threshold", type=float, default=0.1)
    p_snap.add_argument("--vector-similarity-weight", type=float, default=0.3)
    p_snap.add_argument("--timeout", type=int, default=60)

    p_cmp = sub.add_parser("compare", help="Compare two snapshots")
    p_cmp.add_argument("--before", required=True)
    p_cmp.add_argument("--after", required=True)
    p_cmp.add_argument("-k", type=int, default=8)

    return parser


def main() -> int:
    parser = _build_parser()
    args = parser.parse_args()
    if args.cmd == "snapshot":
        return _snapshot(args)
    if args.cmd == "compare":
        return _compare(args)
    parser.print_help()
    return 2


if __name__ == "__main__":
    raise SystemExit(main())
