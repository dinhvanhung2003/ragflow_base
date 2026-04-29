param(
    [string]$SourcesRoot = "sources",
    [string]$OutRoot = "split-repos",
    [switch]$Regenerate,
    [switch]$InitGit,
    [switch]$CommitInitial,
    [switch]$Force
)

$ErrorActionPreference = "Stop"

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$sourcesRootAbs = Join-Path $repoRoot $SourcesRoot
$outRootAbs = Join-Path $repoRoot $OutRoot

$roles = @("ingest", "retrieval")

function Ensure-Dir {
    param([string]$Path)
    if (-not (Test-Path $Path)) {
        New-Item -Path $Path -ItemType Directory | Out-Null
    }
}

function Copy-AllItems {
    param(
        [string]$Source,
        [string]$Target
    )

    Ensure-Dir -Path $Target

    Get-ChildItem -Path $Source -Force | ForEach-Object {
        Copy-Item -Path $_.FullName -Destination $Target -Recurse -Force
    }
}

if ($Regenerate -or -not (Test-Path (Join-Path $sourcesRootAbs "ingest")) -or -not (Test-Path (Join-Path $sourcesRootAbs "retrieval"))) {
    & (Join-Path $repoRoot "tools\split_service_sources.ps1") -OutRoot $SourcesRoot
}

if (-not (Test-Path $sourcesRootAbs)) {
    throw "Sources root not found: $sourcesRootAbs"
}

Ensure-Dir -Path $outRootAbs

foreach ($role in $roles) {
    $src = Join-Path $sourcesRootAbs $role
    $dst = Join-Path $outRootAbs $role

    if (-not (Test-Path $src)) {
        throw "Missing source folder: $src"
    }

    if (Test-Path $dst) {
        if (-not $Force) {
            throw "Target already exists: $dst. Use -Force to overwrite."
        }

        Remove-Item -Path $dst -Recurse -Force
    }

    Copy-AllItems -Source $src -Target $dst

    $gitignore = @"
.venv/
__pycache__/
*.pyc
*.pyo
*.pyd
.pytest_cache/
.ruff_cache/
.mypy_cache/
logs/
ragflow-logs/
.env
.env.*
"@

    Set-Content -Path (Join-Path $dst ".gitignore") -Value $gitignore.TrimStart() -Encoding ascii

    if ($InitGit) {
        Push-Location $dst
        try {
            git init | Out-Null
            git add .

            if ($CommitInitial) {
                git commit -m "Initial split source: $role"
            }
        }
        finally {
            Pop-Location
        }
    }

    Write-Host "Prepared: $dst"
}

Write-Host "Done. Two github-ready source folders are available under: $outRootAbs"
