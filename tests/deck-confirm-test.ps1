# deck-confirm-test.ps1 - SHUT DOWN / SLEEP / LOCK ask once (W0-1, D1; D3 2026-12-03: no time limit, a red YES beside a grey CANCEL, no
# sentences): the add-on's CONFIRM screen (deck-intro\plugin.html, class Confirm) in headless Chrome with a pretend Stream Deck app and a
# pretend irdash (tests\deck-harness.ps1, tests\deck-mock.js).
# OFFLINE: nothing reaches the running irdash, Stream Deck or Windows; every /api/do the add-on sends is only recorded.
#   1. SHUT DOWN opens RigConfirm: the question in the key's words (SHUT DOWN?), a red YES and a grey CANCEL of the same size side by
#      side, red EXIT at 7,3; row 3 is empty (a doubled opener press lands on nothing); opening only arms irdash, with X-Paddock: 1
#   2. no sentence anywhere on the screen, and nothing on YES changes while he aims (no count)
#   3. no time limit: 7 s of silence and the screen is still there, nothing sent but arms (it arms irdash again every 4 s, so a late YES
#      still works); then YES sends exactly one shutdown
#   4. a doubled YES is one shutdown; the screen says SHUTTING DOWN and goes back to your own keys by itself
#   5. CANCEL and EXIT send nothing and go back to your own keys
#   6. SLEEP opens the same screen asking SLEEP? and sends /api/do?c=sleep
#   7. a doubled SLEEP press (its own cell 5,3 300 ms later, then EXIT) does not close the screen; YES in the first second is ignored
#   8. irdash says kids: KIDS MODE ON (not SHUTTING DOWN), then your own keys
#   9. irdash refuses: NOT DONE, then the question again (armed again), and YES works
#  10. LOCK asks LOCK? and sends one /api/do?c=lock
#  11. a wake from sleep closes the question (a stray press after a wake must never land on YES)
# Pictures: tests\shots\rework\confirm-*.png
#   powershell -ExecutionPolicy Bypass -File tests\deck-confirm-test.ps1
$ErrorActionPreference = 'Continue'
$root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
. (Join-Path $root 'tests\deck-harness.ps1')
. (Join-Path $PSScriptRoot 'guard.ps1')
Assert-RigFree
try { [Diagnostics.Process]::GetCurrentProcess().PriorityClass = 'BelowNormal' } catch { }
$shots = Join-Path $root 'tests\shots\rework'; New-Item -ItemType Directory -Force $shots | Out-Null
$pass = 0; $fail = 0
function Check($what, $ok, $why) { if ($ok) { $script:pass++; "  ok    $what" } else { $script:fail++; "  FAIL  $what$(if ($why) { ' -> ' + $why })" } }
'CONFIRM screen test'

$fx = @{ '/guest' = @{}; '/overlays' = @{ onCount = 0; widgets = @(); presets = @() }; '/replay' = @{ ready = $false }; '/doctor' = @{}; '/showcase' = @{ seq = 0; play = $false; driving = $false }
  '/mydrive' = @{}; '/sound' = @{ ready = $false }; '/debrief/state' = @{ open = $false }; '/ac' = @{ connected = $false }
  '/api/rec/races' = @{ freeGb = 1; races = @() } }
$html = Join-Path $env:TEMP 'deck-confirm-test-harness.html'
$url = Build-DeckHarness (Join-Path $root 'deck-intro\plugin.html') $html
$h = [IO.File]::ReadAllText($html)
$h2 = $h.Replace("return realFetch(url, opt);", "return Promise.resolve(new Response('{}', { headers: { 'Content-Type': 'application/json' } }));")
Check 'the pretend Stream Deck app has the SHUT DOWN / SLEEP / LOCK keys and RigConfirm, and cannot reach the real irdash' ($h2.Contains("'k-shutdown'") -and $h2.Contains("'k-sleep', 'com.peter.rigintro.confirm', 5, 3") -and $h2.Contains('RigConfirm') -and -not $h2.Contains('return realFetch(url, opt);'))
[IO.File]::WriteAllText($html, $h2, (New-Object Text.UTF8Encoding($false)))

$b = Start-DeckBrowser 10321
try {
  $page = New-DeckPage $b $url -Hidden
  Start-Sleep -Milliseconds 600
  Start-DeckAddon $page $fx
  Start-Sleep -Seconds 3
  $null = Invoke-DeckJs $page "(() => { window.__apis = []; __sd.onApi = p => window.__apis.push(p); return 1; })()"
  function Apis { @(Invoke-DeckJs $page 'window.__apis') }
  function ClearApis { $null = Invoke-DeckJs $page 'window.__apis.length = 0' }
  function Sent($re) { @(Apis | Where-Object { $_ -match '^/api/do' -and $_ -match $re }).Count }
  function Cur { Invoke-DeckJs $page '__sd.cur' }
  function Open($which) { $null = Invoke-DeckJs $page "(async () => { await __sd.sleep(900); __sd.pressOpener('$which'); await __sd.sleep(1150); return 1; })()" }   # the screen ignores presses for its first second; an opener press within 0.8 s of a page change is ignored too (W3-4)
  function Hdr($re) { @(Invoke-DeckJs $page "__sd.fetchLog.filter(f => /$re/.test(f.u)).map(f => (f.h && f.h['X-Paddock']) || '')") }
  function Press($c, $r, $wait = 300) { $null = Invoke-DeckJs $page "(async () => { __sd.pressTile($c, $r); await __sd.sleep($wait); return 1; })()" }
  function Reg($c, $r) { Invoke-DeckJs $page "(() => { const r = Confirm.regions.find(x => $c >= x.c && $c < x.c + x.w && $r >= x.r && $r < x.r + x.h); return r ? { t: String(r.text), s: String(r.sub || ''), st: r.style, a: r.act, w: r.w, h: r.h, c: r.c, r: r.r } : null; })()" }
  function Sheet($name) { $null = Invoke-DeckJs $page "(() => { const s=Confirm; if(s.live) for(const pos of Object.keys(s.tiles)) if(s.looks[pos]) __sd.images[s.tiles[pos]]=s.encode(pos); return 1; })()"; Start-Sleep -Milliseconds 600; return Save-DeckSheet $page (Join-Path $shots "$name.png") }
  # every word on the screen now: the text and sub of each region (the EXIT key's word too)
  function Words { @(Invoke-DeckJs $page "Confirm.regions.map(r => [r.text, r.sub].filter(Boolean).join(' | '))") }
  function Arms { (Sent '^/api/do\?c=confirmarm&a=') }

  Assert-RigFree -Where '1. open'
  '1. SHUT DOWN opens the question'
  Check 'the SHUT DOWN opener key got its own picture (red SHUT DOWN)' ([bool](Invoke-DeckJs $page "__sd.images['k-shutdown']"))
  ClearApis; Open 'shutdown'
  Check 'it switches the deck to RigConfirm and all 32 keys get a picture' ((Cur) -eq 'RigConfirm' -and (Sheet 'confirm-shutdown-open') -eq 32)
  $q = Reg 0 0; $y = Reg 2 1; $n = Reg 5 2
  Check "the question is the key's words: '$($q.t)' across the top row, nothing under it" ($q.t -eq 'SHUT DOWN?' -and $q.s -eq '' -and $q.w -eq 8 -and $q.h -eq 1 -and -not $q.a)
  Check "a red YES, 3 x 2 keys at 1,1 ($($y.t), $($y.st), $($y.w) x $($y.h) at $($y.c),$($y.r))" ($y.t -eq 'YES' -and $y.st -eq 'stop' -and $y.a -eq 'yes' -and $y.w -eq 3 -and $y.h -eq 2 -and $y.c -eq 1 -and $y.r -eq 1) ($y | ConvertTo-Json -Compress)
  Check "a grey CANCEL beside it, the same size ($($n.t), $($n.st), $($n.w) x $($n.h) at $($n.c),$($n.r))" ($n.t -eq 'CANCEL' -and $n.st -eq 'grey' -and $n.a -eq 'cancel' -and $n.w -eq $y.w -and $n.h -eq $y.h -and $n.c -eq ($y.c + $y.w) -and $n.r -eq $y.r)
  Check 'EXIT at 7,3, grey (D5: red only for YES here)' ((Reg 7 3).a -eq 'exit' -and (Reg 7 3).st -eq 'grey' -and (Reg 7 3).t -eq 'EXIT')
  $row3 = @(0..6 | Where-Object { Reg $_ 3 })
  Check 'row 3 left of EXIT is empty: a doubled opener press (SHUT DOWN 3,3, SLEEP 5,3, LOCK 3,3) lands on nothing' ($row3.Count -eq 0) ($row3 -join ',')
  Check 'opening it only arms irdash: one /api/do?c=confirmarm&a=shutdown, with X-Paddock: 1' ((Sent '.') -eq 1 -and (Sent '^/api/do\?c=confirmarm&a=shutdown$') -eq 1 -and @(Hdr 'c=confirmarm' | Where-Object { $_ -ne '1' }).Count -eq 0) ((Apis) -join ', ')

  Assert-RigFree -Where '2. words'
  ''; '2. no sentence, nothing that counts'
  $w = Words
  $bad = @($w | Where-Object { $_ -cmatch '[a-z]' -or $_ -match '\.\s*$' -or (($_ -split '\|')[0].Trim() -split '\s+').Count -gt 2 })
  Check "every word on the screen is a key's word, upper case, at most two words a region ($($w -join ' / '))" ($bad.Count -eq 0 -and $w.Count -eq 4) ($bad -join ' / ')
  Check 'no "within 5 seconds", no number anywhere on the screen' (@($w | Where-Object { $_ -match '\d|SECOND|WITHIN|WAIT' }).Count -eq 0)
  $look0 = Invoke-DeckJs $page "Confirm.looks['2,1']"; Start-Sleep -Milliseconds 2200; $look1 = Invoke-DeckJs $page "Confirm.looks['2,1']"
  Check 'the YES key looks the same 2 s later (nothing changes on the key he aims at)' ($look0 -and $look0 -eq $look1)

  Assert-RigFree -Where '3. no time limit'
  ''; '3. no time limit'
  Start-Sleep -Seconds 5
  Check 'after 7 s of silence the question is still there' ((Cur) -eq 'RigConfirm' -and (Reg 2 1).a -eq 'yes')
  $snap = @(Apis); $arms = @($snap | Where-Object { $_ -match '^/api/do\?c=confirmarm&a=' }).Count   # one snapshot: an arm may land between two reads
  Check "nothing sent but arms, and irdash was armed again while it waited ($arms arms in 7 s; it takes YES only 5.5 s after an arm)" ((Sent 'c=shutdown') -eq 0 -and $arms -ge 2 -and $snap.Count -eq $arms) (($snap) -join ', ')
  $null = Sheet 'confirm-shutdown-waiting'

  Assert-RigFree -Where '4. YES'
  ''; '4. YES sends one shutdown, also when doubled'
  ClearApis
  $null = Invoke-DeckJs $page "(async () => { __sd.pressTile(3, 1); await __sd.sleep(60); __sd.pressTile(2, 2); await __sd.sleep(900); __sd.pressTile(1, 1); await __sd.sleep(400); return 1; })()"
  $ns = Sent '^/api/do\?c=shutdown$'
  Check "YES pressed three times (60 ms and 1 s apart): exactly one /api/do?c=shutdown (got $ns), nothing else" ($ns -eq 1 -and (Sent '.') -eq 1) ((Apis) -join ', ')
  Check 'the shutdown request carries X-Paddock: 1' (@(Hdr 'c=shutdown') -contains '1' -and @(Hdr 'c=shutdown' | Where-Object { $_ -ne '1' }).Count -eq 0)
  Check 'the screen says SHUTTING DOWN (no sentence under it) and has no YES any more' ((Reg 3 1).t -eq 'SHUTTING DOWN' -and (Reg 3 1).s -eq '' -and -not (Reg 3 1).a)
  $null = Sheet 'confirm-shutdown-sent'
  Start-Sleep -Milliseconds 2800
  Check 'it goes back to your own keys by itself afterwards' ((Cur) -eq 'main')

  Assert-RigFree -Where '5. CANCEL / EXIT'
  ''; '5. CANCEL and EXIT'
  ClearApis; Open 'shutdown'; Press 5 2 600
  Check 'CANCEL sends no shutdown and goes back to your own keys' ((Sent 'c=shutdown') -eq 0 -and (Cur) -eq 'main')
  ClearApis; Open 'shutdown'; Press 7 3 600
  Check 'EXIT sends no shutdown and goes back to your own keys' ((Sent 'c=shutdown') -eq 0 -and (Cur) -eq 'main')
  Start-Sleep -Seconds 5
  Check 'once closed it arms irdash no more (no arm in the 5 s after EXIT)' ((Sent 'confirmarm') -le 1) ((Apis) -join ', ')

  Assert-RigFree -Where '6. sleep'
  ''; '6. SLEEP'
  ClearApis; Open 'sleep'
  Check 'SLEEP opens the same screen asking SLEEP? with YES and CANCEL' ((Cur) -eq 'RigConfirm' -and (Reg 0 0).t -eq 'SLEEP?' -and (Reg 2 1).t -eq 'YES' -and (Reg 5 1).t -eq 'CANCEL')
  $null = Sheet 'confirm-sleep-open'
  Press 3 1 500
  Check 'YES sends exactly one /api/do?c=sleep (after its own arm)' ((Sent '^/api/do\?c=sleep$') -eq 1 -and (Sent '^/api/do\?c=confirmarm&a=sleep$') -eq 1 -and (Sent '.') -eq 2) ((Apis) -join ', ')
  Start-Sleep -Milliseconds 3800

  Assert-RigFree -Where '7. doubled opener'
  ''; '7. a doubled SLEEP press'
  ClearApis
  $null = Invoke-DeckJs $page "(async () => { __sd.pressOpener('sleep'); await __sd.sleep(300); __sd.pressTile(5, 3); await __sd.sleep(50); __sd.pressTile(7, 3); await __sd.sleep(100); __sd.pressTile(3, 1); await __sd.sleep(400); return 1; })()"
  Check 'the second press (its own cell 5,3, then EXIT, within 450 ms) does not close the screen' ((Cur) -eq 'RigConfirm') (Cur)
  Check 'a YES in the first second is ignored too (nothing sent but the arm)' ((Sent 'c=sleep$') -eq 0 -and -not (Invoke-DeckJs $page 'Confirm.sentAt')) "sent $((Apis) -join ', '); sentAt $(Invoke-DeckJs $page 'Confirm.sentAt'); answer $(Invoke-DeckJs $page 'Confirm.answer')"
  Start-Sleep -Milliseconds 700
  Press 3 1 500
  Check 'after that first second YES works as normal' ((Sent '^/api/do\?c=sleep$') -eq 1)
  Start-Sleep -Milliseconds 3800

  Assert-RigFree -Where '8. kids'
  ''; '8. irdash refuses: kids mode'
  $null = Invoke-DeckJs $page "(() => { __sd.apiReply = p => /c=(shutdown|sleep)$/.test(p) ? 'kids' : 'ok'; return 1; })()"
  ClearApis; Open 'shutdown'; Press 3 1 600
  Check 'the answer kids: KIDS MODE ON with the keys that unlock, not SHUTTING DOWN, no sentence' ((Reg 3 1).t -eq 'KIDS MODE ON' -and (Reg 3 1).s -eq 'KIDS THEN HOME')
  $null = Sheet 'confirm-kids'
  Start-Sleep -Milliseconds 3800
  Check '... and goes back to your own keys by itself' ((Cur) -eq 'main')

  Assert-RigFree -Where '9. refused'
  ''; '9. irdash refuses (not armed, no header ...): NOT DONE, then the question again'
  $null = Invoke-DeckJs $page "(() => { __sd.apiReply = p => /c=shutdown$/.test(p) ? 'Not done: the PC is turned off only from the CONFIRM screen (not-armed).' : 'ok'; return 1; })()"
  ClearApis; Open 'shutdown'; Press 3 1 600
  Check 'the screen says NOT DONE, one word pair, no sentence' ((Reg 3 1).t -eq 'NOT DONE' -and (Reg 3 1).s -eq '')
  $null = Sheet 'confirm-notdone'
  for ($i = 0; $i -lt 40 -and -not ((Reg 2 1).a -eq 'yes'); $i++) { Start-Sleep -Milliseconds 200 }   # NOT DONE shows 2.5 s, then the question again
  Check 'then it asks again (SHUT DOWN? with YES) and arms irdash again' ((Cur) -eq 'RigConfirm' -and (Reg 0 0).t -eq 'SHUT DOWN?' -and (Reg 2 1).a -eq 'yes' -and (Sent '^/api/do\?c=confirmarm&a=shutdown$') -ge 2) ("$((Apis) -join ', '); cur $(Cur); q $((Reg 0 0).t); y $((Reg 2 1).a); sentAt $(Invoke-DeckJs $page 'Confirm.sentAt'); answer $(Invoke-DeckJs $page 'Confirm.answer'); looping $(Invoke-DeckJs $page 'Confirm.looping')")
  $null = Invoke-DeckJs $page "(() => { __sd.apiReply = null; return 1; })()"
  Press 3 1 500
  Check 'YES then works (a second shutdown request, answered ok)' ((Sent '^/api/do\?c=shutdown$') -eq 2 -and (Reg 3 1).t -eq 'SHUTTING DOWN')
  Start-Sleep -Milliseconds 2800

  Assert-RigFree -Where '10. lock'
  ''; '10. LOCK asks first'
  ClearApis; Open 'lock'
  Check 'LOCK opens the same screen asking LOCK? with YES, CANCEL and EXIT' ((Cur) -eq 'RigConfirm' -and (Reg 0 0).t -eq 'LOCK?' -and (Reg 2 1).t -eq 'YES' -and (Reg 5 1).a -eq 'cancel' -and (Reg 7 3).t -eq 'EXIT') "$(Cur) / $((Reg 0 0).t)"
  Check 'opening it arms irdash for lock only (confirmarm a=lock), nothing locked yet' ((Sent '^/api/do\?c=confirmarm&a=lock$') -eq 1 -and (Sent 'c=lock$') -eq 0) ((Apis) -join ', ')
  $null = Sheet 'confirm-lock-open'
  Press 3 1 500
  Check 'YES sends exactly one /api/do?c=lock (everything else it sent is an arm)' ((Sent '^/api/do\?c=lock$') -eq 1 -and (Sent '.') -eq ((Arms) + 1)) ((Apis) -join ', ')
  Check 'the screen says LOCKING' ((Reg 0 0).t -eq 'LOCKING')
  Start-Sleep -Milliseconds 2800

  Assert-RigFree -Where '11. wake'
  ''; '11. a wake from sleep closes the question'
  ClearApis; Open 'shutdown'
  $null = Invoke-DeckJs $page "(async () => { __sd.wake(); await __sd.sleep(600); return 1; })()"
  Check 'the PC woke: the deck is back on your own keys, nothing sent but the arm' ((Cur) -eq 'main' -and (Sent 'c=shutdown$') -eq 0 -and (Invoke-DeckJs $page 'Confirm.isOpen') -eq $false) ((Apis) -join ', ')

  ''; '12. the source'
  $pl = [IO.File]::ReadAllText((Join-Path $root 'deck-intro\plugin.html'))
  Check 'plugin.html has no 5 s close, no count, no "within 5 seconds" (the old limit is gone)' ($pl -notmatch 'secondsLeft' -and $pl -notmatch 'later\(5200' -and $pl -notmatch 'within 5 seconds' -and $pl -match 'const CONFIRM_REARM_MS = 4000;')
}
finally { Stop-DeckBrowser $b }
"$pass passed, $fail failed"
if ($fail -gt 0) { exit 1 }
