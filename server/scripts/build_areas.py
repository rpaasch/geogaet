#!/usr/bin/env python3
"""Bygger områdedata til GeoGæt ud fra GeoJSON i data/source.

  data/areas/index.json   – alle områder: id, type, navn, bbox, areal (til søgning og vægtning)
  data/areas/<id>.json     – forenklede polygoner for ét område (hentes kun når området spilles)

Kilder (CC BY 4.0, Klimadatastyrelsen / DAGI via DAWA):
  postnumre.geojson  – github.com/mortenscheel/postnumre-geojson-clipped (havområder fjernet)
  kommuner.geojson   – github.com/blackplague/geojson-danish-municipalities
Kør: python3 scripts/build_areas.py
"""
import json, math, os, sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, "data", "source")
OUT = os.path.join(ROOT, "data", "areas")
TOL = 0.00025  # ca. 15–25 m – rigeligt til at afgøre om et punkt er indenfor


def dp(points, tol):
    """Douglas–Peucker-forenkling af en ring."""
    if len(points) < 4:
        return points
    keep = [False] * len(points)
    keep[0] = keep[-1] = True
    stack = [(0, len(points) - 1)]
    while stack:
        a, b = stack.pop()
        ax, ay = points[a]; bx, by = points[b]
        dx, dy = bx - ax, by - ay
        norm = math.hypot(dx, dy)
        best, idx = -1.0, -1
        for i in range(a + 1, b):
            px, py = points[i]
            if norm == 0:  # lukket ring: start og slut er samme punkt
                d = math.hypot(px - ax, py - ay)
            else:
                d = abs(dy * px - dx * py + bx * ay - by * ax) / norm
            if d > best:
                best, idx = d, i
        if best > tol and idx > 0:
            keep[idx] = True
            stack += [(a, idx), (idx, b)]
    return [p for p, k in zip(points, keep) if k]


def ring_area_km2(ring):
    lat0 = math.radians(sum(p[1] for p in ring) / len(ring))
    kx, ky = 111.32 * math.cos(lat0), 110.57
    s = 0.0
    for (x1, y1), (x2, y2) in zip(ring, ring[1:] + ring[:1]):
        s += (x1 * kx) * (y2 * ky) - (x2 * kx) * (y1 * ky)
    return abs(s) / 2


def clean(geom):
    polys = geom["coordinates"] if geom["type"] == "MultiPolygon" else [geom["coordinates"]]
    out, area = [], 0.0
    for poly in polys:
        rings = []
        for i, ring in enumerate(poly):
            pts = [(round(p[0], 5), round(p[1], 5)) for p in ring]
            pts = dp(pts, TOL)
            if len(pts) < 4:
                continue
            a = ring_area_km2(pts[:-1])
            if i == 0:
                if a < 0.002:  # dropper småøer/holme under ~2000 m²
                    break
                area += a
            else:
                area -= a
            rings.append([[round(x, 4), round(y, 4)] for x, y in pts])
        if rings:
            out.append(rings)
    return out, area


def bbox(polys):
    xs = [p[0] for poly in polys for ring in poly for p in ring]
    ys = [p[1] for poly in polys for ring in poly for p in ring]
    return [min(xs), min(ys), max(xs), max(ys)]


def main():
    os.makedirs(OUT, exist_ok=True)
    for f in os.listdir(OUT):
        os.remove(os.path.join(OUT, f))
    index = []

    for feat in json.load(open(os.path.join(SRC, "kommuner.geojson")))["features"]:
        p = feat["properties"]
        code = f'{int(p["lau_1"]):04d}'
        polys, area = clean(feat["geometry"])
        if not polys:
            continue
        aid = "k" + code
        index.append({"id": aid, "t": "k", "n": f'{p["navn"]} Kommune', "c": code,
                      "b": bbox(polys), "a": round(area, 2)})
        json.dump({"p": polys}, open(os.path.join(OUT, aid + ".json"), "w"), separators=(",", ":"))

    for feat in json.load(open(os.path.join(SRC, "postnumre.geojson")))["features"]:
        p = feat["properties"]
        if not feat.get("geometry"):
            continue
        polys, area = clean(feat["geometry"])
        if not polys or area < 0.01:
            continue  # stormodtagere o.l. uden reelt areal
        aid = "p" + p["nr"]
        index.append({"id": aid, "t": "p", "n": f'{p["nr"]} {p["navn"]}', "c": p["nr"],
                      "b": bbox(polys), "a": round(area, 2)})
        json.dump({"p": polys}, open(os.path.join(OUT, aid + ".json"), "w"), separators=(",", ":"))

    index.sort(key=lambda a: (a["t"] != "k", a["n"]))
    json.dump(index, open(os.path.join(OUT, "index.json"), "w"), ensure_ascii=False, separators=(",", ":"))
    k = sum(1 for a in index if a["t"] == "k")
    print(f"{k} kommuner, {len(index) - k} postnumre")


if __name__ == "__main__":
    sys.exit(main())
