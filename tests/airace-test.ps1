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
Check 'practice, qualify, race from practice: 2 skips (SKIPPING 1/2, 2/2), then the race car' ($r.rc -eq 0 -and $r.out -match '2 skips, then the race car' -and $r.out -match 'phase skipping, says Skipping' -and $r.out -match 'SKIPPING 1/2' -and $r.out -match 'SKIPPING 2/2' -and $r.out -notmatch 'SKIPPING 3/' -and $r.out -match 'phase joining, then done in the race car')
$r = Chain '1:practice,2:qualify,3:race' 1 1
Check 'PRACTICE FIRST on (practice=1): no chain, START stays in practice (phase done there)' ($r.rc -eq 0 -and $r.out -match 'PRACTICE FIRST: stays in practice' -and $r.out -match 'phase done in this car' -and $r.out -notmatch 'TO THE RACE')
$r = Chain '1:practice,2:qualify,3:race' 2 0
Check 'from qualifying: 1 skip (SKIPPING 1/1)' ($r.out -match '1 skip, then the race car' -and $r.out -match 'SKIPPING 1/1')
$r = Chain '1:practice,2:qualify,3:race' 1 0 1
Check 'the sim left after the first skip (GET OUT / QUIT mid-way): done, no word' ($r.out -match 'SKIPPING 1/2' -and $r.out -match 'the event ended before the race - phase done, no word' -and $r.out -notmatch '2/2')
$src = Get-Content (Join-Path $PSScriptRoot '..\src\testdrive.cs') -Raw
$ird = Get-Content (Join-Path $PSScriptRoot '..\src\irdeck.cs') -Raw
$km = Get-Content (Join-Path $PSScriptRoot '..\src\keymsg.cs') -Raw
$mdc = Get-Content (Join-Path $PSScriptRoot '..\src\mydrive.cs') -Raw
Check 'START chains only after the practice car (after CmdGo and IsOnTrack), PRACTICE FIRST first' ($src -match '(?s)WaitFor\(delegate \{ return OnTrack\(\); \}, 120000.*?if \(MdPracticeFirst\(\)\) \{ AiDone\(combo\);.*?return AiToTheRace\(combo\);')
Check 'the chain is the RACE key''s body under its lock, with the skip words, no beep' ($src -match 'MdPhase\("skipping", "Skipping"\); Say\("wait", "SKIPPING", 20000\);' -and $src -match 'WithNamedLock\("Local\\\\irdeck-racenow", "racenow", delegate \{ return CmdRaceNowBody\(hops\); \}\)' -and $src -match 'NoBeep = true' -and $km -match 'if \(NoBeep && kind == "no"\) kind = "wait";')
Check 'done only in the race car; a stopped skip leaves him in practice with failed "In practice, not at the race" (amber)' ($src -match '(?s)AiDone\(combo\);\s*Log\("airace start: in the race car"\);' -and $src -match 'MdPhase\("failed", "In " \+ where \+ ", not at the race"\)' -and $km -match 'airace start: in the race car", "ok", "IN THE CAR"' -and $km -match 'not at the race", "wait", "IN \$1 .{1,3} NOT AT RACE"')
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
Check 'unread or not taken: DAMAGE · NOT READ once on the key line, damageSeen=?, and damage= (his choice) is never written by tdsetup' ($blk.Length -gt 0 -and $blk -notmatch 'st\["damage"\]' -and $blk -match 'TdDamageUnread\(noDamage\)' -and $blk -match 'else TdDamageUnread\(wantDisabled\)' -and $src -match 'Say\("wait", "DAMAGE \\u00B7 NOT READ", 15000\)' -and $src -match 'st\["damageSeen"\] = seen')
Check 'the candidates go to the log once, in one line, only when nothing was found' ($blk -match 'if \(sw == null\) Log\("tdsetup: damage switch candidates: " \+ TdDamageCandidates\(rows\)\);' -and ([regex]::Matches($blk, 'TdDamageCandidates')).Count -eq 1)
Check 'a new DAMAGE choice clears the question mark (not tried on iRacing''s switch yet)' ($mdc -match 'st\["damageSeen"\] = "";')

Section '10. W8-E: AGAIN after a quit (airace record --fake, airace again --dry, no sim, no clicks)'
$env:PADDOCK_TEST = '1'; $env:PADDOCK_KEYMSG_OFF = '1'
$stIni = Join-Path (Split-Path -Parent $assemblyPath) 'mydrive\state.ini'     # the test build's own mydrive (Root = .build\ird), never the live one
function Ird { $o = & $assemblyPath @args 2>&1 | ForEach-Object { "$_" }; [pscustomobject]@{ rc = $LASTEXITCODE; out = ($o -join "`n") } }
function StIni { $h = @{}; if (Test-Path $stIni) { foreach ($l in [IO.File]::ReadAllLines($stIni)) { $e = $l.IndexOf('='); if ($e -gt 0) { $h[$l.Substring(0, $e)] = $l.Substring($e + 1) } } }; $h }
function NoRecord { if (Test-Path $stIni) { [IO.File]::WriteAllLines($stIni, @([IO.File]::ReadAllLines($stIni) | Where-Object { $_ -notmatch '^lastAi' })) } }
NoRecord
$r = Ird airace again --dry
Check "no record: AGAIN refuses with one plain line, nothing done (rc $($r.rc))" ($r.rc -eq 3 -and $r.out -match 'airace again: no AI race finished yet - nothing to repeat')
$r = Ird airace record --fake rehearse --car 'Toyota GR86' --track 'Lime Rock Park'; $s = StIni
Check 'a rehearsal (--rehearse) writes no record' ($r.rc -eq 0 -and -not $s.ContainsKey('lastAiCar') -and -not $s.ContainsKey('lastAiAt'))
$r = Ird airace record --fake failed --car 'Toyota GR86' --track 'Lime Rock Park'; $s = StIni
Check "a failure writes no record; its phase is failed with the Summary words (the deck's SUMMARY): $($s['msg'])" ($r.rc -eq 0 -and $s['phase'] -eq 'failed' -and $s['msg'] -match 'Summary' -and -not $s.ContainsKey('lastAiCar'))
$before = [DateTime]::UtcNow.Ticks
$r = Ird airace record --fake done --car 'Toyota GR86' --track 'Lime Rock Park' --layout 'Full Course'; $s = StIni
Check 'done (in the race car): lastAiCar, lastAiTrack, lastAiLayout, lastAiAt written, the same time as phaseAt, phase done' ($r.rc -eq 0 -and $s['phase'] -eq 'done' -and $s['lastAiCar'] -eq 'Toyota GR86' -and $s['lastAiTrack'] -eq 'Lime Rock Park' -and $s['lastAiLayout'] -eq 'Full Course' -and [long]$s['lastAiAt'] -ge $before -and $s['lastAiAt'] -eq $s['phaseAt'] -and $r.out -match 'AGAIN remembers Toyota GR86 at Lime Rock Park / Full Course')
$at1 = $s['lastAiAt']
$r = Ird airace record --fake failed --car 'Toyota GR86' --track 'Lime Rock Park'; $s = StIni
Check 'a later failure leaves the record as it was (HOME sees the failure is newer and shows START''s way)' ($s['lastAiAt'] -eq $at1 -and $s['phase'] -eq 'failed' -and [long]$s['phaseAt'] -gt [long]$at1)
NoRecord
$r = Ird airace record --fake practice --car 'BMW M2 CS Racing' --track 'Road America'; $s = StIni
Check 'done in practice with PRACTICE FIRST on: recorded too' ($s['lastAiCar'] -eq 'BMW M2 CS Racing' -and $s['lastAiTrack'] -eq 'Road America' -and $s['lastAiLayout'] -eq '')
$r = Ird airace record --fake done --car 'Toyota GR86' --track 'Lime Rock Park'
$r = Ird airace again --dry
Check "again --dry says the plan and touches nothing (rc $($r.rc))" ($r.rc -eq 0 -and $r.out -match 'airace again --dry: Toyota GR86 at Lime Rock Park' -and $r.out -match 'says Again · Lime Rock' -and $r.out -match 'Single Race, Last Settings, the Summary must name Toyota GR86 and Lime Rock Park, Race, then to the race car \(no wizard, no AI level\)')
$r = Ird airace again --rehearse
Check 'again has no rehearsal form (START --rehearse checks the same Summary)' ($r.rc -eq 1)
NoRecord
Check 'the key line: Again · Lime Rock (the trailing filler word goes); Road America stays' ((Prod 'AiTrackShort' @('Lime Rock Park')) -eq 'Lime Rock' -and (Prod 'AiTrackShort' @('Road America')) -eq 'Road America' -and (Prod 'AiTrackShort' @('Sebring International Raceway')) -eq 'Sebring')
# the fixtures: the chooser AGAIN takes Last Settings from, and the Summary it checks against the record
Check 'the chooser fixture offers Last Settings (what AGAIN presses)' ((Prod 'AiFixtureChooser' @($cho)) -and $cho -match 'Hyperlink\|Last Settings\|')
Check 'a record of the race the Summary shows (GR86, Road America): AGAIN presses its Race' (Prod 'AiFixtureSummary' @($sum, 'Toyota GR86', 'Road America'))
Check 'a record of another race (GR86, Lime Rock): the Summary does not name it, AGAIN stops' (-not (Prod 'AiFixtureSummary' @($sum, 'Toyota GR86', 'Lime Rock Park')))
$w = Prod 'AiStopWords' @('UI CHANGED', 'the Summary shows another race (Toyota GR86 at Road America), not Toyota GR86 at Lime Rock Park')
$w2 = Prod 'AiStopWords' @('UI CHANGED', 'Summary did not show the chosen car and track')
Check "the stop words name the Summary (the deck and HOME read SUMMARY): $w" ($w -match 'Summary' -and $w2 -match 'Summary')
$src = Get-Content (Join-Path $PSScriptRoot '..\src\testdrive.cs') -Raw
$again = [regex]::Match($src, '(?s)static int CmdAiraceAgain\(bool dry\).*?\r?\n        \}').Value
Check 'AGAIN: session refused first, then the record, the app opened like START, AiFinish''s rescue at once, then START''s way to the race car' ($again.Length -gt 0 -and $again -match '(?s)SessionActive\(\).*?AiLastRecord\(\).*?if \(dry\) return 0;.*?MarkStart\("airace again"\).*?Say\("wait", words\); MdPhase\("setup"' -and $again -match 'CmdRigOn\(new string\[0\]\)' -and $again -match 'AiFinish\(window, combo, true\)' -and $again -match 'return AiLaunchToCar\(window, combo\);')
Check 'AGAIN never runs the wizard, New Race or the AI level' ($again -notmatch 'AiApplyLevel|aiAllowNew = true|New Race"|wizard-sidebar')
Check 'AiFinish''s one new argument starts the quiet timer eight seconds in the past' ($src -match 'quietSince = rescueNow \? DateTime\.UtcNow\.AddSeconds\(-8\) : DateTime\.UtcNow;' -and $src -match 'static int AiFinish\(AutomationElement window, MdCombo combo\) \{ return AiFinish\(window, combo, false\); \}')
$stop = [regex]::Match($src, '(?s)static int AiStop\(.*?\r?\n        \}').Value
Check 'the record is written only by AiDone (never by AiStop), and AiDone writes nothing for a rehearsal' ($stop -notmatch 'lastAi|AiDone' -and $src -match '(?s)static void AiDone\(MdCombo combo\)\s*\{\s*if \(aiRehearse\) return;' -and ([regex]::Matches($src, 'MdAiDone\(')).Count -eq 1)
$dmd = Get-Content (Join-Path $PSScriptRoot '..\dash\src\mydrive.cs') -Raw
Check 'irdash /mydrive: the optional ai {car, track, layout, at ms} only when recorded; last carries at (ms)' ($dmd -match 'if \(aiAt > 0 && Sv\(st, "lastAiCar"\)\.Length > 0 && Sv\(st, "lastAiTrack"\)\.Length > 0\)' -and $dmd -match '",\\"ai\\":\{\\"car\\":"' -and $dmd -match '\(aiAt - 621355968000000000L\) / TimeSpan\.TicksPerMillisecond' -and $dmd -match '\(la - 621355968000000000L\) / TimeSpan\.TicksPerMillisecond')
$rgs = Get-Content (Join-Path $PSScriptRoot '..\dash\src\rigstate.cs') -Raw
$ail = Get-Content (Join-Path $PSScriptRoot '..\dash\src\ailevel.cs') -Raw
Check 'irdash: /api/do airace again runs irdeck --key ai-race airace again, waits for the session to end like ailevel start, nothing else of airace' ($ail -match 'return c == "ailevel" \|\| c == "airace";' -and $ail -match 'if \(c == "airace"\) return a == "again" && Start\(AgainArgs, "Again"\);' -and $ail -match 'AgainArgs = "--key ai-race airace again"' -and $rgs -match 'if \(c == "airace"\) return \(a \?\? ""\)\.Trim\(\)\.ToLowerInvariant\(\) == "again";')
$dg = $assembly.GetType('IRDeck.DeckGuard', $true).GetMethod('KidsBlocks', [Reflection.BindingFlags]'Public,NonPublic,Static')
Check 'kids mode blocks airace again like ailevel start (and not other airace words)' ($dg.Invoke($null, @('airace', 'again')) -and $dg.Invoke($null, @('ailevel', 'start')) -and -not $dg.Invoke($null, @('airace', 'start')))

Section '11. W9-A: never press into a paused app, no stale stop word, no silent chain end (airace clock / record / chain --fake, no sim, no clicks)'
$env:PADDOCK_TEST = '1'; $env:PADDOCK_KEYMSG_OFF = '1'
function Clock { $o = & $assemblyPath airace clock @args 2>&1 | ForEach-Object { "$_" }; [pscustomobject]@{ rc = $LASTEXITCODE; out = ($o -join "`n") } }
$r = Clock --fake '10:01:22 AM' --now '10:01:22 AM'
Check "the app clock on the second: 0 s behind, live ($($r.out -replace '\n', ' | '))" ($r.rc -eq 0 -and $r.out -match '0 s behind - live' -and $r.out -match 'app tree: live \(clock 10:01:22 AM\)')
$r = Clock --fake '10:01:18 AM' --now '10:01:22 AM'
Check 'the app clock 4 s behind: live (within 5 s)' ($r.out -match '4 s behind - live')
$r = Clock --fake '10:01:16 AM' --now '10:01:22 AM'
Check 'the app clock 6 s behind: stale' ($r.out -match '6 s behind - stale')
$r = Clock --fake '9:53:23 AM' --now '10:01:23 AM'
Check "the 09:53 shape (clock 9:53:23 AM at 10:01:23): 480 s behind, stale, the --dry line names both ($($r.out -replace '\n', ' | '))" ($r.out -match '480 s behind - stale' -and $r.out -match 'app tree: stale \(clock 9:53:23 AM, 480 s behind\)')
$r = Clock --fake '11:59:58 PM' --now '12:00:01 AM'
Check 'across midnight (11:59:58 PM vs 12:00:01 AM): 3 s behind, live' ($r.out -match '3 s behind - live')
$r = Clock --fake '12:59:59 PM' --now '1:00:02 PM'
Check 'across the 12-hour edge (12:59:59 PM vs 1:00:02 PM): 3 s behind, live' ($r.out -match '3 s behind - live')
$r = Clock --fake '10:01:24 AM' --now '10:01:22 AM'
Check 'a clock 2 s ahead reads 0 s behind, live' ($r.out -match '0 s behind - live')
$r = Clock --fake 'Loading' --now '10:01:22 AM'
Check 'unreadable words: no clock (treated as live), the --dry line says no clock' ($r.rc -eq 0 -and $r.out -match 'unreadable - no clock \(treated as live\)' -and $r.out -match 'app tree: no clock')
$r = Clock
Check 'airace clock without --fake or --fixture refuses (START reads the app itself)' ($r.rc -eq 1)
$noon = [DateTime]::Today.AddHours(12).AddSeconds(5)
Check 'UiClockBehindSec: 12:00:00 PM at 12:00:05 = 5; 13:00 style or words = -1' ((Prod 'UiClockBehindSec' @('12:00:00 PM', $noon)) -eq 5 -and (Prod 'UiClockBehindSec' @('13:00:00 PM', $noon)) -eq -1 -and (Prod 'UiClockBehindSec' @('soon', $noon)) -eq -1)
# the elements dumps: the 2026-11 wizard page and the 2026-12-04 chooser carry the app clock (Group + Text); the modal-only car dump does not
$wizDump = [string](Get-Content (Join-Path $fx 'ai-newrace-elements-090429.txt') -Raw)
$carDump = [string](Get-Content (Join-Path $fx 'ai-newrace-elements-090429-car.txt') -Raw)
Check "UiClockText finds the clock in the wizard page dump ($(Prod 'UiFixtureClock' @($wizDump)))" ((Prod 'UiFixtureClock' @($wizDump)) -eq '9:04:35 AM')
Check "UiClockText finds the clock in the chooser dump ($(Prod 'UiFixtureClock' @($cho)))" ((Prod 'UiFixtureClock' @($cho)) -eq '3:19:37 AM')
Check 'UiClockText finds no clock in the car-step dump (the wizard alone, no top bar)' ($null -eq (Prod 'UiFixtureClock' @($carDump)))
$r = Clock --fixture (Join-Path $fx 'ai-newrace-elements-090429-car.txt') --now '10:01:22 AM'
Check 'a dump with no clock: no clock element, treated as live' ($r.out -match 'no clock element' -and $r.out -match 'app tree: no clock')
$r = Clock --fixture (Join-Path $fx 'ai-chooser-20261204.txt') --now '3:27:37 AM'
Check 'the chooser dump read 8 minutes later: 480 s behind, stale' ($r.out -match "clock element '3:19:37 AM'" -and $r.out -match '480 s behind - stale')
Check 'the stop words: IRACING APP PAUSED (J1 short, on the key and HOME''s failed phase)' ((Prod 'AiStopWords' @('APP PAUSED', 'the iRacing app is paused: its clock is 480 s behind')) -eq 'IRACING APP PAUSED')
$src = Get-Content (Join-Path $PSScriptRoot '..\src\testdrive.cs') -Raw
$startB = [regex]::Match($src, '(?s)static int CmdAiraceStart\(bool dry\).*?\r?\n        \}').Value
$againB = [regex]::Match($src, '(?s)static int CmdAiraceAgain\(bool dry\).*?\r?\n        \}').Value
Check 'START: the live check right after the window is found, before the Update window''s Close or any other press; stale -> AiStop APP PAUSED' ($startB -match '(?s)AutomationElement window = FindUiWindow\(\);.*?if \(!AiAwaitLive\(window, out pausedWhy\)\) return AiStop\("APP PAUSED", pausedWhy, window\);\s*(//[^\r\n]*)?\s*if \(AiDismissUpdater\(window\)\)')
Check 'AGAIN: the same live check before its first press' ($againB -match '(?s)AutomationElement window = FindUiWindow\(\);.*?if \(!AiAwaitLive\(window, out pausedWhy\)\) return AiStop\("APP PAUSED", pausedWhy, window\);\s*(//[^\r\n]*)?\s*if \(AiDismissUpdater\(window\)\)')
Check 'the stale tree gets 10 s, polled every 500 ms' ($src -match 'const int UiClockWaitMs = 10000;' -and $src -match 'while \(!live && DateTime\.UtcNow < end\) \{ Thread\.Sleep\(500\); live = UiTreeLive\(window, out w\); \}' -and $src -match 'static bool AiAwaitLive\(AutomationElement window, out string why\) \{ return UiAwaitLive\(window, "airace", out why\); \}' -and $src -match 'const int UiClockLiveSec = 5;')
Check 'no clock in the tree is logged once and is not a stop' ($src -match 'if \(!aiNoClockLogged\) \{ aiNoClockLogged = true; Log\("ui: no app clock in the tree"\); \}' -and $src -match 'why = "the iRacing app is paused: its clock is " \+ behind \+ " s behind";')
$waits = @('AI Single Player page did not appear', 'Single Race choices did not appear', 'Single Race choices did not appear after Back', 'Last Settings showed no Summary', 'AI Racing wizard changed', 'Continue missing', 'Summary did not show the chosen car and track')
$plain = @($waits | Where-Object { $src -match ('AiStop\("UI CHANGED", "' + [regex]::Escape($_) + '"') })
Check "the chooser, Summary, wizard and Single Race waits check the app first (AiStopWaited: a stale tree is APP PAUSED, never UI CHANGED); still plain: $($plain -join '; ')" ($plain.Count -eq 0 -and ([regex]::Matches($src, 'return AiStopWaited\(')).Count -ge 9 -and $src -match 'if \(!AiTreeLive\(window, out why\)\) return AiStop\("APP PAUSED", why')
$clean = [regex]::Match($src, '(?s)static void AiCleanup\(AutomationElement window\)\s*\{.*?AiCloseErrorDialog\(window\);').Value
Check 'cleanup presses nothing in a paused app (checked before its first press)' ($clean -match 'if \(!AiTreeLive\(window, out paused\)\) \{ Log\("airace: cleanup skipped, the app is paused"\); return; \}')
Check 'start --dry prints the app tree line (read only)' ($startB -match '(?s)if \(dry\)\s*\{.*?UiTreeLine\(UiClockNow\(dw\), DateTime\.Now\).*?return 0;')
# item 3: the stop word file is cleared when START or AGAIN begins (not --dry, not --rehearse) and when the weekend reaches its car
$aiSt = Join-Path (Split-Path -Parent $assemblyPath) 'mydrive\ai-status.txt'
function Plant { $null = New-Item -ItemType Directory -Force (Split-Path -Parent $aiSt); [IO.File]::WriteAllText($aiSt, 'UI CHANGED') }
Plant; $r = Ird airace record --fake done --car 'Toyota GR86' --track 'Lime Rock Park'
Check "an hours-old UI CHANGED is gone once the weekend reaches its car (AiDone) (rc $($r.rc))" ($r.rc -eq 0 -and -not (Test-Path $aiSt))
Plant; $r = Ird airace record --fake rehearse --car 'Toyota GR86' --track 'Lime Rock Park'
Check 'a rehearsal leaves the file alone (it never wrote one)' ((Test-Path $aiSt) -and [IO.File]::ReadAllText($aiSt) -eq 'UI CHANGED')
Check 'START clears it after --dry and not for --rehearse; AGAIN after its --dry; AiDone after the rehearsal check' ($startB -match '(?s)if \(dry\)\s*\{.*?return 0;\s*\}\s*if \(!aiRehearse\) MdClearAiStatus\(\);' -and $againB -match '(?s)if \(dry\) return 0;\s*MarkStart\("airace again"\);[^\r\n]*\r?\n\s*MdClearAiStatus\(\);' -and $src -match '(?s)static void AiDone\(MdCombo combo\)\s*\{\s*if \(aiRehearse\) return;\s*MdClearAiStatus\(\);')
Check 'irdeck writes the stop word where irdash reads it and MdClearAiStatus clears it (<root>\mydrive, also from a key copy)' ($src -match 'static string AiStatusPath \{ get \{ return MdPath\("ai-status\.txt"\); \} \}')
# item 4: the chain end that finds no race says so (phase failed, amber) and still remembers the weekend
NoRecord; Plant
$r = Ird airace chain --fake '1:practice,2:qualify' 1 0 0 --car 'Toyota GR86' --track 'Lime Rock Park'; $s = StIni
Check "no race in the event: phase failed, NO RACE IN THIS EVENT, said amber; AGAIN remembers the weekend; the old stop word is gone ($($s['msg']))" ($r.rc -eq 0 -and $s['phase'] -eq 'failed' -and $s['msg'] -eq 'NO RACE IN THIS EVENT' -and $r.out -match 'says NO RACE IN THIS EVENT \(amber, no beep\)' -and $s['lastAiCar'] -eq 'Toyota GR86' -and $s['lastAiTrack'] -eq 'Lime Rock Park' -and -not (Test-Path $aiSt))
NoRecord
$r = Ird airace chain --fake '1:practice,2:practice,3:practice,4:qualify,5:race' 1 0 0 --car 'Toyota GR86' --track 'Road America'; $s = StIni
Check "the race 4 sessions away (more than the 3 skips): phase failed, RACE 4 SESSIONS AWAY, recorded ($($s['msg']))" ($r.rc -eq 0 -and $s['phase'] -eq 'failed' -and $s['msg'] -eq 'RACE 4 SESSIONS AWAY' -and $s['lastAiTrack'] -eq 'Road America' -and [long]$s['phaseAt'] -ge [long]$s['lastAiAt'])
$r = Ird airace chain --fake '1:practice,2:qualify,3:race' 1 0
Check 'a chain that goes on is unchanged (2 skips, no end words)' ($r.out -match '2 skips, then the race car' -and $r.out -notmatch 'phase failed')
$tr = [regex]::Match($src, '(?s)static int AiToTheRace\(MdCombo combo\).*?\r?\n        \}').Value
$ce = [regex]::Match($src, '(?s)static void AiChainEnd\(.*?\r?\n        \}').Value
Check 'AiToTheRace: none and far go to AiChainEnd (record, failed words, SayNo with no beep), never AiDone alone' ($tr -match 'if \(plan == "none" \|\| plan == "far"\) \{ AiChainEnd\(combo, plan, hops\); return 0; \}' -and $ce -match '(?s)AiDone\(combo\);.*?MdPhase\("failed", end\);.*?NoBeep = true; try \{ SayNo\(end\); \}')
NoRecord; if (Test-Path $aiSt) { Remove-Item $aiSt -Force }

Section '12. W9-A follow-up: the paused-app rule for EVERY press into the iRacing app (Press, AiPress, TdClick, tdfind / tdsetup / quitmain, ui / uilist)'
$t = [DateTime]::Today.AddHours(10).AddMinutes(1).AddSeconds(22)   # 10:01:22 AM
$g = Prod 'UiPressGate' @('9:53:23 AM', $t)
Check "the shared gate refuses a press on a stale clock, with the log line ($g)" ($g -eq 'press refused: the iRacing app is paused (clock 479 s behind)')
Check 'the shared gate lets a live clock (4 s) and no clock (a login page) through' ($null -eq (Prod 'UiPressGate' @('10:01:18 AM', $t)) -and $null -eq (Prod 'UiPressGate' @($null, $t)) -and $null -eq (Prod 'UiPressGate' @('Loading', $t)))
Check 'the shared pure functions carry the shared names (UiClockText, UiClockBehindSec, UiClockVerdict, UiTreeLine)' ((Prod 'UiClockBehindSec' @('10:01:18 AM', $t)) -eq 4 -and (Prod 'UiTreeLine' @('9:53:23 AM', $t)) -eq 'app tree: stale (clock 9:53:23 AM, 479 s behind)' -and (Prod 'UiFixtureClock' @($cho)) -eq '3:19:37 AM')
$ir = Get-Content (Join-Path $PSScriptRoot '..\src\irdeck.cs') -Raw
$act = Get-Content (Join-Path $PSScriptRoot '..\src\actions.cs') -Raw
$mdc = Get-Content (Join-Path $PSScriptRoot '..\src\mydrive.cs') -Raw
$km = Get-Content (Join-Path $PSScriptRoot '..\src\keymsg.cs') -Raw
$press = [regex]::Match($ir, '(?s)static bool Press\(Cand c\)\s*\{.*?TryGetCurrentPattern').Value
Check 'irdeck Press(Cand): the gate before any invoke, select or click; a refusal returns false like a missing control' ($press -match 'if \(UiPressRefused\(c\.El\)\) return false;')
$gate = [regex]::Match($src, '(?s)static bool UiPressRefused\(AutomationElement el\).*?\r?\n        \}').Value
$wp = [regex]::Match($src, '(?s)static bool UiWindowPaused\(AutomationElement window\).*?\r?\n        \}').Value
Check 'the gate only judges elements of the iRacing app (iRacingUI) and says why in TdWhy and the log' ($gate -match 'el\.Current\.ProcessId' -and $gate -match 'GetProcessesByName\("iRacingUI"\)' -and $wp -match 'UiPressGate\(clock, DateTime\.Now\)' -and $wp -match 'TdWhy = UiPausedWhy; Log\(line\);' -and $src -match 'const string UiPausedWhy = "The iRacing app is paused\.";' -and $src -match 'const string UiPausedWords = "IRACING APP PAUSED";')
$tdc = [regex]::Match($src, '(?s)static bool TdClick\(int x, int y\).*?Click\(x, y\);').Value
Check 'TdClick (and ClickEl through it): the gate before the click' ($tdc -match 'if \(UiWindowPaused\(tw\)\) return false;' -and $src -match 'static bool ClickEl\(UEl u\) \{ return TdClick\(')
$ap = [regex]::Match($src, '(?s)static bool AiPress\(UEl u\).*?\r?\n        \}').Value
Check 'AiPress and tdsetup''s own invokes (damage switch, layout) pass the gate first' ($ap -match '(?s)if \(UiPressRefused\(u\.E\)\) return false;.*?Invoke\(\)' -and $src -match 'if \(UiPressRefused\(sw\.E\)\) return 1;' -and $src -match 'if \(UiPressRefused\(item\.E\)\) return 1;')
Check 'tdfind (search and layouts) and tdsetup wait for a live tree before their first press, else TdWhy "The iRacing app is paused."' (([regex]::Matches($src, 'if \(!TdAppLive\(root, "tdfind"\)\) return null;')).Count -eq 2 -and $src -match 'if \(!TdAppLive\(root, "tdsetup"\)\) return 3;' -and $src -match '(?s)static bool TdAppLive\(.*?UiAwaitLive\(root, tag, out why\).*?TdWhy = UiPausedWhy;')
$lth = [regex]::Match($act, '(?s)static int LeaveToHome\(string tag, int settleSecs\).*?PlaceOnCentre\(ui\)').Value
Check 'quitmain (LeaveToHome): the wait before the window move and the first press; still stale -> refused with IRACING APP PAUSED' ($lth -match 'if \(root != null && !UiAwaitLive\(root, tag, out paused\)\) return Refuse\(tag \+ ": " \+ paused \+ " - stopped, nothing pressed", UiPausedWords\);')
Check 'MY DRIVE START: HOME''s failed phase says IRACING APP PAUSED, the key too' ($mdc -match 'MdPhase\("failed", TdWhy == UiPausedWhy \? UiPausedWords :' -and $mdc -match 'if \(TdWhy == UiPausedWhy\) SayNo\(UiPausedWords\);')
Check 'the key message row: any "the iRacing app is paused" line says IRACING APP PAUSED (red), before the other rows' ($km -match '(?s)SayTable = new string\[\]\[\] \{\s*new\[\] \{ @"already in the car"[^\r\n]*\r?\n[^\r\n]*\r?\n\s*new\[\] \{ @"the iRacing app is paused", "no", "IRACING APP PAUSED" \},')
Check 'ui / uilist: the app tree line first in the log and in the dump' ($ir -match '(?s)static int CmdUi\(.*?string treeLine = UiTreeLine\(UiClockNow\(root\), DateTime\.Now\);.*?Log\(treeLine\);.*?dump\.Add\(treeLine\);')

Section '6. live UI (lead only)'
'  live: lead runs airace start with Assert-RigFree -NeedAway; this test performs no clicks'
"SUMMARY: $pass ok, $fail FAIL"
if ($fail) { exit 1 }
