class_name OpenUISingleStackedBarChartWidget
extends "res://addons/openui/components/charts/openui_chart_base.gd"
## Native Godot 4 _draw() 100% Single Horizontal Stacked Bar Chart with rounded end-caps,
## crisp 2px segment gaps, inner percentage labels for segments >= 10%, wrapped swatch
## legend with values & percentages, and interactive hover highlight + floating tooltips.

const _COMPACT_DEFAULT_HEIGHT := 124.0
const _BAR_HEIGHT := 36.0
const _BAR_OUTER_RADIUS := 8.0
const _BAR_INNER_RADIUS := 2.0
const _SEGMENT_GAP := 2.0
const _MIN_INNER_PCT := 10.0

var _segments: Array = []      # [{label: String, value: float, frac: float, pct: float, color: Color, rect: Rect2}]
var _total: float = 0.0
var _bar_rect: Rect2 = Rect2()
var _legend_rects: Array = []  # [{index: int, rect: Rect2}]
var _hovered_segment: int = -1
var _has_explicit_height: bool = false


func _init() -> void:
	super._init()
	_chart_height = _COMPACT_DEFAULT_HEIGHT
	custom_minimum_size = Vector2(220.0, _COMPACT_DEFAULT_HEIGHT)


func _notification(what: int) -> void:
	super._notification(what)
	if what == NOTIFICATION_RESIZED and not _has_explicit_height:
		_update_auto_height()


func _measure_segment_legend_height(max_width: float) -> float:
	if _segments.is_empty():
		return 0.0
	var font := _get_font()
	var x := 0.0
	var rows := 1
	var row_h := 22.0
	var gap := 14.0
	var swatch_size := 8.0
	for seg in _segments:
		var sd: Dictionary = seg
		var full_lbl := "%s  %s (%.1f%%)" % [str(sd["label"]), format_compact(float(sd["value"])), float(sd["pct"])]
		var tw := font.get_string_size(full_lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, _FONT_LEGEND).x if font != null else float(full_lbl.length() * 7)
		var item_w := swatch_size + 6.0 + tw + gap
		if x > 0.0 and x + item_w > max_width:
			rows += 1
			x = item_w
		else:
			x += item_w
	return float(rows) * row_h


func _update_auto_height() -> void:
	if _has_explicit_height or _segments.is_empty():
		return
	var avail_w := maxf(220.0, size.x - 24.0)
	var legend_h := _measure_segment_legend_height(avail_w)
	var needed_h := clampf(14.0 + _BAR_HEIGHT + 14.0 + legend_h + 12.0, 108.0, 320.0)
	if absf(custom_minimum_size.y - needed_h) > 1.0:
		_chart_height = needed_h
		custom_minimum_size = Vector2(220.0, needed_h)


func configure(
	labels: Array,
	values: Array,
	options: Dictionary = {},
	theme_tokens: _OpenUITheme = null
) -> void:
	_has_explicit_height = options.has("height") and options["height"] != null
	var eff_opts := options.duplicate()
	if not _has_explicit_height:
		eff_opts["height"] = _COMPACT_DEFAULT_HEIGHT
	_apply_theme_and_height(theme_tokens, eff_opts)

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
			lbl = "Segment %d" % (i + 1)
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
	_segments = []

	if total > 0.0 and is_finite(total):
		for idx in range(raw_items.size()):
			var item: Dictionary = raw_items[idx]
			var fv := float(item["value"])
			var frac := (fv / norm_divisor) / total
			if not is_finite(frac) or frac <= 0.0:
				continue
			_segments.append({
				"label": str(item["label"]),
				"value": fv,
				"frac": clampf(frac, 0.0, 1.0),
				"pct": clampf(frac * 100.0, 0.0, 100.0),
				"color": _series_color(idx),
				"rect": Rect2(),
			})

	if _hovered_segment >= _segments.size():
		_hovered_segment = -1

	_update_auto_height()
	queue_redraw()


func _on_hover_moved(pos: Vector2) -> void:
	_hovered_segment = _hit_test(pos)


func _on_hover_cleared() -> void:
	_hovered_segment = -1


func _hit_test(pos: Vector2) -> int:
	for i in range(_segments.size()):
		var r: Rect2 = (_segments[i] as Dictionary)["rect"]
		if r.size.x > 0.0 and r.grow_individual(1.0, 4.0, 1.0, 4.0).has_point(pos):
			return i
	for entry in _legend_rects:
		var ed: Dictionary = entry
		if (ed["rect"] as Rect2).has_point(pos):
			return int(ed["index"])
	return -1


static func _contrast_ink(bg: Color) -> Color:
	var lum := 0.299 * bg.r + 0.587 * bg.g + 0.114 * bg.b
	return Color("#0A0A0C") if lum > 0.62 else Color("#FAFAFA")


func _draw() -> void:
	if size.x < 24.0 or size.y < 24.0:
		return
	if _segments.is_empty() or _total <= 0.0:
		_bar_rect = Rect2()
		_legend_rects = []
		_draw_empty_state("No bar data")
		return

	var tokens := _get_tokens()
	var font := _get_font()
	var pad_x := 12.0
	var pad_top := 14.0
	var usable_w := maxf(32.0, size.x - pad_x * 2.0)

	var bar_h := clampf(minf(_BAR_HEIGHT, size.y * 0.42), 20.0, 44.0)
	_bar_rect = Rect2(pad_x, pad_top, usable_w, bar_h)

	# Subtle recessed track behind segments
	_draw_rounded_rect(
		_bar_rect,
		tokens.surface_sunk(),
		_BAR_OUTER_RADIUS,
		_BAR_OUTER_RADIUS,
		_BAR_OUTER_RADIUS,
		_BAR_OUTER_RADIUS
	)

	var n := _segments.size()
	var gap := _SEGMENT_GAP
	if n > 1 and float(n - 1) * gap > usable_w * 0.25:
		gap = maxf(0.5, (usable_w * 0.25) / float(n - 1))

	var total_gap := gap * float(maxi(0, n - 1))
	var fill_w := maxf(4.0, usable_w - total_gap)

	var cur_x := pad_x
	for i in range(n):
		var seg: Dictionary = _segments[i]
		var frac := float(seg["frac"])
		var seg_w := fill_w * frac
		if i == n - 1:
			seg_w = maxf(0.0, (pad_x + usable_w) - cur_x)
		if not is_finite(seg_w) or seg_w < 0.0:
			seg_w = 0.0

		var seg_rect := Rect2(cur_x, pad_top, seg_w, bar_h)
		seg["rect"] = seg_rect

		var is_hl := (_is_hovered and _hovered_segment == i)
		var is_dim := (_is_hovered and _hovered_segment >= 0 and _hovered_segment != i)
		var base_col: Color = seg["color"]
		var draw_col := base_col
		if is_hl:
			draw_col = base_col.lightened(0.09)
		elif is_dim:
			draw_col = Color(base_col.r, base_col.g, base_col.b, 0.52)

		var draw_rect := seg_rect.grow_individual(0.0, 2.5, 0.0, 2.5) if is_hl else seg_rect
		var r_left := _BAR_OUTER_RADIUS if i == 0 else _BAR_INNER_RADIUS
		var r_right := _BAR_OUTER_RADIUS if i == n - 1 else _BAR_INNER_RADIUS
		_draw_rounded_rect(draw_rect, draw_col, r_left, r_right, r_right, r_left)

		# Inner percentage label when segment >= 10% and wide enough
		var pct := float(seg["pct"])
		if pct >= _MIN_INNER_PCT and font != null:
			var pct_text := "%.0f%%" % pct
			var tw := font.get_string_size(pct_text, HORIZONTAL_ALIGNMENT_LEFT, -1, _FONT_AXIS).x
			if seg_w >= tw + 10.0:
				var ink := _contrast_ink(draw_col)
				if is_dim:
					ink.a = 0.72
				_draw_text_centered_y(
					font,
					seg_rect.position.x,
					seg_rect.position.y + seg_rect.size.y * 0.5,
					pct_text,
					HORIZONTAL_ALIGNMENT_CENTER,
					seg_rect.size.x,
					_FONT_AXIS,
					ink
				)

		cur_x += seg_w + gap

	# Wrapped swatch legend with value & percentage below bar
	var legend_start_y := pad_top + bar_h + 14.0
	_draw_wrapped_segment_legend(font, tokens, Vector2(pad_x, legend_start_y), usable_w)

	# Floating hover tooltip
	if _is_hovered and _hovered_segment >= 0 and _hovered_segment < _segments.size():
		var hs: Dictionary = _segments[_hovered_segment]
		var seg_r: Rect2 = hs["rect"]
		var anchor := _hover_pos
		if seg_r.size.x > 0.0 and not seg_r.grow(6.0).has_point(_hover_pos):
			anchor = Vector2(seg_r.position.x + seg_r.size.x * 0.5, seg_r.position.y + seg_r.size.y * 0.5)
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
		_draw_tooltip(anchor, str(hs["label"]), rows)


func _draw_wrapped_segment_legend(
	font: Font,
	tokens: _OpenUITheme,
	start_pos: Vector2,
	max_width: float
) -> void:
	_legend_rects = []
	var x := start_pos.x
	var y := start_pos.y
	var row_h := 22.0
	var gap := 14.0
	var swatch_size := 8.0

	for i in range(_segments.size()):
		var seg: Dictionary = _segments[i]
		var lbl := str(seg["label"])
		var meta_str := "%s (%.1f%%)" % [format_compact(float(seg["value"])), float(seg["pct"])]
		var full_lbl := "%s  %s" % [lbl, meta_str]
		var tw := font.get_string_size(full_lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, _FONT_LEGEND).x if font != null else float(full_lbl.length() * 7)
		var item_w := swatch_size + 6.0 + tw + 8.0

		if x > start_pos.x and (x - start_pos.x) + item_w > max_width:
			x = start_pos.x
			y += row_h

		var hit_rect := Rect2(x - 4.0, y, minf(item_w, max_width + 4.0), row_h)
		_legend_rects.append({"index": i, "rect": hit_rect})

		var is_hl := (_is_hovered and _hovered_segment == i)
		if is_hl:
			var hl_bg := Color(1.0, 1.0, 1.0, 0.06) if tokens.is_dark() else Color(0.0, 0.0, 0.0, 0.04)
			_draw_rounded_rect(hit_rect, hl_bg, 6.0, 6.0, 6.0, 6.0)

		var cy := y + row_h * 0.5
		var sw_col: Color = seg["color"]
		_draw_rounded_rect(Rect2(x, cy - swatch_size * 0.5, swatch_size, swatch_size), sw_col, 3.0, 3.0, 3.0, 3.0)

		var lbl_w := font.get_string_size(lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, _FONT_LEGEND).x if font != null else float(lbl.length() * 7)
		var max_lbl_w := maxf(24.0, max_width - swatch_size - 14.0)
		var shown_lbl := _truncate_text(font, lbl, max_lbl_w, _FONT_LEGEND)
		var shown_lbl_w := font.get_string_size(shown_lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, _FONT_LEGEND).x if font != null else lbl_w

		_draw_text_centered_y(
			font,
			x + swatch_size + 6.0,
			cy,
			shown_lbl,
			HORIZONTAL_ALIGNMENT_LEFT,
			max_lbl_w,
			_FONT_LEGEND,
			tokens.text_primary() if is_hl else tokens.text_secondary()
		)

		var meta_x := x + swatch_size + 6.0 + shown_lbl_w + 6.0
		var rem_w := (start_pos.x + max_width) - meta_x
		if rem_w >= 24.0:
			_draw_text_centered_y(
				font,
				meta_x,
				cy,
				_truncate_text(font, meta_str, rem_w, _FONT_LEGEND),
				HORIZONTAL_ALIGNMENT_LEFT,
				rem_w,
				_FONT_LEGEND,
				tokens.text_primary() if is_hl else tokens.text_tertiary()
			)

		x += item_w + gap - 8.0
