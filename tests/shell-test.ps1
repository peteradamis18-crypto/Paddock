# shell-test.ps1 - offline (W3-1): the top screen's shell (dash\www\app\index.html, shell.js, shell.css, pages\*.js) in headless Chrome
# against the pretend irdash (tests\tools\pretend-irdash.exe) on 8341 (control 8342; never 8199, and clear of the 8297-8312 other tests use):
#   1. the four doors mount their page, one at a time; RACES shows the W1-4 grid; Esc (also inside RIG's frame and REVIEW's clip) and
#      the HOME door go HOME (no CLOSE since 1000x H2; the doors end at 1872 px on every page); the deck's nav push opens a page; /api/nav?to=home is sent on close; the hash follows (and leads)
#   2. offline (S1/I5): irdash's goodbye or a dropped stream says RESTARTING in amber for 30 s, then PADDOCK OFFLINE - PRESS HOME in red; the doors still
#      switch; back online it clears within 5 s; the banners are labels (S1/I6) and a key line shows over the tow line;
#      kids, a key message, the tow wait and the page's own line take the one banner in that order
#   3. driving: rig.driving + fresh frames -> the race screen, the page unmounted (listeners counted); a replay, stale frames or
#      no frames do not; 5 s after driving ends HOME is mounted; the stream asks for the race set
#   4. request rate: HOME idle <= 2 / s, driving <= 1 / s besides the stream
#   5-7. ?page= / ?race=1; Friends mode (its layer, pages closed while a guest drives, the clean-lap call); the start-up (never on a
#      window opened while he drives, stopped with its tones when he gets in). Echoes, the deck's HOME, stale messages and Esc in an
#      open session are in 1; every move is checked against Shell.log (which push or message did it).
# Pictures: tests\shots\rework\shell-<state>.png. Frames are made in the page (data.emit): no .ibt and no iRacing needed.
#   powershell -ExecutionPolicy Bypass -File tests\shell-test.ps1
. (Join-Path $PSScriptRoot 'guard.ps1')
Assert-RigFree
# one shell test at a time on this PC (2026-12-02: the lead's run on main and a fixer's run in a worktree overlapped on the same
# pretend port 8341 and DevTools port 9441 and drove one page between them: Esc in RIG's nested frame and the listener count failed)
Enter-TestLock 'shell-test' 15 'Global\PaddockShellTest'
try { [Diagnostics.Process]::GetCurrentProcess().PriorityClass = 'BelowNormal' } catch { }
# a stop before the checks' own try (the pretend irdash not built or its port taken) still ends with a count line (the 2026-11-14 suite got none)
trap { "  FAIL  the test stopped: $($_.Exception.Message)"; "shell-test: $($script:pass) ok, $($script:fail + 1) FAIL"; exit 1 }
$root = Split-Path -Parent $PSScriptRoot
$tools = Join-Path $root 'tests\tools'
. (Join-Path $tools 'cdp-lib.ps1')
$script:pass = 0; $script:fail = 0
function ok($what, $cond, $why = '') { if ($cond) { $script:pass++; "  ok    $what" } else { $script:fail++; "  FAIL  $what $why" } }
function Section($t) { Assert-RigFree -Where $t; $t }
$shots = Join-Path $root 'tests\shots\rework'; New-Item -ItemType Directory -Force $shots | Out-Null
Remove-Item (Join-Path $shots 'shell-*.png') -ErrorAction SilentlyContinue
$tmp = Join-Path $env:TEMP ('shell-test-' + [guid]::NewGuid().ToString('N').Substring(0, 8)); New-Item -ItemType Directory -Force $tmp | Out-Null
$fx = Join-Path $tmp 'fixtures'; Copy-Item -Recurse (Join-Path $root 'tests\fixtures\irdash') $fx
$exe = Join-Path $tools 'bin\pretend-irdash.exe'
$PORT = 8341; $CTL = $PORT + 1; $CDP = 9441
$MD = [char]0xB7       # the middle dot, spelled by code (this file has no BOM: Windows PowerShell 5.1 reads a literal one as two ANSI characters)
$OFFLINE = "PADDOCK OFFLINE $MD PRESS HOME"; $RESTARTING = 'RESTARTING'
'SHELL test (W3-1)'

# three races for the RACES door (the W1-4 list as library.cs sends it)
$now = [DateTimeOffset]::Now.ToUnixTimeMilliseconds()
$races = @(1, 2, 3) | ForEach-Object { '{"id":"s' + $_ + '","track":"' + @('Road Atlanta', 'Lime Rock Park', 'Watkins Glen International')[$_ - 1] + '","config":"Full Course","car":"Toyota GR86","type":"Race","isRace":true,"startMs":' + ($now - $_ * 86400000) + ',"sec":1268,"laps":10,"counted":7,"best":93.832,"bestLap":9,"mb":1101,"kept":false,"thumb":false,"state":{"kind":"none"},"markers":[]}' }
[IO.File]::WriteAllText((Join-Path $fx 'api_library.json'), '{"storage":{"usedGb":412,"freeGb":280,"trashGb":0,"moreRaces":38,"lowSpace":false},"youtube":{"signedIn":true,"privacy":"private","template":1},"titles":[],"races":[' + ($races -join ',') + '],"trash":[]}', (New-Object Text.UTF8Encoding($false)))

# REVIEW's answer (W4-3's card page asks /api/review?id=last): the practice fixture of tests\review-card-test.ps1
Copy-Item (Join-Path $root 'tests\fixtures\review\card-practice-8.json') (Join-Path $fx 'api_review~id=last.json')

function Get-J($url) { try { return Invoke-RestMethod -Uri $url -TimeoutSec 5 } catch { return $null } }
function Push($part, $json) { $null = Get-J ("http://localhost:$CTL/__push?part=$part&json=" + [uri]::EscapeDataString($json)) }
function Key($k = 'Escape', $vk = 27) {
  $null = Cdp 'Input.dispatchKeyEvent' @{ type = 'keyDown'; key = $k; code = $k; windowsVirtualKeyCode = $vk; nativeVirtualKeyCode = $vk }
  $null = Cdp 'Input.dispatchKeyEvent' @{ type = 'keyUp'; key = $k; code = $k; windowsVirtualKeyCode = $vk; nativeVirtualKeyCode = $vk }
}
function Door($d) { $null = Cdp-Eval "(() => { document.querySelector('.door[data-door=$d]').click(); return 1; })()" }
# W5-1: RIG's MORE button (the old Performance page in the shell's frame)
function RigMore { $null = Wait-Until "!!document.querySelector('#page .rig .more') && !document.querySelector('#page .rig .more').disabled" 10; $null = Cdp-Eval "(() => { document.querySelector('#page .rig .more').click(); return 1; })()" }
function Rate() {
  $null = Get-J "http://localhost:$CTL/__reset"
  Start-Sleep -Seconds 20
  $s = Get-J "http://localhost:$CTL/__stats"
  $n = 0; $by = @(); foreach ($p in $s.routes.PSObject.Properties) { if ($p.Name -eq '/stream') { continue }; $n += $p.Value.count; $by += "$($p.Name) x$($p.Value.count)" }
  $opens = $(if ($s.routes.'/stream') { $s.routes.'/stream'.count } else { 0 }); $n += $opens
  [pscustomobject]@{ rate = [math]::Round($n / 20, 2); n = $n; routes = ($by -join ', '); streams = $s.streams; opens = $opens }
}
$one = '(document.getElementById("page").children.length === 1)'
$listeners = '(Object.keys(data.ls).reduce((a, k) => a + data.ls[k].length, 0))'

& (Join-Path $tools 'pretend-irdash.ps1') -Port $PORT -Stop | Out-Null
$null = & (Join-Path $tools 'pretend-irdash.ps1') -Port $PORT -Www (Join-Path $root 'dash\www'); & (Join-Path $tools 'pretend-irdash.ps1') -Port $PORT -Stop | Out-Null   # builds it when its source is newer
$pret = Start-Process -FilePath $exe -ArgumentList @("$PORT", '--fixtures', "`"$fx`"", '--www', "`"$(Join-Path $root 'dash\www')`"") -WindowStyle Hidden -PassThru
try { $pret.PriorityClass = 'BelowNormal' } catch { }
for ($i = 0; $i -lt 40 -and -not (Get-J "http://localhost:$CTL/__stats"); $i++) { Start-Sleep -Milliseconds 150 }
try {
  # ------------------------------------------------------------------ 1. the doors
  Section '1. the four doors, one page at a time, Esc and the HOME door, the deck, the hash'
  Cdp-Open "http://localhost:$PORT/app/index.html?intro=0" -Port $CDP
  ok 'the shell is up on HOME (W3-3), connected, the page drawn' (Wait-Until 'window.Shell && Shell.cur === "home" && data.online && document.getElementById("page").children.length > 0' 12)
  $null = Cdp-Eval '(() => { window.__errs = []; addEventListener("error", e => __errs.push(e.message)); addEventListener("unhandledrejection", e => __errs.push(String(e.reason))); return 1; })()'
  $h = Cdp-Json '({ hash: location.hash, on: [...document.querySelectorAll(".door.on")].map(b => b.dataset.door).join(), close: !!document.getElementById("shellClose") || [...document.querySelectorAll("#shellTop button")].some(b => /close/i.test(b.textContent)), right: Math.round(document.querySelector(".doors").getBoundingClientRect().right), title: document.title, date: document.getElementById("shellDate").textContent, fs: getComputedStyle(document.querySelector(".door")).fontSize })'
  ok "HOME: hash #/home, the HOME door gold, no CLOSE in the header, the doors end at 1872 px ($($h.hash) / $($h.on) / $($h.close) / $($h.right))" ($h.hash -eq '#/home' -and $h.on -eq 'home' -and $h.close -eq $false -and $h.right -eq 1872)
  ok "the header: the local date ('$($h.date)'), the doors in the type scale ($($h.fs)), the window title irdash looks for ('$($h.title)')" ($h.date -match '^[A-Z][a-z]{2} \d{1,2} [A-Z][a-z]{2}$' -and $h.fs -eq '36px' -and $h.title -eq 'iRacing Dash')
  Door 'review'; $null = Wait-Until "Shell.cur === 'review'" 5; Key; $null = Wait-Until "Shell.cur === 'home' && document.getElementById('page').children.length > 0" 5; Start-Sleep -Milliseconds 300   # one HOME round trip first: W3-3's HOME keeps one listener on purpose and has first-mount-only ones
  $base = [int](Cdp-Eval $listeners)
  Cdp-Shot (Join-Path $shots 'shell-home.png')
  Door 'races'
  ok 'RACES: the W1-4 grid (three cards), one page in the page area' (Wait-Until "Shell.cur === 'races' && document.querySelectorAll('#page .rc .card').length === 3 && $one" 8)
  $h = Cdp-Json '({ hash: location.hash, on: [...document.querySelectorAll(".door.on")].map(b => b.dataset.door).join(), close: !!document.getElementById("shellClose"), right: Math.round(document.querySelector(".doors").getBoundingClientRect().right), told: Shell.told.slice(-1)[0], home: !!document.querySelector("#page .shell-msg") })'
  ok "the hash follows (#/races), the RACES door is gold, still no CLOSE and the doors where they were ($($h.right)), HOME's placeholder is gone" ($h.hash -eq '#/races' -and $h.on -eq 'races' -and $h.close -eq $false -and $h.right -eq 1872 -and -not $h.home)
  ok "irdash is told: $($h.told)" ($h.told -eq '/api/nav?to=races')
  Cdp-Shot (Join-Path $shots 'shell-races.png')
  $null = Cdp-Eval '(() => { document.querySelector("#page .rc .card").click(); return 1; })()'
  ok 'a race opened on RACES' (Wait-Until '!document.getElementById("open").hidden' 3)
  Key
  ok 'Esc first closes the open race (the page used it): still RACES' (Wait-Until 'document.getElementById("open").hidden && Shell.cur === "races"' 3)
  Key
  ok 'Esc again goes HOME' (Wait-Until 'Shell.cur === "home" && location.hash === "#/home"' 3)
  ok "on close irdash is told /api/nav?to=home ($(Cdp-Eval 'Shell.told.slice(-1)[0]'))" ((Cdp-Eval 'Shell.told.slice(-1)[0]') -eq '/api/nav?to=home')
  $null = Wait-Until "Shell.cur === 'home' && document.getElementById('page').children.length > 0" 5; Start-Sleep -Milliseconds 300
  ok "RACES left no listener behind ($(Cdp-Eval $listeners) now, $base on HOME before)" ([int](Cdp-Eval $listeners) -eq $base)
  Door 'races'; $null = Wait-Until "Shell.cur === 'races'" 3
  Door 'home'
  ok 'the HOME door goes HOME (it is the way back; CLOSE is gone)' (Wait-Until 'Shell.cur === "home" && Shell.log.slice(-1)[0] === "home:press:door"' 3)
  Door 'review'
  ok 'REVIEW: the card page (W4-3), one page, the review of the last drive (/api/review?id=last)' (Wait-Until "Shell.cur === 'review' && $one && document.querySelectorAll('#page .rv .card').length === 3" 10)
  Start-Sleep -Milliseconds 800
  Cdp-Shot (Join-Path $shots 'shell-review.png')
  Key
  ok "Esc on REVIEW goes HOME (moves: $(Cdp-Eval 'Shell.log.slice(-2).join(" | ")'))" (Wait-Until 'Shell.cur === "home" && Shell.log.slice(-1)[0] === "home:press:esc"' 3)
  Door 'rig'
  # W5-1: RIG is its own page (the ready line, seven rows since G1: iRacing, Stream Deck, Spotter, Overlays, Flag lights, Wheel, ButtKicker); its MORE hosts the old Performance page in the shell's frame
  ok "RIG: its own page (W5-1; P4: the ready line, and rows only for failures, so fewer than seven), one page" (Wait-Until "Shell.cur === 'rig' && $one && document.querySelector('#page .rig') && document.querySelectorAll('#page .rig .rg-row').length < 7 && !document.querySelector('#page iframe')" 10) "(moves: $(Cdp-Eval 'Shell.log.join(" ")'))"
  Start-Sleep -Milliseconds 800
  Cdp-Shot (Join-Path $shots 'shell-rig.png')
  RigMore
  # the frame's DOCUMENT must be perf.html, not only its src: a new frame first holds an about:blank document that is already
  # "complete". Under load (another test's build beside this one) the check below used to pass on that blank document, the nested
  # frame went into it, perf.html then replaced it, and Esc and the listener count failed (2026-12-02, reproduced; no page bug)
  ok "RIG's MORE: the Performance page in its frame (v2/perf.html?embed=1)" (Wait-Until "Shell.cur === 'rig' && $one && /v2\/perf\.html\?embed=1/.test((document.querySelector('#page iframe') || {}).src || '') && /\/v2\/perf\.html\?embed=1/.test(document.querySelector('#page iframe').contentDocument.URL) && document.querySelector('#page iframe').contentDocument.readyState === 'complete'" 15) "(moves: $(Cdp-Eval 'Shell.log.join(" ")'))"
  # inside a frame in the frame (Sessions' nested Analysis is one): Esc still reaches the shell
  $null = Cdp-Eval '(() => { Shell.msgs.length = 0; const d = document.querySelector("#page iframe").contentDocument; const n = d.createElement("iframe"); n.id = "nested"; n.srcdoc = "<p>nested</p>"; d.body.appendChild(n); return 1; })()'
  $null = Wait-Until '(() => { const n = document.querySelector("#page iframe").contentDocument.getElementById("nested"); return !!(n && n.contentDocument && n.contentDocument.readyState === "complete" && n.contentDocument.__paddockEsc); })()' 5
  $null = Cdp-Eval '(() => { const n = document.querySelector("#page iframe").contentDocument.getElementById("nested"); n.contentWindow.document.dispatchEvent(new n.contentWindow.KeyboardEvent("keydown", { key: "Escape", bubbles: true })); return 1; })()'
  $r = (Wait-Until 'Shell.cur === "home"' 3) -and ((Cdp-Eval 'Shell.msgs.includes("esc")') -eq $true)
  ok "Esc inside a frame inside RIG's frame goes HOME too (messages: $(Cdp-Eval 'Shell.msgs.join()'))" $r
  ok "after REVIEW and RIG: still $base listeners (their frames' subscriptions ended)" ([int](Cdp-Eval $listeners) -eq $base) (Cdp-Eval $listeners)
  $told0 = [int](Cdp-Eval 'Shell.told.length')
  Push 'nav' '{"to":"races","seq":50,"driving":false}'
  ok 'the deck asks RACES (nav push, seq rising): RACES opens' (Wait-Until "Shell.cur === 'races' && location.hash === '#/races' && $one" 5)
  ok "the log says which push opened it ($(Cdp-Eval 'Shell.log.slice(-1)[0]'))" ((Cdp-Eval 'Shell.log.slice(-1)[0]') -eq 'races:nav:nav#50')
  ok 'a page irdash asked for is not told back to irdash' ([int](Cdp-Eval 'Shell.told.length') -eq $told0)
  Push 'nav' '{"to":"coach","seq":51,"driving":false}'
  ok 'the old DEBRIEF request (to=coach) opens REVIEW' (Wait-Until "Shell.cur === 'review'" 5)
  Push 'nav' '{"to":"","seq":52,"driving":false}'
  ok 'irdash ends the request (to="", 30 min or a drive): HOME' (Wait-Until "Shell.cur === 'home'" 5)
  ok "the log names that push ($(Cdp-Eval 'Shell.log.slice(-1)[0]'))" ((Cdp-Eval 'Shell.log.slice(-1)[0]') -eq 'home:nav:nav#52')
  Push 'perfNav' '{"to":"perf","seq":9,"driving":false}'
  ok 'the old PERFORMANCE request (perfNav) opens RIG' (Wait-Until "Shell.cur === 'rig'" 5)
  Door 'home'
  $null = Wait-Until "Shell.cur === 'home'" 3
  ok "closing it tells irdash both: $(Cdp-Eval 'Shell.told.slice(-2).join(" + ")')" ((Cdp-Eval 'Shell.told.slice(-2).join(" ")') -eq '/api/nav?to=home /api/do?c=perfclose')
  $null = Cdp-Eval '(() => { location.hash = "#/review"; return 1; })()'
  ok 'the hash leads too: #/review mounts REVIEW' (Wait-Until "Shell.cur === 'review' && $one" 5)
  $null = Cdp-Eval '(() => { location.hash = "#/nothing"; return 1; })()'
  ok 'an unknown door is HOME' (Wait-Until "Shell.cur === 'home' && location.hash === '#/home'" 5)

  # the echo: irdash says back what this page told it; that is not a new request. A real deck press right after is.
  # (irdash answers /api/nav with the seq it made, data.cs; the pretend answers these two from fixtures)
  $u8 = New-Object Text.UTF8Encoding($false)
  [IO.File]::WriteAllText((Join-Path $fx 'api_nav~to=races.json'), '{"ok":true,"seq":70}', $u8)
  [IO.File]::WriteAllText((Join-Path $fx 'api_nav~to=home.json'), '{"ok":true,"seq":71}', $u8)
  Door 'races'; $null = Wait-Until "Shell.cur === 'races'" 3
  Door 'home'
  $null = Wait-Until "Shell.cur === 'home'" 3
  Push 'nav' '{"to":"races","seq":70,"driving":false}'      # the echo of the RACES press (irdash is slower than this page)
  Push 'nav' '{"to":"home","seq":71,"driving":false}'       # the echo of the HOME door
  Start-Sleep -Milliseconds 500
  ok "the echoes of RACES and HOME move nothing ($(Cdp-Eval 'Shell.log.slice(-2).join(" | ")'))" ((Cdp-Eval "Shell.cur === 'home' && Shell.log.slice(-2).join('|') === 'echo races:nav#70|echo home:nav#71'") -eq $true)
  Remove-Item (Join-Path $fx 'api_nav~to=*.json')
  Push 'nav' '{"to":"review","seq":72,"driving":false}'     # the deck's REVIEW, less than 3 s after HOME
  ok "a deck press within 3 s of HOME opens its page ($(Cdp-Eval 'Shell.log.slice(-1)[0]'))" (Wait-Until "Shell.cur === 'review' && Shell.log.slice(-1)[0] === 'review:nav:nav#72'" 4)
  Push 'nav' '{"to":"home","seq":73,"driving":false}'
  ok "the deck's HOME (to:home) closes it ($(Cdp-Eval 'Shell.log.slice(-1)[0]'))" (Wait-Until "Shell.cur === 'home' && Shell.log.slice(-1)[0] === 'home:nav:nav#73'" 4)
  $null = Cdp-Eval 'Shell.echo.length = 0; 1'
  Door 'rig'; $null = Wait-Until "Shell.cur === 'rig'" 3
  $null = Cdp-Eval 'Shell.echo.length = 0; 1'
  Push 'nav' '{"to":"home","seq":74,"driving":false}'
  ok "the deck's HOME also closes a page opened by a door here ($(Cdp-Eval 'Shell.log.slice(-1)[0]'))" (Wait-Until "Shell.cur === 'home' && Shell.log.slice(-1)[0] === 'home:nav:nav#74'" 4)

  # a stale close: a frame that is not the page up now (a page that has gone, anything else) is not believed
  Door 'rig'; $null = Wait-Until "Shell.cur === 'rig' && !!document.querySelector('#page .rig .more')" 10
  RigMore; $null = Wait-Until "Shell.cur === 'rig' && !!document.querySelector('#page iframe') && /\/v2\/perf\.html/.test(document.querySelector('#page iframe').contentDocument.URL) && document.querySelector('#page iframe').contentDocument.readyState === 'complete'" 15
  $null = Cdp-Eval '(() => { const s = document.createElement("iframe"); s.id = "stale"; s.srcdoc = "<script>parent.postMessage({ irdash: \"sessions-close\" }, \"*\"); parent.postMessage({ paddock: \"esc\", token: \"h-old\" }, \"*\");<\/script>"; document.body.appendChild(s); return 1; })()'
  Start-Sleep -Milliseconds 700
  ok "a stale sessions-close and an Esc with an old token are ignored: RIG stays ($(Cdp-Eval 'Shell.log.slice(-2).join(" | ")'))" ((Cdp-Eval "Shell.cur === 'rig' && Shell.log.slice(-2).join('|') === 'ignored sessions-close (not the page up now)|ignored esc (not the page up now)'") -eq $true)
  $null = Cdp-Eval 'document.getElementById("stale").remove(); 1'
  $null = Cdp-Eval '(() => { const d = document.querySelector("#page iframe").contentDocument; d.dispatchEvent(new d.defaultView.KeyboardEvent("keydown", { key: "Escape", bubbles: true })); return 1; })()'
  ok "the page up now closing itself is believed ($(Cdp-Eval 'Shell.log.slice(-1)[0]'))" (Wait-Until "Shell.cur === 'home' && /^home:press:(perf-close|sessions-close|esc-frame)$/.test(Shell.log.slice(-1)[0])" 3)

  # Esc inside REVIEW with a clip open (W4-3's WATCH): the page uses it (the clip goes); only the next Esc goes HOME
  Door 'review'; $null = Wait-Until "Shell.cur === 'review' && !!document.querySelector('#page .rv .watch')" 10
  $null = Cdp-Eval '(() => { document.querySelector("#page .rv .watch").click(); return 1; })()'
  # the pretend irdash has no video file: its 404 can swap the video for REVIEW's NO VIDEO line before the first look (P5: a timing race,
  # 3 of 5 runs); the panel open with either is the clip opened
  ok 'a clip opened inside REVIEW' (Wait-Until '!!document.querySelector("#page .rv-watch video, #page .rv-watch .w-none")' 5)
  Key
  Start-Sleep -Milliseconds 600
  ok "Esc with the clip open closes it and stays on REVIEW, not HOME ($(Cdp-Eval 'Shell.cur + " / " + Shell.log.slice(-1)[0]'))" ((Cdp-Eval "Shell.cur === 'review' && !document.querySelector('#page .rv-watch')") -eq $true)
  Key
  ok "the next Esc goes HOME ($(Cdp-Eval 'Shell.log.slice(-1)[0]'))" (Wait-Until "Shell.cur === 'home'" 3)
  $null = Cdp-Eval '(() => { Shell.go("races", { from: "press" }); Shell.go("review", { from: "press" }); Shell.go("rig", { from: "press" }); return 1; })()'
  ok 'three doors pressed in a row: only the last is mounted, one page' (Wait-Until "Shell.cur === 'rig' && $one && !document.querySelector('#page .rc')" 5)
  # the same page with other options mounts again (REVIEW's SHOW ME -> screen 2; the REVIEW door back to the card); the same options do not
  $null = Cdp-Eval '(() => { window.__mounts = 0; if (!Shell.__countMount) { const m = Shell.mount; Shell.mount = function () { window.__mounts++; return m.apply(this, arguments); }; Shell.__countMount = 1; } Shell.go("review", { from: "press", screen: "laps", corner: 5 }); return 1; })()'
  $null = Wait-Until "Shell.cur === 'review' && !document.querySelector('#page .rv')" 5
  $null = Cdp-Eval '(() => { Shell.go("review", { from: "press" }); return 1; })()'
  ok "REVIEW on screen 2, then go('review') with no options: the card is mounted again" (Wait-Until "Shell.cur === 'review' && !!document.querySelector('#page .rv') && window.__mounts === 2" 5) "(mounts: $(Cdp-Eval 'window.__mounts'))"
  $null = Cdp-Eval '(() => { window.__mounts = 0; Shell.go("home", { from: "press" }); Shell.go("home", { from: "press", why: "again" }); return 1; })()'
  Start-Sleep -Milliseconds 300
  ok "go('home') twice: one mount ($(Cdp-Eval 'window.__mounts'))" ((Cdp-Eval "Shell.cur === 'home' && window.__mounts === 1") -eq $true)
  Door 'home'
  ok "no page error so far ($(Cdp-Eval '__errs.join(" | ")'))" ((Cdp-Eval '__errs.length') -eq 0)

  # ------------------------------------------------------------------ 2. the banner
  Section '2. the banner: offline, kids, tow, a key message, the page''s own line'
  ok 'nothing to say: no banner' ((Cdp-Eval 'document.getElementById("banner").hidden') -eq $true)
  $kind = 'document.getElementById("banner").dataset.kind'
  $col = { param($v) "(() => { const t = document.createElement('i'); t.style.color = 'var($v)'; document.body.appendChild(t); const c = getComputedStyle(t).color; t.remove(); const b = getComputedStyle(document.getElementById('banner')); return b.color === c && b.borderTopColor === c; })()" }
  # S1/I5: irdash says goodbye before a planned exit (the bye part): RESTARTING at once, while the stream is still up
  Push 'bye' '{"restarting":true}'
  ok "irdash's goodbye (bye.restarting) while still online: ""$RESTARTING"" at once, amber" (Wait-Until "data.online && $kind === 'restarting' && document.getElementById('banner').textContent === '$RESTARTING'" 3) (Cdp-Eval 'document.getElementById("banner").textContent')
  ok 'RESTARTING is in the design''s amber, words and border' ((Cdp-Eval (& $col '--amber')) -eq $true)
  Push 'bye' 'null'
  ok 'the new irdash (no goodbye in its state): the banner goes' (Wait-Until 'document.getElementById("banner").hidden' 3)
  # the stream drops with no goodbye (an irdash without the bye part, a crash, the watchdog): RESTARTING for 30 s, nothing to press
  $null = Get-J "http://localhost:$CTL/__fault?mode=down"
  ok "irdash down: the banner says ""$RESTARTING"" first (the first 30 s, nothing to press)" (Wait-Until "!data.online && !document.getElementById('banner').hidden && $kind === 'restarting' && document.getElementById('banner').textContent === '$RESTARTING'" 8) (Cdp-Eval 'document.getElementById("banner").textContent')
  Cdp-Shot (Join-Path $shots 'shell-restarting.png')
  ok "one timer waits for the 30 s ($(Cdp-Eval 'ShellBanner.offTimer > 0'); no PRESS HOME before)" ((Cdp-Eval "ShellBanner.offTimer > 0 && !/PRESS HOME/.test(document.getElementById('banner').textContent)") -eq $true)
  $null = Cdp-Eval '(() => { ShellBanner.restartMs = 1500; ShellBanner.draw(); return 1; })()'      # the 30 s, shortened for the test
  ok "after the 30 s: ""$OFFLINE"" in red" (Wait-Until "!data.online && $kind === 'offline' && document.getElementById('banner').textContent === '$OFFLINE'" 4) (Cdp-Eval 'document.getElementById("banner").textContent')
  ok 'OFFLINE is in the design''s loss red, words and border' ((Cdp-Eval (& $col '--loss')) -eq $true)
  Cdp-Shot (Join-Path $shots 'shell-offline.png')
  $errs0 = [int](Cdp-Eval '__errs.length')
  Door 'races'; $a = Wait-Until "Shell.cur === 'races' && $one" 4
  Door 'review'; $b = Wait-Until "Shell.cur === 'review' && $one" 4
  Door 'home'; $c = Wait-Until "Shell.cur === 'home' && $one" 4
  ok 'offline the doors still switch' ($a -and $b -and $c)
  ok "offline: no page error ($(Cdp-Eval "__errs.slice($errs0).join(' | ')"))" ([int](Cdp-Eval '__errs.length') -eq $errs0)
  ok 'offline the banner stays' ((Cdp-Eval "document.getElementById('banner').textContent === '$OFFLINE'") -eq $true)
  $null = Get-J "http://localhost:$CTL/__fault?mode=ok"
  $t0 = Get-Date
  $back = Wait-Until 'data.online && document.getElementById("banner").hidden' 6
  ok "back online: the banner clears within 5 s ($([math]::Round(((Get-Date) - $t0).TotalSeconds, 1)) s)" ($back -and ((Get-Date) - $t0).TotalSeconds -le 5.5)
  # S1/I6: labels, not sentences; irdash's own kids sentence is not shown
  Push 'kids' '{"on":true,"text":"KIDS MODE  -  keyboard and deck locked  -  to unlock press KIDS, then HOME"}'
  ok "kids mode: the label ""KIDS $MD LOCKED $MD KIDS THEN HOME"" (not irdash's sentence)" (Wait-Until "$kind === 'kids' && document.getElementById('banner').textContent === 'KIDS $MD LOCKED $MD KIDS THEN HOME'" 3) (Cdp-Eval 'document.getElementById("banner").textContent')
  Cdp-Shot (Join-Path $shots 'shell-kids.png')
  Push 'tow' '{"on":true}'
  Start-Sleep -Milliseconds 400
  ok 'tow wait while kids mode is on: kids keeps the banner' ((Cdp-Eval $kind) -eq 'kids')
  Push 'kids' '{"on":false,"text":""}'
  ok "kids off: the tow wait shows as a label ""RESET CAR $MD WAIT""" (Wait-Until "$kind === 'tow' && document.getElementById('banner').textContent === 'RESET CAR $MD WAIT'" 3) (Cdp-Eval 'document.getElementById("banner").textContent')
  Cdp-Shot (Join-Path $shots 'shell-tow.png')
  # S1/I6: the newest key line shows over the tow line for its time (a refusal was hidden for its whole 8 s), then the tow line again
  $at = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
  Push 'keymsg' ('{"seq":901,"key":"fuel","text":"Fuel to finish: 12.4 litres","kind":"ok","at":' + $at + '}')
  ok 'a key message during the tow wait: the key line shows over the tow line' (Wait-Until "$kind === 'key' && document.getElementById('banner').textContent === 'Fuel to finish: 12.4 litres'" 3) (Cdp-Eval $kind)
  Cdp-Shot (Join-Path $shots 'shell-keymsg.png')
  ok 'after its 4 s the tow line is back (the tow wait is still on)' (Wait-Until "$kind === 'tow'" 5)
  Push 'tow' '{"on":false}'
  ok 'tow over: nothing to say' (Wait-Until 'document.getElementById("banner").hidden' 3)
  $at = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds() - 6000
  Push 'keymsg' ('{"seq":902,"key":"fuel","text":"An old message","kind":"ok","at":' + $at + '}')
  Start-Sleep -Milliseconds 500
  ok 'a key message older than 4 s never shows' ((Cdp-Eval 'document.getElementById("banner").hidden') -eq $true)
  # D1 (2026-12-02): a refusal (kind no) says why in red for 8 s, not 4 (RESTART's "not in front" was never seen)
  $at = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
  Push 'keymsg' ('{"seq":903,"key":"restart-race","text":"iRacing not in front, press again","kind":"no","at":' + $at + ',"ageMs":0,"showMs":8000}')
  ok 'a refusal shows its reason in red (key-no)' (Wait-Until "$kind === 'key-no' && document.getElementById('banner').textContent === 'iRacing not in front, press again' && /\bkey-no\b/.test(document.getElementById('banner').className)" 3)
  ok 'the refusal''s words and border are the design''s loss red (S1/I15: --danger is an old name for it)' ((Cdp-Eval (& $col '--loss')) -eq $true)
  Start-Sleep -Milliseconds 5500
  ok 'the refusal is still there after 5.5 s (a plain message is gone at 4 s)' ((Cdp-Eval "$kind === 'key-no' && !document.getElementById('banner').hidden") -eq $true)
  ok 'the refusal goes by about 8 s' (Wait-Until 'document.getElementById("banner").hidden' 4)
  $at = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds() - 5000
  Push 'keymsg' ('{"seq":904,"key":"skip-session","text":"Car still moving, press again","kind":"no","at":' + $at + '}')
  ok 'a refusal 5 s old from an irdash without showMs still shows (8 s for kind no)' (Wait-Until "$kind === 'key-no' && document.getElementById('banner').textContent === 'Car still moving, press again'" 2)
  ok 'and goes at its 8 s' (Wait-Until 'document.getElementById("banner").hidden' 5)
  # W18-B: the LISTENING word carries a thin gold bar that empties over 10 s (a CSS animation); no other word has it
  $at = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
  Push 'keymsg' ('{"seq":906,"key":"talk","text":"LISTENING","kind":"wait","at":' + $at + ',"ageMs":0,"showMs":11000}')
  $bar = 'document.getElementById("banner").dataset.listen === "1" && getComputedStyle(document.getElementById("banner"), "::after").animationName === "listen-bar" && getComputedStyle(document.getElementById("banner"), "::after").animationDuration === "10s"'
  ok 'W18-B: LISTENING shows the bar (::after, listen-bar, 10 s)' (Wait-Until "document.getElementById('banner').textContent === 'LISTENING' && $bar" 3) (Cdp-Eval 'document.getElementById("banner").dataset.listen')
  ok 'W18-B: the bar is gold, thin, under the word, and the page has no timer for it' ((Cdp-Eval '(() => { const a = getComputedStyle(document.getElementById("banner"), "::after"), t = document.createElement("i"); t.style.color = "var(--gold)"; document.body.appendChild(t); const c = getComputedStyle(t).color; t.remove(); return a.height === "4px" && a.position === "absolute" && a.backgroundColor === c; })()') -eq $true)
  Cdp-Shot (Join-Path $shots 'voice-listening-bar.png')
  $at = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
  Push 'keymsg' ('{"seq":907,"key":"talk","text":"THINKING","kind":"wait","at":' + $at + ',"ageMs":0,"showMs":20000}')
  ok 'W18-B: THINKING (same amber wait) has no bar' (Wait-Until "document.getElementById('banner').textContent === 'THINKING' && document.getElementById('banner').dataset.listen === '' && getComputedStyle(document.getElementById('banner'), '::after').animationName === 'none'" 3) (Cdp-Eval 'document.getElementById("banner").dataset.listen')
  $at = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
  Push 'keymsg' ('{"seq":908,"key":"fuel","text":"LISTENING","kind":"ok","at":' + $at + ',"ageMs":0}')
  ok 'W18-B: the same word as a plain key line (not amber) has no bar' (Wait-Until "document.getElementById('banner').textContent === 'LISTENING' && document.getElementById('banner').dataset.listen === ''" 3)
  ok 'W18-B: and it goes with the 4 s' (Wait-Until 'document.getElementById("banner").hidden' 6)
  # W25-C: the hint (irdash's /api/voice `hint`, from his own drives) sits dim under the word while the mic starts or listens, nowhere else
  [IO.File]::WriteAllText((Join-Path $fx 'api_voice.json'), ('{"state":"ready","heard":"","plan":"","say":"","provider":"openai","hint":"TRY ' + $MD + ' PRACTICE AT Road America IN THE MX-5 Cup"}'), (New-Object Text.UTF8Encoding($false)))
  $HINT = "TRY $MD PRACTICE AT Road America IN THE MX-5 Cup"
  $bn = 'document.getElementById("banner")'
  $at = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
  Push 'keymsg' ('{"seq":910,"key":"talk","text":"LISTENING","kind":"wait","at":' + $at + ',"ageMs":0,"showMs":11000}')
  ok 'W25-C: LISTENING shows the hint under the word (data-hint, the banner text is still the one word)' (Wait-Until "$bn.textContent === 'LISTENING' && $bn.dataset.hint === '$HINT'" 4) (Cdp-Eval "$bn.dataset.hint")
  ok 'W25-C: the hint is drawn dim (ink-3), at the read size (36 px), the names in their own case, under the word' ((Cdp-Eval "(() => { const h = getComputedStyle($bn, '::before'), t = document.createElement('i'); t.style.color = 'var(--ink-3)'; document.body.appendChild(t); const c = getComputedStyle(t).color; t.remove(); return h.content.indexOf('Road America IN THE MX-5 Cup') > 0 && h.color === c && h.fontSize === '36px' && h.textTransform === 'none' && h.position === 'absolute'; })()") -eq $true)
  Cdp-Shot (Join-Path $shots 'voice-listening-hint.png')
  $at = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
  Push 'keymsg' ('{"seq":911,"key":"talk","text":"STARTING","kind":"wait","at":' + $at + ',"ageMs":0,"showMs":3000}')
  ok 'W25-C: STARTING shows it too' (Wait-Until "$bn.textContent === 'STARTING' && $bn.dataset.hint === '$HINT'" 3) (Cdp-Eval "$bn.dataset.hint")
  $at = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
  Push 'keymsg' ('{"seq":912,"key":"talk","text":"THINKING","kind":"wait","at":' + $at + ',"ageMs":0,"showMs":20000}')
  ok 'W25-C: THINKING has no hint' (Wait-Until "$bn.textContent === 'THINKING' && $bn.dataset.hint === undefined" 3) (Cdp-Eval "$bn.dataset.hint")
  $at = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
  Push 'keymsg' ('{"seq":913,"key":"talk","text":"CANCELLED","kind":"ok","at":' + $at + ',"ageMs":0}')
  ok 'W25-C: a plain key line has no hint' (Wait-Until "$bn.textContent === 'CANCELLED' && $bn.dataset.hint === undefined" 3) (Cdp-Eval "$bn.dataset.hint")
  $at = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
  Push 'keymsg' ('{"seq":914,"key":"fuel","text":"LISTENING","kind":"ok","at":' + $at + ',"ageMs":0}')
  ok 'W25-C: the same word as a plain key line (not a wait) has no hint' (Wait-Until "$bn.textContent === 'LISTENING' && $bn.dataset.hint === undefined" 3) (Cdp-Eval "$bn.dataset.hint")
  ok 'W25-C: and the banner goes with its 4 s' (Wait-Until "$bn.hidden" 6)
  # S2: the Stream Deck app gone or restarting (irdash's optional deckDown part): DECK RESTARTING in amber, over a key line; null clears it
  Push 'deckDown' '{"down":true}'
  ok "the deck down (deckDown.down): ""DECK RESTARTING"" in amber" (Wait-Until "$kind === 'deck' && document.getElementById('banner').textContent === 'DECK RESTARTING'" 3) (Cdp-Eval 'document.getElementById("banner").textContent')
  ok 'DECK RESTARTING is in the design''s amber, words and border' ((Cdp-Eval (& $col '--amber')) -eq $true)
  Cdp-Shot (Join-Path $shots 'shell-deck-restarting.png')
  $at = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
  Push 'keymsg' ('{"seq":905,"key":"fuel","text":"Fuel to finish: 12.4 litres","kind":"ok","at":' + $at + '}')
  Start-Sleep -Milliseconds 500
  ok 'a key line (the phone) does not hide DECK RESTARTING' ((Cdp-Eval $kind) -eq 'deck')
  Push 'deckDown' 'null'
  ok 'the deck back (deckDown null): the banner leaves DECK RESTARTING' (Wait-Until "$kind !== 'deck'" 3)
  ok 'and goes once the key line''s 4 s are over' (Wait-Until 'document.getElementById("banner").hidden' 5)
  # the page's own line: RACES when its list will not load while irdash answers
  $null = Get-J "http://localhost:$CTL/__fault?mode=500&route=/api/library"
  Door 'races'
  ok "RACES whose list fails: its own line in the banner (ctx.banner), a label: OFFLINE $MD OLD DATA" (Wait-Until "$kind === 'page' && document.getElementById('banner').textContent === 'OFFLINE $MD OLD DATA'" 5) (Cdp-Eval 'document.getElementById("banner").textContent')
  Push 'kids' '{"on":true,"text":"KIDS MODE  -  keyboard and deck locked  -  to unlock press KIDS, then HOME"}'
  ok 'kids mode over the page''s line' (Wait-Until "$kind === 'kids'" 3)
  $null = Get-J "http://localhost:$CTL/__fault?mode=down"
  ok 'restarting, then offline, over kids mode' ((Wait-Until "$kind === 'restarting'" 8) -and (Wait-Until "$kind === 'offline'" 4))
  $null = Get-J "http://localhost:$CTL/__fault?mode=ok"
  $null = Wait-Until 'data.online' 8
  Push 'kids' '{"on":false,"text":""}'
  ok 'back: the page''s line again' (Wait-Until "$kind === 'page'" 5)
  $null = Get-J "http://localhost:$CTL/__fault?mode=ok&route=/api/library"
  Door 'home'
  ok 'the page went: its line went with it' (Wait-Until 'document.getElementById("banner").hidden' 3)

  # ------------------------------------------------------------------ 3. driving
  Section '3. driving: the race screen, the page unmounted, back to HOME 5 s after'
  Door 'races'; $null = Wait-Until "Shell.cur === 'races'" 3
  $withRaces = [int](Cdp-Eval $listeners)
  ok "RACES subscribes ($withRaces listeners; HOME keeps one after unmount)" ($withRaces -ge 2)
  $frame = 'window.__fv = { SessionFlags: 0x4, IsReplayPlaying: 0, IsOnTrack: 1, SessionNum: 0 }; clearInterval(window.__fr); window.__fr = setInterval(() => data.emit("frame", Object.assign({}, window.__fv)), 66); 1'
  $null = Cdp-Eval $frame
  Start-Sleep -Milliseconds 600
  ok 'fresh frames but not driving: the page stays' ((Cdp-Eval "!ShellRace.on && Shell.cur === 'races'") -eq $true)
  Push 'rig' '{"driving":true,"sessionOn":true,"simRunning":true,"online":true}'
  $t0 = Get-Date
  $on = Wait-Until "ShellRace.on && !document.getElementById('raceHost').hidden && document.getElementById('page').children.length === 0 && Shell.cur === ''" 4
  ok "driving + a fresh frame: the race screen shows, the page is unmounted ($([math]::Round(((Get-Date) - $t0).TotalMilliseconds)) ms)" $on
  ok "no listener left from RACES ($(Cdp-Eval $listeners) with nothing mounted; $withRaces with RACES, $base on HOME)" ([int](Cdp-Eval $listeners) -lt $withRaces -and [int](Cdp-Eval $listeners) -le $base)
  ok "the stream asks for the race set ($(Cdp-Eval 'data.set'))" ((Cdp-Eval 'data.set') -eq 'race')
  ok "the flag glow shows the flag (green) and the race page reads it ($(Cdp-Eval 'document.getElementById("flagGlow").className'))" ((Cdp-Eval 'document.getElementById("flagGlow").className === "on green" && document.getElementById("raceFrame").contentWindow.RacePage.flag() === "green"') -eq $true)
  Start-Sleep -Milliseconds 500
  Cdp-Shot (Join-Path $shots 'shell-driving.png')
  Door 'races'
  Push 'nav' '{"to":"races","seq":60,"driving":true}'
  Start-Sleep -Milliseconds 500
  ok "while driving a door or a deck request opens nothing (the request is kept: $(Cdp-Eval 'Shell.log.slice(-1)[0]'))" ((Cdp-Eval "ShellRace.on && Shell.cur === '' && document.getElementById('page').children.length === 0 && Shell.pending === 'races'") -eq $true)
  $null = Cdp-Eval 'window.__fv.IsReplayPlaying = 1; 1'
  $t0 = Get-Date
  $atHome = Wait-Until "!ShellRace.on && Shell.cur === 'races'" 9
  $took = ((Get-Date) - $t0).TotalSeconds
  ok "a replay in the sim: after the 5 s wait the page the deck asked for while driving opens ($([math]::Round($took, 1)) s; $(Cdp-Eval 'Shell.log.slice(-1)[0]'))" ($atHome -and $took -ge 4.3 -and (Cdp-Eval 'Shell.log.slice(-1)[0]') -eq 'races:drive:pending')
  $null = Cdp-Eval 'window.__fv.IsReplayPlaying = 0; 1'
  ok 'out of the replay: the race screen again' (Wait-Until 'ShellRace.on' 3)
  $null = Cdp-Eval 'clearInterval(window.__fr); 1'
  $t0 = Get-Date
  $atHome = Wait-Until "!ShellRace.on && Shell.cur === 'home'" 12
  $took = ((Get-Date) - $t0).TotalSeconds
  ok "frames stop (a hung sim): HOME after 3 s stale + 5 s ($([math]::Round($took, 1)) s)" ($atHome -and $took -ge 7)
  ok 'no frames at all with rig.driving: no race screen' ((Cdp-Eval '!ShellRace.on') -eq $true)
  $null = Cdp-Eval $frame
  ok 'frames again: the race screen' (Wait-Until 'ShellRace.on' 3)
  Push 'rig' '{"driving":false,"sessionOn":true,"simRunning":true,"online":true}'
  Start-Sleep -Seconds 3
  ok '3 s after driving ends: still the race screen (a tow or a reset does not flick it)' ((Cdp-Eval 'ShellRace.on') -eq $true)
  Push 'nav' '{"to":"review","seq":61,"driving":false}'      # the deck's REVIEW during the 5 s wait (irdash already says not driving)
  ok "5 s after it ends the deck's REVIEW from the wait opens ($(Cdp-Eval 'Shell.log.slice(-1)[0]'))" (Wait-Until "!ShellRace.on && Shell.cur === 'review' && document.getElementById('raceHost').hidden && Shell.log.slice(-1)[0] === 'review:drive:pending'" 4)
  Door 'home'
  ok "out of the car the stream asks only the shell's four channels again ($(Cdp-Eval '(data.vars || []).join()'))" ((Cdp-Eval 'data.set === "" && (data.vars || []).join() === "SessionFlags,IsReplayPlaying,IsOnTrack,SessionNum"') -eq $true)
  $null = Cdp-Eval 'clearInterval(window.__fr); 1'
  ok "no page error ($(Cdp-Eval '__errs.join(" | ")'))" ((Cdp-Eval '__errs.length') -eq 0)
  ok "no exception seen by Chrome ($($script:cdp.errors -join ' | '))" ($script:cdp.errors.Count -eq 0)

  # ------------------------------------------------------------------ 4. request rate
  Section '4. request rate (20 s each)'
  Start-Sleep -Seconds 4
  $m = Rate
  "  info HOME idle: $($m.n) requests in 20 s = $($m.rate) / s ($($m.routes)); $($m.streams) stream open, $($m.opens) reconnects"
  ok "HOME idle: $($m.rate) requests / s (ceiling 2), one stream" ($m.rate -le 2 -and $m.streams -eq 1)
  $null = Cdp-Eval $frame
  Push 'rig' '{"driving":true,"sessionOn":true,"simRunning":true,"online":true}'
  $null = Wait-Until 'ShellRace.on' 4
  Start-Sleep -Seconds 2
  $m = Rate
  "  info driving: $($m.n) requests in 20 s = $($m.rate) / s besides the stream ($($m.routes))"
  ok "driving: $($m.rate) requests / s besides the stream (ceiling 1)" ($m.rate -le 1)
  $null = Cdp-Eval 'clearInterval(window.__fr); 1'
  Push 'rig' '{"driving":false,"sessionOn":false,"simRunning":false,"online":true}'
  Cdp-Close

  # ------------------------------------------------------------------ 5. a few more (fresh page)
  Section '5. ?page=, ?race=1, driving at load'
  Cdp-Open "http://localhost:$PORT/app/index.html?intro=0&page=races" -Port ($CDP + 1)
  ok '?page=races opens RACES first' (Wait-Until "window.Shell && Shell.cur === 'races' && document.querySelectorAll('#page .rc .card').length === 3" 10)
  Cdp-Close
  Cdp-Open "http://localhost:$PORT/app/index.html?intro=0&race=1" -Port ($CDP + 2)
  ok '?race=1 shows the race screen whatever the rig says, no page mounted' (Wait-Until "window.Shell && ShellRace.on && !document.getElementById('raceHost').hidden && Shell.cur === '' && data.set === 'race'" 10)
  Cdp-Shot (Join-Path $shots 'shell-race-forced.png')
  Cdp-Close

  # ------------------------------------------------------------------ 6. Friends mode
  Section '6. Friends mode: its layer, pages closed while a guest drives, the clean-lap call'
  Push 'rig' '{"driving":false,"sessionOn":false,"simRunning":false,"online":true}'
  Push 'guest' '{"active":false}'
  Cdp-Open "http://localhost:$PORT/app/index.html?intro=0&page=races" -Port ($CDP + 3)
  $null = Wait-Until "window.Shell && Shell.cur === 'races'" 10
  $g = '{"active":true,"driver":"Sam","driverId":"sam","voiceDriver":true,"car":{"name":"GR86","full":"Toyota GR86","aids":""},"track":{"name":"Road Atlanta","full":"Road Atlanta Full Course"},"wheel":"light","line":true,"lineKey":true,"coach":true,"board":true,"times":[{"name":"Alex","time":93.2},{"name":"Sam","time":94.1}]}'
  [IO.File]::WriteAllText((Join-Path $fx 'guest.json'), $g, (New-Object Text.UTF8Encoding($false)))   # what /guest answers after a lap (guest.js asks once more)
  Push 'guest' $g
  $gq = '(() => { const f = document.getElementById("guestFrame"); const d = f && f.contentDocument; const g = d && d.getElementById("guest"); return g ? g.className : ""; })()'
  ok 'a guest is on: the Friends mode layer shows its setup card' (Wait-Until "!document.getElementById('guestHost').hidden && $gq === 'setup'" 10) (Cdp-Eval $gq)
  ok 'with the guest only choosing, the page stays (under the layer)' ((Cdp-Eval "Shell.cur === 'races' && !Shell.block") -eq $true)
  Start-Sleep -Milliseconds 500
  Cdp-Shot (Join-Path $shots 'shell-guest.png')
  $null = Cdp-Eval $frame
  Push 'rig' '{"driving":true,"sessionOn":true,"simRunning":true,"online":true}'
  Push 'guest' $g.Replace('"coach":true', '"coach":false')       # irdash pushes the guest part again: the view redraws as the drive view
  ok 'a guest drives: the page is closed, no race screen, the drive view shows' (Wait-Until "Shell.block && Shell.cur === '' && document.getElementById('page').children.length === 0 && document.getElementById('raceHost').hidden && !ShellRace.on && $gq === 'drive'" 8) "($(Cdp-Eval $gq) / $(Cdp-Eval 'Shell.log.slice(-2).join(" | ")'))"
  Door 'review'
  ok "a door during the guest drive is refused ($(Cdp-Eval 'Shell.log.slice(-1)[0]'))" ((Cdp-Eval "Shell.cur === '' && Shell.log.slice(-1)[0] === 'refused review:press:door'") -eq $true)
  ok "the stream asks for Friends mode's channels ($(Cdp-Eval 'data.set + "|" + (data.vars || []).length'))" ((Cdp-Eval 'data.set === "" && (data.vars || []).length > 20 && (data.vars || []).includes("LapCurrentLapTime")') -eq $true)
  $null = Get-J "http://localhost:$CTL/__reset"
  $null = Cdp-Eval '(() => { const w = document.getElementById("guestFrame").contentWindow; w.eval("L.laps.push({ n: 99, time: 93.512, clean: true })"); return 1; })()'
  $lap = $false; for ($i = 0; $i -lt 12 -and -not $lap; $i++) { Start-Sleep -Milliseconds 250; $s = Get-J "http://localhost:$CTL/__stats"; $lap = [bool]($s.routes.PSObject.Properties | Where-Object { $_.Name -eq '/api/guest/lap' }) }
  ok 'a clean guest lap is sent to irdash (/api/guest/lap: the friends leaderboard)' $lap
  $null = Cdp-Eval 'window.__fv = Object.assign(window.__fv, { LapCurrentLapTime: 42.3, SessionTime: 500, Lap: 3, LapDistPct: 0.4, Throttle: 0.8, Brake: 0, LapLastLapTime: 94.1, LapBestLapTime: 93.9 }); 1'
  Start-Sleep -Milliseconds 800
  Cdp-Shot (Join-Path $shots 'shell-guest-drive.png')
  Push 'nav' '{"to":"rig","seq":90,"driving":false}'
  ok "a deck request during the guest drive is kept ($(Cdp-Eval 'Shell.log.slice(-1)[0]'))" ((Cdp-Eval "Shell.pending === 'rig'") -eq $true)
  $null = Cdp-Eval 'clearInterval(window.__fr); 1'
  Push 'rig' '{"driving":false,"sessionOn":false,"simRunning":false,"online":true}'
  Push 'guest' '{"active":false}'
  ok "the guest is gone: the layer goes and the kept request opens ($(Cdp-Eval 'Shell.log.slice(-1)[0]'))" (Wait-Until "document.getElementById('guestHost').hidden && !document.getElementById('guestFrame') && Shell.cur === 'rig'" 6)
  Cdp-Close

  # ------------------------------------------------------------------ 7. the start-up (W3-2's Startup.init)
  Section '7. the start-up: never on a window opened while he drives; stopped when he gets in'
  [IO.File]::WriteAllText((Join-Path $fx 'showcase~who=page.json'), '{"play":true,"seq":1,"driving":false}', (New-Object Text.UTF8Encoding($false)))
  Push 'rig' '{"driving":true,"sessionOn":true,"simRunning":true,"online":true}'
  Cdp-Open "http://localhost:$PORT/app/index.html" -Port ($CDP + 4)
  $null = Wait-Until 'window.Shell && data.seq >= 0' 10
  Start-Sleep -Seconds 3
  ok "a window opened while he drives: no start-up ($(Cdp-Eval 'Shell.log.join(" | ")'))" ((Cdp-Eval "!ShellStartup.running && document.getElementById('startup').hidden && !Shell.log.includes('startup')") -eq $true)
  Cdp-Close
  Push 'rig' '{"driving":false,"sessionOn":false,"simRunning":false,"online":true}'
  Cdp-Open "http://localhost:$PORT/app/index.html" -Port ($CDP + 5)
  ok 'not driving: irdash says play, the start-up plays' (Wait-Until "window.ShellStartup && ShellStartup.running && !document.getElementById('startup').hidden" 8)
  $null = Cdp-Eval '(() => { const A = window.AudioContext; window.__acs = []; window.AudioContext = function () { const c = new A(); window.__acs.push(c); return c; }; return 1; })()'   # before the first light's tone (1 s)
  Start-Sleep -Milliseconds 2600
  Cdp-Shot (Join-Path $shots 'shell-startup.png')
  $null = Cdp-Eval $frame
  Push 'rig' '{"driving":true,"sessionOn":true,"simRunning":true,"online":true}'
  ok "he gets in the car: the start-up stops at once, lights, dial and tones ($(Cdp-Eval 'Shell.log.slice(-3).join(" | ")'))" (Wait-Until "ShellRace.on && !ShellStartup.running && document.getElementById('startup').hidden && document.getElementById('startup').children.length === 0 && Shell.log.includes('startup stopped')" 4)
  Start-Sleep -Milliseconds 300
  # startup.js makes no AudioContext at all in quiet hours (23:00-07:00 local): then the check is that none was made (2026-12-02 23:14: a false FAIL every night after 23:00)
  ok "its tones are stopped too ($(Cdp-Eval 'window.__acs.map(c => c.state).join()') AudioContext; quiet hours = none made)" ((Cdp-Eval '(() => { const h = new Date().getHours(); const quiet = h >= 23 || h < 7; return quiet ? window.__acs.length === 0 : (window.__acs.length >= 1 && window.__acs.every(c => c.state === "closed")); })()') -eq $true)
  $null = Cdp-Eval 'clearInterval(window.__fr); 1'
  Push 'rig' '{"driving":false,"sessionOn":false,"simRunning":false,"online":true}'
  Cdp-Close

  # ------------------------------------------------------------------ 8. P5: the idle return (findings-pass-5 item 6, PLAN 12)
  Section '8. P5: back to HOME after 30 minutes without a press, and at T-10 before his official race; never while he drives or a guest is on'
  Push 'rig' '{"driving":false,"sessionOn":false,"simRunning":false,"online":true}'
  Push 'guest' '{"active":false}'
  # his official race 10 minutes and 6 seconds away (/official as official.cs sends it: loaded, next, nextMine)
  $raceAt = [DateTimeOffset]::UtcNow.AddSeconds(606).ToString('yyyy-MM-ddTHH:mm:ssZ')
  [IO.File]::WriteAllText((Join-Path $fx 'official.json'), '{"loaded":true,"nextMine":true,"next":{"t":"' + $raceAt + '","series":"GR86 Cup","track":"Lime Rock Park","id":"o12345678","his":true},"days":[]}', (New-Object Text.UTF8Encoding($false)))
  Cdp-Open "http://localhost:$PORT/app/index.html?intro=0&page=review" -Port ($CDP + 6)
  $null = Wait-Until "window.Shell && Shell.cur === 'review' && data.online" 10
  ok "the shell read his next official race from /official ($(Cdp-Eval 'new Date(ShellIdle.race).toISOString()'))" (Wait-Until "ShellIdle.race === Date.parse('$raceAt')" 6)
  # 30 minutes made 3 s for the test; the race moved out of the way first
  $null = Cdp-Eval '(() => { ShellIdle.race = 0; ShellIdle.ms = 3000; ShellIdle.press(); return 1; })()'
  Start-Sleep -Milliseconds 1800
  $null = Cdp-Eval '(() => { document.body.dispatchEvent(new PointerEvent("pointerdown", { bubbles: true })); return 1; })()'     # a touch: the time starts again
  Start-Sleep -Milliseconds 2000
  ok "a touch 1.8 s in starts the time again: still REVIEW 3.8 s after the last door ($(Cdp-Eval 'Shell.cur'))" ((Cdp-Eval "Shell.cur === 'review'") -eq $true)
  ok "no press for the whole time: HOME by itself, irdash told ($(Cdp-Eval 'Shell.log.slice(-1)[0] + " / " + Shell.told.slice(-1)[0]'))" (Wait-Until "Shell.cur === 'home' && Shell.log.slice(-1)[0] === 'home:idle:idle' && Shell.told.slice(-1)[0] === '/api/nav?to=home'" 4)
  # a page in a frame (RIG's MORE: the old Performance page): a touch in there counts too (lib/host.js posts it)
  Door 'review'; $null = Wait-Until "Shell.cur === 'review'" 5
  $null = Cdp-Eval '(() => { ShellIdle.at = performance.now() - 2500; ShellIdle.arm(); window.postMessage({ paddock: "press" }, location.origin); return 1; })()'
  Start-Sleep -Milliseconds 1500
  ok "a press message from a page's frame starts the time again too ($(Cdp-Eval 'Shell.cur'))" ((Cdp-Eval "Shell.cur === 'review'") -eq $true)
  # driving: never
  $null = Cdp-Eval $frame
  Push 'rig' '{"driving":true,"sessionOn":true,"simRunning":true,"online":true}'
  $null = Wait-Until 'Shell.block' 5
  $null = Cdp-Eval '(() => { ShellIdle.at = performance.now() - 60000; ShellIdle.fire(); return 1; })()'
  ok "while he drives the idle return holds (the race screen stays; $(Cdp-Eval 'Shell.log.slice(-1)[0]'))" ((Cdp-Eval "Shell.block && ShellRace.on && Shell.cur === '' && Shell.log.slice(-1)[0] === 'idle:held'") -eq $true)
  $null = Cdp-Eval 'clearInterval(window.__fr); 1'
  Push 'rig' '{"driving":false,"sessionOn":false,"simRunning":false,"online":true}'
  $null = Wait-Until "Shell.cur === 'home' && !Shell.block" 10
  # a guest on: never
  Door 'races'; $null = Wait-Until "Shell.cur === 'races'" 5
  Push 'guest' $g
  $null = Wait-Until "ShellGuests.active" 5
  $null = Cdp-Eval '(() => { ShellIdle.at = performance.now() - 60000; ShellIdle.fire(); return 1; })()'
  ok "while a guest is on the idle return holds ($(Cdp-Eval 'Shell.cur + " / " + Shell.log.slice(-1)[0]'))" ((Cdp-Eval "Shell.cur === 'races' && Shell.log.slice(-1)[0] === 'idle:held'") -eq $true)
  Push 'guest' '{"active":false}'
  $null = Wait-Until "!ShellGuests.active" 5
  # T-10: a page opened before it goes HOME at once; a page opened after it stays
  $null = Cdp-Eval '(() => { ShellIdle.ms = 3600000; return 1; })()'
  Door 'review'; $null = Wait-Until "Shell.cur === 'review'" 5
  $null = Cdp-Eval '(() => { ShellIdle.race = Date.now() + 600000 + 1500; ShellIdle.arm(); return 1; })()'
  ok "T-10: the page he left open goes HOME at the ten-minute mark ($(Cdp-Eval 'Shell.log.slice(-1)[0]'))" (Wait-Until "Shell.cur === 'home' && Shell.log.slice(-1)[0] === 'home:idle:official'" 5)
  Start-Sleep -Milliseconds 300
  Cdp-Shot (Join-Path $shots 'shell-idle-home.png')
  Door 'review'; $null = Wait-Until "Shell.cur === 'review'" 5
  Start-Sleep -Milliseconds 2500
  ok "a page he opens after T-10 stays ($(Cdp-Eval 'Shell.cur'))" ((Cdp-Eval "Shell.cur === 'review'") -eq $true)
  Cdp-Close
  Remove-Item (Join-Path $fx 'official.json') -ErrorAction SilentlyContinue
} catch {
  $script:fail++; "  FAIL  the test stopped: $($_.Exception.Message) ($($_.InvocationInfo.PositionMessage))"
} finally {
  Cdp-Close
  if ($pret) { Stop-Process -Id $pret.Id -Force -ErrorAction SilentlyContinue }
  Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
  Exit-TestLock
}
# W24-C: every word on the top screen is caps, in the CSS and in the source
$w24 = Join-Path $root 'dash\www\app'
ok 'W24-C banner css is uppercase' ((Get-Content -Raw (Join-Path $w24 'shell.css')) -match '\.shell-banner \{ text-transform: uppercase;')
ok 'W24-C toast css is uppercase' ((Get-Content -Raw (Join-Path $w24 'pages\races.css')) -match '\.rc \.toast \{ text-transform: uppercase;')
ok 'W24-C home .none css is uppercase' ((Get-Content -Raw (Join-Path $w24 'pages\home.css')) -match '\.home \.none \{ text-transform: uppercase;')
$w24r = Get-Content -Raw (Join-Path $w24 'pages\races.js'); $w24h = Get-Content -Raw (Join-Path $w24 'pages\home.js')
ok 'W24-C DID NOT START in the source' ($w24r.Contains("'DID NOT START'") -and -not $w24r.Contains("'Did not start'"))
ok 'W24-C NO SCHEDULE in caps in the source; W49: NO RACE THIS WEEK is gone, OFF WEEK · NO RACE, SEASON OVER, TRACK NOT OWNED in its place' ($w24h.Contains("'NO SCHEDULE'") -and -not $w24h.Contains("NO RACE THIS WEEK") -and $w24h.Contains("['OFF WEEK', 'NO RACE']") -and $w24h.Contains("'SEASON OVER'") -and $w24h.Contains("'TRACK NOT OWNED'") -and -not $w24h.Contains("'No schedule'"))
foreach ($s in 'home', 'races', 'review', 'rig', 'restarting', 'offline', 'kids', 'tow', 'keymsg', 'driving', 'race-forced', 'guest', 'guest-drive', 'startup', 'idle-home') { ok "picture tests\shots\rework\shell-$s.png" (Test-Path (Join-Path $shots "shell-$s.png")) }
"shell-test: $($script:pass) ok, $($script:fail) FAIL"
if ($script:fail -gt 0 -or $script:pass -eq 0) { exit 1 }
