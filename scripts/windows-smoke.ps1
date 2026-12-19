# windows-smoke.ps1 - Windows real-runner smoke for the tracked prebuilt typing-poem single-file exe
#
# Why: the single-file Windows artifacts are shipped into the repo and are what many users
# double-click; unit tests on Linux cannot prove WebView2 starts, the bridge executes scripts,
# the page self-check passes, and the process quits cleanly. This script runs with
# CJ_TYPING_SELFCHECK=1 on windows-latest, asserts bridge/window/self-check evidence from
# stderr, and fails with a log tail when anything is missing.
#
# Keep this file pure ASCII (PowerShell 5.1 on Windows reads .ps1 by the ANSI code page;
# UTF-8 comments would be garbled and can break parsing). No non-ASCII strings in patterns:
# the assertions rely on ASCII log tokens (`set window:`, `hr=0x00000000`, `N passed, M failed`).
param(
    [string]$Exe = "examples\typing-poem\dist-single\typing-poem.exe",
    [string]$WorkDir = "examples\typing-poem",
    [int]$TimeoutSec = 180
)

$ErrorActionPreference = "Stop"
$Repo = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
if ([System.IO.Path]::IsPathRooted($Exe)) { $ExePath = $Exe } else { $ExePath = Join-Path $Repo $Exe }
if ([System.IO.Path]::IsPathRooted($WorkDir)) { $WorkPath = $WorkDir } else { $WorkPath = Join-Path $Repo $WorkDir }

if (-not (Test-Path -LiteralPath $ExePath)) { throw "missing exe: $ExePath" }
if (-not (Test-Path -LiteralPath $WorkPath)) { throw "missing workdir: $WorkPath" }

$outDir = Join-Path $Repo "target\windows-smoke"
New-Item -ItemType Directory -Force -Path $outDir | Out-Null
$stamp = Get-Date -Format "yyyyMMdd-HHmmss"
$errLog = Join-Path $outDir "typing-poem-stderr-$stamp.log"
$outLog = Join-Path $outDir "typing-poem-stdout-$stamp.log"
$webviewDir = Join-Path $env:TEMP ("cj-tauri-win-smoke-" + [guid]::NewGuid().ToString("N"))
$scoresPath = Join-Path $WorkPath "typing-scores.local.json"
$scoresExisted = Test-Path -LiteralPath $scoresPath

$failures = New-Object System.Collections.Generic.List[string]
function Add-Failure([string]$msg) {
    $script:failures.Add($msg) | Out-Null
    Write-Host ("SMOKE FAIL: " + $msg)
}

Write-Host "runner_ps=$($PSVersionTable.PSVersion) os=$([System.Environment]::OSVersion.VersionString)"
$exeItem = Get-Item -LiteralPath $ExePath
$exeHash = (Get-FileHash -LiteralPath $ExePath -Algorithm SHA256).Hash
Write-Host "exe=$ExePath bytes=$($exeItem.Length) sha256=$exeHash"
Write-Host "workdir=$WorkPath timeout_sec=$TimeoutSec"

$oldSelf = $env:CJ_TYPING_SELFCHECK
$oldWv = $env:WEBVIEW2_USER_DATA_FOLDER
$exitCode = $null
$timedOut = $false
$handleSeen = $false
$windowTitle = ""

try {
    $env:CJ_TYPING_SELFCHECK = "1"
    $env:WEBVIEW2_USER_DATA_FOLDER = $webviewDir
    $proc = Start-Process -FilePath $ExePath -WorkingDirectory $WorkPath `
        -RedirectStandardError $errLog -RedirectStandardOutput $outLog -PassThru
    Write-Host "started_pid=$($proc.Id) log=$errLog"
    $deadline = (Get-Date).AddSeconds($TimeoutSec)
    while (-not $proc.HasExited -and (Get-Date) -lt $deadline) {
        Start-Sleep -Milliseconds 100
        try {
            $proc.Refresh()
            if ($proc.MainWindowHandle -ne [IntPtr]::Zero) {
                $handleSeen = $true
                if ([string]::IsNullOrEmpty($windowTitle)) { $windowTitle = $proc.MainWindowTitle }
            }
        } catch { }
    }
    if (-not $proc.HasExited) {
        $timedOut = $true
        Write-Host "SMOKE timeout after $TimeoutSec s; killing pid $($proc.Id)"
        try { & taskkill.exe /PID $proc.Id /T /F | Out-Null } catch { }
        try { $proc.Kill() } catch { }
    } else {
        $proc.WaitForExit()
        $exitCode = $proc.ExitCode
    }
} finally {
    if ($null -eq $oldSelf) { Remove-Item Env:CJ_TYPING_SELFCHECK -ErrorAction SilentlyContinue } else { $env:CJ_TYPING_SELFCHECK = $oldSelf }
    if ($null -eq $oldWv) { Remove-Item Env:WEBVIEW2_USER_DATA_FOLDER -ErrorAction SilentlyContinue } else { $env:WEBVIEW2_USER_DATA_FOLDER = $oldWv }
    if (-not $scoresExisted -and (Test-Path -LiteralPath $scoresPath)) {
        Remove-Item -LiteralPath $scoresPath -Force -ErrorAction SilentlyContinue
    }
    if (Test-Path -LiteralPath $webviewDir) {
        Remove-Item -LiteralPath $webviewDir -Recurse -Force -ErrorAction SilentlyContinue
    }
}

Write-Host "exited=$(-not $timedOut) exit_code=$exitCode window_handle_seen=$handleSeen window_title=$windowTitle"
if ($timedOut) { Add-Failure "process timed out after $TimeoutSec s" }
if ($timedOut -or $null -ne $exitCode) {
    if ($exitCode -ne 0) { Add-Failure "nonzero exit code: $exitCode" }
}

$logText = ""
$lines = @()
if (-not (Test-Path -LiteralPath $errLog)) {
    Add-Failure "stderr log was not created: $errLog"
} else {
    $logText = [System.IO.File]::ReadAllText($errLog, [System.Text.Encoding]::UTF8)
    $lines = @(Get-Content -LiteralPath $errLog -Encoding UTF8 -ErrorAction SilentlyContinue)
    Write-Host "stderr_bytes=$((Get-Item -LiteralPath $errLog).Length) stderr_lines=$($lines.Count)"
    if ([string]::IsNullOrWhiteSpace($logText)) { Add-Failure "stderr log is empty (GUI subsystem stderr redirection problem?)" }
}

if ($logText.Length -gt 0) {
    if ($logText -notmatch '\[typing\] main start') { Add-Failure "missing startup marker: [typing] main start" }
    if ($logText -notmatch '\[cj-bridge\] set window: ') { Add-Failure "missing bridge window marker: [cj-bridge] set window:" }
    if ($logText -notmatch '\[cj-bridge\] js -> native') { Add-Failure "missing bridge js -> native line" }
    $hrGood = [regex]::Matches($logText, 'ExecuteScript[^\r\n]*hr=0x0{8}')
    if ($hrGood.Count -lt 1) { Add-Failure "missing ExecuteScript hr=0x00000000 line" }
    $hrBad = [regex]::Matches($logText, 'ExecuteScript[^\r\n]*hr=0x(?!0{8})')
    if ($hrBad.Count -gt 0) { Add-Failure "found ExecuteScript with non-zero hr ($($hrBad.Count))" }
    if ($logText -match '(?m)^\[frontend\].*\bFAIL\b') { Add-Failure "frontend FAIL line present" }
    $summary = [regex]::Match($logText, '(\d+)\s+passed,\s+(\d+)\s+failed')
    if (-not $summary.Success) {
        Add-Failure "missing self-check summary: N passed, M failed"
    } else {
        $passed = [int]$summary.Groups[1].Value
        $failed = [int]$summary.Groups[2].Value
        Write-Host "selfcheck_passed=$passed selfcheck_failed=$failed"
        if ($failed -ne 0) { Add-Failure "self-check reports failures: $failed" }
        if ($passed -lt 57) { Add-Failure "self-check passed count too low: $passed (< 57)" }
    }
    Write-Host "---- key stderr lines ----"
    foreach ($pat in @('\[typing\] main start', '\[typing\] after run', '\[cj-bridge\] set window:', 'ExecuteScript', 'js -> native', 'passed,')) {
        $matches = @($lines | Where-Object { $_ -match $pat } | Select-Object -First 3)
        foreach ($m in $matches) { Write-Host ("LOG| " + $m) }
    }
}

if ($failures.Count -gt 0) {
    Write-Host "---- stderr tail (last 100 lines) ----"
    if ($lines.Count -gt 0) { $lines | Select-Object -Last 100 | ForEach-Object { Write-Host $_ } }
    Write-Host ("SMOKE SUMMARY failed=" + $failures.Count)
    foreach ($f in $failures) { Write-Host ("  - " + $f) }
    exit 1
}

Write-Host "SMOKE PASS typing-poem single-file exe on Windows (window + WebView2 + self-check + clean exit)"
exit 0
