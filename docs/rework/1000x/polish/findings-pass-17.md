# Findings, pass 17 (2026-12-04 22:51 on the PC clock; report returned as text, saved by the lead)

## 0. Timing
The W18-A deploy ran at 22:49:26 (the lead's brief said 23:20; the clock was right, the brief was not). The quiet measurement had not run yet: the log ended with two "irdash cost: skipped (a test ran)" lines (22:50, 22:51) because the phone test was on the hook; the skip rule works. perf_cost was not yet set; the lead's chain sets it after the pictures.

## 1. The cost numbers before the deploy (quiet minutes 22:37 to 22:47)
5.25 to 6.55 % of one core (3.1 to 3.9 s of CPU a minute). Buckets: guard loop 480 to 680 ms (the biggest named), gallery tick 298 to 354, jobs 130 to 850 (spikes), doctor 14 to 62, UI thread 266 to 422; about 60 % in no bucket (the state builder, RigState, HTTP, SDK, recorder: W18-A adds those buckets). The gallery's 50 ticks a minute at about 6.3 ms is 300 ms; the 22:23 still-picture figure of 1.31 points was the test's own load; the production still cost is about 0.5 points. Expected after W18-A: the guard loop from about 0.5 s to about 0.1 s and the RigState scan gone, so a quiet minute around 4 to 5 %. Cut next: the state builder's 4-a-second Tick (statebuilder.cs:106; W18-A slowed the parts), then the gallery's look at 2.4 s while showing if the 2 s "sim appeared" rule allows (it does not: keep 1.2 s).

## 2. Tomorrow morning
HOME (22:02 picture) right: GREEN FLAG IN 12 MIN, TODAY 22:15, TOMORROW, SUN, DRIVE · PRACTICE · GR86 · ROAD AMERICA, PB 1:24.499 · 6 DRIVES, RIG READY 7/7; the iR change on MY DRIVES was not in that picture (W15-E landed after it). The deck pictures are from 16:29 (before 1.17.x): re-shoot after the next deck-refresh. The START path through DRIVE was not traced (open). QUIT's 10 s wait: src/testdrive.cs:2104 (W9-A), unverified live. USER-GUIDE.md:143 still says NOT CLEAN where the closed card now says CLEAN n/m.

## 3. Docs
ARCHITECTURE.md names none of: voice.cs, voicekey.cs, SimWatch in proc.cs, CostLedger, the live TALK key, the recorder's duplicate-cut rule, kept / keptBy. OPERATIONS.md has -Changed and -Nightly (136, 138) and the add-on update (305) but not perf_cost. USER-GUIDE.md:143 NOT CLEAN.

## 4. Test hygiene
gallery-test.ps1:13 sets $root from its own folder, so its hook checks (281, 302, 311) look at the worktree's dash folder while its Api() calls the live 127.0.0.1:8199/api/do regardless: that is how W18-A's builder sent galsim to the live irdash. About 25 tests build the hook or lock path from their own root (phone-test 166-167, perf-test 84-92, replay-test 36-37, vault-test 147-150, corners-test 87-90, cars-test 33, ...): from a worktree they see no lock and no hook while main's are on; only the machine-wide mutex in guard.ps1:89 still protects live tests. Rule: one Get-LiveRoot in guard.ps1 (git rev-parse --git-common-dir against --git-dir) that every suite uses for the hook and the lock, and a refusal to call /api/do from a worktree. Worktrees: agent-aef5fb115c1493de6 (W19-A, building) and awesome-babbage-75bb59 (old, a claude/ branch: the lead's call). Untracked in main: dash\deploy.lock and dash\test-hook.on while a test runs: ignore them.

## 5. Logs since 22:00
No WARN. The 22:49 deploy clean. Repeated: phone pairing refusals (the phone test), "refused /api/voice ... paddock=none" 7 times at 22:00:56 (the add-on before 1.17.1).

## 6. One ripped idea
IDLE COST n % on RIG's PC DETAIL for the Doctor's eyes, red over 10 % for 5 minutes.

## Shortlist for wave 20
1. Tests find the live root; the hook and lock ignored (S, Sonnet). 2. Docs catch-up: ARCHITECTURE, OPERATIONS perf_cost, USER-GUIDE:143 (S, Sonnet). 3. Measure properly with perf_cost=1 (the lead's chain). 4. Post-deploy pictures and the START trace (the lead, Peter away). 
