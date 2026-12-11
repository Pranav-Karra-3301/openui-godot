class_name OpenUICalloutComponent
extends PanelContainer
## Semantic Callout banner ("info"|"warning"|"error"|"success"|"neutral") with left
## accent bar, badge icon, title, inline-markdown description, and optional reactive $visible.

const _H = preload("res://addons/openui/components/content/openui_ui_helpers.gd")
const _MD = preload("res://addons/openui/components/content/markdown_to_bbcode.gd")

var _accent_bar: Panel = null
var _icon_lbl: Label = null
var _title_lbl: Label = null
var _desc_rt: RichTextLabel = null
var _close_btn: Button = null
var _dismiss_timer: Timer = null

var _set_visible: Callable = Callable()
var _was_visible_bound: bool = false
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

	_icon_lbl = Label.new()
	_icon_lbl.name = "BadgeIcon"
	_icon_lbl.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_icon_lbl.custom_minimum_size = Vector2(18, 20)
	_icon_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_icon_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(_icon_lbl)

	var body := VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", OpenUITheme.SPACE_3XS)
	row.add_child(body)

	_title_lbl = Label.new()
	_title_lbl.name = "Title"
	_title_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(_title_lbl)

	_desc_rt = RichTextLabel.new()
	_desc_rt.name = "Description"
	_desc_rt.bbcode_enabled = true
	_desc_rt.fit_content = true
	_desc_rt.scroll_active = false
	_desc_rt.selection_enabled = true
	_desc_rt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_desc_rt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_desc_rt.meta_clicked.connect(func(meta: Variant) -> void:
		_MD.open_meta_url(meta, _last_ctx)
	)
	body.add_child(_desc_rt)

	_close_btn = Button.new()
	_close_btn.text = "✕"
	_close_btn.tooltip_text = "Dismiss"
	_close_btn.visible = false
	_close_btn.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_close_btn.pressed.connect(_dismiss)
	row.add_child(_close_btn)

	_dismiss_timer = Timer.new()
	_dismiss_timer.one_shot = true
	_dismiss_timer.wait_time = 3.0
	_dismiss_timer.timeout.connect(_dismiss)
	add_child(_dismiss_timer)


func _dismiss() -> void:
	if _set_visible.is_valid():
		_set_visible.call(false)
	else:
		visible = false


func _variant_icon(variant: String) -> String:
	match variant.strip_edges().to_lower():
		"info":
			return "ℹ"
		"warning", "alert":
			return "⚠"
		"error", "danger":
			return "✕"
		"success":
			return "✓"
		_:
			return "•"


func apply_openui_props(props: Dictionary, ctx: Variant) -> void:
	_last_ctx = ctx
	var theme := _H.get_theme(ctx)
	var variant := _H.prop_str(props, "variant", "info").strip_edges().to_lower()
	if variant.is_empty():
		variant = "info"

	# Reactive visible binding support
	var vis_prop: Variant = props.get("visible", null)
	var is_bound := false
	var is_vis := true
	_set_visible = Callable()

	if vis_prop != null and ctx != null and ctx.has_method("resolve_state_field"):
		var field: Dictionary = ctx.resolve_state_field("visible", vis_prop, "callout", true)
		is_bound = bool(field.get("is_bound", false))
		var sv: Variant = field.get("set_value", Callable())
		if sv is Callable:
			_set_visible = sv
		var val: Variant = field.get("value", true)
		is_vis = (typeof(val) == TYPE_BOOL and bool(val)) or (typeof(val) == TYPE_STRING and str(val).to_lower() == "true")
	elif typeof(vis_prop) == TYPE_BOOL:
		is_vis = bool(vis_prop)

	visible = is_vis
	_close_btn.visible = is_bound

	if is_bound and is_vis and not _was_visible_bound:
		if is_inside_tree() and not _H.is_streaming(ctx):
			_dismiss_timer.start(3.0)
	elif not is_vis:
		_dismiss_timer.stop()
	_was_visible_bound = is_bound and is_vis

	var sb := theme.make_callout(variant, OpenUITheme.RADIUS_L)
	sb.content_margin_left = OpenUITheme.SPACE_M
	add_theme_stylebox_override("panel", sb)

	var fg := theme.semantic_text(variant)
	var bar_sb := StyleBoxFlat.new()
	OpenUITheme.apply_crisp_corners(bar_sb, 2, 2)
	bar_sb.set_border_width_all(0)
	bar_sb.bg_color = fg
	_accent_bar.add_theme_stylebox_override("panel", bar_sb)

	_icon_lbl.text = _variant_icon(variant)
	_icon_lbl.add_theme_color_override("font_color", fg)
	_icon_lbl.add_theme_font_override("font", _H.bold_font())
	_icon_lbl.add_theme_font_size_override("font_size", OpenUITheme.FONT_MD)

	var title := _H.prop_str(props, "title", "")
	_title_lbl.text = title
	_title_lbl.visible = not title.is_empty()
	_title_lbl.add_theme_color_override("font_color", fg)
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

	if is_bound:
		_H.apply_button_style(_close_btn, theme, "tertiary", false, "extra-small", OpenUITheme.RADIUS_S)
