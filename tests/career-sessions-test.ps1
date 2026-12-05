# W46-E: a lap is (session, lap number). One .ibt can hold practice, qualifying and the race and the lap counter starts again in each,
# so a race lap 3 must not be thrown away because practice lap 3 of the same file was already kept (analysis.cs, career.cs).
# Offline: a MADE-UP .ibt written here (no real file, nothing of Peter's, nothing in Documents\iRacing), read by the freshly compiled irdash.exe
# in its command-line modes (the same way tests\career-test.ps1 does it).
#   - two sessions in one file (practice laps 1-5, the race laps 1-5): the career keeps ALL ten laps, the race's lap 3 among them, typed Race
#   - one session in a file (practice laps 1-5): the same five laps, the same times, typed Practice, as before
#   - the Session Review page's own lap list (sessionreview.cs, one row per lap number) still runs; it is not changed by W46-E (one per session)
#   powershell -ExecutionPolicy Bypass -File tests\career-sessions-test.ps1
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
. (Join-Path $PSScriptRoot 'guard.ps1')
Assert-RigFree
$pass = 0; $fail = 0
function Check($what, $ok) { if ($ok) { $script:pass++; Write-Host "  ok    $what" } else { $script:fail++; Write-Host "  FAIL  $what" } }
function Section($title) { Assert-RigFree -Where $title; Write-Host $title }

Add-Type -TypeDefinition @'
using System; using System.IO; using System.Text;
public static class MadeUpIbt {
    // one file: sessions[s] = the lap times of session s (laps 1..n are full laps; lap 0 is a half out lap, lap n+1 a partial in-lap).
    // every lap is quicker than the one before, so iRacing's best lap becomes each of them (all counted).
    public static void Write(string path, double[][] sessions, string[] types)
    {
        string[] names = { "SessionTime", "Lap", "LapDistPct", "LapLastLapTime", "LapBestLapTime", "Speed", "Throttle", "Brake", "PlayerCarMyIncidentCount", "SessionNum", "PlayerTrackSurface", "IsOnTrack", "OnPitRoad" };
        int[] type = { 5, 2, 4, 4, 4, 4, 4, 4, 2, 2, 2, 1, 1 };
        int[] off = { 0, 8, 12, 16, 20, 24, 28, 32, 36, 40, 44, 48, 49 };
        int bufLen = 56;
        StringBuilder y = new StringBuilder();
        y.Append("---\nWeekendInfo:\n TrackName: madeup ring\n TrackID: 9999\n TrackLength: 4.00 km\n TrackDisplayName: Made-Up Ring\n TrackConfigName: Full\n");
        y.Append("SessionInfo:\n CurrentSessionNum: " + (sessions.Length - 1) + "\n Sessions:\n");
        for (int s = 0; s < sessions.Length; s++) y.Append(" - SessionNum: " + s + "\n   SessionType: " + types[s] + "\n");
        y.Append("SplitTimeInfo:\n Sectors:\n - SectorNum: 0\n   SectorStartPct: 0.000000\n - SectorNum: 1\n   SectorStartPct: 0.330000\n - SectorNum: 2\n   SectorStartPct: 0.660000\n");
        y.Append("DriverInfo:\n DriverCarIdx: 0\n Drivers:\n - CarIdx: 0\n   CarScreenName: Made-Up GT\n...\n");
        byte[] yb = Encoding.GetEncoding(28591).GetBytes(y.ToString() + "\0");
        int varOff = 144, infoOff = varOff + names.Length * 144, dataOff = infoOff + yb.Length;
        using (FileStream fs = new FileStream(path, FileMode.Create))
        using (BinaryWriter w = new BinaryWriter(fs))
        {
            byte[] h = new byte[144];
            BitConverter.GetBytes(60).CopyTo(h, 8); BitConverter.GetBytes(yb.Length).CopyTo(h, 16); BitConverter.GetBytes(infoOff).CopyTo(h, 20);
            BitConverter.GetBytes(names.Length).CopyTo(h, 24); BitConverter.GetBytes(varOff).CopyTo(h, 28); BitConverter.GetBytes(bufLen).CopyTo(h, 36);
            BitConverter.GetBytes(dataOff).CopyTo(h, 52); BitConverter.GetBytes((long)1796000000L).CopyTo(h, 112);
            w.Write(h);
            for (int i = 0; i < names.Length; i++)
            {
                byte[] vh = new byte[144];
                BitConverter.GetBytes(type[i]).CopyTo(vh, 0); BitConverter.GetBytes(off[i]).CopyTo(vh, 4); BitConverter.GetBytes(1).CopyTo(vh, 8);
                Encoding.ASCII.GetBytes(names[i]).CopyTo(vh, 16);
                w.Write(vh);
            }
            w.Write(yb);
            double t = 0, dt = 1.0 / 60;
            for (int s = 0; s < sessions.Length; s++)
            {
                double[] laps = sessions[s]; int n = laps.Length;
                // lap 0 = the out lap (45 s from half way round), laps 1..n, then 30 s of lap n+1
                double[] dur = new double[n + 2]; dur[0] = 45; for (int k = 0; k < n; k++) dur[k + 1] = laps[k]; dur[n + 1] = 90;
                double[] startT = new double[n + 3]; startT[0] = t; for (int k = 0; k <= n + 1; k++) startT[k + 1] = startT[k] + dur[k];
                double end = startT[n + 1] + 30, best = 0, llt = 0;
                for (; t < end; t += dt)
                {
                    int lap = 0; while (lap < n + 1 && t >= startT[lap + 1]) lap++;
                    double frac = (t - startT[lap]) / dur[lap];
                    double pct = lap == 0 ? 0.5 + 0.5 * frac : frac;
                    // iRacing announces a lap's time 1.5 s after the line (and it is the new best)
                    for (int k = 1; k <= n; k++) if (t >= startT[k + 1] + 1.5) { llt = laps[k - 1]; if (best == 0 || llt < best) best = llt; }
                    byte[] r = new byte[bufLen];
                    BitConverter.GetBytes(t).CopyTo(r, 0); BitConverter.GetBytes(lap).CopyTo(r, 8); BitConverter.GetBytes((float)pct).CopyTo(r, 12);
                    BitConverter.GetBytes((float)llt).CopyTo(r, 16); BitConverter.GetBytes((float)best).CopyTo(r, 20);
                    BitConverter.GetBytes(44f).CopyTo(r, 24); BitConverter.GetBytes(1f).CopyTo(r, 28); BitConverter.GetBytes(0f).CopyTo(r, 32);
                    BitConverter.GetBytes(0).CopyTo(r, 36); BitConverter.GetBytes(s).CopyTo(r, 40); BitConverter.GetBytes(3).CopyTo(r, 44);
                    r[48] = 1; r[49] = 0;
                    w.Write(r);
                }
            }
        }
    }
}
'@

$work = Join-Path $env:TEMP ('career-sessions-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Force $work | Out-Null
try {
  Section '1. compile without deploying'
  $build = powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'dash\build.ps1') -NoDeploy | Out-String
  $m = [regex]::Match($build, 'built in (.+?) \(not deployed\)')
  Check 'dash\build.ps1 -NoDeploy compiled' ($LASTEXITCODE -eq 0 -and $m.Success)
  if (-not $m.Success) { throw $build }
  $exe = Join-Path $m.Groups[1].Value.Trim() 'irdash.exe'

  function Run($args2) {
    $psi = New-Object Diagnostics.ProcessStartInfo; $psi.FileName = $exe; $psi.Arguments = $args2; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
    $p = [Diagnostics.Process]::Start($psi); if (-not $p.WaitForExit(240000)) { try { $p.Kill() } catch { }; throw 'timed out' }
    return $p.ExitCode
  }
  function Career($dir, $name, $tag) {
    $vault = Join-Path $work 'novault'; New-Item -ItemType Directory -Force $vault | Out-Null
    $out = Join-Path $work "$tag.json"
    $code = Run "--analysis --career --root `"$root`" --dir `"$dir`" --vault `"$vault`" --out `"$out`" --id `"$name`""
    if ($code -ne 0 -or -not (Test-Path -LiteralPath $out)) { throw "career $tag exit $code" }
    return ([IO.File]::ReadAllText($out) | ConvertFrom-Json)
  }

  # practice laps 95 94 93 92 91 s, race laps 96 95 94 93 92 s: lap 3 is 93 in practice and 94 in the race
  $prac = [double[]](95, 94, 93, 92, 91); $race = [double[]](96, 95, 94, 93, 92)
  $two = Join-Path $work 'two'; $one = Join-Path $work 'one'; New-Item -ItemType Directory -Force $two, $one | Out-Null
  $jag2 = New-Object 'double[][]' 2; $jag2[0] = $prac; $jag2[1] = $race; $jag1 = New-Object 'double[][]' 1; $jag1[0] = $prac
  $nameTwo = 'madeupgt_madeupring full 2026-12-05 10-00-00.ibt'
  [MadeUpIbt]::Write((Join-Path $two $nameTwo), $jag2, [string[]]('Practice', 'Race'))
  [MadeUpIbt]::Write((Join-Path $one $nameTwo), $jag1, [string[]]('Practice'))
  (Get-ChildItem $two, $one -Filter '*.ibt') | ForEach-Object { $_.LastWriteTime = (Get-Date).AddDays(-3) }

  Section '2. one file with two sessions: the career keeps the race laps too'
  $c = Career $two $nameTwo 'two'
  $s = @($c.sessions)
  Check "the file is one session of the career ($($s.Count))" ($s.Count -eq 1)
  if ($s.Count -eq 1) {
    $lapN = (@($s[0].lapN) -join ','); $lapT = (@($s[0].lapT) | ForEach-Object { '{0:0.###}' -f $_ }) -join ','
    Check "all ten timed laps are kept, practice 1-5 then the race 1-5 ($lapN)" ($s[0].valid -eq 10 -and $lapN -eq '1,2,3,4,5,1,2,3,4,5')
    Check "the race's lap 3 (94 s) is there beside practice lap 3 (93 s) ($lapT)" ($lapT -eq '95,94,93,92,91,96,95,94,93,92')
    Check "the file is typed by its last session: Race ($($s[0].type))" ($s[0].type -eq 'Race')
    Check "the best lap is practice lap 5, 91.000 ($($s[0].best) on lap $($s[0].bestLap))" ([math]::Abs([double]$s[0].best - 91.0) -lt 0.0005 -and $s[0].bestLap -eq 5)
  }

  Section '3. one file with one session: the same numbers as before'
  $c1 = Career $one $nameTwo 'one'
  $s1 = @($c1.sessions)
  Check "one session ($($s1.Count))" ($s1.Count -eq 1)
  if ($s1.Count -eq 1) {
    $lapN = (@($s1[0].lapN) -join ','); $lapT = (@($s1[0].lapT) | ForEach-Object { '{0:0.###}' -f $_ }) -join ','
    Check "five laps, 1-5, 95 94 93 92 91 ($lapN | $lapT)" ($s1[0].valid -eq 5 -and $lapN -eq '1,2,3,4,5' -and $lapT -eq '95,94,93,92,91')
    Check "typed Practice ($($s1[0].type)), best 91.000 on lap 5" ($s1[0].type -eq 'Practice' -and [math]::Abs([double]$s1[0].best - 91.0) -lt 0.0005 -and $s1[0].bestLap -eq 5)
  }

  # the Session Review page's own lap list (sessionreview.cs) is still one row per lap number: not changed here, only checked to still run
  Section '4. the Session Review run over the two-session file still works'
  $out = Join-Path $work 'sess.json'
  $code = Run "--analysis --session --corners --root `"$root`" --dir `"$two`" --id `"$nameTwo`" --lap 0 --ref pb --out `"$out`""
  Check "the session run finished ($code)" ($code -eq 0 -and (Test-Path -LiteralPath $out))
  if (Test-Path -LiteralPath $out) {
    $j = [IO.File]::ReadAllText($out) | ConvertFrom-Json
    $list = (@($j.laps) | ForEach-Object { "$($_.n)=$($_.time)" }) -join ' '
    Check "its lap list has laps ($list)" (@($j.laps).Count -ge 5)
  }
}
finally { Remove-Item $work -Recurse -Force -ErrorAction SilentlyContinue }
"$pass passed, $fail failed."
if ($fail -gt 0) { exit 1 }
