#!/usr/bin/env python3
"""Build a real-city map's terrain from real elevation data (see cities.py for the cities).

Source: Mapzen/Tilezen "terrarium" elevation tiles (AWS Open Data: SRTM, USGS 3DEP, bathymetry …), zoom 13
(~15 m/px), mosaicked and resampled onto the game's 1025 x 1025 grid (16 m step) around the city's origin:
local x = east, y = north, world = (8192 + x, 8192 - y).

"inland" cities (의왕): the game has one global water level, but streams and lakes lie tens of metres above the
sea. Heights are taken relative to the local stream level: the elevation of the nearest main channel (flow
accumulation >= 6 km^2), widely smoothed, is subtracted and the valley floors land just above the water. Every
local slope and the relief of each ridge above its valley is kept; only the slow regional tilt of the valley
floors (about 1 %) is removed. Streams are carved along the D8 flow paths (mapped roads stay on dry embankments
over them, bridges excepted) and the reservoirs along their mapped shorelines (OpenStreetMap, from
godot/data/maps/<city>_osm.json when present; otherwise the flat water surface in the DEM).

"coastal" cities (뉴욕): true elevation above the sea; water wherever the ground or the sea bed lies below the
tide line, plus the mapped lakes and ponds.

Outputs
  godot/data/terrain_v3_<city>.bin    float32 grid (row = world z / 16, column = world x / 16)
  godot/data/maps/<city>_geo.json     peaks (real summit elevation), stream polylines, lakes, labels

Usage: python3 tools/geo/real_terrain.py <city> <tile cache dir>   (downloads missing tiles)
Needs numpy and Pillow.
"""
import collections, heapq, json, math, os, sys, urllib.request
import numpy as np
from PIL import Image, ImageDraw

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from cities import CITIES

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
N, STEP, C = 1025, 16.0, 8192.0
Z = 13
LAT0 = LON0 = 0.0
TX0 = TX1 = TY0 = TY1 = 0
TILE_URL = "https://s3.amazonaws.com/elevation-tiles-prod/terrarium/%d/%d/%d.png"

OFFSET = 21.0          # game height of the valley floors
BASE_KM2 = 6.0         # channels that define the stream level
CHANNEL_KM2 = 3.0      # channels carved as water (smaller gullies stay dry or run in culverts)
BED = 14.2             # stream / lake bed (water level is 16)

SEA = 17.0             # coastal maps: game height of the tide line
CITY = {}


def setup(city):
    """Origin and the zoom-13 tile range that covers the map."""
    global LAT0, LON0, TX0, TX1, TY0, TY1, CITY
    CITY = CITIES[city]
    LAT0, LON0 = CITY["origin"]
    d = C + 120.0
    s_, n_ = LAT0 - d / mlat(), LAT0 + d / mlat()
    w_, e_ = LON0 - d / mlon(), LON0 + d / mlon()
    k = 2 ** Z
    tx = lambda lon: int(math.floor((lon + 180) / 360 * k))
    ty = lambda lat: int(math.floor((1 - math.asinh(math.tan(math.radians(lat))) / math.pi) / 2 * k))
    TX0, TX1, TY0, TY1 = tx(w_), tx(e_), ty(n_), ty(s_)


def mlat():
    return 111132.92 - 559.82 * math.cos(2 * math.radians(LAT0)) + 1.175 * math.cos(4 * math.radians(LAT0))


def mlon():
    return 111412.84 * math.cos(math.radians(LAT0)) - 93.5 * math.cos(3 * math.radians(LAT0))


def local(lat, lon):
    return ((lon - LON0) * mlon(), (lat - LAT0) * mlat())


def fetch(cache):
    os.makedirs(cache, exist_ok=True)
    W, H = (TX1 - TX0 + 1) * 256, (TY1 - TY0 + 1) * 256
    mos = np.zeros((H, W))
    for tx in range(TX0, TX1 + 1):
        for ty in range(TY0, TY1 + 1):
            p = os.path.join(cache, "t_%d_%d_%d.png" % (Z, tx, ty))
            if not os.path.exists(p):
                urllib.request.urlretrieve(TILE_URL % (Z, tx, ty), p)
            a = np.asarray(Image.open(p).convert("RGB")).astype(np.float64)
            mos[(ty - TY0) * 256:(ty - TY0 + 1) * 256, (tx - TX0) * 256:(tx - TX0 + 1) * 256] = a[:, :, 0] * 256 + a[:, :, 1] + a[:, :, 2] / 256 - 32768
    return mos


def resample(mos):
    H, W = mos.shape
    x = np.arange(N) * STEP - C
    y = C - np.arange(N) * STEP
    lon, lat = LON0 + x / mlon(), LAT0 + y / mlat()
    n = 2 ** Z
    px = ((lon + 180) / 360 * n - TX0) * 256 - 0.5
    py = ((1 - np.arcsinh(np.tan(np.radians(lat))) / math.pi) / 2 * n - TY0) * 256 - 0.5
    PX, PY = np.meshgrid(px, py)
    x0, y0 = np.floor(PX).astype(int), np.floor(PY).astype(int)
    fx, fy = PX - x0, PY - y0
    x0, y0 = np.clip(x0, 0, W - 2), np.clip(y0, 0, H - 2)
    return (mos[y0, x0] * (1 - fx) * (1 - fy) + mos[y0, x0 + 1] * fx * (1 - fy)
            + mos[y0 + 1, x0] * (1 - fx) * fy + mos[y0 + 1, x0 + 1] * fx * fy)


def hydrology(g):
    """Priority-flood depression filling, D8 receivers and flow accumulation (cells)."""
    filled = np.full(N * N, np.inf)
    seen = np.zeros(N * N, bool)
    flat = g.ravel()
    pq = []
    for r in range(N):
        for c in range(N):
            if r in (0, N - 1) or c in (0, N - 1):
                heapq.heappush(pq, (flat[r * N + c], r, c))
                seen[r * N + c] = True
    D = [(-1, -1), (-1, 0), (-1, 1), (0, -1), (0, 1), (1, -1), (1, 0), (1, 1)]
    while pq:
        h, r, c = heapq.heappop(pq)
        filled[r * N + c] = h
        for dr, dc in D:
            a, b = r + dr, c + dc
            if 0 <= a < N and 0 <= b < N and not seen[a * N + b]:
                seen[a * N + b] = True
                heapq.heappush(pq, (max(flat[a * N + b], h + 1e-3), a, b))
    filled = filled.reshape(N, N)
    pad = np.pad(filled, 1, constant_values=1e9)
    rec = np.full((N, N), -1, np.int64)
    best = np.zeros((N, N))
    R, Cc = np.arange(N)[:, None], np.arange(N)[None, :]
    for dr, dc in D:
        s = (filled - pad[1 + dr:1 + dr + N, 1 + dc:1 + dc + N]) / (1.4142 if dr and dc else 1.0)
        m = s > best
        best[m] = s[m]
        rec[m] = (np.clip(R + dr, 0, N - 1) * N + np.clip(Cc + dc, 0, N - 1))[m]
    acc = np.ones(N * N)
    recf = rec.ravel()
    for i in np.argsort(-filled.ravel(), kind="stable"):
        j = recf[i]
        if j >= 0:
            acc[j] += acc[i]
    return filled, recf, acc.reshape(N, N)


def box(a, r):
    for ax in (0, 1):
        p = np.pad(a, [(r, r) if i == ax else (0, 0) for i in (0, 1)], mode="edge")
        cs = np.cumsum(p, axis=ax)
        cs = np.concatenate([np.zeros_like(np.take(cs, [0], axis=ax)), cs], axis=ax)
        a = (np.take(cs, np.arange(2 * r + 1, 2 * r + 1 + N), axis=ax) - np.take(cs, np.arange(N), axis=ax)) / (2 * r + 1)
    return a


def nearest(mask, limit=None):
    """Multi-source BFS: for every cell the (row, col) of a nearby mask cell and the distance to it (m)."""
    rs, cs = np.where(mask)
    sr = np.full((N, N), -1)
    sc = np.full((N, N), -1)
    dist = np.full((N, N), 1e9)
    sr[rs, cs], sc[rs, cs], dist[rs, cs] = rs, cs, 0.0
    q = collections.deque(zip(rs.tolist(), cs.tolist()))
    nb = ((1, 0), (-1, 0), (0, 1), (0, -1), (1, 1), (1, -1), (-1, 1), (-1, -1))
    while q:
        r, c = q.popleft()
        a0, b0 = sr[r, c], sc[r, c]
        for dr, dc in nb:
            a, b = r + dr, c + dc
            if 0 <= a < N and 0 <= b < N:
                d = STEP * math.hypot(a - a0, b - b0)
                if d < dist[a, b] and (limit is None or d < limit):
                    dist[a, b], sr[a, b], sc[a, b] = d, a0, b0
                    q.append((a, b))
    return sr, sc, dist


def cell(x, y):
    return int(round((C - y) / STEP)), int(round((C + x) / STEP))


def loc(i):
    r, c = divmod(int(i), N)
    return (c * STEP - C, C - r * STEP)


def simplify(pts, tol):
    if len(pts) < 3:
        return pts
    a, b = np.array(pts[0], float), np.array(pts[-1], float)
    ab = b - a
    L = np.hypot(*ab) or 1.0
    d = [abs(ab[0] * (p[1] - a[1]) - ab[1] * (p[0] - a[0])) / L for p in pts[1:-1]]
    k = int(np.argmax(d)) + 1
    if d[k - 1] <= tol:
        return [pts[0], pts[-1]]
    return simplify(pts[:k + 1], tol)[:-1] + simplify(pts[k:], tol)


def polygon_mask(pts):
    img = Image.new("L", (N, N), 0)
    ImageDraw.Draw(img).polygon([((C + x) / STEP, (C - y) / STEP) for x, y in pts], fill=1)
    return np.asarray(img).astype(bool)


def lake_names_ok(nm):
    return any(nm.endswith(k) for k in ("저수지", "호수", "호", "거", "제", "지")) or \
        any(k in nm for k in ("Reservoir", "Lake", "Pond", "Pool", "Harlem Meer"))


def inland(real, osm_water):
    filled, rec, acc = hydrology(real)
    km2 = acc * STEP * STEP / 1e6
    # stream level surface -> relative heights, soft floor so stray hollows do not flood
    sr, sc, _ = nearest(km2 >= BASE_KM2)
    base = box(box(filled[sr, sc], 24), 24)
    game = OFFSET + real - base
    low = game < OFFSET
    game[low] = OFFSET - 2.0 + 2.0 * np.exp((game[low] - OFFSET) / 2.0)
    # carve streams, wider downstream
    ch_km2 = float(CITY.get("channel_km2", CHANNEL_KM2))
    ch = km2 >= ch_km2
    # a diagonal D8 step leaves two water cells touching only at a corner (the water breaks into pools):
    # carve the orthogonal cell in between as well
    rs_, cs_ = np.where(ch)
    rr, rc = np.divmod(rec[rs_ * N + cs_], N)
    diag = (rec[rs_ * N + cs_] >= 0) & (rr != rs_) & (rc != cs_)
    extra = np.zeros_like(ch)
    extra[rs_[diag], rc[diag]] = True
    ch = ch | extra
    if ch.any():
        half = np.where(ch, np.clip(3.0 + 7.0 * np.log10(np.maximum(km2 / ch_km2, 1.0)), 3.0, 20.0), 0.0)
        sr, sc, dist = nearest(ch, 200.0)
        hw = np.where(sr >= 0, half[np.maximum(sr, 0), np.maximum(sc, 0)], 0.0)
        game = np.minimum(game, np.where(sr >= 0, BED + np.maximum(dist - hw, 0.0) * 0.32, 1e9))
    # reservoirs along their mapped (or DEM) shorelines, with gently shelving banks
    lake_out = []
    lake_mask = np.zeros((N, N), bool)
    used = set()
    for name, osm_names, (x0, x1, y0, y1), surf in CITY["lakes"]:
        shore = [w[4] for w in osm_water if w[0] in osm_names and len(w) > 4]
        used.update(osm_names)
        if shore:
            m = polygon_mask(max(shore, key=len))
        else:
            m = np.zeros((N, N), bool)
            r0, c0 = cell(x0, y1)
            r1, c1 = cell(x1, y0)
            m[r0:r1 + 1, c0:c1 + 1] = real[r0:r1 + 1, c0:c1 + 1] <= surf
        lake_mask |= m
        rs, cs = np.where(m)
        lake_out.append((name, float(cs.mean() * STEP - C), float(C - rs.mean() * STEP), int(m.sum() * STEP * STEP)))
    # the other mapped reservoirs on the map (광교저수지, 일월저수지, 축만제, 반월호수 …)
    carve_all = bool(CITY.get("carve_osm_water", False))
    for w in osm_water:
        if len(w) > 4 and ((carve_all and w[1] > 3000) or (w[1] > 40000 and w[0] not in used and lake_names_ok(w[0]))):
            lake_mask |= polygon_mask(w[4])
    _, _, ld = nearest(lake_mask, 220.0)
    game = np.minimum(game, np.where(ld < 1e8, BED - 1.5 + np.maximum(ld - 8.0, 0.0) * 0.12 + np.maximum(ld - 60.0, 0.0) * 0.25, 1e9))
    # named streams: follow the D8 receivers from the seed
    paths = {}
    out_streams = []
    for name, (sx, sy), stop in CITY["streams"]:
        r, c = cell(sx, sy)
        best = r * N + c
        for dr in range(-6, 7):
            for dc in range(-6, 7):
                j = (r + dr) * N + (c + dc)
                if acc.ravel()[j] > acc.ravel()[best]:
                    best = j
        i = best
        pts, seen = [], set()
        stop_set = paths.get(stop, set())
        while i >= 0 and i not in seen:
            seen.add(i)
            pts.append(loc(i))
            if i in stop_set:
                break
            i = rec[i]
        paths[name] = seen
        out_streams.append((name, simplify(pts, 24.0)))
    return game, lake_out, out_streams, OFFSET - 2.5


def coastal(real, osm_water):
    # land keeps its true height above the tide line; the sea bed shelves down from the shore
    game = SEA + np.maximum(real, 0.0)
    sea = real < 0.4
    game = np.where(sea, BED - np.clip(-real * 0.35, 0.0, 9.0), game)
    lake_out = []
    for w in osm_water:
        # mapped rivers, bays and ponds (the DEM often has river surfaces a little above the tide line)
        if len(w) > 4 and w[1] > 3000:
            m = polygon_mask(w[4])
            game = np.where(m, np.minimum(game, BED - 1.0), game)
            sea = sea | m
            if lake_names_ok(w[0]) and w[1] > 8000:
                lake_out.append((w[0], float(w[2]), float(w[3]), int(w[1])))
    # soften the shoreline step (one cell of beach / quay slope)
    near = box(sea.astype(float), 1) > 0.0
    game = np.where(near & ~sea, np.minimum(game, SEA + 1.0 + np.maximum(real, 0.0) * 0.5), game)
    return game, lake_out, [], SEA


def main():
    city = sys.argv[1]
    setup(city)
    real = resample(fetch(sys.argv[2] if len(sys.argv) > 2 else "/tmp/terrarium_" + city))
    if CITY.get("dem_smooth"):
        # dense cities: the radar DEM also sees rooftops; a light blur keeps the landform, not the buildings
        real = box(real, int(CITY["dem_smooth"]))
    osm = os.path.join(ROOT, "godot/data/maps/%s_osm.json" % city)
    osm_data = json.load(open(osm, encoding="utf-8")) if os.path.exists(osm) else {}
    osm_water = osm_data.get("water", [])
    if CITY["terrain"] == "coastal":
        game, lake_out, out_streams, dry = coastal(real, osm_water)
    else:
        game, lake_out, out_streams, dry = inland(real, osm_water)
    # roads along the water run on embankments: keep the ground under every mapped road (bridges excepted) dry
    if osm_data:
        img = Image.new("L", (N, N), 0)
        dr = ImageDraw.Draw(img)
        for r in osm_data.get("roads", []):
            if r[2] in ("bridge", "tunnel"):
                continue
            dr.line([((C + x) / STEP, (C - y) / STEP) for x, y in r[3]], fill=1, width=3)
        road = np.asarray(img).astype(bool)
        game = np.where(road, np.maximum(game, dry), game)
    game = game.astype(np.float32)
    game.tofile(os.path.join(ROOT, "godot/data/terrain_v3_%s.bin" % city))

    peaks = []
    for name, la, lo in CITY.get("peaks_ll", []):
        x, y = local(la, lo)
        CITY["peaks"].append((name, x, y))
    for name, x, y in CITY["peaks"]:
        r, c = cell(x, y)
        w = real[r - 6:r + 7, c - 6:c + 7]
        k = np.unravel_index(np.argmax(w), w.shape)
        peaks.append([round((c - 6 + k[1]) * STEP - C), round(C - (r - 6 + k[0]) * STEP), round(float(w.max())), name])
    labels = []
    for la, lo, name in CITY["labels"]:
        x, y = local(la, lo)
        labels.append([round(x), round(y), name])
    geo = {"source": "elevation: Mapzen/AWS Terrain Tiles; water and roads: © OpenStreetMap contributors (ODbL)",
           "peaks": peaks,
           "lakes": [[round(x), round(y), a, n_] for n_, x, y, a in lake_out],
           "streams": [[n_, [[round(p[0]), round(p[1])] for p in pts]] for n_, pts in out_streams],
           "labels": labels}
    os.makedirs(os.path.join(ROOT, "godot/data/maps"), exist_ok=True)
    with open(os.path.join(ROOT, "godot/data/maps/%s_geo.json" % city), "w", encoding="utf-8") as f:
        json.dump(geo, f, ensure_ascii=False, indent=1)
    print(city, "game h %.1f..%.1f" % (game.min(), game.max()), "water %.1f%%" % (100.0 * np.mean(game < 16.0)),
          "lakes", [(l[0], l[3]) for l in lake_out][:8])
    for n_, pts in out_streams:
        print(n_, len(pts), "pts", pts[0], "->", pts[-1])


if __name__ == "__main__":
    main()
