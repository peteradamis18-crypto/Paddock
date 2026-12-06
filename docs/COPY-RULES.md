# COPY RULES - every word Peter sees (AU-1, 2026-10-11)

Peter: "get rid of all the filler AI text ... everything needs to mean something or else omit." Applies to every
string on a screen: top-screen pages, iPhone app, Stream Deck add-on (key labels and screen texts), overlays Paddock
draws, Rig Doctor and notice lines. Not to docs or code comments. **If unsure: cut.**

## Allowed
- Short labels and titles (`PERSONAL BESTS`, `Race weekend`).
- Numbers with units (`79.549`, `104 fps`, `-0.21 s`).
- State words (`LIVE`, `OFF`, `INVALID`, `PIT`, `SAVED`) and button verbs (`KEEP`, `SHARE`, `MAKE VIDEO`).
- A colour key only where a colour has to be decoded, terse: `PURPLE BEST · GREEN SESSION · YELLOW SLOWER`.
- An error or status line ONLY when it names an action he must take or a fact he needs
  (`Phone: run tools\phone-allow.cmd`, `Get out of the car first`).
- A data note with real numbers if one line, factual, no "you" (`6 clean laps · spread ±0.18 s`).
- iRacing's own words (channel names and descriptions from the SDK, series and track names).

## Cut
- Greetings, pleasantries, encouragement (`Good morning, Peter.`, `Ready when you are`, `Get in when you are ready`).
- Sentences that address him: `you`, `your`, `yours`, `you're`, `when you are ready`.
- How a number is computed or where data comes from (`outline from your own telemetry`, `Two line crossings sampled
  10 times a second...`, `the curve explains 19 % of the spread`, `Surface = mean over...`). Precision rules live in
  docs, not on the glass.
- Captions that restate what the chart shows; hints and tips; instructions for obvious controls.
- Relative-time chatter (`last time here yesterday`), decorative quotes, idle lines, motivational text.
- Filler subtitles under buttons that repeat the button.
- Anything whose removal loses no information.
- AI tells: em-dash asides, `Here's`, `Let's`, `just`, `simply`, `quietly`, `by itself`, `automatically`,
  title-case taglines, three-item rhetorical lists, emoji, exclamation marks, `insight`, `journey`, `story`.

## Layout follows the cut
When text goes, the block closes up: no empty box, no orphan heading, no half-filled row. Keep every number and
every needed control.

## How it is enforced
`tests\copy-audit-test.ps1` (in `tests\run-all.ps1`) opens every screen in headless Chrome with real data, reads
the visible text, and also scans every text string in the served pages, the phone app and the add-on. It fails on:

| Pattern | Catches |
|---|---|
| `you`, `your`, `yours`, `you're`, `you've`, `you'll` | sentences addressing him |
| `good morning/afternoon/evening`, `ready when`, `when you are`, `welcome` | greetings |
| `just`, `simply`, `quietly`, `by itself`, `automatically`, `let's`, `here's`, `insight`, `journey`, `story` | AI tells |
| `!`, em dash, a spaced en dash or ` - ` between two words, emoji | punctuation tells (a lone `–` is the empty-value mark and stays) |
| `outline from`, `from your own`, `sampled`, `explains`, `is the mean`, `worked out from`, `last time here` | how-computed / chatter |
| `Â`, `Ã` | a broken character: raw UTF-8 in a `.cs` file is read as ANSI. In C# write `·`, `−`, `°` ..., never the character itself |

Dates are absolute (`Sat 10 Oct`), never `yesterday` / `3 days ago`. The test also decodes the server's JSON replies as UTF-8 and fails on a broken character.

## Generated preview lines (H-06)
Facts only, from the supplied event fields and the matching official RSS item. Source URL and absolute date are attached by Paddock, not by the model. No advice, no filler. The banned-pattern list above is run on the complete generated text; any match rejects the whole line. Do not add a generated-string exception to the audit.

Add a pattern here AND in the test when a new tell shows up. Exceptions are listed in the test with a reason
(iRacing's SDK channel descriptions; demo-only data).

## Rig Doctor, notices, errors
One line: what is wrong, then the action (`Phone: run tools\phone-allow.cmd`). No apology, no "please", no "try again
in a moment" unless a retry is the only action.

## Second pass: zero AI tell (2026-12-06)

Peter, 6 Dec: "a full de-slopify push for the copy and UI, ensure there is 0 AI tell". The first pass cut filler; this one removes
every habit that reads as a machine wrote it. **Paddock is not a person and does not chat.** It shows a fact, a number or the one
action to take, in the words a race engineer would use over the radio.

The surfaces now held to the table: every file under `dash\www` (the 1000x shell and pages, the v2 frames, the phone), the add-on
(`deck-intro\plugin.html`), every `dash\src\*.cs` string that is not a log line or code, irdeck's key lines (`Say(...)`, `TdWhy`,
the SayTable's third column in `src\keymsg.cs`), the `.cmd` windows in `tools\`, the YouTube words (`cuts.cs`, `words.cs`), what
the voice assistant says back (`voice.cs`), and the docs Peter reads (`docs\USER-GUIDE.md`, `docs\rework\NIGHT-*.md`).

### The second table (screens, lines, messages, spoken replies)
| Tell | Write instead |
|---|---|
| First person for Paddock: `I'll try again`, `I could not read`, `our own programs`, `let me` | the fact: `Trying again after 9 in the morning`, `Could not read the schedule in that PDF` |
| Addressing him on a screen or in a line: `your best lap`, `what you said`, `FINISH YOUR LAP` | impersonal: `the best lap`, `the commentary`, `FINISH THE LAP` (prose docs may say "you") |
| Reassurance and padding: `One moment`, `hang on`, `please`, `sorry`, `don't worry`, `great`, `nice`, `enjoy`, `got it`, `sure`, `absolutely`, `of course`, `all set` | nothing, or the fact |
| A question put to him: `Is it muted?` | the fact and the action: `MIC SILENT · CHECK MUTE`. The YES / NO screen's own two-word question (`SHUT DOWN?`) is the exception: the keys answer it |
| Ellipsis on a progress word: `SENDING…`, `Loading…`, `Reading your laps…`, `...` | the word alone: `SENDING`, `READING`, `LOADING` |
| Two sentences in one line; a full stop at the end of a one-line status, toast or key line | one clause; the fact, then ` · ` and the action (`NOT NOW · SESSION ON`). Prose keeps its punctuation: a YouTube description, the Doctor's evidence, a browser page, a spoken reply |
| Generic error text: `Something went wrong`, `An error occurred`, `Try again later`, `Please try again`, `Error:` | name what happened and what to press |
| Marketing and machine vocabulary: `seamless`, `effortless`, `elevate`, `delve`, `robust`, `leverage`, `streamline`, `comprehensive`, `tailored`, `curated`, `crafted`, `stunning`, `powerful`, `intelligent`, `smart`, `AI-powered`, `delight`, `at a glance`, `next level`, `game-changer`, `hassle-free`, `with ease`, `dive in`, `explore`, `discover`, `empower`, `personalised`, `ultimate`, `premium`, `exclusive`, `immersive`, `real-time`, `intuitive`, `experience`, `more than just`, `welcome to`, `unlock your` | the plain word, or nothing. `LIVE`, not real-time. The look is premium; the word never is |
| Hedges in a status: `it looks like`, `seems`, `appears to`, `might`, `possibly`, `probably`, `unfortunately`, `successfully` | what was measured (`SAVED`, not `Saved successfully`) |
| Label prefixes: `Note:`, `Tip:`, `Pro tip`, `Remember:`, `Important:`, `Warning:`, `FYI` | the line itself |
| `etc.`, `and so on`, `and more`; a rounding word before a number (`about 2 min`) on a screen | the list, or the number |
| A spaced hyphen as a dash between words (`Spot saved - tries are timed`), an em dash, three dots | ` · ` between a fact and a note, `:` before a reason |
| Title Case on a label or line (`Where Time Went`) | the house style: CAPS for a label, a state, a key; sentence case for a word or a line (`Leader`, `Gap to winner`). Proper names keep theirs (Road America, Stream Deck) |
| Paddock naming itself on its own screens (`Paddock cannot tell yet`) | the thing: `the dashboard`, `this PC`; on a browser page or a `.cmd` window, once, `Paddock` is right |

Rulings made on this pass:
- REVIEW's cause and try-this lines are impersonal: `Braked 14 m earlier than the best lap`, `Brake later: at the best lap's braking point`.
  A corner and a number on every card stays the rule (`tests\review-test.ps1`).
- The voice assistant's `say` (at most 12 words, spoken back) is the fact or the action in plain words: never `Sure`, `Okay`, `Got it`,
  `Absolutely`, `Of course`, never `I`, never an exclamation. The prompt says so and `voice.cs` strips an opener that slips through.
- The YouTube words a model may rewrite (`words.cs`, `docs\youtube-words.md`) are refused on any word of the second table too.
- `DAMAGE ?` on the AI RACE key (the damage switch could not be read) becomes `DAMAGE · NOT READ`.
- Windows' own names (`Ultimate performance`, time zone ids, performance counters), iRacing's names (series, SDK channel descriptions)
  and SimHub's profile name are data, not Paddock's words: exempt, each with its reason in the test.

### Docs he reads (`USER-GUIDE.md`, `NIGHT-*.md`)
Prose, so sentences and "you" are right. Cut: em dashes; `simply`, `just` as a minimiser (`it just gets you in`; `just before` is a
time and stays), `ensure`, `note that`, `importantly`, `it's worth`, `in short`, `in other words`, `that said`, `keep in mind`,
`make sure`, `be sure to`, `feel free`, `not only`, `this means`, `in summary`, `overall,`, `here's`, `let's`, `basically`,
`essentially`, `actually`, `of course`, `obviously`, `clearly`, `notably`, `pro tip`, `did you know`, `etc.`; `Note:` / `Tip:` /
`Important:` prefixes; exclamation marks (his own `Thanks!` chat line excepted); emoji; ellipses; a heading that asks a question.
Bold key names with a colon (`**DISK FULL:** only when...`) are the guide's table style and stay.

### How it is enforced now
`tests\copy-audit-test.ps1` section 2 reads every surface above against both tables (hard hits fail); its `-SourceOnly` run reads
files only and can run any time, even while the sim is open. 2c holds the add-on's keys to words. 2d reads the docs with the prose
table. The `.cmd` echo lines are read with the first table. A soft list (`tests\last\copy-audit-soft.txt`: Title Case, two sentences,
Paddock naming itself, a line ending in a full stop) is written for a reader's judgment and never fails the run. Exact strings that
are right as they are sit in `$allowExact` with a reason each.
