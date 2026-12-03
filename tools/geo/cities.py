"""Real-city map definitions shared by real_terrain.py and real_osm.py.

Every city is a 16.4 km x 16.4 km square centred on `origin` (lat, lon); local coordinates are metres east (x)
and north (y) of it, the game world is (8192 + x, 8192 - y).

terrain mode
  "inland"   valleys, streams and reservoirs above sea level: heights are taken relative to the local stream
             level so every stream and lake sits at the game's single water level (16 m)
  "coastal"  a city on the sea: true elevation above sea level, water wherever the ground (incl. bathymetry)
             lies below the tide line
"""

CITIES = {
    "uiwang": {
        "name": "의왕시",
        "origin": (37.3447, 126.9683),            # 의왕시청
        "terrain": "inland",
        # summits matched to the DEM's local maxima (their heights come from the data)
        "peaks": [("광교산", 5872, 16), ("백운산", 4448, 800), ("바라산", 5568, 3840), ("청계산 국사봉", 6688, 6576),
                  ("청계산 이수봉", 7120, 7648), ("모락산", 928, 2848), ("수리산", -4768, 3120), ("오봉산", 2912, -1776)],
        # reservoirs: name, OSM names, DEM fallback window (x0, x1, y0, y1) and water surface (m)
        "lakes": [("왕송호수", ("왕송호수", "왕송호"), (-2150, -1550, -5000, -3650), 40.0),
                  ("백운호수", ("백운호수",), (2750, 3350, 3450, 4300), 74.0)],
        # streams followed downstream from a seed, stopping where they join another
        "streams": [("안양천", (320, 272), None), ("학의천", (3008, 4048), "안양천"), ("황구지천", (-1850, -3700), None)],
        "labels": [],
        # the city's own land: the admin boundary whose name contains one of these (admin_level 6)
        "boundary": {"levels": ("6",), "names": ("의왕",)},
        # districts: administrative units inside the city (admin_level 8 = 행정동)
        "districts": {"source": "admin", "levels": ("8",)},
        # surface railways: the main line (trains run on it) and the other lines drawn
        "rails": {"main": "경부선", "main_label": "경부선 · 1호선", "others": ["남부화물기지선", "안산선", "과천선", "경부고속선", "경부선"]},
    },
    "newyork": {
        "name": "뉴욕 맨해튼",
        "origin": (40.7700, -73.9750),            # Central Park South / 59th St
        "terrain": "coastal",
        "peaks": [],
        "lakes": [],
        "streams": [],
        # map labels (lat, lon, name)
        "labels": [(40.7835, -73.9975, "허드슨강"), (40.7450, -73.9650, "이스트강"), (40.8180, -73.9320, "할렘강"),
                   (40.7000, -74.0300, "뉴욕항"), (40.7620, -73.9500, "루스벨트 아일랜드"), (40.7900, -74.0150, "뉴저지"),
                   (40.7050, -73.9400, "브루클린"), (40.7450, -73.9200, "퀸스"), (40.8250, -73.9050, "브롱크스")],
        "boundary": {"levels": ("5", "6", "7"), "names": ("Manhattan", "New York County")},
        "districts": {"source": "places", "kinds": ("suburb", "neighbourhood", "quarter")},
        "rails": {"main": None},
        # tall buildings with their mapped heights become towers
        "towers": True,
    },
    "seoul": {
        "name": "서울",
        "origin": (37.5400, 127.0000),            # 한강 · 한남대교 북단 부근 (남산 남쪽)
        "terrain": "inland",
        # summits given as (name, lat, lon); heights come from the DEM
        "peaks_ll": [("남산", 37.5512, 126.9882), ("인왕산", 37.5784, 126.9576), ("북악산", 37.5930, 126.9727),
                     ("안산", 37.5776, 126.9433), ("우면산", 37.4740, 127.0130), ("응봉산", 37.5470, 127.0300)],
        "peaks": [],
        "lakes": [],
        "streams": [],
        # the river and its tributaries come from the mapped water areas (most small streams are covered over)
        "carve_osm_water": True,
        "channel_km2": 1e9,
        "dem_smooth": 1,
        "labels": [(37.5185, 126.9930, "한강"), (37.5330, 127.0730, "한강"), (37.5290, 126.9220, "여의도"),
                   (37.5690, 126.9920, "청계천"), (37.5560, 127.0420, "중랑천"), (37.5050, 127.0680, "탄천"),
                   (37.4800, 127.0500, "양재천")],
        "boundary": {"levels": ("4",), "names": ("서울",)},
        # districts: the 자치구 (admin_level 6)
        "districts": {"source": "admin", "levels": ("6",)},
        "rails": {"main": None},
        # offices, hotels and landmarks (63빌딩, 롯데월드타워 …) at their mapped heights; apartment blocks become complexes
        "towers": True,
        "tower_exclude": ("apartments", "residential", "house", "dormitory", "terrace"),
        "apartments": True,
    },
}
