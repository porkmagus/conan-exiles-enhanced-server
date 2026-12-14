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

The Wine prefix lives inside the container, not in `server-files`, and is recreated when the container is recreated.

## Server updates

With `UPDATE_ON_START=true` every start runs DepotDownloader against the Steam depot and downloads what changed. To update the server, restart it with `docker compose restart`.

To update the image itself, run `docker compose pull`, then `docker compose up -d`.

If an update fails, what happens depends on how far it got; see [Download failed](troubleshooting.md#download-failed).

## Mod updates

Every start compares each mod's Workshop update time with the installed copy and downloads only changed mods.

An update is downloaded into a copy of the mod that replaces it when complete, so it needs free disk space for that mod twice. If it fails, the installed copy is used.

## Automatic restarts

A watchdog in the container checks every 10 minutes.

- **Mod update:** with `MOD_UPDATE_RESTART=true` it looks for Workshop updates, warns players over RCON for `RESTART_WARNING_MINUTES`, then restarts. If that update then fails to download, the watchdog does not restart for it again; the next start retries it.
- **Scheduled:** with `RESTART_INTERVAL_HOURS` above `0`, it restarts the server once it has run that long and nobody is online.

Set `RCON_PASSWORD` for both. Without it, mod-update restarts happen without a warning and scheduled restarts do not happen, because the watchdog cannot tell whether the server is empty.

## Stopping and restarting

The server is stopped so that it saves the world. It is ended as soon as it has saved, or after 150 s; `stop_grace_period: 180s` in the Compose file leaves room for that.

On an automatic restart the container then exits and `restart: unless-stopped` starts it again.

## Health

`docker compose ps` shows the container `healthy` once something answers on `QUERY_PORT`: the healthcheck sends one Steam A2S_INFO query and waits for a reply. It does not parse the reply, so it says the port is being served, not that a client could join yet.

## Logs

`docker compose logs -f` shows plain text with fixed labels: `[INIT]`, `[UPDATE]`, `[MODS]`, `[START]`, `[STOP]`, `[RESTART]`, `[ OK ]`, `[INFO]`, `[WARN]`, `[ERROR]`. The game's own log follows the `[START]` line. Colour is used only on an interactive terminal, and `NO_COLOR` turns it off.

Logs can contain your join password. Read [Sharing logs](troubleshooting.md#sharing-logs) before you post one.

Arcane's log viewer normalises what it displays: it trims leading spaces from every line and folds blank lines into `+N` groups, so the banner can look misaligned there. `docker compose logs`, `docker logs` and Arcane's log download show the stream itself.

## Hardening

Optional. Both images run with `no-new-privileges` and with only these capabilities, which root needs to set the file owner, switch to the server's user and stop the server. Add to the service in the Compose file:

```
    security_opt: [no-new-privileges:true]
    cap_drop: [ALL]
    cap_add: [CHOWN, DAC_OVERRIDE, FOWNER, SETUID, SETGID, KILL]
```
