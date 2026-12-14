extends "res://duo_check.gd"

var stage := 0
var original := 0
var spare := ""
var verifying := false


func _ready() -> void:
	super()
	verifying = "--class-test=wallet" in OS.get_cmdline_user_args()


func observe(_snapshot: Dictionary) -> void:
	pass


func fail(message: String) -> void:
	push_error("Forge stage %d: %s" % [stage,message])
	get_tree().quit(1)


func drive(trial: Node) -> void:
	var s: Dictionary = trial.state
	var first: bool = s.Seat==1
	var ui: Control = trial.ui
	var hero: Dictionary = s if first else s.Mate
	var partner: Dictionary = s.Mate if first else s
	var bag: Dictionary = hero.Field.Bag
	if s.Tick>850:
		fail("timeout")
		return
	if verifying or (not first and s.Cleared):
		if bag.get("Orders",0)==3 or verifying:
			if bag.Items.size()!=2 or bag.get("Orders",0)!=3 or bag.get("Gold",0)!=0 or bag.Items[1].get("Rank",0)!=2 or bag.Items[1].ID!=bag.Equipped or hero.Field.Attack!=84+bag.Items[1].Bonus+bag.Items[1].get("Edge",0)+6 or partner.Field.Bag.get("Gold",0)!=60:
				fail("inventory, attack or independent wallet mismatch")
				return
			print("PASS verified forge balances and +2 equipped, seat ",s.Seat)
			get_tree().quit()
		return
	if not s.Cleared:
		if ui.menu.visible:
			tap(ui,ui.cards[1 if first else 2])
			return
		# Reserve the second guardian for the visible client.
		if not first and s.Field.Pack==null:
			ui.clear_input()
			return
		super(trial)
		return
	if stage==0:
		if bag.Items.size()!=3 or bag.get("Gold",0)!=60:
			fail("missing second reward")
			return
		ui.clear_input()
		tap(ui,ui.switch_gear)
		original = hero.Field.Attack
		stage = 1
		mark = s.Tick
	elif stage==1 and s.Tick>mark+5:
		if not ui.curtain.visible or ui.can_recycle or not ui.can_enhance:
			fail("equipped protection")
			return
		record("forge")
		tap(ui,ui.enhance)
		stage = 2
	elif stage==2 and bag.get("Orders",0)==1:
		if bag.Gold!=30 or hero.Field.Attack!=original+3 or ui.can_enhance:
			fail("first rank or insufficient balance")
			return
		var index := 2 if bag.Items[1].ID==bag.Equipped else 1
		spare = bag.Items[index].ID
		tap(ui,ui.slots[index])
		tap(ui,ui.recycle)
		if not ui.prompt.visible:
			fail("confirmation missing")
			return
		tap(ui,ui.cancel)
		if ui.prompt.visible or ui.pending!="":
			fail("cancel sent an order")
			return
		tap(ui,ui.recycle)
		stage = 3
		mark = s.Tick
	elif stage==3 and s.Tick>mark+5:
		if not ui.prompt.visible or bag.Gold!=30 or bag.Items.size()!=3:
			fail("recycled too soon")
			return
		record("salvage")
		if s.Tick<=mark+13:
			return
		tap(ui,ui.confirm)
		stage = 4
	elif stage==4 and bag.get("Orders",0)==2:
		if bag.Gold!=60 or bag.Items.size()!=2 or bag.Items[1].ID==spare or not ui.can_enhance:
			fail("wrong item or price")
			return
		tap(ui,ui.enhance)
		stage = 5
		mark = s.Tick
	elif stage==5 and bag.get("Orders",0)==3 and s.Tick>mark+5:
		if bag.get("Gold",0)!=0 or hero.Field.Attack!=original+6 or hero.Field.Power!=5*hero.Field.Attack+hero.Field.MaxHP+3*hero.Field.get("Defense",0)+hero.Field.get("Spirit",0):
			fail("second rank or power")
			return
		record("upgraded")
		if s.Tick>mark+13:
			print("PASS touch enhance, cancel, salvage and enhance again")
			get_tree().quit()
