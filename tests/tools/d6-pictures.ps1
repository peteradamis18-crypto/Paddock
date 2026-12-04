# d6-pictures.ps1 (card D6): the deck pictures before / after, through tests\deck-harness.ps1 (headless Chrome, the pretend Stream Deck app,
# pretend irdash answers; nothing reaches the real irdash, Stream Deck or Windows).
#   -Root  the tree whose add-on is drawn (a copy of main for "before"; this tree for "after")   -Tag  before | after   -Sheets  a scratch folder
# Writes tests\shots\rework\d6-<screen>-<tag>.png of THIS tree: REVIEW (a practice and a race), AI RACE (ready, and a start that backed out),
# SOUND, MORE (tools\deck-render.ps1 -Out <Sheets>: the static page) and the OFFICIAL key's states (plain, 14 MIN, 7 MIN out of a session,
# 8 MIN in a Test Drive, QUIT 4:55 in a Test Drive) beside the AI RACE key after a failed start.
#   powershell -ExecutionPolicy Bypass -File tests\tools\d6-pictures.ps1 -Tag after -Sheets <scratch folder>
param([string]$Root = '', [ValidateSet('before', 'after')][string]$Tag = 'after', [string]$Sheets = '', [int]$Port = 12631)
$ErrorActionPreference = 'Continue'
$env:PADDOCK_TEST = '1'
$here = Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path))
if (-not $Root) { $Root = $here }
if (-not $Sheets) { $Sheets = Join-Path $env:TEMP "d6-keysheets-$Tag" }
try { [Diagnostics.Process]::GetCurrentProcess().PriorityClass = 'BelowNormal'; [Diagnostics.Process]::GetCurrentProcess().ProcessorAffinity = 3 } catch { }
. (Join-Path $Root 'tests\deck-harness.ps1')
. (Join-Path $here 'tests\deck-d4-lib.ps1')
. (Join-Path $here 'tests\deck-fixtures.ps1')
$shots = Join-Path $here 'tests\shots\rework'; New-Item -ItemType Directory -Force $shots | Out-Null
function Shot($name) { Join-Path $shots "d6-$name-$Tag.png" }

# ---- MORE: the static page, from the tree's own renderer into a scratch folder ----
New-Item -ItemType Directory -Force $Sheets | Out-Null
$o = & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $Root 'tools\deck-render.ps1') -Out $Sheets 2>&1 | ForEach-Object { "$_" }
"  deck-render: $($o -join ' ')"
if (Test-Path (Join-Path $Sheets 'preview-MORE.png')) { Copy-Item (Join-Path $Sheets 'preview-MORE.png') (Shot 'more') -Force; "  more" }
if (Test-Path (Join-Path $Sheets 'preview-MAIN.png')) { Copy-Item (Join-Path $Sheets 'preview-MAIN.png') (Shot 'main') -Force; "  main" }

$html = Join-Path $env:TEMP "d6-pictures-$Tag.html"
$url = Build-D4Harness (Join-Path $Root 'deck-intro\plugin.html') $html
$h = [IO.File]::ReadAllText($html).Replace("['k-rig', 'com.peter.rigintro.rig', 4, 0]", "['k-rig', 'com.peter.rigintro.rig', 4, 0], ['k-official', 'com.peter.rigintro.official', 3, 0]")
[IO.File]::WriteAllText($html, $h, (New-Object Text.UTF8Encoding($false)))
$fx = @{ '/guest' = @{}; '/overlays' = @{}; '/replay' = @{ ready = $false }; '/showcase' = @{ seq = 0; play = $false; driving = $false }; '/sound' = @{ ready = $false }; '/ac' = @{ connected = $false }
  '/mydrive' = @{ ready = $true }; '/doctor' = @{ ranAt = '2026-12-03T20:00:00'; running = $false; ok = 9; warn = 0; bad = 1 } }
$snd = (New-SoundFixture) | ConvertTo-Json -Depth 8 -Compress
$mdf = New-MyDriveFixture; $mdf.choice.layout = 'Full Course'; $mdJ = $mdf | ConvertTo-Json -Depth 8 -Compress
$b = Start-DeckBrowser $Port
try {
  $page = New-DeckPage $b $url -Hidden
  Start-Sleep -Milliseconds 600
  Start-DeckAddon $page $fx
  $rv = Read-D4Review $here 'card-practice-8'; $rvRace = Read-D4Review $here 'card-race'
  Start-Sleep -Seconds 3
  $fmtFile = 'file:///' + ((Join-Path $here 'dash\www\app\lib\format.js') -replace '\\', '/')
  $null = Invoke-DeckJs $page "(async () => { __sd.fmtSrc = '$fmtFile'; fmtLoad.at = -1e9; fmtLoad.state = 'none'; loadFmt(); for (let i = 0; i < 40 && !(window.Fmt && Fmt.lap); i++) await __sd.sleep(50); return 1; })()"
  $null = Invoke-DeckJs $page @"
(async () => {
  try { await document.fonts.load('600 30px Bahnschrift'); } catch (e) { }
  window.__rv8 = $rv; window.__rvRace = $rvRace;
  window.__states = [
    ['review', () => { Review.drives = []; Review.drive = 0; Review.j = window.__rv8; Review.n = null; return Review; }],
    ['review-race', () => { Review.drives = []; Review.drive = 0; Review.j = window.__rvRace; Review.n = null; return Review; }],
    ['airace', () => { MyDrive.m = $mdJ; MyDrive.lvl = { ready: true, level: 'medium', mode: 'fixed', kids: false }; MyDrive.view = 'home'; MyDrive.fail = null; MyDrive.failSkip = null; return MyDrive; }],
    ['airace-failed', () => { MyDrive.m = Object.assign($mdJ, { phase: 'failed', aiStatus: 'UI CHANGED', msg: 'AI race stopped: Summary did not show the chosen car and track' }); MyDrive.lvl = { ready: true, level: 'medium', mode: 'fixed', kids: false }; MyDrive.view = 'home'; MyDrive.fail = null; MyDrive.failSkip = null; return MyDrive; }],
    ['sound', () => { Sound.s = $snd; Sound.local = {}; return Sound; }],
  ];
  window.__sheet = async s => {
    s.regions = s.build(); s.dirty = true; s.drawCanvas();
    const cv = document.createElement('canvas'); cv.width = 1212; cv.height = 612; const g = cv.getContext('2d'); g.fillStyle = '#333'; g.fillRect(0, 0, cv.width, cv.height);
    for (let r = 0; r < 4; r++) for (let c = 0; c < 8; c++) {
      const reg = s.regionAt(c, r); let src = s.canvas, sx = c * PX, sy = r * PX;
      if (reg && reg.key && reg.w === 1 && reg.h === 1) { const t = document.createElement('canvas'); t.width = t.height = PX; KEYART.drawKey(t.getContext('2d'), 0, 0, PX, reg.key); src = t; sx = 0; sy = 0; }
      g.drawImage(src, sx, sy, PX, PX, c * 150 + 6, r * 150 + 6, 138, 138);
    }
    return cv.toDataURL('image/png');
  };
  return 1;
})()
"@
  foreach ($n in @(Invoke-DeckJs $page '__states.map(x => x[0])')) {
    $png = Invoke-DeckJs $page "(async () => { const f = __states.find(x => x[0] === '$n')[1]; return await __sheet(f()); })()"
    Save-DataUrlPng $png (Shot $n); "  $n"
  }

  # ---- the OFFICIAL key's states and the AI RACE key after a failed start ----
  $null = Invoke-DeckJs $page @"
(async () => {
  const at = ms => new Date(Date.now() + ms).toISOString(), keep = (k, as) => { __sd.images[as] = __sd.images[k]; };
  const O = Official, M = MyDrive;
  for (const [ms, sess, test, drv, as] of [[0, false, false, false, 'k-o0'], [14 * 60000 + 500, false, false, false, 'k-o1'], [7 * 60000 + 20500, false, false, false, 'k-o2'],
                                            [8 * 60000 + 30000, true, true, true, 'k-o3'], [4 * 60000 + 55500, true, true, true, 'k-o4']]) {
    O.pick = ms ? { mode: 'race', raceAt: at(ms) } : null; O.session = sess; O.race = { session: sess, test }; O.driving = drv; O.keyIcon(true); keep('k-official', as);
  }
  M.m = Object.assign($mdJ, { phase: 'failed', aiStatus: 'UI CHANGED', msg: 'AI race stopped: Summary did not show the chosen car and track' }); M.fail = null; M.failSkip = null; M.keyIcon(true); keep('k-mydrive', 'k-ai');
  return 1;
})()
"@
  Start-Sleep -Milliseconds 600
  $n = Save-D4Keys $page @('k-o0', 'k-o1', 'k-o2', 'k-o3', 'k-o4', 'k-ai') @('NO RACE', 'T-14 MIN', 'T-7 OUT OF CAR', 'TEST DRIVE T-8', 'TEST DRIVE T-5', 'AI RACE FAILED') (Shot 'official-keys'); "  official keys ($n)"
  $e = @(Invoke-DeckJs $page 'window.__errs')
  if ($e.Count) { '  page errors: ' + ($e -join ' | ') }
}
finally { Stop-DeckBrowser $b }
