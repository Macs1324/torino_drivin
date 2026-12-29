"""Records when other programs hold the GPU, so that report.py can take their share out of a frame's time. python3 -I others.py FILE OUT_DIR
The game under test is the one that has OUT_DIR in its command line; a second copy of the game counts as another program.
Reads the busy counters that the Linux kernel gives for every client of the graphics card (Intel xe). Without them the file stays empty.
A locked or animated desktop takes 20 to 40 % of the card, in slices of a millisecond or two. Ends on SIGTERM."""
import os, re, signal, sys, time

out, game = open(sys.argv[1], "w"), os.fsencode(sys.argv[2])
signal.signal(signal.SIGTERM, lambda *_: sys.exit(0))
BUSY, CLOCK, CLIENT, COMPUTE = (re.compile(rb"drm-" + x + rb":\s*(\d+)") for x in (rb"cycles-rcs", rb"total-cycles-rcs", rb"client-id", rb"cycles-ccs"))

def busy_of(text):
    """Cycles on the queue for pictures and on the one for bare computing, which hold the same cores; None without a counter."""
    m, c = BUSY.search(text), COMPUTE.search(text)
    return m and int(m[1]) + (int(c[1]) if c else 0)

SLICE = 19_200_000 // 20 # 50 ms of the card's clock

class Client:
    """One program's counter: its open file, the last count and clock, and for how many looks in a row it stood still or was odd."""
    __slots__ = ("file", "busy", "clock", "still", "odd")
    def __init__(self, file, busy, clock): self.file, self.busy, self.clock, self.still, self.odd = file, int(busy), int(clock), 0, 0

def clients(old):
    """Counters of every other program by client number."""
    found = {}
    for pid in filter(str.isdigit, os.listdir("/proc")):
        try:
            with open(f"/proc/{pid}/cmdline", "rb") as f:
                if game in f.read(): continue
            for n in os.listdir(f"/proc/{pid}/fd"):
                if not os.readlink(f"/proc/{pid}/fd/{n}").startswith("/dev/dri/render"): continue
                f = open(f"/proc/{pid}/fdinfo/{n}", "rb", buffering=0)
                m = CLIENT.search(text := f.read())
                if not m or busy_of(text) is None or not CLOCK.search(text) or m[1] in found: f.close(); continue
                found[m[1]] = old.get(m[1]) or Client(f, busy_of(text), CLOCK.search(text)[1])
        except OSError: continue
    return found

known, looked, turn, total = {}, 0.0, 0, 0
while True:
    if time.monotonic() - looked > 5: known, looked = clients(known), time.monotonic()
    turn += 1
    moved, clock = 0, 0
    for k, c in list(known.items()):
        # Who has been idle for long is asked now and then only.
        if c.still > 200 and turn % 50: continue
        try: c.file.seek(0); text = c.file.read()
        except OSError: known.pop(k); continue
        busy, now = busy_of(text), CLOCK.search(text)
        if busy is None or not now: known.pop(k); continue
        n, now = busy, int(now[1])
        # Now and then the kernel gives a number that is off by minutes, and the right one again at the next look. A slice is counted when it
        # ends, so a true step may be longer than the time since the last look, but not by SLICE. After many odd ones the program is another.
        if not 0 <= n - c.busy <= now - c.clock + SLICE:
            c.odd += 1
            if c.odd > 1000: c.busy, c.clock, c.odd = n, now, 0
            continue
        c.still = 0 if n != c.busy else c.still + 1
        moved += n - c.busy
        c.busy, c.clock, c.odd, clock = n, now, 0, now
    if moved: total += moved; out.write(f"{time.monotonic_ns()} {total} {clock}\n")
    time.sleep(0.00004)
