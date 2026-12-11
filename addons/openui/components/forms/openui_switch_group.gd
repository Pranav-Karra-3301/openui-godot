class_name OpenUISwitchGroupComponent
extends PanelContainer
## Group of CheckButton switch toggles with labels, descriptions, hairline dividers,
## surface variant ("clear"|"card"|"sunk"), and { [itemName]: bool } state sync.

const _H = preload("res://addons/openui/components/content/openui_ui_helpers.gd")

var _list: VBoxContainer = null
var _syncing: bool = false
var _field_name: String = ""
var _set_value: Callable = Callable()
var _last_ctx: Variant = null

var _rows: Array = [] # [{root, divider, title_lbl, desc_lbl, sw, item_name}]
var _state_map: Dictionary = {}


func _init() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL

	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 0)
	add_child(_list)


func apply_openui_props(props: Dictionary, ctx: Variant) -> void:
	_syncing = true
	_last_ctx = ctx
	var theme := _H.get_theme(ctx)
	_field_name = _H.prop_str(props, "name", "")
	var variant := _H.prop_str(props, "variant", "clear").strip_edges().to_lower()
	if variant.is_empty():
		variant = "clear"

	var sb := theme.make_panel(variant, OpenUITheme.RADIUS_L, 1)
	if variant == "clear":
		sb.content_margin_left = 0
		sb.content_margin_right = 0
		sb.content_margin_top = 0
		sb.content_margin_bottom = 0
	else:
		sb.content_margin_left = OpenUITheme.SPACE_ML
		sb.content_margin_right = OpenUITheme.SPACE_ML
		sb.content_margin_top = OpenUITheme.SPACE_XS
		sb.content_margin_bottom = OpenUITheme.SPACE_XS
	add_theme_stylebox_override("panel", sb)

	var raw_items := _H.as_array(props.get("items", []))
	var items: Array = []
	var defaults: Dictionary = {}
	for i in range(raw_items.size()):
		var p := _H.extract_props(raw_items[i])
		if p.is_empty():
			continue
		var iname := _H.prop_str(p, "name", "switch_%d" % i)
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
		var field: Dictionary = ctx.resolve_state_field(_field_name, props.get("value", null), "switch_group", defaults)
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
		_list.remove_child(node)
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
		var divider: ColorRect = row["divider"]
		var title_lbl: Label = row["title_lbl"]
		var desc_lbl: Label = row["desc_lbl"]
		var sw: CheckButton = row["sw"]

		divider.visible = (i > 0)
		divider.color = theme.border()

		title_lbl.text = str(item["label"])
		title_lbl.add_theme_color_override("font_color", theme.text_primary())
		title_lbl.add_theme_font_size_override("font_size", OpenUITheme.FONT_SM)

		var desc := str(item["description"])
		desc_lbl.text = desc
		desc_lbl.visible = not desc.is_empty()
		desc_lbl.add_theme_color_override("font_color", theme.text_secondary())
		desc_lbl.add_theme_font_size_override("font_size", OpenUITheme.FONT_XS)

		sw.disabled = streaming
		var checked := bool(_state_map.get(iname, false))
		if sw.button_pressed != checked:
			sw.button_pressed = checked

	_syncing = false


func _create_row(idx: int) -> Dictionary:
	var wrap := VBoxContainer.new()
	wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	wrap.add_theme_constant_override("separation", 0)

	var divider := ColorRect.new()
	divider.custom_minimum_size = Vector2(0, 1)
	divider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	wrap.add_child(divider)

	var margin := MarginContainer.new()
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	margin.add_theme_constant_override("margin_left", 0)
	margin.add_theme_constant_override("margin_right", 0)
	margin.add_theme_constant_override("margin_top", OpenUITheme.SPACE_S)
	margin.add_theme_constant_override("margin_bottom", OpenUITheme.SPACE_S)
	wrap.add_child(margin)

	var hb := HBoxContainer.new()
	hb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_theme_constant_override("separation", OpenUITheme.SPACE_M)
	margin.add_child(hb)

	var text_col := VBoxContainer.new()
	text_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text_col.add_theme_constant_override("separation", OpenUITheme.SPACE_3XS)
	hb.add_child(text_col)

	var title_lbl := Label.new()
	title_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text_col.add_child(title_lbl)

	var desc_lbl := Label.new()
	desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text_col.add_child(desc_lbl)

	var sw := CheckButton.new()
	sw.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	sw.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	sw.toggled.connect(func(pressed_state: bool) -> void:
		_on_switch_toggled(idx, pressed_state)
	)
	hb.add_child(sw)

	_list.add_child(wrap)
	return {
		"root": wrap,
		"divider": divider,
		"title_lbl": title_lbl,
		"desc_lbl": desc_lbl,
		"sw": sw,
		"item_name": "",
	}


func _on_switch_toggled(idx: int, pressed_state: bool) -> void:
	if _syncing or idx < 0 or idx >= _rows.size():
		return
	var iname := str((_rows[idx] as Dictionary)["item_name"])
	if iname.is_empty():
		return
	_state_map[iname] = pressed_state
	if _set_value.is_valid():
		_set_value.call(_state_map.duplicate())
