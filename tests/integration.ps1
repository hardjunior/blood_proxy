<#
.SYNOPSIS
    Deterministic end-to-end integration test suite for blood_proxy.exe.
#>
[CmdletBinding()]
param(
    [string]$ExePath = "blood_proxy.exe",
    [int]$ProxyPort = 18100,
    [int]$UpstreamPort = 18101
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$repoRoot = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
if (-not [System.IO.Path]::IsPathRooted($ExePath)) {
    $ExePath = Join-Path $repoRoot $ExePath
}
if (-not (Test-Path -LiteralPath $ExePath)) {
    throw "Executable not found: $ExePath"
}

$tmpDir = Join-Path $env:TEMP ("blood-proxy-it-" + [guid]::NewGuid().ToString("N").Substring(0, 8))
New-Item -ItemType Directory -Force -Path $tmpDir | Out-Null

$readyFile = Join-Path $tmpDir "mock.ready"
$mockScript = Join-Path $tmpDir "mock_server.ps1"
$histFile = Join-Path $tmpDir "history.jsonl"
$colFile = Join-Path $tmpDir "collections.json"
$sampleReq = Join-Path $tmpDir "sample.http"
$binOut = Join-Path $tmpDir "resp.bin"

$mockCode = @"
`$listener = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, $UpstreamPort)
`$listener.Start()
Set-Content -LiteralPath '$readyFile' -Value 'ready'
try {
    while (`$true) {
        `$c = `$listener.AcceptTcpClient()
        try {
            `$s = `$c.GetStream()
            `$buf = New-Object byte[] 4096
            `$n = `$s.Read(`$buf, 0, `$buf.Length)
            if (`$n -le 0) { continue }
            `$req = [System.Text.Encoding]::ASCII.GetString(`$buf, 0, `$n)
            `$first = (`$req -split "`r`n")[0]
            if (`$first -match "/shutdown") {
                `$b = [System.Text.Encoding]::ASCII.GetBytes("bye")
                `$h = [System.Text.Encoding]::ASCII.GetBytes("HTTP/1.1 200 OK`r`nContent-Length: 3`r`nConnection: close`r`n`r`n")
                `$s.Write(`$h, 0, `$h.Length); `$s.Write(`$b, 0, `$b.Length); `$s.Flush()
                break
            } elseif (`$first -match "/v1") {
                `$b = [System.Text.Encoding]::ASCII.GetBytes("alpha`nshared line")
                `$h = [System.Text.Encoding]::ASCII.GetBytes("HTTP/1.1 200 OK`r`nContent-Type: text/plain`r`nContent-Length: `$(`$b.Length)`r`nConnection: close`r`n`r`n")
                `$s.Write(`$h, 0, `$h.Length); `$s.Write(`$b, 0, `$b.Length)
            } elseif (`$first -match "/v2") {
                `$b = [System.Text.Encoding]::ASCII.GetBytes("beta`nshared line`nextra")
                `$h = [System.Text.Encoding]::ASCII.GetBytes("HTTP/1.1 200 OK`r`nContent-Type: text/plain`r`nX-Ver: 2`r`nContent-Length: `$(`$b.Length)`r`nConnection: close`r`n`r`n")
                `$s.Write(`$h, 0, `$h.Length); `$s.Write(`$b, 0, `$b.Length)
            } elseif (`$first -match "/chunked") {
                `$r = [System.Text.Encoding]::ASCII.GetBytes("HTTP/1.1 200 OK`r`nTransfer-Encoding: chunked`r`nContent-Type: text/plain`r`nConnection: close`r`n`r`n5`r`nhello`r`n6`r`n world`r`n0`r`n`r`n")
                `$s.Write(`$r, 0, `$r.Length)
            } elseif (`$first -match "/binary") {
                `$b = [byte[]](0x89, 0x50, 0x4E, 0x47, 0xFF, 0x00, 0xFE, 0xAB)
                `$h = [System.Text.Encoding]::ASCII.GetBytes("HTTP/1.1 200 OK`r`nContent-Type: application/octet-stream`r`nContent-Length: `$(`$b.Length)`r`nConnection: close`r`n`r`n")
                `$s.Write(`$h, 0, `$h.Length); `$s.Write(`$b, 0, `$b.Length)
            } elseif (`$first -match "/slow") {
                Start-Sleep -Milliseconds 300
                `$b = [System.Text.Encoding]::ASCII.GetBytes("slow-ok")
                `$h = [System.Text.Encoding]::ASCII.GetBytes("HTTP/1.1 200 OK`r`nContent-Length: `$(`$b.Length)`r`nConnection: close`r`n`r`n")
                `$s.Write(`$h, 0, `$h.Length); `$s.Write(`$b, 0, `$b.Length)
            } else {
                `$b = [System.Text.Encoding]::ASCII.GetBytes("ok")
                `$h = [System.Text.Encoding]::ASCII.GetBytes("HTTP/1.1 200 OK`r`nContent-Length: 2`r`nConnection: close`r`n`r`n")
                `$s.Write(`$h, 0, `$h.Length); `$s.Write(`$b, 0, `$b.Length)
            }
            `$s.Flush()
        } finally {
            `$c.Close()
        }
    }
} finally {
    `$listener.Stop()
}
"@
[System.IO.File]::WriteAllText($mockScript, $mockCode)
[System.IO.File]::WriteAllText($sampleReq, "GET http://127.0.0.1:$UpstreamPort/v1 HTTP/1.1`r`nHost: 127.0.0.1:$UpstreamPort`r`nX-Test: it`r`n`r`n")

$passed = 0
function Assert-True {
    param([bool]$Cond, [string]$Name, [string]$Detail = "")
    if (-not $Cond) {
        throw "FAIL: $Name $(if ($Detail) { "($Detail)" })"
    }
    $script:passed += 1
    Write-Host "  [ok] $Name"
}

$upstream = $null
$proxy = $null
try {
    $upstream = Start-Process pwsh -ArgumentList "-NoProfile", "-File", $mockScript -PassThru -WindowStyle Hidden
    for ($w = 0; $w -lt 40; $w++) { if (Test-Path -LiteralPath $readyFile) { break }; Start-Sleep -Milliseconds 100 }
    Assert-True (Test-Path -LiteralPath $readyFile) "Mock HTTP server started"

    $proxy = Start-Process $ExePath -ArgumentList "proxy", "$ProxyPort", "--no-open", "--workers", "4", "--timeout-ms", "5000", "--history-file", $histFile, "--collections-file", $colFile -WorkingDirectory $repoRoot -PassThru -WindowStyle Hidden
    Start-Sleep -Milliseconds 600

    # 1. Portal & status
    $html = curl.exe -sS --max-time 5 "http://127.0.0.1:$ProxyPort/"
    Assert-True ($html -match "blood_proxy - Portal") "GET / serves portal HTML"
    $st = (curl.exe -sS --max-time 5 "http://127.0.0.1:$ProxyPort/api/status") | ConvertFrom-Json
    Assert-True ($st.workers -eq 4 -and $st.upstream_timeout_ms -eq 5000 -and $st.mitm_script_ready -and $st.history_persistent -and $st.collections_persistent) "/api/status reports Phase 2/3 config"

    # 2. HTTP forwarding & diff targets
    $r1 = curl.exe -sS --max-time 5 --proxy "http://127.0.0.1:$ProxyPort" "http://127.0.0.1:$UpstreamPort/v1"
    $r2 = curl.exe -sS --max-time 5 --proxy "http://127.0.0.1:$ProxyPort" "http://127.0.0.1:$UpstreamPort/v2"
    Assert-True (($r1 -match "alpha") -and ($r2 -match "beta")) "Proxy forwards /v1 and /v2"

    # 3. Chunked decoding
    $chResp = curl.exe -sS -i --max-time 5 --proxy "http://127.0.0.1:$ProxyPort" "http://127.0.0.1:$UpstreamPort/chunked"
    $chText = $chResp -join "`n"
    Assert-True (($chText -match "X-Blood-Decoded-Chunked: true") -and ($chText -match "Content-Length: 11") -and ($chText -match "hello world")) "Chunked response decoded cleanly"

    # 4. Binary safety
    curl.exe -sS --max-time 5 --proxy "http://127.0.0.1:$ProxyPort" "http://127.0.0.1:$UpstreamPort/binary" -o $binOut
    $got = [System.IO.File]::ReadAllBytes($binOut)
    $hex = ($got | ForEach-Object { "{0:X2}" -f $_ }) -join " "
    Assert-True ($hex -eq "89 50 4E 47 FF 00 FE AB") "Binary response preserved byte-for-byte" $hex

    # 5. CONNECT rejected with 501
    $prevErr = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    $connOut = curl.exe -sS --max-time 5 --proxy "http://127.0.0.1:$ProxyPort" "https://example.com/" 2>&1 | Out-String
    $ErrorActionPreference = $prevErr
    Assert-True ($connOut -match "501") "CONNECT returns 501 Not Implemented"

    # 6. Repeater API
    $repBody = @{ host = "127.0.0.1"; port = $UpstreamPort; timeout_ms = 5000; raw_request = "GET /chunked HTTP/1.1`r`nHost: 127.0.0.1:$UpstreamPort`r`n`r`n" } | ConvertTo-Json -Compress
    $rep = (curl.exe -sS --max-time 5 -X POST -H "Content-Type: application/json" --data-raw $repBody "http://127.0.0.1:$ProxyPort/api/repeater/send") | ConvertFrom-Json
    Assert-True ($rep.ok -and $rep.status -eq 200 -and $rep.decoded_chunked) "POST /api/repeater/send succeeded"

    # 7. Filtered history & curl export & diff
    $filtered = (curl.exe -sS --max-time 5 "http://127.0.0.1:$ProxyPort/history.json?host=127.0.0.1&method=GET&status=2xx&q=%2Fv1") | ConvertFrom-Json
    Assert-True ($filtered.Count -eq 1 -and $filtered[0].target -eq "/v1") "Combined /history.json filter matches /v1 only"
    $curlApi = (curl.exe -sS --max-time 5 "http://127.0.0.1:$ProxyPort/api/curl?id=1") | ConvertFrom-Json
    Assert-True ($curlApi.ok -and $curlApi.command -match "curl\.exe -i -X GET") "GET /api/curl?id=1 returns curl command"
    $curlCli = & $ExePath curl $sampleReq
    Assert-True ($curlCli -match "X-Test: it") "CLI curl exports headers"
    $diff = (curl.exe -sS --max-time 5 "http://127.0.0.1:$ProxyPort/api/diff?left=1&right=2") | ConvertFrom-Json
    Assert-True ($diff.ok -and $diff.add_count -gt 0 -and $diff.del_count -gt 0 -and $diff.same_count -gt 0) "GET /api/diff computes LCS diff"

    # 8. Collections + restart persistence
    $saveBody = @{ name = "Saved v1"; host = "127.0.0.1"; port = $UpstreamPort; raw_request = "GET /v1 HTTP/1.1`r`nHost: 127.0.0.1:$UpstreamPort`r`n`r`n" } | ConvertTo-Json -Compress
    $saved = (curl.exe -sS --max-time 5 -X POST -H "Content-Type: application/json" --data-raw $saveBody "http://127.0.0.1:$ProxyPort/api/collections/save") | ConvertFrom-Json
    Assert-True ($saved.ok -and $saved.id -eq 1) "POST /api/collections/save persisted #1"

    Stop-Process -Id $proxy.Id -Force -ErrorAction SilentlyContinue
    Start-Sleep -Milliseconds 350
    $proxy = Start-Process $ExePath -ArgumentList "proxy", "$ProxyPort", "--no-open", "--history-file", $histFile, "--collections-file", $colFile -WorkingDirectory $repoRoot -PassThru -WindowStyle Hidden
    Start-Sleep -Milliseconds 550
    $st2 = (curl.exe -sS --max-time 5 "http://127.0.0.1:$ProxyPort/api/status") | ConvertFrom-Json
    Assert-True ($st2.captured_count -ge 6) "History JSONL persisted across restart" "count=$($st2.captured_count)"
    $cols2 = (curl.exe -sS --max-time 5 "http://127.0.0.1:$ProxyPort/api/collections") | ConvertFrom-Json
    Assert-True ($cols2.Count -eq 1 -and $cols2[0].name -eq "Saved v1") "Collections JSON persisted across restart"

    $del = (curl.exe -sS --max-time 5 -X POST -H "Content-Type: application/json" --data-raw '{"id":1}' "http://127.0.0.1:$ProxyPort/api/collections/delete") | ConvertFrom-Json
    Assert-True ($del.ok) "POST /api/collections/delete removed #1"

    # 9. Security validation & CLI decode
    $badApp = (curl.exe -sS --max-time 5 "http://127.0.0.1:$ProxyPort/api/launch-app?exe=nope.bat") | ConvertFrom-Json
    Assert-True (-not $badApp.ok) "/api/launch-app rejects non-.exe"
    $b64 = & $ExePath decode base64-enc "phase4"
    $dec = & $ExePath decode base64-dec $b64
    Assert-True ($dec -eq "phase4") "CLI decode base64 roundtrip"

    # 10. Unified ingest API (mitm_ingest.py / extension) + history delete & clear
    $ingBody = @{
        method = "POST"
        host = "example.org"
        port = 443
        target = "/api/ingested"
        status = 201
        req_bytes = 90
        resp_bytes = 42
        is_binary = $false
        decoded_chunked = $false
        raw_request = "POST https://example.org:443/api/ingested HTTP/1.1`r`nHost: example.org`r`n`r`n{}"
        raw_response = "HTTP/1.1 201 Created`r`nContent-Type: application/json`r`n`r`n{`"ok`":true}"
    } | ConvertTo-Json -Compress
    $ing = (curl.exe -sS --max-time 5 -X POST -H "Content-Type: application/json" --data-raw $ingBody "http://127.0.0.1:$ProxyPort/api/ingest") | ConvertFrom-Json
    Assert-True ($ing.ok -and $ing.id -gt 0) "POST /api/ingest recorded HTTPS flow"
    $stIng = (curl.exe -sS --max-time 5 "http://127.0.0.1:$ProxyPort/api/status") | ConvertFrom-Json
    Assert-True ($null -ne $stIng.ca_cert_trusted) "/api/status includes ca_cert_trusted field"
    $delEntry = (curl.exe -sS --max-time 5 -X POST -H "Content-Type: application/json" --data-raw (@{ id = $ing.id } | ConvertTo-Json -Compress) "http://127.0.0.1:$ProxyPort/api/history/delete") | ConvertFrom-Json
    Assert-True ($delEntry.ok) "POST /api/history/delete removed ingested entry"
    $clr = (curl.exe -sS --max-time 5 -X POST "http://127.0.0.1:$ProxyPort/api/history/clear") | ConvertFrom-Json
    $afterClr = @((curl.exe -sS --max-time 5 "http://127.0.0.1:$ProxyPort/history.json") | ConvertFrom-Json)
    Assert-True ($clr.ok -and $afterClr.Count -eq 0) "POST /api/history/clear emptied history"

    Write-Host "Integration suite passed: $passed/$passed assertions."
} finally {
    if ($proxy -and -not $proxy.HasExited) { Stop-Process -Id $proxy.Id -Force -ErrorAction SilentlyContinue }
    try { curl.exe -sS --max-time 2 "http://127.0.0.1:$UpstreamPort/shutdown" | Out-Null } catch {}
    if ($upstream -and -not $upstream.HasExited) { Stop-Process -Id $upstream.Id -Force -ErrorAction SilentlyContinue }
    Remove-Item -Recurse -Force -LiteralPath $tmpDir -ErrorAction SilentlyContinue
}
