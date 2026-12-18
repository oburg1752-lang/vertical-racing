extends Node3D
## Grozny City: runtime OSM city blockout around Heart of Chechnya.
## Import detailed OSM geometry from Overpass; buildings are extruded from footprints.

const CENTER := Vector2(45.69394, 43.31770) # lon, lat
const RADIUS_M := 2000.0
const OVERPASS := "https://overpass-api.de/api/interpreter"
const DEG_LAT := 111320.0
var map_root: Node3D
var status_label: Label

func _ready() -> void:
    _setup_environment()
    map_root = Node3D.new()
    map_root.name = "OSM_City"
    add_child(map_root)
    _setup_vehicle()
    _setup_ui()
    _load_city_data()

func _setup_environment() -> void:
    var env := WorldEnvironment.new()
    var e := Environment.new()
    e.background_mode = Environment.BG_SKY
    e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
    e.ambient_light_color = Color(0.62, 0.68, 0.76)
    e.ambient_light_energy = 0.8
    e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
    env.environment = e
    add_child(env)
    var sun := DirectionalLight3D.new()
    sun.rotation_degrees = Vector3(-48, -32, 0)
    sun.light_energy = 1.15
    add_child(sun)

func _load_city_data() -> void:
    status_label.text = "Загрузка геоданных OpenStreetMap…"
    var http := HTTPRequest.new()
    http.timeout = 90.0
    add_child(http)
    http.request_completed.connect(_on_osm_loaded)
    var south := CENTER.y - RADIUS_M / DEG_LAT
    var north := CENTER.y + RADIUS_M / DEG_LAT
    var lon_scale := DEG_LAT * cos(deg_to_rad(CENTER.y))
    var west := CENTER.x - RADIUS_M / lon_scale
    var east := CENTER.x + RADIUS_M / lon_scale
    var query := "[out:json][timeout:80];(way[highway](%.7f,%.7f,%.7f,%.7f);way[building](%.7f,%.7f,%.7f,%.7f););out body;>;out skel qt;" % [south, west, north, east, south, west, north, east]
    var url := OVERPASS + "?data=" + query.uri_encode()
    var err := http.request(url)
    if err != OK:
        status_label.text = "Не удалось запросить OSM: " + str(err)

func _on_osm_loaded(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
    if result != HTTPRequest.RESULT_SUCCESS or code != 200:
        status_label.text = "OSM недоступен. Проверьте интернет и перезапустите."
        return
    var parsed = JSON.parse_string(body.get_string_from_utf8())
    if typeof(parsed) != TYPE_DICTIONARY or not parsed.has("elements"):
        status_label.text = "Ошибка формата данных OSM."
        return
    var nodes := {}
    for item in parsed.elements:
        if item.type == "node":
            nodes[item.id] = Vector2(item.lon, item.lat)
    var road_count := 0
    var building_count := 0
    for item in parsed.elements:
        if item.type != "way" or not item.has("nodes"):
            continue
        var points: Array[Vector3] = []
        for node_id in item.nodes:
            if nodes.has(node_id):
                points.append(_to_world(nodes[node_id]))
        if points.size() < 2:
            continue
        var tags: Dictionary = item.get("tags", {})
        if tags.has("highway"):
            _make_road(points, str(tags.get("highway", "residential")))
            road_count += 1
        elif tags.has("building") and points.size() >= 4:
            _make_building(points, tags)
            building_count += 1
    status_label.text = "Грозный: дорог %d | зданий %d | OSM" % [road_count, building_count]

func _to_world(lonlat: Vector2) -> Vector3:
    var x := (lonlat.x - CENTER.x) * DEG_LAT * cos(deg_to_rad(CENTER.y))
    var z := -(lonlat.y - CENTER.y) * DEG_LAT
    return Vector3(x, 0, z)

func _make_road(points: Array[Vector3], kind: String) -> void:
    var width := 7.0
    if kind in ["primary", "secondary", "trunk"]:
        width = 12.0
    elif kind in ["footway", "path", "cycleway"]:
        width = 2.0
    for i in range(points.size() - 1):
        var a := points[i]
        var b := points[i + 1]
        var delta := Vector2(b.x - a.x, b.z - a.z)
        if delta.length() < 0.1:
            continue
        var side := Vector3(-delta.y, 0, delta.x).normalized() * width * 0.5
        var mesh := ArrayMesh.new()
        var arrays := []
        arrays.resize(Mesh.ARRAY_MAX)
        arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([a-side+Vector3.UP*0.04, a+side+Vector3.UP*0.04, b+side+Vector3.UP*0.04, b-side+Vector3.UP*0.04])
        arrays[Mesh.ARRAY_INDEX] = PackedInt32Array([0,1,2,0,2,3])
        mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
        var mi := MeshInstance3D.new()
        mi.mesh = mesh
        var mat := StandardMaterial3D.new()
        mat.albedo_color = Color(0.12,0.13,0.14)
        mi.material_override = mat
        map_root.add_child(mi)

func _make_building(points: Array[Vector3], tags: Dictionary) -> void:
    var height := float(tags.get("height", 8.0))
    if tags.has("building:levels"):
        height = maxf(height, float(tags["building:levels"]) * 3.0)
    height = clampf(height, 3.0, 90.0)
    var center := Vector3.ZERO
    for p in points:
        center += p
    center /= points.size()
    var radius := 0.0
    for p in points:
        radius = maxf(radius, Vector2(p.x-center.x,p.z-center.z).length())
    if radius < 1.5:
        return
    var body := MeshInstance3D.new()
    var box := BoxMesh.new()
    box.size = Vector3(maxf(radius*1.5,4.0), height, maxf(radius*1.5,4.0))
    body.mesh = box
    body.position = center + Vector3.UP * height * 0.5
    var mat := StandardMaterial3D.new()
    mat.albedo_color = Color(0.58,0.56,0.52)
    mat.roughness = 0.92
    body.material_override = mat
    map_root.add_child(body)

func _setup_vehicle() -> void:
    var car := VehicleBody3D.new()
    car.name = "VAZ_2107_Player"
    car.mass = 1050.0
    car.position = Vector3(8, 1.2, 8)
    add_child(car)
    var chassis := MeshInstance3D.new()
    var box := BoxMesh.new()
    box.size = Vector3(1.75, 0.65, 3.9)
    chassis.mesh = box
    chassis.position.y = 0.45
    var paint := StandardMaterial3D.new()
    paint.albedo_color = Color(0.72,0.08,0.06)
    paint.metallic = 0.45
    chassis.material_override = paint
    car.add_child(chassis)
    var camera := Camera3D.new()
    camera.position = Vector3(0, 4.2, 8.5)
    camera.rotation_degrees.x = -18
    camera.current = true
    car.add_child(camera)
    for x in [-0.9, 0.9]:
        for z in [-1.25, 1.25]:
            var wheel := VehicleWheel3D.new()
            wheel.position = Vector3(x, -0.15, z)
            wheel.wheel_radius = 0.34
            wheel.wheel_rest_length = 0.18
            wheel.use_as_traction = true
            wheel.use_as_steering = absf(z) > 1.0 and z > 0
            car.add_child(wheel)
    set_process(true)
    set_meta("player_car", car)

func _process(_delta: float) -> void:
    var car = get_meta("player_car")
    if car == null:
        return
    var steer := Input.get_action_strength("steer_right") - Input.get_action_strength("steer_left")
    car.steering = steer * 0.42
    car.engine_force = Input.get_action_strength("accelerate") * 1800.0
    car.brake = Input.get_action_strength("brake") * 35.0

func _setup_ui() -> void:
    var layer := CanvasLayer.new()
    add_child(layer)
    var panel := PanelContainer.new()
    panel.anchor_left = 0.02
    panel.anchor_top = 0.03
    panel.anchor_right = 0.55
    panel.anchor_bottom = 0.13
    layer.add_child(panel)
    status_label = Label.new()
    status_label.text = "GTA Grozny City — инициализация…"
    panel.add_child(status_label)
    var controls := HBoxContainer.new()
    controls.anchor_left = 0.05
    controls.anchor_top = 0.78
    controls.anchor_right = 0.95
    controls.anchor_bottom = 0.98
    controls.add_theme_constant_override("separation", 20)
    layer.add_child(controls)
    _add_hold_button(controls, "◀", "steer_left")
    _add_hold_button(controls, "▶", "steer_right")
    _add_hold_button(controls, "ГАЗ", "accelerate")
    _add_hold_button(controls, "ТОРМОЗ", "brake")

func _add_hold_button(parent: Control, caption: String, action: String) -> void:
    var button := Button.new()
    button.text = caption
    button.custom_minimum_size = Vector2(110, 82)
    button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    parent.add_child(button)
    button.button_down.connect(func(): Input.action_press(action))
    button.button_up.connect(func(): Input.action_release(action))
