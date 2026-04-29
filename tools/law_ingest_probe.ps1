param(
    [Parameter(Mandatory = $true)]
    [string]$Token,
    [string]$BaseUrl = "http://127.0.0.1:9380",
    [int]$SampleCount = 120,
    [string]$LawDir = "law",
    [switch]$ExpandTxtGz,
    [string[]]$MonitorContainers = @()
)

$ErrorActionPreference = "Stop"

function Convert-ToMB {
    param([string]$SizeText)
    if (-not $SizeText) { return $null }
    $m = [regex]::Match($SizeText.Trim(), '^(?<num>[0-9]+(?:\.[0-9]+)?)\s*(?<unit>[KMGTP]?i?B)$')
    if (-not $m.Success) { return $null }
    $num = [double]$m.Groups['num'].Value
    $unit = $m.Groups['unit'].Value
    switch ($unit) {
        'B'   { return [math]::Round($num / 1MB, 4) }
        'KiB' { return [math]::Round($num / 1024, 4) }
        'MiB' { return [math]::Round($num, 4) }
        'GiB' { return [math]::Round($num * 1024, 4) }
        'TiB' { return [math]::Round($num * 1024 * 1024, 4) }
        default { return $null }
    }
}

if (-not (Test-Path $LawDir)) {
    throw "Law directory not found: $LawDir"
}

$allFiles = Get-ChildItem $LawDir -Recurse -File
$extStats = $allFiles |
    Group-Object Extension |
    Sort-Object Count -Descending |
    Select-Object Name, Count, @{N = 'TotalMB'; E = { [math]::Round((($_.Group | Measure-Object Length -Sum).Sum / 1MB), 2) }}

Write-Host "DATASET_EXT_STATS"
$extStats | Format-Table -AutoSize

$datasetName = "law-ingest-sample-" + (Get-Date).ToUniversalTime().ToString("yyyyMMddHHmmss")
$createBody = @{ name = $datasetName } | ConvertTo-Json -Compress
$createResp = Invoke-RestMethod -Uri "$BaseUrl/api/v1/datasets" -Method Post -Headers @{ Authorization = "Bearer $Token" } -ContentType "application/json" -Body $createBody
if ($createResp.code -ne 0) {
    throw "Create dataset failed: $($createResp | ConvertTo-Json -Depth 6)"
}

$datasetId = $createResp.data.id
Write-Host "DATASET_CREATED=$datasetId NAME=$datasetName"

$sampleFiles = Get-ChildItem $LawDir -Recurse -File -Filter *.txt.gz | Sort-Object Length -Descending | Select-Object -First $SampleCount
if (-not $sampleFiles) {
    throw "No *.txt.gz files found under $LawDir"
}

$sampleTotalMb = [math]::Round((($sampleFiles | Measure-Object Length -Sum).Sum / 1MB), 2)
Write-Host "SAMPLE_COUNT=$($sampleFiles.Count) SAMPLE_TOTAL_MB=$sampleTotalMb"

$procPattern = 'hypercorn(\.exe)?\s+api\.apps:app\s+--bind\s+0\.0\.0\.0:9380'
$matchedProcIds = Get-CimInstance Win32_Process |
    Where-Object { $_.CommandLine -match $procPattern } |
    Select-Object -ExpandProperty ProcessId
Write-Host "INGEST_PROC_IDS=$($matchedProcIds -join ',')"

$usage = @()
$containerUsage = @()
$ok = 0
$fail = 0
$firstError = $null
$uploadStart = Get-Date
$tempDir = Join-Path $env:TEMP ("ragflow_law_probe_" + (Get-Date).ToString("yyyyMMdd_HHmmss"))
if ($ExpandTxtGz) {
    New-Item -Path $tempDir -ItemType Directory | Out-Null
}

foreach ($f in $sampleFiles) {
    $uploadPath = $f.FullName
    $tempFile = $null

    if ($ExpandTxtGz -and $f.Extension -eq ".gz" -and $f.Name.EndsWith(".txt.gz")) {
        $targetName = [System.IO.Path]::GetFileNameWithoutExtension($f.Name)
        $tempFile = Join-Path $tempDir $targetName

        $inStream = [System.IO.File]::OpenRead($f.FullName)
        try {
            $gzip = New-Object System.IO.Compression.GzipStream($inStream, [System.IO.Compression.CompressionMode]::Decompress)
            try {
                $outStream = [System.IO.File]::Create($tempFile)
                try {
                    $gzip.CopyTo($outStream)
                }
                finally {
                    $outStream.Dispose()
                }
            }
            finally {
                $gzip.Dispose()
            }
        }
        finally {
            $inStream.Dispose()
        }

        $uploadPath = $tempFile
    }

    $respText = & curl.exe -s -X POST "$BaseUrl/api/v1/datasets/$datasetId/documents" -H "Authorization: Bearer $Token" -F "file=@$uploadPath"
    $respObj = $null
    try {
        $respObj = $respText | ConvertFrom-Json
    }
    catch {
        $respObj = [pscustomobject]@{ code = -1; message = "invalid json response" }
    }

    if ($respObj.code -eq 0) {
        $ok++
    }
    else {
        $fail++
        if (-not $firstError) {
            $firstError = $respText
        }
    }

    if ($tempFile -and (Test-Path $tempFile)) {
        Remove-Item -Path $tempFile -Force -ErrorAction SilentlyContinue
    }

    $procSnapshot = Get-CimInstance Win32_Process |
        Where-Object { $_.CommandLine -match $procPattern } |
        Select-Object -ExpandProperty ProcessId
    if ($procSnapshot) {
        $sumWs = 0.0
        $sumPrivate = 0.0
        $sumCpu = 0.0
        foreach ($procId in $procSnapshot) {
            $p = Get-Process -Id $procId -ErrorAction SilentlyContinue
            if ($p) {
                $sumWs += ($p.WorkingSet64 / 1MB)
                $sumPrivate += ($p.PrivateMemorySize64 / 1MB)
                $sumCpu += $p.CPU
            }
        }
        $usage += [pscustomobject]@{
            ts = (Get-Date).ToString("o")
            working_set_mb = [math]::Round($sumWs, 2)
            private_mb = [math]::Round($sumPrivate, 2)
            cpu_sec = [math]::Round($sumCpu, 2)
            process_count = $procSnapshot.Count
        }
    }

    if ($MonitorContainers.Count -gt 0) {
        foreach ($c in $MonitorContainers) {
            $line = & docker stats --no-stream --format "{{.Name}}|{{.CPUPerc}}|{{.MemUsage}}" $c 2>$null
            if (-not $line) { continue }
            $parts = $line -split '\|'
            if ($parts.Count -lt 3) { continue }
            $memPart = ($parts[2] -split '/')[0].Trim()
            $cpuPart = $parts[1].Trim().TrimEnd('%')
            $cpuVal = $null
            if ($cpuPart -match '^[0-9]+(?:\.[0-9]+)?$') {
                $cpuVal = [double]$cpuPart
            }
            $containerUsage += [pscustomobject]@{
                ts = (Get-Date).ToString("o")
                container = $parts[0].Trim()
                cpu_percent = if ($cpuVal -ne $null) { [math]::Round($cpuVal, 2) } else { $null }
                mem_mb = Convert-ToMB $memPart
            }
        }
    }
}

$uploadEnd = Get-Date
$durationSec = [math]::Round(($uploadEnd - $uploadStart).TotalSeconds, 2)
$maxWs = if ($usage.Count -gt 0) { ($usage | Measure-Object working_set_mb -Maximum).Maximum } else { $null }
$maxPrivate = if ($usage.Count -gt 0) { ($usage | Measure-Object private_mb -Maximum).Maximum } else { $null }
$cpuDelta = if ($usage.Count -gt 1) { [math]::Round(($usage[-1].cpu_sec - $usage[0].cpu_sec), 2) } else { $null }

$outDir = "logs"
if (-not (Test-Path $outDir)) {
    New-Item -Path $outDir -ItemType Directory | Out-Null
}
$usageFile = Join-Path $outDir ("law_ingest_usage_" + (Get-Date).ToString("yyyyMMdd_HHmmss") + ".csv")
if ($usage.Count -gt 0) {
    $usage | Export-Csv -Path $usageFile -NoTypeInformation -Encoding UTF8
}

$containerUsageFile = Join-Path $outDir ("law_ingest_container_usage_" + (Get-Date).ToString("yyyyMMdd_HHmmss") + ".csv")
if ($containerUsage.Count -gt 0) {
    $containerUsage | Export-Csv -Path $containerUsageFile -NoTypeInformation -Encoding UTF8
}

$containerPeaks = @()
if ($containerUsage.Count -gt 0) {
    foreach ($g in ($containerUsage | Group-Object container)) {
        $maxCpu = ($g.Group | Measure-Object cpu_percent -Maximum).Maximum
        $maxMem = ($g.Group | Measure-Object mem_mb -Maximum).Maximum
        $containerPeaks += [pscustomobject]@{
            container = $g.Name
            peak_cpu_percent = $maxCpu
            peak_mem_mb = $maxMem
        }
    }
}

$result = [pscustomobject]@{
    dataset_id = $datasetId
    dataset_name = $datasetName
    total_law_files = $allFiles.Count
    total_law_size_mb = [math]::Round((($allFiles | Measure-Object Length -Sum).Sum / 1MB), 2)
    ingested_sample_count = $sampleFiles.Count
    ingested_sample_size_mb = $sampleTotalMb
    upload_success = $ok
    upload_fail = $fail
    elapsed_sec = $durationSec
    throughput_files_per_sec = if ($durationSec -gt 0) { [math]::Round($ok / $durationSec, 3) } else { $null }
    ingest_proc_ids = if ($matchedProcIds) { ($matchedProcIds -join ',') } else { $null }
    ingest_max_working_set_mb = $maxWs
    ingest_max_private_mb = $maxPrivate
    ingest_cpu_delta_sec = $cpuDelta
    usage_log_csv = if ($usage.Count -gt 0) { $usageFile } else { $null }
    container_usage_log_csv = if ($containerUsage.Count -gt 0) { $containerUsageFile } else { $null }
    container_peaks = $containerPeaks
    first_error = $firstError
}

Write-Host "INGEST_SUMMARY_JSON"
$result | ConvertTo-Json -Depth 6

if ($ExpandTxtGz -and (Test-Path $tempDir)) {
    Remove-Item -Path $tempDir -Recurse -Force -ErrorAction SilentlyContinue
}
