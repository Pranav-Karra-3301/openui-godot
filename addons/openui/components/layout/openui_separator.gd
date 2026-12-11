class_name OpenUISeparatorComponent
extends MarginContainer
## Hairline horizontal or vertical divider styled from OpenUITheme tokens.

const _H = preload("res://addons/openui/components/content/openui_ui_helpers.gd")

var _orientation: String = ""
var _sep: Separator = null


func _init() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("margin_left", 0)
	add_theme_constant_override("margin_right", 0)
	add_theme_constant_override("margin_top", OpenUITheme.SPACE_2XS)
	add_theme_constant_override("margin_bottom", OpenUITheme.SPACE_2XS)
	_ensure_sep("horizontal")


func _ensure_sep(orient: String) -> void:
	if _sep != null and _orientation == orient:
		return
	if _sep != null:
		remove_child(_sep)
		_sep.queue_free()
	_orientation = orient
	if orient == "vertical":
		_sep = VSeparator.new()
		_sep.custom_minimum_size = Vector2(1, 20)
		size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		size_flags_vertical = Control.SIZE_EXPAND_FILL
		add_theme_constant_override("margin_left", OpenUITheme.SPACE_2XS)
		add_theme_constant_override("margin_right", OpenUITheme.SPACE_2XS)
		add_theme_constant_override("margin_top", 0)
		add_theme_constant_override("margin_bottom", 0)
	else:
		_sep = HSeparator.new()
		_sep.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		size_flags_vertical = Control.SIZE_SHRINK_CENTER
		add_theme_constant_override("margin_left", 0)
		add_theme_constant_override("margin_right", 0)
		add_theme_constant_override("margin_top", OpenUITheme.SPACE_2XS)
		add_theme_constant_override("margin_bottom", OpenUITheme.SPACE_2XS)
	add_child(_sep)


func apply_openui_props(props: Dictionary, ctx: Variant) -> void:
	var theme := _H.get_theme(ctx)
	var orient := _H.prop_str(props, "orientation", "horizontal").strip_edges().to_lower()
	if orient != "vertical":
		orient = "horizontal"
	_ensure_sep(orient)
	_sep.add_theme_stylebox_override("separator", theme.make_separator(orient == "vertical"))
