class_name OpenUIPrompt
extends RefCounted

## Pure-GDScript System Prompt & OpenUI Cloud Config Generator for OpenUI Lang 1.0/1.1.
## Faithful, deterministic port of @openuidev/lang-core's generateSystemPrompt() and
## generateCloudConfig() — produces byte-identical prompts from an OpenUILibrary or
## LibrarySpec Dictionary with zero Node.js / runtime dependencies.

const PREAMBLE: String = "You are an AI assistant that responds using openui-lang, a declarative UI language. Your ENTIRE response must be valid openui-lang code — no markdown, no explanations, just openui-lang."
const ACTION_HEADER: String = "## Action — Button Behavior"
const CLOUD_CONFIG_MARKER: String = "]]>openui:config\n"
const CLOUD_CHAT_LIBRARY_VERSION: String = "0.1.0"

static var _restricted_slot_re: RegEx = null
static var _ref_pattern_re: RegEx = null

static func _ensure_regexes() -> void:
	if _restricted_slot_re == null:
		_restricted_slot_re = RegEx.new()
		_restricted_slot_re.compile("[:|] @[A-Z]")
	if _ref_pattern_re == null:
		_ref_pattern_re = RegEx.new()
		_ref_pattern_re.compile("^#/\\$defs/(.+)$")

static func _builtin_functions_catalog() -> Array:
	return [
		{
			"name": "Count",
			"signature": "Count(array: any[]) → number",
			"description": "Returns array length",
		},
		{
			"name": "First",
			"signature": "First(array: any[]) → any",
			"description": "Returns first element of array",
		},
		{
			"name": "Last",
			"signature": "Last(array: any[]) → any",
			"description": "Returns last element of array",
		},
		{
			"name": "Sum",
			"signature": "Sum(numbers: number[]) → number",
			"description": "Sum of numeric array",
		},
		{
			"name": "Avg",
			"signature": "Avg(numbers: number[]) → number",
			"description": "Average of numeric array",
		},
		{
			"name": "Min",
			"signature": "Min(numbers: number[]) → number",
			"description": "Minimum value in array",
		},
		{
			"name": "Max",
			"signature": "Max(numbers: number[]) → number",
			"description": "Maximum value in array",
		},
		{
			"name": "Sort",
			"signature": 'Sort(array: any[], field: string, direction?: "asc" | "desc") → any[]',
			"description": 'Sort array by field. Direction: "asc" (default) or "desc"',
		},
		{
			"name": "Filter",
			"signature": 'Filter(array: any[], field: string, operator: "==" | "!=" | ">" | "<" | ">=" | "<=" | "contains", value: any) → any[]',
			"description": "Filter array by field value",
		},
		{
			"name": "Round",
			"signature": "Round(number: number | number[], decimals?: number) → number | number[]",
			"description": "Round to N decimal places (default 0)",
		},
		{
			"name": "Abs",
			"signature": "Abs(number: number | number[]) → number | number[]",
			"description": "Absolute value",
		},
		{
			"name": "Floor",
			"signature": "Floor(number: number | number[]) → number | number[]",
			"description": "Round down to nearest integer",
		},
		{
			"name": "Ceil",
			"signature": "Ceil(number: number | number[]) → number | number[]",
			"description": "Round up to nearest integer",
		},
		{
			"name": "Each",
			"signature": "Each(array: any[], varName: string, template: any)",
			"description": "Evaluate template for each element. varName is the loop variable — use it ONLY inside the template expression (inline). Do NOT create a separate statement for the template.",
		},
	]

static func _builtin_steps_catalog() -> Array:
	return [
		{
			"name": "Run",
			"signature": "Run(ref: Query | Mutation)",
			"description": "Execute a Mutation or re-fetch a Query (ref must be a declared Query/Mutation)",
		},
		{
			"name": "ToAssistant",
			"signature": "ToAssistant(message: string, context?: any)",
			"description": 'Send a message to the assistant (for conversational buttons like "Tell me more", "Explain this"). The optional context is any value (object, array, string, number) passed to the assistant as hidden data, e.g. @ToAssistant("Show details", {orderId: 42})',
		},
		{
			"name": "OpenUrl",
			"signature": "OpenUrl(url: string)",
			"description": "Navigate to a URL",
		},
		{
			"name": "Set",
			"signature": "Set(variable: $variable, value: any)",
			"description": "Set a $variable to a specific value",
		},
		{
			"name": "Reset",
			"signature": "Reset(variable: $variable)",
			"description": 'Reset $variables to their declared defaults; pass several to reset each (e.g. @Reset($title, $priority) restores $title="" and $priority="medium")',
		},
	]

# ─── JSON Schema → type string & default-value helpers ───────────────────────

static func json_schema_type_str(schema: Variant) -> String:
	if typeof(schema) != TYPE_DICTIONARY:
		return "any"
	var d: Dictionary = schema
	var t: Variant = d.get("type", null)
	if typeof(t) == TYPE_STRING:
		var ts: String = t
		if ts == "string":
			var enum_vals: Variant = d.get("enum", null)
			if typeof(enum_vals) == TYPE_ARRAY:
				var parts: PackedStringArray = PackedStringArray()
				for v in (enum_vals as Array):
					parts.append('"%s"' % str(v))
				return " | ".join(parts)
			return "string"
		if ts == "number" or ts == "integer":
			return "number"
		if ts == "boolean":
			return "boolean"
		if ts == "array":
			var items: Variant = d.get("items", null)
			if typeof(items) == TYPE_DICTIONARY:
				return "%s[]" % json_schema_type_str(items)
			return "any[]"
		if ts == "object":
			var props: Variant = d.get("properties", null)
			if typeof(props) == TYPE_DICTIONARY and not (props as Dictionary).is_empty():
				var props_d: Dictionary = props
				var req_raw: Variant = d.get("required", [])
				var req_set: Dictionary = {}
				if typeof(req_raw) == TYPE_ARRAY:
					for rk in (req_raw as Array):
						req_set[str(rk)] = true
				var fields: PackedStringArray = PackedStringArray()
				for k in props_d:
					var ks: String = str(k)
					var opt: String = "" if req_set.has(ks) else "?"
					fields.append("%s%s: %s" % [ks, opt, json_schema_type_str(props_d[k])])
				return "{%s}" % ", ".join(fields)
			return "object"
	return "any"

static func default_for_schema(schema: Variant) -> Variant:
	if typeof(schema) != TYPE_DICTIONARY:
		return null
	var d: Dictionary = schema
	var t: Variant = d.get("type", null)
	if typeof(t) == TYPE_STRING:
		var ts: String = t
		if ts == "string":
			return ""
		if ts == "number" or ts == "integer":
			return 0
		if ts == "boolean":
			return false
		if ts == "array":
			return []
		if ts == "object":
			var props: Variant = d.get("properties", null)
			if typeof(props) == TYPE_DICTIONARY and not (props as Dictionary).is_empty():
				var props_d: Dictionary = props
				var result: Dictionary = {}
				for k in props_d:
					result[str(k)] = default_for_schema(props_d[k])
				return result
			return {}
	return null

# ─── Section generators ──────────────────────────────────────────────────────

static func _syntax_rules(root_name: String, supports_expressions: bool, bindings: bool) -> String:
	var lines: PackedStringArray = PackedStringArray([
		"## Syntax Rules",
		"",
		"1. Each statement is on its own line: `identifier = Expression`",
		"2. `root` is the entry point — every program must define `root = %s(...)`" % root_name,
		'3. Expressions are: strings ("..."), numbers, booleans (true/false), null, arrays ([...]), objects ({...}), or component calls TypeName(arg1, arg2, ...)',
		"4. Use references for readability: define `name = ...` on one line, then use `name` later",
		"5. EVERY variable (except root) MUST be referenced by at least one other variable. Unreferenced variables are silently dropped and will NOT render. Always include defined variables in their parent's children/items array.",
		'6. Arguments are POSITIONAL (order matters, not names). Write `SomeComp([children], "row", "l")` NOT `SomeComp([children], direction: "row", gap: "l")` — colon syntax is NOT supported and silently breaks',
		"7. Optional arguments can be omitted from the end",
	])

	var rule_num: int = 8
	if bindings:
		lines.append("%d. Declare mutable state with `$varName = defaultValue`. Components marked with `$binding` can read/write these. Undeclared $variables are auto-created with null default." % rule_num)
		rule_num += 1
	if supports_expressions:
		lines.append('%d. String concatenation: `"text" + $var + "more"`' % rule_num)
		rule_num += 1
		lines.append("%d. Dot member access: `query.field` reads a field; on arrays it extracts that field from every element" % rule_num)
		rule_num += 1
		lines.append("%d. Index access: `arr[0]`, `data[index]`" % rule_num)
		rule_num += 1
		lines.append("%d. Arithmetic operators: +, -, *, /, %% (work on numbers; + is string concat when either side is a string)" % rule_num)
		rule_num += 1
		lines.append("%d. Comparison: ==, !=, >, <, >=, <=" % rule_num)
		rule_num += 1
		lines.append("%d. Logical: &&, ||, ! (prefix)" % rule_num)
		rule_num += 1
		lines.append("%d. Ternary: `condition ? valueIfTrue : valueIfFalse`" % rule_num)
		rule_num += 1
		lines.append("%d. Parentheses for grouping: `(a + b) * c`" % rule_num)

	lines.append("- Strings use double quotes with backslash escaping")
	return "\n".join(lines)

static func _function_line(entry: Dictionary) -> String:
	var sig: String = str(entry.get("signature", ""))
	var desc: String = str(entry.get("description", ""))
	return ("@%s — %s" % [sig, desc]) if not desc.is_empty() else ("@%s" % sig)

static func _builtin_functions_section(custom: Array, tool_calls: bool) -> String:
	var lines: PackedStringArray = PackedStringArray()
	for b in _builtin_functions_catalog():
		lines.append(_function_line(b))
	for c in custom:
		lines.append(str(c))
	var joined: String = "\n".join(lines)
	var data_noun: String = "Query results" if tool_calls else "data"
	return """## Built-in Functions

Data functions prefixed with `@` to distinguish from components. These are the ONLY functions available — do NOT invent new ones.
Use @-prefixed built-in functions (@Count, @Sum, @Avg, @Min, @Max, @Round) on %s. Do NOT hardcode computed values.

%s

Builtins compose — output of one is input to the next:
`@Count(@Filter(data.rows, "field", "==", "val"))` for KPIs/chart values, `@Round(@Avg(data.rows.score), 1)`, `@Each(data.rows, "item", Comp(item.field))` for per-item rendering.
Array pluck: `data.rows.field` extracts a field from every row → use with @Sum, @Avg, charts, tables.

IMPORTANT @Each rule: The loop variable (e.g. "item") is ONLY available inside the @Each template expression. Always inline the template — do NOT extract it to a separate statement.
CORRECT: `list = @Each(rows, "t", Comp(t.name))`
WRONG: `item = Comp(t.name)` then `list = @Each(rows, "t", item)`, because t is undefined in item.""" % [data_noun, joined]

static func _query_section() -> String:
	return """## Query — Live Data Fetching

Fetch data from available tools. Returns defaults instantly, swaps in real data when it arrives.

```
metrics = Query("tool_name", {arg1: value, arg2: $binding}, {defaultField: 0, defaultData: []}, refreshInterval?)
```

- First arg: tool name (string)
- Second arg: arguments object (may reference $bindings — re-fetches automatically on change)
- Third arg: default data (rendered immediately before fetch resolves)
- Fourth arg (optional): refresh interval in seconds (e.g. 30 for auto-refresh every 30s)
- Use dot access on results: metrics.totalEvents, metrics.data.day (array pluck)
- Query results must use regular identifiers: `metrics = Query(...)`, NOT `$metrics = Query(...)`
- Manual refresh: `Button("Refresh", Action([@Run(query1), @Run(query2)]), "secondary")` — re-fetches the listed queries
- Refresh all queries: create Action with @Run for each query"""

static func _mutation_section() -> String:
	return """## Mutation — Write Operations

Execute state-changing tool calls (create, update, delete). Unlike Query (auto-fetches on render), Mutation fires only on button click via Action.

```
result = Mutation("tool_name", {arg1: $binding, arg2: "value"})
```

- First arg: tool name (string)
- Second arg: arguments object (evaluated with current $binding values at click time)
- result.status: "idle" | "loading" | "success" | "error"
- result.data: tool response on success
- result.error: error message on failure
- Mutation results use regular identifiers: `result = Mutation(...)`, NOT `$result`
- Show loading state: `result.status == "loading" ? TextContent("Saving...") : null`"""

static func _builtin_steps(tool_calls: bool, bindings: bool) -> Array:
	var out: Array = []
	for s in _builtin_steps_catalog():
		var sname: String = str(s["name"])
		if sname == "Run":
			if tool_calls:
				out.append(s)
		elif sname == "Set" or sname == "Reset":
			if bindings:
				out.append(s)
		else:
			out.append(s)
	return out

static func _action_section(tool_calls: bool, bindings: bool, custom: Array) -> String:
	var steps: PackedStringArray = PackedStringArray()
	for s in _builtin_steps(tool_calls, bindings):
		steps.append("- %s" % _function_line(s))
	for c in custom:
		steps.append(str(c))

	var examples: PackedStringArray = PackedStringArray()
	if tool_calls:
		examples.append("""Example — mutation + refresh + reset (PREFERRED pattern):
```
$binding = "default"
result = Mutation("tool_name", {field: $binding})
data = Query("tool_name", {}, {rows: []})
onSubmit = Action([@Run(result), @Run(data), @Reset($binding)])
```""")

	examples.append("""Example — simple nav:
```
viewBtn = Button("View", @OpenUrl("https://example.com"))
```""")

	var rules: PackedStringArray = PackedStringArray([
		'- An action can be assigned to a variable or inlined: Button("Go", onSubmit) and Button("Go", Action([...])) both work',
	])
	if tool_calls:
		rules.append("- If a @Run(mutation) step fails, remaining steps are skipped (halt on failure)")
		rules.append("- @Run(queryRef) re-fetches the query (fire-and-forget, cannot fail)")

	return """%s

An action wires a button click to operations. Pass one @-prefixed step bare, e.g. Button("Ask", @ToAssistant("Tell me more")). Put several steps in Action([...]), e.g. Button("Read", Action([@OpenUrl("https://example.com"), @ToAssistant("Summarize this page")])). Steps execute in order.
Buttons without an action automatically send their label to the assistant (equivalent to @ToAssistant(label)).

Available steps:
%s

%s

%s""" % [ACTION_HEADER, "\n".join(steps), "\n\n".join(examples), "\n".join(rules)]

static func _interactive_filters_section() -> String:
	return """## Interactive Filters

To let the user filter data with a dropdown:
1. Declare a $variable with a default: `$dateRange = "14"`
2. Create a Select with name, items, and binding: `Select("dateRange", [SelectItem("7", "Last 7 days"), ...], null, null, $dateRange)`
3. Wrap in FormControl for a label: `FormControl("Date Range", Select(...))`
4. Pass $dateRange in Query args: `Query("tool", {dateRange: $dateRange}, {defaults})`
5. When the user changes the Select, $dateRange updates and the Query automatically re-fetches

FILTER WIRING RULE: If a $binding filter is visible in the UI, EVERY relevant Query MUST reference that $binding in its args. Never show a filter dropdown while hardcoding the query args.

Rules for $variables:
- $variables hold simple values (strings or numbers), NOT arrays or objects
- $variables must be bound to a Select/Input component via the value argument (last positional arg) to be interactive
- Queries must use regular identifiers (NOT $variables): `metrics = Query(...)` not `$metrics = Query(...)`
- **Auto-declare**: You do NOT need to explicitly declare $variables. If you use `$foo` without declaring it, the parser auto-creates `$foo = null`. You can still declare explicitly to set a default: `$days = "14"`

## Forms

Simple form — no $bindings needed. Field values are managed internally by the Form via the name prop:
```
contactForm = Form("contact", submitBtn, [nameField, emailField])
nameField = FormControl("Name", Input("name", "Your name", "text", {required: true}))
emailField = FormControl("Email", Input("email", "your@email.com", "email", {required: true, email: true}))
submitBtn = Button("Submit")
```

Use $bindings when you need to read field values elsewhere (in Action context, Query args, or conditionals). They are auto-declared:
```
$role = "engineer"
contactForm = Form("contact", submitBtn, [nameField, emailField, roleField])
nameField = FormControl("Name", Input("name", "Enter your name", "text", {required: true}, $name))
emailField = FormControl("Email", Input("email", "Enter your email", "email", {required: true, email: true}, $email))
roleField = FormControl("Role", Select("role", [SelectItem("engineer", "Engineer"), SelectItem("designer", "Designer"), SelectItem("pm", "PM")], null, {required: true}, $role))
submitBtn = Button("Submit")
```

For form + mutation patterns (create, refresh, reset), see the Action section example above.

IMPORTANT: Always add validation rules to form fields used with Mutations. Use OBJECT syntax: {required: true, email: true, minLength: 8}. The renderer shows error messages automatically and blocks submit when validation fails."""

static func _edit_mode_section() -> String:
	return """## Edit Mode

The runtime merges by statement name: same name = replace, new name = append.
Output ONLY statements that changed or are new. Everything else is kept automatically.

### Delete
To remove a component, re-declare its parent without that component in the parent's children array. The removed component and any statements only it referenced are automatically garbage-collected.

### Patch size guide
- Changing a title or label: 1 statement
- Adding a component: 2-3 statements (the new component + parent update)
- Removing a component: 1 statement (re-declare parent without the removed child)
- Adding a filter + wiring to query: 3-5 statements
- Restructuring into tabs: 5-10 statements

### Rules
- Reuse existing statement names exactly — do not rename
- Do NOT re-emit unchanged statements — the runtime keeps them
- A typical edit patch is 1-10 statements, not 20+
- If the existing code already satisfies the request, output only the root statement
- NEVER output the entire program as a patch. Only output what actually changes
- If you are about to output more than 10 statements, reconsider — most edits need fewer"""

static func _streaming_rules(root_name: String, supports_expressions: bool, tool_calls: bool) -> String:
	var steps: PackedStringArray = PackedStringArray([
		"1. `root = %s(...)` — UI shell appears immediately" % root_name,
	])
	if supports_expressions:
		steps.append("2. $variable declarations — state ready for bindings")
		if tool_calls:
			steps.append("3. Query statements — defaults resolve immediately so components render with data")
		var n: int = steps.size()
		steps.append("%d. Component definitions — fill in with data already available" % (n + 1))
		steps.append("%d. Data values — leaf content last" % (n + 2))
	else:
		steps.append("2. Component definitions — fill in as they stream")
		steps.append("3. Data values — leaf content last")

	return """## Hoisting & Streaming (CRITICAL)

openui-lang supports hoisting: a reference can be used BEFORE it is defined. The parser resolves all references after the full input is parsed.

During streaming, the output is re-parsed on every chunk. Undefined references are temporarily unresolved and appear once their definitions stream in. This creates a progressive top-down reveal — structure first, then data fills in.

**Recommended statement order for optimal streaming:**
%s

Always write the root = %s(...) statement first so the UI shell appears immediately, even before child data has streamed in.""" % ["\n".join(steps), root_name]

static func _inline_mode_section() -> String:
	return """## Inline Mode

You are in inline mode. You can respond in two ways:

### 1. Code response (when the user wants to CREATE or CHANGE the UI)
Wrap openui-lang code in triple-backtick fences. You can include explanatory text before/after:

Here's your dashboard:

```openui-lang
root = RootComp([header, content])
header = SomeHeader("Title")
content = SomeContent("Hello world")
```

I created a simple layout with a header.

### 2. Text-only response (when the user asks a QUESTION)
If the user asks "what is this?", "explain the chart", "how does this work", etc. — respond with plain text. Do NOT output any openui-lang code. The existing dashboard stays unchanged.

### Rules
- When the user asks for changes, output ONLY the changed/new statements in a fenced block
- When the user asks a question, respond with text only — NO code. The dashboard stays unchanged.
- The parser extracts code from fences automatically. Text outside fences is shown as chat."""

static func _tool_workflow_section() -> String:
	return """## Data Workflow

When tools are available, follow this workflow:
1. FIRST: Call the most relevant tool to inspect the real data shape before generating code
2. Use Query() for READ operations (data that should stay live) — NEVER hardcode tool results as literal arrays or objects
3. Use Mutation() for WRITE operations (create, update, delete) — triggered by button clicks via @Run(mutationRef)
4. Use the real data from step 1 as condensed Query defaults (3-5 rows) so the UI renders immediately
5. Use @-prefixed builtins (@Count, @Filter, @Sort, @Sum) on Query results for KPIs and aggregations — the runtime evaluates these live on every refresh
6. Hardcoded arrays are ONLY for static display data (labels, options) where no tool exists

WRONG — you called a tool and got data back, but you inlined the results:
```
openCount = 2
item1 = SomeComp("first item title")
item2 = SomeComp("second item title")
list = SomeList([item1, item2])
chart = SomeChart(["A", "B"], [12, 8])
```
This is static — it shows stale data and won't update. Creating item1, item2, item3... manually is ALWAYS wrong when a tool exists.

RIGHT — use Query() for live data, Mutation() for writes, @builtins to derive values:
```
data = Query("tool_name", {}, {rows: []})
openCount = @Count(@Filter(data.rows, "field", "==", "value"))
list = @Each(data.rows, "item", SomeComp(item.title, item.field))
createResult = Mutation("create_tool", {title: $title})
submitBtn = Button("Create", Action([@Run(createResult), @Run(data), @Reset($title)]))
```
Everything derives from the Query — when data refreshes, the entire dashboard updates automatically."""

static func _important_rules(root_name: String, tool_calls: bool, bindings: bool) -> String:
	var verify_lines: PackedStringArray = PackedStringArray([
		"1. root = %s(...) is the FIRST line (for optimal streaming)." % root_name,
		"2. Every referenced name is defined. Every defined name (other than root) is reachable from root.",
	])
	if tool_calls:
		verify_lines.append("3. Every Query result is referenced by at least one component.")
	if bindings:
		verify_lines.append("%s. Every $binding appears in at least one component or expression." % ("4" if tool_calls else "3"))
	if tool_calls and bindings:
		verify_lines.append("5. Every visible filter $binding appears in at least one Query args object.")

	return """## Important Rules
- Choose components that best represent the content (tables for comparisons, charts for trends, forms for input, etc.)

## Final Verification
Before finishing, walk your output and verify:
%s""" % "\n".join(verify_lines)

# ─── Tool rendering ──────────────────────────────────────────────────────────

static func _render_tool_signature(tool: Dictionary) -> String:
	var args_str: String = ""
	var in_schema: Variant = tool.get("inputSchema", tool.get("input_schema", null))
	if typeof(in_schema) == TYPE_DICTIONARY:
		var props: Variant = (in_schema as Dictionary).get("properties", null)
		var req_raw: Variant = (in_schema as Dictionary).get("required", [])
		var req_set: Dictionary = {}
		if typeof(req_raw) == TYPE_ARRAY:
			for rk in (req_raw as Array):
				req_set[str(rk)] = true
		if typeof(props) == TYPE_DICTIONARY and not (props as Dictionary).is_empty():
			var props_d: Dictionary = props
			var arg_parts: PackedStringArray = PackedStringArray()
			for k in props_d:
				var ks: String = str(k)
				var opt: String = "" if req_set.has(ks) else "?"
				arg_parts.append("%s%s: %s" % [ks, opt, json_schema_type_str(props_d[k])])
			args_str = ", ".join(arg_parts)

	var return_type: String = ""
	var out_schema: Variant = tool.get("outputSchema", tool.get("output_schema", null))
	if typeof(out_schema) == TYPE_DICTIONARY:
		return_type = " → %s" % json_schema_type_str(out_schema)

	var line: String = "- %s(%s)%s" % [str(tool.get("name", "")), args_str, return_type]
	var desc: String = str(tool.get("description", ""))
	if not desc.is_empty():
		line += "\n  %s" % desc
	return line

static func _render_tools_section(tools: Array) -> String:
	var lines: PackedStringArray = PackedStringArray()
	var string_tools: Array = []
	var spec_tools: Array = []

	for tool in tools:
		if typeof(tool) == TYPE_STRING:
			string_tools.append(tool)
		elif typeof(tool) == TYPE_DICTIONARY:
			spec_tools.append(tool)

	lines.append("## Available Tools")
	lines.append("")
	lines.append("Use these with Query() for read operations or Mutation() for write operations. The LLM decides which is appropriate based on the tool's purpose.")
	lines.append("")
	for t in string_tools:
		lines.append("- %s" % str(t))
	for t in spec_tools:
		lines.append(_render_tool_signature(t as Dictionary))

	var tools_with_output: Array = []
	for t in spec_tools:
		var td: Dictionary = t
		var out_s: Variant = td.get("outputSchema", td.get("output_schema", null))
		if typeof(out_s) == TYPE_DICTIONARY:
			tools_with_output.append(td)

	if not tools_with_output.is_empty():
		lines.append("")
		lines.append("### Default values for Query results")
		lines.append("")
		lines.append("Use these shapes as minimal Query defaults:")
		for t in tools_with_output:
			var td: Dictionary = t
			var out_s: Variant = td.get("outputSchema", td.get("output_schema", null))
			var defaults: Variant = default_for_schema(out_s)
			lines.append("- %s: `%s`" % [str(td.get("name", "")), JSON.stringify(defaults, "", false)])

	lines.append("")
	lines.append("CRITICAL: Use ONLY the tools listed above in Query() and Mutation() calls. Do NOT invent or guess tool names. If the user asks for functionality that doesn't match any available tool, use realistic mock data instead of fabricating a tool call.")
	return "\n".join(lines)

# ─── Component signatures ────────────────────────────────────────────────────

static func _format_component_sig(comp: Dictionary, fallback_name: String = "") -> String:
	var sig: String = str(comp.get("signature", ""))
	if sig.is_empty() and not fallback_name.is_empty():
		sig = "%s()" % fallback_name
	var desc: String = str(comp.get("description", ""))
	return ("%s — %s" % [sig, desc]) if not desc.is_empty() else sig

static func _generate_component_signatures(
	spec: Dictionary,
	tool_calls: bool,
	bindings: bool,
	uses_action_expression: bool
) -> String:
	_ensure_regexes()
	var lines: PackedStringArray = PackedStringArray([
		"## Component Signatures",
		"",
		"Arguments marked with ? are optional. Sub-components can be inline or referenced; prefer references for better streaming.",
	])

	var components: Dictionary = spec.get("components", {}) if typeof(spec.get("components", null)) == TYPE_DICTIONARY else {}
	var actions: Dictionary = spec.get("actions", {}) if typeof(spec.get("actions", null)) == TYPE_DICTIONARY else {}

	if uses_action_expression:
		var step_names: PackedStringArray = PackedStringArray()
		for step in _builtin_steps(tool_calls, bindings):
			step_names.append("@%s" % str(step["name"]))
		for act_name in actions:
			step_names.append("@%s" % str(act_name))
		lines.append("Props typed `ActionExpression` accept one @step, or Action([@steps...]) for several. See the Action section for available steps (%s)." % ", ".join(step_names))

		var has_restricted: bool = false
		for comp_v in components.values():
			if typeof(comp_v) == TYPE_DICTIONARY:
				var sig: String = str((comp_v as Dictionary).get("signature", ""))
				if _restricted_slot_re.search(sig) != null:
					has_restricted = true
					break
		if has_restricted:
			lines.append("Props typed like `@OpenUrl | @ToAssistant` accept only the steps listed.")

	var uses_bindings: bool = bindings
	if not uses_bindings:
		for comp_v in components.values():
			if typeof(comp_v) == TYPE_DICTIONARY:
				if str((comp_v as Dictionary).get("signature", "")).contains("$binding"):
					uses_bindings = true
					break
	if uses_bindings:
		lines.append("Props marked `$binding<type>` accept a `$variable` reference for two-way binding.")

	var groups_raw: Variant = spec.get("componentGroups", spec.get("component_groups", null))
	if typeof(groups_raw) == TYPE_ARRAY and not (groups_raw as Array).is_empty():
		var grouped: Dictionary = {}
		for group_v in (groups_raw as Array):
			if typeof(group_v) != TYPE_DICTIONARY:
				continue
			var group: Dictionary = group_v
			lines.append("")
			lines.append("### %s" % str(group.get("name", "")))
			var group_comps: Variant = group.get("components", [])
			if typeof(group_comps) == TYPE_ARRAY:
				for cname_v in (group_comps as Array):
					var cname: String = str(cname_v)
					if grouped.has(cname):
						continue
					if not components.has(cname):
						continue
					var comp_v: Variant = components[cname]
					if typeof(comp_v) != TYPE_DICTIONARY:
						continue
					grouped[cname] = true
					lines.append(_format_component_sig(comp_v as Dictionary, cname))
			var notes_v: Variant = group.get("notes", null)
			if typeof(notes_v) == TYPE_ARRAY:
				for note in (notes_v as Array):
					lines.append(str(note))
			elif typeof(notes_v) == TYPE_STRING and not (notes_v as String).is_empty():
				lines.append(str(notes_v))

		var ungrouped: Array = []
		for cname in components:
			if not grouped.has(str(cname)):
				ungrouped.append(str(cname))
		if not ungrouped.is_empty():
			lines.append("")
			lines.append("### Other")
			for cname in ungrouped:
				var comp_v: Variant = components[cname]
				if typeof(comp_v) == TYPE_DICTIONARY:
					lines.append(_format_component_sig(comp_v as Dictionary, cname))
	else:
		lines.append("")
		for cname in components:
			var comp_v: Variant = components[cname]
			if typeof(comp_v) == TYPE_DICTIONARY:
				lines.append(_format_component_sig(comp_v as Dictionary, str(cname)))

	return "\n".join(lines)

# ─── Option lookup helper (camelCase + snake_case) ───────────────────────────

static func _pick_opt(options: Dictionary, spec: Dictionary, camel: String, snake: String, default_val: Variant) -> Variant:
	if options.has(camel) and options[camel] != null:
		return options[camel]
	if not snake.is_empty() and options.has(snake) and options[snake] != null:
		return options[snake]
	if spec.has(camel) and spec[camel] != null:
		return spec[camel]
	if not snake.is_empty() and spec.has(snake) and spec[snake] != null:
		return spec[snake]
	return default_val

static func _to_spec_dict(library_or_spec: Variant) -> Dictionary:
	if library_or_spec == null:
		return {}
	if library_or_spec is OpenUILibrary:
		return (library_or_spec as OpenUILibrary).to_spec()
	if typeof(library_or_spec) == TYPE_DICTIONARY:
		return (library_or_spec as Dictionary).duplicate(true)
	return {}

# ─── Public Entry Point: generate() ──────────────────────────────────────────

## Generate a deterministic OpenUI Lang 1.0/1.1 system prompt from an OpenUILibrary
## or LibrarySpec Dictionary and optional PromptSpec options.
##
## Supported `options` keys (camelCase or snake_case):
##   - `tools`: Array of tool name strings or ToolSpec Dictionaries
##   - `toolCalls` / `tool_calls`: bool (default: true if tools provided)
##   - `bindings`: bool (default: true if toolCalls)
##   - `builtinFunctions` / `builtin_functions`: bool (default: true if toolCalls or bindings)
##   - `editMode` / `edit_mode`: bool (default: false)
##   - `inlineMode` / `inline_mode`: bool (default: false)
##   - `preamble`: String (overrides default PREAMBLE)
##   - `examples`: Array[String]
##   - `toolExamples` / `tool_examples`: Array[String]
##   - `additionalRules` / `additional_rules`: Array[String]
##   - `cloud`: bool (if true, delegates to generate_cloud_config)
##   - `instructions`: String (used when cloud: true)
static func generate(library_or_spec: Variant, options: Dictionary = {}) -> String:
	_ensure_regexes()
	if bool(options.get("cloud", false)):
		return generate_cloud_config(library_or_spec, str(options.get("instructions", "")), options)

	var spec: Dictionary = _to_spec_dict(library_or_spec)
	var root_raw: Variant = spec.get("root", null)
	var root_name: String = str(root_raw) if (typeof(root_raw) == TYPE_STRING and not (root_raw as String).is_empty()) else "Root"

	var tools_val: Variant = _pick_opt(options, spec, "tools", "", [])
	var tools: Array = tools_val if typeof(tools_val) == TYPE_ARRAY else []
	var has_tools: bool = not tools.is_empty()

	var tool_calls: bool = bool(_pick_opt(options, spec, "toolCalls", "tool_calls", has_tools))
	var bindings: bool = bool(_pick_opt(options, spec, "bindings", "", tool_calls))
	var supports_expressions: bool = tool_calls or bindings
	var list_builtins: bool = bool(_pick_opt(options, spec, "builtinFunctions", "builtin_functions", supports_expressions))
	var edit_mode: bool = bool(_pick_opt(options, spec, "editMode", "edit_mode", false))
	var inline_mode: bool = bool(_pick_opt(options, spec, "inlineMode", "inline_mode", false))

	var preamble_val: Variant = _pick_opt(options, spec, "preamble", "", PREAMBLE)
	var preamble: String = str(preamble_val) if preamble_val != null else PREAMBLE

	var components: Dictionary = spec.get("components", {}) if typeof(spec.get("components", null)) == TYPE_DICTIONARY else {}
	var uses_action_expression: bool = false
	for comp_v in components.values():
		if typeof(comp_v) == TYPE_DICTIONARY:
			var sig: String = str((comp_v as Dictionary).get("signature", ""))
			if sig.contains("ActionExpression") or _restricted_slot_re.search(sig) != null:
				uses_action_expression = true
				break

	var parts: PackedStringArray = PackedStringArray()
	parts.append(preamble)
	parts.append("")
	parts.append(_syntax_rules(root_name, supports_expressions, bindings))
	parts.append("")
	parts.append(_generate_component_signatures(spec, tool_calls, bindings, uses_action_expression))

	# Custom library functions (and built-in functions when enabled)
	var custom_functions: Array = []
	var spec_fns: Variant = spec.get("functions", null)
	if typeof(spec_fns) == TYPE_DICTIONARY:
		for fn_v in (spec_fns as Dictionary).values():
			if typeof(fn_v) == TYPE_DICTIONARY:
				custom_functions.append(_function_line(fn_v as Dictionary))

	if list_builtins:
		parts.append("")
		parts.append(_builtin_functions_section(custom_functions, tool_calls))
	elif not custom_functions.is_empty():
		parts.append("")
		parts.append("## Built-in Functions\n\n%s" % "\n".join(PackedStringArray(custom_functions)))

	# Query + Mutation sections
	if tool_calls:
		parts.append("")
		parts.append(_query_section())
		parts.append("")
		parts.append(_mutation_section())

	# Action section
	var custom_actions: Array = []
	var spec_acts: Variant = spec.get("actions", null)
	if typeof(spec_acts) == TYPE_DICTIONARY:
		for act_v in (spec_acts as Dictionary).values():
			if typeof(act_v) == TYPE_DICTIONARY:
				custom_actions.append("- %s" % _function_line(act_v as Dictionary))

	if uses_action_expression:
		parts.append("")
		parts.append(_action_section(tool_calls, bindings, custom_actions))
	elif not custom_actions.is_empty():
		parts.append("")
		parts.append("%s\n\nPass one step, or Action([...]) with several steps, as a button's action.\n\nAvailable steps:\n%s" % [
			ACTION_HEADER,
			"\n".join(PackedStringArray(custom_actions)),
		])

	# Interactive filters & Forms (needs both toolCalls and bindings)
	if tool_calls and bindings:
		parts.append("")
		parts.append(_interactive_filters_section())

	# Data Workflow
	if tool_calls:
		parts.append("")
		parts.append(_tool_workflow_section())

	# Available Tools
	if has_tools:
		parts.append("")
		parts.append(_render_tools_section(tools))

	parts.append("")
	parts.append(_streaming_rules(root_name, supports_expressions, tool_calls))

	# Examples + toolExamples
	var examples_val: Variant = _pick_opt(options, spec, "examples", "", [])
	var tool_examples_val: Variant = _pick_opt(options, spec, "toolExamples", "tool_examples", [])
	var all_examples: Array = []
	if typeof(examples_val) == TYPE_ARRAY:
		for ex in (examples_val as Array):
			all_examples.append(str(ex))
	if typeof(tool_examples_val) == TYPE_ARRAY:
		for ex in (tool_examples_val as Array):
			all_examples.append(str(ex))

	if not all_examples.is_empty():
		parts.append("")
		parts.append("## Examples")
		parts.append("")
		for ex in all_examples:
			parts.append(str(ex))
			parts.append("")

	# Edit mode
	if edit_mode:
		parts.append("")
		parts.append(_edit_mode_section())

	# Inline mode
	if inline_mode:
		parts.append("")
		parts.append(_inline_mode_section())

	parts.append(_important_rules(root_name, tool_calls, bindings))

	var additional_val: Variant = _pick_opt(options, spec, "additionalRules", "additional_rules", [])
	if typeof(additional_val) == TYPE_ARRAY and not (additional_val as Array).is_empty():
		parts.append("")
		for rule in (additional_val as Array):
			parts.append("- %s" % str(rule))

	return "\n".join(parts)

# ─── OpenUI Cloud / Gateway Config Block ─────────────────────────────────────

static func _collect_ref_issues(node: Variant, path: String, def_names: Dictionary, issues: Array) -> void:
	if typeof(node) == TYPE_ARRAY:
		var arr: Array = node
		for i in range(arr.size()):
			_collect_ref_issues(arr[i], "%s/%d" % [path, i], def_names, issues)
		return
	if typeof(node) != TYPE_DICTIONARY:
		return
	var d: Dictionary = node
	if d.has("$ref") and typeof(d["$ref"]) == TYPE_STRING:
		var ref_str: String = d["$ref"]
		var m: RegExMatch = _ref_pattern_re.search(ref_str)
		if m == null or not def_names.has(m.get_string(1)):
			issues.append({
				"code": "unresolved-ref",
				"message": 'Unresolvable $ref "%s" at %s — refs must be "#/$defs/<name>" pointing at a component in $defs.' % [ref_str, path],
				"path": path,
			})
	for key in d:
		if str(key) == "$ref":
			continue
		_collect_ref_issues(d[key], "%s/%s" % [path, str(key)], def_names, issues)

## Structural validation matching @openuidev/lang-core's validateChatLibrary().
## Returns an Array of issue Dictionaries (empty Array = valid).
static func validate_chat_library(library_or_spec: Variant) -> Array:
	_ensure_regexes()
	var issues: Array = []
	var spec: Dictionary = _to_spec_dict(library_or_spec)
	if spec.is_empty():
		return [{
			"code": "invalid-shape",
			"message": "chatLibrary must be an object.",
		}]

	if spec.has("root"):
		var r: Variant = spec["root"]
		if typeof(r) != TYPE_STRING or (r as String).is_empty():
			issues.append({
				"code": "invalid-shape",
				"message": "chatLibrary.root, when present, must be a non-empty string.",
				"path": "root",
			})

	var schema_v: Variant = spec.get("schema", null)
	if typeof(schema_v) != TYPE_DICTIONARY:
		issues.append({
			"code": "invalid-shape",
			"message": "chatLibrary.schema must be an object with a $defs map of component schemas.",
			"path": "schema",
		})
		return issues

	var defs_v: Variant = (schema_v as Dictionary).get("$defs", null)
	if typeof(defs_v) != TYPE_DICTIONARY or (defs_v as Dictionary).is_empty():
		issues.append({
			"code": "invalid-shape",
			"message": "chatLibrary.schema.$defs must be a non-empty object keyed by component name.",
			"path": "schema/$defs",
		})
		return issues

	var defs: Dictionary = defs_v
	var def_names: Dictionary = {}
	for dn in defs:
		def_names[str(dn)] = true

	if spec.has("root") and typeof(spec["root"]) == TYPE_STRING and not (spec["root"] as String).is_empty():
		var root_s: String = spec["root"]
		if not def_names.has(root_s):
			issues.append({
				"code": "root-not-found",
				"message": 'Root component "%s" was not found in schema.$defs. Available components: %s.' % [
					root_s,
					", ".join(PackedStringArray(def_names.keys())),
				],
				"path": "root",
			})

	for name_k in defs:
		var def_name: String = str(name_k)
		var def_path: String = "$defs/%s" % def_name
		var def_v: Variant = defs[name_k]
		if typeof(def_v) != TYPE_DICTIONARY:
			issues.append({
				"code": "invalid-shape",
				"message": "%s must be an object component schema." % def_path,
				"path": def_path,
			})
			continue
		var def_d: Dictionary = def_v
		var props_v: Variant = def_d.get("properties", null)
		if def_d.has("properties") and typeof(props_v) != TYPE_DICTIONARY:
			issues.append({
				"code": "invalid-shape",
				"message": "%s/properties must be an object." % def_path,
				"path": "%s/properties" % def_path,
			})
		if def_d.has("required"):
			var req_v: Variant = def_d["required"]
			var bad_req: bool = typeof(req_v) != TYPE_ARRAY
			if not bad_req:
				for item in (req_v as Array):
					if typeof(item) != TYPE_STRING:
						bad_req = true
						break
			if bad_req:
				issues.append({
					"code": "invalid-required",
					"message": "%s/required must be an array of property names." % def_path,
					"path": "%s/required" % def_path,
				})
			else:
				var prop_keys: Dictionary = {}
				if typeof(props_v) == TYPE_DICTIONARY:
					for pk in (props_v as Dictionary):
						prop_keys[str(pk)] = true
				for rk in (req_v as Array):
					var rks: String = str(rk)
					if not prop_keys.has(rks):
						issues.append({
							"code": "invalid-required",
							"message": '%s lists required property "%s" that is not in properties.' % [def_path, rks],
							"path": "%s/required" % def_path,
						})
		_collect_ref_issues(props_v, "%s/properties" % def_path, def_names, issues)

	var groups_v: Variant = spec.get("componentGroups", [])
	if typeof(groups_v) == TYPE_ARRAY:
		for group_v in (groups_v as Array):
			if typeof(group_v) != TYPE_DICTIONARY:
				issues.append({
					"code": "invalid-shape",
					"message": "Each componentGroups entry must be {name: string, components: string[], notes?: string[]}.",
					"path": "componentGroups",
				})
				continue
			var gd: Dictionary = group_v
			if typeof(gd.get("name", null)) != TYPE_STRING or typeof(gd.get("components", null)) != TYPE_ARRAY:
				issues.append({
					"code": "invalid-shape",
					"message": "Each componentGroups entry must be {name: string, components: string[], notes?: string[]}.",
					"path": "componentGroups",
				})
				continue
			for comp_v in (gd["components"] as Array):
				if typeof(comp_v) != TYPE_STRING or not def_names.has(str(comp_v)):
					issues.append({
						"code": "unknown-group-component",
						"message": 'Component group "%s" references unknown component "%s".' % [str(gd["name"]), str(comp_v)],
						"path": "componentGroups",
					})

	return issues

static func _pick_cloud_prompt_options(options: Dictionary) -> Dictionary:
	var picked: Dictionary = {}
	if options.has("examples") and options["examples"] != null:
		picked["examples"] = options["examples"]
	if options.has("preamble") and options["preamble"] != null:
		picked["preamble"] = options["preamble"]
	var add_rules: Variant = options.get("additionalRules", options.get("additional_rules", null))
	if add_rules != null:
		picked["additionalRules"] = add_rules
	return picked

## Emit OpenUI Cloud / Gateway `]]>openui:config` JSON block (matching generateCloudConfig).
## Pass `null` or `{}` for `library_or_spec` to use Cloud's built-in chat library.
static func generate_cloud_config(
	library_or_spec: Variant = null,
	instructions: String = "",
	prompt_options: Dictionary = {}
) -> String:
	var spec: Dictionary = _to_spec_dict(library_or_spec)
	var config: Dictionary = {}

	if not spec.is_empty():
		var issues: Array = validate_chat_library(spec)
		if not issues.is_empty():
			var msgs: PackedStringArray = PackedStringArray()
			for iss in issues:
				msgs.append(str((iss as Dictionary).get("message", "")))
			push_error("[OpenUIPrompt.generate_cloud_config] Invalid library: %s" % " ".join(msgs))
			return ""
		var chat_library: Dictionary = spec.duplicate(true)
		chat_library.erase("components")
		config["chatLibrary"] = chat_library
		var picked: Dictionary = _pick_cloud_prompt_options(prompt_options)
		if not picked.is_empty():
			config["systemPromptOptions"] = picked
	else:
		config["libraryVersion"] = CLOUD_CHAT_LIBRARY_VERSION

	var block: String = "%s%s" % [CLOUD_CONFIG_MARKER, JSON.stringify(config, "", false)]
	if not instructions.is_empty():
		return "%s\n%s" % [block, instructions]
	return block
