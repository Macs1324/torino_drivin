#!/usr/bin/env python3
"""credits.py [--check]: write LICENSES/CREDITS.txt from data/manifest/assets.tsv; stop if a used file has no row."""
import csv, glob, os, re, sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
os.chdir(ROOT)
tsv = lambda p: list(csv.DictReader(open(p, encoding="utf-8"), delimiter="\t", quoting=csv.QUOTE_NONE))
rows = tsv("data/manifest/assets.tsv")
known = {r["dest"] for r in rows}

used = {p[len("data/raw/assets/"):] for p in glob.glob("data/raw/assets/rocketbox/**/*.*", recursive=True) if p.endswith((".fbx", ".tga", ".png"))}
for r in tsv("cook/asset/cars.tsv"):
    hit = [k for k in known if k.startswith(r["source"])]
    used.add(hit[0] if hit else r["source"])
if os.path.exists("tests/run/S/clips.tsv"):
    used |= {r["source"] for r in tsv("tests/run/S/clips.tsv")}
used |= {f"font/{f}/OFL.txt" for f in ("saira", "michroma", "barlowcondensed")}
missing = sorted(u for u in used if u not in known)
if missing:
    sys.exit("no licence row: " + "\n".join(missing))

FILES = {"CC0-1.0": "CC0-1.0.txt", "CC-BY-4.0": "CC-BY-4.0.txt", "OFL-1.1": "OFL-1.1.txt", "MIT": "MIT-Rocketbox.txt", "PDM-1.0": "NOTES.txt", "TDC-RoyaltyFree/CC0": "NOTES.txt"}
groups = {}
for r in rows:
    if r["licence"] not in FILES or not r["attribution"]:
        sys.exit(f"{r['dest']}: licence {r['licence']!r}, attribution {r['attribution']!r}")
    a = re.sub(r"@\S*\.\.\.", "", r["attribution"])
    # one line an author where the only difference is the file name
    a = re.sub(r"(Work With Sounds project), via Wikimedia Commons File:.*", r"\1, via Wikimedia Commons (recordings WWS_*)", a)
    groups.setdefault(r["licence"], set()).add(a)
out = ["TORINO / Sotto i portici: credits", "Made from data/manifest/assets.tsv by tools/tex/credits.py; do not edit.", "",
       "City data", "  Città di Torino, Geoportale. CC BY 4.0", "  Regione Piemonte, digital terrain model. CC BY 4.0", "  © OpenStreetMap contributors. ODbL 1.0", ""]
for lic in sorted(groups, key=lambda k: (k == "CC0-1.0", k)):
    out += [f"{lic} (LICENSES/{FILES[lic]})"] + ["  " + a for a in sorted(groups[lic], key=str.lower)] + [""]
assert all(os.path.exists("LICENSES/" + f) for f in FILES.values())
text = "\n".join(out)
path = "LICENSES/CREDITS.txt"
if "--check" in sys.argv:
    if open(path, encoding="utf-8").read() != text: sys.exit("LICENSES/CREDITS.txt is old: run tools/tex/credits.py")
else:
    open(path, "w", encoding="utf-8").write(text)
print(f"credits: {len(rows)} rows, {sum(map(len, groups.values()))} lines, {len(used)} used files checked, none without a licence")
