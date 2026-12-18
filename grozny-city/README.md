# GTA Grozny City — Godot 4 Android prototype

This is a new, isolated project folder. It does not delete or overwrite the existing racing project.

## Current prototype
- Godot 4 project and 3D runtime scene.
- OpenStreetMap Overpass request for roads and building footprints within 2 km of Heart of Chechnya Mosque (43.31770, 45.69394).
- Runtime road meshes and simple building massing.
- Basic VehicleBody3D player car and touch controls.
- Android/mobile renderer setting.

## Important accuracy limits
This is a playable technical foundation, not a finished photorealistic GTA-scale simulator. OSM coverage and tags vary; the current building rendering uses approximate block massing, not exact facade geometry. A precise city requires validated OSM building footprints/heights, terrain/elevation, orthophotos or licensed 3D assets, and optimized vehicle/car assets. The VAZ body here is a placeholder mesh, not a model-accurate 2107.

## Run
Open this folder as a project in Godot 4. Allow network access for the Overpass request. Export an Android APK using Godot's Android export templates and SDK/JDK setup.

## Controls
Left/right steer; gas and brake buttons on screen. Keyboard actions can be mapped in Project Settings.
