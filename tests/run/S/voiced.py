#!/usr/bin/env python3
"""voiced.py: how much of rules/tales has a voice. Lines of a person whose words have no recording are listed; they get a reaction in the game."""
import os, re, sys
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))))
sys.path.insert(0, os.path.join(ROOT, "tools/gen"))
import life
keys = {int(k, 16) for k in re.findall(r"\[0x([0-9a-f]{8})", open(os.path.join(ROOT, "sound/spoken.blood")).read())}
total, got, silent = {}, {}, []
for f in ("main_a", "main_b", "side", "way"):
    t = open(os.path.join(ROOT, f"rules/tales/{f}.blood")).read()
    for who, text in re.findall(r"^(\w+): ([^|\n]+?) \|", t, re.M):
        if who in ("note", "tu", "you"): continue
        total[who] = total.get(who, 0) + 1
        if life.key(text) in keys: got[who] = got.get(who, 0) + 1
        else: silent.append((f, who, text))
for w in total: print(f"{w:<12}{got.get(w, 0):4d} of {total[w]:4d}")
print("all", sum(got.values()), "of", sum(total.values()), " letters without a voice", sum(len(t) for *_, t in silent))
if "-l" in sys.argv:
    for s in silent: print("\t".join(s))
