# OpenUI for Godot 4 (`openui-godot`) — Architecture & Interface Contract

This document is the single source of truth for module boundaries, `class_name`s, data structures, and public APIs across `addons/openui/`.

## Dependency DAG (Strictly Acyclic)
1. `addons/openui/lang/` — Pure GDScript, zero `Control`/UI dependencies.
2. `addons/openui/theme/` — Pure GDScript theme/style tokens, zero `lang/` or `runtime/` dependencies.
3. `addons/openui/runtime/sse_client.gd` — Pure `HTTPClient` SSE transport, zero `lang/` or `components/` dependencies.
4. `addons/openui/components/charts/` — Standalone `_draw()` chart `Control` widgets depending ONLY on `theme/openui_theme.gd`.
5. `addons/openui/runtime/` — Depends on `lang/`, `theme/`.
6. `addons/openui/components/` — Depends on `lang/`, `runtime/`, `theme/`, `components/charts/`.
7. `examples/` & `tests/` — Depend on `addons/openui/`.

## Godot 4.7 GDScript Rules
- Prefix all global classes with `OpenUI` (never collide with Godot built-ins `Node`, `Control`, `Theme`, `Button`, `Text`, `Table`, `Input`, `Parser`, etc.).
- Use untyped `Array` / `Dictionary` for dynamic OpenUI values to avoid typed-array Variant conversion errors.
- Guard all numeric/comparison ops with `typeof(...)` checks; never rely on GDScript `==` for JS loose equality.
- Use `OpenUISentinels.UNDEFINED` and `OpenUISentinels.INVALID` RefCounted sentinels to distinguish absent values vs `null` vs validation drop.
- Use typed `RefCounted` classes (`OpenUITypes.ElementNode`, `OpenUITypes.AstNode`, `OpenUITypes.ActionPlan`, `OpenUITypes.ActionStep`, `OpenUITypes.ReactiveAssign`) so plain `Dictionary` data from JSON/tools can NEVER spoof internal runtime objects.
- Enforce untrusted-LLM budgets: max nesting depth `128`, eval steps `1_000_000`, string length `4_194_304`, message size `1_048_576`, rendered nodes `10_000`, prop walk steps `200_000`, polling queries `20` (clamped `1.0..2147483.0`s).

## Layer 1: `addons/openui/lang/`
- `sentinels.gd` (`class_name OpenUISentinels`):
  - `static func undefined() -> RefCounted`
  - `static func invalid() -> RefCounted`
  - `static func is_undefined(v: Variant) -> bool`
  - `static func is_invalid(v: Variant) -> bool`
- `types.gd` (`class_name OpenUITypes`):
  - Inner classes: `ElementNode`, `ReactiveAssign`, `ActionStep`, `ActionPlan`, `OpenUIError`, `QueryStatementInfo`, `MutationStatementInfo`, `ParseResult`, `RawStatement`, `AstNode`
  - `ElementNode`: `type_name: String`, `props: Dictionary`, `partial: bool`, `statement_id: String`, `component_id: String`, `has_dynamic_props: bool`
  - `ReactiveAssign`: `target: String`, `expr: AstNode`
  - `ActionStep`: `step_type: String` (`"continue_conversation"|"open_url"|"set"|"reset"|"run"|"custom_action"`), `message: String`, `context: Variant`, `has_context: bool`, `url: String`, `target: String`, `value_ast: AstNode`, `targets: Array`, `statement_id: String`, `ref_type: String`, `action_name: String`, `params: Dictionary`
  - `ActionPlan`: `steps: Array` (of `ActionStep`)
  - `OpenUIError`: `source`, `code`, `message`, `statement_id`, `component`, `path`, `tool_name`, `hint`, `severity`; `func to_dict() -> Dictionary`
  - `QueryStatementInfo`: `statement_id`, `tool_ast`, `args_ast`, `defaults_ast`, `refresh_ast`, `deps: Array`, `wait_for: Array`, `has_cycle: bool`
  - `MutationStatementInfo`: `statement_id`, `tool_ast`, `args_ast`
  - `ParseResult`: `root` (`ElementNode` or `null`), `root_expression` (`AstNode` or `null`), `state_declarations: Dictionary`, `queries: Array`, `mutations: Array`, `errors: Array`, `unresolved: Array`, `orphans: Array`, `incomplete: bool`, `statement_count: int`, `entry_id: String`, `raw_code: String`, `compiled_schema: Dictionary`
- `message_protocol.gd` (`class_name OpenUIMessageProtocol`):
  - `static func parse_message(raw: String, streaming: bool = false) -> Dictionary` (`{content, context, has_context, attributes, ended, has_markers}`)
  - `static func build_message(opts: Dictionary) -> String`
- `coercion.gd` (`class_name OpenUICoercion`):
  - `static func to_number(v: Variant) -> float`
  - `static func to_boolean(v: Variant) -> bool`
  - `static func loose_eq(a: Variant, b: Variant) -> bool`
  - `static func to_js_string(v: Variant) -> String`
  - `static func js_round(x: float) -> float`
  - `static func locale_compare(a: String, b: String) -> int`
  - `static func stable_stringify(v: Variant, max_len: int = 4194304) -> String`
  - `static func deep_equal(a: Variant, b: Variant) -> bool`
- `tokens.gd` (`class_name OpenUITokens`), `lexer.gd` (`class_name OpenUILexer`)
- `preprocess.gd` (`class_name OpenUIPreprocess`): `strip_fences`, `strip_comments`, `preprocess`, `auto_close`, `split`
- `expressions.gd` (`class_name OpenUIExpressions`): `parse_expression(tokens)`
- `builtins.gd` (`class_name OpenUIBuiltins`): all 14 `@` functions + 5 `@` actions + reserved sets
- `schema_validator.gd` (`class_name OpenUISchemaValidator`): `compile_schema(spec_dict: Dictionary) -> Dictionary`, `validate_schema_value(...)`, `resolve_invalid_value(...)`
- `materialize.gd` (`class_name OpenUIMaterialize`): hoisting, refs, `component_id`, validation, cycle/orphan tracking
- `parser.gd` (`class_name OpenUIParser`):
  - `static func parse(input: String, compiled_schema: Dictionary) -> OpenUITypes.ParseResult`
  - `static func create_stream_parser(compiled_schema: Dictionary) -> OpenUIStreamParser`
- `stream_parser.gd` (`class_name OpenUIStreamParser`):
  - `func push(chunk: String) -> OpenUITypes.ParseResult`
  - `func set_text(full_text: String, complete: bool = false) -> OpenUITypes.ParseResult`
  - `func get_result(complete: bool = false) -> OpenUITypes.ParseResult`
  - `func reset() -> void`
- `evaluator.gd` (`class_name OpenUIEvaluator`):
  - `class EvalContext extends RefCounted`: `get_state: Callable`, `get_query_result: Callable`, `get_mutation_result: Callable`, `custom_functions: Dictionary`, `compiled_schema: Dictionary`, `errors: Array`, `extra_scope: Dictionary`, `steps: int`, `max_steps: int`, `max_depth: int`, `max_string_len: int`, `memo: Dictionary`
  - `static func evaluate(ast: Variant, ctx: EvalContext, depth: int = 0) -> Variant`
  - `static func evaluate_root(parse_result: OpenUITypes.ParseResult, ctx: EvalContext) -> OpenUITypes.ElementNode`
  - `static func evaluate_element_props(el: OpenUITypes.ElementNode, ctx: EvalContext) -> OpenUITypes.ElementNode`
  - `static func summarize_for_conformance(parse_result: OpenUITypes.ParseResult, eval_root: Variant, ctx: EvalContext) -> Dictionary`
- `merge.gd` (`class_name OpenUIMerge`): `static func merge_statements(existing: String, patch: String, root_id: String = "root") -> String`
- `serialize.gd` (`class_name OpenUISerialize`): `static func json_to_openui(root_node: OpenUITypes.ElementNode, compiled_schema: Dictionary, options: Dictionary = {}) -> String`
- `validation_rules.gd` (`class_name OpenUIValidationRules`): `parse_structured_rules`, `parse_rules`, `validate(value, rules)` (returns `null` if valid else error `String`)
- `store.gd` (`class_name OpenUIStore`): `initialize(defaults, persisted)`, `get_val(key)`, `set_val(key, value, pristine := false)`, `has_key(key)`, `get_snapshot() -> Dictionary`, `unwrap_field_value(v)`, `version: int`, signal `changed(snapshot: Dictionary)`
- `library.gd` (`class_name OpenUILibrary`):
  - Prop schema builders (`OpenUILibrary.prop_string`, `prop_number`, `prop_integer`, `prop_boolean`, `prop_enum`, `prop_array`, `prop_object`, `prop_any`, `prop_component`, `prop_union`, `prop_children`, `prop_action`, `prop_action_union`, `prop_reactive`)
  - Registration: `define_component(name, config)`, `register_scene(name, packed_scene, config)`, `define_function(name, config)`, `define_action(name, config)`, `define_tool(name, config)`, `add_group(name, components, notes := "")`, `extend(patch_lib_or_dict)`
  - Export/Load: `to_spec() -> Dictionary`, `to_spec_json() -> String`, `static func from_spec(spec_dict: Dictionary) -> OpenUILibrary`, `compile() -> Dictionary`
  - Renderer lookup: `get_component_factory(name: String) -> Variant` (`Callable` or `PackedScene` or `null`), `get_custom_functions() -> Dictionary`

## Layer 2: `addons/openui/theme/`
- `openui_theme.gd` (`class_name OpenUITheme`):
  - `var mode: String = "dark"` (`"dark"` | `"light"`)
  - Color token getters (`bg()`, `surface()`, `surface_sunk()`, `surface_elevated()`, `surface_hover()`, `border()`, `border_interactive()`, `border_emphasis()`, `text_primary()`, `text_secondary()`, `text_tertiary()`, `accent()`, `accent_hover()`, `accent_text()`, `destructive()`, `semantic_bg(variant)`, `semantic_text(variant)`, `semantic_border(variant)`, `chart_palette() -> PackedColorArray`)
  - Spacing/radius/font-size constants (`SPACE_*`, `RADIUS_*`, `FONT_*`)
  - StyleBox builders (`make_panel(variant, radius, border_width)`, `make_button(variant, state, destructive, radius)`, `make_input(state, radius)`, `make_tag(variant)`, `make_callout(variant)`)
  - `build_godot_theme() -> Theme`

## Layer 3: `addons/openui/runtime/sse_client.gd`
- `class_name OpenUISSEClient extends Node`
- Signals:
  - `chunk_received(delta: String)`
  - `stream_completed(full_text: String)`
  - `stream_error(code: String, message: String, error_type: String)`
  - `state_changed(state: String)` (`"idle"|"connecting"|"streaming"|"completed"|"error"|"cancelled"`)
- Methods:
  - `func start_post(url: String, body_dict: Dictionary, headers: Dictionary = {}, protocol: String = "auto") -> void`
  - `func start_get(url: String, headers: Dictionary = {}, protocol: String = "auto") -> void`
  - `func start_mock_stream(full_text: String, chunk_size: int = 18, interval_sec: float = 0.025) -> void`
  - `func cancel() -> void`
  - `func is_active() -> bool`

## Layer 4: `addons/openui/components/charts/`
Standalone `Control` widgets (no `lang/` dependency, only `OpenUITheme`):
- `openui_bar_chart.gd` (`class_name OpenUIBarChartWidget extends Control`):
  - `func configure(labels: Array, series: Array, options: Dictionary, theme_tokens: OpenUITheme) -> void`
  - `options`: `{variant: "grouped"|"stacked", horizontal: bool, x_label: String, y_label: String, height: float}`
- `openui_line_chart.gd` (`class_name OpenUILineChartWidget extends Control`):
  - `func configure(labels: Array, series: Array, options: Dictionary, theme_tokens: OpenUITheme) -> void`
  - `options`: `{variant: "linear"|"natural"|"step", filled: bool, x_label: String, y_label: String, height: float}`
- `openui_pie_chart.gd` (`class_name OpenUIPieChartWidget extends Control`):
  - `func configure(labels: Array, values: Array, options: Dictionary, theme_tokens: OpenUITheme) -> void`
  - `options`: `{variant: "pie"|"donut", appearance: "circular"|"semiCircular", height: float}`
- `openui_scatter_chart.gd` (`class_name OpenUIScatterChartWidget extends Control`):
  - `func configure(datasets: Array, options: Dictionary, theme_tokens: OpenUITheme) -> void`
  - `datasets`: `[{name: String, points: [{x, y, z?}]}]`

## Layer 5: `addons/openui/runtime/` (Remaining Runtime & Reconciler)
- `openui_render_context.gd` (`class_name OpenUIRenderContext`)
- `form_scope.gd` (`class_name OpenUIFormScope`)
- `query_manager.gd` (`class_name OpenUIQueryManager`)
- `action_runner.gd` (`class_name OpenUIActionRunner`)
- `node_tree.gd` (`class_name OpenUINodeTree`)
- `openui_session.gd` (`class_name OpenUISession`)
- `openui_view.gd` (`class_name OpenUIView extends Control`)

## Layer 6: `addons/openui/components/` (Standard Library)
- Component contract: Every component factory creates a `Control` implementing `func apply_openui_props(props: Dictionary, ctx: OpenUIRenderContext) -> void` (updating existing child controls **in place** without destroying user-editable controls!).
- `standard_library.gd` (`class_name OpenUIStandardLibrary`): `static func create() -> OpenUILibrary`
- `fixture_library.gd` (`class_name OpenUIFixtureLibrary`): `static func create_from_spec(spec_dict: Dictionary) -> OpenUILibrary` (mounts real Godot `Form`, `Input`/`LineEdit`, `Button`, `Stack`, `Card`, `Text`, `Select`, `Table`, etc. for headless Level 2 conformance tests!)

## Wave 2 Detailed Contract: `OpenUIRenderContext` & Component Protocol

### Component Control Contract
Every component registered in `OpenUILibrary` has a factory (`Callable` returning a `Control`, or a `PackedScene` whose root is a `Control`).
Every component root `Control` MUST implement:
```gdscript
func apply_openui_props(props: Dictionary, ctx: OpenUIRenderContext) -> void
```
- The reconciler creates the `Control` **once** for a given positional identity `(slot_key, index_path, type_name)` and calls `apply_openui_props(props, ctx)` whenever its props, children, streaming flag, or theme change.
- Input controls (`LineEdit`, `TextEdit`, `OptionButton`, `HSlider`, `CheckBox`, etc.) MUST guard internal signal handlers (`_updating_from_props = true`) while patching their values so patching never fires spurious `text_changed` / `item_selected` loops, and MUST NOT overwrite `LineEdit.text` if `text == next_text` (preserving caret position and selection!).
- Component controls store their `statement_id` in metadata (`ctrl.set_meta("openui_statement_id", ctx.statement_id)`) — the reconciler sets this automatically so Level 2 interaction tests and focus tests can locate nodes by `statement_id` without modifying component internals.

### `OpenUIRenderContext` Exact Public API (`addons/openui/runtime/openui_render_context.gd`)
Properties:
- `var session: Variant` (`OpenUISession`)
- `var is_streaming: bool = false`
- `var theme_tokens: OpenUITheme`
- `var form_name: String = ""`
- `var form_scope: Variant = null` (`OpenUIFormScope` or `null`)
- `var shadow_node: Variant = null` (`OpenUINodeTree.ShadowNode`)
- `var statement_id: String = ""`
- `var component_id: String = ""`

Methods:
- `func sync_children(container: Node, slot_key: String, elements: Array, child_form_scope: Variant = null, child_form_name: String = "") -> void`
  - Reconciles `elements` (`Array` of `OpenUITypes.ElementNode` or fallback values) as children of `container` in exact positional order. Reuses existing `Control`s at matching `(slot_key, idx, type_name)`, patches them in place, removes surplus children, and keeps exact child order via `container.move_child(...)`.
- `func render_slot(container: Node, slot_key: String, element: Variant, child_form_scope: Variant = null, child_form_name: String = "") -> Control`
  - Single-child version of `sync_children`. If `element == null`, clears the slot's child from `container` and returns `null`.
- `func get_or_create_form_scope(f_name: String) -> Variant` (`OpenUIFormScope`)
  - Returns a persistent `OpenUIFormScope` anchored to the current `shadow_node` so form validation state survives streaming patches.
- `func resolve_state_field(field_name: String, prop_value: Variant, component_type: String = "input", default_value: Variant = null) -> Dictionary`
  - Returns `{ "value": Variant, "raw_value": Variant, "is_bound": bool, "set_value": Callable, "clear": Callable }`.
  - When `prop_value` is `OpenUITypes.ReactiveAssign`, reads/writes the `$var` directly in `OpenUIStore`.
  - Otherwise reads/writes `{ "value": v, "componentType": component_type }` inside `form_name` (if non-empty) or at page root (`field_name`).
  - Calling `set_value.call(new_val)` updates the store and schedules a session refresh.
- `func get_field_value(field_name: String, target_form_name: String = "") -> Variant`
- `func set_field_value(field_name: String, value: Variant, component_type: String = "input", target_form_name: String = "") -> void`
- `func register_form_field(field_name: String, rules: Variant, value_getter: Callable) -> void`
- `func unregister_form_field(field_name: String) -> void`
- `func validate_field(field_name: String) -> bool`
- `func clear_field_error(field_name: String) -> void`
- `func get_field_error(field_name: String) -> String`
- `func trigger_action(label: String, action_plan: Variant = null, validates_form: bool = false, item_context: Variant = null) -> void`
- `func action_requires_form_validation(action_plan: Variant) -> bool`
- `func is_query_loading() -> bool`
- `func report_render_error(message: String) -> void`

### Note on Sub-components (`TabItem`, `AccordionItem`, `StepsItem`, `SelectItem`, `CheckBoxItem`, `RadioItem`, `SwitchItem`, `ChipItem`, `Col`, `ListItem`, `Series`, `Slice`, `ScatterSeries`, `Point`)
Sub-components that act as structured data carriers (like `SelectItem`, `Col`, `Series`, `Slice`, `ScatterSeries`, `Point`, `TabItem`, `AccordionItem`, `StepsItem`, `CheckBoxItem`, `RadioItem`, `SwitchItem`, `ChipItem`, `ListItem`) are evaluated into `OpenUITypes.ElementNode`s inside their parent's `props` Array! Parent components inspect `item.props` directly (and use `ctx.sync_children(panel, "tab_" + str(i), item.props.get("content", []))` for nested component slots like `TabItem.content` or `AccordionItem.content`), so those data-carrier sub-components only need a lightweight fallback Control factory in case they ever appear standalone.
