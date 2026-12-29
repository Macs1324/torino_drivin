#!/usr/bin/env python3
"""talk_check.py MODEL [NAME...]: writes down with whisper-cli what each cut line says and compares it with its text. Nobody listens here, so this is
the ear. build/life/check.tsv: clip, likeness 0 to 1, what was heard. Then tools/gen/spoken.tsv: the clips for the game, with the word that a reaction
really is. A line under 0.72 stays out. With MODEL `-` only that list. Run it inside `nix shell nixpkgs#whisper-cpp`."""
import difflib, os, re, subprocess, sys, tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))))
LIFE = os.path.join(ROOT, "build/life")
WORDS = {"hello": ("Buongiorno.",), "thanks": ("Grazie.", "La ringrazio."), "bye": ("Arrivederci.",), "well": ("Eh, già.",)}
plain = lambda t: re.sub(r"[^\w]+", " ", t.lower()).strip()



def likeness(text, heard):
    """The model says short words twice; numbers come as digits."""
    a, h = plain(text).replace(" ", ""), plain(heard).replace("12", "dodici").split()
    n = len(plain(text).split())
    if n <= 4 and len(h) >= 2 * n and h[:n] == h[n:2 * n]: h = h[:n]
    # A piece of the line before is worse than a word misheard.
    if n > 4 and len("".join(h)) > 1.25 * len(a): return 0.0
    return difflib.SequenceMatcher(None, a, "".join(h)).ratio()


def pick():
    """A reaction is what was heard, not what it was cut for: a cut that slipped by one word still gives good ones."""
    heard = {k: v.rstrip("\n").split("\t")[2] for k, v in kept.items()}
    out, people = [], {}
    for clip, who, _, text in every:
        people.setdefault(who, []).append((clip, text))
    for who, all_ in people.items():
        short = [(c, t) for c, t in all_ if t[0] == "<" or any(t in w for w in WORDS.values())]
        slipped = 0
        for word, texts in WORDS.items():
            mine = [c for c, t in short if t in texts]
            best = max(((likeness(t, heard.get(c, "")), c) for c, _ in short for t in texts), default=(0, ""))
            if best[0] >= 0.72:
                out.append((best[1], word))
            slipped += best[0] >= 0.72 and best[1] not in mine
        for c, t in short:
            # A laugh with a word in it is not one, nor a sigh that says "sigh". "Grazie a tutti" is what the model writes where nobody speaks.
            h = heard.get(c, "sigh").lower().replace("grazie a tutti", "")
            if t[0] == "<" and not slipped and not re.search(r"buon|graz|ringraz|arriv|già|sigh|cosa", h):
                out.append((c, t[1:-1]))
        out += [(c, "") for c, t in all_ if (c, t) not in short and likeness(t, heard.get(c, "")) >= 0.72]
    order = [r[0] for r in every]
    with open(os.path.join(ROOT, "tools/gen/spoken.tsv"), "w") as o:
        o.write("clip\tword\n" + "".join(f"{c}\t{w}\n" for c, w in sorted(out, key=lambda x: order.index(x[0]))))
    print(len(out), "of", len(every), "clips are good")


rows = [l.rstrip("\n").split("\t") for l in open(f"{LIFE}/talk.tsv")]
every = rows
rows = [r for r in rows if sys.argv[1] != "-" and (not sys.argv[2:] or r[1] in sys.argv[2:] or r[0] in sys.argv[2:])]
kept = {}
if (sys.argv[2:] or not rows) and os.path.exists(f"{LIFE}/check.tsv"):
    kept = {l.split("\t")[0]: l for l in open(f"{LIFE}/check.tsv")}
if not rows:
    pick()
    sys.exit()
with tempfile.TemporaryDirectory() as d:
    files = []
    for r in rows:
        f = f"{d}/{r[0]}.wav"
        subprocess.run(["ffmpeg", "-v", "error", "-i", f"{LIFE}/cut/{r[0]}.wav", "-af", "adelay=300,apad=pad_dur=0.4", "-ar", "16000", f], check=True)
        files.append(f)
    text = lambda f: " ".join(open(f + ".txt").read().split())
    # The short window is quick; now and then the model goes round in circles in it, and hears well in the full one.
    for ac in ("800", "0"):
        some = [f for r, f in zip(rows, files) if ac == "800" or len(r[3]) > 40 and likeness(r[3], text(f)) < 0.72]
        if not some: continue
        subprocess.run(["whisper-cli", "-m", sys.argv[1], "-l", "it", "-t", "4", "-np", "-nt", "-otxt", "-ac", ac, *some], check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, env=os.environ | {"OPENBLAS_NUM_THREADS": "1", "OMP_NUM_THREADS": "4"})
    bad = 0
    for r, f in zip(rows, files):
        heard = text(f)
        like = likeness(r[3], heard)
        kept[r[0]] = f"{r[0]}\t{like:.2f}\t{heard}\n"
        if like < 0.85:
            bad += like < 0.72
            print(f"{like:.2f}\t{r[0]}\t{r[2]} s\n\ttext  {r[3]}\n\theard {heard}")
open(f"{LIFE}/check.tsv", "w").writelines(kept[k] for k in sorted(kept))
print(len(rows), "lines,", bad, "under 0.72")
pick()
