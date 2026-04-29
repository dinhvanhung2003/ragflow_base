# Quick Start: Shared Services

Hướng dẫn nhanh để khởi động các dịch vụ chung (MySQL, Redis, MinIO, Elasticsearch).

## 1. Khởi Động (Windows PowerShell)

```powershell
cd docker
.\start_shared.ps1
```

**Hoặc với tùy chọn cụ thể:**

```powershell
# Với Elasticsearch (mặc định)
.\start_shared.ps1

# Với Infinity thay vì Elasticsearch
.\start_shared.ps1 -DocEngine infinity

# Với OpenSearch
.\start_shared.ps1 -DocEngine opensearch

# Kích hoạt Kibana (monitoring)
.\start_shared.ps1 -EnableKibana

# Kích hoạt GPU embeddings
.\start_shared.ps1 -EnableTeiGpu

# Kết hợp nhiều tùy chọn
.\start_shared.ps1 -DocEngine infinity -EnableKibana -EnableTeiGpu
```

## 2. Kiểm Tra Trạng Thái

```powershell
# Xem danh sách container
.\check_shared_health.ps1

# Kiểm tra chi tiết kết nối
.\check_shared_health.ps1 -Verbose
```

## 3. Kết Nối Services

Sao chép environment variables vào `ingest` và `retrieval` service:

```bash
SHARED_SERVICES_HOST=localhost
MYSQL_HOST=localhost
MYSQL_PORT=5455
REDIS_HOST=localhost
REDIS_PORT=6379
MINIO_HOST=localhost
MINIO_PORT=9000
ES_HOST=localhost
ES_PORT=1200
```

## 4. Dừng Services

```powershell
# Dừng nhưng giữ data
.\stop_shared.ps1

# Dừng và xóa data
.\stop_shared.ps1 -RemoveVolumes
```

## 5. Web UIs

- **MinIO Console**: http://localhost:9001
  - Access Key: rag_flow
  - Secret: infini_rag_flow

- **Kibana** (nếu bật): http://localhost:6601
  - Username: elastic
  - Password: infini_rag_flow

- **Elasticsearch**: http://localhost:1200
  - Username: elastic
  - Password: infini_rag_flow

## Default Credentials

| Service | Host | Port | User | Password |
|---------|------|------|------|----------|
| MySQL | localhost | 5455 | root | infini_rag_flow |
| Redis | localhost | 6379 | - | infini_rag_flow |
| MinIO | localhost | 9000 | rag_flow | infini_rag_flow |
| Elasticsearch | localhost | 1200 | elastic | infini_rag_flow |

## Troubleshooting

### Port Already in Use

```powershell
# Tìm process sử dụng port
Get-NetTCPConnection -LocalPort 5455

# Kill process (ví dụ PID 1234)
Stop-Process -Id 1234 -Force
```

### Services Not Starting

```powershell
# Kiểm tra Docker running
docker ps

# Xem logs
docker compose -f docker-compose-shared.yml logs mysql

# Rebuild images
docker compose -f docker-compose-shared.yml down -v
docker compose -f docker-compose-shared.yml up -d
```

### Cannot Connect to Services

1. Chắc chắn `.env.shared` và `docker/.env` đã có biến cấu hình
2. Chạy `.\check_shared_health.ps1 -Verbose` để chẩn đoán
3. Kiểm tra firewall không chặn ports

## Environment File (.env.shared)

File này đã được tạo tại `docker/.env.shared` với các cấu hình mặc định.
Chỉnh sửa nếu cần thay đổi ports hoặc passwords.

```bash
# Thay đổi engine
DOC_ENGINE=elasticsearch  # hoặc infinity, opensearch

# Thay đổi profiles
COMPOSE_PROFILES=elasticsearch,tei-cpu,kibana

# Thay đổi memory limit
MEM_LIMIT=16073741824  # 16GB thay vì 8GB
```

## Next Steps

1. ✅ Khởi động shared services: `.\start_shared.ps1`
2. ✅ Kiểm tra trạng thái: `.\check_shared_health.ps1`
3. → Đi tới `SPLIT_SERVICES_SETUP.md` để cấu hình ingest/retrieval services
4. → Chạy ingest service
5. → Chạy retrieval service

## Xem Thêm

- [SPLIT_SERVICES_SETUP.md](./SPLIT_SERVICES_SETUP.md) - Hướng dẫn chi tiết
- [docker-compose-shared.yml](./docker-compose-shared.yml) - Cấu hình services
- [.env.shared](./docker/.env.shared) - Environment variables
