extends ColorRect

const LIBRARY = preload("library.gd")

signal indexed(asset_id: String)

var fields := {}
var category := OptionButton.new()
var version := SpinBox.new()
var result := Label.new()
var submit := Button.new()
var cancel := Button.new()
var picker := FileDialog.new()
var target: LineEdit
var worker := Thread.new()
var repo: String
var submitted := ""
var dry_run := false


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	color = Color("080c12dc")
	var center := CenterContainer.new()
	add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := PanelContainer.new()
	center.add_child(panel)
	var box := StyleBoxFlat.new()
	box.bg_color = Color("151e29")
	box.set_content_margin_all(22)
	box.set_corner_radius_all(8)
	panel.add_theme_stylebox_override("panel",box)
	var form := VBoxContainer.new()
	form.custom_minimum_size.x = 620
	panel.add_child(form)
	var title := Label.new()
	title.text = "登记素材   /   新增候选版本"
	title.modulate = Color("edc581")
	title.add_theme_font_size_override("font_size",19)
	form.add_child(title)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation",18)
	grid.add_theme_constant_override("v_separation",7)
	form.add_child(grid)
	for spec in [
		["source","原文件","PNG   JPG   WEBP   GLB   BLEND   WAV   TTF   OTF"],
		["evidence","许可证据","UTF-8 许可原文或授权记录"],
		["id","稳定 ID","source.basalt"],
		["name","显示名","旧城玄武岩"],
		["author","原作者","作者或工作室"],
		["url","原始地址","https://"],
		["license","授权","如 CC0-1.0，按原文填写"],
		["usage","使用范围","商用、改编、署名与再分发条件"],
		["tags","标签","可选，用空格分隔"]]:
		var caption := Label.new()
		caption.text = spec[1]
		grid.add_child(caption)
		var row := HBoxContainer.new()
		grid.add_child(row)
		row.size_flags_horizontal = SIZE_EXPAND_FILL
		var edit := LineEdit.new()
		edit.placeholder_text = spec[2]
		edit.size_flags_horizontal = SIZE_EXPAND_FILL
		fields[spec[0]] = edit
		row.add_child(edit)
		if spec[0] in ["source","evidence"]:
			var choose := Button.new()
			choose.text = "浏览"
			row.add_child(choose)
			choose.pressed.connect(_pick.bind(edit,spec[0]=="source"))
	var controls := HBoxContainer.new()
	form.add_child(controls)
	for label in ["素材源","原画","参考图","声音源","字体"]:
		category.add_item(label)
	controls.add_child(category)
	var ver := Label.new()
	ver.text = "版本"
	controls.add_child(ver)
	version.min_value = 1
	version.max_value = 999999
	controls.add_child(version)
	var spacer := Control.new()
	spacer.size_flags_horizontal = SIZE_EXPAND_FILL
	controls.add_child(spacer)
	cancel.text = "返回"
	cancel.pressed.connect(hide)
	controls.add_child(cancel)
	submit.text = "校验并入库"
	submit.pressed.connect(_submit)
	controls.add_child(submit)
	result.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	result.custom_minimum_size.y = 43
	result.modulate = Color("edc581")
	form.add_child(result)
	add_child(picker)
	picker.access = FileDialog.ACCESS_FILESYSTEM
	picker.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	picker.file_selected.connect(func(path): target.text=path)
	set_process(false)
	hide()


func open() -> void:
	result.text = "仅登记已核对来源的素材。原文件、许可文本和版本记录将复制到项目，不会替换线上内容。"
	show()
	fields.source.grab_focus()


func _pick(edit: LineEdit, source: bool) -> void:
	target = edit
	picker.clear_filters()
	picker.add_filter("*.png,*.jpg,*.webp,*.glb,*.blend,*.wav,*.ttf,*.otf" if source else "*.txt,*.md")
	picker.popup_centered_ratio(0.8)


func _submit() -> void:
	if worker.is_started():
		return
	var args := PackedStringArray([repo.path_join("tools/atelier/intake.py"),"--preview" if dry_run else "--index"])
	for key in fields:
		var value: String = fields[key].text.strip_edges()
		if key != "tags" and value.is_empty():
			fields[key].grab_focus()
			result.text = "请补全必填项。"
			return
		if key in ["source","evidence"]:
			if not value.is_absolute_path() or not FileAccess.file_exists(value):
				result.text = "找不到文件，请选择本地文件。"
				return
			args.append(value)
		elif key == "tags":
			args.append("--tags")
			args.append_array(value.split(" ",false))
		else:
			args.append("--"+key+"="+value)
	submitted = fields.id.text.strip_edges()+".v"+str(int(version.value))
	args.append_array(["--version",str(int(version.value)),"--kind",category.text])
	if worker.start(_register.bind(LIBRARY.python_bin(repo),args)) != OK:
		result.text = "无法启动入库任务。"
		return
	submit.disabled = true
	cancel.disabled = true
	result.text = "校验原件、许可与重复项…"
	set_process(true)


func _register(python: String, args: PackedStringArray) -> Array:
	var output := []
	var code := OS.execute(python,args,output,true)
	return [code,"".join(output).strip_edges()]


func _process(_delta: float) -> void:
	if worker.is_alive():
		return
	set_process(false)
	var outcome: Array = worker.wait_to_finish()
	submit.disabled = false
	cancel.disabled = false
	if outcome[0] != 0:
		result.text = "登记失败   /   "+str(outcome[1]).left(200)
		result.tooltip_text = str(outcome[1])
		return
	if dry_run:
		result.text = "校验通过"
		return
	hide()
	indexed.emit(submitted)


func _exit_tree() -> void:
	if worker.is_started():
		worker.wait_to_finish()
