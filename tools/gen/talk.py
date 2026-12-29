#!/usr/bin/env python3
"""talk.py: cuts the recordings of data/raw/gen/talk into single lines, build/life/cut/say_*.wav, and writes build/life/talk.tsv.

Each recording holds the lines of one person in the order of the prompt in data/manifest/gen_recipes.json, with silence between them. The
cuts are found by length: the pauses that are long, and lie where the number of letters says the lines should end.
"""
import json, os, re, subprocess, wave
import numpy as np

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
RATE, HOP = 24000, 240
OUT = os.path.join(ROOT, "build/life/cut")


def cuts(x, lines, starts={}):
    e = np.array([np.sqrt((x[i:i + HOP] ** 2).mean()) for i in range(0, len(x) - HOP, HOP)])
    loud = e > np.percentile(e, 95) * 0.02
    # A breath or a lip is no word.
    runs, start = [], None
    for i, v in enumerate(np.append(loud, False)):
        if v and start is None:
            start = i
        elif not v and start is not None:
            runs.append([start, i])
            start = None
    words = [r for r in runs if r[1] - r[0] >= 4]
    parts = [words[0]]
    for r in words[1:]:
        if r[0] - parts[-1][1] < 18:
            parts[-1][1] = r[1]
        else:
            parts.append(r)
    n, m = len(parts), len(lines)
    length = [max(6.0, len(re.sub(r"[^\w]", "", t)) + 3.0 * len(re.findall(r"[.?!:;,]", t))) for t in lines]
    speed = sum(b - a for a, b in parts) / sum(length)
    best = np.full((m + 1, n + 1), np.inf)
    back = np.zeros((m + 1, n + 1), int)
    best[0][0] = 0
    for k in range(1, m + 1):
        for j in range(k, n + 1):
            for i in range(k - 1, j):
                if best[k - 1][i] == np.inf:
                    continue
                t = starts.get(str(k - 1))
                if t and i and not parts[i - 1][1] * HOP <= t * RATE <= parts[i][0] * HOP:
                    continue
                spoken = sum(b - a for a, b in parts[i:j])
                off = np.log(spoken / (length[k - 1] * speed)) ** 2 * (3 if lines[k - 1][0] != "<" else 0.3)
                # Pauses inside a line cost their length.
                inner = sum(max(0, parts[q + 1][0] - parts[q][1] - 45) for q in range(i, j - 1)) / 40
                # A short pause is no end of a line.
                gap = parts[i][0] - parts[i - 1][1] if i else 99
                c = best[k - 1][i] + off + inner + max(0, 70 - gap) / 25
                if c < best[k][j]:
                    best[k][j], back[k][j] = c, i
    out, j = [], n
    for k in range(m, 0, -1):
        i = back[k][j]
        out.append((parts[i][0], parts[j - 1][1]))
        j = i
    return out[::-1], best[m][n] / m


def main():
    os.makedirs(OUT, exist_ok=True)
    recipes = json.load(open(os.path.join(ROOT, "data/manifest/gen_recipes.json")))
    rows = []
    for key in sorted(k for k in recipes if k.startswith("gen/talk/")):
        name = os.path.basename(key)[:-5]
        person = re.sub(r"_\d$", "", name)
        lines = [t.strip() for t in recipes[key]["input"]["prompt"].split("[long pause]")]
        b = subprocess.run(["ffmpeg", "-v", "error", "-i", os.path.join(ROOT, "data/raw", key), "-ac", "1", "-ar", str(RATE), "-f", "f32le", "-"], check=True, stdout=subprocess.PIPE).stdout
        x = np.frombuffer(b, "<f4").astype(np.float64)
        # "mute" in the recipe: seconds from and to of a word that the model made up.
        for f, t in recipes[key].get("mute", []):
            x[int(f * RATE):int(t * RATE)] = 0
        # "starts" in the recipe: before which second a line begins, by its number, where the lengths alone cut wrong.
        marks, cost = cuts(x, lines, recipes[key].get("starts", {}))
        for t, (a, b) in zip(lines, marks):
            a, b = max(0, a * HOP - 960), min(len(x), b * HOP + 2400)
            y = x[a:b].copy()
            y[:240] *= np.linspace(0, 1, 240)
            y[-1200:] *= np.linspace(1, 0, 1200)
            word = {"<laugh>": "laugh", "<sigh>": "sigh"}.get(t) or re.sub(r"\W+", "_", t.lower())[:28].strip("_")
            clip = f"say_{person}_{word}"
            y *= 0.89 / max(np.abs(y).max(), 1e-6)
            with wave.open(f"{OUT}/{clip}.wav", "wb") as w:
                w.setnchannels(1); w.setsampwidth(2); w.setframerate(RATE)
                w.writeframes(np.round(y * 32767).astype("<i2").tobytes())
            rows.append((clip, person, f"{(b - a) / RATE:.2f}", t))
        print(f"{name}\t{len(lines)} lines\tfit {cost:.3f}")
    # A line that was recorded again takes the place of the first.
    rows = list({r[0]: r for r in rows}.values())
    open(os.path.join(ROOT, "build/life/talk.tsv"), "w").write("".join("\t".join(r) + "\n" for r in rows))


if __name__ == "__main__":
    main()
