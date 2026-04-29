param(
    [Parameter(Mandatory = $true)]
    [string]$Token,
    [Parameter(Mandatory = $true)]
    [string]$DatasetId,
    [string]$BaseUrl = "http://127.0.0.1:9380/api/v1",
    [int]$ExpectedDocs = 23269,
    [int]$PollSec = 60,
    # Fallback: if the document total stops increasing for N polls, assume upload is finished
    # (useful when ExpectedDocs is unknown or some uploads were skipped/failed).
    [int]$StablePolls = 10,
    [int]$ListPageSize = 500,
    [int]$BatchSize = 200
)

$ErrorActionPreference = "Stop"

function Get-DocTotal {
    param([string]$BaseUrl, [string]$Token, [string]$DatasetId)
    $url = "$BaseUrl/datasets/$DatasetId/documents?page=1&page_size=1&orderby=create_time&desc=true"
    $resp = Invoke-RestMethod -Uri $url -Method Get -Headers @{ Authorization = "Bearer $Token" }
    if ($resp.code -ne 0) {
        throw ($resp | ConvertTo-Json -Depth 6)
    }
    return [int]$resp.data.total
}

Write-Output ("Waiting for upload completion: expected_docs=" + $ExpectedDocs + " dataset_id=" + $DatasetId)

$lastTotal = -1
$stable = 0

for (;;) {
    try {
        $total = Get-DocTotal -BaseUrl $BaseUrl -Token $Token -DatasetId $DatasetId
    }
    catch {
        $ts = (Get-Date).ToString("o")
        Write-Output ("[" + $ts + "] Get-DocTotal failed: " + $_.Exception.Message)
        Start-Sleep -Seconds $PollSec
        continue
    }
    $ts = (Get-Date).ToString("o")
    Write-Output ("[" + $ts + "] docs_uploaded=" + $total + "/" + $ExpectedDocs)
    if ($ExpectedDocs -gt 0 -and $total -ge $ExpectedDocs) {
        break
    }

    if ($total -eq $lastTotal) {
        $stable++
    } else {
        $stable = 0
        $lastTotal = $total
    }

    if ($StablePolls -gt 0 -and $stable -ge $StablePolls) {
        Write-Output ("Doc total stable for " + $stable + " polls; continue to parse with current total=" + $total)
        break
    }
    Start-Sleep -Seconds $PollSec
}

Write-Output "Upload complete (or reached expected total). Queueing parse for all documents..."

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$parseScript = Join-Path $scriptDir "law_parse_all.ps1"
if (-not (Test-Path $parseScript)) {
    throw "Missing script: $parseScript"
}

& $parseScript -Token $Token -DatasetId $DatasetId -BaseUrl $BaseUrl -ListPageSize $ListPageSize -BatchSize $BatchSize
