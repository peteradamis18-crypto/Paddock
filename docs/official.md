# Official racing schedule

Paddock reads iRacing's published season schedule so HOME / OFFICIAL can show weeks and cadence. It never registers, never writes iRacing's files, and never invents a start time.

## Source

- Season page: `https://www.iracing.com/seasons/2026-s4/` (or another `https://www.iracing.com/seasons/20xx-sN/` URL Peter puts in `data\official\profile.ini` as `scheduleurl`).
- If that page links to an iRacing `.pdf`, that PDF is the schedule.
- If there is no PDF link, the page's own HTML season table is parsed for the same fields (series, cars, week, track, cadence).
- No default URL. No download unless `autodownload=yes` in `profile.ini`. At most once per 24 hours. Never while the sim is busy. Cached under `data\official\source-cache\` (`season.pdf` / `season.html` / `asof.txt` with source URL and UTC `asOf`).
- 2027 Season 1 is not published: state is `not published`. A prior season is not treated as current.
- W49: once the loaded season's last week has gone (`season.over`), a pinned season page is read as the next season's page (2026 Season 4 -> `/seasons/2027-s1/`), and once that season is loaded as its own page, never an older one. Only with `autodownload=yes`; the once-a-day and never-in-a-session rules stay; `profile.ini` is not changed.

## Loading a season PDF that is already on this PC (W49, no download)

- `GET /official/import` loads the newest `*.pdf` in `Downloads` or `data\official` whose name looks like a season schedule (`season`, `schedule`, `2027-s1`), saved after the schedule now loaded. `?name=<file>.pdf` names one file in those two folders (a file name only, no path).
- Answers: `LOADED` (200, with the file and the season it parsed), `NO PDF` (404), `BAD NAME` (400), `NOT A SEASON PDF` (422: not a PDF or not a schedule; that file is not offered again), `NOT WHILE DRIVING` (409, a session is on). It needs the `X-Paddock` header like every route that changes something.
- HOME's LOAD button (NEW SEASON · LOAD) and the Rig Doctor's SCHEDULE OLD fix run the same import. The Doctor's own check loads a found PDF by itself; with none it asks nothing and FIX answers NOT FIXED · NO PDF.
- Before an import the current `season.json` is kept as `season-<season>.json` (`season-2026s4.json`). REVIEW and RACES name a race's series from every kept season; when two series fit one race, the one in `mine.txt` wins.
- `mine.txt` keeps his series by key. When none of its keys is in a new schedule (a renamed series), the one-car series with his car counts as his (the open one before a Fixed twin), logged once.
- `/official` adds `status` (`race`, `track`, `off`, `over`, `other`), `statusTrack` (the unowned track of his series' week) and `pdf` (the season PDF found while the season is over). `/official/race` adds `over` (the deck's OFFICIAL key says NEW SEASON).

## Use terms

iRacing's public season pages and PDFs are used only on this PC, for Peter, to display the published weeks and cadence. Paddock does not republish the PDF, does not scrape behind login, and does not use third-party calendars to fill missing iRacing data.

Fixtures in `data\official\fixtures\` are minimum text for tests (2026 S4 shape; 2027 S1 absent page). They are not a substitute for iRacing's file.

`official=0` in `dash\irdash.ini` keeps the live feature off until it is switched on after tests.

## Real-world calendars (H-05)

Published session times for the next 7 local days, cached in `data\official\realworld.json` with `asOf`. TBC when the source has no time. No live request until Peter says yes for that URL. Never while the sim is busy. `official=0` does not authorise these requests.

| Source | URL | Terms |
|---|---|---|
| F1 (Jolpica / OpenF1) | https://api.jolpi.ca/ergast/f1/current.json | Public, no key. Session times shown only on this PC. |
| IMSA | https://www.imsa.com/schedule/ | Public calendar page. Personal local display of published times. |
| FIA WEC | https://www.fiawec.com/en/calendar | Public calendar page. Personal local display of published times. |
| GT World Challenge Europe | https://www.gt-world-challenge-europe.com/calendar | Public calendar page. Personal local display of published times. |

TheSportsDB is not used (key + third-party logos). No logos or stand-in art.
