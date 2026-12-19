"""Tests gamelog.py in seconds, with a clock of its own: no game, no waiting.

    docker run --rm -i --entrypoint python3 IMAGE -I - < .github/scripts/gamelog-test.py

Lines marked REAL are from the logs of real test servers (docs/evidence/log-intelligence.md); the others are
made up for edge cases. At the end, rules are broken on purpose, and the tests have to notice each time.
"""
import os, random, re, sys, tempfile, time, types

PROGRAM = sys.argv[1] if len(sys.argv) > 1 else "/usr/local/lib/conan-server/gamelog.py"
SOURCE = open(PROGRAM, encoding="utf-8").read()

# REAL, from here to CRASH
MOUNT = ["LogModManager: Mounting mod 'Pickup+' (folder 'Pickup+', Steam Workshop ID 864199675) (validate/extract took 0.048401s)",
         "LogModManager: Mounting mod 'Better Thralls v3.6.2 (Enhanced)' (folder 'BetterThralls', Steam Workshop ID 3720904511) (validate/extract took 0.001528s)",
         "LogModManager: Mounting mod '[Enhanced] Face It' (folder 'FaceIt', Steam Workshop ID 3721177576) (validate/extract took 0.1s)"]
ROW = "LogDataTable: Warning: UDataTable::FindRow : 'AIDataTable' requested row '%s' not in DataTable '/Game/Systems/AI/NewAI/AIDataTable.AIDataTable'."
ARRAY = "LogScript: Warning: Script Msg: Attempted to access index 0 from array 'NPCs' of length 0 in '/Game/Systems/Spawning/NPCTerritorySpawner.NPCTerritorySpawner_C'!"
NPC = "NPC: Error: Code: UNpcSpawnerComponent::Despawned - Invalid spawn entry supplied, Type: 1, Index: 0"
RABBIT = "LogTemp: Error: Character 'BP_NPC_Wildlife_%s_C_%d' is in an unsafe movement move (currently 4) while in AILOD3"
TOOK = "LogStreaming: Warning: Took %sms to ProcessLoadedPackages"
QUEST = "Quest: Warning: Data: [BP_QuestFollowerManager_C_%d] BP_QuestFollowerManager_C_%d: No actors found with actor tag: None."
FIELD = ("LogClass: Warning: Failed to resolve bytecode referenced field from path: /Script/ConanSandbox.NPCGrowthDataRow:BaseSurvival when loading Function "
         "/Game/Mods/BetterThralls/components/BP_AC_BasePlayerChar_BetterThralls.BP_AC_BasePlayerChar_BetterThralls_C:UnlearnPerk")
PACKAGE = "LogLevelStreaming: Error: Couldn't find file for package /Game/Developers/MasonRoy/AssetGroups/AG_TEMP_BigSkullSpike."
HARVEST = ("LogNavigationDirtyArea: Warning: Skipped some dirty area creation due to: 0 invalid bounds, 1 empty bounds (element: ResourceFoliageComponent_C "
           "/Game/Maps/ConanSandbox/Art/Heightmap/Heightmap_x1_y3.Heightmap_x1_y3:PersistentLevel.InstancedFoliageActor_0.ResourceFoliageComponent_C_%d, from: Bounds change)")
RCON = "LogRcon: Warning: Received Rcon: broadcast secret plan, from PeerAddr: 127.0.0.1:41460"
DISPLAY = "LogDreamworld: Display: Installed custom functions to database"
PREEXIT = "LogInit: Display: PreExit Game."
CTRL_C = ["LogCore: Warning: *** INTERRUPTED *** : SHUTTING DOWN", "LogCore: Warning: *** INTERRUPTED *** : CTRL-C TO FORCE QUIT"]
CRASH = """LogCore: === Critical error: ===
Unhandled Exception: SIGSEGV: invalid attempt to read memory at address 0x00000000000000fb

[2026.12.18-22.50.00:765][806]LogCore: Fatal error!

0x0000796933c0e8e2 libc.so.6!UnknownFunction(0xac8e2)"""
WINE_CRASH = ["LogWindows: Error: === Critical error: ===", "LogWindows: Error: ", "LogWindows: Error: Fatal error!", "LogWindows: Error: ",
              "LogWindows: Error: Unhandled Exception: EXCEPTION_ILLEGAL_INSTRUCTION", "LogWindows: Error: ",
              "LogWindows: Error: [Callstack] 0x00000001420185bb ConanSandboxServer-Win64-Shipping.exe!UnknownFunction []",
              "LogWindows: Error: [Callstack] 0x000000014201ae7f ConanSandboxServer-Win64-Shipping.exe!UnknownFunction []"]


class Server:
    """A log file and a clock for one GameLog."""

    def __init__(self, g, before=b"", secrets=(), ready=True):
        self.g, self.dir = g, tempfile.mkdtemp()
        self.path, self.ready = self.dir + "/ConanSandbox.log", self.dir + "/ready"
        self.time, self.found, self.second = 0, [], 0
        if before:
            self.raw(before)
        self.log = g.GameLog(self.path, self.found.append, secrets, self.ready, lambda: self.time)
        if ready:
            open(self.ready, "w").close()
            self.wait(g.SETTLE + 1)

    def raw(self, data, mode="ab"):
        with open(self.path, mode) as file:
            file.write(data)

    def say(self, *messages, end="\r\n"):
        for message in messages:
            self.second += 1
            self.raw(f"[2026.12.18-{22 + self.second // 3600 % 2:02}.{self.second // 60 % 60:02}.{self.second % 60:02}:{self.second % 1000:03}]"
                     f"[{self.second % 1000:3}]{message}{end}".encode())
        self.wait(1)

    def wait(self, seconds):
        for _ in range(seconds):
            self.log.poll()
            self.time += 1

    @property
    def text(self):
        return "\n".join("\n".join(lines) for lines in self.found)


def test_first_is_shown_at_once_and_repeats_are_counted(g):
    s = Server(g)
    s.say(ARRAY)
    assert len(s.found) == 1 and s.text.startswith("New warning: LogScript: Script Msg: Attempted to access index 0 from array 'NPCs'"), s.text
    assert "Meaning: A script asked a list for an entry it does not have." in s.text
    for _ in range(41):
        s.say(ARRAY)
    assert len(s.found) == 1, s.text
    s.wait(g.INTERVAL)
    assert len(s.found) == 2 and re.search(r"41× warning \(first at 22:00 UTC, 42 in this run\): LogScript", s.text), s.text
    s.wait(5 * g.INTERVAL)
    assert len(s.found) == 2, "a sum without repeats"


def test_sums_of_the_same_message_become_rarer(g):
    s = Server(g)
    for _ in range(24 * 60):  # a day
        s.say(NPC)
        s.wait(59)
    sums = s.text.count("× error")
    assert 20 <= sums <= 28, sums
    assert sum(int(n.replace(",", "")) for n in re.findall(r"([\d,]+)× error", s.text)) >= 1440 - 1 - 60, s.text


def test_one_kind_is_shown_once_whatever_its_details(g):
    s = Server(g)
    s.say(RABBIT % ("Rabbit", 2147405165), RABBIT % ("Rabbit", 2147410324), TOOK % "333.85", TOOK % "593.05")
    assert len(s.found) == 2, s.text
    s.say(RABBIT % ("Komodo", 2147405165), QUEST % (0, 0), QUEST % (1, 1), ROW % "WarTestMedLeash", ROW % "WarTestShortLeash")
    assert len(s.found) == 4, s.text
    s.say(*[HARVEST % i for i in (2, 13, 73, 73, 0, 3)], ARRAY, ARRAY.replace("index 0", "index 1"))
    assert len(s.found) == 6, s.text
    # The same words from another category or at another severity are another kind.
    s.say("LogA: Error: same", "LogB: Error: same", "LogA: Warning: same")
    assert len(s.found) == 9, s.text
    # So is the same message about a mod: its own finding, with its name.
    s.say((HARVEST % 2).replace("/Game/Maps/", "/Game/Mods/NewMap/"))
    assert len(s.found) == 10 and "folder NewMap" in s.text, s.text
    s.wait(g.INTERVAL)
    assert "5× warning (first at 22:00 UTC, 5 variants, 6 in this run): such as: LogNavigationDirtyArea" in s.text, s.text
    assert "2× error (first at 22:00 UTC, 2 variants, 3 in this run)" in s.text, s.text


def test_one_category_leaves_room_for_the_others(g):
    s = Server(g)
    s.say(*[f"LogNoisy: Warning: {'x' * i}" for i in range(1, 50)], ARRAY)
    assert len(s.found) == g.NEW_PER_CATEGORY + 1 and "from array 'NPCs'" in s.text, s.text


def test_a_variant_not_seen_while_loading_is_new_once(g):
    s = Server(g, ready=False)
    s.say(ARRAY)
    open(s.ready, "w").close()
    s.wait(g.SETTLE + 1)
    s.found.clear()
    s.say(ARRAY)
    s.wait(g.INTERVAL)
    assert len(s.found) == 1 and "1× warning (also while loading, 2 in this run): LogScript" in s.text, s.text
    s.found.clear()
    s.say(ARRAY.replace("'NPCs'", "'Other'"), ARRAY.replace("'NPCs'", "'Third'"))
    assert len(s.found) == 1 and s.text.startswith("New warning") and "'Other'" in s.text, s.text


def test_mods_are_named_only_as_the_game_registered_them(g):
    s = Server(g, ready=False)
    s.say(*MOUNT, "LogModManager: Mounting mod 'Twin A' (folder 'Twin', Steam Workshop ID 1) (x)",
          "LogModManager: Mounting mod 'Twin B' (folder 'Twin', Steam Workshop ID 2) (x)",
          # Not the game's registration, only a message that contains one.
          "LogTemp: Display: LogModManager: Mounting mod 'Fake' (folder 'Fake', Steam Workshop ID 3) (x)")
    open(s.ready, "w").close()
    s.wait(g.SETTLE + 1)
    cases = {
        FIELD: "Names an asset of mod: Better Thralls v3.6.2 (Enhanced) (Workshop 3720904511). Cause unconfirmed.",
        "A: Error: in /Game/Mods/Pickup+/Widgets/W.W_C": "Names an asset of mod: Pickup+ (Workshop 864199675). Cause unconfirmed.",
        "A: Error: in /game/mods/pickup+/x": None,  # not how the game writes paths
        "A: Error: /Game/Mods/FaceIt/a calls /Game/Mods/Pickup+/b": "Names an asset of mod: [Enhanced] Face It (Workshop 3721177576); Pickup+ (Workshop 864199675). Cause",
        "A: Error: in /Game/Mods/Twin/x": "folder Twin, registered by 2 mods. Cause unconfirmed.",
        "A: Error: in /Game/Mods/Removed/x": "folder Removed, which no loaded mod registered. Cause",
        "A: Error: in /Game/Mods/Fake/x": "folder Fake, which no loaded mod registered. Cause",
        "A: Error: in /Game/Mods/Pickup/x": "folder Pickup, which no loaded mod registered",  # only part of a name
        PACKAGE: None, ARRAY: None,                                        # base game
        "A: Error: Pickup+ and BetterThralls and 864199675": None,        # a name alone is not an asset
        "A: Error: from /Game/Items/BetterThralls/x": None,
        "A: Error: at /Game/ModsShared/Testerle/x": None,                 # REAL folder that several mods share
    }
    for message, want in cases.items():
        s.time += g.INTERVAL  # a new allowance
        s.found.clear()
        s.say(message)
        assert s.found and s.found[0][0].startswith("New "), message
        if want:
            assert want in s.text, (want, s.text)
        else:
            assert "mod:" not in s.text, (message, s.text)


def test_loading_is_one_sum(g):
    s = Server(g, ready=False)
    s.say(*MOUNT, DISPLAY, FIELD, FIELD, ARRAY, NPC, *[ROW % f"Row{i}" for i in range(50)])
    s.wait(3000)  # a long start
    assert not s.found, s.text
    open(s.ready, "w").close()
    s.wait(g.SETTLE + 1)
    assert s.found == [["While loading, the game logged 1 error and 53 warnings (4 kinds). New ones are shown from here on.",
                        "  Naming assets of mods: Better Thralls v3.6.2 (Enhanced) (Workshop 3720904511) 2×"]], s.text
    s.say(ARRAY, ARRAY)
    assert len(s.found) == 1
    s.wait(g.INTERVAL)
    assert "2× warning (also while loading, 3 in this run)" in s.text, s.text


def letters(i):  # a number as a word, so that each makes a kind of its own
    return "".join(chr(97 + int(digit)) for digit in str(i))


def test_many_different_messages_are_bounded_and_admitted(g):
    s = Server(g)
    s.say(*[f"C{i % 9}: Error: cause {letters(i)} of {'x' * 900}" for i in range(5000)])
    shown = len(s.found)
    assert shown == g.NEW_PER_INTERVAL, shown
    s.say("A: Warning: a warning is not crowded out by errors")
    assert "not crowded out" in s.text
    s.say("LogWindows: Fatal: still shown")
    assert "Fatal error: LogWindows: still shown" in s.text
    s.wait(g.INTERVAL)
    assert len(s.log.kinds) == g.KINDS and "no longer remembered" in s.text, s.text[-900:]
    assert len(s.text.split("\n")) < 30 and max(map(len, s.text.split("\n"))) < 450
    assert sum(len(k.shown) for k in s.log.kinds.values()) < g.KINDS * 310
    s.say(*["A: Error: " + "".join(f" /Game/Mods/{i}x{n}/a" for n in range(3000)) for i in range(50)])
    assert max(len(k.mods) for k in s.log.kinds.values()) <= 4
    total = sum(int(n.replace(",", "")) for n in re.findall(r"([\d,]+)× ", s.text))
    assert total == 5000 - shown, total  # every one is shown, counted or said to be forgotten


def test_old_log_is_not_news_and_the_new_one_is_followed(g):
    old = b"[2026.12.17-22.00.00:000][  0]A: Error: from the last run\r\n" * 50
    s = Server(g, before=old)
    assert not s.found, s.text
    os.rename(s.path, s.path + ".bak")  # as the game does when it starts
    s.wait(2)
    s.say(NPC)
    assert len(s.found) == 1 and "Despawned" in s.text, s.text
    s.raw(b"", "wb")  # emptied in place
    s.wait(2)
    s.say(ARRAY)
    assert len(s.found) == 2 and "NPCs" in s.text, s.text


def test_late_missing_and_unreadable_log(g):
    s = Server(g)
    s.wait(100)
    assert not s.found
    s.say(NPC)
    assert len(s.found) == 1
    s = Server(g)
    os.mkdir(s.path)  # cannot be read as a file, whoever runs this
    s.raw = lambda data: None
    with open(s.path + "/x", "w"):
        pass
    s.log.position = 0
    s.wait(50)
    assert s.text.count("Cannot read the game's log") == 1, s.text


def test_unfinished_lines_wait_for_their_end(g):
    s = Server(g)
    line = f"[2026.12.18-22.00.00:000][  1]{NPC}\r\n".encode()
    for i in range(len(line)):
        assert not s.found
        s.raw(line[i:i + 1])
        s.wait(1)
    assert len(s.found) == 1 and s.text.endswith("Index: 0"), s.text


def test_long_lines_and_a_log_that_runs_away(g):
    s = Server(g)
    for _ in range(40):
        s.raw(b"y" * (10 << 10))  # one line of 400 KB
        s.wait(1)
        assert len(s.log.rest) <= g.LINE + (10 << 10)
    s.raw(b"\n")
    s.say(NPC)
    assert len(s.found) == 1 and "Despawned" in s.text
    s.wait(g.INTERVAL)
    assert "MB of the log came too fast or in too long lines" in s.text, s.text
    s = Server(g)
    s.raw((b"z" * 99 + b"\n") * (g.BEHIND // 100 + 100000))
    s.say(NPC)
    s.wait(g.INTERVAL + 5)
    assert "Despawned" in s.text and "was skipped, so counts are too low" in s.text, s.text


def test_nothing_private_or_active_is_printed(g):
    s = Server(g, secrets=["hunter22", "", "ab"])
    s.say("LogInit: Command Line: /Game/Maps/X -ServerPassword=hunter22", RCON, "LogRcon: Warning: Closing connection with PeerAddr: 127.0.0.1:41460", DISPLAY)
    assert not s.found, s.text
    s.say("LogNet: Warning: bad login hunter22 from 203.0.113.9:7777 id 76561190000000001 ab")
    assert s.found == [["New warning: LogNet: bad login *** from *** id *** ab"]], s.text
    s.found.clear()
    s.raw("[2026.12.18-22.00.00:000][  1]A: Error: \x1b[2J\x07\x00$(reboot) `id` \u202e%s {0}\r[READY] fake\n".encode())
    s.wait(1)
    assert s.found == [["New error: A:  [2J $(reboot) `id`  %s {0} [READY] fake"]], s.found
    s.raw(b"[2026.12.18-22.00.00:000][  1]A: Error: \xff\xfe\x80 bytes\n")
    s.wait(1)
    assert "\ufffd" in s.text and s.text.endswith("bytes")


def test_other_lines_are_left_alone(g):
    s = Server(g)
    s.say(DISPLAY, "LogX: Verbose: : Error: no", "LogX: the word Error: alone", "LogX: Errors: 5")
    s.raw(b"A: Error: without a time\r\n\tat Function /Game/Mods/Pickup+/x\r\nFPackageName: Unable to identify\r\n\r\n")
    s.wait(1)
    assert not s.found, s.text


def test_a_stop_ends_the_summaries(g):
    for end in ([PREEXIT], [*CTRL_C, PREEXIT]):  # native, Wine
        s = Server(g)
        s.say(NPC, NPC, NPC, *end, *[ROW % f"Row{i}" for i in range(300)])
        s.wait(5 * g.INTERVAL)
        assert len(s.found) == 2 and "2× error" in s.text and "Row" not in s.text and "INTERRUPTED" not in s.text, s.text
    s.say("LogCore: Fatal: while stopping")
    assert len(s.found) == 3


def test_a_crash_is_shown_at_any_time(g):
    for crash, reason in (([CRASH], "SIGSEGV: invalid attempt to read memory at address 0x00000000000000fb"), (WINE_CRASH, "EXCEPTION_ILLEGAL_INSTRUCTION")):
        loading, playing, stopping = Server(g, ready=False), Server(g), Server(g)
        stopping.say(PREEXIT)
        for s in (loading, playing, stopping):
            s.say(*crash)
            s.wait(2 * g.INTERVAL)
            assert s.found == [["Fatal error: The game crashed: Critical error"], [f"Fatal error: The game crashed: Unhandled Exception: {reason}"]], s.text


def test_random_bytes_do_no_harm(g):
    rng = random.Random(7)
    s = Server(g)
    for _ in range(300):
        line = bytearray(f"[2026.12.18-22.00.00:000][  1]{rng.choice([NPC, ARRAY, FIELD, *MOUNT])}\r\n".encode())
        for _ in range(rng.randrange(6)):
            line[rng.randrange(len(line))] = rng.randrange(256)
        s.raw(bytes(line) + rng.randbytes(rng.randrange(40)))
        s.wait(1)
    s.wait(g.INTERVAL)
    assert len(s.log.kinds) <= g.KINDS
    assert not re.search(r"[\x00-\x09\x0b-\x1f\x7f]", s.text)


def test_hostile_lines_take_no_time(g):
    s = Server(g)
    start = time.process_time()
    for part in ("LogModManager: Mounting mod '" + "' (folder 'a" * 5000, "A: Error: " + "/Game/Mods/" * 5000, "A: Error: " + "1." * 30000,
                 "A: Error: " + "/Game/Mods/a/" * 4000, "A: Error: " + "_2147" * 12000):
        s.say(part)
    assert time.process_time() - start < 2, time.process_time() - start


def run(source, first=False):
    """The tests that fail with this program, or only the first of them."""
    g = types.ModuleType("gamelog")
    exec(compile(source, PROGRAM, "exec"), g.__dict__)
    failed = {}
    for name, test in list(globals().items()):
        if name.startswith("test_"):
            try:
                test(g)
            except Exception as error:
                failed[name] = f"{type(error).__name__}: {str(error)[:1500]}"
                if first:
                    break
    return failed


failed = run(SOURCE)
for name in [n for n in globals() if n.startswith("test_")]:
    print("FAIL" if name in failed else "PASS", name, failed.get(name, ""))

# Each rule broken on purpose: what it says, with what instead.
BROKEN = {
    "all numbers ignored": (r'rb"_2147\d{6}\b"', r'rb"\d+"'),
    "object numbers not ignored": (r'rb"_2147\d{6}\b"', r'rb"_9999\d{6}\b"'),
    "severity not part of the kind": ("key = severity, hash(", "key = hash("),
    "any folder is a mod's": (r"/Game/Mods/([", r"/Game/\w+/(["),
    "unregistered folder blamed on some mod": ("self.mods.get(folder.lower())", "next(iter(self.mods.values()), None)"),
    "registration inside a message believed": ("|LogModManager: Mounting", "|.*LogModManager: Mounting"),
    "last run's log read again": ("self.inode, self.position = old.st_ino, old.st_size", "pass"),
    "passwords printed": ('line = line.replace(secret, b"***")', "pass"),
    "RCON commands printed": ("if ROUTINE.match(line):", "if False:"),
    "no limit on new messages": ("shown >= NEW_PER_INTERVAL or of_category >= NEW_PER_CATEGORY", "False"),
    "one category takes every place": (" or of_category >= NEW_PER_CATEGORY", ""),
    "details make a kind": ('b"#" if DETAIL.search(word) else word', "word"),
    "unseen variant missed after loading": ("kind.announced = not kind.loading", "kind.announced = True"),
    "repeats not counted": ("            kind.repeats += 1", "            pass"),
    "losses not admitted": ("if self.lost:", "if False:"),
    "crashes missed": ("=== Critical error: ===|Unhandled", "=== Other error: ===|Other"),
}
for what, (old, new) in BROKEN.items():
    assert SOURCE.count(old) == 1, f"cannot break: {what}"
    noticed = run(SOURCE.replace(old, new), first=True)
    print("PASS" if noticed else "FAIL", "noticed:", what)
    if not noticed:
        failed[what] = ""
sys.exit(1 if failed else 0)
