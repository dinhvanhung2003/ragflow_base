from __future__ import annotations

import argparse
import json
import os
import time
from pathlib import Path
from typing import Any
from urllib.error import HTTPError, URLError
from urllib.request import Request, urlopen

import pymysql


def _load_simple_env_file(path: Path) -> dict[str, str]:
    if not path.exists():
        return {}
    env: dict[str, str] = {}
    for raw_line in path.read_text(encoding="utf-8", errors="ignore").splitlines():
        line = raw_line.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        key, value = line.split("=", 1)
        env[key.strip()] = value.strip()
    return env


def _post_json(url: str, token: str, payload: dict[str, Any], timeout_sec: int) -> dict[str, Any]:
    body = json.dumps(payload, ensure_ascii=False).encode("utf-8")
    req = Request(
        url,
        data=body,
        method="POST",
        headers={
            "Content-Type": "application/json",
            "Authorization": f"Bearer {token}",
        },
    )
    try:
        with urlopen(req, timeout=timeout_sec) as resp:
            data = resp.read()
    except HTTPError as exc:
        msg = exc.read().decode("utf-8", errors="replace") if exc.fp else str(exc)
        raise RuntimeError(f"HTTP {exc.code} {exc.reason}: {msg}") from exc
    except URLError as exc:
        raise RuntimeError(f"Request failed: {exc}") from exc

    try:
        return json.loads(data.decode("utf-8", errors="replace"))
    except Exception as exc:
        raise RuntimeError(f"Invalid JSON response: {data[:200]!r}") from exc


def _chunked(seq: list[str], size: int):
    for i in range(0, len(seq), size):
        yield i, seq[i : i + size]


def main() -> int:
    parser = argparse.ArgumentParser(description="Enqueue chunking for all documents in a RAGFlow dataset.")
    parser.add_argument("--dataset-name", default="law", help="Dataset name in RAGFlow (default: law).")
    parser.add_argument("--base-url", default="http://127.0.0.1:9380", help="RAGFlow API base URL.")
    parser.add_argument("--mysql-host", default="127.0.0.1")
    parser.add_argument("--mysql-port", type=int, default=5455)
    parser.add_argument("--mysql-user", default="root")
    parser.add_argument("--mysql-password", default=os.getenv("MYSQL_PASSWORD", "infini_rag_flow"))
    parser.add_argument("--mysql-db", default="rag_flow")
    parser.add_argument("--batch-size", type=int, default=500)
    parser.add_argument("--timeout-sec", type=int, default=600, help="Per-request timeout for /v1/document/run.")
    parser.add_argument("--parser-id", default="laws", help="Parser/chunking method to set for this dataset.")
    parser.add_argument(
        "--embedding-id",
        default="",
        help="Embedding model id like 'thehosy/vi-roberta-base-qa-embedding@Builtin'.",
    )
    parser.add_argument("--skip-config", action="store_true", help="Do not update tenant/kb/doc config in MySQL.")
    parser.add_argument("--skip-doc-parser-update", action="store_true", help="Do not bulk update document.parser_id.")
    parser.add_argument("--dry-run", action="store_true", help="Show what would be done but do not enqueue.")
    parser.add_argument("--apply-kb", action="store_true", default=True, help="Apply KB parser_config when running.")
    parser.add_argument("--delete", action="store_true", default=False, help="Delete existing chunks before rerun.")
    parser.add_argument("--token", default="", help="API token (without 'Bearer '). If empty, read from api_token table.")

    args = parser.parse_args()

    if args.batch_size <= 0:
        raise SystemExit("--batch-size must be > 0")

    embedding_id = args.embedding_id.strip()
    if not embedding_id:
        docker_env = _load_simple_env_file(Path("docker") / ".env")
        tei_model = (docker_env.get("TEI_MODEL") or "").strip()
        if tei_model:
            embedding_id = f"{tei_model}@Builtin"

    if not embedding_id:
        raise SystemExit("Missing --embedding-id and TEI_MODEL not found in docker/.env")

    conn = pymysql.connect(
        host=args.mysql_host,
        port=args.mysql_port,
        user=args.mysql_user,
        password=args.mysql_password,
        database=args.mysql_db,
        charset="utf8mb4",
        autocommit=False,
    )

    try:
        with conn.cursor() as cur:
            cur.execute(
                "SELECT id, tenant_id, name, description, language, parser_id, embd_id "
                "FROM knowledgebase WHERE name=%s LIMIT 1",
                (args.dataset_name,),
            )
            row = cur.fetchone()
            if not row:
                raise SystemExit(f"Dataset not found: name={args.dataset_name!r}")

            kb_id, tenant_id, kb_name, kb_desc, kb_lang, kb_parser_id, kb_embd_id = row

            token = (args.token or "").strip()
            if not token:
                cur.execute(
                    "SELECT token FROM api_token WHERE tenant_id=%s LIMIT 1",
                    (tenant_id,),
                )
                token_row = cur.fetchone()
                if not token_row or not token_row[0]:
                    raise SystemExit("No api_token found for tenant. Provide --token.")
                token = token_row[0]

            cur.execute("SELECT COUNT(*) FROM document WHERE kb_id=%s", (kb_id,))
            total_docs = int(cur.fetchone()[0])

            cur.execute("SELECT COUNT(*) FROM document WHERE kb_id=%s AND chunk_num>0", (kb_id,))
            chunked_docs = int(cur.fetchone()[0])

            print(
                f"DATASET id={kb_id} tenant={tenant_id} name={kb_name} "
                f"docs={total_docs} chunked_docs={chunked_docs} "
                f"kb_parser={kb_parser_id} kb_embd={'SET' if kb_embd_id else 'EMPTY'}"
            )

            if not args.skip_config:
                cur.execute(
                    "UPDATE tenant SET embd_id=%s WHERE id=%s AND (embd_id IS NULL OR embd_id='')",
                    (embedding_id, tenant_id),
                )
                cur.execute(
                    "UPDATE knowledgebase SET embd_id=%s WHERE id=%s AND (embd_id IS NULL OR embd_id='')",
                    (embedding_id, kb_id),
                )
                cur.execute(
                    "UPDATE knowledgebase SET parser_id=%s WHERE id=%s",
                    (args.parser_id, kb_id),
                )
                if not args.skip_doc_parser_update:
                    if chunked_docs > 0:
                        raise SystemExit(
                            "Refuse to bulk update document.parser_id because some documents already have chunks. "
                            "Use --skip-doc-parser-update."
                        )
                    cur.execute(
                        "UPDATE document SET parser_id=%s WHERE kb_id=%s AND (chunk_num IS NULL OR chunk_num=0) "
                        "AND (token_num IS NULL OR token_num=0)",
                        (args.parser_id, kb_id),
                    )
                if args.dry_run:
                    conn.rollback()
                else:
                    conn.commit()

            cur.execute(
                "SELECT id FROM document WHERE kb_id=%s AND status='1' AND (chunk_num IS NULL OR chunk_num=0)",
                (kb_id,),
            )
            doc_ids = [r[0] for r in cur.fetchall()]

    finally:
        conn.close()

    if not doc_ids:
        print("No documents to enqueue (all already chunked?).")
        return 0

    print(f"TO_ENQUEUE docs={len(doc_ids)} embedding_id={embedding_id} parser_id={args.parser_id}")
    if args.dry_run:
        print("DRY_RUN: stop before enqueue.")
        return 0

    run_url = args.base_url.rstrip("/") + "/v1/document/run"
    started = time.time()
    for start_idx, batch in _chunked(doc_ids, args.batch_size):
        payload = {
            "doc_ids": batch,
            "run": 1,
            "delete": bool(args.delete),
            "apply_kb": bool(args.apply_kb),
        }
        resp = _post_json(run_url, token, payload, timeout_sec=args.timeout_sec)
        if int(resp.get("code", -1)) != 0:
            raise SystemExit(f"Run failed at {start_idx}: {resp}")
        done = min(start_idx + len(batch), len(doc_ids))
        elapsed = time.time() - started
        rate = done / elapsed if elapsed > 0 else 0.0
        print(f"ENQUEUED {done}/{len(doc_ids)} rate={rate:.2f} docs/s")

    print("DONE enqueue requests. Chunking will continue in background.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

