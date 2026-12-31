param(
    [int]$ProxyPort = 8082,
    [int]$WebPort = 8081,
    [int]$PortalPort = 8080,
    [string]$ViewFilter = "",
    [string]$MitmwebPath = "",
    [switch]$DisableIngest
)

$candidates = @()
if ($MitmwebPath -and $MitmwebPath.Trim().Length -gt 0) {
    $candidates += $MitmwebPath.Trim()
}
if ($env:MITMWEB_PATH -and $env:MITMWEB_PATH.Trim().Length -gt 0) {
    $candidates += $env:MITMWEB_PATH.Trim()
}
$cmd = Get-Command "mitmweb.exe" -ErrorAction SilentlyContinue
if ($cmd) {
    $candidates += $cmd.Source
}
if ($env:LOCALAPPDATA) {
    $candidates += (Join-Path $env:LOCALAPPDATA "blood-proxy\mitmproxy-venv\Scripts\mitmweb.exe")
}

$mitmweb = $null
foreach ($c in $candidates) {
    if (Test-Path -LiteralPath $c -PathType Leaf) {
        $mitmweb = $c
        break
    }
}
if (-not $mitmweb) {
    Write-Error "mitmweb.exe nao encontrado. Instale o mitmproxy (pip install mitmproxy) ou defina a variavel MITMWEB_PATH."
    exit 1
}

$baseDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$addon = Join-Path $baseDir "mitm_ingest.py"

$argsList = @(
    "--listen-host", "127.0.0.1",
    "--listen-port", "$ProxyPort",
    "--web-host", "127.0.0.1",
    "--web-port", "$WebPort"
)
if (-not $DisableIngest -and (Test-Path -LiteralPath $addon -PathType Leaf)) {
    $argsList += @("-s", $addon, "--set", "blood_ingest_url=http://127.0.0.1:$PortalPort/api/ingest")
}
if ($ViewFilter -and $ViewFilter.Trim().Length -gt 0) {
    $argsList += @("--set", "view_filter=$($ViewFilter.Trim())")
}

Write-Host "Iniciando mitmweb..."
Write-Host "  Executavel       : $mitmweb"
Write-Host "  Proxy HTTP/HTTPS : http://127.0.0.1:$ProxyPort"
Write-Host "  Interface Web    : http://127.0.0.1:$WebPort"
if (-not $DisableIngest -and (Test-Path -LiteralPath $addon -PathType Leaf)) {
    Write-Host "  Ingest portal    : http://127.0.0.1:$PortalPort/api/ingest"
}
if ($ViewFilter -and $ViewFilter.Trim().Length -gt 0) {
    Write-Host "  Filtro aplicado  : $($ViewFilter.Trim())"
}
Write-Host "  Certificado CA   : abra http://mitm.it pelo navegador configurado no proxy"
Write-Host ""

& $mitmweb @argsList
