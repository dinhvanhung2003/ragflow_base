# Setup RAGFlow On A New Machine

Muc tieu: chay duoc RAGFlow local on dinh, co embedding local nhe, khong bi crash Elasticsearch, khong bi mat session sau moi lan restart.

## 1. Cai dat truoc

- Cai `Docker Desktop`
- Cap cho Docker it nhat `8 GB RAM`
- Clone repo:

```powershell
git clone https://github.com/infiniflow/ragflow.git
cd ragflow
```

## 2. Sua file `docker/.env`

Mo [docker/.env](d:/Work/ragfl/ragflow/docker/.env) va dam bao cac dong sau:

```env
COMPOSE_PROFILES=${DOC_ENGINE},${DEVICE},tei-cpu
TEI_MODEL=BAAI/bge-small-en-v1.5
ES_JAVA_OPTS=-Xms512m -Xmx512m
RAGFLOW_SECRET_KEY=<random-64-hex>
# Neu muon co chat model mac dinh ngay sau khi boot
OPENAI_API_KEY=<your-openai-api-key>
GEMINI_API_KEY=<your-gemini-api-key>
```

Ghi chu:

- `tei-cpu`: bat embedding local
- `BAAI/bge-small-en-v1.5`: nhe hon model mac dinh, hop may local
- `ES_JAVA_OPTS`: tranh `es01` bi `exit 137`
- `RAGFLOW_SECRET_KEY`: restart container van giu duoc session

## 3. Sua file `docker/docker-compose-base.yml`

Trong service `es01`, them dong nay vao `environment`:

```yml
- ES_JAVA_OPTS=${ES_JAVA_OPTS}
```

## 4. Kiem tra file `docker/service_conf.yaml.template`

Mo [docker/service_conf.yaml.template](d:/Work/ragfl/ragflow/docker/service_conf.yaml.template) va dam bao phan default model giong nhu sau:

```yml
user_default_llm:
  default_models:
    chat_model:
      name: 'gpt-4o-mini'
      factory: 'OpenAI'
      api_key: '${OPENAI_API_KEY}'
      base_url: 'https://api.openai.com/v1'
    embedding_model:
      name: '${TEI_MODEL:-Qwen/Qwen3-Embedding-0.6B}'
      factory: 'Builtin'
      api_key: 'xxx'
      base_url: 'http://${TEI_HOST}:80'
```

Ghi chu:

- `chat_model` giup `Chat` / `Search` co LLM mac dinh ngay sau khi boot
- `Builtin` la provider co san trong RAGFlow
- embedding thuc te se chay local qua container `tei-cpu`
- Cau hinh nay duoc seed cho user moi hoac lan khoi tao DB dau tien
- Neu da co user/DB cu, model co the khong tu backfill; khi do can chon LLM 1 lan trong UI, hoac bootstrap lai DB

Neu khong dung OpenAI, thay 4 truong cua `chat_model`:

- `factory`
- `name`
- `api_key`
- `base_url`

Vi du neu dung Gemini qua `OpenAI-API-Compatible`:

```yml
user_default_llm:
  default_models:
    chat_model:
      name: 'gemini-2.5-flash'
      factory: 'OpenAI-API-Compatible'
      api_key: '${GEMINI_API_KEY}'
      base_url: 'https://generativelanguage.googleapis.com/v1beta/openai/'
    embedding_model:
      name: '${TEI_MODEL:-Qwen/Qwen3-Embedding-0.6B}'
      factory: 'Builtin'
      api_key: 'xxx'
      base_url: 'http://${TEI_HOST}:80'
```

Ghi chu them:

- Trong build local nay, Gemini on dinh hon khi di qua `OpenAI-API-Compatible` thay vi card `Gemini` truc tiep
- Neu dung Gemini cho chat, van nen giu embedding local `Builtin` nhu tren

## 5. Start stack

```powershell
docker compose -f docker/docker-compose.yml up -d
```

## 6. Kiem tra da len chua

```powershell
docker ps
```

Can thay toi thieu:

- `docker-ragflow-cpu-1`
- `docker-mysql-1`
- `docker-redis-1`
- `docker-minio-1`
- `docker-tei-cpu-1`
- `docker-es01-1`

Va `docker-es01-1` nen la `healthy`.

Test nhanh:

```powershell
start http://127.0.0.1/
```

Neu web mo duoc va vao trang dang nhap, stack da len.

## 7. Neu Elasticsearch loi

Neu thay loi:

```text
Connection error caused by: NewConnectionError(HTTPConnection(host='es01', port=9200): Failed to establish a new connection)
```

hoac container `docker-es01-1` bi restart lien tuc:

- kiem tra lai `ES_JAVA_OPTS=-Xms512m -Xmx512m`
- dam bao Docker duoc cap du RAM
- recreate rieng `es01`:

```powershell
docker compose -f docker/docker-compose.yml up -d es01 --force-recreate
docker restart docker-ragflow-cpu-1
```

## 8. Embedding dang dung la gi

Voi setup nay, embedding model la:

```text
BAAI/bge-small-en-v1.5@Builtin
```

Nghia la:

- `Builtin` la provider cua RAGFlow
- model thuc te duoc tai va chay local qua `tei-cpu`
- khong can API key embedding cloud rieng

## 9. Neu can giong y chang may hien tai

May hien tai con co mot so patch local de:

- sua loi `Search` app
- cai thien retrieval cho PDF OCR tieng Viet

Neu muon copy y chang hanh vi hien tai, can giu them cac file da sua:

- [api/apps/search_app.py](d:/Work/ragfl/ragflow/api/apps/search_app.py)
- [api/db/services/search_service.py](d:/Work/ragfl/ragflow/api/db/services/search_service.py)
- [api/apps/chunk_app.py](d:/Work/ragfl/ragflow/api/apps/chunk_app.py)
- [api/db/services/dialog_service.py](d:/Work/ragfl/ragflow/api/db/services/dialog_service.py)
- [rag/prompts/generator.py](d:/Work/ragfl/ragflow/rag/prompts/generator.py)

## 10. Lenh dung stack

```powershell
docker compose -f docker/docker-compose.yml down
```
