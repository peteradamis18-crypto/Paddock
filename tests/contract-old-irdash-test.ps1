# contract-old-irdash-test.ps1 - offline (S1/I17): the pages against the irdash that is deployed, not the one in the repo.
# irdash serves dash\www straight from the repo, so a page change goes live on the next reload while the running irdash.exe is
# older (2026-12-03, finding I1: HOME's DRIVE asked /mydrive/pick and REVIEW read fields that irdash did not send yet). Every new field a
# page reads must be optional. This test serves each page the answers of the previously deployed irdash and expects the old look:
# no page error, never an empty page, never "NOT OPEN", the page's own parts drawn.
#   The answers are tests\fixtures\contract-old\ (recorded once with -Record, see below): the pretend irdash (tests\tools\pretend-irdash,
#   never 8199) serves them; state parts it does not make itself (nightly, session, race) are pushed from parts.json.
#   Pages: HOME, RACES, REVIEW, RIG (the shell, app\index.html?page=...) and the race screen's state (?race=1, the race and session parts).
# -Record: makes tests\fixtures\contract-old\ again from git history at d615393 (the irdash deployed 2026-12-02 23:35 was built from
# that tree: its own recorded answers in tests\fixtures\irdash, its review card (W2's structured fields not there yet), its race part (no
# sectors.prev) and its nightly part (the line only: {at, text, ok})), runs the pretend irdash on them and saves what it answers.
# Record again (with the commit of the then-deployed irdash) the day irdash is deployed.
#   powershell -ExecutionPolicy Bypass -File tests\contract-old-irdash-test.ps1 [-Record]
param([switch]$Record, [string]$Commit = 'd615393')
. (Join-Path $PSScriptRoot 'guard.ps1')
Assert-RigFree
Enter-TestLock 'contract-old-irdash-test' 15 'Global\PaddockContractOldTest'
try { [Diagnostics.Process]::GetCurrentProcess().PriorityClass = 'BelowNormal' } catch { }
$script:pass = 0; $script:fail = 0
trap { "  FAIL  the test stopped: $($_.Exception.Message)"; "contract-old-irdash: $($script:pass) ok, $($script:fail + 1) FAIL"; Exit-TestLock; exit 1 }
function ok($what, $cond, $why = '') { if ($cond) { $script:pass++; "  ok    $what" } else { $script:fail++; "  FAIL  $what $why" } }
function Section($t) { Assert-RigFree -Where $t; $t }
$root = Split-Path -Parent $PSScriptRoot
$tools = Join-Path $root 'tests\tools'
. (Join-Path $tools 'cdp-lib.ps1')
$fixDir = Join-Path $root 'tests\fixtures\contract-old'
$shots = Join-Path $root 'tests\shots\rework'; New-Item -ItemType Directory -Force $shots | Out-Null
$utf8 = New-Object Text.UTF8Encoding($false)
$PORT = 10681; $CTL = $PORT + 1; $CDP = 10683
$exe = Join-Path $tools 'bin\pretend-irdash.exe'
$tmp = Join-Path $env:TEMP ('contract-old-' + [guid]::NewGuid().ToString('N').Substring(0, 8)); New-Item -ItemType Directory -Force $tmp | Out-Null
function Get-J($url) { try { return Invoke-RestMethod -Uri $url -TimeoutSec 5 } catch { return $null } }
function Get-Raw($url) { try { return (Invoke-WebRequest -UseBasicParsing -Uri $url -TimeoutSec 5).Content } catch { return $null } }
function Start-Pretend([string]$fx) {
  & (Join-Path $tools 'pretend-irdash.ps1') -Port $PORT -Stop | Out-Null
  $null = & (Join-Path $tools 'pretend-irdash.ps1') -Port $PORT -Www (Join-Path $root 'dash\www'); & (Join-Path $tools 'pretend-irdash.ps1') -Port $PORT -Stop | Out-Null   # builds it
  $p = Start-Process -FilePath $exe -ArgumentList @("$PORT", '--fixtures', "`"$fx`"", '--www', "`"$(Join-Path $root 'dash\www')`"") -WindowStyle Hidden -PassThru
  try { $p.PriorityClass = 'BelowNormal' } catch { }
  for ($i = 0; $i -lt 40 -and -not (Get-J "http://localhost:$CTL/__stats"); $i++) { Start-Sleep -Milliseconds 150 }
  return $p
}
# the routes the five pages ask (HOME: /official /api/library /home; RACES: /api/library; REVIEW: /api/review?id=last and its progress;
# RIG: /perf /api/library) as the pretend names their files
$routes = [ordered]@{ '/api/library' = 'api_library.json'; '/api/review?id=last' = 'api_review~id=last.json'; '/perf' = 'perf.json'; '/home' = 'home.json'; '/mydrive' = 'mydrive.json'; '/doctor' = 'doctor.json'; '/health' = 'health.json' }
$pret = $null

if ($Record) {
  'contract-old-irdash: recording from git history at ' + $Commit
  $src = Join-Path $tmp 'src'; New-Item -ItemType Directory -Force $src | Out-Null
  $git = { param($path) $o = & git -C $root show ("$Commit" + ':' + $path) 2>$null; if ($LASTEXITCODE -ne 0) { throw "git show $Commit`:$path failed" }; ($o -join "`n") }
  # 1. the then-deployed irdash's own recorded answers
  foreach ($f in @(& git -C $root ls-tree --name-only "$Commit" 'tests/fixtures/irdash/')) { if ($f -like '*.json') { [IO.File]::WriteAllText((Join-Path $src (Split-Path $f -Leaf)), (& $git $f), $utf8) } }
  # 2. the answers the pages read that were not recorded there, in that commit's shapes (library.cs did not change since; review.cs did:
  #    its card fixture of that commit is the v1 card; rig's /perf fixture; the race screen's race and session parts of that commit)
  . (Join-Path $tools 'races-v2-fixture.ps1')
  [IO.File]::WriteAllText((Join-Path $src 'api_library.json'), (Get-RacesFixture), $utf8)
  [IO.File]::WriteAllText((Join-Path $src 'api_review~id=last.json'), (& $git 'tests/fixtures/review/card-practice-8.json'), $utf8)
  [IO.File]::WriteAllText((Join-Path $src 'perf.json'), (& $git 'tests/fixtures/rig/perf-12nov.json'), $utf8)
  $parts = '{"nightly":{"at":"2026-12-02T03:00","text":"Rig check 03:00: 1 thing: Stream Deck","ok":false,"notChecked":["recorder","deck start page"]},' +
    '"session":' + (& $git 'tests/fixtures/race/session-single.json') + ',"race":' + (& $git 'tests/fixtures/race/race-green.json') + '}'
  # 3. the pretend irdash answers them; what it says is the record
  $pret = Start-Pretend $src
  try {
    New-Item -ItemType Directory -Force $fixDir | Out-Null
    Get-ChildItem $fixDir -File | Remove-Item
    Copy-Item (Join-Path $src '*.json') $fixDir
    $st = Get-Raw "http://localhost:$PORT/state"
    if (-not $st) { throw 'the pretend irdash did not answer /state' }
    [IO.File]::WriteAllText((Join-Path $fixDir 'state.json'), $st, $utf8)
    foreach ($r in $routes.Keys) { $a = Get-Raw "http://localhost:$PORT$r"; if ($a) { [IO.File]::WriteAllText((Join-Path $fixDir $routes[$r]), $a, $utf8) } else { "  note: $r not answered (the pages see a 404, as from that irdash)" } }
    [IO.File]::WriteAllText((Join-Path $fixDir 'parts.json'), $parts, $utf8)
    [IO.File]::WriteAllText((Join-Path $fixDir 'README.txt'), "Recorded by tests\contract-old-irdash-test.ps1 -Record from git $Commit on $(Get-Date -Format s): the answers of the irdash deployed then.`r`nstate.json is what it pushed; parts.json the parts the pretend irdash does not make itself (nightly, session, race).`r`n", $utf8)
    "  recorded $(@(Get-ChildItem $fixDir -File).Count) files into tests\fixtures\contract-old"
  } finally { if ($pret) { Stop-Process -Id $pret.Id -Force -ErrorAction SilentlyContinue }; Remove-Item -Recurse -Force $tmp -ErrorAction SilentlyContinue; Exit-TestLock }
  exit 0
}

'contract-old-irdash: the pages against the previously deployed irdash''s answers (S1/I17)'
if (-not (Test-Path (Join-Path $fixDir 'state.json'))) { ok 'the recorded answers are there (tests\fixtures\contract-old)' $false '(run with -Record)'; "contract-old-irdash: $($script:pass) ok, $($script:fail) FAIL"; Exit-TestLock; exit 1 }
$fx = Join-Path $tmp 'fx'; Copy-Item -Recurse $fixDir $fx
$state = [IO.File]::ReadAllText((Join-Path $fixDir 'state.json')) | ConvertFrom-Json
$partsJ = [IO.File]::ReadAllText((Join-Path $fixDir 'parts.json'))
$lib = [IO.File]::ReadAllText((Join-Path $fixDir 'api_library.json')) | ConvertFrom-Json
$rev = [IO.File]::ReadAllText((Join-Path $fixDir 'api_review~id=last.json')) | ConvertFrom-Json
ok "the record is the old irdash's: no MY DRIVE pick, no structured night check, review cards without W2's value / unit / noteCode, no sectors.prev" (
  -not ($state.mydrive.PSObject.Properties.Name -contains 'pick') -and $partsJ -notmatch '"open"|"found"' -and -not ($rev.cards[0].PSObject.Properties.Name -contains 'value') -and -not ($rev.PSObject.Properties.Name -contains 'noteCode') -and $partsJ -notmatch '"prev"')
$pret = Start-Pretend $fx
function Push($part, $json) { $null = Get-J ("http://localhost:$CTL/__push?part=$part&json=" + [uri]::EscapeDataString($json)) }
$pj = $partsJ | ConvertFrom-Json
Push 'nightly' ($pj.nightly | ConvertTo-Json -Depth 20 -Compress)
$common = '(() => { const p = document.getElementById("page"); const t = (p.innerText || "").replace(/\s+/g, " ").trim(); return { cur: Shell.cur, kids: p.children.length, len: t.length, notOpen: /NOT OPEN|could not open/i.test(t), errs: (window.__errs || []).slice() }; })()'
$errHook = '(() => { window.__errs = []; addEventListener("error", e => __errs.push(e.message)); addEventListener("unhandledrejection", e => __errs.push(String(e.reason))); return 1; })()'
$script:cdpN = 0
function Look([string]$door, [string]$ready, [string]$name, [string]$check, [string]$why) {
  $script:cdpN++; Cdp-Open "http://localhost:$PORT/app/index.html?intro=0&page=$door" -Port ($CDP + $script:cdpN)      # a fresh DevTools port per page (the last Chrome may still hold its port)
  $null = Cdp-Eval $errHook
  $up = Wait-Until "window.Shell && Shell.cur === '$door' && ($ready)" 15
  Start-Sleep -Milliseconds 800
  $c = Cdp-Json $common
  ok "$name`: the page is drawn, no error, not empty, never NOT OPEN ($($c.len) characters)" ($up -and $c.kids -gt 0 -and $c.len -gt 20 -and -not $c.notOpen -and $c.errs.Count -eq 0 -and $script:cdp.errors.Count -eq 0) "(errors: $($c.errs -join ' | ') $($script:cdp.errors -join ' | '))"
  $v = Cdp-Eval $check
  ok "$name`: the old look - $why" ($v -eq $true) "($(Cdp-Eval $check.Replace('=== true', '')))"
  Cdp-Shot (Join-Path $shots "s1-contract-$door.png")
  Cdp-Close
}
try {
  Section '1. HOME'
  Look 'home' "!!document.querySelector('#page .home .rig .line') && document.querySelector('#page .home .rig .line').textContent.length > 0" 'HOME' `
    "(() => { const b = document.querySelector('#page .home .one'), l = document.querySelector('#page .home .rig .line').textContent.trim(); return !!b && !b.hidden && /^(Start|Rig on|Drive)$/i.test(b.firstChild ? b.firstChild.textContent.trim() : '') && !!l && document.querySelectorAll('#page .home .mine .mr').length > 0; })() === true" `
    'the one button is START / RIG ON / DRIVE (that irdash has no pick: no DRIVE AGAIN), the RIG line drawn, MY RACES rows; the night line (only its sentence) is read'

  Section '2. RACES'
  $n = @($lib.races | Where-Object { $_.isRace }).Count
  Look 'races' "document.querySelectorAll('#page .rc .card').length > 0" 'RACES' "(document.querySelectorAll('#page .rc .card').length === $n) === true" "one card per race ($n)"

  Section '3. REVIEW'
  $k = @($rev.cards).Count
  Look 'review' "document.querySelectorAll('#page .rv .card').length > 0 || !!document.querySelector('#page .rv .nolap')" 'REVIEW' `
    "(document.querySelectorAll('#page .rv .card').length === $k && [...document.querySelectorAll('#page .rv .card .c-name')].every(e => /^turn \d/i.test(e.textContent.trim())) && [...document.querySelectorAll('#page .rv .card .lost')].every(e => /^\+\d+\.\d{3}$/.test(e.textContent.trim()))) === true" `
    "the $k cards of the v1 review, each with its corner and its time lost in thousandths (no W2 fields: the cause words fall back)"

  Section '4. RIG'
  # P4 (rig.js line 407 drawRows): all well = NO .rg-row (only a fault or a stuck app gets a row); the seven apps are one .rg-seven line of 7 .sv
  Look 'rig' "!!document.querySelector('#page .rig .rg-night') && !document.querySelector('#page .rig .rg-night').hidden" 'RIG' `
    "(document.querySelectorAll('#page .rig .rg-row').length === 0 && document.querySelectorAll('#page .rig .rg-seven .sv').length === 7 &&!!document.querySelector('#page .rig .rg-night') && !document.querySelector('#page .rig .rg-night').hidden && /FOUND/.test(document.querySelector('#page .rig .rg-night').textContent)) === true" `
    'no fault rows (P4: all well draws none), the seven-apps line, and the night check read from the old line (1 FOUND)'

  Section '5. the race screen''s state'
  Push 'session' ($pj.session | ConvertTo-Json -Depth 30 -Compress)
  Push 'race' ($pj.race | ConvertTo-Json -Depth 30 -Compress)
  Push 'rig' '{"driving":true,"sessionOn":true,"simRunning":true,"online":true}'
  Cdp-Open "http://localhost:$PORT/app/index.html?intro=0&race=1" -Port ($CDP + 9)
  $null = Cdp-Eval $errHook
  $null = Cdp-Eval '(() => { const f = { SessionFlags: 0x4, IsReplayPlaying: 0, IsOnTrack: 1, SessionNum: 0 }; window.__fr = setInterval(() => data.emit("frame", Object.assign({}, f)), 66); return 1; })()'
  $raceDoc = "document.getElementById('raceFrame').contentDocument"
  $up = Wait-Until "window.ShellRace && ShellRace.on && $raceDoc && $raceDoc.readyState === 'complete' && ($raceDoc.body.innerText || '').replace(/\s+/g, '').length > 40" 15
  Start-Sleep -Milliseconds 1500
  $r = Cdp-Json "(() => { const d = $raceDoc, w = document.getElementById('raceFrame').contentWindow; const t = (d.body.innerText || '').replace(/\s+/g, ' ').trim(); return { len: t.length, rows: d.querySelectorAll('.rr').length, errs: (window.__errs || []).slice(), werr: !!w.__raceErr, txt: t.slice(0, 120) }; })()"
  ok "the race screen: drawn from the old race and session parts, no error ($($r.len) characters: $($r.txt))" ($up -and $r.len -gt 40 -and $r.errs.Count -eq 0 -and $script:cdp.errors.Count -eq 0) "(errors: $($r.errs -join ' | ') $($script:cdp.errors -join ' | '))"
  ok "the race screen: the old look - the standings and relative rows drawn ($($r.rows) rows; no sectors.prev: the sector deltas fall back)" ($r.rows -gt 0)
  Cdp-Shot (Join-Path $shots 's1-contract-race.png')
  $null = Cdp-Eval 'clearInterval(window.__fr); 1'
  Cdp-Close
  Push 'rig' '{"driving":false,"sessionOn":false,"simRunning":false,"online":true}'
} catch {
  $script:fail++; "  FAIL  the test stopped: $($_.Exception.Message) ($($_.InvocationInfo.PositionMessage))"
} finally {
  Cdp-Close
  if ($pret) { Stop-Process -Id $pret.Id -Force -ErrorAction SilentlyContinue }
  Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
  Exit-TestLock
}
"contract-old-irdash: $($script:pass) ok, $($script:fail) FAIL"
if ($script:fail -gt 0 -or $script:pass -eq 0) { exit 1 }
