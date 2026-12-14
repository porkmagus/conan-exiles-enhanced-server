# Refinement I: audit

Source reviewed: `e3f45dc`, 2026-12-14. Published images that day: `:latest`/`:wine`
`sha256:b0ab2f8c…`, `:native` `sha256:08a717f0…`, revision `f62d97b` (the same scripts).

"Reproduced" means the old scripts failed the test named. How each change was tested, also with the real
game, is in [verification.md](verification.md).

## Fixed

| # | Finding in the old source | Kind | Evidence | Change | Test |
|---|---|---|---|---|---|
| 1 | `start.sh` deleted the installed mod, then renamed the new copy into place. Killed in between, with Steam down at the next start, it launched the existing world with an empty `modlist.txt` | Confirmed defect, world integrity | Reproduced with a real `kill -9` | The old copy is renamed aside, and restored at the next start | `killed-mod-replacement-is-undone`. `mod-copy-or-replacement-fails` guards the same code, but is no old defect: on a real full disk the old scripts kept the good copy too |
| 2 | An existing world was started without a listed mod that could not be downloaded, and a wrong separator in `MODS` dropped mods with only a warning | Confirmed defect, world integrity | Reproduced | The start stops and names the mod. A world is any `Saved/*.db`. New worlds and removed mods behave as before | `world-is-not-started-without-a-mod` |
| 3 | A `modlist.txt` that could not be written did not stop the start | Confirmed defect, world integrity | Reproduced | Written beside the old list and renamed; a failure stops the start | `unwritable-modlist-is-not-started` |
| 4 | `UPDATE_ON_START=false` started server files known to be incomplete | Confirmed defect | Reproduced | Refused, with the reason. The update choice is not overridden | `broken-off-download-is-not-started-without-updates` |
| 5 | DepotDownloader 3.4.0 moves a file to `.DepotDownloader/staging` before it rewrites it (`ContentDownloader.cs:1081`). A kill there leaves a missing file that "any newer file" does not find | Confirmed defect, small window | Read in its source; reproduced with a stand-in | A file in the staging folder also counts as unfinished | `file-left-in-staging-is-noticed` |
| 6 | If the update mark could not be created, an update ran without protection | Confirmed by reading | Not reproduced | The start stops | none |
| 7 | A mod whose PAK was deleted counted as up to date and was left out of the list | Confirmed defect | Reproduced | Downloaded again | `deleted-pak-is-downloaded-again` |
| 8 | Mods installed while Steam gave no update times never counted as complete, so a later failure dropped them | Confirmed defect | Reproduced | Marked `unknown`, which counts as complete | `steam-out-of-reach` |
| 9 | With Steam down, every mod was tried in turn. One failed try took 57 s in an [earlier real run](../verification.md#real-game-2026-12-14-second-run-both-variants), so 46 mods could take about 44 minutes (calculated) | Defect; the time is an estimate | Reproduced by counting tries | After one failure without update times, installed mods are used | `steam-out-of-reach` |
| 10 | Failed starts looped: Docker's own delay resets once a container has run 10 s, which a validation does | Confirmed by reading | Docker's documented behaviour | Waits 1, 2, 4, 8, then 16 minutes | `broken-off-download-is-not-started` |
| 11 | A server that exited without logging its save was reported as `[ OK ] … gracefully` | Confirmed defect, misleading | Reproduced | `[ OK ]` only when the game's log confirms the save | `exit-without-a-save-is-reported` |
| 12 | The healthcheck accepted any byte, and could not answer a Steam challenge | Confirmed defect | Reproduced | The reply is checked and a challenge answered, with the Python that `crudini` already needs | `smoke.sh`, A2S block |
| 13 | An unchanged start wrote two log lines per game file | Measured, see [benchmarks](benchmarks.md) | 832 lines | One line every 30 s, and the error if it fails; unchanged mods are counted | `download-log-is-short` |
| 14 | Mod output was collected in a shell variable and shown only on failure | Observed UX issue | Read in source. No memory problem was measured | Goes to a file that each download overwrites | `download-log-is-short` |
| 15 | Nothing said when the server was up | Observed UX issue | Read in source | One `[READY]` line with the elapsed time | `stop-while-running` |
| 16 | The Workshop reply was read with `grep` and `awk`; fields in another order gave a mod another mod's time | Hypothesis about Steam, defect in the parser | Reproduced with a made-up reply | Parsed as JSON; a transient error is tried again twice | `smoke.sh`, mod list block |
| 17 | `chown -R` writes to every file on every start, also when the owner is right (GNU and uutils source) | Measured bottleneck, small | 100,000 files: median 1432 ms and 51 MiB written, now 359 ms and 28 KiB | Every file is still checked; only wrong ones are written. A failure is reported | `smoke.sh`, unchanged ctime |
| 18 | The native game writes its log in blocks that end mid-line, so `[STOP]` was printed inside a game line | Confirmed defect, native only | Seen in 3 of 3 stops of the published image | Lines written while the native game runs start on a new line | `stop-while-running` |

## Already resolved, or no change needed

- 150 s save limit within the 180 s grace period, the stale-log check on stop, and the weekly Ubuntu
  refresh are on `main`. The first scheduled run has not been seen.
- RCON calls cannot hang the watchdog: `rcon` 0.10.3 has a 10 s timeout.
- `cp -a` already uses reflinks where the filesystem has them.
- No hard links are used for staging, and none were added: DepotDownloader writes in place.

## Rejected

| Idea | Why |
|---|---|
| Remove the defaults in `start.sh` or the `Dockerfile` | They are not redundant: `PORT=` in `.env` gives an empty value that hides the image default |
| Refuse `PUID=0` | It is the right value with rootless Docker or Podman |
| A longer healthcheck start period | Download time has no upper limit, and Docker turns the container healthy at the first answer anyway |
| Remove the previous mods' folders | Deletes the operator's files; disk use only |

## Open

| Priority | Item | Done when |
|---|---|---|
| P0 | Run CI on this change. Its build and both test scripts passed on a Docker host, not in GitHub Actions | The workflow is green |
| P1 | **Decision:** `-validate` reads all 4.83 GB on every start. DepotDownloader skips that without `-validate`, and validates by itself after an interrupted run. On a SATA SSD it took 21 s against 6 s. What is lost is the repair of files damaged on disk, which `docs/configuration.md` promises | The owner chooses |
| P1 | **Decision:** automatic world backup before a game or mod update. Proposal: before such an update, while the server is stopped, copy each `Saved/*.db` with SQLite's backup API, plus `Config` and `modlist.txt`, to `server-files/backups`; check it with `PRAGMA quick_check`; publish it by rename; keep the last 3; skip it with a warning if less than twice its size is free. Legacy does the same with a schedule. The game already keeps copies of its own, `game_0_backup_N.db`: one more appeared at each start, 7 so far, and where it stops is not known. They are beside the world, so they do not help if that folder is lost. The proposal is not built, because it adds disk use and a retention rule | The owner agrees to the location, the number kept, and what happens when space is short; a restore into a clean install is tested |
| P1 | Benchmarks in [benchmarks.md](benchmarks.md) marked unavailable | Run on a test host with the approved mod list and world |
| P2 | Port and player-limit values are not checked | A wrong number stops the start and names the variable |
| P2 | A game that crashes soon after launch still restarts at once | Repeated crashes wait longer, and planned restarts do not |
| P2 | `unzip` and `gnupg` stay in the images | Removed, if the measured size makes it worth the change |
| P2 | Versioned image tags, releases, `SECURITY.md`, vulnerability scan, SBOM | The owner chooses; each needs registry or repository settings |
