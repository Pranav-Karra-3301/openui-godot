extends SceneTree
## Headless integration test suite for:
##  1. OpenUISSEClient (real localhost HTTP SSE across all 3 OpenUI wire protocols,
##     mid-codepoint UTF-8 TCP chunk splits, interior U+FEFF preservation across read boundaries,
##     mid-stream errors, HTTP non-2xx JSON errors, mid-stream cancel() + invalid_url reset,
##     re-entrant start inside chunk_received, WHATWG unterminated EOF truncation, mid-body drops,
##     header/body read_timeout_sec stalls, start_mock_stream(), and real examples/server/server.mjs).
##  2. OpenUITheme (dark/light tokens, StyleBox builders, build_godot_theme()).
##  3. Native _draw() Chart Widgets (Bar, Line/Area, Pie/Donut/SemiCircular, Scatter/Bubble)
##     with finite overflow guards (nice_bounds(-1e308, 1e308)), real geometry/tick/hover assertions,
##     normal, empty, negative, partial/null streaming data, and extreme float values.
##
## Run with:
##   /opt/homebrew/bin/godot --headless --path /Users/pranav/developer/openui-godot --script res://tests/run_sse_integration.gd

const _OpenUITheme = preload("res://addons/openui/theme/openui_theme.gd")
const _OpenUISSEClient = preload("res://addons/openui/runtime/sse_client.gd")
const _OpenUIChartBase = preload("res://addons/openui/components/charts/openui_chart_base.gd")
const _OpenUIBarChart = preload("res://addons/openui/components/charts/openui_bar_chart.gd")
const _OpenUILineChart = preload("res://addons/openui/components/charts/openui_line_chart.gd")
const _OpenUIPieChart = preload("res://addons/openui/components/charts/openui_pie_chart.gd")
const _OpenUIScatterChart = preload("res://addons/openui/components/charts/openui_scatter_chart.gd")

const _TEST_SERVER_PORT := 18791
const _EXAMPLE_SERVER_PORT := 18792

var _passed: int = 0
var _failed: int = 0
var _spawned_pids: Array = []


func _initialize() -> void:
	_run_suite.call_deferred()


func _assert_ok(test_name: String, condition: bool, detail: String = "") -> void:
	if condition:
		_passed += 1
		print("  [PASS] %s" % test_name)
	else:
		_failed += 1
		printerr("  [FAIL] %s%s" % [test_name, (" — " + detail) if not detail.is_empty() else ""])


func _find_node_bin() -> String:
	if FileAccess.file_exists("/opt/homebrew/bin/node"):
		return "/opt/homebrew/bin/node"
	if FileAccess.file_exists("/usr/local/bin/node"):
		return "/usr/local/bin/node"
	return "node"


func _cleanup_servers() -> void:
	for pid in _spawned_pids:
		if int(pid) > 0:
			OS.kill(int(pid))
	_spawned_pids.clear()


func _build_test_server_js() -> String:
	return """
const http = require('http');
const PORT = %d;

const server = http.createServer((req, res) => {
  const chunks = [];
  req.on('data', c => chunks.push(c));
  req.on('end', () => {
    if (req.url === '/health') {
      res.writeHead(200, { 'Content-Type': 'application/json' });
      res.end(JSON.stringify({ ok: true }));
      return;
    }

    if (req.url === '/openai-chat-utf8') {
      res.writeHead(200, {
        'Content-Type': 'text/event-stream; charset=utf-8',
        'Cache-Control': 'no-cache',
        'Connection': 'close'
      });
      // Build SSE payload containing 4-byte emoji, 2-byte accented char, and 3-byte CJK
      const msg1 = 'data: ' + JSON.stringify({ choices: [{ delta: { content: 'Hello 🚀 café 中文!' } }] }) + '\\r\\n\\r\\n';
      const comment = ': keep-alive ping\\r\\n';
      const msg2 = 'data: ' + JSON.stringify({ choices: [{ delta: { content: ' Done.' } }] }) + '\\r\\n\\r\\n';
      const done = 'data: [DONE]\\r\\n\\r\\n';

      const fullBuf = Buffer.concat([
        Buffer.from(comment, 'utf8'),
        Buffer.from(msg1, 'utf8'),
        Buffer.from(msg2, 'utf8'),
        Buffer.from(done, 'utf8')
      ]);

      // Locate exact UTF-8 byte offsets of 🚀 (F0 9F 9A 80), é (C3 A9), 中 (E4 B8 AD)
      // and intentionally split raw TCP packets RIGHT in the middle of each codepoint!
      const rocketIdx = fullBuf.indexOf(Buffer.from('🚀', 'utf8'));
      const eAcuteIdx = fullBuf.indexOf(Buffer.from('é', 'utf8'));
      const zhongIdx = fullBuf.indexOf(Buffer.from('中', 'utf8'));

      const cuts = [
        rocketIdx + 2,     // splits 🚀 (2 + 2 bytes)
        eAcuteIdx + 1,     // splits é  (1 + 1 bytes)
        zhongIdx + 1,      // splits 中 (1 + 2 bytes)
        zhongIdx + 2,      // splits 中 again!
        fullBuf.length - 8 // splits [DONE] framing
      ].filter((v, i, a) => v > 0 && v < fullBuf.length && (i === 0 || v > a[i - 1]));

      const parts = [];
      let prev = 0;
      for (const c of cuts) {
        parts.push(fullBuf.subarray(prev, c));
        prev = c;
      }
      parts.push(fullBuf.subarray(prev));

      let idx = 0;
      const sendNext = () => {
        if (idx >= parts.length) {
          res.end();
          return;
        }
        res.write(parts[idx++]);
        setTimeout(sendNext, 12);
      };
      sendNext();
      return;
    }

    if (req.url === '/openai-responses') {
      res.writeHead(200, {
        'Content-Type': 'text/event-stream; charset=utf-8',
        'Cache-Control': 'no-cache',
        'Connection': 'close'
      });
      const events = [
        'event: response.created\\ndata: {"type":"response.created"}\\n\\n',
        'event: response.output_text.delta\\ndata: {"type":"response.output_text.delta","delta":"root = Stack("}\\n\\n',
        'event: response.output_text.delta\\ndata: {"type":"response.output_text.delta","delta":"[Text(\\\\"Responses OK\\\\")])"}\\n\\n',
        'event: response.completed\\ndata: {"type":"response.completed"}\\n\\n'
      ];
      let i = 0;
      const tick = () => {
        if (i >= events.length) { res.end(); return; }
        res.write(events[i++]);
        setTimeout(tick, 10);
      };
      tick();
      return;
    }

    if (req.url === '/simple-sse') {
      res.writeHead(200, {
        'Content-Type': 'text/event-stream; charset=utf-8',
        'Cache-Control': 'no-cache',
        'Connection': 'close'
      });
      // Includes multi-line data: concatenation per SSE spec
      const frames = [
        'data: {"delta":\\ndata: "Alpha "}\\n\\n',
        ': ignore comment\\n',
        'data: {"delta": "Beta"}\\n\\n',
        'data: {"done": true}\\n\\n'
      ];
      let i = 0;
      const tick = () => {
        if (i >= frames.length) { res.end(); return; }
        res.write(frames[i++]);
        setTimeout(tick, 10);
      };
      tick();
      return;
    }

    if (req.url === '/midstream-error') {
      res.writeHead(200, {
        'Content-Type': 'text/event-stream; charset=utf-8',
        'Cache-Control': 'no-cache',
        'Connection': 'close'
      });
      res.write('data: ' + JSON.stringify({ choices: [{ delta: { content: 'partial ' } }] }) + '\\n\\n');
      setTimeout(() => {
        res.write('data: ' + JSON.stringify({
          error: {
            message: 'Gateway autofix limit reached',
            type: 'rate_limit_error',
            code: 'quota_exceeded'
          }
        }) + '\\n\\n');
        res.end();
      }, 15);
      return;
    }

    if (req.url === '/http-429') {
      const body = JSON.stringify({
        error: {
          message: 'Too many requests',
          type: 'rate_limit_error',
          code: 'rate_limit'
        }
      });
      res.writeHead(429, {
        'Content-Type': 'application/json',
        'Content-Length': Buffer.byteLength(body),
        'Connection': 'close'
      });
      res.end(body);
      return;
    }

    if (req.url === '/slow-cancel') {
      res.writeHead(200, {
        'Content-Type': 'text/event-stream; charset=utf-8',
        'Cache-Control': 'no-cache',
        'Connection': 'close'
      });
      let n = 0;
      let closed = false;
      res.on('close', () => { if (!res.writableEnded) closed = true; });
      const tick = () => {
        if (closed || n >= 40) { if (!res.writableEnded) res.end(); return; }
        res.write('data: ' + JSON.stringify({ delta: 'chunk-' + (n++) + ' ' }) + '\\n\\n');
        setTimeout(tick, 20);
      };
      tick();
      return;
    }

    if (req.url === '/single-chunk-with-done') {
      res.writeHead(200, {
        'Content-Type': 'text/event-stream; charset=utf-8',
        'Cache-Control': 'no-cache',
        'Connection': 'close'
      });
      res.end('data: {"delta":"old"}\\n\\ndata: [DONE]\\n\\n');
      return;
    }

    if (req.url === '/second-stream') {
      res.writeHead(200, {
        'Content-Type': 'text/event-stream; charset=utf-8',
        'Cache-Control': 'no-cache',
        'Connection': 'close'
      });
      res.write('data: {"delta":"new-1"}\\n\\n');
      setTimeout(() => {
        res.write('data: {"delta":"new-2"}\\n\\ndata: [DONE]\\n\\n');
        res.end();
      }, 25);
      return;
    }

    if (req.url === '/unterminated-eof') {
      res.writeHead(200, {
        'Content-Type': 'text/event-stream; charset=utf-8',
        'Cache-Control': 'no-cache',
        'Connection': 'close'
      });
      res.end('data: {"delta":"good"}\\n\\ndata: {"delta":"cut-off"}');
      return;
    }

    if (req.url === '/unterminated-single-nl') {
      res.writeHead(200, {
        'Content-Type': 'text/event-stream; charset=utf-8',
        'Cache-Control': 'no-cache',
        'Connection': 'close'
      });
      res.end('data: {"delta":"good2"}\\n\\ndata: {"delta":"cut2"}\\n');
      return;
    }

    if (req.url === '/midbody-drop') {
      res.writeHead(200, {
        'Content-Type': 'text/event-stream; charset=utf-8',
        'Cache-Control': 'no-cache'
      });
      res.write('data: {"delta":"partial-ok"}\\n\\n');
      setTimeout(() => {
        req.socket.destroy();
      }, 25);
      return;
    }

    if (req.url === '/stalled-headers') {
      // Hold connection open without sending response headers; auto-close after 2s for cleanup
      setTimeout(() => { if (!res.writableEnded) req.socket.destroy(); }, 2000);
      return;
    }

    if (req.url === '/stalled-body') {
      res.writeHead(200, {
        'Content-Type': 'text/event-stream; charset=utf-8',
        'Cache-Control': 'no-cache'
      });
      res.write('data: {"delta":"before-stall"}\\n\\n');
      setTimeout(() => { if (!res.writableEnded) req.socket.destroy(); }, 2000);
      return;
    }

    if (req.url === '/interior-feff') {
      res.writeHead(200, {
        'Content-Type': 'text/event-stream; charset=utf-8',
        'Cache-Control': 'no-cache',
        'Connection': 'close'
      });
      // Leading stream BOM (EF BB BF) at byte 0 + interior U+FEFF inside JSON string split right on chunk boundary!
      const bom = Buffer.from([0xEF, 0xBB, 0xBF]);
      const part1 = Buffer.concat([bom, Buffer.from('data: {"delta":"A', 'utf8')]);
      const part2 = Buffer.concat([Buffer.from([0xEF, 0xBB, 0xBF]), Buffer.from('B"}\\n\\ndata: [DONE]\\n\\n', 'utf8')]);
      res.write(part1);
      setTimeout(() => {
        res.write(part2);
        res.end();
      }, 20);
      return;
    }

    res.writeHead(404);
    res.end('Not found');
  });
});

server.listen(PORT, '127.0.0.1');
""" % _TEST_SERVER_PORT


func _wait_for_port(port: int, timeout_sec: float = 5.0) -> bool:
	var start_ms := Time.get_ticks_msec()
	while float(Time.get_ticks_msec() - start_ms) / 1000.0 < timeout_sec:
		var hc := HTTPClient.new()
		hc.blocking_mode_enabled = false
		if hc.connect_to_host("127.0.0.1", port) == OK:
			var sent := false
			var attempt_ms := Time.get_ticks_msec()
			while Time.get_ticks_msec() - attempt_ms < 300:
				var pe := hc.poll()
				if pe != OK and pe != ERR_BUSY:
					break
				var st := hc.get_status()
				if st == HTTPClient.STATUS_CONNECTED and not sent:
					if hc.request(HTTPClient.METHOD_GET, "/health", PackedStringArray()) == OK:
						sent = true
					else:
						break
				elif st == HTTPClient.STATUS_BODY or (sent and hc.has_response()):
					var code := hc.get_response_code()
					hc.close()
					if code == 200:
						return true
					break
				elif st == HTTPClient.STATUS_CANT_CONNECT or st == HTTPClient.STATUS_CONNECTION_ERROR or st == HTTPClient.STATUS_DISCONNECTED:
					break
				OS.delay_msec(10)
				await process_frame
		hc.close()
		OS.delay_msec(25)
		await process_frame
	return false


func _http_get_json(port: int, path: String, timeout_sec: float = 3.0) -> Dictionary:
	var hc := HTTPClient.new()
	hc.blocking_mode_enabled = false
	if hc.connect_to_host("127.0.0.1", port) != OK:
		return {"ok": false, "status": 0, "body": {}}
	var sent := false
	var resp_started := false
	var status_code := 0
	var body := PackedByteArray()
	var start_ms := Time.get_ticks_msec()
	while float(Time.get_ticks_msec() - start_ms) / 1000.0 < timeout_sec:
		var pe := hc.poll()
		var st := hc.get_status()
		if pe != OK and pe != ERR_BUSY:
			break
		if st == HTTPClient.STATUS_CONNECTED:
			if not sent:
				hc.request(HTTPClient.METHOD_GET, path, PackedStringArray(["Connection: close"]))
				sent = true
			elif resp_started:
				break
		elif st == HTTPClient.STATUS_BODY:
			if not resp_started and hc.has_response():
				resp_started = true
				status_code = hc.get_response_code()
			var c := hc.read_response_body_chunk()
			if c.size() > 0:
				body.append_array(c)
				continue
		elif st == HTTPClient.STATUS_DISCONNECTED or st == HTTPClient.STATUS_CONNECTION_ERROR:
			if resp_started:
				break
			break
		OS.delay_msec(5)
		await process_frame
	hc.close()
	var parsed: Variant = JSON.parse_string(body.get_string_from_utf8())
	return {
		"ok": status_code == 200 and parsed is Dictionary,
		"status": status_code,
		"body": parsed if parsed is Dictionary else {},
	}


func _run_sse_until_done(client: _OpenUISSEClient, timeout_sec: float = 5.0) -> bool:
	var start_ms := Time.get_ticks_msec()
	while client.is_active():
		await process_frame
		if float(Time.get_ticks_msec() - start_ms) / 1000.0 >= timeout_sec:
			return false
	return true


func _run_suite() -> void:
	print("\n=== OpenUI Godot: Theme, Charts & Incremental SSE Integration Tests ===\n")

	var node_bin := _find_node_bin()
	var test_pid := OS.create_process(node_bin, ["-e", _build_test_server_js()])
	if test_pid > 0:
		_spawned_pids.append(test_pid)
	var server_ready := await _wait_for_port(_TEST_SERVER_PORT, 4.0)
	_assert_ok("Localhost test SSE server started on :%d" % _TEST_SERVER_PORT, server_ready)

	# Spawn real examples/server/server.mjs in offline mock mode
	var example_server_path := ProjectSettings.globalize_path("res://examples/server/server.mjs")
	var example_pid := OS.create_process(
		"/usr/bin/env",
		["PORT=%d" % _EXAMPLE_SERVER_PORT, "MOCK_DELAY_MS=2", "THESYS_API_KEY=", "OPENAI_API_KEY=", node_bin, example_server_path]
	)
	if example_pid > 0:
		_spawned_pids.append(example_pid)
	var example_ready := await _wait_for_port(_EXAMPLE_SERVER_PORT, 4.0)
	_assert_ok("Real examples/server/server.mjs started on :%d" % _EXAMPLE_SERVER_PORT, example_ready)

	if server_ready:
		await _test_openai_chat_utf8()
		await _test_openai_responses()
		await _test_simple_sse()
		await _test_midstream_error()
		await _test_http_429_error()
		await _test_midstream_cancel()
		await _test_invalid_url_after_cancel()
		await _test_reentrant_start_in_chunk_received()
		await _test_unterminated_eof_events()
		await _test_midbody_connection_drop()
		await _test_read_timeout_stalls()
		await _test_interior_feff_preservation()

	if example_ready:
		await _test_example_server_mock_stream()
		await _test_example_server_hardening()

	await _test_mock_stream()
	_test_theme_tokens()
	await _test_chart_widgets()

	_cleanup_servers()

	print("\nResult: %d passed, %d failed." % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


# ------------------------------------------------------------------------------
# 1. OpenAI Chat Completions SSE + Multi-byte UTF-8 Split Across TCP Chunks
# ------------------------------------------------------------------------------
func _test_openai_chat_utf8() -> void:
	print("\n1. OpenAI Chat Completions SSE + Split Multi-byte UTF-8:")
	var client: _OpenUISSEClient = _OpenUISSEClient.new()
	root.add_child(client)

	var chunks: Array = []
	var completed_text := [""]
	var errors: Array = []
	var states: Array = []

	client.chunk_received.connect(func(d: String) -> void: chunks.append(d))
	client.stream_completed.connect(func(ft: String) -> void: completed_text[0] = ft)
	client.stream_error.connect(func(c: String, m: String, t: String) -> void: errors.append([c, m, t]))
	client.state_changed.connect(func(s: String) -> void: states.append(s))

	client.start_post(
		"http://127.0.0.1:%d/openai-chat-utf8" % _TEST_SERVER_PORT,
		{"messages": [{"role": "user", "content": "utf8"}]},
		{},
		"auto"
	)

	var finished := await _run_sse_until_done(client)
	var expected := "Hello 🚀 café 中文! Done."
	_assert_ok("Stream completed within timeout", finished)
	_assert_ok("Zero stream errors", errors.is_empty(), str(errors))
	_assert_ok("Received multiple chunks incrementally", chunks.size() == 2, "chunks=%s" % str(chunks))
	_assert_ok(
		"Split UTF-8 (🚀 é 中文) decoded without corruption",
		completed_text[0] == expected and not completed_text[0].contains("\uFFFD"),
		"got='%s' expected='%s'" % [completed_text[0], expected]
	)
	_assert_ok("Final state is 'completed'", client.get_state() == "completed", "states=%s" % str(states))

	client.queue_free()


# ------------------------------------------------------------------------------
# 2. OpenAI Responses API SSE (response.output_text.delta)
# ------------------------------------------------------------------------------
func _test_openai_responses() -> void:
	print("\n2. OpenAI Responses API SSE:")
	var client: _OpenUISSEClient = _OpenUISSEClient.new()
	root.add_child(client)

	var chunks: Array = []
	var completed_text := [""]
	var errors: Array = []

	client.chunk_received.connect(func(d: String) -> void: chunks.append(d))
	client.stream_completed.connect(func(ft: String) -> void: completed_text[0] = ft)
	client.stream_error.connect(func(c: String, m: String, t: String) -> void: errors.append([c, m, t]))

	client.start_post("http://127.0.0.1:%d/openai-responses" % _TEST_SERVER_PORT, {}, {}, "auto")
	var finished := await _run_sse_until_done(client)
	var expected := 'root = Stack([Text("Responses OK")])'
	_assert_ok("Responses stream completed cleanly", finished and errors.is_empty(), str(errors))
	_assert_ok("Received 2 response.output_text.delta chunks", chunks.size() == 2, str(chunks))
	_assert_ok("Reassembled full text matches", completed_text[0] == expected, "got='%s'" % completed_text[0])

	client.queue_free()


# ------------------------------------------------------------------------------
# 3. Native Simple OpenUI SSE ({"delta"} + multi-line data: + {"done": true})
# ------------------------------------------------------------------------------
func _test_simple_sse() -> void:
	print("\n3. Simple OpenUI SSE (multi-line data: + done):")
	var client: _OpenUISSEClient = _OpenUISSEClient.new()
	root.add_child(client)

	var chunks: Array = []
	var completed_text := [""]
	var errors: Array = []

	client.chunk_received.connect(func(d: String) -> void: chunks.append(d))
	client.stream_completed.connect(func(ft: String) -> void: completed_text[0] = ft)
	client.stream_error.connect(func(c: String, m: String, t: String) -> void: errors.append([c, m, t]))

	client.start_post("http://127.0.0.1:%d/simple-sse" % _TEST_SERVER_PORT, {}, {}, "auto")
	var finished := await _run_sse_until_done(client)
	_assert_ok("Simple SSE completed with zero errors", finished and errors.is_empty(), str(errors))
	_assert_ok("Multi-line data: + second delta reassembled", completed_text[0] == "Alpha Beta", "got='%s'" % completed_text[0])

	client.queue_free()


# ------------------------------------------------------------------------------
# 4. Mid-stream Error Chunk Handling & HTTP Non-2xx Error JSON
# ------------------------------------------------------------------------------
func _test_midstream_error() -> void:
	print("\n4. Mid-stream Error Chunk Handling:")
	var client: _OpenUISSEClient = _OpenUISSEClient.new()
	root.add_child(client)

	var chunks: Array = []
	var completed := [false]
	var err_info: Array = []

	client.chunk_received.connect(func(d: String) -> void: chunks.append(d))
	client.stream_completed.connect(func(_ft: String) -> void: completed[0] = true)
	client.stream_error.connect(func(c: String, m: String, t: String) -> void: err_info.append({"code": c, "message": m, "type": t}))

	client.start_post("http://127.0.0.1:%d/midstream-error" % _TEST_SERVER_PORT, {}, {}, "auto")
	var finished := await _run_sse_until_done(client)

	_assert_ok("Mid-stream error terminated stream", finished and client.get_state() == "error")
	_assert_ok("Partial chunk before error was delivered", chunks.size() == 1 and chunks[0] == "partial ", str(chunks))
	_assert_ok("stream_completed did NOT fire on error", not completed[0])
	_assert_ok(
		"Error code/message/type extracted cleanly",
		err_info.size() == 1
			and err_info[0]["code"] == "quota_exceeded"
			and err_info[0]["type"] == "rate_limit_error"
			and err_info[0]["message"] == "Gateway autofix limit reached",
		str(err_info)
	)

	client.queue_free()


func _test_http_429_error() -> void:
	print("\n5. HTTP Non-2xx JSON Error Handling:")
	var client: _OpenUISSEClient = _OpenUISSEClient.new()
	root.add_child(client)

	var err_info: Array = []
	client.stream_error.connect(func(c: String, m: String, t: String) -> void: err_info.append({"code": c, "message": m, "type": t}))

	client.start_post("http://127.0.0.1:%d/http-429" % _TEST_SERVER_PORT, {}, {}, "auto")
	var finished := await _run_sse_until_done(client)

	_assert_ok("HTTP 429 transitioned to error state", finished and client.get_state() == "error")
	_assert_ok(
		"HTTP 429 JSON error parsed cleanly",
		err_info.size() == 1
			and err_info[0]["code"] == "rate_limit"
			and err_info[0]["type"] == "rate_limit_error"
			and err_info[0]["message"] == "Too many requests",
		str(err_info)
	)

	client.queue_free()


# ------------------------------------------------------------------------------
# 6. Mid-stream cancel() Clean Abort
# ------------------------------------------------------------------------------
func _test_midstream_cancel() -> void:
	print("\n6. Mid-stream cancel() Clean Abort:")
	var client: _OpenUISSEClient = _OpenUISSEClient.new()
	root.add_child(client)

	var chunks: Array = []
	var completed := [false]
	var errored := [false]
	var chunks_after_cancel := [0]
	var cancelled := [false]

	client.chunk_received.connect(func(d: String) -> void:
		if cancelled[0]:
			chunks_after_cancel[0] += 1
			return
		chunks.append(d)
		if chunks.size() >= 2:
			cancelled[0] = true
			client.cancel()
	)
	client.stream_completed.connect(func(_ft: String) -> void: completed[0] = true)
	client.stream_error.connect(func(_c: String, _m: String, _t: String) -> void: errored[0] = true)

	client.start_post("http://127.0.0.1:%d/slow-cancel" % _TEST_SERVER_PORT, {}, {}, "auto")
	var finished := await _run_sse_until_done(client)

	# Pump ~80ms of real wall-clock frames to verify zero stray events after cancel
	var wait_ms := Time.get_ticks_msec()
	while Time.get_ticks_msec() - wait_ms < 80:
		OS.delay_msec(10)
		await process_frame

	_assert_ok("cancel() stopped stream cleanly", finished and client.get_state() == "cancelled")
	_assert_ok("Stopped after 2 chunks with zero trailing chunks", chunks.size() == 2 and chunks_after_cancel[0] == 0)
	_assert_ok("Neither completed nor error fired after cancel", not completed[0] and not errored[0])

	client.queue_free()


# ------------------------------------------------------------------------------
# 7. Hardening Regression: start_get("invalid") after cancel() emits invalid_url
# ------------------------------------------------------------------------------
func _test_invalid_url_after_cancel() -> void:
	print("\n7. Regression: start_get('invalid') after cancel() emits invalid_url:")
	var client: _OpenUISSEClient = _OpenUISSEClient.new()
	root.add_child(client)

	var err_codes: Array = []
	client.stream_error.connect(func(c: String, _m: String, _t: String) -> void: err_codes.append(c))

	client.start_mock_stream("hello world", 5, 0.05)
	client.cancel()
	_assert_ok("State is cancelled before invalid start_get", client.get_state() == "cancelled")

	client.start_get("invalid-url-without-scheme")
	_assert_ok("start_get('invalid') transitions state to error", client.get_state() == "error", "state=%s" % client.get_state())
	_assert_ok("start_get('invalid') emits invalid_url error", err_codes.size() == 1 and err_codes[0] == "invalid_url", str(err_codes))

	client.queue_free()


# ------------------------------------------------------------------------------
# 8. Hardening Regression: Re-entrant start inside chunk_received survives old [DONE]
# ------------------------------------------------------------------------------
func _test_reentrant_start_in_chunk_received() -> void:
	print("\n8. Regression: Re-entrant start inside chunk_received survives old [DONE]:")
	var client: _OpenUISSEClient = _OpenUISSEClient.new()
	root.add_child(client)

	var chunks: Array = []
	var completed_texts: Array = []
	var errors: Array = []
	var restarted := [false]

	client.chunk_received.connect(func(d: String) -> void:
		chunks.append(d)
		if d == "old" and not restarted[0]:
			restarted[0] = true
			client.start_post("http://127.0.0.1:%d/second-stream" % _TEST_SERVER_PORT, {}, {}, "auto")
	)
	client.stream_completed.connect(func(ft: String) -> void: completed_texts.append(ft))
	client.stream_error.connect(func(c: String, m: String, t: String) -> void: errors.append([c, m, t]))

	client.start_post("http://127.0.0.1:%d/single-chunk-with-done" % _TEST_SERVER_PORT, {}, {}, "auto")
	var finished := await _run_sse_until_done(client)

	_assert_ok("Second stream completed without being killed by first [DONE]", finished and errors.is_empty(), str(errors))
	_assert_ok("stream_completed emitted exactly once with second stream payload", completed_texts.size() == 1 and completed_texts[0] == "new-1new-2", "completed=%s chunks=%s" % [str(completed_texts), str(chunks)])

	client.queue_free()


# ------------------------------------------------------------------------------
# 9. Hardening Regression: WHATWG SSE EOF rule (unterminated trailing data:)
# ------------------------------------------------------------------------------
func _test_unterminated_eof_events() -> void:
	print("\n9. Regression: WHATWG SSE EOF drops unterminated data: & emits stream_truncated:")
	for endpoint in ["/unterminated-eof", "/unterminated-single-nl"]:
		var client: _OpenUISSEClient = _OpenUISSEClient.new()
		root.add_child(client)

		var chunks: Array = []
		var completed := [false]
		var err_codes: Array = []

		client.chunk_received.connect(func(d: String) -> void: chunks.append(d))
		client.stream_completed.connect(func(_ft: String) -> void: completed[0] = true)
		client.stream_error.connect(func(c: String, _m: String, _t: String) -> void: err_codes.append(c))

		client.start_get("http://127.0.0.1:%d%s" % [_TEST_SERVER_PORT, endpoint], {}, "auto")
		var finished := await _run_sse_until_done(client)

		var expected_first := "good" if endpoint == "/unterminated-eof" else "good2"
		_assert_ok(
			"%s delivered only terminated event (dropped trailing unterminated data:)" % endpoint,
			finished and chunks.size() == 1 and chunks[0] == expected_first,
			"chunks=%s" % str(chunks)
		)
		_assert_ok(
			"%s did NOT claim stream_completed and emitted stream_truncated" % endpoint,
			not completed[0] and client.get_state() == "error" and err_codes == ["stream_truncated"],
			"completed=%s state=%s errs=%s" % [str(completed[0]), client.get_state(), str(err_codes)]
		)

		client.queue_free()


# ------------------------------------------------------------------------------
# 10. Hardening Regression: Server drop mid-body emits stream_error
# ------------------------------------------------------------------------------
func _test_midbody_connection_drop() -> void:
	print("\n10. Regression: Mid-body TCP drop emits stream_error (not stream_completed):")
	var client: _OpenUISSEClient = _OpenUISSEClient.new()
	root.add_child(client)

	var chunks: Array = []
	var completed := [false]
	var err_codes: Array = []

	client.chunk_received.connect(func(d: String) -> void: chunks.append(d))
	client.stream_completed.connect(func(_ft: String) -> void: completed[0] = true)
	client.stream_error.connect(func(c: String, _m: String, _t: String) -> void: err_codes.append(c))

	client.start_get("http://127.0.0.1:%d/midbody-drop" % _TEST_SERVER_PORT, {}, "auto")
	var finished := await _run_sse_until_done(client)

	_assert_ok("Partial chunk before drop was received", finished and chunks == ["partial-ok"], "chunks=%s" % str(chunks))
	_assert_ok("stream_completed did NOT fire on mid-body drop", not completed[0])
	_assert_ok("Mid-body drop transitioned to error and emitted stream_error", client.get_state() == "error" and err_codes.size() == 1, "state=%s errs=%s" % [client.get_state(), str(err_codes)])

	client.queue_free()


# ------------------------------------------------------------------------------
# 11. Hardening Regression: read_timeout_sec fires on stalled headers & body
# ------------------------------------------------------------------------------
func _test_read_timeout_stalls() -> void:
	print("\n11. Regression: read_timeout_sec fires on stalled headers & stalled body:")
	for endpoint in ["/stalled-headers", "/stalled-body"]:
		var client: _OpenUISSEClient = _OpenUISSEClient.new()
		client.read_timeout_sec = 0.15
		root.add_child(client)

		var chunks: Array = []
		var completed := [false]
		var err_codes: Array = []

		client.chunk_received.connect(func(d: String) -> void: chunks.append(d))
		client.stream_completed.connect(func(_ft: String) -> void: completed[0] = true)
		client.stream_error.connect(func(c: String, _m: String, _t: String) -> void: err_codes.append(c))

		client.start_get("http://127.0.0.1:%d%s" % [_TEST_SERVER_PORT, endpoint], {}, "auto")
		var finished := await _run_sse_until_done(client, 3.0)

		_assert_ok(
			"%s triggered timeout error via read_timeout_sec" % endpoint,
			finished and not completed[0] and client.get_state() == "error" and err_codes == ["timeout"],
			"finished=%s completed=%s state=%s errs=%s" % [str(finished), str(completed[0]), client.get_state(), str(err_codes)]
		)
		if endpoint == "/stalled-body":
			_assert_ok("/stalled-body delivered chunk before stall timeout", chunks == ["before-stall"], str(chunks))

		client.queue_free()


# ------------------------------------------------------------------------------
# 12. Hardening Regression: Interior U+FEFF preserved across read boundary
# ------------------------------------------------------------------------------
func _test_interior_feff_preservation() -> void:
	print("\n12. Regression: Interior U+FEFF preserved across TCP read boundary:")
	var client: _OpenUISSEClient = _OpenUISSEClient.new()
	root.add_child(client)

	var completed_text := [""]
	var errors: Array = []

	client.stream_completed.connect(func(ft: String) -> void: completed_text[0] = ft)
	client.stream_error.connect(func(c: String, m: String, t: String) -> void: errors.append([c, m, t]))

	client.start_get("http://127.0.0.1:%d/interior-feff" % _TEST_SERVER_PORT, {}, "auto")
	var finished := await _run_sse_until_done(client)

	var expected := "A\uFEFFB"
	_assert_ok("Interior U+FEFF stream completed cleanly", finished and errors.is_empty(), str(errors))
	_assert_ok(
		"Interior U+FEFF preserved verbatim ('A\\uFEFFB')",
		completed_text[0] == expected and completed_text[0].length() == 3 and completed_text[0].unicode_at(1) == 0xFEFF,
		"got_len=%d unicode_at_1=%d" % [completed_text[0].length(), completed_text[0].unicode_at(1) if completed_text[0].length() >= 2 else -1]
	)

	client.queue_free()


# ------------------------------------------------------------------------------
# 13. Real examples/server/server.mjs Mock SSE End-to-End & Hardening Checks
# ------------------------------------------------------------------------------
func _test_example_server_mock_stream() -> void:
	print("\n13. Real examples/server/server.mjs Mock SSE End-to-End:")
	var client: _OpenUISSEClient = _OpenUISSEClient.new()
	root.add_child(client)

	var chunks: Array = []
	var completed_text := [""]
	var errors: Array = []

	client.chunk_received.connect(func(d: String) -> void: chunks.append(d))
	client.stream_completed.connect(func(ft: String) -> void: completed_text[0] = ft)
	client.stream_error.connect(func(c: String, m: String, t: String) -> void: errors.append([c, m, t]))

	client.start_post(
		"http://127.0.0.1:%d/api/chat" % _EXAMPLE_SERVER_PORT,
		{"messages": [{"role": "user", "content": "Show an analytics dashboard"}], "mode": "mock", "mockDelayMs": 1},
		{},
		"auto"
	)
	var finished := await _run_sse_until_done(client, 8.0)

	_assert_ok("Example server SSE completed with zero errors", finished and errors.is_empty(), str(errors))
	_assert_ok("Streamed multiple chunks from examples/server", chunks.size() > 5, "chunk_count=%d" % chunks.size())
	_assert_ok(
		"Received valid analytics OpenUI Lang payload",
		completed_text[0].contains("root = Stack(") and completed_text[0].contains("LineChart("),
		"len=%d" % completed_text[0].length()
	)

	client.queue_free()


func _test_example_server_hardening() -> void:
	print("\n14. Example Server Hardening (get_tickets, standalone edit root=, cloud+editMode):")
	# Check tools mock uses get_tickets
	var c1: _OpenUISSEClient = _OpenUISSEClient.new()
	root.add_child(c1)
	var tools_text := [""]
	c1.stream_completed.connect(func(ft: String) -> void: tools_text[0] = ft)
	c1.start_post(
		"http://127.0.0.1:%d/api/chat" % _EXAMPLE_SERVER_PORT,
		{"prompt": "Show live tickets tools", "mode": "mock", "mockDelayMs": 0},
		{},
		"auto"
	)
	await _run_sse_until_done(c1, 5.0)
	_assert_ok("Mock tools scenario calls get_tickets (matches chat_demo.gd)", tools_text[0].contains('Query("get_tickets"') and not tools_text[0].contains('list_tickets'))
	c1.queue_free()

	# Check standalone edit prompt has explicit root =
	var c2: _OpenUISSEClient = _OpenUISSEClient.new()
	root.add_child(c2)
	var standalone_edit := [""]
	c2.stream_completed.connect(func(ft: String) -> void: standalone_edit[0] = ft)
	c2.start_post(
		"http://127.0.0.1:%d/api/chat" % _EXAMPLE_SERVER_PORT,
		{"prompt": "edit forecast", "mode": "mock", "mockDelayMs": 0},
		{},
		"auto"
	)
	await _run_sse_until_done(c2, 5.0)
	_assert_ok("Standalone mock edit includes explicit root =", standalone_edit[0].contains("root = Stack("))
	c2.queue_free()

	# Check editMode: true returns clean patch without resetting root =
	var c3: _OpenUISSEClient = _OpenUISSEClient.new()
	root.add_child(c3)
	var patch_text := [""]
	c3.stream_completed.connect(func(ft: String) -> void: patch_text[0] = ft)
	c3.start_post(
		"http://127.0.0.1:%d/api/chat" % _EXAMPLE_SERVER_PORT,
		{"prompt": "Apply edit patch", "editMode": true, "mode": "mock", "mockDelayMs": 0},
		{},
		"auto"
	)
	await _run_sse_until_done(c3, 5.0)
	_assert_ok("editMode: true returns clean incremental patch", patch_text[0].contains("note = Callout(") and not patch_text[0].contains("root = "))
	c3.queue_free()

	# Check /api/prompt?cloud=1 vs /api/prompt?cloud=1&editMode=1
	var p_cloud := await _http_get_json(_EXAMPLE_SERVER_PORT, "/api/prompt?cloud=1")
	var p_cloud_edit := await _http_get_json(_EXAMPLE_SERVER_PORT, "/api/prompt?cloud=1&editMode=1")
	var cloud_str := str((p_cloud["body"] as Dictionary).get("prompt", ""))
	var cloud_edit_str := str((p_cloud_edit["body"] as Dictionary).get("prompt", ""))
	_assert_ok(
		"/api/prompt?cloud=1&editMode=1 appends Edit Mode section and differs from cloud=1",
		bool(p_cloud["ok"]) and bool(p_cloud_edit["ok"])
			and cloud_str.begins_with("]]>openui:config\n")
			and cloud_edit_str.begins_with("]]>openui:config\n")
			and cloud_str != cloud_edit_str
			and cloud_edit_str.contains("## Edit Mode"),
		"cloud_len=%d cloud_edit_len=%d" % [cloud_str.length(), cloud_edit_str.length()]
	)


# ------------------------------------------------------------------------------
# 15. Offline start_mock_stream()
# ------------------------------------------------------------------------------
func _test_mock_stream() -> void:
	print("\n15. Offline start_mock_stream():")
	var client: _OpenUISSEClient = _OpenUISSEClient.new()
	root.add_child(client)

	var sample := "root = Card([Text(\"Offline mock 🚀 stream works!\")])"
	var chunks: Array = []
	var completed_text := [""]

	client.chunk_received.connect(func(d: String) -> void: chunks.append(d))
	client.stream_completed.connect(func(ft: String) -> void: completed_text[0] = ft)

	client.start_mock_stream(sample, 10, 0.0)
	var finished := await _run_sse_until_done(client)

	_assert_ok("Mock stream finished cleanly", finished and client.get_state() == "completed")
	_assert_ok("Delivered progressive chunks", chunks.size() >= 4, "chunks=%d" % chunks.size())
	_assert_ok("Reassembled exact text including emoji", completed_text[0] == sample, "got='%s'" % completed_text[0])

	client.queue_free()


# ------------------------------------------------------------------------------
# 16. OpenUITheme Tokens & Godot Theme Builder
# ------------------------------------------------------------------------------
func _test_theme_tokens() -> void:
	print("\n16. OpenUITheme Dark & Light Design Tokens:")
	var dark_t := _OpenUITheme.new("dark")
	var light_t := _OpenUITheme.new("light")

	_assert_ok("Dark bg is #09090B", dark_t.bg().is_equal_approx(Color("#09090B")))
	_assert_ok("Light bg is #F7F7F8", light_t.bg().is_equal_approx(Color("#F7F7F8")))
	_assert_ok("Brand accent is #155DFC", dark_t.accent().is_equal_approx(Color("#155DFC")))
	_assert_ok("Destructive is #E7000B", dark_t.destructive().is_equal_approx(Color("#E7000B")))
	_assert_ok("8-series & 6-color chart palettes populated", dark_t.chart_palette().size() == 8 and dark_t.chart_palette_6().size() == 6)

	var godot_dark := dark_t.build_godot_theme()
	var godot_light := light_t.build_godot_theme()
	_assert_ok("build_godot_theme() returns valid Theme (dark & light)", godot_dark is Theme and godot_light is Theme)
	_assert_ok(
		"StyleBox builders work across variants",
		dark_t.make_panel("card") is StyleBoxFlat
			and dark_t.make_card_hover("card") is StyleBoxFlat
			and dark_t.make_button("primary", "hover") is StyleBoxFlat
			and dark_t.make_input("focus") is StyleBoxFlat
			and dark_t.make_tag("success") is StyleBoxFlat
			and dark_t.make_callout("warning") is StyleBoxFlat
	)


# ------------------------------------------------------------------------------
# 17. Native _draw() Chart Widgets & Finite Coordinate Math Hardening
# ------------------------------------------------------------------------------
static func _is_scale_strictly_finite(scale: Dictionary) -> bool:
	if not scale.has("min") or not scale.has("max") or not scale.has("step") or not scale.has("ticks"):
		return false
	var smin := float(scale["min"])
	var smax := float(scale["max"])
	var step := float(scale["step"])
	var ticks: Array = scale["ticks"]
	if not is_finite(smin) or not is_finite(smax) or not is_finite(step):
		return false
	if step <= 0.0 or smax <= smin or not is_finite(smax - smin):
		return false
	if ticks.size() < 2:
		return false
	for tv in ticks:
		if not is_finite(float(tv)):
			return false
	return true


func _test_chart_widgets() -> void:
	print("\n17. Native _draw() Chart Widgets & Finite Coordinate Math:")
	var dark_t := _OpenUITheme.new("dark")
	var light_t := _OpenUITheme.new("light")

	# Direct nice_bounds overflow & non-finite guards
	var extreme_bounds := _OpenUIChartBase.nice_bounds(-1e308, 1e308)
	_assert_ok(
		"OpenUIChartBase.nice_bounds(-1e308, 1e308) returns strictly finite bounds/ticks",
		_is_scale_strictly_finite(extreme_bounds),
		str(extreme_bounds)
	)
	var nan_bounds := _OpenUIChartBase.nice_bounds(NAN, INF)
	_assert_ok(
		"OpenUIChartBase.nice_bounds(NAN, INF) returns strictly finite fallback bounds/ticks",
		_is_scale_strictly_finite(nan_bounds),
		str(nan_bounds)
	)

	var host := Control.new()
	host.size = Vector2(640.0, 400.0)
	root.add_child(host)

	# 1) Bar Chart geometry, ticks, hover, extreme values, and empty state
	var bar := _OpenUIBarChart.new()
	bar.size = Vector2(560.0, 260.0)
	host.add_child(bar)
	bar.configure(["Q1", "Q2", "Q3", "Q4"], [
		{"name": "Revenue", "values": [1200, 1850, 2400, 3100]},
		{"name": "Cost", "values": [800, 1100, 1450, 1700]},
	], {"variant": "grouped", "horizontal": false, "x_label": "Quarter", "y_label": "USD", "height": 260}, dark_t)
	await process_frame
	await process_frame
	var bar_grouped_ok: bool = (
		bar._category_count == 4
		and bar._plot_rect.size.x > 100.0
		and bar._plot_rect.size.y > 80.0
		and _is_scale_strictly_finite(bar._last_scale)
		and float(bar._last_scale["max"]) >= 3100.0
		and float(bar._last_scale["min"]) <= 0.0
	)
	var bar_mm := InputEventMouseMotion.new()
	bar_mm.position = bar._plot_rect.position + bar._plot_rect.size * Vector2(0.35, 0.5)
	bar._gui_input(bar_mm)
	var bar_hover_hit: int = bar._hovered_category
	# Stacked + negative + partial/null streaming update in place
	bar.configure(["Q1", "Q2", "Q3"], [
		{"name": "Net", "values": [-250, null, 980]},
		{"name": "Bonus", "values": [120, 400]},
	], {"variant": "stacked", "horizontal": true, "height": 240}, light_t)
	await process_frame
	var bar_stacked_ok: bool = (
		bar._category_count == 3
		and _is_scale_strictly_finite(bar._last_scale)
		and float(bar._last_scale["min"]) <= -250.0
		and float(bar._last_scale["max"]) >= 980.0
	)
	# Extreme values finite guard
	bar.configure(["Low", "High"], [{"name": "Extreme", "values": [-1e308, 1e308]}], {"variant": "grouped"}, dark_t)
	await process_frame
	var bar_extreme_ok: bool = _is_scale_strictly_finite(bar._last_scale)
	# Empty data
	bar.configure([], [], {}, dark_t)
	await process_frame
	_assert_ok(
		"OpenUIBarChartWidget geometry, ticks, hover hit, stacked/negative, extreme finite & empty verified",
		bar_grouped_ok and bar_hover_hit == 1 and bar_stacked_ok and bar_extreme_ok and bar._category_count == 0,
		"grouped=%s hover=%d stacked=%s extreme=%s empty_cnt=%d" % [str(bar_grouped_ok), bar_hover_hit, str(bar_stacked_ok), str(bar_extreme_ok), bar._category_count]
	)

	# 2) Line / Area Chart geometry, ticks, curve sampling, hover, extreme values
	var line := _OpenUILineChart.new()
	line.size = Vector2(560.0, 260.0)
	host.add_child(line)
	line.configure(["Jan", "Feb", "Mar", "Apr", "May"], [
		{"name": "Actual", "values": [10, 25, null, 40, 55]},
		{"name": "Forecast", "values": [12, 22, 32, 42, 52]},
	], {"variant": "natural", "filled": true, "x_label": "Month", "y_label": "Users", "height": 260}, dark_t)
	await process_frame
	await process_frame
	var line_mm := InputEventMouseMotion.new()
	line_mm.position = line._plot_rect.position + line._plot_rect.size * Vector2(0.5, 0.5)
	line._gui_input(line_mm)
	var sample_natural := line._sample_curve([Vector2(10, 100), Vector2(50, 60), Vector2(90, 80)])
	var line_natural_ok: bool = (
		line._point_count == 5
		and line._plot_rect.size.x > 100.0
		and line._plot_rect.size.y > 80.0
		and _is_scale_strictly_finite(line._last_scale)
		and float(line._last_scale["max"]) >= 55.0
		and line._hovered_index == 2
		and sample_natural.size() > 10
	)
	line.configure(["A", "B", "C"], [{"name": "Delta", "values": [-15, 0, 20]}], {"variant": "step", "filled": false}, light_t)
	await process_frame
	var sample_step := line._sample_curve([Vector2(10, 100), Vector2(50, 60), Vector2(90, 80)])
	var line_step_ok: bool = _is_scale_strictly_finite(line._last_scale) and float(line._last_scale["min"]) <= -15.0 and sample_step.size() == 5
	line.configure(["Min", "Max"], [{"name": "Huge", "values": [-1e308, 1e308]}], {"variant": "linear"}, dark_t)
	await process_frame
	var line_extreme_ok: bool = _is_scale_strictly_finite(line._last_scale)
	line.configure([], [], {"variant": "linear"}, dark_t)
	await process_frame
	_assert_ok(
		"OpenUILineChartWidget geometry, ticks, splines/step, hover hit, extreme finite & empty verified",
		line_natural_ok and line_step_ok and line_extreme_ok and line._point_count == 0,
		"natural=%s step=%s extreme=%s empty_cnt=%d" % [str(line_natural_ok), str(line_step_ok), str(line_extreme_ok), line._point_count]
	)

	# 3) Pie / Donut / SemiCircular Chart geometry, slice shares, hover hit, extreme & empty
	var pie := _OpenUIPieChart.new()
	pie.size = Vector2(520.0, 260.0)
	host.add_child(pie)
	pie.configure(["Enterprise", "Growth", "Starter"], [540, 310, 150], {"variant": "donut", "appearance": "circular"}, dark_t)
	await process_frame
	await process_frame
	var pie_ring_r: float = (pie._inner_r + pie._outer_r) * 0.5
	var pie_mm := InputEventMouseMotion.new()
	# Angle 0 (right of center) sits inside slice 0 (starts at -PI/2, sweeps 54% of TAU > PI/2)
	pie_mm.position = pie._pie_center + Vector2(pie_ring_r, 0.0)
	pie._gui_input(pie_mm)
	var pie_donut_ok: bool = (
		pie._slices.size() == 3
		and is_equal_approx(pie._total, 1000.0)
		and is_equal_approx(float((pie._slices[0] as Dictionary)["pct"]), 54.0)
		and pie._outer_r > 30.0
		and pie._inner_r > 15.0
		and pie._hovered_slice == 0
	)
	pie.configure(["Used", "Free"], [72, 28], {"variant": "donut", "appearance": "semiCircular"}, light_t)
	await process_frame
	var semi_sweep: float = float((pie._slices[1] as Dictionary)["end_a"]) - float((pie._slices[0] as Dictionary)["start_a"])
	var pie_semi_ok: bool = pie._slices.size() == 2 and is_equal_approx(semi_sweep, PI)
	pie.configure(["BigA", "BigB"], [1e308, 1e308], {"variant": "pie"}, dark_t)
	await process_frame
	var pie_extreme_ok: bool = pie._slices.size() == 2 and is_equal_approx(float((pie._slices[0] as Dictionary)["pct"]), 50.0)
	pie.configure(["Partial", "Bad"], [null, -10], {"variant": "pie"}, dark_t)
	await process_frame
	_assert_ok(
		"OpenUIPieChartWidget slices, donut/semiCircular angles, hover hit, extreme finite & empty verified",
		pie_donut_ok and pie_semi_ok and pie_extreme_ok and pie._slices.is_empty(),
		"donut=%s semi=%s extreme=%s empty=%s" % [str(pie_donut_ok), str(pie_semi_ok), str(pie_extreme_ok), str(pie._slices.is_empty())]
	)

	# 4) Scatter / Bubble Chart geometry, projection, bubble sizing, hover hit, extreme & empty
	var scatter := _OpenUIScatterChart.new()
	scatter.size = Vector2(560.0, 260.0)
	host.add_child(scatter)
	scatter.configure([
		{"name": "Cluster A", "points": [{"x": -10, "y": 20, "z": 15}, {"x": 5, "y": 45, "z": 60}, {"x": null, "y": 10}]},
		{"name": "Cluster B", "points": [{"x": 12, "y": -8, "z": 30}, {"x": 22, "y": 38, "z": 90}]},
	], {"x_label": "Latency (ms)", "y_label": "Score", "height": 260}, dark_t)
	await process_frame
	await process_frame
	var pts_finite := scatter._screen_points.size() == 4
	for sp in scatter._screen_points:
		var pos: Vector2 = (sp as Dictionary)["pos"]
		if not is_finite(pos.x) or not is_finite(pos.y) or not scatter._plot_rect.grow(1.0).has_point(pos):
			pts_finite = false
	var sc_mm := InputEventMouseMotion.new()
	if scatter._screen_points.size() > 0:
		sc_mm.position = (scatter._screen_points[0] as Dictionary)["pos"]
		scatter._gui_input(sc_mm)
	var scatter_main_ok: bool = (
		pts_finite
		and _is_scale_strictly_finite(scatter._last_x_scale)
		and _is_scale_strictly_finite(scatter._last_y_scale)
		and scatter._bubble_radius(90.0) > scatter._bubble_radius(15.0)
		and scatter._hovered_pt_idx == 0
	)
	scatter.configure([{"name": "Extreme", "points": [{"x": -1e308, "y": -1e308, "z": 1e308}, {"x": 1e308, "y": 1e308, "z": -1e308}]}], {}, dark_t)
	await process_frame
	var scatter_extreme_ok: bool = (
		scatter._screen_points.size() == 2
		and _is_scale_strictly_finite(scatter._last_x_scale)
		and _is_scale_strictly_finite(scatter._last_y_scale)
		and is_finite(((scatter._screen_points[0] as Dictionary)["pos"] as Vector2).x)
		and is_finite(((scatter._screen_points[1] as Dictionary)["pos"] as Vector2).y)
	)
	scatter.configure([], {}, dark_t)
	await process_frame
	_assert_ok(
		"OpenUIScatterChartWidget projection, scales, bubble sizing, hover hit, extreme finite & empty verified",
		scatter_main_ok and scatter_extreme_ok and scatter._screen_points.is_empty(),
		"main=%s extreme=%s empty=%s" % [str(scatter_main_ok), str(scatter_extreme_ok), str(scatter._screen_points.is_empty())]
	)

	host.queue_free()
	await process_frame
