@tool
extends EditorPlugin

const _ICON_PATH := "res://addons/openui/icon.svg"
const _VIEW_SCRIPT: Script = preload("res://addons/openui/runtime/openui_view.gd")
const _SSE_SCRIPT: Script = preload("res://addons/openui/runtime/sse_client.gd")
const _STD_LIB_SCRIPT: Script = preload("res://addons/openui/components/standard_library.gd")

const _EXPORT_MENU_ITEM := "Export OpenUI Library Spec..."
const _EXPORT_PATH := "res://openui-spec.json"
const _PREVIEW_DOCK_SCENE_PATH := "res://addons/openui/editor/openui_preview_dock.tscn"

var _preview_dock: Control = null


static func load_icon() -> Texture2D:
	if FileAccess.file_exists(_ICON_PATH + ".import") and ResourceLoader.exists(_ICON_PATH, "Texture2D"):
		var res := ResourceLoader.load(_ICON_PATH, "Texture2D")
		if res is Texture2D:
			return res as Texture2D
	var abs_icon := ProjectSettings.globalize_path(_ICON_PATH)
	if FileAccess.file_exists(abs_icon):
		var img := Image.load_from_file(abs_icon)
		if img != null and not img.is_empty():
			return ImageTexture.create_from_image(img)
	return null


static func export_spec_to(export_path: String = _EXPORT_PATH) -> bool:
	var lib: OpenUILibrary = _STD_LIB_SCRIPT.call("create")
	if lib == null:
		push_error("[OpenUI] Failed to instantiate OpenUIStandardLibrary.")
		return false

	var json_text: String = lib.to_spec_json() + "\n"
	var file := FileAccess.open(export_path, FileAccess.WRITE)
	if file == null:
		push_error("[OpenUI] Failed to write %s (err=%d)" % [export_path, FileAccess.get_open_error()])
		return false

	file.store_string(json_text)
	file.close()

	var abs_path := ProjectSettings.globalize_path(export_path)
	print("[OpenUI] Exported library spec -> %s (%d bytes)" % [abs_path, json_text.to_utf8_buffer().size()])
	return true


func _enter_tree() -> void:
	var icon := load_icon()
	add_custom_type("OpenUIView", "Control", _VIEW_SCRIPT, icon)
	add_custom_type("OpenUISSEClient", "Node", _SSE_SCRIPT, icon)
	add_tool_menu_item(_EXPORT_MENU_ITEM, _on_export_spec)

	if Engine.is_editor_hint() and ResourceLoader.exists(_PREVIEW_DOCK_SCENE_PATH):
		var dock_scene := ResourceLoader.load(_PREVIEW_DOCK_SCENE_PATH) as PackedScene
		if dock_scene != null:
			var inst := dock_scene.instantiate()
			if inst is Control:
				_preview_dock = inst as Control
				add_control_to_bottom_panel(_preview_dock, "OpenUI Preview")
			elif inst != null:
				inst.queue_free()


func _exit_tree() -> void:
	if _preview_dock != null:
		if is_instance_valid(_preview_dock):
			remove_control_from_bottom_panel(_preview_dock)
			_preview_dock.queue_free()
		_preview_dock = null
	remove_tool_menu_item(_EXPORT_MENU_ITEM)
	remove_custom_type("OpenUISSEClient")
	remove_custom_type("OpenUIView")


func _on_export_spec() -> void:
	if not export_spec_to(_EXPORT_PATH):
		return

	if Engine.is_editor_hint():
		var ei := get_editor_interface()
		if ei != null:
			var fs := ei.get_resource_filesystem()
			if fs != null:
				fs.scan()
