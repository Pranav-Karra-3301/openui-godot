class_name OpenUIRadarChartWidget
extends "res://addons/openui/components/charts/openui_chart_base.gd"
## Native Godot 4 _draw() Radar (Spider-Web) Chart with concentric polygon rings,
## radial spokes, non-clipping axis labels, translucent series fills, crisp 2px outlines,
## vertex dots, wrapped swatch legend, and interactive vertex hover tooltips.

const _DEFAULT_RINGS := 5
const _DEFAULT_FILL_ALPHA := 0.22
const _FONT_RING_TICK := 9

var _labels: Array = []
var _series: Array = []
var _ring_count: int = _DEFAULT_RINGS
var _fill_alpha: float = _DEFAULT_FILL_ALPHA
var _show_dots: bool = true
var _explicit_max: Variant = null

var _axis_count: int = 0
var _center: Vector2 = Vector2.ZERO
var _radius: float = 0.0
var _last_scale: Dictionary = {}
var _vertices: Array = []  # [{pos: Vector2, axis_idx: int, series_idx: int, value: float, color: Color}]
var _hovered_axis: int = -1
var _hovered_series: int = -1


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

	var rings_v: Variant = _to_float_or_null(options.get("rings", options.get("levels", _DEFAULT_RINGS)))
	if rings_v != null:
		_ring_count = clampi(int(roundf(float(rings_v))), 3, 8)
	else:
		_ring_count = _DEFAULT_RINGS

	var alpha_v: Variant = _to_float_or_null(options.get("fill_alpha", options.get("fillAlpha", _DEFAULT_FILL_ALPHA)))
	if alpha_v != null:
		_fill_alpha = clampf(float(alpha_v), 0.04, 0.75)
	else:
		_fill_alpha = _DEFAULT_FILL_ALPHA

	_show_dots = bool(options.get("show_dots", options.get("showDots", true)))

	var raw_max: Variant = options.get("max", options.get("max_value", options.get("maxValue", null)))
	var max_v: Variant = _to_float_or_null(raw_max)
	if max_v != null and is_finite(float(max_v)) and float(max_v) > 0.0:
		_explicit_max = clampf(float(max_v), 0.00001, _MAX_SAFE_COORD)
	else:
		_explicit_max = null

	var max_len := _labels.size()
	for s in _series:
		var vals: Array = (s as Dictionary)["values"]
		max_len = maxi(max_len, vals.size())
	_axis_count = max_len

	if _hovered_axis >= _axis_count:
		_hovered_axis = -1
		_hovered_series = -1

	queue_redraw()


func _on_hover_moved(pos: Vector2) -> void:
	_update_hover_target(pos)


func _on_hover_cleared() -> void:
	_hovered_axis = -1
	_hovered_series = -1


func _axis_angle(axis_idx: int) -> float:
	if _axis_count <= 0:
		return -PI * 0.5
	return -PI * 0.5 + TAU * (float(axis_idx) / float(_axis_count))


func _axis_dir(axis_idx: int) -> Vector2:
	var a := _axis_angle(axis_idx)
	return Vector2(cos(a), sin(a))


func _update_hover_target(pos: Vector2) -> void:
	_hovered_axis = -1
	_hovered_series = -1
	if _axis_count <= 0 or _radius <= 4.0:
		return

	# 1. Exact vertex proximity check first so overlapping vertices snap crisply
	var best_dist := 15.0
	for v in _vertices:
		var vd: Dictionary = v
		var vp: Vector2 = vd["pos"]
		var d := pos.distance_to(vp)
		if d < best_dist:
			best_dist = d
			_hovered_axis = int(vd["axis_idx"])
			_hovered_series = int(vd["series_idx"])
	if _hovered_axis >= 0:
		return

	# 2. Fallback: nearest angular spoke when pointer is inside radar bounds
	var diff := pos - _center
	var dist := diff.length()
	if dist < 4.0 or dist > _radius + 18.0:
		return

	var angle := atan2(diff.y, diff.x)
	var rel := angle - (-PI * 0.5)
	while rel < 0.0:
		rel += TAU
	while rel >= TAU:
		rel -= TAU

	var step := TAU / float(_axis_count)
	var nearest := int(roundf(rel / step)) % _axis_count
	_hovered_axis = clampi(nearest, 0, _axis_count - 1)


func _compute_value_bounds() -> Dictionary:
	var has_any := false
	var min_v := INF
	var max_v := -INF
	for s in _series:
		var vals: Array = (s as Dictionary)["values"]
		for v in vals:
			if v != null:
				var fv := clampf(float(v), -_MAX_SAFE_COORD, _MAX_SAFE_COORD)
				if not is_finite(fv):
					continue
				has_any = true
				min_v = minf(min_v, fv)
				max_v = maxf(max_v, fv)
	if not has_any:
		return {"has_any": false, "min": 0.0, "max": 1.0}
	return {"has_any": true, "min": min_v, "max": max_v}


func _draw() -> void:
	if size.x < 24.0 or size.y < 24.0:
		return

	var bounds := _compute_value_bounds()
	if _axis_count <= 0 or _series.is_empty() or not bounds["has_any"]:
		_vertices = []
		_draw_empty_state("No radar data")
		return

	var tokens := _get_tokens()
	var font := _get_font()

	var raw_min := float(bounds["min"])
	var raw_max := float(bounds["max"])
	var scale: Dictionary
	if _explicit_max != null and raw_min >= 0.0:
		var emax := float(_explicit_max)
		var r_step := emax / float(_ring_count)
		var r_ticks: Array = []
		for k in range(_ring_count + 1):
			r_ticks.append(r_step * float(k))
		scale = {"min": 0.0, "max": emax, "step": r_step, "ticks": r_ticks}
	else:
		var include_zero := raw_min >= 0.0
		var target_lo := 0.0 if include_zero else raw_min
		scale = compute_nice_scale(target_lo, raw_max, _ring_count + 1, include_zero)
	_last_scale = scale

	var scale_min := float(scale["min"])
	var scale_max := float(scale["max"])
	if not is_finite(scale_min) or not is_finite(scale_max) or scale_max <= scale_min:
		scale_min = 0.0
		scale_max = 1.0

	# Legend at top
	var legend_items: Array = []
	if _series.size() > 1 or (_series.size() == 1 and str((_series[0] as Dictionary)["name"]) != "Value"):
		for i in range(_series.size()):
			var s: Dictionary = _series[i]
			legend_items.append({
				"label": str(s["name"]),
				"color": _series_color(i, s),
			})

	var pad_top := 10.0
	var legend_h := _measure_legend_height(legend_items, maxf(60.0, size.x - 24.0))
	if legend_h > 0.0:
		_draw_legend(legend_items, Vector2(12.0, pad_top), maxf(60.0, size.x - 24.0))
		pad_top += legend_h + 4.0

	# Measure widest side axis label so labels never clip outside the control
	var max_side_label_w := 34.0
	if font != null:
		for ai in range(_axis_count):
			var d := _axis_dir(ai)
			if absf(d.x) < 0.20:
				continue
			var lbl := str(_labels[ai]) if ai < _labels.size() else ("Axis %d" % (ai + 1))
			var tw := font.get_string_size(lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, _FONT_AXIS).x
			max_side_label_w = maxf(max_side_label_w, tw)

	var avail_w := maxf(40.0, size.x - 16.0)
	var avail_h := maxf(40.0, size.y - pad_top - 10.0)
	var side_label_budget := minf(max_side_label_w + 14.0, avail_w * 0.27)
	var vert_label_budget := 22.0

	var max_r_x := (avail_w - side_label_budget * 2.0) * 0.5
	var max_r_y := (avail_h - vert_label_budget * 2.0) * 0.5
	_radius = maxf(18.0, minf(max_r_x, max_r_y))
	_center = Vector2(size.x * 0.5, pad_top + avail_h * 0.5)

	var active_rings := _ring_count if _radius >= 58.0 else mini(_ring_count, 4)
	var web_bg := Color(1.0, 1.0, 1.0, 0.02) if tokens.is_dark() else Color(0.0, 0.0, 0.0, 0.015)

	# 1. Concentric spider-web polygons (or circles when < 3 axes during streaming)
	if _axis_count >= 3:
		# Subtle background tint inside outer polygon (drawn as safe triangle fan)
		var outer_pts: Array = []
		for ai in range(_axis_count):
			outer_pts.append(_center + _axis_dir(ai) * _radius)
		for ai in range(_axis_count):
			var p0: Vector2 = outer_pts[ai]
			var p1: Vector2 = outer_pts[(ai + 1) % _axis_count]
			draw_polygon(PackedVector2Array([_center, p0, p1]), PackedColorArray([web_bg, web_bg, web_bg]))

		for ring in range(1, active_rings + 1):
			var frac := float(ring) / float(active_rings)
			var r := _radius * frac
			var ring_pts := PackedVector2Array()
			for ai in range(_axis_count):
				ring_pts.append(_center + _axis_dir(ai) * r)
			ring_pts.append(ring_pts[0])
			var is_outer := (ring == active_rings)
			var ring_col := tokens.border_interactive() if is_outer else tokens.grid_line()
			draw_polyline(ring_pts, ring_col, 1.15 if is_outer else 1.0, true)
	else:
		for ring in range(1, active_rings + 1):
			var frac := float(ring) / float(active_rings)
			var r := _radius * frac
			var is_outer := (ring == active_rings)
			var ring_col := tokens.border_interactive() if is_outer else tokens.grid_line()
			draw_arc(_center, r, 0.0, TAU, 48, ring_col, 1.15 if is_outer else 1.0, true)

	# 2. Radial spokes
	for ai in range(_axis_count):
		var dir := _axis_dir(ai)
		var is_axis_hl := (_is_hovered and _hovered_axis == ai)
		var spoke_col := tokens.border_emphasis() if is_axis_hl else tokens.grid_line()
		draw_line(_center, _center + dir * _radius, spoke_col, 1.5 if is_axis_hl else 1.0, true)

	# 3. Subtle ring scale values along the top spoke when radius permits
	if _radius >= 54.0 and font != null:
		for ring in range(1, active_rings + 1):
			var frac := float(ring) / float(active_rings)
			var r := _radius * frac
			var tick_val := lerpf(scale_min, scale_max, frac)
			if is_finite(tick_val):
				_draw_text_centered_y(
					font,
					_center.x + 5.0,
					_center.y - r,
					format_compact(tick_val),
					HORIZONTAL_ALIGNMENT_LEFT,
					44.0,
					_FONT_RING_TICK,
					tokens.text_tertiary()
				)

	# 4. Crisp axis labels outside outer ring (clamped & truncated to prevent clipping)
	for ai in range(_axis_count):
		var dir := _axis_dir(ai)
		var lbl := str(_labels[ai]) if ai < _labels.size() else ("Axis %d" % (ai + 1))
		var is_axis_hl := (_is_hovered and _hovered_axis == ai)
		var lbl_col := tokens.text_primary() if is_axis_hl else tokens.text_secondary()
		var anchor := _center + dir * (_radius + 10.0)

		if absf(dir.x) < 0.20:
			var y_pos := anchor.y + (-5.0 if dir.y < 0.0 else 5.0)
			var max_w := minf(120.0, maxf(32.0, size.x - 16.0))
			var draw_x := clampf(anchor.x - max_w * 0.5, 6.0, maxf(6.0, size.x - max_w - 6.0))
			_draw_text_centered_y(
				font,
				draw_x,
				y_pos,
				_truncate_text(font, lbl, max_w, _FONT_AXIS),
				HORIZONTAL_ALIGNMENT_CENTER,
				max_w,
				_FONT_AXIS,
				lbl_col
			)
		elif dir.x > 0.0:
			var avail_right := maxf(18.0, size.x - 6.0 - anchor.x)
			_draw_text_centered_y(
				font,
				anchor.x,
				anchor.y,
				_truncate_text(font, lbl, avail_right, _FONT_AXIS),
				HORIZONTAL_ALIGNMENT_LEFT,
				avail_right,
				_FONT_AXIS,
				lbl_col
			)
		else:
			var avail_left := maxf(18.0, anchor.x - 6.0)
			_draw_text_centered_y(
				font,
				anchor.x - avail_left,
				anchor.y,
				_truncate_text(font, lbl, avail_left, _FONT_AXIS),
				HORIZONTAL_ALIGNMENT_RIGHT,
				avail_left,
				_FONT_AXIS,
				lbl_col
			)

	# 5. Series polygons (translucent fill via safe star-polygon triangle fan + crisp 2px outline + vertex dots)
	_vertices = []
	for si in range(_series.size()):
		var s: Dictionary = _series[si]
		var vals: Array = s["values"]
		var col := _series_color(si, s)
		var is_series_hl := (_is_hovered and _hovered_series == si)
		var is_other_dimmed := (_is_hovered and _hovered_series >= 0 and _hovered_series != si)

		var poly_pts: Array = []
		var valid_flags: Array = []
		var valid_vals: Array = []
		var valid_count := 0

		for ai in range(_axis_count):
			var v: Variant = vals[ai] if ai < vals.size() else null
			var dir := _axis_dir(ai)
			if v == null:
				poly_pts.append(_center)
				valid_flags.append(false)
				valid_vals.append(0.0)
			else:
				var fv := clampf(float(v), -_MAX_SAFE_COORD, _MAX_SAFE_COORD)
				var norm := _safe_norm(fv, scale_min, scale_max)
				var pt := _center + dir * (_radius * norm)
				if not is_finite(pt.x) or not is_finite(pt.y):
					poly_pts.append(_center)
					valid_flags.append(false)
					valid_vals.append(0.0)
				else:
					poly_pts.append(pt)
					valid_flags.append(true)
					valid_vals.append(fv)
					valid_count += 1
					_vertices.append({
						"pos": pt,
						"axis_idx": ai,
						"series_idx": si,
						"value": fv,
						"color": col,
					})

		if valid_count == 0:
			continue

		var fill_a := _fill_alpha
		if is_series_hl:
			fill_a = minf(0.36, _fill_alpha + 0.10)
		elif is_other_dimmed:
			fill_a = _fill_alpha * 0.55

		var fill_col := Color(col.r, col.g, col.b, fill_a)
		var stroke_col := col.lightened(0.08) if is_series_hl else (Color(col.r, col.g, col.b, 0.55) if is_other_dimmed else col)
		var stroke_w := 2.4 if is_series_hl else 2.0

		# Star-shaped triangle fan from center (exact even for concave polygons, never fails triangulation)
		if _axis_count >= 3:
			for ai in range(_axis_count):
				var p0: Vector2 = poly_pts[ai]
				var p1: Vector2 = poly_pts[(ai + 1) % _axis_count]
				var cross_area := absf((p0 - _center).cross(p1 - _center))
				if cross_area > 0.05:
					draw_polygon(
						PackedVector2Array([_center, p0, p1]),
						PackedColorArray([fill_col, fill_col, fill_col])
					)

		# Closed crisp 2px outline
		if _axis_count >= 2:
			var outline := PackedVector2Array()
			for pt in poly_pts:
				outline.append(pt)
			if _axis_count >= 3:
				outline.append(poly_pts[0])
			draw_polyline(outline, stroke_col, stroke_w, true)

		# Vertex dots
		if _show_dots:
			for ai in range(_axis_count):
				if not bool(valid_flags[ai]):
					continue
				var pt: Vector2 = poly_pts[ai]
				var is_v_hl := (_is_hovered and _hovered_axis == ai and (_hovered_series < 0 or _hovered_series == si))
				if is_v_hl:
					draw_circle(pt, 7.5, Color(col.r, col.g, col.b, 0.28), true, -1.0, true)
					draw_circle(pt, 4.6, col, true, -1.0, true)
					draw_circle(pt, 1.9, tokens.surface(), true, -1.0, true)
				else:
					draw_circle(pt, 3.4, stroke_col, true, -1.0, true)
					draw_circle(pt, 1.4, tokens.surface(), true, -1.0, true)

	# Refresh hover against freshly computed vertices
	if _is_hovered:
		_update_hover_target(_hover_pos)

	# 6. Floating hover tooltip card
	if _is_hovered and _hovered_axis >= 0 and _hovered_axis < _axis_count:
		var title := str(_labels[_hovered_axis]) if _hovered_axis < _labels.size() else ("Axis %d" % (_hovered_axis + 1))
		var rows: Array = []
		for si in range(_series.size()):
			var s: Dictionary = _series[si]
			var vals: Array = s["values"]
			var v: Variant = vals[_hovered_axis] if _hovered_axis < vals.size() else null
			rows.append({
				"color": _series_color(si, s),
				"label": str(s["name"]),
				"value": "—" if v == null else format_compact(float(v)),
			})
		_draw_tooltip(_hover_pos, title, rows)
