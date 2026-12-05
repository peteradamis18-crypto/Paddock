# race-fixture-gen.ps1 - writes the 1000x data contract (docs\rework\1000x\PLAN.md section 3) into tests\fixtures\race\*.json:
# board, rel, sectors, fastest, grid, gained, rejoin and the new lap object, from ONE pretend field per fixture, so the standings,
# the relative, the sectors and the map dots agree with each other. Also writes session-multi3.json (3 classes, 24 cars) and the
# SplitTimeInfo sectors into the session fixtures. Re-run after changing a fixture's spec below; the output is deterministic.
#   "_track": [[CarIdx, CarIdxLap, CarIdxLapDistPct], ...] is for the tests' stand-in stream only (tests\tools\race-stub.js):
#   it puts each car on the map where the board says it is. irdash never sends it; the page never reads it.
#   Card R6 adds the phases and the field sizes Peter meets next (findings-next I17): race-grid, race-formation, race-lap1, race-final
#   (white flag), race-finished (chequered, cool-down lap), race-black (his black flag), race-three (3 cars, session-three) and
#   race-sixty (60 cars in 4 classes, session-multi4); each carries "phase" (and "pen") as irdash's racelive.cs sends them.
#   powershell -ExecutionPolicy Bypass -File tests\tools\race-fixture-gen.ps1 [-Only race-grid,race-final]   (-Only: just those, sessions untouched)
param([string[]]$Only = @())
$ErrorActionPreference = 'Stop'
$Only = @($Only | ForEach-Object { $_ -split ',' } | ForEach-Object { $_.Trim() } | Where-Object { $_ })     # -File passes "a,b" as one string
$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$dir = Join-Path $root 'tests\fixtures\race'
$inv = [Globalization.CultureInfo]::InvariantCulture
$STARTS = @(0, 0.1679, 0.4423, 0.7871)

# ---------------- a tiny JSON writer (key order kept, invariant numbers) ----------------
function J($v) {
  if ($null -eq $v) { return 'null' }
  if ($v -is [bool]) { if ($v) { return 'true' } else { return 'false' } }
  if ($v -is [string]) { return '"' + ($v -replace '\\', '\\' -replace '"', '\"') + '"' }
  if ($v -is [int] -or $v -is [long]) { return $v.ToString($inv) }
  if ($v -is [double] -or $v -is [decimal] -or $v -is [single]) {
    $d = [double]$v; if ([math]::Abs($d - [math]::Round($d)) -lt 1e-9) { return ([long][math]::Round($d)).ToString($inv) }
    return ([math]::Round($d, 6)).ToString('0.######', $inv) }
  if ($v -is [Collections.IDictionary]) { return '{' + ((@($v.Keys) | ForEach-Object { (J ([string]$_)) + ':' + (J $v[$_]) }) -join ',') + '}' }
  if ($v -is [Management.Automation.PSCustomObject]) { return '{' + ((@($v.PSObject.Properties) | ForEach-Object { (J $_.Name) + ':' + (J $_.Value) }) -join ',') + '}' }
  if ($v -is [Collections.IEnumerable]) { return '[' + ((@($v) | ForEach-Object { J $_ }) -join ',') + ']' }
  return (J ([string]$v))
}
function R3($x) { if ($null -eq $x) { return $null }; return [math]::Round([double]$x, 3) }
$script:seed = [long]7
function Rnd() { $script:seed = ([long]$script:seed * [long]1103515245 + [long]12345) % [long]2147483648; return [double]$script:seed / 2147483648.0 }
function Short($n) { $w = @(([string]$n).Trim() -split '\s+'); $s = $w[$w.Count - 1] -replace '\d+$', ''; if (-not $s) { $s = $w[$w.Count - 1] }; return $s }

# ---------------- the sessions ----------------
$splits = [ordered]@{ Sectors = @(0..3 | ForEach-Object { [ordered]@{ SectorNum = [string]$_; SectorStartPct = ($STARTS[$_]).ToString('0.000000', $inv) } }) }
function Read-Json($name) { return [IO.File]::ReadAllText((Join-Path $dir "$name.json")) | ConvertFrom-Json }
function Write-Json($name, $obj) {
  if ($Only.Count -and ($Only -notcontains $name)) { return }        # -Only: the other files stay as they are
  [IO.File]::WriteAllText((Join-Path $dir "$name.json"), (J $obj), (New-Object Text.UTF8Encoding $false)) }
function Set-Key($obj, $k, $v) { if ($obj.PSObject.Properties[$k]) { $obj.$k = $v } else { $obj | Add-Member -NotePropertyName $k -NotePropertyValue $v } }

$sessions = @{}
foreach ($sn in 'session-single', 'session-multi') {
  $s = Read-Json $sn
  foreach ($d in $s.DriverInfo.Drivers) { if ($d.PSObject.Properties['CarClassEstLapTime']) { $d.CarClassEstLapTime = $(if ($d.CarClassID -eq '4084') { '116.8' } else { '110.4' }) } }
  Set-Key $s 'SplitTimeInfo' $splits
  Write-Json $sn $s
  $sessions[$sn] = $s
}
# 3 classes, 24 cars (an IMSA-style field): Peter (CarIdx 2, #3) in GT3
$s3 = Read-Json 'session-single'
$names = @('Alex Moreau', 'Ben Hartley', 'Peter Adamis', 'Dan Okafor', 'Eva Lindqvist', 'Finn Walsh', 'Gita Rao', 'Hugo Brandt', 'Ines Varga',
  'Jon Petrov', 'Kai Nakamura', 'Lena Fischer', 'Marco Bellini', 'Nina Kowalski', 'Omar Haddad', 'Paula Ortega', 'Quinn Murphy', 'Rosa Delgado',
  'Sam Whitaker11', 'Tomas Lindgren', 'Uma Castellano', 'Victor Mbeki', 'Wes Harrington', 'Yara Solberg')
$nums = @('6', '10', '3', '01', '31', '24', '52', '04', '11', '7', '18', '33', '74', '8', '20', '14', '27', '44', '64', '57', '96', '12', '23', '78')
$cls3 = @{}; foreach ($i in 0, 1, 3, 5, 7, 9) { $cls3[$i] = 'GTP' }; foreach ($i in 4, 6, 8, 10, 11, 12) { $cls3[$i] = 'LMP2' }
$clsDef = @{ GTP = @('4074', '0xffda59', '98.2'); LMP2 = @('2523', '0x33ceff', '103.9'); GT3 = @('4083', '0xff5888', '110.4') }
$drv = @()
for ($i = 0; $i -lt 24; $i++) {
  $c = $(if ($cls3.ContainsKey($i)) { $cls3[$i] } else { 'GT3' }); $def = $clsDef[$c]
  $drv += [ordered]@{ CarIdx = [string]$i; UserName = $names[$i]; TeamName = $names[$i]; CarNumber = $nums[$i]; CarScreenName = 'Test car'; CarScreenNameShort = 'Test car';
    CarClassID = $def[0]; CarClassShortName = $c; CarClassColor = $def[1]; CarClassEstLapTime = $def[2]; CarIsPaceCar = '0'; IsSpectator = '0' }
}
$drv += [ordered]@{ CarIdx = '24'; UserName = 'Pace Car'; TeamName = 'Pace Car'; CarNumber = '0'; CarClassID = '11'; CarClassShortName = ''; CarClassColor = '0xffffff'; CarIsPaceCar = '1'; IsSpectator = '0' }
$s3.ver = 9; $s3.DriverInfo.Drivers = $drv
$s3.WeekendInfo | Add-Member -NotePropertyName TrackName -NotePropertyValue 'roadatlanta full' -Force
Set-Key $s3 'SplitTimeInfo' $splits
Write-Json 'session-multi3' $s3
$sessions['session-multi3'] = ($s3 | ConvertTo-Json -Depth 8 | ConvertFrom-Json)
# card R6: three cars (a private race with two friends): the first three of session-single and its pace car
$st = Read-Json 'session-single'
$st.ver = 11; $st.DriverInfo.Drivers = @($st.DriverInfo.Drivers | Where-Object { [int]$_.CarIdx -le 2 -or $_.CarIsPaceCar -eq '1' })
Set-Key $st 'SplitTimeInfo' $splits
Write-Json 'session-three' $st
$sessions['session-three'] = ($st | ConvertTo-Json -Depth 8 | ConvertFrom-Json)
# card R7 (findings-live-2 item 5): twelve cars, the field that left 400 px of the standings empty: the first twelve of session-single
$s12 = Read-Json 'session-single'
$s12.ver = 13; $s12.DriverInfo.Drivers = @($s12.DriverInfo.Drivers | Where-Object { [int]$_.CarIdx -le 11 -or $_.CarIsPaceCar -eq '1' })
Set-Key $s12 'SplitTimeInfo' $splits
Write-Json 'session-twelve' $s12
$sessions['session-twelve'] = ($s12 | ConvertTo-Json -Depth 8 | ConvertFrom-Json)
# card R6: 60 cars in 4 classes (a full IMSA-style field: GTP 12, LMP2 14, GT3 20, GT4 14), Peter (CarIdx 2, #3) in GT3
$s4 = Read-Json 'session-single'
$first = @('Alex', 'Ben', 'Carla', 'Dan', 'Eva', 'Finn', 'Gita', 'Hugo', 'Ines', 'Jon', 'Kai', 'Lena', 'Marco', 'Nina', 'Omar', 'Paula', 'Quinn', 'Rosa', 'Sam', 'Tomas')
$last = @('Moreau', 'Hartley', 'Okafor', 'Lindqvist', 'Walsh', 'Rao', 'Brandt', 'Varga', 'Petrov', 'Nakamura', 'Fischer', 'Bellini', 'Kowalski', 'Haddad',
  'Ortega', 'Murphy', 'Delgado', 'Whitaker', 'Lindgren', 'Castellano', 'Mbeki', 'Harrington', 'Solberg', 'Duarte', 'Novak', 'Ferreira', 'Tanaka', 'Schultz',
  'Ivanova', 'Kruger', 'Laurent', 'Mancini', 'Oliveira', 'Pereira', 'Quintero', 'Rossi', 'Svensson', 'Takahashi', 'Ueda', 'Vasquez', 'Weber', 'Xu',
  'Yilmaz', 'Zielinski', 'Abara', 'Bianchi', 'Costa', 'Dubois', 'Eriksen', 'Fontaine', 'Gallo', 'Horvat', 'Iqbal', 'Jensen', 'Kaur', 'Lopes', 'Moretti',
  'Nilsen', 'Ostrowski', 'Papadakis')
$clsDef4 = [ordered]@{ GTP = @('4074', '0xffda59', '98.2', 12); LMP2 = @('2523', '0x33ceff', '103.9', 14); GT3 = @('4083', '0xff5888', '110.4', 20); GT4 = @('4088', '0x53ff77', '118.6', 14) }
$kinds = @(); foreach ($k in $clsDef4.Keys) { for ($n = 0; $n -lt $clsDef4[$k][3]; $n++) { $kinds += $k } }
# Peter is CarIdx 2 and must be a GT3: swap the third entry with the first GT3 one
$g3 = [array]::IndexOf($kinds, 'GT3'); $tmpK = $kinds[2]; $kinds[2] = $kinds[$g3]; $kinds[$g3] = $tmpK
$drv4 = @()
for ($i = 0; $i -lt 60; $i++) {
  $c = $kinds[$i]; $def = $clsDef4[$c]
  $nm = $(if ($i -eq 2) { 'Peter Adamis' } else { $first[$i % $first.Count] + ' ' + $last[$i] })
  $drv4 += [ordered]@{ CarIdx = [string]$i; UserName = $nm; TeamName = $nm; CarNumber = $(if ($i -eq 2) { '3' } else { [string](100 + $i) }); CarScreenName = 'Test car'; CarScreenNameShort = 'Test car';
    CarClassID = $def[0]; CarClassShortName = $c; CarClassColor = $def[1]; CarClassEstLapTime = $def[2]; CarIsPaceCar = '0'; IsSpectator = '0' }
}
$drv4 += [ordered]@{ CarIdx = '60'; UserName = 'Pace Car'; TeamName = 'Pace Car'; CarNumber = '0'; CarClassID = '11'; CarClassShortName = ''; CarClassColor = '0xffffff'; CarIsPaceCar = '1'; IsSpectator = '0' }
$s4.ver = 12; $s4.DriverInfo.Drivers = $drv4
$s4.WeekendInfo | Add-Member -NotePropertyName TrackName -NotePropertyValue 'roadatlanta full' -Force
Set-Key $s4 'SplitTimeInfo' $splits
Write-Json 'session-multi4' $s4
$sessions['session-multi4'] = ($s4 | ConvertTo-Json -Depth 8 | ConvertFrom-Json)

# ---------------- one pretend field ----------------
# o: sess, mode race|practice|unknown, lead = @{ classId = leader's distance in laps }, mePos (class position), lapped = @{ classPos = seconds
#    behind Peter on track (negative = ahead), a lap down }, chips = @{ classPos = 'PIT' ... } (Peter's class) or meChip, meFastest,
#    lastIsBest, pb (seconds under his session best, or $null), delta, grid, rejoin, seed
function Build($o) {
  $script:seed = [long]$o.seed
  $sess = $sessions[$o.sess]; $me = 2
  $cars = @(); foreach ($d in $sess.DriverInfo.Drivers) { if ($d.CarIsPaceCar -eq '1' -or $d.IsSpectator -eq '1') { continue }
    $cars += [pscustomobject]@{ idx = [int]$d.CarIdx; num = [string]$d.CarNumber; name = (Short $d.UserName); cls = [int]$d.CarClassID; lapT = [double]$d.CarClassEstLapTime
      g = $null; dist = 0.0; p = 0; cp = 0; down = 0; last = $null; best = $null; chip = $null; fast = $false; int = $null } }
  $myCls = ($cars | Where-Object { $_.idx -eq $me }).cls
  $classes = @($cars | Group-Object cls | Sort-Object { ($_.Group | Select-Object -First 1).lapT })
  foreach ($grp in $classes) {
    $c = [int]$grp.Name; $list = @($grp.Group | Where-Object { $_.idx -ne $me } | Sort-Object idx)
    if ($c -eq $myCls) { $m = @($grp.Group | Where-Object { $_.idx -eq $me })[0]; $at = $o.mePos - 1; $list = @($list | Select-Object -First $at) + @($m) + @($list | Select-Object -Skip $at) }
    $lapT = $list[0].lapT; $L = [double]$o.lead[[string]$c]
    $g = 0.0
    for ($k = 0; $k -lt $list.Count; $k++) {
      $car = $list[$k]; $car.cp = $k + 1
      if ($k -gt 0) { $g += (0.31 + (Rnd) * 2.3) * $(if ($o.spread) { [double]$o.spread } else { 1.0 }) }
      $car.g = $g
    }
    if ($c -eq $myCls -and $o.lapped) {
      $gMe = ($list | Where-Object { $_.idx -eq $me }).g
      foreach ($kp in $o.lapped.Keys) { $car = $list[[int]$kp - 1]; $car.g = $gMe + $lapT + [double]$o.lapped[$kp] }
    }
    foreach ($car in $list) {
      $car.lapT = $lapT
      if ($o.mode -eq 'unknown') { $car.dist = $L - ($car.cp - 1) * 0.0105 - (Rnd) * 0.004 }
      elseif ($o.mode -eq 'practice') { $car.dist = $L - (Rnd) * 0.95 }
      else { $car.dist = $L - $car.g / $lapT; $car.down = [int][math]::Floor($car.g / $lapT + 1e-9) }
      # lap times: a little slower than the class pace; best a little under the last
      $last = $lapT + 0.35 + (Rnd) * 1.9; $best = [math]::Min($last, $lapT + 0.05 + (Rnd) * 0.6)
      $car.last = R3 $last; $car.best = R3 $best
    }
    if ($o.mode -eq 'practice') {
      # practice and qualifying: the order is the best lap; the gap is the best lap's difference
      $sorted = @($list | Sort-Object best); $mine = @($list | Where-Object { $_.idx -eq $me })
      if ($mine.Count) { $sorted = @($sorted | Where-Object { $_.idx -ne $me }); $at = $o.mePos - 1; $sorted = @($sorted | Select-Object -First $at) + $mine + @($sorted | Select-Object -Skip $at)
        if ($at -gt 0) { $mine[0].best = R3 ($sorted[$at - 1].best + 0.137) }; if ($at + 1 -lt $sorted.Count -and $sorted[$at + 1].best -le $mine[0].best) { $sorted[$at + 1].best = R3 ($mine[0].best + 0.091) } }
      for ($k = 0; $k -lt $sorted.Count; $k++) { $sorted[$k].cp = $k + 1; if ($k -gt 0 -and $sorted[$k].best -le $sorted[$k - 1].best) { $sorted[$k].best = R3 ($sorted[$k - 1].best + 0.05 + (Rnd) * 0.4) } }
      foreach ($car in $sorted) { $car.g = R3 ($car.best - $sorted[0].best); if ($car.last -lt $car.best) { $car.last = $car.best } }
    }
  }
  # Peter's own laps
  $meCar = @($cars | Where-Object { $_.idx -eq $me })[0]
  $fr = @(); for ($i = 0; $i -lt 4; $i++) { $fr += $(if ($i -lt 3) { $STARTS[$i + 1] } else { 1 }) - $STARTS[$i] }
  $lastS = @(); $bestS = @()
  if ($o.mode -eq 'practice') {
    # the order is the best lap here: keep it, and split it into sectors
    if ($o.lastIsBest) { $meCar.last = $meCar.best } elseif ($meCar.last -le $meCar.best) { $meCar.last = R3 ($meCar.best + 0.412) }
    for ($i = 0; $i -lt 4; $i++) { $lastS += R3 ($meCar.last * $fr[$i]) }
  } else {
    for ($i = 0; $i -lt 4; $i++) { $lastS += R3 ($meCar.lapT * $fr[$i] * (1.003 + 0.0021 * $i)) }
  }
  $meCar.last = R3 (($lastS | Measure-Object -Sum).Sum)
  if ($o.mode -ne 'practice') { $meCar.best = $(if ($o.lastIsBest) { $meCar.last } else { R3 ($meCar.last - 0.412) }) }
  elseif ($o.lastIsBest) { $meCar.best = $meCar.last }
  # another class placed next to Peter on track (multiclass: faster cars lapping him show red)
  if ($o.align) { foreach ($ck in $o.align.Keys) { $a = $o.align[$ck]; $t = @($cars | Where-Object { $_.cls -eq [int]$ck -and $_.cp -eq $a[0] })[0]
      $laps = [math]::Round($t.dist - $meCar.dist); $shift = $meCar.dist + $laps + $a[1] / $meCar.lapT - $t.dist
      foreach ($x in $cars) { if ($x.cls -eq [int]$ck) { $x.dist += $shift } } } }
  for ($i = 0; $i -lt 4; $i++) { $bestS += $(if ($o.lastIsBest) { $lastS[$i] } else { R3 ($lastS[$i] - 0.103) }) }
  if ($o.mode -eq 'unknown') { foreach ($car in $cars) { $car.last = $null; $car.best = $null; $car.g = $null; $car.down = 0 } }
  # the class's fastest lap: Peter when meFastest, else the quickest other car (its last lap is that best: purple on the board)
  foreach ($grp in $classes) {
    $c = [int]$grp.Name; $list = @($cars | Where-Object { $_.cls -eq $c -and $null -ne $_.best })
    if (-not $list.Count) { continue }
    if ($c -eq $myCls -and $o.meFastest) { foreach ($x in $list) { if ($x.idx -ne $me -and $x.best -le $meCar.best) { $x.best = R3 ($meCar.best + 0.093 + (Rnd) * 0.3) }; if ($x.last -lt $x.best) { $x.last = $x.best } }; $meCar.fast = $true; continue }
    $f = @($list | Sort-Object best)[0]
    if ($c -eq $myCls -and $f.idx -eq $me) { $f = @($list | Where-Object { $_.idx -ne $me } | Sort-Object best)[0]; $f.best = R3 ($meCar.best - 0.218) }
    $f.fast = $true; $f.last = $f.best
  }
  # chips (Peter's class positions), Peter's own chip
  if ($o.chips) { foreach ($kp in $o.chips.Keys) { $x = @($cars | Where-Object { $_.cls -eq $myCls -and $_.cp -eq [int]$kp })[0]; $x.chip = $o.chips[$kp] } }
  if ($o.meChip) { $meCar.chip = $o.meChip }
  # overall order: distance (race, unknown), best lap (practice)
  if ($o.mode -eq 'practice') { $all = @($cars | Sort-Object best) } else { $all = @($cars | Sort-Object @{ Expression = 'dist'; Descending = $true }) }
  for ($k = 0; $k -lt $all.Count; $k++) { $all[$k].p = $k + 1 }
  # board: class then class position; int to the car ahead in class (null across a lap)
  $board = @()
  foreach ($grp in $classes) {
    $list = @($cars | Where-Object { $_.cls -eq [int]$grp.Name } | Sort-Object cp)
    for ($k = 0; $k -lt $list.Count; $k++) {
      $x = $list[$k]; $int = $null
      if ($k -gt 0 -and $null -ne $x.g -and $null -ne $list[$k - 1].g -and $x.down -eq $list[$k - 1].down) { $int = R3 ($x.g - $list[$k - 1].g) }
      $board += [ordered]@{ idx = $x.idx; p = $x.p; cp = $x.cp; num = $x.num; name = $x.name; cls = $x.cls; chip = $x.chip; down = $x.down
        gap = $(if ($null -eq $x.g) { $null } else { R3 $x.g }); int = $int; last = $x.last; best = $x.best; fast = $x.fast; me = ($x.idx -eq $me) }
    }
  }
  # relative: three ahead on track, Peter, three behind (every class), by distance round the lap; DC cars are not in the world
  $pm = $meCar.dist - [math]::Floor($meCar.dist); $ahead = @(); $behind = @()
  foreach ($x in $cars) {
    if ($x.idx -eq $me -or $x.chip -eq 'DC') { continue }
    $px = $x.dist - [math]::Floor($x.dist); $dp = $px - $pm; if ($dp -gt 0.5) { $dp -= 1 }; if ($dp -le -0.5) { $dp += 1 }
    $lap = [int][math]::Round($x.dist - $meCar.dist - $dp); $lap = [math]::Max(-1, [math]::Min(1, $lap))
    $row = [ordered]@{ idx = $x.idx; p = $x.p; num = $x.num; name = $x.name; cls = $x.cls; chip = $x.chip; lap = $lap; gap = R3 (-$dp * $meCar.lapT); last = $x.last; me = $false }
    if ($dp -gt 0) { $ahead += , @($dp, $row) } else { $behind += , @($dp, $row) }
  }
  $ahead = @($ahead | Sort-Object { $_[0] } | Select-Object -First 3); [array]::Reverse($ahead)
  $behind = @($behind | Sort-Object { $_[0] } -Descending | Select-Object -First 3)
  $rel = @($ahead | ForEach-Object { $_[1] }) + @([ordered]@{ idx = $me; p = $meCar.p; num = $meCar.num; name = $meCar.name; cls = $meCar.cls; chip = $meCar.chip; lap = 0; gap = 0; last = $meCar.last; me = $true }) + @($behind | ForEach-Object { $_[1] })
  # sectors: the ones crossed this lap fill in (one purple, one green, the rest white)
  $fastS = @(); for ($i = 0; $i -lt 4; $i++) { $fastS += $(if ($o.meFastest) { $bestS[$i] } else { R3 ($bestS[$i] - 0.087 - 0.03 * $i) }) }
  $cur = @($null, $null, $null, $null)
  for ($i = 0; $i -lt 4; $i++) {
    $end = $(if ($i -lt 3) { $STARTS[$i + 1] } else { 1.01 })
    if ($o.mode -ne 'unknown' -and $pm -ge $end) { $cur[$i] = $(switch ($i) { 0 { $fastS[0] } 1 { R3 ($bestS[1] - 0.021) } default { R3 ($bestS[$i] + 0.311) } }) }
  }
  $prevS = @($bestS)                                # card R8 (item 15): his best per sector before this lap's crossings (irdash's prev)
  if ($null -ne $cur[1]) { $bestS[1] = $cur[1] }   # a new best sector is the best at once
  $known = $o.mode -ne 'unknown'
  $sectors = [ordered]@{ starts = $STARTS; cur = $cur; last = $(if ($known) { $lastS } else { @($null, $null, $null, $null) }); best = $(if ($known) { $bestS } else { @($null, $null, $null, $null) }); fast = $(if ($known) { $fastS } else { @($null, $null, $null, $null) }) }
  if ($o.prev -and $known) { $sectors['prev'] = $prevS }
  $fastCar = @($cars | Where-Object { $_.cls -eq $myCls -and $_.fast })
  $fastest = $(if ($fastCar.Count) { [ordered]@{ idx = $fastCar[0].idx; t = $fastCar[0].best } } else { $null })
  $curT = R3 ($pm * $meCar.lapT + 0.412)
  $pb = $(if ($null -ne $o.pb -and $known) { R3 ($meCar.best - [double]$o.pb) } else { $null })
  $delta = $o.delta
  $lapObj = [ordered]@{ last = $(if ($known) { $meCar.last } else { $null }); best = $(if ($known) { $meCar.best } else { $null }); pb = $pb; cur = $curT; delta = $delta
    deltaPb = $(if ($null -ne $pb -and $null -ne $delta) { R3 ($delta + ($meCar.best - $pb)) } else { $null }) }
  $track = @($cars | Where-Object { $_.chip -ne 'DC' } | ForEach-Object { , @($_.idx, ([int][math]::Floor($_.dist) + 1), (R3 ($_.dist - [math]::Floor($_.dist)))) })
  $mineClass = @($cars | Where-Object { $_.cls -eq $myCls })
  return [pscustomobject]@{ board = $board; rel = $rel; sectors = $sectors; fastest = $fastest; lap = $lapObj; track = $track
    pos = $meCar.p; of = $cars.Count; classPos = $meCar.cp; classOf = $mineClass.Count; lapNum = ([int][math]::Floor($meCar.dist) + 1) }
}

# ---------------- the fixtures ----------------
$single = @{ '4083' = 30.62 }
$specs = [ordered]@{
  'race-green'       = @{ sess = 'session-single'; mode = 'race'; lead = $single; mePos = 4; spread = 2; lapped = @{ 18 = -0.512; 19 = 0.873 }; lastIsBest = $true; delta = -0.342; grid = 7; seed = 11; prev = $true }
  'race-short'       = @{ sess = 'session-single'; mode = 'race'; lead = $single; mePos = 4; spread = 2; lapped = @{ 18 = -0.512; 19 = 0.873 }; lastIsBest = $false; delta = 0.187; grid = 4; seed = 11 }
  'race-save'        = @{ sess = 'session-single'; mode = 'race'; lead = $single; mePos = 4; spread = 2; lapped = @{ 18 = -0.512; 19 = 0.873 }; lastIsBest = $false; delta = -0.064; grid = 3; seed = 11 }
  'race-restale'     = @{ sess = 'session-single'; mode = 'race'; lead = $single; mePos = 4; spread = 2; lapped = @{ 18 = -0.512; 19 = 0.873 }; lastIsBest = $false; delta = 0.951; grid = 5; seed = 11 }
  'race-measuring'   = @{ sess = 'session-single'; mode = 'race'; lead = @{ '4083' = 1.68 }; mePos = 6; lastIsBest = $true; delta = 0.084; grid = 6; seed = 23 }
  'race-caution'     = @{ sess = 'session-single'; mode = 'race'; lead = @{ '4083' = 32.55 }; mePos = 4; chips = @{ 3 = 'PIT'; 7 = 'PIT' }; lastIsBest = $false; delta = $null; grid = 7; seed = 31 }
  # W28-C (findings-pass-24 item 8): on pit road irdash's pit object carries his speed (km/h), the limit (TrackPitSpeedLimit 72.42 kph,
  # the 14 Nov session text) and the pit clock (racelive.cs PitJson); made up here, no recorded frame set has him on pit road
  'race-pit'         = @{ sess = 'session-single'; mode = 'race'; lead = @{ '4083' = 33.58 }; mePos = 4; meChip = 'PIT'; lastIsBest = $false; delta = $null; grid = 7; seed = 41
                          post = { param($f) Set-Key $f.pit 'kmh' 71.8; Set-Key $f.pit 'limit' 72.42; Set-Key $f.pit 't' 12.4 } }
  'race-pit-rejoin'  = @{ sess = 'session-single'; mode = 'race'; lead = @{ '4083' = 33.58 }; mePos = 4; meChip = 'PIT'; lastIsBest = $false; delta = $null; grid = 7; rejoin = 7; seed = 41 }
  'race-pit-rejoin-far' = @{ sess = 'session-single'; mode = 'race'; lead = @{ '4083' = 33.58 }; mePos = 15; meChip = 'PIT'; lastIsBest = $false; delta = $null; grid = 12; rejoin = 17; seed = 43 }
  'race-gallons'     = @{ sess = 'session-single'; mode = 'race'; lead = @{ '4083' = 33.58 }; mePos = 4; meChip = 'PIT'; lastIsBest = $false; delta = $null; grid = 7; seed = 41 }
  'race-timed'       = @{ sess = 'session-single'; mode = 'race'; lead = @{ '4083' = 11.66 }; mePos = 4; lastIsBest = $false; pb = 0.214; delta = -0.126; grid = 9; seed = 53 }
  'race-practice'    = @{ sess = 'session-single'; mode = 'practice'; lead = @{ '4083' = 8.9 }; mePos = 6; lastIsBest = $false; delta = 0.233; grid = $null; seed = 61; prev = $true
                          extra = @{ lapOk = $true } }      # W28-C (item 7): on a flying lap, still a lap iRacing counts
  'race-qualifying'  = @{ sess = 'session-single'; mode = 'practice'; lead = @{ '4083' = 1.9 }; mePos = 3; lastIsBest = $true; delta = -0.051; grid = $null; seed = 67
                          extra = @{ lapOk = $false } }     # W28-C (item 7): off track since the line, the lap will not count
  # W28-C (findings-pass-24 item 4): the green race with the relative's live gaps apart from the board's timing-point intervals by tenths
  # (P2 -4.950, P3 -2.531, P5 +1.402 against INT 3.622 / 2.375 / 2.216 / 1.219), and the far rows' figures held (gOld / iOld), as irdash
  # sends them after 3 s without a timing point; P5's INT held too (the live figure wins there, so it is not dimmed)
  'race-relint'      = @{ sess = 'session-single'; mode = 'race'; lead = $single; mePos = 4; spread = 2; lapped = @{ 18 = -0.512; 19 = 0.873 }; lastIsBest = $true; delta = -0.342; grid = 7; seed = 11; prev = $true; base = 'race-green'
                          post = {
                            param($f)
                            $live = @{ 2 = -4.950; 3 = -2.531; 5 = 1.402 }
                            foreach ($x in $f.rel) { if ($live.ContainsKey([int]$x.p)) { $x.gap = $live[[int]$x.p] } }
                            foreach ($b in $f.board) {
                              $cp = [int]$b.cp
                              if ($cp -ge 8 -and $cp -le 12) { $b['gOld'] = $true; $b['iOld'] = $true }
                              if ($cp -eq 5) { $b['iOld'] = $true }
                            } } }
  'race-multiclass'  = @{ sess = 'session-multi3'; mode = 'race'; lead = @{ '4074' = 33.31; '2523' = 31.98; '4083' = 30.62 }; mePos = 5; lapped = @{ 11 = -1.204; 12 = 2.331 }; align = @{ '4074' = @(2, 1.642); '2523' = @(4, -2.118) }; spread = 3.2; meFastest = $true; lastIsBest = $true; pb = 0.318; delta = -0.207; grid = 7; seed = 71; prev = $true }
  'race-pit-rejoin-multi' = @{ sess = 'session-multi'; mode = 'race'; lead = @{ '4083' = 33.58; '4084' = 32.71 }; mePos = 9; meChip = 'PIT'; lastIsBest = $false; delta = $null; grid = 10; rejoin = 10; seed = 79 }
  'race-unknown'     = @{ sess = 'session-single'; mode = 'unknown'; lead = @{ '4083' = 0.31 }; mePos = 7; lastIsBest = $true; delta = $null; grid = 7; seed = 83; base = 'race-measuring' }
  'race-chips'       = @{ sess = 'session-single'; mode = 'race'; lead = @{ '4083' = 30.62 }; mePos = 8; chips = @{ 6 = 'OUT'; 7 = 'OFF'; 9 = 'PIT'; 11 = 'TOW'; 16 = 'DC' }; lapped = @{ 19 = -1.87 }; lastIsBest = $false; delta = 0.415; grid = 8; seed = 89; base = 'race-green' }
  # card R6 (findings-next I17): the phases and the field sizes
  'race-grid'        = @{ sess = 'session-single'; mode = 'unknown'; lead = @{ '4083' = 0.972 }; mePos = 7; lastIsBest = $true; delta = $null; grid = 7; seed = 97; base = 'race-measuring'
                          extra = @{ phase = 'grid'; lapNum = 0; toGo = 52 } }
  'race-formation'   = @{ sess = 'session-single'; mode = 'unknown'; lead = @{ '4083' = 0.583 }; mePos = 7; lastIsBest = $true; delta = $null; grid = 7; seed = 101; base = 'race-measuring'
                          extra = @{ phase = 'formation'; lapNum = 0; toGo = 52 } }
  'race-lap1'        = @{ sess = 'session-single'; mode = 'race'; lead = @{ '4083' = 0.418 }; mePos = 5; lastIsBest = $true; delta = $null; grid = 7; seed = 103; base = 'race-measuring'; noLaps = $true
                          extra = @{ phase = 'green'; toGo = 52 } }
  'race-final'       = @{ sess = 'session-single'; mode = 'race'; lead = @{ '4083' = 51.62 }; mePos = 4; spread = 2; lastIsBest = $false; delta = -0.118; grid = 7; seed = 107; base = 'race-green'
                          extra = @{ phase = 'final'; toGo = 1 }; raw = 0x2 }
  'race-finished'    = @{ sess = 'session-single'; mode = 'race'; lead = @{ '4083' = 52.31 }; mePos = 4; spread = 2; lastIsBest = $false; pb = 0; delta = $null; grid = 7; seed = 109; base = 'race-green'
                          extra = @{ phase = 'finished'; toGo = 0 }; raw = 0x1; lapNum = 53; gridRows = $true }
  'race-black'       = @{ sess = 'session-single'; mode = 'race'; lead = @{ '4083' = 30.62 }; mePos = 4; spread = 2; lapped = @{ 18 = -0.512; 19 = 0.873 }; lastIsBest = $false; delta = 0.276; grid = 7; seed = 11; base = 'race-green'
                          extra = @{ phase = 'green'; pen = 'black'; penFrom = 'car' }; raw = 0x10000 }
  # W28-A (findings-pass-24 items 1 and 2): a local yellow (yellow 0x8 + waving 0x100) and a blue flag (0x20) on the green race
  'race-yellow-local' = @{ sess = 'session-single'; mode = 'race'; lead = @{ '4083' = 30.62 }; mePos = 4; spread = 2; lapped = @{ 18 = -0.512; 19 = 0.873 }; lastIsBest = $false; delta = 0.276; grid = 7; seed = 11; base = 'race-green'
                          extra = @{ phase = 'green' }; raw = 0x108 }
  'race-blue'        = @{ sess = 'session-single'; mode = 'race'; lead = @{ '4083' = 30.62 }; mePos = 4; spread = 2; lapped = @{ 18 = -0.512; 19 = 0.873 }; lastIsBest = $false; delta = 0.276; grid = 7; seed = 11; base = 'race-green'
                          extra = @{ phase = 'green' }; raw = 0x20 }
  'race-three'       = @{ sess = 'session-three'; mode = 'race'; lead = @{ '4083' = 12.34 }; mePos = 2; lastIsBest = $false; delta = -0.124; grid = 3; seed = 113; base = 'race-green'
                          extra = @{ phase = 'green' } }
  'race-sixty'       = @{ sess = 'session-multi4'; mode = 'race'; lead = @{ '4074' = 33.91; '2523' = 32.62; '4083' = 31.24; '4088' = 29.83 }; mePos = 8; lastIsBest = $false; pb = 0.164; delta = 0.211; grid = 11; seed = 127; base = 'race-green'
                          extra = @{ phase = 'green' } }
  # card R7: twelve cars (rows grow to 72 px), and a long race with a pit call: the irdash fields R7 adds (fuel.stops, board "stop",
  # rel "trend"/"catch" on the cars either side of him, "recent" = his last five laps, oldest first)
  'race-twelve'      = @{ sess = 'session-twelve'; mode = 'race'; lead = @{ '4083' = 9.31 }; mePos = 5; spread = 2; lastIsBest = $false; delta = -0.096; grid = 6; seed = 137; base = 'race-green'
                          extra = @{ phase = 'green' } }
  'race-pitcall'     = @{ sess = 'session-single'; mode = 'race'; lead = @{ '4083' = 18.42 }; mePos = 6; spread = 2; lastIsBest = $false; delta = 0.143; grid = 8; seed = 131; base = 'race-green'
                          extra = @{ phase = 'green' }; post = {
                            param($f)
                            $w = @('orange', 'orange', 'orange', 'orange', 'green', 'green', 'green', 'green', 'green', 'red', 'red', 'red')
                            $togo = [int]$f.toGo; while ($w.Count -lt $togo) { $w += 'white' }
                            $f.fuel = [ordered]@{ state = 'short'; measured = 5; stale = $false; level = 22.4; burn = 2.31; burnLong = 2.28; lapsOfFuel = 9.7; toEnd = 64.1; spare = -24.6
                              margin = 1.72; save = $null; stops = 2; window = $w }
                            $stops = @{ 1 = 14; 2 = 15; 3 = 15; 5 = 16; 9 = 13; 12 = 17 }
                            foreach ($b in $f.board) { if ($stops.ContainsKey([int]$b.cp) -and -not $b.me) { $b['stop'] = $stops[[int]$b.cp] } }
                            $rel = @($f.rel); $k = -1; for ($i = 0; $i -lt $rel.Count; $i++) { if ($rel[$i].me) { $k = $i } }
                            if ($k -ge 1) { $a = $rel[$k - 1]; $a['trend'] = -0.214; $a['catch'] = [int][math]::Ceiling([math]::Abs([double]$a.gap) / 0.214) }
                            # card R8 (findings-pass-3 item 5): the car behind closes on him (CAUGHT 6 L): its gap shrinks 0.38 s a lap
                            if ($k -ge 0 -and $k + 1 -lt $rel.Count) { $b2 = $rel[$k + 1]; $b2['trend'] = -0.38; $b2['catch'] = [int][math]::Ceiling([math]::Abs([double]$b2.gap) / 0.38) }
                            $best = [double]$f.lap.best
                            Set-Key $f 'recent' @((R3 ($best + 0.611)), (R3 ($best + 0.208)), $best, (R3 ($best + 0.390)), [double]$f.lap.last) } }
  # card R9 (findings-pass-4 item 12): a tow and a retirement. irdash's racelive.cs sends "towS" (PlayerCarTowTime, seconds left) while
  # he is towed and "out" (the lap he went out on) once his car has left the world in a race; his own chip TOW / DC as for any car
  'race-tow-me'      = @{ sess = 'session-single'; mode = 'race'; lead = @{ '4083' = 22.71 }; mePos = 6; spread = 2; meChip = 'TOW'; lastIsBest = $false; delta = $null; grid = 7; seed = 139; base = 'race-green'
                          extra = @{ phase = 'green'; pen = $null; towS = 72.4 } }
  'race-out-me'      = @{ sess = 'session-single'; mode = 'race'; lead = @{ '4083' = 22.71 }; mePos = 6; spread = 2; meChip = 'DC'; lastIsBest = $false; delta = $null; grid = 7; seed = 139; base = 'race-green'
                          extra = @{ phase = 'green'; pen = $null; out = 23 }; post = {
                            param($f)
                            # his car is out of the world: irdash's relative is empty (racelive.cs: no relative without him in it), and the map has no dot for him
                            $f.rel = @() } }
}
# card R7 (findings-live-2 item 13): on the grid irdash's race part already carries his PB in this car here (lap.pb, PbRef)
# card R8 (findings-pass-3 item 11): on the grid and in the parade each board row carries "q", its qualifying time (QualifyResultsInfo,
# else its best lap in this event); one car with none (the dash)
$qual = { param($f) foreach ($b in $f.board) { $k = [int]$b.p; $b['q'] = $(if ($k -eq 13) { $null } else { [math]::Round(109.6 + 0.071 * $k + 0.137 * (($k * 5) % 3), 3) }) } }
$specs['race-grid'].post = { param($f) $f.lap.pb = 110.874; & $qual $f }
$specs['race-formation'].post = { param($f) $f.lap.pb = 110.874; & $qual $f }

foreach ($name in $specs.Keys) {
  $o = $specs[$name]
  $baseName = $(if ($o.base) { $o.base } else { $name })
  $f = Read-Json $baseName
  foreach ($k in 'board', 'rel', 'sectors', 'fastest', 'grid', 'gained', 'rejoin', '_track') { if ($f.PSObject.Properties[$k]) { $f.PSObject.Properties.Remove($k) } }
  $m = Build $o
  $f.multiclass = ($o.sess -match '^session-multi')
  if ($o.mode -eq 'unknown') { $f.pos = $null; $f.classPos = $null; $f.lapNum = 1; $f.toGo = 52; $f.fuel.measured = 0 }
  else { $f.pos = $m.pos; $f.classPos = $m.classPos; $f.lapNum = $m.lapNum }
  $f.of = $m.of; $f.classOf = $m.classOf
  if ($o.mode -eq 'race' -and $f.laps) { $f.toGo = [int]$f.laps - $m.lapNum + 1 }
  $f.lap = $m.lap
  if ($o.rejoin) { $f.pit.rejoin = $o.rejoin }
  Set-Key $f 'board' $m.board; Set-Key $f 'rel' $m.rel; Set-Key $f 'sectors' $m.sectors; Set-Key $f 'fastest' $m.fastest
  $grid = $o.grid; Set-Key $f 'grid' $grid
  # places gained: only once iRacing has posted positions (the grid against the race position; in multiclass both in his class)
  $now = $(if ($f.multiclass) { $f.classPos } else { $f.pos })
  Set-Key $f 'gained' $(if ($null -ne $grid -and $null -ne $now) { [int]$grid - [int]$now } else { $null })
  Set-Key $f 'rejoin' $(if ($o.rejoin) { [int]$o.rejoin } else { $null })
  Set-Key $f '_track' $m.track
  # card R6: lap 1 (nobody has a lap time or a gap yet)
  if ($o.noLaps) {
    foreach ($b in $f.board) { $b.last = $null; $b.best = $null; $b.fast = $false; $b.gap = $(if ($b.cp -eq 1) { 0 } else { $null }); $b.int = $null; $b.down = 0 }
    foreach ($x in $f.rel) { $x.last = $null }
    $f.fastest = $null; $f.lap.last = $null; $f.lap.best = $null; $f.lap.pb = $null; $f.lap.deltaPb = $null
    $f.sectors.last = @($null, $null, $null, $null); $f.sectors.best = @($null, $null, $null, $null); $f.sectors.fast = @($null, $null, $null, $null)
    if ($f.sectors.PSObject.Properties['prev']) { $f.sectors.prev = @($null, $null, $null, $null) }
  }
  # card R6: the flag bits as irdash's flags.raw has them (white 0x2, chequered 0x1, black 0x10000), the cool-down lap number
  if ($null -ne $o.raw -and $f.flags) { $f.flags.raw = [long]$f.flags.raw -bor [long]$o.raw }
  if ($o.lapNum) { $f.lapNum = $o.lapNum }
  # card R6: after his flag irdash sends each car's grid place ("g"); Peter's is the fixture's grid, the others a fixed shuffle
  if ($o.gridRows) {
    $rows = @($f.board); $n = $rows.Count; $free = @(1..$n | Where-Object { $_ -ne [int]$o.grid }) | Sort-Object { ($_ * 7) % $n }; $k = 0
    foreach ($b in $rows) { if ($b.me) { $g = [int]$o.grid } else { $g = $free[$k]; $k++ }; $b['g'] = $g }
  }
  if ($o.extra) { foreach ($k in $o.extra.Keys) { Set-Key $f $k $o.extra[$k] } }
  if ($o.post) { & $o.post $f }
  # every R6 fixture says its phase and pen (null = nothing), as irdash sends them since R6
  if ($name -match '^race-(grid|formation|lap1|final|finished|black|three|sixty)$') { foreach ($k in 'phase', 'pen') { if (-not $f.PSObject.Properties[$k]) { Set-Key $f $k $null } } }
  Write-Json $name $f
  "$name : P$($f.pos) of $($f.of), class P$($f.classPos)/$($f.classOf), lap $($f.lapNum), rel $(@($m.rel | ForEach-Object { '#' + $_.num + '(' + $_.lap + ',' + $_.gap + ')' }) -join ' ')"
}
