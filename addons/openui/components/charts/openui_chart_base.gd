class_name OpenUIChartBase
extends Control
## Base class for native Godot 4 _draw() OpenUI chart widgets.
## Depends ONLY on OpenUITheme (zero dependencies on `lang/` or `runtime/`).

const _OpenUITheme = preload("res://addons/openui/theme/openui_theme.gd")

const _DEFAULT_HEIGHT := 260.0
const _MAX_SAFE_COORD := 1e100
const _FONT_AXIS := 11
const _FONT_TITLE := 12
const _FONT_LEGEND := 12
const _FONT_TOOLTIP_TITLE := 12
const _FONT_TOOLTIP_ROW := 11

var _theme_tokens: _OpenUITheme = null
var _hover_pos: Vector2 = Vector2(-1.0, -1.0)
var _is_hovered: bool = false
var _chart_height: float = _DEFAULT_HEIGHT


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_PASS
	clip_contents = false
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	custom_minimum_size = Vector2(220.0, _DEFAULT_HEIGHT)


func _notification(what: int) -> void:
	if what == NOTIFICATION_MOUSE_EXIT:
		if _is_hovered:
			_is_hovered = false
			_hover_pos = Vector2(-1.0, -1.0)
			_on_hover_cleared()
			queue_redraw()
	elif what == NOTIFICATION_RESIZED:
		queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		_hover_pos = mm.position
		_is_hovered = true
		_on_hover_moved(_hover_pos)
		queue_redraw()


## Subclasses override to update hover target state.
func _on_hover_moved(_pos: Vector2) -> void:
	pass


## Subclasses override to clear hover target state.
func _on_hover_cleared() -> void:
	pass


func _apply_theme_and_height(theme_tokens: _OpenUITheme, options: Dictionary) -> void:
	if theme_tokens != null:
		_theme_tokens = theme_tokens
	elif _theme_tokens == null:
		_theme_tokens = _OpenUITheme.new("dark")

	var h_val: Variant = options.get("height", _DEFAULT_HEIGHT)
	var h := _to_float_or_null(h_val)
	if h != null and float(h) >= 80.0:
		_chart_height = clampf(float(h), 80.0, 1200.0)
	else:
		_chart_height = _DEFAULT_HEIGHT
	custom_minimum_size = Vector2(220.0, _chart_height)


func _get_tokens() -> _OpenUITheme:
	if _theme_tokens == null:
		_theme_tokens = _OpenUITheme.new("dark")
	return _theme_tokens


func _get_font() -> Font:
	var f := get_theme_default_font()
	if f == null:
		f = ThemeDB.fallback_font
	return f


func _series_color(index: int, item_dict: Variant = null) -> Color:
	if item_dict is Dictionary:
		var raw_c: Variant = (item_dict as Dictionary).get("color", null)
		if raw_c is Color:
			return raw_c
		if raw_c is String and not String(raw_c).strip_edges().is_empty():
			var c_str := String(raw_c).strip_edges()
			if Color.html_is_valid(c_str):
				return Color.html(c_str)
	return _get_tokens().series_color(index)


# ------------------------------------------------------------------------------
# Safe Data Coercion & Series Normalization
# ------------------------------------------------------------------------------
static func _to_float_or_null(v: Variant) -> Variant:
	match typeof(v):
		TYPE_INT:
			return float(v)
		TYPE_FLOAT:
			var fv: float = v
			if is_nan(fv) or is_inf(fv):
				return null
			return fv
		TYPE_STRING:
			var s := String(v).strip_edges()
			if s.is_valid_float():
				var parsed := s.to_float()
				if not is_nan(parsed) and not is_inf(parsed):
					return parsed
			return null
		_:
			return null


static func _normalize_series_list(series: Array) -> Array:
	## Normalizes series entries into [{name: String, values: Array, color: Variant}]
	## safely tolerating streaming partial items, `data` or `values` keys, or raw numeric arrays.
	var out: Array = []
	if series.is_empty():
		return out

	# Support passing a bare numeric array [10, 20, 30] as a single series
	var all_scalar := true
	for item in series:
		if item is Dictionary or item is Array:
			all_scalar = false
			break
	if all_scalar:
		var vals: Array = []
		for item in series:
			vals.append(_to_float_or_null(item))
		out.append({"name": "Value", "values": vals, "color": null})
		return out

	for i in range(series.size()):
		var item: Variant = series[i]
		if item is Dictionary:
			var d: Dictionary = item
			var s_name := ""
			if d.has("name") and d["name"] != null:
				s_name = str(d["name"])
			elif d.has("category") and d["category"] != null:
				s_name = str(d["category"])
			elif d.has("label") and d["label"] != null:
				s_name = str(d["label"])
			else:
				s_name = "Series %d" % (i + 1)

			var raw_vals: Variant = d.get("values", d.get("data", []))
			var vals: Array = []
			if raw_vals is Array:
				for rv in raw_vals:
					vals.append(_to_float_or_null(rv))
			out.append({
				"name": s_name,
				"values": vals,
				"color": d.get("color", null),
			})
		elif item is Array:
			var vals: Array = []
			for rv in item:
				vals.append(_to_float_or_null(rv))
			out.append({"name": "Series %d" % (i + 1), "values": vals, "color": null})
	return out


# ------------------------------------------------------------------------------
# Number Formatting & Nice Axis Ticks (Heckbert Algorithm)
# ------------------------------------------------------------------------------
static func format_compact(value: float) -> String:
	if not is_finite(value):
		return "0"
	var abs_v := absf(value)
	var sign_str := "-" if value < 0.0 else ""
	if abs_v >= 1_000_000_000_000_000.0:
		var exp := int(floorf(log(abs_v) / log(10.0)))
		var scale_pow := pow(10.0, float(exp))
		if not is_finite(scale_pow) or scale_pow <= 0.0:
			return sign_str + "1e%d" % exp
		var mant := abs_v / scale_pow
		if not is_finite(mant):
			return sign_str + "1e%d" % exp
		return "%s%se%d" % [sign_str, _trim_decimals("%.1f" % mant), exp]
	if abs_v >= 1_000_000_000.0:
		return sign_str + _trim_decimals("%.1f" % (abs_v / 1_000_000_000.0)) + "B"
	if abs_v >= 1_000_000.0:
		return sign_str + _trim_decimals("%.1f" % (abs_v / 1_000_000.0)) + "M"
	if abs_v >= 1_000.0:
		return sign_str + _trim_decimals("%.1f" % (abs_v / 1_000.0)) + "K"
	if abs_v < 0.00001:
		return "0"
	if absf(value - roundf(value)) < 0.0005:
		return "%d" % int(roundf(value))
	if abs_v >= 10.0:
		return sign_str + _trim_decimals("%.1f" % abs_v)
	return sign_str + _trim_decimals("%.2f" % abs_v)


static func _trim_decimals(s: String) -> String:
	if not s.contains("."):
		return s
	var trimmed := s
	while trimmed.ends_with("0"):
		trimmed = trimmed.substr(0, trimmed.length() - 1)
	if trimmed.ends_with("."):
		trimmed = trimmed.substr(0, trimmed.length() - 1)
	return trimmed


static func _nice_num(range_val: float, round_result: bool) -> float:
	if not is_finite(range_val) or range_val <= 0.0:
		return 1.0
	var exponent := floorf(log(range_val) / log(10.0))
	if not is_finite(exponent):
		return 1.0
	var pow10 := pow(10.0, exponent)
	if not is_finite(pow10) or pow10 <= 0.0:
		return 1.0
	var fraction := range_val / pow10
	if not is_finite(fraction):
		return 1.0
	var nice_fraction := 1.0
	if round_result:
		if fraction < 1.5:
			nice_fraction = 1.0
		elif fraction < 3.0:
			nice_fraction = 2.0
		elif fraction < 7.0:
			nice_fraction = 5.0
		else:
			nice_fraction = 10.0
	else:
		if fraction <= 1.0:
			nice_fraction = 1.0
		elif fraction <= 2.0:
			nice_fraction = 2.0
		elif fraction <= 5.0:
			nice_fraction = 5.0
		else:
			nice_fraction = 10.0
	var result := nice_fraction * pow10
	if not is_finite(result) or result <= 0.0:
		return 1.0
	return result


static func _safe_norm(val: float, scale_min: float, scale_max: float) -> float:
	if not is_finite(val) or not is_finite(scale_min) or not is_finite(scale_max):
		return 0.0
	var span := scale_max - scale_min
	if not is_finite(span) or span <= 0.0:
		return 0.0
	var clamped_val := clampf(val, scale_min, scale_max)
	var t := (clamped_val - scale_min) / span
	if not is_finite(t):
		return 0.0
	return clampf(t, 0.0, 1.0)


static func nice_bounds(
	raw_min: float,
	raw_max: float,
	target_ticks: int = 5,
	include_zero: bool = true
) -> Dictionary:
	return compute_nice_scale(raw_min, raw_max, target_ticks, include_zero)


static func compute_nice_scale(
	raw_min: float,
	raw_max: float,
	target_ticks: int = 5,
	include_zero: bool = true
) -> Dictionary:
	var lo := raw_min
	var hi := raw_max
	var lo_ok := is_finite(lo)
	var hi_ok := is_finite(hi)
	if not lo_ok and not hi_ok:
		return {
			"min": 0.0,
			"max": 1.0,
			"step": 0.25,
			"ticks": [0.0, 0.25, 0.5, 0.75, 1.0],
		}
	if not lo_ok:
		lo = hi
	elif not hi_ok:
		hi = lo
	if lo > hi:
		var tmp := lo
		lo = hi
		hi = tmp

	# Clamp extreme finite magnitudes so (hi - lo), *1.2, and tick rounding never overflow to INF.
	lo = clampf(lo, -_MAX_SAFE_COORD, _MAX_SAFE_COORD)
	hi = clampf(hi, -_MAX_SAFE_COORD, _MAX_SAFE_COORD)

	if include_zero:
		lo = minf(lo, 0.0)
		hi = maxf(hi, 0.0)

	if hi <= lo or is_equal_approx(lo, hi):
		if is_zero_approx(lo):
			lo = 0.0
			hi = 1.0
		elif lo > 0.0:
			lo = 0.0 if include_zero else lo * 0.8
			hi = hi * 1.2
		else:
			lo = lo * 1.2
			hi = 0.0 if include_zero else hi * 0.8

	var raw_diff := hi - lo
	if not is_finite(raw_diff) or raw_diff <= 0.0:
		lo = 0.0
		hi = 1.0
		raw_diff = 1.0

	var div := float(maxi(2, target_ticks - 1))
	var span := _nice_num(raw_diff, false)
	var step := _nice_num(span / div, true)
	if not is_finite(step) or step <= 0.0:
		step = maxf(1.0, raw_diff / div)
	if not is_finite(step) or step <= 0.0:
		step = 0.25

	var nice_min := floorf(lo / step) * step
	var nice_max := ceilf(hi / step) * step
	if not is_finite(nice_min) or not is_finite(nice_max) or not is_finite(nice_max - nice_min):
		return {
			"min": 0.0,
			"max": 1.0,
			"step": 0.25,
			"ticks": [0.0, 0.25, 0.5, 0.75, 1.0],
		}
	if nice_max <= nice_min or is_equal_approx(nice_min, nice_max):
		nice_max = nice_min + step
	if not is_finite(nice_max) or nice_max <= nice_min:
		return {
			"min": 0.0,
			"max": 1.0,
			"step": 0.25,
			"ticks": [0.0, 0.25, 0.5, 0.75, 1.0],
		}

	var ticks: Array = []
	var guard := 0
	var limit := nice_max + step * 0.001
	while guard < 32:
		var cur := nice_min + step * float(guard)
		if not is_finite(cur) or cur > limit:
			break
		ticks.append(0.0 if absf(cur) < step * 0.0001 else cur)
		guard += 1

	if ticks.size() < 2:
		ticks = [nice_min, nice_max]

	return {
		"min": nice_min,
		"max": nice_max,
		"step": step,
		"ticks": ticks,
	}


# ------------------------------------------------------------------------------
# Shared Drawing Primitives (Rounded Rects, Legend, Tooltip, Empty State)
# ------------------------------------------------------------------------------
func _draw_rounded_rect(
	rect: Rect2,
	fill_color: Color,
	r_tl: float,
	r_tr: float,
	r_br: float,
	r_bl: float,
	border_color: Color = Color(0.0, 0.0, 0.0, 0.0),
	border_width: int = 0,
	shadow_size: int = 0
) -> void:
	if rect.size.x <= 0.25 or rect.size.y <= 0.25:
		return
	var max_r := minf(rect.size.x, rect.size.y) * 0.5
	var sb := StyleBoxFlat.new()
	sb.anti_aliasing = true
	sb.anti_aliasing_size = _OpenUITheme.AA_SIZE
	sb.corner_detail = _OpenUITheme.CORNER_DETAIL
	sb.bg_color = fill_color
	sb.corner_radius_top_left = int(floorf(clampf(r_tl, 0.0, max_r)))
	sb.corner_radius_top_right = int(floorf(clampf(r_tr, 0.0, max_r)))
	sb.corner_radius_bottom_right = int(floorf(clampf(r_br, 0.0, max_r)))
	sb.corner_radius_bottom_left = int(floorf(clampf(r_bl, 0.0, max_r)))
	if border_width > 0 and border_color.a > 0.0:
		sb.set_border_width_all(border_width)
		sb.border_color = border_color
	if shadow_size > 0:
		sb.shadow_color = Color(0.0, 0.0, 0.0, 0.38 if _get_tokens().is_dark() else 0.14)
		sb.shadow_size = shadow_size
		sb.shadow_offset = Vector2(0.0, 3.0)
	draw_style_box(sb, rect)


func _draw_text_centered_y(
	font: Font,
	pos_x: float,
	center_y: float,
	text: String,
	alignment: HorizontalAlignment,
	width: float,
	font_size: int,
	color: Color
) -> void:
	if font == null or text.is_empty():
		return
	var ascent := font.get_ascent(font_size)
	var descent := font.get_descent(font_size)
	var baseline_y := center_y + (ascent - descent) * 0.5
	draw_string(font, Vector2(pos_x, baseline_y), text, alignment, width, font_size, color)


func _truncate_text(font: Font, text: String, max_width: float, font_size: int) -> String:
	if font == null or max_width <= 8.0:
		return text
	if font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x <= max_width:
		return text
	var ell := "..."
	var ell_w := font.get_string_size(ell, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	var trimmed := text
	while trimmed.length() > 1 and font.get_string_size(trimmed, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x + ell_w > max_width:
		trimmed = trimmed.substr(0, trimmed.length() - 1)
	return trimmed + ell


func _measure_legend_height(items: Array, max_width: float) -> float:
	if items.is_empty():
		return 0.0
	var font := _get_font()
	var x := 0.0
	var rows := 1
	var row_h := 20.0
	var gap := 14.0
	for item in items:
		var label_text := str((item as Dictionary).get("label", ""))
		var tw := font.get_string_size(label_text, HORIZONTAL_ALIGNMENT_LEFT, -1, _FONT_LEGEND).x if font != null else float(label_text.length() * 7)
		var item_w := 14.0 + tw + gap
		if x > 0.0 and x + item_w > max_width:
			rows += 1
			x = item_w
		else:
			x += item_w
	return float(rows) * row_h + 6.0


func _draw_legend(items: Array, start_pos: Vector2, max_width: float) -> float:
	## Draws wrapped horizontal legend items [{color: Color, label: String}].
	if items.is_empty():
		return 0.0
	var font := _get_font()
	var tokens := _get_tokens()
	var x := start_pos.x
	var y := start_pos.y
	var row_h := 20.0
	var gap := 14.0
	var swatch_size := 8.0

	for item in items:
		var d: Dictionary = item
		var label_text := str(d.get("label", ""))
		var swatch_color: Color = d.get("color", tokens.accent())
		var tw := font.get_string_size(label_text, HORIZONTAL_ALIGNMENT_LEFT, -1, _FONT_LEGEND).x if font != null else float(label_text.length() * 7)
		var item_w := swatch_size + 6.0 + tw + gap

		if x > start_pos.x and (x - start_pos.x) + item_w > max_width:
			x = start_pos.x
			y += row_h

		var sw_rect := Rect2(x, y + (row_h - swatch_size) * 0.5, swatch_size, swatch_size)
		_draw_rounded_rect(sw_rect, swatch_color, 3.0, 3.0, 3.0, 3.0)
		_draw_text_centered_y(
			font,
			x + swatch_size + 6.0,
			y + row_h * 0.5,
			label_text,
			HORIZONTAL_ALIGNMENT_LEFT,
			-1.0,
			_FONT_LEGEND,
			tokens.text_secondary()
		)
		x += item_w

	return (y - start_pos.y) + row_h + 4.0


func _draw_tooltip(anchor: Vector2, title: String, rows: Array) -> void:
	## Draws a floating rounded OpenUI tooltip card clamped inside the control rect.
	## rows: [{color: Color, label: String, value: String}]
	if rows.is_empty() and title.is_empty():
		return
	var font := _get_font()
	var tokens := _get_tokens()
	var pad_x := 10.0
	var pad_y := 8.0
	var row_h := 18.0
	var title_h := 18.0 if not title.is_empty() else 0.0
	var title_gap := 4.0 if (not title.is_empty() and not rows.is_empty()) else 0.0
	var col_gap := 14.0

	var max_label_w := 0.0
	var max_val_w := 0.0
	var title_w := 0.0
	if font != null:
		if not title.is_empty():
			title_w = font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, _FONT_TOOLTIP_TITLE).x
		for r in rows:
			var rd: Dictionary = r
			var lw := font.get_string_size(str(rd.get("label", "")), HORIZONTAL_ALIGNMENT_LEFT, -1, _FONT_TOOLTIP_ROW).x
			var vw := font.get_string_size(str(rd.get("value", "")), HORIZONTAL_ALIGNMENT_LEFT, -1, _FONT_TOOLTIP_ROW).x
			max_label_w = maxf(max_label_w, lw)
			max_val_w = maxf(max_val_w, vw)

	var content_w := maxf(title_w, 14.0 + max_label_w + col_gap + max_val_w)
	var box_w := clampf(content_w + pad_x * 2.0, 96.0, maxf(120.0, size.x - 16.0))
	var box_h := pad_y * 2.0 + title_h + title_gap + float(rows.size()) * row_h

	var tx := anchor.x + 14.0
	if tx + box_w > size.x - 6.0:
		tx = anchor.x - box_w - 14.0
	tx = clampf(tx, 6.0, maxf(6.0, size.x - box_w - 6.0))

	var ty := anchor.y - box_h * 0.5
	ty = clampf(ty, 6.0, maxf(6.0, size.y - box_h - 6.0))

	var box_rect := Rect2(tx, ty, box_w, box_h)
	var tooltip_sb := StyleBoxFlat.new()
	_OpenUITheme.apply_crisp_corners(tooltip_sb, _OpenUITheme.RADIUS_M, 12)
	tooltip_sb.bg_color = tokens.surface_elevated()
	tooltip_sb.set_border_width_all(1)
	tooltip_sb.border_color = tokens.border_emphasis()
	tooltip_sb.shadow_color = Color(0.0, 0.0, 0.0, 0.40 if tokens.is_dark() else 0.14)
	tooltip_sb.shadow_size = 10
	tooltip_sb.shadow_offset = Vector2(0.0, 4.0)
	draw_style_box(tooltip_sb, box_rect)

	var cur_y := ty + pad_y
	if not title.is_empty():
		_draw_text_centered_y(
			font,
			tx + pad_x,
			cur_y + title_h * 0.5,
			_truncate_text(font, title, box_w - pad_x * 2.0, _FONT_TOOLTIP_TITLE),
			HORIZONTAL_ALIGNMENT_LEFT,
			box_w - pad_x * 2.0,
			_FONT_TOOLTIP_TITLE,
			tokens.text_primary()
		)
		cur_y += title_h + title_gap

	for r in rows:
		var rd: Dictionary = r
		var rc: Color = rd.get("color", tokens.accent())
		var rlabel := str(rd.get("label", ""))
		var rval := str(rd.get("value", ""))
		var cy := cur_y + row_h * 0.5

		draw_circle(Vector2(tx + pad_x + 4.0, cy), 3.5, rc, true, -1.0, true)
		var avail_label_w := maxf(24.0, box_w - pad_x * 2.0 - 14.0 - max_val_w - 8.0)
		_draw_text_centered_y(
			font,
			tx + pad_x + 12.0,
			cy,
			_truncate_text(font, rlabel, avail_label_w, _FONT_TOOLTIP_ROW),
			HORIZONTAL_ALIGNMENT_LEFT,
			avail_label_w,
			_FONT_TOOLTIP_ROW,
			tokens.text_secondary()
		)
		_draw_text_centered_y(
			font,
			tx + box_w - pad_x - max_val_w - 4.0,
			cy,
			rval,
			HORIZONTAL_ALIGNMENT_RIGHT,
			max_val_w + 4.0,
			_FONT_TOOLTIP_ROW,
			tokens.text_primary()
		)
		cur_y += row_h


func _draw_empty_state(message: String = "No data available") -> void:
	var tokens := _get_tokens()
	var font := _get_font()
	var pad := 12.0
	var rect := Rect2(pad, pad, maxf(0.0, size.x - pad * 2.0), maxf(0.0, size.y - pad * 2.0))
	_draw_rounded_rect(rect, tokens.surface_sunk(), 10.0, 10.0, 10.0, 10.0, tokens.border(), 1)
	_draw_text_centered_y(
		font,
		rect.position.x,
		rect.position.y + rect.size.y * 0.5,
		message,
		HORIZONTAL_ALIGNMENT_CENTER,
		rect.size.x,
		_FONT_TITLE,
		tokens.text_secondary()
	)
