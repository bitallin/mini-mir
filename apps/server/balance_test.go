package main

import (
	"encoding/json"
	"maps"
	"math"
	"math/rand"
	"os"
	"slices"
	"strconv"
	"testing"
)

func TestDropPercentiles(t *testing.T) {
	reward := monsterReward{Drops: []growthDropRule{{"a", 22}, {"b", 14}}}
	counts := map[string]int{}
	for i := 0; i < 100; i++ {
		counts[reward.dropAt(i)]++
	}
	if counts["a"] != 22 || counts["b"] != 14 || counts[""] != 64 || reward.dropAt(22) != "b" {
		t.Fatal(counts)
	}
}

// Offline runner. The content compiler supplies validated profiles, no database,
// network listeners, wall-clock timers or changes to player state on disk.
type balanceStage struct {
	Map, Target string
	Level       int
	Player      playerRules
	Growth      growthProfile
	Monsters    map[string]monsterRules
}
type balanceInput struct {
	Character     characterRules
	Stages        []balanceStage
	Seed          int64
	Runs          int
	Gap, Transfer float64
}
type balancePoint struct {
	Policy                                         string
	Run, Level, Kills, Drops, Changes, Attack, EHP int
	Seconds                                        float64
}
type balanceFight struct {
	Map, Monster                     string
	Level, Hits, Incoming, HitsToDie int
	Seconds                          float64
}

func (s *balanceStage) setup(ch *characterRules, seed int64, p *player) *combat {
	c := newCombat(&combatProfile{Player: s.Player})
	c.growth = newGrowth(&s.Growth, c)
	c.useCharacter(ch)
	c.rng = rand.New(rand.NewSource(seed))
	c.growth.rng = rand.New(rand.NewSource(seed + 1))
	c.ensureFighter(p)
	return c
}

// Stationary single-target benchmark, from first swing start to lethal impact.
// No skill procs, break, incoming interruptions or boss phases.
func basicFight(c *combat, p *player, hp int) (int, float64) {
	swing := c.effectiveSwingTicks(p, c.rules.SwingTicks)
	impact := min(c.rules.ImpactTicks, swing-1)
	attack := c.growth.attack(p)
	hits := 0
	for hp > 0 {
		damage, _ := c.outgoingMonsterDamage(p, p.fighter, attack, "")
		hp -= damage
		hits++
	}
	return hits, float64((hits-1)*swing+impact) * tickPeriod.Seconds()
}

func gearScore(g *growth, p *player) float64 {
	s := g.calculateStats(p)
	crit := 1 + float64(s.value("crit_rate")*(s.value("crit_damage")-100))/10000
	return float64(s.Attack) * crit * math.Sqrt(float64(s.value("effective_hp"))) / float64(g.combat.effectiveSwingTicks(p, g.combat.rules.SwingTicks))
}

// Try the new drop in each legal slot. Compare after reaching the required level. An equipped item is never worn in two slots.
func tryUpgrade(g *growth, p *player, item ownedItem) bool {
	def := g.profile.Items[item.Item]
	pr := p.progress
	pr.bag = append(pr.bag, item)
	set := func(slot, instance string) {
		pr.equipment[slot] = instance
		if slot == slotWeapon {
			pr.equipped = instance
		}
	}
	best, slot := gearScore(g, p), ""
	for _, key := range g.slotsForCategory(def.Slot) {
		old := pr.equipment[key]
		set(key, item.ID)
		if score := gearScore(g, p); score > best {
			best, slot = score, key
		}
		set(key, old)
	}
	if slot == "" {
		pr.bag = pr.bag[:len(pr.bag)-1]
		return false
	}
	old := pr.equipment[slot]
	set(slot, item.ID)
	for i, v := range pr.bag {
		if v.ID == old {
			pr.bag = append(pr.bag[:i], pr.bag[i+1:]...)
			break
		}
	}
	return true
}

func (in *balanceInput) journey(t *testing.T, run int, policy string) []balancePoint {
	seed := in.Seed + int64(run)*1009
	loot := rand.New(rand.NewSource(seed + 2))
	p := &player{ID: "benchmark"}
	route := []*balanceStage{}
	for i := range in.Stages {
		if in.Stages[i].Target != "" {
			route = append(route, &in.Stages[i])
		}
	}
	idx := 0
	c := route[0].setup(&in.Character, seed, p)
	point := balancePoint{Run: run, Policy: policy}
	points := []balancePoint{}
	record := func(level int) {
		stats := c.growth.calculateStats(p)
		point.Level, point.Attack, point.EHP = level, stats.Attack, stats.value("effective_hp")
		points = append(points, point)
	}
	waiting := map[int][]ownedItem{}
	record(1)
	for p.progress.level < c.growth.profile.Player.MaxLevel {
		if point.Kills >= 100000 {
			t.Fatal("journey exceeded 100000 kills")
		}
		old := p.progress.level
		for idx+1 < len(route) && route[idx+1].Level <= old {
			idx++
			c = route[idx].setup(&in.Character, seed+int64(idx)*17, p)
			point.Seconds += in.Transfer
		}
		s := route[idx]
		reward := s.Growth.Monsters[s.Target]
		_, duration := basicFight(c, p, s.Monsters[s.Target].Stats.MaxHP)
		if point.Kills > 0 {
			point.Seconds += in.Gap
		}
		point.Kills++
		point.Seconds += duration
		c.growth.grantXP(nil, p, reward.XP)
		id := ""
		if !p.progress.firstDropGranted && s.Growth.FirstDrop != "" {
			id = s.Growth.FirstDrop
			p.progress.firstDropGranted = true
		} else {
			id = reward.dropAt(loot.Intn(100))
		}
		if id != "" {
			point.Drops++
			if def := c.growth.profile.Items[id]; policy == "equip" && def.Slot != "" {
				item := ownedItem{ID: "sim." + strconv.Itoa(point.Kills), Item: id}
				item.Affixes, item.Perfect = c.growth.rollItemAffixes(def)
				level := max(p.progress.level, itemLevelReq(def))
				waiting[level] = append(waiting[level], item)
			}
		}
		for level := old; level <= p.progress.level; level++ {
			for _, item := range waiting[level] {
				if tryUpgrade(c.growth, p, item) {
					point.Changes++
				}
			}
			delete(waiting, level)
		}
		for level := old + 1; level <= p.progress.level; level++ {
			record(level)
		}
	}
	return points
}

func TestBalanceSimulation(t *testing.T) {
	path := os.Getenv("BALANCE_INPUT")
	if path == "" {
		t.Skip("run make balance")
	}
	data, err := os.ReadFile(path)
	if err != nil {
		t.Fatal(err)
	}
	var in balanceInput
	if err = json.Unmarshal(data, &in); err != nil {
		t.Fatal(err)
	}
	if err = validateCharacterRules(&in.Character); err != nil {
		t.Fatal(err)
	}
	var out struct {
		Fights      []balanceFight
		Points      []balancePoint
		TickSeconds float64
	}
	out.TickSeconds = tickPeriod.Seconds()
	for i := range in.Stages {
		s := &in.Stages[i]
		if err = validateGrowthProfile(&s.Growth); err != nil {
			t.Fatal(s.Map, err)
		}
		for _, id := range slices.Sorted(maps.Keys(s.Monsters)) {
			m := s.Monsters[id]
			p := &player{ID: "benchmark"}
			c := s.setup(&in.Character, in.Seed, p)
			p.progress.level = s.Level
			f := c.ensureFighter(p)
			hits, seconds := basicFight(c, p, m.Stats.MaxHP)
			incoming := c.mitigateIncoming(p, m.Stats.AttackDamage, false, m.Stats.Element)
			out.Fights = append(out.Fights, balanceFight{s.Map, id, s.Level, hits, incoming, (f.maxHP + incoming - 1) / incoming, seconds})
		}
	}
	for run := 0; run < in.Runs; run++ {
		for _, policy := range []string{"starter", "equip"} {
			out.Points = append(out.Points, in.journey(t, run, policy)...)
		}
	}
	b, err := json.Marshal(out)
	if err != nil {
		t.Fatal(err)
	}
	if err = os.WriteFile(path+".result", b, 0600); err != nil {
		t.Fatal(err)
	}
}
