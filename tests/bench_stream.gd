extends SceneTree

## Headless Streaming Performance Benchmark for openui-godot.
## Streams a realistic ~6.5KB multi-component OpenUI Lang dashboard (~294 deltas
## of up to 38 chars) across 1 warmup + 7 measured runs in BOTH:
##   1. Direct per-delta mode (append_chunk + flush_now on every delta)
##   2. Real localhost HTTP SSE burst mode (8 SSE deltas/burst with OpenUISSEClient
##      start_chat_completions() + coalesce_deltas_per_poll = true)
##
## Run with:
##   godot --headless --path /Users/pranav/developer/openui-godot --script res://tests/bench_stream.gd

const WARMUP_RUNS: int = 1
const MEASURED_RUNS: int = 7
const MAX_DELTA_CHARS: int = 38
const BURST_DELTAS: int = 8
const BENCH_PORT: int = 18799

var _server_pid: int = -1
var _server_script_path: String = ""


func _initialize() -> void:
	_run_benchmark.call_deferred()


func _find_node_bin() -> String:
	if FileAccess.file_exists("/opt/homebrew/bin/node"):
		return "/opt/homebrew/bin/node"
	if FileAccess.file_exists("/usr/local/bin/node"):
		return "/usr/local/bin/node"
	return "node"


func _cleanup_server() -> void:
	if _server_pid > 0:
		OS.kill(_server_pid)
		_server_pid = -1
	if not _server_script_path.is_empty() and FileAccess.file_exists(_server_script_path):
		DirAccess.remove_absolute(_server_script_path)
		_server_script_path = ""


func _build_dashboard_program() -> String:
	# Rich ~6.5KB multi-component OpenUI Lang 1.1 dashboard using OpenUIStandardLibrary
	# (Hero card, Tags, Callout, 4 KPI Cards, BarChart, LineChart, PieChart, Tabs with
	# Table/ListBlock/EntityList/Steps/CodeBlock, Accordion, and interactive reactive Form).
	var lines: PackedStringArray = PackedStringArray([
		'root = Stack([heroCard, kpiRow, chartsRow, tabsCard, formCard], "column", "l")',
		'$region = "us-east"',
		'$timeframe = "30d"',
		'$alertThreshold = 95',
		'$ownerEmail = "ops@orbital.dev"',
		'$incidentNote = ""',
		'heroCard = Card([heroHeader, heroTags, heroNote], "card", "column", "s")',
		'heroHeader = CardHeader("Orbital Telemetry & Revenue Ops", "Multi-region fleet health, SaaS ARR velocity, and incident triage")',
		'heroTags = TagBlock([tagProd, tagSla, tagRegion, tagStream, tagVersion], "sm")',
		'tagProd = Tag("Production", "activity", "sm", "success")',
		'tagSla = Tag("99.98% SLA", "shield", "sm", "info")',
		'tagRegion = Tag("Region: " + $region, "globe", "sm", "purple")',
		'tagStream = Tag("Window: " + $timeframe, "clock", "sm", "neutral")',
		'tagVersion = Tag("OpenUI 1.1", "sparkles", "sm", "pink")',
		'heroNote = Callout("info", "Pipeline Nominal", "All telemetry collectors reporting sub-12ms ingest across 6 zones.")',
		'kpiRow = Stack([kpiCard1, kpiCard2, kpiCard3, kpiCard4], "row", "m")',
		'kpiCard1 = Card([kpi1, kpi1Sub], "card", "column", "xs")',
		'kpi1 = Metric("Monthly Recurring Revenue", "$1,482,900", "+18.4%", "up")',
		'kpi1Sub = TextContent("Net dollar retention at 124.2% across enterprise", "small")',
		'kpiCard2 = Card([kpi2, kpi2Sub], "card", "column", "xs")',
		'kpi2 = Metric("Active Streaming Sessions", 48290, "+11.2%", "up")',
		'kpi2Sub = TextContent("Peak concurrency reached 54,120 during EU open", "small")',
		'kpiCard3 = Card([kpi3, kpi3Sub], "card", "column", "xs")',
		'kpi3 = Metric("Global p95 Latency", "14.2 ms", "-3.8 ms", "up")',
		'kpi3Sub = TextContent("Edge cache hit ratio steady at 97.6% worldwide", "small")',
		'kpiCard4 = Card([kpi4, kpi4Sub], "card", "column", "xs")',
		'kpi4 = Metric("Open Sev-2 Incidents", 2, "-4 vs last wk", "up")',
		'kpi4Sub = TextContent("Mean time to mitigation improved to 9m 18s", "small")',
		'chartsRow = Stack([revChartCard, latChartCard, mixChartCard], "row", "m")',
		'revChartCard = Card([revChartHdr, revChart], "card", "column", "s")',
		'revChartHdr = InlineHeader("Revenue by Tier", "Thousands USD across Enterprise, Growth, Starter")',
		'revChart = BarChart(["Jan", "Feb", "Mar", "Apr", "May", "Jun"], [revEnt, revGrowth, revStart], "stacked", "Month", "ARR ($k)", 220)',
		'revEnt = Series("Enterprise", [620, 680, 745, 810, 890, 965])',
		'revGrowth = Series("Growth", [290, 315, 340, 368, 395, 422])',
		'revStart = Series("Starter", [85, 88, 92, 95, 96, 98])',
		'latChartCard = Card([latChartHdr, latChart], "card", "column", "s")',
		'latChartHdr = InlineHeader("Frame Latency", "p50 vs p95 reconciliation time in ms")',
		'latChart = LineChart(["00:00", "04:00", "08:00", "12:00", "16:00", "20:00"], [latP50, latP95], "natural", "UTC Hour", "ms", 220)',
		'latP50 = Series("p50 ms", [1.4, 1.3, 1.8, 2.1, 1.9, 1.5])',
		'latP95 = Series("p95 ms", [3.1, 2.9, 4.2, 4.8, 4.1, 3.3])',
		'mixChartCard = Card([mixChartHdr, mixChart], "card", "column", "s")',
		'mixChartHdr = InlineHeader("Traffic by Region", "Percentage of active SSE streams")',
		'mixChart = PieChart([mixUsE, mixUsW, mixEu, mixAp, mixSa], "donut")',
		'mixUsE = Slice("US-East", 38)',
		'mixUsW = Slice("US-West", 24)',
		'mixEu = Slice("EU-Central", 22)',
		'mixAp = Slice("AP-Northeast", 11)',
		'mixSa = Slice("SA-East", 5)',
		'tabsCard = Card([tabsHdr, mainTabs], "card", "column", "s")',
		'tabsHdr = InlineHeader("Operational Drilldown", "Live service matrix, rollouts, and diagnostics")',
		'mainTabs = Tabs([tabServices, tabEvents, tabRunbook])',
		'tabServices = TabItem("services", "Service Matrix", [serviceTable])',
		'serviceTable = Table([colService, colRegion, colUptime, colP95, colStatus])',
		'colService = Col("Service", ["gateway-edge", "sse-broker", "prompt-compiler", "query-router", "state-sync", "chart-worker"], "string")',
		'colRegion = Col("Region", ["us-east", "us-east", "us-west", "eu-central", "us-east", "ap-northeast"], "string")',
		'colUptime = Col("Uptime %", [99.99, 99.98, 100.0, 99.97, 99.99, 99.95], "number")',
		'colP95 = Col("p95 (ms)", [4.2, 6.8, 2.1, 11.4, 3.9, 14.2], "number")',
		'colStatus = Col("Health", ["Healthy", "Healthy", "Healthy", "Degraded", "Healthy", "Healthy"], "string")',
		'tabEvents = TabItem("events", "Recent Rollouts", [eventList, summaryEntities])',
		'eventList = ListBlock([ev1, ev2, ev3], "number", "default")',
		'ev1 = ListItem("v4.12.0 — Incremental Parser", "Cut streaming overhead across multi-KB responses", null, "Inspect", @ToAssistant("Inspect v4.12.0"))',
		'ev2 = ListItem("v4.11.8 — SSE Burst Coalescing", "Batches concurrent HTTP chunks into single reconciles", null, "Inspect", @ToAssistant("Inspect v4.11.8"))',
		'ev3 = ListItem("v4.11.5 — Edge TLS Resumption", "Cut cold SSE setup by 38ms in EU and AP", null, "Inspect", @ToAssistant("Inspect TLS"))',
		'summaryEntities = EntityList([{left: "Coordinator", right: "us-east-1a", rightVariant: "text"}, {left: "Worker Pods", right: "142 / 144", rightVariant: "number"}, {left: "Token Throughput", right: "1.84B / day", rightVariant: "number"}], "small", {left: "Dimension", right: "Reading", rightVariant: "text"})',
		'tabRunbook = TabItem("runbook", "Runbook", [runbookSteps, runbookCode])',
		'runbookSteps = Steps([step1, step2, step3])',
		'step1 = StepsItem("Enable Coalescing", "Set coalesce_deltas_per_poll = true for burst streams.")',
		'step2 = StepsItem("Verify Cache", "Reuse completed ElementNode references in O(1).")',
		'step3 = StepsItem("Run Suite", "Execute tests/run_all.sh for OpenUI 1.0 parity.")',
		'runbookCode = CodeBlock("gdscript", "sse.coalesce_deltas_per_poll = true\\nsse.start_chat_completions(OpenUISSEClient.PRESET_OPENAI, key, \\"gpt-4o\\", msgs)")',
		'formCard = Card([formHdr, triageForm], "card", "column", "s")',
		'formHdr = InlineHeader("Incident Triage Controls", "Adjust reactive filters or submit a note")',
		'triageForm = Form("triage", formBtns, [fcRegion, fcWindow, fcThreshold, fcEmail, fcNote])',
		'fcRegion = FormControl("Target Region", Select("region", [SelectItem("us-east", "US-East"), SelectItem("us-west", "US-West"), SelectItem("eu-central", "EU-Central"), SelectItem("ap-northeast", "AP-Northeast")], "Select region", {required: true}, $region), "Filters telemetry")',
		'fcWindow = FormControl("Time Window", RadioGroup("timeframe", [RadioItem("1h", "Last 1h", "1h"), RadioItem("24h", "Last 24h", "24h"), RadioItem("7d", "Last 7d", "7d"), RadioItem("30d", "Last 30d", "30d")], "30d", {required: true}, $timeframe))',
		'fcThreshold = FormControl("SLA Threshold (%)", Slider("threshold", "discrete", 80, 100, 1, 95, "Min SLA", null, $alertThreshold))',
		'fcEmail = FormControl("On-Call Email", Input("email", "ops@orbital.dev", "email", {required: true, email: true}, $ownerEmail))',
		'fcNote = FormControl("Operator Note", TextArea("note", "Add triage summary...", 3, null, $incidentNote))',
		'formBtns = Buttons([btnApply, btnReset], "row")',
		'btnApply = Button("Apply Filter", @ToAssistant("Refresh for " + $region + " (" + $timeframe + ")", {region: $region, timeframe: $timeframe}), "primary")',
		'btnReset = Button("Reset Defaults", Action([@Reset($region, $timeframe, $alertThreshold, $incidentNote)]), "secondary")',
	])
	return "\n".join(lines)


func _split_deltas(source: String) -> Array:
	# Deterministic token-like deltas of up to MAX_DELTA_CHARS (~294 deltas on ~6.5KB)
	var deltas: Array = []
	var pos: int = 0
	var n: int = source.length()
	var step_idx: int = 0
	var sizes: Array = [16, 24, 15, 30, 20, 32, 14, 26, 28, 18, 22, 38, 13, 25, 19, 30]
	while pos < n:
		var sz: int = mini(int(sizes[step_idx % sizes.size()]), MAX_DELTA_CHARS)
		var take: int = mini(sz, n - pos)
		deltas.append(source.substr(pos, take))
		pos += take
		step_idx += 1
	return deltas


func _percentile(sorted_vals: Array, p: float) -> float:
	if sorted_vals.is_empty():
		return 0.0
	var idx: int = int(ceil(p * float(sorted_vals.size()))) - 1
	idx = clampi(idx, 0, sorted_vals.size() - 1)
	return float(sorted_vals[idx])


func _stats_ms(samples: Array) -> Dictionary:
	var s: Array = samples.duplicate()
	s.sort()
	var total: float = 0.0
	for v in s:
		total += float(v)
	return {
		"count": s.size(),
		"p50": _percentile(s, 0.50),
		"p95": _percentile(s, 0.95),
		"mean": total / float(maxi(1, s.size())),
		"max": float(s[s.size() - 1]) if not s.is_empty() else 0.0,
	}


func _count_controls(node: Node) -> int:
	var cnt: int = 1 if node is Control else 0
	for child in node.get_children():
		cnt += _count_controls(child)
	return cnt


func _start_sse_bench_server(deltas: Array) -> bool:
	var delta_json: String = JSON.stringify(deltas)
	var js: String = """
const http = require('http');
const PORT = %d;
const DELTAS = %s;
const BURST_SIZE = %d;

// Pre-build SSE burst buffers so server overhead is zero during measurement.
const BURSTS = [];
for (let i = 0; i < DELTAS.length; i += BURST_SIZE) {
  let chunk = '';
  const end = Math.min(i + BURST_SIZE, DELTAS.length);
  for (let j = i; j < end; j++) {
    chunk += 'data: ' + JSON.stringify({ choices: [{ delta: { content: DELTAS[j] } }] }) + '\\n\\n';
  }
  if (end >= DELTAS.length) {
    chunk += 'data: [DONE]\\n\\n';
  }
  BURSTS.push(Buffer.from(chunk, 'utf8'));
}

const server = http.createServer((req, res) => {
  const bodyChunks = [];
  req.on('data', c => bodyChunks.push(c));
  req.on('end', () => {
    if (req.url === '/health') {
      res.writeHead(200, { 'Content-Type': 'application/json' });
      res.end(JSON.stringify({ ok: true, bursts: BURSTS.length, deltas: DELTAS.length }));
      return;
    }
    if (req.url === '/v1/chat/completions') {
      res.writeHead(200, {
        'Content-Type': 'text/event-stream; charset=utf-8',
        'Cache-Control': 'no-cache',
        'Connection': 'close'
      });
      res.socket && res.socket.setNoDelay(true);
      let idx = 0;
      const sendNext = () => {
        if (idx >= BURSTS.length) {
          res.end();
          return;
        }
        res.write(BURSTS[idx++]);
        if (idx < BURSTS.length) {
          setTimeout(sendNext, 5);
        } else {
          res.end();
        }
      };
      sendNext();
      return;
    }
    res.writeHead(404);
    res.end('not found');
  });
});

server.listen(PORT, '127.0.0.1', () => {
  console.log('BENCH_READY');
});
""" % [BENCH_PORT, delta_json, BURST_DELTAS]

	_server_script_path = "/tmp/openui_bench_sse_%d.js" % OS.get_process_id()
	var f := FileAccess.open(_server_script_path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(js)
	f.close()

	_server_pid = OS.create_process(_find_node_bin(), PackedStringArray([_server_script_path]))
	if _server_pid <= 0:
		return false

	# Wait for /health
	var http := HTTPClient.new()
	var deadline: int = Time.get_ticks_msec() + 5000
	while Time.get_ticks_msec() < deadline:
		if http.connect_to_host("127.0.0.1", BENCH_PORT) == OK:
			var t_end: int = Time.get_ticks_msec() + 400
			while Time.get_ticks_msec() < t_end:
				http.poll()
				if http.get_status() == HTTPClient.STATUS_CONNECTED:
					http.request(HTTPClient.METHOD_GET, "/health", PackedStringArray())
					while http.get_status() == HTTPClient.STATUS_REQUESTING:
						http.poll()
						OS.delay_usec(1000)
					if http.has_response() and http.get_response_code() == 200:
						http.close()
						return true
					break
				OS.delay_usec(2000)
		http.close()
		OS.delay_msec(30)
	return false


func _run_direct_once(lib: OpenUILibrary, deltas: Array, print_errors: bool = false) -> Dictionary:
	var view := OpenUIView.new()
	view.position = Vector2.ZERO
	view.size = Vector2(1280, 900)
	view.set_library(lib)
	get_root().add_child(view)

	var per_delta_ms: Array = []
	var ttfc_ms: float = -1.0
	var run_start: int = Time.get_ticks_usec()

	for d in deltas:
		var t0: int = Time.get_ticks_usec()
		view.append_chunk(str(d))
		view.flush_now()
		var elapsed_ms: float = float(Time.get_ticks_usec() - t0) / 1000.0
		per_delta_ms.append(elapsed_ms)
		if ttfc_ms < 0.0 and view.get_root_container().get_child_count() > 0:
			ttfc_ms = float(Time.get_ticks_usec() - run_start) / 1000.0

	var fin_t0: int = Time.get_ticks_usec()
	view.finish_stream()
	var finish_ms: float = float(Time.get_ticks_usec() - fin_t0) / 1000.0
	var total_ms: float = float(Time.get_ticks_usec() - run_start) / 1000.0

	var errs: Array = view.get_errors()
	if print_errors and not errs.is_empty():
		for e in errs:
			if e is OpenUITypes.OpenUIError:
				printerr("  [ERR] %s" % JSON.stringify((e as OpenUITypes.OpenUIError).to_dict()))
			else:
				printerr("  [ERR] %s" % str(e))
	var ctrl_count: int = _count_controls(view.get_root_container())

	view.get_parent().remove_child(view)
	view.free()
	await process_frame

	return {
		"ttfc_ms": ttfc_ms,
		"per_delta_ms": per_delta_ms,
		"finish_ms": finish_ms,
		"total_ms": total_ms,
		"errors": errs.size(),
		"controls": ctrl_count,
	}


func _run_sse_burst_once(lib: OpenUILibrary, total_deltas: int, expected_text: String) -> Dictionary:
	var view := OpenUIView.new()
	view.position = Vector2.ZERO
	view.size = Vector2(1280, 900)
	view.set_library(lib)
	get_root().add_child(view)

	var sse := OpenUISSEClient.new()
	sse.coalesce_deltas_per_poll = true
	get_root().add_child(sse)

	# Mutable box for GDScript closure sharing (primitives are captured by value)
	var st: Dictionary = {
		"got_chunk": false,
		"burst_emissions": 0,
		"completed": false,
		"err_msg": "",
		"ttfc_ms": -1.0,
		"sse_start": Time.get_ticks_usec(),
	}
	var burst_times_ms: Array = []
	var amortized_times_ms: Array = []

	sse.chunk_received.connect(func(merged_delta: String) -> void:
		st["got_chunk"] = true
		st["burst_emissions"] = int(st["burst_emissions"]) + 1
		view.append_chunk(merged_delta)
		view.flush_now()
		if float(st["ttfc_ms"]) < 0.0 and view.get_root_container().get_child_count() > 0:
			st["ttfc_ms"] = float(Time.get_ticks_usec() - int(st["sse_start"])) / 1000.0
	)
	sse.stream_completed.connect(func(_full: String) -> void:
		st["completed"] = true
		view.finish_stream()
	)
	sse.stream_error.connect(func(code: String, message: String, _etype: String) -> void:
		st["err_msg"] = "%s: %s" % [code, message]
	)

	st["sse_start"] = Time.get_ticks_usec()
	sse.start_chat_completions(
		"http://127.0.0.1:%d/v1" % BENCH_PORT,
		"bench-key",
		"openui-bench",
		[{ "role": "user", "content": "Render orbital dashboard" }]
	)

	var deadline: int = Time.get_ticks_msec() + 15000
	while sse.is_active() and Time.get_ticks_msec() < deadline:
		st["got_chunk"] = false
		var pt0: int = Time.get_ticks_usec()
		sse.poll_once(0.001)
		var poll_ms: float = float(Time.get_ticks_usec() - pt0) / 1000.0
		if bool(st["got_chunk"]):
			burst_times_ms.append(poll_ms)
		else:
			OS.delay_usec(200)

	var burst_emissions: int = int(st["burst_emissions"])
	var avg_deltas_per_burst: float = float(total_deltas) / float(maxi(1, burst_emissions))
	for bms in burst_times_ms:
		amortized_times_ms.append(float(bms) / maxf(1.0, avg_deltas_per_burst))

	var final_ok: bool = bool(st["completed"]) and str(st["err_msg"]).is_empty() and sse.get_accumulated_text() == expected_text
	var err_count: int = view.get_errors().size()
	var ctrl_count: int = _count_controls(view.get_root_container())

	sse.get_parent().remove_child(sse)
	sse.free()
	view.get_parent().remove_child(view)
	view.free()
	await process_frame

	return {
		"ok": final_ok,
		"err_msg": str(st["err_msg"]),
		"ttfc_ms": float(st["ttfc_ms"]),
		"burst_times_ms": burst_times_ms,
		"amortized_times_ms": amortized_times_ms,
		"burst_emissions": burst_emissions,
		"avg_deltas_per_burst": avg_deltas_per_burst,
		"errors": err_count,
		"controls": ctrl_count,
	}


func _run_benchmark() -> void:
	var lib: OpenUILibrary = OpenUIStandardLibrary.create()
	var program: String = _build_dashboard_program()
	var deltas: Array = _split_deltas(program)

	print("\n================================================================================")
	print("  openui-godot — Headless Streaming Performance Benchmark")
	print("================================================================================")
	print("Program size:   %d bytes (%d lines)" % [program.to_utf8_buffer().size(), program.split("\n").size()])
	print("Deltas:         %d chunks (max %d chars, avg %.1f chars)" % [
		deltas.size(),
		MAX_DELTA_CHARS,
		float(program.length()) / float(deltas.size()),
	])
	print("Schedule:       %d warmup + %d measured runs (Direct + SSE %d-delta burst)" % [
		WARMUP_RUNS,
		MEASURED_RUNS,
		BURST_DELTAS,
	])

	if not _start_sse_bench_server(deltas):
		printerr("[FAIL] Could not start localhost SSE benchmark server on :%d" % BENCH_PORT)
		_cleanup_server()
		quit(1)
		return

	# 1. Direct per-delta runs
	var direct_ttfc_samples: Array = []
	var direct_delta_samples: Array = []
	var direct_total_samples: Array = []
	var direct_finish_samples: Array = []
	var direct_controls: int = 0
	var direct_errors: int = 0

	for r in range(WARMUP_RUNS + MEASURED_RUNS):
		var res: Dictionary = await _run_direct_once(lib, deltas, r == 0)
		if r >= WARMUP_RUNS:
			direct_ttfc_samples.append(res["ttfc_ms"])
			direct_delta_samples.append_array(res["per_delta_ms"])
			direct_total_samples.append(res["total_ms"])
			direct_finish_samples.append(res["finish_ms"])
			direct_controls = int(res["controls"])
			direct_errors += int(res["errors"])

	# 2. SSE burst runs (8 deltas/burst with burst coalescing)
	var sse_ttfc_samples: Array = []
	var sse_burst_samples: Array = []
	var sse_amortized_samples: Array = []
	var sse_emissions_total: int = 0
	var sse_failures: int = 0
	var sse_controls: int = 0
	var sse_errors: int = 0

	for r in range(WARMUP_RUNS + MEASURED_RUNS):
		var res: Dictionary = await _run_sse_burst_once(lib, deltas.size(), program)
		if not bool(res["ok"]):
			sse_failures += 1
			printerr("[FAIL] SSE burst run %d failed: %s" % [r, str(res["err_msg"])])
		if r >= WARMUP_RUNS:
			sse_ttfc_samples.append(res["ttfc_ms"])
			sse_burst_samples.append_array(res["burst_times_ms"])
			sse_amortized_samples.append_array(res["amortized_times_ms"])
			sse_emissions_total += int(res["burst_emissions"])
			sse_controls = int(res["controls"])
			sse_errors += int(res["errors"])

	_cleanup_server()

	var d_ttfc: Dictionary = _stats_ms(direct_ttfc_samples)
	var d_delta: Dictionary = _stats_ms(direct_delta_samples)
	var d_total: Dictionary = _stats_ms(direct_total_samples)
	var d_fin: Dictionary = _stats_ms(direct_finish_samples)
	var s_ttfc: Dictionary = _stats_ms(sse_ttfc_samples)
	var s_burst: Dictionary = _stats_ms(sse_burst_samples)
	var s_amort: Dictionary = _stats_ms(sse_amortized_samples)

	print("")
	print("Rendered Controls: %d (Direct errors=%d, SSE errors=%d, SSE failures=%d)" % [
		direct_controls, direct_errors, sse_errors, sse_failures,
	])
	print("SSE Coalesced Bursts / run: %.1f (avg %.2f deltas/burst)" % [
		float(sse_emissions_total) / float(MEASURED_RUNS),
		float(deltas.size() * MEASURED_RUNS) / float(maxi(1, sse_emissions_total)),
	])
	print("")
	print("Metric                                      |    p50 (ms) |    p95 (ms) |   mean (ms)")
	print("--------------------------------------------+-------------+-------------+------------")
	print("Direct time to first Control                | %11.3f | %11.3f | %10.3f" % [d_ttfc["p50"], d_ttfc["p95"], d_ttfc["mean"]])
	print("Direct push + evaluate + reconcile / delta  | %11.3f | %11.3f | %10.3f" % [d_delta["p50"], d_delta["p95"], d_delta["mean"]])
	print("Direct full stream wall time (all deltas)   | %11.3f | %11.3f | %10.3f" % [d_total["p50"], d_total["p95"], d_total["mean"]])
	print("Direct finish_stream() settle pass          | %11.3f | %11.3f | %10.3f" % [d_fin["p50"], d_fin["p95"], d_fin["mean"]])
	print("SSE time to first Control                   | %11.3f | %11.3f | %10.3f" % [s_ttfc["p50"], s_ttfc["p95"], s_ttfc["mean"]])
	print("SSE ingest + reconcile / burst (8 deltas)   | %11.3f | %11.3f | %10.3f" % [s_burst["p50"], s_burst["p95"], s_burst["mean"]])
	print("SSE amortized / delta within burst          | %11.3f | %11.3f | %10.3f" % [s_amort["p50"], s_amort["p95"], s_amort["mean"]])
	print("")

	var ok: bool = direct_errors == 0 and sse_errors == 0 and sse_failures == 0 and direct_controls > 50 and direct_controls == sse_controls
	quit(0 if ok else 1)
