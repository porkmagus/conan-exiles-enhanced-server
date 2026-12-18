"""Cost of gamelog.py under load. Not part of the image, and not run by CI.

    docker run --rm -v LOG:/log:ro -v ./bench/gamelog.py:/bench.py:ro --entrypoint python3 IMAGE /bench.py RATE SECONDS [unique]

Runs the image's gamelog.py as init.sh does, appends the lines of the real game log LOG to the file it reads,
RATE lines a second (0: none), and samples its own CPU time and memory from /proc. With "unique", every line is
an error of its own. Prints one CSV row: rate, seconds, unique, lines and MB written, CPU % of one CPU (mean,
highest second), anonymous and PSS memory in KiB (end, highest), bytes and lines it printed, seconds until it
had caught up.
"""
import os, re, subprocess, sys, threading, time

rate, seconds, unique = int(sys.argv[1]), int(sys.argv[2]), "unique" in sys.argv
path = "/home/steam/server-files/ConanSandbox/Saved/Logs/ConanSandbox.log"
os.makedirs(os.path.dirname(path), exist_ok=True)
source = [l for l in open("/log", "rb").read().split(b"\n") if re.match(rb"\[\d{4}\.", l) and b"PreExit" not in l]
program = subprocess.Popen(["setpriv", "--reuid", "steam", "--regid", "steam", "--clear-groups", "nice", "-n", "19", "python3", "-I", "-S",
                            "/usr/local/lib/conan-server/gamelog.py"], stdout=subprocess.PIPE)
printed = []
threading.Thread(target=lambda: [printed.append(l) for l in program.stdout], daemon=True).start()
time.sleep(1)
# So that it counts and shows messages, as it does once the server is up and settled.
open("/tmp/ready", "w").close()
log = open(path, "ab", buffering=0)
time.sleep(int(os.environ.get("SETTLE", "125")))


def cpu():
    fields = open(f"/proc/{program.pid}/stat").read().rsplit(")", 1)[1].split()
    return (int(fields[11]) + int(fields[12])) / os.sysconf("SC_CLK_TCK")


def memory():
    # Root in a container may not read another user's smaps, so it is read as that user.
    rows = subprocess.run(["setpriv", "--reuid", "steam", "--regid", "steam", "--clear-groups", "cat", f"/proc/{program.pid}/smaps_rollup"],
                          capture_output=True, text=True).stdout
    value = dict(re.findall(r"^(\w+): +(\d+) kB", rows, re.M))
    return int(value["Anonymous"]), int(value["Pss"])


start, before, written, size, n, peak, samples = time.time(), cpu(), 0, 0, 0, 0, [memory()]
while time.time() - start < seconds:
    second, used = time.time(), cpu()
    for portion in range(1, 11):
        lines = []
        for _ in range(rate // 10):
            lines.append(b"%sA: Error: cause %d" % (source[0][:30], n) if unique else source[n % len(source)])
            n += 1
        if lines:
            size += log.write(b"\n".join(lines) + b"\n")
        time.sleep(max(0, second + portion / 10 - time.time()))
    peak = max(peak, (cpu() - used) / (time.time() - second) * 100)
    if int(second - start) % 5 == 0:
        samples.append(memory())
mean = (cpu() - before) / (time.time() - start) * 100
# Caught up once a fatal line written now is shown.
begin = time.time()
log.write(source[0][:30] + b"LogBench: Fatal: the end\n")
while not any(b"the end" in l for l in printed) and time.time() - begin < 60:
    time.sleep(0.05)
samples.append(memory())
anon, pss = zip(*samples)
assert rate == 0 or n >= rate * (time.time() - start) * 0.8, f"wrote only {n} lines"
print(rate, seconds, "unique" if unique else "real", n, round(size / 1e6, 1), round(mean, 4), round(peak, 1), anon[-1], max(anon), pss[-1], max(pss),
      sum(map(len, printed)), len(printed), round(time.time() - begin, 2), sep=",")
if os.environ.get("SHOW"):
    sys.stderr.write(b"".join(printed).decode())
program.kill()
