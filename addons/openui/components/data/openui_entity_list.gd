class_name OpenUIEntityListComponent
extends PanelContainer
## Crisp two-column key/value EntityList with hairline dividers, optional header & footer rows,
## and "default" | "small" density modes.

const _H = preload("res://addons/openui/components/content/openui_ui_helpers.gd")

var _list: VBoxContainer = null
var _rows_ui: Array = []


func _init() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 0)
	add_child(_list)


func apply_openui_props(props: Dictionary, ctx: Variant) -> void:
	var theme := _H.get_theme(ctx)
	var size_mode := _H.prop_str(props, "size", "default").strip_edges().to_lower()
	var is_small := (size_mode == "small")

	var sb := theme.make_panel("card", OpenUITheme.RADIUS_L, 1)
	sb.content_margin_left = 1
	sb.content_margin_right = 1
	sb.content_margin_top = 1
	sb.content_margin_bottom = 1
	add_theme_stylebox_override("panel", sb)

	var entries: Array = [] # [{left, right, rightVariant, kind}]
	if not is_small and typeof(props.get("header", null)) == TYPE_DICTIONARY:
		var hd: Dictionary = props["header"]
		entries.append({
			"left": _H.prop_str(hd, "left", ""),
			"right": _H.prop_str(hd, "right", ""),
			"rightVariant": _H.prop_str(hd, "rightVariant", "text"),
			"kind": "header",
		})

	for raw in _H.as_array(props.get("rows", [])):
		var rd := _H.extract_props(raw)
		if rd.is_empty():
			continue
		entries.append({
			"left": _H.prop_str(rd, "left", ""),
			"right": _H.prop_str(rd, "right", ""),
			"rightVariant": _H.prop_str(rd, "rightVariant", "text"),
			"kind": "row",
		})

	if not is_small and typeof(props.get("footer", null)) == TYPE_DICTIONARY:
		var fd: Dictionary = props["footer"]
		entries.append({
			"left": _H.prop_str(fd, "left", ""),
			"right": _H.prop_str(fd, "right", ""),
			"rightVariant": _H.prop_str(fd, "rightVariant", "text"),
			"kind": "footer",
		})

	while _rows_ui.size() > entries.size():
		var old_r: Dictionary = _rows_ui.pop_back()
		var w: Control = old_r["wrap"]
		_list.remove_child(w)
		w.queue_free()

	var pad_v := OpenUITheme.SPACE_XS if is_small else OpenUITheme.SPACE_S
	var pad_h := OpenUITheme.SPACE_M if is_small else OpenUITheme.SPACE_ML
	var font_sz := OpenUITheme.FONT_XS if is_small else OpenUITheme.FONT_SM

	for i in range(entries.size()):
		var entry: Dictionary = entries[i]
		var rui: Dictionary
		if i < _rows_ui.size():
			rui = _rows_ui[i]
		else:
			rui = _create_row()
			_rows_ui.append(rui)

		var kind := str(entry["kind"])
		var divider: ColorRect = rui["divider"]
		var bg_pnl: PanelContainer = rui["bg_panel"]
		var left_lbl: Label = rui["left_lbl"]
		var right_lbl: Label = rui["right_lbl"]

		divider.visible = (i > 0)
		divider.color = theme.border()

		var rsb := StyleBoxFlat.new()
		rsb.bg_color = theme.surface_sunk() if (kind == "header" or kind == "footer") else Color(0.0, 0.0, 0.0, 0.0)
		if kind == "header" and i == 0:
			OpenUITheme.apply_crisp_corners(rsb, OpenUITheme.RADIUS_L - 1, 24)
			rsb.corner_radius_bottom_left = 0
			rsb.corner_radius_bottom_right = 0
		elif kind == "footer" and i == entries.size() - 1:
			OpenUITheme.apply_crisp_corners(rsb, OpenUITheme.RADIUS_L - 1, 24)
			rsb.corner_radius_top_left = 0
			rsb.corner_radius_top_right = 0
		else:
			OpenUITheme.apply_crisp_corners(rsb, 0)
		rsb.content_margin_left = pad_h
		rsb.content_margin_right = pad_h
		rsb.content_margin_top = pad_v
		rsb.content_margin_bottom = pad_v
		bg_pnl.add_theme_stylebox_override("panel", rsb)

		left_lbl.text = str(entry["left"])
		left_lbl.add_theme_color_override("font_color", theme.text_primary() if (kind == "header" or kind == "footer") else theme.text_secondary())
		left_lbl.add_theme_font_size_override("font_size", font_sz)
		if kind == "header" or kind == "footer":
			left_lbl.add_theme_font_override("font", _H.bold_font())
		else:
			left_lbl.remove_theme_font_override("font")

		right_lbl.text = str(entry["right"])
		right_lbl.add_theme_color_override("font_color", theme.text_primary())
		right_lbl.add_theme_font_size_override("font_size", font_sz)
		if kind == "header" or kind == "footer" or str(entry["rightVariant"]) == "number":
			right_lbl.add_theme_font_override("font", _H.bold_font())
		else:
			right_lbl.remove_theme_font_override("font")


func _create_row() -> Dictionary:
	var wrap := VBoxContainer.new()
	wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	wrap.add_theme_constant_override("separation", 0)

	var divider := ColorRect.new()
	divider.custom_minimum_size = Vector2(0, 1)
	divider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	wrap.add_child(divider)

	var bg_pnl := PanelContainer.new()
	bg_pnl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	wrap.add_child(bg_pnl)

	var hb := HBoxContainer.new()
	hb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_theme_constant_override("separation", OpenUITheme.SPACE_M)
	bg_pnl.add_child(hb)

	var left_lbl := Label.new()
	left_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hb.add_child(left_lbl)

	var right_lbl := Label.new()
	right_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	right_lbl.size_flags_horizontal = Control.SIZE_SHRINK_END
	hb.add_child(right_lbl)

	_list.add_child(wrap)
	return {
		"wrap": wrap,
		"divider": divider,
		"bg_panel": bg_pnl,
		"left_lbl": left_lbl,
		"right_lbl": right_lbl,
	}
