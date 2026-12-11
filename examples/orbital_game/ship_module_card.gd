extends PanelContainer
## Custom designer-authored Godot 4 `.tscn` component (`ShipModuleCard`) for ORBITAL // ZERO.
## Registered into OpenUILibrary via `register_scene()` to demonstrate native Godot scenes
## updating in place (`apply_openui_props`) across Dark & Light OpenUI themes and dispatching
## OpenUI actions (`ctx.trigger_action`).

const _H = preload("res://addons/openui/components/content/openui_ui_helpers.gd")

var _icon_badge: PanelContainer = null
var _module_glyph: Label = null
var _title_label: Label = null
var _tier_pill: PanelContainer = null
var _tier_label: Label = null
var _scene_pill: PanelContainer = null
var _scene_pill_label: Label = null
var _status_pill: PanelContainer = null
var _status_label: Label = null
var _divider: ColorRect = null
var _efficiency_caption: Label = null
var _efficiency_value: Label = null
var _temp_pill: PanelContainer = null
var _temp_label: Label = null
var _efficiency_bar: ProgressBar = null
var _telemetry_hint: Label = null
var _overclock_button: Button = null

var _ctx: Variant = null
var _on_overclock: Variant = null
var _connected: bool = false


func _ready() -> void:
	set_meta("openui_flex_grow", true)
	_ensure_nodes()


func _ensure_nodes() -> void:
	if _title_label != null:
		return
	_icon_badge = get_node_or_null("%IconBadge") as PanelContainer
	_module_glyph = get_node_or_null("%ModuleGlyph") as Label
	_title_label = get_node_or_null("%TitleLabel") as Label
	_tier_pill = get_node_or_null("%TierPill") as PanelContainer
	_tier_label = get_node_or_null("%TierLabel") as Label
	_scene_pill = get_node_or_null("%ScenePill") as PanelContainer
	_scene_pill_label = get_node_or_null("%ScenePillLabel") as Label
	_status_pill = get_node_or_null("%StatusPill") as PanelContainer
	_status_label = get_node_or_null("%StatusLabel") as Label
	_divider = get_node_or_null("%Divider") as ColorRect
	_efficiency_caption = get_node_or_null("%EfficiencyCaption") as Label
	_efficiency_value = get_node_or_null("%EfficiencyValue") as Label
	_temp_pill = get_node_or_null("%TempPill") as PanelContainer
	_temp_label = get_node_or_null("%TempLabel") as Label
	_efficiency_bar = get_node_or_null("%EfficiencyBar") as ProgressBar
	_telemetry_hint = get_node_or_null("%TelemetryHint") as Label
	_overclock_button = get_node_or_null("%OverclockButton") as Button

	if _overclock_button != null and not _connected:
		_connected = true
		_overclock_button.pressed.connect(_on_overclock_pressed)


func _normalize_status(raw_status: String) -> String:
	var s := raw_status.strip_edges().to_lower()
	match s:
		"overclocked", "overdrive", "boosted", "turbo", "hyper":
			return "overclocked"
		"warning", "alert", "overheat", "hot", "caution", "critical", "danger", "error":
			return "warning"
		_:
			return "nominal"


func _module_glyph_for_title(title: String, status_key: String) -> String:
	var t := title.strip_edges().to_lower()
	if status_key == "warning":
		return "⚠"
	if t.contains("shield") or t.contains("deflect") or t.contains("hull"):
		return "⛨"
	if t.contains("sensor") or t.contains("radar") or t.contains("scan"):
		return "◎"
	if t.contains("thruster") or t.contains("drive") or t.contains("engine"):
		return "◈"
	if t.contains("laser") or t.contains("turret") or t.contains("cannon"):
		return "✦"
	return "⚡"


func apply_openui_props(props: Dictionary, ctx: Variant) -> void:
	_ensure_nodes()
	_ctx = ctx
	_on_overclock = props.get("on_overclock", props.get("onOverclock", null))
	set_meta("openui_flex_grow", true)

	var tokens: OpenUITheme = _H.get_theme(ctx)
	var streaming: bool = _H.is_streaming(ctx)

	var title := _H.prop_str(props, "title", "Warp Core Mk.IV")
	var tier := _H.prop_str(props, "tier", "MK.IV")
	var efficiency := clampf(_H.prop_float(props, "efficiency", 92.0), 0.0, 100.0)
	var temp_val := _H.prop_str(props, "temp", "412 K")
	var raw_status := _H.prop_str(props, "status", "nominal")
	var status_key := _normalize_status(raw_status)
	var is_critical := raw_status.strip_edges().to_lower() in ["critical", "danger", "error"] or efficiency < 30.0

	var status_variant := "success"
	var status_text := "NOMINAL"
	var hint_text := "Output stable · Thermal envelope optimal"
	var bar_color := tokens.accent()

	if status_key == "overclocked":
		status_variant = "purple"
		status_text = "OVERCLOCKED"
		hint_text = "Overdrive active · Plasma output +35%"
		bar_color = Color("#8B5CF6") if tokens.is_dark() else Color("#7C3AED")
	elif status_key == "warning":
		status_variant = "danger" if is_critical else "warning"
		status_text = "CRITICAL" if is_critical else "WARNING"
		hint_text = "Thermal threshold elevated · Monitor core load"
		bar_color = tokens.destructive() if is_critical else (Color("#F59E0B") if tokens.is_dark() else Color("#D97706"))
	elif efficiency >= 90.0:
		bar_color = tokens.accent()
	elif efficiency < 55.0:
		bar_color = Color("#F59E0B") if tokens.is_dark() else Color("#D97706")

	var glyph := _module_glyph_for_title(title, status_key)
	var badge_variant := status_variant if status_key != "nominal" else "brand"

	# Outer hardware module card with uniform 1px border and subtle status glow
	var card_sb := tokens.make_panel("card", OpenUITheme.RADIUS_XL, 1)
	OpenUITheme.apply_crisp_corners(card_sb, OpenUITheme.RADIUS_XL, 16)
	card_sb.set_border_width_all(1)
	card_sb.border_color = tokens.semantic_border(badge_variant)
	card_sb.content_margin_left = OpenUITheme.SPACE_L
	card_sb.content_margin_right = OpenUITheme.SPACE_L
	card_sb.content_margin_top = OpenUITheme.SPACE_ML
	card_sb.content_margin_bottom = OpenUITheme.SPACE_ML
	if tokens.is_dark():
		var glow := tokens.semantic_border(badge_variant)
		card_sb.shadow_color = Color(glow.r, glow.g, glow.b, 0.16)
		card_sb.shadow_size = 10
		card_sb.shadow_offset = Vector2(0, 2)
	add_theme_stylebox_override("panel", card_sb)

	# Glowing module glyph badge
	if _icon_badge != null:
		var badge_sb := StyleBoxFlat.new()
		OpenUITheme.apply_crisp_corners(badge_sb, OpenUITheme.RADIUS_M, 16)
		badge_sb.bg_color = tokens.semantic_bg(badge_variant)
		badge_sb.border_color = tokens.semantic_border(badge_variant)
		badge_sb.set_border_width_all(1)
		badge_sb.content_margin_left = 0
		badge_sb.content_margin_right = 0
		badge_sb.content_margin_top = 0
		badge_sb.content_margin_bottom = 0
		_icon_badge.add_theme_stylebox_override("panel", badge_sb)

	if _module_glyph != null:
		_module_glyph.text = glyph
		_module_glyph.add_theme_color_override("font_color", tokens.semantic_text(badge_variant))
		_module_glyph.add_theme_font_size_override("font_size", 22)

	if _title_label != null:
		_title_label.text = title
		_title_label.add_theme_color_override("font_color", tokens.text_primary())
		_title_label.add_theme_font_override("font", _H.bold_font())
		_title_label.add_theme_font_size_override("font_size", OpenUITheme.FONT_MD)

	_style_pill(_tier_pill, _tier_label, tier.to_upper(), "neutral", tokens, not tier.is_empty(), true)
	_style_pill(_scene_pill, _scene_pill_label, "Native .tscn", "brand", tokens, true, false)
	_style_pill(_status_pill, _status_label, "● %s" % status_text, status_variant, tokens, true, true)

	if _divider != null:
		_divider.color = tokens.border()

	if _efficiency_caption != null:
		_efficiency_caption.text = "Efficiency"
		_efficiency_caption.add_theme_color_override("font_color", tokens.text_secondary())
		_efficiency_caption.add_theme_font_size_override("font_size", OpenUITheme.FONT_XS)

	if _efficiency_value != null:
		_efficiency_value.text = "%d%%" % int(round(efficiency))
		_efficiency_value.add_theme_color_override("font_color", tokens.text_primary())
		_efficiency_value.add_theme_font_override("font", _H.mono_font())
		_efficiency_value.add_theme_font_size_override("font_size", OpenUITheme.FONT_SM)

	var temp_variant := "danger" if is_critical else ("warning" if status_key == "warning" else ("purple" if status_key == "overclocked" else "info"))
	_style_pill(_temp_pill, _temp_label, "TEMP  %s" % temp_val, temp_variant, tokens, not temp_val.is_empty(), true)

	# Styled ProgressBar reflecting OpenUI accent / warning / danger palette
	if _efficiency_bar != null:
		_efficiency_bar.min_value = 0.0
		_efficiency_bar.max_value = 100.0
		_efficiency_bar.value = efficiency
		_efficiency_bar.show_percentage = false

		var track_sb := StyleBoxFlat.new()
		OpenUITheme.apply_crisp_corners(track_sb, OpenUITheme.RADIUS_TRACK, OpenUITheme.RADIUS_TRACK)
		track_sb.bg_color = tokens.surface_sunk()
		track_sb.border_color = tokens.border()
		track_sb.set_border_width_all(1)

		var fill_sb := StyleBoxFlat.new()
		OpenUITheme.apply_crisp_corners(fill_sb, OpenUITheme.RADIUS_TRACK, OpenUITheme.RADIUS_TRACK)
		fill_sb.bg_color = bar_color

		_efficiency_bar.add_theme_stylebox_override("background", track_sb)
		_efficiency_bar.add_theme_stylebox_override("fill", fill_sb)

	if _telemetry_hint != null:
		_telemetry_hint.text = hint_text
		_telemetry_hint.add_theme_color_override("font_color", tokens.text_secondary())
		_telemetry_hint.add_theme_font_size_override("font_size", OpenUITheme.FONT_XS)

	if _overclock_button != null:
		_overclock_button.text = "⚡ Overclock"
		_overclock_button.disabled = streaming
		var btn_variant := "primary" if status_key != "overclocked" else "secondary"
		var btn_destructive := (status_key == "warning" and is_critical)
		_H.apply_button_style(_overclock_button, tokens, btn_variant, btn_destructive, "small", OpenUITheme.RADIUS_M)


func _style_pill(
	pill: PanelContainer,
	lbl: Label,
	text_val: String,
	variant: String,
	tokens: OpenUITheme,
	is_vis: bool,
	use_mono: bool
) -> void:
	if pill == null or lbl == null:
		return
	pill.visible = is_vis
	if not is_vis:
		return
	var sb := tokens.make_tag(variant, OpenUITheme.RADIUS_PILL)
	sb.content_margin_left = OpenUITheme.SPACE_S
	sb.content_margin_right = OpenUITheme.SPACE_S
	sb.content_margin_top = 2
	sb.content_margin_bottom = 2
	pill.add_theme_stylebox_override("panel", sb)
	lbl.text = text_val
	lbl.add_theme_color_override("font_color", tokens.semantic_text(variant))
	lbl.add_theme_font_override("font", _H.mono_font() if use_mono else _H.bold_font())
	lbl.add_theme_font_size_override("font_size", OpenUITheme.FONT_2XS + 1)


func _on_overclock_pressed() -> void:
	if _ctx == null or _H.is_streaming(_ctx):
		return
	if _ctx.has_method("trigger_action"):
		_ctx.trigger_action("Overclock", _on_overclock, false)
