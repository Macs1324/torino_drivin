#!/usr/bin/env python3
"""Private working copies for parallel owners.

    ws.py new OWNER     make build/w2/OWNER/ws from the shared tree
    ws.py pull OWNER    merge what others published into it (three-way)
    ws.py push OWNER    pull, run `blood check` there (and compile changed shaders), then publish to the shared tree

A conflict stops the command and leaves markers in the private file. Deleting a file is published too.
"""
import fcntl
import os
import pathlib
import shutil
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
if ROOT.parent.parent.name == "w2":
    ROOT = ROOT.parents[3]
TOP_SKIP = {"build", "data", "captures", "out", ".git", ".direnv", "result"}


def files(root):
    out = {}
    for d, dirs, names in os.walk(root):
        rel = pathlib.Path(d).relative_to(root)
        dirs[:] = [x for x in dirs if x != "__pycache__" and not (rel == pathlib.Path(".") and x in TOP_SKIP)]
        for n in names:
            p = pathlib.Path(d) / n
            if not p.is_symlink():
                out[str(rel / n)] = p.read_bytes()
    man = root / "data/manifest"
    if man.is_dir() and not (root / "data").is_symlink():
        for p in man.iterdir():
            out[f"data/manifest/{p.name}"] = p.read_bytes()
    return out


def put(root, name, data):
    p = root / name
    if data is None:
        p.unlink(missing_ok=True)
        return
    p.parent.mkdir(parents=True, exist_ok=True)
    mode = p.stat().st_mode if p.exists() else ((ROOT / name).stat().st_mode if (ROOT / name).exists() else 0o644)
    p.write_bytes(data)
    p.chmod(mode)


def merge(home, mine, base, theirs, name):
    d = home / "merge"
    d.mkdir(exist_ok=True)
    for k, v in (("mine", mine), ("base", base), ("theirs", theirs)):
        (d / k).write_bytes(v)
    r = subprocess.run(["git", "merge-file", "-p", d / "mine", d / "base", d / "theirs"], capture_output=True)
    return r.stdout, r.returncode != 0


def pull(home):
    ws, base = home / "ws", home / "base"
    mine, old, real = files(ws), files(base), files(ROOT)
    bad = [n for n, v in mine.items() if b"\n<<<<<<< " in v]
    if bad:
        sys.exit("resolve the conflict markers first: " + ", ".join(bad))
    for n in sorted(set(old) | set(real)):
        o, r, m = old.get(n), real.get(n), mine.get(n)
        if r == o:
            continue
        if m == o or m == r:
            put(ws, n, r)
        elif r is None or m is None:
            print(f"kept your version of {n}: one side deleted it, the other changed it")
        else:
            text, clash = merge(home, m, o or b"", r, n)
            put(ws, n, text)
            if clash:
                bad.append(n)
        put(base, n, r)
    # Data files that came later.
    for f in (ROOT / "data/cooked").iterdir():
        if not f.name.endswith(".new") and not os.path.lexists(ws / "data/cooked" / f.name):
            (ws / "data/cooked" / f.name).symlink_to(f)
    if bad:
        sys.exit("CONFLICT, fix the markers in: " + ", ".join(bad))


def main():
    if len(sys.argv) != 3 or sys.argv[1] not in ("new", "pull", "push"):
        sys.exit(__doc__)
    verb, home = sys.argv[1], ROOT / "build/w2" / sys.argv[2]
    ws, base = home / "ws", home / "base"
    (ROOT / "build/w2").mkdir(parents=True, exist_ok=True)
    with open(ROOT / "build/w2/lock", "w") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        if verb == "new":
            if ws.exists():
                sys.exit(f"{ws} exists already")
            for n, v in files(ROOT).items():
                put(ws, n, v)
                put(base, n, v)
            (ws / "data/cooked").mkdir(parents=True)
            (ws / "build").mkdir()
            (ws / "data/raw").symlink_to(ROOT / "data/raw")
            (ws / "captures").symlink_to(ROOT / "captures")
            (ws / "build/gpu.lock").symlink_to(ROOT / "build/gpu.lock")
            shutil.copy(ROOT / "build/devenv.sh", ws / "build")
            for f in (ROOT / "data/cooked").iterdir():
                if f.name == "shaders.pak":
                    shutil.copy(f, ws / "data/cooked")
                else:
                    (ws / "data/cooked" / f.name).symlink_to(f)
            return
        pull(home)
        if verb == "push":
            now, was = files(ws), files(base)
            if any(n.startswith("shaders/") and now.get(n) != was.get(n) for n in set(now) | set(was)):
                r = subprocess.run(["bash", "tools/shaders.sh", "8"], cwd=ws, capture_output=True, text=True)
                if r.returncode:
                    sys.exit("not published, the merged shaders do not compile:\n" + (r.stdout + r.stderr)[-3000:])
            r = subprocess.run(["blood", "check"], cwd=ws, env={**os.environ, "BLOOD_DB": os.path.expanduser(f"~/.cache/torinosimulator/db/w2-{sys.argv[2]}")}, capture_output=True, text=True)
            if r.returncode:
                sys.exit("not published, `blood check` failed:\n" + (r.stdout + r.stderr)[-3000:])
            mine, old, n = files(ws), files(base), 0
            for name in sorted(set(mine) | set(old)):
                if mine.get(name) != old.get(name):
                    put(ROOT, name, mine.get(name))
                    put(base, name, mine.get(name))
                    print("published", name)
                    n += 1
            print(f"{n} files published")


main()
