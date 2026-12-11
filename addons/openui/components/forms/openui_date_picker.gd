class_name OpenUIDatePickerComponent
extends VBoxContainer
## ISO DatePicker (YYYY-MM-DD) supporting "single" and "range" modes with Today/+7d/Clear
## quick-pick pills, focus/edit preservation, and ISO format validation.

const _H = preload("res://addons/openui/components/content/openui_ui_helpers.gd")

const _ISO_DATE_PATTERN := "^\\d{4}-(0[1-9]|1[0-2])-(0[1-9]|[12]\\d|3[01])$"

var _inputs_row: HBoxContainer = null
var _start_edit: LineEdit = null
var _range_sep: Label = null
var _end_edit: LineEdit = null
var _pills_row: HFlowContainer = null
var _today_btn: Button = null
var _week_btn: Button = null
var _clear_btn: Button = null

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
	_refresh_styles()


func _refresh_styles() -> void:
	var theme := _H.get_theme(_last_ctx)
	var err := ""
	if not _field_name.is_empty():
		if _bound_scope != null and is_instance_valid(_bound_scope) and _bound_scope.has_method("get_error"):
			err = str(_bound_scope.get_error(_field_name))
		elif _last_ctx != null and _last_ctx.has_method("get_field_error"):
			err = str(_last_ctx.get_field_error(_field_name))
	var has_err := not err.is_empty()
	_H.apply_input_style(_start_edit, theme, has_err, OpenUITheme.RADIUS_M)
	_H.apply_input_style(_end_edit, theme, has_err, OpenUITheme.RADIUS_M)
	_range_sep.add_theme_color_override("font_color", theme.text_secondary())
	_H.apply_button_style(_today_btn, theme, "secondary", false, "extra-small", OpenUITheme.RADIUS_FULL)
	_H.apply_button_style(_week_btn, theme, "secondary", false, "extra-small", OpenUITheme.RADIUS_FULL)
	_H.apply_button_style(_clear_btn, theme, "tertiary", false, "extra-small", OpenUITheme.RADIUS_FULL)


static func _iso_date_offset(days_offset: int) -> String:
	var unix_now := int(Time.get_unix_time_from_system()) + days_offset * 86400
	var d: Dictionary = Time.get_date_dict_from_unix_time(unix_now)
	return "%04d-%02d-%02d" % [int(d.get("year", 2026)), int(d.get("month", 1)), int(d.get("day", 1))]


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
	_today_btn.disabled = streaming
	_week_btn.disabled = streaming
	_clear_btn.disabled = streaming

	_set_value = Callable()
	var resolved: Variant = ""
	if ctx != null and ctx.has_method("resolve_state_field"):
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


func _on_input_changed(_t: String) -> void:
	if _syncing:
		return
	_commit_value()
	if not _field_name.is_empty() and _last_ctx != null and _last_ctx.has_method("clear_field_error"):
		_last_ctx.clear_field_error(_field_name)


func _on_pick_today() -> void:
	var today := _iso_date_offset(0)
	_start_edit.text = today
	if _mode == "range" and _end_edit.text.strip_edges().is_empty():
		_end_edit.text = today
	_commit_value()
	if not _field_name.is_empty() and _last_ctx != null and _last_ctx.has_method("validate_field"):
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
	if not _field_name.is_empty() and _last_ctx != null and _last_ctx.has_method("validate_field"):
		_last_ctx.validate_field(_field_name)


func _on_clear() -> void:
	_start_edit.text = ""
	_end_edit.text = ""
	_commit_value()
	if not _field_name.is_empty() and _last_ctx != null and _last_ctx.has_method("validate_field"):
		_last_ctx.validate_field(_field_name)


func _on_focus_entered() -> void:
	if not _field_name.is_empty() and _last_ctx != null and _last_ctx.has_method("clear_field_error"):
		_last_ctx.clear_field_error(_field_name)


func _on_focus_exited() -> void:
	if not _field_name.is_empty() and _last_ctx != null and _last_ctx.has_method("validate_field"):
		_last_ctx.validate_field(_field_name)
