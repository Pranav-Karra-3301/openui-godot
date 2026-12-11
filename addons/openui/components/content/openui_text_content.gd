class_name OpenUITextContentComponent
extends RichTextLabel
## Wrapping RichTextLabel supporting inline/block markdown -> BBCode and
## OpenUI text size presets ("small"|"default"|"large"|"small-heavy"|"large-heavy").

const _H = preload("res://addons/openui/components/content/openui_ui_helpers.gd")
const _MD = preload("res://addons/openui/components/content/markdown_to_bbcode.gd")

var _last_ctx: Variant = null


func _init() -> void:
	bbcode_enabled = true
	fit_content = true
	scroll_active = false
	selection_enabled = true
	autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	meta_clicked.connect(_on_meta_clicked)


func _on_meta_clicked(meta: Variant) -> void:
	_MD.open_meta_url(meta, _last_ctx)


func apply_openui_props(props: Dictionary, ctx: Variant) -> void:
	_last_ctx = ctx
	var theme := _H.get_theme(ctx)
	var raw_text := _H.prop_str(props, "text", "")
	var size_key := _H.prop_str(props, "size", "default").strip_edges().to_lower()

	var font_sz := OpenUITheme.FONT_SM
	var color := theme.text_primary()
	var is_heavy := false

	match size_key:
		"small":
			font_sz = OpenUITheme.FONT_XS
			color = theme.text_secondary()
		"small-heavy":
			font_sz = OpenUITheme.FONT_XS
			color = theme.text_primary()
			is_heavy = true
		"large":
			font_sz = OpenUITheme.FONT_XL
			color = theme.text_primary()
		"large-heavy":
			font_sz = OpenUITheme.FONT_2XL
			color = theme.text_primary()
			is_heavy = true
		_:
			font_sz = OpenUITheme.FONT_SM
			color = theme.text_primary()

	add_theme_color_override("default_color", color)
	add_theme_font_size_override("normal_font_size", font_sz)
	add_theme_font_size_override("bold_font_size", font_sz)
	add_theme_font_size_override("italics_font_size", font_sz)
	add_theme_font_size_override("mono_font_size", maxi(OpenUITheme.FONT_XS, font_sz - 2))
	add_theme_font_override("bold_font", _H.bold_font())
	add_theme_font_override("mono_font", _H.mono_font())
	if is_heavy:
		add_theme_font_override("normal_font", _H.bold_font())
	else:
		remove_theme_font_override("normal_font")

	var converted := _MD.convert(raw_text, theme)
	if text != converted:
		text = converted
