# OBURG1752 — detailed Mayrtup map

This focused game map is based on OpenStreetMap geometry in a 1 km radius around the user-provided point on A.A. Davletmurzaeva Street, Mayrtup. It is not a made-up circular city track.

## Geographic coverage
- Focus center: 43.194565 N, 46.139272 E (user-provided point).
- Target radius: 1,000 m. Overpass uses a bounding rectangle around this center; the rectangle is a data-download extent, not an administrative border.
- Map origin in Godot is the focus center, so the street area appears at the correct local coordinates.
- Buildings, roads, land parcels and fields are included where OpenStreetMap has mapped geometry. Coverage is not guaranteed to include every real-world house, yard or field boundary.

## Download and build
Run from the repository root:

```bash
python tools/download_mayrtup_detailed.py
```

Creates `assets/maps/mayrtup.osm.json` and `assets/maps/mayrtup.geojson`. Attach `mayrtup_map_detailed.gd` to a Node3D in a test scene to generate the roads, building footprints, land-use/green/water polygons, mapped trees and street-name labels.

## Important
The map keeps the real mapped positions and shapes where OSM has data. Building facades, roof styles, fences, yards and unmapped trees are not reliably available from footprints alone. Add those later from photos/video supplied by the user or other properly licensed sources.

Credits: `Map data © OpenStreetMap contributors, available under the Open Database License (ODbL).`
