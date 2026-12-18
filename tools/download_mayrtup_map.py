#!/usr/bin/env python3
"""Download a real-world OpenStreetMap extract for the OBURG1752 Mayrtup map.

Usage:
    python tools/download_mayrtup_map.py

The script writes:
    assets/maps/mayrtup.osm.json   Raw Overpass JSON
    assets/maps/mayrtup.geojson    Lightweight GeoJSON for the Godot importer

OpenStreetMap data is licensed under ODbL. Keep the attribution in the game
credits and distribute adapted database data under the applicable ODbL terms.
"""
from __future__ import annotations

import json
import sys
import time
import urllib.parse
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "assets" / "maps"
# Bounding box covers the complete village and a small driving buffer.
# Format: south, west, north, east.
BBOX = (43.1810, 46.1030, 43.2260, 46.1620)
ENDPOINTS = [
    "https://overpass-api.de/api/interpreter",
    "https://overpass.kumi.systems/api/interpreter",
    "https://overpass.private.coffee/api/interpreter",
]

def request_overpass(endpoint: str, query: str) -> bytes:
    data = urllib.parse.urlencode({"data": query}).encode("utf-8")
    req = urllib.request.Request(
        endpoint, data=data,
        headers={"User-Agent": "OBURG1752-Mayrtup-MapBuilder/1.0 (OpenStreetMap data downloader)",
                 "Content-Type": "application/x-www-form-urlencoded"},
        method="POST",
    )
    with urllib.request.urlopen(req, timeout=240) as response:
        return response.read()

def main() -> int:
    OUT.mkdir(parents=True, exist_ok=True)
    s, w, n, e = BBOX
    bbox = f"{s},{w},{n},{e}"
    query = f"""[out:json][timeout:180];
(
  way["highway"]({bbox});
  way["building"]({bbox});
  way["landuse"]({bbox});
  way["natural"]({bbox});
  way["waterway"]({bbox});
  way["leisure"]({bbox});
  way["amenity"]({bbox});
  way["shop"]({bbox});
  way["tourism"]({bbox});
);
out body geom;"""
    raw = None
    errors = []
    for endpoint in ENDPOINTS:
        try:
            print(f"Downloading OSM data from {endpoint} ...")
            raw = request_overpass(endpoint, query)
            break
        except Exception as exc:
            errors.append(f"{endpoint}: {exc}")
            print(f"  failed: {exc}", file=sys.stderr)
            time.sleep(2)
    if raw is None:
        print("Could not download OSM data. Check your internet connection and retry.", file=sys.stderr)
        for error in errors:
            print(" - " + error, file=sys.stderr)
        return 1

    payload = json.loads(raw.decode("utf-8"))
    (OUT / "mayrtup.osm.json").write_text(
        json.dumps(payload, ensure_ascii=False), encoding="utf-8"
    )

    features = []
    counts = {}
    for element in payload.get("elements", []):
        tags = element.get("tags", {})
        geometry = element.get("geometry")
        if element.get("type") != "way" or not geometry or len(geometry) < 2:
            continue
        coords = [[p["lon"], p["lat"]] for p in geometry if "lon" in p and "lat" in p]
        if len(coords) < 2:
            continue
        is_area = coords[0] == coords[-1] and len(coords) >= 4
        if "building" in tags or "landuse" in tags or "natural" in tags or "leisure" in tags:
            geom_type = "Polygon" if is_area else "LineString"
            geom_coords = [coords] if is_area else coords
        elif "highway" in tags or "waterway" in tags:
            geom_type = "LineString"
            geom_coords = coords
        else:
            geom_type = "Polygon" if is_area else "Point"
            geom_coords = [coords] if is_area else coords[0]
        features.append({
            "type": "Feature",
            "id": f"osm-way-{element['id']}",
            "properties": {"osm_id": element["id"], **tags},
            "geometry": {"type": geom_type, "coordinates": geom_coords},
        })
        key = next((k for k in ("highway", "building", "landuse", "natural", "waterway", "leisure", "amenity", "shop", "tourism") if k in tags), "other")
        counts[key] = counts.get(key, 0) + 1

    geojson = {
        "type": "FeatureCollection",
        "name": "OBURG1752 Mayrtup, Chechnya",
        "crs": {"type": "name", "properties": {"name": "urn:ogc:def:crs:OGC:1.3:CRS84"}},
        "bbox": [w, s, e, n],
        "features": features,
        "metadata": {
            "source": "© OpenStreetMap contributors",
            "license": "Open Database License (ODbL)",
            "center": [46.13238, 43.20411],
            "bbox_south_west_north_east": list(BBOX),
            "feature_counts": counts,
        },
    }
    (OUT / "mayrtup.geojson").write_text(
        json.dumps(geojson, ensure_ascii=False), encoding="utf-8"
    )
    print(f"Saved {len(features)} map features to {OUT}")
    print("Feature counts:", json.dumps(counts, ensure_ascii=False))
    print("Next: import assets/maps/mayrtup.geojson with the OBURG1752 Godot map builder.")
    return 0

if __name__ == "__main__":
    raise SystemExit(main())
