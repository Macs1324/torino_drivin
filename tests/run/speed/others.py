"""Records when other programs hold the GPU, so that report.py can take their share out of a frame's time. python3 -I others.py FILE GAME_NAME
Reads the busy counters that the Linux kernel gives for every client of the graphics card (Intel xe). Without them the file stays empty.
A locked or animated desktop takes 20 to 40 % of the card, in slices of a millisecond or two. Ends on SIGTERM."""
import os, re, signal, sys, time

out, game = open(sys.argv[1], "w"), sys.argv[2]
signal.signal(signal.SIGTERM, lambda *_: sys.exit(0))
BUSY, CLOCK, CLIENT = (re.compile(rb"drm-" + x + rb":\s*(\d+)") for x in (rb"cycles-rcs", rb"total-cycles-rcs", rb"client-id"))

def clients(old):
    """Counters of every other program, open files kept: client number -> [file, last count, still samples]."""
    found = {}
    for pid in filter(str.isdigit, os.listdir("/proc")):
        try:
            if os.readlink(f"/proc/{pid}/exe").endswith("/" + game): continue
            for n in os.listdir(f"/proc/{pid}/fd"):
                if not os.readlink(f"/proc/{pid}/fd/{n}").startswith("/dev/dri/render"): continue
                f = open(f"/proc/{pid}/fdinfo/{n}", "rb", buffering=0)
                m = CLIENT.search(text := f.read())
                if not m or not BUSY.search(text) or m[1] in found: f.close(); continue
                found[m[1]] = old.get(m[1]) or [f, int(BUSY.search(text)[1]), 0]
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
        n = int(BUSY.search(text)[1])
        c[2] = 0 if n != c[1] else c[2] + 1
        moved, c[1], clock = moved + n - c[1], n, int(CLOCK.search(text)[1])
    if moved: total += moved; out.write(f"{time.monotonic_ns()} {total} {clock}\n")
    time.sleep(0.00004)
