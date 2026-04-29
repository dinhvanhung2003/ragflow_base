param(
    [Parameter(Mandatory = $true)]
    [string]$Token,
    [Parameter(Mandatory = $true)]
    [string]$DatasetId,
    [string]$BaseUrl = "http://127.0.0.1:9380/api/v1",
    [int]$ListPageSize = 500,
    [int]$BatchSize = 200
)

$ErrorActionPreference = "Stop"

Write-Output "Collecting document IDs..."
$base = "$BaseUrl/datasets/$DatasetId/documents"
$first = Invoke-RestMethod -Uri ("${base}?page=1&page_size=$ListPageSize&orderby=create_time&desc=true") -Method Get -Headers @{ Authorization = "Bearer $Token" }
if ($first.code -ne 0) {
    throw ($first | ConvertTo-Json -Depth 6)
}

$total = [int]$first.data.total
$pages = [int][math]::Ceiling($total / $ListPageSize)
$ids = New-Object System.Collections.Generic.List[string]

foreach ($d in $first.data.docs) {
    $ids.Add([string]$d.id)
}
for ($p = 2; $p -le $pages; $p++) {
    $resp = Invoke-RestMethod -Uri ("${base}?page=$p&page_size=$ListPageSize&orderby=create_time&desc=true") -Method Get -Headers @{ Authorization = "Bearer $Token" }
    foreach ($d in $resp.data.docs) {
        $ids.Add([string]$d.id)
    }
}

Write-Output ("Total docs=" + $ids.Count)

$chunkUrl = "$BaseUrl/datasets/$DatasetId/chunks"
$batchCount = [int][math]::Ceiling($ids.Count / $BatchSize)
$queued = 0
$failed = 0
$firstErr = $null

for ($i = 0; $i -lt $ids.Count; $i += $BatchSize) {
    $end = [Math]::Min($i + $BatchSize - 1, $ids.Count - 1)
    $batch = @($ids[$i..$end])
    $body = @{ document_ids = $batch } | ConvertTo-Json -Compress

    try {
        $ret = Invoke-RestMethod -Uri $chunkUrl -Method Post -Headers @{ Authorization = "Bearer $Token" } -ContentType "application/json" -Body $body
        if ($ret.code -eq 0) {
            $queued += $batch.Count
        } else {
            $failed += $batch.Count
            if (-not $firstErr) { $firstErr = $ret | ConvertTo-Json -Depth 6 }
        }
    }
    catch {
        $failed += $batch.Count
        if (-not $firstErr) {
            if ($_.ErrorDetails.Message) { $firstErr = $_.ErrorDetails.Message } else { $firstErr = $_.Exception.Message }
        }
    }

    $doneBatch = [int]($i / $BatchSize) + 1
    Write-Output ("Queued batch " + $doneBatch + "/" + $batchCount + " | queued_docs=" + $queued + " failed_docs=" + $failed)
}

$summary = [pscustomobject]@{
    dataset_id = $DatasetId
    total_docs = $ids.Count
    batch_size = $BatchSize
    queued_docs = $queued
    failed_docs = $failed
    first_error = $firstErr
}

Write-Output "PARSE_QUEUE_SUMMARY"
$summary | ConvertTo-Json -Depth 6
