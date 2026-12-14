# Refinement I: verification

2026-12-14. GitHub Actions passed on PR #16 (run 49410913967). Both images were also built and tested on
server2 (Ubuntu 26.04, Docker 29.10.2), in a folder, containers and ports of their own, with
ports open to that host only. No human client joined. No production server was used.

## Test scripts in containers

| Check | Candidate | Published native image |
|---|---|---|
| `smoke.sh`, native and Wine | pass | not run |
| `lifecycle.sh`, native | 34 of 34 pass | 13 of 34 fail |
| `lifecycle.sh`, Wine | 35 of 35 pass | not run |
| `bash -n`; ShellCheck 0.12.0 at warning level | pass | not run |
| README and Compose file | unchanged, so the parity check in CI still holds | |

Not all 13 are old defects: `mods-order-and-failure`, `stop-while-running` and
`broken-off-download-is-not-started` fail on new log text or the new wait, and
`mod-copy-or-replacement-fails` on a stand-in that a real full disk does not behave like.

## Real game

Wine unless stated, real DepotDownloader, Workshop and network, no time shortened.

| Scenario | Result |
|---|---|
| First install, two mods | `[READY]` after 212 s; container `healthy`; RCON answers |
| Stop | `[ OK ] … the world was saved`, exit 143, no OOM, each time; 6.9 to 15.7 s |
| Mod update restart (`.updated` set back by hand) | found at the 10-minute check, 1 minute of warning, saved, restarted by Docker, only that mod downloaded, `[READY]` |
| No network, installed server and mods | one mod tried, both used, `[READY]` after 171 s |
| Native image on the same folder | started, stopped and saved |
| A listed mod that does not exist, world present | refused, named, waits 1 minute; a stop during the wait took 3.2 s |
| First install killed after 2.6 GB, then `UPDATE_ON_START=false` | refused, with the reason |
| The same folder, no network | refused, waits |
| The same folder, network cut for 40 s during the download | finished, 1617 MB downloaded, `[READY]` |
| Mod update on a full disk (4 MB tmpfs; the game was a stand-in) | installed copy used, its checksum unchanged; the published image did the same |
| Backup of `Saved` unpacked beside installed game files, without mods | both mods downloaded before the start, `[READY]`, `integrity_check` is `ok` |
| World database after the stops | `PRAGMA integrity_check` is `ok` |
| Steam query | the real game, both variants, answered without a challenge, so that path is tested with a stand-in only |

The native run first showed no `[READY]` line of its own: the game had left a line unfinished. That is
finding 18 in [audit.md](audit.md). After the fix both images were built and tested again, and
`[READY]`, `[STOP]` and `[ OK ]` each began a line on the real native server.

## Second change: backups, crash waits, number checks, image tags

Built and tested on server2 the same way: `smoke.sh` passes for both images, `lifecycle.sh` 39 of 39 for
native and 40 of 40 for Wine. With the real game under Wine:

| Scenario | Result |
|---|---|
| Unchanged start | no backup |
| A mod added | backup made before the start, readable by its owner only |
| Game ended with `kill -9` 20 s after `[READY]` | reported, waited 1 minute, started again, `integrity_check` is `ok` |
| That backup restored with the commands in `docs/operations.md` | started, `integrity_check` is `ok` before and after |
| Backup of a 2049 MB synthetic world, half of it random text | 20 s, 628 MB |

The new image tags were checked by running the publish step with `docker` replaced by `echo`. The first
real ones appear when this is merged.

## Not verified

| Check | Needs |
|---|---|
| A mod replacement killed at the exact moment, with the real tools | tested with real `mv` and a stand-in download only |
| A save that takes long; a large world; 46 mods | the owner's own session |
| The log in Arcane's and Portainer's viewers | a screenshot from the owner |
| The native image in the server browser | a look from the game. The owner has joined and played on their server and reports that it is listed; which image it ran was not recorded |
