extends Node3D

# OBURG1752: CITY RUSH — a fresh mobile-friendly 3D arcade racing game.
const TRACK_RADIUS := 112.0
const TRACK_WIDTH := 24.0
const TRACK_SEGMENTS := 120
const LAPS_TO_WIN := 3
const MAX_SPEED := 33.3 # 120 km/h in real-world units
const ACCELERATION := 8.5
const BRAKE_POWER := 16.0

var car: Node3D
var car_body: Node3D
var camera: Camera3D
var speed := 0.0
var steer := 0.0
var throttle := false
var braking := false
var steer_left := false
var steer_right := false
var nitro_pressed := false
var nitro := 100.0
var lap := 1
var race_time := 0.0
var best_lap := 0.0
var lap_started := 0.0
var last_angle := 0.0
var race_finished := false
var camera_close := false
var hud_speed: Label
var hud_gear: Label
var hud_lap: Label
var hud_time: Label
var hud_message: Label
var hud_nitro: ProgressBar
var opponents: Array[Dictionary] = []
var road_material: StandardMaterial3D
var barrier_material: StandardMaterial3D

func _ready() -> void:
    _setup_environment()
    _build_mayrtup_world()
    _build_player()
    _build_camera()
    _build_hud()
    _show_message("MAYRTUP  •  FREE DRIVE")
    set_physics_process(true)

func _setup_environment() -> void:
    var world := WorldEnvironment.new()
    var env := Environment.new()
    env.background_mode = Environment.BG_SKY
    var sky := Sky.new()
    var sky_mat := ProceduralSkyMaterial.new()
    sky_mat.sky_top_color = Color(0.018, 0.035, 0.085)
    sky_mat.sky_horizon_color = Color(0.22, 0.28, 0.38)
    sky_mat.ground_bottom_color = Color(0.025, 0.03, 0.04)
    sky_mat.ground_horizon_color = Color(0.12, 0.15, 0.19)
    sky.sky_material = sky_mat
    env.sky = sky
    env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
    env.ambient_light_color = Color(0.42, 0.48, 0.62)
    env.ambient_light_energy = 0.55
    env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
    env.glow_enabled = true
    env.glow_intensity = 0.35
    env.fog_enabled = true
    env.fog_light_color = Color(0.16, 0.19, 0.26)
    env.fog_density = 0.0015
    world.environment = env
    add_child(world)
    var sun := DirectionalLight3D.new()
    sun.rotation_degrees = Vector3(-48, -32, 0)
    sun.light_color = Color(0.72, 0.79, 1.0)
    sun.light_energy = 0.8
    sun.shadow_enabled = true
    add_child(sun)
    road_material = _mat(Color(0.055, 0.065, 0.082), 0.0, 0.78)
    barrier_material = _mat(Color(0.12, 0.15, 0.2), 0.25, 0.4)

func _mat(color: Color, metallic := 0.0, roughness := 0.65, emission := Color.BLACK) -> StandardMaterial3D:
    var m := StandardMaterial3D.new()
    m.albedo_color = color
    m.metallic = metallic
    m.roughness = roughness
    if emission != Color.BLACK:
        m.emission_enabled = true
        m.emission = emission
        m.emission_energy_multiplier = 1.5
    return m

func _mesh_box(parent: Node3D, size: Vector3, pos: Vector3, material: Material, node_name := "Box") -> MeshInstance3D:
    var node := MeshInstance3D.new()
    node.name = node_name
    var mesh := BoxMesh.new()
    mesh.size = size
    node.mesh = mesh
    node.position = pos
    node.material_override = material
    parent.add_child(node)
    return node

func _mesh_cylinder(parent: Node3D, radius: float, height: float, pos: Vector3, material: Material) -> MeshInstance3D:
    var node := MeshInstance3D.new()
    var mesh := CylinderMesh.new()
    mesh.top_radius = radius
    mesh.bottom_radius = radius
    mesh.height = height
    mesh.radial_segments = 16
    node.mesh = mesh
    node.position = pos
    node.material_override = material
    parent.add_child(node)
    return node

func _build_mayrtup_world() -> void:
    var map_script = load("res://mayrtup_map_detailed.gd")
    if map_script == null:
        push_error("Mayrtup map script could not be loaded")
        return
    var map_node = map_script.new()
    map_node.name = "Real Mayrtup village map"
    add_child(map_node)

func _build_track() -> void:
    var ground := _mesh_box(self, Vector3(900, 1, 900), Vector3(0, -1.2, 0), _mat(Color(0.055, 0.12, 0.09), 0, 1))
    ground.name = "Grass field"
    var road_mesh := ArrayMesh.new()
    var arrays := []
    arrays.resize(Mesh.ARRAY_MAX)
    var vertices := PackedVector3Array()
    var normals := PackedVector3Array()
    var uvs := PackedVector2Array()
    var indices := PackedInt32Array()
    for i in range(TRACK_SEGMENTS + 1):
        var a := TAU * float(i) / float(TRACK_SEGMENTS)
        var center := Vector3(cos(a) * TRACK_RADIUS, -0.55, sin(a) * TRACK_RADIUS)
        var tangent := Vector3(-sin(a), 0, cos(a))
        var side := Vector3(-tangent.z, 0, tangent.x)
        vertices.append(center + side * TRACK_WIDTH * 0.5)
        vertices.append(center - side * TRACK_WIDTH * 0.5)
        normals.append(Vector3.UP)
        normals.append(Vector3.UP)
        uvs.append(Vector2(0, float(i) / 8.0))
        uvs.append(Vector2(1, float(i) / 8.0))
        if i < TRACK_SEGMENTS:
            var b := i * 2
            indices.append_array(PackedInt32Array([b, b + 2, b + 1, b + 1, b + 2, b + 3]))
    arrays[Mesh.ARRAY_VERTEX] = vertices
    arrays[Mesh.ARRAY_NORMAL] = normals
    arrays[Mesh.ARRAY_TEX_UV] = uvs
    arrays[Mesh.ARRAY_INDEX] = indices
    road_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
    var road := MeshInstance3D.new()
    road.name = "Continuous asphalt circuit"
    road.mesh = road_mesh
    road.material_override = road_material
    add_child(road)
    var line_mat := _mat(Color(0.92, 0.93, 0.88), 0, 0.5)
    var edge_mat := _mat(Color(0.82, 0.12, 0.12), 0, 0.5)
    for i in range(0, TRACK_SEGMENTS, 2):
        var a := TAU * float(i) / TRACK_SEGMENTS
        var mid := Vector3(cos(a) * TRACK_RADIUS, 0.015, sin(a) * TRACK_RADIUS)
        var tangent := Vector3(-sin(a), 0, cos(a))
        var side := Vector3(-tangent.z, 0, tangent.x)
        for side_sign in [-1.0, 1.0]:
            var edge_line := _mesh_box(self, Vector3(2.2, 0.035, 0.24), mid + side * side_sign * (TRACK_WIDTH * 0.5 - 0.7), edge_mat)
            edge_line.rotation.y = -a
        if i % 8 == 0:
            var center_line := _mesh_box(self, Vector3(1.8, 0.025, 0.16), mid, line_mat)
            center_line.rotation.y = -a
    _build_barriers()

func _build_barriers() -> void:
    var red := _mat(Color(0.78, 0.08, 0.07), 0.15, 0.38)
    var white := _mat(Color(0.88, 0.9, 0.92), 0.1, 0.4)
    for i in range(0, TRACK_SEGMENTS, 3):
        var a := TAU * float(i) / TRACK_SEGMENTS
        var center := Vector3(cos(a) * TRACK_RADIUS, 1.1, sin(a) * TRACK_RADIUS)
        var tangent := Vector3(-sin(a), 0, cos(a))
        var side := Vector3(-tangent.z, 0, tangent.x)
        for side_sign in [-1.0, 1.0]:
            var barrier := _mesh_box(self, Vector3(4.5, 1.8, 0.75), center + side * side_sign * (TRACK_WIDTH * 0.5 + 1.8), red if i % 4 == 0 else white)
            barrier.rotation.y = -a

func _build_city() -> void:
    var rng := RandomNumberGenerator.new()
    rng.seed = 1752
    var window_mat := _mat(Color(0.18, 0.32, 0.48), 0.45, 0.22, Color(0.08, 0.16, 0.28))
    var building_mats := [
        _mat(Color(0.17, 0.2, 0.27), 0.28, 0.52),
        _mat(Color(0.27, 0.29, 0.34), 0.18, 0.58),
        _mat(Color(0.11, 0.15, 0.2), 0.4, 0.35),
        _mat(Color(0.32, 0.3, 0.28), 0.12, 0.72)
    ]
    for i in range(38):
        var a := TAU * float(i) / 38.0 + rng.randf_range(-0.035, 0.035)
        var radius := rng.randf_range(158, 310)
        var h := rng.randf_range(18, 78)
        var w := rng.randf_range(12, 25)
        var d := rng.randf_range(12, 24)
        var p := Vector3(cos(a) * radius, h * 0.5 - 0.4, sin(a) * radius)
        var b := _mesh_box(self, Vector3(w, h, d), p, building_mats[rng.randi_range(0, building_mats.size() - 1)], "City tower")
        b.rotation.y = -a
        for floor_i in range(1, int(h / 10.0)):
            var window_band := _mesh_box(self, Vector3(w * 0.82, 0.22, d * 0.82), p + Vector3(0, -h * 0.5 + floor_i * 10.0, 0), window_mat)
            window_band.rotation.y = -a
    var lamp_mat := _mat(Color(0.7, 0.82, 1.0), 0, 0.25, Color(0.35, 0.52, 1.0))
    for i in range(40):
        var a := TAU * float(i) / 40.0
        var p := Vector3(cos(a) * (TRACK_RADIUS + TRACK_WIDTH * 0.5 + 5), 0, sin(a) * (TRACK_RADIUS + TRACK_WIDTH * 0.5 + 5))
        _mesh_cylinder(self, 0.16, 9.0, p + Vector3(0, 4.5, 0), barrier_material)
        var lamp_head := _mesh_box(self, Vector3(2.2, 0.18, 0.3), p + Vector3(0, 9, 0), lamp_mat)
        lamp_head.rotation.y = -a
    var tree_mat := _mat(Color(0.055, 0.19, 0.12), 0, 0.9)
    var trunk_mat := _mat(Color(0.2, 0.13, 0.08), 0, 0.9)
    for i in range(55):
        var a := rng.randf_range(0, TAU)
        var r := rng.randf_range(145, 370)
        var p := Vector3(cos(a) * r, 0, sin(a) * r)
        _mesh_cylinder(self, 0.45, 3.2, p + Vector3(0, 1.6, 0), trunk_mat)
        var crown := _mesh_cylinder(self, rng.randf_range(2.0, 3.8), rng.randf_range(5.0, 8.0), p + Vector3(0, 5.0, 0), tree_mat)
        crown.scale.x = 1.0
        crown.scale.z = 1.0

func _build_start_line() -> void:
    var stripe := _mat(Color(0.96, 0.97, 0.95), 0, 0.4)
    for i in range(12):
        _mesh_box(self, Vector3(1.4, 0.04, TRACK_WIDTH / 12.0), Vector3(-TRACK_WIDTH * 0.5 + i * TRACK_WIDTH / 12.0 + 0.6, 0.03, -TRACK_RADIUS), stripe if i % 2 == 0 else road_material)

func _make_car(color: Color, player := false) -> Node3D:
    var root := Node3D.new()
    var paint := _mat(color, 0.72, 0.24)
    var glass := _mat(Color(0.025, 0.055, 0.08), 0.55, 0.12)
    var rubber := _mat(Color(0.012, 0.014, 0.018), 0, 0.88)
    var metal := _mat(Color(0.55, 0.6, 0.67), 0.82, 0.2)
    _mesh_box(root, Vector3(2.15, 0.62, 4.6), Vector3(0, 0.78, 0), paint, "Body")
    _mesh_box(root, Vector3(1.82, 0.62, 2.15), Vector3(0, 1.3, -0.25), glass, "Cabin")
    _mesh_box(root, Vector3(1.9, 0.12, 1.25), Vector3(0, 1.0, -1.45), paint)
    _mesh_box(root, Vector3(2.0, 0.1, 0.45), Vector3(0, 1.16, 1.88), paint)
    var head := _mat(Color(0.72, 0.86, 1.0), 0.2, 0.15, Color(0.55, 0.72, 1.0))
    var tail := _mat(Color(0.85, 0.025, 0.018), 0.1, 0.25, Color(0.8, 0.015, 0.01))
    for side in [-1.0, 1.0]:
        _mesh_box(root, Vector3(0.42, 0.18, 0.08), Vector3(side * 0.72, 0.83, -2.31), head)
        _mesh_box(root, Vector3(0.5, 0.16, 0.08), Vector3(side * 0.7, 0.84, 2.31), tail)
        for z in [-1.48, 1.48]:
            var wheel := _mesh_cylinder(root, 0.48, 0.32, Vector3(side * 1.08, 0.48, z), rubber)
            wheel.rotation.z = PI * 0.5
            var rim := _mesh_cylinder(root, 0.25, 0.34, Vector3(side * 1.08, 0.48, z), metal)
            rim.rotation.z = PI * 0.5
    if player:
        var spoiler := _mesh_box(root, Vector3(2.2, 0.12, 0.42), Vector3(0, 1.65, 1.72), paint)
        spoiler.rotation.x = -0.06
    return root

func _build_player() -> void:
    car = Node3D.new()
    car.name = "Player car"
    car.position = Vector3(0.1, 0, -33.0)
    car.rotation.y = PI * 0.5
    last_angle = fposmod(atan2(car.position.z, car.position.x) + PI * 0.5, TAU)
    car_body = _make_car(Color(0.035, 0.28, 0.95), true)
    car.add_child(car_body)
    add_child(car)

func _build_opponents() -> void:
    var colors := [Color(0.88, 0.12, 0.06), Color(0.95, 0.62, 0.04), Color(0.12, 0.72, 0.42)]
    for i in range(3):
        var root := _make_car(colors[i])
        add_child(root)
        opponents.append({"node": root, "angle": -PI * 0.5 - 0.18 - i * 0.12, "speed": 37.0 + i * 2.5, "lane": float(i - 1) * 3.2})

func _build_camera() -> void:
    camera = Camera3D.new()
    camera.current = true
    camera.fov = 72
    add_child(camera)
    camera.position = Vector3(0, 7, 13)

func _build_hud() -> void:
    var layer := CanvasLayer.new()
    add_child(layer)
    var panel := PanelContainer.new()
    panel.position = Vector2(18, 18)
    panel.custom_minimum_size = Vector2(230, 120)
    var style := StyleBoxFlat.new()
    style.bg_color = Color(0.015, 0.025, 0.05, 0.78)
    style.border_color = Color(0.18, 0.48, 0.95, 0.8)
    style.set_border_width_all(2)
    style.set_corner_radius_all(14)
    style.content_margin_left = 14
    style.content_margin_right = 14
    style.content_margin_top = 10
    style.content_margin_bottom = 10
    panel.add_theme_stylebox_override("panel", style)
    layer.add_child(panel)
    var stack := VBoxContainer.new()
    panel.add_child(stack)
    hud_speed = _label("000 KM/H", 30, Color.WHITE)
    hud_gear = _label("GEAR 1  •  SPORT", 13, Color(0.42, 0.72, 1.0))
    hud_lap = _label("LAP 1 / 3", 15, Color(0.96, 0.78, 0.24))
    hud_time = _label("00:00.00", 14, Color(0.8, 0.87, 0.96))
    stack.add_child(hud_speed)
    stack.add_child(hud_gear)
    stack.add_child(hud_lap)
    stack.add_child(hud_time)
    hud_nitro = ProgressBar.new()
    hud_nitro.position = Vector2(18, 150)
    hud_nitro.size = Vector2(230, 16)
    hud_nitro.max_value = 100
    hud_nitro.value = 100
    layer.add_child(hud_nitro)
    hud_message = _label("", 28, Color(1.0, 0.82, 0.28))
    hud_message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    hud_message.anchor_left = 0.2
    hud_message.anchor_right = 0.8
    hud_message.anchor_top = 0.16
    hud_message.anchor_bottom = 0.26
    layer.add_child(hud_message)
    _add_control(layer, "◀", Vector2(28, -142), Vector2(82, 82), "left")
    _add_control(layer, "▶", Vector2(120, -142), Vector2(82, 82), "right")
    _add_control(layer, "BRAKE", Vector2(-210, -138), Vector2(88, 72), "brake")
    _add_control(layer, "GAS", Vector2(-112, -138), Vector2(88, 72), "gas")
    _add_control(layer, "N₂O", Vector2(-112, -224), Vector2(88, 62), "nitro")
    _add_control(layer, "CAM", Vector2(18, 190), Vector2(72, 48), "camera")
    _add_control(layer, "RESET", Vector2(100, 190), Vector2(76, 48), "reset")
    _build_navigation_map(layer)


func _build_navigation_map(layer: CanvasLayer) -> void:
    var map_script = load("res://mayrtup_minimap.gd")
    if map_script == null:
        push_warning("Navigation map script could not be loaded")
        return
    var nav = map_script.new()
    nav.name = "GTA style Mayrtup navigation"
    nav.car = car
    nav.anchor_left = 1.0
    nav.anchor_top = 0.0
    nav.anchor_right = 1.0
    nav.anchor_bottom = 0.0
    nav.offset_left = -226.0
    nav.offset_top = 18.0
    nav.offset_right = -18.0
    nav.offset_bottom = 226.0
    layer.add_child(nav)

func _label(text_value: String, size: int, color: Color) -> Label:
    var l := Label.new()
    l.text = text_value
    l.add_theme_font_size_override("font_size", size)
    l.add_theme_color_override("font_color", color)
    return l

func _add_control(layer: CanvasLayer, caption: String, offset: Vector2, dimensions: Vector2, action: String) -> void:
    var b := Button.new()
    b.text = caption
    b.custom_minimum_size = dimensions
    b.add_theme_font_size_override("font_size", 20 if caption.length() < 5 else 14)
    var normal := StyleBoxFlat.new()
    normal.bg_color = Color(0.025, 0.055, 0.1, 0.78)
    normal.border_color = Color(0.28, 0.58, 0.98, 0.9)
    normal.set_border_width_all(2)
    normal.set_corner_radius_all(14)
    b.add_theme_stylebox_override("normal", normal)
    var pressed_style := normal.duplicate()
    pressed_style.bg_color = Color(0.12, 0.32, 0.62, 0.95)
    b.add_theme_stylebox_override("pressed", pressed_style)
    if action == "left":
        b.button_down.connect(func(): steer_left = true)
        b.button_up.connect(func(): steer_left = false)
    elif action == "right":
        b.button_down.connect(func(): steer_right = true)
        b.button_up.connect(func(): steer_right = false)
    elif action == "gas":
        b.button_down.connect(func(): throttle = true)
        b.button_up.connect(func(): throttle = false)
    elif action == "brake":
        b.button_down.connect(func(): braking = true)
        b.button_up.connect(func(): braking = false)
    elif action == "nitro":
        b.button_down.connect(func(): nitro_pressed = true)
        b.button_up.connect(func(): nitro_pressed = false)
    elif action == "camera":
        b.pressed.connect(func(): camera_close = not camera_close)
    elif action == "reset":
        b.pressed.connect(_reset_car)
    if action in ["left", "right"]:
        b.anchor_left = 0
        b.anchor_right = 0
        b.anchor_top = 1
        b.anchor_bottom = 1
        b.position = offset
    elif action in ["gas", "brake", "nitro"]:
        b.anchor_left = 1
        b.anchor_right = 1
        b.anchor_top = 1
        b.anchor_bottom = 1
        b.position = offset
    elif action in ["camera", "reset"]:
        b.anchor_left = 0
        b.anchor_right = 0
        b.anchor_top = 0
        b.anchor_bottom = 0
        b.position = offset
    else:
        b.anchor_left = 1
        b.anchor_right = 1
        b.anchor_top = 0
        b.anchor_bottom = 0
        b.position = offset
    layer.add_child(b)

func _show_message(value: String) -> void:
    if hud_message:
        hud_message.text = value

func _physics_process(delta: float) -> void:
    if car == null or race_finished:
        return
    race_time += delta
    var key_gas := Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP)
    var key_brake := Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN)
    var key_left := Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT)
    var key_right := Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT)
    var gas_now := throttle or key_gas
    var brake_now := braking or key_brake
    var steer_input := float(steer_right or key_right) - float(steer_left or key_left)
    var boost := nitro_pressed and nitro > 0.0 and gas_now
    var top_speed := MAX_SPEED + (8.3 if boost else 0.0)
    if gas_now:
        speed = move_toward(speed, top_speed, ACCELERATION * (1.2 if boost else 1.0) * delta)
    elif brake_now:
        speed = move_toward(speed, -12.0 if speed < 1.0 else 0.0, BRAKE_POWER * delta)
    else:
        speed = move_toward(speed, 0.0, 5.0 * delta)
    if boost:
        nitro = maxf(0.0, nitro - 28.0 * delta)
    else:
        nitro = minf(100.0, nitro + 5.0 * delta)
    var speed_ratio := clampf(absf(speed) / MAX_SPEED, 0.0, 1.2)
    steer = move_toward(steer, steer_input, delta * 4.2)
    var turn_rate := lerpf(1.7, 0.62, clampf(speed_ratio, 0.0, 1.0))
    car.rotate_y(-steer * turn_rate * delta * (1.0 if speed >= 0 else -1.0))
    var forward := -car.global_transform.basis.z
    car.position += forward * speed * delta
    car.position.y = 0
    car_body.rotation.z = lerpf(car_body.rotation.z, -steer * speed_ratio * 0.12, delta * 5.0)
    car_body.rotation.x = lerpf(car_body.rotation.x, (0.035 if gas_now else -0.025 if brake_now else 0.0), delta * 3.0)
    _update_opponents(delta)
    _update_race_progress()
    _update_camera(delta)
    _update_hud()

func _update_opponents(delta: float) -> void:
    for rival in opponents:
        rival.angle = fposmod(float(rival.angle) + float(rival.speed) * delta / TRACK_RADIUS, TAU)
        var node: Node3D = rival.node
        var a := float(rival.angle)
        var radial := TRACK_RADIUS + float(rival.lane)
        node.position = Vector3(cos(a) * radial, 0, sin(a) * radial)
        node.rotation.y = -a + PI

func _update_race_progress() -> void:
    return

func _legacy_update_race_progress() -> void:
    var a := fposmod(atan2(car.position.z, car.position.x) + PI * 0.5, TAU)
    if last_angle > 5.5 and a < 0.5 and speed > 8.0 and absf(car.position.length() - TRACK_RADIUS) < 28.0:
        lap += 1
        if lap_started >= 0:
            var current_lap := race_time - lap_started
            if best_lap == 0 or current_lap < best_lap:
                best_lap = current_lap
        lap_started = race_time
        if lap > LAPS_TO_WIN:
            race_finished = true
            _show_message("RACE COMPLETE  •  YOU WIN!")
        else:
            _show_message("LAP " + str(lap) + "  •  KEEP PUSHING!")
    last_angle = a

func _update_camera(delta: float) -> void:
    var forward := -car.global_transform.basis.z
    var distance := 7.0 if camera_close else 13.5
    var height := 3.0 if camera_close else 6.2
    var target := car.global_position - forward * distance + Vector3.UP * height
    camera.global_position = camera.global_position.lerp(target, minf(delta * 5.0, 1.0))
    camera.look_at(car.global_position + forward * 2.5 + Vector3.UP * 1.1, Vector3.UP)
    camera.fov = lerpf(camera.fov, 72.0 + clampf(absf(speed) / MAX_SPEED, 0, 1) * 9.0, delta * 2.0)

func _update_hud() -> void:
    hud_speed.text = "%03d KM/H" % int(absf(speed) * 3.6)
    var gear := clampi(int(absf(speed) / 13.0) + 1, 1, 6)
    hud_gear.text = "GEAR %d  •  SPORT" % gear
    hud_lap.text = "MAYRTUP  •  FREE DRIVE"
    hud_time.text = "%02d:%05.2f" % [int(race_time / 60.0), fmod(race_time, 60.0)]
    hud_nitro.value = nitro

func _reset_car() -> void:
    car.position = Vector3(0.1, 0, -33.0)
    car.rotation.y = PI * 0.5
    last_angle = fposmod(atan2(car.position.z, car.position.x) + PI * 0.5, TAU)
    speed = 0
    steer = 0
    nitro = 100.0
    lap = 1
    race_time = 0.0
    lap_started = 0.0
    best_lap = 0.0
    race_finished = false
    for i in range(opponents.size()):
        opponents[i]["angle"] = -PI * 0.5 - 0.18 - i * 0.12
    _show_message("RACE RESET")

func _unhandled_key_input(event: InputEvent) -> void:
    if event is InputEventKey and event.pressed and event.keycode == KEY_R:
        _reset_car()
    if event is InputEventKey and event.pressed and event.keycode == KEY_C:
        camera_close = not camera_close
