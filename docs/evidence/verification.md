# What is verified, and how

This file records the evidence behind the behaviours this image claims, so a
future change can tell which of them a test still covers and which were checked
once by hand. It is a snapshot, not a guarantee: the dates are when each check
ran, and the entry is only as good as the commit it was run against.

## Automated, on every push and pull request

`.github/workflows/ci.yml` runs, for both the `native` and the `wine` image:

| Check | What it proves |
|---|---|
| `lint` | every script parses (`bash -n`), the Compose file matches the README copy, the banner asset is the approved one, tags are the expected ones |
| `smoke.sh` | base system (Ubuntu 26.04, amd64, no foreign architectures, `steam` at 1000:1000), WineHQ stable 11.0.0.0 WoW64 runs 64- and 32-bit code, the banner in the image is byte-identical to `scripts/branding` and is printed first, `Game.ini` keeps sections the container does not own, an empty `MODS` removes a stale `modlist.txt`, the A2S healthcheck fails with nothing listening and passes when something answers, mod IDs and Workshop replies are parsed as intended, `PUID`/`PGID` are applied and a missing server is reported with a non-zero exit |
| `lifecycle.sh` | stop and restart logic with stand-in servers: graceful stop (Wine and native), a Wine process that outlives the graceful wait, "server not found", scheduled restart when empty, scheduled restart with a lingering process, no restart while players are online, mod-update restart with warnings, no restart for a mod that never installed, and a stop that arrives while the start script is still downloading |
| registry rehearsal | the tested image can be pushed and pulled by tag, and carries the committing SHA in `org.opencontainers.image.revision` |

Pull-request runs stop there. A push to `main` publishes: `:latest` and `:wine`
(one digest, the tested Wine image) and `:native` (the tested native image).

## Checked by hand, once

| Check | Result | Date |
|---|---|---|
| Published tags contain the expected revision and are pullable anonymously | `:latest`/`:wine` = `sha256:017acf70…` (revision `5dd283b`), `:native` = `sha256:d1a4bdec…`, all three on the same revision | 2026-12-14 |
| An Arcane project built from the root Compose file and `.env.example` pulls `:latest` from GHCR | `Downloaded newer image`, digest equal to the published one; container created with `server-files` at `1000:1000` | 2026-12-14 |
| The stored Compose file is the one in the repository | `compose.yaml` in the project directory byte-identical to `docker-compose.yml` | 2026-12-14 |
| Arcane's log stream shows the banner | the first eleven lines, trimmed the way Arcane trims them, equal `scripts/branding`; the title, OS and runtime lines follow | 2026-12-14 |
| Stop time, memory and warm start time against the pre-finalization baseline | equal; measured over three paired trials | see the finalization PR |
| A fresh start's download time against the baseline | inconclusive: Steam download time dominates and is noisy | see the finalization PR |

## Not verified

| Check | Why, and what would be needed |
|---|---|
| A restart of the real game after the stop fix | the logic is covered by `lifecycle.sh` with stand-ins; the real thing needs a warm start (~3 min) and a stop (~31 s) against an installed server |
| A real Steam server update | needs a server on an older build to update from, which is not available once the current build is installed |
| The native image appearing in the in-game server browser | the direct connection works; the browser listing is a documented limitation of the native build |
| Arcane's normal-viewer rendering of the banner | Arcane trims every line and folds blank lines into `+N` rows; the same tool alters the upstream asset, so the rendering is accepted as normal and the untrimmed asset is available through Arcane's log download |
| Logo provenance beyond the commit that added it | `scripts/hamcult.png` was named and committed by the repository owner; the upstream repository this image is derived from contains no images at all, only a plain-text `branding` banner (its own wordmark), so nothing in that file was copied from upstream. The banner's *format* — a text asset printed first — comes from upstream; its content is HamCult's. |

## Known behaviour, not a defect

- A container started with `UPDATE_ON_START=false` and nothing in `server-files`
  has nothing to run: it logs `Nothing to start`, exits, and Docker restarts it
  until the files exist.
- A deploy through Arcane of a project that starts no game ends
  `container … is unhealthy`, because the healthcheck is the A2S query and there
  is no server to answer it. It says nothing about the image or the pull.
- `org.opencontainers.image.created` is inherited from the `ubuntu:26.04` base,
  so every tag reports the base image's build date.
