class_name OpenUIFollowUpBlockComponent
extends HFlowContainer
## Wrapping row of crisp pill follow-up suggestion buttons with subtle ↗ indicator.
## Clicking a suggestion sends its text via ctx.trigger_action(text, null, false).

const _H = preload("res://addons/openui/components/content/openui_ui_helpers.gd")

var _buttons: Array = [] # Array[Button]
var _texts: Array = []   # Array[String]
var _last_ctx: Variant = null


func _init() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("h_separation", OpenUITheme.SPACE_S)
	add_theme_constant_override("v_separation", OpenUITheme.SPACE_S)


func apply_openui_props(props: Dictionary, ctx: Variant) -> void:
	_last_ctx = ctx
	var theme := _H.get_theme(ctx)
	var streaming := _H.is_streaming(ctx)
	var raw_items := _H.as_array(props.get("items", []))

	var parsed: Array = []
	for raw in raw_items:
		var text_val := ""
		if typeof(raw) == TYPE_STRING:
			text_val = (raw as String).strip_edges()
		else:
			var p := _H.extract_props(raw)
			if not p.is_empty():
				text_val = _H.prop_str(p, "text", "").strip_edges()
		if not text_val.is_empty():
			parsed.append(text_val)

	while _buttons.size() > parsed.size():
		var old_btn: Button = _buttons.pop_back()
		remove_child(old_btn)
		old_btn.queue_free()

	_texts = []
	for i in range(parsed.size()):
		var suggestion := str(parsed[i])
		_texts.append(suggestion)

		var btn: Button
		if i < _buttons.size():
			btn = _buttons[i]
		else:
			btn = Button.new()
			btn.focus_mode = Control.FOCUS_ALL
			btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
			var captured_i := i
			btn.pressed.connect(func() -> void:
				_on_item_pressed(captured_i)
			)
			add_child(btn)
			_buttons.append(btn)

		btn.text = "%s  ↗" % suggestion
		btn.disabled = streaming
		_style_pill_button(btn, theme)


func _style_pill_button(btn: Button, theme: OpenUITheme) -> void:
	var sb_n := StyleBoxFlat.new()
	OpenUITheme.apply_crisp_corners(sb_n, OpenUITheme.RADIUS_PILL, OpenUITheme.RADIUS_PILL)
	sb_n.set_border_width_all(1)
	sb_n.bg_color = theme.surface_elevated() if theme.is_dark() else theme.surface()
	sb_n.border_color = theme.border_interactive()
	sb_n.content_margin_left = OpenUITheme.SPACE_M
	sb_n.content_margin_right = OpenUITheme.SPACE_M
	sb_n.content_margin_top = OpenUITheme.SPACE_XS
	sb_n.content_margin_bottom = OpenUITheme.SPACE_XS

	var sb_h := sb_n.duplicate() as StyleBoxFlat
	sb_h.bg_color = theme.surface_hover()
	sb_h.border_color = theme.border_emphasis()

	var sb_p := sb_n.duplicate() as StyleBoxFlat
	sb_p.bg_color = theme.surface_pressed()
	sb_p.border_color = theme.accent()

	var sb_d := sb_n.duplicate() as StyleBoxFlat
	sb_d.bg_color = theme.surface_sunk()
	sb_d.border_color = theme.border()

	btn.add_theme_stylebox_override("normal", sb_n)
	btn.add_theme_stylebox_override("hover", sb_h)
	btn.add_theme_stylebox_override("pressed", sb_p)
	btn.add_theme_stylebox_override("disabled", sb_d)
	btn.add_theme_stylebox_override("focus", theme.make_button("secondary", "focus", false, OpenUITheme.RADIUS_PILL))
	btn.add_theme_color_override("font_color", theme.text_primary())
	btn.add_theme_color_override("font_hover_color", theme.text_brand())
	btn.add_theme_color_override("font_pressed_color", theme.text_brand())
	btn.add_theme_color_override("font_focus_color", theme.text_primary())
	btn.add_theme_color_override("font_disabled_color", theme.text_tertiary())
	btn.add_theme_font_size_override("font_size", OpenUITheme.FONT_XS)


func _on_item_pressed(idx: int) -> void:
	if _last_ctx == null or _H.is_streaming(_last_ctx):
		return
	if idx < 0 or idx >= _texts.size():
		return
	var text_val := str(_texts[idx])
	if text_val.is_empty():
		return
	if _last_ctx.has_method("trigger_action"):
		_last_ctx.trigger_action(text_val, null, false)
