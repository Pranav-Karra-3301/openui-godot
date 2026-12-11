class_name OpenUICodeBlockComponent
extends PanelContainer
## Monospace code block with language header bar and working Copy button
## (DisplayServer.clipboard_set + temporary "Copied!" feedback).

const _H = preload("res://addons/openui/components/content/openui_ui_helpers.gd")

var _header_panel: PanelContainer = null
var _lang_lbl: Label = null
var _copy_btn: Button = null
var _divider: ColorRect = null
var _code_rt: RichTextLabel = null
var _reset_timer: Timer = null
var _code_string: String = ""


func _init() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var vb := VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_theme_constant_override("separation", 0)
	add_child(vb)

	_header_panel = PanelContainer.new()
	_header_panel.name = "HeaderBar"
	_header_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_child(_header_panel)

	var header_margin := MarginContainer.new()
	header_margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header_margin.add_theme_constant_override("margin_left", OpenUITheme.SPACE_M)
	header_margin.add_theme_constant_override("margin_right", OpenUITheme.SPACE_S)
	header_margin.add_theme_constant_override("margin_top", OpenUITheme.SPACE_XS)
	header_margin.add_theme_constant_override("margin_bottom", OpenUITheme.SPACE_XS)
	_header_panel.add_child(header_margin)

	var header := HBoxContainer.new()
	header.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_theme_constant_override("separation", OpenUITheme.SPACE_S)
	header_margin.add_child(header)

	_lang_lbl = Label.new()
	_lang_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_lang_lbl)

	_copy_btn = Button.new()
	_copy_btn.text = "Copy"
	_copy_btn.pressed.connect(_on_copy_pressed)
	header.add_child(_copy_btn)

	_divider = ColorRect.new()
	_divider.custom_minimum_size = Vector2(0, 1)
	_divider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_child(_divider)

	var body_margin := MarginContainer.new()
	body_margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body_margin.add_theme_constant_override("margin_left", OpenUITheme.SPACE_ML)
	body_margin.add_theme_constant_override("margin_right", OpenUITheme.SPACE_ML)
	body_margin.add_theme_constant_override("margin_top", OpenUITheme.SPACE_M)
	body_margin.add_theme_constant_override("margin_bottom", OpenUITheme.SPACE_M)
	vb.add_child(body_margin)

	_code_rt = RichTextLabel.new()
	_code_rt.bbcode_enabled = false
	_code_rt.fit_content = true
	_code_rt.scroll_active = false
	_code_rt.selection_enabled = true
	_code_rt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_code_rt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body_margin.add_child(_code_rt)

	_reset_timer = Timer.new()
	_reset_timer.one_shot = true
	_reset_timer.wait_time = 1.8
	_reset_timer.timeout.connect(_on_reset_copy_label)
	add_child(_reset_timer)


func _on_copy_pressed() -> void:
	DisplayServer.clipboard_set(_code_string)
	_copy_btn.text = "✓ Copied!"
	if is_inside_tree():
		_reset_timer.start(1.8)


func _on_reset_copy_label() -> void:
	_copy_btn.text = "Copy"


func apply_openui_props(props: Dictionary, ctx: Variant) -> void:
	var theme := _H.get_theme(ctx)
	var lang := _H.prop_str(props, "language", "text").strip_edges()
	if lang.is_empty():
		lang = "text"
	_code_string = _H.prop_str(props, "codeString", "")

	var sb := theme.make_panel("sunk", OpenUITheme.RADIUS_L, 1)
	sb.content_margin_left = 1
	sb.content_margin_right = 1
	sb.content_margin_top = 1
	sb.content_margin_bottom = 1
	add_theme_stylebox_override("panel", sb)

	var header_sb := StyleBoxFlat.new()
	OpenUITheme.apply_crisp_corners(header_sb, OpenUITheme.RADIUS_L - 1, 16)
	header_sb.corner_radius_bottom_left = 0
	header_sb.corner_radius_bottom_right = 0
	header_sb.set_border_width_all(0)
	header_sb.bg_color = theme.surface_elevated() if theme.is_dark() else theme.surface()
	header_sb.content_margin_left = 0
	header_sb.content_margin_right = 0
	header_sb.content_margin_top = 0
	header_sb.content_margin_bottom = 0
	_header_panel.add_theme_stylebox_override("panel", header_sb)

	_lang_lbl.text = lang.to_upper()
	_lang_lbl.add_theme_color_override("font_color", theme.text_secondary())
	_lang_lbl.add_theme_font_override("font", _H.mono_font())
	_lang_lbl.add_theme_font_size_override("font_size", OpenUITheme.FONT_XS)

	_H.apply_button_style(_copy_btn, theme, "tertiary", false, "extra-small", OpenUITheme.RADIUS_S)
	_divider.color = theme.border()

	_code_rt.add_theme_color_override("default_color", theme.text_primary())
	_code_rt.add_theme_font_override("normal_font", _H.mono_font())
	_code_rt.add_theme_font_size_override("normal_font_size", OpenUITheme.FONT_XS)
	if _code_rt.text != _code_string:
		_code_rt.text = _code_string
