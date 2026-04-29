param(
    [string]$OutRoot = "sources"
)

$ErrorActionPreference = "Stop"

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$outRootAbs = Join-Path $repoRoot $OutRoot
$ingestRoot = Join-Path $outRootAbs "ingest"
$retrievalRoot = Join-Path $outRootAbs "retrieval"

$includeDirs = @(
    "api",
    "agent",
    "common",
    "conf",
    "deepdoc",
    "memory",
    "rag"
)

$includeFiles = @(
    "pyproject.toml",
    "uv.lock",
    "LICENSE",
    "README.md",
    "9b5ad71b2ce5302211f9c61530b329a4922fc6a4"
)

function New-CleanDir {
    param([string]$Path)
    if (Test-Path $Path) {
        Remove-Item -Path $Path -Recurse -Force
    }
    New-Item -Path $Path -ItemType Directory | Out-Null
}

function Copy-IncludedItems {
    param([string]$TargetRoot)

    foreach ($dir in $includeDirs) {
        $src = Join-Path $repoRoot $dir
        $dst = Join-Path $TargetRoot $dir
        Copy-Item -Path $src -Destination $dst -Recurse -Force
    }

    foreach ($file in $includeFiles) {
        $src = Join-Path $repoRoot $file
        $dst = Join-Path $TargetRoot $file
        Copy-Item -Path $src -Destination $dst -Force
    }

    if (Test-Path (Join-Path $TargetRoot "api\api")) {
        Remove-Item -Path (Join-Path $TargetRoot "api\api") -Recurse -Force
    }
}

function Write-Readme {
    param(
        [string]$TargetRoot,
        [string]$Role,
        [int]$Port,
        [string]$RoleName
    )

    $content = @"
# $Role source

This folder is generated from the monorepo by tools/split_service_sources.ps1.
It contains source code and bundled local dependencies for the $Role service.

## Run

1. Start local dependencies (MySQL, Elasticsearch, MinIO, Redis):

./start_deps.ps1

2. Create env: uv sync --python 3.12 --frozen
3. Start service:

./start_$RoleName.ps1

One-command start:

./start_all.ps1

Optional: start with local TEI embedding service:

./start_deps.ps1 -WithTei

Health check:

./check_health.ps1

Stop dependencies:

./stop_deps.ps1

## Docker run

Build image:

docker build -t ragflow-$RoleName-local .

Run container:

docker run --rm -p ${Port}:${Port} ragflow-$RoleName-local
"@

    Set-Content -Path (Join-Path $TargetRoot "README_SPLIT.md") -Value $content -Encoding utf8
}

function Write-RoleStartScript {
    param(
        [string]$TargetRoot,
        [int]$Port,
        [string]$RoleName
    )

    if ($RoleName -eq "ingest") {
        $script = @'
param(
    [int]$Workers = 1
)

$ErrorActionPreference = "Stop"

$env:PYTHONPATH = (Get-Location).Path

$pythonExe = if (Test-Path ".\\.venv\\Scripts\\python.exe") { ".\\.venv\\Scripts\\python.exe" } else { "python" }
$hypercornExe = if (Test-Path ".\\.venv\\Scripts\\hypercorn.exe") { ".\\.venv\\Scripts\\hypercorn.exe" } else { "hypercorn" }

$taskExecutors = @()

for ($i = 0; $i -lt $Workers; $i++) {
    $proc = Start-Process -FilePath $pythonExe -ArgumentList @("rag/svr/task_executor.py", "$i") -PassThru -NoNewWindow
    $taskExecutors += $proc
    Write-Host "Started ingest task executor $i (PID=$($proc.Id))"
}

try {
    & $hypercornExe api.apps:app --bind 0.0.0.0:__PORT__
}
finally {
    foreach ($proc in $taskExecutors) {
        if (-not $proc.HasExited) {
            Stop-Process -Id $proc.Id -Force
        }
    }
}
'@
    } else {
        $script = @'
$ErrorActionPreference = "Stop"

$env:PYTHONPATH = (Get-Location).Path

if (Test-Path ".\\.venv\\Scripts\\hypercorn.exe") {
    .\\.venv\\Scripts\\hypercorn.exe api.apps:app --bind 0.0.0.0:__PORT__
} else {
    hypercorn api.apps:app --bind 0.0.0.0:__PORT__
}
'@
    }

    $script = $script.Replace("__PORT__", [string]$Port)

    Set-Content -Path (Join-Path $TargetRoot "start_$RoleName.ps1") -Value $script.TrimStart() -Encoding utf8
}

function Write-HealthCheckScript {
    param(
        [string]$TargetRoot,
        [int]$Port
    )

    $script = @'
param(
    [int]$TimeoutSeconds = 90,
    [int]$IntervalSeconds = 3
)

$ErrorActionPreference = "Stop"

$url = "http://127.0.0.1:__PORT__/v1/system/healthz"
$deadline = (Get-Date).AddSeconds($TimeoutSeconds)

while ((Get-Date) -lt $deadline) {
    try {
        $resp = Invoke-WebRequest -Uri $url -UseBasicParsing -TimeoutSec 5
        if ($resp.StatusCode -eq 200) {
            Write-Host "Service healthy at $url"
            exit 0
        }
    }
    catch {
    }

    Start-Sleep -Seconds $IntervalSeconds
}

Write-Error "Service is not healthy after $TimeoutSeconds seconds: $url"
exit 1
'@

    $script = $script.Replace("__PORT__", [string]$Port)
    Set-Content -Path (Join-Path $TargetRoot "check_health.ps1") -Value $script.TrimStart() -Encoding utf8
}

function Write-StartAllScript {
    param(
        [string]$TargetRoot,
        [string]$RoleName
    )

    if ($RoleName -eq "ingest") {
        $script = @'
param(
    [switch]$WithTei,
    [switch]$SkipEnvSync,
    [int]$Workers = 1
)

$ErrorActionPreference = "Stop"

if ($WithTei) {
    .\start_deps.ps1 -WithTei
}
else {
    .\start_deps.ps1
}

if (-not $SkipEnvSync) {
    uv sync --python 3.12 --frozen
}

.\start_ingest.ps1 -Workers $Workers
'@
    } else {
        $script = @'
param(
    [switch]$WithTei,
    [switch]$SkipEnvSync
)

$ErrorActionPreference = "Stop"

if ($WithTei) {
    .\start_deps.ps1 -WithTei
}
else {
    .\start_deps.ps1
}

if (-not $SkipEnvSync) {
    uv sync --python 3.12 --frozen
}

.\start_retrieval.ps1
'@
    }

    Set-Content -Path (Join-Path $TargetRoot "start_all.ps1") -Value $script.TrimStart() -Encoding utf8
}

function Write-DockerIgnore {
    param([string]$TargetRoot)

    $content = @"
*
!pyproject.toml
!uv.lock
!9b5ad71b2ce5302211f9c61530b329a4922fc6a4
!api/**
!agent/**
!common/**
!conf/**
!deepdoc/**
!memory/**
!rag/**
"@

    Set-Content -Path (Join-Path $TargetRoot ".dockerignore") -Value $content -Encoding ascii
}

function Write-ServiceDockerfile {
    param(
        [string]$TargetRoot,
        [int]$Port
    )

    $content = @"
FROM python:3.12-slim

ENV PYTHONDONTWRITEBYTECODE=1
ENV PYTHONUNBUFFERED=1
ENV PIP_NO_CACHE_DIR=1

WORKDIR /app

RUN apt-get update && apt-get install -y --no-install-recommends \
    ca-certificates \
    default-jre-headless \
    libgl1 \
    libglib2.0-0 \
    libglx-mesa0 \
    && rm -rf /var/lib/apt/lists/*

RUN pip install --no-cache-dir uv

COPY pyproject.toml uv.lock ./
RUN uv sync --python 3.12 --frozen

COPY 9b5ad71b2ce5302211f9c61530b329a4922fc6a4 ./9b5ad71b2ce5302211f9c61530b329a4922fc6a4
COPY api api
COPY agent agent
COPY common common
COPY conf conf
COPY deepdoc deepdoc
COPY memory memory
COPY rag rag

ENV PATH="/app/.venv/bin:__PATH__"
ENV PYTHONPATH=/app

EXPOSE $Port

CMD ["hypercorn", "api.apps:app", "--bind", "0.0.0.0:$Port"]
"@

    $content = $content.Replace("__PATH__", '$PATH')

    Set-Content -Path (Join-Path $TargetRoot "Dockerfile") -Value $content -Encoding ascii
}

function Write-DependencyCompose {
        param([string]$TargetRoot)

        $content = @"
services:
    es01:
        image: elasticsearch:8.11.3
        environment:
            - node.name=es01
            - ELASTIC_PASSWORD=infini_rag_flow
            - ES_JAVA_OPTS=-Xms512m -Xmx512m
            - bootstrap.memory_lock=false
            - discovery.type=single-node
            - xpack.security.enabled=true
            - xpack.security.http.ssl.enabled=false
            - xpack.security.transport.ssl.enabled=false
            - cluster.routing.allocation.disk.watermark.low=5gb
            - cluster.routing.allocation.disk.watermark.high=3gb
            - cluster.routing.allocation.disk.watermark.flood_stage=2gb
        ports:
            - "1200:9200"
        volumes:
            - esdata01:/usr/share/elasticsearch/data
        healthcheck:
            test: ["CMD-SHELL", "curl -u elastic:infini_rag_flow http://localhost:9200"]
            interval: 10s
            timeout: 10s
            retries: 120

    mysql:
        image: mysql:8.0.39
        environment:
            - MYSQL_ROOT_PASSWORD=infini_rag_flow
            - MYSQL_DATABASE=rag_flow
        command:
            --max_connections=1000
            --character-set-server=utf8mb4
            --collation-server=utf8mb4_unicode_ci
            --default-authentication-plugin=mysql_native_password
            --tls_version="TLSv1.2,TLSv1.3"
            --binlog_expire_logs_seconds=604800
        ports:
            - "5455:3306"
        volumes:
            - mysql_data:/var/lib/mysql
        healthcheck:
            test: ["CMD", "mysqladmin" ,"ping", "-uroot", "-pinfini_rag_flow"]
            interval: 10s
            timeout: 10s
            retries: 120

    minio:
        image: quay.io/minio/minio:RELEASE.2025-06-13T11-33-47Z
        command: ["server", "--console-address", ":9001", "/data"]
        environment:
            - MINIO_ROOT_USER=rag_flow
            - MINIO_ROOT_PASSWORD=infini_rag_flow
        ports:
            - "9000:9000"
            - "9001:9001"
        volumes:
            - minio_data:/data
        healthcheck:
            test: ["CMD", "curl", "-f", "http://localhost:9000/minio/health/live"]
            interval: 10s
            timeout: 10s
            retries: 120

    redis:
        image: valkey/valkey:8
        command: ["redis-server", "--requirepass", "infini_rag_flow", "--maxmemory", "128mb", "--maxmemory-policy", "allkeys-lru"]
        ports:
            - "6379:6379"
        volumes:
            - redis_data:/data
        healthcheck:
            test: ["CMD", "redis-cli", "-a", "infini_rag_flow", "ping"]
            interval: 10s
            timeout: 10s
            retries: 120

    tei-cpu:
        image: infiniflow/text-embeddings-inference:cpu-1.8
        profiles:
            - tei
        ports:
            - "6380:80"
        command: ["--model-id", "thehosy/vi-roberta-base-qa-embedding", "--auto-truncate"]

volumes:
    esdata01:
        driver: local
    mysql_data:
        driver: local
    minio_data:
        driver: local
    redis_data:
        driver: local
"@

        Set-Content -Path (Join-Path $TargetRoot "docker-compose.deps.yml") -Value $content -Encoding ascii
}

function Write-DepsStartScript {
        param([string]$TargetRoot)

        $content = @'
param(
        [switch]$WithTei
)

$ErrorActionPreference = "Stop"

$composeArgs = @("compose", "-f", "docker-compose.deps.yml")

if ($WithTei) {
        & docker @composeArgs --profile tei up -d
} else {
        & docker @composeArgs up -d
}

Write-Host "Dependencies started."
'@

        Set-Content -Path (Join-Path $TargetRoot "start_deps.ps1") -Value $content.TrimStart() -Encoding utf8
}

function Write-DepsStopScript {
        param([string]$TargetRoot)

        $content = @'
param(
        [switch]$PruneVolumes
)

$ErrorActionPreference = "Stop"

$composeArgs = @("compose", "-f", "docker-compose.deps.yml", "down")

if ($PruneVolumes) {
        $composeArgs += "-v"
}

& docker @composeArgs

Write-Host "Dependencies stopped."
'@

        Set-Content -Path (Join-Path $TargetRoot "stop_deps.ps1") -Value $content.TrimStart() -Encoding utf8
}

function New-ServiceSource {
    param(
        [string]$TargetRoot,
        [string]$Role,
        [int]$Port,
        [string]$RoleName
    )

    New-CleanDir -Path $TargetRoot
    Copy-IncludedItems -TargetRoot $TargetRoot
    Write-RoleStartScript -TargetRoot $TargetRoot -Port $Port -RoleName $RoleName
    Write-HealthCheckScript -TargetRoot $TargetRoot -Port $Port
    Write-StartAllScript -TargetRoot $TargetRoot -RoleName $RoleName
    Write-DependencyCompose -TargetRoot $TargetRoot
    Write-DepsStartScript -TargetRoot $TargetRoot
    Write-DepsStopScript -TargetRoot $TargetRoot
    Write-DockerIgnore -TargetRoot $TargetRoot
    Write-ServiceDockerfile -TargetRoot $TargetRoot -Port $Port
    Write-Readme -TargetRoot $TargetRoot -Role $Role -Port $Port -RoleName $RoleName
}

New-ServiceSource -TargetRoot $ingestRoot -Role "ingest" -Port 9380 -RoleName "ingest"
New-ServiceSource -TargetRoot $retrievalRoot -Role "retrieval" -Port 9381 -RoleName "retrieval"

$rootReadme = @"
# Split sources

Generated folders:

- ingest/: minimal source tree for ingest deployment
- retrieval/: minimal source tree for retrieval deployment

Each folder is independently deployable with only required runtime files.

Regenerate:

./tools/split_service_sources.ps1

Export two github-ready folders:

./tools/export_split_repos.ps1 -Regenerate -Force
"@

if (-not (Test-Path $outRootAbs)) {
    New-Item -Path $outRootAbs -ItemType Directory | Out-Null
}
Set-Content -Path (Join-Path $outRootAbs "README.md") -Value $rootReadme -Encoding utf8

Write-Host "Created split sources:"
Write-Host "- $ingestRoot"
Write-Host "- $retrievalRoot"
