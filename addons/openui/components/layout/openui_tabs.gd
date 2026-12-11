class_name OpenUITabsComponent
extends VBoxContainer
## Polished segmented-pill Tabs container. Preserves active tab selection across
## streaming updates and auto-selects the first tab when items arrive.

const _H = preload("res://addons/openui/components/content/openui_ui_helpers.gd")

var _bar_panel: PanelContainer = null
var _bar_row: HFlowContainer = null
var _content_box: VBoxContainer = null

var _items_data: Array = [] # [{value, trigger, content}]
var _active_value: String = ""
var _last_ctx: Variant = null
var _tab_buttons: Array = []


func _init() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", OpenUITheme.SPACE_M)

	_bar_panel = PanelContainer.new()
	_bar_panel.name = "TabBarPanel"
	_bar_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(_bar_panel)

	_bar_row = HFlowContainer.new()
	_bar_row.name = "TabBarRow"
	_bar_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bar_row.add_theme_constant_override("h_separation", OpenUITheme.SPACE_2XS)
	_bar_row.add_theme_constant_override("v_separation", OpenUITheme.SPACE_2XS)
	_bar_panel.add_child(_bar_row)

	_content_box = VBoxContainer.new()
	_content_box.name = "TabContent"
	_content_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content_box.add_theme_constant_override("separation", OpenUITheme.SPACE_M)
	add_child(_content_box)


func apply_openui_props(props: Dictionary, ctx: Variant) -> void:
	_last_ctx = ctx
	var theme := _H.get_theme(ctx)
	var bar_sb := theme.make_panel("sunk", OpenUITheme.RADIUS_L, 1)
	bar_sb.content_margin_left = OpenUITheme.SPACE_2XS
	bar_sb.content_margin_right = OpenUITheme.SPACE_2XS
	bar_sb.content_margin_top = OpenUITheme.SPACE_2XS
	bar_sb.content_margin_bottom = OpenUITheme.SPACE_2XS
	_bar_panel.add_theme_stylebox_override("panel", bar_sb)

	var raw_items := _H.as_array(props.get("items", []))
	_items_data = []
	for i in range(raw_items.size()):
		var p := _H.extract_props(raw_items[i])
		if p.is_empty():
			continue
		var val := _H.prop_str(p, "value", "tab_%d" % i)
		var trig := _H.prop_str(p, "trigger", val)
		var content := _H.as_array(p.get("content", []))
		_items_data.append({
			"value": val,
			"trigger": trig,
			"content": content,
		})

	# Keep active tab if still present, otherwise auto-select first
	var found_active := false
	for item in _items_data:
		if str((item as Dictionary)["value"]) == _active_value:
			found_active = true
			break
	if not found_active:
		_active_value = str((_items_data[0] as Dictionary)["value"]) if not _items_data.is_empty() else ""

	_sync_tab_buttons(theme)
	_sync_active_content()


func _sync_tab_buttons(theme: OpenUITheme) -> void:
	while _tab_buttons.size() > _items_data.size():
		var old_btn: Button = _tab_buttons.pop_back()
		_bar_row.remove_child(old_btn)
		old_btn.queue_free()

	for i in range(_items_data.size()):
		var item: Dictionary = _items_data[i]
		var val := str(item["value"])
		var trig := str(item["trigger"])
		var btn: Button = null
		if i < _tab_buttons.size():
			btn = _tab_buttons[i]
		else:
			btn = Button.new()
			btn.flat = false
			btn.focus_mode = Control.FOCUS_ALL
			btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
			var captured_idx := i
			btn.pressed.connect(func() -> void:
				_on_tab_clicked(captured_idx)
			)
			_bar_row.add_child(btn)
			_tab_buttons.append(btn)

		btn.text = trig
		btn.set_meta("tab_value", val)
		_style_tab_button(btn, val == _active_value, theme)


func _style_tab_button(btn: Button, is_active: bool, theme: OpenUITheme) -> void:
	var sb_normal := StyleBoxFlat.new()
	OpenUITheme.apply_crisp_corners(sb_normal, OpenUITheme.RADIUS_M, 12)
	sb_normal.content_margin_left = OpenUITheme.SPACE_ML
	sb_normal.content_margin_right = OpenUITheme.SPACE_ML
	sb_normal.content_margin_top = OpenUITheme.SPACE_S
	sb_normal.content_margin_bottom = OpenUITheme.SPACE_S

	var sb_hover := sb_normal.duplicate() as StyleBoxFlat
	var sb_pressed := sb_normal.duplicate() as StyleBoxFlat
	if is_active:
		sb_normal.bg_color = theme.surface_elevated() if theme.is_dark() else theme.surface()
		sb_normal.border_color = theme.border_interactive()
		sb_normal.set_border_width_all(1)
		sb_hover.bg_color = sb_normal.bg_color
		sb_hover.border_color = sb_normal.border_color
		sb_hover.set_border_width_all(1)
		sb_pressed.bg_color = sb_normal.bg_color
		sb_pressed.border_color = sb_normal.border_color
		sb_pressed.set_border_width_all(1)
		btn.add_theme_color_override("font_color", theme.text_primary())
		btn.add_theme_color_override("font_hover_color", theme.text_primary())
		btn.add_theme_color_override("font_pressed_color", theme.text_primary())
		btn.add_theme_color_override("font_focus_color", theme.text_primary())
		btn.add_theme_font_override("font", _H.bold_font())
	else:
		sb_normal.bg_color = Color(0.0, 0.0, 0.0, 0.0)
		sb_normal.set_border_width_all(0)
		sb_hover.bg_color = Color(1.0, 1.0, 1.0, 0.06) if theme.is_dark() else Color(0.0, 0.0, 0.0, 0.05)
		sb_hover.set_border_width_all(0)
		sb_pressed.bg_color = Color(1.0, 1.0, 1.0, 0.10) if theme.is_dark() else Color(0.0, 0.0, 0.0, 0.08)
		sb_pressed.set_border_width_all(0)
		btn.add_theme_color_override("font_color", theme.text_secondary())
		btn.add_theme_color_override("font_hover_color", theme.text_primary())
		btn.add_theme_color_override("font_pressed_color", theme.text_primary())
		btn.add_theme_color_override("font_focus_color", theme.text_primary())
		btn.remove_theme_font_override("font")

	btn.add_theme_stylebox_override("normal", sb_normal)
	btn.add_theme_stylebox_override("hover", sb_hover)
	btn.add_theme_stylebox_override("pressed", sb_pressed)
	btn.add_theme_stylebox_override("disabled", sb_normal)
	btn.add_theme_stylebox_override("focus", theme.make_button("secondary", "focus", false, OpenUITheme.RADIUS_M))
	btn.add_theme_font_size_override("font_size", OpenUITheme.FONT_SM)


func _on_tab_clicked(idx: int) -> void:
	if idx < 0 or idx >= _items_data.size():
		return
	var next_val := str((_items_data[idx] as Dictionary)["value"])
	if next_val == _active_value:
		return
	_active_value = next_val
	var theme := _H.get_theme(_last_ctx)
	for i in range(_tab_buttons.size()):
		var b: Button = _tab_buttons[i]
		_style_tab_button(b, str(b.get_meta("tab_value", "")) == _active_value, theme)
	_sync_active_content()


func _sync_active_content() -> void:
	if _last_ctx == null or not _last_ctx.has_method("sync_children"):
		return
	var active_content: Array = []
	for item in _items_data:
		var d: Dictionary = item
		if str(d["value"]) == _active_value:
			active_content = d["content"]
			break
	# Use a single stable slot key so switching tabs cleanly reconciles content
	_last_ctx.sync_children(
		_content_box,
		"tab_panel",
		active_content,
		_H.get_form_scope(_last_ctx),
		_H.get_form_name(_last_ctx)
	)
