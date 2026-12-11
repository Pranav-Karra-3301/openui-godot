class_name OpenUITagComponent
extends PanelContainer
## Rounded pill Tag/Badge with semantic tint, crisp ink, optional icon glyph, and size presets.

const _H = preload("res://addons/openui/components/content/openui_ui_helpers.gd")

var _icon_lbl: Label = null
var _text_lbl: Label = null


func _init() -> void:
	size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	size_flags_vertical = Control.SIZE_SHRINK_CENTER

	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", OpenUITheme.SPACE_2XS)
	add_child(hb)

	_icon_lbl = Label.new()
	_icon_lbl.visible = false
	_icon_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hb.add_child(_icon_lbl)

	_text_lbl = Label.new()
	_text_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hb.add_child(_text_lbl)


func apply_openui_props(props: Dictionary, ctx: Variant) -> void:
	var theme := _H.get_theme(ctx)
	var text_val := _H.prop_str(props, "text", "")
	var raw_icon: Variant = props.get("icon", null)
	var size_key := _H.prop_str(props, "size", "md").strip_edges().to_lower()
	var variant := _H.prop_str(props, "variant", "").strip_edges().to_lower()

	# Shorthand compatibility: Tag("UV Index: 5", "warning") where arg 2 is a variant string
	var glyph := ""
	if variant.is_empty() and typeof(raw_icon) == TYPE_STRING and _H.is_semantic_variant(raw_icon as String):
		variant = (raw_icon as String).strip_edges().to_lower()
	else:
		glyph = _H.icon_glyph(raw_icon)

	if variant.is_empty():
		variant = "neutral"

	var sb := theme.make_tag(variant, OpenUITheme.RADIUS_PILL)
	var font_sz := OpenUITheme.FONT_XS
	match size_key:
		"sm", "small":
			font_sz = OpenUITheme.FONT_2XS + 1
			OpenUITheme.apply_crisp_corners(sb, 9, 12)
			sb.content_margin_left = OpenUITheme.SPACE_S
			sb.content_margin_right = OpenUITheme.SPACE_S
			sb.content_margin_top = OpenUITheme.SPACE_3XS
			sb.content_margin_bottom = OpenUITheme.SPACE_3XS
		"lg", "large":
			font_sz = OpenUITheme.FONT_SM
			sb.content_margin_left = OpenUITheme.SPACE_M
			sb.content_margin_right = OpenUITheme.SPACE_M
			sb.content_margin_top = OpenUITheme.SPACE_XS
			sb.content_margin_bottom = OpenUITheme.SPACE_XS
		_:
			font_sz = OpenUITheme.FONT_XS
			sb.content_margin_left = OpenUITheme.SPACE_SM
			sb.content_margin_right = OpenUITheme.SPACE_SM
			sb.content_margin_top = OpenUITheme.SPACE_2XS
			sb.content_margin_bottom = OpenUITheme.SPACE_2XS

	add_theme_stylebox_override("panel", sb)

	var fg := theme.semantic_text(variant)
	_icon_lbl.text = glyph
	_icon_lbl.visible = not glyph.is_empty()
	_icon_lbl.add_theme_color_override("font_color", fg)
	_icon_lbl.add_theme_font_size_override("font_size", font_sz)

	_text_lbl.text = text_val
	_text_lbl.add_theme_color_override("font_color", fg)
	_text_lbl.add_theme_font_override("font", _H.bold_font())
	_text_lbl.add_theme_font_size_override("font_size", font_sz)
