# Stability and performance audit

2026-12-15. Phase A (audit and plan) is recorded before any runtime change; Phase B (fixes and comparison)
is appended below it, and nothing in Phase A was edited afterwards except where marked.

## Phase A: audit and plan

### Baseline and scope

| Item | Value |
|---|---|
| `main` | `296f318249426c8d0f6f9602bbe734122db89151` (merge of PR #24, Refinement V evidence). No open pull requests |
| Baseline images | the ones CI published from that commit: `wine-20261215-296f318` = `sha256:6113c1a03f9ab6b07bbf3473fcb919963e3a98c37e2aba6bbd7bedd723c4b5a0`, `native-20261215-296f318` = `sha256:f233cb8af94330c8ba035c3a65dfc9a4362ee01a47f3210f8620450bcf529b0e`, both labelled with that revision |
| Refinement VI | the assignment calls it complete, but no Refinement VI exists in this repository: no branch, pull request, commit or document; [roadmap.md](roadmap.md) lists it as not started. The backup and recovery behaviour audited here is Refinement II–III's. Nothing about backups was added or reopened |
| CI | one workflow: lint (ShellCheck, Compose renders, README copy of the Compose file matches, one Compose file), then per variant build, `smoke.sh`, `lifecycle.sh` and a registry rehearsal; pushes to `main`, a weekly run and manual runs publish; pull requests publish nothing |
| Variants | `:latest`/`:wine` (Windows server under WineHQ 11.0 stable, the default) and `:native` |
| Host | server2: i5-4570T, 4 CPUs, 15 GiB RAM, 4 GiB swap, 128 GB SATA SSD, ext4, kernel 7.0.0-48, Docker 29.10.2, cgroup v2. Before each session: only the Arcane agent running, load 0.00, 34–37 GB free |
| Containers | `--cpus 3 --memory 12g`, no published ports, a disposable world created by the trial itself (`~/cee-audit`), as in Refinement V |
| Harness | [`bench/run.sh`](../../bench/run.sh) (Refinement V, unchanged) for start, idle and stop; [`bench/observe.sh`](../../bench/observe.sh) (new, outside the image) for the sustained observation; a five-minute per-process RSS sampler run from the shell. Nothing was added to the image |
| Out of scope | production (never touched), backup architecture, publisher and HamCult Sync repositories, owner-waived tests (seven-day run, real Steam game update, 46-mod list, mature world, power loss, OOM kill, real multi-PAK mod, rootless Docker/Podman) |

### Lifecycle as built

```
PID 1  init.sh (root)          trap SIGTERM first · banner · clear /tmp markers · PUID/PGID remap
  │                            · owner walk: find /home/steam, chown only files with another owner
  ├─ readiness job (root)      healthcheck.sh every 5 s until A2S answers → /tmp/ready, [READY];
  │                            then rcon listplayers, ≤ 12 tries → [ OK ] or [WARN]; then ends
  └─ su steam -c start.sh      validate numbers and ports · world writable?
       start.sh (steam)        .update-unfinished mark → DepotDownloader app 443030 -validate (every start)
                               · steam_appid · INI sync Linux↔Windows (cp -u) · crudini RCON/admin keys
                               · MODS: 1 Workshop request; changed mods fetched ≤ 4 at once into
                                 .updating-ID copies, put in place in MODS order · .modlist.new
                               · backup_world (only when .backup-due: quick_check, tar|gzip -1, sync,
                                 keep 3) · mv modlist.txt · touch /tmp/launched
         ├─ watchdog.sh &      every 600 s: Workshop request (MOD_UPDATE_RESTART), RCON listplayers
         │                     (schedule due) → shutdown_server → exit 0
         ├─ Xvfb :99 &         (Wine)
         └─ exec wine EXE | exec ConanSandboxServer.sh
Docker HEALTHCHECK (root, 30 s): /tmp/launched gate, then an A2S_INFO query with challenge.
```

Observed under Wine once ready (`ps --forest`): `init.sh` (PID 1) → `su` → the game (28 threads) → watchdog
(→ `sleep 600`) and Xvfb. Re-parented to PID 1: `wineserver`, `services.exe`, `explorer.exe`, two
`winedevice.exe`, `svchost.exe`, `plugplay.exe`, `conhost.exe`, and briefly a `sleep 30` left by the
download progress loop. Bash as PID 1 reaps them; no zombie was seen in any sample.

**Stop.** `docker stop` → SIGTERM to PID 1 → the readiness job is killed → `shutdown_server`: SIGINT
(Wine) or SIGTERM (native), a `/tmp/stopping-PID` marker so a second stop only waits, up to 150 s for the
game's last log line and 2 s without a database write, SIGTERM after the save (the game hangs) → PID 1
waits for `su` and exits. A stop before the launch kills `su`; a stop during the wait after a failed
start ends the wait.

**Failure.** If `start.sh` or the game ends without a stop, PID 1 waits 1, 2, 4, 8, then 16 minutes
(counted in `/tmp/failed-starts` for the container's life) unless the game had answered and run 10
minutes, then exits for Docker's restart policy. A watchdog restart is not a failure.

**Work by trigger.** Per container creation: user remap (PUID ≠ 1000), Wine prefix (~13 s, Refinement
V). Per start: owner walk (0.2–1.0 s), `-validate` (~24 s, approved policy), one Workshop request,
per-mod `stat`/`find`, INI sync and 3–4 `crudini` calls, modlist compare. Per change only: mod copy and
download, backup. Periodic: healthcheck every 30 s (one `python3`), watchdog every 600 s (a `sleep`;
one HTTPS request if `MOD_UPDATE_RESTART=true`; one RCON call once a scheduled restart is due).

### Tests: what they prove

- `lifecycle.sh` runs the image's real `functions.sh`, `start.sh` and `watchdog.sh` against stand-in
  servers, DepotDownloader, `rcon`, `curl` and coreutils; `set -u` without `-e`, and each case is one
  `&&` chain with `|| return 1` between steps, so a failing step fails the case. Entrypoint cases run
  real containers. All of it is simulation: no game, no Steam.
- `smoke.sh` runs with `set -euo pipefail`; absences are written as `if … fi` because a negated command
  never trips `errexit` (checked: none of the absences uses `!`).
- Gaps found: no test looked at the container's exit status after a stop (`stop-while-running` checked the
  log only, and `stop-while-downloading` accepts any status but 137); `exit-without-a-save-is-reported`
  did not check `shutdown_server`'s status; no test ran the watchdog with an ignored `MODS` entry.
- Real-game evidence exists only in the evidence documents (server2 runs), not in CI.

### Measurements (baseline)

Raw files: [`audit-raw/`](audit-raw/) (CSV rows of `bench/run.sh`, observation samples, RSS samples, test
output). Times are seconds from the container's start (Docker's `StartedAt`); memory is the cgroup's
anonymous memory; CPU is percent of one CPU.

| Workload (baseline image) | Launch | A2S | RCON | Stop | Exit | Idle CPU | Idle memory | Downloaded |
|---|---|---|---|---|---|---|---|---|
| Wine, vanilla, cold (1 trial) | 129.3 | 280.8 | 289.4 | 5.9 s | 143 | 81.8 % | 9284 MB | 3944 MB |
| Wine, vanilla, new container on the kept files (observation start) | ~24 | `[READY]` at 70 s | | | | | | 0 |
| Wine, vanilla, scheduled restart (observation) | | `[READY]` 60 s after the restart's start | | 6 s save | 143 | | | 0 |
| Native, vanilla, cold (1 trial) | 100.8 | 137.0 | 151.9 | 5.7 s | 143 | 62.4 % | 8731 MB | 3833 MB |
| Native, vanilla, warm (1 trial) | 23.6 | 51.6 | 55.5 | 6.3 s | 143 | 57.9 % | 8745 MB | 0 |
| 20 mods (Refinement V, same host and day; the mod code is unchanged since) | | | | | | 82 % | | 5.2 GB in 148–181 s, median 169 s |

**Sustained observation, Wine, vanilla** (13:32–14:50 UTC, 75 min of one-minute samples, then a timed
stop; `RESTART_INTERVAL_HOURS=1`, `restart: unless-stopped`):

| Metric | Result |
|---|---|
| Wrapper processes | init.sh 4 MB RSS, watchdog 3.7 MB, Xvfb 19 MB, wineserver 15 MB, flat at every five-minute sample |
| Wine `conhost.exe` | 346 MB RSS, 325 MB of it anonymous, flat (F3) |
| Game | 9.1–9.4 GB at rest after loading; one engine event 31 min after launch (script warnings, one 142 % CPU sample, +1.6 GB that settled at +0.1 GB) |
| CPU at rest | 80–82 % of one CPU, the game |
| Processes, zombies, threads, open files | 15, 0, 70, 907 before the restart; 16, 0, 79, 981–983 after it; flat within each run |
| Docker log | +10 KB in the idle hour (the engine event); Wine's game writes its log to its own file, not to stdout, once loaded |
| Game's own log | ~14 KB/h |
| Game's own backups | `game_0_backup_N.db` every 5 minutes (engine) |
| Scheduled restart | at 61 min: "nobody is online", save confirmed in 6 s, Docker restart count 1, `[READY]` 60 s after the new start; Docker recorded exit 143 |
| Final stop | 6.9 s, save confirmed, exit 143; `pragma quick_check` = ok, 29 tables |

**Native log to stdout.** In the warm trial's 100 s at rest the native game wrote 64 lines, 14,355 bytes,
to the Docker log (56 of them one `LogDataTable` warning). Too short to give a daily rate; measured
over 30 minutes in Phase B (H-LOG below).

**Image.** Baseline unpacked size 3,219,846,971 B (Wine) and 465,096,388 B (native); layer attribution
is in Refinement V. The fixes below change only the scripts layer.

**Blocked or waived.** 46-mod list and mature world: owner waivers (2026-12-14), not run. Tick rate or
FPS: the server exposes no metric, and no client load was available; A2S and RCON are probes, not player
load. Browser listing and client join: not tested.

### Findings

Severity: P0 data loss, security or unusable; P1 reliability or performance; P2 maintainability or
efficiency.

| ID | Sev. | Where | Symptom and evidence | Root cause | Smallest fix | Risk | Acceptance test | Class |
|---|---|---|---|---|---|---|---|---|
| F1 | P2 | `init.sh` `term_handler` and the `STOPPING` exit; `functions.sh` `shutdown_server` | Every `docker stop` exits **143**, whether the save was confirmed or not, so the status Docker and Arcane show carries no information. Real game, baseline: cold trial exit 143 after a confirmed save; `lifecycle.sh` on the baseline image: 143 both with and without a confirmed save | The trap interrupts `wait "$killpid"`, which then returns 128+15, and that is what PID 1 exits with; `shutdown_server` also returned 0 when the game exited without logging its save | Exit with `shutdown_server`'s result on a stop; make it return 1 when the save is not confirmed | `restart: unless-stopped` and `always` ignore the status of a stopped container; no caller used the return value (the watchdog exits 0 either way) | `stop-while-running` expects 0, `stop-without-a-confirmed-save` expects 1, `exit-without-a-save-is-reported` expects return 1; the three fail on the baseline | VERIFIED |
| F2 | P2 | `functions.sh` `mod_ids` | With an ignored `MODS` entry (a repeat or a non-number) and `MOD_UPDATE_RESTART=true`, the watchdog logs `[WARN] Ignoring MODS entry …` every 10 minutes, for the life of the server: 144 lines a day per entry | The watchdog calls `mod_ids quiet`, and the function warns for any non-empty argument | Warn only for `warn` | none: `start.sh` passes `warn`, the watchdog and the smoke test `quiet` | `watchdog-does-not-repeat-mod-warnings` fails on the baseline (it logs the warnings) | VERIFIED |
| H-LOG | P2? | native game's stdout → Docker log | ~14 KB per 100 s at rest right after loading; Docker's default `json-file` driver does not rotate | The engine's log goes to stdout under the native build (the Wine build writes it to its file only) | to be decided on the 30-minute rate; the Compose file and the game's `-log` are owner-approved, so a change there needs a demonstrated defect | — | 30 min native observation | HYPOTHESIS |
| F3 | — | Wine `conhost.exe` | 325 MB anonymous memory (PSS 331 MB) from readiness on, flat over the hour; not in Refinement V's process table | Inside Wine's console host for the game's console; the wrapper does not create or size it | none: no wrapper-level cause found, and it does not grow | — | the hour's samples | EXTERNAL LIMITATION |

Investigated and **not** a defect (no change):

| Hypothesis | Result |
|---|---|
| Zombies or orphans pile up under a bash PID 1 | None in any sample; orphans (Wine services, a `sleep 30`) are re-parented and reaped; the container's exit ends them all |
| Docker log grows without bound while idle | Wine: +10 KB in an idle hour. Native: H-LOG, measured in Phase B |
| File descriptors, threads or wrapper memory grow | Flat over the hour (observation table) |
| Unbounded network waits | `curl --max-time 30 --retry 2`; rcon-cli has its own 5 s dial and read deadlines; the healthcheck 3 s per packet |
| `unhealthy` during a long first install | Accurate: the healthcheck says the game has not started; Docker takes no action on health |
| A game that hangs before answering stays up | True: nothing restarts a running but never-ready game. Recovering it would be a new feature (owner decision), not a fix |
| Mods removed from `MODS` stay on disk | By design (keeps a re-added mod from downloading again); disk growth is the operator's to manage |
| Workshop API down at start but Steam up: mods validated without update times, `.updated` keeps the old time, so a watchdog with `MOD_UPDATE_RESTART=true` restarts once more | Plausible from the code, not reproduced; costs one extra restart, only in that combination. NOT VERIFIED, no change |

### Plan

1. **F1** (P2): `shutdown_server` returns 1 when the save is not confirmed; `init.sh` exits with that on a
   stop. Tests: the three named above. Gate: the full `lifecycle.sh` and `smoke.sh` on both variants; a
   real-game stop on the candidate exits 0 with the save confirmed. Rollback: revert the commit.
2. **F2** (P2): `mod_ids` warns only for `warn`. Test: `watchdog-does-not-repeat-mod-warnings`.
3. **H-LOG**: a 30-minute native observation of the candidate. If the rate at rest is material for a long
   run, record it with the options for the owner (the Compose file is theirs); do not change the
   canonical Compose or the game's arguments without that decision.
4. **Real-game checks of the candidate (Wine, the default)**: one dependency fault (no network: the
   installed files must start), and a second 75-minute observation with a real scheduled restart,
   recovery and a timed stop, as above.
5. **No performance change is planned.** The wrapper's own cost is already small and measured (Results);
   the time and memory go to the engine, `-validate` (approved), Wine's prefix and Steam. Candidate
   comparisons therefore test for **no regression**: warm-start A2S, stop time and idle CPU within the
   baseline's spread (Refinement V: ±8 s pair differences on A2S), identical package lists, image size
   within 1 MB. Workloads: three alternating warm pairs each of Wine vanilla, native vanilla and Wine
   with the 20-mod fixture, on one kept world per workload.
