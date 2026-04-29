from __future__ import annotations

import argparse
import os
import time
from typing import Any

import pymysql
from elasticsearch import Elasticsearch
from elasticsearch.helpers import bulk

from common.legal_metadata_utils import LEGAL_CHUNK_FIELDS, VIETNAMESE_METADATA_KEYS, enrich_chunks_with_legal_metadata


def _mysql_lookup_tenant_id(*, dataset_id: str, mysql_cfg: dict[str, Any]) -> str:
    conn = pymysql.connect(**mysql_cfg, autocommit=True)
    try:
        with conn.cursor() as cur:
            cur.execute("SELECT tenant_id FROM knowledgebase WHERE id=%s LIMIT 1", (dataset_id,))
            row = cur.fetchone()
            if not row or not row[0]:
                raise SystemExit(f"Dataset not found in MySQL: id={dataset_id}")
            return str(row[0])
    finally:
        conn.close()


def _iter_chunks_sorted(
    *,
    es: Elasticsearch,
    index: str,
    dataset_id: str,
    page_size: int,
):
    search_after = None
    sort = [
        {"doc_id": {"order": "asc"}},
        {"page_num_int": {"order": "asc", "missing": 0}},
        {"position_int": {"order": "asc", "missing": 0}},
        {"top_int": {"order": "asc", "missing": 0}},
        {"_id": {"order": "asc"}},
    ]
    body: dict[str, Any] = {
        "size": page_size,
        "_source": [
            "doc_id",
            "kb_id",
            "content_with_weight",
            "metadata",
            "legal_law",
            "legal_article",
            "legal_clause",
            "legal_point",
            "legal_citation",
            "page_num_int",
            "position_int",
            "top_int",
        ],
        "query": {"bool": {"filter": [{"term": {"kb_id": dataset_id}}]}},
        "sort": sort,
    }

    while True:
        if search_after is not None:
            body["search_after"] = search_after
        resp = es.search(index=index, body=body)
        hits = resp.get("hits", {}).get("hits", [])
        if not hits:
            break
        for h in hits:
            yield h
        search_after = hits[-1].get("sort")
        if not search_after:
            break


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Enrich existing chunks in Elasticsearch with Vietnamese legal metadata (Luật/Điều/Khoản/Điểm)."
    )
    parser.add_argument("--dataset-id", required=True)
    parser.add_argument("--tenant-id", default="", help="If omitted, look up from MySQL knowledgebase table.")

    parser.add_argument("--mysql-host", default="127.0.0.1")
    parser.add_argument("--mysql-port", type=int, default=5455)
    parser.add_argument("--mysql-user", default="root")
    parser.add_argument("--mysql-password", default=os.getenv("MYSQL_PASSWORD", "infini_rag_flow"))
    parser.add_argument("--mysql-db", default="rag_flow")

    parser.add_argument("--es-host", default="127.0.0.1")
    parser.add_argument("--es-port", type=int, default=1200)
    parser.add_argument("--es-user", default="elastic")
    parser.add_argument("--es-password", default=os.getenv("ELASTIC_PASSWORD", "infini_rag_flow"))

    parser.add_argument("--page-size", type=int, default=1000, help="Search page size (search_after).")
    parser.add_argument("--bulk-size", type=int, default=5000, help="Bulk update batch size.")
    parser.add_argument("--dry-run", action="store_true")

    args = parser.parse_args()

    dataset_id = args.dataset_id.strip()
    if not dataset_id:
        raise SystemExit("--dataset-id is required")

    mysql_cfg = dict(
        host=args.mysql_host,
        port=args.mysql_port,
        user=args.mysql_user,
        password=args.mysql_password,
        database=args.mysql_db,
        charset="utf8mb4",
    )

    tenant_id = (args.tenant_id or "").strip()
    if not tenant_id:
        tenant_id = _mysql_lookup_tenant_id(dataset_id=dataset_id, mysql_cfg=mysql_cfg)

    index = f"ragflow_{tenant_id}"
    es = Elasticsearch(
        hosts=[{"host": args.es_host, "port": args.es_port, "scheme": "http"}],
        basic_auth=(args.es_user, args.es_password),
        request_timeout=120,
    )

    if not es.indices.exists(index=index):
        raise SystemExit(f"Elasticsearch index not found: {index}")

    pending: list[dict[str, Any]] = []
    total_chunks = 0
    total_docs = 0
    updated_chunks = 0
    started = time.time()

    current_doc_id: str | None = None
    current: list[tuple[str, dict[str, Any]]] = []

    def flush_doc():
        nonlocal total_docs, updated_chunks, pending, current
        if not current:
            return
        total_docs += 1

        chunk_sources = [src for _, src in current]
        enrich_chunks_with_legal_metadata(chunk_sources, text_field="content_with_weight")

        for chunk_id, src in current:
            payload: dict[str, Any] = {}
            for f in LEGAL_CHUNK_FIELDS:
                v = src.get(f)
                if isinstance(v, str) and v.strip():
                    payload[f] = v.strip()

            meta = src.get("metadata")
            merged = meta if isinstance(meta, dict) else {}
            for f in LEGAL_CHUNK_FIELDS:
                v = payload.get(f)
                if v:
                    merged[f] = v
                    vn_key = VIETNAMESE_METADATA_KEYS.get(f)
                    if vn_key:
                        merged[vn_key] = v
            if merged:
                payload["metadata"] = merged

            if not payload:
                continue

            updated_chunks += 1
            pending.append({"_op_type": "update", "_index": index, "_id": chunk_id, "doc": payload})

        current = []

        if len(pending) >= args.bulk_size:
            if not args.dry_run:
                bulk(es, pending, refresh=False, raise_on_error=False)
            pending = []

    for hit in _iter_chunks_sorted(es=es, index=index, dataset_id=dataset_id, page_size=args.page_size):
        src = hit.get("_source") or {}
        doc_id = str(src.get("doc_id") or "")
        if not doc_id:
            continue

        if current_doc_id is None:
            current_doc_id = doc_id
        if doc_id != current_doc_id:
            flush_doc()
            current_doc_id = doc_id

        chunk_id = str(hit.get("_id"))
        current.append((chunk_id, dict(src)))
        total_chunks += 1

        if total_chunks % 20000 == 0:
            elapsed = max(time.time() - started, 1e-6)
            rate = total_chunks / elapsed
            print(
                f"PROGRESS chunks_scanned={total_chunks} docs={total_docs} "
                f"chunks_to_update={updated_chunks} rate={rate:.1f} chunks/s"
            )

    flush_doc()

    if pending and not args.dry_run:
        bulk(es, pending, refresh=False, raise_on_error=False)

    elapsed = max(time.time() - started, 1e-6)
    print(
        "DONE "
        f"index={index} dataset_id={dataset_id} chunks_scanned={total_chunks} "
        f"docs={total_docs} chunks_updated={updated_chunks} elapsed_sec={elapsed:.1f}"
    )
    if args.dry_run:
        print("DRY_RUN enabled: no updates were written.")

    return 0


if __name__ == "__main__":
    raise SystemExit(main())

