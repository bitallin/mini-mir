extends "res://trial_check.gd"

# A second client can also run this controller as a local practice partner.
var engaged := false
var saw_loot := false
var saw_mate := false
var saw_elite := false
var saw_win := false
var loot_owner := 0
var saw_claim := false
var wave := 0
var since := 0
var round_id := 0


func tap(ui: Control, node: Control) -> void:
	var center: Vector2 = node.get_global_rect().get_center()
	touch(ui,3,center,true)
	touch(ui,3,center,false)


func move_to(trial: Node, goal: Vector3) -> void:
	var ui: Control = trial.ui
	var s: Dictionary = trial.state
	var delta := (goal-Vector3(s.X,0,s.Z)).rotated(Vector3.UP,-trial.camera.rotation.y)
	var center: Vector2 = ui._stick.get_global_rect().get_center()
	if delta.length() < .25:
		touch(ui,1,center,false)
	else:
		var point: Vector2 = center + Vector2(delta.x,delta.z).limit_length() * 40.
		if ui._move_finger == -1:
			touch(ui,1,point,true)
		else:
			ui.drag(1,point)


func drive(trial: Node) -> void:
	var s: Dictionary = trial.state
	var f: Dictionary = s.Field
	var ui: Control = trial.ui
	var mate: Dictionary = s.Mate
	var first: bool = s.Seat == 1
	var attack := ui.strike.get_global_rect().get_center() as Vector2
	if s.Round != round_id:
		round_id = s.Round
		engaged = false
		if not trial.testing:
			saw_loot = false
		wave = 0
		mark = s.Tick
	if trial.testing:
		if not checked_layout:
			checked_layout = true
			if not ui.get_rect().encloses(trial.duo.team.get_global_rect()) or trial.duo.gear.common.is_empty() or trial.duo.gear.legendary.is_empty():
				push_error("Missing teammate model or panel")
				get_tree().quit(1)
				return
		if s.Tick>950 or s.EnemyHP!=mate.EnemyHP or s.Tick!=mate.Tick or f.Kills!=mate.Field.Kills:
			push_error("Duo desync or timeout %s" % s)
			get_tree().quit(1)
			return
		if s.Round == 2:
			if not (saw_loot and saw_mate and saw_elite and saw_win and saw_claim and f.HasMoon==(loot_owner==s.Seat)
					and mate.Field.HasMoon==(loot_owner!=s.Seat) and f.Level==2 and f.XP==50 and f.Kills==0):
				push_error("Incomplete shared hunt, seat=%d loot=%s mate=%s elite=%s win=%s drop=%s owner=%d" % [s.Seat,saw_loot,saw_mate,saw_elite,saw_win,saw_claim,loot_owner])
				get_tree().quit(1)
				return
			print("PASS duo seat %d: shared waves, threat, 600 HP, exclusive pickup by %d, rematch" % [s.Seat,loot_owner])
			get_tree().quit()
			return
		if mate.Swing>0:
			saw_mate = true
		if s.Warning>0 and s.Focus!=0:
			saw_elite = true
			if first:
				record("slam")
		if first and trial.field.ring.visible and trial.field.age>.22 and f.Pack!=null:
			record("pack")
	if s.Cleared:
		touch(ui,2,attack,false)
		if trial.testing:
			if not saw_win:
				saw_win = true
				print("seat %d confirmed elite damage %s, owner %d" % [s.Seat,s.Damage,s.Owner])
				if s.Damage.min()<=0 or s.Damage[0]+s.Damage[1]!=600 or f.Kills!=6 or s.Upgraded==mate.Upgraded:
					push_error("Invalid shared settlement")
					get_tree().quit(1)
					return
				mark = s.Tick
			if first and s.Tick > mark+26:
				tap(ui,ui.strike)
		return
	if s.HP == 0:
		ui.clear_input()
		return
	if s.Loot:
		touch(ui,2,attack,false)
		if s.DropID != "" and int(s.Owner) in [1,2]:
			saw_claim = true
		if not saw_loot:
			saw_loot = true
			mark = s.Tick
			loot_owner = s.Owner
		if first and s.Tick > mark+12:
			record("loot")
		if s.Owner == s.Seat:
			if not s.InRange:
				move_to(trial,trial.motion.enemy_at)
			elif s.Tick > mark+20:
				tap(ui,ui.strike)
		return
	if not engaged:
		if trial.testing and first:
			engaged = s.Tick >= mark+15
		else:
			engaged = (mate.InRange and not trial.classes) or mate.Swing>0 or mate.X > -.3 or mate.Field.Casts > 0 or mate.HP < mate.Field.MaxHP
		if not engaged:
			return
	var goal := Vector3(.91,0,-.68) if first else Vector3(2.32,0,.18)
	if trial.classes and f.Pack==null:
		goal = trial.motion.enemy_at + (Vector3(-1.27,0,.55) if first else Vector3(.08,0,1.33))
	move_to(trial,goal)
	if f.Respawn>0:
		touch(ui,2,attack,false)
		return
	if wave!=f.Wave:
		wave = f.Wave
		since = s.Tick
	var healer: bool = trial.classes and f.Job.ID=="taoist"
	if healer and ui.can_cast and (mate.HP<mate.Field.MaxHP or s.HP<f.MaxHP):
		tap(ui,ui.fire)
	if s.InRange and s.Tick>since+15:
		if ui.action_id==-1:
			touch(ui,2,attack,true)
		if ui.can_cast and not healer:
			tap(ui,ui.fire)
