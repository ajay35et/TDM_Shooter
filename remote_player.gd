extends Node3D

var peer_id: int = 0
var display_name: String = "Opponent"
var local_player_ref: Node3D
var gun_muzzle: Node3D
var sfx_walk_3d: AudioStreamPlayer3D
var name_label: Label3D

var target_pos: Vector3 = Vector3.ZERO
var target_rot_y: float = 0.0
var is_moving_remote: bool = false
var _has_received_transform: bool = false

func _ready():
	target_pos = global_position
	build_visuals()
	setup_walk_sound()

func build_visuals():
	var char_path = "res://assets/thief/scene.gltf"
	if ResourceLoader.exists(char_path):
		var model = load(char_path).instantiate()
		model.name = "RemoteCharacterModel"
		model.scale = Vector3(0.65, 0.65, 0.65)
		model.position = Vector3(0, 0.0, 0)
		model.rotation.y = PI
		add_child(model)
	else:
		var box = CSGBox3D.new()
		box.size = Vector3(0.6, 1.4, 0.5)
		box.position = Vector3(0, 0.7, 0)
		var bmat = StandardMaterial3D.new()
		bmat.albedo_color = Color("FF3B30")
		box.material = bmat
		add_child(box)

	var gun_mesh = CSGBox3D.new()
	gun_mesh.size = Vector3(0.09, 0.12, 0.55)
	gun_mesh.position = Vector3(0.35, 0.95, -0.35)
	var gmat = StandardMaterial3D.new()
	gmat.albedo_color = Color("1F2421")
	gun_mesh.material = gmat
	add_child(gun_mesh)

	gun_muzzle = Node3D.new()
	gun_muzzle.position = Vector3(0.35, 0.95, -0.65)
	add_child(gun_muzzle)

	name_label = Label3D.new()
	name_label.name = "NameTag"
	name_label.text = display_name if display_name != "" else ("Player " + str(peer_id))
	name_label.position = Vector3(0, 2.15, 0)
	name_label.font_size = 38
	name_label.outline_size = 10
	name_label.modulate = Color(1.0, 0.35, 0.35)
	name_label.outline_modulate = Color(0.05, 0.05, 0.05)
	name_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	name_label.no_depth_test = true
	add_child(name_label)

	# Head Hitbox (1-Tap = 100 Damage)
	var head_area = Area3D.new()
	head_area.name = "RemoteHeadHitbox"
	head_area.collision_layer = 1
	head_area.collision_mask = 0
	head_area.monitoring = false
	head_area.monitorable = true
	head_area.set_meta("peer_id", peer_id)
	var head_col = CollisionShape3D.new()
	var head_shape = SphereShape3D.new()
	head_shape.radius = 0.42
	head_col.shape = head_shape
	head_col.position = Vector3(0, 1.55, 0)
	head_area.add_child(head_col)
	add_child(head_area)

	# Body Hitbox (2-Tap = 50 Damage)
	var body_area = Area3D.new()
	body_area.name = "RemoteBodyHitbox"
	body_area.collision_layer = 1
	body_area.collision_mask = 0
	body_area.monitoring = false
	body_area.monitorable = true
	body_area.set_meta("peer_id", peer_id)
	var body_col = CollisionShape3D.new()
	var body_shape = BoxShape3D.new()
	body_shape.size = Vector3(0.85, 1.15, 0.75)
	body_col.shape = body_shape
	body_col.position = Vector3(0, 0.75, 0)
	body_area.add_child(body_col)
	add_child(body_area)

func setup_walk_sound():
	sfx_walk_3d = AudioStreamPlayer3D.new()
	var path = "res://assets/sounds/walk.mp3"
	if ResourceLoader.exists(path):
		var stream = load(path)
		if stream is AudioStreamMP3:
			stream.loop = true
		sfx_walk_3d.stream = stream
	sfx_walk_3d.volume_db = -4.4
	sfx_walk_3d.unit_size = 6.0
	sfx_walk_3d.max_distance = 28.0
	add_child(sfx_walk_3d)

func update_transform(pos: Vector3, rot_y: float, moving: bool):
	target_pos = pos
	target_rot_y = rot_y
	is_moving_remote = moving
	if name_label and display_name != "":
		name_label.text = display_name
	if not _has_received_transform:
		_has_received_transform = true
		global_position = target_pos
		rotation.y = target_rot_y

func _process(delta):
	if _has_received_transform:
		global_position = global_position.lerp(target_pos, 18.0 * delta)
		rotation.y = lerp_angle(rotation.y, target_rot_y, 18.0 * delta)

	if sfx_walk_3d and sfx_walk_3d.stream:
		if visible and is_moving_remote:
			if not sfx_walk_3d.playing:
				sfx_walk_3d.play()
		else:
			if sfx_walk_3d.playing:
				sfx_walk_3d.stop()
