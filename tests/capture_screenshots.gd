extends SceneTree
## Automated verification & visual screenshot capture script for `examples/chat_demo`.
##
## Headless verification (0 OpenUI errors across all 5 scenarios + edit patch):
##   godot --headless --path . --script res://tests/capture_screenshots.gd
##
## Windowed 1280x800 PNG capture (5 screenshots -> tests/screenshots/):
##   godot --path . --windowed --resolution 1280x800 --script res://tests/capture_screenshots.gd

const _ChatDemoScene: PackedScene = preload("res://examples/chat_demo/chat_demo.tscn")
const _Scenarios = preload("res://examples/chat_demo/demo_scenarios.gd")

const SCREENSHOT_DIR := "res://tests/screenshots"


func _initialize() -> void:
	call_deferred("_run")


func _wait_frames(count: int) -> void:
	for _i in range(count):
		await process_frame


func _is_headless() -> bool:
	return DisplayServer.get_name().to_lower() == "headless"


func _format_errors(errs: Array) -> String:
	var parts := PackedStringArray()
	for e in errs:
		if e is OpenUITypes.OpenUIError:
			var oe := e as OpenUITypes.OpenUIError
			parts.append("[%s/%s] %s" % [oe.source, oe.code, oe.message])
		else:
			parts.append(str(e))
	return "; ".join(parts)


func _find_email_line_edit(node: Node) -> LineEdit:
	if node is LineEdit:
		var le := node as LineEdit
		if le.placeholder_text.contains("@"):
			return le
	for ch in node.get_children():
		var found := _find_email_line_edit(ch)
		if found != null:
			return found
	return null


func _image_has_visual_content(img: Image) -> bool:
	if img == null or img.is_empty():
		return false
	var w := img.get_width()
	var h := img.get_height()
	if w < 100 or h < 100:
		return false
	var first := img.get_pixel(w / 2, h / 2)
	var distinct := 0
	var step_x := maxi(1, w / 24)
	var step_y := maxi(1, h / 16)
	for y in range(step_y, h, step_y):
		for x in range(step_x, w, step_x):
			var c := img.get_pixel(x, y)
			if not c.is_equal_approx(first):
				distinct += 1
				if distinct >= 12:
					return true
	return false


func _capture_png(filename: String) -> Dictionary:
	await _wait_frames(8)
	await RenderingServer.frame_post_draw
	var vp := root.get_viewport()
	if vp == null:
		return { "ok": false, "error": "Viewport unavailable" }
	var tex := vp.get_texture()
	if tex == null:
		return { "ok": false, "error": "ViewportTexture unavailable" }
	var img := tex.get_image()
	if img == null or img.is_empty():
		return { "ok": false, "error": "Captured image is empty" }
	if not _image_has_visual_content(img):
		return { "ok": false, "error": "Captured image appears solid/blank" }

	var abs_dir := ProjectSettings.globalize_path(SCREENSHOT_DIR)
	if not DirAccess.dir_exists_absolute(abs_dir):
		var mk_err := DirAccess.make_dir_recursive_absolute(abs_dir)
		if mk_err != OK:
			return { "ok": false, "error": "Failed to create dir %s (err=%d)" % [abs_dir, mk_err] }

	var abs_path := abs_dir.path_join(filename)
	var save_err := img.save_png(abs_path)
	if save_err != OK:
		return { "ok": false, "error": "save_png failed (err=%d)" % save_err }

	var bytes := FileAccess.get_file_as_bytes(abs_path).size()
	return {
		"ok": true,
		"path": abs_path,
		"width": img.get_width(),
		"height": img.get_height(),
		"bytes": bytes,
	}


func _run() -> void:
	var failures: Array[String] = []
	var headless := _is_headless()

	print("[capture_screenshots] DisplayServer=%s | Headless=%s" % [DisplayServer.get_name(), str(headless)])

	# 1. Static OpenUIParser verification for all 5 showcase scenarios + EDIT_PATCH
	var lib: OpenUILibrary = _Scenarios.build_demo_library()
	var compiled: Dictionary = lib.compile()
	for scen in _Scenarios.get_scenarios():
		var sid := str(scen["id"])
		var code := str(scen["code"])
		var pr: OpenUITypes.ParseResult = OpenUIParser.parse(code, compiled)
		print("[parse] %-12s -> statements=%d, errors=%d" % [sid, pr.statement_count, pr.errors.size()])
		if not pr.errors.is_empty():
			failures.append("Parse errors in '%s': %s" % [sid, _format_errors(pr.errors)])

	var merged_code: String = OpenUIMerge.merge_statements(_Scenarios.SCENARIO_EDIT_MERGE, _Scenarios.EDIT_PATCH, "root")
	var merged_pr: OpenUITypes.ParseResult = OpenUIParser.parse(merged_code, compiled)
	print("[parse] %-12s -> statements=%d, errors=%d" % ["edit_merged", merged_pr.statement_count, merged_pr.errors.size()])
	if not merged_pr.errors.is_empty():
		failures.append("Parse errors in merged edit_merge: %s" % _format_errors(merged_pr.errors))

	# 2. Instantiate live ChatDemo at 1280x800
	if not headless:
		root.size = Vector2i(1280, 800)
		root.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED

	var demo: Control = _ChatDemoScene.instantiate()
	demo.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(demo)
	await _wait_frames(4)

	var view: OpenUIView = demo.call("get_openui_view")
	var captured: Array[Dictionary] = []

	# ── Shot 1: Analytics Dashboard (Dark) ──
	demo.call("set_inspector_visible", false)
	demo.call("set_theme_mode", "dark")
	demo.call("load_scenario_instant", "analytics")
	await _wait_frames(5)
	var errs_1: Array = view.get_errors()
	print("[mount] analytics (dark)      -> errors=%d" % errs_1.size())
	if not errs_1.is_empty():
		failures.append("Mount errors in analytics (dark): %s" % _format_errors(errs_1))
	if not headless:
		var r1 := await _capture_png("01_analytics_dark.png")
		captured.append(r1)
		if not bool(r1["ok"]):
			failures.append("Shot 01 failed: %s" % str(r1.get("error", "")))

	# ── Shot 2: Analytics Dashboard (Light) ──
	demo.call("set_theme_mode", "light")
	await _wait_frames(5)
	var errs_2: Array = view.get_errors()
	print("[mount] analytics (light)     -> errors=%d" % errs_2.size())
	if not errs_2.is_empty():
		failures.append("Mount errors in analytics (light): %s" % _format_errors(errs_2))
	if not headless:
		var r2 := await _capture_png("02_analytics_light.png")
		captured.append(r2)
		if not bool(r2["ok"]):
			failures.append("Shot 02 failed: %s" % str(r2.get("error", "")))

	# ── Shot 3: Interactive Form & Validation (Dark, triggered!) ──
	demo.call("set_theme_mode", "dark")
	demo.call("load_scenario_instant", "form")
	await _wait_frames(5)
	# Put an invalid email into Work Email so both "required" and "email" validation messages show!
	var email_le := _find_email_line_edit(view)
	if email_le != null:
		email_le.text = "team@invalid"
		email_le.text_changed.emit(email_le.text)
		await _wait_frames(2)
	var submitted: bool = bool(demo.call("trigger_primary_form_submit"))
	await _wait_frames(5)
	var errs_3: Array = view.get_errors()
	print("[mount] form (validated=%s) -> errors=%d" % [str(submitted), errs_3.size()])
	if not submitted:
		failures.append("Failed to locate and trigger primary form submit button in Scenario 2")
	if not errs_3.is_empty():
		failures.append("Mount errors in form: %s" % _format_errors(errs_3))
	if not headless:
		var r3 := await _capture_png("03_form_validation_dark.png")
		captured.append(r3)
		if not bool(r3["ok"]):
			failures.append("Shot 03 failed: %s" % str(r3.get("error", "")))

	# ── Shot 4: Live Host Tools (Query + Mutation) + Inspector Drawer Open ──
	demo.call("load_scenario_instant", "tools")
	demo.call("set_inspector_visible", true)
	await _wait_frames(8)
	var errs_4: Array = view.get_errors()
	var qm: OpenUIQueryManager = view.get_query_manager()
	var tool_calls: int = qm.get_tool_calls().size() if qm != null else 0
	print("[mount] tools + inspector     -> errors=%d, tool_calls=%d" % [errs_4.size(), tool_calls])
	if tool_calls < 1:
		failures.append("Expected get_tickets Query tool to run at least once in Scenario 3")
	if not errs_4.is_empty():
		failures.append("Mount errors in tools: %s" % _format_errors(errs_4))
	if not headless:
		var r4 := await _capture_png("04_live_tools_query_dark.png")
		captured.append(r4)
		if not bool(r4["ok"]):
			failures.append("Shot 04 failed: %s" % str(r4.get("error", "")))

	# ── Shot 5: Custom Godot Scene (WeatherCard .tscn) & Rich UI ──
	demo.call("set_inspector_visible", false)
	demo.call("load_scenario_instant", "custom_ui")
	await _wait_frames(8)
	var errs_5: Array = view.get_errors()
	var weather_ctrl := view.find_control_by_statement_id("weather_card")
	print("[mount] custom_ui (.tscn=%s) -> errors=%d" % [str(weather_ctrl != null), errs_5.size()])
	if weather_ctrl == null:
		failures.append("Custom WeatherCard .tscn control not found by statement_id 'weather_card'")
	if not errs_5.is_empty():
		failures.append("Mount errors in custom_ui: %s" % _format_errors(errs_5))
	if not headless:
		var r5 := await _capture_png("05_custom_scene_and_rich_ui.png")
		captured.append(r5)
		if not bool(r5["ok"]):
			failures.append("Shot 05 failed: %s" % str(r5.get("error", "")))

	# ── Verify Scenario 5: Incremental Edit Merge preserves $notes ──
	demo.call("load_scenario_instant", "edit_merge")
	await _wait_frames(4)
	view.session.write_state_var("$notes", "Keep this operator note intact!", false)
	await _wait_frames(2)
	demo.call("apply_current_edit_patch")
	await _wait_frames(4)
	var errs_6: Array = view.get_errors()
	var preserved_notes: Variant = view.get_store().get_val("$notes")
	print("[mount] edit_merge (patched)  -> errors=%d, $notes='%s'" % [errs_6.size(), str(preserved_notes)])
	if str(preserved_notes) != "Keep this operator note intact!":
		failures.append("Expected $notes to survive edit patch untouched, got: %s" % str(preserved_notes))
	if not errs_6.is_empty():
		failures.append("Mount errors in edit_merge after patch: %s" % _format_errors(errs_6))

	# Cleanup
	demo.queue_free()
	await _wait_frames(2)

	for c in captured:
		if bool(c.get("ok", false)):
			print("[screenshot] %s (%dx%d, %d bytes)" % [str(c["path"]), int(c["width"]), int(c["height"]), int(c["bytes"])])

	if not failures.is_empty():
		for f in failures:
			printerr("[FAIL] %s" % f)
		quit(1)
		return

	print("[PASS] All 5 scenarios + edit merge verified with 0 OpenUI errors%s!" % (
		"" if headless else (" and %d screenshots captured" % captured.size())
	))
	quit(0)
