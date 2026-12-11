class_name OpenUITextAreaComponent
extends TextEdit
## Multi-line TextEdit input with in-place streaming patching, reactive $binding sync,
## row-based minimum height, and OpenUIFormScope validation.

const _H = preload("res://addons/openui/components/content/openui_ui_helpers.gd")

var _syncing: bool = false
var _field_name: String = ""
var _registered_name: String = ""
var _set_value: Callable = Callable()
var _last_ctx: Variant = null
var _bound_scope: Variant = null


func _init() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	set_meta("openui_flex_grow", true)
	wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	custom_minimum_size = Vector2(0, 92)
	text_changed.connect(_on_text_changed)
	focus_entered.connect(_on_focus_entered)
	focus_exited.connect(_on_focus_exited)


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
	_refresh_border()


func _refresh_border() -> void:
	var theme := _H.get_theme(_last_ctx)
	var err := ""
	if not _field_name.is_empty():
		if _bound_scope != null and is_instance_valid(_bound_scope) and _bound_scope.has_method("get_error"):
			err = str(_bound_scope.get_error(_field_name))
		elif _last_ctx != null and _last_ctx.has_method("get_field_error"):
			err = str(_last_ctx.get_field_error(_field_name))
	_H.apply_input_style(self, theme, not err.is_empty(), OpenUITheme.RADIUS_M)
	add_theme_color_override("background_color", theme.surface_sunk() if theme.is_dark() else theme.surface())


func _get_current_value() -> Variant:
	return text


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

	var ph := _H.prop_str(props, "placeholder", "")
	if placeholder_text != ph:
		placeholder_text = ph

	var rows := clampi(_H.prop_int(props, "rows", 3), 2, 16)
	custom_minimum_size = Vector2(0, rows * 24 + 20)
	editable = true

	var next_text := ""
	_set_value = Callable()
	if ctx != null and ctx.has_method("resolve_state_field"):
		var field: Dictionary = ctx.resolve_state_field(_field_name, props.get("value", null), "textarea", "")
		var sv: Variant = field.get("set_value", Callable())
		if sv is Callable:
			_set_value = sv
		next_text = _H.format_scalar(field.get("value", ""))
	elif props.get("value", null) != null and not (props["value"] is OpenUITypes.ReactiveAssign):
		next_text = _H.format_scalar(props["value"])

	if text != next_text:
		text = next_text

	_connect_scope(_H.get_form_scope(ctx))

	var rules := _H.parse_rules_any(props.get("rules", null))
	if not _field_name.is_empty() and not rules.is_empty():
		_H.register_field_owned(ctx, _field_name, rules, _get_current_value, get_instance_id())
		_registered_name = _field_name
	elif not _registered_name.is_empty():
		_H.unregister_field_owned(ctx, _registered_name, get_instance_id())
		_registered_name = ""

	_refresh_border()
	_syncing = false


func _on_text_changed() -> void:
	if _syncing:
		return
	if _set_value.is_valid():
		_set_value.call(text)
	if not _field_name.is_empty() and _last_ctx != null and _last_ctx.has_method("clear_field_error"):
		_last_ctx.clear_field_error(_field_name)


func _on_focus_entered() -> void:
	if not _field_name.is_empty() and _last_ctx != null and _last_ctx.has_method("clear_field_error"):
		_last_ctx.clear_field_error(_field_name)


func _on_focus_exited() -> void:
	if not _field_name.is_empty() and _last_ctx != null and _last_ctx.has_method("validate_field"):
		_last_ctx.validate_field(_field_name)
