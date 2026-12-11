class_name OpenUIOptionCardsComponent
extends VBoxContainer
## Responsive grid of interactive visual OptionCard selection cards ("single" | "multiple"),
## featuring crisp accent selection rings, checkmark indicators, optional top Icon/Image,
## reactive $value / form state integration, and full form validation cleanup.

const _H = preload("res://addons/openui/components/content/openui_ui_helpers.gd")

var _grid: GridContainer = null

var _syncing: bool = false
var _field_name: String = ""
var _registered_name: String = ""
var _mode: String = "single"
var _set_value: Callable = Callable()
var _last_ctx: Variant = null
var _bound_scope: Variant = null

var _cards: Array = []  # Array[Dictionary]
var _values: Array = [] # Array[String]
var _selected_single: String = ""
var _selected_multi: Array = []


func _init() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	set_meta("openui_flex_grow", true)
	add_theme_constant_override("separation", 0)

	_grid = GridContainer.new()
	_grid.name = "OptionCardsGrid"
	_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_grid.columns = 2
	_grid.add_theme_constant_override("h_separation", OpenUITheme.SPACE_M)
	_grid.add_theme_constant_override("v_separation", OpenUITheme.SPACE_M)
	add_child(_grid)

	resized.connect(_update_grid_columns)


func _exit_tree() -> void:
	_disconnect_scope()
	if not _registered_name.is_empty():
		_H.unregister_field_owned(_last_ctx, _registered_name, get_instance_id())
	_registered_name = ""


func _disconnect_scope() -> void:
	if _bound_scope != null and is_instance_valid(_bound_scope):
		if _bound_scope.has_signal("errors_changed") and _bound_scope.is_connected("errors_changed", _on_errors_changed):
			_bound_scope.disconnect("errors_changed", _on_errors_changed)
	_bound_scope = null


func _connect_scope(scope: Variant) -> void:
	if _bound_scope == scope:
		return
	_disconnect_scope()
	_bound_scope = scope
	if _bound_scope != null and is_instance_valid(_bound_scope) and _bound_scope.has_signal("errors_changed"):
		if not _bound_scope.is_connected("errors_changed", _on_errors_changed):
			_bound_scope.connect("errors_changed", _on_errors_changed)


func _on_errors_changed(_arg: Variant = null) -> void:
	_refresh_card_styles()


func _get_current_value() -> Variant:
	if _mode == "single":
		return _selected_single
	return _selected_multi.duplicate()


func _has_error() -> bool:
	if _field_name.is_empty():
		return false
	var err := ""
	if _bound_scope != null and is_instance_valid(_bound_scope) and _bound_scope.has_method("get_error"):
		err = str(_bound_scope.get_error(_field_name))
	elif _last_ctx != null and _last_ctx.has_method("get_field_error"):
		err = str(_last_ctx.get_field_error(_field_name))
	return not err.is_empty()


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

	_mode = _H.prop_str(props, "type", "single").strip_edges().to_lower()
	if _mode != "multiple":
		_mode = "single"

	var raw_items := _H.as_array(props.get("items", []))
	var items: Array = []
	for i in range(raw_items.size()):
		var p := _H.extract_props(raw_items[i])
		if p.is_empty():
			continue
		var val := _H.prop_str(p, "value", "option_%d" % i)
		items.append({
			"value": val,
			"title": _H.prop_str(p, "title", val),
			"subtitle": _H.prop_str(p, "subtitle", ""),
			"topContent": p.get("topContent", null),
			"disabled": _H.prop_bool(p, "disabled", false),
		})

	var raw_def: Variant = props.get("defaultValue", null)
	var default_val: Variant = "" if _mode == "single" else []
	if raw_def != null:
		if _mode == "single":
			if typeof(raw_def) == TYPE_ARRAY and not (raw_def as Array).is_empty():
				default_val = _H.format_scalar((raw_def as Array)[0])
			else:
				default_val = _H.format_scalar(raw_def)
		else:
			if typeof(raw_def) == TYPE_ARRAY:
				var arr: Array = []
				for x in (raw_def as Array):
					var xs := _H.format_scalar(x)
					if not xs.is_empty() and not arr.has(xs):
						arr.append(xs)
				default_val = arr
			else:
				var s := _H.format_scalar(raw_def)
				default_val = [s] if not s.is_empty() else []

	_set_value = Callable()
	var resolved: Variant = default_val
	if ctx != null and ctx.has_method("resolve_state_field"):
		var field: Dictionary = ctx.resolve_state_field(_field_name, props.get("value", null), "option_cards", default_val)
		var sv: Variant = field.get("set_value", Callable())
		if sv is Callable:
			_set_value = sv
		var fv: Variant = field.get("value", null)
		if fv != null:
			resolved = fv
	elif props.get("value", null) != null and not (props["value"] is OpenUITypes.ReactiveAssign):
		resolved = props["value"]

	if _mode == "single":
		if typeof(resolved) == TYPE_ARRAY:
			_selected_single = _H.format_scalar((resolved as Array)[0]) if not (resolved as Array).is_empty() else ""
		else:
			_selected_single = _H.format_scalar(resolved)
		_selected_multi = []
	else:
		_selected_single = ""
		_selected_multi = []
		if typeof(resolved) == TYPE_ARRAY:
			for x in (resolved as Array):
				var xs := _H.format_scalar(x)
				if not xs.is_empty() and not _selected_multi.has(xs):
					_selected_multi.append(xs)
		elif typeof(resolved) == TYPE_STRING and not (resolved as String).is_empty():
			_selected_multi.append(resolved as String)

	var streaming := _H.is_streaming(ctx)
	while _cards.size() > items.size():
		var old_idx := _cards.size() - 1
		var old_c: Dictionary = _cards.pop_back()
		var old_slot_host: VBoxContainer = old_c["slot_host"]
		if ctx != null and ctx.has_method("render_slot"):
			ctx.render_slot(old_slot_host, "opt_top_%d" % old_idx, null)
		var pnl: PanelContainer = old_c["panel"]
		_grid.remove_child(pnl)
		pnl.queue_free()

	var form_scope: Variant = _H.get_form_scope(ctx)
	var form_name := _H.get_form_name(ctx)

	_values = []
	for i in range(items.size()):
		var item: Dictionary = items[i]
		var val := str(item["value"])
		_values.append(val)

		var card: Dictionary
		if i < _cards.size():
			card = _cards[i]
		else:
			card = _create_card(i)
			_cards.append(card)

		var btn: Button = card["btn"]
		var icon_badge: PanelContainer = card["icon_badge"]
		var icon_lbl: Label = card["icon_lbl"]
		var slot_host: VBoxContainer = card["slot_host"]
		var title_lbl: Label = card["title_lbl"]
		var sub_lbl: Label = card["sub_lbl"]

		var is_disabled := streaming or bool(item["disabled"])
		card["disabled"] = is_disabled
		btn.disabled = is_disabled
		btn.mouse_default_cursor_shape = Control.CURSOR_ARROW if is_disabled else Control.CURSOR_POINTING_HAND

		var top_content: Variant = item["topContent"]
		var handled_as_icon := false
		if top_content != null:
			if typeof(top_content) == TYPE_STRING:
				handled_as_icon = true
			elif top_content is OpenUITypes.ElementNode and (top_content as OpenUITypes.ElementNode).type_name == "Icon":
				handled_as_icon = true
			elif typeof(top_content) == TYPE_DICTIONARY and (top_content as Dictionary).has("name") and not (top_content as Dictionary).has("src"):
				handled_as_icon = true

		if handled_as_icon:
			if slot_host.visible and ctx != null and ctx.has_method("render_slot"):
				ctx.render_slot(slot_host, "opt_top_%d" % i, null)
			slot_host.visible = false
			var glyph := _H.icon_glyph(top_content)
			icon_badge.visible = not glyph.is_empty()
			icon_lbl.text = glyph
		elif top_content != null and ctx != null and ctx.has_method("render_slot"):
			icon_badge.visible = false
			slot_host.visible = true
			ctx.render_slot(slot_host, "opt_top_%d" % i, top_content, form_scope, form_name)
		else:
			if slot_host.visible and ctx != null and ctx.has_method("render_slot"):
				ctx.render_slot(slot_host, "opt_top_%d" % i, null)
			slot_host.visible = false
			icon_badge.visible = false

		title_lbl.text = str(item["title"])
		title_lbl.add_theme_color_override("font_color", theme.text_primary())
		title_lbl.add_theme_font_override("font", _H.bold_font())
		title_lbl.add_theme_font_size_override("font_size", OpenUITheme.FONT_SM)

		var sub := str(item["subtitle"])
		sub_lbl.text = sub
		sub_lbl.visible = not sub.is_empty()
		sub_lbl.add_theme_color_override("font_color", theme.text_secondary())
		sub_lbl.add_theme_font_size_override("font_size", OpenUITheme.FONT_XS)

	_update_grid_columns()
	_connect_scope(next_scope)

	var rules := _H.parse_rules_any(props.get("rules", null))
	if not _field_name.is_empty() and not rules.is_empty():
		_H.register_field_owned(ctx, _field_name, rules, _get_current_value, get_instance_id())
		_registered_name = _field_name
	elif not _registered_name.is_empty():
		_H.unregister_field_owned(ctx, _registered_name, get_instance_id())
		_registered_name = ""

	_refresh_card_styles()
	_syncing = false


func _create_card(idx: int) -> Dictionary:
	var pnl := PanelContainer.new()
	pnl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pnl.size_flags_vertical = Control.SIZE_EXPAND_FILL

	var btn := Button.new()
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.size_flags_vertical = Control.SIZE_EXPAND_FILL
	btn.focus_mode = Control.FOCUS_ALL
	btn.pressed.connect(func() -> void:
		_on_card_pressed(idx)
	)
	pnl.add_child(btn)

	var margin := MarginContainer.new()
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	margin.size_flags_vertical = Control.SIZE_EXPAND_FILL
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override("margin_left", OpenUITheme.SPACE_ML)
	margin.add_theme_constant_override("margin_right", OpenUITheme.SPACE_ML)
	margin.add_theme_constant_override("margin_top", OpenUITheme.SPACE_M)
	margin.add_theme_constant_override("margin_bottom", OpenUITheme.SPACE_M)
	pnl.add_child(margin)

	var vb := VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_theme_constant_override("separation", OpenUITheme.SPACE_S)
	margin.add_child(vb)

	var top_row := HBoxContainer.new()
	top_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_row.add_theme_constant_override("separation", OpenUITheme.SPACE_S)
	vb.add_child(top_row)

	var icon_badge := PanelContainer.new()
	icon_badge.custom_minimum_size = Vector2(32, 32)
	icon_badge.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	icon_badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	icon_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon_badge.visible = false
	top_row.add_child(icon_badge)

	var icon_lbl := Label.new()
	icon_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	icon_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	icon_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	icon_lbl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	icon_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon_badge.add_child(icon_lbl)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_row.add_child(spacer)

	var check_pnl := PanelContainer.new()
	check_pnl.custom_minimum_size = Vector2(20, 20)
	check_pnl.size_flags_horizontal = Control.SIZE_SHRINK_END
	check_pnl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	check_pnl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_row.add_child(check_pnl)

	var check_lbl := Label.new()
	check_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	check_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	check_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	check_lbl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	check_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	check_pnl.add_child(check_lbl)

	var slot_host := VBoxContainer.new()
	slot_host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slot_host.mouse_filter = Control.MOUSE_FILTER_IGNORE
	slot_host.visible = false
	vb.add_child(slot_host)

	var title_lbl := Label.new()
	title_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(title_lbl)

	var sub_lbl := Label.new()
	sub_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sub_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sub_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(sub_lbl)

	_grid.add_child(pnl)
	return {
		"panel": pnl,
		"btn": btn,
		"icon_badge": icon_badge,
		"icon_lbl": icon_lbl,
		"slot_host": slot_host,
		"check_pnl": check_pnl,
		"check_lbl": check_lbl,
		"title_lbl": title_lbl,
		"sub_lbl": sub_lbl,
		"disabled": false,
	}


func _refresh_card_styles() -> void:
	var theme := _H.get_theme(_last_ctx)
	var has_err := _has_error()

	for i in range(_cards.size()):
		var card: Dictionary = _cards[i]
		var val := str(_values[i]) if i < _values.size() else ""
		var is_active := (_selected_single == val) if _mode == "single" else _selected_multi.has(val)
		var is_disabled := bool(card["disabled"])

		var pnl: PanelContainer = card["panel"]
		var btn: Button = card["btn"]
		var icon_badge: PanelContainer = card["icon_badge"]
		var icon_lbl: Label = card["icon_lbl"]
		var check_pnl: PanelContainer = card["check_pnl"]
		var check_lbl: Label = card["check_lbl"]

		var card_sb := StyleBoxFlat.new()
		OpenUITheme.apply_crisp_corners(card_sb, OpenUITheme.RADIUS_XL, 24)
		card_sb.content_margin_left = 1
		card_sb.content_margin_right = 1
		card_sb.content_margin_top = 1
		card_sb.content_margin_bottom = 1
		if is_active:
			card_sb.set_border_width_all(2)
			card_sb.border_color = theme.destructive() if has_err else theme.accent()
			card_sb.bg_color = theme.surface().lerp(theme.accent(), 0.14 if theme.is_dark() else 0.08)
		else:
			card_sb.set_border_width_all(1)
			card_sb.border_color = theme.destructive() if has_err else theme.border_interactive()
			card_sb.bg_color = theme.surface()
		pnl.add_theme_stylebox_override("panel", card_sb)
		pnl.modulate = Color(1.0, 1.0, 1.0, 0.55) if is_disabled else Color(1.0, 1.0, 1.0, 1.0)

		var btn_n := StyleBoxEmpty.new()
		var btn_h := StyleBoxFlat.new()
		OpenUITheme.apply_crisp_corners(btn_h, OpenUITheme.RADIUS_XL - 1, 24)
		btn_h.set_border_width_all(0)
		btn_h.bg_color = Color(1.0, 1.0, 1.0, 0.04) if theme.is_dark() else Color(0.0, 0.0, 0.0, 0.03)
		var btn_p := btn_h.duplicate() as StyleBoxFlat
		btn_p.bg_color = Color(1.0, 1.0, 1.0, 0.08) if theme.is_dark() else Color(0.0, 0.0, 0.0, 0.06)
		btn.add_theme_stylebox_override("normal", btn_n)
		btn.add_theme_stylebox_override("hover", btn_h)
		btn.add_theme_stylebox_override("pressed", btn_p)
		btn.add_theme_stylebox_override("disabled", btn_n)
		btn.add_theme_stylebox_override("focus", theme.make_button("secondary", "focus", has_err, OpenUITheme.RADIUS_XL))

		var badge_sb := StyleBoxFlat.new()
		OpenUITheme.apply_crisp_corners(badge_sb, OpenUITheme.RADIUS_M, 12)
		badge_sb.set_border_width_all(1)
		if is_active:
			badge_sb.bg_color = theme.semantic_bg("brand")
			badge_sb.border_color = theme.semantic_border("brand")
			icon_lbl.add_theme_color_override("font_color", theme.text_brand())
		else:
			badge_sb.bg_color = theme.surface_sunk()
			badge_sb.border_color = theme.border()
			icon_lbl.add_theme_color_override("font_color", theme.text_secondary())
		icon_badge.add_theme_stylebox_override("panel", badge_sb)
		icon_lbl.add_theme_font_size_override("font_size", OpenUITheme.FONT_MD)

		var chk_sb := StyleBoxFlat.new()
		var chk_radius := OpenUITheme.RADIUS_PILL if _mode == "single" else OpenUITheme.RADIUS_XS
		OpenUITheme.apply_crisp_corners(chk_sb, chk_radius, 12)
		chk_sb.set_border_width_all(1)
		if is_active:
			chk_sb.bg_color = theme.accent()
			chk_sb.border_color = theme.accent()
			check_lbl.text = "✓"
			check_lbl.add_theme_color_override("font_color", theme.accent_text())
		else:
			chk_sb.bg_color = Color(0.0, 0.0, 0.0, 0.0)
			chk_sb.border_color = theme.border_interactive()
			check_lbl.text = ""
		check_pnl.add_theme_stylebox_override("panel", chk_sb)
		check_lbl.add_theme_font_override("font", _H.bold_font())
		check_lbl.add_theme_font_size_override("font_size", OpenUITheme.FONT_2XS)


func _update_grid_columns() -> void:
	if _grid == null:
		return
	var count := _cards.size()
	if count <= 1:
		_grid.columns = 1
		return
	var w := size.x
	if w <= 0.0:
		w = 640.0
	var max_cols := 3 if w >= 660.0 else (2 if w >= 360.0 else 1)
	_grid.columns = maxi(1, mini(max_cols, count))


func _on_card_pressed(idx: int) -> void:
	if _syncing or idx < 0 or idx >= _values.size():
		return
	if _H.is_streaming(_last_ctx):
		return
	if idx < _cards.size() and bool((_cards[idx] as Dictionary)["disabled"]):
		return

	var val := str(_values[idx])
	if _mode == "single":
		_selected_single = "" if _selected_single == val else val
		if _set_value.is_valid():
			_set_value.call(_selected_single)
	else:
		if _selected_multi.has(val):
			_selected_multi.erase(val)
		else:
			_selected_multi.append(val)
		if _set_value.is_valid():
			_set_value.call(_selected_multi.duplicate())

	_refresh_card_styles()
	if not _field_name.is_empty() and _last_ctx != null and _last_ctx.has_method("validate_field"):
		_last_ctx.validate_field(_field_name)
