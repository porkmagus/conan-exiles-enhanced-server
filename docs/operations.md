# Operations

[Back to the README](../README.md) · [Installation](installation.md) · [Configuration](configuration.md) · [Troubleshooting](troubleshooting.md)

## Data and backups

`./server-files` is the only mount. It holds:

| Path in `server-files` | Contents |
|------------------------|----------|
| `ConanSandbox/Saved` | Saves and logs |
| `ConanSandbox/Saved/Config` | Configuration |
| `ConanSandbox/Mods` | Mods |
| everything else | Game files, downloaded from Steam |

Back up `ConanSandbox/Saved` while the server is stopped. It holds the world and the settings:

```sh
docker compose stop
tar -czf ../conan-backup.tar.gz server-files/ConanSandbox/Saved
docker compose start
```

Keep a copy of `.env` too: it holds your passwords and mod list. The game files and mods are downloaded again when they are missing. To keep the exact versions you run now, archive all of `server-files` instead; that takes several GB and a few minutes.

To restore, move the current folder aside first, so that its newer database files do not mix with the restored ones:

```sh
docker compose stop
mv server-files/ConanSandbox/Saved server-files/ConanSandbox/Saved.old
tar -xzf ../conan-backup.tar.gz
docker compose start
```

On a new host, put `docker-compose.yml`, `.env` and the unpacked backup in one folder and run `docker compose up -d`. The game downloads again around the restored world.

The container also makes a backup itself, before the world first runs with updated game files or with other mods. It is `server-files/backups/world-<UTC time>.tar.gz`, with the world, the settings and the mod list, and is restored with the same commands. The last 3 are kept; rename one to keep it longer. The world does not run with the changed files until that backup is made: when less than twice the size of the world is free, the archive cannot be written, or the database fails SQLite's check, the server is not started, an `[ERROR]` says why, earlier backups are kept, and the start is tried again after a wait. An unchanged start makes no backup. The backup holds the world, not the game files or mods: Steam only has their latest versions, so it cannot take an update back. It is on the same disk as the world, so make your own backups too, and it holds passwords, so do not share it.

The Wine prefix lives inside the container, not in `server-files`, and is recreated when the container is recreated.

## Server updates

With `UPDATE_ON_START=true` every start runs DepotDownloader against the Steam depot and downloads what changed. To update the server, restart it with `docker compose restart`.

To update the image itself, run `docker compose pull`, then `docker compose up -d`.

Each published image also has a tag of its own, such as `:wine-20261214-f62d97b` or `:native-20261214-f62d97b`. To go back to one, put it on the `image:` line and run `docker compose up -d`. That changes the image only, not the game files or the world. The tags are in the [package list](https://github.com/porkmagus/conan-exiles-enhanced-server/pkgs/container/conan-exiles-enhanced-server).

If an update fails, what happens depends on how far it got; see [Download failed](troubleshooting.md#download-failed).

## Mod updates

Every start compares each mod's Workshop update time with the installed copy and downloads only changed mods, four at a time.

An update is downloaded into a copy of the mod that replaces it when complete, so it needs free disk space for that copy, for up to four mods at once. On a filesystem with reflinks, such as XFS or btrfs, that copy is instant and takes no space until files change (measured on XFS: 0.1 s instead of 38 s for a 1.8 GB mod), so `server-files` on one makes large mod updates much quicker. If it fails, or the start is killed half-way, the installed copy is used. Each mod's PAK files and their sizes are recorded when it is downloaded; a PAK that is later missing or cut short gets the mod downloaded again, and is not loaded without it.

Once a world exists, the server does not start while a mod in `MODS` is missing, because the world could lose what that mod added to it. The log names the mod, and the start is tried again after a wait. To play without it, remove its ID from `MODS`.

## Automatic restarts

A watchdog in the container checks every 10 minutes.

- **Mod update:** with `MOD_UPDATE_RESTART=true` it looks for Workshop updates, warns players over RCON for `RESTART_WARNING_MINUTES`, then restarts. If that update then fails to download, the watchdog does not restart for it again; the next start retries it.
- **Mod update when empty:** with `MOD_UPDATE_RESTART_WHEN_EMPTY=true` it notices a Workshop update, then waits until nobody is online and restarts at once (no warning countdown). It checks Workshop every 10 minutes until an update is pending, then checks whether the server is empty every `MOD_UPDATE_CHECK_SECONDS` (default 60, minimum 10). While players are online it does not restart; a server that never empties simply keeps the old mod. This needs `RCON_PASSWORD`. If both mod-update settings are `true`, empty-only wins.
- **Scheduled:** with `RESTART_INTERVAL_HOURS` above `0`, it restarts the server once it has run that long and nobody is online.

Set `RCON_PASSWORD` for these. Without it, the forced mod-update restart happens without a warning, and scheduled and empty-only restarts do not happen, because the watchdog cannot tell whether the server is empty.

## Stopping and restarting

The server is stopped so that it saves the world. It is ended as soon as it has saved, or after 150 s; `stop_grace_period: 180s` in the Compose file leaves room for that. The `[STOP]` lines are followed by `[ OK ]` only if the game's log confirms the save, and otherwise by a `[WARN]`. After `docker compose stop` the container's exit code says the same: `0` for a confirmed save, `1` without one.

On an automatic restart the container then exits and `restart: unless-stopped` starts it again. A start that fails, and a server that ends by itself before it has answered queries and run for 10 minutes, wait first: 1 minute, doubling up to 16 while it keeps happening. Restart the container to try at once; recreating it (new settings or image) starts the count over.

## Health

`docker compose ps` shows the container `healthy` once the server answers a Steam A2S_INFO query on `QUERY_PORT`, and the log then shows one `[READY]` line. That says the server is up, not that a player can join through your router or that the server browser lists it. A first download or a long mod list can take longer than the 5 minutes Docker allows; the container is then `unhealthy` until the server answers, and `docker inspect` shows that the game has not been started yet.

## Logs

`docker compose logs -f` shows plain text with fixed labels: `[INIT]`, `[UPDATE]`, `[MODS]`, `[BACKUP]`, `[START]`, `[READY]`, `[STOP]`, `[RESTART]`, `[GAME]`, `[ OK ]`, `[INFO]`, `[WARN]`, `[ERROR]`. The banner's last line names the image's commit, which is also the end of its dated tag. Each finished step ends with how long it took, and `[READY]` with the time since the container started; with `RCON_PASSWORD` set, the next line says whether RCON answers. The game's own log follows the `[START]` line. A long download shows a line every 30 seconds. Colour is used only on an interactive terminal, and `NO_COLOR` turns it off.

### `[GAME]`: the game's own errors, summed up

The game logs many warnings and errors, most of them in every run. The container reads along in the game's log file and adds a few `[GAME]` lines to say which are new and how often they repeat. There is nothing to set up. The game's own lines stay as they are.

```
[GAME]   While loading, the game logged 93 errors and 245 warnings (… kinds). New ones are shown from here on.
[GAME]     Naming assets of mods: Tot ! Enhanced Custom 1.10.73 (Workshop 3721096154) 26×; ExilesExtreme - v2.0.11 (Workshop 3721151274) 17×; …
```

| Line | Meaning |
|---|---|
| `While loading…` | One sum, two minutes after `[READY]`. These messages come with the game and your mods at each start. |
| `New error`, `New warning` | The first message of its kind since then, shown within about two seconds of the game writing it. Messages are of one kind if only names, paths and numbers differ; a message about another mod is a kind of its own. At most 8 of each in 10 minutes, and 4 from one log category; the others are in the next sum. |
| `Repeated in the last…` | How often messages came again, after 10 minutes and then less often, up to once an hour. `also while loading` marks one that was there from the start; otherwise the time of its first appearance is given. With `variants`, the count is for all messages of that kind, and the text after `such as:` is one of them. |
| `Meaning:` | What the message says, in plain words, for the few kinds checked against real server logs. |
| `Names an asset of mod:` | The message contains a path in that mod's folder, as the game itself registered the mod at this start. It is a place to look, **not proof that the mod caused it**. |
| `Fatal error` | The game crashed, with the reason it gives. Shown at any time. |

Without `Names an asset of mod:`, a mod can still be the cause: mods also change the game's own files, and many messages name no file. The counts are for this run of the server only. A message that comes each time you do something in the game, such as harvesting one resource, shows as `New…` the first time; the game does not log the action itself. A server that keeps running does not make an error harmless.

The complete log is `server-files/ConanSandbox/Saved/Logs/ConanSandbox.log`; the container only reads it. If the summaries fail, the server runs on without them.

Logs can contain your join password. Read [Sharing logs](troubleshooting.md#sharing-logs) before you post one.

Arcane's log viewer normalises what it displays: it trims leading spaces from every line and folds blank lines into `+N` groups, so the banner can look misaligned there. `docker compose logs`, `docker logs` and Arcane's log download show the stream itself.

## Hardening

Optional. Both images run with `no-new-privileges` and with only these capabilities, which root needs to set the file owner, switch to the server's user and stop the server. Add to the service in the Compose file:

```
    security_opt: [no-new-privileges:true]
    cap_drop: [ALL]
    cap_add: [CHOWN, DAC_OVERRIDE, FOWNER, SETUID, SETGID, KILL]
```
