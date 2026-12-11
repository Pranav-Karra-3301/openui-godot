class_name OpenUIIconButtonComponent
extends Button
## Square or circular icon-only Button with accessible tooltip and action dispatch.

const _H = preload("res://addons/openui/components/content/openui_ui_helpers.gd")

var _name_label: String = ""
var _action: Variant = null
var _variant: String = "secondary"
var _ctx: Variant = null


func _init() -> void:
	size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	pressed.connect(_on_pressed)


func apply_openui_props(props: Dictionary, ctx: Variant) -> void:
	_ctx = ctx
	var theme := _H.get_theme(ctx)
	_name_label = _H.prop_str(props, "name", "")
	_action = props.get("action", null)
	_variant = _H.prop_str(props, "variant", "secondary").strip_edges().to_lower()
	if _variant.is_empty():
		_variant = "secondary"
	var size_token := _H.prop_str(props, "size", "medium").strip_edges().to_lower()
	var shape := _H.prop_str(props, "shape", "square").strip_edges().to_lower()

	var glyph := _H.icon_glyph(props.get("icon", null))
	text = glyph if not glyph.is_empty() else "•"
	tooltip_text = _name_label
	disabled = _H.is_streaming(ctx)

	var dim := 36
	match size_token:
		"extra-small", "xs":
			dim = 26
		"small", "sm":
			dim = 30
		"large", "lg":
			dim = 44
		_:
			dim = 36

	custom_minimum_size = Vector2(dim, dim)
	var radius := mini(dim / 2, OpenUITheme.RADIUS_FULL) if shape == "circle" else OpenUITheme.RADIUS_M
	_H.apply_button_style(self, theme, _variant, false, size_token, radius)
	for st in ["normal", "hover", "pressed", "disabled"]:
		var sb := get_theme_stylebox(st)
		if sb is StyleBoxFlat:
			var flat := sb as StyleBoxFlat
			flat.content_margin_left = 4
			flat.content_margin_right = 4
			flat.content_margin_top = 4
			flat.content_margin_bottom = 4


func _on_pressed() -> void:
	if _ctx == null or _H.is_streaming(_ctx):
		return
	var validates := false
	if _variant == "primary" and _ctx.has_method("action_requires_form_validation"):
		validates = bool(_ctx.action_requires_form_validation(_action))
	if _ctx.has_method("trigger_action"):
		_ctx.trigger_action(_name_label, _action, validates)
