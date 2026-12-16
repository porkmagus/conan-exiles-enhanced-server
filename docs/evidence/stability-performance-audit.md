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

## Phase B: fixes and comparison

Candidate: `a26a4a05df6f9fdcb1e2255b5016dbcbdde9e9c2` (branch `porkmagus/audit-stability-performance`,
PR #25), built on server2 with CI's build arguments (`OS_UPDATES_WEEK=2026-W51`). Its packages match
the baseline images exactly (344 Wine, 130 native); the scripts layer is 73.7 kB in both. The candidate
images are 1.69 MB larger in total, in the apt layers (a local build against CI's, the same packages),
not in the changed layer: above the 1 MB the plan set, explained, not caused by the change.

### Plan execution

| ID | Disposition | Commit | Regression evidence | Status |
|---|---|---|---|---|
| F1 | fixed: `shutdown_server` returns 1 without a confirmed save; PID 1 exits with its result after a stop | `37320e3` | baseline image: `stop-while-running` exit 143, `stop-without-a-confirmed-save` exit 143, `exit-without-a-save-is-reported` return 0 (all FAIL, [audit-raw/lifecycle-baseline-wine.txt](audit-raw/lifecycle-baseline-wine.txt)); candidate: PASS in CI, both variants. Real game: every baseline stop exited 143 and every candidate stop with a confirmed save exited 0 (counts in the tables below) | PASS |
| F2 | fixed: `mod_ids` warns only for `warn` | `a26a4a0` | `watchdog-does-not-repeat-mod-warnings`: FAIL on the baseline (a warning per loop), PASS in CI on both variants | PASS |
| F3 | no change | — | conhost flat in both observations | EXTERNAL LIMITATION |
| H-LOG | not a defect: at rest the native game writes ~23 KB/h to the Docker log (below); the 14 KB per 100 s in Phase A was the end of loading. No change to the Compose file or the game's arguments | — | 30-minute native observation | NOT A DEFECT (measured) |

### Tests

| Run | Result |
|---|---|
| CI on `a26a4a0` ([run 49570050334](https://github.com/porkmagus/conan-exiles-enhanced-server/actions/runs/49570050334)) | lint (ShellCheck, Compose, README copy) pass; native: smoke OK, lifecycle 47/47; Wine: smoke OK, lifecycle 48/48; registry rehearsal both; publish skipped (pull request) |
| New lifecycle tests on the baseline Wine image (server2) | 4 FAIL (the new and tightened assertions), 44 PASS |

### Paired comparison

Three alternating pairs per workload (AB, BA, AB), a new container per trial on one kept world, page
cache dropped first, `--cpus 3 --memory 12g`. Seconds from the container's start; median [range];
Δ = candidate − baseline per pair. Raw: [audit-raw/](audit-raw/) `*-pairs.csv`.

| Workload | Metric | Baseline | Candidate | Δ per pair |
|---|---|---|---|---|
| Wine, vanilla | launch | 25.4 [22.7–26.6] | 27.3 [25.0–27.5] | +4.6, −1.6, +2.1 |
| | A2S | 76.3 [76.2–86.5] | 78.7 [78.2–83.7] | +7.5, −7.8, +1.9 |
| | RCON | 82.8 [82.6–91.9] | 85.1 [84.1–90.4] | +7.8, −6.8, +1.3 |
| | stop | 5.9 s [5.9–6.9] | 5.9 s [5.9–6.9] | 0, −1.0, +1.0 |
| | idle CPU | 75.4 % [74.8–75.5] | 76.1 % [75.9–76.9] | +2.1, +0.6, +0.5 |
| | idle memory | 9295 MB | 9296 MB | +1, +3, −1 |
| | exit after stop | 143 ×3 | **0 ×3** | |
| Native, vanilla | launch | 21.3 [20.1–22.8] | 21.7 [21.5–22.3] | −1.3, +2.2, +0.4 |
| | A2S | 49.5 [47.5–49.5] | 49.6 [49.5–51.6] | +0.1, +4.1, 0.0 |
| | RCON | 53.3 [52.3–54.6] | 53.8 [53.5–55.6] | −1.1, +3.3, +0.5 |
| | stop | 5.6 s [5.6–5.7] | 5.6 s [5.6–6.7] | 0, +1.0, 0 |
| | idle CPU | 57.9 % [57.9–58.3] | 58.3 % [57.9–58.4] | +0.1, 0, +0.4 |
| | idle memory | 8738 MB | 8735 MB | −1, −6, −2 |
| | exit after stop | 143 ×3 | **0 ×3** | |

The wrapper code that runs before the launch, between launch and A2S, and at rest is unchanged, so no
speed change is expected or claimed; these pairs are the no-regression gate. Wine vanilla A2S pair
differences change sign and stay within ±8 s, as in Refinement V. Idle CPU under Wine is higher for the
candidate in all three pairs by 0.5–2.1 points of one CPU; that is the engine's load (the watchdog
sleeps for 600 s and the healthcheck is unchanged), within one run's own range, and not claimed either way.

### Native observation (candidate)

30 minutes from 16:15 UTC, `cee-audit-candidate:native`, vanilla, one-minute samples
([audit-raw/obs-native-candidate.tsv](audit-raw/obs-native-candidate.tsv),
[audit-raw/rss-native-candidate.txt](audit-raw/rss-native-candidate.txt)).

| Metric | Result |
|---|---|
| Ready | `[READY]` 51 s after the start |
| Processes, zombies, threads, open files | 7, 0, 32, 75–77, flat |
| Game memory | 9.0–9.2 GB RSS; cgroup anonymous 8.7–8.9 GB |
| Wrapper | watchdog 3.8 MB RSS, init 3.8 MB, flat |
| CPU at rest | 61–65 % of one CPU (the game) |
| Docker log at rest | 37 lines, 9,192 bytes from 16:20 to 16:44 UTC: ~23 KB/h, ~0.55 MB a day |
| Stop | 5.6 s, save confirmed, **exit 0**; `quick_check` ok |

### Wine observation: baseline and candidate

The same 75-minute run on each image, one after the other on the same host and world:
`RESTART_INTERVAL_HOURS=1`, `restart: unless-stopped`, vanilla, one-minute samples, then a timed
`docker stop -t 180`. Baseline 13:32–14:50 UTC, candidate 16:45–18:02 UTC. Raw:
[audit-raw/obs-wine-baseline.tsv](audit-raw/obs-wine-baseline.tsv),
[audit-raw/obs-wine-candidate.tsv](audit-raw/obs-wine-candidate.tsv) and the `rss-wine-*.txt` files.
The candidate's first start backed up the world (1 MB, 0 s), because the 20-mod trials had left another
mod list: the real pre-change backup, working.

| Metric | Baseline | Candidate |
|---|---|---|
| Samples before the restart / after | 58 / 13 | 58 / 14 |
| CPU at rest before / after the restart (mean, % of one CPU) | 81.9 / 84.5 | 81.1 / 83.5 |
| Open files before the restart | 904–911 | 900–902 |
| Zombies (max of all samples) | 0 | 0 |
| Wrapper RSS (init, watchdog, Xvfb, wineserver) | 4.0, 3.7, 19, 15 MB, flat | 4.1, 3.8, 19, 15 MB, flat |
| `conhost.exe` (F3) | 346 MB, flat | 346 MB, flat |
| Docker log in the hour before the restart | +10 KB | +23 KB (engine warnings) |
| Scheduled restart | at 61 min; save confirmed 6 s; `[READY]` 60 s after the new start; exit 143 | at 61 min; save confirmed 6 s; `[READY]` 60 s after the new start; exit 143 |
| Final stop | 6.9 s, confirmed, **exit 143** | 6.9 s, confirmed, **exit 0** |
| World after the stop | `quick_check` ok | `quick_check` ok |

A planned restart keeps exiting 143 on purpose: it is `su`'s status, and a non-zero status keeps an
`on-failure` restart policy restarting the container. One sample's CPU after each restart is negative
because the restarted container's cgroup counts from zero; it is left out of the means.

### Fault: no network (candidate, Wine)

`--network none` on the kept vanilla world ([audit-raw/fault-nonet.txt](audit-raw/fault-nonet.txt)):
DepotDownloader failed after 55 s (`InitializeSteam failed`), the start logged `[WARN] Server update
failed; starting the files already installed`, and the game answered A2S inside the container 125 s after
the start (healthy), RCON answered, and the stop saved in 4 s with exit 0. The other faults (Steam,
Workshop, RCON, disk, config, interrupted downloads and stops) are covered by the 47–48 lifecycle cases
with stand-ins, unchanged by this work and passing.

### 20-mod stack (Wine) and a finding about the comparison itself

[`bench/mods-20.txt`](../../bench/mods-20.txt) on the kept world. One candidate download first:
mod step 169.8 s for 5,203 MB (Refinement V on the same code: 148–181 s, median 169), world backed up
before it ran with the new list, A2S at 322.3 s, stop 7.0 s, exit 0.

| Warm, seconds | GHCR baseline (6 pairs, order AB BA AB BA AB BA) | Candidate | Δ per pair |
|---|---|---|---|
| launch | 25.5 [23.2–28.3] | 25.2 [23.1–29.1] | −0.1, +5.2, −2.0, −1.5, +0.6, −3.9 |
| A2S | 85.6 [80.5–92.7] | 90.9 [86.7–101.7] | +15.1, +8.1, +4.1, −1.6, +4.0, +16.7 |
| stop | 7.1 s | 7.1 s | median +0.05 |
| idle CPU | 82.2 % | 82.6 % | median +0.2 |
| idle memory | 11,849 MB | 11,842 MB | median −10 |
| exit after stop | 143 ×6 | **0 ×6** | |

Against the published image the candidate reached A2S a median 6.1 s later, in 5 of 6 pairs, all of it
between launch and A2S, where no changed code runs. The two images hold identical files (paths and sizes
compared; only `functions.sh` and `init.sh` differ) and packages, but the published image was pulled
from GHCR and the candidate was built on server2, so their lower layers are separate copies on disk,
read cold in every trial. **Control:** the baseline source built on server2 the same way shares every
lower layer with the candidate (the build took 3 s, all cache hits), leaving only the scripts different:

| Warm, seconds | Baseline built on server2 (3 pairs, AB BA AB) | Candidate | Δ per pair |
|---|---|---|---|
| A2S | 88.7 [88.6–88.9] | 86.9 [86.5–90.7] | −2.4, +2.1, −1.8 |
| RCON | 94.6 | 93.4 | −2.3, +2.2, −0.7 |
| stop | 7.0 s | 7.0 s | −0.1, 0, +0.1 |
| idle CPU | 83.2 % | 82.7 % | −1.6, +0.4, −0.5 |
| exit after stop | 143 ×3 | **0 ×3** | |

So the change costs nothing measurable, and the earlier gap belongs to how the image got onto the disk,
not to the code. Comparisons of a published image with a local build carry that difference; Refinement
V's pairs compared two local builds. Raw: `wine20-pairs.csv`, `wine20-local-pairs.csv`.

### Summary

| | Count | Fixed | Unfixed |
|---|---|---|---|
| P0 | 0 | — | — |
| P1 | 0 | — | — |
| P2 verified | 2 (F1, F2) | 2 | 0 |
| External limitation | 1 (F3, Wine conhost 325 MB, flat) | — | 1 |
| Hypotheses | 1 measured and closed (H-LOG); 1 NOT VERIFIED (extra restart after a Workshop API failure) | — | — |

The wrapper is small and already avoids the waste this audit looked for: no recursive `chown` writes, no
repeated downloads, one Workshop request per start and per 10 minutes, a healthcheck costing 0.07 % of one
CPU, no growth in processes, files, threads or wrapper memory over 75 minutes. Time and memory go to the
engine, to `-validate` (approved) and to Steam. Runtime change: 8 lines added and 4 removed in `init.sh` and `functions.sh`, comments included; no
dependency, setting, Compose, port or privilege change; one sentence in `docs/operations.md`.

### Limits

- The observations ran 75 minutes (Wine) and 30 minutes (native): not a soak; the seven-day run is the
  owner's (waiver).
- No client joined; no tick-rate metric exists; A2S is not a browser listing.
- 46-mod list, mature world, power loss, OOM kill, real multi-PAK mod, real Steam game update: owner
  waivers, not run. Native 20-mod runs: not done (Wine is the default).
- Arcane deployment was not repeated: nothing in the Compose file, mounts, permissions or startup changed.
- The publisher's contract (`modlist.txt` format and order, PAK layout, `MODS`, `QUERY_PORT`) is untouched;
  the lifecycle cases that assert it pass.
- Main-branch publication and the published digests: pending the owner's merge.

### Cleanup

On server2, everything this work made was removed: the `~/cee-audit` folder (worlds, installs, raw files,
15 GB), the containers, the two candidate images, the local baseline image and the two pulled baseline
tags. Free space is back to 37 GB, as before. Untouched: the Arcane agent, the existing images, and the
`cee-final`, `cel-*` and other folders from earlier work. The host's BuildKit cache (13.95 GB, shared with
earlier work) was not pruned, because pruning is host-wide. Production was not accessed.
