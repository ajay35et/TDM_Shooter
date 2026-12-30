extends CharacterBody3D

const BOT_SPEED = 4.2
const JUMP_VELOCITY = 5.5
const FIRE_INTERVAL = 0.85
const BOT_DAMAGE = 18

var gravity = ProjectSettings.get_setting("physics/3d/default_gravity")
var hp: int = 100
var fire_timer: float = 1.0
var strafe_dir: float = 1.0
var strafe_timer: float = 1.8
var jump_timer: float = 2.0
var is_dead: bool = false

var player_ref: Node3D
var gun_muzzle: Node3D
var sfx_walk_3d: AudioStreamPlayer3D
var is_solo_bot: bool = true

func _ready():
	name = "EnemyBot"
	floor_snap_length = 0.25
	build_visuals_and_hitboxes()
	setup_walk_sound()
	call_deferred("respawn_at_safe_spot")

func _get_space_state() -> PhysicsDirectSpaceState3D:
	return get_viewport().find_world_3d().direct_space_state

func _get_lowest_local_y(node: Node, current_transform: Transform3D) -> float:
	var min_y: float = INF
	if node is MeshInstance3D and node.mesh != null:
		var aabb: AABB = node.mesh.get_aabb()
		for x in [0, 1]:
			for y in [0, 1]:
				for z in [0, 1]:
					var corner := aabb.position + aabb.size * Vector3(x, y, z)
					var world_corner: Vector3 = current_transform * corner
					if world_corner.y < min_y:
						min_y = world_corner.y
	for child in node.get_children():
		if child is Node3D:
			var child_min := _get_lowest_local_y(child, current_transform * child.transform)
			if child_min < min_y:
				min_y = child_min
	return min_y

func _align_model_to_floor(model: Node3D) -> void:
	var lowest_y := _get_lowest_local_y(model, model.transform)
	if lowest_y != INF:
		model.position.y -= lowest_y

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
	sfx_walk_3d.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	add_child(sfx_walk_3d)

func build_visuals_and_hitboxes():
	var main_col = CollisionShape3D.new()
	var main_shape = CapsuleShape3D.new()
	main_shape.radius = 0.38
	main_shape.height = 1.2
	main_col.shape = main_shape
	main_col.position = Vector3(0, 0.6, 0)
	add_child(main_col)

	var char_path = "res://assets/thief/scene.gltf"
	if ResourceLoader.exists(char_path):
		var model = load(char_path).instantiate()
		model.scale = Vector3(0.5, 0.5, 0.5)
		model.rotation.y = PI
		add_child(model)
		_align_model_to_floor(model)
	else:
		var box = CSGBox3D.new()
		box.size = Vector3(0.5, 1.0, 0.4)
		box.position = Vector3(0, 0.5, 0)
		add_child(box)

	var gun_mesh = CSGBox3D.new()
	gun_mesh.size = Vector3(0.08, 0.11, 0.52)
	gun_mesh.position = Vector3(0.34, 0.72, -0.35)
	var gmat = StandardMaterial3D.new()
	gmat.albedo_color = Color("1F2421")
	gmat.metallic = 0.6
	gun_mesh.material = gmat
	add_child(gun_mesh)

	gun_muzzle = Node3D.new()
	gun_muzzle.position = Vector3(0.34, 0.72, -0.65)
	add_child(gun_muzzle)

	var head_area = Area3D.new()
	head_area.name = "HeadHitbox"
	head_area.collision_layer = 1
	head_area.collision_mask = 1
	head_area.set_meta("bot_ref", self)
	var head_col = CollisionShape3D.new()
	var head_shape = SphereShape3D.new()
	head_shape.radius = 0.36
	head_col.shape = head_shape
	head_col.position = Vector3(0, 1.15, 0)
	head_area.add_child(head_col)
	add_child(head_area)

	var body_area = Area3D.new()
	body_area.name = "BodyHitbox"
	body_area.collision_layer = 1
	body_area.collision_mask = 1
	body_area.set_meta("bot_ref", self)
	var body_col = CollisionShape3D.new()
	var body_shape = BoxShape3D.new()
	body_shape.size = Vector3(0.75, 0.85, 0.65)
	body_col.shape = body_shape
	body_col.position = Vector3(0, 0.55, 0)
	body_area.add_child(body_col)
	add_child(body_area)

func take_damage(amount: int) -> bool:
	if is_dead:
		return false
	hp -= amount
	if hp <= 0:
		hp = 0
		is_dead = true
		visible = false
		if sfx_walk_3d and sfx_walk_3d.playing:
			sfx_walk_3d.stop()
		get_tree().create_timer(3.0).timeout.connect(func():
			if player_ref and player_ref.has_method("is_match_over") and player_ref.is_match_over():
				return
			respawn_at_safe_spot()
		)
		return true
	return false

func respawn_at_safe_spot():
	hp = 100
	is_dead = false
	global_position = find_safe_spawn_position()
	velocity = Vector3.ZERO
	visible = true

func find_safe_spawn_position() -> Vector3:
	var space_state = _get_space_state()
	var sphere = SphereShape3D.new()
	sphere.radius = 0.85

	for i in range(25):
		var test_x = randf_range(-18, 18)
		var test_z = randf_range(-24, 16)
		var ray_from = Vector3(test_x, 12.0, test_z)
		var ray_to = Vector3(test_x, -2.0, test_z)

		var ray_query = PhysicsRayQueryParameters3D.create(ray_from, ray_to)
		ray_query.collision_mask = 1
		ray_query.exclude = [self]
		ray_query.collide_with_areas = false
		ray_query.collide_with_bodies = true
		var ground_hit = space_state.intersect_ray(ray_query)

		if ground_hit and ground_hit.position.y < 3.5:
			var candidate = ground_hit.position + Vector3(0, 0.05, 0)
			var shape_query = PhysicsShapeQueryParameters3D.new()
			shape_query.shape = sphere
			shape_query.transform = Transform3D(Basis.IDENTITY, candidate + Vector3(0, 0.85, 0))
			shape_query.collision_mask = 1
			shape_query.exclude = [self]
			shape_query.collide_with_areas = false
			shape_query.collide_with_bodies = true
			if space_state.intersect_shape(shape_query, 1).is_empty():
				return candidate

	return Vector3(0, 0.05, -18)

func _physics_process(delta):
	if is_dead or not is_solo_bot or not player_ref:
		return
	if player_ref.has_method("is_match_over") and player_ref.is_match_over():
		if sfx_walk_3d and sfx_walk_3d.playing:
			sfx_walk_3d.stop()
		return

	if not is_on_floor():
		velocity.y -= gravity * delta

	var to_player = player_ref.global_position - global_position
	to_player.y = 0
	var dist = to_player.length()
	if dist > 0.1:
		look_at(Vector3(player_ref.global_position.x, global_position.y, player_ref.global_position.z), Vector3.UP)

	jump_timer -= delta
	if jump_timer <= 0.0:
		if is_on_floor():
			velocity.y = JUMP_VELOCITY
		jump_timer = randf_range(1.8, 3.8)

	strafe_timer -= delta
	if strafe_timer <= 0:
		strafe_dir = -strafe_dir
		strafe_timer = randf_range(1.2, 2.4)

	var move_dir = Vector3.ZERO
	if dist > 10.0:
		move_dir = to_player.normalized()
	elif dist < 5.0:
		move_dir = -to_player.normalized()
	move_dir += transform.basis.x * strafe_dir * 0.75
	move_dir = move_dir.normalized()

	velocity.x = move_dir.x * BOT_SPEED
	velocity.z = move_dir.z * BOT_SPEED
	move_and_slide()

	if sfx_walk_3d and sfx_walk_3d.stream:
		var is_moving = Vector2(velocity.x, velocity.z).length() > 0.3 and is_on_floor()
		if is_moving:
			if not sfx_walk_3d.playing:
				sfx_walk_3d.play()
		else:
			if sfx_walk_3d.playing:
				sfx_walk_3d.stop()

	fire_timer -= delta
	if fire_timer <= 0.0 and dist < 35.0:
		if has_clear_line_of_sight():
			fire_timer = FIRE_INTERVAL
			shoot_at_player()
		else:
			fire_timer = 0.25

func has_clear_line_of_sight() -> bool:
	var start_pos = global_position + Vector3(0.0, 0.9, 0.0)
	var end_pos = player_ref.global_position + Vector3(0.0, 0.85, 0.0)
	var space_state = _get_space_state()
	var query = PhysicsRayQueryParameters3D.create(start_pos, end_pos)
	query.collision_mask = 1
	query.exclude = [self]
	query.collide_with_areas = false
	query.collide_with_bodies = true
	var result = space_state.intersect_ray(query)
	if result.is_empty():
		return false
	return result.collider == player_ref

func shoot_at_player():
	if not has_clear_line_of_sight():
		return
	var ray_start = global_position + Vector3(0.0, 0.9, 0.0)
	var visual_start = gun_muzzle.global_position
	var spread = Vector3(randf_range(-0.28, 0.28), randf_range(-0.18, 0.18), randf_range(-0.28, 0.28))
	var target_pos = player_ref.global_position + Vector3(0.0, 0.8, 0.0) + spread

	var space_state = _get_space_state()
	var query = PhysicsRayQueryParameters3D.create(ray_start, target_pos)
	query.collision_mask = 1
	query.exclude = [self]
	query.collide_with_areas = false
	query.collide_with_bodies = true
	var result = space_state.intersect_ray(query)

	if result:
		spawn_lightning_tracer(visual_start, result.position)
		if result.collider == player_ref and player_ref.has_method("apply_player_damage"):
			player_ref.apply_player_damage(BOT_DAMAGE, global_position)
	else:
		spawn_lightning_tracer(visual_start, target_pos)

func spawn_lightning_tracer(from_pos: Vector3, to_pos: Vector3):
	var dist = from_pos.distance_to(to_pos)
	if dist < 0.05:
		return
	var tracer = MeshInstance3D.new()
	var box_mesh = BoxMesh.new()
	box_mesh.size = Vector3(0.06, 0.06, dist)
	tracer.mesh = box_mesh

	var mat = StandardMaterial3D.new()
	mat.albedo_color = Color(0.25, 0.9, 1.0)
	mat.emission_enabled = true
	mat.emission = Color(0.15, 0.85, 1.0)
	mat.emission_energy_multiplier = 6.0
	tracer.material_override = mat

	get_parent().add_child(tracer)
	tracer.global_position = (from_pos + to_pos) / 2.0
	tracer.look_at(to_pos, Vector3.UP)
	get_tree().create_timer(0.08).timeout.connect(tracer.queue_free)
