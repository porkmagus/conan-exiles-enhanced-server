# HamCult Server Codex — README redesign

## Assignment

Act as a senior brand designer, GitHub UX designer, technical writer and documentation engineer. Implement a documentation-only redesign of `porkmagus/conan-exiles-enhanced-server` (https://github.com/porkmagus/conan-exiles-enhanced-server). Work from the current checkout, not assumptions or this brief's snapshot. Inspect `README.md`, `docker-compose.yml`, `.env.example`, `Dockerfile`, relevant scripts, `.github/workflows/`, existing docs, license and branding before editing. Read any repository agent instructions first. Preserve unrelated work. Deliver implemented files, not just suggestions.

The goal is an unmistakably HamCult, premium-looking GitHub landing page that gets a server administrator from discovery to deployment as quickly as possible. **Ornate artwork; ruthless editorial simplicity; modern usability.**

## Art direction (mandatory)

Use the supplied `reference/hamcult.webp` as the authoritative style reference and inspect the existing `scripts/hamcult.png`. The design is a **hot-pink occult medieval illuminated manuscript fused with black-metal cover art and sword-and-sorcery engravings**. Not a pastel pink manuscript, generic fantasy template, corporate Docker README or neon cyberpunk dashboard.

- Use near-black, wine-black, deep burgundy, hot pink/magenta, pale rose highlights and restrained candle-wax bone tones. Suggested palette: `#100A10`, `#361020`, `#8C2454`, `#E34C86`, `#FF91BE`, `#F3CBD9`. Tune against the actual reference rather than treating these as exact sampled colors.
- Echo the pig wizard, cauldron, ritual books, candles, skulls, crescent moons, sigils and sharp gothic letterforms. Use weathered, engraved or inked textures, asymmetrical marginalia, medieval manuscript ornament and controlled pink luminescence. Keep the pig wizard recognizable; do not replace it with a generic mascot.
- Use the existing HamCult mark as the hero's central identity. Create a cohesive small visual system: a wide hero, one slender engraved ornamental divider, and optional small manuscript accents only if useful. Do not stretch the logo, bury it in a new frame, or repeat a huge banner at every heading.
- The project title must be legible as real text (including on mobile); do not use Unicode blackletter for prose. Art may be lavish, but instructions must be clean, concise, and plain English. Avoid forced roleplay and headings such as “Invocation” that obscure practical navigation.
- Use original matching ornamental assets, not random internet imagery or unlicensed fonts. Prefer transparent backgrounds or deliberately bounded dark panels that work on GitHub light and dark themes. Use an image-capable tool if available; otherwise create tasteful original vector ornaments. Never claim hand-illustrated artwork or rendered previews you did not produce.
- GitHub-safe Markdown and supported HTML only. No custom page CSS, scripts, iframes, remote rendering services, sprawling badge rows or entire README rendered as an image. Text, commands, and links must remain selectable, searchable and accessible. Use meaningful alt text for informative images and empty alt text for purely decorative assets. Keep images responsive and reasonably small; prefer local assets in `assets/readme/`, reusing existing artwork where appropriate. Do not alter runtime or terminal branding merely to support README visuals.

## Editorial architecture

The reader should understand the project, choose the correct server image and reach a working deployment path in seconds. Aim for roughly 350–550 words of primary prose (excluding code, tables and required notices), with fewer sections if feasible; the target is not a reason to remove essential instructions. No generic marketing, repeated feature lists, duplicate instructions, invented statistics, biographies, or filler. Use plain English headings and a compact row of real navigation links near the top. Keep the critical instructions visible, not hidden behind multiple clicks.

Suggested order:

1. Hero with HamCult identity, real H1 “Conan Exiles Enhanced Dedicated Server”, one concise description (Docker hosting, automatic server updates, Steam Workshop mods and restarts), links to Quick start, Configuration, Docs, and Releases or Packages if actually useful and valid.
2. Quick start: minimal verified prerequisites, files to obtain, `.env` creation, essential credentials, launch/log commands. Provide direct relative links to the existing Compose and environment template. Mention the first-download behavior and `UPDATE_ON_START=true` first-run requirement. Include a short Arcane deployment route (see below). Keep any required warnings next to the relevant action.
3. Server images: compact Wine vs native choice, preferably adjacent to quick start. `:latest` and `:wine` currently refer to the same Wine build, and `:native` is the native Linux alternative; Wine is the tested default. Native in-game browser listing is unverified. Both Linux amd64 only. Recheck all details against current sources.
4. Configuration and operations: only a few high-value entry points in the README (server name/passwords, mods, restart settings, persistent data). Link to the authoritative full reference and troubleshooting documentation.
5. Compact docs navigation and license/credits. Retain proper GPLv3 attribution, upstream link, non-endorsement and relevant trademark/dependency notices. Do not remove legal notices to hit a word count.

## Repo-specific technical constraints

The inspected main README currently includes an exact fenced copy of `docker-compose.yml`. **CI explicitly tests that the README copy matches the canonical Compose file and that exactly one Compose file exists.** Inspect `.github/workflows/ci.yml` and any helper used to extract or compare the block. Preserve the exact canonical YAML fence in README (including comments, indentation and expected fence type), ideally in a GitHub-supported details block if that still passes the existing checker and is easy to find. Do not remove it, hand-edit the YAML, add another Compose file, or weaken CI to permit a shorter README. If a collapsed block fails validation, leave the canonical block visible. It must remain easy for Arcane users to copy. Keep `docker-compose.yml` and `.env.example` canonical and unchanged in this documentation-only task.

Current snapshot to verify against checkout:

- Image: `ghcr.io/porkmagus/conan-exiles-enhanced-server:latest`; `:wine` alias; `:native` alternative.
- Linux amd64; Docker Engine + Compose v2; approximately 25 GB disk, 8 GB RAM (16 GB recommended for several players), 2 cores (4+ recommended). These are documented estimates, not guarantees.
- Public UDP 7777, 7778, 27015; RCON TCP 25575 loopback-only by default. Keep the secure default; never suggest broad RCON exposure as a normal step. Changing ports requires corresponding Compose mappings.
- `.env.example` contains PUID/PGID, UPDATE_ON_START, SERVER_NAME, SERVER_PASSWORD, RCON_PASSWORD, ADMIN_PASSWORD, MODS, ports, MAX_PLAYERS and restart settings. Reconcile current scripts and docs for optional values including MAP; distinguish required values from recommended settings. Show placeholder secrets only. Preserve Compose quoting guidance for `$` and `#`.
- Arcane: use the canonical Compose and environment file contents in the project editors, not invented file-workspace workflows; preserve UID/GID permission guidance and the actual project name behavior. Do not imply the current Compose is environment-file-free or change it to be so.
- First boot downloads roughly 4 GB; preserve the empty-install/update-disabled restart issue. Do not promise instant readiness. A healthcheck/A2S reply is not proof that a player can join or that the server is visible in the browser.
- `./server-files` holds game data, saves, settings and mods. Back up and edit relevant config while stopped. Keep exact persistence and INI ownership/sync behavior in docs.
- Preserve ordered Workshop IDs, atomic mod replacement/fallback semantics, restart warning and empty-server rules, download failure behavior, and the warning that game logs can expose join passwords. No fabricated feature or security guarantees.
- Preserve `docs/evidence/verification.md` and existing evidence/templates. Distinguish automated tests, real-game tests, and unverified behaviors. Do not turn dated test evidence into blanket claims or assert client joins, browser visibility or Arcane viewer rendering that were not verified.

## Documentation migration

Audit the current README section by section. Move detailed, useful material into a small set of durable Markdown docs, reusing existing documentation where it fits. Suggested structure (adapt to avoid duplication):

- `docs/installation.md`: full Docker/Arcane setup, images, prerequisites, ports, environment syntax and first boot.
- `docs/configuration.md`: complete environment variable reference, defaults, map, mod order and configuration ownership.
- `docs/operations.md`: persistence, backups, server/mod updates, restart mechanics, logs and optional hardening.
- `docs/troubleshooting.md`: existing actionable failure cases, including permissions, server browser, RCON, mod failures, download failures and secret redaction.
- `docs/evidence/verification.md`: retain existing evidence and link to it; do not rewrite historical records for aesthetics.

Combine pages if that produces a simpler navigation scheme. Do not create a docs framework, a second static site or redundant copies of the same reference. Update existing links/anchors when moving sections; keep the license and upstream credits easy to find. Document contradictions or unclear behavior rather than quietly changing runtime code or guessing.

## Implementation and acceptance gates

1. Inspect and inventory current facts, links, CI assertions, and logo assets. Note current branch and dirty worktree. Identify what remains prominent vs what moves to docs.
2. Implement a cohesive visual layout, optimized local assets, concise README and migrated reference documentation. Make actual changes in the worktree; no need for approval between routine design steps.
3. Validate every relative link, image path, anchor, heading, and code fence. Confirm each operational detail from the old README is either retained, migrated, or explicitly identified as redundant/outdated with evidence. Preserve attribution and safety caveats.
4. Verify the README's Compose fence matches the canonical file using the existing CI check; run the applicable docs/lint checks and `docker compose config` with a temporary non-secret env if the tooling is available. Do not launch a game server or download game data for a docs-only task. Do not change tests, workflows, images, scripts, deployment defaults, license, or production infrastructure. Never commit a live `.env`.
5. Inspect GitHub-flavored Markdown rendering at desktop and mobile widths in both light/dark themes if possible. Check that hero text is legible, art doesn't overwhelm, and links are navigable. A local approximation is not proof of actual GitHub rendering; state precisely what was inspected. If rendering tools are unavailable, report the limitation and provide an inspectable local preview if feasible. No fake screenshots or passing claims.
6. Show a concise handoff: changed files, before/after word count (same method), what was moved or removed, exact checks/results, visual preview paths if produced, known caveats and any decisions requiring owner review. No commits, pushes, PRs, tags or releases unless separately authorized.

## Definition of done

A visitor can identify the project immediately, choose Wine vs native without ambiguity, find and follow the correct deployment instructions, and find advanced options with one obvious click. The page belongs aesthetically to the uploaded HamCult reference, without sacrificing accessibility or GitHub compatibility. Nothing technically significant is lost, and the original CI contract remains intact.
