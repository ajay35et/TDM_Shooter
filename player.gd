extends CharacterBody3D

const SPEED = 7.0
const JUMP_VELOCITY = 5.5
const MOUSE_SENSITIVITY = 0.003
const TOUCH_SENSITIVITY = 0.006
const MAX_AMMO = 30
const RELOAD_TIME = 1.4
const MAX_HP = 100

var gravity = ProjectSettings.get_setting("physics/3d/default_gravity")

@onready var camera = get_node_or_null("Camera3D")
@onready var old_gun = get_node_or_null("Camera3D/Gun")
@onready var aim_ray = get_node_or_null("Camera3D/AimRay")
@onready var canvas = get_node_or_null("../CanvasLayer")

@onready var fire_btn = get_node_or_null("../CanvasLayer/FireBtn")
@onready var jump_btn = get_node_or_null("../CanvasLayer/JumpBtn")
@onready var joystick = get_node_or_null("../CanvasLayer/Joystick")

var fps_gun_holder: Node3D
var gun_default_pos = Vector3(0.0, -0.32, -0.62)
var gun_default_rot = Vector3(0.0, PI, 0.0)

var player_hp: int = MAX_HP
var ammo: int = MAX_AMMO
var is_reloading: bool = false
var reload_timer: float = 0.0
var match_time_left: float = 300.0
var respawn_timer: float = 0.0
var is_dead: bool = false
var heart_time: float = 0.0
var heart_base_y: float = 1.4

var fire_cooldown = 0.0
var aim_touch_id = -1
var move_touch_id = -1
var move_input = Vector2.ZERO
var is_firing_mobile = false
var match_ended: bool = false

var gyro_enabled: bool = false
var gyro_sensitivity: float = 1.6
var gyro_btn: Button
var gyro_sens_lbl: Label
var gyro_sens_slider: HSlider
var _last_gravity_dir: Vector3 = Vector3.ZERO
var _has_gravity_baseline: bool = false

var remote_players: Dictionary = {}
var net_sync_timer: float = 0.0
var _ws_announce_timer: float = 0.0

var score_label: Label
var timer_label: Label
var ammo_label: Label
var health_bar: ProgressBar
var health_text: Label
var kill_feed_label: Label
var respawn_countdown_label: Label
var back_dmg_indicator: ColorRect
var fade_overlay: ColorRect
var blur_overlay: ColorRect
var reload_btn: Button
var settings_panel: Panel
var winner_panel: Panel
var winner_label: Label
var leaderboard_label: Label

var is_editing_loadout: bool = false
var dragging_control: Control = null
var save_loadout_btn: Button

var heart_pickup: Area3D
var player_body_model: Node3D
var char_anim: AnimationPlayer
var walk_anim_name: String = ""

var sfx_jump: AudioStreamPlayer
var sfx_fire: AudioStreamPlayer
var sfx_walk: AudioStreamPlayer
var sfx_killed: AudioStreamPlayer
var sfx_yee: AudioStreamPlayer
var sfx_hurt: AudioStreamPlayer
var sfx_heal: AudioStreamPlayer
var sfx_win: AudioStreamPlayer
var sfx_lose: AudioStreamPlayer

func _crossfade_music_to(track_key: String, duration: float = 0.8) -> void:
	if MusicManager.has_method("fade_to_track"):
		MusicManager.fade_to_track(track_key, duration)
	else:
		var target_vol: float = MusicManager.music_volume
		MusicManager.set_music_volume(0.0)
		MusicManager.play_for_map(track_key)
		if target_vol > 0.0:
			var tw := create_tween()
			tw.tween_method(func(v: float): MusicManager.set_music_volume(v), 0.0, target_vol, duration)

func _has_two_or_more_users() -> bool:
	if multiplayer and multiplayer.has_multiplayer_peer() and multiplayer.get_peers().size() > 0:
		return true
	if GameState.has_method("has_active_multiplayer_session") and GameState.has_active_multiplayer_session():
		return true
	return GameState.connected_players.size() >= 2 or remote_players.size() > 0

func _get_local_sync_id() -> int:
	if multiplayer and multiplayer.has_multiplayer_peer():
		return multiplayer.get_unique_id()
	if GameState.my_online_id > 0:
		return GameState.my_online_id
	return 1 if GameState.is_lan_host else 2

func _clear_existing_bots():
	var parent_node = get_parent()
	if not parent_node:
		return
	for child in parent_node.get_children():
		if child.name == "EnemyBot":
			child.queue_free()

func _ready():
	GameState.stop_lobby_music_safe()
	_crossfade_music_to(GameState.selected_map, 0.8)
	GameState.update_match_rules()
	match_time_left = GameState.match_time_limit

	if GameState.has_signal("ws_relay_received") and not GameState.ws_relay_received.is_connected(_on_ws_relay_received):
		GameState.ws_relay_received.connect(_on_ws_relay_received)

	if GameState.selected_map == "Iceburz":
		global_position = Vector3(0, 3.0, 0)

	if camera:
		camera.fov = 78.0
		camera.near = 0.05
	if aim_ray:
		aim_ray.collide_with_areas = true
		aim_ray.collide_with_bodies = true

	if not OS.has_feature("mobile"):
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

	if fire_btn:
		fire_btn.button_down.connect(func(): if not is_editing_loadout and not is_dead: is_firing_mobile = true)
		fire_btn.button_up.connect(func(): is_firing_mobile = false)
	if jump_btn:
		jump_btn.pressed.connect(func(): if not is_editing_loadout and not is_dead: do_jump())

	setup_audio()
	apply_master_volume(GameState.master_volume)
	load_fps_gun_model()
	load_player_character_model()
	build_hud_and_menus()
	apply_saved_loadout()
	show_spawning_overlay()
	call_deferred("_init_match_entities")

func _init_match_entities():
	if _has_two_or_more_users():
		_clear_existing_bots()
	else:
		spawn_enemy_bot()
	spawn_remote_players()
	spawn_heart_pickup()
	_announce_ws_presence()

func _announce_ws_presence():
	if GameState.has_method("is_ws_open") and GameState.is_ws_open():
		GameState.send_ws_relay(0, {
			"kind": "player_ready",
			"id": _get_local_sync_id(),
			"name": GameState.player_name,
			"code": GameState.team_code
		})

func show_spawning_overlay():
	GameState.stop_lobby_music_safe()
	if not canvas:
		return

	var spawn_bg := ColorRect.new()
	spawn_bg.name = "SpawningOverlay"
	spawn_bg.color = Color(0, 0, 0, 1.0)
	spawn_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	spawn_bg.mouse_filter = Control.MOUSE_FILTER_STOP
	canvas.add_child(spawn_bg)

	var lbl := Label.new()
	lbl.text = "SPAWNING . . ."
	lbl.set_anchors_preset(Control.PRESET_CENTER)
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.add_theme_font_size_override("font_size", 42)
	lbl.add_theme_color_override("font_color", Color(1, 1, 1))
	spawn_bg.add_child(lbl)

	var t := Timer.new()
	t.wait_time = 1.2
	t.one_shot = true
	t.autostart = true
	add_child(t)
	t.timeout.connect(func():
		t.queue_free()
		if is_instance_valid(spawn_bg):
			var tw := create_tween()
			tw.tween_property(spawn_bg, "modulate:a", 0.0, 0.5)
			tw.finished.connect(func():
				if is_instance_valid(spawn_bg):
					spawn_bg.queue_free()
			)
	)

func go_back_to_lobby():
	set_settings_open(false)
	stop_end_sounds()
	_crossfade_music_to("Lobby", 0.8)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().change_scene_to_file("res://lobby.tscn")

func is_match_over() -> bool:
	return match_ended

func setup_audio():
	sfx_jump = make_audio_player("res://assets/sounds/jump.mp3", false)
	sfx_fire = make_audio_player("res://assets/sounds/fire.mp3", false)
	sfx_walk = make_audio_player("res://assets/sounds/walk.mp3", true)
	sfx_killed = make_audio_player("res://assets/sounds/killed.mp3", false)
	sfx_yee = make_audio_player("res://assets/sounds/yee.mp3", false)
	sfx_hurt = make_audio_player("res://assets/sounds/huu.mp3", false)
	sfx_heal = make_audio_player("res://assets/sounds/heal.mp3", false)
	sfx_win = make_audio_player("res://assets/sounds/win.mp3", false)
	sfx_lose = make_audio_player("res://assets/sounds/lose.mp3", false)

func make_audio_player(path: String, should_loop: bool) -> AudioStreamPlayer:
	var p = AudioStreamPlayer.new()
	if ResourceLoader.exists(path):
		var stream = load(path)
		if should_loop:
			if stream is AudioStreamWAV: stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
			elif stream is AudioStreamMP3: stream.loop = true
			elif stream is AudioStreamOggVorbis: stream.loop = true
		p.stream = stream
	add_child(p)
	return p

func apply_master_volume(val: float):
	GameState.master_volume = val
	var bus_idx = AudioServer.get_bus_index("Master")
	if val <= 0.01:
		AudioServer.set_bus_mute(bus_idx, true)
	else:
		AudioServer.set_bus_mute(bus_idx, false)
		AudioServer.set_bus_volume_db(bus_idx, linear_to_db(val))

func stop_end_sounds():
	if sfx_win and sfx_win.playing: sfx_win.stop()
	if sfx_lose and sfx_lose.playing: sfx_lose.stop()
	if sfx_walk and sfx_walk.playing: sfx_walk.stop()
	if sfx_killed and sfx_killed.playing: sfx_killed.stop()
	if sfx_yee and sfx_yee.playing: sfx_yee.stop()
	if sfx_hurt and sfx_hurt.playing: sfx_hurt.stop()
	if sfx_heal and sfx_heal.playing: sfx_heal.stop()

func do_jump():
	if is_on_floor() and not match_ended and not is_dead:
		velocity.y = JUMP_VELOCITY
		if sfx_jump and sfx_jump.stream:
			sfx_jump.play()

func load_fps_gun_model():
	if old_gun: old_gun.visible = false
	if not camera: return
	fps_gun_holder = Node3D.new()
	fps_gun_holder.position = gun_default_pos
	fps_gun_holder.rotation = gun_default_rot
	camera.add_child(fps_gun_holder)

	var gun_path = "res://assets/gun/scene.gltf"
	if ResourceLoader.exists(gun_path):
		var gun_model = load(gun_path).instantiate()
		gun_model.scale = Vector3(0.85, 0.85, 0.85)
		fps_gun_holder.add_child(gun_model)
	else:
		var box = CSGBox3D.new()
		box.size = Vector3(0.12, 0.16, 0.65)
		fps_gun_holder.add_child(box)

func load_player_character_model():
	var char_path = "res://assets/thief/scene.gltf"
	if not ResourceLoader.exists(char_path): return
	player_body_model = load(char_path).instantiate()
	player_body_model.visible = false
	player_body_model.scale = Vector3(0.5, 0.5, 0.5)
	player_body_model.position = Vector3(0, -1.0, 0.55)
	player_body_model.rotation.y = PI
	add_child(player_body_model)
	char_anim = find_animation_player(player_body_model)
	if char_anim:
		var anims = char_anim.get_animation_list()
		if anims.size() > 0: walk_anim_name = anims[0]

func spawn_enemy_bot():
	if _has_two_or_more_users():
		return
	var parent_node = get_parent()
	if not parent_node: return
	var bot_script = load("res://enemy_bot.gd")
	if not bot_script: return
	var bot = CharacterBody3D.new()
	bot.name = "EnemyBot"
	bot.set_script(bot_script)
	bot.position = Vector3(0, 2.5, -20)
	bot.player_ref = self
	parent_node.add_child.call_deferred(bot)

func _ensure_remote_player(id: int, pname: String = ""):
	var local_id := _get_local_sync_id()
	if id <= 0 or id == local_id:
		return
	_clear_existing_bots()
	if remote_players.has(id) and is_instance_valid(remote_players[id]):
		var existing = remote_players[id]
		if pname.strip_edges() != "" and "display_name" in existing:
			existing.display_name = pname.strip_edges()
		return
	var parent_node = get_parent()
	if not parent_node:
		return
	var script = load("res://remote_player.gd")
	if not script:
		return
	var rp = Node3D.new()
	rp.name = "RemotePlayer_" + str(id)
	rp.set_script(script)
	rp.peer_id = id
	var resolved_name := pname.strip_edges()
	if resolved_name == "":
		resolved_name = str(GameState.connected_players.get(id, "Player " + str(id)))
	rp.display_name = resolved_name
	rp.local_player_ref = self
	rp.position = Vector3(0, 1.5, -18 if GameState.is_lobby_leader() else 18)
	parent_node.add_child.call_deferred(rp)
	remote_players[id] = rp

func spawn_remote_players():
	var local_id := _get_local_sync_id()
	if multiplayer and multiplayer.has_multiplayer_peer():
		for id in multiplayer.get_peers():
			_ensure_remote_player(int(id), str(GameState.connected_players.get(id, "")))
	for id in GameState.connected_players.keys():
		var pid := int(id)
		if pid != local_id:
			_ensure_remote_player(pid, str(GameState.connected_players[id]))

func _apply_remote_hit(target_id: int, dmg: int):
	var attacker_id := _get_local_sync_id()
	if multiplayer and multiplayer.has_multiplayer_peer() and multiplayer.get_peers().has(target_id):
		rpc_id(target_id, "receive_remote_damage", dmg, global_position, attacker_id)
	elif GameState.has_method("is_ws_open") and GameState.is_ws_open():
		GameState.send_ws_relay(target_id, {
			"kind": "damage",
			"target_id": target_id,
			"attacker_id": attacker_id,
			"amount": dmg,
			"x": global_position.x,
			"y": global_position.y,
			"z": global_position.z
		})

func _on_ws_relay_received(from_id: int, data: Dictionary):
	var kind := String(data.get("kind", ""))
	var sender_id := int(data.get("id", from_id))
	if sender_id <= 0:
		sender_id = from_id
	var local_id := _get_local_sync_id()
	if sender_id == local_id:
		return

	match kind:
		"player_ready":
			var rname := String(data.get("name", ""))
			if rname != "":
				GameState.connected_players[sender_id] = rname
			_ensure_remote_player(sender_id, rname)
		"transform":
			var rname := String(data.get("name", ""))
			_ensure_remote_player(sender_id, rname)
			var pos := Vector3(float(data.get("x", 0.0)), float(data.get("y", 1.5)), float(data.get("z", 0.0)))
			var rot_y := float(data.get("rot_y", 0.0))
			var moving := bool(data.get("moving", false))
			if remote_players.has(sender_id) and is_instance_valid(remote_players[sender_id]):
				remote_players[sender_id].update_transform(pos, rot_y, moving)
		"vis":
			_ensure_remote_player(sender_id)
			var vis := bool(data.get("visible", true))
			if remote_players.has(sender_id) and is_instance_valid(remote_players[sender_id]):
				remote_players[sender_id].visible = vis
		"tracer":
			var fpos := Vector3(float(data.get("fx", 0.0)), float(data.get("fy", 0.0)), float(data.get("fz", 0.0)))
			var tpos := Vector3(float(data.get("tx", 0.0)), float(data.get("ty", 0.0)), float(data.get("tz", 0.0)))
			spawn_bullet_tracer(fpos, tpos)
		"damage":
			var target_id := int(data.get("target_id", local_id))
			if target_id != local_id:
				return
			var dmg := int(data.get("amount", 50))
			var attacker_id := int(data.get("attacker_id", sender_id))
			var apos := Vector3(float(data.get("x", 0.0)), float(data.get("y", 0.0)), float(data.get("z", 0.0)))
			if match_ended or is_dead:
				return
			var was_alive = not is_dead
			apply_player_damage(dmg, apos)
			if was_alive and is_dead:
				GameState.send_ws_relay(attacker_id, {
					"kind": "kill_confirm",
					"attacker_id": attacker_id,
					"victim_name": GameState.player_name
				})
		"kill_confirm":
			var attacker_id := int(data.get("attacker_id", 0))
			if attacker_id != 0 and attacker_id != local_id:
				return
			var vname := String(data.get("victim_name", "Opponent"))
			confirm_remote_kill(vname)

func spawn_heart_pickup():
	var parent_node = get_parent()
	if not parent_node: return
	heart_pickup = Area3D.new()
	heart_pickup.name = "HeartPickup"

	var col = CollisionShape3D.new()
	var shape = SphereShape3D.new()
	shape.radius = 0.9
	col.shape = shape
	heart_pickup.add_child(col)

	var heart_mat = StandardMaterial3D.new()
	heart_mat.albedo_color = Color(1.0, 0.12, 0.25)
	heart_mat.emission_enabled = true
	heart_mat.emission = Color(1.0, 0.08, 0.2)
	heart_mat.emission_energy_multiplier = 3.0

	var left_lobe = CSGSphere3D.new()
	left_lobe.radius = 0.28
	left_lobe.position = Vector3(-0.2, 0.2, 0)
	left_lobe.material = heart_mat
	heart_pickup.add_child(left_lobe)

	var right_lobe = CSGSphere3D.new()
	right_lobe.radius = 0.28
	right_lobe.position = Vector3(0.2, 0.2, 0)
	right_lobe.material = heart_mat
	heart_pickup.add_child(right_lobe)

	var tip = CSGBox3D.new()
	tip.size = Vector3(0.45, 0.45, 0.35)
	tip.position = Vector3(0, -0.02, 0)
	tip.rotation_degrees = Vector3(0, 0, 45)
	tip.material = heart_mat
	heart_pickup.add_child(tip)

	var aura = OmniLight3D.new()
	aura.light_color = Color(1.0, 0.15, 0.3)
	aura.light_energy = 2.5
	aura.omni_range = 4.5
	heart_pickup.add_child(aura)

	heart_pickup.body_entered.connect(func(body):
		if body == self and not match_ended and not is_dead:
			player_hp = MAX_HP
			update_health_ui()
			if sfx_heal and sfx_heal.stream:
				sfx_heal.play()
			relocate_heart_pickup()
	)
	parent_node.add_child.call_deferred(heart_pickup)
	call_deferred("relocate_heart_pickup")

func relocate_heart_pickup():
	if heart_pickup:
		heart_pickup.global_position = Vector3(randf_range(-18, 18), heart_base_y, randf_range(-24, 18))

func find_animation_player(node: Node) -> AnimationPlayer:
	if node is AnimationPlayer: return node
	for child in node.get_children():
		var found = find_animation_player(child)
		if found: return found
	return null

func create_blur_overlay() -> ColorRect:
	var rect = ColorRect.new()
	rect.visible = false
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_STOP
	var shader = Shader.new()
	shader.code = """
shader_type canvas_item;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform float blur_amount : hint_range(0.0, 5.0) = 2.8;
void fragment() {
	vec4 col = textureLod(screen_tex, SCREEN_UV, blur_amount);
	COLOR = vec4(col.rgb * 0.72, 1.0);
}
"""
	var mat = ShaderMaterial.new()
	mat.shader = shader
	rect.material = mat
	return rect

func set_settings_open(is_open: bool):
	if settings_panel:
		settings_panel.visible = is_open
	if blur_overlay:
		blur_overlay.visible = is_open
	if not OS.has_feature("mobile"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if is_open else Input.MOUSE_MODE_CAPTURED

func _make_mobile_slider(min_v: float, max_v: float, step_v: float, init_v: float, pos: Vector2, width: float) -> HSlider:
	var s := HSlider.new()
	s.min_value = min_v
	s.max_value = max_v
	s.step = step_v
	s.value = init_v
	s.position = pos
	s.size = Vector2(width, 36)
	s.custom_minimum_size = Vector2(width, 36)
	s.focus_mode = Control.FOCUS_NONE
	s.mouse_filter = Control.MOUSE_FILTER_STOP

	var groove := StyleBoxFlat.new()
	groove.bg_color = Color(0.14, 0.22, 0.36, 0.95)
	groove.set_corner_radius_all(5)
	groove.content_margin_top = 12
	groove.content_margin_bottom = 12

	var grabber := StyleBoxFlat.new()
	grabber.bg_color = Color(0.18, 0.85, 0.35, 1.0)
	grabber.set_corner_radius_all(8)
	grabber.expand_margin_top = 8
	grabber.expand_margin_bottom = 8
	grabber.expand_margin_left = 6
	grabber.expand_margin_right = 6

	s.add_theme_stylebox_override("slider", groove)
	s.add_theme_stylebox_override("grabber_area", grabber)
	s.add_theme_stylebox_override("grabber_area_highlight", grabber)
	s.add_theme_stylebox_override("grabber", grabber)
	s.add_theme_stylebox_override("grabber_highlight", grabber)

	s.gui_input.connect(func(event: InputEvent):
		if event is InputEventScreenTouch and event.pressed:
			var ratio := clampf(event.position.x / max(s.size.x, 1.0), 0.0, 1.0)
			s.value = snappedf(lerpf(s.min_value, s.max_value, ratio), s.step)
		elif event is InputEventScreenDrag:
			var ratio := clampf(event.position.x / max(s.size.x, 1.0), 0.0, 1.0)
			s.value = snappedf(lerpf(s.min_value, s.max_value, ratio), s.step)
	)
	return s

func build_hud_and_menus():
	if not canvas: return

	var green_main := Color(0.18, 0.80, 0.12)
	var green_border := Color(0.06, 0.34, 0.04)
	var blue_main := Color(0.08, 0.62, 0.96)
	var blue_border := Color(0.03, 0.25, 0.45)
	var red_main := Color(0.95, 0.12, 0.25)
	var red_border := Color(0.45, 0.04, 0.10)

	kill_feed_label = Label.new()
	kill_feed_label.set_anchors_preset(Control.PRESET_TOP_LEFT)
	kill_feed_label.offset_left = 20
	kill_feed_label.offset_right = 420
	kill_feed_label.offset_top = 16
	kill_feed_label.offset_bottom = 44
	kill_feed_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	kill_feed_label.add_theme_font_size_override("font_size", 20)
	kill_feed_label.add_theme_color_override("font_color", Color(1.0, 0.9, 0.25))
	kill_feed_label.text = ""
	canvas.add_child(kill_feed_label)

	respawn_countdown_label = Label.new()
	respawn_countdown_label.visible = false
	respawn_countdown_label.set_anchors_preset(Control.PRESET_CENTER)
	respawn_countdown_label.offset_left = -300
	respawn_countdown_label.offset_right = 300
	respawn_countdown_label.offset_top = -60
	respawn_countdown_label.offset_bottom = 60
	respawn_countdown_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	respawn_countdown_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	respawn_countdown_label.add_theme_font_size_override("font_size", 58)
	respawn_countdown_label.add_theme_color_override("font_color", Color(0.18, 0.95, 0.35))
	canvas.add_child(respawn_countdown_label)

	back_dmg_indicator = ColorRect.new()
	back_dmg_indicator.color = Color(1.0, 0.08, 0.08, 0.0)
	back_dmg_indicator.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	back_dmg_indicator.offset_left = -300
	back_dmg_indicator.offset_right = 300
	back_dmg_indicator.offset_top = -110
	back_dmg_indicator.offset_bottom = -10
	back_dmg_indicator.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.add_child(back_dmg_indicator)

	score_label = Label.new()
	score_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	score_label.offset_left = -240
	score_label.offset_right = 240
	score_label.offset_top = 12
	score_label.offset_bottom = 42
	score_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	score_label.add_theme_font_size_override("font_size", 24)
	score_label.text = "YOU: 0 / %d  |  ENEMY: 0 / %d" % [GameState.kills_to_win, GameState.kills_to_win]
	canvas.add_child(score_label)

	timer_label = Label.new()
	timer_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	timer_label.offset_left = -80
	timer_label.offset_right = 80
	timer_label.offset_top = 40
	timer_label.offset_bottom = 68
	timer_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	timer_label.add_theme_font_size_override("font_size", 22)
	timer_label.text = "05:00"
	canvas.add_child(timer_label)

	health_bar = ProgressBar.new()
	health_bar.min_value = 0
	health_bar.max_value = MAX_HP
	health_bar.value = player_hp
	health_bar.show_percentage = false
	health_bar.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	health_bar.offset_left = -150
	health_bar.offset_right = 150
	health_bar.offset_top = -46
	health_bar.offset_bottom = -20
	var fill_style = StyleBoxFlat.new()
	fill_style.bg_color = Color(0.18, 0.85, 0.35)
	fill_style.corner_radius_top_left = 6
	fill_style.corner_radius_top_right = 6
	fill_style.corner_radius_bottom_left = 6
	fill_style.corner_radius_bottom_right = 6
	health_bar.add_theme_stylebox_override("fill", fill_style)
	canvas.add_child(health_bar)

	health_text = Label.new()
	health_text.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	health_text.offset_left = -150
	health_text.offset_right = 150
	health_text.offset_top = -47
	health_text.offset_bottom = -20
	health_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	health_text.text = "HP: 100 / 100"
	canvas.add_child(health_text)

	ammo_label = Label.new()
	ammo_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	ammo_label.offset_left = -140
	ammo_label.offset_right = 140
	ammo_label.offset_top = -84
	ammo_label.offset_bottom = -52
	ammo_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ammo_label.add_theme_font_size_override("font_size", 24)
	ammo_label.text = "AMMO: 30 / 30"
	canvas.add_child(ammo_label)

	reload_btn = Button.new()
	reload_btn.text = "RELOAD"
	reload_btn.position = Vector2(1010, 540)
	reload_btn.size = Vector2(110, 50)
	reload_btn.focus_mode = Control.FOCUS_NONE
	GameState.apply_glossy_button_style(reload_btn, blue_main, blue_border, 12, 16)
	reload_btn.pressed.connect(func(): if not is_editing_loadout and not is_dead: start_reload())
	canvas.add_child(reload_btn)

	save_loadout_btn = Button.new()
	save_loadout_btn.text = "SAVE LAYOUT"
	save_loadout_btn.visible = false
	save_loadout_btn.set_anchors_preset(Control.PRESET_CENTER_TOP)
	save_loadout_btn.offset_left = -100
	save_loadout_btn.offset_right = 100
	save_loadout_btn.offset_top = 80
	save_loadout_btn.offset_bottom = 130
	GameState.apply_glossy_button_style(save_loadout_btn, green_main, green_border, 14, 18)
	save_loadout_btn.pressed.connect(finish_loadout_edit)
	canvas.add_child(save_loadout_btn)

	var set_btn = Button.new()
	set_btn.text = "SETTINGS"
	set_btn.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	set_btn.offset_left = -150
	set_btn.offset_right = -20
	set_btn.offset_top = 16
	set_btn.offset_bottom = 58
	set_btn.focus_mode = Control.FOCUS_NONE
	GameState.apply_glossy_button_style(set_btn, blue_main, blue_border, 12, 16)
	set_btn.pressed.connect(func():
		set_settings_open(not settings_panel.visible)
	)
	canvas.add_child(set_btn)

	blur_overlay = create_blur_overlay()
	canvas.add_child(blur_overlay)

	settings_panel = Panel.new()
	settings_panel.visible = false
	settings_panel.set_anchors_preset(Control.PRESET_CENTER)
	settings_panel.offset_left = -200
	settings_panel.offset_right = 200
	settings_panel.offset_top = -315
	settings_panel.offset_bottom = 315
	settings_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	GameState.apply_settings_panel_style(settings_panel)
	canvas.add_child(settings_panel)

	var gfx_names = ["LOW", "MEDIUM", "HIGH"]
	var gfx_btn = Button.new()
	gfx_btn.text = "GRAPHICS: " + gfx_names[GameState.graphics_quality]
	gfx_btn.position = Vector2(40, 16)
	gfx_btn.size = Vector2(320, 40)
	GameState.apply_glossy_button_style(gfx_btn, blue_main, blue_border, 12, 18)
	gfx_btn.pressed.connect(func():
		GameState.graphics_quality = (GameState.graphics_quality + 1) % 3
		gfx_btn.text = "GRAPHICS: " + gfx_names[GameState.graphics_quality]
		GameState.save_settings()
		var dl = get_node_or_null("../DirectionalLight3D")
		if dl: dl.shadow_enabled = GameState.graphics_quality >= 2
	)
	settings_panel.add_child(gfx_btn)

	var vol_lbl = Label.new()
	vol_lbl.position = Vector2(40, 62)
	vol_lbl.size = Vector2(320, 24)
	vol_lbl.text = "INGAME SOUND: %d%%" % int(GameState.master_volume * 100)
	settings_panel.add_child(vol_lbl)

	var vol_slider = _make_mobile_slider(0.0, 1.0, 0.05, GameState.master_volume, Vector2(40, 86), 320.0)
	vol_slider.value_changed.connect(func(v):
		apply_master_volume(v)
		GameState.save_settings()
		vol_lbl.text = "INGAME SOUND: %d%%" % int(v * 100)
	)
	settings_panel.add_child(vol_slider)

	var mus_lbl = Label.new()
	mus_lbl.position = Vector2(40, 126)
	mus_lbl.size = Vector2(320, 24)
	mus_lbl.text = "MUSIC VOLUME: %d%%" % int(MusicManager.music_volume * 100)
	settings_panel.add_child(mus_lbl)

	var mus_slider = _make_mobile_slider(0.0, 1.0, 0.05, MusicManager.music_volume, Vector2(40, 150), 320.0)
	mus_slider.value_changed.connect(func(v):
		MusicManager.set_music_volume(v)
		mus_lbl.text = "MUSIC VOLUME: %d%%" % int(v * 100)
	)
	settings_panel.add_child(mus_slider)

	gyro_btn = Button.new()
	gyro_btn.text = "GYROSCOPE: ON" if gyro_enabled else "GYROSCOPE: OFF"
	gyro_btn.position = Vector2(40, 192)
	gyro_btn.size = Vector2(320, 40)
	GameState.apply_glossy_button_style(gyro_btn, blue_main, blue_border, 12, 18)
	gyro_btn.pressed.connect(func():
		gyro_enabled = not gyro_enabled
		_has_gravity_baseline = false
		gyro_btn.text = "GYROSCOPE: ON" if gyro_enabled else "GYROSCOPE: OFF"
		gyro_sens_lbl.visible = gyro_enabled
		gyro_sens_slider.visible = gyro_enabled
	)
	settings_panel.add_child(gyro_btn)

	gyro_sens_lbl = Label.new()
	gyro_sens_lbl.position = Vector2(40, 238)
	gyro_sens_lbl.size = Vector2(320, 24)
	gyro_sens_lbl.text = "GYRO SENSITIVITY: %.1f" % gyro_sensitivity
	gyro_sens_lbl.visible = gyro_enabled
	settings_panel.add_child(gyro_sens_lbl)

	gyro_sens_slider = _make_mobile_slider(0.2, 4.0, 0.1, gyro_sensitivity, Vector2(40, 262), 320.0)
	gyro_sens_slider.visible = gyro_enabled
	gyro_sens_slider.value_changed.connect(func(v):
		gyro_sensitivity = v
		gyro_sens_lbl.text = "GYRO SENSITIVITY: %.1f" % v
	)
	settings_panel.add_child(gyro_sens_slider)

	var loadout_btn = Button.new()
	loadout_btn.text = "EDIT LOADOUT (MOVE BUTTONS)"
	loadout_btn.position = Vector2(40, 308)
	loadout_btn.size = Vector2(320, 42)
	GameState.apply_glossy_button_style(loadout_btn, blue_main, blue_border, 12, 16)
	loadout_btn.pressed.connect(func():
		set_settings_open(false)
		is_editing_loadout = true
		save_loadout_btn.visible = true
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	)
	settings_panel.add_child(loadout_btn)

	var inv_btn = Button.new()
	inv_btn.text = "INVITE CODE: " + GameState.team_code
	inv_btn.position = Vector2(40, 358)
	inv_btn.size = Vector2(320, 40)
	GameState.apply_glossy_button_style(inv_btn, blue_main, blue_border, 12, 16)
	inv_btn.pressed.connect(func(): inv_btn.text = "IP: " + GameState.get_local_ip())
	settings_panel.add_child(inv_btn)

	var leave_btn = Button.new()
	leave_btn.text = "LEAVE TO LOBBY"
	leave_btn.position = Vector2(40, 406)
	leave_btn.size = Vector2(320, 40)
	GameState.apply_glossy_button_style(leave_btn, red_main, red_border, 12, 18)
	leave_btn.pressed.connect(go_back_to_lobby)
	settings_panel.add_child(leave_btn)

	var close_btn = Button.new()
	close_btn.text = "RESUME"
	close_btn.position = Vector2(120, 560)
	close_btn.size = Vector2(160, 42)
	GameState.apply_glossy_button_style(close_btn, green_main, green_border, 12, 18)
	close_btn.pressed.connect(func():
		set_settings_open(false)
	)
	settings_panel.add_child(close_btn)

	fade_overlay = ColorRect.new()
	fade_overlay.color = Color(0, 0, 0, 0)
	fade_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	fade_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.add_child(fade_overlay)

	winner_panel = Panel.new()
	winner_panel.visible = false
	winner_panel.set_anchors_preset(Control.PRESET_CENTER)
	winner_panel.offset_left = -260
	winner_panel.offset_right = 260
	winner_panel.offset_top = -180
	winner_panel.offset_bottom = 180
	GameState.apply_settings_panel_style(winner_panel)
	canvas.add_child(winner_panel)

	winner_label = Label.new()
	winner_label.position = Vector2(20, 25)
	winner_label.size = Vector2(480, 45)
	winner_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	winner_label.add_theme_font_size_override("font_size", 28)
	winner_panel.add_child(winner_label)

	leaderboard_label = Label.new()
	leaderboard_label.position = Vector2(40, 85)
	leaderboard_label.size = Vector2(440, 170)
	leaderboard_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	leaderboard_label.add_theme_font_size_override("font_size", 22)
	winner_panel.add_child(leaderboard_label)

	var back_lob = Button.new()
	back_lob.text = "BACK TO LOBBY"
	back_lob.position = Vector2(160, 280)
	back_lob.size = Vector2(200, 50)
	GameState.apply_glossy_button_style(back_lob, green_main, green_border, 14, 18)
	back_lob.pressed.connect(go_back_to_lobby)
	winner_panel.add_child(back_lob)

func apply_saved_loadout():
	if fire_btn: fire_btn.position = GameState.hud_positions.get("FireBtn", fire_btn.position)
	if jump_btn: jump_btn.position = GameState.hud_positions.get("JumpBtn", jump_btn.position)
	if reload_btn: reload_btn.position = GameState.hud_positions.get("ReloadBtn", reload_btn.position)
	if joystick: joystick.position = GameState.hud_positions.get("Joystick", joystick.position)

func finish_loadout_edit():
	is_editing_loadout = false
	dragging_control = null
	save_loadout_btn.visible = false
	if fire_btn: GameState.hud_positions["FireBtn"] = fire_btn.position
	if jump_btn: GameState.hud_positions["JumpBtn"] = jump_btn.position
	if reload_btn: GameState.hud_positions["ReloadBtn"] = reload_btn.position
	if joystick: GameState.hud_positions["Joystick"] = joystick.position
	GameState.save_settings()
	if not OS.has_feature("mobile"):
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func show_kill_feed(killer: String, victim: String):
	if kill_feed_label:
		kill_feed_label.text = killer + " eliminated " + victim
		get_tree().create_timer(3.0).timeout.connect(func():
			if kill_feed_label and kill_feed_label.text == killer + " eliminated " + victim:
				kill_feed_label.text = ""
		)

func set_player_invisible(state: bool):
	if fps_gun_holder:
		fps_gun_holder.visible = not state
	if player_body_model:
		player_body_model.visible = false
	var col = get_node_or_null("CollisionShape3D")
	if col:
		col.disabled = state
	if multiplayer.has_multiplayer_peer() and multiplayer.get_peers().size() > 0:
		rpc("sync_player_visibility", multiplayer.get_unique_id(), not state)
	elif GameState.has_method("is_ws_open") and GameState.is_ws_open():
		GameState.send_ws_relay(0, {
			"kind": "vis",
			"id": _get_local_sync_id(),
			"visible": not state
		})

func start_self_respawn_sequence():
	is_dead = true
	is_firing_mobile = false
	respawn_timer = 3.0
	if sfx_walk and sfx_walk.playing:
		sfx_walk.stop()
	set_player_invisible(true)
	if respawn_countdown_label:
		respawn_countdown_label.visible = true
		respawn_countdown_label.text = "RESPAWN IN 3"

func finish_self_respawn():
	is_dead = false
	player_hp = MAX_HP
	update_health_ui()
	global_position = find_safe_player_spawn()
	velocity = Vector3.ZERO
	set_player_invisible(false)
	if respawn_countdown_label:
		respawn_countdown_label.visible = false

func find_safe_player_spawn() -> Vector3:
	var world_3d = get_world_3d()
	if world_3d:
		var space_state = world_3d.direct_space_state
		var tx = randf_range(-16, 16)
		var tz = randf_range(-18, 18)
		var rq = PhysicsRayQueryParameters3D.create(Vector3(tx, 10.0, tz), Vector3(tx, -2.0, tz))
		rq.exclude = [self]
		rq.collide_with_areas = false
		rq.collide_with_bodies = true
		var hit = space_state.intersect_ray(rq)
		if hit and hit.position.y < 3.5:
			return hit.position + Vector3(0, 1.2, 0)
	return Vector3(0, 3.0, 20)

func update_health_ui():
	if health_bar:
		health_bar.value = player_hp
	if health_text:
		health_text.text = "HP: %d / %d" % [player_hp, MAX_HP]

func apply_player_damage(amount: int, attacker_pos: Vector3 = Vector3.ZERO):
	if match_ended or is_dead: return

	if sfx_hurt and sfx_hurt.stream:
		sfx_hurt.play()

	if attacker_pos != Vector3.ZERO and back_dmg_indicator:
		var to_attacker = (attacker_pos - global_position).normalized()
		var forward = -global_transform.basis.z
		if forward.dot(to_attacker) < -0.2:
			back_dmg_indicator.color.a = 0.7

	player_hp -= amount
	if player_hp <= 0:
		player_hp = 0
		update_health_ui()
		GameState.enemy_kills += 1
		if sfx_killed and sfx_killed.stream:
			sfx_killed.play()
		show_kill_feed("Opponent", GameState.player_name)
		update_score_and_check_end()
		if not match_ended:
			start_self_respawn_sequence()
	else:
		update_health_ui()

func _input(event):
	if is_editing_loadout:
		if event is InputEventMouseButton or event is InputEventScreenTouch:
			if event.pressed:
				var p = event.position
				for ctrl in [fire_btn, jump_btn, reload_btn, joystick]:
					if ctrl and Rect2(ctrl.global_position, ctrl.size).has_point(p):
						dragging_control = ctrl
						break
			else:
				dragging_control = null
		elif (event is InputEventMouseMotion or event is InputEventScreenDrag) and dragging_control:
			dragging_control.position += event.relative
		return

	if settings_panel and settings_panel.visible: return
	if match_ended: return

	if not is_dead and event is InputEventKey and event.pressed and event.keycode == KEY_R:
		start_reload()

	if not OS.has_feature("mobile"):
		if event is InputEventMouseButton and event.pressed:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			rotate_y(-event.relative.x * MOUSE_SENSITIVITY)
			if camera:
				camera.rotate_x(-event.relative.y * MOUSE_SENSITIVITY)
				camera.rotation.x = clamp(camera.rotation.x, deg_to_rad(-80), deg_to_rad(80))
		if event.is_action_pressed("ui_cancel"):
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

	if event is InputEventScreenTouch:
		if event.pressed:
			if event.position.x < get_viewport().get_visible_rect().size.x * 0.45 and move_touch_id == -1:
				move_touch_id = event.index
			elif event.position.x >= get_viewport().get_visible_rect().size.x * 0.45 and aim_touch_id == -1:
				aim_touch_id = event.index
		else:
			if event.index == move_touch_id:
				move_touch_id = -1
				move_input = Vector2.ZERO
			if event.index == aim_touch_id:
				aim_touch_id = -1

	if event is InputEventScreenDrag:
		if event.index == aim_touch_id:
			rotate_y(-event.relative.x * TOUCH_SENSITIVITY)
			if camera:
				camera.rotate_x(-event.relative.y * TOUCH_SENSITIVITY)
				camera.rotation.x = clamp(camera.rotation.x, deg_to_rad(-80), deg_to_rad(80))
		elif event.index == move_touch_id and joystick:
			var center = joystick.global_position + (joystick.size / 2.0)
			move_input = ((event.position - center) / (joystick.size.x / 2.0)).limit_length(1.0)

func start_reload():
	if is_reloading or ammo == MAX_AMMO or match_ended or is_dead: return
	is_reloading = true
	reload_timer = RELOAD_TIME
	if ammo_label:
		ammo_label.text = "RELOADING..."

func update_reload_animation(delta):
	if not fps_gun_holder:
		return
	if not is_reloading:
		fps_gun_holder.position = fps_gun_holder.position.lerp(gun_default_pos, 12.0 * delta)
		fps_gun_holder.rotation = fps_gun_holder.rotation.lerp(gun_default_rot, 12.0 * delta)
		return
	reload_timer -= delta
	var progress = 1.0 - clamp(reload_timer / RELOAD_TIME, 0.0, 1.0)
	var dip = sin(progress * PI) * 0.28
	var tilt = sin(progress * PI) * 0.55
	fps_gun_holder.position = gun_default_pos + Vector3(0.0, -dip, 0.08 * sin(progress * PI))
	fps_gun_holder.rotation = gun_default_rot + Vector3(tilt, 0.0, 0.25 * sin(progress * PI))
	if reload_timer <= 0.0:
		is_reloading = false
		ammo = MAX_AMMO
		if ammo_label:
			ammo_label.text = "AMMO: %d / %d" % [ammo, MAX_AMMO]

func _apply_mobile_gyro(delta: float):
	if not gyro_enabled or not camera:
		return
	var gyro: Vector3 = Input.get_gyroscope()
	if gyro.length() > 0.004:
		rotate_y(-gyro.y * gyro_sensitivity * delta)
		camera.rotate_x(-gyro.x * gyro_sensitivity * delta)
		camera.rotation.x = clamp(camera.rotation.x, deg_to_rad(-80), deg_to_rad(80))
		return

	var grav: Vector3 = Input.get_gravity()
	if grav.length() > 0.1:
		var gdir := grav.normalized()
		if not _has_gravity_baseline:
			_last_gravity_dir = gdir
			_has_gravity_baseline = true
			return
		var gdelta := gdir - _last_gravity_dir
		_last_gravity_dir = _last_gravity_dir.lerp(gdir, 14.0 * delta)
		if gdelta.length() > 0.003:
			rotate_y(-gdelta.x * gyro_sensitivity * 2.2)
			camera.rotate_x(-gdelta.y * gyro_sensitivity * 2.2)
			camera.rotation.x = clamp(camera.rotation.x, deg_to_rad(-80), deg_to_rad(80))

func _physics_process(delta):
	if heart_pickup:
		heart_time += delta
		heart_pickup.rotate_y(2.4 * delta)
		heart_pickup.global_position.y = heart_base_y + sin(heart_time * 3.0) * 0.25

	if back_dmg_indicator and back_dmg_indicator.color.a > 0.0:
		back_dmg_indicator.color.a = max(0.0, back_dmg_indicator.color.a - 1.5 * delta)

	if is_dead:
		respawn_timer -= delta
		if respawn_countdown_label:
			respawn_countdown_label.visible = true
			respawn_countdown_label.text = "RESPAWN IN %d" % max(1, int(ceil(respawn_timer)))
		if respawn_timer <= 0.0 and not match_ended:
			finish_self_respawn()

	if is_editing_loadout or (settings_panel and settings_panel.visible) or match_ended:
		if sfx_walk and sfx_walk.playing: sfx_walk.stop()
		return

	match_time_left -= delta
	if match_time_left <= 0:
		match_time_left = 0
		end_match_by_time()
	if timer_label:
		timer_label.text = "%02d:%02d" % [int(match_time_left) / 60, int(match_time_left) % 60]

	if is_dead:
		if sfx_walk and sfx_walk.playing: sfx_walk.stop()
		return

	if not is_on_floor(): velocity.y -= gravity * delta
	if Input.is_action_just_pressed("ui_accept"): do_jump()

	var input_dir = move_input
	if Input.is_key_pressed(KEY_W): input_dir.y -= 1
	if Input.is_key_pressed(KEY_S): input_dir.y += 1
	if Input.is_key_pressed(KEY_A): input_dir.x -= 1
	if Input.is_key_pressed(KEY_D): input_dir.x += 1
	if input_dir.length() > 1.0: input_dir = input_dir.normalized()

	var direction = (transform.basis * Vector3(input_dir.x, 0, input_dir.y)).normalized()
	if direction:
		velocity.x = direction.x * SPEED
		velocity.z = direction.z * SPEED
	else:
		velocity.x = move_toward(velocity.x, 0, SPEED)
		velocity.z = move_toward(velocity.z, 0, SPEED)

	move_and_slide()

	if gyro_enabled:
		_apply_mobile_gyro(delta)

	var is_moving = Vector2(velocity.x, velocity.z).length() > 0.2 and is_on_floor()
	if sfx_walk and sfx_walk.stream:
		if is_moving:
			if not sfx_walk.playing: sfx_walk.play()
		else:
			if sfx_walk.playing: sfx_walk.stop()

	fire_cooldown -= delta
	var want_to_shoot = is_firing_mobile or (not OS.has_feature("mobile") and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT))
	if want_to_shoot and fire_cooldown <= 0.0 and not is_reloading:
		if ammo > 0:
			shoot()
			fire_cooldown = 0.14
		else:
			start_reload()

	update_reload_animation(delta)

	var ws_open := GameState.has_method("is_ws_open") and GameState.is_ws_open()
	if ws_open and remote_players.is_empty():
		_ws_announce_timer -= delta
		if _ws_announce_timer <= 0.0:
			_ws_announce_timer = 1.0
			_announce_ws_presence()

	net_sync_timer -= delta
	if net_sync_timer <= 0.0:
		net_sync_timer = 0.05
		var lid := _get_local_sync_id()
		if multiplayer.has_multiplayer_peer() and multiplayer.get_peers().size() > 0:
			rpc("sync_player_transform", lid, global_position, rotation.y, is_moving)
		elif ws_open:
			GameState.send_ws_relay(0, {
				"kind": "transform",
				"id": lid,
				"name": GameState.player_name,
				"x": global_position.x,
				"y": global_position.y,
				"z": global_position.z,
				"rot_y": rotation.y,
				"moving": is_moving
			})

func shoot():
	if ammo <= 0 or is_reloading or match_ended or is_dead:
		return
	ammo -= 1
	if ammo_label:
		ammo_label.text = "AMMO: %d / %d" % [ammo, MAX_AMMO]
	if sfx_fire and sfx_fire.stream:
		sfx_fire.play()
	if fps_gun_holder:
		fps_gun_holder.position.z += 0.08
		fps_gun_holder.rotation.x -= 0.06

	var start_pos: Vector3 = fps_gun_holder.global_position if fps_gun_holder else global_position
	var end_pos: Vector3 = start_pos + (-camera.global_transform.basis.z * 80.0 if camera else -global_transform.basis.z * 80.0)

	if aim_ray:
		aim_ray.force_raycast_update()
		end_pos = aim_ray.global_transform * aim_ray.target_position

		if aim_ray.is_colliding():
			end_pos = aim_ray.get_collision_point()
			var hit_obj = aim_ray.get_collider()
			if hit_obj and hit_obj.name == "HeadHitbox":
				var bot = hit_obj.get_meta("bot_ref")
				if bot and bot.take_damage(100):
					register_kill()
			elif hit_obj and hit_obj.name == "BodyHitbox":
				var bot = hit_obj.get_meta("bot_ref")
				if bot and bot.take_damage(50):
					register_kill()
			elif hit_obj and hit_obj.name == "EnemyBot":
				if hit_obj.has_method("take_damage") and hit_obj.take_damage(50):
					register_kill()
			elif hit_obj and hit_obj.name == "RemoteHeadHitbox":
				var target_id = int(hit_obj.get_meta("peer_id"))
				_apply_remote_hit(target_id, 100)
			elif hit_obj and hit_obj.name == "RemoteBodyHitbox":
				var target_id = int(hit_obj.get_meta("peer_id"))
				_apply_remote_hit(target_id, 50)
			elif hit_obj and hit_obj.has_method("take_damage"):
				hit_obj.take_damage(1)

	spawn_bullet_tracer(start_pos, end_pos)
	if multiplayer.has_multiplayer_peer() and multiplayer.get_peers().size() > 0:
		rpc("sync_bullet_tracer", start_pos, end_pos)
	elif GameState.has_method("is_ws_open") and GameState.is_ws_open():
		GameState.send_ws_relay(0, {
			"kind": "tracer",
			"id": _get_local_sync_id(),
			"fx": start_pos.x, "fy": start_pos.y, "fz": start_pos.z,
			"tx": end_pos.x, "ty": end_pos.y, "tz": end_pos.z
		})

func spawn_bullet_tracer(from_pos: Vector3, to_pos: Vector3):
	var parent_node = get_parent()
	if not parent_node:
		return
	var dist = from_pos.distance_to(to_pos)
	if dist < 0.05:
		return
	var tracer = CSGBox3D.new()
	tracer.size = Vector3(0.05, 0.05, dist)
	var mat = StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 0.85, 0.2)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.75, 0.1)
	mat.emission_energy_multiplier = 3.0
	tracer.material = mat
	parent_node.add_child(tracer)
	tracer.global_position = (from_pos + to_pos) / 2.0
	tracer.look_at(to_pos, Vector3.UP)
	get_tree().create_timer(0.07).timeout.connect(func():
		if is_instance_valid(tracer):
			tracer.queue_free()
	)

func register_kill():
	GameState.my_kills += 1
	player_hp = MAX_HP
	update_health_ui()
	if sfx_yee and sfx_yee.stream:
		sfx_yee.play()
	show_kill_feed(GameState.player_name, "EnemyBot")
	update_score_and_check_end()

@rpc("any_peer", "unreliable")
func sync_player_transform(id: int, pos: Vector3, rot_y: float, moving: bool):
	if remote_players.has(id):
		remote_players[id].update_transform(pos, rot_y, moving)

@rpc("any_peer", "reliable")
func sync_player_visibility(id: int, is_vis: bool):
	if remote_players.has(id):
		remote_players[id].visible = is_vis

@rpc("any_peer", "unreliable")
func sync_bullet_tracer(from_pos: Vector3, to_pos: Vector3):
	spawn_bullet_tracer(from_pos, to_pos)

@rpc("any_peer", "reliable")
func receive_remote_damage(amount: int, attacker_pos: Vector3, attacker_id: int):
	if match_ended or is_dead:
		return
	var was_alive = not is_dead
	apply_player_damage(amount, attacker_pos)
	if was_alive and is_dead:
		rpc_id(attacker_id, "confirm_remote_kill", GameState.player_name)

@rpc("any_peer", "reliable")
func confirm_remote_kill(victim_name: String):
	GameState.my_kills += 1
	player_hp = MAX_HP
	update_health_ui()
	if sfx_yee and sfx_yee.stream:
		sfx_yee.play()
	show_kill_feed(GameState.player_name, victim_name)
	update_score_and_check_end()

func show_leaderboard():
	if not leaderboard_label: return
	var board = [
		{"name": GameState.player_name, "kills": GameState.my_kills},
		{"name": "Opponent", "kills": GameState.enemy_kills}
	]
	board.sort_custom(func(a, b): return a["kills"] > b["kills"])
	var txt = "LEADERBOARD\n--------------------\n"
	for i in range(board.size()):
		txt += "%d. %s  —  %d Kills\n" % [i + 1, board[i]["name"], board[i]["kills"]]
	leaderboard_label.text = txt

func trigger_end_fade_and_show(result_text: String, result_sound: AudioStreamPlayer):
	if match_ended: return
	match_ended = true
	is_dead = false
	is_firing_mobile = false
	set_settings_open(false)
	if respawn_countdown_label: respawn_countdown_label.visible = false
	if sfx_walk and sfx_walk.playing: sfx_walk.stop()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

	if not fade_overlay:
		if winner_label: winner_label.text = result_text
		show_leaderboard()
		if winner_panel: winner_panel.visible = true
		if result_sound and result_sound.stream: result_sound.play()
		return

	var tw = create_tween()
	tw.tween_property(fade_overlay, "color:a", 1.0, 0.5)
	tw.tween_property(fade_overlay, "color:a", 0.0, 0.5)
	tw.finished.connect(func():
		if winner_label: winner_label.text = result_text
		show_leaderboard()
		if winner_panel: winner_panel.visible = true
		if result_sound and result_sound.stream:
			result_sound.play()
	)

func end_match_by_time():
	if GameState.my_kills > GameState.enemy_kills:
		trigger_end_fade_and_show("TIME UP! WINNER: " + GameState.player_name + "!", sfx_win)
	elif GameState.enemy_kills > GameState.my_kills:
		trigger_end_fade_and_show("TIME UP! YOU LOST!", sfx_lose)
	else:
		trigger_end_fade_and_show("TIME UP! MATCH DRAW!", null)

func update_score_and_check_end():
	if score_label:
		score_label.text = "YOU: %d / %d  |  ENEMY: %d / %d" % [GameState.my_kills, GameState.kills_to_win, GameState.enemy_kills, GameState.kills_to_win]
	if GameState.my_kills >= GameState.kills_to_win:
		trigger_end_fade_and_show("WINNER: " + GameState.player_name + "!", sfx_win)
	elif GameState.enemy_kills >= GameState.kills_to_win:
		trigger_end_fade_and_show("YOU LOST!", sfx_lose)
