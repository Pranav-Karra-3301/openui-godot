class_name OpenUIIconComponent
extends Label
## Compact Icon glyph renderer mapping lucide/icon names to clean Unicode symbols.

const _H = preload("res://addons/openui/components/content/openui_ui_helpers.gd")


func _init() -> void:
	horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	size_flags_vertical = Control.SIZE_SHRINK_CENTER


func apply_openui_props(props: Dictionary, ctx: Variant) -> void:
	var theme := _H.get_theme(ctx)
	var icon_name := _H.prop_str(props, "name", "")
	var size_px := _H.prop_int(props, "size", OpenUITheme.FONT_MD)
	size_px = clampi(size_px, 10, 48)

	text = _H.icon_glyph(icon_name)
	tooltip_text = icon_name
	add_theme_color_override("font_color", theme.text_primary())
	add_theme_font_size_override("font_size", size_px)
