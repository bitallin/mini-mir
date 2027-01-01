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
	eventUnequip = "unequip"
	eventUse     = "use"
	eventLock    = "lock"
	eventSeen    = "seen"
	eventSplit   = "split"
	eventSort    = "sort"
	eventSalvage = "salvage"
	eventExpand  = "expand"
	eventEnhance = "enhance"

	slotWeapon    = "weapon"
	defaultBagCap = 24

	kindEquipment  = "equipment"
	kindConsumable = "consumable"
	kindMaterial   = "material"
	kindSpecial    = "special"

	maxBagCapacity      = 400
	inventoryOpLogLimit = 32
)

type itemUseRules struct {
	HealHP  int    `json:"heal_hp,omitempty"`
	HealPct int    `json:"heal_pct,omitempty"`
	XP      int    `json:"xp,omitempty"`
	Travel  string `json:"travel,omitempty"`
}

type itemRules struct {
	ID           string            `json:"id"`
	DisplayName  string            `json:"display_name"`
	Kind         string            `json:"kind,omitempty"`
	Asset        string            `json:"asset,omitempty"`
	Slot         string            `json:"slot,omitempty"`
	Rarity       string            `json:"rarity"`
	AttackBonus  int               `json:"attack_bonus"`
	DefenseBonus int               `json:"defense_bonus,omitempty"`
	MaxHPBonus   int               `json:"max_hp_bonus,omitempty"`
	Tier         int               `json:"tier,omitempty"`
	LevelReq     int               `json:"level_req,omitempty"`
	Starter      bool              `json:"starter"`
	TradePeer    string            `json:"trade_peer,omitempty"`
	AffixPool    []string          `json:"affix_pool,omitempty"`
	FixedAffixes []string          `json:"fixed_affixes,omitempty"`
	UniqueEffect *itemUniqueEffect `json:"unique_effect,omitempty"`
	SetID        string            `json:"set_id,omitempty"`
	StackMax     int               `json:"stack_max,omitempty"`
	Use          *itemUseRules     `json:"use,omitempty"`
}

// itemUniqueEffect is the rule effect carried by 传世 (unique) equipment. Each
// effect lands exactly once per character even if an item is duplicated.
type itemUniqueEffect struct {
	ID          string `json:"id"`
	DisplayName string `json:"display_name"`
	Description string `json:"description"`
}

type currencyRules struct {
	ID          string `json:"id"`
	DisplayName string `json:"display_name"`
	Icon        string `json:"icon"`
}

type itemCountRule struct {
	Item      string `json:"item"`
	Count     int    `json:"count"`
	TierCount int    `json:"tier_count,omitempty"`
}

type salvageRule struct {
	Gold       int             `json:"gold"`
	TierGold   int             `json:"tier_gold"`
	Currencies map[string]int  `json:"currencies,omitempty"`
	Items      []itemCountRule `json:"items"`
}

type enhanceCostRule struct {
	Gold       int             `json:"gold"`
	Currencies map[string]int  `json:"currencies,omitempty"`
	Items      []itemCountRule `json:"items"`
}

type enhanceRules struct {
	CapByTier       []int             `json:"cap_by_tier"`
	PercentPerLevel int               `json:"percent_per_level"`
	MinGain         int               `json:"min_gain"`
	Costs           []enhanceCostRule `json:"costs"`
}

type bagExpandRules struct {
	Step        int              `json:"step"`
	MaxCapacity int              `json:"max_capacity"`
	Costs       []map[string]int `json:"costs"`
}

type setBonusRule struct {
	Pieces       int            `json:"pieces"`
	Bonuses      map[string]int `json:"bonuses,omitempty"`
	Effect       string         `json:"effect,omitempty"`
	EffectParams map[string]int `json:"effect_params,omitempty"`
}

type setRules struct {
	DisplayName string         `json:"display_name"`
	Bonuses     []setBonusRule `json:"bonuses"`
}

type affixRules struct {
	ID          string   `json:"id"`
	DisplayName string   `json:"display_name"`
	Stat        string   `json:"stat"`
	Growth      string   `json:"growth,omitempty"`
	MinTier     int      `json:"min_tier,omitempty"`
	Min         int      `json:"min"`
	Max         int      `json:"max"`
	Slots       []string `json:"slots"`
	Weight      int      `json:"weight"`
}

type slotRules struct {
	Key      string `json:"key"`
	Category string `json:"category"`
	Label    string `json:"label"`
}

type growthPlayerRules struct {
	BaseMaxHP          int             `json:"base_max_hp"`
	MaxHPPerLevel      int             `json:"max_hp_per_level"`
	BaseAttack         int             `json:"base_attack"`
	AttackPerLevel     int             `json:"attack_per_level"`
	MaxLevel           int             `json:"max_level"`
	XPToNext           []int           `json:"xp_to_next"`
	PickupRangeM       float64         `json:"pickup_range_m"`
	BagCapacity        int             `json:"bag_capacity"`
	OwnershipTicks     int             `json:"ownership_ticks"`
	DropLifetimeTicks  int             `json:"drop_lifetime_ticks"`
	MaxGroundDrops     int             `json:"max_ground_drops"`
	StarterItem        string          `json:"starter_item"`
	StarterConsumables []itemCountRule `json:"starter_consumables,omitempty"`
	SupplyKit          []string        `json:"supply_kit,omitempty"`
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
	Exchanges   map[string]exchangeRule  `json:"exchanges,omitempty"`
	ID          string                   `json:"id"`
	Map         string                   `json:"map"`
	Player      growthPlayerRules        `json:"player"`
	FirstDrop   string                   `json:"first_drop"`
	Slots       []slotRules              `json:"slots,omitempty"`
	Affixes     map[string]affixRules    `json:"affixes,omitempty"`
	AffixCounts map[string]int           `json:"affix_counts,omitempty"`
	Items       map[string]itemRules     `json:"items"`
	Monsters    map[string]monsterReward `json:"monsters"`
	Currencies  []currencyRules          `json:"currencies,omitempty"`
	BagExpand   *bagExpandRules          `json:"bag_expand,omitempty"`
	Salvage     map[string]salvageRule   `json:"salvage,omitempty"`
	Enhance     *enhanceRules            `json:"enhance,omitempty"`
	AffixGrowth map[string][]int         `json:"affix_growth,omitempty"`
	Sets        map[string]setRules      `json:"sets,omitempty"`
}

// ownedItem is one weapon instance in a character's bag. Its instance ID is the
// drop ID that created it, so every reward remains traceable to its claim.
type ownedAffix struct {
	ID    string `json:"id"`
	Stat  string `json:"stat"`
	Value int    `json:"value"`
}

type ownedItem struct {
	ID      string       `json:"id"`
	Item    string       `json:"item"`
	Count   int          `json:"count,omitempty"`
	Affixes []ownedAffix `json:"affixes,omitempty"`
	Perfect bool         `json:"perfect,omitempty"`
	Locked  bool         `json:"locked,omitempty"`
	New     bool         `json:"new,omitempty"`
	Enhance int          `json:"enhance,omitempty"`
}

type autoSalvageRules struct {
	Enabled  bool     `json:"enabled"`
	Rarities []string `json:"rarities,omitempty"`
	Slots    []string `json:"slots,omitempty"`
}

type inventoryOp struct {
	RequestID string   `json:"request_id"`
	Op        string   `json:"op"`
	Payload   string   `json:"payload"`
	Item      string   `json:"item,omitempty"`
	Drop      string   `json:"drop,omitempty"`
	Count     int      `json:"count,omitempty"`
	Gold      int      `json:"gold,omitempty"`
	Moon      int      `json:"moon_essence,omitempty"`
	Capacity  int      `json:"capacity,omitempty"`
	Enhance   int      `json:"enhance,omitempty"`
	Items     []string `json:"items,omitempty"`
}

type pickupRecord struct {
	RequestID string `json:"request_id"`
	DropID    string `json:"drop_id"`
	Item      string `json:"item"`
}

type playerProgressState struct {
	Level                     int               `json:"level"`
	XP                        int               `json:"xp"`
	Bag                       []ownedItem       `json:"bag"`
	Equipped                  string            `json:"equipped"`
	Equipment                 map[string]string `json:"equipment,omitempty"`
	FirstDropGranted          bool              `json:"first_drop_granted,omitempty"`
	SupplyKitGranted          bool              `json:"supply_kit_granted,omitempty"`
	StarterConsumablesGranted bool              `json:"starter_consumables_granted,omitempty"`
	Pickups                   []pickupRecord    `json:"pickups,omitempty"`
	Currencies                map[string]int    `json:"currencies,omitempty"`
	BagCapacity               int               `json:"bag_capacity,omitempty"`
	BagNext                   uint64            `json:"bag_next,omitempty"`
	Ops                       []inventoryOp     `json:"inventory_ops,omitempty"`
	Skills                    map[string]int    `json:"skills,omitempty"`
	SkillPoints               int               `json:"skill_points,omitempty"`
	Quickbar                  []string          `json:"quickbar,omitempty"`
	Titles                    []string          `json:"titles,omitempty"`
	Title                     string            `json:"title,omitempty"`
	Talents                   map[string]int    `json:"talents,omitempty"`
	Fashion                   map[string]string `json:"fashion,omitempty"`
	FashionShow               *bool             `json:"fashion_show,omitempty"`
	Guild                     string            `json:"guild,omitempty"`
	PKMode                    string            `json:"pk_mode,omitempty"`
	PKValue                   int               `json:"pk_value,omitempty"`
	Artifact                  string            `json:"artifact,omitempty"`
	Toggles                   map[string]bool   `json:"toggles,omitempty"`
	TownBind                  string            `json:"town_bind,omitempty"`
	TravelReadyAtMs           int64             `json:"travel_ready_at_ms,omitempty"`
	TravelKitClaimed          bool              `json:"travel_kit_claimed,omitempty"`
	ConsumableBar             []string          `json:"consumable_bar,omitempty"`
	HuntTarget                string            `json:"hunt_target,omitempty"`
	AutoSalvage               autoSalvageRules  `json:"auto_salvage"`
}

type dropState struct {
	ID            string  `json:"id"`
	Item          string  `json:"item"`
	X             float64 `json:"x"`
	Z             float64 `json:"z"`
	Owner         string  `json:"owner,omitempty"`
	OwnerTicks    int     `json:"owner_ticks,omitempty"`
	LifetimeTicks int     `json:"lifetime_ticks,omitempty"`
}

type mapGrowthState struct {
	NextDrop uint64      `json:"next_drop"`
	Drops    []dropState `json:"drops,omitempty"`
}

type ownedItemState struct {
	ID      string       `json:"id"`
	Item    string       `json:"item"`
	Count   int          `json:"count,omitempty"`
	Affixes []ownedAffix `json:"affixes,omitempty"`
	Perfect bool         `json:"perfect,omitempty"`
	Locked  bool         `json:"locked,omitempty"`
	New     bool         `json:"new,omitempty"`
	Enhance int          `json:"enhance,omitempty"`
}

type playerGrowthState struct {
	Level             int                       `json:"level"`
	XP                int                       `json:"xp"`
	XPNext            int                       `json:"xp_next"`
	Attack            int                       `json:"attack"`
	Defense           int                       `json:"defense"`
	MaxHP             int                       `json:"max_hp"`
	MaxMP             int                       `json:"max_mp,omitempty"`
	Equipped          string                    `json:"equipped"`
	Equipment         map[string]string         `json:"equipment"`
	Appearance        map[string]string         `json:"appearance,omitempty"`
	Bag               []ownedItemState          `json:"bag"`
	Currencies        map[string]int            `json:"currencies"`
	BagCapacity       int                       `json:"bag_capacity"`
	Stats             map[string]int            `json:"stats,omitempty"`
	Breakdown         map[string]map[string]int `json:"breakdown,omitempty"`
	Skills            map[string]int            `json:"skills,omitempty"`
	SkillPoints       int                       `json:"skill_points,omitempty"`
	Quickbar          []string                  `json:"quickbar,omitempty"`
	Titles            []string                  `json:"titles,omitempty"`
	Title             string                    `json:"title,omitempty"`
	Talents           map[string]int            `json:"talents,omitempty"`
	TalentPoints      int                       `json:"talent_points,omitempty"`
	TalentPointsTotal int                       `json:"talent_points_total,omitempty"`
	Fashion           map[string]string         `json:"fashion,omitempty"`
	FashionShow       bool                      `json:"fashion_show"`
	Guild             string                    `json:"guild,omitempty"`
	PKMode            string                    `json:"pk_mode,omitempty"`
	PKValue           int                       `json:"pk_value,omitempty"`
	Artifact          string                    `json:"artifact,omitempty"`
	Toggles           map[string]bool           `json:"toggles,omitempty"`
	Body              string                    `json:"body,omitempty"`
	TownBind          string                    `json:"town_bind,omitempty"`
	ConsumableBar     []string                  `json:"consumable_bar,omitempty"`
	Hunt              *huntView                 `json:"hunt,omitempty"`
	AutoSalvage       autoSalvageRules          `json:"auto_salvage"`
}

type playerGrowthBrief struct {
	Level  int               `json:"level"`
	Item   string            `json:"item"`
	Gear   map[string]string `json:"gear,omitempty"`
	Title  string            `json:"title,omitempty"`
	Guild  string            `json:"guild,omitempty"`
	PKMode string            `json:"pk_mode,omitempty"`
	Body   string            `json:"body,omitempty"`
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
	token              string
	characterID        string
	requestID          string
	dropID             string
	item               string
	original           dropState
	index              int
	bagBefore          []ownedItem
	currenciesBefore   map[string]int
	currenciesCaptured bool
	bagNextBefore      uint64
	autoCount          int
	autoGold           int
	autoMoon           int
	autoItems          []string
}

type progressState struct {
	level                     int
	xp                        int
	bag                       []ownedItem
	equipped                  string
	equipment                 map[string]string
	firstDropGranted          bool
	supplyKitGranted          bool
	starterConsumablesGranted bool
	pickups                   []pickupRecord
	currencies                map[string]int
	bagCapacity               int
	bagNext                   uint64
	ops                       []inventoryOp
	characterInitialized      bool
	skills                    map[string]int
	skillPoints               int
	quickbar                  []string
	titles                    []string
	title                     string
	talents                   map[string]int
	fashion                   map[string]string
	fashionShow               bool
	guild                     string
	pkMode                    string
	pkValue                   int
	artifact                  string
	toggles                   map[string]bool
	townBind                  string
	travelReadyAt             int64
	travelKitClaimed          bool
	consumableBar             []string
	huntTarget                string
	autoSalvage               autoSalvageRules
}

type playerStats struct {
	Attack  int
	Defense int
	MaxHP   int
	MaxMP   int
}

type groundDrop struct {
	dropState
}

type growth struct {
	profile     *growthProfile
	combat      *combat
	character   *characterRules
	rng         *rand.Rand
	drops       []*groundDrop
	dropByID    map[string]*groundDrop
	nextDrop    uint64
	dropVersion uint64
}

var defaultEquipmentSlots = []slotRules{
	{Key: "weapon", Category: "weapon", Label: "武器"},
	{Key: "helmet", Category: "helmet", Label: "头盔"},
	{Key: "armor", Category: "armor", Label: "衣服"},
	{Key: "necklace", Category: "necklace", Label: "项链"},
	{Key: "bracelet_1", Category: "bracelet", Label: "手镯·左"},
	{Key: "bracelet_2", Category: "bracelet", Label: "手镯·右"},
	{Key: "ring_1", Category: "ring", Label: "戒指·左"},
	{Key: "ring_2", Category: "ring", Label: "戒指·右"},
	{Key: "belt", Category: "belt", Label: "腰带"},
	{Key: "boots", Category: "boots", Label: "靴子"},
	{Key: "medal", Category: "medal", Label: "勋章"},
	{Key: "pendant", Category: "pendant", Label: "玉佩"},
}

func validItemSlot(slot string) bool {
	switch slot {
	case "weapon", "armor", "helmet", "necklace", "bracelet", "ring", "belt", "boots", "medal", "pendant",
		"special_ring", "legacy", "seal", "soul_bone", "beast", "relic", "rune":
		return true
	default:
		return false
	}
}

// gearStats are the 24 additive attributes an affix or set bonus may grant.
var gearStats = map[string]bool{
	"attack": true, "defense": true, "max_hp": true, "max_mp": true,
	"crit_rate": true, "crit_damage": true, "attack_speed": true, "damage_bonus": true,
	"break_power": true, "damage_reduction": true, "poise": true, "life_steal": true,
	"mana_regen": true, "cooldown_reduction": true, "move_speed": true,
	"fire_damage": true, "frost_damage": true, "shadow_damage": true,
	"fire_resist": true, "frost_resist": true, "shadow_resist": true,
	"moonlight_max": true, "moonlight_gain": true, "moonlight_power": true,
}

var uniqueEffectIDs = map[string]bool{
	"effect.reed_heart": true, "effect.moon_haste": true, "effect.still_night": true, "effect.frost_vow": true,
	"effect.vigil_seal": true, "effect.dawn_sigil": true, "effect.moon_stride": true,
}

func validAffixStat(stat string) bool {
	return gearStats[stat]
}

func validAffixGrowth(growth string) bool {
	return growth == "" || growth == "flat" || growth == "percent" || growth == "rate"
}

func affixMinTier(rule affixRules) int {
	if rule.MinTier < 1 {
		return 1
	}
	return rule.MinTier
}

func roundScaled(value, percent int) int {
	if value <= 0 {
		return 0
	}
	scaled := (value*percent + 50) / 100
	if scaled < 1 {
		scaled = 1
	}
	return scaled
}

// affixMultiplier returns the tier growth multiplier (in percent) for an affix.
func (g *growth) affixMultiplier(rule affixRules, tier int) int {
	if g == nil || g.profile == nil || rule.Growth == "" {
		return 100
	}
	curve := g.profile.AffixGrowth[rule.Growth]
	if len(curve) == 0 {
		return 100
	}
	if tier < 1 {
		tier = 1
	}
	if tier > len(curve) {
		tier = len(curve)
	}
	if curve[tier-1] > 0 {
		return curve[tier-1]
	}
	return 100
}

// affixRange returns the effective [min, max] roll range at the item's tier.
func (g *growth) affixRange(rule affixRules, tier int) (int, int) {
	mult := g.affixMultiplier(rule, tier)
	return roundScaled(rule.Min, mult), roundScaled(rule.Max, mult)
}

func itemLevelReq(item itemRules) int {
	if item.LevelReq <= 0 {
		return 1
	}
	return item.LevelReq
}

func itemTier(item itemRules) int {
	if item.Tier <= 0 {
		return 1
	}
	return item.Tier
}

func (g *growth) slotDefs() []slotRules {
	if g != nil && g.profile != nil && len(g.profile.Slots) > 0 {
		return g.profile.Slots
	}
	return defaultEquipmentSlots
}

func slotCategoryOf(key string, slots []slotRules) (string, bool) {
	for _, slot := range slots {
		if slot.Key == key {
			return slot.Category, true
		}
	}
	return "", false
}

func (g *growth) slotsForCategory(category string) []string {
	var keys []string
	for _, slot := range g.slotDefs() {
		if slot.Category == category {
			keys = append(keys, slot.Key)
		}
	}
	return keys
}

func (g *growth) affixCount(rarity string) int {
	counts := map[string]int{"common": 0, "rare": 1, "epic": 2}
	if g != nil && g.profile != nil && g.profile.AffixCounts != nil {
		for key, value := range g.profile.AffixCounts {
			counts[key] = value
		}
	}
	if count, ok := counts[rarity]; ok && count > 0 {
		return count
	}
	return 0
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
		player.PickupRangeM <= 0 || player.BagCapacity < 1 || player.BagCapacity > maxBagCapacity ||
		player.OwnershipTicks <= 0 || player.DropLifetimeTicks <= 0 || player.OwnershipTicks > player.DropLifetimeTicks ||
		player.MaxGroundDrops < 1 {
		return fmt.Errorf("growth profile %s has invalid player rules", profile.ID)
	}
	for _, threshold := range player.XPToNext {
		if threshold <= 0 {
			return fmt.Errorf("growth profile %s has a non-positive xp threshold", profile.ID)
		}
	}
	slots := profile.Slots
	if len(slots) == 0 {
		slots = defaultEquipmentSlots
	}
	seenSlots := make(map[string]bool, len(slots))
	hasWeaponSlot := false
	for _, slot := range slots {
		if slot.Key == "" || slot.Label == "" || !validItemSlot(slot.Category) || seenSlots[slot.Key] {
			return fmt.Errorf("growth profile %s has an invalid equipment slot", profile.ID)
		}
		seenSlots[slot.Key] = true
		if slot.Category == "weapon" {
			hasWeaponSlot = true
		}
	}
	if !hasWeaponSlot {
		return fmt.Errorf("growth profile %s has no weapon slot", profile.ID)
	}
	for id, rule := range profile.Affixes {
		if id != rule.ID || id == "" || rule.DisplayName == "" || !validAffixStat(rule.Stat) ||
			!validAffixGrowth(rule.Growth) || rule.MinTier < 0 || rule.MinTier > 10 ||
			rule.Min < 1 || rule.Max < rule.Min || rule.Max > 100 || rule.Weight < 1 || rule.Weight > 100 || len(rule.Slots) == 0 {
			return fmt.Errorf("growth profile %s has invalid affix %s", profile.ID, id)
		}
		seen := make(map[string]bool, len(rule.Slots))
		for _, slot := range rule.Slots {
			if !validItemSlot(slot) || seen[slot] {
				return fmt.Errorf("growth profile %s affix %s has invalid slots", profile.ID, id)
			}
			seen[slot] = true
		}
	}
	if len(profile.AffixGrowth) > 0 {
		for _, curveName := range []string{"flat", "percent", "rate"} {
			curve := profile.AffixGrowth[curveName]
			if len(curve) != 10 || curve[0] != 100 {
				return fmt.Errorf("growth profile %s has invalid affix_growth curve %s", profile.ID, curveName)
			}
			for index := 1; index < len(curve); index++ {
				if curve[index] <= curve[index-1] || curve[index] > 1000 {
					return fmt.Errorf("growth profile %s has invalid affix_growth curve %s", profile.ID, curveName)
				}
			}
		}
	}
	counts := map[string]int{"common": 0, "rare": 1, "epic": 2}
	if profile.AffixCounts != nil {
		for key, value := range profile.AffixCounts {
			if key != "common" && key != "rare" && key != "epic" {
				return fmt.Errorf("growth profile %s has unknown affix count %s", profile.ID, key)
			}
			if value < 0 || value > 4 {
				return fmt.Errorf("growth profile %s has invalid affix count", profile.ID)
			}
			counts[key] = value
		}
	}
	if counts["common"] > counts["rare"] || counts["rare"] > counts["epic"] {
		return fmt.Errorf("growth profile %s affix counts must be non-decreasing", profile.ID)
	}
	if len(profile.Items) == 0 {
		return fmt.Errorf("growth profile %s has no items", profile.ID)
	}
	starters := 0
	for id, item := range profile.Items {
		if id != item.ID || id == "" || item.DisplayName == "" ||
			(item.Rarity != growthRarityCommon && item.Rarity != growthRarityRare && item.Rarity != growthRarityEpic) {
			return fmt.Errorf("growth profile %s has invalid item %s", profile.ID, id)
		}
		switch itemKindOf(item) {
		case kindEquipment:
			if item.Asset == "" || !validItemSlot(item.Slot) ||
				item.AttackBonus < 0 || item.DefenseBonus < 0 || item.MaxHPBonus < 0 ||
				item.Tier < 0 || item.Tier > 10 || item.LevelReq < 0 || item.LevelReq > 50 ||
				item.StackMax != 0 || item.Use != nil {
				return fmt.Errorf("growth profile %s has invalid item %s", profile.ID, id)
			}
			if item.Starter {
				starters++
				if item.Slot != slotWeapon || itemLevelReq(item) != 1 {
					return fmt.Errorf("growth profile %s starter item must be a level-1 weapon", profile.ID)
				}
			}
			seenAffixes := make(map[string]bool, len(item.AffixPool))
			eligibleStats := make(map[string]bool)
			for _, affixID := range item.AffixPool {
				rule, ok := profile.Affixes[affixID]
				if !ok || seenAffixes[affixID] {
					return fmt.Errorf("growth profile %s item %s has invalid affix %s", profile.ID, id, affixID)
				}
				allowed := false
				for _, slot := range rule.Slots {
					if slot == item.Slot {
						allowed = true
						break
					}
				}
				if !allowed {
					return fmt.Errorf("growth profile %s item %s affix %s does not allow slot %s", profile.ID, id, affixID, item.Slot)
				}
				if affixMinTier(rule) > itemTier(item) {
					return fmt.Errorf("growth profile %s item %s affix %s unlocks above item tier", profile.ID, id, affixID)
				}
				eligibleStats[rule.Stat] = true
				seenAffixes[affixID] = true
			}
			if len(item.AffixPool) > 0 && len(profile.Affixes) == 0 {
				return fmt.Errorf("growth profile %s item %s has affixes without definitions", profile.ID, id)
			}
			if len(item.AffixPool) > 0 && len(eligibleStats) < counts[item.Rarity] {
				return fmt.Errorf("growth profile %s item %s affix pool lacks distinct stats", profile.ID, id)
			}
			if len(item.FixedAffixes) > 0 || item.UniqueEffect != nil {
				if len(item.FixedAffixes) == 0 || len(item.FixedAffixes) > 3 || len(item.AffixPool) != 0 || item.UniqueEffect == nil {
					return fmt.Errorf("growth profile %s item %s has invalid unique definition", profile.ID, id)
				}
				effect := item.UniqueEffect
				if !uniqueEffectIDs[effect.ID] || effect.DisplayName == "" || effect.Description == "" || item.SetID != "" {
					return fmt.Errorf("growth profile %s item %s has invalid unique effect", profile.ID, id)
				}
				fixedSeen := make(map[string]bool, len(item.FixedAffixes))
				fixedStats := make(map[string]bool, len(item.FixedAffixes))
				for _, affixID := range item.FixedAffixes {
					rule, ok := profile.Affixes[affixID]
					if !ok || fixedSeen[affixID] || fixedStats[rule.Stat] {
						return fmt.Errorf("growth profile %s item %s has invalid fixed affix %s", profile.ID, id, affixID)
					}
					allowed := false
					for _, slot := range rule.Slots {
						if slot == item.Slot {
							allowed = true
							break
						}
					}
					if !allowed || affixMinTier(rule) > itemTier(item) {
						return fmt.Errorf("growth profile %s item %s fixed affix %s is not allowed", profile.ID, id, affixID)
					}
					fixedSeen[affixID] = true
					fixedStats[rule.Stat] = true
				}
			}
		case kindConsumable, kindMaterial, kindSpecial:
			if item.StackMax < 1 || item.StackMax > 999 || item.Slot != "" || item.Asset != "" ||
				item.Starter || item.TradePeer != "" || len(item.AffixPool) != 0 || item.SetID != "" ||
				len(item.FixedAffixes) != 0 || item.UniqueEffect != nil ||
				item.AttackBonus != 0 || item.DefenseBonus != 0 || item.MaxHPBonus != 0 ||
				item.Tier != 0 || item.LevelReq != 0 {
				return fmt.Errorf("growth profile %s has invalid item %s", profile.ID, id)
			}
			if itemKindOf(item) == kindMaterial {
				if item.Use != nil {
					return fmt.Errorf("growth profile %s material item %s must not define use", profile.ID, id)
				}
			} else if item.Use == nil || !validUseRules(*item.Use) {
				return fmt.Errorf("growth profile %s item %s has invalid use rules", profile.ID, id)
			}
		default:
			return fmt.Errorf("growth profile %s item %s has invalid kind", profile.ID, id)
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
	if len(player.SupplyKit) > 32 || supplyKitSlots(profile, player.SupplyKit) > player.BagCapacity {
		return fmt.Errorf("growth profile %s supply_kit does not fit the bag", profile.ID)
	}
	for _, kitItem := range player.SupplyKit {
		item, ok := profile.Items[kitItem]
		if !ok || itemLevelReq(item) > player.MaxLevel {
			return fmt.Errorf("growth profile %s supply_kit has invalid item %s", profile.ID, kitItem)
		}
	}
	if len(player.StarterConsumables) > 8 {
		return fmt.Errorf("growth profile %s starter_consumables is too long", profile.ID)
	}
	seenStarterConsumables := make(map[string]bool, len(player.StarterConsumables))
	starterSlots := 1
	for _, entry := range player.StarterConsumables {
		item, ok := profile.Items[entry.Item]
		if !ok || itemKindOf(item) != kindConsumable || item.Use == nil ||
			entry.Count < 1 || entry.Count > itemStackMaxOf(item) || seenStarterConsumables[entry.Item] {
			return fmt.Errorf("growth profile %s starter_consumables has invalid item %s", profile.ID, entry.Item)
		}
		seenStarterConsumables[entry.Item] = true
		starterSlots++
	}
	if starterSlots+supplyKitSlots(profile, player.SupplyKit)-1 > player.BagCapacity {
		return fmt.Errorf("growth profile %s starter_consumables and supply_kit do not fit the bag", profile.ID)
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
			item, ok := profile.Items[drop.Item]
			if !ok || seen[drop.Item] || drop.Weight <= 0 || drop.Weight > 100 || itemLevelReq(item) > player.MaxLevel {
				return fmt.Errorf("growth profile %s monster %s has invalid drop rule", profile.ID, monsterID)
			}
			seen[drop.Item] = true
			weight += drop.Weight
		}
		if weight > 100 {
			return fmt.Errorf("growth profile %s monster %s drop weights exceed 100", profile.ID, monsterID)
		}
	}
	if err := validateExchanges(profile); err != nil {
		return err
	}
	return validateInventoryRules(profile)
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
			level:     1,
			bag:       []ownedItem{{ID: starterInstanceID, Item: g.profile.Player.StarterItem}},
			equipped:  starterInstanceID,
			equipment: map[string]string{slotWeapon: starterInstanceID},
		}
	}
	progress := p.progress
	if progress.equipment == nil {
		progress.equipment = make(map[string]string)
	}
	if progress.equipped != progress.equipment[slotWeapon] {
		if progress.equipped == "" {
			delete(progress.equipment, slotWeapon)
		} else {
			progress.equipment[slotWeapon] = progress.equipped
		}
	}
	if g.hasCharacter() && !progress.characterInitialized {
		g.initCharacterProgress(progress)
	}
	if !progress.starterConsumablesGranted && len(g.profile.Player.StarterConsumables) > 0 {
		g.ensureStarterConsumables(progress)
	}
	return progress
}

// ensureStarterConsumables grants the content-defined travel stones once for
// every player. Existing saves without the marker are backfilled on restore;
// if the bag is full the marker stays clear so a later load can retry.
func (g *growth) ensureStarterConsumables(progress *progressState) bool {
	if g == nil || progress == nil {
		return false
	}
	if progress.starterConsumablesGranted {
		return true
	}
	if len(g.profile.Player.StarterConsumables) == 0 {
		return true
	}
	sim := &progressState{
		bag: copyOwnedItems(progress.bag), bagCapacity: progress.bagCapacity, bagNext: progress.bagNext,
	}
	for _, entry := range g.profile.Player.StarterConsumables {
		if !g.addToBag(sim, entry.Item, "", entry.Count, false) {
			return false
		}
	}
	for _, entry := range g.profile.Player.StarterConsumables {
		if !g.addToBag(progress, entry.Item, "", entry.Count, true) {
			return false
		}
	}
	progress.starterConsumablesGranted = true
	return true
}

func (g *growth) ownedItemForInstance(progress *progressState, instance string) (ownedItem, bool) {
	for _, owned := range progress.bag {
		if owned.ID == instance {
			return owned, true
		}
	}
	return ownedItem{}, false
}

func (g *growth) itemForInstance(progress *progressState, instance string) (itemRules, bool) {
	owned, ok := g.ownedItemForInstance(progress, instance)
	if !ok {
		return itemRules{}, false
	}
	item, ok := g.profile.Items[owned.Item]
	return item, ok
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
		bag = append(bag, ownedItemState{
			ID: owned.ID, Item: owned.Item, Count: owned.Count,
			Affixes: append([]ownedAffix(nil), owned.Affixes...), Perfect: owned.Perfect,
			Locked: owned.Locked, New: owned.New, Enhance: owned.Enhance,
		})
	}
	equipment := make(map[string]string, len(progress.equipment))
	for key, instance := range progress.equipment {
		if instance != "" {
			equipment[key] = instance
		}
	}
	currencies := make(map[string]int, len(g.profile.Currencies))
	for _, currency := range g.profile.Currencies {
		currencies[currency.ID] = g.currency(progress, currency.ID)
	}
	calculated := g.calculateStats(p)
	stats := map[string]int{}
	for _, key := range characterAdditiveStats {
		if key == "xp_bonus" {
			continue // 元属性：经验加成不进入战斗属性面板
		}
		if value := calculated.Values[key]; value != 0 {
			stats[key] = value
		}
	}
	stats["defense_reduction"] = calculated.Values["defense_reduction"]
	stats["effective_hp"] = calculated.Values["effective_hp"]
	state := &playerGrowthState{
		Level: progress.level, XP: progress.xp, XPNext: g.xpNext(progress.level),
		Attack: calculated.Attack, Defense: calculated.Defense, MaxHP: calculated.MaxHP, MaxMP: calculated.MaxMP,
		Equipped: progress.equipped, Equipment: equipment, Appearance: g.appearanceMap(progress),
		Bag: bag, Currencies: currencies, BagCapacity: g.capacity(progress), Body: normalizeBody(p.body),
	}
	if g.hasCharacter() {
		state.Stats = stats
		// 经验加成 is a meta attribute: keep it out of the battle panel and
		// snapshots, matching the filtered Stats map above.
		breakdown := make(map[string]map[string]int, len(calculated.Breakdown))
		for stat, sources := range calculated.Breakdown {
			if stat == "xp_bonus" {
				continue
			}
			breakdown[stat] = sources
		}
		state.Breakdown = breakdown
		state.Skills = copyIntMap(progress.skills)
		state.SkillPoints = progress.skillPoints
		state.Quickbar = append([]string(nil), progress.quickbar...)
		state.Titles = append([]string(nil), progress.titles...)
		state.Title = progress.title
		state.Talents = copyIntMap(progress.talents)
		state.TalentPoints = g.talentPointsAvailable(progress)
		state.TalentPointsTotal = g.totalTalentPoints(progress.level)
		state.Fashion = copyStringMap(progress.fashion)
		state.FashionShow = progress.fashionShow
		state.Guild = progress.guild
		state.PKMode = progress.pkMode
		state.PKValue = progress.pkValue
		state.Artifact = progress.artifact
		state.Toggles = copyBoolMap(progress.toggles)
	}
	state.TownBind = progress.townBind
	state.ConsumableBar = g.consumableBarFor(progress)
	state.Hunt = g.huntViewFor(progress)
	state.AutoSalvage = copyAutoSalvage(progress.autoSalvage)
	return state
}

// playerBrief carries the public exterior another player needs (level, title,
// guild, PK mode and the equipped appearance) without exposing their bag or
// experience.
func (g *growth) playerBrief(p *player) *playerGrowthBrief {
	progress := g.ensureProgress(p)
	appearance := g.appearanceFor(progress)
	item := appearance[slotWeapon]
	brief := &playerGrowthBrief{Level: progress.level, Item: item, Gear: appearance, Body: normalizeBody(p.body)}
	if g.hasCharacter() {
		brief.Title = progress.title
		brief.Guild = progress.guild
		brief.PKMode = progress.pkMode
	}
	return brief
}

func (g *growth) isEquipped(progress *progressState, instance string) bool {
	for _, equipped := range progress.equipment {
		if equipped == instance {
			return true
		}
	}
	return false
}

func (g *growth) equippedSlot(progress *progressState, instance string) string {
	keys := make([]string, 0, len(progress.equipment))
	for key, equipped := range progress.equipment {
		if equipped == instance {
			keys = append(keys, key)
		}
	}
	sort.Strings(keys)
	if len(keys) == 0 {
		return ""
	}
	return keys[0]
}

func (g *growth) resolveEquipSlot(progress *progressState, instance string, item itemRules, preferred string) (string, bool) {
	keys := g.slotsForCategory(item.Slot)
	if g.profile.Exchanges[item.ID].Rank != "" && len(keys) > 1 {
		keys = keys[:1]
		if preferred != "" && preferred != keys[0] {
			return "", false
		}
	}
	if len(keys) == 0 {
		return "", false
	}
	if preferred != "" {
		category, ok := slotCategoryOf(preferred, g.slotDefs())
		if !ok || category != item.Slot {
			return "", false
		}
		return preferred, true
	}
	if slot := g.equippedSlot(progress, instance); slot != "" {
		if category, ok := slotCategoryOf(slot, g.slotDefs()); ok && category == item.Slot {
			return slot, true
		}
	}
	for _, key := range keys {
		if progress.equipment[key] == "" {
			return key, true
		}
	}
	return keys[0], true
}

// rollItemAffixes rolls random affixes for an item, or materialises the fixed
// max-rolled affixes of 传世 (unique) equipment. A single item never repeats an
// affix stat, and affixes unlock only once the item tier reaches min_tier.
func (g *growth) rollItemAffixes(item itemRules) ([]ownedAffix, bool) {
	if g == nil || g.profile == nil || len(g.profile.Affixes) == 0 {
		return nil, false
	}
	tier := itemTier(item)
	if len(item.FixedAffixes) > 0 {
		affixes := make([]ownedAffix, 0, len(item.FixedAffixes))
		seenStats := make(map[string]bool, len(item.FixedAffixes))
		seenIDs := make(map[string]bool, len(item.FixedAffixes))
		for _, id := range item.FixedAffixes {
			rule, ok := g.profile.Affixes[id]
			if !ok || seenIDs[id] || seenStats[rule.Stat] || affixMinTier(rule) > tier {
				continue
			}
			_, max := g.affixRange(rule, tier)
			affixes = append(affixes, ownedAffix{ID: rule.ID, Stat: rule.Stat, Value: max})
			seenIDs[id] = true
			seenStats[rule.Stat] = true
		}
		if len(affixes) == 0 {
			return nil, false
		}
		return affixes, false
	}
	if len(item.AffixPool) == 0 {
		return nil, false
	}
	count := g.affixCount(item.Rarity)
	if count <= 0 {
		return nil, false
	}
	pool := make([]affixRules, 0, len(item.AffixPool))
	for _, id := range item.AffixPool {
		if rule, ok := g.profile.Affixes[id]; ok && affixMinTier(rule) <= tier {
			pool = append(pool, rule)
		}
	}
	if len(pool) == 0 {
		return nil, false
	}
	affixes := make([]ownedAffix, 0, count)
	usedStats := make(map[string]bool, count)
	perfect := true
	for len(affixes) < count {
		candidates := make([]affixRules, 0, len(pool))
		for _, rule := range pool {
			if !usedStats[rule.Stat] {
				candidates = append(candidates, rule)
			}
		}
		if len(candidates) == 0 {
			break
		}
		total := 0
		for _, rule := range candidates {
			total += rule.Weight
		}
		pick := g.rng.Intn(total)
		chosen := 0
		for index, rule := range candidates {
			pick -= rule.Weight
			if pick < 0 {
				chosen = index
				break
			}
		}
		rule := candidates[chosen]
		next := make([]affixRules, 0, len(pool)-1)
		for _, candidate := range pool {
			if candidate.ID != rule.ID {
				next = append(next, candidate)
			}
		}
		pool = next
		usedStats[rule.Stat] = true
		min, max := g.affixRange(rule, tier)
		value := min
		if max > min {
			value += g.rng.Intn(max - min + 1)
		}
		if value != max {
			perfect = false
		}
		affixes = append(affixes, ownedAffix{ID: rule.ID, Stat: rule.Stat, Value: value})
	}
	if len(affixes) == 0 {
		return nil, false
	}
	return affixes, perfect
}

func (g *growth) validateOwnedAffixes(item itemRules, affixes []ownedAffix, perfect bool) error {
	tier := itemTier(item)
	if len(item.FixedAffixes) > 0 {
		if len(affixes) != len(item.FixedAffixes) {
			return fmt.Errorf("item %s fixed affixes are incomplete", item.ID)
		}
		if perfect {
			return fmt.Errorf("item %s unique affixes cannot be perfect", item.ID)
		}
		seen := make(map[string]bool, len(affixes))
		seenStats := make(map[string]bool, len(affixes))
		for _, affix := range affixes {
			rule, ok := g.profile.Affixes[affix.ID]
			if !ok || seen[affix.ID] || seenStats[rule.Stat] {
				return fmt.Errorf("item %s has an invalid affix %s", item.ID, affix.ID)
			}
			valid := false
			for _, id := range item.FixedAffixes {
				if id == affix.ID {
					valid = true
					break
				}
			}
			if !valid || affixMinTier(rule) > tier {
				return fmt.Errorf("item %s has an invalid affix %s", item.ID, affix.ID)
			}
			_, max := g.affixRange(rule, tier)
			if rule.Stat != affix.Stat || affix.Value != max {
				return fmt.Errorf("item %s has an out-of-range affix %s", item.ID, affix.ID)
			}
			seen[affix.ID] = true
			seenStats[rule.Stat] = true
		}
		return nil
	}
	if len(affixes) == 0 {
		if perfect {
			return fmt.Errorf("item without affixes marked perfect")
		}
		return nil
	}
	if len(item.AffixPool) == 0 {
		return fmt.Errorf("item %s cannot carry affixes", item.ID)
	}
	maxCount := g.affixCount(item.Rarity)
	if maxCount <= 0 || len(affixes) > maxCount || len(affixes) > len(item.AffixPool) {
		return fmt.Errorf("item %s has too many affixes", item.ID)
	}
	allowed := make(map[string]bool, len(item.AffixPool))
	for _, id := range item.AffixPool {
		allowed[id] = true
	}
	seen := make(map[string]bool, len(affixes))
	seenStats := make(map[string]bool, len(affixes))
	allMax := true
	for _, affix := range affixes {
		if !allowed[affix.ID] || seen[affix.ID] {
			return fmt.Errorf("item %s has an invalid affix %s", item.ID, affix.ID)
		}
		rule, ok := g.profile.Affixes[affix.ID]
		if !ok || rule.Stat != affix.Stat {
			return fmt.Errorf("item %s has an out-of-range affix %s", item.ID, affix.ID)
		}
		if seenStats[rule.Stat] {
			return fmt.Errorf("item %s repeats affix stat %s", item.ID, rule.Stat)
		}
		if affixMinTier(rule) > tier {
			return fmt.Errorf("item %s affix %s unlocks above its tier", item.ID, affix.ID)
		}
		min, max := g.affixRange(rule, tier)
		if affix.Value < min || affix.Value > max {
			return fmt.Errorf("item %s has an out-of-range affix %s", item.ID, affix.ID)
		}
		slotOK := false
		for _, slot := range rule.Slots {
			if slot == item.Slot {
				slotOK = true
				break
			}
		}
		if !slotOK {
			return fmt.Errorf("item %s affix %s does not allow its slot", item.ID, affix.ID)
		}
		if affix.Value != max {
			allMax = false
		}
		seen[affix.ID] = true
		seenStats[rule.Stat] = true
	}
	if perfect != allMax {
		return fmt.Errorf("item %s perfect flag is inconsistent", item.ID)
	}
	return nil
}

func (g *growth) snapshotDrops(w *instance, viewer *player) []dropView {
	radius := w.snapshotRadius(viewer)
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
	if g.hasCharacter() {
		if bonus := g.calculateStats(p).value("xp_bonus"); bonus > 0 {
			amount += amount * bonus / 100
		}
	}
	progress.xp += amount
	f.version++
	g.combat.emitEvent(combatEvent{
		Kind: eventXP, Source: p.ID, Amount: amount, X: p.X, Z: p.Z,
	})
	leveled := false
	levelsGained := 0
	for progress.level < g.profile.Player.MaxLevel {
		next := g.xpNext(progress.level)
		if progress.xp < next {
			break
		}
		progress.xp -= next
		progress.level++
		leveled = true
		levelsGained++
	}
	if progress.level >= g.profile.Player.MaxLevel {
		// Max-level progress is persisted with zero XP; discarded overflow
		// must not fail restore validation after a restart.
		progress.xp = 0
	}
	if leveled {
		if g.hasCharacter() {
			progress.skillPoints += levelsGained * g.character.Rules.SkillPointsPerLevel
		}
		stats := g.calculateStats(p)
		f.maxHP, f.maxMP = stats.MaxHP, stats.MaxMP
		f.hp, f.mp = f.maxHP, f.maxMP
		f.version++
		g.combat.emitEvent(combatEvent{
			Kind: eventLevelUp, Source: p.ID, Level: progress.level, X: p.X, Z: p.Z,
		})
		if g.hasCharacter() {
			artifactIDs := make([]string, 0, len(g.character.Artifacts))
			for id := range g.character.Artifacts {
				artifactIDs = append(artifactIDs, id)
			}
			sort.Strings(artifactIDs)
			for _, id := range artifactIDs {
				artifact := g.character.Artifacts[id]
				if progress.level-levelsGained < artifact.UnlockLevel && progress.level >= artifact.UnlockLevel {
					g.combat.emitEvent(combatEvent{
						Kind: eventArtifact, Source: p.ID, Artifact: id, Reason: "unlocked", X: p.X, Z: p.Z,
					})
				}
			}
		}
		g.reconcileTitles(w, p, true)
	}
	if g.hasCharacter() && progress.pkMode == "" {
		progress.pkMode = pkModePeace
	}
}

// dropAt resolves a percentile roll in [0, 100). Unallocated weight means no drop.
func (reward monsterReward) dropAt(roll int) string {
	for _, rule := range reward.Drops {
		if roll < rule.Weight {
			return rule.Item
		}
		roll -= rule.Weight
	}
	return ""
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
		itemID = reward.dropAt(g.rng.Intn(100))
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
	drop := &groundDrop{dropState{
		ID: id, Item: itemID, X: x, Z: z, LifetimeTicks: g.profile.Player.DropLifetimeTicks,
	}}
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
		g.rewardHunt(w, p, monster)
	}
	itemID := ""
	if len(reward.Drops) > 0 {
		itemID = reward.dropAt(g.rng.Intn(100))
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

func (g *growth) syncMax(p *player, f *fighter) {
	if g == nil || f == nil {
		return
	}
	g.clearInactiveSetEffects(p, f)
	stats := g.calculateStats(p)
	oldMaxHP, oldMaxMP := f.maxHP, f.maxMP
	f.maxHP, f.maxMP = stats.MaxHP, stats.MaxMP
	if moonMax := max(1, stats.value("moonlight_max")); f.moonlight > moonMax {
		f.moonlight = moonMax
	}
	if f.alive {
		if f.maxHP != oldMaxHP {
			f.hp = min(f.maxHP, max(1, f.hp+(f.maxHP-oldMaxHP)))
		}
		if f.maxMP != oldMaxMP {
			f.mp = min(f.maxMP, max(0, f.mp+(f.maxMP-oldMaxMP)))
		} else if f.mp > f.maxMP {
			f.mp = f.maxMP
		}
	} else {
		f.hp = 0
		f.mp = min(f.mp, f.maxMP)
	}
}

func (g *growth) adjustMaxHP(p *player, f *fighter, oldMax int) {
	g.syncMax(p, f)
}

func (g *growth) equip(w *instance, p *player, f *fighter, itemID, preferredSlot string) {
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
	item, ok := g.profile.Items[owned.Item]
	if !ok {
		g.deny(p, "not_owned", "", "")
		return
	}
	if itemKindOf(item) != kindEquipment {
		g.deny(p, "not_equipment", itemID, "")
		return
	}
	if progress.level < itemLevelReq(item) {
		g.deny(p, "level_too_low", itemID, "")
		return
	}
	slot, ok := g.resolveEquipSlot(progress, owned.ID, item, preferredSlot)
	if !ok {
		g.deny(p, "wrong_slot", itemID, "")
		return
	}
	if progress.equipment[slot] == owned.ID {
		return
	}
	oldMax := g.maxHP(p)
	for key, equipped := range progress.equipment {
		if equipped == owned.ID {
			delete(progress.equipment, key)
		}
	}
	progress.equipment[slot] = owned.ID
	if slot == slotWeapon {
		progress.equipped = owned.ID
	}
	g.adjustMaxHP(p, f, oldMax)
	f.version++
	g.combat.emitEvent(combatEvent{
		Kind: eventEquip, Source: p.ID, Item: owned.Item, Drop: owned.ID, Slot: slot, X: p.X, Z: p.Z,
	})
}

func (g *growth) unequip(w *instance, p *player, f *fighter, itemID, slotHint string) {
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
	slot := ""
	if slotHint != "" {
		if progress.equipment[slotHint] == owned.ID {
			slot = slotHint
		}
	} else {
		slot = g.equippedSlot(progress, owned.ID)
	}
	if slot == "" {
		g.deny(p, "not_equipped", itemID, "")
		return
	}
	oldMax := g.maxHP(p)
	delete(progress.equipment, slot)
	if slot == slotWeapon {
		progress.equipped = ""
	}
	g.adjustMaxHP(p, f, oldMax)
	f.version++
	g.combat.emitEvent(combatEvent{
		Kind: eventUnequip, Source: p.ID, Item: owned.Item, Drop: owned.ID, Slot: slot, X: p.X, Z: p.Z,
	})
}

// trade exchanges one unequipped bag weapon for its catalogued peer at a trade NPC.
func (g *growth) trade(w *instance, p *player, f *fighter, npcID string) {
	if !f.alive {
		g.deny(p, "dead", "", "")
		return
	}
	progress := g.ensureProgress(p)
	for index, owned := range progress.bag {
		if g.isEquipped(progress, owned.ID) || owned.Locked {
			continue
		}
		item, ok := g.profile.Items[owned.Item]
		if !ok || itemKindOf(item) != kindEquipment || item.TradePeer == "" {
			continue
		}
		peer, ok := g.profile.Items[item.TradePeer]
		if !ok || peer.ID == item.ID {
			continue
		}
		affixes, perfect := g.rollItemAffixes(peer)
		progress.bag[index].Item = peer.ID
		progress.bag[index].Affixes = affixes
		progress.bag[index].Perfect = perfect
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

func (g *growth) discard(w *instance, p *player, f *fighter, itemID string, count int, hasCount bool) {
	if !f.alive {
		g.deny(p, "dead", "", "")
		return
	}
	progress := g.ensureProgress(p)
	index := g.bagIndex(progress, itemID)
	if index < 0 {
		g.deny(p, "not_owned", "", "")
		return
	}
	owned := progress.bag[index]
	item, ok := g.profile.Items[owned.Item]
	if !ok {
		g.deny(p, "not_owned", "", "")
		return
	}
	if item.Starter {
		g.deny(p, "protected", itemID, "")
		return
	}
	if g.isEquipped(progress, itemID) {
		g.deny(p, "equipped", itemID, "")
		return
	}
	if owned.Locked {
		g.deny(p, "locked", itemID, "")
		return
	}
	total := ownedCountOf(owned)
	remove := total
	if hasCount {
		if count < 1 || count > total {
			g.deny(p, "invalid_count", itemID, "")
			return
		}
		remove = count
	}
	if remove >= total {
		progress.bag = append(progress.bag[:index], progress.bag[index+1:]...)
	} else {
		progress.bag[index].Count = total - remove
	}
	f.version++
	g.combat.emitEvent(combatEvent{
		Kind: eventDiscard, Source: p.ID, Item: owned.Item, Drop: itemID, Count: remove, X: p.X, Z: p.Z,
	})
}

// grantSupplyKit issues the content-defined one-time starter kit from a supply
// NPC. It returns the granted item definition IDs; false means unavailable or
// already granted or not enough bag space.
func (g *growth) grantSupplyKit(p *player, f *fighter) ([]string, bool) {
	if g == nil || p == nil || len(g.profile.Player.SupplyKit) == 0 {
		return nil, false
	}
	progress := g.ensureProgress(p)
	if progress.supplyKitGranted {
		return nil, false
	}
	// Dry-run the entire kit on a bag copy so a partial grant can never happen.
	sim := &progressState{
		bag: copyOwnedItems(progress.bag), currencies: copyCurrencies(progress.currencies),
		bagCapacity: progress.bagCapacity, bagNext: progress.bagNext,
	}
	for _, itemID := range g.profile.Player.SupplyKit {
		item, ok := g.profile.Items[itemID]
		if !ok {
			continue
		}
		if itemKindOf(item) == kindEquipment {
			if !g.canFit(sim, itemID, 1) {
				return nil, false
			}
			sim.bag = append(sim.bag, ownedItem{ID: fmt.Sprintf("sim.%d", len(sim.bag)), Item: itemID})
		} else if !g.addToBag(sim, itemID, "", 1, false) {
			return nil, false
		}
	}
	granted := make([]string, 0, len(g.profile.Player.SupplyKit))
	for index, itemID := range g.profile.Player.SupplyKit {
		item, ok := g.profile.Items[itemID]
		if !ok {
			continue
		}
		if itemKindOf(item) != kindEquipment {
			if !g.addToBag(progress, itemID, "", 1, true) {
				return nil, false
			}
		} else {
			instance := fmt.Sprintf("kit.%d", index+1)
			if g.bagIndex(progress, instance) >= 0 {
				instance = fmt.Sprintf("kit.%d.%d", index+1, len(progress.bag)+1)
			}
			for g.bagIndex(progress, instance) >= 0 {
				instance = g.nextBagID(progress)
			}
			affixes, perfect := g.rollItemAffixes(item)
			progress.bag = append(progress.bag, ownedItem{
				ID: instance, Item: itemID, Affixes: affixes, Perfect: perfect, New: true,
			})
		}
		granted = append(granted, itemID)
	}
	progress.supplyKitGranted = true
	if f != nil {
		f.version++
	}
	return granted, true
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

// step expires ground drops, ticks drop ownership and starts at most one
// pickup checkpoint at a time.
func (g *growth) step(w *instance) {
	changed := false
	live := g.drops[:0]
	for _, drop := range g.drops {
		drop.LifetimeTicks--
		if drop.LifetimeTicks <= 0 {
			delete(g.dropByID, drop.ID)
			changed = true
			continue
		}
		if drop.Owner != "" && drop.OwnerTicks > 0 {
			drop.OwnerTicks--
			if drop.OwnerTicks == 0 {
				drop.Owner = ""
				changed = true
			}
		}
		live = append(live, drop)
	}
	g.drops = live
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
	item, ok := g.profile.Items[drop.Item]
	if !ok {
		g.deny(p, "drop_gone", request.DropID, request.RequestID)
		return false
	}
	bagBefore := copyOwnedItems(progress.bag)
	currenciesBefore := copyCurrencies(progress.currencies)
	bagNextBefore := progress.bagNext
	var autoReceipt autoSalvageReceipt
	if !g.canFit(progress, drop.Item, 1) {
		reserve := max(1, g.bagSlotsNeeded(progress.bag, item, 1))
		var freed bool
		autoReceipt, freed = g.autoSalvageForSpace(progress, reserve)
		if !freed || !g.canFit(progress, drop.Item, 1) {
			progress.bag = bagBefore
			progress.currencies = currenciesBefore
			progress.bagNext = bagNextBefore
			g.deny(p, "bag_full", request.DropID, request.RequestID)
			return false
		}
	}
	original := drop.dropState
	index := g.removeDrop(drop)
	instance := ownedItem{ID: original.ID, Item: original.Item, New: true}
	if itemKindOf(item) == kindEquipment {
		instance.Affixes, instance.Perfect = g.rollItemAffixes(item)
		g.finishHuntItem(&instance)
	}
	if !g.addToBagOwned(progress, instance, 1) {
		// Capacity cannot change between the check above and this insertion, but
		// restore the drop defensively so no item can ever be lost.
		drop := &groundDrop{original}
		g.drops = append(g.drops, nil)
		copy(g.drops[index+1:], g.drops[index:])
		g.drops[index] = drop
		g.dropByID[drop.ID] = drop
		g.dropVersion++
		progress.bag = bagBefore
		progress.currencies = currenciesBefore
		progress.bagNext = bagNextBefore
		g.deny(p, "bag_full", request.DropID, request.RequestID)
		return false
	}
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
		bagBefore: bagBefore, currenciesBefore: currenciesBefore, bagNextBefore: bagNextBefore,
		currenciesCaptured: true,
		autoCount:          autoReceipt.Count, autoGold: autoReceipt.Gold, autoMoon: autoReceipt.Moon,
		autoItems: append([]string(nil), autoReceipt.Items...),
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
	if active.autoCount > 0 {
		g.combat.emitEvent(combatEvent{
			Kind: eventSalvage, Source: active.characterID, Count: active.autoCount,
			Gold: active.autoGold, Moon: active.autoMoon, Items: append([]string(nil), active.autoItems...),
			Request: active.requestID, Auto: true, X: active.original.X, Z: active.original.Z,
		})
	}
}

func (g *growth) rollbackPickup(w *instance, active *activePickup) {
	if active == nil {
		return
	}
	p := w.players[active.token]
	if p != nil && p.progress != nil {
		progress := p.progress
		if active.bagBefore != nil {
			progress.bag = copyOwnedItems(active.bagBefore)
			progress.bagNext = active.bagNextBefore
		} else {
			for i, owned := range progress.bag {
				if owned.ID == active.dropID {
					progress.bag = append(progress.bag[:i], progress.bag[i+1:]...)
					break
				}
			}
		}
		if active.currenciesCaptured {
			progress.currencies = copyCurrencies(active.currenciesBefore)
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

func copyOwnedItems(items []ownedItem) []ownedItem {
	out := make([]ownedItem, 0, len(items))
	for _, owned := range items {
		out = append(out, ownedItem{
			ID: owned.ID, Item: owned.Item, Count: owned.Count,
			Affixes: append([]ownedAffix(nil), owned.Affixes...), Perfect: owned.Perfect,
			Locked: owned.Locked, New: owned.New, Enhance: owned.Enhance,
		})
	}
	return out
}

func copyEquipment(equipment map[string]string) map[string]string {
	if len(equipment) == 0 {
		return nil
	}
	out := make(map[string]string, len(equipment))
	for key, instance := range equipment {
		out[key] = instance
	}
	return out
}

func (g *growth) exportProgress(p *player) *playerProgressState {
	progress := g.ensureProgress(p)
	state := &playerProgressState{
		Level: progress.level, XP: progress.xp,
		Bag:                       copyOwnedItems(progress.bag),
		Equipped:                  progress.equipped,
		Equipment:                 copyEquipment(progress.equipment),
		FirstDropGranted:          progress.firstDropGranted,
		SupplyKitGranted:          progress.supplyKitGranted,
		StarterConsumablesGranted: progress.starterConsumablesGranted,
		Pickups:                   append([]pickupRecord(nil), progress.pickups...),
		Currencies:                copyCurrencies(progress.currencies),
		BagCapacity:               g.capacity(progress),
		BagNext:                   progress.bagNext,
		Ops:                       copyInventoryOps(progress.ops),
		HuntTarget:                progress.huntTarget,
		AutoSalvage:               copyAutoSalvage(progress.autoSalvage),
	}
	g.exportCharacterState(progress, state)
	exportTravelState(progress, state)
	state.ConsumableBar = g.consumableBarFor(progress)
	return state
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
	if saved.HuntTarget != "" {
		if _, ok := g.profile.Exchanges[saved.HuntTarget]; !ok {
			return fmt.Errorf("saved hunt target %s is unknown", saved.HuntTarget)
		}
	}
	if !g.validateAutoSalvage(saved.AutoSalvage) {
		return fmt.Errorf("saved auto salvage rules are invalid")
	}
	autoSalvage := g.normalizeAutoSalvage(saved.AutoSalvage)
	baseCapacity := g.baseCapacity()
	maxCapacity := g.maxCapacity()
	capacity := baseCapacity
	if saved.BagCapacity != 0 {
		if saved.BagCapacity < baseCapacity || saved.BagCapacity > maxCapacity {
			return fmt.Errorf("saved bag capacity %d is out of range", saved.BagCapacity)
		}
		if g.profile.BagExpand != nil && g.profile.BagExpand.Step > 0 &&
			(saved.BagCapacity-baseCapacity)%g.profile.BagExpand.Step != 0 {
			return fmt.Errorf("saved bag capacity %d is misaligned", saved.BagCapacity)
		}
		capacity = saved.BagCapacity
	}
	if len(saved.Bag) < 1 || len(saved.Bag) > capacity {
		return fmt.Errorf("saved bag size %d is out of range", len(saved.Bag))
	}
	itemsByInstance := make(map[string]itemRules, len(saved.Bag))
	starter := false
	bagNext := uint64(0)
	normalizedBag := make([]ownedItem, 0, len(saved.Bag))
	for _, owned := range saved.Bag {
		if !validActionID(owned.ID) || itemsByInstance[owned.ID].ID != "" {
			return fmt.Errorf("saved bag has an invalid or duplicate item instance")
		}
		item, ok := g.profile.Items[owned.Item]
		if !ok {
			return fmt.Errorf("saved bag references unknown item %s", owned.Item)
		}
		kind := itemKindOf(item)
		switch kind {
		case kindEquipment:
			if owned.Count > 1 {
				return fmt.Errorf("saved equipment %s has an invalid count", owned.ID)
			}
			if err := g.validateOwnedAffixes(item, owned.Affixes, owned.Perfect); err != nil {
				return err
			}
			if owned.Enhance < 0 || (owned.Enhance > 0 && (owned.Enhance > g.enhanceCap(item) ||
				(item.AttackBonus <= 0 && item.DefenseBonus <= 0 && item.MaxHPBonus <= 0))) {
				return fmt.Errorf("saved item %s has an invalid enhance level", owned.ID)
			}
			if item.Starter {
				starter = true
			}
			owned.Count = 0
		case kindConsumable, kindMaterial, kindSpecial:
			count := owned.Count
			if count == 0 {
				count = 1
			}
			if count < 1 || count > itemStackMaxOf(item) {
				return fmt.Errorf("saved stack %s has an invalid count", owned.ID)
			}
			if len(owned.Affixes) != 0 || owned.Perfect || owned.Enhance != 0 {
				return fmt.Errorf("saved stack %s carries equipment fields", owned.ID)
			}
			owned.Count = count
		default:
			return fmt.Errorf("saved item %s has an invalid kind", owned.ID)
		}
		if strings.HasPrefix(owned.ID, "bag.") {
			var sequence uint64
			if _, err := fmt.Sscanf(owned.ID, "bag.%d", &sequence); err == nil && sequence > bagNext {
				bagNext = sequence
			}
		}
		itemsByInstance[owned.ID] = item
		normalizedBag = append(normalizedBag, owned)
	}
	if !starter {
		return fmt.Errorf("saved bag is missing the starter item")
	}
	if saved.BagNext > bagNext {
		bagNext = saved.BagNext
	}
	if bagNext > math.MaxUint32 {
		return fmt.Errorf("saved bag sequence is out of range")
	}
	slots := g.slotDefs()
	equipment := make(map[string]string)
	seenInstances := make(map[string]bool)
	if len(saved.Equipment) > 0 {
		for key, instance := range saved.Equipment {
			category, ok := slotCategoryOf(key, slots)
			if !ok || instance == "" {
				return fmt.Errorf("saved equipment has an invalid slot %s", key)
			}
			item, ok := itemsByInstance[instance]
			if !ok {
				return fmt.Errorf("saved equipped item %s is not in the bag", instance)
			}
			if itemKindOf(item) != kindEquipment || item.Slot != category || (g.profile.Exchanges[item.ID].Rank != "" && strings.HasSuffix(key, "_2")) {
				return fmt.Errorf("saved item %s does not fit slot %s", item.ID, key)
			}
			if seenInstances[instance] {
				return fmt.Errorf("saved equipment repeats item instance %s", instance)
			}
			seenInstances[instance] = true
			equipment[key] = instance
		}
		weaponInstance := equipment[slotWeapon]
		if saved.Equipped != weaponInstance {
			return fmt.Errorf("saved weapon slot %s differs from equipped %s", weaponInstance, saved.Equipped)
		}
	} else if saved.Equipped != "" {
		item, ok := itemsByInstance[saved.Equipped]
		if !ok {
			return fmt.Errorf("saved equipped item %s is not in the bag", saved.Equipped)
		}
		if itemKindOf(item) != kindEquipment || item.Slot != slotWeapon {
			return fmt.Errorf("saved equipped item %s is not a weapon", item.ID)
		}
		equipment[slotWeapon] = saved.Equipped
	}
	if len(saved.Pickups) > pickupLogLimit {
		return fmt.Errorf("saved pickup log is too long")
	}
	seenRequests := make(map[string]bool, len(saved.Pickups))
	for _, record := range saved.Pickups {
		// Drop IDs are per-map namespaces (drop.1 on each map), so a character
		// that picks up loot on several maps legitimately repeats them here.
		// Request IDs are the globally unique idempotency key.
		if !validActionID(record.RequestID) || !validActionID(record.DropID) || seenRequests[record.RequestID] {
			return fmt.Errorf("saved pickup log is invalid")
		}
		if _, ok := g.profile.Items[record.Item]; !ok {
			return fmt.Errorf("saved pickup log references unknown item %s", record.Item)
		}
		seenRequests[record.RequestID] = true
	}
	knownCurrencies := make(map[string]bool, len(g.profile.Currencies))
	for _, currency := range g.profile.Currencies {
		knownCurrencies[currency.ID] = true
	}
	currencies := make(map[string]int)
	for id, value := range saved.Currencies {
		if !knownCurrencies[id] || value < 0 || value > 1000000000 {
			return fmt.Errorf("saved currency %s is invalid", id)
		}
		currencies[id] = value
	}
	if len(saved.Ops) > inventoryOpLogLimit {
		return fmt.Errorf("saved inventory op log is too long")
	}
	seenOpRequests := make(map[string]bool, len(saved.Ops))
	ops := make([]inventoryOp, 0, len(saved.Ops))
	for _, entry := range saved.Ops {
		if !validActionID(entry.RequestID) || seenOpRequests[entry.RequestID] || !validInventoryOp(entry.Op) ||
			entry.Payload == "" || len(entry.Payload) > 128 || len(entry.Items) > 16 {
			return fmt.Errorf("saved inventory op log is invalid")
		}
		if entry.Item != "" {
			if _, ok := g.profile.Items[entry.Item]; !ok {
				return fmt.Errorf("saved inventory op references unknown item %s", entry.Item)
			}
		}
		for _, itemID := range entry.Items {
			if _, ok := g.profile.Items[itemID]; !ok {
				return fmt.Errorf("saved inventory op references unknown item %s", itemID)
			}
		}
		seenOpRequests[entry.RequestID] = true
		entry.Items = append([]string(nil), entry.Items...)
		ops = append(ops, entry)
	}
	equipped := equipment[slotWeapon]
	restored := &progressState{
		level: saved.Level, xp: saved.XP,
		bag:                       normalizedBag,
		equipped:                  equipped,
		equipment:                 equipment,
		firstDropGranted:          saved.FirstDropGranted,
		supplyKitGranted:          saved.SupplyKitGranted,
		starterConsumablesGranted: saved.StarterConsumablesGranted,
		pickups:                   append([]pickupRecord(nil), saved.Pickups...),
		currencies:                currencies,
		bagCapacity:               capacity,
		bagNext:                   bagNext,
		ops:                       ops,
		huntTarget:                saved.HuntTarget,
		autoSalvage:               autoSalvage,
	}
	if err := g.restoreCharacterState(restored, saved, itemsByInstance); err != nil {
		return err
	}
	if err := restoreTravelState(restored, saved); err != nil {
		return err
	}
	if err := g.restoreConsumableBar(restored, saved); err != nil {
		return err
	}
	p.progress = restored
	g.ensureStarterConsumables(restored)
	return nil
}

func validInventoryOp(op string) bool {
	switch op {
	case eventUse, eventSplit, eventSalvage, eventExpand, eventEnhance, eventExchange:
		return true
	default:
		return false
	}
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
		// Older persisted drops predate lifetime tracking; give them a full
		// lifetime on load instead of discarding them.
		if state.LifetimeTicks < 0 || state.LifetimeTicks > g.profile.Player.DropLifetimeTicks {
			return fmt.Errorf("saved drop %s has invalid lifetime ticks", state.ID)
		}
		if state.LifetimeTicks == 0 {
			state.LifetimeTicks = g.profile.Player.DropLifetimeTicks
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
			if state.OwnerTicks > state.LifetimeTicks {
				return fmt.Errorf("saved drop %s ownership outlives lifetime", state.ID)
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
