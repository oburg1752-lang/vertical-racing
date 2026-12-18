#!/usr/bin/env python3
"""Detailed OpenStreetMap extract around A.A. Davletmurzaeva Street, Mayrtup.\n\nOSM roads/land data is supplemented by Overture building footprints in the workflow.\n"""
# Includes building ways, addressable features, and outer footprints of mapped relations.
import json, sys, time, urllib.parse, urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "assets" / "maps"
# Focus area: 1 km radius around the user-confirmed point on A.A. Davletmurzaeva Street.
# A rectangular Overpass bbox is used; the game origin is the exact center point.
import math
CENTER_LAT = 43.194565
CENTER_LON = 46.139272
RADIUS_M = 1000.0
LAT_DELTA = RADIUS_M / 110540.0
LON_DELTA = RADIUS_M / (111320.0 * math.cos(math.radians(CENTER_LAT)))
BBOX = (CENTER_LAT-LAT_DELTA, CENTER_LON-LON_DELTA, CENTER_LAT+LAT_DELTA, CENTER_LON+LON_DELTA)  # south, west, north, east
SERVERS = [
    "https://overpass-api.de/api/interpreter",
    "https://overpass.kumi.systems/api/interpreter",
    "https://overpass.private.coffee/api/interpreter",
]

def get_data(server, query):
    body = urllib.parse.urlencode({"data": query}).encode()
    req = urllib.request.Request(server, data=body, method="POST", headers={
        "User-Agent": "OBURG1752-Mayrtup-MapBuilder/1.3 (OpenStreetMap data download)",
        "Content-Type": "application/x-www-form-urlencoded",
        "Accept": "application/json"})
    with urllib.request.urlopen(req, timeout=240) as r:
        raw = r.read()
        content_type = r.headers.get("Content-Type", "")
    if not raw.strip():
        raise ValueError("Overpass вернул пустой ответ")
    if "json" not in content_type.lower() and not raw.lstrip().startswith(b"{"):
        preview = raw[:160].decode("utf-8", errors="replace")
        raise ValueError(f"Overpass вернул не JSON ({content_type}): {preview}")
    data = json.loads(raw.decode("utf-8"))
    if not isinstance(data, dict) or not isinstance(data.get("elements"), list):
        raise ValueError("Ответ Overpass не содержит список элементов карты")
    if not data["elements"]:
        raise ValueError("Overpass вернул пустой список объектов карты")
    return raw, data

def main():
    OUT.mkdir(parents=True, exist_ok=True)
    s, w, n, e = BBOX
    box = f"{s},{w},{n},{e}"
    query = f"""[out:json][timeout:200];
(
  way["highway"]({box});
 way["building"]({box});
 relation["building"]({box});
 node["building"]({box});
 way["landuse"]({box});
 way["natural"]({box});
 way["waterway"]({box});
 way["leisure"]({box});
 way["amenity"]({box});
 way["shop"]({box});
 way["tourism"]({box});
 way["barrier"]({box});
 way["man_made"]({box});
 way["public_transport"]({box});
 way["railway"]({box});
 way["historic"]({box});
 way["healthcare"]({box});
 way["emergency"]({box});
 way["office"]({box});
 way["craft"]({box});
 way["sport"]({box});
 relation["amenity"]({box});
 relation["landuse"]({box});
 relation["leisure"]({box});
 relation["natural"]({box});
 relation["healthcare"]({box});
 relation["shop"]({box});
 relation["tourism"]({box});
 node["natural"="tree"]({box});
 node["amenity"]({box});
 node["shop"]({box});
 node["tourism"]({box});
 node["place"]({box});
 node["public_transport"]({box});
 node["highway"="bus_stop"]({box});
 node["railway"]({box});
 node["historic"]({box});
 node["healthcare"]({box});
 node["emergency"]({box});
 node["office"]({box});
 node["craft"]({box});
 node["sport"]({box});
);
out body geom;"""
    errors, osm = [], None
    # Each public Overpass mirror is tried more than once. A proxy/error HTML
    # page must never be mistaken for a successful JSON download.
    for server in SERVERS:
        for attempt in range(1, 4):
            try:
                print(f"Downloading from {server} (attempt {attempt}/3)", flush=True)
                raw, osm = get_data(server, query)
                break
            except Exception as exc:
                message = f"{server} attempt {attempt}: {type(exc).__name__}: {exc}"
                errors.append(message)
                print(message, file=sys.stderr, flush=True)
                if attempt < 3:
                    time.sleep(5 * attempt)
        if osm is not None:
            break
    if osm is None:
        print("All Overpass servers failed:\n" + "\n".join(errors), file=sys.stderr)
        return 1
    (OUT / "mayrtup.osm.json").write_text(json.dumps(osm, ensure_ascii=False), encoding="utf-8")
    features, seen, counts = [], set(), {}
    area_tags = ("building", "landuse", "natural", "leisure", "amenity", "shop", "tourism", "man_made", "public_transport", "railway", "historic", "healthcare", "emergency", "office", "craft", "sport")
    for el in osm.get("elements", []):
        typ, ident, tags = el.get("type"), el.get("id"), el.get("tags", {})
        if (typ, ident) in seen:
            continue
        seen.add((typ, ident))
        props = {"osm_type": typ, "osm_id": ident, **tags}
        if typ == "node":
            if "lat" not in el or "lon" not in el: continue
            geom = {"type": "Point", "coordinates": [el["lon"], el["lat"]]}
            features.append({"type": "Feature", "id": f"osm-{typ}-{ident}", "properties": props, "geometry": geom})
        elif typ == "way":
            pts = el.get("geometry", [])
            xy = [[p["lon"], p["lat"]] for p in pts if "lon" in p and "lat" in p]
            if len(xy) < 2: continue
            closed = len(xy) >= 4 and xy[0] == xy[-1]
            is_area = closed and any(k in tags for k in area_tags)
            geom = {"type": "Polygon", "coordinates": [xy]} if is_area else {"type": "LineString", "coordinates": xy}
            features.append({"type": "Feature", "id": f"osm-{typ}-{ident}", "properties": props, "geometry": geom})
        elif typ == "relation" and any(k in tags for k in area_tags):
            # Keep each outer member footprint as its own polygon. This preserves
            # building outlines from OSM multipolygon relations without guessing shapes.
            for mi, member in enumerate(el.get("members", [])):
                if member.get("type") != "way" or member.get("role", "outer") not in ("", "outer"):
                    continue
                xy = [[p["lon"], p["lat"]] for p in member.get("geometry", []) if "lon" in p and "lat" in p]
                if len(xy) >= 4:
                    if xy[0] != xy[-1]: xy.append(xy[0])
                    features.append({"type": "Feature", "id": f"osm-relation-{ident}-outer-{mi}", "properties": props, "geometry": {"type": "Polygon", "coordinates": [xy]}})
        cat = next((k for k in ("highway","building","landuse","natural","waterway","leisure","amenity","shop","tourism","barrier","man_made","public_transport","railway","historic","healthcare","emergency","office","craft","sport","place") if k in tags), "other")
        counts[cat] = counts.get(cat, 0) + 1
    geo = {"type":"FeatureCollection","name":"OBURG1752 — Майртуп",
           "bbox":[w,s,e,n],"features":features,
           "metadata":{"source":"© OpenStreetMap contributors","license":"ODbL",
                       "center":[CENTER_LON,CENTER_LAT],"focus":"A.A. Davletmurzaeva Street, Mayrtup","radius_m":RADIUS_M,
                       "bbox_south_west_north_east":list(BBOX),"feature_counts":counts}}
    (OUT / "mayrtup.geojson").write_text(json.dumps(geo, ensure_ascii=False), encoding="utf-8")
    print(f"Saved {len(features)} map features. Counts: {json.dumps(counts, ensure_ascii=False)}")
    print("Output:", OUT / "mayrtup.geojson")
    return 0

if __name__ == "__main__":
    raise SystemExit(main())
