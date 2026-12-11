class_name OpenUIScatterChartWidget
extends "res://addons/openui/components/charts/openui_chart_base.gd"
## Native Godot 4 _draw() Scatter & Bubble Chart supporting multiple colored datasets,
## optional Z bubble sizing, X/Y gridlines & axis labels, legend, and interactive hover tooltips.

var _datasets: Array = []   # [{name: String, color: Color, points: [{x: float, y: float, z: Variant, label: String}]}]
var _x_label: String = ""
var _y_label: String = ""
var _has_z: bool = false
var _z_min: float = 0.0
var _z_max: float = 0.0

var _plot_rect: Rect2 = Rect2()
var _screen_points: Array = []  # [{pos: Vector2, radius: float, dataset_idx: int, point: Dictionary, color: Color}]
var _hovered_pt_idx: int = -1
var _last_x_scale: Dictionary = {}
var _last_y_scale: Dictionary = {}


func configure(
	datasets: Array,
	options: Dictionary = {},
	theme_tokens: _OpenUITheme = null
) -> void:
	_apply_theme_and_height(theme_tokens, options)

	_x_label = str(options.get("x_label", options.get("xLabel", "")))
	_y_label = str(options.get("y_label", options.get("yLabel", "")))

	_datasets = []
	_has_z = false
	_z_min = INF
	_z_max = -INF

	for di in range(datasets.size()):
		var raw_ds: Variant = datasets[di]
		if not (raw_ds is Dictionary):
			continue
		var d: Dictionary = raw_ds
		var ds_name := ""
		if d.has("name") and d["name"] != null:
			ds_name = str(d["name"])
		elif d.has("category") and d["category"] != null:
			ds_name = str(d["category"])
		elif d.has("label") and d["label"] != null:
			ds_name = str(d["label"])
		else:
			ds_name = "Dataset %d" % (di + 1)

		var raw_pts: Variant = d.get("points", d.get("data", []))
		var pts: Array = []
		if raw_pts is Array:
			for rp in raw_pts:
				var px: Variant = null
				var py: Variant = null
				var pz: Variant = null
				var plbl := ""
				if rp is Dictionary:
					var pd: Dictionary = rp
					px = _to_float_or_null(pd.get("x", null))
					py = _to_float_or_null(pd.get("y", null))
					if pd.has("z"):
						pz = _to_float_or_null(pd.get("z", null))
					if pd.has("label") and pd["label"] != null:
						plbl = str(pd["label"])
				elif rp is Array and (rp as Array).size() >= 2:
					var pa: Array = rp
					px = _to_float_or_null(pa[0])
					py = _to_float_or_null(pa[1])
					if pa.size() >= 3:
						pz = _to_float_or_null(pa[2])
				if px == null or py == null:
					continue
				if pz != null:
					var fz := float(pz)
					_has_z = true
					_z_min = minf(_z_min, fz)
					_z_max = maxf(_z_max, fz)
				pts.append({
					"x": float(px),
					"y": float(py),
					"z": pz,
					"label": plbl,
				})

		_datasets.append({
			"name": ds_name,
			"color": _series_color(di, d),
			"points": pts,
		})

	if not _has_z:
		_z_min = 0.0
		_z_max = 1.0

	_hovered_pt_idx = -1
	queue_redraw()


func _on_hover_moved(pos: Vector2) -> void:
	_hovered_pt_idx = _hit_test_point(pos)


func _on_hover_cleared() -> void:
	_hovered_pt_idx = -1


func _hit_test_point(pos: Vector2) -> int:
	if _screen_points.is_empty():
		return -1
	var best_idx := -1
	var best_dist := INF
	for i in range(_screen_points.size()):
		var sp: Dictionary = _screen_points[i]
		var pt_pos: Vector2 = sp["pos"]
		var r := float(sp["radius"])
		var d := pos.distance_to(pt_pos)
		var hit_r := maxf(r + 8.0, 16.0)
		if d <= hit_r and d < best_dist:
			best_dist = d
			best_idx = i
	return best_idx


func _bubble_radius(z_val: Variant) -> float:
	if not _has_z or z_val == null:
		return 5.0
	var fz := float(z_val)
	if not is_finite(fz) or not is_finite(_z_min) or not is_finite(_z_max) or is_equal_approx(_z_min, _z_max):
		return 9.0
	var t := _safe_norm(fz, _z_min, _z_max)
	return lerpf(5.0, 18.0, sqrt(t))


func _draw() -> void:
	if size.x < 24.0 or size.y < 24.0:
		return

	var has_any := false
	var min_x := INF
	var max_x := -INF
	var min_y := INF
	var max_y := -INF
	for ds in _datasets:
		var pts: Array = (ds as Dictionary)["points"]
		for p in pts:
			var pd: Dictionary = p
			has_any = true
			min_x = minf(min_x, float(pd["x"]))
			max_x = maxf(max_x, float(pd["x"]))
			min_y = minf(min_y, float(pd["y"]))
			max_y = maxf(max_y, float(pd["y"]))

	if not has_any:
		_screen_points = []
		_draw_empty_state("No scatter data")
		return

	var tokens := _get_tokens()
	var font := _get_font()

	# Add slight breathing room for bubbles so dots don't clip axes (clamped to avoid float overflow)
	min_x = clampf(min_x, -_MAX_SAFE_COORD, _MAX_SAFE_COORD)
	max_x = clampf(max_x, -_MAX_SAFE_COORD, _MAX_SAFE_COORD)
	min_y = clampf(min_y, -_MAX_SAFE_COORD, _MAX_SAFE_COORD)
	max_y = clampf(max_y, -_MAX_SAFE_COORD, _MAX_SAFE_COORD)

	var x_diff := max_x - min_x
	var y_diff := max_y - min_y
	var x_pad_val := x_diff * 0.06 if (is_finite(x_diff) and x_diff > 0.0) else 1.0
	var y_pad_val := y_diff * 0.08 if (is_finite(y_diff) and y_diff > 0.0) else 1.0
	if not is_finite(x_pad_val):
		x_pad_val = 1.0
	if not is_finite(y_pad_val):
		y_pad_val = 1.0
	var x_scale := compute_nice_scale(min_x - x_pad_val, max_x + x_pad_val, 5, false)
	var y_scale := compute_nice_scale(min_y - y_pad_val, max_y + y_pad_val, 5, false)
	_last_x_scale = x_scale
	_last_y_scale = y_scale

	var x_ticks: Array = x_scale["ticks"]
	var y_ticks: Array = y_scale["ticks"]
	var x_min := float(x_scale["min"])
	var x_max := float(x_scale["max"])
	var y_min := float(y_scale["min"])
	var y_max := float(y_scale["max"])

	# Legend
	var legend_items: Array = []
	for ds in _datasets:
		var d: Dictionary = ds
		legend_items.append({"label": str(d["name"]), "color": d["color"]})

	var pad_top := 12.0
	var pad_right := 18.0
	var legend_h := _measure_legend_height(legend_items, maxf(60.0, size.x - 24.0))
	if legend_h > 0.0:
		_draw_legend(legend_items, Vector2(12.0, pad_top), maxf(60.0, size.x - 24.0))
		pad_top += legend_h + 6.0

	var max_ytick_w := 28.0
	if font != null:
		for t in y_ticks:
			var tw := font.get_string_size(format_compact(float(t)), HORIZONTAL_ALIGNMENT_LEFT, -1, _FONT_AXIS).x
			max_ytick_w = maxf(max_ytick_w, tw)

	var pad_left := max_ytick_w + 16.0 + (18.0 if not _y_label.is_empty() else 0.0)
	var pad_bottom := 28.0 + (18.0 if not _x_label.is_empty() else 0.0)
	var plot_w := maxf(20.0, size.x - pad_left - pad_right)
	var plot_h := maxf(20.0, size.y - pad_top - pad_bottom)
	_plot_rect = Rect2(pad_left, pad_top, plot_w, plot_h)

	# Y gridlines & ticks
	for t in y_ticks:
		var tv := float(t)
		var y := pad_top + plot_h * (1.0 - _safe_norm(tv, y_min, y_max))
		if not is_finite(y):
			continue
		var col := tokens.border_interactive() if is_zero_approx(tv) else tokens.grid_line()
		draw_line(Vector2(pad_left, y), Vector2(pad_left + plot_w, y), col, 1.0, false)
		_draw_text_centered_y(
			font,
			pad_left - max_ytick_w - 8.0,
			y,
			format_compact(tv),
			HORIZONTAL_ALIGNMENT_RIGHT,
			max_ytick_w,
			_FONT_AXIS,
			tokens.text_secondary()
		)

	# X gridlines & ticks
	for t in x_ticks:
		var tv := float(t)
		var x := pad_left + plot_w * _safe_norm(tv, x_min, x_max)
		if not is_finite(x):
			continue
		var col := tokens.border_interactive() if is_zero_approx(tv) else tokens.grid_line()
		draw_line(Vector2(x, pad_top), Vector2(x, pad_top + plot_h), col, 1.0, false)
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

	# Axis titles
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

	# Project points into screen space
	_screen_points = []
	for di in range(_datasets.size()):
		var ds: Dictionary = _datasets[di]
		var col: Color = ds["color"]
		var pts: Array = ds["points"]
		for p in pts:
			var pd: Dictionary = p
			var sx := pad_left + plot_w * _safe_norm(float(pd["x"]), x_min, x_max)
			var sy := pad_top + plot_h * (1.0 - _safe_norm(float(pd["y"]), y_min, y_max))
			if not is_finite(sx) or not is_finite(sy):
				continue
			var r := _bubble_radius(pd["z"])
			_screen_points.append({
				"pos": Vector2(sx, sy),
				"radius": r,
				"dataset_idx": di,
				"dataset_name": str(ds["name"]),
				"point": pd,
				"color": col,
			})

	# Refresh hover index against newly projected points
	if _is_hovered:
		_hovered_pt_idx = _hit_test_point(_hover_pos)
	else:
		_hovered_pt_idx = -1

	# Hairline guides for hovered point
	if _is_hovered and _hovered_pt_idx >= 0 and _hovered_pt_idx < _screen_points.size():
		var hsp: Dictionary = _screen_points[_hovered_pt_idx]
		var hp: Vector2 = hsp["pos"]
		draw_line(Vector2(hp.x, pad_top), Vector2(hp.x, pad_top + plot_h), tokens.border_emphasis(), 1.0, false)
		draw_line(Vector2(pad_left, hp.y), Vector2(pad_left + plot_w, hp.y), tokens.border_emphasis(), 1.0, false)

	# Draw scatter / bubble marks
	for i in range(_screen_points.size()):
		var sp: Dictionary = _screen_points[i]
		var pt_pos: Vector2 = sp["pos"]
		var r := float(sp["radius"])
		var col: Color = sp["color"]
		var is_hl := (_is_hovered and _hovered_pt_idx == i)

		if is_hl:
			draw_circle(pt_pos, r + 5.0, Color(col.r, col.g, col.b, 0.24), true, -1.0, true)
			draw_circle(pt_pos, r + 1.0, Color(col.r, col.g, col.b, 0.90), true, -1.0, true)
			draw_arc(pt_pos, r + 1.0, 0.0, TAU, 40, tokens.text_primary(), 1.75, true)
		else:
			var fill_alpha := 0.58 if _has_z else 0.78
			draw_circle(pt_pos, r, Color(col.r, col.g, col.b, fill_alpha), true, -1.0, true)
			draw_arc(pt_pos, r, 0.0, TAU, 36, col, 1.4, true)

	# Hover tooltip
	if _is_hovered and _hovered_pt_idx >= 0 and _hovered_pt_idx < _screen_points.size():
		var hsp: Dictionary = _screen_points[_hovered_pt_idx]
		var pd: Dictionary = hsp["point"]
		var col: Color = hsp["color"]
		var title := str(hsp["dataset_name"])
		if not str(pd.get("label", "")).is_empty():
			title = "%s — %s" % [title, str(pd["label"])]
		var x_name := _x_label if not _x_label.is_empty() else "X"
		var y_name := _y_label if not _y_label.is_empty() else "Y"
		var rows := [
			{"color": col, "label": x_name, "value": format_compact(float(pd["x"]))},
			{"color": col, "label": y_name, "value": format_compact(float(pd["y"]))},
		]
		if pd["z"] != null:
			rows.append({"color": tokens.text_secondary(), "label": "Size", "value": format_compact(float(pd["z"]))})
		_draw_tooltip(hsp["pos"], title, rows)
