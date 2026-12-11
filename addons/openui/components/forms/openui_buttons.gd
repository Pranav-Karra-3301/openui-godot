class_name OpenUIButtonsComponent
extends MarginContainer
## Button group container ("row" HFlowContainer or "column" VBoxContainer) preserving
## enclosing form_scope and form_name across streaming patches.

const _H = preload("res://addons/openui/components/content/openui_ui_helpers.gd")

var _mode: String = ""
var _inner: Container = null


func _init() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("margin_left", 0)
	add_theme_constant_override("margin_right", 0)
	add_theme_constant_override("margin_top", 0)
	add_theme_constant_override("margin_bottom", 0)
	_ensure_inner("row")


func _ensure_inner(mode: String) -> void:
	if _inner != null and _mode == mode:
		return
	var next_c: Container = VBoxContainer.new() if mode == "column" else HFlowContainer.new()
	next_c.name = "ButtonsInner"
	next_c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if _inner != null:
		for ch in _inner.get_children():
			var n: Node = ch
			_inner.remove_child(n)
			next_c.add_child(n)
		remove_child(_inner)
		_inner.queue_free()
	_inner = next_c
	_mode = mode
	add_child(_inner)


func apply_openui_props(props: Dictionary, ctx: Variant) -> void:
	var direction := _H.prop_str(props, "direction", "row").strip_edges().to_lower()
	if direction != "column":
		direction = "row"
	_ensure_inner(direction)

	if _inner is HFlowContainer:
		_inner.add_theme_constant_override("h_separation", OpenUITheme.SPACE_S)
		_inner.add_theme_constant_override("v_separation", OpenUITheme.SPACE_S)
	else:
		_inner.add_theme_constant_override("separation", OpenUITheme.SPACE_S)

	var btns := _H.as_array(props.get("buttons", []))
	if ctx != null and ctx.has_method("sync_children"):
		ctx.sync_children(_inner, "buttons", btns, _H.get_form_scope(ctx), _H.get_form_name(ctx))
