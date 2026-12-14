extends "res://duo_check.gd"

var step_id := 0
var restore := false
var attack := 0
var since_tick := 0


func _ready() -> void:
	super()
	restore = "--class-test=worn" in OS.get_cmdline_user_args()


func observe(_data: Dictionary) -> void:
	pass


func fail(message: String) -> void:
	push_error("Relic check %d failed at %d: %s" % [step_id,since_tick,message])
	get_tree().quit(1)


func drive(trial: Node) -> void:
	var s: Dictionary = trial.state
	var ui: Control = trial.ui
	var first: bool = s.Seat==1
	var f: Dictionary = s.Field
	var bag: Dictionary = f.Bag
	var owned: Dictionary = bag.get("Relics",{})
	if s.Tick>350 or owned.size()!=4:
		fail("timeout or lost relics")
		return
	if ui.menu.visible:
		tap(ui,ui.cards[1 if first else 2])
		return
	var weapon: Dictionary = bag.Items[1]
	var guard := int(weapon.get("Guard",0))
	if restore:
		var expected := 84+int(bag.Items[1].Bonus)+int(bag.Items[1].get("Rank",0))*3+17+int(weapon.get("Edge",0))
		if f.Attack!=expected or f.get("Defense",0)!=guard+(19 if first else 21) or f.get("SetCount",0)!=4 or f.Power!=5*expected+f.MaxHP+3*f.Defense+weapon.get("Spirit",0):
			fail("restored attack, defense or power")
			return
		if first and s.Tick>12:
			record("worn")
		if s.Tick>22:
			print("PASS persistent loadout, seat ",s.Seat)
			get_tree().quit()
		return
	if ui.waiting:
		return
	if step_id==0:
		if f.get("Defense",0)!=guard:
			fail("unexpected auto-equip")
			return
		attack = f.Attack
		tap(ui,ui.switch_gear)
		tap(ui,ui.tabs_gear[1])
		if not ui.page.visible or not ui.get_rect().encloses(ui.set_panel.get_global_rect()) or not ui.get_rect().encloses(ui.tabs_gear[1].get_global_rect()):
			fail("equipment page inaccessible")
			return
		tap(ui,ui.parts[0])
		if first:
			tap(ui,ui.all_parts)
		else:
			tap(ui,ui.upgrade)
		step_id = 1
		since_tick = s.Tick
	elif step_id==1 and s.Tick>since_tick+4:
		if first:
			if f.get("Defense",0)!=guard+19 or f.Attack!=attack+17:
				fail("equip all")
				return
			tap(ui,ui.parts[1])
			tap(ui,ui.wear)
		else:
			if bag.Gold!=30 or owned.helm.Rank!=1 or f.get("Defense",0)!=guard:
				fail("unequipped refinement")
				return
			tap(ui,ui.all_parts)
		step_id = 2
		since_tick = s.Tick
	elif step_id==2 and s.Tick>since_tick+6:
		if first:
			if f.get("Defense",0)!=guard+9 or f.Attack!=attack+11 or f.SetCount!=3 or owned.armor.Worn:
				fail("unequip armor")
				return
			record("remove")
			if s.Tick<=since_tick+14:
				return
			tap(ui,ui.wear)
		elif f.get("Defense",0)!=guard+21 or f.Attack!=attack+17:
			fail("equipped refined helm")
			return
		step_id = 3
		since_tick = s.Tick
	elif step_id==3 and s.Tick>since_tick+7:
		if f.get("Defense",0)!=guard+(19 if first else 21) or f.get("SetCount",0)!=4 or f.Attack!=attack+17:
			fail("incorrect loadout")
			return
		if first:
			record("loadout")
		elif DisplayServer.get_name()!="headless":
			record("helm")
		if s.Tick>since_tick+21:
			print("PASS touch relics, seat ",s.Seat," defense ",f.Defense," attack ",f.Attack)
			get_tree().quit()
