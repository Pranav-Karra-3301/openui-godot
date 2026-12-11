class_name OpenUIBuiltins
extends RefCounted

## All 14 built-in @ functions, 5 built-in @ action steps, Action([...]),
## and reserved statement calls (Query, Mutation).

const ACTION_STEPS: Dictionary = {
	"Run": "run",
	"ToAssistant": "continue_conversation",
	"OpenUrl": "open_url",
	"Set": "set",
	"Reset": "reset",
}

const RESERVED_CALLS: Dictionary = {
	"Query": true,
	"Mutation": true,
}

const BUILTIN_FUNCTION_NAMES: Array = [
	"Count", "First", "Last", "Sum", "Avg", "Min", "Max",
	"Sort", "Filter", "Round", "Abs", "Floor", "Ceil", "Each",
]

const BUILTIN_STEP_NAMES: Array = [
	"Run", "ToAssistant", "OpenUrl", "Set", "Reset",
]

const ACTION_DEF_NAMES: Array = [
	"ActionExpression", "OpenUrl", "ToAssistant",
]

static var _builtin_call_defs: Dictionary = {}
static var _builtin_call_defs_init: bool = false

static func get_builtin_call_defs() -> Dictionary:
	if not _builtin_call_defs_init:
		_builtin_call_defs_init = true
		_builtin_call_defs = {
			"Count": { "kind": "function", "params": [{ "name": "array", "required": false }], "builtin": true, "lazy": false },
			"First": { "kind": "function", "params": [{ "name": "array", "required": false }], "builtin": true, "lazy": false },
			"Last": { "kind": "function", "params": [{ "name": "array", "required": false }], "builtin": true, "lazy": false },
			"Sum": { "kind": "function", "params": [{ "name": "numbers", "required": false }], "builtin": true, "lazy": false },
			"Avg": { "kind": "function", "params": [{ "name": "numbers", "required": false }], "builtin": true, "lazy": false },
			"Min": { "kind": "function", "params": [{ "name": "numbers", "required": false }], "builtin": true, "lazy": false },
			"Max": { "kind": "function", "params": [{ "name": "numbers", "required": false }], "builtin": true, "lazy": false },
			"Sort": {
				"kind": "function",
				"params": [
					{ "name": "array", "required": false },
					{ "name": "field", "required": false },
					{ "name": "direction", "required": false },
				],
				"builtin": true,
				"lazy": false,
			},
			"Filter": {
				"kind": "function",
				"params": [
					{ "name": "array", "required": false },
					{ "name": "field", "required": false },
					{ "name": "operator", "required": false },
					{ "name": "value", "required": false },
				],
				"builtin": true,
				"lazy": false,
			},
			"Round": {
				"kind": "function",
				"params": [
					{ "name": "number", "required": false },
					{ "name": "decimals", "required": false },
				],
				"builtin": true,
				"lazy": false,
			},
			"Abs": { "kind": "function", "params": [{ "name": "number", "required": false }], "builtin": true, "lazy": false },
			"Floor": { "kind": "function", "params": [{ "name": "number", "required": false }], "builtin": true, "lazy": false },
			"Ceil": { "kind": "function", "params": [{ "name": "number", "required": false }], "builtin": true, "lazy": false },
			"Each": {
				"kind": "function",
				"params": [
					{ "name": "array", "required": false },
					{ "name": "varName", "required": false },
					{ "name": "template", "required": false },
				],
				"builtin": true,
				"lazy": true,
			},
			"Run": { "kind": "action", "params": [{ "name": "ref", "required": false }], "builtin": true, "lazy": true },
			"ToAssistant": {
				"kind": "action",
				"params": [
					{ "name": "message", "required": false },
					{ "name": "context", "required": false },
				],
				"builtin": true,
				"lazy": false,
			},
			"OpenUrl": { "kind": "action", "params": [{ "name": "url", "required": false }], "builtin": true, "lazy": false },
			"Set": {
				"kind": "action",
				"params": [
					{ "name": "variable", "required": false },
					{ "name": "value", "required": false },
				],
				"builtin": true,
				"lazy": true,
			},
			"Reset": { "kind": "action", "params": [{ "name": "variable", "required": false }], "builtin": true, "lazy": true },
			"Action": { "kind": "action", "params": [{ "name": "steps", "required": true }], "builtin": true, "lazy": true },
		}
	return _builtin_call_defs

static func get_action_defs_schema() -> Dictionary:
	return {
		"ActionExpression": {
			"anyOf": [
				{
					"type": "object",
					"properties": {
						"type": { "type": "string", "const": "open_url" },
						"url": { "type": "string" },
					},
					"required": ["type", "url"],
				},
				{
					"type": "object",
					"properties": {
						"type": { "type": "string", "const": "continue_conversation" },
						"context": { "type": "string" },
					},
					"required": ["type"],
				},
				{
					"type": "object",
					"properties": {
						"type": { "type": "string" },
						"params": { "type": "object" },
					},
					"required": ["type"],
				},
			],
		},
		"OpenUrl": {
			"type": "object",
			"properties": {
				"type": { "type": "string", "const": "open_url" },
				"url": { "type": "string" },
			},
			"required": ["type", "url"],
		},
		"ToAssistant": {
			"type": "object",
			"properties": {
				"type": { "type": "string", "const": "continue_conversation" },
				"context": { "type": "string" },
			},
			"required": ["type"],
		},
	}

static func is_builtin(name: String) -> bool:
	return get_builtin_call_defs().has(name)

static func is_builtin_function(name: String) -> bool:
	var defs: Dictionary = get_builtin_call_defs()
	return defs.has(name) and defs[name]["kind"] == "function"

static func is_step(name: String, actions: Dictionary = {}) -> bool:
	var defs: Dictionary = get_builtin_call_defs()
	if defs.has(name) and defs[name]["kind"] == "action":
		return true
	return actions.has(name)

static func is_reserved_call(name: String) -> bool:
	return RESERVED_CALLS.has(name)

static func get_call_defs(compiled_schema: Dictionary) -> Dictionary:
	if compiled_schema.has("call_defs") and typeof(compiled_schema["call_defs"]) == TYPE_DICTIONARY:
		return compiled_schema["call_defs"]
	return get_builtin_call_defs()

static func name_args(args: Array, params: Array) -> Dictionary:
	var named: Dictionary = {}
	var limit: int = mini(params.size(), args.size())
	for i in range(limit):
		named[params[i]["name"]] = args[i]
	return named

# ─── Field resolver & numeric helpers ────────────────────────────────────────

static func resolve_field(obj: Variant, path: String) -> Variant:
	if path.is_empty() or obj == null:
		return OpenUISentinels.undefined()
	if not path.contains("."):
		return _get_prop(obj, path)
	var cur: Variant = obj
	for part in path.split("."):
		if cur == null or OpenUISentinels.is_undefined(cur):
			return OpenUISentinels.undefined()
		cur = _get_prop(cur, part)
	return cur

static func _get_prop(obj: Variant, key: String) -> Variant:
	var t: int = typeof(obj)
	if t == TYPE_DICTIONARY:
		var d: Dictionary = obj
		return d[key] if d.has(key) else OpenUISentinels.undefined()
	if t == TYPE_ARRAY:
		var arr: Array = obj
		if key == "length":
			return arr.size()
		if key.is_valid_int():
			var idx: int = key.to_int()
			if idx >= 0 and idx < arr.size() and str(idx) == key:
				return arr[idx]
		return OpenUISentinels.undefined()
	return OpenUISentinels.undefined()

static func _sum_of(arr: Array) -> float:
	var acc: float = 0.0
	for item in arr:
		acc += OpenUICoercion.to_number(item)
	return acc

static func _elementwise(value: Variant, fn: Callable, depth: int = 0) -> Variant:
	if depth > 64:
		return 0
	if typeof(value) == TYPE_ARRAY:
		var out: Array = []
		for item in (value as Array):
			out.append(_elementwise(item, fn, depth + 1))
		return out
	return OpenUICoercion.normalize_number(fn.call(OpenUICoercion.to_number(value)))

# ─── Eager built-in function execution ───────────────────────────────────────

static func eval_builtin_function(name: String, args: Dictionary) -> Variant:
	match name:
		"Count":
			var arr: Variant = args.get("array", null)
			return (arr as Array).size() if typeof(arr) == TYPE_ARRAY else 0

		"First":
			var arr: Variant = args.get("array", null)
			if typeof(arr) == TYPE_ARRAY and not (arr as Array).is_empty():
				var v: Variant = (arr as Array)[0]
				return null if v == null else v
			return null

		"Last":
			var arr: Variant = args.get("array", null)
			if typeof(arr) == TYPE_ARRAY and not (arr as Array).is_empty():
				var a: Array = arr
				var v: Variant = a[a.size() - 1]
				return null if v == null else v
			return null

		"Sum":
			var nums: Variant = args.get("numbers", null)
			if typeof(nums) != TYPE_ARRAY:
				return 0
			return OpenUICoercion.normalize_number(_sum_of(nums))

		"Avg":
			var nums: Variant = args.get("numbers", null)
			if typeof(nums) != TYPE_ARRAY or (nums as Array).is_empty():
				return 0
			var a: Array = nums
			return OpenUICoercion.normalize_number(_sum_of(a) / float(a.size()))

		"Min":
			var nums: Variant = args.get("numbers", null)
			if typeof(nums) != TYPE_ARRAY or (nums as Array).is_empty():
				return 0
			var a: Array = nums
			var best: float = OpenUICoercion.to_number(a[0])
			for i in range(1, a.size()):
				var v: float = OpenUICoercion.to_number(a[i])
				if v < best:
					best = v
			return OpenUICoercion.normalize_number(best)

		"Max":
			var nums: Variant = args.get("numbers", null)
			if typeof(nums) != TYPE_ARRAY or (nums as Array).is_empty():
				return 0
			var a: Array = nums
			var best: float = OpenUICoercion.to_number(a[0])
			for i in range(1, a.size()):
				var v: float = OpenUICoercion.to_number(a[i])
				if v > best:
					best = v
			return OpenUICoercion.normalize_number(best)

		"Sort":
			var arr: Variant = args.get("array", null)
			if typeof(arr) != TYPE_ARRAY:
				return arr
			var field: String = OpenUICoercion.to_js_string_or_empty(args.get("field", null))
			var desc: bool = OpenUICoercion.to_js_string_or_empty(args.get("direction", "asc")) == "desc"
			# Indexed wrapper guarantees stable sort (matching ES2019+ Array.prototype.sort)
			var indexed: Array = []
			var src: Array = arr
			for i in range(src.size()):
				indexed.append([src[i], i])
			indexed.sort_custom(func(pa: Array, pb: Array) -> bool:
				var a: Variant = pa[0]
				var b: Variant = pb[0]
				var av: Variant = resolve_field(a, field) if not field.is_empty() else a
				var bv: Variant = resolve_field(b, field) if not field.is_empty() else b
				var cmp: float = 0.0
				if OpenUICoercion.is_js_numeric(av) and OpenUICoercion.is_js_numeric(bv):
					cmp = OpenUICoercion.to_number(av) - OpenUICoercion.to_number(bv)
				else:
					cmp = float(OpenUICoercion.locale_compare(
						OpenUICoercion.to_js_string_or_empty(av),
						OpenUICoercion.to_js_string_or_empty(bv)
					))
				if desc:
					cmp = -cmp
				if cmp == 0.0:
					return int(pa[1]) < int(pb[1])
				return cmp < 0.0
			)
			var sorted: Array = []
			for pair in indexed:
				sorted.append(pair[0])
			return sorted

		"Filter":
			var arr: Variant = args.get("array", null)
			if typeof(arr) != TYPE_ARRAY:
				return []
			var field: String = OpenUICoercion.to_js_string_or_empty(args.get("field", null))
			var op_val: Variant = args.get("operator", null)
			var op: String = "==" if op_val == null else OpenUICoercion.to_js_string(op_val)
			var target: Variant = args.get("value", null)
			var out: Array = []
			for item in (arr as Array):
				var v: Variant = resolve_field(item, field) if not field.is_empty() else item
				var keep: bool = false
				match op:
					"==":
						keep = OpenUICoercion.loose_eq(v, target)
					"!=":
						keep = not OpenUICoercion.loose_eq(v, target)
					">":
						keep = OpenUICoercion.to_number(v) > OpenUICoercion.to_number(target)
					"<":
						keep = OpenUICoercion.to_number(v) < OpenUICoercion.to_number(target)
					">=":
						keep = OpenUICoercion.to_number(v) >= OpenUICoercion.to_number(target)
					"<=":
						keep = OpenUICoercion.to_number(v) <= OpenUICoercion.to_number(target)
					"contains":
						var hay: String = OpenUICoercion.to_js_string_or_empty(v)
						var needle: String = OpenUICoercion.to_js_string_or_empty(target)
						keep = needle.is_empty() or hay.contains(needle)
					_:
						keep = false
				if keep:
					out.append(item)
			return out

		"Round":
			var number_val: Variant = args.get("number", null)
			var dec_val: Variant = args.get("decimals", null)
			var d: float = OpenUICoercion.to_number(dec_val) if dec_val != null else 0.0
			var factor: float = pow(10.0, d)
			return _elementwise(number_val, func(n: float) -> float:
				if factor == 0.0:
					return 0.0
				return OpenUICoercion.js_round(n * factor) / factor
			)

		"Abs":
			return _elementwise(args.get("number", null), func(n: float) -> float: return absf(n))

		"Floor":
			return _elementwise(args.get("number", null), func(n: float) -> float: return floor(n))

		"Ceil":
			return _elementwise(args.get("number", null), func(n: float) -> float: return ceil(n))

		_:
			return null

## Build eager built-in ActionStep (`ToAssistant`, `OpenUrl`).
static func eval_builtin_step(name: String, args: Dictionary) -> OpenUITypes.ActionStep:
	match name:
		"ToAssistant":
			var step := OpenUITypes.ActionStep.new("continue_conversation")
			step.message = OpenUICoercion.to_js_string_or_empty(args.get("message", null))
			var ctx_val: Variant = args.get("context", null)
			if ctx_val != null and not OpenUISentinels.is_undefined(ctx_val):
				step.context = ctx_val
				step.has_context = true
			return step
		"OpenUrl":
			var step := OpenUITypes.ActionStep.new("open_url")
			step.url = OpenUICoercion.to_js_string_or_empty(args.get("url", null))
			return step
		_:
			return null
