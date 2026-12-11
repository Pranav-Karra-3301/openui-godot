class_name OpenUIBarChartWidget
extends "res://addons/openui/components/charts/openui_chart_base.gd"
## Native Godot 4 _draw() Bar Chart supporting vertical/horizontal and grouped/stacked variants,
## rounded bar corners, gridlines, compact axis labels, legend, and interactive hover tooltips.

var _labels: Array = []
var _series: Array = []
var _variant: String = "grouped"
var _horizontal: bool = false
var _x_label: String = ""
var _y_label: String = ""

var _plot_rect: Rect2 = Rect2()
var _category_count: int = 0
var _hovered_category: int = -1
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

	var v := str(options.get("variant", "grouped")).strip_edges().to_lower()
	_variant = "stacked" if v == "stacked" else "grouped"
	_horizontal = bool(options.get("horizontal", false))
	_x_label = str(options.get("x_label", options.get("xLabel", "")))
	_y_label = str(options.get("y_label", options.get("yLabel", "")))

	# Determine category count across labels and all series
	var max_len := _labels.size()
	for s in _series:
		var vals: Array = (s as Dictionary)["values"]
		max_len = maxi(max_len, vals.size())
	_category_count = max_len

	if _hovered_category >= _category_count:
		_hovered_category = -1

	queue_redraw()


func _on_hover_moved(pos: Vector2) -> void:
	_hovered_category = _hit_test_category(pos)


func _on_hover_cleared() -> void:
	_hovered_category = -1


static func _clamped_bar_radius(width: float, height: float) -> float:
	if width < 2.0 or height < 2.0:
		return 0.0
	return minf(4.0, minf(width * 0.35, height * 0.45))


func _hit_test_category(pos: Vector2) -> int:
	if _category_count <= 0 or _plot_rect.size.x <= 1.0 or _plot_rect.size.y <= 1.0:
		return -1
	if not _plot_rect.has_point(pos):
		return -1
	if _horizontal:
		var rel_y := pos.y - _plot_rect.position.y
		var band_h := _plot_rect.size.y / float(_category_count)
		return clampi(int(floorf(rel_y / band_h)), 0, _category_count - 1)
	var rel_x := pos.x - _plot_rect.position.x
	var band_w := _plot_rect.size.x / float(_category_count)
	return clampi(int(floorf(rel_x / band_w)), 0, _category_count - 1)


func _compute_value_bounds() -> Dictionary:
	var has_any := false
	var min_v := 0.0
	var max_v := 0.0

	if _variant == "stacked":
		for c in range(_category_count):
			var pos_sum := 0.0
			var neg_sum := 0.0
			for s in _series:
				var vals: Array = (s as Dictionary)["values"]
				if c < vals.size() and vals[c] != null:
					var fv := clampf(float(vals[c]), -_MAX_SAFE_COORD, _MAX_SAFE_COORD)
					has_any = true
					if fv >= 0.0:
						pos_sum = clampf(pos_sum + fv, -_MAX_SAFE_COORD, _MAX_SAFE_COORD)
					else:
						neg_sum = clampf(neg_sum + fv, -_MAX_SAFE_COORD, _MAX_SAFE_COORD)
			min_v = minf(min_v, neg_sum)
			max_v = maxf(max_v, pos_sum)
	else:
		for s in _series:
			var vals: Array = (s as Dictionary)["values"]
			for v in vals:
				if v != null:
					var fv := clampf(float(v), -_MAX_SAFE_COORD, _MAX_SAFE_COORD)
					has_any = true
					min_v = minf(min_v, fv)
					max_v = maxf(max_v, fv)

	return {"has_any": has_any, "min": min_v, "max": max_v}


func _draw() -> void:
	if size.x < 24.0 or size.y < 24.0:
		return
	var bounds := _compute_value_bounds()
	if _category_count <= 0 or _series.is_empty() or not bounds["has_any"]:
		_draw_empty_state("No chart data")
		return

	var tokens := _get_tokens()
	var font := _get_font()
	var scale := compute_nice_scale(float(bounds["min"]), float(bounds["max"]), 5, true)
	_last_scale = scale
	var ticks: Array = scale["ticks"]
	var scale_min := float(scale["min"])
	var scale_max := float(scale["max"])
	var scale_span := scale_max - scale_min
	if not is_finite(scale_span) or scale_span <= 0.0:
		scale_min = 0.0
		scale_max = 1.0
		scale_span = 1.0

	# Build legend items
	var legend_items: Array = []
	if _series.size() > 1 or (_series.size() == 1 and str((_series[0] as Dictionary)["name"]) != "Value"):
		for i in range(_series.size()):
			var s: Dictionary = _series[i]
			legend_items.append({
				"label": str(s["name"]),
				"color": _series_color(i, s),
			})

	var pad_top := 12.0
	var pad_right := 16.0
	var legend_h := _measure_legend_height(legend_items, maxf(60.0, size.x - 24.0))
	if legend_h > 0.0:
		_draw_legend(legend_items, Vector2(12.0, pad_top), maxf(60.0, size.x - 24.0))
		pad_top += legend_h + 4.0

	if _horizontal:
		_draw_horizontal(font, tokens, ticks, scale_min, scale_max, scale_span, pad_top, pad_right)
	else:
		_draw_vertical(font, tokens, ticks, scale_min, scale_max, scale_span, pad_top, pad_right)

	# Interactive tooltip
	if _is_hovered and _hovered_category >= 0 and _hovered_category < _category_count:
		var cat_label: String = str(_labels[_hovered_category]) if _hovered_category < _labels.size() else ("#%d" % (_hovered_category + 1))
		var rows: Array = []
		var stack_total := 0.0
		var valid_count := 0
		for i in range(_series.size()):
			var s: Dictionary = _series[i]
			var vals: Array = s["values"]
			var v: Variant = vals[_hovered_category] if _hovered_category < vals.size() else null
			var val_str := "—"
			if v != null:
				val_str = format_compact(float(v))
				stack_total += float(v)
				valid_count += 1
			rows.append({
				"color": _series_color(i, s),
				"label": str(s["name"]),
				"value": val_str,
			})
		if _variant == "stacked" and _series.size() > 1 and valid_count > 1:
			rows.append({
				"color": tokens.text_primary(),
				"label": "Total",
				"value": format_compact(stack_total),
			})
		_draw_tooltip(_hover_pos, cat_label, rows)


func _draw_vertical(
	font: Font,
	tokens: _OpenUITheme,
	ticks: Array,
	scale_min: float,
	scale_max: float,
	scale_span: float,
	pad_top: float,
	pad_right: float
) -> void:
	# Measure widest Y tick label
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

	var zero_t := _safe_norm(0.0, scale_min, scale_max)
	var zero_y := pad_top + plot_h * (1.0 - zero_t)

	# Horizontal gridlines + Y tick labels
	for t in ticks:
		var tv := float(t)
		var norm := _safe_norm(tv, scale_min, scale_max)
		var y := pad_top + plot_h * (1.0 - norm)
		if not is_finite(y):
			continue
		var is_zero := is_zero_approx(tv)
		var line_color := tokens.border_interactive() if is_zero else tokens.grid_line()
		draw_line(Vector2(pad_left, y), Vector2(pad_left + plot_w, y), line_color, 1.0, false)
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

	# Y-axis title (rotated)
	if not _y_label.is_empty() and font != null:
		var title_x := 12.0
		var title_cy := pad_top + plot_h * 0.5
		draw_set_transform(Vector2(title_x, title_cy), -PI * 0.5)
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

	var band_w := plot_w / float(_category_count)
	var group_pad := clampf(band_w * 0.18, 4.0, 22.0)
	var usable_w := maxf(4.0, band_w - group_pad * 2.0)

	# Hover band highlight
	if _is_hovered and _hovered_category >= 0 and _hovered_category < _category_count:
		var hx := pad_left + float(_hovered_category) * band_w
		var hover_bg := Color(1.0, 1.0, 1.0, 0.04) if tokens.is_dark() else Color(0.0, 0.0, 0.0, 0.04)
		draw_rect(Rect2(hx, pad_top, band_w, plot_h), hover_bg, true)

	# Draw bars
	var s_count := _series.size()
	for c in range(_category_count):
		var band_x := pad_left + float(c) * band_w
		var is_cat_hovered := (_is_hovered and _hovered_category == c)

		if _variant == "stacked":
			var bar_w := minf(usable_w, 56.0)
			var bar_x := band_x + (band_w - bar_w) * 0.5
			var pos_acc := 0.0
			var neg_acc := 0.0

			# Find topmost positive and bottommost negative indices for rounded end caps
			var last_pos_idx := -1
			var last_neg_idx := -1
			for si in range(s_count):
				var vals: Array = (_series[si] as Dictionary)["values"]
				if c < vals.size() and vals[c] != null:
					var fv := float(vals[c])
					if fv > 0.0:
						last_pos_idx = si
					elif fv < 0.0:
						last_neg_idx = si

			for si in range(s_count):
				var s: Dictionary = _series[si]
				var vals: Array = s["values"]
				if c >= vals.size() or vals[c] == null:
					continue
				var fv := float(vals[c])
				if is_zero_approx(fv):
					continue
				var col := _series_color(si, s)
				if is_cat_hovered:
					col = col.lightened(0.08)

				var y0 := 0.0
				var y1 := 0.0
				if fv > 0.0:
					y0 = pad_top + plot_h * (1.0 - _safe_norm(pos_acc, scale_min, scale_max))
					pos_acc = clampf(pos_acc + clampf(fv, -_MAX_SAFE_COORD, _MAX_SAFE_COORD), -_MAX_SAFE_COORD, _MAX_SAFE_COORD)
					y1 = pad_top + plot_h * (1.0 - _safe_norm(pos_acc, scale_min, scale_max))
				else:
					y0 = pad_top + plot_h * (1.0 - _safe_norm(neg_acc, scale_min, scale_max))
					neg_acc = clampf(neg_acc + clampf(fv, -_MAX_SAFE_COORD, _MAX_SAFE_COORD), -_MAX_SAFE_COORD, _MAX_SAFE_COORD)
					y1 = pad_top + plot_h * (1.0 - _safe_norm(neg_acc, scale_min, scale_max))

				if not is_finite(y0) or not is_finite(y1):
					continue
				var rect := Rect2(bar_x, minf(y0, y1), bar_w, absf(y1 - y0))
				var bar_r := _clamped_bar_radius(rect.size.x, rect.size.y)
				var r_top := bar_r if (fv > 0.0 and si == last_pos_idx) else 0.0
				var r_bot := bar_r if (fv < 0.0 and si == last_neg_idx) else 0.0
				_draw_rounded_rect(rect, col, r_top, r_top, r_bot, r_bot)
		else:
			var inner_gap := 3.0 if s_count > 1 else 0.0
			var bar_w := minf(48.0, maxf(3.0, (usable_w - inner_gap * float(s_count - 1)) / float(s_count)))
			var total_bars_w := bar_w * float(s_count) + inner_gap * float(s_count - 1)
			var start_x := band_x + (band_w - total_bars_w) * 0.5

			for si in range(s_count):
				var s: Dictionary = _series[si]
				var vals: Array = s["values"]
				if c >= vals.size() or vals[c] == null:
					continue
				var fv := float(vals[c])
				var norm := _safe_norm(fv, scale_min, scale_max)
				var val_y := pad_top + plot_h * (1.0 - norm)
				if not is_finite(val_y):
					continue
				var bx := start_x + float(si) * (bar_w + inner_gap)
				var top_y := minf(val_y, zero_y)
				var h := absf(zero_y - val_y)
				if h < 1.0 and not is_zero_approx(fv):
					h = 1.0
				var col := _series_color(si, s)
				if is_cat_hovered:
					col = col.lightened(0.08)
				var r := _clamped_bar_radius(bar_w, h)
				if fv >= 0.0:
					_draw_rounded_rect(Rect2(bx, top_y, bar_w, h), col, r, r, 0.0, 0.0)
				else:
					_draw_rounded_rect(Rect2(bx, top_y, bar_w, h), col, 0.0, 0.0, r, r)

		# X-axis category label (thin labels when dense)
		var label_step := maxi(1, int(ceilf(44.0 / maxf(1.0, band_w))))
		if c % label_step == 0:
			var lbl: String = str(_labels[c]) if c < _labels.size() else str(c + 1)
			var max_lw := band_w * float(label_step) - 4.0
			_draw_text_centered_y(
				font,
				band_x,
				pad_top + plot_h + 14.0,
				_truncate_text(font, lbl, max_lw, _FONT_AXIS),
				HORIZONTAL_ALIGNMENT_CENTER,
				band_w,
				_FONT_AXIS,
				tokens.text_primary() if is_cat_hovered else tokens.text_secondary()
			)


func _draw_horizontal(
	font: Font,
	tokens: _OpenUITheme,
	ticks: Array,
	scale_min: float,
	scale_max: float,
	scale_span: float,
	pad_top: float,
	pad_right: float
) -> void:
	# Measure widest category label for left margin
	var max_cat_w := 36.0
	if font != null:
		for c in range(_category_count):
			var lbl: String = str(_labels[c]) if c < _labels.size() else str(c + 1)
			var lw := font.get_string_size(lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, _FONT_AXIS).x
			max_cat_w = maxf(max_cat_w, lw)
	max_cat_w = minf(max_cat_w, size.x * 0.32)

	var pad_left := max_cat_w + 16.0 + (18.0 if not _y_label.is_empty() else 0.0)
	var pad_bottom := 28.0 + (18.0 if not _x_label.is_empty() else 0.0)
	var plot_w := maxf(20.0, size.x - pad_left - pad_right)
	var plot_h := maxf(20.0, size.y - pad_top - pad_bottom)
	_plot_rect = Rect2(pad_left, pad_top, plot_w, plot_h)

	var zero_t := _safe_norm(0.0, scale_min, scale_max)
	var zero_x := pad_left + plot_w * zero_t

	# Vertical gridlines + X tick labels
	for t in ticks:
		var tv := float(t)
		var norm := _safe_norm(tv, scale_min, scale_max)
		var x := pad_left + plot_w * norm
		if not is_finite(x):
			continue
		var is_zero := is_zero_approx(tv)
		var line_color := tokens.border_interactive() if is_zero else tokens.grid_line()
		draw_line(Vector2(x, pad_top), Vector2(x, pad_top + plot_h), line_color, 1.0, false)
		_draw_text_centered_y(
			font,
			x - 28.0,
			pad_top + plot_h + 14.0,
			format_compact(tv),
			HORIZONTAL_ALIGNMENT_CENTER,
			56.0,
			_FONT_AXIS,
			tokens.text_secondary()
		)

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

	var band_h := plot_h / float(_category_count)
	var group_pad := clampf(band_h * 0.18, 3.0, 14.0)
	var usable_h := maxf(4.0, band_h - group_pad * 2.0)

	if _is_hovered and _hovered_category >= 0 and _hovered_category < _category_count:
		var hy := pad_top + float(_hovered_category) * band_h
		var hover_bg := Color(1.0, 1.0, 1.0, 0.04) if tokens.is_dark() else Color(0.0, 0.0, 0.0, 0.04)
		draw_rect(Rect2(pad_left, hy, plot_w, band_h), hover_bg, true)

	var s_count := _series.size()
	for c in range(_category_count):
		var band_y := pad_top + float(c) * band_h
		var is_cat_hovered := (_is_hovered and _hovered_category == c)

		var lbl: String = str(_labels[c]) if c < _labels.size() else str(c + 1)
		_draw_text_centered_y(
			font,
			pad_left - max_cat_w - 8.0,
			band_y + band_h * 0.5,
			_truncate_text(font, lbl, max_cat_w, _FONT_AXIS),
			HORIZONTAL_ALIGNMENT_RIGHT,
			max_cat_w,
			_FONT_AXIS,
			tokens.text_primary() if is_cat_hovered else tokens.text_secondary()
		)

		if _variant == "stacked":
			var bar_h := minf(usable_h, 32.0)
			var bar_y := band_y + (band_h - bar_h) * 0.5
			var pos_acc := 0.0
			var neg_acc := 0.0

			var last_pos_idx := -1
			var last_neg_idx := -1
			for si in range(s_count):
				var vals: Array = (_series[si] as Dictionary)["values"]
				if c < vals.size() and vals[c] != null:
					var fv := float(vals[c])
					if fv > 0.0:
						last_pos_idx = si
					elif fv < 0.0:
						last_neg_idx = si

			for si in range(s_count):
				var s: Dictionary = _series[si]
				var vals: Array = s["values"]
				if c >= vals.size() or vals[c] == null:
					continue
				var fv := float(vals[c])
				if is_zero_approx(fv):
					continue
				var col := _series_color(si, s)
				if is_cat_hovered:
					col = col.lightened(0.08)
				var x0 := 0.0
				var x1 := 0.0
				if fv > 0.0:
					x0 = pad_left + plot_w * _safe_norm(pos_acc, scale_min, scale_max)
					pos_acc = clampf(pos_acc + clampf(fv, -_MAX_SAFE_COORD, _MAX_SAFE_COORD), -_MAX_SAFE_COORD, _MAX_SAFE_COORD)
					x1 = pad_left + plot_w * _safe_norm(pos_acc, scale_min, scale_max)
				else:
					x0 = pad_left + plot_w * _safe_norm(neg_acc, scale_min, scale_max)
					neg_acc = clampf(neg_acc + clampf(fv, -_MAX_SAFE_COORD, _MAX_SAFE_COORD), -_MAX_SAFE_COORD, _MAX_SAFE_COORD)
					x1 = pad_left + plot_w * _safe_norm(neg_acc, scale_min, scale_max)

				if not is_finite(x0) or not is_finite(x1):
					continue
				var rect := Rect2(minf(x0, x1), bar_y, absf(x1 - x0), bar_h)
				var bar_r := _clamped_bar_radius(rect.size.x, rect.size.y)
				var r_right := bar_r if (fv > 0.0 and si == last_pos_idx) else 0.0
				var r_left := bar_r if (fv < 0.0 and si == last_neg_idx) else 0.0
				_draw_rounded_rect(rect, col, r_left, r_right, r_right, r_left)
		else:
			var inner_gap := 2.0 if s_count > 1 else 0.0
			var bar_h := minf(28.0, maxf(3.0, (usable_h - inner_gap * float(s_count - 1)) / float(s_count)))
			var total_bars_h := bar_h * float(s_count) + inner_gap * float(s_count - 1)
			var start_y := band_y + (band_h - total_bars_h) * 0.5

			for si in range(s_count):
				var s: Dictionary = _series[si]
				var vals: Array = s["values"]
				if c >= vals.size() or vals[c] == null:
					continue
				var fv := float(vals[c])
				var norm := _safe_norm(fv, scale_min, scale_max)
				var val_x := pad_left + plot_w * norm
				if not is_finite(val_x):
					continue
				var by := start_y + float(si) * (bar_h + inner_gap)
				var left_x := minf(val_x, zero_x)
				var w := absf(val_x - zero_x)
				if w < 1.0 and not is_zero_approx(fv):
					w = 1.0
				var col := _series_color(si, s)
				if is_cat_hovered:
					col = col.lightened(0.08)
				var r := _clamped_bar_radius(w, bar_h)
				if fv >= 0.0:
					_draw_rounded_rect(Rect2(left_x, by, w, bar_h), col, 0.0, r, r, 0.0)
				else:
					_draw_rounded_rect(Rect2(left_x, by, w, bar_h), col, r, 0.0, 0.0, r)
