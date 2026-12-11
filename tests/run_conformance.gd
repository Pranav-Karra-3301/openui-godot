extends SceneTree

## Headless OpenUI 1.0 Level 1 + Level 2 Conformance Test Runner.
## Usage:
##   godot --headless --path /Users/pranav/developer/openui-godot --script res://tests/run_conformance.gd [-- --level1-only]

const OPTIONAL_KEYS: Array = ["state", "statements", "errorObjects"]

var _compiled_schema: Dictionary = {}
var _custom_functions: Dictionary = {}
var _fixture_lib: OpenUILibrary = null
var _stmt_line_re: RegEx = null

func _initialize() -> void:
	_stmt_line_re = RegEx.new()
	_stmt_line_re.compile("^(\\$?\\w+)\\s*=(?!=)")
	_run_all()

func _run_all() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var level1_only: bool = false
	for a in args:
		if a == "--level1-only":
			level1_only = true
		elif a == "--with-level2":
			level1_only = false

	var fixtures_dir: String = OS.get_environment("OPENUI_FIXTURES")
	if fixtures_dir.is_empty():
		fixtures_dir = ProjectSettings.globalize_path("res://tests/fixtures/1.0")

	var lib_text: String = _read_text(fixtures_dir.path_join("library.json"))
	if lib_text.is_empty():
		printerr("FATAL: Could not read library.json at %s" % fixtures_dir)
		quit(1)
		return

	var lib_spec: Variant = JSON.parse_string(lib_text)
	if typeof(lib_spec) != TYPE_DICTIONARY:
		printerr("FATAL: Invalid library.json")
		quit(1)
		return

	_fixture_lib = OpenUIFixtureLibrary.create_from_spec(lib_spec as Dictionary)
	_compiled_schema = _fixture_lib.compile()
	_custom_functions = _fixture_lib.get_custom_functions()

	var total: int = 0
	var passed: int = 0
	var failed: int = 0
	var l2_total: int = 0
	var l2_passed: int = 0
	var l2_failed: int = 0
	var validation_total: int = 0
	var validation_passed: int = 0
	var report: Dictionary = {}

	var areas: Array = _list_dirs(fixtures_dir)
	for area in areas:
		var area_path: String = fixtures_dir.path_join(area)
		var cases: Array = _list_dirs(area_path)
		for case_name in cases:
			var case_id: String = "%s/%s" % [area, case_name]
			var case_dir: String = area_path.path_join(case_name)
			var files: Dictionary = _read_case_files(case_dir)
			total += 1

			var diffs: Array = []
			if files.has("validation.json"):
				var vres: Dictionary = _run_validation(files["validation.json"])
				validation_total += int(vres["total"])
				validation_passed += int(vres["passed"])
				diffs = vres["diffs"]
			else:
				diffs = _run_program(case_id, files)

			var l2_diffs: Array = []
			if not level1_only and files.has("interactions.json"):
				l2_total += 1
				l2_diffs = await _run_level2_case(case_id, files)
				if l2_diffs.is_empty():
					l2_passed += 1
				else:
					l2_failed += 1
					for d in l2_diffs:
						diffs.append("[L2] %s" % str(d))

			if diffs.is_empty():
				passed += 1
				report[case_id] = { "status": "pass" }
				if not level1_only and files.has("interactions.json"):
					print("PASS  %s  (+ L2 interactions)" % case_id)
				else:
					print("PASS  %s" % case_id)
			else:
				failed += 1
				report[case_id] = { "status": "fail", "diffs": diffs }
				printerr("FAIL  %s" % case_id)
				for d in diffs:
					printerr("  - %s" % str(d))

	# Flush any queued deletions before exiting so ObjectDB is 100% clean
	await process_frame
	await process_frame

	var report_path: String = OS.get_environment("OPENUI_CONFORMANCE_REPORT")
	if not report_path.is_empty():
		var f := FileAccess.open(report_path, FileAccess.WRITE)
		if f != null:
			f.store_string(JSON.stringify(report, "  ") + "\n")
			f.close()

	print("")
	if level1_only:
		print("=== OpenUI 1.0 Level 1 Conformance Summary ===")
		print("Fixtures: %d/%d passed (%d failed)" % [passed, total, failed])
	else:
		print("=== OpenUI 1.0 Level 1 + Level 2 Conformance Summary ===")
		print("Level 1 Fixtures: %d/%d passed (%d failed)" % [passed, total, failed])
		print("Level 2 Interactions: %d/%d passed (%d failed)" % [l2_passed, l2_total, l2_failed])
	print("Validation rules: %d/%d cases passed" % [validation_passed, validation_total])
	quit(0 if (failed == 0 and l2_failed == 0) else 1)

# ─── Level 2 Interaction Execution (Real OpenUIView + Native Controls) ───────

func _json_clone(v: Variant) -> Variant:
	if v == null:
		return null
	var t: int = typeof(v)
	if t == TYPE_BOOL or t == TYPE_INT or t == TYPE_FLOAT or t == TYPE_STRING:
		return v
	if t == TYPE_ARRAY or t == TYPE_DICTIONARY:
		return JSON.parse_string(JSON.stringify(v))
	return v

func _settle_frames(count: int = 3) -> void:
	for _i in range(count):
		await process_frame

func _run_level2_case(_case_id: String, files: Dictionary) -> Array:
	var parsed: Variant = JSON.parse_string(files.get("interactions.json", ""))
	if typeof(parsed) != TYPE_DICTIONARY:
		return ["invalid interactions.json"]
	var spec: Dictionary = parsed
	var steps: Array = spec.get("interactions", []) if typeof(spec.get("interactions", null)) == TYPE_ARRAY else []
	var expected: Dictionary = spec.get("expected", {}) if typeof(spec.get("expected", null)) == TYPE_DICTIONARY else {}

	var events: Array = []
	var tool_calls: Array = []
	var tools_map: Dictionary = {}

	# Tool interactions before the first user step apply before the program mounts
	var step_idx: int = 0
	while step_idx < steps.size():
		var s: Dictionary = steps[step_idx]
		if not s.has("tool"):
			break
		tools_map[str(s["tool"])] = _json_clone(s.get("result", null))
		step_idx += 1

	var view := OpenUIView.new()
	view.set_library(_fixture_lib)
	view.set_tool_provider(func(tool_name: String, call_args: Dictionary) -> Variant:
		if not tools_map.has(tool_name):
			return OpenUIQueryManager.make_tool_not_found(tool_name, tools_map.keys())
		tool_calls.append({
			"tool": tool_name,
			"args": _json_clone(call_args),
		})
		return _json_clone(tools_map[tool_name])
	)
	view.action_triggered.connect(func(ev: Dictionary) -> void:
		events.append(ev)
	)
	get_root().add_child(view)

	var diffs: Array = []
	view.set_source(files.get("input.oui", ""), false)
	await _settle_frames(3)

	while step_idx < steps.size():
		var s: Dictionary = steps[step_idx]
		if s.has("tool"):
			tools_map[str(s["tool"])] = _json_clone(s.get("result", null))
			step_idx += 1
			continue

		if s.has("type"):
			var pair: Array = s["type"]
			var target_id: String = str(pair[0])
			var text_to_type: String = str(pair[1])
			var ctrl: Control = view.find_control_by_statement_id(target_id)
			if ctrl == null:
				diffs.append("step %d: nothing rendered for input '%s'" % [step_idx, target_id])
				break
			if ctrl.has_method("simulate_type"):
				ctrl.call("simulate_type", text_to_type)
			elif ctrl is LineEdit:
				var le: LineEdit = ctrl as LineEdit
				le.text = text_to_type
				le.text_changed.emit(text_to_type)
			else:
				diffs.append("step %d: control for '%s' is not an Input" % [step_idx, target_id])
				break
			await _settle_frames(3)

		elif s.has("click"):
			var target_id: String = str(s["click"])
			var ctrl: Control = view.find_control_by_statement_id(target_id)
			if ctrl == null:
				diffs.append("step %d: nothing rendered for button '%s'" % [step_idx, target_id])
				break
			if ctrl is BaseButton:
				(ctrl as BaseButton).pressed.emit()
			else:
				diffs.append("step %d: control for '%s' is not a Button" % [step_idx, target_id])
				break
			await _settle_frames(3)

		step_idx += 1

	# Compare expected.events (each expected event checked on the keys it lists; null means absent or null)
	var want_events: Array = expected.get("events", []) if typeof(expected.get("events", null)) == TYPE_ARRAY else []
	var events_ok: bool = want_events.size() == events.size()
	if events_ok:
		for k in range(want_events.size()):
			var w: Dictionary = want_events[k]
			var g: Dictionary = events[k]
			for key in w:
				var gv: Variant = g.get(key, null)
				if not OpenUICoercion.deep_equal(w[key], gv):
					events_ok = false
					break
			if not events_ok:
				break
	if not events_ok:
		diffs.append("events: expected %s, got %s" % [
			OpenUICoercion.stable_stringify(want_events),
			OpenUICoercion.stable_stringify(events),
		])

	# Compare expected.state key by key
	if expected.has("state") and typeof(expected["state"]) == TYPE_DICTIONARY:
		var exp_state: Dictionary = expected["state"]
		var store: OpenUIStore = view.get_store()
		for k in exp_state:
			var got_v: Variant = store.get_val(str(k))
			if not OpenUICoercion.deep_equal(exp_state[k], got_v):
				diffs.append("state %s: expected %s, got %s" % [
					str(k),
					OpenUICoercion.stable_stringify(exp_state[k]),
					OpenUICoercion.stable_stringify(got_v),
				])

	# Compare expected.toolCalls (consecutive identical calls count once)
	if expected.has("toolCalls") and typeof(expected["toolCalls"]) == TYPE_ARRAY:
		var dedup_calls: Array = []
		for c in tool_calls:
			if dedup_calls.is_empty() or not OpenUICoercion.deep_equal(dedup_calls[dedup_calls.size() - 1], c):
				dedup_calls.append(c)
		if not OpenUICoercion.deep_equal(expected["toolCalls"], dedup_calls):
			diffs.append("toolCalls: expected %s, got %s" % [
				OpenUICoercion.stable_stringify(expected["toolCalls"]),
				OpenUICoercion.stable_stringify(dedup_calls),
			])

	# Tear down cleanly
	view.get_parent().remove_child(view)
	view.free()
	await process_frame
	return diffs

# ─── Level 1 Conformance Helpers ─────────────────────────────────────────────

func _read_text(path: String) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	var content: String = f.get_as_text()
	f.close()
	return content

func _list_dirs(path: String) -> Array:
	var out: Array = []
	var da := DirAccess.open(path)
	if da == null:
		return out
	da.list_dir_begin()
	while true:
		var entry: String = da.get_next()
		if entry.is_empty():
			break
		if entry.begins_with("."):
			continue
		if da.current_is_dir():
			out.append(entry)
	da.list_dir_end()
	out.sort()
	return out

func _read_case_files(case_dir: String) -> Dictionary:
	var out: Dictionary = {}
	var da := DirAccess.open(case_dir)
	if da == null:
		return out
	da.list_dir_begin()
	while true:
		var entry: String = da.get_next()
		if entry.is_empty():
			break
		if entry.begins_with(".") or da.current_is_dir():
			continue
		out[entry] = _read_text(case_dir.path_join(entry))
	da.list_dir_end()
	return out

func _evaluate_parse_result(result: OpenUITypes.ParseResult) -> Dictionary:
	var store := OpenUIStore.new()
	store.initialize(result.state_declarations, {})

	var query_map: Dictionary = {}
	for q in result.queries:
		var qi: OpenUITypes.QueryStatementInfo = q
		query_map[qi.statement_id] = qi
	var mutation_set: Dictionary = {}
	for m in result.mutations:
		var mi: OpenUITypes.MutationStatementInfo = m
		mutation_set[mi.statement_id] = true

	var ctx := OpenUIEvaluator.EvalContext.new()
	ctx.compiled_schema = _compiled_schema
	ctx.custom_functions = _custom_functions
	ctx.get_state = func(name: String) -> Variant:
		return store.get_val(name)
	ctx.get_query_result = func(name: String) -> Variant:
		if query_map.has(name):
			var qi: OpenUITypes.QueryStatementInfo = query_map[name]
			return OpenUIEvaluator.evaluate(qi.defaults_ast, ctx) if qi.defaults_ast != null else null
		return null
	ctx.get_mutation_result = func(name: String) -> Variant:
		if mutation_set.has(name):
			return { "status": "idle", "data": null, "error": null }
		return null
	ctx.resolve_ref = func(name: String) -> Variant:
		if query_map.has(name):
			return ctx.get_query_result.call(name)
		if mutation_set.has(name):
			return ctx.get_mutation_result.call(name)
		return null

	var eval_root: OpenUITypes.ElementNode = OpenUIEvaluator.evaluate_root(result, ctx)
	var summary: Dictionary = OpenUIEvaluator.summarize_for_conformance(result, eval_root, ctx)
	ctx.dispose()
	summary["_tree"] = eval_root
	return summary

func _as_sorted_set(arr: Variant) -> Array:
	if typeof(arr) != TYPE_ARRAY:
		return []
	var seen: Dictionary = {}
	for item in (arr as Array):
		seen[str(item)] = true
	var out: Array = seen.keys()
	out.sort()
	return out

func _claims(expected: Array, actual: Array) -> bool:
	var pool: Array = actual.duplicate()
	var sorted_exp: Array = expected.duplicate()
	sorted_exp.sort_custom(func(a: Variant, b: Variant) -> bool:
		var la: int = (a as Dictionary).size() if typeof(a) == TYPE_DICTIONARY else 0
		var lb: int = (b as Dictionary).size() if typeof(b) == TYPE_DICTIONARY else 0
		return la > lb
	)
	for exp_entry in sorted_exp:
		if typeof(exp_entry) != TYPE_DICTIONARY:
			return false
		var ed: Dictionary = exp_entry
		var matched_idx: int = -1
		for i in range(pool.size()):
			var cand: Variant = pool[i]
			if typeof(cand) != TYPE_DICTIONARY:
				continue
			var cd: Dictionary = cand
			var ok: bool = true
			for k in ed:
				var actual_val: Variant = cd[k] if cd.has(k) else null
				if not OpenUICoercion.deep_equal(ed[k], actual_val):
					ok = false
					break
			if ok:
				matched_idx = i
				break
		if matched_idx == -1:
			return false
		pool.remove_at(matched_idx)
	return true

func _compare_field(key: String, want: Variant, got: Variant) -> bool:
	match key:
		"errors":
			if typeof(want) != TYPE_ARRAY or typeof(got) != TYPE_ARRAY:
				return false
			return (want as Array).size() == (got as Array).size() and _claims(want, got)
		"errorObjects":
			if typeof(want) != TYPE_ARRAY or typeof(got) != TYPE_ARRAY:
				return false
			return _claims(want, got)
		"unresolved", "orphans":
			return OpenUICoercion.deep_equal(_as_sorted_set(want), _as_sorted_set(got))
		_:
			return OpenUICoercion.deep_equal(want, got)

func _check_case(case_id: String, expected: Dictionary, result: OpenUITypes.ParseResult, statements: Variant = null) -> Array:
	var actual: Dictionary = _evaluate_parse_result(result)
	if statements != null:
		actual["statements"] = statements

	var diffs: Array = []
	var keys: Array = ["root", "errors", "unresolved", "orphans", "incomplete", "state", "statements", "errorObjects"]
	for k in keys:
		if not expected.has(k) and k in OPTIONAL_KEYS:
			continue
		var want: Variant = expected.get(k, null)
		var got: Variant = actual.get(k, null)
		if not _compare_field(k, want, got):
			diffs.append("%s: expected %s, got %s" % [
				k,
				OpenUICoercion.stable_stringify(want),
				OpenUICoercion.stable_stringify(got),
			])

	# Roundtrip check for *-roundtrip-* cases
	if case_id.contains("-roundtrip-") and actual.get("_tree", null) != null:
		var tree: OpenUITypes.ElementNode = actual["_tree"]
		var serialized: String = OpenUISerialize.json_to_openui(tree, _compiled_schema)
		var re_parsed: OpenUITypes.ParseResult = OpenUIParser.parse(serialized, _compiled_schema)
		var again: Dictionary = _evaluate_parse_result(re_parsed)
		if not OpenUICoercion.deep_equal(again["root"], expected.get("root", null)):
			diffs.append("roundtrip: %s parsed to %s" % [
				JSON.stringify(serialized),
				OpenUICoercion.stable_stringify(again["root"]),
			])

	return diffs

func _run_program(case_id: String, files: Dictionary) -> Array:
	var expected: Variant = JSON.parse_string(files.get("expected.json", ""))
	if typeof(expected) != TYPE_DICTIONARY:
		return ["invalid expected.json"]
	var exp_dict: Dictionary = expected

	# Streaming fixture
	if files.has("chunks.json"):
		var chunks: Variant = JSON.parse_string(files["chunks.json"])
		if typeof(chunks) != TYPE_ARRAY:
			return ["invalid chunks.json"]
		var chunk_arr: Array = chunks
		var sp := OpenUIParser.create_stream_parser(_compiled_schema)
		for i in range(chunk_arr.size()):
			sp.push(str(chunk_arr[i]), i == chunk_arr.size() - 1)
		var diffs: Array = []
		for d in _check_case(case_id, exp_dict, sp.get_result(true)):
			diffs.append("streamed %s" % str(d))
		var joined: String = "".join(PackedStringArray(chunk_arr))
		for d in _check_case(case_id, exp_dict, OpenUIParser.parse(joined, _compiled_schema)):
			diffs.append("batch %s" % str(d))
		return diffs

	# Editing fixture
	if files.has("patch.oui"):
		var merged: String = OpenUIMerge.merge_statements(files.get("input.oui", ""), files["patch.oui"])
		var statements: Array = []
		for line in merged.split("\n"):
			var m: RegExMatch = _stmt_line_re.search(line)
			if m != null:
				statements.append(m.get_string(1))
		return _check_case(case_id, exp_dict, OpenUIParser.parse(merged, _compiled_schema), statements)

	# Standard program fixture
	return _check_case(case_id, exp_dict, OpenUIParser.parse(files.get("input.oui", ""), _compiled_schema))

func _run_validation(raw_json: String) -> Dictionary:
	var parsed: Variant = JSON.parse_string(raw_json)
	if typeof(parsed) != TYPE_DICTIONARY:
		return { "total": 0, "passed": 0, "diffs": ["invalid validation.json"] }
	var cases: Array = (parsed as Dictionary).get("cases", [])
	var diffs: Array = []
	var ok_count: int = 0
	for i in range(cases.size()):
		var c: Dictionary = cases[i]
		var rules: Array = OpenUIValidationRules.parse_structured_rules(c.get("rules", {}))
		var val: Variant = c.get("value", null)
		var want_valid: bool = bool(c.get("valid", false))
		var err: Variant = OpenUIValidationRules.validate(val, rules)
		var got_valid: bool = (err == null)
		if got_valid == want_valid:
			ok_count += 1
		else:
			diffs.append("case %d rules=%s value=%s: expected valid=%s, got err=%s" % [
				i,
				OpenUICoercion.stable_stringify(c.get("rules", {})),
				OpenUICoercion.stable_stringify(val),
				str(want_valid),
				str(err),
			])
	return { "total": cases.size(), "passed": ok_count, "diffs": diffs }
