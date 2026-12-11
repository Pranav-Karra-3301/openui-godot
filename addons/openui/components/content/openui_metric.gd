class_name OpenUIMetricComponent
extends PanelContainer
## KPI Metric card with muted label, bold large value, and semantic up/down delta pill.

const _H = preload("res://addons/openui/components/content/openui_ui_helpers.gd")
const _TagComp = preload("res://addons/openui/components/content/openui_tag.gd")

var _label_lbl: Label = null
var _value_lbl: Label = null
var _delta_tag: _TagComp = null


func _init() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	set_meta("openui_flex_grow", true)

	var vb := VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_theme_constant_override("separation", OpenUITheme.SPACE_XS)
	add_child(vb)

	_label_lbl = Label.new()
	_label_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_label_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_child(_label_lbl)

	_value_lbl = Label.new()
	_value_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_value_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_child(_value_lbl)

	_delta_tag = _TagComp.new()
	_delta_tag.visible = false
	vb.add_child(_delta_tag)


func apply_openui_props(props: Dictionary, ctx: Variant) -> void:
	var theme := _H.get_theme(ctx)
	add_theme_stylebox_override("panel", theme.make_panel("card", OpenUITheme.RADIUS_XL, 1))

	var lbl := _H.prop_str(props, "label", "")
	var val := _H.prop_str(props, "value", "")
	var change := _H.prop_str(props, "change", "")
	var trend := _H.prop_str(props, "trend", "").strip_edges().to_lower()

	if trend.is_empty() and not change.is_empty():
		if change.begins_with("+"):
			trend = "up"
		elif change.begins_with("-"):
			trend = "down"
		else:
			trend = "neutral"

	_label_lbl.text = lbl
	_label_lbl.add_theme_color_override("font_color", theme.text_secondary())
	_label_lbl.add_theme_font_size_override("font_size", OpenUITheme.FONT_XS)

	_value_lbl.text = val
	_value_lbl.add_theme_color_override("font_color", theme.text_primary())
	_value_lbl.add_theme_font_override("font", _H.bold_font())
	_value_lbl.add_theme_font_size_override("font_size", OpenUITheme.FONT_2XL)

	if change.is_empty():
		_delta_tag.visible = false
	else:
		_delta_tag.visible = true
		var tag_variant := "neutral"
		var prefix := "• "
		match trend:
			"up":
				tag_variant = "success"
				prefix = "▲ "
			"down":
				tag_variant = "danger"
				prefix = "▼ "
		_delta_tag.apply_openui_props({
			"text": prefix + change,
			"size": "sm",
			"variant": tag_variant,
		}, ctx)
