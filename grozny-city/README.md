# Grozny City — Godot 4 driving game project

A mobile-first free-driving project centered on the Heart of Chechnya Mosque in Grozny (43.31770 N, 45.69394 E). The project bundles the user's OpenStreetMap export so the mapped city loads on first launch without relying on an Overpass download.

## Current game structure

- Godot 4 project, mobile renderer, 3D driving scene.
- Playable area: 1 km × 1 km, centered on the mosque.
- The city geometry is generated from real OpenStreetMap ways: mapped roads and building footprints, plus mapped parks/green areas/trees/streetlights where present.
- Road widths vary by OSM road class. Building outlines follow mapped polygons; heights use OSM height/levels tags when available and conservative estimates otherwise.
- Mapped buildings now receive solid collision shapes so the car cannot pass through their footprints.
- A detailed procedural Heart of Chechnya landmark is included at the map origin, with a central dome, four minarets, facade bays and courtyard. It remains a hand-built approximation, not a photogrammetric copy.
- Mobile controls: left/right steering, reverse and accelerator. Keyboard: WASD/arrows, S reverse, C camera switch, R reset.
- Two switchable views: stable third-person chase camera and first-person cockpit camera.
- Procedural 3D engine tone changes with vehicle speed.
- Basic moving traffic vehicles follow mapped OSM road segments. Pedestrian figures move around the mosque-side blocks.
- Collision response is implemented as an arcade approximation: traffic and pedestrians trigger speed/position reactions; hard impacts reduce speed and apply visible deformation to selected body parts.
- The street-photo website button and its API request are not present.

## Data source and loading

The game requests the local map area from public OpenStreetMap Overpass servers at runtime. The query is intentionally limited to roads, buildings and a small set of useful city features to reduce timeouts on mobile connections. It retries alternate Overpass servers when a response is invalid, times out, or contains no roads. After the first successful download, the validated response is cached in the app's `user://` data folder and can be reused when the network is unavailable.

OpenStreetMap contributors are credited in the in-game HUD. Data is licensed under the Open Database License (ODbL); see https://www.openstreetmap.org/copyright. Completeness varies by block: a missing building in OSM cannot be reconstructed from this data alone. Most buildings do not have exact facade colours, roof materials or heights, so those properties are approximated when tags are absent.

The project includes `grozny_city_osm_cache.json`, a 1.4 MB OpenStreetMap export containing 1,226 OSM elements (roads, building footprints and mapped features). The game first loads this bundled file, then can use the runtime Overpass fallback and save a local cache. The export covers a slightly wider source bounding box; the game filters mapped ways to the 1 km × 1 km playable area. OSM data is community-maintained and is not photogrammetry: it provides real mapped positions and footprints, while facade appearance, roof detail and missing heights still require dedicated 3D assets or manual modeling.

## Driving and collision

- The ground plane has collision.
- OSM building footprints receive convex collision volumes.
- The car has a chassis collider and wheel nodes; arcade acceleration and braking are applied directly for responsive mobile driving.
- Godot's built-in VehicleBody3D has documented physics limitations. This is tuned as an arcade driving prototype, not a professional simulator.

## Known limitations

- The mosque is a stylized procedural landmark, not an exact architectural model.
- OSM does not guarantee every building, road, tree, streetlight, driveway or parking space is mapped.
- Multipolygon building relations and complex roof geometry are not yet reconstructed.
- Facade windows and floor details are procedural approximations.
- Traffic and pedestrian behaviour is lightweight and procedural; it is not a full city traffic AI or pedestrian navigation system.
- Damage is visual/arcade-level, not a deformable-body simulation. There is no finished engine/impact sound system or minimap.
- An Android ARM64 debug export preset is included. GitHub Actions now attempts a headless Godot validation and APK export; the APK is only considered available if that workflow completes successfully.
- This branch has not been run in the Godot editor or tested on an Android device. Godot is not installed in the current editing environment, so a clean parse/build cannot honestly be claimed.

## Attribution

Map data © OpenStreetMap contributors, available under the Open Database License (ODbL): https://www.openstreetmap.org/copyright

## Run

Open this folder in Godot 4 and run `main.tscn`. For Android export, configure the Android export preset, install the matching Godot export templates and Android SDK/JDK, and enable the Internet permission.
