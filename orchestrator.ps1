<#
.SYNOPSIS
    Project orchestrator for blood_proxy.

.DESCRIPTION
    Centralizes toolchain checks, hygiene audits, PowerShell validation, Blood
    static checks/tests/lint, native Windows build, and live smoke testing.

.EXAMPLE
    .\orchestrator.ps1
    .\orchestrator.ps1 -Stage status
    .\orchestrator.ps1 -Stage build
    .\orchestrator.ps1 -Stage smoke -SmokePort 18080
#>
[CmdletBinding()]
param(
    [ValidateSet("pipeline", "full", "status", "audit", "scripts", "analyze", "check", "test", "lint", "build", "smoke", "integration", "package")]
    [string]$Stage = "pipeline",
    [int]$SmokePort = 18080,
    [string]$OutputExe = "blood_proxy.exe"
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
Set-Location -LiteralPath $RepoRoot

function Write-Section {
    param([string]$Title)
    Write-Host ""
    Write-Host "=== $Title ===" -ForegroundColor Cyan
}

function Ensure-BloodPath {
    if (-not (Get-Command "blood" -ErrorAction SilentlyContinue)) {
        $candidate = Join-Path $env:LOCALAPPDATA "Programs\Blood\bin"
        if (Test-Path -LiteralPath (Join-Path $candidate "blood.exe")) {
            $env:Path = "$candidate;$env:Path"
        }
    }
    if (-not (Get-Command "blood" -ErrorAction SilentlyContinue)) {
        throw "blood.exe nao encontrado no PATH nem em %LOCALAPPDATA%\Programs\Blood\bin"
    }
}

function Run-StageStatus {
    Write-Section "Toolchain & Repo Status"
    $tools = @("blood", "clang", "lld-link", "pwsh", "git", "curl.exe")
    foreach ($t in $tools) {
        $c = Get-Command $t -ErrorAction SilentlyContinue
        if ($c) {
            Write-Host "  [ok]   $t -> $($c.Source)"
        } else {
            Write-Host "  [warn] $t -> not found on PATH"
        }
    }
    if ($env:BLOOD_CC) { Write-Host "  [env]  BLOOD_CC = $env:BLOOD_CC" }
    if ($env:MITMWEB_PATH) { Write-Host "  [env]  MITMWEB_PATH = $env:MITMWEB_PATH" }
    $caCer = if ($env:USERPROFILE) { Join-Path $env:USERPROFILE ".mitmproxy\mitmproxy-ca-cert.cer" } else { "" }
    Write-Host "  [info] mitmproxy CA cert exists: $(if ($caCer) { Test-Path -LiteralPath $caCer } else { $false })"
    if (Test-Path -LiteralPath ".git") {
        $branch = git rev-parse --abbrev-ref HEAD
        $dirty = @(git status --short)
        Write-Host "  [git]  branch=$branch modified=$($dirty.Count)"
    }
}

function Run-StageAudit {
    Write-Section "Hygiene Audit (no personal paths or secrets)"
    $pattern = 'C:\\Users\\[^\\"]+|D:\\Tools|ghp_[A-Za-z0-9]{20,}|BEGIN [A-Z ]*PRIVATE KEY'
    if ($env:BLOOD_PROXY_AUDIT_DENY) {
        $pattern = "$pattern|$($env:BLOOD_PROXY_AUDIT_DENY)"
    }
    $files = @(Get-ChildItem -Recurse -File | Where-Object {
        $_.FullName -notmatch '\\\.git\\' -and
        $_.FullName -notmatch '\\\.blood\\' -and
        $_.Extension -notin @('.exe', '.dll', '.png', '.jpg', '.pdb', '.lib', '.obj') -and
        $_.Name -ne 'orchestrator.ps1'
    })
    $hits = @($files | Select-String -Pattern $pattern -ErrorAction SilentlyContinue)
    if ($hits.Count -gt 0) {
        foreach ($h in $hits) {
            Write-Host "  [fail] $($h.Filename):$($h.LineNumber): $($h.Line)" -ForegroundColor Red
        }
        throw "Audit failed with $($hits.Count) hit(s)."
    }
    Write-Host "  [ok] Scanned $($files.Count) text files: 0 findings."
}

function Run-StageScripts {
    Write-Section "PowerShell Syntax Validation"
    $scripts = @(Get-ChildItem -Recurse -Filter "*.ps1" -File | Where-Object { $_.FullName -notmatch '\\dist\\' })
    $totalErrors = 0
    foreach ($s in $scripts) {
        $errs = $null
        [void][System.Management.Automation.Language.Parser]::ParseFile($s.FullName, [ref]$null, [ref]$errs)
        if ($errs.Count -gt 0) {
            Write-Host "  [fail] $($s.Name): $($errs.Count) syntax error(s)" -ForegroundColor Red
            $totalErrors += $errs.Count
        } else {
            Write-Host "  [ok]   $($s.Name)"
        }
    }
    if ($totalErrors -gt 0) {
        throw "PowerShell syntax check failed ($totalErrors errors)."
    }
    $manifestPath = Join-Path $RepoRoot "extension\manifest.json"
    if (Test-Path -LiteralPath $manifestPath) {
        $null = (Get-Content -LiteralPath $manifestPath -Raw) | ConvertFrom-Json
        Write-Host "  [ok]   extension/manifest.json"
    }
    $pyAddon = Join-Path $RepoRoot "mitm_ingest.py"
    if ((Test-Path -LiteralPath $pyAddon) -and (Get-Command "python" -ErrorAction SilentlyContinue)) {
        & python -m py_compile $pyAddon
        if ($LASTEXITCODE -ne 0) { throw "Python syntax check failed for mitm_ingest.py" }
        Write-Host "  [ok]   mitm_ingest.py"
    }
}

function Run-StageAnalyze {
    Write-Section "PowerShell Static Analysis (PSScriptAnalyzer)"
    if (-not (Get-Module -ListAvailable -Name PSScriptAnalyzer)) {
        Write-Host "  [skip] PSScriptAnalyzer not installed locally (install with: Install-Module PSScriptAnalyzer -Scope CurrentUser)"
        return
    }
    Import-Module PSScriptAnalyzer -ErrorAction Stop
    $scripts = @(Get-ChildItem -Recurse -Filter "*.ps1" -File | Where-Object { $_.FullName -notmatch '\\dist\\' })
    $findings = @()
    foreach ($s in $scripts) {
        $findings += Invoke-ScriptAnalyzer -Path $s.FullName -Severity Error
    }
    if ($findings.Count -gt 0) {
        $findings | Format-Table ScriptName, Line, RuleName, Message -AutoSize
        throw "PSScriptAnalyzer reported $($findings.Count) error(s)."
    }
    Write-Host "  [ok] Analyzed $($scripts.Count) PowerShell scripts: 0 errors."
}

function Run-StageIntegration {
    Write-Section "End-to-End Integration Tests (tests/integration.ps1)"
    $script = Join-Path $RepoRoot "tests\integration.ps1"
    & pwsh -NoProfile -File $script -ExePath $OutputExe
    if ($LASTEXITCODE -ne 0) { throw "Integration tests failed (exit $LASTEXITCODE)" }
}

function Run-StagePackage {
    Write-Section "Windows Release Packaging (package-release.ps1)"
    $script = Join-Path $RepoRoot "package-release.ps1"
    & pwsh -NoProfile -File $script -ExePath $OutputExe
    if ($LASTEXITCODE -ne 0) { throw "Release packaging failed (exit $LASTEXITCODE)" }
}

function Run-StageCheck {
    Write-Section "blood check"
    Ensure-BloodPath
    & blood check
    if ($LASTEXITCODE -ne 0) { throw "blood check failed (exit $LASTEXITCODE)" }
}

function Run-StageTest {
    Write-Section "blood test --engine vm"
    Ensure-BloodPath
    & blood test --engine vm
    if ($LASTEXITCODE -ne 0) { throw "blood test failed (exit $LASTEXITCODE)" }
}

function Run-StageLint {
    Write-Section "blood lint"
    Ensure-BloodPath
    & blood lint
    if ($LASTEXITCODE -ne 0) { throw "blood lint failed (exit $LASTEXITCODE)" }
}

function Run-StageBuild {
    Write-Section "blood build -o $OutputExe"
    Ensure-BloodPath
    & blood build -o $OutputExe
    if ($LASTEXITCODE -ne 0) { throw "blood build failed (exit $LASTEXITCODE)" }
    $info = Get-Item -LiteralPath $OutputExe
    Write-Host "  [ok] Built $($info.Name) ($([math]::Round($info.Length / 1KB, 1)) KB)"
}

function Run-StageSmoke {
    Write-Section "Smoke Test ($OutputExe on 127.0.0.1:$SmokePort)"
    $exePath = Join-Path $RepoRoot $OutputExe
    if (-not (Test-Path -LiteralPath $exePath)) {
        throw "Executable not found: $exePath (run -Stage build first)"
    }
    $proc = Start-Process -FilePath $exePath -ArgumentList "proxy", "$SmokePort", "--no-open", "--no-persist" -WorkingDirectory $RepoRoot -PassThru -WindowStyle Hidden
    try {
        Start-Sleep -Milliseconds 650
        $html = curl.exe -sS --max-time 5 "http://127.0.0.1:$SmokePort/"
        if ($html -notmatch 'blood_proxy - Portal') {
            throw "Portal HTML check failed."
        }
        Write-Host "  [ok] GET / served portal HTML"

        $statusRaw = curl.exe -sS --max-time 5 "http://127.0.0.1:$SmokePort/api/status"
        $statusObj = $statusRaw | ConvertFrom-Json
        if ($statusObj.blood_proxy_port -ne $SmokePort -or -not $statusObj.mitm_script_ready) {
            throw "Unexpected /api/status payload: $statusRaw"
        }
        Write-Host "  [ok] GET /api/status valid (mitm_script_ready=$($statusObj.mitm_script_ready))"

        $histRaw = curl.exe -sS --max-time 5 "http://127.0.0.1:$SmokePort/history.json?host=example.com&method=GET"
        if ($histRaw.Trim() -ne "[]") {
            throw "Expected empty filtered history on fresh start, got: $histRaw"
        }
        Write-Host "  [ok] GET /history.json filter returned []"

        $badApp = (curl.exe -sS --max-time 5 "http://127.0.0.1:$SmokePort/api/launch-app?exe=invalid.bat") | ConvertFrom-Json
        if ($badApp.ok -ne $false) {
            throw "Expected non-.exe path to be rejected."
        }
        Write-Host "  [ok] GET /api/launch-app rejected non-.exe path"
    } finally {
        if ($proc -and -not $proc.HasExited) {
            Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue
        }
    }
}

$results = [System.Collections.Generic.List[object]]::new()
function Invoke-Step {
    param([string]$Name, [scriptblock]$Body)
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    try {
        & $Body
        $sw.Stop()
        $results.Add([pscustomobject]@{ Stage = $Name; Status = "PASS"; Ms = $sw.ElapsedMilliseconds })
    } catch {
        $sw.Stop()
        $results.Add([pscustomobject]@{ Stage = $Name; Status = "FAIL"; Ms = $sw.ElapsedMilliseconds })
        throw
    }
}

try {
    switch ($Stage) {
        "status"   { Invoke-Step "status"   { Run-StageStatus } }
        "audit"    { Invoke-Step "audit"    { Run-StageAudit } }
        "scripts"     { Invoke-Step "scripts"     { Run-StageScripts } }
        "analyze"     { Invoke-Step "analyze"     { Run-StageAnalyze } }
        "check"       { Invoke-Step "check"       { Run-StageCheck } }
        "test"        { Invoke-Step "test"        { Run-StageTest } }
        "lint"        { Invoke-Step "lint"        { Run-StageLint } }
        "build"       { Invoke-Step "build"       { Run-StageBuild } }
        "smoke"       { Invoke-Step "smoke"       { Run-StageSmoke } }
        "integration" { Invoke-Step "integration" { Run-StageIntegration } }
        "package"     { Invoke-Step "package"     { Run-StagePackage } }
        "pipeline" {
            Invoke-Step "audit"   { Run-StageAudit }
            Invoke-Step "scripts" { Run-StageScripts }
            Invoke-Step "check"   { Run-StageCheck }
            Invoke-Step "test"    { Run-StageTest }
            Invoke-Step "lint"    { Run-StageLint }
            Invoke-Step "build"   { Run-StageBuild }
            Invoke-Step "smoke"   { Run-StageSmoke }
        }
        "full" {
            Invoke-Step "audit"       { Run-StageAudit }
            Invoke-Step "scripts"     { Run-StageScripts }
            Invoke-Step "analyze"     { Run-StageAnalyze }
            Invoke-Step "check"       { Run-StageCheck }
            Invoke-Step "test"        { Run-StageTest }
            Invoke-Step "lint"        { Run-StageLint }
            Invoke-Step "build"       { Run-StageBuild }
            Invoke-Step "smoke"       { Run-StageSmoke }
            Invoke-Step "integration" { Run-StageIntegration }
            Invoke-Step "package"     { Run-StagePackage }
        }
    }
} finally {
    if ($results.Count -gt 0) {
        Write-Section "Summary"
        $results | Format-Table -AutoSize
    }
}
