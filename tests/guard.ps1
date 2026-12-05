# Shared safety guard for every test (dot-source it first:  . (Join-Path $PSScriptRoot 'guard.ps1')).
# Why: on 2026-10-09 test runs collided twice with Peter's real races (a pretend race on his top screen, overlays and
# CrewChief stopped 10 s before his session ended). Tests must never run while he is racing or about to.
#
#   Assert-RigFree              stop now if the sim is running or a START key was pressed in the last 10 minutes
#                               (W55: or his official race is 60 min away to 45 min gone: Get-RaceSoonWhy)
#   Assert-RigFree -NeedAway    also require 10 minutes with no keyboard/mouse input (for tests that start the real sim
#                               or click in the iRacing app themselves: actions, mydrive, friends -Live)
#   Assert-RigFree -Where 'x'   use between sections; throws (so the test's finally block puts everything back)
#   $env:RIG_TEST_OWNS_SIM=1    set by a test right after IT started the sim, so its own sim does not stop it
#   Enter-TestLock 'name'       live tests take turns: waits up to 15 min for another live test (named mutex), then Assert-RigFree
#   Exit-TestLock               release it in the test's finally (the mutex also frees itself when the process ends)
#
# irdash itself also refuses the test hook (HTTP 409) while a real session is on (dash\src\irdash.cs Sdk.RealBusy).
Add-Type @'
using System; using System.Runtime.InteropServices;
public static class RigGuard {
  [StructLayout(LayoutKind.Sequential)] struct LII { public uint cbSize; public uint dwTime; }
  [DllImport("user32.dll")] static extern bool GetLastInputInfo(ref LII p);
  public static double IdleMinutes() { LII l = new LII(); l.cbSize = 8; if (!GetLastInputInfo(ref l)) return 0; return ((uint)Environment.TickCount - l.dwTime) / 60000.0; }
}
'@ -ErrorAction SilentlyContinue

# Keep the screens awake while a test runs (2026-10-11): at night Windows puts the session to sleep after 15 minutes without
# input and Chrome then stops painting its kiosk window. The real top screen froze at 01:48 and data-test's flag pictures
# (taken at 01:55) were all that frozen home page. This is the same request a video player makes: it lasts only as long as
# this PowerShell process lives, changes no Windows setting and does not count as keyboard/mouse input (IdleMinutes is unchanged).
Add-Type @'
using System; using System.Runtime.InteropServices;
public static class RigAwake {
  [DllImport("kernel32.dll")] static extern uint SetThreadExecutionState(uint flags);
  public static void Keep() { SetThreadExecutionState(0x80000000 | 0x00000002 | 0x00000001); }   // ES_CONTINUOUS | ES_DISPLAY_REQUIRED | ES_SYSTEM_REQUIRED
}
'@ -ErrorAction SilentlyContinue
try { [RigAwake]::Keep() } catch { }

# 2026-11-14: a whole deck journey ran while the PC was locked; irdeck rightly refused every click ("another window (LockApp)
# covers the click spot") and the run said nothing. A test that clicks in iRacing's window needs the lock screen away.
Add-Type @'
using System; using System.Runtime.InteropServices; using System.Diagnostics;
public static class RigLock {
  [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  public static string Reason() {
    IntPtr h = GetForegroundWindow(); if (h == IntPtr.Zero) return "no window is in front (the PC is locked or the screens are off)";
    uint pid; GetWindowThreadProcessId(h, out pid); if (pid == 0) return "no window is in front (the PC is locked)";
    try { string n = Process.GetProcessById((int)pid).ProcessName; if (n.StartsWith("LockApp", StringComparison.OrdinalIgnoreCase)) return "the PC is locked (the lock screen is in front)"; } catch { }
    return null;
  }
}
'@ -ErrorAction SilentlyContinue

# W20-A (finder pass 17): the live irdash, dash\test-hook.on, dash\deploy.lock and dash\start-mark.txt belong to the MAIN
# checkout. A test run from a git worktree used to look for them in its own folder, so it never saw another test's hook or
# lock. Get-LiveRoot returns the main checkout's folder (the parent of git's common dir when that differs from the git dir),
# else this checkout's own folder. Every suite builds the hook and lock paths from $script:LiveRoot.
# PADDOCK_PRETEND_WORKTREE=1 makes the guard behave as if it ran in a worktree (for its own test).
function Get-WorktreeMain {
  $own = Split-Path -Parent $PSScriptRoot
  try {
    $o = @(& git -C $own rev-parse --path-format=absolute --git-common-dir --git-dir 2>$null)
    if ($LASTEXITCODE -eq 0 -and $o.Count -ge 2) {
      $common = ([string]$o[0]).Trim().Replace('/', '\').TrimEnd('\'); $gd = ([string]$o[1]).Trim().Replace('/', '\').TrimEnd('\')
      if ($common -and $gd -and $common -ne $gd) { return (Split-Path -Parent $common) }
      return $null
    }
  } catch { }
  # no git on the path: a worktree's .git is a FILE that says "gitdir: <main>\.git\worktrees\<name>"
  $dotGit = Join-Path $own '.git'
  if (Test-Path -LiteralPath $dotGit -PathType Leaf) {
    $t = [IO.File]::ReadAllText($dotGit)
    if ($t -match 'gitdir:\s*(.+?)[\\/]\.git[\\/]worktrees[\\/]') { return $Matches[1].Trim().Replace('/', '\') }
  }
  return $null
}
function Test-InWorktree {
  if ($env:PADDOCK_PRETEND_WORKTREE -eq '1') { return $true }
  return [bool](Get-WorktreeMain)
}
function Get-LiveRoot {
  $own = Split-Path -Parent $PSScriptRoot
  if ($env:PADDOCK_PRETEND_WORKTREE -eq '1') { return $own }
  $main = Get-WorktreeMain
  if ($main) { return $main }
  return $own
}
$script:LiveRoot = Get-LiveRoot
$script:guardRoot = $script:LiveRoot

# W43-B2: the guard at the moment of sending. From a worktree (without the lead's PADDOCK_LIVE_FROM_WORKTREE=1) Invoke-WebRequest and
# Invoke-RestMethod are shadowed by the two functions below: a request to the live port 8199 (localhost, 127.0.0.1, [::1]) that is not a
# GET of a read route is refused BEFORE any connection ("NOT RUN: worktree (a live send was refused: <method> <path>)"). Port 8298/8299
# (the pretend irdash) and every other host pass untouched. No suite uses curl.exe (checked 2026-12-05).
# .NET senders (HttpWebRequest, WebClient) cannot be shadowed by a function, so a suite that uses one is still judged by its TEXT
# (Test-SendsToLive below, W43-B's rule narrowed to those few files). The .cs harnesses never send to 8199 (they run their own Server
# on a test port; the 8199 in them is only an asserted string).
# PADDOCK_GUARD_THROW=1 (the guard's own test) throws instead of printing the line and exiting 3; $global:PaddockRealSend, when set,
# stands in for the real cmdlet (a seam so the test can prove nothing was sent).
function Test-LiveSendAllowed([string]$uri, [string]$method, [bool]$hasBody) {
  $u = $null; try { $u = [Uri]$uri } catch { return $true }
  if (-not $u.IsAbsoluteUri -or $u.Port -ne 8199) { return $true }
  if (-not $u.IsLoopback) { return $true }   # localhost, 127.0.0.1 and [::1]
  if ($method -ne 'GET' -or $hasBody) { return $false }
  $p = $u.AbsolutePath
  if ($p -match '^/(state|health|doctor|api/library|api/review|api/addon|api/voice|api/settings|deck/summary|phone/state|phone/?$|replay|sessions|official|app/|v2/|vault/recorder|trackmap)') { return $true }
  return [bool]($p -match '\.(js|css|html|json|png|jpg|jpeg|svg|ico|woff2?|webp|mp4|webm)$')
}
function Test-GuardSend([object[]]$a) {
  $uri = $null; $method = 'GET'; $body = $false
  $valued = 'Method','Body','ContentType','TimeoutSec','Headers','OutFile','InFile','UserAgent','Credential','WebSession','SessionVariable','MaximumRedirection','Proxy','Authentication','Token','Form','TransferEncoding','CustomMethod','Certificate','CertificateThumbprint'
  for ($i = 0; $i -lt $a.Count; $i++) {
    $t = $a[$i]
    if ($t -is [string] -and $t -match '^-([A-Za-z]+):?$') {
      $n = $Matches[1]
      if ($n -eq 'Uri' -or ('Uri'.StartsWith($n, 'OrdinalIgnoreCase') -and $n.Length -ge 2)) { $uri = [string]$a[$i + 1]; $i++; continue }
      $hit = $valued | Where-Object { $_.StartsWith($n, 'OrdinalIgnoreCase') } | Select-Object -First 1
      if ($hit) {
        if ($hit -in 'Method', 'CustomMethod') { $method = ([string]$a[$i + 1]).ToUpper() }
        if ($hit -in 'Body', 'InFile', 'Form') { $body = $true }
        $i++
      }
      continue
    }
    if (-not $uri) { $uri = [string]$t }
  }
  if ($uri -and -not (Test-LiveSendAllowed $uri $method $body)) {
    $path = try { ([Uri]$uri).PathAndQuery } catch { $uri }
    $msg = "NOT RUN: worktree (a live send was refused: $method $path)"
    if ($env:PADDOCK_GUARD_THROW -eq '1') { throw $msg }
    Write-Output $msg; exit 3
  }
}
if ($env:PADDOCK_LIVE_FROM_WORKTREE -ne '1' -and (Test-InWorktree)) {
  function global:Invoke-WebRequest { Test-GuardSend $args; if ($global:PaddockRealSend) { & $global:PaddockRealSend 'Invoke-WebRequest' } else { Microsoft.PowerShell.Utility\Invoke-WebRequest @args } }
  function global:Invoke-RestMethod { Test-GuardSend $args; if ($global:PaddockRealSend) { & $global:PaddockRealSend 'Invoke-RestMethod' } else { Microsoft.PowerShell.Utility\Invoke-RestMethod @args } }
}

# W43-B (narrowed by W43-B2): only suites that send with .NET classes the wrappers cannot see are refused by text: their own
# (non-comment) text names the live port 8199 with a route that does something or a POST. # paddock-offline: exempts a suite.
function Test-SendsToLive([string]$path) {
  if (Select-String -LiteralPath $path -Pattern '^# paddock-offline:' -Quiet) { return $false }
  $t = (@(Get-Content -LiteralPath $path) | Where-Object { $_ -notmatch '^\s*#' }) -join "`n"
  if ($t -notmatch 'HttpWebRequest|Net\.WebClient|HttpClient') { return $false }
  if ($t -notmatch '(localhost|127\.0\.0\.1|\[::1\]):8199|\$port\s*=\s*8199') { return $false }
  return [bool]($t -match '/api/(do|guest/do|keymsg|doctor/run|nightly/run|open|test)\b|/phone/(pair|revoke)\b|-Method\s+[''"]?POST')
}

# W20-A: a suite that calls /api/do on the live irdash (port 8199) from a worktree would press the real rig's irdash with a
# worktree's idea of the hook and lock. It stops with "NOT RUN: worktree" unless the lead sets PADDOCK_LIVE_FROM_WORKTREE=1.
function Get-WorktreeRefusal {
  if ($env:PADDOCK_LIVE_FROM_WORKTREE -eq '1') { return $null }
  if (-not (Test-InWorktree)) { return $null }
  $s = $null
  foreach ($f in (Get-PSCallStack)) { if ($f.ScriptName -and ((Split-Path -Leaf $f.ScriptName) -ne 'guard.ps1')) { $s = $f.ScriptName; break } }
  if ($s -and (Test-Path -LiteralPath $s) -and (Select-String -LiteralPath $s -Pattern '^# paddock-offline:' -Quiet)) { return $null }   # W43-B: a suite that declares it only carries such text
  if ($s -and (Test-Path -LiteralPath $s) -and (Select-String -LiteralPath $s -Pattern '^[^#]*LiveRoot[^#]*(test-hook\.on|deploy\.lock)' -Quiet)) { return "NOT RUN: worktree (live irdash is main's)" }
  if ($s -and (Test-Path -LiteralPath $s) -and (Test-SendsToLive $s)) { return "NOT RUN: worktree (this suite sends to the live irdash)" }
  return $null
}

function Get-RigBusy {
  if (-not $env:RIG_TEST_OWNS_SIM -and (Get-Process iRacingSim64DX11 -ErrorAction SilentlyContinue)) { return 'the iRacing sim is running' }
  $mark = Join-Path $script:guardRoot 'dash\start-mark.txt'
  if (Test-Path $mark) {
    $p = ([IO.File]::ReadAllText($mark)).Split("`t")
    $t = 0L
    if ($p.Count -gt 1 -and $p[1].Trim() -ne 'TEST' -and [long]::TryParse($p[0], [ref]$t)) {
      $age = ([DateTime]::UtcNow - (New-Object DateTime $t, ([DateTimeKind]::Utc))).TotalMinutes
      if ($age -lt 10 -and -not $env:RIG_TEST_OWNS_SIM) { return "a START key was pressed $([math]::Round($age, 1)) minutes ago" }
    }
  }
  return (Get-RaceSoonWhy)
}

# W55 (findings-pass-44): deploys, tests, add-on installs and deck-refresh were not blocked before the sim starts. From 60 min before
# to 45 min after his race they are: his race = /official hisRace (irdash's official.cs HisRaceUtc: the first race of his series at or
# after the evening hour, the same one RigState.RaceSoon reads; his series races every 30 min, so HOME's next race would block all day).
# One short GET (2 s) at most every 30 s per process; irdash down or an older irdash without hisRace = not busy for this reason.
# PADDOCK_PRETEND_RACE_IN_MIN (read only when PADDOCK_TEST=1; negative = started that long ago) lets the guard's own test prove it.
$script:raceLook = $null; $script:raceLookAt = [DateTime]::MinValue
# the seconds to his race from /official's text ("hisRace":{"t":"...","inSec":-120}); $null = none, or an older irdash without it
function Get-HisRaceSec([string]$txt) {
  $m = [regex]::Match("$txt", '"hisRace":\{"t":"[^"]*","inSec":(-?\d+)\}')
  if ($m.Success) { return [double]$m.Groups[1].Value }
  return $null
}
# W56: his race's start (UTC) from /official's text or schedule.json ("hisRace":{"t":"2026-12-06T23:15:00Z",...}); $null = none. The clock decides,
# not a snapshot's inSec (a snapshot up to 30 min old would say "in 10 min" for a race that started).
function Get-HisRaceT([string]$txt) {
  $m = [regex]::Match("$txt", '"hisRace":\{"t":"([^"]*)"')
  if (-not $m.Success) { return $null }
  $d = [DateTime]::MinValue
  if ([DateTime]::TryParse($m.Groups[1].Value, [Globalization.CultureInfo]::InvariantCulture, ([Globalization.DateTimeStyles]::AdjustToUniversal -bor [Globalization.DateTimeStyles]::AssumeUniversal), [ref]$d)) { return $d }
  return $null
}
function Get-RaceSoonWhy {
  $inMin = $null
  if ($env:PADDOCK_TEST -eq '1' -and "$env:PADDOCK_PRETEND_RACE_IN_MIN" -ne '') {
    $v = 0.0; if ([double]::TryParse($env:PADDOCK_PRETEND_RACE_IN_MIN, [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$v)) { $inMin = $v }
  } else {
    if (([DateTime]::UtcNow - $script:raceLookAt).TotalSeconds -lt 30) { $rt = $script:raceLook }
    else {
      $rt = $null
      try {
        $rq = [Net.HttpWebRequest]::Create('http://127.0.0.1:8199/official'); $rq.Method = 'GET'; $rq.Timeout = 2000; $rq.ReadWriteTimeout = 2000
        $rs = $rq.GetResponse(); try { $txt = (New-Object IO.StreamReader($rs.GetResponseStream(), [Text.Encoding]::UTF8)).ReadToEnd() } finally { $rs.Close() }
        $rt = Get-HisRaceT $txt
      } catch { $rt = $null }
      # irdash down, slow, or no hisRace yet: the schedule file irdash wrote last (data\official\schedule.json); none there = not busy for this reason
      if ($null -eq $rt) {
        try { $sf = Join-Path (Split-Path -Parent $PSScriptRoot) 'data\official\schedule.json'; if (Test-Path $sf) { $rt = Get-HisRaceT ([IO.File]::ReadAllText($sf)) } } catch { $rt = $null }
      }
      $script:raceLook = $rt; $script:raceLookAt = [DateTime]::UtcNow
    }
    if ($null -ne $rt) { $inMin = ($rt - [DateTime]::UtcNow).TotalMinutes }
  }
  if ($null -eq $inMin) { return $null }
  if ($inMin -gt 0 -and $inMin -le 60) { return "an official race is $([math]::Ceiling($inMin)) min away" }
  if ($inMin -le 0 -and $inMin -ge -45) { return "an official race started $([math]::Floor(-$inMin)) min ago" }
  return $null
}
function Assert-RigFree([switch]$NeedAway, [string]$Where = '', [switch]$Offline) {   # -Offline: an offline part of a live suite (gallery -SettleOnly) may run from a worktree
  $wt = if ($Offline) { $null } else { Get-WorktreeRefusal }
  if ($wt) { if ($Where) { throw $wt }; Write-Output $wt; exit 3 }
  $why = Get-RigBusy
  if (-not $why -and $NeedAway) {
    $idle = [RigGuard]::IdleMinutes()
    $need = 10.0
# input this test produced itself (airace typing, quit clicks) is not Peter: tests touch tests\last\own-input.txt after each command they send
$own = Join-Path (Split-Path -Parent $PSScriptRoot) 'tests\last\own-input.txt'
if ($env:RIG_TEST_OWNS_SIM -and (Test-Path $own)) { $lastInput = (Get-Date).AddMinutes(-$idle); if ($lastInput -le (Get-Item $own).LastWriteTime.AddSeconds(3)) { $idle = 999 } }
# Peter said in chat he is away (the lead writes away-ok.txt, valid 60 min): 30 s without input is enough; touching the PC still stops a test
$okf = Join-Path (Split-Path -Parent $PSScriptRoot) 'away-ok.txt'
if ((Test-Path $okf) -and ((Get-Date) - (Get-Item $okf).LastWriteTime).TotalMinutes -lt 60) { $need = 0.5 }
if ($idle -lt $need) { $why = "Peter used the PC $([math]::Round($idle, 1)) minutes ago (this test drives the real sim; it needs him away for $need minutes)" }
    if (-not $why) { $lk = try { [RigLock]::Reason() } catch { $null }; if ($lk) { $why = "$lk; this test clicks in iRacing's window, so it waits for the PC to be unlocked" } }
  }
  if (-not $why) { return }
  $msg = if ($Where) { "NOT SAFE TO GO ON: $why (at '$Where'). Stopping and putting everything back." } else { "NOT SAFE TO TEST: $why. Nothing was changed." }
  if ($Where) { throw $msg }
  Write-Output $msg
  exit 3
}

# One live test at a time (2026-10-11): live tests share dash\test-hook.on, dash\deploy.lock and the Chrome debugging
# ports, so two at once break each other. The named mutex is machine-wide; a test waits for the other one to finish.
# Call Enter-TestLock before the test's try block and Exit-TestLock in its finally. If the holder process dies, Windows
# hands the mutex on (AbandonedMutexException = the lock is ours now).
$script:testLock = $null
function Enter-TestLock([string]$Who = 'a test', [double]$WaitMinutes = 15, [string]$Name = 'Global\PaddockLiveTest') {
  if ($script:testLock) { return }
  $mx = New-Object Threading.Mutex($false, $Name)
  $got = $false
  try { $got = $mx.WaitOne(0) } catch [Threading.AbandonedMutexException] { $got = $true }
  if (-not $got) {
    Write-Output "  waiting: another live test holds the test lock; $Who starts when it finishes (gives up after $WaitMinutes minutes)"
    $until = (Get-Date).AddMinutes($WaitMinutes)
    while (-not $got) {
      $left = [math]::Min(30000, [math]::Max(0, ($until - (Get-Date)).TotalMilliseconds))
      try { $got = $mx.WaitOne([int]$left) } catch [Threading.AbandonedMutexException] { $got = $true }
      if (-not $got -and (Get-Date) -ge $until) {
        $mx.Dispose()
        Write-Output "NOT RUN ($Who): another live test still holds the test lock after $WaitMinutes minutes. Nothing was changed."
        exit 3
      }
    }
  }
  $script:testLock = $mx
  Assert-RigFree   # the sim may have started while we waited
}

function Exit-TestLock {
  $mx = $script:testLock; if (-not $mx) { return }
  $script:testLock = $null
  try { $mx.ReleaseMutex() } catch { }
  try { $mx.Dispose() } catch { }
}
