# cdp-lib.ps1 - the small headless-Chrome harness the page tests share (the same Cdp / Cdp-Open / Cdp-Eval / Cdp-Shot as cars-test.ps1),
# for pages that keep a live stream open (a --virtual-time-budget screenshot never finishes then). Dot-source it:
#   . (Join-Path $PSScriptRoot 'tools\cdp-lib.ps1');  Cdp-Open 'http://localhost:8299/app/index.html?intro=0' -Port 9391
# Chrome runs at BelowNormal priority with its own throw-away profile; Cdp-Close stops it and removes the profile.
$script:cdp = $null
$script:chromeExe = @("$env:ProgramFiles\Google\Chrome\Application\chrome.exe", "${env:ProgramFiles(x86)}\Google\Chrome\Application\chrome.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1

function Cdp($method, $params) {
  $c = $script:cdp; $c.id++
  $bytes = [Text.Encoding]::UTF8.GetBytes((@{ id = $c.id; method = $method; params = $params } | ConvertTo-Json -Depth 8 -Compress))
  $null = $c.ws.SendAsync([ArraySegment[byte]]$bytes, 'Text', $true, [Threading.CancellationToken]::None).Wait()
  while ($true) {
    $buf = New-Object byte[] 262144; $sb = New-Object Text.StringBuilder
    do { $seg = New-Object ArraySegment[byte] -ArgumentList @(, $buf); $r = $c.ws.ReceiveAsync($seg, [Threading.CancellationToken]::None); $null = $r.Wait(); [void]$sb.Append([Text.Encoding]::UTF8.GetString($buf, 0, $r.Result.Count)) } while (-not $r.Result.EndOfMessage)
    $o = $sb.ToString() | ConvertFrom-Json
    if ($o.method -eq 'Runtime.exceptionThrown') { $c.errors.Add([string]$o.params.exceptionDetails.exception.description) }
    if ($o.id -eq $c.id) { return $o }
  }
}
function Cdp-Open($url, $w = 1920, $h = 1080, $Port = 9391, [string[]]$Extra = @()) {
  if (-not $script:chromeExe) { throw 'Chrome not found' }
  # 2026-12-02: two tests on one DevTools port (two agents running shell-test at once) shared ONE page: the second Chrome could not
  # take the port, so its /json below listed the first test's page and both drove it (false FAILs, "Shell is not defined").
  # Wait (up to 10 min) until nobody answers on the port, then start; never attach to a Chrome this call did not start.
  $busyUntil = (Get-Date).AddMinutes(10); $said = $false
  while ($true) {
    $taken = $false; try { $null = Invoke-RestMethod "http://127.0.0.1:$Port/json/version" -TimeoutSec 2; $taken = $true } catch { }
    if (-not $taken) { break }
    if ((Get-Date) -ge $busyUntil) { throw "DevTools port $Port is still taken by another Chrome after 10 minutes (another test running, or a leftover headless Chrome)" }
    if (-not $said) { Write-Host "  waiting: DevTools port $Port is in use by another test's Chrome"; $said = $true }
    Start-Sleep -Seconds 3
  }
  $prof = Join-Path $env:TEMP ('cdp-lib-chrome-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
  $p = Start-Process -FilePath $script:chromeExe -ArgumentList (@('--headless=new', '--disable-gpu', '--no-first-run', "--user-data-dir=$prof", "--remote-debugging-port=$Port", "--window-size=$w,$h", '--hide-scrollbars') + $Extra + @('about:blank')) -PassThru -WindowStyle Hidden
  try { $p.PriorityClass = 'BelowNormal' } catch { }
  $page = $null
  for ($i = 0; $i -lt 50 -and -not $page; $i++) { Start-Sleep -Milliseconds 200; try { $arr = Invoke-RestMethod "http://127.0.0.1:$Port/json"; foreach ($x in $arr) { if ($x.type -eq 'page') { $page = $x; break } } } catch { } }
  if (-not $page) { throw 'headless Chrome did not start' }
  $ws = New-Object System.Net.WebSockets.ClientWebSocket
  $null = $ws.ConnectAsync([Uri]$page.webSocketDebuggerUrl, [Threading.CancellationToken]::None).Wait()
  $script:cdp = @{ ws = $ws; proc = $p; prof = $prof; id = 0; errors = New-Object System.Collections.Generic.List[string] }
  $null = Cdp 'Page.enable' @{}; $null = Cdp 'Runtime.enable' @{}
  $null = Cdp 'Emulation.setDeviceMetricsOverride' @{ width = $w; height = $h; deviceScaleFactor = 1; mobile = $false }
  $null = Cdp 'Page.navigate' @{ url = $url }
}
function Cdp-Eval($expr) { $r = Cdp 'Runtime.evaluate' @{ expression = $expr; awaitPromise = $true; returnByValue = $true }; if ($r.result.exceptionDetails) { return "js error: " + $r.result.exceptionDetails.exception.description }; return $r.result.result.value }
function Cdp-Json($expr) { return (Cdp-Eval "JSON.stringify($expr)") | ConvertFrom-Json }
function Cdp-Shot($path) { $s = Cdp 'Page.captureScreenshot' @{ format = 'png' }; [IO.File]::WriteAllBytes($path, [Convert]::FromBase64String($s.result.data)) }
function Cdp-Close() {
  $c = $script:cdp; if (-not $c) { return }; $script:cdp = $null
  try { $c.ws.Dispose() } catch { }
  try { $c.proc | Stop-Process -Force } catch { }
  Start-Sleep -Milliseconds 400
  Get-CimInstance Win32_Process -Filter "Name='chrome.exe'" | Where-Object { $_.CommandLine -like "*$($c.prof)*" } | ForEach-Object { try { Stop-Process -Id $_.ProcessId -Force } catch { } }
  Start-Sleep -Milliseconds 300; try { Remove-Item -LiteralPath $c.prof -Recurse -Force -ErrorAction SilentlyContinue } catch { }
}
function Wait-Until($js, $sec = 10) { for ($i = 0; $i -lt $sec * 4; $i++) { if ((Cdp-Eval $js) -eq $true) { return $true }; Start-Sleep -Milliseconds 250 }; return $false }
