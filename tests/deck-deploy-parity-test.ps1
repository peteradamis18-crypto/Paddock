# deck-deploy-parity-test.ps1 (Wave 2): Pure read-only SHA-256 deploy parity check.
# Safe to run while Peter is racing (reads files only; never restarts apps or touches iRacing).
# Verifies:
#   1. irdeck.exe SHA-256 matches every keys\*.exe copy (and every keys.map entry has an exe).
#   2. deck\keyart.js SHA-256 matches %APPDATA%\Elgato\StreamDeck\Plugins\com.peter.rigintro.sdPlugin\keyart.js.
#   3. deck\layout.json (wrapped as layout.js) SHA-256 matches %APPDATA%\...\layout.js.
#   4. deck-intro\plugin.html (secret normalized) & install.ps1 $ver match the installed Stream Deck add-on.
#
#   powershell -NoProfile -ExecutionPolicy Bypass -File tests\deck-deploy-parity-test.ps1
$ErrorActionPreference = 'Continue'
$root = Split-Path -Parent $PSScriptRoot
$pass = 0; $fail = 0
function Section($s) { ''; $s }
function Check($what, $ok, $why = '') {
  if ($ok) { $script:pass++; "  ok    $what" }
  else     { $script:fail++; "  FAIL  $what$(if ($why) { ' -> ' + $why })" }
}
function Sha256File([string]$path) {
  if (-not (Test-Path -LiteralPath $path)) { return '' }
  return (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLowerInvariant()
}
function Sha256Text([string]$text) {
  $sha = [Security.Cryptography.SHA256]::Create()
  try {
    $bytes = [Text.Encoding]::UTF8.GetBytes($text)
    return (-join ($sha.ComputeHash($bytes) | ForEach-Object { $_.ToString('x2') }))
  } finally { $sha.Dispose() }
}

'deck deploy parity test (Wave 2, read-only)'

Section '1. irdeck.exe vs keys\*.exe SHA-256 parity'
$irdeck = Join-Path $root 'irdeck.exe'
$keysDir = Join-Path $root 'keys'
$srcHash = Sha256File $irdeck
Check 'irdeck.exe exists at repo root' ([bool]$srcHash) $irdeck

$keyExes = @(Get-ChildItem -LiteralPath $keysDir -Filter '*.exe' -File -ErrorAction SilentlyContinue)
Check "keys\ has key exe copies ($($keyExes.Count) found)" ($keyExes.Count -gt 0) $keysDir

$mismatch = @()
foreach ($k in $keyExes) {
  $h = Sha256File $k.FullName
  if ($h -ne $srcHash) { $mismatch += "$($k.Name) ($($h.Substring(0,8)) != $($srcHash.Substring(0,8)))" }
}
Check "every keys\*.exe matches irdeck.exe SHA-256 ($($keyExes.Count) checked)" ($srcHash -and $mismatch.Count -eq 0) ($mismatch -join '; ')

$mapPath = Join-Path $keysDir 'keys.map'
$mapMissing = @()
if (Test-Path -LiteralPath $mapPath) {
  foreach ($ln in (Get-Content -LiteralPath $mapPath -Encoding UTF8)) {
    if ($ln -match '^([^=]+)=') {
      $name = $Matches[1].Trim()
      if ($name -and -not (Test-Path -LiteralPath (Join-Path $keysDir "$name.exe"))) { $mapMissing += "$name.exe" }
    }
  }
}
Check 'keys\keys.map exists and every mapped exe is present in keys\' ((Test-Path -LiteralPath $mapPath) -and $mapMissing.Count -eq 0) ($mapMissing -join ', ')

Section '2. deck\keyart.js & deck\layout.json vs installed Stream Deck plugin'
$pluginDir = Join-Path $env:APPDATA 'Elgato\StreamDeck\Plugins\com.peter.rigintro.sdPlugin'
$instOk = Test-Path -LiteralPath $pluginDir
Check "installed add-on folder exists ($pluginDir)" $instOk

$srcKeyart = Join-Path $root 'deck\keyart.js'
$dstKeyart = Join-Path $pluginDir 'keyart.js'
$kaSrcH = Sha256File $srcKeyart
$kaDstH = Sha256File $dstKeyart
Check 'deck\keyart.js SHA-256 matches installed plugin keyart.js' ($kaSrcH -and $kaSrcH -eq $kaDstH) "src=$($kaSrcH.Substring(0,[Math]::Min(12,$kaSrcH.Length))) dst=$($kaDstH.Substring(0,[Math]::Min(12,$kaDstH.Length)))"

$srcLayoutPath = Join-Path $root 'deck\layout.json'
$dstLayoutPath = Join-Path $pluginDir 'layout.js'
$layExpected = if (Test-Path -LiteralPath $srcLayoutPath) { 'window.DECK_LAYOUT = ' + [IO.File]::ReadAllText($srcLayoutPath, [Text.Encoding]::UTF8) + ';' } else { '' }
$laySrcH = if ($layExpected) { Sha256Text $layExpected } else { '' }
$layDstH = Sha256File $dstLayoutPath
Check 'deck\layout.json (wrapped as layout.js) SHA-256 matches installed plugin layout.js' ($laySrcH -and $laySrcH -eq $layDstH) "src=$($laySrcH.Substring(0,[Math]::Min(12,$laySrcH.Length))) dst=$($layDstH.Substring(0,[Math]::Min(12,$layDstH.Length)))"

Section '3. deck-intro\plugin.html & manifest version parity'
$srcPlug = Join-Path $root 'deck-intro\plugin.html'
$dstPlug = Join-Path $pluginDir 'plugin.html'
$norm = { param($p) if (-not (Test-Path -LiteralPath $p)) { '' } else { ([IO.File]::ReadAllText($p, [Text.Encoding]::UTF8) -replace "const PADDOCK_SECRET = '[^']*';", "const PADDOCK_SECRET = '<NORM>';") } }
$plSrcH = Sha256Text (& $norm $srcPlug)
$plDstH = Sha256Text (& $norm $dstPlug)
Check 'deck-intro\plugin.html (secret normalized) SHA-256 matches installed plugin.html' ($plSrcH -and $plSrcH -eq $plDstH) "src=$($plSrcH.Substring(0,[Math]::Min(12,$plSrcH.Length))) dst=$($plDstH.Substring(0,[Math]::Min(12,$plDstH.Length)))"

$instScript = [IO.File]::ReadAllText((Join-Path $root 'deck-intro\install.ps1'), [Text.Encoding]::UTF8)
$srcVer = [regex]::Match($instScript, "\`$ver\s*=\s*'([^']+)'").Groups[1].Value
$dstManPath = Join-Path $pluginDir 'manifest.json'
$dstVer = ''
if (Test-Path -LiteralPath $dstManPath) {
  try { $dstVer = ([IO.File]::ReadAllText($dstManPath, [Text.Encoding]::UTF8) | ConvertFrom-Json).Version } catch { }
}
Check "installed plugin manifest.json Version ($dstVer) matches deck-intro\install.ps1 (`$ver = $srcVer)" ($srcVer -and $dstVer -eq $srcVer)

''; "$pass ok, $fail FAIL"
if ($fail -gt 0) { exit 1 }
