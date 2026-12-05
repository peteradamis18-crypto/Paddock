# names-test.ps1 - offline: one name per job (C1, audit item 15). The word on the Stream Deck key wins: docs\GLOSSARY.md lists
# every key title in deck\layout.json, and the words it replaced (MY DRIVE, ghost car, LEAVE, TO THE RACE, CLOSE as a way out ...) do
# not come back in what Peter reads: key titles, key messages (src\keymsg.cs), the top-screen pages and the add-on's screens.
# Only string literals are read (comments may name code: mydrive.cs is still called that). Reads files only.
#   powershell -ExecutionPolicy Bypass -File tests\names-test.ps1
. (Join-Path $PSScriptRoot 'guard.ps1')
Assert-RigFree
try { [Diagnostics.Process]::GetCurrentProcess().PriorityClass = 'BelowNormal' } catch { }
$root = Split-Path -Parent $PSScriptRoot
$pass = 0; $fail = 0
function Section($title) { Assert-RigFree -Where $title; $title }
function Check($what, $ok, $detail = '') { if ($ok) { $script:pass++; "  ok    $what" } else { $script:fail++; "  FAIL  $what"; if ($detail) { "        $detail" } } }
function Src($rel) { [IO.File]::ReadAllText((Join-Path $root $rel), [Text.Encoding]::UTF8) }
'names test'

Section '1. GLOSSARY.md names every key title in deck\layout.json'
$gloss = Src 'docs\GLOSSARY.md'
$layout = (Src 'deck\layout.json') | ConvertFrom-Json
$titles = New-Object System.Collections.Generic.List[string]
foreach ($pg in $layout.pages.PSObject.Properties) { foreach ($k in $pg.Value) { $t = ($k.label -join ' ').Trim(); if ($t -and -not $titles.Contains($t)) { $titles.Add($t) } } }
foreach ($pg in $layout.pageOrder) { if (-not $titles.Contains($pg)) { $titles.Add($pg) } }      # the page names (QUIT, MAIN, MORE) are words too
$rows = @([regex]::Matches($gloss, '(?m)^\| \*\*([^*]+)\*\* \|') | ForEach-Object { $_.Groups[1].Value })
$missing = @($titles | Where-Object { $_ -ne 'MAIN' -and $rows -notcontains $_ })
Check "every key title ($($titles.Count)) has a row of its own in GLOSSARY.md" ($missing.Count -eq 0) ('missing: ' + ($missing -join ', '))
Check 'GLOSSARY.md has the five ways out as five words (GET OUT, QUIT TO MENU, QUIT, EXIT, BACK)' (@('GET OUT', 'QUIT TO MENU', 'QUIT', 'EXIT', 'BACK' | Where-Object { $rows -contains $_ }).Count -eq 5)
$dupes = @($rows | Group-Object | Where-Object { $_.Count -gt 1 } | ForEach-Object { $_.Name })
Check 'no name has two rows' ($dupes.Count -eq 0) ($dupes -join ', ')
Check 'the way-back position holds EXIT on QUIT (layout exitAt; D7: no MORE page)' (@('QUIT' | Where-Object { @($layout.pages.$_ | Where-Object { $_.c -eq $layout.exitAt[0] -and $_.r -eq $layout.exitAt[1] -and ($_.label -join ' ') -eq 'EXIT' }).Count -eq 1 }).Count -eq 1)

Section '2. the replaced words stay gone from what Peter reads'
# what Peter reads: key titles, the key messages, the top screen (app\, the old frames it hosts, the old HOME), the add-on
$files = @('src\keymsg.cs', 'dash\src\keymsg.cs', 'deck-intro\plugin.html', 'dash\www\app\index.html', 'dash\www\v2\mydrive.js', 'dash\www\v2\perf.html', 'dash\www\v2\sessions.html')
$files += @(Get-ChildItem (Join-Path $root 'dash\www\app') -Recurse -Include *.js | ForEach-Object { $_.FullName.Substring($root.Length + 1) })
# banned word -> the canonical name (case-sensitive patterns where the case matters: "quit" and "close" are plain verbs too)
$banned = @(
  @{ re = '(?i)\bmy drive\b'; say = 'MY DRIVE is AI RACE' },
  @{ re = '(?i:\bghost car\b)|\bGHOST\b'; say = 'ghost car is BEST LAP CAR' },
  @{ re = '\bLEAVE\b'; say = 'the LEAVE page is QUIT (D3)' },
  @{ re = '(?i)\bto the race\b'; say = 'TO THE RACE is RACE (D3)' },
  @{ re = '(?i)\b(shut down|sleep) pc\b'; say = 'SHUT DOWN PC / SLEEP PC are SHUT DOWN / SLEEP (D3)' },
  @{ re = '\bCLOSE\b|>\s*Close\s*<'; say = 'CLOSE as a way out is EXIT (BACK inside a screen)' },
  @{ re = '(?i)\bgo back\b'; say = 'GO BACK is EXIT (or BACK inside a screen)' },
  @{ re = '\bEXIT [A-Z]{2,}'; say = 'EXIT is one word (no EXIT MY DRIVE / EXIT FRIENDS on a key)' },
  @{ re = '\b(VAULT|DEBRIEF|SKIP SESSION|RESTART RACE)\b'; say = 'the old key names (RACES, REVIEW, SKIP, RESTART)' }
)
# allowlist: file + exact literal + why
$allow = @(
  # (shell.js "CLOSE", the old CLOSE button's reason code, went with the button: 1000x H2)
)
function Literals($text, $isHtml) {
  $out = New-Object System.Collections.Generic.List[string]
  foreach ($line in ($text -split "`r?`n")) {
    $t = $line.Trim()
    if ($t -match '^(//|/\*|\*|<!--)') { continue }                      # a whole-line comment names code, not Peter's words
    $code = [regex]::Replace($line, '(?<=[;,{}()\]])\s*//.*$', '')        # a trailing comment after code
    foreach ($m in [regex]::Matches($code, "'([^'\\]|\\.)*'|""([^""\\]|\\.)*""|``([^``\\]|\\.)*``")) { $out.Add($m.Value.Substring(1, $m.Value.Length - 2)) }
    if ($isHtml) { foreach ($m in [regex]::Matches($code, '>([^<>]+)<')) { $out.Add('>' + $m.Groups[1].Value + '<') } }
  }
  $out
}
$hits = New-Object System.Collections.Generic.List[string]
foreach ($f in $files) {
  $p = Join-Path $root $f; if (-not (Test-Path $p)) { continue }
  $lits = Literals (Src $f) ($f -match '\.html$')
  foreach ($l in $lits) {
    foreach ($b in $banned) {
      if ($l -cmatch $b.re) {
        if (@($allow | Where-Object { $_.f -eq $f -and $_.lit -eq $l }).Count) { continue }
        $hits.Add($f + ': "' + ($(if ($l.Length -gt 90) { $l.Substring(0, 90) + '...' } else { $l })) + '" (' + $b.say + ')')
      }
    }
  }
}
foreach ($t in $titles) { foreach ($b in $banned) { if ($t -cmatch $b.re) { $hits.Add('deck\layout.json: key "' + $t + '" (' + $b.say + ')') } } }
Check "no replaced word in key titles, key messages, the top screen or the add-on ($($files.Count) files)" ($hits.Count -eq 0) ($hits -join "`n        ")
foreach ($a in $allow) { Check ("allowlisted, still needed: " + $a.f + ' "' + $a.lit + '" (' + $a.why + ')') ((Src $a.f).Contains("'" + $a.lit + "'")) }

Section '3. the fixes this card made stay made'
$km = Src 'src\keymsg.cs'
Check 'BEST LAP CAR''s message says best lap car (it said "Ghost car toggled")' ($km -match '"Best lap car switched"' -and $km -notmatch '(?i)ghost')
$pl = Src 'deck-intro\plugin.html'
Check 'every BACK key inside an add-on screen says where it goes' (@([regex]::Matches($pl, "add\(\d+, \d+, 1, 1, 'BACK', '([^']*)'") | Where-Object { $_.Groups[1].Value -eq '' }).Count -eq 0 -and [regex]::Matches($pl, "add\(\d+, \d+, 1, 1, 'BACK', '").Count -ge 3)
Check 'the add-on''s EXIT region is the word EXIT' ($pl -match "text: 'EXIT', sub: '', act: 'exit'")
Check 'the top screen has no second way out (1000x H2: CLOSE / Exit did what the HOME door does; the HOME door, Esc and the deck''s HOME remain)' ((Src 'dash\www\app\index.html') -notmatch 'shell-close|shellClose|>Close<|>Exit<' -and (Src 'dash\www\app\index.html') -match 'data-door="home">Home</button>')
# the old HOME's AI race panel (dash\www\v2\mydrive.js) was deleted with the old HOME (D2, 2026-12-03): checked only while it exists
$oldHome = Join-Path $root 'dash\www\v2\mydrive.js'
Check 'the old HOME''s AI race panel says AI Race and EXIT (or is gone: D2 deleted the old HOME)' ((-not (Test-Path $oldHome)) -or ((Src 'dash\www\v2\mydrive.js') -match '<span>AI Race</span>' -and (Src 'dash\www\v2\mydrive.js') -match '<span>EXIT</span>'))
Check 'the user guide calls the phone''s SETUP the AI RACE screen' ((Src 'docs\USER-GUIDE.md') -match "the deck's AI RACE screen")

Section '4. D3 (decision 10): RACE, QUIT, SHUT DOWN, SLEEP; the old words only in the Replaces column, the guide follows'
function Row($name) { [regex]::Match($gloss, '(?m)^\| \*\*' + [regex]::Escape($name) + '\*\* \|[^|]*\|([^|]*)\|').Groups[1].Value }
Check 'GLOSSARY rows: TO RACE replaces TO THE RACE, QUIT replaces LEAVE, SHUT DOWN replaces SHUT DOWN PC, SLEEP replaces SLEEP PC' ((Row 'TO RACE') -match 'TO THE RACE' -and (Row 'QUIT') -match 'LEAVE' -and (Row 'SHUT DOWN') -match 'SHUT DOWN PC' -and (Row 'SLEEP') -match 'SLEEP PC')
Check 'QUIT TO MENU no longer lists QUIT as a replaced word (QUIT is the page now); no row for TO THE RACE, LEAVE, SHUT DOWN PC, SLEEP PC' ((Row 'QUIT TO MENU') -notmatch '\bQUIT\b' -and @('TO THE RACE', 'LEAVE', 'SHUT DOWN PC', 'SLEEP PC' | Where-Object { $rows -contains $_ }).Count -eq 0)
$guide = Src 'docs\USER-GUIDE.md'
$old = @([regex]::Matches($guide, '\*\*(TO THE RACE|LEAVE|SHUT DOWN PC|SLEEP PC)\*\*') | ForEach-Object { $_.Value })
Check "the user guide names the keys by their new words (no **TO THE RACE**, **LEAVE**, **SHUT DOWN PC**, **SLEEP PC**: $($old.Count) left)" ($old.Count -eq 0 -and $guide -match '\*\*RACE\*\*' -and $guide -match '\*\*QUIT\*\*' -and $guide -match '\*\*SLEEP\*\*') ($old -join ', ')

''
"$pass passed, $fail failed."
if ($fail -gt 0 -or $pass -eq 0) { exit 1 }
