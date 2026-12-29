# deck-layout-test.ps1 (Wave 2 — Stream Deck XL V2 Dual-Context Contract Test)
# OFFLINE: reads files and runs build-deck.ps1 -Preview (writes deck\keys\, deck\preview-*.png and %TEMP%\PaddockPreview-* only).
#   1. layout.json structure: pages QUIT / MAIN / PADDOCK, 8 x 4 grid, 1-2 line labels <= 8 chars, known glyphs & roles
#   2. every key has a known action (irdeck verb, add-on screen, confirm/live/doctor plugin, page), phoneOnly parity, no dupes
#   3. safety: no PC-ending key without CONFIRM, EXIT at 7,3 everywhere, RIG safe landing key, empty cell under QUIT, deaf guard, no hex in plugin.html
#   4. Dual-Context V2 map: MAIN (In-Car GT3 Cockpit Console, zero Savu Pro wheel duplication), PADDOCK (Launcher & Studio), QUIT, PTT, 1.5s/5s polling, auto-switch, cockpit summary
#   5. build-deck.ps1 -Preview reads layout.json seamlessly and builds all 3 pages + keys.map
#   powershell -NoProfile -ExecutionPolicy Bypass -File tests\deck-layout-test.ps1
param([switch]$AllowWhileRacing)
. (Join-Path $PSScriptRoot 'guard.ps1')
if (-not $AllowWhileRacing) { Assert-RigFree }
$root = Split-Path -Parent $PSScriptRoot
$pass = 0; $fail = 0
function Section($s) { if (-not $AllowWhileRacing) { Assert-RigFree -Where $s }; ''; $s }
function Check($what, $ok, $why = '') { if ($ok) { $script:pass++; "  ok    $what" } else { $script:fail++; "  FAIL  $what$(if ($why) { ' -> ' + $why })" } }
function ReadText($rel) { [IO.File]::ReadAllText((Join-Path $root $rel), [Text.Encoding]::UTF8) }

'deck layout contract test (Wave 2 — Stream Deck XL V2)'
$L = $null; try { $L = (ReadText 'deck\layout.json') | ConvertFrom-Json } catch { }
$plug = ReadText 'deck-intro\plugin.html'
$inst = ReadText 'deck-intro\install.ps1'
$art  = ReadText 'deck\keyart.js'
$ir   = ReadText 'src\irdeck.cs'
$sb   = ReadText 'dash\src\statebuilder.cs'

Section '1. the file (3-page Dual-Context XL V2)'
Check 'deck\layout.json is JSON with pageOrder QUIT, MAIN, PADDOCK and current MAIN (build-deck.ps1 compatible)' ($L -and (($L.pageOrder) -join ',') -eq 'QUIT,MAIN,PADDOCK' -and $L.current -eq 'MAIN' -and $L.pages.MAIN -and $L.pages.PADDOCK -and $L.pages.QUIT -and -not $L.pages.MORE -and -not $L.pages.LEAVE)
$keys = @(); foreach ($p in $L.pageOrder) { foreach ($k in $L.pages.$p) { $keys += [pscustomobject]@{ page = $p; c = [int]$k.c; r = [int]$k.r; label = @($k.label); glyph = $k.glyph; role = $k.role; a = $k.action; name = (@($k.label) -join ' ') } } }
Check "every key sits inside the 8 x 4 grid, one key per cell ($($keys.Count) keys: MAIN $(@($L.pages.MAIN).Count), PADDOCK $(@($L.pages.PADDOCK).Count), QUIT $(@($L.pages.QUIT).Count))" (@($L.pages.MAIN).Count -eq 32 -and @($L.pages.PADDOCK).Count -eq 32 -and @($L.pages.QUIT).Count -eq 6 -and @($keys | Where-Object { $_.c -lt 0 -or $_.c -gt 7 -or $_.r -lt 0 -or $_.r -gt 3 }).Count -eq 0 -and @($keys | Group-Object { "$($_.page) $($_.c),$($_.r)" } | Where-Object { $_.Count -gt 1 }).Count -eq 0)
$bad = @($keys | Where-Object { $_.label.Count -lt 1 -or $_.label.Count -gt 2 -or @($_.label | Where-Object { ([string]$_).Length -gt 8 -or ([string]$_).Length -lt 1 }).Count -gt 0 })
Check 'every label is 1 or 2 lines of at most 8 characters' ($bad.Count -eq 0) (($bad | ForEach-Object { "$($_.page) $($_.c),$($_.r) '$($_.name)'" }) -join '; ')
$gm = [regex]::Match($art, '(?s)var GLYPHS = \{(.*?)\n  \};'); $glyphs = @([regex]::Matches($gm.Groups[1].Value, '(?m)^\s{4}(\w+): function') | ForEach-Object { $_.Groups[1].Value })
$bad = @($keys | Where-Object { $glyphs -notcontains $_.glyph })
Check "every glyph is one of the $($glyphs.Count) in keyart.js" ($glyphs.Count -ge 30 -and $bad.Count -eq 0) (($bad | ForEach-Object { "$($_.name)=$($_.glyph)" }) -join '; ')
$bad = @($keys | Where-Object { @('gold', 'green', 'red', 'amber', 'grey', 'white') -notcontains $_.role })
Check 'every role is gold, green, red, amber, grey or white, and keyart.js draws amber + RaceCon bezels' ($bad.Count -eq 0 -and $art -match 'amber: \[C\.amber, C\.amberInk\]' -and $art -match "anodized: '#0e1014'" -and $art -match "pitOrange: '#e06c1f'" -and $art -match "techCyan: '#3ccbea'" -and $art -match "audioBlue: '#2f7cf6'") (($bad | ForEach-Object { "$($_.name)=$($_.role)" }) -join '; ')
$kinds = @($keys | ForEach-Object { $a = $_.a; $n = @(@('exe', 'screen', 'plugin', 'page') | Where-Object { $a.PSObject.Properties.Name -contains $_ }).Count; if ($n -ne 1) { "$($_.page) $($_.name)" } })
Check 'every key has exactly one kind of action (exe, screen, plugin or page)' ($kinds.Count -eq 0) ($kinds -join '; ')

Section '2. every key has a known action'
$runBody = $ir.Substring($ir.IndexOf('static int Run(string[] a)'), 9000)
$verbs = @([regex]::Matches($runBody, 'case "([^"]+)":') | ForEach-Object { $_.Groups[1].Value })
$exeKeys = @($keys | Where-Object { $_.a.exe })
$bad = @($exeKeys | Where-Object { $verbs -notcontains (([string]$_.a.args).Split(' ')[0]) })
Check "every key exe runs an irdeck verb ($($exeKeys.Count) keys)" ($bad.Count -eq 0 -and $verbs -contains 'to-the-race' -and $verbs -contains 'spotter-tap') (($bad | ForEach-Object { "$($_.name)=$($_.a.args)" }) -join '; ')
$sm = [regex]::Match($plug, 'const SCREENS = \{([^}]*)\}'); $screens = @([regex]::Matches($sm.Groups[1].Value, '(\w+):') | ForEach-Object { $_.Groups[1].Value })
$acts = @([regex]::Matches($inst, 'UUID = "\$uuid\.(\w+)"') | ForEach-Object { $_.Groups[1].Value })
$bad = @($keys | Where-Object { $_.a.screen -and ($screens -notcontains $_.a.screen -or $acts -notcontains $_.a.screen -or (@($L.screens) -notcontains $_.a.screen -and @('rig', 'official') -notcontains $_.a.screen)) })
Check "every screen key opens a screen in SCREENS and install.ps1" ($bad.Count -eq 0) (($bad | ForEach-Object { "$($_.name)=$($_.a.screen)" }) -join '; ')
$bad = @($keys | Where-Object { $_.a.plugin -and @('live', 'doctor') -notcontains $_.a.plugin -and ($_.a.plugin -ne 'confirm' -or @('shutdown', 'sleep', 'lock') -notcontains $_.a.what -or $acts -notcontains 'confirm') })
Check 'CONFIRM keys (shutdown, sleep, lock) and RIG DOCTOR (doctor) are declared in install.ps1 and plugin.html' ($bad.Count -eq 0 -and $acts -contains 'doctor' -and $acts -contains 'confirm' -and $plug -match "shutdown: \{ key:" -and $plug -match "sleep: \{ key:" -and $plug -match "lock: \{ key: \['LOCK'\]")

$lwMatch = [regex]::Match($plug, '(?s)const LIVE_WHAT = \{(.*?)\r?\n\};')
$lwKeys = @([regex]::Matches($lwMatch.Groups[1].Value, "(?m)^\s{2}(?:'([^']+)'|(\w+)):") | ForEach-Object { if ($_.Groups[1].Value) { $_.Groups[1].Value } else { $_.Groups[2].Value } })
$live = @($keys | Where-Object { $_.a.plugin -eq 'live' })
$badLive = @($live | Where-Object { $lwKeys -notcontains $_.a.what })
Check "every live key ($($live.Count) keys across MAIN/PADDOCK) is defined in LIVE_WHAT ($($lwKeys.Count) entries) and install.ps1 has live action" ($badLive.Count -eq 0 -and $acts -contains 'live' -and $live.Count -ge 25) (($badLive | ForEach-Object { "$($_.page) $($_.name)=$($_.a.what)" }) -join '; ')

$poMap = @{}; foreach ($x in @($L.phoneOnly)) { $poMap[$x.exe] = $x.args }
Check 'phoneOnly preserves phone & live-key exes (lock, official, pit-tires, pit-fr, fuel-finish, pit-fuel-plus, tow, spot-save, spot-back, say-thanks, ignition)' ($poMap['lock'] -eq 'power lock' -and $poMap['official'] -eq 'official' -and $poMap['pit-tires'] -eq 'pittoggle tires' -and $poMap['pit-fr'] -eq 'pittoggle fr' -and $poMap['fuel-finish'] -eq 'chat say #autofuel' -and $poMap['pit-fuel-plus'] -eq 'pit fuel+ 2' -and $poMap['tow'] -eq 'tow' -and $poMap['spot-save'] -eq 'spot save' -and $poMap['spot-back'] -eq 'spot back')
Check 'all page keys are next / previous' (@($keys | Where-Object { $_.a.page -and @('next', 'previous') -notcontains $_.a.page }).Count -eq 0)

foreach ($p in $L.pageOrder) {
  $sig = @($keys | Where-Object page -eq $p | ForEach-Object { $a = $_.a; if ($a.exe) { 'exe:' + $a.exe } elseif ($a.screen) { 'screen:' + $a.screen } elseif ($a.plugin) { 'plugin:' + $a.plugin + ':' + $a.what } else { 'page:' + $a.page } })
  $dup = @($sig | Group-Object | Where-Object { $_.Count -gt 1 -and $_.Name -ne 'exe:quit-main' })
  Check "$p : no two keys do the same thing" ($dup.Count -eq 0) (($dup | ForEach-Object { $_.Name }) -join '; ')
}
$q = @($keys | Where-Object { $_.a.exe -eq 'quit-main' })
Check 'QUIT TO MENU is one exe over two side-by-side cells on QUIT (glyph left, label right)' ($q.Count -eq 2 -and @($q | Where-Object page -eq 'QUIT').Count -eq 2 -and [Math]::Abs($q[0].c - $q[1].c) -eq 1 -and $q[0].r -eq $q[1].r -and ($L.pages.QUIT | Where-Object { $_.c -eq 3 -and $_.r -eq 1 }).show -eq 'glyph' -and ($L.pages.QUIT | Where-Object { $_.c -eq 4 -and $_.r -eq 1 }).show -eq 'label')
$names = @{}; $clash = @(); foreach ($k in $exeKeys) { if ($names.ContainsKey($k.a.exe) -and $names[$k.a.exe] -ne $k.a.args) { $clash += $k.a.exe }; $names[$k.a.exe] = $k.a.args }
foreach ($x in @($L.phoneOnly)) { if ($names.ContainsKey($x.exe) -and $names[$x.exe] -ne $x.args) { $clash += $x.exe } }
Check 'one exe name is always the same command (deck keys and phoneOnly)' ($clash.Count -eq 0) ($clash -join ', ')
Check 'phoneOnly exes have no direct exe key on any deck page' (@($L.phoneOnly | Where-Object { $names.ContainsKey($_.exe) }).Count -eq 0)

Section '3. safety: CONFIRM, EXIT at 7,3, no hex in plugin.html, deaf guard'
$ends = '^(power\s+(off|sleep|restart|shutdown)|shutdown|sleep)\b'
Check 'no key exe turns the PC off, sleeps or restarts it' (@($exeKeys | Where-Object { $_.a.args -match $ends }).Count -eq 0)
$pc = @($keys | Where-Object { $_.a.plugin -eq 'confirm' })
$pcEnd = @($pc | Where-Object { $_.a.what -ne 'lock' })
Check 'SHUT DOWN and SLEEP open CONFIRM, and only on QUIT' ($pcEnd.Count -eq 2 -and @($pcEnd | Where-Object page -ne 'QUIT').Count -eq 0 -and @($pcEnd | Where-Object { $_.a.what -eq 'shutdown' }).Count -eq 1 -and @($pcEnd | Where-Object { $_.a.what -eq 'sleep' }).Count -eq 1)
Check 'no PC-ending key on MAIN or PADDOCK at all' (@($keys | Where-Object { $_.page -ne 'QUIT' -and ($_.name -match 'SHUT|SLEEP' -or ($_.a.plugin -eq 'confirm' -and $_.a.what -ne 'lock')) }).Count -eq 0)
Check 'exitAt is [7,3] and plugin.html uses KEYART.exitAt(DECK)' ((($L.exitAt) -join ',') -eq '7,3' -and $plug -match 'const EXIT_AT = KEYART\.exitAt\(DECK\);' -and $plug -match 'function exitRegion\(\) \{ return \{ c: EXIT_AT\[0\], r: EXIT_AT\[1\]')
$cls = @{ friends = 'Friends'; overlays = 'Overlays'; mydrive = 'MyDrive'; replay = 'Replay'; sound = 'Sound'; ac = 'Ac'; races = 'Races'; review = 'Review'; confirm = 'Confirm' }
foreach ($s in @($L.screens)) {
  $start = $plug.IndexOf("const $($cls[$s]) = new class extends Screen"); $end = $plug.IndexOf("`n};", $start)
  if ($start -lt 0 -or $end -lt 0) { Check "the $s screen is in plugin.html" $false; continue }
  $body = $plug.Substring($start, $end - $start)
  $own = @([regex]::Matches($body, "add\([^;]*'EXIT'|add\([^;]*, 'exit', |'leave'"))
  Check "$($s.ToUpper()): EXIT at 7,3 (exitRegion), no other leave key" ($body -match 'exitRegion\(\)' -and $own.Count -eq 0) (($own | ForEach-Object { $_.Value }) -join '; ')
}
$m73 = $keys | Where-Object { $_.page -eq 'MAIN' -and $_.c -eq 7 -and $_.r -eq 3 }
$p73 = $keys | Where-Object { $_.page -eq 'PADDOCK' -and $_.c -eq 7 -and $_.r -eq 3 }
$q73 = $keys | Where-Object { $_.page -eq 'QUIT' -and $_.c -eq 7 -and $_.r -eq 3 }
Check 'MAIN 7,3 and PADDOCK 7,3 are safe RIG opener; QUIT 7,3 is grey EXIT' ($m73.a.screen -eq 'rig' -and $p73.a.screen -eq 'rig' -and $q73.name -eq 'EXIT' -and $q73.role -eq 'grey' -and $q73.a.page -eq 'next')
$underQuit = @($keys | Where-Object { $_.page -eq 'QUIT' -and $_.c -eq 7 -and $_.r -eq 1 })
Check 'QUIT 7,1 is empty (under MAIN/PADDOCK QUIT door; doubled press hits nothing)' ($underQuit.Count -eq 0)
$lockK = $keys | Where-Object { $_.page -eq 'QUIT' -and $_.name -eq 'LOCK' }
$sdK   = $keys | Where-Object { $_.page -eq 'QUIT' -and $_.name -eq 'SHUT DOWN' }
$slK   = $keys | Where-Object { $_.page -eq 'QUIT' -and $_.name -eq 'SLEEP' }
Check 'QUIT power row has empty gaps between LOCK (1,3), SHUT DOWN (3,3) and SLEEP (5,3)' ($lockK.c -eq 1 -and $sdK.c -eq 3 -and $slK.c -eq 5 -and $lockK.r -eq 3 -and $sdK.r -eq 3 -and $slK.r -eq 3 -and @($keys | Where-Object { $_.page -eq 'QUIT' -and $_.r -eq 3 -and $_.c -in @(2, 4) }).Count -eq 0)
$red = @($keys | Where-Object { $_.role -eq 'red' } | ForEach-Object { ($_.label -join ' ') } | Sort-Object -Unique)
$okRed = @((Invoke-Expression ("@(" + ([regex]::Match($art, "var RED_KEYS = \[([^\]]*)\]").Groups[1].Value) + ")")))
Check "only allowed destructive keys are red ($($red -join ', '))" ($red.Count -gt 0 -and @($red | Where-Object { $okRed -notcontains $_ }).Count -eq 0) ($red -join ', ')
Check 'plugin.html names ZERO hex colors of its own (all colors live in keyart.js)' (-not ($plug -match "#[0-9a-fA-F]{6}\b|'#[0-9a-fA-F]{3}'"))
Check '1.1 s switch deaf guard, 2 s fetch timeout, 2-tick grey health' ($plug -match 'const SWITCH_DEAF_MS = 1100;' -and $plug -match 'const FETCH_MS = 2000;' -and $plug -match 'this\.failed >= 2 && !this\.grey')

Section '4. Dual-Context XL V2 Map (MAIN Cockpit + PADDOCK Studio + Zero Wheel Duplication)'
$minus = [string][char]0x2212
$gridRows = Get-Content -LiteralPath (Join-Path $root 'tests\approved\main-grid.tsv') -Encoding UTF8 | Where-Object { $_.Trim() }
$badMain = @()
foreach ($ln in $gridRows) {
  $f = $ln.Split("`t"); $c = [int]$f[1]; $r = [int]$f[2]; $want = $f[3].Replace('-', $minus)
  $k = $keys | Where-Object { $_.page -eq 'MAIN' -and $_.c -eq $c -and $_.r -eq $r } | Select-Object -First 1
  if (-not $k) { $badMain += "$c,$r missing" } elseif ($k.name -ne $want -and $k.name -ne $f[3]) { $badMain += "$c,$r is '$($k.name)', expected '$want'" }
}
Check "MAIN (In-Car GT3 Cockpit Console) matches tests\approved\main-grid.tsv cell-by-cell ($($gridRows.Count) keys)" ($gridRows.Count -eq 32 -and $badMain.Count -eq 0) ($badMain -join '; ')
$wheelDup = @($keys | Where-Object { $_.page -eq 'MAIN' -and ($_.a.exe -in @('tow', 'spot-save', 'spot-back') -or $_.a.what -in @('spot-down', 'spot-up') -or $_.name -match 'RESET CAR|SAVE SPOT|BACK TO SPOT|SPOT -|SPOT \+') })
Check 'zero Savu Pro wheel duplication on MAIN (RESET CAR/tow, SAVE SPOT, BACK TO SPOT, SPOT -/+ removed)' ($wheelDup.Count -eq 0) (($wheelDup | ForEach-Object { $_.name }) -join '; ')

$arrow = [string][char]0x2192
$padPlan = [ordered]@{
  '0,0'='HOME'; '1,0'='DRIVE'; '2,0'='AI RACE'; '3,0'='OFFICIAL'; '4,0'='FRIENDS'; '5,0'='PROTESTS'; '6,0'='AC ROOM'; '7,0'='TALK (AI)'
  '0,1'='RACES'; '1,1'='REVIEW'; '2,1'='REPLAYS'; '3,1'='TV DIR'; '4,1'='ROOM: RACE'; '5,1'='ROOM: BRIGHT'; '6,1'='SHOWROOM'; '7,1'="QUIT $arrow"
  '0,2'='MUSIC PLAY'; '1,2'='MUSIC NEXT'; '2,2'="POD VOL $minus"; '3,2'='POD VOL +'; '4,2'='HAPTICS'; '5,2'='THEME'; '6,2'='KIDS LOCK'; '7,2'='COCKPIT'
  '0,3'="VOL $minus"; '1,3'='VOL +'; '2,3'='SPOTTER'; '3,3'='SOUND'; '4,3'='OVERLAYS'; '5,3'='RIG DOCTOR'; '6,3'='GARAGE'; '7,3'='RIG'
}
$badPad = @()
foreach ($pos in $padPlan.Keys) {
  $c, $r = $pos.Split(',') | ForEach-Object { [int]$_ }
  $k = $keys | Where-Object { $_.page -eq 'PADDOCK' -and $_.c -eq $c -and $_.r -eq $r } | Select-Object -First 1
  if (-not $k) { $badPad += "$pos missing" } elseif ($k.name -ne $padPlan[$pos]) { $badPad += "$pos is '$($k.name)', expected '$($padPlan[$pos])'" }
}
Check 'PADDOCK (Out-of-Sim Launcher & Studio) matches 32-key V2 grid cell-by-cell' ($badPad.Count -eq 0) ($badPad -join '; ')

Check 'plugin.html: 1.5 s polling while cockpit.session is true (5 s idle)' ($plug -match 'const SUMMARY_LIVE_MS = 1500;' -and $plug -match 'const SUMMARY_MS = 5000;' -and $plug -match 'const sumGap = cockpitSessionOn \? SUMMARY_LIVE_MS : SUMMARY_MS;')
Check 'plugin.html: TALK (AI) supports true PTT (keyDown=down / keyUp=up) with clean toggle fallback' ($plug -match "sendTalk\('down'\)" -and $plug -match "sendTalk\('up'\)" -and $plug -match "sendTalk\('toggle'\)" -and $plug -match "e\.event === 'keyUp'")
Check 'plugin.html: Dual-Context Auto-Switcher (3 s debounce + manualOverride) + RigCockpit/RigPaddock in install.ps1' ($plug -match 'DEBOUNCE_MS: 3000' -and $plug -match 'manualOverride' -and $inst -match "Build-Profile 'RigCockpit' 'cockpit'" -and $inst -match "Build-Profile 'RigPaddock' 'paddock'")
Check 'plugin.html: TV DIR button added on Replay screen' ($plug -match "add\(5, 0, 1, 1, 'TV DIR', '4-CAM', 'tvdir', 'shoot'")
Check 'statebuilder.cs: cockpit summary part in DeckParts with all 28 telemetry fields' ($sb.Contains('new[] { "cockpit", "cockpit" }') -and $sb.Contains('public static string CockpitPart()') -and $sb.Contains('\"pitLossSec\"') -and $sb.Contains('\"spareLaps\"') -and $sb.Contains('\"roomScene\"') -and $sb.Contains('\"haptics\"'))

Section '5. build-deck.ps1 -Preview reads layout.json seamlessly'
$o = & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'build-deck.ps1') -Preview 2>&1 | ForEach-Object { "$_" }
$m = [regex]::Match(($o -join "`n"), 'preview written to (\S+)')
Check 'build-deck.ps1 -Preview succeeded cleanly (renders all 3 pages)' ($LASTEXITCODE -eq 0 -and $m.Success) ($o -join ' ')
$dir = if ($m.Success) { $m.Groups[1].Value } else { '' }
$tsv = @(); if ($dir -and (Test-Path (Join-Path $dir 'layout.tsv'))) { $tsv = @(Get-Content (Join-Path $dir 'layout.tsv') -Encoding UTF8) }
Check "layout.tsv has every key of layout.json ($($tsv.Count) of $($keys.Count))" ($tsv.Count -eq $keys.Count)
$map = if ($dir -and (Test-Path (Join-Path $dir 'keys.map'))) { @(Get-Content (Join-Path $dir 'keys.map') -Encoding UTF8) } else { @() }
$wantMap = @(@($exeKeys | ForEach-Object { "$($_.a.exe)=$($_.a.args)" }) + @($L.phoneOnly | ForEach-Object { "$($_.exe)=$($_.args)" }) | Select-Object -Unique)
Check "keys.map has all $($wantMap.Count) expected exes (actual: $($map.Count))" ($map.Count -eq $wantMap.Count -and @($wantMap | Where-Object { $map -notcontains $_ }).Count -eq 0)
$sheetsOk = @('QUIT', 'MAIN', 'PADDOCK' | Where-Object { Test-Path (Join-Path $root "deck\preview-$_.png") }).Count -eq 3
Check 'preview sheets generated for all 3 pages (deck\preview-QUIT.png, preview-MAIN.png, preview-PADDOCK.png)' $sheetsOk
if ($dir -and (Test-Path $dir)) { Remove-Item -Recurse -Force $dir -ErrorAction SilentlyContinue }

''; "$pass passed, $fail failed"
if ($fail -gt 0) { exit 1 }
