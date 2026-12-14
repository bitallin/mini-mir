extends "res://forge_panel.gd"

const JEWEL = preload("res://relic_icon.gd")
const KEYS := ["helm","armor","amulet","ring"]
const NAMES := ["暮鸦盔","黑曜战甲","血誓项链","烬冠之戒"]
const TYPES := ["头盔","护甲","项链","戒指"]
const SOURCES := ["清剿第一波猎犬","清剿第二波猎犬","击败蚀骨守林兽","击败烬冠领主"]
var weapon_controls: Array[Control] = []
var page: Panel
var set_panel: Panel
var set_title: Label
var pair_effect: Label
var full_effect: Label
var tabs_gear: Array[Panel] = []
var parts: Array[Panel] = []
var marks: Array[Label] = []
var detail_icon: Control
var heading: Label
var effect: Label
var source: Label
var stats: Label
var advice: Label
var tab_label: Label
var wear: Panel
var upgrade: Panel
var all_parts: Panel
var wear_text: Label
var upgrade_text: Label
var chosen_part := 0
var rendered_part := -1
var rendered_revision := -1
var may_change := false
var may_buy := false
var may_wear_all := false


func _ready() -> void:
	super()
	frame.position.y += 24
	weapon_controls.assign([capacity,active_item,status,equip_button.get_parent()])
	weapon_controls.append_array(slots)
	for i in 2:
		var tab := plate(frame,Rect2(154+144*i,-47,140,44))
		tabs_gear.append(tab)
		tab_label = label(tab,Rect2(0,0,140,44),"武器" if i==0 else "防具与饰品",14,GOLD,CENTER,true)
	page = plate(frame,Rect2(7,56,578,301),Color("#17151c"),Color("#17151c"),0)
	var background := StyleBoxFlat.new()
	background.bg_color = Color("#17151c")
	page.add_theme_stylebox_override("panel",background)
	stats = label(page,Rect2(10,3,280,30),"",14,PAPER,CENTER,true)
	for i in 4:
		var box_node := plate(page,Rect2(15+137*(i%2),37+96*floori(i/2.),130,90))
		parts.append(box_node)
		var icon := JEWEL.new()
		icon.kind = KEYS[i]
		place(box_node,icon,Rect2(3,5,60,60))
		label(box_node,Rect2(59,11,66,24),TYPES[i],14,PAPER,CENTER,true)
		marks.append(label(box_node,Rect2(57,35,70,23),"",12,GREEN,CENTER))
		label(box_node,Rect2(0,62,130,22),NAMES[i],12,GOLD,CENTER)
	all_parts = plate(page,Rect2(15,233,267,49),Color("#263532"),JADE,4)
	label(all_parts,Rect2(0,0,267,49),"一键穿戴",15,PAPER,CENTER,true)
	var card := plate(page,Rect2(296,9,268,282),Color("#100f16"),Color("#55422f"))
	detail_icon = JEWEL.new()
	place(card,detail_icon,Rect2(86,0,96,96))
	heading = label(card,Rect2(0,93,268,30),"",18,AMBER,CENTER,true)
	effect = label(card,Rect2(0,123,268,26),"",14,GREEN,CENTER,true)
	source = label(card,Rect2(0,152,268,22),"",12,STEEL,CENTER)
	advice = label(card,Rect2(0,180,268,22),"",12,GOLD,CENTER)
	wear = plate(card,Rect2(12,218,98,48),Color("#73362c"),GOLD,4)
	wear_text = label(wear,Rect2(0,0,98,48),"",15,PAPER,CENTER,true)
	upgrade = plate(card,Rect2(116,218,140,48),Color("#493220"),BRASS,4)
	upgrade_text = label(upgrade,Rect2(0,0,140,48),"",13,GOLD,CENTER,true)
	set_panel = plate(frame,Rect2(0,369,592,41),Color("#1c181d"),BRASS,4)
	set_title = label(set_panel,Rect2(4,1,194,39),"",15,GOLD,CENTER,true)
	pair_effect = label(set_panel,Rect2(197,1,195,39),"",14,PAPER,CENTER,true)
	full_effect = label(set_panel,Rect2(392,1,195,39),"",14,PAPER,CENTER,true)
	change_page(false)


func change_page(open: bool) -> void:
	page.visible = open
	set_panel.visible = open
	for control in weapon_controls:
		control.visible = not open
	for i in 2:
		tabs_gear[i].modulate = Color.WHITE if open==(i==1) else Color("#8b8182")


func show_bag(open: bool) -> void:
	change_page(false)
	super(open)


func zone(point: Vector2) -> int:
	if curtain.visible and not prompt.visible:
		for i in 2:
			if tabs_gear[i].get_global_rect().has_point(point):
				return 12+i
		if page.visible:
			if exit_button.get_global_rect().has_point(point):
				return 6
			for i in 4:
				if parts[i].get_global_rect().has_point(point):
					return 14+i
			if wear.get_global_rect().has_point(point):
				return 18
			if upgrade.get_global_rect().has_point(point):
				return 19
			if all_parts.get_global_rect().has_point(point):
				return 20
			return -1
	return super(point)


func activate_zone(index: int) -> void:
	if index<12:
		super(index)
		return
	if waiting or not pending.is_empty():
		return
	notice_until = 0
	if index<=13:
		change_page(index==13)
		refresh()
	elif index<=17:
		chosen_part = index-14
		refresh()
	else:
		var bag: Dictionary = last.Field.Bag
		item_id = KEYS[chosen_part]
		if index==18 and may_change:
			pending = "remove" if bag.Relics[item_id].Worn else "wear"
		elif index==19 and may_buy:
			pending = "temper"
		elif index==20 and may_wear_all:
			pending = "wear_all"
		order = int(bag.get("Orders",0))+1


func display(state: Dictionary) -> void:
	var first_snapshot := last.is_empty()
	var before: Dictionary = {} if first_snapshot else last.Field.Bag.get("Relics",{})
	var owned: Dictionary = state.Field.Bag.get("Relics",{})
	super(state)
	if not first_snapshot:
		for i in 4:
			if owned.has(KEYS[i]) and not before.has(KEYS[i]):
				if not curtain.visible:
					chosen_part = i
				reward_part(NAMES[i])
	tab_label.text = "防具与饰品  %d/4" % owned.size()


func reward_part(title: String) -> void:
	if fade:
		fade.kill()
	gain.text = "获得 "+title+"    ·    行囊 B"
	gain.modulate = Color.WHITE
	gain.show()
	fade = create_tween()
	fade.tween_property(gain,"modulate:a",0.,.4).set_delay(1.15)


func refresh() -> void:
	super()
	if not page.visible:
		return
	var f: Dictionary = last.Field
	var owned: Dictionary = f.Bag.get("Relics",{})
	var rules: Dictionary = last.Forge
	var safe: bool = not waiting and last.HP>0 and last.Swing==0 and not last.Loot and (last.Cleared or not f.get("Locked",false))
	stats.text = "攻击  %d      ·      防御  %d%%" % [f.Attack,f.get("Defense",0)]
	var count := int(f.get("SetCount",0))
	set_title.text = "暮鸦契约    %d / 4" % count
	pair_effect.text = "2 件    防御 +%d%%" % rules.PairDefense
	full_effect.text = "4 件    攻击 +%d" % rules.FullAttack
	pair_effect.add_theme_color_override("font_color",GREEN if count>=2 else STEEL.darkened(.24))
	full_effect.add_theme_color_override("font_color",GREEN if count>=4 else STEEL.darkened(.24))
	var redraw: bool = rendered_part!=chosen_part or rendered_revision!=last.Revision
	rendered_part = chosen_part
	rendered_revision = last.Revision
	may_wear_all = false
	for i in 4:
		var part: Dictionary = owned.get(KEYS[i],{})
		var worn: bool = part.get("Worn",false)
		if safe and not part.is_empty() and not worn:
			may_wear_all = true
		if not redraw:
			continue
		var color := Color("#39261f") if i==chosen_part else Color("#151922")
		parts[i].add_theme_stylebox_override("panel",box(color,GOLD if i==chosen_part else BRASS,4,2 if i==chosen_part else 1))
		parts[i].get_child(0).modulate = Color("#685a61") if part.is_empty() else Color.WHITE
		marks[i].text = "未获得" if part.is_empty() else (("穿戴" if worn else "待穿") + " +%d" % part.Rank)
		marks[i].modulate = Color.WHITE if worn else Color("#b9aaa4")
	var key: String = KEYS[chosen_part]
	var spec: Dictionary = rules.Relics[key]
	var relic: Dictionary = owned.get(key,{})
	var rank := int(relic.get("Rank",0))
	var active: bool = relic.get("Worn",false)
	var capped: bool = rank>=rules.Costs.size()
	var cost := 0 if capped else int(rules.Costs[rank])
	may_change = safe and not relic.is_empty()
	may_buy = may_change and not capped and f.Bag.get("Gold",0)>=cost
	if redraw:
		detail_icon.kind = key
		detail_icon.queue_redraw()
	heading.text = NAMES[chosen_part]+("   +%d" % rank if rank>0 else "")
	effect.text = "攻击 +%d" % (spec.Attack+rank*spec.AttackStep) if spec.Attack else "防御 +%d%%" % (spec.Defense+rank*spec.DefenseStep)
	source.text = SOURCES[chosen_part]+("  ·  已获得" if not relic.is_empty() else "后获得")
	advice.text = "每级攻击 +%d" % spec.AttackStep if spec.Attack else "每级防御 +%d%%" % spec.DefenseStep
	if last.Tick<notice_until:
		advice.text = notice
	elif not safe:
		advice.text = "接战前或结算后可操作"
	elif capped:
		advice.text = "已强化至上限"
	elif not relic.is_empty() and not may_buy:
		advice.text = "还差 %d 金币" % (cost-f.Bag.get("Gold",0))
	wear_text.text = "卸下" if active else "穿戴"
	upgrade_text.text = "已满级" if capped else "强化  %d 金币" % cost
	wear.modulate = Color.WHITE if may_change else Color("#887c76")
	upgrade.modulate = Color.WHITE if may_buy else Color("#887c76")
	all_parts.modulate = Color.WHITE if may_wear_all else Color("#887c76")
