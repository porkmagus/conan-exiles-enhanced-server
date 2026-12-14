# Refinement I: benchmarks

Baseline `e3f45dc`, candidate: the working tree of this change. 2026-12-14.

## Real game on a Docker host

server2: 4 CPUs, 15 GiB RAM, SATA SSD, ext4, Docker 29.10.2, nothing else running but the Arcane agent.
Baseline: the published `:wine`, revision `f62d97b`. A new, empty world and mods `3722388367` and
`3720904511`. Each run created the container again, so each also created the Wine prefix.

### Warm start, Wine, three pairs

| | Start to first Steam reply | Container start to `[START]` | `docker stop` | Log lines up to `[START]` |
|---|---|---|---|---|
| Baseline | 88.6, 73.6, 72.1 s | 23.7, 19.2, 17.8 s | 6.9, 9.6, 7.8 s | 898 each |
| Candidate | 75.1, 64.6, 66.1 s | 22.2, 20.0, 13.9 s | 8.2, 9.3, 7.2 s | 21 each |

The candidate was faster to the first reply in each pair, but it always ran second, and the time both
spend before `[START]` overlaps. **No faster start is claimed.** The log size is the result.

First install: 3944 MB in 60 s, first Steam reply after 212 s.

### Checking the game files, three runs each

| DepotDownloader on an unchanged install | Time | Read from disk |
|---|---|---|
| `-validate`, files not in memory | 20.6, 21.3, 24.1 s | 4599 MiB |
| `-validate`, files in memory | 13.8, 11.3, 11.7 s | 0 |
| without `-validate`, files not in memory | 6.5, 5.8, 3.6 s | 0 |

The image still uses `-validate`; see the open decision in [audit.md](audit.md#open).

### Ownership check, 100,000 empty files, three runs each

| | Time | Written |
|---|---|---|
| `chown -R` (old) | 1707, 1432, 797 ms | 51 MiB |
| `find … -exec chown` (new), all correct | 368, 359, 313 ms | 28 KiB |
| the same, every owner wrong | 2180 ms | 51 MiB |

A game install has far fewer files, so this matters for disk writes more than for the start time.

## Scripts alone, on Windows

Host: Windows 11, Git Bash, no Docker. Real: DepotDownloader 3.4.0 (Windows build), Steam, the Workshop
API and mod `3722388367` (0.9 MB). Stand-ins: the game, and the server download, which prints what
DepotDownloader prints for the real number of files. These numbers compare the scripts with each other.
They are **not** container, Wine or game timings.

### Size of an unchanged server start (Windows build, 6 depots)

From the real manifests (`-manifest-only`), build of 2026-12-11:

| Files | Bytes on disk, all read by `-validate` | Output of DepotDownloader |
|---|---|---|
| 412 | 4.83 GB | 2 lines per file |

### Log lines and time of `start.sh`

| Run | Baseline lines | Candidate lines | Baseline ms | Candidate ms |
|---|---|---|---|---|
| First mod install | 833 | 8 | 5141 | 3335 |
| Unchanged, 3 runs | 832, 832, 832 | 7, 7, 7 | 3911, 820, 855 | 884, 926, 932 |
| Mod update | 833 | 8 | 4550 | 4853 |

Unchanged, median: 855 ms (820 to 3911) and 926 ms (884 to 932). The difference is within the noise of the
Workshop request, so **no speed change is claimed**. The fall in log lines is the same in every run.

With a 69 s stand-in download, the candidate wrote its first progress line at 30 s. The baseline showed
progress for the server as files finished, and none for mods.

One healthcheck, with nothing listening: 79, 81, 77, 83, 94 ms. The baseline was not timed.

### CI and images, before this change

| Run on `main` | Lint | Native | Wine | Publish |
|---|---|---|---|---|
| `5526812` | 7 s | 89 s | 245 s | 174 s |
| `683afe7` | 16 s | 95 s | 262 s | 229 s |
| `e3f45dc` | 17 s | 90 s | 210 s | 187 s |

Compressed image size: Wine 768 MB, of which the Wine layer is 651 MB; native 116 MB. Naming `python3` in
the `Dockerfile` added no package. The candidate is about 30 MB larger unpacked, because a newer
`rust-coreutils` from Ubuntu replaces the one in the base image.

## Console, unchanged start with one mod

Captured from the runs above, with the 824 file lines of the baseline shortened. The game's line is a stand-in.

Before:

```text
[UPDATE] Checking for server updates (Steam app 443030, linux)
Validating /home/steam/server-files/file1
100.00% /home/steam/server-files/file1
… 822 more lines …
Total downloaded: 0 bytes (0 bytes uncompressed) from 6 depots
[ OK ]   Server files are up to date
[MODS]   Checking 1 mod(s)
[MODS]   Mod 3722388367 is up to date
[START]  Server starting on port 7777, query port 27015, map /Game/Maps/ConanSandbox/ConanSandbox
```

After:

```text
[UPDATE] Checking for server updates (Steam app 443030, linux)
[ OK ]   Server files are up to date (0 s, 0 MB downloaded)
[MODS]   Checking 1 mod(s)
[ OK ]   1/1 mod(s) ready: 1 unchanged, 0 downloaded, 0 kept at the installed version
[START]  Server starting on port 7777, query port 27015, map /Game/Maps/ConanSandbox/ConanSandbox
```

## Unavailable

| Workload or metric | Needs |
|---|---|
| 20-mod, 46-mod and mature-world runs | the approved ordered mod list, and a sanitized world |
| CPU, memory, tick rate, long uptime | the same, and time |
