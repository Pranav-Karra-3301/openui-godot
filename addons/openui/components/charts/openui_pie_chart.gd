class_name OpenUIPieChartWidget
extends "res://addons/openui/components/charts/openui_chart_base.gd"
## Native Godot 4 _draw() Pie, Donut, Circular & Semi-Circular Chart with center total readout,
## percentage legend, radial hover pop, and floating hover tooltips.

var _slices: Array = []   # [{label: String, value: float, color: Color, start_a: float, end_a: float, pct: float}]
var _total: float = 0.0
var _variant: String = "donut"
var _appearance: String = "circular"

var _pie_center: Vector2 = Vector2.ZERO
var _outer_r: float = 0.0
var _inner_r: float = 0.0
var _hovered_slice: int = -1


func configure(
	labels: Array,
	values: Array,
	options: Dictionary = {},
	theme_tokens: _OpenUITheme = null
) -> void:
	_apply_theme_and_height(theme_tokens, options)

	var v := str(options.get("variant", "pie")).strip_edges().to_lower()
	_variant = "donut" if v == "donut" else "pie"

	var app := str(options.get("appearance", "circular")).strip_edges().to_lower()
	if app == "semicircular" or app == "semi_circular" or app == "semi":
		_appearance = "semiCircular"
	else:
		_appearance = "circular"

	var count := maxi(labels.size(), values.size())
	var raw_items: Array = []
	var total := 0.0

	var max_v := 0.0
	for i in range(count):
		var val_v: Variant = _to_float_or_null(values[i]) if i < values.size() else null
		if val_v == null:
			continue
		var fv := float(val_v)
		if not is_finite(fv) or fv <= 0.0:
			continue
		var lbl := ""
		if i < labels.size() and labels[i] != null:
			lbl = str(labels[i])
		else:
			lbl = "Slice %d" % (i + 1)
		raw_items.append({"label": lbl, "value": fv, "index": i})
		max_v = maxf(max_v, fv)
		total += fv

	var norm_divisor := 1.0
	if not is_finite(total) and max_v > 0.0:
		# Re-sum scaled by max_v to avoid INF overflow when summing extreme floats (e.g. 1e308).
		norm_divisor = max_v
		total = 0.0
		for item in raw_items:
			total += float((item as Dictionary)["value"]) / norm_divisor

	_total = total if norm_divisor == 1.0 else max_v
	_slices = []

	var start_angle := -PI if _appearance == "semiCircular" else -PI * 0.5
	var total_sweep := PI if _appearance == "semiCircular" else TAU

	if total > 0.0 and is_finite(total):
		var cur_a := start_angle
		for idx in range(raw_items.size()):
			var item: Dictionary = raw_items[idx]
			var fv := float(item["value"])
			var frac := (fv / norm_divisor) / total
			if not is_finite(frac):
				continue
			var sweep := frac * total_sweep
			_slices.append({
				"label": str(item["label"]),
				"value": fv,
				"pct": frac * 100.0,
				"color": _series_color(idx),
				"start_a": cur_a,
				"end_a": cur_a + sweep,
			})
			cur_a += sweep

	if _hovered_slice >= _slices.size():
		_hovered_slice = -1

	queue_redraw()


func _on_hover_moved(pos: Vector2) -> void:
	_hovered_slice = _hit_test_slice(pos)


func _on_hover_cleared() -> void:
	_hovered_slice = -1


func _hit_test_slice(pos: Vector2) -> int:
	if _slices.is_empty() or _outer_r <= 2.0:
		return -1
	var diff := pos - _pie_center
	var dist := diff.length()
	if dist < _inner_r or dist > _outer_r + 8.0:
		return -1

	var angle := atan2(diff.y, diff.x)
	var base_start := -PI if _appearance == "semiCircular" else -PI * 0.5
	var rel := angle - base_start
	while rel < 0.0:
		rel += TAU
	while rel >= TAU:
		rel -= TAU

	var max_sweep := PI if _appearance == "semiCircular" else TAU
	if rel > max_sweep + 0.001:
		return -1

	var test_angle := base_start + rel
	for i in range(_slices.size()):
		var s: Dictionary = _slices[i]
		if test_angle >= float(s["start_a"]) - 0.001 and test_angle <= float(s["end_a"]) + 0.001:
			return i
	return -1


func _draw_wedge(
	center: Vector2,
	r_in: float,
	r_out: float,
	a_start: float,
	a_end: float,
	col: Color
) -> void:
	var sweep := a_end - a_start
	if sweep <= 0.0005 or r_out <= 1.0:
		return
	var segs := maxi(3, int(ceilf(sweep / (TAU / 96.0))))
	var step := sweep / float(segs)

	if r_in <= 0.5:
		for k in range(segs):
			var a0 := a_start + float(k) * step
			var a1 := a_start + float(k + 1) * step
			var p0 := center + Vector2(cos(a0), sin(a0)) * r_out
			var p1 := center + Vector2(cos(a1), sin(a1)) * r_out
			draw_polygon(PackedVector2Array([center, p0, p1]), PackedColorArray([col, col, col]))
	else:
		for k in range(segs):
			var a0 := a_start + float(k) * step
			var a1 := a_start + float(k + 1) * step
			var c0 := Vector2(cos(a0), sin(a0))
			var c1 := Vector2(cos(a1), sin(a1))
			draw_polygon(
				PackedVector2Array([center + c0 * r_in, center + c0 * r_out, center + c1 * r_out, center + c1 * r_in]),
				PackedColorArray([col, col, col, col])
			)

	# Smooth anti-aliased arc edges
	draw_arc(center, r_out, a_start, a_end, segs + 1, col, 1.2, true)
	if r_in > 0.5:
		draw_arc(center, r_in, a_start, a_end, segs + 1, col, 1.2, true)


func _draw() -> void:
	if size.x < 24.0 or size.y < 24.0:
		return
	if _slices.is_empty() or _total <= 0.0:
		_draw_empty_state("No chart data")
		return

	var tokens := _get_tokens()
	var font := _get_font()
	var side_legend := size.x >= 380.0
	var pad := 14.0

	var pie_area: Rect2
	var legend_rect: Rect2

	if side_legend:
		var legend_w := clampf(size.x * 0.40, 140.0, 220.0)
		pie_area = Rect2(pad, pad, maxf(40.0, size.x - legend_w - pad * 2.5), maxf(40.0, size.y - pad * 2.0))
		legend_rect = Rect2(pie_area.position.x + pie_area.size.x + 12.0, pad, legend_w, size.y - pad * 2.0)
	else:
		var legend_items_tmp: Array = []
		for s in _slices:
			var sd: Dictionary = s
			legend_items_tmp.append({
				"label": "%s (%.0f%%)" % [str(sd["label"]), float(sd["pct"])],
				"color": sd["color"],
			})
		var lh := minf(size.y * 0.42, _measure_legend_height(legend_items_tmp, maxf(60.0, size.x - pad * 2.0)))
		pie_area = Rect2(pad, pad, maxf(40.0, size.x - pad * 2.0), maxf(40.0, size.y - lh - pad * 2.0))
		legend_rect = Rect2(pad, pie_area.position.y + pie_area.size.y + 8.0, size.x - pad * 2.0, lh)

	if _appearance == "semiCircular":
		var max_r_w := pie_area.size.x * 0.48
		var max_r_h := pie_area.size.y * 0.86
		_outer_r = maxf(16.0, minf(max_r_w, max_r_h) - 6.0)
		_pie_center = Vector2(
			pie_area.position.x + pie_area.size.x * 0.5,
			pie_area.position.y + pie_area.size.y * 0.5 + _outer_r * 0.45
		)
	else:
		_outer_r = maxf(16.0, minf(pie_area.size.x, pie_area.size.y) * 0.5 - 8.0)
		_pie_center = pie_area.position + pie_area.size * 0.5

	_inner_r = _outer_r * 0.58 if (_variant == "donut" or _appearance == "semiCircular") else 0.0

	# Draw slices
	var bg_sep := tokens.surface()
	for i in range(_slices.size()):
		var s: Dictionary = _slices[i]
		var is_hl := (_is_hovered and _hovered_slice == i)
		var col: Color = s["color"]
		if is_hl:
			col = col.lightened(0.08)
		elif _is_hovered and _hovered_slice >= 0:
			col = Color(col.r, col.g, col.b, 0.72)

		var r_out := _outer_r + (5.0 if is_hl else 0.0)
		_draw_wedge(_pie_center, _inner_r, r_out, float(s["start_a"]), float(s["end_a"]), col)

	# Crisp radial separators when multiple slices
	if _slices.size() > 1:
		for s in _slices:
			var a := float((s as Dictionary)["start_a"])
			var dir := Vector2(cos(a), sin(a))
			draw_line(_pie_center + dir * _inner_r, _pie_center + dir * (_outer_r + 6.0), bg_sep, 1.75, true)

	# Donut / Semi-circular center readout
	if _inner_r >= 24.0:
		var center_val_text := format_compact(_total)
		var center_sub_text := "Total"
		if _is_hovered and _hovered_slice >= 0 and _hovered_slice < _slices.size():
			var hs: Dictionary = _slices[_hovered_slice]
			center_val_text = format_compact(float(hs["value"]))
			center_sub_text = _truncate_text(font, str(hs["label"]), _inner_r * 1.65, _FONT_AXIS)

		var readout_y := _pie_center.y - (_outer_r * 0.16 if _appearance == "semiCircular" else 6.0)
		var readout_w := _inner_r * 1.85
		_draw_text_centered_y(
			font,
			_pie_center.x - readout_w * 0.5,
			readout_y,
			center_val_text,
			HORIZONTAL_ALIGNMENT_CENTER,
			readout_w,
			18 if _inner_r >= 42.0 else 14,
			tokens.text_primary()
		)
		_draw_text_centered_y(
			font,
			_pie_center.x - readout_w * 0.5,
			readout_y + 18.0,
			center_sub_text,
			HORIZONTAL_ALIGNMENT_CENTER,
			readout_w,
			_FONT_AXIS,
			tokens.text_secondary()
		)

	# Draw legend
	if side_legend:
		_draw_side_legend(font, tokens, legend_rect)
	else:
		var legend_items: Array = []
		for s in _slices:
			var sd: Dictionary = s
			legend_items.append({
				"label": "%s (%.0f%%)" % [str(sd["label"]), float(sd["pct"])],
				"color": sd["color"],
			})
		_draw_legend(legend_items, legend_rect.position, legend_rect.size.x)

	# Floating hover tooltip
	if _is_hovered and _hovered_slice >= 0 and _hovered_slice < _slices.size():
		var hs: Dictionary = _slices[_hovered_slice]
		var rows := [
			{
				"color": hs["color"],
				"label": "Value",
				"value": format_compact(float(hs["value"])),
			},
			{
				"color": tokens.text_secondary(),
				"label": "Share",
				"value": "%.1f%%" % float(hs["pct"]),
			},
		]
		_draw_tooltip(_hover_pos, str(hs["label"]), rows)


func _draw_side_legend(font: Font, tokens: _OpenUITheme, rect: Rect2) -> void:
	var row_h := 24.0
	var max_rows := maxi(1, int(floorf(rect.size.y / row_h)))
	var visible := mini(_slices.size(), max_rows)
	var total_h := float(visible) * row_h
	var start_y := rect.position.y + maxf(0.0, (rect.size.y - total_h) * 0.5)

	for i in range(visible):
		var s: Dictionary = _slices[i]
		var y := start_y + float(i) * row_h
		var cy := y + row_h * 0.5
		var is_hl := (_is_hovered and _hovered_slice == i)

		if is_hl:
			var hl_bg := Color(1.0, 1.0, 1.0, 0.05) if tokens.is_dark() else Color(0.0, 0.0, 0.0, 0.04)
			_draw_rounded_rect(Rect2(rect.position.x - 4.0, y + 1.0, rect.size.x + 8.0, row_h - 2.0), hl_bg, 6.0, 6.0, 6.0, 6.0)

		var sw_col: Color = s["color"]
		_draw_rounded_rect(Rect2(rect.position.x, cy - 4.5, 9.0, 9.0), sw_col, 3.0, 3.0, 3.0, 3.0)

		var pct_str := "%.1f%%" % float(s["pct"])
		var pct_w := font.get_string_size(pct_str, HORIZONTAL_ALIGNMENT_LEFT, -1, _FONT_LEGEND).x if font != null else 42.0
		var lbl_w := maxf(24.0, rect.size.x - 16.0 - pct_w - 8.0)

		_draw_text_centered_y(
			font,
			rect.position.x + 15.0,
			cy,
			_truncate_text(font, str(s["label"]), lbl_w, _FONT_LEGEND),
			HORIZONTAL_ALIGNMENT_LEFT,
			lbl_w,
			_FONT_LEGEND,
			tokens.text_primary() if is_hl else tokens.text_secondary()
		)
		_draw_text_centered_y(
			font,
			rect.position.x + rect.size.x - pct_w - 2.0,
			cy,
			pct_str,
			HORIZONTAL_ALIGNMENT_RIGHT,
			pct_w + 2.0,
			_FONT_LEGEND,
			tokens.text_primary()
		)
