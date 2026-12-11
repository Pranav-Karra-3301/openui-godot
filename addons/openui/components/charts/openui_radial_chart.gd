class_name OpenUIRadialChartWidget
extends "res://addons/openui/components/charts/openui_chart_base.gd"
## Native Godot 4 _draw() Concentric Radial Bar Chart with smooth 72-segment rounded circular
## arcs from 12 o'clock clockwise, center summary readout, responsive right/bottom swatch legend,
## and interactive hover highlight + floating tooltips.

const _ARC_SEGMENTS := 72
const _START_ANGLE := -PI * 0.5

var _items: Array = []      # [{label: String, value: float, color: Color, frac: float, pct: float}]
var _total: float = 0.0
var _scale_max: float = 1.0
var _explicit_max: Variant = null

var _center: Vector2 = Vector2.ZERO
var _outer_r: float = 0.0
var _inner_hole_r: float = 0.0
var _ring_geoms: Array = []   # [{index: int, r_mid: float, thick: float, hit_in: float, hit_out: float}]
var _legend_rects: Array = [] # [{index: int, rect: Rect2}]
var _hovered_index: int = -1


func configure(
	labels: Array,
	values: Array,
	options: Dictionary = {},
	theme_tokens: _OpenUITheme = null
) -> void:
	_apply_theme_and_height(theme_tokens, options)

	var raw_max: Variant = options.get("max", options.get("max_value", options.get("maxValue", null)))
	var max_opt: Variant = _to_float_or_null(raw_max)
	if max_opt != null and is_finite(float(max_opt)) and float(max_opt) > 0.0:
		_explicit_max = clampf(float(max_opt), 0.00001, _MAX_SAFE_COORD)
	else:
		_explicit_max = null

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
			lbl = "Item %d" % (i + 1)
		raw_items.append({"label": lbl, "value": fv, "index": i})
		max_v = maxf(max_v, fv)
		total += fv

	var norm_divisor := 1.0
	if not is_finite(total) and max_v > 0.0:
		norm_divisor = max_v
		total = 0.0
		for item in raw_items:
			total += float((item as Dictionary)["value"]) / norm_divisor

	_total = total if norm_divisor == 1.0 else max_v
	_items = []

	if raw_items.is_empty() or not is_finite(total) or total <= 0.0:
		_hovered_index = -1
		queue_redraw()
		return

	if _explicit_max != null:
		_scale_max = float(_explicit_max)
	elif norm_divisor > 1.0:
		_scale_max = max_v
	else:
		var nice := compute_nice_scale(0.0, max_v, 5, true)
		var nm := float(nice["max"])
		_scale_max = nm if (is_finite(nm) and nm > 0.0) else max_v

	if not is_finite(_scale_max) or _scale_max <= 0.0:
		_scale_max = 1.0

	for idx in range(raw_items.size()):
		var item: Dictionary = raw_items[idx]
		var fv := float(item["value"])
		var share_frac := (fv / norm_divisor) / total
		var ring_frac := (fv / norm_divisor) / (_scale_max / norm_divisor)
		if not is_finite(share_frac):
			share_frac = 0.0
		if not is_finite(ring_frac):
			ring_frac = 0.0
		_items.append({
			"label": str(item["label"]),
			"value": fv,
			"color": _series_color(idx),
			"frac": clampf(ring_frac, 0.0, 1.0),
			"pct": clampf(share_frac * 100.0, 0.0, 100.0),
		})

	if _hovered_index >= _items.size():
		_hovered_index = -1

	queue_redraw()


func _on_hover_moved(pos: Vector2) -> void:
	_hovered_index = _hit_test(pos)


func _on_hover_cleared() -> void:
	_hovered_index = -1


func _hit_test(pos: Vector2) -> int:
	# 1. Legend row hit-test
	for entry in _legend_rects:
		var ed: Dictionary = entry
		if (ed["rect"] as Rect2).has_point(pos):
			return int(ed["index"])

	# 2. Concentric ring hit-test
	if _ring_geoms.is_empty() or _outer_r <= 2.0:
		return -1
	var dist := pos.distance_to(_center)
	for rg in _ring_geoms:
		var rd: Dictionary = rg
		if dist >= float(rd["hit_in"]) and dist <= float(rd["hit_out"]):
			return int(rd["index"])
	return -1


func _draw_rounded_arc(
	center: Vector2,
	radius: float,
	start_a: float,
	sweep: float,
	thickness: float,
	col: Color
) -> void:
	if radius <= 1.0 or thickness <= 0.5 or sweep <= 0.0005:
		return
	var clamped_sweep := clampf(sweep, 0.001, TAU)
	var end_a := start_a + clamped_sweep
	var segs := _ARC_SEGMENTS

	draw_arc(center, radius, start_a, end_a, segs, col, thickness, true)

	# Rounded pill caps at start and end of arc (seamless because col is opaque)
	if clamped_sweep < TAU - 0.01:
		var cap_r := thickness * 0.5
		var p_start := center + Vector2(cos(start_a), sin(start_a)) * radius
		var p_end := center + Vector2(cos(end_a), sin(end_a)) * radius
		draw_circle(p_start, cap_r, col, true, -1.0, true)
		draw_circle(p_end, cap_r, col, true, -1.0, true)


func _draw() -> void:
	if size.x < 24.0 or size.y < 24.0:
		return
	if _items.is_empty() or _total <= 0.0:
		_ring_geoms = []
		_legend_rects = []
		_draw_empty_state("No radial data")
		return

	var tokens := _get_tokens()
	var font := _get_font()
	var side_legend := size.x >= 380.0
	var pad := 14.0

	var ring_area: Rect2
	var legend_rect: Rect2

	if side_legend:
		var legend_w := clampf(size.x * 0.42, 148.0, 236.0)
		ring_area = Rect2(pad, pad, maxf(44.0, size.x - legend_w - pad * 2.5), maxf(44.0, size.y - pad * 2.0))
		legend_rect = Rect2(ring_area.position.x + ring_area.size.x + 12.0, pad, legend_w, size.y - pad * 2.0)
	else:
		var tmp_legend: Array = []
		for item in _items:
			var id: Dictionary = item
			tmp_legend.append({
				"label": "%s (%s)" % [str(id["label"]), format_compact(float(id["value"]))],
				"color": id["color"],
			})
		var lh := minf(size.y * 0.40, _measure_legend_height(tmp_legend, maxf(60.0, size.x - pad * 2.0)))
		ring_area = Rect2(pad, pad, maxf(44.0, size.x - pad * 2.0), maxf(44.0, size.y - lh - pad * 2.0))
		legend_rect = Rect2(pad, ring_area.position.y + ring_area.size.y + 8.0, size.x - pad * 2.0, lh)

	_outer_r = maxf(24.0, minf(ring_area.size.x, ring_area.size.y) * 0.5 - 8.0)
	_center = ring_area.position + ring_area.size * 0.5

	# Compute concentric ring geometry preserving clean inner center readout hole
	var n := _items.size()
	var hole_ratio := 0.36 if n <= 5 else (0.30 if n <= 7 else 0.24)
	_inner_hole_r = clampf(_outer_r * hole_ratio, 18.0, _outer_r * 0.48)
	var usable_span := maxf(8.0, _outer_r - _inner_hole_r)
	var gap := clampf(usable_span * 0.06, 2.5, 6.0) if n <= 6 else 2.0
	var max_visible := n
	var thick := (usable_span - gap * float(maxi(0, n - 1))) / float(maxi(1, n))
	if thick < 3.5:
		gap = 1.5
		max_visible = maxi(1, int(floorf((usable_span + gap) / (3.5 + gap))))
		thick = (usable_span - gap * float(maxi(0, max_visible - 1))) / float(max_visible)
	thick = clampf(thick, 3.5, 16.0)

	# Re-center band neatly toward outer edge so rings stay balanced
	var track_col := Color(1.0, 1.0, 1.0, 0.075) if tokens.is_dark() else Color(0.0392, 0.0392, 0.0471, 0.07)
	var bg_surf := tokens.surface()

	_ring_geoms = []
	for i in range(mini(n, max_visible)):
		var item: Dictionary = _items[i]
		var r_mid := _outer_r - thick * 0.5 - float(i) * (thick + gap)
		if r_mid - thick * 0.5 < 10.0:
			break
		_ring_geoms.append({
			"index": i,
			"r_mid": r_mid,
			"thick": thick,
			"hit_in": maxf(0.0, r_mid - thick * 0.5 - gap * 0.45),
			"hit_out": r_mid + thick * 0.5 + gap * 0.45,
		})

		var is_hl := (_is_hovered and _hovered_index == i)
		var is_dim := (_is_hovered and _hovered_index >= 0 and _hovered_index != i)

		# Full 360 background track
		draw_arc(_center, r_mid, 0.0, TAU, _ARC_SEGMENTS, track_col, thick, true)

		# Filled arc from 12 o'clock clockwise
		var base_col: Color = item["color"]
		var draw_col := base_col
		if is_hl:
			draw_col = base_col.lightened(0.10)
			# Soft hover glow halo beneath active ring
			var glow_col := Color(base_col.r, base_col.g, base_col.b, 0.22)
			draw_arc(_center, r_mid, _START_ANGLE, _START_ANGLE + float(item["frac"]) * TAU, _ARC_SEGMENTS, glow_col, thick + 5.0, true)
		elif is_dim:
			# Lerp toward surface instead of lowering alpha so rounded end caps stay seamless!
			draw_col = base_col.lerp(bg_surf, 0.45)

		var sweep := float(item["frac"]) * TAU
		if sweep > 0.001:
			_draw_rounded_arc(_center, r_mid, _START_ANGLE, sweep, thick, draw_col)

	# Compute actual inner clearance radius for center summary readout
	var actual_inner := _inner_hole_r
	if not _ring_geoms.is_empty():
		var last_rg: Dictionary = _ring_geoms[_ring_geoms.size() - 1]
		actual_inner = maxf(12.0, float(last_rg["r_mid"]) - float(last_rg["thick"]) * 0.5 - 4.0)

	# Center summary readout (hovered item or total)
	if actual_inner >= 18.0:
		var primary_text := format_compact(_total)
		var sub_text := "Total"
		if _is_hovered and _hovered_index >= 0 and _hovered_index < _items.size():
			var hi: Dictionary = _items[_hovered_index]
			primary_text = format_compact(float(hi["value"]))
			sub_text = _truncate_text(font, str(hi["label"]), actual_inner * 1.75, _FONT_AXIS)

		var val_font_sz := 18 if actual_inner >= 42.0 else (14 if actual_inner >= 28.0 else 11)
		var readout_w := actual_inner * 1.88
		var show_sub := actual_inner >= 24.0
		var val_y := _center.y - (7.0 if show_sub else 0.0)

		_draw_text_centered_y(
			font,
			_center.x - readout_w * 0.5,
			val_y,
			_truncate_text(font, primary_text, readout_w, val_font_sz),
			HORIZONTAL_ALIGNMENT_CENTER,
			readout_w,
			val_font_sz,
			tokens.text_primary()
		)
		if show_sub:
			_draw_text_centered_y(
				font,
				_center.x - readout_w * 0.5,
				val_y + float(val_font_sz) * 0.95,
				sub_text,
				HORIZONTAL_ALIGNMENT_CENTER,
				readout_w,
				10 if actual_inner < 32.0 else _FONT_AXIS,
				tokens.text_secondary()
			)

	# Responsive right / bottom swatch legend
	_legend_rects = []
	if side_legend:
		_draw_side_legend(font, tokens, legend_rect)
	else:
		var legend_items: Array = []
		for item in _items:
			var id: Dictionary = item
			legend_items.append({
				"label": "%s (%s)" % [str(id["label"]), format_compact(float(id["value"]))],
				"color": id["color"],
			})
		_draw_legend(legend_items, legend_rect.position, legend_rect.size.x)

	# Floating hover tooltip
	if _is_hovered and _hovered_index >= 0 and _hovered_index < _items.size():
		var hi: Dictionary = _items[_hovered_index]
		var rows: Array = [
			{
				"color": hi["color"],
				"label": "Value",
				"value": format_compact(float(hi["value"])),
			},
			{
				"color": tokens.text_secondary(),
				"label": "Share",
				"value": "%.1f%%" % float(hi["pct"]),
			},
		]
		var ring_pct := float(hi["frac"]) * 100.0
		if absf(ring_pct - float(hi["pct"])) >= 0.5:
			rows.append({
				"color": tokens.text_tertiary(),
				"label": "Ring Fill",
				"value": "%.0f%%" % ring_pct,
			})
		_draw_tooltip(_hover_pos, str(hi["label"]), rows)


func _draw_side_legend(font: Font, tokens: _OpenUITheme, rect: Rect2) -> void:
	var row_h := 24.0
	var max_rows := maxi(1, int(floorf(rect.size.y / row_h)))
	var visible := mini(_items.size(), max_rows)
	var total_h := float(visible) * row_h
	var start_y := rect.position.y + maxf(0.0, (rect.size.y - total_h) * 0.5)

	for i in range(visible):
		var item: Dictionary = _items[i]
		var y := start_y + float(i) * row_h
		var cy := y + row_h * 0.5
		var row_rect := Rect2(rect.position.x - 4.0, y + 1.0, rect.size.x + 8.0, row_h - 2.0)
		_legend_rects.append({"index": i, "rect": row_rect})

		var is_hl := (_is_hovered and _hovered_index == i)
		if is_hl:
			var hl_bg := Color(1.0, 1.0, 1.0, 0.06) if tokens.is_dark() else Color(0.0, 0.0, 0.0, 0.04)
			_draw_rounded_rect(row_rect, hl_bg, 6.0, 6.0, 6.0, 6.0)

		var sw_col: Color = item["color"]
		_draw_rounded_rect(Rect2(rect.position.x, cy - 4.5, 9.0, 9.0), sw_col, 3.0, 3.0, 3.0, 3.0)

		var val_str := format_compact(float(item["value"]))
		var val_w := font.get_string_size(val_str, HORIZONTAL_ALIGNMENT_LEFT, -1, _FONT_LEGEND).x if font != null else 38.0
		var lbl_w := maxf(24.0, rect.size.x - 16.0 - val_w - 8.0)

		_draw_text_centered_y(
			font,
			rect.position.x + 15.0,
			cy,
			_truncate_text(font, str(item["label"]), lbl_w, _FONT_LEGEND),
			HORIZONTAL_ALIGNMENT_LEFT,
			lbl_w,
			_FONT_LEGEND,
			tokens.text_primary() if is_hl else tokens.text_secondary()
		)
		_draw_text_centered_y(
			font,
			rect.position.x + rect.size.x - val_w - 2.0,
			cy,
			val_str,
			HORIZONTAL_ALIGNMENT_RIGHT,
			val_w + 2.0,
			_FONT_LEGEND,
			tokens.text_primary()
		)
