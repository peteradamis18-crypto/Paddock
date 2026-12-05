# Findings pass 41 (2026-12-05 16:48, PC clock): label parity on the phone, the deck and the YouTube text

Finder: Sonnet, read-only (code; two GETs of /api/library: the live rows carried no official / ai / sof / series yet, so nothing is checked on live data). Wave 46 taught the top screen OFFICIAL · GR86 CUP · SOF 1450, AI RACE / RACE, iR EST, 4x / 17 and FROM P20; the other surfaces lag.

| Fact | Top screen | Phone | Deck | YouTube text |
|---|---|---|---|---|
| OFFICIAL · series | yes (raceKind) | no (kind(m.type) says Race) | no (RACES open card says RACE) | no (Facts.Series = "") |
| AI RACE vs RACE | yes | partly (list rows only) | no | no |
| SOF | yes | no | no | no |
| 4x / 17 | yes | 4x only | n/a | "4x incidents" |
| iR EST | yes | yes (shared Fmt) | not shown | "iRating about +18 (estimated)", right |
| FROM P20 | yes | yes (Fmt.result) | no, ▲19 | "P1 from P20" in template 2 only |

1. **The phone's debrief drops the new facts** (S): Fmt.result is fed {finish, field, start, inc, ir} only at phone/app.js:677 (REVIEW), :630 and :680 (the debrief fallback), though /api/review session.result (review.cs:1059) carries incLimit, official, ai, sof, series and /api/debrief result all but series; resultHtml (:974) already draws every part. Fix: pass incLimit, official and sof at the three calls.
2. **The phone calls an official race "Race"** (XS): the card label at app.js:625 is kind(m.type), the Result label at :630, :677, :680 is the fixed word. Fix: Fmt.raceKind(d.rv.session.result) when the review is ready, kind() otherwise.
3. **The deck's REVIEW key 0 says ▲19 where the top screen says FROM P20** (XS): rvResult (plugin.html:2191-2196) takes start − finish with no start-equals-field rule. Fix: when st === field, sub FROM P<st> (8 characters at the note floor); pass field through (s.result.field is in /api/review).
4. **The deck says nothing about OFFICIAL or SOF** (S): review row 0 has free keys 3-5 (plugin.html:2330-2333). Fix: key 3 OFFICIAL over SOF 1450, or AI RACE, 16 px, from s.result.official / sof / ai; never on key 0 (OFFICIAL · P12 / 20 does not fit at 24-34 px).
5. **The RACES open card says RACE for every race** (XS): plugin.html:2138 raceShortType(race.type) || 'RACE'. Fix: race.official ? OFFICIAL : race.ai ? AI RACE : RACE (KindJson already adds the keys, library.cs:1015, 1050); the list card stays P12 with no word. A race not yet reviewed shows plain RACE: the review must run right after the race.
6. **The YouTube text never names the series, OFFICIAL, SOF or AI** (M): FactsOf sets f.Series = "" (library.cs:1224); Facts (cuts.cs:31-47) has no Official, Ai, Sof; highlights.cs:340 fills IrChange from the same res where official, ai, sof sit. Fix: Official, Ai, Sof, Series in Facts (Series from Official.SeriesLabelFor, review.cs:828), About line 2 "· OFFICIAL · Toyota GR86 Cup · SOF 1450 · 20 cars" or "· AI race", the series in Tags; the titles' series slot (cuts.cs:210, 216, 220) fills itself. Today a real race and an AI race read the same on YouTube.
7. **"4x incidents" without the limit** (XS): cuts.cs:323. Fix: "4x of 17 incidents" when the limit is known.
8. The old `iR +18` form survives only in comments (phone/app.js:629, :973): nothing prints it as fact.

Right: iR EST and FROM P20 reach the phone through the shared Fmt; the ?v=ph4 URLs are not cached forever (the cache rule matches numeric v only); /api/library rows carry start, finish, field and inc so the deck needs no new route; rvDrives and the abandoned handling match the top screen; the YouTube iRating line says estimated with no span.

## Lead's rulings
- W51 (Sonnet, M; dash/www/phone/app.js, deck-intro/plugin.html (1.17.12), dash/src/cuts.cs, library.cs, highlights.cs, review.cs): items 1-7.
