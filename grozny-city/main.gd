extends Node3D
## Grozny City: OSM-based city prototype around Heart of Chechnya.
## Building volumes follow the actual OSM footprint polygon instead of rectangular placeholders.

const CENTER := Vector2(45.69394, 43.31770) # longitude, latitude
const MAP_HALF_SIZE_M := 500.0 # 1 km x 1 km square centered on Heart of Chechnya
const PLAYER_START := Vector3(0.0, 0.46, 58.0) # plaza in front of the mosque, at the map center
const OVERPASS_SERVERS := [
    "https://overpass-api.de/api/interpreter",
    "https://overpass.kumi.systems/api/interpreter",
    "https://overpass.private.coffee/api/interpreter"
]
const DEG_LAT := 111320.0

var map_root: Node3D
var status_label: Label
var player_car: VehicleBody3D
var fallback_ground: MeshInstance3D
var follow_camera: Camera3D
var osm_query := ""
var osm_server_index := 0
var street_photo_count := -1

func _ready() -> void:
    _setup_environment()
    map_root = Node3D.new()
    map_root.name = "OSM_City"
    add_child(map_root)
    _setup_vehicle()
    _setup_ui()
    _make_fallback_city()
    _load_city_data()
    _load_kartaview_data()

func _setup_environment() -> void:
    var env := WorldEnvironment.new()
    var e := Environment.new()
    e.background_mode = Environment.BG_SKY
    e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
    e.ambient_light_color = Color(0.66, 0.70, 0.78)
    e.ambient_light_energy = 0.85
    e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
    e.ambient_light_sky_contribution = 0.35
    env.environment = e
    add_child(env)

    var sun := DirectionalLight3D.new()
    sun.rotation_degrees = Vector3(-48, -32, 0)
    sun.light_energy = 1.2
    sun.shadow_enabled = true
    add_child(sun)


func _make_fallback_city() -> void:
    # Visible offline test district: ground, intersecting roads and simple buildings.
    var ground_body := StaticBody3D.new()
    ground_body.name = "Fallback_Ground"
    var ground_shape := CollisionShape3D.new()
    var ground_box := BoxShape3D.new()
    ground_box.size = Vector3(1000.0, 0.5, 1000.0)
    ground_shape.shape = ground_box
    ground_shape.position.y = -0.25
    ground_body.add_child(ground_shape)
    map_root.add_child(ground_body)

    var ground := MeshInstance3D.new()
    var ground_mesh := BoxMesh.new()
    ground_mesh.size = Vector3(1000.0, 0.5, 1000.0)
    ground.mesh = ground_mesh
    ground.position.y = -0.25
    var ground_mat := StandardMaterial3D.new()
    ground_mat.albedo_color = Color(0.24, 0.32, 0.22)
    ground.material_override = ground_mat
    fallback_ground = ground
    map_root.add_child(ground)

    _add_fallback_box("Fallback_Road_NS", Vector3(13.0, 0.08, 700.0), Vector3(8.0, 0.0, 0.0), Color(0.10, 0.11, 0.12))
    _add_fallback_box("Fallback_Road_EW", Vector3(700.0, 0.08, 13.0), Vector3(0.0, 0.01, 8.0), Color(0.10, 0.11, 0.12))
    _add_fallback_box("Fallback_Road_Parallel", Vector3(10.0, 0.08, 700.0), Vector3(48.0, 0.01, 0.0), Color(0.10, 0.11, 0.12))
    _add_fallback_box("Fallback_Road_Cross", Vector3(700.0, 0.08, 10.0), Vector3(0.0, 0.01, 48.0), Color(0.10, 0.11, 0.12))

    var building_positions := [
        Vector3(-18, 5, -18), Vector3(30, 7, -18), Vector3(-18, 4, 30),
        Vector3(30, 6, 30), Vector3(68, 5, -18), Vector3(68, 8, 30),
        Vector3(-18, 6, 68), Vector3(30, 5, 68), Vector3(68, 4, 68)
    ]
    # Sidewalks and lane markings give the test district a readable street layout.
    _add_fallback_box("Sidewalk_North", Vector3(700.0, 0.16, 3.0), Vector3(0.0, 0.12, 16.0), Color(0.48, 0.48, 0.45))
    _add_fallback_box("Sidewalk_South", Vector3(700.0, 0.16, 3.0), Vector3(0.0, 0.12, 0.0), Color(0.48, 0.48, 0.45))
    for mark in range(-16, 17):
        _add_fallback_box("Lane_Dash_%d" % mark, Vector3(0.22, 0.035, 4.0), Vector3(8.0, 0.065, float(mark) * 12.0), Color(0.88, 0.82, 0.58))

    for i in range(building_positions.size()):
        var center: Vector3 = building_positions[i]
        var size := Vector3(17.0 + float(i % 3) * 3.0, center.y * 2.0, 15.0 + float(i % 2) * 4.0)
        var facade: Color = [Color(0.70, 0.62, 0.49), Color(0.60, 0.65, 0.66), Color(0.76, 0.72, 0.62)][i % 3]
        _add_fallback_box("Fallback_Building_%d" % i, size, center, facade)
        _add_fallback_box("Building_Roof_%d" % i, Vector3(size.x + 0.5, 0.35, size.z + 0.5), center + Vector3(0, size.y * 0.5 + 0.18, 0), Color(0.32, 0.34, 0.35))
        # Repeated dark window strips and light floor bands make facades less toy-like.
        var floors := int(center.y * 2.0 / 3.0)
        for floor_index in range(floors):
            var y: float = center.y - size.y * 0.5 + 1.6 + float(floor_index) * 3.0
            for side in [-1.0, 1.0]:
                _add_fallback_box("Window_%d_%d_%d" % [i, floor_index, int(side)], Vector3(size.x * 0.28, 1.15, 0.10), center + Vector3(side * size.x * 0.28, y, -size.z * 0.5 - 0.06), Color(0.10, 0.20, 0.27))
                _add_fallback_box("WindowSide_%d_%d_%d" % [i, floor_index, int(side)], Vector3(0.10, 1.15, size.z * 0.25), center + Vector3(-size.x * 0.5 - 0.06, y, side * size.z * 0.25), Color(0.10, 0.20, 0.27))
            _add_fallback_box("Floor_Band_%d_%d" % [i, floor_index], Vector3(size.x + 0.12, 0.13, size.z + 0.12), center + Vector3(0, y - 1.0, 0), Color(0.82, 0.78, 0.68))

    # Simple stylized trees and streetlights along the blocks.
    for i in range(8):
        var x := -34.0 + float(i) * 17.0
        _add_fallback_box("Tree_Trunk_%d" % i, Vector3(0.55, 3.0, 0.55), Vector3(x, 1.5, 20.0), Color(0.28, 0.18, 0.10))
        var crown := MeshInstance3D.new()
        var crown_mesh := SphereMesh.new()
        crown_mesh.radius = 2.1
        crown_mesh.height = 4.2
        crown.mesh = crown_mesh
        crown.position = Vector3(x, 4.2, 20.0)
        var crown_mat := StandardMaterial3D.new()
        crown_mat.albedo_color = Color(0.13, 0.34, 0.18)
        crown.material_override = crown_mat
        map_root.add_child(crown)
        _add_fallback_box("Lamp_Post_%d" % i, Vector3(0.16, 5.2, 0.16), Vector3(x + 5.0, 2.6, 14.0), Color(0.16, 0.17, 0.18))
        _add_fallback_box("Lamp_Head_%d" % i, Vector3(0.8, 0.18, 0.35), Vector3(x + 5.0, 5.25, 14.0), Color(0.92, 0.82, 0.56))

    # A collision shape prevents the vehicle from falling through the scene.
    var chassis_shape := CollisionShape3D.new()
    var chassis_box := BoxShape3D.new()
    chassis_box.size = Vector3(1.7, 0.55, 3.9)
    chassis_shape.shape = chassis_box
    chassis_shape.position.y = 0.48
    player_car.add_child(chassis_shape)

    _make_mosque_landmark()

func _make_mosque_landmark() -> void:
    # Stylized landmark at the exact OSM coordinates used as the map origin.
    var mosque := Node3D.new()
    mosque.name = "Heart_of_Chechnya_Mosque"
    map_root.add_child(mosque)

    var stone := Color(0.78, 0.73, 0.62)
    var trim := Color(0.91, 0.84, 0.68)
    var dome_color := Color(0.30, 0.43, 0.53)
    var gold := Color(0.78, 0.59, 0.24)

    _add_car_box(mosque, "Mosque_Platform", Vector3(76.0, 0.8, 76.0), Vector3(0, 0.4, 0), trim, 0.1)
    _add_car_box(mosque, "Mosque_Main_Hall", Vector3(66.0, 18.0, 66.0), Vector3(0, 9.8, 0), stone, 0.0)
    _add_car_box(mosque, "Mosque_Entrance", Vector3(20.0, 12.0, 7.0), Vector3(0, 6.8, 36.0), trim, 0.0)

    var dome := MeshInstance3D.new()
    var dome_mesh := SphereMesh.new()
    dome_mesh.radius = 15.0
    dome_mesh.height = 26.0
    dome.mesh = dome_mesh
    dome.position = Vector3(0, 22.0, 0)
    dome.scale = Vector3(1.0, 1.0, 1.0)
    var dome_mat := StandardMaterial3D.new()
    dome_mat.albedo_color = dome_color
    dome_mat.metallic = 0.22
    dome_mat.roughness = 0.32
    dome.material_override = dome_mat
    mosque.add_child(dome)

    for x in [-39.0, 39.0]:
        for z in [-39.0, 39.0]:
            _add_mosque_minaret(mosque, x, z, stone, gold)

    var mosque_body := StaticBody3D.new()
    mosque_body.name = "Mosque_Collision"
    var hall_collision := CollisionShape3D.new()
    var hall_shape := BoxShape3D.new()
    hall_shape.size = Vector3(66.0, 18.0, 66.0)
    hall_collision.shape = hall_shape
    hall_collision.position = Vector3(0, 9.8, 0)
    mosque_body.add_child(hall_collision)
    mosque.add_child(mosque_body)

func _add_mosque_minaret(parent: Node3D, x: float, z: float, stone: Color, gold: Color) -> void:
    var tower := MeshInstance3D.new()
    var tower_mesh := CylinderMesh.new()
    tower_mesh.top_radius = 0.42
    tower_mesh.bottom_radius = 1.55
    tower_mesh.height = 62.0
    tower.mesh = tower_mesh
    tower.position = Vector3(x, 31.0, z)
    var tower_mat := StandardMaterial3D.new()
    tower_mat.albedo_color = stone
    tower_mat.roughness = 0.72
    tower.material_override = tower_mat
    parent.add_child(tower)

    for level in [18.0, 37.0, 53.0]:
        var balcony := MeshInstance3D.new()
        var balcony_mesh := CylinderMesh.new()
        balcony_mesh.top_radius = 2.0
        balcony_mesh.bottom_radius = 2.0
        balcony_mesh.height = 0.65
        balcony.mesh = balcony_mesh
        balcony.position = Vector3(x, level, z)
        var balcony_mat := StandardMaterial3D.new()
        balcony_mat.albedo_color = gold
        balcony.material_override = balcony_mat
        parent.add_child(balcony)

    var finial := MeshInstance3D.new()
    var finial_mesh := SphereMesh.new()
    finial_mesh.radius = 0.7
    finial_mesh.height = 1.4
    finial.mesh = finial_mesh
    finial.position = Vector3(x, 62.8, z)
    var finial_mat := StandardMaterial3D.new()
    finial_mat.albedo_color = gold
    finial.material_override = finial_mat
    parent.add_child(finial)

    var tower_body := StaticBody3D.new()
    var tower_collision := CollisionShape3D.new()
    var tower_shape := CylinderShape3D.new()
    tower_shape.radius = 1.55
    tower_shape.height = 62.0
    tower_collision.shape = tower_shape
    tower_collision.position = Vector3(x, 31.0, z)
    tower_body.add_child(tower_collision)
    parent.add_child(tower_body)

func _add_fallback_box(object_name: String, dimensions: Vector3, at: Vector3, color: Color) -> void:
    var mesh_instance := MeshInstance3D.new()
    mesh_instance.name = object_name
    var box := BoxMesh.new()
    box.size = dimensions
    mesh_instance.mesh = box
    mesh_instance.position = at
    var material := StandardMaterial3D.new()
    material.albedo_color = color
    material.roughness = 0.92
    mesh_instance.material_override = material
    map_root.add_child(mesh_instance)

func _load_city_data() -> void:
    status_label.text = "Загрузка карты Грозного: подключение к OSM…"
    var south := CENTER.y - MAP_HALF_SIZE_M / DEG_LAT
    var north := CENTER.y + MAP_HALF_SIZE_M / DEG_LAT
    var lon_scale := DEG_LAT * cos(deg_to_rad(CENTER.y))
    var west := CENTER.x - MAP_HALF_SIZE_M / lon_scale
    var east := CENTER.x + MAP_HALF_SIZE_M / lon_scale
    # A true 1,000 m x 1,000 m bounding square. Include mapped roads and building footprints.
    osm_query = "[out:json][timeout:90];(way[highway](%.7f,%.7f,%.7f,%.7f);way[building](%.7f,%.7f,%.7f,%.7f);way[leisure](%.7f,%.7f,%.7f,%.7f);way[landuse](%.7f,%.7f,%.7f,%.7f);way[natural](%.7f,%.7f,%.7f,%.7f);way[amenity](%.7f,%.7f,%.7f,%.7f);way[man_made](%.7f,%.7f,%.7f,%.7f);node[amenity](%.7f,%.7f,%.7f,%.7f);node[shop](%.7f,%.7f,%.7f,%.7f);node[highway=street_lamp](%.7f,%.7f,%.7f,%.7f);node[natural=tree](%.7f,%.7f,%.7f,%.7f););out body;>;out skel qt;" % [south, west, north, east, south, west, north, east, south, west, north, east, south, west, north, east, south, west, north, east, south, west, north, east, south, west, north, east, south, west, north, east, south, west, north, east, south, west, north, east, south, west, north, east]
    osm_server_index = 0
    var http := HTTPRequest.new()
    http.name = "OSM_HTTP_Request"
    http.timeout = 120.0
    http.accept_gzip = true
    add_child(http)
    http.request_completed.connect(_on_osm_loaded.bind(http))
    _request_osm_server(http)

func _request_osm_server(http: HTTPRequest) -> void:
    var server: String = OVERPASS_SERVERS[osm_server_index]
    status_label.text = "Загрузка карты Грозного… сервер %d/%d" % [osm_server_index + 1, OVERPASS_SERVERS.size()]
    var headers := PackedStringArray([
        "Content-Type: application/x-www-form-urlencoded",
        "User-Agent: GroznyCity/1.0"
    ])
    # POST avoids oversized URL/query failures on mobile networks and proxies.
    var request_body := "data=" + osm_query.uri_encode()
    var err := http.request(server, headers, HTTPClient.METHOD_POST, request_body)
    if err != OK:
        _try_next_osm_server(http, "Ошибка отправки запроса: " + str(err))

func _try_next_osm_server(http: HTTPRequest, reason: String) -> void:
    if osm_server_index + 1 < OVERPASS_SERVERS.size():
        osm_server_index += 1
        status_label.text = "Сервер OSM не ответил, пробую другой…"
        _request_osm_server(http)
    else:
        status_label.text = "OSM не загрузился: " + reason + ". Проверьте интернет и разрешение Internet в Android."
        http.queue_free()

func _on_osm_loaded(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray, http: HTTPRequest) -> void:
    if result != HTTPRequest.RESULT_SUCCESS or code != 200:
        var reason := "сетевая ошибка " + str(result) + ", HTTP " + str(code)
        if body.size() > 0:
            reason += ": " + body.get_string_from_utf8().substr(0, 180)
        _try_next_osm_server(http, reason)
        return

    var response_text := body.get_string_from_utf8()
    var parsed = JSON.parse_string(response_text)
    if typeof(parsed) != TYPE_DICTIONARY:
        var parse_reason := "сервер вернул не JSON"
        if response_text.strip_edges() != "":
            parse_reason += ": " + response_text.strip_edges().substr(0, 140)
        _try_next_osm_server(http, parse_reason)
        return

    # Overpass can return HTTP 200 with a JSON "remark" instead of map data
    # (for example, timeout or runtime error). Treat it as a failed server.
    if parsed.has("remark"):
        _try_next_osm_server(http, "Overpass: " + str(parsed.get("remark", "ошибка обработки")).substr(0, 180))
        return
    if not parsed.has("elements") or typeof(parsed.get("elements")) != TYPE_ARRAY:
        _try_next_osm_server(http, "в ответе нет списка объектов elements")
        return
    if parsed.elements.is_empty():
        _try_next_osm_server(http, "сервер вернул пустую карту")
        return

    var nodes := {}
    var node_features: Array = []
    for item in parsed.elements:
        if item.get("type", "") == "node":
            nodes[item.get("id", 0)] = Vector2(float(item.get("lon", 0.0)), float(item.get("lat", 0.0)))
            if item.has("tags"):
                node_features.append(item)

    # Remove the offline sample blocks once real OSM data is available; keep the ground.
    for child in map_root.get_children():
        # Keep BOTH the visible ground and its StaticBody collision. Removing the
        # collision when OSM arrives made the vehicle fall through the map.
        if child == fallback_ground or child == player_car or child.name == "Fallback_Ground":
            continue
        if child.name.begins_with("Fallback_") or child.name.begins_with("Sidewalk_") or child.name.begins_with("Lane_") or child.name.begins_with("Building_") or child.name.begins_with("Window") or child.name.begins_with("Floor_Band") or child.name.begins_with("Tree_") or child.name.begins_with("Lamp_"):
            child.queue_free()

    var road_count := 0
    var building_count := 0
    for item in parsed.elements:
        if item.get("type", "") != "way" or not item.has("nodes"):
            continue
        var points: Array[Vector3] = []
        for node_id in item.nodes:
            if nodes.has(node_id):
                points.append(_to_world(nodes[node_id]))
        var tags: Dictionary = item.get("tags", {})
        if tags.has("highway") and points.size() >= 2:
            _make_road(points, str(tags.get("highway", "residential")))
            road_count += 1
        elif tags.has("building") and points.size() >= 4:
            _make_building(points, tags)
            building_count += 1
        elif points.size() >= 4 and (tags.has("leisure") or tags.has("landuse") or tags.has("natural") or tags.has("amenity") or tags.has("man_made")):
            _make_city_area(points, tags)

    for node_feature in node_features:
        _make_mapped_street_object(
            _to_world(Vector2(float(node_feature.get("lon", 0.0)), float(node_feature.get("lat", 0.0)))),
            node_feature.get("tags", {})
        )

    status_label.text = "Грозный • квадрат 1×1 км • дорог: %d • зданий: %d" % [road_count, building_count]
    if street_photo_count >= 0:
        status_label.text += " • уличных фото KartaView: %d" % street_photo_count
    http.queue_free()


func _load_kartaview_data() -> void:
    # KartaView exposes public geotagged street imagery metadata. This checks coverage
    # around the map centre; imagery is not silently copied into the game.
    var http := HTTPRequest.new()
    http.name = "KartaView_Coverage_Request"
    http.timeout = 35.0
    http.accept_gzip = true
    add_child(http)
    http.request_completed.connect(_on_kartaview_loaded.bind(http))
    var url := "https://api.kartaview.org/2.0/photo/?lat=%.5f&lng=%.5f&radius=700&zoomLevel=16&join=sequence&orderBy=id&orderDirection=desc" % [CENTER.y, CENTER.x]
    var err := http.request(url, PackedStringArray(["User-Agent: GroznyCity/1.0"]))
    if err != OK:
        street_photo_count = -1

func _on_kartaview_loaded(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray, http: HTTPRequest) -> void:
    http.queue_free()
    if result != HTTPRequest.RESULT_SUCCESS or code != 200:
        street_photo_count = -1
        return
    var parsed = JSON.parse_string(body.get_string_from_utf8())
    if typeof(parsed) != TYPE_DICTIONARY:
        street_photo_count = -1
        return
    var result_data: Variant = parsed.get("result", {})
    if typeof(result_data) != TYPE_DICTIONARY:
        street_photo_count = -1
        return
    var photos: Variant = result_data.get("data", [])
    if typeof(photos) != TYPE_ARRAY:
        street_photo_count = -1
        return
    street_photo_count = photos.size()
    if status_label != null:
        var coverage_text := "уличных фото KartaView: %d" % street_photo_count
        if street_photo_count == 0:
            coverage_text = "KartaView: фото рядом не найдены"
        status_label.text += " • " + coverage_text

func _to_world(lonlat: Vector2) -> Vector3:
    var x := (lonlat.x - CENTER.x) * DEG_LAT * cos(deg_to_rad(CENTER.y))
    var z := -(lonlat.y - CENTER.y) * DEG_LAT
    return Vector3(x, 0.0, z)


func _make_city_area(points: Array[Vector3], tags: Dictionary) -> void:
    var polygon := PackedVector2Array()
    for point in points:
        var p := Vector2(point.x, point.z)
        if polygon.is_empty() or polygon[polygon.size() - 1].distance_to(p) > 0.05:
            polygon.append(p)
    if polygon.size() > 2 and polygon[0].distance_to(polygon[polygon.size() - 1]) < 0.05:
        polygon.remove_at(polygon.size() - 1)
    if polygon.size() < 3 or absf(_polygon_area(polygon)) < 5.0:
        return
    var feature := str(tags.get("leisure", tags.get("landuse", tags.get("natural", tags.get("amenity", tags.get("man_made", ""))))))
    var area_color := Color(0.20, 0.34, 0.19)
    if feature in ["water", "basin", "reservoir"]:
        area_color = Color(0.12, 0.28, 0.36)
    elif feature in ["parking"]:
        area_color = Color(0.28, 0.29, 0.29)
    elif feature in ["residential", "commercial", "industrial", "construction"]:
        return
    elif feature in ["playground", "pitch"]:
        area_color = Color(0.25, 0.38, 0.22)
    elif feature in ["forest", "wood", "scrub"]:
        area_color = Color(0.13, 0.27, 0.15)
    var indices := Geometry2D.triangulate_polygon(polygon)
    if indices.size() < 3:
        return
    var tool := SurfaceTool.new()
    tool.begin(Mesh.PRIMITIVE_TRIANGLES)
    for i in range(0, indices.size(), 3):
        var a := polygon[indices[i]]
        var b := polygon[indices[i + 1]]
        var c := polygon[indices[i + 2]]
        tool.add_vertex(Vector3(a.x, 0.035, a.y))
        tool.add_vertex(Vector3(b.x, 0.035, b.y))
        tool.add_vertex(Vector3(c.x, 0.035, c.y))
    tool.generate_normals()
    var mesh := tool.commit()
    if mesh == null:
        return
    var area_node := MeshInstance3D.new()
    area_node.name = "OSM_Area_" + feature
    area_node.mesh = mesh
    var material := StandardMaterial3D.new()
    material.albedo_color = area_color
    material.roughness = 1.0
    material.cull_mode = BaseMaterial3D.CULL_DISABLED
    area_node.material_override = material
    map_root.add_child(area_node)


func _make_mapped_street_object(at: Vector3, tags: Dictionary) -> void:
    var kind := str(tags.get("natural", tags.get("highway", tags.get("amenity", tags.get("shop", "")))))
    if kind == "tree":
        var trunk := MeshInstance3D.new()
        var trunk_mesh := CylinderMesh.new()
        trunk_mesh.top_radius = 0.13
        trunk_mesh.bottom_radius = 0.20
        trunk_mesh.height = 2.8
        trunk.mesh = trunk_mesh
        trunk.position = at + Vector3.UP * 1.4
        var trunk_mat := StandardMaterial3D.new()
        trunk_mat.albedo_color = Color(0.30, 0.20, 0.12)
        trunk.material_override = trunk_mat
        map_root.add_child(trunk)
        var crown := MeshInstance3D.new()
        var crown_mesh := SphereMesh.new()
        crown_mesh.radius = 1.45
        crown_mesh.height = 2.9
        crown.mesh = crown_mesh
        crown.position = at + Vector3.UP * 3.45
        var crown_mat := StandardMaterial3D.new()
        crown_mat.albedo_color = Color(0.15, 0.32, 0.17)
        crown.material_override = crown_mat
        map_root.add_child(crown)
    elif kind == "street_lamp":
        var pole := MeshInstance3D.new()
        var pole_mesh := CylinderMesh.new()
        pole_mesh.top_radius = 0.055
        pole_mesh.bottom_radius = 0.085
        pole_mesh.height = 5.8
        pole.mesh = pole_mesh
        pole.position = at + Vector3.UP * 2.9
        var pole_mat := StandardMaterial3D.new()
        pole_mat.albedo_color = Color(0.18, 0.19, 0.20)
        pole.material_override = pole_mat
        map_root.add_child(pole)
        var head := MeshInstance3D.new()
        var head_mesh := BoxMesh.new()
        head_mesh.size = Vector3(0.75, 0.16, 0.28)
        head.mesh = head_mesh
        head.position = at + Vector3(0.28, 5.72, 0.0)
        var head_mat := StandardMaterial3D.new()
        head_mat.albedo_color = Color(0.86, 0.79, 0.59)
        head.material_override = head_mat
        map_root.add_child(head)

func _make_road(points: Array[Vector3], kind: String) -> void:
    var width := 6.0
    if kind in ["motorway", "trunk"]:
        width = 14.0
    elif kind in ["primary"]:
        width = 12.0
    elif kind in ["secondary"]:
        width = 9.0
    elif kind in ["tertiary"]:
        width = 7.5
    elif kind in ["residential", "unclassified", "living_street"]:
        width = 6.0
    elif kind in ["service"]:
        width = 4.5
    elif kind in ["footway", "path", "cycleway", "pedestrian"]:
        width = 2.0

    var surface := SurfaceTool.new()
    surface.begin(Mesh.PRIMITIVE_TRIANGLES)
    for i in range(points.size() - 1):
        var a := points[i]
        var b := points[i + 1]
        var delta := Vector2(b.x - a.x, b.z - a.z)
        if delta.length() < 0.1:
            continue
        var side := Vector3(-delta.y, 0.0, delta.x).normalized() * width * 0.5
        var lift := Vector3.UP * 0.075
        # Double-sided road surface prevents disappearing strips from winding/culling.
        surface.add_vertex(a - side + lift)
        surface.add_vertex(a + side + lift)
        surface.add_vertex(b + side + lift)
        surface.add_vertex(a - side + lift)
        surface.add_vertex(b + side + lift)
        surface.add_vertex(b - side + lift)

    surface.generate_normals()
    var road_mesh := surface.commit()
    if road_mesh == null:
        return
    var road := MeshInstance3D.new()
    road.name = "Road_" + kind
    road.mesh = road_mesh
    var mat := StandardMaterial3D.new()
    mat.albedo_color = Color(0.105, 0.108, 0.112)
    mat.roughness = 1.0
    mat.cull_mode = BaseMaterial3D.CULL_DISABLED
    road.material_override = mat
    map_root.add_child(road)

    if width >= 6.0 and kind not in ["motorway", "trunk"]:
        _make_road_markings(points, width, kind)

func _make_road_markings(points: Array[Vector3], road_width: float, kind: String) -> void:
    # Broken centre line for mapped two-way streets. It follows each real OSM segment.
    var marks := SurfaceTool.new()
    marks.begin(Mesh.PRIMITIVE_TRIANGLES)
    var dash_length := 3.0 if kind in ["primary", "secondary"] else 2.0
    var gap_length := 4.0 if kind in ["primary", "secondary"] else 5.0
    for i in range(points.size() - 1):
        var a := points[i]
        var b := points[i + 1]
        var delta := Vector2(b.x - a.x, b.z - a.z)
        var segment_length := delta.length()
        if segment_length < 2.0:
            continue
        var direction := delta / segment_length
        var side := Vector3(-direction.y, 0.0, direction.x) * 0.075
        var cursor := 0.0
        while cursor < segment_length:
            var finish := minf(cursor + dash_length, segment_length)
            var p0 := a + Vector3(direction.x, 0.0, direction.y) * cursor + Vector3.UP * 0.095
            var p1 := a + Vector3(direction.x, 0.0, direction.y) * finish + Vector3.UP * 0.095
            marks.add_vertex(p0 - side)
            marks.add_vertex(p0 + side)
            marks.add_vertex(p1 + side)
            marks.add_vertex(p0 - side)
            marks.add_vertex(p1 + side)
            marks.add_vertex(p1 - side)
            cursor += dash_length + gap_length
    var mark_mesh := marks.commit()
    if mark_mesh == null:
        return
    var line_node := MeshInstance3D.new()
    line_node.name = "Road_Markings_" + kind
    line_node.mesh = mark_mesh
    var line_mat := StandardMaterial3D.new()
    line_mat.albedo_color = Color(0.82, 0.80, 0.72)
    line_mat.roughness = 0.9
    line_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
    line_node.material_override = line_mat
    map_root.add_child(line_node)

func _make_building(points: Array[Vector3], tags: Dictionary) -> void:
    # Remove a duplicated closing point before triangulating the footprint.
    var footprint := PackedVector2Array()
    for point in points:
        var p := Vector2(point.x, point.z)
        if footprint.is_empty() or footprint[footprint.size() - 1].distance_to(p) > 0.05:
            footprint.append(p)
    if footprint.size() > 2 and footprint[0].distance_to(footprint[footprint.size() - 1]) < 0.05:
        footprint.remove_at(footprint.size() - 1)
    if footprint.size() < 3:
        return

    # OSM measurements are often strings such as "12 m" or "4.5".
    # Parse the numeric part instead of silently turning these values into zero.
    var levels := _parse_osm_number(tags.get("building:levels", 0.0))
    var height := _parse_osm_number(tags.get("height", 0.0))
    if height <= 0.0 and levels > 0.0:
        height = levels * 3.15
    if height <= 0.0:
        var fallback_type := str(tags.get("building", "yes"))
        if fallback_type in ["house", "detached", "bungalow", "cabin"]:
            height = 6.8
        elif fallback_type in ["apartments", "residential", "commercial", "office", "retail"]:
            height = 13.0
        elif fallback_type in ["industrial", "warehouse", "school", "university"]:
            height = 8.5
        else:
            height = 9.5
    if levels > 0.0:
        height = maxf(height, levels * 2.9)
    height = clampf(height, 3.2, 120.0)

    var area := absf(_polygon_area(footprint))
    if area < 8.0 or area > 18000.0:
        return

    # OSM usually maps footprints, not the photographed paint colour. Use building tags
    # when colour is explicitly mapped, otherwise a restrained local material palette.
    var building_type := str(tags.get("building", "yes"))
    # A stronger, varied urban palette; OSM rarely stores exact facade paint colours.
    var colour_seed := int(absf(footprint[0].x * 7.0 + footprint[0].y * 11.0)) % 7
    var house_palette: Array[Color] = [
        Color(0.68, 0.55, 0.40), Color(0.72, 0.64, 0.51),
        Color(0.57, 0.59, 0.57), Color(0.76, 0.70, 0.58),
        Color(0.62, 0.57, 0.50), Color(0.66, 0.65, 0.60),
        Color(0.73, 0.61, 0.48)
    ]
    var commercial_palette: Array[Color] = [
        Color(0.48, 0.53, 0.55), Color(0.56, 0.58, 0.57),
        Color(0.62, 0.58, 0.51), Color(0.43, 0.49, 0.52),
        Color(0.67, 0.64, 0.57), Color(0.52, 0.55, 0.52),
        Color(0.60, 0.56, 0.49)
    ]
    var industrial_palette: Array[Color] = [
        Color(0.43, 0.46, 0.45), Color(0.51, 0.52, 0.48),
        Color(0.57, 0.54, 0.48), Color(0.46, 0.49, 0.50),
        Color(0.55, 0.51, 0.45), Color(0.49, 0.51, 0.49),
        Color(0.59, 0.56, 0.50)
    ]
    var wall_color: Color = house_palette[colour_seed]
    if building_type in ["commercial", "retail", "office", "apartments", "hotel"]:
        wall_color = commercial_palette[colour_seed]
    elif building_type in ["industrial", "warehouse", "farm_auxiliary"]:
        wall_color = industrial_palette[colour_seed]

    # Use additional OSM material tags when local mappers have supplied them.
    # These are deliberately shared material classes, not one unique material per building.
    var wall_material_type := str(tags.get("building:facade:material", tags.get("building:material", ""))).to_lower()
    if wall_material_type in ["brick", "bricks"]:
        wall_color = Color(0.55, 0.34, 0.25)
    elif wall_material_type in ["concrete", "plaster", "render", "stucco"]:
        wall_color = Color(0.67, 0.64, 0.57)
    elif wall_material_type in ["glass", "curtain_wall"]:
        wall_color = Color(0.38, 0.49, 0.53)
    elif wall_material_type in ["metal", "steel", "aluminium"]:
        wall_color = Color(0.48, 0.51, 0.52)
    elif wall_material_type in ["wood", "timber"]:
        wall_color = Color(0.48, 0.35, 0.23)

    var mapped_wall_colour := str(tags.get("building:colour", tags.get("building:color", "")))
    if mapped_wall_colour != "":
        wall_color = Color.from_string(mapped_wall_colour, wall_color)
    var roof_color := Color(0.34, 0.32, 0.29)
    var roof_material_type := str(tags.get("roof:material", "")).to_lower()
    if roof_material_type in ["metal", "steel", "zinc"]:
        roof_color = Color(0.39, 0.42, 0.43)
    elif roof_material_type in ["tile", "terracotta"]:
        roof_color = Color(0.48, 0.27, 0.19)
    elif roof_material_type in ["concrete", "asphalt"]:
        roof_color = Color(0.39, 0.38, 0.35)
    var mapped_roof_colour := str(tags.get("roof:colour", tags.get("roof:color", "")))
    if mapped_roof_colour != "":
        roof_color = Color.from_string(mapped_roof_colour, roof_color)

    var mesh_tool := SurfaceTool.new()
    mesh_tool.begin(Mesh.PRIMITIVE_TRIANGLES)
    # Vertical facade quads follow every edge of the real mapped footprint.
    for i in range(footprint.size()):
        var a2 := footprint[i]
        var b2 := footprint[(i + 1) % footprint.size()]
        var a0 := Vector3(a2.x, 0.0, a2.y)
        var b0 := Vector3(b2.x, 0.0, b2.y)
        var a1 := a0 + Vector3.UP * height
        var b1 := b0 + Vector3.UP * height
        mesh_tool.add_vertex(a0)
        mesh_tool.add_vertex(b0)
        mesh_tool.add_vertex(b1)
        mesh_tool.add_vertex(a0)
        mesh_tool.add_vertex(b1)
        mesh_tool.add_vertex(a1)

    mesh_tool.generate_normals()
    var building_mesh := mesh_tool.commit()
    if building_mesh == null:
        return
    var building := MeshInstance3D.new()
    building.name = "Building_Footprint"
    building.mesh = building_mesh
    var material := StandardMaterial3D.new()
    material.albedo_color = wall_color
    material.roughness = 0.42 if wall_material_type in ["glass", "curtain_wall", "metal", "steel", "aluminium"] else 0.94 if wall_material_type in ["brick", "concrete", "plaster", "render", "stucco"] else 0.82
    material.metallic = 0.45 if wall_material_type in ["metal", "steel", "aluminium"] else 0.0
    material.cull_mode = BaseMaterial3D.CULL_DISABLED
    building.material_override = material
    map_root.add_child(building)
    _add_building_facade_details(footprint, height, colour_seed)

    # Separate roof surface uses mapped roof colour if available, otherwise dark tile/concrete.
    var roof_indices := Geometry2D.triangulate_polygon(footprint)
    if roof_indices.size() >= 3:
        var roof_tool := SurfaceTool.new()
        roof_tool.begin(Mesh.PRIMITIVE_TRIANGLES)
        for i in range(0, roof_indices.size(), 3):
            var p0 := footprint[roof_indices[i]]
            var p1 := footprint[roof_indices[i + 1]]
            var p2 := footprint[roof_indices[i + 2]]
            roof_tool.add_vertex(Vector3(p0.x, height + 0.025, p0.y))
            roof_tool.add_vertex(Vector3(p1.x, height + 0.025, p1.y))
            roof_tool.add_vertex(Vector3(p2.x, height + 0.025, p2.y))
        roof_tool.generate_normals()
        var roof_mesh := roof_tool.commit()
        if roof_mesh != null:
            var roof := MeshInstance3D.new()
            roof.name = "Building_Roof"
            roof.mesh = roof_mesh
            var roof_mat := StandardMaterial3D.new()
            roof_mat.albedo_color = roof_color
            roof_mat.roughness = 0.48 if roof_material_type in ["metal", "steel", "zinc"] else 0.94
            roof_mat.metallic = 0.38 if roof_material_type in ["metal", "steel", "zinc"] else 0.0
            roof_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
            roof.material_override = roof_mat
            map_root.add_child(roof)
    _add_building_windows(footprint, height, building.name)

func _parse_osm_number(value: Variant) -> float:
    var source := str(value).strip_edges()
    var regex := RegEx.new()
    regex.compile("[-+]?[0-9]+([.,][0-9]+)?")
    var found := regex.search(source)
    if found == null:
        return 0.0
    return found.get_string().replace(",", ".").to_float()


func _add_building_facade_details(footprint: PackedVector2Array, height: float, seed: int) -> void:
    # Thin floor slabs and a parapet break up the plain extruded-block silhouette.
    var details := SurfaceTool.new()
    details.begin(Mesh.PRIMITIVE_TRIANGLES)
    var center := Vector2.ZERO
    for point in footprint:
        center += point
    center /= float(footprint.size())

    for i in range(footprint.size()):
        var a := footprint[i]
        var b := footprint[(i + 1) % footprint.size()]
        var edge := b - a
        if edge.length() < 2.0:
            continue
        var midpoint := (a + b) * 0.5
        var outward := (midpoint - center).normalized()
        var step := 3.15
        var floor_y := step
        while floor_y < height - 1.0:
            var p0 := a + outward * 0.035
            var p1 := b + outward * 0.035
            var low0 := Vector3(p0.x, floor_y, p0.y)
            var low1 := Vector3(p1.x, floor_y, p1.y)
            var high0 := low0 + Vector3.UP * 0.075
            var high1 := low1 + Vector3.UP * 0.075
            details.add_vertex(low0)
            details.add_vertex(low1)
            details.add_vertex(high1)
            details.add_vertex(low0)
            details.add_vertex(high1)
            details.add_vertex(high0)
            floor_y += step

        # A visible roof-edge coping gives flat-roof buildings a finished profile.
        var roof_a := Vector3(a.x, height - 0.12, a.y)
        var roof_b := Vector3(b.x, height - 0.12, b.y)
        var top_a := roof_a + Vector3.UP * 0.22
        var top_b := roof_b + Vector3.UP * 0.22
        details.add_vertex(roof_a)
        details.add_vertex(roof_b)
        details.add_vertex(top_b)
        details.add_vertex(roof_a)
        details.add_vertex(top_b)
        details.add_vertex(top_a)

    var detail_mesh := details.commit()
    if detail_mesh == null:
        return
    var detail_node := MeshInstance3D.new()
    detail_node.name = "Facade_Floor_Bands"
    detail_node.mesh = detail_mesh
    var trim := StandardMaterial3D.new()
    trim.albedo_color = Color(0.37, 0.35, 0.31) if seed % 2 == 0 else Color(0.48, 0.45, 0.39)
    trim.roughness = 0.9
    trim.cull_mode = BaseMaterial3D.CULL_DISABLED
    detail_node.material_override = trim
    map_root.add_child(detail_node)


func _add_building_windows(footprint: PackedVector2Array, height: float, building_name: String) -> void:
    # Combine all windows into one mesh per building to avoid creating hundreds of nodes.
    var windows := SurfaceTool.new()
    windows.begin(Mesh.PRIMITIVE_TRIANGLES)
    var center := Vector2.ZERO
    for point in footprint:
        center += point
    center /= float(footprint.size())

    var floor_count := clampi(int(ceil(height / 3.2)), 1, 20)
    for i in range(footprint.size()):
        var a := footprint[i]
        var b := footprint[(i + 1) % footprint.size()]
        var edge := b - a
        var edge_length := edge.length()
        if edge_length < 2.4:
            continue
        var along := edge.normalized()
        var outward := (Vector2((a.x + b.x) * 0.5, (a.y + b.y) * 0.5) - center).normalized()
        var windows_per_floor := clampi(int(edge_length / 3.8), 1, 8)
        var window_width := minf(1.25, edge_length / float(windows_per_floor) * 0.48)
        for floor_index in range(floor_count):
            var window_y := minf(1.65 + float(floor_index) * 3.1, height - 0.65)
            if window_y < 0.5:
                continue
            for window_index in range(windows_per_floor):
                var t := (float(window_index) + 0.5) / float(windows_per_floor)
                var c2 := a.lerp(b, t) + outward * 0.045
                var half_w := window_width * 0.5
                var half_h := 0.58
                var left := c2 - along * half_w
                var right := c2 + along * half_w
                var p0 := Vector3(left.x, window_y - half_h, left.y)
                var p1 := Vector3(right.x, window_y - half_h, right.y)
                var p2 := Vector3(right.x, window_y + half_h, right.y)
                var p3 := Vector3(left.x, window_y + half_h, left.y)
                windows.add_vertex(p0)
                windows.add_vertex(p1)
                windows.add_vertex(p2)
                windows.add_vertex(p0)
                windows.add_vertex(p2)
                windows.add_vertex(p3)

    windows.generate_normals()
    var window_mesh := windows.commit()
    if window_mesh == null:
        return
    var window_node := MeshInstance3D.new()
    window_node.name = building_name + "_Windows"
    window_node.mesh = window_mesh
    var glass := StandardMaterial3D.new()
    glass.albedo_color = Color(0.075, 0.14, 0.19)
    glass.metallic = 0.12
    glass.roughness = 0.22
    glass.cull_mode = BaseMaterial3D.CULL_DISABLED
    window_node.material_override = glass
    map_root.add_child(window_node)

func _polygon_area(poly: PackedVector2Array) -> float:
    var area := 0.0
    for i in range(poly.size()):
        var a := poly[i]
        var b := poly[(i + 1) % poly.size()]
        area += a.x * b.y - b.x * a.y
    return area * 0.5

func _setup_vehicle() -> void:
    player_car = VehicleBody3D.new()
    player_car.name = "VAZ_2107_Player"
    player_car.mass = 1350.0
    player_car.position = PLAYER_START
    player_car.angular_damp = 7.0
    player_car.linear_damp = 0.18
    player_car.center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
    player_car.center_of_mass = Vector3(0.0, -0.35, 0.0)
    add_child(player_car)

    # Procedural sedan blockout with separate hood, cabin, glass, bumpers and lights.
    _add_car_box(player_car, "Lower_Body", Vector3(1.72, 0.48, 3.95), Vector3(0, 0.42, 0), Color(0.66, 0.055, 0.045), 0.35)
    _add_car_box(player_car, "Hood", Vector3(1.68, 0.22, 1.05), Vector3(0, 0.76, 1.32), Color(0.72, 0.07, 0.055), 0.35)
    _add_car_box(player_car, "Trunk", Vector3(1.66, 0.22, 0.72), Vector3(0, 0.76, -1.52), Color(0.66, 0.055, 0.045), 0.35)
    _add_car_box(player_car, "Cabin", Vector3(1.48, 0.78, 1.82), Vector3(0, 1.02, 0.05), Color(0.62, 0.045, 0.04), 0.25)
    _add_car_box(player_car, "Windshield", Vector3(1.38, 0.58, 0.045), Vector3(0, 1.08, 0.84), Color(0.10, 0.18, 0.22), 0.25)
    _add_car_box(player_car, "Rear_Glass", Vector3(1.36, 0.55, 0.045), Vector3(0, 1.08, -0.94), Color(0.10, 0.18, 0.22), 0.25)
    for side in [-1.0, 1.0]:
        _add_car_box(player_car, "Side_Glass", Vector3(0.045, 0.48, 1.45), Vector3(side * 0.755, 1.12, 0.05), Color(0.09, 0.16, 0.20), 0.2)
        _add_car_box(player_car, "Bumper", Vector3(1.82, 0.16, 0.12), Vector3(0, 0.34, side * 2.0), Color(0.48, 0.49, 0.50), 0.65)
    for side in [-1.0, 1.0]:
        _add_car_box(player_car, "Headlight", Vector3(0.34, 0.20, 0.06), Vector3(side * 0.56, 0.60, 2.0), Color(0.92, 0.88, 0.68), 0.1)
        _add_car_box(player_car, "Tail_Light", Vector3(0.25, 0.23, 0.06), Vector3(side * 0.58, 0.62, -2.0), Color(0.65, 0.025, 0.02), 0.1)

    for x in [-0.91, 0.91]:
        for z in [-1.28, 1.28]:
            var wheel := VehicleWheel3D.new()
            wheel.position = Vector3(x, -0.12, z)
            wheel.wheel_radius = 0.34
            wheel.wheel_rest_length = 0.22
            wheel.suspension_stiffness = 18.0
            wheel.suspension_max_force = 18000.0
            wheel.damping_compression = 0.55
            wheel.damping_relaxation = 0.72
            wheel.wheel_roll_influence = 0.025
            wheel.wheel_friction_slip = 5.0
            wheel.use_as_traction = z < 0.0
            wheel.use_as_steering = z > 0.0
            player_car.add_child(wheel)

            var visual := MeshInstance3D.new()
            var tire := CylinderMesh.new()
            tire.top_radius = 0.34
            tire.bottom_radius = 0.34
            tire.height = 0.22
            visual.mesh = tire
            visual.position = Vector3(x, -0.12, z)
            visual.rotation_degrees.z = 90.0
            var tire_mat := StandardMaterial3D.new()
            tire_mat.albedo_color = Color(0.045, 0.045, 0.048)
            tire_mat.roughness = 1.0
            visual.material_override = tire_mat
            player_car.add_child(visual)

    # Keep the chase camera independent from chassis roll and suspension shake.
    follow_camera = Camera3D.new()
    follow_camera.name = "Stable_Chase_Camera"
    follow_camera.top_level = true
    follow_camera.current = true
    add_child(follow_camera)
    var yaw_basis := Basis(Vector3.UP, player_car.global_rotation.y)
    follow_camera.global_position = player_car.global_position + Vector3(0.0, 4.3, 0.0) + yaw_basis * Vector3(0.0, 0.0, -8.8)
    follow_camera.look_at(player_car.global_position + Vector3(0.0, 0.8, 0.0), Vector3.UP)

func _add_car_box(parent: Node3D, part_name: String, dimensions: Vector3, at: Vector3, color: Color, metal: float) -> void:
    var part := MeshInstance3D.new()
    part.name = part_name
    var mesh := BoxMesh.new()
    mesh.size = dimensions
    part.mesh = mesh
    part.position = at
    var mat := StandardMaterial3D.new()
    mat.albedo_color = color
    mat.metallic = metal
    mat.roughness = 0.38 if metal > 0.2 else 0.7
    part.material_override = mat
    parent.add_child(part)

func _physics_process(_delta: float) -> void:
    if player_car == null:
        return
    var left_input := maxf(Input.get_action_strength("steer_left"), 1.0 if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT) else 0.0)
    var right_input := maxf(Input.get_action_strength("steer_right"), 1.0 if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT) else 0.0)
    var steer := left_input - right_input
    var speed := player_car.linear_velocity.length()
    var steering_limit := lerpf(0.48, 0.18, clampf(speed / 28.0, 0.0, 1.0))
    player_car.steering = move_toward(player_car.steering, steer * steering_limit, _delta * 2.8)
    # VehicleBody3D's MODEL_FRONT is +Z; the hood, steering wheels and camera are aligned to it.
    var gas_input := maxf(Input.get_action_strength("accelerate"), 1.0 if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP) else 0.0)
    var brake_input := maxf(Input.get_action_strength("brake"), 1.0 if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN) or Input.is_key_pressed(KEY_SPACE) else 0.0)
    # Arcade drive fallback: apply force directly to the chassis so the car can
    # accelerate even if VehicleWheel3D raycasts fail to register ground contact.
    player_car.engine_force = 0.0
    player_car.brake = 0.0
    var forward := player_car.global_transform.basis.z.normalized()
    if gas_input > 0.0:
        player_car.apply_central_force(forward * gas_input * 13500.0)
    if brake_input > 0.0:
        var horizontal_velocity := Vector3(player_car.linear_velocity.x, 0.0, player_car.linear_velocity.z)
        if horizontal_velocity.length() > 0.15:
            player_car.apply_central_force(-horizontal_velocity.normalized() * brake_input * 18000.0)
    # Rotate the chassis directly as well; this keeps steering responsive on mobile.
    var forward_speed := player_car.linear_velocity.dot(forward)
    if absf(forward_speed) > 0.5:
        player_car.apply_torque(Vector3.UP * steer * signf(forward_speed) * minf(absf(forward_speed), 12.0) * 220.0)

    # Smooth follow position and keep the horizon level while the car turns.
    if follow_camera != null:
        var yaw_only := Basis(Vector3.UP, player_car.global_rotation.y)
        var camera_target := player_car.global_position + Vector3(0.0, 4.3, 0.0) + yaw_only * Vector3(0.0, 0.0, -8.8)
        var follow_weight := 1.0 - exp(-_delta * 3.2)
        follow_camera.global_position = follow_camera.global_position.lerp(camera_target, follow_weight)
        follow_camera.look_at(player_car.global_position + Vector3(0.0, 0.85, 0.0), Vector3.UP)

func _setup_ui() -> void:
    var layer := CanvasLayer.new()
    add_child(layer)

    # Controls need a Control parent so their anchors are measured against the screen.
    var ui_root := Control.new()
    ui_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    ui_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
    layer.add_child(ui_root)

    var panel := PanelContainer.new()
    panel.anchor_left = 0.02
    panel.anchor_top = 0.025
    panel.anchor_right = 0.62
    panel.anchor_bottom = 0.12
    ui_root.add_child(panel)
    status_label = Label.new()
    status_label.text = "GROZNY CITY • запуск…"
    panel.add_child(status_label)

    var attribution := Label.new()
    attribution.text = "Карта: © OpenStreetMap contributors • Уличные фото: KartaView (CC BY-SA 4.0)"
    attribution.anchor_left = 0.02
    attribution.anchor_top = 0.125
    attribution.anchor_right = 0.62
    attribution.anchor_bottom = 0.17
    attribution.add_theme_font_size_override("font_size", 11)
    ui_root.add_child(attribution)

    var restart_button := Button.new()
    restart_button.text = "↻ ЗАНОВО"
    restart_button.anchor_left = 0.82
    restart_button.anchor_top = 0.025
    restart_button.anchor_right = 0.98
    restart_button.anchor_bottom = 0.12
    restart_button.pressed.connect(_respawn_vehicle)
    ui_root.add_child(restart_button)

    var panoramas_button := Button.new()
    panoramas_button.text = "УЛИЧНЫЕ ФОТО"
    panoramas_button.anchor_left = 0.64
    panoramas_button.anchor_top = 0.14
    panoramas_button.anchor_right = 0.84
    panoramas_button.anchor_bottom = 0.22
    panoramas_button.pressed.connect(func(): OS.shell_open("https://kartaview.org/map/@45.69394,43.31770,16z"))
    ui_root.add_child(panoramas_button)

    # Racing-game layout: steering on the lower left, pedals on the lower right.
    _add_hold_button(ui_root, "◀", "steer_left", 0.025, 0.79, 0.135, 0.97)
    _add_hold_button(ui_root, "▶", "steer_right", 0.145, 0.79, 0.255, 0.97)
    _add_hold_button(ui_root, "ТОРМОЗ", "brake", 0.715, 0.81, 0.835, 0.97)
    _add_hold_button(ui_root, "ГАЗ", "accelerate", 0.85, 0.76, 0.98, 0.97)

func _add_hold_button(parent: Control, caption: String, action: String, left: float, top: float, right: float, bottom: float) -> void:
    var button := Button.new()
    button.text = caption
    button.anchor_left = left
    button.anchor_top = top
    button.anchor_right = right
    button.anchor_bottom = bottom
    button.offset_left = 0.0
    button.offset_top = 0.0
    button.offset_right = 0.0
    button.offset_bottom = 0.0
    button.add_theme_font_size_override("font_size", 22)
    button.button_down.connect(func(): Input.action_press(action))
    button.button_up.connect(func(): Input.action_release(action))
    button.mouse_exited.connect(func():
        if Input.is_action_pressed(action):
            Input.action_release(action)
    )
    parent.add_child(button)

func _unhandled_input(event: InputEvent) -> void:
    if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_R:
        _respawn_vehicle()

func _respawn_vehicle() -> void:
    if player_car == null:
        return
    # Return the car to its initial position and clear accumulated physics.
    player_car.global_transform = Transform3D(Basis.IDENTITY, PLAYER_START)
    player_car.linear_velocity = Vector3.ZERO
    player_car.angular_velocity = Vector3.ZERO
    player_car.steering = 0.0
    player_car.engine_force = 0.0
    player_car.brake = 0.0
    player_car.sleeping = false
