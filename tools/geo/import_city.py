#!/usr/bin/env python3
"""One-click real-world city importer & public-data calibration pipeline for Metroville 3D.

Imports real elevation (DEM) + OpenStreetMap road/building/district/transit geometry for ANY
real city (16.4 km x 16.4 km centred on --lat/--lon) and optionally attaches a public-data
calibration file (CSV or JSON) for population, housing price, FAR cap, and district ordinances.

Example:
  python3 tools/geo/import_city.py \
      --id pangyo --name "판교 · 분당" \
      --lat 37.3947 --lon 127.1112 --terrain inland \
      --boundary "성남" --admin-level 8 \
      --calibration pangyo_stats.csv
"""

from __future__ import annotations

import argparse
import csv
import json
import os
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
MAPS_DIR = ROOT / "godot" / "data" / "maps"
CUSTOM_REGISTRY = MAPS_DIR / "custom_cities.json"

sys.path.insert(0, str(Path(__file__).resolve().parent))
import cities  # noqa: E402


def parse_calibration(path: Path) -> dict:
    """Load public-data calibration from JSON or CSV into SimLab.apply_calibration schema."""
    text = path.read_text(encoding="utf-8")
    if path.suffix.lower() == ".json":
        data = json.loads(text)
        if not isinstance(data, dict):
            raise ValueError("Calibration JSON must be an object")
        return data

    # CSV format: district,price_mult,far_cap,height_cap,congestion_toll,public_housing,redev_age
    rows = []
    reader = csv.DictReader(text.splitlines())
    for r in reader:
        name = (r.get("district") or r.get("name") or "").strip()
        if not name:
            continue
        item = {"name": name}
        for key in ("price_mult", "far_cap", "height_cap", "congestion_toll", "public_housing", "redev_age"):
            raw = (r.get(key) or "").strip()
            if raw:
                item[key] = float(raw)
        rows.append(item)
    return {"districts": rows}


def register_custom_city(entry: dict) -> None:
    MAPS_DIR.mkdir(parents=True, exist_ok=True)
    reg = {}
    if CUSTOM_REGISTRY.exists():
        try:
            reg = json.loads(CUSTOM_REGISTRY.read_text(encoding="utf-8"))
        except Exception:
            reg = {}
    reg[entry["id"]] = entry
    CUSTOM_REGISTRY.write_text(json.dumps(reg, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


def build_city_spec(args: argparse.Namespace) -> dict:
    return {
        "name": args.name,
        "origin": (float(args.lat), float(args.lon)),
        "terrain": args.terrain,
        "peaks": [],
        "lakes": [],
        "streams": [],
        "labels": [],
        "carve_osm_water": args.terrain == "inland",
        "channel_km2": 1e9 if args.terrain == "inland" else 2.5,
        "dem_smooth": 1,
        "boundary": {
            "levels": tuple(args.boundary_levels.split(",")),
            "names": (args.boundary,) if args.boundary else (args.name,),
        },
        "districts": {"source": "admin", "levels": (str(args.admin_level),)},
        "rails": {"main": None},
        "towers": True,
        "apartments": True,
    }


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description="Import any real-world city (DEM + OSM + Calibration) into Metroville 3D")
    ap.add_argument("--id", required=True, help="ASCII slug identifier (e.g. pangyo, sejong, busan)")
    ap.add_argument("--name", required=True, help="Display name (e.g. '판교 · 분당')")
    ap.add_argument("--lat", required=True, type=float, help="Center latitude (WGS84)")
    ap.add_argument("--lon", required=True, type=float, help="Center longitude (WGS84)")
    ap.add_argument("--terrain", choices=["inland", "coastal"], default="inland", help="Terrain hydrology mode")
    ap.add_argument("--boundary", default="", help="OSM admin boundary name substring (defaults to --name)")
    ap.add_argument("--boundary-levels", default="6,5,4", help="Comma-separated OSM admin_level list for city boundary")
    ap.add_argument("--admin-level", default="8", help="OSM admin_level for districts (8=행정동, 6=자치구)")
    ap.add_argument("--calibration", default="", help="Optional CSV or JSON public-data calibration file")
    ap.add_argument("--dry-run", action="store_true", help="Print generated spec and validate calibration without network fetch")
    args = ap.parse_args(argv)

    slug = re.sub(r"[^a-z0-9_]+", "_", args.id.lower()).strip("_")
    if not slug:
        print("ERROR: --id must contain ASCII letters or digits", file=sys.stderr)
        return 1

    spec = build_city_spec(args)
    calib = None
    if args.calibration:
        calib_path = Path(args.calibration)
        if not calib_path.exists():
            print(f"ERROR: calibration file not found: {calib_path}", file=sys.stderr)
            return 1
        calib = parse_calibration(calib_path)

    if args.dry_run:
        print(json.dumps({"id": slug, "spec": spec, "calibration": calib}, ensure_ascii=False, indent=2))
        return 0

    # Dynamically inject into cities.CITIES and invoke the existing OSM + DEM extractors
    cities.CITIES[slug] = spec
    import real_osm  # noqa: E402
    import real_terrain  # noqa: E402

    print(f"[1/3] Fetching OpenStreetMap urban structure for {args.name} ({slug})...")
    old_argv = sys.argv
    try:
        sys.argv = ["real_osm.py", slug]
        real_osm.main()
        print(f"[2/3] Fetching elevation DEM terrain for {args.name} ({slug})...")
        sys.argv = ["real_terrain.py", slug]
        real_terrain.main()
    finally:
        sys.argv = old_argv

    if calib is not None:
        out_cal = MAPS_DIR / f"{slug}_calibration.json"
        out_cal.write_text(json.dumps(calib, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        print(f"[3/3] Saved calibration data -> {out_cal}")

    register_custom_city({
        "id": slug,
        "name": args.name,
        "menu": f"{args.name} (실제 도시 · 커스텀 임포트)",
        "tip": f"{args.name} — 위도 {args.lat:.4f}, 경도 {args.lon:.4f} 실측 지형·OSM 기반 도시 시뮬레이션",
        "view": [0, 0, 200, 46, 5600],
        "grade_separated": [],
    })
    print(f"Done! '{args.name}' ({slug}) registered in {CUSTOM_REGISTRY}")
    print("Next: launch Metroville 3D and select the city from the menu (or run tools/bake_real_cities.gd).")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
