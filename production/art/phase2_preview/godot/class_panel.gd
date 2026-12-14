extends "res://relic_panel.gd"

const IDS := ["warrior","mage","taoist"]
const TITLES := ["战士","法师","道士"]
const SPELLS := ["焰轮斩","霜星","回春阵"]
const TINTS := [Color("#ffb872"),Color("#94deff"),Color("#80efbd")]
const ART := [preload("res://skill_slash.webp"),preload("res://skill_ice.webp"),preload("res://skill_vortex.webp")]
const TEXT := ["近身横扫周围敌人\n2 秒内所受伤害减半","引爆最近目标脚下寒霜\n冻结附近猎犬 1.2 秒","恢复自身与附近队友生命\n无法复活倒地队友"]
var challenge: Panel
var menu: ColorRect
var panel: Panel
var cards: Array[Panel] = []
var tabs: Array[Label] = []
var chosen := ""
var current := -1
var open_round := 0
var chosen_finger := -1
var down_on := -1
var submitted := false


func _ready() -> void:
	super()
	challenge = plate(self,Rect2((size.x-228)/2,size.y-142,228,51),Color("#60251c"),GOLD,4)
	challenge.set_anchors_preset(PRESET_CENTER_BOTTOM,false)
	label(challenge,Rect2(0,0,228,51),"挑战烬冠领主    R",16,GOLD,CENTER,true)
	challenge.hide()
	menu = ColorRect.new()
	menu.color = Color("#07070bcc")
	place(self,menu,Rect2(Vector2.ZERO,size))
	menu.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	menu.z_index = 15
	panel = plate(menu,Rect2((size.x-648)/2,(size.y-350)/2,648,350),Color("#131219"),BRASS,5)
	panel.set_anchors_preset(PRESET_CENTER,false)
	label(panel,Rect2(0,10,648,33),"灰烬古道   ·   选择职业",21,PAPER,CENTER,true)
	label(panel,Rect2(0,46,648,22),"两人共享击杀经验    ·    等级与装备随角色保留",12,STEEL,CENTER)
	for i in 3:
		var tint: Color = TINTS[i]
		var card := plate(panel,Rect2(18+207*i,80,198,226),tint.darkened(.85),tint.darkened(.42),4)
		cards.append(card)
		var ring := RING.new()
		place(card,ring,Rect2(61,10,76,76))
		round_art(ring,Rect2(4,4,68,68),ART[i])
		label(card,Rect2(0,89,198,24),TITLES[i],18,tint,CENTER,true)
		label(card,Rect2(0,117,198,21),["近战   ·   焰轮斩","远程   ·   霜星","辅助   ·   回春阵"][i],13,PAPER,CENTER,true)
		label(card,Rect2(0,140,198,44),TEXT[i],12,STEEL,CENTER)
		var tab := plate(card,Rect2(12,187,174,30),tint.darkened(.73),tint.darkened(.41))
		tabs.append(label(tab,Rect2(0,0,174,30),"",12,tint,CENTER,true))
	label(panel,Rect2(0,312,648,28),"点击职业卡或按 1 / 2 / 3 出战    ·    接战前按 C 可重选",12,GOLD,CENTER)
	menu.hide()



func clear_input() -> void:
	super()
	chosen_finger = -1
	down_on = -1


func toggle_jobs(open: bool) -> void:
	clear_input()
	submitted = false
	menu.visible = open
	_chrome.mouse_behavior_recursive = MOUSE_BEHAVIOR_DISABLED if open else MOUSE_BEHAVIOR_INHERITED


func open_modal(section: String, source: Button) -> void:
	if source==shortcuts.helm and not last.Field.get("Locked",false):
		toggle_jobs(true)
	else:
		super(section,source)


func choose(index: int) -> void:
	if submitted or not menu.visible or last.Field.get("Locked",false):
		return
	chosen = IDS[index]
	pending = "class"
	submitted = true


func _input(event: InputEvent) -> void:
	if _modal.visible:
		super(event)
		return
	if not available or last.is_empty():
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode==KEY_R and challenge.visible and not curtain.visible:
			pending = "challenge"
			return
		if event.keycode==KEY_C and not curtain.visible and not last.Field.get("Locked",false):
			toggle_jobs(not menu.visible)
			return
		if menu.visible and event.keycode>=KEY_1 and event.keycode<=KEY_3:
			choose(event.keycode-KEY_1)
			return
	if event is InputEventScreenTouch and event.canceled and event.index==chosen_finger:
		chosen_finger = -1
		return
	if not menu.visible or event is InputEventScreenTouch or event is InputEventMouseButton:
		super(event)


func contact(id: int, point: Vector2, pressed: bool) -> void:
	var index := -1
	if menu.visible:
		for i in cards.size():
			if cards[i].get_global_rect().has_point(point):
				index = i
	elif challenge.visible and not curtain.visible and challenge.get_global_rect().has_point(point):
		index = 4
	if pressed and index>=0 and chosen_finger==-1:
		chosen_finger = id
		down_on = index
	elif not pressed and chosen_finger==id:
		chosen_finger = -1
		if index==down_on and index>=0:
			if index==4:
				pending = "challenge"
			else:
				choose(index)
	elif not menu.visible:
		super(id,point,pressed)


func movement() -> Vector2:
	return Vector2.ZERO if menu.visible else super()


func take_action() -> String:
	if pending=="challenge":
		pending = ""
		return "challenge"
	if pending=="class":
		pending = ""
		return "class"
	return "" if menu.visible else super()


func display(state: Dictionary) -> void:
	super(state)
	var f: Dictionary = state.Field
	challenge.visible = state.Cleared and not state.Foe.Boss
	var locked: bool = f.get("Locked",false)
	var index := IDS.find(f.Job.ID)
	if current!=index:
		current = index
		select_skill(["slash","ice","vortex"][index],SPELLS[index])
		update_cooldown(f.FireCD,f.Job.Cooldown)
		for i in cards.size():
			tabs[i].text = str(i+1)+"    "+("当前职业" if i==index else "选择"+TITLES[i])
	if locked or (submitted and f.Job.ID==chosen and pending!="class"):
		if menu.visible:
			toggle_jobs(false)
	elif state.Round!=open_round and not OS.has_environment("NIGHTFALL_ASSIST"):
		open_round = state.Round
		toggle_jobs(true)
	hero_name.text = "守门人 · "+TITLES[index]
	messages[0].text = TITLES[index]+"    ·    "+("护体 %.1f 秒" % (f.Ward/20.) if f.get("Ward",0)>0 else ("普攻 %.1f 米" % f.Job.Reach if locked else "点角色或按 C 重选职业"))
	if state.HP>0 and not state.Loot and not state.Cleared and state.Warning==0 and f.Respawn==0:
		instruction.text = "按住普攻或空格    ·    "+["Q 焰轮斩，近身减伤","Q 霜星，冻结猎犬","Q 回春阵，治疗周围队友"][index]
