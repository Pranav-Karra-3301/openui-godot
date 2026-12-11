class_name OpenUITheme
extends RefCounted
## Authentic OpenUI design system tokens (Dark & Light) and Godot Theme / StyleBox builders.
## Pure GDScript with zero dependencies on `lang/` or `runtime/`.

# ------------------------------------------------------------------------------
# Spacing Scale (2px base OpenUI scale)
# ------------------------------------------------------------------------------
const SPACE_0 := 0
const SPACE_3XS := 2
const SPACE_2XS := 4
const SPACE_XS := 6
const SPACE_S := 8
const SPACE_SM := 10
const SPACE_M := 12
const SPACE_ML := 16
const SPACE_L := 18
const SPACE_XL := 24
const SPACE_2XL := 36
const SPACE_3XL := 48

# ------------------------------------------------------------------------------
# Border Radius Scale
# ------------------------------------------------------------------------------
const RADIUS_NONE := 0
const RADIUS_3XS := 1
const RADIUS_2XS := 2
const RADIUS_XS := 4
const RADIUS_S := 6
const RADIUS_M := 8
const RADIUS_L := 10
const RADIUS_XL := 12
const RADIUS_2XL := 14
const RADIUS_3XL := 16
const RADIUS_4XL := 20
const RADIUS_5XL := 24
const RADIUS_TRACK := 4
const RADIUS_PILL := 12
const RADIUS_FULL := 16  # Safe pill cap for Godot 4 StyleBoxFlat (avoids 9999px miter distortion)
const CORNER_DETAIL := 16
const AA_SIZE := 0.55

## Configures crisp, artifact-free rounded corners on any StyleBoxFlat.
static func apply_crisp_corners(sb: StyleBoxFlat, radius: int, max_radius: int = 24) -> void:
	var r := clampi(radius, 0, max_radius)
	sb.anti_aliasing = true
	sb.anti_aliasing_size = AA_SIZE
	sb.corner_detail = CORNER_DETAIL
	sb.set_corner_radius_all(r)

# ------------------------------------------------------------------------------
# Typography Sizes (px)
# ------------------------------------------------------------------------------
const FONT_2XS := 10
const FONT_XS := 12
const FONT_SM := 14
const FONT_MD := 16
const FONT_LG := 18
const FONT_XL := 20
const FONT_2XL := 24
const FONT_3XL := 28
const FONT_4XL := 32
const FONT_5XL := 36

# ------------------------------------------------------------------------------
# Color Palettes (sRGB equivalents of OpenUI OKLCH tokens)
# ------------------------------------------------------------------------------
# Brand & Destructive
const _ACCENT_DEFAULT := Color("#155DFC")
const _ACCENT_HOVER_DARK := Color("#2B6DFD")
const _ACCENT_HOVER_LIGHT := Color("#124ED8")
const _ACCENT_PRESSED := Color("#0F46C4")
const _ACCENT_DISABLED := Color(0.082353, 0.364706, 0.988235, 0.40)

const _DESTRUCTIVE_DEFAULT := Color("#E7000B")
const _DESTRUCTIVE_HOVER_DARK := Color("#F5252E")
const _DESTRUCTIVE_HOVER_LIGHT := Color("#C8000A")
const _DESTRUCTIVE_PRESSED := Color("#AF0009")
const _DESTRUCTIVE_DISABLED := Color(0.905882, 0.0, 0.043137, 0.40)

# Dark Surfaces & Ink
const _DARK_BG := Color("#09090B")
const _DARK_SURFACE := Color("#111114")
const _DARK_SUNK := Color("#18181C")
const _DARK_ELEVATED := Color("#1C1C21")
const _DARK_HOVER := Color("#232329")
const _DARK_PRESSED := Color("#2A2A31")
const _DARK_INK := Color("#FAFAFA")

# Light Surfaces & Ink
const _LIGHT_BG := Color("#F7F7F8")
const _LIGHT_SURFACE := Color("#FFFFFF")
const _LIGHT_SUNK := Color("#EFEFF2")
const _LIGHT_ELEVATED := Color("#FFFFFF")
const _LIGHT_HOVER := Color("#F1F1F5")
const _LIGHT_PRESSED := Color("#E6E6EC")
const _LIGHT_INK := Color("#0A0A0C")

## Theme mode: "dark" or "light".
var mode: String = "dark"


func _init(p_mode: String = "dark") -> void:
	set_mode(p_mode)


static func dark() -> OpenUITheme:
	return new("dark")


static func light() -> OpenUITheme:
	return new("light")


func set_mode(p_mode: String) -> void:
	var lowered := p_mode.strip_edges().to_lower()
	mode = "light" if lowered == "light" else "dark"


func is_dark() -> bool:
	return mode != "light"


func is_light() -> bool:
	return mode == "light"


# ------------------------------------------------------------------------------
# Surface & Structural Color Getters
# ------------------------------------------------------------------------------
func bg() -> Color:
	return _DARK_BG if is_dark() else _LIGHT_BG


func surface() -> Color:
	return _DARK_SURFACE if is_dark() else _LIGHT_SURFACE


func surface_sunk() -> Color:
	return _DARK_SUNK if is_dark() else _LIGHT_SUNK


func surface_elevated() -> Color:
	return _DARK_ELEVATED if is_dark() else _LIGHT_ELEVATED


func surface_hover() -> Color:
	return _DARK_HOVER if is_dark() else _LIGHT_HOVER


func surface_pressed() -> Color:
	return _DARK_PRESSED if is_dark() else _LIGHT_PRESSED


func overlay() -> Color:
	return Color(0.0, 0.0, 0.0, 0.60) if is_dark() else Color(0.0, 0.0, 0.0, 0.40)


func inverted_bg() -> Color:
	return _DARK_INK if is_dark() else _LIGHT_INK


func inverted_text() -> Color:
	return _DARK_BG if is_dark() else _DARK_INK


func grid_line() -> Color:
	return Color(1.0, 1.0, 1.0, 0.07) if is_dark() else Color(0.0392, 0.0392, 0.0471, 0.08)


# ------------------------------------------------------------------------------
# Border Color Getters (Hairline 8% / Interactive 14% / Emphasis 32%)
# ------------------------------------------------------------------------------
func border() -> Color:
	return Color(1.0, 1.0, 1.0, 0.08) if is_dark() else Color(0.0392, 0.0392, 0.0471, 0.08)


func border_interactive() -> Color:
	return Color(1.0, 1.0, 1.0, 0.14) if is_dark() else Color(0.0392, 0.0392, 0.0471, 0.14)


func border_emphasis() -> Color:
	return Color(1.0, 1.0, 1.0, 0.32) if is_dark() else Color(0.0392, 0.0392, 0.0471, 0.32)


func border_selected() -> Color:
	return _DARK_INK if is_dark() else _LIGHT_INK


# ------------------------------------------------------------------------------
# Text Color Getters
# ------------------------------------------------------------------------------
func text_primary() -> Color:
	return _DARK_INK if is_dark() else _LIGHT_INK


func text_secondary() -> Color:
	if is_dark():
		return Color(_DARK_INK.r, _DARK_INK.g, _DARK_INK.b, 0.65)
	return Color(_LIGHT_INK.r, _LIGHT_INK.g, _LIGHT_INK.b, 0.62)


func text_tertiary() -> Color:
	if is_dark():
		return Color(_DARK_INK.r, _DARK_INK.g, _DARK_INK.b, 0.38)
	return Color(_LIGHT_INK.r, _LIGHT_INK.g, _LIGHT_INK.b, 0.42)


func text_brand() -> Color:
	return Color(0.3765, 0.6471, 0.9804, 1.0) if is_dark() else _ACCENT_DEFAULT


func text_link() -> Color:
	return text_brand()


# ------------------------------------------------------------------------------
# Brand & Destructive Interactive Colors
# ------------------------------------------------------------------------------
func accent() -> Color:
	return _ACCENT_DEFAULT


func accent_hover() -> Color:
	return _ACCENT_HOVER_DARK if is_dark() else _ACCENT_HOVER_LIGHT


func accent_pressed() -> Color:
	return _ACCENT_PRESSED


func accent_disabled() -> Color:
	return _ACCENT_DISABLED


func accent_text() -> Color:
	return _DARK_INK


func destructive() -> Color:
	return _DESTRUCTIVE_DEFAULT


func destructive_hover() -> Color:
	return _DESTRUCTIVE_HOVER_DARK if is_dark() else _DESTRUCTIVE_HOVER_LIGHT


func destructive_pressed() -> Color:
	return _DESTRUCTIVE_PRESSED


func destructive_disabled() -> Color:
	return _DESTRUCTIVE_DISABLED


func destructive_soft() -> Color:
	return Color(0.9059, 0.0, 0.0431, 0.14)


# ------------------------------------------------------------------------------
# Semantic Colors (info, success, warning/alert, danger/error, neutral, purple, pink, brand)
# ------------------------------------------------------------------------------
func _normalize_variant(variant: String) -> String:
	var v := variant.strip_edges().to_lower()
	match v:
		"alert", "amber", "yellow":
			return "warning"
		"error", "destructive", "red", "critical":
			return "danger"
		"green", "positive", "ok":
			return "success"
		"blue":
			return "info"
		"accent", "primary":
			return "brand"
		"gray", "grey", "default", "muted", "":
			return "neutral"
		_:
			return v


func semantic_bg(variant: String) -> Color:
	match _normalize_variant(variant):
		"info":
			return Color(0.2314, 0.5098, 0.9647, 0.14)
		"success":
			return Color(0.1333, 0.7725, 0.3686, 0.14)
		"warning":
			return Color(0.9176, 0.7020, 0.0314, 0.16)
		"danger":
			return Color(0.9059, 0.0, 0.0431, 0.14)
		"purple":
			return Color(0.6588, 0.3333, 0.9686, 0.14)
		"pink":
			return Color(0.9255, 0.2824, 0.6000, 0.14)
		"brand":
			return Color(0.0824, 0.3647, 0.9882, 0.16)
		_:
			return Color(1.0, 1.0, 1.0, 0.07) if is_dark() else Color(0.0392, 0.0392, 0.0471, 0.06)


func semantic_text(variant: String) -> Color:
	var dark_mode := is_dark()
	match _normalize_variant(variant):
		"info":
			return Color(0.5765, 0.7725, 0.9922, 1.0) if dark_mode else Color(0.1137, 0.3059, 0.8471, 1.0)
		"success":
			return Color(0.5255, 0.9373, 0.6745, 1.0) if dark_mode else Color(0.0824, 0.5020, 0.2392, 1.0)
		"warning":
			return Color(0.9922, 0.8784, 0.2784, 1.0) if dark_mode else Color(0.6314, 0.3843, 0.0275, 1.0)
		"danger":
			return Color(0.9882, 0.6471, 0.6471, 1.0) if dark_mode else Color(0.7255, 0.1098, 0.1098, 1.0)
		"purple":
			return Color(0.8471, 0.7059, 0.9961, 1.0) if dark_mode else Color(0.4941, 0.1333, 0.8078, 1.0)
		"pink":
			return Color(0.9765, 0.6588, 0.8314, 1.0) if dark_mode else Color(0.7451, 0.0941, 0.3647, 1.0)
		"brand":
			return Color(0.3765, 0.6471, 0.9804, 1.0) if dark_mode else _ACCENT_DEFAULT
		_:
			return Color(0.8314, 0.8314, 0.8471, 1.0) if dark_mode else Color(0.2471, 0.2471, 0.2745, 1.0)


func semantic_border(variant: String) -> Color:
	match _normalize_variant(variant):
		"info":
			return Color(0.2314, 0.5098, 0.9647, 0.34)
		"success":
			return Color(0.1333, 0.7725, 0.3686, 0.34)
		"warning":
			return Color(0.9176, 0.7020, 0.0314, 0.38)
		"danger":
			return Color(0.9059, 0.0, 0.0431, 0.38)
		"purple":
			return Color(0.6588, 0.3333, 0.9686, 0.34)
		"pink":
			return Color(0.9255, 0.2824, 0.6000, 0.34)
		"brand":
			return Color(0.0824, 0.3647, 0.9882, 0.40)
		_:
			return border_interactive()


# ------------------------------------------------------------------------------
# Chart Color Palettes (CVD-validated 8-series Dashboard + 6-color Intelligent UI)
# ------------------------------------------------------------------------------
func chart_palette() -> PackedColorArray:
	if is_dark():
		return PackedColorArray([
			Color("#7b72f2"),  # Series 1 — Indigo
			Color("#16b76f"),  # Series 2 — Emerald
			Color("#ffc700"),  # Series 3 — Amber
			Color("#df507b"),  # Series 4 — Rose
			Color("#3894ff"),  # Series 5 — Azure
			Color("#ff8000"),  # Series 6 — Orange
			Color("#b8693a"),  # Series 7 — Sienna
			Color("#00cbd9"),  # Series 8 — Cyan
		])
	return PackedColorArray([
		Color("#6155e8"),  # Series 1 — Indigo
		Color("#16b76f"),  # Series 2 — Emerald
		Color("#ffc700"),  # Series 3 — Amber
		Color("#df507b"),  # Series 4 — Rose
		Color("#3894ff"),  # Series 5 — Azure
		Color("#ff8000"),  # Series 6 — Orange
		Color("#a0522d"),  # Series 7 — Sienna
		Color("#00cbd9"),  # Series 8 — Cyan
	])


func chart_palette_6() -> PackedColorArray:
	return PackedColorArray([
		Color("#0285ff"),  # chart1 — Blue
		Color("#00a67d"),  # chart2 — Teal
		Color("#8b5cf6"),  # chart3 — Violet
		Color("#f4a340"),  # chart4 — Amber
		Color("#e46d91"),  # chart5 — Rose
		Color("#4b9ca6"),  # chart6 — Slate Cyan
	])


func series_color(index: int, use_six_color: bool = false) -> Color:
	var pal := chart_palette_6() if use_six_color else chart_palette()
	if pal.is_empty():
		return accent()
	var idx := posmod(index, pal.size())
	return pal[idx]


# ------------------------------------------------------------------------------
# Spacing Helper
# ------------------------------------------------------------------------------
func space(token: String) -> int:
	match token.strip_edges().to_lower():
		"none", "0", "000":
			return SPACE_0
		"3xs":
			return SPACE_3XS
		"2xs", "tight":
			return SPACE_2XS
		"xs":
			return SPACE_XS
		"s", "sm", "small", "inner":
			return SPACE_S
		"s-m":
			return SPACE_SM
		"m", "md", "medium", "group":
			return SPACE_M
		"m-l", "ml":
			return SPACE_ML
		"l", "lg", "large":
			return SPACE_L
		"xl", "section":
			return SPACE_XL
		"2xl":
			return SPACE_2XL
		"3xl":
			return SPACE_3XL
		_:
			return SPACE_M


# ------------------------------------------------------------------------------
# StyleBox Builders
# ------------------------------------------------------------------------------
func make_panel(variant: String = "card", radius: int = RADIUS_XL, border_width: int = 1) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	apply_crisp_corners(sb, radius, 24)
	sb.set_border_width_all(maxi(0, border_width))
	sb.content_margin_left = SPACE_ML
	sb.content_margin_right = SPACE_ML
	sb.content_margin_top = SPACE_ML
	sb.content_margin_bottom = SPACE_ML

	match variant.strip_edges().to_lower():
		"bg", "background":
			sb.bg_color = bg()
			sb.border_color = Color(0.0, 0.0, 0.0, 0.0)
			sb.set_border_width_all(0)
		"sunk", "subtle":
			sb.bg_color = surface_sunk()
			sb.border_color = border()
		"elevated", "popover":
			sb.bg_color = surface_elevated()
			sb.border_color = border_interactive()
			sb.shadow_color = Color(0.0, 0.0, 0.0, 0.32 if is_dark() else 0.10)
			sb.shadow_size = 12
			sb.shadow_offset = Vector2(0, 4)
		"tooltip":
			sb.bg_color = surface_elevated()
			sb.border_color = border_emphasis()
			sb.content_margin_left = SPACE_M
			sb.content_margin_right = SPACE_M
			sb.content_margin_top = SPACE_S
			sb.content_margin_bottom = SPACE_S
			sb.shadow_color = Color(0.0, 0.0, 0.0, 0.40 if is_dark() else 0.14)
			sb.shadow_size = 10
			sb.shadow_offset = Vector2(0, 4)
		"clear", "ghost", "transparent":
			sb.bg_color = Color(0.0, 0.0, 0.0, 0.0)
			sb.border_color = Color(0.0, 0.0, 0.0, 0.0)
			sb.set_border_width_all(0)
		_:
			# "card" / "surface" / default
			sb.bg_color = surface()
			sb.border_color = border()
			if is_light():
				sb.shadow_color = Color(0.0, 0.0, 0.0, 0.04)
				sb.shadow_size = 4
				sb.shadow_offset = Vector2(0, 1)
	return sb


func make_card_hover(variant: String = "card", radius: int = RADIUS_XL, border_width: int = 1) -> StyleBoxFlat:
	var sb := make_panel(variant, radius, border_width)
	sb.bg_color = surface_hover() if variant != "clear" else Color(1.0, 1.0, 1.0, 0.04)
	sb.border_color = border_emphasis()
	sb.shadow_color = Color(0.0, 0.0, 0.0, 0.24 if is_dark() else 0.08)
	sb.shadow_size = 8
	sb.shadow_offset = Vector2(0, 2)
	return sb


func make_button(
	variant: String = "primary",
	state: String = "normal",
	destructive_flag: bool = false,
	radius: int = RADIUS_M
) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	apply_crisp_corners(sb, radius, 16)
	sb.content_margin_left = SPACE_ML
	sb.content_margin_right = SPACE_ML
	sb.content_margin_top = SPACE_S
	sb.content_margin_bottom = SPACE_S

	var v := variant.strip_edges().to_lower()
	var s := state.strip_edges().to_lower()

	if s == "focus":
		sb.bg_color = Color(0.0, 0.0, 0.0, 0.0)
		sb.set_border_width_all(2)
		sb.border_color = destructive() if destructive_flag else accent()
		sb.expand_margin_left = 2.0
		sb.expand_margin_right = 2.0
		sb.expand_margin_top = 2.0
		sb.expand_margin_bottom = 2.0
		return sb

	if v == "primary" or v == "solid":
		sb.set_border_width_all(0)
		if destructive_flag:
			match s:
				"hover":
					sb.bg_color = destructive_hover()
				"pressed":
					sb.bg_color = destructive_pressed()
				"disabled":
					sb.bg_color = destructive_disabled()
				_:
					sb.bg_color = destructive()
		else:
			match s:
				"hover":
					sb.bg_color = accent_hover()
				"pressed":
					sb.bg_color = accent_pressed()
				"disabled":
					sb.bg_color = accent_disabled()
				_:
					sb.bg_color = accent()
	elif v == "secondary" or v == "outline":
		sb.set_border_width_all(1)
		if destructive_flag:
			sb.border_color = semantic_border("danger")
			match s:
				"hover":
					sb.bg_color = Color(0.9059, 0.0, 0.0431, 0.14)
				"pressed":
					sb.bg_color = Color(0.9059, 0.0, 0.0431, 0.22)
				"disabled":
					sb.bg_color = Color(0.9059, 0.0, 0.0431, 0.04)
				_:
					sb.bg_color = Color(0.9059, 0.0, 0.0431, 0.08)
		else:
			match s:
				"hover":
					sb.bg_color = surface_hover()
					sb.border_color = border_emphasis()
				"pressed":
					sb.bg_color = surface_pressed()
					sb.border_color = border_emphasis()
				"disabled":
					sb.bg_color = surface_sunk()
					sb.border_color = border()
				_:
					sb.bg_color = surface_elevated() if is_dark() else surface()
					sb.border_color = border_interactive()
	else:
		# "tertiary" / "ghost" / "link"
		sb.set_border_width_all(0)
		if destructive_flag:
			match s:
				"hover":
					sb.bg_color = Color(0.9059, 0.0, 0.0431, 0.12)
				"pressed":
					sb.bg_color = Color(0.9059, 0.0, 0.0431, 0.20)
				_:
					sb.bg_color = Color(0.0, 0.0, 0.0, 0.0)
		else:
			match s:
				"hover":
					sb.bg_color = Color(1.0, 1.0, 1.0, 0.07) if is_dark() else Color(0.0, 0.0, 0.0, 0.05)
				"pressed":
					sb.bg_color = Color(1.0, 1.0, 1.0, 0.12) if is_dark() else Color(0.0, 0.0, 0.0, 0.09)
				_:
					sb.bg_color = Color(0.0, 0.0, 0.0, 0.0)
	return sb


func make_input(state: String = "normal", radius: int = RADIUS_M) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	apply_crisp_corners(sb, radius, 16)
	sb.content_margin_left = SPACE_M
	sb.content_margin_right = SPACE_M
	sb.content_margin_top = SPACE_S
	sb.content_margin_bottom = SPACE_S

	match state.strip_edges().to_lower():
		"focus":
			sb.bg_color = surface_sunk() if is_dark() else surface()
			sb.set_border_width_all(2)
			sb.border_color = accent()
		"error", "invalid":
			sb.bg_color = surface_sunk() if is_dark() else surface()
			sb.set_border_width_all(2)
			sb.border_color = destructive()
		"hover":
			sb.bg_color = surface_sunk() if is_dark() else surface()
			sb.set_border_width_all(1)
			sb.border_color = border_emphasis()
		"disabled", "read_only":
			sb.bg_color = Color(surface_sunk().r, surface_sunk().g, surface_sunk().b, 0.65)
			sb.set_border_width_all(1)
			sb.border_color = border()
		_:
			sb.bg_color = surface_sunk() if is_dark() else surface()
			sb.set_border_width_all(1)
			sb.border_color = border_interactive()
	return sb


func make_tag(variant: String = "neutral", radius: int = RADIUS_PILL) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	apply_crisp_corners(sb, radius, RADIUS_PILL)
	sb.set_border_width_all(1)
	sb.bg_color = semantic_bg(variant)
	sb.border_color = semantic_border(variant)
	sb.content_margin_left = SPACE_SM
	sb.content_margin_right = SPACE_SM
	sb.content_margin_top = SPACE_2XS
	sb.content_margin_bottom = SPACE_2XS
	return sb


func make_callout(variant: String = "info", radius: int = RADIUS_L) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	apply_crisp_corners(sb, radius, 16)
	sb.bg_color = semantic_bg(variant)
	sb.border_color = semantic_border(variant)
	# Uniform 1px border avoids Godot StyleBoxFlat asymmetric corner tapering artifacts;
	# left accent stripes are drawn cleanly by inner accent bars where needed.
	sb.set_border_width_all(1)
	sb.content_margin_left = SPACE_ML
	sb.content_margin_right = SPACE_ML
	sb.content_margin_top = SPACE_M
	sb.content_margin_bottom = SPACE_M
	return sb


func make_separator(vertical: bool = false) -> StyleBoxLine:
	var sb := StyleBoxLine.new()
	sb.color = border()
	sb.thickness = 1
	sb.vertical = vertical
	return sb


# ------------------------------------------------------------------------------
# Full Godot Theme Builder
# ------------------------------------------------------------------------------
func build_godot_theme() -> Theme:
	var t := Theme.new()
	t.default_font_size = FONT_SM

	# Panels
	t.set_stylebox("panel", "Panel", make_panel("card", RADIUS_XL, 1))
	t.set_stylebox("panel", "PanelContainer", make_panel("card", RADIUS_XL, 1))

	# Labels & RichTextLabel
	t.set_color("font_color", "Label", text_primary())
	t.set_font_size("font_size", "Label", FONT_SM)
	t.set_color("default_color", "RichTextLabel", text_primary())
	t.set_font_size("normal_font_size", "RichTextLabel", FONT_SM)
	t.set_font_size("bold_font_size", "RichTextLabel", FONT_SM)
	t.set_font_size("italics_font_size", "RichTextLabel", FONT_SM)
	t.set_font_size("mono_font_size", "RichTextLabel", FONT_XS)

	# Buttons (secondary default so generic controls blend cleanly; primary applied via override)
	t.set_stylebox("normal", "Button", make_button("secondary", "normal", false, RADIUS_M))
	t.set_stylebox("hover", "Button", make_button("secondary", "hover", false, RADIUS_M))
	t.set_stylebox("pressed", "Button", make_button("secondary", "pressed", false, RADIUS_M))
	t.set_stylebox("disabled", "Button", make_button("secondary", "disabled", false, RADIUS_M))
	t.set_stylebox("focus", "Button", make_button("secondary", "focus", false, RADIUS_M))
	t.set_color("font_color", "Button", text_primary())
	t.set_color("font_hover_color", "Button", text_primary())
	t.set_color("font_pressed_color", "Button", text_primary())
	t.set_color("font_focus_color", "Button", text_primary())
	t.set_color("font_disabled_color", "Button", text_tertiary())
	t.set_font_size("font_size", "Button", FONT_SM)

	# LineEdit
	t.set_stylebox("normal", "LineEdit", make_input("normal", RADIUS_M))
	t.set_stylebox("focus", "LineEdit", make_input("focus", RADIUS_M))
	t.set_stylebox("read_only", "LineEdit", make_input("read_only", RADIUS_M))
	t.set_color("font_color", "LineEdit", text_primary())
	t.set_color("font_uneditable_color", "LineEdit", text_secondary())
	t.set_color("font_placeholder_color", "LineEdit", text_tertiary())
	t.set_color("caret_color", "LineEdit", accent())
	t.set_color("selection_color", "LineEdit", Color(accent().r, accent().g, accent().b, 0.35))
	t.set_font_size("font_size", "LineEdit", FONT_SM)

	# TextEdit
	t.set_stylebox("normal", "TextEdit", make_input("normal", RADIUS_M))
	t.set_stylebox("focus", "TextEdit", make_input("focus", RADIUS_M))
	t.set_stylebox("read_only", "TextEdit", make_input("read_only", RADIUS_M))
	t.set_color("font_color", "TextEdit", text_primary())
	t.set_color("font_readonly_color", "TextEdit", text_secondary())
	t.set_color("font_placeholder_color", "TextEdit", text_tertiary())
	t.set_color("caret_color", "TextEdit", accent())
	t.set_color("selection_color", "TextEdit", Color(accent().r, accent().g, accent().b, 0.35))
	t.set_color("background_color", "TextEdit", surface_sunk() if is_dark() else surface())
	t.set_font_size("font_size", "TextEdit", FONT_SM)

	# OptionButton
	t.set_stylebox("normal", "OptionButton", make_input("normal", RADIUS_M))
	t.set_stylebox("hover", "OptionButton", make_input("hover", RADIUS_M))
	t.set_stylebox("pressed", "OptionButton", make_input("focus", RADIUS_M))
	t.set_stylebox("disabled", "OptionButton", make_input("disabled", RADIUS_M))
	t.set_stylebox("focus", "OptionButton", make_button("secondary", "focus", false, RADIUS_M))
	t.set_color("font_color", "OptionButton", text_primary())
	t.set_color("font_hover_color", "OptionButton", text_primary())
	t.set_color("font_pressed_color", "OptionButton", text_primary())
	t.set_color("font_focus_color", "OptionButton", text_primary())
	t.set_color("font_disabled_color", "OptionButton", text_tertiary())
	t.set_font_size("font_size", "OptionButton", FONT_SM)

	# PopupMenu
	var popup_panel := make_panel("elevated", RADIUS_L, 1)
	popup_panel.content_margin_left = SPACE_XS
	popup_panel.content_margin_right = SPACE_XS
	popup_panel.content_margin_top = SPACE_XS
	popup_panel.content_margin_bottom = SPACE_XS
	var popup_hover := StyleBoxFlat.new()
	apply_crisp_corners(popup_hover, RADIUS_S, 12)
	popup_hover.bg_color = surface_hover()
	popup_hover.content_margin_left = SPACE_S
	popup_hover.content_margin_right = SPACE_S
	popup_hover.content_margin_top = SPACE_XS
	popup_hover.content_margin_bottom = SPACE_XS
	t.set_stylebox("panel", "PopupMenu", popup_panel)
	t.set_stylebox("hover", "PopupMenu", popup_hover)
	t.set_stylebox("separator", "PopupMenu", make_separator(false))
	t.set_color("font_color", "PopupMenu", text_primary())
	t.set_color("font_hover_color", "PopupMenu", text_primary())
	t.set_color("font_disabled_color", "PopupMenu", text_tertiary())
	t.set_color("font_separator_color", "PopupMenu", text_secondary())
	t.set_font_size("font_size", "PopupMenu", FONT_SM)

	# TabContainer & TabBar (uniform rounded pill tabs — zero asymmetric border curl)
	var tab_panel := make_panel("card", RADIUS_L, 1)
	var tab_selected := StyleBoxFlat.new()
	apply_crisp_corners(tab_selected, RADIUS_M, 12)
	tab_selected.bg_color = surface_elevated() if is_dark() else surface()
	tab_selected.border_color = border_interactive()
	tab_selected.set_border_width_all(1)
	tab_selected.content_margin_left = SPACE_ML
	tab_selected.content_margin_right = SPACE_ML
	tab_selected.content_margin_top = SPACE_S
	tab_selected.content_margin_bottom = SPACE_S

	var tab_unselected := StyleBoxFlat.new()
	tab_unselected.bg_color = Color(0.0, 0.0, 0.0, 0.0)
	tab_unselected.content_margin_left = SPACE_ML
	tab_unselected.content_margin_right = SPACE_ML
	tab_unselected.content_margin_top = SPACE_S
	tab_unselected.content_margin_bottom = SPACE_S

	var tab_hovered := StyleBoxFlat.new()
	apply_crisp_corners(tab_hovered, RADIUS_M, 12)
	tab_hovered.bg_color = Color(1.0, 1.0, 1.0, 0.05) if is_dark() else Color(0.0, 0.0, 0.0, 0.04)
	tab_hovered.content_margin_left = SPACE_ML
	tab_hovered.content_margin_right = SPACE_ML
	tab_hovered.content_margin_top = SPACE_S
	tab_hovered.content_margin_bottom = SPACE_S

	for tab_type in ["TabContainer", "TabBar"]:
		t.set_stylebox("panel", tab_type, tab_panel)
		t.set_stylebox("tab_selected", tab_type, tab_selected)
		t.set_stylebox("tab_unselected", tab_type, tab_unselected)
		t.set_stylebox("tab_hovered", tab_type, tab_hovered)
		t.set_stylebox("tab_disabled", tab_type, tab_unselected)
		t.set_stylebox("tab_focus", tab_type, make_button("secondary", "focus", false, RADIUS_S))
		t.set_color("font_selected_color", tab_type, text_primary())
		t.set_color("font_unselected_color", tab_type, text_secondary())
		t.set_color("font_hovered_color", tab_type, text_primary())
		t.set_color("font_disabled_color", tab_type, text_tertiary())
		t.set_font_size("font_size", tab_type, FONT_SM)

	# HSlider & VSlider
	var slider_track := StyleBoxFlat.new()
	apply_crisp_corners(slider_track, RADIUS_TRACK, RADIUS_TRACK)
	slider_track.bg_color = border_interactive()
	slider_track.content_margin_top = 3
	slider_track.content_margin_bottom = 3
	slider_track.content_margin_left = 3
	slider_track.content_margin_right = 3

	var slider_fill := StyleBoxFlat.new()
	apply_crisp_corners(slider_fill, RADIUS_TRACK, RADIUS_TRACK)
	slider_fill.bg_color = accent()

	var slider_fill_hl := StyleBoxFlat.new()
	apply_crisp_corners(slider_fill_hl, RADIUS_TRACK, RADIUS_TRACK)
	slider_fill_hl.bg_color = accent_hover()

	for slider_type in ["HSlider", "VSlider"]:
		t.set_stylebox("slider", slider_type, slider_track)
		t.set_stylebox("grabber_area", slider_type, slider_fill)
		t.set_stylebox("grabber_area_highlight", slider_type, slider_fill_hl)

	# CheckBox & CheckButton
	var check_empty := StyleBoxEmpty.new()
	var check_hover := StyleBoxFlat.new()
	apply_crisp_corners(check_hover, RADIUS_S, 10)
	check_hover.bg_color = Color(1.0, 1.0, 1.0, 0.04) if is_dark() else Color(0.0, 0.0, 0.0, 0.04)
	check_hover.content_margin_left = SPACE_XS
	check_hover.content_margin_right = SPACE_XS
	check_hover.content_margin_top = SPACE_2XS
	check_hover.content_margin_bottom = SPACE_2XS
	for check_type in ["CheckBox", "CheckButton"]:
		t.set_stylebox("normal", check_type, check_empty)
		t.set_stylebox("pressed", check_type, check_empty)
		t.set_stylebox("hover", check_type, check_hover)
		t.set_stylebox("hover_pressed", check_type, check_hover)
		t.set_stylebox("disabled", check_type, check_empty)
		t.set_stylebox("focus", check_type, make_button("secondary", "focus", false, RADIUS_S))
		t.set_color("font_color", check_type, text_primary())
		t.set_color("font_hover_color", check_type, text_primary())
		t.set_color("font_pressed_color", check_type, text_primary())
		t.set_color("font_hover_pressed_color", check_type, text_primary())
		t.set_color("font_disabled_color", check_type, text_tertiary())
		t.set_font_size("font_size", check_type, FONT_SM)

	# ProgressBar
	var pb_bg := StyleBoxFlat.new()
	apply_crisp_corners(pb_bg, RADIUS_TRACK, RADIUS_TRACK)
	pb_bg.bg_color = surface_sunk()
	pb_bg.set_border_width_all(1)
	pb_bg.border_color = border()
	var pb_fill := StyleBoxFlat.new()
	apply_crisp_corners(pb_fill, RADIUS_TRACK, RADIUS_TRACK)
	pb_fill.bg_color = accent()
	t.set_stylebox("background", "ProgressBar", pb_bg)
	t.set_stylebox("fill", "ProgressBar", pb_fill)
	t.set_color("font_color", "ProgressBar", text_primary())

	# ScrollBars (VScrollBar & HScrollBar)
	var sb_track := StyleBoxFlat.new()
	sb_track.bg_color = Color(0.0, 0.0, 0.0, 0.0)
	sb_track.content_margin_left = 3
	sb_track.content_margin_right = 3
	sb_track.content_margin_top = 3
	sb_track.content_margin_bottom = 3

	var sb_grabber := StyleBoxFlat.new()
	apply_crisp_corners(sb_grabber, RADIUS_TRACK, RADIUS_TRACK)
	sb_grabber.bg_color = Color(1.0, 1.0, 1.0, 0.16) if is_dark() else Color(0.0, 0.0, 0.0, 0.18)

	var sb_grabber_hl := StyleBoxFlat.new()
	apply_crisp_corners(sb_grabber_hl, RADIUS_TRACK, RADIUS_TRACK)
	sb_grabber_hl.bg_color = Color(1.0, 1.0, 1.0, 0.28) if is_dark() else Color(0.0, 0.0, 0.0, 0.30)

	var sb_grabber_pressed := StyleBoxFlat.new()
	apply_crisp_corners(sb_grabber_pressed, RADIUS_TRACK, RADIUS_TRACK)
	sb_grabber_pressed.bg_color = Color(1.0, 1.0, 1.0, 0.42) if is_dark() else Color(0.0, 0.0, 0.0, 0.42)

	for scroll_type in ["VScrollBar", "HScrollBar"]:
		t.set_stylebox("scroll", scroll_type, sb_track)
		t.set_stylebox("scroll_focus", scroll_type, sb_track)
		t.set_stylebox("grabber", scroll_type, sb_grabber)
		t.set_stylebox("grabber_highlight", scroll_type, sb_grabber_hl)
		t.set_stylebox("grabber_pressed", scroll_type, sb_grabber_pressed)

	# Separators
	t.set_stylebox("separator", "HSeparator", make_separator(false))
	t.set_stylebox("separator", "VSeparator", make_separator(true))

	# Tooltips
	t.set_stylebox("panel", "TooltipPanel", make_panel("tooltip", RADIUS_M, 1))
	t.set_color("font_color", "TooltipLabel", text_primary())
	t.set_font_size("font_size", "TooltipLabel", FONT_XS)

	return t
