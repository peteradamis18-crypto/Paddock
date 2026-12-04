# deck-d4-lib.ps1 (card D4): what tests\deck-review-test.ps1 and tests\tools\d4-pictures.ps1 share. Dot-source tests\deck-harness.ps1
# first (from the tree whose add-on is drawn: the pictures script draws the "before" from a copy of main), then this file.
#   Build-D4Harness   the add-on page in the pretend Stream Deck app with the keys the mock lacks: RACES (5,0), REVIEW (6,0), RIG (4,0), DRIVE
#                     (the live key, 1,0) and their profiles; pretend race pictures; anything without a pretend answer gets {} (never the real irdash)
#   New-D4Library     a RACES list: n races, the newest ended $LastEndedMin minutes ago
#   Read-D4Review     the review engine's answers the page's own test uses (tests\fixtures\review\card-*.json)
#   Save-D4Keys       a picture of some opener keys side by side (the deck's MAIN keys are not tiles of a profile)

function Build-D4Harness([string]$PluginPath, [string]$OutPath) {
  $url = Build-DeckHarness $PluginPath $OutPath
  $h = [IO.File]::ReadAllText($OutPath)
  $h = $h.Replace("TILE.RigConfirm = 'confirm';", "TILE.RigConfirm = 'confirm'; OPEN.push(['k-races', 'com.peter.rigintro.races', 5, 0], ['k-review', 'com.peter.rigintro.review', 6, 0], ['k-rig', 'com.peter.rigintro.rig', 4, 0], ['k-drive', 'com.peter.rigintro.live', 1, 0, { what: 'drive' }]); TILE.RigRaces = 'races'; TILE.RigReview = 'review';")
  $h = $h.Replace('M.wake = function', 'M.openKeys = () => OPEN.map(k => k[0]); M.wake = function')
  $h = $h.Replace("return realFetch(url, opt);", "return Promise.resolve(new Response('{}', { headers: { 'Content-Type': 'application/json' } }));")
  # the summary carries the pick (/mydrive) and the doctor; races pictures are drawn here (a JPEG made on a canvas)
  $js = @'
(function () {
  window.__errs = []; window.addEventListener('error', e => window.__errs.push(String(e.message))); window.addEventListener('unhandledrejection', e => window.__errs.push('rej ' + String(e.reason)));
  const f = window.fetch;
  window.fetch = function (url, opt) {
    const u = String(url);
    if (u.indexOf('/api/library/thumb') >= 0) {
      const q = new URL(u), id = q.searchParams.get('id'), w = +q.searchParams.get('w');
      return new Promise(res => {
        const c = document.createElement('canvas'); c.width = w; c.height = w === 144 ? 144 : Math.round(w * 9 / 16); const g = c.getContext('2d');
        const hue = (parseInt(id.replace(/\D/g, '') || '0', 10) * 47) % 360;
        const sky = g.createLinearGradient(0, 0, 0, c.height); sky.addColorStop(0, 'hsl(' + hue + ',55%,55%)'); sky.addColorStop(0.55, 'hsl(' + hue + ',40%,78%)'); sky.addColorStop(1, '#556');
        g.fillStyle = sky; g.fillRect(0, 0, c.width, c.height);
        g.fillStyle = '#3a3d44'; g.beginPath(); g.moveTo(c.width * 0.3, c.height); g.lineTo(c.width * 0.45, c.height * 0.55); g.lineTo(c.width * 0.55, c.height * 0.55); g.lineTo(c.width * 0.8, c.height); g.fill();
        c.toBlob(b => res(new Response(b, { headers: { 'Content-Type': 'image/jpeg' } })), 'image/jpeg', 0.85);
      });
    }
    return f.apply(this, arguments);
  };
})();
'@
  $cut = $h.IndexOf('</script>')
  $h = $h.Substring(0, $cut) + $js + $h.Substring($cut)
  [IO.File]::WriteAllText($OutPath, $h, (New-Object Text.UTF8Encoding($false)))
  return $url
}

$script:D4Tracks = @('Road Atlanta', 'Watkins Glen International', 'Circuit de Spa-Francorchamps', 'Nurburgring Nordschleife', 'Lime Rock Park', 'Mount Panorama', 'Laguna Seca', 'Daytona')
function New-D4Library([int]$N = 8, [int]$LastEndedMin = 2880, $States = @{}) {
  $now = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds(); $rows = @()
  for ($i = 0; $i -lt $N; $i++) {
    $id = 'r{0:d2}' -f $i; $sec = 1500
    $st = if ($States.ContainsKey($id)) { $States[$id] } else { @{ kind = 'none' } }
    $start = $now - ($LastEndedMin * 60000) - $sec * 1000 - $i * 86400000
    $rows += @{ id = $id; track = $script:D4Tracks[$i % $script:D4Tracks.Count]; config = ''; car = 'Toyota GR86'; type = 'Race'; isRace = $true; startMs = $start; sec = $sec; laps = 14; counted = 13
      best = 93.832; bestLap = 4; mb = 1100; kept = ($i -eq 2); thumb = $true; state = $st; min = 25; saved = ($i -eq 2) }
  }
  @{ storage = @{ usedGb = 412; freeGb = 283; trashGb = 0; lowSpace = $false }; races = $rows }
}

function Read-D4Review([string]$Root, [string]$Name) { [IO.File]::ReadAllText((Join-Path $Root "tests\fixtures\review\$Name.json"), [Text.Encoding]::UTF8) }

# the given opener keys (by context) in a row, each with a caption under it
function Save-D4Keys($page, [string[]]$Ctx, [string[]]$Caption, [string]$Path) {
  $cj = ($Ctx | ForEach-Object { "'$_'" }) -join ','; $tj = ($Caption | ForEach-Object { "'$_'" }) -join ','
  $r = Invoke-DeckJs $page @"
(async () => {
  const ctx = [$cj], cap = [$tj], cv = document.createElement('canvas'); cv.width = ctx.length * 190 + 10; cv.height = 210; const g = cv.getContext('2d');
  g.fillStyle = '#333'; g.fillRect(0, 0, cv.width, cv.height); let n = 0;
  for (let i = 0; i < ctx.length; i++) {
    const u = __sd.images[ctx[i]]; g.fillStyle = '#ddd'; g.font = '16px sans-serif'; g.textAlign = 'center'; g.fillText(cap[i] || '', i * 190 + 95, 196);
    if (!u) continue; n++;
    await new Promise(res => { const im = new Image(); im.onload = () => { g.drawImage(im, i * 190 + 23, 14, 144, 144); res(); }; im.src = u; });
  }
  return { n, png: cv.toDataURL('image/png') };
})()
"@
  Save-DataUrlPng $r.png $Path
  return $r.n
}
