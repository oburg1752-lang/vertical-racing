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
const OSM_CACHE_PATH := "user://grozny_city_osm_cache.json"
const BUNDLED_OSM_PATH := "res://grozny_city_osm_cache.json"

var map_root: Node3D
var status_label: Label
var player_car: VehicleBody3D
var fallback_ground: MeshInstance3D
var follow_camera: Camera3D
var osm_query := ""
var osm_server_index := 0
var cockpit_camera: Camera3D
var camera_mode := 0 # 0 = chase, 1 = cockpit
var camera_look_yaw := 0.0
var camera_look_pitch := 0.0
var camera_touch_index := -1
const CAMERA_TOUCH_SENSITIVITY := 0.006
var traffic_routes: Array = []
var traffic_agents: Array = []
var pedestrian_agents: Array = []
var damage_level := 0
var last_collision_time := -10.0
var engine_playback: AudioStreamGeneratorPlayback
var engine_phase := 0.0
var free_asset_loader: Node
var traffic_car_scene_a: PackedScene
var traffic_car_scene_b: PackedScene
var traffic_bus_scene: PackedScene
var pedestrian_scene: PackedScene

func _ready() -> void:
    _setup_environment()
    map_root = Node3D.new()
    map_root.name = "OSM_City"
    add_child(map_root)
    _setup_vehicle()
    _setup_ui()
    _make_fallback_city()
    InputMap.add_action("reverse")
    free_asset_loader = preload("res://free_asset_loader.gd").new()
    add_child(free_asset_loader)
    free_asset_loader.connect("asset_loaded", Callable(self, "_on_free_asset_loaded"))
    free_asset_loader.call("start")
    _load_city_data()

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
    # Neutral base plane only. Do not invent fake blocks: the visible city must come from OSM.
    var ground_body := StaticBody3D.new()
    ground_body.name = "Fallback_Ground"
    var ground_shape := CollisionShape3D.new()
    var ground_box := BoxShape3D.new()
    ground_box.size = Vector3(1400.0, 0.5, 1400.0)
    ground_shape.shape = ground_box
    ground_shape.position.y = -0.25
    ground_body.add_child(ground_shape)
    map_root.add_child(ground_body)

    var ground := MeshInstance3D.new()
    ground.name = "Fallback_Ground_Visual"
    var ground_mesh := BoxMesh.new()
    ground_mesh.size = Vector3(1400.0, 0.5, 1400.0)
    ground.mesh = ground_mesh
    ground.position.y = -0.25
    var ground_mat := StandardMaterial3D.new()
    ground_mat.albedo_color = Color(0.39, 0.39, 0.36)
    ground_mat.roughness = 1.0
    ground.material_override = ground_mat
    fallback_ground = ground
    map_root.add_child(ground)

    # A continuous safety floor extends beyond the mapped 1 km square.
    # Solid perimeter walls prevent the player vehicle from leaving the playable city.
    var boundary_specs := [
        [Vector3(0.0, 6.0, -510.0), Vector3(1020.0, 12.0, 2.0)],
        [Vector3(0.0, 6.0, 510.0), Vector3(1020.0, 12.0, 2.0)],
        [Vector3(-510.0, 6.0, 0.0), Vector3(2.0, 12.0, 1020.0)],
        [Vector3(510.0, 6.0, 0.0), Vector3(2.0, 12.0, 1020.0)]
    ]
    for spec in boundary_specs:
        var boundary := StaticBody3D.new()
        boundary.name = "Map_Safety_Boundary"
        var boundary_shape := CollisionShape3D.new()
        var boundary_box := BoxShape3D.new()
        boundary_box.size = spec[1]
        boundary_shape.shape = boundary_box
        boundary.add_child(boundary_shape)
        boundary.position = spec[0]
        map_root.add_child(boundary)

    # Vehicle chassis collider.
    var chassis_shape := CollisionShape3D.new()
    var chassis_box := BoxShape3D.new()
    chassis_box.size = Vector3(1.7, 0.55, 3.9)
    chassis_shape.shape = chassis_box
    chassis_shape.position.y = 0.48
    player_car.add_child(chassis_shape)

    _make_mosque_landmark()

func _make_mosque_landmark() -> void:
    # Landmark rebuilt around the published proportions of the real mosque:
    # 16 m central dome diameter; four minarets about 63 m high.
    var mosque := Node3D.new()
    mosque.name = "Heart_of_Chechnya_Accurate"
    map_root.add_child(mosque)

    var travertine := Color(0.78, 0.72, 0.60)
    var ivory := Color(0.91, 0.86, 0.75)
    var trim := Color(0.67, 0.58, 0.43)
    var dome_blue := Color(0.30, 0.40, 0.49)
    var glass := Color(0.055, 0.105, 0.14)
    var gold := Color(0.72, 0.52, 0.22)

    # Main rectangular prayer hall and layered Ottoman roof silhouette.
    _add_car_box(mosque, "Mosque_Main_Hall", Vector3(58, 18, 58), Vector3(0, 9.0, 0), travertine, 0.0)
    _add_car_box(mosque, "Lower_Stone_Base", Vector3(60, 1.2, 60), Vector3(0, 0.65, 0), ivory, 0.0)
    _add_car_box(mosque, "Upper_Cornice", Vector3(59.2, 0.65, 59.2), Vector3(0, 18.1, 0), ivory, 0.0)
    _add_car_box(mosque, "Roof_Parapet", Vector3(54, 0.65, 54), Vector3(0, 18.55, 0), trim, 0.0)

    # Broad central drum and the unmistakable 16 m blue-grey main dome.
    _add_mosque_dome(mosque, Vector3(0, 19.0, 0), 8.0, 13.0, dome_blue, gold)
    # Smaller cascading domes around the central one, not four identical balls.
    _add_mosque_dome(mosque, Vector3(-13.0, 18.7, 0), 4.4, 6.0, dome_blue.lightened(0.08), gold)
    _add_mosque_dome(mosque, Vector3(13.0, 18.7, 0), 4.4, 6.0, dome_blue.lightened(0.08), gold)
    _add_mosque_dome(mosque, Vector3(0, 18.7, -13.0), 4.4, 6.0, dome_blue.lightened(0.08), gold)
    _add_mosque_dome(mosque, Vector3(0, 18.7, 13.0), 4.4, 6.0, dome_blue.lightened(0.08), gold)
    for x in [-21.0, 21.0]:
        for z in [-21.0, 21.0]:
            _add_mosque_dome(mosque, Vector3(x, 18.7, z), 2.5, 3.8, dome_blue, gold)

    # Symmetrical travertine facade: pilasters, recessed dark arched-window panels,
    # repeated bays and horizontal stone mouldings on all four sides.
    for side in range(4):
        for i in range(7):
            var offset := -22.0 + float(i) * 7.33
            var front_pos := Vector3(offset, 0.0, -29.25) if side == 0 else Vector3(offset, 0.0, 29.25) if side == 1 else Vector3(-29.25, 0.0, offset) if side == 2 else Vector3(29.25, 0.0, offset)
            var pilaster := MeshInstance3D.new()
            var pilaster_mesh := BoxMesh.new()
            pilaster_mesh.size = Vector3(0.62, 15.8, 0.72) if side < 2 else Vector3(0.72, 15.8, 0.62)
            pilaster.mesh = pilaster_mesh
            pilaster.position = front_pos + Vector3.UP * 9.0
            var stone_mat := StandardMaterial3D.new()
            stone_mat.albedo_color = ivory
            stone_mat.roughness = 0.82
            pilaster.material_override = stone_mat
            mosque.add_child(pilaster)

            var window := MeshInstance3D.new()
            var window_mesh := BoxMesh.new()
            window_mesh.size = Vector3(2.35, 6.2, 0.16) if side < 2 else Vector3(0.16, 6.2, 2.35)
            window.mesh = window_mesh
            window.position = front_pos + Vector3.UP * 9.3 + (Vector3(0, 0, -0.10) if side == 0 else Vector3(0, 0, 0.10) if side == 1 else Vector3(-0.10, 0, 0) if side == 2 else Vector3(0.10, 0, 0))
            var glass_mat := StandardMaterial3D.new()
            glass_mat.albedo_color = glass
            glass_mat.metallic = 0.12
            glass_mat.roughness = 0.28
            window.material_override = glass_mat
            mosque.add_child(window)

        # Continuous decorative belt and a lower stone course.
        var belt_size := Vector3(58.8, 0.42, 0.42) if side < 2 else Vector3(0.42, 0.42, 58.8)
        var belt_pos := Vector3(0, 15.9, -29.35) if side == 0 else Vector3(0, 15.9, 29.35) if side == 1 else Vector3(-29.35, 15.9, 0) if side == 2 else Vector3(29.35, 15.9, 0)
        _add_car_box(mosque, "Facade_Stone_Belt", belt_size, belt_pos, trim, 0.0)

    # Monumental central entrance with nested portal frames and dark wooden doors.
    _add_car_box(mosque, "Main_Entrance_Outer_Frame", Vector3(13.5, 12.5, 1.1), Vector3(0, 7.1, 29.8), ivory, 0.0)
    _add_car_box(mosque, "Main_Entrance_Recess", Vector3(9.2, 9.5, 0.22), Vector3(0, 5.7, 30.42), Color(0.20, 0.17, 0.13), 0.0)
    _add_car_box(mosque, "Main_Entrance_Door", Vector3(6.6, 8.1, 0.18), Vector3(0, 4.8, 30.58), Color(0.30, 0.22, 0.13), 0.0)
    _add_car_box(mosque, "Portal_Gold_Trim", Vector3(10.0, 0.28, 0.16), Vector3(0, 10.6, 30.68), gold, 0.65)

    # Four slender 63 m Ottoman minarets with three projecting balconies,
    # small balcony supports, tapered upper shafts and pointed crowns.
    for x in [-35.0, 35.0]:
        for z in [-35.0, 35.0]:
            _add_mosque_minaret(mosque, x, z, travertine, gold)

    # Entrance forecourt and low boundary walls.
    _add_car_box(mosque, "Forecourt_Paving", Vector3(82, 0.22, 82), Vector3(0, 0.05, 0), ivory, 0.0)
    for x in [-41.0, 41.0]:
        _add_car_box(mosque, "Courtyard_Wall", Vector3(0.5, 1.0, 82), Vector3(x, 0.5, 0), ivory, 0.0)
    for z in [-41.0, 41.0]:
        _add_car_box(mosque, "Courtyard_Wall", Vector3(82, 1.0, 0.5), Vector3(0, 0.5, z), ivory, 0.0)

    var mosque_body := StaticBody3D.new()
    mosque_body.name = "Mosque_Collision"
    var hall_collision := CollisionShape3D.new()
    var hall_shape := BoxShape3D.new()
    hall_shape.size = Vector3(58, 18, 58)
    hall_collision.shape = hall_shape
    hall_collision.position = Vector3(0, 9.0, 0)
    mosque_body.add_child(hall_collision)
    mosque.add_child(mosque_body)


func _add_mosque_dome(parent: Node3D, at: Vector3, radius: float, height: float, colour: Color, gold: Color) -> void:
    var drum := MeshInstance3D.new()
    var drum_mesh := CylinderMesh.new()
    drum_mesh.top_radius = radius * 0.78
    drum_mesh.bottom_radius = radius * 0.92
    drum_mesh.height = 2.0
    drum.mesh = drum_mesh
    drum.position = at + Vector3.UP
    var stone := StandardMaterial3D.new()
    stone.albedo_color = Color(0.87, 0.82, 0.72)
    stone.roughness = 0.82
    drum.material_override = stone
    parent.add_child(drum)

    # Ellipsoid dome: its lower half sits inside the roof drum, leaving a smooth cap.
    var dome := MeshInstance3D.new()
    var dome_mesh := SphereMesh.new()
    dome_mesh.radius = radius
    dome_mesh.height = height
    dome.mesh = dome_mesh
    dome.position = at + Vector3.UP * (1.0 + height * 0.5)
    var dome_mat := StandardMaterial3D.new()
    dome_mat.albedo_color = colour
    dome_mat.metallic = 0.10
    dome_mat.roughness = 0.38
    dome.material_override = dome_mat
    parent.add_child(dome)

    var finial := MeshInstance3D.new()
    var finial_mesh := CylinderMesh.new()
    finial_mesh.top_radius = 0.025
    finial_mesh.bottom_radius = maxf(0.12, radius * 0.07)
    finial_mesh.height = maxf(0.8, radius * 0.22)
    finial.mesh = finial_mesh
    finial.position = at + Vector3.UP * (height + 1.8)
    var finial_mat := StandardMaterial3D.new()
    finial_mat.albedo_color = gold
    finial_mat.metallic = 0.72
    finial_mat.roughness = 0.25
    finial.material_override = finial_mat
    parent.add_child(finial)


func _add_mosque_minaret(parent: Node3D, x: float, z: float, stone: Color, gold: Color) -> void:
    var stone_mat := StandardMaterial3D.new()
    stone_mat.albedo_color = stone
    stone_mat.roughness = 0.72

    # Lower base, long narrow shaft and a slightly tapered upper lantern section.
    var base := MeshInstance3D.new()
    var base_mesh := CylinderMesh.new()
    base_mesh.top_radius = 1.05
    base_mesh.bottom_radius = 1.75
    base_mesh.height = 5.0
    base.mesh = base_mesh
    base.position = Vector3(x, 2.5, z)
    base.material_override = stone_mat
    parent.add_child(base)

    var shaft := MeshInstance3D.new()
    var shaft_mesh := CylinderMesh.new()
    shaft_mesh.top_radius = 0.48
    shaft_mesh.bottom_radius = 0.88
    shaft_mesh.height = 43.0
    shaft.mesh = shaft_mesh
    shaft.position = Vector3(x, 26.5, z)
    shaft.material_override = stone_mat
    parent.add_child(shaft)

    for level in [16.0, 32.0, 46.0]:
        var balcony := MeshInstance3D.new()
        var balcony_mesh := CylinderMesh.new()
        balcony_mesh.top_radius = 1.65
        balcony_mesh.bottom_radius = 1.48
        balcony_mesh.height = 0.48
        balcony.mesh = balcony_mesh
        balcony.position = Vector3(x, level, z)
        balcony.material_override = stone_mat
        parent.add_child(balcony)

        # Fine balustrade ring and evenly spaced stone balusters.
        var rail := MeshInstance3D.new()
        var rail_mesh := CylinderMesh.new()
        rail_mesh.top_radius = 1.55
        rail_mesh.bottom_radius = 1.55
        rail_mesh.height = 0.12
        rail.mesh = rail_mesh
        rail.position = Vector3(x, level + 0.72, z)
        var rail_mat := StandardMaterial3D.new()
        rail_mat.albedo_color = gold
        rail_mat.metallic = 0.35
        rail.material_override = rail_mat
        parent.add_child(rail)
        for j in range(12):
            var angle := TAU * float(j) / 12.0
            var baluster := MeshInstance3D.new()
            var baluster_mesh := CylinderMesh.new()
            baluster_mesh.top_radius = 0.045
            baluster_mesh.bottom_radius = 0.065
            baluster_mesh.height = 0.55
            baluster.mesh = baluster_mesh
            baluster.position = Vector3(x + cos(angle) * 1.48, level + 0.38, z + sin(angle) * 1.48)
            baluster.material_override = stone_mat
            parent.add_child(baluster)

    var upper := MeshInstance3D.new()
    var upper_mesh := CylinderMesh.new()
    upper_mesh.top_radius = 0.16
    upper_mesh.bottom_radius = 0.52
    upper_mesh.height = 7.0
    upper.mesh = upper_mesh
    upper.position = Vector3(x, 52.5, z)
    upper.material_override = stone_mat
    parent.add_child(upper)

    var spire := MeshInstance3D.new()
    var spire_mesh := CylinderMesh.new()
    spire_mesh.top_radius = 0.015
    spire_mesh.bottom_radius = 0.34
    spire_mesh.height = 5.0
    spire.mesh = spire_mesh
    spire.position = Vector3(x, 58.5, z)
    var spire_mat := StandardMaterial3D.new()
    spire_mat.albedo_color = Color(0.17, 0.24, 0.31)
    spire.material_override = spire_mat
    parent.add_child(spire)

    var finial := MeshInstance3D.new()
    var finial_mesh := SphereMesh.new()
    finial_mesh.radius = 0.24
    finial_mesh.height = 0.55
    finial.mesh = finial_mesh
    finial.position = Vector3(x, 61.5, z)
    var finial_mat := StandardMaterial3D.new()
    finial_mat.albedo_color = gold
    finial_mat.metallic = 0.78
    finial.material_override = finial_mat
    parent.add_child(finial)

    var tower_body := StaticBody3D.new()
    var tower_collision := CollisionShape3D.new()
    var tower_shape := CylinderShape3D.new()
    tower_shape.radius = 1.25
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
    # Use the saved city immediately. Do not contact Overpass on every launch.
    # Prefer the OSM data bundled with the project for fully offline first launch.
    if FileAccess.file_exists(BUNDLED_OSM_PATH):
        var bundled_file := FileAccess.open(BUNDLED_OSM_PATH, FileAccess.READ)
        if bundled_file != null:
            var bundled_data = JSON.parse_string(bundled_file.get_as_text())
            bundled_file.close()
            if typeof(bundled_data) == TYPE_DICTIONARY and _apply_osm_data(bundled_data):
                status_label.text = "ГРОЗНЫЙ  •  встроенная офлайн-карта загружена"
                return
    if FileAccess.file_exists(OSM_CACHE_PATH):
        var cache_file := FileAccess.open(OSM_CACHE_PATH, FileAccess.READ)
        if cache_file != null:
            var cached_data = JSON.parse_string(cache_file.get_as_text())
            cache_file.close()
            if typeof(cached_data) == TYPE_DICTIONARY and _apply_osm_data(cached_data):
                status_label.text = "ГРОЗНЫЙ  •  локальная карта загружена"
                return
    status_label.text = "Загрузка карты Грозного: подключение к OSM…"
    var south := CENTER.y - MAP_HALF_SIZE_M / DEG_LAT
    var north := CENTER.y + MAP_HALF_SIZE_M / DEG_LAT
    var lon_scale := DEG_LAT * cos(deg_to_rad(CENTER.y))
    var west := CENTER.x - MAP_HALF_SIZE_M / lon_scale
    var east := CENTER.x + MAP_HALF_SIZE_M / lon_scale
    # Keep the query focused on drivable streets, building footprints and essential green features.
    # This is much lighter than requesting every amenity/shop polygon in the same response.
    osm_query = "[out:json][timeout:180];(way[highway](%.7f,%.7f,%.7f,%.7f);way[building](%.7f,%.7f,%.7f,%.7f);way[leisure](%.7f,%.7f,%.7f,%.7f);way[landuse](%.7f,%.7f,%.7f,%.7f);way[natural](%.7f,%.7f,%.7f,%.7f);node[highway=street_lamp](%.7f,%.7f,%.7f,%.7f);node[natural=tree](%.7f,%.7f,%.7f,%.7f););out body;>;out skel qt;" % [south, west, north, east, south, west, north, east, south, west, north, east, south, west, north, east, south, west, north, east, south, west, north, east, south, west, north, east]
    osm_server_index = 0
    var http := HTTPRequest.new()
    http.name = "OSM_HTTP_Request"
    http.timeout = 210.0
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
        status_label.text = "Пробую резервный сервер карты…"
        _request_osm_server(http)
        return

    # Once a map has been downloaded successfully, keep a local copy for offline starts.
    if FileAccess.file_exists(OSM_CACHE_PATH):
        var cache_file := FileAccess.open(OSM_CACHE_PATH, FileAccess.READ)
        if cache_file != null:
            var cached_data = JSON.parse_string(cache_file.get_as_text())
            cache_file.close()
            if typeof(cached_data) == TYPE_DICTIONARY and _apply_osm_data(cached_data):
                status_label.text = "ГРОЗНЫЙ  •  сохранённая карта загружена"
                http.queue_free()
                return

    status_label.text = "Карта не загрузилась: " + reason.substr(0, 90) + ". Проверьте интернет."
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
        _try_next_osm_server(http, "сервер вернул некорректный JSON")
        return
    if parsed.has("remark"):
        _try_next_osm_server(http, "Overpass сообщил об ошибке")
        return
    if not parsed.has("elements") or typeof(parsed.get("elements")) != TYPE_ARRAY:
        _try_next_osm_server(http, "в ответе нет объектов карты")
        return
    if not _apply_osm_data(parsed):
        _try_next_osm_server(http, "в ответе нет дорог и контуров зданий")
        return

    # Cache only a validated OSM response. It is stored inside the app's user data folder.
    var cache_file := FileAccess.open(OSM_CACHE_PATH, FileAccess.WRITE)
    if cache_file != null:
        cache_file.store_string(response_text)
        cache_file.close()
    http.queue_free()


func _apply_osm_data(parsed: Dictionary) -> bool:
    var elements: Array = parsed.get("elements", [])
    var mapped_ways := 0
    for candidate in elements:
        if candidate.get("type", "") == "way":
            var candidate_tags: Dictionary = candidate.get("tags", {})
            if candidate_tags.has("highway") or candidate_tags.has("building"):
                mapped_ways += 1
    if mapped_ways == 0:
        return false

    featured_building_count = 0
    traffic_routes.clear()
    var nodes := {}
    var node_features: Array = []
    for item in elements:
        if item.get("type", "") == "node":
            nodes[item.get("id", 0)] = Vector2(float(item.get("lon", 0.0)), float(item.get("lat", 0.0)))
            if item.has("tags"):
                node_features.append(item)

    # Clear previous generated OSM geometry before rebuilding from a newer response.
    for child in map_root.get_children():
        if child == fallback_ground or child == player_car or child.name == "Fallback_Ground":
            continue
        if child.name.begins_with("Road_") or child.name.begins_with("OSM_") or child.name.begins_with("Building_") or child.name.begins_with("Facade_") or child.name.begins_with("Floor_Band") or child.name.begins_with("Window") or child.name.begins_with("GRZ-"):
            child.queue_free()

    var road_count := 0
    var building_count := 0
    for item in elements:
        if item.get("type", "") != "way" or not item.has("nodes"):
            continue
        var points: Array[Vector3] = []
        # Overpass responses normally contain node IDs plus separate node elements.
        # The user's exported OSM JSON also contains a complete "geometry" array on
        # each way; use it directly so an offline export renders even when its
        # referenced nodes are not repeated as standalone elements.
        if item.has("geometry") and item.geometry is Array:
            for coordinate in item.geometry:
                points.append(_to_world(Vector2(float(coordinate.get("lon", 0.0)), float(coordinate.get("lat", 0.0)))))
        else:
            for node_id in item.get("nodes", []):
                if nodes.has(node_id):
                    points.append(_to_world(nodes[node_id]))
        var inside_map := false
        for map_point in points:
            if absf(map_point.x) <= MAP_HALF_SIZE_M and absf(map_point.z) <= MAP_HALF_SIZE_M:
                inside_map = true
                break
        if not inside_map:
            continue
        var tags: Dictionary = item.get("tags", {})
        if tags.has("highway") and points.size() >= 2:
            _make_road(points, str(tags.get("highway", "residential")))
            road_count += 1
        elif tags.has("building") and points.size() >= 4:
            _make_building(points, tags, int(item.get("id", 0)))
            building_count += 1
        elif points.size() >= 4 and (tags.has("leisure") or tags.has("landuse") or tags.has("natural")):
            _make_city_area(points, tags)

    for node_feature in node_features:
        _make_mapped_street_object(
            _to_world(Vector2(float(node_feature.get("lon", 0.0)), float(node_feature.get("lat", 0.0)))),
            node_feature.get("tags", {})
        )

    status_label.text = "ГРОЗНЫЙ  •  улиц: %d  •  зданий: %d" % [road_count, building_count]
    _spawn_city_life()
    return road_count > 0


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
        trunk.name = "OSM_Tree_Trunk"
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
        crown.name = "OSM_Tree_Crown"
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
        pole.name = "OSM_Street_Lamp_Pole"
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
        head.name = "OSM_Street_Lamp_Head"
        var head_mesh := BoxMesh.new()
        head_mesh.size = Vector3(0.75, 0.16, 0.28)
        head.mesh = head_mesh
        head.position = at + Vector3(0.28, 5.72, 0.0)
        var head_mat := StandardMaterial3D.new()
        head_mat.albedo_color = Color(0.86, 0.79, 0.59)
        head.material_override = head_mat
        map_root.add_child(head)
    elif kind in ["bus_stop", "platform"] or str(tags.get("highway", "")) == "bus_stop":
        # Simple covered bus shelter with seat, glass side panels and route sign.
        _street_box("OSM_Bus_Stop_Roof", at + Vector3.UP * 2.55, Vector3(4.2, 0.16, 1.65), Color(0.20, 0.23, 0.24))
        _street_box("OSM_Bus_Stop_Back_Glass", at + Vector3(0.0, 1.45, -0.72), Vector3(3.9, 1.9, 0.07), Color(0.32, 0.48, 0.51))
        _street_box("OSM_Bus_Stop_Side_Glass", at + Vector3(-2.0, 1.40, 0.0), Vector3(0.07, 1.8, 1.35), Color(0.34, 0.49, 0.51))
        _street_box("OSM_Bus_Stop_Bench", at + Vector3(0.0, 0.62, -0.35), Vector3(2.7, 0.14, 0.48), Color(0.34, 0.27, 0.19))
        for x in [-1.9, 1.9]:
            _street_box("OSM_Bus_Stop_Support", at + Vector3(x, 1.30, 0.72), Vector3(0.10, 2.6, 0.10), Color(0.18, 0.20, 0.21))
        _street_box("OSM_Bus_Stop_Sign", at + Vector3(2.45, 2.25, 0.0), Vector3(0.55, 0.8, 0.10), Color(0.12, 0.31, 0.49))
    elif kind == "traffic_signals":
        _street_cylinder("OSM_Traffic_Light_Pole", at + Vector3.UP * 2.8, 5.6, 0.09, Color(0.16, 0.17, 0.18))
        _street_box("OSM_Traffic_Light_Housing", at + Vector3(0.0, 5.05, 0.28), Vector3(0.42, 1.15, 0.30), Color(0.09, 0.10, 0.10))
        _street_box("OSM_Traffic_Light_Red", at + Vector3(0.0, 5.38, 0.45), Vector3(0.20, 0.20, 0.06), Color(0.88, 0.08, 0.045))
        _street_box("OSM_Traffic_Light_Amber", at + Vector3(0.0, 5.05, 0.45), Vector3(0.20, 0.20, 0.06), Color(0.95, 0.58, 0.06))
        _street_box("OSM_Traffic_Light_Green", at + Vector3(0.0, 4.72, 0.45), Vector3(0.20, 0.20, 0.06), Color(0.08, 0.62, 0.19))
    elif kind == "bench":
        _street_box("OSM_Bench_Seat", at + Vector3.UP * 0.52, Vector3(1.8, 0.12, 0.48), Color(0.38, 0.28, 0.18))
        _street_box("OSM_Bench_Back", at + Vector3(0.0, 0.95, -0.20), Vector3(1.8, 0.72, 0.10), Color(0.39, 0.29, 0.19))
        for x in [-0.72, 0.72]:
            _street_box("OSM_Bench_Leg", at + Vector3(x, 0.25, 0.0), Vector3(0.09, 0.5, 0.10), Color(0.18, 0.19, 0.19))
    elif kind in ["waste_basket", "waste_disposal"]:
        _street_cylinder("OSM_Public_Bin", at + Vector3.UP * 0.55, 1.1, 0.28, Color(0.20, 0.27, 0.25))

func _street_box(object_name: String, at: Vector3, dimensions: Vector3, color: Color) -> MeshInstance3D:
    var node := MeshInstance3D.new()
    node.name = object_name
    var box := BoxMesh.new()
    box.size = dimensions
    node.mesh = box
    node.position = at
    var material := StandardMaterial3D.new()
    material.albedo_color = color
    material.roughness = 0.82
    node.material_override = material
    map_root.add_child(node)
    return node


func _street_cylinder(object_name: String, at: Vector3, height: float, radius: float, color: Color) -> MeshInstance3D:
    var node := MeshInstance3D.new()
    node.name = object_name
    var cylinder := CylinderMesh.new()
    cylinder.top_radius = radius
    cylinder.bottom_radius = radius
    cylinder.height = height
    node.mesh = cylinder
    node.position = at
    var material := StandardMaterial3D.new()
    material.albedo_color = color
    material.roughness = 0.8
    node.material_override = material
    map_root.add_child(node)
    return node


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

    if width >= 6.0 and points.size() >= 2:
        traffic_routes.append(points.duplicate())
    var surface := SurfaceTool.new()
    surface.begin(Mesh.PRIMITIVE_TRIANGLES)
    for i in range(points.size() - 1):
        var a := points[i]
        var b := points[i + 1]
        var delta := Vector2(b.x - a.x, b.z - a.z)
        if delta.length() < 0.1:
            continue
        var side := Vector3(-delta.y, 0.0, delta.x).normalized() * width * 0.5
        var lift := Vector3.UP * 0.015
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

    if width >= 6.0:
        _make_roadside_details(points, width, kind)
    if width >= 6.0 and kind not in ["motorway", "trunk"]:
        _make_road_markings(points, width, kind)

func _make_roadside_details(points: Array[Vector3], road_width: float, kind: String) -> void:
    # Raised-looking concrete pedestrian strips on both sides of mapped city roads.
    var sidewalk_tool := SurfaceTool.new()
    sidewalk_tool.begin(Mesh.PRIMITIVE_TRIANGLES)
    var curb_tool := SurfaceTool.new()
    curb_tool.begin(Mesh.PRIMITIVE_TRIANGLES)
    var half_width := road_width * 0.5
    for i in range(points.size() - 1):
        var a := points[i]
        var b := points[i + 1]
        var delta := Vector2(b.x - a.x, b.z - a.z)
        if delta.length() < 1.5:
            continue
        var direction := delta.normalized()
        var side := Vector2(-direction.y, direction.x)
        for sign in [-1.0, 1.0]:
            var inner_a := Vector3(a.x + side.x * half_width * sign, 0.075, a.z + side.y * half_width * sign)
            var inner_b := Vector3(b.x + side.x * half_width * sign, 0.075, b.z + side.y * half_width * sign)
            var outer_a := Vector3(a.x + side.x * (half_width + 1.65) * sign, 0.075, a.z + side.y * (half_width + 1.65) * sign)
            var outer_b := Vector3(b.x + side.x * (half_width + 1.65) * sign, 0.075, b.z + side.y * (half_width + 1.65) * sign)
            _add_quad_to_tool(sidewalk_tool, inner_a, inner_b, outer_b, outer_a)
            var curb_inner_a := inner_a + Vector3.UP * 0.12
            var curb_inner_b := inner_b + Vector3.UP * 0.12
            var curb_outer_a := inner_a + Vector3(side.x * 0.18 * sign, 0.12, side.y * 0.18 * sign)
            var curb_outer_b := inner_b + Vector3(side.x * 0.18 * sign, 0.12, side.y * 0.18 * sign)
            _add_quad_to_tool(curb_tool, inner_a, inner_b, curb_inner_b, curb_inner_a)
            _add_quad_to_tool(curb_tool, curb_inner_a, curb_inner_b, curb_outer_b, curb_outer_a)

    var sidewalk_mesh := sidewalk_tool.commit()
    if sidewalk_mesh != null:
        var sidewalk := MeshInstance3D.new()
        sidewalk.name = "Road_Sidewalk_" + kind
        sidewalk.mesh = sidewalk_mesh
        var sidewalk_mat := StandardMaterial3D.new()
        sidewalk_mat.albedo_color = Color(0.43, 0.43, 0.40)
        sidewalk_mat.roughness = 1.0
        sidewalk_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
        sidewalk.material_override = sidewalk_mat
        map_root.add_child(sidewalk)

    var curb_mesh := curb_tool.commit()
    if curb_mesh != null:
        var curb := MeshInstance3D.new()
        curb.name = "Road_Curb_" + kind
        curb.mesh = curb_mesh
        var curb_mat := StandardMaterial3D.new()
        curb_mat.albedo_color = Color(0.63, 0.61, 0.55)
        curb_mat.roughness = 0.92
        curb_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
        curb.material_override = curb_mat
        map_root.add_child(curb)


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
        var side := Vector3(-direction.y, 0.0, direction.x) * 0.055
        var cursor := 0.0
        while cursor < segment_length:
            var finish := minf(cursor + dash_length, segment_length)
            var p0 := a + Vector3(direction.x, 0.0, direction.y) * cursor + Vector3.UP * 0.045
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

func _make_building(points: Array[Vector3], tags: Dictionary, osm_id: int) -> void:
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

    # The detailed landmark model replaces the generic OSM extrusion of the mosque.
    var footprint_center := Vector2.ZERO
    for p in footprint:
        footprint_center += p
    footprint_center /= float(footprint.size())
    if footprint_center.length() < 39.0:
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
    # Поднимаем низкую застройку до пяти этажей, сохраняя уже высокие здания.
    height = clampf(maxf(height, 15.0), 15.0, 120.0)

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
    building_registry_count += 1
    var stable_building_id := "GRZ-%07d" % osm_id if osm_id > 0 else "GRZ-%04d" % building_registry_count
    var building := MeshInstance3D.new()
    building.name = stable_building_id
    building.set_meta("building_id", stable_building_id)
    building.set_meta("osm_way_id", osm_id)
    building.set_meta("building_type", building_type)
    building.set_meta("height_m", height)
    building.set_meta("levels_estimated", int(ceil(height / 3.0)))
    building.set_meta("center_x", footprint_center.x)
    building.set_meta("center_z", footprint_center.y)
    building.mesh = building_mesh
    var material := StandardMaterial3D.new()
    material.albedo_color = wall_color
    material.roughness = 0.42 if wall_material_type in ["glass", "curtain_wall", "metal", "steel", "aluminium"] else 0.94 if wall_material_type in ["brick", "concrete", "plaster", "render", "stucco"] else 0.82
    material.metallic = 0.45 if wall_material_type in ["metal", "steel", "aluminium"] else 0.0
    material.cull_mode = BaseMaterial3D.CULL_DISABLED
    building.material_override = material
    map_root.add_child(building)

    # Visible in-world building ID: billboarded above the roof so the player can
    # identify a building by its GRZ number while driving around the city.
    var id_label := Label3D.new()
    id_label.name = stable_building_id + "_Visible_ID"
    id_label.text = stable_building_id
    # Put the ID around the middle of the facade, not on the roof.
    id_label.position = Vector3(footprint_center.x, height * 0.55, footprint_center.y)
    id_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
    id_label.font_size = 104
    id_label.pixel_size = 0.010
    id_label.modulate = Color(1.0, 0.91, 0.48, 1.0)
    id_label.outline_size = 10
    id_label.outline_modulate = Color(0.08, 0.07, 0.05, 1.0)
    id_label.no_depth_test = true
    id_label.shaded = false
    id_label.render_priority = 2
    id_label.visibility_range_begin = 8.0
    id_label.visibility_range_end = 180.0
    id_label.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
    map_root.add_child(id_label)

    _add_building_facade_details(footprint, height, colour_seed, stable_building_id)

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
            roof.name = stable_building_id + "_Roof"
            roof.mesh = roof_mesh
            var roof_mat := StandardMaterial3D.new()
            roof_mat.albedo_color = roof_color
            roof_mat.roughness = 0.48 if roof_material_type in ["metal", "steel", "zinc"] else 0.94
            roof_mat.metallic = 0.38 if roof_material_type in ["metal", "steel", "zinc"] else 0.0
            roof_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
            roof.material_override = roof_mat
            map_root.add_child(roof)
    _add_building_windows(footprint, height, building.name)
    if building_type in ["commercial", "retail", "office", "hotel"]:
        _add_commercial_storefronts(footprint, height, building.name)
    if building_type in ["apartments", "residential", "hotel", "office"]:
        _add_building_balconies(footprint, height, building.name)
    _add_rooftop_and_facade_equipment(footprint, height, colour_seed, building.name, building_type)
    _add_featured_building_details(footprint, height, colour_seed)

    # Solid convex collision prevents the car from driving through mapped buildings.
    var collision_points := PackedVector3Array()
    for p in footprint:
        collision_points.append(Vector3(p.x, 0.0, p.y))
        collision_points.append(Vector3(p.x, height, p.y))
    var solid_shape := ConvexPolygonShape3D.new()
    solid_shape.points = collision_points
    var building_body := StaticBody3D.new()
    building_body.name = stable_building_id + "_Collision"
    building_body.set_meta("building_id", stable_building_id)
    var building_collision := CollisionShape3D.new()
    building_collision.shape = solid_shape
    building_body.add_child(building_collision)
    map_root.add_child(building_body)

var featured_building_count := 0
var building_registry_count := 0

func _add_featured_building_details(footprint: PackedVector2Array, height: float, seed: int) -> void:
    if featured_building_count >= 10 or height < 5.0:
        return
    var center := Vector2.ZERO
    for point in footprint:
        center += point
    center /= float(footprint.size())
    if center.length() > 260.0:
        return
    featured_building_count += 1

    # Add a restrained entrance canopy and facade balconies to ten mapped buildings.
    var min_x := footprint[0].x
    var max_x := footprint[0].x
    var min_z := footprint[0].y
    var max_z := footprint[0].y
    for point in footprint:
        min_x = minf(min_x, point.x)
        max_x = maxf(max_x, point.x)
        min_z = minf(min_z, point.y)
        max_z = maxf(max_z, point.y)
    var width := max_x - min_x
    var depth := max_z - min_z
    var facade_z := max_z + 0.12 if absf(center.y - max_z) < absf(center.y - min_z) else min_z - 0.12
    var balcony_count := clampi(int(width / 7.0), 1, 3)
    for i in range(balcony_count):
        var bx := lerpf(min_x + 1.8, max_x - 1.8, (float(i) + 1.0) / (float(balcony_count) + 1.0))
        var balcony := MeshInstance3D.new()
        var balcony_mesh := BoxMesh.new()
        balcony_mesh.size = Vector3(2.2, 0.16, 0.85)
        balcony.mesh = balcony_mesh
        balcony.position = Vector3(bx, minf(height - 1.0, 3.4), facade_z)
        var balcony_mat := StandardMaterial3D.new()
        balcony_mat.albedo_color = Color(0.76, 0.73, 0.66) if seed % 2 == 0 else Color(0.42, 0.44, 0.43)
        balcony_mat.roughness = 0.8
        balcony.material_override = balcony_mat
        map_root.add_child(balcony)
        var rail := MeshInstance3D.new()
        var rail_mesh := BoxMesh.new()
        rail_mesh.size = Vector3(2.2, 0.55, 0.07)
        rail.mesh = rail_mesh
        rail.position = balcony.position + Vector3(0, 0.32, 0.36)
        var rail_mat := StandardMaterial3D.new()
        rail_mat.albedo_color = Color(0.24, 0.25, 0.25)
        rail.material_override = rail_mat
        map_root.add_child(rail)

    var canopy := MeshInstance3D.new()
    var canopy_mesh := BoxMesh.new()
    canopy_mesh.size = Vector3(minf(width * 0.32, 5.0), 0.22, 1.0)
    canopy.mesh = canopy_mesh
    canopy.position = Vector3(center.x, 2.9, facade_z)
    var canopy_mat := StandardMaterial3D.new()
    canopy_mat.albedo_color = Color(0.24, 0.27, 0.29)
    canopy_mat.metallic = 0.22
    canopy.material_override = canopy_mat
    map_root.add_child(canopy)

func _parse_osm_number(value: Variant) -> float:
    var source := str(value).strip_edges()
    var regex := RegEx.new()
    regex.compile("[-+]?[0-9]+([.,][0-9]+)?")
    var found := regex.search(source)
    if found == null:
        return 0.0
    return found.get_string().replace(",", ".").to_float()


func _add_building_facade_details(footprint: PackedVector2Array, height: float, seed: int, building_id: String) -> void:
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
    detail_node.name = building_id + "_Facade_Details"
    detail_node.mesh = detail_mesh
    var trim := StandardMaterial3D.new()
    trim.albedo_color = Color(0.37, 0.35, 0.31) if seed % 2 == 0 else Color(0.48, 0.45, 0.39)
    trim.roughness = 0.9
    trim.cull_mode = BaseMaterial3D.CULL_DISABLED
    detail_node.material_override = trim
    map_root.add_child(detail_node)


func _add_commercial_storefronts(footprint: PackedVector2Array, height: float, building_name: String) -> void:
    # Ground-floor shop glazing and sign fascia, merged into two meshes per building.
    var glass_tool := SurfaceTool.new()
    glass_tool.begin(Mesh.PRIMITIVE_TRIANGLES)
    var trim_tool := SurfaceTool.new()
    trim_tool.begin(Mesh.PRIMITIVE_TRIANGLES)
    var center := Vector2.ZERO
    for point in footprint:
        center += point
    center /= float(footprint.size())

    for i in range(footprint.size()):
        var a := footprint[i]
        var b := footprint[(i + 1) % footprint.size()]
        var edge := b - a
        var length := edge.length()
        if length < 5.0:
            continue
        var along := edge / length
        var outward := ((a + b) * 0.5 - center).normalized()
        var outward_3d := Vector3(outward.x, 0.0, outward.y)
        var segments := clampi(int(length / 2.8), 1, 10)
        var segment_width := length / float(segments)
        for j in range(segments):
            var t0 := (float(j) + 0.10) / float(segments)
            var t1 := (float(j) + 0.90) / float(segments)
            var p0 := a.lerp(b, t0) + outward * 0.065
            var p1 := a.lerp(b, t1) + outward * 0.065
            var is_door := j == segments / 2
            var bottom := 0.12
            var top := 2.35 if not is_door else 2.15
            if is_door:
                bottom = 0.0
            var q0 := Vector3(p0.x, bottom, p0.y)
            var q1 := Vector3(p1.x, bottom, p1.y)
            var q2 := Vector3(p1.x, top, p1.y)
            var q3 := Vector3(p0.x, top, p0.y)
            _add_quad_to_tool(glass_tool, q0, q1, q2, q3)

            # A narrow stone pier separates neighboring shop windows.
            var pier_bottom := Vector3(p1.x, 0.0, p1.y)
            var pier_top := Vector3(p1.x, 2.55, p1.y)
            var pier_end := pier_bottom + Vector3.UP * 2.55
            var pier_width := Vector3(along.x, 0.0, along.y) * 0.075
            _add_quad_to_tool(trim_tool, pier_bottom - pier_width, pier_bottom + pier_width, pier_top + pier_width, pier_top - pier_width)

        # Continuous sign fascia above the glazing, with a projecting canopy lip.
        var fascia_a := Vector3(a.x, 2.48, a.y) + outward_3d * 0.09
        var fascia_b := Vector3(b.x, 2.48, b.y) + outward_3d * 0.09
        var fascia_top_a := fascia_a + Vector3.UP * 0.48
        var fascia_top_b := fascia_b + Vector3.UP * 0.48
        _add_quad_to_tool(trim_tool, fascia_a, fascia_b, fascia_top_b, fascia_top_a)
        var canopy_a := fascia_top_a + outward_3d * 0.16
        var canopy_b := fascia_top_b + outward_3d * 0.16
        _add_quad_to_tool(trim_tool, fascia_top_a, fascia_top_b, canopy_b, canopy_a)

    var glass_mesh := glass_tool.commit()
    if glass_mesh != null:
        var glass_node := MeshInstance3D.new()
        glass_node.name = building_name + "_Shop_Glass"
        glass_node.mesh = glass_mesh
        var glass_mat := StandardMaterial3D.new()
        glass_mat.albedo_color = Color(0.10, 0.22, 0.27)
        glass_mat.metallic = 0.22
        glass_mat.roughness = 0.18
        glass_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
        glass_node.material_override = glass_mat
        map_root.add_child(glass_node)

    var trim_mesh := trim_tool.commit()
    if trim_mesh != null:
        var trim_node := MeshInstance3D.new()
        trim_node.name = building_name + "_Shop_Fascia"
        trim_node.mesh = trim_mesh
        var trim_mat := StandardMaterial3D.new()
        trim_mat.albedo_color = Color(0.28, 0.30, 0.31)
        trim_mat.roughness = 0.78
        trim_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
        trim_node.material_override = trim_mat
        map_root.add_child(trim_node)


func _add_box_to_tool(tool: SurfaceTool, center: Vector3, size: Vector3) -> void:
    var h := size * 0.5
    var p000 := center + Vector3(-h.x, -h.y, -h.z)
    var p001 := center + Vector3(-h.x, -h.y, h.z)
    var p010 := center + Vector3(-h.x, h.y, -h.z)
    var p011 := center + Vector3(-h.x, h.y, h.z)
    var p100 := center + Vector3(h.x, -h.y, -h.z)
    var p101 := center + Vector3(h.x, -h.y, h.z)
    var p110 := center + Vector3(h.x, h.y, -h.z)
    var p111 := center + Vector3(h.x, h.y, h.z)
    _add_quad_to_tool(tool, p000, p001, p011, p010)
    _add_quad_to_tool(tool, p100, p110, p111, p101)
    _add_quad_to_tool(tool, p000, p100, p101, p001)
    _add_quad_to_tool(tool, p010, p011, p111, p110)
    _add_quad_to_tool(tool, p000, p010, p110, p100)
    _add_quad_to_tool(tool, p001, p101, p111, p011)


func _add_rooftop_and_facade_equipment(footprint: PackedVector2Array, height: float, seed: int, building_name: String, building_type: String) -> void:
    # Roof HVAC housings, vents and scattered wall-mounted AC condensers.
    var roof_tool := SurfaceTool.new()
    roof_tool.begin(Mesh.PRIMITIVE_TRIANGLES)
    var ac_tool := SurfaceTool.new()
    ac_tool.begin(Mesh.PRIMITIVE_TRIANGLES)
    var center := Vector2.ZERO
    var min_x := footprint[0].x
    var max_x := footprint[0].x
    var min_z := footprint[0].y
    var max_z := footprint[0].y
    for point in footprint:
        center += point
        min_x = minf(min_x, point.x)
        max_x = maxf(max_x, point.x)
        min_z = minf(min_z, point.y)
        max_z = maxf(max_z, point.y)
    center /= float(footprint.size())
    var span_x := max_x - min_x
    var span_z := max_z - min_z
    var roof_y := height + 0.24

    # Low parapet-safe ventilation blocks and one larger rooftop service unit.
    if span_x > 5.0 and span_z > 5.0:
        var roof_count := 1 + (seed % 3)
        for i in range(roof_count):
            var offset_x := (float(i) - float(roof_count - 1) * 0.5) * minf(3.0, span_x * 0.18)
            var unit_center := Vector3(center.x + offset_x, roof_y + 0.45, center.y)
            _add_box_to_tool(roof_tool, unit_center, Vector3(1.35, 0.9, 1.05))
            # Dark grille panel on the visible side of the ventilation housing.
            _add_box_to_tool(roof_tool, unit_center + Vector3(0.0, 0.0, 0.54), Vector3(0.82, 0.48, 0.035))
        if building_type in ["apartments", "residential", "commercial", "office", "hotel"]:
            var tank_center := Vector3(center.x + span_x * 0.22, roof_y + 0.72, center.y - span_z * 0.18)
            _add_box_to_tool(roof_tool, tank_center, Vector3(1.25, 1.35, 1.25))

    # Condensers are sparse and alternate between facades to avoid visual clutter.
    if height >= 12.0:
        for i in range(footprint.size()):
            var a := footprint[i]
            var b := footprint[(i + 1) % footprint.size()]
            var edge := b - a
            if edge.length() < 8.0:
                continue
            var outward := ((a + b) * 0.5 - center).normalized()
            var along := edge.normalized()
            var outward_3d := Vector3(outward.x, 0.0, outward.y)
            var along_3d := Vector3(along.x, 0.0, along.y)
            var count := mini(3, maxi(1, int(edge.length() / 13.0)))
            for floor_index in range(1, mini(6, int(height / 3.2))):
                if (floor_index + i + seed) % 3 != 0:
                    continue
                for unit_index in range(count):
                    var t := (float(unit_index) + 0.5) / float(count)
                    var p := a.lerp(b, t) + outward * 0.13
                    var ac_center := Vector3(p.x, float(floor_index) * 3.15 + 2.45, p.y) + outward_3d * 0.10
                    _add_box_to_tool(ac_tool, ac_center, Vector3(0.72, 0.42, 0.30))
                    # Small grille ribs across the front of the condenser.
                    for rib in range(3):
                        var rib_center := ac_center + along_3d * (float(rib) - 1.0) * 0.16 + outward_3d * 0.16
                        _add_box_to_tool(ac_tool, rib_center, Vector3(0.035, 0.27, 0.025))

    var roof_mesh := roof_tool.commit()
    if roof_mesh != null:
        var roof_node := MeshInstance3D.new()
        roof_node.name = building_name + "_Roof_Equipment"
        roof_node.mesh = roof_mesh
        var roof_mat := StandardMaterial3D.new()
        roof_mat.albedo_color = Color(0.48, 0.49, 0.47)
        roof_mat.roughness = 0.86
        roof_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
        roof_node.material_override = roof_mat
        map_root.add_child(roof_node)

    var ac_mesh := ac_tool.commit()
    if ac_mesh != null:
        var ac_node := MeshInstance3D.new()
        ac_node.name = building_name + "_Air_Conditioners"
        ac_node.mesh = ac_mesh
        var ac_mat := StandardMaterial3D.new()
        ac_mat.albedo_color = Color(0.72, 0.73, 0.70)
        ac_mat.roughness = 0.72
        ac_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
        ac_node.material_override = ac_mat
        map_root.add_child(ac_node)


func _add_building_balconies(footprint: PackedVector2Array, height: float, building_name: String) -> void:
    # Lightweight combined balcony geometry adds depth to apartment facades without
    # creating a separate physics object for every balcony.
    var balconies := SurfaceTool.new()
    balconies.begin(Mesh.PRIMITIVE_TRIANGLES)
    var center := Vector2.ZERO
    for point in footprint:
        center += point
    center /= float(footprint.size())

    var floor_count := clampi(int(floor(height / 3.2)), 2, 18)
    for i in range(footprint.size()):
        var a := footprint[i]
        var b := footprint[(i + 1) % footprint.size()]
        var edge := b - a
        var edge_length := edge.length()
        if edge_length < 7.0:
            continue
        var along := edge / edge_length
        var outward := ((a + b) * 0.5 - center).normalized()
        var along_3d := Vector3(along.x, 0.0, along.y)
        var outward_3d := Vector3(outward.x, 0.0, outward.y)
        var count := mini(5, maxi(1, int(edge_length / 7.0)))
        for floor_index in range(1, floor_count):
            # Alternate balcony rows so the facade does not look mechanically uniform.
            if (floor_index + i) % 2 != 0:
                continue
            var y := float(floor_index) * 3.15 + 0.35
            if y + 1.2 >= height:
                continue
            for balcony_index in range(count):
                var t := (float(balcony_index) + 0.5) / float(count)
                var half_width := minf(0.9, edge_length / float(count) * 0.30)
                var c := a.lerp(b, t)
                var left := c - along * half_width
                var right := c + along * half_width
                var depth := 0.62
                var back_left := Vector3(left.x, y, left.y) + outward_3d * 0.10
                var back_right := Vector3(right.x, y, right.y) + outward_3d * 0.10
                var front_left := back_left + outward_3d * depth
                var front_right := back_right + outward_3d * depth
                var slab_top := Vector3.UP * 0.10
                _add_quad_to_tool(balconies, back_left, back_right, front_right, front_left)
                _add_quad_to_tool(balconies, back_left + slab_top, front_left + slab_top, front_right + slab_top, back_right + slab_top)

                # Front railing: top rail plus three slim vertical balusters.
                var rail_bottom := Vector3.UP * 0.16
                var rail_top := Vector3.UP * 1.05
                var rail_thickness := 0.045
                var rail_front_left := front_left + rail_bottom
                var rail_front_right := front_right + rail_bottom
                var rail_upper_left := front_left + rail_top
                var rail_upper_right := front_right + rail_top
                _add_quad_to_tool(balconies, rail_upper_left, rail_upper_right, rail_upper_right + Vector3.UP * rail_thickness, rail_upper_left + Vector3.UP * rail_thickness)
                for post_index in range(4):
                    var post_t := float(post_index) / 3.0
                    var post_base := rail_front_left.lerp(rail_front_right, post_t)
                    var post_top := post_base + Vector3.UP * 0.88
                    var post_side := along_3d * 0.035
                    _add_quad_to_tool(balconies, post_base - post_side, post_base + post_side, post_top + post_side, post_top - post_side)

    var balcony_mesh := balconies.commit()
    if balcony_mesh == null:
        return
    var balcony_node := MeshInstance3D.new()
    balcony_node.name = building_name + "_Balconies"
    balcony_node.mesh = balcony_mesh
    var balcony_material := StandardMaterial3D.new()
    balcony_material.albedo_color = Color(0.66, 0.65, 0.61)
    balcony_material.roughness = 0.82
    balcony_material.cull_mode = BaseMaterial3D.CULL_DISABLED
    balcony_node.material_override = balcony_material
    map_root.add_child(balcony_node)


func _add_building_windows(footprint: PackedVector2Array, height: float, building_name: String) -> void:
    # Combine all windows into one mesh per building to avoid creating hundreds of nodes.
    var windows := SurfaceTool.new()
    windows.begin(Mesh.PRIMITIVE_TRIANGLES)
    var frames := SurfaceTool.new()
    frames.begin(Mesh.PRIMITIVE_TRIANGLES)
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

                # Recessed-looking stone frame: convert 2D edge vectors to 3D before combining.
                var along_3d := Vector3(along.x, 0.0, along.y)
                var outward_3d := Vector3(outward.x, 0.0, outward.y)
                var frame_offset := outward_3d * 0.075
                var border := 0.085
                var top_inner_left := p3 + frame_offset
                var top_inner_right := Vector3(right.x, window_y + half_h, right.y) + frame_offset
                var top_outer_left := top_inner_left + Vector3.UP * border
                var top_outer_right := top_inner_right + Vector3.UP * border
                _add_quad_to_tool(frames, top_inner_left, top_inner_right, top_outer_right, top_outer_left)
                var bottom_inner_left := p0 + frame_offset
                var bottom_inner_right := p1 + frame_offset
                var bottom_outer_left := bottom_inner_left - Vector3.UP * border
                var bottom_outer_right := bottom_inner_right - Vector3.UP * border
                _add_quad_to_tool(frames, bottom_outer_left, bottom_outer_right, bottom_inner_right, bottom_inner_left)
                var left_top := p3 + frame_offset
                var left_bottom := p0 + frame_offset
                _add_quad_to_tool(frames, left_top - along_3d * border, left_top, left_bottom, left_bottom - along_3d * border)
                var right_top := top_inner_right
                var right_bottom := p1 + frame_offset
                _add_quad_to_tool(frames, right_top, right_top + along_3d * border, right_bottom + along_3d * border, right_bottom)
                var sill_front_left := bottom_inner_left - Vector3.UP * 0.10 + frame_offset + outward_3d * 0.10
                var sill_front_right := bottom_inner_right - Vector3.UP * 0.10 + frame_offset + outward_3d * 0.10
                _add_quad_to_tool(frames, bottom_inner_left - Vector3.UP * 0.10, bottom_inner_right - Vector3.UP * 0.10, sill_front_right, sill_front_left)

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

    frames.generate_normals()
    var frame_mesh := frames.commit()
    if frame_mesh != null:
        var frame_node := MeshInstance3D.new()
        frame_node.name = building_name + "_Window_Frames"
        frame_node.mesh = frame_mesh
        var frame_mat := StandardMaterial3D.new()
        frame_mat.albedo_color = Color(0.78, 0.73, 0.64)
        frame_mat.roughness = 0.88
        frame_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
        frame_node.material_override = frame_mat
        map_root.add_child(frame_node)

func _add_quad_to_tool(tool: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
    tool.add_vertex(a)
    tool.add_vertex(b)
    tool.add_vertex(c)
    tool.add_vertex(a)
    tool.add_vertex(c)
    tool.add_vertex(d)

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
    player_car.angular_damp = 8.5
    player_car.linear_damp = 0.32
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

    var engine_audio := AudioStreamPlayer3D.new()
    engine_audio.name = "Procedural_Engine_Sound"
    var engine_stream := AudioStreamGenerator.new()
    engine_stream.mix_rate = 22050.0
    engine_stream.buffer_length = 0.18
    engine_audio.stream = engine_stream
    engine_audio.volume_db = -18.0
    engine_audio.unit_size = 8.0
    engine_audio.max_distance = 55.0
    player_car.add_child(engine_audio)
    engine_audio.play()
    engine_playback = engine_audio.get_stream_playback() as AudioStreamGeneratorPlayback

    player_car.contact_monitor = true
    player_car.max_contacts_reported = 8
    player_car.body_entered.connect(_on_player_collision)

    # First-person camera sits behind the windshield, facing the vehicle's +Z direction.
    cockpit_camera = Camera3D.new()
    cockpit_camera.name = "Cockpit_Camera"
    cockpit_camera.position = Vector3(0.0, 1.38, 1.02)
    cockpit_camera.rotation.y = PI
    cockpit_camera.fov = 78.0
    cockpit_camera.current = false
    player_car.add_child(cockpit_camera)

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
    var reverse_input := maxf(Input.get_action_strength("reverse"), 1.0 if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN) else 0.0)
    # Forward and reverse are separate drive directions; no brake button.
    player_car.engine_force = 0.0
    player_car.brake = 0.0
    var forward := player_car.global_transform.basis.z.normalized()
    var signed_speed := player_car.linear_velocity.dot(forward)
    if gas_input > 0.0 and reverse_input <= 0.0 and signed_speed < 36.0:
        player_car.apply_central_force(forward * gas_input * 13500.0)
    elif reverse_input > 0.0 and gas_input <= 0.0 and signed_speed > -12.0:
        player_car.apply_central_force(-forward * reverse_input * 9500.0)
    # Rotate the chassis directly as well; this keeps steering responsive on mobile.
    var forward_speed := player_car.linear_velocity.dot(forward)
    if absf(forward_speed) > 0.5:
        player_car.apply_torque(Vector3.UP * -steer * signf(forward_speed) * minf(absf(forward_speed), 12.0) * 85.0)

    _update_traffic(_delta)
    _update_pedestrians(_delta)

    # Smooth follow position and keep the horizon level while the car turns.
    if follow_camera != null and camera_mode == 0:
        var yaw_only := Basis(Vector3.UP, player_car.global_rotation.y + camera_look_yaw)
        var pitch_offset := Vector3(0.0, sin(camera_look_pitch) * 8.8, -cos(camera_look_pitch) * 8.8)
        var camera_target := player_car.global_position + Vector3(0.0, 4.3, 0.0) + yaw_only * pitch_offset
        var follow_weight := 1.0 - exp(-_delta * 3.2)
        follow_camera.global_position = follow_camera.global_position.lerp(camera_target, follow_weight)
        follow_camera.look_at(player_car.global_position + Vector3(0.0, 0.85, 0.0), Vector3.UP)

func _setup_ui() -> void:
    var layer := CanvasLayer.new()
    add_child(layer)

    var ui_root := Control.new()
    ui_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    ui_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
    layer.add_child(ui_root)

    var panel := PanelContainer.new()
    panel.anchor_left = 0.02
    panel.anchor_top = 0.02
    panel.anchor_right = 0.66
    panel.anchor_bottom = 0.105
    ui_root.add_child(panel)

    status_label = Label.new()
    status_label.text = "ГРОЗНЫЙ • загрузка города…"
    status_label.add_theme_font_size_override("font_size", 15)
    panel.add_child(status_label)

    var attribution := Label.new()
    attribution.text = "© OpenStreetMap contributors"
    attribution.anchor_left = 0.02
    attribution.anchor_top = 0.11
    attribution.anchor_right = 0.42
    attribution.anchor_bottom = 0.145
    attribution.add_theme_font_size_override("font_size", 10)
    ui_root.add_child(attribution)

    var camera_button := Button.new()
    camera_button.text = "КАМЕРА"
    camera_button.anchor_left = 0.77
    camera_button.anchor_top = 0.02
    camera_button.anchor_right = 0.89
    camera_button.anchor_bottom = 0.105
    camera_button.pressed.connect(_toggle_camera)
    ui_root.add_child(camera_button)

    var restart_button := Button.new()
    restart_button.text = "↻"
    restart_button.tooltip_text = "Вернуться к мечети"
    restart_button.anchor_left = 0.91
    restart_button.anchor_top = 0.02
    restart_button.anchor_right = 0.98
    restart_button.anchor_bottom = 0.105
    restart_button.pressed.connect(_respawn_vehicle)
    ui_root.add_child(restart_button)

    # Mobile driving controls.
    _add_hold_button(ui_root, "◀", "steer_left", 0.025, 0.80, 0.135, 0.97)
    _add_hold_button(ui_root, "▶", "steer_right", 0.145, 0.80, 0.255, 0.97)
    _add_hold_button(ui_root, "НАЗАД", "reverse", 0.715, 0.82, 0.835, 0.97)
    _add_hold_button(ui_root, "ГАЗ", "accelerate", 0.85, 0.77, 0.98, 0.97)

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
    # Drag on an empty part of the screen to look around. UI driving buttons
    # consume their own touches, so they do not rotate the camera.
    if event is InputEventScreenTouch:
        if event.pressed:
            camera_touch_index = event.index
        elif event.index == camera_touch_index:
            camera_touch_index = -1
    elif event is InputEventScreenDrag and event.index == camera_touch_index:
        camera_look_yaw = wrapf(camera_look_yaw - event.relative.x * CAMERA_TOUCH_SENSITIVITY, -PI, PI)
        camera_look_pitch = clampf(camera_look_pitch - event.relative.y * CAMERA_TOUCH_SENSITIVITY * 0.75, -0.30, 0.48)
        if cockpit_camera != null:
            cockpit_camera.rotation = Vector3(camera_look_pitch, PI + camera_look_yaw, 0.0)

    if event is InputEventKey and event.pressed and not event.echo:
        if event.keycode == KEY_R:
            _respawn_vehicle()
        elif event.keycode == KEY_C:
            _toggle_camera()





func _process(_delta: float) -> void:
    if engine_playback == null or player_car == null:
        return
    var available := engine_playback.get_frames_available()
    var frame_count := mini(available, 1024)
    if frame_count <= 0:
        return
    var speed := player_car.linear_velocity.length()
    var frequency := 58.0 + minf(speed, 34.0) * 3.4
    var samples := PackedVector2Array()
    samples.resize(frame_count)
    for i in range(frame_count):
        engine_phase += TAU * frequency / 22050.0
        if engine_phase > TAU:
            engine_phase = fmod(engine_phase, TAU)
        var wave := sin(engine_phase) * 0.028 + sin(engine_phase * 2.03) * 0.009
        samples[i] = Vector2(wave, wave)
    engine_playback.push_buffer(samples)

func _on_free_asset_loaded(asset_name: String, packed_scene: PackedScene) -> void:
    match asset_name:
        "traffic_car_a":
            traffic_car_scene_a = packed_scene
        "traffic_car_b":
            traffic_car_scene_b = packed_scene
        "city_bus":
            traffic_bus_scene = packed_scene
        "pedestrian":
            pedestrian_scene = packed_scene
    for agent in traffic_agents:
        var npc: Node3D = agent.get("node")
        if is_instance_valid(npc):
            _apply_traffic_model(npc, bool(agent.get("is_bus", false)), int(agent.get("variant", 0)))
    for person in pedestrian_agents:
        if is_instance_valid(person):
            _apply_pedestrian_model(person)


func _apply_traffic_model(npc: Node3D, is_bus: bool, variant: int) -> void:
    var model_scene: PackedScene
    if is_bus:
        model_scene = traffic_bus_scene
    elif variant % 2 == 0:
        model_scene = traffic_car_scene_a
    else:
        model_scene = traffic_car_scene_b
    if model_scene == null or npc.get_node_or_null("Imported_Model") != null:
        return
    for child in npc.get_children():
        if child is MeshInstance3D and str(child.name).begins_with("Traffic_"):
            child.queue_free()
    var model := model_scene.instantiate() as Node3D
    if model == null:
        return
    model.name = "Imported_Model"
    var bounds_list: Array[AABB] = []
    _collect_visual_bounds(model, Transform3D.IDENTITY, bounds_list)
    if bounds_list.is_empty():
        model.queue_free()
        return
    var bounds := bounds_list[0]
    for i in range(1, bounds_list.size()):
        bounds = bounds.merge(bounds_list[i])
    if bounds.size.x <= 0.001 or bounds.size.y <= 0.001 or bounds.size.z <= 0.001:
        model.queue_free()
        return
    # Fit the downloaded model to vehicle dimensions and place its lowest point on the road.
    var target_width := 2.15 if is_bus else 1.82
    var target_length := 8.0 if is_bus else 4.15
    var model_scale := minf(target_width / bounds.size.x, target_length / bounds.size.z)
    model_scale = minf(model_scale, 2.8 / bounds.size.y)
    model.scale = Vector3.ONE * model_scale
    model.position = Vector3(
        -bounds.get_center().x * model_scale,
        0.035 - bounds.position.y * model_scale,
        -bounds.get_center().z * model_scale
    )
    npc.add_child(model)


func _apply_pedestrian_model(person: Node3D) -> void:
    if pedestrian_scene == null or person.get_node_or_null("Imported_Pedestrian") != null:
        return
    var old_body := person.get_node_or_null("Pedestrian_Body")
    var old_head := person.get_node_or_null("Pedestrian_Head")
    if old_body != null:
        old_body.queue_free()
    if old_head != null:
        old_head.queue_free()
    var model := pedestrian_scene.instantiate() as Node3D
    if model == null:
        return
    model.name = "Imported_Pedestrian"
    var bounds_list: Array[AABB] = []
    _collect_visual_bounds(model, Transform3D.IDENTITY, bounds_list)
    if bounds_list.is_empty():
        model.queue_free()
        return
    var bounds := bounds_list[0]
    for i in range(1, bounds_list.size()):
        bounds = bounds.merge(bounds_list[i])
    if bounds.size.y <= 0.001:
        model.queue_free()
        return
    # Normalize arbitrary GLB pivots: feet touch the ground, not the middle of the mesh.
    var model_scale := 1.72 / bounds.size.y
    model.scale = Vector3.ONE * model_scale
    model.position = Vector3(
        -bounds.get_center().x * model_scale,
        0.015 - bounds.position.y * model_scale,
        -bounds.get_center().z * model_scale
    )
    person.add_child(model)


func _collect_visual_bounds(node: Node, parent_transform: Transform3D, bounds: Array[AABB]) -> void:
    var current_transform := parent_transform
    if node is Node3D:
        current_transform = parent_transform * (node as Node3D).transform
    if node is VisualInstance3D:
        bounds.append(current_transform * (node as VisualInstance3D).get_aabb())
    for child in node.get_children():
        _collect_visual_bounds(child, current_transform, bounds)


func _toggle_camera() -> void:
    camera_mode = 1 - camera_mode
    if cockpit_camera != null:
        cockpit_camera.current = camera_mode == 1
        cockpit_camera.rotation = Vector3(camera_look_pitch, PI + camera_look_yaw, 0.0)
    if follow_camera != null:
        follow_camera.current = camera_mode == 0


func _spawn_city_life() -> void:
    # Clear previous traffic if the OSM data is refreshed.
    for agent in traffic_agents:
        if is_instance_valid(agent.get("node")):
            agent["node"].queue_free()
    traffic_agents.clear()
    for agent in pedestrian_agents:
        if is_instance_valid(agent):
            agent.queue_free()
    pedestrian_agents.clear()

    var usable_routes: Array = []
    for route in traffic_routes:
        if route.size() >= 2 and route[0].distance_to(route[route.size() - 1]) > 45.0:
            usable_routes.append(route)
    var car_colours: Array[Color] = [
        Color(0.78, 0.78, 0.74), Color(0.10, 0.14, 0.18),
        Color(0.08, 0.28, 0.48), Color(0.52, 0.12, 0.08),
        Color(0.72, 0.66, 0.52), Color(0.18, 0.20, 0.18)
    ]
    for i in range(mini(usable_routes.size(), 8)):
        var route: Array = usable_routes[i]
        var npc := Node3D.new()
        npc.name = "Traffic_Car_%02d" % i
        map_root.add_child(npc)
        var is_bus := i % 4 == 3
        if is_bus:
            _add_car_box(npc, "Traffic_Bus_Body", Vector3(2.45, 2.55, 8.2), Vector3(0, 1.35, 0), Color(0.72, 0.70, 0.60), 0.08)
            _add_car_box(npc, "Traffic_Bus_Front_Glass", Vector3(2.1, 0.88, 0.07), Vector3(0, 2.0, 4.13), Color(0.08, 0.15, 0.19), 0.08)
            _add_car_box(npc, "Traffic_Bus_Side_Glass_L", Vector3(0.06, 0.82, 6.2), Vector3(-1.24, 1.95, -0.15), Color(0.08, 0.15, 0.19), 0.08)
            _add_car_box(npc, "Traffic_Bus_Side_Glass_R", Vector3(0.06, 0.82, 6.2), Vector3(1.24, 1.95, -0.15), Color(0.08, 0.15, 0.19), 0.08)
        else:
            _add_car_box(npc, "Traffic_Body", Vector3(1.72, 0.52, 3.75), Vector3(0, 0.48, 0), car_colours[i % car_colours.size()], 0.18)
            _add_car_box(npc, "Traffic_Cabin", Vector3(1.42, 0.68, 1.72), Vector3(0, 1.02, -0.05), Color(0.10, 0.16, 0.19), 0.12)
            _add_car_box(npc, "Traffic_Windshield", Vector3(1.30, 0.48, 0.06), Vector3(0, 1.04, 0.82), Color(0.08, 0.14, 0.17), 0.12)
        _apply_traffic_model(npc, is_bus, i)
        var hit_area := Area3D.new()
        hit_area.name = "Traffic_Hit_Area"
        hit_area.collision_layer = 0
        hit_area.collision_mask = 1
        var hit_shape := CollisionShape3D.new()
        var hit_box := BoxShape3D.new()
        hit_box.size = Vector3(2.8, 3.0, 8.6) if is_bus else Vector3(2.0, 1.6, 4.2)
        hit_shape.shape = hit_box
        hit_shape.position.y = 0.7
        hit_area.add_child(hit_shape)
        hit_area.body_entered.connect(_on_traffic_hit.bind(npc))
        npc.add_child(hit_area)
        var start_index := int(float(route.size() - 1) * float(i + 1) / float(mini(usable_routes.size(), 8) + 1))
        npc.position = route[start_index] + Vector3.UP * 0.05
        traffic_agents.append({
            "node": npc,
            "points": route,
            "index": mini(start_index + 1, route.size() - 1),
            "direction": 1,
            "speed": 4.5 + float(i % 4) * 1.1,
            "is_bus": is_bus,
            "variant": i
        })

    # Pedestrians are placed along the mosque-side blocks and walk short sidewalk loops.
    for i in range(10):
        var person := Node3D.new()
        person.name = "Pedestrian_%02d" % i
        var angle := TAU * float(i) / 10.0
        var radius := 54.0 + float(i % 3) * 5.0
        person.position = Vector3(cos(angle) * radius, 0.0, sin(angle) * radius)
        var body := MeshInstance3D.new()
        body.name = "Pedestrian_Body"
        var capsule := CapsuleMesh.new()
        capsule.radius = 0.28
        capsule.height = 1.55
        body.mesh = capsule
        body.position.y = 0.78
        var person_mat := StandardMaterial3D.new()
        person_mat.albedo_color = [Color(0.18, 0.22, 0.28), Color(0.46, 0.30, 0.20), Color(0.24, 0.34, 0.22), Color(0.55, 0.52, 0.45)][i % 4]
        person_mat.roughness = 0.88
        body.material_override = person_mat
        person.add_child(body)
        var head := MeshInstance3D.new()
        head.name = "Pedestrian_Head"
        var sphere := SphereMesh.new()
        sphere.radius = 0.18
        sphere.height = 0.36
        head.mesh = sphere
        head.position.y = 1.67
        var skin := StandardMaterial3D.new()
        skin.albedo_color = Color(0.62, 0.47, 0.35)
        head.material_override = skin
        person.add_child(head)
        var pedestrian_area := Area3D.new()
        pedestrian_area.collision_layer = 0
        pedestrian_area.collision_mask = 1
        var pedestrian_shape := CollisionShape3D.new()
        var pedestrian_capsule := CapsuleShape3D.new()
        pedestrian_capsule.radius = 0.48
        pedestrian_capsule.height = 1.8
        pedestrian_shape.shape = pedestrian_capsule
        pedestrian_shape.position.y = 0.9
        pedestrian_area.add_child(pedestrian_shape)
        pedestrian_area.body_entered.connect(_on_pedestrian_hit.bind(person))
        person.add_child(pedestrian_area)
        map_root.add_child(person)
        _apply_pedestrian_model(person)
        pedestrian_agents.append(person)


func _update_traffic(delta: float) -> void:
    for agent in traffic_agents:
        var npc: Node3D = agent.get("node")
        if not is_instance_valid(npc):
            continue
        var route: Array = agent.get("points", [])
        if route.size() < 2:
            continue
        var idx: int = int(agent.get("index", 1))
        var direction: int = int(agent.get("direction", 1))
        var target: Vector3 = route[idx]
        var current: Vector3 = npc.global_position
        var flat_target := Vector3(target.x, current.y, target.z)
        var offset := flat_target - current
        if offset.length() < 3.0:
            idx += direction
            if idx >= route.size():
                direction = -1
                idx = route.size() - 2
            elif idx < 0:
                direction = 1
                idx = 1
            target = route[idx]
            offset = Vector3(target.x, current.y, target.z) - current
        if offset.length() > 0.1:
            var travel := offset.normalized()
            npc.global_position = current + travel * float(agent.get("speed", 5.0)) * delta
            npc.rotation.y = atan2(travel.x, travel.z)
        agent["index"] = idx
        agent["direction"] = direction


func _update_pedestrians(delta: float) -> void:
    for i in range(pedestrian_agents.size()):
        var person: Node3D = pedestrian_agents[i]
        if not is_instance_valid(person):
            continue
        var phase := float(Time.get_ticks_msec()) * 0.00022 + float(i) * 0.71
        var radius := 54.0 + float(i % 3) * 5.0
        var target := Vector3(cos(phase) * radius, 0.0, sin(phase) * radius)
        var direction := target - person.position
        if direction.length() > 0.15:
            person.position += direction.normalized() * minf(direction.length(), delta * 1.05)
            person.rotation.y = atan2(direction.x, direction.z)


func _on_player_collision(body: Node) -> void:
    if body == null or body == player_car:
        return
    var speed := player_car.linear_velocity.length()
    if speed < 4.0 or Time.get_ticks_msec() * 0.001 - last_collision_time < 0.7:
        return
    last_collision_time = Time.get_ticks_msec() * 0.001
    _apply_vehicle_damage(speed)


func _on_traffic_hit(body: Node3D, npc: Node3D) -> void:
    if body != player_car or npc == null:
        return
    var speed := player_car.linear_velocity.length()
    if speed < 3.0:
        return
    var away := (player_car.global_position - npc.global_position).normalized()
    player_car.linear_velocity = player_car.linear_velocity * 0.48 + away * minf(speed * 0.25, 5.0)
    _apply_vehicle_damage(speed)




func _on_pedestrian_hit(body: Node3D, person: Node3D) -> void:
    if body != player_car or person == null:
        return
    var speed := player_car.linear_velocity.length()
    if speed < 2.5:
        return
    var away := (person.global_position - player_car.global_position).normalized()
    person.global_position += away * 3.0
    player_car.linear_velocity *= 0.55
    if status_label != null:
        status_label.text = "ГРОЗНЫЙ  •  пешеход отреагировал на столкновение"

func _apply_vehicle_damage(speed: float) -> void:
    if speed < 5.0:
        return
    damage_level = mini(damage_level + 1, 4)
    var hood := player_car.get_node_or_null("Hood") as Node3D
    var bumper := player_car.get_node_or_null("Bumper") as Node3D
    if hood != null:
        hood.position.y = 0.76 - float(damage_level) * 0.035
        hood.rotation.x = float(damage_level) * 0.018
    if bumper != null:
        bumper.position.y = 0.34 - float(damage_level) * 0.025
    player_car.linear_velocity *= 0.72
    if status_label != null:
        status_label.text = "ГРОЗНЫЙ  •  повреждения: %d/4" % damage_level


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
    damage_level = 0
    var hood := player_car.get_node_or_null("Hood") as Node3D
    if hood != null:
        hood.position = Vector3(0, 0.76, 1.32)
        hood.rotation = Vector3.ZERO
    var bumper := player_car.get_node_or_null("Bumper") as Node3D
    if bumper != null:
        bumper.position.y = 0.34
    if cockpit_camera != null:
        cockpit_camera.current = camera_mode == 1
    if follow_camera != null:
        follow_camera.current = camera_mode == 0
