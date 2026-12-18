# Grozny City — Godot 4 Android prototype

A separate project folder inside the repository. The original racing-project files have not been deleted or overwritten.

## Work completed so far
- Godot 4 project and 3D runtime scene.
- Runtime OpenStreetMap Overpass request for roads and mapped building ways in a 2 km radius around Heart of Chechnya Mosque (map center: 43.31770 N, 45.69394 E).
- Road surfaces generated from OSM road polylines.
- Building walls and roofs now follow the mapped OSM footprint polygon, including non-rectangular outlines; height is estimated from OSM height/levels tags when available.
- Improved procedural VAZ-2107-inspired sedan blockout: separate body sections, cabin/glass, lights, bumpers and wheel visuals.
- Basic VehicleBody3D controls and on-screen steering/gas/brake buttons.
- Mobile renderer setting.

## Known limitations — not a finished realistic game
- The OSM building outlines and heights are only as complete as the source data. The current building appearance is still procedural geometry, not photorealistic facade assets; windows, balconies, detailed roofs and textures remain to be built.
- The VAZ is a procedural placeholder, not a model-accurate vehicle. There is no Priora model yet.
- There is no pedestrian or traffic simulation, no right-hand camera joystick, and no APK exported yet.
- The map is downloaded at runtime from the public Overpass service, so availability, rate limits and mobile internet affect loading.
- This update has not yet been opened and tested in the Godot editor or exported to Android. Treat it as an implementation step, not a verified build.

## Run
Open this folder as a project in Godot 4. Allow network access for the Overpass request. Android export requires the matching Godot export templates and Android SDK/JDK setup.

## Current touch controls
On-screen left/right steering, gas and brake buttons.
