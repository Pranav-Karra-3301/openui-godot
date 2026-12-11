class_name OpenUITableComponent
extends PanelContainer
## Column-oriented OpenUI Data Table with click-to-sort headers (▲/▼), striped rows,
## hairline dividers, right-aligned number columns, pagination (10 rows/page),
## loading skeleton when ctx.is_query_loading(), and component cell rendering via ctx.render_slot.

const _H = preload("res://addons/openui/components/content/openui_ui_helpers.gd")

const PAGE_SIZE := 10

var _root_vb: VBoxContainer = null
var _header_panel: PanelContainer = null
var _header_row: HBoxContainer = null
var _header_divider: ColorRect = null
var _body_box: VBoxContainer = null
var _empty_lbl: Label = null
var _skeleton_box: VBoxContainer = null
var _footer_divider: ColorRect = null
var _footer_margin: MarginContainer = null
var _footer_row: HBoxContainer = null
var _page_info_lbl: Label = null
var _prev_btn: Button = null
var _next_btn: Button = null

var _col_defs: Array = [] # [{label, data, type}]
var _row_count: int = 0
var _sort_col: int = -1
var _sort_dir: int = 0 # 0=none, 1=asc, -1=desc
var _current_page: int = 0
var _last_ctx: Variant = null

var _header_btns: Array = []
var _row_widgets: Array = [] # [{wrap, divider, bg_panel, hbox, cells: [{lbl, slot_host}]}]
var _last_col_count: int = -1


func _init() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	set_meta("openui_flex_grow", true)

	_root_vb = VBoxContainer.new()
	_root_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_root_vb.add_theme_constant_override("separation", 0)
	add_child(_root_vb)

	_header_panel = PanelContainer.new()
	_header_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_root_vb.add_child(_header_panel)

	_header_row = HBoxContainer.new()
	_header_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_header_row.add_theme_constant_override("separation", OpenUITheme.SPACE_S)
	_header_panel.add_child(_header_row)

	_header_divider = ColorRect.new()
	_header_divider.custom_minimum_size = Vector2(0, 1)
	_header_divider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_root_vb.add_child(_header_divider)

	_skeleton_box = VBoxContainer.new()
	_skeleton_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_skeleton_box.add_theme_constant_override("separation", OpenUITheme.SPACE_S)
	_skeleton_box.visible = false
	_root_vb.add_child(_skeleton_box)

	_body_box = VBoxContainer.new()
	_body_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body_box.add_theme_constant_override("separation", 0)
	_root_vb.add_child(_body_box)

	_empty_lbl = Label.new()
	_empty_lbl.text = "No data available"
	_empty_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty_lbl.custom_minimum_size = Vector2(0, 48)
	_empty_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_empty_lbl.visible = false
	_root_vb.add_child(_empty_lbl)

	_footer_divider = ColorRect.new()
	_footer_divider.custom_minimum_size = Vector2(0, 1)
	_footer_divider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_footer_divider.visible = false
	_root_vb.add_child(_footer_divider)

	_footer_margin = MarginContainer.new()
	_footer_margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_footer_margin.add_theme_constant_override("margin_left", OpenUITheme.SPACE_ML)
	_footer_margin.add_theme_constant_override("margin_right", OpenUITheme.SPACE_ML)
	_footer_margin.add_theme_constant_override("margin_top", OpenUITheme.SPACE_S)
	_footer_margin.add_theme_constant_override("margin_bottom", OpenUITheme.SPACE_S)
	_footer_margin.visible = false
	_root_vb.add_child(_footer_margin)

	_footer_row = HBoxContainer.new()
	_footer_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_footer_row.add_theme_constant_override("separation", OpenUITheme.SPACE_S)
	_footer_margin.add_child(_footer_row)

	_page_info_lbl = Label.new()
	_page_info_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_footer_row.add_child(_page_info_lbl)

	_prev_btn = Button.new()
	_prev_btn.text = "‹ Prev"
	_prev_btn.pressed.connect(_on_prev_page)
	_footer_row.add_child(_prev_btn)

	_next_btn = Button.new()
	_next_btn.text = "Next ›"
	_next_btn.pressed.connect(_on_next_page)
	_footer_row.add_child(_next_btn)


func apply_openui_props(props: Dictionary, ctx: Variant) -> void:
	_last_ctx = ctx
	var raw_cols := _H.as_array(props.get("columns", []))
	_col_defs = []
	_row_count = 0

	for raw in raw_cols:
		var p := _H.extract_props(raw)
		if p.is_empty():
			continue
		var data_val: Variant = p.get("data", [])
		var data_arr: Array = []
		if typeof(data_val) == TYPE_ARRAY:
			data_arr = data_val as Array
		elif data_val != null:
			data_arr = [data_val]
		_row_count = maxi(_row_count, data_arr.size())
		_col_defs.append({
			"label": _H.prop_str(p, "label", ""),
			"data": data_arr,
			"type": _H.prop_str(p, "type", "string").strip_edges().to_lower(),
		})

	if _sort_col >= _col_defs.size():
		_sort_col = -1
		_sort_dir = 0

	var max_page := maxi(0, (_row_count - 1) / PAGE_SIZE) if _row_count > 0 else 0
	_current_page = clampi(_current_page, 0, max_page)

	_render_table()


func _render_table() -> void:
	var theme := _H.get_theme(_last_ctx)
	var card_sb := theme.make_panel("card", OpenUITheme.RADIUS_XL, 1)
	card_sb.content_margin_left = 1
	card_sb.content_margin_right = 1
	card_sb.content_margin_top = 1
	card_sb.content_margin_bottom = 1
	add_theme_stylebox_override("panel", card_sb)

	var hdr_sb := StyleBoxFlat.new()
	OpenUITheme.apply_crisp_corners(hdr_sb, OpenUITheme.RADIUS_XL - 1, 24)
	hdr_sb.corner_radius_bottom_left = 0
	hdr_sb.corner_radius_bottom_right = 0
	hdr_sb.bg_color = theme.surface_sunk()
	hdr_sb.set_border_width_all(0)
	hdr_sb.content_margin_left = OpenUITheme.SPACE_ML
	hdr_sb.content_margin_right = OpenUITheme.SPACE_ML
	hdr_sb.content_margin_top = OpenUITheme.SPACE_S
	hdr_sb.content_margin_bottom = OpenUITheme.SPACE_S
	_header_panel.add_theme_stylebox_override("panel", hdr_sb)
	_header_divider.color = theme.border()

	var is_loading: bool = _last_ctx != null and _last_ctx.has_method("is_query_loading") and bool(_last_ctx.is_query_loading())
	if is_loading and _row_count == 0:
		_header_panel.visible = not _col_defs.is_empty()
		_header_divider.visible = _header_panel.visible
		_sync_headers(theme)
		_body_box.visible = false
		_empty_lbl.visible = false
		_footer_divider.visible = false
		_footer_margin.visible = false
		_render_skeleton(theme)
		return

	_skeleton_box.visible = false
	_header_panel.visible = not _col_defs.is_empty()
	_header_divider.visible = _header_panel.visible
	_sync_headers(theme)

	if _row_count == 0 or _col_defs.is_empty():
		_body_box.visible = false
		_clear_row_widgets()
		_empty_lbl.visible = true
		_empty_lbl.add_theme_color_override("font_color", theme.text_tertiary())
		_empty_lbl.add_theme_font_size_override("font_size", OpenUITheme.FONT_SM)
		_footer_divider.visible = false
		_footer_margin.visible = false
		return

	_empty_lbl.visible = false
	_body_box.visible = true

	# Build sorted row index array
	var indices: Array = []
	for r in range(_row_count):
		indices.append(r)

	if _sort_col >= 0 and _sort_col < _col_defs.size() and _sort_dir != 0:
		var sort_data: Array = (_col_defs[_sort_col] as Dictionary)["data"]
		var dir := _sort_dir
		indices.sort_custom(func(ia: int, ib: int) -> bool:
			var va: Variant = sort_data[ia] if ia < sort_data.size() else null
			var vb: Variant = sort_data[ib] if ib < sort_data.size() else null
			var cmp := _compare_cells(va, vb)
			if dir < 0:
				cmp = -cmp
			if cmp == 0.0:
				return ia < ib
			return cmp < 0.0
		)

	var start_idx := _current_page * PAGE_SIZE
	var end_idx := mini(_row_count, start_idx + PAGE_SIZE)
	var visible_count := maxi(0, end_idx - start_idx)
	var col_count := _col_defs.size()

	# Rebuild row pool if column count changed
	if _last_col_count != col_count:
		_clear_row_widgets()
		_last_col_count = col_count

	while _row_widgets.size() > visible_count:
		var old_rw: Dictionary = _row_widgets.pop_back()
		var w: Control = old_rw["wrap"]
		_body_box.remove_child(w)
		w.queue_free()

	var stripe_bg := Color(1.0, 1.0, 1.0, 0.025) if theme.is_dark() else Color(0.0, 0.0, 0.0, 0.025)
	var clear_bg := Color(0.0, 0.0, 0.0, 0.0)
	var form_scope: Variant = _H.get_form_scope(_last_ctx)
	var form_name := _H.get_form_name(_last_ctx)

	for vi in range(visible_count):
		var src_row: int = indices[start_idx + vi]
		var rw: Dictionary
		if vi < _row_widgets.size():
			rw = _row_widgets[vi]
		else:
			rw = _create_row_widget(col_count)
			_row_widgets.append(rw)

		var divider: ColorRect = rw["divider"]
		divider.visible = (vi > 0)
		divider.color = theme.border()

		var bg_panel: PanelContainer = rw["bg_panel"]
		var row_sb := StyleBoxFlat.new()
		var is_bottom_row := (vi == visible_count - 1 and _row_count <= PAGE_SIZE)
		OpenUITheme.apply_crisp_corners(row_sb, (OpenUITheme.RADIUS_XL - 1) if is_bottom_row else 0, 24)
		if is_bottom_row:
			row_sb.corner_radius_top_left = 0
			row_sb.corner_radius_top_right = 0
		row_sb.bg_color = stripe_bg if (vi % 2 == 1) else clear_bg
		row_sb.content_margin_left = OpenUITheme.SPACE_ML
		row_sb.content_margin_right = OpenUITheme.SPACE_ML
		row_sb.content_margin_top = OpenUITheme.SPACE_S
		row_sb.content_margin_bottom = OpenUITheme.SPACE_S
		bg_panel.add_theme_stylebox_override("panel", row_sb)

		var cells: Array = rw["cells"]
		for ci in range(col_count):
			var col_d: Dictionary = _col_defs[ci]
			var col_data: Array = col_d["data"]
			var col_type := str(col_d["type"])
			var cell_val: Variant = col_data[src_row] if src_row < col_data.size() else null
			var cell_info: Dictionary = cells[ci]
			var lbl: Label = cell_info["lbl"]
			var slot_host: HBoxContainer = cell_info["slot_host"]
			var slot_key := "cell_%d_%d" % [vi, ci]

			if cell_val is OpenUITypes.ElementNode:
				lbl.visible = false
				slot_host.visible = true
				slot_host.alignment = BoxContainer.ALIGNMENT_END if col_type == "number" else BoxContainer.ALIGNMENT_BEGIN
				if _last_ctx != null and _last_ctx.has_method("render_slot"):
					_last_ctx.render_slot(slot_host, slot_key, cell_val, form_scope, form_name)
			else:
				if slot_host.visible and _last_ctx != null and _last_ctx.has_method("render_slot"):
					_last_ctx.render_slot(slot_host, slot_key, null)
				slot_host.visible = false
				lbl.visible = true
				lbl.text = _H.format_scalar(cell_val)
				lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT if col_type == "number" else HORIZONTAL_ALIGNMENT_LEFT
				lbl.add_theme_color_override("font_color", theme.text_primary())
				lbl.add_theme_font_size_override("font_size", OpenUITheme.FONT_SM)

	# Pagination footer
	var show_pager := _row_count > PAGE_SIZE
	_footer_divider.visible = show_pager
	_footer_divider.color = theme.border()
	_footer_margin.visible = show_pager
	if show_pager:
		var max_page := (_row_count - 1) / PAGE_SIZE
		_page_info_lbl.text = "Showing %d–%d of %d" % [start_idx + 1, end_idx, _row_count]
		_page_info_lbl.add_theme_color_override("font_color", theme.text_secondary())
		_page_info_lbl.add_theme_font_size_override("font_size", OpenUITheme.FONT_XS)
		_prev_btn.disabled = (_current_page <= 0)
		_next_btn.disabled = (_current_page >= max_page)
		_H.apply_button_style(_prev_btn, theme, "secondary", false, "extra-small", OpenUITheme.RADIUS_PILL)
		_H.apply_button_style(_next_btn, theme, "secondary", false, "extra-small", OpenUITheme.RADIUS_PILL)


func _sync_headers(theme: OpenUITheme) -> void:
	while _header_btns.size() > _col_defs.size():
		var old_b: Button = _header_btns.pop_back()
		_header_row.remove_child(old_b)
		old_b.queue_free()

	for ci in range(_col_defs.size()):
		var col_d: Dictionary = _col_defs[ci]
		var btn: Button
		if ci < _header_btns.size():
			btn = _header_btns[ci]
		else:
			btn = Button.new()
			btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
			var captured_ci := ci
			btn.pressed.connect(func() -> void:
				_on_header_clicked(captured_ci)
			)
			_header_row.add_child(btn)
			_header_btns.append(btn)

		var lbl := str(col_d["label"])
		if ci == _sort_col:
			lbl += " ▲" if _sort_dir > 0 else " ▼"
		btn.text = lbl
		btn.alignment = HORIZONTAL_ALIGNMENT_RIGHT if str(col_d["type"]) == "number" else HORIZONTAL_ALIGNMENT_LEFT

		var sb_n := StyleBoxEmpty.new()
		var sb_h := StyleBoxFlat.new()
		OpenUITheme.apply_crisp_corners(sb_h, OpenUITheme.RADIUS_XS, 12)
		sb_h.bg_color = Color(1.0, 1.0, 1.0, 0.05) if theme.is_dark() else Color(0.0, 0.0, 0.0, 0.04)
		btn.add_theme_stylebox_override("normal", sb_n)
		btn.add_theme_stylebox_override("hover", sb_h)
		btn.add_theme_stylebox_override("pressed", sb_h)
		btn.add_theme_stylebox_override("focus", theme.make_button("secondary", "focus", false, OpenUITheme.RADIUS_XS))
		btn.add_theme_color_override("font_color", theme.text_primary() if ci == _sort_col else theme.text_secondary())
		btn.add_theme_color_override("font_hover_color", theme.text_primary())
		btn.add_theme_color_override("font_pressed_color", theme.text_primary())
		btn.add_theme_font_override("font", _H.bold_font())
		btn.add_theme_font_size_override("font_size", OpenUITheme.FONT_XS)


func _create_row_widget(col_count: int) -> Dictionary:
	var wrap := VBoxContainer.new()
	wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	wrap.add_theme_constant_override("separation", 0)

	var divider := ColorRect.new()
	divider.custom_minimum_size = Vector2(0, 1)
	divider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	wrap.add_child(divider)

	var bg_panel := PanelContainer.new()
	bg_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	wrap.add_child(bg_panel)

	var hbox := HBoxContainer.new()
	hbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hbox.add_theme_constant_override("separation", OpenUITheme.SPACE_S)
	bg_panel.add_child(hbox)

	var cells: Array = []
	for _c in range(col_count):
		var cell_wrap := VBoxContainer.new()
		cell_wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cell_wrap.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		hbox.add_child(cell_wrap)

		var lbl := Label.new()
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		cell_wrap.add_child(lbl)

		var slot_host := HBoxContainer.new()
		slot_host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		slot_host.visible = false
		cell_wrap.add_child(slot_host)

		cells.append({
			"lbl": lbl,
			"slot_host": slot_host,
		})

	_body_box.add_child(wrap)
	return {
		"wrap": wrap,
		"divider": divider,
		"bg_panel": bg_panel,
		"hbox": hbox,
		"cells": cells,
	}


func _clear_row_widgets() -> void:
	for rw in _row_widgets:
		var w: Control = (rw as Dictionary)["wrap"]
		_body_box.remove_child(w)
		w.queue_free()
	_row_widgets.clear()


func _render_skeleton(theme: OpenUITheme) -> void:
	_skeleton_box.visible = true
	for ch in _skeleton_box.get_children():
		_skeleton_box.remove_child(ch)
		ch.queue_free()

	var cols := maxi(3, _col_defs.size())
	var m := MarginContainer.new()
	m.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	m.add_theme_constant_override("margin_left", OpenUITheme.SPACE_ML)
	m.add_theme_constant_override("margin_right", OpenUITheme.SPACE_ML)
	m.add_theme_constant_override("margin_top", OpenUITheme.SPACE_M)
	m.add_theme_constant_override("margin_bottom", OpenUITheme.SPACE_M)
	_skeleton_box.add_child(m)

	var vb := VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_theme_constant_override("separation", OpenUITheme.SPACE_M)
	m.add_child(vb)

	for r in range(5):
		var row := HBoxContainer.new()
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_theme_constant_override("separation", OpenUITheme.SPACE_M)
		vb.add_child(row)
		for _c in range(cols):
			var bar := Panel.new()
			bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			bar.custom_minimum_size = Vector2(0, 14)
			var sb := StyleBoxFlat.new()
			OpenUITheme.apply_crisp_corners(sb, OpenUITheme.RADIUS_S, OpenUITheme.RADIUS_S)
			var base_c := theme.surface_hover()
			sb.bg_color = Color(base_c.r, base_c.g, base_c.b, 0.75 - float(r) * 0.08)
			bar.add_theme_stylebox_override("panel", sb)
			row.add_child(bar)


func _cell_sort_key(v: Variant) -> Variant:
	if v is OpenUITypes.ElementNode:
		var p: Dictionary = (v as OpenUITypes.ElementNode).props
		for k in ["text", "label", "title", "value"]:
			if p.has(k) and p[k] != null:
				return p[k]
		return ""
	return v


func _compare_cells(a: Variant, b: Variant) -> float:
	var ka: Variant = _cell_sort_key(a)
	var kb: Variant = _cell_sort_key(b)
	if OpenUICoercion.is_js_numeric(ka) and OpenUICoercion.is_js_numeric(kb):
		return OpenUICoercion.to_number(ka) - OpenUICoercion.to_number(kb)
	return float(OpenUICoercion.locale_compare(
		_H.format_scalar(ka),
		_H.format_scalar(kb)
	))


func _on_header_clicked(col_idx: int) -> void:
	if col_idx < 0 or col_idx >= _col_defs.size():
		return
	if str((_col_defs[col_idx] as Dictionary)["type"]) == "action":
		return
	if _sort_col != col_idx:
		_sort_col = col_idx
		_sort_dir = 1
	elif _sort_dir == 1:
		_sort_dir = -1
	else:
		_sort_col = -1
		_sort_dir = 0
	_current_page = 0
	_render_table()


func _on_prev_page() -> void:
	if _current_page > 0:
		_current_page -= 1
		_render_table()


func _on_next_page() -> void:
	var max_page := maxi(0, (_row_count - 1) / PAGE_SIZE)
	if _current_page < max_page:
		_current_page += 1
		_render_table()
