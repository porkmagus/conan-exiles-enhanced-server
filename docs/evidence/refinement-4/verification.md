# Refinement IV: operational aesthetics

2026-12-15. Baseline: `main` `514c2cd`, published as `:wine-20261215-514c2cd` (`sha256:d4c8381446f4…`).
Candidate: branch `porkmagus/HamCult-Refinement-IV` (`6f9d30b`), not merged, not published. The
real-game captures come from local builds whose banners read `image 27c9293` and `image 4cad099`. Those
were earlier versions of `6f9d30b`, replaced by amending before the push. `4cad099` has the image scripts
of `6f9d30b`. `27c9293` differs only in the two missing-mod summary lines of `start.sh`, which only
scenario 5 prints, and scenario 5 was captured from `4cad099`.

All runs were on server2 (4 CPUs, 15 GiB, Docker 29). Each used folders and containers of its own (`cee-r4-*`),
no published ports, a new world, and mods `3722388367` and `3720904511`. No production server, world,
credential or mod list was used. The test RCON password appears in none of the captured logs.

Transcripts: [captures.md](captures.md) (plain output, before and after, seven scenarios). The owner's
review page renders the captured terminal bytes (truecolor and 256 colours) next to the plain output. It is
a rendering of real output, not a terminal screenshot.

## Design

| Element | Before | After |
|---|---|---|
| Accent | Banner amber `#D6A64C`, tags cyan | HamCult hot pink `#E34C86` (from `reference/hamcult.webp`): truecolor `38;2;227;76;134`, 256-colour `38;5;168`, basic magenta `35` |
| Banner | Asset in amber, then plain title and runtime | Asset in the accent, unchanged bytes; title bold accent; runtime line dim, now ending in `image <commit>` |
| Tags | Cyan phases, green OK, yellow WARN, red ERROR | Accent phases (`INIT UPDATE MODS BACKUP START STOP RESTART`), green `OK` and `READY`, yellow `WARN`, red `ERROR`, plain `INFO` |
| Plain output | Fixed labels, no colour | The same: no terminal, `NO_COLOR` or `TERM=dumb` gives plain text. No carriage return, no cursor movement, no animation |
| Step results | Mixed forms (`(90 s, 3944 MB downloaded)`, `2/2 mod(s) ready: 0 unchanged, …`) | One form, `<what> · <facts> · <seconds> s`; zero counts left out; `1 mod`, `2 mods` |

The asset is still printed whole and byte for byte, which the smoke test checks. Its colour on a terminal
changes from amber to pink. The approved banner is the asset, and its bytes do not change. The recolour
still changes how the banner looks on a terminal, so it needs the owner's approval (see the gate).

## Lifecycle coverage

| Phase | What the log says now | Scenario |
|---|---|---|
| Identity and runtime | `Ubuntu 26.04.1 LTS · x86_64 · wine-11.0 · image 27c9293`. The commit is the end of the dated tag | all |
| Configuration and permissions | `Checking file ownership for PUID 1000 and PGID 1000`. Wrong ports and unwritable files: the refinement III errors | 6 |
| Steam check | `Checking Steam for server updates (app 443030, Windows build)`, then `up to date · 3944 MB downloaded · 94 s` or `· nothing to download ·` | 1, 2 |
| Download progress | DepotDownloader's own percent for the current depot, every 30 s; without one, `still working · 30 s`. No total percent and no ETA, because DepotDownloader gives neither | 1, 4 |
| Mods | Each download says why: `new`, `updated on Steam`, `files missing or changed`, or `Steam gave no update time`. The total gives unchanged, downloaded, kept and missing | 1, 3, 4, 5 |
| Backup | `[BACKUP]` before it, then `World backed up · <path> · <size> · <time>` | 3 |
| Launch | `Launching · game ports 7777-7778, query 27015, RCON 25575 · map ConanSandbox · 40 players` | all |
| Readiness | `Server is up after 81 s: it answers Steam queries on port 27015` | all |
| RCON | With `RCON_PASSWORD`, one line after `[READY]`: `RCON answers on port 25575`, or after 60 s `RCON does not answer …; restarts cannot warn players`. It uses the same `rcon listplayers` call the watchdog uses | 1, 7 |
| Restart warning | New: `A mod has an update on Steam; restarting in 2 minutes, with warnings in game` when the countdown starts. Before, the log said nothing until the restart | 7 |
| Stop | `Stopping: the server saves the world first`, then `World saved; server stopped · 6 s`, or a warning that the save was not confirmed (forced, or ended without the log saying so) | all |
| Failure and retry | The refinement III errors and ways forward, then `Trying again in 1 minute` | 5, 6 |

Phase times are on each step's result line. A separate startup summary was **rejected**: `[READY]` gives
the total time, and each step already has its own result line, so a summary block would repeat them.

## Findings during the work

1. **RCON line after the stop** (found in the real capture, fixed). When a stop came within seconds of
   `[READY]`, the RCON check could answer while the server was saving and print its line under `[STOP]`.
   Now the stop ends the check. The stop-while-running test now uses a stand-in `rcon` that answers only
   once the stop has begun, and a stand-in game that takes 1 s to save. On the image without the fix that
   test fails with `[ OK ] RCON answers` between `[STOP]` and the save; with the fix it passes.
2. **Launch line too long.** The first wording was 124 characters. The longest wrapper line is now 98
   characters (before: 97).
3. **Missing-mod wording.** `· 3 s. Missing: 1` put the list after the time; now it reads `· missing: 1`.
4. **`Terminated` after a stop.** This is in both images. util-linux `su` prints the name of the signal
   that ended its child, and the game is ended by SIGTERM after its save is confirmed. Removing the line
   would mean replacing `su`, which changes how a stop reaches the game during a download, so it is kept.
5. **`[RESTART]` is 9 characters**, one more than the label column, so its message starts one column later.
   This was already so before. It is kept because renaming the tag would change a public label.
6. **Carriage returns.** The Windows game's own lines end in CR under Wine, in both images. The wrapper writes
   none: 0 wrapper lines contain a CR, and plain logs contain 0 escape bytes.
7. **RCON password on a command line.** The RCON check passes the password to `rcon` as an argument, as the
   watchdog already did. It is visible to `ps` inside the container, but never logged.

## Tests

| Check | Result |
|---|---|
| ShellCheck 0.12.0, `--severity=warning` | OK |
| Compose renders | OK |
| Smoke, native and wine | OK. New: identity line; colour matrix by real TTY (`docker run -t`): truecolor → `38;2;227;76;134`, `xterm-256color` → `38;5;168`, `xterm` → `35`, plus green `[ OK ]`; `NO_COLOR=1` and `TERM=dumb` → no escape bytes |
| Smoke, negative control | The new smoke fails on the published image: first at the identity line, and with that check skipped, at the truecolor accent |
| Lifecycle | Head: 44/44 native, 45/45 wine. Before that, twice per variant on an idle host from `bedf25b`, which has the earlier launch-line and missing-mod wording |
| Lifecycle under load | While the real game ran on the same host, `stop-while-downloading` failed once and `stop-while-checking-owners` twice (one run reported `no such object` from Docker). None failed on an idle host |

Terminals and viewers:

| Viewer | Evidence | Result |
|---|---|---|
| Truecolor terminal | Real game, `docker run -t`, `COLORTERM=truecolor` | Accent, green, dim as designed |
| 256-colour terminal | Real game, `docker run -t`, `TERM=xterm-256color` | `38;5;168` accent |
| 16-colour, `NO_COLOR`, `TERM=dumb` | Smoke, real TTY | Magenta; none; none |
| `docker logs`, `docker compose logs` | Real game, seven scenarios | Plain, 0 escape bytes. The Compose file sets no TTY |
| Narrow viewport | Line lengths | At most 98 characters. Lines wrap in the terminal; no layout depends on width beyond the 8-character label |
| Arcane log viewer | Not opened | **Verification pending**: needs the owner's Arcane. It trims leading spaces (documented), and wrapper lines start with `[` |
| Arcane raw download | Same bytes as `docker logs` | Covered by the captures |
| Portainer | Not tested | Not authorized |

## Gate

| Item | Disposition |
|---|---|
| IV palette and banner colour | implemented, verification pending: needs the owner's visual approval on the review page |
| IV lifecycle presentation | implemented, verification pending: needs the owner's visual approval |
| IV real before and after captures | verified complete: seven scenarios, plain and two terminal kinds |
| Arcane live viewer | verification pending (owner's Arcane) |
| Startup summary | rejected with evidence (would repeat the result lines) |
| `docs/templates/startup-banner.md` | updated to the new palette in this branch; it takes effect only with the owner's approval |
