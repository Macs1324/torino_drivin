"""Where the city ends: `AREAS` and `RING` of world/map.blood, read from there so that there is one place to change them."""
import os, re
import shapely

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))


def outline():
    """The part a player can reach, and the same with the ring of streets seen beyond it, in world metres."""
    src = open(ROOT + "/world/map.blood", encoding="utf-8").read()
    rows = re.search(r"pub const AREAS: \[\[f32; 4\]; \d+\] = \[(.*?)\]\n", src, re.S)[1]
    boxes = [shapely.box(*map(float, r.split(","))) for r in re.findall(r"\[([^\[\]]+)\]", rows)]
    ring = float(re.search(r"pub const RING: f32 = ([\d.]+)", src)[1])
    return shapely.union_all(boxes), shapely.union_all([shapely.box(b.bounds[0] - ring, b.bounds[1] - ring, b.bounds[2] + ring, b.bounds[3] + ring) for b in boxes])
