<#
.SYNOPSIS
    Packages a Windows release ZIP and SHA256SUMS.txt for blood_proxy.
#>
[CmdletBinding()]
param(
    [string]$ExePath = "blood_proxy.exe",
    [string]$OutputDir = "dist"
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$repoRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
Set-Location -LiteralPath $repoRoot

$pkgText = Get-Content -LiteralPath "package.blood" -Raw
$verMatch = [regex]::Match($pkgText, 'version:\s*"([^"]+)"')
$version = if ($verMatch.Success) { $verMatch.Groups[1].Value } else { "0.1.0" }

if (-not (Test-Path -LiteralPath $ExePath)) {
    throw "Executable not found: $ExePath (build it first with .\orchestrator.ps1 -Stage build)"
}

$bundleName = "blood_proxy-$version-windows-x86_64"
$distRoot = Join-Path $repoRoot $OutputDir
$stageDir = Join-Path $distRoot $bundleName
$zipPath = Join-Path $distRoot "$bundleName.zip"
$shaPath = Join-Path $distRoot "SHA256SUMS.txt"

if (Test-Path -LiteralPath $stageDir) { Remove-Item -Recurse -Force -LiteralPath $stageDir }
if (Test-Path -LiteralPath $zipPath) { Remove-Item -Force -LiteralPath $zipPath }
New-Item -ItemType Directory -Force -Path $stageDir | Out-Null

$copyFiles = @(
    $ExePath,
    "README.md",
    "LICENSE",
    "mitm_ingest.py",
    "start-mitmweb.ps1",
    "start-chrome-proxy.ps1",
    "launch-app-proxy.ps1",
    "portal-actions.ps1"
)
foreach ($f in $copyFiles) {
    Copy-Item -LiteralPath $f -Destination $stageDir
}
Copy-Item -Recurse -LiteralPath "docs" -Destination (Join-Path $stageDir "docs")
Copy-Item -Recurse -LiteralPath "specs" -Destination (Join-Path $stageDir "specs")
Copy-Item -Recurse -LiteralPath "extension" -Destination (Join-Path $stageDir "extension")

Compress-Archive -Path $stageDir -DestinationPath $zipPath -Force
$hash = (Get-FileHash -Algorithm SHA256 -LiteralPath $zipPath).Hash.ToLowerInvariant()
$zipFile = [System.IO.Path]::GetFileName($zipPath)
Set-Content -LiteralPath $shaPath -Value "$hash  $zipFile" -Encoding ascii

$sizeKB = [math]::Round((Get-Item -LiteralPath $zipPath).Length / 1KB, 1)
Write-Host "  [ok] Packaged $zipPath ($sizeKB KB)"
Write-Host "  [ok] SHA-256: $hash"
