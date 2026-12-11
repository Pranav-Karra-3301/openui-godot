class_name OpenUIAccordionComponent
extends VBoxContainer
## Collapsible Accordion with chevron indicators (▾/▸), auto-opening the first item
## and preserving user toggle state across streaming updates.

const _H = preload("res://addons/openui/components/content/openui_ui_helpers.gd")

var _open_map: Dictionary = {} # value -> bool
var _initialized: bool = false
var _sections: Array = [] # [{panel, header_btn, body_margin, body_box, value}]
var _last_ctx: Variant = null


func _init() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", OpenUITheme.SPACE_S)


func apply_openui_props(props: Dictionary, ctx: Variant) -> void:
	_last_ctx = ctx
	var theme := _H.get_theme(ctx)
	var raw_items := _H.as_array(props.get("items", []))
	var items: Array = []
	for i in range(raw_items.size()):
		var p := _H.extract_props(raw_items[i])
		if p.is_empty():
			continue
		var val := _H.prop_str(p, "value", "acc_%d" % i)
		items.append({
			"value": val,
			"trigger": _H.prop_str(p, "trigger", val),
			"content": _H.as_array(p.get("content", [])),
		})

	if not _initialized and not items.is_empty():
		_initialized = true
		_open_map[str((items[0] as Dictionary)["value"])] = true

	while _sections.size() > items.size():
		var old_sec: Dictionary = _sections.pop_back()
		var pnl: PanelContainer = old_sec["panel"]
		remove_child(pnl)
		pnl.queue_free()

	for i in range(items.size()):
		var item: Dictionary = items[i]
		var val := str(item["value"])
		var trig := str(item["trigger"])
		var content: Array = item["content"]
		var is_open := bool(_open_map.get(val, false))

		var sec: Dictionary
		if i < _sections.size():
			sec = _sections[i]
		else:
			sec = _create_section(i)
			_sections.append(sec)

		sec["value"] = val
		var pnl: PanelContainer = sec["panel"]
		var btn: Button = sec["header_btn"]
		var sep_rect: ColorRect = sec["divider"]
		var body_margin: MarginContainer = sec["body_margin"]
		var body_box: VBoxContainer = sec["body_box"]

		var sb := theme.make_panel("card", OpenUITheme.RADIUS_L, 1)
		sb.content_margin_left = 1
		sb.content_margin_right = 1
		sb.content_margin_top = 1
		sb.content_margin_bottom = 1
		pnl.add_theme_stylebox_override("panel", sb)

		_style_header_button(btn, trig, is_open, theme)
		sep_rect.color = theme.border()
		sep_rect.visible = is_open
		body_margin.visible = is_open

		if ctx != null and ctx.has_method("sync_children"):
			ctx.sync_children(
				body_box,
				"acc_%d" % i,
				content,
				_H.get_form_scope(ctx),
				_H.get_form_name(ctx)
			)


func _create_section(idx: int) -> Dictionary:
	var pnl := PanelContainer.new()
	pnl.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var vb := VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_theme_constant_override("separation", 0)
	pnl.add_child(vb)

	var btn := Button.new()
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	btn.pressed.connect(func() -> void:
		_on_toggle_section(idx)
	)
	vb.add_child(btn)

	var divider := ColorRect.new()
	divider.custom_minimum_size = Vector2(0, 1)
	divider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_child(divider)

	var body_margin := MarginContainer.new()
	body_margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body_margin.add_theme_constant_override("margin_left", OpenUITheme.SPACE_ML)
	body_margin.add_theme_constant_override("margin_right", OpenUITheme.SPACE_ML)
	body_margin.add_theme_constant_override("margin_top", OpenUITheme.SPACE_M)
	body_margin.add_theme_constant_override("margin_bottom", OpenUITheme.SPACE_ML)
	vb.add_child(body_margin)

	var body_box := VBoxContainer.new()
	body_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body_box.add_theme_constant_override("separation", OpenUITheme.SPACE_M)
	body_margin.add_child(body_box)

	add_child(pnl)
	return {
		"panel": pnl,
		"header_btn": btn,
		"divider": divider,
		"body_margin": body_margin,
		"body_box": body_box,
		"value": "",
	}


func _style_header_button(btn: Button, trigger_text: String, is_open: bool, theme: OpenUITheme) -> void:
	var chevron := "▾" if is_open else "▸"
	btn.text = "%s  %s" % [chevron, trigger_text]
	var sb_n := StyleBoxFlat.new()
	sb_n.bg_color = Color(0.0, 0.0, 0.0, 0.0)
	sb_n.set_border_width_all(0)
	sb_n.content_margin_left = OpenUITheme.SPACE_ML
	sb_n.content_margin_right = OpenUITheme.SPACE_ML
	sb_n.content_margin_top = OpenUITheme.SPACE_M
	sb_n.content_margin_bottom = OpenUITheme.SPACE_M
	var sb_h := sb_n.duplicate() as StyleBoxFlat
	sb_h.bg_color = Color(1.0, 1.0, 1.0, 0.04) if theme.is_dark() else Color(0.0, 0.0, 0.0, 0.03)
	OpenUITheme.apply_crisp_corners(sb_h, OpenUITheme.RADIUS_L - 1, 16)
	if is_open:
		sb_h.corner_radius_bottom_left = 0
		sb_h.corner_radius_bottom_right = 0
	btn.add_theme_stylebox_override("normal", sb_n)
	btn.add_theme_stylebox_override("hover", sb_h)
	btn.add_theme_stylebox_override("pressed", sb_h)
	btn.add_theme_stylebox_override("focus", theme.make_button("secondary", "focus", false, OpenUITheme.RADIUS_L))
	btn.add_theme_color_override("font_color", theme.text_primary())
	btn.add_theme_color_override("font_hover_color", theme.text_primary())
	btn.add_theme_color_override("font_pressed_color", theme.text_primary())
	btn.add_theme_color_override("font_focus_color", theme.text_primary())
	btn.add_theme_font_override("font", _H.bold_font())
	btn.add_theme_font_size_override("font_size", OpenUITheme.FONT_SM)


func _on_toggle_section(idx: int) -> void:
	if idx < 0 or idx >= _sections.size():
		return
	var sec: Dictionary = _sections[idx]
	var val := str(sec["value"])
	var next_open := not bool(_open_map.get(val, false))
	_open_map[val] = next_open
	var theme := _H.get_theme(_last_ctx)
	var btn: Button = sec["header_btn"]
	var raw_title := btn.text.substr(3) if btn.text.length() >= 3 else btn.text
	_style_header_button(btn, raw_title, next_open, theme)
	(sec["divider"] as ColorRect).visible = next_open
	(sec["body_margin"] as MarginContainer).visible = next_open
