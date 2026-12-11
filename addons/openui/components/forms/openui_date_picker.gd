class_name OpenUIDatePickerComponent
extends VBoxContainer
## ISO DatePicker (YYYY-MM-DD) supporting "single" and "range" modes with a visual
## clickable calendar grid popup, Today/+7d/Clear quick-pick pills, focus/edit
## preservation, reactive $binding, and ISO format validation.

const _H = preload("res://addons/openui/components/content/openui_ui_helpers.gd")

const _ISO_DATE_PATTERN := "^\\d{4}-(0[1-9]|1[0-2])-(0[1-9]|[12]\\d|3[01])$"
const _WEEKDAYS := ["Mo", "Tu", "We", "Th", "Fr", "Sa", "Su"]
const _MONTH_NAMES := [
	"January",
	"February",
	"March",
	"April",
	"May",
	"June",
	"July",
	"August",
	"September",
	"October",
	"November",
	"December",
]
const _CELL_W := 34
const _CELL_H := 32
const _GRID_GAP := 4
const _POPUP_PAD := 12

var _inputs_row: HBoxContainer = null
var _start_edit: LineEdit = null
var _range_sep: Label = null
var _end_edit: LineEdit = null
var _calendar_btn: Button = null
var _pills_row: HFlowContainer = null
var _today_btn: Button = null
var _week_btn: Button = null
var _clear_btn: Button = null

# Visual calendar popup nodes
var _calendar_popup: PopupPanel = null
var _popup_vbox: VBoxContainer = null
var _prev_month_btn: Button = null
var _month_year_lbl: Label = null
var _next_month_btn: Button = null
var _weekday_labels: Array = []
var _days_grid: GridContainer = null
var _popup_divider: ColorRect = null
var _popup_today_btn: Button = null
var _popup_clear_btn: Button = null

var _view_year: int = 2026
var _view_month: int = 1
var _visible_weeks: int = 5
var _range_pick_phase: int = 0  # 0 = pick start (or fresh range), 1 = pick end

var _syncing: bool = false
var _mode: String = "single"
var _field_name: String = ""
var _registered_name: String = ""
var _set_value: Callable = Callable()
var _last_ctx: Variant = null
var _bound_scope: Variant = null


func _init() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	set_meta("openui_flex_grow", true)
	add_theme_constant_override("separation", OpenUITheme.SPACE_XS)

	var today_dict := _today_date_dict()
	_view_year = int(today_dict["year"])
	_view_month = int(today_dict["month"])

	_inputs_row = HBoxContainer.new()
	_inputs_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_inputs_row.add_theme_constant_override("separation", OpenUITheme.SPACE_S)
	add_child(_inputs_row)

	_start_edit = LineEdit.new()
	_start_edit.placeholder_text = "YYYY-MM-DD"
	_start_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_start_edit.custom_minimum_size = Vector2(0, 38)
	_start_edit.text_changed.connect(_on_input_changed)
	_start_edit.focus_entered.connect(_on_focus_entered)
	_start_edit.focus_exited.connect(_on_focus_exited)
	_inputs_row.add_child(_start_edit)

	_range_sep = Label.new()
	_range_sep.text = "→"
	_range_sep.visible = false
	_inputs_row.add_child(_range_sep)

	_end_edit = LineEdit.new()
	_end_edit.placeholder_text = "YYYY-MM-DD"
	_end_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_end_edit.custom_minimum_size = Vector2(0, 38)
	_end_edit.visible = false
	_end_edit.text_changed.connect(_on_input_changed)
	_end_edit.focus_entered.connect(_on_focus_entered)
	_end_edit.focus_exited.connect(_on_focus_exited)
	_inputs_row.add_child(_end_edit)

	_calendar_btn = Button.new()
	_calendar_btn.text = "📅"
	_calendar_btn.tooltip_text = "Open calendar"
	_calendar_btn.custom_minimum_size = Vector2(38, 38)
	_calendar_btn.pressed.connect(_on_calendar_button_pressed)
	_inputs_row.add_child(_calendar_btn)

	_pills_row = HFlowContainer.new()
	_pills_row.add_theme_constant_override("h_separation", OpenUITheme.SPACE_XS)
	_pills_row.add_theme_constant_override("v_separation", OpenUITheme.SPACE_XS)
	add_child(_pills_row)

	_today_btn = Button.new()
	_today_btn.text = "Today"
	_today_btn.pressed.connect(_on_pick_today)
	_pills_row.add_child(_today_btn)

	_week_btn = Button.new()
	_week_btn.text = "+7d"
	_week_btn.pressed.connect(_on_pick_plus_7d)
	_pills_row.add_child(_week_btn)

	_clear_btn = Button.new()
	_clear_btn.text = "Clear"
	_clear_btn.pressed.connect(_on_clear)
	_pills_row.add_child(_clear_btn)

	_build_calendar_popup()


func _build_calendar_popup() -> void:
	_calendar_popup = PopupPanel.new()
	_calendar_popup.name = "CalendarPopup"
	_calendar_popup.wrap_controls = true
	_calendar_popup.window_input.connect(_on_popup_window_input)
	add_child(_calendar_popup)

	_popup_vbox = VBoxContainer.new()
	_popup_vbox.add_theme_constant_override("separation", OpenUITheme.SPACE_S)
	_calendar_popup.add_child(_popup_vbox)

	# Header: <   December 2026   >
	var header := HBoxContainer.new()
	header.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_theme_constant_override("separation", OpenUITheme.SPACE_XS)
	_popup_vbox.add_child(header)

	_prev_month_btn = Button.new()
	_prev_month_btn.text = "‹"
	_prev_month_btn.tooltip_text = "Previous month"
	_prev_month_btn.custom_minimum_size = Vector2(30, 30)
	_prev_month_btn.pressed.connect(_on_prev_month)
	header.add_child(_prev_month_btn)

	_month_year_lbl = Label.new()
	_month_year_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_month_year_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_month_year_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_month_year_lbl)

	_next_month_btn = Button.new()
	_next_month_btn.text = "›"
	_next_month_btn.tooltip_text = "Next month"
	_next_month_btn.custom_minimum_size = Vector2(30, 30)
	_next_month_btn.pressed.connect(_on_next_month)
	header.add_child(_next_month_btn)

	# Weekday header row: Mo Tu We Th Fr Sa Su
	var weekdays_grid := GridContainer.new()
	weekdays_grid.columns = 7
	weekdays_grid.add_theme_constant_override("h_separation", _GRID_GAP)
	weekdays_grid.add_theme_constant_override("v_separation", 0)
	_popup_vbox.add_child(weekdays_grid)

	_weekday_labels = []
	for wd in _WEEKDAYS:
		var lbl := Label.new()
		lbl.text = wd
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		lbl.custom_minimum_size = Vector2(_CELL_W, 22)
		weekdays_grid.add_child(lbl)
		_weekday_labels.append(lbl)

	# Dynamic day grid (exact 4, 5, or 6 visible week rows)
	_days_grid = GridContainer.new()
	_days_grid.columns = 7
	_days_grid.add_theme_constant_override("h_separation", _GRID_GAP)
	_days_grid.add_theme_constant_override("v_separation", _GRID_GAP)
	_popup_vbox.add_child(_days_grid)

	# Subtle divider + footer (Today | Clear)
	_popup_divider = ColorRect.new()
	_popup_divider.custom_minimum_size = Vector2(0, 1)
	_popup_divider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_popup_vbox.add_child(_popup_divider)

	var footer := HBoxContainer.new()
	footer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer.add_theme_constant_override("separation", OpenUITheme.SPACE_S)
	_popup_vbox.add_child(footer)

	_popup_today_btn = Button.new()
	_popup_today_btn.text = "Today"
	_popup_today_btn.pressed.connect(_on_popup_today_pressed)
	footer.add_child(_popup_today_btn)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer.add_child(spacer)

	_popup_clear_btn = Button.new()
	_popup_clear_btn.text = "Clear"
	_popup_clear_btn.pressed.connect(_on_popup_clear_pressed)
	footer.add_child(_popup_clear_btn)


func _exit_tree() -> void:
	_disconnect_scope()
	if not _registered_name.is_empty():
		_H.unregister_field_owned(_last_ctx, _registered_name, get_instance_id())
	_registered_name = ""


func _unhandled_key_input(event: InputEvent) -> void:
	if _calendar_popup != null and _calendar_popup.visible and event is InputEventKey:
		var kev := event as InputEventKey
		if kev.pressed and not kev.echo and kev.keycode == KEY_ESCAPE:
			close_calendar()
			get_viewport().set_input_as_handled()


func _on_popup_window_input(event: InputEvent) -> void:
	if event is InputEventKey:
		var kev := event as InputEventKey
		if kev.pressed and not kev.echo and kev.keycode == KEY_ESCAPE:
			close_calendar()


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
	_refresh_styles()


# ------------------------------------------------------------------------------
# Pure Calendar Date Math (Timezone-Independent Gregorian)
# ------------------------------------------------------------------------------
static func _is_leap_year(year: int) -> bool:
	return (year % 4 == 0 and year % 100 != 0) or (year % 400 == 0)


static func _days_in_month(year: int, month: int) -> int:
	match month:
		1, 3, 5, 7, 8, 10, 12:
			return 31
		4, 6, 9, 11:
			return 30
		2:
			return 29 if _is_leap_year(year) else 28
		_:
			return 30


static func _weekday_mon0(year: int, month: int, day: int) -> int:
	## Sakamoto's algorithm returning 0 = Monday .. 6 = Sunday for any Gregorian date.
	const T := [0, 3, 2, 5, 0, 3, 5, 1, 4, 6, 2, 4]
	var y := year
	if month < 3:
		y -= 1
	var sun0 := (
		y
		+ floori(float(y) / 4.0)
		- floori(float(y) / 100.0)
		+ floori(float(y) / 400.0)
		+ int(T[clampi(month - 1, 0, 11)])
		+ day
	) % 7
	return (sun0 + 6) % 7


static func _format_iso(year: int, month: int, day: int) -> String:
	return "%04d-%02d-%02d" % [year, month, day]


static func _parse_iso(iso: String) -> Dictionary:
	var s := iso.strip_edges()
	var parts := s.split("-")
	if parts.size() != 3:
		return {"valid": false}
	if parts[0].length() != 4 or parts[1].length() != 2 or parts[2].length() != 2:
		return {"valid": false}
	if not parts[0].is_valid_int() or not parts[1].is_valid_int() or not parts[2].is_valid_int():
		return {"valid": false}
	var y := parts[0].to_int()
	var m := parts[1].to_int()
	var d := parts[2].to_int()
	if y < 1 or m < 1 or m > 12:
		return {"valid": false}
	var dim := _days_in_month(y, m)
	if d < 1 or d > dim:
		return {"valid": false}
	return {"valid": true, "year": y, "month": m, "day": d, "key": y * 10000 + m * 100 + d}


static func _date_key(year: int, month: int, day: int) -> int:
	return year * 10000 + month * 100 + day


static func _shift_month(year: int, month: int, delta: int) -> Vector2i:
	var total := (year * 12 + (month - 1)) + delta
	if total < 12:
		total = 12
	var ny := floori(float(total) / 12.0)
	var nm := posmod(total, 12) + 1
	return Vector2i(ny, nm)


static func _today_date_dict() -> Dictionary:
	var d: Dictionary = Time.get_date_dict_from_system()
	return {
		"year": int(d.get("year", 2026)),
		"month": int(d.get("month", 1)),
		"day": int(d.get("day", 1)),
	}


static func _iso_date_offset(days_offset: int) -> String:
	var unix_now := int(Time.get_unix_time_from_system()) + days_offset * 86400
	var d: Dictionary = Time.get_date_dict_from_unix_time(unix_now)
	return "%04d-%02d-%02d" % [int(d.get("year", 2026)), int(d.get("month", 1)), int(d.get("day", 1))]


# ------------------------------------------------------------------------------
# Public Helpers & Calendar Popup Control
# ------------------------------------------------------------------------------
func get_calendar_popup() -> PopupPanel:
	return _calendar_popup


func get_visible_week_count() -> int:
	return _visible_weeks


func navigate_month(delta: int) -> void:
	var ym := _shift_month(_view_year, _view_month, delta)
	_view_year = ym.x
	_view_month = ym.y
	_rebuild_calendar_grid()
	if _calendar_popup != null and _calendar_popup.visible:
		_fit_calendar_popup_size()


func open_calendar() -> void:
	if _calendar_btn.disabled or _calendar_popup == null:
		return
	var parsed_start := _parse_iso(_start_edit.text)
	if bool(parsed_start.get("valid", false)):
		_view_year = int(parsed_start["year"])
		_view_month = int(parsed_start["month"])
	else:
		var td := _today_date_dict()
		_view_year = int(td["year"])
		_view_month = int(td["month"])

	_range_pick_phase = 0
	_refresh_popup_chrome_styles()
	_rebuild_calendar_grid()

	var popup_sz := _compute_popup_size()
	var anchor_rect := _inputs_row.get_global_rect()
	var pos := Vector2(anchor_rect.position.x, anchor_rect.position.y + anchor_rect.size.y + 6.0)

	var vp := get_viewport()
	if vp != null:
		var vp_rect := vp.get_visible_rect()
		if pos.x + float(popup_sz.x) > vp_rect.position.x + vp_rect.size.x - 8.0:
			pos.x = maxf(vp_rect.position.x + 8.0, anchor_rect.position.x + anchor_rect.size.x - float(popup_sz.x))
		if pos.y + float(popup_sz.y) > vp_rect.position.y + vp_rect.size.y - 8.0:
			var above_y := anchor_rect.position.y - float(popup_sz.y) - 6.0
			if above_y >= vp_rect.position.y + 8.0:
				pos.y = above_y
			else:
				pos.y = maxf(vp_rect.position.y + 8.0, vp_rect.position.y + vp_rect.size.y - float(popup_sz.y) - 8.0)

	_calendar_popup.popup(Rect2i(int(roundf(pos.x)), int(roundf(pos.y)), popup_sz.x, popup_sz.y))


func close_calendar() -> void:
	_range_pick_phase = 0
	if _calendar_popup != null and _calendar_popup.visible:
		_calendar_popup.hide()


func _compute_popup_size() -> Vector2i:
	var grid_w := 7 * _CELL_W + 6 * _GRID_GAP
	var grid_h := _visible_weeks * _CELL_H + maxi(0, _visible_weeks - 1) * _GRID_GAP
	_days_grid.custom_minimum_size = Vector2(float(grid_w), float(grid_h))

	# Explicit combined height guarantee: header(30) + weekday(22) + grid + divider(1) + footer(30) + 4*gaps(8) + margins(24)
	var min_w := grid_w + _POPUP_PAD * 2
	var min_h := 30 + 22 + grid_h + 1 + 30 + 4 * OpenUITheme.SPACE_S + _POPUP_PAD * 2 + 6
	var combined := _popup_vbox.get_combined_minimum_size()
	var w := maxi(min_w, int(ceilf(combined.x)) + _POPUP_PAD * 2)
	var h := maxi(min_h, int(ceilf(combined.y)) + _POPUP_PAD * 2 + 4)
	return Vector2i(w, h)


func _fit_calendar_popup_size() -> void:
	if _calendar_popup == null:
		return
	var sz := _compute_popup_size()
	_calendar_popup.size = sz


func _make_day_stylebox(bg: Color, border_col: Color, border_w: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	OpenUITheme.apply_crisp_corners(sb, OpenUITheme.RADIUS_M, 12)
	sb.bg_color = bg
	sb.set_border_width_all(maxi(0, border_w))
	sb.border_color = border_col
	sb.content_margin_left = 2
	sb.content_margin_right = 2
	sb.content_margin_top = 2
	sb.content_margin_bottom = 2
	return sb


func _rebuild_calendar_grid() -> void:
	if _days_grid == null:
		return
	var theme := _H.get_theme(_last_ctx)
	var month_label := "%s %04d" % [str(_MONTH_NAMES[clampi(_view_month - 1, 0, 11)]), _view_year]
	_month_year_lbl.text = month_label

	# Clear existing day cells immediately so GridContainer holds exact visible week rows
	for child in _days_grid.get_children():
		_days_grid.remove_child(child)
		child.queue_free()

	var first_col := _weekday_mon0(_view_year, _view_month, 1)
	var dim := _days_in_month(_view_year, _view_month)
	_visible_weeks = clampi(int(ceilf(float(first_col + dim) / 7.0)), 4, 6)
	var total_cells := _visible_weeks * 7

	var prev_ym := _shift_month(_view_year, _view_month, -1)
	var prev_dim := _days_in_month(prev_ym.x, prev_ym.y)
	var next_ym := _shift_month(_view_year, _view_month, 1)

	var today_d := _today_date_dict()
	var today_key := _date_key(int(today_d["year"]), int(today_d["month"]), int(today_d["day"]))

	var parsed_s := _parse_iso(_start_edit.text)
	var parsed_e := _parse_iso(_end_edit.text) if _mode == "range" else {"valid": false}
	var has_s := bool(parsed_s.get("valid", false))
	var has_e := bool(parsed_e.get("valid", false))
	var s_key := int(parsed_s.get("key", -1)) if has_s else -1
	var e_key := int(parsed_e.get("key", -1)) if has_e else -1
	var range_lo := mini(s_key, e_key) if (has_s and has_e) else -1
	var range_hi := maxi(s_key, e_key) if (has_s and has_e) else -1

	var clear_col := Color(0.0, 0.0, 0.0, 0.0)
	var focus_sb := theme.make_button("secondary", "focus", false, OpenUITheme.RADIUS_M)
	var accent_col := theme.accent()
	var range_bg := theme.semantic_bg("brand")
	var range_hover := Color(accent_col.r, accent_col.g, accent_col.b, 0.24)
	var range_pressed := Color(accent_col.r, accent_col.g, accent_col.b, 0.34)

	for cell_idx in range(total_cells):
		var cy := _view_year
		var cm := _view_month
		var cd := 1
		var in_month := true

		if cell_idx < first_col:
			cy = prev_ym.x
			cm = prev_ym.y
			cd = prev_dim - (first_col - 1 - cell_idx)
			in_month = false
		elif cell_idx >= first_col + dim:
			cy = next_ym.x
			cm = next_ym.y
			cd = (cell_idx - (first_col + dim)) + 1
			in_month = false
		else:
			cd = (cell_idx - first_col) + 1

		var key := _date_key(cy, cm, cd)
		var iso := _format_iso(cy, cm, cd)
		var is_today := (key == today_key)
		var is_selected := (has_s and key == s_key) or (has_e and key == e_key)
		var is_in_range := (_mode == "range" and has_s and has_e and key > range_lo and key < range_hi)

		var btn := Button.new()
		btn.text = str(cd)
		btn.custom_minimum_size = Vector2(_CELL_W, _CELL_H)
		btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		btn.add_theme_font_size_override("font_size", OpenUITheme.FONT_XS)
		btn.set_meta("openui_iso_date", iso)

		if is_selected:
			btn.add_theme_stylebox_override("normal", _make_day_stylebox(accent_col, clear_col, 0))
			btn.add_theme_stylebox_override("hover", _make_day_stylebox(theme.accent_hover(), clear_col, 0))
			btn.add_theme_stylebox_override("pressed", _make_day_stylebox(theme.accent_pressed(), clear_col, 0))
			btn.add_theme_stylebox_override("focus", focus_sb)
			var fg := theme.accent_text()
			btn.add_theme_color_override("font_color", fg)
			btn.add_theme_color_override("font_hover_color", fg)
			btn.add_theme_color_override("font_pressed_color", fg)
			btn.add_theme_color_override("font_focus_color", fg)
			btn.add_theme_font_override("font", _H.bold_font())
		elif is_in_range:
			var b_col := theme.semantic_border("brand") if is_today else clear_col
			var b_w := 1 if is_today else 0
			btn.add_theme_stylebox_override("normal", _make_day_stylebox(range_bg, b_col, b_w))
			btn.add_theme_stylebox_override("hover", _make_day_stylebox(range_hover, b_col, b_w))
			btn.add_theme_stylebox_override("pressed", _make_day_stylebox(range_pressed, b_col, b_w))
			btn.add_theme_stylebox_override("focus", focus_sb)
			var fg := theme.text_brand() if in_month else theme.text_secondary()
			btn.add_theme_color_override("font_color", fg)
			btn.add_theme_color_override("font_hover_color", theme.text_primary())
			btn.add_theme_color_override("font_pressed_color", theme.text_primary())
			btn.add_theme_color_override("font_focus_color", fg)
			if is_today:
				btn.add_theme_font_override("font", _H.bold_font())
		elif is_today:
			var today_border := theme.semantic_border("brand") if theme.is_dark() else accent_col
			btn.add_theme_stylebox_override("normal", _make_day_stylebox(clear_col, today_border, 1))
			btn.add_theme_stylebox_override("hover", _make_day_stylebox(theme.surface_hover(), today_border, 1))
			btn.add_theme_stylebox_override("pressed", _make_day_stylebox(theme.surface_pressed(), today_border, 1))
			btn.add_theme_stylebox_override("focus", focus_sb)
			var fg := theme.text_brand()
			btn.add_theme_color_override("font_color", fg)
			btn.add_theme_color_override("font_hover_color", fg)
			btn.add_theme_color_override("font_pressed_color", fg)
			btn.add_theme_color_override("font_focus_color", fg)
			btn.add_theme_font_override("font", _H.bold_font())
		else:
			btn.add_theme_stylebox_override("normal", _make_day_stylebox(clear_col, clear_col, 0))
			btn.add_theme_stylebox_override("hover", _make_day_stylebox(theme.surface_hover(), clear_col, 0))
			btn.add_theme_stylebox_override("pressed", _make_day_stylebox(theme.surface_pressed(), clear_col, 0))
			btn.add_theme_stylebox_override("focus", focus_sb)
			var fg := theme.text_primary() if in_month else theme.text_tertiary()
			btn.add_theme_color_override("font_color", fg)
			btn.add_theme_color_override("font_hover_color", theme.text_primary())
			btn.add_theme_color_override("font_pressed_color", theme.text_primary())
			btn.add_theme_color_override("font_focus_color", fg)

		btn.pressed.connect(_on_calendar_day_clicked.bind(iso, cy, cm))
		_days_grid.add_child(btn)

	_days_grid.custom_minimum_size = Vector2(
		float(7 * _CELL_W + 6 * _GRID_GAP),
		float(_visible_weeks * _CELL_H + maxi(0, _visible_weeks - 1) * _GRID_GAP)
	)


func _refresh_popup_chrome_styles() -> void:
	if _calendar_popup == null:
		return
	var theme := _H.get_theme(_last_ctx)
	var popup_sb := theme.make_panel("elevated", OpenUITheme.RADIUS_XL, 1)
	popup_sb.content_margin_left = _POPUP_PAD
	popup_sb.content_margin_right = _POPUP_PAD
	popup_sb.content_margin_top = _POPUP_PAD
	popup_sb.content_margin_bottom = _POPUP_PAD
	_calendar_popup.add_theme_stylebox_override("panel", popup_sb)

	_H.apply_button_style(_prev_month_btn, theme, "tertiary", false, "extra-small", OpenUITheme.RADIUS_M)
	_H.apply_button_style(_next_month_btn, theme, "tertiary", false, "extra-small", OpenUITheme.RADIUS_M)

	_month_year_lbl.add_theme_color_override("font_color", theme.text_primary())
	_month_year_lbl.add_theme_font_override("font", _H.bold_font())
	_month_year_lbl.add_theme_font_size_override("font_size", OpenUITheme.FONT_SM)

	for lbl in _weekday_labels:
		var l: Label = lbl
		l.add_theme_color_override("font_color", theme.text_tertiary())
		l.add_theme_font_size_override("font_size", OpenUITheme.FONT_XS)

	_popup_divider.color = theme.border()
	_H.apply_button_style(_popup_today_btn, theme, "secondary", false, "extra-small", OpenUITheme.RADIUS_M)
	_H.apply_button_style(_popup_clear_btn, theme, "tertiary", false, "extra-small", OpenUITheme.RADIUS_M)


func _refresh_styles() -> void:
	var theme := _H.get_theme(_last_ctx)
	var err := ""
	if not _field_name.is_empty():
		if _bound_scope != null and is_instance_valid(_bound_scope) and _bound_scope.has_method("get_error"):
			err = str(_bound_scope.get_error(_field_name))
		elif _last_ctx is Object and _last_ctx.has_method("get_field_error"):
			err = str(_last_ctx.get_field_error(_field_name))
	var has_err := not err.is_empty()
	_H.apply_input_style(_start_edit, theme, has_err, OpenUITheme.RADIUS_M)
	_H.apply_input_style(_end_edit, theme, has_err, OpenUITheme.RADIUS_M)
	_range_sep.add_theme_color_override("font_color", theme.text_secondary())
	_H.apply_button_style(_calendar_btn, theme, "secondary", false, "small", OpenUITheme.RADIUS_M)
	_H.apply_button_style(_today_btn, theme, "secondary", false, "extra-small", OpenUITheme.RADIUS_PILL)
	_H.apply_button_style(_week_btn, theme, "secondary", false, "extra-small", OpenUITheme.RADIUS_PILL)
	_H.apply_button_style(_clear_btn, theme, "tertiary", false, "extra-small", OpenUITheme.RADIUS_PILL)

	_refresh_popup_chrome_styles()
	if _calendar_popup != null and _calendar_popup.visible:
		_rebuild_calendar_grid()
		_fit_calendar_popup_size()


func _get_current_value() -> Variant:
	if _mode == "range":
		var s := _start_edit.text.strip_edges()
		var e := _end_edit.text.strip_edges()
		if s.is_empty() and e.is_empty():
			return ""
		return "%s..%s" % [s, e]
	return _start_edit.text.strip_edges()


func apply_openui_props(props: Dictionary, ctx: Variant) -> void:
	_syncing = true
	var prev_ctx: Variant = _last_ctx
	var prev_scope: Variant = _H.get_form_scope(prev_ctx)
	var next_scope: Variant = _H.get_form_scope(ctx)
	_last_ctx = ctx

	var next_name := _H.prop_str(props, "name", "")
	if not _registered_name.is_empty() and (_registered_name != next_name or prev_scope != next_scope):
		_H.unregister_field_owned(prev_ctx if prev_ctx != null else ctx, _registered_name, get_instance_id())
		_registered_name = ""
	_field_name = next_name

	_mode = _H.prop_str(props, "mode", "single").strip_edges().to_lower()
	if _mode != "range":
		_mode = "single"

	var is_range := (_mode == "range")
	_range_sep.visible = is_range
	_end_edit.visible = is_range
	_start_edit.placeholder_text = "Start (YYYY-MM-DD)" if is_range else "YYYY-MM-DD"
	_end_edit.placeholder_text = "End (YYYY-MM-DD)"

	var streaming := _H.is_streaming(ctx)
	_start_edit.editable = not streaming
	_end_edit.editable = not streaming
	_calendar_btn.disabled = streaming
	_today_btn.disabled = streaming
	_week_btn.disabled = streaming
	_clear_btn.disabled = streaming
	if streaming and _calendar_popup != null and _calendar_popup.visible:
		close_calendar()

	_set_value = Callable()
	var resolved: Variant = ""
	if ctx is Object and ctx.has_method("resolve_state_field"):
		var field: Dictionary = ctx.resolve_state_field(_field_name, props.get("value", null), "date_picker", "")
		var sv: Variant = field.get("set_value", Callable())
		if sv is Callable:
			_set_value = sv
		var fv: Variant = field.get("value", "")
		if fv != null:
			resolved = fv
	elif props.get("value", null) != null and not (props["value"] is OpenUITypes.ReactiveAssign):
		resolved = props["value"]

	var next_start := ""
	var next_end := ""
	if is_range:
		if typeof(resolved) == TYPE_DICTIONARY:
			var rd: Dictionary = resolved
			next_start = _H.prop_str(rd, "start", _H.prop_str(rd, "from", ""))
			next_end = _H.prop_str(rd, "end", _H.prop_str(rd, "to", ""))
		else:
			var s := _H.format_scalar(resolved)
			if s.contains(".."):
				var parts := s.split("..", true, 1)
				next_start = parts[0].strip_edges()
				next_end = parts[1].strip_edges()
			else:
				next_start = s
	else:
		next_start = _H.format_scalar(resolved)

	if _start_edit.text != next_start:
		_start_edit.text = next_start
	if is_range and _end_edit.text != next_end:
		_end_edit.text = next_end

	_connect_scope(_H.get_form_scope(ctx))

	var rules := _H.parse_rules_any(props.get("rules", null))
	# Enforce ISO date format on single mode automatically when non-empty
	if not is_range:
		var has_pat := false
		for r in rules:
			if typeof(r) == TYPE_DICTIONARY and str((r as Dictionary).get("type", "")) == "pattern":
				has_pat = true
				break
		if not has_pat:
			rules.append({ "type": "pattern", "arg": _ISO_DATE_PATTERN })

	if not _field_name.is_empty() and not rules.is_empty():
		_H.register_field_owned(ctx, _field_name, rules, _get_current_value, get_instance_id())
		_registered_name = _field_name
	elif not _registered_name.is_empty():
		_H.unregister_field_owned(ctx, _registered_name, get_instance_id())
		_registered_name = ""

	_refresh_styles()
	_syncing = false


func _commit_value() -> void:
	if _set_value.is_valid():
		if _mode == "range":
			var s := _start_edit.text.strip_edges()
			var e := _end_edit.text.strip_edges()
			_set_value.call("" if (s.is_empty() and e.is_empty()) else ("%s..%s" % [s, e]))
		else:
			_set_value.call(_start_edit.text.strip_edges())


func _on_calendar_button_pressed() -> void:
	if _calendar_popup != null and _calendar_popup.visible:
		close_calendar()
	else:
		open_calendar()


func _on_prev_month() -> void:
	navigate_month(-1)


func _on_next_month() -> void:
	navigate_month(1)


func _on_calendar_day_clicked(iso: String, year: int, month: int) -> void:
	_view_year = year
	_view_month = month

	if _mode == "range":
		if _range_pick_phase == 0:
			_start_edit.text = iso
			_end_edit.text = ""
			_range_pick_phase = 1
			_commit_value()
			if not _field_name.is_empty() and _last_ctx is Object and _last_ctx.has_method("clear_field_error"):
				_last_ctx.clear_field_error(_field_name)
			_rebuild_calendar_grid()
			_fit_calendar_popup_size()
			return
		else:
			var cur_start := _start_edit.text.strip_edges()
			var ps := _parse_iso(cur_start)
			var pc := _parse_iso(iso)
			if bool(ps.get("valid", false)) and bool(pc.get("valid", false)) and int(pc["key"]) < int(ps["key"]):
				_start_edit.text = iso
				_end_edit.text = cur_start
			else:
				_end_edit.text = iso
			_range_pick_phase = 0
			_commit_value()
			if not _field_name.is_empty() and _last_ctx is Object and _last_ctx.has_method("validate_field"):
				_last_ctx.validate_field(_field_name)
			_rebuild_calendar_grid()
			close_calendar()
			return
	else:
		_start_edit.text = iso
		_commit_value()
		if not _field_name.is_empty() and _last_ctx is Object and _last_ctx.has_method("validate_field"):
			_last_ctx.validate_field(_field_name)
		close_calendar()


func _on_popup_today_pressed() -> void:
	var td := _today_date_dict()
	_view_year = int(td["year"])
	_view_month = int(td["month"])
	_on_pick_today()
	if _mode == "range":
		_range_pick_phase = 0
		_rebuild_calendar_grid()
		_fit_calendar_popup_size()
	else:
		close_calendar()


func _on_popup_clear_pressed() -> void:
	_on_clear()
	_range_pick_phase = 0
	close_calendar()


func _on_input_changed(_t: String) -> void:
	if _syncing:
		return
	_commit_value()
	if not _field_name.is_empty() and _last_ctx is Object and _last_ctx.has_method("clear_field_error"):
		_last_ctx.clear_field_error(_field_name)
	if _calendar_popup != null and _calendar_popup.visible:
		_rebuild_calendar_grid()


func _on_pick_today() -> void:
	var today := _iso_date_offset(0)
	_start_edit.text = today
	if _mode == "range" and _end_edit.text.strip_edges().is_empty():
		_end_edit.text = today
	_commit_value()
	if not _field_name.is_empty() and _last_ctx is Object and _last_ctx.has_method("validate_field"):
		_last_ctx.validate_field(_field_name)


func _on_pick_plus_7d() -> void:
	var today := _iso_date_offset(0)
	var week := _iso_date_offset(7)
	if _mode == "range":
		_start_edit.text = today
		_end_edit.text = week
	else:
		_start_edit.text = week
	_commit_value()
	if not _field_name.is_empty() and _last_ctx is Object and _last_ctx.has_method("validate_field"):
		_last_ctx.validate_field(_field_name)


func _on_clear() -> void:
	_start_edit.text = ""
	_end_edit.text = ""
	_commit_value()
	if not _field_name.is_empty() and _last_ctx is Object and _last_ctx.has_method("validate_field"):
		_last_ctx.validate_field(_field_name)


func _on_focus_entered() -> void:
	if not _field_name.is_empty() and _last_ctx is Object and _last_ctx.has_method("clear_field_error"):
		_last_ctx.clear_field_error(_field_name)


func _on_focus_exited() -> void:
	if not _field_name.is_empty() and _last_ctx is Object and _last_ctx.has_method("validate_field"):
		_last_ctx.validate_field(_field_name)
