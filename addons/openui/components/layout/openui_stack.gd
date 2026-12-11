class_name OpenUIStackComponent
extends MarginContainer
## Native Godot 4 flex Stack container supporting column, row, and wrapped row layouts
## while preserving child instances in place across streaming patches.

const _H = preload("res://addons/openui/components/content/openui_ui_helpers.gd")

var _layout_mode: String = "" # "column" | "row" | "row_wrap"
var _inner: Container = null


func _init() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("margin_left", 0)
	add_theme_constant_override("margin_right", 0)
	add_theme_constant_override("margin_top", 0)
	add_theme_constant_override("margin_bottom", 0)
	_ensure_container("column")


func _ensure_container(mode: String) -> void:
	if _inner != null and _layout_mode == mode:
		return
	var next_container: Container = null
	match mode:
		"row_wrap":
			next_container = HFlowContainer.new()
		"row":
			next_container = HBoxContainer.new()
		_:
			next_container = VBoxContainer.new()

	next_container.name = "StackInner"
	next_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	next_container.size_flags_vertical = Control.SIZE_EXPAND_FILL

	if _inner != null:
		var existing: Array = _inner.get_children()
		for ch in existing:
			var n: Node = ch
			_inner.remove_child(n)
			next_container.add_child(n)
		remove_child(_inner)
		_inner.queue_free()

	_inner = next_container
	_layout_mode = mode
	add_child(_inner)


func apply_openui_props(props: Dictionary, ctx: Variant) -> void:
	var theme := _H.get_theme(ctx)
	var direction := _H.prop_str(props, "direction", "column").strip_edges().to_lower()
	if direction != "row":
		direction = "column"
	var wrap := _H.prop_bool(props, "wrap", false)
	var mode := "row_wrap" if (direction == "row" and wrap) else direction
	_ensure_container(mode)

	var gap_token := _H.prop_str(props, "gap", "m")
	var sep := theme.space(gap_token)
	if _inner is HFlowContainer:
		_inner.add_theme_constant_override("h_separation", sep)
		_inner.add_theme_constant_override("v_separation", sep)
	else:
		_inner.add_theme_constant_override("separation", sep)

	var justify := _H.prop_str(props, "justify", "start").strip_edges().to_lower()
	if _inner is BoxContainer:
		var box := _inner as BoxContainer
		match justify:
			"center":
				box.alignment = BoxContainer.ALIGNMENT_CENTER
			"end":
				box.alignment = BoxContainer.ALIGNMENT_END
			_:
				box.alignment = BoxContainer.ALIGNMENT_BEGIN
	elif _inner is HFlowContainer:
		var flow := _inner as HFlowContainer
		match justify:
			"center":
				flow.alignment = FlowContainer.ALIGNMENT_CENTER
			"end":
				flow.alignment = FlowContainer.ALIGNMENT_END
			_:
				flow.alignment = FlowContainer.ALIGNMENT_BEGIN

	var children_arr := _H.as_array(props.get("children", []))
	if ctx != null and ctx.has_method("sync_children"):
		ctx.sync_children(_inner, "children", children_arr, _H.get_form_scope(ctx), _H.get_form_name(ctx))

	var align := _H.prop_str(props, "align", "stretch").strip_edges().to_lower()
	_apply_child_alignment(mode, align, justify)


func _apply_child_alignment(mode: String, align: String, justify: String) -> void:
	if _inner == null:
		return
	var distribute := justify in ["between", "around", "evenly"]
	for ch in _inner.get_children():
		if not (ch is Control):
			continue
		var c := ch as Control
		if mode == "column":
			match align:
				"start":
					c.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
				"center":
					c.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
				"end":
					c.size_flags_horizontal = Control.SIZE_SHRINK_END
				_:
					c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		elif mode == "row":
			match align:
				"start":
					c.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
				"center":
					c.size_flags_vertical = Control.SIZE_SHRINK_CENTER
				"end":
					c.size_flags_vertical = Control.SIZE_SHRINK_END
				_:
					c.size_flags_vertical = Control.SIZE_FILL
			if bool(c.get_meta("openui_flex_grow", false)) or distribute:
				c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			else:
				c.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		else:
			# row_wrap
			match align:
				"center":
					c.size_flags_vertical = Control.SIZE_SHRINK_CENTER
				"end":
					c.size_flags_vertical = Control.SIZE_SHRINK_END
				"stretch":
					c.size_flags_vertical = Control.SIZE_FILL
				_:
					c.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
			c.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
