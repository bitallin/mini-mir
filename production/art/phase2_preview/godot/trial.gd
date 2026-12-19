extends Node

const MOTION = preload("res://trial_motion.gd")
const UI = preload("res://combat_bindings.gd")
const NIGHT = preload("res://nightfall.gd")
const SFX = preload("res://sfx.gd")
const AMBIENCE = preload("res://ambience.gd")
const MUSIC = preload("res://music.gd")
const FOOTSTEPS = preload("res://footsteps.gd")
const RESULT_HINTS := {
	"dodge": "闪避",
	"miss": "未命中",
	"denied": "无法执行",
	"far": "距离过远",
	"healthy": "无需治疗",
}
var motion := MOTION.new()
var ui: UI
var field: Node3D
var duo: Node3D
var classes := OS.has_environment("NIGHTFALL_CLASSES")
var spells: Node3D
var boss: Node3D
var career := OS.has_environment("NIGHTFALL_CAREER")
var socket := WebSocketPeer.new()
var wardrobe: NIGHT
var camera: Camera3D
var state: Dictionary = {}
var seq := 0
var auto_toggle := false
var potion_request := false
var next_send := 0
var input_tick := -1
var deadline := 0
var failed := false
var enemy_damage: Label
var damage_total := 0
var marker: Label
var beam: MeshInstance3D
var testing := false
var observer: Node
var sfx: Node
var ambience: Node
var music: Node
var footsteps: Node
var _camera_base := Vector3.ZERO
var _shake := 0.0
var _shake_phase := 0.0


func start(view: Camera3D, player: Node3D, stage: Node3D, canvas: CanvasLayer,
		gear: NIGHT, portrait: Texture2D, url: String) -> void:
	camera = view
	camera.size = 9.6
	camera.position += Vector3(.85,0,-.34)
	_camera_base = camera.position
	wardrobe = gear
	wardrobe.equip(false)
	if stage.find_child("Hound_*",true,false):
		field = preload("res://field_view.gd").new()
		stage.add_child(field)
		if classes:
			ui = preload("res://class_panel.gd").new()
			spells = preload("res://class_fx.gd").new()
			stage.add_child(spells)
		elif career:
			ui = preload("res://bag_panel.gd").new()
	if not ui:
		ui = UI.new()
	ui.camera = camera
	ui.notch_left = "--notch-left" in OS.get_cmdline_user_args()
	ui.notch_right = "--notch-right" in OS.get_cmdline_user_args()
	ui.portrait = portrait
	if field and not classes and not career and not OS.has_environment("NIGHTFALL_SEAT"):
		ui.auto_available = true
		ui.potion_available = true
	ui.auto_changed.connect(func(_active: bool) -> void: auto_toggle = true)
	ui.potion_requested.connect(func() -> void: potion_request = true)
	canvas.add_child(ui)
	if field and OS.has_environment("NIGHTFALL_SEAT"):
		get_window().title = "灰烬古道 · 双人试炼 · " + OS.get_environment("NIGHTFALL_SEAT")
		duo = preload("res://duo_view.gd").new()
		stage.add_child(duo)
		duo.bind(player,ui,get_parent().hero_shadow)
	if not motion.bind(player,stage,NIGHT.make_telegraph(stage)):
		push_error("Trial requires the articulated scene")
		get_tree().quit(2)
		return
	if classes:
		boss = preload("res://boss_view.gd").new()
		stage.add_child(boss)
		boss.bind(motion)
	if field:
		field.bind(stage,ui,get_parent().hero_shadow)
		motion.beast.hide()
	marker = ui.label(ui,Rect2(0,0,150,24),"◆ 失落月脊",14,ui.GOLD,HORIZONTAL_ALIGNMENT_CENTER,true)
	marker.hide()
	beam = MeshInstance3D.new()
	var shaft := CylinderMesh.new()
	shaft.top_radius = .012
	shaft.bottom_radius = .092
	shaft.height = 1.72
	beam.mesh = shaft
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = Color("#ffce64b0")
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	beam.material_override = material
	beam.position.y = .9
	motion.loot.add_child(beam)
	testing = "--check-trial" in OS.get_cmdline_user_args()
	if classes and testing:
		var args := OS.get_cmdline_user_args()
		if "--class-test=kit" in args or "--class-test=worn" in args:
			observer = preload("res://relic_check.gd").new()
		elif "--class-test=forge" in args or "--class-test=wallet" in args:
			observer = preload("res://forge_check.gd").new()
		else:
			observer = preload("res://class_check.gd").new()
	elif career and testing:
		observer = preload("res://career_check.gd").new()
	elif duo and (testing or OS.has_environment("NIGHTFALL_ASSIST")):
		observer = preload("res://duo_check.gd").new()
	elif testing:
		if field and "--auto-check" in OS.get_cmdline_user_args():
			observer = preload("res://field_auto_check.gd").new()
		elif field and "--potion-check" in OS.get_cmdline_user_args():
			observer = preload("res://field_potion_check.gd").new()
		elif field and "--loop-check" in OS.get_cmdline_user_args():
			observer = preload("res://field_loop_check.gd").new()
		elif field and "--takeover-check" in OS.get_cmdline_user_args():
			observer = preload("res://field_takeover_check.gd").new()
		elif field and "--danger-check" in OS.get_cmdline_user_args():
			observer = preload("res://field_danger_check.gd").new()
		elif field and "--settings-check" in OS.get_cmdline_user_args():
			observer = preload("res://field_settings_check.gd").new()
		elif field and "--footstep-check" in OS.get_cmdline_user_args():
			observer = preload("res://field_footstep_check.gd").new()
		elif field:
			observer = preload("res://field_check.gd").new()
		else:
			observer = preload("res://trial_check.gd").new()
	sfx = SFX.new()
	add_child(sfx)
	ambience = AMBIENCE.new()
	add_child(ambience)
	music = MUSIC.new()
	add_child(music)
	footsteps = FOOTSTEPS.new()
	add_child(footsteps)
	sfx.key_cue.connect(music.on_cue)
	if observer:
		add_child(observer)
	deadline = Time.get_ticks_msec()+15000
	if socket.connect_to_url(url) != OK:
		disconnected()


func disconnected() -> void:
	failed = true
	ui.available = false
	ui._chrome.show()
	ui.clear_input()
	ui.instruction.text = "试战连接已断开，请重新启动试战"
	if testing:
		push_error("Trial connection failed")
		get_tree().quit(1)


func _process(dt: float) -> void:
	if failed:
		return
	_update_camera_shake(dt)
	socket.poll()
	var now := Time.get_ticks_msec()
	if socket.get_ready_state()==WebSocketPeer.STATE_CLOSED:
		disconnected()
		return
	# Slow frames can queue several snapshots. Check for silence only after
	# consuming what poll() actually received, keeping the same 3 s deadline.
	if testing and now>deadline and socket.get_available_packet_count()>0:
		print("Late frame, buffered snapshots: ",socket.get_available_packet_count())
	while socket.get_available_packet_count() > 0:
		var data: Variant = JSON.parse_string(socket.get_packet().get_string_from_utf8())
		if not data is Dictionary or not data.has("Tick") or data.has("Field") != (field != null) or data.has("Mate") != (duo != null):
			disconnected()
			return
		receive(data)
		deadline = now + 3000
	if now>deadline:
		disconnected()
		return
	if state.is_empty():
		return
	if duo:
		duo.animate(self,dt)
	motion.pose(state,dt,duo.partner.hero.position if duo and duo.last_target != 0 and duo.last_target != state.Seat else null)
	if footsteps:
		footsteps.track("hero", motion.hero.position, int(state.get("HP", 0)) > 0)
		if duo and duo.partner.hero.get_parent().visible:
			var mate: Dictionary = state.get("Mate", {})
			footsteps.track("mate", duo.partner.hero.position, int(mate.get("HP", 0)) > 0, -4.0)
	if field:
		field.animate(self,dt)
	# The server consumes one command per seat per tick. Multiple render frames
	# for the same snapshot must not enqueue duplicate taps ahead of movement.
	if classes:
		if state.Tick==input_tick:
			return
		input_tick = int(state.Tick)
	if observer:
		observer.drive(self)
	if classes or now >= next_send or not ui.pending.is_empty():
		next_send = now+50
		seq += 1
		var move := ui.movement()
		var ground := Vector3(move.x,0,move.y).rotated(Vector3.UP,camera.rotation.y)
		var action: String = ui.take_action()
		if auto_toggle and action.is_empty():
			action = "auto"
			auto_toggle = false
		elif potion_request and action.is_empty():
			action = "potion"
			potion_request = false
		var cmd := {"Seq":seq,"DX":ground.x,"DZ":ground.z,"Action":action}
		if classes and cmd.Action == "class":
			cmd.Class = ui.chosen
		if classes and cmd.Action in ui.ORDERS:
			cmd.Order = ui.order
			cmd.ItemID = ui.item_id
		elif career and cmd.Action=="equip":
			cmd.ItemID = ui.item_id
		if duo and cmd.Action == "pickup":
			cmd.DropID = state.DropID
		if socket.send_text(JSON.stringify(cmd)) != OK:
			disconnected()


func receive(data: Dictionary) -> void:
	if sfx and not state.is_empty():
		sfx.on_snapshot(state, data)
	if ambience:
		ambience.on_snapshot(data)
	if boss:
		boss.locate(self,data)
		if not state.is_empty() and data.Foe.Boss!=state.Foe.Boss:
			ui.clear_input()
			ui.show_bag(false)
			motion.beast.position.y = 0.
			motion.beast.rotation.z = 0.
			motion.hero.position = Vector3(data.X,0,data.Z)
			duo.partner.hero.position = Vector3(data.Mate.X,0,data.Mate.Z)
			if footsteps:
				footsteps.reset()
	if not state.is_empty() and data.Round == state.Round:
		if data.EnemyHP < state.EnemyHP:
			motion.beast_recoil = 1.
			# A second hit can arrive before the previous number fades.
			var amount := int(state.EnemyHP-data.EnemyHP)
			if is_instance_valid(enemy_damage) and not enemy_damage.is_queued_for_deletion():
				amount += damage_total
				enemy_damage.hide()
				enemy_damage.queue_free()
			damage_total = amount
			var damage_at := motion.enemy_at + camera.global_transform.basis.x*1.13
			enemy_damage = float_text(damage_at,"-%d" % amount,ui.GOLD)
		if data.HP < state.HP:
			motion.hero_recoil = 1.
			_shake_camera(0.12)
			if field and data.Field.Pack != null:
				field.incoming(self,state.HP-data.HP)
			else:
				float_text(motion.hero.position, "-%d" % (state.HP-data.HP), Color("#ff7965"))
		if ui.potion_available and int(data.get("Field",{}).get("Healed",0)) > 0:
			float_text(motion.hero.position,"+%d" % int(data.Field.Healed),ui.GREEN)
		if state.Warning > 0 and data.Warning == 0 and data.EnemyHP > 0:
			motion.slam = 1.
			_shake_camera(0.24)
		var result := str(data.get("Result", ""))
		if result != str(state.get("Result", "")):
			var hint := result_hint(result)
			if not hint.is_empty():
				float_text(motion.hero.position, hint, ui.GOLD if result == "denied" else ui.PAPER)
	elif not state.is_empty():
		if is_instance_valid(enemy_damage):
			enemy_damage.queue_free()
		motion.hero.position = MOTION.ORIGIN
		if footsteps:
			footsteps.reset()
		ui.clear_input()
	if field:
		field.receive(self,data,state)
	wardrobe.equip(data.Upgraded)
	ui.display(data)
	ui.track_world(data,motion.enemy_at)
	if duo:
		duo.receive(self,data,state)
	if spells:
		spells.update(self,data,state)
		if testing:
			observer.observe(data)
	if testing and state.is_empty():
		var failures := ui.layout_errors()
		if not ui.live or ui.hero_hp.caption.text!="%d / %d" % [data.HP,data.get("Field",{}).get("MaxHP",120)]:
			failures.append("Live hero gauge does not match first snapshot")
		if not failures.is_empty():
			push_error(str(failures))
			get_tree().quit(1)
			return
	state = data
	marker.visible = data.Loot
	var height := 3.35 if duo else 2.1
	marker.position = camera.unproject_position(motion.enemy_at+Vector3.UP*height)-marker.size/2


func _shake_camera(amount: float) -> void:
	if not ui._screen_shake:
		return
	_shake = minf(0.35, maxf(_shake, amount))
	_shake_phase = 0.0


func _update_camera_shake(dt: float) -> void:
	if _shake <= 0.0:
		return
	_shake = maxf(0.0, _shake - dt * 1.5)
	_shake_phase += dt * 55.0
	if _shake <= 0.0:
		camera.position = _camera_base
		return
	camera.position = _camera_base + Vector3(sin(_shake_phase) * _shake, cos(_shake_phase * 1.7) * _shake * 0.7, 0.0)


static func result_hint(value: String) -> String:
	return str(RESULT_HINTS.get(value, ""))


func float_text(base: Vector3, text: String, tint: Color) -> Label:
	var point := camera.unproject_position(base+Vector3.UP*2.23)
	if base.is_equal_approx(motion.hero.position):
		point.y -= 24
	var popup := ui.label(ui,Rect2(point-Vector2(55,12),Vector2(110,28)),text,21,tint,
		HORIZONTAL_ALIGNMENT_CENTER,true)
	var tween := create_tween()
	tween.tween_property(popup,"position:y",popup.position.y-31,.6)
	tween.parallel().tween_property(popup,"modulate:a",0.,.34).set_delay(.26)
	tween.tween_callback(popup.queue_free)
	return popup


func _exit_tree() -> void:
	if socket.get_ready_state() == WebSocketPeer.STATE_OPEN:
		socket.close()
