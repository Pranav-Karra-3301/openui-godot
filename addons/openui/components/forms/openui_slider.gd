class_name OpenUISliderComponent
extends VBoxContainer
## Numeric HSlider input with live value readout badge, continuous/discrete modes,
## min/max captions, and seamless support for both scalar number and [number] reactive values.

const _H = preload("res://addons/openui/components/content/openui_ui_helpers.gd")

var _header_row: HBoxContainer = null
var _label_lbl: Label = null
var _value_pill: PanelContainer = null
var _value_lbl: Label = null
var _slider: HSlider = null
var _bounds_row: HBoxContainer = null
var _min_lbl: Label = null
var _max_lbl: Label = null

var _syncing: bool = false
var _field_name: String = ""
var _registered_name: String = ""
var _set_value: Callable = Callable()
var _last_ctx: Variant = null
var _store_as_array: bool = false
var _current_num: float = 0.0


func _init() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	set_meta("openui_flex_grow", true)
	add_theme_constant_override("separation", OpenUITheme.SPACE_XS)

	_header_row = HBoxContainer.new()
	_header_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(_header_row)

	_label_lbl = Label.new()
	_label_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_header_row.add_child(_label_lbl)

	_value_pill = PanelContainer.new()
	_header_row.add_child(_value_pill)

	_value_lbl = Label.new()
	_value_pill.add_child(_value_lbl)

	_slider = HSlider.new()
	_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_slider.custom_minimum_size = Vector2(0, 24)
	_slider.value_changed.connect(_on_slider_value_changed)
	add_child(_slider)

	_bounds_row = HBoxContainer.new()
	_bounds_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(_bounds_row)

	_min_lbl = Label.new()
	_min_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bounds_row.add_child(_min_lbl)

	_max_lbl = Label.new()
	_max_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_bounds_row.add_child(_max_lbl)


func _exit_tree() -> void:
	if not _registered_name.is_empty():
		_H.unregister_field_owned(_last_ctx, _registered_name, get_instance_id())
	_registered_name = ""


func _extract_number(v: Variant, fallback: float) -> float:
	if v == null:
		return fallback
	var t: int = typeof(v)
	if t == TYPE_INT or t == TYPE_FLOAT:
		return float(v)
	if t == TYPE_ARRAY and not (v as Array).is_empty():
		return _extract_number((v as Array)[0], fallback)
	if t == TYPE_STRING and (v as String).is_valid_float():
		return (v as String).to_float()
	return fallback


func _normalize_out_number(v: float) -> Variant:
	if is_equal_approx(v, round(v)) and absf(v) < 1e15:
		return int(round(v))
	return snappedf(v, 0.0001)


func _get_current_value() -> Variant:
	return _normalize_out_number(_current_num)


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

	var min_v := _H.prop_float(props, "min", 0.0)
	var max_v := _H.prop_float(props, "max", 100.0)
	if max_v <= min_v:
		max_v = min_v + 100.0
	var step_v := _H.prop_float(props, "step", 1.0)
	if step_v <= 0.0:
		step_v = 1.0
	var variant := _H.prop_str(props, "variant", "continuous").strip_edges().to_lower()
	var lbl := _H.prop_str(props, "label", "")

	_slider.min_value = min_v
	_slider.max_value = max_v
	_slider.step = step_v
	_slider.editable = not _H.is_streaming(ctx)
	if variant == "discrete":
		var count := int(round((max_v - min_v) / step_v)) + 1
		_slider.tick_count = clampi(count, 0, 21)
		_slider.ticks_on_borders = true
	else:
		_slider.tick_count = 0

	# Support reactive binding in EITHER `value` OR `defaultValue` (handles both react-ui and shorthand)
	var raw_val_prop: Variant = props.get("value", null)
	var raw_def_prop: Variant = props.get("defaultValue", null)
	var binding_prop: Variant = raw_val_prop
	if binding_prop == null and raw_def_prop is OpenUITypes.ReactiveAssign:
		binding_prop = raw_def_prop

	var fallback_num := min_v
	if raw_def_prop != null and not (raw_def_prop is OpenUITypes.ReactiveAssign):
		fallback_num = _extract_number(raw_def_prop, min_v)
	var default_payload: Variant = [fallback_num] if typeof(raw_def_prop) == TYPE_ARRAY else fallback_num

	_set_value = Callable()
	var resolved: Variant = default_payload
	if ctx != null and ctx.has_method("resolve_state_field"):
		var field: Dictionary = ctx.resolve_state_field(_field_name, binding_prop, "slider", default_payload)
		var sv: Variant = field.get("set_value", Callable())
		if sv is Callable:
			_set_value = sv
		var fv: Variant = field.get("value", null)
		if fv != null:
			resolved = fv
	elif binding_prop != null and not (binding_prop is OpenUITypes.ReactiveAssign):
		resolved = binding_prop

	_store_as_array = (typeof(resolved) == TYPE_ARRAY)
	_current_num = clampf(_extract_number(resolved, fallback_num), min_v, max_v)
	if not is_equal_approx(_slider.value, _current_num):
		_slider.value = _current_num

	# Style header, value pill, and min/max bounds
	_label_lbl.text = lbl
	_label_lbl.visible = not lbl.is_empty()
	_label_lbl.add_theme_color_override("font_color", theme.text_secondary())
	_label_lbl.add_theme_font_size_override("font_size", OpenUITheme.FONT_XS)

	var pill_sb := theme.make_tag("brand", OpenUITheme.RADIUS_PILL)
	_value_pill.add_theme_stylebox_override("panel", pill_sb)
	_value_lbl.text = _H.format_scalar(_normalize_out_number(_current_num))
	_value_lbl.add_theme_color_override("font_color", theme.semantic_text("brand"))
	_value_lbl.add_theme_font_override("font", _H.bold_font())
	_value_lbl.add_theme_font_size_override("font_size", OpenUITheme.FONT_XS)

	_min_lbl.text = _H.format_scalar(_normalize_out_number(min_v))
	_min_lbl.add_theme_color_override("font_color", theme.text_tertiary())
	_min_lbl.add_theme_font_size_override("font_size", OpenUITheme.FONT_2XS)

	_max_lbl.text = _H.format_scalar(_normalize_out_number(max_v))
	_max_lbl.add_theme_color_override("font_color", theme.text_tertiary())
	_max_lbl.add_theme_font_size_override("font_size", OpenUITheme.FONT_2XS)

	var rules := _H.parse_rules_any(props.get("rules", null))
	if not _field_name.is_empty() and not rules.is_empty():
		_H.register_field_owned(ctx, _field_name, rules, _get_current_value, get_instance_id())
		_registered_name = _field_name
	elif not _registered_name.is_empty():
		_H.unregister_field_owned(ctx, _registered_name, get_instance_id())
		_registered_name = ""

	_syncing = false


func _on_slider_value_changed(val: float) -> void:
	_current_num = val
	var norm: Variant = _normalize_out_number(val)
	_value_lbl.text = _H.format_scalar(norm)
	if _syncing:
		return
	if _set_value.is_valid():
		if _store_as_array:
			_set_value.call([norm])
		else:
			_set_value.call(norm)
	if not _field_name.is_empty() and _last_ctx != null and _last_ctx.has_method("validate_field"):
		_last_ctx.validate_field(_field_name)
