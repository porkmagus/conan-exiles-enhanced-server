<!--
HamCult server image README template. Copy to README.md, replace every {{PLACEHOLDER}},
delete what does not apply. Keep it short and true: every claim must be something the
image actually does. Rules that apply to every HamCult server image:
  - One deployment file: the root docker-compose.yml, with .env.example and `env_file: .env`.
  - The Compose block below is a verbatim copy of docker-compose.yml (CI diffs them). Its fence
    lines stay unindented, with a blank line on each side, and it is the only `yaml` fence.
  - No `platform:` key; state the architecture in prose. No badges, ads or hosting links.
  - Art: copy assets/readme/ and scripts/hamcult.png. hero.webp and divider.svg name no game, so they
    fit every image. The divider is used twice, with an empty alt text.
  - Plain English headings. The README covers deploying; the reference goes in docs/:
      docs/installation.md     requirements, images, environment file rules, first start, ports, Arcane
      docs/configuration.md    every variable with its default, mods, files the container rewrites
      docs/operations.md       data and backups, updates, restarts, health, logs, hardening
      docs/troubleshooting.md  one heading per symptom, then cause and fix; sharing logs
      docs/evidence/verification.md  what is tested, checked by hand or unverified
    Each page starts with links to the README and the other pages. State each fact in full once
    and link to it from elsewhere.
-->
<p align="center">
  <a href="https://hamcult.com"><img src="assets/readme/hero.webp" alt="HamCult: a pig wizard stirring a glowing cauldron beside the HamCult name in gothic lettering" width="1000"></a>
</p>

<h1 align="center">{{GAME}} Dedicated Server</h1>

<p align="center">{{ONE_SENTENCE_DESCRIPTION}}</p>

<p align="center">
  <strong><a href="#quick-start">Quick start</a></strong> ·
  <a href="#server-images">Server images</a> ·
  <a href="docs/configuration.md">Configuration</a> ·
  <a href="#documentation">Docs</a> ·
  <a href="https://github.com/porkmagus/{{REPO}}/pkgs/container/{{IMAGE}}">Package</a> ·
  <a href="https://hamcult.com">hamcult.com</a>
</p>

<p align="center"><picture><img src="assets/readme/divider.svg" alt="" width="900"></picture></p>

## Quick start

**You need** {{HOST_REQUIREMENTS}}. Forward {{PORTS_TO_FORWARD}} to it.

**1. Get the two files**, [`docker-compose.yml`](docker-compose.yml) and [`.env.example`](.env.example), and copy the second to `.env`:

```sh
mkdir {{FOLDER}} && cd {{FOLDER}}
curl -fsSLO https://raw.githubusercontent.com/porkmagus/{{REPO}}/main/docker-compose.yml
curl -fsSLO https://raw.githubusercontent.com/porkmagus/{{REPO}}/main/.env.example
[ -e .env ] || cp .env.example .env
```

**2. Edit `.env`.** Set at least these, and keep the other lines:

```dotenv
{{VARIABLES_TO_SET_WITH_PLACEHOLDER_VALUES}}
```

Keep the single quotes if a value contains `$` or `#`.

**3. Start it** and follow the log:

```sh
docker compose up -d
docker compose logs -f
```

> [!IMPORTANT]
> {{WHAT_THE_FIRST_START_DOES_AND_NEEDS}}

### Arcane

1. Create a project and paste the Compose file below as its Compose file.
2. Paste the contents of [`.env.example`](.env.example) as its environment file and set the same values as above.
3. Deploy. The project takes its name, `{{PROJECT_NAME}}`, from the Compose file.

Arcane must run with the same user and group ID as `PUID`/`PGID` (default `1000`) to edit the server's files. [More about Arcane](docs/installation.md#arcane).

<details>
<summary><strong>Show docker-compose.yml to copy</strong></summary>

```yaml
{{PASTE docker-compose.yml VERBATIM}}
```

</details>

## Server images

| Tag | Runs | Choose it when |
|-----|------|----------------|
| `:{{TAG}}` | {{WHAT_IT_RUNS}} | {{WHEN_TO_CHOOSE_IT_AND_KNOWN_LIMITATIONS}} |

{{ARCHITECTURE_NOTE}} To switch, change the tag on the `image:` line of the Compose file. [Image details](docs/installation.md#images).

## Configuration

Change `.env`, then run `docker compose up -d` again, or redeploy in Arcane.

- **{{COMMON_TASK}}:** {{VARIABLE_AND_WHAT_TO_KNOW}}
- **Everything else:** see [all variables](docs/configuration.md#environment-variables).

{{WHAT_IS_MOUNTED_AND_WHAT_LIVES_IN_IT}} Stop the server before you back it up or edit its config files.

> [!WARNING]
> {{SECURITY_NOTE_SUCH_AS_RCON_EXPOSURE_OR_PASSWORDS_IN_LOGS}}

## Documentation

| Page | Covers |
|------|--------|
| [Installation](docs/installation.md) | Requirements, images, ports, Arcane, first start |
| [Configuration](docs/configuration.md) | {{CONFIGURATION_TOPICS}} |
| [Operations](docs/operations.md) | Backups, updates, restarts, logs, hardening |
| [Troubleshooting](docs/troubleshooting.md) | {{TROUBLESHOOTING_TOPICS}} |
| [Verification](docs/evidence/verification.md) | What is tested, checked by hand or unverified |

<p align="center"><picture><img src="assets/readme/divider.svg" alt="" width="900"></picture></p>

## License and credits

Licensed under the [{{LICENSE_NAME}}](LICENSE).

{{UPSTREAM_ATTRIBUTION_AND_MODIFICATION_NOTICE_WITH_DATE}} {{THIRD_PARTY_TOOLS_AND_LICENSES}}
