# Configuration

[Back to the README](../README.md) · [Installation](installation.md) · [Operations](operations.md) · [Troubleshooting](troubleshooting.md)

Settings live in `.env`. After a change, run `docker compose up -d` to recreate the container, or redeploy the project in Arcane. For quoting rules, see [Environment file](installation.md#environment-file).

## Environment variables

| Variable | Default | Info |
|----------|---------|------|
| `PUID` / `PGID` | `1000` | User and group ID that own the files in `server-files` and run the server. Required: the default comes from `.env.example`, and the container exits if they are not set. |
| `UPDATE_ON_START` | `true` | Download and validate the server files on every start. `false` skips it, so it has to be `true` for the first start. |
| `SERVER_NAME` | `Conan Exiles Enhanced Server` | Name shown in the server browser. |
| `SERVER_PASSWORD` | empty | Join password. Empty means a public server. The game writes it to its log; see [Sharing logs](troubleshooting.md#sharing-logs). |
| `RCON_PASSWORD` | empty | RCON password. Needed for restart warnings and empty-server detection. |
| `ADMIN_PASSWORD` | empty | In-game admin password, written to `ServerSettings.ini` when set. |
| `MAX_PLAYERS` | `40` | Maximum players. |
| `MODS` | empty | Comma-separated Steam Workshop IDs, in load order (for example `3722388367,3720904511`). |
| `MAP` | `/Game/Maps/ConanSandbox/ConanSandbox` | Map to load. For a modded map, add its mod to `MODS` and set its map path. |
| `PORT` | `7777` | UDP game port. The pinger port is always `PORT`+1. |
| `QUERY_PORT` | `27015` | UDP Steam query port (server browser). |
| `RCON_PORT` | `25575` | TCP RCON port. |
| `MOD_UPDATE_RESTART` | `false` | `true` restarts the server when a mod in `MODS` gets a Workshop update (checked every 10 minutes). |
| `MOD_UPDATE_RESTART_WHEN_EMPTY` | `false` | `true` restarts for a mod update only once nobody is online (no warning countdown). Needs `RCON_PASSWORD`; Workshop is checked every 10 minutes, then the server is checked every `MOD_UPDATE_CHECK_SECONDS` until it is empty. |
| `MOD_UPDATE_CHECK_SECONDS` | `60` | Seconds between empty-server checks while a mod update is waiting for the server to empty. Minimum 10. Only used with `MOD_UPDATE_RESTART_WHEN_EMPTY=true`. |
| `RESTART_WARNING_MINUTES` | `5` | Whole minutes of in-game warning before a mod-update restart. |
| `RESTART_INTERVAL_HOURS` | `0` | Restart once the server has run this many whole hours and no players are online. `0` disables it. |

`PORT`, `QUERY_PORT`, `RCON_PORT` and `MAX_PLAYERS` must be whole numbers from 1 to 65535; with anything else the server does not start, and the log names the setting. The game uses UDP ports `PORT` and `PORT`+1, so `PORT` must be below 65535 and `QUERY_PORT` must be neither. RCON is TCP and may share a number with them. If you change a port, change the matching `ports:` line in the Compose file too; see [Ports](installation.md#ports).

## Mods

List Workshop IDs in `MODS`, separated by commas. The server loads them in that order, so follow the order the mod authors ask for. Entries that are not a number, and repeated IDs, are ignored with a warning in the log. Once a world exists, an entry that is not a number stops the start instead, so that a typing mistake cannot load the world without its mods.

`ConanSandbox/Mods/modlist.txt` is rebuilt from `MODS` on every start, so do not edit it by hand. If `MODS` is empty, no mods are loaded and a `modlist.txt` left by an earlier run is removed.

How mods are downloaded and updated is in [Operations](operations.md#mod-updates).

## Config files

The game's own settings are the `.ini` files in `server-files/ConanSandbox/Saved/Config`: in `WindowsServer` for `:latest` and `:wine`, in `LinuxServer` for `:native`. Edit them while the server is stopped. The container changes only what is listed here.

On every start the container:

- sets `RconEnabled`, `RconPassword` and `RconPort` in the `[RconPlugin]` section of `Game.ini`, leaving every other section and key in that file alone;
- sets `AdminPassword` in `ServerSettings.ini` when `ADMIN_PASSWORD` is set;
- copies newer `.ini` files between `LinuxServer` and `WindowsServer`, so you can switch between `:native` and `:latest` with the same folder.

Set the join password with `SERVER_PASSWORD`. `ServerPassword` in `ServerSettings.ini` does not replace it: in a [test on the real server](evidence/verification.md#real-game-2026-12-14-second-run-both-variants), setting only the `.ini` key left the server without a password.
