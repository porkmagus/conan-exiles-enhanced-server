# Refinement V: performance engineering

2026-12-15. Baseline: `main` `c3f607f`, built on server2 with the same image scripts as Refinement IV's
head `93076b1`. Candidates: branch `porkmagus/HamCult-Refinement-V`. The layer order is in `d46aa38`;
fetching mods four at a time is in `4104707`. Merged as PR #23 (`658b421`); not published by this work.

**Host.** server2: 4 CPUs, 15 GiB RAM, a 128 GB SATA SSD (TEAM T253X2), ext4, Docker 29.10.2 with
cgroup v2, nothing else running but the Arcane agent.

**Containers.** Every trial ran in a container of its own with `--cpus 3`, no published ports and a
disposable world. The memory limit was `12g` unless a row says otherwise. Each trial dropped the page
cache first, unless a row says "warm cache". No production server, world or mod list was used.

**Harness.** [`bench/run.sh`](../../../bench/run.sh) and [`bench/pairs.sh`](../../../bench/pairs.sh) run
outside the image, and nothing was added to it. Phase times come from Docker's own log timestamps. The
A2S reply is checked from the host, and RCON with `rcon listplayers`. Samples are taken once a second
from the container's cgroup.

**Pairs.** Pairs alternate their order: AB, BA, AB.

**Workloads.**

| Workload | What it is |
|---|---|
| Vanilla | No mods |
| 20 mods | [`bench/mods-20.txt`](../../../bench/mods-20.txt): the 20 most-subscribed Enhanced mods on 2026-12-15, a public fixture chosen by that rule alone. 5.2 GB downloaded, 5.7 GB on disk, largest mod 1.9 GB, 12 under 45 MB |

The ~46-mod list and a mature world are owner-approved waivers (2026-12-14).

## Profile of the baseline (Wine)

| Metric | Measured | Notes |
|---|---|---|
| Cold install, vanilla | Launch at 131.9 s (3944 MB in 104 s); A2S at 265.2 s; RCON at 271.9 s | One trial, 8 GiB limit |
| Warm start, vanilla | Launch at 22–26 s, A2S at 72.8–88.6 s | Seven trials across the runs below |
| Before launch | 0.2–1.0 s for the ownership check, then ~24 s for `-validate` (12–13 s on a warm cache) | Kept: approved integrity policy |
| Launch to A2S | 57 s with a new container; 45–50 s with a new container on a warm cache; ~38 s after `docker restart` (prefix kept, warm cache) | |
| Wine prefix | Built by every new container: 13.5, 15.1, 12.8 s; 1428 MB; 1967 files | See "Rejected" |
| Restart downtime | 60.5 s, from `docker restart` to the first A2S reply | One trial |
| Stop | 5.9–11.1 s, save confirmed every time | |
| Exit code after a confirmed stop | 143 | `su` reports SIGTERM; a finding, not a speed issue |
| Idle CPU | 62–76% of one CPU vanilla, 82% with 20 mods | The engine |
| Memory | Game PSS 7.8 GiB at an 8 GiB limit, 9.2 GiB at 14 GiB; 11.8 GiB with 20 mods at 12 GiB | The engine grows into its limit, so these are ceilings, not needs |
| Wrapper processes | Scripts and watchdog under 0.5 MB PSS; Xvfb 4–15 MB; wineserver 1–14 MB | |
| Healthcheck | 0.035 s and 0.020 s of CPU per run; 0.07% of one CPU at its 30 s interval | No change |
| 20 mods, all new | 203 s for 5.2 GB; small mods took 2–6 s each, the largest about 37 MB/s | |
| 20 mods, unchanged | 0.6 s for the mod check | No change |
| 20 mods, all marked changed, no new content | 167 s; 1 MB from the network; 6.8 GB written, 12.7 GB read; peak extra disk 1.8 GB | |
| Staging copy of a 1.8 GB mod, ext4 | 36.6, 54.6, 61.6 s with `sync` (50.3 s on a warm cache) | |
| The same on XFS | `cp -a`: 0.1 s, 0 MB extra; `--reflink=never`: 37.7 s, 1779 MB | GNU cp 9.7 reflinks by default |
| Image, Wine | 3218 MB unpacked, 776 MB compressed, 12 layers, the largest (Wine) 652 MB | |
| Image, native | 464 MB unpacked, 124 MB compressed | |
| CI, existing runs | Wine build job 195–411 s and native 96–177 s (both run the tests); publish 156–259 s | Not compared: shared runners |

## Changes

### 1. The weekly OS update rebuilds only its own layer

The weekly `apt-get upgrade` was the first layer, so a new week rebuilt every layer above it, Wine included.
It now comes after Wine, rcon-cli and DepotDownloader, upgrading the packages those layers brought in.
Wine is held at its pinned version.

Two builds with `OS_UPDATES_WEEK` a week apart, pushed to a local registry, compared layer by layer:

| | Compressed image | A new week changes |
|---|---|---|
| Wine, baseline | 776 MB, 12 layers | 8 layers, **734 MB** to pull |
| Wine, candidate | 777 MB, 13 layers | 3 layers, **18 MB** to pull |
| Native, baseline | 124 MB | 7 layers, 82 MB |
| Native, candidate | 125 MB | 5 layers, 21 MB |

- **Same packages.** The installed packages are identical: 344 for Wine and 130 for native, same versions.
  `winehq-stable` is `11.0.0.0~resolute-1` and held. Security updates are unchanged.
- **Caveat.** The 18 MB is today's upgrade set. It grows as the Ubuntu base image ages. When Canonical
  publishes a new base, both designs pull everything.
- **Runtime.** Three warm vanilla pairs gave A2S at 73.4, 72.8, 80.4 s (baseline) and 78.7, 80.8, 72.4 s
  (candidate). The pair differences are +5.3, +8.0 and −8.0 s, within noise: **no runtime change is
  claimed**, and none is expected, since the packages are identical.

### 2. Changed mods are downloaded four at a time

A small mod's download is mostly DepotDownloader starting and logging in. With Steam's update times, the
changed mods are now fetched four at once. Each has its own staging copy, download log and Steam login ID.
Putting each copy in place, the backup mark and the mod list stay in the main script, in `MODS` order.
Without update times, Steam may be out of reach, so mods are still tried in turn and the first failure
ends the tries (the `steam-out-of-reach` test checks this).

| Measurement | Baseline (one at a time) | Candidate (four at once) |
|---|---|---|
| 12 small mods, 99 MB, DepotDownloader alone | 53.7, 53.8, 52.9 s | 12.5, 14.0, 11.8 s (**4.3×**) |
| 20 mods all new, mod step, real game, pairs | 234.7, 188.3, 201.1 s (median 201.1) | 169.3, 181.1, 147.8 s (median 169.3) |
| Data downloaded | 5198–5201 MB | 5200–5204 MB |
| Peak memory during the mod step | 76–80 MB | 181–208 MB |
| 20 mods all marked changed (nothing new on Steam), mod step, 2 pairs | 185.8, 182.8 s | 190.4, 176.0 s |
| Peak extra disk during that | 1779 MB | 5401–5402 MB |

Every pair of new-mod installs favoured the candidate, and the ranges do not overlap: about 16% faster
on this fixture. That fixture's time is mostly large, bandwidth-bound mods. The gain is largest where
small mods dominate, as measured on the 12 small ones.

With nothing new to download, the time goes to copying each mod and re-checking its files on this ext4 disk, and four at once is **no faster**: the pairs differ by +4.6 and −6.8 s, so no change is claimed. The third pair was stopped to finish the session, so this row has two pairs, not three.

**Trade-off.** Up to four updated mods are copied at once. An update can therefore need free space for
four copies, not one (documented in `docs/operations.md`): 5.4 GB at peak instead of 1.8 GB on this fixture, whose largest mods are 1.9 GB. A download that fails for lack of space
keeps the installed copy, as before.

## Rejected or unchanged, with evidence

| Item | Disposition | Reason |
|---|---|---|
| Building the Wine prefix into the image, or keeping it in `server-files` | rejected with evidence | It costs 7–12 s, only when a container is created; restarts keep it. In the image it adds ~1.4 GB unpacked to a layer every user pulls, and a PUID other than 1000 would copy all of it up to change its owner. On the volume it puts 1.4 GB of Wine files in the user's data |
| Reflink staging | no change needed | `cp -a` already reflinks on XFS and btrfs (GNU cp 9.x); ext4 has no reflinks, and hard links are not allowed for staging. Documented as a storage tip |
| `-validate` on every start (~24 s) | kept | Approved integrity policy |
| Healthcheck, unchanged-mod check, watchdog polling | no change | 0.07% CPU; 0.6 s for 20 mods; one request every 10 minutes |
| Native as faster | not claimed | Not benchmarked in pairs here |

## Tests

| Check | Result |
|---|---|
| ShellCheck 0.12.0 (scripts, tests, bench) | OK |
| Smoke, native and wine, both candidates | OK |
| Lifecycle, final candidate | 45/45 native, 46/46 wine |
| New test `mods-are-fetched-at-once` | Three slow changed mods all begin before the first ends; the one that breaks off keeps its installed copy; the list keeps `MODS` order; no copy is left. It fails on the image that fetches one at a time (negative control) |

## Outstanding measurements

Missing data is not a pass.

| Measurement | State |
|---|---|
| Native real-game pairs (cold, warm, mods) | not measured; native ran smoke and lifecycle only |
| Tick stability | no server metric is available |
| Long-duration memory growth | not measured (the seven-day run is the owner's) |
| Realistic multi-PAK update | owner-approved waiver |
| ~46-mod list, mature world | owner-approved waivers |
| Recovery duration on its own | not measured separately (restart downtime 60.5 s, one trial) |
| CI build and publish time for the candidate, cold and cache hit | to be read from the pull request's runs |
