# Findings pass 39 (2026-12-05 16:05, PC clock): the season rollover and the weeks around it

Finder: Sonnet, read-only (code and data\official\*.json; no GET, no download). Date correction: the off week ("week 13") is 8 to 14 Dec, not 16 to 21: of the 151 series in season.json, 131 end at week 12 (starts 2026-12-01), three carry a week 13 (start 2026-12-08) and the GR86 Cup is not one of them; the code's season end is 15 Dec 00:00 UTC (official.cs ~875) = Mon 14 Dec 19:00 ET; 2027 Season 1 then probably starts Tue 15 Dec (inferred, not checked).

| Date (ET) | HOME hero | OFFICIAL key | Right? |
|---|---|---|---|
| to Mon 7 Dec 18:45 | GR86 countdown at :15 and :45, Road America | countdown in the last hour | yes |
| Mon 7 Dec 19:00 on | NEXT with a NO RACE THIS WEEK row | plain OFFICIAL | wording off (2) |
| 8 to 14 Dec | the same (the three week-13 series have no race he can enter) | plain OFFICIAL | the same |
| from Mon 14 Dec 19:00, incl. 16 Dec 18:05 | the same, though the JSON now says season.over:true | plain OFFICIAL | wrong: nothing reads `over` |
| to 29 Dec with no import | the same; never a "new season" word | plain OFFICIAL | wrong, and nothing prompts Peter |

RIG shows nothing about the schedule on any of these days; the Doctor has no official check.

1. **A new season cannot get in** (Peter's call on the download). ImportFile (official.cs:298) has no caller; the "/official/import?name=" route named in the header comment does not exist (Route has /official, /refresh, /owned, /race only, 174-188); ImportPath is called only from tests; S4 was a manual import from a forum CDN link. The only live path is FetchIfAllowed (official.cs:389): needs autodownload=yes and a scheduleurl; the profile has autodownload=no and an empty URL; FindSeasonPdfHref accepts iracing.com .pdf hrefs only (officialcore.cs:227) and docs/official.md pins /seasons/2026-s4/, so even a one-time yes stops at the first rollover. Fix: when season.over and he has said yes, derive the next season's page (20xx-sN) from the current season name; and an irdash route plus one OFFICIAL-screen button / Doctor FIX that runs ImportFile on the newest season *.pdf in Downloads or data\official (no download). S.
2. **Nothing says the season is over.** season.over and season.ends are written (official.cs ~876) and read nowhere; HOME says NO RACE THIS WEEK (home.js:349) in week 13 and forever after 15 Dec. Fix: while over, HOME says SEASON OVER · NEW SEASON SOON (or NEW SEASON · LOAD with the import button when a PDF is found); the OFFICIAL key's face says NEW SEASON when over and no race is within the hour; RIG gets one Doctor line SCHEDULE OLD with the same FIX. S.
3. **Week 13 is an off week for him** (the two enterable week-13 rows are a Homestead he does not own and a NASCAR car he does not have): the label should say OFF WEEK · NO RACE, not NO RACE THIS WEEK. XS.
4. **A track he does not own looks like no race.** Blocked returns "track" (officialcore.cs:681-688) and the week is skipped; the counts go only to left.noTrack and nothing shows them. Fix: HOME says TRACK NOT OWNED · <track> for his series' week. S.
5. **HOME counts down to a series that is not his.** races() always adds o.next even when nextMine is false (home.js:312-314) and officialSoon then gives the gold OFFICIAL · 7 MIN button for that race (home.js:150); the deck key stays plain (DrivePick requires His). Hits an unowned-track week or a renamed series. Fix: the fallback is a plain NEXT row, no hero, no button. S.
6. **A renamed series loses his key.** mine.txt holds one key (toyotagr86cupbysimagic) and only grows; a new name ("Toyota GR86 Cup") matches nothing until he races it. Fix: when no saved key matches the new schedule, match by the one-car series that has his car. S.
7. **Past races lose their series label.** ImportBytes overwrites season.json with no archive; SeriesLabelFor (official.cs:997) then finds no week for S4 dates. Fix: archive season-2026s4.json first and match against all kept seasons. XS.
8. **Two series with the GR86 at the same track in one week**: SeriesLabelFor returns "" when the match is not exactly one; the same ambiguity adds both keys to mine.txt. Fix: prefer the key in mine.txt. XS.

Right: slot times are UTC (Project, officialcore.cs:509) and the countdown is absolute (CountdownSeconds); nothing assumes Eastern; weeks come from the PDF's Tuesday date as UTC; the countdown stops at the last slot (no phantom race); a stale or empty schedule never invents a start; download consent is enforced once a day and never in a session (official.cs:389-398); mine.txt survives a season change while the name holds.

Needs Peter: a yes to Paddock downloading iRacing's season schedule PDF by itself (autodownload=yes), else he downloads the PDF himself each season and presses LOAD; a purchase if a new GR86 Cup track is not owned (Paddock only names it).

## Lead's rulings
- W49 (Opus, M, one builder: dash/src/official.cs, officialcore.cs, doctor.cs, dash/www/app/pages/home.js, rig.js, deck face): items 1 (the no-download parts and the next-season URL derivation behind autodownload=yes), 2, 3, 4, 5, 6, 7, 8. Must be live before Mon 7 Dec 19:00 ET.
- The download yes is put to Peter once (box and NIGHT list).
