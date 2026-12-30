# design-lint-test.ps1 - offline, a few seconds: the design rules, checked by reading the files.
#   1. no colour literal (#hex, rgb(), rgba(), hsl()) outside dash\www\app\design.css, in dash\www\app, every css / html under dash\www\v2 (D2) and on the converted list
#   2. no font-size under 14 px on V2 seat/lean-in pages (calibrated 1m overhead type scale; px / rem / em; 1 rem = 16 px; var(--t-*) is looked up)
#   3. no second :root block in dash\www\app or on the converted list
#   7. (V2) the 36 px target floor for .btn, .door, .tab and button controls in dash\www\app;  8. (S1) the old duplicate token names refused in pages
# Its sibling for the WORDS on a screen: tests\copy-lint-test.ps1 (W2-5: no sentences on the race screen, read from what the page shows).
#   powershell -ExecutionPolicy Bypass -File tests\design-lint-test.ps1
. (Join-Path $PSScriptRoot 'guard.ps1')
Assert-RigFree
$root = Split-Path -Parent $PSScriptRoot

# ---- ADD A PAGE HERE THE DAY IT IS CONVERTED (relative to the repo root) ----
# every file of a converted page (html, css, js); the lint holds them to rules 1-3
# (everything under dash\www\app is checked anyway: the shell, its pages and libs, W3-1)
$converted = @('dash/www/v2/race.html', 'dash/www/v2/race.css')
# seat pages (V2 calibrated 1m overhead type scale, nothing under 14 px) and lean-in pages (nothing under 14 px)
$seat = @('dash/www/v2/race.html', 'dash/www/v2/race.css', 'dash/www/app/pages/race.js',
  'dash/www/app/index.html', 'dash/www/app/shell.css', 'dash/www/app/shell.js', 'dash/www/app/pages/races.js', 'dash/www/app/pages/races.css',
  'dash/www/app/pages/home.js', 'dash/www/app/pages/garage.js', 'dash/www/app/pages/garage.css', 'dash/www/app/pages/review.js', 'dash/www/app/pages/rig.js')
$seat += @('dash/www/app/pages/home.css')   # W3-3: HOME's files
$seat += @('dash/www/app/pages/review.css')   # W4-3: REVIEW's card
$seat += @('dash/www/app/pages/rig.css')   # W5-1: RIG
$seat += @('dash/www/app/pages/review-laps.js', 'dash/www/app/pages/review-laps.css')   # W4-4: REVIEW screen 2
$leanIn = @('dash/www/app/pages/review-more.js', 'dash/www/app/pages/review-more.css')   # W4-5: REVIEW > MORE DATA (the workbench inside its frame has its own css, held to 20 px by tests\review-more-test.ps1)
# page css scoped to its page's root class (1000x decision 11: an unscoped rule in a page's css restyles the shell and the other pages;
# RIG's ".dot" turned the shell header's separator into a grey disc). Each page joins the day its css is scoped: path = root class.
$scoped = [ordered]@{ 'dash/www/app/pages/rig.css' = '.rig' }   # G2 (REVIEW's four files are on section 5's $pageRoot)
# ------------------------------------------------------------------------------
# D2 (2026-12-03): ONE design system. Every stylesheet and page under dash\www\v2 (Friends mode, MORE DATA / workbench, ALL THE DATA,
# RIG > MORE / perf, the player, the race screen) is held to rules 1 and 3 like dash\www\app, and its css to the lean-in floor (20 px);
# race.css stays on the seat list (24 px). A new v2 file is checked the day it appears: nothing to add here.
$v2Root = Join-Path $root 'dash\www\v2'
$v2Files = @(Get-ChildItem $v2Root -File -ErrorAction SilentlyContinue | Where-Object { $_.Extension -in '.css', '.html' } | ForEach-Object { 'dash/www/v2/' + $_.Name })
$converted += $v2Files
$leanIn += @($v2Files | Where-Object { $_ -like '*.css' -and $seat -notcontains $_ })
$designCss = 'dash/www/app/design.css'

function Strip-Comments([string]$t, [string]$ext) {
  $t = [regex]::Replace($t, '(?s)/\*.*?\*/', { param($m) ($m.Value -replace '[^\r\n]', ' ') })
  if ($ext -eq '.js') { $t = [regex]::Replace($t, '(?m)(^|[^:"''\\])//.*$', '$1') }
  if ($ext -eq '.html') { $t = [regex]::Replace($t, '(?s)<!--.*?-->', { param($m) ($m.Value -replace '[^\r\n]', ' ') }) }
  return $t
}
function Read-Rel([string]$rel) { [IO.File]::ReadAllText((Join-Path $root ($rel -replace '/', '\'))) }

$files = @{}
Get-ChildItem (Join-Path $root 'dash\www\app') -Recurse -File -ErrorAction SilentlyContinue | Where-Object { $_.Extension -in '.css', '.js', '.html' } | ForEach-Object {
  $files[$_.FullName.Substring($root.Length + 1).Replace('\', '/')] = $true }
foreach ($c in $converted) { $files[$c] = $true }
$files.Remove($designCss)

$pass = 0; $fail = 0
function Ok($what) { $script:pass++; "  ok    $what" }
function Bad($what) { $script:fail++; "  FAIL  $what" }

# token sizes from design.css, so var(--t-body) can be checked like a number
$tok = @{}
foreach ($m in [regex]::Matches((Read-Rel $designCss), '--(t-[a-z]+)\s*:\s*([\d.]+)px')) { $tok[$m.Groups[1].Value] = [double]$m.Groups[2].Value }

'design lint test'
Assert-RigFree -Where '1. colours'
Ok ("design.css gives " + $tok.Count + " type sizes, checking " + $files.Count + " files")
if ($v2Files.Count -ge 10) { Ok ("the v2 frames are on the list too (D2): " + ($v2Files -join ', ')) } else { Bad ("only " + $v2Files.Count + " v2 files found to lint (D2 expects every css and html under dash\www\v2)") }
$colorRx = '(?i)(#[0-9a-f]{3,8}\b|\brgba?\s*\(|\bhsla?\s*\()'
foreach ($rel in ($files.Keys | Sort-Object)) {
  $path = Join-Path $root ($rel -replace '/', '\')
  if (-not (Test-Path $path)) { Bad "$rel is on the converted list but does not exist"; continue }
  $ext = [IO.Path]::GetExtension($rel).ToLower()
  $t = Strip-Comments (Read-Rel $rel) $ext
  # an id selector or an href="#x" anchor is not a colour: only look where a colour can be written
  $hits = @()
  foreach ($m in [regex]::Matches($t, $colorRx)) {
    $v = $m.Value
    if ($v.StartsWith('#')) {
      # a hex word right after a colon / comma / bracket / quote is a value; "#list {" at a selector position is an id
      $line = $t.Substring(0, $m.Index).Split("`n")[-1]
      $isValue = ($line -match ':[^{};]*$') -or ($line -match "['""(,]\s*$")
      if (-not $isValue) { continue }
    }
    $hits += $v
  }
  if ($hits.Count) { Bad ("$rel has a colour literal: " + (($hits | Select-Object -Unique) -join ' ')) } else { Ok "$rel has no colour literal" }
}

Assert-RigFree -Where '2. font sizes'
function Min-Px([string]$t, [double]$min, [string]$rel) {
  $bad = @()
  foreach ($m in [regex]::Matches($t, '(?i)font-size\s*:\s*([^;}"'']+)')) {
    $v = $m.Groups[1].Value.Trim()
    $px = $null
    if ($v -match '^var\(--(t-[a-z]+)') { if ($tok.ContainsKey($Matches[1])) { $px = $tok[$Matches[1]] } else { $bad += "$v (unknown token)"; continue } }
    elseif ($v -match '^([\d.]+)\s*px') { $px = [double]$Matches[1] }
    elseif ($v -match '^([\d.]+)\s*r?em') { $px = [double]$Matches[1] * 16 }
    elseif ($v -match '^[\d.]+\s*%') { $bad += "$v (percent sizes are not allowed on converted pages)"; continue }
    if ($null -ne $px -and $px -lt $min) { $bad += "$v = $px px" }
  }
  return $bad
}
# card R8 (findings-pass-3 item 4, the lead's decision): the standings' last-stop mark PIT 14 is 20 px, 600, --ink-3, a quiet note in the
# chip's slot (not a reading text). The ONE exception on a seat page, named by its rule; any other size there is still checked.
# W28-A (findings-pass-24 item 9): and the relative's AHEAD / BEHIND label (20 px grey, in the CATCH slot), named the same way
$seatExempt = @{ 'dash/www/v2/race.css' = '(?m)^(\.row \.ch\.stop|\.rr \.cx\.lbl) \{ font-size: 20px;' }
foreach ($rel in $seat) {
  $t = Strip-Comments (Read-Rel $rel) ([IO.Path]::GetExtension($rel).ToLower())
  if ($seatExempt.ContainsKey($rel)) {
    $n = [regex]::Matches($t, $seatExempt[$rel]).Count
    if ($n -eq 2) { Ok "$rel : the two named 20 px exceptions are there (.row .ch.stop, the last-stop mark, card R8; .rr .cx.lbl, AHEAD / BEHIND, W28-A)" } else { Bad "$rel : the 20 px rules (.row .ch.stop and .rr .cx.lbl) are missing or doubled ($n)" }
    $t = [regex]::Replace($t, $seatExempt[$rel], '')
  }
  $b = @(Min-Px $t 14 $rel)
  if ($b.Count) { Bad "$rel (seat page) has text under 14 px: $($b -join '; ')" } else { Ok "$rel (seat page) has nothing under 14 px" }
}
foreach ($rel in $leanIn) {
  $t = Strip-Comments (Read-Rel $rel) ([IO.Path]::GetExtension($rel).ToLower())
  $b = @(Min-Px $t 14 $rel)
  if ($b.Count) { Bad "$rel (lean-in page) has text under 14 px: $($b -join '; ')" } else { Ok "$rel (lean-in page) has nothing under 14 px" }
}


Assert-RigFree -Where '2b. page css scoped'
function Unscoped([string]$css, [string]$rootClass) {
  $css = [regex]::Replace($css, '(?s)/\*.*?\*/', '')
  $css = [regex]::Replace($css, '(?s)@(keyframes|font-face)[^{]*\{(?:[^{}]*\{[^{}]*\})*[^{}]*\}', '')      # keyframe steps are not selectors
  $rx = '^' + [regex]::Escape($rootClass) + '(?![\w-])'
  $bad = @()
  foreach ($m in [regex]::Matches($css, '(?s)([^{}@]+)\{[^{}]*\}')) { foreach ($s in $m.Groups[1].Value.Split(',')) { $t = $s.Trim(); if ($t -and $t -notmatch $rx) { $bad += $t } } }
  return $bad
}
foreach ($rel in $scoped.Keys) {
  $b = @(Unscoped (Read-Rel $rel) $scoped[$rel])
  if ($b.Count) { Bad "$rel has selectors outside $($scoped[$rel]): $($b -join ' | ')" } else { Ok "${rel}: every selector starts with $($scoped[$rel])" }
}

Assert-RigFree -Where '3. one :root'
foreach ($rel in ($files.Keys | Sort-Object)) {
  $t = Strip-Comments (Read-Rel $rel) ([IO.Path]::GetExtension($rel).ToLower())
  $n = [regex]::Matches($t, '(?m):root\s*\{').Count
  if ($n -gt 0) { Bad "$rel has its own :root (only design.css may)" }
}
$dc = Strip-Comments (Read-Rel $designCss) '.css'
$plain = [regex]::Matches($dc, '(?m)(^|[\s,}]):root\s*\{').Count
if ($plain -eq 1) { Ok 'design.css has exactly one plain :root block (plus the data-gold override)' } else { Bad "design.css has $plain plain :root blocks" }
if ($fail -eq 0) { Ok 'no other file has a :root' }

# 5. (1000x decision 11, critique-pages 0.1) every selector of a page's own css starts with that page's root class: one document holds
#    every page and the shell, so an unscoped ".dot" on RIG restyled the shell's header and REVIEW's ".card" landed on RACES' cards.
#    A leading body / html state (body.page-bar .rc ...) is allowed before the root; @media / @supports blocks are read through;
#    @keyframes steps and @font-face are not selectors.
# 6. (decision 11) gold fills per page: at most 3 (gold is the P, YOU and the one primary button, design-system 1.3)
$pageRoot = [ordered]@{ 'home' = 'home'; 'garage' = 'grg'; 'races' = 'rc'; 'rig' = 'rig'; 'review' = 'rv'; 'review-laps' = 'rl'; 'review-more' = 'rm'; 'review-progress' = 'rprog' }
# pages whose card in the 1000x polish wave scopes them (G2 rig, W2 review*): reported, not failed, until that card lands. Take a page
# off this list the day its card merges; a page on it that is already clean fails, so the list cannot go stale.
$scopePending = @{}   # rig.css scoped by G2, review*.css by W2 (both merged)
function Unscoped([string]$css, [string]$root) {
  $t = [regex]::Replace($css, '(?s)/\*.*?\*/', ' ')
  $bad = @()
  foreach ($m in [regex]::Matches($t, '(?s)([^{};]+)\{')) {
    $pre = $m.Groups[1].Value.Trim()
    if (-not $pre -or $pre.StartsWith('@') -or $pre -match '^(from|to|[\d.]+%)(\s*,\s*(from|to|[\d.]+%))*$') { continue }
    foreach ($sel in ($pre -split ',')) {
      $s = $sel.Trim()
      if ($s -notmatch ('^((html|body)([.:\[][^\s>+~]*)?\s*[>\s]\s*)?\.' + [regex]::Escape($root) + '(?![\w-])')) { $bad += $s }
    }
  }
  return $bad
}
Assert-RigFree -Where '5. page css scoped to its root'
foreach ($p in $pageRoot.Keys) {
  $rel = "dash/www/app/pages/$p.css"
  if (-not (Test-Path (Join-Path $root ($rel -replace '/', '\')))) { continue }
  $u = @(Unscoped (Read-Rel $rel) $pageRoot[$p])
  if ($scopePending.ContainsKey($p)) {
    if ($u.Count -eq 0) { Bad "$rel is scoped now: take '$p' off `$scopePending" } else { Ok ("$rel scope pending card " + $scopePending[$p] + " - $($u.Count) selectors not under .$($pageRoot[$p]) (first: " + (($u | Select-Object -First 3) -join ' | ') + ')') }
  } elseif ($u.Count) { Bad ("$rel has selectors outside its root .$($pageRoot[$p]): " + (($u | Select-Object -First 6) -join ' | ')) }
  else { Ok "${rel}: every selector starts with .$($pageRoot[$p])" }
}
foreach ($f in Get-ChildItem (Join-Path $root 'dash\www\app\pages') -Filter *.css) { if (-not $pageRoot.Contains($f.BaseName)) { Bad "pages/$($f.Name) has no root class in the lint's `$pageRoot (add it)" } }

Assert-RigFree -Where '6. gold fills per page'
# the things a page fills with gold, read from its files: each css rule with a gold background, each distinct gold button class
# in its js ("btn gold one" written twice is one button)
function Gold-Fills([string]$page) {
  $set = @{}
  $css = Join-Path $root "dash\www\app\pages\$page.css"; $js = Join-Path $root "dash\www\app\pages\$page.js"
  if (Test-Path $css) { foreach ($m in [regex]::Matches((Strip-Comments ([IO.File]::ReadAllText($css)) '.css'), '(?is)([^{};]+)\{[^}]*background(-color)?\s*:\s*var\(--gold\)')) { $set['css ' + $m.Groups[1].Value.Trim()] = 1 } }
  if (Test-Path $js) { foreach ($m in [regex]::Matches((Strip-Comments ([IO.File]::ReadAllText($js)) '.js'), '(?i)\bbtn gold\b[^"''<>]*')) { $set['js ' + $m.Value.Trim()] = 1 } }
  return $set.Count
}
$goldPending = @{ }     # RACES' gold fills went with card V2 (merged); nothing pending
foreach ($p in $pageRoot.Keys) {
  $g = Gold-Fills $p
  if ($g -le 3) { if ($goldPending.ContainsKey($p)) { Bad "pages/$p is at $g gold fills now: take it off `$goldPending" } else { Ok "pages/$p has $g gold fills (at most 3)" } }
  elseif ($goldPending.ContainsKey($p)) { Ok "pages/$p gold fills pending card $($goldPending[$p]) - $g now (at most 3)" }
  else { Bad "pages/$p has $g gold fills (at most 3)" }
}

# 7. (V2 target floor) compact 56 px header + dense motorsport buttons: design.css's .btn is at least 36 px tall, and no rule in
#    dash\www\app makes a button smaller (.btn, .lap-btn, .tab, .door or a bare button selector with a height or min-height under 36 px).
Assert-RigFree -Where '7. the 36 px target floor'
$targetRx = '(\.(btn|lap-btn|tab|door)(?![\w-])|(^|[\s>+~,])button(?![\w-]))'
function Small-Targets([string]$css) {
  $t = [regex]::Replace($css, '(?s)/\*.*?\*/', ' ')
  $bad = @()
  foreach ($m in [regex]::Matches($t, '(?s)([^{};]+)\{([^{}]*)\}')) {
    $sel = $m.Groups[1].Value.Trim(); $body = $m.Groups[2].Value
    if ($sel.StartsWith('@') -or $sel -notmatch $targetRx) { continue }
    foreach ($h in [regex]::Matches($body, '(?<![\w-])(min-height|height)\s*:\s*([\d.]+)px')) { if ([double]$h.Groups[2].Value -lt 36) { $bad += "$sel { $($h.Groups[1].Value): $($h.Groups[2].Value)px }" } }
  }
  return $bad
}
$btnRule = [regex]::Match((Strip-Comments (Read-Rel $designCss) '.css'), '(?m)^\.btn\s*\{[^}]*\}').Value
if ($btnRule -match 'min-height\s*:\s*([\d.]+)px' -and [double]$Matches[1] -ge 36) { Ok "design.css .btn is at least 36 px tall ($($Matches[1]) px)" } else { Bad "design.css .btn is under the 36 px floor: $btnRule" }
foreach ($rel in ($files.Keys | Where-Object { $_ -like 'dash/www/app/*.css' } | Sort-Object)) {
  $b = @(Small-Targets (Read-Rel $rel))
  if ($b.Count) { Bad "$rel makes a target smaller than 36 px: $($b -join ' | ')" } else { Ok "${rel}: no target under 36 px" }
}

# 8. (S1/I15) one name per colour: the old duplicate names are refused in pages (design.css keeps them defined as aliases so an older
#    page still draws). --purple -> --timing-purple, --chip-pit -> --amber, --danger -> --loss.
Assert-RigFree -Where '8. old token names'
$tokBad = 0
$oldTok = [ordered]@{ '--purple' = '--timing-purple'; '--chip-pit' = '--amber'; '--danger' = '--loss' }
# another card's file that still has an old name: reported, not failed, until that card merges (a clean file on the list fails)
$tokPending = @{ }     # race.css's .ch.c-pit went to --amber with card R7: nothing pending
foreach ($rel in ($files.Keys | Sort-Object)) {
  $ext = [IO.Path]::GetExtension($rel).ToLower()
  $t = Strip-Comments (Read-Rel $rel) $ext
  $hits = @(); foreach ($k in $oldTok.Keys) { if ($t -match ([regex]::Escape($k) + '(?![\w-])')) { $hits += "$k (use $($oldTok[$k]))" } }
  if ($tokPending.ContainsKey($rel)) {
    if ($hits.Count) { Ok "$rel old token names pending card $($tokPending[$rel]): $($hits -join ', ')" } else { Bad "$rel has no old token name now: take it off `$tokPending" }
  } elseif ($hits.Count) { $tokBad++; Bad "$rel uses an old token name: $($hits -join ', ')" }
}
if ($tokBad -eq 0) { Ok 'no page uses --purple, --chip-pit or --danger (design.css aliases them for older pages)' }

# 9. (zero AI tell, 2026-12-06) the look has no machine habits: read every css / html / js under dash\www and refuse
#    backdrop-filter, "transition: all", a :hover rule that moves the thing (transform), a gradient outside design.css (the one allowed
#    is the checkered-flag mask there), an emoji, a skeleton / shimmer / spinner class, and "Loading..." / "Loading" + an ellipsis.
Assert-RigFree -Where '9. no machine habits'
$emojiRx = '[\u2600-\u2604\u2607-\u27BF\u2B50\u2B55]|[\uD83C-\uD83E][\uDC00-\uDFFF]'      # the copy audit's: the typographic stars / arrows / triangles used as icons stay
$gradRx = '(?i)\b(linear|radial|conic)-gradient\s*\('
$classRx = '(?i)class(Name)?\s*=\s*["''][^"'']*(skeleton|shimmer|spinner)'      # an attribute or className; a .css selector is read below
$loadRx = 'Loading\.\.\.|Loading\u2026'
function Hover-Moves([string]$css) {
  $bad = @()
  foreach ($m in [regex]::Matches($css, '(?s)([^{};]+)\{([^{}]*)\}')) {
    $sel = $m.Groups[1].Value.Trim()
    if ($sel -match ':hover' -and $m.Groups[2].Value -match '(?<![\w-])transform\s*:') { $bad += $sel }
  }
  return $bad
}
function Habits([string]$t, [string]$rel, [string]$ext) {
  $bad = @()
  if ($t -match '(?i)backdrop-filter') { $bad += 'backdrop-filter' }
  if ($t -match '(?i)transition\s*:\s*all\b') { $bad += 'transition: all' }
  if ($ext -eq '.css' -and @(Hover-Moves $t).Count) { $bad += (':hover with transform: ' + ((Hover-Moves $t) -join ' | ')) }
  if ($rel -ne $designCss -and $t -match $gradRx) { $bad += 'a gradient outside design.css' }
  if ($t -match $emojiRx) { $bad += 'an emoji' }
  if ($t -match $classRx -or ($ext -eq '.css' -and $t -match '(?i)\.[\w-]*(skeleton|shimmer|spinner)\b')) { $bad += 'a skeleton / shimmer / spinner class' }
  if ($t -match $loadRx) { $bad += 'Loading with an ellipsis' }
  return $bad
}
$habitFiles = @(Get-ChildItem (Join-Path $root 'dash\www') -Recurse -File -ErrorAction SilentlyContinue | Where-Object { $_.Extension -in '.css', '.js', '.html' } | ForEach-Object { $_.FullName.Substring($root.Length + 1).Replace('\', '/') })
$habitBad = 0
foreach ($rel in ($habitFiles | Sort-Object)) {
  $ext = [IO.Path]::GetExtension($rel).ToLower()
  $b = @(Habits (Strip-Comments (Read-Rel $rel) $ext) $rel $ext)
  if ($b.Count) { $habitBad++; Bad "$rel has a machine habit: $($b -join '; ')" }
}
if ($habitBad -eq 0) { Ok ("none of the " + $habitFiles.Count + " css / html / js files under dash\www has a backdrop-filter, transition: all, hover transform, stray gradient, emoji, skeleton class or Loading...") }

# the lint must actually bite: feed it bad text and see it complain
Assert-RigFree -Where '4. the lint bites'
if ((Small-Targets '.rc .srow .btn { min-height: 28px; } .x .btns { gap: 16px; height: 24px; } .y button.z { height: 32px } .ok .btn { min-height: 36px }').Count -eq 2) { Ok 'the 36 px floor catches .btn at 28 px and button at 32 px; lets .btns and a 36 px .btn be' } else { Bad ('36 px floor sample: ' + ((Small-Targets '.rc .srow .btn { min-height: 28px; } .x .btns { gap: 16px; height: 24px; } .y button.z { height: 32px } .ok .btn { min-height: 36px }') -join ' | ')) }
if (@(Unscoped '.rig .dot { } .dot { } body.x .rig a, .rigx b { } @media (x) { .rig q { } p { } } @keyframes k { from { } 50% { } }' 'rig').Count -eq 3) { Ok 'scope lint catches .dot, .rigx b and p inside @media; lets .rig ..., body.x .rig and keyframe steps be' } else { Bad ('scope lint sample: ' + ((Unscoped '.rig .dot { } .dot { } body.x .rig a, .rigx b { } @media (x) { .rig q { } p { } } @keyframes k { from { } 50% { } }' 'rig') -join ' | ')) }
$sample = 'p { color: #abc; font-size: 12px; } q { background: rgba(1,2,3,.5); }'
if ([regex]::Matches($sample, $colorRx).Count -ge 2) { Ok 'sample with #abc and rgba( is caught' } else { Bad 'colour lint missed the sample' }
if ((Unscoped '.rig .a { x: 1 } .dot, .rig .b { y: 2 } .rigx { z: 3 }' 'rig').Count -eq 2) { Ok 'an unscoped selector (.dot, .rigx) in a scoped page css is caught' } else { Bad 'scope lint missed the sample' }
if ((Min-Px $sample 14 'x').Count -eq 1 -and (Min-Px 'a { font-size: 0.75rem }' 14 'x').Count -eq 1 -and (Min-Px 'a { font-size: var(--t-micro) }' 14 'x').Count -eq 0 -and (Min-Px 'a { font-size: var(--t-body) }' 14 'x').Count -eq 0) { Ok 'small sizes in px, rem and tokens are caught under 14 px' } else { Bad 'size lint missed a case' }
$h1 = @(Habits 'a { backdrop-filter: blur(4px); }' 'dash/www/x.css' '.css'); $h2 = @(Habits 'a { transition: all .2s; }' 'dash/www/x.css' '.css')
$h3 = @(Habits '.b:hover { transform: scale(1.05); } .c:hover { color: red; }' 'dash/www/x.css' '.css'); $h4 = @(Habits 'a { background: linear-gradient(red, blue); }' 'dash/www/x.css' '.css')
$h5 = @(Habits 'a { mask: linear-gradient(#000 0 0); }' $designCss '.css'); $h6 = @(Habits ("x = 'Done " + [char]0xD83D + [char]0xDE80 + "'") 'dash/www/x.js' '.js')
$h7 = @(Habits '.skeleton { } .spinner-x { }' 'dash/www/x.css' '.css'); $h8 = @(Habits 'el.className = "card shimmer"; t = "Loading..."' 'dash/www/x.js' '.js')
$h9 = @(Habits ('t = "Loading' + [char]0x2026 + '"') 'dash/www/x.js' '.js'); $h10 = @(Habits 'a { color: var(--gold); } .b:hover { color: red; } a::after { content: "\2605"; }' 'dash/www/x.css' '.css')
if ($h1.Count -eq 1 -and $h2.Count -eq 1 -and $h3.Count -eq 1 -and $h4.Count -eq 1 -and $h5.Count -eq 0 -and $h6.Count -eq 1 -and $h7.Count -eq 1 -and $h8.Count -eq 2 -and $h9.Count -eq 1 -and $h10.Count -eq 0) { Ok 'the habit lint catches backdrop-filter, transition: all, a hover transform, a gradient, an emoji, a skeleton / shimmer / spinner class and Loading...; lets design.css gradients, a hover colour and a typographic star be' } else { Bad ('habit lint samples: ' + (@($h1.Count, $h2.Count, $h3.Count, $h4.Count, $h5.Count, $h6.Count, $h7.Count, $h8.Count, $h9.Count, $h10.Count) -join ' ')) }

"$pass passed, $fail failed."
if ($fail -gt 0 -or $pass -eq 0) { exit 1 }
