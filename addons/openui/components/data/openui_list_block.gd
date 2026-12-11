class_name OpenUIListBlockComponent
extends PanelContainer
## Interactive numbered or image ListBlock of ListItems with hairline dividers,
## hover highlight, action labels, and chevron navigation on actionable rows.

const _H = preload("res://addons/openui/components/content/openui_ui_helpers.gd")

var _list: VBoxContainer = null
var _rows_ui: Array = [] # [{wrap, divider, row_btn, badge_pnl, badge_lbl, title_lbl, sub_lbl, action_lbl, chevron_lbl, action, trigger_label}]
var _last_ctx: Variant = null


func _init() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 0)
	add_child(_list)


func apply_openui_props(props: Dictionary, ctx: Variant) -> void:
	_last_ctx = ctx
	var theme := _H.get_theme(ctx)
	var variant := _H.prop_str(props, "variant", "number").strip_edges().to_lower()
	var size_mode := _H.prop_str(props, "size", "default").strip_edges().to_lower()
	var is_small := (size_mode == "small")

	var sb := theme.make_panel("card", OpenUITheme.RADIUS_XL, 1)
	sb.content_margin_left = 1
	sb.content_margin_right = 1
	sb.content_margin_top = 1
	sb.content_margin_bottom = 1
	add_theme_stylebox_override("panel", sb)

	var items: Array = []
	for raw in _H.as_array(props.get("items", [])):
		var p := _H.extract_props(raw)
		if p.is_empty():
			continue
		items.append({
			"title": _H.prop_str(p, "title", ""),
			"subtitle": _H.prop_str(p, "subtitle", ""),
			"image": p.get("image", null),
			"actionLabel": _H.prop_str(p, "actionLabel", ""),
			"action": p.get("action", null),
		})

	while _rows_ui.size() > items.size():
		var old_r: Dictionary = _rows_ui.pop_back()
		var w: Control = old_r["wrap"]
		_list.remove_child(w)
		w.queue_free()

	var streaming := _H.is_streaming(ctx)
	var pad_v := OpenUITheme.SPACE_S if is_small else OpenUITheme.SPACE_M
	var pad_h := OpenUITheme.SPACE_M if is_small else OpenUITheme.SPACE_ML

	for i in range(items.size()):
		var item: Dictionary = items[i]
		var rui: Dictionary
		if i < _rows_ui.size():
			rui = _rows_ui[i]
		else:
			rui = _create_row(i)
			_rows_ui.append(rui)

		var divider: ColorRect = rui["divider"]
		var row_panel: PanelContainer = rui["row_panel"]
		var row_btn: Button = rui["row_btn"]
		var badge_pnl: PanelContainer = rui["badge_pnl"]
		var badge_lbl: Label = rui["badge_lbl"]
		var title_lbl: Label = rui["title_lbl"]
		var sub_lbl: Label = rui["sub_lbl"]
		var action_lbl: Label = rui["action_lbl"]
		var chevron_lbl: Label = rui["chevron_lbl"]

		var title := str(item["title"])
		var subtitle := str(item["subtitle"])
		var act_lbl := str(item["actionLabel"])
		var act_val: Variant = item["action"]
		var has_action := (act_val != null)

		rui["action"] = act_val
		rui["trigger_label"] = act_lbl if not act_lbl.is_empty() else title

		divider.visible = (i > 0)
		divider.color = theme.border()

		var panel_sb := StyleBoxFlat.new()
		panel_sb.bg_color = Color(0.0, 0.0, 0.0, 0.0)
		panel_sb.content_margin_left = pad_h
		panel_sb.content_margin_right = pad_h
		panel_sb.content_margin_top = pad_v
		panel_sb.content_margin_bottom = pad_v
		row_panel.add_theme_stylebox_override("panel", panel_sb)

		# Clickable overlay button
		row_btn.visible = has_action
		row_btn.disabled = streaming
		var btn_n := StyleBoxEmpty.new()
		var btn_h := StyleBoxFlat.new()
		var btn_p := StyleBoxFlat.new()
		var is_first := (i == 0)
		var is_last := (i == items.size() - 1)
		var hover_r := (OpenUITheme.RADIUS_XL - 1) if (is_first or is_last) else 0
		OpenUITheme.apply_crisp_corners(btn_h, hover_r, 24)
		OpenUITheme.apply_crisp_corners(btn_p, hover_r, 24)
		if not is_first:
			btn_h.corner_radius_top_left = 0
			btn_h.corner_radius_top_right = 0
			btn_p.corner_radius_top_left = 0
			btn_p.corner_radius_top_right = 0
		if not is_last:
			btn_h.corner_radius_bottom_left = 0
			btn_h.corner_radius_bottom_right = 0
			btn_p.corner_radius_bottom_left = 0
			btn_p.corner_radius_bottom_right = 0
		btn_h.bg_color = Color(1.0, 1.0, 1.0, 0.04) if theme.is_dark() else Color(0.0, 0.0, 0.0, 0.03)
		btn_p.bg_color = Color(1.0, 1.0, 1.0, 0.08) if theme.is_dark() else Color(0.0, 0.0, 0.0, 0.06)
		row_btn.add_theme_stylebox_override("normal", btn_n)
		row_btn.add_theme_stylebox_override("hover", btn_h)
		row_btn.add_theme_stylebox_override("pressed", btn_p)
		row_btn.add_theme_stylebox_override("disabled", btn_n)
		row_btn.add_theme_stylebox_override("focus", theme.make_button("secondary", "focus", false, OpenUITheme.RADIUS_S))

		# Indicator badge (number or image initials/frame)
		var badge_sb := StyleBoxFlat.new()
		OpenUITheme.apply_crisp_corners(badge_sb, OpenUITheme.RADIUS_M if variant == "image" else OpenUITheme.RADIUS_PILL, 16)
		badge_sb.bg_color = theme.surface_sunk()
		badge_sb.border_color = theme.border_interactive()
		badge_sb.set_border_width_all(1)
		badge_pnl.add_theme_stylebox_override("panel", badge_sb)
		var b_dim := 26 if is_small else (34 if variant == "image" else 28)
		badge_pnl.custom_minimum_size = Vector2(b_dim, b_dim)

		if variant == "image":
			var initials := title.strip_edges().substr(0, 1).to_upper() if not title.strip_edges().is_empty() else "▣"
			badge_lbl.text = initials
		else:
			badge_lbl.text = str(i + 1)
		badge_lbl.add_theme_color_override("font_color", theme.text_secondary())
		badge_lbl.add_theme_font_override("font", _H.bold_font())
		badge_lbl.add_theme_font_size_override("font_size", OpenUITheme.FONT_XS)

		title_lbl.text = title
		title_lbl.add_theme_color_override("font_color", theme.text_primary())
		title_lbl.add_theme_font_override("font", _H.bold_font())
		title_lbl.add_theme_font_size_override("font_size", OpenUITheme.FONT_XS if is_small else OpenUITheme.FONT_SM)

		sub_lbl.text = subtitle
		sub_lbl.visible = not subtitle.is_empty()
		sub_lbl.add_theme_color_override("font_color", theme.text_secondary())
		sub_lbl.add_theme_font_size_override("font_size", OpenUITheme.FONT_XS)

		action_lbl.text = act_lbl
		action_lbl.visible = has_action and not act_lbl.is_empty()
		action_lbl.add_theme_color_override("font_color", theme.text_brand())
		action_lbl.add_theme_font_size_override("font_size", OpenUITheme.FONT_XS)

		chevron_lbl.visible = has_action
		chevron_lbl.add_theme_color_override("font_color", theme.text_tertiary())
		chevron_lbl.add_theme_font_size_override("font_size", OpenUITheme.FONT_LG)


func _create_row(idx: int) -> Dictionary:
	var wrap := VBoxContainer.new()
	wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	wrap.add_theme_constant_override("separation", 0)

	var divider := ColorRect.new()
	divider.custom_minimum_size = Vector2(0, 1)
	divider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	wrap.add_child(divider)

	var overlay_host := PanelContainer.new()
	overlay_host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	overlay_host.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	wrap.add_child(overlay_host)

	var row_btn := Button.new()
	row_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row_btn.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	row_btn.pressed.connect(func() -> void:
		_on_row_pressed(idx)
	)
	overlay_host.add_child(row_btn)

	var row_panel := PanelContainer.new()
	row_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay_host.add_child(row_panel)

	var hb := HBoxContainer.new()
	hb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.add_theme_constant_override("separation", OpenUITheme.SPACE_M)
	row_panel.add_child(hb)

	var badge_pnl := PanelContainer.new()
	badge_pnl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	badge_pnl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.add_child(badge_pnl)

	var badge_lbl := Label.new()
	badge_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	badge_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	badge_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	badge_lbl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	badge_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	badge_pnl.add_child(badge_lbl)

	var text_col := VBoxContainer.new()
	text_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text_col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	text_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	text_col.add_theme_constant_override("separation", OpenUITheme.SPACE_3XS)
	hb.add_child(text_col)

	var title_lbl := Label.new()
	title_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	text_col.add_child(title_lbl)

	var sub_lbl := Label.new()
	sub_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sub_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sub_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	text_col.add_child(sub_lbl)

	var action_lbl := Label.new()
	action_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	action_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.add_child(action_lbl)

	var chevron_lbl := Label.new()
	chevron_lbl.text = "›"
	chevron_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	chevron_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.add_child(chevron_lbl)

	_list.add_child(wrap)
	return {
		"wrap": wrap,
		"divider": divider,
		"row_panel": row_panel,
		"row_btn": row_btn,
		"badge_pnl": badge_pnl,
		"badge_lbl": badge_lbl,
		"title_lbl": title_lbl,
		"sub_lbl": sub_lbl,
		"action_lbl": action_lbl,
		"chevron_lbl": chevron_lbl,
		"action": null,
		"trigger_label": "",
	}


func _on_row_pressed(idx: int) -> void:
	if _last_ctx == null or _H.is_streaming(_last_ctx):
		return
	if idx < 0 or idx >= _rows_ui.size():
		return
	var rui: Dictionary = _rows_ui[idx]
	var act: Variant = rui["action"]
	if act == null:
		return
	if _last_ctx.has_method("trigger_action"):
		_last_ctx.trigger_action(str(rui["trigger_label"]), act, false)
