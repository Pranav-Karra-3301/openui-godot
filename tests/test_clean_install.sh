#!/usr/bin/env bash
set -euo pipefail

# Clean-install packaging verification for openui-godot.
# Proves that copying ONLY `addons/openui/` into a brand-new Godot 4 project
# (with zero files from `examples/` or `tests/`) imports cleanly, enables the
# OpenUI plugin, streams a multi-component OpenUI Lang program, renders with
# zero parse/runtime errors, and exports a valid JSON Schema 2020-12 spec.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

resolve_bin() {
	local preferred="$1"
	local fallback="$2"
	if command -v "$preferred" >/dev/null 2>&1; then
		command -v "$preferred"
	elif [[ -x "$fallback" ]]; then
		echo "$fallback"
	else
		echo ""
	fi
}

GODOT_BIN="${GODOT_BIN:-$(resolve_bin godot /opt/homebrew/bin/godot)}"
if [[ -z "$GODOT_BIN" ]]; then
	echo "[FAIL] Godot 4 binary not found. Put 'godot' on PATH or set GODOT_BIN." >&2
	exit 1
fi

TMP_DIR="/tmp/openui_clean_install_test_$$"
cleanup() {
	rm -rf "$TMP_DIR"
}
trap cleanup EXIT

echo "================================================================================"
echo "  openui-godot — Clean Copy-One-Folder Install Verification"
echo "================================================================================"
echo "Godot:    $("$GODOT_BIN" --version 2>/dev/null || echo "$GODOT_BIN")"
echo "Temp dir: $TMP_DIR"
echo ""

mkdir -p "$TMP_DIR/addons"
cp -R "$REPO_ROOT/addons/openui" "$TMP_DIR/addons/openui"

# Detect major.minor Godot version for project.godot features tag (fallback 4.7)
GODOT_VER_RAW="$("$GODOT_BIN" --version 2>/dev/null || echo "4.7")"
GODOT_MAJOR_MINOR="$(echo "$GODOT_VER_RAW" | awk -F. '{print $1"."$2}')"
if [[ ! "$GODOT_MAJOR_MINOR" =~ ^[0-9]+\.[0-9]+$ ]]; then
	GODOT_MAJOR_MINOR="4.7"
fi

cat > "$TMP_DIR/project.godot" <<EOF
config_version=5

[application]

config/name="OpenUI Clean Install Smoke Test"
config/features=PackedStringArray("${GODOT_MAJOR_MINOR}", "Forward Plus")

[editor_plugins]

enabled=PackedStringArray("res://addons/openui/plugin.cfg")

[rendering]

renderer/rendering_method="gl_compatibility"
renderer/rendering_method.mobile="gl_compatibility"
EOF

cat > "$TMP_DIR/smoke_test.gd" <<'EOF'
extends SceneTree

var _passed: int = 0
var _failed: int = 0

func _initialize() -> void:
	_run.call_deferred()

func _check(label: String, cond: bool, detail: String = "") -> void:
	if cond:
		_passed += 1
		print("  [PASS] %s" % label)
	else:
		_failed += 1
		printerr("  [FAIL] %s%s" % [label, (" — " + detail) if not detail.is_empty() else ""])

func _run() -> void:
	print("\nRunning clean-install smoke checks...")

	# 1. Instantiate Standard Library
	var lib: OpenUILibrary = OpenUIStandardLibrary.create()
	_check("OpenUIStandardLibrary.create() succeeds", lib != null)
	_check(
		"Standard library exposes 88 components with root='Stack'",
		lib != null and lib.root == "Stack" and lib.get_component_names().size() == 88,
		"root=%s count=%d" % [lib.root if lib != null else "", lib.get_component_names().size() if lib != null else 0]
	)

	# 2. Mount OpenUIView in a clean SceneTree
	var view := OpenUIView.new()
	view.size = Vector2(1024, 768)
	view.set_library(lib)
	get_root().add_child(view)

	var seen_events: Array = []
	var seen_finished: Array = []
	view.action_triggered.connect(func(ev: Dictionary) -> void: seen_events.append(ev))
	view.stream_finished.connect(func(res: OpenUITypes.ParseResult) -> void: seen_finished.append(res))

	# 3. Stream a multi-component OpenUI Lang program in small incremental chunks
	var program: String = "\n".join(PackedStringArray([
		'$feedback = ""',
		'root = Stack([hdr, kpis, chartCard, tableCard, formCard], "column", "m")',
		'hdr = CardHeader("Clean Install Smoke Test", "Native Godot 4 OpenUI Renderer")',
		'kpis = Stack([m1, m2], "row", "m")',
		'm1 = Metric("Active Players", "12,480", "+14.2%", "up")',
		'm2 = Metric("Frame Budget", "0.8 ms", "-12%", "up")',
		'chartCard = Card([CardHeader("Quarterly Throughput"), barChart])',
		'barChart = BarChart(["Q1", "Q2", "Q3", "Q4"], [Series("Requests", [120, 185, 240, 310])], "grouped", "Quarter", "RPS")',
		'tableCard = Card([CardHeader("Edge Regions"), regionTable])',
		'regionTable = Table([Col("Region", ["US-East", "EU-West", "AP-South"]), Col("Latency (ms)", [18, 32, 49], "number")])',
		'formCard = Card([CardHeader("Quick Feedback"), feedbackForm])',
		'feedbackForm = Form("feedback", formButtons, [feedbackField])',
		'feedbackField = FormControl("Message", feedbackInput, "Sent via @ToAssistant")',
		'feedbackInput = Input("message", "Type your feedback...", "text", {required: true, minLength: 2}, $feedback)',
		'formButtons = Buttons([submitBtn])',
		'submitBtn = Button("Submit", @ToAssistant("Feedback: " + $feedback), "primary")',
	]))

	var chunk_size: int = 23
	var pos: int = 0
	var chunk_count: int = 0
	while pos < program.length():
		var piece: String = program.substr(pos, mini(chunk_size, program.length() - pos))
		view.append_chunk(piece)
		view.flush_now()
		pos += chunk_size
		chunk_count += 1
	view.finish_stream()
	await process_frame
	await process_frame

	var pr: OpenUITypes.ParseResult = view.get_parse_result()
	_check("Streamed %d chunks and emitted stream_finished" % chunk_count, chunk_count > 10 and seen_finished.size() == 1)
	_check("ParseResult has valid root Stack and incomplete=false", pr != null and pr.root != null and pr.root.type_name == "Stack" and not pr.incomplete)
	_check(
		"Zero parse errors",
		pr != null and pr.errors.is_empty(),
		str(pr.errors) if pr != null else "null ParseResult"
	)
	_check(
		"Zero runtime/view errors",
		view.get_errors().is_empty(),
		str(view.get_errors())
	)

	# 4. Verify all major components mounted as real Godot Controls
	for sid in ["hdr", "kpis", "m1", "m2", "chartCard", "barChart", "tableCard", "regionTable", "formCard", "feedbackForm", "feedbackInput", "submitBtn"]:
		var ctrl: Control = view.find_control_by_statement_id(sid)
		_check("Mounted control '%s'" % sid, ctrl != null and is_instance_valid(ctrl))

	# 5. Exercise interactive state binding + validated Button @ToAssistant action
	var input_ctrl: Control = view.find_control_by_statement_id("feedbackInput")
	var submit_ctrl: Control = view.find_control_by_statement_id("submitBtn")
	if input_ctrl is LineEdit and submit_ctrl is BaseButton:
		(input_ctrl as LineEdit).text = "Looks great!"
		(input_ctrl as LineEdit).text_changed.emit("Looks great!")
		await process_frame
		(submit_ctrl as BaseButton).pressed.emit()
		await process_frame
	_check(
		"Reactive $feedback + Form submit fires continue_conversation action",
		seen_events.size() == 1
			and str(seen_events[0].get("type", "")) == "continue_conversation"
			and str(seen_events[0].get("humanFriendlyMessage", "")) == "Feedback: Looks great!",
		str(seen_events)
	)

	# 6. Verify plugin.gd loads cleanly without preload/import errors, loads icon, and exports spec
	var plugin_script: Script = load("res://addons/openui/plugin.gd")
	_check("addons/openui/plugin.gd loads cleanly", plugin_script != null)
	var plugin_icon: Variant = plugin_script.call("load_icon") if plugin_script != null else null
	_check("plugin.gd load_icon() returns valid Texture2D", plugin_icon is Texture2D)
	var export_ok: bool = bool(plugin_script.call("export_spec_to", "res://openui-spec.json")) if plugin_script != null else false
	_check("plugin.gd export_spec_to() writes res://openui-spec.json", export_ok and FileAccess.file_exists("res://openui-spec.json"))

	# 7. Verify JSON Schema 2020-12 spec export & pure-GDScript prompt generation work standalone
	var spec_json: String = FileAccess.get_file_as_string("res://openui-spec.json") if export_ok else lib.to_spec_json()
	var parsed_spec: Variant = JSON.parse_string(spec_json)
	var spec_ok: bool = (
		parsed_spec is Dictionary
		and str((parsed_spec as Dictionary).get("root", "")) == "Stack"
		and ((parsed_spec as Dictionary).get("components", {}) as Dictionary).size() == 88
		and (((parsed_spec as Dictionary).get("schema", {}) as Dictionary).get("$defs", {}) as Dictionary).size() >= 88
		and ((parsed_spec as Dictionary).get("componentGroups", []) as Array).size() == 7
	)
	_check("library.to_spec_json() exports valid 88-component LibrarySpec (%d bytes)" % spec_json.length(), spec_ok)

	var prompt_str: String = OpenUIPrompt.generate(lib)
	_check("OpenUIPrompt.generate(lib) produces standalone system prompt (%d chars)" % prompt_str.length(), prompt_str.length() > 3000 and prompt_str.contains("RadarChart") and prompt_str.contains("EditableTable"))

	var dock_scene: PackedScene = load("res://addons/openui/editor/openui_preview_dock.tscn")
	_check("Editor Live Preview Dock scene loads cleanly on cold install", dock_scene != null)

	# 8. Clean teardown
	view.get_parent().remove_child(view)
	view.free()
	await process_frame
	await process_frame

	print("\nClean-install smoke result: %d passed, %d failed." % [_passed, _failed])
	quit(0 if _failed == 0 else 1)
EOF

IMPORT_LOG="$TMP_DIR/import.log"
SMOKE_LOG="$TMP_DIR/smoke.log"

echo "Step 1/2: Importing isolated Godot 4 project with ONLY addons/openui/..."
"$GODOT_BIN" --headless --path "$TMP_DIR" --import --quit 2>&1 | tee "$IMPORT_LOG"
if grep -q "ERROR:" "$IMPORT_LOG"; then
	echo "" >&2
	echo "[FAIL] Cold --import output contained ERROR: lines!" >&2
	grep -n "ERROR:" "$IMPORT_LOG" >&2
	exit 1
fi
echo "  [PASS] Cold --import completed with ZERO ERROR: lines"

echo ""
echo "Step 2/2: Running clean-install smoke script..."
"$GODOT_BIN" --headless --path "$TMP_DIR" --script res://smoke_test.gd 2>&1 | tee "$SMOKE_LOG"
if grep -q "ERROR:" "$SMOKE_LOG"; then
	echo "" >&2
	echo "[FAIL] Clean-install smoke script emitted ERROR: lines!" >&2
	grep -n "ERROR:" "$SMOKE_LOG" >&2
	exit 1
fi
echo "  [PASS] Smoke script completed with ZERO ERROR: lines"

echo ""
echo "================================================================================"
echo "  [PASS] Clean Copy-One-Folder Install Verification Succeeded"
echo "================================================================================"
