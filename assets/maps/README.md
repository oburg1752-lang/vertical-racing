# OBURG1752 — Mayrtup real-world map

The map target is the complete village of Mayrtup (Майртуп), Chechnya, plus a small driving buffer.

## Source and coordinate frame
- Center: 43.20411 N, 46.13238 E.
- Initial extraction bounds (south, west, north, east): 43.1810, 46.1030, 43.2260, 46.1620.
- Source: OpenStreetMap contributors.
- License: Open Database License (ODbL). Attribution must be shown in the game credits; adapted database distributions must follow ODbL.

## Download the map data
Run from the repository root:

```bash
python tools/download_mayrtup_map.py
```

This downloads tagged roads, building outlines, land use, natural features, waterways, leisure areas and selected points of interest from Overpass. It creates:
- `assets/maps/mayrtup.osm.json` — original Overpass response.
- `assets/maps/mayrtup.geojson` — compact geometry file for the Godot importer.

The extract is based on mapped OSM features. Missing buildings, private yards, fences, roof shapes and facade details cannot be inferred reliably from footprints; those need licensed imagery, public data, or user-supplied photos/video.

## Credits text
`Map data © OpenStreetMap contributors, available under the Open Database License (ODbL).`
