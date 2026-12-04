# live-shots.ps1 - the lead's tool (W10-F): five pictures of the LIVE irdash, taken in headless Chrome (nothing on Peter's screens).
# home, races, review, rig and the race page (forced with ?race, as shell.js does) from http://localhost:8199/app/index.html?intro=0&page=<p>
# into tests\shots\live\<page>.png; prints each file's size. It only GETs: no key, no click, no POST.
#   powershell -ExecutionPolicy Bypass -File tests\live-shots.ps1
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
. (Join-Path $PSScriptRoot 'guard.ps1')
Assert-RigFree
. (Join-Path $PSScriptRoot 'tools\cdp-lib.ps1')
try { [Diagnostics.Process]::GetCurrentProcess().PriorityClass = 'BelowNormal' } catch { }
$out = Join-Path $PSScriptRoot 'shots\live'
New-Item -ItemType Directory -Force $out | Out-Null
$base = 'http://localhost:8199/app/index.html?intro=0'
# name, the query that picks it; the race page is forced (no session needed)
$pages = @(
  @{ name = 'home'; q = '&page=home' },
  @{ name = 'races'; q = '&page=races' },
  @{ name = 'review'; q = '&page=review' },
  @{ name = 'rig'; q = '&page=rig' },
  @{ name = 'race'; q = '&race' }
)
$port = 9499
foreach ($p in $pages) {
  $file = Join-Path $out ($p.name + '.png')
  try {
    Cdp-Open ($base + $p.q) 1920 1080 $port
    Start-Sleep -Seconds 5            # the page draws from the live data stream; give it a moment
    Cdp-Shot $file
  } catch { "$($p.name): FAILED $($_.Exception.Message)" }
  finally { Cdp-Close }
  $port++
  if (Test-Path $file) { "{0}: {1:N0} bytes  {2}" -f $p.name, (Get-Item $file).Length, $file } else { "$($p.name): no picture" }
}
