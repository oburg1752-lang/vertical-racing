extends Node3D

const LANES := [-6.0, -2.0, 2.0, 6.0]
const PLAYER_Z := 3.0
const ROAD_WRAP_Z := -96.0
const ROAD_DASH_COUNT := 9
const SCENERY_SPACING := 14.0

var player: Node3D
var score_label: Label
var message_label: Label
var left_button: Button
var right_button: Button
var lane_index := 1
var score := 0.0
var speed := 22.0
var spawn_clock := 0.0
var game_over := false
var obstacles: Array[Node3D] = []
var road_dashes: Array[Node3D] = []
var scenery: Array[Node3D] = []

func _ready() -> void:
	randomize()
	_setup_world()
	_create_road()
	_create_scenery()
	_create_player()
	_create_camera()
	_create_ui()
	_update_score()

func _process(delta: float) -> void:
	if game_over:
		return
	if Input.is_action_just_pressed("move_left"):
		_change_lane(-1)
	if Input.is_action_just_pressed("move_right"):
		_change_lane(1)

	player.position.x = lerp(player.position.x, LANES[lane_index], minf(delta * 10.0, 1.0))
	score += delta * speed
	speed = minf(speed + delta * 0.12, 38.0)
	spawn_clock += delta

	for dash in road_dashes:
		dash.position.z += speed * delta
		if dash.position.z > 12.0:
			dash.position.z = ROAD_WRAP_Z

	for prop in scenery:
		prop.position.z += speed * delta
		if prop.position.z > 18.0:
			prop.position.z -= SCENERY_SPACING * 8.0

	if spawn_clock >= maxf(0.65, 1.35 - score / 1800.0):
		spawn_clock = 0.0
		_spawn_obstacle()

	for obstacle in obstacles.duplicate():
		obstacle.position.z += speed * delta
		if obstacle.position.z > 12.0:
			obstacles.erase(obstacle)
			obstacle.queue_free()
		elif absf(obstacle.position.z - PLAYER_Z) < 1.7 and absf(obstacle.position.x - player.position.x) < 1.45:
			_end_game()
			return

	_update_score()

func _setup_world() -> void:
	var world := WorldEnvironment.new()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sky_material := ProceduralSkyMaterial.new()
	sky_material.sky_top_color = Color(0.008, 0.012, 0.055)
	sky_material.sky_horizon_color = Color(0.12, 0.018, 0.20)
	sky_material.ground_bottom_color = Color(0.006, 0.008, 0.025)
	sky_material.ground_horizon_color = Color(0.035, 0.012, 0.07)
	sky.sky_material = sky_material
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.24, 0.20, 0.48)
	environment.ambient_light_energy = 0.55
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	environment.tonemap_exposure = 1.15
	environment.glow_enabled = true
	environment.glow_intensity = 0.8
	environment.glow_strength = 1.25
	environment.glow_bloom = 0.12
	environment.fog_enabled = true
	environment.fog_light_color = Color(0.055, 0.018, 0.11)
	environment.fog_density = 0.012
	world.environment = environment
	add_child(world)

	var moon_light := DirectionalLight3D.new()
	moon_light.rotation_degrees = Vector3(-35.0, -25.0, 0.0)
	moon_light.light_color = Color(0.38, 0.48, 1.0)
	moon_light.light_energy = 0.42
	moon_light.shadow_enabled = true
	add_child(moon_light)

	var cyan_light := OmniLight3D.new()
	cyan_light.position = Vector3(-7.0, 5.0, -12.0)
	cyan_light.light_color = Color(0.02, 0.65, 1.0)
	cyan_light.light_energy = 2.2
	cyan_light.omni_range = 22.0
	add_child(cyan_light)
	var pink_light := OmniLight3D.new()
	pink_light.position = Vector3(7.0, 4.0, -30.0)
	pink_light.light_color = Color(1.0, 0.025, 0.48)
	pink_light.light_energy = 2.0
	pink_light.omni_range = 24.0
	add_child(pink_light)

func _create_road() -> void:
	_add_box(self, Vector3(18.0, 0.3, 110.0), Vector3(0, -0.2, -44), Color(0.018, 0.022, 0.045), 0.22)
	_add_box(self, Vector3(60.0, 0.2, 110.0), Vector3(0, -0.5, -44), Color(0.012, 0.009, 0.028), 0.38)

	for x in [-8.8, 8.8]:
		_add_box(self, Vector3(0.22, 0.12, 110.0), Vector3(x, 0.02, -44), Color(0.01, 0.04, 0.08), 0.22, Color(0.0, 0.62, 1.0))
		_add_box(self, Vector3(0.07, 0.08, 110.0), Vector3(x, 0.10, -44), Color(0.02, 0.55, 1.0), 0.2, Color(0.0, 0.75, 1.0))

	for i in range(ROAD_DASH_COUNT):
		var z := -92.0 + float(i) * 12.0
		for x in [-4.0, 0.0, 4.0]:
			var dash := Node3D.new()
			dash.position = Vector3(x, 0.015, z)
			add_child(dash)
			_add_box(dash, Vector3(0.12, 0.05, 4.8), Vector3.ZERO, Color(0.15, 0.75, 1.0), 0.2, Color(0.0, 0.65, 1.0))
			road_dashes.append(dash)

	for x in [-8.0, 8.0]:
		for z in [-70.0, -35.0, 0.0]:
			_add_box(self, Vector3(0.10, 0.10, 1.2), Vector3(x, 0.10, z), Color(1.0, 0.02, 0.48), 0.2, Color(1.0, 0.0, 0.35))

func _create_scenery() -> void:
	for i in range(8):
		var z := -88.0 + float(i) * SCENERY_SPACING
		for side in [-1.0, 1.0]:
			var block := Node3D.new()
			var height := randf_range(7.0, 18.0)
			var width := randf_range(4.5, 7.0)
			block.position = Vector3(side * randf_range(12.0, 16.0), 0.0, z + randf_range(-2.0, 2.0))
			add_child(block)
			_add_box(block, Vector3(width, height, 7.0), Vector3(0, height * 0.5, 0), Color(0.018, 0.018, 0.055), 0.32)
			_add_box(block, Vector3(width + 0.12, 0.12, 7.12), Vector3(0, height * 0.5, 3.56), Color(0.02, 0.42, 0.72), 0.2, Color(0.0, 0.35, 1.0))
			_add_box(block, Vector3(0.12, height, 0.12), Vector3(-width * 0.5, height * 0.5, 3.62), Color(0.95, 0.02, 0.42), 0.2, Color(1.0, 0.0, 0.3))
			_add_box(block, Vector3(0.12, height, 0.12), Vector3(width * 0.5, height * 0.5, 3.62), Color(0.02, 0.55, 1.0), 0.2, Color(0.0, 0.55, 1.0))
			for row in range(2, int(height / 2.2)):
				for col in range(2):
					var wx := -width * 0.28 if col == 0 else width * 0.28
					_add_box(block, Vector3(0.72, 0.42, 0.08), Vector3(wx, float(row) * 1.65, 3.64), Color(0.02, 0.20, 0.34), 0.18, Color(0.0, 0.18, 0.55))
			# Rooftop neon billboard gives the skyline a recognizable racing-game look.
			_add_box(block, Vector3(width * 0.62, 0.72, 0.18), Vector3(0, height + 0.7, 3.62), Color(0.06, 0.01, 0.12), 0.2, Color(0.85, 0.0, 0.5))
			scenery.append(block)

			var lamp := Node3D.new()
			lamp.position = Vector3(side * 9.5, 0.0, z - 4.0)
			add_child(lamp)
			_add_box(lamp, Vector3(0.12, 4.8, 0.12), Vector3(0, 2.4, 0), Color(0.12, 0.14, 0.22), 0.25)
			_add_box(lamp, Vector3(0.62, 0.12, 0.22), Vector3(0, 4.85, 0), Color(0.02, 0.65, 1.0), 0.2, Color(0.0, 0.7, 1.0))
			scenery.append(lamp)

func _build_tree(root: Node3D, leaf_color: Color) -> void:
	_add_cylinder(root, 0.18, 0.22, 1.35, Vector3(0, 0.68, 0), Color(0.32, 0.16, 0.07), 1.0)
	_add_sphere(root, Vector3(0, 1.75, 0), Vector3(1.15, 1.25, 1.05), leaf_color)
	_add_sphere(root, Vector3(-0.48, 1.48, 0.12), Vector3(0.78, 0.8, 0.78), leaf_color.lightened(0.08))
	_add_sphere(root, Vector3(0.48, 1.52, -0.1), Vector3(0.8, 0.85, 0.8), leaf_color.darkened(0.06))

func _create_player() -> void:
	player = Node3D.new()
	player.position = Vector3(0, 0.0, PLAYER_Z)
	add_child(player)
	var bmw_scene := load("res://bmw-m4.glb") as PackedScene
	if bmw_scene:
		var bmw_model := bmw_scene.instantiate() as Node3D
		if bmw_model:
			bmw_model.rotation_degrees.y = 180.0
			player.add_child(bmw_model)
			# Подгоняем импортированную BMW под тот же физический размер, что и трафик.
			var model_bounds := _get_visual_bounds(bmw_model)
			var horizontal_size := maxf(model_bounds.size.x, model_bounds.size.z)
			if horizontal_size > 0.001:
				bmw_model.scale = Vector3.ONE * (3.4 / horizontal_size)
			else:
				bmw_model.scale = Vector3.ONE * 0.35
		else:
			_build_car(player, Color(0.02, 0.34, 1.0), true)
	else:
		push_warning("BMW model could not be loaded; using fallback car.")
		_build_car(player, Color(0.02, 0.34, 1.0), true)

func _get_visual_bounds(root: Node3D) -> AABB:
	var combined := AABB()
	var has_bounds := false
	for node in root.find_children("*", "VisualInstance3D", true, false):
		var visual := node as VisualInstance3D
		var relative_transform := root.global_transform.affine_inverse() * visual.global_transform
		var visual_bounds := relative_transform * visual.get_aabb()
		if not has_bounds:
			combined = visual_bounds
			has_bounds = true
		else:
			combined = combined.merge(visual_bounds)
	return combined

func _create_camera() -> void:
	var camera := Camera3D.new()
	camera.position = Vector3(0, 11.0, 25.0)
	camera.look_at(Vector3(0, 0.7, -7.0), Vector3.UP)
	camera.fov = 72.0
	camera.far = 180.0
	add_child(camera)
	camera.current = true

func _create_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)

	var brand := Label.new()
	brand.text = "OBURG1752"
	brand.position = Vector2(18, 16)
	brand.add_theme_font_size_override("font_size", 30)
	brand.add_theme_color_override("font_color", Color(0.18, 0.82, 1.0))
	brand.add_theme_color_override("font_shadow_color", Color(0.0, 0.35, 1.0, 0.95))
	brand.add_theme_constant_override("shadow_offset_x", 0)
	brand.add_theme_constant_override("shadow_offset_y", 0)
	layer.add_child(brand)

	score_label = Label.new()
	score_label.position = Vector2(20, 58)
	score_label.add_theme_font_size_override("font_size", 21)
	score_label.add_theme_color_override("font_color", Color(0.98, 0.88, 1.0))
	score_label.add_theme_color_override("font_shadow_color", Color(0.55, 0.0, 0.8, 0.9))
	score_label.add_theme_constant_override("shadow_offset_x", 2)
	score_label.add_theme_constant_override("shadow_offset_y", 2)
	layer.add_child(score_label)

	message_label = Label.new()
	message_label.set_anchors_preset(Control.PRESET_CENTER)
	message_label.position = Vector2(-190, -110)
	message_label.size = Vector2(380, 150)
	message_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	message_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	message_label.add_theme_font_size_override("font_size", 30)
	message_label.add_theme_color_override("font_color", Color(0.9, 0.82, 1.0))
	message_label.add_theme_color_override("font_shadow_color", Color(0.8, 0.0, 0.55, 0.95))
	message_label.add_theme_constant_override("shadow_offset_x", 2)
	message_label.add_theme_constant_override("shadow_offset_y", 2)
	message_label.text = "NIGHT CITY"
	layer.add_child(message_label)

	left_button = _make_control_button(layer, "◀", Vector2(22, -112), Control.PRESET_BOTTOM_LEFT)
	right_button = _make_control_button(layer, "▶", Vector2(-122, -112), Control.PRESET_BOTTOM_RIGHT)
	left_button.pressed.connect(func(): _change_lane(-1))
	right_button.pressed.connect(func(): _change_lane(1))

	var hint := Label.new()
	hint.text = "TAP LEFT / RIGHT TO DRIVE"
	hint.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	hint.position = Vector2(0, -155)
	hint.size = Vector2(0, 28)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.add_theme_font_size_override("font_size", 15)
	hint.add_theme_color_override("font_color", Color(0.25, 0.82, 1.0))
	layer.add_child(hint)

func _make_control_button(parent: Node, caption: String, offset: Vector2, anchor: int) -> Button:
	var button := Button.new()
	button.text = caption
	button.set_anchors_preset(anchor)
	button.position = offset
	button.size = Vector2(100, 88)
	button.add_theme_font_size_override("font_size", 38)
	button.add_theme_color_override("font_color", Color(0.25, 0.88, 1.0))
	button.add_theme_color_override("font_hover_color", Color(1.0, 0.18, 0.68))
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(0.015, 0.025, 0.09, 0.88)
	normal.border_color = Color(0.0, 0.62, 1.0, 0.95)
	normal.set_border_width_all(2)
	normal.set_corner_radius_all(14)
	button.add_theme_stylebox_override("normal", normal)
	var hover := normal.duplicate() as StyleBoxFlat
	hover.border_color = Color(1.0, 0.05, 0.55, 1.0)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("pressed", hover)
	parent.add_child(button)
	return button

func _change_lane(direction: int) -> void:
	if not game_over:
		lane_index = clampi(lane_index + direction, 0, LANES.size() - 1)

func _spawn_obstacle() -> void:
	var obstacle := Node3D.new()
	obstacle.position = Vector3(LANES[randi_range(0, LANES.size() - 1)], 0.0, -24.0)
	add_child(obstacle)
	var traffic_colors: Array[Color] = [
		Color(0.92, 0.12, 0.08), Color(0.95, 0.68, 0.08),
		Color(0.08, 0.48, 0.92), Color(0.82, 0.86, 0.9),
		Color(0.10, 0.12, 0.16), Color(0.12, 0.62, 0.34)
	]
	_build_car(obstacle, traffic_colors[randi_range(0, traffic_colors.size() - 1)], false)
	obstacle.scale = Vector3.ONE * 1.0 # Одинаковый базовый масштаб с нормализованной BMW.
	obstacles.append(obstacle)

func _build_car(root: Node3D, paint: Color, is_player: bool) -> void:
	# Player car: a sporty blue BMW-inspired coupe, viewed from behind.
	if is_player:
		# Rounded, wider BMW M4-inspired rear silhouette.
		_add_sphere(root, Vector3(0, 0.62, 0.0), Vector3(2.18, 0.88, 3.55), paint)
		_add_sphere(root, Vector3(0, 0.92, -0.42), Vector3(1.62, 0.78, 1.78), paint.lightened(0.08))
		# Broad rear shoulders / wheel arches.
		for x in [-0.91, 0.91]:
			_add_sphere(root, Vector3(x, 0.57, 0.48), Vector3(0.62, 0.72, 1.48), paint.darkened(0.04))
		# Sloping rear glass and roof.
		_add_box(root, Vector3(1.28, 0.08, 0.10), Vector3(0, 1.48, -0.78), paint.darkened(0.18), 0.25)
		_add_box(root, Vector3(1.28, 0.42, 0.10), Vector3(0, 1.22, 0.48), Color(0.025, 0.075, 0.12), 0.12)
		_add_box(root, Vector3(1.70, 0.10, 0.20), Vector3(0, 0.82, 1.57), paint.lightened(0.12), 0.2)
		# Rear bumper and dark lower diffuser.
		_add_box(root, Vector3(1.92, 0.28, 0.28), Vector3(0, 0.48, 1.58), paint.darkened(0.12), 0.3)
		_add_box(root, Vector3(1.42, 0.16, 0.18), Vector3(0, 0.30, 1.68), Color(0.018, 0.022, 0.03), 0.35)
		# BMW M-style L-shaped rear lights.
		for x in [-0.70, 0.70]:
			_add_box(root, Vector3(0.48, 0.13, 0.075), Vector3(x, 0.88, 1.70), Color(1.0, 0.025, 0.018), 0.18)
			_add_box(root, Vector3(0.13, 0.25, 0.075), Vector3(x * 1.48, 0.99, 1.70), Color(1.0, 0.025, 0.018), 0.18)
		# Four metallic exhaust tips, two on each side.
		for x in [-0.70, -0.48, 0.48, 0.70]:
			_add_cylinder(root, 0.085, 0.085, 0.13, Vector3(x, 0.39, 1.77), Color(0.62, 0.67, 0.73), 0.22, Vector3(90, 0, 0))
		# Small central badge and subtle rear spoiler.
		_add_cylinder(root, 0.12, 0.12, 0.04, Vector3(0, 0.96, 1.72), Color(0.82, 0.86, 0.92), 0.2, Vector3(90, 0, 0))
		_add_box(root, Vector3(1.72, 0.07, 0.16), Vector3(0, 1.22, 1.35), Color(0.025, 0.035, 0.05), 0.28)

	else:
		# Rounded traffic-car body, roof and hood; cars approach front-first.
		var body_length := randf_range(2.85, 3.25)
		var body_width := randf_range(1.62, 1.82)
		_add_sphere(root, Vector3(0, 0.58, 0), Vector3(body_width, 0.82, body_length), paint)
		_add_sphere(root, Vector3(0, 0.93, -0.35), Vector3(body_width * 0.76, 0.68, 1.58), paint.lightened(0.08))
		_add_box(root, Vector3(body_width * 0.68, 0.46, 0.09), Vector3(0, 1.13, -0.28), Color(0.025, 0.075, 0.12), 0.12)
		_add_box(root, Vector3(body_width * 0.72, 0.42, 0.09), Vector3(0, 1.12, 0.62), Color(0.025, 0.07, 0.11), 0.12)
		_add_sphere(root, Vector3(0, 0.66, -1.20), Vector3(body_width * 0.92, 0.38, 0.78), paint.lightened(0.04))
		_add_box(root, Vector3(body_width * 0.92, 0.24, 0.20), Vector3(0, 0.43, -1.55), paint.darkened(0.12), 0.3)
		# Dark front grille with bright headlights facing the player.
		_add_box(root, Vector3(0.68, 0.22, 0.07), Vector3(0, 0.66, -1.64), Color(0.018, 0.024, 0.035), 0.3)
		for x in [-0.62, 0.62]:
			_add_box(root, Vector3(0.38, 0.14, 0.075), Vector3(x, 0.83, -1.62), Color(0.92, 0.97, 1.0), 0.18)
			_add_box(root, Vector3(0.34, 0.11, 0.07), Vector3(x, 0.55, 1.56), Color(1.0, 0.035, 0.025), 0.2)
		_add_box(root, Vector3(0.14, 0.16, 0.22), Vector3(-body_width * 0.54, 0.91, -0.48), paint.darkened(0.18), 0.3)
		_add_box(root, Vector3(0.14, 0.16, 0.22), Vector3(body_width * 0.54, 0.91, -0.48), paint.darkened(0.18), 0.3)

	var wheel_x := 1.02 if is_player else 0.94
	var wheel_radius := 0.37 if is_player else 0.32
	for x in [-wheel_x, wheel_x]:
		for z in [-1.0, 1.0]:
			_add_cylinder(root, wheel_radius, wheel_radius, 0.25, Vector3(x, 0.39, z), Color(0.012, 0.014, 0.02), 0.9, Vector3(0, 0, 90))
			_add_cylinder(root, wheel_radius * 0.58, wheel_radius * 0.58, 0.27, Vector3(x * 1.01, 0.39, z), Color(0.58, 0.63, 0.70), 0.28, Vector3(0, 0, 90))
			_add_cylinder(root, wheel_radius * 0.19, wheel_radius * 0.19, 0.28, Vector3(x * 1.01, 0.39, z), Color(0.10, 0.12, 0.15), 0.35, Vector3(0, 0, 90))

func _add_box(parent: Node3D, dimensions: Vector3, pos: Vector3, color: Color, roughness: float = 0.72, emission: Color = Color.BLACK) -> MeshInstance3D:
	var item := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = dimensions
	item.mesh = mesh
	item.position = pos
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = roughness
	material.metallic = 0.18
	if emission != Color.BLACK:
		material.emission_enabled = true
		material.emission = emission
		material.emission_energy_multiplier = 1.8
	item.material_override = material
	parent.add_child(item)
	return item

func _add_cylinder(parent: Node3D, top_radius: float, bottom_radius: float, height: float, pos: Vector3, color: Color, roughness: float = 0.7, rotation: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var item := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = top_radius
	mesh.bottom_radius = bottom_radius
	mesh.height = height
	mesh.radial_segments = 16
	item.mesh = mesh
	item.position = pos
	item.rotation_degrees = rotation
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = roughness
	item.material_override = material
	parent.add_child(item)
	return item

func _add_sphere(parent: Node3D, pos: Vector3, scale_value: Vector3, color: Color) -> MeshInstance3D:
	var item := MeshInstance3D.new()
	var mesh := SphereMesh.new()
	mesh.radius = 0.5
	mesh.height = 1.0
	item.mesh = mesh
	item.position = pos
	item.scale = scale_value
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.95
	item.material_override = material
	parent.add_child(item)
	return item

func _update_score() -> void:
	if score_label:
		score_label.text = "SCORE: %d   SPEED: %d" % [int(score), int(speed * 4.0)]

func _end_game() -> void:
	game_over = true
	message_label.text = "CRASH!\nSCORE: %d\nTAP TO RESTART" % int(score)
	left_button.text = "↻"
	right_button.text = "↻"
	for connection in left_button.pressed.get_connections():
		left_button.pressed.disconnect(connection["callable"])
	for connection in right_button.pressed.get_connections():
		right_button.pressed.disconnect(connection["callable"])
	left_button.pressed.connect(_restart)
	right_button.pressed.connect(_restart)

func _restart() -> void:
	get_tree().reload_current_scene()
