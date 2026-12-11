class_name OpenUISelectComponent
extends OptionButton
## Native Godot 4 OptionButton Select preserving selection and popup state across
## streaming updates, with reactive $binding / form scope integration and validation.

const _H = preload("res://addons/openui/components/content/openui_ui_helpers.gd")

var _syncing: bool = false
var _field_name: String = ""
var _registered_name: String = ""
var _set_value: Callable = Callable()
var _last_ctx: Variant = null
var _bound_scope: Variant = null

var _item_values: Array = []
var _has_placeholder: bool = false
var _options_signature: String = ""
var _current_value: String = ""


func _init() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	set_meta("openui_flex_grow", true)
	custom_minimum_size = Vector2(0, 38)
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	item_selected.connect(_on_item_selected)


func _exit_tree() -> void:
	_disconnect_scope()
	if not _registered_name.is_empty():
		_H.unregister_field_owned(_last_ctx, _registered_name, get_instance_id())
	_registered_name = ""


func _disconnect_scope() -> void:
	if _bound_scope != null and is_instance_valid(_bound_scope):
		if _bound_scope.has_signal("errors_changed") and _bound_scope.is_connected("errors_changed", _on_errors_changed):
			_bound_scope.disconnect("errors_changed", _on_errors_changed)
	_bound_scope = null


func _connect_scope(scope: Variant) -> void:
	if _bound_scope == scope:
		return
	_disconnect_scope()
	_bound_scope = scope
	if _bound_scope != null and is_instance_valid(_bound_scope) and _bound_scope.has_signal("errors_changed"):
		if not _bound_scope.is_connected("errors_changed", _on_errors_changed):
			_bound_scope.connect("errors_changed", _on_errors_changed)


func _on_errors_changed(_arg: Variant = null) -> void:
	_refresh_style()


func _refresh_style() -> void:
	var theme := _H.get_theme(_last_ctx)
	var err := ""
	if not _field_name.is_empty():
		if _bound_scope != null and is_instance_valid(_bound_scope) and _bound_scope.has_method("get_error"):
			err = str(_bound_scope.get_error(_field_name))
		elif _last_ctx != null and _last_ctx.has_method("get_field_error"):
			err = str(_last_ctx.get_field_error(_field_name))
	var has_err := not err.is_empty()
	add_theme_stylebox_override("normal", theme.make_input("error" if has_err else "normal", OpenUITheme.RADIUS_M))
	add_theme_stylebox_override("hover", theme.make_input("error" if has_err else "hover", OpenUITheme.RADIUS_M))
	add_theme_stylebox_override("pressed", theme.make_input("error" if has_err else "focus", OpenUITheme.RADIUS_M))
	add_theme_stylebox_override("disabled", theme.make_input("disabled", OpenUITheme.RADIUS_M))
	add_theme_stylebox_override("focus", theme.make_button("secondary", "focus", has_err, OpenUITheme.RADIUS_M))
	add_theme_color_override("font_color", theme.text_tertiary() if _current_value.is_empty() and _has_placeholder else theme.text_primary())
	add_theme_color_override("font_hover_color", theme.text_primary())
	add_theme_color_override("font_pressed_color", theme.text_primary())
	add_theme_color_override("font_disabled_color", theme.text_tertiary())
	add_theme_font_size_override("font_size", OpenUITheme.FONT_SM)


func _get_current_value() -> Variant:
	return _current_value


func apply_openui_props(props: Dictionary, ctx: Variant) -> void:
	_syncing = true
	var prev_ctx: Variant = _last_ctx
	var prev_scope: Variant = _H.get_form_scope(prev_ctx)
	var next_scope: Variant = _H.get_form_scope(ctx)
	_last_ctx = ctx

	var next_name := _H.prop_str(props, "name", "")
	if not _registered_name.is_empty() and (_registered_name != next_name or prev_scope != next_scope):
		_H.unregister_field_owned(prev_ctx if prev_ctx != null else ctx, _registered_name, get_instance_id())
		_registered_name = ""
	_field_name = next_name

	var ph := _H.prop_str(props, "placeholder", "")
	var raw_items := _H.as_array(props.get("items", []))
	var parsed_items: Array = []
	var sig_parts: PackedStringArray = PackedStringArray([ph])
	for raw in raw_items:
		var p := _H.extract_props(raw)
		if p.is_empty():
			continue
		var val := _H.prop_str(p, "value", "")
		var lbl := _H.prop_str(p, "label", val)
		parsed_items.append({ "value": val, "label": lbl })
		sig_parts.append("%s=%s" % [val, lbl])

	var next_sig := "|".join(sig_parts)
	if next_sig != _options_signature:
		_options_signature = next_sig
		clear()
		_item_values = []
		_has_placeholder = not ph.is_empty()
		if _has_placeholder:
			add_item(ph)
			set_item_disabled(0, true)
			_item_values.append("")
		for item in parsed_items:
			var d: Dictionary = item
			add_item(str(d["label"]))
			_item_values.append(str(d["value"]))

	disabled = _H.is_streaming(ctx)

	var sz := _H.prop_str(props, "size", "medium").strip_edges().to_lower()
	match sz:
		"small", "sm":
			custom_minimum_size = Vector2(0, 32)
		"large", "lg":
			custom_minimum_size = Vector2(0, 44)
		_:
			custom_minimum_size = Vector2(0, 38)

	_set_value = Callable()
	var resolved_val := ""
	if ctx != null and ctx.has_method("resolve_state_field"):
		var field: Dictionary = ctx.resolve_state_field(_field_name, props.get("value", null), "select", "")
		var sv: Variant = field.get("set_value", Callable())
		if sv is Callable:
			_set_value = sv
		resolved_val = _H.format_scalar(field.get("value", ""))
	elif props.get("value", null) != null and not (props["value"] is OpenUITypes.ReactiveAssign):
		resolved_val = _H.format_scalar(props["value"])

	_current_value = resolved_val
	var target_idx := -1
	var start_idx := 1 if _has_placeholder else 0
	for i in range(start_idx, _item_values.size()):
		if str(_item_values[i]) == resolved_val:
			target_idx = i
			break

	if target_idx >= 0:
		if selected != target_idx:
			select(target_idx)
	elif _has_placeholder and item_count > 0:
		if selected != 0:
			select(0)
	elif selected != -1:
		select(-1)

	_connect_scope(_H.get_form_scope(ctx))

	var rules := _H.parse_rules_any(props.get("rules", null))
	if not _field_name.is_empty() and not rules.is_empty():
		_H.register_field_owned(ctx, _field_name, rules, _get_current_value, get_instance_id())
		_registered_name = _field_name
	elif not _registered_name.is_empty():
		_H.unregister_field_owned(ctx, _registered_name, get_instance_id())
		_registered_name = ""

	_refresh_style()
	_syncing = false


func _on_item_selected(index: int) -> void:
	if _syncing:
		return
	if index < 0 or index >= _item_values.size():
		return
	if _has_placeholder and index == 0:
		return
	var val := str(_item_values[index])
	_current_value = val
	if _set_value.is_valid():
		_set_value.call(val)
	if not _field_name.is_empty() and _last_ctx != null and _last_ctx.has_method("validate_field"):
		_last_ctx.validate_field(_field_name)
	_refresh_style()
