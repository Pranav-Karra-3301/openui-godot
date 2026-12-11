class_name OpenUITextCalloutComponent
extends PanelContainer
## Compact left-accented text callout ("neutral"|"info"|"warning"|"success"|"danger").

const _H = preload("res://addons/openui/components/content/openui_ui_helpers.gd")
const _MD = preload("res://addons/openui/components/content/markdown_to_bbcode.gd")

var _accent_bar: Panel = null
var _title_lbl: Label = null
var _desc_rt: RichTextLabel = null
var _last_ctx: Variant = null


func _init() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var row := HBoxContainer.new()
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", OpenUITheme.SPACE_M)
	add_child(row)

	_accent_bar = Panel.new()
	_accent_bar.name = "AccentBar"
	_accent_bar.custom_minimum_size = Vector2(3, 0)
	_accent_bar.size_flags_vertical = Control.SIZE_FILL
	_accent_bar.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	row.add_child(_accent_bar)

	var vb := VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_theme_constant_override("separation", OpenUITheme.SPACE_3XS)
	row.add_child(vb)

	_title_lbl = Label.new()
	_title_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_child(_title_lbl)

	_desc_rt = RichTextLabel.new()
	_desc_rt.bbcode_enabled = true
	_desc_rt.fit_content = true
	_desc_rt.scroll_active = false
	_desc_rt.selection_enabled = true
	_desc_rt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_desc_rt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_desc_rt.meta_clicked.connect(func(meta: Variant) -> void:
		_MD.open_meta_url(meta, _last_ctx)
	)
	vb.add_child(_desc_rt)


func apply_openui_props(props: Dictionary, ctx: Variant) -> void:
	_last_ctx = ctx
	var theme := _H.get_theme(ctx)
	var variant := _H.prop_str(props, "variant", "neutral").strip_edges().to_lower()
	if variant.is_empty():
		variant = "neutral"

	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.0, 0.0, 0.0, 0.0)
	sb.set_border_width_all(0)
	sb.content_margin_left = 0
	sb.content_margin_right = OpenUITheme.SPACE_XS
	sb.content_margin_top = OpenUITheme.SPACE_2XS
	sb.content_margin_bottom = OpenUITheme.SPACE_2XS
	add_theme_stylebox_override("panel", sb)

	var accent_color := theme.semantic_text(variant) if variant != "neutral" else theme.border_emphasis()
	var bar_sb := StyleBoxFlat.new()
	OpenUITheme.apply_crisp_corners(bar_sb, 2, 2)
	bar_sb.set_border_width_all(0)
	bar_sb.bg_color = accent_color
	_accent_bar.add_theme_stylebox_override("panel", bar_sb)

	var title := _H.prop_str(props, "title", "")
	_title_lbl.text = title
	_title_lbl.visible = not title.is_empty()
	_title_lbl.add_theme_color_override("font_color", theme.semantic_text(variant) if variant != "neutral" else theme.text_primary())
	_title_lbl.add_theme_font_override("font", _H.bold_font())
	_title_lbl.add_theme_font_size_override("font_size", OpenUITheme.FONT_SM)

	var desc := _H.prop_str(props, "description", "")
	_desc_rt.visible = not desc.is_empty()
	_desc_rt.add_theme_color_override("default_color", theme.text_secondary())
	_desc_rt.add_theme_font_size_override("normal_font_size", OpenUITheme.FONT_SM)
	_desc_rt.add_theme_font_size_override("bold_font_size", OpenUITheme.FONT_SM)
	_desc_rt.add_theme_font_size_override("italics_font_size", OpenUITheme.FONT_SM)
	_desc_rt.add_theme_font_size_override("mono_font_size", OpenUITheme.FONT_XS)
	_desc_rt.add_theme_font_override("bold_font", _H.bold_font())
	_desc_rt.add_theme_font_override("mono_font", _H.mono_font())
	var bb := _MD.convert_inline(desc, theme)
	if _desc_rt.text != bb:
		_desc_rt.text = bb
