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

function Get-Docs {
    param([string]$Base, [string]$Token, [string]$DatasetId, [int]$PageSize)
    $docsUrl = "$Base/datasets/$DatasetId/documents"
    $first = Invoke-RestMethod -Uri ("${docsUrl}?page=1&page_size=$PageSize&orderby=create_time&desc=true") -Method Get -Headers @{ Authorization = "Bearer $Token" }
    if ($first.code -ne 0) { throw ($first | ConvertTo-Json -Depth 6) }

    $total = [int]$first.data.total
    $pages = [int][math]::Ceiling($total / $PageSize)
    $docs = New-Object System.Collections.Generic.List[object]
    foreach ($d in $first.data.docs) { $docs.Add($d) }

    for ($p = 2; $p -le $pages; $p++) {
        $resp = Invoke-RestMethod -Uri ("${docsUrl}?page=$p&page_size=$PageSize&orderby=create_time&desc=true") -Method Get -Headers @{ Authorization = "Bearer $Token" }
        foreach ($d in $resp.data.docs) { $docs.Add($d) }
    }
    return $docs
}

function Get-LightParserConfig {
    param([object]$Cfg)

    if (-not $Cfg) {
        $Cfg = @{}
    }

    # Keep existing chunk behavior but disable expensive graph/raptor enrichments.
    $cfgMap = @{}
    foreach ($p in $Cfg.PSObject.Properties) {
        $cfgMap[$p.Name] = $p.Value
    }

    if (-not $cfgMap.ContainsKey("graphrag") -or -not $cfgMap["graphrag"]) {
        $cfgMap["graphrag"] = @{}
    }
    if (-not $cfgMap.ContainsKey("raptor") -or -not $cfgMap["raptor"]) {
        $cfgMap["raptor"] = @{}
    }

    $gr = @{}
    foreach ($p in $cfgMap["graphrag"].PSObject.Properties) {
        $gr[$p.Name] = $p.Value
    }
    $gr["use_graphrag"] = $false
    $cfgMap["graphrag"] = $gr

    $rp = @{}
    foreach ($p in $cfgMap["raptor"].PSObject.Properties) {
        $rp[$p.Name] = $p.Value
    }
    $rp["use_raptor"] = $false
    $cfgMap["raptor"] = $rp

    # Avoid accidental external LLM dependency during parse.
    if ($cfgMap.ContainsKey("llm_id")) {
        $cfgMap["llm_id"] = ""
    }

    return $cfgMap
}

Write-Host "[1/3] Updating dataset parser config to light mode (disable Graphrag/Raptor)..."
$updateBody = @{
    parser_config = @{
        graphrag = @{ use_graphrag = $false }
        raptor = @{ use_raptor = $false }
    }
} | ConvertTo-Json -Compress
$upd = Invoke-RestMethod -Uri "$BaseUrl/datasets/$DatasetId" -Method Put -Headers @{ Authorization = "Bearer $Token" } -ContentType "application/json" -Body $updateBody
if ($upd.code -ne 0) { throw ($upd | ConvertTo-Json -Depth 6) }

Write-Host "[2/4] Updating parser config on each document..."
$docs = Get-Docs -Base $BaseUrl -Token $Token -DatasetId $DatasetId -PageSize $ListPageSize
$ids = New-Object System.Collections.Generic.List[string]
foreach ($d in $docs) { $ids.Add([string]$d.id) }
Write-Host ("Total docs=" + $ids.Count)

$updated = 0
$updateFailed = 0
for ($i = 0; $i -lt $docs.Count; $i++) {
    $d = $docs[$i]
    $docId = [string]$d.id
    $docUrl = "$BaseUrl/datasets/$DatasetId/documents/$docId"
    $lightCfg = Get-LightParserConfig -Cfg $d.parser_config
    $body = @{ parser_config = $lightCfg } | ConvertTo-Json -Depth 10 -Compress
    try {
        $ret = Invoke-RestMethod -Uri $docUrl -Method Put -Headers @{ Authorization = "Bearer $Token" } -ContentType "application/json" -Body $body
        if ($ret.code -eq 0) {
            $updated++
        } else {
            $updateFailed++
        }
    }
    catch {
        $updateFailed++
    }

    if ((($i + 1) % $BatchSize) -eq 0 -or $i -eq ($docs.Count - 1)) {
        Write-Host ("Updated parser config " + ($i + 1) + "/" + $docs.Count + " | ok=" + $updated + " failed=" + $updateFailed)
    }
}

Write-Host "[3/4] Cancelling current parse tasks..."
$chunkUrl = "$BaseUrl/datasets/$DatasetId/chunks"
$cancelled = 0
for ($i = 0; $i -lt $ids.Count; $i += $BatchSize) {
    $end = [Math]::Min($i + $BatchSize - 1, $ids.Count - 1)
    $batch = @($ids[$i..$end])
    $body = @{ document_ids = $batch } | ConvertTo-Json -Compress
    $ret = Invoke-RestMethod -Uri $chunkUrl -Method Delete -Headers @{ Authorization = "Bearer $Token" } -ContentType "application/json" -Body $body
    if ($ret.code -eq 0) { $cancelled += $batch.Count }
    Write-Host ("Cancelled batch " + ([int]($i / $BatchSize) + 1) + " | cancelled_docs=" + $cancelled)
}

Write-Host "[4/4] Re-queueing parse tasks with light config..."
$queued = 0
for ($i = 0; $i -lt $ids.Count; $i += $BatchSize) {
    $end = [Math]::Min($i + $BatchSize - 1, $ids.Count - 1)
    $batch = @($ids[$i..$end])
    $body = @{ document_ids = $batch } | ConvertTo-Json -Compress
    $ret = Invoke-RestMethod -Uri $chunkUrl -Method Post -Headers @{ Authorization = "Bearer $Token" } -ContentType "application/json" -Body $body
    if ($ret.code -eq 0) { $queued += $batch.Count }
    Write-Host ("Queued batch " + ([int]($i / $BatchSize) + 1) + " | queued_docs=" + $queued)
}

$summary = [pscustomobject]@{
    dataset_id = $DatasetId
    total_docs = $ids.Count
    updated_parser_config_docs = $updated
    parser_config_update_failed_docs = $updateFailed
    cancelled_docs = $cancelled
    queued_docs = $queued
    parser_config = "light(graphrag=false, raptor=false)"
}
Write-Host "REPARSE_LIGHT_SUMMARY"
$summary | ConvertTo-Json -Depth 6
