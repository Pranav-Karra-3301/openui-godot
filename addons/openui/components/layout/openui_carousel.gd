class_name OpenUICarouselComponent
extends VBoxContainer
## Horizontal card slide Carousel with crisp prev/next chevron buttons, interactive
## dot indicators, slide counter, and in-place child reconciliation across streaming.

const _H = preload("res://addons/openui/components/content/openui_ui_helpers.gd")

var _slides_host: VBoxContainer = null
var _nav_row: HBoxContainer = null
var _prev_btn: Button = null
var _dots_row: HBoxContainer = null
var _counter_lbl: Label = null
var _next_btn: Button = null
var _empty_lbl: Label = null

var _slide_widgets: Array = [] # [{panel: PanelContainer, body: VBoxContainer}]
var _dot_buttons: Array = []   # Array[Button]
var _active_index: int = 0
var _variant: String = "card"
var _last_ctx: Variant = null


func _init() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	set_meta("openui_flex_grow", true)
	add_theme_constant_override("separation", OpenUITheme.SPACE_SM)

	_slides_host = VBoxContainer.new()
	_slides_host.name = "SlidesHost"
	_slides_host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_slides_host.add_theme_constant_override("separation", 0)
	add_child(_slides_host)

	_empty_lbl = Label.new()
	_empty_lbl.name = "EmptyState"
	_empty_lbl.text = "No slides"
	_empty_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_empty_lbl.custom_minimum_size = Vector2(0, 64)
	_empty_lbl.visible = false
	add_child(_empty_lbl)

	_nav_row = HBoxContainer.new()
	_nav_row.name = "CarouselNav"
	_nav_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_nav_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_nav_row.add_theme_constant_override("separation", OpenUITheme.SPACE_M)
	_nav_row.visible = false
	add_child(_nav_row)

	_prev_btn = Button.new()
	_prev_btn.name = "PrevButton"
	_prev_btn.text = "‹"
	_prev_btn.tooltip_text = "Previous slide"
	_prev_btn.custom_minimum_size = Vector2(32, 32)
	_prev_btn.pressed.connect(_on_prev_pressed)
	_nav_row.add_child(_prev_btn)

	var center_box := HBoxContainer.new()
	center_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center_box.alignment = BoxContainer.ALIGNMENT_CENTER
	center_box.add_theme_constant_override("separation", OpenUITheme.SPACE_SM)
	_nav_row.add_child(center_box)

	_dots_row = HBoxContainer.new()
	_dots_row.name = "DotsRow"
	_dots_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_dots_row.add_theme_constant_override("separation", OpenUITheme.SPACE_XS)
	center_box.add_child(_dots_row)

	_counter_lbl = Label.new()
	_counter_lbl.name = "SlideCounter"
	_counter_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	center_box.add_child(_counter_lbl)

	_next_btn = Button.new()
	_next_btn.name = "NextButton"
	_next_btn.text = "›"
	_next_btn.tooltip_text = "Next slide"
	_next_btn.custom_minimum_size = Vector2(32, 32)
	_next_btn.pressed.connect(_on_next_pressed)
	_nav_row.add_child(_next_btn)


func apply_openui_props(props: Dictionary, ctx: Variant) -> void:
	_last_ctx = ctx
	var theme := _H.get_theme(ctx)
	_variant = _H.prop_str(props, "variant", "card").strip_edges().to_lower()
	if _variant != "sunk":
		_variant = "card"

	var raw_slides := _H.as_array(props.get("children", []))
	var slides: Array = []
	for raw in raw_slides:
		if typeof(raw) == TYPE_ARRAY:
			slides.append(raw as Array)
		elif raw != null:
			slides.append([raw])

	var count := slides.size()
	if count == 0:
		_active_index = 0
	else:
		_active_index = clampi(_active_index, 0, count - 1)

	while _slide_widgets.size() > count:
		var idx := _slide_widgets.size() - 1
		var old_sw: Dictionary = _slide_widgets.pop_back()
		var old_body: VBoxContainer = old_sw["body"]
		if ctx != null and ctx.has_method("sync_children"):
			ctx.sync_children(old_body, "slide_%d" % idx, [])
		var old_panel: PanelContainer = old_sw["panel"]
		_slides_host.remove_child(old_panel)
		old_panel.queue_free()

	var form_scope: Variant = _H.get_form_scope(ctx)
	var form_name := _H.get_form_name(ctx)

	for i in range(count):
		var sw: Dictionary
		if i < _slide_widgets.size():
			sw = _slide_widgets[i]
		else:
			sw = _create_slide_widget()
			_slide_widgets.append(sw)

		var pnl: PanelContainer = sw["panel"]
		var body: VBoxContainer = sw["body"]
		var sb := theme.make_panel(_variant, OpenUITheme.RADIUS_XL, 1)
		pnl.add_theme_stylebox_override("panel", sb)
		pnl.visible = (i == _active_index)

		var slide_elements: Array = slides[i]
		if ctx != null and ctx.has_method("sync_children"):
			ctx.sync_children(body, "slide_%d" % i, slide_elements, form_scope, form_name)

	_empty_lbl.visible = (count == 0)
	_empty_lbl.add_theme_color_override("font_color", theme.text_tertiary())
	_empty_lbl.add_theme_font_size_override("font_size", OpenUITheme.FONT_SM)

	_sync_nav(theme, count)


func _create_slide_widget() -> Dictionary:
	var pnl := PanelContainer.new()
	pnl.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var body := VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", OpenUITheme.SPACE_M)
	pnl.add_child(body)

	_slides_host.add_child(pnl)
	return {
		"panel": pnl,
		"body": body,
	}


func _sync_nav(theme: OpenUITheme, count: int) -> void:
	_nav_row.visible = count > 1
	if count <= 1:
		return

	_prev_btn.disabled = (_active_index <= 0)
	_next_btn.disabled = (_active_index >= count - 1)
	_H.apply_button_style(_prev_btn, theme, "secondary", false, "small", OpenUITheme.RADIUS_PILL)
	_H.apply_button_style(_next_btn, theme, "secondary", false, "small", OpenUITheme.RADIUS_PILL)

	while _dot_buttons.size() > count:
		var old_dot: Button = _dot_buttons.pop_back()
		_dots_row.remove_child(old_dot)
		old_dot.queue_free()

	for i in range(count):
		var dot: Button
		if i < _dot_buttons.size():
			dot = _dot_buttons[i]
		else:
			dot = Button.new()
			dot.text = ""
			dot.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
			var captured_i := i
			dot.pressed.connect(func() -> void:
				_go_to_slide(captured_i)
			)
			_dots_row.add_child(dot)
			_dot_buttons.append(dot)

		var is_active := (i == _active_index)
		dot.tooltip_text = "Slide %d of %d" % [i + 1, count]
		dot.custom_minimum_size = Vector2(20, 8) if is_active else Vector2(8, 8)
		_style_dot(dot, theme, is_active)

	_counter_lbl.text = "%d / %d" % [_active_index + 1, count]
	_counter_lbl.add_theme_color_override("font_color", theme.text_secondary())
	_counter_lbl.add_theme_font_size_override("font_size", OpenUITheme.FONT_XS)


func _style_dot(dot: Button, theme: OpenUITheme, is_active: bool) -> void:
	var sb_n := StyleBoxFlat.new()
	OpenUITheme.apply_crisp_corners(sb_n, OpenUITheme.RADIUS_TRACK, OpenUITheme.RADIUS_TRACK)
	sb_n.set_border_width_all(0)
	sb_n.bg_color = theme.accent() if is_active else theme.border_interactive()

	var sb_h := sb_n.duplicate() as StyleBoxFlat
	sb_h.bg_color = theme.accent_hover() if is_active else theme.border_emphasis()

	dot.add_theme_stylebox_override("normal", sb_n)
	dot.add_theme_stylebox_override("hover", sb_h)
	dot.add_theme_stylebox_override("pressed", sb_h)
	dot.add_theme_stylebox_override("focus", theme.make_button("secondary", "focus", false, OpenUITheme.RADIUS_TRACK))


func _go_to_slide(index: int) -> void:
	var count := _slide_widgets.size()
	if count == 0:
		return
	var clamped := clampi(index, 0, count - 1)
	if clamped == _active_index:
		return
	_active_index = clamped
	for i in range(count):
		var sw: Dictionary = _slide_widgets[i]
		(sw["panel"] as PanelContainer).visible = (i == _active_index)
	_sync_nav(_H.get_theme(_last_ctx), count)


func _on_prev_pressed() -> void:
	_go_to_slide(_active_index - 1)


func _on_next_pressed() -> void:
	_go_to_slide(_active_index + 1)
