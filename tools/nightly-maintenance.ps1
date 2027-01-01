# nightly-maintenance.ps1 — 3:00 AM Nightly Pit Crew Maintenance & Auto-Update System
# PowerShell 5.1 compatible. Supports -DryRun for safe read-only live auditing.
#
# CRITICAL SAFETY:
#   - Aborts immediately (exit 0, logs "skipped: sim running") if iRacingSim64DX11 is running
#     (unless -DryRun, which performs read-only checks ONLY and never modifies or restarts anything).
#   - Respects tests\guard.ps1 (also aborts if an official race is within 60 min / active or START key < 10 min).
#   - Never restarts irdash.exe, SimHub, CrewChiefV4, StreamDeck, or edits app.ini while the sim is running.
#
# Usage:
#   powershell.exe -NoProfile -ExecutionPolicy Bypass -File C:\Users\peter\iRacingDeck\tools\nightly-maintenance.ps1
#   powershell.exe -NoProfile -ExecutionPolicy Bypass -File C:\Users\peter\iRacingDeck\tools\nightly-maintenance.ps1 -DryRun

param(
    [switch]$DryRun
)

$ErrorActionPreference = 'Stop'
$isDryRun = [bool]$DryRun
$swTotal = [Diagnostics.Stopwatch]::StartNew()

$RootDir     = Split-Path -Parent $PSScriptRoot
$DashDir     = Join-Path $RootDir 'dash'
$LogFile     = Join-Path $DashDir 'nightly-maintenance.log'
$ReportFile  = if ($DryRun) { Join-Path $DashDir 'nightly-report-dryrun.json' } else { Join-Path $DashDir 'nightly-report.json' }
$GuardScript = Join-Path $RootDir 'tests\guard.ps1'

# Ensure clean UTF-8 output where supported
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch { }

function Write-MaintLog {
    param([string]$Message)
    if ($DryRun) { return }
    try {
        if (-not (Test-Path -LiteralPath $DashDir)) {
            New-Item -ItemType Directory -Path $DashDir -Force | Out-Null
        }
        if ((Test-Path -LiteralPath $LogFile) -and (Get-Item -LiteralPath $LogFile).Length -gt 524288) {
            $bak = $LogFile + '.old'
            if (Test-Path -LiteralPath $bak) { Remove-Item -LiteralPath $bak -Force -ErrorAction SilentlyContinue }
            Move-Item -LiteralPath $LogFile -Destination $bak -Force -ErrorAction SilentlyContinue
        }
        $line = "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')  $Message"
        Add-Content -LiteralPath $LogFile -Value $line -Encoding UTF8
    } catch { }
}

# Load shared safety guard (Get-RigBusy / Get-RaceSoonWhy)
$guardLoaded = $false
if (Test-Path -LiteralPath $GuardScript) {
    try {
        . $GuardScript
        $guardLoaded = $true
    } catch {
        Write-MaintLog "warn: failed to load guard.ps1: $($_.Exception.Message)"
    }
}

function Get-SafetyState {
    $simOn = [bool](Get-Process -Name 'iRacingSim64DX11' -ErrorAction SilentlyContinue)
    $busyWhy = $null
    if ($simOn) {
        $busyWhy = 'sim running'
    } elseif ($guardLoaded -and (Get-Command -Name 'Get-RigBusy' -ErrorAction SilentlyContinue)) {
        try { $busyWhy = Get-RigBusy } catch { $busyWhy = $null }
    }
    $deployLock = Join-Path $DashDir 'deploy.lock'
    if (-not $busyWhy -and (Test-Path -LiteralPath $deployLock)) {
        try {
            if (((Get-Date) - (Get-Item -LiteralPath $deployLock).LastWriteTime).TotalMinutes -lt 15) {
                $busyWhy = 'deploy.lock active'
            }
        } catch { }
    }
    return [pscustomobject]@{
        SimRunning = $simOn
        Busy       = [bool]$busyWhy
        Reason     = if ($busyWhy) { [string]$busyWhy } else { '' }
    }
}

# ============================================================================
# HARD SAFETY GATE
# ============================================================================
$safety = Get-SafetyState
if (-not $DryRun) {
    if ($safety.SimRunning) {
        Write-MaintLog 'skipped: sim running'
        Write-Output 'skipped: sim running'
        exit 0
    }
    if ($safety.Busy) {
        Write-MaintLog "skipped: $($safety.Reason)"
        Write-Output "skipped: $($safety.Reason)"
        exit 0
    }
}

# ============================================================================
# INLINE COM HELPER: Windows Default Playback Device (IMMDeviceEnumerator)
# ============================================================================
$audioProbeLoaded = $false
try {
    if (-not ('NightlyAudioProbe' -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;

public static class NightlyAudioProbe {
    [ComImport, Guid("BCDE0395-E52F-467C-8E3D-C4579291692E")]
    private class MMDeviceEnumerator {}

    [Guid("A95664D2-9614-4F35-A746-DE8DB63617E6"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    private interface IMMDeviceEnumerator {
        int EnumAudioEndpoints(int dataFlow, int dwStateMask, out IntPtr ppDevices);
        int GetDefaultAudioEndpoint(int dataFlow, int role, out IMMDevice ppEndpoint);
    }

    [Guid("D666063F-1587-4E43-81F1-B948E807363F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    private interface IMMDevice {
        int Activate(ref Guid iid, int dwClsCtx, IntPtr pActivationParams, out IntPtr ppInterface);
        int OpenPropertyStore(int stgmAccess, out IntPtr ppProperties);
        int GetId([MarshalAs(UnmanagedType.LPWStr)] out string ppstrId);
        int GetState(out int pdwState);
    }

    public static string GetDefaultRenderId(int role) {
        try {
            var en = (IMMDeviceEnumerator)(new MMDeviceEnumerator());
            IMMDevice dev;
            int hr = en.GetDefaultAudioEndpoint(0, role, out dev);
            if (hr != 0 || dev == null) return null;
            string id;
            dev.GetId(out id);
            return id;
        } catch {
            return null;
        }
    }
}
'@ -ErrorAction Stop
    }
    $audioProbeLoaded = $true
} catch {
    $audioProbeLoaded = $false
}

# ============================================================================
# SHARED REPORT ACCUMULATORS
# ============================================================================
$checks        = New-Object Collections.Generic.List[object]
$actionsTaken  = New-Object Collections.Generic.List[string]
$updatesAvail  = New-Object Collections.Generic.List[object]
$installedVers = [ordered]@{}

function Add-Check {
    param(
        [string]$Id,
        [string]$Name,
        [string]$Status,   # ok | warn | fail
        [string]$Detail,
        $Data = $null
    )
    $obj = [ordered]@{
        id     = $Id
        name   = $Name
        status = $Status
        detail = $Detail
    }
    if ($null -ne $Data) { $obj['data'] = $Data }
    $checks.Add($obj)
}

function Get-DriveSpaceGb {
    param([string]$DriveLetter = 'C')
    $d = [IO.DriveInfo]::new($DriveLetter)
    return [pscustomobject]@{
        FreeGb  = [math]::Round($d.AvailableFreeSpace / 1GB, 2)
        TotalGb = [math]::Round($d.TotalSize / 1GB, 2)
    }
}

function Invoke-HttpGetJson {
    param([string]$Url, [int]$TimeoutMs = 3000)
    $sw = [Diagnostics.Stopwatch]::StartNew()
    try {
        $req = [Net.HttpWebRequest]::Create($Url)
        $req.Method = 'GET'
        $req.Timeout = $TimeoutMs
        $req.ReadWriteTimeout = $TimeoutMs
        $req.Proxy = $null
        $resp = $req.GetResponse()
        try {
            $code = [int]$resp.StatusCode
            $sr = New-Object IO.StreamReader($resp.GetResponseStream(), [Text.Encoding]::UTF8)
            $raw = $sr.ReadToEnd()
            $sr.Close()
            $sw.Stop()
            $parsed = $null
            if ($raw) { try { $parsed = $raw | ConvertFrom-Json } catch { } }
            return [pscustomobject]@{ Ok = ($code -eq 200); Code = $code; Ms = [int]$sw.ElapsedMilliseconds; Raw = $raw; Json = $parsed; Error = '' }
        } finally {
            $resp.Close()
        }
    } catch {
        $sw.Stop()
        return [pscustomobject]@{ Ok = $false; Code = 0; Ms = [int]$sw.ElapsedMilliseconds; Raw = ''; Json = $null; Error = $_.Exception.Message }
    }
}

function Get-UninstallEntries {
    $regPaths = @(
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*'
    )
    $list = @()
    foreach ($rp in $regPaths) {
        try {
            $items = Get-ItemProperty -Path $rp -ErrorAction SilentlyContinue
            if ($items) { $list += $items }
        } catch { }
    }
    return $list
}

function Extract-EndpointGuid {
    param([string]$RawId)
    if (-not $RawId) { return '' }
    $m = [regex]::Match($RawId, '\{[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}\}')
    if ($m.Success) { return $m.Value.ToLowerInvariant() }
    return ''
}

function Get-RenderAudioMap {
    $map = @{}
    $mmRoot = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\MMDevices\Audio\Render'
    if (-not (Test-Path $mmRoot)) { return $map }
    Get-ChildItem -Path $mmRoot -ErrorAction SilentlyContinue | ForEach-Object {
        $g = $_.PSChildName.ToLowerInvariant()
        $state = 0
        try { $state = [int](Get-ItemProperty -Path $_.PSPath -ErrorAction SilentlyContinue).DeviceState } catch { }
        $props = Get-ItemProperty -Path (Join-Path $_.PSPath 'Properties') -ErrorAction SilentlyContinue
        $desc = ''
        $iface = ''
        if ($props) {
            if ($props.'{a45c254e-df1c-4efd-8020-67d146a850e0},2') { $desc = [string]$props.'{a45c254e-df1c-4efd-8020-67d146a850e0},2' }
            if ($props.'{b3f8fa53-0004-438e-9003-51a46e139bfc},6') { $iface = [string]$props.'{b3f8fa53-0004-438e-9003-51a46e139bfc},6' }
        }
        $friendly = if ($desc -and $iface) { "$desc ($iface)" } elseif ($desc) { $desc } else { $g }
        $stateLabel = switch ($state) {
            1 { 'Active' }
            2 { 'Disabled' }
            4 { 'NotPresent' }
            8 { 'Unplugged' }
            default { "Unknown($state)" }
        }
        $map[$g] = [pscustomobject]@{
            Guid       = $g
            EndpointId = "{0.0.0.00000000}.$g"
            State      = $state
            StateLabel = $stateLabel
            Active     = ($state -eq 1)
            Name       = $friendly
        }
    }
    return $map
}

function Run-ExternalWithTimeout {
    param(
        [string]$FilePath,
        [string[]]$Arguments,
        [int]$TimeoutMs = 15000
    )
    $psi = New-Object Diagnostics.ProcessStartInfo
    $psi.FileName = $FilePath
    $escaped = foreach ($a in $Arguments) {
        if ($a -match '[\s"]') { '"' + ($a -replace '"', '\"') + '"' } else { $a }
    }
    $psi.Arguments = ($escaped -join ' ')
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.StandardOutputEncoding = [Text.Encoding]::UTF8
    $psi.StandardErrorEncoding = [Text.Encoding]::UTF8

    $p = New-Object Diagnostics.Process
    $p.StartInfo = $psi
    $stdoutTask = $null
    $stderrTask = $null
    try {
        [void]$p.Start()
        $stdoutTask = $p.StandardOutput.ReadToEndAsync()
        $stderrTask = $p.StandardError.ReadToEndAsync()
        $finished = $p.WaitForExit($TimeoutMs)
        if (-not $finished) {
            try { $p.Kill() } catch { }
            return [pscustomobject]@{ TimedOut = $true; ExitCode = -1; StdOut = ''; StdErr = "Timed out after $TimeoutMs ms" }
        }
        [void]$stdoutTask.Wait(2000)
        [void]$stderrTask.Wait(2000)
        return [pscustomobject]@{
            TimedOut = $false
            ExitCode = $p.ExitCode
            StdOut   = if ($stdoutTask.IsCompleted) { $stdoutTask.Result } else { '' }
            StdErr   = if ($stderrTask.IsCompleted) { $stderrTask.Result } else { '' }
        }
    } finally {
        try { $p.Dispose() } catch { }
    }
}

# ============================================================================
# JOB 1 — DISK SPACE GUARD (C:\)
# ============================================================================
$diskInfo = Get-DriveSpaceGb 'C'
$diskFreeGb  = $diskInfo.FreeGb
$diskTotalGb = $diskInfo.TotalGb
$lowThresholdGb    = 120.0
$targetFreeGb      = 130.0
$vaultRoot         = Join-Path $RootDir 'vault'
$vaultSessionsDir  = Join-Path $vaultRoot 'sessions'
$vaultSavedDir     = Join-Path $vaultRoot 'saved'
$vaultTrashDir     = Join-Path $vaultRoot 'trash'
$paddockVideosDir  = Join-Path $env:USERPROFILE 'Videos\Paddock'

# Build protected set (never delete anything in vault\saved or marked kept/saved/recovered/race)
$protectedIds = New-Object 'Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
if (Test-Path -LiteralPath $vaultSavedDir) {
    Get-ChildItem -LiteralPath $vaultSavedDir -Filter '*.json' -File -ErrorAction SilentlyContinue | ForEach-Object {
        [void]$protectedIds.Add([IO.Path]::GetFileNameWithoutExtension($_.Name))
        try {
            $sj = Get-Content -LiteralPath $_.FullName -Raw -Encoding UTF8 | ConvertFrom-Json
            if ($sj.id) { [void]$protectedIds.Add([string]$sj.id) }
        } catch { }
    }
}

# Gather eligible unkept non-race Practice / Test Drive / Offline Testing clips
$eligibleClips = New-Object Collections.Generic.List[object]
$minAgeCutoff = (Get-Date).AddMinutes(-10)

# Source A: vault\sessions (sidecar-indexed truth — Practice / Offline Testing / Test Drive only, unkept, non-recovered, non-race)
if (Test-Path -LiteralPath $vaultSessionsDir) {
    Get-ChildItem -LiteralPath $vaultSessionsDir -Filter '*.json' -File -ErrorAction SilentlyContinue | ForEach-Object {
        $jsonFile = $_
        try {
            $meta = Get-Content -LiteralPath $jsonFile.FullName -Raw -Encoding UTF8 | ConvertFrom-Json
            $id = if ($meta.id) { [string]$meta.id } else { [IO.Path]::GetFileNameWithoutExtension($jsonFile.Name) }
            $stype = [string]$meta.sessionType
            $keptBy = [string]$meta.keptBy
            $isSaved = [bool]$meta.saved
            $isRecovered = [bool]$meta.recovered

            # Strict safety filters: NEVER touch kept, saved, recovered, race, qualify, or unknown session types
            if ($isSaved) { return }
            if ($keptBy -match '^peter$') { return }
            if ($isRecovered -or $id -match '^recovered-') { return }
            if ($protectedIds.Contains($id)) { return }
            if (-not $stype) { return }
            if ($stype -match 'race|qual') { return }
            if ($stype -notmatch 'prac|test|offline') { return }

            $mp4Path = [IO.Path]::ChangeExtension($jsonFile.FullName, '.mp4')
            if (-not (Test-Path -LiteralPath $mp4Path)) { return }
            $mp4Item = Get-Item -LiteralPath $mp4Path -ErrorAction SilentlyContinue
            if (-not $mp4Item -or $mp4Item.LastWriteTime -gt $minAgeCutoff) { return }

            $sortTime = $mp4Item.LastWriteTimeUtc
            if ($meta.startMs -and ([double]$meta.startMs -gt 0)) {
                try { $sortTime = [DateTimeOffset]::FromUnixTimeMilliseconds([long]$meta.startMs).UtcDateTime } catch { }
            }
            $eligibleClips.Add([pscustomobject]@{
                Source   = 'vault\sessions'
                Id       = $id
                Type     = $stype
                Mp4Path  = $mp4Item.FullName
                Sidecar  = $jsonFile.FullName
                Bytes    = [long]$mp4Item.Length
                SortUtc  = $sortTime
            })
        } catch { }
    }
}

# Source B: Videos\Paddock top-level files ONLY (never HUD\, Shorts\, *Race*, *Qual*, *Recovered*, or kept sessions)
if (Test-Path -LiteralPath $paddockVideosDir) {
    Get-ChildItem -LiteralPath $paddockVideosDir -Filter '*.mp4' -File -ErrorAction SilentlyContinue | ForEach-Object {
        $f = $_
        $bn = $f.BaseName
        # Strictly exclude Race, Qualify, Recovered, highlights, or anything in protectedIds
        if ($f.Name -match 'Race|Qual|Recovered|\.highlights\.') { return }
        if ($f.Name -notmatch 'Practice|Test|Offline') { return }
        if ($protectedIds.Contains($bn)) { return }
        if ($f.LastWriteTime -gt $minAgeCutoff) { return }

        $eligibleClips.Add([pscustomobject]@{
            Source   = 'Videos\Paddock'
            Id       = $bn
            Type     = 'Practice/Test'
            Mp4Path  = $f.FullName
            Sidecar  = ''
            Bytes    = [long]$f.Length
            SortUtc  = $f.LastWriteTimeUtc
        })
    }
}

$sortedEligible = @($eligibleClips | Sort-Object SortUtc)
$reclaimableBytes = 0L
foreach ($c in $sortedEligible) { $reclaimableBytes += [long]$c.Bytes }
$reclaimableGb = [math]::Round($reclaimableBytes / 1GB, 2)

# Measure vault\trash purely for visibility (never auto-emptied here; Library.cs owns 14-day trash retention)
$trashGb = 0.0
if (Test-Path -LiteralPath $vaultTrashDir) {
    try {
        $tb = (Get-ChildItem -LiteralPath $vaultTrashDir -File -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum
        if ($tb) { $trashGb = [math]::Round($tb / 1GB, 2) }
    } catch { }
}

$prunedCount = 0
$prunedBytes = 0L
if ((-not $DryRun) -and ($diskFreeGb -lt $lowThresholdGb) -and ($sortedEligible.Count -gt 0)) {
    foreach ($clip in $sortedEligible) {
        # Re-check hard safety gate before EVERY deletion
        $sNow = Get-SafetyState
        if ($sNow.Busy) {
            Write-MaintLog "disk-guard: stopped mid-prune ($($sNow.Reason))"
            break
        }
        $curDisk = Get-DriveSpaceGb 'C'
        if ($curDisk.FreeGb -ge $targetFreeGb) { break }

        try {
            if (Test-Path -LiteralPath $clip.Mp4Path) {
                Remove-Item -LiteralPath $clip.Mp4Path -Force -ErrorAction Stop
                $prunedCount++
                $prunedBytes += [long]$clip.Bytes
                if ($clip.Sidecar -and (Test-Path -LiteralPath $clip.Sidecar)) {
                    Remove-Item -LiteralPath $clip.Sidecar -Force -ErrorAction SilentlyContinue
                }
                # Remove matching thumbnail if present
                $t1 = Join-Path $vaultRoot ("thumbs\race-$($clip.Id).jpg")
                $t2 = Join-Path $vaultRoot ("thumbs\race-$($clip.Id)-144.jpg")
                if (Test-Path -LiteralPath $t1) { Remove-Item -LiteralPath $t1 -Force -ErrorAction SilentlyContinue }
                if (Test-Path -LiteralPath $t2) { Remove-Item -LiteralPath $t2 -Force -ErrorAction SilentlyContinue }

                $mb = [math]::Round($clip.Bytes / 1MB, 1)
                $msg = "Deleted unkept $($clip.Type) clip '$($clip.Id)' ($mb MB) from $($clip.Source)"
                Write-MaintLog "disk-guard: $msg"
                $actionsTaken.Add($msg)
            }
        } catch {
            Write-MaintLog "disk-guard: failed to delete $($clip.Mp4Path): $($_.Exception.Message)"
        }
    }
    $diskInfo = Get-DriveSpaceGb 'C'
    $diskFreeGb = $diskInfo.FreeGb
}

$diskStatus = if ($diskFreeGb -ge $lowThresholdGb) { 'ok' } elseif ($diskFreeGb -ge 60.0) { 'warn' } else { 'fail' }
$diskDetail = if ($DryRun) {
    if ($diskFreeGb -lt $lowThresholdGb) {
        "C:\ free $diskFreeGb GB (< $lowThresholdGb GB threshold); $reclaimableGb GB reclaimable from $($sortedEligible.Count) unkept Practice/Offline Testing clips (dry-run, nothing deleted; vault\trash=$trashGb GB)"
    } else {
        "C:\ free $diskFreeGb GB / $diskTotalGb GB (>= $lowThresholdGb GB OK; $reclaimableGb GB in $($sortedEligible.Count) unkept Practice/Offline Testing clips)"
    }
} else {
    if ($prunedCount -gt 0) {
        $prunedGb = [math]::Round($prunedBytes / 1GB, 2)
        "C:\ free $diskFreeGb GB after pruning $prunedCount unkept Practice/Offline Testing clips ($prunedGb GB reclaimed)"
    } else {
        "C:\ free $diskFreeGb GB / $diskTotalGb GB (reclaimable=$reclaimableGb GB across $($sortedEligible.Count) clips; vault\trash=$trashGb GB)"
    }
}
Add-Check -Id 'disk_space' -Name 'Disk Space Guard (C:\)' -Status $diskStatus -Detail $diskDetail -Data ([ordered]@{
    freeGb           = $diskFreeGb
    totalGb          = $diskTotalGb
    lowThresholdGb   = $lowThresholdGb
    targetFreeGb     = $targetFreeGb
    reclaimableGb    = $reclaimableGb
    reclaimableCount = $sortedEligible.Count
    vaultTrashGb     = $trashGb
    prunedCount      = $prunedCount
    prunedGb         = [math]::Round($prunedBytes / 1GB, 2)
    oldestCandidates = @($sortedEligible | Select-Object -First 5 | ForEach-Object {
        [ordered]@{
            id     = $_.Id
            type   = $_.Type
            mb     = [math]::Round($_.Bytes / 1MB, 1)
            source = $_.Source
            date   = $_.SortUtc.ToString('yyyy-MM-dd')
        }
    })
})

# ============================================================================
# JOB 2 — APP UPDATE AUDIT & SAFE AUTO-UPDATES
# ============================================================================
$uninstall = Get-UninstallEntries

function Find-AppVersion {
    param([string]$DisplayPattern, [string]$ExeFallback = '')
    $hit = $uninstall | Where-Object { $_.DisplayName -and ($_.DisplayName -match $DisplayPattern) } | Select-Object -First 1
    if ($hit -and $hit.DisplayVersion) {
        return [string]$hit.DisplayVersion
    }
    if ($ExeFallback -and (Test-Path -LiteralPath $ExeFallback)) {
        try {
            $vi = (Get-Item -LiteralPath $ExeFallback).VersionInfo
            if ($vi.ProductVersion) { return [string]$vi.ProductVersion }
            if ($vi.FileVersion) { return [string]$vi.FileVersion }
        } catch { }
    }
    return 'not_found'
}

$verCrewChief  = Find-AppVersion -DisplayPattern '^CrewChiefV4$' -ExeFallback 'C:\Program Files (x86)\Britton IT Ltd\CrewChiefV4\CrewChiefV4.exe'
$verSimHub     = Find-AppVersion -DisplayPattern '^SimHub' -ExeFallback 'C:\Program Files (x86)\SimHub\SimHubWPF.exe'
$verSimucube   = Find-AppVersion -DisplayPattern '^Simucube Tuner' -ExeFallback 'C:\Program Files\SimucubeTuner\SimucubeTuner.exe'
$verStreamDeck = Find-AppVersion -DisplayPattern '^Elgato Stream Deck' -ExeFallback 'C:\Program Files\Elgato\StreamDeck\StreamDeck.exe'
$verSensit     = Find-AppVersion -DisplayPattern '^SensitHaptics'

# iRacing version, updater, and service check
$irDir         = 'C:\Program Files (x86)\iRacing'
$irVerFile     = if (Test-Path (Join-Path $irDir 'version_system.txt')) { Join-Path $irDir 'version_system.txt' }
                 elseif (Test-Path (Join-Path $irDir 'updater\version.txt')) { Join-Path $irDir 'updater\version.txt' }
                 elseif (Test-Path (Join-Path $irDir 'version.txt')) { Join-Path $irDir 'version.txt' }
                 else { '' }
$verIRacing    = 'not_found'
$irLastUpdated = ''
if ($irVerFile) {
    try {
        $verIRacing = ((Get-Content -LiteralPath $irVerFile -ErrorAction SilentlyContinue | Select-Object -First 1) + '').Trim()
        $irLastUpdated = (Get-Item -LiteralPath $irVerFile).LastWriteTime.ToString('yyyy-MM-dd HH:mm')
    } catch { }
}
if (-not $verIRacing -or $verIRacing -eq 'not_found') {
    $verIRacing = Find-AppVersion -DisplayPattern '^iRacing\.com'
}
$irUpdaterPath = Join-Path $irDir 'updater\iRacingUpdater.exe'
if (-not (Test-Path -LiteralPath $irUpdaterPath)) { $irUpdaterPath = Join-Path $irDir 'iRacingUpdater.exe' }
$irUpdaterExists = Test-Path -LiteralPath $irUpdaterPath
$irSvc = Get-Service -Name 'iRacingService' -ErrorAction SilentlyContinue
if (-not $irSvc) { $irSvc = Get-Service -Name 'iRacingService64' -ErrorAction SilentlyContinue }
$irSvcName   = if ($irSvc) { $irSvc.Name } else { 'iRacingService' }
$irSvcStatus = if ($irSvc) { [string]$irSvc.Status } else { 'Missing' }

$installedVers['crewChiefV4']      = $verCrewChief
$installedVers['simHub']           = $verSimHub
$installedVers['simucubeTuner']    = $verSimucube
$installedVers['elgatoStreamDeck'] = $verStreamDeck
$installedVers['iRacing']          = $verIRacing
$installedVers['sensitHaptics']    = $verSensit

$irCheckStatus = if ($irSvc -and $irSvc.Status -eq 'Running' -and $irUpdaterExists) { 'ok' } elseif ($irSvc) { 'warn' } else { 'fail' }
Add-Check -Id 'iracing_updater' -Name 'iRacing Version & Service' -Status $irCheckStatus -Detail "iRacing $verIRacing (last updated $irLastUpdated); service $irSvcName=$irSvcStatus; updater=$(if ($irUpdaterExists) { 'present' } else { 'missing' })" -Data ([ordered]@{
    version       = $verIRacing
    lastUpdated   = $irLastUpdated
    serviceName   = $irSvcName
    serviceStatus = $irSvcStatus
    updaterPath   = $(if ($irUpdaterExists) { $irUpdaterPath } else { '' })
})

# CrewChief user.config auto-update & sound pack check
$ccConfigFile = Get-ChildItem -Path (Join-Path $env:LOCALAPPDATA 'Britton_IT_Ltd') -Recurse -Filter 'user.config' -ErrorAction SilentlyContinue |
    Sort-Object LastWriteTime -Descending | Select-Object -First 1
$ccAutoPlugin = $null
$ccRunImmed   = $null
$ccMsgGuid    = ''
$ccBgGuid     = ''
if ($ccConfigFile) {
    try {
        [xml]$ccXml = Get-Content -LiteralPath $ccConfigFile.FullName -Raw -Encoding UTF8
        $ccSettings = $ccXml.configuration.userSettings.'CrewChiefV4.Properties.Settings'.setting
        foreach ($s in $ccSettings) {
            switch ($s.name) {
                'enable_automatic_plugin_update' { $ccAutoPlugin = ([string]$s.value).Trim() }
                'run_immediately'                { $ccRunImmed   = ([string]$s.value).Trim() }
                'NAUDIO_DEVICE_GUID_MESSAGES'    { $ccMsgGuid    = ([string]$s.value).Trim() }
                'NAUDIO_DEVICE_GUID_BACKGROUND'  { $ccBgGuid     = ([string]$s.value).Trim() }
            }
        }
    } catch { }
}
$ccSoundVerPath = Join-Path $env:LOCALAPPDATA 'CrewChiefV4\Sounds\sound_pack_version_info.txt'
$ccSoundVer = ''
$ccSoundDate = ''
if (Test-Path -LiteralPath $ccSoundVerPath) {
    try {
        $ccSoundVer = ((Get-Content -LiteralPath $ccSoundVerPath -ErrorAction SilentlyContinue | Select-Object -First 1) + '').Trim()
        $ccSoundDate = (Get-Item -LiteralPath $ccSoundVerPath).LastWriteTime.ToString('yyyy-MM-dd')
    } catch { }
}
$ccFlagsOk = ($ccAutoPlugin -eq 'True') -and ($ccRunImmed -eq 'True') -and ($ccSoundVer.Length -gt 0)
Add-Check -Id 'crewchief_config' -Name 'CrewChief Sound Pack & Auto-Update' -Status $(if ($ccFlagsOk) { 'ok' } else { 'warn' }) -Detail "v$verCrewChief | soundPack=v$ccSoundVer ($ccSoundDate) | enable_automatic_plugin_update=$ccAutoPlugin | run_immediately=$ccRunImmed" -Data ([ordered]@{
    version                        = $verCrewChief
    configPath                     = $(if ($ccConfigFile) { $ccConfigFile.FullName } else { '' })
    soundPackVersion               = $ccSoundVer
    soundPackDate                  = $ccSoundDate
    enable_automatic_plugin_update = $ccAutoPlugin
    run_immediately                = $ccRunImmed
})

# winget upgrade --source winget (read-only list; safe silent upgrade for non-disruptive sim apps when NOT -DryRun)
$safeAutoIds = @('Elgato.StreamDeck', 'BrittonITLtd.CrewChief', 'SimHub.SimHub', 'Wotever.SimHub')
$wingetCmd = Get-Command 'winget.exe' -ErrorAction SilentlyContinue
$wingetStatus = 'ok'
$wingetDetail = ''
$wingetAutoEligible = 0

if ($wingetCmd) {
    $wgRes = Run-ExternalWithTimeout -FilePath $wingetCmd.Source -Arguments @('upgrade', '--source', 'winget', '--accept-source-agreements', '--disable-interactivity') -TimeoutMs 12000
    if ($wgRes.TimedOut) {
        $wingetStatus = 'warn'
        $wingetDetail = 'winget upgrade timed out after 12 s'
    } else {
        $rawLines = @($wgRes.StdOut -split "`r?`n")
        $sepIdx = -1
        for ($i = 0; $i -lt $rawLines.Count; $i++) {
            if ($rawLines[$i] -match '^-{20,}') { $sepIdx = $i; break }
        }
        if ($sepIdx -gt 0) {
            $hdr = $rawLines[$sepIdx - 1]
            $idCol    = $hdr.IndexOf('Id')
            $verCol   = $hdr.IndexOf('Version')
            $availCol = $hdr.IndexOf('Available')
            for ($i = $sepIdx + 1; $i -lt $rawLines.Count; $i++) {
                $ln = $rawLines[$i]
                if (-not $ln -or $ln -match '^\d+\s+upgrade' -or $ln -match 'package\(s\) have version numbers') { continue }
                if ($idCol -gt 0 -and $verCol -gt $idCol -and $availCol -gt $verCol -and $ln.Length -gt $availCol) {
                    $pkgName  = $ln.Substring(0, $idCol).Trim()
                    $pkgId    = $ln.Substring($idCol, $verCol - $idCol).Trim()
                    $pkgVer   = $ln.Substring($verCol, $availCol - $verCol).Trim()
                    $pkgAvail = $ln.Substring($availCol).Trim()
                    # Strip trailing Source column if present
                    $pkgAvail = ($pkgAvail -split '\s+')[0]
                    if ($pkgId -and $pkgAvail) {
                        $isAuto = ($safeAutoIds -contains $pkgId) -or ($pkgId -match '^(Elgato\.StreamDeck|BrittonITLtd\.CrewChief|.*SimHub.*)$')
                        if ($isAuto) { $wingetAutoEligible++ }
                        $updatesAvail.Add([ordered]@{
                            name         = $pkgName
                            id           = $pkgId
                            version      = $pkgVer
                            available    = $pkgAvail
                            autoEligible = $isAuto
                        })
                    }
                }
            }
        }

        # Execute safe silent upgrades ONLY in normal mode when safety gate is clear
        if ((-not $DryRun) -and ($wingetAutoEligible -gt 0)) {
            foreach ($u in $updatesAvail) {
                if (-not $u.autoEligible) { continue }
                $sNow = Get-SafetyState
                if ($sNow.Busy) {
                    Write-MaintLog "winget: stopped before upgrading $($u.id) ($($sNow.Reason))"
                    break
                }
                Write-MaintLog "winget: upgrading $($u.id) $($u.version) -> $($u.available)"
                $upRes = Run-ExternalWithTimeout -FilePath $wingetCmd.Source -Arguments @('upgrade', '--id', $u.id, '--exact', '--source', 'winget', '--silent', '--accept-package-agreements', '--accept-source-agreements', '--disable-interactivity') -TimeoutMs 180000
                if (-not $upRes.TimedOut -and $upRes.ExitCode -eq 0) {
                    $msg = "Upgraded $($u.id) ($($u.version) -> $($u.available)) via winget"
                    Write-MaintLog "winget: $msg"
                    $actionsTaken.Add($msg)
                } else {
                    $msg = "winget upgrade failed for $($u.id) (exit=$($upRes.ExitCode), timeout=$($upRes.TimedOut))"
                    Write-MaintLog "winget: $msg"
                    $wingetStatus = 'warn'
                }
            }
        }

        $wingetDetail = "$($updatesAvail.Count) winget upgrade(s) available ($wingetAutoEligible sim-rig allowlisted)"
        if ($wingetAutoEligible -gt 0 -and $DryRun) { $wingetStatus = 'warn' }
    }
} else {
    $wingetStatus = 'warn'
    $wingetDetail = 'winget.exe not found on PATH'
}

Add-Check -Id 'app_updates' -Name 'App Versions & Winget Audit' -Status $wingetStatus -Detail "$wingetDetail | CrewChief=$verCrewChief SimHub=$verSimHub Simucube=$verSimucube StreamDeck=$verStreamDeck iRacing=$verIRacing" -Data ([ordered]@{
    installedVersions = $installedVers
    totalUpgrades     = $updatesAvail.Count
    simRigUpgrades    = $wingetAutoEligible
})

# ============================================================================
# JOB 3 — AUDIO & CONFIG HYGIENE AUDIT (AND REPAIR WHEN SIM STOPPED)
# ============================================================================
$renderMap = Get-RenderAudioMap
$winDefEndpoint = if ($audioProbeLoaded) { [NightlyAudioProbe]::GetDefaultRenderId(0) } else { '' }
$winDefGuid = Extract-EndpointGuid $winDefEndpoint
$winDefInfo = if ($winDefGuid -and $renderMap.ContainsKey($winDefGuid)) { $renderMap[$winDefGuid] } else { $null }
$winDefName = if ($winDefInfo) { $winDefInfo.Name } else { 'Unknown' }

$audioIssues = New-Object Collections.Generic.List[string]

# 3a. CrewChief audio GUIDs vs Windows default playback device
$ccMsgParsed = Extract-EndpointGuid $ccMsgGuid
$ccBgParsed  = Extract-EndpointGuid $ccBgGuid
$ccMsgState  = if ($ccMsgParsed -and $renderMap.ContainsKey($ccMsgParsed)) { $renderMap[$ccMsgParsed] } else { $null }
$ccBgState   = if ($ccBgParsed -and $renderMap.ContainsKey($ccBgParsed)) { $renderMap[$ccBgParsed] } else { $null }

$ccAudioNeedsRepair = $false
if ($ccMsgParsed) {
    if (-not $ccMsgState -or -not $ccMsgState.Active) {
        $st = if ($ccMsgState) { $ccMsgState.StateLabel } else { 'Missing' }
        $audioIssues.Add("CrewChief NAUDIO_DEVICE_GUID_MESSAGES points to dead/inactive device $ccMsgParsed ($st)")
        $ccAudioNeedsRepair = $true
    } elseif ($winDefGuid -and ($ccMsgParsed -ne $winDefGuid)) {
        $audioIssues.Add("CrewChief NAUDIO_DEVICE_GUID_MESSAGES ($($ccMsgState.Name)) differs from Windows default ($winDefName)")
        $ccAudioNeedsRepair = $true
    }
}
if ($ccBgParsed) {
    if (-not $ccBgState -or -not $ccBgState.Active) {
        $st = if ($ccBgState) { $ccBgState.StateLabel } else { 'Missing' }
        $audioIssues.Add("CrewChief NAUDIO_DEVICE_GUID_BACKGROUND points to dead/inactive device $ccBgParsed ($st)")
        $ccAudioNeedsRepair = $true
    } elseif ($winDefGuid -and ($ccBgParsed -ne $winDefGuid)) {
        $audioIssues.Add("CrewChief NAUDIO_DEVICE_GUID_BACKGROUND ($($ccBgState.Name)) differs from Windows default ($winDefName)")
        $ccAudioNeedsRepair = $true
    }
}

# 3b. iRacing app.ini audio audit
$myDocs = [Environment]::GetFolderPath('MyDocuments')
$appIniPath = Join-Path $myDocs 'iRacing\app.ini'
if (-not (Test-Path -LiteralPath $appIniPath)) {
    $fallbackIni = Join-Path $env:USERPROFILE 'Documents\iRacing\app.ini'
    if (Test-Path -LiteralPath $fallbackIni) { $appIniPath = $fallbackIni }
}

$iniAudit = [ordered]@{
    path   = $appIniPath
    exists = (Test-Path -LiteralPath $appIniPath)
    keys   = [ordered]@{}
}
$appIniNeedsRepair = $false
$deadIniSlots = New-Object Collections.Generic.List[string]
$pinnedIniSlots = New-Object Collections.Generic.List[string]

if ($iniAudit.exists) {
    $iniLines = @(Get-Content -LiteralPath $appIniPath -Encoding UTF8)
    $inAudio = $false
    $audioKV = @{}
    foreach ($ln in $iniLines) {
        if ($ln -match '^\s*\[Audio\]\s*$') { $inAudio = $true; continue }
        if ($inAudio -and $ln -match '^\s*\[') { break }
        if ($inAudio -and $ln -match '^\s*(dev(?:Speaker|SPCC|VoiceChat)(?:Default|Id|Name))\s*=\s*([^;]*)') {
            $audioKV[$Matches[1]] = $Matches[2].Trim()
        }
    }
    foreach ($slot in @('devSpeaker', 'devSPCC', 'devVoiceChat')) {
        $defKey  = "${slot}Default"
        $idKey   = "${slot}Id"
        $nameKey = "${slot}Name"
        $defVal  = if ($audioKV.ContainsKey($defKey)) { $audioKV[$defKey] } else { '' }
        $idVal   = if ($audioKV.ContainsKey($idKey)) { $audioKV[$idKey] } else { '' }
        $nameVal = if ($audioKV.ContainsKey($nameKey)) { $audioKV[$nameKey] } else { '' }
        $g = Extract-EndpointGuid $idVal
        $stObj = if ($g -and $renderMap.ContainsKey($g)) { $renderMap[$g] } else { $null }
        $isDead = ($g -ne '') -and (-not $stObj -or -not $stObj.Active)
        $stateTxt = if ($stObj) { $stObj.StateLabel } elseif ($g) { 'NotFound' } else { 'Empty' }

        $iniAudit.keys[$slot] = [ordered]@{
            defaultMode = $defVal
            id          = $idVal
            name        = $nameVal
            deviceState = $stateTxt
            deadGuid    = $isDead
        }

        if ($defVal -eq '0') {
            $pinnedIniSlots.Add($slot)
            $audioIssues.Add("app.ini $defKey=0 (pinned to '$nameVal' [$stateTxt] instead of Windows default)")
            $appIniNeedsRepair = $true
        }
        if ($isDead) {
            $deadIniSlots.Add($slot)
            $audioIssues.Add("app.ini $idKey=$idVal ('$nameVal') is DEAD ($stateTxt)")
            $appIniNeedsRepair = $true
        }
    }

    # Repair app.ini ONLY when NOT -DryRun, sim is stopped, and race not within 60 min
    if ((-not $DryRun) -and $appIniNeedsRepair -and $winDefGuid) {
        $sNow = Get-SafetyState
        if (-not $sNow.Busy) {
            try {
                Copy-Item -LiteralPath $appIniPath -Destination ($appIniPath + '.nightly.bak') -Force
                $winGuidUpper = $winDefGuid.ToUpperInvariant()
                $newLines = New-Object Collections.Generic.List[string]
                $inAud = $false
                foreach ($ln in $iniLines) {
                    if ($ln -match '^\s*\[Audio\]\s*$') { $inAud = $true; $newLines.Add($ln); continue }
                    if ($inAud -and $ln -match '^\s*\[') { $inAud = $false; $newLines.Add($ln); continue }
                    if ($inAud) {
                        $outLn = $ln
                        if ($ln -match '^(\s*)(dev(?:Speaker|SPCC|VoiceChat)Default)(\s*=\s*)0(\s*;.*)?$') {
                            $comment = if ($Matches[4]) { $Matches[4] } else { '' }
                            $outLn = "$($Matches[1])$($Matches[2])$($Matches[3])1$comment"
                        } elseif ($ln -match '^(\s*)(dev(?:Speaker|SPCC|VoiceChat))Id(\s*=\s*)([^;]*)(;.*)?$') {
                            $sl = $Matches[2]
                            if ($deadIniSlots.Contains($sl)) {
                                $comment = if ($Matches[5]) { "`t" + $Matches[5] } else { '' }
                                $outLn = "$($Matches[1])${sl}Id$($Matches[3])$winGuidUpper$comment"
                            }
                        } elseif ($ln -match '^(\s*)(dev(?:Speaker|SPCC|VoiceChat))Name(\s*=\s*)([^;]*)(;.*)?$') {
                            $sl = $Matches[2]
                            if ($deadIniSlots.Contains($sl)) {
                                $comment = if ($Matches[5]) { "`t" + $Matches[5] } else { '' }
                                $outLn = "$($Matches[1])${sl}Name$($Matches[3])$winDefName$comment"
                            }
                        }
                        $newLines.Add($outLn)
                    } else {
                        $newLines.Add($ln)
                    }
                }
                [IO.File]::WriteAllLines($appIniPath, $newLines, (New-Object Text.UTF8Encoding($false)))
                $msg = "Repaired iRacing app.ini [Audio]: set Default=1 and replaced dead GUIDs ($($deadIniSlots -join ', ')) with $winGuidUpper ($winDefName)"
                Write-MaintLog "audio: $msg"
                $actionsTaken.Add($msg)
            } catch {
                Write-MaintLog "audio: failed to repair app.ini: $($_.Exception.Message)"
            }
        }
    }
} else {
    $audioIssues.Add("iRacing app.ini not found at $appIniPath")
}

# Repair CrewChief user.config audio GUID ONLY when NOT -DryRun, sim stopped, and CrewChief not running
if ((-not $DryRun) -and $ccAudioNeedsRepair -and $ccConfigFile -and $winDefEndpoint) {
    $sNow = Get-SafetyState
    $ccRunning = [bool](Get-Process -Name 'CrewChiefV4' -ErrorAction SilentlyContinue)
    if (-not $sNow.Busy -and -not $ccRunning) {
        try {
            Copy-Item -LiteralPath $ccConfigFile.FullName -Destination ($ccConfigFile.FullName + '.nightly.bak') -Force
            [xml]$ccXml = Get-Content -LiteralPath $ccConfigFile.FullName -Raw -Encoding UTF8
            $changed = $false
            foreach ($s in $ccXml.configuration.userSettings.'CrewChiefV4.Properties.Settings'.setting) {
                if ($s.name -in @('NAUDIO_DEVICE_GUID_MESSAGES', 'NAUDIO_DEVICE_GUID_BACKGROUND')) {
                    if ($s.value -ne $winDefEndpoint) {
                        $s.value = $winDefEndpoint
                        $changed = $true
                    }
                }
            }
            if ($changed) {
                $ccXml.Save($ccConfigFile.FullName)
                $msg = "Repaired CrewChief user.config NAUDIO_DEVICE_GUID_* -> $winDefEndpoint ($winDefName)"
                Write-MaintLog "audio: $msg"
                $actionsTaken.Add($msg)
            }
        } catch {
            Write-MaintLog "audio: failed to repair CrewChief user.config: $($_.Exception.Message)"
        }
    }
}

$audioStatus = if ($audioIssues.Count -eq 0) { 'ok' } elseif (-not $DryRun -and $actionsTaken.Count -gt 0) { 'ok' } else { 'warn' }
$audioDetail = if ($audioIssues.Count -eq 0) {
    "Default='$winDefName' ($winDefGuid); CrewChief & app.ini audio aligned, no dead GUIDs"
} else {
    "Default='$winDefName' ($winDefGuid); $($audioIssues.Count) issue(s): " + ($audioIssues -join '; ')
}
Add-Check -Id 'audio_hygiene' -Name 'Audio & Config Hygiene' -Status $audioStatus -Detail $audioDetail -Data ([ordered]@{
    windowsDefaultId   = $winDefEndpoint
    windowsDefaultGuid = $winDefGuid
    windowsDefaultName = $winDefName
    crewChiefMessages  = $ccMsgGuid
    crewChiefBg        = $ccBgGuid
    crewChiefMatches   = ($ccMsgParsed -eq $winDefGuid -and $ccBgParsed -eq $winDefGuid)
    appIni             = $iniAudit
    issues             = $audioIssues.ToArray()
})

# ============================================================================
# JOB 4 — HARDWARE & SERVICES TRUTH CHECK
# ============================================================================

# 4a. irdash.exe (:8199/health)
$irdashProc = @(Get-Process -Name 'irdash' -ErrorAction SilentlyContinue)
$irdashHealth = Invoke-HttpGetJson -Url 'http://127.0.0.1:8199/health' -TimeoutMs 3000
$badApps = @()
if ($irdashHealth.Ok -and $irdashHealth.Json -and $irdashHealth.Json.apps) {
    $badApps = @($irdashHealth.Json.apps | Where-Object { $_.state -notin @('ok', 'live') } | ForEach-Object { "$($_.name)=$($_.state)" })
}
$irdashStatus = if ($irdashProc.Count -gt 0 -and $irdashHealth.Ok -and $badApps.Count -eq 0) { 'ok' }
                elseif ($irdashProc.Count -gt 0 -and $irdashHealth.Ok) { 'warn' }
                else { 'fail' }
$irdashDetail = if ($irdashHealth.Ok) {
    $appSummary = if ($badApps.Count -eq 0) { 'all apps ok/live' } else { 'degraded: ' + ($badApps -join ', ') }
    "irdash.exe PID $($irdashProc[0].Id) HTTP 200 ($($irdashHealth.Ms) ms); $appSummary"
} else {
    "irdash.exe procs=$($irdashProc.Count), :8199/health unreachable ($($irdashHealth.Error))"
}
Add-Check -Id 'irdash_health' -Name 'Paddock irdash (:8199)' -Status $irdashStatus -Detail $irdashDetail -Data ([ordered]@{
    pid       = $(if ($irdashProc.Count -gt 0) { $irdashProc[0].Id } else { $null })
    httpCode  = $irdashHealth.Code
    latencyMs = $irdashHealth.Ms
    badApps   = $badApps
})

# 4b. paddock_voice.py (:8198/health)
$voiceHealth = Invoke-HttpGetJson -Url 'http://127.0.0.1:8198/health' -TimeoutMs 2500
$voiceOk = $voiceHealth.Ok -and $voiceHealth.Json -and ([bool]$voiceHealth.Json.ok)
$voiceStatus = if ($voiceOk -and $voiceHealth.Json.kokoroReady) { 'ok' } elseif ($voiceOk) { 'warn' } else { 'fail' }
$voiceDetail = if ($voiceOk) {
    "HTTP 200 ($($voiceHealth.Ms) ms) | state=$($voiceHealth.Json.state) mode=$($voiceHealth.Json.mode) kokoroReady=$($voiceHealth.Json.kokoroReady) stt=$($voiceHealth.Json.sttBackend) tts=$($voiceHealth.Json.ttsBackend)"
} else {
    "paddock_voice.py :8198/health unreachable ($($voiceHealth.Error))"
}
Add-Check -Id 'voice_health' -Name 'AI Pit Radio Voice Sidecar (:8198)' -Status $voiceStatus -Detail $voiceDetail -Data ([ordered]@{
    httpCode    = $voiceHealth.Code
    latencyMs   = $voiceHealth.Ms
    state       = $(if ($voiceHealth.Json) { $voiceHealth.Json.state } else { '' })
    kokoroReady = $(if ($voiceHealth.Json) { [bool]$voiceHealth.Json.kokoroReady } else { $false })
})

# 4c. SimHub.txt COM10 / Pipe errors + License status
$simhubLogPath = 'C:\Program Files (x86)\SimHub\Logs\SimHub.txt'
$simhubRunning = [bool](Get-Process -Name 'SimHubWPF' -ErrorAction SilentlyContinue)
$simhubLicense = 'Unknown'
$simhubErrs    = New-Object Collections.Generic.List[string]
if (Test-Path -LiteralPath $simhubLogPath) {
    try {
        $tailLines = @(Get-Content -LiteralPath $simhubLogPath -Tail 600 -ErrorAction SilentlyContinue)
        foreach ($l in $tailLines) {
            if ($l -match 'License status\s*:\s*(.+)$') { $simhubLicense = $Matches[1].Trim() }
            if ($l -match '^\[\d{4}-\d{2}-\d{2}[^\]]*\]\s*(ERROR|WARN).*(COM10|PipeServerBase|PipeBitmapDisplay|VOCORE.*lost|Pipe)') {
                $simhubErrs.Add($l.Trim())
            }
        }
        # If license line was earlier than tail 600, scan from top for latest License status
        if ($simhubLicense -eq 'Unknown') {
            $licMatch = Select-String -LiteralPath $simhubLogPath -Pattern 'License status\s*:\s*(.+)$' -ErrorAction SilentlyContinue | Select-Object -Last 1
            if ($licMatch) { $simhubLicense = $licMatch.Matches[0].Groups[1].Value.Trim() }
        }
    } catch { }
}
$simhubStatus = if (-not $simhubRunning) { 'warn' } elseif ($simhubErrs.Count -gt 0) { 'warn' } else { 'ok' }
$lastShErr = if ($simhubErrs.Count -gt 0) { $simhubErrs[$simhubErrs.Count - 1] } else { '' }
if ($lastShErr.Length -gt 160) { $lastShErr = $lastShErr.Substring(0, 160) + '...' }
$simhubDetail = "running=$simhubRunning | version=$verSimHub | license=$simhubLicense | recent COM10/Pipe errors=$($simhubErrs.Count)" + $(if ($lastShErr) { " (latest: $lastShErr)" } else { '' })
Add-Check -Id 'simhub_health' -Name 'SimHub Logs & License' -Status $simhubStatus -Detail $simhubDetail -Data ([ordered]@{
    running       = $simhubRunning
    version       = $verSimHub
    license       = $simhubLicense
    recentErrors  = $simhubErrs.Count
    latestError   = $lastShErr
})

# 4d. Simucube USB (VID_16D0)
$scDevices = @()
try {
    $scDevices = @(Get-PnpDevice -ErrorAction SilentlyContinue | Where-Object { $_.InstanceId -match 'VID_16D0' })
} catch { }
$scOkDevices = @($scDevices | Where-Object { $_.Status -eq 'OK' })
$scStatus = if ($scOkDevices.Count -gt 0) { 'ok' } else { 'fail' }
$scNames = @($scOkDevices | ForEach-Object { "$($_.FriendlyName) [$($_.Class)]" })
Add-Check -Id 'simucube_usb' -Name 'Simucube Wheelbase USB (VID_16D0)' -Status $scStatus -Detail "$($scOkDevices.Count) active VID_16D0 device(s) ($($scDevices.Count) total PnP entries)" -Data ([ordered]@{
    activeCount   = $scOkDevices.Count
    totalEntries  = $scDevices.Count
    activeDevices = $scNames
})

# 4e. SensitHaptics (cockpit_v2 + Haptic Core audio endpoint)
$sensitProc = @(Get-Process -Name 'cockpit_v2' -ErrorAction SilentlyContinue)
$sensitAudio = $renderMap.Values | Where-Object { $_.Name -match 'Sensit!' -and $_.Active } | Select-Object -First 1
$sensitStatus = if ($sensitProc.Count -gt 0 -and $sensitAudio) { 'ok' } elseif ($sensitProc.Count -gt 0 -or $sensitAudio) { 'warn' } else { 'fail' }
$sensitDetail = "cockpit_v2=$(if ($sensitProc.Count -gt 0) { "running (PID $($sensitProc[0].Id))" } else { 'stopped' }) | audioEndpoint=$(if ($sensitAudio) { "$($sensitAudio.Name) (Active)" } else { 'missing/inactive' })"
Add-Check -Id 'sensit_haptics' -Name 'SensitHaptics (cockpit_v2)' -Status $sensitStatus -Detail $sensitDetail -Data ([ordered]@{
    running       = ($sensitProc.Count -gt 0)
    pid           = $(if ($sensitProc.Count -gt 0) { $sensitProc[0].Id } else { $null })
    version       = $verSensit
    audioActive   = [bool]$sensitAudio
    audioEndpoint = $(if ($sensitAudio) { $sensitAudio.Name } else { '' })
})

# 4f. Home Assistant & HomeKit Bridge (tools\home-ctl.py doctor)
$pyExe = Join-Path $RootDir 'tools\python\python.exe'
if (-not (Test-Path -LiteralPath $pyExe)) { $pyExe = 'python.exe' }
$homeCtl = Join-Path $RootDir 'tools\home-ctl.py'
$haStatus = 'fail'
$haDetail = 'tools\home-ctl.py not found'
$haData = [ordered]@{}
if (Test-Path -LiteralPath $homeCtl) {
    $haRes = Run-ExternalWithTimeout -FilePath $pyExe -Arguments @($homeCtl, 'doctor') -TimeoutMs 12000
    if ($haRes.TimedOut) {
        $haStatus = 'fail'
        $haDetail = 'home-ctl.py doctor timed out after 12 s'
    } elseif ($haRes.ExitCode -ne 0) {
        $haStatus = 'fail'
        $errTxt = ($haRes.StdErr + ' ' + $haRes.StdOut).Trim()
        if ($errTxt.Length -gt 200) { $errTxt = $errTxt.Substring(0, 200) }
        $haDetail = "home-ctl.py doctor failed (exit $($haRes.ExitCode)): $errTxt"
    } else {
        $haLines = @($haRes.StdOut.Trim() -split "`r?`n")
        $haVer = ''
        $unavail = -1
        $hkStatus = ''
        $hkExposed = 0
        foreach ($hl in $haLines) {
            if ($hl -match 'HA Core\s+(\S+)') { $haVer = $Matches[1] }
            if ($hl -match 'Unavailable core entities:\s*(\d+)') { $unavail = [int]$Matches[1] }
            if ($hl -match 'HomeKit Bridge status=(\S+)\s*\|\s*exposed=(\d+)') {
                $hkStatus = $Matches[1]
                $hkExposed = [int]$Matches[2]
            }
        }
        $haStatus = if ($haVer -and $unavail -eq 0 -and $hkStatus -eq '1') { 'ok' }
                    elseif ($haVer) { 'warn' }
                    else { 'fail' }
        $haDetail = "HA Core $haVer | unavailable=$unavail | HomeKit status=$hkStatus (exposed=$hkExposed)"
        $haData = [ordered]@{
            haVersion          = $haVer
            unavailableCount   = $unavail
            homeKitStatus      = $hkStatus
            homeKitExposed     = $hkExposed
            rawOutput          = $haLines
        }
    }
}
Add-Check -Id 'home_assistant' -Name 'Home Assistant & HomeKit Bridge' -Status $haStatus -Detail $haDetail -Data $haData

# ============================================================================
# JOB 5 — STRUCTURED MORNING TRUTH REPORT
# ============================================================================
$swTotal.Stop()

$failCount = @($checks | Where-Object { $_.status -eq 'fail' }).Count
$warnCount = @($checks | Where-Object { $_.status -eq 'warn' }).Count
$okCount   = @($checks | Where-Object { $_.status -eq 'ok' }).Count
$overallStatus = if ($failCount -gt 0) { 'fail' } elseif ($warnCount -gt 0) { 'warn' } else { 'ok' }

$warnNames = @($checks | Where-Object { $_.status -in @('warn', 'fail') } | ForEach-Object { "$($_.id):$($_.status)" })
$summary = if ($overallStatus -eq 'ok') {
    "All $okCount nightly checks passed; C:\ free $diskFreeGb GB; $($updatesAvail.Count) winget upgrade(s) available."
} else {
    "$okCount ok, $warnCount warn, $failCount fail ($($warnNames -join ', ')); C:\ free $diskFreeGb GB (reclaimable $reclaimableGb GB); $($updatesAvail.Count) winget upgrade(s)."
}

$modeStr = if ($isDryRun) { 'dry-run' } else { 'live' }
$report = [ordered]@{
    timestamp         = (Get-Date -Format 'yyyy-MM-ddTHH:mm:ssK')
    mode              = $modeStr
    status            = $overallStatus
    summary           = $summary
    durationMs        = [int]$swTotal.ElapsedMilliseconds
    safetyGate        = [ordered]@{
        simRunning    = $safety.SimRunning
        rigBusy       = $safety.Busy
        rigBusyReason = $safety.Reason
    }
    diskFreeGb        = $diskFreeGb
    diskTotalGb       = $diskTotalGb
    reclaimableGb     = $reclaimableGb
    reclaimableCount  = $sortedEligible.Count
    installedVersions = $installedVers
    updatesAvailable  = $updatesAvail.ToArray()
    checks            = $checks.ToArray()
    actionsTaken      = $actionsTaken.ToArray()
}

try {
    if (-not (Test-Path -LiteralPath $DashDir)) {
        New-Item -ItemType Directory -Path $DashDir -Force | Out-Null
    }
    $jsonOut = $report | ConvertTo-Json -Depth 6
    $tmpPath = $ReportFile + '.tmp'
    [IO.File]::WriteAllText($tmpPath, $jsonOut, (New-Object Text.UTF8Encoding($false)))
    Move-Item -LiteralPath $tmpPath -Destination $ReportFile -Force
} catch {
    Write-MaintLog "error: failed to write report $ReportFile : $($_.Exception.Message)"
    Write-Error "Failed to write report $ReportFile : $($_.Exception.Message)"
    exit 1
}

Write-MaintLog "completed status=$overallStatus durationMs=$($report.durationMs) freeGb=$diskFreeGb actions=$($actionsTaken.Count) :: $summary"

# Concise human-readable stdout
Write-Output ("=== Paddock Nightly Maintenance [{0}] ===" -f $report.mode.ToUpper())
Write-Output ("Status  : {0} ({1} ms)" -f $overallStatus.ToUpper(), $report.durationMs)
Write-Output ("Summary : {0}" -f $summary)
Write-Output ("Report  : {0}" -f $ReportFile)
Write-Output ""
foreach ($c in $checks) {
    $tag = $c.status.ToUpper().PadRight(4)
    Write-Output ("  [{0}] {1}: {2}" -f $tag, $c.name, $c.detail)
}
if ($actionsTaken.Count -gt 0) {
    Write-Output ""
    Write-Output "Actions Taken:"
    foreach ($a in $actionsTaken) { Write-Output "  - $a" }
}
exit 0
