#!/usr/bin/env python3
"""Enrich law documents metadata by parsing structure_map_json and generating
article/clause/point metadata and citations.

Usage:
    python tools/enrich_law_metadata.py --input law/luat/exports/documents.jsonl \
        --output law/luat/exports/documents_enriched.jsonl
"""
from __future__ import annotations

import argparse
import json
import re
from pathlib import Path
from typing import Any, Dict, List, Optional


NUM_RE = re.compile(r"\bĐi[eê]u\s*([0-9]+)\b", re.IGNORECASE)
ROMAN_RE = re.compile(r"\bĐi[eê]u\s*([IVXLCDM]+)\b", re.IGNORECASE)


def parse_nodes(structure: Any) -> List[Dict[str, Any]]:
    nodes: List[Dict[str, Any]] = []
    if not structure:
        return nodes
    if isinstance(structure, str):
        try:
            structure = json.loads(structure)
        except Exception:
            return nodes

    for node in structure:
        role = node.get("role") or ""
        anchor = node.get("anchor")
        text = node.get("text") or ""
        start_char = node.get("start_char")
        end_char = node.get("end_char")
        depth = node.get("depth")

        number: Optional[int] = None
        roman = None
        m = NUM_RE.search(text)
        if m:
            try:
                number = int(m.group(1))
            except Exception:
                number = None
        else:
            m2 = ROMAN_RE.search(text)
            if m2:
                roman = m2.group(1)

        nodes.append({
            "role": role,
            "anchor": anchor,
            "text": text,
            "number": number,
            "roman": roman,
            "start_char": start_char,
            "end_char": end_char,
            "depth": depth,
        })

    return nodes


def build_citation(record: Dict[str, Any], node: Dict[str, Any]) -> str:
    title = record.get("title") or ""
    parts = [title]
    if node.get("role"):
        if node.get("role") == "article":
            if node.get("number"):
                parts.append(f"Điều {node['number']}")
            elif node.get("roman"):
                parts.append(f"Điều {node['roman']}")
        else:
            # generic
            if node.get("text"):
                parts.append(node.get("text"))
    return ", ".join([p for p in parts if p])


def enrich_record(rec: Dict[str, Any]) -> Dict[str, Any]:
    out = dict(rec)
    structure = rec.get("structure_map_json") or rec.get("outline_json")
    nodes = parse_nodes(structure)
    out["structure_nodes"] = nodes

    # collect articles, clauses, points
    articles = [n for n in nodes if (n.get("role") == "article")]
    out["articles"] = articles

    # try to add an example citation for the first article
    if articles:
        out.setdefault("citation_examples", [])
        out["citation_examples"].append(build_citation(rec, articles[0]))

    # attempt to mark effect_status_text normalized
    if out.get("effect_status") is not None and not out.get("effect_status_text"):
        st = out.get("effect_status")
        mapping = {1: "Chưa hiệu lực", 2: "Hiệu lực", 3: "Hết hiệu lực"}
        out["effect_status_text"] = mapping.get(st, str(st))

    return out


def process(input_path: Path, output_path: Path, limit: Optional[int] = None) -> int:
    count = 0
    with input_path.open("r", encoding="utf-8") as inf, output_path.open("w", encoding="utf-8") as outf:
        for line in inf:
            if not line.strip():
                continue
            try:
                rec = json.loads(line)
            except Exception:
                continue
            enriched = enrich_record(rec)
            outf.write(json.dumps(enriched, ensure_ascii=False) + "\n")
            count += 1
            if limit and count >= limit:
                break
    return count


def main() -> None:
    p = argparse.ArgumentParser()
    p.add_argument("--input", "-i", type=Path, required=True)
    p.add_argument("--output", "-o", type=Path, required=True)
    p.add_argument("--limit", type=int, default=None, help="process n records then stop (for testing)")
    args = p.parse_args()

    args.output.parent.mkdir(parents=True, exist_ok=True)
    print(f"Reading from {args.input} writing to {args.output}")
    n = process(args.input, args.output, args.limit)
    print(f"Wrote {n} enriched records")


if __name__ == "__main__":
    main()
