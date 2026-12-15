# HamCult startup banner standard

Every HamCult game-server image prints the same startup identity once per container start.

## Content, in order

1. The asset: the whole of [`scripts/branding`](../../scripts/branding), printed unmodified with `cat`
   (UTF-8, LF, every line, leading and internal spaces, separators and copy). Do not redraw, trim,
   prefix, filter or repeat it, and do not add the website again: the asset already carries it.
   It is copied into the image once, at `/branding`.
2. The game title (for example `Conan Exiles Enhanced Dedicated Server`).
3. One line with the real runtime and image: `<OS PRETTY_NAME> · <uname -m> · <runtime> · image <commit>`.
   The runtime is `native Linux`, or the output of `wine --version` for Wine images. The commit is the
   first 7 characters of `/etc/hamcult-revision`, written from the `REVISION` build argument; without
   one it reads `local build`. Never hard-code a version.
4. A blank line.

## Colour

- Plain UTF-8 text by default, and always in non-TTY output (`docker logs`).
- On a terminal (`-t 1`, `TERM` not `dumb`, `NO_COLOR` unset) the accent is HamCult hot pink `#E34C86`:
  24-bit `38;2;227;76;134` when `COLORTERM` is `truecolor` or `24bit`, else 256-colour `38;5;168`
  when `TERM` contains `256color`, else basic magenta `35`. The whole asset is wrapped in it, the game
  title is bold in it, and the runtime line is dim (`2`).
- No forced TTY, cursor movement, screen clearing or borders.

## Log lines

`[TAG]` padded to 8 columns, a space, then the message printed literally (`printf '%s'`, never as a
format string). Tags: `INIT`, `UPDATE`, `MODS`, `BACKUP`, `START`, `STOP`, `RESTART` (bold accent), `OK` (bold
green, shown as `[ OK ]`), `READY` (bold green), `WARN` (bold yellow), `ERROR` (bold red), `INFO` (plain).
A finished step reads `<what> · <facts> · <seconds> s`. Never print secrets.

## Reference implementation

`Banner` and `Log` in [`scripts/functions.sh`](../../scripts/functions.sh). Copy `scripts/branding`
verbatim and those two functions (and the `COLOR` detection above them); change only the game title.

## Arcane

Arcane v3.3.1 shows container logs through `NormalizeContainerLine` (`backend/pkg/ws/parse.go`), which
runs `strings.TrimSpace` on every line, so indentation is lost in its log viewer, and its viewer folds
blank lines into the previous entry (`+N`). `docker logs` and Arcane's log download show the asset
exactly. Do not work around this in the image.
