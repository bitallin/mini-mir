class_name RealmEntry
extends Control

const WORLD := preload("res://world/online_world.tscn")
const ACCOUNT := preload("res://networking/account_client.gd")
const UI = preload("res://combat/combat_ui.gd")

static var pending_return: Dictionary = {}

@onready var card: PanelContainer = %Card
@onready var server_url: LineEdit = %ServerUrl
@onready var username: LineEdit = %Username
@onready var password: LineEdit = %Password
@onready var login_button: Button = %Login
@onready var register_button: Button = %Register
@onready var auth_panel: VBoxContainer = %AuthPanel
@onready var character_panel: VBoxContainer = %CharacterPanel
@onready var realm_label: Label = %RealmLabel
@onready var realm_row: HBoxContainer = %RealmRow
@onready var realm_list: HBoxContainer = %RealmList
@onready var realm_notice: Label = %RealmNotice
@onready var realm_caption: Label = $Center/Card/Margin/Stack/RealmRow/RealmCaption
@onready var account_label: Label = %AccountLabel
@onready var character_list: VBoxContainer = %CharacterList
@onready var character_name_input: LineEdit = %CharacterName
@onready var body_male: Button = %BodyMale
@onready var body_female: Button = %BodyFemale
@onready var create_button: Button = %Create
@onready var enter_button: Button = %Enter
@onready var logout_button: Button = %Logout
@onready var message_label: Label = %Message

var client: AccountClient
var busy := false
var characters: Array = []
var realms: Array = []
var realm_buttons: Dictionary = {}
var selected_character := ""
var selected_body := "male"
var selected_realm_id := ""
var current_realm: Dictionary = {}
var account_name := ""
var realm_text := "夜色边境 · 同服在线"
var _character_group: ButtonGroup
var _realm_group: ButtonGroup
var _active_server_url := ""
var _realm_loaded := false
var _realm_loading := false


func _ready() -> void:
	_apply_theme()
	get_viewport().size_changed.connect(_layout)
	_layout()
	login_button.pressed.connect(_on_login)
	register_button.pressed.connect(_on_register)
	password.text_submitted.connect(func(_text: String) -> void: _on_login())
	create_button.pressed.connect(_on_create)
	enter_button.pressed.connect(_on_enter)
	var body_group := ButtonGroup.new()
	body_male.button_group = body_group
	body_female.button_group = body_group
	body_male.button_pressed = true
	body_male.pressed.connect(func() -> void: selected_body = "male")
	body_female.pressed.connect(func() -> void: selected_body = "female")
	logout_button.pressed.connect(_on_logout)
	client = ACCOUNT.new()
	client.name = "AccountClient"
	add_child(client)
	var args := OS.get_cmdline_user_args()
	var default_url := "http://127.0.0.1:8080"
	var option := args.find("--server-url")
	if option >= 0 and option + 1 < args.size():
		default_url = args[option + 1]
	server_url.text = default_url
	client.configure(default_url)
	_realm_loaded = false
	_load_realm()
	if not pending_return.is_empty():
		var restored := pending_return
		pending_return = {}
		server_url.text = str(restored.get("base_url", default_url))
		account_name = str(restored.get("username", ""))
		client.configure(server_url.text)
		client.session_token = str(restored.get("session_token", ""))
		if not client.session_token.is_empty():
			_show_character_panel()
			await _load_characters()


func _layout() -> void:
	if card == null:
		return
	var viewport_size := get_viewport_rect().size
	var area := Rect2(Vector2.ZERO, viewport_size)
	if OS.has_feature("mobile"):
		area = TouchMove.logical_safe_area(viewport_size, Vector2(DisplayServer.window_get_size()), Rect2(DisplayServer.get_display_safe_area()))
	var center := get_node_or_null("Center") as Control
	if center != null:
		center.set_anchors_preset(Control.PRESET_TOP_LEFT)
		center.position = area.position
		center.size = area.size
	card.custom_minimum_size = Vector2(minf(540.0, maxf(320.0, area.size.x - 32.0)), 0.0)


func _apply_theme() -> void:
	var font_medium: Font = UI.fonts()[500]
	var font_bold: Font = UI.fonts()[700]
	var panel_style := UI.box(Color("#11181bf2"), UI.alpha(UI.BRASS, 0.9), 12, 1)
	card.add_theme_stylebox_override("panel", panel_style)
	for label: Label in card.find_children("*", "Label", true, false):
		label.add_theme_font_override("font", font_bold if label.name in ["Title"] else font_medium)
		label.add_theme_color_override("font_color", UI.PAPER if label != %Message else UI.ASH)
	add_theme_color_override("font_color", UI.PAPER)
	var title: Label = %Title
	title.add_theme_font_size_override("font_size", 26)
	title.add_theme_color_override("font_color", UI.PAPER)
	var subtitle: Label = %Subtitle
	subtitle.add_theme_font_size_override("font_size", 12)
	subtitle.add_theme_color_override("font_color", UI.GOLD)
	var field_label_names := ["ServerLabel", "UsernameLabel", "PasswordLabel", "CharacterLabel"]
	for label_name in field_label_names:
		var field_label := card.find_child(label_name, true, false) as Label
		if field_label != null:
			field_label.add_theme_font_size_override("font_size", 10)
			field_label.add_theme_color_override("font_color", UI.ASH)
	var input_style := UI.box(Color("#0c1215f2"), UI.alpha(UI.BRASS, 0.55), 6, 1, false)
	var input_focus := UI.box(Color("#101a1df2"), UI.GOLD, 6, 1, false)
	for field: LineEdit in card.find_children("*", "LineEdit", true, false):
		field.add_theme_font_override("font", font_medium)
		field.add_theme_font_size_override("font_size", 13)
		field.add_theme_color_override("font_color", UI.PAPER)
		field.add_theme_color_override("font_placeholder_color", UI.MUTED)
		field.add_theme_color_override("caret_color", UI.GOLD)
		field.add_theme_stylebox_override("normal", input_style)
		field.add_theme_stylebox_override("focus", input_focus)
		field.add_theme_stylebox_override("read_only", input_style)
		field.custom_minimum_size = Vector2(0.0, 38.0)
	var primary := UI.box(Color("#3a2f1c"), UI.GOLD, 7, 1, false)
	var primary_hover := UI.box(Color("#4a3a20"), UI.GOLD, 7, 1, false)
	var secondary := UI.box(Color("#162024"), UI.alpha(UI.BRASS, 0.85), 7, 1, false)
	var secondary_hover := UI.box(Color("#1f2d32"), UI.BRASS, 7, 1, false)
	var pressed := UI.box(Color("#5a4621"), UI.GOLD, 7, 1, false)
	for button: Button in card.find_children("*", "Button", true, false):
		button.add_theme_font_override("font", font_bold)
		button.add_theme_font_size_override("font_size", 13)
		button.add_theme_color_override("font_color", UI.PAPER)
		button.add_theme_color_override("font_hover_color", UI.GOLD)
		button.add_theme_color_override("font_pressed_color", UI.PAPER)
		button.add_theme_color_override("font_disabled_color", UI.MUTED)
		var is_primary: bool = button.name in ["Login", "Enter"]
		button.add_theme_stylebox_override("normal", primary if is_primary else secondary)
		button.add_theme_stylebox_override("hover", primary_hover if is_primary else secondary_hover)
		button.add_theme_stylebox_override("pressed", pressed)
		button.add_theme_stylebox_override("focus", primary_hover if is_primary else secondary_hover)
		button.add_theme_stylebox_override("disabled", secondary)
		button.custom_minimum_size = Vector2(0.0, 38.0)
	message_label.add_theme_font_size_override("font_size", 11)
	message_label.add_theme_color_override("font_color", UI.ASH)
	account_label.add_theme_font_size_override("font_size", 10)
	account_label.add_theme_color_override("font_color", UI.ASH)
	realm_label.add_theme_font_size_override("font_size", 12)
	realm_label.add_theme_color_override("font_color", UI.GOLD)
	realm_caption.add_theme_font_override("font", font_medium)
	realm_caption.add_theme_font_size_override("font_size", 10)
	realm_caption.add_theme_color_override("font_color", UI.ASH)
	realm_notice.add_theme_font_override("font", font_medium)
	realm_notice.add_theme_font_size_override("font_size", 11)
	realm_notice.add_theme_color_override("font_color", UI.GOLD)
	var footer: Label = %Footer
	footer.add_theme_font_size_override("font_size", 9)
	footer.add_theme_color_override("font_color", UI.MUTED)


func _find_realm(realm_id: String) -> Dictionary:
	for entry: Variant in realms:
		if entry is Dictionary and String((entry as Dictionary).get("id", "")) == realm_id:
			return entry as Dictionary
	return {}


func _realm_status_short(status: String, online: int) -> String:
	match status:
		"open":
			return "在线 %d" % online
		"maintenance":
			return "维护中"
		_:
			return "离线"


func _sync_selected_realm() -> void:
	if not selected_realm_id.is_empty():
		for entry: Variant in realms:
			if entry is Dictionary and String((entry as Dictionary).get("id", "")) == selected_realm_id:
				current_realm = entry as Dictionary
				return
	selected_realm_id = ""
	current_realm = {}
	for entry: Variant in realms:
		if entry is Dictionary and String((entry as Dictionary).get("status", "")) == "open":
			current_realm = entry as Dictionary
			selected_realm_id = String(current_realm.get("id", ""))
			return
	if not realms.is_empty() and realms[0] is Dictionary:
		current_realm = realms[0] as Dictionary
		selected_realm_id = String(current_realm.get("id", ""))


func _update_realm_header() -> void:
	if current_realm.is_empty():
		realm_text = "夜色边境 · 同服在线"
		realm_label.text = realm_text
		(%Subtitle as Label).text = "夜色边境 · 同服在线"
		return
	var display_name := String(current_realm.get("display_name", "夜色边境"))
	var status := String(current_realm.get("status", "open"))
	var status_text := "开放"
	if status == "maintenance":
		status_text = "维护中"
	elif status != "open":
		status_text = "离线"
	realm_text = "%s · %s · 在线 %d" % [display_name, status_text, int(current_realm.get("players_online", 0))]
	realm_label.text = realm_text
	(%Subtitle as Label).text = "%s · 同服在线" % display_name


func _rebuild_realm_list() -> void:
	for child in realm_list.get_children():
		realm_list.remove_child(child)
		child.queue_free()
	realm_buttons = {}
	realm_row.visible = realms.size() > 1
	if not realm_row.visible:
		return
	_realm_group = ButtonGroup.new()
	for entry: Variant in realms:
		if not entry is Dictionary:
			continue
		var realm: Dictionary = entry
		var id := String(realm.get("id", ""))
		if id.is_empty():
			continue
		var status := String(realm.get("status", "open"))
		var button := Button.new()
		button.toggle_mode = true
		button.button_group = _realm_group
		button.text = "%s · %s" % [
			String(realm.get("display_name", id)),
			_realm_status_short(status, int(realm.get("players_online", 0))),
		]
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.add_theme_font_override("font", UI.fonts()[500])
		button.add_theme_font_size_override("font_size", 11)
		button.add_theme_color_override("font_color", UI.MUTED if status in ["maintenance", "offline"] else UI.PAPER)
		button.add_theme_color_override("font_pressed_color", UI.GOLD)
		button.add_theme_color_override("font_hover_color", UI.GOLD)
		button.add_theme_stylebox_override("normal", UI.box(Color("#0d1417e6"), UI.alpha(UI.BRASS, 0.55), 7, 1, false))
		button.add_theme_stylebox_override("hover", UI.box(Color("#162125f0"), UI.TEAL, 7, 1, false))
		button.add_theme_stylebox_override("pressed", UI.box(Color("#2b2518"), UI.GOLD, 7, 1, false))
		button.add_theme_stylebox_override("focus", UI.box(Color("#162125f0"), UI.GOLD, 7, 1, false))
		button.custom_minimum_size = Vector2(0.0, 30.0)
		button.pressed.connect(func() -> void: _select_realm(id))
		realm_list.add_child(button)
		realm_buttons[id] = button
		if id == selected_realm_id:
			button.button_pressed = true


func _refresh_realm_buttons() -> void:
	for id: String in realm_buttons:
		var button: Variant = realm_buttons[id]
		if button is Button and is_instance_valid(button):
			(button as Button).set_pressed_no_signal(id == selected_realm_id)


func _select_realm(realm_id: String) -> void:
	if busy:
		return
	if realm_id == selected_realm_id and not current_realm.is_empty():
		return
	var realm := _find_realm(realm_id)
	if realm.is_empty():
		return
	var base := str(realm.get("api_base", "")).strip_edges()
	if not base.is_empty():
		var normalized := base.trim_suffix("/")
		if normalized != client.api_base and not client.configure(normalized):
			_show_message("区服地址无效，无法切换", UI.RED_LIGHT)
			_refresh_realm_buttons()
			return
		if not base.is_empty():
			server_url.text = normalized
	selected_realm_id = realm_id
	current_realm = realm
	_refresh_realm_buttons()
	_update_realm_header()
	_show_message("已切换区服 · %s" % String(realm.get("display_name", "")), UI.TEAL)
	if not client.session_token.is_empty():
		selected_character = ""
		characters = []
		_rebuild_character_list()
		await _load_characters()
	await _load_announcements()


func _load_realm(force := false) -> void:
	if _realm_loading or (not force and _realm_loaded) or client == null or client.api_base.is_empty():
		return
	_realm_loading = true
	var requested_base := client.api_base
	var result := await client.fetch_realms()
	_realm_loading = false
	if client == null or client.api_base != requested_base:
		return
	if not bool(result.get("ok", false)):
		return
	var data: Dictionary = result.get("data", {})
	var raw: Variant = data.get("realms", [])
	if not raw is Array or (raw as Array).is_empty():
		return
	_realm_loaded = true
	realms = raw
	_sync_selected_realm()
	_rebuild_realm_list()
	_update_realm_header()
	await _load_announcements()


func _set_realm_notice(items: Array) -> void:
	if items.is_empty() or not items[0] is Dictionary:
		realm_notice.visible = false
		realm_notice.text = ""
		return
	var record: Dictionary = items[0]
	var urgent := String(record.get("kind", "normal")) == "urgent"
	realm_notice.text = ("紧急公告 · " if urgent else "公告 · ") + String(record.get("text", ""))
	realm_notice.add_theme_color_override("font_color", UI.WARN if urgent else UI.GOLD)
	realm_notice.visible = true


func _load_announcements() -> void:
	if client == null or client.api_base.is_empty() or selected_realm_id.is_empty():
		_set_realm_notice([])
		return
	var base := client.api_base
	var realm_id := selected_realm_id
	var result := await client.fetch_announcements(realm_id)
	if client == null or client.api_base != base or selected_realm_id != realm_id:
		return
	if not bool(result.get("ok", false)):
		_set_realm_notice([])
		return
	var data: Dictionary = result.get("data", {})
	var raw: Variant = data.get("announcements", [])
	_set_realm_notice(raw if raw is Array else [])


func _set_busy(value: bool) -> void:
	busy = value
	for button in [login_button, register_button, create_button, enter_button, logout_button, body_male, body_female]:
		button.disabled = value
	for field in [server_url, username, password, character_name_input]:
		field.editable = not value


func _show_message(text: String, tint := UI.ASH) -> void:
	message_label.text = text
	message_label.add_theme_color_override("font_color", tint)


func _reset_catalog() -> void:
	_realm_loaded = false
	realms = []
	selected_realm_id = ""
	current_realm = {}
	_rebuild_realm_list()
	_update_realm_header()
	_set_realm_notice([])


func _show_auth_panel() -> void:
	auth_panel.visible = true
	character_panel.visible = false
	selected_character = ""
	characters = []
	account_label.text = ""


func _show_character_panel() -> void:
	auth_panel.visible = false
	character_panel.visible = true
	realm_label.text = realm_text
	var shown_name := account_name if not account_name.is_empty() else username.text
	account_label.text = "已登录 · %s" % shown_name if not shown_name.is_empty() else "已登录"
	_load_realm()


func _on_login() -> void:
	if busy:
		return
	var url := server_url.text.strip_edges()
	var changed := url.trim_suffix("/") != client.api_base
	if not client.configure(url):
		_show_message("请输入有效的服务器地址，例如 http://127.0.0.1:8080", UI.RED_LIGHT)
		return
	if changed:
		_reset_catalog()
	var user := username.text.strip_edges()
	var secret := password.text
	if user.is_empty() or secret.is_empty():
		_show_message("请输入账号与密码", UI.RED_LIGHT)
		return
	_set_busy(true)
	_show_message("正在验证账号…", UI.TEAL)
	var result := await client.login(user, secret)
	_set_busy(false)
	if not bool(result.get("ok", false)):
		_show_message(_error_text(str(result.get("code", ""))), UI.RED_LIGHT)
		return
	account_name = user
	password.text = ""
	_show_character_panel()
	_show_message("登录成功，选择或创建角色", UI.TEAL)
	await _load_characters()


func _on_register() -> void:
	if busy:
		return
	var url := server_url.text.strip_edges()
	var changed := url.trim_suffix("/") != client.api_base
	if not client.configure(url):
		_show_message("请输入有效的服务器地址，例如 http://127.0.0.1:8080", UI.RED_LIGHT)
		return
	if changed:
		_reset_catalog()
	var user := username.text.strip_edges()
	var secret := password.text
	if not _valid_username(user):
		_show_message("账号需为 3–24 位字母、数字或下划线", UI.RED_LIGHT)
		return
	if secret.length() < 8 or secret.length() > 128:
		_show_message("密码需为 8–128 位且不含换行", UI.RED_LIGHT)
		return
	_set_busy(true)
	_show_message("正在创建账号…", UI.TEAL)
	var result := await client.register(user, secret)
	_set_busy(false)
	if not bool(result.get("ok", false)):
		_show_message(_error_text(str(result.get("code", ""))), UI.RED_LIGHT)
		return
	account_name = user
	password.text = ""
	_show_character_panel()
	_show_message("账号已创建，请创建角色", UI.TEAL)
	await _load_characters()


func _load_characters() -> void:
	if client.session_token.is_empty():
		_show_auth_panel()
		return
	_set_busy(true)
	var result := await client.list_characters()
	_set_busy(false)
	if not bool(result.get("ok", false)):
		var code := str(result.get("code", ""))
		if code == "unauthorized":
			client.session_token = ""
			_show_auth_panel()
			_show_message("登录已过期，请重新登录", UI.RED_LIGHT)
		else:
			_show_message(_error_text(code), UI.RED_LIGHT)
		return
	var data: Dictionary = result.get("data", {})
	var account_data: Variant = data.get("account", {})
	if account_data is Dictionary and not str(account_data.get("username", "")).is_empty():
		account_name = str(account_data["username"])
		account_label.text = "已登录 · %s" % account_name
	var raw: Variant = data.get("characters", [])
	characters = raw if raw is Array else []
	_rebuild_character_list()


func _rebuild_character_list() -> void:
	for child in character_list.get_children():
		character_list.remove_child(child)
		child.queue_free()
	_character_group = ButtonGroup.new()
	var keep_selection := selected_character
	var has_selection := false
	for entry: Variant in characters:
		if not entry is Dictionary:
			continue
		var record: Dictionary = entry
		var id := str(record.get("id", ""))
		var button := Button.new()
		button.toggle_mode = true
		button.button_group = _character_group
		var body_label := "女" if String(record.get("body", "male")) == "female" else "男"
		button.text = "%s   ·   %s   ·   Lv.%d" % [str(record.get("name", "无名")), body_label, int(record.get("level", 1))]
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.add_theme_font_override("font", UI.fonts()[500])
		button.add_theme_font_size_override("font_size", 13)
		button.add_theme_color_override("font_color", UI.PAPER)
		button.add_theme_color_override("font_pressed_color", UI.GOLD)
		button.add_theme_stylebox_override("normal", UI.box(Color("#0d1417e6"), UI.alpha(UI.BRASS, 0.55), 7, 1, false))
		button.add_theme_stylebox_override("hover", UI.box(Color("#162125f0"), UI.TEAL, 7, 1, false))
		button.add_theme_stylebox_override("pressed", UI.box(Color("#2b2518"), UI.GOLD, 7, 1, false))
		button.add_theme_stylebox_override("focus", UI.box(Color("#162125f0"), UI.GOLD, 7, 1, false))
		button.custom_minimum_size = Vector2(0.0, 40.0)
		button.pressed.connect(func() -> void: _select_character(id))
		character_list.add_child(button)
		if id == keep_selection:
			has_selection = true
			button.button_pressed = true
			selected_character = id
	if characters.is_empty():
		selected_character = ""
		var empty_hint := Label.new()
		empty_hint.text = "尚未创建角色 · 在下方输入名字开始守夜"
		empty_hint.add_theme_font_override("font", UI.fonts()[500])
		empty_hint.add_theme_font_size_override("font_size", 11)
		empty_hint.add_theme_color_override("font_color", UI.MUTED)
		character_list.add_child(empty_hint)
	elif not has_selection:
		selected_character = str((characters[0] as Dictionary).get("id", ""))
		var first := character_list.get_child(0) as Button
		if first != null:
			first.button_pressed = true
	enter_button.disabled = busy or selected_character.is_empty()


func _select_character(id: String) -> void:
	if not busy and not id.is_empty():
		selected_character = id
		enter_button.disabled = false


func _on_create() -> void:
	if busy or client.session_token.is_empty():
		return
	var value := character_name_input.text
	if not _valid_character_name(value):
		_show_message("角色名需为 2–16 个文字、数字、下划线或连字符", UI.RED_LIGHT)
		return
	_set_busy(true)
	_show_message("正在创建角色…", UI.TEAL)
	var result := await client.create_character(value, selected_body)
	_set_busy(false)
	if not bool(result.get("ok", false)):
		_show_message(_error_text(str(result.get("code", ""))), UI.RED_LIGHT)
		return
	character_name_input.text = ""
	var data: Dictionary = result.get("data", {})
	var record: Variant = data.get("character", {})
	if record is Dictionary:
		selected_character = str(record.get("id", ""))
	_show_message("角色已创建", UI.TEAL)
	await _load_characters()


func _on_enter() -> void:
	if busy or selected_character.is_empty():
		_show_message("请先选择或创建角色", UI.RED_LIGHT)
		return
	_set_busy(true)
	_show_message("正在前往灰烬古道…", UI.TEAL)
	var result := await client.enter_character(selected_character)
	_set_busy(false)
	if not bool(result.get("ok", false)):
		var code := str(result.get("code", ""))
		_show_message(_error_text(code), UI.RED_LIGHT)
		if code == "character_not_found":
			await _load_characters()
		return
	var data: Dictionary = result.get("data", {})
	var world := WORLD.instantiate() as OnlineWorld
	world.account_join = {
		"base_url": client.api_base,
		"session_token": client.session_token,
		"username": account_name,
		"character": data.get("character", {}),
		"initial": data,
	}
	get_tree().root.add_child(world)
	get_tree().current_scene = world
	queue_free()


func _on_logout() -> void:
	if busy:
		return
	_set_busy(true)
	await client.logout()
	_set_busy(false)
	client.session_token = ""
	account_name = ""
	password.text = ""
	_show_auth_panel()
	_show_message("已退出账号", UI.ASH)


static func _valid_username(value: String) -> bool:
	if value.length() < 3 or value.length() > 24:
		return false
	var regex := RegEx.new()
	regex.compile("^[A-Za-z0-9_]+$")
	return regex.search(value) != null


static func _valid_character_name(value: String) -> bool:
	var length := value.length()
	if length < 2 or length > 16:
		return false
	for index in length:
		var code := value.unicode_at(index)
		var is_letter := (code >= 0x41 and code <= 0x5a) or (code >= 0x61 and code <= 0x7a) or code >= 0x80
		var is_digit := code >= 0x30 and code <= 0x39
		if is_letter or is_digit or code == 0x5f or code == 0x2d:
			continue
		return false
	return true


static func _error_text(code: String) -> String:
	match code:
		"invalid_server_url", "network_error":
			return "无法连接服务器，请检查地址与网络"
		"invalid_username":
			return "账号需为 3–24 位字母、数字或下划线"
		"invalid_password":
			return "密码需为 8–128 位且不含换行"
		"invalid_credentials":
			return "账号或密码错误"
		"username_taken":
			return "该账号已被注册"
		"invalid_character_name":
			return "角色名需为 2–16 个文字、数字、下划线或连字符"
		"invalid_body":
			return "角色体型无效，请选择守门人或守月人"
		"character_name_taken":
			return "该角色名已被使用"
		"character_limit":
			return "角色数量已达上限（4 个）"
		"character_not_found":
			return "角色不存在或不属于该账号"
		"realm_closed":
			return "区服正在维护，请稍后再试"
		"realm_full":
			return "区服线路已满，请稍后再试"
		"ticket_invalid":
			return "世界票据已过期，请重新进入"
		"unauthorized":
			return "登录已过期，请重新登录"
		"storage_unavailable", "storage_conflict", "realm_unavailable":
			return "服务暂时不可用，请稍后再试"
		_:
			return "操作失败（%s）" % code
