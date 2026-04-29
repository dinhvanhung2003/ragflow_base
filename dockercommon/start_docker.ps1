$ErrorActionPreference = "Stop"

Write-Host "Creating shared docker network if it doesn't exist..."
docker network inspect ragflow-shared-network >$null 2>&1
if ($LASTEXITCODE -ne 0) {
    docker network create ragflow-shared-network
}

Write-Host ""
Write-Host "Starting shared infrastructure (MySQL, Redis, MinIO, ES, TEI)..."
Push-Location "shared-infra"
docker-compose up -d
Pop-Location

Write-Host ""
Write-Host "Starting Ingest Services (API & Executor)..."
Push-Location "ingest"
docker-compose up -d --build
Pop-Location

Write-Host ""
Write-Host "Starting Retrieval Service (API)..."
Push-Location "retrieval"
docker-compose up -d --build
Pop-Location

Write-Host ""
Write-Host "All services started!"
Write-Host "Run 'docker ps' to verify."
