extends Node3D
## Builds a lightweight 3D village from assets/maps/mayrtup.geojson.
## Add this script to a Node3D in a dedicated map test scene after downloading OSM data.

@export_file("*.geojson") var geojson_path := "res://assets/maps/mayrtup.geojson"
@export var map_center_lat := 43.20411
@export var map_center_lon := 46.13238
@export var default_building_height := 5.5

var road_surface: SurfaceTool
var road_material: StandardMaterial3D
var ground_material: StandardMaterial3D
var building_materials: Array[StandardMaterial3D] = []

func _ready() -> void:
    _make_materials()
    _make_ground()
    _load_geojson()

func _make_materials() -> void:
    road_material = StandardMaterial3D.new()
    road_material.albedo_color = Color(0.105, 0.11, 0.12)
    road_material.roughness = 0.94
    ground_material = StandardMaterial3D.new()
    ground_material.albedo_color = Color(0.24, 0.31, 0.20)
    ground_material.roughness = 1.0
    for color in [Color(0.68, 0.61, 0.49), Color(0.76, 0.71, 0.59), Color(0.57, 0.55, 0.49), Color(0.78, 0.75, 0.67)]:
        var material := StandardMaterial3D.new()
        material.albedo_color = color
        material.roughness = 0.88
        building_materials.append(material)

func _make_ground() -> void:
    var ground := MeshInstance3D.new()
    ground.name = "Mayrtup ground"
    var plane := PlaneMesh.new()
    plane.size = Vector2(6200.0, 6200.0)
    ground.mesh = plane
    ground.position.y = -0.12
    ground.material_override = ground_material
    add_child(ground)

func _load_geojson() -> void:
    if not FileAccess.file_exists(geojson_path):
        push_warning("Mayrtup GeoJSON is missing. Run tools/download_mayrtup_map.py first.")
        return
    var file := FileAccess.open(geojson_path, FileAccess.READ)
    var parsed = JSON.parse_string(file.get_as_text())
    if typeof(parsed) != TYPE_DICTIONARY:
        push_error("Mayrtup GeoJSON is invalid.")
        return

    road_surface = SurfaceTool.new()
    road_surface.begin(Mesh.PRIMITIVE_TRIANGLES)
    var features: Array = parsed.get("features", [])
    var road_count := 0
    var building_count := 0
    for feature in features:
        if typeof(feature) != TYPE_DICTIONARY:
            continue
        var geometry: Dictionary = feature.get("geometry", {})
        var properties: Dictionary = feature.get("properties", {})
        var kind := str(geometry.get("type", ""))
        var coords = geometry.get("coordinates", [])
        if str(properties.get("highway", "")) != "":
            if kind == "LineString":
                _add_road(coords, str(properties.get("highway", "")))
                road_count += 1
        elif str(properties.get("building", "")) != "" and kind == "Polygon":
            if coords.size() > 0:
                _add_building(coords[0], properties)
                building_count += 1
    var road_mesh := road_surface.commit()
    if road_mesh != null:
        var road_node := MeshInstance3D.new()
        road_node.name = "OSM road network"
        road_node.mesh = road_mesh
        road_node.material_override = road_material
        add_child(road_node)
    print("Mayrtup map loaded: ", road_count, " road ways, ", building_count, " building footprints.")

func _to_local(lon: float, lat: float) -> Vector3:
    var x := (lon - map_center_lon) * 111320.0 * cos(deg_to_rad(map_center_lat))
    var z := -(lat - map_center_lat) * 110540.0
    return Vector3(x, 0.025, z)

func _road_width(highway: String) -> float:
    match highway:
        "motorway", "trunk", "primary":
            return 8.5
        "secondary":
            return 7.0
        "tertiary":
            return 6.0
        "residential", "unclassified":
            return 5.0
        "service", "living_street":
            return 3.5
        "track":
            return 2.8
        _:
            return 3.2

func _add_road(raw_coords: Array, highway: String) -> void:
    if raw_coords.size() < 2:
        return
    var width := _road_width(highway)
    for i in range(raw_coords.size() - 1):
        var a_data: Dictionary = raw_coords[i]
        var b_data: Dictionary = raw_coords[i + 1]
        var a := _to_local(float(a_data.get("lon", 0.0)), float(a_data.get("lat", 0.0)))
        var b := _to_local(float(b_data.get("lon", 0.0)), float(b_data.get("lat", 0.0)))
        var direction := Vector2(b.x - a.x, b.z - a.z)
        if direction.length_squared() < 0.01:
            continue
        direction = direction.normalized()
        var side := Vector3(-direction.y, 0.0, direction.x) * width * 0.5
        var v1 := a + side
        var v2 := a - side
        var v3 := b + side
        var v4 := b - side
        road_surface.set_normal(Vector3.UP)
        road_surface.add_vertex(v1)
        road_surface.set_normal(Vector3.UP)
        road_surface.add_vertex(v2)
        road_surface.set_normal(Vector3.UP)
        road_surface.add_vertex(v3)
        road_surface.set_normal(Vector3.UP)
        road_surface.add_vertex(v3)
        road_surface.set_normal(Vector3.UP)
        road_surface.add_vertex(v2)
        road_surface.set_normal(Vector3.UP)
        road_surface.add_vertex(v4)

func _add_building(raw_ring: Array, properties: Dictionary) -> void:
    if raw_ring.size() < 4:
        return
    var footprint := PackedVector2Array()
    for point in raw_ring:
        var p: Dictionary = point
        var local := _to_local(float(p.get("lon", 0.0)), float(p.get("lat", 0.0)))
        footprint.append(Vector2(local.x, local.z))
    if footprint.size() > 2 and footprint[0].distance_to(footprint[footprint.size() - 1]) < 0.1:
        footprint.remove_at(footprint.size() - 1)
    if footprint.size() < 3:
        return

    var height := _building_height(properties)
    var triangles := Geometry2D.triangulate_polygon(footprint)
    if triangles.is_empty():
        return
    var mesh := ArrayMesh.new()
    var arrays := []
    arrays.resize(Mesh.ARRAY_MAX)
    var vertices := PackedVector3Array()
    var normals := PackedVector3Array()
    var indices := PackedInt32Array()
    for index in triangles:
        var p: Vector2 = footprint[index]
        vertices.append(Vector3(p.x, height, p.y))
        normals.append(Vector3.UP)
        indices.append(indices.size())
    var ring_size := footprint.size()
    for i in range(ring_size):
        var a: Vector2 = footprint[i]
        var b: Vector2 = footprint[(i + 1) % ring_size]
        var base := vertices.size()
        vertices.append(Vector3(a.x, 0.0, a.y))
        vertices.append(Vector3(b.x, 0.0, b.y))
        vertices.append(Vector3(b.x, height, b.y))
        vertices.append(Vector3(a.x, height, a.y))
        var normal_2d := Vector2(b.y - a.y, a.x - b.x).normalized()
        for j in range(4):
            normals.append(Vector3(normal_2d.x, 0.0, normal_2d.y))
        indices.append_array(PackedInt32Array([base, base + 1, base + 2, base, base + 2, base + 3]))
    arrays[Mesh.ARRAY_VERTEX] = vertices
    arrays[Mesh.ARRAY_NORMAL] = normals
    arrays[Mesh.ARRAY_INDEX] = indices
    mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
    var node := MeshInstance3D.new()
    node.name = "OSM building %s" % str(properties.get("osm_id", ""))
    node.mesh = mesh
    node.material_override = building_materials[int(properties.get("osm_id", 0)) % building_materials.size()]
    add_child(node)

func _building_height(properties: Dictionary) -> float:
    if properties.has("height"):
        var parsed_height := str(properties["height"]).replace("m", "").strip_edges()
        if parsed_height.is_valid_float():
            return clampf(parsed_height.to_float(), 2.8, 24.0)
    if properties.has("building:levels"):
        var levels := str(properties["building:levels"]).to_float()
        if levels > 0.0:
            return clampf(levels * 3.0, 2.8, 24.0)
    var kind := str(properties.get("building", ""))
    if kind in ["house", "detached", "residential", "farm"]:
        return default_building_height
    return default_building_height + 1.5
