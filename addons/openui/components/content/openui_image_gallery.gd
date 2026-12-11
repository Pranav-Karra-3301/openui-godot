class_name OpenUIImageGalleryComponent
extends VBoxContainer
## Responsive 2-3 column ImageGallery grid of framed OpenUIImageComponent tiles
## with an inline expandable lightbox preview panel (prev/next + close ×).

const _H = preload("res://addons/openui/components/content/openui_ui_helpers.gd")
const _ImageComp = preload("res://addons/openui/components/content/openui_image.gd")

var _lightbox_panel: PanelContainer = null
var _lb_title_lbl: Label = null
var _lb_counter_lbl: Label = null
var _lb_prev_btn: Button = null
var _lb_next_btn: Button = null
var _lb_close_btn: Button = null
var _lb_image: _ImageComp = null
var _lb_details_lbl: Label = null

var _grid: GridContainer = null
var _empty_lbl: Label = null

var _images: Array = []       # [{src, alt, details}]
var _tiles: Array = []        # [{panel, btn, img_comp, details_lbl}]
var _selected_idx: int = -1
var _last_ctx: Variant = null


func _init() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	set_meta("openui_flex_grow", true)
	add_theme_constant_override("separation", OpenUITheme.SPACE_M)

	_build_lightbox()

	_grid = GridContainer.new()
	_grid.name = "GalleryGrid"
	_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_grid.columns = 3
	_grid.add_theme_constant_override("h_separation", OpenUITheme.SPACE_M)
	_grid.add_theme_constant_override("v_separation", OpenUITheme.SPACE_M)
	add_child(_grid)

	_empty_lbl = Label.new()
	_empty_lbl.text = "No images"
	_empty_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_empty_lbl.custom_minimum_size = Vector2(0, 56)
	_empty_lbl.visible = false
	add_child(_empty_lbl)

	resized.connect(_update_grid_columns)


func _build_lightbox() -> void:
	_lightbox_panel = PanelContainer.new()
	_lightbox_panel.name = "GalleryLightbox"
	_lightbox_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lightbox_panel.visible = false
	add_child(_lightbox_panel)

	var vb := VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_theme_constant_override("separation", OpenUITheme.SPACE_M)
	_lightbox_panel.add_child(vb)

	var hdr := HBoxContainer.new()
	hdr.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr.add_theme_constant_override("separation", OpenUITheme.SPACE_S)
	vb.add_child(hdr)

	_lb_title_lbl = Label.new()
	_lb_title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lb_title_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hdr.add_child(_lb_title_lbl)

	_lb_counter_lbl = Label.new()
	_lb_counter_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hdr.add_child(_lb_counter_lbl)

	_lb_prev_btn = Button.new()
	_lb_prev_btn.text = "‹"
	_lb_prev_btn.tooltip_text = "Previous image"
	_lb_prev_btn.custom_minimum_size = Vector2(28, 28)
	_lb_prev_btn.pressed.connect(func() -> void:
		_select_image(_selected_idx - 1)
	)
	hdr.add_child(_lb_prev_btn)

	_lb_next_btn = Button.new()
	_lb_next_btn.text = "›"
	_lb_next_btn.tooltip_text = "Next image"
	_lb_next_btn.custom_minimum_size = Vector2(28, 28)
	_lb_next_btn.pressed.connect(func() -> void:
		_select_image(_selected_idx + 1)
	)
	hdr.add_child(_lb_next_btn)

	_lb_close_btn = Button.new()
	_lb_close_btn.text = "×"
	_lb_close_btn.tooltip_text = "Close preview"
	_lb_close_btn.custom_minimum_size = Vector2(28, 28)
	_lb_close_btn.pressed.connect(_close_lightbox)
	hdr.add_child(_lb_close_btn)

	_lb_image = _ImageComp.new()
	_lb_image.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lb_image.custom_minimum_size = Vector2(0, 260)
	vb.add_child(_lb_image)

	_lb_details_lbl = Label.new()
	_lb_details_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_lb_details_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lb_details_lbl.visible = false
	vb.add_child(_lb_details_lbl)


func apply_openui_props(props: Dictionary, ctx: Variant) -> void:
	_last_ctx = ctx
	var theme := _H.get_theme(ctx)
	var raw_images := _H.as_array(props.get("images", []))

	_images = []
	for raw in raw_images:
		var p := _H.extract_props(raw)
		if p.is_empty():
			continue
		var src := _H.prop_str(p, "src", "").strip_edges()
		var alt := _H.prop_str(p, "alt", "").strip_edges()
		var details := _H.prop_str(p, "details", "").strip_edges()
		if src.is_empty() and alt.is_empty():
			continue
		_images.append({
			"src": src,
			"alt": alt,
			"details": details,
		})

	var count := _images.size()
	if count == 0:
		_selected_idx = -1
	elif _selected_idx >= count:
		_selected_idx = count - 1

	while _tiles.size() > count:
		var old_t: Dictionary = _tiles.pop_back()
		var pnl: PanelContainer = old_t["panel"]
		_grid.remove_child(pnl)
		pnl.queue_free()

	_empty_lbl.visible = (count == 0)
	_empty_lbl.add_theme_color_override("font_color", theme.text_tertiary())
	_empty_lbl.add_theme_font_size_override("font_size", OpenUITheme.FONT_SM)
	_grid.visible = (count > 0)

	for i in range(count):
		var item: Dictionary = _images[i]
		var tile: Dictionary
		if i < _tiles.size():
			tile = _tiles[i]
		else:
			tile = _create_tile(i)
			_tiles.append(tile)

		var img_comp: _ImageComp = tile["img_comp"]
		img_comp.apply_openui_props({
			"src": str(item["src"]),
			"alt": str(item["alt"]),
		}, ctx)

		var details_lbl: Label = tile["details_lbl"]
		var details := str(item["details"])
		details_lbl.text = details
		details_lbl.visible = not details.is_empty()
		details_lbl.add_theme_color_override("font_color", theme.text_secondary())
		details_lbl.add_theme_font_size_override("font_size", OpenUITheme.FONT_XS)

	_update_grid_columns()
	_refresh_styles()
	_sync_lightbox()


func _create_tile(idx: int) -> Dictionary:
	var pnl := PanelContainer.new()
	pnl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pnl.size_flags_vertical = Control.SIZE_EXPAND_FILL

	var btn := Button.new()
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.size_flags_vertical = Control.SIZE_EXPAND_FILL
	btn.focus_mode = Control.FOCUS_ALL
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	btn.pressed.connect(func() -> void:
		_on_tile_pressed(idx)
	)
	pnl.add_child(btn)

	var margin := MarginContainer.new()
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override("margin_left", OpenUITheme.SPACE_S)
	margin.add_theme_constant_override("margin_right", OpenUITheme.SPACE_S)
	margin.add_theme_constant_override("margin_top", OpenUITheme.SPACE_S)
	margin.add_theme_constant_override("margin_bottom", OpenUITheme.SPACE_S)
	pnl.add_child(margin)

	var vb := VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_theme_constant_override("separation", OpenUITheme.SPACE_XS)
	margin.add_child(vb)

	var img_comp := _ImageComp.new()
	img_comp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_set_mouse_ignore_recursive(img_comp)
	vb.add_child(img_comp)

	var details_lbl := Label.new()
	details_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	details_lbl.max_lines_visible = 2
	details_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	details_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	details_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	details_lbl.visible = false
	vb.add_child(details_lbl)

	_grid.add_child(pnl)
	return {
		"panel": pnl,
		"btn": btn,
		"img_comp": img_comp,
		"details_lbl": details_lbl,
	}


func _set_mouse_ignore_recursive(node: Node) -> void:
	if node is Control:
		(node as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
	for ch in node.get_children():
		_set_mouse_ignore_recursive(ch)


func _refresh_styles() -> void:
	var theme := _H.get_theme(_last_ctx)
	for i in range(_tiles.size()):
		var tile: Dictionary = _tiles[i]
		var pnl: PanelContainer = tile["panel"]
		var btn: Button = tile["btn"]
		var is_sel := (i == _selected_idx)

		var sb := StyleBoxFlat.new()
		OpenUITheme.apply_crisp_corners(sb, OpenUITheme.RADIUS_L, 20)
		sb.content_margin_left = 1
		sb.content_margin_right = 1
		sb.content_margin_top = 1
		sb.content_margin_bottom = 1
		if is_sel:
			sb.set_border_width_all(2)
			sb.border_color = theme.accent()
			sb.bg_color = theme.surface().lerp(theme.accent(), 0.08 if theme.is_dark() else 0.05)
		else:
			sb.set_border_width_all(1)
			sb.border_color = theme.border()
			sb.bg_color = theme.surface()
		pnl.add_theme_stylebox_override("panel", sb)

		var btn_n := StyleBoxEmpty.new()
		var btn_h := StyleBoxFlat.new()
		OpenUITheme.apply_crisp_corners(btn_h, OpenUITheme.RADIUS_L - 1, 20)
		btn_h.set_border_width_all(0)
		btn_h.bg_color = Color(1.0, 1.0, 1.0, 0.05) if theme.is_dark() else Color(0.0, 0.0, 0.0, 0.04)
		var btn_p := btn_h.duplicate() as StyleBoxFlat
		btn_p.bg_color = Color(1.0, 1.0, 1.0, 0.10) if theme.is_dark() else Color(0.0, 0.0, 0.0, 0.08)
		btn.add_theme_stylebox_override("normal", btn_n)
		btn.add_theme_stylebox_override("hover", btn_h)
		btn.add_theme_stylebox_override("pressed", btn_p)
		btn.add_theme_stylebox_override("focus", theme.make_button("secondary", "focus", false, OpenUITheme.RADIUS_L))


func _sync_lightbox() -> void:
	if _selected_idx < 0 or _selected_idx >= _images.size():
		_lightbox_panel.visible = false
		return

	var theme := _H.get_theme(_last_ctx)
	var item: Dictionary = _images[_selected_idx]
	_lightbox_panel.visible = true
	_lightbox_panel.add_theme_stylebox_override("panel", theme.make_panel("elevated", OpenUITheme.RADIUS_XL, 1))

	var title := str(item["alt"])
	if title.is_empty():
		title = "Image %d" % (_selected_idx + 1)
	_lb_title_lbl.text = title
	_lb_title_lbl.add_theme_color_override("font_color", theme.text_primary())
	_lb_title_lbl.add_theme_font_override("font", _H.bold_font())
	_lb_title_lbl.add_theme_font_size_override("font_size", OpenUITheme.FONT_SM)

	var count := _images.size()
	_lb_counter_lbl.text = "%d / %d" % [_selected_idx + 1, count]
	_lb_counter_lbl.visible = count > 1
	_lb_counter_lbl.add_theme_color_override("font_color", theme.text_secondary())
	_lb_counter_lbl.add_theme_font_size_override("font_size", OpenUITheme.FONT_XS)

	_lb_prev_btn.visible = count > 1
	_lb_next_btn.visible = count > 1
	_lb_prev_btn.disabled = (_selected_idx <= 0)
	_lb_next_btn.disabled = (_selected_idx >= count - 1)
	_H.apply_button_style(_lb_prev_btn, theme, "secondary", false, "extra-small", OpenUITheme.RADIUS_PILL)
	_H.apply_button_style(_lb_next_btn, theme, "secondary", false, "extra-small", OpenUITheme.RADIUS_PILL)
	_H.apply_button_style(_lb_close_btn, theme, "secondary", false, "extra-small", OpenUITheme.RADIUS_PILL)

	_lb_image.apply_openui_props({
		"src": str(item["src"]),
		"alt": "",
	}, _last_ctx)

	var details := str(item["details"])
	_lb_details_lbl.text = details
	_lb_details_lbl.visible = not details.is_empty()
	_lb_details_lbl.add_theme_color_override("font_color", theme.text_secondary())
	_lb_details_lbl.add_theme_font_size_override("font_size", OpenUITheme.FONT_SM)


func _update_grid_columns() -> void:
	if _grid == null:
		return
	var count := _tiles.size()
	if count <= 1:
		_grid.columns = 1
		return
	var w := size.x
	if w <= 0.0:
		w = 680.0
	var max_cols := 3 if w >= 660.0 else (2 if w >= 360.0 else 1)
	_grid.columns = maxi(1, mini(max_cols, count))


func _on_tile_pressed(idx: int) -> void:
	if idx == _selected_idx:
		_close_lightbox()
	else:
		_select_image(idx)


func _select_image(idx: int) -> void:
	if _images.is_empty():
		_selected_idx = -1
	else:
		_selected_idx = clampi(idx, 0, _images.size() - 1)
	_refresh_styles()
	_sync_lightbox()


func _close_lightbox() -> void:
	_selected_idx = -1
	_refresh_styles()
	_sync_lightbox()
