class_name OpenUIModalComponent
extends PanelContainer
## Reactive Modal dialog container with elevated card styling, header + close button,
## Escape-key dismissal, and reactive $open boolean binding.

const _H = preload("res://addons/openui/components/content/openui_ui_helpers.gd")

var _dialog_panel: PanelContainer = null
var _title_lbl: Label = null
var _close_btn: Button = null
var _divider: ColorRect = null
var _body_box: VBoxContainer = null

var _set_open: Callable = Callable()
var _is_open: bool = false


func _init() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	visible = false

	var center := CenterContainer.new()
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(center)

	_dialog_panel = PanelContainer.new()
	_dialog_panel.name = "ModalDialog"
	_dialog_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.add_child(_dialog_panel)

	var vb := VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_theme_constant_override("separation", OpenUITheme.SPACE_M)
	_dialog_panel.add_child(vb)

	var header := HBoxContainer.new()
	header.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_theme_constant_override("separation", OpenUITheme.SPACE_S)
	vb.add_child(header)

	_title_lbl = Label.new()
	_title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	header.add_child(_title_lbl)

	_close_btn = Button.new()
	_close_btn.text = "✕"
	_close_btn.tooltip_text = "Close"
	_close_btn.custom_minimum_size = Vector2(30, 30)
	_close_btn.pressed.connect(_on_close_pressed)
	header.add_child(_close_btn)

	_divider = ColorRect.new()
	_divider.custom_minimum_size = Vector2(0, 1)
	_divider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_child(_divider)

	_body_box = VBoxContainer.new()
	_body_box.name = "ModalBody"
	_body_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body_box.add_theme_constant_override("separation", OpenUITheme.SPACE_M)
	vb.add_child(_body_box)


func _unhandled_key_input(event: InputEvent) -> void:
	if not _is_open or not visible:
		return
	if event is InputEventKey:
		var kev := event as InputEventKey
		if kev.pressed and not kev.echo and kev.keycode == KEY_ESCAPE:
			_on_close_pressed()
			get_viewport().set_input_as_handled()


func _on_close_pressed() -> void:
	if _set_open.is_valid():
		_set_open.call(false)
	else:
		_is_open = false
		visible = false


func apply_openui_props(props: Dictionary, ctx: Variant) -> void:
	var theme := _H.get_theme(ctx)
	var open_prop: Variant = props.get("open", null)
	_set_open = Callable()

	if ctx != null and ctx.has_method("resolve_state_field"):
		var field: Dictionary = ctx.resolve_state_field("open", open_prop, "modal", false)
		var sv: Variant = field.get("set_value", Callable())
		if sv is Callable:
			_set_open = sv
		var val: Variant = field.get("value", false)
		_is_open = (typeof(val) == TYPE_BOOL and bool(val)) or (typeof(val) == TYPE_STRING and str(val).to_lower() == "true")
	else:
		_is_open = (typeof(open_prop) == TYPE_BOOL and bool(open_prop)) or (typeof(open_prop) == TYPE_STRING and str(open_prop).to_lower() == "true")

	visible = _is_open

	# Backdrop style
	var backdrop_sb := StyleBoxFlat.new()
	OpenUITheme.apply_crisp_corners(backdrop_sb, OpenUITheme.RADIUS_XL, 16)
	backdrop_sb.set_border_width_all(0)
	backdrop_sb.bg_color = theme.overlay()
	backdrop_sb.content_margin_left = OpenUITheme.SPACE_XL
	backdrop_sb.content_margin_right = OpenUITheme.SPACE_XL
	backdrop_sb.content_margin_top = OpenUITheme.SPACE_XL
	backdrop_sb.content_margin_bottom = OpenUITheme.SPACE_XL
	add_theme_stylebox_override("panel", backdrop_sb)

	# Dialog surface
	var dialog_sb := theme.make_panel("elevated", OpenUITheme.RADIUS_2XL, 1)
	dialog_sb.content_margin_left = OpenUITheme.SPACE_XL
	dialog_sb.content_margin_right = OpenUITheme.SPACE_XL
	dialog_sb.content_margin_top = OpenUITheme.SPACE_ML
	dialog_sb.content_margin_bottom = OpenUITheme.SPACE_XL
	_dialog_panel.add_theme_stylebox_override("panel", dialog_sb)

	var sz := _H.prop_str(props, "size", "md").strip_edges().to_lower()
	match sz:
		"sm":
			_dialog_panel.custom_minimum_size = Vector2(360, 0)
		"lg":
			_dialog_panel.custom_minimum_size = Vector2(680, 0)
		_:
			_dialog_panel.custom_minimum_size = Vector2(500, 0)

	_title_lbl.text = _H.prop_str(props, "title", "")
	_title_lbl.add_theme_color_override("font_color", theme.text_primary())
	_title_lbl.add_theme_font_override("font", _H.bold_font())
	_title_lbl.add_theme_font_size_override("font_size", OpenUITheme.FONT_LG)

	_H.apply_button_style(_close_btn, theme, "tertiary", false, "small", OpenUITheme.RADIUS_M)
	_divider.color = theme.border()

	if _is_open and ctx != null and ctx.has_method("sync_children"):
		var children_arr := _H.as_array(props.get("children", []))
		ctx.sync_children(_body_box, "children", children_arr, _H.get_form_scope(ctx), _H.get_form_name(ctx))
