class_name OpenUIMarkdownRendererComponent
extends PanelContainer
## Full Markdown-to-BBCode renderer inside an optional framed surface ("clear"|"card"|"sunk").

const _H = preload("res://addons/openui/components/content/openui_ui_helpers.gd")
const _MD = preload("res://addons/openui/components/content/markdown_to_bbcode.gd")

var _rt: RichTextLabel = null
var _last_ctx: Variant = null


func _init() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL

	_rt = RichTextLabel.new()
	_rt.name = "MarkdownBody"
	_rt.bbcode_enabled = true
	_rt.fit_content = true
	_rt.scroll_active = false
	_rt.selection_enabled = true
	_rt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_rt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rt.meta_clicked.connect(func(meta: Variant) -> void:
		_MD.open_meta_url(meta, _last_ctx)
	)
	add_child(_rt)


func apply_openui_props(props: Dictionary, ctx: Variant) -> void:
	_last_ctx = ctx
	var theme := _H.get_theme(ctx)
	var variant := _H.prop_str(props, "variant", "clear").strip_edges().to_lower()
	if variant.is_empty():
		variant = "clear"

	var sb := theme.make_panel(variant, OpenUITheme.RADIUS_XL, 1)
	if variant == "clear":
		sb.content_margin_left = 0
		sb.content_margin_right = 0
		sb.content_margin_top = 0
		sb.content_margin_bottom = 0
	add_theme_stylebox_override("panel", sb)

	_rt.add_theme_color_override("default_color", theme.text_primary())
	_rt.add_theme_font_size_override("normal_font_size", OpenUITheme.FONT_SM)
	_rt.add_theme_font_size_override("bold_font_size", OpenUITheme.FONT_SM)
	_rt.add_theme_font_size_override("italics_font_size", OpenUITheme.FONT_SM)
	_rt.add_theme_font_size_override("mono_font_size", OpenUITheme.FONT_XS)
	_rt.add_theme_font_override("bold_font", _H.bold_font())
	_rt.add_theme_font_override("mono_font", _H.mono_font())

	var md := _H.prop_str(props, "textMarkdown", "")
	var bb := _MD.convert(md, theme)
	if _rt.text != bb:
		_rt.text = bb
