extends RefCounted

var folder := ProjectSettings.globalize_path("res://").path_join("../../build/atelier/").simplify_path()+"/"
var repo := ProjectSettings.globalize_path("res://").path_join("../../").simplify_path()
var home := ProjectSettings.globalize_path("user://atelier/")
var rows: Dictionary
var looks: Array
var entries: Dictionary
var marks: Dictionary
var history: Array
var thumbs: Dictionary


static func python_bin(repo_path: String) -> String:
	for relative in [".venv/Scripts/python.exe", ".venv/bin/python"]:
		if FileAccess.file_exists(repo_path.path_join(relative)):
			return repo_path.path_join(relative)
	return repo_path.path_join(".venv/Scripts/python.exe" if OS.get_name() == "Windows" else ".venv/bin/python")


static func server_bin(repo_path: String) -> String:
	for name in ["mini-legend-server.exe", "mini-legend-server"]:
		if FileAccess.file_exists(repo_path.path_join("build/bin/" + name)):
			return repo_path.path_join("build/bin/" + name)
	return repo_path.path_join("build/bin/mini-legend-server")


func open() -> bool:
	var data := read(folder+"library.json")
	if data.get("schema") != 1 or not data.get("rows") is Dictionary or not data.get("looks") is Array or not data.get("additions") is Dictionary:
		return false
	rows = data.rows
	looks = data.looks
	entries = read("res://generated/assets.json").get("assets",{})
	if entries.is_empty() or looks.is_empty():
		return false
	for look in looks:
		if not valid(look):
			return false
	entries.merge(data.additions)
	for key: String in data.additions:
		if rows[key].kind == "武器":
			for entry: Dictionary in entries.values():
				if entry.has("attachments"):
					entry.attachments.append({"socket":"weapon_r","asset":key})
	DirAccess.make_dir_recursive_absolute(home)
	refresh()
	return true


static func read(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return data if data is Dictionary else {}


func refresh() -> void:
	marks.clear()
	history.clear()
	var files := DirAccess.get_files_at(home)
	files.reverse()
	for file in files:
		if not file.ends_with(".json"):
			continue
		var record := read(home.path_join(file))
		if file.begins_with("mark-") and rows.has(record.get("id")) and record.get("note") is String and record.get("star") is bool:
			marks[record.id] = record
		elif file.begins_with("look-") and valid(record.get("look")) and record.get("stamp") is String and record.get("hashes",{}) is Dictionary:
			history.append(record)


func valid(value: Variant) -> bool:
	if not value is Dictionary:
		return false
	for key in ["actor","weapon","fx","sound","monster","map","name","action"]:
		if not value.get(key) is String:
			return false
	for k in ["finish","light"]:
		if typeof(value.get(k)) not in [TYPE_INT,TYPE_FLOAT] or float(value[k]) not in [0.0,1.0,2.0]:
			return false
	if not value.get("floor") is bool or not value.get("gear") is Array:
		return false
	var actor: Dictionary = rows.get(value.actor,{})
	if actor.get("kind") != "角色" or not value.action in actor.actions:
		return false
	for field in ["weapon","fx","sound","monster","map"]:
		var kinds: Dictionary = {"weapon":["武器"],"fx":["技能"],"sound":["音效","环境音","音乐"],"monster":["怪物","首领"],"map":["地图"]}
		if not value[field] and field in ["fx","sound","weapon"]:
			continue
		if not rows.get(value[field],{}).get("kind") in kinds[field]:
			return false
	if value.has("icon") and not rows.get(value.icon,{}).get("kind") in ["物品","图标"]:
		return false
	var slots := {}
	for id in value.gear:
		if rows.get(id,{}).get("kind") != "防具" or slots.has(rows[id].slot):
			return false
		slots[rows[id].slot] = true
	return true


func write(filename: String, data: Dictionary) -> bool:
	var path := home.path_join(filename+".json")
	var tmp := path+".%d.tmp" % OS.get_process_id()
	var file := FileAccess.open(tmp,FileAccess.WRITE)
	if not file:
		return false
	file.store_string(JSON.stringify(data,"  "))
	file.flush()
	var ok := file.get_error() == OK
	file.close()
	if not ok or DirAccess.rename_absolute(tmp,path) != OK:
		DirAccess.remove_absolute(tmp)
		return false
	return true


func save(look: Dictionary, framing := {}) -> String:
	if not valid(look):
		return ""
	var id := "look-%020d-%d" % [int(Time.get_unix_time_from_system()*1000000),OS.get_process_id()]
	var hashes := {}
	for key in [look.actor,look.weapon,look.monster,look.fx,look.sound,look.map,look.get("icon","")]+look.gear:
		if key:
			hashes[key] = rows[key].sha
	if rows.has(framing.get("solo")):
		hashes[framing.solo] = rows[framing.solo].sha
	var record := {"stamp":Time.get_datetime_string_from_system(false,true),
		"look":look.duplicate(true),"hashes":hashes,"framing":framing}
	if not write(id,record):
		return ""
	refresh()
	return id


func mark(id: String, note: String, star: bool) -> bool:
	var record := {"id":id,"note":note.strip_edges(),"star":star}
	if not write("mark-"+id.sha256_text(),record):
		return false
	marks[id] = record
	return true


func search(kind: String, query: String, starred: bool) -> Array:
	var result := []
	for row: Dictionary in rows.values():
		var mark_data: Dictionary = marks.get(row.id,{})
		if (kind and row.kind != kind) or (starred and not mark_data.get("star",false)):
			continue
		var line := " ".join([row.id,row.kind,row.name," ".join(row.tags),mark_data.get("note",""),row.rights]).to_lower()
		var matches := true
		for token in query.to_lower().split(" ",false):
			if not line.contains(token):
				matches = false
				break
		if matches:
			result.append(row.id)
	return result


func texture(row: Dictionary) -> Texture2D:
	if row.path.begins_with("res://"):
		return load(row.path) as Texture2D
	var img := Image.load_from_file(ProjectSettings.globalize_path("res://").path_join("../../"+row.path))
	if not img:
		return null
	return ImageTexture.create_from_image(img)


func thumb(row: Dictionary) -> Texture2D:
	var host: Dictionary = rows.get(row.get("owner",""),row)
	if thumbs.has(host.sha):
		return thumbs[host.sha]
	var tex: Texture2D
	var file: String = folder+"thumbs/"+host.sha+".png"
	if FileAccess.file_exists(file):
		tex = ImageTexture.create_from_image(Image.load_from_file(file))
	elif host.path.get_extension() in ["png","svg","jpg","webp"]:
		tex = texture(host)
		if tex and tex.get_width() > 200:
			var img := tex.get_image()
			img.resize(156,maxi(1,roundi(156.0*img.get_height()/img.get_width())),Image.INTERPOLATE_BILINEAR)
			tex = ImageTexture.create_from_image(img)
	elif host.path.ends_with(".wav"):
		var path: String = ProjectSettings.globalize_path(host.path) if host.path.begins_with("res://") else repo.path_join(host.path)
		var clip := AudioStreamWAV.load_from_file(path)
		if clip and clip.format == AudioStreamWAV.FORMAT_16_BITS:
			var data := clip.data
			var img := Image.create(128,96,false,Image.FORMAT_RGB8)
			img.fill(Color("151e29"))
			var bins := PackedInt32Array()
			bins.resize(128)
			for i in range(0,data.size()-1,2):
				var bin := mini(127,int(128.0*i/data.size()))
				bins[bin] = maxi(bins[bin],absi(data.decode_s16(i)))
			for i in 128:
				var peak := clampi(roundi(bins[i]/732.0),1,46)
				img.fill_rect(Rect2i(i,48-peak,1,peak*2),Color("d6b16e"))
			tex = ImageTexture.create_from_image(img)
	elif host.kind == "技能":
		return thumb(rows["icon.character."+host.params.icon]) if rows.has("icon.character."+host.params.icon) else null
	if not tex:
		tex = load("res://combat/icons/crest_leaf.svg")
	thumbs[host.sha] = tex
	return tex
