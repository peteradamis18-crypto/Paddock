# findings-pass-50 — race-day text verified against main (2026-12-05 23:20, Sonnet, read-only; saved by the lead)

Scope: every factual claim in NIGHT-2026-12-05.md ("Tomorrow, Sunday 6 Dec", "What you need to do", "The afternoon") against main (27774ed) and plain GETs of /rig/state and /official. hisRace.t = 2026-12-06T23:15Z = 18:15 Eastern; the series races at :15 and :45 every hour.

Counts: TRUE 19 · FALSE 4 · MISLEADING 9 · CANNOT VERIFY 5.

## 1. HOME and the deck key before the race
- "17:15 HOME starts counting down to 18:15": FALSE. HOME counts to the next race of his series (home.js races()/upcoming(); hero within 3600 s). Races run every 30 minutes, so at 17:15 it counts to 17:45; it counts to 18:15 only from 17:46.
- The 17:15–19:00 window: TRUE (rigstate.cs RaceBeforeMin 60 / RaceAfterMin 45; official.cs picks the first race at/after evening=18; tests/guard.ps1 refuses in the window).
- "nothing in Paddock restarts an app, deploys or runs a test by itself": FALSE as written. Held: tests, deploys, build.ps1, Watch.Recover. Not held: Jobs (by design), the Doctor's automatic fixes (doctor.cs HoldWhy defaults to JobsHoldWhy; nothing sets RigState.HoldWhy), KeepDash, share.
- "18:05 gold button and OFFICIAL key flip to OFFICIAL · 10:00": MISLEADING. Timing right (home.js OFFICIAL_S 600; plugin.html OFFICIAL_GO_MS 10 min) but HOME's button says OFFICIAL and the 10:00 is the big number under GREEN FLAG IN; "OFFICIAL · 10:00" is only DRIVE's grey sub-line in a session. The deck key has shown the countdown since 60 min before; at 10 min its behaviour changes, not its face. The 10-min flip and 5-min quit repeat before every :15 and :45 race.

## 2. The OFFICIAL key
- Opens the Official page, says OFFICIAL PAGE OPEN: TRUE (official.cs 209–263; irdeck.cs 985–992; keymsg.cs 108).
- Never presses Register or Join: TRUE (--dry only; "nothing was clicked" logged; the only click is the sidebar Official).
- "about 1.4 seconds": CANNOT VERIFY from code (a measurement; the lead timed it live 17:28).
- "in a Test Drive the same press first quits it (from 18:10)": TRUE for the deck key (plugin.html OFFICIAL_QUIT_MS 5 min + Test Drive → ofrace = quitmain then open); MISLEADING for HOME (its button does not quit; in a session it is DRIVE, grey). Before 18:10 in a Test Drive OFFICIAL says NOT DURING A SESSION.
- The press calls MarkStart("official"): Jobs and tests held 10 minutes or until a session connects.

## 3. Loading
- "DRIVE and the other keys say IRACING LOADING": MISLEADING. Say it: DRIVE, OFFICIAL, irdash's guarded presses (MY DRIVE, AI RACE, OVERLAYS apply, RACES delete/share/open, /official/import). Not: LOCK (NOT DURING A SESSION), GET OUT, RESET CAR, TO RACE, QUIT, FRIENDS, KIDS, PAUSE.
- "the top screen stays quiet": CANNOT VERIFY.

## 4. In the session
- Flag chip, SET red then GREEN, INC 4x / 17, relative, map: TRUE (race.js 318–358; flags.js 18, 40). The chip says GRID before SET. "17" is iRacing's own limit.
- FRIENDS: TRUE (guest.cs 112, NOT IN AN OFFICIAL RACE for the whole official session; off/restore/voice open). KIDS: TRUE (kids.cs 419, turning on only). PAUSE: TRUE (spot.cs 116, NO PAUSE · OFFICIAL RACE). LOCK: TRUE (NOT DURING A SESSION, any session).
- GET OUT and RESET CAR before the green: TRUE (NOT BEFORE THE GREEN, official Race states 1–3 only; practice and qualifying unaffected).
- "TO RACE waits for your own flag": MISLEADING. FINISH YOUR LAP only when the leader has finished (state 5) and his car moves; earlier TO RACE says OFFICIAL RACES CANNOT SKIP.
- The grouping "FRIENDS, KIDS, PAUSE, LOCK, GET OUT and RESET CAR before the green": MISLEADING; only GET OUT and RESET CAR are "before the green".

## 5. After the flag
- QUIT TO MENU or TO RACE → RACE OVER · REVIEW OPEN: TRUE (TO RACE finishes in state 6, or 5 with the car stopped/pit road). HOME closes the results page: TRUE.
- "OFFICIAL · GR86 CUP · P12 / 20 · SOF 1450, FROM P20, 4x / 17 and iR EST": MISLEADING. "P12 / 20" and "FROM P20" never appear together (P12 · FROM P20 when he started last, else P12 /20 ▲n). Deck REVIEW/RACES keys show P12 over FROM P20 and OFFICIAL over SOF 1450, no iR EST or 4x / 17. A failed schedule match leaves the series blank (OFFICIAL · SOF 1450).
- "Within a minute": plausible (grace 20 s after the session ends, which is when he quits to the menu, not at the flag).

## 6. Race window
- guard.ps1 17:15–19:00: TRUE. RaceSoon 60/45: TRUE.
- "a spotter that dies is still restarted": TRUE and wider: the Doctor restarts overlays, CrewChief, Stream Deck, SimHub, wheel and ButtKicker after 2 minutes idle. doctor.cs comments disagree (line 46 "never for RaceSoon" vs 268 "no fix starts by itself in the race hour"); the code follows the first.

## 7. "What you need to do"
- Header "three things": FALSE (five bullets). SimHub + tools\df8-apply.ps1: TRUE (closes SimHub itself, refuses while the sim is on; df8-flags.js has the SET red branch) — add "before you start iRacing".
- Season PDF autodownload: MISLEADING. autodownload exists (profile.ini autodownload=no) but scheduleurl= is empty with no default; "yes" alone downloads nothing.
- Quiet PC: files TRUE; "Defender scans" FALSE (the setup covers Windows Update, search indexing, OneDrive).
- "add-on is now 1.17.8": FALSE (1.17.13); the numbers table 1.17.4–1.17.9 is stale.

## 8. Style and W58
- Sentences over 20 words: "In the session" 24, "After the flag" 29, "Not yet done" 21; SimHub 24/23, season PDF 36/24/23, Quiet PC 27.
- Jargon: flag chip, the relative, INC, SOF, iR EST, Doctor.
- Nothing in these sections depends on W58.

## Fixes for the lead
1. 17:15 bullet: HOME counts to every half-hour race, not to 18:15; drop "nothing restarts an app by itself".
2. 18:05 bullet: HOME says OFFICIAL with 10:00 as the big number; only the deck key quits a Test Drive.
3. TO RACE: early in an official race OFFICIAL RACES CANNOT SKIP; FINISH YOUR LAP only after the leader finishes.
4. After the flag: pick P12 / 20 or FROM P20; the deck keys lack iR EST and 4x / 17; "about a minute after you quit".
5. "What you need to do": three → five; the schedule address is also needed; drop Defender; add-on 1.17.13.
6. IRACING LOADING: only DRIVE and OFFICIAL, plus irdash's actions.
7. Wording: shorten the long sentences; swap the jargon.

## Risks for tomorrow
1. The Doctor's auto-fixes are not held in the race window (2 min idle → restart; a Stream Deck restart kills the deck ~15 s). One line (Doctor.HoldWhy = RigState.HoldWhy) but needs build + deploy before 17:15.
2. The OFFICIAL key's countdown and quit rule repeat before every :15 and :45 race.
3. The series label can be blank if more than one series fits car, track and week (week 12 Road America matches GR86 in the live /official).
4. OFFICIAL at 18:05 marks a START: Jobs and tests held until a session connects (intended).
5. No key leaves official practice early (TO RACE: OFFICIAL RACES CANNOT SKIP).

## Lead rulings (23:2x)
See STATUS and PLAN section 63.
