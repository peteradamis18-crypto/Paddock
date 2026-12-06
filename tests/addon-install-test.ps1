# addon-install-test.ps1 (W1-8) - the Stream Deck add-on installs itself: install.ps1 -Stage, AddOn.Install (dash\src\addon.cs), the
# guard lists and tools\addon-update.ps1. OFFLINE: scratch folders and a pretend irdash on another port. It never touches
# %APPDATA%, Stream Deck or the real irdash.
#   powershell -ExecutionPolicy Bypass -File tests\addon-install-test.ps1
. (Join-Path $PSScriptRoot 'guard.ps1')
Assert-RigFree
$root = Split-Path -Parent $PSScriptRoot
$csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
$tmp = Join-Path $env:TEMP "addon-install-test-$PID"; New-Item -ItemType Directory -Force $tmp | Out-Null
$pass = 0; $fail = 0
function Section($n) { Assert-RigFree -Where $n; "$n" }
function Check($what, $ok) { if ($ok) { $script:pass++; "  ok    $what" } else { $script:fail++; "  FAIL  $what" } }
$job = $null
try {
  Section '1. install.ps1 -Stage builds the folder and stops'
  $pkg = Join-Path $root 'deck-intro\build\com.peter.rigintro.streamDeckPlugin'
  if (Test-Path $pkg) { Remove-Item $pkg -Force }
  $before = @(Get-Process explorer -ErrorAction SilentlyContinue).Count
  $o = (& powershell -ExecutionPolicy Bypass -File (Join-Path $root 'deck-intro\install.ps1') -Stage) -join "`n"
  $stage = Join-Path $root 'deck-intro\build\com.peter.rigintro.sdPlugin'
  $ver = [regex]::Match([IO.File]::ReadAllText((Join-Path $root 'deck-intro\install.ps1')), "\`$ver = '([0-9.]+)'").Groups[1].Value
  Check "-Stage says staged ($o)" ($o -match '^staged ')
  Check "manifest.json has Version = `$ver ($ver)" ((Test-Path "$stage\manifest.json") -and (([IO.File]::ReadAllText("$stage\manifest.json")) -match "`"Version`":\s*`"$([regex]::Escape($ver))`""))
  Check 'plugin.html is there' (Test-Path "$stage\plugin.html")
  # every profile the manifest names is bundled, and nothing else (10 since the profile list last changed; the count used to be fixed at 11)
  $named = @([regex]::Matches([IO.File]::ReadAllText("$stage\manifest.json"), '"Name"\s*:\s*"(Rig[A-Za-z]+)"') | ForEach-Object { $_.Groups[1].Value })
  $have = @(Get-ChildItem $stage -Filter *.streamDeckProfile | ForEach-Object { $_.BaseName })
  Check "the bundled profiles are exactly the $($named.Count) the manifest names" (($named.Count -ge 10) -and ($have.Count -eq $named.Count) -and -not ($named | Where-Object { $have -notcontains $_ }))
  Check 'no .streamDeckPlugin package was made, nothing was opened' (-not (Test-Path $pkg))

  Section '2. AddOn.Install on scratch folders'
  $out = & $csc /nologo /target:exe "/out:$tmp\addon-main.exe" /r:System.dll /r:System.Core.dll (Join-Path $root 'dash\src\addon.cs') (Join-Path $PSScriptRoot 'addon-install-main.cs') 2>&1
  Check 'addon.cs compiles alone (C# 5, Windows csc)' ((Test-Path "$tmp\addon-main.exe") -and -not ($out | Where-Object { $_ -match 'error' }))
  if (Test-Path "$tmp\addon-main.exe") {
    Assert-RigFree -Where 'addon rules'
    & "$tmp\addon-main.exe" "$tmp\run" | Out-File "$tmp\out.txt" -Encoding utf8
    foreach ($l in (Get-Content "$tmp\out.txt" -Encoding utf8)) {
      if ($l -match '^\s+ok\s') { $script:pass++; $l } elseif ($l -match '^\s+FAIL\s') { $script:fail++; $l } elseif ($l -notmatch 'passed, .* failed') { $l }
    }
  } else { $out }
  $b = [IO.File]::ReadAllText((Join-Path $root 'dash\build.ps1'))
  Check 'addon.cs is in dash\build.ps1' ($b -match 'src\\addon\.cs')
  Check 'addon.cs stays C# 5 (no $", ?., nameof, out var)' (-not ([IO.File]::ReadAllText((Join-Path $root 'dash\src\addon.cs')) -match '\$"|\?\.[A-Za-z]|nameof\(|out var '))
  $ac = [IO.File]::ReadAllText((Join-Path $root 'dash\src\addon.cs'))
  Check 'W10-B: live waits are 40 s to connect, 5 s connected, 10 s before it starts a vanished app itself' ($ac -match 'WaitSeconds = 40, StableSeconds = 5, RestartAfterSeconds = 10;')
  Check 'W10-B: the deck lock is deleted only in the finally, after the settle wait' (($ac -match 'bool back = Settle\(t0, out exits\);') -and (([regex]::Matches($ac, 'File\.Delete\(lockFile\)')).Count -eq 1))

  Section '3. the guard lists and the route'
  $rs = [IO.File]::ReadAllText((Join-Path $root 'dash\src\rigstate.cs'))
  Check 'addoninstall is in Gate.GuardedDo' ($rs -match '(?s)GuardedDo = new HashSet<string> \{.*?"addoninstall".*?\};')
  Check '/api/addon is in the read-only API list' ($rs -match '(?s)ReadOnlyApi = new HashSet<string> \{.*?"/api/addon".*?\};')
  $id = [IO.File]::ReadAllText((Join-Path $root 'dash\src\irdash.cs'))
  Check 'irdash.cs routes addoninstall (AddOn.Handles) and GET /api/addon' (($id -match 'AddOn\.Handles\(dc\)') -and ($id -match 'path == "/api/addon"'))

  # W59-C: 1.17.0 asked /api/voice without X-Paddock and irdash refused it for 7 minutes (2026-12-04). Every request the add-on makes to a route that
  # changes state (/api/* except Gate's read-only list) or with method POST must carry the header: through sendCmd, or an X-Paddock in the call itself.
  Section '3b. plugin.html: every state-changing request carries X-Paddock (W59-C)'
  $ro = @([regex]::Matches(([regex]::Match($rs, '(?s)ReadOnlyApi = new HashSet<string> \{(.*?)\};').Groups[1].Value), '"(/api/[^"]+)"') | ForEach-Object { $_.Groups[1].Value })
  function Find-HeaderlessRequests($html) {
    $bad = @()
    foreach ($ln in ($html -split "`n")) {
      foreach ($m in [regex]::Matches($ln, "(fetchT|fetch)\(([^\r]*)")) {
        $call = $m.Groups[2].Value
        if ($call -match 'X-Paddock') { continue }
        $paths = @([regex]::Matches($call, "'(/api/[A-Za-z0-9/_-]+)") | ForEach-Object { $_.Groups[1].Value })
        $changes = ($call -match "method\s*:\s*['""]POST['""]") -or @($paths | Where-Object { $ro -notcontains $_ }).Count -gt 0
        if ($changes) { $bad += $ln.Trim() }
      }
    }
    return $bad
  }
  $html = [IO.File]::ReadAllText((Join-Path $root 'deck-intro\plugin.html'), [Text.Encoding]::UTF8)
  Check "the read-only list was read from rigstate.cs ($($ro.Count) routes, includes /api/review)" ($ro.Count -ge 5 -and $ro -contains '/api/review')
  $bad = @(Find-HeaderlessRequests $html)
  Check "plugin.html: no state-changing request without X-Paddock$(if ($bad.Count) { ' -> ' + $bad[0] })" ($bad.Count -eq 0)
  Check 'plugin.html still has requests the lint can see (sendCmd, the /api/voice fetch)' (($html -match 'function sendCmd') -and ($html -match "/api/voice'"))
  # the lint fails on a stripped copy: the /api/voice fetch without its header (what 1.17.0 shipped), and a POST without it
  $stripped = $html.Replace("fetchT(API + '/api/voice', 0, { 'X-Paddock': PADDOCK_SECRET })", "fetchT(API + '/api/voice')")
  Check 'negative: a copy with the /api/voice header stripped is caught' ($stripped -ne $html -and @(Find-HeaderlessRequests $stripped).Count -ge 1)
  $post = $html + "`nfetch(API + '/anything', { method: 'POST' });`n"
  Check 'negative: a POST fetch without the header is caught' (@(Find-HeaderlessRequests $post).Count -ge 1)
  Check 'a POST fetch that carries the header passes' (@(Find-HeaderlessRequests ($html + "`nfetch(API + '/anything', { method: 'POST', headers: { 'X-Paddock': '1' } });`n")).Count -eq 0)

  Section '4. tools\addon-update.ps1 against a pretend irdash'
  $port = 18199
  $job = Start-Job -ArgumentList $port, $tmp -ScriptBlock {
    param($port, $tmp)
    $l = New-Object Net.HttpListener; $l.Prefixes.Add("http://localhost:$port/"); $l.Start()
    while ($true) {
      $c = $l.GetContext()
      $say = [IO.File]::ReadAllText("$tmp\say.txt"); $code = [int][IO.File]::ReadAllText("$tmp\code.txt")
      [IO.File]::WriteAllText("$tmp\seen.txt", "$($c.Request.Url.PathAndQuery)|$($c.Request.Headers['X-Paddock'])")
      $bytes = [Text.Encoding]::UTF8.GetBytes('{"say":"' + $say + '"}'); $c.Response.StatusCode = $code; $c.Response.ContentType = 'application/json'
      $c.Response.OutputStream.Write($bytes, 0, $bytes.Length); $c.Response.Close()
    }
  }
  Start-Sleep -Milliseconds 1500
  $upd = Join-Path $root 'tools\addon-update.ps1'
  foreach ($case in @(@('Add-on 1.9.2.0 installed and running', 200, 0), @('Add-on 1.9.2.0 copied, but it has not connected yet ' + [char]0xB7 + ' look at the deck', 409, 1), @('Add-on 1.9.2.0 is already installed', 200, 0))) {   # 5dfa2e9: nothing to do is not a failure
    [IO.File]::WriteAllText("$tmp\say.txt", $case[0]); [IO.File]::WriteAllText("$tmp\code.txt", [string]$case[1]); Remove-Item "$tmp\seen.txt" -ErrorAction SilentlyContinue
    $o = (& powershell -ExecutionPolicy Bypass -File $upd -Port $port) -join "`n"; $ec = $LASTEXITCODE
    Check "'$($case[0])': words printed, exit code $($case[2])" (($o -match [regex]::Escape($case[0])) -and ($ec -eq $case[2]))
    Check '  the request was /api/do?c=addoninstall with X-Paddock: 1' ((Test-Path "$tmp\seen.txt") -and ([IO.File]::ReadAllText("$tmp\seen.txt") -eq '/api/do?c=addoninstall|1'))
  }
  Stop-Job $job; Remove-Job $job -Force; $job = $null
  $o = (& powershell -ExecutionPolicy Bypass -File $upd -Port $port) -join "`n"; $ec = $LASTEXITCODE
  Check 'no irdash answering: a plain sentence and exit code 1' (($o -match 'irdash did not answer') -and ($ec -eq 1))
} finally {
  if ($job) { Stop-Job $job -ErrorAction SilentlyContinue; Remove-Job $job -Force -ErrorAction SilentlyContinue }
  Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
}
''; "$pass ok, $fail FAIL"
if ($fail -gt 0) { exit 1 }
