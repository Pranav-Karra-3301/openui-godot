extends Control
## ORBITAL // ZERO — Flagship Playable OpenUI × Godot 4 Demo Game.
## Left pane: live 2D starship, asteroid belt, drones, planets & Easter eggs (OpenUIOrbitalViewport).
## Right pane: low-clutter streaming OpenUI consoles piloting the ship in real time,
## backed by live GDScript tools, custom .tscn scenes, 3-line incremental edit patches,
## and live OpenUI Gateway (google/gemini-4-neon-free) with automatic Offline fallback.

const _H = preload("res://addons/openui/components/content/openui_ui_helpers.gd")
const _Consoles = preload("res://examples/orbital_game/game_consoles.gd")

const VIEWPORT_SCRIPT_PATH := "res://examples/orbital_game/orbital_viewport.gd"
const DEMO_HUB_SCENE_PATH := "res://examples/chat_demo/chat_demo.tscn"
const GATEWAY_HEALTH_URL := "http://127.0.0.1:8787/health"
const GATEWAY_CHAT_URL := "http://127.0.0.1:8787/api/chat"
const GATEWAY_MODEL := "google/gemini-4-neon-free"

const SECTOR_NAMES := {
	"solaris": "Solaris Prime",
	"titan": "Titan Belt",
	"kepler": "Kepler Ring",
	"nebula": "Nebula 9",
}

const KONAMI_SEQ: Array[int] = [
	KEY_UP,
	KEY_UP,
	KEY_DOWN,
	KEY_DOWN,
	KEY_LEFT,
	KEY_RIGHT,
	KEY_LEFT,
	KEY_RIGHT,
	KEY_B,
	KEY_A,
]

# Runtime nodes
var _sse_client: OpenUISSEClient = null
var _health_http: HTTPRequest = null
var _openui_view: OpenUIView = null
var _viewport: Control = null
var _shell_theme: OpenUITheme = null

# Chrome UI nodes
var _bg_rect: ColorRect = null
var _split_divider: ColorRect = null
var _topbar_panel: PanelContainer = null
var _console_buttons: Dictionary = {} # console_id -> Button
var _red_alert_btn: Button = null
var _transport_btn: Button = null
var _theme_btn: Button = null
var _inspector_btn: Button = null
var _hub_btn: Button = null

var _content_scroll: ScrollContainer = null
var _inspector_panel: PanelContainer = null
var _inspector_divider: ColorRect = null
var _inspector_title_lbl: Label = null
var _inspector_close_btn: Button = null
var _inspector_source_edit: TextEdit = null
var _inspector_state_edit: TextEdit = null
var _inspector_meta_lbl: Label = null

var _toast_panel: PanelContainer = null
var _toast_badge: PanelContainer = null
var _toast_badge_lbl: Label = null
var _toast_text_lbl: Label = null
var _status_pill: PanelContainer = null
var _status_pill_lbl: Label = null

var _composer_panel: PanelContainer = null
var _prompt_input: LineEdit = null
var _send_btn: Button = null

# Shell / transport state
var _theme_mode: String = "dark"
var _transport_mode: String = "offline" # "offline" | "gateway"
var _gateway_available: bool = false
var _gateway_model: String = GATEWAY_MODEL
var _active_console_id: String = "bridge"
var _inspector_visible: bool = false
var _inspector_dirty: bool = false
var _is_streaming_ui: bool = false
var _chunk_count: int = 0
var _pending_gateway_prompt: String = ""
var _last_stream_error: String = ""

var _toast_kind: String = "ORBIT"
var _toast_variant: String = "info"
var _toast_summary: String = "SS OPENUI-04 online — drag Thrust or flip switches to pilot live!"

# Live game simulation state
var _credits: int = 240
var _credits_delta: String = "+40 Cr"
var _hull: int = 94
var _hull_delta: String = "Nominal"
var _thrust: float = 65.0
var _shields: bool = true
var _auto_laser: bool = true
var _cloak: bool = false
var _disco: bool = false
var _red_alert: bool = false
var _golden_hull: bool = false
var _sector: String = "solaris"
var _core_efficiency: int = 88
var _core_temp: String = "412 K"
var _core_status: String = "nominal"
var _ore_mined: int = 12
var _drones_launched: int = 1
var _drone_serial: int = 2
var _easter_eggs: Dictionary = {} # egg_id -> true
var _cargo: Dictionary = {
	"Titanium": 42,
	"Cobalt": 28,
	"Aether": 18,
	"Relics": 12,
}
var _shield_history: Array[int] = [84, 88, 91, 89, 94, 96]
var _missions: Array[Dictionary] = []

# Throttled live query refresh & Konami tracker
var _ship_query_dirty: bool = false
var _missions_query_dirty: bool = false
var _query_refresh_timer: float = 0.0
var _konami_progress: int = 0
var _suppress_burn_egg_callback: bool = false


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_shell_theme = OpenUITheme.new(_theme_mode)
	_seed_missions()
	_build_ui()
	_setup_openui_runtime()
	_sync_viewport_from_state()
	_apply_shell_theme()
	_probe_gateway_health()
	# Stream Bridge console on launch (instant in headless for fast deterministic tests)
	var is_headless := DisplayServer.get_name().to_lower() == "headless"
	_load_console("bridge", is_headless)


func _process(delta: float) -> void:
	if _inspector_dirty and _inspector_visible:
		_inspector_dirty = false
		_refresh_inspector()

	if _query_refresh_timer > 0.0:
		_query_refresh_timer = maxf(0.0, _query_refresh_timer - delta)

	if (_ship_query_dirty or _missions_query_dirty) and _query_refresh_timer <= 0.0 and not _is_streaming_ui:
		_flush_dirty_queries()


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var kev := event as InputEventKey
	if not kev.pressed or kev.echo:
		return
	# Ignore pure modifier keys so chords don't reset Konami sequence
	if kev.keycode in [KEY_SHIFT, KEY_CTRL, KEY_ALT, KEY_META]:
		return
	# Don't steal letters while typing into a LineEdit or TextEdit
	var focus_owner := get_viewport().gui_get_focus_owner()
	if focus_owner is LineEdit or focus_owner is TextEdit:
		return

	var expected: int = KONAMI_SEQ[_konami_progress]
	if kev.keycode == expected:
		_konami_progress += 1
		if _konami_progress >= KONAMI_SEQ.size():
			_konami_progress = 0
			_trigger_konami_golden_hull()
	else:
		_konami_progress = 1 if kev.keycode == KONAMI_SEQ[0] else 0


# ─── Public Automation & Screenshot Hooks ────────────────────────────────────

func get_openui_view() -> OpenUIView:
	return _openui_view


func get_orbital_viewport() -> Control:
	return _viewport


func load_console_instant(console_id: String) -> void:
	_load_console(console_id, true)


func set_theme_mode(mode: String) -> void:
	var norm := "light" if mode.strip_edges().to_lower() == "light" else "dark"
	if norm == _theme_mode:
		return
	_theme_mode = norm
	_shell_theme.set_mode(_theme_mode)
	if _openui_view != null:
		_openui_view.theme_mode = _theme_mode
	_apply_shell_theme()
	_refresh_inspector()


func set_inspector_visible(show_drawer: bool) -> void:
	_inspector_visible = show_drawer
	if _inspector_panel != null:
		_inspector_panel.visible = _inspector_visible
	if _inspector_divider != null:
		_inspector_divider.visible = _inspector_visible
	_style_topbar_buttons()
	if _inspector_visible:
		_refresh_inspector()


func trigger_red_alert_instant() -> void:
	_set_red_alert(true, true)


func trigger_burn_the_chat_instant() -> void:
	_trigger_burn_the_chat(true)


func unlock_golden_hull_instant() -> void:
	_trigger_konami_golden_hull()


func spawn_demo_drone(callsign: String, chassis: String, paint: String, modules: Array = []) -> void:
	_vp_call("spawn_drone", [callsign, chassis, paint, modules])
	_drones_launched += 1
	_ship_query_dirty = true


func step_viewport_demo_time(seconds: float) -> void:
	_vp_call("step_demo_time", [seconds])


func set_sector_instant(sector_name: String) -> void:
	var norm := sector_name.strip_edges().to_lower()
	if SECTOR_NAMES.has(norm):
		_sector = norm
		_vp_call("set_sector_palette", [_sector])
		_ship_query_dirty = true


# ─── Viewport Dynamic Bridge ─────────────────────────────────────────────────

func _vp_call(method_name: String, args: Array = []) -> Variant:
	if _viewport != null and is_instance_valid(_viewport) and _viewport.has_method(method_name):
		return _viewport.callv(method_name, args)
	return null


func _sync_viewport_from_state() -> void:
	_vp_call("set_thrust", [_thrust])
	_vp_call("set_systems", [_shields, _auto_laser, _cloak, _disco])
	_vp_call("set_red_alert", [_red_alert])
	_vp_call("set_golden_hull", [_golden_hull])
	_vp_call("set_sector_palette", [_sector])
	_vp_call("set_easter_egg_count", [_easter_eggs.size(), 4])


# ─── Host Data & Tool Implementations ────────────────────────────────────────

func _seed_missions() -> void:
	_missions = [
		{
			"id": "M-01",
			"mission": "Solaris Ore Sweep",
			"target": "Solaris Prime",
			"reward": "120 Cr",
			"status": "Active",
		},
		{
			"id": "M-02",
			"mission": "Titan Ice Core",
			"target": "Titan Belt",
			"reward": "180 Cr",
			"status": "Active",
		},
		{
			"id": "M-03",
			"mission": "Kepler Aether Tap",
			"target": "Kepler Ring",
			"reward": "240 Cr",
			"status": "Queued",
		},
		{
			"id": "M-04",
			"mission": "Relay Calibration",
			"target": "Nebula 9",
			"reward": "95 Cr",
			"status": "Done",
		},
	]


func _setup_openui_runtime() -> void:
	_sse_client = OpenUISSEClient.new()
	_sse_client.name = "OpenUISSEClient"
	_sse_client.connect_timeout_sec = 5.0
	_sse_client.chunk_received.connect(_on_sse_chunk_received)
	_sse_client.stream_completed.connect(_on_sse_stream_completed)
	_sse_client.stream_error.connect(_on_sse_stream_error)
	_sse_client.state_changed.connect(_on_sse_state_changed)
	add_child(_sse_client)

	var lib: OpenUILibrary = _Consoles.build_game_library()
	_openui_view.theme_mode = _theme_mode
	_openui_view.set_library(lib)

	var qm: OpenUIQueryManager = _openui_view.get_query_manager()
	if qm != null:
		qm.record_tool_calls = true

	_openui_view.register_tool("get_ship_state", _tool_get_ship_state)
	_openui_view.register_tool("get_missions", _tool_get_missions)
	_openui_view.register_tool("dispatch_drone", _tool_dispatch_drone)
	_openui_view.register_tool("repair_hull", _tool_repair_hull)
	_openui_view.register_tool("overclock_core", _tool_overclock_core)

	_openui_view.action_triggered.connect(_on_openui_action_triggered)
	_openui_view.errors_changed.connect(_on_openui_errors_changed)
	_openui_view.state_changed.connect(_on_openui_state_changed)
	_openui_view.stream_finished.connect(_on_openui_stream_finished)
	_openui_view.tree_updated.connect(_on_openui_tree_updated)


func _get_radar_contacts() -> Array:
	var raw: Variant = _vp_call("get_radar_points", [])
	var out: Array = []
	if typeof(raw) == TYPE_ARRAY:
		for item in (raw as Array):
			if typeof(item) == TYPE_DICTIONARY:
				var d: Dictionary = item
				out.append({
					"x": float(d.get("x", 50.0)),
					"y": float(d.get("y", 50.0)),
					"z": float(d.get("z", 10.0)),
				})
	if out.is_empty():
		out = [
			{ "x": 24, "y": 68, "z": 12 },
			{ "x": 62, "y": 34, "z": 16 },
			{ "x": 81, "y": 72, "z": 10 },
			{ "x": 40, "y": 22, "z": 8 },
		]
	return out


func _tool_get_ship_state(_args: Dictionary) -> Dictionary:
	var cargo_labels: Array = []
	var cargo_values: Array = []
	for k in _cargo:
		cargo_labels.append(str(k))
		cargo_values.append(int(_cargo[k]))

	return {
		"credits": _credits,
		"creditsDelta": _credits_delta,
		"hull": "%d%%" % _hull,
		"hullDelta": _hull_delta,
		"thrust": int(round(_thrust)),
		"sector": str(SECTOR_NAMES.get(_sector, "Solaris Prime")),
		"coreEfficiency": _core_efficiency,
		"coreTemp": _core_temp,
		"coreStatus": _core_status,
		"dronesActive": _drones_launched,
		"oreMined": _ore_mined,
		"easterEggsFound": _easter_eggs.size(),
		"easterEggsTotal": 4,
		"shieldHistory": _shield_history.duplicate(),
		"cargoLabels": cargo_labels,
		"cargoValues": cargo_values,
		"radar": _get_radar_contacts(),
	}


func _tool_get_missions(_args: Dictionary) -> Dictionary:
	var rows: Array = []
	var active_cnt := 0
	var done_cnt := 0
	for m in _missions:
		rows.append(m.duplicate())
		var st := str(m.get("status", "Active"))
		if st == "Done":
			done_cnt += 1
		else:
			active_cnt += 1
	return {
		"rows": rows,
		"activeCount": active_cnt,
		"completedCount": done_cnt,
	}


func _tool_dispatch_drone(_args: Dictionary) -> Dictionary:
	var paints: Array[String] = ["cobalt", "ember", "emerald", "gold"]
	var paint: String = paints[_drone_serial % paints.size()]
	var callsign := "ORION-%d" % _drone_serial
	_drone_serial += 1
	_drones_launched += 1

	_vp_call("spawn_drone", [callsign, "miner", paint, ["laser", "magnet"]])

	var sector_label := str(SECTOR_NAMES.get(_sector, "Solaris Prime"))
	_missions.push_front({
		"id": "M-%02d" % (_missions.size() + 1),
		"mission": "%s Mining Run" % callsign,
		"target": sector_label,
		"reward": "90 Cr",
		"status": "Active",
	})
	if _missions.size() > 6:
		_missions.resize(6)

	_set_toast("DRONE", "brand", "Dispatched %s (%s) into %s" % [callsign, paint.capitalize(), sector_label])
	_inspector_dirty = true
	return {
		"callsign": callsign,
		"message": "Dispatched %s into %s" % [callsign, sector_label],
	}


func _tool_repair_hull(_args: Dictionary) -> Dictionary:
	var cost := 40
	if _hull >= 100:
		_vp_call("trigger_hull_repair_fx", [])
		_hull_delta = "100% Optimal"
		_set_toast("REPAIR", "success", "Hull already at 100% — shields refreshed")
		return { "hull": _hull, "credits": _credits, "message": "Hull at 100%" }

	if _credits >= cost:
		_credits -= cost
		_credits_delta = "-%d Cr" % cost
		_hull = mini(100, _hull + 25)
		_hull_delta = "+25% Repaired"
		_set_toast("REPAIR", "success", "Nanobots restored hull to %d%% (-%d Cr)" % [_hull, cost])
	else:
		_hull = mini(100, _hull + 15)
		_hull_delta = "Emergency Patch"
		_set_toast("REPAIR", "info", "Emergency patch restored hull to %d%%" % _hull)

	_vp_call("trigger_hull_repair_fx", [])
	_inspector_dirty = true
	return {
		"hull": _hull,
		"credits": _credits,
		"message": "Hull integrity at %d%%" % _hull,
	}


func _tool_overclock_core(_args: Dictionary) -> Dictionary:
	if _core_status == "overclocked":
		_core_efficiency = 88
		_core_temp = "412 K"
		_core_status = "nominal"
		_set_toast("CORE", "info", "Warp Core Mk.IV returned to nominal (88% · 412 K)")
	else:
		_core_efficiency = 118
		_core_temp = "594 K"
		_core_status = "overclocked"
		_thrust = maxf(_thrust, 90.0)
		_vp_call("set_thrust", [_thrust])
		_set_toast("CORE", "warning", "Warp Core Mk.IV OVERCLOCKED (118% · 594 K)!")

	_inspector_dirty = true
	return {
		"coreEfficiency": _core_efficiency,
		"coreTemp": _core_temp,
		"coreStatus": _core_status,
		"message": "Core status: %s" % _core_status,
	}


func _flush_dirty_queries() -> void:
	if _openui_view == null:
		return
	var qm: OpenUIQueryManager = _openui_view.get_query_manager()
	if qm == null:
		return
	var ids: Array = []
	if _ship_query_dirty and qm.has_query("ship"):
		ids.append("ship")
	if _missions_query_dirty and qm.has_query("missions_q"):
		ids.append("missions_q")
	_ship_query_dirty = false
	_missions_query_dirty = false
	if not ids.is_empty():
		_query_refresh_timer = 0.35
		qm.invalidate(ids)


# ─── UI Construction (1280×800 Crisp Split Layout) ───────────────────────────

func _build_ui() -> void:
	_bg_rect = ColorRect.new()
	_bg_rect.name = "GameBackground"
	_bg_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_bg_rect)

	var root_hbox := HBoxContainer.new()
	root_hbox.name = "SplitRoot"
	root_hbox.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root_hbox.add_theme_constant_override("separation", 0)
	add_child(root_hbox)

	# ── Left Pane (~52%): Live 2D Starfield & Starship Viewport ──
	var vp_host := Control.new()
	vp_host.name = "ViewportHost"
	vp_host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vp_host.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vp_host.size_flags_stretch_ratio = 1.08
	vp_host.clip_contents = true
	root_hbox.add_child(vp_host)

	_mount_orbital_viewport(vp_host)

	# Hairline split divider
	_split_divider = ColorRect.new()
	_split_divider.custom_minimum_size = Vector2(1, 0)
	_split_divider.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root_hbox.add_child(_split_divider)

	# ── Right Pane (~48%): Compact OpenUI Cockpit Console ──
	var right_vb := VBoxContainer.new()
	right_vb.name = "ConsolePane"
	right_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_vb.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_vb.size_flags_stretch_ratio = 1.0
	right_vb.add_theme_constant_override("separation", 0)
	root_hbox.add_child(right_vb)

	_build_top_console_bar(right_vb)
	_build_console_stage(right_vb)
	_build_inspector_drawer(right_vb)
	_build_toast_strip(right_vb)
	_build_command_bar(right_vb)


func _mount_orbital_viewport(host: Control) -> void:
	if ResourceLoader.exists(VIEWPORT_SCRIPT_PATH):
		var res: Resource = load(VIEWPORT_SCRIPT_PATH)
		if res is Script:
			var inst: Variant = (res as Script).new()
			if inst is Control:
				_viewport = inst as Control
				_viewport.name = "OpenUIOrbitalViewport"
				_viewport.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
				_viewport.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				_viewport.size_flags_vertical = Control.SIZE_EXPAND_FILL
				host.add_child(_viewport)
				if _viewport.has_signal("asteroid_mined"):
					_viewport.connect("asteroid_mined", _on_viewport_asteroid_mined)
				if _viewport.has_signal("drone_returned"):
					_viewport.connect("drone_returned", _on_viewport_drone_returned)
				if _viewport.has_signal("easter_egg_found"):
					_viewport.connect("easter_egg_found", _on_viewport_easter_egg_found)
				return

	# Clean fallback placeholder if orbital_viewport.gd isn't present yet
	var placeholder := ColorRect.new()
	placeholder.name = "ViewportPlaceholder"
	placeholder.color = Color(0.03, 0.05, 0.1, 1.0)
	placeholder.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	host.add_child(placeholder)

	var lbl := Label.new()
	lbl.text = "ORBITAL // ZERO\n2D Viewport Standing By"
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	placeholder.add_child(lbl)
	_viewport = placeholder


func _build_top_console_bar(parent: Control) -> void:
	_topbar_panel = PanelContainer.new()
	_topbar_panel.name = "TopConsoleBar"
	_topbar_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(_topbar_panel)

	var hb := HBoxContainer.new()
	hb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_theme_constant_override("separation", 4)
	_topbar_panel.add_child(hb)

	var tabs := [
		{ "id": "bridge", "label": "Bridge", "tip": "Bridge Telemetry, Power & Radar" },
		{ "id": "missions", "label": "Missions", "tip": "Orbital Operations, Warp Core & Sector Jumps" },
		{ "id": "fabricator", "label": "Fabricator", "tip": "Drone Fabricator Form (Craft 2D Drones)" },
		{ "id": "widgets", "label": "Widgets", "tip": "Native Godot 4 Component Atlas" },
	]
	for t in tabs:
		var cid := str(t["id"])
		var btn := Button.new()
		btn.text = str(t["label"])
		btn.tooltip_text = str(t["tip"])
		btn.custom_minimum_size = Vector2(0, 28)
		btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		var captured_id := cid
		btn.pressed.connect(func() -> void:
			_load_console(captured_id, false)
		)
		hb.add_child(btn)
		_console_buttons[cid] = btn

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_child(spacer)

	_red_alert_btn = Button.new()
	_red_alert_btn.text = "⚡ Alert"
	_red_alert_btn.tooltip_text = "Red Alert — merges a 3-line OpenUI edit patch live in place"
	_red_alert_btn.custom_minimum_size = Vector2(0, 28)
	_red_alert_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_red_alert_btn.pressed.connect(func() -> void:
		_trigger_red_alert(false)
	)
	hb.add_child(_red_alert_btn)

	_transport_btn = Button.new()
	_transport_btn.text = "Offline"
	_transport_btn.tooltip_text = "Toggle OpenUI Gateway (Gemini 4 Neon) / Offline Mock SSE"
	_transport_btn.custom_minimum_size = Vector2(0, 28)
	_transport_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_transport_btn.pressed.connect(_on_toggle_transport)
	hb.add_child(_transport_btn)

	_theme_btn = Button.new()
	_theme_btn.text = "☀"
	_theme_btn.tooltip_text = "Switch Dark / Light Theme"
	_theme_btn.custom_minimum_size = Vector2(28, 28)
	_theme_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_theme_btn.pressed.connect(_on_toggle_theme)
	hb.add_child(_theme_btn)

	_inspector_btn = Button.new()
	_inspector_btn.text = "</>"
	_inspector_btn.tooltip_text = "Toggle OpenUI Source & $state Inspector"
	_inspector_btn.custom_minimum_size = Vector2(32, 28)
	_inspector_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_inspector_btn.pressed.connect(func() -> void:
		set_inspector_visible(not _inspector_visible)
	)
	hb.add_child(_inspector_btn)

	_hub_btn = Button.new()
	_hub_btn.text = "Hub"
	_hub_btn.tooltip_text = "Open Classic OpenUI Demo Hub (examples/chat_demo)"
	_hub_btn.custom_minimum_size = Vector2(0, 28)
	_hub_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_hub_btn.pressed.connect(_on_open_demo_hub)
	hb.add_child(_hub_btn)


func _build_console_stage(parent: Control) -> void:
	_content_scroll = ScrollContainer.new()
	_content_scroll.name = "ConsoleScroll"
	_content_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_content_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	parent.add_child(_content_scroll)

	var margin := MarginContainer.new()
	margin.name = "ConsoleMargin"
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	margin.add_theme_constant_override("margin_left", 14)
	margin.add_theme_constant_override("margin_right", 14)
	margin.add_theme_constant_override("margin_top", 12)
	margin.add_theme_constant_override("margin_bottom", 14)
	_content_scroll.add_child(margin)

	_openui_view = OpenUIView.new()
	_openui_view.name = "OpenUIView"
	_openui_view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_openui_view.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	margin.add_child(_openui_view)


func _build_inspector_drawer(parent: Control) -> void:
	_inspector_divider = ColorRect.new()
	_inspector_divider.custom_minimum_size = Vector2(0, 1)
	_inspector_divider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_inspector_divider.visible = false
	parent.add_child(_inspector_divider)

	_inspector_panel = PanelContainer.new()
	_inspector_panel.name = "InspectorDrawer"
	_inspector_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_inspector_panel.custom_minimum_size = Vector2(0, 190)
	_inspector_panel.visible = false
	parent.add_child(_inspector_panel)

	var vb := VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_theme_constant_override("separation", 6)
	_inspector_panel.add_child(vb)

	var hdr := HBoxContainer.new()
	hdr.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr.add_theme_constant_override("separation", 8)
	vb.add_child(hdr)

	_inspector_title_lbl = Label.new()
	_inspector_title_lbl.text = "OPENUI INSPECTOR"
	hdr.add_child(_inspector_title_lbl)

	_inspector_meta_lbl = Label.new()
	_inspector_meta_lbl.text = "0 lines · 0 errors"
	_inspector_meta_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr.add_child(_inspector_meta_lbl)

	_inspector_close_btn = Button.new()
	_inspector_close_btn.text = "✕"
	_inspector_close_btn.custom_minimum_size = Vector2(24, 24)
	_inspector_close_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_inspector_close_btn.pressed.connect(func() -> void:
		set_inspector_visible(false)
	)
	hdr.add_child(_inspector_close_btn)

	var split := HBoxContainer.new()
	split.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.add_theme_constant_override("separation", 8)
	vb.add_child(split)

	_inspector_source_edit = TextEdit.new()
	_inspector_source_edit.editable = false
	_inspector_source_edit.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_inspector_source_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_inspector_source_edit.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_inspector_source_edit.size_flags_stretch_ratio = 1.4
	split.add_child(_inspector_source_edit)

	_inspector_state_edit = TextEdit.new()
	_inspector_state_edit.editable = false
	_inspector_state_edit.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_inspector_state_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_inspector_state_edit.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_inspector_state_edit.size_flags_stretch_ratio = 1.0
	split.add_child(_inspector_state_edit)


func _build_toast_strip(parent: Control) -> void:
	_toast_panel = PanelContainer.new()
	_toast_panel.name = "StatusStrip"
	_toast_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(_toast_panel)

	var hb := HBoxContainer.new()
	hb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_theme_constant_override("separation", 8)
	_toast_panel.add_child(hb)

	_toast_badge = PanelContainer.new()
	_toast_badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hb.add_child(_toast_badge)

	_toast_badge_lbl = Label.new()
	_toast_badge_lbl.text = _toast_kind
	_toast_badge.add_child(_toast_badge_lbl)

	_toast_text_lbl = Label.new()
	_toast_text_lbl.text = _toast_summary
	_toast_text_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_toast_text_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	hb.add_child(_toast_text_lbl)

	_status_pill = PanelContainer.new()
	_status_pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hb.add_child(_status_pill)

	_status_pill_lbl = Label.new()
	_status_pill_lbl.text = "✓ 0 err"
	_status_pill.add_child(_status_pill_lbl)


func _build_command_bar(parent: Control) -> void:
	_composer_panel = PanelContainer.new()
	_composer_panel.name = "AuraCommandBar"
	_composer_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(_composer_panel)

	var hb := HBoxContainer.new()
	hb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_theme_constant_override("separation", 8)
	_composer_panel.add_child(hb)

	_prompt_input = LineEdit.new()
	_prompt_input.name = "AuraPromptInput"
	_prompt_input.placeholder_text = 'Ask AURA (Gemini 4 Neon) — try "warp calculator", "burn the chat", or "42"...'
	_prompt_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_prompt_input.custom_minimum_size = Vector2(0, 34)
	_prompt_input.text_submitted.connect(_on_command_submitted)
	hb.add_child(_prompt_input)

	_send_btn = Button.new()
	_send_btn.name = "AuraSendButton"
	_send_btn.text = "Send ➤"
	_send_btn.custom_minimum_size = Vector2(78, 34)
	_send_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_send_btn.pressed.connect(_on_send_or_cancel_pressed)
	hb.add_child(_send_btn)


# ─── Live Dark / Light Shell Theming ─────────────────────────────────────────

func _apply_shell_theme() -> void:
	var t: OpenUITheme = _shell_theme
	theme = t.build_godot_theme()

	if _bg_rect != null:
		_bg_rect.color = t.bg()
	if _split_divider != null:
		_split_divider.color = t.border()
	if _inspector_divider != null:
		_inspector_divider.color = t.border()

	# Top Console Bar
	var top_sb := StyleBoxFlat.new()
	OpenUITheme.apply_crisp_corners(top_sb, OpenUITheme.RADIUS_NONE, 0)
	top_sb.bg_color = t.surface()
	top_sb.border_color = t.border()
	top_sb.border_width_bottom = 1
	top_sb.content_margin_left = 10
	top_sb.content_margin_right = 10
	top_sb.content_margin_top = 7
	top_sb.content_margin_bottom = 7
	_topbar_panel.add_theme_stylebox_override("panel", top_sb)

	_style_topbar_buttons()

	# Inspector Drawer
	var insp_sb := StyleBoxFlat.new()
	OpenUITheme.apply_crisp_corners(insp_sb, OpenUITheme.RADIUS_NONE, 0)
	insp_sb.bg_color = t.surface_sunk()
	insp_sb.content_margin_left = 12
	insp_sb.content_margin_right = 12
	insp_sb.content_margin_top = 8
	insp_sb.content_margin_bottom = 8
	_inspector_panel.add_theme_stylebox_override("panel", insp_sb)

	_inspector_title_lbl.add_theme_color_override("font_color", t.text_primary())
	_inspector_title_lbl.add_theme_font_override("font", _H.bold_font())
	_inspector_title_lbl.add_theme_font_size_override("font_size", 11)
	_inspector_meta_lbl.add_theme_color_override("font_color", t.text_secondary())
	_inspector_meta_lbl.add_theme_font_size_override("font_size", 10)
	_H.apply_button_style(_inspector_close_btn, t, "tertiary", false, "extra-small", OpenUITheme.RADIUS_S)

	for te in [_inspector_source_edit, _inspector_state_edit]:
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
		te.add_theme_font_size_override("font_size", 10)

	# Toast strip
	var toast_sb := StyleBoxFlat.new()
	OpenUITheme.apply_crisp_corners(toast_sb, OpenUITheme.RADIUS_NONE, 0)
	toast_sb.bg_color = t.surface_sunk()
	toast_sb.border_color = t.border()
	toast_sb.border_width_top = 1
	toast_sb.content_margin_left = 12
	toast_sb.content_margin_right = 12
	toast_sb.content_margin_top = 5
	toast_sb.content_margin_bottom = 5
	_toast_panel.add_theme_stylebox_override("panel", toast_sb)

	# Command bar
	var comp_sb := StyleBoxFlat.new()
	OpenUITheme.apply_crisp_corners(comp_sb, OpenUITheme.RADIUS_NONE, 0)
	comp_sb.bg_color = t.surface()
	comp_sb.border_color = t.border()
	comp_sb.border_width_top = 1
	comp_sb.content_margin_left = 12
	comp_sb.content_margin_right = 12
	comp_sb.content_margin_top = 8
	comp_sb.content_margin_bottom = 8
	_composer_panel.add_theme_stylebox_override("panel", comp_sb)

	_H.apply_input_style(_prompt_input, t, false, OpenUITheme.RADIUS_L)
	_prompt_input.add_theme_font_size_override("font_size", OpenUITheme.FONT_XS)
	_H.apply_button_style(_send_btn, t, "primary", false, "small", OpenUITheme.RADIUS_L)

	_update_toast_ui()
	_update_status_pill()


func _style_topbar_buttons() -> void:
	if _shell_theme == null:
		return
	var t: OpenUITheme = _shell_theme

	for cid in _console_buttons:
		var btn: Button = _console_buttons[cid]
		var is_active := (str(cid) == _active_console_id)
		_H.apply_button_style(btn, t, "primary" if is_active else "tertiary", false, "extra-small", OpenUITheme.RADIUS_M)
		btn.add_theme_font_size_override("font_size", 11)
		if is_active:
			btn.add_theme_font_override("font", _H.bold_font())
		else:
			btn.remove_theme_font_override("font")

	# Red Alert button (destructive highlight when armed; click again to stand down)
	_red_alert_btn.text = "⚡ Alert!" if _red_alert else "⚡ Alert"
	_red_alert_btn.tooltip_text = (
		"Stand down Red Alert — restores nominal Bridge telemetry in place"
		if _red_alert
		else "Red Alert — merges a 3-line OpenUI edit patch live in place"
	)
	_H.apply_button_style(_red_alert_btn, t, "primary" if _red_alert else "secondary", true, "extra-small", OpenUITheme.RADIUS_M)
	_red_alert_btn.add_theme_font_size_override("font_size", 11)

	# Gateway / Offline toggle pill
	if _transport_mode == "gateway":
		_transport_btn.text = "⚡ Neon"
		_transport_btn.tooltip_text = "OpenUI Gateway Active (%s) — click to switch to Offline Mock SSE" % _gateway_model
		var sb := t.make_tag("success", OpenUITheme.RADIUS_M)
		sb.content_margin_left = 8
		sb.content_margin_right = 8
		sb.content_margin_top = 3
		sb.content_margin_bottom = 3
		_transport_btn.add_theme_stylebox_override("normal", sb)
		_transport_btn.add_theme_stylebox_override("hover", sb)
		_transport_btn.add_theme_stylebox_override("pressed", sb)
		_transport_btn.add_theme_stylebox_override("focus", t.make_button("secondary", "focus", false, OpenUITheme.RADIUS_M))
		_transport_btn.add_theme_color_override("font_color", t.semantic_text("success"))
		_transport_btn.add_theme_color_override("font_hover_color", t.semantic_text("success"))
		_transport_btn.add_theme_font_override("font", _H.bold_font())
	else:
		_transport_btn.text = "Offline"
		_transport_btn.tooltip_text = "Offline Mock SSE — click to switch to OpenUI Gateway (%s)" % GATEWAY_CHAT_URL
		_H.apply_button_style(_transport_btn, t, "secondary", false, "extra-small", OpenUITheme.RADIUS_M)
		_transport_btn.remove_theme_font_override("font")
	_transport_btn.add_theme_font_size_override("font_size", 11)

	_theme_btn.text = "☀" if _theme_mode == "dark" else "☾"
	_H.apply_button_style(_theme_btn, t, "secondary", false, "extra-small", OpenUITheme.RADIUS_M)
	_theme_btn.add_theme_font_size_override("font_size", 12)

	_H.apply_button_style(_inspector_btn, t, "primary" if _inspector_visible else "secondary", false, "extra-small", OpenUITheme.RADIUS_M)
	_inspector_btn.add_theme_font_size_override("font_size", 10)

	_H.apply_button_style(_hub_btn, t, "tertiary", false, "extra-small", OpenUITheme.RADIUS_M)
	_hub_btn.add_theme_font_size_override("font_size", 11)


# ─── Console Loading, Streaming & Patching ───────────────────────────────────

func _load_console(console_id: String, instant: bool = false) -> void:
	if _sse_client != null and _sse_client.is_active():
		_sse_client.cancel()

	var info: Dictionary = _Consoles.get_console(console_id)
	_active_console_id = str(info["id"])
	_last_stream_error = ""
	_pending_gateway_prompt = ""
	_chunk_count = 0

	if _active_console_id != "bridge" and _red_alert:
		_red_alert = false
		_vp_call("set_red_alert", [false])

	_style_topbar_buttons()
	_openui_view.reset()
	if _content_scroll != null:
		_content_scroll.scroll_vertical = 0

	# Preserve live ship thrust & systems when mounting Bridge
	if _active_console_id == "bridge":
		_openui_view.set_initial_state({
			"$thrust": int(round(_thrust)),
			"$systems": {
				"shields": _shields,
				"auto_laser": _auto_laser,
				"cloak": _cloak,
				"disco": _disco,
			},
		})

	var code: String = str(info["code"])
	if instant:
		_is_streaming_ui = false
		_send_btn.text = "Send ➤"
		_openui_view.set_source(code, false)
		_update_status_pill()
		_inspector_dirty = true
		if _inspector_visible:
			_refresh_inspector()
		return

	_start_mock_stream(code, str(info["title"]))


func _start_mock_stream(code: String, label: String) -> void:
	_is_streaming_ui = true
	_chunk_count = 0
	_last_stream_error = ""
	_send_btn.text = "Stop"
	_set_toast("STREAM", "brand", "Streaming %s console..." % label)
	_update_status_pill()
	_sse_client.start_mock_stream(code, 42, 0.010)


func _trigger_red_alert(instant: bool = false) -> void:
	_set_red_alert(not _red_alert, instant)


func _set_red_alert(enabled: bool, instant: bool = false) -> void:
	if _sse_client != null and _sse_client.is_active():
		_sse_client.cancel()
		_openui_view.finish_stream()
		_is_streaming_ui = false
		_send_btn.text = "Send ➤"

	if enabled:
		# Ensure Bridge is mounted before merging the 3-line Red Alert edit patch
		if _active_console_id != "bridge":
			_load_console("bridge", true)

		_red_alert = true
		_shields = true
		_vp_call("set_red_alert", [true])
		_vp_call("set_systems", [_shields, _auto_laser, _cloak, _disco])

		# Merge 3-line patch IN PLACE — $thrust and $systems survive untouched!
		_openui_view.apply_edit_patch(_Consoles.RED_ALERT_PATCH)
		_style_topbar_buttons()
		_set_toast("PATCH", "danger", "RED ALERT! 3-line apply_edit_patch() merged in place ($thrust preserved)")
	else:
		_red_alert = false
		_vp_call("set_red_alert", [false])
		if _active_console_id == "bridge":
			_openui_view.apply_edit_patch(_Consoles.BRIDGE_NOMINAL_PATCH)
		_style_topbar_buttons()
		_set_toast("NOMINAL", "success", "Red Alert cleared — nominal Bridge telemetry restored ($thrust preserved)")

	_update_status_pill()
	_inspector_dirty = true
	if instant and _inspector_visible:
		_refresh_inspector()


# ─── Easter Eggs ─────────────────────────────────────────────────────────────

func _unlock_easter_egg(egg_id: String, title: String, bonus_credits: int) -> void:
	var is_new := not _easter_eggs.has(egg_id)
	if is_new:
		_easter_eggs[egg_id] = true
		if bonus_credits > 0:
			_credits += bonus_credits
			_credits_delta = "+%d Cr Egg" % bonus_credits
	_vp_call("set_easter_egg_count", [_easter_eggs.size(), 4])
	_ship_query_dirty = true
	var prefix := "EGG %d/4" % _easter_eggs.size()
	if is_new:
		_set_toast(prefix, "purple", "Unlocked: %s (+%d Cr)" % [title, bonus_credits])
	else:
		_set_toast(prefix, "purple", "%s active! (%d/4 eggs)" % [title, _easter_eggs.size()])


func _trigger_disco_easter_egg() -> void:
	_disco = true
	_vp_call("set_systems", [_shields, _auto_laser, _cloak, true])
	if _active_console_id == "bridge" and _openui_view != null and _openui_view.session != null:
		_openui_view.session.write_state_var("$systems", {
			"shields": _shields,
			"auto_laser": _auto_laser,
			"cloak": _cloak,
			"disco": true,
		}, false)
	_unlock_easter_egg("disco", "Disco Warp Party", 75)


func _trigger_konami_golden_hull() -> void:
	_golden_hull = true
	_vp_call("set_golden_hull", [true])
	_unlock_easter_egg("konami_42", "Answer 42 · Golden Hull", 420)


func _trigger_burn_the_chat(instant: bool = false) -> void:
	_suppress_burn_egg_callback = true
	_vp_call("trigger_burn_the_chat", [])
	_suppress_burn_egg_callback = false
	_unlock_easter_egg("burn_chat", "Chat Burned!", 100)
	_load_console("burn_chat", instant)


# ─── OpenUI Gateway Probe & AURA Command Bar ─────────────────────────────────

func _probe_gateway_health() -> void:
	if DisplayServer.get_name().to_lower() == "headless":
		return
	_health_http = HTTPRequest.new()
	_health_http.name = "GatewayHealthProbe"
	_health_http.timeout = 1.5
	_health_http.request_completed.connect(_on_gateway_health_completed)
	add_child(_health_http)
	var err := _health_http.request(GATEWAY_HEALTH_URL)
	if err != OK:
		_cleanup_health_http()


func _on_gateway_health_completed(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	_cleanup_health_http()
	if result != HTTPRequest.RESULT_SUCCESS or response_code != 200:
		return
	var parsed: Variant = JSON.parse_string(body.get_string_from_utf8())
	if typeof(parsed) != TYPE_DICTIONARY:
		return
	var d: Dictionary = parsed
	var mode := str(d.get("mode", "mock")).strip_edges().to_lower()
	if mode == "gateway" or mode == "openai":
		_gateway_available = true
		var srv_model := str(d.get("model", "")).strip_edges()
		_gateway_model = GATEWAY_MODEL if srv_model.is_empty() else srv_model
		_transport_mode = "gateway"
		_style_topbar_buttons()
		_set_toast("GATEWAY", "success", "Connected · OpenUI Gateway (%s)" % GATEWAY_MODEL)


func _cleanup_health_http() -> void:
	if _health_http != null and is_instance_valid(_health_http):
		_health_http.queue_free()
	_health_http = null


func _build_aura_system_hint() -> String:
	var sector_name := str(SECTOR_NAMES.get(_sector, "Solaris Prime"))
	return (
		"You are AURA, onboard AI of starship SS OPENUI-04 in ORBITAL // ZERO (Godot 4).\n"
		+ "Live Telemetry: Credits=%d Cr, Hull=%d%%, Thrust=%d%%, Sector=%s, Shields=%s, AutoLaser=%s, Cloak=%s, Disco=%s, Drones=%d, EasterEggs=%d/4.\n" % [
			_credits,
			_hull,
			int(round(_thrust)),
			sector_name,
			str(_shields),
			str(_auto_laser),
			str(_cloak),
			str(_disco),
			_drones_launched,
			_easter_eggs.size(),
		]
		+ "Design Rules: ZERO textual clutter. Short crisp sci-fi HUD labels only (no paragraphs!). "
		+ "Prefer Metric rows, BarChart/AreaChart/PieChart/LineChart, interactive Slider/SwitchGroup, compact Table, and action Buttons. "
		+ "Always include a secondary Button(\"Back to Bridge\", @ToAssistant(\"nav_bridge\"), \"secondary\", \"normal\", \"small\")."
	)


func _on_send_or_cancel_pressed() -> void:
	if _sse_client != null and _sse_client.is_active():
		_sse_client.cancel()
		_openui_view.finish_stream()
		_is_streaming_ui = false
		_pending_gateway_prompt = ""
		_send_btn.text = "Send ➤"
		_set_toast("STOP", "warning", "Stream stopped after %d chunks" % _chunk_count)
		_update_status_pill()
		return
	_on_command_submitted(_prompt_input.text)


func _on_command_submitted(raw_text: String) -> void:
	var prompt_text := raw_text.strip_edges()
	if prompt_text.is_empty():
		return
	_prompt_input.text = ""

	var lower := prompt_text.to_lower()
	# Built-in fun game commands & Easter eggs work immediately in both Gateway & Offline modes!
	if lower.contains("burn the chat") or lower == "burn":
		_trigger_burn_the_chat(false)
		return
	if lower == "42":
		_trigger_konami_golden_hull()
		return
	if lower == "disco":
		_trigger_disco_easter_egg()
		return
	if lower == "red alert" or lower == "alert":
		_trigger_red_alert(false)
		return

	_submit_aura_prompt(prompt_text)


func _submit_aura_prompt(prompt_text: String) -> void:
	if _sse_client != null and _sse_client.is_active():
		_sse_client.cancel()

	_last_stream_error = ""
	_chunk_count = 0

	if _transport_mode == "gateway":
		_pending_gateway_prompt = prompt_text
		_active_console_id = "aura"
		_style_topbar_buttons()
		_openui_view.reset()
		if _content_scroll != null:
			_content_scroll.scroll_vertical = 0
		_is_streaming_ui = true
		_send_btn.text = "Stop"
		_set_toast("AURA", "brand", "Streaming %s → \"%s\"" % [GATEWAY_MODEL, prompt_text])
		_update_status_pill()
		_sse_client.start_post(GATEWAY_CHAT_URL, {
			"messages": [{ "role": "user", "content": prompt_text }],
			"prompt": prompt_text,
			"model": GATEWAY_MODEL,
			"systemHint": _build_aura_system_hint(),
		})
	else:
		_run_offline_aura_prompt(prompt_text)


func _run_offline_aura_prompt(prompt_text: String) -> void:
	var matched: Dictionary = _Consoles.match_offline_prompt(prompt_text)
	_active_console_id = str(matched["id"])
	_style_topbar_buttons()
	_openui_view.reset()
	if _content_scroll != null:
		_content_scroll.scroll_vertical = 0
	if _active_console_id == "bridge":
		_openui_view.set_initial_state({
			"$thrust": int(round(_thrust)),
			"$systems": {
				"shields": _shields,
				"auto_laser": _auto_laser,
				"cloak": _cloak,
				"disco": _disco,
			},
		})
	_start_mock_stream(str(matched["code"]), str(matched["title"]))


# ─── Signal Handlers (Viewport, OpenUIView, SSE, Controls) ───────────────────

func _on_viewport_asteroid_mined(credits_earned: int, ore_type: String) -> void:
	_credits += credits_earned
	_credits_delta = "+%d Cr" % credits_earned
	_ore_mined += 1

	var key := "Titanium"
	var lo := ore_type.strip_edges().to_lower()
	if lo.contains("cobalt"):
		key = "Cobalt"
	elif lo.contains("aether") or lo.contains("plasma") or lo.contains("crystal"):
		key = "Aether"
	elif lo.contains("relic") or lo.contains("gold"):
		key = "Relics"
	_cargo[key] = int(_cargo.get(key, 10)) + 2

	_ship_query_dirty = true
	_set_toast("MINED", "success", "+%d Cr · %s ore collected (%d t)" % [credits_earned, ore_type, _ore_mined])


func _on_viewport_drone_returned(callsign: String, credits_earned: int) -> void:
	_credits += credits_earned
	_credits_delta = "+%d Cr Drone" % credits_earned
	for m in _missions:
		if str(m.get("mission", "")).contains(callsign):
			m["status"] = "Done"
			break
	_ship_query_dirty = true
	_missions_query_dirty = true
	_set_toast("DRONE", "success", "%s returned with +%d Cr haul!" % [callsign, credits_earned])


func _on_viewport_easter_egg_found(egg_id: String, title: String, bonus_credits: int) -> void:
	if _suppress_burn_egg_callback and egg_id == "burn_chat":
		return
	_unlock_easter_egg(egg_id, title, bonus_credits)
	if egg_id == "burn_chat":
		_load_console("burn_chat", false)


func _on_openui_state_changed(snapshot: Dictionary) -> void:
	_inspector_dirty = true

	# Live two-way binding: $thrust -> Starship engines
	if snapshot.has("$thrust"):
		var next_thrust := _extract_number(snapshot["$thrust"], _thrust)
		next_thrust = clampf(next_thrust, 0.0, 100.0)
		if not is_equal_approx(next_thrust, _thrust):
			_thrust = next_thrust
			_vp_call("set_thrust", [_thrust])

	# Live two-way binding: $systems -> Shields / Auto-Laser / Cloak / Disco!
	if snapshot.has("$systems") and typeof(snapshot["$systems"]) == TYPE_DICTIONARY:
		var sys: Dictionary = snapshot["$systems"]
		var next_shields := bool(sys.get("shields", _shields))
		var next_laser := bool(sys.get("auto_laser", _auto_laser))
		var next_cloak := bool(sys.get("cloak", _cloak))
		var next_disco := bool(sys.get("disco", _disco))
		var changed := (
			next_shields != _shields
			or next_laser != _auto_laser
			or next_cloak != _cloak
			or next_disco != _disco
		)
		if changed:
			var disco_just_enabled := next_disco and not _disco
			_shields = next_shields
			_auto_laser = next_laser
			_cloak = next_cloak
			_disco = next_disco
			_vp_call("set_systems", [_shields, _auto_laser, _cloak, _disco])
			if disco_just_enabled:
				_unlock_easter_egg("disco", "Disco Warp Party", 75)


func _on_openui_action_triggered(event: Dictionary) -> void:
	_inspector_dirty = true
	var ev_type := str(event.get("type", "action"))
	if ev_type == "open_url":
		var url := str((event.get("params", {}) as Dictionary).get("url", ""))
		_set_toast("LINK", "info", "Open URL: %s" % url)
		return

	var msg := str(event.get("humanFriendlyMessage", "")).strip_edges()
	var params: Dictionary = event.get("params", {}) if typeof(event.get("params", null)) == TYPE_DICTIONARY else {}
	var ctx_val: Variant = params.get("context", null)

	if msg == "launch_drone":
		_handle_fabricator_launch(event)
		return
	if msg == "red_alert_patch":
		_trigger_red_alert(false)
		return
	if msg == "nav_bridge":
		_load_console("bridge", false)
		return
	if msg == "nav_fabricator":
		_load_console("fabricator", false)
		return

	if typeof(ctx_val) == TYPE_DICTIONARY and (ctx_val as Dictionary).has("sector"):
		var next_sec := str((ctx_val as Dictionary)["sector"]).strip_edges().to_lower()
		if SECTOR_NAMES.has(next_sec):
			_sector = next_sec
			_vp_call("set_sector_palette", [_sector])
			_ship_query_dirty = true
			_set_toast("SECTOR", "info", "Warped to %s" % str(SECTOR_NAMES[_sector]))
			return

	if not msg.is_empty():
		_submit_aura_prompt(msg)


func _handle_fabricator_launch(event: Dictionary) -> void:
	var store_snap: Dictionary = {}
	if _openui_view != null and _openui_view.get_store() != null:
		store_snap = _openui_view.get_store().get_snapshot()
	var fs: Dictionary = event.get("formState", {}) if typeof(event.get("formState", null)) == TYPE_DICTIONARY else {}

	var callsign := _pick_form_str(store_snap, fs, "$callsign", "callsign", "NOVA-7").strip_edges().to_upper()
	if callsign.is_empty():
		callsign = "NOVA-7"
	var chassis := _pick_form_str(store_snap, fs, "$chassis", "chassis", "miner").strip_edges().to_lower()
	var paint := _pick_form_str(store_snap, fs, "$paint", "paint", "cobalt").strip_edges().to_lower()
	var modules := _pick_form_array(store_snap, fs, "$modules", "modules", ["laser"])

	var cost := 50
	if _credits >= cost:
		_credits -= cost
		_credits_delta = "-%d Cr Craft" % cost
	else:
		_credits_delta = "Orbital Grant"

	_drones_launched += 1
	_vp_call("spawn_drone", [callsign, chassis, paint, modules])

	_missions.push_front({
		"id": "D-%02d" % _drones_launched,
		"mission": "%s (%s)" % [callsign, chassis.capitalize()],
		"target": str(SECTOR_NAMES.get(_sector, "Solaris Prime")),
		"reward": "110 Cr",
		"status": "Active",
	})
	if _missions.size() > 6:
		_missions.resize(6)

	_ship_query_dirty = true
	_missions_query_dirty = true
	_set_toast("LAUNCHED", "success", "Drone %s (%s %s) deployed into orbit!" % [callsign, paint.capitalize(), chassis.capitalize()])


func _pick_form_str(store_snap: Dictionary, form_state: Dictionary, dollar_key: String, field_key: String, fallback: String) -> String:
	if store_snap.has(dollar_key) and store_snap[dollar_key] != null:
		return str(OpenUIStore.unwrap_field_value(store_snap[dollar_key]))
	if form_state.has("fabricator") and typeof(form_state["fabricator"]) == TYPE_DICTIONARY:
		var fab: Dictionary = form_state["fabricator"]
		if fab.has(field_key):
			return str(OpenUIStore.unwrap_field_value(fab[field_key]))
	if form_state.has(dollar_key) and form_state[dollar_key] != null:
		return str(OpenUIStore.unwrap_field_value(form_state[dollar_key]))
	return fallback


func _pick_form_array(store_snap: Dictionary, form_state: Dictionary, dollar_key: String, field_key: String, fallback: Array) -> Array:
	var val: Variant = null
	if store_snap.has(dollar_key):
		val = OpenUIStore.unwrap_field_value(store_snap[dollar_key])
	elif form_state.has("fabricator") and typeof(form_state["fabricator"]) == TYPE_DICTIONARY:
		var fab: Dictionary = form_state["fabricator"]
		if fab.has(field_key):
			val = OpenUIStore.unwrap_field_value(fab[field_key])
	elif form_state.has(dollar_key):
		val = OpenUIStore.unwrap_field_value(form_state[dollar_key])
	if typeof(val) == TYPE_ARRAY:
		return (val as Array).duplicate()
	return fallback.duplicate()


func _extract_number(v: Variant, fallback: float) -> float:
	var t := typeof(v)
	if t == TYPE_INT or t == TYPE_FLOAT:
		return float(v)
	if t == TYPE_ARRAY and not (v as Array).is_empty():
		return _extract_number((v as Array)[0], fallback)
	if t == TYPE_STRING and (v as String).is_valid_float():
		return (v as String).to_float()
	return fallback


func _on_toggle_transport() -> void:
	_transport_mode = "gateway" if _transport_mode == "offline" else "offline"
	_style_topbar_buttons()
	if _transport_mode == "gateway":
		_set_toast("GATEWAY", "success", "Gateway mode ON (%s) — ask AURA below!" % GATEWAY_MODEL)
	else:
		_set_toast("OFFLINE", "info", "Offline Mock SSE mode ON — zero network required")


func _on_toggle_theme() -> void:
	set_theme_mode("light" if _theme_mode == "dark" else "dark")


func _on_open_demo_hub() -> void:
	if ResourceLoader.exists(DEMO_HUB_SCENE_PATH):
		get_tree().change_scene_to_file(DEMO_HUB_SCENE_PATH)


func _on_sse_state_changed(st: String) -> void:
	if st == OpenUISSEClient.STATE_CONNECTING:
		_is_streaming_ui = true
		_send_btn.text = "Stop"
		_update_status_pill()


func _on_sse_chunk_received(delta: String) -> void:
	_chunk_count += 1
	_is_streaming_ui = true
	_openui_view.append_chunk(delta)
	_update_status_pill()
	_inspector_dirty = true


func _on_sse_stream_completed(_full_text: String) -> void:
	_is_streaming_ui = false
	_pending_gateway_prompt = ""
	_send_btn.text = "Send ➤"
	_openui_view.finish_stream()
	_update_status_pill()
	_inspector_dirty = true
	if _inspector_visible:
		_refresh_inspector()


func _on_sse_stream_error(code: String, message: String, _error_type: String) -> void:
	_is_streaming_ui = false
	_send_btn.text = "Send ➤"
	var fallback_prompt := _pending_gateway_prompt
	_pending_gateway_prompt = ""
	_last_stream_error = "%s: %s" % [code, message]

	if _transport_mode == "gateway" and not fallback_prompt.is_empty():
		_transport_mode = "offline"
		_style_topbar_buttons()
		_set_toast("FALLBACK", "warning", "Gateway unreachable (%s) — switched to Offline AURA" % code)
		_run_offline_aura_prompt(fallback_prompt)
		return

	_openui_view.finish_stream()
	_update_status_pill()
	_set_toast("SSE ERR", "danger", "%s — %s" % [code, message])


func _on_openui_errors_changed(_errors: Array) -> void:
	_update_status_pill()
	_inspector_dirty = true


func _on_openui_stream_finished(_pr: OpenUITypes.ParseResult) -> void:
	_is_streaming_ui = false
	_send_btn.text = "Send ➤"
	_update_status_pill()
	_inspector_dirty = true


func _on_openui_tree_updated() -> void:
	_inspector_dirty = true


# ─── Toast, Status Pill & Inspector Refresh ──────────────────────────────────

func _set_toast(kind: String, variant: String, summary: String) -> void:
	_toast_kind = kind
	_toast_variant = variant
	_toast_summary = summary
	_update_toast_ui()


func _update_toast_ui() -> void:
	if _toast_badge == null or _toast_badge_lbl == null or _toast_text_lbl == null:
		return
	var t: OpenUITheme = _shell_theme
	_toast_badge.add_theme_stylebox_override("panel", t.make_tag(_toast_variant, OpenUITheme.RADIUS_PILL))
	_toast_badge_lbl.text = _toast_kind
	_toast_badge_lbl.add_theme_color_override("font_color", t.semantic_text(_toast_variant))
	_toast_badge_lbl.add_theme_font_override("font", _H.bold_font())
	_toast_badge_lbl.add_theme_font_size_override("font_size", 10)
	_toast_text_lbl.text = _toast_summary
	_toast_text_lbl.add_theme_color_override("font_color", t.text_primary())
	_toast_text_lbl.add_theme_font_size_override("font_size", 11)


func _update_status_pill() -> void:
	if _status_pill == null or _status_pill_lbl == null:
		return
	var t: OpenUITheme = _shell_theme
	var txt := ""
	var variant := "neutral"

	if _is_streaming_ui:
		txt = "● %d chunks" % _chunk_count
		variant = "brand"
	else:
		var errs: Array = _openui_view.get_errors() if _openui_view != null else []
		if errs.is_empty():
			txt = "✓ 0 err"
			variant = "success"
		else:
			txt = "⚠ %d err" % errs.size()
			variant = "danger"

	_status_pill.add_theme_stylebox_override("panel", t.make_tag(variant, OpenUITheme.RADIUS_PILL))
	_status_pill_lbl.text = txt
	_status_pill_lbl.add_theme_color_override("font_color", t.semantic_text(variant))
	_status_pill_lbl.add_theme_font_override("font", _H.bold_font())
	_status_pill_lbl.add_theme_font_size_override("font_size", 10)


func _refresh_inspector() -> void:
	if _openui_view == null or _openui_view.session == null:
		return
	var sess: OpenUISession = _openui_view.session
	var code: String = sess.get_current_code()
	if _inspector_source_edit.text != code:
		_inspector_source_edit.text = code
	var snap: Dictionary = sess.store.get_snapshot() if sess.store != null else {}
	var state_json := JSON.stringify(snap, "  ")
	if _inspector_state_edit.text != state_json:
		_inspector_state_edit.text = state_json
	var lines := 0 if code.strip_edges().is_empty() else code.split("\n").size()
	var errs := _openui_view.get_errors().size()
	var qm: OpenUIQueryManager = sess.query_manager
	var calls := qm.get_tool_calls().size() if qm != null else 0
	_inspector_meta_lbl.text = "%d lines · %d tool calls · %d errors" % [lines, calls, errs]
