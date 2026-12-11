class_name OpenUILineChartWidget
extends "res://addons/openui/components/charts/openui_chart_base.gd"
## Native Godot 4 _draw() Line & Area Chart supporting linear, natural (monotone cubic spline),
## and step curves, translucent gradient area fill, null gap skipping, and interactive crosshair tooltips.

var _labels: Array = []
var _series: Array = []
var _variant: String = "natural"
var _filled: bool = false
var _x_label: String = ""
var _y_label: String = ""

var _plot_rect: Rect2 = Rect2()
var _point_count: int = 0
var _hovered_index: int = -1
var _last_scale: Dictionary = {}


func configure(
	labels: Array,
	series: Array,
	options: Dictionary = {},
	theme_tokens: _OpenUITheme = null
) -> void:
	_apply_theme_and_height(theme_tokens, options)

	_labels = []
	for lbl in labels:
		_labels.append("" if lbl == null else str(lbl))

	_series = _normalize_series_list(series)

	var v := str(options.get("variant", "linear")).strip_edges().to_lower()
	if v == "natural" or v == "smooth" or v == "monotone":
		_variant = "natural"
	elif v == "step":
		_variant = "step"
	else:
		_variant = "linear"

	_filled = bool(options.get("filled", false))
	_x_label = str(options.get("x_label", options.get("xLabel", "")))
	_y_label = str(options.get("y_label", options.get("yLabel", "")))

	var max_len := _labels.size()
	for s in _series:
		var vals: Array = (s as Dictionary)["values"]
		max_len = maxi(max_len, vals.size())
	_point_count = max_len

	if _hovered_index >= _point_count:
		_hovered_index = -1

	queue_redraw()


func _on_hover_moved(pos: Vector2) -> void:
	_hovered_index = _hit_test_index(pos)


func _on_hover_cleared() -> void:
	_hovered_index = -1


func _hit_test_index(pos: Vector2) -> int:
	if _point_count <= 0 or _plot_rect.size.x <= 1.0 or _plot_rect.size.y <= 1.0:
		return -1
	if not _plot_rect.grow(8.0).has_point(pos):
		return -1
	if _point_count == 1:
		return 0
	var norm_x := clampf((pos.x - _plot_rect.position.x) / _plot_rect.size.x, 0.0, 1.0)
	return clampi(int(roundf(norm_x * float(_point_count - 1))), 0, _point_count - 1)


func _x_for_index(idx: int) -> float:
	if _point_count <= 1:
		return _plot_rect.position.x + _plot_rect.size.x * 0.5
	return _plot_rect.position.x + _plot_rect.size.x * (float(idx) / float(_point_count - 1))


func _compute_value_bounds() -> Dictionary:
	var has_any := false
	var min_v := INF
	var max_v := -INF
	for s in _series:
		var vals: Array = (s as Dictionary)["values"]
		for v in vals:
			if v != null:
				var fv := float(v)
				has_any = true
				min_v = minf(min_v, fv)
				max_v = maxf(max_v, fv)
	if not has_any:
		return {"has_any": false, "min": 0.0, "max": 1.0}
	return {"has_any": true, "min": min_v, "max": max_v}


func _sample_curve(pts: Array) -> PackedVector2Array:
	var n := pts.size()
	if n == 0:
		return PackedVector2Array()
	if n == 1:
		return PackedVector2Array([pts[0]])

	if _variant == "step":
		var step_pts := PackedVector2Array()
		for i in range(n - 1):
			var p0: Vector2 = pts[i]
			var p1: Vector2 = pts[i + 1]
			step_pts.append(p0)
			step_pts.append(Vector2(p1.x, p0.y))
		step_pts.append(pts[n - 1])
		return step_pts

	if _variant == "linear" or n == 2:
		var lin := PackedVector2Array()
		for p in pts:
			lin.append(p)
		return lin

	# Monotone cubic Hermite spline (Fritsch-Carlson) — silky smooth without overshoot.
	var dx: Array = []
	var slopes: Array = []
	for i in range(n - 1):
		var d_x := maxf(0.0001, (pts[i + 1] as Vector2).x - (pts[i] as Vector2).x)
		dx.append(d_x)
		slopes.append(((pts[i + 1] as Vector2).y - (pts[i] as Vector2).y) / d_x)

	var tangents: Array = []
	tangents.resize(n)
	tangents[0] = slopes[0]
	tangents[n - 1] = slopes[n - 2]
	for i in range(1, n - 1):
		var s0 := float(slopes[i - 1])
		var s1 := float(slopes[i])
		if s0 * s1 <= 0.0:
			tangents[i] = 0.0
		else:
			tangents[i] = 2.0 * s0 * s1 / (s0 + s1)

	for i in range(n - 1):
		var s := float(slopes[i])
		if absf(s) < 0.00001:
			tangents[i] = 0.0
			tangents[i + 1] = 0.0
		else:
			var a := float(tangents[i]) / s
			var b := float(tangents[i + 1]) / s
			var h := sqrt(a * a + b * b)
			if h > 3.0:
				var tau := 3.0 / h
				tangents[i] = tau * a * s
				tangents[i + 1] = tau * b * s

	var out := PackedVector2Array()
	var subdivs := 10
	var y_min := _plot_rect.position.y
	var y_max := _plot_rect.position.y + _plot_rect.size.y

	for i in range(n - 1):
		var p0: Vector2 = pts[i]
		var p1: Vector2 = pts[i + 1]
		var seg_dx := float(dx[i])
		var m0 := float(tangents[i])
		var m1 := float(tangents[i + 1])
		var steps := subdivs if i == n - 2 else subdivs - 1
		for k in range(steps + 1):
			var t := float(k) / float(subdivs)
			var t2 := t * t
			var t3 := t2 * t
			var h00 := 2.0 * t3 - 3.0 * t2 + 1.0
			var h10 := t3 - 2.0 * t2 + t
			var h01 := -2.0 * t3 + 3.0 * t2
			var h11 := t3 - t2
			var sx := lerpf(p0.x, p1.x, t)
			var sy := clampf(h00 * p0.y + h10 * seg_dx * m0 + h01 * p1.y + h11 * seg_dx * m1, y_min, y_max)
			out.append(Vector2(sx, sy))

	return out


func _draw_area_fill(curve: PackedVector2Array, base_y: float, color: Color) -> void:
	if curve.size() < 2:
		return
	var top_col := Color(color.r, color.g, color.b, 0.28)
	var bot_col := Color(color.r, color.g, color.b, 0.02)

	for i in range(curve.size() - 1):
		var a := curve[i]
		var b := curve[i + 1]
		if absf(b.x - a.x) < 0.01:
			continue
		var da := a.y - base_y
		var db := b.y - base_y
		if da * db < 0.0:
			# Segment crosses baseline; split into two clean non-self-intersecting triangles.
			var t := absf(da) / maxf(0.0001, absf(da) + absf(db))
			var cross := Vector2(lerpf(a.x, b.x, t), base_y)
			draw_polygon(
				PackedVector2Array([a, cross, Vector2(a.x, base_y)]),
				PackedColorArray([top_col, bot_col, bot_col])
			)
			draw_polygon(
				PackedVector2Array([cross, b, Vector2(b.x, base_y)]),
				PackedColorArray([bot_col, top_col, bot_col])
			)
		else:
			draw_polygon(
				PackedVector2Array([a, b, Vector2(b.x, base_y), Vector2(a.x, base_y)]),
				PackedColorArray([top_col, top_col, bot_col, bot_col])
			)


func _draw() -> void:
	if size.x < 24.0 or size.y < 24.0:
		return
	var bounds := _compute_value_bounds()
	if _point_count <= 0 or _series.is_empty() or not bounds["has_any"]:
		_draw_empty_state("No chart data")
		return

	var tokens := _get_tokens()
	var font := _get_font()
	var include_zero := _filled or float(bounds["min"]) >= 0.0
	var scale := compute_nice_scale(float(bounds["min"]), float(bounds["max"]), 5, include_zero)
	_last_scale = scale
	var ticks: Array = scale["ticks"]
	var scale_min := float(scale["min"])
	var scale_max := float(scale["max"])
	var scale_span := scale_max - scale_min
	if not is_finite(scale_span) or scale_span <= 0.0:
		scale_min = 0.0
		scale_max = 1.0
		scale_span = 1.0

	# Legend
	var legend_items: Array = []
	if _series.size() > 1 or (_series.size() == 1 and str((_series[0] as Dictionary)["name"]) != "Value"):
		for i in range(_series.size()):
			var s: Dictionary = _series[i]
			legend_items.append({
				"label": str(s["name"]),
				"color": _series_color(i, s),
			})

	var pad_top := 12.0
	var pad_right := 18.0
	var legend_h := _measure_legend_height(legend_items, maxf(60.0, size.x - 24.0))
	if legend_h > 0.0:
		_draw_legend(legend_items, Vector2(12.0, pad_top), maxf(60.0, size.x - 24.0))
		pad_top += legend_h + 6.0

	var max_tick_w := 28.0
	if font != null:
		for t in ticks:
			var tw := font.get_string_size(format_compact(float(t)), HORIZONTAL_ALIGNMENT_LEFT, -1, _FONT_AXIS).x
			max_tick_w = maxf(max_tick_w, tw)

	var pad_left := max_tick_w + 16.0 + (18.0 if not _y_label.is_empty() else 0.0)
	var pad_bottom := 28.0 + (18.0 if not _x_label.is_empty() else 0.0)
	var plot_w := maxf(20.0, size.x - pad_left - pad_right)
	var plot_h := maxf(20.0, size.y - pad_top - pad_bottom)
	_plot_rect = Rect2(pad_left, pad_top, plot_w, plot_h)

	# Gridlines & Y ticks
	for t in ticks:
		var tv := float(t)
		var norm := _safe_norm(tv, scale_min, scale_max)
		var y := pad_top + plot_h * (1.0 - norm)
		if not is_finite(y):
			continue
		var line_col := tokens.border_interactive() if is_zero_approx(tv) else tokens.grid_line()
		draw_line(Vector2(pad_left, y), Vector2(pad_left + plot_w, y), line_col, 1.0, false)
		_draw_text_centered_y(
			font,
			pad_left - max_tick_w - 8.0,
			y,
			format_compact(tv),
			HORIZONTAL_ALIGNMENT_RIGHT,
			max_tick_w,
			_FONT_AXIS,
			tokens.text_secondary()
		)

	# Y-axis title
	if not _y_label.is_empty() and font != null:
		draw_set_transform(Vector2(12.0, pad_top + plot_h * 0.5), -PI * 0.5)
		_draw_text_centered_y(
			font,
			-plot_h * 0.5,
			0.0,
			_y_label,
			HORIZONTAL_ALIGNMENT_CENTER,
			plot_h,
			_FONT_TITLE,
			tokens.text_secondary()
		)
		draw_set_transform(Vector2.ZERO, 0.0)

	# X-axis title
	if not _x_label.is_empty():
		_draw_text_centered_y(
			font,
			pad_left,
			size.y - 10.0,
			_x_label,
			HORIZONTAL_ALIGNMENT_CENTER,
			plot_w,
			_FONT_TITLE,
			tokens.text_secondary()
		)

	# X-axis category ticks
	var spacing := plot_w / float(maxi(1, _point_count - 1))
	var label_step := maxi(1, int(ceilf(52.0 / maxf(1.0, spacing))))
	for idx in range(_point_count):
		if idx % label_step != 0 and idx != _point_count - 1:
			continue
		var lx := _x_for_index(idx)
		var lbl: String = str(_labels[idx]) if idx < _labels.size() else str(idx + 1)
		var is_hl := (_is_hovered and _hovered_index == idx)
		var box_w := minf(84.0, maxf(36.0, spacing * float(label_step)))
		_draw_text_centered_y(
			font,
			lx - box_w * 0.5,
			pad_top + plot_h + 14.0,
			_truncate_text(font, lbl, box_w, _FONT_AXIS),
			HORIZONTAL_ALIGNMENT_CENTER,
			box_w,
			_FONT_AXIS,
			tokens.text_primary() if is_hl else tokens.text_secondary()
		)

	var zero_norm := _safe_norm(0.0, scale_min, scale_max)
	var base_y := pad_top + plot_h * (1.0 - zero_norm)

	# Hover vertical crosshair
	if _is_hovered and _hovered_index >= 0 and _hovered_index < _point_count:
		var hx := _x_for_index(_hovered_index)
		draw_line(
			Vector2(hx, pad_top),
			Vector2(hx, pad_top + plot_h),
			tokens.border_emphasis(),
			1.0,
			false
		)

	# Draw each series (split cleanly into contiguous non-null runs!)
	var show_dots := _point_count <= 24
	for si in range(_series.size()):
		var s: Dictionary = _series[si]
		var vals: Array = s["values"]
		var col := _series_color(si, s)

		var runs: Array = []
		var current_run: Array = []
		var point_map: Dictionary = {}  # idx -> Vector2

		for idx in range(mini(_point_count, vals.size())):
			var v: Variant = vals[idx]
			if v == null:
				if not current_run.is_empty():
					runs.append(current_run)
					current_run = []
			else:
				var fv := float(v)
				var norm := _safe_norm(fv, scale_min, scale_max)
				var px := _x_for_index(idx)
				var py := pad_top + plot_h * (1.0 - norm)
				if not is_finite(px) or not is_finite(py):
					continue
				var pt := Vector2(px, py)
				current_run.append(pt)
				point_map[idx] = pt
		if not current_run.is_empty():
			runs.append(current_run)

		for run in runs:
			var run_arr: Array = run
			if run_arr.size() >= 2:
				var curve := _sample_curve(run_arr)
				if _filled:
					_draw_area_fill(curve, base_y, col)
				draw_polyline(curve, col, 2.25, true)
			elif run_arr.size() == 1:
				var single_pt: Vector2 = run_arr[0]
				draw_circle(single_pt, 4.0, col, true, -1.0, true)

		# Data point dots
		if show_dots:
			for idx in point_map.keys():
				var pt: Vector2 = point_map[idx]
				var is_hl := (_is_hovered and _hovered_index == int(idx))
				if is_hl:
					draw_circle(pt, 6.5, Color(col.r, col.g, col.b, 0.25), true, -1.0, true)
					draw_circle(pt, 4.2, col, true, -1.0, true)
					draw_circle(pt, 1.8, tokens.surface(), true, -1.0, true)
				else:
					draw_circle(pt, 3.0, col, true, -1.0, true)
					draw_circle(pt, 1.3, tokens.surface(), true, -1.0, true)
		elif _is_hovered and point_map.has(_hovered_index):
			var pt: Vector2 = point_map[_hovered_index]
			draw_circle(pt, 6.5, Color(col.r, col.g, col.b, 0.25), true, -1.0, true)
			draw_circle(pt, 4.2, col, true, -1.0, true)
			draw_circle(pt, 1.8, tokens.surface(), true, -1.0, true)

	# Hover tooltip
	if _is_hovered and _hovered_index >= 0 and _hovered_index < _point_count:
		var title: String = str(_labels[_hovered_index]) if _hovered_index < _labels.size() else ("#%d" % (_hovered_index + 1))
		var rows: Array = []
		for si in range(_series.size()):
			var s: Dictionary = _series[si]
			var vals: Array = s["values"]
			var v: Variant = vals[_hovered_index] if _hovered_index < vals.size() else null
			rows.append({
				"color": _series_color(si, s),
				"label": str(s["name"]),
				"value": "—" if v == null else format_compact(float(v)),
			})
		var anchor := Vector2(_x_for_index(_hovered_index), _hover_pos.y)
		_draw_tooltip(anchor, title, rows)
