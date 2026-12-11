extends SceneTree

## Comprehensive Headless Verification Suite for Extra Widgets, Charts,
## OpenUIView Upgrades (Shimmer / custom_theme / begin_edit), and Editor Live Preview Dock.
##
## Run with:
##   godot --headless --path . --script res://tests/run_extra_widgets.gd

var _passed: int = 0
var _failed: int = 0
var _current_errors: Array = []


func _initialize() -> void:
	_run_all.call_deferred()


func _expect(cond: bool, msg: String) -> void:
	if not cond:
		_current_errors.append(msg)


func _run_test(test_name: String, fn: Callable) -> void:
	_current_errors = []
	await fn.call()
	await process_frame
	await process_frame
	if _current_errors.is_empty():
		_passed += 1
		print("PASS  %s" % test_name)
	else:
		_failed += 1
		printerr("FAIL  %s" % test_name)
		for e in _current_errors:
			printerr("  - %s" % str(e))


func _mount_view(lib: OpenUILibrary) -> OpenUIView:
	var view := OpenUIView.new()
	view.position = Vector2.ZERO
	view.size = Vector2(1024, 768)
	view.set_library(lib)
	get_root().add_child(view)
	return view


func _unmount_node(node: Node) -> void:
	if node != null and is_instance_valid(node):
		if node.get_parent() != null:
			node.get_parent().remove_child(node)
		node.free()


func _format_errors(errs: Array) -> String:
	var parts := PackedStringArray()
	for e in errs:
		if e is OpenUITypes.OpenUIError:
			var oe := e as OpenUITypes.OpenUIError
			parts.append("[%s/%s] %s" % [oe.source, oe.code, oe.message])
		else:
			parts.append(str(e))
	return "; ".join(parts)


func _collect_buttons(root_node: Node, out: Array = []) -> Array:
	if root_node == null:
		return out
	if root_node is Button:
		out.append(root_node as Button)
	for ch in root_node.get_children():
		_collect_buttons(ch, out)
	return out


func _collect_line_edits(root_node: Node, out: Array = []) -> Array:
	if root_node == null:
		return out
	if root_node is LineEdit:
		out.append(root_node as LineEdit)
	for ch in root_node.get_children():
		_collect_line_edits(ch, out)
	return out


func _collect_labels(root_node: Node, out: Array = []) -> Array:
	if root_node == null:
		return out
	if root_node is Label:
		out.append(root_node as Label)
	for ch in root_node.get_children():
		_collect_labels(ch, out)
	return out


func _find_button_by_text(root_node: Node, text_match: String) -> Button:
	for b in _collect_buttons(root_node):
		var btn: Button = b
		if btn.text.strip_edges() == text_match:
			return btn
	return null


func _find_button_containing(root_node: Node, needle: String) -> Button:
	for b in _collect_buttons(root_node):
		var btn: Button = b
		if btn.text.contains(needle):
			return btn
	return null


func _find_label_containing(root_node: Node, needle: String) -> Label:
	for l in _collect_labels(root_node):
		var lbl: Label = l
		if lbl.text.contains(needle):
			return lbl
	return null


func _find_button_by_meta(root_node: Node, meta_key: String, expected_val: Variant) -> Button:
	for b in _collect_buttons(root_node):
		var btn: Button = b
		if btn.has_meta(meta_key) and btn.get_meta(meta_key) == expected_val:
			return btn
	return null


func _collect_placeholders(root_node: Node, out: Array = []) -> Array:
	if root_node == null:
		return out
	if root_node is Control and bool((root_node as Control).get_meta("openui_placeholder", false)):
		out.append(root_node as Control)
	for ch in root_node.get_children():
		_collect_placeholders(ch, out)
	return out


func _run_all() -> void:
	await _run_test("standard_library_all_88_components_instantiate_and_patch_dark_light", _test_standard_library_all_components)
	await _run_test("charts_radar_radial_single_stacked_normal_empty_and_extreme", _test_extra_charts_edge_cases)
	await _run_test("date_picker_visual_calendar_popup_single_and_range", _test_date_picker_calendar_popup)
	await _run_test("editable_table_edit_dirty_reset_and_save_action", _test_editable_table_interactions)
	await _run_test("extra_widgets_carousel_section_followup_optioncards_gallery_and_card_blocks", _test_extra_widgets_and_card_blocks)
	await _run_test("openui_view_shimmer_custom_theme_and_streamed_edit_api", _test_openui_view_upgrades)
	await _run_test("editor_preview_dock_headless_replay_and_diagnostics", _test_editor_preview_dock)

	await process_frame
	await process_frame

	print("")
	print("=== OpenUI Extra Widgets & Editor Dock Test Summary ===")
	print("Tests: %d/%d passed (%d failed)" % [_passed, _passed + _failed, _failed])
	quit(0 if _failed == 0 else 1)


# ─── Test 1: All 87+ Standard Library Components Instantiate & Patch ─────────

func _test_standard_library_all_components() -> void:
	var lib: OpenUILibrary = OpenUIStandardLibrary.create()
	_expect(lib != null, "OpenUIStandardLibrary.create() returned null")
	if lib == null:
		return

	var names: Array = lib.get_component_names()
	_expect(lib.root == "Stack", "Expected root == 'Stack', got '%s'" % lib.root)
	_expect(names.size() >= 87, "Expected >= 87 registered components, got %d" % names.size())

	var spec_text: String = lib.to_spec_json()
	var spec_parsed: Variant = JSON.parse_string(spec_text)
	_expect(spec_parsed is Dictionary, "to_spec_json() did not produce valid JSON object")
	if spec_parsed is Dictionary:
		var sd: Dictionary = spec_parsed
		var comps: Dictionary = sd.get("components", {})
		_expect(comps.size() >= 87, "Spec components count expected >= 87, got %d" % comps.size())

	# Instantiate and patch EVERY registered component in both Dark & Light mode
	var host := VBoxContainer.new()
	host.size = Vector2(960, 720)
	get_root().add_child(host)

	var dark_ctx := OpenUIRenderContext.new()
	dark_ctx.theme_tokens = OpenUITheme.dark()
	var light_ctx := OpenUIRenderContext.new()
	light_ctx.theme_tokens = OpenUITheme.light()

	var instantiated_count: int = 0
	for raw_name in names:
		var cname: String = str(raw_name)
		var factory: Variant = lib.get_component_factory(cname)
		var ctrl: Control = null
		if factory is Callable and (factory as Callable).is_valid():
			var produced: Variant = (factory as Callable).call()
			if produced is Control:
				ctrl = produced as Control
		elif factory is PackedScene:
			var inst: Node = (factory as PackedScene).instantiate()
			if inst is Control:
				ctrl = inst as Control
		_expect(ctrl != null, "Factory failed to produce Control for component '%s'" % cname)
		if ctrl == null:
			continue

		host.add_child(ctrl)
		if ctrl.has_method("apply_openui_props"):
			ctrl.call("apply_openui_props", {}, dark_ctx)
			ctrl.call("apply_openui_props", {}, light_ctx)
			ctrl.call("apply_openui_props", {}, dark_ctx)
		_expect(is_instance_valid(ctrl), "Control became invalid after Dark/Light patching: '%s'" % cname)
		host.remove_child(ctrl)
		ctrl.free()
		instantiated_count += 1

	_expect(instantiated_count == names.size(), "Instantiated %d/%d components" % [instantiated_count, names.size()])
	_unmount_node(host)

	# Verify live theme toggling Dark <-> Light via OpenUIView preserves node identity
	var view := _mount_view(lib)
	view.set_source('root = Stack([CardHeader("Theme Check"), Metric("Count", "88", "+29", "up")])', false)
	await process_frame
	_expect(view.get_errors().is_empty(), "Expected 0 errors on theme check, got: %s" % _format_errors(view.get_errors()))
	var root_before: Control = view.find_control_by_statement_id("root")
	view.theme_mode = "light"
	await process_frame
	var root_light: Control = view.find_control_by_statement_id("root")
	view.theme_mode = "dark"
	await process_frame
	var root_dark: Control = view.find_control_by_statement_id("root")
	_expect(root_before != null and root_before == root_light and root_light == root_dark, "Theme toggle replaced mounted root Control")
	_unmount_node(view)


# ─── Test 2: RadarChart, RadialChart, SingleStackedBarChart Edge Cases ───────

func _test_extra_charts_edge_cases() -> void:
	var dark_theme := OpenUITheme.dark()
	var light_theme := OpenUITheme.light()

	var host := VBoxContainer.new()
	host.size = Vector2(800, 600)
	get_root().add_child(host)

	var radar := OpenUIRadarChartWidget.new()
	var radial := OpenUIRadialChartWidget.new()
	var stacked := OpenUISingleStackedBarChartWidget.new()
	host.add_child(radar)
	host.add_child(radial)
	host.add_child(stacked)

	# 1. Normal data (Dark + Light)
	radar.configure(
		["Speed", "Shields", "Range", "Stealth", "Cargo"],
		[
			{ "category": "Interceptor", "values": [95, 50, 72, 88, 30] },
			{ "category": "Cruiser", "values": [55, 92, 84, 40, 86] },
		],
		{ "rings": 5, "height": 260 },
		dark_theme
	)
	radial.configure(["API", "Web", "Mobile", "Worker"], [85, 64, 48, 32], { "height": 240 }, dark_theme)
	stacked.configure(["Compute", "Storage", "Network", "Other"], [46, 28, 18, 8], {}, dark_theme)
	await process_frame
	_expect(is_finite(radar.custom_minimum_size.y) and radar.custom_minimum_size.y > 0.0, "RadarChart normal height invalid")
	_expect(is_finite(radial.custom_minimum_size.y) and radial.custom_minimum_size.y > 0.0, "RadialChart normal height invalid")
	_expect(is_finite(stacked.custom_minimum_size.y) and stacked.custom_minimum_size.y > 0.0, "SingleStackedBarChart normal height invalid")

	# 2. Empty data (Light)
	radar.configure([], [], {}, light_theme)
	radial.configure([], [], {}, light_theme)
	stacked.configure([], [], {}, light_theme)
	await process_frame
	_expect(is_instance_valid(radar) and is_instance_valid(radial) and is_instance_valid(stacked), "Charts failed on empty data")

	# 3. Extreme (±1e308, NAN, INF, -INF, 0) data
	var extreme_vals: Array = [1e308, -1e308, NAN, INF, -INF, 0.0, 1e-308]
	radar.configure(
		["A", "B", "C", "D", "E", "F", "G"],
		[{ "category": "Extreme", "values": extreme_vals }],
		{ "max": 1e308 },
		dark_theme
	)
	radial.configure(["Big", "Neg", "NaN", "Inf", "NInf", "Zero", "Tiny"], extreme_vals, { "max": 1e308 }, dark_theme)
	stacked.configure(["Big", "Neg", "NaN", "Inf", "NInf", "Zero", "Tiny"], extreme_vals, {}, dark_theme)
	await process_frame
	_expect(is_finite(radar.custom_minimum_size.x) and is_finite(radar.custom_minimum_size.y), "RadarChart extreme produced non-finite size")
	_expect(is_finite(radial.custom_minimum_size.x) and is_finite(radial.custom_minimum_size.y), "RadialChart extreme produced non-finite size")
	_expect(is_finite(stacked.custom_minimum_size.x) and is_finite(stacked.custom_minimum_size.y), "SingleStackedBarChart extreme produced non-finite size")

	_unmount_node(host)

	# 4. Full OpenUI Lang parsing & mounting for all 3 charts (plucked arrays & Slice variants)
	var lib: OpenUILibrary = OpenUIStandardLibrary.create()
	var view := _mount_view(lib)
	var code := "\n".join(PackedStringArray([
		'root = Stack([r1, r2, r3, s1, s2], "column", "m")',
		'r1 = RadarChart(["Power", "Speed", "Armor", "Range", "Tech"], [Series("MK-I", [70, 82, 65, 78, 90])], 240)',
		'r2 = RadialChart(["Q1", "Q2", "Q3"], [65, 82, 94], 220)',
		'r3 = RadialChart([Slice("Alpha", 40), Slice("Beta", 60)], null, 220)',
		's1 = SingleStackedBarChart(["Used", "Cached", "Free"], [54, 21, 25])',
		's2 = SingleStackedBarChart([Slice("Active", 72), Slice("Idle", 28)])',
	]))
	view.set_source(code, false)
	await process_frame
	_expect(view.get_errors().is_empty(), "Expected 0 errors rendering extra charts via OpenUIView, got: %s" % _format_errors(view.get_errors()))
	for sid in ["r1", "r2", "r3", "s1", "s2"]:
		_expect(view.find_control_by_statement_id(sid) != null, "Missing mounted chart control '%s'" % sid)
	_unmount_node(view)


# ─── Test 3: DatePicker Visual Calendar Popup (Single & Range) ───────────────

func _test_date_picker_calendar_popup() -> void:
	var lib: OpenUILibrary = OpenUIStandardLibrary.create()
	var view := _mount_view(lib)
	var code := "\n".join(PackedStringArray([
		'$singleDate = "2026-06-10"',
		'$rangeDate = ""',
		'root = Stack([dpSingle, dpRange], "column", "m")',
		'dpSingle = DatePicker("single_d", "single", null, $singleDate)',
		'dpRange = DatePicker("range_d", "range", null, $rangeDate)',
	]))
	view.set_source(code, false)
	await process_frame
	_expect(view.get_errors().is_empty(), "DatePicker program errors: %s" % _format_errors(view.get_errors()))

	var dp_single := view.find_control_by_statement_id("dpSingle") as OpenUIDatePickerComponent
	var dp_range := view.find_control_by_statement_id("dpRange") as OpenUIDatePickerComponent
	_expect(dp_single != null and dp_range != null, "DatePicker controls did not mount")
	if dp_single == null or dp_range == null:
		_unmount_node(view)
		return

	# Single date mode: open popup -> verify weeks -> pick 2026-06-18 -> closes cleanly
	dp_single.open_calendar()
	await process_frame
	var single_popup: PopupPanel = dp_single.get_calendar_popup()
	_expect(single_popup != null and single_popup.visible, "Single DatePicker calendar popup did not open")
	var wk_count: int = dp_single.get_visible_week_count()
	_expect(wk_count >= 4 and wk_count <= 6, "Unexpected visible week count: %d" % wk_count)

	var day_18: Button = _find_button_by_meta(single_popup, "openui_iso_date", "2026-06-18")
	_expect(day_18 != null, "Could not locate day button for 2026-06-18 in calendar popup")
	if day_18 != null:
		day_18.pressed.emit()
		await process_frame
	_expect(str(view.get_store().get_val("$singleDate")) == "2026-06-18", "Expected $singleDate == '2026-06-18', got '%s'" % str(view.get_store().get_val("$singleDate")))
	_expect(not single_popup.visible, "Single DatePicker popup should close after selecting a date")

	# Test month navigation & manual close
	dp_single.open_calendar()
	dp_single.navigate_month(1)
	await process_frame
	var july_btn: Button = _find_button_by_meta(single_popup, "openui_iso_date", "2026-07-04")
	_expect(july_btn != null, "navigate_month(+1) did not advance grid to July 2026")
	dp_single.close_calendar()
	await process_frame
	_expect(not single_popup.visible, "close_calendar() did not hide popup")

	# Range mode: open popup -> click 2026-08-20 then 2026-08-12 (reverse order auto-sorts!) -> closes cleanly
	view.get_store().set_val("$rangeDate", "2026-08-01..2026-08-05", false)
	await process_frame
	dp_range.open_calendar()
	await process_frame
	var range_popup: PopupPanel = dp_range.get_calendar_popup()
	_expect(range_popup != null and range_popup.visible, "Range DatePicker calendar popup did not open")

	var aug_20: Button = _find_button_by_meta(range_popup, "openui_iso_date", "2026-08-20")
	_expect(aug_20 != null, "Could not find 2026-08-20 in range calendar")
	if aug_20 != null:
		aug_20.pressed.emit()
		await process_frame
	_expect(range_popup.visible, "Range popup should remain open after picking first endpoint")

	var aug_12: Button = _find_button_by_meta(range_popup, "openui_iso_date", "2026-08-12")
	_expect(aug_12 != null, "Could not find 2026-08-12 in range calendar")
	if aug_12 != null:
		aug_12.pressed.emit()
		await process_frame
	_expect(str(view.get_store().get_val("$rangeDate")) == "2026-08-12..2026-08-20", "Expected auto-sorted range '2026-08-12..2026-08-20', got '%s'" % str(view.get_store().get_val("$rangeDate")))
	_expect(not range_popup.visible, "Range popup should close after picking second endpoint")

	_unmount_node(view)


# ─── Test 4: EditableTable Edit, Dirty Tracking, Reset & Save Action ─────────

func _test_editable_table_interactions() -> void:
	var lib: OpenUILibrary = OpenUIStandardLibrary.create()
	var view := _mount_view(lib)
	var actions: Array = []
	view.action_triggered.connect(func(ev: Dictionary) -> void: actions.append(ev))

	var code := "\n".join(PackedStringArray([
		'root = Stack([et])',
		'et = EditableTable("inventory", [{type: "text", key: "item", header: "Item"}, {type: "number", key: "qty", header: "Qty"}, {type: "select", key: "status", header: "Status", options: [{value: "ok", label: "OK"}, {value: "low", label: "Low"}]}], [{id: "r1", values: ["Fuel Cell", 12, "ok"]}, {id: "r2", values: ["Hull Plate", 4, "low"]}])',
	]))
	view.set_source(code, false)
	await process_frame
	_expect(view.get_errors().is_empty(), "EditableTable parse/runtime errors: %s" % _format_errors(view.get_errors()))

	var et: Control = view.find_control_by_statement_id("et")
	_expect(et != null, "EditableTable failed to mount")
	if et == null:
		_unmount_node(view)
		return

	var reset_btn: Button = _find_button_by_text(et, "Reset")
	var save_btn: Button = _find_button_by_text(et, "Save Changes")
	var edits: Array = _collect_line_edits(et)
	_expect(reset_btn != null and save_btn != null, "Missing Reset or Save Changes button on EditableTable")
	_expect(edits.size() >= 4, "Expected >= 4 LineEdit cells in EditableTable, got %d" % edits.size())
	if reset_btn == null or save_btn == null or edits.size() < 4:
		_unmount_node(view)
		return

	_expect(reset_btn.disabled and save_btn.disabled, "Reset/Save buttons should start disabled before edits")

	# Edit 2 cells and verify dirty counter
	var cell_item: LineEdit = edits[0]
	var cell_qty: LineEdit = edits[1]
	cell_item.text = "Fusion Core"
	cell_item.text_changed.emit("Fusion Core")
	cell_qty.text = "24"
	cell_qty.text_changed.emit("24")
	await process_frame

	var dirty_lbl: Label = _find_label_containing(et, "2 unsaved changes")
	_expect(dirty_lbl != null, "Expected dirty badge '2 unsaved changes'")
	_expect(not reset_btn.disabled and not save_btn.disabled, "Reset & Save buttons should enable when dirty > 0")

	# Reset reverts edits cleanly
	reset_btn.pressed.emit()
	await process_frame
	_expect(cell_item.text == "Fuel Cell", "Reset did not restore item cell ('%s')" % cell_item.text)
	_expect(cell_qty.text == "12", "Reset did not restore qty cell ('%s')" % cell_qty.text)
	_expect(reset_btn.disabled and save_btn.disabled, "Reset/Save buttons should disable after Reset")

	# Edit again and Save -> fires action_triggered & persists field
	cell_item.text = "Antimatter Core"
	cell_item.text_changed.emit("Antimatter Core")
	await process_frame
	save_btn.pressed.emit()
	await process_frame

	_expect(actions.size() == 1, "Expected 1 action_triggered event on Save Changes, got %d" % actions.size())
	if not actions.is_empty():
		var ev: Dictionary = actions[0]
		_expect(str(ev.get("humanFriendlyMessage", "")) == "Save Changes", "Expected Save Changes action message, got '%s'" % str(ev))

	var saved_lbl: Label = _find_label_containing(et, "Changes saved")
	_expect(saved_lbl != null, "Expected 'Changes saved' status badge after save")
	var stored_rows: Variant = view.session.get_field_value("inventory")
	_expect(typeof(stored_rows) == TYPE_ARRAY and (stored_rows as Array).size() == 2, "Expected persisted inventory rows in store")
	if typeof(stored_rows) == TYPE_ARRAY and not (stored_rows as Array).is_empty():
		var first_row: Dictionary = (stored_rows as Array)[0]
		var first_vals: Array = first_row.get("values", [])
		_expect(not first_vals.is_empty() and str(first_vals[0]) == "Antimatter Core", "Saved store payload missing edited cell")

	_unmount_node(view)


# ─── Test 5: Carousel, SectionBlock, FollowUp, OptionCards, Gallery, 5 Card Blocks ─

func _test_extra_widgets_and_card_blocks() -> void:
	var lib: OpenUILibrary = OpenUIStandardLibrary.create()
	var view := _mount_view(lib)
	var actions: Array = []
	view.action_triggered.connect(func(ev: Dictionary) -> void: actions.append(ev))

	var code := "\n".join(PackedStringArray([
		'$plan = "starter"',
		'root = Stack([car, sec, opts, gal, snip, over, ctxCard, comp, vis, fu], "column", "m")',
		'car = Carousel([[CardHeader("Slide One"), TextContent("First body")], [CardHeader("Slide Two"), TextContent("Second body")]], "card")',
		'sec = SectionBlock([SectionItem("s1", "Overview", [TextContent("Body 1")]), SectionItem("s2", "Details", [TextContent("Body 2")])], true)',
		'opts = OptionCards("plan", "single", [OptionCard("starter", "Starter", "Free tier", Icon("star")), OptionCard("pro", "Pro", "Team features", Icon("check"))], null, "starter", $plan)',
		'gal = ImageGallery([{src: "res://addons/openui/icon.svg", alt: "OpenUI Icon", details: "Primary emblem"}, {src: "res://addons/openui/icon.svg", alt: "Alt Icon", details: "Secondary emblem"}])',
		'snip = SnippetCardBlock([SnippetCardItem("sn1", IconText("check", "success", "m", "Uptime", "Last 30d"), BoldText("number", "99.98%", "+0.02%", "metric"))], "grid", true, @ToAssistant("Snippet clicked"))',
		'over = OverviewCardBlock([OverviewCardItem("ov1", IconText("star", "info", "m", "MRR", "Monthly"), MetricIndicatorInline("$48.2K", "vs last mo", {direction: "up", value: 12.4}))], "grid", true, @ToAssistant("Overview clicked"))',
		'ctxCard = ContextCardBlock([ContextCardItem("cx1", Tag("Release", null, "sm", "success"), "Shipped **88** native Godot widgets.", "gray")], "grid", true, @ToAssistant("Context clicked"))',
		'comp = CompositeCardBlock([CompositeCardItem("cp1", ImageText("res://addons/openui/icon.svg", "Logo", "Pro Plan", "For studios"), [Text("text", "Unlimited streams"), TagBlock(["Godot 4", "GDScript"])], {price: MetricIndicatorWithStrikethrough("$29", "/mo", "$49"), button: Button("Select Pro", @ToAssistant("Select Pro clicked"), "primary")})], "grid", true, @ToAssistant("Composite clicked"))',
		'vis = VisualCardBlock([VisualCardItem(BoldText("text", "Orbital Zero", "Live HUD showcase"), "vs1", "res://addons/openui/icon.svg", Tag("Featured", null, "sm", "info"), "Cover")], "grid", true, @ToAssistant("Visual clicked"))',
		'fu = FollowUpBlock([FollowUpItem("Show breakdown"), FollowUpItem("Export CSV")])',
	]))

	view.set_source(code, false)
	await process_frame
	_expect(view.get_errors().is_empty(), "Extra widgets program errors: %s" % _format_errors(view.get_errors()))

	for sid in ["car", "sec", "opts", "gal", "snip", "over", "ctxCard", "comp", "vis", "fu"]:
		_expect(view.find_control_by_statement_id(sid) != null, "Extra widget '%s' failed to mount" % sid)

	# 1. Carousel prev/next navigation
	var car := view.find_control_by_statement_id("car")
	if car != null:
		var next_btn := car.find_child("NextButton", true, false) as Button
		var prev_btn := car.find_child("PrevButton", true, false) as Button
		var counter := car.find_child("SlideCounter", true, false) as Label
		_expect(next_btn != null and prev_btn != null and counter != null, "Carousel navigation controls missing")
		if next_btn != null and prev_btn != null and counter != null:
			_expect(counter.text == "1 / 2", "Expected initial Carousel counter '1 / 2', got '%s'" % counter.text)
			next_btn.pressed.emit()
			await process_frame
			_expect(counter.text == "2 / 2", "Expected Carousel counter '2 / 2' after Next, got '%s'" % counter.text)
			prev_btn.pressed.emit()
			await process_frame
			_expect(counter.text == "1 / 2", "Expected Carousel counter '1 / 2' after Prev, got '%s'" % counter.text)

	# 2. SectionBlock multi-open toggle
	var sec := view.find_control_by_statement_id("sec")
	if sec != null:
		var sec2_btn := _find_button_containing(sec, "Details")
		_expect(sec2_btn != null, "SectionBlock 'Details' header button not found")
		if sec2_btn != null:
			_expect(sec2_btn.text.begins_with("▸"), "Second SectionItem should start collapsed, got '%s'" % sec2_btn.text)
			sec2_btn.pressed.emit()
			await process_frame
			_expect(sec2_btn.text.begins_with("▾"), "Second SectionItem did not expand on click, got '%s'" % sec2_btn.text)

	# 3. OptionCards single selection updates reactive $plan
	var opts := view.find_control_by_statement_id("opts")
	if opts != null:
		var opt_grid := opts.find_child("OptionCardsGrid", true, false)
		var opt_btns: Array = _collect_buttons(opt_grid)
		_expect(opt_btns.size() == 2, "Expected 2 OptionCard buttons, got %d" % opt_btns.size())
		if opt_btns.size() == 2:
			(opt_btns[1] as Button).pressed.emit()
			await process_frame
			_expect(str(view.get_store().get_val("$plan")) == "pro", "OptionCards click did not update $plan to 'pro', got '%s'" % str(view.get_store().get_val("$plan")))

	# 4. ImageGallery lightbox open + close
	var gal := view.find_control_by_statement_id("gal")
	if gal != null:
		var lb := gal.find_child("GalleryLightbox", true, false) as Control
		var grid := gal.find_child("GalleryGrid", true, false)
		var tile_btns: Array = _collect_buttons(grid)
		_expect(lb != null and not lb.visible, "ImageGallery lightbox should start hidden")
		_expect(tile_btns.size() == 2, "Expected 2 ImageGallery tiles, got %d" % tile_btns.size())
		if lb != null and not tile_btns.is_empty():
			(tile_btns[0] as Button).pressed.emit()
			await process_frame
			_expect(lb.visible, "ImageGallery lightbox did not open on tile click")
			var close_btn := _find_button_by_text(lb, "×")
			_expect(close_btn != null, "ImageGallery lightbox close button not found")
			if close_btn != null:
				close_btn.pressed.emit()
				await process_frame
				_expect(not lb.visible, "ImageGallery lightbox did not close on × click")

	# 5. FollowUpBlock triggers action
	var fu := view.find_control_by_statement_id("fu")
	if fu != null:
		var fu_btn := _find_button_containing(fu, "Show breakdown")
		_expect(fu_btn != null, "FollowUpBlock suggestion button not found")
		if fu_btn != null:
			var before_count: int = actions.size()
			fu_btn.pressed.emit()
			await process_frame
			_expect(actions.size() == before_count + 1, "FollowUpBlock click did not trigger action")
			if actions.size() > before_count:
				_expect(str((actions[actions.size() - 1] as Dictionary).get("humanFriendlyMessage", "")) == "Show breakdown", "FollowUpBlock action message mismatch")

	# 6. All 5 Structured Card Blocks handle card clicks cleanly
	for card_sid in ["snip", "over", "ctxCard", "comp", "vis"]:
		var blk := view.find_control_by_statement_id(card_sid)
		var grid_host: Node = blk.get_child(0) if (blk != null and blk.get_child_count() > 0) else blk
		var blk_btns: Array = _collect_buttons(grid_host)
		_expect(not blk_btns.is_empty(), "Structured card block '%s' has no clickable button" % card_sid)
		if not blk_btns.is_empty():
			var before_a: int = actions.size()
			(blk_btns[0] as Button).pressed.emit()
			await process_frame
			_expect(actions.size() == before_a + 1, "Structured card block '%s' click did not emit action_triggered" % card_sid)

	_unmount_node(view)


# ─── Test 6: OpenUIView Shimmer, custom_theme, and Streamed Edit API ─────────

func _test_openui_view_upgrades() -> void:
	var lib: OpenUILibrary = OpenUIStandardLibrary.create()
	var view := _mount_view(lib)

	# 6A. pending_placeholder = "omit" (default) vs "shimmer"
	_expect(view.pending_placeholder == "omit", "pending_placeholder must default to 'omit' per OpenUI Lang 1.0 §4.5")
	view.append_chunk('root = Stack([hdr, futureCard], "column", "m")\nhdr = CardHeader("Streaming")\n')
	view.flush_now()
	await process_frame
	_expect(view.get_active_placeholder_count() == 0, "Expected 0 placeholders when pending_placeholder == 'omit'")

	view.pending_placeholder = "shimmer"
	await process_frame
	_expect(view.get_active_placeholder_count() == 1, "Expected 1 shimmer placeholder for unresolved 'futureCard', got %d" % view.get_active_placeholder_count())
	var phs: Array = _collect_placeholders(view)
	_expect(phs.size() == 1 and phs[0] is Panel, "Shimmer placeholder should be a Panel Control")
	if not phs.is_empty():
		var sh_panel: Panel = phs[0] as Panel
		if FileAccess.file_exists("res://addons/openui/theme/openui_shimmer.gdshader"):
			_expect(sh_panel.material is ShaderMaterial, "Shimmer Panel should attach ShaderMaterial when openui_shimmer.gdshader exists")
		view.animate_placeholders = false
		await process_frame
		var phs_static: Array = _collect_placeholders(view)
		if not phs_static.is_empty():
			_expect((phs_static[0] as Control).material == null, "animate_placeholders = false should disable ShaderMaterial")
		view.animate_placeholders = true

	# Stream real statement & finish -> shimmer vanishes smoothly and real card mounts
	view.append_chunk('futureCard = Card([CardHeader("Arrived Live")])\n')
	view.flush_now()
	view.finish_stream()
	await process_frame
	_expect(view.get_active_placeholder_count() == 0, "Shimmer placeholder did not vanish after real statement arrived")
	_expect(view.find_control_by_statement_id("futureCard") != null, "Real 'futureCard' did not mount after stream completed")

	# 6B. custom_theme override, preservation across theme_mode toggle, and null reset
	var custom_color := Color(0.95, 0.2, 0.7, 1.0)
	var custom_t := Theme.new()
	custom_t.set_color("font_color", "Button", custom_color)
	custom_t.set_font_size("font_size", "Label", 21)

	view.custom_theme = custom_t
	await process_frame
	_expect(view.theme.get_color("font_color", "Button").is_equal_approx(custom_color), "custom_theme Button font_color override not applied")
	_expect(view.theme.get_font_size("font_size", "Label") == 21, "custom_theme Label font_size override not applied")

	view.theme_mode = "light"
	await process_frame
	_expect(view.session.theme_tokens.is_light(), "theme_mode did not switch to light")
	_expect(view.theme.get_color("font_color", "Button").is_equal_approx(custom_color), "custom_theme override lost after toggling theme_mode to light")
	_expect(view.theme.get_font_size("font_size", "Label") == 21, "custom_theme font_size lost after toggling theme_mode to light")

	view.custom_theme = null
	await process_frame
	var restored_btn_col: Color = view.theme.get_color("font_color", "Button")
	_expect(not restored_btn_col.is_equal_approx(custom_color), "Setting custom_theme = null did not restore built-in theme color")
	_expect(view.theme.get_font_size("font_size", "Label") == OpenUITheme.FONT_SM, "Setting custom_theme = null did not restore built-in Label font size")
	view.theme_mode = "dark"

	# 6C. begin_edit() / push_edit_chunk() / append_chunk() / cancel_edit() / commit_edit()
	var base_prog := "\n".join(PackedStringArray([
		'$note = "initial"',
		'root = Stack([hdr, inp, met], "column", "m")',
		'hdr = CardHeader("Edit Buffer Test")',
		'inp = Input("note", "Type note", "text", null, $note)',
		'met = Metric("Score", "100")',
	]))
	view.set_source(base_prog, false)
	await process_frame
	var inp_ctrl: Control = view.find_control_by_statement_id("inp")
	_expect(inp_ctrl is LineEdit, "Input control should be LineEdit")
	if inp_ctrl is LineEdit:
		(inp_ctrl as LineEdit).text = "user typed"
		(inp_ctrl as LineEdit).text_changed.emit("user typed")
		await process_frame

	# Start edit, buffer chunks, verify UI stays interactive, then cancel
	view.begin_edit()
	_expect(view.is_editing(), "begin_edit() did not enter editing mode")
	_expect(not view.session.is_streaming, "begin_edit() must keep session.is_streaming == false so mounted UI stays interactive")
	view.push_edit_chunk('met = Metric("Score", ')
	view.append_chunk('"999")\n')
	_expect(inp_ctrl is LineEdit and (inp_ctrl as LineEdit).editable, "Mounted LineEdit became uneditable during begin_edit()")
	_expect(_find_label_containing(view.find_control_by_statement_id("met"), "100") != null, "Mounted Metric should remain '100' until commit_edit()")

	view.cancel_edit()
	await process_frame
	_expect(not view.is_editing() and view.get_edit_buffer().is_empty(), "cancel_edit() did not reset editing state")
	_expect(_find_label_containing(view.find_control_by_statement_id("met"), "100") != null, "cancel_edit() must leave mounted UI unchanged")

	# Start edit again, stream chunks via push_edit_chunk + push, then commit via commit_edit()
	view.begin_edit()
	view.push_edit_chunk('met = Metric("Score", ')
	view.push('"250", "+150", "up")\n')
	view.commit_edit()
	await process_frame
	_expect(not view.is_editing(), "commit_edit() did not exit editing mode")
	_expect(view.get_errors().is_empty(), "commit_edit() produced errors: %s" % _format_errors(view.get_errors()))
	_expect(_find_label_containing(view.find_control_by_statement_id("met"), "250") != null, "commit_edit() did not apply buffered patch to Metric")
	var inp_after: Control = view.find_control_by_statement_id("inp")
	_expect(inp_after == inp_ctrl, "commit_edit() replaced untouched Input Control instance")
	if inp_after is LineEdit:
		_expect((inp_after as LineEdit).text == "user typed", "commit_edit() lost user-typed text ('%s')" % (inp_after as LineEdit).text)

	_unmount_node(view)


# ─── Test 7: Godot Editor Live Preview Dock (Headless Replay & Diagnostics) ──

func _test_editor_preview_dock() -> void:
	var scene: PackedScene = ResourceLoader.load("res://addons/openui/editor/openui_preview_dock.tscn") as PackedScene
	_expect(scene != null, "Failed to load openui_preview_dock.tscn")
	if scene == null:
		return

	var dock := scene.instantiate() as OpenUIPreviewDock
	_expect(dock != null, "openui_preview_dock.tscn did not instantiate OpenUIPreviewDock")
	if dock == null:
		return

	dock.size = Vector2(1100, 420)
	get_root().add_child(dock)
	await process_frame

	# 1. Verify all 4 presets render with 0 errors
	var presets: PackedStringArray = dock.get_preset_names()
	_expect(presets.size() == 4, "Expected 4 dock presets, got %d" % presets.size())
	for i in range(presets.size()):
		dock.select_preset(i)
		await process_frame
		var diags: Array = dock.get_diagnostics()
		_expect(diags.is_empty(), "Preset '%s' produced diagnostics: %s" % [presets[i], str(diags)])
		_expect(dock.get_status_text() == "✓ 0 errors", "Preset '%s' status pill expected '✓ 0 errors', got '%s'" % [presets[i], dock.get_status_text()])

	# 2. Replay Form preset chunk-by-chunk and verify replay_finished + live $state JSON
	var replay_done := [false]
	dock.replay_finished.connect(func() -> void: replay_done[0] = true)
	dock.select_preset_by_name("Form")
	dock.start_replay(32, 0.01)
	_expect(dock.is_replaying(), "start_replay() did not enter replaying state")
	var safety_steps: int = 0
	while dock.step_replay() and safety_steps < 500:
		safety_steps += 1
	await process_frame
	_expect(not dock.is_replaying() and bool(replay_done[0]), "Dock stream replay did not complete cleanly")
	_expect(dock.get_diagnostics().is_empty(), "Replayed Form preset produced diagnostics: %s" % str(dock.get_diagnostics()))
	_expect(dock.get_state_json().contains("Ada Lovelace"), "Dock $state JSON missing '$name' value: %s" % dock.get_state_json())

	# 3. Apply sample patch & toggle theme + inspector cleanly
	dock.apply_sample_patch()
	await process_frame
	_expect(dock.get_diagnostics().is_empty(), "Sample patch produced diagnostics: %s" % str(dock.get_diagnostics()))
	dock.toggle_theme()
	dock.toggle_inspector()
	dock.toggle_inspector()
	dock.toggle_theme()
	await process_frame

	# 4. Malformed input emits structured diagnostics (code, statementId, message, hint)
	dock.set_code('root = Stack([badComp])\nbadComp = UnknownWidget("boom")')
	dock.render_code()
	await process_frame
	var bad_diags: Array = dock.get_diagnostics()
	_expect(not bad_diags.is_empty(), "Malformed OpenUI code should emit structured diagnostics")
	if not bad_diags.is_empty():
		var first: Dictionary = bad_diags[0]
		_expect(str(first.get("code", "")) == "unknown-component", "Expected diagnostic code 'unknown-component', got '%s'" % str(first))
		_expect(not str(first.get("message", "")).is_empty(), "Diagnostic missing message field")
		_expect(first.has("statementId") or first.has("hint"), "Diagnostic missing statementId/hint fields: %s" % str(first))
	_expect(dock.get_status_text().contains("error"), "Status pill should report error count, got '%s'" % dock.get_status_text())

	# 5. Clean teardown with zero leaks
	_unmount_node(dock)
