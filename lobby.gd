extends Node3D

@onready var char_stand = $CharacterStand
@onready var canvas = $CanvasLayer
@onready var net_status = $CanvasLayer/NetStatus
@onready var invite_btn = $CanvasLayer/InviteBtn
@onready var join_ip = $CanvasLayer/JoinIP
@onready var join_btn = $CanvasLayer/JoinBtn
@onready var map_btn = $CanvasLayer/MapBtn
@onready var start_btn = $CanvasLayer/StartBtn
@onready var map_popup = $CanvasLayer/MapPopup
@onready var wh_btn = $CanvasLayer/MapPopup/WarehouseBtn
@onready var ruin_btn = $CanvasLayer/MapPopup/RuinBtn
@onready var iceburz_btn = $CanvasLayer/MapPopup/IceburzBtn
@onready var close_map_btn = $CanvasLayer/MapPopup/CloseMapBtn

var jungle_btn: Button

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

# --- In-App Update System Variables ---
var update_http: HTTPRequest
var apk_http: HTTPRequest
var update_card: Panel
var update_icon_btn: Button
var download_progress_bar: ProgressBar
var download_status_lbl: Label
var is_downloading_apk: bool = false
var _latest_apk_url: String = ""
const DOWNLOADED_APK_PATH: String = "user://tdm_game_update.apk"

func _bind_mobile_keyboard(field: LineEdit) -> void:
	if not field:
		return
	field.virtual_keyboard_enabled = true
	field.focus_mode = Control.FOCUS_ALL
	field.gui_input.connect(func(event: InputEvent):
		if (event is InputEventMouseButton or event is InputEventScreenTouch) and event.pressed:
			field.grab_focus()
			DisplayServer.virtual_keyboard_show(field.text)
	)
	field.focus_exited.connect(func():
		DisplayServer.virtual_keyboard_hide()
	)

func _ready():
	MusicManager.play_for_map("Lobby")
	setup_click_sound()
	setup_3d_lobby_background()
	build_lobby_character()
	build_profile_and_settings_ui()
	build_info_button_and_panel()
	build_refresh_button()
	build_server_status_label()
	build_jungle_map_button()

	GameState.status_changed.connect(func(msg):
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

	if invite_btn:
		invite_btn.text = "TEAMCODE"
	if join_ip:
		join_ip.placeholder_text = "Enter TEAMCODE (e.g. 152021A)"
		_bind_mobile_keyboard(join_ip)
	net_status.text = "Click TEAMCODE to create lobby"
	map_btn.text = "MAP: TDM " + GameState.selected_map.to_upper()

	if GameState.has_method("check_and_wake_server"):
		server_state = "waking"
		update_server_status_visual()
		GameState.check_and_wake_server()
	else:
		server_state = "offline"
		update_server_status_visual()

	invite_btn.pressed.connect(func():
		play_click()
		var res = GameState.host_game()
		net_status.text = res
		if res.begins_with("TEAMCODE:"):
			net_status.add_theme_color_override("font_color", Color(1.0, 0.2, 0.2))
		else:
			net_status.remove_theme_color_override("font_color")
	)
	join_btn.pressed.connect(func():
		play_click()
		DisplayServer.virtual_keyboard_hide()
		var code = join_ip.text.strip_edges()
		net_status.text = GameState.join_game_by_code(code)
	)
	map_btn.pressed.connect(func():
		play_click()
		map_popup.visible = true
	)
	close_map_btn.pressed.connect(func():
		play_click()
		map_popup.visible = false
	)
	wh_btn.pressed.connect(func():
		play_click()
		GameState.selected_map = "Warehouse"
		map_btn.text = "MAP: TDM WAREHOUSE"
		map_popup.visible = false
	)
	ruin_btn.pressed.connect(func():
		play_click()
		GameState.selected_map = "Ruin"
		map_btn.text = "MAP: TDM RUIN"
		map_popup.visible = false
	)
	iceburz_btn.pressed.connect(func():
		play_click()
		GameState.selected_map = "Iceburz"
		map_btn.text = "MAP: TDM ICEBURZ"
		map_popup.visible = false
	)
	start_btn.pressed.connect(func():
		play_click()
		DisplayServer.virtual_keyboard_hide()
		MusicManager.stop_music()
		await get_tree().create_timer(0.12).timeout
		GameState.start_lan_match()
	)

	update_lobby_players_view()
	setup_update_system()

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
	if not blur_overlay:
		return
	var any_panel_open := false
	if settings_panel and settings_panel.visible:
		any_panel_open = true
		settings_panel.move_to_front()
	if profile_panel and profile_panel.visible:
		any_panel_open = true
		profile_panel.move_to_front()
	if players_panel and players_panel.visible:
		any_panel_open = true
		players_panel.move_to_front()
	if update_card and update_card.visible:
		any_panel_open = true
		blur_overlay.move_to_front()
		update_card.move_to_front()
	blur_overlay.visible = any_panel_open

# --- IN-APP UPDATE SYSTEM ---
func setup_update_system():
	if not canvas:
		return

	update_icon_btn = Button.new()
	update_icon_btn.name = "UpdateIconBtn"
	update_icon_btn.text = "⬇ UPDATE"
	update_icon_btn.visible = false
	update_icon_btn.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	update_icon_btn.offset_left = -140
	update_icon_btn.offset_right = -20
	update_icon_btn.offset_top = 74
	update_icon_btn.offset_bottom = 114
	update_icon_btn.z_index = 20
	update_icon_btn.pressed.connect(func():
		play_click()
		open_update_popup()
	)
	canvas.add_child(update_icon_btn)

	update_card = Panel.new()
	update_card.name = "UpdateCardPopup"
	update_card.visible = false
	update_card.set_anchors_preset(Control.PRESET_CENTER)
	update_card.offset_left = -220
	update_card.offset_right = 220
	update_card.offset_top = -150
	update_card.offset_bottom = 150
	update_card.z_index = 50
	canvas.add_child(update_card)

	var title_lbl = Label.new()
	title_lbl.name = "TitleLabel"
	title_lbl.text = "New Update"
	title_lbl.position = Vector2(20, 18)
	title_lbl.size = Vector2(400, 36)
	title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_lbl.add_theme_font_size_override("font_size", 26)
	update_card.add_child(title_lbl)

	var info_lbl = Label.new()
	info_lbl.name = "InfoLabel"
	info_lbl.text = ""
	info_lbl.position = Vector2(24, 62)
	info_lbl.size = Vector2(392, 105)
	info_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	info_lbl.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	info_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info_lbl.add_theme_font_size_override("font_size", 18)
	update_card.add_child(info_lbl)

	download_progress_bar = ProgressBar.new()
	download_progress_bar.min_value = 0
	download_progress_bar.max_value = 100
	download_progress_bar.value = 0
	download_progress_bar.visible = false
	download_progress_bar.position = Vector2(36, 174)
	download_progress_bar.size = Vector2(368, 22)
	update_card.add_child(download_progress_bar)

	download_status_lbl = Label.new()
	download_status_lbl.visible = false
	download_status_lbl.position = Vector2(36, 198)
	download_status_lbl.size = Vector2(368, 22)
	download_status_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	download_status_lbl.add_theme_font_size_override("font_size", 15)
	update_card.add_child(download_status_lbl)

	var later_btn = Button.new()
	later_btn.text = "Later"
	later_btn.position = Vector2(36, 232)
	later_btn.size = Vector2(170, 48)
	later_btn.pressed.connect(func():
		play_click()
		close_update_popup(true)
	)
	update_card.add_child(later_btn)

	var download_btn = Button.new()
	download_btn.text = "Download Now"
	download_btn.position = Vector2(234, 232)
	download_btn.size = Vector2(170, 48)
	download_btn.pressed.connect(func():
		play_click()
		_start_in_app_apk_download()
	)
	update_card.add_child(download_btn)

	update_http = HTTPRequest.new()
	add_child(update_http)
	update_http.request_completed.connect(_on_update_check_completed)
	update_http.request(GameState.UPDATE_MANIFEST_URL)

func open_update_popup():
	if not update_card:
		return
	update_card.visible = true
	sync_lobby_blur()

func close_update_popup(show_icon_after: bool):
	if update_card:
		update_card.visible = false
	sync_lobby_blur()
	if update_icon_btn and show_icon_after:
		update_icon_btn.visible = true
		update_icon_btn.move_to_front()

func _on_update_check_completed(result: int, response_code: int, _headers: PackedStringArray, body: PackedStringArray):
	if result != HTTPRequest.RESULT_SUCCESS or response_code < 200 or response_code >= 300:
		return
	var json := JSON.new()
	if json.parse(body.get_string_from_utf8()) != OK:
		return
	if typeof(json.data) != TYPE_DICTIONARY:
		return

	var data: Dictionary = json.data
	var remote_code: int = int(data.get("version_code", 0))
	var remote_name: String = str(data.get("version_name", ""))
	var info_text: String = str(data.get("info", "A new version is available."))
	var apk_url: String = str(data.get("apk_url", ""))

	if remote_code > GameState.APP_VERSION_CODE and apk_url != "":
		_latest_apk_url = apk_url
		var title_lbl := update_card.get_node_or_null("TitleLabel") as Label
		var info_lbl := update_card.get_node_or_null("InfoLabel") as Label
		if title_lbl:
			title_lbl.text = "New Update" + (" (" + remote_name + ")" if remote_name != "" else "")
		if info_lbl:
			info_lbl.text = info_text
		open_update_popup()

func _start_in_app_apk_download():
	if _latest_apk_url == "" or is_downloading_apk:
		return
	is_downloading_apk = true
	if download_progress_bar:
		download_progress_bar.visible = true
		download_progress_bar.value = 0
	if download_status_lbl:
		download_status_lbl.visible = true
		download_status_lbl.text = "Downloading update... 0%"

	if not apk_http:
		apk_http = HTTPRequest.new()
		add_child(apk_http)
		apk_http.request_completed.connect(_on_apk_download_completed)

	apk_http.download_file = DOWNLOADED_APK_PATH
	var err := apk_http.request(_latest_apk_url)
	if err != OK:
		is_downloading_apk = false
		if download_status_lbl:
			download_status_lbl.text = "Download failed to start."

func _process_apk_download_ui():
	if not is_downloading_apk or not apk_http:
		return
	var total := apk_http.get_body_size()
	var current := apk_http.get_downloaded_bytes()
	if total > 0 and download_progress_bar:
		var pct := clamp((float(current) / float(total)) * 100.0, 0.0, 100.0)
		download_progress_bar.value = pct
		if download_status_lbl:
			download_status_lbl.text = "Downloading... %d%% (%.1f / %.1f MB)" % [
				int(pct),
				current / 1048576.0,
				total / 1048576.0
			]
	elif download_status_lbl:
		download_status_lbl.text = "Downloading... %.1f MB" % (current / 1048576.0)

func _on_apk_download_completed(result: int, response_code: int, _headers: PackedStringArray, _body: PackedStringArray):
	is_downloading_apk = false
	if result != HTTPRequest.RESULT_SUCCESS or response_code < 200 or response_code >= 300:
		if download_status_lbl:
			download_status_lbl.text = "Download failed (Code %d)" % response_code
		return

	if download_progress_bar:
		download_progress_bar.value = 100
	if download_status_lbl:
		download_status_lbl.text = "Download complete! Opening installer..."

	var abs_path := ProjectSettings.globalize_path(DOWNLOADED_APK_PATH)
	if OS.has_feature("android"):
		OS.shell_open("file://" + abs_path)

func build_jungle_map_button():
	var existing = map_popup.get_node_or_null("JungleBtn")
	if existing and existing is Button:
		jungle_btn = existing
	else:
		jungle_btn = Button.new()
		jungle_btn.name = "JungleBtn"
		jungle_btn.text = "JUNGLE"
		jungle_btn.size = iceburz_btn.size
		jungle_btn.position = Vector2(
			iceburz_btn.position.x,
			iceburz_btn.position.y + iceburz_btn.size.y + 10
		)
		var needed_h = jungle_btn.position.y + jungle_btn.size.y + close_map_btn.size.y + 28
		if map_popup.size.y < needed_h:
			map_popup.size.y = needed_h
		close_map_btn.position.y = jungle_btn.position.y + jungle_btn.size.y + 12
		map_popup.add_child(jungle_btn)

	jungle_btn.pressed.connect(func():
		play_click()
		GameState.selected_map = "Jungle"
		map_btn.text = "MAP: TDM JUNGLE"
		map_popup.visible = false
	)

func build_server_status_label():
	server_status_label = Label.new()
	server_status_label.text = "OFFLINE"
	server_status_label.add_theme_font_size_override("font_size", 18)
	server_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	server_status_label.size = Vector2(220, 28)

	if map_btn:
		server_status_label.position = Vector2(
			map_btn.position.x + (map_btn.size.x - server_status_label.size.x) * 0.5,
			map_btn.position.y - 30
		)
	else:
		server_status_label.position = Vector2(40, 500)

	server_status_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	server_status_label.add_theme_constant_override("outline_size", 4)
	canvas.add_child(server_status_label)
	update_server_status_visual()

func update_server_status_visual():
	if not server_status_label:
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
	refresh_code_btn = Button.new()
	refresh_code_btn.text = "↻"
	refresh_code_btn.size = Vector2(40, 40)
	refresh_code_btn.add_theme_font_size_override("font_size", 22)

	var style = StyleBoxFlat.new()
	style.bg_color = Color(0.18, 0.22, 0.28, 0.9)
	style.corner_radius_top_left = 20
	style.corner_radius_top_right = 20
	style.corner_radius_bottom_left = 20
	style.corner_radius_bottom_right = 20
	refresh_code_btn.add_theme_stylebox_override("normal", style)

	var hover_style = style.duplicate()
	hover_style.bg_color = Color(0.28, 0.34, 0.42, 1.0)
	refresh_code_btn.add_theme_stylebox_override("hover", hover_style)

	if invite_btn:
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
			net_status.text = restored
			net_status.add_theme_color_override("font_color", Color(1.0, 0.2, 0.2))
		else:
			GameState.stop_discovery()
			if join_ip:
				join_ip.text = ""
				join_ip.placeholder_text = "Enter TEAMCODE (e.g. 152021A)"
			net_status.text = "Enter TEAMCODE to join"
			net_status.remove_theme_color_override("font_color")
	)
	canvas.add_child(refresh_code_btn)

func setup_click_sound():
	sfx_click = AudioStreamPlayer.new()
	var path = "res://assets/sounds/clicksoundeffect.mp3"
	if not ResourceLoader.exists(path):
		path = "res://assets/sounds/click.mp3"
	if ResourceLoader.exists(path):
		sfx_click.stream = load(path)
	add_child(sfx_click)

func play_click():
	if sfx_click and sfx_click.stream:
		sfx_click.play()

func setup_3d_lobby_background():
	var bg_path = "res://assets/lobby_bg.jpg"
	if not ResourceLoader.exists(bg_path):
		return

	var tex = load(bg_path)
	var bg_sprite = Sprite3D.new()
	bg_sprite.name = "LobbyBG3D"
	bg_sprite.texture = tex
	bg_sprite.shaded = false
	bg_sprite.pixel_size = 0.01

	var cam = get_node_or_null("Camera3D")
	var dist = 9.2
	bg_sprite.position = Vector3(0, 1.8, -5.0)

	if cam:
		dist = abs(cam.global_position.z - bg_sprite.position.z)
		var visible_height = 2.0 * dist * tan(deg_to_rad(cam.fov) * 0.5)
		var vp_size = get_viewport().get_visible_rect().size
		var aspect = vp_size.x / max(vp_size.y, 1.0)
		var visible_width = visible_height * aspect

		var tex_size = tex.get_size()
		var scale_x = visible_width / (tex_size.x * bg_sprite.pixel_size)
		var scale_y = visible_height / (tex_size.y * bg_sprite.pixel_size)
		var final_scale = max(scale_x, scale_y) * 1.08
		bg_sprite.scale = Vector3(final_scale, final_scale, 1.0)

	add_child(bg_sprite)

func build_info_button_and_panel():
	info_btn = Button.new()
	info_btn.text = "i"
	info_btn.visible = false
	info_btn.position = Vector2(950, 20)
	info_btn.size = Vector2(46, 44)
	info_btn.add_theme_font_size_override("font_size", 24)
	var style = StyleBoxFlat.new()
	style.bg_color = Color(0.12, 0.58, 0.95)
	style.corner_radius_top_left = 22
	style.corner_radius_top_right = 22
	style.corner_radius_bottom_left = 22
	style.corner_radius_bottom_right = 22
	info_btn.add_theme_stylebox_override("normal", style)
	info_btn.pressed.connect(func():
		play_click()
		players_panel.visible = not players_panel.visible
		profile_panel.visible = false
		settings_panel.visible = false
		sync_lobby_blur()
	)
	canvas.add_child(info_btn)

	players_panel = Panel.new()
	players_panel.visible = false
	players_panel.position = Vector2(420, 160)
	players_panel.size = Vector2(440, 300)
	canvas.add_child(players_panel)

	var title = Label.new()
	title.text = "PLAYERS IN LOBBY"
	title.position = Vector2(20, 16)
	title.size = Vector2(400, 30)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 22)
	players_panel.add_child(title)

	players_vbox = VBoxContainer.new()
	players_vbox.position = Vector2(24, 60)
	players_vbox.size = Vector2(392, 175)
	players_panel.add_child(players_vbox)

	var close_btn = Button.new()
	close_btn.text = "CLOSE"
	close_btn.position = Vector2(140, 246)
	close_btn.size = Vector2(160, 38)
	close_btn.pressed.connect(func():
		play_click()
		players_panel.visible = false
		sync_lobby_blur()
	)
	players_panel.add_child(close_btn)

func update_lobby_players_view():
	var is_host = (not multiplayer.has_multiplayer_peer()) or multiplayer.is_server()
	var total = 1
	var other_name = ""

	if players_vbox:
		for c in players_vbox.get_children():
			c.queue_free()

		var my_row = HBoxContainer.new()
		var my_lbl = Label.new()
		my_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		my_lbl.text = ("👑 " if is_host else "") + GameState.player_name + " (You)"
		my_lbl.add_theme_font_size_override("font_size", 18)
		my_row.add_child(my_lbl)
		players_vbox.add_child(my_row)

		if multiplayer.has_multiplayer_peer():
			for id in GameState.connected_players.keys():
				if id == multiplayer.get_unique_id():
					continue
				total += 1
				var p_name = GameState.connected_players[id]
				if other_name == "":
					other_name = p_name

				var row = HBoxContainer.new()
				var lbl = Label.new()
				lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				lbl.text = ("👑 " if id == 1 else "") + p_name
				lbl.add_theme_font_size_override("font_size", 18)
				row.add_child(lbl)

				if is_host and id != 1:
					var kick_btn = Button.new()
					kick_btn.text = "KICK"
					kick_btn.add_theme_color_override("font_color", Color(1.0, 0.25, 0.25))
					kick_btn.pressed.connect(func():
						play_click()
						GameState.kick_player(id)
					)
					row.add_child(kick_btn)

				players_vbox.add_child(row)

	var show_names = total >= 2

	if main_name_label:
		main_name_label.visible = show_names
		main_name_label.text = GameState.player_name
		if is_host:
			main_name_label.modulate = Color(1.0, 0.2, 0.2)
		else:
			main_name_label.modulate = Color(1.0, 1.0, 1.0)

	if main_crown_label:
		main_crown_label.visible = show_names and is_host

	if second_ducky:
		second_ducky.visible = show_names
	if second_name_label:
		second_name_label.visible = show_names
		second_name_label.text = other_name
		if not is_host:
			second_name_label.modulate = Color(1.0, 0.2, 0.2)
		else:
			second_name_label.modulate = Color(1.0, 1.0, 1.0)

	if second_crown_label:
		second_crown_label.visible = show_names and (not is_host)

	if info_btn:
		var was_hidden = not info_btn.visible
		info_btn.visible = is_host and show_names
		if info_btn.visible and was_hidden:
			blink_info_once()

func blink_info_once():
	var tw = create_tween()
	tw.tween_property(info_btn, "modulate:a", 0.2, 0.25)
	tw.tween_property(info_btn, "modulate:a", 1.0, 0.25)

func build_profile_and_settings_ui():
	blur_overlay = create_blur_overlay()
	canvas.add_child(blur_overlay)

	profile_btn = Button.new()
	profile_btn.text = "👤 " + GameState.player_name
	profile_btn.position = Vector2(1010, 20)
	profile_btn.size = Vector2(240, 44)
	profile_btn.pressed.connect(func():
		play_click()
		profile_panel.visible = not profile_panel.visible
		settings_panel.visible = false
		players_panel.visible = false
		sync_lobby_blur()
	)
	canvas.add_child(profile_btn)

	profile_panel = Panel.new()
	profile_panel.visible = false
	profile_panel.position = Vector2(440, 180)
	profile_panel.size = Vector2(400, 280)
	canvas.add_child(profile_panel)

	var p_title = Label.new()
	p_title.text = "PLAYER PROFILE"
	p_title.position = Vector2(20, 20)
	p_title.size = Vector2(360, 30)
	p_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	profile_panel.add_child(p_title)

	name_edit = LineEdit.new()
	name_edit.text = GameState.player_name
	name_edit.placeholder_text = "Enter your name..."
	name_edit.position = Vector2(40, 65)
	name_edit.size = Vector2(320, 42)
	_bind_mobile_keyboard(name_edit)
	profile_panel.add_child(name_edit)

	var save_name_btn = Button.new()
	save_name_btn.text = "SAVE NAME"
	save_name_btn.position = Vector2(40, 120)
	save_name_btn.size = Vector2(320, 42)
	save_name_btn.pressed.connect(func():
		play_click()
		DisplayServer.virtual_keyboard_hide()
		var clean = name_edit.text.strip_edges()
		if clean != "":
			GameState.player_name = clean
			GameState.save_settings()
			profile_btn.text = "👤 " + GameState.player_name
			update_lobby_players_view()
	)
	profile_panel.add_child(save_name_btn)

	var open_set_btn = Button.new()
	open_set_btn.text = "OPEN SETTINGS"
	open_set_btn.position = Vector2(40, 175)
	open_set_btn.size = Vector2(320, 42)
	open_set_btn.pressed.connect(func():
		play_click()
		DisplayServer.virtual_keyboard_hide()
		profile_panel.visible = false
		settings_panel.visible = true
		sync_lobby_blur()
	)
	profile_panel.add_child(open_set_btn)

	var close_p_btn = Button.new()
	close_p_btn.text = "CLOSE"
	close_p_btn.position = Vector2(120, 228)
	close_p_btn.size = Vector2(160, 36)
	close_p_btn.pressed.connect(func():
		play_click()
		DisplayServer.virtual_keyboard_hide()
		profile_panel.visible = false
		sync_lobby_blur()
	)
	profile_panel.add_child(close_p_btn)

	settings_panel = Panel.new()
	settings_panel.visible = false
	settings_panel.position = Vector2(440, 150)
	settings_panel.size = Vector2(400, 355)
	canvas.add_child(settings_panel)

	var gfx_names = ["LOW", "MEDIUM", "HIGH"]
	var gfx_btn = Button.new()
	gfx_btn.text = "GRAPHICS: " + gfx_names[GameState.graphics_quality]
	gfx_btn.position = Vector2(40, 24)
	gfx_btn.size = Vector2(320, 42)
	gfx_btn.pressed.connect(func():
		play_click()
		GameState.graphics_quality = (GameState.graphics_quality + 1) % 3
		gfx_btn.text = "GRAPHICS: " + gfx_names[GameState.graphics_quality]
		GameState.save_settings()
	)
	settings_panel.add_child(gfx_btn)

	var vol_lbl = Label.new()
	vol_lbl.position = Vector2(40, 78)
	vol_lbl.text = "INGAME SOUND: %d%%" % int(GameState.master_volume * 100)
	settings_panel.add_child(vol_lbl)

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
	settings_panel.add_child(vol_slider)

	var mus_lbl = Label.new()
	mus_lbl.position = Vector2(40, 142)
	mus_lbl.text = "MUSIC VOLUME: %d%%" % int(MusicManager.music_volume * 100)
	settings_panel.add_child(mus_lbl)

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
	settings_panel.add_child(mus_slider)

	var close_s_btn = Button.new()
	close_s_btn.text = "CLOSE SETTINGS"
	close_s_btn.position = Vector2(100, 275)
	close_s_btn.size = Vector2(200, 42)
	close_s_btn.pressed.connect(func():
		play_click()
		settings_panel.visible = false
		sync_lobby_blur()
	)
	settings_panel.add_child(close_s_btn)

func _process(delta):
	time_acc += delta
	if main_ducky:
		main_ducky.position.y = 0.4 + sin(time_acc * 2.2) * 0.05
		main_ducky.rotation.y = sin(time_acc * 0.8) * 0.35
	if second_ducky and second_ducky.visible:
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
	var char_path = "res://assets/thief/scene.gltf"
	if ResourceLoader.exists(char_path):
		main_ducky = load(char_path).instantiate()
		main_ducky.name = "DuckyModel"
		main_ducky.scale = Vector3(0.5, 0.5, 0.5)
		main_ducky.position = Vector3(-0.95, 0.4, 1.0)
		main_ducky.rotation.y = 0.0
		char_stand.add_child(main_ducky)

		main_name_label = make_name_label(Vector3(-0.95, 0.05, 1.0))
		main_name_label.visible = false
		char_stand.add_child(main_name_label)

		main_crown_label = make_crown_label(Vector3(-0.95 - 0.52, 0.05, 1.0))
		main_crown_label.visible = false
		char_stand.add_child(main_crown_label)

		second_ducky = load(char_path).instantiate()
		second_ducky.name = "SecondDuckyModel"
		second_ducky.scale = Vector3(0.5, 0.5, 0.5)
		second_ducky.position = Vector3(0.95, 0.4, 1.0)
		second_ducky.rotation.y = 0.0
		second_ducky.visible = false
		char_stand.add_child(second_ducky)

		second_name_label = make_name_label(Vector3(0.95, 0.05, 1.0))
		second_name_label.visible = false
		char_stand.add_child(second_name_label)

		second_crown_label = make_crown_label(Vector3(0.95 - 0.52, 0.05, 1.0))
		second_crown_label.visible = false
		char_stand.add_child(second_crown_label)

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
	lbl.add_child(bg)

	return lbl

func make_crown_label(pos: Vector3) -> Label3D:
	var crown = Label3D.new()
	crown.text = "👑"
	crown.position = pos + Vector3(0, 0, 0.36)
	crown.font_size = 40
	crown.outline_size = 0
	crown.modulate = Color(1.0, 1.0, 1.0)
	crown.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	crown.no_depth_test = true
	crown.render_priority = 12
	crown.pixel_size = 0.005
	return crown
