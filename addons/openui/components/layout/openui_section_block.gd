class_name OpenUISectionBlockComponent
extends VBoxContainer
## Multi-open foldable or flat SectionBlock rendering SectionItem entries inside
## crisp 1px-inset cards with flush hover headers and in-place child patching.

const _H = preload("res://addons/openui/components/content/openui_ui_helpers.gd")

var _open_map: Dictionary = {} # value -> bool
var _user_interacted: bool = false
var _initialized: bool = false
var _prev_streaming: bool = false
var _prev_count: int = 0
var _is_foldable: bool = true
var _sections: Array = [] # [{panel, header_btn, flat_hdr_margin, flat_hdr_lbl, divider, body_margin, body_box, value, trigger}]
var _last_ctx: Variant = null


func _init() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	set_meta("openui_flex_grow", true)
	add_theme_constant_override("separation", OpenUITheme.SPACE_S)


func apply_openui_props(props: Dictionary, ctx: Variant) -> void:
	_last_ctx = ctx
	var theme := _H.get_theme(ctx)
	var streaming := _H.is_streaming(ctx)
	_is_foldable = _H.prop_bool(props, "isFoldable", true)

	var raw_sections := _H.as_array(props.get("sections", []))
	var items: Array = []
	for i in range(raw_sections.size()):
		var p := _H.extract_props(raw_sections[i])
		if p.is_empty():
			continue
		var val := _H.prop_str(p, "value", "sec_%d" % i)
		items.append({
			"value": val,
			"trigger": _H.prop_str(p, "trigger", val),
			"content": _H.as_array(p.get("content", [])),
		})

	var count := items.size()
	var first_val := str((items[0] as Dictionary)["value"]) if count > 0 else ""

	# Streaming auto-open behavior matching @openuidev/react-ui SectionBlock:
	# - While streaming, auto-open each newly arriving section unless the user clicked.
	# - When streaming finishes, collapse back to just the first section unless the user clicked.
	# - On instant (non-streaming) initial render, auto-open the first section.
	if count > 0:
		if streaming and count > _prev_count and not _user_interacted:
			var newest_val := str((items[count - 1] as Dictionary)["value"])
			_open_map[newest_val] = true
			_initialized = true
		elif not _initialized and not first_val.is_empty():
			_initialized = true
			_open_map[first_val] = true

	if _prev_streaming and not streaming and not _user_interacted and count > 0:
		_open_map.clear()
		if not first_val.is_empty():
			_open_map[first_val] = true

	_prev_streaming = streaming
	_prev_count = count

	while _sections.size() > count:
		var idx := _sections.size() - 1
		var old_sec: Dictionary = _sections.pop_back()
		var old_body: VBoxContainer = old_sec["body_box"]
		if ctx != null and ctx.has_method("sync_children"):
			ctx.sync_children(old_body, "sec_%d" % idx, [])
		var pnl: PanelContainer = old_sec["panel"]
		remove_child(pnl)
		pnl.queue_free()

	var form_scope: Variant = _H.get_form_scope(ctx)
	var form_name := _H.get_form_name(ctx)

	for i in range(count):
		var item: Dictionary = items[i]
		var val := str(item["value"])
		var trig := str(item["trigger"])
		var content: Array = item["content"]
		var is_open := true if not _is_foldable else bool(_open_map.get(val, false))

		var sec: Dictionary
		if i < _sections.size():
			sec = _sections[i]
		else:
			sec = _create_section(i)
			_sections.append(sec)

		sec["value"] = val
		sec["trigger"] = trig

		var pnl: PanelContainer = sec["panel"]
		var btn: Button = sec["header_btn"]
		var flat_margin: MarginContainer = sec["flat_hdr_margin"]
		var flat_lbl: Label = sec["flat_hdr_lbl"]
		var divider: ColorRect = sec["divider"]
		var body_margin: MarginContainer = sec["body_margin"]
		var body_box: VBoxContainer = sec["body_box"]

		var sb := theme.make_panel("card", OpenUITheme.RADIUS_L, 1)
		sb.content_margin_left = 1
		sb.content_margin_right = 1
		sb.content_margin_top = 1
		sb.content_margin_bottom = 1
		pnl.add_theme_stylebox_override("panel", sb)

		if _is_foldable:
			btn.visible = true
			flat_margin.visible = false
			_style_header_button(btn, trig, is_open, theme)
		else:
			btn.visible = false
			flat_margin.visible = not trig.is_empty()
			flat_lbl.text = trig
			flat_lbl.add_theme_color_override("font_color", theme.text_primary())
			flat_lbl.add_theme_font_override("font", _H.bold_font())
			flat_lbl.add_theme_font_size_override("font_size", OpenUITheme.FONT_MD)

		divider.color = theme.border()
		divider.visible = is_open and (not trig.is_empty() or _is_foldable)
		body_margin.visible = is_open

		if ctx != null and ctx.has_method("sync_children"):
			ctx.sync_children(body_box, "sec_%d" % i, content, form_scope, form_name)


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

	var flat_hdr_margin := MarginContainer.new()
	flat_hdr_margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	flat_hdr_margin.add_theme_constant_override("margin_left", OpenUITheme.SPACE_ML)
	flat_hdr_margin.add_theme_constant_override("margin_right", OpenUITheme.SPACE_ML)
	flat_hdr_margin.add_theme_constant_override("margin_top", OpenUITheme.SPACE_M)
	flat_hdr_margin.add_theme_constant_override("margin_bottom", OpenUITheme.SPACE_M)
	flat_hdr_margin.visible = false
	vb.add_child(flat_hdr_margin)

	var flat_hdr_lbl := Label.new()
	flat_hdr_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	flat_hdr_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	flat_hdr_margin.add_child(flat_hdr_lbl)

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
		"flat_hdr_margin": flat_hdr_margin,
		"flat_hdr_lbl": flat_hdr_lbl,
		"divider": divider,
		"body_margin": body_margin,
		"body_box": body_box,
		"value": "",
		"trigger": "",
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

	var sb_p := sb_h.duplicate() as StyleBoxFlat
	sb_p.bg_color = Color(1.0, 1.0, 1.0, 0.07) if theme.is_dark() else Color(0.0, 0.0, 0.0, 0.06)

	btn.add_theme_stylebox_override("normal", sb_n)
	btn.add_theme_stylebox_override("hover", sb_h)
	btn.add_theme_stylebox_override("pressed", sb_p)
	btn.add_theme_stylebox_override("focus", theme.make_button("secondary", "focus", false, OpenUITheme.RADIUS_L))
	btn.add_theme_color_override("font_color", theme.text_primary())
	btn.add_theme_color_override("font_hover_color", theme.text_primary())
	btn.add_theme_color_override("font_pressed_color", theme.text_primary())
	btn.add_theme_color_override("font_focus_color", theme.text_primary())
	btn.add_theme_font_override("font", _H.bold_font())
	btn.add_theme_font_size_override("font_size", OpenUITheme.FONT_SM)


func _on_toggle_section(idx: int) -> void:
	if not _is_foldable or idx < 0 or idx >= _sections.size():
		return
	_user_interacted = true
	var sec: Dictionary = _sections[idx]
	var val := str(sec["value"])
	var next_open := not bool(_open_map.get(val, false))
	_open_map[val] = next_open
	var theme := _H.get_theme(_last_ctx)
	var btn: Button = sec["header_btn"]
	var trig := str(sec["trigger"])
	_style_header_button(btn, trig, next_open, theme)
	(sec["divider"] as ColorRect).visible = next_open
	(sec["body_margin"] as MarginContainer).visible = next_open
