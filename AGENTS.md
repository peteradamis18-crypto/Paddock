# AGENTS.md — rules for every coding agent on PADDOCK (Grok Build, Claude, anyone)

You are working on **PADDOCK**, Peter's iRacing sim-rig software (folder `iRacingDeck`). Read, in this order, before
touching anything:
1. `CLAUDE.md` — the rig, the parts, the build commands and the **non-negotiable rules** (they apply to you exactly as
   written; "Claude" there means "any agent").
2. `docs/ROADMAP.md` — the master plan: what exists, what is half-built, every feature, the phases, the decisions.
3. `docs/TASKS.md` — the task cards. **You do exactly ONE card per session** (the one named in your prompt).
4. The detailed spec section(s) your card points to (mostly `docs/SPEC-next.md`), and the existing code you will touch.

## Who it's for
Peter is disabled. Everything must be automatic or one press on the Stream Deck (or a wheel button). He must **never
have to think**: one obvious button per screen, plain words, big targets, sensible defaults, no settings to configure,
no questions the system can answer itself. The look is premium black/gold broadcast style — never cheesy, no emoji,
no gimmicks. User-facing text is plain English.

## Hard safety rules (short version of CLAUDE.md — the full text wins)
- **Never act while Peter is driving or about to.** Check `irdeck-cli.exe state` (onTrack/telemetry) and use
  `tests\guard.ps1` (`Assert-RigFree`, `-NeedAway` for anything that starts the sim or clicks in the iRacing app).
  No clicks, keys, focus changes, app restarts, deploys or popups during a session.
- **Never write iRacing's own files** (`Documents\iRacing\*.ini`, `controls.cfg`, the install folder) — read-only.
  If a feature needs an iRacing setting changed, stop and write the exact request in your report.
- **No downloads, installs, accounts, credentials, paid APIs** unless your card says Peter already approved that exact
  item. Never enter or store passwords/tokens. Never change Windows or security settings (prepare a one-click `.cmd`
  + UNDO in `tools\` instead). Never bypass the Simucube / Control Box torque-off or e-stop.
- **Packaged-app redirect:** start GUI apps and installers through `explorer.exe` (see CLAUDE.md rule 3).
- **iRacing UI automation:** verify the page/dialog before every click; never type outside a verified field.
- **Deck add-on and MAIN page:** never run `deck-intro\install.ps1`, `tools\addon-update.ps1`, `build-deck.ps1` or
  `tools\deck-refresh.ps1` yourself — the lead batches these (the add-on installs itself, no click). Write the exact
  change in your report.
- **Deploying irdash:** only `dash\build.ps1` (it refuses while unsafe — exit 2 means "not now, try later").
  Never kill irdash, irdashies, CrewChief or Stream Deck by hand.
- **Work while he races is fine** (edit code, compile with `-NoDeploy`, offline tests on OLD .ibt files) at BelowNormal
  priority, ≤ 2 cores, downloads throttled. Everything live waits until `state` shows `sim=False`.
- No `find`, recursive `grep`/`rg`, or file sweeps over the repo at normal priority while the sim runs (2026-12-04: an agent's `find`
  took 89-96 % of a core through four of Peter's drives, fps down to 95). Run such sweeps when `state` shows `sim=False`, or at
  BelowNormal priority on at most 2 cores.

## How to work (cheap, focused, verifiable)
- For new work, read `docs/QUALITY-GATES.md` and the relevant role playbook in `docs/skills/`.
  A card's `done` status is not a release gate: record contract, engineering, visual and real-rig evidence separately.
  A builder may leave live evidence pending; only the lead can call a feature shipped after that check.
- One card = one session. Stay inside the card's **Files** list; if you must touch another file, keep it to the
  smallest edit, re-read it right before editing (other agents may have changed it) and list it in your report.
- C# 5 only (Windows' own csc): no `$"..."`, `?.`, `nameof`, expression-bodied members, `out var`. No NuGet, no
  frameworks, no npm. Web pages are plain HTML/CSS/JS served by irdash from `dash\www\v2`.
- Match the code around you: short comments that say *why*, plain names, logs in `irdeck.log` / `dash\irdash.log`
  style.
- **Tests are the definition of done.** Every card has a gate. Write or extend a PowerShell test in `tests\` (dot-source
  `tests\guard.ps1`, `Assert-RigFree` at the start, `Section '...'` before each part, `ok`/`FAIL` lines, pictures to
  `tests\shots\`). Run it. Never claim something works without a test result or a screenshot you looked at.
- Compile check: `powershell -ExecutionPolicy Bypass -File dash\build.ps1 -NoDeploy` and, for irdeck,
  `build-irdeck.ps1` (it updates `keys\*.exe` — only when the rig is free).
- Don't refactor what your card doesn't ask for. Don't delete files you didn't create (move to `backup\` instead).
- If you are blocked (needs Peter, needs a download, a rule would be broken), stop and say so in the report.

## Your final report (always, short)
Write it to `docs\tasks\log\<card-id>.md` AND print the same as your last message:
```
CARD: <id> <title>
RESULT: done | partly done | blocked
GATE: <the gate> -> passed / failed (test name: N ok, M FAIL)
FILES: <every file you changed or created>
NEEDS PETER: <none, or the exact one-line request>
NEEDS LEAD: <deck/add-on changes, deploys refused, follow-ups>
NOTES: <max 8 lines: surprises, risks, what the next card should know>
```
Then tick the card's status line in `docs/TASKS.md` (`Status: done YYYY-MM-DD` or `partly: ...`).

## Premium visuals rule (Peter, 2026-10-11 - non-negotiable)
- Cars, liveries, drivers, tracks and logos are shown ONLY with real assets: iRacing's own official images or pictures
  captured inside iRacing (replay camera, UI hidden). Never drawings, clip-art, generic silhouettes or stand-ins.
- No real asset available = clean typography only, and write in NEEDS PETER what is needed. Do not improvise.
- Any new visual element: picture side by side with a reference product (iRacing UI, F1 TV, Pi Toolbox), an independent
  critique "would this ship in a premium product?", and the lead's look - before it goes live on Peter's screens.

## Builder rules as briefed in waves 21 to 39 (2026-12-04 and 05)
You work in your own git worktree on your own branch. The lead merges. These rules came from real mistakes.
- **Merge main first:** `git merge --ff-only main` (else `git merge main`). Plain arguments in git commands; the sandbox refuses `$(...)`.
- **Your commit message file lives in your own worktree folder,** never in the shared scratchpad or Temp. A builder once committed
  another card's message from the shared folder. Write it fresh, no BOM (a Bash heredoc), start it with the card id (`W40-A: ...`),
  end it with the Co-Authored-By line you were given, commit with `git -c user.name=... -c user.email=... commit -F <file>`, and check
  it with `git log -1`. Do not merge or push.
- **Read every FINAL line yourself** (`NN ok, M FAIL`) of every suite you run. Do not wait on a notice, and do not report green from
  a run you did not read. One builder reported suites whose final lines he never read; the lead ran them again.
- **Never write under `Documents\iRacing`, not even a probe file** (rule 2 of CLAUDE.md). Read folder attributes and access rules instead.
- **Never act on the PC:** do not run `irdeck.exe`, `irdeck-cli.exe` (not even `state`), `keys\*.exe`, `build-irdeck.ps1`,
  `build-deck.ps1`, `tools\deck-refresh.ps1`, `tools\addon-update.ps1` or any `tools\*.ps1` that touches an app. Do not start, stop, move
  or click an app or window, and send no keys. The live irdash (`http://127.0.0.1:8199`) is GET only: no `/api/do`, no POST.
  Set `PADDOCK_TEST=1` and `PADDOCK_KEYMSG_OFF=1` in every test runner. Never run `tests\keys-test.ps1`.
- **A worktree lacks the key exes and `data\`.** Suites that need them (`deck-screens`, `deck-behaviour`, the other deck suites) cannot
  run in your worktree, and from a worktree the guard refuses live suites (`NOT RUN: worktree`). Run what you can (`-NoCli` where a suite
  has it), say in the report what you could not run, and the lead runs the rest with the exes copied in. Never commit exes, logs, pictures or keys.
- **C# 5 only** (no `$"..."`, `?.`, `nameof`, expression bodies, `out var`).
- **Words on screens are labels:** caps, no sentence, at most 5 words, `·` between parts (`WAITING · PC IN USE`). `keymsg-test`,
  `copy-lint` and `guide-lint` check this. Use iRacing's lower-case x for incidents (`8x`).
- **PowerShell 5.1 tests:** read a refused request's body from `$_.ErrorDetails.Message` (see `Http` in `tests\phone-test.ps1`).
- **Docs:** plain English, short sentences, no em dash, keep `git diff --stat` small. Bug in a doc you cannot resolve from the source:
  list it in the report with its line.
- **Report in under 250 words:** what changed (files, headings), anything you could not do, the suite counts verbatim, branch and commit hash.
