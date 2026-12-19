"""Sums up the warnings and errors in the game's log as [GAME] lines: each new kind once, repeats as counts.

init.sh starts it beside the server, as the steam user. It only reads the log file. Nothing waits for it, so
if it ends or falls behind, the server runs on and the raw lines are still in the container log and the file.
The rules come from real logs: docs/evidence/log-intelligence.md.
"""
import os, re, sys, time

LOG = "/home/steam/server-files/ConanSandbox/Saved/Logs/ConanSandbox.log"
READY = "/tmp/ready"
SETTLE = 120          # s after the server is up in which the game still logs the end of its loading
INTERVAL = 600        # s between two sums of repeats; doubles up to MAX_INTERVAL until something new comes
MAX_INTERVAL = 3600
NEW_PER_INTERVAL = 8  # new warnings, and as many new errors, shown in INTERVAL seconds
NEW_PER_CATEGORY = 4  # of these from one log category, so that none can crowd out the others
KINDS = 500           # kinds of messages remembered
VARIANTS = 100        # different messages of one kind remembered
MODS = 1000           # mods remembered
READ = 4 << 20        # bytes read per second at most
BEHIND = 16 << 20     # further behind than this, it skips to the last READ bytes
LINE = 64 << 10       # an unfinished line longer than this is dropped

# "[2026.12.14-05.24.35:205][ 22]NPC: Error: Code: ...": UTC time, frame, category, severity, message. The
# game registers each mod it loads, and says INTERRUPTED (Wine) or PreExit when it begins to stop; what it logs
# after that is noise.
# A crash is not logged as Fatal: "Critical error", then the reason (the native game writes that without a time),
# then, under Wine, an Error for every address.
EVENT = re.compile(
    rb"^(?:(Unhandled Exception: [^\n]*)|\[\d{4}\.\d\d\.\d\d-(\d\d)\.(\d\d)\.\d\d:\d{3}\]\[[ \d]{1,9}\]"
    rb"(?:\w{1,64}: (?:Error: )?(=== Critical error: ===|Unhandled Exception: [^\n]*)"
    rb"|(LogInit: Display: PreExit Game|LogCore: Warning: \*\*\* INTERRUPTED \*\*\*)"
    rb"|(\w{1,64}): (Fatal|Error|Warning): ([^\n]*)"
    rb"|LogModManager: Mounting mod '([^\n]{0,200}?)' \(folder '([^'\n]{1,200})', Steam Workshop ID (\d{1,20})\)))", re.M)
# Messages are of one kind if only names, paths and numbers differ: what is in quotes, and words with one of these.
QUOTED = re.compile(rb"(?<!\w)(?:'[^']*'|\"[^\"]*\")")
DETAIL = re.compile(rb"[\d_/\\#]")
# Not even a variant: the engine's number for an object made while playing, and durations.
VOLATILE = [(re.compile(rb"_2147\d{6}\b"), b"_#"), (re.compile(rb"\b\d+(\.\d+)?ms\b"), b"#ms")]
# Not shown: addresses and Steam IDs.
PRIVATE = re.compile(rb"\b\d{1,3}(?:\.\d{1,3}){3}(?::\d+)?\b|\b7656119\d{10}\b")
# The game logs every RCON command as a warning: normal use, with the operator's text in it.
ROUTINE = re.compile(rb"LogRcon: (Received Rcon|Closing connection)")
MOD_PATH = re.compile(rb"/Game/Mods/([^/\s'\"]{1,200})/")
MEANINGS = [(re.compile(pattern), text) for pattern, text in (
    (rb"LogDataTable: UDataTable::FindRow : ", "Something asked a data table for a row it does not have."),
    (rb"LogScript: Script Msg: Attempted to access index ", "A script asked a list for an entry it does not have."),
    (rb"LogScript: Script Msg: A null object was passed ", "A script passed on an object that does not exist."),
    (rb"Log(Level)?Streaming: (Couldn't find file for package|Failed to load package|LoadPackage: SkipPackage)",
     "The game asked for an asset that is not in the installed files."),
    (rb"LogClass: Failed to resolve bytecode referenced field", "A script uses a field that this game version does not have."),
)]
CONTROL = re.compile(r"[\x00-\x1f\x7f-\x9f\u200b-\u200f\u2028-\u202e\u2066-\u2069]+")


def text(raw, limit=300):
    """Game text for the log: one line, no control characters, not too long."""
    raw = CONTROL.sub(" ", raw[:4 * limit].decode("utf-8", "replace")).strip()
    return raw if len(raw) <= limit else raw[:limit] + "…"


def count(n, word):
    return f"{n:,} {word}{'' if n == 1 else 's'}"


def wording(line):
    """The words of a message that the game always writes, without the details."""
    return b" ".join(b"#" if DETAIL.search(word) else word for word in QUOTED.sub(b"#", line).split())


class Kind:
    def __init__(self, time_, severity, shown, mods):
        self.first, self.severity, self.shown, self.mods = time_, severity, shown, mods
        self.variants = set()
        self.total = self.repeats = 0
        self.loading = self.announced = False


class GameLog:
    """Reads what was added to the log at each poll() and passes findings to write()."""

    def __init__(self, path, write, secrets=(), ready=READY, now=time.monotonic):
        self.path, self.write, self.ready, self.now = path, write, ready, now
        # A password could be part of an error message. One of a few characters would match ordinary text.
        self.secrets = [s.encode() for s in secrets if len(s) >= 4]
        self.kinds, self.mods = {}, {}
        self.file, self.inode, self.position, self.rest, self.long = None, None, 0, b"", False
        self.up = self.settled = None
        self.stopping = self.unreadable = False
        self.interval, self.since, self.due = INTERVAL, None, None
        self.shown, self.window = {}, 0
        self.forgotten = self.lost = 0
        self.loading = {"Error": 0, "Warning": 0}
        try:  # The last run's log is not news. The game moves it away when it starts.
            old = os.stat(path)
            self.inode, self.position = old.st_ino, old.st_size
        except OSError:
            pass

    def read(self):
        """The complete lines added since the last call."""
        try:
            now = os.stat(self.path)
        except OSError:
            return b""
        if now.st_ino != self.inode or now.st_size < self.position:
            if self.file:
                self.file.close()
            self.file, self.inode, self.position, self.rest, self.long = None, now.st_ino, 0, b"", False
        if now.st_size == self.position:
            return b""
        try:
            if not self.file:
                self.file = open(self.path, "rb", buffering=0)
            if now.st_size - self.position > BEHIND:
                self.lost += now.st_size - READ - self.position
                self.position, self.rest, self.long = now.st_size - READ, b"", True
            self.file.seek(self.position)
            data = self.file.read(READ)
        except OSError as error:
            if not self.unreadable:
                self.unreadable = True
                self.write([f"Cannot read the game's log ({error.strerror}), so its errors are not summed up"])
            return b""
        self.position += len(data)
        head, newline, tail = data.rpartition(b"\n")
        if not newline:
            lines = b""
            if self.long:
                self.lost += len(tail)
            else:
                self.rest += tail
        else:
            if self.long:  # the end of a line whose beginning was dropped
                head = head.partition(b"\n")[2]
                self.long = False
            lines, self.rest = self.rest + head, tail
        if len(self.rest) > LINE:
            self.lost += len(self.rest)
            self.rest, self.long = b"", True
        return lines

    def poll(self):
        now = self.now()
        for event in EVENT.finditer(self.read()):
            reason, hour, minute, crash, exiting, category, severity, message, name, folder, workshop = event.groups()
            if crash or reason:
                self.message(now, "", b"The game crashed", "Fatal", (crash or reason).strip(b"= :\r"))
                self.stopping = True
            elif severity:
                if not self.stopping or severity == b"Fatal":
                    self.message(now, f"{hour.decode()}:{minute.decode()}", category, severity.decode(), message)
            elif folder:
                if len(self.mods) < MODS:
                    self.mods.setdefault(folder.lower(), {})[workshop] = text(name, 60)
            elif exiting and not self.stopping:
                self.sum_up(now)
                self.stopping = True
        if self.up is None and os.path.exists(self.ready):
            self.up = now
        if self.settled is None and self.up is not None and now - self.up >= SETTLE:
            self.settled = now
            if not self.stopping:
                self.loaded()
        if self.due is not None and now >= self.due and not self.stopping:
            self.sum_up(now)

    def message(self, now, time_, category, severity, raw):
        raw = raw[:LINE].rstrip()
        line = category + b": " + raw
        if ROUTINE.match(line):
            return
        for secret in self.secrets:
            line = line.replace(secret, b"***")
        line = PRIVATE.sub(b"***", line)
        for pattern, replacement in VOLATILE:
            line = pattern.sub(replacement, line)
        mods = self.mentioned(line)
        key = severity, hash((wording(line), *mods))
        kind = self.kinds.pop(key, None)
        if kind is None:
            if len(self.kinds) >= KINDS:  # forget the one not seen for the longest time
                self.forgotten += self.kinds.pop(next(iter(self.kinds))).repeats
            kind = Kind(time_, severity, text(line), mods)
        self.kinds[key] = kind
        kind.total += 1
        variant = hash(line)
        new = variant not in kind.variants and len(kind.variants) < VARIANTS
        if new:
            kind.variants.add(variant)
        if severity == "Fatal":
            if new:
                kind.announced = True
                self.announce(kind, line)
            return
        if self.settled is None:
            kind.loading = True
            self.loading[severity] += 1
            return
        if new and not kind.announced and self.may_show(now, severity, category):
            # If others of its kind came while loading, this one did not.
            kind.first, kind.shown, kind.loading, kind.announced = time_, text(line), False, True
            self.announce(kind, line)
            self.interval = INTERVAL
            self.due = min(self.due or now + INTERVAL, now + INTERVAL)
        else:
            kind.repeats += 1
        if self.due is None:
            self.due = now + self.interval
        if self.since is None:
            self.since = now

    def may_show(self, now, severity, category):
        if now - self.window >= INTERVAL:
            self.shown, self.window = {}, now
        shown, of_category = self.shown.get(severity, 0), self.shown.get((severity, category), 0)
        if shown >= NEW_PER_INTERVAL or of_category >= NEW_PER_CATEGORY:
            return False
        self.shown[severity], self.shown[severity, category] = shown + 1, of_category + 1
        return True

    def mentioned(self, line):
        """Up to four mods whose asset folder the message names, as the game registered them in this log."""
        names = []
        for folder in list(dict.fromkeys(MOD_PATH.findall(line)))[:4]:
            mods = self.mods.get(folder.lower())
            if not mods:
                names.append(f"folder {text(folder, 60)}, which no loaded mod registered")
            elif len(mods) > 1:
                names.append(f"folder {text(folder, 60)}, registered by {len(mods)} mods")
            else:
                (workshop, name), = mods.items()
                names.append(f"{name} (Workshop {workshop.decode()})")
        return names

    def announce(self, kind, line):
        lines = [f"{'Fatal error' if kind.severity == 'Fatal' else 'New ' + kind.severity.lower()}: {kind.shown}"]
        meaning = next((text_ for pattern, text_ in MEANINGS if pattern.match(line)), None)
        if meaning:
            lines.append(f"  Meaning: {meaning}")
        if kind.mods:
            more = " and others" if len(kind.mods) > 3 else ""
            lines.append(f"  Names an asset of mod: {'; '.join(kind.mods[:3])}{more}. Cause unconfirmed.")
        self.write(lines)

    def loaded(self):
        """One sum of what the game logged while it loaded: the same at every start, and too much to list."""
        kinds = [k for k in self.kinds.values() if k.loading]
        if not kinds:
            return
        lines = [f"While loading, the game logged {count(self.loading['Error'], 'error')} and {count(self.loading['Warning'], 'warning')}"
                 f" ({count(len(kinds), 'kind')}{' or more' if len(self.kinds) >= KINDS else ''}). New ones are shown from here on."]
        mods = {}
        for kind in kinds:
            for name in kind.mods:
                mods[name] = mods.get(name, 0) + kind.total
        if mods:
            top = sorted(mods, key=mods.get, reverse=True)
            more = f"; {count(len(top) - 5, 'more mod')}" if len(top) > 5 else ""
            lines.append("  Naming assets of mods: " + "; ".join(f"{n} {mods[n]:,}×" for n in top[:5]) + more)
        self.write(lines)

    def sum_up(self, now):
        """The repeats since the last sum, the most frequent first."""
        pending = sorted((k for k in self.kinds.values() if k.repeats), key=lambda k: -k.repeats)
        if pending or self.forgotten or self.lost:
            minutes = max(1, round((now - (self.since or now)) / 60))
            lines = [f"Repeated in the last {count(minutes, 'minute')}:" if pending else "Not everything was summed up:"]
            for kind in pending[:5]:
                known = ("also while loading" if kind.loading
                         else f"first at {kind.first} UTC" + ("" if kind.announced else ", not shown before"))
                variants = len(kind.variants)
                known += f", {variants}{'+' if variants >= VARIANTS else ''} variants" if variants > 1 else ""
                lines.append(f"  {kind.repeats:,}× {kind.severity.lower()} ({known}, {kind.total:,} in this run): {'such as: ' if variants > 1 else ''}{kind.shown[:160]}")
                kind.announced = not kind.loading
            if len(pending) > 5:
                rest = pending[5:]
                lines.append(f"  {sum(k.repeats for k in rest):,}× {count(len(rest), 'other kind')}"
                             f" ({sum(not (k.announced or k.loading) for k in rest)} new). All are in Saved/Logs/ConanSandbox.log")
            if self.forgotten:
                lines.append(f"  {self.forgotten:,}× messages no longer remembered: over {KINDS} kinds, so some may be called new again")
            if self.lost:
                lines.append(f"  {self.lost / 1e6:.1f} MB of the log came too fast or in too long lines and was skipped, so counts are too low")
            self.write(lines)
            for kind in pending:
                kind.repeats = 0
            self.forgotten = self.lost = 0
            self.interval = min(self.interval * 2, MAX_INTERVAL)
        self.since = self.due = None


def write(lines):
    """Prints a finding as Log in functions.sh does, in one write so that game lines do not end up inside it."""
    accent = os.environ.get("ACCENT")
    tag = f"\033[1;{accent}m[GAME]  \033[0m" if accent else "[GAME]  "
    # The native game's output ends in the middle of a line.
    start = "" if os.environ.get("WINE") == "true" else "\n"
    data = (start + "".join(f"{tag} {line}\n" for line in lines)).encode("utf-8", "replace")
    while data:
        data = data[os.write(1, data):]


def main():
    log = GameLog(LOG, write, [os.environ.get(n, "") for n in ("SERVER_PASSWORD", "RCON_PASSWORD", "ADMIN_PASSWORD")])
    while True:
        log.poll()
        time.sleep(1)


if __name__ == "__main__":
    try:
        main()
    except Exception as error:  # never a traceback in the server's log
        try:
            write([f"The summary of game errors ended ({type(error).__name__}). The server is not affected."])
        except OSError:
            pass
        sys.exit(1)
