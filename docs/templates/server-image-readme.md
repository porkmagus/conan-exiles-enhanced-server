<!--
HamCult server image README template. Copy to README.md, replace every {{PLACEHOLDER}},
delete what does not apply. Keep it short and true: every claim must be something the
image actually does. Rules that apply to every HamCult server image:
  - One deployment file: the root docker-compose.yml, with .env.example and `env_file: .env`.
  - The Compose block below is a verbatim copy of docker-compose.yml (CI diffs them).
  - No `platform:` key; state the architecture in prose. No badges, ads or hosting links.
  - Logo: use the owner-supplied file in the repository (scripts/hamcult.png), centred.
-->
<p align="center">
  <img src="scripts/hamcult.png" alt="HamCult" width="480">
</p>

<h1 align="center">{{GAME}} Dedicated Server</h1>

<p align="center">{{ONE_SENTENCE_DESCRIPTION}}<br><a href="https://hamcult.com">hamcult.com</a></p>

## Images

All images are Linux `{{ARCH}}` containers. {{ARCH_NOTE}}

| Tag | Server |
|-----|--------|
| `ghcr.io/porkmagus/{{IMAGE}}:{{TAG}}` | {{WHAT_IT_RUNS}} |

{{KNOWN_LIMITATIONS_AS_A_BLOCKQUOTE_OR_DELETE}}

## Prerequisites

- {{HOST_REQUIREMENTS}}
- {{PORTS_TO_FORWARD}}

## Quick start

1. Put `docker-compose.yml` and `.env.example` in a folder and copy `.env.example` to `.env`.
2. Edit `.env`.
3. `docker compose up -d`, then `docker compose logs -f`.

```yaml
{{PASTE docker-compose.yml VERBATIM}}
```

**Arcane:** create a project named `{{PROJECT_NAME}}`, paste the Compose file and the contents of `.env`. Nothing else is needed. Arcane must run as the same UID/GID as `PUID`/`PGID`.

**`.env` rules** (Compose's rules, also used by Arcane): spaces and commas need no quotes; wrap a value in single quotes if it contains `$` or `#`.

## Environment variables

| Variable | Default | Info |
|----------|---------|------|
| `PUID` / `PGID` | `1000` | Owner of the files in the mounted folder. |
| {{VARIABLE}} | {{DEFAULT}} | {{WHAT_IT_DOES}} |

## Ports

| Port | Protocol | Purpose | Published as |
|------|----------|---------|--------------|
| {{PORT}} | {{PROTO}} | {{PURPOSE}} | {{all interfaces / 127.0.0.1 only}} |

## Persistence

{{WHAT_IS_MOUNTED_AND_WHAT_LIVES_IN_IT}} {{FILES_THE_CONTAINER_REWRITES_ON_START}}

## Updates, mods and restarts

{{HOW_UPDATES_MODS_AND_RESTARTS_WORK_AND_WHICH_VARIABLES_CONTROL_THEM}}

## Logs

{{LABELS_USED}} Colour is used only on an interactive terminal, and `NO_COLOR` turns it off.

## Troubleshooting

- **{{SYMPTOM}}:** {{CAUSE_AND_FIX}}

## License and credits

Licensed under the [{{LICENSE_NAME}}](LICENSE).

{{UPSTREAM_ATTRIBUTION_AND_MODIFICATION_NOTICE_WITH_DATE}} {{THIRD_PARTY_TOOLS_AND_LICENSES}}
