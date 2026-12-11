class_name OpenUICardBlocks
extends RefCounted
## Structured Card Blocks & Inline Card Building Blocks (12 renderable native Godot Controls +
## 5 data sub-components registered in OpenUIStandardLibrary = 17 components):
## - Inline building blocks: Text, BoldText, IconText, ImageText, ImageTextLarge,
##   MetricIndicatorInline, MetricIndicatorWithStrikethrough
## - Structured card blocks: SnippetCardBlock, OverviewCardBlock, ContextCardBlock,
##   CompositeCardBlock, VisualCardBlock

const _H = preload("res://addons/openui/components/content/openui_ui_helpers.gd")
const _MD = preload("res://addons/openui/components/content/markdown_to_bbcode.gd")


# ==============================================================================
# Shared Helpers (Item-Context Action Merging, Prop Extraction, Compact Images)
# ==============================================================================

static func _drop_empty_context(item_ctx: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for k in item_ctx:
		var v: Variant = item_ctx[k]
		if v == null:
			continue
		if typeof(v) == TYPE_STRING and (v as String).is_empty():
			continue
		out[k] = v
	return out


static func _merge_item_context(action_plan: Variant, item_ctx: Dictionary) -> Variant:
	var clean_ctx := _drop_empty_context(item_ctx)
	if action_plan == null:
		return {
			"type": "continue_conversation",
			"params": clean_ctx,
		}

	if OpenUITypes.is_action_plan(action_plan):
		if clean_ctx.is_empty():
			return action_plan
		var src_plan: OpenUITypes.ActionPlan = action_plan
		var suffix := "Selected item: %s" % JSON.stringify(clean_ctx)
		var cloned_steps: Array = []
		for raw_s in src_plan.steps:
			if not OpenUITypes.is_action_step(raw_s):
				continue
			var s: OpenUITypes.ActionStep = raw_s
			var ns := OpenUITypes.ActionStep.new(s.step_type)
			ns.message = s.message
			ns.context = s.context
			ns.has_context = s.has_context
			ns.url = s.url
			ns.target = s.target
			ns.value_ast = s.value_ast
			ns.targets = s.targets.duplicate()
			ns.statement_id = s.statement_id
			ns.ref_type = s.ref_type
			ns.action_name = s.action_name
			ns.params = s.params.duplicate(true)
			ns.is_trusted_custom = s.is_trusted_custom
			if ns.step_type == "continue_conversation":
				if not ns.has_context or ns.context == null:
					ns.context = suffix
				elif typeof(ns.context) == TYPE_STRING:
					ns.context = "%s\n%s" % [ns.context as String, suffix]
				else:
					ns.context = "%s\n%s" % [JSON.stringify(ns.context), suffix]
				ns.has_context = true
			cloned_steps.append(ns)
		return OpenUITypes.ActionPlan.new(cloned_steps)

	if typeof(action_plan) == TYPE_DICTIONARY:
		var d: Dictionary = action_plan
		var merged_params: Dictionary = {}
		if typeof(d.get("params", null)) == TYPE_DICTIONARY:
			merged_params = (d["params"] as Dictionary).duplicate(true)
		if d.has("url") and d["url"] != null:
			merged_params["url"] = d["url"]
		if d.has("context") and d["context"] != null:
			merged_params["context"] = d["context"]
		for k in clean_ctx:
			merged_params[k] = clean_ctx[k]
		var out_dict: Dictionary = {
			"type": str(d.get("type", "continue_conversation")),
			"params": merged_params,
		}
		return out_dict

	return action_plan


static func _node_str_prop(node: Variant, key: String) -> String:
	var p := _H.extract_props(node)
	if p.is_empty():
		return ""
	return _H.prop_str(p, key, "")


static func _with_prop_overrides(node: Variant, overrides: Dictionary) -> Variant:
	if node is OpenUITypes.ElementNode:
		var cloned := (node as OpenUITypes.ElementNode).duplicate_shallow()
		for k in overrides:
			if overrides[k] == null:
				cloned.props.erase(k)
			else:
				cloned.props[k] = overrides[k]
		return cloned
	return node


static func _escape_bbcode(text: String) -> String:
	return text.replace("[", "[lb]")


static func _resolve_gap(raw_gap: Variant, theme: OpenUITheme, fallback: int = OpenUITheme.SPACE_M) -> int:
	if raw_gap == null:
		return fallback
	var t := typeof(raw_gap)
	if t == TYPE_INT or t == TYPE_FLOAT:
		return clampi(int(round(float(raw_gap))), 0, 40)
	if t == TYPE_STRING:
		var s := (raw_gap as String).strip_edges()
		if s.is_empty():
			return fallback
		if s.is_valid_float():
			return clampi(int(round(s.to_float())), 0, 40)
		return theme.space(s)
	return fallback


static func _set_mouse_ignore_tree(node: Node) -> void:
	if node is Control:
		(node as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
	for ch in node.get_children():
		_set_mouse_ignore_tree(ch)


# ==============================================================================
# Compact Rounded Image Box (res://, user://, async http(s)://, fallback badge)
# ==============================================================================

class CompactImageBox extends PanelContainer:
	var _stack: Control = null
	var _tex_rect: TextureRect = null
	var _placeholder_lbl: Label = null
	var _http: HTTPRequest = null
	var _loaded_src: String = ""
	var _pending_src: String = ""

	func _init() -> void:
		clip_contents = true
		mouse_filter = Control.MOUSE_FILTER_IGNORE

		_stack = Control.new()
		_stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_stack.size_flags_vertical = Control.SIZE_EXPAND_FILL
		_stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(_stack)

		_tex_rect = TextureRect.new()
		_tex_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_tex_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		_tex_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		_tex_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_tex_rect.visible = false
		_stack.add_child(_tex_rect)

		_placeholder_lbl = Label.new()
		_placeholder_lbl.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_placeholder_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_placeholder_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_placeholder_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_stack.add_child(_placeholder_lbl)

	func _ready() -> void:
		if not _pending_src.is_empty():
			var url := _pending_src
			_pending_src = ""
			_start_http(url)

	func configure(
		src: String,
		alt: String,
		theme: OpenUITheme,
		min_size: Vector2,
		radius: int = OpenUITheme.RADIUS_M,
		draw_border: bool = true,
		round_bottom: bool = true
	) -> void:
		custom_minimum_size = min_size
		var sb := StyleBoxFlat.new()
		OpenUITheme.apply_crisp_corners(sb, radius, 20)
		if not round_bottom:
			sb.corner_radius_bottom_left = 0
			sb.corner_radius_bottom_right = 0
		sb.bg_color = theme.surface_sunk()
		sb.set_border_width_all(1 if draw_border else 0)
		sb.border_color = theme.border()
		sb.content_margin_left = 0
		sb.content_margin_right = 0
		sb.content_margin_top = 0
		sb.content_margin_bottom = 0
		add_theme_stylebox_override("panel", sb)

		var clean_alt := alt.strip_edges()
		if min_size.x > 0.0 and min_size.x <= 64.0 and not clean_alt.is_empty():
			_placeholder_lbl.text = clean_alt.substr(0, 1).to_upper()
			_placeholder_lbl.add_theme_font_size_override("font_size", OpenUITheme.FONT_SM)
		else:
			_placeholder_lbl.text = "▣"
			_placeholder_lbl.add_theme_font_size_override("font_size", OpenUITheme.FONT_XL)
		_placeholder_lbl.add_theme_color_override("font_color", theme.text_tertiary())

		var clean_src := src.strip_edges()
		if clean_src != _loaded_src:
			_loaded_src = clean_src
			_load_source(clean_src)

	func _load_source(src: String) -> void:
		_tex_rect.texture = null
		_tex_rect.visible = false
		_placeholder_lbl.visible = true
		if src.is_empty():
			return
		if src.begins_with("res://") or src.begins_with("user://"):
			if ResourceLoader.exists(src):
				var res := ResourceLoader.load(src)
				if res is Texture2D:
					_apply_texture(res as Texture2D)
					return
			var img := Image.new()
			if img.load(src) == OK:
				_apply_texture(ImageTexture.create_from_image(img))
			return
		if src.begins_with("https://") or src.begins_with("http://"):
			if DisplayServer.get_name() == "headless":
				return
			if is_inside_tree():
				_start_http(src)
			else:
				_pending_src = src

	func _start_http(url: String) -> void:
		if _http == null:
			_http = HTTPRequest.new()
			_http.timeout = 8.0
			_http.request_completed.connect(_on_http_done)
			add_child(_http)
		else:
			_http.cancel_request()
		var err := _http.request(url)
		if err != OK:
			_tex_rect.visible = false
			_placeholder_lbl.visible = true

	func _on_http_done(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
		if result != HTTPRequest.RESULT_SUCCESS or code < 200 or code >= 300 or body.is_empty():
			return
		var img := Image.new()
		var err := img.load_png_from_buffer(body)
		if err != OK:
			err = img.load_jpg_from_buffer(body)
		if err != OK:
			err = img.load_webp_from_buffer(body)
		if err == OK:
			_apply_texture(ImageTexture.create_from_image(img))

	func _apply_texture(tex: Texture2D) -> void:
		_tex_rect.texture = tex
		_tex_rect.visible = true
		_placeholder_lbl.visible = false


# ==============================================================================
# 1 & 2. Text / BoldText
# ==============================================================================

class TextInlineComponent extends VBoxContainer:
	var _is_bold: bool = false
	var _primary_lbl: Label = null
	var _subtext_lbl: Label = null

	func _init(p_bold: bool = false) -> void:
		_is_bold = p_bold
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		add_theme_constant_override("separation", OpenUITheme.SPACE_3XS)

		_primary_lbl = Label.new()
		_primary_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_primary_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		add_child(_primary_lbl)

		_subtext_lbl = Label.new()
		_subtext_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_subtext_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_subtext_lbl.visible = false
		add_child(_subtext_lbl)

	func apply_openui_props(props: Dictionary, ctx: Variant) -> void:
		var theme := OpenUICardBlocks._H.get_theme(ctx)
		var variant := OpenUICardBlocks._H.prop_str(props, "variant", "text").strip_edges().to_lower()
		var value_str := OpenUICardBlocks._H.prop_str(props, "value", "")
		if value_str.is_empty() and not variant.is_empty() and variant != "text" and variant != "number":
			value_str = OpenUICardBlocks._H.prop_str(props, "variant", "")
			variant = "text"
		var subtext := OpenUICardBlocks._H.prop_str(props, "subtext", "")
		var sub_variant := OpenUICardBlocks._H.prop_str(props, "subtextVariant", "text").strip_edges().to_lower()
		var size_tok := OpenUICardBlocks._H.prop_str(props, "size", "sm").strip_edges().to_lower()

		var primary_sz := OpenUITheme.FONT_SM
		var sub_sz := OpenUITheme.FONT_XS
		match size_tok:
			"xs":
				primary_sz = OpenUITheme.FONT_XS
				sub_sz = OpenUITheme.FONT_2XS + 1
			"md":
				primary_sz = OpenUITheme.FONT_MD
				sub_sz = OpenUITheme.FONT_XS
			"lg":
				primary_sz = OpenUITheme.FONT_LG
				sub_sz = OpenUITheme.FONT_SM
			_:
				primary_sz = OpenUITheme.FONT_SM
				sub_sz = OpenUITheme.FONT_XS

		_primary_lbl.text = value_str
		_primary_lbl.add_theme_color_override("font_color", theme.text_primary())
		_primary_lbl.add_theme_font_size_override("font_size", primary_sz)
		if _is_bold:
			_primary_lbl.add_theme_font_override("font", OpenUICardBlocks._H.bold_font())
		elif variant == "number":
			_primary_lbl.add_theme_font_override("font", OpenUICardBlocks._H.mono_font())
		else:
			_primary_lbl.remove_theme_font_override("font")

		_subtext_lbl.text = subtext
		_subtext_lbl.visible = not subtext.is_empty()
		_subtext_lbl.add_theme_font_size_override("font_size", sub_sz)
		var sub_color := theme.text_secondary()
		if sub_variant == "metric":
			if subtext.begins_with("+"):
				sub_color = theme.semantic_text("success")
			elif subtext.begins_with("-"):
				sub_color = theme.semantic_text("danger")
		_subtext_lbl.add_theme_color_override("font_color", sub_color)


# ==============================================================================
# 3. IconText
# ==============================================================================

class IconTextComponent extends BoxContainer:
	var _badge: PanelContainer = null
	var _icon_lbl: Label = null
	var _text_col: VBoxContainer = null
	var _title_lbl: Label = null
	var _sub_lbl: Label = null

	func _init() -> void:
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		add_theme_constant_override("separation", OpenUITheme.SPACE_SM)

		_badge = PanelContainer.new()
		_badge.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		_badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		add_child(_badge)

		_icon_lbl = Label.new()
		_icon_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_icon_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_icon_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_icon_lbl.size_flags_vertical = Control.SIZE_EXPAND_FILL
		_badge.add_child(_icon_lbl)

		_text_col = VBoxContainer.new()
		_text_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_text_col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		_text_col.add_theme_constant_override("separation", OpenUITheme.SPACE_3XS)
		add_child(_text_col)

		_title_lbl = Label.new()
		_title_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_text_col.add_child(_title_lbl)

		_sub_lbl = Label.new()
		_sub_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_sub_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_sub_lbl.visible = false
		_text_col.add_child(_sub_lbl)

	func apply_openui_props(props: Dictionary, ctx: Variant) -> void:
		var theme := OpenUICardBlocks._H.get_theme(ctx)
		var glyph := OpenUICardBlocks._H.icon_glyph(props.get("icon", null))
		var icon_variant := OpenUICardBlocks._H.prop_str(props, "iconVariant", "neutral").strip_edges().to_lower()
		var icon_size := OpenUICardBlocks._H.prop_str(props, "iconSize", "m").strip_edges().to_lower()
		var title := OpenUICardBlocks._H.prop_str(props, "title", "")
		var subtitle := OpenUICardBlocks._H.prop_str(props, "subtitle", "")
		var is_bold := OpenUICardBlocks._H.prop_bool(props, "bold", false)
		var layout_dir := OpenUICardBlocks._H.prop_str(props, "layout", "horizontal").strip_edges().to_lower()

		vertical = (layout_dir == "vertical")
		add_theme_constant_override("separation", OpenUITheme.SPACE_S if vertical else OpenUITheme.SPACE_SM)

		var dim := 32
		var icon_font_sz := OpenUITheme.FONT_SM
		match icon_size:
			"xs":
				dim = 24
				icon_font_sz = OpenUITheme.FONT_XS
			"s", "sm":
				dim = 28
				icon_font_sz = OpenUITheme.FONT_XS
			"l", "lg":
				dim = 38
				icon_font_sz = OpenUITheme.FONT_MD
			"xl":
				dim = 44
				icon_font_sz = OpenUITheme.FONT_LG
			_:
				dim = 32
				icon_font_sz = OpenUITheme.FONT_SM

		_badge.visible = not glyph.is_empty()
		_badge.custom_minimum_size = Vector2(dim, dim)

		var sb := StyleBoxFlat.new()
		OpenUITheme.apply_crisp_corners(sb, OpenUITheme.RADIUS_M, 14)
		sb.set_border_width_all(1)
		var fg := theme.text_primary()
		match icon_variant:
			"inverted":
				sb.bg_color = theme.inverted_bg()
				sb.border_color = theme.inverted_bg()
				fg = theme.inverted_text()
			"filled":
				sb.bg_color = theme.accent()
				sb.border_color = theme.accent()
				fg = theme.accent_text()
			"soft":
				sb.bg_color = theme.semantic_bg("brand")
				sb.border_color = theme.semantic_border("brand")
				fg = theme.text_brand()
			"info", "success", "warning", "danger":
				sb.bg_color = theme.semantic_bg(icon_variant)
				sb.border_color = theme.semantic_border(icon_variant)
				fg = theme.semantic_text(icon_variant)
			_:
				sb.bg_color = theme.surface_sunk()
				sb.border_color = theme.border()
				fg = theme.text_secondary()
		_badge.add_theme_stylebox_override("panel", sb)

		_icon_lbl.text = glyph
		_icon_lbl.add_theme_color_override("font_color", fg)
		_icon_lbl.add_theme_font_size_override("font_size", icon_font_sz)

		_title_lbl.text = title
		_title_lbl.add_theme_color_override("font_color", theme.text_primary())
		_title_lbl.add_theme_font_size_override("font_size", OpenUITheme.FONT_SM)
		if is_bold:
			_title_lbl.add_theme_font_override("font", OpenUICardBlocks._H.bold_font())
		else:
			_title_lbl.remove_theme_font_override("font")

		_sub_lbl.text = subtitle
		_sub_lbl.visible = not subtitle.is_empty()
		_sub_lbl.add_theme_color_override("font_color", theme.text_secondary())
		_sub_lbl.add_theme_font_size_override("font_size", OpenUITheme.FONT_XS)


# ==============================================================================
# 4. ImageText
# ==============================================================================

class ImageTextComponent extends BoxContainer:
	var _img: CompactImageBox = null
	var _text_col: VBoxContainer = null
	var _title_lbl: Label = null
	var _sub_lbl: Label = null

	func _init() -> void:
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		add_theme_constant_override("separation", OpenUITheme.SPACE_SM)

		_img = CompactImageBox.new()
		_img.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		_img.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		add_child(_img)

		_text_col = VBoxContainer.new()
		_text_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_text_col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		_text_col.add_theme_constant_override("separation", OpenUITheme.SPACE_3XS)
		add_child(_text_col)

		_title_lbl = Label.new()
		_title_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_text_col.add_child(_title_lbl)

		_sub_lbl = Label.new()
		_sub_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_sub_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_sub_lbl.visible = false
		_text_col.add_child(_sub_lbl)

	func apply_openui_props(props: Dictionary, ctx: Variant) -> void:
		var theme := OpenUICardBlocks._H.get_theme(ctx)
		var src := OpenUICardBlocks._H.prop_str(props, "src", "")
		var alt := OpenUICardBlocks._H.prop_str(props, "alt", "")
		var title := OpenUICardBlocks._H.prop_str(props, "title", "")
		var subtitle := OpenUICardBlocks._H.prop_str(props, "subtitle", "")
		var is_bold := OpenUICardBlocks._H.prop_bool(props, "bold", false)
		var layout_dir := OpenUICardBlocks._H.prop_str(props, "layout", "horizontal").strip_edges().to_lower()
		var img_sz := clampi(OpenUICardBlocks._H.prop_int(props, "imageSize", 40), 24, 96)

		vertical = (layout_dir == "vertical")
		add_theme_constant_override("separation", OpenUITheme.SPACE_S if vertical else OpenUITheme.SPACE_SM)
		_img.configure(src, alt if not alt.is_empty() else title, theme, Vector2(img_sz, img_sz), OpenUITheme.RADIUS_M, true)

		_title_lbl.text = title
		_title_lbl.add_theme_color_override("font_color", theme.text_primary())
		_title_lbl.add_theme_font_size_override("font_size", OpenUITheme.FONT_SM)
		if is_bold:
			_title_lbl.add_theme_font_override("font", OpenUICardBlocks._H.bold_font())
		else:
			_title_lbl.remove_theme_font_override("font")

		_sub_lbl.text = subtitle
		_sub_lbl.visible = not subtitle.is_empty()
		_sub_lbl.add_theme_color_override("font_color", theme.text_secondary())
		_sub_lbl.add_theme_font_size_override("font_size", OpenUITheme.FONT_XS)


# ==============================================================================
# 5. ImageTextLarge
# ==============================================================================

class ImageTextLargeComponent extends VBoxContainer:
	var _banner: CompactImageBox = null
	var _title_lbl: Label = null
	var _sub_lbl: Label = null

	func _init() -> void:
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		add_theme_constant_override("separation", OpenUITheme.SPACE_S)

		_banner = CompactImageBox.new()
		_banner.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		add_child(_banner)

		_title_lbl = Label.new()
		_title_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		add_child(_title_lbl)

		_sub_lbl = Label.new()
		_sub_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_sub_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_sub_lbl.visible = false
		add_child(_sub_lbl)

	func apply_openui_props(props: Dictionary, ctx: Variant) -> void:
		var theme := OpenUICardBlocks._H.get_theme(ctx)
		var src := OpenUICardBlocks._H.prop_str(props, "src", "")
		var alt := OpenUICardBlocks._H.prop_str(props, "alt", "")
		var title := OpenUICardBlocks._H.prop_str(props, "title", "")
		var subtitle := OpenUICardBlocks._H.prop_str(props, "subtitle", "")

		_banner.configure(src, alt if not alt.is_empty() else title, theme, Vector2(0, 136), OpenUITheme.RADIUS_L, true)

		_title_lbl.text = title
		_title_lbl.add_theme_color_override("font_color", theme.text_primary())
		_title_lbl.add_theme_font_override("font", OpenUICardBlocks._H.bold_font())
		_title_lbl.add_theme_font_size_override("font_size", OpenUITheme.FONT_MD)

		_sub_lbl.text = subtitle
		_sub_lbl.visible = not subtitle.is_empty()
		_sub_lbl.add_theme_color_override("font_color", theme.text_secondary())
		_sub_lbl.add_theme_font_size_override("font_size", OpenUITheme.FONT_XS)


# ==============================================================================
# 6 & 7. MetricIndicatorInline / MetricIndicatorWithStrikethrough
# ==============================================================================

class MetricIndicatorComponent extends VBoxContainer:
	var _with_strikethrough: bool = false
	var _top_row: HFlowContainer = null
	var _value_lbl: Label = null
	var _prev_rt: RichTextLabel = null
	var _trend_pill: PanelContainer = null
	var _trend_lbl: Label = null
	var _inline_sub_lbl: Label = null
	var _below_sub_lbl: Label = null

	func _init(p_with_strikethrough: bool = false) -> void:
		_with_strikethrough = p_with_strikethrough
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		add_theme_constant_override("separation", OpenUITheme.SPACE_3XS)

		_top_row = HFlowContainer.new()
		_top_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_top_row.add_theme_constant_override("h_separation", OpenUITheme.SPACE_S)
		_top_row.add_theme_constant_override("v_separation", OpenUITheme.SPACE_2XS)
		add_child(_top_row)

		_value_lbl = Label.new()
		_value_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_top_row.add_child(_value_lbl)

		_prev_rt = RichTextLabel.new()
		_prev_rt.bbcode_enabled = true
		_prev_rt.fit_content = true
		_prev_rt.scroll_active = false
		_prev_rt.autowrap_mode = TextServer.AUTOWRAP_OFF
		_prev_rt.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		_prev_rt.visible = false
		_top_row.add_child(_prev_rt)

		_trend_pill = PanelContainer.new()
		_trend_pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		_trend_pill.visible = false
		_top_row.add_child(_trend_pill)

		_trend_lbl = Label.new()
		_trend_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_trend_pill.add_child(_trend_lbl)

		_inline_sub_lbl = Label.new()
		_inline_sub_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_inline_sub_lbl.visible = false
		_top_row.add_child(_inline_sub_lbl)

		_below_sub_lbl = Label.new()
		_below_sub_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_below_sub_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_below_sub_lbl.visible = false
		add_child(_below_sub_lbl)

	func apply_openui_props(props: Dictionary, ctx: Variant) -> void:
		var theme := OpenUICardBlocks._H.get_theme(ctx)
		var val := OpenUICardBlocks._H.prop_str(props, "value", "")
		var subtext := OpenUICardBlocks._H.prop_str(props, "subtext", "")
		var prev_val := OpenUICardBlocks._H.prop_str(props, "previousValue", "") if _with_strikethrough else ""
		var trend_raw: Variant = props.get("trend", null)

		_value_lbl.text = val
		_value_lbl.add_theme_color_override("font_color", theme.text_primary())
		_value_lbl.add_theme_font_override("font", OpenUICardBlocks._H.bold_font())
		_value_lbl.add_theme_font_size_override("font_size", OpenUITheme.FONT_XL)

		if _with_strikethrough and not prev_val.is_empty():
			_prev_rt.visible = true
			_prev_rt.add_theme_color_override("default_color", theme.text_tertiary())
			_prev_rt.add_theme_font_size_override("normal_font_size", OpenUITheme.FONT_SM)
			_prev_rt.text = "[s]%s[/s]" % OpenUICardBlocks._escape_bbcode(prev_val)
		else:
			_prev_rt.visible = false

		var trend_d := OpenUICardBlocks._H.extract_props(trend_raw)
		if not trend_d.is_empty() and trend_d.has("direction"):
			var dir := OpenUICardBlocks._H.prop_str(trend_d, "direction", "up").strip_edges().to_lower()
			var t_val_raw: Variant = trend_d.get("value", 0)
			var t_val_s := OpenUICardBlocks._H.format_scalar(t_val_raw)
			if not t_val_s.ends_with("%"):
				t_val_s += "%"
			var is_down := (dir == "down")
			var variant := "danger" if is_down else "success"
			var arrow := "▼" if is_down else "▲"
			var sb := theme.make_tag(variant, OpenUITheme.RADIUS_PILL)
			OpenUITheme.apply_crisp_corners(sb, 9, OpenUITheme.RADIUS_PILL)
			sb.content_margin_left = OpenUITheme.SPACE_S
			sb.content_margin_right = OpenUITheme.SPACE_S
			sb.content_margin_top = OpenUITheme.SPACE_3XS
			sb.content_margin_bottom = OpenUITheme.SPACE_3XS
			_trend_pill.add_theme_stylebox_override("panel", sb)
			_trend_pill.visible = true
			_trend_lbl.text = "%s %s" % [arrow, t_val_s]
			_trend_lbl.add_theme_color_override("font_color", theme.semantic_text(variant))
			_trend_lbl.add_theme_font_override("font", OpenUICardBlocks._H.bold_font())
			_trend_lbl.add_theme_font_size_override("font_size", OpenUITheme.FONT_2XS + 1)
		else:
			_trend_pill.visible = false

		if _with_strikethrough:
			_inline_sub_lbl.visible = false
			_below_sub_lbl.text = subtext
			_below_sub_lbl.visible = not subtext.is_empty()
			_below_sub_lbl.add_theme_color_override("font_color", theme.text_secondary())
			_below_sub_lbl.add_theme_font_size_override("font_size", OpenUITheme.FONT_XS)
		else:
			_below_sub_lbl.visible = false
			_inline_sub_lbl.text = subtext
			_inline_sub_lbl.visible = not subtext.is_empty()
			_inline_sub_lbl.add_theme_color_override("font_color", theme.text_secondary())
			_inline_sub_lbl.add_theme_font_size_override("font_size", OpenUITheme.FONT_XS)


# ==============================================================================
# Shared Responsive Grid / Carousel Base for Structured Card Blocks
# ==============================================================================

class CardBlockBase extends VBoxContainer:
	var _grid: GridContainer = null
	var _nav_row: HBoxContainer = null
	var _prev_btn: Button = null
	var _dots_row: HBoxContainer = null
	var _counter_lbl: Label = null
	var _next_btn: Button = null

	var _card_panels: Array = [] # Array[PanelContainer]
	var _dot_buttons: Array = [] # Array[Button]
	var _items_meta: Array = []  # Array[{label: String, context: Dictionary}]

	var _layout_mode: String = "grid"
	var _responsive: bool = true
	var _max_cols_wide: int = 3
	var _max_cols_med: int = 2
	var _carousel_index: int = 0
	var _action_plan: Variant = null
	var _last_ctx: Variant = null

	func _init(p_max_wide: int = 3, p_max_med: int = 2) -> void:
		_max_cols_wide = p_max_wide
		_max_cols_med = p_max_med
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		set_meta("openui_flex_grow", true)
		add_theme_constant_override("separation", OpenUITheme.SPACE_SM)

		_grid = GridContainer.new()
		_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_grid.columns = p_max_med
		_grid.add_theme_constant_override("h_separation", OpenUITheme.SPACE_M)
		_grid.add_theme_constant_override("v_separation", OpenUITheme.SPACE_M)
		add_child(_grid)

		_nav_row = HBoxContainer.new()
		_nav_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_nav_row.alignment = BoxContainer.ALIGNMENT_CENTER
		_nav_row.add_theme_constant_override("separation", OpenUITheme.SPACE_M)
		_nav_row.visible = false
		add_child(_nav_row)

		_prev_btn = Button.new()
		_prev_btn.text = "‹"
		_prev_btn.tooltip_text = "Previous"
		_prev_btn.custom_minimum_size = Vector2(30, 30)
		_prev_btn.pressed.connect(func() -> void:
			_shift_carousel(-1)
		)
		_nav_row.add_child(_prev_btn)

		var mid := HBoxContainer.new()
		mid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		mid.alignment = BoxContainer.ALIGNMENT_CENTER
		mid.add_theme_constant_override("separation", OpenUITheme.SPACE_SM)
		_nav_row.add_child(mid)

		_dots_row = HBoxContainer.new()
		_dots_row.alignment = BoxContainer.ALIGNMENT_CENTER
		_dots_row.add_theme_constant_override("separation", OpenUITheme.SPACE_XS)
		mid.add_child(_dots_row)

		_counter_lbl = Label.new()
		_counter_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		mid.add_child(_counter_lbl)

		_next_btn = Button.new()
		_next_btn.text = "›"
		_next_btn.tooltip_text = "Next"
		_next_btn.custom_minimum_size = Vector2(30, 30)
		_next_btn.pressed.connect(func() -> void:
			_shift_carousel(1)
		)
		_nav_row.add_child(_next_btn)

		resized.connect(_sync_layout_visibility)

	func _configure_block_layout(props: Dictionary, ctx: Variant, allow_carousel: bool) -> void:
		_last_ctx = ctx
		var theme := OpenUICardBlocks._H.get_theme(ctx)
		var raw_layout := OpenUICardBlocks._H.prop_str(props, "layout", "grid").strip_edges().to_lower()
		_layout_mode = "carousel" if (allow_carousel and raw_layout == "carousel") else "grid"
		_responsive = OpenUICardBlocks._H.prop_bool(props, "responsive", true)
		_action_plan = props.get("action", null)
		var gap_px := OpenUICardBlocks._resolve_gap(props.get("gap", null), theme, OpenUITheme.SPACE_M)
		_grid.add_theme_constant_override("h_separation", gap_px)
		_grid.add_theme_constant_override("v_separation", gap_px)

	func _is_clickable() -> bool:
		return _action_plan != null and not OpenUICardBlocks._H.is_streaming(_last_ctx)

	func _style_card_surface(pnl: PanelContainer, btn: Button, theme: OpenUITheme, surface_variant: String = "card", clickable: bool = false) -> void:
		var sb := theme.make_panel(surface_variant, OpenUITheme.RADIUS_XL, 1)
		sb.content_margin_left = 1
		sb.content_margin_right = 1
		sb.content_margin_top = 1
		sb.content_margin_bottom = 1
		pnl.add_theme_stylebox_override("panel", sb)

		if btn != null:
			btn.visible = clickable
			btn.disabled = not clickable
			btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if clickable else Control.CURSOR_ARROW
			var btn_n := StyleBoxEmpty.new()
			var btn_h := StyleBoxFlat.new()
			OpenUITheme.apply_crisp_corners(btn_h, OpenUITheme.RADIUS_XL - 1, 24)
			btn_h.set_border_width_all(0)
			btn_h.bg_color = Color(1.0, 1.0, 1.0, 0.05) if theme.is_dark() else Color(0.0, 0.0, 0.0, 0.04)
			var btn_p := btn_h.duplicate() as StyleBoxFlat
			btn_p.bg_color = Color(1.0, 1.0, 1.0, 0.09) if theme.is_dark() else Color(0.0, 0.0, 0.0, 0.07)
			btn.add_theme_stylebox_override("normal", btn_n)
			btn.add_theme_stylebox_override("hover", btn_h)
			btn.add_theme_stylebox_override("pressed", btn_p)
			btn.add_theme_stylebox_override("disabled", btn_n)
			btn.add_theme_stylebox_override("focus", theme.make_button("secondary", "focus", false, OpenUITheme.RADIUS_XL))

	func _per_page_count() -> int:
		var count := _card_panels.size()
		if count <= 1:
			return 1
		if not _responsive:
			return mini(_max_cols_med, count)
		var w := size.x if size.x > 0.0 else 680.0
		if w >= 540.0:
			return mini(_max_cols_med, count)
		return 1

	func _sync_layout_visibility() -> void:
		var count := _card_panels.size()
		if count == 0:
			_nav_row.visible = false
			return

		var theme := OpenUICardBlocks._H.get_theme(_last_ctx)
		if _layout_mode == "carousel":
			var per_page := _per_page_count()
			var max_start := maxi(0, count - per_page)
			_carousel_index = clampi(_carousel_index, 0, max_start)
			_grid.columns = maxi(1, per_page)
			for i in range(count):
				var pnl: PanelContainer = _card_panels[i]
				pnl.visible = (i >= _carousel_index and i < _carousel_index + per_page)
			_sync_carousel_nav(theme, count, per_page, max_start)
		else:
			_nav_row.visible = false
			for i in range(count):
				(_card_panels[i] as PanelContainer).visible = true
			if not _responsive:
				_grid.columns = maxi(1, mini(_max_cols_med, count))
			else:
				var w := size.x if size.x > 0.0 else 680.0
				var cols := _max_cols_wide if w >= 700.0 else (_max_cols_med if w >= 380.0 else 1)
				_grid.columns = maxi(1, mini(cols, count))

	func _sync_carousel_nav(theme: OpenUITheme, count: int, per_page: int, max_start: int) -> void:
		var show_nav := count > per_page
		_nav_row.visible = show_nav
		if not show_nav:
			return

		_prev_btn.disabled = (_carousel_index <= 0)
		_next_btn.disabled = (_carousel_index >= max_start)
		OpenUICardBlocks._H.apply_button_style(_prev_btn, theme, "secondary", false, "extra-small", OpenUITheme.RADIUS_PILL)
		OpenUICardBlocks._H.apply_button_style(_next_btn, theme, "secondary", false, "extra-small", OpenUITheme.RADIUS_PILL)

		var total_positions := max_start + 1
		while _dot_buttons.size() > total_positions:
			var old_d: Button = _dot_buttons.pop_back()
			_dots_row.remove_child(old_d)
			old_d.queue_free()

		for p in range(total_positions):
			var dot: Button
			if p < _dot_buttons.size():
				dot = _dot_buttons[p]
			else:
				dot = Button.new()
				dot.text = ""
				dot.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
				var captured_p := p
				dot.pressed.connect(func() -> void:
					_carousel_index = captured_p
					_sync_layout_visibility()
				)
				_dots_row.add_child(dot)
				_dot_buttons.append(dot)
			var active := (p == _carousel_index)
			dot.custom_minimum_size = Vector2(18, 7) if active else Vector2(7, 7)
			var sb_n := StyleBoxFlat.new()
			OpenUITheme.apply_crisp_corners(sb_n, OpenUITheme.RADIUS_TRACK, OpenUITheme.RADIUS_TRACK)
			sb_n.set_border_width_all(0)
			sb_n.bg_color = theme.accent() if active else theme.border_interactive()
			var sb_h := sb_n.duplicate() as StyleBoxFlat
			sb_h.bg_color = theme.accent_hover() if active else theme.border_emphasis()
			dot.add_theme_stylebox_override("normal", sb_n)
			dot.add_theme_stylebox_override("hover", sb_h)
			dot.add_theme_stylebox_override("pressed", sb_h)
			dot.add_theme_stylebox_override("focus", theme.make_button("secondary", "focus", false, OpenUITheme.RADIUS_TRACK))

		var end_pos := mini(count, _carousel_index + per_page)
		if per_page > 1:
			_counter_lbl.text = "%d–%d / %d" % [_carousel_index + 1, end_pos, count]
		else:
			_counter_lbl.text = "%d / %d" % [_carousel_index + 1, count]
		_counter_lbl.add_theme_color_override("font_color", theme.text_secondary())
		_counter_lbl.add_theme_font_size_override("font_size", OpenUITheme.FONT_XS)

	func _shift_carousel(delta: int) -> void:
		var count := _card_panels.size()
		var max_start := maxi(0, count - _per_page_count())
		var next_idx := clampi(_carousel_index + delta, 0, max_start)
		if next_idx != _carousel_index:
			_carousel_index = next_idx
			_sync_layout_visibility()

	func _trigger_card_action(idx: int) -> void:
		if not _is_clickable() or _last_ctx == null:
			return
		if idx < 0 or idx >= _items_meta.size():
			return
		var meta: Dictionary = _items_meta[idx]
		var label := str(meta.get("label", "Card %d" % (idx + 1)))
		var item_ctx: Dictionary = OpenUICardBlocks._drop_empty_context(meta.get("context", {}) as Dictionary)
		var merged := OpenUICardBlocks._merge_item_context(_action_plan, item_ctx)
		if _last_ctx.has_method("trigger_action"):
			_last_ctx.trigger_action(label, merged, false, item_ctx)


# ==============================================================================
# 8. SnippetCardBlock
# ==============================================================================

class SnippetCardBlockComponent extends CardBlockBase:
	var _slots: Array = [] # [{panel, btn, lhs_host, rhs_host}]

	func _init() -> void:
		super._init(2, 2)

	func apply_openui_props(props: Dictionary, ctx: Variant) -> void:
		_configure_block_layout(props, ctx, false)
		var theme := OpenUICardBlocks._H.get_theme(ctx)
		var clickable := _is_clickable()
		var raw_items := OpenUICardBlocks._H.as_array(props.get("items", []))
		var items: Array = []
		for raw in raw_items:
			var p := OpenUICardBlocks._H.extract_props(raw)
			if not p.is_empty():
				items.append(p)

		while _slots.size() > items.size():
			var idx := _slots.size() - 1
			var old: Dictionary = _slots.pop_back()
			if ctx != null and ctx.has_method("render_slot"):
				ctx.render_slot(old["lhs_host"] as Control, "snip_lhs_%d" % idx, null)
				ctx.render_slot(old["rhs_host"] as Control, "snip_rhs_%d" % idx, null)
			var pnl: PanelContainer = old["panel"]
			_card_panels.erase(pnl)
			_grid.remove_child(pnl)
			pnl.queue_free()

		var form_scope: Variant = OpenUICardBlocks._H.get_form_scope(ctx)
		var form_name := OpenUICardBlocks._H.get_form_name(ctx)
		_items_meta = []

		for i in range(items.size()):
			var p: Dictionary = items[i]
			var entry: Dictionary
			if i < _slots.size():
				entry = _slots[i]
			else:
				entry = _create_snippet_card(i)
				_slots.append(entry)
				_card_panels.append(entry["panel"])

			var pnl: PanelContainer = entry["panel"]
			var btn: Button = entry["btn"]
			var lhs_host: VBoxContainer = entry["lhs_host"]
			var rhs_host: VBoxContainer = entry["rhs_host"]

			_style_card_surface(pnl, btn, theme, "card", clickable)

			var item_id := OpenUICardBlocks._H.prop_str(p, "id", "")
			var lhs: Variant = p.get("lhs", null)
			var rhs: Variant = p.get("rhs", null)
			var rhs_styled: Variant = OpenUICardBlocks._with_prop_overrides(rhs, { "size": "xs" }) if rhs != null else null

			if ctx != null and ctx.has_method("render_slot"):
				ctx.render_slot(lhs_host, "snip_lhs_%d" % i, lhs, form_scope, form_name)
				ctx.render_slot(rhs_host, "snip_rhs_%d" % i, rhs_styled, form_scope, form_name)
				if clickable:
					OpenUICardBlocks._set_mouse_ignore_tree(lhs_host)
					OpenUICardBlocks._set_mouse_ignore_tree(rhs_host)
			rhs_host.visible = (rhs != null)

			var lhs_title := OpenUICardBlocks._node_str_prop(lhs, "title")
			var lhs_sub := OpenUICardBlocks._node_str_prop(lhs, "subtitle")
			var rhs_val := OpenUICardBlocks._node_str_prop(rhs, "value")
			var lbl := lhs_title if not lhs_title.is_empty() else (item_id if not item_id.is_empty() else "Snippet card %d" % (i + 1))
			_items_meta.append({
				"label": lbl,
				"context": {
					"itemIndex": i,
					"itemId": item_id,
					"itemTitle": lhs_title,
					"itemSubtitle": lhs_sub,
					"itemValue": rhs_val,
				},
			})

		_sync_layout_visibility()

	func _create_snippet_card(idx: int) -> Dictionary:
		var pnl := PanelContainer.new()
		pnl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pnl.size_flags_vertical = Control.SIZE_EXPAND_FILL

		var btn := Button.new()
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.size_flags_vertical = Control.SIZE_EXPAND_FILL
		btn.pressed.connect(func() -> void:
			_trigger_card_action(idx)
		)
		pnl.add_child(btn)

		var margin := MarginContainer.new()
		margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		margin.size_flags_vertical = Control.SIZE_EXPAND_FILL
		margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
		margin.add_theme_constant_override("margin_left", OpenUITheme.SPACE_M)
		margin.add_theme_constant_override("margin_right", OpenUITheme.SPACE_M)
		margin.add_theme_constant_override("margin_top", OpenUITheme.SPACE_M)
		margin.add_theme_constant_override("margin_bottom", OpenUITheme.SPACE_M)
		pnl.add_child(margin)

		var hb := HBoxContainer.new()
		hb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hb.add_theme_constant_override("separation", OpenUITheme.SPACE_M)
		margin.add_child(hb)

		var lhs_host := VBoxContainer.new()
		lhs_host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lhs_host.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		lhs_host.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hb.add_child(lhs_host)

		var rhs_host := VBoxContainer.new()
		rhs_host.size_flags_horizontal = Control.SIZE_SHRINK_END
		rhs_host.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		rhs_host.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hb.add_child(rhs_host)

		_grid.add_child(pnl)
		return {
			"panel": pnl,
			"btn": btn,
			"lhs_host": lhs_host,
			"rhs_host": rhs_host,
		}


# ==============================================================================
# 9. OverviewCardBlock
# ==============================================================================

class OverviewCardBlockComponent extends CardBlockBase:
	var _slots: Array = [] # [{panel, btn, top_host, bottom_host}]

	func _init() -> void:
		super._init(3, 2)

	func apply_openui_props(props: Dictionary, ctx: Variant) -> void:
		_configure_block_layout(props, ctx, true)
		var theme := OpenUICardBlocks._H.get_theme(ctx)
		var clickable := _is_clickable()
		var raw_items := OpenUICardBlocks._H.as_array(props.get("items", []))
		var items: Array = []
		for raw in raw_items:
			var p := OpenUICardBlocks._H.extract_props(raw)
			if not p.is_empty():
				items.append(p)

		while _slots.size() > items.size():
			var idx := _slots.size() - 1
			var old: Dictionary = _slots.pop_back()
			if ctx != null and ctx.has_method("render_slot"):
				ctx.render_slot(old["top_host"] as Control, "ov_top_%d" % idx, null)
				ctx.render_slot(old["bottom_host"] as Control, "ov_bot_%d" % idx, null)
			var pnl: PanelContainer = old["panel"]
			_card_panels.erase(pnl)
			_grid.remove_child(pnl)
			pnl.queue_free()

		var form_scope: Variant = OpenUICardBlocks._H.get_form_scope(ctx)
		var form_name := OpenUICardBlocks._H.get_form_name(ctx)
		_items_meta = []

		for i in range(items.size()):
			var p: Dictionary = items[i]
			var entry: Dictionary
			if i < _slots.size():
				entry = _slots[i]
			else:
				entry = _create_overview_card(i)
				_slots.append(entry)
				_card_panels.append(entry["panel"])

			var pnl: PanelContainer = entry["panel"]
			var btn: Button = entry["btn"]
			var top_host: VBoxContainer = entry["top_host"]
			var bottom_host: VBoxContainer = entry["bottom_host"]

			_style_card_surface(pnl, btn, theme, "card", clickable)

			var item_id := OpenUICardBlocks._H.prop_str(p, "id", "")
			var top_node: Variant = p.get("top", null)
			var bottom_node: Variant = p.get("bottom", null)

			if ctx != null and ctx.has_method("render_slot"):
				ctx.render_slot(top_host, "ov_top_%d" % i, top_node, form_scope, form_name)
				ctx.render_slot(bottom_host, "ov_bot_%d" % i, bottom_node, form_scope, form_name)
				if clickable:
					OpenUICardBlocks._set_mouse_ignore_tree(top_host)
					OpenUICardBlocks._set_mouse_ignore_tree(bottom_host)
			bottom_host.visible = (bottom_node != null)

			var title := OpenUICardBlocks._node_str_prop(top_node, "title")
			if title.is_empty():
				title = OpenUICardBlocks._node_str_prop(top_node, "value")
			var sub := OpenUICardBlocks._node_str_prop(top_node, "subtitle")
			if sub.is_empty():
				sub = OpenUICardBlocks._node_str_prop(top_node, "subtext")
			var metric_val := OpenUICardBlocks._node_str_prop(bottom_node, "value")
			var lbl := title if not title.is_empty() else (item_id if not item_id.is_empty() else "Overview card %d" % (i + 1))
			_items_meta.append({
				"label": lbl,
				"context": {
					"itemIndex": i,
					"itemId": item_id,
					"itemTitle": title,
					"itemSubtitle": sub,
					"itemMetricValue": metric_val,
				},
			})

		_sync_layout_visibility()

	func _create_overview_card(idx: int) -> Dictionary:
		var pnl := PanelContainer.new()
		pnl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pnl.size_flags_vertical = Control.SIZE_EXPAND_FILL

		var btn := Button.new()
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.size_flags_vertical = Control.SIZE_EXPAND_FILL
		btn.pressed.connect(func() -> void:
			_trigger_card_action(idx)
		)
		pnl.add_child(btn)

		var margin := MarginContainer.new()
		margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		margin.size_flags_vertical = Control.SIZE_EXPAND_FILL
		margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
		margin.add_theme_constant_override("margin_left", OpenUITheme.SPACE_ML)
		margin.add_theme_constant_override("margin_right", OpenUITheme.SPACE_ML)
		margin.add_theme_constant_override("margin_top", OpenUITheme.SPACE_M)
		margin.add_theme_constant_override("margin_bottom", OpenUITheme.SPACE_M)
		pnl.add_child(margin)

		var vb := VBoxContainer.new()
		vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		vb.add_theme_constant_override("separation", OpenUITheme.SPACE_M)
		margin.add_child(vb)

		var top_host := VBoxContainer.new()
		top_host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		top_host.mouse_filter = Control.MOUSE_FILTER_IGNORE
		vb.add_child(top_host)

		var bottom_host := VBoxContainer.new()
		bottom_host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bottom_host.mouse_filter = Control.MOUSE_FILTER_IGNORE
		vb.add_child(bottom_host)

		_grid.add_child(pnl)
		return {
			"panel": pnl,
			"btn": btn,
			"top_host": top_host,
			"bottom_host": bottom_host,
		}


# ==============================================================================
# 10. ContextCardBlock
# ==============================================================================

class ContextCardBlockComponent extends CardBlockBase:
	var _slots: Array = [] # [{panel, btn, banner, title_lbl, tag_host, body_rt}]

	func _init() -> void:
		super._init(3, 2)

	func apply_openui_props(props: Dictionary, ctx: Variant) -> void:
		_configure_block_layout(props, ctx, true)
		var theme := OpenUICardBlocks._H.get_theme(ctx)
		var clickable := _is_clickable()
		var raw_items := OpenUICardBlocks._H.as_array(props.get("items", []))
		var items: Array = []
		for raw in raw_items:
			var p := OpenUICardBlocks._H.extract_props(raw)
			if not p.is_empty():
				items.append(p)

		while _slots.size() > items.size():
			var idx := _slots.size() - 1
			var old: Dictionary = _slots.pop_back()
			if ctx != null and ctx.has_method("render_slot"):
				ctx.render_slot(old["tag_host"] as Control, "ctx_tag_%d" % idx, null)
			var pnl: PanelContainer = old["panel"]
			_card_panels.erase(pnl)
			_grid.remove_child(pnl)
			pnl.queue_free()

		var form_scope: Variant = OpenUICardBlocks._H.get_form_scope(ctx)
		var form_name := OpenUICardBlocks._H.get_form_name(ctx)
		_items_meta = []

		for i in range(items.size()):
			var p: Dictionary = items[i]
			var entry: Dictionary
			if i < _slots.size():
				entry = _slots[i]
			else:
				entry = _create_context_card(i)
				_slots.append(entry)
				_card_panels.append(entry["panel"])

			var pnl: PanelContainer = entry["panel"]
			var btn: Button = entry["btn"]
			var banner: CompactImageBox = entry["banner"]
			var title_lbl: Label = entry["title_lbl"]
			var tag_host: HBoxContainer = entry["tag_host"]
			var body_rt: RichTextLabel = entry["body_rt"]

			var item_id := OpenUICardBlocks._H.prop_str(p, "id", "")
			var bg_color := OpenUICardBlocks._H.prop_str(p, "bgColor", "").strip_edges().to_lower()
			var bg_src := OpenUICardBlocks._H.prop_str(p, "bgImageSrc", "").strip_edges()
			var bg_alt := OpenUICardBlocks._H.prop_str(p, "bgImageAlt", "").strip_edges()
			var body_str := OpenUICardBlocks._H.prop_str(p, "body", "")
			var raw_title: Variant = p.get("title", "")

			var surface_v := "sunk" if bg_color == "gray" else "card"
			_style_card_surface(pnl, btn, theme, surface_v, clickable)

			if not bg_src.is_empty():
				banner.visible = true
				banner.configure(bg_src, bg_alt, theme, Vector2(0, 108), OpenUITheme.RADIUS_M, false)
			else:
				banner.visible = false

			var title_text := ""
			if raw_title is OpenUITypes.ElementNode:
				title_lbl.visible = false
				tag_host.visible = true
				title_text = OpenUICardBlocks._node_str_prop(raw_title, "text")
				if ctx != null and ctx.has_method("render_slot"):
					ctx.render_slot(tag_host, "ctx_tag_%d" % i, raw_title, form_scope, form_name)
					if clickable:
						OpenUICardBlocks._set_mouse_ignore_tree(tag_host)
			else:
				if tag_host.visible and ctx != null and ctx.has_method("render_slot"):
					ctx.render_slot(tag_host, "ctx_tag_%d" % i, null)
				tag_host.visible = false
				title_text = OpenUICardBlocks._H.format_scalar(raw_title)
				title_lbl.visible = not title_text.is_empty()
				title_lbl.text = title_text
				title_lbl.add_theme_color_override("font_color", theme.text_secondary())
				title_lbl.add_theme_font_override("font", OpenUICardBlocks._H.bold_font())
				title_lbl.add_theme_font_size_override("font_size", OpenUITheme.FONT_XS)

			body_rt.visible = not body_str.is_empty()
			if not body_str.is_empty():
				body_rt.add_theme_color_override("default_color", theme.text_primary())
				body_rt.add_theme_font_size_override("normal_font_size", OpenUITheme.FONT_SM)
				body_rt.add_theme_font_size_override("bold_font_size", OpenUITheme.FONT_SM)
				body_rt.add_theme_font_override("bold_font", OpenUICardBlocks._H.bold_font())
				var bb := OpenUICardBlocks._MD.convert(body_str, theme)
				if body_rt.text != bb:
					body_rt.text = bb

			var lbl := title_text if not title_text.is_empty() else (item_id if not item_id.is_empty() else "Context card %d" % (i + 1))
			_items_meta.append({
				"label": lbl,
				"context": {
					"itemIndex": i,
					"itemId": item_id,
					"itemTitle": title_text,
					"itemBody": body_str,
					"itemBgColor": bg_color,
					"itemBgImageSrc": bg_src,
					"itemBgImageAlt": bg_alt,
				},
			})

		_sync_layout_visibility()

	func _create_context_card(idx: int) -> Dictionary:
		var pnl := PanelContainer.new()
		pnl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pnl.size_flags_vertical = Control.SIZE_EXPAND_FILL

		var btn := Button.new()
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.size_flags_vertical = Control.SIZE_EXPAND_FILL
		btn.pressed.connect(func() -> void:
			_trigger_card_action(idx)
		)
		pnl.add_child(btn)

		var margin := MarginContainer.new()
		margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		margin.size_flags_vertical = Control.SIZE_EXPAND_FILL
		margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
		margin.add_theme_constant_override("margin_left", OpenUITheme.SPACE_ML)
		margin.add_theme_constant_override("margin_right", OpenUITheme.SPACE_ML)
		margin.add_theme_constant_override("margin_top", OpenUITheme.SPACE_M)
		margin.add_theme_constant_override("margin_bottom", OpenUITheme.SPACE_M)
		pnl.add_child(margin)

		var vb := VBoxContainer.new()
		vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		vb.add_theme_constant_override("separation", OpenUITheme.SPACE_S)
		margin.add_child(vb)

		var banner := CompactImageBox.new()
		banner.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		banner.visible = false
		vb.add_child(banner)

		var title_lbl := Label.new()
		title_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		title_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		vb.add_child(title_lbl)

		var tag_host := HBoxContainer.new()
		tag_host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tag_host.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tag_host.visible = false
		vb.add_child(tag_host)

		var body_rt := RichTextLabel.new()
		body_rt.bbcode_enabled = true
		body_rt.fit_content = true
		body_rt.scroll_active = false
		body_rt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		body_rt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		body_rt.mouse_filter = Control.MOUSE_FILTER_IGNORE
		vb.add_child(body_rt)

		_grid.add_child(pnl)
		return {
			"panel": pnl,
			"btn": btn,
			"banner": banner,
			"title_lbl": title_lbl,
			"tag_host": tag_host,
			"body_rt": body_rt,
		}


# ==============================================================================
# 11. CompositeCardBlock
# ==============================================================================

class CompositeCardBlockComponent extends CardBlockBase:
	const _CHART_HEIGHT := 180
	var _slots: Array = [] # [{panel, top_btn, header_host, body_host, footer_divider, footer_row, price_host, btn_host}]

	func _init() -> void:
		super._init(2, 2)

	func _normalize_composite_node(node: Variant, location: String) -> Variant:
		if not (node is OpenUITypes.ElementNode):
			return node
		var tn := (node as OpenUITypes.ElementNode).type_name
		if location == "body" and (tn == "Text" or tn == "BoldText"):
			return OpenUICardBlocks._with_prop_overrides(node, { "size": "xs" })
		if tn == "AreaChart" or tn == "BarChart" or tn == "LineChart":
			return OpenUICardBlocks._with_prop_overrides(node, { "height": _CHART_HEIGHT })
		if tn == "ListBlock":
			return OpenUICardBlocks._with_prop_overrides(node, { "size": "small" })
		if tn == "EntityList":
			return OpenUICardBlocks._with_prop_overrides(node, { "size": "small", "header": null, "footer": null })
		if tn == "TagBlock":
			return OpenUICardBlocks._with_prop_overrides(node, { "size": "sm" })
		if tn == "Button":
			return OpenUICardBlocks._with_prop_overrides(node, { "size": "small" })
		return node

	func apply_openui_props(props: Dictionary, ctx: Variant) -> void:
		_configure_block_layout(props, ctx, true)
		var theme := OpenUICardBlocks._H.get_theme(ctx)
		var clickable := _is_clickable()
		var raw_items := OpenUICardBlocks._H.as_array(props.get("items", []))
		var items: Array = []
		for raw in raw_items:
			var p := OpenUICardBlocks._H.extract_props(raw)
			if not p.is_empty():
				items.append(p)

		while _slots.size() > items.size():
			var idx := _slots.size() - 1
			var old: Dictionary = _slots.pop_back()
			if ctx != null and ctx.has_method("render_slot"):
				ctx.render_slot(old["header_host"] as Control, "comp_hdr_%d" % idx, null)
				ctx.render_slot(old["price_host"] as Control, "comp_price_%d" % idx, null)
				ctx.render_slot(old["btn_host"] as Control, "comp_btn_%d" % idx, null)
			if ctx != null and ctx.has_method("sync_children"):
				ctx.sync_children(old["body_host"] as Control, "comp_body_%d" % idx, [])
			var pnl: PanelContainer = old["panel"]
			_card_panels.erase(pnl)
			_grid.remove_child(pnl)
			pnl.queue_free()

		var form_scope: Variant = OpenUICardBlocks._H.get_form_scope(ctx)
		var form_name := OpenUICardBlocks._H.get_form_name(ctx)
		_items_meta = []

		for i in range(items.size()):
			var p: Dictionary = items[i]
			var entry: Dictionary
			if i < _slots.size():
				entry = _slots[i]
			else:
				entry = _create_composite_card(i)
				_slots.append(entry)
				_card_panels.append(entry["panel"])

			var pnl: PanelContainer = entry["panel"]
			var top_btn: Button = entry["top_btn"]
			var header_host: VBoxContainer = entry["header_host"]
			var body_host: VBoxContainer = entry["body_host"]
			var footer_divider: ColorRect = entry["footer_divider"]
			var footer_row: HBoxContainer = entry["footer_row"]
			var price_host: VBoxContainer = entry["price_host"]
			var btn_host: HBoxContainer = entry["btn_host"]

			_style_card_surface(pnl, top_btn, theme, "card", clickable)

			var item_id := OpenUICardBlocks._H.prop_str(p, "id", "")
			var header_node: Variant = p.get("header", null)
			var raw_body := OpenUICardBlocks._H.as_array(p.get("body", []))
			var norm_body: Array = []
			for bn in raw_body:
				norm_body.append(_normalize_composite_node(bn, "body"))

			var footer_d := OpenUICardBlocks._H.extract_props(p.get("footer", null))
			var price_node: Variant = _normalize_composite_node(footer_d.get("price", null), "footer") if not footer_d.is_empty() else null
			var button_node: Variant = _normalize_composite_node(footer_d.get("button", null), "footer") if not footer_d.is_empty() else null
			var has_footer := (price_node != null or button_node != null)

			header_host.visible = (header_node != null)
			body_host.visible = not norm_body.is_empty()
			footer_divider.visible = has_footer
			footer_divider.color = theme.border()
			footer_row.visible = has_footer
			price_host.visible = (price_node != null)
			btn_host.visible = (button_node != null)

			if ctx != null and ctx.has_method("render_slot"):
				ctx.render_slot(header_host, "comp_hdr_%d" % i, header_node, form_scope, form_name)
				ctx.render_slot(price_host, "comp_price_%d" % i, price_node, form_scope, form_name)
				ctx.render_slot(btn_host, "comp_btn_%d" % i, button_node, form_scope, form_name)
			if ctx != null and ctx.has_method("sync_children"):
				ctx.sync_children(body_host, "comp_body_%d" % i, norm_body, form_scope, form_name)

			if clickable:
				OpenUICardBlocks._set_mouse_ignore_tree(header_host)
				OpenUICardBlocks._set_mouse_ignore_tree(body_host)

			var hdr_title := OpenUICardBlocks._node_str_prop(header_node, "title")
			if hdr_title.is_empty():
				hdr_title = OpenUICardBlocks._node_str_prop(header_node, "value")
			var hdr_sub := OpenUICardBlocks._node_str_prop(header_node, "subtitle")
			if hdr_sub.is_empty():
				hdr_sub = OpenUICardBlocks._node_str_prop(header_node, "subtext")
			var hdr_alt := OpenUICardBlocks._node_str_prop(header_node, "alt")
			var price_val := OpenUICardBlocks._node_str_prop(price_node, "value")
			var btn_lbl := OpenUICardBlocks._node_str_prop(button_node, "label")
			var lbl := hdr_title if not hdr_title.is_empty() else (hdr_alt if not hdr_alt.is_empty() else (item_id if not item_id.is_empty() else "Composite card %d" % (i + 1)))

			_items_meta.append({
				"label": lbl,
				"context": {
					"itemIndex": i,
					"itemId": item_id,
					"itemHeaderTitle": hdr_title,
					"itemHeaderSubtitle": hdr_sub,
					"itemHeaderAlt": hdr_alt,
					"itemBodyCount": norm_body.size(),
					"itemFooterPrice": price_val,
					"itemFooterButtonLabel": btn_lbl,
				},
			})

		_sync_layout_visibility()

	func _create_composite_card(idx: int) -> Dictionary:
		var pnl := PanelContainer.new()
		pnl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pnl.size_flags_vertical = Control.SIZE_EXPAND_FILL

		var outer_vb := VBoxContainer.new()
		outer_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		outer_vb.size_flags_vertical = Control.SIZE_EXPAND_FILL
		outer_vb.add_theme_constant_override("separation", 0)
		pnl.add_child(outer_vb)

		# Clickable upper region (header + body), keeping footer buttons independently interactive
		var top_overlay := PanelContainer.new()
		top_overlay.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		top_overlay.size_flags_vertical = Control.SIZE_EXPAND_FILL
		top_overlay.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
		outer_vb.add_child(top_overlay)

		var top_btn := Button.new()
		top_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		top_btn.size_flags_vertical = Control.SIZE_EXPAND_FILL
		top_btn.pressed.connect(func() -> void:
			_trigger_card_action(idx)
		)
		top_overlay.add_child(top_btn)

		var content_margin := MarginContainer.new()
		content_margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		content_margin.size_flags_vertical = Control.SIZE_EXPAND_FILL
		content_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
		content_margin.add_theme_constant_override("margin_left", OpenUITheme.SPACE_ML)
		content_margin.add_theme_constant_override("margin_right", OpenUITheme.SPACE_ML)
		content_margin.add_theme_constant_override("margin_top", OpenUITheme.SPACE_ML)
		content_margin.add_theme_constant_override("margin_bottom", OpenUITheme.SPACE_M)
		top_overlay.add_child(content_margin)

		var content_vb := VBoxContainer.new()
		content_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		content_vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		content_vb.add_theme_constant_override("separation", OpenUITheme.SPACE_M)
		content_margin.add_child(content_vb)

		var header_host := VBoxContainer.new()
		header_host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		header_host.mouse_filter = Control.MOUSE_FILTER_IGNORE
		content_vb.add_child(header_host)

		var body_host := VBoxContainer.new()
		body_host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		body_host.mouse_filter = Control.MOUSE_FILTER_IGNORE
		body_host.add_theme_constant_override("separation", OpenUITheme.SPACE_S)
		content_vb.add_child(body_host)

		var footer_divider := ColorRect.new()
		footer_divider.custom_minimum_size = Vector2(0, 1)
		footer_divider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		footer_divider.visible = false
		outer_vb.add_child(footer_divider)

		var footer_margin := MarginContainer.new()
		footer_margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		footer_margin.add_theme_constant_override("margin_left", OpenUITheme.SPACE_ML)
		footer_margin.add_theme_constant_override("margin_right", OpenUITheme.SPACE_ML)
		footer_margin.add_theme_constant_override("margin_top", OpenUITheme.SPACE_S)
		footer_margin.add_theme_constant_override("margin_bottom", OpenUITheme.SPACE_M)
		outer_vb.add_child(footer_margin)

		var footer_row := HBoxContainer.new()
		footer_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		footer_row.add_theme_constant_override("separation", OpenUITheme.SPACE_M)
		footer_row.visible = false
		footer_margin.add_child(footer_row)

		var price_host := VBoxContainer.new()
		price_host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		price_host.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		footer_row.add_child(price_host)

		var btn_host := HBoxContainer.new()
		btn_host.size_flags_horizontal = Control.SIZE_SHRINK_END
		btn_host.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		footer_row.add_child(btn_host)

		_grid.add_child(pnl)
		return {
			"panel": pnl,
			"top_btn": top_btn,
			"header_host": header_host,
			"body_host": body_host,
			"footer_divider": footer_divider,
			"footer_row": footer_row,
			"price_host": price_host,
			"btn_host": btn_host,
		}


# ==============================================================================
# 12. VisualCardBlock
# ==============================================================================

class VisualCardBlockComponent extends CardBlockBase:
	var _slots: Array = [] # [{panel, btn, bg_img, scrim, tag_host, body_host}]

	func _init() -> void:
		super._init(3, 2)

	func apply_openui_props(props: Dictionary, ctx: Variant) -> void:
		_configure_block_layout(props, ctx, true)
		var theme := OpenUICardBlocks._H.get_theme(ctx)
		var clickable := _is_clickable()
		var raw_items := OpenUICardBlocks._H.as_array(props.get("items", []))
		var items: Array = []
		for raw in raw_items:
			var p := OpenUICardBlocks._H.extract_props(raw)
			if not p.is_empty():
				items.append(p)

		while _slots.size() > items.size():
			var idx := _slots.size() - 1
			var old: Dictionary = _slots.pop_back()
			if ctx != null and ctx.has_method("render_slot"):
				ctx.render_slot(old["tag_host"] as Control, "vis_tag_%d" % idx, null)
				ctx.render_slot(old["body_host"] as Control, "vis_body_%d" % idx, null)
			var pnl: PanelContainer = old["panel"]
			_card_panels.erase(pnl)
			_grid.remove_child(pnl)
			pnl.queue_free()

		var form_scope: Variant = OpenUICardBlocks._H.get_form_scope(ctx)
		var form_name := OpenUICardBlocks._H.get_form_name(ctx)
		_items_meta = []

		for i in range(items.size()):
			var p: Dictionary = items[i]
			var entry: Dictionary
			if i < _slots.size():
				entry = _slots[i]
			else:
				entry = _create_visual_card(i)
				_slots.append(entry)
				_card_panels.append(entry["panel"])

			var pnl: PanelContainer = entry["panel"]
			var btn: Button = entry["btn"]
			var bg_img: CompactImageBox = entry["bg_img"]
			var scrim: PanelContainer = entry["scrim"]
			var tag_host: HBoxContainer = entry["tag_host"]
			var body_host: VBoxContainer = entry["body_host"]

			_style_card_surface(pnl, btn, theme, "card", clickable)

			var item_id := OpenUICardBlocks._H.prop_str(p, "id", "")
			var bg_src := OpenUICardBlocks._H.prop_str(p, "bgImageSrc", "").strip_edges()
			var bg_alt := OpenUICardBlocks._H.prop_str(p, "bgImageAlt", "").strip_edges()
			var tag_node: Variant = p.get("tag", null)
			var body_node: Variant = p.get("body", null)

			bg_img.configure(bg_src, bg_alt, theme, Vector2(0, 148), OpenUITheme.RADIUS_XL - 1, false, false)

			var scrim_sb := StyleBoxFlat.new()
			OpenUITheme.apply_crisp_corners(scrim_sb, OpenUITheme.RADIUS_XL - 1, 24)
			scrim_sb.corner_radius_top_left = 0
			scrim_sb.corner_radius_top_right = 0
			scrim_sb.set_border_width_all(0)
			scrim_sb.bg_color = theme.surface_elevated() if theme.is_dark() else theme.surface()
			scrim_sb.content_margin_left = OpenUITheme.SPACE_M
			scrim_sb.content_margin_right = OpenUITheme.SPACE_M
			scrim_sb.content_margin_top = OpenUITheme.SPACE_SM
			scrim_sb.content_margin_bottom = OpenUITheme.SPACE_M
			scrim.add_theme_stylebox_override("panel", scrim_sb)

			tag_host.visible = (tag_node != null)
			if ctx != null and ctx.has_method("render_slot"):
				ctx.render_slot(tag_host, "vis_tag_%d" % i, tag_node, form_scope, form_name)
				ctx.render_slot(body_host, "vis_body_%d" % i, body_node, form_scope, form_name)
				if clickable:
					OpenUICardBlocks._set_mouse_ignore_tree(tag_host)
					OpenUICardBlocks._set_mouse_ignore_tree(body_host)

			var body_val := OpenUICardBlocks._node_str_prop(body_node, "value")
			var body_sub := OpenUICardBlocks._node_str_prop(body_node, "subtext")
			var tag_text := OpenUICardBlocks._node_str_prop(tag_node, "text")
			var lbl := body_val if not body_val.is_empty() else (tag_text if not tag_text.is_empty() else (item_id if not item_id.is_empty() else "Visual card %d" % (i + 1)))

			_items_meta.append({
				"label": lbl,
				"context": {
					"itemIndex": i,
					"itemId": item_id,
					"itemTag": tag_text,
					"itemBody": body_val,
					"itemBodySubtext": body_sub,
					"itemBgImageSrc": bg_src,
					"itemBgImageAlt": bg_alt,
				},
			})

		_sync_layout_visibility()

	func _create_visual_card(idx: int) -> Dictionary:
		var pnl := PanelContainer.new()
		pnl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pnl.size_flags_vertical = Control.SIZE_EXPAND_FILL
		pnl.clip_contents = true

		var vb := VBoxContainer.new()
		vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		vb.size_flags_vertical = Control.SIZE_EXPAND_FILL
		vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		vb.add_theme_constant_override("separation", 0)
		pnl.add_child(vb)

		var media_layer := PanelContainer.new()
		media_layer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		media_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
		media_layer.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
		vb.add_child(media_layer)

		var bg_img := CompactImageBox.new()
		bg_img.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		media_layer.add_child(bg_img)

		var tag_margin := MarginContainer.new()
		tag_margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tag_margin.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		tag_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tag_margin.add_theme_constant_override("margin_left", OpenUITheme.SPACE_SM)
		tag_margin.add_theme_constant_override("margin_right", OpenUITheme.SPACE_SM)
		tag_margin.add_theme_constant_override("margin_top", OpenUITheme.SPACE_SM)
		media_layer.add_child(tag_margin)

		var tag_host := HBoxContainer.new()
		tag_host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tag_host.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tag_host.visible = false
		tag_margin.add_child(tag_host)

		var scrim := PanelContainer.new()
		scrim.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		scrim.size_flags_vertical = Control.SIZE_EXPAND_FILL
		scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
		vb.add_child(scrim)

		var body_host := VBoxContainer.new()
		body_host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		body_host.mouse_filter = Control.MOUSE_FILTER_IGNORE
		scrim.add_child(body_host)

		var btn := Button.new()
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.size_flags_vertical = Control.SIZE_EXPAND_FILL
		btn.pressed.connect(func() -> void:
			_trigger_card_action(idx)
		)
		pnl.add_child(btn)

		_grid.add_child(pnl)
		return {
			"panel": pnl,
			"btn": btn,
			"bg_img": bg_img,
			"scrim": scrim,
			"tag_host": tag_host,
			"body_host": body_host,
		}


# ==============================================================================
# Static Factory Entry Points
# ==============================================================================

static func make_text() -> Control:
	return TextInlineComponent.new(false)


static func make_bold_text() -> Control:
	return TextInlineComponent.new(true)


static func make_icon_text() -> Control:
	return IconTextComponent.new()


static func make_image_text() -> Control:
	return ImageTextComponent.new()


static func make_image_text_large() -> Control:
	return ImageTextLargeComponent.new()


static func make_metric_indicator_inline() -> Control:
	return MetricIndicatorComponent.new(false)


static func make_metric_indicator_strikethrough() -> Control:
	return MetricIndicatorComponent.new(true)


static func make_snippet_card_block() -> Control:
	return SnippetCardBlockComponent.new()


static func make_overview_card_block() -> Control:
	return OverviewCardBlockComponent.new()


static func make_context_card_block() -> Control:
	return ContextCardBlockComponent.new()


static func make_composite_card_block() -> Control:
	return CompositeCardBlockComponent.new()


static func make_visual_card_block() -> Control:
	return VisualCardBlockComponent.new()
