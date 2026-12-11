class_name OpenUICardComponent
extends PanelContainer
## Styled OpenUI Card container ("card" | "sunk" | "clear") with hairline border,
## rounded corners (RADIUS_XL), 16px padding, and an inner Stack layout.

const _H = preload("res://addons/openui/components/content/openui_ui_helpers.gd")
const _StackComp = preload("res://addons/openui/components/layout/openui_stack.gd")

var _stack: _StackComp = null


func _init() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	set_meta("openui_flex_grow", true)
	_stack = _StackComp.new()
	_stack.name = "CardStack"
	add_child(_stack)


func apply_openui_props(props: Dictionary, ctx: Variant) -> void:
	var theme := _H.get_theme(ctx)
	var variant := _H.prop_str(props, "variant", "card").strip_edges().to_lower()
	if variant.is_empty():
		variant = "card"

	var sb := theme.make_panel(variant, OpenUITheme.RADIUS_XL, 1)
	if variant == "clear":
		sb.content_margin_left = 0
		sb.content_margin_right = 0
		sb.content_margin_top = 0
		sb.content_margin_bottom = 0
	add_theme_stylebox_override("panel", sb)

	var stack_props := {
		"children": props.get("children", []),
		"direction": props.get("direction", "column"),
		"gap": props.get("gap", "m"),
		"align": props.get("align", "stretch"),
		"justify": props.get("justify", "start"),
		"wrap": props.get("wrap", false),
	}
	_stack.apply_openui_props(stack_props, ctx)
