class_name OpenUIFormControlComponent
extends VBoxContainer
## Field wrapper displaying a label (with red required asterisk), mounted input slot,
## and live validation error text (from OpenUIFormScope.errors_changed) or muted hint.

const _H = preload("res://addons/openui/components/content/openui_ui_helpers.gd")

var _label_row: HBoxContainer = null
var _label: Label = null
var _req_star: Label = null
var _input_host: VBoxContainer = null
var _helper_lbl: Label = null

var _bound_scope: Variant = null
var _field_name: String = ""
var _hint_text: String = ""
var _last_ctx: Variant = null


func _init() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	set_meta("openui_flex_grow", true)
	add_theme_constant_override("separation", OpenUITheme.SPACE_XS)

	_label_row = HBoxContainer.new()
	_label_row.add_theme_constant_override("separation", OpenUITheme.SPACE_3XS)
	add_child(_label_row)

	_label = Label.new()
	_label.name = "FieldLabel"
	_label_row.add_child(_label)

	_req_star = Label.new()
	_req_star.text = "*"
	_req_star.visible = false
	_label_row.add_child(_req_star)

	_input_host = VBoxContainer.new()
	_input_host.name = "InputHost"
	_input_host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(_input_host)

	_helper_lbl = Label.new()
	_helper_lbl.name = "FieldHelper"
	_helper_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_helper_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_helper_lbl.visible = false
	add_child(_helper_lbl)


func _exit_tree() -> void:
	_disconnect_scope()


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
	_refresh_error_display()


func _refresh_error_display() -> void:
	var theme := _H.get_theme(_last_ctx)
	var err_msg := ""
	if not _field_name.is_empty():
		if _bound_scope != null and is_instance_valid(_bound_scope) and _bound_scope.has_method("get_error"):
			err_msg = str(_bound_scope.get_error(_field_name))
		elif _last_ctx != null and _last_ctx.has_method("get_field_error"):
			err_msg = str(_last_ctx.get_field_error(_field_name))

	if not err_msg.is_empty():
		_helper_lbl.text = err_msg
		_helper_lbl.visible = true
		_helper_lbl.add_theme_color_override("font_color", theme.semantic_text("danger"))
		_helper_lbl.add_theme_font_size_override("font_size", OpenUITheme.FONT_XS)
	elif not _hint_text.is_empty():
		_helper_lbl.text = _hint_text
		_helper_lbl.visible = true
		_helper_lbl.add_theme_color_override("font_color", theme.text_tertiary())
		_helper_lbl.add_theme_font_size_override("font_size", OpenUITheme.FONT_XS)
	else:
		_helper_lbl.text = ""
		_helper_lbl.visible = false


func apply_openui_props(props: Dictionary, ctx: Variant) -> void:
	_last_ctx = ctx
	var theme := _H.get_theme(ctx)
	var label_text := _H.prop_str(props, "label", "")
	_hint_text = _H.prop_str(props, "hint", "")
	var input_el: Variant = props.get("input", null)
	var input_props := _H.extract_props(input_el)
	_field_name = _H.prop_str(input_props, "name", "")

	_label.text = label_text
	_label.add_theme_color_override("font_color", theme.text_primary())
	_label.add_theme_font_override("font", _H.bold_font())
	_label.add_theme_font_size_override("font_size", OpenUITheme.FONT_SM)
	_label_row.visible = not label_text.is_empty()

	_req_star.visible = _H.is_field_required(input_el)
	_req_star.add_theme_color_override("font_color", theme.destructive())
	_req_star.add_theme_font_override("font", _H.bold_font())
	_req_star.add_theme_font_size_override("font_size", OpenUITheme.FONT_SM)

	var scope: Variant = _H.get_form_scope(ctx)
	_connect_scope(scope)

	if ctx != null and ctx.has_method("render_slot"):
		ctx.render_slot(_input_host, "input", input_el, scope, _H.get_form_name(ctx))

	_refresh_error_display()
