#!/usr/bin/env python3
"""python3 -I tools/geo/hill_test.py: the geometry helpers of hill.py."""
import os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import numpy as np
import shapely
import hill


def wall(a, b, y0, y1):
    """Two triangles of an upright wall whose outside is on the right of a to b seen from above with z to the south."""
    p, q = np.array([a[0], y0, a[1]]), np.array([b[0], y0, b[1]])
    up = np.array([0, y1 - y0, 0])
    return [[p, q, q + up], [p, q + up, p + up]]


def runs_join_what_is_in_line():
    t = np.array(wall((0, 0), (5, 0), 0, 8) + wall((5, 0), (12, 0), 0, 8) + wall((12, 0), (12, -6), 0, 8), float)
    r = hill.wall_runs(t)
    assert len(r) == 2, r
    long = max(np.hypot(*(b - a)) for a, b, *_ in r)
    assert abs(long - 12) < 1e-6
    for a, b, foot, top, out, rim in r:
        assert foot == 0 and top == 8
        d = (b - a) / np.hypot(*(b - a))
        # The left end comes first seen from outside.
        assert np.allclose([-d[1], d[0]], out), (a, b, out)


def runs_part_at_a_step():
    t = np.array(wall((0, 0), (5, 0), 0, 8) + wall((5, 0), (10, 0), 0, 5), float)
    assert len(hill.wall_runs(t)) == 2


def the_rim_falls_with_the_street():
    t = np.array(wall((0, 0), (5, 0), 0, 8) + wall((5, 0), (12, 0), 0, 8), float)
    t[:, :, 1] = np.where(t[:, :, 1] > 0, 8 - t[:, :, 0] * .05, 0)
    (a, b, foot, top, out, rim), = hill.wall_runs(t)
    assert top == 8
    left = a[0]
    for x in (0, 3, 9, 12): assert abs(np.interp(abs(x - left), rim[:, 0], rim[:, 1]) - (8 - x * .05)) < 1e-6, (x, rim)


def boxes_follow_an_angle():
    e, n = hill.EAST, hill.NORTH
    whole = shapely.box(e, n, e + 20, n + 10)
    assert len(hill.boxes(whole)) == 1
    angle = shapely.union(shapely.box(e, n, e + 60, n + 10), shapely.box(e, n, e + 10, n + 60))
    got = hill.boxes(angle)
    assert len(got) > 1
    area = sum(np.hypot(*(a[1] - a[0])) * np.hypot(*(a[3] - a[0])) for _, a in got)
    assert area < 1.5 * angle.area, area
    assert abs(sum(p.area for p, _ in got) - angle.area) < 60


def tiles_look_up():
    wz, wx = np.mgrid[0:3, 0:3] * 10
    V, I = [], []
    head = hill.emit([(0, 0), (1, 1)], 1, 0, wx, wz, np.zeros((3, 3)), np.dstack([np.zeros((3, 3)), np.ones((3, 3)), np.zeros((3, 3))]), V, I, 0, 0)
    p = V[0][:, :3][I[0].reshape(-1, 3)]
    assert head[1] == 7 and head[3] == 12
    assert (np.cross(p[:, 1] - p[:, 0], p[:, 2] - p[:, 0])[:, 1] > 0).all()


for f in (runs_join_what_is_in_line, runs_part_at_a_step, the_rim_falls_with_the_street, boxes_follow_an_angle, tiles_look_up): f(); print("ok", f.__name__)
