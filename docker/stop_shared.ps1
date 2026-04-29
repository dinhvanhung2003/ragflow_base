# ============================================================================
# STOP SHARED SERVICES
# ============================================================================
# This script stops all shared infrastructure services
# Usage: .\stop_shared.ps1 [-RemoveVolumes]
# ============================================================================

param(
    [switch]$RemoveVolumes = $false
)

Write-Host "========================================" -ForegroundColor Cyan
Write-Host "Stopping RAGFlow Shared Services" -ForegroundColor Cyan
Write-Host "========================================" -ForegroundColor Cyan
Write-Host ""

$DockerDir = Split-Path -Parent $MyInvocation.MyCommand.Path
if (-not (Test-Path $DockerDir)) {
    Write-Host "Error: docker directory not found" -ForegroundColor Red
    exit 1
}

Push-Location $DockerDir

try {
    if ($RemoveVolumes) {
        Write-Host "Stopping services and removing volumes..." -ForegroundColor Cyan
        docker compose -f docker-compose-shared.yml down -v
        Write-Host ""
        Write-Host "✓ Services stopped and volumes removed" -ForegroundColor Green
    } else {
        Write-Host "Stopping services (keeping data)..." -ForegroundColor Cyan
        docker compose -f docker-compose-shared.yml down
        Write-Host ""
        Write-Host "✓ Services stopped" -ForegroundColor Green
        Write-Host "Note: Data volumes are preserved. Use -RemoveVolumes to clean up data." -ForegroundColor Yellow
    }
    
    Write-Host ""
    Write-Host "Current services:" -ForegroundColor Cyan
    docker compose -f docker-compose-shared.yml ps
} finally {
    Pop-Location
}
