extends PanelContainer
## Custom Godot 4 `.tscn` component registered into OpenUILibrary via `register_scene()`.
## Demonstrates native in-place prop updates (`apply_openui_props`) and action dispatch
## (`ctx.trigger_action`) from an ordinary artist/designer-editable Godot scene.

const _H = preload("res://addons/openui/components/content/openui_ui_helpers.gd")

var _icon_badge: PanelContainer = null
var _condition_glyph: Label = null
var _city_label: Label = null
var _subtitle_label: Label = null
var _scene_pill: PanelContainer = null
var _scene_pill_label: Label = null
var _refresh_button: Button = null
var _temp_label: Label = null
var _feels_like_label: Label = null
var _divider: ColorRect = null
var _humidity_pill: PanelContainer = null
var _humidity_label: Label = null
var _wind_pill: PanelContainer = null
var _wind_label: Label = null
var _uv_pill: PanelContainer = null
var _uv_label: Label = null
var _status_pill: PanelContainer = null
var _status_label: Label = null

var _ctx: Variant = null
var _on_refresh: Variant = null
var _connected: bool = false


func _ready() -> void:
	set_meta("openui_flex_grow", true)
	_ensure_nodes()


func _ensure_nodes() -> void:
	if _city_label != null:
		return
	_icon_badge = get_node_or_null("%IconBadge") as PanelContainer
	_condition_glyph = get_node_or_null("%ConditionGlyph") as Label
	_city_label = get_node_or_null("%CityLabel") as Label
	_subtitle_label = get_node_or_null("%SubtitleLabel") as Label
	_scene_pill = get_node_or_null("%ScenePill") as PanelContainer
	_scene_pill_label = get_node_or_null("%ScenePillLabel") as Label
	_refresh_button = get_node_or_null("%RefreshButton") as Button
	_temp_label = get_node_or_null("%TempLabel") as Label
	_feels_like_label = get_node_or_null("%FeelsLikeLabel") as Label
	_divider = get_node_or_null("%Divider") as ColorRect
	_humidity_pill = get_node_or_null("%HumidityPill") as PanelContainer
	_humidity_label = get_node_or_null("%HumidityLabel") as Label
	_wind_pill = get_node_or_null("%WindPill") as PanelContainer
	_wind_label = get_node_or_null("%WindLabel") as Label
	_uv_pill = get_node_or_null("%UvPill") as PanelContainer
	_uv_label = get_node_or_null("%UvLabel") as Label
	_status_pill = get_node_or_null("%StatusPill") as PanelContainer
	_status_label = get_node_or_null("%StatusLabel") as Label

	if _refresh_button != null and not _connected:
		_connected = true
		_refresh_button.pressed.connect(_on_refresh_pressed)


func _condition_visual(condition: String) -> Dictionary:
	var c := condition.strip_edges().to_lower()
	if c.contains("storm") or c.contains("thunder"):
		return { "glyph": "⚡", "variant": "purple" }
	if c.contains("rain") or c.contains("drizzle") or c.contains("shower"):
		return { "glyph": "☂", "variant": "info" }
	if c.contains("snow") or c.contains("frost"):
		return { "glyph": "❄", "variant": "info" }
	if c.contains("sun") or c.contains("clear"):
		return { "glyph": "☀", "variant": "warning" }
	if c.contains("fog") or c.contains("mist") or c.contains("overcast"):
		return { "glyph": "☁", "variant": "neutral" }
	return { "glyph": "⛅", "variant": "brand" }


func _format_temp(raw_temp: Variant) -> String:
	if raw_temp == null:
		return "--°C"
	var t := typeof(raw_temp)
	if t == TYPE_INT or t == TYPE_FLOAT:
		return "%s°C" % _H.format_scalar(raw_temp)
	var s := str(raw_temp).strip_edges()
	if s.is_empty():
		return "--°C"
	if s.contains("°"):
		return s
	return "%s°C" % s


func apply_openui_props(props: Dictionary, ctx: Variant) -> void:
	_ensure_nodes()
	_ctx = ctx
	_on_refresh = props.get("on_refresh", null)
	set_meta("openui_flex_grow", true)

	var tokens: OpenUITheme = _H.get_theme(ctx)
	var streaming: bool = _H.is_streaming(ctx)

	var city := _H.prop_str(props, "city", "San Francisco")
	var temp_str := _format_temp(props.get("temperature", "19°C"))
	var condition := _H.prop_str(props, "condition", "Partly Cloudy")
	var humidity := _H.prop_str(props, "humidity", "62%")
	var wind := _H.prop_str(props, "wind", "14 km/h")
	var uv := _H.prop_str(props, "uv", "5 Moderate")
	var feels_like := _H.prop_str(props, "feelsLike", "Feels like 18°C · Clear coastal breeze")

	var cond_vis := _condition_visual(condition)
	var cond_glyph := str(cond_vis["glyph"])
	var cond_variant := str(cond_vis["variant"])

	# Outer card surface with crisp uniform corners
	var card_sb := tokens.make_panel("card", OpenUITheme.RADIUS_XL, 1)
	OpenUITheme.apply_crisp_corners(card_sb, OpenUITheme.RADIUS_XL, 16)
	card_sb.border_color = tokens.border_interactive()
	card_sb.content_margin_left = OpenUITheme.SPACE_L
	card_sb.content_margin_right = OpenUITheme.SPACE_L
	card_sb.content_margin_top = OpenUITheme.SPACE_L
	card_sb.content_margin_bottom = OpenUITheme.SPACE_L
	add_theme_stylebox_override("panel", card_sb)

	# Condition glyph badge
	if _icon_badge != null:
		var badge_sb := StyleBoxFlat.new()
		OpenUITheme.apply_crisp_corners(badge_sb, OpenUITheme.RADIUS_M, 16)
		badge_sb.bg_color = tokens.semantic_bg(cond_variant)
		badge_sb.border_color = tokens.semantic_border(cond_variant)
		badge_sb.set_border_width_all(1)
		badge_sb.content_margin_left = 0
		badge_sb.content_margin_right = 0
		badge_sb.content_margin_top = 0
		badge_sb.content_margin_bottom = 0
		_icon_badge.add_theme_stylebox_override("panel", badge_sb)

	if _condition_glyph != null:
		_condition_glyph.text = cond_glyph
		_condition_glyph.add_theme_color_override("font_color", tokens.semantic_text(cond_variant))
		_condition_glyph.add_theme_font_size_override("font_size", 24)

	if _city_label != null:
		_city_label.text = city
		_city_label.add_theme_color_override("font_color", tokens.text_primary())
		_city_label.add_theme_font_override("font", _H.bold_font())
		_city_label.add_theme_font_size_override("font_size", OpenUITheme.FONT_LG)

	if _subtitle_label != null:
		_subtitle_label.text = condition
		_subtitle_label.add_theme_color_override("font_color", tokens.text_secondary())
		_subtitle_label.add_theme_font_size_override("font_size", OpenUITheme.FONT_XS)

	if _scene_pill != null and _scene_pill_label != null:
		_scene_pill.add_theme_stylebox_override("panel", tokens.make_tag("brand", OpenUITheme.RADIUS_PILL))
		_scene_pill_label.text = "Custom .tscn"
		_scene_pill_label.add_theme_color_override("font_color", tokens.semantic_text("brand"))
		_scene_pill_label.add_theme_font_override("font", _H.bold_font())
		_scene_pill_label.add_theme_font_size_override("font_size", OpenUITheme.FONT_2XS + 1)

	if _refresh_button != null:
		_refresh_button.text = "↻ Refresh"
		_refresh_button.disabled = streaming
		_H.apply_button_style(_refresh_button, tokens, "secondary", false, "small", OpenUITheme.RADIUS_M)

	if _temp_label != null:
		_temp_label.text = temp_str
		_temp_label.add_theme_color_override("font_color", tokens.text_primary())
		_temp_label.add_theme_font_override("font", _H.bold_font())
		_temp_label.add_theme_font_size_override("font_size", OpenUITheme.FONT_4XL)

	if _feels_like_label != null:
		_feels_like_label.text = feels_like
		_feels_like_label.visible = not feels_like.is_empty()
		_feels_like_label.add_theme_color_override("font_color", tokens.text_secondary())
		_feels_like_label.add_theme_font_size_override("font_size", OpenUITheme.FONT_SM)

	if _divider != null:
		_divider.color = tokens.border()

	_style_metric_pill(_humidity_pill, _humidity_label, "Humidity  %s" % humidity, "info", tokens, not humidity.is_empty())
	_style_metric_pill(_wind_pill, _wind_label, "Wind  %s" % wind, "neutral", tokens, not wind.is_empty())
	_style_metric_pill(_uv_pill, _uv_label, "UV  %s" % uv, "warning", tokens, not uv.is_empty())
	_style_metric_pill(_status_pill, _status_label, "Live Godot Tool", "success", tokens, true)


func _style_metric_pill(
	pill: PanelContainer,
	lbl: Label,
	text_val: String,
	variant: String,
	tokens: OpenUITheme,
	is_vis: bool
) -> void:
	if pill == null or lbl == null:
		return
	pill.visible = is_vis
	if not is_vis:
		return
	pill.add_theme_stylebox_override("panel", tokens.make_tag(variant, OpenUITheme.RADIUS_PILL))
	lbl.text = text_val
	lbl.add_theme_color_override("font_color", tokens.semantic_text(variant))
	lbl.add_theme_font_override("font", _H.bold_font())
	lbl.add_theme_font_size_override("font_size", OpenUITheme.FONT_XS)


func _on_refresh_pressed() -> void:
	if _ctx == null or _H.is_streaming(_ctx):
		return
	if _ctx.has_method("trigger_action"):
		_ctx.trigger_action("Refresh", _on_refresh, false)
