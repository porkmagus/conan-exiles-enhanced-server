# Refinement IV: captured log output

Real container output from server2, Wine variant, a disposable world, mods `3722388367` and `3720904511`,
no published ports. Plain `docker logs` (no terminal), which is also what `docker compose logs` and Arcane
show. Shown here: the banner's runtime line and every wrapper line, exactly as captured; runs of the
game's own log are counted, not shown, and blank lines are left out. The banner art above the runtime
line is the unchanged asset. `Terminated` is printed by `su` when the game ends on the stop signal, in
both images.

Before: published `:wine-20261215-514c2cd`. After: local builds of the candidate whose banners read
`27c9293` and, for scenario 5, `4cad099`. Both were earlier versions of commit `6f9d30b`, replaced by
amending before the push; `27c9293` lacks only the final missing-mod wording, which only scenario 5 prints.

Every scenario ends with `docker stop`, except 5 and 6, which are stopped during the wait after the failure.

## 1. First install

Before:

```text
Ubuntu 26.04.1 LTS · x86_64 · wine-11.0
[INIT]   Checking file ownership
[UPDATE] Checking for server updates (Steam app 443030, windows)
[UPDATE] Server: still working after 30 s (25.59% of the current depot)
[UPDATE] Server: still working after 60 s (69.77% of the current depot)
[UPDATE] Server: still working after 90 s (100.00% of the current depot)
[ OK ]   Server files are up to date (90 s, 3944 MB downloaded)
[MODS]   Checking 2 mod(s)
[MODS]   Downloading mod 3722388367
[MODS]   Downloading mod 3720904511
[ OK ]   2/2 mod(s) ready: 0 unchanged, 2 downloaded, 0 kept at the installed version
[START]  Server starting on port 7777, query port 27015, map /Game/Maps/ConanSandbox/ConanSandbox
  … 486 game log lines …
[READY]  The server answers Steam queries, 231 s after the container started
  … 12 game log lines …
[STOP]   Attempting graceful server shutdown
  … 98 game log lines …
[ OK ]   Server shutdown gracefully; the world was saved (6 s)
Terminated
```

After:

```text
Ubuntu 26.04.1 LTS · x86_64 · wine-11.0 · image 27c9293
[INIT]   Checking file ownership for PUID 1000 and PGID 1000
[UPDATE] Checking Steam for server updates (app 443030, Windows build)
[UPDATE] Server: downloading, 43% of the current depot · 30 s
[UPDATE] Server: downloading, 74% of the current depot · 60 s
[ OK ]   Server files up to date · 3944 MB downloaded · 94 s
[MODS]   Checking 2 mods
[MODS]   Downloading mod 3722388367 (new)
[MODS]   Downloading mod 3720904511 (new)
[ OK ]   2 of 2 mods ready · 2 downloaded · 51 s
[START]  Launching · game ports 7777-7778, query 27015, RCON 25575 · map ConanSandbox · 40 players
  … 488 game log lines …
[READY]  Server is up after 264 s: it answers Steam queries on port 27015
  … 2 game log lines …
[ OK ]   RCON answers on port 25575
  … 2 game log lines …
[STOP]   Stopping: the server saves the world first
  … 102 game log lines …
[ OK ]   World saved; server stopped · 6 s
Terminated
```

## 2. Unchanged restart

Before:

```text
Ubuntu 26.04.1 LTS · x86_64 · wine-11.0
[INIT]   Checking file ownership
[UPDATE] Checking for server updates (Steam app 443030, windows)
[ OK ]   Server files are up to date (19 s, 0 MB downloaded)
[MODS]   Checking 2 mod(s)
[ OK ]   2/2 mod(s) ready: 2 unchanged, 0 downloaded, 0 kept at the installed version
[START]  Server starting on port 7777, query port 27015, map /Game/Maps/ConanSandbox/ConanSandbox
  … 342 game log lines …
[READY]  The server answers Steam queries, 151 s after the container started
[STOP]   Attempting graceful server shutdown
  … 103 game log lines …
[ OK ]   Server shutdown gracefully; the world was saved (6 s)
Terminated
```

After:

```text
Ubuntu 26.04.1 LTS · x86_64 · wine-11.0 · image 27c9293
[INIT]   Checking file ownership for PUID 1000 and PGID 1000
[UPDATE] Checking Steam for server updates (app 443030, Windows build)
[ OK ]   Server files up to date · nothing to download · 19 s
[MODS]   Checking 2 mods
[ OK ]   2 of 2 mods ready · 2 unchanged · 0 s
[START]  Launching · game ports 7777-7778, query 27015, RCON 25575 · map ConanSandbox · 40 players
  … 342 game log lines …
[READY]  Server is up after 81 s: it answers Steam queries on port 27015
  … 2 game log lines …
[STOP]   Stopping: the server saves the world first
  … 99 game log lines …
[ OK ]   World saved; server stopped · 7 s
Terminated
```

## 3. Mod update and backup

Before:

```text
Ubuntu 26.04.1 LTS · x86_64 · wine-11.0
[INIT]   Checking file ownership
[UPDATE] Checking for server updates (Steam app 443030, windows)
[ OK ]   Server files are up to date (20 s, 0 MB downloaded)
[MODS]   Checking 2 mod(s)
[MODS]   Downloading mod 3722388367
[ OK ]   2/2 mod(s) ready: 1 unchanged, 1 downloaded, 0 kept at the installed version
[INFO]   The game or its mods changed; backing up the world first
[ OK ]   World backed up to server-files/backups/world-20261215-041211.tar.gz (1 MB, 1 s)
[START]  Server starting on port 7777, query port 27015, map /Game/Maps/ConanSandbox/ConanSandbox
  … 344 game log lines …
[READY]  The server answers Steam queries, 100 s after the container started
[STOP]   Attempting graceful server shutdown
  … 95 game log lines …
[ OK ]   Server shutdown gracefully; the world was saved (6 s)
Terminated
```

After:

```text
Ubuntu 26.04.1 LTS · x86_64 · wine-11.0 · image 27c9293
[INIT]   Checking file ownership for PUID 1000 and PGID 1000
[UPDATE] Checking Steam for server updates (app 443030, Windows build)
[ OK ]   Server files up to date · nothing to download · 21 s
[MODS]   Checking 2 mods
[MODS]   Downloading mod 3722388367 (updated on Steam)
[ OK ]   2 of 2 mods ready · 1 unchanged · 1 downloaded · 3 s
[BACKUP] The game or its mods changed; backing up the world first
[ OK ]   World backed up · server-files/backups/world-20261215-054430.tar.gz · 1 MB · 0 s
[START]  Launching · game ports 7777-7778, query 27015, RCON 25575 · map ConanSandbox · 40 players
  … 342 game log lines …
[READY]  Server is up after 86 s: it answers Steam queries on port 27015
  … 2 game log lines …
[STOP]   Stopping: the server saves the world first
  … 99 game log lines …
[ OK ]   World saved; server stopped · 6 s
Terminated
```

## 4. No network recovery

Before:

```text
Ubuntu 26.04.1 LTS · x86_64 · wine-11.0
[INIT]   Checking file ownership
[UPDATE] Checking for server updates (Steam app 443030, windows)
[UPDATE] Server: still working after 30 s
[ERROR]  Server download failed (status 1): Error: InitializeSteam failed
[WARN]   Server update failed; starting the files already installed
[MODS]   Checking 2 mod(s)
  … 3 game log lines …
[WARN]   Could not read the Workshop update times; mods will be validated
[MODS]   Downloading mod 3722388367
[MODS]   Mod 3722388367: still working after 30 s
[ERROR]  Mod 3722388367 download failed (status 1): Error: InitializeSteam failed
[WARN]   Mod 3722388367: using the copy already installed
[ OK ]   2/2 mod(s) ready: 0 unchanged, 0 downloaded, 2 kept at the installed version
[START]  Server starting on port 7777, query port 27015, map /Game/Maps/ConanSandbox/ConanSandbox
  … 381 game log lines …
[READY]  The server answers Steam queries, 191 s after the container started
[STOP]   Attempting graceful server shutdown
  … 118 game log lines …
[ OK ]   Server shutdown gracefully; the world was saved (5 s)
Terminated
```

After:

```text
Ubuntu 26.04.1 LTS · x86_64 · wine-11.0 · image 27c9293
[INIT]   Checking file ownership for PUID 1000 and PGID 1000
[UPDATE] Checking Steam for server updates (app 443030, Windows build)
[UPDATE] Server: still working · 30 s
[ERROR]  Server download failed (status 1): Error: InitializeSteam failed
[WARN]   Server update failed; starting the files already installed
[MODS]   Checking 2 mods
  … 3 game log lines …
[WARN]   Could not read the Workshop update times; mods will be validated
[MODS]   Downloading mod 3722388367 (Steam gave no update time, so its files are checked)
[MODS]   Mod 3722388367: still working · 30 s
[ERROR]  Mod 3722388367 download failed (status 1): Error: InitializeSteam failed
[WARN]   Mod 3722388367: using the copy already installed
[ OK ]   2 of 2 mods ready · 2 kept at the installed version · 59 s
[START]  Launching · game ports 7777-7778, query 27015, RCON 25575 · map ConanSandbox · 40 players
  … 381 game log lines …
[READY]  Server is up after 170 s: it answers Steam queries on port 27015
  … 2 game log lines …
[STOP]   Stopping: the server saves the world first
  … 115 game log lines …
[ OK ]   World saved; server stopped · 7 s
Terminated
```

## 5. Missing mod failure

Before:

```text
Ubuntu 26.04.1 LTS · x86_64 · wine-11.0
[INIT]   Checking file ownership
[UPDATE] Checking for server updates (Steam app 443030, windows)
[ OK ]   Server files are up to date (24 s, 0 MB downloaded)
[MODS]   Checking 3 mod(s)
[MODS]   Downloading mod 1
[ERROR]  Mod 1: Steam has no PAK file for this Workshop ID
[ERROR]  2/3 mod(s) ready: 2 unchanged, 0 downloaded, 0 kept at the installed version. Missing: 1
[ERROR]  Not starting: without a mod, this world could lose what that mod added to it
[INFO]   To play without a missing mod, remove its ID from MODS.
[INFO]   Trying again in 1 minute(s); restart the container to try now
```

After:

```text
Ubuntu 26.04.1 LTS · x86_64 · wine-11.0 · image 4cad099
[INIT]   Checking file ownership for PUID 1000 and PGID 1000
[UPDATE] Checking Steam for server updates (app 443030, Windows build)
[ OK ]   Server files up to date · nothing to download · 19 s
[MODS]   Checking 3 mods
[MODS]   Downloading mod 3722388367 (updated on Steam)
[MODS]   Downloading mod 1 (new)
[ERROR]  Mod 1: Steam has no PAK file for this Workshop ID
[ERROR]  2 of 3 mods ready · 1 unchanged · 1 downloaded · 6 s · missing: 1
[ERROR]  Not starting: without a mod, this world could lose what that mod added to it
[INFO]   To play without a missing mod, remove its ID from MODS.
[INFO]   Trying again in 1 minute; restart the container to try now
```

## 6. Bad port failure

Before:

```text
Ubuntu 26.04.1 LTS · x86_64 · wine-11.0
[INIT]   Checking file ownership
[ERROR]  QUERY_PORT=7778 is taken: the game uses UDP ports PORT and PORT+1 (7777 and 7778)
[INFO]   Trying again in 1 minute(s); restart the container to try now
```

After:

```text
Ubuntu 26.04.1 LTS · x86_64 · wine-11.0 · image 27c9293
[INIT]   Checking file ownership for PUID 1000 and PGID 1000
[ERROR]  QUERY_PORT=7778 is taken: the game uses UDP ports PORT and PORT+1 (7777 and 7778)
[INFO]   Trying again in 1 minute; restart the container to try now
```

## 7. Mod update restart

Before:

```text
Ubuntu 26.04.1 LTS · x86_64 · wine-11.0
[INIT]   Checking file ownership
[UPDATE] Checking for server updates (Steam app 443030, windows)
[ OK ]   Server files are up to date (23 s, 0 MB downloaded)
[MODS]   Checking 2 mod(s)
[MODS]   Downloading mod 3722388367
[ OK ]   2/2 mod(s) ready: 1 unchanged, 1 downloaded, 0 kept at the installed version
[INFO]   The game or its mods changed; backing up the world first
[ OK ]   World backed up to server-files/backups/world-20261215-052317.tar.gz (0 MB, 1 s)
[START]  Server starting on port 7777, query port 27015, map /Game/Maps/ConanSandbox/ConanSandbox
  … 342 game log lines …
[READY]  The server answers Steam queries, 95 s after the container started
  … 178 game log lines …
[RESTART] Restarting server: mod update
[STOP]   Attempting graceful server shutdown
  … 138 game log lines …
[ OK ]   Server shutdown gracefully; the world was saved (8 s)
Terminated
```

After:

```text
Ubuntu 26.04.1 LTS · x86_64 · wine-11.0 · image 27c9293
[INIT]   Checking file ownership for PUID 1000 and PGID 1000
[UPDATE] Checking Steam for server updates (app 443030, Windows build)
[ OK ]   Server files up to date · nothing to download · 21 s
[MODS]   Checking 2 mods
[ OK ]   2 of 2 mods ready · 2 unchanged · 0 s
[START]  Launching · game ports 7777-7778, query 27015, RCON 25575 · map ConanSandbox · 40 players
  … 342 game log lines …
[READY]  Server is up after 76 s: it answers Steam queries on port 27015
  … 2 game log lines …
[ OK ]   RCON answers on port 25575
  … 160 game log lines …
[RESTART] A mod has an update on Steam; restarting in 2 minutes, with warnings in game
  … 10 game log lines …
[RESTART] Restarting: mod update
[STOP]   Stopping: the server saves the world first
  … 137 game log lines …
[ OK ]   World saved; server stopped · 8 s
Terminated
```
