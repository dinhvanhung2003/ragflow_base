param(
    [Parameter(Mandatory = $true)]
    [string]$Token,
    [Parameter(Mandatory = $true)]
    [string]$KeepName,
    [string]$BaseUrl = "http://127.0.0.1:9380/api/v1"
)

$ErrorActionPreference = "Stop"

$all = Invoke-RestMethod -Uri "$BaseUrl/datasets?page=1&page_size=500&orderby=create_time&desc=true" -Method Get -Headers @{ Authorization = "Bearer $Token" }
if ($all.code -ne 0) {
    throw ($all | ConvertTo-Json -Depth 6)
}

$items = @($all.data)
$keep = $items | Where-Object { $_.name -eq $KeepName } | Select-Object -First 1
if (-not $keep) {
    throw "Cannot find dataset to keep: $KeepName"
}

$deleteIds = @($items | Where-Object { $_.id -ne $keep.id } | ForEach-Object { $_.id })
Write-Host ("KEEP_ID=" + $keep.id + " NAME=" + $keep.name)
Write-Host ("DELETE_COUNT=" + $deleteIds.Count)

if ($deleteIds.Count -gt 0) {
    $body = (@{ ids = $deleteIds } | ConvertTo-Json -Compress)
    $resp = Invoke-RestMethod -Uri "$BaseUrl/datasets" -Method Delete -Headers @{ Authorization = "Bearer $Token" } -ContentType "application/json" -Body $body
    Write-Host "DELETE_RESPONSE"
    $resp | ConvertTo-Json -Depth 6
}

$check = Invoke-RestMethod -Uri "$BaseUrl/datasets?page=1&page_size=500&orderby=create_time&desc=true" -Method Get -Headers @{ Authorization = "Bearer $Token" }
Write-Host "REMAINING_DATASETS"
$check.data | Select-Object id, name, @{N='doc_count';E={$_.doc_num}}, create_time | Format-Table -AutoSize
