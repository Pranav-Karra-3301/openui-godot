class_name OpenUIStepsComponent
extends VBoxContainer
## Numbered vertical step-by-step guide with circular accent badges, subtle
## vertical connecting rails, bold titles, and inline-markdown rich details.

const _H = preload("res://addons/openui/components/content/openui_ui_helpers.gd")
const _MD = preload("res://addons/openui/components/content/markdown_to_bbcode.gd")

var _rows: Array = [] # [{root, badge_panel, badge_lbl, rail, title_lbl, details_rt}]
var _last_ctx: Variant = null


func _init() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 0)


func apply_openui_props(props: Dictionary, ctx: Variant) -> void:
	_last_ctx = ctx
	var theme := _H.get_theme(ctx)
	var raw_items := _H.as_array(props.get("items", []))
	var items: Array = []
	for raw in raw_items:
		var p := _H.extract_props(raw)
		if not p.is_empty():
			items.append({
				"title": _H.prop_str(p, "title", ""),
				"details": _H.prop_str(p, "details", ""),
			})

	while _rows.size() > items.size():
		var old_r: Dictionary = _rows.pop_back()
		var node: Control = old_r["root"]
		remove_child(node)
		node.queue_free()

	for i in range(items.size()):
		var item: Dictionary = items[i]
		var row: Dictionary
		if i < _rows.size():
			row = _rows[i]
		else:
			row = _create_step_row()
			_rows.append(row)

		var badge_panel: PanelContainer = row["badge_panel"]
		var badge_lbl: Label = row["badge_lbl"]
		var rail: ColorRect = row["rail"]
		var title_lbl: Label = row["title_lbl"]
		var details_rt: RichTextLabel = row["details_rt"]
		var body_margin: MarginContainer = row["body_margin"]

		var badge_sb := StyleBoxFlat.new()
		OpenUITheme.apply_crisp_corners(badge_sb, OpenUITheme.RADIUS_PILL, 12)
		badge_sb.set_border_width_all(0)
		badge_sb.bg_color = theme.accent()
		badge_sb.content_margin_left = 0
		badge_sb.content_margin_right = 0
		badge_sb.content_margin_top = 0
		badge_sb.content_margin_bottom = 0
		badge_panel.add_theme_stylebox_override("panel", badge_sb)

		badge_lbl.text = str(i + 1)
		badge_lbl.add_theme_color_override("font_color", theme.accent_text())
		badge_lbl.add_theme_font_override("font", _H.bold_font())
		badge_lbl.add_theme_font_size_override("font_size", OpenUITheme.FONT_XS)

		var is_last := (i == items.size() - 1)
		rail.visible = not is_last
		rail.color = theme.border_interactive()
		body_margin.add_theme_constant_override("margin_bottom", 0 if is_last else OpenUITheme.SPACE_ML)

		title_lbl.text = str(item["title"])
		title_lbl.add_theme_color_override("font_color", theme.text_primary())
		title_lbl.add_theme_font_override("font", _H.bold_font())
		title_lbl.add_theme_font_size_override("font_size", OpenUITheme.FONT_SM)

		var details_str := str(item["details"])
		details_rt.visible = not details_str.is_empty()
		details_rt.add_theme_color_override("default_color", theme.text_secondary())
		details_rt.add_theme_font_size_override("normal_font_size", OpenUITheme.FONT_SM)
		details_rt.add_theme_font_size_override("bold_font_size", OpenUITheme.FONT_SM)
		details_rt.add_theme_font_size_override("italics_font_size", OpenUITheme.FONT_SM)
		details_rt.add_theme_font_size_override("mono_font_size", OpenUITheme.FONT_XS)
		details_rt.add_theme_font_override("bold_font", _H.bold_font())
		details_rt.add_theme_font_override("mono_font", _H.mono_font())
		details_rt.text = _MD.convert_inline(details_str, theme)


func _create_step_row() -> Dictionary:
	var hb := HBoxContainer.new()
	hb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_theme_constant_override("separation", OpenUITheme.SPACE_M)

	# Left column: circular badge + vertical rail
	var left_col := VBoxContainer.new()
	left_col.add_theme_constant_override("separation", 0)
	left_col.size_flags_vertical = Control.SIZE_FILL
	hb.add_child(left_col)

	var badge_panel := PanelContainer.new()
	badge_panel.custom_minimum_size = Vector2(26, 26)
	badge_panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	left_col.add_child(badge_panel)

	var badge_lbl := Label.new()
	badge_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	badge_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	badge_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	badge_lbl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	badge_panel.add_child(badge_lbl)

	var rail_center := CenterContainer.new()
	rail_center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rail_center.size_flags_horizontal = Control.SIZE_FILL
	left_col.add_child(rail_center)

	var rail := ColorRect.new()
	rail.custom_minimum_size = Vector2(2, 16)
	rail.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rail_center.add_child(rail)

	# Right column: title + rich details
	var body_margin := MarginContainer.new()
	body_margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body_margin.add_theme_constant_override("margin_left", 0)
	body_margin.add_theme_constant_override("margin_right", 0)
	body_margin.add_theme_constant_override("margin_top", 2)
	body_margin.add_theme_constant_override("margin_bottom", OpenUITheme.SPACE_ML)
	hb.add_child(body_margin)

	var body := VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", OpenUITheme.SPACE_2XS)
	body_margin.add_child(body)

	var title_lbl := Label.new()
	title_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(title_lbl)

	var details_rt := RichTextLabel.new()
	details_rt.bbcode_enabled = true
	details_rt.fit_content = true
	details_rt.scroll_active = false
	details_rt.selection_enabled = true
	details_rt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	details_rt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	details_rt.meta_clicked.connect(func(meta: Variant) -> void:
		_MD.open_meta_url(meta, _last_ctx)
	)
	body.add_child(details_rt)

	add_child(hb)
	return {
		"root": hb,
		"badge_panel": badge_panel,
		"badge_lbl": badge_lbl,
		"rail": rail,
		"title_lbl": title_lbl,
		"details_rt": details_rt,
		"body_margin": body_margin,
	}
