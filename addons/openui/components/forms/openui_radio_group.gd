class_name OpenUIRadioGroupComponent
extends VBoxContainer
## Exclusive RadioGroup backed by Godot ButtonGroup + CheckBox rows with optional descriptions.

const _H = preload("res://addons/openui/components/content/openui_ui_helpers.gd")

var _syncing: bool = false
var _field_name: String = ""
var _registered_name: String = ""
var _set_value: Callable = Callable()
var _last_ctx: Variant = null

var _btn_group: ButtonGroup = null
var _rows: Array = [] # [{root, radio, desc_lbl, value}]
var _current_value: String = ""
var _radio_icon_cache: Dictionary = {}


func _init() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", OpenUITheme.SPACE_S)
	_btn_group = ButtonGroup.new()


func _exit_tree() -> void:
	if not _registered_name.is_empty():
		_H.unregister_field_owned(_last_ctx, _registered_name, get_instance_id())
	_registered_name = ""


func _get_current_value() -> Variant:
	return _current_value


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

	var raw_items := _H.as_array(props.get("items", []))
	var items: Array = []
	for i in range(raw_items.size()):
		var p := _H.extract_props(raw_items[i])
		if p.is_empty():
			continue
		var val := _H.prop_str(p, "value", "opt_%d" % i)
		items.append({
			"value": val,
			"label": _H.prop_str(p, "label", val),
			"description": _H.prop_str(p, "description", ""),
		})

	var def_val := _H.prop_str(props, "defaultValue", "")
	_set_value = Callable()
	var resolved_val := def_val
	if ctx != null and ctx.has_method("resolve_state_field"):
		var field: Dictionary = ctx.resolve_state_field(_field_name, props.get("value", null), "radio_group", def_val)
		var sv: Variant = field.get("set_value", Callable())
		if sv is Callable:
			_set_value = sv
		var fv: Variant = field.get("value", null)
		if fv != null:
			resolved_val = _H.format_scalar(fv)
	elif props.get("value", null) != null and not (props["value"] is OpenUITypes.ReactiveAssign):
		resolved_val = _H.format_scalar(props["value"])

	_current_value = resolved_val
	var streaming := _H.is_streaming(ctx)

	while _rows.size() > items.size():
		var old_r: Dictionary = _rows.pop_back()
		var node: Control = old_r["root"]
		remove_child(node)
		node.queue_free()

	for i in range(items.size()):
		var item: Dictionary = items[i]
		var val := str(item["value"])
		var row: Dictionary
		if i < _rows.size():
			row = _rows[i]
		else:
			row = _create_row(i)
			_rows.append(row)

		row["value"] = val
		var radio: CheckBox = row["radio"]
		var desc_lbl: Label = row["desc_lbl"]

		radio.text = str(item["label"])
		radio.disabled = streaming
		var is_sel := (val == _current_value)
		if radio.button_pressed != is_sel:
			radio.button_pressed = is_sel
		radio.add_theme_color_override("font_color", theme.text_primary())
		radio.add_theme_color_override("font_hover_color", theme.text_primary())
		radio.add_theme_color_override("font_pressed_color", theme.text_primary())
		radio.add_theme_color_override("font_disabled_color", theme.text_tertiary())
		radio.add_theme_font_size_override("font_size", OpenUITheme.FONT_SM)
		radio.add_theme_icon_override("radio_checked", _get_radio_icon(theme, true))
		radio.add_theme_icon_override("radio_unchecked", _get_radio_icon(theme, false))
		radio.add_theme_icon_override("radio_checked_disabled", _get_radio_icon(theme, true))
		radio.add_theme_icon_override("radio_unchecked_disabled", _get_radio_icon(theme, false))

		var desc := str(item["description"])
		desc_lbl.text = desc
		desc_lbl.visible = not desc.is_empty()
		desc_lbl.add_theme_color_override("font_color", theme.text_secondary())
		desc_lbl.add_theme_font_size_override("font_size", OpenUITheme.FONT_XS)

	var rules := _H.parse_rules_any(props.get("rules", null))
	if not _field_name.is_empty() and not rules.is_empty():
		_H.register_field_owned(ctx, _field_name, rules, _get_current_value, get_instance_id())
		_registered_name = _field_name
	elif not _registered_name.is_empty():
		_H.unregister_field_owned(ctx, _registered_name, get_instance_id())
		_registered_name = ""

	_syncing = false


func _create_row(idx: int) -> Dictionary:
	var vb := VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_theme_constant_override("separation", OpenUITheme.SPACE_3XS)

	var radio := CheckBox.new()
	radio.button_group = _btn_group
	radio.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	radio.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	radio.toggled.connect(func(pressed_state: bool) -> void:
		if pressed_state:
			_on_item_selected(idx)
	)
	vb.add_child(radio)

	var desc_margin := MarginContainer.new()
	desc_margin.add_theme_constant_override("margin_left", 26)
	desc_margin.add_theme_constant_override("margin_right", 0)
	desc_margin.add_theme_constant_override("margin_top", 0)
	desc_margin.add_theme_constant_override("margin_bottom", 0)
	vb.add_child(desc_margin)

	var desc_lbl := Label.new()
	desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	desc_margin.add_child(desc_lbl)

	add_child(vb)
	return {
		"root": vb,
		"radio": radio,
		"desc_lbl": desc_lbl,
		"value": "",
	}


func _on_item_selected(idx: int) -> void:
	if _syncing or idx < 0 or idx >= _rows.size():
		return
	var val := str((_rows[idx] as Dictionary)["value"])
	_current_value = val
	if _set_value.is_valid():
		_set_value.call(val)
	if not _field_name.is_empty() and _last_ctx != null and _last_ctx.has_method("validate_field"):
		_last_ctx.validate_field(_field_name)


func _get_radio_icon(theme: OpenUITheme, checked: bool) -> Texture2D:
	var key := "%s_%s" % [theme.mode, "1" if checked else "0"]
	if _radio_icon_cache.has(key):
		return _radio_icon_cache[key]
	var sz := 16
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var center := Vector2(7.5, 7.5)
	var ring_col: Color = theme.accent() if checked else theme.text_secondary()
	var fill_col: Color = theme.accent() if checked else theme.surface_sunk()
	var dot_col: Color = theme.accent_text()
	for y in range(sz):
		for x in range(sz):
			var d := Vector2(float(x), float(y)).distance_to(center)
			if checked:
				if d <= 3.0:
					img.set_pixel(x, y, dot_col)
				elif d <= 3.7:
					var t := clampf((d - 3.0) / 0.7, 0.0, 1.0)
					img.set_pixel(x, y, dot_col.lerp(fill_col, t))
				elif d <= 6.8:
					img.set_pixel(x, y, fill_col)
				elif d <= 7.6:
					var a := clampf(1.0 - (d - 6.8) / 0.8, 0.0, 1.0)
					img.set_pixel(x, y, Color(fill_col.r, fill_col.g, fill_col.b, fill_col.a * a))
			else:
				if d <= 5.2:
					img.set_pixel(x, y, fill_col)
				elif d <= 6.8:
					img.set_pixel(x, y, ring_col)
				elif d <= 7.6:
					var a := clampf(1.0 - (d - 6.8) / 0.8, 0.0, 1.0)
					img.set_pixel(x, y, Color(ring_col.r, ring_col.g, ring_col.b, ring_col.a * a))
	var tex := ImageTexture.create_from_image(img)
	_radio_icon_cache[key] = tex
	return tex
