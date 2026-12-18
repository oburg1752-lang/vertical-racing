# OBURG1752 RACING — free asset sources

This file tracks external assets selected for the project. Keep the original license files with any downloaded pack.

## Selected assets

### Road surface — Asphalt 019 (ambientCG)
- Page: https://ambientcg.com/view?id=Asphalt019
- Direct 1K JPG archive: https://ambientcg.com/get?file=Asphalt019_1K-JPG.zip
- License: CC0 1.0; commercial use and redistribution are permitted.
- Use: road base color, normal, roughness and other PBR maps.
- Android target: use the 1K JPG set first; avoid 4K/8K on mobile.

### City buildings — City Kit Commercial (Kenney)
- Official source: https://kenney.nl/assets/city-kit-commercial
- GLB convenience pack: https://eclair-assets.itch.io/commercial-city-glb-pack-41-free-cc0-3d-models
- License: original Kenney assets are CC0 1.0.
- Pack contents: 41 GLB buildings and street props; compact download reported by the pack page.
- Use: replace the current box-shaped skyline with actual building silhouettes and street props.

### Additional city environment — City Kit Suburban (Kenney)
- Official source: https://kenney.nl/assets/city-kit-suburban
- GLB pack: https://eclair-assets.itch.io/suburban-city-glb-pack-40-free-cc0-3d-models
- License: CC0 1.0.
- Use: optional distant background variation, not the main downtown set.

## Existing vehicle
- `bmw-m4.glb` is already present in the repository.
- It still needs an import/compatibility check in Godot. Do not replace it with an unverified model.
- Earlier import logs mentioned unsupported `EXT_meshopt_compression`; if that error returns, re-export the model without meshopt compression.

## Installation notes
- Download the 1K texture archive and extract its maps into `assets/materials/asphalt019/`.
- Download the city GLB pack and extract its models into `assets/city/commercial/`.
- Keep the included license/source notes in the repository.
- Import the GLB files in Godot 4, then instance only the required buildings; avoid placing all 41 models at once on mobile.
- This manifest does not mean the binary assets have already been imported. The current GitHub file connector can write text files but does not provide a binary-archive upload operation, and the execution environment could not reach the asset download host. The assets therefore remain linked here until they can be downloaded and committed.
