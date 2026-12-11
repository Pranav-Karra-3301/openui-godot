extends SceneTree
## Headless CLI script that exports OpenUIStandardLibrary to JSON Schema 2020-12
## LibrarySpec (`examples/server/openui-spec.json` by default).
##
## Usage:
##   godot --headless --path . --script res://tests/export_spec.gd [-- out_path]

const DEFAULT_OUT := "examples/server/openui-spec.json"


func _resolve_output_path() -> String:
	var user_args := OS.get_cmdline_user_args()
	for arg in user_args:
		var s := str(arg).strip_edges()
		if not s.is_empty() and not s.begins_with("-"):
			return s
	return DEFAULT_OUT


func _initialize() -> void:
	var std_lib_script: Script = load("res://addons/openui/components/standard_library.gd")
	if std_lib_script == null:
		printerr("[export_spec] Failed to load res://addons/openui/components/standard_library.gd")
		quit(1)
		return

	var lib: OpenUILibrary = std_lib_script.call("create")
	if lib == null:
		printerr("[export_spec] OpenUIStandardLibrary.create() returned null")
		quit(1)
		return

	var spec: Dictionary = lib.to_spec()
	# CRITICAL: sort_keys MUST be false so JSON Schema `properties` preserve exact
	# OpenUI Lang positional argument order!
	var json_text: String = JSON.stringify(spec, "  ", false) + "\n"

	var out_path := _resolve_output_path()
	var abs_path := out_path
	if not abs_path.is_absolute_path():
		if abs_path.begins_with("res://"):
			abs_path = ProjectSettings.globalize_path(abs_path)
		else:
			abs_path = ProjectSettings.globalize_path("res://" + abs_path)

	var parent_dir := abs_path.get_base_dir()
	if not DirAccess.dir_exists_absolute(parent_dir):
		var mk_err := DirAccess.make_dir_recursive_absolute(parent_dir)
		if mk_err != OK:
			printerr("[export_spec] Failed to create directory: %s (err=%d)" % [parent_dir, mk_err])
			quit(1)
			return

	var f := FileAccess.open(abs_path, FileAccess.WRITE)
	if f == null:
		printerr("[export_spec] Failed to open %s for writing (err=%d)" % [abs_path, FileAccess.get_open_error()])
		quit(1)
		return

	f.store_string(json_text)
	f.close()

	var comps: Dictionary = spec.get("components", {})
	var groups: Array = spec.get("componentGroups", [])
	var defs: Dictionary = (spec.get("schema", {}) as Dictionary).get("$defs", {})
	print("[export_spec] Exported %d components (%d $defs), %d groups, root=%s -> %s (%d bytes)" % [
		comps.size(),
		defs.size(),
		groups.size(),
		str(spec.get("root", "")),
		abs_path,
		json_text.to_utf8_buffer().size(),
	])
	quit(0)
