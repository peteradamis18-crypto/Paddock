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

# the lint must bite
if (-not (Known 'NO SUCH KEY XYZ') -and (Known 'RESET CAR')) { Ok 'the lint knows RESET CAR and refuses a made-up key' } else { Bad 'the lint does not tell a real key from a made-up one' }

"guide-lint: $pass ok, $fail FAIL"
if ($fail -gt 0) { exit 1 }
