extends SceneTree
## Automated OpenUI parser verification, live gameplay binding tests, and 1280x800
## visual screenshot capture suite for ORBITAL // ZERO (`examples/orbital_game/`).
##
## Headless verification (0 OpenUI errors across all consoles + edit patch + bindings):
##   godot --headless --path . --script res://tests/capture_game_screenshots.gd
##
## Windowed 1280x800 PNG capture (6 screenshots -> tests/screenshots/):
##   godot --path . --windowed --resolution 1280x800 --script res://tests/capture_game_screenshots.gd

const _GameScene: PackedScene = preload("res://examples/orbital_game/orbital_game.tscn")
const _Consoles = preload("res://examples/orbital_game/game_consoles.gd")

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

	print("[capture_game_screenshots] DisplayServer=%s | Headless=%s" % [DisplayServer.get_name(), str(headless)])

	# 1. Static OpenUIParser verification across ALL 6 game programs + merged RED_ALERT_PATCH
	var lib: OpenUILibrary = _Consoles.build_game_library()
	var compiled: Dictionary = lib.compile()

	var programs: Array[Dictionary] = [
		{ "id": "bridge", "code": _Consoles.CONSOLE_BRIDGE },
		{ "id": "missions", "code": _Consoles.CONSOLE_MISSIONS },
		{ "id": "fabricator", "code": _Consoles.CONSOLE_FABRICATOR },
		{ "id": "widgets", "code": _Consoles.CONSOLE_WIDGETS },
		{ "id": "burn_chat", "code": _Consoles.CONSOLE_BURN_THE_CHAT },
		{ "id": "warp_calc", "code": _Consoles.CONSOLE_WARP_CALC },
	]
	for p in programs:
		var pid := str(p["id"])
		var pr: OpenUITypes.ParseResult = OpenUIParser.parse(str(p["code"]), compiled)
		print("[parse] %-16s -> statements=%d, errors=%d" % [pid, pr.statement_count, pr.errors.size()])
		if not pr.errors.is_empty():
			failures.append("Parse errors in '%s': %s" % [pid, _format_errors(pr.errors)])

	var red_merged: String = OpenUIMerge.merge_statements(_Consoles.CONSOLE_BRIDGE, _Consoles.RED_ALERT_PATCH, "root")
	var red_pr: OpenUITypes.ParseResult = OpenUIParser.parse(red_merged, compiled)
	print("[parse] %-16s -> statements=%d, errors=%d" % ["red_alert_merged", red_pr.statement_count, red_pr.errors.size()])
	if not red_pr.errors.is_empty():
		failures.append("Parse errors in merged red_alert_patch: %s" % _format_errors(red_pr.errors))

	# 2. Instantiate live ORBITAL // ZERO at 1280x800
	if not headless:
		root.size = Vector2i(1280, 800)
		root.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED

	var game: Control = _GameScene.instantiate()
	game.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(game)
	await _wait_frames(5)

	var view: OpenUIView = game.call("get_openui_view")
	var captured: Array[Dictionary] = []

	# ── Shot 1: Bridge Telemetry (Dark) ──
	game.call("set_inspector_visible", false)
	game.call("set_theme_mode", "dark")
	game.call("load_console_instant", "bridge")
	game.call("step_viewport_demo_time", 2.2)
	await _wait_frames(6)
	var errs_1: Array = view.get_errors()
	print("[mount] 01 bridge (dark)          -> errors=%d" % errs_1.size())
	if not errs_1.is_empty():
		failures.append("Mount errors in bridge (dark): %s" % _format_errors(errs_1))
	if not headless:
		var r1 := await _capture_png("game_01_bridge_dark.png")
		captured.append(r1)
		if not bool(r1["ok"]):
			failures.append("Shot 01 failed: %s" % str(r1.get("error", "")))

	# ── Shot 2: Missions + Custom ShipModuleCard .tscn + 2 Mid-Flight Drones ──
	game.call("set_sector_instant", "titan")
	game.call("load_console_instant", "missions")
	game.call("spawn_demo_drone", "NOVA-7", "miner", "cobalt", ["laser", "magnet"])
	game.call("spawn_demo_drone", "SOLAR-3", "interceptor", "ember", ["turbo"])
	game.call("step_viewport_demo_time", 1.8)
	await _wait_frames(8)
	var errs_2: Array = view.get_errors()
	var module_ctrl := view.find_control_by_statement_id("core_card")
	print("[mount] 02 missions (.tscn=%s)  -> errors=%d" % [str(module_ctrl != null), errs_2.size()])
	if module_ctrl == null:
		failures.append("ShipModuleCard control not found by statement_id 'core_card'")
	if not errs_2.is_empty():
		failures.append("Mount errors in missions: %s" % _format_errors(errs_2))
	if not headless:
		var r2 := await _capture_png("game_02_missions_drones.png")
		captured.append(r2)
		if not bool(r2["ok"]):
			failures.append("Shot 02 failed: %s" % str(r2.get("error", "")))

	# ── Shot 3: Drone Fabricator Form (Dark) ──
	game.call("set_sector_instant", "solaris")
	game.call("load_console_instant", "fabricator")
	await _wait_frames(4)
	view.session.write_state_var("$callsign", "APEX-9", false)
	game.call("step_viewport_demo_time", 1.2)
	await _wait_frames(5)
	var errs_3: Array = view.get_errors()
	print("[mount] 03 fabricator form        -> errors=%d" % errs_3.size())
	if not errs_3.is_empty():
		failures.append("Mount errors in fabricator: %s" % _format_errors(errs_3))
	if not headless:
		var r3 := await _capture_png("game_03_fabricator_form.png")
		captured.append(r3)
		if not bool(r3["ok"]):
			failures.append("Shot 03 failed: %s" % str(r3.get("error", "")))

	# ── Shot 4: Red Alert 3-Line Edit Patch (Preserves custom $thrust=90!) ──
	game.call("load_console_instant", "bridge")
	await _wait_frames(4)
	view.session.write_state_var("$thrust", 90, false)
	await _wait_frames(2)
	game.call("trigger_red_alert_instant")
	game.call("step_viewport_demo_time", 0.9)
	await _wait_frames(6)
	var errs_4: Array = view.get_errors()
	var preserved_thrust: Variant = view.get_store().get_val("$thrust")
	print("[mount] 04 red_alert ($thrust=%s) -> errors=%d" % [str(preserved_thrust), errs_4.size()])
	if int(round(float(preserved_thrust))) != 90:
		failures.append("Expected $thrust=90 to survive RED_ALERT_PATCH, got: %s" % str(preserved_thrust))
	if not errs_4.is_empty():
		failures.append("Mount errors in red_alert: %s" % _format_errors(errs_4))
	if not headless:
		var r4 := await _capture_png("game_04_red_alert_patch.png")
		captured.append(r4)
		if not bool(r4["ok"]):
			failures.append("Shot 04 failed: %s" % str(r4.get("error", "")))

	# ── Shot 5: Burn The Chat Easter Egg + Golden Hull ──
	game.call("unlock_golden_hull_instant")
	game.call("trigger_burn_the_chat_instant")
	game.call("step_viewport_demo_time", 0.65)
	await _wait_frames(8)
	var errs_5: Array = view.get_errors()
	print("[mount] 05 burn_the_chat + gold   -> errors=%d" % errs_5.size())
	if not errs_5.is_empty():
		failures.append("Mount errors in burn_chat: %s" % _format_errors(errs_5))
	if not headless:
		var r5 := await _capture_png("game_05_burn_the_chat_easter_egg.png")
		captured.append(r5)
		if not bool(r5["ok"]):
			failures.append("Shot 05 failed: %s" % str(r5.get("error", "")))

	# ── Shot 6: Component Atlas (Light Mode, Nebula 9 palette, burn cleared) ──
	game.call("set_sector_instant", "nebula")
	game.call("set_theme_mode", "light")
	game.call("load_console_instant", "widgets")
	game.call("step_viewport_demo_time", 3.6)
	await _wait_frames(8)
	var errs_6: Array = view.get_errors()
	print("[mount] 06 all_widgets (light)    -> errors=%d" % errs_6.size())
	if not errs_6.is_empty():
		failures.append("Mount errors in widgets (light): %s" % _format_errors(errs_6))
	if not headless:
		var r6 := await _capture_png("game_06_all_widgets_light.png")
		captured.append(r6)
		if not bool(r6["ok"]):
			failures.append("Shot 06 failed: %s" % str(r6.get("error", "")))

	# ── Extra Live Binding & Tool Verification (Disco egg + Warp Calc) ──
	game.call("load_console_instant", "bridge")
	await _wait_frames(3)
	view.session.write_state_var("$systems", { "shields": true, "auto_laser": true, "cloak": false, "disco": true }, false)
	await _wait_frames(3)
	game.call("load_console_instant", "warp_calc")
	await _wait_frames(4)
	var errs_7: Array = view.get_errors()
	print("[mount] 07 warp_calc + disco      -> errors=%d" % errs_7.size())
	if not errs_7.is_empty():
		failures.append("Mount errors in warp_calc: %s" % _format_errors(errs_7))

	# Cleanup
	game.queue_free()
	await _wait_frames(2)

	for c in captured:
		if bool(c.get("ok", false)):
			print("[screenshot] %s (%dx%d, %d bytes)" % [str(c["path"]), int(c["width"]), int(c["height"]), int(c["bytes"])])

	if not failures.is_empty():
		for f in failures:
			printerr("[FAIL] %s" % f)
		quit(1)
		return

	print("[PASS] All 6 ORBITAL // ZERO consoles + edit patch verified with 0 OpenUI errors%s!" % (
		"" if headless else (" and %d screenshots captured" % captured.size())
	))
	quit(0)
