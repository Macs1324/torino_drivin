#!/usr/bin/env python3
"""get.py DEST URL ENDPOINT USD WHAT...: fetch one generated file into data/raw/gen/DEST, log its cost and its licence row.

USD is the estimate for the job (0 for a second file of the same job). DEST '-' only logs the cost of a job whose output is not kept.
The file is staged in git; commit it with the work that uses it, and add its prompt to data/manifest/gen_recipes.json.
data/raw/gen/spend.tsv: time, endpoint, what, estimated USD. data/manifest/gen.tsv has the columns of assets.tsv.
"""
import datetime, fcntl, hashlib, os, subprocess, sys, urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
GEN = os.path.join(ROOT, "data/raw/gen")
MANIFEST = os.path.join(ROOT, "data/manifest/gen.tsv")
HEAD = "dest\turl\tbytes\tsha256\tlicence\tattribution\n"


def main(dest, url, endpoint, usd, what):
    os.makedirs(GEN, exist_ok=True)
    with open(os.path.join(GEN, ".lock"), "w") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        spend = os.path.join(GEN, "spend.tsv")
        if not os.path.exists(spend):
            open(spend, "w").write("time\tendpoint\twhat\testimated_usd\n")
        if float(usd) > 0:
            now = datetime.datetime.now().isoformat(timespec="seconds")
            open(spend, "a").write(f"{now}\t{endpoint}\t{what}\t{float(usd):.4f}\n")
    if dest == "-":
        return
    path = os.path.join(GEN, dest)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    req = urllib.request.Request(url, headers={"User-Agent": "curl/8"})
    data = urllib.request.urlopen(req, timeout=300).read()
    open(path, "wb").write(data)
    row = f"gen/{dest}\tgenerated:{endpoint}\t{len(data)}\t{hashlib.sha256(data).hexdigest()}\tfal-commercial\tGenerated with {endpoint} on fal.ai: {what}\n"
    with open(os.path.join(GEN, ".lock"), "w") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        rows = open(MANIFEST).read().splitlines(True)[1:] if os.path.exists(MANIFEST) else []
        rows = [r for r in rows if not r.startswith(f"gen/{dest}\t")] + [row]
        open(MANIFEST, "w").write(HEAD + "".join(sorted(rows)))
        # Paid files go into git at once: a clone without them cannot be repaired for free.
        subprocess.run(["git", "-C", ROOT, "add", "--", path, MANIFEST, spend], check=True)
    print(f"{dest} {len(data)}")


if len(sys.argv) < 6:
    sys.exit(__doc__)
main(sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4], " ".join(sys.argv[5:]))
