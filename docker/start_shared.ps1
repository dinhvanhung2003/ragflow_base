# ============================================================================
# START SHARED SERVICES
# ============================================================================
# This script starts all shared infrastructure services (MySQL, Redis, MinIO, etc.)
# Usage: .\start_shared.ps1
# ============================================================================

param(
    [string]$DocEngine = "elasticsearch",
    [switch]$EnableKibana = $false,
    [switch]$EnableTeiGpu = $false
)

Write-Host "========================================" -ForegroundColor Green
Write-Host "Starting RAGFlow Shared Services" -ForegroundColor Green
Write-Host "========================================" -ForegroundColor Green
Write-Host ""

$DockerDir = Split-Path -Parent $MyInvocation.MyCommand.Path
if (-not (Test-Path $DockerDir)) {
    Write-Host "Error: docker directory not found" -ForegroundColor Red
    exit 1
}

# Check if .env.shared exists
if (-not (Test-Path "$DockerDir\.env.shared")) {
    Write-Host "Warning: .env.shared not found, using default .env" -ForegroundColor Yellow
    $EnvFile = "$DockerDir\.env"
} else {
    $EnvFile = "$DockerDir\.env.shared"
}

# Build compose profiles
$Profiles = @($DocEngine)
if ($EnableKibana) {
    $Profiles += "kibana"
}
if ($EnableTeiGpu) {
    $Profiles += "tei-gpu"
} else {
    $Profiles += "tei-cpu"
}
$ProfilesString = $Profiles -join ","

Write-Host "Configuration:" -ForegroundColor Cyan
Write-Host "  - Document Engine: $DocEngine" -ForegroundColor Cyan
Write-Host "  - Enable Kibana: $EnableKibana" -ForegroundColor Cyan
Write-Host "  - Enable TEI GPU: $EnableTeiGpu" -ForegroundColor Cyan
Write-Host "  - Env File: $EnvFile" -ForegroundColor Cyan
Write-Host "  - Profiles: $ProfilesString" -ForegroundColor Cyan
Write-Host ""

# Set environment variable for profiles
$env:COMPOSE_PROFILES = $ProfilesString
$env:DOC_ENGINE = $DocEngine

Write-Host "Starting services..." -ForegroundColor Cyan
Push-Location $DockerDir

try {
    # Start services
    docker compose -f docker-compose-shared.yml --env-file $EnvFile up -d
    
    if ($LASTEXITCODE -eq 0) {
        Write-Host ""
        Write-Host "[OK] Services started successfully!" -ForegroundColor Green
        Write-Host ""
        Write-Host "Service Status:" -ForegroundColor Cyan
        docker compose -f docker-compose-shared.yml ps
        Write-Host ""
        Write-Host "Connection Details:" -ForegroundColor Cyan
        Write-Host "  - MySQL: localhost:5455" -ForegroundColor Cyan
        Write-Host "  - Redis: localhost:6379" -ForegroundColor Cyan
        Write-Host "  - MinIO API: http://localhost:9000" -ForegroundColor Cyan
        Write-Host "  - MinIO Console: http://localhost:9001" -ForegroundColor Cyan
        if ($DocEngine -eq "elasticsearch") {
            Write-Host "  - Elasticsearch: http://localhost:1200" -ForegroundColor Cyan
        } elseif ($DocEngine -eq "opensearch") {
            Write-Host "  - OpenSearch: http://localhost:1201" -ForegroundColor Cyan
        } elseif ($DocEngine -eq "infinity") {
            Write-Host "  - Infinity HTTP: http://localhost:23820" -ForegroundColor Cyan
            Write-Host "  - Infinity Thrift: localhost:23817" -ForegroundColor Cyan
        }
        if ($EnableKibana) {
            Write-Host "  - Kibana: http://localhost:6601" -ForegroundColor Cyan
        }
        Write-Host ""
    } else {
        Write-Host "[ERROR] Failed to start services" -ForegroundColor Red
        exit 1
    }
} finally {
    Pop-Location
}
