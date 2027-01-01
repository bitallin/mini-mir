package main

import (
	"bytes"
	"encoding/json"
	"fmt"
	"math"
	"math/rand"
	"sort"
	"time"
)

const (
	combatStateIdle    = "idle"
	combatStateChase   = "chase"
	combatStateWindup  = "windup"
	combatStateRecover = "recover"
	combatStateReturn  = "return"
	combatStateDead    = "dead"

	eventSwing      = "swing"
	eventHit        = "hit"
	eventMiss       = "miss"
	eventDenied     = "denied"
	eventTelegraph  = "telegraph"
	eventHurt       = "hurt"
	eventDodge      = "dodge"
	eventDeath      = "death"
	eventRespawn    = "respawn"
	eventSkillSwing = "skill_swing"
	eventEnrage     = "enrage"

	// actionBufferWindowTicks is how early (in 20 Hz ticks) a skill cast pressed
	// during the current recovery is remembered. recoveryCancelTicks lets a
	// buffered skill start this many ticks before the recovery would otherwise
	// end; both are measured only after the current swing's impact has resolved.
	actionBufferWindowTicks = 6
	recoveryCancelTicks     = 2
)

type bossRules struct {
	EnrageHPPercent           int     `json:"enrage_hp_percent"`
	EnrageMoveSpeedMultiplier float64 `json:"enrage_move_speed_multiplier"`
	EnrageDamageMultiplier    float64 `json:"enrage_damage_multiplier"`
	CoopRadiusM               float64 `json:"coop_radius_m"`
	NovaEveryAttacks          int     `json:"nova_every_attacks,omitempty"`
	NovaRadiusM               float64 `json:"nova_radius_m,omitempty"`
	NovaDamageMultiplier      float64 `json:"nova_damage_multiplier,omitempty"`
	NovaBonusTicks            int     `json:"nova_bonus_ticks,omitempty"`
}

type playerRules struct {
	MaxHP              int     `json:"max_hp"`
	AttackDamage       int     `json:"attack_damage"`
	AttackRangeM       float64 `json:"attack_range_m"`
	TargetSelectRangeM float64 `json:"target_select_range_m"`
	SwingTicks         int     `json:"swing_ticks"`
	ImpactTicks        int     `json:"impact_ticks"`
	RespawnTicks       int     `json:"respawn_ticks"`
}

type monsterStats struct {
	MaxHP              int     `json:"max_hp"`
	AttackDamage       int     `json:"attack_damage"`
	MoveSpeedMps       float64 `json:"move_speed_mps"`
	AggroRadiusM       float64 `json:"aggro_radius_m"`
	LeashRadiusM       float64 `json:"leash_radius_m"`
	AttackRangeM       float64 `json:"attack_range_m"`
	AttackRadiusM      float64 `json:"attack_radius_m"`
	AttackHalfAngleDeg float64 `json:"attack_half_angle_deg"`
	BodyRadiusM        float64 `json:"body_radius_m"`
	StandoffRadiusM    float64 `json:"standoff_radius_m"`
	Shape              string  `json:"shape,omitempty"`
	Element            string  `json:"element,omitempty"`
}

func (s monsterStats) attackShape() string {
	if s.Shape == "ring" {
		return "ring"
	}
	return "cone"
}

type monsterTimings struct {
	TelegraphTicks int `json:"telegraph_ticks"`
	RecoverTicks   int `json:"recover_ticks"`
	RespawnTicks   int `json:"respawn_ticks"`
}

type monsterRules struct {
	Ecology     ecologyRules   `json:"ecology,omitempty"`
	DisplayName string         `json:"display_name"`
	Stats       monsterStats   `json:"stats"`
	Timings     monsterTimings `json:"timings"`
	Boss        *bossRules     `json:"boss,omitempty"`
	OnHitBuff   string         `json:"on_hit_buff,omitempty"`
	PoiseMax    int            `json:"poise_max,omitempty"`
}

type spawnDef struct {
	ID         string       `json:"id"`
	Monster    string       `json:"monster"`
	Slot       string       `json:"slot"`
	X          float64      `json:"x"`
	Z          float64      `json:"z"`
	RoamPoints [][2]float64 `json:"roam_points_xz,omitempty"`
}

type skillRules struct {
	RangeM        float64 `json:"range_m"`
	HalfAngleDeg  float64 `json:"half_angle_deg"`
	CastTicks     int     `json:"cast_ticks"`
	ImpactTicks   int     `json:"impact_ticks"`
	CooldownTicks int     `json:"cooldown_ticks"`
	DamagePercent int     `json:"damage_percent"`
}

type combatProfile struct {
	RandomSpawn bool `json:"random_spawn,omitempty"`

	ID         string                  `json:"id"`
	Safe       bool                    `json:"safe,omitempty"`
	Navigation *navigation             `json:"navigation"`
	Player     playerRules             `json:"player"`
	Monsters   map[string]monsterRules `json:"monsters"`
	Spawns     []spawnDef              `json:"spawns"`
	Skills     map[string]skillRules   `json:"skills,omitempty"`
}

type combatPlayerState struct {
	ID              string             `json:"id"`
	HP              int                `json:"hp"`
	MaxHP           int                `json:"max_hp"`
	MP              int                `json:"mp,omitempty"`
	MaxMP           int                `json:"max_mp,omitempty"`
	Alive           bool               `json:"alive"`
	Target          string             `json:"target,omitempty"`
	Swing           int                `json:"swing,omitempty"`
	SwingTotal      int                `json:"swing_total,omitempty"`
	SwingImpact     int                `json:"swing_impact,omitempty"`
	AimX            float64            `json:"aim_x,omitempty"`
	AimZ            float64            `json:"aim_z,omitempty"`
	Respawn         int                `json:"respawn,omitempty"`
	Skill           string             `json:"skill,omitempty"`
	SkillCD         int                `json:"skill_cd,omitempty"`
	SkillCDs        map[string]int     `json:"skill_cds,omitempty"`
	Buffs           []buffView         `json:"buffs,omitempty"`
	ArtifactCD      int                `json:"artifact_cd,omitempty"`
	Auto            bool               `json:"auto,omitempty"`
	Quest           *questView         `json:"quest,omitempty"`
	Duel            string             `json:"duel,omitempty"`
	Nav             *navView           `json:"nav,omitempty"`
	TravelCD        int                `json:"travel_cd,omitempty"`
	Moonlight       int                `json:"moonlight,omitempty"`
	MoonlightMax    int                `json:"moonlight_max,omitempty"`
	Poise           int                `json:"poise,omitempty"`
	PoiseMax        int                `json:"poise_max,omitempty"`
	BreakStun       int                `json:"break_stun,omitempty"`
	CritStreak      int                `json:"crit_streak,omitempty"`
	CritStreakMax   int                `json:"crit_streak_max,omitempty"`
	RetortStacks    int                `json:"retort_stacks,omitempty"`
	RetortStacksMax int                `json:"retort_stacks_max,omitempty"`
	TideTicks       int                `json:"tide_ticks,omitempty"`
	TideTicksMax    int                `json:"tide_ticks_max,omitempty"`
	TideHaste       int                `json:"tide_haste,omitempty"`
	VowWard         int                `json:"vow_ward,omitempty"`
	VowWardMax      int                `json:"vow_ward_max,omitempty"`
	Growth          *playerGrowthState `json:"-"`
	Brief           *playerGrowthBrief `json:"-"`
}

type combatPlayerWire struct {
	ID              string          `json:"id"`
	HP              int             `json:"hp"`
	MaxHP           int             `json:"max_hp"`
	MP              int             `json:"mp,omitempty"`
	MaxMP           int             `json:"max_mp,omitempty"`
	Alive           bool            `json:"alive"`
	Target          string          `json:"target,omitempty"`
	Swing           int             `json:"swing,omitempty"`
	SwingTotal      int             `json:"swing_total,omitempty"`
	SwingImpact     int             `json:"swing_impact,omitempty"`
	AimX            float64         `json:"aim_x,omitempty"`
	AimZ            float64         `json:"aim_z,omitempty"`
	Respawn         int             `json:"respawn,omitempty"`
	Skill           string          `json:"skill,omitempty"`
	SkillCD         int             `json:"skill_cd,omitempty"`
	SkillCDs        map[string]int  `json:"skill_cds,omitempty"`
	Buffs           []buffView      `json:"buffs,omitempty"`
	ArtifactCD      int             `json:"artifact_cd,omitempty"`
	Auto            bool            `json:"auto,omitempty"`
	Quest           *questView      `json:"quest,omitempty"`
	Duel            string          `json:"duel,omitempty"`
	Nav             *navView        `json:"nav,omitempty"`
	TravelCD        int             `json:"travel_cd,omitempty"`
	Moonlight       int             `json:"moonlight,omitempty"`
	MoonlightMax    int             `json:"moonlight_max,omitempty"`
	Poise           int             `json:"poise,omitempty"`
	PoiseMax        int             `json:"poise_max,omitempty"`
	BreakStun       int             `json:"break_stun,omitempty"`
	CritStreak      int             `json:"crit_streak,omitempty"`
	CritStreakMax   int             `json:"crit_streak_max,omitempty"`
	RetortStacks    int             `json:"retort_stacks,omitempty"`
	RetortStacksMax int             `json:"retort_stacks_max,omitempty"`
	TideTicks       int             `json:"tide_ticks,omitempty"`
	TideTicksMax    int             `json:"tide_ticks_max,omitempty"`
	TideHaste       int             `json:"tide_haste,omitempty"`
	VowWard         int             `json:"vow_ward,omitempty"`
	VowWardMax      int             `json:"vow_ward_max,omitempty"`
	Growth          json.RawMessage `json:"growth,omitempty"`
}

// MarshalJSON emits the full growth object only for the viewer (stored in
// Growth) and a compact public page (Brief) for everyone else.
func (s combatPlayerState) MarshalJSON() ([]byte, error) {
	wire := combatPlayerWire{
		ID: s.ID, HP: s.HP, MaxHP: s.MaxHP, MP: s.MP, MaxMP: s.MaxMP, Alive: s.Alive, Target: s.Target,
		Swing: s.Swing, SwingTotal: s.SwingTotal, SwingImpact: s.SwingImpact,
		AimX: s.AimX, AimZ: s.AimZ, Respawn: s.Respawn,
		Skill: s.Skill, SkillCD: s.SkillCD, SkillCDs: s.SkillCDs, Buffs: s.Buffs, ArtifactCD: s.ArtifactCD,
		Auto: s.Auto, Quest: s.Quest, Duel: s.Duel, Nav: s.Nav, TravelCD: s.TravelCD,
		Moonlight: s.Moonlight, MoonlightMax: s.MoonlightMax, Poise: s.Poise, PoiseMax: s.PoiseMax,
		BreakStun:  s.BreakStun,
		CritStreak: s.CritStreak, CritStreakMax: s.CritStreakMax,
		RetortStacks: s.RetortStacks, RetortStacksMax: s.RetortStacksMax,
		TideTicks: s.TideTicks, TideTicksMax: s.TideTicksMax, TideHaste: s.TideHaste,
		VowWard: s.VowWard, VowWardMax: s.VowWardMax,
	}
	switch {
	case s.Growth != nil:
		raw, err := json.Marshal(s.Growth)
		if err != nil {
			return nil, err
		}
		wire.Growth = raw
	case s.Brief != nil:
		raw, err := json.Marshal(s.Brief)
		if err != nil {
			return nil, err
		}
		wire.Growth = raw
	}
	return json.Marshal(wire)
}

func (s *combatPlayerState) UnmarshalJSON(data []byte) error {
	var wire combatPlayerWire
	if err := json.Unmarshal(data, &wire); err != nil {
		return err
	}
	s.ID, s.HP, s.MaxHP, s.MP, s.MaxMP, s.Alive = wire.ID, wire.HP, wire.MaxHP, wire.MP, wire.MaxMP, wire.Alive
	s.Target, s.Swing, s.AimX, s.AimZ, s.Respawn = wire.Target, wire.Swing, wire.AimX, wire.AimZ, wire.Respawn
	s.SwingTotal, s.SwingImpact = wire.SwingTotal, wire.SwingImpact
	s.Skill, s.SkillCD, s.SkillCDs, s.Buffs, s.ArtifactCD = wire.Skill, wire.SkillCD, wire.SkillCDs, wire.Buffs, wire.ArtifactCD
	s.Auto, s.Quest, s.Duel = wire.Auto, wire.Quest, wire.Duel
	s.Nav, s.TravelCD = wire.Nav, wire.TravelCD
	s.Moonlight, s.MoonlightMax, s.Poise, s.PoiseMax, s.BreakStun =
		wire.Moonlight, wire.MoonlightMax, wire.Poise, wire.PoiseMax, wire.BreakStun
	s.CritStreak, s.CritStreakMax = wire.CritStreak, wire.CritStreakMax
	s.RetortStacks, s.RetortStacksMax = wire.RetortStacks, wire.RetortStacksMax
	s.TideTicks, s.TideTicksMax, s.TideHaste = wire.TideTicks, wire.TideTicksMax, wire.TideHaste
	s.VowWard, s.VowWardMax = wire.VowWard, wire.VowWardMax
	s.Growth, s.Brief = nil, nil
	raw := bytes.TrimSpace(wire.Growth)
	if len(raw) == 0 || bytes.Equal(raw, []byte("null")) {
		return nil
	}
	if bytes.Contains(raw, []byte(`"bag"`)) {
		var growth playerGrowthState
		if err := json.Unmarshal(raw, &growth); err != nil {
			return err
		}
		s.Growth = &growth
		return nil
	}
	var brief playerGrowthBrief
	if err := json.Unmarshal(raw, &brief); err != nil {
		return err
	}
	s.Brief = &brief
	return nil
}

// playerCombatState is the durable part of a fighter; transient swing and
// input state is never checkpointed.
type playerCombatState struct {
	HP             int            `json:"hp"`
	MP             *int           `json:"mp,omitempty"`
	Alive          bool           `json:"alive"`
	Respawn        int            `json:"respawn,omitempty"`
	Target         string         `json:"target,omitempty"`
	Buffs          map[string]int `json:"buffs,omitempty"`
	SkillCDs       map[string]int `json:"skill_cds,omitempty"`
	ArtifactCD     int            `json:"artifact_cd,omitempty"`
	PKDecay        int            `json:"pk_decay,omitempty"`
	Moonlight      *int           `json:"moonlight,omitempty"`
	MoonlightIdle  int            `json:"moonlight_idle,omitempty"`
	Poise          int            `json:"poise,omitempty"`
	PoiseImmune    int            `json:"poise_immune,omitempty"`
	PoiseDecayIdle int            `json:"poise_decay_idle,omitempty"`
}

// mapCombatState is the durable shared monster state for one map instance.
type mapCombatState struct {
	Monsters []monsterState `json:"monsters"`
}

type monsterState struct {
	Rank         string  `json:"rank,omitempty"`
	Pattern      string  `json:"pattern,omitempty"`
	Offset       float64 `json:"offset,omitempty"`
	ID           string  `json:"id"`
	Template     string  `json:"template"`
	X            float64 `json:"x"`
	Z            float64 `json:"z"`
	HP           int     `json:"hp"`
	MaxHP        int     `json:"max_hp"`
	State        string  `json:"state"`
	Warning      int     `json:"warning,omitempty"`
	WarningTotal int     `json:"warning_total,omitempty"`
	Recover      int     `json:"recover,omitempty"`
	AimX         float64 `json:"aim_x,omitempty"`
	AimZ         float64 `json:"aim_z,omitempty"`
	Target       string  `json:"target,omitempty"`
	Respawn      int     `json:"respawn,omitempty"`
	Shape        string  `json:"shape,omitempty"`
	RadiusM      float64 `json:"radius_m,omitempty"`
	AttackCount  int     `json:"attack_count,omitempty"`
	Poise        int     `json:"poise,omitempty"`
	PoiseMax     int     `json:"poise_max,omitempty"`
	PoiseDecay   int     `json:"poise_decay,omitempty"`
	Broken       int     `json:"broken,omitempty"`
	Enraged      bool    `json:"enraged,omitempty"`
}

type combatEvent struct {
	Seq       uint64   `json:"seq"`
	Tick      uint64   `json:"tick"`
	Kind      string   `json:"kind"`
	Source    string   `json:"source,omitempty"`
	Target    string   `json:"target,omitempty"`
	Amount    int      `json:"amount,omitempty"`
	X         float64  `json:"x"`
	Z         float64  `json:"z"`
	AimX      float64  `json:"aim_x,omitempty"`
	AimZ      float64  `json:"aim_z,omitempty"`
	Item      string   `json:"item,omitempty"`
	Drop      string   `json:"drop,omitempty"`
	Request   string   `json:"request,omitempty"`
	Reason    string   `json:"reason,omitempty"`
	Level     int      `json:"level,omitempty"`
	Skill     string   `json:"skill,omitempty"`
	Quest     string   `json:"quest,omitempty"`
	Slot      string   `json:"slot,omitempty"`
	Items     []string `json:"items,omitempty"`
	Count     int      `json:"count,omitempty"`
	Gold      int      `json:"gold,omitempty"`
	Moon      int      `json:"moon_essence,omitempty"`
	Capacity  int      `json:"capacity,omitempty"`
	Enhance   int      `json:"enhance,omitempty"`
	Crit      bool     `json:"crit,omitempty"`
	Title     string   `json:"title,omitempty"`
	Talent    string   `json:"talent,omitempty"`
	Rank      int      `json:"rank,omitempty"`
	Buff      string   `json:"buff,omitempty"`
	Duration  int      `json:"duration_ticks,omitempty"`
	Points    int      `json:"points,omitempty"`
	Guild     string   `json:"guild,omitempty"`
	Artifact  string   `json:"artifact,omitempty"`
	Mode      string   `json:"mode,omitempty"`
	TargetMap string   `json:"target_map,omitempty"`
	PKValue   int      `json:"pk_value,omitempty"`
	Enabled   bool     `json:"enabled,omitempty"`
	Auto      bool     `json:"auto,omitempty"`
}

type combatSnapshot struct {
	Players  []combatPlayerState `json:"players"`
	Monsters []monsterState      `json:"monsters,omitempty"`
	Drops    []dropView          `json:"drops,omitempty"`
	Events   []combatEvent       `json:"events,omitempty"`
}

type fighter struct {
	hp, maxHP      int
	mp, maxMP      int
	alive          bool
	swing          int
	swingTotal     int
	swingImpact    int
	swingTarget    string
	swingDamage    int
	swingSkill     string
	dashTicks      int
	dashTotal      int
	dashDirX       float64
	dashDirZ       float64
	dashSpeed      float64
	dashFromX      float64
	dashFromZ      float64
	skillCDs       map[string]int
	buffs          map[string]int
	procMisses     map[string]int
	artifactCD     int
	pkDecay        int
	moonlight      int
	moonlightIdle  int
	critStreak     int
	critStreakTick uint64
	retortStacks   int
	vowWard        int
	tideTicks      int
	tideHaste      int
	tideCredit     int
	poise          int
	poiseIdle      int
	poiseImmune    int
	breakStun      int
	selectedTarget string
	respawn        int
	aimX, aimZ     float64
	lastX, lastZ   float64
	attackHeld     bool
	attackPending  bool
	swingHit       bool
	bufferedSkill  string
	denyTicks      int
	actionSeq      uint64
	ackActionSeq   uint64
	eventSeq       uint64
	version        uint64
}

func (f *fighter) cooldown(id string) int {
	if f == nil || f.skillCDs == nil {
		return 0
	}
	return f.skillCDs[id]
}

type combatMonster struct {
	rank         string
	pattern      string
	offset       float64
	id           string
	template     string
	homeX        float64
	homeZ        float64
	x, z         float64
	hp           int
	state        string
	warning      int
	warningTotal int
	recover      int
	respawn      int
	aimX         float64
	aimZ         float64
	target       string
	damageBy     map[string]int
	roamPoints   [][2]float64
	windupShape  string
	windupRadius float64
	windupNova   bool
	attackCount  int
	buffs        map[string]int
	poise        int
	poiseDecay   int
	broken       int
}

type combat struct {
	profile     *combatProfile
	growth      *growth
	character   *characterRules
	nav         *navigation
	rules       playerRules
	monsters    []*combatMonster
	monsterByID map[string]*combatMonster
	skills      map[string]characterSkillRules
	skillOrder  []string
	imbueByBuff map[string]string
	events      []combatEvent
	eventSeq    uint64
	tick        uint64
	mapVersion  uint64
	rng         *rand.Rand

	remoteCache       map[string]remoteSnapshotEntry
	remoteCacheActive bool
}

type remoteSnapshotEntry struct {
	state       combatPlayerState
	fingerprint string
}

// Remote player state (HP/gear/brief etc.) is identical for every viewer in a
// broadcast tick. Computing its delta fingerprint once per player instead of
// once per viewer keeps snapshot ticks flat as AOI grows.
func (c *combat) beginRemoteSnapshotCache() {
	if c.remoteCache == nil {
		c.remoteCache = make(map[string]remoteSnapshotEntry)
	} else {
		clear(c.remoteCache)
	}
	c.remoteCacheActive = true
}

func (c *combat) endRemoteSnapshotCache() {
	c.remoteCacheActive = false
}

func validateCombatProfile(profile *combatProfile) error {
	if profile == nil {
		return nil
	}
	rules := profile.Player
	if rules.MaxHP <= 0 || rules.AttackDamage <= 0 || rules.AttackRangeM <= 0 ||
		rules.TargetSelectRangeM < rules.AttackRangeM ||
		rules.SwingTicks <= 0 || rules.ImpactTicks <= 0 || rules.ImpactTicks >= rules.SwingTicks || rules.RespawnTicks <= 0 {
		return fmt.Errorf("combat profile %s has invalid player rules", profile.ID)
	}
	if err := profile.Navigation.validate(); err != nil {
		return fmt.Errorf("combat profile %s: %w", profile.ID, err)
	}
	if len(profile.Skills) > 8 {
		return fmt.Errorf("combat profile %s has too many skills", profile.ID)
	}
	for skillID, skill := range profile.Skills {
		if !validActionID(skillID) || math.IsNaN(skill.RangeM) || math.IsInf(skill.RangeM, 0) ||
			skill.RangeM < 1.2 || skill.RangeM > 4.0 ||
			math.IsNaN(skill.HalfAngleDeg) || math.IsInf(skill.HalfAngleDeg, 0) ||
			skill.HalfAngleDeg < 30 || skill.HalfAngleDeg > 180 ||
			skill.CastTicks < 6 || skill.CastTicks > 60 ||
			skill.ImpactTicks < 1 || skill.ImpactTicks >= skill.CastTicks ||
			skill.CooldownTicks < 20 || skill.CooldownTicks > 1200 ||
			skill.DamagePercent < 100 || skill.DamagePercent > 300 {
			return fmt.Errorf("combat profile %s skill %s has invalid rules", profile.ID, skillID)
		}
	}
	if profile.Safe {
		if len(profile.Spawns) != 0 || len(profile.Monsters) != 0 {
			return fmt.Errorf("safe combat profile %s cannot declare monsters or spawns", profile.ID)
		}
		return nil
	}
	if len(profile.Spawns) == 0 {
		return fmt.Errorf("combat profile %s has no monster spawns", profile.ID)
	}
	seen := make(map[string]bool, len(profile.Spawns))
	for _, spawn := range profile.Spawns {
		if spawn.ID == "" || seen[spawn.ID] {
			return fmt.Errorf("combat profile %s has an empty or duplicate spawn ID", profile.ID)
		}
		seen[spawn.ID] = true
		rules, ok := profile.Monsters[spawn.Monster]
		if !ok {
			return fmt.Errorf("combat profile %s spawn %s references unknown monster %s", profile.ID, spawn.ID, spawn.Monster)
		}
		shape := rules.Stats.attackShape()
		if shape == "ring" {
			if rules.Stats.AttackHalfAngleDeg < 175 || rules.Stats.AttackHalfAngleDeg > 180 {
				return fmt.Errorf("combat profile %s monster %s ring attacks need half-angle 180", profile.ID, spawn.Monster)
			}
		} else if rules.Stats.AttackHalfAngleDeg <= 0 || rules.Stats.AttackHalfAngleDeg >= 90 {
			return fmt.Errorf("combat profile %s monster %s cone half-angle is out of range", profile.ID, spawn.Monster)
		}
		if rules.Stats.MaxHP <= 0 || rules.Stats.AttackDamage <= 0 || rules.Stats.MoveSpeedMps <= 0 ||
			rules.Stats.AttackRangeM <= 0 || rules.Stats.AttackRadiusM < rules.Stats.AttackRangeM ||
			rules.Stats.StandoffRadiusM < rules.Stats.BodyRadiusM || rules.Stats.StandoffRadiusM > rules.Stats.AttackRangeM ||
			profile.Player.AttackRangeM <= rules.Stats.StandoffRadiusM ||
			rules.Timings.TelegraphTicks <= 0 || rules.Timings.RecoverTicks <= 0 || rules.Timings.RespawnTicks <= 0 {
			return fmt.Errorf("combat profile %s monster %s has invalid rules", profile.ID, spawn.Monster)
		}
		if rules.Boss != nil {
			boss := rules.Boss
			if boss.EnrageHPPercent < 1 || boss.EnrageHPPercent > 99 ||
				boss.EnrageMoveSpeedMultiplier < 1 || boss.EnrageMoveSpeedMultiplier > 2 ||
				boss.EnrageDamageMultiplier < 1 || boss.EnrageDamageMultiplier > 3 ||
				boss.CoopRadiusM < 4 || boss.CoopRadiusM > 24 {
				return fmt.Errorf("combat profile %s monster %s has invalid boss rules", profile.ID, spawn.Monster)
			}
			if boss.NovaEveryAttacks < 0 || boss.NovaEveryAttacks > 10 ||
				boss.NovaBonusTicks < 0 || boss.NovaBonusTicks > 30 ||
				(boss.NovaEveryAttacks > 0 && (boss.NovaRadiusM < rules.Stats.AttackRangeM || boss.NovaRadiusM > 8 ||
					boss.NovaDamageMultiplier < 1 || boss.NovaDamageMultiplier > 2)) {
				return fmt.Errorf("combat profile %s monster %s has invalid boss nova rules", profile.ID, spawn.Monster)
			}
		}
		if len(spawn.RoamPoints) > 0 && rules.Boss == nil {
			return fmt.Errorf("combat profile %s spawn %s roam points require a boss", profile.ID, spawn.ID)
		}
		for index, point := range spawn.RoamPoints {
			if !finitePoint(point[0], point[1]) || !profile.Navigation.canStand(point[0], point[1], nil) ||
				profile.Navigation.inSafeZone(point[0], point[1]) {
				return fmt.Errorf("combat profile %s spawn %s roam point %d is not on free wild ground", profile.ID, spawn.ID, index)
			}
		}
		if !profile.Navigation.canStand(spawn.X, spawn.Z, nil) || profile.Navigation.inSafeZone(spawn.X, spawn.Z) {
			return fmt.Errorf("combat profile %s spawn %s is not on free wild ground", profile.ID, spawn.ID)
		}
	}
	return nil
}

func legacyCharacterSkill(id string, skill skillRules) characterSkillRules {
	return characterSkillRules{
		ID: id, DisplayName: id, Kind: characterKindActive, Effect: characterEffectDamage,
		Element: "physical", LevelReq: 1, MaxLevel: 1,
		RangeM: skill.RangeM, HalfAngleDeg: skill.HalfAngleDeg,
		CastTicks: skill.CastTicks, ImpactTicks: skill.ImpactTicks,
		CooldownTicks: skill.CooldownTicks, DamagePercent: skill.DamagePercent,
	}
}

func newCombat(profile *combatProfile) *combat {
	c := &combat{
		profile: profile, nav: profile.Navigation, rules: profile.Player,
		monsterByID: make(map[string]*combatMonster, len(profile.Spawns)),
		skills:      make(map[string]characterSkillRules, len(profile.Skills)),
		imbueByBuff: make(map[string]string),
		rng:         rand.New(rand.NewSource(randomSeed())),
	}
	for skillID, skill := range profile.Skills {
		c.skills[skillID] = legacyCharacterSkill(skillID, skill)
		c.skillOrder = append(c.skillOrder, skillID)
	}
	sort.Strings(c.skillOrder)
	for _, spawn := range profile.Spawns {
		rules := profile.Monsters[spawn.Monster]
		homeX, homeZ := spawn.X, spawn.Z
		if len(spawn.RoamPoints) > 0 {
			homeX, homeZ = spawn.RoamPoints[0][0], spawn.RoamPoints[0][1]
			if len(spawn.RoamPoints) > 1 && c.rng != nil {
				pick := spawn.RoamPoints[c.rng.Intn(len(spawn.RoamPoints))]
				homeX, homeZ = pick[0], pick[1]
			}
		}
		m := &combatMonster{
			id: spawn.ID, template: spawn.Monster, homeX: homeX, homeZ: homeZ,
			x: homeX, z: homeZ, hp: rules.Stats.MaxHP, state: combatStateIdle,
			roamPoints: append([][2]float64(nil), spawn.RoamPoints...),
		}
		c.rollRank(m, rules)
		c.monsters = append(c.monsters, m)
		c.monsterByID[m.id] = m
	}
	return c
}

// useCharacter installs the authoritative character catalog. Legacy tests that
// build layouts without character content keep using converted profile skills.
func (c *combat) useCharacter(rules *characterRules) {
	if c == nil || rules == nil {
		return
	}
	c.character = rules
	c.skills = make(map[string]characterSkillRules, len(rules.Skills))
	c.imbueByBuff = make(map[string]string)
	for id, skill := range rules.Skills {
		c.skills[id] = skill
		if skill.Effect == characterEffectImbue && skill.SelfBuff != "" {
			c.imbueByBuff[skill.SelfBuff] = id
		}
	}
	for id, skill := range c.profile.Skills {
		if _, exists := c.skills[id]; !exists {
			c.skills[id] = legacyCharacterSkill(id, skill)
		}
	}
	c.skillOrder = c.skillOrder[:0]
	ids := make([]string, 0, len(c.skills))
	for id, skill := range c.skills {
		if skill.Kind == characterKindActive {
			ids = append(ids, id)
		}
	}
	sort.Strings(ids)
	c.skillOrder = append(c.skillOrder, ids...)
	if c.growth != nil {
		c.growth.character = rules
	}
}

func (c *combat) ensureFighter(p *player) *fighter {
	maxHP, maxMP := c.rules.MaxHP, 0
	if c.growth != nil {
		c.growth.ensureProgress(p)
		stats := c.growth.calculateStats(p)
		maxHP, maxMP = stats.MaxHP, stats.MaxMP
	}
	if p.fighter == nil {
		p.fighter = &fighter{
			hp: maxHP, maxHP: maxHP, mp: maxMP, maxMP: maxMP, alive: true,
			skillCDs: make(map[string]int), buffs: make(map[string]int),
			lastX: 1, eventSeq: c.eventSeq,
		}
	} else {
		if p.fighter.maxHP != maxHP {
			p.fighter.maxHP = maxHP
			if p.fighter.hp > maxHP {
				p.fighter.hp = maxHP
			}
		}
		if p.fighter.maxMP != maxMP {
			p.fighter.maxMP = maxMP
			if p.fighter.mp > maxMP {
				p.fighter.mp = maxMP
			}
		}
		if p.fighter.skillCDs == nil {
			p.fighter.skillCDs = make(map[string]int)
		}
		if p.fighter.buffs == nil {
			p.fighter.buffs = make(map[string]int)
		}
	}
	return p.fighter
}

// resetFighterForConnection clears per-connection command state and makes the
// welcome baseline the event cursor so old feedback is never replayed.
func (c *combat) resetFighterForConnection(p *player) {
	f := c.ensureFighter(p)
	f.attackHeld = false
	f.attackPending = false
	f.swingHit = false
	f.bufferedSkill = ""
	f.dashTicks = 0
	f.denyTicks = 0
	f.actionSeq = 0
	f.ackActionSeq = 0
	f.eventSeq = c.eventSeq
	p.pickupRequest = nil
}

func (c *combat) emit(kind, source, target string, amount int, x, z, aimX, aimZ float64) {
	c.emitEvent(combatEvent{
		Kind: kind, Source: source, Target: target, Amount: amount, X: x, Z: z, AimX: aimX, AimZ: aimZ,
	})
}

func (c *combat) emitEvent(event combatEvent) {
	c.eventSeq++
	event.Seq = c.eventSeq
	event.Tick = c.tick
	c.events = append(c.events, event)
	if len(c.events) > 128 {
		copy(c.events, c.events[len(c.events)-64:])
		c.events = c.events[:64]
	}
}

func (c *combat) sortedPlayers(w *instance) []*player {
	players := make([]*player, 0, len(w.players))
	for _, p := range w.players {
		players = append(players, p)
	}
	sort.Slice(players, func(i, j int) bool { return players[i].ID < players[j].ID })
	return players
}

func active(players []*player) []*player {
	out := make([]*player, 0, len(players))
	for _, p := range players {
		if p.connection != nil && p.connection.ctx.Err() == nil && p.fighter != nil && p.fighter.alive {
			out = append(out, p)
		}
	}
	return out
}

type actionInput struct {
	Seq               uint64
	Action            string
	Held              bool
	Target            string
	ItemID            string
	DropID            string
	RequestID         string
	SkillID           string
	NPCID             string
	PortalID          string
	TitleID           string
	TalentID          string
	GuildID           string
	ArtifactID        string
	Enabled           bool
	Slot              string
	Count             int
	HasCount          bool
	Locked            bool
	HasLocked         bool
	IncludePerfect    bool
	HasIncludePerfect bool
	Items             []string
	Rarities          []string
	Slots             []string
	Mode              string
	TargetMap         string
	NavX, NavZ        float64
}

func (c *combat) applyAction(w *instance, token string, source *peer, input actionInput) {
	p := w.players[token]
	if p == nil || p.connection != source || source.ctx.Err() != nil || input.Seq == 0 {
		return
	}
	f := c.ensureFighter(p)
	if input.Seq <= f.actionSeq {
		return
	}
	f.actionSeq = input.Seq
	f.ackActionSeq = input.Seq
	if p.nav != nil && input.Action != "navigate" && input.Action != "nav_cancel" &&
		input.Action != "target" && navTakeoverAction(input.Action) {
		w.stopNav(p, "manual")
	}
	switch input.Action {
	case "hunt_target":
		if !f.alive {
			c.emitDenied(p, "dead")
			return
		}
		if w.growth == nil || !w.growth.selectHuntTarget(p, f, input.Target) {
			c.emitDenied(p, "invalid_hunt_target")
			return
		}
		reason := "selected"
		if input.Target == "" {
			reason = "auto"
		}
		c.emitEvent(combatEvent{
			Kind: eventHuntTarget, Source: p.ID, Target: input.Target, Reason: reason, X: p.X, Z: p.Z,
		})
	case "target":
		if !f.alive {
			c.setSelectedTarget(f, "")
			return
		}
		c.selectPlayerTarget(p, f, input.Target)
	case "attack":
		if !f.alive {
			f.attackHeld = false
			f.attackPending = false
			return
		}
		if input.Held {
			f.attackHeld = true
			f.attackPending = true
		} else {
			f.attackHeld = false
		}
	case "skill":
		if !f.alive {
			c.emitDenied(p, "dead")
			return
		}
		c.startPlayerSkill(w, p, f, input.SkillID)
	case "moonlight":
		if !f.alive {
			c.emitDenied(p, "dead")
			return
		}
		c.startMoonlightBurst(w, p, f)
	case "interact":
		if !f.alive {
			c.emitDenied(p, "dead")
			return
		}
		if w.quests != nil {
			w.quests.interact(w, p, input.NPCID)
		} else {
			c.emitDenied(p, "unknown_npc")
		}
	case "portal":
		if !f.alive {
			c.emitDenied(p, "dead")
			return
		}
		w.applyPortal(token, p, f, input.PortalID)
	case "duel":
		if !f.alive {
			c.emitDenied(p, "dead")
			return
		}
		if w.duels != nil {
			w.duels.handleAction(w, token, p, input.Target)
		}
	case "auto":
		w.setAutoEnabled(p, input.Enabled)
	case "navigate":
		if !f.alive {
			c.emitDenied(p, "dead")
			return
		}
		w.applyNavigate(p, f, input.TargetMap, input.NavX, input.NavZ)
	case "nav_cancel":
		if p.nav != nil {
			w.stopNav(p, "cancelled")
		}
	case "travel":
		if !f.alive {
			c.emitDenied(p, "dead")
			return
		}
		w.applyTravel(p, f, input.Mode, input.TargetMap)
	case "pickup":
		if w.growth != nil {
			w.growth.queuePickup(w, p, f, input.RequestID, input.DropID)
		}
	case "equip":
		if w.growth != nil {
			w.growth.equip(w, p, f, input.ItemID, input.Slot)
		}
	case "unequip":
		if w.growth != nil {
			w.growth.unequip(w, p, f, input.ItemID, input.Slot)
		}
	case "discard":
		if w.growth != nil {
			w.growth.discard(w, p, f, input.ItemID, input.Count, input.HasCount)
		}
	case "lock":
		if w.growth != nil {
			w.growth.lockItem(w, p, f, input.ItemID, input.Locked)
		}
	case "seen":
		if w.growth != nil {
			w.growth.markSeen(w, p, f, input.ItemID)
		}
	case "use":
		if w.growth != nil {
			w.growth.useItem(w, p, f, input.ItemID, input.RequestID)
		}
	case "split":
		if w.growth != nil {
			w.growth.splitStack(w, p, f, input.ItemID, input.Count, input.RequestID)
		}
	case "sort":
		if w.growth != nil {
			w.growth.sortBag(w, p, f)
		}
	case "salvage":
		if w.growth != nil {
			w.growth.salvageItems(w, p, f, input.Items, input.IncludePerfect, input.RequestID)
		}
	case "auto_salvage":
		if w.growth != nil {
			w.growth.setAutoSalvage(p, f, input.Enabled, input.Rarities, input.Slots)
		}
	case "expand":
		if w.growth != nil {
			w.growth.expandBag(w, p, f, input.RequestID)
		}
	case eventExchange:
		if w.growth != nil {
			if w.pendingPickup != nil && w.pendingPickup.token == token {
				w.growth.deny(p, "busy", input.ItemID, input.RequestID)
				return
			}
			w.growth.exchange(p, f, input.ItemID, input.RequestID)
		}
	case "enhance":
		if w.growth != nil {
			w.growth.enhanceItem(w, p, f, input.ItemID, input.RequestID)
		}
	case "learn_skill":
		w.learnSkill(p, f, input.SkillID)
	case "upgrade_skill":
		w.upgradeSkill(p, f, input.SkillID)
	case "assign_skill":
		w.assignSkill(p, f, input.Slot, input.SkillID)
	case "assign_consumable":
		w.assignConsumable(p, f, input.Slot, input.ItemID)
	case "select_title":
		w.selectTitle(p, f, input.TitleID)
	case "learn_talent":
		w.learnTalent(p, f, input.TalentID)
	case "reset_talent":
		w.resetTalents(p, f)
	case "fashion":
		w.applyFashion(p, f, input.Slot, input.ItemID)
	case "fashion_show":
		w.setFashionShow(p, f, input.Enabled)
	case "guild":
		w.changeGuild(p, f, input.GuildID)
	case "pk":
		w.setPKMode(p, f, input.Enabled)
	case "artifact":
		w.setArtifact(p, f, input.ArtifactID)
	default:
		f.attackHeld = false
	}
}

// noteCombat records the last time a player dealt or took damage so fast
// travel can enforce its out-of-combat lock.
func (c *combat) noteCombat(p *player) {
	if p != nil {
		p.lastCombatAt = time.Now()
	}
}

func (c *combat) setSelectedTarget(f *fighter, targetID string) {
	if f.selectedTarget != targetID {
		f.selectedTarget = targetID
		f.version++
	}
}

func (c *combat) selectPlayerTarget(p *player, f *fighter, targetID string) {
	if targetID == "" {
		c.setSelectedTarget(f, "")
		return
	}
	m := c.monsterByID[targetID]
	if m == nil || m.hp <= 0 || m.state == combatStateDead ||
		math.Hypot(p.X-m.x, p.Z-m.z) > c.rules.TargetSelectRangeM+1e-9 {
		c.setSelectedTarget(f, "")
		return
	}
	c.setSelectedTarget(f, targetID)
}

func (c *combat) validateSelectedTarget(p *player, f *fighter) {
	if f.selectedTarget == "" {
		return
	}
	m := c.monsterByID[f.selectedTarget]
	if m == nil || m.hp <= 0 || m.state == combatStateDead ||
		math.Hypot(p.X-m.x, p.Z-m.z) > c.rules.TargetSelectRangeM+1e-9 {
		c.setSelectedTarget(f, "")
	}
}

// movePlayer advances a player with axis sliding. Monsters never block player
// movement so dense packs stay passable; other living, connected players keep
// a body-to-body gap of twice the character radius.
func (c *combat) movePlayer(w *instance, p *player, distance float64) {
	f := p.fighter
	if f != nil && (!f.alive || c.isStunned(f)) {
		return
	}
	extra := make([]circle, 0, 4)
	if w != nil && c.nav != nil {
		body := c.nav.CharacterRadiusM * 2
		for _, other := range w.players {
			if other == nil || other == p || other.connection == nil || other.connection.ctx.Err() != nil || other.transferring != nil {
				continue
			}
			if other.fighter != nil && !other.fighter.alive {
				continue
			}
			// A mover already overlapping another body (e.g. shared spawn)
			// ignores that circle so it can walk free instead of locking up.
			if math.Hypot(p.X-other.X, p.Z-other.Z) < body-1e-9 {
				continue
			}
			extra = append(extra, circle{x: other.X, z: other.Z, r: body})
		}
	}
	p.X, p.Z = c.nav.resolveStep(p.X, p.Z, p.dx*distance, p.dz*distance, extra)
	if p.dx != 0 || p.dz != 0 {
		f := c.ensureFighter(p)
		f.lastX, f.lastZ = p.dx, p.dz
	}
}

func (c *combat) step(w *instance) {
	c.tick = w.tick
	players := c.sortedPlayers(w)
	before := c.monsterFingerprint()
	c.stepPlayers(w, players)
	c.stepMonsters(w, active(players))
	if c.monsterFingerprint() != before {
		c.mapVersion++
	}
}

func (c *combat) monsterFingerprint() uint64 {
	hash := uint64(1469598103934665603)
	add := func(value uint64) {
		hash ^= value
		hash *= 1099511628211
	}
	for _, m := range c.monsters {
		add(uint64(math.Float64bits(m.x)))
		add(uint64(math.Float64bits(m.z)))
		add(uint64(m.hp))
		add(uint64(m.warning))
		add(uint64(m.recover))
		add(uint64(m.respawn))
		add(uint64(math.Float64bits(m.aimX)))
		add(uint64(math.Float64bits(m.aimZ)))
		for index := 0; index < len(m.state); index++ {
			add(uint64(m.state[index]))
		}
		for index := 0; index < len(m.target); index++ {
			add(uint64(m.target[index]))
		}
		add(0xff)
	}
	return hash
}

func (c *combat) emitDenied(p *player, reason string) {
	if p == nil {
		return
	}
	c.emitEvent(combatEvent{
		Kind: eventDenied, Source: p.ID, Reason: reason, X: p.X, Z: p.Z,
	})
}

func (c *combat) stepPlayers(w *instance, players []*player) {
	for _, p := range players {
		f := c.ensureFighter(p)
		if f.denyTicks > 0 {
			f.denyTicks--
		}
		extra := 0
		if f.tideTicks > 0 {
			f.tideTicks--
			f.tideCredit += f.tideHaste
			extra = f.tideCredit / 100
			f.tideCredit %= 100
			if f.tideTicks == 0 {
				f.tideHaste, f.tideCredit = 0, 0
			}
		}
		for id, cd := range f.skillCDs {
			cd -= 1 + extra
			if cd <= 0 {
				delete(f.skillCDs, id)
			} else {
				f.skillCDs[id] = cd
			}
		}
		if f.artifactCD > 0 {
			f.artifactCD--
			if f.artifactCD == 0 && c.characterActive() && w.growth != nil {
				progress := w.growth.ensureProgress(p)
				if progress.artifact != "" {
					c.emitEvent(combatEvent{
						Kind: eventArtifact, Source: p.ID, Artifact: progress.artifact, Reason: "ready", X: p.X, Z: p.Z,
					})
				}
			}
		}
		if f.alive {
			c.tickBuffs(w, p, f)
			if c.characterActive() {
				c.tickPlayerBreakAndMoonlight(w, p, f)
			}
			if c.characterActive() && w.growth != nil {
				progress := w.growth.ensureProgress(p)
				if progress.pkValue > 0 {
					f.pkDecay++
					if f.pkDecay >= c.character.Rules.PKDecayTicks {
						f.pkDecay = 0
						progress.pkValue = max(0, progress.pkValue-1)
						f.version++
						c.emitEvent(combatEvent{
							Kind: eventPK, Source: p.ID, Reason: "decay", PKValue: progress.pkValue, X: p.X, Z: p.Z,
						})
					}
				} else if f.pkDecay != 0 {
					f.pkDecay = 0
				}
				if w.tick%20 == 0 && f.mp < f.maxMP {
					if regen := w.growth.calculateStats(p).value("mana_regen"); regen > 0 {
						f.mp = min(f.maxMP, f.mp+regen)
						f.version++
					}
				}
			}
		}
		if !f.alive {
			f.swing, f.swingTotal, f.swingImpact = 0, 0, 0
			f.swingTarget = ""
			f.swingSkill = ""
			f.swingHit = false
			f.bufferedSkill = ""
			f.attackHeld = false
			f.attackPending = false
			if f.respawn > 0 {
				f.respawn--
				f.version++
				if f.respawn == 0 {
					c.respawnPlayer(p, f)
				}
			}
			continue
		}
		if c.isStunned(f) {
			f.swing, f.swingTotal, f.swingImpact = 0, 0, 0
			f.swingTarget = ""
			f.swingSkill = ""
			f.swingHit = false
			f.bufferedSkill = ""
			f.dashTicks = 0
			f.attackHeld = false
			f.attackPending = false
			c.validateSelectedTarget(p, f)
			continue
		}
		if p.connection == nil || p.connection.ctx.Err() != nil {
			f.swing, f.swingTotal, f.swingImpact = 0, 0, 0
			f.swingTarget = ""
			f.swingSkill = ""
			f.swingHit = false
			f.bufferedSkill = ""
			f.dashTicks = 0
			c.validateSelectedTarget(p, f)
			continue
		}
		c.validateSelectedTarget(p, f)
		if f.dashTicks > 0 {
			c.movePlayerAlong(w, p, f.dashDirX, f.dashDirZ, f.dashSpeed)
			f.dashTicks--
		}
		if f.swing > 0 {
			f.swing--
			if f.swingSkill != "" {
				if skill, ok := c.skills[f.swingSkill]; ok && skill.Kind == characterKindActive &&
					!f.swingHit && f.swing == f.swingTotal-f.swingImpact {
					c.resolveSkillSwing(w, p, f, skill)
					f.swingHit = true
				}
				if f.swing == 0 {
					f.swingSkill = ""
					f.swingHit = false
					f.swingTotal, f.swingImpact = 0, 0
				}
			} else {
				if f.swing == f.swingTotal-f.swingImpact {
					c.resolvePlayerSwing(w, p, f)
					f.swingHit = true
				}
				if f.swing == 0 {
					f.swingHit = false
					f.swingTotal, f.swingImpact = 0, 0
				}
			}
		}
		// A skill buffered during the recovery window can cut the last few
		// ticks of recovery once the current swing has already resolved. The
		// authoritative impact, damage and resource cost are unchanged.
		if f.bufferedSkill != "" && f.swing > 0 && f.swingHit && f.swing <= recoveryCancelTicks {
			f.swing, f.swingTotal, f.swingImpact = 0, 0, 0
			f.swingTarget = ""
			f.swingSkill = ""
			f.swingHit = false
		}
		if f.bufferedSkill != "" && f.swing == 0 {
			queued := f.bufferedSkill
			f.bufferedSkill = ""
			c.startPlayerSkill(w, p, f, queued)
		}
		if p.autoHunt {
			if c.characterActive() && f.moonlight >= 80 && !c.nav.inSafeZone(p.X, p.Z) {
				c.startMoonlightBurst(w, p, f)
			}
			if f.swing != 0 {
				continue
			}
			if p.autoWantSkill != "" && f.cooldown(p.autoWantSkill) == 0 {
				c.startPlayerSkill(w, p, f, p.autoWantSkill)
			} else if p.autoWantAttack {
				c.startPlayerSwing(w, p, f)
			}
			continue
		}
		if f.attackPending || (f.attackHeld && f.swing == 0) {
			f.attackPending = false
			if f.swing == 0 {
				c.startPlayerSwing(w, p, f)
			}
		}
	}
}

// resolveAttackAim picks the facing/target for an attack swing: duel opponent,
// selected monster, nearest living monster within targetRange, then a legal
// free-PK player; otherwise it keeps the last movement direction.
func (c *combat) resolveAttackAim(w *instance, p *player, f *fighter, targetRange float64) (float64, float64, string) {
	var duelTarget *player
	if w.duels != nil {
		if opponentID := w.duels.opponent(p.ID); opponentID != "" {
			if candidate := w.playerByID(opponentID); candidate != nil && candidate.fighter != nil && candidate.fighter.alive {
				duelTarget = candidate
			}
		}
	}
	target := c.monsterByID[f.selectedTarget]
	if duelTarget == nil && target != nil && (target.hp <= 0 || target.state == combatStateDead) {
		c.setSelectedTarget(f, "")
		target = nil
	}
	if duelTarget == nil && target == nil {
		best := math.Inf(1)
		for _, m := range c.monsters {
			if m.hp <= 0 {
				continue
			}
			d := math.Hypot(p.X-m.x, p.Z-m.z)
			if d <= targetRange+1e-9 && (d < best-1e-9 || (math.Abs(d-best) <= 1e-9 && (target == nil || m.id < target.id))) {
				target, best = m, d
			}
		}
	}
	var freeTarget *player
	if duelTarget == nil && target == nil && c.characterActive() && w.growth != nil {
		progress := w.growth.ensureProgress(p)
		if progress.pkMode == pkModeFree && !c.nav.inSafeZone(p.X, p.Z) {
			best := targetRange + 1e-9
			for _, candidate := range c.sortedPlayers(w) {
				if candidate == p || candidate.fighter == nil || !candidate.fighter.alive ||
					c.nav.inSafeZone(candidate.X, candidate.Z) {
					continue
				}
				other := w.growth.ensureProgress(candidate)
				if other.pkMode != pkModeFree {
					continue
				}
				d := math.Hypot(p.X-candidate.X, p.Z-candidate.Z)
				if d <= best-1e-9 || (math.Abs(d-best) <= 1e-9 && (freeTarget == nil || candidate.ID < freeTarget.ID)) {
					freeTarget, best = candidate, d
				}
			}
		}
	}
	aimX, aimZ := f.lastX, f.lastZ
	if math.Hypot(aimX, aimZ) < 1e-6 {
		aimX, aimZ = 1, 0
	}
	targetID := ""
	if duelTarget != nil {
		aimX, aimZ = duelTarget.X-p.X, duelTarget.Z-p.Z
		targetID = duelTarget.ID
	} else if target != nil {
		aimX, aimZ = target.x-p.X, target.z-p.Z
		targetID = target.id
	} else if freeTarget != nil {
		aimX, aimZ = freeTarget.X-p.X, freeTarget.Z-p.Z
		targetID = freeTarget.ID
	}
	length := math.Hypot(aimX, aimZ)
	if length > 1e-6 {
		aimX, aimZ = aimX/length, aimZ/length
	} else {
		aimX, aimZ = 1, 0
	}
	return aimX, aimZ, targetID
}

func (c *combat) startPlayerSwing(w *instance, p *player, f *fighter) {
	if c.isStunned(f) {
		return
	}
	if c.nav.inSafeZone(p.X, p.Z) {
		if f.denyTicks == 0 {
			c.emit(eventDenied, p.ID, "", 0, p.X, p.Z, 0, 0)
			f.denyTicks = 10
		}
		return
	}
	aimX, aimZ, targetID := c.resolveAttackAim(w, p, f, c.rules.AttackRangeM)
	damage := c.rules.AttackDamage
	if c.growth != nil {
		damage = c.growth.attack(p)
	}
	swingTicks := c.effectiveSwingTicks(p, c.rules.SwingTicks)
	impactTicks := c.rules.ImpactTicks
	if impactTicks >= swingTicks {
		impactTicks = swingTicks - 1
	}
	if impactTicks < 1 {
		impactTicks = 1
	}
	f.swing = swingTicks
	f.swingTotal = swingTicks
	f.swingImpact = impactTicks
	f.swingTarget = targetID
	f.swingDamage = damage
	f.swingSkill = ""
	f.swingHit = false
	f.bufferedSkill = ""
	f.aimX, f.aimZ = aimX, aimZ
	c.emit(eventSwing, p.ID, targetID, 0, p.X, p.Z, aimX, aimZ)
}

func (c *combat) denySkill(p *player, f *fighter, reason string) {
	if f.denyTicks == 0 {
		c.emitDenied(p, reason)
		f.denyTicks = 10
	}
}

func (c *combat) startPlayerSkill(w *instance, p *player, f *fighter, skillID string) {
	skill, ok := c.skills[skillID]
	if !ok {
		c.denySkill(p, f, "unknown_skill")
		return
	}
	if skill.Kind != characterKindActive {
		c.denySkill(p, f, "passive_skill")
		return
	}
	if c.isStunned(f) {
		c.denySkill(p, f, "stunned")
		return
	}
	if skill.Effect == characterEffectToggle {
		if !f.alive {
			c.denySkill(p, f, "dead")
			return
		}
		if !c.characterActive() || c.growth == nil {
			c.denySkill(p, f, "unknown_skill")
			return
		}
		progress := c.growth.ensureProgress(p)
		if progress.skills[skillID] < 1 {
			c.denySkill(p, f, "not_learned")
			return
		}
		if progress.toggles == nil {
			progress.toggles = make(map[string]bool)
		}
		enabled := !progress.toggles[skillID]
		if enabled {
			progress.toggles[skillID] = true
		} else {
			delete(progress.toggles, skillID)
		}
		c.growth.syncMax(p, f)
		f.version++
		reason := "off"
		if enabled {
			reason = "on"
		}
		c.emitEvent(combatEvent{
			Kind: eventSkillToggle, Source: p.ID, Skill: skillID, Enabled: enabled, Reason: reason,
			X: p.X, Z: p.Z,
		})
		return
	}
	level := 1
	if c.characterActive() {
		level = c.skillLevel(p, skillID)
		if level < 1 {
			c.denySkill(p, f, "not_learned")
			return
		}
		if f.mp < skill.ManaCost {
			c.denySkill(p, f, "not_enough_mana")
			return
		}
	}
	if f.cooldown(skillID) > 0 {
		c.denySkill(p, f, "cooldown")
		return
	}
	if c.nav.inSafeZone(p.X, p.Z) {
		if f.denyTicks == 0 {
			c.emit(eventDenied, p.ID, "", 0, p.X, p.Z, 0, 0)
			f.denyTicks = 10
		}
		return
	}
	attached := skillAttachesToAttack(skill)
	if f.swing > 0 {
		// Attack-attached skills ride the next attack swing and can be queued
		// at any point while a basic attack or another attack-attached skill is
		// in flight. Dedicated casts (dash/buff) and dedicated skill presses
		// only remember inputs in the final buffer window and reject early
		// presses with immediate "casting" feedback.
		rideAttack := attached && (f.swingSkill == "" || skillAttachesToAttack(c.skills[f.swingSkill]))
		if rideAttack || f.swing <= actionBufferWindowTicks {
			f.bufferedSkill = skillID
			return
		}
		c.denySkill(p, f, "casting")
		return
	}
	f.bufferedSkill = ""
	var aimX, aimZ float64
	var targetID string
	if attached {
		targetRange := skill.RangeM
		if targetRange < c.rules.AttackRangeM {
			targetRange = c.rules.AttackRangeM
		}
		aimX, aimZ, targetID = c.resolveAttackAim(w, p, f, targetRange)
	} else {
		var duelTarget *player
		if w.duels != nil {
			if opponentID := w.duels.opponent(p.ID); opponentID != "" {
				if candidate := w.playerByID(opponentID); candidate != nil && candidate.fighter != nil && candidate.fighter.alive {
					duelTarget = candidate
				}
			}
		}
		target := c.monsterByID[f.selectedTarget]
		if duelTarget == nil && target != nil && (target.hp <= 0 || target.state == combatStateDead) {
			c.setSelectedTarget(f, "")
			target = nil
		}
		aimX, aimZ = f.lastX, f.lastZ
		if math.Hypot(aimX, aimZ) < 1e-6 {
			aimX, aimZ = 1, 0
		}
		if length := math.Hypot(aimX, aimZ); length > 1e-6 {
			aimX, aimZ = aimX/length, aimZ/length
		}
		if skill.Effect == characterEffectDash && duelTarget == nil && target == nil {
			f.aimX, f.aimZ = aimX, aimZ
			if candidate := c.nearestMonsterInFront(p, f, skill.RangeM, 60); candidate != nil {
				target = candidate
			}
		}
		if duelTarget != nil {
			aimX, aimZ = duelTarget.X-p.X, duelTarget.Z-p.Z
			targetID = duelTarget.ID
		} else if target != nil {
			aimX, aimZ = target.x-p.X, target.z-p.Z
			targetID = target.id
		}
		length := math.Hypot(aimX, aimZ)
		if length > 1e-6 {
			aimX, aimZ = aimX/length, aimZ/length
		} else {
			aimX, aimZ = 1, 0
		}
	}
	damage := 0
	if skill.Effect == characterEffectDamage || skill.Effect == characterEffectImbue || skill.Effect == characterEffectDash {
		base := c.rules.AttackDamage
		if c.growth != nil {
			base = c.growth.attack(p)
		}
		if skill.Effect == characterEffectImbue {
			// Fire Sword's swing is a normal attack hit; the imbue is added on top.
			damage = max(1, base)
		} else {
			damage = max(1, base*scaledSkillPercent(skill, level)/100)
		}
	}
	swingTicks, impactTicks := skill.CastTicks, skill.ImpactTicks
	if attached {
		// No independent windup: the swing uses the same attack-speed-scaled
		// window and impact tick as a basic attack.
		swingTicks = c.effectiveSwingTicks(p, c.rules.SwingTicks)
		impactTicks = c.rules.ImpactTicks
		if impactTicks >= swingTicks {
			impactTicks = swingTicks - 1
		}
		if impactTicks < 1 {
			impactTicks = 1
		}
	}
	f.swing = swingTicks
	f.swingTotal = swingTicks
	f.swingImpact = impactTicks
	f.swingTarget = targetID
	f.swingDamage = damage
	f.swingSkill = skillID
	f.swingHit = false
	f.bufferedSkill = ""
	if f.skillCDs == nil {
		f.skillCDs = make(map[string]int)
	}
	f.skillCDs[skillID] = c.effectiveCooldown(p, skill.CooldownTicks)
	if c.characterActive() {
		f.mp -= skill.ManaCost
		if f.mp < 0 {
			f.mp = 0
		}
	}
	f.aimX, f.aimZ = aimX, aimZ
	if skill.Effect == characterEffectDash {
		// impact_ticks is measured from cast start: the rush advances over exactly
		// that window and resolves at the end so the full dash distance is covered.
		duration := skill.ImpactTicks
		if duration < 1 {
			duration = 1
		}
		f.dashTicks = duration
		f.dashTotal = duration
		f.dashDirX, f.dashDirZ = aimX, aimZ
		f.dashSpeed = skill.DashDistanceM / float64(duration)
		f.dashFromX, f.dashFromZ = p.X, p.Z
	}
	c.emitEvent(combatEvent{
		Kind: eventSkillSwing, Source: p.ID, Target: targetID, Amount: damage, Skill: skillID,
		X: p.X, Z: p.Z, AimX: aimX, AimZ: aimZ,
	})
}

func (c *combat) resolvePlayerSwing(w *instance, p *player, f *fighter) {
	var opponent *player
	if w.duels != nil && w.duels.opponent(p.ID) == f.swingTarget {
		opponent = w.playerByID(f.swingTarget)
	}
	if opponent == nil && c.characterActive() && w.growth != nil && f.swingTarget != "" {
		candidate := w.playerByID(f.swingTarget)
		if candidate != nil && candidate != p && candidate.fighter != nil && candidate.fighter.alive &&
			!c.nav.inSafeZone(p.X, p.Z) && !c.nav.inSafeZone(candidate.X, candidate.Z) {
			mine := w.growth.ensureProgress(p)
			theirs := w.growth.ensureProgress(candidate)
			if mine.pkMode == pkModeFree && theirs.pkMode == pkModeFree {
				opponent = candidate
			}
		}
	}
	if opponent != nil {
		if opponent.fighter == nil || !opponent.fighter.alive ||
			c.nav.inSafeZone(opponent.X, opponent.Z) ||
			math.Hypot(p.X-opponent.X, p.Z-opponent.Z) > c.rules.AttackRangeM+0.05 {
			c.emit(eventMiss, p.ID, f.swingTarget, 0, p.X, p.Z, f.aimX, f.aimZ)
			return
		}
		damage := f.swingDamage
		if damage <= 0 {
			damage = c.rules.AttackDamage
			if c.growth != nil {
				damage = c.growth.attack(p)
			}
		}
		final, crit := c.outgoingPlayerDamage(p, damage, "")
		c.emitEvent(combatEvent{
			Kind: eventHit, Source: p.ID, Target: opponent.ID, Amount: final, Crit: crit,
			X: opponent.X, Z: opponent.Z,
		})
		c.hurtPlayer(w, opponent, final, p.ID)
		if c.characterActive() {
			c.gainMoonlight(w, p, f, c.moonlightHitGain(""))
			if opponent.fighter != nil && opponent.fighter.alive {
				c.applyBreakToPlayer(w, p, opponent, c.breakForSkill(""), p.ID)
			}
		}
		c.triggerBasicHitEffects(w, p, f, nil, opponent)
		return
	}
	m := c.monsterByID[f.swingTarget]
	if m == nil || m.hp <= 0 || math.Hypot(p.X-m.x, p.Z-m.z) > c.rules.AttackRangeM+0.05 {
		c.emit(eventMiss, p.ID, f.swingTarget, 0, p.X, p.Z, f.aimX, f.aimZ)
		return
	}
	damage := f.swingDamage
	if damage <= 0 {
		damage = c.rules.AttackDamage
		if c.growth != nil {
			damage = c.growth.attack(p)
		}
	}
	final, crit := c.outgoingMonsterDamage(p, f, damage, "")
	c.applyMonsterDamage(w, p, f, m, final, crit)
	c.triggerBasicHitEffects(w, p, f, m, nil)
}

func (c *combat) applyLifeSteal(w *instance, p *player, f *fighter, damage int) {
	if !c.characterActive() || w == nil || w.growth == nil || f == nil || !f.alive || damage <= 0 {
		return
	}
	steal := w.growth.calculateStats(p).value("life_steal")
	if steal <= 0 || f.hp >= f.maxHP {
		return
	}
	heal := max(1, damage*steal/100)
	before := f.hp
	f.hp = min(f.maxHP, f.hp+heal)
	if f.hp != before {
		f.version++
		c.emitEvent(combatEvent{
			Kind: eventHeal, Source: p.ID, Target: p.ID, Amount: f.hp - before, X: p.X, Z: p.Z,
		})
	}
}

func (c *combat) applyMonsterDamage(w *instance, p *player, f *fighter, m *combatMonster, damage int, crit bool) bool {
	return c.applyMonsterDamageEvent(w, p, f, m, damage, crit, eventHit, "", "")
}

func (c *combat) applyMonsterDamageEvent(w *instance, p *player, f *fighter, m *combatMonster, damage int, crit bool,
	kind, skillID, reason string) bool {
	if m == nil || m.hp <= 0 || damage <= 0 {
		return false
	}
	c.noteCombat(p)
	element := ""
	if skillID != "" {
		if skill, ok := c.skills[skillID]; ok {
			element = skill.Element
		}
	}
	if m.broken > 0 && c.characterActive() {
		if vuln := c.character.Rules.BreakVulnerabilityPct; vuln > 0 {
			damage = max(1, int(math.Round(float64(damage)*(1.0+float64(vuln)/100.0))))
		}
	}
	if multiplier := c.monsterVulnerability(m, element); multiplier != 1.0 {
		damage = max(1, int(math.Round(float64(damage)*multiplier)))
	}
	if c.characterActive() && m.broken > 0 && c.hasUniqueEffect(p, uniqueFrostVow) {
		damage = max(1, int(math.Round(float64(damage)*1.12)))
	}
	if reduced := c.formationDamage(m, p, damage); reduced < damage {
		damage = reduced
		if reason == "" {
			reason = "formation"
			if c.profile.Monsters[m.template].Ecology.Role == "guard" {
				reason = "front_guard"
			}
		}
	}
	before := m.hp
	m.hp = max(0, m.hp-damage)
	rules := c.profile.Monsters[m.template]
	if rules.Boss != nil {
		if m.damageBy == nil {
			m.damageBy = make(map[string]int)
		}
		m.damageBy[p.ID] += damage
	}
	if kind == "" {
		kind = eventHit
	}
	c.emitEvent(combatEvent{
		Kind: kind, Source: p.ID, Target: m.id, Amount: damage, Crit: crit, Skill: skillID, Reason: reason,
		X: m.x, Z: m.z,
	})
	c.applyLifeSteal(w, p, f, damage)
	if c.characterActive() && f != nil && f.alive {
		base := c.moonlightHitGain(skillID)
		if params, ok := c.setEffectParams(p, setEffectEmberEcho); ok && c.monsterHasDebuff(m) {
			base = max(1, int(math.Round(float64(base)*float64(100+params["moonlight_gain_percent"])/100.0)))
		}
		c.gainMoonlight(w, p, f, base)
	}
	if rules.Boss != nil && m.hp > 0 && before*100 > rules.Stats.MaxHP*rules.Boss.EnrageHPPercent &&
		m.hp*100 <= rules.Stats.MaxHP*rules.Boss.EnrageHPPercent {
		c.emit(eventEnrage, m.id, "", 0, m.x, m.z, 0, 0)
	}
	if m.hp == 0 {
		c.monsterKilled(w, p, f, m, rules)
		if c.characterActive() && f != nil && f.alive {
			c.resolveCritPursuit(w, p, f, m, crit, reason)
		}
		return true
	}
	if c.characterActive() && f != nil && f.alive {
		c.addMonsterBreak(w, p, f, m, c.breakForSkill(skillID))
	}
	if m.state == combatStateIdle || m.state == combatStateReturn {
		m.state = combatStateChase
		m.target = p.ID
	}
	if c.characterActive() && f != nil && f.alive {
		c.resolveCritPursuit(w, p, f, m, crit, reason)
	}
	return false
}

// monsterKilled runs the shared death bookkeeping for every monster damage
// source (regular hits, procs, imbues and 月辉解放).
func (c *combat) monsterKilled(w *instance, p *player, f *fighter, m *combatMonster, rules monsterRules) {
	m.state = combatStateDead
	m.warning, m.warningTotal, m.recover, m.target = 0, 0, 0, ""
	m.pattern, m.offset = "", 0
	m.windupShape, m.windupRadius, m.windupNova = "", 0, false
	m.buffs = nil
	m.poise, m.poiseDecay, m.broken = 0, 0, 0
	m.respawn = rules.Timings.RespawnTicks
	if f != nil && f.selectedTarget == m.id {
		c.setSelectedTarget(f, "")
	}
	c.emit(eventDeath, m.id, p.ID, 0, m.x, m.z, 0, 0)
	if c.characterActive() && p != nil && f != nil && f.alive {
		c.gainMoonlight(w, p, f, c.character.Rules.MoonlightGainKill)
	}
	if c.growth != nil {
		if rules.Boss != nil {
			c.growth.rewardBossKill(w, p, m, rules.Boss)
		} else {
			c.growth.rewardKill(w, p, m)
			c.growth.rewardRank(w, p, m)
		}
	}
	if w.quests != nil {
		w.quests.onKill(w, p, m.template)
	}
}

func (c *combat) hurtPlayer(w *instance, target *player, amount int, source string) {
	c.hurtPlayerPen(w, target, amount, source, 0)
}

func (c *combat) hurtPlayerPen(w *instance, target *player, amount int, source string, armorPenPercent int) {
	f := target.fighter
	if f == nil || !f.alive || amount <= 0 {
		return
	}
	sourcePlayer := false
	sourceElement := ""
	if w != nil {
		if killer := w.playerByID(source); killer != nil {
			sourcePlayer = true
		}
	}
	if !sourcePlayer {
		if monster := c.monsterByID[source]; monster != nil {
			sourceElement = c.profile.Monsters[monster.template].Stats.Element
		}
	}
	amount = c.mitigateIncomingPen(target, amount, sourcePlayer, sourceElement, armorPenPercent)
	if amount <= 0 {
		amount = 1
	}
	c.applyPlayerDamage(w, target, amount, source)
	if !sourcePlayer && f.alive && f.hp > 0 && c.characterActive() {
		base := int(math.Round(float64(amount) / float64(max(1, f.maxHP)) * 100.0))
		if base > 0 {
			c.applyBreakToPlayer(w, nil, target, base, source)
		}
	}
}

// hurtPlayerMoonlight applies already-mitigated 月辉解放 damage to a player.
func (c *combat) hurtPlayerMoonlight(w *instance, target *player, amount int, source string) {
	f := target.fighter
	if f == nil || !f.alive || amount <= 0 {
		return
	}
	c.applyPlayerDamage(w, target, amount, source)
}

// applyPlayerDamage deducts final damage, runs the artifact lethal guard and
// the death/PK bookkeeping shared by every player damage source.
func (c *combat) applyPlayerDamage(w *instance, target *player, amount int, source string) {
	f := target.fighter
	if f == nil || !f.alive || amount <= 0 {
		return
	}
	c.noteCombat(target)
	f.moonlightIdle = 0
	if f.vowWard > 0 {
		if _, active := c.setEffectParams(target, setEffectNightRetort); !active {
			f.vowWard = 0
			f.version++
		}
	}
	sourcePlayer := false
	var killer *player
	if w != nil {
		if killer = w.playerByID(source); killer != nil {
			sourcePlayer = true
		}
	}
	if c.characterActive() {
		if killer != nil && killer != target && c.hasUniqueEffect(killer, uniqueFrostVow) &&
			(f.breakStun > 0 || c.isStunned(f)) {
			amount = max(1, int(math.Round(float64(amount)*1.12)))
		}
		if f.maxHP > 0 && f.hp*2 < f.maxHP && c.hasUniqueEffect(target, "effect.reed_heart") {
			amount = max(1, int(math.Round(float64(amount)*0.92)))
		}
		if f.maxHP > 0 && f.hp*100 < f.maxHP*30 && c.hasUniqueEffect(target, uniqueVigilSeal) {
			amount = max(1, int(math.Round(float64(amount)*0.88)))
		}
	}
	if f.vowWard > 0 && amount > 0 {
		absorbed := min(f.vowWard, amount)
		f.vowWard -= absorbed
		amount -= absorbed
		f.version++
		c.emitEvent(combatEvent{
			Kind: eventWard, Source: target.ID, Target: source, Amount: absorbed,
			Reason: "absorbed", X: target.X, Z: target.Z,
		})
		if amount == 0 {
			if c.characterActive() && w != nil {
				if _, ok := c.monsterByID[source]; ok {
					c.resolveNightRetort(w, target, f)
				}
			}
			return
		}
	}
	if c.characterActive() && w != nil && w.growth != nil {
		progress := w.growth.ensureProgress(target)
		if progress.artifact != "" && f.artifactCD == 0 && amount >= f.hp {
			if artifact, ok := c.character.Artifacts[progress.artifact]; ok && artifact.Effect == "lethal_guard" &&
				progress.level >= artifact.UnlockLevel {
				before := f.hp
				f.hp = 1
				f.artifactCD = artifact.CooldownTicks
				f.version++
				c.emitEvent(combatEvent{
					Kind: eventArtifact, Source: target.ID, Target: target.ID, Artifact: progress.artifact,
					Reason: "triggered", Amount: amount, X: target.X, Z: target.Z,
				})
				c.emit(eventHurt, source, target.ID, max(0, before-1), target.X, target.Z, 0, 0)
				return
			}
		}
	}
	f.hp = max(0, f.hp-amount)
	f.version++
	c.emit(eventHurt, source, target.ID, amount, target.X, target.Z, 0, 0)
	if f.hp > 0 {
		if c.characterActive() && w != nil {
			if _, ok := c.monsterByID[source]; ok {
				c.resolveNightRetort(w, target, f)
			}
		}
		return
	}
	f.alive = false
	f.swing, f.swingTotal, f.swingImpact, f.swingTarget, f.swingSkill = 0, 0, 0, "", ""
	f.swingHit, f.bufferedSkill = false, ""
	f.dashTicks = 0
	f.critStreak, f.critStreakTick = 0, 0
	f.retortStacks = 0
	f.vowWard = 0
	f.tideTicks, f.tideHaste, f.tideCredit = 0, 0, 0
	f.moonlight, f.moonlightIdle = 0, 0
	f.poise, f.poiseIdle, f.poiseImmune, f.breakStun = 0, 0, 0, 0
	c.setSelectedTarget(f, "")
	f.attackHeld, f.attackPending = false, false
	f.respawn = c.rules.RespawnTicks
	f.version++
	target.dx, target.dz = 0, 0
	target.lastInputAt = target.lastInputAt.Add(-inputLifetime)
	if len(f.buffs) > 0 {
		c.clearBuffs(target, target.ID, "cleared")
	}
	if c.characterActive() && w.growth != nil && sourcePlayer && killer != nil && killer != target {
		if killer.fighter != nil && killer.fighter.alive {
			c.gainMoonlight(w, killer, killer.fighter, c.character.Rules.MoonlightGainKill)
		}
		inDuel := w.duels != nil && (w.duels.inDuel(target.ID) || w.duels.inDuel(killer.ID))
		if !inDuel && !c.nav.inSafeZone(target.X, target.Z) {
			victimProgress := w.growth.ensureProgress(target)
			killerProgress := w.growth.ensureProgress(killer)
			if victimProgress.pkMode == pkModeFree && killerProgress.pkMode == pkModeFree && c.character.Rules.PKKillValue > 0 {
				killerProgress.pkValue += c.character.Rules.PKKillValue
				if killer.fighter != nil {
					killer.fighter.version++
				}
				c.emitEvent(combatEvent{
					Kind: eventPK, Source: killer.ID, Target: target.ID, Reason: "kill",
					PKValue: killerProgress.pkValue, X: target.X, Z: target.Z,
				})
			}
		}
	}
	c.emit(eventDeath, target.ID, source, 0, target.X, target.Z, 0, 0)
	if target.autoHunt {
		w.stopAuto(target, "dead")
	}
	if w.duels != nil {
		w.duels.onDeath(w, target.ID, source)
	}
}

func (c *combat) respawnPlayer(p *player, f *fighter) {
	p.X, p.Z = c.nav.ReturnXZ[0], c.nav.ReturnXZ[1]
	f.hp, f.mp, f.alive, f.respawn = f.maxHP, f.maxMP, true, 0
	f.swing, f.swingTotal, f.swingImpact, f.swingTarget, f.swingSkill = 0, 0, 0, "", ""
	f.swingHit, f.bufferedSkill = false, ""
	f.dashTicks = 0
	f.skillCDs = make(map[string]int)
	f.buffs = make(map[string]int)
	f.procMisses = nil
	f.critStreak, f.critStreakTick = 0, 0
	f.retortStacks = 0
	f.vowWard = 0
	f.tideTicks, f.tideHaste, f.tideCredit = 0, 0, 0
	f.moonlight, f.moonlightIdle = 0, 0
	f.poise, f.poiseIdle, f.poiseImmune, f.breakStun = 0, 0, 0, 0
	c.setSelectedTarget(f, "")
	f.attackHeld, f.attackPending = false, false
	f.lastX, f.lastZ = 1, 0
	f.version++
	c.emit(eventRespawn, p.ID, "", 0, p.X, p.Z, 0, 0)
}

func (c *combat) selectMonsterTarget(m *combatMonster, rules monsterRules, players []*player) *player {
	var best *player
	bestDistance := math.Inf(1)
	for _, p := range players {
		if c.nav.inSafeZone(p.X, p.Z) {
			continue
		}
		d := math.Hypot(p.X-m.x, p.Z-m.z)
		limit := rules.Stats.AggroRadiusM
		if m.target != "" && p.ID == m.target {
			limit = max(limit, rules.Stats.LeashRadiusM)
		}
		if d > limit+1e-9 {
			continue
		}
		if d < bestDistance-1e-9 || (math.Abs(d-bestDistance) <= 1e-9 && (best == nil || p.ID < best.ID)) {
			best, bestDistance = p, d
		}
	}
	return best
}

func (c *combat) monsterStepAllowed(m *combatMonster, nx, nz float64, rules monsterRules, others []*combatMonster) bool {
	if !c.nav.canStand(nx, nz, nil) {
		return false
	}
	if math.Hypot(nx-m.homeX, nz-m.homeZ) > rules.Stats.LeashRadiusM+1e-9 {
		return false
	}
	for _, other := range others {
		if other == m || other.hp <= 0 {
			continue
		}
		otherRules := c.profile.Monsters[other.template]
		minimum := (rules.Stats.BodyRadiusM + otherRules.Stats.BodyRadiusM) * 0.85
		if math.Hypot(nx-other.x, nz-other.z) < minimum-1e-9 {
			return false
		}
	}
	return true
}

func (c *combat) moveMonster(m *combatMonster, dx, dz float64, rules monsterRules, others []*combatMonster) bool {
	for _, angle := range []float64{0, 0.55, -0.55, 1.1, -1.1} {
		cos, sin := math.Cos(angle), math.Sin(angle)
		mx, mz := dx*cos-dz*sin, dx*sin+dz*cos
		for _, candidate := range [][2]float64{{m.x + mx, m.z + mz}, {m.x + mx, m.z}, {m.x, m.z + mz}} {
			if c.monsterStepAllowed(m, candidate[0], candidate[1], rules, others) {
				if math.Hypot(candidate[0]-m.x, candidate[1]-m.z) < 1e-9 {
					continue
				}
				m.x, m.z = candidate[0], candidate[1]
				return true
			}
		}
	}
	return false
}

func (c *combat) returnMonsterHome(m *combatMonster, rules monsterRules) {
	dx, dz := m.homeX-m.x, m.homeZ-m.z
	dist := math.Hypot(dx, dz)
	if dist <= 1e-6 {
		m.x, m.z = m.homeX, m.homeZ
		return
	}
	step := rules.Stats.MoveSpeedMps * 1.25 * tickPeriod.Seconds()
	if dist <= step+0.02 {
		m.x, m.z = m.homeX, m.homeZ
		m.state = combatStateIdle
		m.hp = m.maxHealth(rules)
		m.attackCount = 0
		m.target = ""
		m.warning, m.warningTotal, m.recover = 0, 0, 0
		m.pattern, m.offset = "", 0
		m.windupShape, m.windupRadius, m.windupNova = "", 0, false
		m.damageBy = nil
		return
	}
	// Returning monsters ignore body separation so they never stall on a pack mate.
	m.x, m.z = c.nav.resolveStep(m.x, m.z, dx/dist*step, dz/dist*step, nil)
	if math.Hypot(m.x-m.homeX, m.z-m.homeZ) > rules.Stats.LeashRadiusM {
		m.x, m.z = m.homeX, m.homeZ
		m.state = combatStateIdle
		m.hp = m.maxHealth(rules)
		m.attackCount = 0
		m.target = ""
		m.warning, m.warningTotal, m.recover = 0, 0, 0
		m.pattern, m.offset = "", 0
		m.windupShape, m.windupRadius, m.windupNova = "", 0, false
		m.damageBy = nil
	}
}

func monsterEnraged(m *combatMonster, rules monsterRules) bool {
	return m != nil && rules.Boss != nil && m.hp > 0 && m.hp*100 <= rules.Stats.MaxHP*rules.Boss.EnrageHPPercent
}

func (c *combat) stepMonsters(w *instance, players []*player) {
	for _, m := range c.monsters {
		rules := c.profile.Monsters[m.template]
		if m.state == combatStateDead || m.hp <= 0 {
			if m.respawn > 0 {
				m.respawn--
				if m.respawn == 0 {
					c.placeMonsterAtHome(m)
					c.rollRank(m, rules)
					m.state = combatStateIdle
					m.warning, m.warningTotal, m.recover, m.target = 0, 0, 0, ""
					m.pattern, m.offset = "", 0
					m.windupShape, m.windupRadius, m.windupNova = "", 0, false
					m.damageBy = nil
					m.buffs = nil
					m.poise, m.poiseDecay, m.broken = 0, 0, 0
					c.emit(eventRespawn, m.id, "", 0, m.x, m.z, 0, 0)
				}
			}
			continue
		}
		if m.broken > 0 {
			m.broken--
			if m.broken == 0 {
				c.emitEvent(combatEvent{Kind: eventBreak, Target: m.id, Reason: "recovered", X: m.x, Z: m.z})
			}
			continue
		}
		if m.poise > 0 && c.characterActive() {
			if m.poiseDecay > 0 {
				m.poiseDecay--
			} else if step := max(1, c.character.Rules.BreakDecayStepTicks); c.tick%uint64(step) == 0 {
				m.poise = max(0, m.poise-c.character.Rules.BreakDecayAmount)
				if m.poise == 0 {
					m.poiseDecay = 0
				}
			}
		}
		for id, remaining := range m.buffs {
			if remaining <= 1 {
				delete(m.buffs, id)
			} else {
				m.buffs[id] = remaining - 1
			}
		}
		switch m.state {
		case combatStateWindup:
			m.warning--
			if m.warning <= 0 {
				m.warning = 0
				c.resolveMonsterImpact(w, m, rules, players)
				if m.hp <= 0 || m.state != combatStateWindup {
					continue
				}
				m.state = combatStateRecover
				m.recover = rules.Timings.RecoverTicks
				if rules.Ecology.Role == "ravens" && m.windupNova {
					m.recover = max(6, m.recover/2)
				}
			}
			continue
		case combatStateRecover:
			m.recover--
			if m.recover <= 0 {
				m.recover = 0
				m.warningTotal = 0
				m.pattern, m.offset = "", 0
				m.windupShape, m.windupRadius, m.windupNova = "", 0, false
				m.state = combatStateIdle
				m.target = ""
			}
			continue
		case combatStateReturn:
			c.returnMonsterHome(m, rules)
			continue
		}
		if math.Hypot(m.x-m.homeX, m.z-m.homeZ) >= rules.Stats.LeashRadiusM {
			m.state = combatStateReturn
			m.target = ""
			c.returnMonsterHome(m, rules)
			continue
		}
		target := c.selectMonsterTarget(m, rules, players)
		if target == nil {
			m.target = ""
			if math.Hypot(m.x-m.homeX, m.z-m.homeZ) > 0.03 {
				m.state = combatStateReturn
				c.returnMonsterHome(m, rules)
			} else {
				m.state = combatStateIdle
			}
			continue
		}
		m.target = target.ID
		m.state = combatStateChase
		dx, dz := target.X-m.x, target.Z-m.z
		dist := math.Hypot(dx, dz)
		if dist <= rules.Stats.AttackRangeM+1e-9 {
			m.state = combatStateWindup
			m.warningTotal = rules.Timings.TelegraphTicks
			m.windupShape = rules.Stats.attackShape()
			m.windupRadius = rules.Stats.AttackRadiusM
			m.windupNova = false
			if rules.Boss != nil && rules.Boss.NovaEveryAttacks > 0 {
				m.attackCount++
				if m.attackCount%rules.Boss.NovaEveryAttacks == 0 {
					m.windupShape = "ring"
					m.windupRadius = rules.Boss.NovaRadiusM
					m.windupNova = true
					m.warningTotal += rules.Boss.NovaBonusTicks
				}
			}
			m.planPattern(rules, dist)
			m.warning = m.warningTotal
			if dist > 1e-6 {
				m.aimX, m.aimZ = dx/dist, dz/dist
			} else {
				m.aimX, m.aimZ = 1, 0
			}
			c.emit(eventTelegraph, m.id, target.ID, 0, m.x, m.z, m.aimX, m.aimZ)
			continue
		}
		speed := rules.Stats.MoveSpeedMps
		if monsterEnraged(m, rules) && rules.Boss != nil {
			speed *= rules.Boss.EnrageMoveSpeedMultiplier
		}
		if rules.Ecology.Role == "hunter" && dist > rules.Stats.AttackRangeM+0.5 {
			// Opposite approach arcs split packs without changing collision radii.
			side := 0.42
			if len(m.id) > 0 && m.id[len(m.id)-1]%2 == 0 {
				side = -side
			}
			dx, dz = (dx-side*dz)/1.085, (dz+side*dx)/1.085
		}
		step := speed * tickPeriod.Seconds()
		stopAt := rules.Stats.AttackRangeM * 0.85
		step = min(step, max(0, dist-stopAt))
		if step <= 0 {
			continue
		}
		c.moveMonster(m, dx/dist*step, dz/dist*step, rules, c.monsters)
	}
}

func (c *combat) placeMonsterAtHome(m *combatMonster) {
	if n := len(m.roamPoints); n > 0 && c.rng != nil {
		// Pick uniformly without repeating the old home or allocating an options list.
		index := c.rng.Intn(n)
		if n > 1 && m.roamPoints[index] == [2]float64{m.homeX, m.homeZ} {
			index = (index + 1 + c.rng.Intn(n-1)) % n
		}
		pick := m.roamPoints[index]
		m.homeX, m.homeZ = pick[0], pick[1]
	}
	m.x, m.z = m.homeX, m.homeZ
}

func (c *combat) resolveMonsterImpact(w *instance, m *combatMonster, rules monsterRules, players []*player) {
	shape := m.windupShape
	if shape == "" {
		shape = rules.Stats.attackShape()
	}
	radius := m.windupRadius
	if radius <= 0 {
		radius = rules.Stats.AttackRadiusM
	}
	half := rules.Stats.AttackHalfAngleDeg * math.Pi / 180
	cosHalf := math.Cos(half)
	hit := make(map[string]bool)
	var lockTarget *player
	damagingHits := 0
	for _, p := range players {
		if p.ID == m.target {
			lockTarget = p
		}
		if !p.fighter.alive || c.nav.inSafeZone(p.X, p.Z) {
			continue
		}
		dx, dz := p.X-m.x, p.Z-m.z
		dist := math.Hypot(dx, dz)
		if m.pattern == "" && dist > radius+1e-9 {
			continue
		}
		if m.pattern != "" {
			side := dx*m.aimZ - dz*m.aimX
			along := dx*m.aimX + dz*m.aimZ - m.offset
			if !patternHit(m.pattern, side, along, radius) {
				continue
			}
		} else if shape != "ring" {
			along := dx*m.aimX + dz*m.aimZ
			if dist > 1e-9 && along < dist*cosHalf-1e-9 {
				continue
			}
		}
		hit[p.ID] = true
		damage := rules.Stats.AttackDamage
		if m.rank == "elite" {
			damage = damage * 120 / 100
		} else if m.rank == "rare" {
			damage = damage * 135 / 100
		}
		if m.windupNova && rules.Boss != nil && rules.Boss.NovaDamageMultiplier >= 1 {
			damage = max(1, int(math.Round(float64(damage)*rules.Boss.NovaDamageMultiplier)))
		}
		if monsterEnraged(m, rules) && rules.Boss != nil {
			damage = max(1, int(math.Round(float64(damage)*rules.Boss.EnrageDamageMultiplier)))
		}
		before := p.fighter.hp
		c.hurtPlayer(w, p, damage, m.id)
		if p.fighter.hp < before {
			damagingHits++
		}
		if m.hp <= 0 {
			return
		}
		if rules.OnHitBuff != "" && p.fighter != nil && p.fighter.alive {
			c.applyBuff(w, p, rules.OnHitBuff, m.id)
		}
	}
	c.finishSignature(w, m, rules, damagingHits, lockTarget)
	if lockTarget != nil && !hit[lockTarget.ID] && lockTarget.fighter.alive && !c.nav.inSafeZone(lockTarget.X, lockTarget.Z) {
		c.emit(eventDodge, m.id, lockTarget.ID, 0, lockTarget.X, lockTarget.Z, m.aimX, m.aimZ)
		if c.characterActive() && lockTarget.fighter != nil {
			gain := c.character.Rules.MoonlightGainDodge
			if rules.Ecology.Role == "eclipse" && m.windupNova {
				gain *= 2
			}
			c.gainMoonlight(w, lockTarget, lockTarget.fighter, gain)
		}
	}
}

func (c *combat) snapshot(w *instance, viewer *player, positions []position, baseline bool) *combatSnapshot {
	f := c.ensureFighter(viewer)
	visible := make(map[string]bool, len(positions))
	for _, point := range positions {
		visible[point.ID] = true
	}
	byID := make(map[string]*player, len(w.players))
	for _, p := range w.players {
		byID[p.ID] = p
	}
	var cache map[string]string
	if viewer.connection != nil {
		if viewer.connection.combatView == nil {
			viewer.connection.combatView = make(map[string]string)
		}
		cache = viewer.connection.combatView
	}
	view := &combatSnapshot{Players: make([]combatPlayerState, 0, len(positions))}
	seen := make(map[string]bool, len(positions))
	remoteCacheActive := c.remoteCacheActive && cache != nil
	for _, point := range positions {
		p := byID[point.ID]
		if p == nil {
			continue
		}
		var state combatPlayerState
		fingerprint := ""
		cachedRemote := false
		if remoteCacheActive && p.ID != viewer.ID {
			if entry, ok := c.remoteCache[p.ID]; ok {
				state = entry.state
				fingerprint = entry.fingerprint
				cachedRemote = true
			}
		}
		if !cachedRemote {
			pf := c.ensureFighter(p)
			state = combatPlayerState{
				ID: p.ID, HP: pf.hp, MaxHP: pf.maxHP, MP: pf.mp, MaxMP: pf.maxMP, Alive: pf.alive,
				Target: pf.selectedTarget, Swing: pf.swing, AimX: pf.aimX, AimZ: pf.aimZ,
				Respawn: pf.respawn, Skill: pf.swingSkill,
			}
			if p.ID == viewer.ID && c.characterActive() && c.growth != nil {
				state.Moonlight = pf.moonlight
				state.MoonlightMax = c.growth.calculateStats(p).value("moonlight_max")
				state.Poise = pf.poise
				state.PoiseMax = c.character.Rules.PlayerPoiseMax
				state.BreakStun = pf.breakStun
				if params, ok := c.setEffectParams(p, setEffectCritPursuit); ok {
					state.CritStreakMax = max(1, params["crits"])
					state.CritStreak = min(max(0, pf.critStreak), state.CritStreakMax)
				}
				if params, ok := c.setEffectParams(p, setEffectNightRetort); ok {
					state.RetortStacksMax = max(1, params["hits"])
					state.RetortStacks = min(max(0, pf.retortStacks), state.RetortStacksMax)
					state.VowWardMax = max(1, pf.maxHP*params["heal_percent"]/100)
					state.VowWard = min(max(0, pf.vowWard), state.VowWardMax)
				}
				if params, ok := c.setEffectParams(p, setEffectTideSurge); ok {
					state.TideTicksMax = max(1, params["window_ticks"])
					state.TideTicks = min(max(0, pf.tideTicks), state.TideTicksMax)
					if pf.tideTicks > 0 {
						state.TideHaste = pf.tideHaste
					}
				}
			}
			if pf.swing > 0 {
				state.SwingTotal = pf.swingTotal
				state.SwingImpact = pf.swingImpact
			}
			if p.ID == viewer.ID {
				state.SkillCD = c.skillCooldown(pf, c.primarySkillID(p))
				if len(pf.skillCDs) > 0 {
					state.SkillCDs = copyIntMap(pf.skillCDs)
				}
				state.Buffs = c.buffViews(pf)
				state.ArtifactCD = pf.artifactCD
				state.Auto = p.autoHunt
				state.Nav = w.navViewFor(p)
				state.TravelCD = w.travelCooldownTicks(p, w.currentTime())
				if w.quests != nil {
					state.Quest = w.quests.view(p)
				}
			}
			if w.duels != nil {
				state.Duel = w.duels.opponent(p.ID)
			}
			if c.growth != nil {
				if p.ID == viewer.ID {
					state.Growth = c.growth.playerSnapshot(p)
				} else {
					state.Brief = c.growth.playerBrief(p)
				}
			}
			if cache != nil {
				if encoded, err := json.Marshal(state); err == nil {
					fingerprint = string(encoded)
				}
			}
			if remoteCacheActive && p.ID != viewer.ID && fingerprint != "" {
				c.remoteCache[p.ID] = remoteSnapshotEntry{state: state, fingerprint: fingerprint}
			}
		}
		seen[p.ID] = true
		if cache == nil || fingerprint == "" {
			view.Players = append(view.Players, state)
			continue
		}
		previous, known := cache[p.ID]
		if baseline || !known || previous != fingerprint {
			view.Players = append(view.Players, state)
			cache[p.ID] = fingerprint
		}
	}
	if cache != nil {
		for id := range cache {
			if !seen[id] {
				delete(cache, id)
			}
		}
	}
	radius := w.snapshotRadius(viewer)
	for _, m := range c.monsters {
		if radius > 0 && math.Hypot(m.x-viewer.X, m.z-viewer.Z) > radius {
			continue
		}
		state := monsterState{
			ID: m.id, Template: m.template, X: m.x, Z: m.z, HP: m.hp,
			MaxHP: m.maxHealth(c.profile.Monsters[m.template]), State: m.state, Rank: m.rank,
			Warning: m.warning, AimX: m.aimX, AimZ: m.aimZ, Target: m.target, Respawn: m.respawn,
			Poise: m.poise, Broken: m.broken, Enraged: monsterEnraged(m, c.profile.Monsters[m.template]),
		}
		if c.characterActive() {
			state.PoiseMax = c.monsterPoiseMax(m)
		}
		if m.state == combatStateWindup {
			state.WarningTotal = m.warningTotal
			state.Pattern, state.Offset = m.pattern, m.offset
			state.Shape = m.windupShape
			state.RadiusM = m.windupRadius
			state.AttackCount = m.attackCount
		}
		view.Monsters = append(view.Monsters, state)
	}
	if c.growth != nil {
		view.Drops = c.growth.snapshotDrops(w, viewer)
	}
	if !baseline {
		for _, e := range c.events {
			if e.Seq <= f.eventSeq {
				continue
			}
			if e.Kind == eventDenied && e.Source != viewer.ID {
				continue
			}
			if radius > 0 && e.Source != viewer.ID && e.Target != viewer.ID &&
				math.Hypot(e.X-viewer.X, e.Z-viewer.Z) > radius+1 {
				continue
			}
			view.Events = append(view.Events, e)
		}
	}
	f.eventSeq = c.eventSeq
	return view
}

// mergeCombatDelta folds changed combat entries from an undelivered snapshot
// into its replacement so coalescing does not drop state updates. Players still
// visible keep their prior changed entries; the newer snapshot wins on conflict.
func mergeCombatDelta(previous, next *combatSnapshot, visible []position) {
	if previous == nil || next == nil {
		return
	}
	if len(previous.Events) > 0 {
		events := make([]combatEvent, 0, len(previous.Events)+len(next.Events))
		events = append(events, previous.Events...)
		events = append(events, next.Events...)
		next.Events = events
	}
	if len(previous.Players) == 0 {
		return
	}
	present := make(map[string]bool, len(visible))
	for _, point := range visible {
		present[point.ID] = true
	}
	updated := make(map[string]bool, len(next.Players))
	for _, state := range next.Players {
		updated[state.ID] = true
	}
	merged := make([]combatPlayerState, 0, len(previous.Players)+len(next.Players))
	for _, state := range previous.Players {
		if present[state.ID] && !updated[state.ID] {
			merged = append(merged, state)
		}
	}
	merged = append(merged, next.Players...)
	next.Players = merged
}

func (c *combat) primarySkillID(p *player) string {
	if c.growth != nil && c.characterActive() && p != nil {
		progress := c.growth.ensureProgress(p)
		if len(progress.quickbar) > 0 && progress.quickbar[0] != "" {
			return progress.quickbar[0]
		}
	}
	for _, id := range c.skillOrder {
		if skill, ok := c.skills[id]; ok && skill.Kind == characterKindActive {
			return id
		}
	}
	if len(c.skillOrder) > 0 {
		return c.skillOrder[0]
	}
	return ""
}

func (c *combat) exportPlayerCombat(p *player) *playerCombatState {
	f := c.ensureFighter(p)
	mp := f.mp
	moon := f.moonlight
	state := &playerCombatState{
		HP: f.hp, MP: &mp, Alive: f.alive, Respawn: f.respawn, Target: f.selectedTarget,
		ArtifactCD: f.artifactCD, PKDecay: f.pkDecay,
		Moonlight: &moon, MoonlightIdle: f.moonlightIdle,
		Poise: f.poise, PoiseImmune: f.poiseImmune, PoiseDecayIdle: f.poiseIdle,
	}
	if len(f.buffs) > 0 {
		state.Buffs = copyIntMap(f.buffs)
	}
	if len(f.skillCDs) > 0 {
		state.SkillCDs = copyIntMap(f.skillCDs)
	}
	return state
}

func (c *combat) restorePlayerCombat(p *player, saved *playerCombatState) {
	f := c.ensureFighter(p)
	f.swing, f.swingTotal, f.swingImpact, f.swingTarget, f.swingSkill = 0, 0, 0, "", ""
	f.swingHit, f.bufferedSkill = false, ""
	f.dashTicks = 0
	f.skillCDs = make(map[string]int)
	f.buffs = make(map[string]int)
	f.procMisses = nil
	f.artifactCD, f.pkDecay = 0, 0
	f.critStreak, f.critStreakTick = 0, 0
	f.retortStacks = 0
	f.vowWard = 0
	f.tideTicks, f.tideHaste, f.tideCredit = 0, 0, 0
	f.moonlight, f.moonlightIdle = 0, 0
	f.poise, f.poiseIdle, f.poiseImmune, f.breakStun = 0, 0, 0, 0
	f.attackHeld, f.attackPending, f.denyTicks = false, false, 0
	f.actionSeq, f.ackActionSeq, f.aimX, f.aimZ = 0, 0, 0, 0
	f.lastX, f.lastZ = 1, 0
	f.eventSeq = c.eventSeq
	if saved == nil {
		if c.growth != nil {
			c.growth.syncMax(p, f)
		}
		f.mp = f.maxMP
		f.version = 0
		return
	}
	if saved.Alive && c.characterActive() {
		for id, remaining := range saved.Buffs {
			buff, ok := c.character.Buffs[id]
			if !ok || remaining <= 0 {
				continue
			}
			f.buffs[id] = min(remaining, buff.DurationTicks)
		}
	}
	if c.growth != nil {
		c.growth.syncMax(p, f)
	}
	for id, cooldown := range saved.SkillCDs {
		skill, ok := c.skills[id]
		if !ok || skill.Kind != characterKindActive || cooldown <= 0 {
			continue
		}
		f.skillCDs[id] = min(cooldown, skill.CooldownTicks)
	}
	if c.characterActive() {
		f.artifactCD = min(max(saved.ArtifactCD, 0), max(c.character.Rules.ArtifactCooldown, 0))
		f.pkDecay = min(max(saved.PKDecay, 0), max(c.character.Rules.PKDecayTicks-1, 0))
	}
	if saved.MP != nil {
		f.mp = min(max(*saved.MP, 0), f.maxMP)
	} else {
		f.mp = f.maxMP
	}
	if c.characterActive() {
		moonMax := max(1, c.growth.calculateStats(p).value("moonlight_max"))
		if saved.Moonlight != nil {
			f.moonlight = min(max(*saved.Moonlight, 0), moonMax)
		}
		f.moonlightIdle = min(max(saved.MoonlightIdle, 0), max(c.character.Rules.MoonlightDecayDelay, 0))
		f.poise = min(max(saved.Poise, 0), max(c.character.Rules.PlayerPoiseMax-1, 0))
		f.poiseIdle = min(max(saved.PoiseDecayIdle, 0), max(c.character.Rules.BreakDecayDelayTicks, 0))
		f.poiseImmune = min(max(saved.PoiseImmune, 0), max(c.character.Rules.PlayerBreakImmunity, 0))
	}
	if saved.Alive && saved.HP > 0 {
		f.alive = true
		f.hp = min(max(saved.HP, 1), f.maxHP)
		f.respawn = 0
		c.selectPlayerTarget(p, f, saved.Target)
	} else {
		f.alive = false
		f.hp = 0
		f.mp = 0
		f.respawn = min(max(saved.Respawn, 1), c.rules.RespawnTicks)
		f.selectedTarget = ""
		f.buffs = make(map[string]int)
		if c.growth != nil {
			c.growth.syncMax(p, f)
		}
	}
	f.version = 0
}

func (c *combat) exportMapCombat() *mapCombatState {
	saved := &mapCombatState{Monsters: make([]monsterState, 0, len(c.monsters))}
	for _, m := range c.monsters {
		rules := c.profile.Monsters[m.template]
		saved.Monsters = append(saved.Monsters, monsterState{
			ID: m.id, Template: m.template, X: m.x, Z: m.z, HP: m.hp, MaxHP: m.maxHealth(rules),
			Rank: m.rank, Pattern: m.pattern, Offset: m.offset,
			State: m.state, Warning: m.warning, WarningTotal: m.warningTotal, Recover: m.recover,
			AimX: m.aimX, AimZ: m.aimZ, Target: m.target, Respawn: m.respawn,
			Shape: m.windupShape, RadiusM: m.windupRadius, AttackCount: m.attackCount,
			Poise: m.poise, PoiseMax: c.monsterPoiseMax(m), PoiseDecay: m.poiseDecay, Broken: m.broken,
			Enraged: monsterEnraged(m, rules),
		})
	}
	return saved
}

func (c *combat) restoreMapCombat(saved *mapCombatState) {
	if saved == nil {
		return
	}
	byID := make(map[string]monsterState, len(saved.Monsters))
	for _, state := range saved.Monsters {
		byID[state.ID] = state
	}
	for _, m := range c.monsters {
		state, ok := byID[m.id]
		if !ok || state.Template != m.template {
			continue
		}
		rules := c.profile.Monsters[m.template]
		if math.IsNaN(state.X) || math.IsInf(state.X, 0) || math.IsNaN(state.Z) || math.IsInf(state.Z, 0) ||
			!c.nav.canStand(state.X, state.Z, nil) {
			continue
		}
		if len(m.roamPoints) > 0 {
			homeX, homeZ, nearest := m.homeX, m.homeZ, math.Inf(1)
			for _, point := range m.roamPoints {
				if d := math.Hypot(state.X-point[0], state.Z-point[1]); d < nearest {
					homeX, homeZ, nearest = point[0], point[1], d
				}
			}
			if nearest > rules.Stats.LeashRadiusM+1e-9 {
				continue
			}
			m.homeX, m.homeZ = homeX, homeZ
		} else if math.Hypot(state.X-m.homeX, state.Z-m.homeZ) > rules.Stats.LeashRadiusM+1e-9 {
			continue
		}
		m.rank = ""
		if rules.Boss == nil && rules.Ecology.Role != "" && (state.Rank == "elite" || state.Rank == "rare") {
			m.rank = state.Rank
		}
		hp := min(max(state.HP, 0), m.maxHealth(rules))
		phase := state.State
		m.x, m.z = state.X, state.Z
		m.hp = hp
		m.warning, m.warningTotal, m.recover, m.respawn = 0, 0, 0, 0
		m.pattern, m.offset = "", 0
		m.windupShape, m.windupRadius, m.windupNova = "", 0, false
		m.attackCount = max(state.AttackCount, 0)
		m.poise = 0
		m.poiseDecay = 0
		m.broken = 0
		if c.characterActive() {
			m.poise = min(max(state.Poise, 0), c.monsterPoiseMax(m))
			m.poiseDecay = min(max(state.PoiseDecay, 0), c.character.Rules.BreakDecayDelayTicks)
			m.broken = min(max(state.Broken, 0), max(c.character.Rules.MonsterStaggerTicks, c.character.Rules.BossStaggerTicks))
		}
		m.aimX, m.aimZ = state.AimX, state.AimZ
		if math.Hypot(m.aimX, m.aimZ) < 1e-6 {
			m.aimX, m.aimZ = 1, 0
		} else {
			length := math.Hypot(m.aimX, m.aimZ)
			m.aimX, m.aimZ = m.aimX/length, m.aimZ/length
		}
		m.target = state.Target
		if hp == 0 {
			m.state = combatStateDead
			m.respawn = min(max(state.Respawn, 1), rules.Timings.RespawnTicks)
			m.target = ""
			m.poise, m.poiseDecay, m.broken = 0, 0, 0
			continue
		}
		if m.broken > 0 {
			m.state = combatStateIdle
			m.target = ""
			continue
		}
		switch phase {
		case combatStateIdle, combatStateChase, combatStateReturn:
			m.state = phase
		case combatStateWindup:
			if state.Warning > 0 {
				m.state = combatStateWindup
				m.warningTotal = rules.Timings.TelegraphTicks
				if state.WarningTotal > m.warningTotal && rules.Boss != nil && rules.Boss.NovaEveryAttacks > 0 {
					m.warningTotal = min(state.WarningTotal, rules.Timings.TelegraphTicks+rules.Boss.NovaBonusTicks)
				}
				if state.Pattern != "" && rules.Ecology.Role != "" {
					m.pattern, m.offset = state.Pattern, min(max(state.Offset, 0), rules.Stats.AttackRangeM)
					m.warningTotal = max(m.warningTotal, 20)
				}
				m.warning = min(state.Warning, m.warningTotal)
				m.windupShape = state.Shape
				if m.windupShape == "" {
					m.windupShape = rules.Stats.attackShape()
				}
				m.windupRadius = state.RadiusM
				if m.windupRadius <= 0 {
					m.windupRadius = rules.Stats.AttackRadiusM
				}
				m.windupNova = rules.Boss != nil && rules.Boss.NovaEveryAttacks > 0 &&
					m.attackCount > 0 && m.attackCount%rules.Boss.NovaEveryAttacks == 0
			} else {
				m.state = combatStateChase
			}
		case combatStateRecover:
			m.state = combatStateRecover
			m.recover = min(max(state.Recover, 1), rules.Timings.RecoverTicks)
		default:
			m.state = combatStateIdle
		}
	}
}
