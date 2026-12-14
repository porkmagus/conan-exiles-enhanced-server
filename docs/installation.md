# Installation

[Back to the README](../README.md) · [Configuration](configuration.md) · [Operations](operations.md) · [Troubleshooting](troubleshooting.md)

The [quick start](../README.md#quick-start) has the commands. This page has the details behind them.

## Requirements

- A Linux `amd64` host with Docker Engine and the Docker Compose plugin (v2). ARM64 is not supported.
- Around 25 GB of disk, 8 GB of RAM (16 GB recommended for several players) and 2 CPU cores (4+ recommended). These are estimates, not guarantees; mods and large worlds need more.
- UDP `7777`, `7778` and `27015` forwarded to the host and allowed by its firewall.

## Images

All images are Linux `amd64` containers, including the Wine one.

| Tag | Server |
|-----|--------|
| `ghcr.io/porkmagus/conan-exiles-enhanced-server:latest` | Windows server under WineHQ stable (WoW64). Same image as `:wine`. |
| `ghcr.io/porkmagus/conan-exiles-enhanced-server:wine` | Same image as `:latest`. |
| `ghcr.io/porkmagus/conan-exiles-enhanced-server:native` | Native Linux server. |

`:latest` (Wine) is the tested default. The native server's listing in the in-game server browser has not been verified to work.

Both are built on Ubuntu 26.04 LTS. Tags move when a change is merged to `main` and its CI passes, and every weekend, when the images are rebuilt with Ubuntu's updates. Each build also keeps a tag of its own; see [Server updates](operations.md#server-updates).

### Switching between Wine and native

Change the tag on the `image:` line and recreate the container. Back up `server-files` first. Both variants use the same `ConanSandbox/Saved` folder, and the container copies the newer config files across. The other variant's server files still have to be downloaded, so keep `UPDATE_ON_START=true` for the first start after a switch.

## Environment file

Copy [`.env.example`](../.env.example) to `.env` next to `docker-compose.yml`. The Compose file reads it through `env_file`, so it has to exist.

The syntax rules are Compose's, so they are the same in Arcane:

- Spaces and commas need no quotes.
- Wrap a value in single quotes if it contains `$` or `#`, for example `RCON_PASSWORD='pa$word#1'`. An unquoted `$` is replaced, and an unquoted ` #` starts a comment.

`PUID` and `PGID` are required. Set `SERVER_NAME`, `RCON_PASSWORD` and `ADMIN_PASSWORD` too. Every variable is listed in [Configuration](configuration.md#environment-variables).

## First start

The first start downloads the game (about 4 GB) before the server begins listening. How long that takes depends on your connection and disk.

Leave `UPDATE_ON_START=true` for that start. With `false` and an empty `server-files` there is nothing to run, so the container reports `Nothing to start` and Docker restarts it until the files exist.

A `healthy` container means something answers on the query port. It does not prove that a player can join or that the server is in the browser; see [Health](operations.md#health).

## Ports

| Port | Protocol | Purpose | Published as |
|------|----------|---------|--------------|
| 7777 | UDP | Game | all interfaces |
| 7778 | UDP | Pinger (`PORT`+1) | all interfaces |
| 27015 | UDP | Steam query | all interfaces |
| 25575 | TCP | RCON | `127.0.0.1` only |

If you change `PORT`, `QUERY_PORT` or `RCON_PORT` in `.env`, change the matching `ports:` lines in the Compose file too. The pinger port follows `PORT`.

RCON is published on the host's loopback interface only. The upstream image published this port on all interfaces; the loopback default here is deliberate. Removing `127.0.0.1:` from the Compose file makes RCON reachable from other machines. Do that only if you must, and only with a strong `RCON_PASSWORD`.

## Arcane

Create a project, paste [`docker-compose.yml`](../docker-compose.yml) as the project's Compose file and the contents of [`.env.example`](../.env.example) as its environment file, then set your values. Nothing else is needed.

- Arcane names the project after the Compose `name:` (`conan-exiles-enhanced`).
- Change values later in the project's environment editor and redeploy. Arcane's file workspace does not allow editing `.env`.
- Arcane must run as the same UID/GID as `PUID`/`PGID` (default `1000:1000`) to edit the generated files.
