# Summaries of the game's log

2026-12-18. Phase A (audit, research, plan) was committed before the runtime change. Phase B (results) is
appended below it; corrections to Phase A are marked there, not edited in.

## Phase A: audit, research and plan

### Baseline

| Item | Value |
|---|---|
| `main` | `298a1c364d34ce1fd1ccbb196c85c2281030c68f` (merge of PR #25), CI [run 49801701064](https://github.com/porkmagus/conan-exiles-enhanced-server/actions/runs/49801701064) green, no later commit |
| Published images of that commit | `:wine` `sha256:520c0e4e8f62bb5850f8f8b7a13d0120db6a1cb164da6ddad63276e44f8c4415`, `:native` `sha256:e67c84ff1cec69dc00824aec481c93364639061c042fbb0604ad5f8afb023952` |
| Runtimes already in both images | bash, Python 3.14.4, procps, util-linux (`setpriv`), coreutils (`nice`) |
| Test host | server2 (4 CPUs, 15 GiB), a disposable folder, one game server at a time, `--cpus 3 --memory 12g` |

### Where the game's messages go

```
game ──stdout──► Docker log            PID 1 init.sh ─ su ─ start.sh ─ exec game (+ watchdog, Xvfb)
  └──file──────► ConanSandbox/Saved/Logs/ConanSandbox.log      (the game moves the old file away at launch)
```

| | Wine (default) | Native |
|---|---|---|
| stdout | every `Display`, `Warning` and `Error` line, **without** time; not the `Log` level | the whole log, with time, in blocks that end in the middle of a line |
| File | the whole log, with UTC time, `CRLF` | the whole log, with UTC time |
| Warnings and errors, file against Docker | 471 of 471 the same (a 19-minute run with 16 mods) | 243 of 245 the same; the other 2 are in Docker too, cut apart by other output |
| Delay from the engine's time stamp to the file | median 0.12 s, 95 % 0.5 s, highest 1.65 s | median 0.20 s, 95 % 0.32 s, highest 0.37 s; the Docker log can lag further, until the block is full |
| Join password | only in the file (`LogInit: Command Line:`) | in both, as documented before |

This corrects the [last audit](stability-performance-audit.md), which says that the Wine game stops writing to
stdout once it has loaded: it writes little then, but every warning and error still goes there.

Consequences: the raw lines are already visible in both variants, so nothing may echo them; the **file** is the
one source with the same format in both, with times, and reading it touches neither the game's stdout, its
PID, signals nor exit status.

### Corpus

| Source | Variant, game data | Content |
|---|---|---|
| 48 container logs kept on the test host from the trials of 2026-12-14 (public mods or none) | both | 11,570 warning and error lines, 358 distinct texts |
| New baseline run, 16 public mods from [`bench/mods-20.txt`](../../bench/mods-20.txt) (Steam refused 4 of the 20 downloads; not related to this work) | Wine, Windows server data of 2026-12-18 | file and Docker log with arrival times |
| New baseline run, vanilla, ended by a deliberate `SIGSEGV` | native | file and Docker log with arrival times, the crash output |

No private or production log was read. No client joined, so **no harvesting error was reproduced, and none is
claimed**. A web search found public reports of harvesting problems, but none with an Enhanced log line. A
sanitized sample from the owner (a few lines around the error, and about when it came) would show which of
the kinds below it is; the work does not depend on it.

**Added later:** the owner sent the lines their live server writes at each harvest; see
[Grouping by wording](#grouping-by-wording-added-later).

### Format and volume

`[2026.12.14-05.24.35:205][ 22]NPC: Error: Code: …` is UTC time, frame counter, category, severity, message.
Epic documents the severities ([ELogVerbosity](https://docs.unrealengine.com/4.27/en-US/API/Runtime/Core/Logging/ELogVerbosity__Type/),
[Logging](https://dev.epicgames.com/documentation/unreal-engine/logging-in-unreal-engine)): only `Fatal`,
`Error`, `Warning` and `Display` reach a console. Categories do not all begin with `Log` (`NPC`, `Quest`,
`ItemInventory`, `building`). Lines without a time are continuations and no finding of their own.

| Phase | Warnings and errors (Wine, 16 mods) |
|---|---|
| Launch until `[READY]`, 104 s | about 150 lines, 130 distinct; 1,900 lines of all kinds, so about 20 a second |
| The two minutes after `[READY]` | 174 lines, most of them one data table warning |
| After that, at rest | none for 8 minutes, then 20 in 7 minutes |
| After `PreExit Game`, while stopping | over 300 lines (native, 2026-12-14): the engine taking its objects apart |

### What identifies a message

Collapsing every number in the 358 distinct texts and looking at what differed showed two volatile parts:

| Part | Example | Rule |
|---|---|---|
| Number the engine gives an object made while playing | `BP_NPC_Wildlife_Rabbit_C_2147405165` | `_2147` and six digits is ignored |
| Duration | `Took 333.85ms to ProcessLoadedPackages` | a number before `ms` is ignored |

Everything else stays part of the identity: array indexes, row names, asset paths, `…_C_0` against `…_C_1`,
ports, and level instance names such as `AG_TEMP_…_LevelInstance_cc7564e850a7226f_1`, which look random but
were the same in 24 runs. Category and severity are part of it too.

#### Grouping by wording (added later)

The rule above was too fine for a server with players. In the owner's 23 lines from harvesting, 20 were
`LogNavigationDirtyArea: … Skipped some dirty area creation due to: 0 invalid bounds, 1 empty bounds`, and the number
in `ResourceFoliageComponent_C_<n>` made 5 new warnings of them. (The engine skips a pathfinding update because the
area is empty. A test server without players logged it too.) A rule for each such message would never end, so
messages now are of one kind if only quoted text and words with a digit, `_`, `/` or `\` differ. Category, severity and
the mods named still count, and one category gets at most 4 of the 8 places for new messages.

| Data | Before | Now |
|---|---|---|
| Distinct messages in our old test logs | 432 | 105 kinds (numbers alone ignored: 280) |
| `New` lines, play session of 284 minutes | 167 | 40, all 40 different problems |
| `New` lines, play session of 124 minutes | 102 | 30 |
| Messages remembered in the long session, limit 500 | 500, so known ones were called new again | 219 |
| CPU time for one warning, on server2 | 9 µs | 21 µs |

The sessions are the owner's own game client logs, replayed on their PC at their original times: same format and
engine, but not the server's log. What is lost: two errors that differ only in a name are one line and a count
of variants. The complete log has each of them.

**A crash has no severity.** The native server, ended with `SIGSEGV`, wrote `LogCore: === Critical error: ===`
without one, then on a line without a time `Unhandled Exception: SIGSEGV: invalid attempt to read memory at …`,
`LogCore: Fatal error!` and the addresses. A rule for `Fatal` alone, as the documentation suggests, would have
missed it. The Wine server, ended the same way, wrote `LogWindows: Error: === Critical error: ===`, then
`LogWindows: Error: Unhandled Exception: EXCEPTION_ILLEGAL_INSTRUCTION` and an `Error` line for each address.
So the marker and the `Unhandled Exception:` line, in both forms, are the rule, and nothing after them is counted.

**A stop under Wine** begins with `LogCore: Warning: *** INTERRUPTED *** : SHUTTING DOWN` and `CTRL-C TO FORCE QUIT`:
the container's own request to save and stop, not a finding.

Not a finding: `LogRcon: Warning: Received Rcon: <command>, from PeerAddr: …` and its `Closing connection`.
The game logs every RCON command as a warning; that is normal use, and the text can be private.

Plain-language meanings, only for texts seen in real Enhanced logs, and only what the text itself says:
`UDataTable::FindRow … requested row`, `Attempted to access index … from array`, `A null object was passed as a
world context object`, `Couldn't find file for package` / `Failed to load package` / `SkipPackage`, `Failed to
resolve bytecode referenced field`. The well-known Unreal text `Accessed None trying to read property` did not
occur once in 11,570 lines, so it gets no entry; such a line would still be shown as it is.

### Mod attribution experiment

The game registers each mod it loads, in the same log, before any message of that mod:
`LogModManager: Mounting mod 'Better Thralls v3.6.2 (Enhanced)' (folder 'BetterThralls', Steam Workshop ID 3720904511)`.
Assets of a mod are named `/Game/Mods/<folder>/…`. So name, Workshop ID and folder come from the game itself,
for exactly the mods of this run.

Checked against the truth: the tables of contents (`.utoc`, version 8, not encrypted) of the 16 installed mods,
read with a throw-away script.

| Question | Result |
|---|---|
| Packages in the 16 mods | 10,512 |
| Under `/Game/Mods/` | 8,758, **all** in the folder of the mod that holds them |
| Elsewhere (replacing the game's files, or in shared folders) | 1,754 in 15 mods; 137 packages are in more than one mod |
| Distinct warnings and errors of the run | 169 |
| … naming a mod's asset | 62 (37 %); their 66 paths are all in that mod's archive and in no other: 66 of 66, 0 wrong |
| … naming another asset | 14; a mod supplies 1 of those, which the folder rule cannot see |
| … naming no asset | 93 (55 %) |
| False-match controls (mod name or ID in the text, similar folder, shared folder, registration quoted inside a message, two mods with one folder, folder of a mod that is not loaded) | none names a mod wrongly; in the tests |

| Capability | Decision |
|---|---|
| Name the mod whose folder a message names | **IMPLEMENT**: "Names an asset of mod: …. Cause unconfirmed." |
| Two mods registering one folder; a folder nobody registered | **IMPLEMENT**: said as such, no winner chosen |
| Find mods that replace or add files outside `/Game/Mods/` (17 % of the mods' packages, 1 of 169 messages) | **NOT SUPPORTED**: it needs a parser for an undocumented container format that a game update can change, 137 packages have no single owner, and a match would still not say which mod is at fault. Cheap enough to reconsider if real logs show the need |
| Name the mod responsible | **NOT SUPPORTED**: no log line says it |
| Say which player action caused a message | **NOT SUPPORTED**: the log does not contain the action |
| Compare with earlier runs | **NOT SUPPORTED**: it needs kept state. Within a run, "also while loading" separates the usual messages from new ones |

### Plan

**Dataflow.** One process, `scripts/gamelog.py` (Python, already in both images, standard library only), started
by `init.sh` before the start script, as the steam user, at the lowest CPU priority. Once a second it looks at
the size of the log file, reads what was added, and prints `[GAME]` lines through its own stdout.

**Ownership and failure.** It is a child of PID 1, which reaps it; nothing waits for it, restarts it or reads
its result. It ends with the container. If it crashes, hangs or cannot read the file, the server and the raw
lines are as today. It shares only the Docker log with the game, as the watchdog does.

**What is printed**

| When | What |
|---|---|
| 2 minutes after `[READY]` | one sum of the loading phase, with the mods named most |
| A message not seen before in this run | at once: severity, category, text, meaning if known, mod if named; at most 8 warnings and 8 errors in 10 minutes |
| Repeats | a sum after 10 minutes, then at growing intervals up to an hour; the 5 most frequent, the rest as a number |
| A crash (`=== Critical error: ===`) or `Fatal` | at once, always, with the reason the game gives |
| `INTERRUPTED` (Wine), `PreExit Game` | a last sum, then nothing but a crash |

**Bounds.** 500 messages remembered (the one not seen for longest goes first, and that is said), 1,000 mods, 4 MB read
a second, 64 KB of an unfinished line, 300 characters shown. More than 16 MB behind, it skips ahead and says so.

**Privacy.** Only `Fatal`, `Error` and `Warning` lines are used; both variants already send those to Docker, so
nothing new is exposed. The three passwords, IPv4 addresses and Steam IDs are replaced, control characters
removed. A player name inside an error text cannot be recognised and would be repeated as the game wrote it.

**Budget.** The assignment's limits: idle ≤ 0.2 % and representative load ≤ 1 % of one CPU, ≤ 32 MiB steady and
≤ 48 MiB peak, ≤ 2 s to the first line, ≤ 2 s median added to readiness and stop, ≤ 1 MiB image growth, no new package.
Representative load is 20 lines a second (loading, the busiest phase seen); 200 a second is the ten-fold
test; a storm is 20,000 a second. A bare Python loop of this shape measured 3.9 MB private memory and 0.01 % CPU.

**Tests.** `gamelog-test.py` (real lines, edge cases, rules broken on purpose), new `lifecycle.sh` cases (working,
broken, killed, hanging, unreadable log), all existing tests unchanged, load runs with `bench/gamelog.py`, and on the
real game: alternating warm pairs against a baseline built on the same host, a killed observer, a scheduled restart.

**Files.** `scripts/gamelog.py` (new), `scripts/init.sh` (one command), `Dockerfile` and `.dockerignore` (one line
each), `.github/scripts/gamelog-test.py` (new), `.github/scripts/lifecycle.sh`, `.github/workflows/ci.yml` (one
step), `bench/gamelog.py` (new, not in the image), `docs/operations.md`, this document. Not touched: Compose,
README, settings, `start.sh`, `functions.sh`, `watchdog.sh`, `healthcheck.sh`.

**Risks.** A future engine format that the rules do not match: no `[GAME]` lines, raw log unchanged. Too much or
too little shown on the owner's mod list: the limits are constants at the top of one file. **Rollback:** revert the
commit, or use the previous dated image tag; nothing is stored, so there is nothing to undo.

**What the owner sees.** The same Compose file and the same log in Docker or Arcane, with a few `[GAME]` lines in it.

## Phase B: results

Candidate `0ad524b2ed6935dcf9c73bc7d1498b411e5b3ff0`, baseline `298a1c3`, both built on server2 with the same
arguments, so they share every layer below the scripts. Raw files: [log-intelligence-raw/](log-intelligence-raw/).

### Changes from the plan

| Found | Change |
|---|---|
| A line over 64 KB left bytes that hid the next good line (test failed before the fix) | the rest of such a line is dropped, and counted as skipped |
| One line could name thousands of mod folders, all remembered | at most 4 per message |
| The owner asked for a shorter run | 2 Wine and 5 native pairs, not 4 each; the hourly restart was started at once by running the real `watchdog.sh` in the container with its clock set to 3,700 s, not by waiting an hour |

Two measurements were thrown away and repeated. The load test paced itself wrongly (30,000 lines instead of
60,000); it now fails if it writes too little. And Arcane's auto-heal restarted the load-test containers, which
have the image's healthcheck but no game; they now run without one. No game run was affected.

### What an owner sees

Live, Wine with all 20 public mods ([lines](log-intelligence-raw/wine-restart-and-fault.txt)), from 1,528 lines of container log:

```
[READY]  Server is up after 65 s: it answers Steam queries on port 27015
[ OK ]   RCON answers on port 25575
[GAME]   While loading, the game logged 93 errors and 245 warnings (171 different). New ones are shown from here on.
[GAME]     Naming assets of mods: Tot ! Enhanced Custom 1.10.73 (Workshop 3721096154) 26×; ExilesExtreme - v2.0.11 (Workshop 3721151274) 17×; …
```

Replay of the 19-minute recording of the real 16-mod server (shortened at …):

```
[GAME]   New warning: LogNet: UNetDriver::ProcessRemoteFunction: Remote function MulticastStopEmote called from actor HumanoidNPCCharacter_BlackHand_C_# while actor is being destroyed. …
[GAME]   Repeated in the last 6 minutes:
[GAME]     11× warning (first at 22:38 UTC, 12 in this run): LogNet: UNetDriver::ProcessRemoteFunction: …
[GAME]     1× error (also while loading, 2 in this run): SpawnTable: Data: … could not find weighted table with id: WarTestLongLeash
```

Live, native, the game ended with `SIGSEGV` ([lines](log-intelligence-raw/native-crash.txt)):

```
[GAME]   Fatal error: The game crashed: Unhandled Exception: SIGSEGV: invalid attempt to read memory at address 0x00000000000000d1
[ERROR]  The server ended by itself after 162 s (status 139)
```

No new message that names a mod came up after loading in a live run; that line is proven by the tests and the
container cases, and the association itself on the 62 real messages of Phase A.

### Cost of the reader ([load.csv](log-intelligence-raw/load.csv))

Its own process, from `/proc`, in the Wine image. Memory is private (anonymous) memory; PSS was at most 12.1 MB.

| Load | CPU, mean (highest second), % of one CPU | Memory, end (highest) | Printed | Caught up after |
|---|---|---|---|---|
| Idle, 15 minutes | 0.008 (1.0) | 4.9 MB (4.9) | 1 line | — |
| 20 real lines/s, 60 s (representative) | 0.05 (1.0) | 4.9 MB (4.9) | 25 lines | 1.0 s |
| 200 real lines/s, 60 s | 0.23 (1.0) | 5.0 MB (5.0) | 25 lines | 0.2 s |
| 20,000 real lines/s, 40 s (800,000 lines) | 6.3 (12) | 5.0 MB (11.4) | 25 lines | 1.1 s |
| 20,000 different errors/s, 40 s | 13.4 (19) | 6.3 MB (7.4) | 9 lines | 0.5 s |

CPU time counts in steps of 10 ms, so "1.0" is one step. The image grows by 21.7 kB, with no new package.
A finding is printed at most 1 s after the line is in the file, and the game's own delay was 1.65 s at worst: 2.65 s
in the worst case, about 0.6 s typically.

### Real game, alternating pairs ([real-game-pairs.csv](log-intelligence-raw/real-game-pairs.csv))

Seconds from the container's start; median [range].

| | Baseline | Candidate | Δ per pair |
|---|---|---|---|
| Native (5 pairs), A2S | 49.7 [49.6–65.9] | 49.6 [49.5–57.8] | −0.1, +2.0, −16.4, 0.0, 0.0 |
| Native, stop | 3.5 [3.5–4.7] | 4.5 [3.5–4.7] | +0.9, +1.1, −1.2, +1.2, +1.0 |
| Wine, 20 mods (2 pairs), A2S | 98.9, 103.7 | 87.0, 85.6 | −11.9, −18.1 |
| Wine, stop | 4.7, 4.7 | 4.7, 6.0 | 0.0, +1.3 |
| Exit status after a stop | 0 in 7 of 7 | 0 in 7 of 7 | |

Readiness: no slowdown seen. The faster Wine candidate is not claimed as an effect: nothing that could cause it
changed, and two pairs cannot tell. Stop: the candidate needed one more second in 4 of 5 native pairs. The stop
looks once a second whether the save is done, so it moves in whole steps (3 or 4 s in the log of both images); whether
the reader causes the extra step or chance does is **not established**. It is within the 2 s limit.

Restart on the real game (Wine, 20 mods): nobody online, save confirmed in 6 s, Docker restarted the container,
`[READY]` 71 s after the new start. Then the reader was killed with `SIGKILL`: the server ran on, no process was left over or
a zombie, and the stop saved the world in 4 s with exit status 0.

### Tests

| Run | Result |
|---|---|
| CI on `0ad524b` ([run 50405992323](https://github.com/porkmagus/conan-exiles-enhanced-server/actions/runs/50405992323)) | lint, both builds, smoke, the new tests (16, and 13 rules broken on purpose, each noticed), lifecycle and registry rehearsal pass; publish skipped (pull request) |
| `lifecycle.sh`, Wine, alone on server2 | baseline 48 of 48, candidate 53 of 53 (5 new cases) |
| The same beside `smoke.sh` and other work | `stop-while-downloading` failed twice (14 s and 20 s; the limit is 10 s). Alone it took 3 s on the baseline and 4 s on the candidate, 2 s in CI, and 2.1–3.3 s against 2.1–3.8 s in four alternating pairs: the load on the host, not the change |
| Documented hardening (`cap_drop: ALL` and the listed capabilities), other PUID and PGID | the reader runs as that user, at priority 19 |

### Acceptance

| Gate | Status | Evidence |
|---|---|---|
| Idle CPU ≤ 0.2 %, 15 minutes | PASS | 0.008 % (the reader alone, without a game beside it) |
| Representative load ≤ 1 % | PASS | 0.05 %; ten-fold 0.23 % |
| Memory ≤ 32 MiB steady, ≤ 48 MiB highest, no growth | PASS | 4.9 MB, 11.4 MB |
| First finding ≤ about 2 s after the line is available | PASS | polled every second |
| Storm, rotation, long lines, many different messages | PASS | load runs and tests |
| Readiness ≤ 2 s median added | PASS native; NOT VERIFIED for Wine (2 pairs, no slowdown seen) | pairs |
| Stop ≤ 2 s median added | PASS native (+1.0 s); NOT VERIFIED for Wine (2 pairs) | pairs |
| Exit status, signals, save | PASS | 14 stops, restart, killed reader |
| Image ≤ 1 MiB, no package | PASS | 21.7 kB |
| Mod association | PASS | 66 of 66 paths right, 0 wrong |
| No password in a `[GAME]` line | PASS | canary passwords in the real runs: 0 |
| A real hour until the scheduled restart | NOT VERIFIED here | the clock was advanced; the timing code is unchanged and was measured in the last audit |
| Harvesting error | sample from the owner, replayed; not reproduced here | see [Grouping by wording](#grouping-by-wording-added-later) |
| Client join, the owner's 97 mods | NOT VERIFIED | no client |
| Arcane's log viewer | NOT VERIFIED | only Docker's log stream was read |

### Cleanup

Removed from server2: the `cee-log` folder (15 GB), all containers, images and temporary folders of this work, and the
pulled ShellCheck image. The two baseline images were pulled for this work; the tags `:wine` and `:native` point
to the images they had before. The build cache was not pruned, because that is host-wide. Production was not accessed.
