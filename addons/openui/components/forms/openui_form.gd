class_name OpenUIFormComponent
extends VBoxContainer
## Form container that owns a persistent OpenUIFormScope anchored to its shadow node
## and passes the scope & form name down to all fields and buttons.

const _H = preload("res://addons/openui/components/content/openui_ui_helpers.gd")

var _fields_box: VBoxContainer = null
var _buttons_host: VBoxContainer = null


func _init() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", OpenUITheme.SPACE_ML)

	_fields_box = VBoxContainer.new()
	_fields_box.name = "FormFields"
	_fields_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_fields_box.add_theme_constant_override("separation", OpenUITheme.SPACE_M)
	add_child(_fields_box)

	_buttons_host = VBoxContainer.new()
	_buttons_host.name = "FormButtons"
	_buttons_host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_buttons_host.add_theme_constant_override("separation", OpenUITheme.SPACE_S)
	add_child(_buttons_host)


func apply_openui_props(props: Dictionary, ctx: Variant) -> void:
	var f_name := _H.prop_str(props, "name", "form")
	if f_name.is_empty():
		f_name = "form"
	set_meta("openui_form_name", f_name)

	var scope: Variant = null
	if ctx != null and ctx.has_method("get_or_create_form_scope"):
		scope = ctx.get_or_create_form_scope(f_name)

	var fields_arr := _H.as_array(props.get("fields", []))
	_fields_box.visible = not fields_arr.is_empty()
	if ctx != null and ctx.has_method("sync_children"):
		ctx.sync_children(_fields_box, "fields", fields_arr, scope, f_name)

	var buttons_val: Variant = props.get("buttons", null)
	if buttons_val is Array:
		if ctx != null and ctx.has_method("sync_children"):
			ctx.sync_children(_buttons_host, "buttons_arr", buttons_val as Array, scope, f_name)
	elif ctx != null and ctx.has_method("render_slot"):
		ctx.render_slot(_buttons_host, "buttons", buttons_val, scope, f_name)
