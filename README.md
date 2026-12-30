<p align="center">
  <a href="https://hamcult.com"><img src="assets/readme/hero.webp" alt="HamCult: a pig wizard stirring a glowing cauldron beside the HamCult name in gothic lettering" width="1000"></a>
</p>

<h1 align="center">Conan Exiles Enhanced Dedicated Server</h1>

<p align="center">Host a Conan Exiles Enhanced server in Docker, with automatic server updates, Steam Workshop mods and restarts.</p>

<p align="center">
  <strong><a href="#quick-start">Quick start</a></strong> ·
  <a href="#server-images">Server images</a> ·
  <a href="docs/configuration.md">Configuration</a> ·
  <a href="#documentation">Docs</a> ·
  <a href="https://github.com/porkmagus/conan-exiles-enhanced-server/pkgs/container/conan-exiles-enhanced-server">Package</a> ·
  <a href="https://hamcult.com">hamcult.com</a>
</p>

<p align="center"><picture><img src="assets/readme/divider.svg" alt="" width="900"></picture></p>

## Quick start

**You need** a Linux `amd64` host with Docker Engine and Compose v2, about 25 GB of disk, 8 GB of RAM (16 GB for several players) and 2 CPU cores (4+ recommended). Forward UDP `7777`, `7778` and `27015` to it.

**1. Get the two files**, [`docker-compose.yml`](docker-compose.yml) and [`.env.example`](.env.example), and copy the second to `.env`:

```sh
mkdir conan-server && cd conan-server
curl -fsSLO https://raw.githubusercontent.com/porkmagus/conan-exiles-enhanced-server/main/docker-compose.yml
curl -fsSLO https://raw.githubusercontent.com/porkmagus/conan-exiles-enhanced-server/main/.env.example
[ -e .env ] || cp .env.example .env
```

**2. Edit `.env`.** Set at least these, and keep the other lines:

```dotenv
SERVER_NAME=My Exiles Server
RCON_PASSWORD='choose-a-long-password'
ADMIN_PASSWORD='choose-another-password'
```

Keep the single quotes if a value contains `$` or `#`. `SERVER_PASSWORD` is the join password; empty means anyone can join.

**3. Start it** and follow the log:

```sh
docker compose up -d
docker compose logs -f
```

> [!IMPORTANT]
> The first start downloads about 4 GB before the server listens. Leave `UPDATE_ON_START=true` for it: with `false` there is nothing to run yet, and the container keeps restarting.

### Arcane

1. Create a project and paste the Compose file below as its Compose file.
2. Paste the contents of [`.env.example`](.env.example) as its environment file and set the same values as above.
3. Deploy. The project takes its name, `conan-exiles-enhanced`, from the Compose file.

Arcane must run with the same user and group ID as `PUID`/`PGID` (default `1000`) to edit the server's files. [More about Arcane](docs/installation.md#arcane).

<details>
<summary><strong>Show docker-compose.yml to copy</strong></summary>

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

</details>

## Server images

| Tag | Runs | Choose it when |
|-----|------|----------------|
| `:latest` or `:wine` | Windows server under Wine | **Default.** The tested choice; both tags are the same image. |
| `:native` | Native Linux server | You want to avoid Wine and can do without a confirmed listing in the in-game server browser, which is unverified. |

Both are Linux `amd64` only. To switch, change the tag on the `image:` line of the Compose file. [Image details](docs/installation.md#images).

## Configuration

Change `.env`, then run `docker compose up -d` again, or redeploy in Arcane.

- **Mods:** list Workshop IDs in `MODS`, separated by commas, in load order.
- **Restart after mod updates:** set `MOD_UPDATE_RESTART=true`. Players are warned first if `RCON_PASSWORD` is set.
- **Restart for mod updates only when empty:** set `MOD_UPDATE_RESTART_WHEN_EMPTY=true` (needs `RCON_PASSWORD`). `MOD_UPDATE_CHECK_SECONDS` (default `60`) is how often it re-checks once an update is waiting.
- **Scheduled restarts:** set `RESTART_INTERVAL_HOURS`. Only an empty server is restarted, and it needs `RCON_PASSWORD`.
- **Map, ports, player limit and the rest:** see [all variables](docs/configuration.md#environment-variables). A changed port also needs its `ports:` line in the Compose file changed.

Game files, saves, settings and mods all live in `./server-files`. Stop the server before you back it up or edit its config files.

> [!WARNING]
> RCON is reachable only from the host itself. Keep it that way. The game also writes `SERVER_PASSWORD` to its log, so [remove it before sharing logs](docs/troubleshooting.md#sharing-logs).

## Documentation

| Page | Covers |
|------|--------|
| [Installation](docs/installation.md) | Requirements, images, ports, Arcane, first start |
| [Configuration](docs/configuration.md) | Every variable, mods, maps, config files |
| [Operations](docs/operations.md) | Backups, updates, restarts, logs, hardening |
| [Troubleshooting](docs/troubleshooting.md) | Joining, RCON, mods, downloads, permissions |
| [Verification](docs/evidence/verification.md) | What is tested, checked by hand or unverified |

For the Legacy edition, see [HamCult's Conan Exiles Legacy server](https://github.com/porkmagus/conan-exiles-legacy-server).

<p align="center"><picture><img src="assets/readme/divider.svg" alt="" width="900"></picture></p>

## License and credits

Licensed under the [GNU General Public License v3.0](LICENSE).

This repository is derived from [indifferentbroccoli/conan-exiles-enhanced-server-docker](https://github.com/indifferentbroccoli/conan-exiles-enhanced-server-docker) (GPLv3) and is not endorsed by its authors. HamCult modified it from December 2026: Ubuntu 26.04 base, a WineHQ stable WoW64 variant, startup output, restart and shutdown handling, and CI. The full Git history is kept. Server files are downloaded from Steam with [DepotDownloader](https://github.com/SteamRE/DepotDownloader) (GPLv2); RCON uses [gorcon/rcon-cli](https://github.com/gorcon/rcon-cli) (MIT). Conan Exiles is a trademark of Funcom.
