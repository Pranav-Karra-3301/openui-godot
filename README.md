# OpenUI for Godot (`openui-godot`)

**Native, pure-GDScript OpenUI Lang 1.0/1.1 streaming generative UI renderer for Godot 4 — zero WebViews, zero GDExtensions, zero native dependencies.**

[![CI](https://github.com/Pranav-Karra-3301/openui-godot/actions/workflows/test.yml/badge.svg)](https://github.com/Pranav-Karra-3301/openui-godot/actions/workflows/test.yml)
[![OpenUI 1.0 Level 1 Conformance](https://img.shields.io/badge/OpenUI_1.0_Level_1-59%2F59_Passed-16b76f)](tests/run_conformance.gd)
[![OpenUI 1.0 Level 2 Interactions](https://img.shields.io/badge/Level_2_Interactions-12%2F12_Passed-16b76f)](tests/run_conformance.gd)
[![Validation Rules](https://img.shields.io/badge/Validation_Rules-19%2F19_Passed-16b76f)](tests/run_conformance.gd)
[![Streaming Fuzz](https://img.shields.io/badge/Streaming_Fuzz-7%2C281_Assertions-155DFC)](tests/run_streaming_fuzz.gd)
[![Standard Components](https://img.shields.io/badge/Built--in_Components-88_Native_Controls-155DFC)](addons/openui/components/standard_library.gd)
[![Pure GDScript](https://img.shields.io/badge/Runtime-Pure_GDScript_4-7b72f2)](addons/openui/plugin.cfg)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue)](LICENSE)

Stream declarative [OpenUI Lang](https://openui.com) directly from an LLM into native Godot 4 `Control` trees, custom `_draw()` charts, reactive `$state` bindings, validated forms, async `Query()` / `Mutation()` host tools, and your own `.tscn` scenes — updated **in place** while preserving keyboard focus, caret position, and scroll offset across chunks.

> **Watch the 60-second demo:** [docs/media/demo.mp4](https://github.com/Pranav-Karra-3301/openui-godot/blob/main/docs/media/demo.mp4) ([direct raw playback](https://github.com/Pranav-Karra-3301/openui-godot/raw/main/docs/media/demo.mp4))

<p align="center">
  <img src="docs/media/game_01_bridge_dark.png" alt="ORBITAL // ZERO — Bridge Telemetry & Live 2D Starship" width="49%" />
  <img src="docs/media/game_02_missions_drones.png" alt="ORBITAL // ZERO — Live Host Tools, Custom .tscn Module & Mining Drones" width="49%" />
</p>
<p align="center">
  <img src="docs/media/game_05_burn_the_chat_easter_egg.png" alt="ORBITAL // ZERO — Burn the Chat Easter Egg & Golden Hull" width="49%" />
  <img src="docs/media/game_06_all_widgets_light.png" alt="ORBITAL // ZERO — Light Mode Component Atlas" width="49%" />
</p>

---

## Why `openui-godot`?

- **100% Upstream Spec Parity:** Passes **59/59** OpenUI Lang 1.0 Level 1 conformance fixtures (`spec/fixtures/1.0/`), **12/12** Level 2 live interaction suites, **19/19** validation rules, and **7,281** streaming fuzz & adversarial assertions (targeting `spec/fixtures/1.0/` with `spec/language.md` v1.1 grammar/semantics, including multi-chunk splits, `$state` bindings, message protocol holdback, O(N) DAG memoization, ReDoS guards, and untrusted-LLM budgets).
- **True Native Godot 4 Rendering (88 Controls & 9 `_draw()` Charts):** Every component renders to real Godot `Control` nodes (`PanelContainer`, `LineEdit`, `OptionButton`, `TabContainer`, `HSlider`, visual calendar `DatePicker`, inline `EditableTable`, `Carousel`, `ImageGallery`, structured card blocks, and 9 custom `_draw()` charts including cubic splines, radar, radial, single-stacked bar, and bubble scatter with hover tooltips). Customize via built-in Dark/Light `.tres` themes (`custom_theme`) or GPU shimmer placeholders (`pending_placeholder = "shimmer"`).
- **Sub-Millisecond In-Place Streaming & Edit Patches:** `OpenUINodeTree` reconciles controls by statement/component identity with completed-subtree caching and incremental streaming parsing (**0.84 ms** p50 direct push+reconcile, **0.24 ms** p50 amortized SSE delta), preserving focus, caret position, and scroll offset across streaming chunks and `apply_edit_patch()` / `begin_edit()` edits.
- **Zero-Node Pure-GDScript Prompt Generation + Editor Live Preview Dock:** Generate byte-for-byte `@openuidev/lang-core`-identical system prompts and OpenUI Gateway `]]>openui:config` payloads directly in GDScript (`OpenUIPrompt.generate(lib)`), connect straight to OpenUI Gateway, Nebius, OpenAI, or Ollama via `OpenUISSEClient.start_chat_completions()`, and iterate live inside Godot Editor's built-in **OpenUI Preview** bottom dock.
- **Playable Demo Game Included (`ORBITAL // ZERO`):** Press **F5** in Godot to pilot a live 60 FPS 2D starship directly through streaming OpenUI consoles (thrust sliders, shield/cloak/disco switches, drone-crafting forms, live `Query()`/`Mutation()` tools, custom `.tscn` hardware modules, Red Alert `apply_edit_patch()`, and hidden Easter eggs) — powered by **OpenUI Gateway (`google/gemini-4-neon-free`)** or zero-key offline mock SSE.
- **Drop-In Backend Interop & CI-Verified Packaging:** Exports a JSON Schema 2020-12 `openui-spec.json` verified against `@openuidev/lang-core`, ships a self-contained copy-one-folder `addons/openui/` verified by `./tests/test_clean_install.sh` (0 cold-import errors), and runs automated GitHub Actions CI on every push.

---

## Installation (Copy One Folder)

1. Copy `addons/openui/` into your Godot 4 project at `res://addons/openui/`.
2. Enable **OpenUI** in **Project → Project Settings → Plugins**.
3. Drop an **`OpenUIView`** node (and optionally an **`OpenUISSEClient`** node) into any scene.

> Verified on Godot 4.7.2 (`Pure GDScript`, zero external addons or native binaries).

---

## Quickstart

### 1. Stream OpenUI Lang Chunks Incrementally

`OpenUIView.append_chunk()` buffers deltas and flushes at most once per frame in `_process()`, then `finish_stream()` finalizes parsing, activates `Query()`/`Mutation()` tools, and emits settled errors (if any).

```gdscript
extends Control

@onready var view: OpenUIView = $OpenUIView

func _ready() -> void:
	# Load the 88-component native Godot standard library
	var lib := OpenUIStandardLibrary.create()
	view.set_library(lib)
	view.theme_mode = "dark" # Switch between "dark" and "light" live in place
	# Optional: view.pending_placeholder = "shimmer"  # GPU shimmer skeletons while streaming
	# Optional: view.custom_theme = load("res://addons/openui/theme/openui_dark.tres")

	view.stream_finished.connect(func(result: OpenUITypes.ParseResult) -> void:
		print("Rendered root=%s, errors=%d" % [
			result.root.type_name if result != null and result.root != null else "none",
			view.get_errors().size(),
		])
	)

	# Stream chunks as they arrive from an LLM (or call view.set_source(code, false) for one-shot)
	view.append_chunk('root = Stack([hdr, kpis], "column", "m")\n')
	view.append_chunk('hdr = CardHeader("Live Telemetry", "Streamed into Godot 4")\n')
	view.append_chunk('kpis = Stack([Metric("Players", "12,480", "+14%", "up"), Metric("Frame", "0.8ms", "-12%", "up")], "row", "m")\n')
	view.finish_stream()
```

> In headless scripts without a frame loop, call `view.flush_now()` after `append_chunk()` to flush immediately.

### 2. Handle Host Actions (`action_triggered`)

Built-in `@Set(...)`, `@Reset(...)`, and `@Run(...)` steps execute automatically inside `OpenUIActionRunner`. Host-facing actions (`@ToAssistant`, `@OpenUrl`, and your registered custom `@actions`) emit `OpenUIView.action_triggered(event: Dictionary)`.

```gdscript
view.action_triggered.connect(func(event: Dictionary) -> void:
	var action_type := str(event.get("type", ""))
	var params: Dictionary = event.get("params", {})
	var form_state: Dictionary = event.get("formState", {})
	var form_name: Variant = event.get("formName", null) # String or null

	match action_type:
		"continue_conversation":
			var message := str(event.get("humanFriendlyMessage", ""))
			send_followup_to_backend(message, form_state, form_name, params.get("context", null))
		"open_url":
			# OpenUIActionRunner enforces an http:// & https:// scheme allowlist before emitting
			OS.shell_open(str(params.get("url", "")))
		_:
			# Security: explicitly allowlist custom event types before dispatching
			if action_type in ["save_preset", "select_region"]:
				handle_custom_action(action_type, params, form_state)
)
```

> **Security:** Treat `action_triggered` events as untrusted LLM output. Always allowlist the specific custom event `type`s your host supports and validate `params` before performing side effects or mutating host state.

### 3. Register Host Tools (`Query` & `Mutation`)

Register synchronous or `await`-able GDScript Callables for `Query("tool_name", args, defaults, refreshInterval?)` and `Mutation("tool_name", args)`. `OpenUIQueryManager` handles caching, `wait_for` query chaining, stale-while-revalidate on `$var` changes, polling (clamped to `1..2147483`s, paused when hidden), and halting `Action([...])` plans if a mutation fails.

```gdscript
var tickets: Array = [
	{ "id": "T-101", "title": "Shader cache warm-up", "status": "open" },
	{ "id": "T-102", "title": "Export Linux arm64", "status": "done" },
]

view.register_tool("list_tickets", func(args: Dictionary) -> Variant:
	var status := str(args.get("status", "all"))
	if status == "all":
		return { "rows": tickets.duplicate(true) }
	return { "rows": tickets.filter(func(t: Dictionary) -> bool: return t["status"] == status) }
)

view.register_tool("create_ticket", func(args: Dictionary) -> Variant:
	var title := str(args.get("title", "")).strip_edges()
	if title.is_empty():
		return OpenUIQueryManager.make_tool_error("Ticket title is required")
	var row := { "id": "T-%d" % (101 + tickets.size()), "title": title, "status": "open" }
	tickets.append(row)
	return row
)
```

For dynamic tool routing (e.g. forwarding to an MCP server), use `view.set_tool_provider(func(tool_name: String, args: Dictionary) -> Variant: ...)`.

### 4. Apply Incremental Edit Patches (`apply_edit_patch`)

When an LLM replies with a partial OpenUI Lang edit patch (replacing or deleting individual statements), `apply_edit_patch()` merges statements via `OpenUIMerge.merge_statements()`, preserves reactive `$state` and query caches, and updates only changed Controls in place:

```gdscript
# Updates `kpis` and `note` without remounting untouched forms, inputs, or scroll views
view.apply_edit_patch("""
kpis = Stack([Metric("MRR", "$312K", "+22%", "up")], "row", "m")
note = Callout("info", "Forecast Updated", "Applied incremental patch in place.")
""")
```

You can also stream edit deltas incrementally with `view.begin_edit()` / `view.push_edit_chunk(delta)` / `view.commit_edit()` (or `view.cancel_edit()`), and persist/restore full OpenUI message envelopes (`]]>openui:content` / `]]>openui:context` / `]]>openui:end` including form state and `$vars`) via `view.export_message(true)` and `view.restore_message(raw_message)`.

### 5. Connect `OpenUISSEClient` (Gateway, OpenAI, Nebius, Ollama, Custom Server, or Offline Mock)

`OpenUISSEClient` is a non-blocking, pure-GDScript `HTTPClient` SSE transport with TLS support, UTF-8 multi-byte chunk-boundary safety, optional per-poll delta coalescing (`coalesce_deltas_per_poll`), mid-stream error parsing, and cancellation. Its `"auto"` protocol detects OpenAI Chat Completions / OpenUI Gateway, OpenAI Responses API (`response.output_text.delta`), and simple `{"delta": "..."}` SSE streams automatically — and includes built-in provider presets (`PRESET_OPENUI_GATEWAY`, `PRESET_NEBIUS`, `PRESET_OPENAI`, `PRESET_OLLAMA`) plus `start_chat_completions(...)` for direct zero-backend LLM calls.

```gdscript
@onready var sse: OpenUISSEClient = $OpenUISSEClient
@onready var view: OpenUIView = $OpenUIView

func _ready() -> void:
	view.set_library(OpenUIStandardLibrary.create())

	sse.chunk_received.connect(func(delta: String) -> void:
		view.append_chunk(delta)
	)
	sse.stream_completed.connect(func(_full_text: String) -> void:
		view.finish_stream()
	)
	sse.stream_error.connect(func(code: String, message: String, _err_type: String) -> void:
		view.finish_stream()
		push_warning("SSE error (%s): %s" % [code, message])
	)

func ask_backend(prompt_text: String) -> void:
	view.reset()
	# Talks to examples/server (OpenUI Gateway, OpenAI-compatible provider, or server mock SSE)
	sse.start_post(
		"http://127.0.0.1:8787/api/chat",
		{ "messages": [{ "role": "user", "content": prompt_text }], "mode": "auto" },
		{},
		"auto"
	)

func run_offline_demo(openui_code: String) -> void:
	view.reset()
	# Zero-network simulated streaming for offline demos & QA
	sse.start_mock_stream(openui_code, 18, 0.025)
```

### 6. Pure-GDScript System Prompts & `openui-spec.json` Export

Generate byte-for-byte `@openuidev/lang-core`-identical system prompts **directly inside Godot (no Node.js required)**, or export `openui-spec.json` for a server backend:

- **Pure GDScript (`OpenUIPrompt`):**
  ```gdscript
  var lib := OpenUIStandardLibrary.create()
  var system_prompt := OpenUIPrompt.generate(lib, {
  	"bindings": true,
  	"builtinFunctions": true,
  	"editMode": true,
  })
  # Or OpenUI Gateway cloud config payload (]]>openui:config):
  var cloud_prompt := OpenUIPrompt.generate_cloud_config(lib)
  ```
- **Godot Editor Live Preview Dock:** Enable the **OpenUI** plugin to unlock the **OpenUI Preview** bottom dock — edit OpenUI Lang live with syntax highlighting, switch presets, replay chunk-by-chunk streams with shimmer skeletons, apply sample edit patches, toggle Dark/Light themes, and inspect Diagnostics + `$state JSON`.
- **Godot Editor Spec Export:** Click **Project → Tools → Export OpenUI Library Spec...** (`res://openui-spec.json`).
- **Headless CLI:**
  ```bash
  godot --headless --path . --script res://tests/export_spec.gd -- examples/server/openui-spec.json
  ```
- **GDScript:**
  ```gdscript
  var spec_json: String = library.to_spec_json() # Preserves exact positional argument order
  ```
- **Node / Bun Backend (`@openuidev/lang-core`):**
  ```js
  import fs from "node:fs";
  import { generateSystemPrompt } from "@openuidev/lang-core";

  const library = JSON.parse(fs.readFileSync("./openui-spec.json", "utf8"));

  // Local OpenAI-compatible provider:
  const prompt = generateSystemPrompt({ library, promptOptions: { bindings: true, builtinFunctions: true, editMode: true } });

  // Or OpenUI Gateway with mid-stream schema validation & Autofix:
  const gatewayPrompt = generateSystemPrompt({ cloud: true, library });
  ```

### 7. Register a Custom Godot `.tscn` Scene

Expose any designer-built `.tscn` scene (`Control` / `PanelContainer`) with `library.register_scene(...)`:

```gdscript
const WEATHER_CARD := preload("res://examples/chat_demo/custom_weather_card.tscn")

var lib := OpenUIStandardLibrary.create().extend({})
lib.register_scene("WeatherCard", WEATHER_CARD, {
	"description": "Custom weather card with metrics and a refresh action.",
	"props": {
		"city": OpenUILibrary.prop_string(),
		"temperature": OpenUILibrary.prop_union([OpenUILibrary.prop_string(), OpenUILibrary.prop_number()]),
		"condition": OpenUILibrary.prop_string({ "optional": true }),
		"humidity": OpenUILibrary.prop_string({ "optional": true }),
		"wind": OpenUILibrary.prop_string({ "optional": true }),
		"uv": OpenUILibrary.prop_string({ "optional": true }),
		"feelsLike": OpenUILibrary.prop_string({ "optional": true }),
		"on_refresh": OpenUILibrary.prop_action({ "optional": true }),
	},
})
view.set_library(lib)
```

See **[docs/CUSTOM_COMPONENTS.md](docs/CUSTOM_COMPONENTS.md)** for the complete guide covering `apply_openui_props`, `ctx.resolve_state_field`, `ctx.trigger_action`, child slots, custom `@functions`, custom `@actions`, and re-exporting `openui-spec.json`.

---

## Running the Playable Demo Game & Showcase Apps

### Mode A: Zero-Setup Instant Play (`ORBITAL // ZERO`)

1. Open this repository (`project.godot`) in **Godot 4**.
2. Press **F5** (Play Project) — or launch from CLI:
   ```bash
   godot --path . --windowed --resolution 1280x800
   ```

This boots directly into **[`examples/orbital_game/orbital_game.tscn`](examples/orbital_game/orbital_game.tscn)** (`ORBITAL // ZERO`):
- **Live 2D Space Viewport:** Click drifting asteroids to mine ore, watch thrusters/warp streaks respond to the OpenUI `Slider`, toggle shields/auto-laser/cloak/disco via `SwitchGroup`, and launch custom-painted mining drones from the validated `Form`.
- **Hidden Easter Eggs (`0/4`):** Pet **Astro-Neko** the floating space cat, flip **Disco** mode, enter the **Konami Code** (`↑↑↓↓←→←→BA`) or type `42` for the **Golden Hull**, and type `burn the chat` (or click the 🔥 icon) to incinerate a chat bubble in space!
- **Full Component Hub:** Click **Hub** in the top bar at any time to switch to [`examples/chat_demo/chat_demo.tscn`](examples/chat_demo/chat_demo.tscn) for the 5-scenario business analytics/tools showcase + Live Inspector.

### Mode B: Live LLM Streaming via OpenUI Gateway (`google/gemini-4-neon-free`)

Start the lightweight Node.js/Bun SSE server in `examples/server/`:

```bash
cd examples/server
npm install
cp .env.example .env
npm start
```

The server listens on `http://127.0.0.1:8787` and exposes `GET /health`, `GET /api/prompt`, and `POST /api/chat`. When running, `ORBITAL // ZERO` auto-detects the server and routes prompts in the **Ask AURA** bar straight to **OpenUI Gateway (`google/gemini-4-neon-free`)**.

Configure **either** provider in `examples/server/.env` (or leave both blank to stream real HTTP Mock SSE from the server):

1. **OpenUI Gateway (Recommended — free `google/gemini-4-neon-free` model + optional mid-stream Autofix):**
   Generate an API key with the OpenUI CLI:
   ```bash
   npx @openuidev/cli@latest generate-api-key --file examples/server/.env
   ```
   Then set in `examples/server/.env`:
   ```dotenv
   THESYS_API_KEY=<your-thesys-api-key>
   OPENUI_MODEL=google/gemini-4-neon-free
   # Optional: enable Gateway mid-stream schema repair
   # OPENUI_GATEWAY_AUTOFIX=1
   ```
2. **Direct OpenAI-Compatible Provider (OpenAI, Nebius Token Factory, Together, etc.):**
   ```dotenv
   OPENAI_API_KEY=<your-provider-api-key>
   OPENAI_BASE_URL=https://api.openai.com/v1
   OPENAI_MODEL=gpt-4o-mini
   ```

> **Security:** Keep `THESYS_API_KEY` and `OPENAI_API_KEY` strictly on your server in `.env` (gitignored). Never embed API keys in GDScript or exported Godot builds.

---

## Built-in Standard Component Library (88 Components)

`OpenUIStandardLibrary.create()` registers **88 native Godot 4 components** (65 primary controls + 23 structured sub-components) across **7 prompt groups**, with `root = "Stack"`, achieving full parity across `@openuidev/react-ui`'s `openuiLibrary` and `openuiChatLibrary` (plus `Badge` and `Metric`):

| Group | Count | Primary Components | Structured Sub-Components |
| --- | :---: | --- | --- |
| **Layout** | 13 | `Stack`, `Card`, `Tabs`, `Accordion`, `Steps`, `Modal`, `Separator`, `Carousel`, `SectionBlock` | `TabItem`, `AccordionItem`, `StepsItem`, `SectionItem` |
| **Content & Media** | 15 | `CardHeader`, `InlineHeader`, `TextContent`, `MarkDownRenderer`, `Callout`, `TextCallout`, `CodeBlock`, `Tag`, `Badge`, `TagBlock`, `Metric`, `Image`, `ImageBlock`, `ImageGallery`, `Icon` | — |
| **Buttons & Actions** | 3 | `Button`, `Buttons`, `IconButton` | — |
| **Forms & Inputs** | 21 | `Form`, `FormControl`, `Label`, `Input`, `TextArea`, `Select`, `Slider`, `CheckBoxGroup`, `RadioGroup`, `SwitchGroup`, `Chips`, `DatePicker` *(clickable calendar popup)*, `FollowUpBlock`, `OptionCards` | `SelectItem`, `CheckBoxItem`, `RadioItem`, `SwitchItem`, `ChipItem`, `FollowUpItem`, `OptionCard` |
| **Data & Tables** | 6 | `Table`, `EditableTable`, `EntityList`, `ListBlock` | `Col`, `ListItem` |
| **Charts** *(native `_draw()`)* | 13 | `BarChart`, `HorizontalBarChart`, `LineChart`, `AreaChart`, `PieChart`, `ScatterChart`, `RadarChart`, `RadialChart`, `SingleStackedBarChart` | `Series`, `Slice`, `ScatterSeries`, `Point` |
| **Structured Cards** | 17 | `SnippetCardBlock`, `OverviewCardBlock`, `ContextCardBlock`, `CompositeCardBlock`, `VisualCardBlock`, `Text`, `BoldText`, `IconText`, `ImageText`, `ImageTextLarge`, `MetricIndicatorInline`, `MetricIndicatorWithStrikethrough` | `SnippetCardItem`, `OverviewCardItem`, `ContextCardItem`, `CompositeCardItem`, `VisualCardItem` |

### Language & Runtime Built-ins Included

- **14 Built-in `@` Functions:** `@Count`, `@First`, `@Last`, `@Sum`, `@Avg`, `@Min`, `@Max`, `@Sort`, `@Filter`, `@Round`, `@Abs`, `@Floor`, `@Ceil`, `@Each`
- **5 Built-in `@` Actions + Sequencing:** `@ToAssistant`, `@OpenUrl` (with strict `http://`/`https://` allowlist), `@Set`, `@Reset`, `@Run`, `Action([...])`
- **Data & Reactivity:** `$state` two-way reactive bindings, `Query(tool, args, defaults, refreshInterval?)`, `Mutation(tool, args)`, `OpenUIValidationRules` (`required`, `email`, `url`, `numeric`, `min`, `max`, `minLength`, `maxLength`, `pattern`)
- **Untrusted-LLM Safety Budgets:** Max nesting depth `128`, eval steps `1,000,000`, string length `4 MiB`, message size `1 MiB`, rendered nodes `10,000`, prop walk steps `200,000`, polling queries `20` (clamped `1..2147483`s)

---

## Streaming Performance Benchmark

Reproduce the headless streaming benchmark locally (6,830-byte / 81-line dashboard rendering **332 live Godot Controls** across **296 streaming deltas** of max 38 chars, 1 warmup + 7 measured runs in Direct per-delta and real localhost HTTP SSE 8-delta burst modes):

```bash
godot --headless --path . --script res://tests/bench_stream.gd
```

Measured on Apple Silicon ARM64 (Godot `4.7.2-stable`, headless, 0 parse/runtime/SSE errors):

| Metric | p50 (ms) | p95 (ms) | Mean (ms) |
| --- | :---: | :---: | :---: |
| Direct time to first `Control` | **0.281** | 0.334 | 0.287 |
| Direct push + evaluate + reconcile / delta | **0.835** | 2.197 | 1.006 |
| Direct full stream wall time (all 296 deltas) | **295.8** | 402.2 | 313.1 |
| Direct `finish_stream()` settle pass | **14.90** | 17.79 | 15.28 |
| Real localhost HTTP SSE time to first `Control` | **1.676** | 2.718 | 1.796 |
| SSE ingest + reconcile / burst (8 coalesced deltas) | **1.932** | 6.200 | 2.645 |
| SSE amortized latency / delta within burst | **0.241** | 0.775 | 0.331 |

---

## Running the Conformance & Verification Suite

Run the entire 9-step verification suite in one command:

```bash
./tests/run_all.sh
```

Verify true copy-one-folder installability in an isolated `/tmp` Godot project containing **only** `addons/openui/`:

```bash
./tests/test_clean_install.sh
```

### Individual Verification Commands

| Suite | Command | Verified Result |
| --- | --- | --- |
| Project Import | `godot --headless --path . --import --quit` | Clean import (0 errors) |
| OpenUI 1.0 Conformance (L1 + L2 + Validation) | `godot --headless --path . --script res://tests/run_conformance.gd` | **59/59** L1 · **12/12** L2 · **19/19** Validation |
| Streaming Fuzz, Protocol & Adversarial | `godot --headless --path . --script res://tests/run_streaming_fuzz.gd` | **7,281/7,281** assertions (231 stream runs + 35-level DAG + ReDoS) |
| Runtime Reconciler, Queries, Forms & Security | `godot --headless --path . --script res://tests/run_runtime_tests.gd` | **17/17** passed |
| SSE Client, Theme Tokens & Native Charts | `godot --headless --path . --script res://tests/run_sse_integration.gd` | **61/61** passed |
| Pure-GDScript Prompt, Cloud Config & SSE Presets | `godot --headless --path . --script res://tests/run_prompt_tests.gd` | **36/36** passed (byte-for-byte `@openuidev/lang-core` parity) |
| 88 Controls, Extra Charts, Calendar, Shimmer & Editor Dock | `godot --headless --path . --script res://tests/run_extra_widgets.gd` | **7/7** suites passed (all 88 controls dark + light) |
| Spec Export (`openui-spec.json`) | `godot --headless --path . --script res://tests/export_spec.gd` | **88** components, **89** `$defs`, **7** groups |
| `@openuidev/lang-core` Prompt & Parser Parity | `node tests/verify_prompt_parity.mjs examples/server/openui-spec.json` | **12/12** passed (local + Gateway `cloud: true`) |
| Headless Streaming Latency Benchmark | `godot --headless --path . --script res://tests/bench_stream.gd` | **332** Controls · **0.835 ms** p50 direct · **0.241 ms** p50 SSE/delta |
| Clean Copy-One-Folder Install | `./tests/test_clean_install.sh` | **25/25** smoke checks passed (0 cold-import errors) |
| Game & Demo Visual Verification | `godot --headless --path . --script res://tests/capture_game_screenshots.gd` | **7/7** game consoles · **0** errors |

---

## Architecture & Documentation

- **[docs/ARCHITECTURE_CONTRACT.md](docs/ARCHITECTURE_CONTRACT.md)** — Strictly acyclic module DAG (`lang/` → `theme/` → `runtime/` → `components/`), class catalog, and `OpenUIRenderContext` protocol.
- **[docs/CUSTOM_COMPONENTS.md](docs/CUSTOM_COMPONENTS.md)** — Step-by-step guide to building custom `.tscn` scenes, reactive controls, `@functions`, `@actions`, and re-exporting `openui-spec.json`.
- **[examples/server/README.md](examples/server/README.md)** — SSE backend modes, endpoints, and OpenUI Gateway Autofix configuration.

---

## License

MIT License — see [LICENSE](LICENSE). Upstream conformance tests target **OpenUI Lang 1.0** fixtures in `tests/fixtures/1.0/` (upstream `spec/fixtures/1.0/`, with `spec/language.md` v1.1 grammar/semantics), MIT-licensed © Thesys Inc.
