"""Draw a `tmrun citydump` from above: draw.py DUMP OUT.png X Z SIZE [SHOT] [GROUND]

X Z is the middle and SIZE the width in metres. GROUND is the output of `tmrun ground`.
"""
import json, sys
from PIL import Image, ImageDraw
rows = [json.loads(x) for x in open(sys.argv[1])]
net, shots = rows[0], rows[1:]
cx, cz, size = map(float, sys.argv[3:6])
shot = shots[int(sys.argv[6]) if len(sys.argv) > 6 else -1] if shots else {"boxes": [], "people": [], "colours": []}
W = 2800
k = W / size
im = Image.new("RGB", (W, W), "#b9a98a")
d = ImageDraw.Draw(im)
at = lambda x, z: ((x - cx) * k + W / 2, (z - cz) * k + W / 2)
def poly(pts, c, w): d.line([at(*p) for p in pts], fill=c, width=max(1, round(w * k)), joint="curve")
if len(sys.argv) > 7:
    g = open(sys.argv[7]).read().split("\n")
    gx, gz, n = map(float, g[0].split())
    tone = {"r": "#6a6c70", "b": "#8b8a86", "f": "#cfc6b2", "c": "#e0b98a", "w": "#6f93a8", "s": "#a99", "p": "#8d7f6a", "#": "#40362c", ".": "#201c18"}
    px = Image.new("RGB", (len(g[1]), len(g) - 2))
    px.putdata([tuple(bytes.fromhex(tone.get(c, "#fff").ljust(7, "0")[1:7] if len(tone.get(c, "#fff")) == 7 else "".join(2 * q for q in tone.get(c, "#fff")[1:]))) for r in g[1:-1] for c in r])
    a, b = at(gx, gz), at(gx + n, gz + n)
    im.paste(px.resize((round(b[0] - a[0]), round(b[1] - a[1])), 0), (round(a[0]), round(a[1])))
else:
    for q in (4, 3, 2, 1):
        for l in net["lanes"]:
            if l["k"] == q: poly(l["p"], {1: "#77797e" if l["f"] & 8 else "#7d6f8e" if l["f"] & 16 else "#5a5c60", 2: "#5a5c60"}.get(q, "#d8d2c4"), l["w"])
for l in net["lanes"]:
    if l["k"] == 2: poly(l["p"], "#20d0e0", .25)
    elif l["k"] == 1: poly(l["p"], "#999" if l["f"] & 8 else "#c6f" if l["f"] & 16 else "#fff", .12)
    else: poly(l["p"], "#0a7" if l["f"] & 1 else "#2a4", .15)
for l in net["lanes"]:
    if l["f"] & 1 and 0 <= l["g"] < len(shot["colours"]) and l["k"] != 3:
        c = {0: "#e33", 1: "#2c5", 2: "#fb2"}.get(shot["colours"][l["g"]], "#777")
        x, y = at(*l["p"][0]); r = .7 * k; d.ellipse((x - r, y - r, x + r, y + r), fill=c)
for x, z, r, c in [(*q[:2], .9, "#ff0") for q in net.get("stops", [])]:
    x, y = at(x, z); d.ellipse((x - r * k, y - r * k, x + r * k, y + r * k), outline=c, width=3)
paint = {16: "#e8a020", 9: "#ffffff", 10: "#f0d020", 3: "#d8d8f0", 4: "#e050a0", 32: "#1030ff"}
for x, z, dx, dz, hl, hw, kind, lamps, model in shot["boxes"]:
    c = "#8a8f98" if kind == 0 and model != 9 else paint.get(model, paint[16] if kind == 2 else "#3d7fd0")
    px, pz = -dz, dx
    d.polygon([at(x + dx * a + px * b, z + dz * a + pz * b) for a, b in ((hl * .6, -hw), (hl, 0), (hl * .6, hw), (-hl, hw), (-hl, -hw))], fill=c, outline="#111")
    for bit, b, e, col in ((4, 0, -1, "#f22"), (16, -1, 1, "#fa0"), (32, 1, 1, "#fa0")):
        if lamps & bit:
            u, v = at(x + dx * hl * e * .9 + px * hw * b, z + dz * hl * e * .9 + pz * hw * b); r = .4 * k; d.ellipse((u - r, v - r, u + r, v + r), fill=col)
for x, z, s, clip in shot["people"]:
    u, v = at(x, z); r = .3 * k; d.ellipse((u - r, v - r, u + r, v + r), fill={0: "#c22", 1: "#922", 2: "#f0f", 3: "#d80", 4: "#06f", 5: "#0a4", 6: "#808", 7: "#088"}.get(clip, "#000"), outline="#fff")
im.resize((1400, 1400), Image.LANCZOS).save(sys.argv[2])
