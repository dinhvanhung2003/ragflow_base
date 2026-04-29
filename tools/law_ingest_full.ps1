param(
    # If not provided, the script logs in with admin creds and reuses/creates an API token.
    [string]$Token,
    [string]$BaseUrl = "http://127.0.0.1:9380",

    [string]$LawDir = "law",
    [string]$DatasetName = "law",
    [string]$DatasetId,

    # Required for *.txt.gz inputs because RAGFlow doesn't accept .gz as a document type.
    [bool]$ExpandTxtGz = $true,

    # When true, loads `exports/documents.jsonl` under `$LawDir/*/` and sends per-document `meta_fields` on upload.
    [bool]$IncludeMetadata = $true,

    # Dataset defaults (only used when creating a new dataset).
    [string]$ChunkMethod = "laws",
    [string]$EmbeddingModel = "",

    # For large runs, set >0 to ingest only first N files (ordered by full path).
    [int]$MaxFiles = 0,

    # Document listing page size when checking what's already in the dataset.
    [int]$ListPageSize = 2000,

    # Progress log.
    [string]$OutDir = "logs",
    [int]$ProgressEvery = 200,

    # Only used when -Token is not provided.
    [string]$AdminEmail = "admin@ragflow.io",
    [string]$AdminPassword = "admin"
)

$ErrorActionPreference = "Stop"

function Get-RepoRoot {
    $here = Split-Path -Parent $PSScriptRoot
    return (Resolve-Path $here).Path
}

function Get-ApiToken {
    param(
        [string]$BaseUrl,
        [string]$ExistingToken,
        [string]$AdminEmail,
        [string]$AdminPassword
    )
    if ($ExistingToken -and $ExistingToken.Trim()) {
        return $ExistingToken.Trim()
    }

    $repoRoot = Get-RepoRoot
    $py = Join-Path $repoRoot ".venv\\Scripts\\python.exe"
    if (-not (Test-Path $py)) {
        throw "Missing venv python: $py (run backend env setup first)"
    }

    $enc = & $py -c "from api.utils.crypt import crypt; import sys; print(crypt(sys.argv[1]))" $AdminPassword
    $loginBody = @{ email = $AdminEmail; password = $enc } | ConvertTo-Json -Compress
    $loginResp = Invoke-WebRequest -UseBasicParsing -Uri "$BaseUrl/v1/user/login" -Method Post -ContentType "application/json" -Body $loginBody
    $auth = $loginResp.Headers["Authorization"]
    if (-not $auth) { throw "Login did not return Authorization header; check email/password" }

    $tokList = Invoke-RestMethod -Uri "$BaseUrl/v1/system/token_list" -Method Get -Headers @{ Authorization = $auth }
    if ($tokList.code -eq 0 -and $tokList.data -and @($tokList.data).Count -gt 0) {
        return @($tokList.data)[0].token
    }

    $newTok = Invoke-RestMethod -Uri "$BaseUrl/v1/system/new_token" -Method Post -Headers @{ Authorization = $auth }
    if ($newTok.code -ne 0) { throw ($newTok | ConvertTo-Json -Depth 6) }
    return $newTok.data.token
}

function Ensure-Dataset {
    param(
        [string]$BaseUrl,
        [string]$Token,
        [string]$DatasetName,
        [string]$DatasetId,
        [string]$ChunkMethod,
        [string]$EmbeddingModel
    )
    if ($DatasetId -and $DatasetId.Trim()) {
        return @{ id = $DatasetId.Trim(); name = $DatasetName }
    }

    $listUrl = "$BaseUrl/api/v1/datasets?page=1&page_size=200&orderby=create_time&desc=true&name=$([uri]::EscapeDataString($DatasetName))"
    $dsList = Invoke-RestMethod -Uri $listUrl -Method Get -Headers @{ Authorization = "Bearer $Token" }
    if ($dsList.code -ne 0) { throw ($dsList | ConvertTo-Json -Depth 6) }

    $dataset = @($dsList.data) | Where-Object { $_.name -eq $DatasetName } | Select-Object -First 1
    if ($dataset) { return $dataset }

    $createObj = @{ name = $DatasetName }
    if ($ChunkMethod -and $ChunkMethod.Trim()) {
        $createObj["chunk_method"] = $ChunkMethod.Trim()
    }
    if ($EmbeddingModel -and $EmbeddingModel.Trim()) {
        $createObj["embedding_model"] = $EmbeddingModel.Trim()
    }
    $createBody = $createObj | ConvertTo-Json -Compress
    $createResp = Invoke-RestMethod -Uri "$BaseUrl/api/v1/datasets" -Method Post -Headers @{ Authorization = "Bearer $Token" } -ContentType "application/json" -Body $createBody
    if ($createResp.code -ne 0) { throw ($createResp | ConvertTo-Json -Depth 6) }
    return $createResp.data
}

function Get-DatasetDocNames {
    param(
        [string]$BaseUrl,
        [string]$Token,
        [string]$DatasetId,
        [int]$PageSize
    )
    $names = New-Object "System.Collections.Generic.HashSet[string]"
    $page = 1
    $total = $null
    for (;;) {
        $url = "$BaseUrl/api/v1/datasets/$DatasetId/documents?page=$page&page_size=$PageSize&orderby=create_time&desc=false"
        $resp = Invoke-RestMethod -Uri $url -Method Get -Headers @{ Authorization = "Bearer $Token" }
        if ($resp.code -ne 0) { throw ($resp | ConvertTo-Json -Depth 6) }

        if ($null -eq $total) { $total = [int]$resp.data.total }
        $docs = @($resp.data.docs)
        foreach ($d in $docs) { [void]$names.Add([string]$d.name) }

        if ($docs.Count -eq 0) { break }
        if ($names.Count -ge $total) { break }
        $page++
    }
    return @{ total = $total; names = $names }
}

function Expand-GzipToFile {
    param(
        [string]$GzPath,
        [string]$OutPath
    )
    $inStream = [System.IO.File]::OpenRead($GzPath)
    try {
        $gzip = New-Object System.IO.Compression.GzipStream($inStream, [System.IO.Compression.CompressionMode]::Decompress)
        try {
            $outStream = [System.IO.File]::Create($OutPath)
            try { $gzip.CopyTo($outStream) } finally { $outStream.Dispose() }
        }
        finally { $gzip.Dispose() }
    }
    finally { $inStream.Dispose() }
}

function Parse-JsonSafe {
    param([string]$Text)
    $t = [string]$Text
    if (-not $t -or -not $t.Trim()) {
        return [pscustomobject]@{ code = -1; message = "empty response" }
    }

    try {
        $obj = $t | ConvertFrom-Json
        if ($null -eq $obj) {
            return [pscustomobject]@{ code = -1; message = "empty json response" }
        }

        if ($obj.PSObject.Properties.Name -contains "code") {
            return $obj
        }

        $snippet = ($t -replace "[\r\n]+", " ").Trim()
        if ($snippet.Length -gt 300) { $snippet = $snippet.Substring(0, 300) + "..." }
        return [pscustomobject]@{ code = -1; message = ("unexpected response: " + $snippet) }
    }
    catch {
        $snippet = ($t -replace "[\r\n]+", " ").Trim()
        if ($snippet.Length -gt 300) { $snippet = $snippet.Substring(0, 300) + "..." }
        return [pscustomobject]@{ code = -1; message = ("invalid json response: " + $snippet) }
    }
}

function Write-Utf8NoBom {
    param(
        [string]$Path,
        [string]$Text
    )
    $enc = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($Path, $Text, $enc)
}

function Get-DockerEnvValue {
    param(
        [string]$Path,
        [string]$Key
    )
    if (-not (Test-Path $Path)) { return $null }
    foreach ($raw in (Get-Content $Path -Encoding UTF8)) {
        $line = [string]$raw
        if (-not $line) { continue }
        $t = $line.Trim()
        if (-not $t -or $t.StartsWith("#")) { continue }
        if ($t -match ("^" + [regex]::Escape($Key) + "=(?<val>.*)$")) {
            return $Matches["val"].Trim()
        }
    }
    return $null
}

function Convert-DateTextToIso {
    param([string]$Text)
    if (-not $Text) { return $null }
    $t = $Text.Trim()
    if (-not ($t -match '^[0-9]{2}/[0-9]{2}/[0-9]{4}$')) { return $null }
    try {
        $dt = [DateTime]::ParseExact($t, 'dd/MM/yyyy', [System.Globalization.CultureInfo]::InvariantCulture)
        return $dt.ToString('yyyy-MM-dd')
    }
    catch {
        return $null
    }
}

function Load-LawMetadata {
    param([string]$LawDir)

    $metaByDataset = @{}
    $datasetDirs = Get-ChildItem $LawDir -Directory -ErrorAction SilentlyContinue
    foreach ($ds in $datasetDirs) {
        $jsonl = Join-Path $ds.FullName "exports\\documents.jsonl"
        if (-not (Test-Path $jsonl)) { continue }

        $map = New-Object "System.Collections.Generic.Dictionary[string,hashtable]"
        $bad = 0
        foreach ($line in (Get-Content $jsonl -Encoding UTF8)) {
            if (-not $line) { continue }
            $obj = $null
            try { $obj = $line | ConvertFrom-Json } catch { $bad++; continue }
            if (-not $obj -or $null -eq $obj.law_id) { $bad++; continue }

            $lawId = [string]$obj.law_id
            $keywords = @()
            if ($obj.keyword) {
                $keywords = @(
                    ($obj.keyword -split ',') |
                    ForEach-Object { $_.Trim() } |
                    Where-Object { $_ }
                )
            }

            $meta = @{
                law_id = $obj.law_id
                title = $obj.title
                document_number = $obj.document_number
                law_type = $obj.law_type
                law_field = $obj.law_field
                organ = $obj.organ
                signer = $obj.signer

                issue_date_text = $obj.issue_date_text
                issue_date = (Convert-DateTextToIso -Text $obj.issue_date_text)
                effective_date_text = $obj.effective_date_text
                effective_date = (Convert-DateTextToIso -Text $obj.effective_date_text)
                effectless_date_text = $obj.effectless_date_text
                effectless_date = (Convert-DateTextToIso -Text $obj.effectless_date_text)
                gazette_date_text = $obj.gazette_date_text
                gazette_date = (Convert-DateTextToIso -Text $obj.gazette_date_text)
                gazette_number = $obj.gazette_number

                effect_status = $obj.effect_status
                effect_note = $obj.effect_note
                language = $obj.language

                document_url = $obj.document_url
                document_url_tvpl = $obj.document_url_tvpl
                law_id_vn = $obj.law_id_vn
                law_id_en = $obj.law_id_en
            }
            if ($keywords.Count -gt 0) { $meta["keywords"] = $keywords }
            $map[$lawId] = $meta
        }

        $metaByDataset[$ds.Name] = $map
        Write-Host ("Loaded metadata dataset=" + $ds.Name + " docs=" + $map.Count + " bad_lines=" + $bad)
    }

    return $metaByDataset
}

if (-not (Test-Path $LawDir)) {
    throw "Law directory not found: $LawDir"
}

if (-not (Test-Path $OutDir)) {
    New-Item -Path $OutDir -ItemType Directory | Out-Null
}

$Token = Get-ApiToken -BaseUrl $BaseUrl -ExistingToken $Token -AdminEmail $AdminEmail -AdminPassword $AdminPassword
if (-not $EmbeddingModel -or -not $EmbeddingModel.Trim()) {
    $repoRoot = Get-RepoRoot
    $tei = Get-DockerEnvValue -Path (Join-Path $repoRoot "docker\\.env") -Key "TEI_MODEL"
    if ($tei) {
        $EmbeddingModel = ($tei.Trim() + "@Builtin")
    }
}

$dataset = Ensure-Dataset -BaseUrl $BaseUrl -Token $Token -DatasetName $DatasetName -DatasetId $DatasetId -ChunkMethod $ChunkMethod -EmbeddingModel $EmbeddingModel
$datasetId = $dataset.id

$lawRoot = (Resolve-Path $LawDir).Path.TrimEnd("\\")
$lawMeta = $null
if ($IncludeMetadata) {
    $lawMeta = Load-LawMetadata -LawDir $LawDir
}

Write-Host ("DATASET_READY id=" + $datasetId + " name=" + $DatasetName + " chunk_method=" + $ChunkMethod + " embedding_model=" + $EmbeddingModel)

$allFiles = Get-ChildItem $LawDir -Recurse -File -Filter *.txt.gz | Sort-Object FullName
if ($MaxFiles -gt 0) {
    $allFiles = $allFiles | Select-Object -First $MaxFiles
}
if (-not $allFiles) {
    throw "No *.txt.gz files found under $LawDir"
}

$expectedCount = @($allFiles).Count
$expectedTotalMb = [math]::Round((($allFiles | Measure-Object Length -Sum).Sum / 1MB), 2)

$docState = Get-DatasetDocNames -BaseUrl $BaseUrl -Token $Token -DatasetId $datasetId -PageSize $ListPageSize
$existingNames = $docState.names

$tempDir = Join-Path $env:TEMP ("ragflow_law_full_" + (Get-Date).ToString("yyyyMMdd_HHmmss"))
New-Item -Path $tempDir -ItemType Directory | Out-Null
$metaTempFile = Join-Path $tempDir "__meta_fields.json"

$progressLog = Join-Path $OutDir ("law_ingest_full_" + $datasetId + "_" + (Get-Date).ToString("yyyyMMdd_HHmmss") + ".jsonl")
Write-Host ("PROGRESS_LOG=" + $progressLog)

$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
$progressStream = [System.IO.File]::Open($progressLog, [System.IO.FileMode]::Append, [System.IO.FileAccess]::Write, [System.IO.FileShare]::ReadWrite)
$progressWriter = New-Object System.IO.StreamWriter($progressStream, $utf8NoBom)

$ok = 0
$skip = 0
$fail = 0
$meta_ok = 0
$meta_fail = 0
$firstError = $null
$start = Get-Date

try {
    foreach ($f in $allFiles) {
        $metaUpdated = $null
        $docName = [System.IO.Path]::GetFileNameWithoutExtension($f.Name) # remove .gz => *.txt
        if ($existingNames.Contains($docName)) {
            $skip++
            continue
        }

        if (-not $ExpandTxtGz) {
            throw "ExpandTxtGz is required for *.txt.gz inputs (RAGFlow does not support .gz documents)."
        }

        $tempFile = Join-Path $tempDir $docName
        $respText = $null
        $respObj = $null

        try {
            Expand-GzipToFile -GzPath $f.FullName -OutPath $tempFile

            $curlArgs = @(
                "-sS",
                "-X", "POST",
                "$BaseUrl/api/v1/datasets/$datasetId/documents",
                "-H", "Authorization: Bearer $Token",
                "-F", "file=@$tempFile"
            )

            $metaJson = $null
            $metaFields = $null
            if ($IncludeMetadata) {
                $rel = $f.FullName
                if ($rel.StartsWith($lawRoot, [System.StringComparison]::OrdinalIgnoreCase)) {
                    $rel = $rel.Substring($lawRoot.Length).TrimStart('\', '/')
                }
                $dsKey = (($rel -split '[\\/]', 2)[0]).Trim()
                $lawId = [System.IO.Path]::GetFileNameWithoutExtension($docName) # remove .txt => numeric id

                $metaFields = @{ source_dataset = $dsKey; source_path = $rel; source_package = "law" }
                if ($lawMeta -and $dsKey -and $lawMeta.ContainsKey($dsKey)) {
                    $idx = $lawMeta[$dsKey]
                    if ($idx -and $idx.ContainsKey($lawId)) {
                        $metaFields = ($idx[$lawId]).Clone()
                        $metaFields["source_dataset"] = $dsKey
                        $metaFields["source_path"] = $rel
                        $metaFields["source_package"] = "law"
                    } else {
                        $metaFields["law_id"] = $lawId
                    }
                } else {
                    $metaFields["law_id"] = $lawId
                }

                $metaJson = $metaFields | ConvertTo-Json -Compress -Depth 12
                Write-Utf8NoBom -Path $metaTempFile -Text $metaJson
                $curlArgs += @("-F", ("meta_fields=<" + $metaTempFile))
            }

            $respText = & curl.exe @curlArgs
            $curlExit = $LASTEXITCODE
            $respObj = Parse-JsonSafe -Text $respText
            if ($curlExit -ne 0 -and $respObj -and $respObj.code -eq -1 -and $respObj.message -eq "empty response") {
                $respObj.message = ("curl exit=" + $curlExit + " (empty response)")
            }

            if ($respObj.code -eq 0) {
                $ok++
                [void]$existingNames.Add($docName)
                if ($IncludeMetadata) {
                    $metaUpdated = $false
                    $docId = $null
                    try {
                        $firstDoc = @($respObj.data)[0]
                        if ($firstDoc -and $firstDoc.PSObject.Properties.Name -contains "id") {
                            $docId = [string]$firstDoc.id
                        }
                        if ($firstDoc -and $firstDoc.PSObject.Properties.Name -contains "meta_updated") {
                            $metaUpdated = [bool]$firstDoc.meta_updated
                        }
                    } catch { }

                    # Fallback for older backends: apply metadata via PUT /documents/<id>
                    if (-not $metaUpdated -and $docId -and $metaFields) {
                        try {
                            $bodyJson = @{ meta_fields = $metaFields } | ConvertTo-Json -Compress -Depth 12
                            $bodyBytes = [System.Text.Encoding]::UTF8.GetBytes($bodyJson)
                            $upd = Invoke-RestMethod -Uri "$BaseUrl/api/v1/datasets/$datasetId/documents/$docId" -Method Put -Headers @{ Authorization = "Bearer $Token" } -ContentType "application/json; charset=utf-8" -Body $bodyBytes
                            if ($upd -and $upd.code -eq 0) {
                                $metaUpdated = $true
                            }
                        } catch { }
                    }

                    if ($metaUpdated) { $meta_ok++ } else { $meta_fail++ }
                }
            } else {
                $fail++
                if (-not $firstError) { $firstError = $respObj.message }
            }
        }
        catch {
            $fail++
            $errMsg = $_.Exception.Message
            if (-not $firstError) { $firstError = $errMsg }
            $respObj = [pscustomobject]@{ code = -1; message = $errMsg }
        }
        finally {
            Remove-Item -Path $tempFile -Force -ErrorAction SilentlyContinue
        }

        $line = [pscustomobject]@{
            ts = (Get-Date).ToString("o")
            file = $f.FullName
            doc_name = $docName
            ok = ($respObj -and $respObj.code -eq 0)
            meta_updated = if ($IncludeMetadata) { $metaUpdated } else { $null }
            code = ($respObj.code)
            message = ($respObj.message)
        } | ConvertTo-Json -Compress
        $progressWriter.WriteLine($line)
        $progressWriter.Flush()

        $done = $ok + $fail + $skip
        if ($ProgressEvery -gt 0 -and ($done % $ProgressEvery) -eq 0) {
            $elapsed = [math]::Round(((Get-Date) - $start).TotalSeconds, 1)
            Write-Host "PROGRESS done=$done/$expectedCount ok=$ok skip=$skip fail=$fail elapsed_sec=$elapsed"
        }
    }
}
finally {
    if ($progressWriter) { $progressWriter.Dispose() }
    if ($progressStream) { $progressStream.Dispose() }
}

Remove-Item -Path $tempDir -Recurse -Force -ErrorAction SilentlyContinue

$end = Get-Date
$elapsedSec = [math]::Round(($end - $start).TotalSeconds, 2)

$docsResp = Invoke-RestMethod -Uri "$BaseUrl/api/v1/datasets/$datasetId/documents?page=1&page_size=1" -Method Get -Headers @{ Authorization = "Bearer $Token" }
$finalDocTotal = $docsResp.data.total

$result = [pscustomobject]@{
    dataset_id = $datasetId
    dataset_name = $DatasetName
    expected_law_txtgz_files = $expectedCount
    expected_law_txtgz_size_mb = $expectedTotalMb
    existing_docs_before = $docState.total
    uploaded_ok = $ok
    skipped_existing = $skip
    uploaded_fail = $fail
    metadata_ok = if ($IncludeMetadata) { $meta_ok } else { $null }
    metadata_fail = if ($IncludeMetadata) { $meta_fail } else { $null }
    final_dataset_doc_total = $finalDocTotal
    elapsed_sec = $elapsedSec
    progress_log_jsonl = $progressLog
    first_error = $firstError
}

Write-Host "INGEST_SUMMARY_JSON"
$result | ConvertTo-Json -Depth 5
