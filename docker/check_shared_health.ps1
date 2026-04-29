# ============================================================================
# CHECK SHARED SERVICES HEALTH
# ============================================================================
# This script checks the health status of all shared services
# Usage: .\check_shared_health.ps1 [-Verbose]
# ============================================================================

param(
    [switch]$Verbose = $false
)

Write-Host "========================================" -ForegroundColor Cyan
Write-Host "Checking Shared Services Health" -ForegroundColor Cyan
Write-Host "========================================" -ForegroundColor Cyan
Write-Host ""

$DockerDir = Split-Path -Parent $MyInvocation.MyCommand.Path
if (-not (Test-Path $DockerDir)) {
    Write-Host "Error: docker directory not found" -ForegroundColor Red
    exit 1
}

Push-Location $DockerDir

try {
    Write-Host "Container Status:" -ForegroundColor Cyan
    docker compose -f docker-compose-shared.yml ps
    Write-Host ""
    
    # Check specific services
    $Services = @("mysql", "redis", "minio")
    
    Write-Host "Service Connectivity Checks:" -ForegroundColor Cyan
    
    foreach ($Service in $Services) {
        Write-Host ""
        Write-Host "Checking $Service..." -ForegroundColor Yellow
        
        $Container = docker compose -f docker-compose-shared.yml ps $Service --quiet
        if ($Container) {
            $Status = docker inspect -f '{{.State.Status}}' $Container 2>$null
            if ($Status -eq "running") {
                Write-Host "✓ $Service is running" -ForegroundColor Green
                
                if ($Verbose) {
                    switch ($Service) {
                        "mysql" {
                            $Result = docker compose -f docker-compose-shared.yml exec mysql mysqladmin ping -uroot -pinfini_rag_flow 2>&1
                            if ($Result -like "*mysqld is alive*") {
                                Write-Host "  - MySQL responds to ping" -ForegroundColor Green
                            } else {
                                Write-Host "  - Warning: MySQL not responding to ping" -ForegroundColor Yellow
                            }
                        }
                        "redis" {
                            $Result = docker compose -f docker-compose-shared.yml exec redis redis-cli -a infini_rag_flow ping 2>&1
                            if ($Result -like "*PONG*") {
                                Write-Host "  - Redis responds to ping" -ForegroundColor Green
                            } else {
                                Write-Host "  - Warning: Redis not responding to ping" -ForegroundColor Yellow
                            }
                        }
                        "minio" {
                            $Result = curl -s -f http://localhost:9000/minio/health/live 2>&1
                            if ($?) {
                                Write-Host "  - MinIO is healthy" -ForegroundColor Green
                            } else {
                                Write-Host "  - Warning: MinIO health check failed" -ForegroundColor Yellow
                            }
                        }
                    }
                }
            } else {
                Write-Host "✗ $Service is $Status" -ForegroundColor Red
            }
        } else {
            Write-Host "✗ $Service container not found" -ForegroundColor Red
        }
    }
    
    Write-Host ""
    Write-Host "Connection String Examples:" -ForegroundColor Cyan
    Write-Host ""
    Write-Host "MySQL:" -ForegroundColor Yellow
    Write-Host "  mysql://root:infini_rag_flow@localhost:5455/rag_flow" -ForegroundColor Gray
    Write-Host ""
    Write-Host "Redis:" -ForegroundColor Yellow
    Write-Host "  redis://:infini_rag_flow@localhost:6379" -ForegroundColor Gray
    Write-Host ""
    Write-Host "MinIO:" -ForegroundColor Yellow
    Write-Host "  http://localhost:9000 (access key: rag_flow, secret: infini_rag_flow)" -ForegroundColor Gray
    
} finally {
    Pop-Location
}
