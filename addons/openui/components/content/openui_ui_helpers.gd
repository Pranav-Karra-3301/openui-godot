class_name OpenUIHelpers
extends RefCounted
## Shared styling, icon, font, and prop-coercion helpers for native Godot 4 OpenUI components.

static var _fallback_theme: OpenUITheme = null
static var _bold_font_cache: FontVariation = null
static var _mono_font_cache: SystemFont = null

const SEMANTIC_VARIANTS := {
	"neutral": true,
	"info": true,
	"success": true,
	"warning": true,
	"danger": true,
	"error": true,
	"purple": true,
	"pink": true,
	"brand": true,
}

const ICON_GLYPHS := {
	"check": "✓",
	"check-circle": "✓",
	"check-circle-2": "✓",
	"x": "✕",
	"x-circle": "✕",
	"close": "✕",
	"plus": "+",
	"plus-circle": "+",
	"minus": "−",
	"edit": "✎",
	"edit-2": "✎",
	"edit-3": "✎",
	"pencil": "✎",
	"trash": "⌫",
	"trash-2": "⌫",
	"delete": "⌫",
	"search": "⌕",
	"refresh": "↻",
	"refresh-cw": "↻",
	"rotate-cw": "↻",
	"rotate-ccw": "↺",
	"settings": "⚙",
	"cog": "⚙",
	"sliders": "≡",
	"info": "ℹ",
	"alert-triangle": "⚠",
	"alert-circle": "!",
	"warning": "⚠",
	"star": "★",
	"heart": "♥",
	"bell": "◉",
	"user": "●",
	"users": "●●",
	"calendar": "▦",
	"clock": "◷",
	"mail": "✉",
	"message-square": "▤",
	"send": "➤",
	"link": "↗",
	"external-link": "↗",
	"download": "↓",
	"upload": "↑",
	"copy": "❐",
	"clipboard": "❐",
	"chevron-right": "›",
	"chevron-left": "‹",
	"chevron-down": "▾",
	"chevron-up": "▴",
	"arrow-up": "↑",
	"arrow-down": "↓",
	"arrow-left": "←",
	"arrow-right": "→",
	"trending-up": "▲",
	"trending-down": "▼",
	"filter": "⧩",
	"sparkles": "✦",
	"zap": "⚡",
	"flame": "◆",
	"shield": "⛨",
	"lock": "⚿",
	"unlock": "⚿",
	"eye": "◉",
	"eye-off": "◌",
	"code": "</>",
	"terminal": ">_",
	"folder": "▤",
	"file": "▯",
	"file-text": "▤",
	"home": "⌂",
	"play": "▶",
	"pause": "⏸",
	"stop": "■",
	"bookmark": "⚑",
	"tag": "◈",
	"globe": "◎",
	"map-pin": "◎",
	"phone": "☎",
	"sun": "☀",
	"moon": "☾",
	"cloud": "☁",
	"menu": "☰",
	"more-horizontal": "⋯",
	"more-vertical": "⋮",
}


static func get_theme(ctx: Variant) -> OpenUITheme:
	if ctx != null:
		var t: Variant = ctx.get("theme_tokens")
		if t is OpenUITheme:
			return t as OpenUITheme
	if _fallback_theme == null:
		_fallback_theme = OpenUITheme.dark()
	return _fallback_theme


static func is_streaming(ctx: Variant) -> bool:
	if ctx == null:
		return false
	return bool(ctx.get("is_streaming"))


static func get_form_name(ctx: Variant) -> String:
	if ctx == null:
		return ""
	var fn: Variant = ctx.get("form_name")
	return "" if fn == null else str(fn)


static func get_form_scope(ctx: Variant) -> Variant:
	if ctx == null:
		return null
	return ctx.get("form_scope")


static func bold_font() -> FontVariation:
	if _bold_font_cache == null:
		var fv := FontVariation.new()
		var base := ThemeDB.fallback_font
		if base != null:
			fv.base_font = base
		fv.variation_embolden = 0.45
		_bold_font_cache = fv
	return _bold_font_cache


static func mono_font() -> SystemFont:
	if _mono_font_cache == null:
		var sf := SystemFont.new()
		sf.font_names = PackedStringArray([
			"JetBrains Mono",
			"SF Mono",
			"Menlo",
			"Monaco",
			"Consolas",
			"DejaVu Sans Mono",
			"Liberation Mono",
			"monospace",
		])
		_mono_font_cache = sf
	return _mono_font_cache


static func is_semantic_variant(val: String) -> bool:
	return SEMANTIC_VARIANTS.has(val.strip_edges().to_lower())


static func icon_glyph(icon_val: Variant) -> String:
	if icon_val == null:
		return ""
	var raw_name: String = ""
	if icon_val is OpenUITypes.ElementNode:
		var p: Dictionary = (icon_val as OpenUITypes.ElementNode).props
		raw_name = str(p.get("name", p.get("icon", "")))
	elif typeof(icon_val) == TYPE_DICTIONARY:
		var d: Dictionary = icon_val
		raw_name = str(d.get("name", d.get("icon", "")))
	else:
		raw_name = str(icon_val)
	raw_name = raw_name.strip_edges()
	if raw_name.is_empty():
		return ""
	var key := raw_name.to_lower().replace("_", "-").replace(" ", "-")
	if ICON_GLYPHS.has(key):
		return str(ICON_GLYPHS[key])
	if raw_name.length() <= 2:
		return raw_name
	return raw_name.substr(0, 1).to_upper()


static func extract_props(item: Variant) -> Dictionary:
	if item is OpenUITypes.ElementNode:
		return (item as OpenUITypes.ElementNode).props
	if typeof(item) == TYPE_DICTIONARY:
		return item as Dictionary
	return {}


static func as_array(val: Variant) -> Array:
	if typeof(val) == TYPE_ARRAY:
		return val as Array
	return []


static func prop_str(props: Dictionary, key: String, fallback: String = "") -> String:
	if not props.has(key):
		return fallback
	var v: Variant = props[key]
	if v == null:
		return fallback
	return format_scalar(v)


static func prop_bool(props: Dictionary, key: String, fallback: bool = false) -> bool:
	if not props.has(key) or props[key] == null:
		return fallback
	var v: Variant = props[key]
	if typeof(v) == TYPE_BOOL:
		return v as bool
	if typeof(v) == TYPE_STRING:
		return (v as String).strip_edges().to_lower() == "true"
	return bool(v)


static func prop_float(props: Dictionary, key: String, fallback: float = 0.0) -> float:
	if not props.has(key) or props[key] == null:
		return fallback
	var v: Variant = props[key]
	var t: int = typeof(v)
	if t == TYPE_INT or t == TYPE_FLOAT:
		return float(v)
	if t == TYPE_STRING and (v as String).is_valid_float():
		return (v as String).to_float()
	return fallback


static func prop_int(props: Dictionary, key: String, fallback: int = 0) -> int:
	return int(round(prop_float(props, key, float(fallback))))


static func format_scalar(v: Variant) -> String:
	if v == null:
		return ""
	var t: int = typeof(v)
	if t == TYPE_STRING:
		return v as String
	if t == TYPE_BOOL:
		return "true" if (v as bool) else "false"
	if t == TYPE_INT:
		return str(v as int)
	if t == TYPE_FLOAT:
		var f: float = v as float
		if is_nan(f):
			return "NaN"
		if is_inf(f):
			return "∞" if f > 0.0 else "-∞"
		if is_equal_approx(f, round(f)) and absf(f) < 1e15:
			return str(int(round(f)))
		return str(snappedf(f, 0.0001))
	if t == TYPE_ARRAY or t == TYPE_DICTIONARY:
		return JSON.stringify(v)
	return str(v)


static func apply_button_style(
	btn: Button,
	theme: OpenUITheme,
	variant: String = "secondary",
	is_destructive: bool = false,
	size_token: String = "medium",
	radius: int = OpenUITheme.RADIUS_M
) -> void:
	var v := variant.strip_edges().to_lower()
	if v.is_empty():
		v = "secondary"

	var font_sz := OpenUITheme.FONT_SM
	var pad_x := OpenUITheme.SPACE_ML
	var pad_y := OpenUITheme.SPACE_S
	match size_token.strip_edges().to_lower():
		"extra-small", "xs":
			font_sz = OpenUITheme.FONT_XS
			pad_x = OpenUITheme.SPACE_S
			pad_y = OpenUITheme.SPACE_2XS
		"small", "sm":
			font_sz = OpenUITheme.FONT_XS
			pad_x = OpenUITheme.SPACE_M
			pad_y = OpenUITheme.SPACE_XS
		"large", "lg":
			font_sz = OpenUITheme.FONT_MD
			pad_x = OpenUITheme.SPACE_XL
			pad_y = OpenUITheme.SPACE_SM
		_:
			font_sz = OpenUITheme.FONT_SM
			pad_x = OpenUITheme.SPACE_ML
			pad_y = OpenUITheme.SPACE_S

	for st in ["normal", "hover", "pressed", "disabled", "focus"]:
		var sb := theme.make_button(v, st, is_destructive, radius)
		if st != "focus":
			sb.content_margin_left = pad_x
			sb.content_margin_right = pad_x
			sb.content_margin_top = pad_y
			sb.content_margin_bottom = pad_y
		btn.add_theme_stylebox_override(st, sb)

	var fg := theme.text_primary()
	var fg_disabled := theme.text_tertiary()
	if v == "primary" or v == "solid":
		fg = theme.accent_text()
		fg_disabled = Color(fg.r, fg.g, fg.b, 0.60)
	elif is_destructive:
		fg = theme.semantic_text("danger")
		fg_disabled = Color(fg.r, fg.g, fg.b, 0.45)

	btn.add_theme_color_override("font_color", fg)
	btn.add_theme_color_override("font_hover_color", fg)
	btn.add_theme_color_override("font_pressed_color", fg)
	btn.add_theme_color_override("font_focus_color", fg)
	btn.add_theme_color_override("font_disabled_color", fg_disabled)
	btn.add_theme_font_size_override("font_size", font_sz)
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND


static func apply_input_style(ctrl: Control, theme: OpenUITheme, has_error: bool = false, radius: int = OpenUITheme.RADIUS_M) -> void:
	var normal_sb := theme.make_input("error" if has_error else "normal", radius)
	var focus_sb := theme.make_input("error" if has_error else "focus", radius)
	var ro_sb := theme.make_input("read_only", radius)
	ctrl.add_theme_stylebox_override("normal", normal_sb)
	ctrl.add_theme_stylebox_override("focus", focus_sb)
	ctrl.add_theme_stylebox_override("read_only", ro_sb)
	ctrl.add_theme_color_override("font_color", theme.text_primary())
	ctrl.add_theme_color_override("font_placeholder_color", theme.text_tertiary())
	ctrl.add_theme_color_override("caret_color", theme.destructive() if has_error else theme.accent())
	ctrl.add_theme_color_override("selection_color", Color(theme.accent().r, theme.accent().g, theme.accent().b, 0.35))
	ctrl.add_theme_font_size_override("font_size", OpenUITheme.FONT_SM)


static func is_field_required(input_el: Variant) -> bool:
	var p := extract_props(input_el)
	var rules: Variant = p.get("rules", null)
	if typeof(rules) == TYPE_DICTIONARY:
		return bool((rules as Dictionary).get("required", false))
	if typeof(rules) == TYPE_ARRAY:
		for r in (rules as Array):
			if str(r) == "required":
				return true
	return false


static func parse_rules_any(raw_rules: Variant) -> Array:
	if typeof(raw_rules) == TYPE_DICTIONARY:
		return OpenUIValidationRules.parse_structured_rules(raw_rules)
	if typeof(raw_rules) == TYPE_ARRAY:
		return OpenUIValidationRules.parse_rules(raw_rules)
	return []


static func register_field_owned(ctx: Variant, field_name: String, rules: Variant, getter: Callable, owner_id: int) -> void:
	if ctx == null or field_name.is_empty() or not ctx.has_method("register_form_field"):
		return
	if ctx is Object and (ctx as Object).get_method_argument_count("register_form_field") >= 4:
		ctx.register_form_field(field_name, rules, getter, owner_id)
	else:
		ctx.register_form_field(field_name, rules, getter)


static func unregister_field_owned(ctx: Variant, field_name: String, owner_id: int) -> void:
	if ctx == null or field_name.is_empty() or not ctx.has_method("unregister_form_field"):
		return
	if ctx is Object and (ctx as Object).get_method_argument_count("unregister_form_field") >= 2:
		ctx.unregister_form_field(field_name, owner_id)
	else:
		ctx.unregister_form_field(field_name)
