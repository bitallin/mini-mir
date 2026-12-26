extends RefCounted

# Multi-tab character panel pages (status, stats, skills, growth) rendered by
# combat_bag on the shared 936x516 design canvas. All values come from the
# authoritative self state and the compiled character catalog; taps only emit
# action requests and never mutate local combat state.

const UI = preload("res://combat/combat_ui.gd")

const MAIN_TABS := [
    ["equipment", "装备", "tab_equipment"],
    ["status", "状态", "tab_status"],
    ["stats", "属性", "tab_stats"],
    ["skills", "技能", "tab_skills"],
    ["growth", "成长", "tab_growth"],
]
const GROWTH_TABS := [["talents", "天赋"], ["titles", "称号"], ["fashion", "时装"], ["artifact", "神器"]]
const SOURCE_LABELS := {
    "base": "基础", "level": "等级", "equip": "装备", "enhance": "强化", "affix": "词缀",
    "set": "套装", "passive": "被动", "talent": "天赋", "buff": "状态", "guild": "行会",
}
const SOURCE_ORDER := ["base", "level", "equip", "enhance", "affix", "set", "passive", "talent", "buff", "guild"]
const STAT_GLYPHS := {
    "base": "gem", "offense": "sword", "survival": "shield", "special": "flare",
    "elements": "diamond", "versus": "badge",
}
const SLOT_ORDER := [
    "weapon", "helmet", "armor", "necklace", "bracelet_1", "bracelet_2",
    "ring_1", "ring_2", "belt", "boots", "medal",
]
const SLOT_CATEGORY := {
    "weapon": "weapon", "helmet": "helmet", "armor": "armor", "necklace": "necklace",
    "bracelet_1": "bracelet", "bracelet_2": "bracelet", "ring_1": "ring", "ring_2": "ring",
    "belt": "belt", "boots": "boots", "medal": "medal",
}
const SLOT_LABELS := {
    "weapon": "武器", "helmet": "头盔", "armor": "衣服", "necklace": "项链",
    "bracelet_1": "手镯·左", "bracelet_2": "手镯·右", "ring_1": "戒指·左", "ring_2": "戒指·右",
    "belt": "腰带", "boots": "靴子", "medal": "勋章",
}
const ELEMENT_LABELS := {
    "physical": "物理", "fire": "火焰", "frost": "冰霜", "shadow": "暗影", "": "—",
}
const PK_MODE_LABELS := {"peace": "和平", "free": "纷争"}
const RESET_CONFIRM_MS := 3000

var main_tab := "equipment"
var stats_group := "base"
var stats_selected := "attack"
var skills_selected := ""
var skills_slot := 0
var growth_subtab := "talents"
var talent_selected := ""
var title_selected := ""
var fashion_slot := "armor"
var fashion_choice := ""
var fashion_choice_set := false
var artifact_selected := ""
var reset_armed_until_ms := 0
var reset_armed := false
var _icon_cache: Dictionary = {}


func reset() -> void:
    main_tab = "equipment"
    stats_group = "base"
    stats_selected = "attack"
    skills_selected = ""
    skills_slot = 0
    growth_subtab = "talents"
    talent_selected = ""
    title_selected = ""
    fashion_slot = "armor"
    fashion_choice = ""
    fashion_choice_set = false
    artifact_selected = ""
    reset_armed = false
    reset_armed_until_ms = 0


func tick(now: int) -> bool:
    if reset_armed and now >= reset_armed_until_ms:
        reset_armed = false
        reset_armed_until_ms = 0
        return true
    return false


# --- catalog and state readers ------------------------------------------------

func _catalog(bag) -> Dictionary:
    var raw: Variant = bag.get("character_catalog")
    return raw if raw is Dictionary else {}


func _rules(bag) -> Dictionary:
    var raw: Variant = _catalog(bag).get("rules", {})
    return raw if raw is Dictionary else {}


func _growth(bag) -> Dictionary:
    var raw: Variant = bag.call("_growth")
    return raw if raw is Dictionary else {}


func _stats(bag) -> Dictionary:
    var raw: Variant = _growth(bag).get("stats", {})
    if raw is Dictionary and not (raw as Dictionary).is_empty():
        return raw
    var fallback := {}
    var growth := _growth(bag)
    fallback["attack"] = int(growth.get("attack", 0))
    fallback["defense"] = int(growth.get("defense", 0))
    fallback["max_hp"] = int(growth.get("max_hp", 0))
    if int(growth.get("max_mp", 0)) > 0:
        fallback["max_mp"] = int(growth.get("max_mp", 0))
    return fallback


func _breakdown(bag) -> Dictionary:
    var raw: Variant = _growth(bag).get("breakdown", {})
    return raw if raw is Dictionary else {}


func _appearance(bag) -> Dictionary:
    var raw: Variant = _growth(bag).get("appearance", {})
    return raw if raw is Dictionary else {}


func _icon_texture(name: String) -> Texture2D:
    if name.is_empty():
        return null
    if _icon_cache.has(name):
        return _icon_cache[name] as Texture2D
    var path := "res://combat/icons/character/%s.svg" % name
    var texture: Texture2D = null
    if ResourceLoader.exists(path):
        var loaded: Resource = load(path)
        if loaded is Texture2D:
            texture = loaded as Texture2D
    _icon_cache[name] = texture
    return texture


func _draw_char_icon(bag, name: String, rect: Rect2, tint := Color.WHITE) -> bool:
    var texture := _icon_texture(name)
    if texture == null:
        return false
    bag.draw_texture_rect(texture, rect, false, tint)
    return true


func _groups(bag) -> Array:
    var raw: Variant = _catalog(bag).get("groups", [])
    if raw is Array and not (raw as Array).is_empty():
        return raw
    return [
        {"key": "base", "label": "基础", "subtitle": "生命、魔法与攻防根基"},
        {"key": "offense", "label": "攻击", "subtitle": "暴击、攻速与战技伤害"},
        {"key": "survival", "label": "生存", "subtitle": "减伤、吸取与机动回复"},
        {"key": "special", "label": "特殊", "subtitle": "冷却效率与经验收益"},
        {"key": "elements", "label": "元素", "subtitle": "火焰、冰霜、暗影与抗性"},
        {"key": "versus", "label": "对抗", "subtitle": "对怪物与对玩家的增减伤"},
    ]


func _stat_defs(bag) -> Array:
    var raw: Variant = _catalog(bag).get("stats", [])
    return raw if raw is Array else []


func _stat_def(bag, key: String) -> Dictionary:
    for entry in _stat_defs(bag):
        if entry is Dictionary and String((entry as Dictionary).get("key", "")) == key:
            return entry
    return {"key": key, "label": key, "format": "int", "description": "", "effective_hint": ""}


func _group_stats(bag, group_key: String) -> Array:
    var out: Array = []
    for entry in _stat_defs(bag):
        if entry is Dictionary and String((entry as Dictionary).get("group", "")) == group_key:
            out.append(entry)
    return out


func _stat_value(bag, key: String) -> float:
    var stats := _stats(bag)
    if key == "damage_reduction":
        var defense := int(stats.get("defense", 0))
        return 100.0 * float(defense) / float(100 + defense) if defense > 0 else 0.0
    return float(int(stats.get(key, 0)))


func _format_stat(def: Dictionary, value: float) -> String:
    var key := String(def.get("key", ""))
    if key == "damage_reduction":
        return "%.1f%%" % value
    var format := String(def.get("format", "int"))
    if format == "percent":
        return "%d%%" % int(round(value))
    if format == "percent1":
        return "%.1f%%" % value
    return str(int(round(value)))


func _stat_label(bag, key: String) -> String:
    return String(_stat_def(bag, key).get("label", key))


func _source_summary(bag, key: String) -> String:
    if key == "damage_reduction":
        var defense := int(_stats(bag).get("defense", 0))
        return "由防御 %d 推导" % defense
    var sources: Variant = _breakdown(bag).get(key, {})
    if not sources is Dictionary or (sources as Dictionary).is_empty():
        return "无加成来源"
    var parts: Array[String] = []
    for source in SOURCE_ORDER:
        var value := int((sources as Dictionary).get(source, 0))
        if value != 0:
            var sign_text := "+%d" % value if value > 0 else str(value)
            parts.append("%s %s" % [String(SOURCE_LABELS.get(source, source)), sign_text])
    return " · ".join(parts) if not parts.is_empty() else "无加成来源"


func _buff_def(bag, buff_id: String) -> Dictionary:
    var buffs: Variant = _catalog(bag).get("buffs", {})
    if buffs is Dictionary and (buffs as Dictionary).get(buff_id) is Dictionary:
        return (buffs as Dictionary)[buff_id]
    return {}


func _title_defs(bag) -> Array:
    var raw: Variant = _catalog(bag).get("titles", [])
    return raw if raw is Array else []


func _title_def(bag, title_id: String) -> Dictionary:
    for entry in _title_defs(bag):
        if entry is Dictionary and String((entry as Dictionary).get("id", "")) == title_id:
            return entry
    return {}


func _title_name(bag, title_id: String) -> String:
    if title_id.is_empty():
        return ""
    var def := _title_def(bag, title_id)
    return String(def.get("display_name", title_id))


func _guild_def(bag, guild_id: String) -> Dictionary:
    var raw: Variant = _catalog(bag).get("guilds", {})
    if raw is Dictionary and (raw as Dictionary).get(guild_id) is Dictionary:
        return (raw as Dictionary)[guild_id]
    return {}


func _guild_ids(bag) -> Array[String]:
    var ids: Array[String] = []
    var raw: Variant = _catalog(bag).get("guilds", {})
    if raw is Dictionary:
        for key: Variant in (raw as Dictionary).keys():
            ids.append(String(key))
    ids.sort()
    return ids


func _skill_defs(bag) -> Dictionary:
    var raw: Variant = _catalog(bag).get("skills", {})
    return raw if raw is Dictionary else {}


func _skill_def(bag, skill_id: String) -> Dictionary:
    var raw: Variant = _skill_defs(bag).get(skill_id, {})
    return raw if raw is Dictionary else {}


func _skill_ids(bag) -> Array[String]:
    var ids: Array[String] = []
    for key: Variant in _skill_defs(bag).keys():
        ids.append(String(key))
    ids.sort_custom(func(a: String, b: String) -> bool:
        var da := _skill_def(bag, a)
        var db := _skill_def(bag, b)
        var ka := 0 if String(da.get("kind", "active")) == "active" else 1
        var kb := 0 if String(db.get("kind", "active")) == "active" else 1
        if ka != kb:
            return ka < kb
        var la := int(da.get("level_req", 1))
        var lb := int(db.get("level_req", 1))
        if la != lb:
            return la < lb
        return a < b)
    return ids


func _talents(bag) -> Dictionary:
    var raw: Variant = _catalog(bag).get("talents", {})
    return raw if raw is Dictionary else {}


func _talent_branches(bag) -> Array:
    var raw: Variant = _talents(bag).get("branches", [])
    if raw is Array:
        return raw
    var fallback: Array = []
    var nodes: Variant = _talents(bag).get("nodes", [])
    if nodes is Array:
        for node in nodes:
            if node is Dictionary:
                var branch_id := String((node as Dictionary).get("branch", ""))
                var exists := false
                for b in fallback:
                    if String((b as Dictionary).get("id", "")) == branch_id:
                        exists = true
                if not exists and not branch_id.is_empty():
                    fallback.append({"id": branch_id, "display_name": branch_id})
    return fallback


func _talent_nodes(bag) -> Array:
    var raw: Variant = _talents(bag).get("nodes", [])
    if raw is Array:
        return raw
    if raw is Dictionary:
        var out: Array = []
        for key: Variant in (raw as Dictionary).keys():
            if (raw as Dictionary)[key] is Dictionary:
                var node: Dictionary = (raw as Dictionary)[key]
                if not node.has("id"):
                    node["id"] = String(key)
                out.append(node)
        return out
    return []


func _talent_node(bag, talent_id: String) -> Dictionary:
    for node in _talent_nodes(bag):
        if node is Dictionary and String((node as Dictionary).get("id", "")) == talent_id:
            return node
    return {}


func _branch_nodes(bag, branch_id: String) -> Array:
    var out: Array = []
    for node in _talent_nodes(bag):
        if node is Dictionary and String((node as Dictionary).get("branch", "")) == branch_id:
            out.append(node)
    out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
        if int(a.get("tier", 0)) != int(b.get("tier", 0)):
            return int(a.get("tier", 0)) < int(b.get("tier", 0))
        return String(a.get("id", "")) < String(b.get("id", "")))
    return out


func _artifact_defs(bag) -> Array:
    var raw: Variant = _catalog(bag).get("artifacts", {})
    var out: Array = []
    if raw is Dictionary:
        for key: Variant in (raw as Dictionary).keys():
            if (raw as Dictionary)[key] is Dictionary:
                var def: Dictionary = (raw as Dictionary)[key]
                var copy := def.duplicate(true)
                copy["id"] = String(key)
                out.append(copy)
    out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
        return String(a.get("id", "")) < String(b.get("id", "")))
    return out


func _owned_defs(bag) -> Array:
    var out: Array = []
    var seen: Dictionary = {}
    var raw_bag: Variant = bag.call("_bag")
    if raw_bag is Array:
        for entry in raw_bag:
            if entry is Dictionary:
                var item_id := String((entry as Dictionary).get("item", ""))
                if item_id.is_empty() or seen.has(item_id):
                    continue
                seen[item_id] = true
                var def: Dictionary = bag.call("_def_by_id", item_id)
                if not def.is_empty():
                    var copy := def.duplicate(true)
                    copy["id"] = item_id
                    out.append(copy)
    return out


func _fashion_items(bag, slot: String) -> Array:
    var category := String(SLOT_CATEGORY.get(slot, ""))
    var out: Array = []
    for def in _owned_defs(bag):
        if def is Dictionary and String((def as Dictionary).get("slot", "")) == category:
            out.append(def)
    var ranks := {"common": 0, "rare": 1, "epic": 2}
    out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
        var ra := int(ranks.get(String(a.get("rarity", "common")), 0))
        var rb := int(ranks.get(String(b.get("rarity", "common")), 0))
        if ra != rb:
            return ra > rb
        return String(a.get("display_name", "")) < String(b.get("display_name", "")))
    return out


func _equipped_def_name(bag, slot: String) -> String:
    var equipment: Variant = bag.call("_equipment_map")
    if not equipment is Dictionary:
        return ""
    var instance := String((equipment as Dictionary).get(slot, ""))
    if instance.is_empty():
        return ""
    var entry: Dictionary = bag.call("_entry_by_id", instance)
    var def: Dictionary = bag.call("_item_def", entry)
    return String(def.get("display_name", ""))


func _growth_bar(bag, rect: Rect2, ratio: float, fill: Color, scale: float) -> void:
    bag.draw_rect(rect, Color("#1a1a20"))
    var clamped := clampf(ratio, 0.0, 1.0)
    if clamped > 0.0:
        bag.draw_rect(Rect2(rect.position, Vector2(rect.size.x * clamped, rect.size.y)), fill)
    bag.draw_rect(rect, UI.alpha(UI.BRASS, 0.45), false, maxf(1.0, scale))


func _wrap_units(text: String, max_units: int) -> Array[String]:
    var lines: Array[String] = []
    var current := ""
    var units := 0
    for index in text.length():
        var ch := text.substr(index, 1)
        var cost := 2 if ch.unicode_at(0) > 0x2e7f else 1
        if index > 0 and ch == "\n":
            lines.append(current)
            current = ""
            units = 0
            continue
        if units + cost > max_units and not current.is_empty():
            lines.append(current)
            current = ""
            units = 0
        current += ch
        units += cost
    if not current.is_empty() or lines.is_empty():
        lines.append(current)
    return lines


func _stat_change_text(bag, bonuses: Dictionary, sign_prefix := "") -> String:
    var parts: Array[String] = []
    var keys: Array[String] = []
    for key: Variant in bonuses.keys():
        keys.append(String(key))
    keys.sort()
    # Keep catalog order where available for stable, readable summaries.
    var ordered: Array[String] = []
    for def in _stat_defs(bag):
        if def is Dictionary and bonuses.has(String((def as Dictionary).get("key", ""))):
            ordered.append(String((def as Dictionary).get("key", "")))
    for key in keys:
        if not ordered.has(key):
            ordered.append(key)
    for key in ordered:
        var value := int(bonuses.get(key, 0))
        if value == 0:
            continue
        var def := _stat_def(bag, key)
        var format := String(def.get("format", "int"))
        var signed_value := "%s%d" % [sign_prefix, value] if value > 0 else str(value)
        if format == "percent" or format == "percent1" or key == "damage_reduction":
            parts.append("%s %s%%" % [String(def.get("label", key)), signed_value])
        else:
            parts.append("%s %s" % [String(def.get("label", key)), signed_value])
    return " · ".join(parts)


func _growth_quickbar(bag) -> Array:
    var raw: Variant = _growth(bag).get("quickbar", [])
    var out: Array = []
    for index in 4:
        out.append(String((raw as Array)[index]) if raw is Array and index < (raw as Array).size() else "")
    return out


func _skill_cds(bag) -> Dictionary:
    var state: Dictionary = bag.get("self_state")
    var raw: Variant = state.get("skill_cds", {})
    return raw if raw is Dictionary else {}


func _buffs(bag) -> Array:
    var state: Dictionary = bag.get("self_state")
    var raw: Variant = state.get("buffs", [])
    return raw if raw is Array else []


# --- layout -------------------------------------------------------------------

func extend_layout(bag, rects: Dictionary) -> void:
    var origin: Vector2 = bag.get("_layout_origin")
    var scale: float = float(bag.get("_layout_scale"))
    var local := func(x: float, y: float, width: float, height: float) -> Rect2:
        return Rect2(origin + Vector2(x, y) * scale, Vector2(width, height) * scale)
    var main_tabs: Array[Rect2] = []
    for index in MAIN_TABS.size():
        main_tabs.append(local.call(72.0 + index * 62.0, 6.0, 58.0, 30.0))
    rects["main_tabs"] = main_tabs
    match main_tab:
        "status":
            var guild_buttons: Array[Dictionary] = []
            var guild_ids := _guild_ids(bag)
            var current_guild := String(_growth(bag).get("guild", ""))
            for index in guild_ids.size():
                var gid := guild_ids[index]
                guild_buttons.append({
                    "guild_id": gid,
                    "row": local.call(298.0, 238.0 + index * 54.0, 290.0, 48.0),
                    "button": local.call(532.0, 250.0 + index * 54.0, 54.0, 26.0),
                    "action": "leave" if gid == current_guild else "join",
                })
            rects["status_guild_buttons"] = guild_buttons
            rects["status_pk_peace"] = local.call(618.0, 252.0, 142.0, 34.0)
            rects["status_pk_free"] = local.call(770.0, 252.0, 142.0, 34.0)
        "stats":
            var groups: Array = _groups(bag)
            var group_rects: Array[Rect2] = []
            for index in groups.size():
                group_rects.append(local.call(18.0, 88.0 + index * 68.0, 138.0, 58.0))
            rects["stats_groups"] = group_rects
            var rows: Array[Rect2] = []
            var group_stats := _group_stats(bag, stats_group)
            for index in group_stats.size():
                rows.append(local.call(180.0, 96.0 + index * 50.0, 344.0, 44.0))
            rects["stats_rows"] = rows
        "skills":
            var quick_slots: Array[Rect2] = []
            for index in 4:
                quick_slots.append(local.call(24.0 + index * 104.0, 90.0, 96.0, 78.0))
            rects["skill_quick_slots"] = quick_slots
            var skill_rows: Array[Rect2] = []
            var ids := _skill_ids(bag)
            for index in ids.size():
                var col := index % 2
                var row_index := index / 2
                skill_rows.append(local.call(18.0 + col * 224.0, 228.0 + row_index * 40.0, 220.0, 36.0))
            rects["skill_rows"] = skill_rows
            var assign_rects: Array[Rect2] = []
            for index in 4:
                assign_rects.append(local.call(494.0 + index * 100.0, 424.0, 92.0, 30.0))
            rects["skill_assign_slots"] = assign_rects
            rects["skill_learn"] = local.call(494.0, 466.0, 196.0, 32.0)
            rects["skill_upgrade"] = local.call(494.0, 466.0, 196.0, 32.0)
            rects["skill_clear"] = local.call(702.0, 466.0, 108.0, 32.0)
        "growth":
            var growth_tabs: Array[Rect2] = []
            for index in GROWTH_TABS.size():
                growth_tabs.append(local.call(12.0 + index * 118.0, 48.0, 112.0, 32.0))
            rects["growth_tabs"] = growth_tabs
            match growth_subtab:
                "talents":
                    var branch_rects: Array[Rect2] = []
                    var branches := _talent_branches(bag)
                    for index in branches.size():
                        branch_rects.append(local.call(12.0 + index * 224.0, 88.0, 216.0, 420.0))
                    rects["talent_branches"] = branch_rects
                    var cards: Array[Dictionary] = []
                    for b_index in branches.size():
                        var branch_id := String((branches[b_index] as Dictionary).get("id", ""))
                        var nodes := _branch_nodes(bag, branch_id)
                        for n_index in nodes.size():
                            cards.append({
                                "id": String((nodes[n_index] as Dictionary).get("id", "")),
                                "rect": local.call(20.0 + b_index * 224.0, 140.0 + n_index * 116.0, 200.0, 106.0),
                            })
                    rects["talent_cards"] = cards
                    rects["talent_learn"] = local.call(696.0, 420.0, 216.0, 34.0)
                    rects["talent_reset"] = local.call(696.0, 462.0, 216.0, 34.0)
                "titles":
                    var title_rows: Array[Dictionary] = []
                    var titles := _title_defs(bag)
                    for index in titles.size():
                        var def: Dictionary = titles[index]
                        title_rows.append({
                            "id": String(def.get("id", "")),
                            "rect": local.call(18.0, 136.0 + index * 58.0, 396.0, 52.0),
                        })
                    rects["title_rows"] = title_rows
                    rects["title_equip"] = local.call(448.0, 456.0, 460.0, 36.0)
                "fashion":
                    var slot_rects: Array[Dictionary] = []
                    for index in SLOT_ORDER.size():
                        slot_rects.append({
                            "slot": SLOT_ORDER[index],
                            "rect": local.call(22.0, 130.0 + index * 33.0, 200.0, 29.0),
                        })
                    rects["fashion_slots"] = slot_rects
                    var item_rects: Array[Dictionary] = []
                    item_rects.append({"item": "", "rect": local.call(250.0, 132.0, 316.0, 38.0)})
                    var defs := _fashion_items(bag, fashion_slot)
                    for index in defs.size():
                        item_rects.append({
                            "item": String((defs[index] as Dictionary).get("id", "")),
                            "rect": local.call(250.0, 176.0 + index * 42.0, 316.0, 38.0),
                        })
                    rects["fashion_items"] = item_rects
                    rects["fashion_preview_inner"] = local.call(604.0, 128.0, 304.0, 190.0)
                    rects["fashion_toggle"] = local.call(604.0, 344.0, 300.0, 32.0)
                    rects["fashion_apply"] = local.call(604.0, 386.0, 300.0, 32.0)
                    rects["fashion_clear"] = local.call(604.0, 428.0, 300.0, 32.0)
                "artifact":
                    var artifact_rows: Array[Dictionary] = []
                    var artifacts := _artifact_defs(bag)
                    for index in artifacts.size():
                        artifact_rows.append({
                            "id": String((artifacts[index] as Dictionary).get("id", "")),
                            "rect": local.call(24.0, 126.0 + index * 108.0, 452.0, 96.0),
                        })
                    rects["artifact_rows"] = artifact_rows
                    rects["artifact_toggle"] = local.call(632.0, 448.0, 240.0, 42.0)
    # Keep the selected values inside valid catalog entries.
    var groups := _groups(bag)
    var group_valid := false
    for g in groups:
        if String((g as Dictionary).get("key", "")) == stats_group:
            group_valid = true
    if not group_valid and not groups.is_empty():
        stats_group = String((groups[0] as Dictionary).get("key", "base"))
    if stats_selected.is_empty() or _stat_defs(bag).is_empty():
        var group_list := _group_stats(bag, stats_group)
        if not group_list.is_empty():
            stats_selected = String((group_list[0] as Dictionary).get("key", "attack"))
    if skills_selected.is_empty():
        var ids := _skill_ids(bag)
        if not ids.is_empty():
            var learned_raw: Variant = _growth(bag).get("skills", {})
            if learned_raw is Dictionary:
                for id in ids:
                    if int((learned_raw as Dictionary).get(id, 0)) > 0:
                        skills_selected = id
                        break
            if skills_selected.is_empty():
                skills_selected = ids[0]
    if talent_selected.is_empty():
        var nodes := _talent_nodes(bag)
        if not nodes.is_empty():
            talent_selected = String((nodes[0] as Dictionary).get("id", ""))
    if title_selected.is_empty():
        var titles := _title_defs(bag)
        if not titles.is_empty():
            title_selected = String((titles[0] as Dictionary).get("id", ""))
    if artifact_selected.is_empty():
        var artifacts := _artifact_defs(bag)
        if not artifacts.is_empty():
            artifact_selected = String((artifacts[0] as Dictionary).get("id", ""))


func preview_rect(bag, rects: Dictionary) -> Rect2:
    if main_tab == "equipment" or main_tab == "status":
        return rects["preview_inner"]
    if main_tab == "growth" and growth_subtab == "fashion" and rects.has("fashion_preview_inner"):
        return rects["fashion_preview_inner"]
    return Rect2()


func preview_visible() -> bool:
    return main_tab == "equipment" or main_tab == "status" or (main_tab == "growth" and growth_subtab == "fashion")


# --- shared header ------------------------------------------------------------

func draw_header(bag, rects: Dictionary, scale: float) -> void:
    var origin_x: float = bag.get("_layout_origin").x
    var origin_y: float = bag.get("_layout_origin").y
    UI.text(bag, bag.call("_fs", 16), Vector2(origin_x + 16.0 * scale, origin_y + 29.0 * scale),
        "角 色", UI.PAPER, HORIZONTAL_ALIGNMENT_LEFT, -1, true)
    var tabs: Array = rects["main_tabs"]
    for index in tabs.size():
        var tab_rect: Rect2 = tabs[index]
        var key := String(MAIN_TABS[index][0])
        var active := key == main_tab
        UI.plate(bag, tab_rect, Color("#33281a") if active else Color("#13141a"),
            UI.GOLD if active else Color("#3c353a"), 5, 1, false)
        var icon_name := String(MAIN_TABS[index][2])
        if not _draw_char_icon(bag, icon_name, Rect2(tab_rect.position + Vector2(5, 5) * scale, Vector2(20, 20) * scale),
                Color.WHITE if active else UI.alpha(UI.ASH, 0.75)):
            UI.glyph(bag, "badge", Rect2(tab_rect.position + Vector2(5, 5) * scale, Vector2(20, 20) * scale),
                UI.GOLD if active else UI.MUTED)
        UI.text(bag, bag.call("_fs", 11),
            tab_rect.position + Vector2(27.0 * scale, 20.0 * scale), String(MAIN_TABS[index][1]),
            UI.GOLD if active else UI.ASH, HORIZONTAL_ALIGNMENT_LEFT, 28.0 * scale, active)
    var rules_currencies: Array = bag.get("rules_currencies")
    var currency_count := rules_currencies.size()
    if currency_count > 0:
        var available := 196.0
        var gap := 6.0
        var chip_width := floorf((available - gap * float(currency_count - 1)) / float(currency_count))
        for index in currency_count:
            var currency_def: Dictionary = {}
            if rules_currencies[index] is Dictionary:
                currency_def = rules_currencies[index]
            var chip_rect := Rect2(Vector2(origin_x + (384.0 + index * (chip_width + gap)) * scale, origin_y + 8.0 * scale),
                Vector2(chip_width, 26.0) * scale)
            UI.plate(bag, chip_rect, Color("#0f1016"), Color("#343038"), 5, 1, false)
            var currency_id := String(currency_def.get("id", ""))
            var icon_name := String(currency_def.get("icon", ""))
            if icon_name.is_empty():
                icon_name = "coin_gold" if currency_id == "gold" else "coin_moon"
            var coin_rect := Rect2(chip_rect.position + Vector2(4.0, 5.0) * scale, Vector2(16.0, 16.0) * scale)
            if not UI.item_icon(bag, icon_name, coin_rect):
                UI.glyph(bag, "diamond", coin_rect, UI.GOLD)
            UI.text(bag, bag.call("_fs", 8), chip_rect.position + Vector2(23.0, 11.0) * scale,
                String(currency_def.get("display_name", currency_id)), UI.MUTED)
            UI.text(bag, bag.call("_fs", 11), chip_rect.position + Vector2(4.0, 21.0) * scale,
                str(int(bag.call("_currency", currency_id))), UI.GOLD,
                HORIZONTAL_ALIGNMENT_RIGHT, chip_rect.size.x - 8.0 * scale, true)
    UI.plate(bag, rects["close"], Color("#1b1c22"), UI.alpha(UI.BRASS, 0.75), 6, 1, false)
    var close_rect: Rect2 = rects["close"]
    UI.text(bag, bag.call("_fs", 18), close_rect.position + Vector2(0.0, 22.0) * scale, "×",
        UI.ASH, HORIZONTAL_ALIGNMENT_CENTER, close_rect.size.x, true)


# --- tap handling -------------------------------------------------------------

func _play(bag, clip: String) -> void:
    bag.sound_requested.emit(clip)


func _learned_level(bag, skill_id: String) -> int:
    var raw: Variant = _growth(bag).get("skills", {})
    if raw is Dictionary:
        return int((raw as Dictionary).get(skill_id, 0))
    return 0


func _talent_rank(bag, talent_id: String) -> int:
    var raw: Variant = _growth(bag).get("talents", {})
    if raw is Dictionary:
        return int((raw as Dictionary).get(talent_id, 0))
    return 0


func _unlocked_titles(bag) -> Array:
    var raw: Variant = _growth(bag).get("titles", [])
    return raw if raw is Array else []


func _title_unlocked(bag, title_id: String) -> bool:
    return _unlocked_titles(bag).has(title_id)


func _quest_completed(bag, quest_id: String) -> bool:
    if quest_id.is_empty():
        return false
    var state: Variant = bag.get("self_state")
    if not state is Dictionary:
        return false
    var quest_map: Variant = (state as Dictionary).get("quest", {})
    if not quest_map is Dictionary:
        return false
    var record: Variant = (quest_map as Dictionary).get("quests", quest_map)
    if record is Dictionary and (record as Dictionary).get(quest_id) is Dictionary:
        return String(((record as Dictionary)[quest_id] as Dictionary).get("status", "")) == "completed"
    return false


func handle_tap(bag, point: Vector2, rects: Dictionary) -> bool:
    var tabs: Array = rects.get("main_tabs", [])
    for index in tabs.size():
        if (tabs[index] as Rect2).has_point(point):
            var next := String(MAIN_TABS[index][0])
            if next != main_tab:
                main_tab = next
                reset_armed = false
                _play(bag, "tap")
                var updated: Dictionary = bag.call("layout_rects")
                bag.call("_layout_preview")
                bag.call("_sync_preview", true)
                bag.call("_character_panel_changed")
            else:
                _play(bag, "tap")
            bag.queue_redraw()
            return true
    match main_tab:
        "equipment":
            return false
        "status":
            for entry in rects.get("status_guild_buttons", []):
                var button_rect: Rect2 = entry["button"]
                if button_rect.has_point(point):
                    _play(bag, "tap")
                    if String(entry["action"]) == "leave":
                        bag.guild_requested.emit("")
                    else:
                        bag.guild_requested.emit(String(entry["guild_id"]))
                    bag.queue_redraw()
                    return true
            if (rects["status_pk_peace"] as Rect2).has_point(point):
                _play(bag, "tap")
                bag.pk_requested.emit(false)
                bag.queue_redraw()
                return true
            if (rects["status_pk_free"] as Rect2).has_point(point):
                _play(bag, "tap")
                bag.pk_requested.emit(true)
                bag.queue_redraw()
                return true
            return true
        "stats":
            var groups: Array = rects.get("stats_groups", [])
            var group_defs := _groups(bag)
            for index in groups.size():
                if (groups[index] as Rect2).has_point(point):
                    if index < group_defs.size():
                        stats_group = String((group_defs[index] as Dictionary).get("key", "base"))
                        var list := _group_stats(bag, stats_group)
                        if not list.is_empty():
                            stats_selected = String((list[0] as Dictionary).get("key", ""))
                        _play(bag, "tap")
                        bag.call("layout_rects")
                        bag.queue_redraw()
                    return true
            var rows: Array = rects.get("stats_rows", [])
            var stat_list := _group_stats(bag, stats_group)
            for index in rows.size():
                if (rows[index] as Rect2).has_point(point):
                    if index < stat_list.size():
                        stats_selected = String((stat_list[index] as Dictionary).get("key", ""))
                        _play(bag, "tap")
                        bag.queue_redraw()
                    return true
            return true
        "skills":
            var quick: Array = rects.get("skill_quick_slots", [])
            var bar := _growth_quickbar(bag)
            for index in quick.size():
                if (quick[index] as Rect2).has_point(point):
                    skills_slot = index
                    if index < bar.size() and not String(bar[index]).is_empty():
                        skills_selected = String(bar[index])
                    _play(bag, "tap")
                    bag.queue_redraw()
                    return true
            var skill_rows: Array = rects.get("skill_rows", [])
            var ids := _skill_ids(bag)
            for index in skill_rows.size():
                if (skill_rows[index] as Rect2).has_point(point):
                    if index < ids.size():
                        skills_selected = ids[index]
                        _play(bag, "tap")
                        bag.queue_redraw()
                    return true
            var assign_rects: Array = rects.get("skill_assign_slots", [])
            for index in assign_rects.size():
                if (assign_rects[index] as Rect2).has_point(point):
                    skills_slot = index
                    var selected_id := skills_selected
                    var def := _skill_def(bag, selected_id)
                    if selected_id.is_empty() or def.is_empty():
                        _play(bag, "cancel")
                        bag.show_toast("请先选择技能")
                        return true
                    if String(def.get("kind", "active")) != "active":
                        _play(bag, "cancel")
                        bag.show_toast(UI.denial_text("passive_skill"), UI.WARN)
                        return true
                    if _learned_level(bag, selected_id) < 1:
                        _play(bag, "cancel")
                        bag.show_toast(UI.denial_text("not_learned"), UI.WARN)
                        return true
                    _play(bag, "tap")
                    bag.assign_skill_requested.emit(str(index), selected_id)
                    bag.queue_redraw()
                    return true
            if (rects["skill_clear"] as Rect2).has_point(point):
                _play(bag, "tap")
                bag.assign_skill_requested.emit(str(skills_slot), "")
                bag.queue_redraw()
                return true
            if (rects["skill_learn"] as Rect2).has_point(point):
                var def := _skill_def(bag, skills_selected)
                if def.is_empty():
                    _play(bag, "cancel")
                    return true
                var level := _learned_level(bag, skills_selected)
                if level < 1:
                    _play(bag, "tap")
                    bag.learn_skill_requested.emit(skills_selected)
                elif String(def.get("effect", "damage")) == "toggle":
                    _play(bag, "tap")
                    bag.toggle_skill_requested.emit(skills_selected)
                elif level >= int(def.get("max_level", 1)):
                    _play(bag, "cancel")
                    bag.show_toast(UI.denial_text("max_level"), UI.WARN)
                else:
                    _play(bag, "tap")
                    bag.upgrade_skill_requested.emit(skills_selected)
                bag.queue_redraw()
                return true
            return true
        "growth":
            var growth_tabs: Array = rects.get("growth_tabs", [])
            for index in growth_tabs.size():
                if (growth_tabs[index] as Rect2).has_point(point):
                    growth_subtab = String(GROWTH_TABS[index][0])
                    reset_armed = false
                    _play(bag, "tap")
                    bag.call("layout_rects")
                    bag.call("_layout_preview")
                    bag.call("_sync_preview", true)
                    bag.call("_character_panel_changed")
                    bag.queue_redraw()
                    return true
            match growth_subtab:
                "talents":
                    for entry in rects.get("talent_cards", []):
                        if (entry["rect"] as Rect2).has_point(point):
                            talent_selected = String(entry["id"])
                            reset_armed = false
                            _play(bag, "tap")
                            bag.queue_redraw()
                            return true
                    if (rects["talent_learn"] as Rect2).has_point(point):
                        if talent_selected.is_empty():
                            _play(bag, "cancel")
                            return true
                        _play(bag, "tap")
                        bag.learn_talent_requested.emit(talent_selected)
                        bag.queue_redraw()
                        return true
                    if (rects["talent_reset"] as Rect2).has_point(point):
                        var now := Time.get_ticks_msec()
                        if reset_armed and now < reset_armed_until_ms:
                            reset_armed = false
                            reset_armed_until_ms = 0
                            _play(bag, "tap")
                            bag.reset_talent_requested.emit()
                        else:
                            reset_armed = true
                            reset_armed_until_ms = now + RESET_CONFIRM_MS
                            _play(bag, "tap")
                        bag.queue_redraw()
                        return true
                "titles":
                    for entry in rects.get("title_rows", []):
                        if (entry["rect"] as Rect2).has_point(point):
                            title_selected = String(entry["id"])
                            _play(bag, "tap")
                            bag.queue_redraw()
                            return true
                    if (rects["title_equip"] as Rect2).has_point(point):
                        if title_selected.is_empty():
                            _play(bag, "cancel")
                            return true
                        _play(bag, "tap")
                        bag.select_title_requested.emit(title_selected)
                        bag.queue_redraw()
                        return true
                "fashion":
                    for entry in rects.get("fashion_slots", []):
                        if (entry["rect"] as Rect2).has_point(point):
                            fashion_slot = String(entry["slot"])
                            fashion_choice = ""
                            fashion_choice_set = false
                            _play(bag, "tap")
                            bag.call("layout_rects")
                            bag.call("_sync_preview", true)
                            bag.queue_redraw()
                            return true
                    for entry in rects.get("fashion_items", []):
                        if (entry["rect"] as Rect2).has_point(point):
                            fashion_choice = String(entry["item"])
                            fashion_choice_set = true
                            _play(bag, "tap")
                            bag.call("_sync_preview", true)
                            bag.queue_redraw()
                            return true
                    if (rects["fashion_toggle"] as Rect2).has_point(point):
                        _play(bag, "tap")
                        bag.fashion_show_requested.emit(not bool(_growth(bag).get("fashion_show", true)))
                        bag.queue_redraw()
                        return true
                    if (rects["fashion_apply"] as Rect2).has_point(point):
                        if not fashion_choice_set:
                            _play(bag, "cancel")
                            bag.show_toast("请选择外观或恢复默认")
                            return true
                        _play(bag, "tap")
                        bag.fashion_requested.emit(fashion_slot, fashion_choice)
                        bag.queue_redraw()
                        return true
                    if (rects["fashion_clear"] as Rect2).has_point(point):
                        _play(bag, "tap")
                        bag.fashion_requested.emit(fashion_slot, "")
                        bag.queue_redraw()
                        return true
                "artifact":
                    for entry in rects.get("artifact_rows", []):
                        if (entry["rect"] as Rect2).has_point(point):
                            artifact_selected = String(entry["id"])
                            _play(bag, "tap")
                            bag.queue_redraw()
                            return true
                    if (rects["artifact_toggle"] as Rect2).has_point(point):
                        if artifact_selected.is_empty():
                            _play(bag, "cancel")
                            return true
                        var equipped := String(_growth(bag).get("artifact", ""))
                        _play(bag, "tap")
                        bag.artifact_requested.emit("" if equipped == artifact_selected else artifact_selected)
                        bag.queue_redraw()
                        return true
            return true
    return false


# --- page dispatch ------------------------------------------------------------

func draw_page(bag, rects: Dictionary, scale: float, now: int) -> void:
    draw_header(bag, rects, scale)
    match main_tab:
        "status":
            _draw_status(bag, rects, scale, now)
        "stats":
            _draw_stats(bag, rects, scale)
        "skills":
            _draw_skills(bag, rects, scale, now)
        "growth":
            _draw_growth(bag, rects, scale, now)


# --- status page --------------------------------------------------------------

func _draw_status(bag, rects: Dictionary, scale: float, now: int) -> void:
    var growth := _growth(bag)
    var state: Dictionary = bag.get("self_state")
    var rules := _rules(bag)
    var level := int(growth.get("level", 1))
    var xp := int(growth.get("xp", 0))
    var xp_next := int(growth.get("xp_next", 0))
    var stats := _stats(bag)
    var max_hp := int(state.get("max_hp", stats.get("max_hp", growth.get("max_hp", 0))))
    var hp := int(state.get("hp", max_hp))
    var max_mp := int(state.get("max_mp", growth.get("max_mp", 0)))
    var mp := int(state.get("mp", max_mp if max_mp > 0 else 0))
    var title_id := String(growth.get("title", ""))
    var title_name := _title_name(bag, title_id)
    var guild_id := String(growth.get("guild", ""))
    var guild_name := String(_guild_def(bag, guild_id).get("display_name", "未加入行会"))
    var pk_mode := String(growth.get("pk_mode", "peace"))
    var pk_value := int(growth.get("pk_value", 0))

    var left := Rect2(bag.call("_pt", 12.0, 48.0), Vector2(264.0, 464.0) * scale)
    UI.plate(bag, left, Color("#100f16"), Color("#55422f"), 6, 1, false)
    var preview_rect: Rect2 = rects["preview_inner"]
    bag.draw_rect(preview_rect, Color("#151922"))
    # Left card below the shared 3D viewport.
    var lx := left.position.x + 14.0 * scale
    UI.text(bag, bag.call("_fs", 16), Vector2(lx, left.position.y + 194.0 * scale),
        String(bag.get("character_name")), UI.PAPER, HORIZONTAL_ALIGNMENT_LEFT, 180.0 * scale, true)
    UI.text(bag, bag.call("_fs", 11), Vector2(lx, left.position.y + 194.0 * scale), "Lv.%d" % level,
        UI.GOLD, HORIZONTAL_ALIGNMENT_RIGHT, 238.0 * scale, true)
    UI.text(bag, bag.call("_fs", 10), Vector2(lx, left.position.y + 214.0 * scale),
        "称号 · %s" % (title_name if not title_name.is_empty() else "无"), UI.GOLD)
    UI.text(bag, bag.call("_fs", 10), Vector2(lx, left.position.y + 232.0 * scale),
        "行会 · %s" % guild_name, UI.ASH)
    UI.text(bag, bag.call("_fs", 9), Vector2(lx, left.position.y + 250.0 * scale),
        "PK · %s" % String(PK_MODE_LABELS.get(pk_mode, pk_mode)), UI.TEAL if pk_mode == "free" else UI.ASH)
    # Vitals gauges.
    var bar_x := lx
    var bar_w := 236.0 * scale
    var gauge_y := left.position.y + 264.0 * scale
    UI.text(bag, bag.call("_fs", 9), Vector2(bar_x, gauge_y + 9.0 * scale),
        "生命  %d / %d" % [hp, max_hp], UI.PAPER, HORIZONTAL_ALIGNMENT_LEFT, bar_w, true)
    _growth_bar(bag, Rect2(bar_x, gauge_y + 13.0 * scale, bar_w, 9.0 * scale),
        float(hp) / maxf(1.0, float(max_hp)), UI.RED, scale)
    gauge_y += 32.0 * scale
    UI.text(bag, bag.call("_fs", 9), Vector2(bar_x, gauge_y + 9.0 * scale),
        "魔法  %d / %d" % [mp, max_mp], UI.PAPER, HORIZONTAL_ALIGNMENT_LEFT, bar_w, true)
    _growth_bar(bag, Rect2(bar_x, gauge_y + 13.0 * scale, bar_w, 9.0 * scale),
        float(mp) / maxf(1.0, float(max_mp)) if max_mp > 0 else 0.0, UI.TEAL, scale)
    gauge_y += 32.0 * scale
    var xp_text := "经验  MAX" if xp_next <= 0 else "经验  %d / %d" % [xp, xp_next]
    UI.text(bag, bag.call("_fs", 9), Vector2(bar_x, gauge_y + 9.0 * scale), xp_text,
        UI.ASH, HORIZONTAL_ALIGNMENT_LEFT, bar_w, true)
    _growth_bar(bag, Rect2(bar_x, gauge_y + 13.0 * scale, bar_w, 9.0 * scale),
        float(xp) / maxf(1.0, float(xp_next)) if xp_next > 0 else 1.0, UI.GOLD, scale)
    # Compact combat summary.
    var summary_y := left.position.y + 398.0 * scale
    var attack := int(stats.get("attack", growth.get("attack", 0)))
    var defense := int(stats.get("defense", growth.get("defense", 0)))
    var reduction := _stat_value(bag, "damage_reduction")
    var cards := [
        ["攻击", str(attack), UI.GOLD], ["防御", str(defense), UI.RARE],
        ["减伤", "%.1f%%" % reduction, UI.GREEN], ["神器", "已装备" if not String(growth.get("artifact", "")).is_empty() else "未装备", UI.EPIC],
    ]
    for index in cards.size():
        var cx := lx + (index % 2) * 120.0 * scale
        var cy := summary_y + floori(index / 2.0) * 30.0 * scale
        UI.plate(bag, Rect2(cx, cy, 112.0 * scale, 24.0 * scale), Color("#18161f"), Color("#3c353a"), 4, 1, false)
        UI.text(bag, bag.call("_fs", 9), Vector2(cx + 8.0 * scale, cy + 16.0 * scale), String(cards[index][0]), UI.MUTED)
        UI.text(bag, bag.call("_fs", 10), Vector2(cx + 8.0 * scale, cy + 16.0 * scale), String(cards[index][1]),
            cards[index][2] as Color, HORIZONTAL_ALIGNMENT_RIGHT, 96.0 * scale, true)

    # Right: overview panel.
    var info_rect := Rect2(bag.call("_pt", 288.0, 48.0), Vector2(636.0, 148.0) * scale)
    UI.plate(bag, info_rect, Color("#100f16"), Color("#55422f"), 6, 1, false)
    UI.text(bag, bag.call("_fs", 11), info_rect.position + Vector2(14.0, 22.0) * scale, "角 色 概 览",
        UI.GOLD, HORIZONTAL_ALIGNMENT_LEFT, -1, true)
    UI.text(bag, bag.call("_fs", 9), info_rect.position + Vector2(0.0, 22.0) * scale,
        "数据由服务端权威同步", UI.MUTED, HORIZONTAL_ALIGNMENT_RIGHT, info_rect.size.x - 14.0 * scale)
    var info_rows := [
        ["姓名", String(bag.get("character_name"))],
        ["等级", "Lv.%d · 经验 %d/%d" % [level, xp, xp_next]],
        ["称号", title_name if not title_name.is_empty() else "无"],
        ["行会", guild_name],
        ["PK 状态", "%s · 纷争值 %d" % [String(PK_MODE_LABELS.get(pk_mode, pk_mode)), pk_value]],
        ["神器", String(_artifact_def(bag, String(growth.get("artifact", ""))).get("display_name", "未装备"))],
    ]
    for index in info_rows.size():
        var col := index % 2
        var row := int(index / 2)
        var ix := info_rect.position.x + (16.0 + col * 308.0) * scale
        var iy := info_rect.position.y + (46.0 + row * 28.0) * scale
        UI.text(bag, bag.call("_fs", 9), Vector2(ix, iy), String(info_rows[index][0]), UI.MUTED)
        UI.text(bag, bag.call("_fs", 10), Vector2(ix + 54.0 * scale, iy), String(info_rows[index][1]),
            UI.PAPER, HORIZONTAL_ALIGNMENT_LEFT, 240.0 * scale, true)
    # HP/MP/EXP horizontal summary inside info panel header area is already on left;
    # add quick resource chips on the lower right spare column.
    var chip_y := info_rect.position.y + 118.0 * scale
    var chips := [
        ["生命 %d/%d" % [hp, max_hp], UI.RED_LIGHT],
        ["魔法 %d/%d" % [mp, max_mp], UI.TEAL],
        ["经验 %s" % ("MAX" if xp_next <= 0 else "%d%%" % int(round(100.0 * float(xp) / maxf(1.0, float(xp_next))))), UI.GOLD],
    ]
    for index in chips.size():
        var chip := Rect2(info_rect.position.x + (16.0 + index * 206.0) * scale, chip_y, 196.0 * scale, 22.0 * scale)
        UI.plate(bag, chip, Color("#15161d"), UI.alpha(chips[index][1] as Color, 0.45), 4, 1, false)
        UI.text(bag, bag.call("_fs", 9), chip.position + Vector2(0.0, 15.0) * scale,
            String(chips[index][0]), chips[index][1] as Color, HORIZONTAL_ALIGNMENT_CENTER, chip.size.x, true)

    # Guild panel.
    var guild_rect := Rect2(bag.call("_pt", 288.0, 204.0), Vector2(310.0, 150.0) * scale)
    UI.plate(bag, guild_rect, Color("#100f16"), Color("#55422f"), 6, 1, false)
    UI.text(bag, bag.call("_fs", 11), guild_rect.position + Vector2(14.0, 22.0) * scale, "行 会",
        UI.GOLD, HORIZONTAL_ALIGNMENT_LEFT, -1, true)
    UI.text(bag, bag.call("_fs", 9), guild_rect.position + Vector2(0.0, 22.0) * scale,
        "营地内可加入或退出", UI.MUTED, HORIZONTAL_ALIGNMENT_RIGHT, guild_rect.size.x - 14.0 * scale)
    var guild_buttons: Array = rects.get("status_guild_buttons", [])
    for entry in guild_buttons:
        var gid := String(entry["guild_id"])
        var def := _guild_def(bag, gid)
        var row: Rect2 = entry["row"]
        var active := gid == guild_id
        UI.plate(bag, row, Color("#211d18") if active else Color("#15151b"),
            UI.GOLD if active else Color("#3c353a"), 5, 1, false)
        var icon_name := String(def.get("icon", ""))
        var icon_rect := Rect2(row.position + Vector2(8.0, 8.0) * scale, Vector2(30.0, 30.0) * scale)
        if not _draw_char_icon(bag, icon_name, icon_rect):
            UI.glyph(bag, "banner", icon_rect, UI.GOLD if active else UI.ASH)
        UI.text(bag, bag.call("_fs", 10), row.position + Vector2(46.0, 17.0) * scale,
            String(def.get("display_name", gid)), UI.GOLD if active else UI.PAPER,
            HORIZONTAL_ALIGNMENT_LEFT, 168.0 * scale, true)
        UI.text(bag, bag.call("_fs", 8), row.position + Vector2(46.0, 31.0) * scale,
            _fit_units(String(def.get("perk", def.get("motto", ""))), 28), UI.ASH,
            HORIZONTAL_ALIGNMENT_LEFT, 172.0 * scale)
        var button: Rect2 = entry["button"]
        var leaving := String(entry["action"]) == "leave"
        UI.plate(bag, button, Color("#4a2320") if leaving else Color("#27333f"),
            UI.RED_LIGHT if leaving else UI.RARE, 5, 1, false)
        UI.text(bag, bag.call("_fs", 9), button.position + Vector2(0.0, 17.0) * scale,
            "退出" if leaving else "加入", UI.PAPER, HORIZONTAL_ALIGNMENT_CENTER, button.size.x, true)

    # PK panel.
    var pk_rect := Rect2(bag.call("_pt", 606.0, 204.0), Vector2(318.0, 150.0) * scale)
    UI.plate(bag, pk_rect, Color("#100f16"), Color("#55422f"), 6, 1, false)
    UI.text(bag, bag.call("_fs", 11), pk_rect.position + Vector2(14.0, 22.0) * scale, "PK 状 态",
        UI.GOLD, HORIZONTAL_ALIGNMENT_LEFT, -1, true)
    UI.text(bag, bag.call("_fs", 9), pk_rect.position + Vector2(14.0, 48.0) * scale,
        "和平模式不可攻击玩家；纷争模式可在野外互相攻击。", UI.ASH,
        HORIZONTAL_ALIGNMENT_LEFT, pk_rect.size.x - 28.0 * scale)
    var peace_rect: Rect2 = rects["status_pk_peace"]
    var free_rect: Rect2 = rects["status_pk_free"]
    UI.plate(bag, peace_rect, Color("#27333f") if pk_mode == "peace" else Color("#18181e"),
        UI.RARE if pk_mode == "peace" else Color("#3c353a"), 5, 1, false)
    UI.text(bag, bag.call("_fs", 11), peace_rect.position + Vector2(0.0, 22.0) * scale, "和 平",
        UI.PAPER if pk_mode == "peace" else UI.ASH, HORIZONTAL_ALIGNMENT_CENTER, peace_rect.size.x, true)
    UI.plate(bag, free_rect, Color("#4a2320") if pk_mode == "free" else Color("#18181e"),
        UI.RED_LIGHT if pk_mode == "free" else Color("#3c353a"), 5, 1, false)
    UI.text(bag, bag.call("_fs", 11), free_rect.position + Vector2(0.0, 22.0) * scale, "纷 争",
        UI.PAPER if pk_mode == "free" else UI.ASH, HORIZONTAL_ALIGNMENT_CENTER, free_rect.size.x, true)
    var kill_value := int(rules.get("pk_kill_value", 10))
    var decay_ticks := int(rules.get("pk_decay_ticks", 1200))
    UI.text(bag, bag.call("_fs", 9), pk_rect.position + Vector2(14.0, 110.0) * scale,
        "纷争值 %d · 击杀 +%d" % [pk_value, kill_value], UI.GOLD, HORIZONTAL_ALIGNMENT_LEFT, -1, true)
    UI.text(bag, bag.call("_fs", 8), pk_rect.position + Vector2(14.0, 128.0) * scale,
        "每 %.0f 秒自然衰减 1 点，决斗击杀不计纷争值" % (float(decay_ticks) * 0.05), UI.MUTED,
        HORIZONTAL_ALIGNMENT_LEFT, pk_rect.size.x - 28.0 * scale)

    # Buffs panel.
    var buffs_rect := Rect2(bag.call("_pt", 288.0, 362.0), Vector2(636.0, 150.0) * scale)
    UI.plate(bag, buffs_rect, Color("#100f16"), Color("#55422f"), 6, 1, false)
    UI.text(bag, bag.call("_fs", 11), buffs_rect.position + Vector2(14.0, 22.0) * scale, "状 态 效 果",
        UI.GOLD, HORIZONTAL_ALIGNMENT_LEFT, -1, true)
    var buff_list := _buffs(bag)
    UI.text(bag, bag.call("_fs", 9), buffs_rect.position + Vector2(0.0, 22.0) * scale,
        "生效中 %d" % buff_list.size(), UI.MUTED, HORIZONTAL_ALIGNMENT_RIGHT, buffs_rect.size.x - 14.0 * scale)
    if buff_list.is_empty():
        UI.text(bag, bag.call("_fs", 10), buffs_rect.position + Vector2(0.0, 82.0) * scale,
            "当前无增益或减益效果", UI.MUTED, HORIZONTAL_ALIGNMENT_CENTER, buffs_rect.size.x)
    else:
        for index in mini(buff_list.size(), 4):
            var raw_entry: Variant = buff_list[index]
            if not raw_entry is Dictionary:
                continue
            var buff_id := String((raw_entry as Dictionary).get("id", ""))
            var remaining := int((raw_entry as Dictionary).get("remaining_ticks", 0))
            var def := _buff_def(bag, buff_id)
            var kind := String(def.get("kind", "buff"))
            var accent := UI.RED_LIGHT if kind == "debuff" else UI.TEAL
            var card := Rect2(buffs_rect.position + Vector2(14.0 + (index % 2) * 308.0, 32.0 + floori(index / 2.0) * 54.0) * scale,
                Vector2(296.0, 48.0) * scale)
            UI.plate(bag, card, Color("#19191f") if kind == "buff" else Color("#241619"), UI.alpha(accent, 0.65), 5, 1, false)
            var icon_rect := Rect2(card.position + Vector2(7.0, 8.0) * scale, Vector2(32.0, 32.0) * scale)
            if not _draw_char_icon(bag, String(def.get("icon", "")), icon_rect):
                UI.glyph(bag, "flare", icon_rect, accent)
            UI.text(bag, bag.call("_fs", 10), card.position + Vector2(46.0, 17.0) * scale,
                String(def.get("display_name", buff_id)), accent, HORIZONTAL_ALIGNMENT_LEFT, 160.0 * scale, true)
            UI.text(bag, bag.call("_fs", 9), card.position + Vector2(0.0, 17.0) * scale,
                "%.1fs" % (float(remaining) * 0.05), UI.GOLD, HORIZONTAL_ALIGNMENT_RIGHT, card.size.x - 8.0 * scale, true)
            UI.text(bag, bag.call("_fs", 8), card.position + Vector2(46.0, 34.0) * scale,
                _fit_units(String(def.get("description", "")), 42), UI.ASH,
                HORIZONTAL_ALIGNMENT_LEFT, 244.0 * scale)


func _fit_units(text: String, max_units: int) -> String:
    var units := 0
    for index in text.length():
        var ch := text.substr(index, 1)
        var cost := 2 if ch.unicode_at(0) > 0x2e7f else 1
        if units + cost > max_units:
            return text.substr(0, maxi(0, index - 1)) + "…"
        units += cost
    return text


# --- stats page ---------------------------------------------------------------

func _draw_stats(bag, rects: Dictionary, scale: float) -> void:
    var groups := _groups(bag)
    var left := Rect2(bag.call("_pt", 12.0, 48.0), Vector2(150.0, 460.0) * scale)
    UI.plate(bag, left, Color("#100f16"), Color("#55422f"), 6, 1, false)
    UI.text(bag, bag.call("_fs", 11), left.position + Vector2(12.0, 21.0) * scale, "属性分组",
        UI.GOLD, HORIZONTAL_ALIGNMENT_LEFT, -1, true)
    var group_rects: Array = rects["stats_groups"]
    for index in group_rects.size():
        if index >= groups.size():
            break
        var group: Dictionary = groups[index]
        var key := String(group.get("key", ""))
        var active := key == stats_group
        var rect: Rect2 = group_rects[index]
        UI.plate(bag, rect, Color("#2a2116") if active else Color("#14141a"),
            UI.GOLD if active else Color("#383239"), 5, 1, false)
        var glyph_rect := Rect2(rect.position + Vector2(8.0, 17.0) * scale, Vector2(22.0, 22.0) * scale)
        UI.glyph(bag, String(STAT_GLYPHS.get(key, "badge")), glyph_rect, UI.GOLD if active else UI.ASH)
        UI.text(bag, bag.call("_fs", 11), rect.position + Vector2(36.0, 23.0) * scale,
            String(group.get("label", key)), UI.GOLD if active else UI.PAPER,
            HORIZONTAL_ALIGNMENT_LEFT, 92.0 * scale, active)
        UI.text(bag, bag.call("_fs", 8), rect.position + Vector2(36.0, 39.0) * scale,
            "%d 项" % _group_stats(bag, key).size(), UI.MUTED)

    var list_rect := Rect2(bag.call("_pt", 174.0, 48.0), Vector2(360.0, 460.0) * scale)
    UI.plate(bag, list_rect, Color("#100f16"), Color("#55422f"), 6, 1, false)
    var group_label := stats_group
    var group_subtitle := ""
    for group in groups:
        if String((group as Dictionary).get("key", "")) == stats_group:
            group_label = String((group as Dictionary).get("label", stats_group))
            group_subtitle = String((group as Dictionary).get("subtitle", ""))
    UI.text(bag, bag.call("_fs", 12), list_rect.position + Vector2(14.0, 24.0) * scale,
        group_label, UI.GOLD, HORIZONTAL_ALIGNMENT_LEFT, -1, true)
    UI.text(bag, bag.call("_fs", 9), list_rect.position + Vector2(14.0, 40.0) * scale,
        group_subtitle, UI.MUTED, HORIZONTAL_ALIGNMENT_LEFT, list_rect.size.x - 28.0 * scale)
    var stat_list := _group_stats(bag, stats_group)
    var row_rects: Array = rects["stats_rows"]
    for index in row_rects.size():
        if index >= stat_list.size():
            break
        var def: Dictionary = stat_list[index]
        var key := String(def.get("key", ""))
        var selected := key == stats_selected
        var row: Rect2 = row_rects[index]
        UI.plate(bag, row, Color("#2c2a2f") if selected else Color("#16161c"),
            UI.PAPER if selected else Color("#343038"), 5, 1 if not selected else 2, false)
        if selected:
            bag.draw_rect(Rect2(row.position + Vector2(0.0, 6.0) * scale, Vector2(3.0, row.size.y - 12.0 * scale)),
                UI.GOLD)
        UI.text(bag, bag.call("_fs", 11), row.position + Vector2(14.0, 19.0) * scale,
            String(def.get("label", key)), UI.GOLD if selected else UI.PAPER,
            HORIZONTAL_ALIGNMENT_LEFT, 150.0 * scale, selected)
        UI.text(bag, bag.call("_fs", 8), row.position + Vector2(14.0, 34.0) * scale,
            _fit_units(_source_summary(bag, key), 42), UI.MUTED,
            HORIZONTAL_ALIGNMENT_LEFT, 250.0 * scale)
        UI.text(bag, bag.call("_fs", 14), row.position + Vector2(0.0, 27.0) * scale,
            _format_stat(def, _stat_value(bag, key)), UI.PAPER,
            HORIZONTAL_ALIGNMENT_RIGHT, row.size.x - 14.0 * scale, true)

    var detail := Rect2(bag.call("_pt", 546.0, 48.0), Vector2(378.0, 460.0) * scale)
    UI.plate(bag, detail, Color("#100f16"), Color("#55422f"), 6, 1, false)
    UI.text(bag, bag.call("_fs", 11), detail.position + Vector2(16.0, 24.0) * scale, "数 值 详 情",
        UI.GOLD, HORIZONTAL_ALIGNMENT_LEFT, -1, true)
    var def := _stat_def(bag, stats_selected)
    var value := _stat_value(bag, stats_selected)
    var dx := detail.position.x + 16.0 * scale
    var dw := detail.size.x - 32.0 * scale
    UI.text(bag, bag.call("_fs", 18), Vector2(dx, detail.position.y + 62.0 * scale),
        String(def.get("label", stats_selected)), UI.PAPER, HORIZONTAL_ALIGNMENT_LEFT, 200.0 * scale, true)
    UI.text(bag, bag.call("_fs", 24), Vector2(dx, detail.position.y + 62.0 * scale),
        _format_stat(def, value), UI.GOLD, HORIZONTAL_ALIGNMENT_RIGHT, dw, true)
    var desc_lines := _wrap_units(String(def.get("description", "")), 50)
    var line_y := detail.position.y + 88.0 * scale
    for line in desc_lines:
        UI.text(bag, bag.call("_fs", 10), Vector2(dx, line_y), line, UI.ASH)
        line_y += 16.0 * scale
    line_y += 8.0 * scale
    UI.text(bag, bag.call("_fs", 10), Vector2(dx, line_y), "实际生效", UI.GOLD, HORIZONTAL_ALIGNMENT_LEFT, -1, true)
    line_y += 18.0 * scale
    var effective_lines := _wrap_units(_effective_text(bag, stats_selected, value, def), 52)
    for line in effective_lines:
        UI.text(bag, bag.call("_fs", 9), Vector2(dx, line_y), line, UI.TEAL)
        line_y += 14.0 * scale
    line_y += 10.0 * scale
    UI.text(bag, bag.call("_fs", 10), Vector2(dx, line_y), "加成来源", UI.GOLD, HORIZONTAL_ALIGNMENT_LEFT, -1, true)
    line_y += 20.0 * scale
    if stats_selected == "damage_reduction":
        var defense := int(_stats(bag).get("defense", 0))
        UI.text(bag, bag.call("_fs", 10), Vector2(dx, line_y),
            "防御力 %d  →  100 / (100 + %d) = %.1f%%" % [defense, defense, value], UI.PAPER)
        line_y += 20.0 * scale
        UI.text(bag, bag.call("_fs", 9), Vector2(dx, line_y),
            "防御来源：" + _source_summary(bag, "defense"), UI.MUTED,
            HORIZONTAL_ALIGNMENT_LEFT, dw)
        line_y += 20.0 * scale
    else:
        var sources: Variant = _breakdown(bag).get(stats_selected, {})
        var any_source := false
        if sources is Dictionary:
            for source in SOURCE_ORDER:
                var amount := int((sources as Dictionary).get(source, 0))
                if amount == 0:
                    continue
                any_source = true
                UI.plate(bag, Rect2(dx, line_y - 12.0 * scale, dw, 20.0 * scale), Color("#16161d"), Color("#2f2b32"), 4, 1, false)
                UI.text(bag, bag.call("_fs", 9), Vector2(dx + 8.0 * scale, line_y + 2.0 * scale),
                    String(SOURCE_LABELS.get(source, source)), UI.ASH)
                var formatted := "%+d" % amount if amount > 0 else str(amount)
                UI.text(bag, bag.call("_fs", 10), Vector2(dx, line_y + 2.0 * scale), formatted,
                    UI.GREEN if amount > 0 else UI.RED_LIGHT, HORIZONTAL_ALIGNMENT_RIGHT, dw - 8.0 * scale, true)
                line_y += 24.0 * scale
                if line_y > detail.position.y + detail.size.y - 70.0 * scale:
                    break
        if not any_source:
            UI.text(bag, bag.call("_fs", 9), Vector2(dx, line_y), "暂无加成来源", UI.MUTED)
            line_y += 20.0 * scale
    var caps: Variant = _rules(bag).get("caps", {})
    if caps is Dictionary and (caps as Dictionary).has(stats_selected):
        UI.text(bag, bag.call("_fs", 9), Vector2(dx, detail.end.y - 18.0 * scale),
            "属性上限：%d%% · 超过上限按上限生效" % int((caps as Dictionary)[stats_selected]), UI.MUTED)


func _effective_text(bag, key: String, value: float, def: Dictionary) -> String:
    var hint := String(def.get("effective_hint", ""))
    match key:
        "damage_reduction":
            var defense := int(_stats(bag).get("defense", 0))
            return "当前防御 %d，实际减伤 %.1f%%；受到伤害最低为 1 点。" % [defense, value]
        "crit_rate":
            return "实际暴击率 %.0f%%（上限 100%%）；触发后按暴击伤害倍率结算。" % minf(value, 100.0)
        "crit_damage":
            return "暴击时造成 %.0f%% 伤害。" % value
        "attack_speed":
            return "普攻与施法后摇节奏加快：实际间隔倍率 %.2f（100 / (100 + 攻速)）。" % (100.0 / (100.0 + value))
        "skill_damage":
            return "主动伤害战技最终伤害提高 %.0f%%。" % value
        "cooldown_reduction":
            return "战技冷却缩短 %.0f%%：实际冷却倍率 %.2f（上限 60%%）。" % [value, 1.0 - value / 100.0]
        "life_steal":
            return "造成伤害的 %.0f%% 转化为自身生命（上限 50%%）。" % value
        "move_speed":
            return "实际移动速度倍率 %.2f（上限 +50%%，最低 -50%%）。" % (1.0 + value / 100.0)
        "mana_regen":
            return "每秒回复 %d 点魔法（基础 2 + 来源加成）。" % int(value)
        "xp_bonus":
            return "击杀与任务获得经验额外 +%.0f%%。" % value
        "pve_damage":
            return "对怪物造成的伤害 +%.0f%%。" % value
        "pve_reduction":
            return "受到怪物伤害 -%.0f%%（上限 75%%）。" % value
        "pvp_damage":
            return "对玩家造成的伤害 +%.0f%%。" % value
        "pvp_reduction":
            return "受到玩家伤害 -%.0f%%（上限 75%%）。" % value
        "fire_damage", "frost_damage", "shadow_damage":
            return "对应元素伤害 +%.0f%%。" % value
        "fire_resist", "frost_resist", "shadow_resist":
            return "受到对应元素伤害 -%.0f%%（上限 75%%）。" % value
    return hint if not hint.is_empty() else "按服务端公式参与结算。"


func _artifact_def(bag, artifact_id: String) -> Dictionary:
    for def in _artifact_defs(bag):
        if def is Dictionary and String((def as Dictionary).get("id", "")) == artifact_id:
            return def
    return {}


# --- skills page --------------------------------------------------------------

func _kind_label(kind: String) -> String:
    return "被动" if kind == "passive" else "主动"


func _skill_kind_label(def: Dictionary) -> String:
    if String(def.get("kind", "active")) != "active":
        return "被动"
    match String(def.get("effect", "damage")):
        "toggle":
            return "开关"
        "buff":
            return "增益"
        "imbue":
            return "附刃"
        "dash":
            return "冲撞"
    return "主动"


func _toggle_on(bag, skill_id: String) -> bool:
    var raw: Variant = _growth(bag).get("toggles", {})
    return raw is Dictionary and bool((raw as Dictionary).get(skill_id, false))


func _skill_pct_text(base: int, per_level: int, level: int, max_level: int) -> String:
    var current := base + maxi(0, level - 1) * per_level
    var text := "伤害倍率 %d%%" % current
    if level > 0 and level < max_level:
        text += " → 下一级 %d%%" % (current + per_level)
    elif level < 1 and max_level > 1:
        text += "（每级 +%d%%）" % per_level
    return text


func _skill_info_lines(bag, def: Dictionary, level: int) -> Array[String]:
    var lines: Array[String] = []
    var kind := String(def.get("kind", "active"))
    var max_level := maxi(1, int(def.get("max_level", 1)))
    if kind != "active":
        var bonuses: Variant = def.get("passive_bonus", {})
        if bonuses is Dictionary and not (bonuses as Dictionary).is_empty():
            lines.append("每级效果：" + _stat_change_text(bag, bonuses, "+"))
            if level > 0:
                var scaled := {}
                for key: Variant in (bonuses as Dictionary).keys():
                    scaled[key] = int((bonuses as Dictionary)[key]) * level
                lines.append("当前生效：" + _stat_change_text(bag, scaled, "+"))
            if level < max_level:
                lines.append("下一级：每级效果再 +1 层")
        var proc: Variant = def.get("proc", {})
        if proc is Dictionary and not (proc as Dictionary).is_empty():
            var chance_base := int(proc.get("chance_percent", 0))
            var chance_step := int(proc.get("chance_per_level", 0))
            var pct_base := int(proc.get("damage_percent", 0))
            var pct_step := int(proc.get("damage_per_level", 0))
            var chance := chance_base + maxi(0, level - 1) * chance_step
            var chance_text := "普攻命中时 %d%% 概率触发攻杀" % chance
            if level > 0 and level < max_level:
                chance_text += " → 下一级 %d%%" % (chance + chance_step)
            elif level < 1 and chance_step > 0:
                chance_text += "（每级 +%d%%）" % chance_step
            lines.append(chance_text)
            var pity := int((proc as Dictionary).get("pity_misses", 0))
            if pity > 0:
                lines.append("保底：连续 %d 次普攻未触发后，下次必触发" % pity)
            var pct := pct_base + maxi(0, level - 1) * pct_step
            var damage_text := "攻杀伤害 %d%% 攻击力" % pct
            if level > 0 and level < max_level:
                damage_text += " → 下一级 %d%%" % (pct + pct_step)
            elif level < 1 and pct_step > 0:
                damage_text += "（每级 +%d%%）" % pct_step
            lines.append(damage_text)
        return lines
    var effect := String(def.get("effect", "damage"))
    var attached := effect in ["damage", "imbue"]
    var cast_text := "随普攻同步出手" if attached else "施放 %.1fs" % (float(def.get("cast_ticks", 0)) * 0.05)
    var impact_text := "随普攻同步命中" if attached else "命中 %.1fs" % (float(def.get("impact_ticks", 0)) * 0.05)
    if effect == "toggle":
        lines.append("姿态开关 · 无消耗 · 随时可切换")
    else:
        lines.append("法力消耗 %d · 冷却 %.1fs · %s" % [
            int(def.get("mana_cost", 0)), float(def.get("cooldown_ticks", 0)) * 0.05, cast_text])
    match effect:
        "toggle", "buff":
            var self_buff := String(def.get("self_buff", ""))
            var buff_def := _buff_def(bag, self_buff)
            if not buff_def.is_empty():
                var buff_fx: Variant = buff_def.get("effects", {})
                if buff_fx is Dictionary and not (buff_fx as Dictionary).is_empty():
                    lines.append("状态效果：" + _stat_change_text(bag, buff_fx))
                lines.append("%s：%s" % [String(buff_def.get("display_name", self_buff)),
                    String(buff_def.get("description", ""))])
        "imbue":
            var self_buff := String(def.get("self_buff", ""))
            var buff_def := _buff_def(bag, self_buff)
            lines.append("%s · 附刃持续 %.1fs" % ["攻击命中时附刃" if attached else impact_text,
                float(buff_def.get("duration_ticks", 0)) * 0.05 if not buff_def.is_empty() else 0.0])
            var imbue_base := int(def.get("imbue_bonus_percent", 0))
            var imbue_step := int(def.get("imbue_bonus_per_level", 0))
            var imbue_pct := imbue_base + maxi(0, level - 1) * imbue_step
            var imbue_text := "下次命中追加 %d%% 火焰伤害" % imbue_pct
            if level > 0 and level < max_level:
                imbue_text += " → 下一级 %d%%" % (imbue_pct + imbue_step)
            elif level < 1 and imbue_step > 0:
                imbue_text += "（每级 +%d%%）" % imbue_step
            lines.append(imbue_text)
            lines.append("溅射 %d%% 伤害 · 半径 %.1fm" % [
                int(def.get("imbue_splash_percent", 0)), float(def.get("imbue_radius_m", 0.0))])
        "dash":
            lines.append("%s · 冲撞 %.1fm · 撞击半径 %.1fm" % [
                impact_text, float(def.get("dash_distance_m", 0.0)), float(def.get("dash_hit_radius_m", 0.0))])
            lines.append(_skill_pct_text(int(def.get("damage_percent", 0)),
                int(def.get("damage_per_level", 0)), level, max_level))
            var target_buff := String(def.get("target_buff", ""))
            var target_def := _buff_def(bag, target_buff)
            if not target_def.is_empty():
                lines.append("命中附加%s（%.1fs）：%s" % [String(target_def.get("display_name", target_buff)),
                    float(target_def.get("duration_ticks", 0)) * 0.05, String(target_def.get("description", ""))])
        _:
            var shape := String(def.get("shape", "cone"))
            if shape == "line":
                lines.append("直线 %.1fm · 宽 %.1fm · %s" % [
                    float(def.get("range_m", 0.0)), float(def.get("line_width_m", 0.0)), impact_text])
            else:
                lines.append("扇形 %.1fm · %d° · %s" % [
                    float(def.get("range_m", 0.0)), int(def.get("half_angle_deg", 0.0)), impact_text])
            lines.append(_skill_pct_text(int(def.get("damage_percent", 0)),
                int(def.get("damage_per_level", 0)), level, max_level))
            if int(def.get("armor_pen_percent", 0)) > 0:
                lines.append("无视目标护甲 %d%%" % int(def.get("armor_pen_percent", 0)))
            if int(def.get("far_bonus_percent", 0)) > 0:
                lines.append("距离 ≥%.1fm 时伤害 +%d%%" % [
                    float(def.get("far_distance_m", 0.0)), int(def.get("far_bonus_percent", 0))])
            if int(def.get("execute_bonus_percent", 0)) > 0:
                lines.append("目标生命 ≤%d%% 时伤害 +%d%%" % [
                    int(def.get("execute_threshold_percent", 0)), int(def.get("execute_bonus_percent", 0))])
            var target_buff := String(def.get("target_buff", ""))
            var target_def := _buff_def(bag, target_buff)
            if not target_def.is_empty():
                lines.append("命中附加%s（%.1fs）：%s" % [String(target_def.get("display_name", target_buff)),
                    float(target_def.get("duration_ticks", 0)) * 0.05, String(target_def.get("description", ""))])
            var self_buff := String(def.get("self_buff", ""))
            var buff_def := _buff_def(bag, self_buff)
            if not buff_def.is_empty():
                lines.append("附加状态：%s（%.1fs）" % [String(buff_def.get("display_name", self_buff)),
                    float(buff_def.get("duration_ticks", 0)) * 0.05])
                lines.append(String(buff_def.get("description", "")))
    return lines


func _draw_skills(bag, rects: Dictionary, scale: float, now: int) -> void:
    var growth := _growth(bag)
    var points := int(growth.get("skill_points", 0))
    var gold := int(bag.call("_currency", "gold"))
    var bar := _growth_quickbar(bag)
    var learned_raw: Variant = growth.get("skills", {})
    var learned: Dictionary = learned_raw if learned_raw is Dictionary else {}
    var cds := _skill_cds(bag)

    # Quickbar configurator.
    var quick_panel := Rect2(bag.call("_pt", 12.0, 48.0), Vector2(456.0, 132.0) * scale)
    UI.plate(bag, quick_panel, Color("#100f16"), Color("#55422f"), 6, 1, false)
    UI.text(bag, bag.call("_fs", 11), quick_panel.position + Vector2(14.0, 22.0) * scale, "快 捷 技 能 栏",
        UI.GOLD, HORIZONTAL_ALIGNMENT_LEFT, -1, true)
    UI.text(bag, bag.call("_fs", 9), quick_panel.position + Vector2(0.0, 22.0) * scale,
        "技能点 %d · 点击栏位选中" % points, UI.MUTED, HORIZONTAL_ALIGNMENT_RIGHT, quick_panel.size.x - 14.0 * scale)
    var quick_rects: Array = rects["skill_quick_slots"]
    for index in quick_rects.size():
        var rect: Rect2 = quick_rects[index]
        var sid := String(bar[index]) if index < bar.size() else ""
        var def := _skill_def(bag, sid) if not sid.is_empty() else {}
        var selected_slot := index == skills_slot
        var slot_toggle_on := not sid.is_empty() and _toggle_on(bag, sid)
        UI.plate(bag, rect, Color("#221d17") if selected_slot else (Color("#15221f") if slot_toggle_on else Color("#15151b")),
            UI.GOLD if selected_slot else (UI.TEAL if slot_toggle_on else Color("#3c353a")), 6, 1 if not selected_slot else 2, false)
        var key_label := "Q" if index == 0 else str(index)
        UI.text(bag, bag.call("_fs", 9), rect.position + Vector2(7.0, 15.0) * scale, key_label,
            UI.GOLD if selected_slot else UI.ASH, HORIZONTAL_ALIGNMENT_LEFT, -1, true)
        if slot_toggle_on:
            UI.text(bag, bag.call("_fs", 8), rect.position + Vector2(0.0, 15.0) * scale, "已开",
                UI.TEAL, HORIZONTAL_ALIGNMENT_RIGHT, rect.size.x - 6.0 * scale, true)
        if def.is_empty():
            UI.glyph(bag, "locked", Rect2(rect.position + Vector2(34.0, 16.0) * scale, Vector2(28.0, 28.0) * scale),
                UI.alpha(UI.MUTED, 0.5))
            UI.text(bag, bag.call("_fs", 9), rect.position + Vector2(0.0, 64.0) * scale, "空栏位",
                UI.MUTED, HORIZONTAL_ALIGNMENT_CENTER, rect.size.x)
        else:
            var icon_rect := Rect2(rect.position + Vector2(29.0, 12.0) * scale, Vector2(38.0, 38.0) * scale)
            if not _draw_char_icon(bag, String(def.get("icon", "")), icon_rect):
                UI.glyph(bag, "flare", icon_rect, UI.GOLD)
            UI.text(bag, bag.call("_fs", 9), rect.position + Vector2(0.0, 64.0) * scale,
                _fit_units(String(def.get("display_name", sid)), 12), UI.PAPER,
                HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, true)
            var cd := int(cds.get(sid, 0))
            if cd > 0:
                UI.text(bag, bag.call("_fs", 9), rect.position + Vector2(0.0, 32.0) * scale,
                    "%.1fs" % (float(cd) * 0.05), UI.TEAL, HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, true)

    # Skill list: compact two-column grid so the full kit stays scannable.
    var list_panel := Rect2(bag.call("_pt", 12.0, 188.0), Vector2(456.0, 320.0) * scale)
    UI.plate(bag, list_panel, Color("#100f16"), Color("#55422f"), 6, 1, false)
    UI.text(bag, bag.call("_fs", 11), list_panel.position + Vector2(14.0, 22.0) * scale, "技 能 列 表",
        UI.GOLD, HORIZONTAL_ALIGNMENT_LEFT, -1, true)
    UI.text(bag, bag.call("_fs", 9), list_panel.position + Vector2(0.0, 22.0) * scale,
        "主动 / 被动 · 共 %d 项" % _skill_ids(bag).size(), UI.MUTED,
        HORIZONTAL_ALIGNMENT_RIGHT, list_panel.size.x - 14.0 * scale)
    var ids := _skill_ids(bag)
    var row_rects: Array = rects["skill_rows"]
    var char_level := int(growth.get("level", 1))
    for index in row_rects.size():
        if index >= ids.size():
            break
        var sid := ids[index]
        var def := _skill_def(bag, sid)
        var level := int(learned.get(sid, 0))
        var max_level := maxi(1, int(def.get("max_level", 1)))
        var selected := sid == skills_selected
        var row: Rect2 = row_rects[index]
        UI.plate(bag, row, Color("#2c2a2f") if selected else Color("#16161c"),
            UI.PAPER if selected else Color("#343038"), 5, 1 if not selected else 2, false)
        var unlocked := level > 0 or char_level >= int(def.get("level_req", 1))
        var icon_rect := Rect2(row.position + Vector2(5.0, 5.0) * scale, Vector2(28.0, 28.0) * scale)
        if not _draw_char_icon(bag, String(def.get("icon", "")), icon_rect,
                Color.WHITE if unlocked else Color(1, 1, 1, 0.55)):
            UI.glyph(bag, "flare", icon_rect, UI.GOLD if selected else UI.ASH)
        UI.text(bag, bag.call("_fs", 10), row.position + Vector2(38.0, 16.0) * scale,
            _fit_units(String(def.get("display_name", sid)), 12), UI.GOLD if selected else (UI.PAPER if level > 0 else UI.ASH),
            HORIZONTAL_ALIGNMENT_LEFT, 124.0 * scale, true)
        var kind_text := _skill_kind_label(def)
        UI.text(bag, bag.call("_fs", 8), row.position + Vector2(38.0, 30.0) * scale,
            "%s · %s · Lv.%d" % [kind_text, String(ELEMENT_LABELS.get(String(def.get("element", "physical")), "物理")),
                int(def.get("level_req", 1))],
            UI.MUTED, HORIZONTAL_ALIGNMENT_LEFT, 130.0 * scale)
        var is_toggle := String(def.get("effect", "damage")) == "toggle"
        if is_toggle and level > 0 and _toggle_on(bag, sid):
            UI.text(bag, bag.call("_fs", 9), row.position + Vector2(0.0, 16.0) * scale, "开启中",
                UI.TEAL, HORIZONTAL_ALIGNMENT_RIGHT, row.size.x - 6.0 * scale, true)
            UI.text(bag, bag.call("_fs", 8), row.position + Vector2(0.0, 30.0) * scale, "Lv.%d" % level,
                UI.GOLD, HORIZONTAL_ALIGNMENT_RIGHT, row.size.x - 6.0 * scale, true)
        elif level > 0:
            UI.text(bag, bag.call("_fs", 9), row.position + Vector2(0.0, 16.0) * scale,
                "Lv.%d/%d" % [level, max_level], UI.GOLD,
                HORIZONTAL_ALIGNMENT_RIGHT, row.size.x - 6.0 * scale, true)
        else:
            UI.text(bag, bag.call("_fs", 9), row.position + Vector2(0.0, 16.0) * scale,
                "未学习", UI.WARN, HORIZONTAL_ALIGNMENT_RIGHT, row.size.x - 6.0 * scale)

    # Detail panel.
    var detail := Rect2(bag.call("_pt", 480.0, 48.0), Vector2(444.0, 460.0) * scale)
    UI.plate(bag, detail, Color("#100f16"), Color("#55422f"), 6, 1, false)
    var def := _skill_def(bag, skills_selected)
    if def.is_empty():
        UI.text(bag, bag.call("_fs", 11), detail.position + Vector2(0.0, 200.0) * scale, "请选择技能",
            UI.MUTED, HORIZONTAL_ALIGNMENT_CENTER, detail.size.x)
        return
    var level := int(learned.get(skills_selected, 0))
    var max_level := maxi(1, int(def.get("max_level", 1)))
    var effect := String(def.get("effect", "damage"))
    var is_toggle := effect == "toggle"
    var toggle_active := is_toggle and _toggle_on(bag, skills_selected)
    var dx := detail.position.x + 16.0 * scale
    var dw := detail.size.x - 32.0 * scale
    var icon_rect := Rect2(dx, detail.position.y + 14.0 * scale, 46.0 * scale, 46.0 * scale)
    UI.plate(bag, icon_rect, Color("#1b1a22"), UI.alpha(UI.GOLD, 0.55), 6, 1, false)
    if not _draw_char_icon(bag, String(def.get("icon", "")), icon_rect.grow(-4.0 * scale)):
        UI.glyph(bag, "flare", icon_rect.grow(-10.0 * scale), UI.GOLD)
    UI.text(bag, bag.call("_fs", 15), Vector2(dx + 56.0 * scale, detail.position.y + 32.0 * scale),
        String(def.get("display_name", skills_selected)), UI.PAPER,
        HORIZONTAL_ALIGNMENT_LEFT, 220.0 * scale, true)
    var kind := String(def.get("kind", "active"))
    var subtitle := "%s · %s · Lv.%d/%d" % [_skill_kind_label(def),
        String(ELEMENT_LABELS.get(String(def.get("element", "physical")), "物理")), level, max_level]
    if toggle_active:
        subtitle += " · 已开启"
    UI.text(bag, bag.call("_fs", 10), Vector2(dx + 56.0 * scale, detail.position.y + 50.0 * scale),
        subtitle, UI.TEAL if (kind == "active" or toggle_active) else UI.EPIC)
    UI.text(bag, bag.call("_fs", 11), Vector2(detail.end.x - 16.0 * scale - 110.0 * scale, detail.position.y + 32.0 * scale),
        "技能点 %d" % points, UI.GOLD, HORIZONTAL_ALIGNMENT_RIGHT, 110.0 * scale, true)
    var lines_y := detail.position.y + 80.0 * scale
    for line in _wrap_units(String(def.get("description", "")), 52):
        UI.text(bag, bag.call("_fs", 10), Vector2(dx, lines_y), line, UI.ASH)
        lines_y += 16.0 * scale
    lines_y += 6.0 * scale
    var info_lines := _skill_info_lines(bag, def, level)
    var shown := 0
    for line in info_lines:
        if shown >= 9 or lines_y > detail.position.y + 300.0 * scale:
            break
        UI.text(bag, bag.call("_fs", 10), Vector2(dx, lines_y), _fit_units(line, 56),
            UI.GREEN if line.begins_with("当前生效") or line.begins_with("状态效果") else UI.PAPER)
        lines_y += 17.0 * scale
        shown += 1
    # Cost / state block.
    lines_y += 6.0 * scale
    var cost_text := ""
    var hint_text := ""
    if is_toggle and level >= 1:
        cost_text = "姿态开关：%s · 点击下方按钮切换" % ("已开启" if toggle_active else "已关闭")
    elif level < 1:
        var cost: Dictionary = def.get("learn_cost", {}) if def.get("learn_cost") is Dictionary else {}
        var req := maxi(1, int(def.get("level_req", 1)))
        cost_text = "学习消耗：%d 技能点 · %d 金币（持有 %d 点 · %d 金）" % [
            int(cost.get("points", 0)), int(cost.get("gold", 0)), points, gold]
        if char_level < req:
            hint_text = "等级不足：需要 Lv.%d" % req
        elif points < int(cost.get("points", 0)):
            hint_text = "技能点不足"
        elif gold < int(cost.get("gold", 0)):
            hint_text = "金币不足"
    elif level < max_level:
        var costs: Variant = def.get("upgrade_costs", [])
        var cost: Dictionary = {}
        if costs is Array and level - 1 < (costs as Array).size() and costs[level - 1] is Dictionary:
            cost = costs[level - 1]
        cost_text = "升级 Lv.%d→%d：%d 技能点 · %d 金币（持有 %d 点 · %d 金）" % [
            level, level + 1, int(cost.get("points", 0)), int(cost.get("gold", 0)), points, gold]
        if points < int(cost.get("points", 0)):
            hint_text = "技能点不足"
        elif gold < int(cost.get("gold", 0)):
            hint_text = "金币不足"
    else:
        cost_text = "技能已满级"
    UI.plate(bag, Rect2(dx, lines_y - 12.0 * scale, dw, 32.0 * scale), Color("#17171e"), Color("#343038"), 4, 1, false)
    UI.text(bag, bag.call("_fs", 9), Vector2(dx + 8.0 * scale, lines_y + 8.0 * scale),
        _fit_units(cost_text, 56), UI.TEAL if (is_toggle and level >= 1 and hint_text.is_empty()) else (UI.GOLD if hint_text.is_empty() else UI.WARN))
    if not hint_text.is_empty():
        UI.text(bag, bag.call("_fs", 9), Vector2(dx + 8.0 * scale, lines_y + 32.0 * scale), hint_text, UI.WARN)
    # Quickbar assignment row.
    UI.text(bag, bag.call("_fs", 10), Vector2(dx, detail.position.y + 366.0 * scale),
        "装配到快捷栏（当前选中 %s）" % ("Q" if skills_slot == 0 else str(skills_slot)), UI.GOLD,
        HORIZONTAL_ALIGNMENT_LEFT, -1, true)
    var assign_rects: Array = rects["skill_assign_slots"]
    for index in assign_rects.size():
        var rect: Rect2 = assign_rects[index]
        var assigned_id := String(bar[index]) if index < bar.size() else ""
        var active_slot := index == skills_slot
        var is_here := assigned_id == skills_selected and not assigned_id.is_empty()
        UI.plate(bag, rect, Color("#2a2116") if is_here else (Color("#221d17") if active_slot else Color("#18181e")),
            UI.GOLD if (active_slot or is_here) else Color("#3c353a"), 5, 1, false)
        var key_label := "Q" if index == 0 else str(index)
        UI.text(bag, bag.call("_fs", 9), rect.position + Vector2(7.0 * scale, 19.0 * scale), key_label,
            UI.GOLD if active_slot else UI.ASH, HORIZONTAL_ALIGNMENT_LEFT, -1, true)
        var slot_name := "空"
        if not assigned_id.is_empty():
            slot_name = _fit_units(String(_skill_def(bag, assigned_id).get("display_name", assigned_id)), 10)
        UI.text(bag, bag.call("_fs", 9), rect.position + Vector2(0.0, 19.0 * scale), slot_name,
            UI.PAPER if is_here else UI.ASH, HORIZONTAL_ALIGNMENT_CENTER, rect.size.x - 12.0 * scale, is_here)
    var learn_rect: Rect2 = rects["skill_learn"]
    var primary_label := "学 习 技 能" if level < 1 else ("升 级 技 能" if level < max_level else "已 满 级")
    var primary_enabled := level < max_level and hint_text.is_empty() and (level > 0 or int(growth.get("level", 1)) >= int(def.get("level_req", 1)))
    if is_toggle and level >= 1:
        primary_label = "关 闭 姿 态" if toggle_active else "开 启 姿 态"
        primary_enabled = true
    UI.plate(bag, learn_rect, Color("#73362c") if primary_enabled else Color("#1b1b21"),
        UI.GOLD if primary_enabled else Color("#3c3a40"), 6, 1, false)
    UI.text(bag, bag.call("_fs", 11), learn_rect.position + Vector2(0.0, 21.0) * scale,
        primary_label, UI.PAPER if primary_enabled else UI.MUTED,
        HORIZONTAL_ALIGNMENT_CENTER, learn_rect.size.x, true)
    var clear_rect: Rect2 = rects["skill_clear"]
    UI.plate(bag, clear_rect, Color("#1b1c22"), Color("#5a4a3c"), 6, 1, false)
    UI.text(bag, bag.call("_fs", 10), clear_rect.position + Vector2(0.0, 21.0) * scale,
        "清空栏位", UI.ASH, HORIZONTAL_ALIGNMENT_CENTER, clear_rect.size.x)


# --- growth page --------------------------------------------------------------

func _draw_growth(bag, rects: Dictionary, scale: float, now: int) -> void:
    var tabs: Array = rects["growth_tabs"]
    for index in tabs.size():
        var rect: Rect2 = tabs[index]
        var key := String(GROWTH_TABS[index][0])
        var active := key == growth_subtab
        UI.plate(bag, rect, Color("#2a2116") if active else Color("#13141a"),
            UI.GOLD if active else Color("#3c353a"), 5, 1, false)
        UI.text(bag, bag.call("_fs", 11), rect.position + Vector2(0.0, 21.0) * scale,
            String(GROWTH_TABS[index][1]), UI.GOLD if active else UI.ASH,
            HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, active)
    var growth := _growth(bag)
    if growth_subtab == "talents":
        UI.text(bag, bag.call("_fs", 10), Vector2(bag.call("_pt", 500.0, 68.0).x, bag.call("_pt", 0.0, 68.0).y),
            "可用天赋点 %d / 总计 %d" % [int(growth.get("talent_points", 0)), int(growth.get("talent_points_total", 0))],
            UI.GOLD, HORIZONTAL_ALIGNMENT_RIGHT, 424.0 * scale, true)
        _draw_talents(bag, rects, scale, now)
    elif growth_subtab == "titles":
        _draw_titles(bag, rects, scale)
    elif growth_subtab == "fashion":
        _draw_fashion(bag, rects, scale)
    elif growth_subtab == "artifact":
        _draw_artifact(bag, rects, scale)


func _draw_talents(bag, rects: Dictionary, scale: float, now: int) -> void:
    var growth := _growth(bag)
    var branches := _talent_branches(bag)
    var branch_rects: Array = rects.get("talent_branches", [])
    for index in branch_rects.size():
        if index >= branches.size():
            break
        var branch: Dictionary = branches[index]
        var branch_id := String(branch.get("id", ""))
        var rect: Rect2 = branch_rects[index]
        UI.plate(bag, rect, Color("#100f16"), Color("#55422f"), 6, 1, false)
        var icon_rect := Rect2(rect.position + Vector2(10.0, 9.0) * scale, Vector2(26.0, 26.0) * scale)
        if not _draw_char_icon(bag, String(branch.get("icon", "")), icon_rect):
            UI.glyph(bag, "badge", icon_rect, UI.GOLD)
        UI.text(bag, bag.call("_fs", 12), rect.position + Vector2(42.0, 20.0) * scale,
            String(branch.get("display_name", branch_id)), UI.GOLD, HORIZONTAL_ALIGNMENT_LEFT, 150.0 * scale, true)
        UI.text(bag, bag.call("_fs", 8), rect.position + Vector2(42.0, 35.0) * scale,
            _fit_units(String(branch.get("description", "")), 30), UI.MUTED,
            HORIZONTAL_ALIGNMENT_LEFT, 160.0 * scale)
    var ranks_raw: Variant = growth.get("talents", {})
    var ranks: Dictionary = ranks_raw if ranks_raw is Dictionary else {}
    var level := int(growth.get("level", 1))
    for entry in rects.get("talent_cards", []):
        var tid := String(entry["id"])
        var node := _talent_node(bag, tid)
        var rect: Rect2 = entry["rect"]
        if node.is_empty():
            continue
        var rank := int(ranks.get(tid, 0))
        var max_rank := maxi(1, int(node.get("max_rank", 1)))
        var req_level := int(node.get("level_req", 1))
        var selected := tid == talent_selected
        var prereq_ok := true
        var reqs: Variant = node.get("requires", [])
        if reqs is Array:
            for req in reqs:
                if int(ranks.get(String(req), 0)) < 1:
                    prereq_ok = false
        var edge := UI.PAPER if selected else (UI.GOLD if rank > 0 else (UI.GREEN if level >= req_level and prereq_ok else Color("#3c353a")))
        UI.plate(bag, rect, Color("#2c2a2f") if selected else (Color("#1c1913") if rank > 0 else Color("#15151b")),
            edge, 6, 2 if selected else 1, false)
        var icon_rect := Rect2(rect.position + Vector2(8.0, 8.0) * scale, Vector2(32.0, 32.0) * scale)
        if not _draw_char_icon(bag, String(node.get("icon", "")), icon_rect, Color.WHITE if level >= req_level else Color(1, 1, 1, 0.5)):
            UI.glyph(bag, "flare", icon_rect, UI.GOLD if rank > 0 else UI.ASH)
        UI.text(bag, bag.call("_fs", 11), rect.position + Vector2(46.0, 20.0) * scale,
            String(node.get("display_name", tid)), UI.GOLD if selected else (UI.PAPER if rank > 0 else UI.ASH),
            HORIZONTAL_ALIGNMENT_LEFT, 116.0 * scale, true)
        UI.text(bag, bag.call("_fs", 10), rect.position + Vector2(0.0, 20.0) * scale,
            "%d/%d" % [rank, max_rank], UI.GOLD if rank > 0 else UI.MUTED,
            HORIZONTAL_ALIGNMENT_RIGHT, rect.size.x - 8.0 * scale, true)
        var bonuses: Variant = node.get("bonuses", {})
        var bonus_text := _stat_change_text(bag, bonuses if bonuses is Dictionary else {}, "+")
        UI.text(bag, bag.call("_fs", 8), rect.position + Vector2(8.0, 54.0) * scale,
            _fit_units("每级 " + bonus_text, 38), UI.PAPER if rank > 0 else UI.ASH,
            HORIZONTAL_ALIGNMENT_LEFT, rect.size.x - 16.0 * scale)
        var state_text := "可学习"
        var state_tint := UI.GREEN
        if rank >= max_rank:
            state_text = "已满层"
            state_tint = UI.GOLD
        elif level < req_level:
            state_text = "需 Lv.%d" % req_level
            state_tint = UI.MUTED
        elif not prereq_ok:
            state_text = "需前置"
            state_tint = UI.WARN
        elif int(growth.get("talent_points", 0)) < 1:
            state_text = "点数不足"
            state_tint = UI.MUTED
        UI.text(bag, bag.call("_fs", 8), rect.position + Vector2(8.0, 72.0) * scale,
            state_text, state_tint, HORIZONTAL_ALIGNMENT_LEFT, 80.0 * scale)
        UI.text(bag, bag.call("_fs", 8), rect.position + Vector2(0.0, 72.0) * scale,
            "第 %d 层" % int(node.get("tier", 1)), UI.MUTED,
            HORIZONTAL_ALIGNMENT_RIGHT, rect.size.x - 8.0 * scale)
        if not prereq_ok and reqs is Array and not (reqs as Array).is_empty():
            var req_names: Array[String] = []
            for req in reqs:
                var req_key := String(req)
                req_names.append(String(_talent_node(bag, req_key).get("display_name", req_key)))
            UI.text(bag, bag.call("_fs", 8), rect.position + Vector2(8.0, 92.0) * scale,
                _fit_units("前置：" + "、".join(req_names), 36), UI.WARN,
                HORIZONTAL_ALIGNMENT_LEFT, rect.size.x - 16.0 * scale)

    # Right detail panel.
    var detail := Rect2(bag.call("_pt", 684.0, 88.0), Vector2(240.0, 420.0) * scale)
    UI.plate(bag, detail, Color("#100f16"), Color("#55422f"), 6, 1, false)
    var node := _talent_node(bag, talent_selected)
    if node.is_empty():
        UI.text(bag, bag.call("_fs", 10), detail.position + Vector2(0.0, 160.0) * scale, "选择天赋查看详情",
            UI.MUTED, HORIZONTAL_ALIGNMENT_CENTER, detail.size.x)
    else:
        var rank := int(ranks.get(talent_selected, 0))
        var max_rank := maxi(1, int(node.get("max_rank", 1)))
        var icon_rect := Rect2(detail.position + Vector2(16.0, 14.0) * scale, Vector2(40.0, 40.0) * scale)
        UI.plate(bag, icon_rect, Color("#1d1a22"), UI.alpha(UI.GOLD, 0.5), 6, 1, false)
        if not _draw_char_icon(bag, String(node.get("icon", "")), icon_rect.grow(-5.0 * scale)):
            UI.glyph(bag, "flare", icon_rect.grow(-10.0 * scale), UI.GOLD)
        UI.text(bag, bag.call("_fs", 13), detail.position + Vector2(66.0, 30.0) * scale,
            String(node.get("display_name", talent_selected)), UI.PAPER, HORIZONTAL_ALIGNMENT_LEFT, 160.0 * scale, true)
        UI.text(bag, bag.call("_fs", 10), detail.position + Vector2(66.0, 46.0) * scale,
            "等级 %d / %d" % [rank, max_rank], UI.GOLD)
        var y := detail.position.y + 74.0 * scale
        for line in _wrap_units(String(node.get("description", "")), 28):
            UI.text(bag, bag.call("_fs", 9), Vector2(detail.position.x + 14.0 * scale, y), line, UI.ASH)
            y += 14.0 * scale
        y += 8.0 * scale
        var bonuses: Variant = node.get("bonuses", {})
        UI.text(bag, bag.call("_fs", 9), Vector2(detail.position.x + 14.0 * scale, y),
            "每层加成", UI.GOLD, HORIZONTAL_ALIGNMENT_LEFT, -1, true)
        y += 15.0 * scale
        var bonus_text := _stat_change_text(bag, bonuses if bonuses is Dictionary else {}, "+")
        for line in _wrap_units(bonus_text, 26):
            UI.text(bag, bag.call("_fs", 10), Vector2(detail.position.x + 14.0 * scale, y), line, UI.PAPER)
            y += 14.0 * scale
        y += 6.0 * scale
        UI.text(bag, bag.call("_fs", 9), Vector2(detail.position.x + 14.0 * scale, y),
            "需求", UI.GOLD, HORIZONTAL_ALIGNMENT_LEFT, -1, true)
        y += 15.0 * scale
        UI.text(bag, bag.call("_fs", 9), Vector2(detail.position.x + 14.0 * scale, y),
            "角色等级 Lv.%d" % int(node.get("level_req", 1)),
            UI.PAPER if level >= int(node.get("level_req", 1)) else UI.WARN)
        y += 15.0 * scale
        var reqs: Variant = node.get("requires", [])
        if reqs is Array and not (reqs as Array).is_empty():
            for req in reqs:
                var ok := int(ranks.get(String(req), 0)) >= 1
                UI.text(bag, bag.call("_fs", 9), Vector2(detail.position.x + 14.0 * scale, y),
                    "前置 %s %s" % [String(_talent_node(bag, String(req)).get("display_name", req)), "✓" if ok else "✗"],
                    UI.GREEN if ok else UI.WARN)
                y += 15.0 * scale
        else:
            UI.text(bag, bag.call("_fs", 9), Vector2(detail.position.x + 14.0 * scale, y), "无前置要求", UI.MUTED)
            y += 15.0 * scale
        UI.text(bag, bag.call("_fs", 9), Vector2(detail.position.x + 14.0 * scale, y),
            "可用点数：%d" % int(growth.get("talent_points", 0)), UI.TEAL)
    var learn_rect: Rect2 = rects["talent_learn"]
    UI.plate(bag, learn_rect, Color("#73362c") if not node.is_empty() else Color("#1b1b21"),
        UI.GOLD if not node.is_empty() else Color("#3c3a40"), 6, 1, false)
    UI.text(bag, bag.call("_fs", 11), learn_rect.position + Vector2(0.0, 22.0) * scale,
        "学习 / 升级天赋", UI.PAPER if not node.is_empty() else UI.MUTED,
        HORIZONTAL_ALIGNMENT_CENTER, learn_rect.size.x, true)
    var reset_rect: Rect2 = rects["talent_reset"]
    var reset_cost := int(_rules(bag).get("talent_reset_gold", 80))
    var armed := reset_armed and now < reset_armed_until_ms
    UI.plate(bag, reset_rect, Color("#4a2320") if armed else Color("#1b1c22"),
        UI.RED_LIGHT if armed else Color("#5a4a3c"), 6, 1, false)
    var reset_label := "重置天赋（%d 金币）" % reset_cost
    if armed:
        var remain := maxi(1, int(ceil(float(reset_armed_until_ms - now) / 1000.0)))
        reset_label = "再次点击确认重置 (%ds)" % remain
    UI.text(bag, bag.call("_fs", 10), reset_rect.position + Vector2(0.0, 22.0) * scale,
        reset_label, UI.PAPER if armed else UI.ASH, HORIZONTAL_ALIGNMENT_CENTER, reset_rect.size.x)


func _title_condition_text(bag, def: Dictionary) -> String:
    var cond: Variant = def.get("condition", {})
    if not cond is Dictionary:
        return "始终可用"
    var kind := String((cond as Dictionary).get("kind", "always"))
    if kind == "level":
        return "达到 Lv.%d 解锁" % int((cond as Dictionary).get("level", 1))
    if kind == "quest":
        var quest_id := String((cond as Dictionary).get("quest", ""))
        var label := quest_id
        var labels_raw: Variant = bag.get("quest_labels")
        var labels: Dictionary = labels_raw if labels_raw is Dictionary else {}
        if not labels.is_empty():
            var mapped := String((labels as Dictionary).get(quest_id, ""))
            if not mapped.is_empty():
                label = mapped
        return "完成任务「%s」" % label
    return "默认解锁"


func _draw_titles(bag, rects: Dictionary, scale: float) -> void:
    var growth := _growth(bag)
    var active_title := String(growth.get("title", ""))
    var list_rect := Rect2(bag.call("_pt", 12.0, 88.0), Vector2(408.0, 420.0) * scale)
    UI.plate(bag, list_rect, Color("#100f16"), Color("#55422f"), 6, 1, false)
    UI.text(bag, bag.call("_fs", 11), list_rect.position + Vector2(14.0, 22.0) * scale, "称 号",
        UI.GOLD, HORIZONTAL_ALIGNMENT_LEFT, -1, true)
    UI.text(bag, bag.call("_fs", 9), list_rect.position + Vector2(0.0, 22.0) * scale,
        "已解锁 %d / %d" % [int(_unlocked_titles(bag).size()), _title_defs(bag).size()],
        UI.MUTED, HORIZONTAL_ALIGNMENT_RIGHT, list_rect.size.x - 14.0 * scale)
    for entry in rects.get("title_rows", []):
        var tid := String(entry["id"])
        var def := _title_def(bag, tid)
        var row: Rect2 = entry["rect"]
        var unlocked := _title_unlocked(bag, tid)
        var is_active := tid == active_title
        var selected := tid == title_selected
        UI.plate(bag, row, Color("#2c2a2f") if selected else (Color("#1c1913") if is_active else Color("#15151b")),
            UI.PAPER if selected else (UI.GOLD if is_active else (UI.alpha(UI.TEAL, 0.65) if unlocked else Color("#343038"))),
            5, 2 if selected else 1, false)
        var crest := Rect2(row.position + Vector2(8.0, 8.0) * scale, Vector2(36.0, 36.0) * scale)
        UI.plate(bag, crest, Color("#2a2116") if unlocked else Color("#1b1b21"),
            UI.GOLD if unlocked else Color("#3c3a40"), 6, 1, false)
        var title_name := String(def.get("display_name", tid))
        UI.text(bag, bag.call("_fs", 13), crest.position + Vector2(0.0, 25.0) * scale,
            title_name.substr(0, 1), UI.GOLD if unlocked else UI.MUTED, HORIZONTAL_ALIGNMENT_CENTER, crest.size.x, true)
        UI.text(bag, bag.call("_fs", 11), row.position + Vector2(52.0, 21.0) * scale,
            title_name, UI.GOLD if is_active else (UI.PAPER if unlocked else UI.ASH),
            HORIZONTAL_ALIGNMENT_LEFT, 200.0 * scale, true)
        UI.text(bag, bag.call("_fs", 8), row.position + Vector2(52.0, 37.0) * scale,
            _fit_units(_title_condition_text(bag, def), 32), UI.MUTED,
            HORIZONTAL_ALIGNMENT_LEFT, 230.0 * scale)
        var badge := "已解锁"
        var badge_tint := UI.TEAL
        if is_active:
            badge = "佩戴中"
            badge_tint = UI.GOLD
        elif not unlocked:
            badge = "未解锁"
            badge_tint = UI.MUTED
        UI.text(bag, bag.call("_fs", 9), row.position + Vector2(0.0, 23.0) * scale,
            badge, badge_tint, HORIZONTAL_ALIGNMENT_RIGHT, row.size.x - 10.0 * scale, true)
    var detail := Rect2(bag.call("_pt", 432.0, 88.0), Vector2(492.0, 420.0) * scale)
    UI.plate(bag, detail, Color("#100f16"), Color("#55422f"), 6, 1, false)
    var def := _title_def(bag, title_selected)
    if def.is_empty():
        UI.text(bag, bag.call("_fs", 10), detail.position + Vector2(0.0, 180.0) * scale, "请选择称号",
            UI.MUTED, HORIZONTAL_ALIGNMENT_CENTER, detail.size.x)
    else:
        var unlocked := _title_unlocked(bag, title_selected)
        var is_active := title_selected == active_title
        var crest := Rect2(detail.position + Vector2(24.0, 24.0) * scale, Vector2(64.0, 64.0) * scale)
        UI.plate(bag, crest, Color("#2a2116"), UI.GOLD if unlocked else Color("#3c3a40"), 8, 2, false)
        UI.text(bag, bag.call("_fs", 24), crest.position + Vector2(0.0, 44.0) * scale,
            String(def.get("display_name", title_selected)).substr(0, 1), UI.GOLD if unlocked else UI.MUTED,
            HORIZONTAL_ALIGNMENT_CENTER, crest.size.x, true)
        UI.text(bag, bag.call("_fs", 20), detail.position + Vector2(104.0, 52.0) * scale,
            String(def.get("display_name", title_selected)), UI.PAPER, HORIZONTAL_ALIGNMENT_LEFT, 320.0 * scale, true)
        UI.text(bag, bag.call("_fs", 10), detail.position + Vector2(104.0, 74.0) * scale,
            "佩戴中" if is_active else ("已解锁 · 可佩戴" if unlocked else "尚未解锁"),
            UI.GOLD if is_active else (UI.TEAL if unlocked else UI.WARN))
        var y := detail.position.y + 112.0 * scale
        for line in _wrap_units(String(def.get("description", "")), 46):
            UI.text(bag, bag.call("_fs", 11), Vector2(detail.position.x + 24.0 * scale, y), line, UI.ASH)
            y += 18.0 * scale
        y += 14.0 * scale
        UI.plate(bag, Rect2(detail.position.x + 24.0 * scale, y - 8.0 * scale, detail.size.x - 48.0 * scale, 72.0 * scale),
            Color("#16161d"), Color("#343038"), 5, 1, false)
        UI.text(bag, bag.call("_fs", 10), Vector2(detail.position.x + 38.0 * scale, y + 12.0 * scale),
            "解锁条件", UI.GOLD, HORIZONTAL_ALIGNMENT_LEFT, -1, true)
        UI.text(bag, bag.call("_fs", 10), Vector2(detail.position.x + 38.0 * scale, y + 32.0 * scale),
            _title_condition_text(bag, def), UI.PAPER)
        var cond: Variant = def.get("condition", {})
        var progress_text := "已满足条件" if unlocked else "继续冒险以解锁该称号"
        if cond is Dictionary and String((cond as Dictionary).get("kind", "")) == "level":
            progress_text = "当前 Lv.%d / 需要 Lv.%d" % [int(growth.get("level", 1)), int((cond as Dictionary).get("level", 1))]
        UI.text(bag, bag.call("_fs", 9), Vector2(detail.position.x + 38.0 * scale, y + 50.0 * scale),
            progress_text, UI.TEAL if unlocked else UI.MUTED)
        y += 84.0 * scale
        UI.text(bag, bag.call("_fs", 9), Vector2(detail.position.x + 24.0 * scale, y),
            "称号仅改变外显与身份标识，不提供额外属性。", UI.MUTED)
    var equip_rect: Rect2 = rects["title_equip"]
    var unlocked_sel := not title_selected.is_empty() and _title_unlocked(bag, title_selected)
    UI.plate(bag, equip_rect, Color("#73362c") if unlocked_sel else Color("#1b1b21"),
        UI.GOLD if unlocked_sel else Color("#3c3a40"), 6, 1, false)
    var equip_label := "佩戴称号"
    if not title_selected.is_empty() and title_selected == active_title:
        equip_label = "当前佩戴中"
    elif not unlocked_sel:
        equip_label = "尚未解锁 · 无法佩戴"
    UI.text(bag, bag.call("_fs", 12), equip_rect.position + Vector2(0.0, 24.0) * scale,
        equip_label, UI.PAPER if unlocked_sel else UI.MUTED, HORIZONTAL_ALIGNMENT_CENTER, equip_rect.size.x, true)



func _draw_fashion(bag, rects: Dictionary, scale: float) -> void:
    var growth := _growth(bag)
    var appearance := _appearance(bag)
    var fashion_raw: Variant = growth.get("fashion", {})
    var fashion: Dictionary = fashion_raw if fashion_raw is Dictionary else {}
    var show_fashion := bool(growth.get("fashion_show", true))
    var slots_panel := Rect2(bag.call("_pt", 12.0, 88.0), Vector2(220.0, 420.0) * scale)
    UI.plate(bag, slots_panel, Color("#100f16"), Color("#55422f"), 6, 1, false)
    UI.text(bag, bag.call("_fs", 11), slots_panel.position + Vector2(10.0, 22.0) * scale, "外观部位",
        UI.GOLD, HORIZONTAL_ALIGNMENT_LEFT, -1, true)
    for entry in rects.get("fashion_slots", []):
        var slot := String(entry["slot"])
        var rect: Rect2 = entry["rect"]
        var selected := slot == fashion_slot
        var appearance_item := String(appearance.get(slot, ""))
        var base_name := _equipped_def_name(bag, slot)
        var override_id := String(fashion.get(slot, ""))
        UI.plate(bag, rect, Color("#2c2a2f") if selected else Color("#15151b"),
            UI.PAPER if selected else Color("#343038"), 4, 2 if selected else 1, false)
        UI.text(bag, bag.call("_fs", 9), rect.position + Vector2(8.0, 13.0) * scale,
            String(SLOT_LABELS.get(slot, slot)), UI.GOLD if selected else UI.ASH,
            HORIZONTAL_ALIGNMENT_LEFT, 70.0 * scale)
        var display_name := "未穿戴"
        if not appearance_item.is_empty():
            var def: Dictionary = bag.call("_def_by_id", appearance_item)
            display_name = String(def.get("display_name", appearance_item))
        UI.text(bag, bag.call("_fs", 9), rect.position + Vector2(0.0, 13.0) * scale,
            _fit_units(display_name, 16), UI.PAPER if not appearance_item.is_empty() else UI.MUTED,
            HORIZONTAL_ALIGNMENT_RIGHT, rect.size.x - 8.0 * scale)
        UI.text(bag, bag.call("_fs", 8), rect.position + Vector2(8.0, 25.0) * scale,
            "基础：%s" % (base_name if not base_name.is_empty() else "空"),
            UI.MUTED, HORIZONTAL_ALIGNMENT_LEFT, 150.0 * scale)
        if not override_id.is_empty():
            UI.text(bag, bag.call("_fs", 8), rect.position + Vector2(0.0, 25.0) * scale,
                "时装", UI.GOLD if show_fashion else UI.MUTED, HORIZONTAL_ALIGNMENT_RIGHT, rect.size.x - 8.0 * scale)

    var items_panel := Rect2(bag.call("_pt", 240.0, 88.0), Vector2(336.0, 420.0) * scale)
    UI.plate(bag, items_panel, Color("#100f16"), Color("#55422f"), 6, 1, false)
    UI.text(bag, bag.call("_fs", 11), items_panel.position + Vector2(12.0, 22.0) * scale,
        "可选外观 · %s" % String(SLOT_LABELS.get(fashion_slot, fashion_slot)),
        UI.GOLD, HORIZONTAL_ALIGNMENT_LEFT, -1, true)
    var current_override := String(fashion.get(fashion_slot, ""))
    var fashion_item_rects: Array = rects.get("fashion_items", [])
    for index in fashion_item_rects.size():
        var entry: Dictionary = fashion_item_rects[index]
        var item_id := String(entry["item"])
        var rect: Rect2 = entry["rect"]
        var selected := false
        if fashion_choice_set:
            selected = fashion_choice == item_id
        else:
            selected = current_override == item_id
        UI.plate(bag, rect, Color("#2c2a2f") if selected else Color("#15151b"),
            UI.PAPER if selected else Color("#343038"), 4, 2 if selected else 1, false)
        if item_id.is_empty():
            UI.glyph(bag, "cycle", Rect2(rect.position + Vector2(8.0, 8.0) * scale, Vector2(22.0, 22.0) * scale), UI.ASH)
            UI.text(bag, bag.call("_fs", 10), rect.position + Vector2(38.0, 19.0) * scale,
                "恢复装备原外观", UI.PAPER if selected else UI.ASH, HORIZONTAL_ALIGNMENT_LEFT, -1, true)
            UI.text(bag, bag.call("_fs", 8), rect.position + Vector2(38.0, 32.0) * scale,
                "清除该部位的时装覆盖", UI.MUTED)
        else:
            var def: Dictionary = bag.call("_def_by_id", item_id)
            var rarity := String(def.get("rarity", "common"))
            var tint := UI.rarity_color(rarity)
            var icon_rect := Rect2(rect.position + Vector2(6.0, 5.0) * scale, Vector2(28.0, 28.0) * scale)
            if not UI.item_icon(bag, item_id, icon_rect):
                UI.glyph(bag, "shield", icon_rect, tint)
            UI.text(bag, bag.call("_fs", 10), rect.position + Vector2(40.0, 17.0) * scale,
                String(def.get("display_name", item_id)), tint, HORIZONTAL_ALIGNMENT_LEFT, 190.0 * scale, true)
            UI.text(bag, bag.call("_fs", 8), rect.position + Vector2(40.0, 31.0) * scale,
                "%s · 已拥有" % UI.rarity_label(rarity), UI.MUTED)
            if current_override == item_id:
                UI.text(bag, bag.call("_fs", 8), rect.position + Vector2(0.0, 24.0) * scale,
                    "当前外观", UI.GOLD, HORIZONTAL_ALIGNMENT_RIGHT, rect.size.x - 8.0 * scale)

    var right := Rect2(bag.call("_pt", 588.0, 88.0), Vector2(336.0, 420.0) * scale)
    UI.plate(bag, right, Color("#100f16"), Color("#55422f"), 6, 1, false)
    UI.text(bag, bag.call("_fs", 11), right.position + Vector2(14.0, 22.0) * scale, "时 装 外 观",
        UI.GOLD, HORIZONTAL_ALIGNMENT_LEFT, -1, true)
    UI.text(bag, bag.call("_fs", 9), right.position + Vector2(0.0, 22.0) * scale,
        "仅改变外观，不影响属性", UI.MUTED, HORIZONTAL_ALIGNMENT_RIGHT, right.size.x - 14.0 * scale)
    var preview_rect: Rect2 = rects["fashion_preview_inner"]
    bag.draw_rect(preview_rect, Color("#151922"))
    # Controls.
    var toggle_rect: Rect2 = rects["fashion_toggle"]
    UI.plate(bag, toggle_rect, Color("#27333f") if show_fashion else Color("#1b1c22"),
        UI.RARE if show_fashion else Color("#5a4a3c"), 5, 1, false)
    UI.text(bag, bag.call("_fs", 10), toggle_rect.position + Vector2(12.0, 21.0) * scale,
        "显示时装外观", UI.PAPER, HORIZONTAL_ALIGNMENT_LEFT, -1, true)
    UI.text(bag, bag.call("_fs", 10), toggle_rect.position + Vector2(0.0, 21.0) * scale,
        "开启" if show_fashion else "关闭", UI.TEAL if show_fashion else UI.MUTED,
        HORIZONTAL_ALIGNMENT_RIGHT, toggle_rect.size.x - 14.0 * scale, true)
    var apply_rect: Rect2 = rects["fashion_apply"]
    UI.plate(bag, apply_rect, Color("#73362c"), UI.GOLD, 6, 1, false)
    var choice_name := "未选择"
    if fashion_choice_set:
        if fashion_choice.is_empty():
            choice_name = "恢复默认"
        else:
            choice_name = String(bag.call("_def_by_id", fashion_choice).get("display_name", fashion_choice))
    UI.text(bag, bag.call("_fs", 10), apply_rect.position + Vector2(0.0, 21.0) * scale,
        "应用外观：%s" % choice_name, UI.PAPER, HORIZONTAL_ALIGNMENT_CENTER, apply_rect.size.x, true)
    var clear_rect: Rect2 = rects["fashion_clear"]
    UI.plate(bag, clear_rect, Color("#1b1c22"), Color("#5a4a3c"), 6, 1, false)
    UI.text(bag, bag.call("_fs", 10), clear_rect.position + Vector2(0.0, 21.0) * scale,
        "清除该部位时装", UI.ASH, HORIZONTAL_ALIGNMENT_CENTER, clear_rect.size.x)
    UI.text(bag, bag.call("_fs", 9), right.position + Vector2(14.0, 394.0) * scale,
        "当前部位：%s" % String(SLOT_LABELS.get(fashion_slot, fashion_slot)), UI.MUTED)
    if not show_fashion:
        UI.text(bag, bag.call("_fs", 9), right.position + Vector2(14.0, 408.0) * scale,
            "时装展示已关闭，世界中将显示装备原外观", UI.WARN)


func _draw_artifact(bag, rects: Dictionary, scale: float) -> void:
    var growth := _growth(bag)
    var state: Dictionary = bag.get("self_state")
    var level := int(growth.get("level", 1))
    var equipped := String(growth.get("artifact", ""))
    var artifacts := _artifact_defs(bag)
    var list_panel := Rect2(bag.call("_pt", 12.0, 88.0), Vector2(480.0, 420.0) * scale)
    UI.plate(bag, list_panel, Color("#100f16"), Color("#55422f"), 6, 1, false)
    UI.text(bag, bag.call("_fs", 11), list_panel.position + Vector2(14.0, 22.0) * scale, "神 器 库",
        UI.GOLD, HORIZONTAL_ALIGNMENT_LEFT, -1, true)
    UI.text(bag, bag.call("_fs", 9), list_panel.position + Vector2(0.0, 22.0) * scale,
        "独立养成 · 提供主动/被动特效", UI.MUTED, HORIZONTAL_ALIGNMENT_RIGHT, list_panel.size.x - 14.0 * scale)
    if artifacts.is_empty():
        UI.text(bag, bag.call("_fs", 10), list_panel.position + Vector2(0.0, 160.0) * scale,
            "暂无可用神器", UI.MUTED, HORIZONTAL_ALIGNMENT_CENTER, list_panel.size.x)
    for entry in rects.get("artifact_rows", []):
        var aid := String(entry["id"])
        var def := _artifact_def(bag, aid)
        var rect: Rect2 = entry["rect"]
        var selected := aid == artifact_selected
        var is_equipped := aid == equipped
        var unlocked := level >= int(def.get("unlock_level", 1))
        UI.plate(bag, rect, Color("#2c2a2f") if selected else (Color("#1c1913") if is_equipped else Color("#15151b")),
            UI.PAPER if selected else (UI.EPIC if is_equipped else (Color("#5a4a8a") if unlocked else Color("#343038"))),
            6, 2 if selected else 1, false)
        var icon_rect := Rect2(rect.position + Vector2(14.0, 20.0) * scale, Vector2(58.0, 58.0) * scale)
        if not _draw_char_icon(bag, String(def.get("icon", "")), icon_rect,
                Color.WHITE if unlocked else Color(1, 1, 1, 0.45)):
            UI.glyph(bag, "diamond", icon_rect, UI.EPIC if unlocked else UI.MUTED)
        UI.text(bag, bag.call("_fs", 15), rect.position + Vector2(86.0, 34.0) * scale,
            String(def.get("display_name", aid)), UI.EPIC if unlocked else UI.ASH,
            HORIZONTAL_ALIGNMENT_LEFT, 240.0 * scale, true)
        UI.text(bag, bag.call("_fs", 9), rect.position + Vector2(86.0, 52.0) * scale,
            "解锁等级 Lv.%d · %s" % [int(def.get("unlock_level", 1)), "已装备" if is_equipped else ("可装备" if unlocked else "未解锁")],
            UI.TEAL if unlocked else UI.WARN)
        UI.text(bag, bag.call("_fs", 9), rect.position + Vector2(86.0, 74.0) * scale,
            _fit_units(String(def.get("description", "")), 44), UI.ASH)
    var detail := Rect2(bag.call("_pt", 504.0, 88.0), Vector2(420.0, 420.0) * scale)
    UI.plate(bag, detail, Color("#100f16"), Color("#55422f"), 6, 1, false)
    var def := _artifact_def(bag, artifact_selected)
    if def.is_empty():
        UI.text(bag, bag.call("_fs", 10), detail.position + Vector2(0.0, 170.0) * scale, "请选择神器",
            UI.MUTED, HORIZONTAL_ALIGNMENT_CENTER, detail.size.x)
    else:
        var unlocked := level >= int(def.get("unlock_level", 1))
        var is_equipped := artifact_selected == equipped
        var icon_rect := Rect2(detail.position + Vector2(24.0, 24.0) * scale, Vector2(76.0, 76.0) * scale)
        UI.plate(bag, icon_rect, Color("#1d1a22"), UI.alpha(UI.EPIC, 0.55), 8, 2, false)
        if not _draw_char_icon(bag, String(def.get("icon", "")), icon_rect.grow(-8.0 * scale),
                Color.WHITE if unlocked else Color(1, 1, 1, 0.45)):
            UI.glyph(bag, "diamond", icon_rect.grow(-18.0 * scale), UI.EPIC if unlocked else UI.MUTED)
        UI.text(bag, bag.call("_fs", 18), detail.position + Vector2(116.0, 52.0) * scale,
            String(def.get("display_name", artifact_selected)), UI.PAPER, HORIZONTAL_ALIGNMENT_LEFT, 280.0 * scale, true)
        UI.text(bag, bag.call("_fs", 10), detail.position + Vector2(116.0, 72.0) * scale,
            "神器 · %s" % ("已装备" if is_equipped else ("已解锁" if unlocked else "未解锁")),
            UI.EPIC if is_equipped else (UI.TEAL if unlocked else UI.WARN))
        var y := detail.position.y + 122.0 * scale
        UI.text(bag, bag.call("_fs", 11), Vector2(detail.position.x + 24.0 * scale, y),
            "神器效果", UI.GOLD, HORIZONTAL_ALIGNMENT_LEFT, -1, true)
        y += 20.0 * scale
        for line in _wrap_units(String(def.get("description", "")), 40):
            UI.text(bag, bag.call("_fs", 10), Vector2(detail.position.x + 24.0 * scale, y), line, UI.PAPER)
            y += 17.0 * scale
        y += 12.0 * scale
        var cooldown_s := float(int(def.get("cooldown_ticks", 0))) * 0.05
        UI.plate(bag, Rect2(detail.position.x + 24.0 * scale, y - 8.0 * scale, detail.size.x - 48.0 * scale, 86.0 * scale),
            Color("#16161d"), Color("#343038"), 5, 1, false)
        UI.text(bag, bag.call("_fs", 10), Vector2(detail.position.x + 38.0 * scale, y + 10.0 * scale),
            "解锁条件：Lv.%d（当前 Lv.%d）" % [int(def.get("unlock_level", 1)), level],
            UI.TEAL if unlocked else UI.WARN)
        UI.text(bag, bag.call("_fs", 10), Vector2(detail.position.x + 38.0 * scale, y + 30.0 * scale),
            "触发冷却：%.0f 秒" % cooldown_s, UI.ASH)
        var cd_ticks := int(state.get("artifact_cd", 0))
        UI.text(bag, bag.call("_fs", 10), Vector2(detail.position.x + 38.0 * scale, y + 50.0 * scale),
            "冷却剩余：%.1f 秒" % (float(cd_ticks) * 0.05) if cd_ticks > 0 else "冷却状态：就绪",
            UI.WARN if cd_ticks > 0 else UI.GREEN)
        y += 94.0 * scale
        UI.text(bag, bag.call("_fs", 9), Vector2(detail.position.x + 24.0 * scale, y),
            "神器独立于装备与技能，同一时间只能装备 1 件。", UI.MUTED)
    var toggle_rect: Rect2 = rects["artifact_toggle"]
    var equipped_sel := not artifact_selected.is_empty() and equipped == artifact_selected
    UI.plate(bag, toggle_rect, Color("#4a2320") if equipped_sel else Color("#3a2f58"),
        UI.RED_LIGHT if equipped_sel else UI.EPIC, 6, 1, false)
    var label := "卸下神器" if equipped_sel else "装备神器"
    if not artifact_selected.is_empty() and level < int(_artifact_def(bag, artifact_selected).get("unlock_level", 1)):
        label = "等级不足 · 装备"
    UI.text(bag, bag.call("_fs", 12), toggle_rect.position + Vector2(0.0, 26.0) * scale,
        label, UI.PAPER, HORIZONTAL_ALIGNMENT_CENTER, toggle_rect.size.x, true)
