param(
    [Parameter(Mandatory = $true)]
    [ValidateSet("mitmweb", "chrome", "app")]
    [string]$Action,
    [int]$ProxyPort = 8082,
    [int]$WebPort = 8081,
    [int]$PortalPort = 8080,
    [string]$Url = "http://mitm.it",
    [string]$ViewFilter = "",
    [string]$ExePath = "",
    [string]$AppArgs = ""
)

$ErrorActionPreference = "Stop"
$baseDir = Split-Path -Parent $MyInvocation.MyCommand.Path

switch ($Action) {
    "mitmweb" {
        $script = Join-Path $baseDir "start-mitmweb.ps1"
        if (-not (Test-Path -LiteralPath $script)) {
            Write-Error "Script nao encontrado: $script"
            exit 2
        }
        $argList = @("-NoProfile", "-File", $script, "-ProxyPort", "$ProxyPort", "-WebPort", "$WebPort", "-PortalPort", "$PortalPort")
        if ($ViewFilter -and $ViewFilter.Trim().Length -gt 0) {
            $argList += @("-ViewFilter", $ViewFilter.Trim())
        }
        Start-Process -FilePath "pwsh.exe" -ArgumentList $argList | Out-Null
        Write-Output "mitmweb iniciado (proxy 127.0.0.1:$ProxyPort, UI 127.0.0.1:$WebPort)"
    }
    "chrome" {
        $script = Join-Path $baseDir "start-chrome-proxy.ps1"
        if (-not (Test-Path -LiteralPath $script)) {
            Write-Error "Script nao encontrado: $script"
            exit 2
        }
        $targetUrl = if ($Url -and $Url.Trim().Length -gt 0) { $Url.Trim() } else { "http://mitm.it" }
        Start-Process -FilePath "pwsh.exe" -ArgumentList @("-NoProfile", "-File", $script, "-Url", $targetUrl, "-ProxyPort", "$ProxyPort") -WindowStyle Hidden | Out-Null
        Write-Output "Chrome isolado iniciado em $targetUrl via proxy 127.0.0.1:$ProxyPort"
    }
    "app" {
        $script = Join-Path $baseDir "launch-app-proxy.ps1"
        if (-not (Test-Path -LiteralPath $script)) {
            Write-Error "Script nao encontrado: $script"
            exit 2
        }
        $cleanExe = $ExePath.Trim().Trim('"')
        if (-not $cleanExe.ToLowerInvariant().EndsWith(".exe")) {
            Write-Error "O caminho precisa terminar em .exe"
            exit 2
        }
        if (-not (Test-Path -LiteralPath $cleanExe -PathType Leaf)) {
            Write-Error "Executavel nao encontrado: $cleanExe"
            exit 2
        }
        $argList = @("-NoProfile", "-File", $script, "-ExePath", $cleanExe, "-ProxyPort", "$ProxyPort")
        if ($AppArgs -and $AppArgs.Trim().Length -gt 0) {
            $argList += @("-AppArgs", $AppArgs.Trim())
        }
        $out = & pwsh.exe @argList 2>&1
        if ($LASTEXITCODE -ne 0) {
            Write-Error ($out | Out-String)
            exit $LASTEXITCODE
        }
        Write-Output "Aplicativo iniciado: $cleanExe (proxy 127.0.0.1:$ProxyPort)"
    }
}
