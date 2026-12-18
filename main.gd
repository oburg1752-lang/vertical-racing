extends Node3D

# OBURG1752 RACING — free-drive city prototype
const CITY_LIMIT := 420.0
const ROAD_SPACING := 70.0
const ROAD_WIDTH := 20.0

var car: Node3D
var car_visual: Node3D
var camera: Camera3D
var camera_mode := 2
var cockpit_root: Node3D
var speed_bar: ProgressBar
var camera_mode_button: Button
var speed_kmh := 0.0
var steering := 0.0
var throttle_pressed := false
var brake_pressed := false
var left_pressed := false
var right_pressed := false
var speed_label: Label
var gear_label: Label
var heading_label: Label
var touch_buttons: Array[Button] = []
var building_footprints: Array[Rect2] = []
var wheel_nodes: Array[Node3D] = []
const WHEEL_RADIUS := 0.36

func _ready() -> void:
	randomize()
	_setup_environment()
	_create_city_ground()
	_create_roads()
	_create_city()
	_create_player()
	_create_camera()
	_create_hud()
	_create_cockpit()

func _physics_process(delta: float) -> void:
	if car == null:
		return

	var throttle := Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP) or throttle_pressed
	var brake := Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN) or brake_pressed
	var left := Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT) or left_pressed
	var right := Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT) or right_pressed

	var forward := -car.global_transform.basis.z
	var velocity: Vector3 = car.get_meta("velocity", Vector3.ZERO)
	var forward_speed := velocity.dot(forward)
	var acceleration := 25.0
	var max_forward_speed := 83.33
	var max_reverse_speed := -11.0

	if throttle:
		if forward_speed < -0.5:
			velocity += forward * acceleration * 1.8 * delta
		else:
			velocity += forward * acceleration * delta
	if brake:
		if forward_speed > 0.8:
			velocity -= forward * acceleration * 2.2 * delta
		else:
			velocity -= forward * acceleration * 0.65 * delta

	# Natural rolling resistance and low-speed settling.
	velocity = velocity.move_toward(Vector3.ZERO, (1.0 if throttle or brake else 3.2) * delta)
	var current_forward := velocity.dot(forward)
	if current_forward > max_forward_speed:
		velocity -= forward * (current_forward - max_forward_speed)
	elif current_forward < max_reverse_speed:
		velocity -= forward * (current_forward - max_reverse_speed)

	var speed_factor := clampf(absf(current_forward) / 32.0, 0.0, 1.0)
	var steer_input := float(right) - float(left)
	# Progressive steering: calm and predictable at speed, responsive when manoeuvring slowly.
	steering = lerpf(steering, steer_input, minf(delta * 3.6, 1.0))
	if absf(current_forward) > 0.8:
		var direction_sign := 1.0 if current_forward >= 0.0 else -1.0
		var high_speed_steer := lerpf(1.0, 0.58, speed_factor)
		car.rotate_y(-steering * 1.05 * high_speed_steer * direction_sign * delta)

	# BMW-style road grip: strongly suppress lateral slip while keeping forward momentum.
	forward = -car.global_transform.basis.z
	var longitudinal := forward * velocity.dot(forward)
	var lateral := velocity - longitudinal
	var grip_strength := lerpf(19.0, 13.5, speed_factor)
	velocity = longitudinal + lateral.move_toward(Vector3.ZERO, grip_strength * delta)

	var next_position := car.global_position + velocity * delta
	next_position.y = 0.0
	if _is_blocked(next_position):
		velocity = Vector3.ZERO
		next_position = car.global_position
	if absf(next_position.x) > CITY_LIMIT or absf(next_position.z) > CITY_LIMIT:
		velocity *= 0.35
		next_position.x = clampf(next_position.x, -CITY_LIMIT, CITY_LIMIT)
		next_position.z = clampf(next_position.z, -CITY_LIMIT, CITY_LIMIT)
	car.global_position = next_position
	car.set_meta("velocity", velocity)
	speed_kmh = velocity.length() * 3.6

	if car_visual:
		car_visual.rotation.z = lerpf(car_visual.rotation.z, -steering * 0.055 * speed_factor, minf(delta * 5.0, 1.0))
	# Rotate all detected wheel pivots according to the actual distance travelled.
	# Reverse motion naturally reverses the wheel rotation.
	var wheel_angle := -current_forward * delta / WHEEL_RADIUS
	for wheel_node in wheel_nodes:
		if is_instance_valid(wheel_node):
			wheel_node.rotate_object_local(Vector3.RIGHT, wheel_angle)
	_update_hud()

func _process(delta: float) -> void:
	if camera and car:
		if camera_mode == 1:
			# Driver eye position: behind the dashboard, looking through the windshield.
			camera.global_transform = car.global_transform * Transform3D(Basis.IDENTITY, Vector3(0.0, 1.48, 0.28))
			camera.look_at(camera.global_position - car.global_transform.basis.z * 12.0 + Vector3.UP * 0.05, Vector3.UP)
		elif camera_mode == 2:
			var close_pos := car.global_position + car.global_transform.basis.z * 5.0 + Vector3.UP * 2.4
			# Keep the camera locked to the car so acceleration cannot leave it lagging behind.
			camera.global_position = close_pos
			camera.look_at(car.global_position + Vector3.UP * 0.95, Vector3.UP)
		else:
			var far_pos := car.global_position + car.global_transform.basis.z * 10.8 + Vector3.UP * 5.8
			camera.global_position = far_pos
			camera.look_at(car.global_position + Vector3.UP * 1.2 - car.global_transform.basis.z * 5.0, Vector3.UP)
		if camera:
			# Layer 1: city + cockpit. Layer 2: exterior BMW model.
			# Hide only the exterior body in driver view so it cannot cover the wheel/dashboard.
			camera.cull_mask = 1 if camera_mode == 1 else 3
		if cockpit_root:
			cockpit_root.visible = camera_mode == 1
		if camera_mode_button:
			camera_mode_button.text = "КАМЕРА: %d/3  •  СМЕНИТЬ" % camera_mode

func _setup_environment() -> void:
	var world := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.018, 0.035, 0.09)
	sky_mat.sky_horizon_color = Color(0.34, 0.22, 0.20)
	sky_mat.ground_bottom_color = Color(0.025, 0.03, 0.045)
	sky_mat.ground_horizon_color = Color(0.16, 0.12, 0.11)
	sky.sky_material = sky_mat
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.62, 0.64, 0.72)
	env.ambient_light_energy = 0.7
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.0
	env.glow_enabled = true
	env.glow_intensity = 0.35
	env.fog_enabled = true
	env.fog_light_color = Color(0.32, 0.28, 0.25)
	env.fog_density = 0.0018
	world.environment = env
	add_child(world)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48.0, -28.0, 0.0)
	sun.light_color = Color(1.0, 0.82, 0.67)
	sun.light_energy = 1.15
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 110.0
	add_child(sun)

func _create_city_ground() -> void:
	_add_box(self, Vector3(CITY_LIMIT * 2.0, 0.5, CITY_LIMIT * 2.0), Vector3(0, -0.42, 0), Color(0.13, 0.15, 0.16), 0.96)

func _create_roads() -> void:
	var road_mat := _material(Color(0.075, 0.082, 0.09), 0.82)
	var sidewalk_mat := _material(Color(0.34, 0.34, 0.32), 0.9)
	var line_mat := _material(Color(0.82, 0.78, 0.62), 0.72)
	for i in range(-2, 3):
		var p := float(i) * ROAD_SPACING
		_add_box(self, Vector3(ROAD_WIDTH, 0.12, CITY_LIMIT * 2.0), Vector3(p, -0.12, 0), road_mat)
		_add_box(self, Vector3(CITY_LIMIT * 2.0, 0.12, ROAD_WIDTH), Vector3(0, -0.12, p), road_mat)
		# Dashed lane separators and continuous road-edge markings.
		for lane_offset in [-5.0, 5.0]:
			for dash in range(-int(CITY_LIMIT / 10.0), int(CITY_LIMIT / 10.0) + 1):
				_add_box(self, Vector3(0.12, 0.018, 4.0), Vector3(p + lane_offset, -0.045, float(dash) * 10.0), line_mat)
				_add_box(self, Vector3(4.0, 0.018, 0.12), Vector3(float(dash) * 10.0, -0.045, p + lane_offset), line_mat)
		for edge in [-9.1, 9.1]:
			_add_box(self, Vector3(0.16, 0.02, CITY_LIMIT * 2.0), Vector3(p + edge, -0.044, 0), Color(0.88, 0.87, 0.79), 0.8)
			_add_box(self, Vector3(CITY_LIMIT * 2.0, 0.02, 0.16), Vector3(0, -0.044, p + edge), Color(0.88, 0.87, 0.79), 0.8)
		# Sidewalks and curbs on both sides of each street.
		for side in [-1.0, 1.0]:
			_add_box(self, Vector3(2.2, 0.22, CITY_LIMIT * 2.0), Vector3(p + side * 11.1, -0.03, 0), sidewalk_mat)
			_add_box(self, Vector3(CITY_LIMIT * 2.0, 0.22, 2.2), Vector3(0, -0.03, p + side * 11.1), sidewalk_mat)
		# Broken center markings, kept subtle like real city roads.
		for z in range(-int(CITY_LIMIT / 10.0), int(CITY_LIMIT / 10.0) + 1):
			_add_box(self, Vector3(0.13, 0.015, 3.2), Vector3(p, -0.045, float(z) * 10.0), line_mat)
		for x in range(-int(CITY_LIMIT / 10.0), int(CITY_LIMIT / 10.0) + 1):
			_add_box(self, Vector3(3.2, 0.015, 0.13), Vector3(float(x) * 10.0, -0.045, p), line_mat)

	# Crosswalks at the central junction.
	for n in range(7):
		var offset := -7.2 + float(n) * 2.4
		_add_box(self, Vector3(1.1, 0.025, 5.5), Vector3(offset, -0.035, -11.8), Color(0.82, 0.82, 0.78), 0.85)
		_add_box(self, Vector3(5.5, 0.025, 1.1), Vector3(11.8, -0.035, offset), Color(0.82, 0.82, 0.78), 0.85)

func _create_city() -> void:
	for gx in range(-2, 2):
		for gz in range(-2, 2):
			var cx := float(gx) * ROAD_SPACING + ROAD_SPACING * 0.5
			var cz := float(gz) * ROAD_SPACING + ROAD_SPACING * 0.5
			_create_building(Vector3(cx - 16.0, 0, cz - 15.0), randf_range(13.0, 27.0), randf_range(17.0, 22.0), randf_range(16.0, 22.0), gx + gz)
			_create_building(Vector3(cx + 15.0, 0, cz + 14.0), randf_range(8.0, 17.0), randf_range(18.0, 23.0), randf_range(17.0, 22.0), gx - gz + 2)
			_create_tree(Vector3(cx + 2.0, 0, cz - 25.0))
			_create_street_light(Vector3(cx - 4.0, 0, cz - 24.0))

func _create_building(pos: Vector3, height: float, width: float, depth: float, style: int) -> void:
	building_footprints.append(Rect2(Vector2(pos.x - width * 0.5 - 2.0, pos.z - depth * 0.5 - 2.0), Vector2(width + 4.0, depth + 4.0)))
	var root := Node3D.new()
	root.position = pos
	add_child(root)
	var palettes := [
		Color(0.38, 0.39, 0.40), Color(0.52, 0.47, 0.40),
		Color(0.27, 0.31, 0.35), Color(0.58, 0.57, 0.52)
	]
	var wall: Color = palettes[posmod(style, palettes.size())]
	var floors := maxi(2, int(height / 3.2))
	_add_box(root, Vector3(width, height, depth), Vector3(0, height * 0.5, 0), wall, 0.88)
	_add_box(root, Vector3(width + 0.35, 0.45, depth + 0.35), Vector3(0, 0.25, 0), Color(0.19, 0.20, 0.21), 0.85)
	_add_box(root, Vector3(width + 0.5, 0.35, depth + 0.5), Vector3(0, height + 0.12, 0), Color(0.20, 0.22, 0.24), 0.8)
	# Visible floor bands and facade corner columns.
	for floor_band in range(1, floors):
		var band_y := float(floor_band) * 3.0
		_add_box(root, Vector3(width + 0.18, 0.12, depth + 0.18), Vector3(0, band_y, 0), Color(0.24, 0.25, 0.26), 0.72)
	for facade_x in [-width * 0.5 + 0.45, width * 0.5 - 0.45]:
		_add_box(root, Vector3(0.22, height - 0.8, 0.24), Vector3(facade_x, height * 0.5, depth * 0.5 + 0.08), Color(0.25, 0.27, 0.28), 0.78)
	var glass := _material(Color(0.035, 0.09, 0.13), 0.18, 0.45)
	var lit_glass := _material(Color(0.75, 0.57, 0.30), 0.24, 0.15, Color(0.55, 0.32, 0.12))
	var columns := maxi(3, int(width / 3.5))
	for floor_index in range(floors):
		var y := 1.8 + float(floor_index) * 3.0
		for col in range(columns):
			var x := -width * 0.5 + 2.0 + float(col) * ((width - 4.0) / float(maxi(columns - 1, 1)))
			var window_mat := lit_glass if randf() < 0.16 else glass
			_add_box(root, Vector3(1.35, 1.65, 0.08), Vector3(x, y, depth * 0.5 + 0.045), window_mat)
			_add_box(root, Vector3(1.35, 1.65, 0.08), Vector3(x, y, -depth * 0.5 - 0.045), glass)
			_add_box(root, Vector3(1.48, 0.10, 0.18), Vector3(x, y - 0.88, depth * 0.5 + 0.08), Color(0.22, 0.24, 0.25), 0.7)
	# Side windows make the buildings look complete from every driving angle.
	var side_rows := maxi(2, int(depth / 3.8))
	for floor_index in range(floors):
		var side_y := 1.8 + float(floor_index) * 3.0
		for side_index in range(side_rows):
			var side_z := -depth * 0.5 + 2.0 + float(side_index) * ((depth - 4.0) / float(maxi(side_rows - 1, 1)))
			_add_box(root, Vector3(0.08, 1.55, 1.3), Vector3(width * 0.5 + 0.045, side_y, side_z), glass)
			_add_box(root, Vector3(0.08, 1.55, 1.3), Vector3(-width * 0.5 - 0.045, side_y, side_z), glass)
	# Shopfront glass on street level.
	for x in [-width * 0.28, 0.0, width * 0.28]:
		_add_box(root, Vector3(width * 0.22, 2.3, 0.07), Vector3(x, 1.35, depth * 0.5 + 0.06), glass)
	_add_box(root, Vector3(width * 0.9, 0.32, 0.18), Vector3(0, 2.75, depth * 0.5 + 0.14), Color(0.12, 0.16, 0.18), 0.55)
	# Selected buildings receive projecting balconies and dark metal rails.
	if posmod(style, 2) == 0:
		for balcony_floor in range(1, floors):
			if balcony_floor % 2 == 0:
				var balcony_y := float(balcony_floor) * 3.0
				_add_box(root, Vector3(width * 0.72, 0.14, 1.0), Vector3(0, balcony_y, depth * 0.5 + 0.48), Color(0.31, 0.33, 0.34), 0.72)
				_add_box(root, Vector3(width * 0.72, 0.72, 0.08), Vector3(0, balcony_y + 0.42, depth * 0.5 + 0.92), Color(0.12, 0.15, 0.17), 0.35)

func _create_tree(pos: Vector3) -> void:
	var root := Node3D.new()
	root.position = pos
	add_child(root)
	_add_cylinder(root, 0.16, 0.22, 2.4, Vector3(0, 1.2, 0), Color(0.25, 0.16, 0.10))
	_add_sphere(root, Vector3(0, 3.1, 0), Vector3(2.5, 2.6, 2.3), Color(0.12, 0.25, 0.16), 0.95)

func _create_street_light(pos: Vector3) -> void:
	var root := Node3D.new()
	root.position = pos
	add_child(root)
	_add_cylinder(root, 0.07, 0.09, 5.8, Vector3(0, 2.9, 0), Color(0.10, 0.11, 0.12))
	_add_box(root, Vector3(1.25, 0.12, 0.22), Vector3(0.48, 5.75, 0), Color(0.17, 0.18, 0.18))
	_add_box(root, Vector3(0.78, 0.08, 0.18), Vector3(0.8, 5.66, 0), Color(1.0, 0.78, 0.48), 0.25, Color(1.0, 0.65, 0.30))

func _create_player() -> void:
	car = Node3D.new()
	car.position = Vector3(0, 0.0, 0)
	add_child(car)
	car.set_meta("velocity", Vector3.ZERO)
	var packed := load("res://bmw-m4.glb") as PackedScene
	if packed:
		car_visual = packed.instantiate() as Node3D
		if car_visual:
			car_visual.rotation_degrees.y = 180.0
			car.add_child(car_visual)
			var bounds := _get_visual_bounds(car_visual)
			var size := maxf(bounds.size.x, bounds.size.z)
			if size > 0.001:
				car_visual.scale = Vector3.ONE * (5.3 / size)
			else:
				car_visual.scale = Vector3.ONE * 0.48
	else:
		push_warning("BMW GLB failed to load; using a simple temporary placeholder.")
		car_visual = Node3D.new()
		car.add_child(car_visual)
		_add_box(car_visual, Vector3(2.0, 0.65, 4.2), Vector3(0, 0.7, 0), Color(0.025, 0.12, 0.65), 0.22)
		_add_box(car_visual, Vector3(1.4, 0.65, 1.8), Vector3(0, 1.2, -0.25), Color(0.025, 0.07, 0.11), 0.15)
		for x in [-1.0, 1.0]:
			for z in [-1.35, 1.35]:
				var wheel := _add_cylinder(car_visual, 0.42, 0.42, 0.25, Vector3(x, 0.4, z), Color(0.015, 0.015, 0.018), 0.85)
				wheel.rotation_degrees = Vector3(0, 0, 90)
				wheel_nodes.append(wheel)
	if car_visual:
		_set_car_render_layer(car_visual)
		_find_wheel_nodes(car_visual)

func _set_car_render_layer(root: Node) -> void:
	for node in root.find_children("*", "VisualInstance3D", true, false):
		var visual := node as VisualInstance3D
		visual.layers = 2

func _find_wheel_nodes(root: Node3D) -> void:
	# GLB wheel meshes are usually separate nodes with wheel/tire/rim in their names.
	# Collect the named wheel nodes, while avoiding duplicate nested wheel pivots.
	var candidates: Array[Node] = root.find_children("*", "Node3D", true, false)
	for candidate in candidates:
		var node_name := candidate.name.to_lower()
		if not (node_name.contains("wheel") or node_name.contains("tire") or node_name.contains("tyre") or node_name.contains("rim")):
			continue
		var has_wheel_ancestor := false
		var parent_node := candidate.get_parent()
		while parent_node and parent_node != root:
			var parent_name := parent_node.name.to_lower()
			if parent_name.contains("wheel") or parent_name.contains("tire") or parent_name.contains("tyre") or parent_name.contains("rim"):
				has_wheel_ancestor = true
				break
			parent_node = parent_node.get_parent()
		if not has_wheel_ancestor:
			var wheel_pivot := candidate as Node3D
			if wheel_pivot and not wheel_nodes.has(wheel_pivot):
				wheel_nodes.append(wheel_pivot)
	if wheel_nodes.is_empty():
		push_warning("No named wheel nodes found in BMW GLB; wheel rotation is not available for this model.")

func _get_visual_bounds(root: Node3D) -> AABB:
	var combined := AABB()
	var found := false
	for node in root.find_children("*", "VisualInstance3D", true, false):
		var visual := node as VisualInstance3D
		var rel := root.global_transform.affine_inverse() * visual.global_transform
		var bounds := rel * visual.get_aabb()
		if not found:
			combined = bounds
			found = true
		else:
			combined = combined.merge(bounds)
	return combined


func _create_cockpit() -> void:
	cockpit_root = Node3D.new()
	camera.add_child(cockpit_root)
	var dash_mat := _material(Color(0.025, 0.032, 0.04), 0.34, 0.18)
	var trim_mat := _material(Color(0.12, 0.14, 0.16), 0.28, 0.62)
	var screen_mat := _material(Color(0.015, 0.09, 0.12), 0.22, 0.25, Color(0.02, 0.25, 0.38))
	# Dashboard is deliberately broad and close to the driver camera.
	_add_box(cockpit_root, Vector3(1.85, 0.22, 0.38), Vector3(0, -0.67, -0.88), dash_mat)
	_add_box(cockpit_root, Vector3(0.72, 0.16, 0.035), Vector3(0, -0.52, -0.94), screen_mat)
	# Steering wheel faces the driver (the camera looks along local -Z).
	var wheel := MeshInstance3D.new()
	var wheel_mesh := TorusMesh.new()
	wheel_mesh.inner_radius = 0.285
	wheel_mesh.outer_radius = 0.355
	wheel_mesh.rings = 40
	wheel_mesh.ring_segments = 16
	wheel.mesh = wheel_mesh
	wheel.position = Vector3(0, -0.39, -0.96)
	wheel.material_override = trim_mat
	cockpit_root.add_child(wheel)
	_add_box(cockpit_root, Vector3(0.055, 0.29, 0.055), Vector3(0, -0.39, -0.98), trim_mat)
	_add_box(cockpit_root, Vector3(0.34, 0.055, 0.055), Vector3(0, -0.39, -0.98), trim_mat)
	_add_sphere(cockpit_root, Vector3(0, -0.39, -0.99), Vector3(0.13, 0.13, 0.07), Color(0.055, 0.07, 0.085), 0.3)
	# Instrument binnacles behind the steering wheel.
	_add_box(cockpit_root, Vector3(0.30, 0.17, 0.035), Vector3(-0.25, -0.12, -0.92), screen_mat)
	_add_box(cockpit_root, Vector3(0.30, 0.17, 0.035), Vector3(0.25, -0.12, -0.92), screen_mat)
	cockpit_root.visible = false

func _cycle_camera() -> void:
	camera_mode += 1
	if camera_mode > 3:
		camera_mode = 1
	if cockpit_root:
		cockpit_root.visible = camera_mode == 1

func _create_camera() -> void:
	camera = Camera3D.new()
	camera.position = Vector3(0, 5.5, 10.0)
	camera.fov = 72.0
	camera.near = 0.1
	camera.far = 900.0
	add_child(camera)
	camera.current = true
	camera.look_at(Vector3(0, 1, -6), Vector3.UP)

func _create_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var brand := Label.new()
	brand.text = "OBURG1752  |  FREE CITY DRIVE"
	brand.position = Vector2(22, 18)
	brand.add_theme_font_size_override("font_size", 22)
	brand.add_theme_color_override("font_color", Color(0.9, 0.94, 1.0))
	layer.add_child(brand)

	speed_label = Label.new()
	speed_label.position = Vector2(22, 52)
	speed_label.add_theme_font_size_override("font_size", 42)
	speed_label.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0))
	layer.add_child(speed_label)
	speed_bar = ProgressBar.new()
	speed_bar.position = Vector2(24, 106)
	speed_bar.size = Vector2(220, 16)
	speed_bar.min_value = 0
	speed_bar.max_value = 300
	speed_bar.show_percentage = false
	layer.add_child(speed_bar)
	gear_label = Label.new()
	gear_label.position = Vector2(24, 101)
	gear_label.add_theme_font_size_override("font_size", 17)
	gear_label.add_theme_color_override("font_color", Color(0.5, 0.8, 1.0))
	layer.add_child(gear_label)
	heading_label = Label.new()
	heading_label.text = "WASD / ARROWS  •  TOUCH CONTROLS"
	heading_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	heading_label.position = Vector2(-190, -34)
	heading_label.size = Vector2(380, 28)
	heading_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	heading_label.add_theme_font_size_override("font_size", 14)
	heading_label.add_theme_color_override("font_color", Color(0.88, 0.9, 0.94))
	layer.add_child(heading_label)

	_make_touch_button(layer, "◀", Vector2(22, -112), Control.PRESET_BOTTOM_LEFT, "left")
	_make_touch_button(layer, "▶", Vector2(132, -112), Control.PRESET_BOTTOM_LEFT, "right")
	_make_touch_button(layer, "BRAKE", Vector2(-230, -112), Control.PRESET_BOTTOM_RIGHT, "brake")
	_make_touch_button(layer, "GAS", Vector2(-112, -112), Control.PRESET_BOTTOM_RIGHT, "gas")
	_update_hud()
	camera_mode_button = Button.new()
	camera_mode_button.text = "КАМЕРА: 2/3  •  СМЕНИТЬ"
	camera_mode_button.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	camera_mode_button.position = Vector2(-220, 18)
	camera_mode_button.size = Vector2(202, 54)
	camera_mode_button.add_theme_font_size_override("font_size", 15)
	camera_mode_button.pressed.connect(_cycle_camera)
	layer.add_child(camera_mode_button)

func _make_touch_button(layer: CanvasLayer, caption: String, offset: Vector2, anchor: int, action: String) -> void:
	var button := Button.new()
	button.text = caption
	button.set_anchors_preset(anchor)
	button.position = offset
	button.size = Vector2(96, 82)
	button.add_theme_font_size_override("font_size", 20)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.035, 0.055, 0.075, 0.82)
	style.border_color = Color(0.72, 0.78, 0.85, 0.85)
	style.set_border_width_all(2)
	style.set_corner_radius_all(16)
	button.add_theme_stylebox_override("normal", style)
	button.add_theme_stylebox_override("pressed", style)
	match action:
		"left":
			button.button_down.connect(func(): left_pressed = true)
			button.button_up.connect(func(): left_pressed = false)
		"right":
			button.button_down.connect(func(): right_pressed = true)
			button.button_up.connect(func(): right_pressed = false)
		"gas":
			button.button_down.connect(func(): throttle_pressed = true)
			button.button_up.connect(func(): throttle_pressed = false)
		"brake":
			button.button_down.connect(func(): brake_pressed = true)
			button.button_up.connect(func(): brake_pressed = false)
	layer.add_child(button)
	touch_buttons.append(button)

func _update_hud() -> void:
	if speed_label:
		speed_label.text = "%03d  /  300 KM/H" % mini(int(speed_kmh), 300)
	if speed_bar:
		speed_bar.value = clampf(speed_kmh, 0.0, 300.0)
	if gear_label:
		var velocity: Vector3 = car.get_meta("velocity", Vector3.ZERO) if car else Vector3.ZERO
		var forward_speed := velocity.dot(-car.global_transform.basis.z) if car else 0.0
		var gear := "R" if forward_speed < -1.0 else ("D" if forward_speed > 1.0 else "N")
		gear_label.text = "KM/H     GEAR %s" % gear

func _material(color: Color, roughness: float = 0.7, metallic: float = 0.0, emission: Color = Color.BLACK) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = roughness
	mat.metallic = metallic
	if emission != Color.BLACK:
		mat.emission_enabled = true
		mat.emission = emission
		mat.emission_energy_multiplier = 1.0
	return mat

func _add_box(parent: Node3D, size: Vector3, pos: Vector3, material_or_color: Variant, roughness: float = 0.75, emission: Color = Color.BLACK) -> MeshInstance3D:
	var mesh_instance := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh_instance.mesh = mesh
	mesh_instance.position = pos
	if material_or_color is StandardMaterial3D:
		mesh_instance.material_override = material_or_color
	else:
		mesh_instance.material_override = _material(material_or_color as Color, roughness, 0.0, emission)
	parent.add_child(mesh_instance)
	return mesh_instance

func _add_cylinder(parent: Node3D, top_radius: float, bottom_radius: float, height: float, pos: Vector3, color: Color, roughness: float = 0.7) -> MeshInstance3D:
	var item := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = top_radius
	mesh.bottom_radius = bottom_radius
	mesh.height = height
	mesh.radial_segments = 12
	item.mesh = mesh
	item.position = pos
	item.material_override = _material(color, roughness)
	parent.add_child(item)
	return item

func _add_sphere(parent: Node3D, pos: Vector3, scale_value: Vector3, color: Color, roughness: float = 0.85) -> MeshInstance3D:
	var item := MeshInstance3D.new()
	var mesh := SphereMesh.new()
	mesh.radius = 0.5
	mesh.height = 1.0
	item.mesh = mesh
	item.position = pos
	item.scale = scale_value
	item.material_override = _material(color, roughness)
	parent.add_child(item)
	return item

func _is_blocked(position: Vector3) -> bool:
	var point := Vector2(position.x, position.z)
	for footprint in building_footprints:
		if footprint.has_point(point):
			return true
	return false
