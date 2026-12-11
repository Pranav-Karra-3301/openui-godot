@tool
class_name OpenUIPreviewDock
extends PanelContainer

## Live Godot Editor bottom-panel preview dock for OpenUI Lang 1.0/1.1.
## Provides a syntax-highlighted OpenUI Lang editor, preset switcher, live chunk-by-chunk
## stream replay, in-place sample patcher, Dark/Light theme toggle, structured diagnostics
## inspector (code, statementId, message, hint), live $state JSON view, and embedded OpenUIView.

signal preset_selected(preset_name: String)
signal render_completed(errors: Array)
signal replay_finished()
signal diagnostics_updated(diagnostics: Array)

const _STD_LIB_SCRIPT: Script = preload("res://addons/openui/components/standard_library.gd")
const _VIEW_SCRIPT: Script = preload("res://addons/openui/runtime/openui_view.gd")

const _PRESETS: Array = [
	{
		"name": "Analytics",
		"code": """root = Stack([hdr, kpis, chartCard, tableCard], "column", "m")
hdr = CardHeader("Live Telemetry Overview", "Native Godot 4 OpenUI Preview")
kpis = Stack([m1, m2, m3], "row", "m")
m1 = Metric("Active Players", "14,820", "+18.4%", "up")
m2 = Metric("P95 Frame Time", "1.4 ms", "-11%", "up")
m3 = Metric("Error Rate", "0.02%", "-0.01%", "up")
chartCard = Card([CardHeader("Throughput by Quarter", "Requests per second"), barChart])
barChart = BarChart(["Q1", "Q2", "Q3", "Q4"], [Series("API", [140, 210, 290, 365]), Series("Realtime", [95, 130, 185, 250])], "grouped", "Quarter", "RPS", 200)
tableCard = Card([CardHeader("Edge Regions"), regionTable])
regionTable = Table([Col("Region", ["US-East", "EU-West", "AP-South"]), Col("Latency (ms)", [18, 31, 46], "number"), Col("Status", ["Healthy", "Healthy", "Warm"])])""",
		"patch": """root = Stack([hdr, patchBanner, kpis, chartCard, tableCard], "column", "m")
hdr = CardHeader("Live Telemetry Overview (Patched)", "In-place statement patch applied with zero flicker")
patchBanner = Callout("success", "Live Patch Applied", "Updated KPI metrics and header in place while preserving mounted controls.")
m1 = Metric("Active Players", "16,240", "+24.1%", "up")
m2 = Metric("P95 Frame Time", "1.1 ms", "-21%", "up")""",
	},
	{
		"name": "Form",
		"code": """$name = "Ada Lovelace"
$email = "ada@openui.dev"
$role = "engineer"
$priority = 75
$launchDate = "2026-06-15"
root = Stack([hdr, formCard, liveCard], "column", "m")
hdr = CardHeader("Interactive Form & Reactive $state", "Edit fields below to watch $state JSON update live")
formCard = Card([feedbackForm])
feedbackForm = Form("profile", formButtons, [fName, fEmail, fRole, fPriority, fDate])
fName = FormControl("Full Name", nameInput, "Bound to $name")
nameInput = Input("name", "Enter full name", "text", {required: true, minLength: 2}, $name)
fEmail = FormControl("Email", emailInput, "Validated email address")
emailInput = Input("email", "you@domain.com", "email", {required: true, email: true}, $email)
fRole = FormControl("Role", roleSelect)
roleSelect = Select("role", [SelectItem("engineer", "Engineer"), SelectItem("designer", "Designer"), SelectItem("producer", "Producer")], "Choose role", {required: true}, $role)
fPriority = FormControl("Priority Score", prioritySlider)
prioritySlider = Slider("priority", "continuous", 0, 100, 5, 75, "Score", null, $priority)
fDate = FormControl("Target Date", datePicker)
datePicker = DatePicker("launchDate", "single", null, $launchDate)
formButtons = Buttons([submitBtn, resetBtn])
submitBtn = Button("Submit Form", @ToAssistant("Submitted for " + $name + " (" + $role + ")"), "primary")
resetBtn = Button("Reset Defaults", @Reset($name, $email, $role, $priority, $launchDate), "secondary")
liveCard = Card([CardHeader("Reactive Summary"), TextContent("Applicant: **" + $name + "** | Role: `" + $role + "` | Priority: **" + $priority + "** | Target: " + $launchDate)], "sunk")""",
		"patch": """root = Stack([hdr, patchNote, formCard, liveCard], "column", "m")
patchNote = Callout("info", "Form Patched In-Place", "Typed field values and reactive $state bindings are preserved across patches.")""",
	},
	{
		"name": "Charts",
		"code": """root = Stack([hdr, topRow, bottomRow], "column", "m")
hdr = CardHeader("Native Godot Chart Gallery", "Procedural 2D charts rendered with OpenUI CVD-safe palettes")
topRow = Stack([lineCard, pieCard], "row", "m")
lineCard = Card([CardHeader("Monthly Revenue", "Smooth trend comparison"), lineChart])
lineChart = LineChart(["Jan", "Feb", "Mar", "Apr", "May", "Jun"], [Series("Subscriptions", [42, 55, 61, 78, 92, 114]), Series("Usage", [18, 24, 29, 36, 48, 63])], "natural", "Month", "$k", 200)
pieCard = Card([CardHeader("Traffic Mix", "Donut breakdown"), pieChart])
pieChart = PieChart([Slice("Direct", 44), Slice("Organic", 31), Slice("Partner", 16), Slice("Referral", 9)], "donut", "donut", "circular", 200)
bottomRow = Stack([areaCard, scatterCard], "row", "m")
areaCard = Card([CardHeader("Cumulative Downloads"), areaChart])
areaChart = AreaChart(["W1", "W2", "W3", "W4"], [Series("Desktop", [120, 260, 440, 690]), Series("Mobile", [80, 190, 350, 580])], "linear", "Week", "Installs", 180)
scatterCard = Card([CardHeader("Latency vs Throughput"), scatterChart])
scatterChart = ScatterChart([ScatterSeries("Cluster A", [Point(10, 82, 4), Point(25, 96, 6), Point(42, 118, 8)]), ScatterSeries("Cluster B", [Point(14, 65, 3), Point(32, 74, 5), Point(55, 92, 7)])], "Concurrency", "RPS", 180)""",
		"patch": """lineChart = LineChart(["Jan", "Feb", "Mar", "Apr", "May", "Jun"], [Series("Subscriptions", [48, 62, 74, 96, 118, 145]), Series("Usage", [22, 31, 40, 52, 68, 88])], "natural", "Month", "$k", 200)
pieChart = PieChart([Slice("Direct", 52), Slice("Organic", 28), Slice("Partner", 13), Slice("Referral", 7)], "donut", "donut", "circular", 200)""",
	},
	{
		"name": "Cards & Edit",
		"code": """$env = "staging"
root = Stack([hdr, statusBanner, detailsCard, tabsCard], "column", "m")
hdr = CardHeader("Deployment Workspace", "Use Apply Sample Patch or buttons below to test live edits")
statusBanner = Callout("info", "Environment: " + $env, "Switch environments reactively or apply an in-place patch.")
detailsCard = Card([CardHeader("Release Metadata"), tagsRow, metaList, envButtons])
tagsRow = TagBlock([Tag("openui-godot", null, "sm", "info"), Tag("v1.0", null, "sm", "success"), Tag("Pure GDScript", null, "sm", "purple")])
metaList = EntityList([{left: "Target", right: "Godot 4.7"}, {left: "Renderer", right: "Native Control Reconciler"}, {left: "Dependencies", right: "0 external plugins", rightVariant: "number"}])
envButtons = Buttons([btnStaging, btnProd])
btnStaging = Button("Use Staging", @Set($env, "staging"), "secondary")
btnProd = Button("Promote to Prod", @Set($env, "production"), "primary")
tabsCard = Card([docTabs])
docTabs = Tabs([TabItem("snippet", "Quick Snippet", [CodeBlock("gdscript", "var view := OpenUIView.new()\\nview.set_library(OpenUIStandardLibrary.create())\\nview.set_source(code)")]), TabItem("notes", "Patch Notes", [TextContent("Click **Apply Sample Patch** in the toolbar to merge updated statements into the mounted tree.")])])""",
		"patch": """statusBanner = Callout("success", "Patched Release Ready (" + $env + ")", "Merged via apply_edit_patch() — Tabs selection and $env state preserved!")
tagsRow = TagBlock([Tag("openui-godot", null, "sm", "info"), Tag("Patched Live", null, "sm", "success"), Tag("Zero Flicker", null, "sm", "purple")])""",
	},
]

var _built: bool = false
var _theme_mode: String = "dark"
var _theme_tokens: OpenUITheme = null
var _mono_font: SystemFont = null

var _root_vbox: VBoxContainer = null
var _toolbar: HBoxContainer = null
var _title_lbl: Label = null
var _preset_select: OptionButton = null
var _render_btn: Button = null
var _replay_btn: Button = null
var _patch_btn: Button = null
var _theme_btn: Button = null
var _status_pill: PanelContainer = null
var _status_lbl: Label = null

var _split: HSplitContainer = null
var _left_pane: VBoxContainer = null
var _code_edit: CodeEdit = null
var _inspector_toggle_btn: Button = null
var _inspector_tabs: TabContainer = null
var _diagnostics_scroll: ScrollContainer = null
var _diagnostics_vbox: VBoxContainer = null
var _state_json_edit: TextEdit = null

var _preview_frame: PanelContainer = null
var _preview_scroll: ScrollContainer = null
var _preview_margin: MarginContainer = null
var _preview_view: Control = null

var _replaying: bool = false
var _replay_source: String = ""
var _replay_pos: int = 0
var _replay_chunk_size: int = 28
var _replay_interval: float = 0.025
var _replay_accum: float = 0.0
var _inspector_open: bool = true

var _last_diagnostics: Array = []
var _last_state_json: String = "{}"
var _last_action_summary: String = ""


func _init() -> void:
	custom_minimum_size = Vector2(0, 320)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL


func _ready() -> void:
	_ensure_built()


func _exit_tree() -> void:
	_replaying = false


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		_replaying = false
		_disconnect_view_signals()


func _ensure_built() -> void:
	if _built:
		return
	_built = true

	_theme_tokens = OpenUITheme.new(_theme_mode)
	_mono_font = SystemFont.new()
	_mono_font.font_names = PackedStringArray([
		"JetBrains Mono",
		"Fira Code",
		"SF Mono",
		"Menlo",
		"Consolas",
		"Liberation Mono",
		"monospace",
	])

	_root_vbox = VBoxContainer.new()
	_root_vbox.name = "DockRoot"
	_root_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_root_vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_root_vbox.add_theme_constant_override("separation", OpenUITheme.SPACE_S)
	add_child(_root_vbox)

	# ── Toolbar ───────────────────────────────────────────────────────────────
	_toolbar = HBoxContainer.new()
	_toolbar.name = "Toolbar"
	_toolbar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_toolbar.add_theme_constant_override("separation", OpenUITheme.SPACE_S)
	_root_vbox.add_child(_toolbar)

	_title_lbl = Label.new()
	_title_lbl.name = "TitleLabel"
	_title_lbl.text = "OpenUI Preview"
	_title_lbl.add_theme_font_size_override("font_size", OpenUITheme.FONT_SM)
	_toolbar.add_child(_title_lbl)

	_preset_select = OptionButton.new()
	_preset_select.name = "PresetSelect"
	_preset_select.custom_minimum_size = Vector2(138, 30)
	for i in range(_PRESETS.size()):
		var p: Dictionary = _PRESETS[i]
		_preset_select.add_item(str(p["name"]), i)
	_preset_select.item_selected.connect(_on_preset_selected)
	_toolbar.add_child(_preset_select)

	_render_btn = Button.new()
	_render_btn.name = "RenderButton"
	_render_btn.text = "▶ Render"
	_render_btn.tooltip_text = "Parse and render the OpenUI Lang code immediately"
	_render_btn.pressed.connect(render_code)
	_toolbar.add_child(_render_btn)

	_replay_btn = Button.new()
	_replay_btn.name = "ReplayButton"
	_replay_btn.text = "⚡ Replay Stream"
	_replay_btn.tooltip_text = "Stream the OpenUI Lang code chunk-by-chunk live with shimmer placeholders"
	_replay_btn.pressed.connect(_on_replay_pressed)
	_toolbar.add_child(_replay_btn)

	_patch_btn = Button.new()
	_patch_btn.name = "PatchButton"
	_patch_btn.text = "Apply Sample Patch"
	_patch_btn.tooltip_text = "Apply an in-place OpenUI edit patch to the mounted preview"
	_patch_btn.pressed.connect(apply_sample_patch)
	_toolbar.add_child(_patch_btn)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_toolbar.add_child(spacer)

	_theme_btn = Button.new()
	_theme_btn.name = "ThemeToggleButton"
	_theme_btn.text = "☀ Light"
	_theme_btn.tooltip_text = "Toggle Dark / Light OpenUI preview theme"
	_theme_btn.pressed.connect(toggle_theme)
	_toolbar.add_child(_theme_btn)

	_status_pill = PanelContainer.new()
	_status_pill.name = "StatusPill"
	_status_lbl = Label.new()
	_status_lbl.name = "StatusLabel"
	_status_lbl.text = "✓ 0 errors"
	_status_lbl.add_theme_font_size_override("font_size", OpenUITheme.FONT_XS)
	_status_pill.add_child(_status_lbl)
	_toolbar.add_child(_status_pill)

	# ── Split Body ────────────────────────────────────────────────────────────
	_split = HSplitContainer.new()
	_split.name = "SplitBody"
	_split.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_root_vbox.add_child(_split)

	# Left Pane: CodeEdit + Collapsible Inspector Tabs
	_left_pane = VBoxContainer.new()
	_left_pane.name = "EditorPane"
	_left_pane.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_left_pane.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_left_pane.size_flags_stretch_ratio = 0.45
	_left_pane.custom_minimum_size = Vector2(260, 0)
	_left_pane.add_theme_constant_override("separation", OpenUITheme.SPACE_XS)
	_split.add_child(_left_pane)

	_code_edit = CodeEdit.new()
	_code_edit.name = "OpenUICodeEdit"
	_code_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_code_edit.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_code_edit.gutters_draw_line_numbers = true
	_code_edit.auto_brace_completion_enabled = true
	_code_edit.wrap_mode = TextEdit.LINE_WRAPPING_NONE
	_code_edit.scroll_smooth = true
	_code_edit.placeholder_text = 'root = Stack([CardHeader("Hello OpenUI")])'
	_code_edit.add_theme_font_override("font", _mono_font)
	_code_edit.add_theme_font_size_override("font_size", 13)
	_left_pane.add_child(_code_edit)

	_inspector_toggle_btn = Button.new()
	_inspector_toggle_btn.name = "InspectorToggle"
	_inspector_toggle_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_inspector_toggle_btn.text = "▾ Diagnostics & $state"
	_inspector_toggle_btn.pressed.connect(toggle_inspector)
	_left_pane.add_child(_inspector_toggle_btn)

	_inspector_tabs = TabContainer.new()
	_inspector_tabs.name = "InspectorTabs"
	_inspector_tabs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_inspector_tabs.custom_minimum_size = Vector2(0, 124)
	_left_pane.add_child(_inspector_tabs)

	_diagnostics_scroll = ScrollContainer.new()
	_diagnostics_scroll.name = "DiagnosticsTab"
	_diagnostics_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_diagnostics_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_diagnostics_vbox = VBoxContainer.new()
	_diagnostics_vbox.name = "DiagnosticsList"
	_diagnostics_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_diagnostics_vbox.add_theme_constant_override("separation", OpenUITheme.SPACE_2XS)
	_diagnostics_scroll.add_child(_diagnostics_vbox)
	_inspector_tabs.add_child(_diagnostics_scroll)
	_inspector_tabs.set_tab_title(0, "Diagnostics")

	_state_json_edit = TextEdit.new()
	_state_json_edit.name = "StateJsonTab"
	_state_json_edit.editable = false
	_state_json_edit.wrap_mode = TextEdit.LINE_WRAPPING_NONE
	_state_json_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_state_json_edit.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_state_json_edit.add_theme_font_override("font", _mono_font)
	_state_json_edit.add_theme_font_size_override("font_size", OpenUITheme.FONT_XS)
	_state_json_edit.text = "{}"
	_inspector_tabs.add_child(_state_json_edit)
	_inspector_tabs.set_tab_title(1, "$state JSON")

	# Right Pane: ScrollContainer + Live OpenUIView
	_preview_frame = PanelContainer.new()
	_preview_frame.name = "PreviewFrame"
	_preview_frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_preview_frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_preview_frame.size_flags_stretch_ratio = 0.55
	_preview_frame.custom_minimum_size = Vector2(300, 0)
	_split.add_child(_preview_frame)

	_preview_scroll = ScrollContainer.new()
	_preview_scroll.name = "PreviewScroll"
	_preview_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_preview_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_preview_frame.add_child(_preview_scroll)

	_preview_margin = MarginContainer.new()
	_preview_margin.name = "PreviewMargin"
	_preview_margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_preview_margin.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_preview_margin.add_theme_constant_override("margin_left", OpenUITheme.SPACE_ML)
	_preview_margin.add_theme_constant_override("margin_right", OpenUITheme.SPACE_ML)
	_preview_margin.add_theme_constant_override("margin_top", OpenUITheme.SPACE_ML)
	_preview_margin.add_theme_constant_override("margin_bottom", OpenUITheme.SPACE_ML)
	_preview_scroll.add_child(_preview_margin)

	_preview_view = _VIEW_SCRIPT.new() as Control
	_preview_view.name = "LiveOpenUIView"
	_preview_view.set("theme_mode", _theme_mode)
	_preview_view.set("pending_placeholder", "shimmer")
	var std_lib: Variant = _STD_LIB_SCRIPT.call("create")
	if std_lib != null and _preview_view.has_method("set_library"):
		_preview_view.call("set_library", std_lib)
	_preview_margin.add_child(_preview_view)
	_connect_view_signals()

	_apply_chrome_theme()
	select_preset(0)


func _connect_view_signals() -> void:
	if _preview_view == null or not is_instance_valid(_preview_view):
		return
	if _preview_view.has_signal("errors_changed") and not _preview_view.is_connected("errors_changed", _on_view_errors_changed):
		_preview_view.connect("errors_changed", _on_view_errors_changed)
	if _preview_view.has_signal("state_changed") and not _preview_view.is_connected("state_changed", _on_view_state_changed):
		_preview_view.connect("state_changed", _on_view_state_changed)
	if _preview_view.has_signal("stream_finished") and not _preview_view.is_connected("stream_finished", _on_view_stream_finished):
		_preview_view.connect("stream_finished", _on_view_stream_finished)
	if _preview_view.has_signal("action_triggered") and not _preview_view.is_connected("action_triggered", _on_view_action_triggered):
		_preview_view.connect("action_triggered", _on_view_action_triggered)


func _disconnect_view_signals() -> void:
	if _preview_view == null or not is_instance_valid(_preview_view):
		return
	if _preview_view.has_signal("errors_changed") and _preview_view.is_connected("errors_changed", _on_view_errors_changed):
		_preview_view.disconnect("errors_changed", _on_view_errors_changed)
	if _preview_view.has_signal("state_changed") and _preview_view.is_connected("state_changed", _on_view_state_changed):
		_preview_view.disconnect("state_changed", _on_view_state_changed)
	if _preview_view.has_signal("stream_finished") and _preview_view.is_connected("stream_finished", _on_view_stream_finished):
		_preview_view.disconnect("stream_finished", _on_view_stream_finished)
	if _preview_view.has_signal("action_triggered") and _preview_view.is_connected("action_triggered", _on_view_action_triggered):
		_preview_view.disconnect("action_triggered", _on_view_action_triggered)


func _process(delta: float) -> void:
	if not _replaying:
		return
	_replay_accum += delta
	var steps: int = 0
	while _replaying and _replay_accum >= _replay_interval and steps < 8:
		_replay_accum -= _replay_interval
		steps += 1
		step_replay()


# ─── Public API ───────────────────────────────────────────────────────────────

func get_preset_names() -> PackedStringArray:
	var names := PackedStringArray()
	for p in _PRESETS:
		names.append(str((p as Dictionary)["name"]))
	return names


func select_preset(index: int) -> void:
	_ensure_built()
	if _PRESETS.is_empty():
		return
	var clamped: int = clampi(index, 0, _PRESETS.size() - 1)
	if _preset_select != null and _preset_select.selected != clamped:
		_preset_select.select(clamped)
	var preset: Dictionary = _PRESETS[clamped]
	stop_replay(false)
	_last_action_summary = ""
	if _code_edit != null:
		_code_edit.text = str(preset["code"])
	render_code()
	preset_selected.emit(str(preset["name"]))


func select_preset_by_name(preset_name: String) -> bool:
	for i in range(_PRESETS.size()):
		if str((_PRESETS[i] as Dictionary)["name"]).to_lower() == preset_name.strip_edges().to_lower():
			select_preset(i)
			return true
	return false


func set_code(code: String) -> void:
	_ensure_built()
	stop_replay(false)
	if _code_edit != null:
		_code_edit.text = code


func get_code() -> String:
	_ensure_built()
	return _code_edit.text if _code_edit != null else ""


func render_code() -> void:
	_ensure_built()
	stop_replay(false)
	if _preview_view == null:
		return
	var code: String = _code_edit.text if _code_edit != null else ""
	_preview_view.call("set_source", code, false)
	var errs: Array = _preview_view.call("get_errors")
	_refresh_diagnostics(errs)
	_refresh_state_json()
	render_completed.emit(errs)


func start_replay(chunk_size: int = 28, interval_sec: float = 0.025) -> void:
	_ensure_built()
	if _preview_view == null:
		return
	_replay_source = _code_edit.text if _code_edit != null else ""
	_replay_pos = 0
	_replay_chunk_size = maxi(1, chunk_size)
	_replay_interval = maxf(0.004, interval_sec)
	_replay_accum = 0.0
	_replaying = true
	_preview_view.call("reset")
	if _replay_btn != null:
		_replay_btn.text = "⏹ Stop Replay"
	_set_status_streaming()
	if _replay_source.is_empty():
		stop_replay(true)


## Advances live stream replay by one chunk. Returns true while replay is still in progress.
func step_replay() -> bool:
	if not _replaying or _preview_view == null:
		return false
	if _replay_pos < _replay_source.length():
		var piece: String = _replay_source.substr(
			_replay_pos,
			mini(_replay_chunk_size, _replay_source.length() - _replay_pos)
		)
		_replay_pos += piece.length()
		_preview_view.call("append_chunk", piece)
		_preview_view.call("flush_now")
		_refresh_state_json()
		if _replay_pos < _replay_source.length():
			return true

	_replaying = false
	if _replay_btn != null:
		_replay_btn.text = "⚡ Replay Stream"
	_preview_view.call("finish_stream")
	var errs: Array = _preview_view.call("get_errors")
	_refresh_diagnostics(errs)
	_refresh_state_json()
	replay_finished.emit()
	render_completed.emit(errs)
	return false


func stop_replay(finish: bool = false) -> void:
	if not _replaying:
		return
	_replaying = false
	if _replay_btn != null:
		_replay_btn.text = "⚡ Replay Stream"
	if finish and _preview_view != null:
		if _replay_pos < _replay_source.length():
			_preview_view.call("append_chunk", _replay_source.substr(_replay_pos))
			_preview_view.call("flush_now")
		_preview_view.call("finish_stream")
		var errs: Array = _preview_view.call("get_errors")
		_refresh_diagnostics(errs)
		_refresh_state_json()
		replay_finished.emit()
	elif _preview_view != null:
		var errs: Array = _preview_view.call("get_errors")
		_refresh_diagnostics(errs)


func is_replaying() -> bool:
	return _replaying


func apply_sample_patch() -> void:
	_ensure_built()
	if _preview_view == null:
		return
	if _replaying:
		stop_replay(true)
	var idx: int = clampi(_preset_select.selected if _preset_select != null else 0, 0, _PRESETS.size() - 1)
	var patch: String = str((_PRESETS[idx] as Dictionary).get("patch", ""))
	if patch.strip_edges().is_empty():
		return
	_preview_view.call("apply_edit_patch", patch)
	var session_obj: Variant = _preview_view.get("session")
	if session_obj != null and session_obj.has_method("get_current_code") and _code_edit != null:
		_code_edit.text = str(session_obj.call("get_current_code"))
	var errs: Array = _preview_view.call("get_errors")
	_refresh_diagnostics(errs)
	_refresh_state_json()
	render_completed.emit(errs)


func toggle_theme() -> void:
	set_theme_mode("light" if _theme_mode == "dark" else "dark")


func set_theme_mode(mode: String) -> void:
	_ensure_built()
	_theme_mode = "light" if mode.strip_edges().to_lower() == "light" else "dark"
	if _theme_tokens != null:
		_theme_tokens.set_mode(_theme_mode)
	if _preview_view != null:
		_preview_view.set("theme_mode", _theme_mode)
	_apply_chrome_theme()


func toggle_inspector() -> void:
	_ensure_built()
	_inspector_open = not _inspector_open
	if _inspector_tabs != null:
		_inspector_tabs.visible = _inspector_open
	if _inspector_toggle_btn != null:
		_inspector_toggle_btn.text = ("▾ Diagnostics & $state" if _inspector_open else "▸ Diagnostics & $state")


func get_preview_view() -> OpenUIView:
	_ensure_built()
	return _preview_view as OpenUIView


func get_diagnostics() -> Array:
	return _last_diagnostics.duplicate(true)


func get_state_json() -> String:
	return _last_state_json


func get_status_text() -> String:
	return _status_lbl.text if _status_lbl != null else ""


# ─── Signal Handlers & UI Sync ────────────────────────────────────────────────

func _on_preset_selected(index: int) -> void:
	select_preset(index)


func _on_replay_pressed() -> void:
	if _replaying:
		stop_replay(false)
	else:
		start_replay()


func _on_view_errors_changed(errors: Array) -> void:
	_refresh_diagnostics(errors)


func _on_view_state_changed(snapshot: Dictionary) -> void:
	_update_state_json_from_dict(snapshot)


func _on_view_stream_finished(_parse_result: Variant) -> void:
	if _preview_view != null:
		_refresh_diagnostics(_preview_view.call("get_errors"))
		_refresh_state_json()


func _on_view_action_triggered(event: Dictionary) -> void:
	var ev_type: String = str(event.get("type", "action"))
	var msg: String = str(event.get("humanFriendlyMessage", event.get("url", event.get("actionName", ""))))
	_last_action_summary = "Last action [%s]: %s" % [ev_type, msg] if not msg.is_empty() else ("Last action [%s]" % ev_type)
	if _last_diagnostics.is_empty():
		_rebuild_diagnostics_ui()


func _refresh_diagnostics(errors: Array) -> void:
	var structured: Array = []
	for e in errors:
		if e is OpenUITypes.OpenUIError:
			structured.append((e as OpenUITypes.OpenUIError).to_dict())
		elif typeof(e) == TYPE_DICTIONARY:
			structured.append((e as Dictionary).duplicate())
		else:
			structured.append({
				"source": "runtime",
				"code": "error",
				"message": str(e),
			})
	_last_diagnostics = structured
	_rebuild_diagnostics_ui()
	_update_status_pill(structured.size())
	diagnostics_updated.emit(_last_diagnostics.duplicate(true))


func _rebuild_diagnostics_ui() -> void:
	if _diagnostics_vbox == null or not is_instance_valid(_diagnostics_vbox):
		return
	for ch in _diagnostics_vbox.get_children():
		_diagnostics_vbox.remove_child(ch)
		ch.queue_free()

	var t: OpenUITheme = _theme_tokens if _theme_tokens != null else OpenUITheme.dark()

	if _last_diagnostics.is_empty():
		var ok_lbl := Label.new()
		ok_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		ok_lbl.text = "✓ No diagnostics — program parsed and rendered cleanly."
		ok_lbl.add_theme_color_override("font_color", t.semantic_text("success"))
		ok_lbl.add_theme_font_size_override("font_size", OpenUITheme.FONT_XS)
		_diagnostics_vbox.add_child(ok_lbl)
		if not _last_action_summary.is_empty():
			var act_lbl := Label.new()
			act_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			act_lbl.text = _last_action_summary
			act_lbl.add_theme_color_override("font_color", t.text_secondary())
			act_lbl.add_theme_font_size_override("font_size", OpenUITheme.FONT_XS)
			_diagnostics_vbox.add_child(act_lbl)
		return

	for item in _last_diagnostics:
		var d: Dictionary = item
		var code_str: String = str(d.get("code", "error"))
		var stmt_id: String = str(d.get("statementId", ""))
		var msg_str: String = str(d.get("message", ""))
		var hint_str: String = str(d.get("hint", ""))

		var row := PanelContainer.new()
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var row_sb := t.make_callout("danger", OpenUITheme.RADIUS_S)
		row_sb.content_margin_left = OpenUITheme.SPACE_S
		row_sb.content_margin_right = OpenUITheme.SPACE_S
		row_sb.content_margin_top = OpenUITheme.SPACE_XS
		row_sb.content_margin_bottom = OpenUITheme.SPACE_XS
		row.add_theme_stylebox_override("panel", row_sb)

		var row_vb := VBoxContainer.new()
		row_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row_vb.add_theme_constant_override("separation", 2)
		row.add_child(row_vb)

		var header_text: String = "[%s]" % code_str
		if not stmt_id.is_empty():
			header_text += " (%s)" % stmt_id
		header_text += " %s" % msg_str

		var msg_lbl := Label.new()
		msg_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		msg_lbl.text = header_text
		msg_lbl.add_theme_color_override("font_color", t.semantic_text("danger"))
		msg_lbl.add_theme_font_size_override("font_size", OpenUITheme.FONT_XS)
		row_vb.add_child(msg_lbl)

		if not hint_str.is_empty():
			var hint_lbl := Label.new()
			hint_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			hint_lbl.text = "Hint: %s" % hint_str
			hint_lbl.add_theme_color_override("font_color", t.text_secondary())
			hint_lbl.add_theme_font_size_override("font_size", OpenUITheme.FONT_XS)
			row_vb.add_child(hint_lbl)

		_diagnostics_vbox.add_child(row)


func _refresh_state_json() -> void:
	if _preview_view == null:
		_update_state_json_from_dict({})
		return
	var store_obj: Variant = _preview_view.call("get_store")
	if store_obj != null and store_obj.has_method("get_snapshot"):
		var snap: Variant = store_obj.call("get_snapshot")
		if typeof(snap) == TYPE_DICTIONARY:
			_update_state_json_from_dict(snap as Dictionary)
			return
	_update_state_json_from_dict({})


func _update_state_json_from_dict(snapshot: Dictionary) -> void:
	_last_state_json = JSON.stringify(snapshot, "  ")
	if _state_json_edit != null and _state_json_edit.text != _last_state_json:
		_state_json_edit.text = _last_state_json


func _set_status_streaming() -> void:
	if _status_lbl == null or _status_pill == null:
		return
	var t: OpenUITheme = _theme_tokens if _theme_tokens != null else OpenUITheme.dark()
	_status_lbl.text = "⚡ Streaming..."
	_status_lbl.add_theme_color_override("font_color", t.semantic_text("brand"))
	_status_pill.add_theme_stylebox_override("panel", t.make_tag("brand", OpenUITheme.RADIUS_PILL))


func _update_status_pill(error_count: int) -> void:
	if _status_lbl == null or _status_pill == null:
		return
	if _replaying:
		_set_status_streaming()
		return
	var t: OpenUITheme = _theme_tokens if _theme_tokens != null else OpenUITheme.dark()
	if error_count == 0:
		_status_lbl.text = "✓ 0 errors"
		_status_lbl.add_theme_color_override("font_color", t.semantic_text("success"))
		_status_pill.add_theme_stylebox_override("panel", t.make_tag("success", OpenUITheme.RADIUS_PILL))
	else:
		_status_lbl.text = "⚠ 1 error" if error_count == 1 else ("⚠ %d errors" % error_count)
		_status_lbl.add_theme_color_override("font_color", t.semantic_text("danger"))
		_status_pill.add_theme_stylebox_override("panel", t.make_tag("danger", OpenUITheme.RADIUS_PILL))


func _apply_chrome_theme() -> void:
	var t: OpenUITheme = _theme_tokens if _theme_tokens != null else OpenUITheme.dark()

	var outer_sb := t.make_panel("bg", OpenUITheme.RADIUS_NONE, 0)
	outer_sb.content_margin_left = OpenUITheme.SPACE_S
	outer_sb.content_margin_right = OpenUITheme.SPACE_S
	outer_sb.content_margin_top = OpenUITheme.SPACE_S
	outer_sb.content_margin_bottom = OpenUITheme.SPACE_S
	add_theme_stylebox_override("panel", outer_sb)
	theme = t.build_godot_theme()

	if _title_lbl != null:
		_title_lbl.add_theme_color_override("font_color", t.text_brand())
	if _theme_btn != null:
		_theme_btn.text = "☀ Light" if t.is_dark() else "☾ Dark"

	if _render_btn != null:
		_render_btn.add_theme_stylebox_override("normal", t.make_button("primary", "normal", false, OpenUITheme.RADIUS_S))
		_render_btn.add_theme_stylebox_override("hover", t.make_button("primary", "hover", false, OpenUITheme.RADIUS_S))
		_render_btn.add_theme_stylebox_override("pressed", t.make_button("primary", "pressed", false, OpenUITheme.RADIUS_S))
		_render_btn.add_theme_color_override("font_color", t.accent_text())
		_render_btn.add_theme_color_override("font_hover_color", t.accent_text())
		_render_btn.add_theme_color_override("font_pressed_color", t.accent_text())

	for sec_btn in [_replay_btn, _patch_btn, _theme_btn]:
		if sec_btn == null:
			continue
		var b: Button = sec_btn
		b.add_theme_stylebox_override("normal", t.make_button("secondary", "normal", false, OpenUITheme.RADIUS_S))
		b.add_theme_stylebox_override("hover", t.make_button("secondary", "hover", false, OpenUITheme.RADIUS_S))
		b.add_theme_stylebox_override("pressed", t.make_button("secondary", "pressed", false, OpenUITheme.RADIUS_S))
		b.add_theme_color_override("font_color", t.text_primary())

	if _inspector_toggle_btn != null:
		_inspector_toggle_btn.add_theme_stylebox_override("normal", t.make_button("tertiary", "normal", false, OpenUITheme.RADIUS_S))
		_inspector_toggle_btn.add_theme_stylebox_override("hover", t.make_button("tertiary", "hover", false, OpenUITheme.RADIUS_S))
		_inspector_toggle_btn.add_theme_color_override("font_color", t.text_secondary())
		_inspector_toggle_btn.add_theme_font_size_override("font_size", OpenUITheme.FONT_XS)

	if _preview_frame != null:
		var preview_sb := t.make_panel("sunk", OpenUITheme.RADIUS_M, 1)
		preview_sb.content_margin_left = 0
		preview_sb.content_margin_right = 0
		preview_sb.content_margin_top = 0
		preview_sb.content_margin_bottom = 0
		_preview_frame.add_theme_stylebox_override("panel", preview_sb)

	if _code_edit != null:
		_code_edit.syntax_highlighter = _build_code_highlighter(t)

	_update_status_pill(_last_diagnostics.size())
	_rebuild_diagnostics_ui()


func _build_code_highlighter(t: OpenUITheme) -> CodeHighlighter:
	var hl := CodeHighlighter.new()
	var is_d: bool = t.is_dark()
	hl.number_color = Color("#fbbf24") if is_d else Color("#b45309")
	hl.symbol_color = Color("#94a3b8") if is_d else Color("#475569")
	hl.function_color = Color("#60a5fa") if is_d else Color("#1d4ed8")
	hl.member_variable_color = Color("#c084fc") if is_d else Color("#7e22ce")

	var str_col: Color = Color("#4ade80") if is_d else Color("#15803d")
	var comment_col: Color = Color("#64748b") if is_d else Color("#94a3b8")
	var kw_col: Color = Color("#f472b6") if is_d else Color("#be185d")

	hl.add_color_region("\"", "\"", str_col, false)
	hl.add_color_region("'", "'", str_col, false)
	hl.add_color_region("//", "", comment_col, true)
	for kw in ["root", "true", "false", "null", "Query", "Mutation"]:
		hl.add_keyword_color(kw, kw_col)
	return hl
