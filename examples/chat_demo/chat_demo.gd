extends Control
## OpenUI × Godot 4 Interactive Showcase Application.
## Demonstrates live streaming OpenUI Lang rendering, native _draw() charts, reactive forms
## & validation, live GDScript host tools (Query + Mutation), custom Godot .tscn scene
## components, incremental edit patching, and live Dark/Light theme switching.

const _H = preload("res://addons/openui/components/content/openui_ui_helpers.gd")
const _Scenarios = preload("res://examples/chat_demo/demo_scenarios.gd")

const DEFAULT_BACKEND_URL := "http://127.0.0.1:8787/api/chat"

# Runtime nodes
var _sse_client: OpenUISSEClient = null
var _openui_view: OpenUIView = null
var _shell_theme: OpenUITheme = null

# Shell chrome references (re-styled live on Dark/Light toggle)
var _bg_rect: ColorRect = null
var _sidebar_panel: PanelContainer = null
var _brand_badge: PanelContainer = null
var _brand_glyph: Label = null
var _brand_title: Label = null
var _brand_subtitle: Label = null
var _sidebar_dividers: Array[ColorRect] = []
var _section_labels: Array[Label] = []
var _scenario_buttons: Dictionary = {} # scenario_id -> Button
var _patch_btn: Button = null
var _transport_bar: PanelContainer = null
var _offline_btn: Button = null
var _live_btn: Button = null
var _url_label: Label = null
var _url_input: LineEdit = null
var _speed_label: Label = null
var _speed_option: OptionButton = null
var _theme_toggle_btn: Button = null
var _inspector_toggle_btn: Button = null
var _footer_caption: Label = null

# Center stage chrome
var _topbar_panel: PanelContainer = null
var _stage_title_lbl: Label = null
var _transport_pill: PanelContainer = null
var _transport_pill_lbl: Label = null
var _status_pill: PanelContainer = null
var _status_pill_lbl: Label = null
var _clear_cancel_btn: Button = null
var _content_scroll: ScrollContainer = null
var _action_strip_panel: PanelContainer = null
var _action_badge: PanelContainer = null
var _action_badge_lbl: Label = null
var _action_text_lbl: Label = null
var _composer_panel: PanelContainer = null
var _prompt_input: LineEdit = null
var _send_btn: Button = null

# Right-hand Inspector Drawer
var _inspector_panel: PanelContainer = null
var _inspector_title_lbl: Label = null
var _inspector_close_btn: Button = null
var _inspector_dividers: Array[ColorRect] = []
var _inspector_section_lbls: Array[Label] = []
var _source_meta_lbl: Label = null
var _source_text_edit: TextEdit = null
var _state_text_edit: TextEdit = null
var _tools_count_lbl: Label = null
var _tools_flow: HFlowContainer = null
var _errors_badge: PanelContainer = null
var _errors_badge_lbl: Label = null
var _errors_text_edit: TextEdit = null

# Application state
var _theme_mode: String = "dark"
var _transport_mode: String = "offline" # "offline" | "live"
var _stream_speed: String = "fast" # "fast" | "cinematic" | "instant"
var _active_scenario_id: String = "analytics"
var _active_title: String = "Analytics Dashboard"
var _patch_applied: bool = false
var _chunk_count: int = 0
var _is_streaming_ui: bool = false
var _is_edit_patch_stream: bool = false
var _pending_edit_patch: String = ""
var _last_render_from_live: bool = false
var _stream_error_msg: String = ""
var _last_action_kind: String = "INFO"
var _last_action_variant: String = "neutral"
var _last_action_summary: String = "Ready — interact with any button, tab, filter, form, or tool to inspect live Godot events."
var _inspector_visible: bool = false
var _inspector_dirty: bool = false

# Live host tool backing stores
var _tickets: Array[Dictionary] = []
var _next_ticket_num: int = 106
var _weather_index: int = 0
var _weather_snapshots: Array[Dictionary] = [
	{
		"city": "San Francisco",
		"temperature": "19°C",
		"condition": "Partly Cloudy",
		"humidity": "62%",
		"wind": "14 km/h NW",
		"uv": "5 Moderate",
		"feelsLike": "Feels like 18°C · Mild coastal breeze through Golden Gate",
	},
	{
		"city": "San Francisco",
		"temperature": "22°C",
		"condition": "Sunny & Clear",
		"humidity": "48%",
		"wind": "11 km/h W",
		"uv": "7 High",
		"feelsLike": "Feels like 22°C · Crisp visibility across the Bay",
	},
	{
		"city": "San Francisco",
		"temperature": "15°C",
		"condition": "Coastal Fog",
		"humidity": "81%",
		"wind": "21 km/h WNW",
		"uv": "2 Low",
		"feelsLike": "Feels like 13°C · Karl the Fog rolling inland",
	},
]


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_shell_theme = OpenUITheme.new(_theme_mode)
	_seed_host_data()
	_build_ui()
	_setup_openui_runtime()
	_apply_shell_theme()
	_refresh_inspector()
	# Stream Scenario 1 on launch for an engaging first impression
	_launch_scenario("analytics", false)


func _process(_delta: float) -> void:
	if _inspector_dirty and _inspector_visible:
		_inspector_dirty = false
		_refresh_inspector()


# ─── Public Automation / API Hooks ───────────────────────────────────────────

func get_openui_view() -> OpenUIView:
	return _openui_view


func get_content_scroll() -> ScrollContainer:
	return _content_scroll


func load_scenario_instant(scenario_id: String) -> void:
	_launch_scenario(scenario_id, true)


func set_theme_mode(mode: String) -> void:
	var normalized := "light" if mode.strip_edges().to_lower() == "light" else "dark"
	if normalized == _theme_mode:
		return
	_theme_mode = normalized
	_shell_theme.set_mode(_theme_mode)
	if _openui_view != null:
		_openui_view.theme_mode = _theme_mode
	_apply_shell_theme()
	_update_status_badge()
	_update_action_strip()
	_refresh_inspector()


func set_inspector_visible(show_drawer: bool) -> void:
	_inspector_visible = show_drawer
	if _inspector_panel != null:
		_inspector_panel.visible = _inspector_visible
	_style_sidebar_controls()
	if _inspector_visible:
		_refresh_inspector()


func apply_current_edit_patch() -> void:
	_on_apply_edit_patch()


func trigger_primary_form_submit() -> bool:
	if _openui_view == null:
		return false
	var btn := _find_primary_button(_openui_view)
	if btn != null:
		btn.pressed.emit()
		return true
	return false


func _find_primary_button(node: Node) -> Button:
	if node is OpenUIButtonComponent:
		var ob := node as OpenUIButtonComponent
		if ob.text.to_lower().contains("submit") or ob.text.to_lower().contains("create"):
			return ob
	for ch in node.get_children():
		var found := _find_primary_button(ch)
		if found != null:
			return found
	return null


# ─── Host Data & Tool Setup ──────────────────────────────────────────────────

func _seed_host_data() -> void:
	_next_ticket_num = 106
	_tickets = [
		{
			"id": "T-101",
			"title": "Warm shader pipeline cache",
			"owner": "M. Chen",
			"priority": "high",
			"status": "open",
		},
		{
			"id": "T-102",
			"title": "HiDPI alignment for AreaChart",
			"owner": "S. Patel",
			"priority": "medium",
			"status": "in_progress",
		},
		{
			"id": "T-103",
			"title": "SSE UTF-8 chunk split test",
			"owner": "J. Alvarez",
			"priority": "high",
			"status": "resolved",
		},
		{
			"id": "T-104",
			"title": "Export LibrarySpec menu item",
			"owner": "A. Lindqvist",
			"priority": "medium",
			"status": "in_progress",
		},
		{
			"id": "T-105",
			"title": "Optimize table row pooling",
			"owner": "K. Okafor",
			"priority": "low",
			"status": "open",
		},
	]


func _setup_openui_runtime() -> void:
	_sse_client = OpenUISSEClient.new()
	_sse_client.name = "OpenUISSEClient"
	_sse_client.chunk_received.connect(_on_sse_chunk_received)
	_sse_client.stream_completed.connect(_on_sse_stream_completed)
	_sse_client.stream_error.connect(_on_sse_stream_error)
	_sse_client.state_changed.connect(_on_sse_state_changed)
	add_child(_sse_client)

	var lib: OpenUILibrary = _Scenarios.build_demo_library()
	_openui_view.theme_mode = _theme_mode
	_openui_view.set_library(lib)
	var qm: OpenUIQueryManager = _openui_view.get_query_manager()
	if qm != null:
		qm.record_tool_calls = true

	_openui_view.register_tool("get_tickets", _tool_get_tickets)
	_openui_view.register_tool("create_ticket", _tool_create_ticket)
	_openui_view.register_tool("refresh_weather", _tool_refresh_weather)

	_openui_view.action_triggered.connect(_on_openui_action_triggered)
	_openui_view.errors_changed.connect(_on_openui_errors_changed)
	_openui_view.state_changed.connect(_on_openui_state_changed)
	_openui_view.stream_finished.connect(_on_openui_stream_finished)
	_openui_view.tree_updated.connect(_on_openui_tree_updated)


func _tool_get_tickets(args: Dictionary) -> Dictionary:
	var status_filter := str(args.get("status", "all")).strip_edges().to_lower()
	var rows: Array = []
	var open_cnt := 0
	var wip_cnt := 0
	var res_cnt := 0
	for t in _tickets:
		var st := str(t.get("status", "open"))
		match st:
			"open":
				open_cnt += 1
			"in_progress":
				wip_cnt += 1
			"resolved":
				res_cnt += 1
		if status_filter.is_empty() or status_filter == "all" or st == status_filter:
			rows.append(t.duplicate())
	_set_action_strip("TOOL", "info", 'get_tickets({"status":"%s"}) → returned %d of %d tickets' % [status_filter, rows.size(), _tickets.size()])
	_inspector_dirty = true
	return {
		"rows": rows,
		"total": _tickets.size(),
		"openCount": open_cnt,
		"inProgressCount": wip_cnt,
		"resolvedCount": res_cnt,
	}


func _tool_create_ticket(args: Dictionary) -> Dictionary:
	var title := str(args.get("title", "")).strip_edges()
	var priority := str(args.get("priority", "high")).strip_edges().to_lower()
	if not (priority in ["high", "medium", "low"]):
		priority = "medium"
	if title.is_empty():
		_set_action_strip("TOOL", "danger", 'create_ticket() rejected — title cannot be empty')
		return OpenUIQueryManager.make_tool_error("Please enter a ticket title before submitting.")
	var new_id := "T-%d" % _next_ticket_num
	_next_ticket_num += 1
	var entry: Dictionary = {
		"id": new_id,
		"title": title,
		"owner": "You (Host)",
		"priority": priority,
		"status": "open",
	}
	_tickets.push_front(entry)
	var msg := 'Created %s "%s" (%s priority)' % [new_id, title, priority]
	_set_action_strip("TOOL", "success", "create_ticket() → %s" % msg)
	_inspector_dirty = true
	return {
		"created": entry,
		"total": _tickets.size(),
		"message": msg,
	}


func _tool_refresh_weather(args: Dictionary) -> Dictionary:
	var snap: Dictionary = (_weather_snapshots[_weather_index % _weather_snapshots.size()] as Dictionary).duplicate()
	_weather_index += 1
	var requested_city := str(args.get("city", "")).strip_edges()
	if not requested_city.is_empty():
		snap["city"] = requested_city
	_set_action_strip("TOOL", "success", 'refresh_weather("%s") → %s, %s' % [snap["city"], snap["temperature"], snap["condition"]])
	_inspector_dirty = true
	return snap


# ─── UI Construction ─────────────────────────────────────────────────────────

func _build_ui() -> void:
	_bg_rect = ColorRect.new()
	_bg_rect.name = "ShellBackground"
	_bg_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_bg_rect)

	var main_hbox := HBoxContainer.new()
	main_hbox.name = "MainLayout"
	main_hbox.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	main_hbox.add_theme_constant_override("separation", 0)
	add_child(main_hbox)

	_build_sidebar(main_hbox)
	_build_center_stage(main_hbox)
	_build_inspector_drawer(main_hbox)


func _build_sidebar(parent: Control) -> void:
	_sidebar_panel = PanelContainer.new()
	_sidebar_panel.name = "Sidebar"
	_sidebar_panel.custom_minimum_size = Vector2(260, 0)
	_sidebar_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parent.add_child(_sidebar_panel)

	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_sidebar_panel.add_child(scroll)

	var pad := MarginContainer.new()
	pad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pad.size_flags_vertical = Control.SIZE_EXPAND_FILL
	pad.add_theme_constant_override("margin_left", 14)
	pad.add_theme_constant_override("margin_right", 14)
	pad.add_theme_constant_override("margin_top", 14)
	pad.add_theme_constant_override("margin_bottom", 12)
	scroll.add_child(pad)

	var vb := VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_theme_constant_override("separation", 10)
	pad.add_child(vb)

	# Brand Header
	var brand_row := HBoxContainer.new()
	brand_row.add_theme_constant_override("separation", 10)
	vb.add_child(brand_row)

	_brand_badge = PanelContainer.new()
	_brand_badge.custom_minimum_size = Vector2(34, 34)
	_brand_badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	brand_row.add_child(_brand_badge)

	_brand_glyph = Label.new()
	_brand_glyph.text = "◈"
	_brand_glyph.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_brand_glyph.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_brand_glyph.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_brand_glyph.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_brand_badge.add_child(_brand_glyph)

	var brand_text := VBoxContainer.new()
	brand_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	brand_text.add_theme_constant_override("separation", 1)
	brand_row.add_child(brand_text)

	_brand_title = Label.new()
	_brand_title.text = "OpenUI × Godot 4"
	brand_text.add_child(_brand_title)

	_brand_subtitle = Label.new()
	_brand_subtitle.text = "Native Streaming Renderer"
	brand_text.add_child(_brand_subtitle)

	vb.add_child(_make_divider(_sidebar_dividers))

	# Scenarios section
	vb.add_child(_make_section_label("SHOWCASE SCENARIOS"))

	var scen_box := VBoxContainer.new()
	scen_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scen_box.add_theme_constant_override("separation", 5)
	vb.add_child(scen_box)

	for s in _Scenarios.get_scenarios():
		var sid := str(s["id"])
		var btn := Button.new()
		btn.text = "%s  %s" % [str(s["icon"]), str(s["title"])]
		btn.tooltip_text = str(s["subtitle"])
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.custom_minimum_size = Vector2(0, 34)
		btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		var captured_id := sid
		btn.pressed.connect(func() -> void:
			_launch_scenario(captured_id, false)
		)
		scen_box.add_child(btn)
		_scenario_buttons[sid] = btn

	_patch_btn = Button.new()
	_patch_btn.text = "✦  Apply Edit Patch"
	_patch_btn.tooltip_text = "Merge a 3-line OpenUI edit patch in place without destroying user inputs"
	_patch_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_patch_btn.custom_minimum_size = Vector2(0, 34)
	_patch_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_patch_btn.pressed.connect(_on_apply_edit_patch)
	vb.add_child(_patch_btn)

	vb.add_child(_make_divider(_sidebar_dividers))

	# Transport Controls
	vb.add_child(_make_section_label("TRANSPORT"))

	_transport_bar = PanelContainer.new()
	_transport_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_child(_transport_bar)

	var transport_hbox := HBoxContainer.new()
	transport_hbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	transport_hbox.add_theme_constant_override("separation", 4)
	_transport_bar.add_child(transport_hbox)

	_offline_btn = Button.new()
	_offline_btn.text = "Offline Mock"
	_offline_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_offline_btn.custom_minimum_size = Vector2(0, 28)
	_offline_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_offline_btn.pressed.connect(func() -> void:
		_set_transport_mode("offline")
	)
	transport_hbox.add_child(_offline_btn)

	_live_btn = Button.new()
	_live_btn.text = "Live SSE"
	_live_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_live_btn.custom_minimum_size = Vector2(0, 28)
	_live_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_live_btn.pressed.connect(func() -> void:
		_set_transport_mode("live")
	)
	transport_hbox.add_child(_live_btn)

	var url_box := VBoxContainer.new()
	url_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	url_box.add_theme_constant_override("separation", 4)
	vb.add_child(url_box)

	_url_label = Label.new()
	_url_label.text = "Backend Endpoint (/api/chat)"
	url_box.add_child(_url_label)

	_url_input = LineEdit.new()
	_url_input.text = DEFAULT_BACKEND_URL
	_url_input.placeholder_text = DEFAULT_BACKEND_URL
	_url_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_url_input.custom_minimum_size = Vector2(0, 32)
	url_box.add_child(_url_input)

	var speed_row := HBoxContainer.new()
	speed_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	speed_row.add_theme_constant_override("separation", 8)
	vb.add_child(speed_row)

	_speed_label = Label.new()
	_speed_label.text = "Stream Speed"
	_speed_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	speed_row.add_child(_speed_label)

	_speed_option = OptionButton.new()
	_speed_option.custom_minimum_size = Vector2(118, 30)
	_speed_option.add_item("Fast", 0)
	_speed_option.add_item("Cinematic", 1)
	_speed_option.add_item("Instant", 2)
	_speed_option.selected = 0
	_speed_option.item_selected.connect(_on_speed_selected)
	speed_row.add_child(_speed_option)

	vb.add_child(_make_divider(_sidebar_dividers))

	# Appearance & Inspector
	vb.add_child(_make_section_label("APPEARANCE & DEBUG"))

	_theme_toggle_btn = Button.new()
	_theme_toggle_btn.text = "☀  Switch to Light Mode"
	_theme_toggle_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_theme_toggle_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_theme_toggle_btn.custom_minimum_size = Vector2(0, 34)
	_theme_toggle_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_theme_toggle_btn.pressed.connect(_on_toggle_theme)
	vb.add_child(_theme_toggle_btn)

	_inspector_toggle_btn = Button.new()
	_inspector_toggle_btn.text = "</>  Show Inspector"
	_inspector_toggle_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_inspector_toggle_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_inspector_toggle_btn.custom_minimum_size = Vector2(0, 34)
	_inspector_toggle_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_inspector_toggle_btn.pressed.connect(_on_toggle_inspector)
	vb.add_child(_inspector_toggle_btn)

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_child(spacer)

	_footer_caption = Label.new()
	_footer_caption.text = "Pure GDScript · 59 Controls · 6 Charts"
	_footer_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(_footer_caption)


func _build_center_stage(parent: Control) -> void:
	var stage_vb := VBoxContainer.new()
	stage_vb.name = "CenterStage"
	stage_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stage_vb.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stage_vb.add_theme_constant_override("separation", 0)
	parent.add_child(stage_vb)

	# 1. Top Status Bar
	_topbar_panel = PanelContainer.new()
	_topbar_panel.name = "TopStatusBar"
	_topbar_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stage_vb.add_child(_topbar_panel)

	var top_hbox := HBoxContainer.new()
	top_hbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_hbox.add_theme_constant_override("separation", 10)
	_topbar_panel.add_child(top_hbox)

	_stage_title_lbl = Label.new()
	_stage_title_lbl.text = "Analytics Dashboard"
	_stage_title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stage_title_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	top_hbox.add_child(_stage_title_lbl)

	_transport_pill = PanelContainer.new()
	_transport_pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top_hbox.add_child(_transport_pill)

	_transport_pill_lbl = Label.new()
	_transport_pill_lbl.text = "Offline Mock SSE"
	_transport_pill.add_child(_transport_pill_lbl)

	_status_pill = PanelContainer.new()
	_status_pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top_hbox.add_child(_status_pill)

	_status_pill_lbl = Label.new()
	_status_pill_lbl.text = "✓ Rendered · 0 errors"
	_status_pill.add_child(_status_pill_lbl)

	_clear_cancel_btn = Button.new()
	_clear_cancel_btn.text = "Clear"
	_clear_cancel_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_clear_cancel_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_clear_cancel_btn.pressed.connect(_on_clear_or_cancel)
	top_hbox.add_child(_clear_cancel_btn)

	# 2. Main OpenUIView ScrollContainer
	_content_scroll = ScrollContainer.new()
	_content_scroll.name = "OpenUIScroll"
	_content_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_content_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	stage_vb.add_child(_content_scroll)

	var content_margin := MarginContainer.new()
	content_margin.name = "OpenUIMargin"
	content_margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content_margin.add_theme_constant_override("margin_left", 22)
	content_margin.add_theme_constant_override("margin_right", 22)
	content_margin.add_theme_constant_override("margin_top", 18)
	content_margin.add_theme_constant_override("margin_bottom", 22)
	_content_scroll.add_child(content_margin)

	_openui_view = OpenUIView.new()
	_openui_view.name = "OpenUIView"
	_openui_view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_openui_view.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	content_margin.add_child(_openui_view)

	# 3. Bottom Host Action Toast / Log Strip
	_action_strip_panel = PanelContainer.new()
	_action_strip_panel.name = "HostActionStrip"
	_action_strip_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stage_vb.add_child(_action_strip_panel)

	var strip_hbox := HBoxContainer.new()
	strip_hbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	strip_hbox.add_theme_constant_override("separation", 10)
	_action_strip_panel.add_child(strip_hbox)

	_action_badge = PanelContainer.new()
	_action_badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	strip_hbox.add_child(_action_badge)

	_action_badge_lbl = Label.new()
	_action_badge_lbl.text = "INFO"
	_action_badge.add_child(_action_badge_lbl)

	_action_text_lbl = Label.new()
	_action_text_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_action_text_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_action_text_lbl.text = _last_action_summary
	strip_hbox.add_child(_action_text_lbl)

	# 4. Bottom Composer Bar
	_composer_panel = PanelContainer.new()
	_composer_panel.name = "ComposerBar"
	_composer_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stage_vb.add_child(_composer_panel)

	var comp_hbox := HBoxContainer.new()
	comp_hbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	comp_hbox.add_theme_constant_override("separation", 10)
	_composer_panel.add_child(comp_hbox)

	_prompt_input = LineEdit.new()
	_prompt_input.name = "PromptInput"
	_prompt_input.placeholder_text = "Ask OpenUI to generate UI (e.g. 'analytics dashboard', 'booking form', 'live tickets', 'weather', 'edit')..."
	_prompt_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_prompt_input.custom_minimum_size = Vector2(0, 38)
	_prompt_input.text_submitted.connect(_on_prompt_submitted)
	comp_hbox.add_child(_prompt_input)

	_send_btn = Button.new()
	_send_btn.name = "SendButton"
	_send_btn.text = "Send ➤"
	_send_btn.custom_minimum_size = Vector2(94, 38)
	_send_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_send_btn.pressed.connect(func() -> void:
		_on_prompt_submitted(_prompt_input.text)
	)
	comp_hbox.add_child(_send_btn)


func _build_inspector_drawer(parent: Control) -> void:
	_inspector_panel = PanelContainer.new()
	_inspector_panel.name = "InspectorDrawer"
	_inspector_panel.custom_minimum_size = Vector2(320, 0)
	_inspector_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_inspector_panel.visible = _inspector_visible
	parent.add_child(_inspector_panel)

	var pad := MarginContainer.new()
	pad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pad.size_flags_vertical = Control.SIZE_EXPAND_FILL
	pad.add_theme_constant_override("margin_left", 14)
	pad.add_theme_constant_override("margin_right", 14)
	pad.add_theme_constant_override("margin_top", 12)
	pad.add_theme_constant_override("margin_bottom", 12)
	_inspector_panel.add_child(pad)

	var vb := VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_theme_constant_override("separation", 8)
	pad.add_child(vb)

	# Drawer Header
	var hdr_row := HBoxContainer.new()
	hdr_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_child(hdr_row)

	_inspector_title_lbl = Label.new()
	_inspector_title_lbl.text = "LIVE INSPECTOR"
	_inspector_title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr_row.add_child(_inspector_title_lbl)

	_inspector_close_btn = Button.new()
	_inspector_close_btn.text = "✕"
	_inspector_close_btn.tooltip_text = "Hide Inspector"
	_inspector_close_btn.custom_minimum_size = Vector2(26, 26)
	_inspector_close_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_inspector_close_btn.pressed.connect(func() -> void:
		set_inspector_visible(false)
	)
	hdr_row.add_child(_inspector_close_btn)

	vb.add_child(_make_divider(_inspector_dividers))

	# 1. Raw OpenUI Lang Source
	var src_hdr := HBoxContainer.new()
	src_hdr.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_child(src_hdr)

	var src_lbl := _make_inspector_label("RAW OPENUI LANG")
	src_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	src_hdr.add_child(src_lbl)

	_source_meta_lbl = Label.new()
	_source_meta_lbl.text = "0 lines"
	src_hdr.add_child(_source_meta_lbl)

	_source_text_edit = TextEdit.new()
	_source_text_edit.editable = false
	_source_text_edit.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_source_text_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_source_text_edit.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_source_text_edit.size_flags_stretch_ratio = 1.45
	_source_text_edit.custom_minimum_size = Vector2(0, 150)
	vb.add_child(_source_text_edit)

	# 2. Reactive $state JSON
	vb.add_child(_make_inspector_label("REACTIVE $STATE JSON"))

	_state_text_edit = TextEdit.new()
	_state_text_edit.editable = false
	_state_text_edit.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_state_text_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_state_text_edit.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_state_text_edit.size_flags_stretch_ratio = 1.0
	_state_text_edit.custom_minimum_size = Vector2(0, 110)
	vb.add_child(_state_text_edit)

	vb.add_child(_make_divider(_inspector_dividers))

	# 3. Registered Host Tools
	var tools_hdr := HBoxContainer.new()
	tools_hdr.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_child(tools_hdr)

	var tools_lbl := _make_inspector_label("REGISTERED TOOLS")
	tools_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tools_hdr.add_child(tools_lbl)

	_tools_count_lbl = Label.new()
	_tools_count_lbl.text = "0 calls"
	tools_hdr.add_child(_tools_count_lbl)

	_tools_flow = HFlowContainer.new()
	_tools_flow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tools_flow.add_theme_constant_override("h_separation", 6)
	_tools_flow.add_theme_constant_override("v_separation", 6)
	vb.add_child(_tools_flow)

	vb.add_child(_make_divider(_inspector_dividers))

	# 4. Settled Errors
	var err_hdr := HBoxContainer.new()
	err_hdr.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_child(err_hdr)

	var err_lbl := _make_inspector_label("SETTLED ERRORS")
	err_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	err_hdr.add_child(err_lbl)

	_errors_badge = PanelContainer.new()
	err_hdr.add_child(_errors_badge)

	_errors_badge_lbl = Label.new()
	_errors_badge_lbl.text = "✓ 0 errors"
	_errors_badge.add_child(_errors_badge_lbl)

	_errors_text_edit = TextEdit.new()
	_errors_text_edit.editable = false
	_errors_text_edit.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_errors_text_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_errors_text_edit.custom_minimum_size = Vector2(0, 72)
	vb.add_child(_errors_text_edit)


func _make_divider(registry: Array[ColorRect]) -> ColorRect:
	var cr := ColorRect.new()
	cr.custom_minimum_size = Vector2(0, 1)
	cr.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	registry.append(cr)
	return cr


func _make_section_label(title: String) -> Label:
	var lbl := Label.new()
	lbl.text = title
	_section_labels.append(lbl)
	return lbl


func _make_inspector_label(title: String) -> Label:
	var lbl := Label.new()
	lbl.text = title
	_inspector_section_lbls.append(lbl)
	return lbl


# ─── Live Shell Theming (Dark & Light) ───────────────────────────────────────

func _apply_shell_theme() -> void:
	var t: OpenUITheme = _shell_theme
	theme = t.build_godot_theme()

	if _bg_rect != null:
		_bg_rect.color = t.bg()

	# Sidebar panel (sunk surface with crisp right hairline border)
	var sb_side := StyleBoxFlat.new()
	OpenUITheme.apply_crisp_corners(sb_side, OpenUITheme.RADIUS_NONE, 0)
	sb_side.bg_color = t.surface_sunk()
	sb_side.border_color = t.border()
	sb_side.border_width_right = 1
	sb_side.content_margin_left = 0
	sb_side.content_margin_right = 0
	sb_side.content_margin_top = 0
	sb_side.content_margin_bottom = 0
	_sidebar_panel.add_theme_stylebox_override("panel", sb_side)

	# Brand icon badge
	var badge_sb := StyleBoxFlat.new()
	OpenUITheme.apply_crisp_corners(badge_sb, OpenUITheme.RADIUS_M, 16)
	badge_sb.bg_color = t.accent()
	_brand_badge.add_theme_stylebox_override("panel", badge_sb)

	_brand_glyph.add_theme_color_override("font_color", t.accent_text())
	_brand_glyph.add_theme_font_override("font", _H.bold_font())
	_brand_glyph.add_theme_font_size_override("font_size", 18)

	_brand_title.add_theme_color_override("font_color", t.text_primary())
	_brand_title.add_theme_font_override("font", _H.bold_font())
	_brand_title.add_theme_font_size_override("font_size", 15)

	_brand_subtitle.add_theme_color_override("font_color", t.text_secondary())
	_brand_subtitle.add_theme_font_size_override("font_size", 11)

	for d in _sidebar_dividers:
		d.color = t.border()
	for lbl in _section_labels:
		lbl.add_theme_color_override("font_color", t.text_tertiary())
		lbl.add_theme_font_override("font", _H.bold_font())
		lbl.add_theme_font_size_override("font_size", 10)

	_url_label.add_theme_color_override("font_color", t.text_secondary())
	_url_label.add_theme_font_size_override("font_size", 11)
	_H.apply_input_style(_url_input, t, false, OpenUITheme.RADIUS_M)
	_url_input.add_theme_font_size_override("font_size", OpenUITheme.FONT_XS)

	_speed_label.add_theme_color_override("font_color", t.text_secondary())
	_speed_label.add_theme_font_size_override("font_size", OpenUITheme.FONT_XS)

	_footer_caption.add_theme_color_override("font_color", t.text_tertiary())
	_footer_caption.add_theme_font_size_override("font_size", 10)

	# Transport segmented container
	var tbar_sb := t.make_panel("card", OpenUITheme.RADIUS_M, 1)
	tbar_sb.content_margin_left = 3
	tbar_sb.content_margin_right = 3
	tbar_sb.content_margin_top = 3
	tbar_sb.content_margin_bottom = 3
	_transport_bar.add_theme_stylebox_override("panel", tbar_sb)

	_style_sidebar_controls()

	# Top Status Bar
	var top_sb := StyleBoxFlat.new()
	OpenUITheme.apply_crisp_corners(top_sb, OpenUITheme.RADIUS_NONE, 0)
	top_sb.bg_color = t.surface()
	top_sb.border_color = t.border()
	top_sb.border_width_bottom = 1
	top_sb.content_margin_left = 20
	top_sb.content_margin_right = 18
	top_sb.content_margin_top = 10
	top_sb.content_margin_bottom = 10
	_topbar_panel.add_theme_stylebox_override("panel", top_sb)

	_stage_title_lbl.add_theme_color_override("font_color", t.text_primary())
	_stage_title_lbl.add_theme_font_override("font", _H.bold_font())
	_stage_title_lbl.add_theme_font_size_override("font_size", OpenUITheme.FONT_MD)

	_transport_pill.add_theme_stylebox_override("panel", t.make_tag("neutral", OpenUITheme.RADIUS_PILL))
	_transport_pill_lbl.add_theme_color_override("font_color", t.text_secondary())
	_transport_pill_lbl.add_theme_font_size_override("font_size", OpenUITheme.FONT_2XS + 1)

	_H.apply_button_style(_clear_cancel_btn, t, "secondary", false, "small", OpenUITheme.RADIUS_M)

	# Action Toast Strip
	var strip_sb := StyleBoxFlat.new()
	OpenUITheme.apply_crisp_corners(strip_sb, OpenUITheme.RADIUS_NONE, 0)
	strip_sb.bg_color = t.surface_sunk()
	strip_sb.border_color = t.border()
	strip_sb.border_width_top = 1
	strip_sb.content_margin_left = 18
	strip_sb.content_margin_right = 18
	strip_sb.content_margin_top = 6
	strip_sb.content_margin_bottom = 6
	_action_strip_panel.add_theme_stylebox_override("panel", strip_sb)

	_action_text_lbl.add_theme_color_override("font_color", t.text_secondary())
	_action_text_lbl.add_theme_font_size_override("font_size", OpenUITheme.FONT_XS)

	# Composer Bar
	var comp_sb := StyleBoxFlat.new()
	OpenUITheme.apply_crisp_corners(comp_sb, OpenUITheme.RADIUS_NONE, 0)
	comp_sb.bg_color = t.surface()
	comp_sb.border_color = t.border()
	comp_sb.border_width_top = 1
	comp_sb.content_margin_left = 18
	comp_sb.content_margin_right = 18
	comp_sb.content_margin_top = 10
	comp_sb.content_margin_bottom = 10
	_composer_panel.add_theme_stylebox_override("panel", comp_sb)

	_H.apply_input_style(_prompt_input, t, false, OpenUITheme.RADIUS_L)
	_H.apply_button_style(_send_btn, t, "primary", false, "medium", OpenUITheme.RADIUS_L)

	# Inspector Drawer
	var insp_sb := StyleBoxFlat.new()
	OpenUITheme.apply_crisp_corners(insp_sb, OpenUITheme.RADIUS_NONE, 0)
	insp_sb.bg_color = t.surface_sunk()
	insp_sb.border_color = t.border()
	insp_sb.border_width_left = 1
	insp_sb.content_margin_left = 0
	insp_sb.content_margin_right = 0
	insp_sb.content_margin_top = 0
	insp_sb.content_margin_bottom = 0
	_inspector_panel.add_theme_stylebox_override("panel", insp_sb)

	_inspector_title_lbl.add_theme_color_override("font_color", t.text_primary())
	_inspector_title_lbl.add_theme_font_override("font", _H.bold_font())
	_inspector_title_lbl.add_theme_font_size_override("font_size", OpenUITheme.FONT_XS)
	_H.apply_button_style(_inspector_close_btn, t, "tertiary", false, "extra-small", OpenUITheme.RADIUS_S)

	for d in _inspector_dividers:
		d.color = t.border()
	for lbl in _inspector_section_lbls:
		lbl.add_theme_color_override("font_color", t.text_tertiary())
		lbl.add_theme_font_override("font", _H.bold_font())
		lbl.add_theme_font_size_override("font_size", 10)

	_source_meta_lbl.add_theme_color_override("font_color", t.text_secondary())
	_source_meta_lbl.add_theme_font_size_override("font_size", 10)
	_tools_count_lbl.add_theme_color_override("font_color", t.text_secondary())
	_tools_count_lbl.add_theme_font_size_override("font_size", 10)

	for te in [_source_text_edit, _state_text_edit, _errors_text_edit]:
		_style_code_text_edit(te, t)

	_update_status_badge()
	_update_action_strip()


func _style_code_text_edit(te: TextEdit, t: OpenUITheme) -> void:
	var sb := t.make_panel("card", OpenUITheme.RADIUS_M, 1)
	sb.content_margin_left = 8
	sb.content_margin_right = 8
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	te.add_theme_stylebox_override("normal", sb)
	te.add_theme_stylebox_override("read_only", sb)
	te.add_theme_stylebox_override("focus", sb)
	te.add_theme_color_override("font_color", t.text_primary())
	te.add_theme_color_override("font_readonly_color", t.text_primary())
	te.add_theme_color_override("background_color", t.surface())
	te.add_theme_font_override("font", _H.mono_font())
	te.add_theme_font_size_override("font_size", 11)


func _style_sidebar_controls() -> void:
	var t: OpenUITheme = _shell_theme

	# Scenario buttons (active pill highlight vs clean hover ghost)
	for sid in _scenario_buttons:
		var btn: Button = _scenario_buttons[sid]
		var is_active: bool = (str(sid) == _active_scenario_id)
		if is_active:
			var sb_act := StyleBoxFlat.new()
			OpenUITheme.apply_crisp_corners(sb_act, OpenUITheme.RADIUS_M, 16)
			sb_act.bg_color = t.semantic_bg("brand")
			sb_act.border_color = t.semantic_border("brand")
			sb_act.set_border_width_all(1)
			sb_act.content_margin_left = 10
			sb_act.content_margin_right = 10
			sb_act.content_margin_top = 6
			sb_act.content_margin_bottom = 6
			btn.add_theme_stylebox_override("normal", sb_act)
			btn.add_theme_stylebox_override("hover", sb_act)
			btn.add_theme_stylebox_override("pressed", sb_act)
			btn.add_theme_stylebox_override("focus", t.make_button("secondary", "focus", false, OpenUITheme.RADIUS_M))
			btn.add_theme_color_override("font_color", t.text_primary())
			btn.add_theme_color_override("font_hover_color", t.text_primary())
			btn.add_theme_color_override("font_pressed_color", t.text_primary())
			btn.add_theme_color_override("font_focus_color", t.text_primary())
			btn.add_theme_font_override("font", _H.bold_font())
			btn.add_theme_font_size_override("font_size", 13)
		else:
			_H.apply_button_style(btn, t, "tertiary", false, "small", OpenUITheme.RADIUS_M)
			btn.remove_theme_font_override("font")
			btn.add_theme_color_override("font_color", t.text_secondary())
			btn.add_theme_color_override("font_hover_color", t.text_primary())
			btn.add_theme_font_size_override("font_size", 13)

	# Apply Edit Patch button — highlighted when on Scenario 5 (or dashboard Scenario 1)
	var scen := _Scenarios.get_scenario(_active_scenario_id)
	var has_patch := not str(scen.get("edit_patch", "")).is_empty()
	if _active_scenario_id == "edit_merge":
		_patch_btn.text = "✓  Edit Patch Applied" if _patch_applied else "✦  Apply 3-Line Edit Patch"
		_H.apply_button_style(_patch_btn, t, "secondary" if _patch_applied else "primary", false, "small", OpenUITheme.RADIUS_M)
	elif has_patch:
		_patch_btn.text = "✓  Dashboard Patched" if _patch_applied else "✦  Apply Edit Patch"
		_H.apply_button_style(_patch_btn, t, "secondary", false, "small", OpenUITheme.RADIUS_M)
		if not _patch_applied:
			_patch_btn.add_theme_color_override("font_color", t.text_brand())
	else:
		_patch_btn.text = "✦  Apply Edit Patch"
		_H.apply_button_style(_patch_btn, t, "secondary", false, "small", OpenUITheme.RADIUS_M)

	# Transport segmented buttons
	_H.apply_button_style(_offline_btn, t, "primary" if _transport_mode == "offline" else "tertiary", false, "extra-small", OpenUITheme.RADIUS_S)
	_H.apply_button_style(_live_btn, t, "primary" if _transport_mode == "live" else "tertiary", false, "extra-small", OpenUITheme.RADIUS_S)
	_url_input.modulate = Color(1, 1, 1, 1.0 if _transport_mode == "live" else 0.72)
	_transport_pill_lbl.text = "Offline Mock SSE" if _transport_mode == "offline" else "Live Backend SSE"

	# Theme & Inspector buttons
	_theme_toggle_btn.text = "☀  Switch to Light Mode" if _theme_mode == "dark" else "☾  Switch to Dark Mode"
	_H.apply_button_style(_theme_toggle_btn, t, "secondary", false, "small", OpenUITheme.RADIUS_M)

	_inspector_toggle_btn.text = "</>  Hide Inspector" if _inspector_visible else "</>  Show Inspector"
	_H.apply_button_style(_inspector_toggle_btn, t, "primary" if _inspector_visible else "secondary", false, "small", OpenUITheme.RADIUS_M)


# ─── Scenario Launching, Streaming & Patching ────────────────────────────────

func _launch_scenario(scenario_id: String, force_instant: bool) -> void:
	if _sse_client != null and _sse_client.is_active():
		_sse_client.cancel()

	var scen: Dictionary = _Scenarios.get_scenario(scenario_id)
	_active_scenario_id = str(scen["id"])
	_active_title = str(scen["title"])
	_patch_applied = false
	_is_edit_patch_stream = false
	_pending_edit_patch = ""
	_last_render_from_live = false
	_stream_error_msg = ""
	_chunk_count = 0

	if _active_scenario_id == "tools":
		_seed_host_data()

	_stage_title_lbl.text = _active_title
	_style_sidebar_controls()
	_openui_view.reset()
	if _content_scroll != null:
		_content_scroll.scroll_vertical = 0

	var code: String = str(scen["code"])
	if force_instant or _stream_speed == "instant":
		_is_streaming_ui = false
		_clear_cancel_btn.text = "Clear"
		_set_action_strip("INFO", "neutral", 'Rendered "%s" (%d chars)' % [_active_title, code.length()])
		_openui_view.set_source(code, false)
		_update_status_badge()
		_inspector_dirty = true
		if _inspector_visible:
			_refresh_inspector()
		return

	_start_mock_stream_code(code)


func _start_mock_stream_code(code: String) -> void:
	_is_streaming_ui = true
	_chunk_count = 0
	_stream_error_msg = ""
	_clear_cancel_btn.text = "Cancel"
	var chunk_sz := 12 if _stream_speed == "cinematic" else 34
	var interval := 0.026 if _stream_speed == "cinematic" else 0.012
	_set_action_strip("SSE", "brand", 'Streaming "%s" via Offline Mock SSE (%d chars/chunk)...' % [_active_title, chunk_sz])
	_update_status_badge()
	_sse_client.start_mock_stream(code, chunk_sz, interval)


func _on_apply_edit_patch() -> void:
	if _sse_client != null and _sse_client.is_active():
		_sse_client.cancel()
		if not _is_edit_patch_stream:
			_openui_view.finish_stream()
		_is_streaming_ui = false
		_is_edit_patch_stream = false
		_pending_edit_patch = ""

	var current_code := ""
	if _openui_view != null and _openui_view.session != null:
		current_code = _openui_view.session.get_current_code().strip_edges()

	# In Live SSE mode on a live-streamed view, request an incremental edit patch from the backend
	# without resetting the existing OpenUIView or user state!
	if _transport_mode == "live" and _last_render_from_live and not current_code.is_empty():
		var endpoint := _url_input.text.strip_edges()
		if endpoint.is_empty():
			endpoint = DEFAULT_BACKEND_URL
		_stream_error_msg = ""
		_chunk_count = 0
		_is_streaming_ui = true
		_is_edit_patch_stream = true
		_pending_edit_patch = ""
		_clear_cancel_btn.text = "Cancel"
		_update_status_badge()
		_set_action_strip("SSE", "brand", "POST %s (editMode) — streaming incremental edit patch..." % endpoint)
		_sse_client.start_post(endpoint, {
			"messages": [
				{ "role": "assistant", "content": current_code },
				{ "role": "user", "content": "Apply an incremental edit patch to update KPIs and callout note." },
			],
			"prompt": "Apply incremental edit patch",
			"editMode": true,
		})
		return

	var scen := _Scenarios.get_scenario(_active_scenario_id)
	var patch: String = str(scen.get("edit_patch", ""))
	if patch.is_empty():
		# Load Scenario 5 first so the user can experience the 3-line edit merge
		_launch_scenario("edit_merge", true)
		_set_action_strip("INFO", "info", 'Loaded Incremental Edit Merge — type in "$notes" then click Apply 3-Line Edit Patch!')
		return

	_stream_error_msg = ""
	_openui_view.apply_edit_patch(patch)
	_patch_applied = true
	_style_sidebar_controls()
	_update_status_badge()
	_set_action_strip("PATCH", "success", "Merged 3-line OpenUI edit patch in place — existing $state & Control instances preserved!")
	_inspector_dirty = true
	if _inspector_visible:
		_refresh_inspector()


func _on_prompt_submitted(raw_text: String) -> void:
	var prompt_text := raw_text.strip_edges()
	if prompt_text.is_empty():
		return
	_prompt_input.text = ""

	if _sse_client != null and _sse_client.is_active():
		_sse_client.cancel()

	_stream_error_msg = ""
	_chunk_count = 0
	_patch_applied = false
	_is_edit_patch_stream = false
	_pending_edit_patch = ""

	if _transport_mode == "live":
		var endpoint := _url_input.text.strip_edges()
		if endpoint.is_empty():
			endpoint = DEFAULT_BACKEND_URL
		_last_render_from_live = true
		_active_title = "Prompt: %s" % prompt_text
		_stage_title_lbl.text = _active_title
		_openui_view.reset()
		if _content_scroll != null:
			_content_scroll.scroll_vertical = 0
		_is_streaming_ui = true
		_clear_cancel_btn.text = "Cancel"
		_update_status_badge()
		_set_action_strip("SSE", "brand", "POST %s — streaming OpenUI Lang response..." % endpoint)
		_sse_client.start_post(endpoint, {
			"messages": [{ "role": "user", "content": prompt_text }],
			"prompt": prompt_text,
		})
	else:
		_last_render_from_live = false
		var matched: Dictionary = _Scenarios.match_prompt_to_scenario(prompt_text)
		_active_scenario_id = str(matched["id"])
		_active_title = '%s ("%s")' % [str(matched["title"]), prompt_text]
		_stage_title_lbl.text = _active_title
		_style_sidebar_controls()
		_openui_view.reset()
		if _content_scroll != null:
			_content_scroll.scroll_vertical = 0
		var code: String = str(matched["code"])
		if _stream_speed == "instant":
			_is_streaming_ui = false
			_openui_view.set_source(code, false)
			_update_status_badge()
			_set_action_strip("INFO", "neutral", 'Matched prompt to "%s" (instant)' % str(matched["title"]))
			_inspector_dirty = true
		else:
			_start_mock_stream_code(code)


func _on_clear_or_cancel() -> void:
	if _sse_client != null and _sse_client.is_active():
		_sse_client.cancel()
		var was_edit := _is_edit_patch_stream
		_is_edit_patch_stream = false
		_pending_edit_patch = ""
		if not was_edit:
			_openui_view.finish_stream()
		_is_streaming_ui = false
		_clear_cancel_btn.text = "Clear"
		_set_action_strip("SSE", "warning", "Stream cancelled after %d chunks — partial UI settled." % _chunk_count)
		_update_status_badge()
		_inspector_dirty = true
		return

	_openui_view.reset()
	_chunk_count = 0
	_stream_error_msg = ""
	_patch_applied = false
	_is_edit_patch_stream = false
	_pending_edit_patch = ""
	_last_render_from_live = false
	_stage_title_lbl.text = "Canvas Cleared"
	_style_sidebar_controls()
	_update_status_badge()
	_set_action_strip("INFO", "neutral", "Cleared OpenUIView — pick a scenario on the left or type a prompt below.")
	_inspector_dirty = true
	if _inspector_visible:
		_refresh_inspector()


func _set_transport_mode(next_mode: String) -> void:
	_transport_mode = "live" if next_mode == "live" else "offline"
	_style_sidebar_controls()
	if _transport_mode == "live":
		_set_action_strip("INFO", "info", "Live Backend SSE enabled — submit a prompt to POST %s" % _url_input.text.strip_edges())
	else:
		_set_action_strip("INFO", "neutral", "Offline Mock SSE enabled — zero network or API keys required.")


func _on_speed_selected(idx: int) -> void:
	match idx:
		1:
			_stream_speed = "cinematic"
		2:
			_stream_speed = "instant"
		_:
			_stream_speed = "fast"


func _on_toggle_theme() -> void:
	set_theme_mode("light" if _theme_mode == "dark" else "dark")


func _on_toggle_inspector() -> void:
	set_inspector_visible(not _inspector_visible)


# ─── SSE & OpenUIView Signal Handlers ────────────────────────────────────────

func _on_sse_state_changed(st: String) -> void:
	if st == OpenUISSEClient.STATE_CONNECTING:
		_is_streaming_ui = true
		_clear_cancel_btn.text = "Cancel"
		_update_status_badge()


func _on_sse_chunk_received(delta: String) -> void:
	_chunk_count += 1
	_is_streaming_ui = true
	if _is_edit_patch_stream:
		_pending_edit_patch += delta
	else:
		_openui_view.append_chunk(delta)
	_update_status_badge()
	_inspector_dirty = true


func _on_sse_stream_completed(full_text: String) -> void:
	_is_streaming_ui = false
	_clear_cancel_btn.text = "Clear"
	_stream_error_msg = ""
	if _is_edit_patch_stream:
		var patch_text := _pending_edit_patch if not _pending_edit_patch.is_empty() else full_text
		_is_edit_patch_stream = false
		_pending_edit_patch = ""
		if not patch_text.strip_edges().is_empty():
			_openui_view.apply_edit_patch(patch_text)
			_patch_applied = true
			_style_sidebar_controls()
			_set_action_strip("PATCH", "success", "Merged live SSE edit patch in place — existing $state & Controls preserved!")
	else:
		_openui_view.finish_stream()
	_update_status_badge()
	_inspector_dirty = true
	if _inspector_visible:
		_refresh_inspector()


func _on_sse_stream_error(code: String, message: String, _error_type: String) -> void:
	_is_streaming_ui = false
	var was_edit := _is_edit_patch_stream
	_is_edit_patch_stream = false
	_pending_edit_patch = ""
	_clear_cancel_btn.text = "Clear"
	_stream_error_msg = "%s: %s" % [code, message]
	if not was_edit:
		_openui_view.finish_stream()
	_update_status_badge()
	_set_action_strip("SSE ERROR", "danger", "Stream failed [%s] — %s" % [code, message])
	_inspector_dirty = true
	if _inspector_visible:
		_refresh_inspector()


func _on_openui_action_triggered(event: Dictionary) -> void:
	var ev_type := str(event.get("type", "action"))
	var msg := str(event.get("humanFriendlyMessage", ""))
	var params: Dictionary = event.get("params", {}) if typeof(event.get("params", null)) == TYPE_DICTIONARY else {}
	var form_state: Variant = event.get("formState", {})

	var summary := "Action: %s" % ev_type
	if ev_type == "open_url":
		summary += " | %s" % str(params.get("url", ""))
	else:
		if not msg.is_empty():
			summary += ' | "%s"' % msg
		if typeof(form_state) == TYPE_DICTIONARY and not (form_state as Dictionary).is_empty():
			var fs_json := JSON.stringify(form_state)
			if fs_json.length() > 140:
				fs_json = fs_json.substr(0, 140) + "…"
			summary += " | formState=%s" % fs_json

	_set_action_strip("ACTION", "brand", summary)
	_inspector_dirty = true


func _on_openui_errors_changed(_errors: Array) -> void:
	_update_status_badge()
	_inspector_dirty = true


func _on_openui_state_changed(_snapshot: Dictionary) -> void:
	_inspector_dirty = true


func _on_openui_stream_finished(_parse_result: OpenUITypes.ParseResult) -> void:
	_is_streaming_ui = false
	_clear_cancel_btn.text = "Clear"
	_update_status_badge()
	_inspector_dirty = true


func _on_openui_tree_updated() -> void:
	_inspector_dirty = true


# ─── Status Bar, Action Strip & Inspector Updates ────────────────────────────

func _update_status_badge() -> void:
	if _status_pill == null or _status_pill_lbl == null:
		return
	var t: OpenUITheme = _shell_theme
	var badge_text := ""
	var variant := "neutral"

	if not _stream_error_msg.is_empty():
		badge_text = "✕ Stream error (partial UI)"
		variant = "danger"
	elif _is_streaming_ui:
		if _sse_client != null and _sse_client.get_state() == OpenUISSEClient.STATE_CONNECTING:
			badge_text = "● Connecting..."
		else:
			badge_text = "● Streaming · %d chunks" % _chunk_count
		variant = "brand"
	else:
		var errs: Array = _openui_view.get_errors() if _openui_view != null else []
		var code_empty := true
		if _openui_view != null and _openui_view.session != null:
			code_empty = _openui_view.session.get_current_code().strip_edges().is_empty()
		if code_empty:
			badge_text = "● Idle"
			variant = "neutral"
		elif errs.is_empty():
			badge_text = "✓ Rendered · 0 errors"
			variant = "success"
		else:
			badge_text = "⚠ %d error%s" % [errs.size(), "" if errs.size() == 1 else "s"]
			variant = "danger"

	_status_pill.add_theme_stylebox_override("panel", t.make_tag(variant, OpenUITheme.RADIUS_PILL))
	_status_pill_lbl.text = badge_text
	_status_pill_lbl.add_theme_color_override("font_color", t.semantic_text(variant))
	_status_pill_lbl.add_theme_font_override("font", _H.bold_font())
	_status_pill_lbl.add_theme_font_size_override("font_size", OpenUITheme.FONT_XS)


func _set_action_strip(kind: String, variant: String, summary: String) -> void:
	_last_action_kind = kind
	_last_action_variant = variant
	_last_action_summary = summary
	_update_action_strip()


func _update_action_strip() -> void:
	if _action_badge == null or _action_badge_lbl == null or _action_text_lbl == null:
		return
	var t: OpenUITheme = _shell_theme
	_action_badge.add_theme_stylebox_override("panel", t.make_tag(_last_action_variant, OpenUITheme.RADIUS_PILL))
	_action_badge_lbl.text = _last_action_kind
	_action_badge_lbl.add_theme_color_override("font_color", t.semantic_text(_last_action_variant))
	_action_badge_lbl.add_theme_font_override("font", _H.bold_font())
	_action_badge_lbl.add_theme_font_size_override("font_size", 10)
	_action_text_lbl.text = _last_action_summary
	_action_text_lbl.add_theme_color_override("font_color", t.text_primary() if _last_action_variant != "neutral" else t.text_secondary())


func _refresh_inspector() -> void:
	if _openui_view == null or _openui_view.session == null:
		return
	var t: OpenUITheme = _shell_theme
	var sess: OpenUISession = _openui_view.session

	# 1. Raw OpenUI Lang text
	var raw_code: String = sess.get_current_code()
	if _source_text_edit.text != raw_code:
		_source_text_edit.text = raw_code
	var line_count: int = 0 if raw_code.strip_edges().is_empty() else raw_code.split("\n").size()
	_source_meta_lbl.text = "%d lines · %d chars" % [line_count, raw_code.length()]

	# 2. Reactive $state JSON
	var snapshot: Dictionary = sess.store.get_snapshot() if sess.store != null else {}
	var state_json := JSON.stringify(snapshot, "  ")
	if _state_text_edit.text != state_json:
		_state_text_edit.text = state_json

	# 3. Registered Host Tools & call count
	var qm: OpenUIQueryManager = sess.query_manager
	var tool_names: Array = qm.get_tool_names() if qm != null else []
	var call_count: int = qm.get_tool_calls().size() if qm != null else 0
	_tools_count_lbl.text = "%d tool%s · %d call%s" % [
		tool_names.size(),
		"" if tool_names.size() == 1 else "s",
		call_count,
		"" if call_count == 1 else "s",
	]

	for ch in _tools_flow.get_children():
		_tools_flow.remove_child(ch)
		ch.queue_free()
	for tn in tool_names:
		var pill := PanelContainer.new()
		pill.add_theme_stylebox_override("panel", t.make_tag("purple", OpenUITheme.RADIUS_PILL))
		var lbl := Label.new()
		lbl.text = str(tn) + "()"
		lbl.add_theme_color_override("font_color", t.semantic_text("purple"))
		lbl.add_theme_font_override("font", _H.mono_font())
		lbl.add_theme_font_size_override("font_size", 10)
		pill.add_child(lbl)
		_tools_flow.add_child(pill)

	# 4. Settled Errors list
	var errs: Array = _openui_view.get_errors()
	var total_errs := errs.size() + (0 if _stream_error_msg.is_empty() else 1)
	var err_var := "success" if total_errs == 0 else "danger"
	_errors_badge.add_theme_stylebox_override("panel", t.make_tag(err_var, OpenUITheme.RADIUS_PILL))
	_errors_badge_lbl.text = "✓ 0 errors" if total_errs == 0 else ("✕ %d error%s" % [total_errs, "" if total_errs == 1 else "s"])
	_errors_badge_lbl.add_theme_color_override("font_color", t.semantic_text(err_var))
	_errors_badge_lbl.add_theme_font_override("font", _H.bold_font())
	_errors_badge_lbl.add_theme_font_size_override("font_size", 10)

	if total_errs == 0:
		_errors_text_edit.text = "No settled parse, schema, runtime, or query errors."
	else:
		var lines := PackedStringArray()
		if not _stream_error_msg.is_empty():
			lines.append("[sse/stream_error] %s" % _stream_error_msg)
		for e in errs:
			if e is OpenUITypes.OpenUIError:
				var oe := e as OpenUITypes.OpenUIError
				lines.append("[%s/%s] %s" % [oe.source, oe.code, oe.message])
			else:
				lines.append(str(e))
		_errors_text_edit.text = "\n".join(lines)
