"""Records when other programs hold the GPU, so that report.py can take their share out of a frame's time. python3 -I others.py FILE OUT_DIR
The game under test is the one that has OUT_DIR in its command line; a second copy of the game counts as another program.
Reads the busy counters that the Linux kernel gives for every client of the graphics card (Intel xe). Without them the file stays empty.
A locked or animated desktop takes 20 to 40 % of the card, in slices of a millisecond or two. Ends on SIGTERM."""
import os, re, signal, sys, time

out, game = open(sys.argv[1], "w"), os.fsencode(sys.argv[2])
signal.signal(signal.SIGTERM, lambda *_: sys.exit(0))
BUSY, CLOCK, CLIENT = (re.compile(rb"drm-" + x + rb":\s*(\d+)") for x in (rb"cycles-rcs", rb"total-cycles-rcs", rb"client-id"))

SLICE = 19_200_000 // 20 # 50 ms of the card's clock

def clients(old):
    """Counters of every other program, open files kept: client number -> [file, last count, still samples, last clock, odd samples]."""
    found = {}
    for pid in filter(str.isdigit, os.listdir("/proc")):
        try:
            with open(f"/proc/{pid}/cmdline", "rb") as f:
                if game in f.read(): continue
            for n in os.listdir(f"/proc/{pid}/fd"):
                if not os.readlink(f"/proc/{pid}/fd/{n}").startswith("/dev/dri/render"): continue
                f = open(f"/proc/{pid}/fdinfo/{n}", "rb", buffering=0)
                m = CLIENT.search(text := f.read())
                if not m or not BUSY.search(text) or not CLOCK.search(text) or m[1] in found: f.close(); continue
                found[m[1]] = old.get(m[1]) or [f, int(BUSY.search(text)[1]), 0, int(CLOCK.search(text)[1]), 0]
        except OSError: continue
    return found

known, looked, turn, total = {}, 0.0, 0, 0
while True:
    if time.monotonic() - looked > 5: known, looked = clients(known), time.monotonic()
    turn += 1
    moved, clock = 0, 0
    for k, c in list(known.items()):
        # Who has been idle for long is asked now and then only.
        if c[2] > 200 and turn % 50: continue
        try: c[0].seek(0); text = c[0].read()
        except OSError: known.pop(k); continue
        busy, now = BUSY.search(text), CLOCK.search(text)
        if not busy or not now: known.pop(k); continue
        n, now = int(busy[1]), int(now[1])
        # Now and then the kernel gives a number that is off by minutes, and the right one again at the next look. A slice is counted when it
        # ends, so a true step may be longer than the time since the last look, but not by SLICE. After many odd ones the program is another.
        if not 0 <= n - c[1] <= now - c[3] + SLICE:
            c[4] += 1
            if c[4] > 1000: c[1], c[3], c[4] = n, now, 0
            continue
        c[2] = 0 if n != c[1] else c[2] + 1
        moved += n - c[1]
        c[1], c[3], c[4], clock = n, now, 0, now
    if moved: total += moved; out.write(f"{time.monotonic_ns()} {total} {clock}\n")
    time.sleep(0.00004)
