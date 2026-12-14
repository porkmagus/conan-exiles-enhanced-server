<p align="center">
  <img src="scripts/hamcult.png" alt="HamCult" width="480">
</p>

<h1 align="center">Conan Exiles Enhanced Dedicated Server</h1>

<p align="center">A Docker image for the Conan Exiles Enhanced dedicated server, with automatic updates, Workshop mods and scheduled restarts.<br><a href="https://hamcult.com">hamcult.com</a></p>

## Images

All images are Linux `amd64` containers, including the Wine one. ARM64 is not supported.

| Tag | Server |
|-----|--------|
| `ghcr.io/porkmagus/conan-exiles-enhanced-server:latest` | Windows server under WineHQ stable (WoW64). Same image as `:wine`. |
| `ghcr.io/porkmagus/conan-exiles-enhanced-server:wine` | Same image as `:latest`. |
| `ghcr.io/porkmagus/conan-exiles-enhanced-server:native` | Native Linux server. |

> **Native limitation:** the native Linux server's listing in the in-game server browser has not been verified to work. `:latest` (Wine) is the tested default.

Both are built on Ubuntu 26.04 LTS. Tags move when a change is merged to `main` and its CI passes, and every weekend, when the images are rebuilt with Ubuntu's updates.

## Prerequisites

- A Linux `amd64` host with Docker Engine and the Docker Compose plugin (v2).
- Around 25 GB of disk, 8 GB of RAM (16 GB recommended for several players) and 2 CPU cores (4+ recommended).
- UDP `7777`, `7778` and `27015` forwarded to the host.

## Quick start

1. Put `docker-compose.yml` and `.env.example` from this repository in a folder, and copy `.env.example` to `.env`.
2. Edit `.env` (at least `SERVER_NAME`, `RCON_PASSWORD` and `ADMIN_PASSWORD`).
3. Run `docker compose up -d`, then `docker compose logs -f`.

The first start downloads the game (about 4 GB) before the server begins listening. Leave `UPDATE_ON_START=true` for that start: with `false` and an empty `server-files` there is nothing to run, so the container reports `Nothing to start` and Docker restarts it until the files exist.

```yaml
# HamCult Conan Exiles Enhanced server. Copy .env.example to .env, then: docker compose up -d
# Images (linux/amd64 only): :latest and :wine run the Windows server under Wine, :native runs the Linux server.
name: conan-exiles-enhanced
services:
  conan-exiles-enhanced:
    image: ghcr.io/porkmagus/conan-exiles-enhanced-server:latest
    restart: unless-stopped
    container_name: conan-exiles-enhanced
    stop_grace_period: 180s
    ports:
      - 7777:7777/udp
      - 7778:7778/udp
      - 27015:27015/udp
      # RCON is reachable from this host only. Remove "127.0.0.1:" to expose it on the network.
      - 127.0.0.1:25575:25575/tcp
    env_file:
      - .env
    volumes:
      - ./server-files:/home/steam/server-files
```

To use the native server, change the image tag to `:native`.

**Arcane:** create a project, paste the Compose file above as the project's Compose file and the contents of `.env` as its environment file. Nothing else is needed. Arcane names the project after the Compose `name:` (`conan-exiles-enhanced`). Change values later in the project's environment editor and redeploy; Arcane's file workspace does not allow editing `.env`. Arcane must run as the same UID/GID as `PUID`/`PGID` (default `1000:1000`) to edit the generated files.

**`.env` rules** (they are Compose's rules, so they are the same in Arcane): spaces and commas need no quotes; wrap a value in single quotes if it contains `$` or `#` (for example `RCON_PASSWORD='pa$word#1'`), because an unquoted `$` is replaced and an unquoted ` #` starts a comment.

## Environment variables

| Variable | Default | Info |
|----------|---------|------|
| `PUID` / `PGID` | `1000` | User and group ID that own the files in `server-files` and run the server. Required: the default comes from `.env.example`, and the container exits if they are not set. |
| `UPDATE_ON_START` | `true` | Download and validate the server files on every start. `false` skips it, so it has to be `true` for the first start. |
| `PORT` | `7777` | UDP game port. The pinger port is always `PORT`+1. |
| `QUERY_PORT` | `27015` | UDP Steam query port (server browser). |
| `RCON_PORT` | `25575` | TCP RCON port. |
| `MAX_PLAYERS` | `40` | Maximum players. |
| `SERVER_NAME` | `Conan Exiles Enhanced Server` | Name shown in the server browser. |
| `SERVER_PASSWORD` | empty | Join password. Empty means a public server. The game writes its command line, password included, to `ConanSandbox/Saved/Logs/ConanSandbox.log`, and `:native` also to the container log, so the container warns when this is set. |
| `RCON_PASSWORD` | empty | RCON password. Needed for restart warnings and empty-server detection. |
| `ADMIN_PASSWORD` | empty | In-game admin password, written to `ServerSettings.ini` when set. |
| `MODS` | empty | Comma-separated Steam Workshop IDs, in load order (for example `3722388367,3720904511`). |
| `MAP` | `/Game/Maps/ConanSandbox/ConanSandbox` | Map to load. For a modded map, add its mod to `MODS` and set its map path. |
| `MOD_UPDATE_RESTART` | `false` | `true` restarts the server when a mod in `MODS` gets a Workshop update (checked every 10 minutes). |
| `RESTART_WARNING_MINUTES` | `5` | Whole minutes of in-game warning before a mod-update restart. |
| `RESTART_INTERVAL_HOURS` | `0` | Restart once the server has run this many whole hours and no players are online. `0` disables it. |

If you change `PORT`, `QUERY_PORT` or `RCON_PORT`, change the matching `ports:` lines in the Compose file too.

## Ports

| Port | Protocol | Purpose | Published as |
|------|----------|---------|--------------|
| 7777 | UDP | Game | all interfaces |
| 7778 | UDP | Pinger (`PORT`+1) | all interfaces |
| 27015 | UDP | Steam query | all interfaces |
| 25575 | TCP | RCON | `127.0.0.1` only |

RCON is published on the host's loopback interface only. Remove `127.0.0.1:` from the Compose file to reach it from other machines, and only then with a strong `RCON_PASSWORD`. The upstream image published this port on all interfaces; the loopback default here is deliberate.

## Persistence

`./server-files` is the only mount. It holds the game files, saves (`ConanSandbox/Saved`), configuration (`ConanSandbox/Saved/Config`) and mods (`ConanSandbox/Mods`). Back it up while the server is stopped. Edit `ServerSettings.ini` and other config files there while the server is stopped; the container rewrites only what is listed below.

On every start the container:

- sets `RconEnabled`, `RconPassword` and `RconPort` in the `[RconPlugin]` section of `Game.ini`, leaving every other section and key in that file alone;
- sets `AdminPassword` in `ServerSettings.ini` when `ADMIN_PASSWORD` is set;
- copies newer `.ini` files between `LinuxServer` and `WindowsServer`, so you can switch between `:native` and `:latest` with the same folder.

The Wine prefix lives inside the container, not in `server-files`, and is recreated when the container is recreated.

## Updates, mods and restarts

- **Server updates:** with `UPDATE_ON_START=true` every start runs DepotDownloader against the Steam depot and downloads what changed.
- **Mods:** every start compares each mod's Workshop update time with the installed copy and downloads only changed mods. An update is downloaded into a copy of the mod that replaces it when complete, so it needs free disk space for that mod twice; if it fails, the installed copy is used. `ConanSandbox/Mods/modlist.txt` is rebuilt from `MODS`, in that order. If `MODS` is empty, no mods are loaded and a `modlist.txt` left by an earlier run is removed.
- **Mod-update restart:** with `MOD_UPDATE_RESTART=true` a watchdog checks every 10 minutes, warns players over RCON, then restarts. If that update then fails to download, the watchdog does not restart for it again; the next start retries it.
- **Scheduled restart:** with `RESTART_INTERVAL_HOURS` above `0`, the watchdog restarts the server once it is older than that and nobody is online.
- **Restarting:** the server is stopped so that it saves the world, then the container exits and `restart: unless-stopped` starts it again. The server is ended as soon as it has saved, or after 150 s; `stop_grace_period: 180s` leaves room for that.

## Hardening (optional)

Both images run with `no-new-privileges` and with only these capabilities, which root needs to set the file owner, switch to the server's user and stop the server. Add to the service in the Compose file:

```
    security_opt: [no-new-privileges:true]
    cap_drop: [ALL]
    cap_add: [CHOWN, DAC_OVERRIDE, FOWNER, SETUID, SETGID, KILL]
```

## Logs

`docker compose ps` shows the container `healthy` once something answers on `QUERY_PORT`: the healthcheck sends one Steam A2S_INFO query and waits for a reply. It does not parse the reply, so it says the port is being served, not that a client could join yet.

`docker compose logs -f` shows plain text with fixed labels: `[INIT]`, `[UPDATE]`, `[MODS]`, `[START]`, `[STOP]`, `[RESTART]`, `[ OK ]`, `[INFO]`, `[WARN]`, `[ERROR]`. Colour is used only on an interactive terminal, and `NO_COLOR` turns it off. The game's own log follows the `[START]` line. Arcane's log viewer normalises what it displays — it trims leading spaces from every line and folds blank lines into `+N` groups — so the banner can look misaligned there. `docker compose logs`, `docker logs` and Arcane's log download show the stream itself.

## Troubleshooting

- **Permission denied on `server-files`:** `PUID`/`PGID` must match the user who edits the files (and Arcane's user). The container re-owns `server-files` to them on start.
- **Server not in the browser or can't be joined:** forward UDP `7777`, `7778` and `27015` and allow them in your firewall. The native image has a known server-browser limitation (see Images). Try a direct connection to `host:7777`.
- **RCON not connecting:** set `RCON_PASSWORD`, and connect from the host (`127.0.0.1`) unless you changed the Compose port line.
- **A mod did not load:** look for `[MODS]` and `[ERROR]` lines. A mod that failed to download is reported by ID; the server still starts.
- **Logs shared in public:** remove `SERVER_PASSWORD` first; the game writes its command line to its log file, and `:native` also to the container log.
- **A password with `$` or `#` is wrong:** see the `.env` rules above.
- **Download failed:** `[ERROR]` lines from the update step name the failure. A first install that fails exits, and Docker retries it. If an update cannot reach Steam and a server is already installed, the existing files are started and a warning is shown. If a download breaks off after changing files, the server is not started, because its files may be incomplete: the container exits and Docker retries until the download finishes.
- **`Nothing to start` and the container restarts:** `UPDATE_ON_START=false` was set before anything was installed. Set it to `true`, or point the `server-files` volume at an existing install, then restart.

## What has been verified

`docs/evidence/verification.md` lists which behaviours have an automated test, which were checked by hand and when, and which are still unverified.

## License and credits

Licensed under the [GNU General Public License v3.0](LICENSE).

This repository is derived from [indifferentbroccoli/conan-exiles-enhanced-server-docker](https://github.com/indifferentbroccoli/conan-exiles-enhanced-server-docker) (GPLv3) and is not endorsed by its authors. HamCult modified it from December 2026: Ubuntu 26.04 base, a WineHQ stable WoW64 variant, startup output, restart and shutdown handling, and CI. The full Git history is kept. Server files are downloaded from Steam with [DepotDownloader](https://github.com/SteamRE/DepotDownloader) (GPLv2); RCON uses [gorcon/rcon-cli](https://github.com/gorcon/rcon-cli) (MIT). Conan Exiles is a trademark of Funcom.
