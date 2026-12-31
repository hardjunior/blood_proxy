param(
    [string]$Url = "http://mitm.it",
    [int]$ProxyPort = 8082,
    [string]$ProfileDir = ""
)

$chromeCandidates = @(
    "C:\Program Files\Google\Chrome\Application\chrome.exe",
    "C:\Program Files (x86)\Google\Chrome\Application\chrome.exe",
    (Join-Path $env:LOCALAPPDATA "Google\Chrome\Application\chrome.exe")
)
$chrome = $null
foreach ($c in $chromeCandidates) {
    if ($c -and (Test-Path -LiteralPath $c -PathType Leaf)) {
        $chrome = $c
        break
    }
}
if (-not $chrome) {
    Write-Error "Google Chrome nao encontrado."
    exit 1
}

if (-not $ProfileDir -or $ProfileDir.Trim().Length -eq 0) {
    if ($env:BLOOD_PROXY_PROFILE_DIR) {
        $ProfileDir = $env:BLOOD_PROXY_PROFILE_DIR
    } else {
        $ProfileDir = Join-Path $env:TEMP "blood-proxy-chrome-profile"
    }
}

New-Item -ItemType Directory -Force -Path $ProfileDir | Out-Null

Write-Host "Abrindo Chrome isolado usando proxy http://127.0.0.1:$ProxyPort ..."
Write-Host "  Perfil isolado : $ProfileDir"
Write-Host "  URL inicial    : $Url"
Write-Host ""
Write-Host "Obs.: seu perfil normal do Chrome e o proxy do Windows nao sao alterados."

Start-Process -FilePath $chrome -ArgumentList @(
    "--user-data-dir=$ProfileDir",
    "--proxy-server=http://127.0.0.1:$ProxyPort",
    "--proxy-bypass-list=<-loopback>",
    "--no-first-run",
    "--no-default-browser-check",
    $Url
)
