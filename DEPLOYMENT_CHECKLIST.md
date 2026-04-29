# RAGFlow Split Services - Deployment Checklist

## ✅ Pre-Deployment Setup

### Repository Chính (d:\Work\ragfl\ragflow)

- [ ] **Chuẩn Bị Shared Services Files**
  - [x] `docker/docker-compose-shared.yml` - Created
  - [x] `docker/.env.shared` - Created
  - [x] `docker/start_shared.ps1` - Created
  - [x] `docker/stop_shared.ps1` - Created
  - [x] `docker/check_shared_health.ps1` - Created
  - [x] `SPLIT_SERVICES_SETUP.md` - Created
  - [x] `docker/QUICKSTART_SHARED.md` - Created

- [ ] **Khởi Động Shared Services**
  ```powershell
  cd docker
  .\start_shared.ps1
  ```

- [ ] **Kiểm Tra Shared Services**
  ```powershell
  .\check_shared_health.ps1 -Verbose
  ```

- [ ] **Ghi Lại Thông Tin Kết Nối**
  - MySQL: localhost:5455
  - Redis: localhost:6379
  - MinIO: localhost:9000
  - Elasticsearch: localhost:1200

---

## ✅ Ingest Service Repository Setup

### Chuẩn Bị Files

- [ ] Copy template files từ main repository:
  ```bash
  cp [main-repo]/docker/.env.service-config.template .env
  cp [main-repo]/docker/docker-compose.service.template.yml docker-compose.ingest.yml
  ```

- [ ] Chỉnh sửa `.env`:
  ```bash
  # Cập nhật SHARED_SERVICES_HOST
  SHARED_SERVICES_HOST=localhost
  
  # Kiểm tra các ports
  MYSQL_PORT=5455
  REDIS_PORT=6379
  MINIO_PORT=9000
  ES_PORT=1200
  
  # Service-specific
  INGEST_SERVICE_PORT=9383
  INGEST_WORKERS=2
  ```

### Python Development Mode

- [ ] Install dependencies:
  ```bash
  uv sync --python 3.12 --all-extras
  uv run download_deps.py
  ```

- [ ] Start service:
  ```bash
  source .venv/bin/activate
  export PYTHONPATH=$(pwd)
  ./start_ingest.ps1
  ```

- [ ] Verify running:
  ```bash
  curl http://localhost:9383/health
  ```

### Docker Mode

- [ ] Build image:
  ```bash
  docker build -t ragflow-ingest:latest .
  ```

- [ ] Start with docker-compose:
  ```bash
  docker compose -f docker-compose.ingest.yml up -d
  ```

- [ ] Verify running:
  ```bash
  docker compose -f docker-compose.ingest.yml ps
  docker compose -f docker-compose.ingest.yml logs ingest
  ```

---

## ✅ Retrieval Service Repository Setup

### Chuẩn Bị Files

- [ ] Copy template files:
  ```bash
  cp [main-repo]/docker/.env.service-config.template .env
  cp [main-repo]/docker/docker-compose.service.template.yml docker-compose.retrieval.yml
  ```

- [ ] Chỉnh sửa `.env`:
  ```bash
  SHARED_SERVICES_HOST=localhost
  
  MYSQL_PORT=5455
  REDIS_PORT=6379
  MINIO_PORT=9000
  ES_PORT=1200
  
  RETRIEVAL_SERVICE_PORT=9380
  ```

### Python Development Mode

- [ ] Install dependencies:
  ```bash
  uv sync --python 3.12 --all-extras
  uv run download_deps.py
  ```

- [ ] Start service:
  ```bash
  source .venv/bin/activate
  export PYTHONPATH=$(pwd)
  ./start_retrieval.ps1
  ```

- [ ] Verify running:
  ```bash
  curl http://localhost:9380/health
  ```

### Docker Mode

- [ ] Build image:
  ```bash
  docker build -t ragflow-retrieval:latest .
  ```

- [ ] Start with docker-compose:
  ```bash
  docker compose -f docker-compose.retrieval.yml up -d
  ```

- [ ] Verify running:
  ```bash
  docker compose -f docker-compose.retrieval.yml ps
  docker compose -f docker-compose.retrieval.yml logs retrieval
  ```

---

## ✅ Integration Testing

### Connection Tests

- [ ] **MySQL Connection**
  ```bash
  mysql -h localhost -P 5455 -u root -p infini_rag_flow -e "SELECT 1"
  ```

- [ ] **Redis Connection**
  ```bash
  redis-cli -h localhost -p 6379 -a infini_rag_flow ping
  ```

- [ ] **MinIO Connection**
  ```bash
  curl -f http://localhost:9000/minio/health/live
  ```

- [ ] **Elasticsearch Connection**
  ```bash
  curl -u elastic:infini_rag_flow http://localhost:1200/_cluster/health
  ```

### Service Integration Tests

- [ ] **Ingest Service Can Access Shared Services**
  ```bash
  # Check logs for connection success
  docker compose -f docker-compose.ingest.yml logs ingest | grep -i "connected"
  ```

- [ ] **Retrieval Service Can Access Shared Services**
  ```bash
  docker compose -f docker-compose.retrieval.yml logs retrieval | grep -i "connected"
  ```

- [ ] **Cross-Service Communication**
  - Upload document via Ingest API
  - Verify document indexed in Elasticsearch
  - Query via Retrieval API

---

## ✅ Health Checks

### Shared Services Health

```powershell
cd [main-repo]/docker
.\check_shared_health.ps1 -Verbose
```

**Expected Output:**
- ✓ MySQL is running
- ✓ Redis is running
- ✓ MinIO is running
- ✓ Elasticsearch is running

### Application Health

```bash
# Ingest Service
curl http://localhost:9383/health

# Retrieval Service  
curl http://localhost:9380/health
```

**Expected Response:**
```json
{"status": "healthy", "timestamp": "..."}
```

---

## ✅ Production Deployment Checklist

### Security

- [ ] **Change Default Passwords**
  ```bash
  openssl rand -hex 32  # Generate random password
  ```
  Update in `.env.shared`:
  - MYSQL_PASSWORD
  - REDIS_PASSWORD
  - ELASTIC_PASSWORD
  - MINIO_PASSWORD

- [ ] **Enable SSL/TLS**
  - [ ] Elasticsearch with SSL
  - [ ] MinIO with SSL
  - [ ] MySQL with SSL

- [ ] **Configure Firewall**
  - [ ] Only expose necessary ports
  - [ ] Restrict access to shared services
  - [ ] Use VPN/Bastion for remote access

- [ ] **Setup Authentication**
  - [ ] Enable Elasticsearch security
  - [ ] Configure Redis ACL
  - [ ] Setup MinIO access policies

### Monitoring & Logging

- [ ] **Enable Kibana**
  ```bash
  .\start_shared.ps1 -EnableKibana
  ```

- [ ] **Configure Logging**
  - [ ] Centralized log aggregation
  - [ ] Log retention policies
  - [ ] Alert thresholds

- [ ] **Setup Metrics Collection**
  - [ ] Prometheus integration
  - [ ] Grafana dashboards
  - [ ] Performance monitoring

### Backup & Recovery

- [ ] **Backup Strategy**
  - [ ] Daily MySQL backups
  - [ ] Daily MinIO backups
  - [ ] Off-site backup storage

- [ ] **Test Recovery**
  - [ ] Restore from backup
  - [ ] Verify data integrity
  - [ ] Document recovery procedures

### Performance Tuning

- [ ] **Adjust Resource Limits**
  ```bash
  # In .env.shared
  MEM_LIMIT=16073741824  # Adjust to available memory
  ```

- [ ] **Optimize Database**
  - [ ] MySQL indexes
  - [ ] Connection pooling
  - [ ] Query optimization

- [ ] **Scale Services**
  - [ ] Add more Ingest workers
  - [ ] Adjust batch sizes
  - [ ] Monitor resource usage

---

## ✅ Troubleshooting Guide

### Issue: Services Won't Start

```bash
# 1. Check Docker
docker ps

# 2. Check logs
docker compose -f docker-compose-shared.yml logs

# 3. Check ports
netstat -ano | grep 5455

# 4. Check resources
docker stats
```

### Issue: Connection Refused

```bash
# 1. Verify services running
.\check_shared_health.ps1 -Verbose

# 2. Check environment variables
printenv | grep MYSQL_HOST

# 3. Test connectivity
ping localhost
telnet localhost 5455
```

### Issue: Out of Memory

```bash
# 1. Check memory usage
docker stats

# 2. Increase MEM_LIMIT in .env.shared
MEM_LIMIT=32073741824  # 32GB

# 3. Restart services
docker compose -f docker-compose-shared.yml restart
```

### Issue: Slow Performance

```bash
# 1. Monitor resource usage
docker stats

# 2. Check database performance
mysql -h localhost -P 5455 -u root -p infini_rag_flow
  > SHOW STATUS LIKE 'Threads_connected';
  > SHOW PROCESSLIST;

# 3. Adjust batch sizes
DOC_BULK_SIZE=8
EMBEDDING_BATCH_SIZE=32
```

---

## ✅ Maintenance Schedule

### Daily
- [ ] Monitor service health
- [ ] Check error logs
- [ ] Verify backups completed

### Weekly
- [ ] Review performance metrics
- [ ] Analyze resource usage
- [ ] Test critical functionalities

### Monthly
- [ ] Full system backup verification
- [ ] Security patches
- [ ] Capacity planning review

### Quarterly
- [ ] Disaster recovery drill
- [ ] Performance optimization review
- [ ] Documentation update

---

## ✅ Documentation Updates

- [ ] README updated with new architecture
- [ ] Installation guide updated
- [ ] API documentation updated
- [ ] Deployment guide created
- [ ] Troubleshooting guide created

---

## Contact & Support

For issues or questions:
1. Check [SPLIT_SERVICES_SETUP.md](SPLIT_SERVICES_SETUP.md)
2. Check [docker/QUICKSTART_SHARED.md](docker/QUICKSTART_SHARED.md)
3. Review service logs
4. Check GitHub issues

---

## Deployment Status

| Component | Status | Date | Notes |
|-----------|--------|------|-------|
| Shared Services Files | ✅ Done | 2026-04-28 | docker-compose-shared.yml created |
| Scripts | ✅ Done | 2026-04-28 | start/stop/check scripts created |
| Documentation | ✅ Done | 2026-04-28 | Setup guides created |
| Ingest Service | ⏳ Pending | - | Awaiting service repo |
| Retrieval Service | ⏳ Pending | - | Awaiting service repo |
| Integration Testing | ⏳ Pending | - | Awaiting services running |
| Production Deploy | ⏳ Pending | - | Awaiting final setup |

---

**Last Updated**: 2026-04-28
**Version**: 1.0
