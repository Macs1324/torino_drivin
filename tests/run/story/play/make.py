#!/usr/bin/env python3
"""make.py FILE.play > FILE.jsonl: writes a script that plays with the keys, from lines such as

new                    a new game through the menu, until the player stands in Piazza Castello
resume                 the saved game of this profile through the menu
save                   out to the title through the pause, which writes the game down
step QUEST N           the story stands at this step now
visit NAME [KEYS]      go, here and talk in one
at X Z DEG MINUTE [weather]   stand there at that minute
quest KEY STEP         for a script that begins in the middle
meet KEY QUEST STEP    stand before somebody of a story
go [run]               walk to the goal and up to it
to X Z                 walk there by the pavements
in X Z                 straight there, in a room
home                   to the house in Via Po, up the stairs, into bed until morning, and out again
order NAME [KEYS]      in a shop: walk to the counter, open it, a picture, then the keys, and leave
counter NAME [KEYS] [x] the same once the counter is open; x leaves it with the key
gaze X Y Z             look there
photo NAME             a photograph of what is seen
money N | sky MINUTE WEATHER
fetch                  walk to the car and get in
job N                  driving job N begins here and now
brief NAME | results NAME   the paper of a driving job is signed; the job is over
traffic N              share of the cars that are on the road
won                    the driving job is done, in a script that began it with `job`, which has no paper
chase N                the autopilot follows a goal that moves, N times five seconds
drive N [NAME]         the autopilot drives to the next N places, stops at each and takes a picture on the way
enter                  the key at a door, until one is inside
leave                  the key at a street door, until one is outside
taxi                   to the next kerb, hail one, leave out the wait, get in and ride to where the story leads
here                   the key would now do what the step asks for
use                    the key at whatever is within reach
talk NAME [KEYS]       the key, a picture of the talk, then e for Return and d for Down; without KEYS on to the end
key K [TIMES]          a key
walkcar                on foot to the door of the own car, without the key
tap K                  the same as short as can be, for what is filmed from its first picture
hold K N               the key held for N ticks
screen NAME [SHOT]     that screen is open now, and a picture of it
pad BUTTON [TIMES]     a button of the pad
film NAME N             N pictures in a row, for tests/run/story/play/film.py
pace N                 ticks for each picture
wait N | until COND [TICKS] | assert COND | shot NAME | dump NAME
pace N                 ticks between two pictures; 2 is how a player sees it
film NAME N TICKS      N pictures, so many ticks apart, each with its facts
stroll X Z             begin to walk there and go on with the script
burst NAME N           N pictures in a row, one a frame
track NAME N           the facts of N pictures in a row, for calm.py
near KIND              stand before the nearest free thing of a USE_* kind out of doors
seen                   the player's person was never out of the picture for more than 10 pictures after a door, a seat or a talk, nor for 41 at all
"""
import json, sys

out, n = [], 0


def put(**k):
    global n
    n += 1
    out.append(json.dumps({"id": n, **k}))


def wait(t): put(do="wait", ticks=t)
def key(k): put(do="key", key=k, hold_ticks=8)


def step(a):
    w, r = a[0], a[1:]
    if w == "new":
        for screen, more in (("Title", 0), ("Main", 40), ("Slots", 40)):
            put(do="wait", until=f"ui.screen == {screen}", timeout_ticks=600)
            if more: wait(more)
            key("Return")
            wait(36)
        put(do="wait", until="ui.screen == Drive", timeout_ticks=2400)
        wait(900)
        put(do="pace", ticks=8)
    elif w == "resume":
        for screen, more in (("Title", 0), ("Main", 40)):
            put(do="wait", until=f"ui.screen == {screen}", timeout_ticks=600)
            if more: wait(more)
            key("Return")
            wait(36)
        put(do="wait", until="ui.screen == Drive", timeout_ticks=2400)
        wait(300)
        put(do="pace", ticks=8)
    elif w == "save":
        key("Escape")
        put(do="wait", until="ui.screen == Pause", timeout_ticks=600)
        wait(70)
        for k, screen in (("Up", ""), ("Return", "Quit"), ("Return", "Title")):
            key(k)
            wait(60)
            if screen: put(do="wait", until=f"ui.screen == {screen}", timeout_ticks=900)
        put(do="wait", until="saves >= 1", timeout_ticks=1200)
        wait(120)
    elif w == "step":
        put(do="assert", that=f"story.quest == {r[0]}")
        put(do="assert", that=f"story.step == {r[1]}")
    elif w == "visit":
        step(["go", "run"])
        step(["here"])
        step(["talk"] + r)
    elif w == "at":
        put(do="foot", pose=[float(x) for x in r[:3]])
        wait(30)
        put(do="ui", on=True)
        put(do="world", minute=int(r[3]), weather=r[4] if len(r) > 4 else "clear")
        put(do="pace", ticks=8)
    elif w == "quest":
        put(do="story", quest=r[0], step=int(r[1]))
        wait(60)
    elif w == "meet":
        put(do="story", quest=r[1], step=int(r[2]))
        wait(60)
        put(do="story", meet=r[0])
        wait(90)
        put(do="ui", on=True)
    elif w == "track":
        for i in range(int(r[1])):
            put(do="dump", name=f"{r[0]}{i}")
            wait(2)
    elif w == "stroll":
        put(do="walk", to=[float(r[0]), float(r[1])], path=True, run=False)
        wait(30)
    elif w == "burst": put(do="burst", name=r[0], frames=int(r[1]))
    elif w == "go":
        # A pilot left on would take the keys.
        put(do="autopilot", file="")
        # The line to a new goal is drawn within a second.
        wait(150)
        for run in ("run" in r, False):
            put(do="walk", goal=True, run=run)
            wait(1)
            put(do="wait", until="foot.busy == false", timeout_ticks=60000)
            wait(40)
    elif w == "to":
        put(do="walk", to=[float(r[0]), float(r[1])], path=True, run=True)
        wait(1)
        put(do="wait", until="foot.busy == false", timeout_ticks=60000)
    elif w == "in":
        put(do="autopilot", file="")
        put(do="walk", to=[float(r[0]), float(r[1])])
        wait(1)
        put(do="wait", until="foot.busy == false", timeout_ticks=3000)
        wait(40)
    elif w == "home":
        def door(x, z, room):
            step(["in", x, z])
            key("F")
            put(do="wait", until=f"foot.room == {room}", timeout_ticks=1800)
            wait(240)
        step(["to", 417.6, 348.9])
        door(417.6, 348.9, 19)
        door(418.6, 345.6, 42)
        step(["in", 423.2, 355.7])
        step(["talk", "bed", "ee"])
        put(do="pace", ticks=2)
        wait(1300)
        put(do="pace", ticks=8)
        door(419.6, 353.1, 19)
        door(419.2, 347.2, 0)
    elif w == "enter":
        key("F")
        put(do="wait", until="foot.room > 0", timeout_ticks=1800)
        wait(240)
    elif w == "leave":
        key("F")
        put(do="wait", until="foot.room == 0", timeout_ticks=1800)
        wait(240)
    elif w == "order":
        put(do="walk", order=True)
        wait(1)
        put(do="wait", until="foot.busy == false", timeout_ticks=6000)
        wait(60)
        put(do="shot", name=r[0] + "_at", warmup=6)
        key("F")
        step(["counter"] + r)
    elif w == "counter":
        put(do="wait", until="story.counter == true", timeout_ticks=900)
        wait(90)
        put(do="shot", name=r[0], warmup=10)
        for k in r[1] if len(r) > 1 else "e":
            key({"e": "Return", "d": "Down"}[k])
            wait(60)
        put(do="shot", name=r[0] + "_got", warmup=6)
        if "x" in r[1:2] + r[2:]: key("Escape")
        put(do="wait", until="story.counter == false", timeout_ticks=900)
        wait(120)
        put(do="dump", name="after_" + r[0])
    elif w == "gaze":
        put(do="gaze", at=[float(x) for x in r])
        wait(40)
    elif w == "photo":
        key("P")
        put(do="wait", until="ui.screen == Photo", timeout_ticks=600)
        wait(60)
        put(do="shot", name=r[0], warmup=10)
        key("Return")
        wait(120)
        key("Escape")
        put(do="wait", until="ui.screen == Drive", timeout_ticks=600)
        wait(60)
    elif w == "money": put(do="world", money=int(r[0]))
    elif w == "sky": put(do="world", minute=int(r[0]), weather=r[1])
    elif w == "walkcar":
        put(do="walk", car=True, run=True)
        wait(1)
        put(do="wait", until="foot.busy == false", timeout_ticks=20000)
    elif w == "fetch":
        put(do="walk", car=True, run=True)
        wait(1)
        put(do="wait", until="foot.busy == false", timeout_ticks=20000)
        key("F")
        put(do="wait", until="foot.drives == true", timeout_ticks=1200)
        wait(120)
    elif w == "drive":
        for i in range(int(r[0])):
            wait(240)
            put(do="assert", that="rules.phase < 3")
            put(do="autopilot", file="goal")
            wait(1200)
            put(do="shot", name=f"{r[1] if len(r) > 1 else 'drive'}{i + 1}", warmup=6)
            put(do="dump", name=f"way{i + 1}")
            put(do="wait", until="autopilot.left < 12", timeout_ticks=60000)
            wait(400)
            put(do="dump", name=f"at{i + 1}")
    elif w == "job":
        put(do="world", mission=int(r[0]))
        put(do="ui", on=True)
        put(do="wait", until="rules.phase == 2", timeout_ticks=3000)
        put(do="pace", ticks=8)
        wait(60)
    elif w == "brief":
        put(do="wait", until="ui.screen == Brief", timeout_ticks=1200)
        wait(60)
        put(do="shot", name=r[0], warmup=6)
        key("Return")
        put(do="wait", until="rules.phase == 2", timeout_ticks=3000)
        wait(120)
        put(do="dump", name="job")
    elif w == "traffic": put(do="world", traffic=float(r[0]))
    elif w == "won": put(do="wait", until="rules.phase == 3", timeout_ticks=6000); wait(60)
    elif w == "results":
        put(do="wait", until="ui.screen == Results", timeout_ticks=6000)
        wait(200)
        put(do="shot", name=r[0], warmup=10)
        put(do="dump", name="end")
        key("Return")
        wait(90)
        key("Return")
        put(do="wait", until="ui.screen == Drive", timeout_ticks=1200)
        wait(120)
    elif w == "chase":
        for _ in range(int(r[0])):
            put(do="autopilot", file="goal")
            wait(600)
    elif w == "taxi":
        put(do="walk", taxi=True)
        wait(1)
        put(do="wait", until="foot.busy == false", timeout_ticks=20000)
        wait(240)
        # Not while somebody greets.
        put(do="wait", until="foot.verb == 3013", timeout_ticks=1800)
        key("F")
        put(do="wait", until="ride.called == true", timeout_ticks=120)
        wait(60)
        key("F")
        put(do="wait", until="ride.arrived == true", timeout_ticks=6000)
        wait(120)
        put(do="walk", taxi=True)
        wait(1)
        put(do="wait", until="foot.busy == false", timeout_ticks=6000)
        key("F")
        put(do="wait", until="ride.kind == 2", timeout_ticks=600)
        wait(120)
        put(do="shot", name=(r[0] if r else "taxi"), warmup=10)
        key("F")
        wait(900)
        put(do="shot", name=(r[0] if r else "taxi") + "_way", warmup=10)
        key("F")
        put(do="wait", until="ride.kind == 0", timeout_ticks=6000)
        wait(120)
    elif w == "here":
        put(do="assert", that="story.here == true")
    elif w == "use":
        key("F")
        wait(60)
    elif w == "talk":
        key("F")
        put(do="wait", until="ui.screen == Talk", timeout_ticks=900)
        put(do="pace", ticks=2)
        wait(220)
        put(do="shot", name=r[0], warmup=10)
        put(do="pace", ticks=8)
        for k in r[1] if len(r) > 1 else "e" * 14:
            key({"e": "Return", "d": "Down"}[k])
            wait(30)
        put(do="wait", until="story.talking == false", timeout_ticks=240)
        wait(30)
        put(do="dump", name="after_" + r[0])
    elif w == "key":
        for _ in range(int(r[1]) if len(r) > 1 else 1):
            key(r[0])
            wait(30)
    elif w == "pace": put(do="pace", ticks=int(r[0]))
    elif w == "near":
        put(do="foot", near=int(r[0]))
        wait(60)
    elif w == "seen": put(do="assert", that="foot.lost_worst <= 10"); put(do="assert", that="foot.lost_longest <= 41")
    elif w == "film" and len(r) > 2:
        for i in range(int(r[1])):
            wait(int(r[2]))
            put(do="shot", name=f"{r[0]}{i}", warmup=0)
            put(do="dump", name=f"{r[0]}{i}")
    elif w == "pad":
        for _ in range(int(r[1]) if len(r) > 1 else 1):
            put(do="pad", button=r[0])
            wait(40)
    elif w == "screen":
        put(do="wait", until=f"ui.screen == {r[0]}", timeout_ticks=1800)
        wait(150)
        if len(r) > 1: put(do="shot", name=r[1], warmup=20)
    elif w == "hold": put(do="key", key=r[0], hold_ticks=int(r[1]))
    elif w == "tap": put(do="key", key=r[0], hold_ticks=1)
    elif w == "film": put(do="burst", name=r[0], frames=int(r[1]))
    elif w == "pace": put(do="pace", ticks=int(r[0]))
    elif w == "wait": wait(int(r[0]))
    elif w == "until": put(do="wait", until=" ".join(r[:3]), timeout_ticks=int(r[3]) if len(r) > 3 else 6000)
    elif w == "assert": put(do="assert", that=" ".join(r))
    elif w == "shot": put(do="shot", name=r[0], warmup=6)
    elif w == "dump": put(do="dump", name=r[0])
    else: sys.exit(f"no step {w}")


for l in open(sys.argv[1]):
    l = l.split("#")[0].split()
    if l: step(l)
put(do="quit")
print("\n".join(out))
