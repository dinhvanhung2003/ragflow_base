# Ingest/Retrieval Service Split Checklist

This checklist verifies a split deployment where ingestion and retrieval are two services sharing the same MySQL, Redis, object storage, and chunk query DB (Elasticsearch/Infinity/OpenSearch/OceanBase).

## 1. Start services

- Start dependent infrastructure (MySQL, Redis, doc engine, object storage).
- Start ingestion service:
  - `bash docker/launch_ingest_service.sh`
- Start retrieval service:
  - `bash docker/launch_retrieval_service.sh`

Expected:
- Ingestion service logs contain both `task_executor.py` and `ragflow_server.py` startup.
- Retrieval service logs contain `ragflow_server.py` only.

## 2. Verify source-based responsibility split

- On ingestion service:
  - `POST /api/v1/datasets/<dataset_id>/chunks` should succeed.
- On retrieval service:
  - `POST /api/v1/retrieval` should succeed.

Expected:
- Ingestion service should run with task executors enabled.
- Retrieval service should run with task executors disabled.

## 3. End-to-end ingest then retrieve

- Create or upload a document to a dataset via ingestion service.
- Trigger parsing via ingestion service:
  - `POST /api/v1/datasets/<dataset_id>/chunks`
- Poll document status until parse is `DONE`.
- Query via retrieval service:
  - `POST /api/v1/retrieval` with `dataset_ids` and `question`.

Expected:
- Retrieval returns chunk list with non-empty `content`.
- Returned chunks correspond to newly ingested document(s).

## 4. Negative-path checks

- Stop ingestion task executors and re-run parse request.
- Confirm tasks stay queued and no new chunks are written until ingestion workers are restored.
- Retrieval service remains query-capable for already indexed chunks.

## 5. Observability checks

- Keep ingestion and retrieval logs in separate streams/files.
- Confirm ingestion logs contain parse/task progress.
- Confirm retrieval logs contain request/retrieval latency and result counts.

## 6. Optional hardening

- Restrict ingress rules at gateway level so ingest and retrieval traffic are routed to dedicated service endpoints.
- Add network policies to block cross-calls between service environments.
