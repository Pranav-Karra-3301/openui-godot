class_name OpenUIImageComponent
extends VBoxContainer
## Framed Image / ImageBlock with rounded placeholder, alt caption, immediate res://
## texture loading, and async HTTPRequest loading for http(s):// URLs with graceful fallback.

const _H = preload("res://addons/openui/components/content/openui_ui_helpers.gd")

var _frame: PanelContainer = null
var _stack: Control = null
var _tex_rect: TextureRect = null
var _placeholder_box: VBoxContainer = null
var _placeholder_icon: Label = null
var _placeholder_lbl: Label = null
var _caption_lbl: Label = null
var _http: HTTPRequest = null

var _loaded_src: String = ""
var _pending_src: String = ""


func _init() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", OpenUITheme.SPACE_XS)

	_frame = PanelContainer.new()
	_frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_frame.custom_minimum_size = Vector2(0, 180)
	add_child(_frame)

	_stack = Control.new()
	_stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stack.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_stack.custom_minimum_size = Vector2(0, 164)
	_frame.add_child(_stack)

	_tex_rect = TextureRect.new()
	_tex_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_tex_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_tex_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_tex_rect.visible = false
	_stack.add_child(_tex_rect)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_stack.add_child(center)

	_placeholder_box = VBoxContainer.new()
	_placeholder_box.add_theme_constant_override("separation", OpenUITheme.SPACE_2XS)
	center.add_child(_placeholder_box)

	_placeholder_icon = Label.new()
	_placeholder_icon.text = "▣"
	_placeholder_icon.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_placeholder_box.add_child(_placeholder_icon)

	_placeholder_lbl = Label.new()
	_placeholder_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_placeholder_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_placeholder_lbl.custom_minimum_size = Vector2(200, 0)
	_placeholder_box.add_child(_placeholder_lbl)

	_caption_lbl = Label.new()
	_caption_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_caption_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(_caption_lbl)


func _ready() -> void:
	if not _pending_src.is_empty():
		var url := _pending_src
		_pending_src = ""
		_start_http_fetch(url)


func apply_openui_props(props: Dictionary, ctx: Variant) -> void:
	var theme := _H.get_theme(ctx)
	var src := _H.prop_str(props, "src", "").strip_edges()
	var alt := _H.prop_str(props, "alt", "").strip_edges()

	var sb := theme.make_panel("sunk", OpenUITheme.RADIUS_L, 1)
	sb.content_margin_left = OpenUITheme.SPACE_S
	sb.content_margin_right = OpenUITheme.SPACE_S
	sb.content_margin_top = OpenUITheme.SPACE_S
	sb.content_margin_bottom = OpenUITheme.SPACE_S
	_frame.add_theme_stylebox_override("panel", sb)

	_placeholder_icon.add_theme_color_override("font_color", theme.text_tertiary())
	_placeholder_icon.add_theme_font_size_override("font_size", OpenUITheme.FONT_2XL)

	_placeholder_lbl.text = alt if not alt.is_empty() else (src if not src.is_empty() else "Image")
	_placeholder_lbl.add_theme_color_override("font_color", theme.text_secondary())
	_placeholder_lbl.add_theme_font_size_override("font_size", OpenUITheme.FONT_XS)

	_caption_lbl.text = alt
	_caption_lbl.visible = not alt.is_empty()
	_caption_lbl.add_theme_color_override("font_color", theme.text_tertiary())
	_caption_lbl.add_theme_font_size_override("font_size", OpenUITheme.FONT_XS)

	if src != _loaded_src:
		_loaded_src = src
		_load_source(src)


func _load_source(src: String) -> void:
	_tex_rect.texture = null
	_tex_rect.visible = false
	_placeholder_box.visible = true

	if src.is_empty():
		return

	if src.begins_with("res://") or src.begins_with("user://"):
		if ResourceLoader.exists(src):
			var res := ResourceLoader.load(src)
			if res is Texture2D:
				_set_loaded_texture(res as Texture2D)
				return
		var img := Image.new()
		if img.load(src) == OK:
			_set_loaded_texture(ImageTexture.create_from_image(img))
		return

	if src.begins_with("https://") or src.begins_with("http://"):
		if DisplayServer.get_name() == "headless":
			return
		if is_inside_tree():
			_start_http_fetch(src)
		else:
			_pending_src = src


func _start_http_fetch(url: String) -> void:
	if _http == null:
		_http = HTTPRequest.new()
		_http.timeout = 8.0
		_http.request_completed.connect(_on_http_completed)
		add_child(_http)
	else:
		_http.cancel_request()
	var err := _http.request(url)
	if err != OK:
		_tex_rect.visible = false
		_placeholder_box.visible = true


func _on_http_completed(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or response_code < 200 or response_code >= 300 or body.is_empty():
		return
	var img := Image.new()
	var err := img.load_png_from_buffer(body)
	if err != OK:
		err = img.load_jpg_from_buffer(body)
	if err != OK:
		err = img.load_webp_from_buffer(body)
	if err == OK:
		_set_loaded_texture(ImageTexture.create_from_image(img))


func _set_loaded_texture(tex: Texture2D) -> void:
	_tex_rect.texture = tex
	_tex_rect.visible = true
	_placeholder_box.visible = false
