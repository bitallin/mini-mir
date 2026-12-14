extends "res://duo_check.gd"

var phase := ""
var begun := false
var roll := 0
var stage := 0


func _ready() -> void:
	super()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--career-test="):
			phase = arg.trim_prefix("--career-test=")


func fail_check(message: String) -> void:
	push_error("Career %s stage %d: %s" % [phase,stage,message])
	get_tree().quit(1)


func drive(trial: Node) -> void:
	var s: Dictionary = trial.state
	var ui: Control = trial.ui
	var first: bool = s.Seat==1
	var player: Dictionary = s if first else s.Mate
	var bag: Dictionary = player.Field.Bag
	if s.Tick>700:
		fail_check("timeout")
		return
	if not begun:
		begun = true
		if not ui.get_rect().encloses(ui.frame.get_global_rect()):
			fail_check("panel outside viewport")
			return
		if phase=="claim" and (not s.Loot or s.Owner!=1 or bag.Items.size()!=1):
			fail_check("ground reward not restored")
			return
		if phase=="restore" and (s.Loot or bag.Items.size()!=2 or bag.Equipped!="starter" or player.Field.Attack!=68):
			fail_check("equipment not restored")
			return
	if phase=="drop":
		if s.Loot:
			if s.Owner!=1 or player.Field.XP!=50 or s.Ground.ID!=s.DropID:
				fail_check("unexpected drop")
				return
			if stage==0:
				stage = 1
				mark = s.Tick
			if first and s.Tick>mark+11:
				record("ground")
			if s.Tick>mark+20:
				print("PASS persisted pending reward seat=",s.Seat," bonus=",s.Ground.Bonus)
				get_tree().quit()
			return
		# Reserve the elite for seat one to exercise its inventory deterministically.
		if not first and s.Field.Pack==null:
			ui.clear_input()
			return
		super(trial)
		return
	if player.Field.Level!=2 or player.Field.XP!=50:
		fail_check("progress not restored")
		return
	if phase=="claim" and s.Loot:
		roll = s.Ground.Bonus
		if first:
			if not s.InRange:
				move_to(trial,Vector3(2.14,0,-1.22))
			else:
				ui.clear_input()
				tap(ui,ui.strike)
		return
	if bag.Items.size()!=2 or (phase=="claim" and roll!=bag.Items[1].Bonus):
		fail_check("roll changed or item duplicated")
		return
	if not first:
		if (phase=="claim" and not player.Upgraded) or (phase=="restore" and player.Upgraded):
			print("PASS teammate confirmed ",phase)
			get_tree().quit()
		return
	if stage==0:
		if phase=="claim" and not s.Upgraded:
			fail_check("upgrade missing")
			return
		tap(ui,ui.switch_gear)
		mark = s.Tick
		stage = 1
	elif stage==1 and s.Tick>mark+5:
		tap(ui,ui.slots[0 if phase=="claim" else 1])
		mark = s.Tick
		stage = 2
	elif stage==2 and s.Tick>mark+9:
		if not ui.curtain.visible or not ui.ready_to_equip:
			fail_check("could not compare")
			return
		record("compare" if phase=="restore" else "stored")
		tap(ui,ui.equip_button)
		stage = 3
		mark = s.Tick
	elif stage==3 and s.Tick>mark+10 and s.Upgraded==(phase=="restore"):
		var expected := 68 + (int(bag.Items[1].Bonus) if s.Upgraded else 0)
		if s.Field.Attack!=expected or s.Field.Power!=5*expected+140:
			fail_check("attribute mismatch")
			return
		if phase=="restore":
			record("equipped")
		stage = 4
		mark = s.Tick
	elif stage==4 and s.Tick>mark+6:
		print("PASS ",phase," revision=",s.Revision," bonus=",bag.Items[1].Bonus," attack=",s.Field.Attack," power=",s.Field.Power)
		get_tree().quit()
