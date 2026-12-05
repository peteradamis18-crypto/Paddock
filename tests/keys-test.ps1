# keys-test (C-32): every Stream Deck key answers, no dead keys.
# Reads the MAIN and QUIT pages (D7: the MORE page is gone) (D3: the LEAVE page is QUIT) (deck v2, 2026-10-23) by running build-deck.ps1 -Preview (it only writes C:\Temp\preview), keys\keys.map,
# deck-intro\plugin.html (FRIENDS, OVERLAYS, MY DRIVE, REPLAY, ANALYSIS, SOUND) and the sources behind them (src\irdeck.cs, dash\src\*.cs).
# No clicks, no sim, nothing is written to Stream Deck. The only live part (section 8) runs real irdeck commands that
# are known to do nothing without a session, plus the new --dry commands, and only when the rig is free.
#   powershell -ExecutionPolicy Bypass -File tests\keys-test.ps1               (full: needs the rig free, writes tests\last\keys.txt)
#   powershell -ExecutionPolicy Bypass -File tests\keys-test.ps1 -StaticOnly   (files only; fine while he races)
#   -Cli <path>   run the dry commands with another irdeck-cli.exe (for example .build\ird\irdeck-cli.exe, a build not deployed yet)
#   -GridOnly     only the MAIN grid against tests\approved\main-grid.tsv, read from deck\layout.json (no build-deck, no key exes: offline)
#   -Approve      writes tests\approved\main-grid.tsv from deck\layout.json's MAIN page and exits; its git diff is the review (W17-D)
# Checked per key: it has a command / handler that really exists, no two keys on a page do the same, every label is at
# most 2 short lines, no key uses `confirm` (v2: every key is one press; a key that ends a session or the PC is only on
# QUIT), a key whose feature is not built is OFF the deck. The table of every key (page, position, command, status) is the end of the output = tests\last\keys.txt.
param([switch]$StaticOnly, [string]$Cli = '', [switch]$GridOnly, [switch]$Approve)
$ErrorActionPreference = 'Continue'
$root = Split-Path -Parent $PSScriptRoot
. (Join-Path $PSScriptRoot 'guard.ps1')
if ($GridOnly -or $Approve) { $StaticOnly = $true }   # files only: fine while he races
if (-not $StaticOnly) { Assert-RigFree }
try { [Diagnostics.Process]::GetCurrentProcess().PriorityClass = 'BelowNormal' } catch { }
$pass = 0; $fail = 0; $warns = 0
$buf = New-Object Collections.Generic.List[string]
function Say($s) { $script:buf.Add([string]$s); Write-Host $s }
function Check($what, $ok, $why) { if ($ok) { $script:pass++; Say "  ok    $what" } else { $script:fail++; Say ("  FAIL  $what" + $(if ($why) { " -> $why" } else { '' })) } }
function Warn($what) { $script:warns++; Say "  warn  $what" }
function Note($what) { Say "  info  $what" }
# tests\last\keys.txt is written here when run by hand; under run-all its output IS that file (the parent redirects into it)
function Save-Out {
  if ($env:PADDOCK_RUN_ALL) { return }
  try { New-Item -ItemType Directory -Force (Join-Path $PSScriptRoot 'last') | Out-Null; [IO.File]::WriteAllLines((Join-Path $PSScriptRoot 'last\keys.txt'), [string[]]$script:buf, (New-Object Text.UTF8Encoding $false)) } catch { }
}
function Section($title) {
  if (-not $StaticOnly) { try { Assert-RigFree -Where $title } catch { Say "$_"; Save-Out; exit 3 } }
  Say $title
}
function ReadText($rel) { [IO.File]::ReadAllText((Join-Path $root $rel), [Text.Encoding]::UTF8) }
function Ascii($s) { ([string]$s).Replace([string][char]0x2212, '-').Replace([string][char]0x00B7, '.').Replace([string][char]0x2605, '*') -replace '[^\x20-\x7E]', '?' }

# ---------------- small parsers ----------------
# the text of a C# method: from its signature to the next member (8-space indent, which is how every member in src\ starts)
function Get-Body($src, $sig) {
  $i = $src.IndexOf($sig); if ($i -lt 0) { return '' }
  $m = [regex]::Match($src.Substring($i + $sig.Length), "\r?\n        (static|// ----)")
  if ($m.Success) { return $src.Substring($i, $sig.Length + $m.Index) }
  return $src.Substring($i)
}
function Case-Labels($body) { @([regex]::Matches($body, 'case "([^"]+)":') | ForEach-Object { $_.Groups[1].Value.ToLowerInvariant() }) }
# split on top-level commas (JavaScript argument lists); quotes and brackets are respected
function Split-Top([string]$s) {
  $parts = New-Object Collections.Generic.List[string]; $depth = 0; $q = ''; $cur = New-Object Text.StringBuilder
  for ($i = 0; $i -lt $s.Length; $i++) {
    $ch = $s[$i]
    if ($q) {
      [void]$cur.Append($ch)
      if ($ch -eq '\') { $i++; if ($i -lt $s.Length) { [void]$cur.Append($s[$i]) } } elseif ([string]$ch -eq $q) { $q = '' }
      continue
    }
    if ($ch -eq "'" -or $ch -eq '"') { $q = [string]$ch; [void]$cur.Append($ch); continue }
    if ('([{'.Contains([string]$ch)) { $depth++ } elseif (')]}'.Contains([string]$ch)) { $depth-- }
    if ($ch -eq ',' -and $depth -eq 0) { $parts.Add($cur.ToString().Trim()); [void]$cur.Clear(); continue }
    [void]$cur.Append($ch)
  }
  $parts.Add($cur.ToString().Trim())
  return ,$parts.ToArray()
}
# every call that starts with $pattern (a regex ending in the opening paren): its index and its argument list
function Get-Calls([string]$text, [string]$pattern) {
  $calls = New-Object Collections.Generic.List[object]
  foreach ($m in [regex]::Matches($text, $pattern)) {
    $start = $m.Index + $m.Length; $depth = 1; $q = ''; $i = $start
    while ($i -lt $text.Length -and $depth -gt 0) {
      $ch = $text[$i]
      if ($q) { if ($ch -eq '\') { $i++ } elseif ([string]$ch -eq $q) { $q = '' } }
      elseif ($ch -eq "'" -or $ch -eq '"') { $q = [string]$ch }
      elseif ($ch -eq '(') { $depth++ } elseif ($ch -eq ')') { $depth-- }
      $i++
    }
    $inner = $text.Substring($start, [Math]::Max(0, $i - 1 - $start))
    $calls.Add([pscustomobject]@{ idx = $m.Index; args = (Split-Top $inner) })
  }
  return $calls.ToArray()   # callers wrap it in @(...)
}
function Lits($s) { @([regex]::Matches([string]$s, "'([^']*)'") | ForEach-Object { $_.Groups[1].Value }) }

Say 'Stream Deck keys test (C-32)'
$irSrc  = ReadText 'src\irdeck.cs'
$irdash = ReadText 'dash\src\irdash.cs'
$plug   = ReadText 'deck-intro\plugin.html'
$inst   = ReadText 'deck-intro\install.ps1'
$table  = New-Object Collections.Generic.List[object]   # page, pos, label, command, status

# ================= the approved MAIN grid (W17-D) =================
# tests\approved\main-grid.tsv: one line per cell (page, col, row, approved word), rows top to bottom, CRLF, UTF-8 without BOM.
# The words are the key labels as the layout table writes them (two lines joined by a space, ASCII). keys-test -Approve rewrites it.
$gridFile = Join-Path $PSScriptRoot 'approved\main-grid.tsv'
function Get-LayoutGrid {   # deck\layout.json's MAIN page, the same words build-deck.ps1 -Preview writes to layout.tsv
  $L = (ReadText 'deck\layout.json') | ConvertFrom-Json
  @($L.pages.MAIN | ForEach-Object {
    $l1 = [string]$_.label[0]; $l2 = if (@($_.label).Count -gt 1) { [string]$_.label[1] } else { '' }
    [pscustomobject]@{ col = [int]$_.c; row = [int]$_.r; word = (Ascii (($l1 + ' ' + $l2).Trim())) }
  } | Sort-Object row, col)
}
function Read-ApprovedGrid {
  $g = [ordered]@{}
  if (-not (Test-Path -LiteralPath $gridFile)) { return $g }
  foreach ($l in [IO.File]::ReadAllLines($gridFile, (New-Object Text.UTF8Encoding $false))) {
    $p = $l.Split("`t"); if ($p.Count -ge 4 -and $p[0] -eq 'MAIN') { $g["$([int]$p[1]),$([int]$p[2])"] = $p[3] }
  }
  return $g
}
# every cell of $keys (col, row, word) against the approved grid; the list of differences, empty when they agree
function Compare-Grid($keys, $approved) {
  $diff = @()
  foreach ($pos in $approved.Keys) {
    $c, $r = $pos.Split(',') | ForEach-Object { [int]$_ }
    $k = $keys | Where-Object { $_.col -eq $c -and $_.row -eq $r } | Select-Object -First 1
    if (-not $k) { $diff += "$pos missing"; continue }
    if ($k.word -ne $approved[$pos]) { $diff += "$pos is '$($k.word)', approved '$($approved[$pos])'" }
  }
  foreach ($k in $keys) { if (-not $approved.Contains("$($k.col),$($k.row)")) { $diff += "$($k.col),$($k.row) '$($k.word)' is not in the approved grid" } }
  return $diff
}
if ($Approve) {
  $old = Read-ApprovedGrid
  $grid = @(Get-LayoutGrid)
  New-Item -ItemType Directory -Force (Split-Path -Parent $gridFile) | Out-Null
  $text = (($grid | ForEach-Object { "MAIN`t$($_.col)`t$($_.row)`t$($_.word)" }) -join "`r`n") + "`r`n"
  [IO.File]::WriteAllText($gridFile, $text, (New-Object Text.UTF8Encoding $false))
  $d = @(Compare-Grid $grid $old)
  Say "approved: $gridFile written from deck\layout.json ($($grid.Count) cells); $($d.Count) cell(s) differ from the file before"
  foreach ($x in $d) { Say "  changed  $x" }
  Say 'review it with git diff tests/approved/main-grid.tsv and commit it with the layout change'
  exit 0
}
if ($GridOnly) {
  Say '1. the MAIN grid only: deck\layout.json against tests\approved\main-grid.tsv (offline)'
  $approvedGrid = Read-ApprovedGrid
  Check "tests\approved\main-grid.tsv exists and has cells ($($approvedGrid.Count))" ($approvedGrid.Count -gt 0) 'run keys-test -Approve'
  $d = @(Compare-Grid @(Get-LayoutGrid) $approvedGrid)
  Check 'MAIN in deck\layout.json is the approved grid, cell by cell' ($d.Count -eq 0) ($d -join '; ')
  $gb = [IO.File]::ReadAllBytes($gridFile)
  $gt = [Text.Encoding]::UTF8.GetString($gb)
  Check 'the grid file is UTF-8 without BOM, CRLF line ends' (-not ($gb.Length -ge 3 -and $gb[0] -eq 0xEF -and $gb[1] -eq 0xBB -and $gb[2] -eq 0xBF) -and $gt.Contains("`r`n") -and ($gt -replace "`r`n", '') -notmatch "`n")
  $bite = [ordered]@{}; foreach ($k in $approvedGrid.Keys) { $bite[$k] = $approvedGrid[$k] }; if ($bite.Contains('0,0')) { $bite['0,0'] = 'NOT A KEY' }
  Check 'bite: a changed word in the approved grid is caught' (@(Compare-Grid @(Get-LayoutGrid) $bite).Count -eq 1)
  Say "$pass passed, $fail failed."
  if ($fail -gt 0) { exit 1 }
  exit 0
}

# ================= 1. the layout =================
Section '1. the layout: build-deck.ps1 -Preview, read back (writes only C:\Temp\preview)'
$prev = ''
$t0 = Get-Date
$o = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'build-deck.ps1') -Preview 2>&1 | ForEach-Object { "$_" }
$rc = $LASTEXITCODE
$pm = [regex]::Match(($o -join ' '), 'preview written to (\S+)')   # W3-4: -Preview no longer rewrites docs\deck\main-preview.png
if ($pm.Success) { $prev = $pm.Groups[1].Value.Trim() }
Check 'build-deck.ps1 -Preview ran and wrote the layout' ($rc -eq 0 -and ($o -join ' ') -match 'preview written' -and (Test-Path "$prev\layout.tsv") -and (Get-Item "$prev\layout.tsv").LastWriteTime -ge $t0.AddSeconds(-2)) ($o -join ' ')
$deck = @()
if (Test-Path "$prev\layout.tsv") {
  foreach ($l in [IO.File]::ReadAllLines("$prev\layout.tsv", [Text.Encoding]::UTF8)) {
    $p = $l.Split("`t"); if ($p.Count -lt 7) { continue }
    $deck += [pscustomobject]@{ page = $p[0]; col = [int]$p[1]; row = [int]$p[2]; t1 = $p[3]; t2 = $p[4]; kind = $p[5]; what = $p[6]; status = ''; label = (Ascii (($p[3] + ' ' + $p[4]).Trim())) }
  }
}
$main = @($deck | Where-Object { $_.page -eq 'MAIN' }); $leave = @($deck | Where-Object { $_.page -eq 'QUIT' })
Check "MAIN has keys ($($main.Count)) and QUIT has keys ($($leave.Count)); no MORE page (D7)" ($main.Count -ge 20 -and $leave.Count -eq 6 -and @($deck | Where-Object { $_.page -eq 'MORE' }).Count -eq 0)
Check 'every key sits inside the 8 x 4 grid, one key per cell' (@($deck | Where-Object { $_.col -lt 0 -or $_.col -gt 7 -or $_.row -lt 0 -or $_.row -gt 3 }).Count -eq 0 -and @($deck | Group-Object { $_.page + ':' + $_.col + ',' + $_.row } | Where-Object { $_.Count -gt 1 }).Count -eq 0)

# MAIN is the approved grid (PLAN 4.6's map, W3-4; W17-D: the cells live in tests\approved\main-grid.tsv, keys-test -Approve rewrites it): same cell, same word
$bad = @(Compare-Grid @($main | ForEach-Object { [pscustomobject]@{ col = $_.col; row = $_.row; word = $(if ($_.kind -eq 'live') { 'live:' + ($_.what -replace '^session-info:', '') } else { $_.label }) } }) (Read-ApprovedGrid))
Check 'MAIN is the approved grid in tests\approved\main-grid.tsv, cell by cell (build-deck''s layout.tsv)' ((Read-ApprovedGrid).Count -gt 0 -and $bad.Count -eq 0) ($bad -join '; ')
$talkSrc = [IO.File]::ReadAllText((Join-Path $root 'src\irdeck.cs'))
$talkK = $main | Where-Object { $_.col -eq 7 -and $_.row -eq 0 } | Select-Object -First 1
Check 'W15-B: TALK is MAIN 7,0, a live add-on key (kind plugin, what live; the talk command stays in irdeck for the CLI)' ($talkK -and $talkK.kind -eq 'plugin' -and $talkK.what -match 'live')
Check 'W13-V2: the talk command asks irdash /api/do?c=talk, has a --dry form, rc 0 on 200, and passes irdash''s refusal word on a 4xx (rc 3 through Refuse)' ($talkSrc.Contains('static int CmdTalk') -and $talkSrc.Contains('case "talk": return CmdTalk') -and $talkSrc.Contains('/api/do?c=talk&a=') -and $talkSrc.Contains('talk " + what + " (dry): irdash answers') -and $talkSrc -match 'return Refuse\("talk " \+ what')
$thanks = $main | Where-Object { $_.col -eq 7 -and $_.row -eq 2 } | Select-Object -First 1
Check 'D7: THANKS is MAIN 7,2 and runs say-thanks (the MORE page is gone)' ($thanks -and $thanks.label -eq 'THANKS' -and $thanks.what -eq 'say-thanks=chat say Thanks!')

# QUIT (was LEAVE): the page before MAIN. Opening it is the check, so the keys that end things are one press here.
$leaveWant = [ordered]@{ '7,3' = 'EXIT'; '3,1' = 'QUIT TO MENU'; '4,1' = 'QUIT TO MENU'; '3,3' = 'SHUT DOWN'; '5,3' = 'SLEEP'; '1,3' = 'LOCK' }   # D1: EXIT at 7,3; the PC keys off the corner; D3: one empty key between them; D7: LOCK came from MORE (one empty key before SHUT DOWN)
$bad = @()
foreach ($pos in $leaveWant.Keys) {
  $c, $r = $pos.Split(',') | ForEach-Object { [int]$_ }
  $k = $leave | Where-Object { $_.col -eq $c -and $_.row -eq $r } | Select-Object -First 1
  if (-not $k) { $bad += "$pos missing"; continue }
  if ($k.label -ne $leaveWant[$pos]) { $bad += "$pos is '$($k.label)', wanted '$($leaveWant[$pos])'" }
}
foreach ($k in $leave) { if (-not $leaveWant.Contains("$($k.col),$($k.row)")) { $bad += "$($k.col),$($k.row) '$($k.label)' is not on the QUIT plan" } }
Check 'QUIT is the planned page, cell by cell (EXIT, QUIT TO MENU twice as wide, SHUT DOWN, LOCK, SLEEP)' ($bad.Count -eq 0) ($bad -join '; ')
function Leave-At($c, $r) { $leave | Where-Object { $_.col -eq $c -and $_.row -eq $r } | Select-Object -First 1 }
Check 'QUIT: EXIT at 7,3 is "next page" (back to MAIN; a doubled press lands on RIG, not HOME); QUIT TO MENU at 3,1 and 4,1 is ONE exe (quit-main); SHUT DOWN 3,3 and SLEEP 5,3 open the Confirm screen (W0-1, D1, D3)' ((Leave-At 7 3).kind -eq 'page' -and (Leave-At 7 3).what -eq 'next' -and (Leave-At 3 1).what -eq 'quit-main=quitmain' -and (Leave-At 4 1).what -eq 'quit-main=quitmain' -and (Leave-At 3 3).kind -eq 'plugin' -and (Leave-At 3 3).what -eq 'com.peter.rigintro.confirm' -and (Leave-At 5 3).kind -eq 'plugin' -and (Leave-At 5 3).what -eq 'com.peter.rigintro.confirm')
$moreLock = Leave-At 1 3
Check 'QUIT: LOCK at 1,3 opens the Confirm screen (D1: no one-press lock; D7: it moved here from MORE, two cells from SHUT DOWN)' ($moreLock.kind -eq 'plugin' -and $moreLock.what -eq 'com.peter.rigintro.confirm')
Check 'MAIN has a QUIT key (previous page) and no key to a next page; QUIT has an EXIT key (next page) (D7: no MORE)' (@($main | Where-Object { $_.kind -eq 'page' -and $_.what -eq 'previous' -and $_.label -eq 'QUIT' }).Count -eq 1 -and @($main | Where-Object { $_.kind -eq 'page' -and $_.what -eq 'next' }).Count -eq 0 -and @($leave | Where-Object { $_.kind -eq 'page' -and $_.what -eq 'next' }).Count -eq 1)
Check 'every key on the device is drawn on MAIN.png / QUIT.png (D7: no MORE.png)' ((Test-Path "$prev\MAIN.png") -and -not (Test-Path "$prev\MORE.png") -and (Test-Path "$prev\QUIT.png") -and (Get-Item "$prev\MAIN.png").LastWriteTime -ge $t0.AddSeconds(-2))
# page order in the profile: QUIT, MAIN (a page key moves one step; the profile opens on MAIN)
$bp = (ReadText 'build-deck.ps1')
Check 'the profile manifest lists the pages in deck\layout.json''s order (QUIT, MAIN) and opens on MAIN' ($bp.Contains('Pages = @($L.pageOrder | ForEach-Object { $ids[$_] })') -and $bp.Contains('Current = $ids.MAIN; Default = $ids.dflt') -and $bp.Contains('foreach ($p in $L.pageOrder) { Write-Page $p }') -and (((ReadText 'deck\layout.json') | ConvertFrom-Json).pageOrder -join ',') -eq 'QUIT,MAIN')

# Stream Deck's Default page is its own hidden empty page, never a listed one (MAIN as Default = "Failed to map default page", then MAIN pruned)
Check 'the Default page is a separate empty page, not MAIN or any listed page' ($bp -match '\$ids\.dflt = G' -and $bp -match 'Profiles\\\$\(\$ids\.dflt\.ToUpper\(\)\)\\manifest\.json.{0,10}\{"Controllers":\[\{"Actions":null' -and $bp -notmatch 'Default = \$ids\.(main|more|leave)')

# the irdash watchdog restarted a closed Stream Deck mid-build and it deleted the half-written MAIN (2026-10-23): the build holds a lock
$wd = (ReadText 'dash\src\irdash.cs'); $dr = (ReadText 'tools\deck-refresh.ps1')
Check 'the watchdog leaves Stream Deck closed while build-deck / deck-refresh hold dash\deck-build.lock' ($wd -match 'deck-build\.lock' -and $wd -match 'else if \(DeckWatch\.Building\(\)\) deckMissingSince = now' -and $bp -match 'dash\\deck-build\.lock' -and $dr -match 'dash\\deck-build\.lock' -and $dr -match 'finally \{ Remove-Item -LiteralPath \$buildLock')

# ================= 2. what each kind of key points at =================
Section '2. every key has a command or handler, and it exists'
$verbs = Case-Labels ($irSrc.Substring($irSrc.IndexOf('static int Run(string[] a)'), 6000))
$pitToggles = Case-Labels (Get-Body $irSrc 'static int CmdPitToggle(string[] a)')
$mediaCmds  = Case-Labels (Get-Body $irSrc 'static int CmdMedia(string[] a)')
$chatCmds   = Case-Labels (Get-Body $irSrc 'static int CmdChat(string[] a)')
$powerCmds  = Case-Labels (Get-Body $irSrc 'static int CmdPower(string[] a)')
$pitNames   = @([regex]::Matches((Get-Body $irSrc 'static readonly Dictionary<string, int> PitCmd'), '\{"(\w+)",\d+\}') | ForEach-Object { $_.Groups[1].Value })
$keyNames   = (Case-Labels (Get-Body $irSrc 'static bool KeyCode(string n')) | ForEach-Object { $_ }
Check 'src\irdeck.cs: the command switch, pit toggles, media, chat, power and key names were all read' ($verbs.Count -gt 25 -and $pitToggles.Count -ge 3 -and $mediaCmds.Count -ge 5 -and $chatCmds.Count -ge 4 -and $powerCmds.Count -ge 3 -and $pitNames.Count -ge 10 -and $keyNames.Count -ge 20) "verbs $($verbs.Count) pit $($pitToggles.Count) media $($mediaCmds.Count) chat $($chatCmds.Count) power $($powerCmds.Count) pitnames $($pitNames.Count) keys $($keyNames.Count)"

# what irdash accepts from the deck (/api/do): the command sets of each module, Guest.Do's switch, Tv view and Nav
$handled = @{}
foreach ($f in 'replay', 'overlays', 'mydrive', 'gallery', 'perf', 'vault', 'official', 'sound', 'ac') {
  $m = [regex]::Match((ReadText "dash\src\$f.cs"), '(?s)HashSet<string>\s+Commands\s*=\s*new HashSet<string>\s*\{(.*?)\};')
  foreach ($x in [regex]::Matches($m.Groups[1].Value, '"([A-Za-z0-9_-]+)"')) { $handled[$x.Groups[1].Value] = $f }
}
# the workbench's deck commands are /api/do?c=wb-<name>: its Allowed list (dash\src\workbench.cs)
$wbm = [regex]::Match((ReadText 'dash\src\workbench.cs'), '(?s)string\[\] Allowed\s*=\s*\{(.*?)\};')
foreach ($x in [regex]::Matches($wbm.Groups[1].Value, '"([a-z\-]+)"')) { $handled['wb-' + $x.Groups[1].Value] = 'workbench' }
# W4-9: library.cs (the RACES commands racetrash, raceundo, raceempty, racefree, raceshare, ytsignin, ytprivacy, yttemplate, racetalk, racetalkstop) has a multi-line Handles(); ytsignin is accepted here and at runtime answers a plain refusal (409, "set up YouTube first") while Peter's Google/YouTube setup is deferred ("Later"): that is the right answer, not a missing command, and it is not called from this test (it would open a browser)
$lh = [regex]::Match((ReadText 'dash\src\library.cs'), '(?s)public static bool Handles\(string c\)\s*\{\s*return(.*?);')
foreach ($x in [regex]::Matches($lh.Groups[1].Value, 'c == "(\w+)"')) { $handled[$x.Groups[1].Value] = 'library' }
foreach ($f in 'irdash', 'data', 'ailevel') {   # ailevel: the AI RACE screen's level row and START (W3-4)
  foreach ($l in ((ReadText "dash\src\$f.cs") -split "`n")) { if ($l -match 'public static bool Handles\(string c\) \{ return c ==') { foreach ($x in [regex]::Matches($l, 'c == "(\w+)"')) { $handled[$x.Groups[1].Value] = $f } } }
}
$gi = $irdash.IndexOf('A press on the Stream Deck friends screen'); $gj = $irdash.IndexOf('default: return false;', $gi)
$guestCmds = @(); if ($gi -gt 0 -and $gj -gt $gi) { $guestCmds = Case-Labels $irdash.Substring($gi, $gj - $gi) }
foreach ($g in $guestCmds) { if (-not $handled.ContainsKey($g)) { $handled[$g] = 'guest' } }
Check "irdash's accepted deck commands were read ($($handled.Count) of them, $($guestCmds.Count) from the friends switch)" ($handled.Count -gt 60 -and $guestCmds.Count -ge 15 -and $handled.ContainsKey('vkkeep'))   # tvview went with W0-4

# Deck aliases irdash rewrites before dispatch in /api/do (2026-10-18: `if (dc == "vault") dc = "vkopen";`).
foreach ($x in [regex]::Matches($irdash, 'if \(dc == "(\w+)"\) dc = "(\w+)";')) { if ($handled.ContainsKey($x.Groups[2].Value)) { $handled[$x.Groups[1].Value] = 'alias of ' + $x.Groups[2].Value } }
# Commands a key may name before irdash wires them (marked PENDING, not dead). None left: REVIEW and VAULT were wired 2026-10-18.
$pending = @{}

function Split-Cmd([string]$s) { @([regex]::Matches($s, '"[^"]*"|\S+') | ForEach-Object { $_.Value.Trim('"') }) }
# $null = fine, else the reason. The same forms the real commands take (src\irdeck.cs).
function Test-IrCommand([string]$line) {
  $t = @(Split-Cmd $line)
  if ($t.Count -eq 0) { return 'empty command' }
  $v = $t[0].ToLowerInvariant()
  if ($script:verbs -notcontains $v) { return "irdeck has no command '$v'" }
  switch ($v) {
    'confirm'   { if ($t.Count -lt 3) { return 'confirm needs an id and a command' }; return (Test-IrCommand ($t[2..($t.Count - 1)] -join ' ')) }
    'startlast' { if ($t.Count -lt 2 -or @('td', 'ai') -notcontains $t[1].ToLowerInvariant()) { return 'startlast needs td or ai' } }
    'pittoggle' { if ($t.Count -lt 2 -or $script:pitToggles -notcontains $t[1].ToLowerInvariant()) { return "pittoggle '$($t[1])' is not tires|fr|ws" } }
    'pit'       { if ($t.Count -lt 2 -or ($script:pitNames -notcontains $t[1].ToLowerInvariant() -and @('fuel+', 'fuel-', 'fuelset', 't', 'l', 'r') -notcontains $t[1].ToLowerInvariant())) { return "pit '$($t[1])' is not a pit command" } }
    'chat'      { if ($t.Count -lt 2 -or $script:chatCmds -notcontains $t[1].ToLowerInvariant()) { return "chat '$($t[1])' is not a chat command" }; if ($t[1] -eq 'say' -and $t.Count -lt 3) { return 'chat say needs text' } }
    'media'     { if ($t.Count -lt 2 -or $script:mediaCmds -notcontains $t[1].ToLowerInvariant()) { return "media '$($t[1])' is not a media command" } }
    'power'     { if ($t.Count -lt 2 -or $script:powerCmds -notcontains $t[1].ToLowerInvariant()) { return "power '$($t[1])' is not a power command" } }
    'appvol'    { if ($t.Count -ge 3 -and $t[1].ToLowerInvariant() -eq 'mute') { if ($t[2] -notmatch '^[A-Za-z0-9_]+$') { return 'appvol mute needs spotter or a program name' } }   # MUTE SPOTTER: appvol mute <spotter|program>
                  elseif ($t.Count -lt 3 -or @('game', 'music', 'spotter') -notcontains $t[1].ToLowerInvariant() -or $t[2] -notmatch '^[+-]\d+$') { return 'appvol needs game|music and a step like +10, or mute spotter' } }
    'dash'      { if ($t.Count -lt 2) { return 'dash needs a command' }
                  $dc = $t[1].ToLowerInvariant()
                  if (-not $script:handled.ContainsKey($dc)) {
                    if ($script:pending.ContainsKey($dc)) { return 'pending: ' + $script:pending[$dc] }
                    return "irdash does not accept '$dc' from the deck"
                  } }
    'key' {
      $combo = @($t[1..($t.Count - 1)] | Where-Object { $_ -notlike '--*' })
      if ($combo.Count -ne 1) { return 'key needs one combo like ctrl+[' }
      foreach ($part in $combo[0].ToLowerInvariant().Split('+')) {
        $okp = ($part -match '^[a-z0-9]$') -or ($part -match '^f([1-9]|1[0-2])$') -or ($script:keyNames -contains $part)
        if (-not $okp) { return "unknown key '$part'" }
      }
    }
  }
  return $null
}

$plugActions = @([regex]::Matches($inst, 'UUID = "\$uuid\.(\w+)"') | ForEach-Object { $_.Groups[1].Value })
$plugScreens = @(); $sm = [regex]::Match($plug, 'const SCREENS = \{([^}]*)\}'); if ($sm.Success) { $plugScreens = @([regex]::Matches($sm.Groups[1].Value, '(\w+):') | ForEach-Object { $_.Groups[1].Value }) }
$uuidBase = [regex]::Match($inst, "\`$uuid\s*=\s*'([^']+)'").Groups[1].Value
Check "the add-on's id matches in install.ps1 and plugin.html, and it has the screens $($plugScreens -join ', ')" ($uuidBase -ne '' -and $plug.Contains("const UUID = '$uuidBase'") -and $plugScreens.Count -ge 4) "uuid '$uuidBase', screens '$($plugScreens -join ',')'"
$sessionModes = @()
$sessHtml = Join-Path $env:APPDATA 'Elgato\StreamDeck\Plugins\com.iracedeck.sd.core.sdPlugin\ui\session-info.html'
if (Test-Path $sessHtml) { $sessionModes = @([regex]::Matches([IO.File]::ReadAllText($sessHtml), 'value="([a-z\-]+)"') | ForEach-Object { $_.Groups[1].Value }) } else { Note 'the iRaceDeck plugin is not installed here: the live key modes are not checked against it' }

$bad = @()
foreach ($k in $deck) {
  $why = $null
  switch ($k.kind) {
    'key' {
      $line = ($k.what -split '=', 2)[1]
      $why = Test-IrCommand $line
      if (-not $why -and $line -match '(^|\s)(startlast|appvol|dash)\s') { }   # their --dry forms are run in section 8
    }
    'plugin' {
      $name = ($k.what -replace "^$([regex]::Escape($uuidBase))\.", '')
      if ($k.what -notlike "$uuidBase.*") { $why = "plugin id '$($k.what)' is not this add-on's" }
      elseif ($plugActions -notcontains $name) { $why = "install.ps1 has no action '$name'" }
      elseif ($plugScreens -notcontains $name -and -not ($name -eq 'live' -and $plug -match 'const LIVE_WHAT = \{')) { $why = "plugin.html has no screen '$name'" }   # D3: live = VOL -, VOL +, SPOTTER
    }
    'page' { if (@('next', 'previous') -notcontains $k.what) { $why = "page '$($k.what)'" } }
    'live' {
      $mode = $k.what -replace '^session-info:', ''
      if ($sessionModes.Count -gt 0 -and $sessionModes -notcontains $mode) { $why = "the iRaceDeck plugin has no Session Info mode '$mode'" }
    }
    'later' { }
    default { $why = "unknown kind '$($k.kind)'" }
  }
  if ($k.kind -eq 'later') { $k.status = 'OFF THE DECK: ' + $k.what }
  elseif ($why -like 'pending: *') { $k.status = 'PENDING: ' + $why.Substring(9) }
  elseif ($why) { $k.status = 'FAIL: ' + $why; $bad += "$($k.page) $($k.col),$($k.row) $($k.label): $why" }
  else { $k.status = 'ok' }
}
Check 'every key on MAIN and QUIT resolves to a real irdeck command, add-on screen, page switch or live mode' ($bad.Count -eq 0) ($bad -join '; ')
$later = @($deck | Where-Object { $_.kind -eq 'later' })
Check "keys whose feature is not built are marked Later, so they stay OFF the device ($($later.Count): $((($later | ForEach-Object { $_.label }) -join ', ')))" ($later.Count -eq 0)   # nothing is waiting for a feature: INSTANT REPLAY was dropped (2026-10-23), every key on the device does something
Check 'build-deck.ps1 leaves a key off the real deck when the INSTALLED add-on lacks its action (no dead key; -Preview shows the plan)' ($bp -match 'function ActionOn\(\$name\) \{ \$Preview -or' -and $bp -match 'if \(-not \(ActionOn \$an\)\)')

# the lead's requirements, one by one
$deckKeys = @($deck | Where-Object { $_.kind -eq 'key' })
function Cmd-Of($label) { $k = $deckKeys | Where-Object { $_.label -like $label } | Select-Object -First 1; if ($k) { return ($k.what -split '=', 2)[1] } return '' }
Check 'RESET CAR runs tow, which waits for the car to stop (C-26)' ((Cmd-Of 'RESET CAR*') -eq 'tow' -and $irSrc -match 'TowWaitLive\(ref inCar, ref speed\)' -and $irSrc -match 'TowLimitMs')
# D3: VOL - / VOL + and SPOTTER are the add-on's live keys on the deck (they show the level); their key exes stay in keys.map for the phone
$kmap = if ($prev -and (Test-Path "$prev\keys.map")) { @(Get-Content "$prev\keys.map") } else { @() }
function Map-Of($exe) { $l = $kmap | Where-Object { $_ -like "$exe=*" } | Select-Object -First 1; if ($l) { return ($l -split '=', 2)[1] } return '' }
Check 'VOL -, VOL + and SPOTTER are the add-on''s live keys on MAIN (D3)' (@($main | Where-Object { $_.kind -eq 'plugin' -and $_.what -eq 'com.peter.rigintro.live' -and $_.label -match '^(VOL [-+]|SPOTTER)$' }).Count -eq 3)
$vd = (Map-Of 'vol-down'), (Map-Of 'vol-up')
Check 'VOL - / VOL + left keys.map with F2 (the deck''s live keys and the phone send irdash''s sound command sndvol sim:-5 / sim:+5); irdeck''s game volume still covers the sim and its menu, never CrewChief' ($vd[0] -eq '' -and $vd[1] -eq '' -and (Get-Content (Join-Path $root 'deck-intro\plugin.html') -Raw) -match "'vol-down': \{ item: 'sim', cmd: 'sndvol', arg: 'sim:-5'" -and (Get-Content (Join-Path $root 'dash\src\sound.cs') -Raw) -match 'case "sndvol":' -and (Get-Body $irSrc 'static int CmdAppVol(string[] a)') -match '"iRacingSim64DX11", "iRacingUI" }')
# deck v2 (2026-10-23): every key is one press from any state. Their behaviour is tested in tests\deck-behaviour-test.ps1;
# here each key must point at the right command.
Check 'DRIVE is GET IN = smart (any state: with no sim it starts the last drive), GET OUT is getout (waits for the car)' ((Cmd-Of 'DRIVE') -eq 'smart' -and (Cmd-Of 'GET OUT') -eq 'getout' -and $irSrc -match 'case "mydrive"' -and (Get-Body $irSrc 'static int SmartGetIn()') -match 'MdStart')
Check 'RESTART is restartrace; RACE (W3-4 TO THE RACE, D3 RACE) is to-the-race, one press for what NEXT SESSION and RACE NOW did' ((Cmd-Of 'RESTART') -eq 'restartrace' -and (Cmd-Of 'TO RACE') -eq 'to-the-race' -and $irSrc -match 'case "restartrace"' -and $irSrc -match 'case "to-the-race"' -and $irSrc -match 'case "racenow"' -and $irSrc -match 'case "skip"')
Check 'spotter-tap left keys.map with F2 (SPOTTER on the deck and the phone send sndmute spotter); irdeck mutes only CrewChief''s own mixer entry' ((Map-Of 'spotter-tap') -eq '' -and (Get-Content (Join-Path $root 'deck-intro\plugin.html') -Raw) -match "spotter: \{ item: 'spotter', cmd: 'sndmute', arg: 'spotter'" -and (Get-Content (Join-Path $root 'dash\src\sound.cs') -Raw) -match 'case "sndmute":' -and $irSrc -match 'static int AppMuteToggle\(string who\)' -and $irSrc -match 'who\.Equals\("spotter"[^)]*\) \? "CrewChiefV4"')
Check 'KIDS (5,0) is the kids command; HOME (0,0) is the second key of the unlock' ((Cmd-Of 'KIDS') -eq 'kids' -and @($main | Where-Object { $_.col -eq 5 -and $_.row -eq 0 -and $_.label -eq 'KIDS' }).Count -eq 1 -and $irSrc -match 'case "kids"')
# dash\irdash.ini is the rig's own settings file, not in git (a builder's worktree has none): the vault=1 part is checked only where it exists
$iniPath = Join-Path $root 'dash\irdash.ini'; $ini = if (Test-Path -LiteralPath $iniPath) { ReadText 'dash\irdash.ini' } else { $null }
# KEEP LAP / SAVE / TV left the deck in v2. Their irdash commands stay (the Vault and the phone still use them).
Check 'irdash still accepts vkkeep and recsave (the Vault is on, vault=1 where irdash.ini exists), although no deck key sends them now' ($handled['vkkeep'] -eq 'vault' -and $handled['recsave'] -eq 'vault' -and ($null -eq $ini -or $ini -match '(?m)^\s*vault\s*=\s*1'))
Check 'the practice loop and PAUSE: SAVE SPOT is spot save, BACK TO SPOT is spot back, BEST LAP CAR (was GHOST) is Ctrl+C (iRacing reference car), PAUSE is pause' ((Cmd-Of 'SAVE SPOT') -eq 'spot save' -and (Cmd-Of 'BACK TO SPOT') -eq 'spot back' -and (Cmd-Of 'BEST LAP CAR') -eq 'key --sim ctrl+c' -and (Cmd-Of 'PAUSE') -eq 'pause' -and $irSrc -match 'case "spot"' -and $irSrc -match 'case "pause"')
Check 'the dead keys are gone: LAPS TO EMPTY, POSITION, INCIDENTS, INSTANT REPLAY, and RELATIVE is not on MAIN' (@($main | Where-Object { $_.label -match 'LAPS TO|POSITION|INCIDENTS|INSTANT|RELATIVE' }).Count -eq 0)   # D3: VOL and SPOTTER are live add-on keys on MAIN by design
Check 'KEEP LAP, SAVE, TV, TEST DRIVE, MY DRIVE, SKIP SESSION are no longer keys on any page (QUIT is the door to the QUIT page since D3)' (@($deck | Where-Object { $_.label -in 'KEEP LAP', 'SAVE', 'TV', 'TEST DRIVE', 'MY DRIVE', 'SKIP SESSION' }).Count -eq 0)
Check 'HOME is a real command and sits at 0,0 (the up key on every screen)' ((Cmd-Of 'HOME*') -eq 'rigon' -and @($main | Where-Object { $_.col -eq 0 -and $_.row -eq 0 -and $_.label -like 'HOME*' }).Count -eq 1)
Check 'AI RACE opens the one AI RACE screen (W3-4: car / track / level / START); its START sends ailevel start, which runs airace start (J1: with --key ai-race, so it speaks)' (@($deck | Where-Object { $_.label -eq 'AI RACE' -and $_.kind -eq 'plugin' -and $_.what -eq "$uuidBase.mydrive" }).Count -eq 1 -and $plug -match "sendCmd\('/api/do\?c=ailevel&a=start'\)" -and (ReadText 'dash\src\ailevel.cs') -match '"--key ai-race airace start"' -and $irSrc -match 'case "airace"')
# DK-2b (Peter): OFFICIAL and CAR TRACK. OFFICIAL runs the `official` command irdeck already has (K-03 builds the on-deck
# screen later; not PENDING, the command exists). CAR TRACK reuses the MY DRIVE key, whose home screen IS the car/track step
# (plugin.html MyDrive.open resets to it; there is no deeper step to open), so it changes the car & track AI RACE / TEST DRIVE use.
Check 'OFFICIAL (DK-2b) runs the official command irdeck has (D5: an add-on key that paints the race countdown; its press runs keys\official.exe through irdash, kept in keys.map)' (@($deck | Where-Object { $_.label -eq 'OFFICIAL' -and $_.kind -eq 'plugin' -and $_.what -eq "$uuidBase.official" }).Count -eq 1 -and (Map-Of 'official') -eq 'official' -and $plug.Contains("'/api/do?c=key&a=official'") -and $irSrc -match 'case "official"')
# 2026-10-18 audit: plain `official` (no arguments, which is what the key sends) printed a usage line and returned 1 = a dead key. It must open the Official page.
$ofBody = Get-Body (ReadText 'src\official.cs') 'static int CmdOfficial(string[] a)'
Check 'OFFICIAL with no arguments opens the Official page (CmdNav), it does not just print usage' ($ofBody -match '(?s)a\.Length == 0\)\s*\{.*?CmdNav\(new string\[\] \{ "--button", "Official" \}\)' -and $ofBody -notmatch 'if \(a\.Length == 0\) \{ Log\("official: list')
Check 'AI LEVEL and CAR TRACK are no keys any more (folded into AI RACE)' (@($deck | Where-Object { $_.label -match '^(AI LEVEL|CAR TRACK|LAST DRIVE)$' }).Count -eq 0)
Check 'REVIEW opens the add-on''s REVIEW screen and the top screen''s REVIEW page (D4: /api/nav?to=review, which irdash accepts)' (@($main | Where-Object { $_.label -eq 'REVIEW' -and $_.kind -eq 'plugin' -and $_.what -eq 'com.peter.rigintro.review' }).Count -eq 1 -and (Get-Content (Join-Path $root 'deck-intro\plugin.html') -Raw) -match "sendCmd\('/api/nav\?to=review'\)")
Check 'VAULT and ANALYSIS have no key (W3-4: the top screen''s REVIEW door has them); RIG opens the top screen''s RIG page' (@($deck | Where-Object { $_.label -match '^(VAULT|ANALYSIS)$' }).Count -eq 0 -and @($deck | Where-Object { $_.label -eq 'RIG' -and $_.what -eq "$uuidBase.rig" }).Count -eq 1)
Check 'no key carries a static on / off subtitle (live state is drawn by the add-on, DK-4)' (@($deck | Where-Object { $_.t2 -match '(?i)\bon\s*/\s*off\b' }).Count -eq 0)

# ================= 3. the old keys.map still works =================
Section '3. keys\keys.map (the layout on the device today) still resolves'
$mapFile = Join-Path $root 'keys\keys.map'
if (-not (Test-Path $mapFile)) { Note 'no keys\keys.map here (a fresh checkout or worktree: build-deck.ps1 writes it); section 3 checks the plan only'; [IO.File]::WriteAllText(($mapFile = Join-Path $env:TEMP ('keys-test-empty-' + $PID + '.map')), '') }
$deployed = [ordered]@{}
foreach ($l in [IO.File]::ReadAllLines($mapFile)) { $i = $l.IndexOf('='); if ($i -gt 0) { $deployed[$l.Substring(0, $i).Trim()] = $l.Substring($i + 1) } }
$bad = @(); $pend = @(); foreach ($n in $deployed.Keys) { $w = Test-IrCommand $deployed[$n]; if ($w -like 'pending: *') { $pend += $n } elseif ($w) { $bad += "$n = $($deployed[$n]): $w" } }
Check "all $($deployed.Count) lines of keys.map are irdeck commands that exist" ($bad.Count -eq 0) ($bad -join '; ')
if ($pend.Count -gt 0) { Note "PENDING (DK-5 wires the top-screen command): $($pend -join ', ')" }
$plan = [ordered]@{}
foreach ($l in [IO.File]::ReadAllLines("$prev\keys.map")) { $i = $l.IndexOf('='); if ($i -gt 0) { $plan[$l.Substring(0, $i).Trim()] = $l.Substring($i + 1) } }
# -Preview only records the plan; the lead's real build-deck.ps1 run writes the one exe per key. A name that is not in
# the plan is stale (a bug); a new key's missing exe waits for that run.
$noExe = @($deployed.Keys | Where-Object { -not (Test-Path (Join-Path $root "keys\$_.exe")) })
$noExeOther = @($noExe | Where-Object { -not $plan.Contains($_) })
Check 'each key in keys.map has its exe, or a plan entry the lead''s real build writes' ($noExeOther.Count -eq 0) ($noExeOther -join ', ')
$noExeNew = @($noExe | Where-Object { $plan.Contains($_) })
if ($noExeNew.Count -gt 0) { Note "PENDING (lead): the real build-deck.ps1 run writes these keys\ exes: $($noExeNew -join ', ')" }
$phoneOnly = @(((ReadText 'deck\layout.json') | ConvertFrom-Json).phoneOnly)
$deckExes = @($deckKeys | ForEach-Object { ($_.what -split '=', 2)[0] } | Select-Object -Unique)
Check "the plan has one exe name per command key, plus the $($phoneOnly.Count) the phone still offers ($($plan.Count) names; QUIT TO MENU is one exe over two cells)" ($plan.Count -eq $deckExes.Count + $phoneOnly.Count)
$changed = @($plan.Keys | Where-Object { -not $deployed.Contains($_) -or $deployed[$_] -ne $plan[$_] })
$gone = @($deployed.Keys | Where-Object { -not $plan.Contains($_) })
Note "keys.map on the device differs from the plan in $($changed.Count) key(s) and has $($gone.Count) key(s) the plan drops: the real build-deck.ps1 run writes the new map (lead + Peter)"

# ================= 4. no duplicates, short labels, x2 =================
Section '4. no two keys on a page do the same thing; labels are at most 2 short lines; no x2 / confirm keys'
$sig = @{}
foreach ($k in $deck) {
  # a plugin key's label is part of its identity: DK-2b's CAR TRACK deliberately opens the same MY DRIVE screen (its car/track
  # step), so two plugin keys may share an action UUID while being different keys with different jobs.
  $s = if ($k.kind -eq 'key') { (($k.what -split '=', 2)[1]).ToLowerInvariant() -replace '^confirm \S+ ', '' }
       elseif ($k.kind -eq 'plugin') { 'plugin:' + $k.what + ' / ' + $k.t1 }
       else { $k.kind + ':' + $k.what }
  $k | Add-Member -NotePropertyName sig -NotePropertyValue $s -Force
}
foreach ($pg in 'MAIN') {
  $d = @($deck | Where-Object { $_.page -eq $pg -and $_.kind -ne 'later' } | Group-Object sig | Where-Object { $_.Count -gt 1 })
  Check "$pg : no two keys do the same thing" ($d.Count -eq 0) (($d | ForEach-Object { $_.Name }) -join '; ')
}
# QUIT has two QUIT TO MENU cells on purpose (one key, twice as wide a target): that pair is the only repeat allowed
$d = @($deck | Where-Object { $_.page -eq 'QUIT' -and $_.kind -ne 'later' } | Group-Object sig | Where-Object { $_.Count -gt 1 -and $_.Name -ne 'quitmain' })
Check 'QUIT : no two keys do the same thing (except the double-width QUIT TO MENU pair)' ($d.Count -eq 0 -and @($leave | Where-Object { $_.sig -eq 'quitmain' }).Count -eq 2) (($d | ForEach-Object { $_.Name }) -join '; ')
# a command on two different pages is a duplicate; two cells of one page (QUIT TO MENU) are one key.
# KIDS is the one key on two pages on purpose: Peter wants it on LEAVE (now QUIT) too (2026-10-23, handing the rig over is a way of leaving)
$both = @($deck | Where-Object { $_.kind -ne 'later' -and $_.kind -ne 'page' } | Group-Object sig | Where-Object { $_.Name -ne 'kids' -and @($_.Group | Select-Object -ExpandProperty page -Unique).Count -gt 1 })
Check 'no key is on more than one of MAIN and QUIT' ($both.Count -eq 0) (($both | ForEach-Object { $_.Name }) -join '; ')
$bad = @($deck | Where-Object { $_.t1 -eq '' -and $_.kind -ne 'page' })
Check 'every key has a label' ($bad.Count -eq 0) (($bad | ForEach-Object { "$($_.page) $($_.col),$($_.row)" }) -join '; ')
$bad = @($deck | Where-Object { (Ascii $_.t1).Length -gt 16 -or (Ascii $_.t2).Length -gt 16 -or $_.t1 -match '[\r\n]' -or $_.t2 -match '[\r\n]' })
Check 'every label is 2 lines at most, each 16 characters or fewer' ($bad.Count -eq 0) (($bad | ForEach-Object { "$($_.label)" }) -join '; ')
# every word on a key follows docs\COPY-RULES.md (the same banned table copy-audit-test.ps1 uses)
$labelBanned = [ordered]@{
  'addresses him'    = "(?i)\byou(?:r|rs|rself|'re|'ve|'ll)\b"
  'greeting'         = '(?i)\bgood (?:morning|afternoon|evening|night)\b|\bwelcome\b|\bready when\b|\bwhen you\b|\bhello\b'
  'filler word'      = "(?i)\b(?:just|simply|quietly|let's|here's|insights?|journey|stories|story|by itself|automatically)\b"
  'exclamation'      = '[A-Za-z0-9\)\]]!(?:\s|$|["''<])'
  'dash aside'       = "\u2014| - "
  'emoji'            = '[\u2600-\u2604\u2607-\u27BF\u2B50\u2B55]|[\uD83C-\uD83E][\uDC00-\uDFFF]'
  'broken character' = '[\u00C2\u00C3]' }
$bad = @()
foreach ($k in $deck) {
  if ($k.kind -eq 'later') { continue }
  $txt = (($k.t1 + ' ' + $k.t2).Trim())
  if (-not $txt) { continue }
  foreach ($n in $labelBanned.Keys) { if ([regex]::IsMatch($txt, $labelBanned[$n])) { $bad += "$($k.page) $($k.col),$($k.row) '$txt' ($n)" } }
}
Check 'every key label passes the copy rules (docs\COPY-RULES.md)' ($bad.Count -eq 0) ($bad -join '; ')
# DECK v2 (2026-10-23): no key needs a second press (the two-press arm never got its second press; SKIP went to one press 2026-10-18).
# The safety is where the key sits: a key that ends a session or the PC is only on the QUIT page (opening it is the check), never on MAIN.
# The commands themselves still refuse official sessions and a moving car.
$ends = @('quitmain', 'power sleep', 'power lock')
$bad = @()
foreach ($k in $deckKeys) {
  $c = ($k.what -split '=', 2)[1]
  if ($c -match '^confirm\s') { $bad += "$($k.page) $($k.label) uses confirm" }
  if (($k.t2 -match '\bx2\b') -or ($k.t1 -match '\bx2\b')) { $bad += "$($k.page) $($k.label) is marked x2" }
  foreach ($e in $ends) { if ($c -match "(^|\s)$e(\s|$)" -and $k.page -eq 'MAIN') { $bad += "$($k.label) ends a session or the PC and sits on MAIN" } }
}
Check 'no key uses confirm or is marked x2, and no key that ends a session or the PC (quitmain, power sleep, power lock) is on MAIN' ($bad.Count -eq 0) ($bad -join '; ')
Check 'quitmain is on QUIT twice, SHUT DOWN / SLEEP are the Confirm screen on QUIT (no power off / sleep key exe), LOCK on QUIT is the Confirm screen too (D1: no one-press power lock key; D7: LOCK moved from MORE)' (@($deckKeys | Where-Object { $_.page -eq 'QUIT' -and $_.what -match '=quitmain$' }).Count -eq 2 -and @($deck | Where-Object { $_.page -eq 'QUIT' -and $_.what -eq 'com.peter.rigintro.confirm' }).Count -eq 3 -and @($deckKeys | Where-Object { $_.what -match '=power (off|sleep|lock)$' }).Count -eq 0 -and @($deck | Where-Object { $_.page -eq 'QUIT' -and $_.label -eq 'LOCK' -and $_.what -eq 'com.peter.rigintro.confirm' }).Count -eq 1)
$names = @($plan.Keys); $dupNames = @($names | Group-Object | Where-Object { $_.Count -gt 1 })
Check 'every key has its own exe name' ($dupNames.Count -eq 0)

# ================= 5. the add-on screens =================
Section '5. add-on screens (FRIENDS, OVERLAYS, MY DRIVE, REPLAY, ANALYSIS, SOUND, AC, RACES): every action is handled'
$screens = @(
  @{ name = 'FRIENDS';  start = 'const Friends = new class extends Screen';  end = '// ---------------- Rig Doctor key';        guest = $true;  route = '/guest';    own = 'dash\src\irdash.cs'
     fields = 'session', 'driving', 'driverId', 'drivers', 'driver', 'car', 'track', 'carList', 'trackList', 'wheel', 'line', 'coach', 'board', 'voiceDraft', 'event' },
  @{ name = 'OVERLAYS'; start = 'const Overlays = new class extends Screen'; end = '// ---------------- AI RACE screen';       guest = $false; route = '/overlays'; own = 'dash\src\overlays.cs'
     fields = 'widgets', 'presets', 'saveTo', 'running', 'waiting', 'pending', 'busy', 'editing', 'onCount', 'msg', 'msgAge', 'delta', 'driving' },
  @{ name = 'MY DRIVE'; start = 'const MyDrive = new class extends Screen';  end = '// ---------------- Replay screen';         guest = $false; route = '/mydrive';  own = 'dash\src\mydrive.cs'
     fields = 'ready', 'session', 'busy', 'msg', 'phase', 'recent', 'all', 'favs', 'choice', 'current', 'results', 'driving', 'last', 'speedtest' },
  @{ name = 'REPLAY';   start = 'const Replay = new class extends Screen';   end = '// ---------------- Sound screen'; guest = $false; route = '/replay';   own = 'dash\src\replay.cs'
     fields = 'ready', 'inSession', 'driving', 'mode', 'raw', 'live', 'session', 'watch', 'nextSession', 'camera', 'me', 'ahead', 'behind', 'leader', 'cars', 'photo', 'replays', 'multiClass' },
  @{ name = 'SOUND';    start = 'const Sound = new class extends Screen';    end = '// ---------------- AC screen'; guest = $false; route = '/sound'; own = @('src\sound.cs', 'dash\src\sound.cs')
     fields = 'ready', 'items', 'live', 'vol', 'mute', 'kind', 'using', 'default', 'preset' },
  @{ name = 'AC';       start = 'const Ac = new class extends Screen';       end = '// ---------------- the RIG key'; guest = $false; route = '/ac'; own = 'dash\src\ac.cs'
     fields = 'connected', 'read', 'on', 'mode', 'fan', 'target_f', 'room_f', 'auto', 'paused', 'on_above_f', 'off_below_f', 'busy' },
  @{ name = 'RACES';    start = 'const Races = new class extends Screen';    end = '// ---------------- Confirm screen'; guest = $false; route = '/api/rec/races'; own = @('dash\src\recorder.cs', 'dash\src\vault.cs')
     fields = 'races', 'freeGb', 'track', 'car', 'type', 'startMs', 'min', 'laps', 'best', 'mb', 'saved', 'exported' } )
$unionCmds = @($handled.Keys); $guestSet = @($guestCmds)
$addonRows = New-Object Collections.Generic.List[object]
$deadKnown = @(); $longLabels = @()
$addonBad = @()
foreach ($sc in $screens) {
  $i = $plug.IndexOf($sc.start); $j = if ($i -ge 0) { $plug.IndexOf($sc.end, $i) } else { -1 }
  if ($i -lt 0 -or $j -le $i) { Check "plugin.html: the $($sc.name) screen was found" $false "markers not found: '$($sc.start)'"; continue }
  $text = $plug.Substring($i, $j - $i)
  $methods = @([regex]::Matches($text, '(?m)^  (?:async )?(\w+)\([^)]*\) \{') | ForEach-Object { [pscustomobject]@{ idx = $_.Index; name = $_.Groups[1].Value } })
  $bounds = @([regex]::Matches($text, '(?m)^    (?:\} else \{|if \(.*\) \{)\s*$') | ForEach-Object { $_.Index })
  # W4-9: a block that ends with `return R;` is a finished layout (RACES: the list, then the one-race view after it): what follows is another layout, so another branch
  $bounds = @($bounds) + @([regex]::Matches($text, '(?m)^      return R;\s*\n    \}\s*$') | ForEach-Object { $_.Index })
  $calls = @(Get-Calls $text '(?<![\w.])add\(')
  $cmdCalls = @(Get-Calls $text 'this\.cmd\(')
  # 5a. every command the screen sends: the add() acts plus the this.cmd(...) calls
  $acts = @{}   # act -> status
  $rowsHere = @()
  foreach ($c in $calls) {
    $a = $c.args; function G($n) { if ($a.Count -gt $n) { return $a[$n] } return '' }
    $act = (G 6); $actLits = @(); if ($act -ne '' -and $act -ne 'null') { $actLits = @(Lits $(if ($act -match '^[^''"]*\?' -or $act -match "^[^?]*===.*\?") { $act.Substring($act.IndexOf('?')) } else { $act }) | Where-Object { $_ -ne '' }) }   # W4-9: for `cond ? 'ytsignin' : null` only the literals after the ? are actions (the condition's 'signin' is a state name)
    $m = $methods | Where-Object { $_.idx -lt $c.idx } | Select-Object -Last 1
    $mName = if ($m) { $m.name } else { '?' }; $mIdx = if ($m) { $m.idx } else { 0 }
    $branch = @($bounds | Where-Object { $_ -gt $mIdx -and $_ -lt $c.idx }).Count
    $posLit = if ((G 0) -match '^\d+$' -and (G 1) -match '^\d+$') { "$((G 0)),$((G 1))" } else { '' }
    $one = ((G 2) -eq '1' -and (G 3) -eq '1')
    $textLit = @(Lits (G 4)); $subLit = @(Lits (G 5)); $styleLit = @(Lits (G 8))
    $label = if ($textLit.Count -gt 0 -and $textLit[0] -ne '') { $textLit[0] } else { '<' + (Ascii (G 4)) + '>' }
    if ($subLit.Count -gt 0 -and $subLit[0] -ne '') { $label += ' / ' + $subLit[0] }
    $row = [pscustomobject]@{ page = $sc.name; pos = $(if ($posLit) { $posLit } else { (Ascii ((G 0) + ',' + (G 1))) }); label = (Ascii $label); act = ($actLits -join '|'); arg = (G 7); method = $mName; branch = $branch; posLit = $posLit; status = '' }
    foreach ($l in $actLits) { if (-not $acts.ContainsKey($l)) { $acts[$l] = '' } }
    if ($one -and $textLit.Count -gt 0 -and $textLit[0].Length -gt 16) { $longLabels += "$($sc.name) $posLit '$($textLit[0])'" }
    if ($one -and $subLit.Count -gt 0 -and $subLit[0].Length -gt 26) { $longLabels += "$($sc.name) $posLit '$($subLit[0])'" }
    if ($actLits.Count -eq 0 -and $subLit.Count -gt 0 -and $subLit[0] -match 'coming later|not built|todo') { $deadKnown += "$($sc.name) $posLit '$($textLit[0])' says '$($subLit[0])' and does nothing" ; $row.status = 'DEAD (says coming later)' }
    $rowsHere += $row
  }
  foreach ($act in @($acts.Keys)) {
    $inIr = if ($sc.guest) { $guestSet -contains $act } else { $unionCmds -contains $act }
    # W4-9: the add-on handles an action itself as `if (r.act === 'x')` (the old screens) or `if (a === 'x' || a === 'y')` where `const a = r.act` (RACES, W1-1 to W1-6): both forms are read
    $local = $text -match "(?:r\.act|(?<![\w.])a) === '$([regex]::Escape($act))'"
    if ($inIr) { $acts[$act] = 'irdash' } elseif ($local) { $acts[$act] = 'add-on (local)' } else { $acts[$act] = 'NOT HANDLED' }
  }
  $cmdLits = @()
  foreach ($c in $cmdCalls) {
    if ($c.args.Count -eq 0) { continue }
    $first = $c.args[0]
    if ($first -match "^'(\w+)'$") { $cmdLits += $Matches[1] } else { foreach ($m in [regex]::Matches($first, "[?:]\s*'(\w+)'")) { $cmdLits += $m.Groups[1].Value } }
  }
  $cmdLits = @($cmdLits | Sort-Object -Unique)
  $unhandled = @($acts.Keys | Where-Object { $acts[$_] -eq 'NOT HANDLED' })
  $cmdBad = @($cmdLits | Where-Object { $unionCmds -notcontains $_ -and ($sc.name -ne 'FRIENDS' -or $guestSet -notcontains $_) })
  Check "$($sc.name): all $($acts.Count) key actions are handled by irdash or by the add-on itself" ($unhandled.Count -eq 0) ('not handled: ' + ($unhandled -join ', '))
  Check "$($sc.name): every command the screen sends to irdash is one irdash accepts ($($cmdLits -join ', '))" ($cmdBad.Count -eq 0) ('irdash refuses: ' + ($cmdBad -join ', '))
  foreach ($row in $rowsHere) {
    if ($row.act -eq '') { if (-not $row.status) { $row.status = 'display only (no action)' } }
    else { $parts = @($row.act -split '\|' | ForEach-Object { $acts[$_] }); $row.status = if ($parts -contains 'NOT HANDLED') { 'FAIL: not handled' } else { 'ok: ' + (($parts | Sort-Object -Unique) -join ' / ') } }
    $addonRows.Add($row)
  }
  # 5b. no two keys of one layout do the same: same act + argument at two different fixed positions in one branch of one method
  $dups = @($rowsHere | Where-Object { $_.act -ne '' -and $_.posLit -ne '' } | Group-Object { $_.method + '#' + $_.branch + '#' + $_.act + '#' + $_.arg } | Where-Object { @($_.Group | Select-Object -ExpandProperty posLit -Unique).Count -gt 1 })
  Check "$($sc.name): no two keys of one layout do the same thing" ($dups.Count -eq 0) (($dups | ForEach-Object { $_.Name }) -join '; ')
  # 5c. the data the screen draws from: fields it reads exist in irdash's JSON writer
  $ownSrc = (@($sc.own | ForEach-Object { ReadText $_ })) -join "`n"
  $read = @($sc.fields | Where-Object { $text -match "\.$_\b" })
  $missing = @($read | Where-Object { $ownSrc -notmatch ('\\"' + $_ + '\\"') -and $ownSrc -notmatch ('"' + $_ + '"') })
  Check "$($sc.name): the $($read.Count) fields its keys read are in irdash's $($sc.route) JSON ($($sc.own))" ($missing.Count -eq 0 -and $read.Count -ge 5) ('missing: ' + ($missing -join ', '))
  Check "$($sc.name): irdash serves $($sc.route)" ($irdash.Contains('"' + $sc.route + '"') -or (ReadText 'dash\src\vault.cs').Contains('case "' + $sc.route + '"'))   # the Vault's /api routes have their own table (vault.cs)
  if ($sc.name -eq 'MY DRIVE') { Note 'MY DRIVE: MOST TO GAIN is drawn only when /mydrive carries a gain object; irdash sends one since P5 (dash\src\gain.cs, tests\rig-leftovers-test.ps1) once it knows one, otherwise that cell stays empty on the deck (no dead key)' }
}
# routes the add-on calls that are not screens
$routes = @([regex]::Matches($plug, "'(/api/[a-z/]+)") | ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique)
$vaultRoutes = ReadText 'dash\src\vault.cs'
$dataRoutes = ReadText 'dash\src\data.cs'   # /api/nav (the RIG key, W3-4) is one of data.cs's routes
$noRoute = @($routes | Where-Object { -not $irdash.Contains('"' + $_ + '"') -and -not $vaultRoutes.Contains('case "' + $_ + '"') -and -not $dataRoutes.Contains('case "' + $_ + '"') })
Check "irdash has every /api route the add-on calls ($($routes -join ', '))" ($noRoute.Count -eq 0) ($noRoute -join ', ')
$docCmd = [regex]::Matches($plug, "c=([a-z]+)'") | ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique
$noCmd = @($docCmd | Where-Object { $unionCmds -notcontains $_ })
Check "irdash accepts every direct command call in the add-on ($($docCmd -join ', '))" ($noCmd.Count -eq 0) ($noCmd -join ', ')
foreach ($d in $deadKnown) { Warn "dead key on a screen (needs an add-on change, lead's next add-on batch): $d" }
if ($longLabels.Count -gt 0) { Warn "add-on labels longer than 2 short lines on a single key: $($longLabels -join '; ')" }

# ================= 6. live data, if irdash is up =================
if (-not $StaticOnly) {
  Section '6. irdash answers the routes the add-on screens read (read-only GET)'
  foreach ($sc in $screens) {
    try {
      $r = Invoke-WebRequest -UseBasicParsing ("http://localhost:8199" + $sc.route) -TimeoutSec 6
      $j = $r.Content | ConvertFrom-Json
      $names = @($j.PSObject.Properties | ForEach-Object { $_.Name })
      Check "$($sc.route) is valid JSON with $($names.Count) fields" ($r.StatusCode -eq 200 -and $names.Count -gt 0)
      $absent = @($sc.fields | Where-Object { $names -notcontains $_ })
      if ($absent.Count -gt 0) { Note "$($sc.route): not in the answer right now (may depend on the state): $($absent -join ', ')" }
    } catch { Warn "$($sc.route): irdash is not answering ($($_.Exception.Message)); the live read was skipped" }
  }
}

# ================= 7. what the table says =================
Section '7. the key table'
$tbl = New-Object Collections.Generic.List[string]
$tbl.Add(('{0,-9} {1,-6} {2,-30} {3,-46} {4}' -f 'PAGE', 'POS', 'LABEL', 'COMMAND', 'STATUS'))
foreach ($k in ($deck | Sort-Object page, row, col)) {
  $cmd = switch ($k.kind) { 'key' { ($k.what -split '=', 2)[1] } 'plugin' { 'add-on screen ' + ($k.what -replace '^.*\.', '') } 'page' { 'Stream Deck page ' + $k.what } 'live' { 'iRaceDeck ' + $k.what } default { '(none)' } }
  $tbl.Add(('{0,-9} {1,-6} {2,-30} {3,-46} {4}' -f $k.page, "$($k.col),$($k.row)", $k.label, (Ascii $cmd), $k.status))
}
foreach ($r in $addonRows) {
  $cmd = if ($r.act) { ($r.act + $(if ($r.arg -and $r.arg -ne 'null') { ' ' + (Ascii $r.arg) } else { '' })) } else { '-' }
  $lab = $r.label; if ($lab.Length -gt 30) { $lab = $lab.Substring(0, 29) + '~' }
  if ($cmd.Length -gt 46) { $cmd = $cmd.Substring(0, 45) + '~' }
  $tbl.Add(('{0,-9} {1,-6} {2,-30} {3,-46} {4}' -f $r.page, $r.pos, $lab, $cmd, $r.status))
}
$doNothing = @(($deck | Where-Object { $_.kind -eq 'later' }) | ForEach-Object { "$($_.page) $($_.col),$($_.row) $($_.label) (not on the deck)" }) + @($addonRows | Where-Object { $_.status -like 'DEAD*' } | ForEach-Object { "$($_.page) $($_.pos) $($_.label)" })
$tbl.Add('')
$tbl.Add('Keys that do nothing: ' + $(if ($doNothing.Count) { $doNothing -join '; ' } else { 'none' }))
$tbl.Add("Deck: $($main.Count) MAIN + $($leave.Count) QUIT keys planned ($(@($deck | Where-Object { $_.kind -ne 'later' }).Count) on the device), $($addonRows.Count) add-on tiles read")
foreach ($l in $tbl) { Say $l }

# ================= 8. dry runs (live, rig must be free) =================
if ($StaticOnly) { Note 'section 8 (dry runs of the real commands) skipped: -StaticOnly' }
else {
  Section '8. dry runs: the commands that refuse without a session, and the --dry forms'
  $cliPath = if ($Cli) { $Cli } else { Join-Path $root 'irdeck-cli.exe' }
  Check "irdeck-cli.exe exists ($cliPath)" (Test-Path $cliPath)
  # the --dry forms are new (C-31). An older exe would IGNORE --dry and really start a drive or change the volume, so look for their text first.
  $bytes = [IO.File]::ReadAllBytes($cliPath); $hay = [Text.Encoding]::GetEncoding(28591).GetString($bytes)
  $needle = (([Text.Encoding]::Unicode.GetBytes('(dry): no session is running') | ForEach-Object { [char]$_ }) -join '')
  $newCli = $hay.Contains($needle)
  if (-not $newCli) { Warn "irdeck-cli.exe is older than src\irdeck.cs (no --dry forms): startlast / appvol / dash are NOT run. Lead: powershell -ExecutionPolicy Bypass -File build-irdeck.ps1 when sim=False, then rerun" }
  function Ir { $o = & $cliPath @args 2>&1 | ForEach-Object { "$_" }; [pscustomobject]@{ rc = $LASTEXITCODE; out = ($o -join "`n") } }
  function Dry($label, $irArgs, $okRc, $okText, $needsNew) {
    if ($needsNew -and -not $newCli) { Note "not run (needs the new irdeck): $label"; return }
    try { Assert-RigFree -Where $label } catch { Say "$_"; Save-Out; exit 3 }
    $r = Ir @irArgs
    $clean = $r.out -notmatch 'ERROR |Exception|Unhandled'
    Check "$label -> rc $($r.rc), '$($r.out -replace '^> .*?\n', '' -replace '\s+', ' ')'" ($clean -and ($okRc -contains $r.rc) -and ($r.out -match $okText))
  }
  $ran = @{}
  foreach ($k in $deckKeys) {
    $line = ($k.what -split '=', 2)[1] -replace '^confirm \S+ ', ''
    if ($ran.ContainsKey($line)) { continue }; $ran[$line] = 1
    $t = @(Split-Cmd $line)
    switch ($t[0].ToLowerInvariant()) {
      'startlast' { Dry "$($k.label): $line --dry" ($t + '--dry') @(0) 'dry\)' $true }
      'appvol'    { if ($t[1] -eq 'mute') { Note "not run (mute has no --dry form and would really toggle the spotter): $($k.label)" } else { Dry "$($k.label): $line --dry" ($t + '--dry') @(0) 'dry\)' $true } }
      'dash'      { Dry "$($k.label): $line --dry" ($t + '--dry') @(0, 1) 'dry\)|not reachable' $true }
      'talk'      { Dry "$($k.label): $line --dry" ($t + '--dry') @(0, 1) 'dry\)|not reachable' $true }   # W13-V2: irdash answers /health, nothing is pressed
      'pittoggle' { Dry "$($k.label): $line (no session)" $t @(3) 'no sim session running' $false }
      'getout'    { Dry "$($k.label): $line (no session)" $t @(3) 'no sim session running' $false }
      'skip'      { Dry "$($k.label): $line (no session)" $t @(3) 'no session is running' $false }
      'chat'      { if ($t[1] -eq 'say') { Dry "$($k.label): $line (no session)" $t @(3) 'no sim session running' $false } else { Note "not run (it would send a chat command): $($k.label)" } }
      'key'       { Dry "$($k.label): $line (sim not in front)" $t @(3) 'refused' $false }
      'tow'       { Dry "$($k.label): tow --pretend 0.4" @('tow', '--pretend', '0.4') @(0) 'stationary' $false }
      default     { Note "not run (it would act, no dry form): $($k.label) = $line" }
    }
  }
}

# ================= 9. defects found by reading the code (2026-10-18 audit); each of these was wrong before =================
Section '9. regressions: dead keys, lying labels, doubled presses, frozen screens, the guide'
# 9a. no deck key sends irdash a command that irdash always answers with an error (the key could only beep)
$refused = @([regex]::Matches($irdash, 'if \(dc == "(\w+)"\) \{ Send\(s, 4\d\d') | ForEach-Object { $_.Groups[1].Value })
$badDash = @($deckKeys | Where-Object { $c = ($_.what -split '=', 2)[1]; $c -match '^dash\s+(\w+)' -and $refused -contains $Matches[1] })
Check "no deck key sends irdash a command it always refuses ($($refused -join ', '))" ($badDash.Count -eq 0)   # W0-4 removed the last always-refused command (tvview); none may come back on a key (($badDash | ForEach-Object { $_.label }) -join ', ')
# 9b. GET IN (`smart`) must never arm a SKIP. Its picture is fixed (the add-on has no smart key action), but the resolver says SKIP in a Test Drive / AI garage.
$smart = Get-Body $irSrc 'static int CmdSmart(string[] args)'
$realPath = $smart + (Get-Body $irSrc 'static int SmartGetIn()')   # the real GET IN: CmdSmart + SmartGetIn (the old fake-only resolver path is SmartFakeRun)
# live 2026-10-19: SKIP SESSION in a Test Drive clicked the DRIVER Prev/Next buttons and did nothing; it now ends the drive like QUIT
$skipSrc = [regex]::Match($irSrc, '(?s)static int CmdSkip\(\).*?\r?\n        \}').Value
# J1 (critique-journeys #9): it no longer quits by itself either (keys that end things live on LEAVE / QUIT): it makes the AI race, like RACE
Check 'SKIP in a Test Drive makes the AI race with the same car and track (TestDriveToAiRace) instead of clicking the driver Prev/Next buttons' ($skipSrc -match 'testSession && !s0\.Ai' -and $skipSrc -match 'return TestDriveToAiRace\(s0\)')
Check 'GET IN (smart) does not arm a skip-session confirm on its real path; it presses the sim''s Drive button (CmdGo) whatever the screen' ($smart -notmatch 'SmartFake' -and $realPath -notmatch 'CmdConfirm' -and $realPath -match 'CmdGo\(\)' -and $realPath -notmatch 'IsReplayPlaying|\.Replay')
Check 'the add-on has no smart / skip key action, so GET IN is a fixed picture' ($inst -notmatch 'UUID = "\$uuid\.(smart|skip|quit|restart)"')
# 9c. HOME (rigon) with a session running must not maximise the iRacing UI over the sim
$rig = Get-Body $irSrc 'static int CmdRigOn(string[] a)'
Check 'HOME (rigon without --boot) does nothing while a session runs' ($rig -match '!boot && SessionActive\(\)' -and $rig.IndexOf('SessionActive()') -lt $rig.IndexOf('StartApp("StreamDeck"'))
# 9d. add-on: doubled presses, a frozen screen, the CAR TRACK picture
$onceM = [regex]::Match($plug, 'const ONCE_ACTS = new Set\(\[([^\]]*)\]\)')
$onceActs = @([regex]::Matches($onceM.Groups[1].Value, "'([\w-]+)'") | ForEach-Object { $_.Groups[1].Value })
$flip = 'ovtoggle', 'deltaon', 'mddamage', 'mdstar', 'line', 'coach', 'board', 'rpplay', 'rphideui', 'rpautotv'
$missingOnce = @($flip | Where-Object { $onceActs -notcontains $_ })
Check 'every on/off key of the add-on screens ignores a doubled press (ONCE_ACTS)' ($onceM.Success -and $missingOnce.Count -eq 0 -and $plug -match 'r\.once \|\| ONCE_ACTS\.has\(r\.act\)') ($missingOnce -join ', ')
Check 'an add-on screen whose irdash stops answering says so on its keys, and keeps an EXIT key' ($plug -match 'showOffline\(\) \{' -and $plug -match 'if \(down && !this\.offline\)' -and $plug -match 'if \(this\.offline\) \{ if \(col === EXIT_AT\[0\] && row === EXIT_AT\[1\]\) this\.exit\(\)')
# W3-4: every opener key is the picture deck\layout.json describes (label, glyph, role), drawn by keyart.js like the static deck pictures
Check 'the opener keys are painted from the layout (openerSpec + paintOpener with KEYART.keyPng); the willAppear handler remembers each key''s place and settings' ($plug -match 'openerSpec\(ctx\) \{' -and $plug -match 'KEYART\.openerSpec\(DECK, this\.name, s\.what\)' -and $plug -match 'KEYART\.keyPng\(Object\.assign\(\{\}, this\.openerSpec\(ctx\)' -and $plug -match 'keyScreen\.keyPos\[e\.context\] = pos')
# 9e. docs\USER-GUIDE.md names every key on the deck, and none of the old names
$guide = Ascii (ReadText 'docs\USER-GUIDE.md')
$noGuide = @($deck | Where-Object { $_.kind -in 'key', 'plugin', 'later' } | ForEach-Object { ($_.label -replace '\s+x2$', '').ToUpperInvariant() } | Where-Object { $guide.ToUpperInvariant().IndexOf($_) -lt 0 })
Check 'the user guide names every key on MAIN and QUIT' ($noGuide.Count -eq 0) ($noGuide -join ', ')
$stale = @('DRIVE . CONTINUE', 'TOW TO PITS', 'QUIT TO MAIN', '**DEBRIEF**', 'OFFICIAL RACING**', 'SAVE . RESET POINT', 'TEAR OFF**', 'FRIENDS MODE**', 'SHOWCASE . INTRO', 'OVERLAYS SCREEN**',
  '**KEEP LAP**', '**TV**', '**TEST DRIVE**', '**MY DRIVE**', '**SKIP SESSION', '**QUIT x2**', ' x2**', 'SECOND PRESS') | Where-Object { $guide.ToUpperInvariant().Contains($_.ToUpperInvariant()) }
Check 'the user guide has none of the old key names' (@($stale).Count -eq 0) (@($stale) -join ', ')
Say ''
Say ("$pass passed, $fail failed" + $(if ($warns) { "   ($warns warnings)" } else { '' }))
Save-Out
if ($fail -gt 0) { exit 1 } else { exit 0 }
