package main

import (
	"strings"
	"time"
	"unicode"
	"unicode/utf8"
)

// Temporary, instance-local groups. Only the instance loop mutates membership.
type partyGroup struct{ members []*player }
type socialRequest struct {
	Type   string `json:"type"`
	Action string `json:"action"`
	Value  string `json:"value"`
}
type partyMember struct {
	ID    string `json:"id"`
	Name  string `json:"name"`
	HP    int    `json:"hp"`
	MaxHP int    `json:"max_hp"`
}

func (p *player) partyView() []partyMember {
	if p.party == nil {
		return nil
	}
	members := make([]partyMember, 0, len(p.party.members))
	for _, m := range p.party.members {
		hp, maxHP := 0, 1
		if m.fighter != nil {
			hp, maxHP = m.fighter.hp, m.fighter.maxHP
		}
		members = append(members, partyMember{m.ID, m.Name, hp, maxHP})
	}
	return members
}
func (p *player) leaveParty() {
	p.inviter = nil
	g := p.party
	if g == nil {
		return
	}
	p.party = nil
	for i, m := range g.members {
		if m == p {
			copy(g.members[i:], g.members[i+1:])
			g.members[len(g.members)-1] = nil
			g.members = g.members[:len(g.members)-1]
			break
		}
	}
	if len(g.members) == 1 {
		g.members[0].party = nil
	}
}
func (p *player) socialNote(action, value string, from *player) {
	if p.connection == nil {
		return
	}
	note := map[string]string{"type": "social", "action": action, "value": value}
	if from != nil {
		note["id"] = from.ID
		note["name"] = from.Name
	}
	select {
	case p.connection.social <- note:
	default:
	}
}
func (w *instance) social(token string, source *peer, req socialRequest, now time.Time) {
	p := w.players[token]
	if p == nil || p.connection != source || source.ctx.Err() != nil || p.transferring != nil {
		return
	}
	if now.Before(p.nextSocial) {
		return
	}
	p.nextSocial = now.Add(400 * time.Millisecond)
	switch req.Action {
	case "leave":
		p.leaveParty()
	case "decline":
		p.inviter = nil
	case "invite", "accept":
		var other *player
		for _, m := range w.players {
			if m.ID == req.Value && m != p && m.connection != nil && m.connection.ctx.Err() == nil && m.transferring == nil {
				other = m
				break
			}
		}
		if other == nil {
			p.socialNote("info", "玩家已离开", nil)
			return
		}
		inviter, guest := p, other
		if req.Action == "accept" {
			inviter, guest = other, p
			if p.inviter != inviter || !now.Before(p.inviteUntil) || inviter.connection == nil ||
				inviter.connection.ctx.Err() != nil || inviter.transferring != nil {
				p.socialNote("info", "邀请已失效", nil)
				return
			}
			p.inviter = nil
		}
		g := inviter.party
		if guest.party != nil || (g != nil && len(g.members) >= 4) {
			p.socialNote("info", "队伍状态已改变", nil)
			return
		}
		if req.Action == "invite" {
			if guest.inviter != nil && now.Before(guest.inviteUntil) {
				p.socialNote("info", "对方正在处理邀请", nil)
				return
			}
			guest.inviter = p
			guest.inviteUntil = now.Add(30 * time.Second)
			guest.socialNote("invite", "邀请你加入队伍", p)
			p.socialNote("info", "已发出组队邀请", nil)
			return
		}
		if g == nil {
			g = &partyGroup{members: []*player{inviter}}
			inviter.party = g
		}
		guest.party = g
		g.members = append(g.members, guest)
		for _, m := range g.members {
			m.socialNote("joined", "加入了队伍", guest)
		}
	case "chat", "party_chat":
		text := strings.TrimSpace(req.Value)
		if text == "" || utf8.RuneCountInString(text) > 80 || strings.IndexFunc(text, func(r rune) bool { return unicode.IsControl(r) || unicode.In(r, unicode.Cf, unicode.Zl, unicode.Zp) }) >= 0 {
			return
		}
		if req.Action == "party_chat" {
			if p.party == nil {
				p.socialNote("info", "尚未组队", nil)
				return
			}
			for _, m := range p.party.members {
				m.socialNote(req.Action, text, p)
			}
			return
		}
		for _, m := range w.players {
			dx, dz := m.X-p.X, m.Z-p.Z
			if dx*dx+dz*dz <= 32*32 {
				m.socialNote(req.Action, text, p)
			}
		}
	}
}
