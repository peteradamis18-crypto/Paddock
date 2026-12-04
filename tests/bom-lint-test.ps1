# bom-lint-test.ps1 - every PowerShell script that holds non-ASCII text carries the UTF-8 marker (BOM). Windows PowerShell 5.1
# reads a BOM-less file as ANSI: its arrows, dashes and degree signs become mojibake and a test fails on its own expectations
# (2026-12-03: races-page 117/7, ac-test 52/1, deck-races a parse error). Offline, a second.
. (Join-Path $PSScriptRoot 'guard.ps1')
$root = Split-Path -Parent $PSScriptRoot
$pass = 0; $fail = 0
foreach ($f in (Get-ChildItem (Join-Path $root 'tests') -Filter *.ps1) + (Get-ChildItem (Join-Path $root 'tests\tools') -Filter *.ps1) + (Get-ChildItem (Join-Path $root 'tools') -Filter *.ps1) + (Get-ChildItem $root -Filter *.ps1) + (Get-ChildItem (Join-Path $root 'dash') -Filter *.ps1)) {
  $b = [IO.File]::ReadAllBytes($f.FullName)
  $bom = $b.Length -ge 3 -and $b[0] -eq 0xEF -and $b[1] -eq 0xBB -and $b[2] -eq 0xBF
  $hi = $false; foreach ($x in $b) { if ($x -gt 0x7F) { $hi = $true; break } }
  if ($hi -and -not $bom) { $fail++; "  FAIL  $($f.FullName.Replace($root + '\', '')) holds non-ASCII text without the UTF-8 marker" } else { $pass++ }
}
"bom-lint: $pass ok, $fail FAIL"
if ($fail) { exit 1 }