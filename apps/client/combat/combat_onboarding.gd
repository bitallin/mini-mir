extends RefCounted

# Non-blocking first-continent combat onboarding. Gameplay never waits for this
# module: authoritative combat events advance compact HUD cards, and progress
# is stored per character so reconnecting or rebuilding the HUD resumes it.

const DEFAULT_SAVE_PATH := "user://combat_onboarding.cfg"
const ECOLOGY_ROLES: Array[String] = ["guard", "hunter", "caster", "captain"]
const STEPS := [
	{
		"id": "move_engage",
		"title": "移动与接敌",
		"text": "拖动左侧摇杆接近敌人，点击怪物或按 Tab 锁定目标。",
	},
	{
		"id": "basic_attack",
		"title": "普攻与目标切换",
		"text": "按住普攻连续出招，点击另一只怪物即可切换目标。",
	},
	{
		"id": "telegraph_dodge",
		"title": "识别预警并闪避",
		"text": "看到地面预警后走出范围，成功闪避会积蓄月辉。",
	},
	{
		"id": "use_potion",
		"title": "使用药剂",
		"text": "生命下降时点击下方药剂栏及时回复，不要等空血。",
	},
	{
		"id": "loot_equip",
		"title": "拾取并穿戴",
		"text": "走近光柱拾取掉落，再点击绿色提升提示快速穿戴。",
	},
	{
		"id": "break_poise",
		"title": "打出破势失衡",
		"text": "持续攻击积满目标破势条，失衡期间可造成额外伤害。",
	},
	{
		"id": "learn_slot_skill",
		"title": "学习并装配技能",
		"text": "在角色界面学习主动技能，并把它放入顺手快捷栏。",
	},
	{
		"id": "moonlight_burst",
		"title": "释放月辉解放",
		"text": "命中、闪避与破势会积蓄月辉，集满后按 V 解放。",
	},
	{
		"id": "enemy_ecology",
		"title": "辨认怪物职责",
		"text": "守卫挡路、猎手突进、施法者蓄力、队长领阵，先读预警再应对。",
	},
	{
		"id": "boss_enrage",
		"title": "首领协作与狂怒",
		"text": "与附近守夜人共同削血，越过阶段线后观察首领狂怒变身。",
	},
]

static var save_path_override := ""

var step_index := 0
var dismissed := false
var completed := false
var profile_key := ""

var _moved := false
var _engaged := false
var _basic_hit := false
var _warned := false
var _dodged := false
var _potion_used := false
var _picked := false
var _equipped := false
var _broke := false
var _learned := false
var _assigned := false
var _moonlight_burst := false
var _boss_enraged := false
var _seen_roles: Dictionary = {}


func configure(character_id: String) -> void:
	var next_key := "guest"
	if not character_id.is_empty():
		next_key = "character_" + character_id.sha256_text().substr(0, 24)
	if next_key == profile_key:
		return
	profile_key = next_key
	_reset_progress()
	_load()


func active() -> bool:
	return not dismissed and not completed and step_index >= 0 and step_index < STEPS.size()


func current_step() -> Dictionary:
	if not active():
		return {}
	return (STEPS[step_index] as Dictionary).duplicate(true)


func progress_label() -> String:
	if completed:
		return "%d/%d" % [STEPS.size(), STEPS.size()]
	return "%d/%d" % [mini(step_index + 1, STEPS.size()), STEPS.size()]


func dismiss() -> void:
	if not active():
		return
	dismissed = true
	_save()


func restart() -> void:
	step_index = 0
	dismissed = false
	completed = false
	_reset_progress()
	_save()


func observe(event: Dictionary, context: Dictionary) -> void:
	if not active():
		return
	_note_context(context)
	var kind := String(event.get("kind", ""))
	var source := String(event.get("source", ""))
	var target := String(event.get("target", ""))
	var reason := String(event.get("reason", ""))
	match kind:
		"hit":
			if source == String(context.get("self_id", "")):
				if String(event.get("skill", "")).is_empty():
					_basic_hit = true
		"telegraph":
			if source != String(context.get("self_id", "")):
				_warned = true
		"dodge":
			if target == String(context.get("self_id", "")):
				_dodged = true
		"use":
			if source == String(context.get("self_id", "")) and reason != "duplicate":
				_potion_used = true
		"pickup":
			if source == String(context.get("self_id", "")):
				_picked = true
		"equip":
			if source == String(context.get("self_id", "")):
				_equipped = true
		"break":
			if source == String(context.get("self_id", "")) and reason == "broken":
				_broke = true
		"skill_learn":
			if source == String(context.get("self_id", "")):
				_learned = true
		"skill_assign":
			if source == String(context.get("self_id", "")) and not String(event.get("skill", "")).is_empty():
				_assigned = true
		"moonlight":
			if source == String(context.get("self_id", "")) and reason == "burst":
				_moonlight_burst = true
		"enrage":
			_boss_enraged = true
	_advance()


func observe_context(context: Dictionary) -> void:
	if not active():
		return
	_note_context(context)
	_advance()


func _note_context(context: Dictionary) -> void:
	if context.is_empty():
		return
	if bool(context.get("moving", false)):
		_moved = true
	if not String(context.get("selected_target", "")).is_empty() or bool(context.get("engaged", false)):
		_engaged = true
	var raw_skills: Variant = context.get("skills", {})
	if raw_skills is Dictionary and not (raw_skills as Dictionary).is_empty():
		_learned = true
	var raw_quickbar: Variant = context.get("quickbar", [])
	if raw_quickbar is Array:
		for entry: Variant in raw_quickbar:
			if entry is String and not String(entry).is_empty():
				_assigned = true
				break
	var raw_roles: Variant = context.get("seen_roles", [])
	if raw_roles is Array:
		for role: Variant in raw_roles:
			if role is String and not String(role).is_empty():
				_seen_roles[String(role)] = true
	if bool(context.get("boss_enraged", false)):
		_boss_enraged = true


func _satisfied(index: int) -> bool:
	match index:
		0:
			return _moved and _engaged
		1:
			return _basic_hit
		2:
			return _warned and _dodged
		3:
			return _potion_used
		4:
			return _picked and _equipped
		5:
			return _broke
		6:
			return _learned and _assigned
		7:
			return _moonlight_burst
		8:
			for role: String in ECOLOGY_ROLES:
				if not _seen_roles.has(role):
					return false
			return true
		9:
			return _boss_enraged
	return false


func _advance() -> void:
	var changed := false
	while step_index < STEPS.size() and _satisfied(step_index):
		step_index += 1
		changed = true
	if step_index >= STEPS.size():
		completed = true
	if changed:
		_save()


func _reset_progress() -> void:
	_moved = false
	_engaged = false
	_basic_hit = false
	_warned = false
	_dodged = false
	_potion_used = false
	_picked = false
	_equipped = false
	_broke = false
	_learned = false
	_assigned = false
	_moonlight_burst = false
	_boss_enraged = false
	_seen_roles.clear()


func _save_path() -> String:
	if not save_path_override.is_empty():
		return save_path_override
	var environment_path := OS.get_environment("EMBERMOON_COMBAT_ONBOARDING_PATH")
	return environment_path if not environment_path.is_empty() else DEFAULT_SAVE_PATH


func _load() -> void:
	var config := ConfigFile.new()
	if config.load(_save_path()) != OK:
		return
	var saved_step: Variant = config.get_value(profile_key, "step", 0)
	var saved_dismissed: Variant = config.get_value(profile_key, "dismissed", false)
	var saved_completed: Variant = config.get_value(profile_key, "completed", false)
	if (saved_step is int or saved_step is float) and saved_dismissed is bool and saved_completed is bool:
		step_index = clampi(int(saved_step), 0, STEPS.size())
		dismissed = bool(saved_dismissed)
		completed = bool(saved_completed) or step_index >= STEPS.size()


func _save() -> void:
	if profile_key.is_empty():
		return
	var config := ConfigFile.new()
	# Preserve other characters that already live in the same local file.
	config.load(_save_path())
	config.set_value(profile_key, "step", step_index)
	config.set_value(profile_key, "dismissed", dismissed)
	config.set_value(profile_key, "completed", completed)
	config.save(_save_path())
