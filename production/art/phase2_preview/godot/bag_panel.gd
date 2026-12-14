extends "res://combat_bindings.gd"

const ICON = preload("res://weapon_icon.gd")
const AMBER := Color("#ffc76a")
const STEEL := Color("#b6cbd2")
const LOOT = preload("res://loot_style.gd")
var curtain: ColorRect
var frame: Panel
var exit_button: Panel
var equip_button: Panel
var equip_text: Label
var power: Label
var capacity: Label
var active_item: Label
var item_title: Label
var item_detail: Label
var delta: Label
var status: Label
var preview: Control
var slots: Array[Panel] = []
var icons: Array[Control] = []
var values: Array[Label] = []
var worn: Array[Label] = []
var item_id := ""
var selected := 0
var finger := -1
var pressed_zone := -1
var last: Dictionary = {}
var ready_to_equip := false
var painted_revision := -1
var painted_choice := -1


func _ready() -> void:
	super()
	curtain = ColorRect.new()
	curtain.color = Color("#06060ac4")
	place(self,curtain,Rect2(Vector2.ZERO,size))
	curtain.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	curtain.z_index = 10
	frame = plate(curtain,Rect2((size.x-592)/2,(size.y-364)/2,592,364),Color("#17151c"),BRASS,5)
	frame.set_anchors_preset(PRESET_CENTER,false)
	symbol(frame,Rect2(17,12,30,30),"bag")
	label(frame,Rect2(55,10,138,34),"行 囊  ·  装 备",18,PAPER,CENTER,true)
	power = label(frame,Rect2(312,9,202,35),"",16,GOLD,CENTER,true)
	exit_button = plate(frame,Rect2(538,6,46,44))
	label(exit_button,Rect2(0,0,46,42),"×",24,PAPER,CENTER)
	var line := ColorRect.new()
	line.color = Color("#725737")
	place(frame,line,Rect2(18,54,556,1))
	capacity = label(frame,Rect2(22,63,255,26),"",13,STEEL)
	for i in 6:
		var slot := plate(frame,Rect2(22+(i%3)*89,98+floori(i/3.)*93,81,84))
		slots.append(slot)
		var icon := ICON.new()
		place(slot,icon,Rect2(9,3,64,64))
		icons.append(icon)
		values.append(label(slot,Rect2(1,61,79,20),"",12,PAPER,CENTER,true))
		worn.append(label(slot,Rect2(2,1,36,15),"穿戴",10,GREEN,CENTER,true))
	active_item = label(frame,Rect2(22,283,267,27),"",13,PAPER)
	status = label(frame,Rect2(22,316,270,23),"",11,JADE)
	var card := plate(frame,Rect2(303,70,268,276),Color("#100f16"),Color("#55422f"))
	preview = ICON.new()
	place(card,preview,Rect2(89,8,90,90))
	item_title = label(card,Rect2(1,95,266,30),"",18,GOLD,CENTER,true)
	item_detail = label(card,Rect2(0,128,268,26),"",13,PAPER,CENTER)
	delta = label(card,Rect2(0,162,268,28),"",14,GREEN,CENTER,true)
	equip_button = plate(card,Rect2(31,208,206,48),Color("#73362c"),GOLD)
	equip_text = label(equip_button,Rect2(0,0,206,48),"",16,PAPER,CENTER,true)
	curtain.hide()


func clear_input() -> void:
	super()
	finger = -1
	pressed_zone = -1


func show_bag(open: bool) -> void:
	clear_input()
	curtain.visible = open
	_chrome.mouse_behavior_recursive = MOUSE_BEHAVIOR_DISABLED if open else MOUSE_BEHAVIOR_INHERITED
	if open:
		selected = 0
		for i in last.Field.Bag.Items.size():
			if last.Field.Bag.Items[i].ID == last.Field.Bag.Equipped:
				selected = i
		refresh()


func open_modal(section: String, source: Button) -> void:
	if source==switch_gear:
		show_bag(true)
	else:
		super(section,source)


func zone(point: Vector2) -> int:
	if not curtain.visible:
		return -1
	if exit_button.get_global_rect().has_point(point):
		return 6
	if equip_button.get_global_rect().has_point(point):
		return 7
	for i in slots.size():
		if slots[i].get_global_rect().has_point(point):
			return i
	return -1


func _input(event: InputEvent) -> void:
	if _modal.visible:
		super(event)
		return
	if not available or last.is_empty():
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_B or (curtain.visible and event.keycode == KEY_ESCAPE):
			show_bag(not curtain.visible)
			return
	if event is InputEventScreenTouch and event.canceled and event.index == finger:
		finger = -1
		return
	if not curtain.visible or event is InputEventScreenTouch or event is InputEventMouseButton:
		super(event)


func contact(id: int, point: Vector2, pressed: bool) -> void:
	var index := zone(point)
	if pressed and index>=0 and finger==-1:
		finger = id
		pressed_zone = index
	elif not pressed and id==finger:
		finger = -1
		if index != pressed_zone:
			return
		activate_zone(index)
	elif not curtain.visible:
		super(id,point,pressed)


func activate_zone(index: int) -> void:
	if index == 6:
		show_bag(not curtain.visible)
	elif index == 7 and ready_to_equip:
		item_id = last.Field.Bag.Items[selected].ID
		pending = "equip"
	elif index>=0 and index<last.Field.Bag.Items.size():
		selected = index
		refresh()


func take_action() -> String:
	if pending == "equip":
		pending = ""
		return "equip"
	return "" if curtain.visible else super()


func movement() -> Vector2:
	return Vector2.ZERO if curtain.visible else super()


func display(state: Dictionary) -> void:
	super(state)
	last = state
	for equipped in state.Field.Bag.Items:
		if equipped.ID==state.Field.Bag.Equipped and equipped.Kind=="crown":
			messages[1].text = "烬冠月脊    攻击 %d" % state.Field.Attack
	can_swap = false
	if curtain.visible:
		refresh()


func bonus(item: Dictionary) -> int:
	return int(item.Bonus) + int(item.get("Edge",0)) + int(item.get("Rank",0))*int(last.get("Forge",{}).get("Attack",0))


func refresh() -> void:
	var f: Dictionary = last.Field
	var bag: Dictionary = f.Bag
	selected = mini(selected,bag.Items.size()-1)
	var item: Dictionary = bag.Items[selected]
	var active: bool = item.ID == bag.Equipped
	ready_to_equip = not active and last.Swing==0 and last.HP>0 and not last.Loot
	equip_button.modulate = Color.WHITE if ready_to_equip else Color("#9e9592")
	equip_text.text = "穿 戴" if ready_to_equip else ("已 穿 戴" if active else "暂不可穿戴")
	if painted_revision == last.Revision and painted_choice == selected:
		return
	painted_revision = last.Revision
	painted_choice = selected
	power.text = "Lv. %d    ·    战力  %d" % [f.Level,f.Power]
	capacity.text = "武器收藏     %d / 6    ·    含已穿戴" % bag.Items.size()
	status.text = "进度已保存   ·   打开行囊不会暂停战斗"
	var current: Dictionary
	for i in slots.size():
		var filled: bool = i<bag.Items.size()
		var rare: bool = filled and bag.Items[i].Kind!="leaf"
		var tint := AMBER if rare else STEEL
		if filled and bag.Items[i].Kind=="crown":
			tint = Color("#ff8f60")
		var grade := LOOT.grade(bag.Items[i]) if filled else 0
		if grade:
			tint = LOOT.COLORS[grade]
		var edge := PAPER if i==selected else (tint.darkened(.38) if filled else Color("#3d3740"))
		var fill := Color("#422d21") if rare else Color("#20232b")
		slots[i].add_theme_stylebox_override("panel",box(fill if filled else Color("#100f16"),edge,4,2 if i==selected else 1))
		icons[i].visible = filled
		icons[i].rare = rare
		icons[i].crown = filled and bag.Items[i].Kind=="crown"
		icons[i].queue_redraw()
		worn[i].visible = filled and bag.Items[i].ID==bag.Equipped
		values[i].text = "攻击 +%d" % bonus(bag.Items[i]) if filled else "·"
		if grade:
			values[i].text = "%s +%d" % [LOOT.GRADES[grade],bonus(bag.Items[i])]
		values[i].add_theme_color_override("font_color",tint)
		if worn[i].visible:
			current = bag.Items[i]
			active_item.text = "穿戴中    %s    攻击 %d" % [{"crown":"烬冠月脊","moon":"失落月脊","leaf":"苔铁叶矛"}[bag.Items[i].Kind],f.Attack]
	preview.rare = item.Kind!="leaf"
	preview.crown = item.Kind=="crown"
	preview.queue_redraw()
	item_title.text = "稀有  ·  失落月脊" if preview.rare else "普通  ·  苔铁叶矛"
	var color := AMBER if preview.rare else STEEL
	item_detail.text = "攻击 +30    余烬 +%d" % (item.Bonus-30) if preview.rare else "初始武器    攻击 +0"
	if item.Kind=="crown":
		item_title.text = "极品  ·  烬冠月脊"
		color = Color("#ff8f60")
		item_detail.text = "攻击 +40    领主掉落"
	var quality := LOOT.grade(item)
	if quality:
		color = LOOT.COLORS[quality]
		item_title.text = LOOT.GRADES[quality]+"  ·  "+("烬冠月脊" if preview.crown else "失落月脊")
	item_title.add_theme_color_override("font_color",color)
	var change := bonus(item)-bonus(current)
	var score := change*5+LOOT.secondary_power(item)-LOOT.secondary_power(current)
	delta.text = "战力 %+d    攻击 %+d" % [score,change] if not active else "当前武器"
	delta.add_theme_color_override("font_color",GREEN if score>=0 else Color("#ff8a78"))
