# OBURG1752 — detailed Mayrtup map

This map is based on OpenStreetMap geometry for the full village, not on a made-up circular city track.

## Geographic coverage
- Center: 43.20411 N, 46.13238 E.
- Expanded extraction bounds: 43.1740, 46.0910, 43.2340, 46.1740 (south, west, north, east), approximately 6.7 × 6.7 km. This includes the village and nearby connecting roads; it is a data-download rectangle, not an administrative border.
- OSM locality feature: way 198585178.
- A map-data summary reports about 859 mapped building structures, 149 km of mapped roads/streets and 89 registered street names for Mayrtup. These counts depend on the source extent and data snapshot; they are not a guarantee of complete real-world coverage.

## Download and build
Run from the repository root:

```bash
python tools/download_mayrtup_detailed.py
```

Creates `assets/maps/mayrtup.osm.json` and `assets/maps/mayrtup.geojson`. Attach `mayrtup_map_detailed.gd` to a Node3D in a test scene to generate the roads, building footprints, land-use/green/water polygons, mapped trees and street-name labels.

## Important
The map keeps the real mapped positions and shapes where OSM has data. Building facades, roof styles, fences, yards and unmapped trees are not reliably available from footprints alone. Add those later from photos/video supplied by the user or other properly licensed sources.

Credits: `Map data © OpenStreetMap contributors, available under the Open Database License (ODbL).`
