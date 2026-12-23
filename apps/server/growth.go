package main

import (
	crand "crypto/rand"
	"encoding/binary"
	"fmt"
	"math"
	"math/rand"
	"sort"
	"strings"
	"time"
)

const (
	growthRarityCommon = "common"
	growthRarityRare   = "rare"
	growthRarityEpic   = "epic"
	pickupLogLimit     = 16
	starterInstanceID  = "starter"

	eventXP      = "xp"
	eventLoot    = "loot"
	eventPickup  = "pickup"
	eventEquip   = "equip"
	eventDiscard = "discard"
	eventLevelUp = "levelup"
)

type itemRules struct {
	ID          string `json:"id"`
	DisplayName string `json:"display_name"`
	Asset       string `json:"asset"`
	Slot        string `json:"slot"`
	Rarity      string `json:"rarity"`
	AttackBonus int    `json:"attack_bonus"`
	Starter     bool   `json:"starter"`
	TradePeer   string `json:"trade_peer,omitempty"`
}

type growthPlayerRules struct {
	BaseMaxHP      int     `json:"base_max_hp"`
	MaxHPPerLevel  int     `json:"max_hp_per_level"`
	BaseAttack     int     `json:"base_attack"`
	AttackPerLevel int     `json:"attack_per_level"`
	MaxLevel       int     `json:"max_level"`
	XPToNext       []int   `json:"xp_to_next"`
	PickupRangeM   float64 `json:"pickup_range_m"`
	BagCapacity    int     `json:"bag_capacity"`
	OwnershipTicks int     `json:"ownership_ticks"`
	MaxGroundDrops int     `json:"max_ground_drops"`
	StarterItem    string  `json:"starter_item"`
}

type growthDropRule struct {
	Item   string `json:"item"`
	Weight int    `json:"weight"`
}

type monsterReward struct {
	XP    int              `json:"xp"`
	Drops []growthDropRule `json:"drops"`
}

type growthProfile struct {
	ID        string                   `json:"id"`
	Map       string                   `json:"map"`
	Player    growthPlayerRules        `json:"player"`
	FirstDrop string                   `json:"first_drop"`
	Items     map[string]itemRules     `json:"items"`
	Monsters  map[string]monsterReward `json:"monsters"`
}

// ownedItem is one weapon instance in a character's bag. Its instance ID is the
// drop ID that created it, so every reward remains traceable to its claim.
type ownedItem struct {
	ID   string `json:"id"`
	Item string `json:"item"`
}

type pickupRecord struct {
	RequestID string `json:"request_id"`
	DropID    string `json:"drop_id"`
	Item      string `json:"item"`
}

type playerProgressState struct {
	Level            int            `json:"level"`
	XP               int            `json:"xp"`
	Bag              []ownedItem    `json:"bag"`
	Equipped         string         `json:"equipped"`
	FirstDropGranted bool           `json:"first_drop_granted,omitempty"`
	Pickups          []pickupRecord `json:"pickups,omitempty"`
}

type dropState struct {
	ID         string  `json:"id"`
	Item       string  `json:"item"`
	X          float64 `json:"x"`
	Z          float64 `json:"z"`
	Owner      string  `json:"owner,omitempty"`
	OwnerTicks int     `json:"owner_ticks,omitempty"`
}

type mapGrowthState struct {
	NextDrop uint64      `json:"next_drop"`
	Drops    []dropState `json:"drops,omitempty"`
}

type ownedItemState struct {
	ID   string `json:"id"`
	Item string `json:"item"`
}

type playerGrowthState struct {
	Level    int              `json:"level"`
	XP       int              `json:"xp"`
	XPNext   int              `json:"xp_next"`
	Attack   int              `json:"attack"`
	Equipped string           `json:"equipped"`
	Bag      []ownedItemState `json:"bag"`
}

type playerGrowthBrief struct {
	Level int    `json:"level"`
	Item  string `json:"item"`
}

type dropView struct {
	ID    string  `json:"id"`
	Item  string  `json:"item"`
	X     float64 `json:"x"`
	Z     float64 `json:"z"`
	Owner string  `json:"owner,omitempty"`
}

type pickupRequest struct {
	RequestID string
	DropID    string
}

type activePickup struct {
	token       string
	characterID string
	requestID   string
	dropID      string
	item        string
	original    dropState
	index       int
}

type progressState struct {
	level            int
	xp               int
	bag              []ownedItem
	equipped         string
	firstDropGranted bool
	pickups          []pickupRecord
}

type groundDrop struct {
	dropState
}

type growth struct {
	profile     *growthProfile
	combat      *combat
	rng         *rand.Rand
	drops       []*groundDrop
	dropByID    map[string]*groundDrop
	nextDrop    uint64
	dropVersion uint64
}

func validateGrowthProfile(profile *growthProfile) error {
	if profile == nil {
		return nil
	}
	if profile.ID == "" || profile.Map == "" {
		return fmt.Errorf("growth profile is missing id or map")
	}
	player := profile.Player
	if player.BaseMaxHP <= 0 || player.MaxHPPerLevel < 0 || player.BaseAttack <= 0 || player.AttackPerLevel < 0 ||
		player.MaxLevel < 1 || len(player.XPToNext) != player.MaxLevel-1 ||
		player.PickupRangeM <= 0 || player.BagCapacity < 1 || player.BagCapacity > 6 ||
		player.OwnershipTicks <= 0 || player.MaxGroundDrops < 1 {
		return fmt.Errorf("growth profile %s has invalid player rules", profile.ID)
	}
	for _, threshold := range player.XPToNext {
		if threshold <= 0 {
			return fmt.Errorf("growth profile %s has a non-positive xp threshold", profile.ID)
		}
	}
	if len(profile.Items) == 0 {
		return fmt.Errorf("growth profile %s has no items", profile.ID)
	}
	starters := 0
	for id, item := range profile.Items {
		if id != item.ID || id == "" || item.DisplayName == "" || item.Asset == "" || item.Slot != "weapon" ||
			(item.Rarity != growthRarityCommon && item.Rarity != growthRarityRare && item.Rarity != growthRarityEpic) || item.AttackBonus < 0 {
			return fmt.Errorf("growth profile %s has invalid item %s", profile.ID, id)
		}
		if item.Starter {
			starters++
		}
	}
	if starters != 1 {
		return fmt.Errorf("growth profile %s must have exactly one starter item", profile.ID)
	}
	for itemID, item := range profile.Items {
		if item.TradePeer == "" {
			continue
		}
		peer, ok := profile.Items[item.TradePeer]
		if !ok || peer.ID == item.ID || peer.Starter || peer.TradePeer != item.ID {
			return fmt.Errorf("growth profile %s item %s has an invalid trade_peer %s", profile.ID, itemID, item.TradePeer)
		}
	}
	starter, ok := profile.Items[player.StarterItem]
	if !ok || !starter.Starter {
		return fmt.Errorf("growth profile %s starter item is invalid", profile.ID)
	}
	if _, ok := profile.Items[profile.FirstDrop]; !ok || profile.FirstDrop == player.StarterItem {
		return fmt.Errorf("growth profile %s first_drop is invalid", profile.ID)
	}
	if len(profile.Monsters) == 0 && len(profile.FirstDrop) == 0 {
		return fmt.Errorf("growth profile %s has no monster rewards", profile.ID)
	}
	for monsterID, reward := range profile.Monsters {
		if monsterID == "" || reward.XP <= 0 {
			return fmt.Errorf("growth profile %s monster %s has invalid reward", profile.ID, monsterID)
		}
		seen := make(map[string]bool, len(reward.Drops))
		weight := 0
		for _, drop := range reward.Drops {
			if _, ok := profile.Items[drop.Item]; !ok || seen[drop.Item] || drop.Weight <= 0 || drop.Weight > 100 {
				return fmt.Errorf("growth profile %s monster %s has invalid drop rule", profile.ID, monsterID)
			}
			seen[drop.Item] = true
			weight += drop.Weight
		}
		if weight > 100 {
			return fmt.Errorf("growth profile %s monster %s drop weights exceed 100", profile.ID, monsterID)
		}
	}
	return nil
}

func randomSeed() int64 {
	var raw [8]byte
	if _, err := crand.Read(raw[:]); err == nil {
		return int64(binary.LittleEndian.Uint64(raw[:]))
	}
	return time.Now().UnixNano()
}

func newGrowth(profile *growthProfile, c *combat) *growth {
	return &growth{
		profile: profile, combat: c, rng: rand.New(rand.NewSource(randomSeed())),
		dropByID: make(map[string]*groundDrop),
	}
}

func (g *growth) ensureProgress(p *player) *progressState {
	if p.progress == nil {
		p.progress = &progressState{
			level:    1,
			bag:      []ownedItem{{ID: starterInstanceID, Item: g.profile.Player.StarterItem}},
			equipped: starterInstanceID,
		}
	}
	return p.progress
}

func (g *growth) itemForInstance(progress *progressState, instance string) (itemRules, bool) {
	for _, owned := range progress.bag {
		if owned.ID == instance {
			item, ok := g.profile.Items[owned.Item]
			return item, ok
		}
	}
	return itemRules{}, false
}

func (g *growth) maxHP(p *player) int {
	progress := g.ensureProgress(p)
	return g.profile.Player.BaseMaxHP + (progress.level-1)*g.profile.Player.MaxHPPerLevel
}

func (g *growth) attack(p *player) int {
	progress := g.ensureProgress(p)
	attack := g.profile.Player.BaseAttack + (progress.level-1)*g.profile.Player.AttackPerLevel
	if item, ok := g.itemForInstance(progress, progress.equipped); ok {
		attack += item.AttackBonus
	}
	return attack
}

func (g *growth) xpNext(level int) int {
	if level >= g.profile.Player.MaxLevel || level < 1 {
		return 0
	}
	return g.profile.Player.XPToNext[level-1]
}

func (g *growth) playerSnapshot(p *player) *playerGrowthState {
	progress := g.ensureProgress(p)
	bag := make([]ownedItemState, 0, len(progress.bag))
	for _, owned := range progress.bag {
		bag = append(bag, ownedItemState{ID: owned.ID, Item: owned.Item})
	}
	return &playerGrowthState{
		Level: progress.level, XP: progress.xp, XPNext: g.xpNext(progress.level),
		Attack: g.attack(p), Equipped: progress.equipped, Bag: bag,
	}
}

// playerBrief carries the public exterior another player needs (level and the
// equipped weapon) without exposing their bag or experience.
func (g *growth) playerBrief(p *player) *playerGrowthBrief {
	progress := g.ensureProgress(p)
	item := g.profile.Player.StarterItem
	if equipped, ok := g.itemForInstance(progress, progress.equipped); ok {
		item = equipped.ID
	}
	return &playerGrowthBrief{Level: progress.level, Item: item}
}

func (g *growth) snapshotDrops(w *instance, viewer *player) []dropView {
	radius := w.layout.InterestRadiusM
	views := make([]dropView, 0, len(g.drops))
	for _, drop := range g.drops {
		if radius > 0 && math.Hypot(drop.X-viewer.X, drop.Z-viewer.Z) > radius {
			continue
		}
		views = append(views, dropView{ID: drop.ID, Item: drop.Item, X: drop.X, Z: drop.Z, Owner: drop.Owner})
	}
	sort.Slice(views, func(i, j int) bool { return views[i].ID < views[j].ID })
	return views
}

// grantXP applies content-driven experience, level-ups and the associated
// healing to one character. Kill rewards and quest turn-ins share this path.
func (g *growth) grantXP(w *instance, p *player, amount int) {
	if g == nil || p == nil || p.fighter == nil || amount <= 0 {
		return
	}
	f := p.fighter
	progress := g.ensureProgress(p)
	if progress.level >= g.profile.Player.MaxLevel {
		return
	}
	progress.xp += amount
	f.version++
	g.combat.emitEvent(combatEvent{
		Kind: eventXP, Source: p.ID, Amount: amount, X: p.X, Z: p.Z,
	})
	leveled := false
	for progress.level < g.profile.Player.MaxLevel {
		next := g.xpNext(progress.level)
		if progress.xp < next {
			break
		}
		progress.xp -= next
		progress.level++
		leveled = true
	}
	if progress.level >= g.profile.Player.MaxLevel {
		// Max-level progress is persisted with zero XP; discarded overflow
		// must not fail restore validation after a restart.
		progress.xp = 0
	}
	if leveled {
		f.maxHP = g.maxHP(p)
		f.hp = f.maxHP
		f.version++
		g.combat.emitEvent(combatEvent{
			Kind: eventLevelUp, Source: p.ID, Level: progress.level, X: p.X, Z: p.Z,
		})
	}
}

// rewardKill grants XP, level-ups and a content-driven drop to the killer.
func (g *growth) rewardKill(w *instance, killer *player, monster *combatMonster) {
	reward, ok := g.profile.Monsters[monster.template]
	if !ok || killer == nil || killer.fighter == nil {
		return
	}
	progress := g.ensureProgress(killer)
	g.grantXP(w, killer, w.eventKillXP(reward.XP))

	itemID := ""
	firstGuaranteed := false
	if !progress.firstDropGranted && g.profile.FirstDrop != "" {
		itemID = g.profile.FirstDrop
		firstGuaranteed = true
	} else if len(reward.Drops) > 0 {
		roll := g.rng.Intn(100)
		total := 0
		for _, rule := range reward.Drops {
			total += rule.Weight
			if roll < total {
				itemID = rule.Item
				break
			}
		}
	}
	if itemID == "" {
		return
	}
	if !g.spawnDrop(w, killer, monster, itemID) {
		return
	}
	if firstGuaranteed {
		progress.firstDropGranted = true
		killer.fighter.version++
	}
}

func (g *growth) spawnDrop(w *instance, killer *player, monster *combatMonster, itemID string) bool {
	_, ok := g.spawnDropOwned(w, killer, monster, itemID, killer.ID)
	return ok
}

// spawnDropOwned places a drop with an explicit owner; an empty owner makes
// the drop contested so the first atomic pickup claim commits.
func (g *growth) spawnDropOwned(w *instance, killer *player, monster *combatMonster, itemID, owner string) (string, bool) {
	sequence := g.nextDrop + 1
	x, z, ok := g.dropPosition(monster.x, monster.z, sequence)
	if !ok {
		return "", false
	}
	g.nextDrop = sequence
	id := fmt.Sprintf("drop.%d", sequence)
	if len(g.drops) >= g.profile.Player.MaxGroundDrops {
		g.removeDrop(g.oldestDrop())
	}
	drop := &groundDrop{dropState{ID: id, Item: itemID, X: x, Z: z}}
	if owner != "" {
		drop.Owner = owner
		drop.OwnerTicks = g.profile.Player.OwnershipTicks
	}
	g.drops = append(g.drops, drop)
	g.dropByID[id] = drop
	g.dropVersion++
	target := killer.ID
	if killer == nil {
		target = ""
	}
	g.combat.emitEvent(combatEvent{
		Kind: eventLoot, Source: monster.id, Target: target, Item: itemID, Drop: id, X: x, Z: z,
	})
	return id, true
}

// rewardBossKill shares experience among living contributors within the boss
// cooperation radius and creates one contested epic drop. The settlement is
// queued into the next fenced checkpoint for durable audit.
func (g *growth) rewardBossKill(w *instance, killer *player, monster *combatMonster, rules *bossRules) {
	if g == nil || w == nil || killer == nil || monster == nil || rules == nil {
		return
	}
	reward, ok := g.profile.Monsters[monster.template]
	if !ok {
		return
	}
	contributions := make(map[string]int, len(monster.damageBy)+1)
	for id, damage := range monster.damageBy {
		if id != "" && damage > 0 {
			contributions[id] = damage
		}
	}
	if _, ok := contributions[killer.ID]; !ok {
		contributions[killer.ID] = 0
	}
	ids := make([]string, 0, len(contributions))
	for id := range contributions {
		ids = append(ids, id)
	}
	sort.Strings(ids)
	for _, id := range ids {
		p := w.playerByID(id)
		if p == nil || p.fighter == nil || !p.fighter.alive {
			continue
		}
		if rules.CoopRadiusM > 0 && math.Hypot(p.X-monster.x, p.Z-monster.z) > rules.CoopRadiusM+1e-9 {
			continue
		}
		g.grantXP(w, p, w.eventKillXP(reward.XP))
	}
	itemID := ""
	if len(reward.Drops) > 0 {
		roll := g.rng.Intn(100)
		total := 0
		for _, rule := range reward.Drops {
			total += rule.Weight
			if roll < total {
				itemID = rule.Item
				break
			}
		}
	}
	dropID := ""
	if itemID != "" {
		if id, ok := g.spawnDropOwned(w, killer, monster, itemID, ""); ok {
			dropID = id
		}
	}
	w.pendingAudits = append(w.pendingAudits, settlementAudit{
		SettlementID: crand.Text(),
		Kind:         "boss_kill",
		SubjectID:    monster.id,
		TargetID:     killer.ID,
		DropID:       dropID,
		ItemID:       itemID,
		Detail: map[string]any{
			"monster": monster.template, "killer": killer.ID, "contributors": contributions,
			"tick": w.tick, "map": w.mapID,
		},
	})
}

// dropPosition keeps drops on free wild ground so the persisted map state is
// always accepted by restoreMapState after a restart. The first offset is the
// same deterministic placement used before; wider rings only guard monsters
// that are standing at a blocked or safe-zone edge.
func (g *growth) dropPosition(x, z float64, sequence uint64) (float64, float64, bool) {
	valid := func(px, pz float64) bool {
		return g.combat.nav.canStand(px, pz, nil) && !g.combat.nav.inSafeZone(px, pz)
	}
	angle := float64(sequence) * 2.39996
	ox, oz := x+math.Cos(angle)*0.42, z+math.Sin(angle)*0.42
	if valid(ox, oz) {
		return ox, oz, true
	}
	if valid(x, z) {
		return x, z, true
	}
	for _, radius := range []float64{0.85, 1.3, 1.8, 2.4, 3.2} {
		for step := 1; step < 16; step++ {
			candidateAngle := angle + float64(step)*math.Pi/8
			cx, cz := x+math.Cos(candidateAngle)*radius, z+math.Sin(candidateAngle)*radius
			if valid(cx, cz) {
				return cx, cz, true
			}
		}
	}
	return 0, 0, false
}

func (g *growth) oldestDrop() *groundDrop {
	for _, drop := range g.drops {
		if drop.Owner == "" {
			return drop
		}
	}
	if len(g.drops) > 0 {
		return g.drops[0]
	}
	return nil
}

func (g *growth) removeDrop(drop *groundDrop) int {
	if drop == nil {
		return -1
	}
	index := -1
	for i, existing := range g.drops {
		if existing == drop {
			index = i
			break
		}
	}
	if index < 0 {
		return -1
	}
	g.drops = append(g.drops[:index], g.drops[index+1:]...)
	delete(g.dropByID, drop.ID)
	g.dropVersion++
	return index
}

func (g *growth) queuePickup(w *instance, p *player, f *fighter, requestID, dropID string) {
	if !f.alive {
		g.deny(p, "dead", dropID, requestID)
		return
	}
	progress := g.ensureProgress(p)
	for _, record := range progress.pickups {
		if record.RequestID != requestID {
			continue
		}
		if record.DropID != dropID {
			g.deny(p, "request_conflict", dropID, requestID)
			return
		}
		if w.pendingPickup != nil && w.pendingPickup.characterID == p.ID && w.pendingPickup.requestID == requestID {
			// The reservation is not committed yet; completeCheckpoint emits the
			// sole confirmation after the transaction commits.
			return
		}
		// The original pickup already committed. Re-emit its confirmation with an
		// explicit duplicate reason so a retried request after a lost response is
		// acknowledged without replaying the first-time pickup feedback.
		g.combat.emitEvent(combatEvent{
			Kind: eventPickup, Source: p.ID, Item: record.Item, Drop: record.DropID, Request: record.RequestID,
			Reason: "duplicate", X: p.X, Z: p.Z,
		})
		return
	}
	if p.pickupRequest != nil {
		if p.pickupRequest.RequestID == requestID {
			return
		}
		g.deny(p, "busy", dropID, requestID)
		return
	}
	p.pickupRequest = &pickupRequest{RequestID: requestID, DropID: dropID}
}

func (g *growth) equip(w *instance, p *player, f *fighter, itemID string) {
	if !f.alive {
		g.deny(p, "dead", "", "")
		return
	}
	progress := g.ensureProgress(p)
	owned, ok := g.findOwned(progress, itemID)
	if !ok {
		g.deny(p, "not_owned", "", "")
		return
	}
	if progress.equipped == owned.ID {
		return
	}
	progress.equipped = owned.ID
	f.version++
	g.combat.emitEvent(combatEvent{Kind: eventEquip, Source: p.ID, Item: owned.Item, Drop: owned.ID, X: p.X, Z: p.Z})
}

// trade exchanges one unequipped bag weapon for its catalogued peer at a trade NPC.
func (g *growth) trade(w *instance, p *player, f *fighter, npcID string) {
	if !f.alive {
		g.deny(p, "dead", "", "")
		return
	}
	progress := g.ensureProgress(p)
	for index, owned := range progress.bag {
		if owned.ID == progress.equipped {
			continue
		}
		item, ok := g.profile.Items[owned.Item]
		if !ok || item.TradePeer == "" {
			continue
		}
		peer, ok := g.profile.Items[item.TradePeer]
		if !ok || peer.ID == item.ID {
			continue
		}
		progress.bag[index].Item = peer.ID
		f.version++
		g.combat.emitEvent(combatEvent{
			Kind: eventTalk, Source: p.ID, Target: npcID, Reason: "traded",
			Item: peer.ID, Drop: owned.ID, X: p.X, Z: p.Z,
		})
		return
	}
	g.combat.emitEvent(combatEvent{
		Kind: eventTalk, Source: p.ID, Target: npcID, Reason: "trade_unavailable", X: p.X, Z: p.Z,
	})
}

func (g *growth) discard(w *instance, p *player, f *fighter, itemID string) {
	if !f.alive {
		g.deny(p, "dead", "", "")
		return
	}
	progress := g.ensureProgress(p)
	index := -1
	for i, owned := range progress.bag {
		if owned.ID == itemID {
			index = i
			break
		}
	}
	if index < 0 {
		g.deny(p, "not_owned", "", "")
		return
	}
	if progress.bag[index].Item == g.profile.Player.StarterItem {
		g.deny(p, "protected", itemID, "")
		return
	}
	if progress.equipped == itemID {
		g.deny(p, "equipped", itemID, "")
		return
	}
	item := progress.bag[index].Item
	progress.bag = append(progress.bag[:index], progress.bag[index+1:]...)
	f.version++
	g.combat.emitEvent(combatEvent{Kind: eventDiscard, Source: p.ID, Item: item, Drop: itemID, X: p.X, Z: p.Z})
}

func (g *growth) findOwned(progress *progressState, instance string) (ownedItem, bool) {
	for _, owned := range progress.bag {
		if owned.ID == instance {
			return owned, true
		}
	}
	return ownedItem{}, false
}

func (g *growth) deny(p *player, reason, dropID, requestID string) {
	g.combat.emitEvent(combatEvent{
		Kind: eventDenied, Source: p.ID, Reason: reason, Drop: dropID, Request: requestID, X: p.X, Z: p.Z,
	})
}

// step ticks drop ownership and starts at most one pickup checkpoint at a time.
func (g *growth) step(w *instance) {
	changed := false
	for _, drop := range g.drops {
		if drop.Owner == "" || drop.OwnerTicks <= 0 {
			continue
		}
		drop.OwnerTicks--
		if drop.OwnerTicks == 0 {
			drop.Owner = ""
			changed = true
		}
	}
	if changed {
		g.dropVersion++
	}
	if w.pendingPickup != nil {
		return
	}
	tokens := make([]string, 0, len(w.players))
	for token, p := range w.players {
		if p.pickupRequest != nil {
			tokens = append(tokens, token)
		}
	}
	sort.Strings(tokens)
	for _, token := range tokens {
		p := w.players[token]
		if p == nil || p.pickupRequest == nil {
			continue
		}
		request := p.pickupRequest
		p.pickupRequest = nil
		if p.connection == nil || p.connection.ctx.Err() != nil {
			continue
		}
		if g.tryStartPickup(w, token, p, request) {
			if w.writes == nil {
				active := w.pendingPickup
				w.pendingPickup = nil
				g.confirmPickup(w, active)
			}
			return
		}
	}
}

func (g *growth) tryStartPickup(w *instance, token string, p *player, request *pickupRequest) bool {
	f := g.combat.ensureFighter(p)
	if !f.alive {
		g.deny(p, "dead", request.DropID, request.RequestID)
		return false
	}
	drop := g.dropByID[request.DropID]
	if drop == nil {
		g.deny(p, "drop_gone", request.DropID, request.RequestID)
		return false
	}
	if math.Hypot(p.X-drop.X, p.Z-drop.Z) > g.profile.Player.PickupRangeM+1e-9 {
		g.deny(p, "too_far", request.DropID, request.RequestID)
		return false
	}
	if drop.Owner != "" && drop.Owner != p.ID {
		g.deny(p, "not_owner", request.DropID, request.RequestID)
		return false
	}
	progress := g.ensureProgress(p)
	if len(progress.bag) >= g.profile.Player.BagCapacity {
		g.deny(p, "bag_full", request.DropID, request.RequestID)
		return false
	}
	if _, ok := g.profile.Items[drop.Item]; !ok {
		g.deny(p, "drop_gone", request.DropID, request.RequestID)
		return false
	}
	original := drop.dropState
	index := g.removeDrop(drop)
	progress.bag = append(progress.bag, ownedItem{ID: original.ID, Item: original.Item})
	progress.pickups = append(progress.pickups, pickupRecord{
		RequestID: request.RequestID, DropID: original.ID, Item: original.Item,
	})
	if len(progress.pickups) > pickupLogLimit {
		progress.pickups = append([]pickupRecord(nil), progress.pickups[len(progress.pickups)-pickupLogLimit:]...)
	}
	f.version++
	g.dropVersion++
	w.pendingPickup = &activePickup{
		token: token, characterID: p.ID, requestID: request.RequestID, dropID: original.ID,
		item: original.Item, original: original, index: index,
	}
	return true
}

func (g *growth) confirmPickup(w *instance, active *activePickup) {
	if active == nil {
		return
	}
	g.combat.emitEvent(combatEvent{
		Kind: eventPickup, Source: active.characterID, Item: active.item, Drop: active.dropID,
		Request: active.requestID, X: active.original.X, Z: active.original.Z,
	})
}

func (g *growth) rollbackPickup(w *instance, active *activePickup) {
	if active == nil {
		return
	}
	p := w.players[active.token]
	if p != nil && p.progress != nil {
		progress := p.progress
		for i, owned := range progress.bag {
			if owned.ID == active.dropID {
				progress.bag = append(progress.bag[:i], progress.bag[i+1:]...)
				break
			}
		}
		for i, record := range progress.pickups {
			if record.RequestID == active.requestID && record.DropID == active.dropID {
				progress.pickups = append(progress.pickups[:i], progress.pickups[i+1:]...)
				break
			}
		}
		if p.fighter != nil {
			p.fighter.version++
		}
	}
	if g.dropByID[active.dropID] == nil {
		drop := &groundDrop{active.original}
		index := active.index
		if index < 0 {
			index = 0
		}
		if index > len(g.drops) {
			index = len(g.drops)
		}
		g.drops = append(g.drops, nil)
		copy(g.drops[index+1:], g.drops[index:])
		g.drops[index] = drop
		g.dropByID[drop.ID] = drop
		g.dropVersion++
	}
}

func (g *growth) exportProgress(p *player) *playerProgressState {
	progress := g.ensureProgress(p)
	return &playerProgressState{
		Level: progress.level, XP: progress.xp,
		Bag:              append([]ownedItem(nil), progress.bag...),
		Equipped:         progress.equipped,
		FirstDropGranted: progress.firstDropGranted,
		Pickups:          append([]pickupRecord(nil), progress.pickups...),
	}
}

func (g *growth) restoreProgress(p *player, saved *playerProgressState) error {
	if saved == nil {
		p.progress = nil
		return nil
	}
	player := g.profile.Player
	if saved.Level < 1 || saved.Level > player.MaxLevel {
		return fmt.Errorf("saved level %d is out of range", saved.Level)
	}
	if saved.Level == player.MaxLevel {
		if saved.XP != 0 {
			return fmt.Errorf("max-level character has saved xp")
		}
	} else if saved.XP < 0 || saved.XP >= g.xpNext(saved.Level) {
		return fmt.Errorf("saved xp %d is out of range for level %d", saved.XP, saved.Level)
	}
	if len(saved.Bag) < 1 || len(saved.Bag) > player.BagCapacity {
		return fmt.Errorf("saved bag size %d is out of range", len(saved.Bag))
	}
	seen := make(map[string]bool, len(saved.Bag))
	starter := false
	for _, owned := range saved.Bag {
		if !validActionID(owned.ID) || seen[owned.ID] {
			return fmt.Errorf("saved bag has an invalid or duplicate item instance")
		}
		if _, ok := g.profile.Items[owned.Item]; !ok {
			return fmt.Errorf("saved bag references unknown item %s", owned.Item)
		}
		if owned.Item == player.StarterItem {
			starter = true
		}
		seen[owned.ID] = true
	}
	if !starter {
		return fmt.Errorf("saved bag is missing the starter item")
	}
	if !seen[saved.Equipped] {
		return fmt.Errorf("saved equipped item %s is not in the bag", saved.Equipped)
	}
	if len(saved.Pickups) > pickupLogLimit {
		return fmt.Errorf("saved pickup log is too long")
	}
	seenRequests := make(map[string]bool, len(saved.Pickups))
	seenDrops := make(map[string]bool, len(saved.Pickups))
	for _, record := range saved.Pickups {
		if !validActionID(record.RequestID) || !validActionID(record.DropID) || seenRequests[record.RequestID] ||
			seenDrops[record.DropID] {
			return fmt.Errorf("saved pickup log is invalid")
		}
		if _, ok := g.profile.Items[record.Item]; !ok {
			return fmt.Errorf("saved pickup log references unknown item %s", record.Item)
		}
		seenRequests[record.RequestID] = true
		seenDrops[record.DropID] = true
	}
	p.progress = &progressState{
		level: saved.Level, xp: saved.XP,
		bag:              append([]ownedItem(nil), saved.Bag...),
		equipped:         saved.Equipped,
		firstDropGranted: saved.FirstDropGranted,
		pickups:          append([]pickupRecord(nil), saved.Pickups...),
	}
	return nil
}

func (g *growth) exportMapState() *mapGrowthState {
	state := &mapGrowthState{NextDrop: g.nextDrop, Drops: make([]dropState, 0, len(g.drops))}
	for _, drop := range g.drops {
		state.Drops = append(state.Drops, drop.dropState)
	}
	return state
}

func (g *growth) restoreMapState(saved *mapGrowthState) error {
	if saved == nil {
		return nil
	}
	if saved.NextDrop > math.MaxUint32 {
		return fmt.Errorf("saved drop sequence is out of range")
	}
	if len(saved.Drops) > g.profile.Player.MaxGroundDrops {
		return fmt.Errorf("saved ground drop count %d exceeds limit", len(saved.Drops))
	}
	seen := make(map[string]bool, len(saved.Drops))
	restored := make([]*groundDrop, 0, len(saved.Drops))
	nextDrop := g.nextDrop
	for _, state := range saved.Drops {
		if !validActionID(state.ID) || seen[state.ID] {
			return fmt.Errorf("saved drop has an invalid or duplicate id")
		}
		if _, ok := g.profile.Items[state.Item]; !ok {
			return fmt.Errorf("saved drop references unknown item %s", state.Item)
		}
		if math.IsNaN(state.X) || math.IsInf(state.X, 0) || math.IsNaN(state.Z) || math.IsInf(state.Z, 0) ||
			!g.combat.nav.canStand(state.X, state.Z, nil) || g.combat.nav.inSafeZone(state.X, state.Z) {
			return fmt.Errorf("saved drop %s is not on free wild ground", state.ID)
		}
		if state.Owner == "" {
			if state.OwnerTicks != 0 {
				return fmt.Errorf("saved drop %s has ownership ticks without an owner", state.ID)
			}
		} else {
			if !validActionID(state.Owner) {
				return fmt.Errorf("saved drop %s has an invalid owner", state.ID)
			}
			if state.OwnerTicks <= 0 || state.OwnerTicks > g.profile.Player.OwnershipTicks {
				return fmt.Errorf("saved drop %s has invalid ownership ticks", state.ID)
			}
		}
		seen[state.ID] = true
		drop := &groundDrop{state}
		restored = append(restored, drop)
		if strings.HasPrefix(drop.ID, "drop.") {
			var sequence uint64
			if _, err := fmt.Sscanf(drop.ID, "drop.%d", &sequence); err == nil && sequence > nextDrop {
				nextDrop = sequence
			}
		}
	}
	if saved.NextDrop > nextDrop {
		nextDrop = saved.NextDrop
	}
	for _, drop := range restored {
		g.drops = append(g.drops, drop)
		g.dropByID[drop.ID] = drop
	}
	g.nextDrop = nextDrop
	return nil
}
