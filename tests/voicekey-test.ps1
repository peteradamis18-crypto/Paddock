# voicekey-test.ps1 - offline (W14-B): PASTE KEY on RIG's VOICE row (dash\src\voicekey.cs; PLAN 1000x section 20, findings-pass-12 item 9).
# No real clipboard, no real key, never dash\voice.key: PADDOCK_TEST=1 makes the clipboard the seam (PADDOCK_VOICEKEY_CLIP, else
# voicekey_clip= in a throw-away ini) and every voice.key is written in a temp dir. A throw-away exe built from dash\src + tests\voicekey-main.cs.
#   1-4. (the harness) what looks like a key (sk- / AIza, no whitespace inside, 20 to 200 characters, trimmed); an sk- key, an AIza key,
#        a sentence, empty, the ini seam, an unknown argument, a phone press, voice=off; the file exactly the trimmed key (no BOM, no
#        newline); the voice core reads it at once; /api/do?c=voicekey and /api/settings on irdash's real Server (test port 8379, else
#        8389); the key in no log line and no answer
#   W19-A: the key is checked with one GET to the provider's models list on a pretend route (127.0.0.1:8298, else 8299): 200 keeps,
#        401 invalid_api_key / 400 API_KEY_INVALID say KEY WRONG, 429 BUSY, no route NO ANSWER; nothing kept unless 200
#   5. source: the wiring, the clipboard on a short STA thread only outside test mode, no log line built from the key, C# 5, no em
#      dash, dash/voice.key ignored by git, the guide's two lines
#   powershell -ExecutionPolicy Bypass -File tests\voicekey-test.ps1
. (Join-Path $PSScriptRoot 'guard.ps1')
Assert-RigFree
try { [Diagnostics.Process]::GetCurrentProcess().PriorityClass = 'BelowNormal' } catch { }
$env:PADDOCK_TEST = '1'; $env:PADDOCK_KEYMSG_OFF = '1'
$root = Split-Path -Parent $PSScriptRoot
$script:pass = 0; $script:fail = 0
function ok($what, $cond, $why = '') { if ($cond) { $script:pass++; "  ok    $what" } else { $script:fail++; "  FAIL  $what $why" } }
function Section($t) { Assert-RigFree -Where $t; $t }
$tmp = Join-Path $env:TEMP ('voicekey-test-' + [guid]::NewGuid().ToString('N').Substring(0, 8)); New-Item -ItemType Directory -Force $tmp | Out-Null
'PASTE KEY test (W14-B)'
function PortFree([int]$p) { try { $l = New-Object Net.Sockets.TcpListener([Net.IPAddress]::Loopback, $p); $l.Start(); $l.Stop(); return $true } catch { return $false } }
$real = Join-Path $root 'dash\voice.key'
$realBefore = if (Test-Path $real) { (Get-Item $real).LastWriteTimeUtc.Ticks } else { 0 }

try {
  Section '1-4. the harness (dash\src + tests\voicekey-main.cs)'
  $csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
  $b = Get-Content (Join-Path $root 'dash\build.ps1') -Raw
  $srcs = @([regex]::Matches($b, '"\$d\\src\\([A-Za-z0-9_]+\.cs)"') | ForEach-Object { Join-Path $root ('dash\src\' + $_.Groups[1].Value) })
  $srcs += @([regex]::Matches($b, '"\.\.\\src\\([A-Za-z0-9_]+\.cs)"') | ForEach-Object { Join-Path $root ('src\' + $_.Groups[1].Value) })
  ok 'dash\build.ps1 names voicekey.cs once' (($srcs -match '\\voicekey\.cs$').Count -eq 1)
  $srcs += (Join-Path $PSScriptRoot 'voicekey-main.cs')
  $exe = Join-Path $tmp 'voicekey.exe'
  $cout = & $csc /nologo /target:exe /optimize+ /platform:anycpu /main:IRDash.VoiceKeyMain "/out:$exe" /r:System.dll /r:System.Core.dll /r:System.Drawing.dll /r:System.Windows.Forms.dll /r:System.Management.dll /r:System.Web.Extensions.dll /r:System.IO.Compression.dll /r:System.Security.dll @srcs 2>&1 | Out-String
  ok "the harness ($($srcs.Count) files) compiles (C# 5)" (Test-Path $exe) ($cout -split "`n" | Select-String 'error' | Select-Object -First 5 | Out-String)
  if (Test-Path $exe) {
    $sp = 0
    for ($try = 0; $try -lt 3 -and -not $sp; $try++) {
      foreach ($p in 8379, 8389) { if (PortFree $p) { $sp = $p; break } }
      if (-not $sp) { '  waiting: ports 8379 and 8389 are taken, trying again in 2 minutes'; Start-Sleep -Seconds 120 }
    }
    ok "a free test port for irdash's Server ($sp)" ($sp -gt 0)
    # W19-A: the pretend models route for the paste's key check: 8298, else 8299 (another builder may hold both for a while)
    $bp = 0
    for ($try = 0; $try -lt 3 -and -not $bp; $try++) {
      foreach ($p in 8298, 8299) { if (PortFree $p) { $bp = $p; break } }
      if (-not $bp) { '  waiting: ports 8298 and 8299 are taken, trying again in 2 minutes'; Start-Sleep -Seconds 120 }
    }
    ok "a free port for the pretend models route ($bp)" ($bp -gt 0)
    if ($sp -and $bp) {
      $psi = New-Object Diagnostics.ProcessStartInfo $exe
      $psi.Arguments = "$sp `"$tmp`" $bp"
      $psi.UseShellExecute = $false; $psi.RedirectStandardOutput = $true; $psi.CreateNoWindow = $true
      $psi.EnvironmentVariables['PADDOCK_TEST'] = '1'; $psi.EnvironmentVariables['PADDOCK_KEYMSG_OFF'] = '1'
      $pr = [Diagnostics.Process]::Start($psi); try { $pr.PriorityClass = 'BelowNormal' } catch { }
      $out = $pr.StandardOutput.ReadToEnd(); $null = $pr.WaitForExit(120000)
      foreach ($l in ($out -split "`r?`n")) {
        if ($l -match '^\s+ok\s+(.*)$') { $script:pass++; "  ok    $($Matches[1])" }
        elseif ($l -match '^\s+FAIL\s+(.*)$') { $script:fail++; "  FAIL  $($Matches[1])" }
        elseif ($l -match '^Section') { $l }
      }
      ok 'the harness ran to the end' ($out -match 'result: \d+ ok') ($out.Substring([Math]::Max(0, $out.Length - 400)))
      ok 'the test output never shows a key' ($out -notmatch 'TESTONLY|sk-proj|AIzaSy')
      ok 'no voice.key left in the temp dir' (-not (Test-Path (Join-Path $tmp 'voice.key')))
    }
  }
  $realAfter = if (Test-Path $real) { (Get-Item $real).LastWriteTimeUtc.Ticks } else { 0 }
  ok 'the real dash\voice.key untouched' ($realAfter -eq $realBefore)

  Section '5. source'
  $k = [IO.File]::ReadAllText((Join-Path $root 'dash\src\voicekey.cs'))
  $ir = [IO.File]::ReadAllText((Join-Path $root 'dash\src\irdash.cs'))
  $rp = [IO.File]::ReadAllText((Join-Path $root 'dash\src\rigpage.cs'))
  $v = [IO.File]::ReadAllText((Join-Path $root 'dash\src\voice.cs'))
  ok 'irdash.cs: /api/do?c=voicekey goes to VoiceKey.Do (this PC only, a JSON answer, before the 0.7 s repeat guard)' ($ir -match 'if \(dc == "voicekey"\) \{ int kc; string kj = VoiceKey\.Do\(da, !asPhone, out kc\); Send\(s, kc, "application/json; charset=utf-8"' -and $ir.IndexOf('dc == "voicekey"') -lt $ir.IndexOf('if (!DeckDo.Allow(dc, da'))
  ok 'rigpage.cs: /api/settings carries voiceKeyFile from VoiceKey.HasFile' ($rp -match 'VoiceKey\.HasFile\(\)' -and $rp -match '"voiceKeyFile\\":"')
  ok 'the voice core reads voice.key beside the ini when voice_key is empty, on every call (no cache to refresh)' ($v -match 'Setting\("voice_key", ""\)' -and $v -match 'Path\.Combine\(Path\.GetDirectoryName\(Ini\) \?\? "", "voice\.key"\)' -and $k -match 'Voice\.IniPath \?\? RigPage\.IniPath \?\? YouTube\.IniFile')
  ok 'the clipboard: read once as text on a short STA thread; the seam only with PADDOCK_TEST=1, never the real clipboard there' ($k -match 'SetApartmentState\(ApartmentState\.STA\)' -and $k -match 'Clipboard\.GetText\(TextDataFormat\.UnicodeText\)' -and ([regex]::Matches($k, 'Clipboard\.GetText')).Count -eq 1 -and $k -match '(?s)if \(TestMode\)\s*\{[^}]*PADDOCK_VOICEKEY_CLIP[^}]*return Setting\("voicekey_clip"\);\s*\}' -and $k -match 'GetEnvironmentVariable\("PADDOCK_TEST"\) == "1"')
  ok 'the file: UTF-8 with no BOM, the trimmed key only' ($k -match 'File\.WriteAllText\(FilePath, key, new UTF8Encoding\(false\)\)')
  $keyLog = @([regex]::Matches($k, 'Log\.W\([^;]*') | Where-Object { $_.Value -match '\bkey\b\s*\+|\+\s*key\b|Clip\(\)|text' })
  ok 'no log line is built from the key or the clipboard' ($keyLog.Count -eq 0) ($keyLog -join ' | ')
  $cs5 = @('\$"', '\?\.', 'nameof\(', '\bout var\b', '\basync\b', '\bawait\b', '\)\s*=>')
  $bad = @($cs5 | Where-Object { $k -match $_ -or ([IO.File]::ReadAllText((Join-Path $PSScriptRoot 'voicekey-main.cs')) -match $_) })
  ok 'W19-A the key check: one GET to the models list (OpenAI Bearer, Gemini x-goog-api-key), the seam voicekey_url only in test mode (never the cloud there), kept only on 200' ($k -match 'public const string OpenAiModels = "https://api\.openai\.com/v1/models";' -and $k -match 'public const string GeminiModels = "https://generativelanguage\.googleapis\.com/v1beta/models";' -and $k -match '(?s)if \(TestMode\)\s*\{\s*string b = Setting\("voicekey_url"\)\.Trim\(\);\s*if \(b\.Length == 0\) return 0;' -and $k -match 'req\.Method = "GET";' -and $k -match '(?s)int st = Check\(key, out errCode\);.*?if \(st != 200 && !restricted\).*?return Answer\(false.*?File\.WriteAllText\(FilePath, key')
  ok 'W22-A a restricted key: a 403 whose code is not invalid_api_key / API_KEY_INVALID keeps the key and logs "kept; the models check was refused (code), the first TALK will say"; 401 and the invalid codes still refuse' ($k -match 'bool restricted = st == 403 && ec != "invalid_api_key" && ec != "api_key_invalid";' -and $k -match 'voicekey: kept; the models check was refused \(' -and $k -match 'if \(st != 200 && !restricted\)')
  ok 'C# 5 only in voicekey.cs and voicekey-main.cs' ($bad.Count -eq 0) ($bad -join ' ')
  $em = [string][char]0x2014
  $files = @('dash\src\voicekey.cs', 'tests\voicekey-main.cs', 'dash\www\app\pages\rig.js', 'dash\www\app\pages\rig.css')
  $withEm = @($files | Where-Object { ([IO.File]::ReadAllText((Join-Path $root $_), [Text.Encoding]::UTF8)).Contains($em) })
  $g = [IO.File]::ReadAllText((Join-Path $root 'docs\USER-GUIDE.md'), [Text.Encoding]::UTF8)
  $gs = [regex]::Match($g, '(?s)## TALK.*?(?=\r?\n## |\z)').Value
  if ($gs.Contains($em)) { $withEm += 'the guide''s TALK section' }
  ok 'no em dash (U+2014) in voicekey.cs, its harness, rig.js, rig.css or the guide''s TALK section' ($withEm.Count -eq 0) ($withEm -join ' ')
  Push-Location $root
  $ign = & git check-ignore dash/voice.key 2>$null
  Pop-Location
  ok 'git ignores dash/voice.key (a key is never committed)' ([string]$ign -match 'voice\.key')
  ok 'docs\USER-GUIDE.md TALK section: copy the key, press PASTE KEY, what NO KEY ON CLIPBOARD means' ($gs -match 'copy your OpenAI or Gemini key' -and $gs -match 'press PASTE KEY' -and $gs -match 'NO KEY ON CLIPBOARD')
} finally {
  Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
}
"voicekey-test: $($script:pass) ok, $($script:fail) FAIL"
if ($script:fail -gt 0) { exit 1 }
