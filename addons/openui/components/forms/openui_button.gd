class_name OpenUIButtonComponent
extends Button
## Styled OpenUI Button with primary/secondary/tertiary variants, destructive mode,
## size presets, streaming disabled guard, and form validation trigger on primary submit.

const _H = preload("res://addons/openui/components/content/openui_ui_helpers.gd")

var _label_text: String = ""
var _action: Variant = null
var _variant: String = "primary"
var _ctx: Variant = null


func _init() -> void:
	size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	pressed.connect(_on_pressed)


func apply_openui_props(props: Dictionary, ctx: Variant) -> void:
	_ctx = ctx
	var theme := _H.get_theme(ctx)
	_label_text = _H.prop_str(props, "label", "")
	_action = props.get("action", null)
	_variant = _H.prop_str(props, "variant", "primary").strip_edges().to_lower()
	if _variant.is_empty():
		_variant = "primary"
	var btn_type := _H.prop_str(props, "type", "normal").strip_edges().to_lower()
	var is_destructive := (btn_type == "destructive")
	var size_token := _H.prop_str(props, "size", "medium").strip_edges().to_lower()

	text = _label_text
	disabled = _H.is_streaming(ctx)
	_H.apply_button_style(self, theme, _variant, is_destructive, size_token, OpenUITheme.RADIUS_M)


func _on_pressed() -> void:
	if _ctx == null or _H.is_streaming(_ctx):
		return
	var validates := false
	if _variant == "primary" and _ctx.has_method("action_requires_form_validation"):
		validates = bool(_ctx.action_requires_form_validation(_action))
	if _ctx.has_method("trigger_action"):
		_ctx.trigger_action(_label_text, _action, validates)
