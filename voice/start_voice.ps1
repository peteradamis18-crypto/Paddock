# Starts the Paddock Live AI Pit Radio & Cockpit Commander sidecar on 127.0.0.1:8198.
# Safe & idempotent: never kills running processes; checks if port 8198 is already healthy before launching.
param(
    [int]$Port = 8198,
    [switch]$Check,
    [switch]$Foreground
)

$voiceDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$rootDir  = Split-Path -Parent $voiceDir
$script   = Join-Path $voiceDir 'paddock_voice.py'
$bundled  = Join-Path $rootDir 'tools\python\python.exe'
$python   = if (Test-Path $bundled) { $bundled } else { (Get-Command python -ErrorAction SilentlyContinue).Source }

if (-not $python) {
    Write-Host 'paddock-voice: Python not found (expected tools\python\python.exe or python in PATH)'
    exit 1
}

if ($Check) {
    & $python $script --check
    exit $LASTEXITCODE
}

# Check if already listening on $Port
try {
    $resp = Invoke-RestMethod -Uri "http://127.0.0.1:$Port/health" -TimeoutSec 1 -ErrorAction Stop
    if ($resp.ok) {
        Write-Host "paddock-voice: already running on http://127.0.0.1:$Port (mic=$($resp.micBackend), tts=$($resp.ttsBackend))"
        exit 0
    }
} catch { }

if ($Foreground) {
    & $python $script --port $Port
    exit $LASTEXITCODE
}

$logFile = Join-Path $voiceDir 'paddock_voice.log'
$proc = Start-Process -FilePath $python `
    -ArgumentList @("`"$script`"", '--port', "$Port") `
    -WorkingDirectory $voiceDir `
    -WindowStyle Hidden `
    -RedirectStandardOutput $logFile `
    -RedirectStandardError ($logFile + '.err') `
    -PassThru

try { $proc.PriorityClass = [System.Diagnostics.ProcessPriorityClass]::BelowNormal } catch { }
Write-Host "paddock-voice: started PID $($proc.Id) on http://127.0.0.1:$Port (log: $logFile)"
exit 0
