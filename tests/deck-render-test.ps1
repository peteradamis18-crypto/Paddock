# deck-render-test.ps1 (W3-4): ONE renderer for every key picture. OFFLINE: headless Chrome only; writes deck\keys\, deck\preview-*.png
# (both made again by every build) and pictures in tests\shots\rework.
#   1. tools\deck-render.ps1 makes one 144 px PNG per key of deck\layout.json (MAIN, QUIT; D7: the MORE page is gone) and the two preview sheets
#   2. the colour says the job: a gold key is gold, a grey key grey, a red key red, a green key green, a plain key black (pixels sampled)
#   3. every label is 26 px or more on the 144 px picture (30 on one line, 2 x 26 on two) and fits the key; every glyph is 50 % of the key or more
#   4. the add-on draws with the same function: its EXIT key on the RACES screen is byte-equal to render.html's EXIT, and an opener key
#      (FRIENDS) the add-on paints is byte-equal to the picture build-deck.ps1 packs for that key
#   5. D6: the gold and green fills counted per page (MAIN: DRIVE gold, green only AI RACE / OFFICIAL / FRIENDS / RACE; QUIT none; LOCK
#      grey on QUIT) and per add-on screen (AI RACE: START the one gold; REVIEW: SHOW; no green on AI RACE, REVIEW, SOUND; WATCH grey)
#   6. D7: the colour rules on FRIENDS, MY DRIVE, OVERLAYS and REPLAY counted from the pixels: one gold key each (DRIVE / NEXT DRIVER / PLAY, START),
#      GET OUT red on every screen that has it, no green, no amber on an action key, EXIT grey
#   powershell -ExecutionPolicy Bypass -File tests\deck-render-test.ps1
$ErrorActionPreference = 'Continue'
$root = Split-Path -Parent $PSScriptRoot
. (Join-Path $PSScriptRoot 'deck-harness.ps1')
. (Join-Path $PSScriptRoot 'deck-fixtures.ps1')
. (Join-Path $PSScriptRoot 'deck-d4-lib.ps1')
. (Join-Path $PSScriptRoot 'guard.ps1')
Assert-RigFree
try { [Diagnostics.Process]::GetCurrentProcess().PriorityClass = 'BelowNormal' } catch { }
$shots = Join-Path $root 'tests\shots\rework'; New-Item -ItemType Directory -Force $shots | Out-Null
$pass = 0; $fail = 0
function Check($what, $ok, $why) { if ($ok) { $script:pass++; "  ok    $what" } else { $script:fail++; "  FAIL  $what$(if ($why) { ' -> ' + $why })" } }
function Section($s) { Assert-RigFree -Where $s; ''; $s }
Add-Type -AssemblyName System.Drawing
'deck render test (W3-4)'
$deck = Join-Path $root 'deck'
$L = [IO.File]::ReadAllText((Join-Path $deck 'layout.json'), [Text.Encoding]::UTF8) | ConvertFrom-Json

Section '1. tools\deck-render.ps1'
$t0 = Get-Date
$o = & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'tools\deck-render.ps1') 2>&1 | ForEach-Object { "$_" }
Check 'deck-render.ps1 ran and said what it made' ($LASTEXITCODE -eq 0 -and ($o -join ' ') -match 'rendered (\d+) keys') ($o -join ' ')
$want = 0; $bad = @()
foreach ($p in $L.pageOrder) {
  foreach ($k in $L.pages.$p) {
    $want++
    $f = Join-Path $deck "keys\$p\$($k.c),$($k.r).png"
    if (-not (Test-Path -LiteralPath $f)) { $bad += "$p $($k.c),$($k.r) missing"; continue }
    if ((Get-Item -LiteralPath $f).LastWriteTime -lt $t0.AddSeconds(-2)) { $bad += "$p $($k.c),$($k.r) old" }
    $im = [Drawing.Image]::FromFile($f); if ($im.Width -ne 144 -or $im.Height -ne 144) { $bad += "$p $($k.c),$($k.r) is $($im.Width)x$($im.Height)" }; $im.Dispose()
  }
}
$made = @(Get-ChildItem (Join-Path $deck 'keys') -Recurse -Filter '*,*.png').Count
Check "one fresh 144 x 144 picture per key: MAIN $(@($L.pages.MAIN).Count) + MORE $(@($L.pages.MORE).Count) + QUIT $(@($L.pages.QUIT).Count) = $want, made $made" ($bad.Count -eq 0 -and $made -eq $want) ($bad -join '; ')
foreach ($p in $L.pageOrder) {
  $f = Join-Path $deck "preview-$p.png"
  $okp = (Test-Path $f) -and (Get-Item $f).LastWriteTime -ge $t0.AddSeconds(-2)
  if ($okp) { $im = [Drawing.Image]::FromFile($f); $okp = $im.Width -eq 1210 -and $im.Height -eq 610; $im.Dispose(); Copy-Item $f (Join-Path $shots "deck-$($p.ToLower()).png") -Force }
  Check "the $p contact sheet deck\preview-$p.png (8 x 4 keys) is there" $okp
}
# W13-V2: the TALK key (MAIN 7,0): label TALK, the mic glyph is drawn (bright pixels in the middle of the dark key), picture tests\shots\rework\deck-talk.png
$talkSpec = $L.pages.MAIN | Where-Object { $_.c -eq 7 -and $_.r -eq 0 } | Select-Object -First 1
$talkPng = Join-Path $deck 'keys\MAIN\7,0.png'; $bright = 0
if (Test-Path -LiteralPath $talkPng) {
  $bm = New-Object Drawing.Bitmap $talkPng
  for ($yy = 20; $yy -lt 90; $yy += 2) { for ($xx = 50; $xx -lt 95; $xx += 2) { $px = $bm.GetPixel($xx, $yy); if ($px.R -gt 150 -and $px.G -gt 150) { $bright++ } } }
  $bm.Dispose(); Copy-Item -LiteralPath $talkPng (Join-Path $shots 'deck-talk.png') -Force
}
Check "W13-V2: MAIN 7,0 is TALK with the mic glyph, drawn ($bright bright glyph pixels), picture deck-talk.png" ($talkSpec -and (@($talkSpec.label) -join ' ') -eq 'TALK' -and $talkSpec.glyph -eq 'mic' -and $bright -gt 40 -and (Test-Path (Join-Path $shots 'deck-talk.png')))

Section '2. colour by job (pixels)'
function Px($page, $pos, $x = 6, $y = 6) { $bm = New-Object Drawing.Bitmap (Join-Path $deck "keys\$page\$pos.png"); $c = $bm.GetPixel($x, $y); $bm.Dispose(); $c }
function Near($c, $hex) { $w = [Drawing.ColorTranslator]::FromHtml($hex); [Math]::Abs($c.R - $w.R) -le 3 -and [Math]::Abs($c.G - $w.G) -le 3 -and [Math]::Abs($c.B - $w.B) -le 3 }
$art = [IO.File]::ReadAllText((Join-Path $deck 'keyart.js'))
function Tok($n) { [regex]::Match($art, "\b$n\s*:\s*'(#[0-9a-f]{6})'").Groups[1].Value }
$cases = @(@('gold', 'MAIN', '1,0', 'DRIVE', 'gold'), @('green', 'MAIN', '2,0', 'AI RACE', 'green'), @('red', 'MAIN', '0,1', 'GET OUT', 'red'), @('grey', 'MAIN', '5,0', 'KIDS', 'grey'), @('black', 'MAIN', '0,0', 'HOME', 'key'))
foreach ($cs in $cases) {
  $c = Px $cs[1] $cs[2]; $hex = Tok $cs[4]
  Check "$($cs[3]) ($($cs[1]) $($cs[2])) is $($cs[0]) ($hex): rgb $($c.R),$($c.G),$($c.B)" ($hex -and (Near $c $hex))
}
$roleOf = @{}; foreach ($p in $L.pageOrder) { foreach ($k in $L.pages.$p) { $roleOf["$p $($k.c),$($k.r)"] = $k.role } }
$wrong = @(); foreach ($kv in $roleOf.GetEnumerator()) { $pp = $kv.Key.Split(' '); $c = Px $pp[0] $pp[1]; $hex = Tok $(if ($kv.Value -eq 'white') { 'key' } else { $kv.Value }); if (-not (Near $c $hex)) { $wrong += $kv.Key } }
Check "every key's fill is its role colour from keyart.js ($($roleOf.Count) keys)" ($wrong.Count -eq 0) ($wrong -join ', ')
Check 'only one gold key on MAIN (the one thing he most likely wants now: DRIVE)' (@($L.pages.MAIN | Where-Object { $_.role -eq 'gold' }).Count -eq 1)
# D5 (findings-pass-3 item 10): EXIT is grey (--raise, ink icon and word) on QUIT and every add-on screen; red is only for what ends something
$ex2 = Px 'QUIT' '7,3'; $exA = $null
$e96 = Join-Path $deck 'keys\exit-96.png'; if (Test-Path $e96) { $bm = New-Object Drawing.Bitmap $e96; $exA = $bm.GetPixel(10, 10); $bm.Dispose() }
Check "EXIT is grey ($(Tok 'grey')) on QUIT (rgb $($ex2.R),$($ex2.G),$($ex2.B)) and the add-on screens (exit-96.png, rgb $($exA.R),$($exA.G),$($exA.B)), not red" ((Near $ex2 (Tok 'grey')) -and $exA -and (Near $exA (Tok 'grey')))
$redHex = Tok 'red'; $redKeys = @(); foreach ($p in $L.pageOrder) { foreach ($k in $L.pages.$p) { if (Near (Px $p "$($k.c),$($k.r)") $redHex) { $redKeys += (@($k.label) -join ' ') } } }
$redKeys = @($redKeys | Sort-Object -Unique)
Check "the red keys on the pictures are only SHUT DOWN, GET OUT, QUIT TO MENU ($($redKeys -join ', ')); YES is the add-on's" ($redKeys.Count -eq 3 -and @($redKeys | Where-Object { @('SHUT DOWN', 'GET OUT', 'QUIT TO MENU') -notcontains $_ }).Count -eq 0) ($redKeys -join ', ')
# D6 (findings-pass-4 item 7): the fills counted per page from the pictures. Gold: MAIN's DRIVE only. Green: only the keys that start a
# session (MAIN's AI RACE, OFFICIAL, FRIENDS, RACE). QUIT has neither; LOCK is grey.
$fillCount = @{}
foreach ($p in $L.pageOrder) {
  $g = @(); $gr = @()
  foreach ($k in $L.pages.$p) { $c = Px $p "$($k.c),$($k.r)"; $nm = (@($k.label) -join ' '); if (Near $c (Tok 'gold')) { $g += $nm }; if (Near $c (Tok 'green')) { $gr += $nm } }
  $fillCount[$p] = @{ gold = @($g); green = @($gr) }
  "        $p fills: gold $($g.Count) ($($g -join ', ')), green $($gr.Count) ($($gr -join ', '))"
}
Check "MAIN: one gold fill (DRIVE) and green only on the keys that start a session ($(@($fillCount.MAIN.green | Sort-Object) -join ', '))" ((@($fillCount.MAIN.gold) -join ',') -eq 'DRIVE' -and (@($fillCount.MAIN.green | Sort-Object) -join ',') -eq 'AI RACE,FRIENDS,OFFICIAL,TO RACE')
Check 'QUIT: no gold and no green fill at all (D7: there is no MORE page)' (@($fillCount.QUIT.gold + $fillCount.QUIT.green).Count -eq 0 -and -not $fillCount.ContainsKey('MORE'))
$lock = Px 'QUIT' '1,3'
Check "LOCK (QUIT 1,3, D7: it moved from MORE) is grey since D6, not amber (rgb $($lock.R),$($lock.G),$($lock.B))" (Near $lock (Tok 'grey'))

Section '3. labels: 20 px or more on the key, and they fit'
$m = [IO.File]::ReadAllText((Join-Path $deck 'keys\measure.json')) | ConvertFrom-Json
$small = @(); $nofit = @(); $noglyph = @(); $smallGlyph = @(); $n = 0
foreach ($p in $m.measure.PSObject.Properties) { foreach ($k in $p.Value.PSObject.Properties) {
  $n++
  foreach ($px in @($k.Value.labelPx)) { if ([double]$px -lt 26) { $small += "$($p.Name) $($k.Name) $px px" } }
  if (-not $k.Value.fits) { $nofit += "$($p.Name) $($k.Name)" }
  $spec = $L.pages.($p.Name) | Where-Object { "$($_.c),$($_.r)" -eq $k.Name } | Select-Object -First 1
  if (-not $k.Value.glyph -and $spec.show -ne 'label') { $noglyph += "$($p.Name) $($k.Name)" }
  if ($k.Value.glyph -and [int]$k.Value.glyphPct -lt 50) { $smallGlyph += "$($p.Name) $($k.Name) $($k.Value.glyphPct) %" }
} }
Check "every label line is 26 px or more on the 144 px picture: 30 on one line, 2 x 26 on two ($n keys measured)" ($n -eq $want -and $small.Count -eq 0) ($small -join '; ')
Check 'every label fits inside its key at that size' ($nofit.Count -eq 0) ($nofit -join '; ')
# W30-B (findings-pass-26 item 2): a note is 16 px or more on the key AS SHOWN: openers are drawn at 144 and shown at 96 (x 2/3), so 24 px drawn
$noteBad = @(); $nn = 0
foreach ($f in $m.faces.PSObject.Properties) { foreach ($px in @($f.Value.notePx)) { $nn++; if ([double]$px * 96 / 144 -lt 16) { $noteBad += "$($f.Name) $px px drawn = $([Math]::Round([double]$px * 96 / 144, 1)) px shown" } } }
Check "every note and count line is 16 px or more as shown at 96 px ($nn measured on the VOL, SPOTTER and OFFICIAL faces)" ($nn -ge 4 -and $noteBad.Count -eq 0) ($noteBad -join '; ')
Check 'every key has its glyph (a name from the glyph set in keyart.js; the words-only half of QUIT TO MENU has none)' ($noglyph.Count -eq 0) ($noglyph -join '; ')
Check 'every glyph is 50 % of the key or more, also on two-line keys (W3-4 review)' ($smallGlyph.Count -eq 0) ($smallGlyph -join '; ')

Section '4. the add-on draws with the same function'
$fx = @{ '/guest' = @{}; '/overlays' = @{}; '/replay' = @{ ready = $false }; '/doctor' = @{}; '/showcase' = @{ seq = 0; play = $false; driving = $false }; '/api/library' = @{ races = @(); storage = @{ freeGb = 280 } } }
$html = Join-Path $env:TEMP 'deck-render-test-harness.html'
$url = Build-DeckHarness (Join-Path $root 'deck-intro\plugin.html') $html
$h = [IO.File]::ReadAllText($html).Replace("TILE.RigConfirm = 'confirm';", "TILE.RigConfirm = 'confirm'; OPEN.push(['k-races', 'com.peter.rigintro.races', 5, 3]); TILE.RigRaces = 'races';").Replace("return realFetch(url, opt);", "return Promise.resolve(new Response('{}', { headers: { 'Content-Type': 'application/json' } }));")
[IO.File]::WriteAllText($html, $h, (New-Object Text.UTF8Encoding($false)))
$b = Start-DeckBrowser 9372
try {
  $page = New-DeckPage $b $url
  Start-Sleep -Milliseconds 600
  Start-DeckAddon $page $fx
  Start-Sleep -Seconds 2
  $friends = Invoke-DeckJs $page "__sd.images['k-friends'] || ''"
  $pack = [Convert]::ToBase64String([IO.File]::ReadAllBytes((Join-Path $deck 'keys\MAIN\4,0.png')))
  Check 'the FRIENDS key the add-on paints is byte-equal to the picture build-deck.ps1 packs for MAIN 4,0' ($friends -and $friends.Substring($friends.IndexOf(',') + 1) -eq $pack)
  $null = Invoke-DeckJs $page "(async () => { __sd.pressOpener('races'); await __sd.sleep(1800); return 1; })()"
  $exitUrl = Invoke-DeckJs $page "__sd.images[__sd.tileCtx(7, 3)] || ''"
  if ($exitUrl) { Save-DataUrlPng $exitUrl (Join-Path $shots 'deck-races-exit.png') }
  $ref = [Convert]::ToBase64String([IO.File]::ReadAllBytes((Join-Path $deck 'keys\exit-96.png')))
  Check 'the RACES screen is open and its EXIT key (7,3) has a picture' ((Invoke-DeckJs $page '__sd.cur') -eq 'RigRaces' -and $exitUrl)
  Check 'that EXIT key is byte-equal to the EXIT render.html draws from the same spec (one drawing function)' ($exitUrl -and $exitUrl.Substring($exitUrl.IndexOf(',') + 1) -eq $ref)
  $plS = [IO.File]::ReadAllText((Join-Path $root 'deck-intro\plugin.html'))
  $stops = @([regex]::Matches($plS, "'stop'") | ForEach-Object { $plS.Substring([Math]::Max(0, $_.Index - 40), 50) -replace '\s+', ' ' })
  Check "D5/D7: the add-on's only red keys are the CONFIRM screen's YES and GET OUT (FRIENDS, MY DRIVE); its EXIT region is grey ($($stops.Count) red: $($stops -join ' | '))" ($stops.Count -eq 3 -and @($stops | Where-Object { $_ -match "'YES'" }).Count -eq 1 -and @($stops | Where-Object { $_ -match "'GET OUT'" }).Count -eq 2 -and $plS -match "act: 'exit', arg: null, style: 'grey', wrap: 0, key: KEYART\.EXIT")
  Check 'plugin.html names no colour of its own (every colour comes from keyart.js)' (-not ([IO.File]::ReadAllText((Join-Path $root 'deck-intro\plugin.html')) -match "#[0-9a-fA-F]{6}\b|'#[0-9a-fA-F]{3}'"))
  Check 'and has no copied colour tables left (FCOLORS ... SNDCOLORS)' (-not ([IO.File]::ReadAllText((Join-Path $root 'deck-intro\plugin.html')) -match '[A-Z]+COLORS'))

  Section '5. D6: the fills per add-on screen (drawn, then counted from the pixels)'
  # each screen drawn from a state with the add-on's own drawing (KEYART.drawRegion / drawKey); a key counts as gold or green when its
  # bottom-right corner is that fill. One gold (the screen's primary) at most; green on none of them (green starts a session: MAIN only).
  $mdJ = (New-MyDriveFixture) | ConvertTo-Json -Depth 8 -Compress; $sndJ = (New-SoundFixture) | ConvertTo-Json -Depth 8 -Compress
  $rvRace = Read-D4Review $root 'card-race'; $rv8 = Read-D4Review $root 'card-practice-8'
  $fc = Invoke-DeckJs $page @"
(() => {
  const hex = h => [1, 3, 5].map(i => parseInt(h.substr(i, 2), 16)), near = (p, h) => { const c = hex(h); return Math.abs(p[0] - c[0]) <= 3 && Math.abs(p[1] - c[1]) <= 3 && Math.abs(p[2] - c[2]) <= 3; };
  const fills = s => {
    s.regions = s.build(); const cv = document.createElement('canvas'); cv.width = 768; cv.height = 384; const g = cv.getContext('2d'); const out = { gold: [], green: [], n: 0 };
    for (const r of s.regions) {
      const px = r.c * 96 + 3, py = r.r * 96 + 3, pw = r.w * 96 - 6, ph = r.h * 96 - 6; out.n++;
      if (r.key && r.w === 1 && r.h === 1) KEYART.drawKey(g, px, py, pw, r.key); else KEYART.drawRegion(g, r, px, py, pw, ph, false);
      const p = g.getImageData(px + pw - 3, py + ph - 3, 1, 1).data, nm = r.text || r.act || (r.c + ',' + r.r);
      if (near(p, KEYART.C.gold)) out.gold.push(nm);
      if (near(p, KEYART.C.green) || near(p, KEYART.C.greenBright)) out.green.push(nm);
    }
    return out;
  };
  const res = {};
  MyDrive.m = $mdJ; MyDrive.lvl = { ready: true, level: 'medium', mode: 'fixed', kids: false }; MyDrive.view = 'home'; MyDrive.fail = null; MyDrive.failSkip = null; res.airace = fills(MyDrive);
  MyDrive.m = Object.assign({}, MyDrive.m, { phase: 'failed', aiStatus: 'UI CHANGED', msg: 'AI race stopped: Summary did not show the chosen car and track' }); res.aifailed = fills(MyDrive);
  Review.drives = []; Review.drive = 0; Review.j = $rvRace; Review.n = null; res.reviewRace = fills(Review);
  Review.j = $rv8; Review.n = null; res.review = fills(Review);
  Sound.s = $sndJ; Sound.local = {}; res.sound = fills(Sound);
  return res;
})()
"@
  foreach ($sn in 'airace', 'aifailed', 'review', 'reviewRace', 'sound') { $x = $fc.$sn; "        $sn ($($x.n) keys): gold $(@($x.gold).Count) ($(@($x.gold) -join ', ')), green $(@($x.green).Count) ($(@($x.green) -join ', '))" }
  Check 'AI RACE: one gold fill, START (D6: it was a green 3 x 2 block), and no green' ((@($fc.airace.gold) -join ',') -eq 'START' -and @($fc.airace.green).Count -eq 0)
  Check 'AI RACE after a start that backed out: START reads FAILED in amber, no gold and no green' (@($fc.aifailed.gold).Count -eq 0 -and @($fc.aifailed.green).Count -eq 0 -and (Invoke-DeckJs $page "MyDrive.regions.find(r => r.c === 4 && r.r === 1).text") -eq 'FAILED')
  Check 'REVIEW (practice and race): one gold fill, SHOW; WATCH is there and grey, no green' (@($fc.review.gold).Count -eq 1 -and @($fc.review.gold)[0] -match '^SHOW ' -and @($fc.reviewRace.gold).Count -eq 1 -and @($fc.review.green).Count -eq 0 -and @($fc.reviewRace.green).Count -eq 0 -and (Invoke-DeckJs $page "Review.regions.some(r => r.act === 'watch' && r.style === 'grey')") -eq $true)
  Check 'SOUND: no gold and no green fill' (@($fc.sound.gold).Count -eq 0 -and @($fc.sound.green).Count -eq 0)
  Check 'RACES: a race''s WATCH is grey (SHARE is its gold); no add-on WATCH key is green' ($plS -match "'WATCH', 'MIDDLE SCREEN', 'racewatch', race\.id, 'grey'" -and $plS -notmatch "'watch', cur\.n, 'go'")

  Section '6. D7: the colour rules on FRIENDS, MY DRIVE, OVERLAYS and REPLAY (drawn, then counted from the pixels)'
  # each state drawn with the add-on's own drawing; a key counts by its bottom-right pixel: gold = the one primary, red = GET OUT only,
  # green = nothing, amber = a wait or a warning (never an action key), grey = settings and EXIT
  $cj = Invoke-DeckJs $page @"
(() => {
  const hex = h => [1, 3, 5].map(i => parseInt(h.substr(i, 2), 16)), near = (p, h) => { const c = hex(h); return Math.abs(p[0] - c[0]) <= 3 && Math.abs(p[1] - c[1]) <= 3 && Math.abs(p[2] - c[2]) <= 3; };
  const fills = (s, tag) => {
    s.regions = s.build(); const cv = document.createElement('canvas'); cv.width = 768; cv.height = 384; const g = cv.getContext('2d'); const out = { tag, gold: [], red: [], green: [], amber: [], exit: '', n: 0 };
    for (const r of s.regions) {
      const px = r.c * 96 + 3, py = r.r * 96 + 3, pw = r.w * 96 - 6, ph = r.h * 96 - 6; out.n++;
      if (r.key && r.w === 1 && r.h === 1) KEYART.drawKey(g, px, py, pw, r.key); else KEYART.drawRegion(g, r, px, py, pw, ph, false);
      const o = r.key ? 9 : 3, p = g.getImageData(px + pw - o, py + ph - o, 1, 1).data, nm = r.text || r.act || (r.c + ',' + r.r);   // the EXIT key has a black inset
      if (near(p, KEYART.C.gold) || near(p, KEYART.C.goldBright)) out.gold.push(nm);
      if (near(p, KEYART.C.red)) out.red.push(nm);
      if (near(p, KEYART.C.green) || near(p, KEYART.C.greenBright)) out.green.push(nm);
      if (near(p, KEYART.C.amber)) out.amber.push(nm);
      if (r.act === 'exit') out.exit = near(p, KEYART.C.grey) ? 'grey' : 'other';
    }
    (window.__d7 = window.__d7 || {})[tag] = cv.toDataURL('image/png');
    return out;
  };
  const fr = { drivers: ['PETER', 'SAM'], driverId: 'peter', driver: 'Peter', car: { key: 'gt3', name: 'BMW M4 GT3' }, track: { key: 'rbr', name: 'Red Bull Ring' },
    carList: [{ key: 'gt3', name: 'BMW M4 GT3', aids: 'abs tc' }], trackList: [{ key: 'rbr', name: 'Red Bull Ring' }], wheel: 'medium', line: true, coach: false, board: true, session: false, driving: false };
  const ov = { widgets: [{ id: 'standings', name: 'STANDINGS', on: true, known: true }, { id: 'fuel', name: 'FUEL', on: false, known: true }],
    presets: [{ id: 'race', name: 'RACE', match: true, exists: true }], saveTo: 'race', running: true, onCount: 1, delta: { on: true, ref: 'best' }, editing: false, driving: false, msg: '', msgAge: null };
  const rp = { ready: true, inSession: true, driving: false, live: false, mode: 'paused', raw: 0, session: { name: 'RACE', lap: 5, laps: 20, frac: 0.4, fromLive: 95, time: 600 },
    watch: { idx: 3, pos: 4, num: '44', name: 'PETER' }, me: { idx: 3, num: '44' }, leader: { idx: 1, num: '7', name: 'SMITH' }, ahead: { pos: 3, num: '12' }, behind: { pos: 5, num: '9' },
    nextSession: { name: 'QUALIFY' }, cars: [{ idx: 1, pos: 1, num: '7', name: 'SMITH' }], multiClass: false,
    camera: { group: 1, name: 'TV1', count: 3, camera: 1, tv: true, cockpit: true, chase: true, onTv: true, autoTv: true, uiHidden: false }, photo: { state: 'idle', capture: 1 } };
  const cur = { carShort: 'CORVETTE GT3', trackShort: 'ROAD ATLANTA', layout: 'Full Course', fav: false };
  const res = [];
  Friends.g = fr; Friends.kb = null; res.push(fills(Friends, 'friends-choosing'));
  Friends.g = Object.assign({}, fr, { session: true, driving: false }); res.push(fills(Friends, 'friends-in-session-not-driving'));
  Friends.g = Object.assign({}, fr, { session: true, driving: true }); res.push(fills(Friends, 'friends-driving'));
  Friends.g = fr; Friends.kb = 'SA'; res.push(fills(Friends, 'friends-keyboard'));
  Friends.kb = null;
  MyDrive.m = Object.assign({}, $mdJ, { session: true, driving: false, current: cur }); res.push(fills(MyDrive, 'mydrive-session-not-driving'));
  MyDrive.m = Object.assign({}, $mdJ, { session: true, driving: true, current: Object.assign({}, cur, { fav: true }) }); res.push(fills(MyDrive, 'mydrive-driving-saved'));
  Overlays.o = ov; res.push(fills(Overlays, 'overlays'));
  Overlays.o = Object.assign({}, ov, { running: false, onCount: 0 }); res.push(fills(Overlays, 'overlays-off'));
  Overlays.o = Object.assign({}, ov, { editing: true }); res.push(fills(Overlays, 'overlays-editing'));
  Overlays.o = Object.assign({}, ov, { waiting: true }); res.push(fills(Overlays, 'overlays-waiting'));
  Replay.pick = null; Replay.r = rp; res.push(fills(Replay, 'replay-paused'));
  Replay.r = Object.assign({}, rp, { mode: 'play', raw: 1 }); res.push(fills(Replay, 'replay-playing'));
  Replay.r = Object.assign({}, rp, { mode: 'live', live: true, raw: 1 }); res.push(fills(Replay, 'replay-live'));
  Replay.r = Object.assign({}, rp, { photo: { state: 'saved', capture: 1 } }); res.push(fills(Replay, 'replay-photo-saved'));
  return res;
})()
"@
  foreach ($x in $cj) { "        $($x.tag) ($($x.n) keys): gold [$(@($x.gold) -join ', ')] red [$(@($x.red) -join ', ')] green [$(@($x.green) -join ', ')] amber [$(@($x.amber) -join ', ')] exit $($x.exit)" }
  function CJ($tag) { $cj | Where-Object { $_.tag -eq $tag } }
  $sheet = Invoke-DeckJs $page "(async () => { const tags = ['friends-in-session-not-driving', 'friends-driving', 'mydrive-session-not-driving', 'overlays', 'replay-paused', 'replay-playing']; const cv = document.createElement('canvas'); cv.width = 2 * 788; cv.height = 3 * 404; const g = cv.getContext('2d'); g.fillStyle = '#333'; g.fillRect(0, 0, cv.width, cv.height); for (let i = 0; i < tags.length; i++) await new Promise(res => { const im = new Image(); im.onload = () => { g.drawImage(im, (i % 2) * 788 + 10, Math.floor(i / 2) * 404 + 10); res(); }; im.src = window.__d7[tags[i]]; }); return cv.toDataURL('image/png'); })()"
  Save-DataUrlPng $sheet (Join-Path $shots 'd7-screens-colours.png')
  $one = @('friends-choosing', 'friends-in-session-not-driving', 'friends-driving', 'mydrive-session-not-driving', 'overlays', 'overlays-off', 'overlays-editing', 'replay-paused', 'replay-playing', 'replay-live', 'replay-photo-saved')
  Check 'D7: exactly one gold key on every screen state that has a next step (FRIENDS, MY DRIVE, OVERLAYS, REPLAY)' (@($one | Where-Object { @((CJ $_).gold).Count -ne 1 }).Count -eq 0) ((($one | ForEach-Object { "$_=$(@((CJ $_).gold) -join '+')" }) -join '; '))
  Check 'D7: never more than one gold key (a wait or a key that cannot be pressed has none)' (@($cj | Where-Object { @($_.gold).Count -gt 1 }).Count -eq 0)
  Check "D7: the gold key is what he wants next: DRIVE (FRIENDS and MY DRIVE, not in the car), NEXT DRIVER (in the car), START, DONE, PLAY / PAUSE, the apply key on OVERLAYS" ((@((CJ 'friends-in-session-not-driving').gold) -join ',') -eq 'DRIVE' -and (@((CJ 'friends-driving').gold) -join ',') -eq 'NEXT DRIVER' -and (@((CJ 'friends-choosing').gold) -join ',') -match 'START' -and (@((CJ 'friends-keyboard').gold) -join ',') -eq 'DONE' -and (@((CJ 'mydrive-session-not-driving').gold) -join ',') -eq 'DRIVE' -and (@((CJ 'replay-paused').gold) -join ',') -eq 'PLAY' -and (@((CJ 'replay-playing').gold) -join ',') -eq 'PAUSE' -and (@((CJ 'overlays').gold) -join ',') -match 'ON$')
  Check 'D7: GET OUT is red on FRIENDS and MY DRIVE (as on MAIN), and nothing else on these screens is red' ((@((CJ 'friends-in-session-not-driving').red) -join ',') -eq 'GET OUT' -and (@((CJ 'friends-driving').red) -join ',') -eq 'GET OUT' -and (@((CJ 'mydrive-session-not-driving').red) -join ',') -eq 'GET OUT' -and (@((CJ 'mydrive-driving-saved').red) -join ',') -eq 'GET OUT' -and @($cj | Where-Object { @($_.red).Count -gt 0 -and $_.tag -notmatch 'session|driving' }).Count -eq 0)
  Check 'D7: no green anywhere on these screens (green starts a session on MAIN only)' (@($cj | Where-Object { @($_.green).Count -gt 0 }).Count -eq 0) ((($cj | Where-Object { @($_.green).Count -gt 0 } | ForEach-Object { "$($_.tag): $(@($_.green) -join '+')" }) -join '; '))
  Check 'D7: amber is only a wait (OVERLAYS WAITING): no action key is amber (RESET CAR, SAVE, ALL OFF, SAVE AS are grey)' (@($cj | Where-Object { $_.tag -ne 'overlays-waiting' -and @($_.amber).Count -gt 0 }).Count -eq 0 -and (@((CJ 'overlays-waiting').amber) -join ',') -match 'WAITING') ((($cj | Where-Object { @($_.amber).Count -gt 0 } | ForEach-Object { "$($_.tag): $(@($_.amber) -join '+')" }) -join '; '))
  Check 'D7: EXIT is grey on every one of them' (@($cj | Where-Object { $_.exit -ne 'grey' }).Count -eq 0)
  $sv = Invoke-DeckJs $page "(() => { MyDrive.m = Object.assign({}, $mdJ, { session: true, driving: false, current: { carShort: 'CORVETTE GT3', trackShort: 'ROAD ATLANTA', layout: '', fav: true } }); MyDrive.regions = MyDrive.build(); const r = MyDrive.regions.find(x => x.act === 'mdstar'); return { t: r.text, st: r.style }; })()"
  Check "D7: a saved drive's star key is the chosen look (ink fill), an unsaved one grey ($($sv.t) / $($sv.st))" ($sv.st -eq 'sel' -and $sv.t -match 'SAVED')}
finally { Stop-DeckBrowser $b }
"$pass passed, $fail failed"
if ($fail -gt 0) { exit 1 }
