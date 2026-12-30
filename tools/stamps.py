#!/usr/bin/env python3
"""Stamps of tools/data.sh: what a step was cooked from, by content, so that a checkout or a copy does not make data look old.

    stamps.py key COMMAND PATH...   the key of a step with these inputs (files or folders)
    stamps.py check LIST DIR        LIST holds a step a line, NAME<TAB>PATHS<TAB>COMMAND; prints the steps whose DIR/NAME.done is another
    stamps.py test

Tests and compiled Python are no inputs. The hash of a file is kept in build/data/hashes.json and is used again while its size and time stay.
"""
import fcntl
import hashlib
import json
import os
import pathlib
import sys
import tempfile

CACHE = pathlib.Path("build/data/hashes.json")


def inputs(paths):
    out = set()
    for p in paths:
        if os.path.isfile(p):
            out.add(os.path.normpath(p))
        for d, dirs, names in os.walk(p):
            dirs[:] = [x for x in dirs if x != "__pycache__"]
            out.update(os.path.normpath(os.path.join(d, n)) for n in names)
    return sorted(p for p in out if not p.endswith(("_tests.blood", ".pyc")) and os.path.isfile(p))


class Hashes:
    def __init__(self, cache):
        self.cache, self.new = cache, {}
        try:
            self.known = json.loads(cache.read_text())
        except (OSError, ValueError):
            self.known = {}

    def of(self, path):
        s = os.stat(path)
        state = [s.st_size, s.st_mtime_ns]
        q = self.new.get(path) or self.known.get(path)
        if not q or q[:2] != state:
            with open(path, "rb") as f:
                q = state + [hashlib.file_digest(f, "sha256").hexdigest()]
            self.new[path] = q
        return q[2]

    def key(self, command, paths):
        h = hashlib.sha256(command.encode() + b"\n")
        for p in inputs(paths):
            h.update(f"{p} {self.of(p)}\n".encode())
        return h.hexdigest()

    def save(self):
        if not self.new:
            return
        self.cache.parent.mkdir(parents=True, exist_ok=True)
        # Steps run side by side.
        with open(self.cache.with_suffix(".lock"), "w") as lock:
            fcntl.flock(lock, fcntl.LOCK_EX)
            whole = Hashes(self.cache).known | self.new
            part = self.cache.with_suffix(".part")
            part.write_text(json.dumps(whole))
            part.replace(self.cache)


def stale(hashes, rows, done):
    for row in rows:
        name, paths, command = row.split("\t", 2)
        try:
            was = (pathlib.Path(done) / f"{name}.done").read_text().strip()
        except OSError:
            was = ""
        if was != hashes.key(command, paths.split()):
            yield name


def test():
    with tempfile.TemporaryDirectory() as d:
        d = pathlib.Path(d)
        (d / "in").mkdir()
        a, t = d / "in/a.py", d / "in/a_tests.blood"
        a.write_text("one")
        cache = d / "hashes.json"
        first = Hashes(cache)
        key = first.key("cook", [str(d / "in")])
        first.save()
        os.utime(a, (1, 1))
        t.write_text("a test")
        assert Hashes(cache).key("cook", [str(d / "in")]) == key, "a time or a test is no change"
        assert Hashes(cache).key("cook more", [str(d / "in")]) != key
        (d / "x.done").write_text(key + "\n")
        row = f"x\t{d / 'in'}\tcook"
        assert list(stale(Hashes(cache), [row], d)) == []
        a.write_text("two")
        assert list(stale(Hashes(cache), [row], d)) == ["x"]
        assert list(stale(Hashes(cache), [f"never\t{d}\tcook"], d)) == ["never"]
    print("stamps: ok")


if __name__ == "__main__":
    what = sys.argv[1] if len(sys.argv) > 1 else ""
    if what == "test":
        test()
    elif what == "key" and len(sys.argv) > 2:
        h = Hashes(CACHE)
        print(h.key(sys.argv[2], sys.argv[3:]))
        h.save()
    elif what == "check" and len(sys.argv) == 4:
        h = Hashes(CACHE)
        print(*stale(h, pathlib.Path(sys.argv[2]).read_text().splitlines(), sys.argv[3]))
        h.save()
    else:
        sys.exit(__doc__)
