# What is verified, and how

This file records the evidence behind the behaviours this image claims, so a
future change can tell which of them a test still covers and which were checked
once by hand. It is a snapshot, not a guarantee: the dates are when each check
ran, and the entry is only as good as the commit it was run against.

The Refinement I changes have their own [audit](refinement-1/audit.md), [benchmarks](refinement-1/benchmarks.md)
and [verification](refinement-1/verification.md), which includes runs of the real game and lists what is still open.

## Automated, on every push and pull request

`.github/workflows/ci.yml` runs, for both the `native` and the `wine` image:

| Check | What it proves |
|---|---|
| `lint` | every script parses (`bash -n`), ShellCheck is clean at warning level, the Compose file renders, there is exactly one, and the README copy matches it |
| `smoke.sh` | base system (Ubuntu 26.04, amd64, no foreign architectures, `steam` at 1000:1000), a UTF-8 locale for the root scripts and the server, WineHQ stable 11.0.0.0 WoW64 runs 64- and 32-bit code, the banner in the image is byte-identical to `scripts/branding` and is printed first, `Game.ini` keeps sections the container does not own, the `[RconPlugin]` keys and `AdminPassword` are written, the newer copy of a config file wins in both directions between `LinuxServer` and `WindowsServer`, an empty `MODS` removes a stale `modlist.txt`, the `steam` user cannot write to the scripts that root runs, or to any folder above them, the healthcheck fails with nothing listening and on replies that are not Steam server info, and succeeds on one, also when the server asks for a challenge first, a Workshop reply with its fields in another order is read correctly and a broken one is rejected, a second start leaves the owner of files that are already right untouched, mod IDs and Workshop replies are parsed as intended, `PUID`/`PGID` are applied and a missing server is reported with a non-zero exit |
| `lifecycle.sh` | stop and restart logic with stand-in servers: graceful stop (Wine and native), a Wine process that outlives the graceful wait (also when the previous run left a finished log), a server that hangs after saving is ended once it has saved and not before, also when the save takes over 30 s, a second stop during the first sends no second SIGINT, the server is asked to save even if the stop marker cannot be written, a server that exits without logging its save is not reported as saved, "server not found", scheduled restart when empty, scheduled restart with a lingering process, no restart while players are online, mod-update restart with warnings, no restart for a mod that never installed, no scheduled restart when RCON does not answer or its reply is blank, `RESTART_INTERVAL_HOURS` and `RESTART_WARNING_MINUTES` that are not whole numbers fall back to their defaults with a warning, a config file that cannot be edited is reported and left as it was, a failed first download exits, an update that cannot reach Steam starts the installed files, a download that broke off part-way is not started (also not on a later start without Steam) until one finishes, nor with `UPDATE_ON_START=false`, nor when only DepotDownloader's staging folder shows it, failed starts and crashes soon after a launch wait 1, 2, 4… minutes while stops and planned restarts do not, a stop during such a wait ends at once, the world is backed up before it runs with other game files or mods and the backup restores, three are kept, a damaged world or a full disk removes none of them, ports and player limits that are not numbers are refused, downloads write a few lines to the log instead of two per file, `modlist.txt` follows `MODS` order and leaves out a mod whose download broke off, a mod update that breaks off leaves the installed copy unchanged and in use and is not restarted for again but is retried on the next start, a start killed at either rename while it replaces a mod loses nothing, nor does a failed copy or rename, a world is not started while a mod in `MODS` is missing or `modlist.txt` cannot be written, a deleted PAK is downloaded again, installed mods are used after one failed download when Steam is out of reach, a stop that arrives while the start script is still downloading (it must end within 10 s, with `docker stop` returning 0 and no OOM or exit 137), Xvfb runs again after a container restart that left its lock file behind (Wine image), and `docker stop` with a server running reaching it as SIGINT (Wine) or SIGTERM (native), after one `[READY]` line |
| registry rehearsal | the tested image can be pushed by tag to a registry, and carries the committing SHA in `org.opencontainers.image.revision` |
| build cache | both variants import and export BuildKit layers through the GitHub Actions cache, scoped `native` / `wine`; a cache entry only satisfies a layer whose command, base digest and copied inputs are identical |

The assertions in `smoke.sh` are `if … then … exit 1; fi` rather than `! cmd`.
A negated command never trips `set -e`, so `! healthcheck.sh` would have passed
even if the healthcheck wrongly reported healthy; that shape was corrected
because it made the "nothing listening" check unfalsifiable.

On 2026-12-14 nine deliberate breakages of these behaviours (wrong native stop
signal, `RconPort` or `AdminPassword` not written, config sync removed, mod order
reversed, a broken mod kept in `modlist.txt`, a failed first install launched, the
entrypoint not stopping the server, a restart despite RCON failing) passed both
scripts. After adding cases for them, each one fails `smoke.sh` or `lifecycle.sh`.

Pull-request runs stop at the rehearsal. A push to `main` publishes: `:latest`
and `:wine` (one digest, the tested Wine image) and `:native` (the tested native
image). The publish job starts with a "Skip if main has moved on" guard, so an
older run cannot overwrite a newer publication.

### Cache, measured

Same workflow, same inputs, wine build job:

| Run | Cache | Wine job |
|---|---|---|
| PR #6, first run with `cache-from`/`cache-to` | miss, exports ~121 s of layers | 6m08s |
| `main` at `de5b4a5`, first main-scope run | miss for that scope | 5m48s |
| PR #7, restoring the main scope | `importing cache manifest` + `CACHED` layers | 2m57s |

That is the whole claim: the cache reuses layers built from identical inputs. It
does not make a stale layer fresh — the freshness of any layer is whatever its
source (`apt-get update` output, a pinned package version, a downloaded release)
was at the time that layer was first built.

The first layer installs Ubuntu's pending updates (`apt-get upgrade`). On
2026-12-14 a build without it had 22 (native) and 18 (Wine) updates pending, most
of them security updates; a native build with it had none. CI passes the week, counted
from Sunday 00:00 UTC, as a build argument, so the cache keeps that layer for a week at
most. A scheduled run every Sunday at 04:17 UTC builds, tests and publishes `main` again,
so the published images get the pending updates weekly. GitHub turns the schedule off after
60 days without activity in the repository; it is turned on again in the Actions tab.

## Real game, 2026-12-14

The Wine lifecycle was exercised once against the real dedicated server, not a
stand-in, on the published image of the final commit.

| | |
|---|---|
| Image | `ghcr.io/porkmagus/conan-exiles-enhanced-server:latest`, digest `sha256:e182af89…`, revision `de5b4a59…` (final main) |
| Host | server2, 15 GiB RAM, ext4, one game server only |
| Install | a fresh, disposable install created by the test container itself: 3.94 GB downloaded from 6 depots (4.83 GB uncompressed) in ~90 s |
| Harness | the shipped `watchdog.sh` byte-for-byte (sha256 `4e4f3eb9…`), started by a wrapper that waits for a readiness marker; `SECONDS=3600` and a `sleep` shim that turns the watchdog's first `sleep 600` into 3 s |
| Accelerated | the watchdog's elapsed counter and its first poll only |
| Not accelerated | boot, RCON checks, the 30 s graceful wait, the SIGTERM fallback, container restart, stop |

Timeline (UTC):

| Time | Event |
|---|---|
| 09:45:59 | container started (download begins inside it) |
| 09:49:40 | initial readiness: A2S reply (68 bytes, first byte `0xFF`), RCON `listplayers` returns an empty list |
| 09:50:44.622 | `[RESTART] Restarting server: scheduled restart` and `[STOP] Attempting graceful server shutdown` |
| 09:51:14.734 | `[WARN] Server did not shutdown gracefully, forcing shutdown` — 30.1 s after the SIGINT |
| 09:51:15.597 | container restarted by `restart: unless-stopped`, restart count 0 → 1 |
| 09:53:10 | post-restart readiness: A2S reply, RCON `listplayers` empty |
| 09:54:16 | clean `docker stop`: rc 0, 31 s, exit 143, `OOMKilled=false`, no leftover process |

Findings:

- **The lingering Wine process occurred for real** and the fallback ended it:
  the graceful SIGINT was sent, the process was still there after the wait, and
  the held-PID SIGTERM path — not `pgrep` — terminated it. The stand-in case
  covers the same sequence; here it is the real binary.
- **The world persisted**: one `ConanSandbox/Saved/game_0.db` throughout, WAL
  written at 09:52:57, no second world file after the restart.
- **The scratch database was intact after the stop**: `PRAGMA integrity_check`
  returned `ok`, `PRAGMA foreign_key_check` was empty, `journal_mode` is `wal`.
- No human client joined; the readiness claims above are A2S and RCON, not a
  player session.

## Real game, 2026-12-14, second run (both variants)

The image built from commit `18dbc9e` or `035b3ee` (which differ only in how the
watchdog reads `listplayers`) ran the real server on server2, one server at a time,
in a disposable folder. No human client joined.

| Check | Result |
|---|---|
| First install, Wine | a 75 s network cut in the middle was ridden out by DepotDownloader; A2S reply 186 s after the network came back |
| DepotDownloader killed during a first install | `[ERROR] Server download failed part-way…`, exit, restarted by Docker, download started again. The same folder without network gave the same error and was not started. Before this change, on an emulated amd64 host, a network cut in the same phase started a 186 MB exe holding 27 MB of data |
| Installed server, no network | after 57 s `[WARN] Server update failed; starting the files already installed`, then `[START]` |
| Restart of the same Wine container | Xvfb running, A2S reply after 61 s |
| Mod update (Workshop `3722388367`, its `.updated` stamp set back by hand) | watchdog broadcast one warning over RCON, restarted, the mod folder was replaced by the updated copy, no further restart |
| Scheduled restart | `RESTART_INTERVAL_HOURS=02` with the elapsed time preset to 2 h, nobody online: restarted |
| `rcon listplayers` with nobody online | one header line starting with `Idx`, both variants |
| Native server on the folder the Wine server had used | started, A2S reply after 112 s including its own download |
| `no-new-privileges` and the capability list in the README | both variants started, answered A2S and RCON, and stopped |
| `SERVER_NAME` with `ü` and `ë`, Wine | unchanged in the A2S reply |
| Database, checked after five of the stops | `PRAGMA integrity_check` returned `ok` each time |

For the two watchdog rows the image's own `watchdog.sh` was started by a wrapper that
waits for the query port, presets `SECONDS` and shortens the 600 s poll to 5 s.

At that commit every stop ended with `[WARN] … forcing shutdown`: the game saves, then
hangs with its command line intact until the SIGTERM at 30 s. The game logs `CTRL-C TO
FORCE QUIT` after the first SIGINT: a second one, sent 1.2 s later, ended the Wine process
within 2 s, and the database was intact. The next section is about the change that followed.

`ServerPassword` in `ServerSettings.ini` does not replace `SERVER_PASSWORD`: with only
the ini key set the A2S reply said "no password", with the command-line option it said
"password".

## Real game, 2026-12-14, stopping (both variants)

Four stops were traced by polling every file in `ConanSandbox/Saved`, at 4 CPUs and at
0.15 CPU, to find what shows that the save has finished. Times are from the stop signal:

| | `PreExit Game` | last write to `game_0.db` | last write to the log |
|---|---|---|---|
| Wine, 4 CPUs | 3.7 s | 4.4 s | 4.6 s |
| Wine, 0.15 CPU | 7.2 s | 17.5 s | 17.9 s |
| Native, 4 CPUs | 1.1 s | 1.3 s | 1.5 s |
| Native, 0.15 CPU | 2.7 s | 8.8 s | 9.0 s |

So `PreExit Game` comes before the save ends. The last log line, `ClientLoadingScreenStopped`,
appears once per log and followed the last database write each time. The server is now ended
when that line is there and the database files have been untouched for 2 s. Without that
within 30 s, it is ended as before, with the `[WARN]`. (Later raised to 150 s, tested with
stand-ins only.)

With that change, a world nobody had joined, one stop per row:

| `docker stop` | Wine | Native |
|---|---|---|
| 4 CPUs | 4.8 s | 4.5 s |
| 0.15 CPU | 23.3 s | 14.3 s |
| 1 s after the `steam` user began a stop, as the watchdog does | 3.7 s, one SIGINT | 3.2 s |

Each logged `[ OK ] Server shutdown gracefully`, exit 143, no OOM; the last database write was
2.2 to 3.3 s before that line; `PRAGMA integrity_check` returned `ok`. After each of the first
two stops per variant the server started again on the same files and answered A2S.

## Checked by hand, once

| Check | Result | Date |
|---|---|---|
| Published tags contain the expected revision and are pullable anonymously | `:latest`/`:wine` = `sha256:e182af89…`, `:native` = `sha256:2d8480a0…`, all three revision `de5b4a59…` | 2026-12-14 |
| An Arcane project built from the root Compose file and `.env.example` pulls `:latest` from GHCR | `Downloaded newer image`, digest equal to the published one; container created with `server-files` at `1000:1000` | 2026-12-14 |
| The stored Compose file is the one in the repository | `compose.yaml` in the project directory byte-identical to `docker-compose.yml` | 2026-12-14 |
| Arcane's log stream equals `docker logs`, for the HamCult asset and an upstream control | two log-only containers in one Arcane project: the HamCult asset (11 lines, 9 starting with a space, 1 blank) and the upstream banner (20 lines, 13 starting with a space, 3 blank). For both, the stream from Arcane's log download was identical to `docker logs` after removing Arcane's own timestamp prefix — same sha256, same leading indentation, same blank lines | 2026-12-14 |
| Stop time, memory and warm start time against the pre-finalization baseline | equal; measured over three paired trials | see the finalization PR |
| A fresh start's download time against the baseline | inconclusive: Steam download time dominates and is noisy | see the finalization PR |

## Not verified

| Check | Why, and what would be needed |
|---|---|
| Arcane's normal-viewer rendering of the banner (a screenshot) | the viewer is a browser session in the Arcane UI and this environment has no authenticated one. The data Arcane serves is verified byte-identical to `docker logs` (above); the trimming and `+N` folding the viewer applies are in its own normalisation, which was read in the source but not observed rendered here. Needs a screenshot from the owner. No acceptance of the trimmed rendering is recorded here. |
| The upstream control rendered in the same viewer | same reason; the previous comparison covered the stream, not the rendered view |
| A real Steam server update | needs a server on an older build to update from, which is not available once the current build is installed |
| The native image appearing in the in-game server browser | direct connection works; the browser listing is a documented limitation of the native build |
| A player joining the real server | the real-game runs above verified readiness over A2S and RCON only; no client joined |
| A real mod update that fails part-way | tested with a stand-in DepotDownloader only; the real mod update above succeeded |
| A real stop whose save takes longer than 30 s | the limit is 150 s, inside the 180 s `stop_grace_period`; a 35 s save was tested with a stand-in only. The slowest real save seen took 17.5 s, for a new world on 0.15 CPU. Needs a large world on a slow host |
| The weekly scheduled publish | a schedule runs only from `main`, so the first one is the Sunday after it is merged. It uses the same jobs as a push to `main` |
| Logo provenance beyond the commit that added it | `scripts/hamcult.png` was named and committed by the repository owner; the upstream repository contains no images at all, only a plain-text `branding` banner, so nothing in that file was copied from upstream |

## Known behaviour, not a defect

- A container started with `UPDATE_ON_START=false` and nothing in `server-files`
  has nothing to run: it logs `Nothing to start`, exits, and Docker restarts it
  until the files exist.
- A deploy through Arcane of a project that starts no game ends
  `container … is unhealthy`, because the healthcheck is the A2S query and there
  is no server to answer it. It says nothing about the image or the pull.
- The healthcheck succeeds on a Steam A2S_INFO reply from inside the container. It does
  not show that a player can join or that the server browser lists the server.
- `SERVER_PASSWORD` is on the game's command line, and the game writes that line to
  `ConanSandbox/Saved/Logs/ConanSandbox.log`. The native server also prints it in the
  container log; the Wine server does not. The container warns at startup; the warning is
  mitigation, not protection, and logs shared in public should be redacted.
- `org.opencontainers.image.created` is set by CI when it builds the image. A
  local `docker build` still inherits the `ubuntu:26.04` base's value.
