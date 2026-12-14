extends "res://bag_panel.gd"

var wallet: Label
var boost: Label
var enhance: Panel
var enhance_text: Label
var recycle: Panel
var price: Label
var prompt: ColorRect
var confirm: Panel
var cancel: Panel
var summary: Label
var ranks: Array[Label] = []
const ORDERS := ["enhance","salvage","wear","remove","wear_all","temper"]
var submitted_action := ""
var order := 0
var waiting := false
var protected_id := ""
var can_enhance := false
var can_recycle := false
var notice := ""
var notice_until := 0


func _ready() -> void:
	super()
	wallet = label(frame,Rect2(187,9,129,35),"",15,AMBER,CENTER,true)
	for slot in slots:
		ranks.append(label(slot,Rect2(46,1,33,17),"",12,AMBER,CENTER,true))
	var card := equip_button.get_parent() as Panel
	preview.position = Vector2(4,4)
	preview.size = Vector2(78,78)
	item_title.position = Vector2(79,10)
	item_title.size.x = 182
	item_title.add_theme_font_size_override("font_size",16)
	item_detail.position = Vector2(79,42)
	item_detail.size.x = 182
	delta.position.y = 80
	boost = label(card,Rect2(1,109,266,25),"",12,GOLD,CENTER)
	enhance = plate(card,Rect2(13,144,242,48),Color("#743421"),GOLD,4)
	enhance_text = label(enhance,Rect2(0,0,242,48),"",14,PAPER,CENTER,true)
	equip_button.position = Vector2(13,208)
	equip_button.size.x = 114
	equip_text.size.x = 114
	recycle = plate(card,Rect2(141,208,114,48),Color("#30252c"),BRASS,4)
	price = label(recycle,Rect2(0,0,114,48),"",13,GOLD,CENTER,true)
	prompt = ColorRect.new()
	prompt.color = Color("#08070bdc")
	place(curtain,prompt,Rect2(Vector2.ZERO,curtain.size))
	prompt.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var sheet := plate(prompt,Rect2((size.x-400)/2,(size.y-230)/2,400,230),Color("#20181d"),BRASS,6)
	sheet.set_anchors_preset(PRESET_CENTER,false)
	label(sheet,Rect2(0,12,400,34),"确认回收",19,GOLD,CENTER,true)
	summary = label(sheet,Rect2(8,47,384,66),"",15,PAPER,CENTER,true)
	label(sheet,Rect2(6,112,388,24),"装备将永久移除，已消耗的强化金币不返还",13,Color("#ff9e80"),CENTER)
	cancel = plate(sheet,Rect2(24,156,164,50))
	label(cancel,Rect2(0,0,164,50),"取消",15,PAPER,CENTER,true)
	confirm = plate(sheet,Rect2(212,156,164,50),Color("#782c24"),GOLD)
	label(confirm,Rect2(0,0,164,50),"确认回收",15,GOLD,CENTER,true)
	prompt.hide()


func clear_input() -> void:
	super()
	if prompt:
		prompt.hide()
	protected_id = ""


func _input(event: InputEvent) -> void:
	if prompt.visible and event is InputEventKey and event.pressed and event.keycode==KEY_ESCAPE:
		clear_input()
		return
	super(event)


func zone(point: Vector2) -> int:
	if curtain.visible:
		if prompt.visible:
			if confirm.get_global_rect().has_point(point):
				return 10
			return 11 if cancel.get_global_rect().has_point(point) else -1
		if enhance.get_global_rect().has_point(point):
			return 8
		if recycle.get_global_rect().has_point(point):
			return 9
	return super(point)


func activate_zone(index: int) -> void:
	if index==11:
		clear_input()
		return
	if index==6 or index<0:
		super(index)
		return
	if waiting:
		return
	if index<8:
		notice_until = 0
		super(index)
		return
	var bag: Dictionary = last.Field.Bag
	var item: Dictionary = bag.Items[selected]
	if index==9 and can_recycle:
		protected_id = item.ID
		summary.text = "%s    攻击 +%d\n获得 %d 金币" % [item_title.text,bonus(item),last.Forge.Salvage[item.Kind]]
		if LOOT.grade(item):
			summary.text = "%s    攻击 +%d\n%s    ·    返还 %d 金币" % [item_title.text,bonus(item),LOOT.lines(item),last.Forge.Salvage[item.Kind]]
		prompt.show()
	elif index==10:
		var valid: bool = prompt.visible and can_recycle and protected_id==item.ID
		clear_input()
		if valid:
			pending = "salvage"
	elif index==8 and can_enhance:
		pending = "enhance"
	if pending in ["salvage","enhance"]:
		item_id = item.ID
		order = int(bag.get("Orders",0))+1


func take_action() -> String:
	if pending in ORDERS:
		submitted_action = pending
		pending = ""
		waiting = true
		return submitted_action
	return super()


func reward(kills: int, new_level: int) -> void:
	super(kills,new_level)
	gain.text += "    +%d 金币" % (kills*last.Forge.HoundGold)


func display(state: Dictionary) -> void:
	var bag: Dictionary = state.Field.Bag
	if waiting and (bag.get("Orders",0)>=order or state.Result=="denied"):
		waiting = false
		notice_until = state.Tick+44
		if bag.get("Orders",0)<order:
			notice = "操作未完成，请检查装备和战斗状态"
		elif submitted_action in ["wear","remove","wear_all","temper"]:
			notice = {"wear":"已穿戴","remove":"已卸下","wear_all":"已穿戴全部装备","temper":"强化成功"}[submitted_action]
		elif bag.Items.size()<last.Field.Bag.Items.size():
			notice = "已回收    金币 +%d" % (bag.Gold-last.Field.Bag.get("Gold",0))
			selected = 0
			for i in bag.Items.size():
				if bag.Items[i].ID==bag.Equipped:
					selected = i
		else:
			notice = "强化成功    装备攻击 +%d" % state.Forge.Attack
	super(state)
	messages[1].text += "    ·    金币 %d" % bag.get("Gold",0)


func refresh() -> void:
	super()
	var f: Dictionary = last.Field
	var bag: Dictionary = f.Bag
	var item: Dictionary = bag.Items[selected]
	var rules: Dictionary = last.Forge
	var rank := int(item.get("Rank",0))
	var gold := int(bag.get("Gold",0))
	var safe: bool = last.HP>0 and last.Swing==0 and not last.Loot and (last.Cleared or not f.get("Locked",false))
	var active: bool = bag.Equipped==item.ID
	var capped: bool = rank>=rules.Costs.size()
	var cost := 0 if capped else int(rules.Costs[rank])
	can_enhance = safe and not waiting and preview.rare and not capped and gold>=cost
	can_recycle = safe and not waiting and preview.rare and not active
	if prompt.visible and (not can_recycle or protected_id!=item.ID):
		clear_input()
	wallet.text = "金币  %d" % gold
	for i in ranks.size():
		var tier := int(bag.Items[i].get("Rank",0)) if i<bag.Items.size() else 0
		ranks[i].text = "+%d" % tier if tier>0 else ""
	var quality := LOOT.grade(item)
	boost.add_theme_color_override("font_color",LOOT.COLORS[quality] if quality else GOLD)
	if preview.rare:
		item_detail.text = "基础 +%d    强化 +%d" % [item.Bonus,rank*rules.Attack]
		boost.text = "强化  +%d / %d    ·    攻击 +%d" % [rank,rules.Costs.size(),bonus(item)]
		if quality:
			boost.text = LOOT.lines(item)
			delta.text = "已穿戴    ·    攻击 +%d" % bonus(item) if active else delta.text
		enhance_text.text = "强化至 +%d    ·    %d 金币" % [rank+1,cost]
		if capped:
			enhance_text.text = "已强化至上限"
		elif gold<cost:
			enhance_text.text = "强化至 +%d    ·    还差 %d 金币" % [rank+1,cost-gold]
		price.text = "回收 +%d 金币" % rules.Salvage[item.Kind] if not active else "穿戴保护"
	else:
		boost.text = "击败精英可获得稀有装备"
		enhance_text.text = "初始装备无法强化"
		price.text = "初始保护"
	enhance.modulate = Color.WHITE if can_enhance else Color("#94868a")
	recycle.modulate = Color.WHITE if can_recycle else Color("#94868a")
	if not safe:
		status.text = "接战前或结算后可强化和回收"
	elif last.Tick<notice_until:
		status.text = notice
	elif item.get("Spirit",0)>0:
		status.text = "咒力提高技能伤害和治疗量"
	elif quality:
		status.text = "锋锐提高攻击    ·    铁壁提高防御"
	else:
		status.text = "每级攻击 +%d    ·    回收可腾出格位" % rules.Attack
