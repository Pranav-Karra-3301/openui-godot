class_name OpenUIInlineHeaderComponent
extends VBoxContainer
## Compact subsection heading (FONT_LG semibold) + muted description.

const _H = preload("res://addons/openui/components/content/openui_ui_helpers.gd")

var _heading_lbl: Label = null
var _desc_lbl: Label = null


func _init() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", OpenUITheme.SPACE_3XS)

	_heading_lbl = Label.new()
	_heading_lbl.name = "Heading"
	_heading_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_heading_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(_heading_lbl)

	_desc_lbl = Label.new()
	_desc_lbl.name = "Description"
	_desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_desc_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(_desc_lbl)


func apply_openui_props(props: Dictionary, ctx: Variant) -> void:
	var theme := _H.get_theme(ctx)
	var heading := _H.prop_str(props, "heading", "")
	var desc := _H.prop_str(props, "description", "")

	_heading_lbl.text = heading
	_heading_lbl.visible = not heading.is_empty()
	_heading_lbl.add_theme_color_override("font_color", theme.text_primary())
	_heading_lbl.add_theme_font_override("font", _H.bold_font())
	_heading_lbl.add_theme_font_size_override("font_size", OpenUITheme.FONT_LG)

	_desc_lbl.text = desc
	_desc_lbl.visible = not desc.is_empty()
	_desc_lbl.add_theme_color_override("font_color", theme.text_secondary())
	_desc_lbl.add_theme_font_size_override("font_size", OpenUITheme.FONT_SM)
