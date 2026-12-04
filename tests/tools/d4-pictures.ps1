# d4-pictures.ps1 (card D4): the deck pictures before / after, through tests\deck-harness.ps1 (headless Chrome, the pretend Stream Deck app,
# pretend irdash answers; nothing reaches the real irdash, Stream Deck or Windows).
#   -Root  the tree whose add-on is drawn (a copy of main for "before"; this tree for "after")   -Tag  before | after
# Writes tests\shots\rework\d4-<screen>-<tag>.png of THIS tree: review, races-idle, races-after, races-select, airace (with the RIG key), offline
# (after: also offline-restarting).
#   powershell -ExecutionPolicy Bypass -File tests\tools\d4-pictures.ps1 -Tag after
param([string]$Root = '', [ValidateSet('before', 'after')][string]$Tag = 'after', [int]$Port = 10731)
$ErrorActionPreference = 'Continue'
$here = Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path))
if (-not $Root) { $Root = $here }
try { [Diagnostics.Process]::GetCurrentProcess().PriorityClass = 'BelowNormal'; [Diagnostics.Process]::GetCurrentProcess().ProcessorAffinity = 3 } catch { }
. (Join-Path $Root 'tests\deck-harness.ps1')
. (Join-Path $here 'tests\deck-d4-lib.ps1')
$shots = Join-Path $here 'tests\shots\rework'; New-Item -ItemType Directory -Force $shots | Out-Null
function Shot($name) { Join-Path $shots "d4-$name-$Tag.png" }

$html = Join-Path $env:TEMP "d4-pictures-$Tag.html"
$url = Build-D4Harness (Join-Path $Root 'deck-intro\plugin.html') $html
$raceAt = [DateTime]::UtcNow.AddMinutes(14).ToString("yyyy-MM-dd'T'HH:mm:ss'Z'")
$md = @{ ready = $true; pick = @{ mode = 'race'; car = 'Toyota GR86'; track = 'Road America'; layout = 'Full Course'; series = 'GR86 Cup'; raceAt = $raceAt } }
$fx = @{ '/guest' = @{}; '/overlays' = @{}; '/replay' = @{ ready = $false }; '/showcase' = @{ seq = 0; play = $false; driving = $false }; '/sound' = @{ ready = $false }; '/ac' = @{ connected = $false }
  '/mydrive' = $md; '/doctor' = @{ ranAt = '2026-12-03T20:00:00'; running = $false; ok = 9; warn = 0; bad = 1 } }
$b = Start-DeckBrowser $Port
try {
  $page = New-DeckPage $b $url -Hidden
  Start-Sleep -Milliseconds 600
  Start-DeckAddon $page $fx
  $rv = Read-D4Review $here 'card-practice-8'
  $lib = (New-D4Library 8 2880) | ConvertTo-Json -Depth 10 -Compress
  $null = Invoke-DeckJs $page "(() => { __sd.fx['/api/review'] = $rv; __sd.fx['/api/library'] = $lib; __sd.fx['/api/rec/races'] = $lib; return 1; })()"
  Start-Sleep -Seconds 3
  $has = Invoke-DeckJs $page "({ review: typeof Review !== 'undefined', select: typeof Races.lastRace === 'function' })"
  function Main($ctx, $cap, $name) { Start-Sleep -Milliseconds 400; $n = Save-D4Keys $page $ctx $cap (Shot $name); "  $name ($n keys)" }

  # ---- REVIEW: before, the key only opens the page (the deck stays on MAIN); after, the REVIEW screen ----
  $null = Invoke-DeckJs $page "(async () => { __sd.pressOpener('review'); await __sd.sleep(1800); return 1; })()"
  if ((Invoke-DeckJs $page '__sd.cur') -eq 'RigReview') { $n = Save-DeckSheet $page (Shot 'review'); "  review screen ($n keys)"; $null = Invoke-DeckJs $page "(async () => { __sd.pressTile(7, 3); await __sd.sleep(1200); return 1; })()" }
  else { Main @('k-review') @('REVIEW: deck stays on MAIN') 'review' }

  # ---- RACES: idle (no race in the last 3 h), right after a race, select mode ----
  $null = Invoke-DeckJs $page "(async () => { __sd.pressOpener('races'); await __sd.sleep(2500); return 1; })()"
  $n = Save-DeckSheet $page (Shot 'races-idle'); "  races idle ($n keys)"
  $lib2 = (New-D4Library 8 20) | ConvertTo-Json -Depth 10 -Compress
  $null = Invoke-DeckJs $page "(async () => { __sd.fx['/api/library'] = $lib2; Races.force = true; await Races.poll(); await __sd.sleep(1500); return 1; })()"
  $n = Save-DeckSheet $page (Shot 'races-after'); "  races after a race ($n keys)"
  if ($has.select) {
    $null = Invoke-DeckJs $page "(async () => { const s = Races.regions.find(x => x.act === 'select'); __sd.pressTile(s.c, s.r); await __sd.sleep(900); const c = Races.regions.filter(x => x.act === 'pick'); __sd.pressTile(c[0].c, c[0].r); await __sd.sleep(400); __sd.pressTile(c[2].c, c[2].r); await __sd.sleep(1200); return 1; })()"
  } else {
    $null = Invoke-DeckJs $page "(async () => { const c = Races.regions.filter(x => x.act === 'tick'); __sd.pressTile(c[0].c, c[0].r); await __sd.sleep(400); __sd.pressTile(c[2].c, c[2].r); await __sd.sleep(1200); return 1; })()"
  }
  $n = Save-DeckSheet $page (Shot 'races-select'); "  races select ($n keys)"

  # ---- offline: the words a screen shows while irdash is away (Screen.showOffline) ----
  # irdash goes away: every request fails, the screen's poll throws (as a hung or stopped irdash does), the screen shows its offline words
  $null = Invoke-DeckJs $page "(async () => { window.__okFetch = window.fetch; window.fetch = () => Promise.reject(new Error('irdash away')); Races.poll = async () => { Races.lastFail = true; throw new Error('irdash away'); }; Health.lastOk = performance.now(); await __sd.sleep(3500); return 1; })()"
  if ($Tag -eq 'after') { $n = Save-DeckSheet $page (Shot 'offline-restarting'); "  offline, restarting ($n keys)" }
  $null = Invoke-DeckJs $page "(async () => { Health.lastOk = performance.now() - 60000; await __sd.sleep(1500); return 1; })()"
  $n = Save-DeckSheet $page (Shot 'offline'); "  offline ($n keys)"
  $null = Invoke-DeckJs $page "(async () => { window.fetch = window.__okFetch; delete Races.poll; await __sd.sleep(2500); __sd.pressTile(7, 3); await __sd.sleep(1500); return 1; })()"

  # ---- AI RACE (N8: the race countdown on its note line; DRIVE stays the key exe) and the RIG key's fix: the race 14 minutes away, no race in the hour, in the car; RIG with a red dot, then pressed ----
  if ($Tag -eq 'after') {
    $null = Invoke-DeckJs $page "(async () => { const k = 'k-mydrive', m = MyDrive; m.m = m.m || { ready: true }; m.pick = { mode: 'race', raceAt: '$raceAt' }; m.driving = false; m.keyIcon(true); window.__d1 = __sd.images[k]; m.pick = { mode: 'again' }; m.keyIcon(true); window.__d2 = __sd.images[k]; m.driving = true; m.pick = { mode: 'race', raceAt: '$raceAt' }; m.keyIcon(true); window.__d3 = __sd.images[k]; m.driving = false; __sd.images['k-d1'] = window.__d1; __sd.images['k-d2'] = window.__d2; __sd.images['k-d3'] = window.__d3; return 1; })()"
    $null = Invoke-DeckJs $page "(async () => { window.__r1 = __sd.images['k-rig']; Rig.driving = false; Rig.openedAt = 0; __sd.cfg.fakeFetch = true; __sd.pressOpener('rig'); await __sd.sleep(500); __sd.images['k-r1'] = window.__r1; __sd.images['k-r2'] = __sd.images['k-rig']; return 1; })()"
    Main @('k-d1', 'k-d2', 'k-d3', 'k-r1', 'k-r2') @('RACE IN 14 MIN', 'NO RACE IN THE HOUR', 'IN THE CAR', 'RIG: 1 TO SEE', 'RIG PRESSED: FIXING') 'airace'
  } else {
    # before: the AI RACE key never showed the race (the same picture whatever the schedule); the RIG key only opens the page
    $null = Invoke-DeckJs $page "(() => { __sd.images['k-d1'] = __sd.images['k-mydrive']; return 1; })()"
    $null = Invoke-DeckJs $page "(async () => { window.__r1 = __sd.images['k-rig']; __sd.pressOpener('rig'); await __sd.sleep(500); __sd.images['k-r1'] = window.__r1; __sd.images['k-r2'] = __sd.images['k-rig']; return 1; })()"
    Main @('k-d1', 'k-d1', 'k-r1', 'k-r2') @('RACE IN 14 MIN', 'NO RACE IN THE HOUR', 'RIG: 1 TO SEE', 'RIG PRESSED') 'airace'
  }
  $e = @(Invoke-DeckJs $page 'window.__errs')
  if ($e.Count) { '  page errors: ' + ($e -join ' | ') }
}
finally { Stop-DeckBrowser $b }
