class_name OpenUIEditableTableComponent
extends PanelContainer
## Native Godot inline EditableTable with text/number/url/date-single LineEdits
## and select OptionButtons, live dirty cell tracking, focus-preserving streaming
## reconciliation, Reset, and Save Changes submission.

const _H = preload("res://addons/openui/components/content/openui_ui_helpers.gd")

var _root_vb: VBoxContainer = null
var _header_panel: PanelContainer = null
var _header_row: HBoxContainer = null
var _header_divider: ColorRect = null
var _body_box: VBoxContainer = null
var _empty_lbl: Label = null
var _footer_divider: ColorRect = null
var _footer_margin: MarginContainer = null
var _footer_row: HBoxContainer = null
var _status_badge: PanelContainer = null
var _status_lbl: Label = null
var _reset_btn: Button = null
var _save_btn: Button = null

var _table_name: String = ""
var _col_defs: Array = []        # [{type, key, header, width, options: [{value, label}]}]
var _rows: Array = []            # [{id: String, values: Array}]
var _baseline_rows: Array = []   # [{id: String, values: Array}]
var _has_baseline: bool = false
var _hydrated_from_store: bool = false
var _last_incoming_sig: String = ""
var _dirty_count: int = 0
var _just_saved: bool = false
var _syncing: bool = false
var _last_ctx: Variant = null

var _header_labels: Array = []   # Array[Label]
var _row_widgets: Array = []     # [{wrap, divider, bg_panel, hbox, cells: [{kind, edit, opt, opt_values}]}]
var _last_schema_sig: String = ""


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

	_body_box = VBoxContainer.new()
	_body_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body_box.add_theme_constant_override("separation", 0)
	_root_vb.add_child(_body_box)

	_empty_lbl = Label.new()
	_empty_lbl.text = "No editable rows"
	_empty_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_empty_lbl.custom_minimum_size = Vector2(0, 48)
	_empty_lbl.visible = false
	_root_vb.add_child(_empty_lbl)

	_footer_divider = ColorRect.new()
	_footer_divider.custom_minimum_size = Vector2(0, 1)
	_footer_divider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_root_vb.add_child(_footer_divider)

	_footer_margin = MarginContainer.new()
	_footer_margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_footer_margin.add_theme_constant_override("margin_left", OpenUITheme.SPACE_ML)
	_footer_margin.add_theme_constant_override("margin_right", OpenUITheme.SPACE_ML)
	_footer_margin.add_theme_constant_override("margin_top", OpenUITheme.SPACE_S)
	_footer_margin.add_theme_constant_override("margin_bottom", OpenUITheme.SPACE_S)
	_root_vb.add_child(_footer_margin)

	_footer_row = HBoxContainer.new()
	_footer_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_footer_row.add_theme_constant_override("separation", OpenUITheme.SPACE_S)
	_footer_margin.add_child(_footer_row)

	var status_holder := HBoxContainer.new()
	status_holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	status_holder.alignment = BoxContainer.ALIGNMENT_BEGIN
	_footer_row.add_child(status_holder)

	_status_badge = PanelContainer.new()
	_status_badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	status_holder.add_child(_status_badge)

	_status_lbl = Label.new()
	_status_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_status_badge.add_child(_status_lbl)

	_reset_btn = Button.new()
	_reset_btn.text = "Reset"
	_reset_btn.pressed.connect(_on_reset_pressed)
	_footer_row.add_child(_reset_btn)

	_save_btn = Button.new()
	_save_btn.text = "Save Changes"
	_save_btn.pressed.connect(_on_save_pressed)
	_footer_row.add_child(_save_btn)


func apply_openui_props(props: Dictionary, ctx: Variant) -> void:
	_syncing = true
	_last_ctx = ctx
	var streaming := _H.is_streaming(ctx)
	var next_name := _H.prop_str(props, "name", "")
	if next_name != _table_name:
		_table_name = next_name
		_hydrated_from_store = false

	# Parse columns
	var raw_cols := _H.as_array(props.get("columns", []))
	var parsed_cols: Array = []
	var schema_parts: PackedStringArray = PackedStringArray()
	for ci in range(raw_cols.size()):
		var cp := _H.extract_props(raw_cols[ci])
		if cp.is_empty():
			continue
		var ctype := _H.prop_str(cp, "type", "text").strip_edges().to_lower()
		if not (ctype in ["text", "number", "date-single", "select", "url"]):
			ctype = "text"
		var ckey := _H.prop_str(cp, "key", "col_%d" % ci)
		var cheader := _H.prop_str(cp, "header", ckey)
		var cwidth := _H.prop_float(cp, "width", 0.0)
		var opts: Array = []
		var opt_sig_parts: PackedStringArray = PackedStringArray()
		for raw_opt in _H.as_array(cp.get("options", [])):
			if typeof(raw_opt) == TYPE_STRING:
				var s := str(raw_opt)
				opts.append({ "value": s, "label": s })
				opt_sig_parts.append(s)
			else:
				var op := _H.extract_props(raw_opt)
				if op.is_empty():
					continue
				var ov := _H.prop_str(op, "value", "")
				var ol := _H.prop_str(op, "label", ov)
				opts.append({ "value": ov, "label": ol })
				opt_sig_parts.append("%s=%s" % [ov, ol])
		parsed_cols.append({
			"type": ctype,
			"key": ckey,
			"header": cheader,
			"width": cwidth,
			"options": opts,
		})
		schema_parts.append("%s:%s:%s" % [ctype, ckey, ",".join(opt_sig_parts)])

	_col_defs = parsed_cols
	var next_schema_sig := "|".join(schema_parts)

	# Parse incoming rows (preferring persisted field value on initial hydration)
	var incoming_raw: Variant = props.get("data", [])
	if not _hydrated_from_store and not _table_name.is_empty() and ctx != null and ctx.has_method("get_field_value"):
		var stored: Variant = ctx.get_field_value(_table_name)
		if typeof(stored) == TYPE_ARRAY and not (stored as Array).is_empty():
			incoming_raw = stored
			_hydrated_from_store = true

	var incoming_rows := _parse_rows(incoming_raw, _col_defs)
	var incoming_sig := _rows_signature(incoming_rows)

	var has_user_activity := (_dirty_count > 0) or _any_cell_has_focus()
	if _rows.is_empty() or (incoming_sig != _last_incoming_sig and not has_user_activity):
		_rows = _clone_rows(incoming_rows)
		_last_incoming_sig = incoming_sig
		if not streaming or not _has_baseline:
			_baseline_rows = _clone_rows(_rows)
			_has_baseline = not streaming and not _rows.is_empty()
		_just_saved = false
	elif not streaming and not _has_baseline:
		_baseline_rows = _clone_rows(_rows)
		_has_baseline = true

	if next_schema_sig != _last_schema_sig:
		_clear_row_widgets()
		_last_schema_sig = next_schema_sig

	_recalculate_dirty()
	_render_table(streaming)
	_syncing = false


func _parse_rows(raw_data: Variant, cols: Array) -> Array:
	var out: Array = []
	var arr := _H.as_array(raw_data)
	for ri in range(arr.size()):
		var rp := _H.extract_props(arr[ri])
		if rp.is_empty():
			continue
		var rid := _H.prop_str(rp, "id", "row_%d" % ri)
		var vals_out: Array = []
		if rp.has("values") and typeof(rp["values"]) == TYPE_ARRAY:
			var raw_vals: Array = rp["values"]
			for ci in range(cols.size()):
				var v: Variant = raw_vals[ci] if ci < raw_vals.size() else ""
				vals_out.append(_H.format_scalar(v))
		else:
			for ci in range(cols.size()):
				var ck := str((cols[ci] as Dictionary)["key"])
				vals_out.append(_H.format_scalar(rp.get(ck, "")))
		out.append({
			"id": rid,
			"values": vals_out,
		})
	return out


func _clone_rows(src: Array) -> Array:
	var out: Array = []
	for r in src:
		var d: Dictionary = r
		out.append({
			"id": str(d["id"]),
			"values": (d["values"] as Array).duplicate(),
		})
	return out


func _rows_signature(rows: Array) -> String:
	var parts: PackedStringArray = PackedStringArray()
	for r in rows:
		var d: Dictionary = r
		var vparts: PackedStringArray = PackedStringArray()
		for v in (d["values"] as Array):
			vparts.append(str(v))
		parts.append("%s=[%s]" % [str(d["id"]), ",".join(vparts)])
	return ";".join(parts)


func _any_cell_has_focus() -> bool:
	for rw in _row_widgets:
		for cell in ((rw as Dictionary)["cells"] as Array):
			var cd: Dictionary = cell
			var edit: LineEdit = cd["edit"]
			var opt: OptionButton = cd["opt"]
			if edit != null and is_instance_valid(edit) and edit.has_focus():
				return true
			if opt != null and is_instance_valid(opt) and opt.has_focus():
				return true
	return false


func _find_baseline_row(row_id: String) -> Dictionary:
	for br in _baseline_rows:
		var bd: Dictionary = br
		if str(bd["id"]) == row_id:
			return bd
	return {}


func _is_cell_dirty(ri: int, ci: int) -> bool:
	if not _has_baseline or ri < 0 or ri >= _rows.size():
		return false
	var row: Dictionary = _rows[ri]
	var base := _find_baseline_row(str(row["id"]))
	if base.is_empty():
		return false
	var cur_vals: Array = row["values"]
	var base_vals: Array = base["values"]
	var cur_s := str(cur_vals[ci]) if ci < cur_vals.size() else ""
	var base_s := str(base_vals[ci]) if ci < base_vals.size() else ""
	return cur_s != base_s


func _recalculate_dirty() -> void:
	if not _has_baseline:
		_dirty_count = 0
		return
	var count := 0
	for ri in range(_rows.size()):
		for ci in range(_col_defs.size()):
			if _is_cell_dirty(ri, ci):
				count += 1
	_dirty_count = count


func _render_table(streaming: bool) -> void:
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

	_header_panel.visible = not _col_defs.is_empty()
	_header_divider.visible = _header_panel.visible
	_sync_headers(theme)

	if _col_defs.is_empty() or _rows.is_empty():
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

	while _row_widgets.size() > _rows.size():
		var old_rw: Dictionary = _row_widgets.pop_back()
		var w: Control = old_rw["wrap"]
		_body_box.remove_child(w)
		w.queue_free()

	var stripe_bg := Color(1.0, 1.0, 1.0, 0.022) if theme.is_dark() else Color(0.0, 0.0, 0.0, 0.022)
	var clear_bg := Color(0.0, 0.0, 0.0, 0.0)

	for ri in range(_rows.size()):
		var rw: Dictionary
		if ri < _row_widgets.size():
			rw = _row_widgets[ri]
		else:
			rw = _create_row_widget(ri)
			_row_widgets.append(rw)

		var divider: ColorRect = rw["divider"]
		divider.visible = (ri > 0)
		divider.color = theme.border()

		var bg_panel: PanelContainer = rw["bg_panel"]
		var row_sb := StyleBoxFlat.new()
		row_sb.bg_color = stripe_bg if (ri % 2 == 1) else clear_bg
		row_sb.content_margin_left = OpenUITheme.SPACE_ML
		row_sb.content_margin_right = OpenUITheme.SPACE_ML
		row_sb.content_margin_top = OpenUITheme.SPACE_XS
		row_sb.content_margin_bottom = OpenUITheme.SPACE_XS
		bg_panel.add_theme_stylebox_override("panel", row_sb)

		var row_vals: Array = (_rows[ri] as Dictionary)["values"]
		var cells: Array = rw["cells"]
		for ci in range(_col_defs.size()):
			if ci >= cells.size():
				continue
			var col_d: Dictionary = _col_defs[ci]
			var cell_info: Dictionary = cells[ci]
			var val_str := str(row_vals[ci]) if ci < row_vals.size() else ""
			var dirty := _is_cell_dirty(ri, ci)
			_sync_cell_widget(cell_info, col_d, val_str, dirty, streaming, theme)

	_footer_divider.visible = true
	_footer_divider.color = theme.border()
	_footer_margin.visible = true
	_render_footer(theme, streaming)


func _sync_headers(theme: OpenUITheme) -> void:
	while _header_labels.size() > _col_defs.size():
		var old_l: Label = _header_labels.pop_back()
		_header_row.remove_child(old_l)
		old_l.queue_free()

	for ci in range(_col_defs.size()):
		var col_d: Dictionary = _col_defs[ci]
		var lbl: Label
		if ci < _header_labels.size():
			lbl = _header_labels[ci]
		else:
			lbl = Label.new()
			lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			lbl.clip_text = true
			_header_row.add_child(lbl)
			_header_labels.append(lbl)

		lbl.text = str(col_d["header"])
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT if str(col_d["type"]) == "number" else HORIZONTAL_ALIGNMENT_LEFT
		var col_w := float(col_d["width"])
		if col_w > 0.0:
			lbl.custom_minimum_size = Vector2(clampf(col_w, 64.0, 420.0), 0.0)
		else:
			lbl.custom_minimum_size = Vector2.ZERO
		lbl.add_theme_color_override("font_color", theme.text_secondary())
		lbl.add_theme_font_override("font", _H.bold_font())
		lbl.add_theme_font_size_override("font_size", OpenUITheme.FONT_XS)


func _create_row_widget(ri: int) -> Dictionary:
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
	for ci in range(_col_defs.size()):
		var col_d: Dictionary = _col_defs[ci]
		var ctype := str(col_d["type"])
		var col_w := float(col_d["width"])
		var min_w := clampf(col_w, 64.0, 420.0) if col_w > 0.0 else 0.0

		if ctype == "select":
			var opt := OptionButton.new()
			opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			opt.custom_minimum_size = Vector2(min_w, 32)
			opt.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
			var opt_values: Array = []
			for o in (col_d["options"] as Array):
				var od: Dictionary = o
				opt.add_item(str(od["label"]))
				opt_values.append(str(od["value"]))
			var captured_ri := ri
			var captured_ci := ci
			opt.item_selected.connect(func(sel_idx: int) -> void:
				_on_select_cell_changed(captured_ri, captured_ci, sel_idx)
			)
			hbox.add_child(opt)
			cells.append({
				"kind": "select",
				"edit": null,
				"opt": opt,
				"opt_values": opt_values,
			})
		else:
			var edit := LineEdit.new()
			edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			edit.custom_minimum_size = Vector2(min_w, 32)
			if ctype == "number":
				edit.alignment = HORIZONTAL_ALIGNMENT_RIGHT
				edit.placeholder_text = "0"
			elif ctype == "date-single":
				edit.placeholder_text = "YYYY-MM-DD"
			elif ctype == "url":
				edit.placeholder_text = "https://..."
			else:
				edit.placeholder_text = "—"
			var captured_ri := ri
			var captured_ci := ci
			edit.text_changed.connect(func(new_text: String) -> void:
				_on_text_cell_changed(captured_ri, captured_ci, new_text)
			)
			hbox.add_child(edit)
			cells.append({
				"kind": "text",
				"edit": edit,
				"opt": null,
				"opt_values": [],
			})

	_body_box.add_child(wrap)
	return {
		"wrap": wrap,
		"divider": divider,
		"bg_panel": bg_panel,
		"hbox": hbox,
		"cells": cells,
	}


func _sync_cell_widget(
	cell_info: Dictionary,
	_col_d: Dictionary,
	val_str: String,
	dirty: bool,
	streaming: bool,
	theme: OpenUITheme
) -> void:
	if str(cell_info["kind"]) == "select":
		var opt: OptionButton = cell_info["opt"]
		var opt_values: Array = cell_info["opt_values"]
		opt.disabled = streaming
		var target_idx := opt_values.find(val_str)
		if target_idx >= 0 and opt.selected != target_idx:
			opt.select(target_idx)
		elif target_idx < 0 and opt.item_count > 0 and opt.selected == -1:
			opt.select(0)
		_apply_cell_input_style(opt, theme, dirty, true)
	else:
		var edit: LineEdit = cell_info["edit"]
		edit.editable = not streaming
		if not edit.has_focus() and edit.text != val_str:
			edit.text = val_str
		_apply_cell_input_style(edit, theme, dirty, false)


func _apply_cell_input_style(ctrl: Control, theme: OpenUITheme, dirty: bool, is_option: bool) -> void:
	var sb_n := StyleBoxFlat.new()
	OpenUITheme.apply_crisp_corners(sb_n, OpenUITheme.RADIUS_S, 12)
	sb_n.set_border_width_all(1)
	sb_n.content_margin_left = OpenUITheme.SPACE_S
	sb_n.content_margin_right = OpenUITheme.SPACE_S
	sb_n.content_margin_top = OpenUITheme.SPACE_2XS
	sb_n.content_margin_bottom = OpenUITheme.SPACE_2XS
	if dirty:
		sb_n.bg_color = theme.surface_sunk().lerp(theme.accent(), 0.14 if theme.is_dark() else 0.08)
		sb_n.border_color = theme.semantic_border("brand")
	else:
		sb_n.bg_color = theme.surface_sunk() if theme.is_dark() else theme.surface()
		sb_n.border_color = theme.border()

	var sb_f := sb_n.duplicate() as StyleBoxFlat
	sb_f.set_border_width_all(1)
	sb_f.border_color = theme.accent()

	var sb_ro := sb_n.duplicate() as StyleBoxFlat
	sb_ro.bg_color = Color(theme.surface_sunk().r, theme.surface_sunk().g, theme.surface_sunk().b, 0.55)
	sb_ro.border_color = theme.border()

	ctrl.add_theme_stylebox_override("normal", sb_n)
	ctrl.add_theme_stylebox_override("focus", sb_f)
	if is_option:
		var sb_h := sb_n.duplicate() as StyleBoxFlat
		sb_h.border_color = theme.border_emphasis()
		ctrl.add_theme_stylebox_override("hover", sb_h)
		ctrl.add_theme_stylebox_override("pressed", sb_f)
		ctrl.add_theme_stylebox_override("disabled", sb_ro)
		ctrl.add_theme_color_override("font_color", theme.text_primary())
		ctrl.add_theme_color_override("font_hover_color", theme.text_primary())
		ctrl.add_theme_color_override("font_pressed_color", theme.text_primary())
		ctrl.add_theme_color_override("font_disabled_color", theme.text_tertiary())
	else:
		ctrl.add_theme_stylebox_override("read_only", sb_ro)
		ctrl.add_theme_color_override("font_color", theme.text_primary())
		ctrl.add_theme_color_override("font_uneditable_color", theme.text_secondary())
		ctrl.add_theme_color_override("font_placeholder_color", theme.text_tertiary())
		ctrl.add_theme_color_override("caret_color", theme.accent())
		ctrl.add_theme_color_override("selection_color", Color(theme.accent().r, theme.accent().g, theme.accent().b, 0.35))
	ctrl.add_theme_font_size_override("font_size", OpenUITheme.FONT_XS)


func _render_footer(theme: OpenUITheme, streaming: bool) -> void:
	var has_changes := _dirty_count > 0
	var badge_sb := StyleBoxFlat.new()
	OpenUITheme.apply_crisp_corners(badge_sb, OpenUITheme.RADIUS_PILL, OpenUITheme.RADIUS_PILL)
	badge_sb.content_margin_left = OpenUITheme.SPACE_SM
	badge_sb.content_margin_right = OpenUITheme.SPACE_SM
	badge_sb.content_margin_top = OpenUITheme.SPACE_3XS
	badge_sb.content_margin_bottom = OpenUITheme.SPACE_3XS

	if has_changes:
		badge_sb.set_border_width_all(1)
		badge_sb.bg_color = theme.semantic_bg("brand")
		badge_sb.border_color = theme.semantic_border("brand")
		_status_lbl.text = "●  %d unsaved %s" % [_dirty_count, "change" if _dirty_count == 1 else "changes"]
		_status_lbl.add_theme_color_override("font_color", theme.text_brand())
	elif _just_saved:
		badge_sb.set_border_width_all(1)
		badge_sb.bg_color = theme.semantic_bg("success")
		badge_sb.border_color = theme.semantic_border("success")
		_status_lbl.text = "✓  Changes saved"
		_status_lbl.add_theme_color_override("font_color", theme.semantic_text("success"))
	else:
		badge_sb.set_border_width_all(0)
		badge_sb.bg_color = Color(0.0, 0.0, 0.0, 0.0)
		badge_sb.content_margin_left = 0
		_status_lbl.text = "Click any cell to edit inline"
		_status_lbl.add_theme_color_override("font_color", theme.text_tertiary())

	_status_badge.add_theme_stylebox_override("panel", badge_sb)
	_status_lbl.add_theme_font_size_override("font_size", OpenUITheme.FONT_XS)

	_reset_btn.disabled = streaming or not has_changes
	_save_btn.disabled = streaming or not has_changes
	_H.apply_button_style(_reset_btn, theme, "secondary", false, "small", OpenUITheme.RADIUS_M)
	_H.apply_button_style(_save_btn, theme, "primary", false, "small", OpenUITheme.RADIUS_M)


func _clear_row_widgets() -> void:
	for rw in _row_widgets:
		var w: Control = (rw as Dictionary)["wrap"]
		_body_box.remove_child(w)
		w.queue_free()
	_row_widgets.clear()


func _on_text_cell_changed(ri: int, ci: int, new_text: String) -> void:
	if _syncing or ri < 0 or ri >= _rows.size():
		return
	var vals: Array = (_rows[ri] as Dictionary)["values"]
	if ci < 0 or ci >= vals.size():
		return
	vals[ci] = new_text
	_just_saved = false
	_recalculate_dirty()
	var theme := _H.get_theme(_last_ctx)
	if ri < _row_widgets.size():
		var cells: Array = (_row_widgets[ri] as Dictionary)["cells"]
		if ci < cells.size():
			var cell_info: Dictionary = cells[ci]
			_apply_cell_input_style(cell_info["edit"] as Control, theme, _is_cell_dirty(ri, ci), false)
	_render_footer(theme, _H.is_streaming(_last_ctx))


func _on_select_cell_changed(ri: int, ci: int, sel_idx: int) -> void:
	if _syncing or ri < 0 or ri >= _rows.size() or ri >= _row_widgets.size():
		return
	var cells: Array = (_row_widgets[ri] as Dictionary)["cells"]
	if ci < 0 or ci >= cells.size():
		return
	var cell_info: Dictionary = cells[ci]
	var opt_values: Array = cell_info["opt_values"]
	if sel_idx < 0 or sel_idx >= opt_values.size():
		return
	var vals: Array = (_rows[ri] as Dictionary)["values"]
	if ci < vals.size():
		vals[ci] = str(opt_values[sel_idx])
	_just_saved = false
	_recalculate_dirty()
	var theme := _H.get_theme(_last_ctx)
	_apply_cell_input_style(cell_info["opt"] as Control, theme, _is_cell_dirty(ri, ci), true)
	_render_footer(theme, _H.is_streaming(_last_ctx))


func _on_reset_pressed() -> void:
	if _H.is_streaming(_last_ctx) or not _has_baseline:
		return
	_syncing = true
	_rows = _clone_rows(_baseline_rows)
	_dirty_count = 0
	_just_saved = false
	var theme := _H.get_theme(_last_ctx)
	for ri in range(mini(_rows.size(), _row_widgets.size())):
		var vals: Array = (_rows[ri] as Dictionary)["values"]
		var cells: Array = (_row_widgets[ri] as Dictionary)["cells"]
		for ci in range(mini(_col_defs.size(), cells.size())):
			var cell_info: Dictionary = cells[ci]
			var v := str(vals[ci]) if ci < vals.size() else ""
			if str(cell_info["kind"]) == "select":
				var opt: OptionButton = cell_info["opt"]
				var opt_values: Array = cell_info["opt_values"]
				var idx := opt_values.find(v)
				if idx >= 0:
					opt.select(idx)
				_apply_cell_input_style(opt, theme, false, true)
			else:
				var edit: LineEdit = cell_info["edit"]
				edit.text = v
				_apply_cell_input_style(edit, theme, false, false)
	_render_footer(theme, false)
	_syncing = false


func _on_save_pressed() -> void:
	if _H.is_streaming(_last_ctx):
		return
	var payload: Array = []
	for r in _rows:
		var d: Dictionary = r
		var raw_vals: Array = d["values"]
		var typed_vals: Array = []
		for ci in range(_col_defs.size()):
			var ctype := str((_col_defs[ci] as Dictionary)["type"])
			var s := str(raw_vals[ci]) if ci < raw_vals.size() else ""
			if ctype == "number":
				var trimmed := s.strip_edges()
				if trimmed.is_valid_int():
					typed_vals.append(trimmed.to_int())
				elif trimmed.is_valid_float():
					typed_vals.append(trimmed.to_float())
				else:
					typed_vals.append(s)
			else:
				typed_vals.append(s)
		payload.append({
			"id": str(d["id"]),
			"values": typed_vals,
		})

	if _last_ctx != null:
		if not _table_name.is_empty() and _last_ctx.has_method("set_field_value"):
			_last_ctx.set_field_value(_table_name, payload, "editable_table")
		if _last_ctx.has_method("trigger_action"):
			_last_ctx.trigger_action("Save Changes", null, false)

	_baseline_rows = _clone_rows(_rows)
	_has_baseline = true
	_dirty_count = 0
	_just_saved = true
	var theme := _H.get_theme(_last_ctx)
	for ri in range(_row_widgets.size()):
		var cells: Array = (_row_widgets[ri] as Dictionary)["cells"]
		for ci in range(cells.size()):
			var cell_info: Dictionary = cells[ci]
			if str(cell_info["kind"]) == "select":
				_apply_cell_input_style(cell_info["opt"] as Control, theme, false, true)
			else:
				_apply_cell_input_style(cell_info["edit"] as Control, theme, false, false)
	_render_footer(theme, false)
