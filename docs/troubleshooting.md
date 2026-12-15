# Troubleshooting

[Back to the README](../README.md) · [Installation](installation.md) · [Configuration](configuration.md) · [Operations](operations.md)

Start with `docker compose logs` and look for `[WARN]` and `[ERROR]` lines.

## Nothing to start

**The log says `Nothing to start` and the container keeps restarting.** `UPDATE_ON_START=false` was set before anything was installed. Set it to `true`, or point the `server-files` volume at an existing install, then restart.

## Download failed

`[ERROR]` lines from the update step name the failure.

- **A first install that fails** is tried again after a wait: 1 minute, doubling up to 16 minutes. Every start that fails waits the same way. Restart the container to try at once.
- **An update that cannot reach Steam**, with a server already installed: the existing files are started and a warning is shown.
- **A download that breaks off after changing files:** the server is not started, because its files may be incomplete. It is tried again in the same way until the download finishes. With `UPDATE_ON_START=false` that cannot happen, so set it to `true` until a start has finished the download.

## The server ended by itself

`[ERROR] The server ended by itself` means the game crashed or was shut down from inside. The game's log above that line usually says why. If it began after an update or a mod change, the world from before it is in `server-files/backups`; see [Data and backups](operations.md#data-and-backups).

## The world is not started with the changed game or mods

Before a world first runs with updated game files or other mods, the container backs it up (see [Data and backups](operations.md#data-and-backups)). If it cannot, the world does not run, earlier backups are kept, and the start is tried again after a wait. The log says why and lists the ways on; do one, then restart the container:

1. Fix the cause the `[ERROR]` line names:
   - **`needs twice its size free`**: free the space the log gives, for example by moving old backups out of `server-files/backups`.
   - **`could not be backed up`** or **`Cannot write`**: the disk is full or `server-files` belongs to another user; see [Permission denied](#permission-denied-on-server-files).
   - **`The world database failed SQLite's check`**: the database was damaged before this start, for example by a full disk or a restore that mixed files. Restore the newest backup with the commands in [Data and backups](operations.md#data-and-backups).
2. Or start once without the backup: copy `server-files/ConanSandbox/Saved` somewhere safe yourself, then create an empty file `server-files/ConanSandbox/Saved/.start-without-backup`. The next start uses it up, whether or not a backup was due.

## Server not in the browser or can't be joined

Forward UDP `7777`, `7778` and `27015` and allow them in your firewall. Then try a direct connection to `host:7777`.

The native image's listing in the server browser is unverified; see [Images](installation.md#images). A `healthy` container does not prove that players can join; see [Health](operations.md#health).

## RCON not connecting

Set `RCON_PASSWORD`, and connect from the host itself (`127.0.0.1`) unless you changed the Compose port line.

## A mod did not load

Look for `[MODS]` and `[ERROR]` lines. A mod that failed to download is reported by ID. If an older copy is installed, that copy is used. Otherwise a new server starts without the mod, and a server that already has a world does not start; see [Mod updates](operations.md#mod-updates).

## A password with `$` or `#` is wrong

Wrap the value in single quotes; see [Environment file](installation.md#environment-file).

## Permission denied on `server-files`

`PUID`/`PGID` must match the user who edits the files (and Arcane's user). The container re-owns `server-files` to them on start. If the world still cannot be written, for example on a read-only mount, the server is not started, because it could not save: `Cannot write to ConanSandbox/Saved…` names what to fix. Settings files may be read-only on purpose, except those the container writes (`Game.ini`, and `ServerSettings.ini` when `ADMIN_PASSWORD` is set): if it cannot write them, the server is not started with the old RCON or admin password.

## Sharing logs

Remove `SERVER_PASSWORD` from a log before you post it. The game writes its command line, password included, to `ConanSandbox/Saved/Logs/ConanSandbox.log`, and `:native` also to the container log. The container warns when a join password is set; the warning does not hide it.
