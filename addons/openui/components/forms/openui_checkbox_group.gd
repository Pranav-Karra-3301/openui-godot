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
