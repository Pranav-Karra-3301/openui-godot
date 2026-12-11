class_name OpenUICardHeaderComponent
extends VBoxContainer
## Card header with bold title (FONT_XL) and muted secondary subtitle (FONT_SM).

const _H = preload("res://addons/openui/components/content/openui_ui_helpers.gd")

var _title_lbl: Label = null
var _subtitle_lbl: Label = null


func _init() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", OpenUITheme.SPACE_2XS)

	_title_lbl = Label.new()
	_title_lbl.name = "Title"
	_title_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(_title_lbl)

	_subtitle_lbl = Label.new()
	_subtitle_lbl.name = "Subtitle"
	_subtitle_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_subtitle_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(_subtitle_lbl)


func apply_openui_props(props: Dictionary, ctx: Variant) -> void:
	var theme := _H.get_theme(ctx)
	var title := _H.prop_str(props, "title", "")
	var subtitle := _H.prop_str(props, "subtitle", "")

	_title_lbl.text = title
	_title_lbl.visible = not title.is_empty()
	_title_lbl.add_theme_color_override("font_color", theme.text_primary())
	_title_lbl.add_theme_font_override("font", _H.bold_font())
	_title_lbl.add_theme_font_size_override("font_size", OpenUITheme.FONT_XL)

	_subtitle_lbl.text = subtitle
	_subtitle_lbl.visible = not subtitle.is_empty()
	_subtitle_lbl.add_theme_color_override("font_color", theme.text_secondary())
	_subtitle_lbl.add_theme_font_size_override("font_size", OpenUITheme.FONT_SM)
