# deck-render-test.ps1 (W3-4): ONE renderer for every key picture. OFFLINE: headless Chrome only; writes deck\keys\, deck\preview-*.png
# (both made again by every build) and pictures in tests\shots\rework.
#   1. tools\deck-render.ps1 makes one 144 px PNG per key of deck\layout.json (MAIN, MORE, QUIT) and the three preview sheets
#   2. the colour says the job: a gold key is gold, a grey key grey, a red key red, a green key green, a plain key black (pixels sampled)
#   3. every label is 26 px or more on the 144 px picture (30 on one line, 2 x 26 on two) and fits the key; every glyph is 50 % of the key or more
#   4. the add-on draws with the same function: its EXIT key on the RACES screen is byte-equal to render.html's EXIT, and an opener key
#      (FRIENDS) the add-on paints is byte-equal to the picture build-deck.ps1 packs for that key
#   5. D6: the gold and green fills counted per page (MAIN: DRIVE gold, green only AI RACE / OFFICIAL / FRIENDS / RACE; MORE, QUIT none; LOCK
#      grey) and per add-on screen (AI RACE: START the one gold; REVIEW: SHOW; no green on AI RACE, REVIEW, SOUND; WATCH grey)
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
# D5 (findings-pass-3 item 10): EXIT is grey (--raise, ink icon and word) on MORE, QUIT and every add-on screen; red is only for what ends something
$ex1 = Px 'MORE' '7,3'; $ex2 = Px 'QUIT' '7,3'; $exA = $null
$e96 = Join-Path $deck 'keys\exit-96.png'; if (Test-Path $e96) { $bm = New-Object Drawing.Bitmap $e96; $exA = $bm.GetPixel(10, 10); $bm.Dispose() }
Check "EXIT is grey ($(Tok 'grey')) on MORE (rgb $($ex1.R),$($ex1.G),$($ex1.B)), QUIT (rgb $($ex2.R),$($ex2.G),$($ex2.B)) and the add-on screens (exit-96.png, rgb $($exA.R),$($exA.G),$($exA.B)), not red" ((Near $ex1 (Tok 'grey')) -and (Near $ex2 (Tok 'grey')) -and $exA -and (Near $exA (Tok 'grey')))
$redHex = Tok 'red'; $redKeys = @(); foreach ($p in $L.pageOrder) { foreach ($k in $L.pages.$p) { if (Near (Px $p "$($k.c),$($k.r)") $redHex) { $redKeys += (@($k.label) -join ' ') } } }
$redKeys = @($redKeys | Sort-Object -Unique)
Check "the red keys on the pictures are only SHUT DOWN, GET OUT, QUIT TO MENU ($($redKeys -join ', ')); YES is the add-on's" ($redKeys.Count -eq 3 -and @($redKeys | Where-Object { @('SHUT DOWN', 'GET OUT', 'QUIT TO MENU') -notcontains $_ }).Count -eq 0) ($redKeys -join ', ')
# D6 (findings-pass-4 item 7): the fills counted per page from the pictures. Gold: MAIN's DRIVE only. Green: only the keys that start a
# session (MAIN's AI RACE, OFFICIAL, FRIENDS, RACE). MORE and QUIT have neither; LOCK is grey.
$fillCount = @{}
foreach ($p in $L.pageOrder) {
  $g = @(); $gr = @()
  foreach ($k in $L.pages.$p) { $c = Px $p "$($k.c),$($k.r)"; $nm = (@($k.label) -join ' '); if (Near $c (Tok 'gold')) { $g += $nm }; if (Near $c (Tok 'green')) { $gr += $nm } }
  $fillCount[$p] = @{ gold = @($g); green = @($gr) }
  "        $p fills: gold $($g.Count) ($($g -join ', ')), green $($gr.Count) ($($gr -join ', '))"
}
Check "MAIN: one gold fill (DRIVE) and green only on the keys that start a session ($(@($fillCount.MAIN.green | Sort-Object) -join ', '))" ((@($fillCount.MAIN.gold) -join ',') -eq 'DRIVE' -and (@($fillCount.MAIN.green | Sort-Object) -join ',') -eq 'AI RACE,FRIENDS,OFFICIAL,RACE')
Check 'MORE and QUIT: no gold and no green fill at all' (@($fillCount.MORE.gold + $fillCount.MORE.green + $fillCount.QUIT.gold + $fillCount.QUIT.green).Count -eq 0)
$lock = Px 'MORE' '3,3'
Check "LOCK (MORE 3,3) is grey since D6, not amber (rgb $($lock.R),$($lock.G),$($lock.B))" (Near $lock (Tok 'grey'))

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
  Check "D5: the add-on's only red key is the CONFIRM screen's YES; its EXIT region is grey ($($stops.Count) red: $($stops -join ' | '))" ($stops.Count -eq 1 -and $stops[0] -match "'YES'" -and $plS -match "act: 'exit', arg: null, style: 'grey', wrap: 0, key: KEYART\.EXIT")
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
  Check 'RACES: a race''s WATCH is grey (SHARE is its gold); no add-on WATCH key is green' ($plS -match "'WATCH', 'ON MIDDLE SCREEN', 'racewatch', race\.id, 'grey'" -and $plS -notmatch "'watch', cur\.n, 'go'")
}
finally { Stop-DeckBrowser $b }
"$pass passed, $fail failed"
if ($fail -gt 0) { exit 1 }
