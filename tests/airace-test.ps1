 . (Join-Path $PSScriptRoot 'guard.ps1')
Assert-RigFree
$pass = 0; $fail = 0
function Section([string]$name) { Assert-RigFree -Where $name; "Section $name" }
function Check([string]$name, [bool]$good) { if ($good) { $script:pass++; "  ok    $name" } else { $script:fail++; "  FAIL  $name" } }
$assemblyPath = Join-Path $PSScriptRoot '..\.build\ird\irdeck-cli.exe'
if (-not (Test-Path $assemblyPath)) { 'No irdeck build in .build\ird - building it with -NoDeploy.'; $null = & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot '..\build-irdeck.ps1') -NoDeploy 2>&1; if (-not (Test-Path $assemblyPath)) { throw 'irdeck -NoDeploy build failed.' } }
$assembly = [Reflection.Assembly]::LoadFrom($assemblyPath)
$program = $assembly.GetType('IRDeck.Program', $true)
function Prod([string]$name, [object[]]$invokeArgs) { $method = $program.GetMethod($name, [Reflection.BindingFlags]'NonPublic,Static'); return $method.Invoke($null, $invokeArgs) }

Section '1. fixture dumps identify only the wizard subtree'
$base = Join-Path $PSScriptRoot 'fixtures\ai-newrace-elements-090429'   # the 2026-11 wizard dumps live with the test (docs\research is ignored, so a fresh worktree had none: B1)
$main = Get-Content ($base + '.txt')
$car = Get-Content ($base + '-car.txt')
$track = Get-Content ($base + '-track.txt')
$ai = Get-Content ($base + '-ai.txt')
Check 'main dump contains wizard id plus sidebar endpoints' (Prod 'AiFixtureWizard' @($main -join "`n"))
Check 'car dump has wizard structure' (Prod 'AiFixtureWizard' @($car -join "`n"))
Check 'track dump has wizard structure' (Prod 'AiFixtureWizard' @($track -join "`n"))
Check 'AI dump has wizard structure' (Prod 'AiFixtureWizard' @($ai -join "`n"))
$continueTrack = New-Object object[] 2; $continueTrack[0] = $track -join "`n"; $continueTrack[1] = $true
$continueAi = New-Object object[] 2; $continueAi[0] = $ai -join "`n"; $continueAi[1] = $true
$continueOutside = New-Object object[] 2; $continueOutside[0] = $main -join "`n"; $continueOutside[1] = $false
Check 'Continue exists inside modal fixtures' ((Prod 'AiFixtureContinue' $continueTrack) -and (Prod 'AiFixtureContinue' $continueAi))
Check 'Continue is rejected outside modal' (-not (Prod 'AiFixtureContinue' $continueOutside))

Section '2. modal matching ignores background cards'
Check 'background element cannot match a modal element' (-not (Prod 'AiCandidateMatches' @('background','modal','DataItem','Hyperlink','Race Sessions','Race Sessions')))
Check 'wizard element in modal matches' (Prod 'AiCandidateMatches' @('modal','modal','Hyperlink','Hyperlink','Race Sessions','Race Sessions'))
Check 'modal lookup requires wizard list and both sidebar endpoints' (Prod 'AiFixtureWizard' @($main -join "`n"))

Section '3. New Race allowlist is start-only and Continue is start-only'
$script:dummy = $false
Check 'New Race blocked by default' (-not (Prod 'AiPressAllowed' @('','New Race')))
Check 'Continue blocked by default' (-not (Prod 'AiPressAllowed' @('','Continue')))
$field = $program.GetField('aiAllowNew', [Reflection.BindingFlags]'NonPublic,Static'); $field.SetValue($null,$true)
Check 'New Race enabled on start path' (Prod 'AiPressAllowed' @('','New Race'))
$field.SetValue($null,$false)
$field = $program.GetField('aiAllowContinue', [Reflection.BindingFlags]'NonPublic,Static'); $field.SetValue($null,$true)
Check 'Continue enabled on start path' (Prod 'AiPressAllowed' @('','Continue'))
$field.SetValue($null,$false)
$layoutField = $program.GetField('aiLayoutName', [Reflection.BindingFlags]'NonPublic,Static'); $layoutField.SetValue($null,'Full Course')
$layoutFlag = $program.GetField('aiAllowLayout', [Reflection.BindingFlags]'NonPublic,Static'); $layoutFlag.SetValue($null,$true)
Check 'chosen layout enabled only for exact requested layout' (Prod 'AiPressAllowed' @('','Full Course'))
Check 'other layout remains blocked' (-not (Prod 'AiPressAllowed' @('','Grand Prix')))
$layoutFlag.SetValue($null,$false); $layoutField.SetValue($null,'')
Check 'New Race remains blocked after start path' (-not (Prod 'AiPressAllowed' @('','New Race')))

Section '4. mismatch statuses are exact deck reasons'
Check 'missing car reason' ((Prod 'AiMismatch' @($false,$true)) -eq 'CAR NOT FOUND')
Check 'missing track reason' ((Prod 'AiMismatch' @($true,$false)) -eq 'TRACK NOT FOUND')
Check 'both found has no mismatch' ((Prod 'AiMismatch' @($true,$true)) -eq '')

Section '5. command path and compatibility alias'
$source = Get-Content (Join-Path $PSScriptRoot '..\src\irdeck.cs') -Raw
$drive = Get-Content (Join-Path $PSScriptRoot '..\src\testdrive.cs') -Raw
Check 'airace start reaches race starter' ($drive.Contains('try { return CmdAiraceStart(dry); } finally { aiRehearse = false;'))
Check 'a rehearsal is never a START for guard.ps1' ($drive.Contains('if (!dry && !rehearse) MarkStart("airace start");'))
Check 'startlast ai remains an alias' ($source.Contains('CmdAiRace(new string[] { "start" })'))
Check 'chooser permits New Race only when start toggles its allow flag' ($drive.Contains('aiAllowNew = true; bool opened = AiPress(fresh); aiAllowNew = false;'))

Section '7. the Summary, the chooser forms and the Errors banner (live dumps of 2026-12-04)'
$fx = Join-Path $PSScriptRoot 'fixtures'
$sum = [string](Get-Content (Join-Path $fx 'ai-summary-20261204.txt') -Raw)
$cho = [string](Get-Content (Join-Path $fx 'ai-chooser-20261204.txt') -Raw)
$err = [string](Get-Content (Join-Path $fx 'ai-wizard-errors-20261204.txt') -Raw)
Check 'Summary dump shows Toyota GR86 at Road America' (Prod 'AiFixtureSummary' @($sum, 'Toyota GR86', 'Road America'))
Check 'Summary dump matches the car by make and model word' (Prod 'AiFixtureSummary' @($sum, 'Toyota Gazoo GR86', 'Road America'))
Check 'Summary dump does not show Lime Rock' (-not (Prod 'AiFixtureSummary' @($sum, 'Toyota GR86', 'Lime Rock Park')))
Check 'Summary dump does not show another car' (-not (Prod 'AiFixtureSummary' @($sum, 'BMW M4 GT3 EVO', 'Road America')))
Check 'the wizard dump is not a Summary' (-not (Prod 'AiFixtureSummary' @($err, 'Toyota GR86', 'Road America')))
Check 'chooser dump (Last Settings, New Race, Close) is the chooser' (Prod 'AiFixtureChooser' @($cho))
Check 'chooser with New Race and Back only is the chooser' (Prod 'AiFixtureChooser' @("Hyperlink|New Race||1285,238 250x49`nHyperlink|Back|default-close-modal-btn-1|1431,319 102x38"))
Check 'the Summary is not the chooser' (-not (Prod 'AiFixtureChooser' @($sum)))
Check 'Errors banner read from the wizard dump' ((Prod 'AiFixtureErrors' @($err)) -like 'Select a car.*')
Check 'no Errors banner in a dump without one' ((Prod 'AiFixtureErrors' @("Text|Summary||`nHyperlink|Race||")) -eq '')
Check 'chooser valid without Last Settings' (Prod 'AiChooserValid' @($false, $true, $true))
Check 'chooser invalid without New Race' (-not (Prod 'AiChooserValid' @($true, $false, $true)))
Check 'chooser invalid without Close or Back' (-not (Prod 'AiChooserValid' @($true, $true, $false)))

Section '8. W8-D: START goes on from the practice car to the race car (airace chain --fake, no sim)'
$env:PADDOCK_TEST = '1'; $env:PADDOCK_KEYMSG_OFF = '1'
function Chain { $o = & $assemblyPath airace chain --fake @args 2>&1 | ForEach-Object { "$_" }; [pscustomobject]@{ rc = $LASTEXITCODE; out = ($o -join "`n") } }
$r = Chain '1:practice,2:qualify,3:race' 1 0
Check 'practice, qualify, race from practice: 2 skips (TO THE RACE 1/2, 2/2), then the race car' ($r.rc -eq 0 -and $r.out -match '2 skips, then the race car' -and $r.out -match 'phase skipping, says To the race' -and $r.out -match 'TO THE RACE 1/2' -and $r.out -match 'TO THE RACE 2/2' -and $r.out -notmatch 'TO THE RACE 3/' -and $r.out -match 'phase joining, then done in the race car')
$r = Chain '1:practice,2:qualify,3:race' 1 1
Check 'PRACTICE FIRST on (practice=1): no chain, START stays in practice (phase done there)' ($r.rc -eq 0 -and $r.out -match 'PRACTICE FIRST: stays in practice' -and $r.out -match 'phase done in this car' -and $r.out -notmatch 'TO THE RACE')
$r = Chain '1:practice,2:qualify,3:race' 2 0
Check 'from qualifying: 1 skip (TO THE RACE 1/1)' ($r.out -match '1 skip, then the race car' -and $r.out -match 'TO THE RACE 1/1')
$r = Chain '1:practice,2:qualify,3:race' 1 0 1
Check 'the sim left after the first skip (GET OUT / QUIT mid-way): done, no word' ($r.out -match 'TO THE RACE 1/2' -and $r.out -match 'the event ended before the race - phase done, no word' -and $r.out -notmatch '2/2')
$src = Get-Content (Join-Path $PSScriptRoot '..\src\testdrive.cs') -Raw
$ird = Get-Content (Join-Path $PSScriptRoot '..\src\irdeck.cs') -Raw
$km = Get-Content (Join-Path $PSScriptRoot '..\src\keymsg.cs') -Raw
$mdc = Get-Content (Join-Path $PSScriptRoot '..\src\mydrive.cs') -Raw
Check 'START chains only after the practice car (after CmdGo and IsOnTrack), PRACTICE FIRST first' ($src -match '(?s)WaitFor\(delegate \{ return OnTrack\(\); \}, 120000.*?if \(MdPracticeFirst\(\)\) \{ MdPhase\("done", ""\);.*?return AiToTheRace\(\);')
Check 'the chain is the RACE key''s body under its lock, with the skip words, no beep' ($src -match 'MdPhase\("skipping", "To the race"\); Say\("wait", "To the race", 20000\);' -and $src -match 'WithNamedLock\("Local\\\\irdeck-racenow", "racenow", delegate \{ return CmdRaceNowBody\(hops\); \}\)' -and $src -match 'NoBeep = true' -and $km -match 'if \(NoBeep && kind == "no"\) kind = "wait";')
Check 'done only in the race car; a stopped skip leaves him in practice with failed "In practice, not at the race" (amber)' ($src -match '(?s)MdPhase\("done", ""\);\s*Log\("airace start: in the race car"\);' -and $src -match 'MdPhase\("failed", "In " \+ where \+ ", not at the race"\)' -and $km -match 'airace start: in the race car", "ok", "In the car"' -and $km -match 'not at the race", "wait", "In \$1, not at the race"')
Check 'the RACE key''s own press is unchanged (CmdRaceNow calls the body with no chain: Skipping to the race)' ($ird -match 'static int CmdRaceNowBody\(\) \{ return CmdRaceNowBody\(0\); \}' -and $ird -match 'return WithNamedLock\("Local\\\\irdeck-racenow", "racenow", delegate \{ return CmdRaceNowBody\(\); \}\);' -and $ird -match 'else if \(hop == 1\) Say\("wait", "Skipping to the race"\);')
Check 'PRACTICE FIRST lives in mydrive\state.ini as practice=1 (off when missing), flipped by mydrive practice' ($mdc -match 'static bool MdPracticeFirst\(\) \{ return Sv\(MdState\(\), "practice", "0"\) == "1"; \}' -and $mdc -match 'case "practice":')

$dmd = Get-Content (Join-Path $PSScriptRoot '..\dash\src\mydrive.cs') -Raw
Check 'irdash /mydrive carries run {phase, msg, at (ms)} whoever started it, practice and damageSeen (all optional for the pages)' ($dmd -match 'if \(pt > 0\) sb\.Append\(",\\"run\\":\{\\"phase\\":"\)' -and $dmd -match '\(pt - 621355968000000000L\) / TimeSpan\.TicksPerMillisecond' -and $dmd -match '",\\"practice\\":"\)\.Append\(Sv\(st, "practice"\) == "1"' -and $dmd -match '",\\"damageSeen\\":"\)')
Check 'irdash takes mdpractice (a flip through irdeck mydrive practice), not a guarded command' ($dmd -match '"mddrive", "mdpractice" \}' -and $dmd -match 'case "mdpractice":[^\r\n]*\r?\n\s*fast\.Add\("mydrive practice", "practice"\); return true;' -and (Get-Content (Join-Path $PSScriptRoot '..\dash\src\rigstate.cs') -Raw) -notmatch '"mdpractice"')

Section '9. W8-D item 3: the damage switch on fixtures'
$wiz = [string](Get-Content (Join-Path $fx 'ai-newrace-elements-090429.txt') -Raw)
$r = Prod 'TdFixtureDamage' @("Text|Disable Car Damage||900,500,150,21`nGroup||toggle-switch-abc|1070,502,37,19")
Check "the October form: found by its toggle-switch id ($r)" ($r -eq 'id 1070,502')
# the real 2026-11 wizard dump with the ids taken away and one label renamed: the switch beside the label that names damage
$relabel = $wiz.Replace('toggle-switch', 'tg').Replace('Enable Heat Racing', 'Disable Car Damage')
$r = Prod 'TdFixtureDamage' @($relabel)
Check "no toggle-switch id (the live 'not found'): found beside its label, the nearest switch on that row ($r)" ($r -eq "label 'Disable Car Damage' 1692,345")
$r = Prod 'TdFixtureDamage' @("Text|Car Damage||900,500,100,21`nCheckBox|Disable Car Damage|cb1|1100,502,40,20")
Check "a switch named for damage (a CheckBox) is the switch ($r)" ($r -eq 'name 1100,502')
$r = Prod 'TdFixtureDamage' @("Text|Disable Car Damage||900,500,150,21`nGroup||tg1|1070,600,37,19`nGroup||tg2|2000,502,37,19")
Check "a switch on another row, or far away, is not taken ($r)" ($r -like 'none:*')
$r = Prod 'TdFixtureDamage' @($wiz.Replace('toggle-switch', 'tg'))
Check "nothing names damage: none, and the candidates line lists each switch with its label for the log ($($r.Substring(0, [Math]::Min(90, $r.Length))))" ($r -like 'none:*' -and $r -match "Group \[1692,345 36x19\] beside 'Enable Heat Racing'" -and $r -match "beside 'Practice'" -and $r -match '\(\d+ elements\)')
$r = Prod 'TdFixtureDamage' @("Text|Disable Car Damage||900,500,150,21`nText|Search||10,10,50,20")
Check "a damage label with no switch beside it: none, and the label is a candidate ($r)" ($r -like "none:*Text 'Disable Car Damage'*")
$blk = [regex]::Match($src, '(?s)// 3\. damage off / on.*?// 4\. track and layout').Value
Check 'unread or not taken: DAMAGE ? once on the key line, damageSeen=?, and damage= (his choice) is never written by tdsetup' ($blk.Length -gt 0 -and $blk -notmatch 'st\["damage"\]' -and $blk -match 'TdDamageUnread\(noDamage\)' -and $blk -match 'else TdDamageUnread\(wantDisabled\)' -and $src -match 'Say\("wait", "DAMAGE \?", 15000\)' -and $src -match 'st\["damageSeen"\] = seen')
Check 'the candidates go to the log once, in one line, only when nothing was found' ($blk -match 'if \(sw == null\) Log\("tdsetup: damage switch candidates: " \+ TdDamageCandidates\(rows\)\);' -and ([regex]::Matches($blk, 'TdDamageCandidates')).Count -eq 1)
Check 'a new DAMAGE choice clears the question mark (not tried on iRacing''s switch yet)' ($mdc -match 'st\["damageSeen"\] = "";')

Section '6. live UI (lead only)'
'  live: lead runs airace start with Assert-RigFree -NeedAway; this test performs no clicks'
"SUMMARY: $pass ok, $fail FAIL"
if ($fail) { exit 1 }
