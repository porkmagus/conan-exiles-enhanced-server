# HamCult startup banner standard

Every HamCult game-server image prints the same startup identity once per container start.

## Content, in order

1. The asset: the whole of [`scripts/branding`](../../scripts/branding), printed unmodified with `cat`
   (UTF-8, LF, every line, leading and internal spaces, separators and copy). Do not redraw, trim,
   prefix, filter or repeat it, and do not add the website again: the asset already carries it.
   It is copied into the image once, at `/branding`.
2. The game title (for example `Conan Exiles Enhanced Dedicated Server`).
3. One line with the real runtime: `<OS PRETTY_NAME> · <uname -m> · <runtime>`. The runtime is
   `native Linux`, or the output of `wine --version` for Wine images. Never hard-code a version.
4. A blank line.

## Colour

- Plain UTF-8 text by default, and always in non-TTY output (`docker logs`).
- On a terminal (`-t 1`, `TERM` not `dumb`, `NO_COLOR` unset) the whole asset is wrapped in amber `#D6A64C`:
  24-bit `38;2;214;166;76` when `COLORTERM` is `truecolor` or `24bit`, else 256-colour `38;5;179`
  when `TERM` contains `256color`, else uncoloured.
- No forced TTY, cursor movement, screen clearing or borders.

## Log lines

`[TAG]` padded to 8 columns, a space, then the message printed literally (`printf '%s'`, never as a
format string). Tags: `INIT`, `UPDATE`, `MODS`, `START`, `READY`, `STOP`, `RESTART` (cyan), `OK` (green, shown as
`[ OK ]`), `WARN` (yellow), `ERROR` (red), `INFO` (plain). Never print secrets.

## Reference implementation

`Banner` and `Log` in [`scripts/functions.sh`](../../scripts/functions.sh). Copy `scripts/branding`
verbatim and those two functions (and the `COLOR` detection above them); change only the game title.

## Arcane

Arcane v3.3.1 shows container logs through `NormalizeContainerLine` (`backend/pkg/ws/parse.go`), which
runs `strings.TrimSpace` on every line, so indentation is lost in its log viewer, and its viewer folds
blank lines into the previous entry (`+N`). `docker logs` and Arcane's log download show the asset
exactly. Do not work around this in the image.
