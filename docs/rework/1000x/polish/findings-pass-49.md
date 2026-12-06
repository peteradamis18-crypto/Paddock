# Findings pass 49 (2026-12-05 19:51, PC clock): review of wave 58 before its merge

Reviewer: Opus, read-only, on the branch (the suites could not run: the sim was on). No blocker for tomorrow's share.

1. **SHARE LAST RACE can vanish after his official race** (plugin.html:1914-1915 hides the race when end < close − 15 min; `end` is when he left the car; simClosedMs is the last session end or sim close): watching the replay for over 15 minutes, or a Test Drive after the race, hides the key for good. Fix: apply the rule only while the close is recent (under 5 min), the old 3-hour rule otherwise. XS. PLAUSIBLE.
2. **The highlights key never says SHARE** (plugin.html:2178: HIGHLIGHTS over 2:46 on an action key; a second gold key beside SHARE TALK breaks the one-gold-key rule). Fix: SHARE over HIGHLIGHTS; gold only when SHARE TALK is not. XS. CONFIRMED.
3. The REVIEW page can flash READING LAPS again (review.cs:230 clears the whole memo before the rebuild; /api/review?id=last answers 202 until it finishes). Fix: keep the memo, queue a job that calls BuildNow(pick). S. PLAUSIBLE.
4. The rebuild can never happen when he stays in the sim over 30 minutes after the race (WaitsForVideo false → the review saved to disk without incidents; SessionFileLanded clears memory only). Fix: also delete the newest race's cache file when its JSON has "incidents":null. S. PLAUSIBLE (older bug).
5. The sponsor trim misses "presented by" and "By" (official.cs:1255, case-sensitive). Fix: `(?i)\s+(?:presented\s+)?by\s+.*$`. XS.

Right: SessionFileLanded fires once per official event and only for a Race; no two builds at once (one Jobs worker, duplicates dropped, memo locked, temp-then-move save); PaceRows picks up the new disk file; simClosedMs in epoch ms on both sides, a missing field falls back to the 3-hour rule; the open card's layout has no collisions (SHARE 0, DELETE 1, WATCH 2, KEEP 3, highlights 4, link 5, TALK 6, SHARE TALK 7; message key 0-5 row 3, BACK 6,3, EXIT 7,3); the press sends raceshare <id>:h as races.js does; version 1.17.14 and no syntax slip; every new string caps, ≤ 5 words; the old sentences are gone from dash/src, dash/www and deck-intro; voice never reads the share answer; the paused upload resumes from YouTube's offset and is never cut or uploaded twice; the full series name reaches the full-race share too; C# 5; no log lines in loops.

## Lead's rulings
- All five back to the W58 builder on its branch before the merge (sent 2026-12-05 19:51).
