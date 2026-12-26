@tool
extends EditorPlugin

const TITLE := "烬月美术工坊"

func _enter_tree() -> void:
	add_tool_menu_item(TITLE, launch)

func _exit_tree() -> void:
	remove_tool_menu_item(TITLE)

func launch() -> void:
	var path := ProjectSettings.globalize_path("res://")
	var pid := OS.create_process(OS.get_executable_path(),["--path",path,"--resolution","1440x864","res://addons/art_atelier/workbench.tscn"])
	if pid < 0:
		push_error("美术工坊启动失败，请检查 Godot 可执行文件。")
