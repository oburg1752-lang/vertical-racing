extends Node3D

const ROAD_WIDTH := 8.0
const ROAD_LENGTH := 100.0
const PLAYER_Z := 3.0
const LANES := [-2.4, 0.0, 2.4]

var player: Node3D
var camera: Camera3D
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

func _ready() -> void:
	_setup_world()
	_create_road()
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

	player.position.x = lerp(player.position.x, LANES[lane_index], min(delta * 10.0, 1.0))
	score += delta * speed
	speed = min(speed + delta * 0.12, 38.0)

	spawn_clock += delta
	if spawn_clock >= max(0.65, 1.35 - score / 1800.0):
		spawn_clock = 0.0
		_spawn_obstacle()

	for obstacle in obstacles.duplicate():
		obstacle.position.z += speed * delta
		if obstacle.position.z > 12.0:
			obstacles.erase(obstacle)
			obstacle.queue_free()
			continue
		if abs(obstacle.position.z - PLAYER_Z) < 1.7 and abs(obstacle.position.x - player.position.x) < 1.45:
			_end_game()
			return

	_update_score()

func _setup_world() -> void:
	var world := WorldEnvironment.new()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_SKY
	environment.sky = Sky.new()
	environment.sky.sky_material = ProceduralSkyMaterial.new()
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.72, 0.78, 0.88)
	environment.ambient_light_energy = 0.8
	world.environment = environment
	add_child(world)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48.0, -25.0, 0.0)
	sun.light_energy = 1.2
	add_child(sun)

func _create_road() -> void:
	_add_box(self, Vector3(ROAD_WIDTH, 0.3, ROAD_LENGTH), Vector3(0, -0.2, -42), Color(0.12, 0.13, 0.15))
	_add_box(self, Vector3(40, 0.2, ROAD_LENGTH), Vector3(0, -0.5, -42), Color(0.18, 0.42, 0.2))

	for x in [-4.15, 4.15]:
		_add_box(self, Vector3(0.18, 0.08, ROAD_LENGTH), Vector3(x, 0.0, -42), Color(1.0, 0.82, 0.12))

	for z in range(-88, 10, 8):
		_add_box(self, Vector3(0.10, 0.04, 3.2), Vector3(-1.2, 0.01, z), Color(0.9, 0.9, 0.9))
		_add_box(self, Vector3(0.10, 0.04, 3.2), Vector3(1.2, 0.01, z), Color(0.9, 0.9, 0.9))

func _create_player() -> void:
	player = Node3D.new()
	player.position = Vector3(0, 0.0, PLAYER_Z)
	add_child(player)
	_build_car(player, Color(0.05, 0.42, 0.95), true)

func _create_camera() -> void:
	camera = Camera3D.new()
	camera.position = Vector3(0, 6.8, 11.5)
	camera.look_at(Vector3(0, 0.5, -7), Vector3.UP)
	camera.fov = 68.0
	add_child(camera)
	camera.current = true

func _create_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)

	score_label = Label.new()
	score_label.position = Vector2(18, 18)
	score_label.add_theme_font_size_override("font_size", 28)
	score_label.add_theme_color_override("font_color", Color.WHITE)
	layer.add_child(score_label)

	message_label = Label.new()
	message_label.set_anchors_preset(Control.PRESET_CENTER)
	message_label.position = Vector2(-190, -110)
	message_label.size = Vector2(380, 150)
	message_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	message_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	message_label.add_theme_font_size_override("font_size", 32)
	message_label.add_theme_color_override("font_color", Color.WHITE)
	message_label.text = "VERTICAL RACING"
	layer.add_child(message_label)

	left_button = _make_control_button(layer, "◀", Vector2(22, -112))
	right_button = _make_control_button(layer, "▶", Vector2(-122, -112))
	left_button.pressed.connect(func(): _change_lane(-1))
	right_button.pressed.connect(func(): _change_lane(1))

	var hint := Label.new()
	hint.text = "TAP LEFT / RIGHT TO STEER"
	hint.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	hint.position = Vector2(0, -155)
	hint.size = Vector2(480, 28)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.add_theme_font_size_override("font_size", 15)
	hint.add_theme_color_override("font_color", Color.WHITE)
	layer.add_child(hint)

func _make_control_button(parent: Control, caption: String, offset: Vector2) -> Button:
	var button := Button.new()
	button.text = caption
	button.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	button.position = offset
	button.size = Vector2(100, 88)
	button.add_theme_font_size_override("font_size", 38)
	parent.add_child(button)
	return button

func _change_lane(direction: int) -> void:
	if game_over:
		return
	lane_index = clampi(lane_index + direction, 0, 2)

func _spawn_obstacle() -> void:
	var obstacle := Node3D.new()
	var lane := randi_range(0, 2)
	obstacle.position = Vector3(LANES[lane], 0.0, -58.0)
	add_child(obstacle)
	_build_car(obstacle, Color(0.9, 0.16, 0.12), false)
	obstacles.append(obstacle)

func _build_car(root: Node3D, paint: Color, is_player: bool) -> void:
	var body_color := paint
	_add_box(root, Vector3(1.55, 0.62, 2.8), Vector3(0, 0.68, 0), body_color)
	_add_box(root, Vector3(1.18, 0.58, 1.35), Vector3(0, 1.22, -0.18), Color(0.12, 0.19, 0.25))
	_add_box(root, Vector3(1.05, 0.08, 0.08), Vector3(0, 1.28, 0.53), Color(0.55, 0.8, 0.95))

	for x in [-0.82, 0.82]:
		for z in [-0.9, 0.9]:
			_add_box(root, Vector3(0.22, 0.48, 0.58), Vector3(x, 0.38, z), Color(0.025, 0.025, 0.03))

	if is_player:
		_add_box(root, Vector3(0.28, 0.12, 0.08), Vector3(-0.48, 0.78, 1.42), Color(1.0, 0.95, 0.7))
		_add_box(root, Vector3(0.28, 0.12, 0.08), Vector3(0.48, 0.78, 1.42), Color(1.0, 0.95, 0.7))

func _add_box(parent: Node3D, dimensions: Vector3, pos: Vector3, color: Color) -> MeshInstance3D:
	var mesh_instance := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = dimensions
	mesh_instance.mesh = mesh
	mesh_instance.position = pos
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.72
	mesh_instance.material_override = material
	parent.add_child(mesh_instance)
	return mesh_instance

func _update_score() -> void:
	if score_label:
		score_label.text = "SCORE: %d   SPEED: %d" % [int(score), int(speed * 4.0)]

func _end_game() -> void:
	game_over = true
	message_label.text = "CRASH!\nSCORE: %d\nTAP TO RESTART" % int(score)
	left_button.text = "↻"
	right_button.text = "↻"
	left_button.pressed.disconnect_all()
	right_button.pressed.disconnect_all()
	left_button.pressed.connect(_restart)
	right_button.pressed.connect(_restart)

func _restart() -> void:
	get_tree().reload_current_scene()
