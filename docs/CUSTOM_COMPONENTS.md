# Custom Components, Functions, and Actions in `openui-godot`

`openui-godot` lets you expose any Godot 4 `Control` or `.tscn` scene to an LLM as a first-class OpenUI Lang component. Because the reconciler updates mounted nodes **in place**, your custom scenes can contain shaders, tweens, `SubViewport`s, audio, or artist-built layouts without losing state while an LLM streams chunks.

> For a complete working example already wired into the repo, inspect [custom_weather_card.tscn](../examples/chat_demo/custom_weather_card.tscn) and [custom_weather_card.gd](../examples/chat_demo/custom_weather_card.gd).

---

## 1. How In-Place Reconciliation Works

`OpenUINodeTree` tracks every rendered element by its positional identity `(slot_key, index_path, type_name)`:

1. The first time an element mounts, `OpenUINodeTree` instantiates your `PackedScene` (via `register_scene`) or calls your factory `Callable` (via `define_component`) **once**.
2. On every subsequent streaming chunk, `$state` change, `Query` response, `apply_edit_patch()`, or `theme_mode` switch, the reconciler reuses that exact `Control` instance and calls:

```gdscript
func apply_openui_props(props: Dictionary, ctx: Variant) -> void
```

3. Your method patches properties **in place** — never destroy and recreate child controls on every call, and never reassign editable `LineEdit.text` if the text has not changed (so keyboard focus, caret position, and selection survive live streaming).

---

## 2. Step 1 — Create a Custom Godot 4 Scene

Create a scene whose root inherits `Control` (for example, `PanelContainer`), give key child nodes **Scene Unique Names** (`%CityLabel`, `%TempLabel`, `%RefreshButton`, etc.), and attach a script implementing `apply_openui_props(props: Dictionary, ctx: Variant)`.

### Example A: Display + Action Scene (`res://ui/weather_card.tscn` + `weather_card.gd`)

```gdscript
extends PanelContainer

var _ctx: Variant = null
var _on_refresh: Variant = null
var _connected: bool = false

func _ready() -> void:
	set_meta("openui_flex_grow", true) # Optional: expand evenly inside row Stacks
	_ensure_signals()

func _ensure_signals() -> void:
	if _connected:
		return
	var btn := get_node_or_null("%RefreshButton") as Button
	if btn != null:
		_connected = true
		btn.pressed.connect(_on_refresh_pressed)

func apply_openui_props(props: Dictionary, ctx: Variant) -> void:
	_ensure_signals()
	_ctx = ctx
	_on_refresh = props.get("on_refresh", null)

	var theme_tokens: OpenUITheme = ctx.theme_tokens if ctx != null and ctx.theme_tokens != null else OpenUITheme.dark()
	var is_streaming: bool = bool(ctx.is_streaming) if ctx != null else false

	# Theme-aware card surface (updates seamlessly when view.theme_mode switches dark <-> light)
	add_theme_stylebox_override("panel", theme_tokens.make_panel("card", OpenUITheme.RADIUS_XL, 1))

	var city := OpenUICoercion.to_js_string_or_empty(props.get("city", ""))
	var temp := OpenUICoercion.to_js_string_or_empty(props.get("temperature", "--"))
	var condition := OpenUICoercion.to_js_string_or_empty(props.get("condition", ""))

	var city_lbl := get_node_or_null("%CityLabel") as Label
	if city_lbl != null:
		city_lbl.text = city
		city_lbl.add_theme_color_override("font_color", theme_tokens.text_primary())

	var temp_lbl := get_node_or_null("%TempLabel") as Label
	if temp_lbl != null:
		temp_lbl.text = temp
		temp_lbl.add_theme_color_override("font_color", theme_tokens.text_primary())

	var cond_lbl := get_node_or_null("%ConditionLabel") as Label
	if cond_lbl != null:
		cond_lbl.text = condition
		cond_lbl.add_theme_color_override("font_color", theme_tokens.text_secondary())

	var btn := get_node_or_null("%RefreshButton") as Button
	if btn != null:
		btn.disabled = is_streaming

func _on_refresh_pressed() -> void:
	if _ctx == null or bool(_ctx.is_streaming):
		return
	# Executes @Run(query), @Set(...), @ToAssistant(...), @OpenUrl(...), or custom @actions
	_ctx.trigger_action("Refresh Weather", _on_refresh, false)
```

### Example B: Reactive Two-Way `$binding` Control (`resolve_state_field`)

If your custom component edits a value (a star rating, color swatch, inventory slot, or custom text input), mark its prop with `OpenUILibrary.prop_reactive(...)` and use `ctx.resolve_state_field(...)`.

`ctx.resolve_state_field(field_name, prop_value, component_type, default_value)` handles **both** two-way `$var` bindings (`OpenUITypes.ReactiveAssign`) and unbound `Form`/page-level field state automatically, returning:

```gdscript
{
	"value": Variant,       # Current resolved value
	"raw_value": Variant,   # Raw stored value before default fallback
	"is_bound": bool,       # True when bound to a $variable
	"set_value": Callable,  # Call set_value.call(new_val) on user edit
	"clear": Callable,      # Resets to default_value
}
```

```gdscript
class_name RatingPickerComponent
extends HBoxContainer

var _syncing: bool = false
var _rating: int = 0
var _max_stars: int = 5
var _field_name: String = ""
var _set_value: Callable = Callable()
var _on_change: Variant = null
var _ctx: Variant = null
var _buttons: Array[Button] = []

func _ensure_buttons(count: int) -> void:
	while _buttons.size() < count:
		var idx := _buttons.size() + 1
		var b := Button.new()
		b.pressed.connect(func() -> void: _select_rating(idx))
		add_child(b)
		_buttons.append(b)
	for i in range(_buttons.size()):
		_buttons[i].visible = i < count

func apply_openui_props(props: Dictionary, ctx: Variant) -> void:
	_syncing = true
	_ctx = ctx
	_field_name = OpenUICoercion.to_js_string_or_empty(props.get("name", "rating"))
	_max_stars = clampi(int(OpenUICoercion.to_number(props.get("max", 5))), 1, 10)
	_on_change = props.get("action", null)
	_ensure_buttons(_max_stars)

	var field: Dictionary = ctx.resolve_state_field(
		_field_name,
		props.get("value", null),
		"rating_picker",
		0
	)
	_set_value = field.get("set_value", Callable())
	_rating = int(OpenUICoercion.to_number(field.get("value", 0)))

	var theme_tokens: OpenUITheme = ctx.theme_tokens if ctx.theme_tokens != null else OpenUITheme.dark()
	var streaming: bool = bool(ctx.is_streaming)
	for i in range(_max_stars):
		var b := _buttons[i]
		b.text = "★" if (i + 1) <= _rating else "☆"
		b.disabled = streaming
		b.add_theme_color_override(
			"font_color",
			theme_tokens.semantic_text("warning") if (i + 1) <= _rating else theme_tokens.text_tertiary()
		)

	# Optional: participate in parent Form validation if `rules` prop is supplied
	var rules := OpenUIValidationRules.parse_structured_rules(props.get("rules", null))
	if not _field_name.is_empty() and not rules.is_empty():
		ctx.register_form_field(_field_name, rules, func() -> Variant: return _rating)

	_syncing = false

func _select_rating(stars: int) -> void:
	if _syncing or _ctx == null or bool(_ctx.is_streaming):
		return
	_rating = stars
	if _set_value.is_valid():
		_set_value.call(stars)
	if not _field_name.is_empty():
		_ctx.clear_field_error(_field_name)
	if _on_change != null:
		_ctx.trigger_action("Rated %d/%d" % [stars, _max_stars], _on_change, false, { "rating": stars })
```

### Example C: Custom Container Rendering Child OpenUI Elements

If your custom scene has child slots (like a custom split pane or hero banner with nested OpenUI children), delegate child reconciliation to `ctx.sync_children(...)` or `ctx.render_slot(...)`:

```gdscript
func apply_openui_props(props: Dictionary, ctx: Variant) -> void:
	var header_slot := get_node("%HeaderSlot")
	var body_slot := get_node("%BodySlot")

	# Single-element slot (clears slot cleanly if null)
	ctx.render_slot(header_slot, "header", props.get("header", null))

	# Multi-element array slot (flattens @Each arrays & reuses Controls in place)
	var children: Array = props.get("children", []) if props.get("children") is Array else []
	ctx.sync_children(body_slot, "children", children)
```

### Complete `OpenUIRenderContext` Reference

Every `apply_openui_props(props, ctx)` receives an `OpenUIRenderContext` with:

| Member | Description |
| --- | --- |
| `ctx.theme_tokens: OpenUITheme` | Active dark/light theme tokens and `StyleBox` builders (`make_panel`, `make_button`, `make_input`, `make_tag`, `make_callout`, `text_primary()`, `semantic_bg()`, etc.). |
| `ctx.is_streaming: bool` | `true` while chunks are arriving; disable destructive/submit actions until settled. |
| `ctx.form_name: String` / `ctx.form_scope` | Nearest enclosing `Form`'s name and persistent `OpenUIFormScope`. |
| `ctx.statement_id: String` / `ctx.component_id: String` | Statement identifier (e.g. `"hero"`) and stable component id. |
| `ctx.sync_children(container, slot_key, elements, form_scope?, form_name?)` | Reconciles an `Array` of `ElementNode`s (including nested `@Each` arrays and scalars) in exact order inside `container`. |
| `ctx.render_slot(container, slot_key, element, form_scope?, form_name?)` | Reconciles a single optional `ElementNode` inside `container`. |
| `ctx.resolve_state_field(field_name, prop_value, component_type?, default_value?)` | Unified two-way `$binding` + form/page state accessor (`{ value, raw_value, is_bound, set_value, clear }`). |
| `ctx.register_form_field(name, rules, value_getter)` / `unregister_form_field(name)` | Enrolls a custom input in its parent `Form`'s validation lifecycle. |
| `ctx.validate_field(name)` / `clear_field_error(name)` / `get_field_error(name)` | Validates, clears, or queries the current validation message for a field. |
| `ctx.trigger_action(label, action_plan?, validates_form?, item_context?)` | Runs an `ActionPlan` (`@Set`, `@Reset`, `@Run`, `@OpenUrl`, `@ToAssistant`, custom `@actions`) through `OpenUIActionRunner`. |
| `ctx.action_requires_form_validation(action_plan)` | Returns `true` when an action plan submits (`@ToAssistant`, custom action, or `@Run(mutation)`). |
| `ctx.is_query_loading()` | Returns `true` if any `Query(...)` in the session is currently in flight. |
| `ctx.report_render_error(message)` | Surfaces a runtime `render-error` through `OpenUIView.errors_changed` once streaming finishes. |

---

## 3. Step 2 — Register Your Component with `OpenUILibrary`

Start from `OpenUIStandardLibrary.create()`, optionally clone it with `.extend({})` so you never mutate a shared base instance, and register your scene or factory:

```gdscript
const WEATHER_CARD_SCENE := preload("res://ui/weather_card.tscn")

static func create_app_library() -> OpenUILibrary:
	var lib := OpenUIStandardLibrary.create().extend({})

	# Option A: Register a .tscn PackedScene
	lib.register_scene("WeatherCard", WEATHER_CARD_SCENE, {
		"description": "Rich weather card with condition badge, metrics, and refresh action.",
		"props": {
			"city": OpenUILibrary.prop_string(),
			"temperature": OpenUILibrary.prop_union([
				OpenUILibrary.prop_string(),
				OpenUILibrary.prop_number(),
			]),
			"condition": OpenUILibrary.prop_string({ "optional": true }),
			"humidity": OpenUILibrary.prop_string({ "optional": true }),
			"wind": OpenUILibrary.prop_string({ "optional": true }),
			"uv": OpenUILibrary.prop_string({ "optional": true }),
			"feelsLike": OpenUILibrary.prop_string({ "optional": true }),
			"on_refresh": OpenUILibrary.prop_action({ "optional": true }),
		},
	})

	# Option B: Register a pure-GDScript factory Callable
	lib.define_component("RatingPicker", {
		"description": "Interactive star rating picker bound to a reactive $number.",
		"props": {
			"name": OpenUILibrary.prop_string(),
			"value": OpenUILibrary.prop_reactive(OpenUILibrary.prop_number(), { "optional": true }),
			"max": OpenUILibrary.prop_integer({ "optional": true, "default": 5 }),
			"action": OpenUILibrary.prop_action({ "optional": true }),
		},
		"factory": func() -> Control: return RatingPickerComponent.new(),
	})

	# Document the custom components in a dedicated LLM prompt group
	lib.add_group("App Custom Widgets", ["WeatherCard", "RatingPicker"], [
		'- Use WeatherCard(city, temp, condition?, humidity?, wind?, uv?, feelsLike?, on_refresh?) for weather queries.',
		'- Bind RatingPicker("score", $rating, 5) to a reactive $number variable.',
	])

	return lib
```

Attach the library to your `OpenUIView`:

```gdscript
var lib := create_app_library()
openui_view.set_library(lib)
```

> **Important — Positional Argument Order:** In OpenUI Lang, arguments are strictly positional (`WeatherCard("Tokyo", 22, "Clear")`). The insertion order of keys in `"props"` defines the exact positional order in both the GDScript parser and the exported `openui-spec.json`.

### Fluent Prop Schema Builders (`OpenUILibrary.prop_*`)

Every builder accepts an optional `opts: Dictionary` supporting `{ "optional": true, "default": ..., "description": "..." }`:

| Builder | OpenUI Lang Type / Signature |
| --- | --- |
| `prop_string(opts?)` | `string` |
| `prop_number(opts?)` | `number` |
| `prop_integer(opts?)` | `number` (JSON Schema `"integer"`) |
| `prop_boolean(opts?)` | `boolean` |
| `prop_enum(values, opts?)` | `"a" \| "b"` (or numeric/boolean enum) |
| `prop_array(items_schema?, opts?)` | `T[]` |
| `prop_object(properties?, required_keys?, opts?)` | `{ key: T, ... }` |
| `prop_any(opts?)` | `any` |
| `prop_component(component_name, opts?)` | `$ref` to another registered component |
| `prop_union(options, opts?)` | `A \| B` (`anyOf`) |
| `prop_children(allowed_components?, opts?)` | Array of child components (`[]` allows all registered components) |
| `prop_action(opts?)` | `ActionExpression` (`@ToAssistant`, `@OpenUrl`, `@Set`, `@Reset`, `@Run`, `Action([...])`, or custom `@actions`) |
| `prop_action_union(action_names, opts?)` | Restricted union like `@CopyToClipboard \| @OpenUrl` |
| `prop_reactive(inner_schema, opts?)` | `$binding<T>` — enables two-way `$var` binding (`ReactiveAssign`) |

---

## 4. Step 3 — Register Custom `@functions`, `@actions`, and Host Tools

### Custom `@functions`

Custom functions run synchronously inside OpenUI Lang expressions (e.g. `TextContent(@FormatGold(player.coins))`). Your `fn` `Callable` receives a `Dictionary` keyed by the parameter names declared in `"params"`:

```gdscript
lib.define_function("FormatGold", {
	"description": "Formats an integer gold amount with thousands separators.",
	"params": {
		"amount": OpenUILibrary.prop_number(),
	},
	"returns": OpenUILibrary.prop_string(),
	"fn": func(args: Dictionary) -> Variant:
		var amt := int(OpenUICoercion.to_number(args.get("amount", 0)))
		return "%d gp" % amt,
})
```

### Custom `@actions`

Custom actions let the LLM emit domain-specific host triggers such as `@EquipItem("flame_sword")` inside `Button(..., @EquipItem("flame_sword"))` or `Action([@Set($equipped, "flame_sword"), @EquipItem("flame_sword")])`:

```gdscript
lib.define_action("EquipItem", {
	"description": "Equips an item in the player's active inventory slot.",
	"params": {
		"itemId": OpenUILibrary.prop_string(),
	},
})
```

Handle the custom action in your Godot host script via `OpenUIView.action_triggered`:

```gdscript
openui_view.action_triggered.connect(func(event: Dictionary) -> void:
	match str(event.get("type", "")):
		"EquipItem":
			var item_id := str((event.get("params", {}) as Dictionary).get("itemId", ""))
			Inventory.equip(item_id)
		"open_url":
			OS.shell_open(str((event.get("params", {}) as Dictionary).get("url", "")))
		"continue_conversation":
			send_followup_to_llm(str(event.get("humanFriendlyMessage", "")), event.get("formState", {}))
)
```

> **Security Note:** Plain dictionaries returned by tools or JSON data can **never** spoof a registered custom action — `OpenUIActionRunner` only dispatches custom actions constructed from verified AST `@ActionName(...)` calls.

### Declaring Tools for Prompt Generation (`define_tool`)

If your UI uses `Query("get_weather", ...)` or `Mutation("save_loadout", ...)`, declare their schemas on the library so `generateSystemPrompt()` teaches the LLM their names and input shapes, and register the live implementations on `OpenUIView`:

```gdscript
# 1. Schema declaration (exported into openui-spec.json for the LLM prompt)
lib.define_tool("get_weather", {
	"description": "Fetches live weather metrics for a given city.",
	"input_schema": {
		"type": "object",
		"properties": { "city": { "type": "string" } },
		"required": ["city"],
	},
})

# 2. Runtime implementation on OpenUIView (may be sync or async with `await`)
openui_view.register_tool("get_weather", func(args: Dictionary) -> Variant:
	var city := str(args.get("city", "San Francisco"))
	return { "city": city, "temperature": 21, "condition": "Sunny", "humidity": "55%", "wind": "11 km/h", "uv": "6 High" }
)
```

---

## 5. Step 4 — Re-Export `openui-spec.json` for Your Backend

Once you add custom components, `@functions`, `@actions`, or tools to your `OpenUILibrary`, export the updated JSON Schema 2020-12 spec so `@openuidev/lang-core`'s `generateSystemPrompt()` immediately teaches the LLM your new catalog.

### Option 1: Export from GDScript (works with custom extended libraries)

```gdscript
var lib := create_app_library()
var json_text := lib.to_spec_json() + "\n" # Preserves exact positional key order!
var f := FileAccess.open("res://examples/server/openui-spec.json", FileAccess.WRITE)
f.store_string(json_text)
f.close()
```

### Option 2: Export via Godot Editor Menu or Headless CLI

- **Godot Editor:** With the OpenUI plugin enabled, choose **`Project → Tools → Export OpenUI Library Spec...`** (writes `res://openui-spec.json`).
- **Headless CLI:** Run the bundled exporter for the standard library (or copy [tests/export_spec.gd](../tests/export_spec.gd) to point at your app's `create_app_library()`):

```bash
godot --headless --path . --script res://tests/export_spec.gd -- examples/server/openui-spec.json
```

### Option 3: Verify Parity with `@openuidev/lang-core`

Run the parity checker against your exported spec to verify that local `generateSystemPrompt()`, OpenUI Gateway Autofix (`cloud: true`), and `createStreamingParser()` all accept your custom catalog with zero errors:

```bash
node tests/verify_prompt_parity.mjs examples/server/openui-spec.json
```

Your Node/Bun server (`examples/server/server.mjs`) automatically loads `examples/server/openui-spec.json`, so restarting the server (or sending the next `/api/chat` request) immediately enables the LLM to stream your new Godot scenes!
