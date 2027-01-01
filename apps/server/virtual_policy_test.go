package main

import (
	"math"
	"strconv"
)

// A review consumes one decision per successful inventory or skill action.
// Preview each new wearable in compatible slots without editing the bag.
func (r *vpRun) review() bool {
	p, g := r.p, r.w.growth
	pr := p.progress
	if r.redeem() {
		return true
	}
	var salvage []string
	// In long campaigns a full bag stops auto-pickup before it emits a denial.
	// Reserve a spare of each perfect template. Only opt into duplicate salvage
	// under pressure, never for enhanced, unique, locked or equipped gear.
	pressure := r.cfg.RecycleDuplicates && len(pr.bag)*4 >= g.capacity(pr)*3
	reserved := map[string]bool{}
	includePerfect := false
	for _, item := range pr.bag {
		def := g.profile.Items[item.Item]
		if def.Slot == "" || def.Starter || itemLevelReq(def) > pr.level || g.isEquipped(pr, item.ID) {
			continue
		}
		if !r.reviewed[item.ID] {
			r.reviewed[item.ID] = true
			best, key := gearScore(g, p), ""
			for _, slot := range g.slotsForCategory(def.Slot) {
				old := pr.equipment[slot]
				preferred := r.legacySlot(item.Item)
				if r.legacy != nil {
					equipped, _ := g.itemForInstance(pr, old)
					if preferred != "" && preferred != slot || r.legacySlot(equipped.ID) == slot && equipped.ID != item.Item {
						continue
					}
					if preferred == slot && equipped.ID != item.Item {
						key = slot
						break
					}
				}
				pr.equipment[slot] = item.ID
				if slot == slotWeapon {
					pr.equipped = item.ID
				}
				if score := gearScore(g, p); score > best {
					best, key = score, slot
				}
				if old == "" {
					delete(pr.equipment, slot)
				} else {
					pr.equipment[slot] = old
				}
				if slot == slotWeapon {
					pr.equipped = old
				}
			}
			if key != "" {
				r.act(actionInput{Action: "equip", ItemID: item.ID, Slot: key})
				return true
			}
		}
		if item.Locked || def.UniqueEffect != nil {
			continue
		}
		if item.Perfect {
			if !pressure || item.Enhance > 0 {
				continue
			}
			if !reserved[item.Item] {
				reserved[item.Item] = true
				continue
			}
			includePerfect = true
		}
		salvage = append(salvage, item.ID)
	}
	if len(salvage) >= 3 {
		r.act(actionInput{Action: "salvage", Items: salvage, IncludePerfect: includePerfect})
		return true
	}
	if g.talentPointsAvailable(pr) > 0 {
		for _, id := range r.cfg.Talents {
			node := g.character.Talents.Nodes[id]
			if pr.talents[id] >= node.MaxRank || pr.level < node.LevelReq {
				continue
			}
			ready := true
			for _, req := range node.Requires {
				ready = ready && pr.talents[req] > 0
			}
			if ready {
				r.act(actionInput{Action: "learn_talent", TalentID: id})
				return true
			}
		}
	}
	for i, id := range r.cfg.Quickbar {
		if pr.skills[id] > 0 && pr.quickbar[i] != id {
			r.act(actionInput{Action: "assign_skill", Slot: strconv.Itoa(i), SkillID: id})
			return true
		}
	}
	for _, upgrade := range []bool{false, true} {
		for _, id := range r.cfg.Skills {
			rule := r.w.combat.skills[id]
			level := pr.skills[id]
			if rule.LevelReq > pr.level || upgrade != (level > 0) {
				continue
			}
			cost, action := rule.LearnCost, "learn_skill"
			if upgrade {
				if level >= rule.MaxLevel || level > len(rule.UpgradeCosts) {
					continue
				}
				cost, action = rule.UpgradeCosts[level-1], "upgrade_skill"
			}
			if pr.skillPoints >= cost.Points && g.currency(pr, "gold") >= cost.Gold {
				r.act(actionInput{Action: action, SkillID: id})
				return true
			}
		}
	}
	for _, slot := range []string{"weapon", "armor", "helmet", "boots"} {
		owned, ok := g.ownedItemForInstance(pr, pr.equipment[slot])
		def := g.profile.Items[owned.Item]
		if !ok || def.Starter || owned.Enhance >= g.enhanceCap(def) || g.profile.Enhance == nil {
			continue
		}
		cost := g.profile.Enhance.Costs[owned.Enhance]
		can := g.currency(pr, "gold") >= cost.Gold
		for id, amount := range cost.Currencies {
			can = can && g.currency(pr, id) >= amount
		}
		for _, m := range cost.Items {
			can = can && g.availableItemCount(pr, m.Item) >= m.Count
		}
		if can {
			r.act(actionInput{Action: "enhance", ItemID: owned.ID})
			return true
		}
	}
	r.nextReview = r.ticks + r.profile.ReviewSeconds*vpHz
	return false
}

func (r *vpRun) travel(target string, x, z float64) {
	p := r.p
	if p.autoHunt {
		r.act(actionInput{Action: "auto"})
		return
	}
	if p.fighter.attackHeld {
		r.act(actionInput{Action: "attack"})
		return
	}
	if p.nav == nil && p.fighter.swing == 0 {
		r.act(actionInput{Action: "navigate", TargetMap: target, NavX: x, NavZ: z})
	}
}
func (r *vpRun) visit(id string) {
	npc := r.maps[r.cfg.Home].layout.NPCs
	for _, n := range npc {
		if n.ID != id {
			continue
		}
		x, z := n.PositionXZ[0], n.PositionXZ[1]
		if r.w.mapID != r.cfg.Home || math.Hypot(r.p.X-x, r.p.Z-z) > n.InteractionRadiusM {
			r.travel(r.cfg.Home, x, z)
		} else {
			r.act(actionInput{Action: "interact", NPCID: id})
		}
		return
	}
}

func (r *vpRun) think() {
	p, w, cfg := r.p, r.w, r.cfg
	if w.combat.isStunned(p.fighter) {
		return
	}
	if !p.progress.supplyKitGranted {
		r.visit(cfg.Supply)
		return
	}
	if p.fighter.hp*100 <= p.fighter.maxHP*r.profile.PotionPercent {
		for _, item := range p.progress.bag {
			if use := w.growth.profile.Items[item.Item].Use; use != nil && use.HealHP > 0 {
				r.act(actionInput{Action: "use", ItemID: item.ID})
				return
			}
		}
	}
	if r.ticks >= r.nextReview && r.review() {
		return
	}
	if p.nav != nil && p.nav.mode == "portal" {
		return
	}
	idx := r.out.Quests
	target := cfg.Training[len(cfg.Training)-1]
	wanted := ""
	if idx < len(r.quests) {
		id := r.quests[idx]
		rec, accepted := p.questState[id]
		if accepted {
			for j, obj := range w.layout.WorldQuests[id].Objectives {
				if rec.Progress[j] < obj.Count {
					wanted = obj.Monster
					break
				}
			}
		}
		if wanted == "" {
			r.out.Objective = id
			r.visit(cfg.Guide)
			return
		}
		target = cfg.Destinations[idx]
		if target != w.mapID {
			if _, reason := w.planPortalRoute(target, p.progress.level); reason == "level_too_low" {
				wanted = ""
				for j := idx; j >= 0; j-- {
					if _, why := w.planPortalRoute(cfg.Training[j], p.progress.level); why == "" {
						target = cfg.Training[j]
						break
					}
				}
			}
		}
	}
	target = r.legacyMap(target)
	r.out.Objective = target + " " + wanted
	if target != w.mapID {
		pos := r.maps[target].layout.Spawn
		r.travel(target, pos[0], pos[1])
		return
	}
	r.hunt(wanted)
}

// Patrol authored encounter landmarks, never the randomized live positions.
// In sight, follow the same radius used to build the player's snapshot.
func (r *vpRun) hunt(wanted string) {
	w, p := r.w, r.p
	f := p.fighter
	manual := r.profile.Name == "manual"
	assist := r.profile.Name == "assisted"
	radius := w.snapshotRadius(p)
	var target *combatMonster
	objectiveVisible := false
	best, dist := math.Inf(1), math.Inf(1)
	for _, m := range w.combat.monsters {
		d := math.Hypot(m.x-p.X, m.z-p.Z)
		if m.hp <= 0 || d > radius {
			continue
		}
		score := d
		if m.template == wanted {
			objectiveVisible = true
			score -= 24
		}
		if d <= w.combat.rules.AttackRangeM {
			score -= 12
		}
		if score < best {
			best, dist, target = score, d, m
		}
	}
	if r.patrolling && p.nav != nil && (target == nil || wanted != "" && target.template != wanted) {
		return
	}
	r.patrolling = false
	if manual || assist {
		for _, d := range w.growth.drops {
			if (d.Owner == "" || d.Owner == p.ID) && math.Hypot(d.X-p.X, d.Z-p.Z) <= w.growth.profile.Player.PickupRangeM && w.growth.canFit(p.progress, d.Item, 1) {
				r.act(actionInput{Action: "pickup", DropID: d.ID})
				return
			}
		}
	}
	if target != nil && (manual || assist) && dist <= w.combat.character.Rules.MoonlightBurstRadiusM && f.moonlight >= w.combat.character.Rules.MoonlightCostMin && !w.combat.nav.inSafeZone(p.X, p.Z) {
		r.act(actionInput{Action: "moonlight"})
		return
	}
	if manual && target != nil && (target.template == wanted || r.ticks < r.nextPatrol || wanted == "") {
		if target.warning > 0 && target.warning <= 12 && target.target == p.ID && dist < 3.5 && w.combat.profile.Monsters[target.template].Boss != nil {
			w.applyInput(vpToken, r.peer, p.inputSeq+1, p.X-target.x, p.Z-target.z, w.now)
			r.out.Inputs["evade"]++
			return
		}
		if dist <= w.combat.rules.TargetSelectRangeM && !w.combat.nav.inSafeZone(p.X, p.Z) {
			if f.selectedTarget != target.id {
				r.act(actionInput{Action: "target", Target: target.id})
				return
			}
			if f.swing <= actionBufferWindowTicks && f.bufferedSkill == "" {
				for _, id := range p.progress.quickbar {
					skill := w.combat.skills[id]
					if p.progress.skills[id] > 0 && f.cooldown(id) == 0 && (skill.SelfBuff == "" || f.buffs[skill.SelfBuff] == 0) && f.mp >= skill.ManaCost && dist <= skill.RangeM {
						r.act(actionInput{Action: "skill", SkillID: id})
						return
					}
				}
			}
			if dist <= w.combat.rules.AttackRangeM+0.02 {
				if !f.attackHeld || p.nav != nil {
					r.act(actionInput{Action: "attack", Held: true})
				}
				return
			}
		}
		if p.nav != nil && math.Hypot(p.nav.targetX-target.x, p.nav.targetZ-target.z) > 3 {
			r.act(actionInput{Action: "nav_cancel"})
			return
		}
		r.travel(w.mapID, target.x, target.z)
		return
	}
	if p.nav != nil {
		return
	}
	if assist && target != nil && target.template == wanted && dist > 3 {
		r.travel(w.mapID, target.x, target.z)
		return
	}
	// A routine map check must not pull auto-hunt off a visible objective.
	if manual || (r.ticks >= r.nextPatrol && !objectiveVisible) {
		if p.autoHunt {
			r.act(actionInput{Action: "auto"})
			return
		}
		if manual && r.maps[w.mapID].random {
			points := r.maps[w.mapID].sweep
			if f.attackHeld {
				r.act(actionInput{Action: "attack"})
				return
			}
			for range points {
				spot := points[r.waypoint%len(points)]
				r.waypoint++
				if math.Hypot(p.X-spot.x, p.Z-spot.z) < 5 {
					continue
				}
				r.travel(w.mapID, spot.x, spot.z)
				r.patrolling = p.nav != nil
				r.nextPatrol = r.ticks + 10*vpHz
				return
			}
		}
		points := w.combat.profile.Spawns
		for n := 0; n < len(points); n++ {
			spot := points[r.waypoint%len(points)]
			r.waypoint++
			if (wanted == "" || spot.Monster == wanted || r.waypoint > len(points) && r.maps[w.mapID].random) && math.Hypot(p.X-spot.X, p.Z-spot.Z) > 2 {
				r.nextPatrol = r.ticks + 45*vpHz
				r.travel(w.mapID, spot.X, spot.Z)
				r.patrolling = p.nav != nil
				return
			}
		}
		r.nextPatrol = r.ticks + 10*vpHz
	}
	if !manual && !p.autoHunt {
		r.act(actionInput{Action: "auto", Enabled: true})
	}
}
