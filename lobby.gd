extends Node3D

@onready var char_stand = get_node_or_null("CharacterStand")
@onready var canvas = get_node_or_null("CanvasLayer")
@onready var net_status = get_node_or_null("CanvasLayer/NetStatus")
@onready var invite_btn = get_node_or_null("CanvasLayer/InviteBtn")
@onready var join_ip = get_node_or_null("CanvasLayer/JoinIP")
@onready var join_btn = get_node_or_null("CanvasLayer/JoinBtn")
@onready var map_btn = get_node_or_null("CanvasLayer/MapBtn")
@onready var start_btn = get_node_or_null("CanvasLayer/StartBtn")
@onready var map_popup = get_node_or_null("CanvasLayer/MapPopup")
@onready var wh_btn = get_node_or_null("CanvasLayer/MapPopup/WarehouseBtn")
@onready var ruin_btn = get_node_or_null("CanvasLayer/MapPopup/RuinBtn")
@onready var iceburz_btn = get_node_or_null("CanvasLayer/MapPopup/IceburzBtn")
@onready var close_map_btn = get_node_or_null("CanvasLayer/MapPopup/CloseMapBtn")

var time_acc: float = 0.0
var sfx_click: AudioStreamPlayer
var profile_btn: Button
var profile_panel: Panel
var settings_panel: Panel
var blur_overlay: ColorRect
var name_edit: LineEdit

var main_ducky: Node3D
var second_ducky: Node3D
var main_name_label: Label3D
var second_name_label: Label3D
var main_crown_label: Label3D
var second_crown_label: Label3D

var info_btn: Button
var refresh_code_btn: Button
var players_panel: Panel
var players_vbox: VBoxContainer

var server_status_label: Label
var server_state: String = "offline"
var dot_timer: float = 0.0
var dot_count: int = 1

var intro_overlay: Control
var intro_video: VideoStreamPlayer
var _intro_tween: Tween
var _intro_done: bool = false

var map_overlay: Control

var update_http: HTTPRequest
var apk_http: HTTPRequest
var update_card: Panel
var update_icon_btn: Button
var download_progress_bar: ProgressBar
var download_status_lbl: Label
var is_downloading_apk: bool = false
var _latest_apk_url: String = ""
const DOWNLOADED_APK_PATH: String = "user://tdm_game_update.apk"

func _safe_add_child(parent: Node, child: Node) -> bool:
	if not is_instance_valid(parent) or not is_instance_valid(child):
		return false
	parent.add_child(child)
	return true

func _bind_mobile_keyboard(field: LineEdit) -> void:
	if not is_instance_valid(field):
		return
	field.virtual_keyboard_enabled = true
	field.focus_mode = Control.FOCUS_ALL
	field.gui_input.connect(func(event: InputEvent):
		if not is_instance_valid(field):
			return
		if (event is InputEventMouseButton or event is InputEventScreenTouch) and event.pressed:
			field.grab_focus()
			DisplayServer.virtual_keyboard_show(field.text)
	)
	field.focus_exited.connect(func():
		DisplayServer.virtual_keyboard_hide()
	)

func _format_map_label(map_id: String) -> String:
	if map_id == "Warehouse":
		return "TDM: CONTAINER"
	return "TDM: " + map_id.to_upper()

func _is_lobby_leader() -> bool:
	if GameState.has_method("is_lobby_leader"):
		return GameState.is_lobby_leader()
	if multiplayer and multiplayer.has_multiplayer_peer():
		return multiplayer.is_server()
	return GameState.connected_players.size() <= 1 or GameState.is_lan_host

func _show_leader_only_message(msg: String = "Only leader can start") -> void:
	if is_instance_valid(net_status):
		net_status.text = msg
		net_status.add_theme_color_override("font_color", Color(1.0, 0.25, 0.25))

func _ready():
	if not is_instance_valid(canvas):
		canvas = find_child("CanvasLayer", true, false)
	if not is_instance_valid(char_stand):
		char_stand = find_child("CharacterStand", true, false)

	setup_click_sound()
	setup_3d_lobby_background()
	build_lobby_character()
	build_profile_and_settings_ui()
	build_info_button_and_panel()
	build_refresh_button()
	build_server_status_label()
	build_custom_map_selector()
	play_startup_video_then_music()

	if is_instance_valid(map_popup):
		map_popup.visible = false

	var green_main := Color(0.18, 0.80, 0.12)
	var green_border := Color(0.06, 0.34, 0.04)
	var blue_main := Color(0.08, 0.62, 0.96)
	var blue_border := Color(0.03, 0.25, 0.45)

	if is_instance_valid(start_btn):
		GameState.apply_glossy_button_style(start_btn, green_main, green_border, 16, 24)
	if is_instance_valid(invite_btn):
		GameState.apply_glossy_button_style(invite_btn, green_main, green_border, 14, 18)
	if is_instance_valid(join_btn):
		GameState.apply_glossy_button_style(join_btn, blue_main, blue_border, 14, 18)
	if is_instance_valid(map_btn):
		GameState.apply_glossy_button_style(map_btn, blue_main, blue_border, 14, 17)

	GameState.status_changed.connect(func(msg):
		if not is_instance_valid(net_status):
			return
		net_status.text = msg
		if msg.begins_with("TEAMCODE:"):
			net_status.add_theme_color_override("font_color", Color(1.0, 0.2, 0.2))
		else:
			net_status.remove_theme_color_override("font_color")

		var low = msg.to_lower()
		if "waking" in low or "connecting" in low:
			server_state = "waking"
		elif "ready" in low or "online" in low:
			server_state = "online"
		elif "offline" in low or "failed" in low:
			server_state = "offline"
		update_server_status_visual()
	)
	GameState.players_updated.connect(update_lobby_players_view)
	if GameState.has_signal("map_changed"):
		GameState.map_changed.connect(func(m_name: String):
			if is_instance_valid(map_btn):
				map_btn.text = _format_map_label(m_name)
		)

	if is_instance_valid(invite_btn):
		invite_btn.text = "TEAMCODE"
	if is_instance_valid(join_ip):
		join_ip.placeholder_text = "Enter TEAMCODE (e.g. 152021A)"
		_bind_mobile_keyboard(join_ip)
	if is_instance_valid(net_status):
		net_status.text = "Click TEAMCODE to create lobby"
	if is_instance_valid(map_btn):
		map_btn.text = _format_map_label(GameState.selected_map)

	if GameState.has_method("check_and_wake_server"):
		server_state = "waking"
		update_server_status_visual()
		GameState.check_and_wake_server()
	else:
		server_state = "offline"
		update_server_status_visual()

	if is_instance_valid(invite_btn):
		invite_btn.pressed.connect(func():
			play_click()
			var res = GameState.host_game()
			if is_instance_valid(net_status):
				net_status.text = res
				if res.begins_with("TEAMCODE:"):
					net_status.add_theme_color_override("font_color", Color(1.0, 0.2, 0.2))
				else:
					net_status.remove_theme_color_override("font_color")
		)
	if is_instance_valid(join_btn):
		join_btn.pressed.connect(func():
			play_click()
			DisplayServer.virtual_keyboard_hide()
			var code = join_ip.text.strip_edges() if is_instance_valid(join_ip) else ""
			var res = GameState.join_game_by_code(code)
			if is_instance_valid(net_status):
				net_status.text = res
		)
	if is_instance_valid(map_btn):
		map_btn.pressed.connect(func():
			play_click()
			if not _is_lobby_leader():
				_show_leader_only_message("Only leader can select map")
				return
			open_map_selector()
		)
	if is_instance_valid(start_btn):
		start_btn.pressed.connect(func():
			play_click()
			DisplayServer.virtual_keyboard_hide()
			if not _is_lobby_leader():
				_show_leader_only_message("Only leader can start")
				return
			_cancel_intro_and_stop_music()
			await get_tree().create_timer(0.08).timeout
			if not is_inside_tree():
				return
			GameState.start_lan_match()
		)

	update_lobby_players_view()
	setup_update_system()

func _cancel_intro_and_stop_music() -> void:
	_intro_done = true
	GameState.intro_played = true
	if _intro_tween and _intro_tween.is_valid():
		_intro_tween.kill()
		_intro_tween = null
	if is_instance_valid(intro_video):
		intro_video.stop()
	if is_instance_valid(intro_overlay):
		intro_overlay.queue_free()
	intro_overlay = null
	intro_video = null
	GameState.stop_lobby_music_safe()

func _start_lobby_music_crossfade(duration: float = 0.8) -> void:
	if MusicManager.has_method("fade_to_track"):
		MusicManager.fade_to_track("Lobby", duration)
	else:
		var target_vol: float = MusicManager.music_volume
		MusicManager.set_music_volume(0.0)
		MusicManager.play_for_map("Lobby")
		if target_vol > 0.0 and is_inside_tree():
			var tw := create_tween()
			tw.tween_method(func(v: float): MusicManager.set_music_volume(v), 0.0, target_vol, duration)

func play_startup_video_then_music() -> void:
	GameState.stop_lobby_music_safe()

	if GameState.intro_played:
		_intro_done = true
		_start_lobby_music_crossfade(0.8)
		return

	var vid_path: String = "res://assets/starting.ogv"
	if not ResourceLoader.exists(vid_path) or not is_instance_valid(canvas):
		GameState.intro_played = true
		_start_lobby_music_crossfade(0.8)
		return

	var stream = load(vid_path)
	if stream == null:
		GameState.intro_played = true
		_start_lobby_music_crossfade(0.8)
		return

	GameState.intro_played = true

	intro_overlay = Control.new()
	intro_overlay.name = "IntroVideoOverlay"
	intro_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	intro_overlay.z_index = 100
	if not _safe_add_child(canvas, intro_overlay):
		_start_lobby_music_crossfade(0.8)
		return

	var bg := ColorRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.color = Color(0, 0, 0, 1)
	_safe_add_child(intro_overlay, bg)

	intro_video = VideoStreamPlayer.new()
	intro_video.set_anchors_preset(Control.PRESET_FULL_RECT)
	intro_video.expand = true
	intro_video.volume_db = 0.0
	intro_video.stream = stream
	_safe_add_child(intro_overlay, intro_video)

	intro_video.finished.connect(_finish_intro_with_crossfade)
	intro_video.gui_input.connect(func(event: InputEvent):
		if (event is InputEventMouseButton or event is InputEventScreenTouch) and event.pressed:
			_finish_intro_with_crossfade()
	)
	intro_video.play()

func _finish_intro_with_crossfade() -> void:
	if _intro_done:
		return
	_intro_done = true
	GameState.intro_played = true

	_start_lobby_music_crossfade(1.2)

	if not is_inside_tree():
		return

	_intro_tween = create_tween()
	_intro_tween.set_parallel(true)
	if is_instance_valid(intro_overlay):
		_intro_tween.tween_property(intro_overlay, "modulate:a", 0.0, 1.0)
	if is_instance_valid(intro_video) and intro_video.is_playing():
		_intro_tween.tween_property(intro_video, "volume_db", -40.0, 0.9)

	_intro_tween.chain().tween_callback(func():
		if is_instance_valid(intro_overlay):
			intro_overlay.queue_free()
		intro_overlay = null
		intro_video = null
	)

func _exit_tree() -> void:
	if _intro_tween and _intro_tween.is_valid():
		_intro_tween.kill()
		_intro_tween = null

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

func sync_lobby_blur():
	if not is_instance_valid(blur_overlay):
		return
	var any_panel_open := false
	if is_instance_valid(settings_panel) and settings_panel.visible:
		any_panel_open = true
		settings_panel.move_to_front()
	if is_instance_valid(profile_panel) and profile_panel.visible:
		any_panel_open = true
		profile_panel.move_to_front()
	if is_instance_valid(players_panel) and players_panel.visible:
		any_panel_open = true
		players_panel.move_to_front()
	if is_instance_valid(update_card) and update_card.visible:
		any_panel_open = true
		blur_overlay.move_to_front()
		update_card.move_to_front()
	blur_overlay.visible = any_panel_open

func build_custom_map_selector():
	if not is_instance_valid(canvas):
		return

	map_overlay = Control.new()
	map_overlay.name = "CustomMapOverlay"
	map_overlay.visible = false
	map_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	map_overlay.z_index = 40
	if not _safe_add_child(canvas, map_overlay):
		return

	var dim_bg = ColorRect.new()
	dim_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim_bg.color = Color(0, 0, 0, 0.72)
	dim_bg.mouse_filter = Control.MOUSE_FILTER_STOP
	dim_bg.gui_input.connect(func(event: InputEvent):
		if (event is InputEventMouseButton or event is InputEventScreenTouch) and event.pressed:
			close_map_selector()
	)
	_safe_add_child(map_overlay, dim_bg)

	var center_vbox = VBoxContainer.new()
	center_vbox.set_anchors_preset(Control.PRESET_CENTER)
	center_vbox.offset_left = -460
	center_vbox.offset_right = 460
	center_vbox.offset_top = -180
	center_vbox.offset_bottom = 180
	center_vbox.add_theme_constant_override("separation", 32)
	center_vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	_safe_add_child(map_overlay, center_vbox)

	var cards_hbox = HBoxContainer.new()
	cards_hbox.add_theme_constant_override("separation", 24)
	cards_hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	_safe_add_child(center_vbox, cards_hbox)

	var maps_data = [
		{"label": "CONTAINER", "game_map": "Warehouse", "img": "res://assets/container.png"},
		{"label": "ICEBURZ",   "game_map": "Iceburz",   "img": "res://assets/iceburz.png"},
		{"label": "RUIN",      "game_map": "Ruin",      "img": "res://assets/ruin.png"},
		{"label": "JUNGLE",    "game_map": "Jungle",    "img": "res://assets/jungle.png"}
	]

	for m in maps_data:
		var card_btn = _create_map_card(m["label"], m["game_map"], m["img"])
		_safe_add_child(cards_hbox, card_btn)

	var close_btn = Button.new()
	close_btn.text = "CLOSE"
	close_btn.custom_minimum_size = Vector2(220, 62)
	close_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	GameState.apply_glossy_button_style(close_btn, Color(0.95, 0.12, 0.25), Color(0.45, 0.04, 0.10), 14, 28)
	close_btn.pressed.connect(func():
		play_click()
		close_map_selector()
	)
	_safe_add_child(center_vbox, close_btn)

func _create_map_card(label_text: String, map_id: String, img_path: String) -> Control:
	var holder = VBoxContainer.new()
	holder.custom_minimum_size = Vector2(200, 240)
	holder.alignment = BoxContainer.ALIGNMENT_CENTER

	var wrapper = Button.new()
	wrapper.flat = true
	wrapper.custom_minimum_size = Vector2(200, 240)
	wrapper.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	wrapper.pressed.connect(func():
		play_click()
		if not _is_lobby_leader():
			close_map_selector()
			_show_leader_only_message("Only leader can select map")
			return
		if GameState.has_method("set_selected_map"):
			GameState.set_selected_map(map_id)
		else:
			GameState.selected_map = map_id
		if is_instance_valid(map_btn):
			map_btn.text = _format_map_label(map_id)
		close_map_selector()
	)

	var card_img_panel = Panel.new()
	card_img_panel.size = Vector2(200, 190)
	card_img_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var p_style = StyleBoxFlat.new()
	p_style.bg_color = Color(0.15, 0.18, 0.22)
	p_style.corner_radius_top_left = 16
	p_style.corner_radius_top_right = 16
	p_style.corner_radius_bottom_left = 16
	p_style.corner_radius_bottom_right = 16
	card_img_panel.add_theme_stylebox_override("panel", p_style)
	_safe_add_child(wrapper, card_img_panel)

	var tex_rect = TextureRect.new()
	tex_rect.size = Vector2(200, 190)
	tex_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tex_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	tex_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var tex_path: String = img_path
	if not ResourceLoader.exists(tex_path):
		var fname: String = img_path.get_file()
		var base: String = fname.get_basename()
		var candidates: Array[String] = [
			"res://assets/maps/" + fname,
			"res://assets/" + base + ".jpg",
			"res://assets/maps/" + base + ".jpg"
		]
		for c in candidates:
			if ResourceLoader.exists(c):
				tex_path = c
				break
	if ResourceLoader.exists(tex_path):
		tex_rect.texture = load(tex_path)
	_safe_add_child(card_img_panel, tex_rect)

	var badge = Panel.new()
	badge.position = Vector2(25, 196)
	badge.size = Vector2(150, 38)
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var b_style = StyleBoxFlat.new()
	b_style.bg_color = Color(0.12, 0.72, 0.28)
	b_style.border_color = Color(0.05, 0.32, 0.08)
	b_style.border_width_bottom = 3
	b_style.corner_radius_top_left = 8
	b_style.corner_radius_top_right = 8
	b_style.corner_radius_bottom_left = 8
	b_style.corner_radius_bottom_right = 8
	badge.add_theme_stylebox_override("panel", b_style)
	_safe_add_child(wrapper, badge)

	var lbl = Label.new()
	lbl.text = label_text
	lbl.size = Vector2(150, 38)
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.add_theme_font_size_override("font_size", 20)
	lbl.add_theme_color_override("font_color", Color(1, 1, 1))
	lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	lbl.add_theme_constant_override("outline_size", 3)
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_safe_add_child(badge, lbl)

	_safe_add_child(holder, wrapper)
	return holder

func open_map_selector():
	if is_instance_valid(map_overlay):
		map_overlay.visible = true
		map_overlay.move_to_front()

func close_map_selector():
	if is_instance_valid(map_overlay):
		map_overlay.visible = false

func setup_update_system():
	if not is_instance_valid(canvas):
		return

	update_icon_btn = Button.new()
	update_icon_btn.name = "UpdateIconBtn"
	update_icon_btn.text = "UPDATE"
	update_icon_btn.visible = false
	update_icon_btn.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	update_icon_btn.offset_left = -150
	update_icon_btn.offset_right = -20
	update_icon_btn.offset_top = 74
	update_icon_btn.offset_bottom = 114
	update_icon_btn.z_index = 20
	GameState.apply_glossy_button_style(update_icon_btn, Color(0.18, 0.80, 0.12), Color(0.06, 0.34, 0.04), 10, 16)
	update_icon_btn.pressed.connect(func():
		play_click()
		open_update_popup()
	)
	_safe_add_child(canvas, update_icon_btn)

	update_card = Panel.new()
	update_card.name = "UpdateCardPopup"
	update_card.visible = false
	update_card.set_anchors_preset(Control.PRESET_CENTER)
	update_card.offset_left = -220
	update_card.offset_right = 220
	update_card.offset_top = -150
	update_card.offset_bottom = 150
	update_card.z_index = 50
	GameState.apply_settings_panel_style(update_card)
	_safe_add_child(canvas, update_card)

	var title_lbl = Label.new()
	title_lbl.name = "TitleLabel"
	title_lbl.text = "New Update"
	title_lbl.position = Vector2(20, 18)
	title_lbl.size = Vector2(400, 36)
	title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_lbl.add_theme_font_size_override("font_size", 26)
	_safe_add_child(update_card, title_lbl)

	var info_lbl = Label.new()
	info_lbl.name = "InfoLabel"
	info_lbl.text = ""
	info_lbl.position = Vector2(24, 62)
	info_lbl.size = Vector2(392, 105)
	info_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	info_lbl.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	info_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info_lbl.add_theme_font_size_override("font_size", 18)
	_safe_add_child(update_card, info_lbl)

	download_progress_bar = ProgressBar.new()
	download_progress_bar.min_value = 0
	download_progress_bar.max_value = 100
	download_progress_bar.value = 0
	download_progress_bar.visible = false
	download_progress_bar.position = Vector2(36, 174)
	download_progress_bar.size = Vector2(368, 22)
	_safe_add_child(update_card, download_progress_bar)

	download_status_lbl = Label.new()
	download_status_lbl.visible = false
	download_status_lbl.position = Vector2(36, 198)
	download_status_lbl.size = Vector2(368, 22)
	download_status_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	download_status_lbl.add_theme_font_size_override("font_size", 15)
	_safe_add_child(update_card, download_status_lbl)

	var later_btn = Button.new()
	later_btn.text = "Later"
	later_btn.position = Vector2(36, 232)
	later_btn.size = Vector2(170, 48)
	GameState.apply_glossy_button_style(later_btn, Color(0.32, 0.36, 0.42), Color(0.14, 0.16, 0.20), 12, 18)
	later_btn.pressed.connect(func():
		play_click()
		close_update_popup(true)
	)
	_safe_add_child(update_card, later_btn)

	var download_btn = Button.new()
	download_btn.text = "Download Now"
	download_btn.position = Vector2(234, 232)
	download_btn.size = Vector2(170, 48)
	GameState.apply_glossy_button_style(download_btn, Color(0.18, 0.80, 0.12), Color(0.06, 0.34, 0.04), 12, 18)
	download_btn.pressed.connect(func():
		play_click()
		_start_in_app_apk_download()
	)
	_safe_add_child(update_card, download_btn)

	update_http = HTTPRequest.new()
	if _safe_add_child(self, update_http):
		update_http.request_completed.connect(_on_update_check_completed)
		update_http.request(GameState.UPDATE_MANIFEST_URL)

func open_update_popup():
	if not is_instance_valid(update_card):
		return
	update_card.visible = true
	sync_lobby_blur()

func close_update_popup(show_icon_after: bool):
	if is_instance_valid(update_card):
		update_card.visible = false
	sync_lobby_blur()
	if is_instance_valid(update_icon_btn) and show_icon_after:
		update_icon_btn.visible = true
		update_icon_btn.move_to_front()

func _on_update_check_completed(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray):
	if not is_instance_valid(update_card):
		return
	if result != HTTPRequest.RESULT_SUCCESS or response_code < 200 or response_code >= 300:
		return
	var json := JSON.new()
	if json.parse(body.get_string_from_utf8()) != OK:
		return
	if typeof(json.data) != TYPE_DICTIONARY:
		return

	var data: Dictionary = json.data
	if not data.has("version_code") or not data.has("apk_url"):
		return

	var remote_code: int = int(data.get("version_code", 0))
	var remote_name: String = str(data.get("version_name", "")).strip_edges()
	var info_text: String = str(data.get("info", "")).strip_edges()
	var apk_url: String = str(data.get("apk_url", "")).strip_edges()

	if remote_code > GameState.APP_VERSION_CODE and apk_url.begins_with("https://"):
		_latest_apk_url = apk_url
		var title_lbl := update_card.get_node_or_null("TitleLabel") as Label
		var info_lbl := update_card.get_node_or_null("InfoLabel") as Label
		if is_instance_valid(title_lbl):
			title_lbl.text = "New Update" + (" (" + remote_name + ")" if remote_name != "" else "")
		if is_instance_valid(info_lbl):
			info_lbl.text = info_text if info_text != "" else "A new release is available."
		open_update_popup()

func _start_in_app_apk_download():
	if _latest_apk_url == "" or is_downloading_apk:
		return
	is_downloading_apk = true
	if is_instance_valid(download_progress_bar):
		download_progress_bar.visible = true
		download_progress_bar.value = 0
	if is_instance_valid(download_status_lbl):
		download_status_lbl.visible = true
		download_status_lbl.text = "Downloading update... 0%"

	if not is_instance_valid(apk_http):
		apk_http = HTTPRequest.new()
		if _safe_add_child(self, apk_http):
			apk_http.request_completed.connect(_on_apk_download_completed)

	apk_http.download_file = DOWNLOADED_APK_PATH
	var err := apk_http.request(_latest_apk_url)
	if err != OK:
		is_downloading_apk = false
		if is_instance_valid(download_status_lbl):
			download_status_lbl.text = "Download failed to start."

func _process_apk_download_ui():
	if not is_downloading_apk or not is_instance_valid(apk_http):
		return
	var total: int = apk_http.get_body_size()
	var current: int = apk_http.get_downloaded_bytes()
	if total > 0 and is_instance_valid(download_progress_bar):
		var pct: float = clampf((float(current) / float(total)) * 100.0, 0.0, 100.0)
		download_progress_bar.value = pct
		if is_instance_valid(download_status_lbl):
			download_status_lbl.text = "Downloading... %d%% (%.1f / %.1f MB)" % [
				int(pct),
				float(current) / 1048576.0,
				float(total) / 1048576.0
			]
	elif is_instance_valid(download_status_lbl):
		download_status_lbl.text = "Downloading... %.1f MB" % (float(current) / 1048576.0)

func _on_apk_download_completed(result: int, response_code: int, _headers: PackedStringArray, _body: PackedByteArray):
	is_downloading_apk = false
	if result != HTTPRequest.RESULT_SUCCESS or response_code < 200 or response_code >= 300:
		if is_instance_valid(download_status_lbl):
			download_status_lbl.text = "Download failed (Code %d)" % response_code
		return

	if is_instance_valid(download_progress_bar):
		download_progress_bar.value = 100
	if is_instance_valid(download_status_lbl):
		download_status_lbl.text = "Download complete! Opening installer..."

	var abs_path := ProjectSettings.globalize_path(DOWNLOADED_APK_PATH)
	if OS.has_feature("android"):
		OS.shell_open("file://" + abs_path)

func build_server_status_label():
	if not is_instance_valid(canvas):
		return

	server_status_label = Label.new()
	server_status_label.text = "OFFLINE"
	server_status_label.add_theme_font_size_override("font_size", 18)
	server_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	server_status_label.size = Vector2(220, 28)

	if is_instance_valid(map_btn):
		server_status_label.position = Vector2(
			map_btn.position.x + (map_btn.size.x - server_status_label.size.x) * 0.5,
			map_btn.position.y - 30
		)
	else:
		server_status_label.position = Vector2(40, 500)

	server_status_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	server_status_label.add_theme_constant_override("outline_size", 4)
	_safe_add_child(canvas, server_status_label)
	update_server_status_visual()

func update_server_status_visual():
	if not is_instance_valid(server_status_label):
		return
	match server_state:
		"offline":
			server_status_label.text = "OFFLINE"
			server_status_label.add_theme_color_override("font_color", Color(1.0, 0.2, 0.2))
		"online":
			server_status_label.text = "ONLINE"
			server_status_label.add_theme_color_override("font_color", Color(0.2, 1.0, 0.35))
		"waking":
			var dots = ""
			for i in range(dot_count):
				dots += " ."
			server_status_label.text = "ONLINE" + dots
			server_status_label.add_theme_color_override("font_color", Color(1.0, 0.85, 0.2))

func build_refresh_button():
	if not is_instance_valid(canvas):
		return

	refresh_code_btn = Button.new()
	refresh_code_btn.text = "REFRESH"
	refresh_code_btn.size = Vector2(40, 40)
	GameState.apply_glossy_button_style(refresh_code_btn, Color(0.18, 0.22, 0.28, 0.9), Color(0.08, 0.10, 0.14), 20, 22)

	if is_instance_valid(invite_btn):
		refresh_code_btn.position = Vector2(
			invite_btn.position.x + invite_btn.size.x + 8,
			invite_btn.position.y + (invite_btn.size.y - refresh_code_btn.size.y) * 0.5
		)
	else:
		refresh_code_btn.position = Vector2(240, 20)

	refresh_code_btn.pressed.connect(func():
		play_click()
		var restored = GameState.restore_previous_team_code()
		if restored != "":
			if is_instance_valid(net_status):
				net_status.text = restored
				net_status.add_theme_color_override("font_color", Color(1.0, 0.2, 0.2))
		else:
			GameState.stop_discovery()
			if is_instance_valid(join_ip):
				join_ip.text = ""
				join_ip.placeholder_text = "Enter TEAMCODE (e.g. 152021A)"
			if is_instance_valid(net_status):
				net_status.text = "Enter TEAMCODE to join"
				net_status.remove_theme_color_override("font_color")
	)
	_safe_add_child(canvas, refresh_code_btn)

func setup_click_sound():
	sfx_click = AudioStreamPlayer.new()
	var path = "res://assets/sounds/clicksoundeffect.mp3"
	if not ResourceLoader.exists(path):
		path = "res://assets/sounds/click.mp3"
	if ResourceLoader.exists(path):
		sfx_click.stream = load(path)
	_safe_add_child(self, sfx_click)

func play_click():
	if is_instance_valid(sfx_click) and sfx_click.stream:
		sfx_click.play()

func setup_3d_lobby_background():
	var bg_path = "res://assets/lobby_bg.jpg"
	if not ResourceLoader.exists(bg_path):
		return

	var tex = load(bg_path)
	if tex == null:
		return

	var bg_sprite = Sprite3D.new()
	bg_sprite.name = "LobbyBG3D"
	bg_sprite.texture = tex
	bg_sprite.shaded = false
	bg_sprite.pixel_size = 0.01

	var cam = get_node_or_null("Camera3D")
	var dist = 9.2
	bg_sprite.position = Vector3(0, 1.8, -5.0)

	if is_instance_valid(cam):
		dist = abs(cam.global_position.z - bg_sprite.position.z)
		var visible_height = 2.0 * dist * tan(deg_to_rad(cam.fov) * 0.5)
		var vp_size = get_viewport().get_visible_rect().size
		var aspect = vp_size.x / max(vp_size.y, 1.0)
		var visible_width = visible_height * aspect

		var tex_size: Vector2 = tex.get_size()
		var scale_x = visible_width / max(tex_size.x * bg_sprite.pixel_size, 0.0001)
		var scale_y = visible_height / max(tex_size.y * bg_sprite.pixel_size, 0.0001)
		var final_scale = max(scale_x, scale_y) * 1.08
		bg_sprite.scale = Vector3(final_scale, final_scale, 1.0)

	_safe_add_child(self, bg_sprite)

func build_info_button_and_panel():
	if not is_instance_valid(canvas):
		return

	info_btn = Button.new()
	info_btn.text = "i"
	info_btn.visible = false
	info_btn.position = Vector2(950, 20)
	info_btn.size = Vector2(46, 44)
	GameState.apply_glossy_button_style(info_btn, Color(0.12, 0.58, 0.95), Color(0.05, 0.25, 0.45), 22, 24)
	info_btn.pressed.connect(func():
		play_click()
		if is_instance_valid(players_panel):
			players_panel.visible = not players_panel.visible
		if is_instance_valid(profile_panel):
			profile_panel.visible = false
		if is_instance_valid(settings_panel):
			settings_panel.visible = false
		sync_lobby_blur()
	)
	_safe_add_child(canvas, info_btn)

	players_panel = Panel.new()
	players_panel.visible = false
	players_panel.position = Vector2(420, 160)
	players_panel.size = Vector2(440, 300)
	GameState.apply_settings_panel_style(players_panel)
	_safe_add_child(canvas, players_panel)

	var title = Label.new()
	title.text = "PLAYERS IN LOBBY"
	title.position = Vector2(20, 16)
	title.size = Vector2(400, 30)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 22)
	_safe_add_child(players_panel, title)

	players_vbox = VBoxContainer.new()
	players_vbox.position = Vector2(24, 60)
	players_vbox.size = Vector2(392, 175)
	_safe_add_child(players_panel, players_vbox)

	var close_btn = Button.new()
	close_btn.text = "CLOSE"
	close_btn.position = Vector2(140, 246)
	close_btn.size = Vector2(160, 38)
	GameState.apply_glossy_button_style(close_btn, Color(0.95, 0.12, 0.25), Color(0.45, 0.04, 0.10), 10, 18)
	close_btn.pressed.connect(func():
		play_click()
		if is_instance_valid(players_panel):
			players_panel.visible = false
		sync_lobby_blur()
	)
	_safe_add_child(players_panel, close_btn)

func update_lobby_players_view():
	var has_peer := multiplayer and multiplayer.has_multiplayer_peer()
	var my_id: int = multiplayer.get_unique_id() if has_peer else GameState.my_online_id
	var is_leader := _is_lobby_leader()
	var other_entries: Array = []

	for id in GameState.connected_players.keys():
		if has_peer and id == my_id:
			continue
		if (not has_peer) and my_online_id_match(id, my_id):
			continue
		if is_leader and id == 1:
			continue
		other_entries.append({"id": id, "name": str(GameState.connected_players[id])})

	var total := 1 + other_entries.size()
	var other_name: String = other_entries[0]["name"] if other_entries.size() > 0 else ""
	var other_id: int = int(other_entries[0]["id"]) if other_entries.size() > 0 else 0
	var other_is_leader := (not is_leader) and (other_id == 1 or other_entries.size() > 0)

	if is_instance_valid(players_vbox):
		for c in players_vbox.get_children():
			c.queue_free()

		var my_row = HBoxContainer.new()
		var my_lbl = Label.new()
		my_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		my_lbl.text = ("LEADER: " if is_leader else "") + GameState.player_name + " (You)"
		my_lbl.add_theme_font_size_override("font_size", 18)
		_safe_add_child(my_row, my_lbl)
		_safe_add_child(players_vbox, my_row)

		for entry in other_entries:
			var eid: int = int(entry["id"])
			var ename: String = str(entry["name"])
			var row = HBoxContainer.new()
			var lbl = Label.new()
			lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			lbl.text = ("LEADER: " if eid == 1 else "") + ename
			lbl.add_theme_font_size_override("font_size", 18)
			_safe_add_child(row, lbl)

			if is_leader and eid != 1:
				var kick_btn = Button.new()
				kick_btn.text = "KICK"
				kick_btn.add_theme_color_override("font_color", Color(1.0, 0.25, 0.25))
				kick_btn.pressed.connect(func():
					play_click()
					GameState.kick_player(eid)
				)
				_safe_add_child(row, kick_btn)

			_safe_add_child(players_vbox, row)

	var show_names := total >= 2

	if is_instance_valid(main_name_label):
		main_name_label.visible = show_names
		main_name_label.text = ("LEADER - " if is_leader else "") + GameState.player_name
		main_name_label.modulate = Color(1.0, 0.2, 0.2) if is_leader else Color(1.0, 1.0, 1.0)

	if is_instance_valid(main_crown_label):
		main_crown_label.visible = show_names and is_leader

	if is_instance_valid(second_ducky):
		second_ducky.visible = show_names
	if is_instance_valid(second_name_label):
		second_name_label.visible = show_names
		second_name_label.text = ("LEADER - " if other_is_leader else "") + other_name
		second_name_label.modulate = Color(1.0, 0.2, 0.2) if other_is_leader else Color(1.0, 1.0, 1.0)

	if is_instance_valid(second_crown_label):
		second_crown_label.visible = show_names and other_is_leader

	if is_instance_valid(map_btn):
		map_btn.disabled = not is_leader
		map_btn.modulate = Color(1, 1, 1, 1.0) if is_leader else Color(0.65, 0.65, 0.65, 0.8)

	if is_instance_valid(start_btn):
		start_btn.text = "START" if is_leader else "ONLY LEADER"
		start_btn.modulate = Color(1, 1, 1, 1.0) if is_leader else Color(0.75, 0.75, 0.75, 0.85)

	if is_instance_valid(info_btn):
		var was_hidden = not info_btn.visible
		info_btn.visible = is_leader and show_names
		if info_btn.visible and was_hidden:
			blink_info_once()

func my_online_id_match(entry_id: int, local_online_id: int) -> bool:
	if local_online_id > 0 and entry_id == local_online_id:
		return true
	if local_online_id <= 0 and _is_lobby_leader() and entry_id == 1:
		return true
	return false

func blink_info_once():
	if not is_instance_valid(info_btn) or not is_inside_tree():
		return
	var tw = create_tween()
	tw.tween_property(info_btn, "modulate:a", 0.2, 0.25)
	tw.tween_property(info_btn, "modulate:a", 1.0, 0.25)

func build_profile_and_settings_ui():
	if not is_instance_valid(canvas):
		return

	blur_overlay = create_blur_overlay()
	_safe_add_child(canvas, blur_overlay)

	profile_btn = Button.new()
	profile_btn.text = GameState.player_name
	profile_btn.position = Vector2(1010, 20)
	profile_btn.size = Vector2(240, 44)
	GameState.apply_glossy_button_style(profile_btn, Color(0.14, 0.52, 0.90), Color(0.05, 0.22, 0.42), 12, 18)
	profile_btn.pressed.connect(func():
		play_click()
		if is_instance_valid(profile_panel):
			profile_panel.visible = not profile_panel.visible
		if is_instance_valid(settings_panel):
			settings_panel.visible = false
		if is_instance_valid(players_panel):
			players_panel.visible = false
		sync_lobby_blur()
	)
	_safe_add_child(canvas, profile_btn)

	profile_panel = Panel.new()
	profile_panel.visible = false
	profile_panel.position = Vector2(440, 180)
	profile_panel.size = Vector2(400, 280)
	GameState.apply_settings_panel_style(profile_panel)
	_safe_add_child(canvas, profile_panel)

	var p_title = Label.new()
	p_title.text = "PLAYER PROFILE"
	p_title.position = Vector2(20, 20)
	p_title.size = Vector2(360, 30)
	p_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_safe_add_child(profile_panel, p_title)

	name_edit = LineEdit.new()
	name_edit.text = GameState.player_name
	name_edit.placeholder_text = "Enter your name..."
	name_edit.position = Vector2(40, 65)
	name_edit.size = Vector2(320, 42)
	_bind_mobile_keyboard(name_edit)
	_safe_add_child(profile_panel, name_edit)

	var save_name_btn = Button.new()
	save_name_btn.text = "SAVE NAME"
	save_name_btn.position = Vector2(40, 120)
	save_name_btn.size = Vector2(320, 42)
	GameState.apply_glossy_button_style(save_name_btn, Color(0.18, 0.80, 0.12), Color(0.06, 0.34, 0.04), 12, 18)
	save_name_btn.pressed.connect(func():
		play_click()
		DisplayServer.virtual_keyboard_hide()
		var clean = name_edit.text.strip_edges() if is_instance_valid(name_edit) else ""
		if clean != "":
			GameState.player_name = clean
			GameState.save_settings()
			if is_instance_valid(profile_btn):
				profile_btn.text = GameState.player_name
			update_lobby_players_view()
	)
	_safe_add_child(profile_panel, save_name_btn)

	var open_set_btn = Button.new()
	open_set_btn.text = "OPEN SETTINGS"
	open_set_btn.position = Vector2(40, 175)
	open_set_btn.size = Vector2(320, 42)
	GameState.apply_glossy_button_style(open_set_btn, Color(0.08, 0.62, 0.96), Color(0.03, 0.25, 0.45), 12, 18)
	open_set_btn.pressed.connect(func():
		play_click()
		DisplayServer.virtual_keyboard_hide()
		if is_instance_valid(profile_panel):
			profile_panel.visible = false
		if is_instance_valid(settings_panel):
			settings_panel.visible = true
		sync_lobby_blur()
	)
	_safe_add_child(profile_panel, open_set_btn)

	var close_p_btn = Button.new()
	close_p_btn.text = "CLOSE"
	close_p_btn.position = Vector2(120, 228)
	close_p_btn.size = Vector2(160, 36)
	GameState.apply_glossy_button_style(close_p_btn, Color(0.95, 0.12, 0.25), Color(0.45, 0.04, 0.10), 10, 16)
	close_p_btn.pressed.connect(func():
		play_click()
		DisplayServer.virtual_keyboard_hide()
		if is_instance_valid(profile_panel):
			profile_panel.visible = false
		sync_lobby_blur()
	)
	_safe_add_child(profile_panel, close_p_btn)

	settings_panel = Panel.new()
	settings_panel.visible = false
	settings_panel.position = Vector2(440, 150)
	settings_panel.size = Vector2(400, 355)
	GameState.apply_settings_panel_style(settings_panel)
	_safe_add_child(canvas, settings_panel)

	var gfx_names = ["LOW", "MEDIUM", "HIGH"]
	var gfx_btn = Button.new()
	gfx_btn.text = "GRAPHICS: " + gfx_names[GameState.graphics_quality]
	gfx_btn.position = Vector2(40, 24)
	gfx_btn.size = Vector2(320, 42)
	GameState.apply_glossy_button_style(gfx_btn, Color(0.08, 0.62, 0.96), Color(0.03, 0.25, 0.45), 12, 18)
	gfx_btn.pressed.connect(func():
		play_click()
		GameState.graphics_quality = (GameState.graphics_quality + 1) % 3
		gfx_btn.text = "GRAPHICS: " + gfx_names[GameState.graphics_quality]
		GameState.save_settings()
	)
	_safe_add_child(settings_panel, gfx_btn)

	var vol_lbl = Label.new()
	vol_lbl.position = Vector2(40, 78)
	vol_lbl.text = "INGAME SOUND: %d%%" % int(GameState.master_volume * 100)
	_safe_add_child(settings_panel, vol_lbl)

	var vol_slider = HSlider.new()
	vol_slider.min_value = 0.0
	vol_slider.max_value = 1.0
	vol_slider.step = 0.05
	vol_slider.value = GameState.master_volume
	vol_slider.position = Vector2(40, 104)
	vol_slider.size = Vector2(320, 24)
	vol_slider.value_changed.connect(func(v):
		GameState.master_volume = v
		GameState.save_settings()
		vol_lbl.text = "INGAME SOUND: %d%%" % int(v * 100)
	)
	_safe_add_child(settings_panel, vol_slider)

	var mus_lbl = Label.new()
	mus_lbl.position = Vector2(40, 142)
	mus_lbl.text = "MUSIC VOLUME: %d%%" % int(MusicManager.music_volume * 100)
	_safe_add_child(settings_panel, mus_lbl)

	var mus_slider = HSlider.new()
	mus_slider.min_value = 0.0
	mus_slider.max_value = 1.0
	mus_slider.step = 0.05
	mus_slider.value = MusicManager.music_volume
	mus_slider.position = Vector2(40, 168)
	mus_slider.size = Vector2(320, 24)
	mus_slider.value_changed.connect(func(v):
		MusicManager.set_music_volume(v)
		mus_lbl.text = "MUSIC VOLUME: %d%%" % int(v * 100)
	)
	_safe_add_child(settings_panel, mus_slider)

	var close_s_btn = Button.new()
	close_s_btn.text = "CLOSE SETTINGS"
	close_s_btn.position = Vector2(100, 275)
	close_s_btn.size = Vector2(200, 42)
	GameState.apply_glossy_button_style(close_s_btn, Color(0.95, 0.12, 0.25), Color(0.45, 0.04, 0.10), 12, 18)
	close_s_btn.pressed.connect(func():
		play_click()
		if is_instance_valid(settings_panel):
			settings_panel.visible = false
		sync_lobby_blur()
	)
	_safe_add_child(settings_panel, close_s_btn)

func _process(delta):
	time_acc += delta
	if is_instance_valid(main_ducky):
		main_ducky.position.y = 0.4 + sin(time_acc * 2.2) * 0.05
		main_ducky.rotation.y = sin(time_acc * 0.8) * 0.35
	if is_instance_valid(second_ducky) and second_ducky.visible:
		second_ducky.position.y = 0.4 + sin(time_acc * 2.5 + 1.5) * 0.05
		second_ducky.rotation.y = sin(time_acc * 0.9 + 1.0) * 0.35

	if server_state == "waking":
		dot_timer += delta
		if dot_timer >= 0.45:
			dot_timer = 0.0
			dot_count = (dot_count % 4) + 1
			update_server_status_visual()

	if is_downloading_apk:
		_process_apk_download_ui()

func build_lobby_character():
	if not is_instance_valid(char_stand):
		char_stand = find_child("CharacterStand", true, false)
	if not is_instance_valid(char_stand):
		return

	var char_path = "res://assets/thief/scene.gltf"
	if ResourceLoader.exists(char_path):
		var loaded_scene := load(char_path)
		if loaded_scene == null:
			return

		main_ducky = loaded_scene.instantiate()
		main_ducky.name = "DuckyModel"
		main_ducky.scale = Vector3(0.5, 0.5, 0.5)
		main_ducky.position = Vector3(-0.95, 0.4, 1.0)
		main_ducky.rotation.y = 0.0
		_safe_add_child(char_stand, main_ducky)

		main_name_label = make_name_label(Vector3(-0.95, 0.05, 1.0))
		main_name_label.visible = false
		_safe_add_child(char_stand, main_name_label)

		main_crown_label = make_crown_label(Vector3(-0.95 - 0.52, 0.05, 1.0))
		main_crown_label.visible = false
		_safe_add_child(char_stand, main_crown_label)

		second_ducky = loaded_scene.instantiate()
		second_ducky.name = "SecondDuckyModel"
		second_ducky.scale = Vector3(0.5, 0.5, 0.5)
		second_ducky.position = Vector3(0.95, 0.4, 1.0)
		second_ducky.rotation.y = 0.0
		second_ducky.visible = false
		_safe_add_child(char_stand, second_ducky)

		second_name_label = make_name_label(Vector3(0.95, 0.05, 1.0))
		second_name_label.visible = false
		_safe_add_child(char_stand, second_name_label)

		second_crown_label = make_crown_label(Vector3(0.95 - 0.52, 0.05, 1.0))
		second_crown_label.visible = false
		_safe_add_child(char_stand, second_crown_label)

func make_name_label(pos: Vector3) -> Label3D:
	var lbl = Label3D.new()
	lbl.position = pos + Vector3(0, 0, 0.35)
	lbl.font_size = 40
	lbl.outline_size = 5
	lbl.outline_modulate = Color(0, 0, 0, 0.85)
	lbl.modulate = Color(1.0, 1.0, 1.0)
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.no_depth_test = true
	lbl.render_priority = 11
	lbl.pixel_size = 0.005

	var bg = MeshInstance3D.new()
	var quad = QuadMesh.new()
	quad.size = Vector2(1.30, 0.30)
	var mat = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(0.0, 0.0, 0.0, 0.4)
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.no_depth_test = true
	mat.render_priority = 10
	quad.material = mat
	bg.mesh = quad
	bg.position = Vector3(0, 0, -0.02)
	_safe_add_child(lbl, bg)

	return lbl

func make_crown_label(pos: Vector3) -> Label3D:
	var crown = Label3D.new()
	crown.text = "LEADER"
	crown.position = pos + Vector3(0, 0, 0.36)
	crown.font_size = 28
	crown.outline_size = 4
	crown.outline_modulate = Color(0, 0, 0, 0.85)
	crown.modulate = Color(1.0, 0.85, 0.2)
	crown.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	crown.no_depth_test = true
	crown.render_priority = 12
	crown.pixel_size = 0.005
	return crown
