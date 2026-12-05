# nightly.ps1 - the rig's night check (W5-4). irdash's own clock starts it at 03:00 (dash\src\nightly.cs); the lead can start it by hand.
# It CLICKS NOTHING and NEVER starts the sim. It looks at the rig, restarts the Stream Deck app once (the rig is free at night) and
# writes ONE honest line for RIG's screen:
#   tests\nightly.txt                      one line per night, newest last, 60 lines kept:  yyyy-MM-ddTHH:mm <TAB> 1|0 <TAB> text
#   tests\last\nightly-<yyyyMMdd>.txt      the full log, for the lead
# The words (Peter's): "Rig check 03:00: all good" / "...: 2 things: Stream Deck was not running (started it); ..." /
#   "...: skipped, Peter was at the PC" / "...: did not finish (irdash did not answer)". Never a stack trace.
# What the night does: 1 irdeck-cli state (sim off)  2 five dry key runs (keys-test.ps1 section 8: they refuse without a session)
#   3 /health, then the Rig Doctor's own check (/api/doctor/run?quiet=1)  4 Stream Deck restart through irdash (/api/nightly/deck),
#   then the app and the add-on must be back  5 (O1) the recorder (last drive recorded and joined) and the deck start page (app + profile on MAIN),
#   from irdash's read-only /api/nightly/checks  6 write the line.
# Needs the sim off, no START key in 10 minutes and 10 minutes without keyboard/mouse input (a locked PC is fine). Exit 0 always,
# except the guard's own exit 3 (irdash turns that into the "skipped" line). Whole run <= 10 minutes, BelowNormal.
# Parameters after -Base are for tests\nightly-test.ps1 only (a pretend irdash, a stand-in irdeck-cli, no waiting).
#   powershell -ExecutionPolicy Bypass -File tests\nightly.ps1
param([string]$Base = 'http://localhost:8199', [string]$Cli = '', [string]$OutDir = '',
      [switch]$Fast, [string]$TestBusy = '', [double]$TestIdle = -1, [switch]$NoLock, [int]$TestLocked = -1)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'guard.ps1')
try { [Diagnostics.Process]::GetCurrentProcess().PriorityClass = 'BelowNormal' } catch { }
$root = Split-Path -Parent $PSScriptRoot
if (-not $Cli) { $Cli = Join-Path $root 'irdeck-cli.exe' }
if (-not $OutDir) { $OutDir = $PSScriptRoot }
$lastDir = Join-Path $OutDir 'last'; New-Item -ItemType Directory -Force $lastDir | Out-Null
$lineFile = Join-Path $OutDir 'nightly.txt'
$logFile = Join-Path $lastDir ('nightly-' + (Get-Date -Format 'yyyyMMdd') + '.txt')
$began = Get-Date
$budget = [Diagnostics.Stopwatch]::StartNew()
$maxMinutes = 10          # the whole run; irdash kills it at 12
$script:log = New-Object Collections.Generic.List[string]
function Say($m) { $l = '{0} {1}' -f (Get-Date -Format 'HH:mm:ss'), $m; $script:log.Add($l); Write-Output $l }
function Nap([double]$sec) { Start-Sleep -Milliseconds ([int]([math]::Max(10, $(if ($Fast) { $sec * 20 } else { $sec * 1000 })))) }
function Over { $budget.Elapsed.TotalMinutes -ge $maxMinutes }
# the Windows lock screen is in front (guard.ps1's RigLock): the add-on's page does not run then (2026-11-14 21:02: irdash restarted at 21:00
# with the PC locked, the add-on came back only when Peter unlocked at 21:06), so a silent add-on is not a fault and the deck is not restarted
function Locked { if ($TestLocked -ge 0) { return ($TestLocked -eq 1) }; try { return ($null -ne [RigLock]::Reason()) } catch { return $false } }
$script:notChecked = New-Object Collections.Generic.List[string]
# Peter 2026-11-14: no sentences on his screens. The LINE names the things ("2 things: Stream Deck, spotter"); the sentences go to the log.
$script:names = New-Object Collections.Generic.List[string]
function Fault([string]$name, [string]$words) { $script:faults.Add($words); if (-not $script:names.Contains($name)) { $script:names.Add($name) } }
$k = if ($Fast) { 0.05 } else { 1 }     # the waits below shrink in a test; the real ones are 60 s (Doctor), 90 s (app back), 120 s (add-on back)

# one line for RIG, then the full log; keeps the newest 60 lines
function Finish([bool]$good, [string]$words) {
  $text = "Rig check 03:00: $words"
  $row = '{0}{1}{2}{3}' -f $began.ToString('yyyy-MM-ddTHH:mm'), "`t", $(if ($good) { '1' } else { '0' }), "`t$text"
  $keep = @(); if (Test-Path $lineFile) { $keep = @(Get-Content $lineFile | Where-Object { $_.Trim() }) }
  $keep = @($keep + $row); if ($keep.Count -gt 60) { $keep = $keep[($keep.Count - 60)..($keep.Count - 1)] }
  [IO.File]::WriteAllLines($lineFile, [string[]]$keep, (New-Object Text.UTF8Encoding($false)))
  Say "LINE: $text"
  try { [IO.File]::WriteAllLines($logFile, [string[]]$script:log, (New-Object Text.UTF8Encoding($false))) } catch { }
  exit 0
}
function Skipped([string]$why) { Say "skipped: $why"; Finish $false "skipped, $why" }
function NoAnswer([string]$what) { Say "no answer: $what"; Finish $false "did not finish ($what)" }

function Get-Json([string]$path, [int]$timeout = 8, [bool]$mark = $false) {
  $h = @{}; if ($mark) { $h['X-Paddock'] = '1' }
  $r = Invoke-WebRequest -UseBasicParsing -TimeoutSec $timeout -Headers $h -Uri ($Base + $path)
  $t = $r.Content; if ($t -is [byte[]]) { $t = [Text.Encoding]::UTF8.GetString($t) }
  try { return $t | ConvertFrom-Json } catch { return $t }
}
function Get-Apps {
  $h = Get-Json '/health'
  $m = @{}; foreach ($a in @($h.apps)) { $m[[string]$a.id] = [string]$a.state }
  return $m
}

try {
  Say "nightly check starts (irdash $Base)"
  # ---- 0. is the rig free? the sim off, no START key in 10 minutes, 10 minutes without keyboard/mouse (a locked PC is fine) ----
  $why = if ($TestBusy) { $TestBusy } else { Get-RigBusy }
  if ($why) { Skipped $(if ($why -match 'START key') { 'a START key was pressed lately' } elseif ($why -match 'sim is running') { 'the sim was running' } else { $why }) }
  $idle = if ($TestIdle -ge 0) { $TestIdle } else { [RigGuard]::IdleMinutes() }
  if ($idle -lt 10) { Skipped 'Peter was at the PC' }
  if (-not $NoLock) { Enter-TestLock 'nightly' 0 }     # another live test holds the rig: the guard exits 3 and irdash writes the "skipped" line

  # ---- 1. irdeck-cli state ----
  if (-not (Test-Path $Cli)) { NoAnswer 'irdeck-cli.exe is missing' }
  $st = ((& $Cli state 2>&1 | ForEach-Object { "$_" }) -join ' ')
  Say "state: $st"
  if ($st -notmatch 'sim=') { NoAnswer 'irdeck did not answer' }
  if ($st -notmatch 'sim=False') { Skipped 'the sim was running' }
  if ($st -match 'onTrack=True|telemetry=on') { Skipped 'Peter was driving' }

  $script:faults = New-Object Collections.Generic.List[string]; $faults = $script:faults

  # ---- 2. the five dry key runs: the exact commands and answers of tests\keys-test.ps1 section 8 (they refuse without a session) ----
  $dry = @(
    @{ label = 'pittoggle'; a = @('pittoggle');             rc = @(3); re = 'no sim session running' },
    @{ label = 'getout';    a = @('getout');                rc = @(3); re = 'no sim session running' },
    @{ label = 'skip';      a = @('skip');                  rc = @(3); re = 'no session is running' },
    @{ label = 'chat say';  a = @('chat', 'say', 'GG');     rc = @(3); re = 'no sim session running' },
    @{ label = 'tow';       a = @('tow', '--pretend', '0.4'); rc = @(0); re = 'stationary' })
  $badKeys = @()
  foreach ($d in $dry) {
    if (Over) { break }
    $o = ((& $Cli @($d.a) 2>&1 | ForEach-Object { "$_" }) -join "`n"); $rc = $LASTEXITCODE
    $good = ($o -notmatch 'ERROR |Exception|Unhandled') -and ($d.rc -contains $rc) -and ($o -match $d.re)
    Say ("key {0}: rc {1} {2}" -f $d.label, $rc, $(if ($good) { 'ok' } else { 'WRONG: ' + ($o -replace '\s+', ' ') }))
    if (-not $good) { $badKeys += $d.label }
  }
  if ($badKeys.Count -gt 0) { Fault 'deck keys' ('deck keys did not answer as expected (' + ($badKeys -join ', ') + ')') }

  # ---- 3. /health, then the Rig Doctor ----
  try { $pre = Get-Apps } catch { NoAnswer 'irdash did not answer' }
  Say ('health before: ' + (($pre.Keys | Sort-Object | ForEach-Object { "$_=$($pre[$_])" }) -join ' '))
  if ($pre['sim'] -eq 'live') { Skipped 'the sim was running' }
  $apps = @(@{ id = 'deck'; words = 'Stream Deck'; short = 'Stream Deck' }, @{ id = 'cc'; words = 'the spotter (CrewChief)'; short = 'spotter' }, @{ id = 'overlays'; words = 'the overlays'; short = 'overlays' })
  $was = @{}; foreach ($a in $apps) { if ($pre.ContainsKey($a.id) -and $pre[$a.id] -ne 'ok') { $was[$a.id] = $true } }
  if ($pre['sim'] -in @('stuck', 'loading', 'starting')) { Fault 'iRacing' "iRacing was $($pre['sim']) with no one driving" }

  try { $d0 = Get-Json '/doctor'; $ranBefore = [string]$d0.ranAt } catch { NoAnswer 'irdash did not answer' }
  [void](Invoke-WebRequest -UseBasicParsing -TimeoutSec 8 -Headers @{ 'X-Paddock' = '1' } -Uri ($Base + '/api/doctor/run?quiet=1'))
  $docDone = $false; $t0 = Get-Date
  while (((Get-Date) - $t0).TotalSeconds -lt (60 * $k) -and -not (Over)) {
    Nap 2
    try { $d = Get-Json '/doctor' } catch { NoAnswer 'irdash did not answer' }
    if (-not $d.running -and [string]$d.ranAt -ne $ranBefore -and $d.ranAt) { $docDone = $true; break }
  }
  if (-not $docDone) { Fault 'Rig Doctor' 'the rig check did not run' ; Say 'doctor: did not finish within 60 s' }
  else {
    Say "doctor: $($d.headline)"
    $mapped = @{ streamdeck = 'deck'; crewchief = 'cc'; overlays_running = 'overlays' }
    foreach ($it in @($d.items)) {
      # an add-on older than the one on disk is "ok" to the Doctor (it installs itself when Stream Deck restarts) but worth a word
      if ($it.id -eq 'streamdeck' -and $it.state -eq 'ok' -and [string]$it.detail -match 'ready to install') { Fault 'add-on update' 'the Stream Deck add-on is out of date'; Say "doctor item: $($it.detail)"; continue }
      if ($it.state -eq 'ok') { continue }
      # W31-B: the add-on line is said just above (streamdeck); VOICE (KEY NEEDED / NO MIC) waits on Peter and HOME shows it: not a night fault
      if ($it.id -in @('addon', 'voice')) { Say "doctor item: $($it.name): $($it.detail)"; continue }
      if ($it.id -eq 'streamdeck' -and [string]$it.detail -match 'silent|asleep' -and (Locked)) { Say "doctor item: $($it.detail) - not a fault, the PC is locked"; $script:notChecked.Add('the Stream Deck add-on (the PC is locked)'); continue }
      Say "doctor item: $($it.name) [$($it.state)]: $($it.detail) - $($it.fix)"
      if ($it.state -eq 'bad' -and $mapped.ContainsKey([string]$it.id) -and $was.ContainsKey($mapped[[string]$it.id])) { continue }   # "not running" is said already, in its own words
      Fault ([string]$it.name) (("{0}: {1}" -f $it.name, $it.detail).TrimEnd(': '))
    }
  }
  $post = $null; try { $post = Get-Apps } catch { NoAnswer 'irdash did not answer' }
  foreach ($a in $apps) {
    if (-not $was.ContainsKey($a.id)) { if ($post.ContainsKey($a.id) -and $post[$a.id] -ne 'ok') { Fault $a.short "$($a.words) stopped during the check" }; continue }
    Fault $a.short ("$($a.words) was not running (" + $(if ($post[$a.id] -eq 'ok') { 'started it' } else { 'could not start it' }) + ')')
  }

  # ---- 4. a real Stream Deck restart through irdash; then the app and the add-on must be back (not on a locked PC: the add-on cannot report back) ----
  if (Locked) { Say 'deck restart: not tonight (the PC is locked: the add-on cannot report back until it is unlocked)'; $script:notChecked.Add('the Stream Deck restart (the PC is locked)') }
  elseif (-not (Over)) {
    try { $r = Get-Json '/api/nightly/deck' 8 $true }
    catch [Net.WebException] {
      # irdash answered with a refusal (409: a session started, 403, 404): read its words; no answer at all is the outer catch's
      $resp = $_.Exception.Response
      if ($null -eq $resp) { throw }
      $sr = New-Object IO.StreamReader($resp.GetResponseStream()); $body = $sr.ReadToEnd(); $sr.Dispose(); $r = if ($body -match '^refused') { $body } else { "refused: $body" }
    }
    Say "deck restart asked: $r"
    if ("$r" -match 'refused') { Say 'deck restart refused by irdash'; Fault 'Stream Deck restart' "the Stream Deck restart was refused ($($r -replace '^refused:\s*', ''))" }
    else {
      $t1 = Get-Date; Nap 10; $appBack = $false; $addonBack = $false
      while (((Get-Date) - $t1).TotalSeconds -lt (120 * $k) -and -not (Over)) {
        try {
          $ap = Get-Apps
          if ($ap['deck'] -eq 'ok') {
            $appBack = $true
            $age = (Get-Json '/doctor').deckAge          # seconds since the add-on last asked irdash anything; must be after the restart
            if ($null -ne $age -and [double]$age -le (((Get-Date) - $t1).TotalSeconds + 1)) { $addonBack = $true; break }
          }
        } catch { NoAnswer 'irdash did not answer' }
        if (((Get-Date) - $t1).TotalSeconds -ge (90 * $k) -and -not $appBack) { break }
        Nap 3
      }
      Say "deck after the restart: app back=$appBack, add-on back=$addonBack ($([int]((Get-Date) - $t1).TotalSeconds) s)"
      if (-not $appBack) { Fault 'Stream Deck' 'Stream Deck did not come back after the restart' }
      elseif (-not $addonBack) { Fault 'Stream Deck add-on' 'the Stream Deck add-on did not report back after the restart' }
    }
  }

  # ---- 5. O1: the recorder (the last drive recorded and joined into one video) and the deck's start page (the Stream Deck app running,
  #      the profile opening on MAIN), both from irdash's read-only /api/nightly/checks. An irdash without the route: "not checked". ----
  $chk = $null
  try { $chk = Get-Json '/api/nightly/checks' } catch { $chk = $null }
  if ($null -eq $chk -or $chk -is [string] -or $null -eq $chk.recorder) {
    Say 'check recorder: not checked - irdash does not answer /api/nightly/checks'
    Say 'check deck start page: not checked - irdash does not answer /api/nightly/checks'
    $script:notChecked.Insert(0, 'deck start page (irdash too old)'); $script:notChecked.Insert(0, 'recorder (irdash too old)')
  } else {
    $rv = [string]$chk.recorder.verdict
    $rd = "last drive known=$($chk.recorder.drive.known) recorded=$($chk.recorder.drive.recorded) joined=$($chk.recorder.drive.joined), waiting $($chk.recorder.waiting), newest $($chk.recorder.last)"
    if ($rv -eq 'ok') { Say "check recorder: ok - $rd" }
    elseif ($rv -eq 'off') { Say "check recorder: off - switched off in irdash.ini (not a fault)" }
    else { Say "check recorder: FAULT - $($rv -replace '^fault:\s*', '') ($rd)"; Fault 'recorder' ('recorder: ' + ($rv -replace '^fault:\s*', '')) }
    $dv = [string]$chk.deck.verdict
    if ($dv -eq 'ok') { Say "check deck start page: ok - the app runs and the deck opens on MAIN" }
    else { Say "check deck start page: FAULT - $($dv -replace '^fault:\s*', '') (page $($chk.deck.page))"; Fault 'deck start page' ($dv -replace '^fault:\s*', '') }
  }

  # ---- 6. the line ----
  if (Over) { Fault 'time' 'the check ran out of time' }
  Say ('not checked tonight: ' + $(if ($script:notChecked.Count -gt 0) { $script:notChecked -join ', ' } else { 'nothing' }))
  if ($faults.Count -eq 0) { Finish $true ('all good') }
  $n = $faults.Count
  Say ('the things in full: ' + ($faults -join '; '))
  Finish $false ("$n thing" + $(if ($n -eq 1) { '' } else { 's' }) + ': ' + ($script:names -join ', '))
}
catch {
  Say ('crashed: ' + $_.Exception.Message + ' at ' + $_.InvocationInfo.ScriptLineNumber)
  $m = $_.Exception.Message
  if ($m -match 'remote server|Unable to connect|timed out|actively refused|No connection|operation has timed') { NoAnswer 'irdash did not answer' }
  NoAnswer 'something unexpected went wrong; the full log is in tests\last'
}
finally { Exit-TestLock }
