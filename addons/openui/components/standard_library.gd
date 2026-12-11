class_name OpenUIStandardLibrary
extends RefCounted
## Standard Native Godot 4 Component Library for OpenUI Lang 1.0/1.1.
## Registers 59 components (45 primary + 14 structured sub-components) aligned with
## @openuidev/react-ui's openuiLibrary, with root = "Stack", reactive $binding schemas,
## validation rules, component groups, and native Godot Control factories.

# Layout
const _DataItem = preload("res://addons/openui/components/layout/openui_data_item.gd")
const _Stack = preload("res://addons/openui/components/layout/openui_stack.gd")
const _Card = preload("res://addons/openui/components/layout/openui_card.gd")
const _Tabs = preload("res://addons/openui/components/layout/openui_tabs.gd")
const _Accordion = preload("res://addons/openui/components/layout/openui_accordion.gd")
const _Steps = preload("res://addons/openui/components/layout/openui_steps.gd")
const _Modal = preload("res://addons/openui/components/layout/openui_modal.gd")
const _Separator = preload("res://addons/openui/components/layout/openui_separator.gd")

# Content & Media
const _CardHeader = preload("res://addons/openui/components/content/openui_card_header.gd")
const _InlineHeader = preload("res://addons/openui/components/content/openui_inline_header.gd")
const _TextContent = preload("res://addons/openui/components/content/openui_text_content.gd")
const _MarkDownRenderer = preload("res://addons/openui/components/content/openui_markdown_renderer.gd")
const _Callout = preload("res://addons/openui/components/content/openui_callout.gd")
const _TextCallout = preload("res://addons/openui/components/content/openui_text_callout.gd")
const _CodeBlock = preload("res://addons/openui/components/content/openui_code_block.gd")
const _Tag = preload("res://addons/openui/components/content/openui_tag.gd")
const _TagBlock = preload("res://addons/openui/components/content/openui_tag_block.gd")
const _Metric = preload("res://addons/openui/components/content/openui_metric.gd")
const _Image = preload("res://addons/openui/components/content/openui_image.gd")
const _Icon = preload("res://addons/openui/components/content/openui_icon.gd")

# Buttons & Forms
const _Button = preload("res://addons/openui/components/forms/openui_button.gd")
const _Buttons = preload("res://addons/openui/components/forms/openui_buttons.gd")
const _IconButton = preload("res://addons/openui/components/forms/openui_icon_button.gd")
const _Form = preload("res://addons/openui/components/forms/openui_form.gd")
const _FormControl = preload("res://addons/openui/components/forms/openui_form_control.gd")
const _Label = preload("res://addons/openui/components/forms/openui_label.gd")
const _Input = preload("res://addons/openui/components/forms/openui_input.gd")
const _TextArea = preload("res://addons/openui/components/forms/openui_textarea.gd")
const _Select = preload("res://addons/openui/components/forms/openui_select.gd")
const _Slider = preload("res://addons/openui/components/forms/openui_slider.gd")
const _CheckBoxGroup = preload("res://addons/openui/components/forms/openui_checkbox_group.gd")
const _RadioGroup = preload("res://addons/openui/components/forms/openui_radio_group.gd")
const _SwitchGroup = preload("res://addons/openui/components/forms/openui_switch_group.gd")
const _Chips = preload("res://addons/openui/components/forms/openui_chips.gd")
const _DatePicker = preload("res://addons/openui/components/forms/openui_date_picker.gd")

# Data & Tables
const _Table = preload("res://addons/openui/components/data/openui_table.gd")
const _EntityList = preload("res://addons/openui/components/data/openui_entity_list.gd")
const _ListBlock = preload("res://addons/openui/components/data/openui_list_block.gd")

# Charts
const _Charts = preload("res://addons/openui/components/charts/chart_components.gd")


static func _rules_schema() -> Dictionary:
	return OpenUILibrary.prop_object({
		"required": OpenUILibrary.prop_boolean({ "optional": true }),
		"email": OpenUILibrary.prop_boolean({ "optional": true }),
		"url": OpenUILibrary.prop_boolean({ "optional": true }),
		"numeric": OpenUILibrary.prop_boolean({ "optional": true }),
		"min": OpenUILibrary.prop_number({ "optional": true }),
		"max": OpenUILibrary.prop_number({ "optional": true }),
		"minLength": OpenUILibrary.prop_number({ "optional": true }),
		"maxLength": OpenUILibrary.prop_number({ "optional": true }),
		"pattern": OpenUILibrary.prop_string({ "optional": true }),
	}, [], { "optional": true })


static func _entity_row_schema(opts: Dictionary = {}) -> Dictionary:
	return OpenUILibrary.prop_object({
		"left": OpenUILibrary.prop_string(),
		"right": OpenUILibrary.prop_string(),
		"rightVariant": OpenUILibrary.prop_enum(["text", "number"], { "optional": true, "default": "text" }),
	}, ["left", "right"], opts)


static func _sub_components() -> Array:
	return [
		"TabItem",
		"AccordionItem",
		"StepsItem",
		"SelectItem",
		"CheckBoxItem",
		"RadioItem",
		"SwitchItem",
		"ChipItem",
		"Col",
		"ListItem",
		"Series",
		"Slice",
		"ScatterSeries",
		"Point",
	]


static func _data_item_factory() -> Control:
	return _DataItem.new()


static func create() -> OpenUILibrary:
	var lib := OpenUILibrary.new("Stack", "openui-godot-standard", "1.0.0")
	var sub_comps := _sub_components()
	var rules_prop := _rules_schema()
	var icon_prop_opt := OpenUILibrary.prop_union([
		OpenUILibrary.prop_string(),
		OpenUILibrary.prop_component("Icon"),
	], { "optional": true })
	var icon_prop_req := OpenUILibrary.prop_union([
		OpenUILibrary.prop_string(),
		OpenUILibrary.prop_component("Icon"),
	])

	# ==========================================================================
	# 1. Layout
	# ==========================================================================
	lib.define_component("Stack", {
		"description": 'Flex container. direction: "column" (default) | "row". gap: "none"|"xs"|"s"|"m"|"l"|"xl"|"2xl" (default "m"). Set wrap=true with direction="row" for responsive wrapping grids.',
		"props": {
			"children": OpenUILibrary.prop_children([], { "exclude": sub_comps }),
			"direction": OpenUILibrary.prop_enum(["column", "row"], { "optional": true }),
			"gap": OpenUILibrary.prop_enum(["none", "xs", "s", "m", "l", "xl", "2xl"], { "optional": true }),
			"align": OpenUILibrary.prop_enum(["start", "center", "end", "stretch", "baseline"], { "optional": true }),
			"justify": OpenUILibrary.prop_enum(["start", "center", "end", "between", "around", "evenly"], { "optional": true }),
			"wrap": OpenUILibrary.prop_boolean({ "optional": true }),
		},
		"factory": func() -> Control: return _Stack.new(),
	})

	lib.define_component("Card", {
		"description": 'Styled surface container. variant: "card" (default) | "sunk" | "clear". Accepts all Stack layout parameters and expands evenly inside row Stacks.',
		"props": {
			"children": OpenUILibrary.prop_children([], { "exclude": sub_comps }),
			"variant": OpenUILibrary.prop_enum(["card", "sunk", "clear"], { "optional": true }),
			"direction": OpenUILibrary.prop_enum(["column", "row"], { "optional": true }),
			"gap": OpenUILibrary.prop_enum(["none", "xs", "s", "m", "l", "xl", "2xl"], { "optional": true }),
			"align": OpenUILibrary.prop_enum(["start", "center", "end", "stretch", "baseline"], { "optional": true }),
			"justify": OpenUILibrary.prop_enum(["start", "center", "end", "between", "around", "evenly"], { "optional": true }),
			"wrap": OpenUILibrary.prop_boolean({ "optional": true }),
		},
		"factory": func() -> Control: return _Card.new(),
	})

	lib.define_component("Tabs", {
		"description": "Tabbed container switching between TabItem views.",
		"props": {
			"items": OpenUILibrary.prop_array(OpenUILibrary.prop_component("TabItem")),
		},
		"factory": func() -> Control: return _Tabs.new(),
	})

	lib.define_component("TabItem", {
		"description": "Single tab inside Tabs: unique value id, trigger label, and content component array.",
		"props": {
			"value": OpenUILibrary.prop_string(),
			"trigger": OpenUILibrary.prop_string(),
			"content": OpenUILibrary.prop_children([], { "exclude": sub_comps }),
		},
		"factory": _data_item_factory,
	})

	lib.define_component("Accordion", {
		"description": "Collapsible vertical panels of AccordionItem entries.",
		"props": {
			"items": OpenUILibrary.prop_array(OpenUILibrary.prop_component("AccordionItem")),
		},
		"factory": func() -> Control: return _Accordion.new(),
	})

	lib.define_component("AccordionItem", {
		"description": "Single collapsible section inside Accordion.",
		"props": {
			"value": OpenUILibrary.prop_string(),
			"trigger": OpenUILibrary.prop_string(),
			"content": OpenUILibrary.prop_children([], { "exclude": sub_comps }),
		},
		"factory": _data_item_factory,
	})

	lib.define_component("Steps", {
		"description": "Numbered vertical step-by-step guide.",
		"props": {
			"items": OpenUILibrary.prop_array(OpenUILibrary.prop_component("StepsItem")),
		},
		"factory": func() -> Control: return _Steps.new(),
	})

	lib.define_component("StepsItem", {
		"description": "One numbered step with title and markdown details.",
		"props": {
			"title": OpenUILibrary.prop_string(),
			"details": OpenUILibrary.prop_string(),
		},
		"factory": _data_item_factory,
	})

	lib.define_component("Modal", {
		"description": "Modal dialog. Bind open to a reactive $boolean variable — set true to show; close button or Escape sets it back to false.",
		"props": {
			"title": OpenUILibrary.prop_string(),
			"open": OpenUILibrary.prop_reactive(OpenUILibrary.prop_boolean(), { "optional": true }),
			"children": OpenUILibrary.prop_children([], { "exclude": sub_comps }),
			"size": OpenUILibrary.prop_enum(["sm", "md", "lg"], { "optional": true }),
		},
		"factory": func() -> Control: return _Modal.new(),
	})

	lib.define_component("Separator", {
		"description": "Hairline horizontal or vertical divider between sections.",
		"props": {
			"orientation": OpenUILibrary.prop_enum(["horizontal", "vertical"], { "optional": true }),
			"decorative": OpenUILibrary.prop_boolean({ "optional": true }),
		},
		"factory": func() -> Control: return _Separator.new(),
	})

	# ==========================================================================
	# 2. Content & Media
	# ==========================================================================
	lib.define_component("CardHeader", {
		"description": "Card title and optional muted subtitle.",
		"props": {
			"title": OpenUILibrary.prop_string({ "optional": true }),
			"subtitle": OpenUILibrary.prop_string({ "optional": true }),
		},
		"factory": func() -> Control: return _CardHeader.new(),
	})

	lib.define_component("InlineHeader", {
		"description": "Compact subsection heading with optional description.",
		"props": {
			"heading": OpenUILibrary.prop_string(),
			"description": OpenUILibrary.prop_string({ "optional": true }),
		},
		"factory": func() -> Control: return _InlineHeader.new(),
	})

	lib.define_component("TextContent", {
		"description": 'Text block supporting markdown. Optional size: "small" | "default" | "large" | "small-heavy" | "large-heavy".',
		"props": {
			"text": OpenUILibrary.prop_string(),
			"size": OpenUILibrary.prop_enum(["small", "default", "large", "small-heavy", "large-heavy"], { "optional": true }),
		},
		"factory": func() -> Control: return _TextContent.new(),
	})

	lib.define_component("MarkDownRenderer", {
		"description": 'Renders full markdown content inside an optional surface ("clear"|"card"|"sunk").',
		"props": {
			"textMarkdown": OpenUILibrary.prop_string(),
			"variant": OpenUILibrary.prop_enum(["clear", "card", "sunk"], { "optional": true }),
		},
		"factory": func() -> Control: return _MarkDownRenderer.new(),
	})

	lib.define_component("Callout", {
		"description": 'Semantic banner ("info"|"warning"|"error"|"success"|"neutral") with title, description, and optional reactive $visible toggle.',
		"props": {
			"variant": OpenUILibrary.prop_enum(["info", "warning", "error", "success", "neutral"]),
			"title": OpenUILibrary.prop_string(),
			"description": OpenUILibrary.prop_string(),
			"visible": OpenUILibrary.prop_reactive(OpenUILibrary.prop_boolean(), { "optional": true }),
		},
		"factory": func() -> Control: return _Callout.new(),
	})

	lib.define_component("TextCallout", {
		"description": "Compact left-accented callout for inline notes.",
		"props": {
			"variant": OpenUILibrary.prop_enum(["neutral", "info", "warning", "success", "danger"], { "optional": true }),
			"title": OpenUILibrary.prop_string({ "optional": true }),
			"description": OpenUILibrary.prop_string({ "optional": true }),
		},
		"factory": func() -> Control: return _TextCallout.new(),
	})

	lib.define_component("CodeBlock", {
		"description": "Monospace code block with language badge and Copy button.",
		"props": {
			"language": OpenUILibrary.prop_string(),
			"codeString": OpenUILibrary.prop_string(),
		},
		"factory": func() -> Control: return _CodeBlock.new(),
	})

	lib.define_component("Tag", {
		"description": "Rounded pill tag/badge with optional icon, size, and semantic variant.",
		"props": {
			"text": OpenUILibrary.prop_string(),
			"icon": icon_prop_opt,
			"size": OpenUILibrary.prop_enum(["sm", "md", "lg"], { "optional": true }),
			"variant": OpenUILibrary.prop_enum(["neutral", "info", "success", "warning", "danger", "purple", "pink"], { "optional": true }),
		},
		"factory": func() -> Control: return _Tag.new(),
	})

	lib.define_component("Badge", {
		"description": "Pill badge alias for Tag with optional icon, size, and semantic variant.",
		"props": {
			"text": OpenUILibrary.prop_string(),
			"icon": icon_prop_opt,
			"size": OpenUILibrary.prop_enum(["sm", "md", "lg"], { "optional": true }),
			"variant": OpenUILibrary.prop_enum(["neutral", "info", "success", "warning", "danger", "purple", "pink"], { "optional": true }),
		},
		"factory": func() -> Control: return _Tag.new(),
	})

	lib.define_component("TagBlock", {
		"description": "Wrapping row of Tag pills. Accepts an array of strings or Tag components.",
		"props": {
			"tags": OpenUILibrary.prop_array(OpenUILibrary.prop_union([
				OpenUILibrary.prop_string(),
				OpenUILibrary.prop_component("Tag"),
			])),
			"size": OpenUILibrary.prop_enum(["sm", "md", "lg"], { "optional": true }),
		},
		"factory": func() -> Control: return _TagBlock.new(),
	})

	lib.define_component("Metric", {
		"description": "KPI metric card showing label, prominent value, optional delta change, and up/down/neutral trend pill.",
		"props": {
			"label": OpenUILibrary.prop_string(),
			"value": OpenUILibrary.prop_union([OpenUILibrary.prop_string(), OpenUILibrary.prop_number()]),
			"change": OpenUILibrary.prop_string({ "optional": true }),
			"trend": OpenUILibrary.prop_enum(["up", "down", "neutral"], { "optional": true }),
		},
		"factory": func() -> Control: return _Metric.new(),
	})

	lib.define_component("Image", {
		"description": "Framed image with alt text first and optional URL/res:// source second.",
		"props": {
			"alt": OpenUILibrary.prop_string(),
			"src": OpenUILibrary.prop_string({ "optional": true }),
		},
		"factory": func() -> Control: return _Image.new(),
	})

	lib.define_component("ImageBlock", {
		"description": "Framed image block with URL/res:// source first and optional alt caption second.",
		"props": {
			"src": OpenUILibrary.prop_string(),
			"alt": OpenUILibrary.prop_string({ "optional": true }),
		},
		"factory": func() -> Control: return _Image.new(),
	})

	lib.define_component("Icon", {
		"description": "Compact icon glyph by kebab-case name (e.g. check, plus, search, settings).",
		"props": {
			"name": OpenUILibrary.prop_string(),
			"size": OpenUILibrary.prop_number({ "optional": true }),
		},
		"factory": func() -> Control: return _Icon.new(),
	})

	# ==========================================================================
	# 3. Buttons & Actions
	# ==========================================================================
	lib.define_component("Button", {
		"description": "Interactive button triggering an OpenUI ActionExpression on click.",
		"props": {
			"label": OpenUILibrary.prop_string(),
			"action": OpenUILibrary.prop_action({ "optional": true }),
			"variant": OpenUILibrary.prop_enum(["primary", "secondary", "tertiary"], { "optional": true }),
			"type": OpenUILibrary.prop_enum(["normal", "destructive"], { "optional": true }),
			"size": OpenUILibrary.prop_enum(["extra-small", "small", "medium", "large"], { "optional": true }),
		},
		"factory": func() -> Control: return _Button.new(),
	})

	lib.define_component("Buttons", {
		"description": 'Group of Button components laid out in a "row" (default) or "column".',
		"props": {
			"buttons": OpenUILibrary.prop_array(OpenUILibrary.prop_component("Button")),
			"direction": OpenUILibrary.prop_enum(["row", "column"], { "optional": true }),
		},
		"factory": func() -> Control: return _Buttons.new(),
	})

	lib.define_component("IconButton", {
		"description": "Square or circular icon-only button with accessible name/tooltip and action.",
		"props": {
			"name": OpenUILibrary.prop_string(),
			"icon": icon_prop_req,
			"action": OpenUILibrary.prop_action({ "optional": true }),
			"variant": OpenUILibrary.prop_enum(["primary", "secondary", "tertiary"], { "optional": true }),
			"size": OpenUILibrary.prop_enum(["extra-small", "small", "medium", "large"], { "optional": true }),
			"shape": OpenUILibrary.prop_enum(["square", "circle"], { "optional": true }),
		},
		"factory": func() -> Control: return _IconButton.new(),
	})

	# ==========================================================================
	# 4. Forms & Inputs
	# ==========================================================================
	lib.define_component("Form", {
		"description": "Form container managing validation scope for FormControl fields and explicit Buttons.",
		"props": {
			"name": OpenUILibrary.prop_string(),
			"buttons": OpenUILibrary.prop_union([
				OpenUILibrary.prop_component("Buttons"),
				OpenUILibrary.prop_array(OpenUILibrary.prop_component("Button")),
			]),
			"fields": OpenUILibrary.prop_array(OpenUILibrary.prop_component("FormControl"), { "optional": true, "default": [] }),
		},
		"factory": func() -> Control: return _Form.new(),
	})

	lib.define_component("FormControl", {
		"description": "Labeled form field wrapper displaying required indicator, input control, and validation error or hint.",
		"props": {
			"label": OpenUILibrary.prop_string(),
			"input": OpenUILibrary.prop_union([
				OpenUILibrary.prop_component("Input"),
				OpenUILibrary.prop_component("TextArea"),
				OpenUILibrary.prop_component("Select"),
				OpenUILibrary.prop_component("DatePicker"),
				OpenUILibrary.prop_component("Slider"),
				OpenUILibrary.prop_component("CheckBoxGroup"),
				OpenUILibrary.prop_component("RadioGroup"),
				OpenUILibrary.prop_component("SwitchGroup"),
				OpenUILibrary.prop_component("Chips"),
			]),
			"hint": OpenUILibrary.prop_string({ "optional": true }),
		},
		"factory": func() -> Control: return _FormControl.new(),
	})

	lib.define_component("Label", {
		"description": "Form field text label.",
		"props": {
			"text": OpenUILibrary.prop_string(),
		},
		"factory": func() -> Control: return _Label.new(),
	})

	lib.define_component("Input", {
		"description": "Single-line text input supporting reactive $value binding and structured validation rules.",
		"props": {
			"name": OpenUILibrary.prop_string(),
			"placeholder": OpenUILibrary.prop_string({ "optional": true }),
			"type": OpenUILibrary.prop_enum(["text", "email", "password", "number", "url"], { "optional": true }),
			"rules": rules_prop,
			"value": OpenUILibrary.prop_reactive(OpenUILibrary.prop_string(), { "optional": true }),
		},
		"factory": func() -> Control: return _Input.new(),
	})

	lib.define_component("TextArea", {
		"description": "Multi-line text input supporting rows, validation rules, and reactive $value binding.",
		"props": {
			"name": OpenUILibrary.prop_string(),
			"placeholder": OpenUILibrary.prop_string({ "optional": true }),
			"rows": OpenUILibrary.prop_number({ "optional": true }),
			"rules": rules_prop,
			"value": OpenUILibrary.prop_reactive(OpenUILibrary.prop_string(), { "optional": true }),
		},
		"factory": func() -> Control: return _TextArea.new(),
	})

	lib.define_component("Select", {
		"description": "Dropdown selector backed by SelectItem options and optional reactive $value binding.",
		"props": {
			"name": OpenUILibrary.prop_string(),
			"items": OpenUILibrary.prop_array(OpenUILibrary.prop_component("SelectItem")),
			"placeholder": OpenUILibrary.prop_string({ "optional": true }),
			"rules": rules_prop,
			"value": OpenUILibrary.prop_reactive(OpenUILibrary.prop_string(), { "optional": true }),
			"size": OpenUILibrary.prop_enum(["small", "medium", "large"], { "optional": true }),
		},
		"factory": func() -> Control: return _Select.new(),
	})

	lib.define_component("SelectItem", {
		"description": "Option entry for Select.",
		"props": {
			"value": OpenUILibrary.prop_string(),
			"label": OpenUILibrary.prop_string(),
		},
		"factory": _data_item_factory,
	})

	lib.define_component("Slider", {
		"description": "Numeric slider supporting continuous and discrete stepped modes with live value readout.",
		"props": {
			"name": OpenUILibrary.prop_string(),
			"variant": OpenUILibrary.prop_enum(["continuous", "discrete"], { "optional": true }),
			"min": OpenUILibrary.prop_number({ "optional": true }),
			"max": OpenUILibrary.prop_number({ "optional": true }),
			"step": OpenUILibrary.prop_number({ "optional": true }),
			"defaultValue": OpenUILibrary.prop_reactive(
				OpenUILibrary.prop_union([OpenUILibrary.prop_number(), OpenUILibrary.prop_array(OpenUILibrary.prop_number())]),
				{ "optional": true }
			),
			"label": OpenUILibrary.prop_string({ "optional": true }),
			"rules": rules_prop,
			"value": OpenUILibrary.prop_reactive(
				OpenUILibrary.prop_union([OpenUILibrary.prop_array(OpenUILibrary.prop_number()), OpenUILibrary.prop_number()]),
				{ "optional": true }
			),
		},
		"factory": func() -> Control: return _Slider.new(),
	})

	lib.define_component("CheckBoxGroup", {
		"description": "Multi-select checkbox group storing a { [itemName]: boolean } map.",
		"props": {
			"name": OpenUILibrary.prop_string(),
			"items": OpenUILibrary.prop_array(OpenUILibrary.prop_component("CheckBoxItem")),
			"rules": rules_prop,
			"value": OpenUILibrary.prop_reactive(OpenUILibrary.prop_object(), { "optional": true }),
		},
		"factory": func() -> Control: return _CheckBoxGroup.new(),
	})

	lib.define_component("CheckBoxItem", {
		"description": "One checkbox option inside CheckBoxGroup.",
		"props": {
			"label": OpenUILibrary.prop_string(),
			"description": OpenUILibrary.prop_string({ "optional": true }),
			"name": OpenUILibrary.prop_string(),
			"defaultChecked": OpenUILibrary.prop_boolean({ "optional": true }),
		},
		"factory": _data_item_factory,
	})

	lib.define_component("RadioGroup", {
		"description": "Exclusive single-choice radio group storing the selected option value.",
		"props": {
			"name": OpenUILibrary.prop_string(),
			"items": OpenUILibrary.prop_array(OpenUILibrary.prop_component("RadioItem")),
			"defaultValue": OpenUILibrary.prop_string({ "optional": true }),
			"rules": rules_prop,
			"value": OpenUILibrary.prop_reactive(OpenUILibrary.prop_string(), { "optional": true }),
		},
		"factory": func() -> Control: return _RadioGroup.new(),
	})

	lib.define_component("RadioItem", {
		"description": "One radio option inside RadioGroup.",
		"props": {
			"label": OpenUILibrary.prop_string(),
			"description": OpenUILibrary.prop_string({ "optional": true }),
			"value": OpenUILibrary.prop_string(),
		},
		"factory": _data_item_factory,
	})

	lib.define_component("SwitchGroup", {
		"description": "Vertical group of toggle switches storing a { [itemName]: boolean } map.",
		"props": {
			"name": OpenUILibrary.prop_string(),
			"items": OpenUILibrary.prop_array(OpenUILibrary.prop_component("SwitchItem")),
			"variant": OpenUILibrary.prop_enum(["clear", "card", "sunk"], { "optional": true }),
			"value": OpenUILibrary.prop_reactive(OpenUILibrary.prop_object(), { "optional": true }),
		},
		"factory": func() -> Control: return _SwitchGroup.new(),
	})

	lib.define_component("SwitchItem", {
		"description": "One toggle row inside SwitchGroup.",
		"props": {
			"label": OpenUILibrary.prop_string({ "optional": true }),
			"description": OpenUILibrary.prop_string({ "optional": true }),
			"name": OpenUILibrary.prop_string(),
			"defaultChecked": OpenUILibrary.prop_boolean({ "optional": true }),
		},
		"factory": _data_item_factory,
	})

	lib.define_component("Chips", {
		"description": 'Selectable pill chips ("single" | "multiple").',
		"props": {
			"name": OpenUILibrary.prop_string(),
			"type": OpenUILibrary.prop_enum(["single", "multiple"], { "optional": true, "default": "multiple" }),
			"items": OpenUILibrary.prop_array(OpenUILibrary.prop_component("ChipItem"), { "optional": true, "default": [] }),
			"rules": rules_prop,
			"defaultValue": OpenUILibrary.prop_union([
				OpenUILibrary.prop_string(),
				OpenUILibrary.prop_array(OpenUILibrary.prop_string()),
			], { "optional": true }),
			"value": OpenUILibrary.prop_reactive(
				OpenUILibrary.prop_union([
					OpenUILibrary.prop_string(),
					OpenUILibrary.prop_array(OpenUILibrary.prop_string()),
				]),
				{ "optional": true }
			),
		},
		"factory": func() -> Control: return _Chips.new(),
	})

	lib.define_component("ChipItem", {
		"description": "One selectable chip inside Chips.",
		"props": {
			"value": OpenUILibrary.prop_string(),
			"label": OpenUILibrary.prop_string(),
			"icon": icon_prop_opt,
			"disabled": OpenUILibrary.prop_boolean({ "optional": true }),
		},
		"factory": _data_item_factory,
	})

	lib.define_component("DatePicker", {
		"description": 'ISO YYYY-MM-DD date picker supporting "single" or "range" mode with quick-pick pills.',
		"props": {
			"name": OpenUILibrary.prop_string(),
			"mode": OpenUILibrary.prop_enum(["single", "range"], { "optional": true }),
			"rules": rules_prop,
			"value": OpenUILibrary.prop_reactive(OpenUILibrary.prop_string(), { "optional": true }),
		},
		"factory": func() -> Control: return _DatePicker.new(),
	})

	# ==========================================================================
	# 5. Data & Tables
	# ==========================================================================
	lib.define_component("Table", {
		"description": "Column-oriented sortable, paginated data table. Supports scalar cells and @Each component cells (Tag, Button).",
		"props": {
			"columns": OpenUILibrary.prop_array(OpenUILibrary.prop_component("Col")),
		},
		"factory": func() -> Control: return _Table.new(),
	})

	lib.define_component("Col", {
		"description": "Table column with header label, row data array (scalars or components via @Each), and optional type hint.",
		"props": {
			"label": OpenUILibrary.prop_string(),
			"data": OpenUILibrary.prop_any(),
			"type": OpenUILibrary.prop_enum(["string", "number", "action"], { "optional": true }),
		},
		"factory": _data_item_factory,
	})

	lib.define_component("EntityList", {
		"description": "Two-column key/value list with optional header and footer rows.",
		"props": {
			"rows": OpenUILibrary.prop_array(_entity_row_schema()),
			"size": OpenUILibrary.prop_enum(["default", "small"], { "optional": true, "default": "default" }),
			"header": _entity_row_schema({ "optional": true }),
			"footer": _entity_row_schema({ "optional": true }),
		},
		"factory": func() -> Control: return _EntityList.new(),
	})

	lib.define_component("ListBlock", {
		"description": 'Vertical list of ListItem entries with "number" or "image" indicators and optional clickable actions.',
		"props": {
			"items": OpenUILibrary.prop_array(OpenUILibrary.prop_component("ListItem")),
			"variant": OpenUILibrary.prop_enum(["number", "image"], { "optional": true }),
			"size": OpenUILibrary.prop_enum(["default", "small"], { "optional": true }),
		},
		"factory": func() -> Control: return _ListBlock.new(),
	})

	lib.define_component("ListItem", {
		"description": "Item row inside ListBlock with title, optional subtitle, image, actionLabel, and clickable action.",
		"props": {
			"title": OpenUILibrary.prop_string(),
			"subtitle": OpenUILibrary.prop_string({ "optional": true }),
			"image": OpenUILibrary.prop_object({
				"src": OpenUILibrary.prop_string(),
				"alt": OpenUILibrary.prop_string({ "optional": true }),
			}, ["src"], { "optional": true }),
			"actionLabel": OpenUILibrary.prop_string({ "optional": true }),
			"action": OpenUILibrary.prop_action({ "optional": true }),
		},
		"factory": _data_item_factory,
	})

	# ==========================================================================
	# 6. Charts
	# ==========================================================================
	lib.define_component("BarChart", {
		"description": "Vertical grouped or stacked bar chart comparing series across category labels.",
		"props": {
			"labels": OpenUILibrary.prop_array(OpenUILibrary.prop_string()),
			"series": OpenUILibrary.prop_array(OpenUILibrary.prop_component("Series")),
			"variant": OpenUILibrary.prop_enum(["grouped", "stacked"], { "optional": true }),
			"xLabel": OpenUILibrary.prop_string({ "optional": true }),
			"yLabel": OpenUILibrary.prop_string({ "optional": true }),
			"height": OpenUILibrary.prop_number({ "optional": true }),
		},
		"factory": _Charts.create_bar_chart,
	})

	lib.define_component("HorizontalBarChart", {
		"description": "Horizontal grouped or stacked bar chart; ideal for long category labels or ranked lists.",
		"props": {
			"labels": OpenUILibrary.prop_array(OpenUILibrary.prop_string()),
			"series": OpenUILibrary.prop_array(OpenUILibrary.prop_component("Series")),
			"variant": OpenUILibrary.prop_enum(["grouped", "stacked"], { "optional": true }),
			"xLabel": OpenUILibrary.prop_string({ "optional": true }),
			"yLabel": OpenUILibrary.prop_string({ "optional": true }),
			"height": OpenUILibrary.prop_number({ "optional": true }),
		},
		"factory": _Charts.create_horizontal_bar_chart,
	})

	lib.define_component("LineChart", {
		"description": 'Line chart over category labels supporting "linear" | "natural" | "step" curves.',
		"props": {
			"labels": OpenUILibrary.prop_array(OpenUILibrary.prop_string()),
			"series": OpenUILibrary.prop_array(OpenUILibrary.prop_component("Series")),
			"variant": OpenUILibrary.prop_enum(["linear", "natural", "step"], { "optional": true }),
			"xLabel": OpenUILibrary.prop_string({ "optional": true }),
			"yLabel": OpenUILibrary.prop_string({ "optional": true }),
			"height": OpenUILibrary.prop_number({ "optional": true }),
		},
		"factory": _Charts.create_line_chart,
	})

	lib.define_component("AreaChart", {
		"description": "Filled area line chart for cumulative trends or volume over time.",
		"props": {
			"labels": OpenUILibrary.prop_array(OpenUILibrary.prop_string()),
			"series": OpenUILibrary.prop_array(OpenUILibrary.prop_component("Series")),
			"variant": OpenUILibrary.prop_enum(["linear", "natural", "step"], { "optional": true }),
			"xLabel": OpenUILibrary.prop_string({ "optional": true }),
			"yLabel": OpenUILibrary.prop_string({ "optional": true }),
			"height": OpenUILibrary.prop_number({ "optional": true }),
		},
		"factory": _Charts.create_area_chart,
	})

	lib.define_component("PieChart", {
		"description": 'Pie or donut chart. Pass plucked arrays PieChart(labels, values, "donut") or Slice array PieChart([Slice("A", 60)], "donut").',
		"props": {
			"labels": OpenUILibrary.prop_union([
				OpenUILibrary.prop_array(OpenUILibrary.prop_string()),
				OpenUILibrary.prop_array(OpenUILibrary.prop_component("Slice")),
			]),
			"values": OpenUILibrary.prop_union([
				OpenUILibrary.prop_array(OpenUILibrary.prop_number()),
				OpenUILibrary.prop_enum(["pie", "donut"]),
			], { "optional": true }),
			"variant": OpenUILibrary.prop_enum(["pie", "donut"], { "optional": true }),
			"appearance": OpenUILibrary.prop_enum(["circular", "semiCircular"], { "optional": true }),
			"height": OpenUILibrary.prop_number({ "optional": true }),
		},
		"factory": _Charts.create_pie_chart,
	})

	lib.define_component("ScatterChart", {
		"description": "X/Y scatter & bubble chart with optional Z bubble sizing.",
		"props": {
			"datasets": OpenUILibrary.prop_array(OpenUILibrary.prop_component("ScatterSeries")),
			"xLabel": OpenUILibrary.prop_string({ "optional": true }),
			"yLabel": OpenUILibrary.prop_string({ "optional": true }),
			"height": OpenUILibrary.prop_number({ "optional": true }),
		},
		"factory": _Charts.create_scatter_chart,
	})

	lib.define_component("Series", {
		"description": "One 2D chart data series with category name and numeric values array (null allowed for gaps).",
		"props": {
			"category": OpenUILibrary.prop_string(),
			"values": OpenUILibrary.prop_array(OpenUILibrary.prop_number()),
		},
		"factory": _data_item_factory,
	})

	lib.define_component("Slice", {
		"description": "One PieChart slice with category label and positive numeric value.",
		"props": {
			"category": OpenUILibrary.prop_string(),
			"value": OpenUILibrary.prop_number(),
		},
		"factory": _data_item_factory,
	})

	lib.define_component("ScatterSeries", {
		"description": "Named dataset of Point items for ScatterChart.",
		"props": {
			"name": OpenUILibrary.prop_string(),
			"points": OpenUILibrary.prop_array(OpenUILibrary.prop_component("Point")),
		},
		"factory": _data_item_factory,
	})

	lib.define_component("Point", {
		"description": "Data point with x, y coordinates and optional z bubble radius value.",
		"props": {
			"x": OpenUILibrary.prop_number(),
			"y": OpenUILibrary.prop_number(),
			"z": OpenUILibrary.prop_number({ "optional": true }),
		},
		"factory": _data_item_factory,
	})

	# ==========================================================================
	# Component Groups (for System Prompt Generation)
	# ==========================================================================
	lib.add_group("Layout", [
		"Stack", "Card", "Tabs", "TabItem", "Accordion", "AccordionItem",
		"Steps", "StepsItem", "Modal", "Separator",
	], [
		'- Use Stack([children], "row", "m") for side-by-side KPIs or controls; add wrap=true for grids.',
		'- Modal("Title", $showModal, [content]) — $showModal is a reactive boolean; close button / Escape sets it false.',
		"- Tabs switches views without needing a $variable.",
	])

	lib.add_group("Content & Media", [
		"CardHeader", "InlineHeader", "TextContent", "MarkDownRenderer",
		"Callout", "TextCallout", "CodeBlock", "Tag", "Badge", "TagBlock",
		"Metric", "Image", "ImageBlock", "Icon",
	], [
		'- Use Metric("Label", "$284K", "+18.4%", "up") inside row Stacks for clean KPI strips.',
		'- Callout("success", "Saved", "Done.", $showToast) auto-dismisses when bound to a $boolean.',
		"- Note argument order: Image(alt, src?) vs ImageBlock(src, alt?).",
	])

	lib.add_group("Buttons & Actions", [
		"Button", "Buttons", "IconButton",
	], [
		'- Primary buttons inside a Form automatically validate required fields before executing @ToAssistant / @Run actions.',
		'- Combine steps with Action([@Run(mut), @Run(q), @Reset($input)]).',
	])

	lib.add_group("Forms & Inputs", [
		"Form", "FormControl", "Label", "Input", "TextArea",
		"Select", "SelectItem", "Slider",
		"CheckBoxGroup", "CheckBoxItem", "RadioGroup", "RadioItem",
		"SwitchGroup", "SwitchItem", "Chips", "ChipItem", "DatePicker",
	], [
		"- Define each FormControl as its own top-level reference for smooth progressive streaming.",
		"- Always pass a Buttons(...) reference as the 2nd argument to Form(name, buttons, fields).",
		"- Validation rules object supports: required, email, url, numeric, min, max, minLength, maxLength, pattern.",
	])

	lib.add_group("Data & Tables", [
		"Table", "Col", "EntityList", "ListBlock", "ListItem",
	], [
		'- Table is column-oriented: Table([Col("Name", rows.name), Col("Total", rows.total, "number")]).',
		'- Styled or interactive cells: Col("Status", @Each(rows, "r", Tag(r.status, null, "sm", r.status == "open" ? "success" : "danger"))).',
	])

	lib.add_group("Charts", [
		"BarChart", "HorizontalBarChart", "LineChart", "AreaChart",
		"PieChart", "ScatterChart", "Series", "Slice", "ScatterSeries", "Point",
	], [
		'- 2D charts take category labels + Series array: LineChart(labels, [Series("Revenue", values)], "natural", "Month", "$K").',
		'- PieChart takes plucked arrays PieChart(labels, values, "donut") or Slice items.',
	])

	return lib
