# Grozny City — Godot 4 Android prototype

A separate project folder inside the repository. The original racing-project files have not been deleted or overwritten.

## Work completed so far
- Godot 4 project and 3D runtime scene.
- Runtime OpenStreetMap Overpass request for roads and mapped building ways inside a 1 km × 1 km square around Heart of Chechnya Mosque (map center: 43.31770 N, 45.69394 E).
- Road surfaces generated from OSM road polylines, with wider classes for major streets, double-sided asphalt meshes and broken centre markings on local/urban roads.
- Building walls and roofs now follow the mapped OSM footprint polygon, including non-rectangular outlines; height is estimated from OSM height/levels tags when available.
- Facade and roof appearance also reads OSM `building:material`, `building:facade:material`, `roof:material`, and colour tags when mapped; material classes adjust roughness/metallic response without creating a unique shader per building.
- Improved procedural VAZ-2107-inspired sedan blockout: separate body sections, cabin/glass, lights, bumpers and wheel visuals.
- Basic VehicleBody3D controls and on-screen steering/gas/brake buttons.
- Mobile renderer setting.

## Map size and performance
- The playable map is now limited to a 1 km × 1 km square centered on Heart of Chechnya Mosque to reduce mobile memory, geometry and rendering load.
- Building window generation is capped more tightly to reduce mesh complexity on Android.

## Known limitations — not a finished realistic game
- The OSM building outlines and heights are only as complete as the source data. Facade and roof colours/material response now use OSM material and colour tags when those tags exist, with a varied neutral local palette as fallback. Most OSM buildings do not contain their real photographed paint colours, so exact real-world appearance still requires licensed aerial/street imagery or hand-authored textures; the current geometry is not photogrammetry.
- The VAZ is a procedural placeholder, not a model-accurate vehicle. There is no Priora model yet.
- There is no pedestrian or traffic simulation, no right-hand camera joystick, and no APK exported yet.
- The map is downloaded at runtime from public Overpass services. The game now sends the query with POST and retries two alternate Overpass servers if the first one fails; service availability, rate limits and mobile internet can still affect loading.
- This update has not yet been opened and tested in the Godot editor or exported to Android. Treat it as an implementation step, not a verified build.

## Run
Open this folder as a project in Godot 4. For Android APK export, open Project > Export, select the Android preset and make sure the Internet permission is enabled; without Android INTERNET permission the OSM request cannot work. Android export also requires the matching Godot export templates and Android SDK/JDK setup.

## Current touch controls
On-screen left/right steering, gas and brake buttons.

## Street-level imagery research
- Added a runtime KartaView public API coverage check around the Heart of Chechnya map centre (the API returns geotagged photo metadata and sequence information).
- The game status reports the number of nearby KartaView photos when the API is reachable; the **УЛИЧНЫЕ ФОТО** button opens the corresponding KartaView map for visual inspection.
- KartaView photos are published under CC BY-SA 4.0. Any imagery or adapted material actually included in a distributed game must carry the required attribution and comply with ShareAlike terms. This build checks coverage only; it does not yet download or embed panorama images as game textures.
- Mapillary offers CC BY-SA imagery too, but its API access requires a configured access token for practical integration. No token or account credentials were supplied, so no private account connection was attempted.
- Google Maps/Street View imagery is not extracted or redistributed as game assets. OSM geometry remains the primary source for roads and building footprints.
- KartaView API documentation: https://kartaview.org/doc/photos and https://kartaview.org/terms
- OpenStreetMap attribution/licence guidance: https://www.openstreetmap.org/copyright

## Expanded real-world city features
- The Overpass query now requests OSM road and building ways plus mapped leisure, landuse, natural, amenity and man-made areas, as well as amenity/shop/tree/street-lamp nodes.
- OSM park/green/wood/water/playground/pitch/parking polygons are rendered as ground-level surfaces; mapped tree and street-lamp nodes receive lightweight procedural 3D representations.
- This improves the street scene using geographic features actually present in OSM. It does not claim that OSM contains every tree, lamp, shopfront, facade colour or exact building height; unmapped details remain approximations.
- KartaView coverage lookup now requests imagery within a 700 m radius around the map centre. Its public API documents nearby-photo search by coordinates and radius, and sequence/photo metadata. This is a coverage indicator, not an automatic conversion of images into 3D geometry.
- Visual reconstruction policy: use photos as observational reference, then create original procedural meshes/materials and store manually interpreted measurements/style values in project data. Do not copy protected panorama pixels or proprietary map assets.
