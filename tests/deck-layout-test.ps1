# deck-layout-test.ps1 (W3-4): the contract test on deck\layout.json, the ONE deck layout read by build-deck.ps1, the renderer and the add-on.
# OFFLINE: reads files and runs build-deck.ps1 -Preview (it writes deck\keys\, deck\preview-*.png and %TEMP%\PaddockPreview-* only).
#   1. the file: pages QUIT / MAIN / MORE (D3: the LEAVE page is QUIT), one key per cell inside 8 x 4, labels at most 2 lines of 8 characters, a known glyph and role
#   2. every key has a known action: a key exe in keys.map with an irdeck verb, an add-on screen in SCREENS (and in install.ps1), a page, the
#      CONFIRM key; no two keys on a page do the same (QUIT TO MENU is one key over two cells, one exe)
#   3. no PC-ending key without the CONFIRM screen; EXIT at 7,3 on every add-on screen
#   4. MAIN is PLAN 4.6's map; every door is there (HOME, RACES, REVIEW, RIG); RACE (was TO THE RACE) replaces NEXT SESSION and RACE NOW; nothing
#      from the "gone" list is left
#   5. build-deck.ps1 -Preview reads this file, and the page keys land where they say
#   powershell -ExecutionPolicy Bypass -File tests\deck-layout-test.ps1
. (Join-Path $PSScriptRoot 'guard.ps1')
Assert-RigFree
$root = Split-Path -Parent $PSScriptRoot
$pass = 0; $fail = 0
function Section($s) { Assert-RigFree -Where $s; ''; $s }
function Check($what, $ok, $why) { if ($ok) { $script:pass++; "  ok    $what" } else { $script:fail++; "  FAIL  $what$(if ($why) { ' -> ' + $why })" } }
function ReadText($rel) { [IO.File]::ReadAllText((Join-Path $root $rel), [Text.Encoding]::UTF8) }
'deck layout contract test (W3-4)'
$L = $null; try { $L = (ReadText 'deck\layout.json') | ConvertFrom-Json } catch { }
$plug = ReadText 'deck-intro\plugin.html'; $inst = ReadText 'deck-intro\install.ps1'; $art = ReadText 'deck\keyart.js'; $ir = ReadText 'src\irdeck.cs'

Section '1. the file'
Check 'deck\layout.json is JSON with pages QUIT, MAIN in that order, opening on MAIN (D3: the LEAVE page is QUIT; D7: the MORE page is gone)' ($L -and (($L.pageOrder) -join ',') -eq 'QUIT,MAIN' -and $L.current -eq 'MAIN' -and $L.pages.MAIN -and $L.pages.QUIT -and -not $L.pages.MORE -and -not $L.pages.LEAVE)
$keys = @(); foreach ($p in $L.pageOrder) { foreach ($k in $L.pages.$p) { $keys += [pscustomobject]@{ page = $p; c = [int]$k.c; r = [int]$k.r; label = @($k.label); glyph = $k.glyph; role = $k.role; a = $k.action; name = (@($k.label) -join ' ') } } }
Check "every key sits inside the 8 x 4 grid, one key per cell ($($keys.Count) keys)" (@($keys | Where-Object { $_.c -lt 0 -or $_.c -gt 7 -or $_.r -lt 0 -or $_.r -gt 3 }).Count -eq 0 -and @($keys | Group-Object { "$($_.page) $($_.c),$($_.r)" } | Where-Object { $_.Count -gt 1 }).Count -eq 0)
$bad = @($keys | Where-Object { $_.label.Count -lt 1 -or $_.label.Count -gt 2 -or @($_.label | Where-Object { ([string]$_).Length -gt 8 -or ([string]$_).Length -lt 1 }).Count -gt 0 })
Check 'every label is 1 or 2 lines of at most 8 characters' ($bad.Count -eq 0) (($bad | ForEach-Object { "$($_.page) $($_.c),$($_.r) '$($_.name)'" }) -join '; ')
$gm = [regex]::Match($art, '(?s)var GLYPHS = \{(.*?)\n  \};'); $glyphs = @([regex]::Matches($gm.Groups[1].Value, '(?m)^\s{4}(\w+): function') | ForEach-Object { $_.Groups[1].Value })
$bad = @($keys | Where-Object { $glyphs -notcontains $_.glyph })
Check "every glyph is one of the $($glyphs.Count) in keyart.js" ($glyphs.Count -ge 20 -and $bad.Count -eq 0) (($bad | ForEach-Object { "$($_.name)=$($_.glyph)" }) -join '; ')
$bad = @($keys | Where-Object { @('gold', 'green', 'red', 'amber', 'grey', 'white') -notcontains $_.role })
Check 'every role is gold, green, red, amber (D3: SLEEP), grey or white, and keyart.js draws amber' ($bad.Count -eq 0 -and $art -match 'amber: \[C\.amber, C\.amberInk\],\s+// D3') (($bad | ForEach-Object { "$($_.name)=$($_.role)" }) -join '; ')
$kinds = @($keys | ForEach-Object { $a = $_.a; $n = @(@('exe', 'screen', 'plugin', 'page') | Where-Object { $a.PSObject.Properties.Name -contains $_ }).Count; if ($n -ne 1) { "$($_.page) $($_.name)" } })
Check 'every key has exactly one kind of action (exe, screen, plugin or page)' ($kinds.Count -eq 0) ($kinds -join '; ')

Section '2. every key has a known action'
$runBody = $ir.Substring($ir.IndexOf('static int Run(string[] a)'), 9000)
$verbs = @([regex]::Matches($runBody, 'case "([^"]+)":') | ForEach-Object { $_.Groups[1].Value })
$exeKeys = @($keys | Where-Object { $_.a.exe })
$bad = @($exeKeys | Where-Object { $verbs -notcontains (([string]$_.a.args).Split(' ')[0]) })
Check "every key exe runs an irdeck verb ($($exeKeys.Count) keys; to-the-race and spotter-tap are verbs)" ($bad.Count -eq 0 -and $verbs -contains 'to-the-race' -and $verbs -contains 'spotter-tap') (($bad | ForEach-Object { "$($_.name)=$($_.a.args)" }) -join '; ')
$sm = [regex]::Match($plug, 'const SCREENS = \{([^}]*)\}'); $screens = @([regex]::Matches($sm.Groups[1].Value, '(\w+):') | ForEach-Object { $_.Groups[1].Value })
$acts = @([regex]::Matches($inst, 'UUID = "\$uuid\.(\w+)"') | ForEach-Object { $_.Groups[1].Value })
$bad = @($keys | Where-Object { $_.a.screen -and ($screens -notcontains $_.a.screen -or $acts -notcontains $_.a.screen -or @($L.screens) -notcontains $_.a.screen -and @('rig', 'official') -notcontains $_.a.screen) })   # RIG and OFFICIAL (D5) are keys the add-on paints, no screen
Check "every screen key opens a screen the add-on has (SCREENS: $($screens -join ', ')) and install.ps1 declares" ($bad.Count -eq 0) (($bad | ForEach-Object { "$($_.name)=$($_.a.screen)" }) -join '; ')
$bad = @($keys | Where-Object { $_.a.plugin -and $_.a.plugin -ne 'live' -and ($_.a.plugin -ne 'confirm' -or @('shutdown', 'sleep', 'lock') -notcontains $_.a.what -or $acts -notcontains 'confirm') })
Check 'the CONFIRM keys are the confirm action with what = shutdown, sleep or lock (the add-on knows all three)' ($bad.Count -eq 0 -and $plug -match "shutdown: \{ key:" -and $plug -match "sleep: \{ key:" -and $plug -match "lock: \{ key: \['LOCK'\]")
# D3: the live keys (VOL -, VOL +, SPOTTER; W15-B: TALK) are the add-on's live action; the add-on knows each what and sends the SOUND screen's own commands
$live = @($keys | Where-Object { $_.a.plugin -eq 'live' })
Check "the live keys ($(($live | ForEach-Object { $_.name + '=' + $_.a.what }) -join ', ')) are VOL -, VOL +, SPOTTER, TALK (W15-B), TIRES and FAST REPAIR (W30-C part 2) on MAIN, the live action in install.ps1 and LIVE_WHAT in the add-on" ($live.Count -eq 6 -and @($live | Where-Object page -ne 'MAIN').Count -eq 0 -and ((@($live | ForEach-Object { $_.a.what }) | Sort-Object) -join ',') -eq 'repair,spotter,talk,tires,vol-down,vol-up' -and $acts -contains 'live' -and $plug -match "'vol-down': \{ item: 'sim', cmd: 'sndvol', arg: 'sim:-5'" -and $plug -match "'vol-up': \{ item: 'sim', cmd: 'sndvol', arg: 'sim:\+5'" -and $plug -match "spotter: \{ item: 'spotter', cmd: 'sndmute', arg: 'spotter'" -and $plug -match "talk: { voice: true, cmd: 'talk', arg: 'toggle', gap: 1500 }" -and $plug.Contains("tires: { pit: 'tires', arg: 'pit-tires', gap: 1500") -and $plug.Contains("repair: { pit: 'fr', arg: 'pit-fr', gap: 1500"))
# F2: the phone's VOL and SPOTTER keys send sndvol / sndmute like the deck, so the phone-only list is LOCK alone
$phApp = [IO.File]::ReadAllText((Join-Path $root 'dash\www\phone\app.js'))
Check 'phone-only key exes: LOCK (F2), OFFICIAL (D5: its key is the add-on key now, a press runs this exe through irdash); the phone''s VOL and SPOTTER keys send the live keys'' commands' ((@($L.phoneOnly | ForEach-Object { $_.exe + '=' + $_.args }) -join ',') -eq 'lock=power lock,official=official,pit-tires=pittoggle tires,pit-fr=pittoggle fr' -and $phApp -match "\['sndvol', 'sim:-5', 'VOL −'\], \['sndvol', 'sim:\+5', 'VOL \+'\], \['sndmute', 'spotter', 'SPOTTER'\]")
Check 'the page keys are next / previous' (@($keys | Where-Object { $_.a.page -and @('next', 'previous') -notcontains $_.a.page }).Count -eq 0)
foreach ($p in $L.pageOrder) {
  $sig = @($keys | Where-Object page -eq $p | ForEach-Object { $a = $_.a; if ($a.exe) { 'exe:' + $a.exe } elseif ($a.screen) { 'screen:' + $a.screen } elseif ($a.plugin) { 'plugin:' + $a.plugin + ':' + $a.what } else { 'page:' + $a.page } })
  $dup = @($sig | Group-Object | Where-Object { $_.Count -gt 1 -and $_.Name -ne 'exe:quit-main' })
  Check "$p : no two keys do the same thing" ($dup.Count -eq 0) (($dup | ForEach-Object { $_.Name }) -join '; ')
}
$q = @($keys | Where-Object { $_.a.exe -eq 'quit-main' })
Check 'QUIT TO MENU is one exe over two side-by-side cells on QUIT (no second QUIT exe)' ($q.Count -eq 2 -and @($q | Where-Object page -eq 'QUIT').Count -eq 2 -and [Math]::Abs($q[0].c - $q[1].c) -eq 1 -and $q[0].r -eq $q[1].r -and @($keys | Where-Object { $_.a.args -eq 'quitmain' -and $_.a.exe -ne 'quit-main' }).Count -eq 0)
$names = @{}; $clash = @(); foreach ($k in $exeKeys) { if ($names.ContainsKey($k.a.exe) -and $names[$k.a.exe] -ne $k.a.args) { $clash += $k.a.exe }; $names[$k.a.exe] = $k.a.args }
foreach ($x in @($L.phoneOnly)) { if ($names.ContainsKey($x.exe) -and $names[$x.exe] -ne $x.args) { $clash += $x.exe } }
Check 'one exe name is always the same command (deck keys and the phone-only key exes)' ($clash.Count -eq 0) ($clash -join ', ')
Check 'the phone-only key exes have no key on any deck page' (@($L.phoneOnly | Where-Object { $names.ContainsKey($_.exe) }).Count -eq 0)

Section '3. safety: no PC-ending key without CONFIRM; EXIT at 7,3 on every screen'
$ends = '^(power\s+(off|sleep|restart|shutdown)|shutdown|sleep)\b'
Check 'no key exe turns the PC off, sleeps or restarts it' (@($exeKeys | Where-Object { $_.a.args -match $ends }).Count -eq 0)
$pc = @($keys | Where-Object { $_.a.plugin -eq 'confirm' })
$pcEnd = @($pc | Where-Object { $_.a.what -ne 'lock' })
Check 'SHUT DOWN and SLEEP open the CONFIRM screen, and only on QUIT' ($pcEnd.Count -eq 2 -and @($pcEnd | Where-Object page -ne 'QUIT').Count -eq 0 -and @($pcEnd | Where-Object { $_.a.what -eq 'shutdown' }).Count -eq 1 -and @($pcEnd | Where-Object { $_.a.what -eq 'sleep' }).Count -eq 1)
Check 'no PC-ending key on MAIN or MORE at all (LOCK only locks Windows, and asks first)' (@($keys | Where-Object { $_.page -ne 'QUIT' -and ($_.name -match 'SHUT|SLEEP' -or ($_.a.plugin -eq 'confirm' -and $_.a.what -ne 'lock')) }).Count -eq 0)
Check 'layout.json says EXIT is at 7,3 and the add-on takes it from there (EXIT_AT, exitRegion)' ((($L.exitAt) -join ',') -eq '7,3' -and $plug -match 'const EXIT_AT = KEYART\.exitAt\(DECK\);' -and $plug -match 'function exitRegion\(\) \{ return \{ c: EXIT_AT\[0\], r: EXIT_AT\[1\]')
# every screen a deck key opens: its class has the one EXIT (exitRegion) and no EXIT / exit / BACK-that-leaves key of its own
$cls = @{ friends = 'Friends'; overlays = 'Overlays'; mydrive = 'MyDrive'; replay = 'Replay'; sound = 'Sound'; ac = 'Ac'; races = 'Races'; review = 'Review'; confirm = 'Confirm' }
foreach ($s in @($L.screens)) {
  $start = $plug.IndexOf("const $($cls[$s]) = new class extends Screen"); $end = $plug.IndexOf("`n};", $start)
  if ($start -lt 0 -or $end -lt 0) { Check "the $s screen is in plugin.html" $false; continue }
  $body = $plug.Substring($start, $end - $start)
  $own = @([regex]::Matches($body, "add\([^;]*'EXIT'|add\([^;]*, 'exit', |'leave'"))
  Check "$($s.ToUpper()): EXIT at 7,3 (exitRegion), no other key of its own that leaves" ($body -match 'exitRegion\(\)' -and $own.Count -eq 0) (($own | ForEach-Object { $_.Value }) -join '; ')
}
Check 'a screen whose irdash stops answering leaves by the same EXIT_AT key' ($plug -match 'if \(this\.offline\) \{ if \(col === EXIT_AT\[0\] && row === EXIT_AT\[1\]\) this\.exit\(\)')
# W30-A (findings-pass-26 item 6): BACK is at 6,3 on every screen that has one, EXIT at 7,3; no BACK anywhere else; a doubled BACK cannot flip the key under it
$backAt = @([regex]::Matches($plug, "add\((\d), (\d), \d, \d, 'BACK', '([A-Z ]+)'") | ForEach-Object { "$($_.Groups[1].Value),$($_.Groups[2].Value) $($_.Groups[3].Value)" })
Check "BACK sits at 6,3 on every screen that has one ($($backAt -join '; '))" ($backAt.Count -eq 3 -and @($backAt | Where-Object { $_ -notmatch '^6,3 ' }).Count -eq 0 -and $plug -match 'guardBack\(\) \{ const t = this\.regionAt\(6, 3\);')
Check 'the 0.7 s guard for add-on toggles, the 2 s fetch timeout, grey opener keys after 2 failed ticks (D3), one summary poll only while an opener shows' ($plug -match 'now - this\.onceAt\[k\] < 700' -and $plug -match 'const FETCH_MS = 2000;' -and $plug -match 'this\.failed >= 2 && !this\.grey' -and $plug -match 'if \(!playing && openerShowing\(\)')

Section '4. the map (PLAN 4.6)'
$minus = [string][char]0x2212
$plan = [ordered]@{
  '0,0' = 'HOME'; '1,0' = 'DRIVE'; '2,0' = 'AI RACE'; '3,0' = 'OFFICIAL'; '4,0' = 'FRIENDS'; '5,0' = 'KIDS'; '6,0' = 'AC'; '7,0' = 'TALK'
  '0,1' = 'GET OUT'; '1,1' = 'RESET CAR'; '2,1' = 'RESTART'; '3,1' = 'TO RACE'; '4,1' = 'PAUSE'; '5,1' = 'SAVE SPOT'; '6,1' = 'BACK TO SPOT'; '7,1' = 'QUIT'
  '0,2' = 'FUEL TO FINISH'; '1,2' = 'TIRES'; '2,2' = 'FAST REPAIR'; '3,2' = 'SKIP'; '4,2' = 'BEST LAP CAR'; '5,2' = 'REPLAY'; '6,2' = 'CLEAR PIT'; '7,2' = 'THANKS'
  '0,3' = "VOL $minus"; '1,3' = 'VOL +'; '2,3' = 'SPOTTER'; '3,3' = 'SOUND'; '4,3' = 'OVERLAYS'; '5,3' = 'RACES'; '6,3' = 'REVIEW'; '7,3' = 'RIG' }
$main = @($keys | Where-Object page -eq 'MAIN'); $bad = @()
foreach ($pos in $plan.Keys) { $c, $r = $pos.Split(',') | ForEach-Object { [int]$_ }; $k = $main | Where-Object { $_.c -eq $c -and $_.r -eq $r }; if (-not $k) { $bad += "$pos missing" } elseif ($k.name -ne $plan[$pos]) { $bad += "$pos is '$($k.name)', the plan says '$($plan[$pos])'" } }
foreach ($k in $main) { if (-not $plan.Contains("$($k.c),$($k.r)")) { $bad += "$($k.c),$($k.r) '$($k.name)' is not in the plan" } }
Check 'MAIN rows 0-3 are PLAN 4.6 cell by cell (D1: SKIP back at 3,2 under RACE, CLEAR PIT moved to 6,2; D7: THANKS at 7,2; W13-V2: TALK at 7,0, the one free cell)' ($bad.Count -eq 0 -and -not ($keys | Where-Object { $_.name -eq 'MORE' -or $_.glyph -eq 'more' })) ($bad -join '; ')
function K($name) { $keys | Where-Object { $_.page -eq 'MAIN' -and $_.name -eq $name } | Select-Object -First 1 }
Check 'the doors: HOME is rig-on, RACES opens the RACES screen, REVIEW opens the REVIEW screen (D4: it opens the page too), RIG opens the top screen''s RIG page' ((K 'HOME').a.args -eq 'rigon' -and (K 'RACES').a.screen -eq 'races' -and (K 'REVIEW').a.screen -eq 'review' -and $plug -match "sendCmd\('/api/nav\?to=review'\)" -and (K 'RIG').a.screen -eq 'rig' -and $plug -match "sendCmd\('/api/nav\?to=rig'\)")
Check 'DRIVE is GET IN (smart, a key exe: it must work while irdash restarts); AI RACE opens the one AI RACE screen (car / track / level / START), plain again (D5)' ((K 'DRIVE').a.args -eq 'smart' -and (K 'AI RACE').a.screen -eq 'mydrive' -and $plug -notmatch 'raceNote\(' -and $plug -notmatch 'MyDrive\.clock\(\)')
Check 'D5 (item 2): OFFICIAL is the add-on key that paints the race countdown (14 MIN, 4:55) and its press still runs the official key exe (kept in keys.map as phoneOnly; D6: irdash ofrace from ten minutes before the race)' ((K 'OFFICIAL').a.screen -eq 'official' -and $plug -match 'const Official = new class extends Screen' -and $plug.Contains("'/api/do?c=ofrace' : '/api/do?c=key&a=official'") -and $plug -match 'Official\.clock\(\)' -and @($L.phoneOnly | Where-Object { $_.exe -eq 'official' -and $_.args -eq 'official' }).Count -eq 1)
# D5 (item 10): red ends something: only SHUT DOWN, GET OUT, QUIT TO MENU (and the CONFIRM screen's YES) are red; EXIT and the QUIT door are grey
$red = @($keys | Where-Object { $_.role -eq 'red' } | ForEach-Object { ($_.label -join ' ') } | Sort-Object -Unique)
$okRed = @((Invoke-Expression ("@(" + ([regex]::Match([IO.File]::ReadAllText((Join-Path $root 'deck\keyart.js')), "var RED_KEYS = \[([^\]]*)\]").Groups[1].Value) + ")")))
Check "only SHUT DOWN, GET OUT and QUIT TO MENU are red on the pages ($($red -join ', ')); keyart.js lists the four (with YES)" ($red.Count -gt 0 -and @($red | Where-Object { $okRed -notcontains $_ }).Count -eq 0 -and ($okRed -join ',') -eq 'SHUT DOWN,GET OUT,QUIT TO MENU,YES') ($red -join ', ')
Check 'EXIT on QUIT is grey like the add-on''s EXIT (KEYART.EXIT role grey), the QUIT door grey, LOCK grey (D6)' (@($keys | Where-Object { $_.name -eq 'EXIT' -and $_.role -ne 'grey' }).Count -eq 0 -and @($keys | Where-Object { $_.name -eq 'EXIT' }).Count -eq 1 -and (K 'QUIT').role -eq 'grey' -and @($keys | Where-Object { $_.name -eq 'LOCK' -and $_.role -eq 'grey' }).Count -eq 1 -and [IO.File]::ReadAllText((Join-Path $root 'deck\keyart.js')) -match "var EXIT = \{ label: \['EXIT'\], glyph: 'exit', role: 'grey'")
Check 'TO RACE (D3: was TO THE RACE) is there (to-the-race) and SKIP is back (skip-session = skip, D1: SKIP goes to the next session, RACE jumps to the race); RACE NOW and the NEXT SESSION name are gone' ((K 'TO RACE').a.args -eq 'to-the-race' -and (K 'SKIP').a.exe -eq 'skip-session' -and (K 'SKIP').a.args -eq 'skip' -and @($keys | Where-Object { $_.a.args -match '^racenow$' -or $_.name -match 'NEXT SESSION|RACE NOW' }).Count -eq 0 -and @($keys | Where-Object { $_.a.args -eq 'skip' }).Count -eq 1)
Check 'SPOTTER is one key: a tap mutes / unmutes (D3: the live key, sndmute spotter); SPOTTER - / + are gone (the level is on SOUND)' ((K 'SPOTTER').a.plugin -eq 'live' -and (K 'SPOTTER').a.what -eq 'spotter' -and @($keys | Where-Object { $_.a.args -match '^appvol (spotter|mute)' }).Count -eq 0)
$gone = @($keys | Where-Object { $_.a.args -match '^key --sim f\d+' -or $_.name -match '^(SORRY|GOOD RACE|SEAT|MUTE|SHOWCASE|VAULT|ANALYSIS|WIPE|AI LEVEL|CAR TRACK|GHOST|LAST DRIVE|KIDS MODE|MY DRIVE)' -or $_.a.args -match '^(media mute|showcase|dash vault|pittoggle ws)' -or $_.a.screen -match 'analysis|ailevel' })
Check 'nothing from the gone list: the sim F-keys, SORRY / GOOD RACE, SEAT, MUTE, SHOWCASE, VAULT, ANALYSIS, WIPE, AI LEVEL, CAR TRACK' ($gone.Count -eq 0) (($gone | ForEach-Object { "$($_.page) $($_.name)" }) -join '; ')
$leave = @($keys | Where-Object page -eq 'QUIT' | ForEach-Object { $_.name })
Check "D7: THANKS is on MAIN's 7,2 (say-thanks); no MORE page, no MORE key ($((@($keys | Where-Object { $_.page -eq 'MAIN' -and $_.name -eq 'THANKS' }) | ForEach-Object { "$($_.c),$($_.r)" }) -join ' '))" (@($keys | Where-Object { $_.page -eq 'MAIN' -and $_.name -eq 'THANKS' -and $_.c -eq 7 -and $_.r -eq 2 -and $_.a.exe -eq 'say-thanks' }).Count -eq 1 -and @($keys | Where-Object { $_.page -eq 'MORE' }).Count -eq 0)
Check 'W13-V2: TALK is on MAIN 7,0 (the one free cell), glyph mic, white not gold (DRIVE stays the one gold key); W15-B: the add-on''s live key what talk (its press is irdash''s talk toggle), irdeck keeps its talk verb for the CLI' ((K 'TALK').c -eq 7 -and (K 'TALK').r -eq 0 -and (K 'TALK').glyph -eq 'mic' -and (K 'TALK').role -eq 'white' -and (K 'TALK').a.plugin -eq 'live' -and (K 'TALK').a.what -eq 'talk' -and -not (K 'TALK').a.exe -and $verbs -contains 'talk')
Check "QUIT is EXIT, QUIT TO MENU (two cells), SHUT DOWN, LOCK, SLEEP (D7: LOCK came from MORE) ($($leave -join ', '))" ((($leave | Sort-Object) -join ',') -eq 'EXIT,LOCK,QUIT TO MENU,QUIT TO MENU,SHUT DOWN,SLEEP')
Check 'install.ps1: the RigAiLevel profile is gone; the rig action is there; the ailevel action stays for one release, hidden, and opens the AI RACE screen (W3-4 review: a deck not rebuilt yet has no dead key)' ($inst -notmatch "Name = 'RigAiLevel'" -and $inst -notmatch "Build-Profile 'RigAiLevel'" -and $acts -contains 'rig' -and $inst -match '(?s)UUID = "\$uuid\.ailevel".{0,400}VisibleInActionsList = \$false' -and $plug -match "e\.action === UUID \+ '\.ailevel' \? MyDrive : null" -and $plug -notmatch "switchTo\('RigAiLevel'\)")
Check 'the ANALYSIS screen is gone from the add-on and the installer (W3-4 review)' ($plug -notmatch 'const Analysis = new class' -and $inst -notmatch '\$uuid\.analysis' -and $inst -notmatch "RigAnalysis")
function G($page, $name) { ($keys | Where-Object { $_.page -eq $page -and $_.name -eq $name } | Select-Object -First 1).glyph }
Check "each key has its own glyph where two could be mixed up: GET OUT ($(G MAIN 'GET OUT')) / QUIT ($(G MAIN 'QUIT')), KIDS ($(G MAIN 'KIDS')) / LOCK ($(G QUIT 'LOCK'))" ((G MAIN 'GET OUT') -ne (G MAIN 'QUIT') -and (G MAIN 'KIDS') -ne (G QUIT 'LOCK') -and (G MAIN 'QUIT') -eq 'door' -and (G MAIN 'KIDS') -eq 'child')
$qq = @($keys | Where-Object { $_.a.exe -eq 'quit-main' } | Sort-Object c)
Check 'QUIT TO MENU reads as one wide key: the picture on the left cell, the words on the right' ($qq.Count -eq 2 -and ($L.pages.QUIT | Where-Object { $_.c -eq $qq[0].c -and $_.r -eq $qq[0].r }).show -eq 'glyph' -and ($L.pages.QUIT | Where-Object { $_.c -eq $qq[1].c -and $_.r -eq $qq[1].r }).show -eq 'label')
# a press reaches the deck 2-3 times: the second one lands on the next page's key in the SAME place (W3-4 review). D7: MAIN has no MORE key any
# more (nothing opens a page to its right); MAIN's QUIT key sits at 7,1, so QUIT 7,1 must be empty. LOCK (QUIT 1,3) sits two cells from SHUT DOWN
# (3,3) with an empty cell between, and the deck's last key under a doubled EXIT is MAIN's RIG.
$main71 = $keys | Where-Object { $_.page -eq 'MAIN' -and $_.a.page -eq 'previous' }
$under = @($keys | Where-Object { $_.page -eq 'QUIT' -and $_.c -eq $main71.c -and $_.r -eq $main71.r })
$lockK = $keys | Where-Object { $_.page -eq 'QUIT' -and $_.name -eq 'LOCK' }; $sdK = $keys | Where-Object { $_.page -eq 'QUIT' -and $_.name -eq 'SHUT DOWN' }
Check "the key under MAIN's QUIT key on the QUIT page is empty (a doubled press there hits nothing); MAIN has no key that opens a page to its right (D7)" ($under.Count -eq 0 -and @($keys | Where-Object { $_.page -eq 'MAIN' -and $_.a.page -eq 'next' }).Count -eq 0)
Check "D7: LOCK is on QUIT at $($lockK.c),$($lockK.r), grey, with one empty cell between it and SHUT DOWN ($($sdK.c),$($sdK.r)) (a slip of the thumb hits nothing)" ($lockK -and $lockK.role -eq 'grey' -and $lockK.r -eq $sdK.r -and [Math]::Abs($lockK.c - $sdK.c) -eq 2 -and @($keys | Where-Object { $_.page -eq 'QUIT' -and $_.r -eq $lockK.r -and $_.c -eq ([Math]::Min($lockK.c, $sdK.c) + 1) }).Count -eq 0)
$homeKey = $keys | Where-Object { $_.page -eq 'MAIN' -and $_.a.args -eq 'rigon' }; $backs = @($keys | Where-Object { $_.page -ne 'MAIN' -and $_.a.page })
$underBack = @($backs | ForEach-Object { $b = $_; $keys | Where-Object { $_.page -eq 'MAIN' -and $_.c -eq $b.c -and $_.r -eq $b.r } })
Check "EXIT on QUIT is at exitAt (7,3, D1): a doubled EXIT lands on MAIN's $(($underBack | ForEach-Object { $_.name }) -join ' / '), never on HOME (rig-on brings the iRacing app forward)" ($backs.Count -eq 1 -and @($backs | Where-Object { $_.c -ne $L.exitAt[0] -or $_.r -ne $L.exitAt[1] }).Count -eq 0 -and @($underBack | Where-Object { $_.a.args -eq 'rigon' }).Count -eq 0 -and $homeKey)
Check 'the add-on ignores presses for 1.1 s after the deck changes page (screens and opener keys), and AI RACE START leaves only after that' ($plug -match 'const SWITCH_DEAF_MS = 1100;' -and $plug -match 'switchTo\(profile\) \{ switchedAt = performance\.now\(\);' -and $plug -match 'if \(deafNow\(\)\) \{ log\(this\.name' -and $plug -match 'if \(\(keyScreen \|\| isLive\) && deafNow\(\)\)' -and $plug -match 'await sleep\(SWITCH_DEAF_MS\);\s*this\.exit\(\); return;')

Section '5. build-deck.ps1 -Preview reads this file'
$before = @(git -C $root status --porcelain --untracked-files=all | Where-Object { $_ -notmatch ' deck/(keys/|preview-)' })
$o = & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'build-deck.ps1') -Preview 2>&1 | ForEach-Object { "$_" }
$m = [regex]::Match(($o -join "`n"), 'preview written to (\S+)')
Check 'build-deck.ps1 -Preview ran and said where it wrote (no Stream Deck needed)' ($m.Success) ($o -join ' ')
$after = @(git -C $root status --porcelain --untracked-files=all | Where-Object { $_ -notmatch ' deck/(keys/|preview-)' })
Check 'it wrote nothing in the repo outside deck\ (docs\deck\main-preview.png is no longer rewritten)' ((($before | Sort-Object) -join '|') -eq (($after | Sort-Object) -join '|')) ((Compare-Object $before $after | ForEach-Object { $_.InputObject }) -join '; ')
$dir = $m.Groups[1].Value
$tsv = @(); if ($m.Success) { $tsv = @(Get-Content (Join-Path $dir 'layout.tsv') -Encoding UTF8 | ForEach-Object { $f = $_.Split("`t"); [pscustomobject]@{ page = $f[0]; c = [int]$f[1]; r = [int]$f[2]; kind = $f[5]; what = $f[6] } }) }
Check "layout.tsv has every key of layout.json ($($tsv.Count) of $($keys.Count))" ($tsv.Count -eq $keys.Count)
$map = if ($m.Success) { @(Get-Content (Join-Path $dir 'keys.map')) } else { @() }
$phoneOnly = @($L.phoneOnly | ForEach-Object { "$($_.exe)=$($_.args)" })
$wantMap = @(@($exeKeys | ForEach-Object { "$($_.a.exe)=$($_.a.args)" }) + $phoneOnly | Select-Object -Unique)
Check "keys.map is one line per key exe plus the $($phoneOnly.Count) the phone still offers ($($map.Count)): to-the-race and lock in; race-now / spot-up / spot-down / mute-spotter / quit-main2 out, and (F2) the phone's old exes (spotter-tap, vol-up, bb-f5, showcase) out" ($map.Count -eq $wantMap.Count -and @($wantMap | Where-Object { $map -notcontains $_ }).Count -eq 0 -and ($map -contains 'to-the-race=to-the-race') -and ($map -contains 'lock=power lock') -and @($map | Where-Object { $_ -match '^(race-now|spot-up|spot-down|mute-spotter|quit-main2|spotter-tap|vol-up|bb-f5|showcase)=' }).Count -eq 0)
$pages = @($L.pageOrder)
function Lands($p, $dirn) { $i = [array]::IndexOf($pages, $p); if ($dirn -eq 'next') { $i++ } else { $i-- }; if ($i -ge 0 -and $i -lt $pages.Count) { $pages[$i] } else { '(none)' } }
$want = @{ 'MAIN|QUIT' = 'QUIT'; 'QUIT|EXIT' = 'MAIN' }
foreach ($k in @($keys | Where-Object { $_.a.page })) { $id = "$($k.page)|$($k.name)"; Check "$($k.page) $($k.name) ($($k.a.page) page) lands on $(Lands $k.page $k.a.page)" ($want.ContainsKey($id) -and (Lands $k.page $k.a.page) -eq $want[$id]) }
Check 'both page keys are there (MAIN''s QUIT, QUIT''s EXIT; D7: no MORE)' (@($keys | Where-Object { $_.a.page }).Count -eq 2)
$bd = ReadText 'build-deck.ps1'
Check 'build-deck.ps1 draws nothing itself (no System.Drawing) and packages deck\keys\<page>\<c>,<r>.png' ($bd -notmatch 'System\.Drawing|Drawing\.Bitmap' -and $bd -match 'keys\\\$name\\\$pos\.png' -and $bd -match "tools\\deck-render\.ps1")
if ($dir -and (Test-Path $dir)) { Remove-Item -Recurse -Force $dir -ErrorAction SilentlyContinue }

# D1 (2026-12-02): Peter "skip session was removed from my Stream Deck"; the audit's corner trap (top-20 #2) and names (#15)
Section '6. D1: SKIP on MAIN, one safe way-back key at exitAt, LOCK asks first, one word per thing'
$sk = K 'SKIP'; $ttrK = K 'TO RACE'; $rsK = K 'RESTART'
Check "SKIP is on MAIN ($($sk.c),$($sk.r)) and runs skip-session = skip (NEXT SESSION; RACE is a different job)" ($sk -and $sk.a.exe -eq 'skip-session' -and $sk.a.args -eq 'skip' -and $sk.glyph -eq 'skip' -and $glyphs -contains 'skip')
Check "SKIP sits next to RACE / RESTART (touching cells)" ($sk -and (([Math]::Abs($sk.c - $ttrK.c) -le 1 -and [Math]::Abs($sk.r - $ttrK.r) -le 1) -or ([Math]::Abs($sk.c - $rsK.c) -le 1 -and [Math]::Abs($sk.r - $rsK.r) -le 1)))
Check 'skip-session is no longer phone-only, and keys.map has it once' (@($L.phoneOnly | Where-Object { $_.exe -eq 'skip-session' }).Count -eq 0 -and @($map | Where-Object { $_ -eq 'skip-session=skip' }).Count -eq 1)
$skipBody = $ir.Substring($ir.IndexOf('static int CmdSkip()'), 3500)
Check 'the skip command still waits for a rolling car (WaitCarStopped), clicks Next only with iRacing in front and confirms the sim''s dialogs' ($skipBody -match 'WaitCarStopped\("skip"' -and $skipBody -match 'ClickPrevNext\(1, "skip"\)' -and $skipBody -match 'ConfirmDialogs\(advanced, 8000, "skip"\)' -and $ir -match 'case "skip": return CmdSkip\(\);')
$ex = $L.exitAt; $art2 = [regex]::Match($art, "var EXIT = \{ label: \['(\w+)'\], glyph: '(\w+)', role: '(\w+)'")
foreach ($p in @('QUIT')) {
  $at = $keys | Where-Object { $_.page -eq $p -and $_.c -eq $ex[0] -and $_.r -eq $ex[1] }
  Check "$p ${ex}: the way back to MAIN, the same key as every screen's EXIT ($($at.name), $($at.glyph), $($at.role) = keyart EXIT $($art2.Groups[1].Value), $($art2.Groups[2].Value), $($art2.Groups[3].Value))" ($at -and $at.a.page -and $at.name -eq $art2.Groups[1].Value -and $at.glyph -eq $art2.Groups[2].Value -and $at.role -eq $art2.Groups[3].Value)
}
$m73 = $keys | Where-Object { $_.page -eq 'MAIN' -and $_.c -eq $ex[0] -and $_.r -eq $ex[1] }
Check "MAIN ${ex} (where a doubled EXIT lands) is a safe key: $($m73.name) only opens a top-screen page" ($m73 -and $m73.a.screen -eq 'rig' -and $m73.role -ne 'red')
$bad73 = @($keys | Where-Object { $_.c -eq $ex[0] -and $_.r -eq $ex[1] -and ($_.a.plugin -or $_.a.args -match '^(power|quitmain|getout|kids|tow|restartrace|skip|to-the-race|pit)' -or ($_.role -eq 'red' -and -not $_.a.page)) })
Check 'no destructive key at exitAt on any page (no CONFIRM opener, no power / quit / get out / kids / tow / restart / skip, nothing red but EXIT)' ($bad73.Count -eq 0) (($bad73 | ForEach-Object { "$($_.page) $($_.name)" }) -join ', ')
$lk = $keys | Where-Object { $_.name -eq 'LOCK' }
Check "LOCK ($(@($lk).Count) key, $($lk.page) $($lk.c),$($lk.r)) asks first: the CONFIRM screen with what = lock, never a one-press lock key on the deck" (@($lk).Count -eq 1 -and $lk.a.plugin -eq 'confirm' -and $lk.a.what -eq 'lock' -and @($exeKeys | Where-Object { $_.a.args -match '^power ' }).Count -eq 0)
$dg = ReadText 'src\deckguard.cs'; $dashS = ReadText 'dash\src\irdash.cs'
Check 'the add-on asks LOCK? (D3: the key''s words, YES and CANCEL); irdash arms and takes lock like sleep and starts "power lock --confirmed"' ($plug -match "lock: \{ key: \['LOCK'\], ask: 'LOCK\?', glyph: 'lock'" -and $dg -match 'IsPowerCommand\(string c\) \{ return c == "shutdown" \|\| c == "sleep" \|\| c == "lock"; \}' -and $dashS -match 'StartIrdeck\(IRDeck\.DeckGuard\.PowerArgs\(dc\)\)' -and $dg -match 'PowerArgs')   # J1: irdash builds the power command through DeckGuard.PowerArgs (with --key)
$say = ReadText 'src\keymsg.cs'
Check 'one word per thing: the keys say RESTART, SKIP, TO RACE (W30-B), EXIT; the top screen says GETTING IN once the session started over (S2: no "Session restarted"), no "Race restarted", no sentence about QUIT TO MENU' ($rsK.name -eq 'RESTART' -and $sk.name -eq 'SKIP' -and $ttrK.name -eq 'TO RACE' -and $plug -match "text: 'EXIT'" -and $say -match 'RestartGetInSay = "GETTING IN"' -and $say -notmatch '"Session restarted"' -and $say -notmatch 'Race restarted' -and $say -notmatch 'QUIT TO MENU is on LEAVE')

# D3 (2026-12-03, PLAN 7 decision 10): the renames and the QUIT page's two PC keys
Section '7. D3: RACE, QUIT, SHUT DOWN / SLEEP with a gap, SLEEP amber'
$sd = $keys | Where-Object { $_.page -eq 'QUIT' -and $_.a.what -eq 'shutdown' }; $sl = $keys | Where-Object { $_.page -eq 'QUIT' -and $_.a.what -eq 'sleep' }
Check "the QUIT page's PC keys say SHUT DOWN ($($sd.c),$($sd.r)) and SLEEP ($($sl.c),$($sl.r)): no PC on either" ($sd.name -eq 'SHUT DOWN' -and $sl.name -eq 'SLEEP' -and @($keys | Where-Object { $_.name -match '\bPC\b' }).Count -eq 0)
$between = @($keys | Where-Object { $_.page -eq 'QUIT' -and $_.r -eq $sd.r -and $_.c -gt [Math]::Min($sd.c, $sl.c) -and $_.c -lt [Math]::Max($sd.c, $sl.c) })
Check 'one empty cell between SHUT DOWN and SLEEP, on the same row (a slip of the thumb hits nothing)' ($sd.r -eq $sl.r -and [Math]::Abs($sd.c - $sl.c) -eq 2 -and $between.Count -eq 0)
Check 'SHUT DOWN is red, SLEEP amber (a softer end), each its own glyph (power / moon)' ($sd.role -eq 'red' -and $sl.role -eq 'amber' -and $sd.glyph -eq 'power' -and $sl.glyph -eq 'moon')
Check 'MAIN 3,1 says TO RACE, MAIN 7,1 says QUIT (the door to the QUIT page); GET OUT, BEST LAP CAR and EXIT keep their words' ((K 'TO RACE').c -eq 3 -and (K 'TO RACE').r -eq 1 -and (K 'QUIT').c -eq 7 -and (K 'QUIT').a.page -eq 'previous' -and (K 'GET OUT') -and (K 'BEST LAP CAR') -and @($keys | Where-Object { $_.name -eq 'EXIT' }).Count -eq 1)
Check 'no key title says TO THE RACE, LEAVE, SHUT DOWN PC or SLEEP PC any more' (@($keys | Where-Object { $_.name -match '^(TO THE RACE|LEAVE|SHUT DOWN PC|SLEEP PC)$' }).Count -eq 0)
$bdk = ReadText 'build-deck.ps1'
Check 'build-deck.ps1 makes one page id per page of layout.json (no page name written into the script)' ($bdk -match '\$ids = @\{\}; foreach \(\$p in \$L\.pageOrder\) \{ \$ids\[\$p\] = G \}' -and $bdk -notmatch 'LEAVE = G')

"$pass passed, $fail failed"
if ($fail -gt 0) { exit 1 }
