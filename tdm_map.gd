extends Node3D

const CONTAINER_FILES := [
	"container_red_baseColor.png",
	"container_blue_baseColor.png",
	"container_gray_baseColor.png",
	"container_green_baseColor.png",
	"container_orange_baseColor.png",
	"container_yellow_baseColor.png",
]
const NORMAL_FILE := "container_normal.png"

const SEARCH_DIRS := [
	"res://assets/containers/",
	"res://assets/",
	"res://",
]

const JUNGLE_BUILDINGS_DIR := "res://assets/jungle/buildings/"
const JUNGLE_TREES_DIR     := "res://assets/jungle/trees/"
const JUNGLE_ANIMALS_DIR   := "res://assets/jungle/animals/"
const JUNGLE_FENCES_DIR    := "res://assets/jungle/fences/"

const JUNGLE_BUILDING_MODELS := [
	"Barn.obj",
	"BigBarn.obj",
	"ChickenCoop.obj",
	"OpenBarn.obj",
	"Silo.obj",
	"Silo_House.obj",
	"SmallBarn.obj",
	"TowerWindmill.obj",
	"WaterTower.obj",
	"Well.obj",
	"Windmill.obj",
]

const JUNGLE_FENCE_MODELS := [
	"Fence.obj",
	"Fence2.obj",
]

const JUNGLE_ANIMAL_MODELS := [
	"Alpaca.gltf",
	"Bull.gltf",
	"Cow.gltf",
	"Deer.gltf",
	"Donkey.gltf",
	"Fox.gltf",
	"Horse.gltf",
	"Horse_White.gltf",
	"Husky.gltf",
	"ShibaInu.gltf",
	"Stag.gltf",
	"Wolf.gltf",
]

const ANIMAL_KILL_SOUND_GROUPS := [
	[
		"res://assets/jungle/animals/kyu.mp3",
		"res://assets/jungle/kyu.mp3",
		"res://assets/audio/kyu.mp3",
		"res://assets/kyu.mp3",
		"res://kyu.mp3",
	],
	[
		"res://assets/jungle/animals/kyu2.mp3",
		"res://assets/jungle/kyu2.mp3",
		"res://assets/audio/kyu2.mp3",
		"res://assets/kyu2.mp3",
		"res://kyu2.mp3",
	],
]

const JUNGLE_HALF_X := 60.0
const JUNGLE_HALF_Z := 80.0
const MAX_JUNGLE_ANIMALS := 3
const ANIMAL_MAX_HP := 3

const JUNGLE_BIRCH_TREES := [
	"Birch_4.obj",
	"Birch_5.obj",
	"Birch_6.obj",
	"Birch_7.obj",
	"Birch_8.obj",
]
const JUNGLE_DEAD_TREES := [
	"DeadBirch_8.obj",
	"DeadBirch_9.obj",
	"DeadBirch_10.obj",
	"DeadTree_1.obj",
	"DeadTree_2.obj",
	"DeadTree_3.obj",
]

const UV_SIDE_PLAIN := Rect2(0.025, 0.232, 0.725, 0.165)
const UV_SIDE_LOGO  := Rect2(0.262, 0.652, 0.725, 0.165)
const UV_DOOR       := Rect2(0.814, 0.032, 0.168, 0.172)

var _container_materials: Array[StandardMaterial3D] = []
var _jungle_animals: Array[Dictionary] = []
var _animal_files_cache: Array[String] = []
var _building_obstacles: Array[Dictionary] = []
var _kill_sounds: Array[AudioStream] = []

var _mat_birch_bark: StandardMaterial3D
var _mat_birch_leaves: StandardMaterial3D
var _mat_dead_bark: StandardMaterial3D

class AnimalHitbox extends StaticBody3D:
	var owner_map: Node = null
	var animal_index: int = -1

	func take_damage(amount: int = 1) -> void:
		if owner_map != null and owner_map.has_method("damage_jungle_animal"):
			owner_map.damage_jungle_animal(animal_index, amount)

func _ready():
	GameState.stop_lobby_music_safe()
	setup_sky_and_sun()

	if GameState.selected_map == "Ruin":
		build_ruin_arena()
		add_scenery_trees_and_rocks()
	elif GameState.selected_map == "Iceburz":
		build_iceburz_arena()
	elif GameState.selected_map == "Jungle":
		build_jungle_arena()
	else:
		build_tdm_arena()
		add_scenery_trees_and_rocks()

func _process(delta: float):
	if GameState.selected_map == "Jungle" and not _jungle_animals.is_empty():
		_update_jungle_animals(delta)

func setup_sky_and_sun():
	var env = Environment.new()
	var sky_mat = ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.22, 0.55, 0.94)
	sky_mat.sky_horizon_color = Color(0.76, 0.87, 0.98)
	sky_mat.ground_horizon_color = Color(0.70, 0.76, 0.82)
	sky_mat.ground_bottom_color = Color(0.32, 0.36, 0.42)
	sky_mat.sun_angle_max = 32.0
	sky_mat.sun_curve = 0.1

	var sky = Sky.new()
	sky.sky_material = sky_mat
	env.sky = sky
	env.background_mode = Environment.BG_SKY
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.9
	env.fog_enabled = false

	var world_env = WorldEnvironment.new()
	world_env.name = "WorldEnvironment"
	world_env.environment = env
	add_child(world_env)

	var sun = get_node_or_null("DirectionalLight3D")
	if not sun:
		sun = DirectionalLight3D.new()
		sun.name = "DirectionalLight3D"
		add_child(sun)
	sun.light_color = Color(1.0, 0.96, 0.88)
	sun.light_energy = 1.25
	sun.rotation_degrees = Vector3(-45, 35, 0)
	sun.shadow_enabled = GameState.graphics_quality >= 2

func _collect_existing_paths(dir_path: String, names: Array) -> Array[String]:
	var files: Array[String] = []
	for fname in names:
		var full_path: String = dir_path + str(fname)
		if ResourceLoader.exists(full_path):
			files.append(full_path)
	return files

func _list_model_files(dir_path: String) -> Array[String]:
	var files: Array[String] = []
	if dir_path == JUNGLE_BUILDINGS_DIR:
		files = _collect_existing_paths(JUNGLE_BUILDINGS_DIR, JUNGLE_BUILDING_MODELS)
	elif dir_path == JUNGLE_FENCES_DIR:
		files = _collect_existing_paths(JUNGLE_FENCES_DIR, JUNGLE_FENCE_MODELS)
		if files.is_empty():
			files = _collect_existing_paths(JUNGLE_BUILDINGS_DIR, JUNGLE_FENCE_MODELS)
	elif dir_path == JUNGLE_ANIMALS_DIR:
		files = _collect_existing_paths(JUNGLE_ANIMALS_DIR, JUNGLE_ANIMAL_MODELS)
	elif dir_path == JUNGLE_TREES_DIR:
		files = _collect_existing_paths(JUNGLE_TREES_DIR, JUNGLE_BIRCH_TREES + JUNGLE_DEAD_TREES)

	if not files.is_empty():
		return files

	if DirAccess.dir_exists_absolute(dir_path):
		var dir := DirAccess.open(dir_path)
		if dir != null:
			dir.list_dir_begin()
			var fname := dir.get_next()
			while fname != "":
				if not dir.current_is_dir():
					var lower := fname.to_lower()
					if lower.ends_with(".glb") or lower.ends_with(".gltf") or lower.ends_with(".obj"):
						var candidate := dir_path + fname
						if ResourceLoader.exists(candidate):
							files.append(candidate)
				fname = dir.get_next()
			dir.list_dir_end()
	return files

func _load_model_node(path: String) -> Node3D:
	if not ResourceLoader.exists(path):
		return null
	var res = load(path)
	if res is PackedScene:
		return res.instantiate()
	elif res is Mesh:
		var mi := MeshInstance3D.new()
		mi.mesh = res
		return mi
	return null

func _align_node_to_ground(node: Node3D, target_y: float = 0.0) -> void:
	var min_y: float = _get_lowest_local_y(node, node.transform)
	if min_y != INF:
		node.position.y += (target_y - min_y)

func _get_lowest_local_y(node: Node, current_transform: Transform3D) -> float:
	var min_y: float = INF
	if node is MeshInstance3D and node.mesh != null:
		var aabb: AABB = node.mesh.get_aabb()
		for x in [0, 1]:
			for y in [0, 1]:
				for z in [0, 1]:
					var corner := aabb.position + aabb.size * Vector3(x, y, z)
					var wc: Vector3 = current_transform * corner
					if wc.y < min_y:
						min_y = wc.y
	for child in node.get_children():
		if child is Node3D:
			var cmin := _get_lowest_local_y(child, current_transform * child.transform)
			if cmin < min_y:
				min_y = cmin
	return min_y

func _get_node_aabb(node: Node, current_transform: Transform3D) -> AABB:
	var result := AABB()
	var has_aabb := false
	if node is MeshInstance3D and node.mesh != null:
		var aabb: AABB = node.mesh.get_aabb()
		for x in [0, 1]:
			for y in [0, 1]:
				for z in [0, 1]:
					var corner := aabb.position + aabb.size * Vector3(x, y, z)
					var wc: Vector3 = current_transform * corner
					if not has_aabb:
						result = AABB(wc, Vector3.ZERO)
						has_aabb = true
					else:
						result = result.expand(wc)
	for child in node.get_children():
		if child is Node3D:
			var ca := _get_node_aabb(child, current_transform * child.transform)
			if ca.size != Vector3.ZERO:
				if not has_aabb:
					result = ca
					has_aabb = true
				else:
					result = result.merge(ca)
	return result

func _init_jungle_tree_materials() -> void:
	if _mat_birch_bark != null:
		return
	_mat_birch_bark = StandardMaterial3D.new()
	_mat_birch_bark.albedo_color = Color("D9D4C7")
	_mat_birch_bark.roughness = 0.88

	_mat_birch_leaves = StandardMaterial3D.new()
	_mat_birch_leaves.albedo_color = Color("2F6E3E")
	_mat_birch_leaves.roughness = 0.82

	_mat_dead_bark = StandardMaterial3D.new()
	_mat_dead_bark.albedo_color = Color("5C4B3B")
	_mat_dead_bark.roughness = 0.95

func _apply_tree_materials_recursive(node: Node) -> void:
	if node is MeshInstance3D and node.mesh != null:
		var mesh: Mesh = node.mesh
		for s in range(mesh.get_surface_count()):
			var mat: Material = mesh.surface_get_material(s)
			var mat_name: String = mat.resource_name if mat != null else ""
			if mat_name.contains("Birch_Leaves"):
				node.set_surface_override_material(s, _mat_birch_leaves)
			elif mat_name.contains("Birch_Bark"):
				node.set_surface_override_material(s, _mat_birch_bark)
			elif mat_name.contains("Bark"):
				node.set_surface_override_material(s, _mat_dead_bark)
	for child in node.get_children():
		_apply_tree_materials_recursive(child)

func _find_fence_models() -> Array[String]:
	var files := _list_model_files(JUNGLE_FENCES_DIR)
	if not files.is_empty():
		return files
	var bfiles := _list_model_files(JUNGLE_BUILDINGS_DIR)
	var detected: Array[String] = []
	for p in bfiles:
		if p.get_file().to_lower().contains("fence"):
			detected.append(p)
	return detected

func build_jungle_arena():
	_init_jungle_tree_materials()
	_load_animal_kill_sound()

	var mat_grass_ground = StandardMaterial3D.new()
	mat_grass_ground.albedo_color = Color("3E6B38")
	mat_grass_ground.roughness = 0.95
	make_box(Vector3(240, 1, 280), Vector3(0, -0.52, 0), mat_grass_ground)

	var mat_dirt = StandardMaterial3D.new()
	mat_dirt.albedo_color = Color("8C7250")
	mat_dirt.roughness = 0.92
	make_box(Vector3(82, 0.08, 112), Vector3(0, -0.02, 0), mat_dirt)

	var fence_files := _find_fence_models()
	_build_fence_line(Vector3(-JUNGLE_HALF_X, 0, -JUNGLE_HALF_Z), Vector3( JUNGLE_HALF_X, 0, -JUNGLE_HALF_Z), fence_files)
	_build_fence_line(Vector3(-JUNGLE_HALF_X, 0,  JUNGLE_HALF_Z), Vector3( JUNGLE_HALF_X, 0,  JUNGLE_HALF_Z), fence_files)
	_build_fence_line(Vector3(-JUNGLE_HALF_X, 0, -JUNGLE_HALF_Z), Vector3(-JUNGLE_HALF_X, 0,  JUNGLE_HALF_Z), fence_files)
	_build_fence_line(Vector3( JUNGLE_HALF_X, 0, -JUNGLE_HALF_Z), Vector3( JUNGLE_HALF_X, 0,  JUNGLE_HALF_Z), fence_files)

	_build_jungle_buildings()
	_build_jungle_trees()
	_build_jungle_grass()
	_build_outside_fog_ring()
	_build_background_mountains()
	_spawn_jungle_animals()

func _build_fence_line(from_pos: Vector3, to_pos: Vector3, fence_files: Array[String]):
	var delta := to_pos - from_pos
	var length := delta.length()
	var mid := (from_pos + to_pos) * 0.5
	var along_x: bool = abs(delta.x) >= abs(delta.z)

	var wall := StaticBody3D.new()
	wall.position = mid + Vector3(0, 7.0, 0)
	wall.collision_layer = 1
	wall.collision_mask = 0
	wall.add_to_group("walls")
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	if along_x:
		shape.size = Vector3(length + 1.5, 14.0, 1.2)
	else:
		shape.size = Vector3(1.2, 14.0, length + 1.5)
	col.shape = shape
	wall.add_child(col)
	add_child(wall)

	if not fence_files.is_empty():
		var sample := _load_model_node(fence_files[0])
		if sample != null:
			var aabb := _get_node_aabb(sample, Transform3D.IDENTITY)
			var model_long_x: bool = aabb.size.x >= aabb.size.z
			var seg_len: float = max(aabb.size.x, aabb.size.z)
			if seg_len < 0.5:
				seg_len = 4.0
			sample.queue_free()

			var count := int(ceil(length / seg_len))
			var step := length / float(count)
			var dir := delta.normalized()
			var yaw: float = 0.0
			if along_x:
				yaw = 0.0 if model_long_x else PI * 0.5
			else:
				yaw = PI * 0.5 if model_long_x else 0.0

			for i in range(count):
				var fnode := _load_model_node(fence_files[i % fence_files.size()])
				if fnode == null:
					continue
				var center := from_pos + dir * (step * (float(i) + 0.5))
				fnode.position = center
				fnode.rotation.y = yaw
				add_child(fnode)
				_align_node_to_ground(fnode, 0.0)

func _create_fog_gradient_texture() -> ImageTexture:
	var w: int = 64
	var h: int = 64
	var img: Image = Image.create(w, h, false, Image.FORMAT_RGBA8)
	for y in range(h):
		var v: float = float(y) / float(h - 1)
		var vert_alpha: float = 1.0
		if v < 0.35:
			vert_alpha = smoothstep(0.0, 0.35, v)
		elif v > 0.72:
			vert_alpha = smoothstep(1.0, 0.72, v)
		for x in range(w):
			var u: float = float(x) / float(w - 1)
			var horiz_alpha: float = 0.85 + 0.15 * sin(u * PI)
			var final_a: float = clamp(vert_alpha * horiz_alpha * 0.52, 0.0, 0.55)
			img.set_pixel(x, y, Color(0.72, 0.82, 0.79, final_a))
	return ImageTexture.create_from_image(img)

func _build_outside_fog_ring():
	var fog_tex: ImageTexture = _create_fog_gradient_texture()
	var mat_fog: StandardMaterial3D = StandardMaterial3D.new()
	mat_fog.albedo_texture = fog_tex
	mat_fog.albedo_color = Color(0.76, 0.85, 0.82, 1.0)
	mat_fog.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat_fog.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat_fog.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat_fog.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED

	var fog_h: float = 38.0
	var fog_y: float = fog_h * 0.42
	for layer_offset in [14.0, 28.0]:
		var dist_x: float = JUNGLE_HALF_X + float(layer_offset)
		var dist_z: float = JUNGLE_HALF_Z + float(layer_offset)
		var span_x: float = (dist_x * 2.0) + 14.0
		var span_z: float = (dist_z * 2.0) + 14.0

		var sides: Array = [
			[Vector3(0, fog_y, -dist_z), Vector2(span_x, fog_h), 0.0],
			[Vector3(0, fog_y,  dist_z), Vector2(span_x, fog_h), 0.0],
			[Vector3(-dist_x, fog_y, 0), Vector2(span_z, fog_h), PI * 0.5],
			[Vector3( dist_x, fog_y, 0), Vector2(span_z, fog_h), PI * 0.5],
		]
		for s in sides:
			var mi: MeshInstance3D = MeshInstance3D.new()
			var qm: QuadMesh = QuadMesh.new()
			qm.size = s[1] as Vector2
			mi.mesh = qm
			mi.material_override = mat_fog
			mi.position = s[0] as Vector3
			mi.rotation.y = float(s[2])
			add_child(mi)

func _build_jungle_buildings():
	_building_obstacles.clear()
	var building_files: Array[String] = []
	for p in _list_model_files(JUNGLE_BUILDINGS_DIR):
		if not p.get_file().to_lower().contains("fence"):
			building_files.append(p)

	var spots := [
		[Vector3(-24, 0, -28), 0.0],
		[Vector3( 24, 0, -28), 180.0],
		[Vector3(-24, 0,  28), 0.0],
		[Vector3( 24, 0,  28), 180.0],
		[Vector3(  0, 0,   0), 90.0],
	]
	for i in range(spots.size()):
		var pos: Vector3 = spots[i][0]
		var rot_y: float = spots[i][1]
		var loaded := false
		var obs_radius := 8.5
		if not building_files.is_empty():
			var bnode := _load_model_node(building_files[i % building_files.size()])
			if bnode != null:
				bnode.position = pos
				bnode.rotation_degrees.y = rot_y
				bnode.scale = Vector3(2.2, 2.2, 2.2)
				add_child(bnode)
				_align_node_to_ground(bnode, 0.0)
				add_collisions_recursive(bnode)
				var baabb := _get_node_aabb(bnode, bnode.transform)
				obs_radius = max(baabb.size.x, baabb.size.z) * 0.55 + 1.8
				loaded = true
		if not loaded:
			var mat_wall := StandardMaterial3D.new()
			mat_wall.albedo_color = Color("B89F7D")
			var mat_roof := StandardMaterial3D.new()
			mat_roof.albedo_color = Color("6E3B2B")
			make_box(Vector3(10, 4.5, 8), pos + Vector3(0, 2.25, 0), mat_wall)
			make_box(Vector3(11.2, 1.0, 9.2), pos + Vector3(0, 5.0, 0), mat_roof)

		_building_obstacles.append({"pos": Vector3(pos.x, 0.0, pos.z), "radius": obs_radius})

func _build_jungle_trees():
	var birch_paths := _collect_existing_paths(JUNGLE_TREES_DIR, JUNGLE_BIRCH_TREES)
	var dead_paths := _collect_existing_paths(JUNGLE_TREES_DIR, JUNGLE_DEAD_TREES)

	if birch_paths.is_empty() and dead_paths.is_empty():
		var scanned := _list_model_files(JUNGLE_TREES_DIR)
		for p in scanned:
			if p.get_file().begins_with("Dead"):
				dead_paths.append(p)
			else:
				birch_paths.append(p)

	var mat_trunk := StandardMaterial3D.new()
	mat_trunk.albedo_color = Color("4A3222")
	var mat_leaf := StandardMaterial3D.new()
	mat_leaf.albedo_color = Color("23533A")

	var rng := RandomNumberGenerator.new()
	rng.seed = 42069
	for i in range(95):
		var tx := rng.randf_range(-108.0, 108.0)
		var tz := rng.randf_range(-128.0, 128.0)
		if abs(tx) < 44.0 and abs(tz) < 60.0:
			continue

		var s := rng.randf_range(0.95, 1.55)
		var chosen_path := ""
		var use_dead := (rng.randf() < 0.30) and not dead_paths.is_empty()
		if use_dead:
			chosen_path = dead_paths[rng.randi() % dead_paths.size()]
		elif not birch_paths.is_empty():
			chosen_path = birch_paths[rng.randi() % birch_paths.size()]
		elif not dead_paths.is_empty():
			chosen_path = dead_paths[rng.randi() % dead_paths.size()]

		var loaded := false
		if chosen_path != "":
			var tnode := _load_model_node(chosen_path)
			if tnode != null:
				tnode.name = chosen_path.get_file().get_basename() + "_" + str(i)
				tnode.position = Vector3(tx, 0, tz)
				tnode.rotation_degrees.y = rng.randf_range(0.0, 360.0)
				tnode.scale = Vector3(s, s, s)
				add_child(tnode)
				_apply_tree_materials_recursive(tnode)
				_align_node_to_ground(tnode, 0.0)
				loaded = true
		if not loaded:
			make_box(Vector3(1.1 * s, 5.5 * s, 1.1 * s), Vector3(tx, 2.75 * s, tz), mat_trunk)
			make_box(Vector3(4.5 * s, 4.2 * s, 4.5 * s), Vector3(tx, 6.8 * s, tz), mat_leaf)

func _build_jungle_grass():
	var mat_grass := StandardMaterial3D.new()
	mat_grass.albedo_color = Color("4E8C3A")
	mat_grass.roughness = 0.9
	var rng := RandomNumberGenerator.new()
	rng.seed = 1001
	for i in range(20):
		var gx := rng.randf_range(-56.0, 56.0)
		var gz := rng.randf_range(-74.0, 74.0)
		if abs(gx) < 38.0 and abs(gz) < 52.0:
			continue
		var patch := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(rng.randf_range(0.45, 0.85), rng.randf_range(0.25, 0.55), rng.randf_range(0.45, 0.85))
		patch.mesh = bm
		patch.material_override = mat_grass
		patch.position = Vector3(gx, bm.size.y * 0.5, gz)
		patch.rotation_degrees.y = rng.randf_range(0.0, 180.0)
		add_child(patch)

func _build_background_mountains():
	var mat_mtn := StandardMaterial3D.new()
	mat_mtn.albedo_color = Color("3E4E4A")
	mat_mtn.roughness = 1.0
	var count := 14
	for i in range(count):
		var angle := (TAU / float(count)) * float(i)
		var dist := 155.0 + float(i % 3) * 18.0
		var m := MeshInstance3D.new()
		var cone := CylinderMesh.new()
		cone.top_radius = 4.0
		cone.bottom_radius = 38.0
		cone.height = 65.0 + float(i % 4) * 20.0
		cone.radial_segments = 6
		m.mesh = cone
		m.material_override = mat_mtn
		m.position = Vector3(cos(angle) * dist, cone.height * 0.45, sin(angle) * dist)
		add_child(m)

func _load_animal_kill_sound() -> void:
	_kill_sounds.clear()
	for group in ANIMAL_KILL_SOUND_GROUPS:
		for path in group:
			if ResourceLoader.exists(path):
				var stream := load(path)
				if stream is AudioStream:
					_kill_sounds.append(stream)
					break

func _play_kill_sound(pos: Vector3) -> void:
	if _kill_sounds.is_empty():
		return
	var chosen: AudioStream = _kill_sounds.pick_random()
	var p := AudioStreamPlayer3D.new()
	p.stream = chosen
	p.position = pos
	p.volume_db = 2.0
	p.pitch_scale = randf_range(0.95, 1.05)
	p.max_distance = 100.0
	add_child(p)
	p.play()
	p.finished.connect(p.queue_free)

func _spawn_kill_effect(pos: Vector3) -> void:
	var particles := CPUParticles3D.new()
	particles.position = pos + Vector3(0, 0.7, 0)
	particles.one_shot = true
	particles.explosiveness = 0.95
	particles.amount = 14
	particles.lifetime = 0.55
	particles.direction = Vector3.UP
	particles.spread = 180.0
	particles.initial_velocity_min = 2.0
	particles.initial_velocity_max = 4.8
	particles.gravity = Vector3(0, -6.0, 0)
	var sm := SphereMesh.new()
	sm.radius = 0.14
	sm.height = 0.28
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.95, 0.92, 0.85, 0.9)
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sm.material = mat
	particles.mesh = sm
	add_child(particles)
	particles.emitting = true
	get_tree().create_timer(0.8).timeout.connect(particles.queue_free)

func damage_jungle_animal(index: int, amount: int = 1) -> void:
	if index < 0 or index >= _jungle_animals.size():
		return
	var data: Dictionary = _jungle_animals[index]
	if data["respawn_timer"] > 0.0 or data["dying"]:
		return
	data["hp"] -= amount
	var node: Node3D = data["node"]
	if data["hp"] <= 0:
		data["dying"] = true
		data["death_timer"] = 0.35
		_play_kill_sound(node.position)
		_spawn_kill_effect(node.position)
	else:
		node.position.y += 0.22

func _play_animal_animation(animal_node: Node3D) -> void:
	for child in animal_node.find_children("*", "AnimationPlayer", true, false):
		var ap: AnimationPlayer = child
		var anims := ap.get_animation_list()
		if anims.is_empty():
			continue
		var chosen := ""
		for a in anims:
			var lower := a.to_lower()
			if lower.contains("walk") or lower.contains("run") or lower.contains("gallop"):
				chosen = a
				break
		if chosen == "":
			chosen = anims[0]
		var anim_res := ap.get_animation(chosen)
		if anim_res != null:
			anim_res.loop_mode = Animation.LOOP_LINEAR
		ap.play(chosen)

func _random_edge_point(outside_offset: float) -> Vector3:
	var side := randi() % 4
	if side == 0:
		return Vector3(randf_range(-JUNGLE_HALF_X + 6.0, JUNGLE_HALF_X - 6.0), 0.0, -JUNGLE_HALF_Z - outside_offset)
	elif side == 1:
		return Vector3(randf_range(-JUNGLE_HALF_X + 6.0, JUNGLE_HALF_X - 6.0), 0.0,  JUNGLE_HALF_Z + outside_offset)
	elif side == 2:
		return Vector3(-JUNGLE_HALF_X - outside_offset, 0.0, randf_range(-JUNGLE_HALF_Z + 6.0, JUNGLE_HALF_Z - 6.0))
	else:
		return Vector3( JUNGLE_HALF_X + outside_offset, 0.0, randf_range(-JUNGLE_HALF_Z + 6.0, JUNGLE_HALF_Z - 6.0))

func _pick_safe_inside_point() -> Vector3:
	for _attempt in range(10):
		var p := Vector3(
			randf_range(-JUNGLE_HALF_X + 8.0, JUNGLE_HALF_X - 8.0),
			0.0,
			randf_range(-JUNGLE_HALF_Z + 8.0, JUNGLE_HALF_Z - 8.0)
		)
		var ok := true
		for obs in _building_obstacles:
			if p.distance_to(obs["pos"]) < obs["radius"] + 2.0:
				ok = false
				break
		if ok:
			return p
	return Vector3(0, 0, 20)

func _spawn_jungle_animals():
	_jungle_animals.clear()
	_animal_files_cache = _list_model_files(JUNGLE_ANIMALS_DIR)
	var mat_fallback := StandardMaterial3D.new()
	mat_fallback.albedo_color = Color("A66E38")

	for i in range(MAX_JUNGLE_ANIMALS):
		var animal_node: Node3D = null
		if not _animal_files_cache.is_empty():
			animal_node = _load_model_node(_animal_files_cache[i % _animal_files_cache.size()])
			if animal_node != null:
				animal_node.scale = Vector3(0.44, 0.44, 0.44)
				add_child(animal_node)
				_align_node_to_ground(animal_node, 0.0)
				_play_animal_animation(animal_node)
		if animal_node == null:
			animal_node = MeshInstance3D.new()
			var bm := BoxMesh.new()
			bm.size = Vector3(0.32, 0.36, 0.56)
			(animal_node as MeshInstance3D).mesh = bm
			(animal_node as MeshInstance3D).material_override = mat_fallback
			add_child(animal_node)

		var hitbox := AnimalHitbox.new()
		hitbox.owner_map = self
		hitbox.animal_index = i
		hitbox.collision_layer = 1
		hitbox.collision_mask = 0
		hitbox.add_to_group("jungle_animals")
		var hcol := CollisionShape3D.new()
		var hshape := BoxShape3D.new()
		hshape.size = Vector3(2.2, 2.2, 3.2)
		hcol.shape = hshape
		hcol.position = Vector3(0, 1.1, 0)
		hitbox.add_child(hcol)
		animal_node.add_child(hitbox)

		var start_pos := _pick_safe_inside_point()
		animal_node.position = start_pos
		_jungle_animals.append({
			"node": animal_node,
			"base_scale": animal_node.scale,
			"hp": ANIMAL_MAX_HP,
			"dying": false,
			"death_timer": 0.0,
			"target": _pick_safe_inside_point(),
			"speed": randf_range(2.2, 3.6),
			"waypoints_left": randi_range(2, 4),
			"exiting": false,
			"respawn_timer": 0.0,
			"jump_timer": randf_range(3.0, 6.5),
			"vy": 0.0,
		})

func _update_jungle_animals(delta: float):
	for data in _jungle_animals:
		var node: Node3D = data["node"]

		if data["dying"]:
			data["death_timer"] -= delta
			var t: float = clamp(data["death_timer"] / 0.35, 0.0, 1.0)
			node.scale = data["base_scale"] * t
			if data["death_timer"] <= 0.0:
				data["dying"] = false
				node.visible = false
				node.scale = data["base_scale"]
				data["respawn_timer"] = randf_range(2.5, 5.0)
			continue

		if data["respawn_timer"] > 0.0:
			data["respawn_timer"] -= delta
			if data["respawn_timer"] <= 0.0:
				node.position = _random_edge_point(3.0)
				node.scale = data["base_scale"]
				node.visible = true
				data["hp"] = ANIMAL_MAX_HP
				data["exiting"] = false
				data["waypoints_left"] = randi_range(2, 4)
				data["target"] = _pick_safe_inside_point()
				data["speed"] = randf_range(2.2, 3.6)
				_play_animal_animation(node)
			continue

		var target: Vector3 = data["target"]
		var speed: float = data["speed"]
		var flat_pos := Vector3(node.position.x, 0.0, node.position.z)
		var to_target := target - flat_pos

		if to_target.length() < 2.2:
			if data["exiting"]:
				node.visible = false
				data["respawn_timer"] = randf_range(2.0, 5.0)
				continue
			elif data["waypoints_left"] > 0:
				data["waypoints_left"] -= 1
				data["target"] = _pick_safe_inside_point()
			else:
				data["exiting"] = true
				data["target"] = _random_edge_point(6.0)
		else:
			var dir := to_target.normalized()
			var next_pos := flat_pos + dir * speed * delta

			for obs in _building_obstacles:
				var opos: Vector3 = obs["pos"]
				var orad: float = obs["radius"]
				var offset := next_pos - opos
				var dist := offset.length()
				if dist < orad and dist > 0.001:
					var push_dir := offset.normalized()
					next_pos = opos + push_dir * orad
					if not data["exiting"]:
						data["target"] = _pick_safe_inside_point()

			if not data["exiting"]:
				next_pos.x = clamp(next_pos.x, -JUNGLE_HALF_X + 2.5, JUNGLE_HALF_X - 2.5)
				next_pos.z = clamp(next_pos.z, -JUNGLE_HALF_Z + 2.5, JUNGLE_HALF_Z - 2.5)

			node.position.x = next_pos.x
			node.position.z = next_pos.z
			node.look_at(Vector3(target.x, node.position.y, target.z), Vector3.UP)
			node.rotate_y(PI)

		data["jump_timer"] -= delta
		if data["jump_timer"] <= 0.0 and node.position.y <= 0.05:
			data["vy"] = 4.8
			data["jump_timer"] = randf_range(3.5, 7.5)

		if node.position.y > 0.0 or data["vy"] > 0.0:
			data["vy"] -= 18.0 * delta
			node.position.y += data["vy"] * delta
			if node.position.y < 0.0:
				node.position.y = 0.0
				data["vy"] = 0.0

func build_iceburz_arena():
	var map_path = "res://assets/iceburz/scene.gltf"
	if not ResourceLoader.exists(map_path):
		build_tdm_arena()
		return
	var map_instance = load(map_path).instantiate()
	map_instance.name = "IceburzArena"
	add_child(map_instance)
	add_collisions_recursive(map_instance)

func add_collisions_recursive(node: Node):
	if node is MeshInstance3D:
		node.create_trimesh_collision()
	for child in node.get_children():
		add_collisions_recursive(child)

func build_tdm_arena():
	var mat_floor = StandardMaterial3D.new()
	mat_floor.albedo_color = Color("5C646B")
	var mat_wall = StandardMaterial3D.new()
	mat_wall.albedo_color = Color("3E444A")

	make_box(Vector3(60, 1, 80), Vector3(0, -0.5, 0), mat_floor)
	make_box(Vector3(60, 6, 1), Vector3(0, 3, -40), mat_wall)
	make_box(Vector3(60, 6, 1), Vector3(0, 3, 40), mat_wall)
	make_box(Vector3(1, 6, 80), Vector3(-30, 3, 0), mat_wall)
	make_box(Vector3(1, 6, 80), Vector3(30, 3, 0), mat_wall)

	spawn_container(Vector3(-12, 1.5, -14), Vector3(6, 3, 12), 0)
	spawn_container(Vector3(12, 1.5, -14), Vector3(6, 3, 12), 1)
	spawn_container(Vector3(0, 1.5, 0), Vector3(10, 3, 4), 0)
	spawn_container(Vector3(-12, 1.5, 14), Vector3(6, 3, 12), 1)
	spawn_container(Vector3(12, 1.5, 14), Vector3(6, 3, 12), 0)

func build_ruin_arena():
	var mat_sand = StandardMaterial3D.new()
	mat_sand.albedo_color = Color("C8B08A")
	var mat_stone = StandardMaterial3D.new()
	mat_stone.albedo_color = Color("8D7B68")
	make_box(Vector3(60, 1, 80), Vector3(0, -0.5, 0), mat_sand)
	make_box(Vector3(60, 5, 1), Vector3(0, 2.5, -40), mat_stone)
	make_box(Vector3(60, 5, 1), Vector3(0, 2.5, 40), mat_stone)
	make_box(Vector3(1, 5, 80), Vector3(-30, 2.5, 0), mat_stone)
	make_box(Vector3(1, 5, 80), Vector3(30, 2.5, 0), mat_stone)
	for pos in [Vector3(-10, 2.5, -15), Vector3(10, 2.5, -15), Vector3(0, 2.5, 0), Vector3(-10, 2.5, 15), Vector3(10, 2.5, 15)]:
		make_box(Vector3(3, 5, 3), pos, mat_stone)

func add_scenery_trees_and_rocks():
	var mat_trunk = StandardMaterial3D.new()
	mat_trunk.albedo_color = Color("5C4033")
	var mat_leaf = StandardMaterial3D.new()
	mat_leaf.albedo_color = Color("2D6A4F")
	for pos in [Vector3(-24, 0, -24), Vector3(24, 0, -24), Vector3(-24, 0, 24), Vector3(24, 0, 24)]:
		make_box(Vector3(0.8, 3.0, 0.8), pos + Vector3(0, 1.5, 0), mat_trunk)
		make_box(Vector3(3.2, 2.6, 3.2), pos + Vector3(0, 4.0, 0), mat_leaf)

func make_box(size: Vector3, pos: Vector3, mat: Material):
	var b = CSGBox3D.new()
	b.size = size
	b.position = pos
	b.material = mat
	b.use_collision = true
	add_child(b)

func _find_texture(filename: String) -> Texture2D:
	for dir in SEARCH_DIRS:
		var path: String = dir + filename
		if ResourceLoader.exists(path):
			return load(path)
	push_error("[MAP] Missing texture: " + filename)
	return null

func _get_container_material(color_idx: int) -> StandardMaterial3D:
	if _container_materials.is_empty():
		var fallback_colors := [
			Color("B23A48"),
			Color("2A6F97"),
			Color("60666C"),
			Color("3B6E3A"),
			Color("D46A2C"),
			Color("C9B037"),
		]
		var norm_tex := _find_texture(NORMAL_FILE)
		for i in range(CONTAINER_FILES.size()):
			var mat := StandardMaterial3D.new()
			var tex := _find_texture(CONTAINER_FILES[i])
			if tex != null:
				mat.albedo_texture = tex
			else:
				mat.albedo_color = fallback_colors[i % fallback_colors.size()]
			if norm_tex != null:
				mat.normal_enabled = true
				mat.normal_texture = norm_tex
			mat.metallic = 0.0
			mat.roughness = 0.78
			mat.cull_mode = BaseMaterial3D.CULL_DISABLED
			_container_materials.append(mat)
	return _container_materials[color_idx % _container_materials.size()]

func _add_quad(st: SurfaceTool, v0: Vector3, v1: Vector3, v2: Vector3, v3: Vector3, n: Vector3, uv_rect: Rect2, flip_u: bool = false) -> void:
	var u0 := uv_rect.position.x
	var v_top := uv_rect.position.y
	var u1 := uv_rect.position.x + uv_rect.size.x
	var v_bot := uv_rect.position.y + uv_rect.size.y
	if flip_u:
		var tmp := u0
		u0 = u1
		u1 = tmp

	st.set_normal(n)
	st.set_uv(Vector2(u0, v_bot)); st.add_vertex(v0)
	st.set_uv(Vector2(u1, v_bot)); st.add_vertex(v1)
	st.set_uv(Vector2(u1, v_top)); st.add_vertex(v2)

	st.set_uv(Vector2(u0, v_bot)); st.add_vertex(v0)
	st.set_uv(Vector2(u1, v_top)); st.add_vertex(v2)
	st.set_uv(Vector2(u0, v_top)); st.add_vertex(v3)

func _build_container_mesh(size: Vector3) -> ArrayMesh:
	var hx := size.x * 0.5
	var hy := size.y * 0.5
	var hz := size.z * 0.5

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var long_along_z := size.z > size.x
	if long_along_z:
		_add_quad(st, Vector3( hx, -hy,  hz), Vector3( hx, -hy, -hz), Vector3( hx,  hy, -hz), Vector3( hx,  hy,  hz), Vector3.RIGHT, UV_SIDE_LOGO, true)
		_add_quad(st, Vector3(-hx, -hy, -hz), Vector3(-hx, -hy,  hz), Vector3(-hx,  hy,  hz), Vector3(-hx,  hy, -hz), Vector3.LEFT, UV_SIDE_LOGO, true)
		_add_quad(st, Vector3(-hx, -hy,  hz), Vector3( hx, -hy,  hz), Vector3( hx,  hy,  hz), Vector3(-hx,  hy,  hz), Vector3.BACK, UV_DOOR)
		_add_quad(st, Vector3( hx, -hy, -hz), Vector3(-hx, -hy, -hz), Vector3(-hx,  hy, -hz), Vector3( hx,  hy, -hz), Vector3.FORWARD, UV_DOOR)
	else:
		_add_quad(st, Vector3(-hx, -hy,  hz), Vector3( hx, -hy,  hz), Vector3( hx,  hy,  hz), Vector3(-hx,  hy,  hz), Vector3.BACK, UV_SIDE_LOGO, true)
		_add_quad(st, Vector3( hx, -hy, -hz), Vector3(-hx, -hy, -hz), Vector3(-hx,  hy, -hz), Vector3( hx,  hy, -hz), Vector3.FORWARD, UV_SIDE_LOGO, true)
		_add_quad(st, Vector3( hx, -hy,  hz), Vector3( hx, -hy, -hz), Vector3( hx,  hy, -hz), Vector3( hx,  hy,  hz), Vector3.RIGHT, UV_DOOR)
		_add_quad(st, Vector3(-hx, -hy, -hz), Vector3(-hx, -hy,  hz), Vector3(-hx,  hy,  hz), Vector3(-hx,  hy, -hz), Vector3.LEFT, UV_DOOR)

	_add_quad(st, Vector3(-hx,  hy,  hz), Vector3( hx,  hy,  hz), Vector3( hx,  hy, -hz), Vector3(-hx,  hy, -hz), Vector3.UP, UV_SIDE_PLAIN)
	_add_quad(st, Vector3(-hx, -hy, -hz), Vector3( hx, -hy, -hz), Vector3( hx, -hy,  hz), Vector3(-hx, -hy,  hz), Vector3.DOWN, UV_SIDE_PLAIN)

	return st.commit()

func spawn_container(pos: Vector3, size: Vector3, color_idx: int) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.position = pos
	body.collision_layer = 1
	body.collision_mask = 0
	body.add_to_group("walls")

	var mesh_inst := MeshInstance3D.new()
	mesh_inst.mesh = _build_container_mesh(size)
	mesh_inst.material_override = _get_container_material(color_idx)
	body.add_child(mesh_inst)

	var col := CollisionShape3D.new()
	var box_shape := BoxShape3D.new()
	box_shape.size = size
	col.shape = box_shape
	body.add_child(col)

	add_child(body)
	return body
