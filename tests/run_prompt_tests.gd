extends SceneTree

## Headless Test Suite for Pure-GDScript OpenUIPrompt Generator.
## Verifies OpenUIPrompt.generate(), OpenUIPrompt.generate_cloud_config(), and
## OpenUIPrompt.validate_chat_library() on tests/fixtures/1.0/library.json and
## OpenUIStandardLibrary, plus exact byte-for-byte parity against @openuidev/lang-core.
##
## Run with:
##   godot --headless --path /Users/pranav/developer/openui-godot --script res://tests/run_prompt_tests.gd

var _passed: int = 0
var _failed: int = 0


func _initialize() -> void:
	_run_all.call_deferred()


func _assert_ok(test_name: String, condition: bool, detail: String = "") -> void:
	if condition:
		_passed += 1
		print("  [PASS] %s" % test_name)
	else:
		_failed += 1
		printerr("  [FAIL] %s%s" % [test_name, (" — " + detail) if not detail.is_empty() else ""])


func _read_text(path: String) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	var s: String = f.get_as_text()
	f.close()
	return s


func _find_node_bin() -> String:
	if FileAccess.file_exists("/opt/homebrew/bin/node"):
		return "/opt/homebrew/bin/node"
	if FileAccess.file_exists("/usr/local/bin/node"):
		return "/usr/local/bin/node"
	return "node"


func _first_diff_summary(a: String, b: String) -> String:
	var min_len: int = mini(a.length(), b.length())
	var diff_idx: int = -1
	for i in range(min_len):
		if a.unicode_at(i) != b.unicode_at(i):
			diff_idx = i
			break
	if diff_idx == -1 and a.length() != b.length():
		diff_idx = min_len
	if diff_idx == -1:
		return "equal"
	var start: int = maxi(0, diff_idx - 40)
	return "len(gd=%d vs ts=%d), first diff @%d: gd=%s vs ts=%s" % [
		a.length(),
		b.length(),
		diff_idx,
		JSON.stringify(a.substr(start, 100)),
		JSON.stringify(b.substr(start, 100)),
	]


func _run_node_lang_core_prompt(payload: Dictionary) -> Dictionary:
	var repo_root: String = ProjectSettings.globalize_path("res://").rstrip("/")
	var lang_core_entry: String = repo_root.path_join("examples/server/node_modules/@openuidev/lang-core/dist/index.mjs")
	if not FileAccess.file_exists(lang_core_entry):
		return { "available": false }

	var tmp_script: String = "/tmp/openui_prompt_parity_%d.mjs" % OS.get_process_id()
	var tmp_in: String = "/tmp/openui_prompt_parity_in_%d.json" % OS.get_process_id()
	var tmp_out: String = "/tmp/openui_prompt_parity_out_%d.txt" % OS.get_process_id()
	var f_in := FileAccess.open(tmp_in, FileAccess.WRITE)
	if f_in == null:
		return { "available": false }
	f_in.store_string(JSON.stringify(payload, "", false))
	f_in.close()

	var f_js := FileAccess.open(tmp_script, FileAccess.WRITE)
	if f_js == null:
		DirAccess.remove_absolute(tmp_in)
		return { "available": false }
	f_js.store_string(
		'import fs from "node:fs";\n'
		+ 'import { pathToFileURL } from "node:url";\n'
		+ 'const { generateSystemPrompt } = await import(pathToFileURL(process.argv[2]).href);\n'
		+ 'const payload = JSON.parse(fs.readFileSync(process.argv[3], "utf8"));\n'
		+ 'const out = generateSystemPrompt(payload);\n'
		+ 'fs.writeFileSync(process.argv[4], out, "utf8");\n'
	)
	f_js.close()

	var output: Array = []
	var rc: int = OS.execute(
		_find_node_bin(),
		PackedStringArray([tmp_script, lang_core_entry, tmp_in, tmp_out]),
		output,
		true
	)

	var result_text: String = _read_text(tmp_out)
	DirAccess.remove_absolute(tmp_script)
	DirAccess.remove_absolute(tmp_in)
	DirAccess.remove_absolute(tmp_out)

	return {
		"available": true,
		"ok": rc == 0,
		"rc": rc,
		"stderr": "\n".join(PackedStringArray(output)),
		"text": result_text,
	}


func _sample_tools() -> Array:
	return [
		"get_tickets",
		{
			"name": "create_ticket",
			"description": "Create a new support ticket",
			"inputSchema": {
				"type": "object",
				"properties": {
					"title": { "type": "string" },
					"priority": { "type": "string", "enum": ["low", "medium", "high"] },
					"tags": { "type": "array", "items": { "type": "string" } },
					"meta": {
						"type": "object",
						"properties": {
							"source": { "type": "string" },
							"urgent": { "type": "boolean" },
						},
						"required": ["source"],
					},
				},
				"required": ["title"],
			},
			"outputSchema": {
				"type": "object",
				"properties": {
					"id": { "type": "integer" },
					"status": { "type": "string" },
					"created": { "type": "boolean" },
					"items": { "type": "array", "items": { "type": "string" } },
				},
				"required": ["id", "status"],
			},
		},
	]


func _run_all() -> void:
	print("\n=== OpenUI Pure-GDScript Prompt Generator Test Suite ===\n")

	var fixture_path: String = ProjectSettings.globalize_path("res://tests/fixtures/1.0/library.json")
	var fixture_spec: Dictionary = JSON.parse_string(_read_text(fixture_path))
	var fixture_lib: OpenUILibrary = OpenUILibrary.from_spec(fixture_spec)
	var std_lib: OpenUILibrary = OpenUIStandardLibrary.create()
	var std_spec: Dictionary = std_lib.to_spec()

	# 1. Fixture Library (Dictionary & OpenUILibrary) — Static Default Mode
	print("1. Fixture Library (library.json) — Static Default Mode:")
	var fix_default_dict: String = OpenUIPrompt.generate(fixture_spec)
	var fix_default_lib: String = OpenUIPrompt.generate(fixture_lib)
	_assert_ok("Dictionary and OpenUILibrary.from_spec() produce identical prompts", fix_default_dict == fix_default_lib)
	_assert_ok("Contains default preamble", fix_default_dict.begins_with(OpenUIPrompt.PREAMBLE))
	_assert_ok("Contains ## Syntax Rules with root = Stack(...)", fix_default_dict.contains("## Syntax Rules") and fix_default_dict.contains("`root = Stack(...)`"))
	_assert_ok("Contains ## Component Signatures with em-dash descriptions", fix_default_dict.contains("Button(label: string, action?: ActionExpression, variant?: \"primary\" | \"secondary\", share?: @CopyToClipboard | @OpenUrl) — A clickable button"))
	_assert_ok("Detects ActionExpression + restricted slot + $binding notes", (
		fix_default_dict.contains("Props typed `ActionExpression` accept one @step")
		and fix_default_dict.contains("Props typed like `@OpenUrl | @ToAssistant` accept only the steps listed.")
		and fix_default_dict.contains("Props marked `$binding<type>` accept a `$variable` reference for two-way binding.")
	))
	_assert_ok("Lists custom @Upper function even without built-ins", fix_default_dict.contains("@Upper(text: string) → string — The text in upper case") and not fix_default_dict.contains("@Count("))
	_assert_ok("Lists custom @CopyToClipboard action without @Run/@Set/@Reset", (
		fix_default_dict.contains("- @CopyToClipboard(text: string) — Copies text to the clipboard")
		and fix_default_dict.contains("- @ToAssistant(")
		and fix_default_dict.contains("- @OpenUrl(")
		and not fix_default_dict.contains("- @Run(")
		and not fix_default_dict.contains("- @Set(")
	))
	_assert_ok("Omits Query, Mutation, Edit Mode, Inline Mode in static default", (
		not fix_default_dict.contains("## Query — Live Data Fetching")
		and not fix_default_dict.contains("## Mutation — Write Operations")
		and not fix_default_dict.contains("## Edit Mode")
		and not fix_default_dict.contains("## Inline Mode")
	))
	_assert_ok("Includes ## Hoisting & Streaming (CRITICAL) and ## Final Verification", (
		fix_default_dict.contains("## Hoisting & Streaming (CRITICAL)")
		and fix_default_dict.contains("## Important Rules")
		and fix_default_dict.contains("## Final Verification")
	))

	# 2. Full Options (toolCalls + bindings + all 14 builtins + tools + editMode + inlineMode + examples + additionalRules)
	print("\n2. Full Options (toolCalls, bindings, 14 built-ins, tools, editMode, inlineMode):")
	var full_opts: Dictionary = {
		"tools": _sample_tools(),
		"toolCalls": true,
		"bindings": true,
		"builtinFunctions": true,
		"editMode": true,
		"inlineMode": true,
		"examples": ["root = Stack([Text(\"Hello\")])"],
		"toolExamples": ["data = Query(\"get_tickets\", {}, {rows: []})"],
		"additionalRules": ["Always keep KPI labels concise.", "Prefer tables for 5+ rows."],
	}
	var fix_full: String = OpenUIPrompt.generate(fixture_spec, full_opts)
	var all_14_builtins: Array = [
		"@Count(", "@First(", "@Last(", "@Sum(", "@Avg(", "@Min(", "@Max(",
		"@Sort(", "@Filter(", "@Round(", "@Abs(", "@Floor(", "@Ceil(", "@Each(",
	]
	var missing_builtins: Array = []
	for b in all_14_builtins:
		if not fix_full.contains(b):
			missing_builtins.append(b)
	_assert_ok("Includes all 14 built-in functions", missing_builtins.is_empty(), "missing: %s" % str(missing_builtins))
	_assert_ok("Includes ## Query, ## Mutation, ## Action, ## Interactive Filters, ## Forms, ## Data Workflow", (
		fix_full.contains("## Query — Live Data Fetching")
		and fix_full.contains("## Mutation — Write Operations")
		and fix_full.contains("## Action — Button Behavior")
		and fix_full.contains("## Interactive Filters")
		and fix_full.contains("## Forms")
		and fix_full.contains("## Data Workflow")
	))
	_assert_ok("Includes all 5 built-in action steps (@Run, @ToAssistant, @OpenUrl, @Set, @Reset)", (
		fix_full.contains("- @Run(ref: Query | Mutation)")
		and fix_full.contains("- @ToAssistant(message: string, context?: any)")
		and fix_full.contains("- @OpenUrl(url: string)")
		and fix_full.contains("- @Set(variable: $variable, value: any)")
		and fix_full.contains("- @Reset(variable: $variable)")
	))
	_assert_ok("Includes ## Available Tools with typed signature & minimal default hints", (
		fix_full.contains("## Available Tools")
		and fix_full.contains("- get_tickets")
		and fix_full.contains('- create_ticket(title: string, priority?: "low" | "medium" | "high", tags?: string[], meta?: {source: string, urgent?: boolean}) → {id: number, status: string, created?: boolean, items?: string[]}')
		and fix_full.contains("  Create a new support ticket")
		and fix_full.contains("### Default values for Query results")
		and fix_full.contains('- create_ticket: `{"id":0,"status":"","created":false,"items":[]}`')
	))
	_assert_ok("Includes ## Examples (examples + toolExamples), ## Edit Mode, ## Inline Mode, additionalRules", (
		fix_full.contains("## Examples")
		and fix_full.contains('root = Stack([Text("Hello")])')
		and fix_full.contains('data = Query("get_tickets", {}, {rows: []})')
		and fix_full.contains("## Edit Mode")
		and fix_full.contains("## Inline Mode")
		and fix_full.contains("- Always keep KPI labels concise.")
		and fix_full.contains("- Prefer tables for 5+ rows.")
	))

	# 3. OpenUIStandardLibrary (componentGroups, Other, library.define_tool)
	var std_comps: Dictionary = std_spec["components"]
	print("\n3. OpenUIStandardLibrary (%d components, componentGroups, Other, library.define_tool):" % std_comps.size())
	var std_prompt: String = OpenUIPrompt.generate(std_lib, { "bindings": true, "editMode": true })
	var missing_std: Array = []
	for cname in std_comps:
		if not std_prompt.contains("%s(" % str(cname)):
			missing_std.append(str(cname))
	_assert_ok("All %d OpenUIStandardLibrary components appear in prompt" % std_comps.size(), missing_std.is_empty(), "missing: %s" % str(missing_std))
	_assert_ok("All 6 standard component groups render as ### headers", (
		std_prompt.contains("### Layout")
		and std_prompt.contains("### Content & Media")
		and std_prompt.contains("### Buttons & Actions")
		and std_prompt.contains("### Forms & Inputs")
		and std_prompt.contains("### Data & Tables")
		and std_prompt.contains("### Charts")
	))

	# Test ### Other group + library.define_tool auto-detection
	var ext_lib: OpenUILibrary = std_lib.extend({})
	ext_lib.define_component("CustomWidget", {
		"description": "An ungrouped custom game HUD widget",
		"props": {
			"title": OpenUILibrary.prop_string(),
			"level": OpenUILibrary.prop_number({ "optional": true }),
		},
	})
	ext_lib.define_tool("get_telemetry", {
		"description": "Fetch live spacecraft telemetry",
		"input_schema": {
			"type": "object",
			"properties": { "sector": { "type": "string" } },
			"required": ["sector"],
		},
		"output_schema": {
			"type": "object",
			"properties": { "hull": { "type": "number" }, "alerts": { "type": "array", "items": { "type": "string" } } },
			"required": ["hull", "alerts"],
		},
	})
	var ext_prompt: String = OpenUIPrompt.generate(ext_lib)
	_assert_ok("Ungrouped component placed under ### Other", (
		ext_prompt.contains("### Other")
		and ext_prompt.contains("CustomWidget(title: string, level?: number) — An ungrouped custom game HUD widget")
	))
	_assert_ok("Tools from library.define_tool() automatically enable toolCalls + Available Tools", (
		ext_prompt.contains("## Query — Live Data Fetching")
		and ext_prompt.contains("- get_telemetry(sector: string) → {hull: number, alerts: string[]}")
		and ext_prompt.contains('- get_telemetry: `{"hull":0,"alerts":[]}`')
	))

	# 4. OpenUI Cloud Config (]]>openui:config) & Structural Validator
	print("\n4. OpenUI Cloud Config (generate_cloud_config & validate_chat_library):")
	var cloud_std: String = OpenUIPrompt.generate_cloud_config(std_lib, "Always respond in concise tactical telemetry.")
	_assert_ok("Cloud config starts with ]]>openui:config\\n", cloud_std.begins_with("]]>openui:config\n"))
	var cloud_lines: PackedStringArray = cloud_std.split("\n")
	_assert_ok("Cloud config has 3 lines (marker, JSON, instructions)", cloud_lines.size() == 3 and cloud_lines[2] == "Always respond in concise tactical telemetry.")
	var cloud_json: Variant = JSON.parse_string(cloud_lines[1])
	_assert_ok("Cloud JSON omits chatLibrary.components and preserves schema.$defs", (
		typeof(cloud_json) == TYPE_DICTIONARY
		and (cloud_json as Dictionary).has("chatLibrary")
		and not ((cloud_json as Dictionary)["chatLibrary"] as Dictionary).has("components")
		and (((cloud_json as Dictionary)["chatLibrary"] as Dictionary)["schema"] as Dictionary).has("$defs")
	))
	var cloud_default: String = OpenUIPrompt.generate_cloud_config(null)
	_assert_ok("Cloud config without library emits libraryVersion 0.1.0", cloud_default == ']]>openui:config\n{"libraryVersion":"0.1.0"}')
	var bad_issues: Array = OpenUIPrompt.validate_chat_library({
		"root": "MissingRoot",
		"schema": {
			"$defs": {
				"Card": {
					"type": "object",
					"properties": { "child": { "$ref": "#/$defs/DoesNotExist" } },
					"required": ["notInProps"],
				},
			},
		},
	})
	_assert_ok("validate_chat_library detects root-not-found, invalid-required, and unresolved-ref", bad_issues.size() == 3, "got %d issues" % bad_issues.size())

	# 5. Exact Byte-for-Byte Parity against @openuidev/lang-core!
	print("\n5. Byte-for-Byte Parity Against @openuidev/lang-core:")
	var parity_cases: Array = [
		{
			"name": "fixture library (default static)",
			"lib": fixture_spec,
			"opts": {},
		},
		{
			"name": "fixture library (bindings only)",
			"lib": fixture_spec,
			"opts": { "bindings": true },
		},
		{
			"name": "fixture library (full tools + editMode + inlineMode + examples + rules)",
			"lib": fixture_spec,
			"opts": full_opts,
		},
		{
			"name": "OpenUIStandardLibrary (%d components + groups + editMode + bindings)" % std_comps.size(),
			"lib": std_spec,
			"opts": { "bindings": true, "builtinFunctions": true, "editMode": true, "preamble": "Custom Godot preamble." },
		},
	]

	for pcase in parity_cases:
		var cname: String = str(pcase["name"])
		var lib_d: Dictionary = pcase["lib"]
		var opts_d: Dictionary = pcase["opts"]
		var gd_out: String = OpenUIPrompt.generate(lib_d, opts_d)
		var ts_res: Dictionary = _run_node_lang_core_prompt({ "library": lib_d, "promptOptions": opts_d })
		if not bool(ts_res.get("available", false)):
			print("  [SKIP] Node @openuidev/lang-core not installed — skipping live diff for %s" % cname)
			continue
		_assert_ok(
			"Byte-for-byte parity: %s" % cname,
			bool(ts_res.get("ok", false)) and gd_out == str(ts_res.get("text", "")),
			str(ts_res.get("stderr", "")) if not bool(ts_res.get("ok", false)) else _first_diff_summary(gd_out, str(ts_res.get("text", "")))
		)

	# Also check cloud config parity against @openuidev/lang-core!
	var gd_cloud_parity: String = OpenUIPrompt.generate_cloud_config(std_spec, "Be helpful.", { "additionalRules": ["Keep it short"] })
	var ts_cloud_res: Dictionary = _run_node_lang_core_prompt({
		"cloud": true,
		"library": std_spec,
		"instructions": "Be helpful.",
		"promptOptions": { "additionalRules": ["Keep it short"] },
	})
	if bool(ts_cloud_res.get("available", false)):
		_assert_ok(
			"Byte-for-byte parity: OpenUI Cloud config block (]]>openui:config)",
			bool(ts_cloud_res.get("ok", false)) and gd_cloud_parity == str(ts_cloud_res.get("text", "")),
			str(ts_cloud_res.get("stderr", "")) if not bool(ts_cloud_res.get("ok", false)) else _first_diff_summary(gd_cloud_parity, str(ts_cloud_res.get("text", "")))
		)

	# 6. OpenUISSEClient Direct Provider Presets, start_chat_completions() & Burst Coalescing
	print("\n6. OpenUISSEClient Presets, start_chat_completions() & Burst Coalescing:")
	_assert_ok("PRESET_OPENUI_GATEWAY constant", OpenUISSEClient.PRESET_OPENUI_GATEWAY == "https://api.thesys.dev/v1")
	_assert_ok("PRESET_NEBIUS constant", OpenUISSEClient.PRESET_NEBIUS == "https://api.tokenfactory.nebius.com/v1")
	_assert_ok("PRESET_OPENAI constant", OpenUISSEClient.PRESET_OPENAI == "https://api.openai.com/v1")
	_assert_ok("PRESET_OLLAMA constant", OpenUISSEClient.PRESET_OLLAMA == "http://localhost:11434/v1")

	await _test_sse_presets_and_coalescing()

	print("\nResult: %d passed, %d failed." % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


func _test_sse_presets_and_coalescing() -> void:
	var port: int = 18796
	var js_path: String = "/tmp/openui_prompt_sse_test_%d.js" % OS.get_process_id()
	var js: String = """
const http = require('http');
const PORT = %d;
let lastReq = null;

const server = http.createServer((req, res) => {
  const chunks = [];
  req.on('data', c => chunks.push(c));
  req.on('end', () => {
    const bodyStr = Buffer.concat(chunks).toString('utf8');
    if (req.url === '/health') {
      res.writeHead(200, { 'Content-Type': 'application/json' });
      res.end(JSON.stringify({ ok: true }));
      return;
    }
    if (req.url === '/last-req') {
      res.writeHead(200, { 'Content-Type': 'application/json' });
      res.end(JSON.stringify(lastReq || {}));
      return;
    }
    if (req.url === '/v1/chat/completions') {
      lastReq = {
        url: req.url,
        auth: req.headers['authorization'] || '',
        body: JSON.parse(bodyStr || '{}'),
      };
      res.writeHead(200, {
        'Content-Type': 'text/event-stream; charset=utf-8',
        'Cache-Control': 'no-cache',
        'Connection': 'close'
      });
      // Send 8 deltas (including emoji/accent/CJK UTF-8) + [DONE] in a single burst!
      const parts = ['Alpha ', 'Beta ', '🚀 ', 'café ', '中文 ', 'Delta6 ', 'Delta7 ', 'End!'];
      let payload = '';
      for (const p of parts) {
        payload += 'data: ' + JSON.stringify({ choices: [{ delta: { content: p } }] }) + '\\n\\n';
      }
      payload += 'data: [DONE]\\n\\n';
      res.end(Buffer.from(payload, 'utf8'));
      return;
    }
    if (req.url === '/err/chat/completions') {
      res.writeHead(200, {
        'Content-Type': 'text/event-stream; charset=utf-8',
        'Cache-Control': 'no-cache',
        'Connection': 'close'
      });
      // 3 deltas followed immediately by an error frame in the same burst!
      const payload =
        'data: ' + JSON.stringify({ choices: [{ delta: { content: 'One ' } }] }) + '\\n\\n' +
        'data: ' + JSON.stringify({ choices: [{ delta: { content: 'Two ' } }] }) + '\\n\\n' +
        'data: ' + JSON.stringify({ choices: [{ delta: { content: 'Three' } }] }) + '\\n\\n' +
        'data: ' + JSON.stringify({ error: { message: 'Burst error', type: 'rate_limit_error', code: 'burst_err' } }) + '\\n\\n';
      res.end(Buffer.from(payload, 'utf8'));
      return;
    }
    res.writeHead(404);
    res.end('not found');
  });
});

server.listen(PORT, '127.0.0.1');
""" % port

	var f := FileAccess.open(js_path, FileAccess.WRITE)
	if f == null:
		_assert_ok("Spawn localhost SSE test server", false, "could not write temp script")
		return
	f.store_string(js)
	f.close()

	var pid: int = OS.create_process(_find_node_bin(), PackedStringArray([js_path]))
	if pid <= 0:
		DirAccess.remove_absolute(js_path)
		_assert_ok("Spawn localhost SSE test server", false, "OS.create_process failed")
		return

	# Wait for server ready
	var ready: bool = false
	var http := HTTPClient.new()
	var deadline: int = Time.get_ticks_msec() + 4000
	while Time.get_ticks_msec() < deadline and not ready:
		if http.connect_to_host("127.0.0.1", port) == OK:
			var t_end: int = Time.get_ticks_msec() + 300
			while Time.get_ticks_msec() < t_end:
				http.poll()
				if http.get_status() == HTTPClient.STATUS_CONNECTED:
					http.request(HTTPClient.METHOD_GET, "/health", PackedStringArray())
					while http.get_status() == HTTPClient.STATUS_REQUESTING:
						http.poll()
						OS.delay_usec(1000)
					if http.has_response() and http.get_response_code() == 200:
						ready = true
					break
				OS.delay_usec(1000)
		http.close()
		if not ready:
			OS.delay_msec(25)

	if not ready:
		OS.kill(pid)
		DirAccess.remove_absolute(js_path)
		_assert_ok("Localhost SSE test server ready", false, "timed out")
		return

	# Test A: start_chat_completions + coalesce_deltas_per_poll = true (8 deltas + [DONE] -> 1 coalesced emission)
	var sse := OpenUISSEClient.new()
	sse.coalesce_deltas_per_poll = true
	get_root().add_child(sse)

	var st_a: Dictionary = { "emissions": [], "completed": "", "errors": [] }
	sse.chunk_received.connect(func(d: String) -> void:
		(st_a["emissions"] as Array).append(d)
	)
	sse.stream_completed.connect(func(full: String) -> void:
		st_a["completed"] = full
	)
	sse.stream_error.connect(func(code: String, msg: String, _et: String) -> void:
		(st_a["errors"] as Array).append("%s:%s" % [code, msg])
	)

	sse.start_chat_completions(
		"http://127.0.0.1:%d/v1/" % port, # trailing slash trimmed cleanly
		"sk-test-123",
		"openui-test-model",
		[{ "role": "user", "content": "hi" }]
	)
	var dl_a: int = Time.get_ticks_msec() + 5000
	while sse.is_active() and Time.get_ticks_msec() < dl_a:
		sse.poll_once(0.016)
		await process_frame

	var expected_merged: String = "Alpha Beta 🚀 café 中文 Delta6 Delta7 End!"
	_assert_ok("start_chat_completions + coalesce merges 8 deltas + UTF-8 cleanly", (
		(st_a["errors"] as Array).is_empty()
		and str(st_a["completed"]) == expected_merged
		and sse.get_accumulated_text() == expected_merged
	), "got=%s errors=%s" % [JSON.stringify(str(st_a["completed"])), str(st_a["errors"])])
	_assert_ok("coalesce_deltas_per_poll reduced 8 deltas to <= 2 emissions (single burst)", (
		(st_a["emissions"] as Array).size() >= 1 and (st_a["emissions"] as Array).size() <= 2
	), "emissions=%d" % (st_a["emissions"] as Array).size())

	# Verify request path, Bearer auth header, and stream:true body via /last-req
	var req_info: Dictionary = {}
	if http.connect_to_host("127.0.0.1", port) == OK:
		var t_req: int = Time.get_ticks_msec() + 2000
		while Time.get_ticks_msec() < t_req:
			http.poll()
			if http.get_status() == HTTPClient.STATUS_CONNECTED:
				http.request(HTTPClient.METHOD_GET, "/last-req", PackedStringArray())
				while http.get_status() == HTTPClient.STATUS_REQUESTING:
					http.poll()
					OS.delay_usec(1000)
				var raw_body := PackedByteArray()
				while http.get_status() == HTTPClient.STATUS_BODY:
					http.poll()
					raw_body.append_array(http.read_response_body_chunk())
				var parsed_req: Variant = JSON.parse_string(raw_body.get_string_from_utf8())
				if typeof(parsed_req) == TYPE_DICTIONARY:
					req_info = parsed_req
				break
			OS.delay_usec(1000)
	http.close()

	_assert_ok("start_chat_completions sends /chat/completions, Bearer auth, model & stream:true", (
		str(req_info.get("url", "")) == "/v1/chat/completions"
		and str(req_info.get("auth", "")) == "Bearer sk-test-123"
		and typeof(req_info.get("body", null)) == TYPE_DICTIONARY
		and str((req_info["body"] as Dictionary).get("model", "")) == "openui-test-model"
		and bool((req_info["body"] as Dictionary).get("stream", false)) == true
	), "req_info=%s" % JSON.stringify(req_info))

	# Test B: Coalesced deltas BEFORE a mid-stream error in the same burst flush BEFORE stream_error!
	var st_b: Dictionary = { "order": [], "text": "", "err_code": "" }
	var sse_b := OpenUISSEClient.new()
	sse_b.coalesce_deltas_per_poll = true
	get_root().add_child(sse_b)
	sse_b.chunk_received.connect(func(d: String) -> void:
		(st_b["order"] as Array).append("chunk")
		st_b["text"] = str(st_b["text"]) + d
	)
	sse_b.stream_error.connect(func(code: String, _msg: String, _et: String) -> void:
		(st_b["order"] as Array).append("error")
		st_b["err_code"] = code
	)
	sse_b.stream_completed.connect(func(_full: String) -> void:
		(st_b["order"] as Array).append("completed")
	)

	sse_b.start_chat_completions("http://127.0.0.1:%d/err" % port, "", "m", [])
	var dl_b: int = Time.get_ticks_msec() + 5000
	while sse_b.is_active() and Time.get_ticks_msec() < dl_b:
		sse_b.poll_once(0.016)
		await process_frame

	_assert_ok("Coalesced deltas flush cleanly BEFORE mid-stream error (no stream_completed)", (
		str(st_b["text"]) == "One Two Three"
		and str(st_b["err_code"]) == "burst_err"
		and (st_b["order"] as Array) == ["chunk", "error"]
	), "st_b=%s" % JSON.stringify(st_b))

	sse.get_parent().remove_child(sse)
	sse.free()
	sse_b.get_parent().remove_child(sse_b)
	sse_b.free()
	await process_frame

	OS.kill(pid)
	DirAccess.remove_absolute(js_path)
