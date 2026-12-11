class_name OpenUIChipsComponent
extends HFlowContainer
## Toggleable pill Chips group ("single" | "multiple") in an HFlowContainer.

const _H = preload("res://addons/openui/components/content/openui_ui_helpers.gd")

var _syncing: bool = false
var _field_name: String = ""
var _registered_name: String = ""
var _mode: String = "multiple"
var _set_value: Callable = Callable()
var _last_ctx: Variant = null

var _buttons: Array = [] # Array of Button
var _values: Array = []  # Array of String
var _selected_single: String = ""
var _selected_multi: Array = []


func _init() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("h_separation", OpenUITheme.SPACE_S)
	add_theme_constant_override("v_separation", OpenUITheme.SPACE_S)


func _exit_tree() -> void:
	if not _registered_name.is_empty():
		_H.unregister_field_owned(_last_ctx, _registered_name, get_instance_id())
	_registered_name = ""


func _get_current_value() -> Variant:
	if _mode == "single":
		return _selected_single
	return _selected_multi.duplicate()


func apply_openui_props(props: Dictionary, ctx: Variant) -> void:
	_syncing = true
	var prev_ctx: Variant = _last_ctx
	var prev_scope: Variant = _H.get_form_scope(prev_ctx)
	var next_scope: Variant = _H.get_form_scope(ctx)
	_last_ctx = ctx
	var theme := _H.get_theme(ctx)

	var next_name := _H.prop_str(props, "name", "")
	if not _registered_name.is_empty() and (_registered_name != next_name or prev_scope != next_scope):
		_H.unregister_field_owned(prev_ctx if prev_ctx != null else ctx, _registered_name, get_instance_id())
		_registered_name = ""
	_field_name = next_name

	_mode = _H.prop_str(props, "type", "multiple").strip_edges().to_lower()
	if _mode != "single":
		_mode = "multiple"

	var raw_items := _H.as_array(props.get("items", []))
	var items: Array = []
	for i in range(raw_items.size()):
		var p := _H.extract_props(raw_items[i])
		if p.is_empty():
			continue
		var val := _H.prop_str(p, "value", "chip_%d" % i)
		items.append({
			"value": val,
			"label": _H.prop_str(p, "label", val),
			"icon": _H.icon_glyph(p.get("icon", null)),
			"disabled": _H.prop_bool(p, "disabled", false),
		})

	var raw_def: Variant = props.get("defaultValue", null)
	var default_val: Variant = "" if _mode == "single" else []
	if raw_def != null:
		if _mode == "single":
			if typeof(raw_def) == TYPE_ARRAY and not (raw_def as Array).is_empty():
				default_val = _H.format_scalar((raw_def as Array)[0])
			else:
				default_val = _H.format_scalar(raw_def)
		else:
			if typeof(raw_def) == TYPE_ARRAY:
				var arr: Array = []
				for x in (raw_def as Array):
					arr.append(_H.format_scalar(x))
				default_val = arr
			else:
				var s := _H.format_scalar(raw_def)
				default_val = [s] if not s.is_empty() else []

	_set_value = Callable()
	var resolved: Variant = default_val
	if ctx != null and ctx.has_method("resolve_state_field"):
		var field: Dictionary = ctx.resolve_state_field(_field_name, props.get("value", null), "chips", default_val)
		var sv: Variant = field.get("set_value", Callable())
		if sv is Callable:
			_set_value = sv
		var fv: Variant = field.get("value", null)
		if fv != null:
			resolved = fv

	if _mode == "single":
		if typeof(resolved) == TYPE_ARRAY:
			_selected_single = _H.format_scalar((resolved as Array)[0]) if not (resolved as Array).is_empty() else ""
		else:
			_selected_single = _H.format_scalar(resolved)
		_selected_multi = []
	else:
		_selected_single = ""
		_selected_multi = []
		if typeof(resolved) == TYPE_ARRAY:
			for x in (resolved as Array):
				var xs := _H.format_scalar(x)
				if not xs.is_empty() and not _selected_multi.has(xs):
					_selected_multi.append(xs)
		elif typeof(resolved) == TYPE_STRING and not (resolved as String).is_empty():
			_selected_multi.append(resolved as String)

	var streaming := _H.is_streaming(ctx)
	while _buttons.size() > items.size():
		var old_b: Button = _buttons.pop_back()
		remove_child(old_b)
		old_b.queue_free()

	_values = []
	for i in range(items.size()):
		var item: Dictionary = items[i]
		var val := str(item["value"])
		_values.append(val)

		var btn: Button
		if i < _buttons.size():
			btn = _buttons[i]
		else:
			btn = Button.new()
			btn.focus_mode = Control.FOCUS_ALL
			var captured_idx := i
			btn.pressed.connect(func() -> void:
				_on_chip_pressed(captured_idx)
			)
			add_child(btn)
			_buttons.append(btn)

		var glyph := str(item["icon"])
		var lbl := str(item["label"])
		btn.text = ("%s %s" % [glyph, lbl]) if not glyph.is_empty() else lbl
		btn.disabled = streaming or bool(item["disabled"])
		var is_active := (_selected_single == val) if _mode == "single" else _selected_multi.has(val)
		_H.apply_button_style(btn, theme, "primary" if is_active else "secondary", false, "small", OpenUITheme.RADIUS_FULL)

	var rules := _H.parse_rules_any(props.get("rules", null))
	if not _field_name.is_empty() and not rules.is_empty():
		_H.register_field_owned(ctx, _field_name, rules, _get_current_value, get_instance_id())
		_registered_name = _field_name
	elif not _registered_name.is_empty():
		_H.unregister_field_owned(ctx, _registered_name, get_instance_id())
		_registered_name = ""

	_syncing = false


func _on_chip_pressed(idx: int) -> void:
	if _syncing or idx < 0 or idx >= _values.size():
		return
	var val := str(_values[idx])
	var theme := _H.get_theme(_last_ctx)

	if _mode == "single":
		_selected_single = "" if _selected_single == val else val
		if _set_value.is_valid():
			_set_value.call(_selected_single)
	else:
		if _selected_multi.has(val):
			_selected_multi.erase(val)
		else:
			_selected_multi.append(val)
		if _set_value.is_valid():
			_set_value.call(_selected_multi.duplicate())

	for i in range(_buttons.size()):
		var b: Button = _buttons[i]
		var v := str(_values[i])
		var active := (_selected_single == v) if _mode == "single" else _selected_multi.has(v)
		_H.apply_button_style(b, theme, "primary" if active else "secondary", false, "small", OpenUITheme.RADIUS_FULL)

	if not _field_name.is_empty() and _last_ctx != null and _last_ctx.has_method("validate_field"):
		_last_ctx.validate_field(_field_name)
