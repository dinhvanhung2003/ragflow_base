#
#  Copyright 2026 The InfiniFlow Authors. All Rights Reserved.
#
#  Licensed under the Apache License, Version 2.0 (the "License");
#  you may not use this file except in compliance with the License.
#  You may obtain a copy of the License at
#
#      http://www.apache.org/licenses/LICENSE-2.0
#
#  Unless required by applicable law or agreed to in writing, software
#  distributed under the License is distributed on an "AS IS" BASIS,
#  WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
#  See the License for the specific language governing permissions and
#  limitations under the License.
#

from __future__ import annotations

import re

LEGAL_CHUNK_FIELDS = ["legal_law", "legal_article", "legal_clause", "legal_point", "legal_citation"]

# Convenience mirror labels (stored inside chunk["metadata"] only).
VIETNAMESE_METADATA_KEYS = {
    "legal_law": "Luật",
    "legal_article": "Điều",
    "legal_clause": "Khoản",
    "legal_point": "Điểm",
    "legal_citation": "Trích dẫn",
}

# Document title line (loosely) — not only "Luật" but common Vietnamese legal doc types.
LAW_LINE_PATTERN = re.compile(
    r"(?im)^\s*((?:Luật|Nghị\s+định|Thông\s+tư|Pháp\s+lệnh|Nghị\s+quyết|Quyết\s+định)[^\n]{0,200})\s*$"
)
LAW_NUMBER_PATTERN = re.compile(r"(?im)\bLuật\s+số\s+([0-9]+/[0-9]{4}/[A-Z0-9\-]+)\b")
ARTICLE_PATTERN = re.compile(r"(?im)\bĐiều\s+([0-9]+[A-Za-z]?)\b")
CLAUSE_PATTERN = re.compile(r"(?im)\bKhoản\s+([0-9]+[A-Za-z]?)\b")
CLAUSE_FALLBACK_PATTERN = re.compile(r"(?im)(?:^|\n)\s*([0-9]{1,2})\.\s+")
POINT_PATTERN = re.compile(r"(?im)\bĐiểm\s+([a-zđ])\b")
POINT_FALLBACK_PATTERN = re.compile(r"(?im)(?:^|\n)\s*([a-zđ])\)\s+")


def _maybe_fix_mojibake(text: str) -> str:
    """Attempt to recover UTF-8 text that was decoded as latin-1/cp1252."""
    if not text:
        return text
    try:
        return text.encode("latin-1", errors="strict").decode("utf-8", errors="strict")
    except Exception:
        return text


def extract_legal_metadata(chunk_text: str | None) -> dict[str, str]:
    if not chunk_text:
        return {}

    text = str(chunk_text).strip()
    if not text:
        return {}

    normalized_text = _maybe_fix_mojibake(text)

    def _search(pattern: re.Pattern[str]):
        m = pattern.search(normalized_text)
        if m:
            return m
        return pattern.search(text)

    legal_law = None
    law_line = _search(LAW_LINE_PATTERN)
    if law_line:
        legal_law = re.sub(r"\s+", " ", law_line.group(1)).strip()
    else:
        law_no = _search(LAW_NUMBER_PATTERN)
        if law_no:
            legal_law = f"Luật số {law_no.group(1)}"

    legal_article = None
    article_match = _search(ARTICLE_PATTERN)
    if article_match:
        legal_article = f"Điều {article_match.group(1)}"

    legal_clause = None
    clause_match = _search(CLAUSE_PATTERN)
    if clause_match:
        legal_clause = f"Khoản {clause_match.group(1)}"
    elif legal_article:
        clause_fallback = _search(CLAUSE_FALLBACK_PATTERN)
        if clause_fallback:
            legal_clause = f"Khoản {clause_fallback.group(1)}"

    legal_point = None
    point_match = _search(POINT_PATTERN)
    if point_match:
        legal_point = f"Điểm {point_match.group(1)}"
    elif legal_clause:
        point_fallback = _search(POINT_FALLBACK_PATTERN)
        if point_fallback:
            legal_point = f"Điểm {point_fallback.group(1)}"

    legal_citation_parts = [p for p in [legal_law, legal_article, legal_clause, legal_point] if p]
    legal_citation = " - ".join(legal_citation_parts) if legal_citation_parts else None

    meta = {
        "legal_law": legal_law,
        "legal_article": legal_article,
        "legal_clause": legal_clause,
        "legal_point": legal_point,
        "legal_citation": legal_citation,
    }
    return {k: v for k, v in meta.items() if isinstance(v, str) and v.strip()}


def enrich_chunk_with_legal_metadata(
    chunk: dict,
    *,
    text: str | None = None,
    text_field: str = "content_with_weight",
) -> dict[str, str]:
    """
    Mutate chunk in-place:
    - set top-level legal_* fields (if missing)
    - merge legal_* into chunk["metadata"] (if dict-like)
    - mirror legal_* to Vietnamese labels in chunk["metadata"]
    """
    if not isinstance(chunk, dict):
        return {}

    if text is None:
        text = chunk.get(text_field)
    meta = extract_legal_metadata(text)
    if not meta:
        return {}

    for k, v in meta.items():
        chunk.setdefault(k, v)

    existing = chunk.get("metadata")
    merged = existing if isinstance(existing, dict) else {}
    for k, v in meta.items():
        merged.setdefault(k, v)
        vn_key = VIETNAMESE_METADATA_KEYS.get(k)
        if vn_key:
            merged.setdefault(vn_key, v)
    chunk["metadata"] = merged
    return meta


def enrich_chunks_with_legal_metadata(
    chunks: list[dict],
    *,
    text_field: str = "content_with_weight",
) -> None:
    """
    Enrich a list of chunks in-place with legal_* metadata and propagate context
    forward when chunks omit repeated headers.
    """
    if not chunks:
        return

    ctx: dict[str, str] = {}

    for chunk in chunks:
        if not isinstance(chunk, dict):
            continue

        text = chunk.get(text_field)
        meta = extract_legal_metadata(text)

        # Prefer already-present legal fields (e.g. produced by the LAWS parser)
        for k in LEGAL_CHUNK_FIELDS:
            v = chunk.get(k)
            if isinstance(v, str) and v.strip() and k not in meta:
                meta[k] = v.strip()

        # Update context (reset lower levels when higher-level changes)
        if meta.get("legal_law"):
            ctx["legal_law"] = meta["legal_law"]
            ctx.pop("legal_article", None)
            ctx.pop("legal_clause", None)
            ctx.pop("legal_point", None)
        if meta.get("legal_article"):
            ctx["legal_article"] = meta["legal_article"]
            ctx.pop("legal_clause", None)
            ctx.pop("legal_point", None)
        if meta.get("legal_clause"):
            ctx["legal_clause"] = meta["legal_clause"]
            ctx.pop("legal_point", None)
        if meta.get("legal_point"):
            ctx["legal_point"] = meta["legal_point"]

        filled = dict(meta)
        for k in ["legal_law", "legal_article", "legal_clause", "legal_point"]:
            if k not in filled and ctx.get(k):
                filled[k] = ctx[k]
        if "legal_citation" not in filled:
            parts = [
                p
                for p in [
                    filled.get("legal_law"),
                    filled.get("legal_article"),
                    filled.get("legal_clause"),
                    filled.get("legal_point"),
                ]
                if p
            ]
            if parts:
                filled["legal_citation"] = " - ".join(parts)

        if not filled:
            continue

        for k, v in filled.items():
            chunk.setdefault(k, v)

        existing = chunk.get("metadata")
        merged = existing if isinstance(existing, dict) else {}
        for k, v in filled.items():
            merged.setdefault(k, v)
            vn_key = VIETNAMESE_METADATA_KEYS.get(k)
            if vn_key:
                merged.setdefault(vn_key, v)
        chunk["metadata"] = merged

