# Installs the Paddock add-on (the folder, the UUID and the profile names keep the old "rigintro" / "Rig..." names) into the
# Stream Deck app: the startup flag sequence across all 32 keys, the
# live friends mode screen (RigFriends profile, opened by the FRIENDS key on your own profile), the live
# overlays screen (RigOverlays profile, opened by the OVERLAYS key), the My Drive screen (RigMyDrive
# profile, opened by the MY DRIVE action - now the RACE SETUP screen), the REPLAY screen
# (RigReplay profile, opened by the REPLAY key on the MAIN page)
# the SOUND screen (RigSound), the AC screen (RigAC) and the RIG door key. W3-4: AI LEVEL is part of the AI RACE screen (RigMyDrive, the AI RACE key
# on MAIN); every key picture comes from deck\keyart.js and the deck's words from deck\layout.json, both packaged next to plugin.html.
# Builds the plugin folder (manifest, page, icons, and the bundled one-page RigIntro profile whose 32 keys
# are the animation tiles), copies it into Stream Deck's Plugins folder, and restarts Stream Deck so it
# loads. Refuses while you are driving. Re-run after editing plugin.html.
param([switch]$Stage)   # -Stage (W1-8): build the plugin folder in deck-intro\build and stop; irdash installs it (tools\addon-update.ps1). Without -Stage: the package route, for a brand-new PC.
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$uuid = 'com.peter.rigintro'
$ver = '1.17.14'   # bump on every change so Stream Deck treats a re-install as an update (1.17.14: W58 2026-12-05 - a SHARE HIGHLIGHTS key at 4,2 on the open race card (HIGHLIGHTS 2:46, MAKING, the reel's own share word), SHARE LAST RACE only for a race that ended near the sim's last close, the share messages are labels; 1.17.13: W54 2026-12-05 - FROM P<n> only when the field is over one car; 1.17.12: W51 2026-12-05 - REVIEW key 0 says FROM P20 when he started last, key 3 says OFFICIAL over SOF 1450 or AI RACE, the RACES open card says OFFICIAL / AI RACE / RACE;1.17.11: W49 2026-12-05 - the OFFICIAL key says NEW SEASON when irdash's /official/race says the season is over and no race of his is within the hour; 1.17.10: W47-B 2026-12-05 - in an official race (irdash's /guest official) the FRIENDS screen shows NOT IN AN OFFICIAL RACE over three rows with EXIT, sends no guest on or off and puts the word on the top screen; 1.17.9: W30-C part 2 2026-12-05 - TIRES and FAST REPAIR are live keys: lit green ON while the service is asked for (irdash's pit part), a bare dim key out of the car (a press says NOT IN THE CAR), the press shows at once and a refusal puts it back; 1.17.8: W35-C 2026-12-05 - a share word of its own per kind when irdash sends none (SHARING, WAITING, ON YOUTUBE, SHARE FAILED, SIGN IN), and a SIGN IN word is always a press; 1.17.7: W32-B 2026-12-05 - the RACES screen shows irdash's one share word (shareWord) on the race key, under the state line and on the TALK key: SHARING 42 %, WAITING · NO INTERNET, ON YOUTUBE · PRIVATE, SHARE FAILED · QUOTA, no words of its own; 1.17.6: W30-A 2026-12-05 - a dead VOL or SPOTTER key reads the sound state once more before it refuses (GAME · NOT RUNNING), the level is the count face, SOUND steps 5, AI RACE CARS has tabs SPORTS CUP GT3 GT4 GTP with his last car's class first and MORE, REPLAY out of a session opens RACES, steppers take a second tap after 0.25 s, BACK at 6,3, a dim key says why on the top screen, RECENT shows the layout, SHARE FAILED · word, FRIENDS MORE and a steady lit step; 1.17.5: W24-A 2026-12-04 - the TALK key follows irdash's starting / listening states with no timer of its own, keeps a busy state through three missed polls, TRY AGAIN for 8 s, CANCEL · 3 counts the window, VOL and SPOTTER ask for their level when they appear and drop a shown level or ON after a refusal; 1.17.4: W21-B 2026-12-04 - the TALK key reads STARTING for 0.5 s after a press, then LISTENING with the countdown from 10; 1.17.3: W17-A 2026-12-04 - the deck's words: AC ON takes the toggle look, no question mark or arrow on a key (DAMAGE OFF · NOT SET), SOUND says PADDOCK RESTARTING / OFFLINE like RACES and AC, the toasts are labels, the select keys read n PICKED / SHARE n / DELETE n / ALL SHARED, subs of three words at most; 1.17.2: W16-A 2026-12-04 - the TALK key reads CANCEL on amber while a plan waits, TRY AGAIN after a failure;1.17.1: lead 2026-12-04 - the TALK key's /api/voice poll carries X-Paddock, irdash's gate refused it 403 so the real deck never showed LISTENING; 1.17.0: W15-B 2026-12-04 - TALK is a live key: LISTENING with the seconds left in red, THINKING, KEY NEEDED amber, from irdash /api/voice, a press is irdash's talk toggle; RACES words are labels: TALK / SHARED and SHARE / TALK (were COMMENT. and SHARE COMMENTARY), MIC MUTED, FILMED; 1.16.0: W9-C 2026-12-04 - AI RACE's START reads AGAIN over the short track when HOME's AGAIN rule holds (irdash /mydrive again.ok), one press runs airace again; 1.15.0: W8-D 2026-12-04 - AI RACE's START takes him to the race car; while it runs START and MAIN's AI RACE key are grey with the step under them (OPENING, LOADING, TO THE RACE, IN THE CAR); a PRACTICE FIRST switch at 4,3 (off by default); DAMAGE says OFF ? when iRacing's switch could not be set; FAILED · PRACTICE when a skip stops; 1.14.0: D7 2026-12-04 - the colour rules on FRIENDS, MY DRIVE, OVERLAYS and REPLAY (one gold key each, GET OUT red, SAVE / ALL OFF grey, no green or amber action), the SHOW key's picture follows its words (a span's text is part of the look), the track name on one key (ROAD ATL, VIR), the OFFICIAL countdown with the number big and the unit small in HOME's form; 1.13.0: D6 2026-12-04 - REVIEW: SHOW carries the card key's number, key 0 the result (P11 over the places gained), the track over keys 1-3, key 4 the day; AI RACE's START gold and FAILED · SUMMARY for 6 s when the start backs out; WATCH grey; OFFICIAL from ten minutes before his race opens the series, in a Test Drive QUIT · 4:55 quits and opens it; SOUND's NIGHT over QUIET; 1.12.0: D5 2026-12-03 - the race countdown on the OFFICIAL key (an add-on key now: 14 MIN, then 4:55; a press still opens iRacing's Official page), AI RACE plain; RACES keys P8 over VIRGINIA · TUE; REVIEW names corners (LEFT HOOK), +0.374, a LAPS key, DRIVE keys stepping through the last ten drives, the REVIEW key shows the costliest corner after a race; EXIT grey, red only for SHUT DOWN, GET OUT, QUIT TO MENU and YES; gold only the screen's one primary key; SOUND says SPEAKERS or HEADSET, dead presets hidden; 1.11.0: D4 2026-12-03 - a REVIEW screen (RigReview) that drives the top screen's REVIEW page: the three cards with their time, SHOW, WATCH, PREV / NEXT CORNER; a RIG press with an amber or red dot runs the fix (FIXING...); RACES one key per race, SELECT to tick, SHARE LAST RACE; the AI RACE key shows RACE 14:00 within the hour of his race (DRIVE stays a key exe); PADDOCK RESTARTING / OFFLINE · PRESS HOME instead of DASH OFFLINE; 1.10.0: D3 2026-12-03 - the CONFIRM screen has no time limit, a red YES and a CANCEL, no sentences; VOL -, VOL + and SPOTTER are live add-on keys that show their level; the LEAVE page is QUIT; captions 16 px or more, toggles filled when ON, REPLAY step keys with their own pictures, the intro 3.5 s, lap times by Fmt; 1.9.7: D1 2026-12-02 - LOCK asks first like SHUT DOWN and SLEEP, EXIT at 7,3 on MORE and LEAVE too, SKIP back on MAIN, refusal words; 1.9.6: W5-5 heartbeat to irdash every 5 s while no key shows, so the add-on is found again after an irdash restart on a locked PC; 1.9.5.1: reinstall at Peter's request 2026-11-14 21:20, the add-on had gone silent while the PC was locked; 1.9.5: W3-4 one renderer from deck/keyart.js, EXIT at 7,3 everywhere, AI RACE folded with a RANGE key, RIG key, presses ignored 0.8 s after a page change; 1.9.4: W1-6 TALK OVER IT on the RACES screen - talking view with STOP, SHARE COMMENTARY; 1.9.3: W1-8 first install done by irdash itself, no Install click; 1.9.2: W1-5 RACES screen mirrors the library - picture cards, tick, share/delete selected with UNDO; 1.9.1: W0-5 one /deck/summary every 5 s while an opener key shows, instead of six routes every 2 s; 1.9: W0-1 deck safety - CONFIRM screen for SHUT DOWN / SLEEP, 2 s timeout on every request, DASHBOARD NOT ANSWERING for a hung irdash, grey opener keys, MY DRIVE never opens by itself, ARMED state keys gone; 1.6: REPLAY screen, name Paddock, garbled signs fixed; 1.6.1: PHOTO key dims when iRacing's screen capture is off; 1.7: ANALYSIS and SOUND screens, MY DRIVE became RACE SETUP, AI RACE tile gone; 1.7.1: ANALYSIS page row with more than 8 pages = 7 + a PAGES key and a page picker, CAREER and PRO named; 1.7.2: AU-1 words - key subtitles only where they add information, no emoji; 1.8: deck v3 - SMART key from /deck/state, ARMED 3-2-1 on QUIT/RESTART/SKIP, MY DRIVE START after a pick; 1.8.2: car/track picker - RECENT / CARS / TRACKS lists, one key per item, NO CHOICE opens it; 1.8.3: CAR TRACK key shows its own name, toggles ignore a doubled press, a screen says DASHBOARD NOT ANSWERING instead of freezing; 1.8.4: deck v2 - CAR TRACK picture at its new place 3,0; 1.8.5: AC screen (RigAC, the AC key on MORE); 1.8.6: AI LEVEL screen (RigAiLevel, the AI LEVEL key on MAIN))
$build = Join-Path $here "build\$uuid.sdPlugin"
$dest = Join-Path $env:APPDATA "Elgato\StreamDeck\Plugins\$uuid.sdPlugin"
$cli = Join-Path (Split-Path -Parent $here) 'irdeck-cli.exe'
if (-not $Stage -and (Test-Path $cli) -and ((& $cli state) -match 'telemetry=on')) { 'iRacing is in a session - run this when you are out of the car.'; exit 1 }
# the same busy rule the tests and the irdash deploy use (sim running, or a START key in the last 10 minutes): installing restarts Stream Deck
. (Join-Path (Split-Path -Parent $here) 'tests\guard.ps1')
$busy = if ($Stage) { $null } else { Get-RigBusy }   # -Stage only writes inside the repo, so it is safe while he races
if ($busy) { "Not now: $busy - run this when the rig is free."; exit 1 }

Add-Type -AssemblyName System.Drawing, System.IO.Compression, System.IO.Compression.FileSystem
if (Test-Path $build) { Remove-Item -LiteralPath $build -Recurse -Force }
New-Item -ItemType Directory -Force "$build\img" | Out-Null
Copy-Item (Join-Path $here 'plugin.html') "$build\plugin.html"
# W3-4: the one key drawing (deck\keyart.js) and the deck layout (deck\layout.json, as layout.js) sit next to the page, which loads both
$deckSrc = Join-Path (Split-Path -Parent $here) 'deck'
Copy-Item (Join-Path $deckSrc 'keyart.js') "$build\keyart.js"
[IO.File]::WriteAllText("$build\layout.js", ('window.DECK_LAYOUT = ' + [IO.File]::ReadAllText((Join-Path $deckSrc 'layout.json'), [Text.Encoding]::UTF8) + ';'), (New-Object Text.UTF8Encoding($false)))
# W0-2: the add-on's own secret, so irdash can tell it from any web page with an opaque origin ("null"). The value in force
# (dash\deck-secret.txt) is reused; the first time a new one goes to dash\deck-secret-new.txt and irdash takes it over when the
# installed add-on first sends it (so today's add-on keeps working until Peter clicks Install). Never in git (*.txt is ignored).
$dashDir = Join-Path (Split-Path -Parent $here) 'dash'
$secret = $null
foreach ($f in 'deck-secret.txt', 'deck-secret-new.txt') { $sp = Join-Path $dashDir $f; if (-not $secret -and (Test-Path $sp)) { $v = (Get-Content $sp -Raw).Trim(); if ($v -match '^[0-9a-f]{32}$') { $secret = $v } } }
if (-not $secret) {
  $rb = New-Object byte[] 16; $rng = New-Object Security.Cryptography.RNGCryptoServiceProvider; $rng.GetBytes($rb); $rng.Dispose()
  $secret = -join ($rb | ForEach-Object { $_.ToString('x2') })
}
if (-not (Test-Path (Join-Path $dashDir 'deck-secret.txt'))) { [IO.File]::WriteAllText((Join-Path $dashDir 'deck-secret-new.txt'), $secret) }
$ph = [IO.File]::ReadAllText("$build\plugin.html")
if ($ph -notmatch "const PADDOCK_SECRET = '[^']*';") { 'plugin.html has no PADDOCK_SECRET line - not installed'; exit 1 }
[IO.File]::WriteAllText("$build\plugin.html", ($ph -replace "const PADDOCK_SECRET = '[^']*';", "const PADDOCK_SECRET = '$secret';"), (New-Object Text.UTF8Encoding($false)))

# icons: a gold "4" on black (plugin list) and a plain black tile
function Icon($file, $size, $text) {
  $b = New-Object Drawing.Bitmap $size, $size; $g = [Drawing.Graphics]::FromImage($b)
  $g.SmoothingMode = 'AntiAlias'; $g.TextRenderingHint = 'AntiAliasGridFit'; $g.Clear([Drawing.Color]::Black)
  if ($text) {
    $f = New-Object Drawing.Font('Bahnschrift', [single]($size * 0.62), [Drawing.FontStyle]::Regular, [Drawing.GraphicsUnit]::Pixel)
    $sf = New-Object Drawing.StringFormat; $sf.Alignment = 'Center'; $sf.LineAlignment = 'Center'
    $g.DrawString($text, $f, (New-Object Drawing.SolidBrush ([Drawing.Color]::FromArgb(242, 194, 48))), (New-Object Drawing.RectangleF(0, 0, $size, $size)), $sf)
  }
  $b.Save($file, [Drawing.Imaging.ImageFormat]::Png); $g.Dispose(); $b.Dispose()
}
Icon "$build\img\plugin.png" 28 '4'; Icon "$build\img\plugin@2x.png" 56 '4'
Icon "$build\img\tile.png" 72 $null; Icon "$build\img\tile@2x.png" 144 $null

$manifest = [ordered]@{
  UUID = $uuid; SDKVersion = 2; Name = 'Paddock'; Author = 'Peter'; Version = $ver
  Description = 'Startup intro and the live deck screens: friends, overlays, race setup, replay, sound, AC, races, review.'; CodePath = 'plugin.html'
  Icon = 'img/plugin'; Category = 'Rig'; CategoryIcon = 'img/plugin'
  OS = @(@{ Platform = 'windows'; MinimumVersion = '10' }); Software = @{ MinimumVersion = '6.5' }
  Profiles = @(@{ Name = 'RigIntro'; DeviceType = 2; AutoInstall = $true; DontAutoSwitchWhenInstalled = $true },
               @{ Name = 'RigFriends'; DeviceType = 2; AutoInstall = $true; DontAutoSwitchWhenInstalled = $true },
               @{ Name = 'RigOverlays'; DeviceType = 2; AutoInstall = $true; DontAutoSwitchWhenInstalled = $true },
               @{ Name = 'RigMyDrive'; DeviceType = 2; AutoInstall = $true; DontAutoSwitchWhenInstalled = $true },
               @{ Name = 'RigReplay'; DeviceType = 2; AutoInstall = $true; DontAutoSwitchWhenInstalled = $true },
               @{ Name = 'RigSound'; DeviceType = 2; AutoInstall = $true; DontAutoSwitchWhenInstalled = $true },
               @{ Name = 'RigAC'; DeviceType = 2; AutoInstall = $true; DontAutoSwitchWhenInstalled = $true },
               @{ Name = 'RigRaces'; DeviceType = 2; AutoInstall = $true; DontAutoSwitchWhenInstalled = $true },
               @{ Name = 'RigReview'; DeviceType = 2; AutoInstall = $true; DontAutoSwitchWhenInstalled = $true },
               @{ Name = 'RigConfirm'; DeviceType = 2; AutoInstall = $true; DontAutoSwitchWhenInstalled = $true })
  Actions = @(@{ UUID = "$uuid.tile"; Name = 'Tile'; Icon = 'img/tile'; Tooltip = 'Part of the intro, friends, overlays, race setup, replay, sound or AC screen'
                 States = @(@{ Image = 'img/tile'; ShowTitle = $false }); VisibleInActionsList = $false; SupportedInMultiActions = $false; Controllers = @('Keypad') },
              @{ UUID = "$uuid.friends"; Name = 'Friends mode'; Icon = 'img/plugin'; Tooltip = 'Opens the friends mode screen'
                 States = @(@{ Image = 'img/tile'; ShowTitle = $false }); VisibleInActionsList = $true; SupportedInMultiActions = $false; Controllers = @('Keypad') },
              @{ UUID = "$uuid.doctor"; Name = 'Rig Doctor'; Icon = 'img/plugin'; Tooltip = 'Checks the whole rig and shows what to fix on the top screen'
                 States = @(@{ Image = 'img/tile'; ShowTitle = $false }); VisibleInActionsList = $true; SupportedInMultiActions = $false; Controllers = @('Keypad') },
              @{ UUID = "$uuid.overlays"; Name = 'Overlays'; Icon = 'img/plugin'; Tooltip = 'Opens the overlays screen: which overlays are on, presets, delta bar, Rig Doctor'
                 States = @(@{ Image = 'img/tile'; ShowTitle = $false }); VisibleInActionsList = $true; SupportedInMultiActions = $false; Controllers = @('Keypad') },
              @{ UUID = "$uuid.mydrive"; Name = 'My Drive'; Icon = 'img/plugin'; Tooltip = 'Opens the My Drive (race setup) screen: last drive, usual, surprise, favourites, same car or track, search, START'
                 States = @(@{ Image = 'img/tile'; ShowTitle = $false }); VisibleInActionsList = $true; SupportedInMultiActions = $false; Controllers = @('Keypad') },
              @{ UUID = "$uuid.replay"; Name = 'Replay'; Icon = 'img/plugin'; Tooltip = 'Opens the Replay screen: timeline, play / pause, laps, incidents, cars, cameras, photo'
                 States = @(@{ Image = 'img/tile'; ShowTitle = $false }); VisibleInActionsList = $true; SupportedInMultiActions = $false; Controllers = @('Keypad') },
              @{ UUID = "$uuid.sound"; Name = 'Sound'; Icon = 'img/plugin'; Tooltip = 'Opens the Sound screen: game, spotter, music, speakers and ButtKicker levels, mute, presets'
                 States = @(@{ Image = 'img/tile'; ShowTitle = $false }); VisibleInActionsList = $true; SupportedInMultiActions = $false; Controllers = @('Keypad') },
              @{ UUID = "$uuid.ac"; Name = 'AC'; Icon = 'img/plugin'; Tooltip = 'Opens the AC screen: power, temperature, mode, fan, presets and auto-cool for the rig room AC'
                 States = @(@{ Image = 'img/tile'; ShowTitle = $false }); VisibleInActionsList = $true; SupportedInMultiActions = $false; Controllers = @('Keypad') },
              @{ UUID = "$uuid.races"; Name = 'Races'; Icon = 'img/plugin'; Tooltip = 'Opens the Races screen: every whole-race video, watch, YouTube, keep, delete'
                 States = @(@{ Image = 'img/tile'; ShowTitle = $false }); VisibleInActionsList = $true; SupportedInMultiActions = $false; Controllers = @('Keypad') },
              @{ UUID = "$uuid.review"; Name = 'Review'; Icon = 'img/plugin'; Tooltip = 'Opens the REVIEW page on the top screen and the Review screen on the deck: the three corners with their time, SHOW, WATCH, PREV / NEXT CORNER'
                 States = @(@{ Image = 'img/tile'; ShowTitle = $false }); VisibleInActionsList = $true; SupportedInMultiActions = $false; Controllers = @('Keypad') },
              @{ UUID = "$uuid.ailevel"; Name = 'AI Level (old key)'; Icon = 'img/plugin'; Tooltip = 'The old AI LEVEL key: opens the AI RACE screen. Kept hidden for one release so a deck not rebuilt yet has no dead key'
                 States = @(@{ Image = 'img/tile'; ShowTitle = $false }); VisibleInActionsList = $false; SupportedInMultiActions = $false; Controllers = @('Keypad') },
              @{ UUID = "$uuid.rig"; Name = 'Rig'; Icon = 'img/plugin'; Tooltip = 'Opens the RIG page on the top screen; the dot is the last rig check'
                 States = @(@{ Image = 'img/tile'; ShowTitle = $false }); VisibleInActionsList = $true; SupportedInMultiActions = $false; Controllers = @('Keypad') },
              @{ UUID = "$uuid.official"; Name = 'Official'; Icon = 'img/plugin'; Tooltip = 'Opens iRacing''s Official page; within the hour of your race the key counts down to it (D5)'
                 States = @(@{ Image = 'img/tile'; ShowTitle = $false }); VisibleInActionsList = $true; SupportedInMultiActions = $false; Controllers = @('Keypad') },
              @{ UUID = "$uuid.confirm"; Name = 'Confirm'; Icon = 'img/plugin'; Tooltip = 'SHUT DOWN, SLEEP or LOCK (the key settings say which): opens a screen with a red YES and a CANCEL; no time limit'
                 States = @(@{ Image = 'img/tile'; ShowTitle = $false }); VisibleInActionsList = $true; SupportedInMultiActions = $false; Controllers = @('Keypad') },
              @{ UUID = "$uuid.live"; Name = 'Live key'; Icon = 'img/plugin'; Tooltip = 'VOL -, VOL + or SPOTTER (the key settings say which): the key shows the level and sends the press to the dashboard'
                 States = @(@{ Image = 'img/tile'; ShowTitle = $false }); VisibleInActionsList = $true; SupportedInMultiActions = $false; Controllers = @('Keypad') })
}
($manifest | ConvertTo-Json -Depth 8) | Set-Content -LiteralPath "$build\manifest.json" -Encoding UTF8

# bundled profiles: one page each, 8 x 4 tiles. The tiles say which profile they belong to (settings.p).
$enc = New-Object Text.UTF8Encoding($false)
function Build-Profile($name, $p) {
  $stage = Join-Path $here "build\profile-$name"
  if (Test-Path $stage) { Remove-Item -LiteralPath $stage -Recurse -Force }
  $prof = ([guid]::NewGuid().ToString()).ToUpper(); $def = [guid]::NewGuid().ToString(); $page = [guid]::NewGuid().ToString()
  $pdir = Join-Path $stage "Profiles\$prof.sdProfile"
  New-Item -ItemType Directory -Force "$pdir\Images", "$pdir\Profiles\$($def.ToUpper())\Images", "$pdir\Profiles\$($page.ToUpper())\Images" | Out-Null
  [IO.File]::WriteAllText("$pdir\manifest.json", (@{ Device = @{ Model = '20GAT9902'; UUID = ([guid]::NewGuid().ToString()) }; Name = $name; Version = '3.0'
    Pages = [ordered]@{ Current = $page; Default = $def; Pages = @($page) } } | ConvertTo-Json -Depth 6 -Compress), $enc)
  [IO.File]::WriteAllText("$pdir\Profiles\$($def.ToUpper())\manifest.json", '{"Controllers":[{"Actions":{},"Type":"Keypad"}],"Icon":"","Name":""}', $enc)
  $acts = [ordered]@{}
  for ($r = 0; $r -lt 4; $r++) { for ($c = 0; $c -lt 8; $c++) {
    $acts["$c,$r"] = [ordered]@{ ActionID = [guid]::NewGuid().ToString(); LinkedTitle = $true; Name = 'Tile'
      Plugin = @{ Name = 'Paddock'; UUID = $uuid; Version = $ver }; Resources = $null; Settings = @{ p = $p }; State = 0
      States = @(@{ FontFamily = ''; FontSize = 12; FontStyle = ''; FontUnderline = $false; OutlineThickness = 2; ShowTitle = $false; TitleAlignment = 'bottom'; TitleColor = '#ffffff' })
      UUID = "$uuid.tile" } } }
  [IO.File]::WriteAllText("$pdir\Profiles\$($page.ToUpper())\manifest.json", (@{ Controllers = @(@{ Actions = $acts; Type = 'Keypad' }); Icon = ''; Name = '' } | ConvertTo-Json -Depth 10 -Compress), $enc)
  [IO.File]::WriteAllText("$stage\package.json", '{"AppVersion":"7.6.0.23012","DeviceModel":"20GAT9902","DeviceSettings":null,"FormatVersion":1,"OSType":"Windows","OSVersion":"10.0.26200","RequiredPlugins":["com.peter.rigintro"]}', $enc)
  [IO.Compression.ZipFile]::CreateFromDirectory($stage, "$build\$name.streamDeckProfile")
  Remove-Item -LiteralPath $stage -Recurse -Force
}
Build-Profile 'RigIntro' 'intro'
Build-Profile 'RigFriends' 'friends'
Build-Profile 'RigOverlays' 'overlays'
Build-Profile 'RigMyDrive' 'mydrive'
Build-Profile 'RigReplay' 'replay'
Build-Profile 'RigSound' 'sound'
Build-Profile 'RigAC' 'ac'
Build-Profile 'RigRaces' 'races'
Build-Profile 'RigReview' 'review'
Build-Profile 'RigConfirm' 'confirm'

if ($Stage) { "staged $build (version $ver) - tools\addon-update.ps1 installs it"; exit 0 }
# Package it the way Elgato distributes add-ons. Opening the package makes Stream Deck install it properly,
# including the bundled RigIntro profile (a hand-copied plugin folder never gets its profile).
# Stream Deck asks once: click Install.
$pkg = Join-Path $here "build\$uuid.streamDeckPlugin"
if (Test-Path $pkg) { Remove-Item -LiteralPath $pkg -Force }
[IO.Compression.ZipFile]::CreateFromDirectory($build, $pkg, [IO.Compression.CompressionLevel]::Optimal, $true)
# Stream Deck installs (or updates, when $ver is higher) after one Install click.
# Opened through Explorer so the Stream Deck app (not a program started from the Claude app) does the install.
Start-Process explorer.exe -ArgumentList "`"$pkg`""
"opened $pkg - Stream Deck asks to install it: click Install"
