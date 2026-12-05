# session-guards-test.ps1 (W0-2) - nothing that clicks in iRacing, restarts an app or moves/deletes files runs while a session is on;
# a paired phone keeps only its in-session buttons; a route that changes something needs X-Paddock: 1, so a web page's blind
# fetch('http://localhost:8199/api/do?c=...') is refused. OFFLINE:
#   1-7  dash\src\rigstate.cs compiled alone with tests\session-guards-unit.cs: the rules with a pretend session on and off
#   8    a real browser (headless Chrome) against a pretend irdash on port 8299 that answers with the SAME Gate functions: the add-on's
#        page (file://, Origin null) with the header, the top screen's same-origin fetch, and a foreign site's blind fetch, image and
#        header fetch. Nothing reaches the real irdash (8199).
#   9    irdash.cs, phone.cs, vault.cs, recorder.cs, doctor.cs, plugin.html and irdeck are wired to those rules (source).
#   powershell -ExecutionPolicy Bypass -File tests\session-guards-test.ps1
# paddock-offline: 8199 appears only inside source text this suite lints, never as a request (W43-B guard opt-out)
. (Join-Path $PSScriptRoot 'guard.ps1')
Assert-RigFree
try { [Diagnostics.Process]::GetCurrentProcess().PriorityClass = 'BelowNormal' } catch { }
$root = Split-Path -Parent $PSScriptRoot
$csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
$tmp = Join-Path $env:TEMP "session-guards-$PID"; New-Item -ItemType Directory -Force $tmp | Out-Null
$pass = 0; $fail = 0
function Check($what, $ok, $why) { if ($ok) { $script:pass++; "  ok    $what" } else { $script:fail++; "  FAIL  $what" + $(if ($why) { " -> $why" } else { '' }) } }
$server = $null
try {
  '0. build'
  $exe = Join-Path $tmp 'guards.exe'
  $out = & $csc /nologo /target:exe "/out:$exe" /r:System.dll /r:System.Core.dll (Join-Path $root 'dash\src\rigstate.cs') (Join-Path $root 'dash\src\proc.cs') (Join-Path $root 'dash\src\jobs.cs') (Join-Path $PSScriptRoot 'session-guards-unit.cs') 2>&1
  Check 'rigstate.cs + jobs.cs + the test harness compile' ((Test-Path $exe) -and -not ($out | Where-Object { $_ -match 'error' }))
  if (-not (Test-Path $exe)) { $out; throw 'no build' }
  foreach ($l in (& $exe unit)) { if ($l -match '^\s+ok\s') { $script:pass++; $l } elseif ($l -match '^\s+FAIL\s') { $script:fail++; $l } elseif ($l -notmatch 'passed, .* failed') { $l } }

  ''; '8. a real browser against the same rules (pretend irdash on 8299, a "foreign" site on 8298)'
  $chrome = @("$env:ProgramFiles\Google\Chrome\Application\chrome.exe", "${env:ProgramFiles(x86)}\Google\Chrome\Application\chrome.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1
  $busy = @(Get-NetTCPConnection -State Listen -LocalPort 8298, 8299 -ErrorAction SilentlyContinue)
  if (-not $chrome) { Check 'Chrome found' $false }
  elseif ($busy.Count -gt 0) { Check 'ports 8298 / 8299 are free for the pretend irdash (another test is using them: run again later)' $false }
  else {
    $log = Join-Path $tmp 'server.log'
    $done = "window.__done = (r) => { document.getElementById('out').textContent = r.join('\n'); };"
    # the Stream Deck add-on: a local file page, Origin "null". With its secret as X-Paddock (the installed new add-on) and without (today's).
    $secret = -join ((1..16) | ForEach-Object { '{0:x2}' -f (Get-Random -Maximum 256) })
    function AddonPage($run) { Set-Content (Join-Path $tmp "addon$run.html") -Encoding UTF8 -Value @"
<pre id="out">waiting</pre><script>$done
(async () => { const r = [];
  try { const a = await fetch('http://localhost:8299/api/do?c=addonhdr$run', { cache: 'no-store', headers: { 'X-Paddock': '$secret' } }); r.push('addonhdr$run ' + a.status); } catch (e) { r.push('addonhdr$run failed ' + e.name); }
  try { const b = await fetch('http://localhost:8299/api/do?c=addonplain$run', { cache: 'no-store' }); r.push('addonplain$run ' + b.status); } catch (e) { r.push('addonplain$run failed ' + e.name); }
  __done(r); })();</script>
"@ }
    AddonPage 'A'; AddonPage 'B'
    # any web page that hides in a sandboxed iframe (Origin "null") and sends X-Paddock: 1 itself, and one with no header at all
    $inner = "<script>fetch('http://localhost:8299/api/do?c=sbxhdr', { headers: { 'X-Paddock': '1' } }).catch(() => 0); fetch('http://localhost:8299/api/do?c=sbxplain').catch(() => 0);</script>"
    Set-Content (Join-Path $tmp 'sandbox.html') -Encoding UTF8 -Value ('<pre id="out">sandbox</pre><iframe sandbox="allow-scripts" srcdoc="' + $inner.Replace('"', '&quot;') + '"></iframe>')
    # the top screen: a page irdash serves itself, fetching a command with no header (Chrome marks it same-origin)
    Set-Content (Join-Path $tmp 'top.html') -Encoding UTF8 -Value @"
<pre id="out">waiting</pre><script>$done
(async () => { const r = [];
  try { const a = await fetch('/api/do?c=topsame', { cache: 'no-store' }); r.push('topsame ' + a.status); } catch (e) { r.push('topsame failed ' + e.name); }
  __done(r); })();</script>
"@
    # any other web page: a blind no-cors fetch, an image, and a fetch that tries to send the header itself
    Set-Content (Join-Path $tmp 'evil.html') -Encoding UTF8 -Value @"
<pre id="out">waiting</pre><script>$done
(async () => { const r = [];
  try { await fetch('http://localhost:8299/api/do?c=evilblind', { mode: 'no-cors', cache: 'no-store' }); r.push('evilblind sent'); } catch (e) { r.push('evilblind failed ' + e.name); }
  await new Promise(res => { const i = new Image(); i.onload = i.onerror = () => res(); i.src = 'http://localhost:8299/api/do?c=evilimg'; });
  try { const c = await fetch('http://localhost:8299/api/do?c=evilhdr', { cache: 'no-store', headers: { 'X-Paddock': '1' } }); r.push('evilhdr ' + c.status); } catch (e) { r.push('evilhdr failed ' + e.name); }
  __done(r); })();</script>
"@
    $server = Start-Process -FilePath $exe -ArgumentList @('serve', "`"$tmp`"", '60', "`"$log`"") -PassThru -WindowStyle Hidden
    for ($i = 0; $i -lt 50 -and -not ((Test-Path $log) -and ((Get-Content $log -Raw) -match 'ready')); $i++) { Start-Sleep -Milliseconds 100 }
    function Dump($url) {
      $prof = Join-Path $tmp ('chrome-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
      $dump = Join-Path $tmp ('dom-' + [guid]::NewGuid().ToString('N').Substring(0, 8) + '.txt')
      $null = Start-Process -FilePath $chrome -ArgumentList @('--headless=new', '--disable-gpu', '--no-first-run', "--user-data-dir=$prof", '--virtual-time-budget=8000', '--dump-dom', $url) -NoNewWindow -PassThru -RedirectStandardOutput $dump -RedirectStandardError ($dump + '.err') -Wait
      if (Test-Path $dump) { return (Get-Content $dump -Raw) }; return ''
    }
    # run A: no secret in force yet (dash\deck-secret.txt missing): the transition, everything from the add-on works
    $a = Dump ('file:///' + ((Join-Path $tmp 'addonA.html') -replace '\\', '/'))
    $t = Dump 'http://localhost:8299/top.html'
    $e = Dump 'http://127.0.0.1:8298/evil.html'
    # run B: the secret is in force (the new add-on is installed)
    [IO.File]::WriteAllText((Join-Path $tmp 'deck-secret.txt'), $secret)
    $b2 = Dump ('file:///' + ((Join-Path $tmp 'addonB.html') -replace '\\', '/'))
    $sb = Dump 'http://127.0.0.1:8298/sandbox.html'
    Start-Sleep -Milliseconds 300
    $seen = if (Test-Path $log) { Get-Content $log -Raw } else { '' }
    Check 'the add-on WITH the header: the browser asks first (OPTIONS, Origin null) and gets a yes' ($seen -match 'OPTIONS /api/do\?c=addonhdrA origin=null -> 204')
    Check 'no secret in force yet: the add-on''s commands answer 200, with or without the header (the deck keeps working until Peter clicks Install)' ($a -match 'addonhdrA 200' -and $a -match 'addonplainA 200')
    Check 'secret in force: the add-on with its secret -> 200' ($b2 -match 'addonhdrB 200' -and $seen -match "GET c=addonhdrB origin=null site=\S* paddock=$secret -> 200")
    Check 'secret in force: Origin null without the secret -> 403' ($b2 -match 'addonplainB 403')
    Check 'secret in force: a web page in a sandboxed iframe sending X-Paddock: 1 itself passes the preflight but its command is REFUSED (403)' ($seen -match 'GET c=sbxhdr origin=null site=cross-site paddock=1 -> 403')
    Check 'secret in force: the sandboxed iframe''s plain fetch is REFUSED (403)' ($seen -match 'GET c=sbxplain origin=null site=cross-site paddock= -> 403')
    Check 'the top screen''s own page, no header: Chrome marks it same-origin -> 200' ($t -match 'topsame 200' -and $seen -match 'GET c=topsame origin= site=same-origin paddock= -> 200')
    Check 'a foreign page''s blind fetch reaches irdash marked cross-site and is REFUSED (403)' ($seen -match 'GET c=evilblind origin=\S* site=cross-site paddock= -> 403')
    Check 'a foreign page''s <img src=...api/do...> is REFUSED (403)' ($seen -match 'GET c=evilimg origin=\S* site=cross-site paddock= -> 403')
    Check 'a foreign page that adds the header itself is stopped at the preflight: the command never arrives' ($seen -match 'OPTIONS /api/do\?c=evilhdr origin=http://127\.0\.0\.1:8298 -> 403' -and $seen -notmatch 'GET c=evilhdr' -and $e -match 'evilhdr failed')
    if ($fail -gt 0) { '  server saw:'; $seen; '  pages:'; $a; $t; $e; $b2; $sb }
  }

  ''; '9. wired into irdash, the phone, the Vault, the recorder, the add-on and irdeck (source)'
  function ReadSrc($p) { [IO.File]::ReadAllText((Join-Path $root $p)) }
  $ir = ReadSrc 'dash\src\irdash.cs'; $ph = ReadSrc 'dash\src\phone.cs'; $va = ReadSrc 'dash\src\vault.cs'; $re = ReadSrc 'dash\src\recorder.cs'; $dr = ReadSrc 'dash\src\doctor.cs'; $pl = ReadSrc 'deck-intro\plugin.html'
  Check 'irdash answers OPTIONS with Gate.PreflightOk' ($ir -match 'if \(method == "OPTIONS"\)' -and $ir -match 'Gate\.PreflightOk\(hdr, port\)')
  Check 'irdash refuses a changing route without the header (403), before any route runs' ($ir -match 'if \(Gate\.ChangesState\(method, path\)\)' -and $ir -match 'Gate\.HeaderRefusal\(hdr, !asPhone, port\)' -and $ir.IndexOf('Gate.ChangesState(method, path)') -lt $ir.IndexOf('path == "/api/do"'))
  Check 'the refusal line says what the request carried (origin, site, which header) and its command (2026-11-15: the deck was refused for a day and the log did not say why)' ($ir -match 'RigState\.LogOnce\("header " \+ path, "http: refused " \+ path \+ \(query\.Length > 0' -and $ir -match 'hr \+ "; " \+ Gate\.HeaderSummary\(hdr\) \+ "\)"\)')
  Check 'irdash answers the guarded routes 409 with the sentence' ($ir -match 'string sg = Gate\.GuardRoute\(path, ParseQuery\(query\)\);' -and $ir -match 'Send\(s, 409, "application/json; charset=utf-8", Encoding\.UTF8\.GetBytes\("\{\\"error\\":" \+ Json\.Str\(sg\)')
  Check '/api/do: guarded commands and the phone''s in-session list answer 409, and the top screen says why (KeyMsg)' ($ir -match 'string dg = Gate\.GuardDo\(dc, da\);' -and $ir -match 'asPhone && RigState\.SessionOn && !Gate\.PhoneMayWhileSession\(dc, da\)' -and $ir -match 'KeyMsg\.Set\([^;]*dg, "no"\); Send\(s, 409')
  Check 'the LAN gate is an allow-list (Gate.PhonePath), the deny-list stays as a second wall' ($ir -match 'if \(!Gate\.PhonePath\(path\) \|\| Phone\.Hidden\(path, method\)\)')
  Check 'the Stream Deck restart stays allowed in a session, logged as such' (([regex]::Matches($ir, 'Stream Deck restarted during a session')).Count -ge 2)
  Check 'the Rig Doctor shows its last result instead of running (and its timer waits) while a session is on' ($dr -match 'if \(RigState\.SessionOn\) \{ RigState\.Refuse\("Rig Doctor check' -and $dr -match 'if \(RigState\.SessionOn\) return;')
  Check 'Recorder.Save refuses the big move of a FINISHED session in a session (SESSION), the open session''s SAVE is a note' ($re -match 'if \(RigState\.SessionOn\) \{ RigState\.Refuse\("SAVE of finished session " \+ s\.Id\); recState = "SESSION"; return "SESSION"; \}')
  Check 'phone: the token from the header or the cookie only (no ?t=)' ($ph -notmatch 'q\.TryGetValue\("t", out tok\)')
  Check 'phone: the cookie is HttpOnly' ($ph -match 'SameSite=Lax; HttpOnly')
  Check 'phone: 8 wrong codes lock pairing for 60 s' ($ph -match 'lockedUntil = DateTime\.UtcNow\.AddSeconds\(60\)' -and $ph -match 'if \(DateTime\.UtcNow < lockedUntil\)')
  Check 'phone: forget-every-phone only from this PC' ($ph -match 'if \(q\.ContainsKey\("all"\) && !local\) \{ code = 403;')
  Check 'phone: listens on the home network adapters only (default route or a gateway, never VPN or virtual: Gate.PhoneAdapter)' ($ph -match 'GetBestInterface' -and $ph -match 'if \(!Gate\.PhoneAdapter\(ni\.Name, ni\.Description, index >= 0 && index == best, HasGateway\(ip\)\)\) continue;')
  # W0-1 merged in: one helper (sendCmd) puts the 2 s timeout and X-Paddock: PADDOCK_SECRET on every command; cmd, the name draft, the doctor key and the CONFIRM screen use it
  Check 'the add-on sends its secret as X-Paddock with every command (cmd, the name draft, the doctor key, the CONFIRM screen)' (([regex]::Matches($pl, "\{ 'X-Paddock': PADDOCK_SECRET \}")).Count -eq 2 -and $pl -match "fetchT\(API \+ '/api/voice', 0, \{ 'X-Paddock': PADDOCK_SECRET \}\)" -and $pl -match "function sendCmd\(path\) \{\s*return fetchT\(API \+ path, 0, \{ 'X-Paddock': PADDOCK_SECRET \}\);" -and $pl -match "await sendCmd\(\(base \|\| '/api/do'\)" -and $pl -match "draft\(\) \{ sendCmd\('/api/guest/draft'" -and $pl -match "await sendCmd\('/api/do\?c=doctor'\)" -and $pl -match "const r = await sendCmd\('/api/do\?c=' \+ encodeURIComponent\(c\)" -and $pl -notmatch "fetchT\(API \+ '/api/(do|guest/draft)" -and $pl -match "const PADDOCK_SECRET = '1';")
  # W17-D: derived per call site, no number the code owns. Every route literal in src\*.cs that irdash's Gate.ChangesState calls a change
  # (/api/* outside ReadOnlyApi, and the named /vault, /share, /perf, /phone, /analysis routes, read from rigstate.cs) needs the header in the
  # same function: a member starts at an 8-space indent, like every member in src\.
  $rs = ReadSrc 'dash\src\rigstate.cs'
  $roApi = @([regex]::Matches([regex]::Match($rs, '(?s)ReadOnlyApi = new HashSet<string> \{(.*?)\};').Groups[1].Value, '"(/api/[^"]+)"') | ForEach-Object { $_.Groups[1].Value })
  $chg = @([regex]::Matches([regex]::Match($rs, '(?s)public static bool ChangesState\(.*?\n        \}').Value, 'case "(/[^"]+)":') | ForEach-Object { $_.Groups[1].Value })
  $chgPre = @([regex]::Matches([regex]::Match($rs, '(?s)public static bool ChangesState\(.*?\n        \}').Value, 'path\.StartsWith\("(/(?!api/)[^"]+)"') | ForEach-Object { $_.Groups[1].Value })
  function Test-Changes($route) { if ($route.StartsWith('/api/')) { return ($roApi -notcontains $route) }; return (($chg -contains $route) -or @($chgPre | Where-Object { $route.StartsWith($_) }).Count -gt 0) }
  # the call sites: a quoted route, or one right after the port ("http://127.0.0.1:8199/api/do?c=" or DashBase() + "/api/nav?to=")
  function Get-HeaderSites([string]$text, [string]$file) {
    $rows = @()
    $lines = $text -split "`n"
    $heads = @(); for ($i = 0; $i -lt $lines.Count; $i++) { if ($lines[$i] -match '^\s{8}(?:public |private |internal )?static [^=;]*\(' -and $lines[$i] -notmatch ';\s*$') { $heads += $i } }
    for ($i = 0; $i -lt $lines.Count; $i++) {
      if ($lines[$i].TrimStart().StartsWith('//')) { continue }
      foreach ($m in [regex]::Matches($lines[$i], '(?:"|:8199)(/(?:api|vault|share|perf|phone|analysis)/[A-Za-z0-9/_\-]*)')) {
        $route = $m.Groups[1].Value
        if (-not (Test-Changes $route)) { continue }
        $from = 0; $to = $lines.Count - 1
        foreach ($h in $heads) { if ($h -le $i) { $from = $h } elseif ($to -eq $lines.Count - 1) { $to = $h - 1 } }
        $body = ($lines[$from..$to] -join "`n")
        $rows += [pscustomobject]@{ at = "$file`:$($i + 1)"; route = $route; ok = ($body -match 'Headers\["X-Paddock"\] = "1"') }
      }
    }
    return $rows
  }
  $sites = @(); foreach ($f in Get-ChildItem (Join-Path $root 'src\*.cs')) { $sites += @(Get-HeaderSites ([IO.File]::ReadAllText($f.FullName)) $f.Name) }
  $noHdr = @($sites | Where-Object { -not $_.ok })
  Check "irdeck sends X-Paddock on every call to irdash that changes something, per call site ($($sites.Count) sites in src\*.cs: $((@($sites | ForEach-Object { $_.route } | Select-Object -Unique)) -join ', '))" ($sites.Count -gt 0 -and $noHdr.Count -eq 0) (($noHdr | ForEach-Object { "$($_.at) $($_.route)" }) -join '; ')
  # bite: a pretend function that calls /api/do without the header is caught, a read-only route is not a site
  $bite = "        static int A()`n        {`n            wc.DownloadString(`"http://127.0.0.1:8199/api/do?c=x`");`n        }`n        static int B()`n        {`n            wc.Headers[`"X-Paddock`"] = `"1`"; wc.DownloadString(DashBase() + `"/api/nav?to=home`");`n            wc.DownloadString(`"http://127.0.0.1:8199/api/library`");`n        }`n"
  $bs = @(Get-HeaderSites $bite 'bite.cs')
  Check 'bite: a call to /api/do without the header is caught, one with it passes, a read-only route is no site' ($bs.Count -eq 2 -and -not $bs[0].ok -and $bs[0].route -eq '/api/do' -and $bs[1].ok) (($bs | ForEach-Object { "$($_.at) $($_.route) $($_.ok)" }) -join '; ')
  Check 'irdash''s own second-start call sends it too' ($ir -match 'wc\.Headers\["X-Paddock"\] = "1"; wc\.DownloadString\("http://localhost:" \+ cfg\.Port \+ "/api/open"\)')
  Check 'RACES and the recorder answer whether the Vault is on or off' ($va -match 'public static bool RecorderRoute\(string path\)' -and $va -match 'if \(!Serving && !RecorderRoute\(path\)' -and $va -match 'return \(Serving \|\| RecorderCommand\(c\)\)' -and $ir -match '!Vault\.Serving && !vaultTest && !Vault\.RecorderRoute\(path\)')
  $inst = ReadSrc 'deck-intro\install.ps1'
  Check 'install.ps1 puts a random secret into the installed plugin.html and (first time) into dash\deck-secret-new.txt, reusing the one in force' ($inst -match 'RNGCryptoServiceProvider' -and $inst -match "-replace `"const PADDOCK_SECRET = '\[\^'\]\*';`"" -and $inst -match 'deck-secret-new\.txt' -and $inst -match "foreach \(\`$f in 'deck-secret\.txt', 'deck-secret-new\.txt'\)")
  Check 'the secret files never go to git (*.txt is ignored)' ((git -C $root check-ignore dash/deck-secret.txt) -and (git -C $root check-ignore dash/deck-secret-new.txt))
  $deb = ReadSrc 'dash\src\debrief.cs'
  Check 'DEBRIEF OPEN IN COSWORTH waits for the session to end (not only for driving)' ($deb -match 'if \(!Handles\(c\) \|\| RigState\.SessionOn\) return false;')
  Check 'KEEP in a session says why: Vault.Do sets the sentence, /api/do answers 409 with it' ($va -match 'if \(st == "SESSION"\) Refused = RigState\.NotInSession;' -and $ir -match 'if \(!ok && Vault\.Refused != null\)')
  # W3-1 moved RACES into the shell; D2 deleted the old coach, debrief and session review (v2\coach.js, debrief-v4.js, sessionreview.js)
  $www = (ReadSrc 'dash\www\app\pages\races.js') + (ReadSrc 'dash\www\phone\app.js')
  Check 'RACES and the phone refuse KEEP in plain words while a session is on (races.js notNow, the phone NOT NOW / Not while driving; copy lint took the sentence)' ($www -match 'notNow\(' -and $www -match '(?i)not while driving' -and $www -match '(?i)\bnot now\b')
  Check 'the clip list follows the vault when it changes (a test''s clips do not stay)' ($re -match '(?s)public static void VaultRootChanged\(\).{0,400}LoadSessions\(\);\s+LoadClips\(\);')
  $app = ReadSrc 'dash\www\phone\app.js'
  Check 'the phone app never puts the token in the address, a script cookie or localStorage, and sends X-Paddock: 1' ($app -notmatch "\?t=' \+" -and $app -notmatch 'document\.cookie' -and $app -notmatch "localStorage\.setItem\('pt'" -and $app -notmatch "q\.get\('t'\)" -and $app -match "const h = \{ 'X-Paddock': '1' \};")
  Check 'irdash re-writes an older phone''s cookie as HttpOnly' ($ph -match 'if \(ck != null && TokenOk\(null, hdr\)\) extra \+= "Set-Cookie: pt=" \+ ck \+ "; Path=/; Max-Age=31536000; SameSite=Lax; HttpOnly')
  Check 'the phone listener says so (hourly) when no adapter is left' ($ph -match 'if \(Allowed && want\.Count == 0\) RigState\.LogEvery\("phone-no-lan"' -and $ph -match 'Gate\.PhoneAdapter\(ni\.Name, ni\.Description')
  # the phone's in-session list = its own buttons (app.js KEYS) that are deck keys, in the pit / chat / volume / black-box groups plus the in-car helpers
  $keys = @([regex]::Matches($app, "\['(car|ses|pit|talk|vol|box|pc)', '([a-z0-9-]+)'") | ForEach-Object { @{ g = $_.Groups[1].Value; k = $_.Groups[2].Value } })
  $kmPath = @((Join-Path $root 'keys\keys.map'), 'C:\Users\peter\iRacingDeck\keys\keys.map') | Where-Object { Test-Path $_ } | Select-Object -First 1
  $deckKeys = if ($kmPath) { @(Get-Content $kmPath | ForEach-Object { ($_ -split '=')[0].Trim() }) } else { @() }
  $inCar = 'get-out', 'tow', 'spot-save', 'spot-back'
  $want = @($keys | Where-Object { ($_.g -in 'pit', 'talk', 'vol', 'box') -or ($_.g -eq 'ses' -and $_.k -in $inCar) } | ForEach-Object { $_.k } | Sort-Object)
  $have = @(& $exe keys | Sort-Object)
  Check "the phone's in-session list is exactly its own pit, chat, volume, black-box and in-car buttons ($($want.Count))" ((Compare-Object $want $have).Count -eq 0) "want $($want -join ',') have $($have -join ',')"
  if ($kmPath) { $notDeck = @($have | Where-Object { $_ -notin $deckKeys }); Check "every one of them is a deck key in keys.map ($kmPath)" ($notDeck.Count -eq 0) ($notDeck -join ',') } else { '  skip  keys\keys.map not found (a worktree has no keys folder)' }
  # W47-B (findings-pass-38): nothing on the deck can hurt him in an official race
  $sk = ReadSrc 'dash\src\sdkreader.cs'; $rp = ReadSrc 'dash\src\replay.cs'
  Check 'W47-B the SDK reader feeds WeekendInfo Official: 1 once per session version, and false with no session (RigState.FeedOfficial)' ($sk -match 's\.Official = Str\(wi, "Official"\)\.Trim\(\) == "1";' -and $sk -match 'RigState\.FeedOfficial\(s != null && s\.Official\);' -and $sk -match 'parsedYaml = null; RigState\.FeedOfficial\(false\); return; \}')
  Check 'W47-B irdash hands the watcher''s sim state to RigState (a loading sim counts as a session for the guards)' ($ir -match 'RigState\.WatchSimState = delegate \(\) \{ return Watch\.SimState; \};')
  $gdo = [regex]::Match($ir, '(?s)public static bool Do\(string c, string a\)\s*\{.*?\n        \}').Value
  Check 'W47-B Guest.Do refuses only the friends-mode verbs (IsRefusedOfficial) in an official race FIRST (before irdeck is looked for): a log line and NOT IN AN OFFICIAL RACE on the top screen' ($gdo -match '(?s)^public static bool Do.*?if \(IsRefusedOfficial\(c\) && RigState\.Official\)\s*\{\s*RigState\.LogOnce\("guest official " \+ c,[^;]*;\s*KeyMsg\.Set\("friends", RigState\.NotOfficial, "no"\);\s*return false;\s*}\s*if \(Watch\.IrdeckPath == null')
  $cmds = @([regex]::Matches([regex]::Match($gdo, '(?s)switch \(c\)(.*?)default:').Groups[1].Value, 'case "([a-z]+)":') | ForEach-Object { $_.Groups[1].Value } | Sort-Object)
  $set = @([regex]::Matches([regex]::Match($ir, 'Commands = new HashSet<string> \{([^}]*)\}').Groups[1].Value, '"([a-z]+)"') | ForEach-Object { $_.Groups[1].Value } | Sort-Object)
  Check "W47-B Guest.IsCommand is exactly Do's switch ($($cmds.Count) commands)" ($cmds.Count -gt 10 -and (Compare-Object $cmds $set).Count -eq 0) "switch $($cmds -join ',') set $($set -join ',')"
  # W50: the refused set is the friends-mode verbs only; the in-session MY DRIVE keys and off/restore/voice always pass
  $ref = @([regex]::Matches([regex]::Match($ir, 'RefusedOfficial = new HashSet<string> \{([^}]*)\}').Groups[1].Value, '"([a-z]+)"') | ForEach-Object { $_.Groups[1].Value })
  $okVerbs = @('off','restore','voice','voldown','volup','seatdown','seatup','getout')
  $union = @($ref + $okVerbs | Where-Object { $_ -ne 'restore' -and $_ -ne 'voice' } | Sort-Object)
  Check "W50 Do's switch = the refused friends verbs + off, voldown, volup, seatdown, seatup, getout; none of the passing verbs is refused ($($ref.Count) refused)" ($ref.Count -eq 13 -and (Compare-Object $cmds $union).Count -eq 0 -and @($ref | Where-Object { $_ -in $okVerbs }).Count -eq 0) "switch $($cmds -join ',') refused $($ref -join ',')"
  Check 'W54/W56 Guest.Tick skips guest voice in an official race, with the car on track or while the sim loads (one hourly line), and applies the pending name after' ($ir -match 'if \(Sv\(State\(\), "cc_pending"\) != ""\)\s*\{[^}]*RigState\.Official \|\| RigState\.Driving \|\| RigState\.SimLoading\) \{ RigState\.LogEvery\("guest voice session", 3600, [^;]*; return; \}\s*args = "guest voice";' -and ([regex]::Matches($ir, 'args = "guest voice"')).Count -eq 1)
  Check 'W47-B Guest.Tick never sends guest hold in an official race (it set the guest''s light wheel every 15 s), and logs why' ($ir -match 'if \(need && RigState\.Official\) RigState\.LogEvery\("guest hold official", [^;]*;\s*else if \(need\) args = "guest hold";' -and ([regex]::Matches($ir, 'args = "guest hold"')).Count -eq 1)
  Check 'W47-B /guest carries official (the add-on''s FRIENDS screen reads it)' ($ir -match '",\\"official\\":" \+ \(RigState\.Official \? "true" : "false"\)')
  Check 'W47-B REPLAY pressed while driving: still 400, and NOT WHILE DRIVING on the top screen' ($rp -match 'nothing sent"\); KeyMsg\.Set\("replay", "NOT WHILE DRIVING", "no"\); return false; \}')
  Check 'W47-B the /api/do refusal puts the guard''s label on the top screen (no sentence of its own)' ($ir -match 'if \(dg != null\) \{ KeyMsg\.Set\([^;]*dg, "no"\);' -and $ir -notmatch 'Not while a session is on')
  $fr = [regex]::Match($pl, '(?s)const Friends = new class extends Screen \{.*?\n\};').Value
  Check 'W47-B the add-on''s FRIENDS: in an official race no guest on is sent (off still goes, so a light wheel comes back), the top screen gets the word, the screen is the refusal and EXIT' ($fr -match "if \(this\.official\(\)\) \{ if \(!\(opts && opts\.test\)\) sendCmd\('/api/keymsg\?key=friends&text=' \+ encodeURIComponent\('NOT IN AN OFFICIAL RACE'\)" -and $fr -match "else if \(!\(opts && opts\.test\)\) this\.cmd\('on', '', '/api/guest/do'\);" -and $fr -match "if \(!\(opts && opts\.test\)\) this\.cmd\('off', '', '/api/guest/do'\);" -and $fr -match "(?s)if \(g\.official\) \{.*?text: 'NOT IN AN OFFICIAL RACE'.*?R\.push\(exitRegion\(\)\);\s*return R;" -and $fr -match 'official\(\) \{ return !!\(this\.g && this\.g\.official\); \}')
  # W55 (findings-pass-44): nothing fires by itself in the hour around his official race
  $sh = ReadSrc 'dash\src\share.cs'; $of = ReadSrc 'dash\src\official.cs'; $sbld = ReadSrc 'dash\src\statebuilder.cs'
  Check 'W55 irdash wires RaceSoon to his evening race (Official.HisRaceUtc: the first race of his series at or after the evening hour; his series races every 30 min, so not HOME''s next), and the jobs to RigState.HoldWhy; /official carries hisRace for the tooling guard' ($ir -match 'RigState\.NextRaceUtc = Official\.HisRaceUtc;' -and $ir -match 'Jobs\.HoldWhy = delegate \{ return RigState\.JobsHoldWhy; \};' -and $of -match 'DateTime hisRace = HisEveningRace\(nowUtc, today, evening, tz, q, hisAll\);' -and $of -match 'if \(!fake\) hisRaceUtc = hisRace;' -and $of -match 'today\.AddDays\(d\)\.AddHours\(evening\)' -and $of -match 'sb\.Append\(",\\"hisRace\\":"\)')
  Check 'W55 RigState.HoldWhy = the sim loading, the START mark, RaceSoon; the prober refreshes the race every 30 s' ($rs -match '(?s)public static string HoldWhy.*?if \(SimLoading\) return "the sim is loading";\s*if \(StartPressed\) return "a START key was pressed";\s*return RaceSoonWhy;' -and $rs -match 'try \{ RefreshRace\(false\); \}')
  Check 'W55 /state''s rig part carries raceSoon and raceSoonWhy' ($sbld -match '",\\"raceSoon\\":" \+ \(race != null' -and $sbld -match 'race = RigState\.RaceSoonWhy;')
  Check 'W55 the Doctor''s automatic fixes hold on HoldWhy (not after his FIX press), one line a minute; the 20 s quick look waits too' ($dr -match 'public static Func<string> HoldWhy = delegate \{ return RigState\.JobsHoldWhy; \};' -and $dr -match 'if \(!asked && Held\(\) != null\) return "race";' -and $dr -match 'RigState\.LogEvery\("doctor race hold", 60, "doctor: automatic fixes held, "' -and $dr -match 'bool held = Held\(\) != null;' -and $dr -match 'return !held && \(now - t\.Missing\)')
  $jb = ReadSrc 'dash\src\jobs.cs'; $rcd = ReadSrc 'dash\src\recorder.cs'
  Check 'W56 the worker looks at the holds only when a when-free job waits; a paused (-1) session-file join never starts ffmpeg twice' ($jb -match 'if \(q0\.WhenFree\) \{ anyWf = true;' -and $jb -match 'FreeNow\(now, anyWf\)' -and $jb -match 'askHold \? Hold\(\) : held' -and $rcd -match 'if \(pcm != null && rc != 0 && rc != -1\)')
  Check 'W55 KeepDash never reopens the dashboard in a session (the garage too) or while the sim loads' ($ir -match 'if \(RigState\.SessionOn \|\| RigState\.SimLoading\) return;' -and $ir -notmatch 'f\.Connected && f\.Num\("IsOnTrack"\) != 0')
  $rec = [regex]::Match($ir, '(?s)static void Recover\(string why\)\s*\{.*?\n        \}').Value
  Check 'W55 Watch.Recover is inert near his race or after a START press: "watch: would clear a stuck launch (...)" and return, before anything is killed' ($rec -match '(?s)^static void Recover\(string why\)\s*\{\s*string hold = RecoverHold\(\);\s*if \(hold != null\) \{ RigState\.LogOnce\("watch recover hold", "watch: would clear a stuck launch \(" \+ why \+ "\) - " \+ hold\); return; \}' -and $ir -match 'return "not while an official race is near \(" \+ r \+ "\)";' -and $ir -match 'RigState\.StartPressed \? "not within 10 min of a START press"')
  Check 'W55 the launcher alone counts as stuck after 180 s (was 60)' ($ir -match 'public const int LauncherAloneSec = 180;' -and $ir -match '\(now - launcherAloneSince\)\.TotalSeconds > LauncherAloneSec')
  Check 'W55 share.cs Allowed refuses in a session (the garage too), with its word' ($sh -match 'drv = drv \|\| RigState\.SessionOn;' -and $sh -match 'if \(drv\) \{ why = "Driving: made after the session"; return false; \}')  Check 'the phone''s spot buttons send the deck''s key names (spot-save, spot-back; reset-save / reset-run are no deck keys)' ($app -match "\['ses', 'spot-save'" -and $app -match "\['ses', 'spot-back'" -and $app -notmatch 'reset-save|reset-run')
}
finally {
  if ($server) { try { Stop-Process -Id $server.Id -Force -ErrorAction SilentlyContinue } catch { } }
  Start-Sleep -Milliseconds 300
  Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
}
"$pass passed, $fail failed."
if ($fail -gt 0) { exit 1 }
