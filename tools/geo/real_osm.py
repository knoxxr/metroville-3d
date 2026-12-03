#!/usr/bin/env python3
"""Convert OpenStreetMap data around a real city (see cities.py) into the game's map layout file.

Input: either an Overpass JSON answer ("out geom") or an .osm.pbf extract (needs pyosmium).
Output: godot/data/maps/<city>_osm.json in local metres from the city's origin (x = east, y = north):

  roads     [[class, name, bridge|tunnel|"", [[x, y], ...]], ...]  simplified centrelines
  rails     [[name, [[x, y], ...]], ...]
  stations  [[x, y, name, "rail"|"subway", route_ref], ...]          route_ref: lines serving it ("1;2;3")
  landuse   [[kind, name, area_m2, cx, cy, [[x, y], ...]], ...]       outer rings, simplified;
            kind "apartments" = residential land holding an apartment complex
  amenities [[kind, name, x, y], ...]
  dongs     [[name, [[x, y], ...]], ...]                              districts with mapped boundaries (행정동)
  places    [[name, x, y, kind], ...]                                 named neighbourhoods (when no boundaries)
  city      [[x, y], ...]                                             the city's own boundary
  towers    [[x, y, height_m, name, area_m2, yaw_deg, w, d], ...]     tall buildings (>= 45 m) with real heights
  routes    [[ref, name, [[x, y, stop name], ...]], ...]              subway routes, stops in order (from .pbf)
  water     [[name, area_m2, cx, cy, [[x, y], ...]], ...]                lakes and reservoirs

Map data © OpenStreetMap contributors, ODbL 1.0.
Usage: python3 tools/geo/real_osm.py <city> <overpass.json | extract.osm.pbf>
"""
import json, math, os, sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from cities import CITIES

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
HALF = 8150.0
CITY = {}
LAT0 = LON0 = MLAT = MLON = 0.0
BBOX = (0.0, 0.0, 0.0, 0.0)


def setup(city):
    global CITY, LAT0, LON0, MLAT, MLON, BBOX
    CITY = CITIES[city]
    LAT0, LON0 = CITY["origin"]
    MLAT = 111132.92 - 559.82 * math.cos(2 * math.radians(LAT0)) + 1.175 * math.cos(4 * math.radians(LAT0))
    MLON = 111412.84 * math.cos(math.radians(LAT0)) - 93.5 * math.cos(3 * math.radians(LAT0))
    d = 8300.0
    BBOX = (LAT0 - d / MLAT, LON0 - d / MLON, LAT0 + d / MLAT, LON0 + d / MLON)

ROAD_CLASSES = {"motorway", "trunk", "primary", "secondary", "tertiary", "unclassified", "residential",
                "motorway_link", "trunk_link", "primary_link", "secondary_link", "tertiary_link", "living_street"}
LANDUSE = {"residential", "commercial", "retail", "industrial", "railway", "military", "cemetery",
           "construction", "education", "religious", "farmland", "orchard", "greenhouse_horticulture",
           "forest", "grass", "meadow", "recreation_ground", "park", "brownfield", "garages"}
AMENITY = {"school": "school", "university": "university", "college": "university", "hospital": "hospital",
           "clinic": "clinic", "police": "police", "fire_station": "fire", "library": "library",
           "townhall": "community", "community_centre": "community", "marketplace": "market",
           "kindergarten": "kindergarten"}


def local(lat, lon):
    return ((lon - LON0) * MLON, (lat - LAT0) * MLAT)


def inside(p, margin=0.0):
    return abs(p[0]) <= HALF + margin and abs(p[1]) <= HALF + margin


def simplify(pts, tol):
    if len(pts) < 3:
        return pts
    ax, ay = pts[0]
    bx, by = pts[-1]
    L = math.hypot(bx - ax, by - ay)
    best, k = -1.0, 0
    for i in range(1, len(pts) - 1):
        px, py = pts[i]
        d = abs((bx - ax) * (py - ay) - (by - ay) * (px - ax)) / L if L > 1e-6 else math.hypot(px - ax, py - ay)
        if d > best:
            best, k = d, i
    if best <= tol:
        return [pts[0], pts[-1]]
    return simplify(pts[:k + 1], tol)[:-1] + simplify(pts[k:], tol)


def area_centroid(ring):
    a = cx = cy = 0.0
    for i in range(len(ring)):
        x0, y0 = ring[i]
        x1, y1 = ring[(i + 1) % len(ring)]
        c = x0 * y1 - x1 * y0
        a += c
        cx += (x0 + x1) * c
        cy += (y0 + y1) * c
    if abs(a) < 1e-9:
        xs = [p[0] for p in ring]
        ys = [p[1] for p in ring]
        return 0.0, sum(xs) / len(xs), sum(ys) / len(ys)
    return abs(a) / 2.0, cx / (3.0 * a), cy / (3.0 * a)


def join_rings(segments):
    """Joins open member ways (lists of points) into closed rings."""
    segs = [list(s) for s in segments if len(s) >= 2]
    rings = []
    while segs:
        ring = segs.pop(0)
        changed = True
        while ring[0] != ring[-1] and changed:
            changed = False
            for i, s in enumerate(segs):
                if s[0] == ring[-1]:
                    ring += s[1:]
                elif s[-1] == ring[-1]:
                    ring += s[::-1][1:]
                elif s[-1] == ring[0]:
                    ring = s[:-1] + ring
                elif s[0] == ring[0]:
                    ring = s[::-1][:-1] + ring
                else:
                    continue
                segs.pop(i)
                changed = True
                break
        if len(ring) >= 4:
            rings.append(ring)
    return rings


def chain(lines):
    """Joins polylines sharing endpoints (within 2 m) into longer polylines."""
    lines = [list(map(tuple, l)) for l in lines if len(l) >= 2]
    near = lambda a, b: abs(a[0] - b[0]) < 2.0 and abs(a[1] - b[1]) < 2.0
    out = []
    while lines:
        cur = lines.pop(0)
        grown = True
        while grown:
            grown = False
            for i, l in enumerate(lines):
                if near(l[0], cur[-1]):
                    cur += l[1:]
                elif near(l[-1], cur[-1]):
                    cur += l[::-1][1:]
                elif near(l[-1], cur[0]):
                    cur = l[:-1] + cur
                elif near(l[0], cur[0]):
                    cur = l[::-1][:-1] + cur
                else:
                    continue
                lines.pop(i)
                grown = True
                break
        out.append(cur)
    return out


def plen(l):
    return sum(math.dist(l[i], l[i + 1]) for i in range(len(l) - 1))


def seg_dist(p, a, b):
    ax, ay = a
    bx, by = b
    dx, dy = bx - ax, by - ay
    L = dx * dx + dy * dy
    t = 0.0 if L < 1e-9 else max(0.0, min(1.0, ((p[0] - ax) * dx + (p[1] - ay) * dy) / L))
    return math.hypot(p[0] - ax - t * dx, p[1] - ay - t * dy)


def merge_rails(rails):
    """The main line (named in the city config, else the longest continuous surface line) comes first — trains
    run on it; other lines are kept where they do not just run alongside a track already drawn."""
    by = {}
    for n, pts in rails:
        by.setdefault(n, []).append(pts)
    cfg = CITY.get("rails", {})
    main_name = cfg.get("main")
    if main_name is None:
        cands = [(n, l) for n in by for l in chain(by[n])]
        main_name, main = max(cands, key=lambda c: plen(c[1])) if cands else ("", [])
    else:
        main = max(chain(by.get(main_name, [])), key=plen) if by.get(main_name) else []
    main = [p for p in main if inside(p, 150.0)]
    kept = [main] if main else []
    res = [[cfg.get("main_label", main_name), [[round(x), round(y)] for x, y in simplify(main, 4.0)]]] if main else []
    for n in cfg.get("others", sorted(by.keys())):
        for l in sorted(chain(by.get(n, [])), key=plen, reverse=True):
            if plen(l) < 400.0:
                continue
            samples = l[::max(1, len(l) // 12)]
            alongside = sum(1 for p in samples if any(seg_dist(p, k[i], k[i + 1]) < 25.0 for k in kept for i in range(len(k) - 1)))
            if alongside > len(samples) * 0.5:
                continue
            kept.append(l)
            res.append([n, [[round(x), round(y)] for x, y in simplify(l, 4.0)]])
    return res


def oriented_box(ring):
    """Principal-axis bounding box of a footprint: yaw (deg, game convention), width, depth."""
    n = len(ring)
    mx = sum(p[0] for p in ring) / n
    my = sum(p[1] for p in ring) / n
    sxx = sum((p[0] - mx) ** 2 for p in ring)
    syy = sum((p[1] - my) ** 2 for p in ring)
    sxy = sum((p[0] - mx) * (p[1] - my) for p in ring)
    ang = 0.5 * math.atan2(2 * sxy, sxx - syy)
    ca, sa = math.cos(ang), math.sin(ang)
    us = [(p[0] - mx) * ca + (p[1] - my) * sa for p in ring]
    vs = [-(p[0] - mx) * sa + (p[1] - my) * ca for p in ring]
    return math.degrees(ang), max(us) - min(us), max(vs) - min(vs)


def height_of(t):
    try:
        return float(str(t.get("height", "")).replace("m", "").strip())
    except ValueError:
        return 0.0


def point_in(x, y, poly):
    c = False
    j = len(poly) - 1
    for i in range(len(poly)):
        xi, yi = poly[i]
        xj, yj = poly[j]
        if (yi > y) != (yj > y) and x < (xj - xi) * (y - yi) / ((yj - yi) or 1e-12) + xi:
            c = not c
        j = i
    return c


# ---------------------------------------------------------------------------
# readers -> features: dicts {type: "node"|"way"|"area", tags, pts (node: [p]; way: line; area: [rings])}
def read_overpass(path):
    data = json.load(open(path, encoding="utf-8"))
    for el in data.get("elements", []):
        tags = el.get("tags", {})
        if el["type"] == "node":
            yield {"type": "node", "tags": tags, "pts": [(el["lat"], el["lon"])]}
        elif el["type"] == "way" and "geometry" in el:
            line = [(g["lat"], g["lon"]) for g in el["geometry"]]
            closed = len(line) > 3 and line[0] == line[-1]
            is_area = closed and "highway" not in tags and "waterway" not in tags and "railway" not in tags
            yield {"type": "area" if is_area else "way", "tags": tags, "pts": [line] if is_area else line}
        elif el["type"] == "relation":
            outers = [[(g["lat"], g["lon"]) for g in m["geometry"]] for m in el.get("members", [])
                      if m.get("type") == "way" and m.get("role") in ("outer", "") and "geometry" in m]
            rings = join_rings(outers)
            if rings:
                yield {"type": "area", "tags": tags, "pts": rings}
            elif "center" in el:
                yield {"type": "node", "tags": tags, "pts": [(el["center"]["lat"], el["center"]["lon"])]}


def read_pbf(path):
    import osmium
    s, w, n, e = BBOX

    def ok(tags):
        return ("highway" in tags and tags["highway"] in ROAD_CLASSES) or ("railway" in tags) or ("waterway" in tags) \
            or ("landuse" in tags) or ("amenity" in tags and tags["amenity"] in AMENITY) or ("leisure" in tags) \
            or ("natural" in tags and tags["natural"] == "water") or ("boundary" in tags and tags["boundary"] == "administrative") \
            or ("place" in tags) or (tags.get("station") == "subway") \
            or ("building" in tags and ((CITY.get("towers") and height_of(tags) >= 45.0)
                                        or (CITY.get("apartments", not CITY.get("towers")) and tags["building"] == "apartments")))

    fp = osmium.FileProcessor(path).with_locations().with_areas()
    assembled = set()
    for o in fp:
        tags = dict(o.tags)
        if not ok(tags):
            continue
        if o.is_node():
            if s <= o.location.lat <= n and w <= o.location.lon <= e and ("amenity" in tags or tags.get("railway") == "station"
                                                                        or tags.get("station") == "subway" or "place" in tags):
                yield {"type": "node", "tags": tags, "pts": [(o.location.lat, o.location.lon)]}
        elif o.is_way():
            try:
                line = [(nd.location.lat, nd.location.lon) for nd in o.nodes]
            except Exception:
                continue
            if not any(s <= la <= n and w <= lo <= e for la, lo in line):
                continue
            if "highway" in tags or "railway" in tags or "waterway" in tags:
                yield {"type": "way", "tags": tags, "pts": line}
        elif o.is_area():
            if not o.from_way():
                assembled.add(o.orig_id())
            rings = []
            for outer in o.outer_rings():
                ring = [(nd.lat, nd.lon) for nd in outer]
                if any(s <= la <= n and w <= lo <= e for la, lo in ring):
                    rings.append(ring)
            if rings:
                yield {"type": "area", "tags": tags, "pts": rings}
    # big river relations with a member missing from the extract fail to assemble: join what is there and
    # close the gaps with straight lines
    yield from water_relations_pbf(path, assembled)


def water_relations_pbf(path, assembled):
    import osmium
    rels = {}

    class R(osmium.SimpleHandler):
        def relation(self, r):
            t = dict(r.tags)
            if t.get("natural") == "water" and r.id not in assembled:
                rels[r.id] = (t, [m.ref for m in r.members if m.type == "w" and m.role in ("outer", "")])

    R().apply_file(path)
    want = set(m for t, ms in rels.values() for m in ms)
    geo = {}

    class W(osmium.SimpleHandler):
        def way(self, wy):
            if wy.id in want:
                try:
                    geo[wy.id] = [(nd.location.lat, nd.location.lon) for nd in wy.nodes]
                except Exception:
                    pass

    W().apply_file(path, locations=True)
    for rid, (t, ms) in rels.items():
        parts = [geo[m] for m in ms if m in geo]
        if not parts:
            continue
        chains = join_rings(parts)
        rings = []
        for c in chains:
            if c[0] != c[-1]:
                c = c + [c[0]]
            if len(c) >= 4:
                rings.append(c)
        if rings:
            yield {"type": "area", "tags": t, "pts": rings}


def routes_pbf(path):
    """Subway / light-rail route relations with their stops in order: [[ref, name, [[x, y, stop name], ...]], ...]"""
    import osmium
    rels = []
    want = set()

    class R(osmium.SimpleHandler):
        def relation(self, r):
            t = r.tags
            if t.get("type") == "route" and t.get("route") in ("subway", "light_rail"):
                stops = [m.ref for m in r.members if m.type == "n" and m.role.startswith("stop")]
                if len(stops) >= 2:
                    rels.append((t.get("ref", ""), t.get("name:ko", t.get("name", "")), stops))
                    want.update(stops)

    R().apply_file(path)
    loc = {}

    class N(osmium.SimpleHandler):
        def node(self, n):
            if n.id in want:
                loc[n.id] = (n.location.lat, n.location.lon, n.tags.get("name:ko", n.tags.get("name", "")))

    N().apply_file(path)
    out = []
    seen = set()
    # the regular service only (no late-night / rush-hour variants)
    rels = [r for r in rels if not r[0].startswith("<") and "late night" not in r[1] and "rush" not in r[1]]
    for ref, name, stops in rels:
        pts = []
        for sid in stops:
            if sid in loc:
                la, lo, nm = loc[sid]
                x, y = local(la, lo)
                if inside((x, y)) and (not pts or math.hypot(pts[-1][0] - x, pts[-1][1] - y) > 60.0):
                    pts.append([round(x), round(y), nm])
        if len(pts) >= 2:
            out.append([ref, name, pts])
    # one direction of each route is enough: keep its longest variant
    best = {}
    for r in out:
        if r[0] not in best or len(r[2]) > len(best[r[0]][2]):
            best[r[0]] = r
    return sorted(best.values(), key=lambda r: r[0])


# ---------------------------------------------------------------------------
def main():
    city = sys.argv[1]
    setup(city)
    src = sys.argv[2]
    feats = read_pbf(src) if src.endswith(".pbf") else read_overpass(src)
    out = {"source": "© OpenStreetMap contributors (ODbL)", "roads": [], "rails": [], "stations": [], "landuse": [],
           "amenities": [], "dongs": [], "places": [], "city": [], "water": [], "towers": []}
    seen_am = set()
    seen_st = set()
    city_rank = 99
    bcfg = CITY["boundary"]
    dcfg = CITY["districts"]
    for f in feats:
        t = f["tags"]
        name = t.get("name:ko", t.get("name", ""))
        if f["type"] == "way":
            line = [local(la, lo) for la, lo in f["pts"]]
            if not any(inside(p) for p in line):
                continue
            hw = t.get("highway", "")
            if hw in ROAD_CLASSES:
                tol = 6.0 if hw in ("residential", "living_street", "unclassified") else 4.0
                pts = simplify(line, tol)
                kind = "bridge" if t.get("bridge") not in (None, "no") else ("tunnel" if t.get("tunnel") not in (None, "no") else "")
                out["roads"].append([hw, name, kind, [[round(x, 1), round(y, 1)] for x, y in pts]])
            elif t.get("railway") in ("rail", "subway", "light_rail") and t.get("service") not in ("yard", "siding", "spur") \
                    and t.get("tunnel") in (None, "no"):
                out["rails"].append([name, [[round(x, 1), round(y, 1)] for x, y in simplify(line, 5.0)]])
        elif f["type"] == "node":
            x, y = local(*f["pts"][0])
            if not inside((x, y)):
                continue
            if (t.get("railway") == "station" or t.get("station") == "subway") and name:
                kind = "subway" if (t.get("station") == "subway" or t.get("subway") == "yes") else "rail"
                if (name, round(x, -2), round(y, -2)) not in seen_st:
                    seen_st.add((name, round(x, -2), round(y, -2)))
                    out["stations"].append([round(x), round(y), name, kind, t.get("route_ref", "")])
            if t.get("place") in dcfg.get("kinds", ()) and name:
                out["places"].append([name, round(x), round(y), t["place"]])
            am = AMENITY.get(t.get("amenity", ""))
            if am and (am, round(x, -1), round(y, -1)) not in seen_am:
                seen_am.add((am, round(x, -1), round(y, -1)))
                out["amenities"].append([am, name, round(x), round(y)])
        else:
            rings = [[local(la, lo) for la, lo in r] for r in f["pts"]]
            ring = max(rings, key=lambda r: area_centroid(r)[0])
            a, cx, cy = area_centroid(ring)
            simp = [[round(x), round(y)] for x, y in simplify(ring, 8.0)]
            if t.get("boundary") == "administrative":
                lvl = t.get("admin_level", "")
                names = (name, t.get("name", ""), t.get("name:en", ""))
                if lvl in bcfg["levels"] and any(k in nm for k in bcfg["names"] for nm in names):
                    rank = bcfg["levels"].index(lvl)
                    if rank < city_rank or not out["city"]:
                        city_rank = rank
                        out["city"] = simp
                elif dcfg.get("source") == "admin" and lvl in dcfg["levels"] and any(inside(p, -600) for p in ring[::max(1, len(ring) // 40)]):
                    out["dongs"].append([name, simp])
                continue
            if CITY.get("towers") and "building" in t and height_of(t) >= 45.0 and inside((cx, cy)) \
                    and t.get("building") not in CITY.get("tower_exclude", ()):
                yaw, w, d = oriented_box(ring)
                out["towers"].append([round(cx), round(cy), round(height_of(t)), name, round(a), round(yaw, 1), round(w), round(d)])
            if t.get("natural") == "water" and a > 3000 and any(inside(p) for p in ring[::max(1, len(ring) // 200)]):
                # rivers run far beyond the map: keep the whole water area when any of it is on the map
                out["water"].append([name, round(a), round(cx), round(cy), [[round(x), round(y)] for x, y in simplify(ring, 3.0)]])
                continue
            if not inside((cx, cy)):
                continue
            am = AMENITY.get(t.get("amenity", ""))
            if am:
                if (am, round(cx, -1), round(cy, -1)) not in seen_am:
                    seen_am.add((am, round(cx, -1), round(cy, -1)))
                    out["amenities"].append([am, name, round(cx), round(cy)])
                continue
            lu = t.get("landuse", "")
            if lu in LANDUSE and a > 2000:
                out["landuse"].append([lu, name, round(a), round(cx), round(cy), simp])
            elif t.get("leisure") in ("park", "stadium", "golf_course") and a > 3000:
                out["landuse"].append([t["leisure"], name, round(a), round(cx), round(cy), simp])
            elif t.get("natural") == "water" and a > 3000:
                out["water"].append([name, round(a), round(cx), round(cy), [[round(x), round(y)] for x, y in simplify(ring, 3.0)]])
            elif t.get("building") == "apartments" and a > 150:
                out["landuse"].append(["apartments_bldg", name, round(a), round(cx), round(cy), []])
    # railways: the longest continuous 경부선 chain is the main line (trains run on it); other lines are kept
    # where they do not just run alongside a track already drawn
    out["rails"] = merge_rails(out["rails"])
    # apartment complexes: residential land named …아파트, or holding three or more apartment blocks
    blds = [(l[3], l[4]) for l in out["landuse"] if l[0] == "apartments_bldg"]
    out["landuse"] = [l for l in out["landuse"] if l[0] != "apartments_bldg"]
    for l in out["landuse"]:
        if l[0] != "residential" or len(l[5]) < 3:
            continue
        xs = [p[0] for p in l[5]]
        ys = [p[1] for p in l[5]]
        n = sum(1 for bx, by in blds if min(xs) <= bx <= max(xs) and min(ys) <= by <= max(ys) and point_in(bx, by, l[5]))
        if "아파트" in l[1] or n >= 3:
            l[0] = "apartments"
    if src.endswith(".pbf") and CITY.get("towers"):
        out["routes"] = routes_pbf(src)
    os.makedirs(os.path.join(ROOT, "godot/data/maps"), exist_ok=True)
    dst = os.path.join(ROOT, "godot/data/maps/%s_osm.json" % city)
    with open(dst, "w", encoding="utf-8") as fo:
        json.dump(out, fo, ensure_ascii=False, separators=(",", ":"))
    from collections import Counter
    print(dst, os.path.getsize(dst), "bytes")
    print("roads", Counter(r[0] for r in out["roads"]))
    print("landuse", Counter(l[0] for l in out["landuse"]))
    print("amenities", Counter(a[0] for a in out["amenities"]))
    print("rails", len(out["rails"]), "stations", [s[2] for s in out["stations"]])
    print("dongs", [d[0] for d in out["dongs"]], "places", len(out["places"]), "city", len(out["city"]),
          "towers", len(out["towers"]), "tallest", sorted(out["towers"], key=lambda t: -t[2])[:5])


if __name__ == "__main__":
    main()
