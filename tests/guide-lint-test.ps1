# guide-lint-test.ps1 - offline, a second: every key the guide names exists (S1/I13, findings-next.md). Peter reads docs\USER-GUIDE.md
# with the deck in front of him; a key the guide names that the deck does not have is a press he cannot make (the AC line once said
# "change it on the AC screen" for a control that had moved).
#   Reads the key tables of the deck part of the guide (from the top to "## The top screen"; the paragraphs under a table name top-screen
#   buttons and are not read). A key name is a
#   bold phrase in capitals (**RESET CAR**, **VOL − / VOL +**: each side of " / " and ", " is one name). It must be a key's label in
#   deck\layout.json (its lines joined) or a word the add-on draws (deck-intro\plugin.html), compared in capitals with the spaces folded.
#   Bold words in lower case (**Restarting**, **AC screen**) are what a screen says, not keys: not checked.
#   powershell -ExecutionPolicy Bypass -File tests\guide-lint-test.ps1
. (Join-Path $PSScriptRoot 'guard.ps1')
Assert-RigFree
$root = Split-Path -Parent $PSScriptRoot
$pass = 0; $fail = 0
function Ok($what) { $script:pass++; "  ok    $what" }
function Bad($what) { $script:fail++; "  FAIL  $what" }
'guide lint test (S1/I13)'
$utf8 = New-Object Text.UTF8Encoding($false)
$guide = [IO.File]::ReadAllText((Join-Path $root 'docs\USER-GUIDE.md'), $utf8)
$layout = [IO.File]::ReadAllText((Join-Path $root 'deck\layout.json'), $utf8)
$plugin = [IO.File]::ReadAllText((Join-Path $root 'deck-intro\plugin.html'), $utf8)
$fold = { param($s) (($s -replace '\s+', ' ').Trim()).ToUpperInvariant() }

# the deck's words: every label (its lines joined with a space, and run together for a label split mid-word), and the add-on's text
$names = New-Object 'System.Collections.Generic.HashSet[string]'
foreach ($m in [regex]::Matches($layout, '"label"\s*:\s*\[([^\]]*)\]')) {
  $parts = @([regex]::Matches($m.Groups[1].Value, '"((?:[^"\\]|\\.)*)"') | ForEach-Object { $_.Groups[1].Value })
  if ($parts.Count) { [void]$names.Add((& $fold ($parts -join ' '))); [void]$names.Add((& $fold ($parts -join ''))) }
}
$addon = & $fold ([regex]::Replace($plugin, '\\n', ' '))
# an add-on key is add(col, row, w, h, 'WORD', 'SUB', ...): the guide may name it by both lines (VOL −, SHARE ON YOUTUBE, − COOLER)
foreach ($m in [regex]::Matches($plugin, "add\(\s*[^,()]+,\s*[^,()]+,\s*[^,()]+,\s*[^,()]+,\s*'([^']*)'\s*,\s*'([^']*)'")) {
  [void]$names.Add((& $fold ($m.Groups[1].Value + ' ' + $m.Groups[2].Value)))
}
function Known([string]$n) {
  $f = & $fold $n
  if ($names.Contains($f)) { return 'layout' }
  if ($addon.Contains($f)) { return 'add-on' }
  return ''
}

# the deck part of the guide
$cut = $guide.IndexOf("`n## The top screen")
if ($cut -lt 0) { Bad 'the guide has no "## The top screen" heading to end the deck part at'; $cut = $guide.Length }
$deckPart = $guide.Substring(0, $cut)
# only the key tables (lines that start with "|"): the paragraphs under them ("**On the top screen:** ...") name top-screen buttons
$deckPart = (($deckPart -split "`n") | ForEach-Object { if ($_ -match '^\s*\|') { $_ } else { '' } }) -join "`n"
# top-screen words a key's row quotes on purpose (the word the top screen shows), with why
$quoted = @{ 'DRIVE AGAIN' = "HOME's gold button (the top screen), quoted in DRIVE's row: the deck's DRIVE key does the same";
  # S2: RESTART's row quotes the top screen's three words while it works (src\keymsg.cs RestartSay / RestartStopSay / RestartGetInSay)
  'RESTARTING' = "the top screen's line the moment RESTART is pressed (RestartSay)"; 'CAR STOPPING' = "the top screen's line while RESTART waits for a rolling car (RestartStopSay)"; 'GETTING IN' = "the top screen's line once the session started over (RestartGetInSay)" }
$found = [ordered]@{}
foreach ($m in [regex]::Matches($deckPart, '\*\*([^*\r\n]+)\*\*')) {
  $b = $m.Groups[1].Value.Trim()
  if ($b -cmatch '[a-z]') { continue }                       # a screen's words, not a key
  if ($b -notmatch '[A-Z]') { continue }                     # a number (**−0.6**)
  foreach ($p in ($b -split '\s*/\s*|,\s*')) {
    $n = $p.Trim(); if ($n -and $n -match '[A-Z]{2}') { if (-not $found.Contains($n)) { $found[$n] = $guide.Substring(0, $m.Index).Split("`n").Count } }
  }
}
if ($found.Count -ge 30) { Ok "the deck part of the guide names $($found.Count) keys in capitals" } else { Bad "only $($found.Count) key names found in the guide's deck part (the reader is broken)" }
foreach ($n in $found.Keys) {
  $k = Known $n
  if (-not $k -and $quoted.ContainsKey($n)) { Ok "$n (line $($found[$n])) is a top-screen word: $($quoted[$n])"; continue }
  if ($k) { Ok "$n (line $($found[$n])) is on the deck ($k)" } else { Bad "$n (USER-GUIDE.md line $($found[$n])) is not a key in deck\layout.json nor a word in deck-intro\plugin.html" }
}

# the timed race header: the guide quotes the form the race screen draws (LAP 12 . 22:10 . ~14 TO GO), so it cannot go stale again (pass 6 item 7)
$raceJs = [IO.File]::ReadAllText((Join-Path $root 'dash\www\app\pages\race.js'), $utf8)
$dot = [string][char]0xB7
$drawsLap = $raceJs -match '<span class="k">LAP</span>'
$drawsClock = $raceJs -match 'class="tc">'' \+ F\.clock\(tl\)'
$drawsGo = ($raceJs -match "~' \+ Math\.round\(r\.toGo\)") -and ($raceJs -match '<span class="k">TO GO</span>')
$drawsDot = $raceJs.Contains('class="sep"> ' + $dot + ' </span>')
if ($drawsLap -and $drawsClock -and $drawsGo -and $drawsDot) { Ok 'race.js draws the timed header as LAP n . m:ss . ~n TO GO' } else { Bad "race.js no longer draws LAP . clock . ~n TO GO the way this lint expects (lap $drawsLap clock $drawsClock togo $drawsGo dot $drawsDot): update the guide's timed-race line and this check together" }
$timedForm = 'LAP \d+ ' + $dot + ' \d+:\d\d ' + $dot + ' ~\d+ TO GO'
if ($guide -cmatch $timedForm) { Ok 'the guide quotes the timed race header as LAP n . m:ss . ~n TO GO' } else { Bad 'USER-GUIDE.md does not quote the timed race header in the form the race screen draws (LAP 12 . 22:10 . ~14 TO GO)' }
if ($guide -notmatch '\d+:\d\d left') { Ok 'the guide no longer says "m:ss left" for the timed race header' } else { Bad 'USER-GUIDE.md still says "m:ss left" (the old timed header)' }

# W8-E: HOME's AGAIN after a quit (home.js pick mode aiagain, label Again; FAILED . SUMMARY when the Summary names another race):
# the AI RACE START row says the race is remembered, and HOME's gold-button line names AGAIN, its 12 hours and the SUMMARY stop
$homeJs = [IO.File]::ReadAllText((Join-Path $root 'dash\www\app\pages\home.js'), $utf8)
$drawsAgain = ($homeJs -match "mode: 'aiagain', label: 'Again'") -and ($homeJs -match 'again\.ok') -and ($homeJs -match "/summary/i\.test\(m\) \? 'Summary'")
$startRow = ($guide -split "`n") | Where-Object { $_ -match '^\| \*\*START\*\* \(big, gold\)' } | Select-Object -First 1
$homeRow = ($guide -split "`n") | Where-Object { $_ -match '^- \*\*One gold button\*\*' } | Select-Object -First 1
if ($drawsAgain -and $startRow -match "HOME's gold button says AGAIN" -and $homeRow -cmatch '\*\*AGAIN\*\*' -and $homeRow -match 'less than 12 hours' -and $homeRow -cmatch ('\*\*FAILED ' + $dot + ' SUMMARY\*\*')) { Ok "the guide says what HOME's AGAIN does (START's row and the gold button's line: 12 hours, FAILED $dot SUMMARY)" } else { Bad "USER-GUIDE.md and home.js disagree about AGAIN (home.js draws it: $drawsAgain; START row and HOME line must name AGAIN, 12 hours, FAILED $dot SUMMARY)" }

# W10-F: a table cell is at most 120 words (START's cell was 315: a wall Peter cannot read at the deck). Longer text goes in a list under the table.
$cellCap = 120
function Long-Cells([string]$text) {
  $bad = @()
  $n = 0
  foreach ($line in ($text -split "`n")) {
    $n++
    if ($line -notmatch '^\s*\|') { continue }
    foreach ($c in ($line.Trim().Trim('|') -split '(?<!\\)\|')) {
      $w = @($c.Trim() -split '\s+' | Where-Object { $_ }).Count
      if ($w -gt $cellCap) { $bad += "line $n ($w words)" }
    }
  }
  return $bad
}
$fixture = "| **KEY** | " + ((1..121 | ForEach-Object { 'word' }) -join ' ') + " |`n| **OK** | " + ((1..120 | ForEach-Object { 'word' }) -join ' ') + " |"
$fixBad = @(Long-Cells $fixture)
if ($fixBad.Count -eq 1 -and $fixBad[0] -like 'line 1 *') { Ok "the cap fails a 121-word cell and passes a 120-word one" } else { Bad "the cap does not tell a 121-word cell from a 120-word one ($($fixBad -join '; '))" }
$realBad = @(Long-Cells $guide)
if ($realBad.Count -eq 0) { Ok "every table cell in USER-GUIDE.md is at most $cellCap words" } else { Bad "USER-GUIDE.md has table cells over $cellCap words: $($realBad -join ', ') (move the detail to a list under the table)" }

# W17-C: every state word the top screen or the TALK key can show is in the guide or the glossary (finder pass 15: nine were in neither).
# The words are read from the code: voice.cs's Show("...") first arguments, its words consts, the FailWords / PressFailWords returns and
# the plan words (p.Words = "..."), and the TALK key's labels in plugin.html (Talk.spec). A word is the capital letters before the first
# lowercase letter or the first variable piece (DRIVE · , VOICE · , SPOTTER · , DIDN'T CATCH THAT · ); it must appear in capitals.
$voiceCs = [IO.File]::ReadAllText((Join-Path $root 'dash\src\voice.cs'), $utf8)
$glossary = [IO.File]::ReadAllText((Join-Path $root 'docs\GLOSSARY.md'), $utf8)
$docText = $guide + "`n" + $glossary
function Lead-Words([string]$lit) {
  $m = [regex]::Match($lit, "^[A-Z0-9][A-Z0-9 '·./-]*")
  if (-not $m.Success) { return '' }
  return $m.Value.Trim()
}
function Voice-Words([string]$cs, [string]$html) {
  $lits = New-Object 'System.Collections.Generic.List[string]'
  $lit = '"((?:[^"\\]|\\.)*)"'
  foreach ($m in [regex]::Matches($cs, 'Show\(\s*' + $lit)) { $lits.Add($m.Groups[1].Value) }
  foreach ($m in [regex]::Matches($cs, 'public const string \w+\s*=\s*' + $lit)) { if ($m.Groups[1].Value -cmatch '^[A-Z]') { $lits.Add($m.Groups[1].Value) } }
  foreach ($m in [regex]::Matches($cs, '\.Words\s*=\s*' + $lit)) { $lits.Add($m.Groups[1].Value) }
  foreach ($fn in 'FailWords', 'PressFailWords') {
    $f = [regex]::Match($cs, 'static string ' + $fn + '\([^)]*\)\s*\{(.*?)\n        \}', 'Singleline')
    foreach ($m in [regex]::Matches($f.Groups[1].Value, 'return\s+' + $lit)) { $lits.Add($m.Groups[1].Value) }
  }
  $spec = [regex]::Match($html, 'spec\(b\)\s*\{(.*?)\n  \},', 'Singleline')
  foreach ($m in [regex]::Matches($spec.Groups[1].Value, "label:\s*\[([^\]]*)\]")) {
    $parts = @([regex]::Matches($m.Groups[1].Value, "'([^']*)'") | ForEach-Object { $_.Groups[1].Value })
    if ($parts.Count) { $lits.Add($parts -join ' ') }
  }
  $out = New-Object 'System.Collections.Generic.List[string]'
  foreach ($l in $lits) {
    $w = Lead-Words ($l -replace '\\u00b7', [string][char]0xB7)
    if ($w.Length -ge 3 -and -not $out.Contains($w)) { $out.Add($w) }
  }
  return $out
}
function Missing-Words($words, [string]$text) { return @($words | Where-Object { -not $text.Contains($_) }) }
$vw = Voice-Words $voiceCs $plugin
if ($vw.Count -ge 20) { Ok "the lint reads $($vw.Count) voice state words from voice.cs and the TALK key" } else { Bad "only $($vw.Count) voice words found (the reader is broken)" }
$miss = Missing-Words $vw $docText
if ($miss.Count -eq 0) { Ok 'every voice state word is in the guide or the glossary' } else { Bad "voice words in neither USER-GUIDE.md nor GLOSSARY.md: $($miss -join ' | ')" }
$fixCs = 'static void X() { Show("VOICE ' + $dot + ' NOT A REAL WORD", "no", 0); }'
if ((Missing-Words (Voice-Words $fixCs '') $docText).Count -eq 1) { Ok 'the voice-word lint fails a made-up word' } else { Bad 'the voice-word lint does not fail a made-up word' }

# W20-B: every .cs file under dash\src is named in docs\ARCHITECTURE.md (a bare `name.cs`). The missing ones are listed as info; only the
# files the waves 13 to 19 documented must be there, so the doc cannot drop them again.
$arch = [IO.File]::ReadAllText((Join-Path $root 'docs\ARCHITECTURE.md'), $utf8)
$mustName = 'voice.cs', 'voicekey.cs', 'proc.cs', 'gallery.cs', 'recorder.cs', 'library.cs'
$allCs = @(Get-ChildItem (Join-Path $root 'dash\src') -Filter *.cs | ForEach-Object { $_.Name })
function Names-File([string]$text, [string]$f) { return [regex]::IsMatch($text, '(?<![A-Za-z0-9_.])' + [regex]::Escape($f) + '(?![A-Za-z0-9_])') }
$notNamed = @($allCs | Where-Object { -not (Names-File $arch $_) })
if ($allCs.Count -ge 50) { Ok "the lint sees $($allCs.Count) files under dash\src" } else { Bad "only $($allCs.Count) .cs files found under dash\src (the reader is broken)" }
"  info  $($notNamed.Count) of $($allCs.Count) files under dash\src are not named in ARCHITECTURE.md: $($notNamed -join ', ')"
$lost = @($mustName | Where-Object { $notNamed -contains $_ -or $allCs -notcontains $_ })
if ($lost.Count -eq 0) { Ok 'ARCHITECTURE.md names voice.cs, voicekey.cs, proc.cs, gallery.cs, recorder.cs and library.cs' } else { Bad "ARCHITECTURE.md does not name: $($lost -join ', ')" }
if ((Names-File 'the `x.cs` file' 'x.cs') -and -not (Names-File 'the `xx.cs` file' 'x.cs')) { Ok 'the file-name check tells x.cs from xx.cs' } else { Bad 'the file-name check does not tell x.cs from xx.cs' }
# the lint must bite
if (-not (Known 'NO SUCH KEY XYZ') -and (Known 'RESET CAR')) { Ok 'the lint knows RESET CAR and refuses a made-up key' } else { Bad 'the lint does not tell a real key from a made-up one' }

# W29-B: the guide reads in one breath. No sentence over 20 words (outside code spans, headings and table rules; a full stop, ! ? or ;
# ends a sentence, and so does a table cell or a list line), and none of the words only a programmer knows. The glossary gets the jargon check too.
$sentenceCap = 20
$jargon = 'CSV', 'Pi Toolbox', '\.cmd\b', 'tab stops?', 'OAuth', 'SDK', 'API', 'JSON', 'telemetry', 'ffmpeg', 'SAPI', 'regex'
function Long-Sentences([string]$text, [int]$cap) {
  $bad = @()
  $n = 0; $inFence = $false
  foreach ($line in ($text -split "`n")) {
    $n++
    if ($line -match '^\s*```') { $inFence = -not $inFence; continue }
    if ($inFence -or $line -match '^\s*#' -or $line -match '^\s*\|[\s:|-]+\|?\s*$') { continue }
    $l = [regex]::Replace($line, '`[^`]*`', ' ')
    $l = $l -replace '\*\*', ''
    foreach ($cell in ($l -split '(?<!\\)\|')) {
      foreach ($s in ($cell -split '(?<=[.!?;])\s+')) {
        $w = @($s -split '\s+' | Where-Object { $_ -match '[A-Za-z0-9]' }).Count
        if ($w -gt $cap) { $bad += "line $n ($w words)" }
      }
    }
  }
  return $bad
}
function Jargon-Hits([string]$text) {
  $plain = [regex]::Replace($text, '(?s)```.*?```', ' ')
  return @($jargon | Where-Object { [regex]::IsMatch($plain, '(?i)(?<![A-Za-z])' + $_ + '(?![A-Za-z])') })
}
$sFix = @(Long-Sentences ("Short one here. " + ((1..21 | ForEach-Object { 'word' }) -join ' ') + ".`n- " + ((1..20 | ForEach-Object { 'word' }) -join ' ') + ".") $sentenceCap)
if ($sFix.Count -eq 1 -and $sFix[0] -like 'line 1 *') { Ok 'the sentence cap fails a 21-word sentence and passes a 20-word one' } else { Bad "the sentence cap does not tell 21 words from 20 ($($sFix -join '; '))" }
if ((Jargon-Hits 'Export the CSV to the folder') -contains 'CSV' -and (Jargon-Hits 'a file Claude keeps').Count -eq 0) { Ok 'the jargon check finds CSV and passes plain words' } else { Bad 'the jargon check does not tell jargon from plain words' }
$sReal = @(Long-Sentences $guide $sentenceCap)
if ($sReal.Count -eq 0) { Ok "no sentence in USER-GUIDE.md is over $sentenceCap words" } else { Bad "USER-GUIDE.md has $($sReal.Count) sentences over $sentenceCap words: $(($sReal | Select-Object -First 12) -join ', ')" }
$jg = @(Jargon-Hits $guide); $jl = @(Jargon-Hits $glossary)
if ($jg.Count -eq 0) { Ok 'USER-GUIDE.md has none of the jargon words' } else { Bad "USER-GUIDE.md still says: $($jg -join ', ')" }
if ($jl.Count -eq 0) { Ok 'GLOSSARY.md has none of the jargon words' } else { Bad "GLOSSARY.md still says: $($jl -join ', ')" }
if (-not $guide.Contains([string][char]0x2014)) { Ok 'USER-GUIDE.md has no em dash' } else { Bad 'USER-GUIDE.md has an em dash (use a colon, a comma or the middle dot)' }

"guide-lint: $pass ok, $fail FAIL"
if ($fail -gt 0) { exit 1 }
