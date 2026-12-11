class_name OpenUICheckBoxGroupComponent
extends VBoxContainer
## Vertical CheckBoxGroup with labels and optional muted descriptions,
## storing { [itemName]: bool } in form or reactive $binding state.

const _H = preload("res://addons/openui/components/content/openui_ui_helpers.gd")

var _syncing: bool = false
var _field_name: String = ""
var _registered_name: String = ""
var _set_value: Callable = Callable()
var _last_ctx: Variant = null

var _rows: Array = [] # [{root, cb, desc_lbl, item_name}]
var _state_map: Dictionary = {}
var _checkbox_icon_cache: Dictionary = {}


func _init() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", OpenUITheme.SPACE_S)


func _exit_tree() -> void:
	if not _registered_name.is_empty():
		_H.unregister_field_owned(_last_ctx, _registered_name, get_instance_id())
	_registered_name = ""


func _get_current_value() -> Variant:
	return _state_map.duplicate()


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
	var defaults: Dictionary = {}
	for i in range(raw_items.size()):
		var p := _H.extract_props(raw_items[i])
		if p.is_empty():
			continue
		var iname := _H.prop_str(p, "name", "item_%d" % i)
		var def_checked := _H.prop_bool(p, "defaultChecked", false)
		defaults[iname] = def_checked
		items.append({
			"name": iname,
			"label": _H.prop_str(p, "label", iname),
			"description": _H.prop_str(p, "description", ""),
			"defaultChecked": def_checked,
		})

	_set_value = Callable()
	var resolved_dict: Dictionary = defaults.duplicate()
	if ctx != null and ctx.has_method("resolve_state_field"):
		var field: Dictionary = ctx.resolve_state_field(_field_name, props.get("value", null), "checkbox_group", defaults)
		var sv: Variant = field.get("set_value", Callable())
		if sv is Callable:
			_set_value = sv
		var fv: Variant = field.get("value", null)
		if typeof(fv) == TYPE_DICTIONARY:
			var d: Dictionary = fv
			for k in d:
				resolved_dict[str(k)] = bool(d[k])
	elif typeof(props.get("value", null)) == TYPE_DICTIONARY:
		var d: Dictionary = props["value"]
		for k in d:
			resolved_dict[str(k)] = bool(d[k])

	_state_map = resolved_dict
	var streaming := _H.is_streaming(ctx)

	while _rows.size() > items.size():
		var old_r: Dictionary = _rows.pop_back()
		var node: Control = old_r["root"]
		remove_child(node)
		node.queue_free()

	for i in range(items.size()):
		var item: Dictionary = items[i]
		var iname := str(item["name"])
		var row: Dictionary
		if i < _rows.size():
			row = _rows[i]
		else:
			row = _create_row(i)
			_rows.append(row)

		row["item_name"] = iname
		var cb: CheckBox = row["cb"]
		var desc_lbl: Label = row["desc_lbl"]

		cb.text = str(item["label"])
		cb.disabled = streaming
		var checked := bool(_state_map.get(iname, false))
		if cb.button_pressed != checked:
			cb.button_pressed = checked
		cb.add_theme_color_override("font_color", theme.text_primary())
		cb.add_theme_color_override("font_hover_color", theme.text_primary())
		cb.add_theme_color_override("font_pressed_color", theme.text_primary())
		cb.add_theme_color_override("font_disabled_color", theme.text_tertiary())
		cb.add_theme_font_size_override("font_size", OpenUITheme.FONT_SM)
		cb.add_theme_icon_override("checked", _get_checkbox_icon(theme, true))
		cb.add_theme_icon_override("unchecked", _get_checkbox_icon(theme, false))
		cb.add_theme_icon_override("checked_disabled", _get_checkbox_icon(theme, true))
		cb.add_theme_icon_override("unchecked_disabled", _get_checkbox_icon(theme, false))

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

	var cb := CheckBox.new()
	cb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cb.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	cb.toggled.connect(func(pressed_state: bool) -> void:
		_on_item_toggled(idx, pressed_state)
	)
	vb.add_child(cb)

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
		"cb": cb,
		"desc_lbl": desc_lbl,
		"item_name": "",
	}


func _on_item_toggled(idx: int, pressed_state: bool) -> void:
	if _syncing or idx < 0 or idx >= _rows.size():
		return
	var iname := str((_rows[idx] as Dictionary)["item_name"])
	if iname.is_empty():
		return
	_state_map[iname] = pressed_state
	if _set_value.is_valid():
		_set_value.call(_state_map.duplicate())
	if not _field_name.is_empty() and _last_ctx != null and _last_ctx.has_method("validate_field"):
		_last_ctx.validate_field(_field_name)


func _dist_to_seg(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var len_sq := ab.length_squared()
	if len_sq <= 0.000001:
		return p.distance_to(a)
	var t := clampf((p - a).dot(ab) / len_sq, 0.0, 1.0)
	return p.distance_to(a + ab * t)


func _get_checkbox_icon(theme: OpenUITheme, checked: bool) -> Texture2D:
	var key := "%s_%s" % [theme.mode, "1" if checked else "0"]
	if _checkbox_icon_cache.has(key):
		return _checkbox_icon_cache[key]
	var sz := 16
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var center := Vector2(7.5, 7.5)
	var half_ext := 6.8
	var corner_r := 3.2
	var inner_ext := Vector2(half_ext - corner_r, half_ext - corner_r)
	var fill_col: Color = theme.accent() if checked else theme.surface_sunk()
	var border_col: Color = theme.text_secondary()
	var check_col: Color = theme.accent_text()
	var p0 := Vector2(3.8, 7.8)
	var p1 := Vector2(6.3, 10.4)
	var p2 := Vector2(11.6, 5.0)

	for y in range(sz):
		for x in range(sz):
			var pt := Vector2(float(x), float(y))
			var q := Vector2(absf(pt.x - center.x), absf(pt.y - center.y)) - inner_ext
			var sdf := Vector2(maxf(q.x, 0.0), maxf(q.y, 0.0)).length() + minf(maxf(q.x, q.y), 0.0) - corner_r
			if sdf > 0.8:
				continue
			var outer_aa := clampf(1.0 - maxf(sdf, 0.0) / 0.8, 0.0, 1.0)
			var col: Color
			if checked:
				var d_check := minf(_dist_to_seg(pt, p0, p1), _dist_to_seg(pt, p1, p2))
				if d_check <= 0.85:
					col = check_col
				elif d_check <= 1.65:
					col = check_col.lerp(fill_col, (d_check - 0.85) / 0.80)
				else:
					col = fill_col
			else:
				if sdf <= -1.75:
					col = fill_col
				elif sdf <= -1.15:
					col = fill_col.lerp(border_col, (sdf + 1.75) / 0.60)
				else:
					col = border_col
			img.set_pixel(x, y, Color(col.r, col.g, col.b, col.a * outer_aa))

	var tex := ImageTexture.create_from_image(img)
	_checkbox_icon_cache[key] = tex
	return tex
