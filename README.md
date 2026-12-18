# OBURG1752: CITY RUSH

A new Godot 4 mobile-friendly 3D arcade racing game.

## Features
- Procedurally generated night city and closed asphalt circuit
- Player car with arcade acceleration, braking, steering and nitro
- Three AI opponents
- Three-lap race, speedometer, gear display and race timer
- Touch controls for Android and keyboard controls for desktop
- Chase camera with close/far toggle and car reset

## Controls
- Android: on-screen left/right, GAS, BRAKE, N2O, CAM and RESET
- Keyboard: W/Up accelerate, S/Down brake, A/Left and D/Right steer, C camera, R reset

## Run
Open this folder in Godot 4.3 or newer and run `Main.tscn`.

The environment and vehicles are generated in GDScript; no paid asset packs or external downloads are required.

## Build status
This is an early playable build, not a finished commercial-quality release. It still needs to be opened and tested in Godot on a real device, followed by visual and performance tuning. An Android APK has not been exported yet.


## Real-world Mayrtup map (in progress)

The detailed map pipeline is now in the repository:
- `tools/download_mayrtup_detailed.py` — downloads OpenStreetMap roads, building footprints, land-use, water, mapped trees and points of interest.
- `mayrtup_map_detailed.gd` — builds 3D roads, building volumes, green/water areas, mapped trees and street-name labels in Godot.
- `assets/maps/MAYRTUP_DETAILED.md` — coverage, instructions and attribution.

Run `python tools/download_mayrtup_detailed.py` from the repository root to create the GeoJSON data. The map data has not yet been downloaded or integrated into the main race scene. OSM features are real mapped geometry; facade and yard details still require additional licensed or user-provided references.

Map data © OpenStreetMap contributors, available under ODbL.
