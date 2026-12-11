#!/usr/bin/env bash
set -euo pipefail

# One-command verification harness for openui-godot.
# Runs Godot project import, Level 1 + Level 2 conformance, streaming fuzz,
# headless runtime tests, SSE + theme + chart integration tests, spec export,
# and @openuidev/lang-core prompt/parser parity checks.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$REPO_ROOT"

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
NODE_BIN="${NODE_BIN:-$(resolve_bin node /opt/homebrew/bin/node)}"

if [[ -z "$GODOT_BIN" ]]; then
	echo "[FAIL] Godot 4 binary not found. Put 'godot' on PATH or set GODOT_BIN." >&2
	exit 1
fi

if [[ -z "$NODE_BIN" ]]; then
	echo "[FAIL] Node.js binary not found. Put 'node' on PATH or set NODE_BIN." >&2
	exit 1
fi

TOTAL_STEPS=9
PASSED_STEPS=0
START_TS="$(date +%s)"

print_banner() {
	echo ""
	echo "================================================================================"
	echo "  $1"
	echo "================================================================================"
}

run_step() {
	local step_num="$1"
	local title="$2"
	shift 2

	print_banner "[$step_num/$TOTAL_STEPS] $title"
	echo "+ $*"
	echo ""
	if "$@"; then
		PASSED_STEPS=$((PASSED_STEPS + 1))
		echo ""
		echo "[PASS] ($step_num/$TOTAL_STEPS) $title"
	else
		local rc=$?
		echo ""
		echo "================================================================================"
		echo "  [FAIL] ($step_num/$TOTAL_STEPS) $title (exit code $rc)"
		echo "================================================================================"
		exit "$rc"
	fi
}

echo "openui-godot — Full Verification Suite"
echo "Repo:  $REPO_ROOT"
echo "Godot: $("$GODOT_BIN" --version 2>/dev/null || echo "$GODOT_BIN")"
echo "Node:  $("$NODE_BIN" --version 2>/dev/null || echo "$NODE_BIN")"

run_step 1 "Godot Project Import & Script Verification" \
	"$GODOT_BIN" --headless --path . --import --quit

run_step 2 "OpenUI 1.0 Conformance (Level 1 + Level 2 Interactions + Validation)" \
	"$GODOT_BIN" --headless --path . --script res://tests/run_conformance.gd

run_step 3 "Streaming Fuzz, Message Protocol, Library & Adversarial Suite" \
	"$GODOT_BIN" --headless --path . --script res://tests/run_streaming_fuzz.gd

run_step 4 "Runtime Reconciler, Queries, Mutations, Forms & Security Suite" \
	"$GODOT_BIN" --headless --path . --script res://tests/run_runtime_tests.gd

run_step 5 "SSE Client, Theme Tokens & Native Chart Integration Suite" \
	"$GODOT_BIN" --headless --path . --script res://tests/run_sse_integration.gd

run_step 6 "Pure-GDScript OpenUIPrompt, Cloud Config & SSE Presets Parity Suite" \
	"$GODOT_BIN" --headless --path . --script res://tests/run_prompt_tests.gd

run_step 7 "Extra Widgets (88 Controls), Charts, Calendar, Shimmer, Themes & Editor Dock" \
	"$GODOT_BIN" --headless --path . --script res://tests/run_extra_widgets.gd

run_step 8 "Export Standard Library Spec (openui-spec.json)" \
	"$GODOT_BIN" --headless --path . --script res://tests/export_spec.gd

run_step 9 "@openuidev/lang-core System Prompt & Parser Parity Verification" \
	"$NODE_BIN" tests/verify_prompt_parity.mjs examples/server/openui-spec.json

END_TS="$(date +%s)"
ELAPSED=$((END_TS - START_TS))

echo ""
echo "================================================================================"
echo "  ALL $PASSED_STEPS/$TOTAL_STEPS VERIFICATION SUITES PASSED (${ELAPSED}s)"
echo "================================================================================"
