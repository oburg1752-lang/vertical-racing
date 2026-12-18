#!/usr/bin/env python3
"""Add Overture's globally conflated building footprints to the Mayrtup OSM map."""
import json
import math
from pathlib import Path
import duckdb

ROOT = Path(__file__).resolve().parents[1]
MAP_PATH = ROOT / "assets" / "maps" / "mayrtup.geojson"
TEMP_PATH = ROOT / "assets" / "maps" / "overture_buildings.geojson"
CENTER_LAT = 43.194565
CENTER_LON = 46.139272
RADIUS_M = 1000.0
LAT_DELTA = RADIUS_M / 110540.0
LON_DELTA = RADIUS_M / (111320.0 * math.cos(math.radians(CENTER_LAT)))
SOUTH, WEST = CENTER_LAT - LAT_DELTA, CENTER_LON - LON_DELTA
NORTH, EAST = CENTER_LAT + LAT_DELTA, CENTER_LON + LON_DELTA
RELEASE = "2026-12-16.0"
PARQUET = (
    "s3://overturemaps-us-west-2/release/"
    + RELEASE
    + "/theme=buildings/type=building/*"
)

def main():
    if not MAP_PATH.exists():
        raise FileNotFoundError(f"OSM map not found: {MAP_PATH}")

    con = duckdb.connect()
    con.execute("INSTALL spatial; LOAD spatial;")
    con.execute("INSTALL httpfs; LOAD httpfs;")
    con.execute("SET s3_region='us-west-2';")
    con.execute("SET s3_url_style='path';")
    con.execute("SET geometry_always_xy=true;")

    sql = f"""
        COPY (
            SELECT
                id AS overture_id,
                'yes' AS building,
                subtype AS overture_subtype,
                class AS overture_class,
                height,
                geometry
            FROM read_parquet('{PARQUET}', union_by_name=true, hive_partitioning=true)
            WHERE bbox.xmin <= {EAST}
              AND bbox.xmax >= {WEST}
              AND bbox.ymin <= {NORTH}
              AND bbox.ymax >= {SOUTH}
        )
        TO '{TEMP_PATH.as_posix()}'
        WITH (FORMAT GDAL, DRIVER 'GeoJSON');
    """
    con.execute(sql)
    con.close()

    overture = json.loads(TEMP_PATH.read_text(encoding="utf-8"))
    additions = overture.get("features", [])
    TEMP_PATH.unlink(missing_ok=True)
    if not additions:
        raise RuntimeError(
            "Overture returned zero building footprints for the Mayrtup focus area; "
            "refusing to publish an empty buildings update."
        )

    data = json.loads(MAP_PATH.read_text(encoding="utf-8"))
    existing = data.setdefault("features", [])
    # Overture already conflates its sources and prioritizes OSM geometry.
    # Give imported features a building tag understood by the Godot renderer.
    for index, feature in enumerate(additions):
        props = feature.setdefault("properties", {})
        props["building"] = "yes"
        props["map_source"] = "Overture Maps"
        feature["id"] = f"overture-building-{props.get('overture_id', index)}"
    existing.extend(additions)

    metadata = data.setdefault("metadata", {})
    metadata["building_sources"] = ["OpenStreetMap", "Overture Maps"]
    metadata["overture_buildings_added"] = len(additions)
    metadata["overture_release"] = RELEASE
    MAP_PATH.write_text(json.dumps(data, ensure_ascii=False), encoding="utf-8")
    print(f"Added {len(additions)} Overture building footprints.")
    print(f"Total map features: {len(existing)}")

if __name__ == "__main__":
    main()
