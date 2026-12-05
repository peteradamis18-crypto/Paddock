# dead-code-test.ps1 - offline (W0-4 "Delete the dead"): the files, routes and test entries that were deleted stay deleted,
# and nothing still points at them. Reads files only; touches no app.
#   powershell -ExecutionPolicy Bypass -File tests\dead-code-test.ps1
. (Join-Path $PSScriptRoot 'guard.ps1')
Assert-RigFree
$root = Split-Path -Parent $PSScriptRoot
$pass = 0; $fail = 0
function Check($what, $ok, $detail = '') { if ($ok) { $script:pass++; "  ok    $what" } else { $script:fail++; "  FAIL  $what"; if ($detail) { "        $detail" } } }

'1. deleted files are gone'
$gone = @(
  'dash\www\index.html', 'dash\www\core.js', 'dash\www\ui.js', 'dash\www\map.js', 'dash\www\demo.js', 'dash\www\style.css',
  'dash\www\v2\preview.png', 'dash\www\v2\official.js', 'dash\www\v2\official.css', 'dash\www\v2\idle.js', 'dash\www\v2\cars.js',
  'dash\www\v2\debrief.js', 'dash\www\v2\debrief.css', 'dash\www\v2\sr-demo.json', 'dash\www\v2\tv.js', 'dash\www\v2\tv.css',
  'dash\src\tv.cs', 'tests\actions-test.ps1', 'tests\bench-test.ps1', 'tests\tv-test.ps1', 'tests\tv-live-race-test.ps1',
  # W2-2: the race screen (race.html, app\pages\race.js) replaced Drive v1, the old in-car grid and its SoF header
  'dash\www\v2\drive.js', 'dash\www\v2\drive.css', 'dash\www\v2\race.js', 'tests\drive-v1-test.ps1',
  # W3-1: RACES is a page of the shell (app\pages\races.js + races.css)
  'dash\www\v2\races.html', 'dash\www\v2\races.js', 'dash\www\v2\races.css',
  # W4-5: REVIEW > MORE DATA keeps the DRIVER / BRAKING / SPLITS / RACE tabs only; PRO, CAREER, VIDEO and the Vault detail view are gone
  'dash\www\v2\workbench-pro.js', 'dash\www\v2\workbench-pro.css', 'dash\www\v2\workbench-career.js', 'dash\www\v2\workbench-video.js',
  'dash\www\v2\vault.html', 'dash\www\v2\vault.js', 'dash\www\v2\vault.css', 'dash\www\v2\vaultlive.js', 'tests\video-page-test.ps1',
  # D2 (2026-12-03, audit item 17): the old HOME (v2\index.html, its ?demo=1 race, every file only it loaded), Sessions, Session Review and the Coach
  'dash\www\v2\index.html', 'dash\www\v2\sessions.html', 'dash\www\v2\sessionreview.html', 'dash\www\v2\coach.html', 'dash\www\v2\theme.css',
  'dash\www\v2\style.css', 'dash\www\v2\intro.css', 'dash\www\v2\debrief-v4.css', 'dash\www\v2\rig.css', 'dash\www\v2\data.css', 'dash\www\v2\mydrive.css',
  'dash\www\v2\home.css', 'dash\www\v2\keymsg.css', 'dash\www\v2\sessions.css', 'dash\www\v2\bench.css', 'dash\www\v2\sessionreview.css', 'dash\www\v2\coach.css',
  'dash\www\v2\demo.js', 'dash\www\v2\ui.js', 'dash\www\v2\home.js', 'dash\www\v2\debrief-v4.js', 'dash\www\v2\rig.js', 'dash\www\v2\pagehost.js', 'dash\www\v2\nav.js',
  'dash\www\v2\brief.js', 'dash\www\v2\flaglow.js', 'dash\www\v2\perflive.js', 'dash\www\v2\mydrive.js', 'dash\www\v2\intro.js', 'dash\www\v2\keymsg.js',
  'dash\www\v2\sessions.js', 'dash\www\v2\bench.js', 'dash\www\v2\sessionreview.js', 'dash\www\v2\coach.js',
  'tests\home-v3-test.ps1', 'tests\pagehost-test.ps1', 'tests\pagehost-harness.html', 'tests\dash-perf-test.ps1')
foreach ($g in $gone) { Check "$g does not exist" (-not (Test-Path (Join-Path $root $g))) }

'2. no page under dash\www points at a missing file or a deleted one'
$deletedNames = @('official.js', 'official.css', 'idle.js', 'cars.js', 'debrief.js', 'debrief.css', 'tv.js', 'tv.css', 'sr-demo.json', 'preview.png', 'drive.js', 'drive.css', 'workbench-pro.js', 'workbench-pro.css', 'workbench-career.js', 'workbench-video.js', 'vault.html', 'vault.js', 'vault.css', 'vaultlive.js')
$bad = @(); $n = 0
foreach ($h in Get-ChildItem (Join-Path $root 'dash\www') -Recurse -Include *.html) {
  $text = Get-Content -LiteralPath $h.FullName -Raw
  foreach ($m in [regex]::Matches($text, '(?:src|href)="([^"#?]+\.(?:js|css|png|json))(?:\?[^"]*)?"')) {
    $ref = $m.Groups[1].Value
    if ($ref -match '^(https?:|//|data:|/)' -or (Split-Path -Leaf $h.DirectoryName) -eq 'phone') { continue }   # the phone page's icon is served by irdash itself
    $n++
    $leaf = Split-Path -Leaf $ref
    if ($deletedNames -contains $leaf -and -not (Test-Path (Join-Path $h.DirectoryName $ref))) { $bad += "$($h.Name) -> $ref (deleted)" }
    elseif (-not (Test-Path (Join-Path $h.DirectoryName $ref))) { $bad += "$($h.Name) -> $ref (missing)" }
  }
}
Check "$n script/style/picture tags in html all point at files that exist" ($bad.Count -eq 0) ($bad -join '; ')
$idx = ''   # D2: v2\index.html is deleted (the checks that read it went with it; section 6 holds the line)
$wwwJs = (Get-ChildItem (Join-Path $root 'dash\www') -Recurse -Include *.js | Get-Content -Raw) -join "`n"
Check 'no page script calls Drive v1, the old grid or the SoF header (W2-2)' ($wwwJs -notmatch '\bDrive\.(tick|onFrame|frame|shown|showRec)' -and $wwwJs -notmatch 'RaceExtras' -and $wwwJs -notmatch "\`$\('(sofBox|standings|rpmbar|dRows)'\)")
Check 'no page script calls the deleted debrief, tv or idle objects' ($wwwJs -notmatch 'Debrief\.(frame|show|hide)' -and $wwwJs -notmatch 'Tv\.(frame|on|poll)\b' -and $wwwJs -notmatch 'linkDebrief')
$delRx = '(workbench-(pro|career|video)|vaultlive|vault)\.(html|js|css)'
$hits = @(); foreach ($h in Get-ChildItem (Join-Path $root 'dash\www') -Recurse -Include *.js,*.html,*.css) { $tx = Get-Content -LiteralPath $h.FullName -Raw; foreach ($m in [regex]::Matches($tx, $delRx)) { $pre = $tx.Substring([Math]::Max(0, $m.Index - 1), 1); if ($pre -notmatch '[A-Za-z0-9_-]') { $hits += $h.Name + ': ' + $m.Value } } }
Check 'no .js, .html or .css under dash\www names a deleted workbench / Vault detail file (W4-5)' ($hits.Count -eq 0) (($hits | Select-Object -Unique) -join '; ')
Check 'no page script loads or calls the deleted workbench / Vault detail files (W4-5)' ($wwwJs -notmatch 'workbench-(pro|career|video)\.js' -and $idx -notmatch 'vaultlive\.js' -and (Get-Content (Join-Path $root 'dash\www\v2\workbench.html') -Raw) -notmatch 'workbench-(pro|career|video)')

'2b. the shell (W3-1) loads only its own files'
$app = Get-Content (Join-Path $root 'dash\www\app\index.html') -Raw
$tags = @([regex]::Matches($app, '(?:src|href)="([^"#?]+\.(?:js|css))"') | ForEach-Object { $_.Groups[1].Value })
Check "app\index.html loads design.css, shell.css, lib\data.js, lib\format.js, shell.js and nothing from v2 ($($tags -join ', '))" (($tags -join ',') -eq 'design.css,shell.css,lib/data.js,lib/format.js,shell.js')
$shell = Get-Content (Join-Path $root 'dash\www\app\shell.js') -Raw
Check 'shell.js has no setInterval (one-shot timers only)' ($shell -notmatch 'setInterval')
Check 'no app page loads pagehost.js, nav.js, ui.js, core.js or intro.js' (-not ((Get-ChildItem (Join-Path $root 'dash\www\app') -Recurse -Include *.js, *.html | Get-Content -Raw) -join ' ' -match '(src="|from ''|import\('')[^"'']*\b(pagehost|nav|ui|core|intro)\.js'))

'3. dash\src has none of the deleted routes'
$src = (Get-ChildItem (Join-Path $root 'dash\src') -Filter *.cs | ForEach-Object { Get-Content -LiteralPath $_.FullName -Raw }) -join "`n"
$routes = @('"/timings"', '/api/delta/preview', '"/cars/status"', '/corners/detect', '/corners/audit', '"/tv"', '"/tv/data"',
            '"/analysis/gain"', '"/field/status"', 'path.StartsWith("/maps/"', 'TvView', 'Tv.Start', 'Tv.Json')
foreach ($r in $routes) { Check "no .cs under dash\src contains $r" (-not $src.Contains($r)) }
# W49 (findings-pass-39 item 1): /official/import was deleted as dead (no caller); it is back as HOME's LOAD and the Doctor's SCHEDULE OLD fix
# W3-3 (PLAN 10 item 6): the real-world calendar is not fetched or served any more; realworld.cs itself goes in wave 6
$irSrc = Get-Content -LiteralPath (Join-Path $root 'dash\src\irdash.cs') -Raw
Check 'irdash.cs no longer routes /realworld or starts RealWorld (W3-3)' (-not $irSrc.Contains('path == "/realworld"') -and -not $irSrc.Contains('RealWorld.Init(') -and -not $irSrc.Contains('RealWorld.Route('))
$appJs = (Get-ChildItem (Join-Path $root 'dash\www\app') -Recurse -Include *.js | Get-Content -Raw) -join "`n"
Check 'no page under dash\www\app asks for /realworld' ($appJs -notmatch '/realworld')
Check 'the corner list route itself (/corners) is still there' ($src.Contains('path == "/corners"'))

'4. the build and the test list only name files that exist'
$bp = Get-Content (Join-Path $root 'dash\build.ps1') -Raw
$miss = @(); foreach ($m in [regex]::Matches($bp, '\$d\\src\\([A-Za-z0-9_]+\.cs)')) { if (-not (Test-Path (Join-Path $root ('dash\src\' + $m.Groups[1].Value)))) { $miss += $m.Groups[1].Value } }
Check 'dash\build.ps1 lists no .cs file that is missing' ($miss.Count -eq 0) ($miss -join ', ')
Check 'dash\build.ps1 does not list tv.cs' ($bp -notmatch 'tv\.cs')
$ra = Get-Content (Join-Path $root 'tests\run-all.ps1') -Raw
$missT = @(); foreach ($m in [regex]::Matches($ra, "f = '([^']+\.ps1)'")) { if (-not (Test-Path (Join-Path $root ('tests\' + $m.Groups[1].Value)))) { $missT += $m.Groups[1].Value } }
Check 'tests\run-all.ps1 lists no test that is missing' ($missT.Count -eq 0) ($missT -join ', ')
$unlisted = @(); foreach ($m in [regex]::Matches($ra, "f = '([^']+\.ps1)'")) { }
Check 'run-all.ps1 does not list the deleted tests' ($ra -notmatch "f = '(actions|bench|tv|tv-live-race)-test.ps1'")

'5. the old deck analysis feed is gone (W4-8)'
Check 'dash\src\deckfeed.cs is deleted and dash\build.ps1 does not list it' (-not (Test-Path (Join-Path $root 'dash\src\deckfeed.cs')) -and $bp -notmatch 'deckfeed')
# words that would bring the feed back: its file, its route, its part, its commands, its class. Searched in code, www, tests and the living docs
# (older audit and card files under docs\ are records of what was; this test and the W4-8 card / STATUS are the only places that may say the words)
$feedRx = 'deckfeed\.cs|workbench/state|deckWorkbench|wbkeep|wbcosworth|DeckFeed\.'
$feedFiles = @()
foreach ($d in 'dash\src', 'dash\www', 'tests') { $feedFiles += Get-ChildItem (Join-Path $root $d) -Recurse -File -Include *.cs, *.js, *.ps1, *.html, *.css, *.json -ErrorAction SilentlyContinue | Where-Object { $_.FullName -notmatch '\\(shots|fixtures|bin)\\' -and $_.Name -ne 'dead-code-test.ps1' } }
foreach ($f in 'docs\ARCHITECTURE.md', 'docs\OPERATIONS.md', 'docs\USER-GUIDE.md', 'docs\rework\evidence\15-wave4-facts.md', 'deck-intro\plugin.html', 'build-deck.ps1') { $feedFiles += Get-Item (Join-Path $root $f) }
$feedHits = @(); foreach ($f in $feedFiles) { if ([IO.File]::ReadAllText($f.FullName) -match $feedRx) { $feedHits += $f.Name } }
Check "no code, www, test or living doc names the old feed ($($feedFiles.Count) files read)" ($feedHits.Count -eq 0) ($feedHits -join ', ')
$irSrc2 = Get-Content -LiteralPath (Join-Path $root 'dash\src\irdash.cs') -Raw
$sbSrc = Get-Content -LiteralPath (Join-Path $root 'dash\src\statebuilder.cs') -Raw
Check 'irdash still serves the deck command for the page: the state part "workbench", GET /workbench/cmd, and /api/do wb-* through Workbench' ($irSrc2.Contains('StateBuilder.Add("workbench"') -and $irSrc2.Contains('path == "/workbench/cmd"') -and $irSrc2.Contains('Workbench.Handles(dc) ? Workbench.Do(dc, da)'))
Check '/workbench/cmd no longer takes a report from the page (it only answers with the last command)' (-not ($irSrc2 -match 'path == "/workbench/cmd"\) \{[^\r\n]*ParseQuery'))
Check 'the deck summary has no workbench name (the add-on has none to read)' ($sbSrc -notmatch 'new\[\] \{ "workbench"')


'6. the old HOME, Sessions, Session Review and the Coach stay deleted (D2, audit item 17)'
$d2Rx = '(?<![\w-])(index\.html|sessions\.(html|js|css)|sessionreview\.(html|js|css)|coach\.(html|js|css)|theme\.css|style\.css|intro\.(js|css)|debrief-v4\.(js|css)|(?<!pages/)rig\.(js|css)|data\.css|mydrive\.(js|css)|(?<!pages/)home\.(js|css)|keymsg\.(js|css)|bench\.(js|css)|demo\.js|ui\.js|pagehost\.js|nav\.js|brief\.js|flaglow\.js|perflive\.js)\b'
$d2Hits = @()
foreach ($h in Get-ChildItem (Join-Path $root 'dash\www\v2') -File -Include *.html, *.js -Recurse) {
  $tx = [regex]::Replace([IO.File]::ReadAllText($h.FullName), '(?s)/\*.*?\*/|<!--.*?-->|(?m)//[^\r\n]*$', '')   # code, not the comments that say where something came from
  foreach ($m in [regex]::Matches($tx, '(?:src|href)\s*=\s*["'']([^"'']+)|location\.href\s*=\s*''([^'']+)|\.src\s*=\s*''([^'']+)')) { $u = ($m.Groups[1].Value + $m.Groups[2].Value + $m.Groups[3].Value); if ($u -match $d2Rx -and $u -notmatch '^\.\./app/') { $d2Hits += $h.Name + ': ' + $u } }
}
Check "no live v2 page loads or opens a deleted file (D2)" ($d2Hits.Count -eq 0) ($d2Hits -join '; ')
$v2Html = @(Get-ChildItem (Join-Path $root 'dash\www\v2') -Filter *.html | ForEach-Object { $_.Name } | Sort-Object)
Check "the v2 pages left are the live frames only: $($v2Html -join ', ')" (($v2Html -join ',') -eq 'guest.html,perf.html,player.html,race.html,rawdata.html,workbench.html')
$perfJs = [IO.File]::ReadAllText((Join-Path $root 'dash\www\v2\perf.js')); $perfHtml = [IO.File]::ReadAllText((Join-Path $root 'dash\www\v2\perf.html'))
Check 'RIG > MORE has no SESSIONS button into the old library (perf.html sessBtn, perf.js sessions.html)' ($perfHtml -notmatch 'sessBtn' -and $perfJs -notmatch 'sessions\.html|sessBtn')
$irD2 = [IO.File]::ReadAllText((Join-Path $root 'dash\src\irdash.cs'))
Check 'irdash has no ?demo= route and no "Open demo" tray item; every page= under v2 opens the shell' (-not $irD2.Contains('"?demo=') -and -not $irD2.Contains('Open demo') -and $irD2.Contains('v.StartsWith("v2", StringComparison.OrdinalIgnoreCase)) ? "app/"'))
$ra6 = Get-Content (Join-Path $root 'tests\run-all.ps1') -Raw
Check 'run-all.ps1 does not list the deleted tests (home-v3, pagehost, dash-perf)' ($ra6 -notmatch "f = '(home-v3|pagehost|dash-perf)-test\.ps1'")

"$pass passed, $fail failed"
if ($fail -gt 0) { exit 1 }
