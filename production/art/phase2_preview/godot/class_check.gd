extends "res://duo_check.gd"

var phase := ""
var started := false
var frozen := false
var frozen_at := -1
var protected_player := false
var injured_at := -1
var healed := false
var meteor := false
var fire_ring := false
var recorded_drop := 0
var heard_warrior := false
var heard_mage := false
var heard_taoist := false
var heard_meteor := false
var heard_ring := false


func _ready() -> void:
	super()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--class-test="):
			phase = arg.trim_prefix("--class-test=")


# Observe every authoritative tick, including those between rendered frames.
func observe(data: Dictionary) -> void:
	if data.Foe.Boss and data.Warning>0:
		meteor = meteor or data.Foe.Skill=="meteor"
		fire_ring = fire_ring or (data.Foe.Phase==2 and data.Foe.Skill=="ring")
	var hero: Dictionary = data if data.Seat==1 else data.Mate
	if phase=="frost" and frozen_at<0 and data.Field.Pack!=null and hero.Field.Casts>0:
		for h in data.Field.Pack:
			if h.get("Frozen",0)>0 and h.HP==55 and Vector2(hero.X-h.X,hero.Z-h.Z).length()>1.8:
				frozen_at = data.Tick
	if phase!="guard":
		return
	var support: Dictionary = data.Mate if data.Seat==1 else data
	if hero.HP<hero.Field.MaxHP and injured_at<0:
		injured_at = data.Tick
	if injured_at>=0 and hero.Field.get("Healed",0)>0 and support.Field.Casts>0:
		healed = true


func drive(trial: Node) -> void:
	var s: Dictionary = trial.state
	var sounds: Array = trial.sfx.history
	heard_warrior = heard_warrior or sounds.has("skill_warrior")
	heard_mage = heard_mage or sounds.has("skill_mage")
	heard_taoist = heard_taoist or sounds.has("skill_taoist")
	heard_meteor = heard_meteor or sounds.has("boss_meteor")
	heard_ring = heard_ring or sounds.has("boss_ring")
	var first: bool = s.Seat==1
	var hero: Dictionary = s if first else s.Mate
	var support: Dictionary = s.Mate if first else s
	var ui: Control = trial.ui
	if trial.seq>=s.Tick:
		push_error("Input queue exceeded one command per authoritative tick")
		get_tree().quit(1)
		return
	if s.Tick>950 or support.Field.Job.ID!="taoist":
		push_error("Class check %s, seat %d, boss=%s, enemy=%d, party=%d/%d, cleared=%s, loot=%s, partner=%s" % [phase,s.Seat,s.Foe.Boss,s.EnemyHP,hero.HP,support.HP,s.Cleared,s.Loot,support.Field.Job.ID])
		get_tree().quit(1)
		return
	if phase=="resume":
		if s.Round==2:
			if s.Foe.Boss or s.Field.Kills!=0 or s.Field.Pack==null or not s.Upgraded or not s.Mate.Upgraded or hero.Field.Job.ID!="mage":
				push_error("bad rematch after boss")
				get_tree().quit(1)
				return
			print("PASS restored classes and crown, equipped once and rematched, seat ",s.Seat)
			get_tree().quit()
			return
		if hero.Field.Job.ID!="mage" or s.Field.Level!=2 or s.Field.XP!=50 or not s.Foe.Boss:
			push_error("class, boss or XP lost")
			get_tree().quit(1)
			return
		if s.Cleared:
			var bag: Dictionary = s.Field.Bag if s.Owner==s.Seat else s.Mate.Field.Bag
			if bag.Items.size()!=2 or bag.Items[1].Kind!="crown" or bag.Equipped!=bag.Items[1].ID or ui.challenge.visible:
				push_error("missing equipped crown or repeat challenge allowed")
				get_tree().quit(1)
				return
			if recorded_drop==0:
				recorded_drop = s.Tick
				tap(ui,ui.switch_gear)
			if s.Owner==s.Seat and s.Tick>recorded_drop+3:
				if ui.boost.text!=ui.LOOT.lines(bag.Items[1]) or not ui.item_title.text.begins_with(ui.LOOT.GRADES[ui.LOOT.grade(bag.Items[1])]):
					push_error("crown detail lost affixes or grade")
					get_tree().quit(1)
					return
				record("crown")
			if s.Tick>recorded_drop+12 and first:
				if ui.curtain.visible:
					tap(ui,ui.exit_button)
				else:
					tap(ui,ui.strike)
			return
		if not s.Loot or s.Field.HasMoon==s.Mate.Field.HasMoon:
			push_error("guardian loot or pending crown lost")
			get_tree().quit(1)
			return
		super(trial)
		return
	if s.Foe.Boss:
		if s.Loot:
			if not meteor or not fire_ring or not heard_meteor or not heard_ring \
					or s.Damage[0]+s.Damage[1]!=1800 or s.Ground.Kind!="crown" \
					or s.Ground.Bonus!=40 or ui.LOOT.grade(s.Ground)<2:
				push_error("boss phase, warning cues or settlement missing: " + str(trial.sfx.history))
				get_tree().quit(1)
				return
			if recorded_drop==0:
				recorded_drop = s.Tick
			if first and s.Tick>recorded_drop+11:
				record("reward")
			if s.Tick>recorded_drop+20:
				print("PASS boss phases, 1800 damage and crown on ground, seat ",s.Seat)
				get_tree().quit()
			return
		if s.Warning>0 and s.Foe.Skill!="slam":
			var area: MeshInstance3D = trial.boss.danger
			var radius := area.get_aabb().size.x*area.scale.x*.5
			if not area.visible or not is_equal_approx(radius,s.Foe.Radius) or not Vector2(area.position.x,area.position.z).is_equal_approx(Vector2(s.Foe.CastX,s.Foe.CastZ)):
				push_error("warning disagrees with combat geometry")
				get_tree().quit(1)
				return
			if first and s.Warning<s.Foe.Total-7:
				record(s.Foe.Skill)
		super(trial)
		return
	if s.Cleared and saw_win and s.Tick>mark+8:
		if not ui.challenge.visible:
			push_error("missing challenge button")
			get_tree().quit(1)
			return
		if first:
			record("challenge")
			if s.Tick>mark+17:
				tap(ui,ui.challenge)
		return
	if not started:
		if first:
			if not ui.menu.visible:
				push_error("missing class selection")
				get_tree().quit(1)
				return
			for item in ui.cards:
				if not ui.get_rect().encloses(item.get_global_rect()):
					push_error("class panel outside viewport")
					get_tree().quit(1)
					return
			if phase=="guard":
				record("choose")
			if s.Tick<12:
				return
			tap(ui,ui.cards[0 if phase=="guard" else 1])
		started = true
		return
	if phase=="guard":
		if (first and ui.menu.visible) or (not first and hero.X<-.6):
			return
		move_to(trial,Vector3(.91,0,-.68) if first else Vector3(.8,0,.92))
		if first and s.InRange and s.Field.Casts==0:
			tap(ui,ui.fire)
		if hero.Field.get("Ward",0)>0:
			protected_player = true
			if first and trial.field.age>.28 and trial.field.age<.9:
				record("ward")
		if not first and injured_at>=0 and s.Tick>injured_at+6 and ui.can_cast:
			tap(ui,ui.fire)
		if protected_player and healed:
			if first and trial.duo.age>.41 and trial.duo.age<1.:
				record("heal")
			if support.Field.FireCD<84:
				if not (heard_warrior and heard_taoist):
					push_error("Missing class cast cues: " + str(trial.sfx.history))
					get_tree().quit(1)
					return
				print("PASS warrior ward and teammate heal, seat ",s.Seat)
				get_tree().quit()
		return
	if s.Round==1 and not frozen:
		if hero.Field.Job.ID!="mage" or (first and ui.menu.visible):
			return
		if first and hero.Field.Casts==0:
			tap(ui,ui.fire)
		if frozen_at>=0 and s.Tick>=frozen_at+10:
			if first:
				record("frost")
			frozen = true
			if not heard_mage:
				push_error("Missing mage cast cue: " + str(trial.sfx.history))
				get_tree().quit(1)
				return
			print("PASS ranged frost, seat ",s.Seat)
		return
	super(trial)
