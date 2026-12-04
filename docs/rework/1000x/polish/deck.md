# Deck craft rules: Stream Deck keys and companion screens

Research date 2026-12-03. Scope: the 32 keys (`deck/layout.json`), the add-on screens (`deck-intro/plugin.html`, `deck/keyart.js`) and the
startup animation. Position notation: (c,r) = column 0-7, row 0-3, as in layout.json. Evidence marks: **[web]** = read on a page this
session; **[code]** = read in our repo; **[convention]** = widely used, no single source; **[ours]** = our decision; **[unverified]** =
could not confirm, do not quote as fact.

How well the web delivered (be honest): Elgato's own "key design guidelines" page returned 404 and the SDK pages cover sizes and states
only, not legibility. Bitfocus Companion documents the tools, not a colour standard. No page for Lovely Dashboard, RaceLab, Garage 61 or
the official F1 companion could be read (search returned nothing usable). Rules from those sources are marked [convention] or [unverified].

---

## 1. Rules

### A. Picture and text (what a key looks like)
1. **Make at 144 px, resize down.** Key state images are PNG/SVG/GIF at 72 px and 144 px (@2x); larger images are resized [web: Elgato SDK
   manifest]. Our deck pictures are 144 px, add-on screen tiles 96 px [code]. XL hardware key resolution is [unverified] (we believe 96 px);
   keep 96 px for the live screens because that is what the add-on sends.
2. **One picture, one word, two lines at most, 8 characters a line.** [ours, layout.json "about"]. Keep it. Two-line text 26 px, one-line
   30 px, words-only 34-38 px at 144 px [code keyart.js]. Never below 20 px on a key [code].
3. **Verb or place first, noun second, same word everywhere.** A key's word is the thing it does (DRIVE, PAUSE) or the place it opens
   (REPLAY, SOUND). One thing, one name, on the key, the guide, the top screen and the phone. [convention; Elgato lists "Title: default
   title shown when the action is added" only, no naming rule [web]]
4. **The picture says the kind, the colour says the job, the word says the thing.** Never carry meaning by colour alone: every colour state
   also changes the picture, a mark or the word (colour-blind safe, and a key seen at an angle from the seat). [convention, WCAG 1.4.1;
   [unverified] not read this session]
5. **Contrast: 4.5:1 for every word, 3:1 for glyphs.** Our palette passes (gold #c9a24b on black 8.5:1, design-system.md 1.3). Dim keys
   (`C.fainter #55524c`, about 2.7:1 [measured by hand: unverified]) may fall below this: a disabled key is allowed to be low contrast
   but must still be readable up close. [ours]
6. **Glyphs 55-60 % of the key, stroke weight constant** (ours: stroke 9 on a 100 box, glyph 50-60 %) [code]. Do not mix outline and filled
   glyph families on one page.
7. **No animation on a key during driving.** The intro is the only motion; screens change by repaint, not tween (animated GIF is allowed
   by Elgato for key states [web], and unwanted: a moving key pulls the eye). [ours]

### B. State (what the key says about now)
8. **A toggle shows its state on the key, with two independent cues.** ON = filled colour (gold fill, black ink) plus a mark ("ON" note or
   a lit dot); OFF = dark key with a thin outline and a dimmed glyph. Elgato's two-state key model (max two states, toggles on press unless
   opted out) is the right primitive [web]; a key must never need a second key or another screen to tell you its state.
9. **The state shown is the truth, not the press.** Show the press at once (optimistic, within 100 ms), then reconcile with the sim's
   real state within 1 s; if they disagree, the real one wins and the key flashes once. [convention; Nielsen: 0.1 s feels instant, 1 s keeps
   flow, past 1 s show that work is happening [web]]
10. **Feedback within 100 ms on every press, even a refused one.** Instant = the key inverts (white flash) as `spec.pressed` does [code];
    "heard but nothing could happen" = the key shakes/greys and the low beep [code, guide]. Anything slower than 1 s shows "working" on the
    key itself (a thin gold bar, not a spinner). [Nielsen web]
11. **Colour vocabulary, one meaning each** (broadcast tally and Companion practice: red = live/on air, green = armed/preview) [web:
    community practice, no official Companion standard]. Ours: **gold** = chosen / on / the likely next press; **green** = starts something;
    **red** = ends something or stops; **amber** = wait or warning; **grey** = setting; **white-on-black** = plain. Never use gold for a
    warning. [ours + convention]
    **D6 (2026-12-04, findings-pass-4 item 7): green fill = starts a session, and nothing else.** On the deck pages only MAIN's AI RACE,
    OFFICIAL, FRIENDS and RACE are green. An add-on screen's action key is its ONE gold primary (AI RACE's START, REVIEW's SHOW, RACES'
    SHARE); keys that show or play something (WATCH) and LOCK are grey. tests\deck-render-test.ps1 counts the fills per screen.
12. **Live state gets a dot, not a word.** Top-right 10 px dot: green ok, amber look at it, red broken, grey unknown (RIG, AC) [code]. Words
    on a key are for the thing, not the state. Numbers allowed as a note line (AC: "74°F"; OVERLAYS: "3").
13. **A key that cannot do its job right now looks dead, not hidden.** Dim fill + dim glyph, and a press still answers (beep + a red line on
    the top screen saying why). Hiding keys moves the grid and breaks muscle memory. [ours; matches guide]
14. **Blank keys are deliberate.** Empty cells stay black; a never-used cell is spare, not a pad for a feature. [ours]

### C. Layout and navigation
15. **Fixed positions.** A key keeps its (c,r) for ever; pages never reshuffle. The way back (EXIT) is always (7,3) on every sub-page
    [ours: layout.json exitAt]. Bottom-right is the easiest corner for a one-hand reach from the wheel position. [convention]
16. **Group by task, row = phase.** Row 0 before you drive, row 1 in a session, row 2 pit and car, row 3 sound and screens [ours, guide].
    Related keys sit side by side (pit keys together; volume pair together).
17. **Pairs are a 2-key unit**: opposite verbs adjacent, left = down/less/back, right = up/more/forward (VOL − | VOL +, AC COOLER | AC WARMER;
    ours in layout, hold it for every new pair). [convention]
18. **Page keys look like doors, not actions**: grey/red door glyph at a screen edge, same cell on both pages. [ours]
19. **Destructive keys are far from frequent ones.** Never in the same row-neighbour cell as a key hit often (GET OUT beside HOME). [convention]

### D. Safety and accessibility (one-press, switch-style control)
20. **Confirm only what is destructive and cannot be undone** (power off, sleep, lock, leaving a live official race). Prefer undo or a
    page-distance gate to a "Are you sure?" dialog: asking is a cost every time. [convention; Companion has no built-in confirm standard
    [unverified]]
21. **A confirm is never time-limited.** WCAG 2.2.1 Timing Adjustable: a limit must be switchable off, adjustable (10x), or extendable
    (20 s warning and one simple press) [web]. Safe default on silence is "do nothing", so NO timeout is needed: it cancels by EXIT or any
    other key. If a limit stays, 20 s minimum with a visible bar. (Our 5 s is the largest breach in this document: section 2.)
22. **A confirm has two big targets**: the YES (red, 3 keys wide) and a plain CANCEL (grey, 2+ keys wide, the same size as YES) so a missed
    press never lands on the wrong action. [ours + WCAG 2.5.5 Target Size Enhanced 44 CSS px; 2.5.8 minimum 24 px [web]; a key is 15+ mm]
23. **A doubled press must be harmless.** Stream Deck can deliver a press 2-3 times (29 ms to 1 s) [code CLAUDE.md]. Deaf window 0.7 s
    for flip keys, 0.8 s after a page change, 1 s after a confirm opens [code]. Keep: it is exactly right.
24. **Never need a hold, a double press, a chord, or a drag.** Every action is one tap. [ours; WCAG 2.5.1 Pointer Gestures: not read]
25. **Timing never forces a decision.** Nothing a person must beat: no countdown to answer, no auto-advance that skips a choice. A countdown
    is for the machine's work ("SHUTTING DOWN"), never for the person's answer. [WCAG 2.2.1 web + ours]
26. **One line of words only on any confirmation or error; the reason, not the code.** "NOT DONE" + why in plain words; but see 27.

### E. Companion screens (between corners)
27. **Numbers and labels, not sentences.** Companion screens people praise (phone dashes, Garage 61 style lap tables) are glanceable: <=3
    pieces of information per screen, big numerals, one accent. [convention; ours: no-sentences-on-screens memory]
28. **Between corners, the screen reads in one second** (read at 0.3-0.6 s glance, no scroll). Biggest = what the next press is. [convention]
29. **Same word, same place, same colour on the deck and the top screen** (doors HOME · RACES · REVIEW · RIG already match [guide]). [ours]
30. **Screen changes are instant swaps; the only animation is on arrival of a new best or a state change** (<= 3.5 s, then still). [ours; code
    shows `flashUntil = now + 3500`]

---

## 2. Our deck against the rules

Source: `deck/layout.json` (current MAIN, MORE, LEAVE). Row = r, column = c.

### 2.1 MAIN page: wording and naming

| Cell (c,r) | Now | Problem | Proposed |
|---|---|---|---|
| 0,0 | HOME | "HOME" is also a door on the top screen; ok. But the key starts everything the rig needs: a hidden big job | keep HOME; note line "RIG ON" is not needed. Add the RIG dot (rule 12) |
| 1,0 | DRIVE (gold) | the likely press; ok | keep. Its picture should say what it will do now (GET IN / GO / DRIVE) if state allows: note "IN CAR" when already in |
| 2,0 | AI RACE (green) | opens a screen, not a start; green = "starts something" is only half true | keep green (it leads to START); add note with the chosen car/level short ("GT3 · MED") when set |
| 3,0 | OFFICIAL | noun-adjective, not a verb; and the key (an Official session is the real race) | "ONLINE" or "OFFICIAL RACE" does not fit 8 chars; keep OFFICIAL but add note "READY"/"IN 3 MIN" if a session is queued [unverified: data may not exist] |
| 4,0 | FRIENDS | place | keep |
| 5,0 | KIDS (grey) | state key (keyboard lock): invisible when ON | ON = amber fill + note "LOCKED" (rule 8, 11); pressed again to unlock shows "HOME" hint on the top screen |
| 6,0 | AC (grey) | shows temperature (guide) | keep: it is the good example (rule 12) |
| 7,0 | MORE (grey) | door | keep; door glyph, same cell on MORE page as the way back |
| 0,1 | GET OUT (red) | leaving the car is not "ending" like QUIT; red on a frequent key next to HOME (rule 19). Also "GET OUT" vs "LEAVE" vs "EXIT": three words for "go away" | rename to **EXIT CAR** (verb + noun, parallels RESET CAR); colour grey/white; red stays on the LEAVE page only |
| 1,1 | RESET CAR | exe name is "tow"; fine. Guide says it waits then tows | keep. In a race iRacing adds tow time: note "TOW 0:45" when applicable [unverified] |
| 2,1 | RESTART | one press destroys the session's progress | keep one press; DEAD in an official session (rule 13); the top line says "Session restarted" |
| 3,1 | TO THE RACE | long; "TO THE" prefix wastes 6 characters | **RACE** (green, flag glyph) |
| 4,1 | PAUSE | toggle with no state | ON = amber fill + glyph becomes play + note "PAUSED"; word stays PAUSE (rule 8) |
| 5,1 | SAVE SPOT | "SAVE SPOT" / "BACK TO SPOT" pair is good | keep; after save show a lit pin + note "SAVED" until the next save |
| 6,1 | BACK TO SPOT | works only in a Test Drive: dead elsewhere (rule 13) | keep text; DEAD when no spot saved; note "TRY 3" after each go |
| 7,1 | LEAVE (red) | a door, but red and a second word for "go away" | **QUIT** with the door glyph; grey door? rule 18 prefers a door glyph in grey; red is for QUIT TO MENU itself. See 2.3 |
| 0,2 | FUEL TO FINISH | fine; verb implied | **FUEL** + note "TO FINISH"? keep two-line FUEL / FINISH. Show the amount sent as a note line ("+8.4 L") [unverified: data] |
| 1,2 | TIRES | toggle, guide says "does not show which" | ON = gold + note "4 TIRES" (rule 8). Needs the pit-service state from the sim or the sent command [code: not available now] |
| 2,2 | FAST REPAIR | toggle | same as TIRES; ON = gold |
| 3,2 | SKIP | next session; sits between pit keys and replay, alone, directly under TO THE RACE (reason in guide) | keep for the beside-TO-THE-RACE logic. Is SKIP the same family as RESTART? yes: group them (2,1 RESTART and 3,2 SKIP) |
| 4,2 | BEST LAP CAR | 8+ chars, "car" is unclear (ghost car) | **GHOST** (the reference car); note ON/OFF colour state |
| 5,2 | REPLAY | screen opener | keep |
| 6,2 | CLEAR PIT | belongs beside the pit keys 0-2, not three cells away past SKIP / GHOST / REPLAY | move to (3,2); SKIP to (6,2) (same job, only the cell changes); needs Peter's yes for muscle memory |
| 0,3 / 1,3 | VOL − / VOL + | pair, left less, right more; shows no level | note line with the level "62" on both; both grey |
| 2,3 | SPOTTER | tap key (cycles level): state hidden | note line "OFF / LOW / MED / HIGH" |
| 3,3 | SOUND | screen opener | keep |
| 4,3 | OVERLAYS | shows count (guide) | keep |
| 5,3 | RACES | white; vault of races | keep; note count of unwatched ("2 NEW") |
| 6,3 | REVIEW | debrief | keep |
| 7,3 | RIG | the other sub-pages use (7,3) for EXIT; here it is a door to the top screen's RIG page: at (7,3) on MAIN this is the one cell where RIG and EXIT could be confused for a key beside an unlocked EXIT; the dot is the gain | keep, it is the page's last key and different (gauge glyph, white) |

Naming conflicts to fix (one thing, one name, rule 3):
- Leaving: GET OUT (car), LEAVE (page), EXIT (back), QUIT TO MENU (session). Proposed set: **EXIT CAR**, **QUIT** (page key), **BACK** (every sub-page return, replaces EXIT), **QUIT TO MENU**. [Peter's EXIT is already trained at (7,3): changing the word needs his yes; the position is the real anchor.]
- Starting: DRIVE, TO THE RACE, AI RACE, OFFICIAL, START (inside AI RACE), GO: seven starts. Proposed: **DRIVE** (gold, whatever is next), **RACE** (go to the race session), **AI RACE** (screen) and **START** on screens. Drop "TO THE".
- Two PCs: SHUT DOWN PC and SLEEP PC: the "PC" is redundant on the page that is already about leaving; short **SHUT DOWN**, **SLEEP**, **LOCK** fit one line at 38 px.

### 2.2 MORE and LEAVE
- MORE has four keys: THANKS (1,0), AC COOLER (3,0), AC WARMER (4,0), LOCK (3,3), and EXIT at (7,3). The page is sparse (4 of 32): an "overflow drawer" for rare keys is fine; Peter's rule is that the deck is not a feature pad [CLAUDE.md]. AC COOLER / WARMER duplicate the AC screen (6,0 on MAIN): keep for one-press reach, but show the target temperature as a note (AC 72°F) so a press shows the new number.
- THANKS (chat) is a say-key: shows a 1.5 s tick "SENT" note after press (rule 10). Phone-only keys (SORRY, GG) are not on the deck; fine.
- LOCK at (3,3) is red and asks (confirm). LOCK is reversible (he unlocks with his PIN/the device); rule 20: a lock is not destructive. **Proposal: LOCK gets no confirm** unless Windows asks him a password to return (it does); then the doubt is whether a mis-press while racing locks the PC mid-session (a real danger). Keep the confirm, add the guard "refuse while the sim is running" and say it (rule 13).
- LEAVE page: EXIT at (7,3) sends page "next" (back to MAIN), QUIT TO MENU two wide at (3,1)+(4,1) [good: a two-wide target, rule 22], SHUT DOWN PC (3,3), SLEEP PC (4,3). Destructive keys sit beside each other: SHUT DOWN and SLEEP at (3,3),(4,3) differ only by word and glyph. They are red both. Proposed: SHUT DOWN red, SLEEP amber (a softer end) and separate by one cell (2,3) and (5,3), so a slip of the thumb hits nothing.
- The LEAVE page is itself the "confirm" for QUIT TO MENU (page distance, rule 20). Good and consistent with "no key asks you to press twice". Keep.
- The confirm screen (below) adds a second gate for SHUT DOWN, SLEEP, LOCK. Right, but its design is below the rules.

### 2.3 Confirm screen against the rules (plugin.html `Confirm`)
Facts [code]: 5 s limit; YES is gold (`sel`) 3 keys wide x 2 rows with the count 5-4-3-2-1 painted on it; the only cancel is EXIT at (7,3); the question and a sentence ("Press YES within 5 seconds. Nothing happens if you wait.") are drawn across the top and bottom rows; the server accepts YES only within 5 s of the arm (`confirmarm`).
- **Breach of rule 21/25**: 5 s is a time limit on a disabled person's decision. Proposal: no timeout on the screen; the server's arm window 60 s; leave on EXIT, any other key, or a page change; YES stays one press. If Peter wants an auto-close, 30 s with a thin bar along the bottom row (rule 21 allows 20 s+ with a visible warning).
- **Rule 22**: only one big target. Add **CANCEL** (grey, 2 keys wide at (5,1)-(6,2) or beside YES) the same size as YES's height. EXIT stays at (7,3) as the global way back.
- **Colour**: YES is gold. Gold means "chosen" and the likely next press; a power-off is a red action. YES = red fill + white word, CANCEL = grey. The page's grammar (red = ends something) then holds. Peter's guide wording "a big gold YES" would change; needs his yes.
- **Rule 27/26 (no sentences)**: the rule line "Press YES within 5 seconds..." and the question are sentences; replace with the key's words only: top row "SHUT DOWN?" big, no hint line. Error text "The dashboard did not take it. Try again." and "Unlock first: KIDS, then HOME" are sentences too; use "NOT DONE" and "KIDS MODE ON" with the next key named as a glyph/word in one line.
- **Count on YES**: a countdown on the button you must press makes it harder to press (it changes while you aim). If a limit stays, put the count on a separate non-target key (or a bar), not on YES.
- Keep: 1 s deaf period, a doubled YES is one press, EXIT same place, the "SHUTTING DOWN" amber status afterward.

### 2.4 What a press should show (key and top screen)
The top-screen line (`keymsg`): irdeck sends `key, text, kind=ok|wait|no` after each press; the page shows ok/wait lines for 4 s, a refusal in red for 8 s [code keymsg.cs]. Rules for it:
- **Wording**: the result, not the command ("Paused", "Spot saved", "Fuel +8.4 L"), 1-5 words; never "OK" alone. Kind `wait` for anything over 1 s ("Towing...").
- **On the key**: instant press flash (white inversion, ~100 ms), then the state mark (rule 8). Toggles: key changes colour at once; the top screen line says the new state ("Pause ON").
- **Refusals**: `no` kind, key greys for 1 s, low beep, red line with the reason in 2-4 words ("Car still moving", "Official session"). [guide already does this]
- **No double signalling**: the key's mark and the top line must say the same state. [rule 9]
- **Timing**: the line appears within 250 ms (page polls `/keymsg` every 400 ms, state builder pushes at 250 ms [code]): good but borderline for rule 10 (100 ms); the key itself carries the instant feedback.

### 2.5 State needed, by key (summary)
| Needs a state on the key | How |
|---|---|
| PAUSE, KIDS, TIRES, FAST REPAIR, GHOST (BEST LAP CAR), FUEL TO FINISH (sent) | toggle look (rule 8); source: sim state or last command |
| SPOTTER, VOL -, VOL +, AC COOLER/WARMER | numeric/level note line |
| BACK TO SPOT | dead until a spot is saved; note "TRY n" |
| TO THE RACE, SKIP, RESTART, GET OUT, RESET CAR, CLEAR PIT | dead (dim) when the sim state makes them impossible (rule 13): official session, no session, not in car |
| RIG, AC, OVERLAYS | already dot / temperature / count [code, guide] |

---

## 3. Our add-on screens

Facts [code plugin.html + keyart.js]: tiles are 96 px, drawn on one 768x384 canvas (8x4), sent as PNG per tile only when the picture changed; screens poll irdash; the intro runs at 12 FPS for 7.2 s; the font is Bahnschrift (condensed when available).

### 3.1 Common to all screens
- **Layout grid**: key = 96 px, 6-px gap implied by cell margins; regions span keys by `w x h` (a "banner" over 8x1). Keep: it reads like the top-screen cards.
- **Type sizes on a 96 px tile**: key words 22-38 px 600 weight, notes 12-20 px 400 [code]. Rule 5/2 floor: 20 px for any word on a key; notes below 16 px (12-13 px "LENGTH UNKNOWN", "CAMERA" 11 px in REPLAY) are decoration only, never information. Raise or drop them.
- **States** (code `STYLE`): `sel` gold (chosen), `go` green (start), `stop` red, `amber` (wait/warning), `on` dark tile + gold word (toggle on), `off` dark tile + faint word (toggle off), `dim` dead. Rule 8 says ON must be a filled colour, not a gold word on dark: `on` = gold text on dark tile is a weak cue next to `off` = grey text on dark tile (about 8.5:1 vs 3:1 contrast, still two cues: colour only). Proposal: `on` = gold fill (`sel`), `off` = outline only; use `sel` for "chosen" lists (radio) and `on` for toggles with an extra mark.
- **Press feedback**: every screen shows a press at once (held state `until`), then reconciles. Matches rules 9, 10. For irdash-offline the keys go grey after 3 ticks (15 s) [code]: shorten to 2 ticks and put "OFFLINE" in plain words; leave EXIT working.
- **EXIT** at (7,3): same red, same word, drawn by one function [code]. Keep; rename to BACK only after Peter's yes.
- **Dead window after page change** 0.8 s [code]: right; but at 12 FPS intro it is only 0.8 s: fine.
- **No sentence on any tile**: replace remaining "Wait a moment, this clears on its own." (offline screen) with "OFFLINE" and a rotating gold bar. [rule 27]

### 3.2 FRIENDS (also in code as "mode")
- Rows WHO / CAR / TRACK, wheel strength (Light/Medium/Full), START, in-car keys RESET CAR / NEXT DRIVER / GET OUT.
- Lists are one key per item, no typing (good, rule 24). Chosen = gold fill. The START key is green and the biggest (rule 28).
- Rule 22: START must not be reachable by accident: two-wide minimum, away from EXIT. Peter's version keeps START at the bottom area; keep.
- Add: a "READY" gold border around START when all three picks exist; dim START (`dim`) until then (rule 13), not hidden.
- Driver names on keys: 10-char limit; shrink 24 down to 12 px minimum only [code `s > 10`]: set a floor of 16 px and wrap to two lines instead (rule 2).

### 3.3 OVERLAYS
- One key per overlay (rows 1-2), presets row 3, row 4 drag mode / ALL OFF / delta bar / doctor / EXIT [code].
- Toggle look per rule 8: ON = gold fill and a small lit dot; OFF = dark outline. Today ON is gold word on dark: weak at arm's length, so fill it.
- A press shows at once (held for 4 s) and irdash confirms: correct. Add a "restarting overlays" amber note (rule 10) for the 1.5 s debounce so the user knows the app is restarting, not dead.
- ALL OFF: destructive-ish but reversible (presets): no confirm (rule 20); show "UNDO" in place of the key for 4 s after a press [proposal, not in code].

### 3.4 MY DRIVE / AI RACE
- Home: LAST DRIVE, RECENT, CARS, TRACKS, FAVOURITES; chosen car, track and layout; AI LEVEL LOW / MEDIUM / HIGH; big green START [code]. Lists are paged ("pick" view).
- Rules 27-28: the screen's chosen-car/track tiles show names in a 10-char ellipsis. Prefer short names from the vault list ("GT3 M4", "SEBRING").
- RANGE step key (25-50 / 50-75 / 75-100 / off) is a cycling key: show the current range as the word (rule 12).
- START: green; sub text "GT3 · SEBRING · MED" as a note line at >=16 px, not three words on one 96 px key.
- Back arrow in lists: BACK at the same cell every time (the cell of the first key that left), rule 15.
- Page indicator "1/3" as a tile text at >=20 px.

### 3.5 REPLAY
- Four rows: PHOTO, timeline (tap a fifth), SESSION, LIVE; transport; incident/car; camera/TV/HIDE UI [code].
- Gold = on / chosen / where you are (matches rule 11). The timeline across five keys: use a filled bar, not words, with the playhead as a gold key.
- Transport keys (REWIND, PLAY/PAUSE, FAST) become one-frame steps while paused [code]: the **glyph must change** (frame-step arrows), not only the word, because the same position meaning a different action is a hazard. [rule 4]
- Keys with 11-13 px captions (CAMERA label 11 px, "LENGTH UNKNOWN" 12 px): below the 16 px floor, make them 20 px words or remove.
- While driving every key is dimmed [code]: correct (rule 13).

### 3.6 SOUND, AC, RACES, CONFIRM (extra screens in layout.json)
- SOUND: one column per sound; the level on top, + and - below, MUTE at the bottom (red when muted) [code]: matches rule 17. Level as a big number at 34+ px. Presets RACE / CRUISE / NIGHT: selected = gold fill.
- AC: ON/OFF, temperature, mode, fan, presets, AUTO-COOL [code]. A press shows at once; the AC follows ~7 s later [code]: show "SENDING" amber on the key until the AC answers (rule 10, over 1 s), then "OK". The room temperature as one number at 38 px.
- RACES: lists with BACK / EXIT; the trash/disk line is a sentence at the top: replace with numbers ("62 GB FREE · 14 RACES") [rule 27].
- CONFIRM: see 2.3.

### 3.7 Startup animation (`play()` and `draw()`, 7.2 s)
Sequence [code]: 0-1 s gold hairline, 0.8-3.6 driver card ("4" outline, "D R I V E R", "PETER"), 3.8-6.4 green flag sweeps and ripples, "G R E E N" 4.8-6.6, fade. 12 FPS, time-based, sent as 32 PNGs per frame (about 380 images/s) [code]. Plays once per Windows start, on SHOWCASE; never while driving; any key press ends it [code].
By the rules:
- **Length**: 7.2 s is long for something seen on every Windows start; a hand-off (broadcast stinger) is 2-3 s. Proposed 3.5 s total: hairline 0.5, card 1.5, flag 1.0, settle 0.5. [convention; [unverified] no web source for stinger lengths]
- **Skippable**: yes, any key ends it [code]; make that visible? No: unnecessary text; keep.
- **Motion**: ease-out cubic only; no blur; the flag ripple amplitude (sag 10 px, `sin(x/70 - t*7)`) is fine; 12 FPS is the right ceiling for 32 PNG sends, but the add-on logs show whether frames drop [unverified]. Time-based loop skips frames instead of stretching: correct.
- **Brand**: black, one gold, then green for the flag; the green is the only saturated colour and is the sole decoration moment. Fine ("never cheesy"): drop the "G R E E N" spaced text (a sentence-ish decoration) or keep it only as the last frame. [ours, taste]
- **Accessibility**: no flashing faster than 3 Hz (WCAG 2.3.1 three flashes; [unverified: not read]); the sweep is a travelling gradient, not a flash; ok.
- **Return**: it switches back to the previous profile after 15 s at most and ends on the main page; the deaf window 0.8 s applies [code]. Good.

---

## 4. Sources

Read this session:
- Elgato Stream Deck SDK, "Keys" guide: states (max two, toggle on press), titles, `setTitle`/`setImage` precedence. https://docs.elgato.com/streamdeck/sdk/guides/keys
- Elgato SDK manifest reference: key image 72x72 and 144x144 (PNG/SVG/GIF), action icon 20/40 px white monochrome, title fields. https://docs.elgato.com/streamdeck/sdk/references/manifest
- Elgato "customize stream deck with icons" (key image 144 px, resize behaviour) via search result: https://www.elgato.com/us/en/explorer/products/stream-deck/customize-stream-deck-with-icons-and-icon-packs/
- Bitfocus Companion, button styling and feedbacks (feedbacks override style when a condition is true; no colour standard): https://companion.free/user-guide/beta/config/buttons/creating/button-styling/ and https://companion.free/user-guide/v5.0/config/buttons/creating/feedbacks
- Red = program, green = preview tally practice (community, vMix/Companion forum threads, not a standard): https://forums.vmix.com/posts/m80947-Stream-Deck---Multiple-Activators-Per-Button
- iRaceDeck (open source iRacing Stream Deck plugin): SDK broadcast over keystrokes, buttons blank off track, telemetry at 4 Hz. https://github.com/RCkanki/iracedeck
- W3C WCAG 2.2: Target Size Minimum 2.5.8 (24 px; 2.5.5 Enhanced 44 px): https://www.w3.org/WAI/WCAG22/Understanding/target-size-minimum.html
- W3C WCAG 2.2: Timing Adjustable 2.2.1: https://www.w3.org/WAI/WCAG22/Understanding/timing-adjustable.html
- Nielsen Norman Group, response-time limits (0.1 / 1 / 10 s): https://www.nngroup.com/articles/response-times-3-important-limits/
- Our code: `deck/layout.json`, `deck/keyart.js`, `deck-intro/plugin.html`, `dash/src/keymsg.cs`, `docs/USER-GUIDE.md`, `docs/rework/1000x/design-system.md`.

Searched, nothing usable (**unverified**): Elgato's key-design guidelines (404), SimHub's Stream Deck plugin key-state behaviour, Daniel Newman control decks (vendor says keys show true state; no detail), Lovely Dashboard phone dash, RaceLab companion, Garage 61, the official F1 game companion (no page read). WCAG 1.4.1, 2.3.1, 2.5.1 cited from memory, not fetched. Stream Deck XL key resolution (96 px) is from memory, not fetched.
