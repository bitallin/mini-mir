package main

import (
	"fmt"
	"math"
	"math/rand"
	"testing"
	"time"
)

func continentBossRules() monsterRules {
	return monsterRules{
		DisplayName: "契约测试首领",
		Stats: monsterStats{
			MaxHP: 5000, AttackDamage: 10, MoveSpeedMps: 1.4, AggroRadiusM: 8, LeashRadiusM: 12,
			AttackRangeM: 2.8, AttackRadiusM: 3.2, AttackHalfAngleDeg: 180,
			BodyRadiusM: 1.0, StandoffRadiusM: 1.5, Shape: "ring",
		},
		Timings: monsterTimings{TelegraphTicks: 8, RecoverTicks: 6, RespawnTicks: 200},
		Boss: &bossRules{
			EnrageHPPercent: 40, EnrageMoveSpeedMultiplier: 1.2, EnrageDamageMultiplier: 1.3,
			CoopRadiusM: 10, NovaEveryAttacks: 2, NovaRadiusM: 4.2,
			NovaDamageMultiplier: 1.5, NovaBonusTicks: 4,
		},
	}
}

func TestSafeProfileRejectsMonstersAndSpawns(t *testing.T) {
	layout := testCombatLayout([]spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 8, Z: 0}})
	safe := *layout.Combat
	safe.ID = "combat.safe_test"
	safe.Safe = true
	safe.Monsters = map[string]monsterRules{}
	safe.Spawns = nil
	if err := validateCombatProfile(&safe); err != nil {
		t.Fatalf("empty safe profile should validate: %v", err)
	}
	withMonster := safe
	withMonster.Monsters = map[string]monsterRules{"monster.dummy": testPassiveRules()}
	if err := validateCombatProfile(&withMonster); err == nil {
		t.Fatal("safe profile with monsters must be rejected")
	}
	withSpawn := safe
	withSpawn.Spawns = []spawnDef{{ID: "actor.one", Monster: "monster.dummy", X: 8, Z: 0}}
	if err := validateCombatProfile(&withSpawn); err == nil {
		t.Fatal("safe profile with spawns must be rejected")
	}
}

func TestRoamBossCyclesHomeAndNovaRingUsesSnapshotFields(t *testing.T) {
	roam := [][2]float64{{5, 0}, {8, 0}, {6, 3}}
	layout := testCombatLayout([]spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 8, Z: 0}})
	layout.Combat.Monsters = map[string]monsterRules{"monster.boss": continentBossRules()}
	layout.Combat.Spawns = []spawnDef{{ID: "actor.boss", Monster: "monster.boss", X: 5, Z: 0, RoamPoints: roam}}
	if err := validateCombatProfile(layout.Combat); err != nil {
		t.Fatalf("boss layout rejected: %v", err)
	}
	world := newInstance(layout)
	world.combat.rng = rand.New(rand.NewSource(11))
	monster := world.combat.monsters[0]
	inRoam := func(x, z float64) bool {
		for _, point := range roam {
			if math.Hypot(point[0]-x, point[1]-z) < 1e-9 {
				return true
			}
		}
		return false
	}
	if !inRoam(monster.homeX, monster.homeZ) {
		t.Fatalf("boss did not start on a roam point: %.1f,%.1f", monster.homeX, monster.homeZ)
	}
	for i := 0; i < 6; i++ {
		oldX, oldZ := monster.homeX, monster.homeZ
		world.combat.placeMonsterAtHome(monster)
		if !inRoam(monster.homeX, monster.homeZ) {
			t.Fatalf("boss roam left the allowed points: %.1f,%.1f", monster.homeX, monster.homeZ)
		}
		if math.Hypot(monster.homeX-oldX, monster.homeZ-oldZ) < 0.5 {
			t.Fatalf("roam step stayed on the same point: %.1f,%.1f", oldX, oldZ)
		}
	}
	// Move the boss back to the arena centre and fight through two ring attacks.
	monster.homeX, monster.homeZ, monster.x, monster.z = 6, 0, 6, 0
	h := &combatHarness{t: t, world: world, now: time.Now()}
	token, _, _ := h.join()
	h.place(token, 3.8, 0)
	var windups []monsterState
	seen := map[string]bool{}
	for tick := 0; tick < 120 && len(windups) < 2; tick++ {
		h.step(1)
		for _, state := range h.client(token).latest.Combat.Monsters {
			if state.ID != "actor.boss" || state.State != combatStateWindup {
				continue
			}
			key := fmt.Sprintf("%s:%.1f:%d", state.Shape, state.RadiusM, state.WarningTotal)
			if !seen[key] {
				seen[key] = true
				windups = append(windups, state)
			}
		}
	}
	if len(windups) < 2 {
		t.Fatalf("expected basic ring and nova ring windups, got %+v", windups)
	}
	basic, nova := windups[0], windups[1]
	if basic.Shape != "ring" || math.Abs(basic.RadiusM-3.2) > 1e-6 || basic.WarningTotal != 8 {
		t.Fatalf("unexpected basic ring snapshot: %+v", basic)
	}
	if nova.Shape != "ring" || math.Abs(nova.RadiusM-4.2) > 1e-6 || nova.WarningTotal != 12 {
		t.Fatalf("unexpected nova ring snapshot: %+v", nova)
	}
	if nova.AttackCount != 2 {
		t.Fatalf("nova attack count not exposed: %+v", nova)
	}
}

func TestTradeServiceSwapsUnequippedPeerAndSkipsEquipped(t *testing.T) {
	layout := testCombatLayout([]spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 8, Z: 0}})
	profile := testGrowthProfile()
	profile.FirstDrop = "item.cryptbone_blade"
	profile.Items["item.cryptbone_blade"] = itemRules{
		ID: "item.cryptbone_blade", DisplayName: "蚀骨长刃", Asset: "asset.cryptbone_blade",
		Slot: "weapon", Rarity: "rare", AttackBonus: 12, TradePeer: "item.gravewarden_axe",
	}
	profile.Items["item.gravewarden_axe"] = itemRules{
		ID: "item.gravewarden_axe", DisplayName: "守墓战斧", Asset: "asset.gravewarden_axe",
		Slot: "weapon", Rarity: "rare", AttackBonus: 18, TradePeer: "item.cryptbone_blade",
	}
	if err := validateGrowthProfile(profile); err != nil {
		t.Fatalf("trade profile rejected: %v", err)
	}
	layout.Growth = profile
	layout.NPCs = []npcRules{{
		ID: "npc.merchant", Map: "map.test", PositionXZ: [2]float64{0, 0}, FacingXZ: [2]float64{1, 0},
		InteractionRadiusM: 2.6, Service: "trade",
	}}
	h := &combatHarness{t: t, world: newInstance(layout), now: time.Now()}
	token, _, _ := h.join()
	player := h.world.players[token]
	progress := h.world.growth.ensureProgress(player)
	progress.bag = append(progress.bag, ownedItem{ID: "drop.rare.1", Item: "item.cryptbone_blade"})
	versionBefore := player.fighter.version
	h.world.quests.interact(h.world, player, "npc.merchant")
	if progress.bag[1].Item != "item.gravewarden_axe" {
		t.Fatalf("trade did not swap peer item: %+v", progress.bag)
	}
	if player.fighter.version <= versionBefore {
		t.Fatal("trade did not dirty fighter checkpoint version")
	}
	h.step(2)
	state := h.snap(token)
	talk, ok := findEvent(state.Combat.Events, eventTalk)
	if !ok || talk.Reason != "traded" || talk.Item != "item.gravewarden_axe" || talk.Target != "npc.merchant" {
		t.Fatalf("expected traded talk event: %+v", state.Combat.Events)
	}
	// Equipped items are never traded; with no other eligible rare the merchant reports unavailable.
	progress.equipped = "drop.rare.1"
	h.world.quests.interact(h.world, player, "npc.merchant")
	if progress.bag[1].Item != "item.gravewarden_axe" {
		t.Fatalf("equipped item was traded: %+v", progress.bag)
	}
	h.step(2)
	state = h.snap(token)
	talk, ok = findEvent(state.Combat.Events, eventTalk)
	if !ok || talk.Reason != "trade_unavailable" {
		t.Fatalf("expected trade_unavailable talk event: %+v", state.Combat.Events)
	}
}

func TestCrossMapQuestKillUpdatesCarriedQuest(t *testing.T) {
	layout := testCombatLayout([]spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 8, Z: 0}})
	layout.WorldQuests = map[string]questRules{
		"quest.remote_kill": {
			ID: "quest.remote_kill", Map: "map.embermoon_city", GiverNPC: "npc.captain",
			Objectives: []questObjectiveRules{{Kind: "kill", Monster: "monster.bone_captain", Count: 1, Label: "击杀蚀骸队长"}},
			Reward:     questRewardRules{XP: 420},
		},
	}
	world := newInstance(layout)
	player := &player{position: position{ID: "7"}}
	player.questState = map[string]questRecord{
		"quest.remote_kill": {Status: questStatusActive, Progress: []int{0}},
	}
	world.quests.onKill(world, player, "monster.bone_captain")
	if player.questState["quest.remote_kill"].Progress[0] != 1 || player.questVersion != 1 {
		t.Fatalf("cross-map kill did not update carried quest: %+v v=%d", player.questState, player.questVersion)
	}
	view := world.quests.view(player)
	if view == nil || view.ID != "quest.remote_kill" || len(view.Progress) != 1 || view.Progress[0] != 1 {
		t.Fatalf("carried quest view missing: %+v", view)
	}
}
