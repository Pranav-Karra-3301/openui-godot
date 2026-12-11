class_name OpenUILabelComponent
extends Label
## Crisp medium-weight form Label.

const _H = preload("res://addons/openui/components/content/openui_ui_helpers.gd")


func _init() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	autowrap_mode = TextServer.AUTOWRAP_WORD_SMART


func apply_openui_props(props: Dictionary, ctx: Variant) -> void:
	var theme := _H.get_theme(ctx)
	text = _H.prop_str(props, "text", "")
	add_theme_color_override("font_color", theme.text_primary())
	add_theme_font_override("font", _H.bold_font())
	add_theme_font_size_override("font_size", OpenUITheme.FONT_SM)
