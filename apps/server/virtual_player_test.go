package main

import (
	"encoding/json"
	"fmt"
	"math"
	"math/rand"
	"os"
	"slices"
	"testing"
	"time"
)

type vpProfile struct {
	Name                                        string
	DecisionTicks, ReviewSeconds, PotionPercent int
}
type vpConfig struct {
	Legacy                                                  *legacyRules   `json:",omitempty"`
	RecycleDuplicates                                       bool           `json:",omitempty"`
	Economy                                                 *economyConfig `json:",omitempty"`
	Checkpoints                                             []int
	Home, Guide, Supply                                     string
	Maps, Destinations, Training, Skills, Talents, Quickbar []string
	Core                                                    struct{ WeaponTier, SetPieces int }
	Profiles                                                []vpProfile
	Seed                                                    int64
	Runs, LimitMinutes, StallMinutes                        int
}
type vpArea struct {
	MovementTicks, SwingTicks, DeadTicks, AutoTicks, XP, Loot      int
	Ticks, Kills, Deaths, Pickups, Respawns, Casts, Warnings, Hits int
	Distance                                                       float64
}
type vpDeath struct {
	Seconds, X, Z float64
	Map, Killer   string
}
type vpPoint struct {
	Seconds                           float64
	Level, Kills, Deaths, Attack, EHP int
	Map, Event                        string
}
type labCheckpoint struct {
	Threshold int
	Seconds   float64
	State     *playerProgressState
}
type vpOutcome struct {
	Family                                string          `json:",omitempty"`
	Economy                               *economyLog     `json:",omitempty"`
	Checkpoints                           []labCheckpoint `json:",omitempty"`
	TickSeconds                           float64
	FirstPickupSeconds, FirstEquipSeconds float64
	CoreEquipment                         map[string]string
	Quickbar                              []string

	Talents        map[string]int
	DeathLocations []vpDeath

	Enhances, Bursts, BossContacts                                                                       int
	BossMinHP                                                                                            map[string]int
	Profile, Stop, LastMap, Objective                                                                    string
	Seed                                                                                                 int64
	Seconds, LevelSeconds, CoreSeconds, StorySeconds                                                     float64
	Level, Kills, Deaths, Quests, Pickups, Changes, Potions, Salvaged, Gold, Transfers, Bosses, Respawns int
	Areas                                                                                                map[string]*vpArea
	Inputs, Casts, Killed, Denied, Skills, Sets                                                          map[string]int
	Equipment                                                                                            map[string]string
	Timeline                                                                                             []vpPoint
}
type vpMap struct {
	sweep  []navPoint
	random bool
	layout mapLayout
	grid   *navGrid
}
type vpRun struct {
	legacy     *legacyRun
	patrolling bool

	questVersion                                                     uint64
	cfg                                                              *vpConfig
	profile                                                          vpProfile
	maps                                                             map[string]vpMap
	worlds                                                           map[string]*instance
	endpoints                                                        map[string]*worldEndpoint
	hub                                                              *realmHub
	w                                                                *instance
	p                                                                *player
	peer                                                             *peer
	out                                                              vpOutcome
	ticks, lastProgress, nextThink, nextReview, nextPatrol, waypoint int
	seq                                                              uint64
	quests                                                           []string
	reviewed                                                         map[string]bool
}

const vpToken = "offline"
const vpHz = int(time.Second / tickPeriod)

func vpSweep(grid *navGrid, radius float64) []navPoint {
	// Cover the walkable map in alternating rows without querying live spawns.
	var points []navPoint
	for z := 0; z < grid.rows; z++ {
		for i := 0; i < grid.cols; i++ {
			x := i
			if int(float64(z)*grid.cell/radius)%2 != 0 {
				x = grid.cols - 1 - i
			}
			if !grid.walkable[z*grid.cols+x] {
				continue
			}
			pt := grid.center(x, z)
			covered := false
			for _, prev := range points {
				if math.Hypot(pt.x-prev.x, pt.z-prev.z) < radius*.88 {
					covered = true
					break
				}
			}
			if !covered {
				points = append(points, pt)
			}
		}
	}
	return points
}

// Cache only immutable navigation and reachable spawn positions. Each run
// creates fresh monsters, cooldowns, player state and independent map RNGs.
func vpPrepare(configs map[string]worldConfig) map[string]vpMap {
	result := map[string]vpMap{}
	for id, config := range configs {
		layout := config.Layout
		w := newInstance(layout)
		combat := *layout.Combat
		if combat.RandomSpawn {
			combat.Spawns = slices.Clone(combat.Spawns)
			for i, m := range w.combat.monsters {
				combat.Spawns[i].RoamPoints = m.roamPoints
			}
			combat.RandomSpawn = false
		}
		layout.Combat = &combat
		cached := vpMap{random: config.Layout.Combat.RandomSpawn, layout: layout, grid: w.ensureNavGrid()}
		if cached.random {
			cached.sweep = vpSweep(cached.grid, layout.InterestRadiusM)
		}
		result[id] = cached
	}
	return result
}

func (r *vpRun) enter(id string) {
	w := r.worlds[id]
	if w == nil {
		cached := r.maps[id]
		w = newInstance(cached.layout)
		w.automation.grid = cached.grid
		w.hub, w.endpoint = r.hub, r.endpoints[id]
		seed := r.out.Seed + int64(w.endpoint.index)*1009
		w.combat.rng = rand.New(rand.NewSource(seed))
		w.growth.rng = rand.New(rand.NewSource(seed + 1))
		for i, m := range w.combat.monsters {
			spawn := cached.layout.Combat.Spawns[i]
			m.homeX, m.homeZ = spawn.X, spawn.Z
			if n := len(m.roamPoints); n > 0 {
				at := m.roamPoints[w.combat.rng.Intn(n)]
				m.homeX, m.homeZ = at[0], at[1]
			}
			m.x, m.z = m.homeX, m.homeZ
		}
		r.worlds[id] = w
		r.out.Areas[id] = &vpArea{}
	}
	r.w = w
	r.waypoint = 0
	r.patrolling = false
	r.nextPatrol = r.ticks + 45*vpHz
}
func (r *vpRun) transfer(t *testing.T, now time.Time) {
	p, w := r.p, r.w
	tr := p.transferring
	state := w.combat.exportPlayerCombat(p)
	progress, quests := w.growth.exportProgress(p), w.quests.export(p)
	if !r.hub.completeTransfer(p.ID, now) {
		t.Fatal("lost transfer reservation")
	}
	delete(w.players, vpToken)
	r.enter(tr.TargetMapID)
	p.X, p.Z = tr.X, tr.Z
	p.transferring = nil
	p.lastCombatAt = time.Time{}
	r.w.players[vpToken] = p
	r.w.notePlayerAdded(p)
	r.w.clearAuto(p)
	r.w.clearNavSilent(p)
	if err := r.w.growth.restoreProgress(p, progress); err != nil {
		t.Fatal(err)
	}
	if err := r.w.quests.restore(p, quests); err != nil {
		t.Fatal(err)
	}
	r.w.combat.restorePlayerCombat(p, state)
	r.w.combat.resetFighterForConnection(p)
	r.out.Transfers++
	r.nextThink = r.ticks + vpHz
	r.mark("enter")
}

func (r *vpRun) act(a actionInput) {
	r.seq++
	a.Seq = r.seq
	a.RequestID = fmt.Sprintf("vp.%d", r.seq)
	r.out.Inputs[a.Action]++
	if log := r.out.Economy; log != nil {
		log.before(r, a)
	}
	r.w.applyAction(vpToken, r.peer, a)
	// Capture the server's equip result before the next tick can award XP or loot.
	if log := r.out.Economy; log != nil && a.Action == "equip" && log.beforeEquip != nil {
		log.afterEquip = r.w.growth.exportProgress(r.p)
	}
}
func (r *vpRun) mark(event string) {
	s := r.w.growth.calculateStats(r.p)
	o := &r.out
	o.Timeline = append(o.Timeline, vpPoint{o.Seconds, r.p.progress.level, o.Kills, o.Deaths, s.Attack, s.value("effective_hp"), r.w.mapID, event})
}
func (r *vpRun) observe() {
	o, w, p := &r.out, r.w, r.p
	area := o.Areas[w.mapID]
	for _, e := range w.combat.events {
		if o.Economy != nil {
			o.Economy.record(r, e)
		}
		switch e.Kind {
		case eventEnhance:
			o.Enhances++
		case eventMoonlight:
			if e.Reason == "burst" {
				o.Bursts++
			}
		case eventHit, eventSkillProc:
			if m := w.combat.monsterByID[e.Target]; m != nil && w.combat.profile.Monsters[m.template].Boss != nil {
				old, seen := o.BossMinHP[m.template]
				if !seen || m.hp < old {
					o.BossMinHP[m.template] = m.hp
				}
				o.BossContacts++
			}
		case eventDenied:
			o.Denied[e.Reason]++
		case eventTelegraph:
			area.Warnings++
		case eventHurt:
			if e.Target == p.ID {
				area.Hits++
			}
		case eventDeath:
			if e.Source == p.ID {
				o.Deaths++
				killer := e.Target
				if m := w.combat.monsterByID[killer]; m != nil {
					killer = m.template
				}
				o.DeathLocations = append(o.DeathLocations, vpDeath{o.Seconds, p.X, p.Z, w.mapID, killer})
				area.Deaths++
				continue
			}
			if m := w.combat.monsterByID[e.Source]; m != nil && e.Target == p.ID {
				area.Kills++
				o.Kills++
				o.Killed[m.template]++
				if w.combat.profile.Monsters[m.template].Boss != nil {
					o.Bosses++
					r.mark("boss " + m.template)
				}
			}
		case eventRespawn:
			if e.Source == p.ID {
				o.Respawns++
			} else {
				area.Respawns++
			}
		case eventSkillSwing:
			o.Casts[e.Skill]++
			area.Casts++
		case eventUse:
			o.Potions++
		case eventSalvage:
			for id := range r.reviewed {
				if w.growth.bagIndex(p.progress, id) < 0 {
					delete(r.reviewed, id)
				}
			}
			o.Salvaged += e.Count
		case eventLoot:
			area.Loot++
		case eventPickup:
			if o.Pickups == 0 {
				o.FirstPickupSeconds = o.Seconds
			}
			o.Pickups++
			area.Pickups++
		case eventEquip:
			if o.Changes == 0 {
				o.FirstEquipSeconds = o.Seconds
			}
			o.Changes++
		case eventTalk:
			if e.Reason == "completed" {
				o.Quests++
				r.mark("quest " + e.Quest)
				r.lastProgress = r.ticks
			}
			if e.Reason == "supplied" {
				r.nextReview = r.ticks
			}
		case eventXP:
			area.XP += e.Amount
			r.lastProgress = r.ticks
		case eventLevelUp:
			r.mark("level")
			o.Timeline[len(o.Timeline)-1].Level = e.Level
			r.lastProgress = r.ticks
		}
	}
	w.combat.events = w.combat.events[:0]
	w.pendingAudits = nil
	if p.questVersion != r.questVersion {
		r.questVersion = p.questVersion
		r.lastProgress = r.ticks
	}
	if o.Level != p.progress.level {
		o.Level = p.progress.level
		r.nextReview = r.ticks
	}
	if o.LevelSeconds == 0 && o.Level == w.growth.profile.Player.MaxLevel {
		o.LevelSeconds = o.Seconds
	}
	if o.StorySeconds == 0 && o.Quests == len(r.quests) {
		o.StorySeconds = o.Seconds
	}
	if o.CoreSeconds == 0 && o.Changes > 0 {
		weapon, _ := w.growth.itemForInstance(p.progress, p.progress.equipped)
		if itemTier(weapon) >= r.cfg.Core.WeaponTier {
			for _, pieces := range w.growth.setPieceCounts(p.progress) {
				if pieces >= r.cfg.Core.SetPieces {
					o.CoreSeconds = o.Seconds
					o.CoreEquipment = r.equippedItems()
					r.mark("core")
					r.lastProgress = r.ticks
					break
				}
			}
		}
	}
}

func (r *vpRun) simulate(t *testing.T) vpOutcome {
	cfg := r.cfg
	r.peer = newTestPeer(t)
	r.worlds = map[string]*instance{}
	r.endpoints = map[string]*worldEndpoint{}
	var list []*worldEndpoint
	for i, id := range cfg.Maps {
		endpoint := &worldEndpoint{mapID: id, slot: i, layout: r.maps[id].layout}
		r.endpoints[id] = endpoint
		list = append(list, endpoint)
	}
	r.hub = newRealmHub(list)
	o := &r.out
	o.TickSeconds = tickPeriod.Seconds()
	o.Profile = r.profile.Name
	if cfg.Economy != nil {
		o.Economy = &economyLog{level: 1, origin: map[string]string{}}
	}
	o.BossMinHP = map[string]int{}
	o.Areas = map[string]*vpArea{}
	o.Inputs, o.Casts, o.Killed, o.Denied = map[string]int{}, map[string]int{}, map[string]int{}, map[string]int{}
	o.Stop = "limit"
	r.reviewed = map[string]bool{}
	r.enter(cfg.Home)
	now := time.Unix(1700000000, 0)
	if _, code := r.w.attachWithCreation(r.peer, vpToken, true, now); code != "" {
		t.Fatal(code)
	}
	r.p = r.w.players[vpToken]
	p := r.p
	p.ticketMode = true
	r.w.notePlayerAdded(p)
	r.quests = r.w.quests.npcs[cfg.Guide].Quests
	r.w.combat.ensureFighter(p)
	r.mark("start")
	commit := make(chan checkpoint)
	for r.ticks = 1; r.ticks <= cfg.LimitMinutes*60*vpHz; r.ticks++ {
		w := r.w
		now = now.Add(tickPeriod)
		o.Seconds = float64(r.ticks) / float64(vpHz)
		x, z := p.X, p.Z
		if p.fighter.alive && r.ticks >= r.nextThink {
			r.nextThink = r.ticks + r.profile.DecisionTicks
			r.think()
		}
		// A portal requires a persistence endpoint. Pickups use the engine's
		// synchronous in-memory confirmation path, never a background writer.
		if p.nav != nil && p.nav.mode == "portal" {
			w.writes = commit
		}
		w.stepGameplay(now)
		w.writes = nil
		area := o.Areas[w.mapID]
		area.Ticks++
		if p.X != x || p.Z != z {
			area.MovementTicks++
		}
		if p.fighter.swing > 0 {
			area.SwingTicks++
		}
		if !p.fighter.alive {
			area.DeadTicks++
		}
		if p.autoHunt {
			area.AutoTicks++
		}
		area.Distance += math.Hypot(p.X-x, p.Z-z)
		r.observe()
		for len(o.Checkpoints) < len(cfg.Checkpoints) && o.Level >= cfg.Checkpoints[len(o.Checkpoints)] {
			o.Checkpoints = append(o.Checkpoints, labCheckpoint{cfg.Checkpoints[len(o.Checkpoints)], o.Seconds, r.w.growth.exportProgress(r.p)})
		}
		if p.transferring != nil {
			r.transfer(t, now)
		}
		if o.LevelSeconds > 0 && o.CoreSeconds > 0 && o.StorySeconds > 0 {
			if log := o.Economy; log != nil {
				if log.CompletedAt == 0 {
					log.CompletedAt = o.Seconds
				}
				if r.ticks < int(math.Round(log.CompletedAt*float64(vpHz)))+cfg.Economy.ExtraMinutes*60*vpHz {
					continue
				}
			}
			o.Stop = "complete"
			break
		}
		if r.ticks-r.lastProgress >= cfg.StallMinutes*60*vpHz {
			o.Stop = "stalled"
			break
		}
	}
	o.LastMap = r.w.mapID
	o.Gold = r.w.growth.currency(p.progress, "gold")
	o.Quickbar = p.progress.quickbar
	o.Skills = p.progress.skills
	o.Talents = p.progress.talents
	o.Sets = r.w.growth.setPieceCounts(p.progress)
	o.Equipment = r.equippedItems()
	r.mark("end")
	return *o
}

func (r *vpRun) equippedItems() map[string]string {
	result := map[string]string{}
	for slot, id := range r.p.progress.equipment {
		if item, ok := r.w.growth.itemForInstance(r.p.progress, id); ok {
			result[slot] = item.ID
		}
	}
	return result
}

func TestVirtualPlayers(t *testing.T) {
	path := os.Getenv("VIRTUAL_WORLD")
	if path == "" {
		t.Skip("run make virtual-players")
	}
	raw, err := os.ReadFile(path + ".cfg")
	if err != nil {
		t.Fatal(err)
	}
	var cfg vpConfig
	if err = json.Unmarshal(raw, &cfg); err != nil {
		t.Fatal(err)
	}
	configs, err := loadWorldConfigs(path, cfg.Maps)
	if err != nil {
		t.Fatal(err)
	}
	cache := vpPrepare(configs)
	if cfg.Economy != nil {
		cfg.Economy.prepare(configs)
	}
	results := make([]vpOutcome, cfg.Runs*len(cfg.Profiles))
	t.Run("samples", func(t *testing.T) {
		for i := 0; i < cfg.Runs; i++ {
			for j, profile := range cfg.Profiles {
				t.Run(fmt.Sprintf("%s-%d", profile.Name, i), func(t *testing.T) {
					t.Parallel()
					runner := vpRun{cfg: &cfg, maps: cache, profile: profile}
					runner.out.Seed = cfg.Seed + int64(i)*100003
					if cfg.Legacy != nil {
						plan := cfg.Legacy.Plans[(i+j)%len(cfg.Legacy.Plans)]
						runner.legacy = &legacyRun{plan: plan, since: map[string]int{}, rng: rand.New(rand.NewSource(runner.out.Seed + 700001))}
						runner.out.Family = plan.Set
					}
					result := runner.simulate(t)
					if result.Economy != nil {
						cfg.Economy.replay(t, profile, result)
					}
					results[i*len(cfg.Profiles)+j] = result
					t.Log(profile.Name, result.Seed, result.Stop, result.Seconds, result.Level, result.Quests, result.Kills, result.Deaths, result.LastMap, result.Objective, result.Denied)
				})
			}
		}
	})
	if t.Failed() {
		return
	}
	raw, err = json.Marshal(results)
	if err != nil {
		t.Fatal(err)
	}
	if err = os.WriteFile(path+".result", raw, 0600); err != nil {
		t.Fatal(err)
	}
}

func TestVirtualPatrolDoesNotInterruptVisibleObjective(t *testing.T) {
	layout := testCombatLayout([]spawnDef{{ID: "actor.target", Monster: "monster.dummy", X: 5}})
	layout.InterestRadiusM = 10
	w := newInstance(layout)
	conn := newTestPeer(t)
	if _, code := w.attachWithCreation(conn, vpToken, true, time.Unix(1, 0)); code != "" {
		t.Fatal(code)
	}
	p := w.players[vpToken]
	r := vpRun{profile: vpProfile{Name: "auto"}, w: w, p: p, peer: conn, out: vpOutcome{Inputs: map[string]int{}}}
	w.setAutoEnabled(p, true)
	r.hunt("monster.dummy")
	if !p.autoHunt || len(r.out.Inputs) != 0 {
		t.Fatal("patrol took over in sight of the objective")
	}
	w.combat.monsters[0].x = 17
	r.hunt("monster.dummy")
	if p.autoHunt || r.out.Inputs["auto"] != 1 {
		t.Fatal("patrol used out-of-sight position")
	}
}

func TestVirtualReviewOnlySalvagesSparePerfectCopies(t *testing.T) {
	h := newGrowthHarness(t, []spawnDef{{ID: "actor.test", Monster: "monster.dummy", X: 7}})
	w := h.world
	w.growth.profile.Salvage = map[string]salvageRule{"rare": {Gold: 25}}
	conn := newTestPeer(t)
	if _, code := w.attachWithCreation(conn, vpToken, true, h.now); code != "" {
		t.Fatal(code)
	}
	p := w.players[vpToken]
	w.combat.ensureFighter(p)
	r := vpRun{cfg: &vpConfig{RecycleDuplicates: true}, w: w, p: p, peer: conn, reviewed: map[string]bool{}, out: vpOutcome{Inputs: map[string]int{}}}
	for _, id := range []string{"locked", "spare", "a", "b", "c"} {
		p.progress.bag = append(p.progress.bag, ownedItem{Item: "item.lost_moonspine", ID: id, Perfect: true, Locked: id == "locked"})
		r.reviewed[id] = true
	}
	if !r.review() || len(p.progress.bag) != 3 || w.growth.bagIndex(p.progress, "locked") < 0 || w.growth.bagIndex(p.progress, "spare") < 0 {
		t.Fatalf("unexpected salvage: %+v", p.progress.bag)
	}
}

func TestVirtualTrainingInterruptsPatrolOnVisibleEnemy(t *testing.T) {
	layout := testCombatLayout([]spawnDef{{ID: "actor.test", Monster: "monster.dummy", X: 5}})
	layout.Character, layout.Growth = testCharacterRules(), testCharacterGrowthProfile()
	w := newInstance(layout)
	conn := newTestPeer(t)
	if _, code := w.attachWithCreation(conn, vpToken, true, time.Unix(1, 0)); code != "" {
		t.Fatal(code)
	}
	p := w.players[vpToken]
	p.X = 3
	w.combat.ensureFighter(p)
	r := vpRun{profile: vpProfile{Name: "manual"}, w: w, p: p, peer: conn, patrolling: true, out: vpOutcome{Inputs: map[string]int{}}}
	r.travel(w.mapID, 12, 0)
	if p.nav == nil {
		t.Fatal("expected patrol route")
	}
	r.hunt("")
	if r.patrolling || r.out.Inputs["target"] == 0 {
		t.Fatal("walked past training target")
	}
}
