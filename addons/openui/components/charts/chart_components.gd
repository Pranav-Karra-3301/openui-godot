class_name OpenUIChartComponents
extends RefCounted
## Thin OpenUI component wrappers around standalone native _draw() chart widgets:
## BarChart, HorizontalBarChart, LineChart, AreaChart, PieChart, ScatterChart,
## RadarChart, RadialChart, and SingleStackedBarChart.

const _H = preload("res://addons/openui/components/content/openui_ui_helpers.gd")
const _RadarWidget = preload("res://addons/openui/components/charts/openui_radar_chart.gd")
const _RadialWidget = preload("res://addons/openui/components/charts/openui_radial_chart.gd")
const _SingleStackedBarWidget = preload("res://addons/openui/components/charts/openui_single_stacked_bar_chart.gd")

# ------------------------------------------------------------------------------
# Shared Data Extractors (ElementNode or Dictionary)
# ------------------------------------------------------------------------------

static func _extract_series(raw_series: Variant) -> Array:
	var out: Array = []
	for item in _H.as_array(raw_series):
		var p := _H.extract_props(item)
		if p.is_empty():
			continue
		var cat := _H.prop_str(p, "category", _H.prop_str(p, "name", ""))
		var vals := _H.as_array(p.get("values", p.get("data", [])))
		out.append({
			"category": cat,
			"values": vals,
		})
	return out


static func _extract_scatter_datasets(raw_datasets: Variant) -> Array:
	var out: Array = []
	for ds_item in _H.as_array(raw_datasets):
		var dp := _H.extract_props(ds_item)
		if dp.is_empty():
			continue
		var ds_name := _H.prop_str(dp, "name", _H.prop_str(dp, "category", ""))
		var pts_out: Array = []
		for pt_item in _H.as_array(dp.get("points", dp.get("data", []))):
			if pt_item is OpenUITypes.ElementNode or typeof(pt_item) == TYPE_DICTIONARY:
				var pp := _H.extract_props(pt_item)
				var pt_d: Dictionary = {
					"x": pp.get("x", null),
					"y": pp.get("y", null),
				}
				if pp.has("z") and pp["z"] != null:
					pt_d["z"] = pp["z"]
				if pp.has("label") and pp["label"] != null:
					pt_d["label"] = str(pp["label"])
				pts_out.append(pt_d)
			elif typeof(pt_item) == TYPE_ARRAY:
				pts_out.append(pt_item)
		out.append({
			"name": ds_name,
			"points": pts_out,
		})
	return out


static func _extract_labels_and_values_for_pie(props: Dictionary) -> Dictionary:
	var raw_arg0: Variant = props.get("labels", [])
	var raw_arg1: Variant = props.get("values", null)
	var variant := _H.prop_str(props, "variant", "")
	var appearance := _H.prop_str(props, "appearance", "circular")
	var height_val: Variant = props.get("height", null)

	var labels_out: Array = []
	var values_out: Array = []

	var arr0 := _H.as_array(raw_arg0)
	var is_slice_array := false
	if not arr0.is_empty():
		var first: Variant = arr0[0]
		if first is OpenUITypes.ElementNode or typeof(first) == TYPE_DICTIONARY:
			is_slice_array = true

	if is_slice_array:
		# Legacy form: PieChart([Slice("Enterprise", 54), ...], "donut", "circular", 240)
		for item in arr0:
			var sp := _H.extract_props(item)
			if sp.is_empty():
				continue
			labels_out.append(_H.prop_str(sp, "category", _H.prop_str(sp, "label", "")))
			values_out.append(sp.get("value", 0))
		if variant.is_empty() and typeof(raw_arg1) == TYPE_STRING:
			variant = (raw_arg1 as String).strip_edges()
	else:
		for lbl in arr0:
			labels_out.append(_H.format_scalar(lbl))
		if typeof(raw_arg1) == TYPE_ARRAY:
			values_out = raw_arg1 as Array

	if variant.is_empty():
		variant = "pie"
	return {
		"labels": labels_out,
		"values": values_out,
		"variant": variant,
		"appearance": appearance,
		"height": height_val,
	}


static func _extract_labels_and_values_generic(props: Dictionary) -> Dictionary:
	## Supports BOTH plucked arrays `(labels, values)` AND legacy `(Slice[])` arrays
	## (matching PieChart), plus optional `slices` / `data` fallback keys and positional height.
	var raw_arg0: Variant = props.get("labels", null)
	if raw_arg0 == null:
		raw_arg0 = props.get("slices", props.get("data", []))
	var raw_arg1: Variant = props.get("values", null)
	var height_val: Variant = props.get("height", null)

	var labels_out: Array = []
	var values_out: Array = []

	var arr0 := _H.as_array(raw_arg0)
	var is_slice_array := false
	if not arr0.is_empty():
		var first: Variant = arr0[0]
		if first is OpenUITypes.ElementNode or typeof(first) == TYPE_DICTIONARY:
			is_slice_array = true

	if is_slice_array:
		for item in arr0:
			var sp := _H.extract_props(item)
			if sp.is_empty():
				continue
			labels_out.append(_H.prop_str(sp, "category", _H.prop_str(sp, "label", _H.prop_str(sp, "name", ""))))
			values_out.append(sp.get("value", 0))
		if height_val == null and (typeof(raw_arg1) == TYPE_INT or typeof(raw_arg1) == TYPE_FLOAT):
			height_val = raw_arg1
	else:
		for lbl in arr0:
			labels_out.append(_H.format_scalar(lbl))
		if typeof(raw_arg1) == TYPE_ARRAY:
			values_out = raw_arg1 as Array

	return {
		"labels": labels_out,
		"values": values_out,
		"height": height_val,
	}


# ------------------------------------------------------------------------------
# Component Wrapper Controls
# ------------------------------------------------------------------------------

class BarChartComponent extends MarginContainer:
	var _widget: OpenUIBarChartWidget = null
	var _horizontal: bool = false

	func _init(p_horizontal: bool = false) -> void:
		_horizontal = p_horizontal
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		set_meta("openui_flex_grow", true)
		add_theme_constant_override("margin_left", 0)
		add_theme_constant_override("margin_right", 0)
		add_theme_constant_override("margin_top", 0)
		add_theme_constant_override("margin_bottom", 0)
		_widget = OpenUIBarChartWidget.new()
		_widget.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		add_child(_widget)

	func apply_openui_props(props: Dictionary, ctx: Variant) -> void:
		var theme := _H.get_theme(ctx)
		var labels := _H.as_array(props.get("labels", []))
		var series := OpenUIChartComponents._extract_series(props.get("series", []))
		var opts: Dictionary = {
			"variant": _H.prop_str(props, "variant", "grouped"),
			"horizontal": _horizontal,
			"x_label": _H.prop_str(props, "xLabel", ""),
			"y_label": _H.prop_str(props, "yLabel", ""),
		}
		if props.has("height") and props["height"] != null:
			opts["height"] = _H.prop_float(props, "height", 260.0)
		_widget.configure(labels, series, opts, theme)


class LineChartComponent extends MarginContainer:
	var _widget: OpenUILineChartWidget = null
	var _filled: bool = false

	func _init(p_filled: bool = false) -> void:
		_filled = p_filled
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		set_meta("openui_flex_grow", true)
		add_theme_constant_override("margin_left", 0)
		add_theme_constant_override("margin_right", 0)
		add_theme_constant_override("margin_top", 0)
		add_theme_constant_override("margin_bottom", 0)
		_widget = OpenUILineChartWidget.new()
		_widget.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		add_child(_widget)

	func apply_openui_props(props: Dictionary, ctx: Variant) -> void:
		var theme := _H.get_theme(ctx)
		var labels := _H.as_array(props.get("labels", []))
		var series := OpenUIChartComponents._extract_series(props.get("series", []))
		var opts: Dictionary = {
			"variant": _H.prop_str(props, "variant", "natural" if _filled else "linear"),
			"filled": _filled,
			"x_label": _H.prop_str(props, "xLabel", ""),
			"y_label": _H.prop_str(props, "yLabel", ""),
		}
		if props.has("height") and props["height"] != null:
			opts["height"] = _H.prop_float(props, "height", 260.0)
		_widget.configure(labels, series, opts, theme)


class PieChartComponent extends MarginContainer:
	var _widget: OpenUIPieChartWidget = null

	func _init() -> void:
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		set_meta("openui_flex_grow", true)
		add_theme_constant_override("margin_left", 0)
		add_theme_constant_override("margin_right", 0)
		add_theme_constant_override("margin_top", 0)
		add_theme_constant_override("margin_bottom", 0)
		_widget = OpenUIPieChartWidget.new()
		_widget.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		add_child(_widget)

	func apply_openui_props(props: Dictionary, ctx: Variant) -> void:
		var theme := _H.get_theme(ctx)
		var parsed := OpenUIChartComponents._extract_labels_and_values_for_pie(props)
		var opts: Dictionary = {
			"variant": str(parsed["variant"]),
			"appearance": str(parsed["appearance"]),
		}
		if parsed["height"] != null:
			opts["height"] = _H.prop_float(props, "height", 260.0)
		_widget.configure(parsed["labels"] as Array, parsed["values"] as Array, opts, theme)


class ScatterChartComponent extends MarginContainer:
	var _widget: OpenUIScatterChartWidget = null

	func _init() -> void:
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		set_meta("openui_flex_grow", true)
		add_theme_constant_override("margin_left", 0)
		add_theme_constant_override("margin_right", 0)
		add_theme_constant_override("margin_top", 0)
		add_theme_constant_override("margin_bottom", 0)
		_widget = OpenUIScatterChartWidget.new()
		_widget.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		add_child(_widget)

	func apply_openui_props(props: Dictionary, ctx: Variant) -> void:
		var theme := _H.get_theme(ctx)
		var datasets := OpenUIChartComponents._extract_scatter_datasets(props.get("datasets", []))
		var opts: Dictionary = {
			"x_label": _H.prop_str(props, "xLabel", ""),
			"y_label": _H.prop_str(props, "yLabel", ""),
		}
		if props.has("height") and props["height"] != null:
			opts["height"] = _H.prop_float(props, "height", 260.0)
		_widget.configure(datasets, opts, theme)


class OpenUIRadarChartComponent extends MarginContainer:
	var _widget: _RadarWidget = null

	func _init() -> void:
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		set_meta("openui_flex_grow", true)
		add_theme_constant_override("margin_left", 0)
		add_theme_constant_override("margin_right", 0)
		add_theme_constant_override("margin_top", 0)
		add_theme_constant_override("margin_bottom", 0)
		_widget = _RadarWidget.new()
		_widget.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		add_child(_widget)

	func apply_openui_props(props: Dictionary, ctx: Variant) -> void:
		var theme := _H.get_theme(ctx)
		var labels := _H.as_array(props.get("labels", []))
		var series := OpenUIChartComponents._extract_series(props.get("series", []))
		var opts: Dictionary = {}
		if props.has("height") and props["height"] != null:
			opts["height"] = _H.prop_float(props, "height", 260.0)
		if props.has("rings") and props["rings"] != null:
			opts["rings"] = _H.prop_int(props, "rings", 5)
		elif props.has("levels") and props["levels"] != null:
			opts["rings"] = _H.prop_int(props, "levels", 5)
		if props.has("max") and props["max"] != null:
			opts["max"] = _H.prop_float(props, "max", 0.0)
		elif props.has("maxValue") and props["maxValue"] != null:
			opts["max"] = _H.prop_float(props, "maxValue", 0.0)
		if props.has("showDots") and props["showDots"] != null:
			opts["show_dots"] = _H.prop_bool(props, "showDots", true)
		if props.has("fillAlpha") and props["fillAlpha"] != null:
			opts["fill_alpha"] = _H.prop_float(props, "fillAlpha", 0.22)
		_widget.configure(labels, series, opts, theme)


class OpenUIRadialChartComponent extends MarginContainer:
	var _widget: _RadialWidget = null

	func _init() -> void:
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		set_meta("openui_flex_grow", true)
		add_theme_constant_override("margin_left", 0)
		add_theme_constant_override("margin_right", 0)
		add_theme_constant_override("margin_top", 0)
		add_theme_constant_override("margin_bottom", 0)
		_widget = _RadialWidget.new()
		_widget.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		add_child(_widget)

	func apply_openui_props(props: Dictionary, ctx: Variant) -> void:
		var theme := _H.get_theme(ctx)
		var parsed := OpenUIChartComponents._extract_labels_and_values_generic(props)
		var opts: Dictionary = {}
		if parsed["height"] != null:
			var h_num := _H.prop_float({"height": parsed["height"]}, "height", 0.0)
			if h_num > 0.0:
				opts["height"] = h_num
		if props.has("max") and props["max"] != null:
			opts["max"] = _H.prop_float(props, "max", 0.0)
		elif props.has("maxValue") and props["maxValue"] != null:
			opts["max"] = _H.prop_float(props, "maxValue", 0.0)
		_widget.configure(parsed["labels"] as Array, parsed["values"] as Array, opts, theme)


class OpenUISingleStackedBarChartComponent extends MarginContainer:
	var _widget: _SingleStackedBarWidget = null

	func _init() -> void:
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		set_meta("openui_flex_grow", true)
		add_theme_constant_override("margin_left", 0)
		add_theme_constant_override("margin_right", 0)
		add_theme_constant_override("margin_top", 0)
		add_theme_constant_override("margin_bottom", 0)
		_widget = _SingleStackedBarWidget.new()
		_widget.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		add_child(_widget)

	func apply_openui_props(props: Dictionary, ctx: Variant) -> void:
		var theme := _H.get_theme(ctx)
		var parsed := OpenUIChartComponents._extract_labels_and_values_generic(props)
		var opts: Dictionary = {}
		if parsed["height"] != null:
			var h_num := _H.prop_float({"height": parsed["height"]}, "height", 0.0)
			if h_num > 0.0:
				opts["height"] = h_num
		_widget.configure(parsed["labels"] as Array, parsed["values"] as Array, opts, theme)


# ------------------------------------------------------------------------------
# Factory Entry Points
# ------------------------------------------------------------------------------

static func create_bar_chart() -> Control:
	return BarChartComponent.new(false)


static func create_horizontal_bar_chart() -> Control:
	return BarChartComponent.new(true)


static func create_line_chart() -> Control:
	return LineChartComponent.new(false)


static func create_area_chart() -> Control:
	return LineChartComponent.new(true)


static func create_pie_chart() -> Control:
	return PieChartComponent.new()


static func create_scatter_chart() -> Control:
	return ScatterChartComponent.new()


static func make_radar_chart() -> Control:
	return OpenUIRadarChartComponent.new()


static func make_radial_chart() -> Control:
	return OpenUIRadialChartComponent.new()


static func make_single_stacked_bar_chart() -> Control:
	return OpenUISingleStackedBarChartComponent.new()


static func create_radar_chart() -> Control:
	return make_radar_chart()


static func create_radial_chart() -> Control:
	return make_radial_chart()


static func create_single_stacked_bar_chart() -> Control:
	return make_single_stacked_bar_chart()
