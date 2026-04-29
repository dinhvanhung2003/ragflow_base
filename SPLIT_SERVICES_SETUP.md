# RAGFlow Split Services Setup Guide

## Tổng Quan

RAGFlow đã được tách thành **2 service riêng biệt** chạy trong các repository riêng:
- **Ingest Service**: Xử lý tài liệu, chunking, embedding
- **Retrieval Service**: Xử lý tìm kiếm, truy vấn, LLM chat

Các service này chia sẻ các **dịch vụ cơ sở hạ tầng chung** (MySQL, Redis, MinIO, Elasticsearch/Infinity).

## Kiến Trúc

```
┌─────────────────────────────────────────────────────────┐
│        Shared Services (docker-compose-shared.yml)      │
│  ┌──────────┐  ┌────────┐  ┌────────┐  ┌──────────┐   │
│  │  MySQL   │  │ Redis  │  │ MinIO  │  │Elasticse│   │
│  │          │  │        │  │(S3)    │  │arch     │   │
│  └──────────┘  └────────┘  └────────┘  └──────────┘   │
└─────────────────────────────────────────────────────────┘
          ▲                          ▲
          │                          │
    ┌─────┴──────────────────────────┴──────┐
    │
    │
┌───┴────────────────┐         ┌───────────────────┐
│  Ingest Service    │         │ Retrieval Service │
│  (Port 9383)       │         │ (Port 9380)       │
│                    │         │                   │
│ - Task Executors   │         │ - Dialog/Chat API │
│ - API Server       │         │ - Search/Retrieval│
│ - Document Upload  │         │ - LLM Integration │
└────────────────────┘         └───────────────────┘
```

## Setup Step-by-Step

### 1. Chuẩn Bị Shared Services (Repository Chính)

Trong repository chính (d:\Work\ragfl\ragflow):

#### 1.1. Khởi động Shared Services

```powershell
cd docker

# Khởi động tất cả dịch vụ chung
.\start_shared.ps1

# Hoặc với tùy chọn cụ thể
.\start_shared.ps1 -DocEngine elasticsearch -EnableKibana

# Với GPU embedding service
.\start_shared.ps1 -EnableTeiGpu
```

#### 1.2. Kiểm tra Trạng Thái

```powershell
# Kiểm tra sức khỏe các service
.\check_shared_health.ps1

# Kiểm tra chi tiết
.\check_shared_health.ps1 -Verbose
```

#### 1.3. Dừng Shared Services

```powershell
# Dừng service nhưng giữ lại data
.\stop_shared.ps1

# Dừng service và xóa data (cảnh báo: sẽ mất dữ liệu!)
.\stop_shared.ps1 -RemoveVolumes
```

### 2. Cấu Hình Ingest Service

Trong repository Ingest Service:

#### 2.1. Copy File Cấu Hình

Từ repository chính, copy những file này sang Ingest repository:

```bash
# Từ ragflow/docker/
cp .env.service-config.template .env
cp docker-compose.service.template.yml docker-compose.ingest.yml
```

#### 2.2. Chỉnh Sửa .env

```bash
# Mở .env và cấu hình:

# Nếu shared services chạy trên cùng máy (localhost)
SHARED_SERVICES_HOST=localhost

# Hoặc nếu chạy trên máy khác
SHARED_SERVICES_HOST=192.168.1.100  # IP của máy chạy shared services

# Các port phải khớp với docker-compose-shared.yml
MYSQL_PORT=5455
REDIS_PORT=6379
MINIO_PORT=9000
ES_PORT=1200

# Cài đặt service-specific
INGEST_SERVICE_PORT=9383
INGEST_WORKERS=2  # Số task executor workers
```

#### 2.3. Khởi Động Ingest Service (Python Mode)

```bash
# 1. Chuẩn bị Python environment
uv sync --python 3.12 --all-extras
uv run download_deps.py

# 2. Khởi động service
source .venv/bin/activate
export PYTHONPATH=$(pwd)
./start_ingest.ps1
```

#### 2.4. Khởi Động Ingest Service (Docker Mode)

```bash
# Build image
docker build -t ragflow-ingest:latest .

# Chạy với docker-compose
docker compose -f docker-compose.ingest.yml up -d
```

### 3. Cấu Hình Retrieval Service

Quy trình tương tự như Ingest Service:

#### 3.1. Copy File Cấu Hình

```bash
cp .env.service-config.template .env
cp docker-compose.service.template.yml docker-compose.retrieval.yml
```

#### 3.2. Chỉnh Sửa .env

```bash
# Giống như Ingest, nhưng cập nhật port
SHARED_SERVICES_HOST=localhost
RETRIEVAL_SERVICE_PORT=9380
```

#### 3.3. Khởi Động Retrieval Service (Python Mode)

```bash
source .venv/bin/activate
export PYTHONPATH=$(pwd)
./start_retrieval.ps1
```

#### 3.4. Khởi Động Retrieval Service (Docker Mode)

```bash
docker build -t ragflow-retrieval:latest .
docker compose -f docker-compose.retrieval.yml up -d
```

## Environment Variables Chi Tiết

### Shared Services Connection

```env
# Host nơi shared services chạy
SHARED_SERVICES_HOST=localhost

# MySQL
MYSQL_HOST=localhost
MYSQL_PORT=5455
MYSQL_PASSWORD=infini_rag_flow
MYSQL_DBNAME=rag_flow

# Redis
REDIS_HOST=localhost
REDIS_PORT=6379
REDIS_PASSWORD=infini_rag_flow

# MinIO (Object Storage)
MINIO_HOST=localhost
MINIO_PORT=9000
MINIO_USER=rag_flow
MINIO_PASSWORD=infini_rag_flow

# Document Engine - chọn 1 trong 3: elasticsearch, opensearch, infinity
DOC_ENGINE=elasticsearch

# Elasticsearch
ES_HOST=localhost
ES_PORT=1200
ELASTIC_PASSWORD=infini_rag_flow

# Text Embeddings Inference (TEI)
TEI_HOST=localhost
TEI_PORT=6380
```

### Service-Specific Configuration

```env
# Ingest Service
INGEST_SERVICE_PORT=9383
INGEST_WORKERS=1

# Retrieval Service
RETRIEVAL_SERVICE_PORT=9380

# Tracing (optional)
RAGFLOW_TRACE_INGEST=0
RAGFLOW_TRACE_RETRIEVAL=0
```

## Connection String Examples

### MySQL
```
mysql://root:infini_rag_flow@localhost:5455/rag_flow
```

### Redis
```
redis://:infini_rag_flow@localhost:6379
```

### MinIO
```
Access Key: rag_flow
Secret: infini_rag_flow
Endpoint: http://localhost:9000
Console: http://localhost:9001
```

### Elasticsearch
```
http://localhost:1200
Username: elastic
Password: infini_rag_flow
```

## Troubleshooting

### Services Không Kết Nối Được

1. **Kiểm tra Shared Services Đang Chạy**
```powershell
.\check_shared_health.ps1 -Verbose
```

2. **Kiểm tra Network**
```powershell
# Ping shared services host
ping localhost

# Kiểm tra port
Test-NetConnection -ComputerName localhost -Port 5455
```

3. **Kiểm tra Environment Variables**
```bash
# Kiểm tra .env file đã được load
printenv | grep MYSQL_HOST

# Hoặc trong Python
import os
print(os.getenv('MYSQL_HOST'))
```

### Services Lỗi Connection

```bash
# Kiểm tra logs
docker compose -f docker-compose-shared.yml logs mysql
docker compose -f docker-compose-shared.yml logs redis

# Hoặc với ingest service
docker compose -f docker-compose.ingest.yml logs ingest
```

### Shared Services Port Conflict

Nếu port đã được sử dụng:
1. Tìm process sử dụng port: `netstat -ano | grep 5455`
2. Kill process hoặc thay đổi port trong `.env.shared`

## Docker Network Configuration

Nếu chạy tất cả trong Docker:

### Option 1: Shared Network (Recommended)

```bash
# Tạo network chung
docker network create ragflow-network

# Khởi động shared services với network
docker compose -f docker-compose-shared.yml -f docker-compose.shared.override.yml up -d

# Khởi động ingest service
docker compose -f docker-compose.ingest.yml -f docker-compose.ingest.override.yml up -d

# File docker-compose.shared.override.yml:
version: '3.9'
networks:
  ragflow:
    external: true
```

### Option 2: Host Network (Linux Only)

```bash
network_mode: "host"
```

## Advanced: Remote Shared Services

Nếu shared services chạy trên máy chủ khác:

### 1. Expose Services

```yaml
# docker-compose-shared.yml
services:
  mysql:
    ports:
      - "0.0.0.0:5455:3306"  # Expose to all interfaces
  redis:
    ports:
      - "0.0.0.0:6379:6379"
```

### 2. Configure Firewall

```bash
# Allow ports through firewall
sudo ufw allow 5455/tcp
sudo ufw allow 6379/tcp
sudo ufw allow 9000/tcp
sudo ufw allow 1200/tcp
```

### 3. Update Service .env

```env
SHARED_SERVICES_HOST=192.168.1.100  # IP của máy chạy shared services
MYSQL_HOST=192.168.1.100
REDIS_HOST=192.168.1.100
MINIO_HOST=192.168.1.100
ES_HOST=192.168.1.100
```

## Health Checks & Monitoring

### MySQL Health Check

```bash
mysql -h localhost -P 5455 -u root -p infini_rag_flow -e "SELECT 1"
```

### Redis Health Check

```bash
redis-cli -h localhost -p 6379 -a infini_rag_flow ping
```

### Elasticsearch Health Check

```bash
curl -u elastic:infini_rag_flow http://localhost:1200/_cluster/health
```

### MinIO Health Check

```bash
curl -f http://localhost:9000/minio/health/live
```

## Scaling & Performance

### Adjust Resources

```env
# In .env.shared
MEM_LIMIT=16073741824  # 16GB instead of 8GB

# MySQL Connections
MYSQL_MAX_CONNECTIONS=2000
```

### Scale Ingest Workers

```env
# In ingest service .env
INGEST_WORKERS=4  # Run 4 task executors
```

### Batch Configuration

```env
DOC_BULK_SIZE=8
EMBEDDING_BATCH_SIZE=32
```

## Backup & Recovery

### Backup Data

```bash
# Backup MySQL
docker compose -f docker-compose-shared.yml exec mysql mysqldump -u root -p infini_rag_flow rag_flow > backup.sql

# Backup MinIO data
docker compose -f docker-compose-shared.yml exec minio sh -c 'tar -czf /tmp/minio_backup.tar.gz /data'
docker cp <container-id>:/tmp/minio_backup.tar.gz ./
```

### Restore Data

```bash
# Restore MySQL
mysql -h localhost -P 5455 -u root -p infini_rag_flow < backup.sql

# Restore MinIO
# Extract to volume...
```

## Security Best Practices

⚠️ **PRODUCTION DEPLOYMENT**

1. **Change Default Passwords**
```bash
# Generate strong password
openssl rand -hex 32

# Update in .env.shared
MYSQL_PASSWORD=your_strong_password
REDIS_PASSWORD=your_strong_password
ELASTIC_PASSWORD=your_strong_password
MINIO_PASSWORD=your_strong_password
```

2. **Use Network Policies**
```bash
# Restrict access to shared services
# Only allow from ingest/retrieval service IPs
```

3. **Enable SSL/TLS**
```yaml
# Update docker-compose for SSL
environment:
  - xpack.security.http.ssl.enabled=true
  - xpack.security.http.ssl.keystore.path=/path/to/keystore
```

4. **Monitor & Logs**
```bash
# Enable audit logging
# Setup ELK stack for centralized logging
# Configure alerts for critical services
```

## Quick Reference

### Start Everything

```bash
# Terminal 1: Shared services
cd docker
.\start_shared.ps1

# Terminal 2: Ingest service
cd ingest-service
.\start_ingest.ps1

# Terminal 3: Retrieval service
cd retrieval-service
.\start_retrieval.ps1
```

### Check Status

```bash
# Shared services
docker compose -f docker-compose-shared.yml ps

# Ingest service
docker compose -f docker-compose.ingest.yml ps

# Retrieval service
docker compose -f docker-compose.retrieval.yml ps
```

### View Logs

```bash
# Shared services
docker compose -f docker-compose-shared.yml logs -f

# Specific service
docker compose -f docker-compose-shared.yml logs -f mysql
```

### Stop Everything

```bash
# Stop in order (reverse of startup)
docker compose -f docker-compose.retrieval.yml down
docker compose -f docker-compose.ingest.yml down
docker compose -f docker-compose-shared.yml down
```

## Support & References

- [RAGFlow Documentation](https://ragflow.io/docs)
- [Docker Compose Reference](https://docs.docker.com/compose/compose-file/)
- [MySQL Documentation](https://dev.mysql.com/doc/)
- [Redis Documentation](https://redis.io/documentation)
- [Elasticsearch Documentation](https://www.elastic.co/guide/index.html)
