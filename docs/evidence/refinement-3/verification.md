# Refinement III: reliability completion

2026-12-14. Baseline: scripts of `main` `f07ae44` (the same in PR #18's `5f47b96`), and the published
`:wine-20261214-f07ae44` (`sha256:8993817c29c3…`) for the real game. Candidate: scripts and tests at
`f0dbfd3` on branch `porkmagus/HamCult-Refinement-III-reliability`, not merged, not published.

All tests ran on server2 (4 CPUs, 15 GiB, SATA SSD, ext4, Docker 29), in folders, container names and
volumes of their own, with no published ports. No production server, world, credential or mod list was
used. The real-game world is a new one made for this test, with mods `3722388367` and `3720904511` (both
used in refinement 1).

Kinds of evidence: **stand-in** (a script plays the game, DepotDownloader or a failing tool), **real game**
(the real server, DepotDownloader, Steam and Workshop), **reading** (no test).

## Findings

"Fails on baseline" means the new test was run against the baseline image and failed there.

### III.1 Backup contract

| # | Finding | Kind | Change | Test | Baseline | Candidate |
|---|---|---|---|---|---|---|
| 1 | A due backup that failed (too little space, `tar`, `sync` or rename failed, damaged database) gave a `[WARN]` and the world ran with the changed game files or mods without a backup | Reproduced; policy | The world does not run with changed content until the backup exists: the start stops with an `[ERROR]` naming the cause, keeps the mark and earlier backups, and is tried again after the wait; the log lists the ways on. Kept by the owner, see the gate | `backup-survives-failures` (stand-in `df`, `tar`, `sync`, `mv`, damaged file) | fails | passes |
| 2 | If the mark could not be written, the change went ahead with no backup. After a game download the update mark was then deleted too, so no later start knew | Reproduced | Stops the start; the update mark stays, so the next start backs up | `mark-that-cannot-be-written-stops-the-start` | fails | passes |
| 3 | A half-written `.new` archive from a killed backup counted against the free space of the next try | Reading | Removed before the space check | none | | |
| 4 | The archive's rename was not on disk before the mark was removed | Reading; power loss not simulated | `sync -f` after the rename | none | | |
| 5 | Killed after a game download but before the backup mark | Existing behaviour, now tested | none needed: the unfinished-update mark makes the next start back up | `backup-of-a-killed-update-and-wal-world` | passes | passes |
| 6 | The game leaves its write-ahead log behind when it stops cleanly (real game: `game_0.db-wal` 395 KB after a confirmed save), so the newest world is partly in it | Real game | none needed: it was already archived. Tested that the restored world holds a row that is only in the log | same test; real game, below | passes | passes |
| 7 | A database that cannot be opened was reported as damaged, without the reason | Reading | SQLite's message is in the `[ERROR]` line | `backup-survives-failures` | | passes |

Other cases, by reading: an unchanged start makes no backup (tested, `world-is-backed-up-before-a-change`);
a new world (no `Saved/*.db`) has nothing to back up; old backups are removed only after a new one is on
disk, and a failed removal leaves one more, not fewer. Limits: the archive holds settings after the
container wrote its RCON and admin keys (the world and the mod list are from before the change); a kill in
the moment between the backup and the rename of `modlist.txt` makes one extra backup at the next start,
which can push out the oldest of three. The backup protects the world, not the game files or mods: Steam
has only their latest versions, so it cannot take an update back. This is now in `docs/operations.md`.

### III.2 Restart and wait

| # | Finding | Kind | Change | Test | Baseline | Candidate |
|---|---|---|---|---|---|---|
| 8 | Only status 75 and short game runs waited. A wrong setting (status 1) was restarted by Docker at most a minute later, forever, with the banner each time; any other status after using the network (an out-of-memory kill of a download, for one) was restarted at once | Reproduced for status 1; reading for the rest | Every start that ends without a stop waits: 1, 2, 4, 8, then 16 minutes. `RETRY_LATER` is gone | `waits-after-failures` | fails (`1m 2m 4m 1m 1m`) | passes (`1m 2m 4m 1m 1m 2m 4m`) |
| 9 | A game that ran 10 minutes counted as working even if it never answered a query (a hang while loading, then a crash) | Reproduced | A run counts only after `[READY]` | same | fails | passes |
| 10 | A `docker stop` before the entrypoint set its handler was lost: PID 1 ignores a signal it has no handler for. During the owner check (long on a large or slow disk) the stop was ignored, the start went on, and Docker killed it at the timeout | Reproduced | The handler is set first; the stop ends the container once the check is over | `stop-while-checking-owners` (stand-in `find` taking 8 s) | fails (50 to 55 s, exit 137, began a download) | passes |
| 11 | A wrong `PUID`/`PGID` exited at once, so Docker restarted it at most a minute later, forever; `usermod`/`groupmod` failures exited without a message | Reproduced by hand (`PUID=abc`) | Named, and wait like any failed start | by hand | exits at once | `[ERROR]`, then waits 1 minute |
| 12 | Xvfb stayed running through the wait after a Wine crash | Reading | Ended with the watchdog | none | | |
| 13 | A stop that arrives just before the wait starts would have waited it out | Reading, a window of microseconds | Checked after the wait begins | none | | |

Kept on purpose: the count is in `/tmp`, so it survives `docker restart` but not recreating the container.
Recreating means new settings or a new image, so it should try at once; a count kept in `server-files`
would hold a fixed server back. A planned stop and a watchdog restart start the count over, as before
(`waits-after-failures`, `stop-while-waiting`). A server that crashes after 10 minutes of answering starts
again at once: waiting would only add downtime, and the world is not harmed more by the next run.

### III.3 Mod integrity

| # | Finding | Kind | Change | Test | Baseline | Candidate |
|---|---|---|---|---|---|---|
| 14 | Any one non-empty PAK made a mod complete. A mod missing one of several PAKs, or with one cut short, counted as unchanged; the missing PAK was left out of `modlist.txt` and the world loaded without it | Reproduced (stand-in two-PAK mod) | Each download records its PAK files and sizes in `.paks`; a difference gets the mod downloaded again. Sizes cost no reading, so nothing is hashed at start | `missing-or-cut-pak-is-downloaded-again` | fails | passes |
| 15 | With Steam out of reach, such a mod was "kept" and loaded incomplete | Reproduced | It is missing: an existing world does not start without it | same | fails | passes |
| 16 | A failed `sync` after a mod download did not stop it from counting as complete | Reading | It is a failed download | none | | |
| 17 | With `MODS` empty, a `modlist.txt` that could not be removed was reported as removed, and its mods stayed loaded | Reading; stand-in `rm` | Stops the start | `unwritable-modlist-is-not-started` | | passes |

Real game: a deleted PAK and a PAK cut to 1000 bytes were both found, downloaded again by the real
DepotDownloader and match their earlier SHA-256. Limits: a mod installed before this change is recorded
as it is found, so damage from before cannot be told; damage that keeps the size is found only when
`-validate` runs at the mod's next download; the real mods tested have one PAK each, so several PAKs are
tested with a stand-in only. Interrupted renames are covered by `killed-mod-replacement-is-undone` (real
`mv`, `kill -9`), which is a kill, not a power loss.

### III.4 Readiness

| # | Finding | Kind | Change | Test | Baseline | Candidate |
|---|---|---|---|---|---|---|
| 18 | Any reply whose first five bytes were `FF FF FF FF 49` was healthy, a bare header included | Reproduced | The whole A2S_INFO layout up to the version string is required | `smoke.sh` A2S block: a reply cut in its strings, one cut before its version ends, a header alone | healthy for all three | not healthy for all three |
| 19 | A challenge of any length was answered | Reading | Exactly 4 bytes | `smoke.sh` short challenge | | passes |
| 20 | Before the game was launched, the readiness loop started Python every 5 s for the whole download, and Docker's health log said only "connection refused" | Measured: 21 ms a check before, 3 ms now (mean of 5 and 20 runs) | The check ends before Python and says the game has not been started yet | `smoke.sh` | | passes |

The smoke test's reply is the real game's (Wine, captured here). The real game became `healthy` with the
new check in every candidate run, Wine and native; the native reply is the same but for its OS byte. The real server never sent a
challenge, so that path is tested with the stand-in only. Split replies do not apply: the reply is 77
bytes. `healthy` still means only that the server answers queries, not that players can join.

### III.5 Configuration and permissions

| # | Finding | Kind | Change | Test | Baseline | Candidate |
|---|---|---|---|---|---|---|
| 21 | `PORT=65535` was accepted, though the game also uses `PORT`+1 | Reproduced | Refused | `wrong-numbers-are-refused` | fails | passes |
| 22 | `QUERY_PORT` equal to `PORT` or `PORT`+1 was accepted. Real game with `QUERY_PORT=7778`: two sockets on UDP 7778 (the game's and Steam's), so one never gets its packets, though queries were answered | Reproduced, real game | Refused. RCON (TCP) may share a number; tested | same | fails | passes |
| 23 | A world the server user cannot write (the folder or a `*.db*` file) was started; the game could not save | Reproduced, run as the server user | Refused, naming the file. Settings files are left out of the check: some operators make them read-only, and that still starts (tested) | `unwritable-world-is-not-started` | fails | passes |
| 24 | When `crudini` could not write `Game.ini` or `ServerSettings.ini`, the server started with the old RCON or admin password | Reproduced | Refused, naming the file. The operator's file is not changed | `unreadable-ini-is-not-started` | fails | passes |

Unchanged on purpose: `PUID=0` is accepted, as before (rootless Docker and Podman are outside the project's scope and not tested); `find … -exec
chown -h` does not follow symbolic links; an owner change that fails is a `[WARN]`, and finding 23 now
stops the start when it matters.

## Test results

| Check | Native | Wine |
|---|---|---|
| ShellCheck 0.12.0, warning level; `bash -n`; Compose file renders | pass | |
| `smoke.sh`, candidate | pass | pass |
| `lifecycle.sh`, candidate | 44 of 44 | 45 of 45 |
| `lifecycle.sh` (new tests) on the baseline image | 8 of 44 fail: findings 1, 2, 8 and 9, 10, 14 and 15, 21 and 22, 23, 24 | the same 8 of 45 |
| `smoke.sh` (new tests) on the baseline image | fails at the A2S block | fails at the A2S block |

Commands, from a checkout on the Docker host:

```sh
docker build --build-arg WINE=false -t cee-r3-src:native .   # WINE=true for :wine
.github/scripts/smoke.sh cee-r3-src:native native
.github/scripts/lifecycle.sh cee-r3-src:native
docker run --rm -v "$PWD:/mnt" -w /mnt koalaman/shellcheck:v0.12.0 -x --severity=warning scripts/*.sh .github/scripts/*.sh
```

## Real game

Candidate image, Wine unless stated, real Steam and Workshop, nothing shortened.

| Scenario | Result |
|---|---|
| Unchanged start | no backup; `[READY]` after 96 s; `healthy`; `.paks` recorded for both installed mods |
| A mod removed from `MODS` | backed up first (1 MB, under 1 s, mode 600), then `[READY]` after 85 s |
| The mod added back, one PAK deleted, the other cut to 1000 bytes | both downloaded again, SHA-256 equal to before; backed up; `[READY]` after 96 s |
| The first backup | holds `game_0.db` with its 643 KB log, the second database, the settings and the two-mod list from before the change; `integrity_check` `ok` |
| That backup restored with the commands in `docs/operations.md` | started, `[READY]`, save confirmed, `integrity_check` `ok` after the run |
| Stops | save confirmed each time, 4.7 s (candidate) and 20.4 s (baseline, after 17 minutes of play) |
| Native, first install, no mods | 3833 MB in 88 s, `[READY]` after 173 s, `healthy`; stop 6.9 s, save confirmed |
| Baseline image, `QUERY_PORT=7778` | finding 22 |

## Gate

**Pass.** The findings above are implemented and tested on both images, the new tests fail on the baseline
where a test was feasible, and every remaining criterion is met or waived by the owner:

1. **Finding 1, the backup policy.** Refinement 1 recorded the warn-and-start behaviour under
   "Decided by the owner"; the owner approved building backups, not skipping them. The candidate stops the
   start instead. **Decided by the owner, 2026-12-14:** keep it, as long as the log makes clear which of the
   ways on the operator has to take. Each stop now prints them, numbered: the fix for its cause, or a copy of
   the world and an empty `Saved/.start-without-backup`, which the next start uses up (tested in
   `backup-survives-failures`, also that a leftover request cannot skip a later backup). Deleting
   `Saved/.backup-due`, the way first documented, did not work after a mod list change, which marks the
   world again.
2. CI passed on PR #19 and on `main`, which published `:wine-20261215-514c2cd` and
   `:native-20261215-514c2cd`.
3. Owner-approved waiver, 2026-12-14: a mature world, a 46-mod list, power loss, an out-of-memory kill and
   a real multi-PAK mod are out of scope, and so are rootless Docker and Podman. A challenge from a real
   server cannot be tested, because the real game never sends one; the stand-in covers it.
