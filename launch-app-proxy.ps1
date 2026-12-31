param(
    [Parameter(Mandatory = $true)]
    [string]$ExePath,
    [int]$ProxyPort = 8082,
    [string]$AppArgs = ""
)

$ErrorActionPreference = "Stop"

$cleanPath = $ExePath.Trim().Trim('"')
if (-not $cleanPath.ToLowerInvariant().EndsWith(".exe")) {
    Write-Error "O caminho precisa apontar para um arquivo .exe: $cleanPath"
    exit 2
}
if (-not (Test-Path -LiteralPath $cleanPath -PathType Leaf)) {
    Write-Error "Executavel nao encontrado: $cleanPath"
    exit 2
}

$proxyUrl = "http://127.0.0.1:$ProxyPort"
$caPem = Join-Path $env:USERPROFILE ".mitmproxy\mitmproxy-ca-cert.pem"

# Configura variaveis de proxy/CA apenas para o processo filho (nao altera o Windows globalmente)
$env:HTTP_PROXY = $proxyUrl
$env:HTTPS_PROXY = $proxyUrl
$env:ALL_PROXY = $proxyUrl
$env:http_proxy = $proxyUrl
$env:https_proxy = $proxyUrl
$env:all_proxy = $proxyUrl
if (Test-Path -LiteralPath $caPem) {
    $env:SSL_CERT_FILE = $caPem
    $env:REQUESTS_CA_BUNDLE = $caPem
    $env:NODE_EXTRA_CA_CERTS = $caPem
}

$name = [System.IO.Path]::GetFileName($cleanPath).ToLowerInvariant()
$isChromium = $name -in @("chrome.exe", "msedge.exe", "brave.exe", "chromium.exe", "opera.exe", "vivaldi.exe")

$argList = @()
if ($isChromium) {
    $safeName = $name -replace '\.exe$', ''
    $profileBase = if ($env:BLOOD_PROXY_PROFILE_DIR) { $env:BLOOD_PROXY_PROFILE_DIR } else { $env:TEMP }
    $profileDir = Join-Path $profileBase "blood-proxy-app-profile-$safeName"
    New-Item -ItemType Directory -Force -Path $profileDir | Out-Null
    $argList += @(
        "--user-data-dir=$profileDir",
        "--proxy-server=$proxyUrl",
        "--proxy-bypass-list=<-loopback>",
        "--no-first-run",
        "--no-default-browser-check"
    )
}
if ($AppArgs -and $AppArgs.Trim().Length -gt 0) {
    $argList += $AppArgs.Trim()
}

Write-Host "Iniciando aplicativo com proxy $proxyUrl"
Write-Host "  EXE      : $cleanPath"
Write-Host "  Chromium : $isChromium"
if (Test-Path -LiteralPath $caPem) {
    Write-Host "  CA Cert  : $caPem"
}

if ($argList.Count -gt 0) {
    Start-Process -FilePath $cleanPath -ArgumentList $argList | Out-Null
} else {
    Start-Process -FilePath $cleanPath | Out-Null
}
