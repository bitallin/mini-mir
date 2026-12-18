extends "res://hud_skin.gd"

signal gear_changed(upgraded: bool)
signal auto_changed(active: bool)
signal potion_requested

const RING = preload("res://hud_ring.gd")
const ROUND_BUTTON = preload("res://hud_round_button.gd")
const MINIMAP = preload("res://hud_minimap.gd")
const WORLD = preload("res://hud_world.gd")
const VIGNETTE = preload("res://hud_vignette.gdshader")
const AUDIO = preload("res://audio_settings.gd")
const FEEDBACK = preload("res://feedback_settings.gd")
const UI_SFX = preload("res://ui_sfx.gd")
const TOP := [
	["gift", "活动"], ["badge", "赛季"], ["banner", "行会"], ["helm", "角色"],
	["shop", "商城"], ["bag", "背包"], ["grid", "菜单"]
]
const SIDE := [
	["flag", "任务"], ["horn", "组队"], ["people", "社交"], ["mail", "邮件"], ["gear", "设置"]
]
const VOLUME_HOLD_DELAY := 0.45
const VOLUME_REPEAT_INTERVAL := 0.12
const SKILL_ART := "res://skill_%s.webp"
const CENTER := HORIZONTAL_ALIGNMENT_CENTER
const SIDE_NOTCH := 44.0

# The preview and every playable mode share these nodes and layout.
var live := false
var auto_available := false
var potion_available := false
var hero_name: Label
var hero_level: Label
var hero_hp: HudMeter
var resource_bar: HudMeter
var experience: HudMeter
var rating: Label
var attributes_text: Array[Label] = []
var effects_text: Array[Label] = []
var enemy_title: Label
var enemy_rank: Label
var enemy_class: Label
var enemy_phase: Label
var elite_hp: HudMeter
var radar := MINIMAP.new()
var map_text: Label
var objectives: Array[Label] = []
var objective_names: Array[Label] = []
var shortcuts: Dictionary[String,Button] = {}
var strike: Button
var channels: Array[Label] = []
var messages: Array[Label] = []
var clock_text: Label
var link_text: Label
var upgraded := true
var _gear: Button
var telegraph: MeshInstance3D
var camera: Camera3D
var portrait: Texture2D
var notch_left := false
var notch_right := false
var show_components := false
var hold_sample := false

var _chrome: Control
var _top: Control
var _identity: Control
var _target: Control
var _nav: Control
var _map: Control
var _journal: Control
var _task: Button
var _tasks: Control
var _task_arrow: Control
var _rail: Control
var _stick: Control
var _thumb: Control
var _actions: Control
var _map_button: Button
var _menu_button: Button
var _aim: Button
var _auto: Button
var _auto_state: Label
var _auto_server := false
var _potion: Button
var _potion_count: Label
var _skill_state: Dictionary[String, Dictionary] = {}
var _chat: Control
var _chat_body: Control
var _chat_arrow: Control
var _reward: Control
var _network: Control
var _world: Control
var _vignette: ShaderMaterial
var _danger_banner: Panel
var _scrim: ColorRect
var _modal: Panel
var _modal_title: Label
var _modal_body: Label
var _audio_panel: Control
var _audio_label: Label
var _audio_minus: Button
var _audio_plus: Button
var _audio_mute: Button
var _ui_label: Label
var _ui_minus: Button
var _ui_plus: Button
var _ui_mute: Button
var _ambience_label: Label
var _ambience_minus: Button
var _ambience_plus: Button
var _ambience_mute: Button
var _music_label: Label
var _music_minus: Button
var _music_plus: Button
var _music_mute: Button
var _flash_toggle: Button
var _shake_toggle: Button
var _repeat_timer: Timer
var _repeat_control: Button
var _repeat_count := 0
var _suppress_volume_press := false
var _audio_volume := AUDIO.DEFAULT_VOLUME
var _audio_muted := false
var _ui_volume := AUDIO.DEFAULT_UI_VOLUME
var _ui_muted := false
var _ambience_volume := AUDIO.DEFAULT_AMBIENCE_VOLUME
var _ambience_muted := false
var _music_volume := AUDIO.DEFAULT_MUSIC_VOLUME
var _music_muted := false
var _reduce_flash := FEEDBACK.DEFAULT_REDUCE_FLASH
var _screen_shake := FEEDBACK.DEFAULT_SCREEN_SHAKE
var _defaults: Button
var _close: Button
var _previous_focus: Control
var _hud_buttons: Array[Node]
var _touch_buttons: Dictionary[int, Button] = {}
var _move_finger := -1
var _stick_vector := Vector2.ZERO


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_IGNORE
	build_theme()
	var settings: Dictionary = AUDIO.load_values()
	_audio_volume = float(settings.get("sfx_volume", AUDIO.DEFAULT_VOLUME))
	_audio_muted = bool(settings.get("sfx_muted", false))
	_ui_volume = float(settings.get("ui_volume", AUDIO.DEFAULT_UI_VOLUME))
	_ui_muted = bool(settings.get("ui_muted", false))
	_ambience_volume = float(settings.get("ambience_volume", AUDIO.DEFAULT_AMBIENCE_VOLUME))
	_ambience_muted = bool(settings.get("ambience_muted", false))
	_music_volume = float(settings.get("music_volume", AUDIO.DEFAULT_MUSIC_VOLUME))
	_music_muted = bool(settings.get("music_muted", false))
	var feedback: Dictionary = FEEDBACK.load_values()
	_reduce_flash = bool(feedback.get("reduce_flash", FEEDBACK.DEFAULT_REDUCE_FLASH))
	_screen_shake = bool(feedback.get("screen_shake", FEEDBACK.DEFAULT_SCREEN_SHAKE))
	ui_audio = UI_SFX.new()
	ui_audio.name = "UiSfx"
	add_child(ui_audio)
	var shade := ColorRect.new()
	_vignette = ShaderMaterial.new()
	_vignette.shader = VIGNETTE
	_apply_reduce_flash()
	shade.material = _vignette
	place(self, shade, Rect2(Vector2.ZERO, size))
	shade.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_world = WORLD.new()
	_world.live = live
	_world.camera = camera
	_world.telegraph = telegraph
	place(self, _world, Rect2(Vector2.ZERO, size))
	_world.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_chrome = group(self, size)
	_top = group(_chrome, Vector2(936, 114))
	build_header()
	build_left()
	build_combat()
	build_footer()
	build_danger_banner()
	_hud_buttons = _chrome.find_children("*", "Button", true, false)
	build_modal()
	reset_stick()
	resized.connect(layout)
	layout()
	set_process(not live and not hold_sample)
	if show_components:
		open_modal("角色", _menu_button)


func build_header() -> void:
	_identity = group(_top, Vector2(344, 101))
	plate(_identity, Rect2(42, 4, 156, 61), Color("#161615ca"), Color("#9c7a4daa"), 7)
	var portrait_ring := RING.new()
	portrait_ring.primary = true
	place(_identity, portrait_ring, Rect2(0, 0, 65, 65))
	round_art(_identity, Rect2(4, 4, 57, 57), portrait)
	symbol(_identity, Rect2(45, 49, 14, 16), "shield")
	hero_name = label(_identity, Rect2(71, 3, 86, 18), "守门人", 14, PAPER, HORIZONTAL_ALIGNMENT_LEFT, true)
	hero_level = label(_identity, Rect2(153, 4, 39, 18), "Lv. 28", 11, GOLD, HORIZONTAL_ALIGNMENT_RIGHT)
	hero_hp = gauge(_identity, Rect2(68, 24, 129, 11), 1, RED, "5,320 / 5,320")
	resource_bar = gauge(_identity, Rect2(68, 37, 129, 11), 1, BLUE, "820 / 820")
	experience = gauge(_identity, Rect2(68, 50, 129, 11), .436, XP_TINT, "EXP  43.6%", HORIZONTAL_ALIGNMENT_LEFT, 9)
	var attributes := plate(_identity, Rect2(203, 21, 141, 39), DARK, Color("#8f765399"))
	symbol(_identity, Rect2(209, 7, 18, 17), "auto")
	rating = label(_identity, Rect2(228, 3, 113, 22), "战力  12,840", 11, GOLD, HORIZONTAL_ALIGNMENT_LEFT, true)
	for i in range(4):
		var stat: Array = [["sword", "攻击  426"], ["shield", "防御  312"],
			["crit", "暴击  18%"], ["boot", "移速  106%"]][i]
		var position_in_panel := Vector2(7 + (i % 2) * 69, 3 + floori(i / 2.0) * 15)
		symbol(attributes, Rect2(position_in_panel, Vector2(13, 13)), stat[0])
		attributes_text.append(label(attributes, Rect2(position_in_panel + Vector2(17, -2), Vector2(52, 18)), stat[1], 9))
	var buff := plate(_identity, Rect2(0, 69, 198, 29), Color("#171914d9"), Color("#8a7047a8"), 8)
	var buffs := [
		["sword", "29:56", "#7b3b19"], ["shield", "29:55", "#244a82"], ["boot", "14:57", "#3e612f"],
		["plus", "29:58", "#456b32"], ["shield", "00:34", "#244a82"]
	]
	for i in range(buffs.size()):
		var state: Array = buffs[i]
		var x := 5 + i * 34
		plate(buff, Rect2(x, 0, 24, 24), Color(state[2]), BRASS, 6)
		symbol(buff, Rect2(x+2, 0, 20, 20), state[0], Color(state[2]).lightened(.68))
		effects_text.append(label(buff, Rect2(x-2, 17, 28, 12), state[1], 9, PAPER, CENTER))
	var effects := button(buff, Rect2(174, 0, 24, 29), "状态效果", true)
	symbol(effects, Rect2(3, 6, 18, 17), "chevron")
	effects.pressed.connect(open_modal.bind("状态效果", effects))

	_target = group(_top, Vector2(226, 45))
	plate(_target, Rect2(14, 2, 211, 35), Color("#1e1a16b8"), Color("#8c684146"), 6)
	enemy_rank = label(_target, Rect2(40, 0, 36, 20), "Lv. 30", 11, GOLD)
	enemy_title = label(_target, Rect2(79, 0, 70, 20), "蚀骨守林兽", 12, PAPER, CENTER, true)
	enemy_class = label(_target, Rect2(149, 0, 54, 20), "【精英】", 11, Color("#ff6f51"), CENTER, true)
	elite_hp = gauge(_target, Rect2(16, 21, 209, 14), .81, RED, "87,460 / 108,000")
	enemy_phase = label(_target, Rect2(200, 21, 21, 14), "×2", 10, GOLD, CENTER, true)
	symbol(_target, Rect2(-1, 0, 38, 38), "elite")

	_nav = group(_top, Vector2(244, 43))
	for i in range(TOP.size()):
		var entry: Array = TOP[i]
		var shortcut := build_shortcut(_nav, Rect2(i*35, 0, 34, 40), entry[0], entry[1], i == 0)
		if entry[0] == "grid":
			_menu_button = shortcut

	_map = group(_top, Vector2(103, 114))
	radar.live = live
	place(_map, radar, Rect2(4.5, 2, 94, 94))
	plate(_map, Rect2(45, -1, 13, 13), DARK, BRASS, 7)
	label(_map, Rect2(45, -1, 13, 13), "N", 10, PAPER, CENTER, true)
	_map_button = button(_map, Rect2(0, 94, 103, 18), "地图线路")
	map_text = label(_map_button, Rect2(4, 0, 84, 18), "灰烬古道  1 线", 10, PAPER, CENTER)
	symbol(_map_button, Rect2(84, 1, 14, 15), "chevron")
	_map_button.pressed.connect(open_modal.bind("地图线路", _map_button))


func build_shortcut(parent: Control, bounds: Rect2, glyph: String, caption: String,
		notification: bool) -> Button:
	var shortcut := button(parent, bounds, caption, true)
	var icon_size := 24.0 if bounds.size.y >= 40 else 20.0
	symbol(shortcut, Rect2((bounds.size.x-icon_size)/2, 0, icon_size, icon_size), glyph)
	label(shortcut, Rect2(0, icon_size-1, bounds.size.x, 15), caption, 10, PAPER, CENTER)
	if notification and not live:
		var dot := plate(shortcut, Rect2(bounds.size.x-11, 1, 9, 9), Color("#ca2c28"), Color("#ec846a"), 5)
		label(dot, Rect2(0, -1.5, 9, 12), "!", 8, PAPER, CENTER, true)
	shortcuts[glyph] = shortcut
	if glyph == "flag":
		shortcut.pressed.connect(func() -> void: _task.set_pressed(not _task.button_pressed))
	else:
		shortcut.pressed.connect(open_modal.bind(caption, shortcut))
	return shortcut


func build_left() -> void:
	_journal = group(_chrome, Vector2(156, 103))
	var heading := "守夜契约"
	var tasks := [
		["残月之下", "击败蚀骨守林兽  (0/1)"], ["清剿亡者", "消灭枯林尸鬼  (12/30)"]
	]
	_task = button(_journal, Rect2(0, 0, 156, 25), heading)
	_task.toggle_mode = true
	symbol(_task, Rect2(7, 3, 19, 19), "book")
	label(_task, Rect2(36, 0, 93, 24), heading, 12, GOLD)
	_task_arrow = symbol(_task, Rect2(135, 5, 15, 15), "chevron")
	_task_arrow.pivot_offset = _task_arrow.size * .5
	_tasks = plate(_journal, Rect2(0, 25, 156, 78), Color("#111714df"), Color("#8f7249b0"), 5)
	plate(_tasks, Rect2(0, 0, 156, 39), Color("#5d44262c"), Color("#cbad6d74"), 4)
	plate(_tasks, Rect2(1, 2, 1, 34), GOLD, Color.TRANSPARENT, 1)
	for i in range(2):
		var active := i == 0
		var y := i * 39
		symbol(_tasks, Rect2(6, y+4, 17, 17), "diamond", GOLD if active else Color("#aab7bb"))
		objective_names.append(label(_tasks, Rect2(27, y+2, 122, 19), tasks[i][0], 11, GOLD if active else PAPER,
			HORIZONTAL_ALIGNMENT_LEFT, true))
		objectives.append(label(_tasks, Rect2(27, y+19, 125, 17), tasks[i][1], 10))
	_task.toggled.connect(func(expanded: bool) -> void:
		_tasks.visible = expanded
		_task_arrow.rotation = 0.0 if expanded else -PI / 2.0)
	_task.set_pressed(true)

	_rail = plate(_chrome, Rect2(0, 0, 31, 174), Color("#171713e9"), BRASS, 14)
	for i in range(SIDE.size()):
		var entry: Array = SIDE[i]
		build_shortcut(_rail, Rect2(0, 2 + i*34, 31, 34), entry[0], entry[1], i == 3)

	_stick = symbol(_chrome, Rect2(0, 0, 111, 111), "stick")
	_thumb = symbol(_stick, Rect2(0, 0, 49, 49), "thumb")


func build_combat() -> void:
	_actions = group(_chrome, Vector2(248, 188))
	strike = round_button(Vector2(178, 134), 93, "普攻", "sword", true)
	if not live:
		strike.pressed.connect(preview_hit)
	make_skill(Vector2(125, 67), "slash", "割风", 12, .37)
	make_skill(Vector2(67, 101), "vortex", "踏影", 0, 0)
	make_skill(Vector2(30, 156), "flare", "地火", 0, 0)
	make_skill(Vector2(98, 156), "ice", "守石", 26, .22)
	_aim = round_button(Vector2(171, 23), 40, "锁定目标", "aim")
	_aim.toggle_mode = true
	_aim.set_pressed_no_signal(true)
	_aim.toggled.connect(update_target)
	_potion = round_button(Vector2(225, 23), 45, "治疗药剂", "potion")
	var count := plate(_potion, Rect2(24, 27, 19, 15), DARK, BRASS, 6)
	_potion_count = label(count, Rect2(0, -1, 19, 16), "23", 10, PAPER, CENTER, true)
	_potion.pressed.connect(func() -> void:
		if live:
			if potion_available:
				potion_requested.emit()
			return
		var remaining := maxi(0, _potion_count.text.to_int() - 1)
		_potion_count.text = str(remaining)
		_potion.disabled = remaining == 0)
	_auto = round_button(Vector2(225, 70), 39, "自动战斗", "auto")
	_auto.toggle_mode = true
	_auto_state = label(_auto, Rect2(1, 24, 37, 13), "自动", 9, PAPER, CENTER)
	_auto.toggled.connect(func(active: bool) -> void:
		_auto_state.text = "开启" if active else "自动"
		_auto_state.modulate = GREEN if active else Color.WHITE
		auto_changed.emit(active))
	var swap := round_button(Vector2(228, 174), 28, "切换目标", "cycle")
	if live:
		if not auto_available:
			_auto.disabled = true
			_auto.modulate = Color("#968c83")
		if not potion_available:
			_potion.disabled = true
			_potion.modulate = Color("#968c83")
			_potion_count.get_parent().hide()
	swap.pressed.connect(func() -> void: _aim.set_pressed(not _aim.button_pressed))


func set_danger(low_life: float, hurt: float = 0.0, dead := false) -> void:
	if _vignette == null:
		return
	var danger := clampf(low_life, 0.0, 1.0)
	_vignette.set_shader_parameter("low_life", danger)
	_vignette.set_shader_parameter("hurt", clampf(hurt, 0.0, 1.0))
	if _danger_banner != null:
		_danger_banner.visible = danger > 0.001 and not dead


func set_potions(remaining: int, ready: bool) -> void:
	_potion_count.text = str(remaining)
	_potion.disabled = remaining <= 0 or not ready
	_potion.modulate = Color("#968c83") if _potion.disabled else Color.WHITE


func sync_auto(active: bool) -> void:
	if active == _auto_server:
		return
	_auto_server = active
	_auto.set_pressed_no_signal(active)
	_auto_state.text = "开启" if active else "自动"
	_auto_state.modulate = GREEN if active else Color.WHITE


func round_button(center: Vector2, diameter: float, caption: String, glyph: String,
		primary := false) -> Button:
	var control := ROUND_BUTTON.new() as Button
	control.tooltip_text = caption
	control.accessibility_name = caption
	control.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	for state in ["normal", "hover", "pressed", "focus", "disabled"]:
		control.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	var extent := Vector2.ONE * diameter
	place(_actions, control, Rect2(center - extent/2, extent))
	control.mouse_filter = MOUSE_FILTER_STOP
	var ring := RING.new()
	ring.primary = primary
	place(control, ring, Rect2(Vector2.ZERO, extent))
	var art_path := SKILL_ART % glyph
	if ResourceLoader.exists(art_path):
		round_art(control, Rect2(Vector2.ONE * 3, extent - Vector2.ONE * 6), load(art_path))
	else:
		var icon_extent := extent * (.57 if glyph == "auto" else .74)
		var offset := (extent - icon_extent) / 2
		if glyph == "auto":
			offset.y -= 4
		symbol(control, Rect2(offset, icon_extent), glyph)
	var highlight := plate(control, Rect2(Vector2.ONE * 2, extent-Vector2.ONE * 4),
		Color.TRANSPARENT, Color.TRANSPARENT, 48)
	var rest := func() -> void:
		var active := control.has_focus() or control.is_pressed()
		highlight.add_theme_stylebox_override("panel",
			box(Color.TRANSPARENT, GOLD if active else Color.TRANSPARENT, 48, 2))
	control.mouse_entered.connect(func() -> void:
		highlight.add_theme_stylebox_override("panel", box(Color("#ffcf6e30"), GOLD, 48, 2)))
	control.mouse_exited.connect(rest)
	control.button_down.connect(func() -> void:
		highlight.add_theme_stylebox_override("panel", box(Color("#ffe09358"), PAPER, 48, 2)))
	control.button_up.connect(rest)
	control.focus_entered.connect(rest)
	control.focus_exited.connect(rest)
	control.toggled.connect(func(_active: bool) -> void: rest.call())
	control.pressed.connect(handle_ui_press.bind(control))
	return control


func make_skill(center: Vector2, glyph: String, caption: String, seconds: int, progress: float) -> void:
	var control := round_button(center, 58, caption, glyph)
	# Overlay only the cooldown arc so its leading edge remains visible above the skill art.
	var overlay := Control.new()
	place(control, overlay, Rect2(0, 0, 58, 58))
	var time_plate := plate(control, Rect2(12, 42, 34, 13), Color("#0b0c0bf2"), Color("#ab89569c"), 6)
	var time := label(time_plate, Rect2(0, -1, 34, 14), "", 10, PAPER, CENTER, true)
	_skill_state[glyph] = {"button": control, "duration": 8, "total": 0.0, "left": 0.0, "overlay": overlay, "time": time}
	overlay.draw.connect(func() -> void:
		var state := _skill_state[glyph]
		if state.left > 0:
			draw_cooldown(overlay, state.left / state.total))
	if live:
		time_plate.hide()
		return
	if seconds > 0:
		set_skill(glyph, float(seconds), progress)
	else:
		time_plate.hide()
	control.pressed.connect(func() -> void:
		if _skill_state[glyph].left <= 0:
			set_skill(glyph, _skill_state[glyph].duration, 1.0)
			preview_hit()
			set_process(true))


func preview_hit() -> void:
	_world.show_hit()
	_reward.show()


func draw_cooldown(overlay: Control, ratio: float) -> void:
	overlay.draw_arc(Vector2(29, 29), 25.5, -PI/2, -PI/2 + TAU * ratio, 56,
		Color("#ffcb67"), 2.3, true)


func set_skill(glyph: String, seconds: float, progress: float) -> void:
	var state := _skill_state[glyph]
	state.left = seconds
	state.total = seconds / progress
	update_skill_display(state)


func update_skill_display(state: Dictionary) -> void:
	(state.time.get_parent() as CanvasItem).visible = state.left > 0
	state.time.text = "%ds" % ceili(state.left)
	state.overlay.queue_redraw()


func _process(delta: float) -> void:
	var cooling := false
	for state in _skill_state.values():
		if state.left > 0:
			state.left = maxf(0, state.left - delta)
			update_skill_display(state)
			cooling = cooling or state.left > 0
	set_process(cooling)


func move_preview_player(offset: Vector3) -> void:
	_world.player_offset = offset
	_world.queue_redraw()


func update_target(selected: bool) -> void:
	_target.visible = selected
	_world.selected = selected
	_world.queue_redraw()


func show_gear() -> void:
	_gear.text = "模拟换装   %s   ⇄" % ("失落月脊" if upgraded else "苔铁叶矛")
	gear_changed.emit(upgraded)


func build_footer() -> void:
	_reward = plate(_chrome, Rect2(0, 0, 197, 21), Color("#211e13cc"), BRASS, 11)
	if live:
		_reward.size = Vector2(310,29)
	else:
		_gear = button(_reward, Rect2(0, -5, 197, 31), "切换装备外观")
		_gear.pressed.connect(func() -> void:
			upgraded = not upgraded
			show_gear())
		show_gear()

	_chat = group(_chrome, Vector2(389, 33))
	for i in range(2):
		var voice := i == 1
		var channel := button(_chat, Rect2(i*31, 0, 28, 33), "语音" if voice else "聊天")
		symbol(channel, Rect2(3, 5.5, 22, 22), "mic" if voice else "chat")
		channel.pressed.connect(open_modal.bind(channel.tooltip_text, channel))
	_chat_body = plate(_chat, Rect2(62, 0, 327, 33), Color("#181b15e0"), BRASS, 8)
	channels.append(label(_chat_body, Rect2(7, 1, 40, 15), "【世界】", 10, GOLD))
	messages.append(label(_chat_body, Rect2(47, 1, 242, 15), "烬歌：灰烬古道 1 线，旧月门外发现精英！", 10))
	channels.append(label(_chat_body, Rect2(7, 16, 40, 15), "【行会】", 10, GREEN))
	messages.append(label(_chat_body, Rect2(47, 16, 243, 15), "青岚：晚上 20:00 行会 BOSS，大家记得上线！", 10))
	var fold := button(_chat, Rect2(360, 0, 29, 33), "收起聊天")
	fold.toggle_mode = true
	_chat_arrow = symbol(fold, Rect2(6, 7, 17, 17), "chevron")
	_chat_arrow.pivot_offset = _chat_arrow.size/2
	_chat_arrow.rotation = PI
	fold.toggled.connect(func(collapsed: bool) -> void:
		_chat_body.visible = not collapsed
		_chat_arrow.rotation = 0.0 if collapsed else PI
		fold.tooltip_text = "展开聊天" if collapsed else "收起聊天"
		fold.accessibility_name = fold.tooltip_text)

	_network = group(_chrome, Vector2(154, 16))
	symbol(_network, Rect2(0, 0, 16, 16), "signal", PAPER)
	symbol(_network, Rect2(24, 0, 15, 16), "wifi", PAPER)
	clock_text = label(_network, Rect2(46, -1, 33, 18), "10:24", 10)
	symbol(_network, Rect2(79, 0, 20, 16), "battery", PAPER)
	symbol(_network, Rect2(108, 0, 12, 16), "signal", GREEN)
	link_text = label(_network, Rect2(123, -1, 30, 18), "58ms", 10, GREEN)


func build_danger_banner() -> void:
	_danger_banner = plate(_chrome, Rect2(0, 0, 132, 26), Color("#2a1114e6"), Color("#e0604c"), 6)
	_danger_banner.mouse_filter = MOUSE_FILTER_IGNORE
	_danger_banner.visible = false
	var caption := label(_danger_banner, Rect2(0, 0, 132, 26), "生命垂危", 13, PAPER, CENTER, true)
	caption.mouse_filter = MOUSE_FILTER_IGNORE


func build_modal() -> void:
	_scrim = ColorRect.new()
	_scrim.color = Color("#0a0b08c5")
	_scrim.z_index = 20
	add_child(_scrim)
	_scrim.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_scrim.mouse_filter = MOUSE_FILTER_STOP
	_scrim.hide()
	_modal = plate(self, Rect2(0, 0, 340, 374), Color("#1d1b15"), GOLD, 12)
	_modal.mouse_filter = MOUSE_FILTER_STOP
	_modal.z_index = 21
	_modal_title = label(_modal, Rect2(16, 12, 308, 31), "", 18, GOLD, CENTER, true)
	_modal_body = label(_modal, Rect2(20, 45, 300, 57), "", 13, PAPER, CENTER)
	_modal_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_audio_panel = group(_modal, Vector2(340, 374))
	_audio_minus = button(_audio_panel, Rect2(20, 48, 42, 36), "减小音效")
	_audio_minus.text = "−"
	_audio_label = label(_audio_panel, Rect2(66, 48, 132, 36), "音效 80%", 13, PAPER, CENTER, true)
	_audio_plus = button(_audio_panel, Rect2(202, 48, 42, 36), "增大音效")
	_audio_plus.text = "+"
	_audio_mute = button(_audio_panel, Rect2(250, 48, 70, 36), "静音")
	_audio_mute.text = "静音"
	_ui_minus = button(_audio_panel, Rect2(20, 92, 42, 36), "减小界面音量")
	_ui_minus.text = "−"
	_ui_label = label(_audio_panel, Rect2(66, 92, 132, 36), "界面 80%", 13, PAPER, CENTER, true)
	_ui_plus = button(_audio_panel, Rect2(202, 92, 42, 36), "增大界面音量")
	_ui_plus.text = "+"
	_ui_mute = button(_audio_panel, Rect2(250, 92, 70, 36), "界面静音")
	_ui_mute.text = "静音"
	_ambience_minus = button(_audio_panel, Rect2(20, 136, 42, 36), "减小环境音量")
	_ambience_minus.text = "−"
	_ambience_label = label(_audio_panel, Rect2(66, 136, 132, 36), "环境 80%", 13, PAPER, CENTER, true)
	_ambience_plus = button(_audio_panel, Rect2(202, 136, 42, 36), "增大环境音量")
	_ambience_plus.text = "+"
	_ambience_mute = button(_audio_panel, Rect2(250, 136, 70, 36), "环境静音")
	_ambience_mute.text = "静音"
	_music_minus = button(_audio_panel, Rect2(20, 180, 42, 36), "减小音乐音量")
	_music_minus.text = "−"
	_music_label = label(_audio_panel, Rect2(66, 180, 132, 36), "音乐 80%", 13, PAPER, CENTER, true)
	_music_plus = button(_audio_panel, Rect2(202, 180, 42, 36), "增大音乐音量")
	_music_plus.text = "+"
	_music_mute = button(_audio_panel, Rect2(250, 180, 70, 36), "音乐静音")
	_music_mute.text = "静音"
	_flash_toggle = button(_audio_panel, Rect2(20, 224, 300, 34), "降低闪光")
	_flash_toggle.text = "降低闪光：关闭"
	_shake_toggle = button(_audio_panel, Rect2(20, 262, 300, 34), "屏幕震动")
	_shake_toggle.text = "屏幕震动：开启"
	label(_audio_panel, Rect2(20, 298, 300, 18), "音量与无障碍选项 · 修改后立即保存", 9, PAPER, CENTER)
	_repeat_timer = Timer.new()
	_repeat_timer.one_shot = true
	add_child(_repeat_timer)
	_repeat_timer.timeout.connect(_repeat_volume_step)
	_audio_minus.pressed.connect(_on_volume_pressed.bind(_audio_minus))
	_audio_plus.pressed.connect(_on_volume_pressed.bind(_audio_plus))
	_audio_mute.pressed.connect(_toggle_audio_mute)
	_ui_minus.pressed.connect(_on_volume_pressed.bind(_ui_minus))
	_ui_plus.pressed.connect(_on_volume_pressed.bind(_ui_plus))
	_ui_mute.pressed.connect(_toggle_ui_mute)
	_ambience_minus.pressed.connect(_on_volume_pressed.bind(_ambience_minus))
	_ambience_plus.pressed.connect(_on_volume_pressed.bind(_ambience_plus))
	_ambience_mute.pressed.connect(_toggle_ambience_mute)
	_music_minus.pressed.connect(_on_volume_pressed.bind(_music_minus))
	_music_plus.pressed.connect(_on_volume_pressed.bind(_music_plus))
	_music_mute.pressed.connect(_toggle_music_mute)
	for control: Button in [_audio_minus, _audio_plus, _ui_minus, _ui_plus,
			_ambience_minus, _ambience_plus, _music_minus, _music_plus]:
		control.button_down.connect(_begin_volume_hold.bind(control))
		control.button_up.connect(_end_volume_hold.bind(control))
	_flash_toggle.pressed.connect(_toggle_reduce_flash)
	_shake_toggle.pressed.connect(_toggle_screen_shake)
	_audio_panel.hide()
	_defaults = button(_modal, Rect2(20, 326, 142, 36), "恢复默认")
	_defaults.text = "恢复默认"
	_defaults.pressed.connect(_reset_defaults)
	_close = button(_modal, Rect2(178, 326, 142, 36), "返回世界")
	_close.text = "返回世界"
	_close.pressed.connect(close_modal)
	_close.focus_neighbor_top = NodePath(".")
	_close.focus_neighbor_bottom = NodePath(".")
	_close.focus_neighbor_left = NodePath(".")
	_close.focus_neighbor_right = NodePath(".")
	_close.focus_next = NodePath(".")
	_close.focus_previous = NodePath(".")
	_modal.hide()
	_refresh_audio()


func handle_ui_press(control: Button) -> void:
	if control == _close:
		return
	super.handle_ui_press(control)


func _change_audio(delta: float) -> void:
	_audio_volume = clampf(snappedf(_audio_volume + delta, 0.05), 0.0, 1.0)
	_apply_audio()


func _toggle_audio_mute() -> void:
	_audio_muted = not _audio_muted
	_apply_audio()


func _change_ui_audio(delta: float) -> void:
	_ui_volume = clampf(snappedf(_ui_volume + delta, 0.05), 0.0, 1.0)
	_apply_audio()


func _toggle_ui_mute() -> void:
	_ui_muted = not _ui_muted
	_apply_audio()


func _change_ambience(delta: float) -> void:
	_ambience_volume = clampf(snappedf(_ambience_volume + delta, 0.05), 0.0, 1.0)
	_apply_audio()


func _toggle_ambience_mute() -> void:
	_ambience_muted = not _ambience_muted
	_apply_audio()


func _change_music(delta: float) -> void:
	_music_volume = clampf(snappedf(_music_volume + delta, 0.05), 0.0, 1.0)
	_apply_audio()


func _toggle_music_mute() -> void:
	_music_muted = not _music_muted
	_apply_audio()


func _toggle_reduce_flash() -> void:
	_reduce_flash = not _reduce_flash
	FEEDBACK.save_values(_reduce_flash, _screen_shake)
	_apply_reduce_flash()
	_refresh_audio()


func _toggle_screen_shake() -> void:
	_screen_shake = not _screen_shake
	FEEDBACK.save_values(_reduce_flash, _screen_shake)
	_refresh_audio()


func _reset_defaults() -> void:
	_cancel_volume_hold()
	_audio_volume = AUDIO.DEFAULT_VOLUME
	_audio_muted = false
	_ui_volume = AUDIO.DEFAULT_UI_VOLUME
	_ui_muted = false
	_ambience_volume = AUDIO.DEFAULT_AMBIENCE_VOLUME
	_ambience_muted = false
	_music_volume = AUDIO.DEFAULT_MUSIC_VOLUME
	_music_muted = false
	_reduce_flash = FEEDBACK.DEFAULT_REDUCE_FLASH
	_screen_shake = FEEDBACK.DEFAULT_SCREEN_SHAKE
	FEEDBACK.save_values(_reduce_flash, _screen_shake)
	_apply_reduce_flash()
	_apply_audio()


func _apply_reduce_flash() -> void:
	if _vignette != null:
		_vignette.set_shader_parameter("reduce_flash", 1.0 if _reduce_flash else 0.0)


func _step_volume(control: Button) -> void:
	match control:
		_audio_minus: _change_audio(-AUDIO.STEP)
		_audio_plus: _change_audio(AUDIO.STEP)
		_ui_minus: _change_ui_audio(-AUDIO.STEP)
		_ui_plus: _change_ui_audio(AUDIO.STEP)
		_ambience_minus: _change_ambience(-AUDIO.STEP)
		_ambience_plus: _change_ambience(AUDIO.STEP)
		_music_minus: _change_music(-AUDIO.STEP)
		_music_plus: _change_music(AUDIO.STEP)


func _on_volume_pressed(control: Button) -> void:
	if _suppress_volume_press:
		_suppress_volume_press = false
		return
	_step_volume(control)


func _begin_volume_hold(control: Button) -> void:
	_suppress_volume_press = false
	_repeat_count = 0
	_repeat_control = control
	_repeat_timer.wait_time = VOLUME_HOLD_DELAY
	_repeat_timer.start()


func _end_volume_hold(control: Button) -> void:
	if _repeat_control == control:
		_repeat_control = null
		_repeat_timer.stop()
	if _repeat_count > 0:
		_suppress_volume_press = true
		_repeat_count = 0


func _repeat_volume_step() -> void:
	if _repeat_control == null or not _audio_panel.visible or _repeat_control.disabled:
		_repeat_timer.stop()
		return
	_repeat_count += 1
	_step_volume(_repeat_control)
	if _repeat_control == null or _repeat_control.disabled or not _audio_panel.visible:
		_repeat_timer.stop()
		return
	_repeat_timer.wait_time = VOLUME_REPEAT_INTERVAL
	_repeat_timer.start()


func _cancel_volume_hold() -> void:
	if _repeat_timer != null:
		_repeat_timer.stop()
	_repeat_control = null
	_repeat_count = 0
	_suppress_volume_press = false


func _apply_audio() -> void:
	AUDIO.apply_to_bus(_audio_volume, _audio_muted)
	AUDIO.apply_to_bus(_ui_volume, _ui_muted, "UI")
	AUDIO.apply_to_bus(_ambience_volume, _ambience_muted, "Ambience")
	AUDIO.apply_to_bus(_music_volume, _music_muted, "Music")
	AUDIO.save_values(_audio_volume, _audio_muted, _ui_volume, _ui_muted,
		_ambience_volume, _ambience_muted, _music_volume, _music_muted)
	_refresh_audio()


func _refresh_audio() -> void:
	if _audio_label == null:
		return
	_refresh_channel(_audio_label, _audio_mute, _audio_minus, _audio_plus, _audio_volume, _audio_muted, "音效")
	_refresh_channel(_ui_label, _ui_mute, _ui_minus, _ui_plus, _ui_volume, _ui_muted, "界面")
	_refresh_channel(_ambience_label, _ambience_mute, _ambience_minus, _ambience_plus,
		_ambience_volume, _ambience_muted, "环境")
	_refresh_channel(_music_label, _music_mute, _music_minus, _music_plus,
		_music_volume, _music_muted, "音乐")
	if _flash_toggle != null:
		_flash_toggle.text = "降低闪光：%s" % ("开启" if _reduce_flash else "关闭")
		_flash_toggle.accessibility_name = "降低闪光" + ("，已开启" if _reduce_flash else "，已关闭")
	if _shake_toggle != null:
		_shake_toggle.text = "屏幕震动：%s" % ("开启" if _screen_shake else "关闭")
		_shake_toggle.accessibility_name = "屏幕震动" + ("，已开启" if _screen_shake else "，已关闭")


func _refresh_channel(caption: Label, mute: Button, minus: Button, plus: Button,
		volume: float, muted: bool, prefix: String) -> void:
	caption.text = "已静音" if muted else "%s %d%%" % [prefix, roundi(volume * 100)]
	mute.text = "取消静音" if muted else "静音"
	mute.accessibility_name = mute.text
	minus.disabled = volume <= 0.001
	plus.disabled = volume >= 0.999
	minus.modulate = Color("#968c83") if minus.disabled else Color.WHITE
	plus.modulate = Color("#968c83") if plus.disabled else Color.WHITE


func open_modal(section: String, source: Button) -> void:
	show_modal(section,source)


func show_modal(section: String, source: Button) -> void:
	_cancel_volume_hold()
	reset_touch_buttons()
	_previous_focus = source
	_modal_title.text = section
	_audio_panel.visible = section == "设置"
	_modal_body.visible = not _audio_panel.visible
	if _audio_panel.visible:
		_refresh_audio()
	match section:
		"角色": _modal_body.text = "守门人 · Lv. 28\n战力 12,840     生命 5,320 / 5,320"
		"背包": _modal_body.text = "月脉晶 ×1" + "     治疗药剂 ×" + _potion_count.text
		"地图线路": _modal_body.text = "灰烬古道 · 1 线"
		"状态效果": _modal_body.text = "强攻、护盾、迅步、复苏、战备"
		"聊天": _modal_body.text = "世界 · 行会"
		_: _modal_body.text = "预览入口"
	reset_stick()
	_chrome.focus_behavior_recursive = FOCUS_BEHAVIOR_DISABLED
	_chrome.mouse_behavior_recursive = MOUSE_BEHAVIOR_DISABLED
	_actions.hide()
	_scrim.show()
	_modal.show()
	_configure_modal_focus(_audio_panel.visible)
	if _audio_panel.visible:
		_audio_minus.grab_focus()
	else:
		_close.grab_focus()


func _configure_modal_focus(settings: bool) -> void:
	var order: Array[Button] = [_close]
	if settings:
		order = [_audio_minus, _audio_plus, _audio_mute, _ui_minus, _ui_plus, _ui_mute,
			_ambience_minus, _ambience_plus, _ambience_mute, _music_minus, _music_plus, _music_mute,
			_flash_toggle, _shake_toggle, _defaults, _close]
	for index in order.size():
		var control := order[index]
		control.focus_next = _focus_path(control, order[(index + 1) % order.size()])
		control.focus_previous = _focus_path(control, order[(index - 1 + order.size()) % order.size()])
		_focus_side(control, "left", control)
		_focus_side(control, "right", control)
		_focus_side(control, "top", control)
		_focus_side(control, "bottom", control)
	if not settings:
		return
	var rows: Array = [
		[_audio_minus, _audio_plus, _audio_mute],
		[_ui_minus, _ui_plus, _ui_mute],
		[_ambience_minus, _ambience_plus, _ambience_mute],
		[_music_minus, _music_plus, _music_mute],
	]
	for row_variant: Variant in rows:
		var row: Array = row_variant
		for index in row.size():
			var control: Button = row[index] as Button
			_focus_side(control, "left", row[(index - 1 + row.size()) % row.size()] as Button)
			_focus_side(control, "right", row[(index + 1) % row.size()] as Button)
	for row_index in rows.size():
		var row: Array = rows[row_index]
		for column in 3:
			var control: Button = row[column] as Button
			var above: Button = control if row_index == 0 else rows[row_index - 1][column] as Button
			var below: Button = _flash_toggle if row_index + 1 >= rows.size() else rows[row_index + 1][column] as Button
			_focus_side(control, "top", above)
			_focus_side(control, "bottom", below)
	_focus_side(_flash_toggle, "top", _music_plus)
	_focus_side(_flash_toggle, "bottom", _shake_toggle)
	_focus_side(_shake_toggle, "top", _flash_toggle)
	_focus_side(_shake_toggle, "bottom", _defaults)
	_focus_side(_defaults, "top", _shake_toggle)
	_focus_side(_defaults, "right", _close)
	_focus_side(_close, "top", _shake_toggle)
	_focus_side(_close, "left", _defaults)


func _focus_side(control: Button, side: String, target: Control) -> void:
	control.set("focus_neighbor_" + side, _focus_path(control, target))


func _focus_path(control: Control, target: Control) -> NodePath:
	return NodePath(".") if target == control else control.get_path_to(target)


func close_modal() -> void:
	_cancel_volume_hold()
	reset_touch_buttons()
	if _modal.visible and ui_audio != null:
		ui_audio.play("cancel")
	_audio_panel.hide()
	_modal.hide()
	_scrim.hide()
	_actions.show()
	_chrome.focus_behavior_recursive = FOCUS_BEHAVIOR_INHERITED
	_chrome.mouse_behavior_recursive = MOUSE_BEHAVIOR_INHERITED
	if is_instance_valid(_previous_focus):
		_previous_focus.grab_focus()


func safe_frame() -> Rect2:
	var frame := Rect2(Vector2.ZERO, size)
	if OS.has_feature("mobile"):
		var window := get_window()
		var display_rect := Rect2i(window.position, window.size)
		var usable := display_rect.intersection(DisplayServer.get_display_safe_area())
		if usable.has_area():
			var pixels_to_units := size / Vector2(window.size)
			frame = Rect2(Vector2(usable.position - window.position) * pixels_to_units,
				Vector2(usable.size) * pixels_to_units)
	if notch_left:
		frame.position.x += SIDE_NOTCH
		frame.size.x -= SIDE_NOTCH
	if notch_right:
		frame.size.x -= SIDE_NOTCH
	return frame.grow(-12)


func layout() -> void:
	reset_touch_buttons()
	var safe := safe_frame()
	_chrome.size = size
	var scale_top := minf(1.0, safe.size.x / 936)
	_top.scale = Vector2.ONE * scale_top
	_top.position = safe.position
	_top.size.x = safe.size.x / scale_top
	_identity.position = Vector2.ZERO
	_map.position = Vector2(_top.size.x - _map.size.x, 0)
	_nav.position = Vector2(_map.position.x - _nav.size.x - 1, 0)
	_target.position = Vector2((_top.size.x-_target.size.x)/2,2)
	_danger_banner.position = Vector2(safe.get_center().x - _danger_banner.size.x/2, safe.position.y + 52 * scale_top)
	_journal.position = safe.position + Vector2(0, 104)
	_rail.position = safe.position + Vector2(0, 215)
	_stick.position = Vector2(safe.position.x + 50, safe.end.y - 162)
	_actions.position = Vector2(safe.end.x - _actions.size.x, safe.end.y - 222)
	_chat.position = Vector2(safe.get_center().x - _chat.size.x/2, safe.end.y - _chat.size.y - 2)
	_reward.position = Vector2(safe.get_center().x - _reward.size.x/2, _chat.position.y - (34 if live else 30))
	_network.position = Vector2(safe.position.x + 6, safe.end.y - 18)
	_modal.position = safe.get_center() - _modal.size / 2
	reset_stick()


func _input(event: InputEvent) -> void:
	if _modal == null:
		return
	if event is InputEventScreenTouch:
		handle_touch(event)
		return
	if event is InputEventScreenDrag:
		if event.index == _move_finger:
			move_stick(event.position)
			get_viewport().set_input_as_handled()
		return
	if _modal.visible:
		if event.is_action_pressed("ui_cancel"):
			close_modal()
			get_viewport().set_input_as_handled()
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed and _move_finger == -1 and in_stick(event.position):
			_move_finger = -2
			move_stick(event.position)
		elif not event.pressed and _move_finger == -2:
			reset_stick()
		else:
			return
	elif event is InputEventMouseMotion and _move_finger == -2:
		move_stick(event.position)
	else:
		return
	get_viewport().set_input_as_handled()


func handle_touch(touch: InputEventScreenTouch) -> void:
	route_pointer(touch.index,touch.position,touch.pressed,touch.canceled)
	get_viewport().set_input_as_handled()


func route_pointer(id: int, point: Vector2, pressed: bool, canceled := false) -> void:
	if canceled or not pressed:
		if id == _move_finger:
			reset_stick()
		if _touch_buttons.has(id):
			var held: Button = _touch_buttons[id]
			_touch_buttons.erase(id)
			held.button_up.emit()
			if not canceled and touch_inside(held, point):
				if held.toggle_mode:
					held.button_pressed = not held.button_pressed
				held.pressed.emit()
	elif not _modal.visible and _move_finger == -1 and in_stick(point):
		_move_finger = id
		move_stick(point)
	else:
		var available: Array = _hud_buttons
		if _modal.visible:
			available = [_close]
			if _audio_panel.visible:
				available = [_audio_minus, _audio_plus, _audio_mute,
					_ui_minus, _ui_plus, _ui_mute,
					_ambience_minus, _ambience_plus, _ambience_mute,
					_music_minus, _music_plus, _music_mute,
					_flash_toggle, _shake_toggle, _defaults, _close]
		var unavailable := false
		var claimed := false
		for node in available:
			var candidate := node as Button
			if candidate == null or candidate in _touch_buttons.values():
				continue
			if candidate.disabled:
				unavailable = unavailable or touch_geometry(candidate, point)
			elif touch_inside(candidate, point):
				_touch_buttons[id] = candidate
				candidate.button_down.emit()
				claimed = true
				break
		if not claimed and unavailable and ui_audio != null:
			ui_audio.play("cancel")


func touch_inside(control: Button, position_on_screen: Vector2) -> bool:
	if control == null or control.disabled:
		return false
	return touch_geometry(control, position_on_screen)


func touch_geometry(control: Button, position_on_screen: Vector2) -> bool:
	if control == null or not control.is_visible_in_tree():
		return false
	var point := control.get_global_transform().affine_inverse() * position_on_screen
	if control.get_script() == ROUND_BUTTON:
		return control.contains_point(point)
	return Rect2(Vector2.ZERO, control.size).has_point(point)


func reset_touch_buttons() -> void:
	for held in _touch_buttons.values():
		held.button_up.emit()
	_touch_buttons.clear()


func in_stick(point: Vector2) -> bool:
	return point.distance_squared_to(_stick.get_global_rect().get_center()) < pow(_stick.size.x/2, 2)


func move_stick(point: Vector2) -> void:
	_stick_vector = ((point - _stick.get_global_rect().get_center()) / 40).limit_length()
	_thumb.position = (_stick.size - _thumb.size) / 2 + _stick_vector * 27


func reset_stick() -> void:
	_move_finger = -1
	_stick_vector = Vector2.ZERO
	_thumb.position = (_stick.size - _thumb.size) / 2


func _notification(what: int) -> void:
	if _thumb and what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_WM_WINDOW_FOCUS_OUT,
			NOTIFICATION_APPLICATION_PAUSED]:
		reset_touch_buttons()
		reset_stick()
	elif _thumb and what == NOTIFICATION_APPLICATION_RESUMED:
		layout()


func replay() -> void:
	await get_tree().create_timer(.30).timeout
	_task.set_pressed(false)
	await get_tree().create_timer(.28).timeout
	move_stick(_stick.get_global_rect().get_center() + Vector2(29, -24))
	await get_tree().create_timer(.40).timeout
	reset_stick()
	_task.set_pressed(true)
	await get_tree().create_timer(.22).timeout
	open_modal("角色", _menu_button)
	await get_tree().create_timer(.56).timeout
	close_modal()


func layout_errors() -> Array[String]:
	var display_area := Rect2(Vector2.ZERO, size)
	var safe := safe_frame()
	var failures: Array[String] = []
	for element in [_journal, _rail, _stick, _actions, _chat, _reward, _network, _modal]:
		if not safe.grow(.1).encloses(element.get_global_rect()):
			failures.append("Component %s outside safe bounds" % element)
	for element in [_identity, _target, _nav, _map]:
		var bounds: Rect2 = element.get_global_rect()
		if not display_area.encloses(bounds) or bounds.position.x < safe.position.x - .1 				or bounds.end.x > safe.end.x + .1:
			failures.append("Header component %s outside safe bounds" % element)
	var separate := [
		[_identity, _target], [_target, _nav], [_nav, _map], [_rail, _stick], [_journal, _stick],
		[_chat, _actions], [_chat, _stick], [_reward, _actions], [_network, _chat]
	]
	for pair in separate:
		if pair[0].get_global_rect().intersects(pair[1].get_global_rect()):
			failures.append("Overlapping HUD groups %s" % str(pair))
	var controls := _actions.find_children("*", "Button", false, false)
	for index in range(controls.size()):
		var first: Rect2 = controls[index].get_global_rect()
		for other in range(index+1, controls.size()):
			var second: Rect2 = controls[other].get_global_rect()
			if first.get_center().distance_to(second.get_center()) < (first.size.x + second.size.x) / 2:
				failures.append("Overlapping actions %s and %s" %
					[controls[index].tooltip_text, controls[other].tooltip_text])

	var center := safe.get_center().x
	for element: Control in [_target,_chat,_reward]:
		if absf(element.get_global_rect().get_center().x-center)>.1:
			failures.append("Off-center HUD group %s" % element)
	for element: Control in [_identity,_journal,_rail]:
		if absf(element.get_global_rect().position.x-safe.position.x)>.1:
			failures.append("Inconsistent HUD left edge %s" % element)
	if absf(radar.get_global_rect().get_center().x-_map_button.get_global_rect().get_center().x)>.1:
		failures.append("Radar and map caption have different center lines")
	if _stick.size.x!=111 or strike.size.x!=93 or _skill_state.size()!=4 or shortcuts.size()!=12:
		failures.append("Missing Nightfall controls or unexpected touch sizes")
	for entry in _skill_state.values():
		if entry.button.size.x!=58:
			failures.append("Skill touch size changed")
	for node in _chat.get_children():
		if node is Button and node.size.y!=_chat_body.size.y:
			failures.append("Chat row has unequal heights")
	return failures


func check_preview() -> void:
	await get_tree().process_frame
	var failures := layout_errors()
	var previous := upgraded
	var gear_touch := InputEventScreenTouch.new()
	gear_touch.index = 5
	gear_touch.position = _gear.get_global_rect().get_center()
	for expected in [not previous, previous]:
		gear_touch.pressed = true
		_input(gear_touch)
		gear_touch.pressed = false
		_input(gear_touch)
		if upgraded != expected:
			failures.append("Gear preview tap did not swap equipment")
	var finger := InputEventScreenTouch.new()
	finger.position = _stick.get_global_rect().get_center() + Vector2(29, 12)
	finger.index = 4
	finger.pressed = true
	_input(finger)
	var other := InputEventScreenTouch.new()
	other.index = 7
	other.position = _potion.get_global_rect().get_center()
	other.pressed = true
	_input(other)
	other.pressed = false
	_input(other)
	if _potion_count.text != "22":
		failures.append("A second finger could not activate a combat button")
	other.pressed = true
	_input(other)
	other.pressed = false
	other.canceled = true
	_input(other)
	if _potion_count.text != "22":
		failures.append("A canceled combat press activated a button")
	if _move_finger != 4 or _stick_vector == Vector2.ZERO:
		failures.append("A second finger interrupted the stick")
	finger.canceled = true
	finger.pressed = false
	_input(finger)
	if _move_finger != -1 or _stick_vector != Vector2.ZERO:
		failures.append("Cancel did not release the stick")
	_task.set_pressed(false)
	if _tasks.visible:
		failures.append("The task list did not collapse")
	_task.set_pressed(true)
	_aim.set_pressed(false)
	if _target.visible or _world.selected or telegraph.visible:
		failures.append("Clearing the target kept a target indicator")
	_aim.set_pressed(true)
	if not telegraph.visible:
		failures.append("Reselecting the elite did not restore its warning")
	open_modal("设置", shortcuts.gear)
	await get_tree().process_frame
	if not _audio_panel.visible or _modal_body.visible or _modal_title.text != "设置" or _modal.position != safe_frame().get_center() - _modal.size / 2:
		failures.append("Preview settings entry did not open the settings panel")
	if get_viewport().gui_get_focus_owner() != _audio_minus:
		failures.append("Preview settings panel did not focus the SFX minus button")
	close_modal()
	await get_tree().process_frame
	if get_viewport().gui_get_focus_owner() != shortcuts.gear or _audio_panel.visible:
		failures.append("Closing preview settings did not restore the gear entry")
	open_modal("角色", _menu_button)
	await get_tree().process_frame
	if get_viewport().gui_get_focus_owner() != _close or _actions.visible:
		failures.append("Modal did not capture focus and disable actions")
	close_modal()
	await get_tree().process_frame
	if get_viewport().gui_get_focus_owner() != _menu_button or not _actions.visible:
		failures.append("Closing the modal did not restore the opener")
	for failure in failures:
		push_error(failure)
	if failures.is_empty():
		print("PASS Phase 2 HUD, logical size ", size, " safe ", safe_frame())
	get_tree().quit(0 if failures.is_empty() else 1)
