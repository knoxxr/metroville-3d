#!/usr/bin/env python3
"""Build the 의왕시 map terrain from real elevation data.

Source: Mapzen/Tilezen "terrarium" elevation tiles (AWS Open Data, mostly SRTM 1" over Korea),
zoom 13 (~15 m/px), mosaicked and resampled onto the game's 1025 x 1025 grid (16 m step) centred on
의왕시청 (37.3447 N, 126.9683 E): local x = east, y = north, world = (8192 + x, 8192 - y).

The game has one global water level, but 의왕's streams and lakes lie between 35 m and 75 m above sea
level. So heights are taken relative to the local stream level: the elevation of the nearest main
channel (flow accumulation >= 6 km^2), widely smoothed, is subtracted and the valley floors land just
above the water. Every local slope and the relief of each ridge above its valley is kept; only the slow
regional tilt of the valley floors (about 1 %) is removed. Streams are carved along the D8 flow paths (mapped
roads stay on dry embankments over them, bridges excepted) and
the two reservoirs along their mapped shorelines (OpenStreetMap, from godot/data/maps/uiwang_osm.json when
present; otherwise the flat water surface in the DEM).

Outputs
  godot/data/terrain_v3_uiwang.bin    float32 grid (row = world z / 16, column = world x / 16)
  godot/scripts/maps/uiwang_geo.gd    peaks (real summit elevation), stream polylines, lake outlines

Usage: python3 tools/geo/uiwang_terrain.py <tile cache dir>   (downloads missing tiles)
Needs numpy and Pillow.
"""
import collections, heapq, json, math, os, sys, urllib.request
import numpy as np
from PIL import Image, ImageDraw

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
LAT0, LON0 = 37.3447, 126.9683
N, STEP, C = 1025, 16.0, 8192.0
Z, TX0, TX1, TY0, TY1 = 13, 6983, 6987, 3176, 3180
TILE_URL = "https://s3.amazonaws.com/elevation-tiles-prod/terrarium/%d/%d/%d.png"

OFFSET = 21.0          # game height of the valley floors
BASE_KM2 = 6.0         # channels that define the stream level
CHANNEL_KM2 = 3.0      # channels carved as water (smaller gullies stay dry or run in culverts)
BED = 14.2             # stream / lake bed (water level is 16)

# Named features. Peaks are matched to the DEM's local maxima; summit heights come from the DEM.
PEAKS = [("광교산", 5872, 16), ("백운산", 4448, 800), ("바라산", 5568, 3840), ("청계산 국사봉", 6688, 6576),
         ("청계산 이수봉", 7120, 7648), ("모락산", 928, 2848), ("수리산", -4768, 3120), ("오봉산", 2912, -1776)]
# Reservoirs: name, window (x0, x1, y0, y1), water surface (m) in the DEM
LAKES = [("왕송호수", (-2150, -1550, -5000, -3650), 40.0), ("백운호수", (2750, 3350, 3450, 4300), 74.0)]
# Streams: name, seed (local x, y) whose flow path is followed downstream, stop when joining (name)
STREAMS = [("안양천", (320, 272), None), ("학의천", (3008, 4048), "안양천"), ("황구지천", (-1850, -3700), None)]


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
    mlat = 111132.92 - 559.82 * math.cos(2 * math.radians(LAT0)) + 1.175 * math.cos(4 * math.radians(LAT0))
    mlon = 111412.84 * math.cos(math.radians(LAT0)) - 93.5 * math.cos(3 * math.radians(LAT0))
    x = np.arange(N) * STEP - C
    y = C - np.arange(N) * STEP
    lon, lat = LON0 + x / mlon, LAT0 + y / mlat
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


def main():
    real = resample(fetch(sys.argv[1] if len(sys.argv) > 1 else "/tmp/terrarium"))
    filled, rec, acc = hydrology(real)
    km2 = acc * STEP * STEP / 1e6
    # stream level surface -> relative heights, soft floor so stray hollows do not flood
    sr, sc, _ = nearest(km2 >= BASE_KM2)
    base = box(box(filled[sr, sc], 24), 24)
    game = OFFSET + real - base
    low = game < OFFSET
    game[low] = OFFSET - 2.0 + 2.0 * np.exp((game[low] - OFFSET) / 2.0)
    # carve streams, wider downstream
    ch = km2 >= CHANNEL_KM2
    # a diagonal D8 step leaves two water cells touching only at a corner (the water breaks into pools):
    # carve the orthogonal cell in between as well
    rs_, cs_ = np.where(ch)
    rr, rc = np.divmod(rec[rs_ * N + cs_], N)
    diag = (rec[rs_ * N + cs_] >= 0) & (rr != rs_) & (rc != cs_)
    extra = np.zeros_like(ch)
    extra[rs_[diag], rc[diag]] = True
    ch = ch | extra
    half = np.where(ch, np.clip(3.0 + 7.0 * np.log10(np.maximum(km2 / CHANNEL_KM2, 1.0)), 3.0, 20.0), 0.0)
    sr, sc, dist = nearest(ch, 200.0)
    hw = np.where(sr >= 0, half[np.maximum(sr, 0), np.maximum(sc, 0)], 0.0)
    game = np.minimum(game, np.where(sr >= 0, BED + np.maximum(dist - hw, 0.0) * 0.32, 1e9))
    # reservoirs along their mapped (or DEM) shorelines, with gently shelving banks
    lake_out = []
    lake_mask = np.zeros((N, N), bool)
    osm = os.path.join(ROOT, "godot/data/maps/uiwang_osm.json")
    osm_water = json.load(open(osm, encoding="utf-8")).get("water", []) if os.path.exists(osm) else []
    for name, (x0, x1, y0, y1), surf in LAKES:
        m = np.zeros((N, N), bool)
        shore = [w[4] for w in osm_water if w[0] in (name, name.replace("호수", "호")) and len(w) > 4]
        if shore:
            # the mapped shoreline (OpenStreetMap), rasterised onto the grid
            img = Image.new("L", (N, N), 0)
            ImageDraw.Draw(img).polygon([((C + x) / STEP, (C - y) / STEP) for x, y in max(shore, key=len)], fill=1)
            m = np.asarray(img).astype(bool)
        else:
            r0, c0 = cell(x0, y1)
            r1, c1 = cell(x1, y0)
            m[r0:r1 + 1, c0:c1 + 1] = real[r0:r1 + 1, c0:c1 + 1] <= surf
        lake_mask |= m
        rs, cs = np.where(m)
        lake_out.append((name, float(cs.mean() * STEP - C), float(C - rs.mean() * STEP), int(m.sum() * STEP * STEP)))
    # the other mapped reservoirs on the map (광교저수지, 일월저수지, 축만제, 반월호수 …)
    for w in osm_water:
        nm = w[0]
        if len(w) > 4 and w[1] > 40000 and nm not in [l[0] for l in LAKES] + ["왕송호"] \
                and any(nm.endswith(k) for k in ("저수지", "호수", "호", "거", "제", "지")):
            img = Image.new("L", (N, N), 0)
            ImageDraw.Draw(img).polygon([((C + x) / STEP, (C - y) / STEP) for x, y in w[4]], fill=1)
            lake_mask |= np.asarray(img).astype(bool)
    _, _, ld = nearest(lake_mask, 220.0)
    game = np.minimum(game, np.where(ld < 1e8, BED - 1.5 + np.maximum(ld - 8.0, 0.0) * 0.12 + np.maximum(ld - 60.0, 0.0) * 0.25, 1e9))
    # roads along the water run on embankments: keep the ground under every mapped road (bridges excepted) dry
    if os.path.exists(osm):
        img = Image.new("L", (N, N), 0)
        dr = ImageDraw.Draw(img)
        for r in json.load(open(osm, encoding="utf-8")).get("roads", []):
            if r[2] in ("bridge", "tunnel"):
                continue
            dr.line([((C + x) / STEP, (C - y) / STEP) for x, y in r[3]], fill=1, width=3)
        road = np.asarray(img).astype(bool)
        game = np.where(road, np.maximum(game, OFFSET - 2.5), game)
    game = game.astype(np.float32)
    game.tofile(os.path.join(ROOT, "godot/data/terrain_v3_uiwang.bin"))

    # named streams: follow the D8 receivers from the seed
    paths = {}
    out_streams = []
    for name, (sx, sy), stop in STREAMS:
        r, c = cell(sx, sy)
        i = r * N + c
        # snap to the strongest channel cell nearby
        best = i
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
    peaks = []
    for name, x, y in PEAKS:
        r, c = cell(x, y)
        w = real[r - 6:r + 7, c - 6:c + 7]
        k = np.unravel_index(np.argmax(w), w.shape)
        peaks.append((name, (c - 6 + k[1]) * STEP - C, C - (r - 6 + k[0]) * STEP, float(w.max())))

    with open(os.path.join(ROOT, "godot/scripts/maps/uiwang_geo.gd"), "w", encoding="utf-8") as f:
        f.write("class_name UiwangGeo\nextends RefCounted\n\n")
        f.write("# GENERATED by tools/geo/uiwang_terrain.py from real elevation data (SRTM via terrarium tiles).\n")
        f.write("# Local metres from 의왕시청: x = east, y = north.\n\n")
        f.write("# Summits: [x, y, elevation above sea level (m), name]\nconst PEAKS := [\n")
        for n_, x, y, h in peaks:
            f.write('\t[%.0f, %.0f, %.0f, "%s"],\n' % (x, y, h, n_))
        f.write("]\n\n# Reservoirs: [x, y, area (m2), name]\nconst LAKES := [\n")
        for n_, x, y, a in lake_out:
            f.write('\t[%.0f, %.0f, %d, "%s"],\n' % (x, y, a, n_))
        f.write("]\n\n# Main streams (downstream polylines): [name, [[x, y], ...]]\nconst STREAMS := [\n")
        for n_, pts in out_streams:
            f.write('\t["%s", [%s]],\n' % (n_, ", ".join("[%.0f, %.0f]" % p for p in pts)))
        f.write("]\n")
    print("game h %.1f..%.1f" % (game.min(), game.max()), "lakes", lake_out)
    for n_, pts in out_streams:
        print(n_, len(pts), "pts", pts[0], "->", pts[-1])


if __name__ == "__main__":
    main()
