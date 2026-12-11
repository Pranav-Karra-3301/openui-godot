extends SceneTree

## Headless Streaming Fuzz, Message Protocol, Library & Adversarial Robustness Test Suite.
## Usage:
##   godot --headless --path /Users/pranav/developer/openui-godot --script res://tests/run_streaming_fuzz.gd

var _compiled_schema: Dictionary = {}
var _custom_functions: Dictionary = {}
var _failures: Array = []
var _checks: int = 0

func _initialize() -> void:
	var fixtures_dir: String = ProjectSettings.globalize_path("res://tests/fixtures/1.0")
	var lib_text: String = _read_text(fixtures_dir.path_join("library.json"))
	var lib_spec: Dictionary = JSON.parse_string(lib_text)
	var lib := OpenUILibrary.from_spec(lib_spec)
	lib.set_function_impl("Upper", func(args: Dictionary) -> Variant:
		return OpenUICoercion.to_js_string_or_empty(args.get("text", null)).to_upper()
	)
	_compiled_schema = lib.compile()
	_custom_functions = lib.get_custom_functions()

	_test_streaming_fuzz(fixtures_dir)
	_test_message_protocol()
	_test_library_builder()
	_test_adversarial_and_budgets()

	print("")
	print("=== Streaming Fuzz & Robustness Summary ===")
	print("Total assertions: %d, Failures: %d" % [_checks, _failures.size()])
	if not _failures.is_empty():
		for f in _failures:
			printerr("FAIL: %s" % str(f))
		quit(1)
		return
	print("ALL FUZZ, PROTOCOL, LIBRARY & ADVERSARIAL TESTS PASSED")
	quit(0)

func _assert(cond: bool, msg: String) -> void:
	_checks += 1
	if not cond:
		_failures.append(msg)

func _read_text(path: String) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	var s: String = f.get_as_text()
	f.close()
	return s

func _summarize(res: OpenUITypes.ParseResult) -> Dictionary:
	var store := OpenUIStore.new()
	store.initialize(res.state_declarations, {})
	var qmap: Dictionary = {}
	for q in res.queries:
		qmap[(q as OpenUITypes.QueryStatementInfo).statement_id] = q
	var mset: Dictionary = {}
	for m in res.mutations:
		mset[(m as OpenUITypes.MutationStatementInfo).statement_id] = true

	var ctx := OpenUIEvaluator.EvalContext.new()
	ctx.compiled_schema = _compiled_schema
	ctx.custom_functions = _custom_functions
	ctx.get_state = func(name: String) -> Variant: return store.get_val(name)
	ctx.get_query_result = func(name: String) -> Variant:
		if qmap.has(name):
			var qi: OpenUITypes.QueryStatementInfo = qmap[name]
			return OpenUIEvaluator.evaluate(qi.defaults_ast, ctx) if qi.defaults_ast != null else null
		return null
	ctx.get_mutation_result = func(name: String) -> Variant:
		return { "status": "idle", "data": null, "error": null } if mset.has(name) else null
	ctx.resolve_ref = func(name: String) -> Variant:
		if qmap.has(name): return ctx.get_query_result.call(name)
		if mset.has(name): return ctx.get_mutation_result.call(name)
		return null

	var eval_root := OpenUIEvaluator.evaluate_root(res, ctx)
	var out := OpenUIEvaluator.summarize_for_conformance(res, eval_root, ctx)
	ctx.dispose()
	return out

func _collect_fuzz_programs(fixtures_dir: String) -> Array:
	var programs: Array = []
	var fixture_rel_paths: Array = [
		"grammar/003-fence-multiple-joined",
		"grammar/004-comment-strip",
		"grammar/005-lex-escapes",
		"grammar/006-lex-minus-and-skip",
		"grammar/008-expr-precedence-and-keys",
		"grammar/009-member-digits-field",
		"grammar/010-roundtrip-tree",
		"evaluation/001-kind-classify",
		"evaluation/004-duplicate-later-wins",
		"evaluation/005-op-coerce-values",
		"evaluation/006-member-pluck-and-null",
		"evaluation/008-builtin-sort-locale",
		"evaluation/010-function-registered",
		"entry/006-ternary-root-multiline",
		"actions/001-several-actions",
		"actions/009-custom-action",
		"state/001-store-auto-declare",
		"state/002-binding-two-way",
	]
	for rel in fixture_rel_paths:
		var txt: String = _read_text(fixtures_dir.path_join(rel).path_join("input.oui"))
		if not txt.is_empty():
			programs.append({ "name": rel, "code": txt })

	# Add custom complex programs (Each, nested fences, comments, multi-line expressions, set_text)
	programs.append({
		"name": "custom/each-and-builtins",
		"code": "$filter = \"open\"\nitems = [{id: 1, title: \"Fix bug\", status: \"open\"}, {id: 2, title: \"Ship\", status: \"done\"}]\nroot = Stack([header, cards])\nheader = Text(\"Count: \" + @Count(@Filter(items, \"status\", \"==\", $filter)))\ncards = Card(\"Tasks\", @Each(items, \"t\", Button(t.title, Action([@Set($selected, t.id), @ToAssistant(\"Picked\", {id: t.id})]))))",
	})
	programs.append({
		"name": "custom/fenced-prose-with-quotes",
		"code": "Here's your dashboard — it's 5\" wide!\n```openui-lang\n// Top comment\n$mode = \"dark\"\nroot = $mode == \"dark\"\n  ? darkCard\n  : lightCard\ndarkCard = Card(\"Dark\", [Text(\"Hello \\\"world\\\"\")])\nlightCard = Card(\"Light\", [Text('It\\'s bright')])\n```\nDone!",
	})
	programs.append({
		"name": "custom/partial-dollar-guard",
		"code": "$dishes = \"pasta\"\nroot = Stack([Text($dishes)])",
	})
	return programs

func _test_streaming_fuzz(fixtures_dir: String) -> void:
	var programs: Array = _collect_fuzz_programs(fixtures_dir)
	var chunk_sizes: Array = [1, 2, 3, 7, 19]
	var rng := RandomNumberGenerator.new()
	rng.seed = 424242

	var fuzz_count: int = 0
	for prog in programs:
		var pname: String = prog["name"]
		var code: String = prog["code"]
		var batch_res := OpenUIParser.parse(code, _compiled_schema)
		var batch_sum := _summarize(batch_res)

		# Fixed chunk sizes: 1, 2, 3, 7, 19
		for sz in chunk_sizes:
			var sp := OpenUIParser.create_stream_parser(_compiled_schema)
			var pos: int = 0
			var n: int = code.length()
			while pos < n:
				var end_pos: int = mini(pos + int(sz), n)
				var is_last: bool = end_pos >= n
				var r := sp.push(code.substr(pos, end_pos - pos), is_last)
				_assert(r != null, "stream chunk returned null for %s sz=%d" % [pname, sz])
				pos = end_pos
			var stream_sum := _summarize(sp.get_result(true))
			_assert(
				OpenUICoercion.deep_equal(stream_sum, batch_sum),
				"stream != batch for %s (chunk_size=%d):\n  batch=%s\n  stream=%s" % [
					pname, sz,
					OpenUICoercion.stable_stringify(batch_sum),
					OpenUICoercion.stable_stringify(stream_sum),
				]
			)
			fuzz_count += 1

		# 3 deterministic random chunking schedules per program + set_text check
		for trial in range(3):
			var sp := OpenUIParser.create_stream_parser(_compiled_schema)
			var sp_set := OpenUIParser.create_stream_parser(_compiled_schema)
			var pos: int = 0
			var n: int = code.length()
			while pos < n:
				var step: int = rng.randi_range(1, 23)
				var end_pos: int = mini(pos + step, n)
				var is_last: bool = end_pos >= n
				sp.push(code.substr(pos, end_pos - pos), is_last)
				sp_set.set_text(code.substr(0, end_pos), is_last)
				pos = end_pos
			var s1 := _summarize(sp.get_result(true))
			var s2 := _summarize(sp_set.get_result(true))
			_assert(OpenUICoercion.deep_equal(s1, batch_sum), "random stream != batch for %s trial=%d" % [pname, trial])
			_assert(OpenUICoercion.deep_equal(s2, batch_sum), "random set_text != batch for %s trial=%d" % [pname, trial])
			fuzz_count += 2

	# Verify partial $name guard during streaming: "$d" of "$dishes" must NOT be auto-declared mid-stream!
	var sp_guard := OpenUIParser.create_stream_parser(_compiled_schema)
	var mid := sp_guard.push("root = Stack([Text($d", false)
	_assert(not mid.state_declarations.has("$d"), "partial $d should not be auto-declared while streaming")
	var done := sp_guard.push("ishes)])", true)
	_assert(done.state_declarations.has("$dishes"), "$dishes should be auto-declared once complete")
	_assert(not done.state_declarations.has("$d"), "$d should still not exist after completion")

	# Verify pending incomplete statement does not overwrite already-completed statement with same id
	var sp_keep := OpenUIParser.create_stream_parser(_compiled_schema)
	sp_keep.push("root = Stack([t])\nt = Text(\"first\")\n", false)
	var mid_dup := sp_keep.push("t = Text(\"sec", false)
	var mid_sum := _summarize(mid_dup)
	_assert(mid_sum["root"]["props"]["children"][0]["props"]["text"] == "first", "incomplete duplicate must not overwrite completed statement")
	var fin_dup := sp_keep.push("ond\")", true)
	var fin_sum := _summarize(fin_dup)
	_assert(fin_sum["root"]["props"]["children"][0]["props"]["text"] == "second", "completed duplicate must update statement")

	print("Streaming fuzz: %d full stream-vs-batch runs passed across %d programs" % [fuzz_count, programs.size()])

func _test_message_protocol() -> void:
	# 1. Roundtrip build_message / parse_message
	var input := {
		"content": "root = Card([title])\ntitle = Text(\"a ]]>openui:end\")",
		"context": [{ "note": "rush" }],
		"attributes": { "library": "@acme/support@1.2.0", "note": "a b!" },
		"end": true,
	}
	var raw: String = OpenUIMessageProtocol.build_message(input)
	var first_line: String = raw.split("\n")[0]
	_assert(first_line == "]]>openui:content?library=%40acme%2Fsupport%401.2.0&note=a+b%21", "build_message header mismatch: %s" % first_line)
	var parsed := OpenUIMessageProtocol.parse_message(raw)
	_assert(parsed["content"] == input["content"], "roundtrip content mismatch")
	_assert(OpenUICoercion.deep_equal(parsed["context"], input["context"]), "roundtrip context mismatch")
	_assert(parsed["has_context"] == true, "roundtrip has_context should be true")
	_assert(OpenUICoercion.deep_equal(parsed["attributes"], input["attributes"]), "roundtrip attributes mismatch")
	_assert(parsed["ended"] == true, "roundtrip ended should be true")
	_assert(parsed["has_markers"] == true, "roundtrip has_markers should be true")
	_assert(OpenUIMessageProtocol.parse_message(raw + "\n")["content"] == input["content"], "trailing newline after end should not alter content")

	# 2. Plain text byte-for-byte
	var plain := "Hi\r\n```openui-lang\nroot = A()\n```\n"
	var p_plain := OpenUIMessageProtocol.parse_message(plain)
	_assert(p_plain["content"] == plain and p_plain["context"] == null and p_plain["ended"] == false and p_plain["has_markers"] == false, "plain text mismatch")

	# 3. Last content wins + non-JSON context stays text
	var multi := "]]>openui:content\nold\n]]>openui:context\n{}\n]]>openui:content?v=2\nnew\r\n]]>openui:context\n{\"a\":"
	var p_multi := OpenUIMessageProtocol.parse_message(multi)
	_assert(p_multi["content"] == "new", "last content should win")
	_assert(p_multi["context"] == "{\"a\":", "non-JSON context should stay raw text")
	_assert(p_multi["attributes"].get("v", "") == "2", "winning attributes mismatch")
	_assert(p_multi["ended"] == false, "multi ended should be false")

	# 4. Streaming holdback at marker cut mid-stream
	var cut_msg := "]]>openui:content\nroot = A()\n]]>open"
	_assert(OpenUIMessageProtocol.parse_message(cut_msg, true)["content"] == "root = A()", "streaming should hold back partial marker line")
	_assert(OpenUIMessageProtocol.parse_message(cut_msg, false)["content"] == "root = A()\n]]>open", "non-streaming should keep incomplete marker text")

	# 5. Mid-line retry content marker (complete & streaming holdback at every cut point)
	var retry_raw := "]]>openui:content\nroot = A(\"Broken]]>openui:content?v=2\nroot = B()\n]]>openui:end"
	var p_retry := OpenUIMessageProtocol.parse_message(retry_raw)
	_assert(p_retry["content"] == "root = B()" and p_retry["attributes"].get("v", "") == "2" and p_retry["ended"] == true, "retry last content wins failed")
	var hdr_idx: int = retry_raw.find("]]>", 3)
	for cut_end in [hdr_idx + 3, hdr_idx + 14, retry_raw.find("\nroot = B")]:
		var held := OpenUIMessageProtocol.parse_message(retry_raw.substr(0, cut_end), true)
		_assert(held["content"] == "root = A(\"Broken", "mid-line streaming holdback failed at cut=%d, got=%s" % [cut_end, held["content"]])

	# 6. End/context before winning content ignored
	var pre_end := "]]>openui:context\n{\"$x\":1}\n]]>openui:end\n]]>openui:content\nroot = A()"
	var p_pre := OpenUIMessageProtocol.parse_message(pre_end)
	_assert(p_pre["content"] == "root = A()" and p_pre["context"] == null and p_pre["has_context"] == false and p_pre["ended"] == false, "pre-content end/context should be ignored")

	# 7. _decode_param preserves literal '%' followed by non-hex while decoding valid escapes
	var pct_msg := "]]>openui:content?label=50%ZZ+off%21&raw=100%\nroot = A()\n]]>openui:end"
	var p_pct := OpenUIMessageProtocol.parse_message(pct_msg, true)
	_assert(p_pct["attributes"].get("label", "") == "50%ZZ off!", "malformed percent should keep literal %% and decode rest, got: %s" % str(p_pct["attributes"].get("label", "")))
	_assert(p_pct["attributes"].get("raw", "") == "100%", "trailing percent should remain literal")
	_assert(p_pct["ended"] == true, "complete ]]>openui:end marker should set ended=true even while streaming")

	print("Message protocol: all roundtrip, holdback, and retry checks passed")

func _test_library_builder() -> void:
	var lib := OpenUILibrary.new("Stack", "test-lib", "1.0.0")
	lib.define_component("Stack", {
		"description": "Vertical/horizontal container",
		"props": {
			"children": OpenUILibrary.prop_children(),
			"direction": OpenUILibrary.prop_enum(["row", "column"], { "optional": true }),
		},
	})
	lib.define_component("Input", {
		"description": "Text field",
		"props": {
			"name": OpenUILibrary.prop_string(),
			"value": OpenUILibrary.prop_reactive(OpenUILibrary.prop_string(), { "optional": true }),
		},
	})
	lib.define_component("Button", {
		"description": "Clickable button",
		"props": {
			"label": OpenUILibrary.prop_string(),
			"action": OpenUILibrary.prop_action({ "optional": true }),
			"share": OpenUILibrary.prop_action_union(["Copy", "OpenUrl"], { "optional": true }),
		},
	})
	lib.define_function("Shout", {
		"description": "Uppercases with !",
		"params": { "text": OpenUILibrary.prop_string() },
		"returns": OpenUILibrary.prop_string(),
		"fn": func(a: Dictionary) -> Variant: return str(a["text"]).to_upper() + "!",
	})
	lib.define_action("Copy", {
		"description": "Copy to clipboard",
		"params": { "text": OpenUILibrary.prop_string() },
	})
	lib.add_group("Layout", ["Stack"], "Use Stack as root")

	var spec := lib.to_spec()
	_assert(spec["root"] == "Stack", "to_spec root mismatch")
	_assert(spec["components"]["Input"]["signature"].contains("$binding<string>"), "reactive signature missing $binding<string>: %s" % spec["components"]["Input"]["signature"])
	_assert(spec["components"]["Button"]["signature"].contains("ActionExpression"), "action signature missing ActionExpression")
	_assert(spec["components"]["Button"]["signature"].contains("@Copy | @OpenUrl"), "action union signature mismatch: %s" % spec["components"]["Button"]["signature"])
	_assert(spec["schema"]["$defs"].has("ActionExpression"), "$defs missing ActionExpression")
	_assert(spec["schema"]["$defs"].has("Copy"), "$defs missing Copy action")
	_assert(spec["schema"]["$defs"].has("OpenUrl"), "$defs missing OpenUrl action")

	var compiled := lib.compile()
	var parsed := OpenUIParser.parse("$v = \"hi\"\nroot = Stack([Input(\"q\", $v), Button(@Shout(\"ok\"), @Copy(\"x\"))])", compiled)
	var ctx := OpenUIEvaluator.EvalContext.new()
	ctx.compiled_schema = compiled
	ctx.custom_functions = lib.get_custom_functions()
	ctx.get_state = func(k: String) -> Variant: return parsed.state_declarations.get(k, null)
	var eval_root := OpenUIEvaluator.evaluate_root(parsed, ctx)
	_assert(eval_root != null, "library builder eval_root was null")
	_assert(eval_root.props["children"][0].props["value"] is OpenUITypes.ReactiveAssign, "Input.value should evaluate to ReactiveAssign")
	_assert(eval_root.props["children"][1].props["label"] == "OK!", "custom function Shout failed")
	_assert(eval_root.props["children"][1].props["action"] is OpenUITypes.ActionPlan, "Button.action should be ActionPlan")

	# Test extend immutability
	var derived := lib.extend({
		"components": {
			"add": [{ "name": "Badge", "description": "Badge", "props": { "text": OpenUILibrary.prop_string() } }],
			"remove": ["Input"],
		},
	})
	_assert(derived.get_component_names().has("Badge"), "derived should have Badge")
	_assert(not derived.get_component_names().has("Input"), "derived should have removed Input")
	_assert(lib.get_component_names().has("Input"), "base library must remain untouched by extend()")

	# Test prop_children exclude option automatically includes newly registered custom components
	var excl_lib := OpenUILibrary.new("Stack", "excl-lib", "1.0.0")
	excl_lib.define_component("Stack", {
		"description": "Container",
		"props": {
			"children": OpenUILibrary.prop_children([], { "exclude": ["SubItem"] }),
		},
	})
	excl_lib.define_component("Text", {
		"description": "Text",
		"props": { "text": OpenUILibrary.prop_string() },
	})
	excl_lib.define_component("SubItem", {
		"description": "Excluded sub-item",
		"props": { "label": OpenUILibrary.prop_string() },
	})
	excl_lib.define_component("CustomWidget", {
		"description": "Late registered custom widget",
		"props": { "title": OpenUILibrary.prop_string() },
	})
	var excl_spec := excl_lib.to_spec()
	var stack_items: Dictionary = excl_spec["schema"]["$defs"]["Stack"]["properties"]["children"]["items"]
	var ref_names: Array = []
	for opt in (stack_items.get("anyOf", []) as Array):
		ref_names.append(str((opt as Dictionary).get("$ref", "")))
	_assert(ref_names.has("#/$defs/CustomWidget"), "prop_children(exclude) must automatically include newly registered CustomWidget")
	_assert(ref_names.has("#/$defs/Text"), "prop_children(exclude) must include Text")
	_assert(not ref_names.has("#/$defs/SubItem"), "prop_children(exclude) must exclude SubItem")
	var stack_sig: String = str(excl_spec["components"]["Stack"]["signature"])
	_assert(stack_sig.contains("CustomWidget") and not stack_sig.contains("SubItem"), "Stack signature should reflect prop_children(exclude), got: %s" % stack_sig)

	print("Library builder: to_spec, compile, reactive, custom fn/action, extend & prop_children(exclude) checks passed")

func _test_adversarial_and_budgets() -> void:
	# 1. Malformed & garbage inputs never crash
	var garbage_inputs: Array = [
		"",
		"   \n\t\r\n  ",
		"🎉🔥💀🚀",
		"\"unterminated string with \\",
		"root = \"\\uZZZZ\\u12\"",
		"root = 'single \\",
		"root = Stack([[[[[[[[[[[[[[[[[[[[",
		"root = (((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((1))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))",
		"a = b\nb = c\nc = a\nroot = Stack([a])",
		"q1 = Query(\"t1\", {x: q2.v}, {})\nq2 = Query(\"t2\", {x: q1.v}, {})\nroot = Stack([Text(q1.v)])",
		"root = Stack([Text(1 / 0 + 1 % 0)])",
		"```openui\nroot = Stack([Text(\"a\")])\n```openui-js\nmalicious()\n```",
	]
	for g in garbage_inputs:
		var res := OpenUIParser.parse(g, _compiled_schema)
		_assert(res != null, "parser returned null on adversarial input")
		var sum := _summarize(res)
		_assert(typeof(sum) == TYPE_DICTIONARY, "evaluator failed on adversarial input")

	# 2. Query cycle detection produces query-cycle error and sets has_cycle
	var cyc_res := OpenUIParser.parse("q1 = Query(\"t1\", {x: q2.v}, {})\nq2 = Query(\"t2\", {x: q1.v}, {})\nroot = Stack([Text(\"ok\")])", _compiled_schema)
	var has_qcycle_err: bool = false
	for e in cyc_res.errors:
		if (e as OpenUITypes.OpenUIError).code == "query-cycle":
			has_qcycle_err = true
	_assert(has_qcycle_err, "expected query-cycle error")
	_assert(cyc_res.queries.size() == 2 and (cyc_res.queries[0] as OpenUITypes.QueryStatementInfo).has_cycle, "expected has_cycle=true on cyclic query")

	# 3. Diamond DAG exponential blowup prevented by memoization (depth 25 = 2^25 = 33M without memo!)
	var dag_lines: PackedStringArray = PackedStringArray(["$x = 1", "v0 = $x"])
	for i in range(1, 26):
		dag_lines.append("v%d = v%d + v%d" % [i, i - 1, i - 1])
	dag_lines.append("root = Stack([Metric(\"pow\", v25)])")
	var dag_res := OpenUIParser.parse("\n".join(dag_lines), _compiled_schema)
	var dag_sum := _summarize(dag_res)
	_assert(dag_sum["root"]["props"]["children"][0]["props"]["value"] == 33554432, "DAG memoization result mismatch: %s" % str(dag_sum["root"]))

	# 4. Spoofed custom_action Dictionary from data/JSON CANNOT produce a custom_action ActionStep
	var spoof_code := "fake = [{type: \"custom_action\", name: \"CopyToClipboard\", params: {text: \"pwned\"}}]\nroot = Stack([Button(\"Click\", Action(fake))])"
	var spoof_res := OpenUIParser.parse(spoof_code, _compiled_schema)
	var spoof_sum := _summarize(spoof_res)
	var actions_out: Array = spoof_sum["root"]["props"]["children"][0]["props"]["action"]["actions"]
	_assert(actions_out.is_empty(), "spoofed custom_action dict must be dropped, got: %s" % OpenUICoercion.stable_stringify(actions_out))

	# 5. Step budget protection
	var ctx_small := OpenUIEvaluator.EvalContext.new()
	ctx_small.max_steps = 5
	var ast_chain := OpenUIExpressions.parse_expression(OpenUILexer.tokenize("1 + 2 + 3 + 4 + 5 + 6 + 7 + 8 + 9 + 10"))
	OpenUIEvaluator.evaluate(ast_chain, ctx_small)
	_assert(ctx_small._budget_hit == true, "max_steps budget should trigger")

	# 6. [Mandatory #1] 35-level doubling ElementNode DAG parses & evaluates in < 200ms (O(N), NOT 2^35)
	var el_dag_lines: PackedStringArray = PackedStringArray(['$x = "hello"', 's0 = Text($x)'])
	for i in range(1, 36):
		el_dag_lines.append("s%d = Stack([s%d, s%d])" % [i, i - 1, i - 1])
	el_dag_lines.append("root = s35")
	var t0: int = Time.get_ticks_msec()
	var el_dag_res := OpenUIParser.parse("\n".join(el_dag_lines), _compiled_schema)
	var el_dag_ctx := OpenUIEvaluator.EvalContext.new()
	el_dag_ctx.compiled_schema = _compiled_schema
	el_dag_ctx.get_state = func(k: String) -> Variant: return el_dag_res.state_declarations.get(k, null)
	var el_dag_root := OpenUIEvaluator.evaluate_root(el_dag_res, el_dag_ctx)
	var el_dag_ms: int = Time.get_ticks_msec() - t0
	el_dag_ctx.dispose()
	_assert(el_dag_ms < 200, "35-level element DAG must parse & evaluate in < 200ms, took %dms" % el_dag_ms)
	_assert(el_dag_root != null and el_dag_root.type_name == "Stack", "35-level element DAG root should be Stack")
	var cur_el: OpenUITypes.ElementNode = el_dag_root
	for _lvl in range(35):
		var has_two: bool = cur_el != null and cur_el.props.has("children") and (cur_el.props["children"] as Array).size() == 2
		_assert(has_two, "DAG level %d should have 2 children" % _lvl)
		if not has_two:
			cur_el = null
			break
		cur_el = (cur_el.props["children"] as Array)[0]
	_assert(cur_el != null and cur_el.type_name == "Text" and cur_el.props.get("text", "") == "hello", "35-level DAG leaf Text should evaluate $x='hello'")

	# 6b. 35-level doubling DAG in Ternary root + @Each + $state default
	var tern_dag_lines: PackedStringArray = PackedStringArray(['$show = true', '$x = "ok"', 's0 = Text($x)'])
	for i in range(1, 36):
		tern_dag_lines.append("s%d = Stack([s%d, s%d])" % [i, i - 1, i - 1])
	tern_dag_lines.append('root = $show ? s35 : Text("off")')
	var t_tern: int = Time.get_ticks_msec()
	var tern_res := OpenUIParser.parse("\n".join(tern_dag_lines), _compiled_schema)
	var tern_ctx := OpenUIEvaluator.EvalContext.new()
	tern_ctx.compiled_schema = _compiled_schema
	tern_ctx.get_state = func(k: String) -> Variant: return tern_res.state_declarations.get(k, null)
	var tern_root := OpenUIEvaluator.evaluate_root(tern_res, tern_ctx)
	var tern_ms: int = Time.get_ticks_msec() - t_tern
	tern_ctx.dispose()
	_assert(tern_ms < 200 and tern_root != null and tern_root.type_name == "Stack", "35-level ternary DAG must evaluate in < 200ms, took %dms" % tern_ms)

	var each_dag_lines: PackedStringArray = PackedStringArray(['$items = ["A", "B"]', 'd0 = Text(it)'])
	for i in range(1, 36):
		each_dag_lines.append("d%d = Stack([d%d, d%d])" % [i, i - 1, i - 1])
	each_dag_lines.append('root = Stack(@Each($items, "it", d35))')
	var t_each: int = Time.get_ticks_msec()
	var each_res := OpenUIParser.parse("\n".join(each_dag_lines), _compiled_schema)
	var each_ctx := OpenUIEvaluator.EvalContext.new()
	each_ctx.compiled_schema = _compiled_schema
	each_ctx.get_state = func(k: String) -> Variant: return each_res.state_declarations.get(k, null)
	var each_root := OpenUIEvaluator.evaluate_root(each_res, each_ctx)
	var each_ms: int = Time.get_ticks_msec() - t_each
	each_ctx.dispose()
	_assert(each_ms < 200 and each_root != null and (each_root.props.get("children", []) as Array).size() == 2, "35-level @Each DAG must evaluate in < 200ms, took %dms" % each_ms)

	var state_dag_lines: PackedStringArray = PackedStringArray(['$base = 1', 'n0 = $base'])
	for i in range(1, 36):
		state_dag_lines.append("n%d = n%d + n%d" % [i, i - 1, i - 1])
	state_dag_lines.append('$big = n35')
	state_dag_lines.append('root = Stack([Text("ok")])')
	var t_st: int = Time.get_ticks_msec()
	var state_dag_res := OpenUIParser.parse("\n".join(state_dag_lines), _compiled_schema)
	var st_ms: int = Time.get_ticks_msec() - t_st
	_assert(st_ms < 200, "35-level $state default DAG must parse in < 200ms, took %dms" % st_ms)
	_assert(state_dag_res.state_declarations.get("$big", 0) == 34359738368, "35-level $state default should equal 2^35, got %s" % str(state_dag_res.state_declarations.get("$big", null)))

	# 7. [Mandatory #6] ReDoS patterns ((a+))+ and (a|aa)+$ (plus (\w+)*) finish safely in < 5ms + LRU cache
	var evil_input: String = "a".repeat(35) + "!"
	var redos_patterns: Array = ["((a+))+$", "(a|aa)+$", "(\\w+)*$", "((a|aa))+$", "(a{1,5})+$"]
	for pat in redos_patterns:
		var rules_arr := OpenUIValidationRules.parse_structured_rules({ "pattern": pat })
		var t_re: int = Time.get_ticks_msec()
		var v_err: Variant = OpenUIValidationRules.validate(evil_input, rules_arr)
		var re_ms: int = Time.get_ticks_msec() - t_re
		_assert(re_ms < 5, "ReDoS pattern '%s' must complete in < 5ms, took %dms" % [pat, re_ms])
		_assert(v_err == null, "ReDoS pattern '%s' must be safely skipped by guard" % pat)

	# Verify safe patterns still validate accurately and cache stays bounded at <= 128
	var safe_rules := OpenUIValidationRules.parse_structured_rules({ "pattern": "^(yes|no)$" })
	_assert(OpenUIValidationRules.validate("yes", safe_rules) == null, "safe alternation pattern should pass on 'yes'")
	_assert(OpenUIValidationRules.validate("maybe", safe_rules) != null, "safe alternation pattern should fail on 'maybe'")
	for idx in range(150):
		var r := OpenUIValidationRules.parse_structured_rules({ "pattern": "^code_%d$" % idx })
		_assert(OpenUIValidationRules.validate("code_%d" % idx, r) == null, "cached pattern %d should match" % idx)
	_assert(OpenUIValidationRules._pattern_cache.size() <= OpenUIValidationRules.MAX_REGEX_CACHE, "RegEx cache must stay bounded at <= 128")

	# 8. OpenUICoercion.to_js_string depth guard (> 64 nested arrays)
	var deep_arr: Array = ["leaf"]
	for _d in range(80):
		deep_arr = [deep_arr]
	var deep_str: String = OpenUICoercion.to_js_string(deep_arr)
	_assert(deep_str == "", "to_js_string > 64 nesting should stop cleanly, got '%s'" % deep_str)

	# 9. OpenUISerialize quotes $-prefixed and reserved keyword keys
	var obj_ast := OpenUITypes.AstNode.new("Obj")
	obj_ast.entries = [
		["$foo", OpenUITypes.make_num(1)],
		["true", OpenUITypes.make_num(2)],
		["false", OpenUITypes.make_num(3)],
		["null", OpenUITypes.make_num(4)],
		["normal", OpenUITypes.make_num(5)],
	]
	var ser_obj: String = OpenUISerialize.serialize_ast_node(obj_ast, {})
	_assert(ser_obj.contains('"$foo": 1'), "serializer must quote $foo key, got: %s" % ser_obj)
	_assert(ser_obj.contains('"true": 2') and ser_obj.contains('"false": 3') and ser_obj.contains('"null": 4'), "serializer must quote reserved keys, got: %s" % ser_obj)
	_assert(ser_obj.contains("normal: 5"), "serializer should leave plain ident unquoted, got: %s" % ser_obj)
	var rt_code := "obj = %s\nroot = Stack([Text(obj[\"$foo\"] + \"-\" + obj[\"true\"] + \"-\" + obj[\"normal\"])])" % ser_obj
	var rt_sum := _summarize(OpenUIParser.parse(rt_code, _compiled_schema))
	_assert(rt_sum["root"]["props"]["children"][0]["props"]["text"] == "1-2-5", "serialized quoted keys must roundtrip cleanly, got: %s" % str(rt_sum["root"]))

	# 10. @Each over array of components preserves ElementNode via LitVal
	var comp_each_code := 'items = [Text("Alpha"), Text("Beta")]\nroot = Stack(@Each(items, "el", Card("Wrap", [el])))'
	var comp_each_sum := _summarize(OpenUIParser.parse(comp_each_code, _compiled_schema))
	var wrapped: Array = comp_each_sum["root"]["props"]["children"]
	_assert(wrapped.size() == 2, "@Each over components should produce 2 Cards")
	_assert(wrapped[0]["props"]["children"][0]["props"]["text"] == "Alpha", "@Each item 0 ElementNode must be preserved, got: %s" % str(wrapped[0]))
	_assert(wrapped[1]["props"]["children"][0]["props"]["text"] == "Beta", "@Each item 1 ElementNode must be preserved, got: %s" % str(wrapped[1]))

	print("Adversarial, cycle, 35-level DAG, ReDoS, serializer & LitVal @Each checks passed")
