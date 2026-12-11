class_name OpenUISchemaValidator
extends RefCounted

## Schema compilation (data $ref inlining, component/function/action param tables,
## reactive prop extraction) and recursive JSON Schema validation with copy-on-write
## pruning and streaming deferrals.
## Exact parity with lang-core parser/parser.ts (compileSchema) + parser/validation.ts.

static var _binding_sig_re: RegEx = null
static var _zod_anon_re: RegEx = null

static func _ensure_regexes() -> void:
	if _binding_sig_re == null:
		_binding_sig_re = RegEx.new()
		_binding_sig_re.compile("(\\w+)\\??:\\s*\\$binding<")
	if _zod_anon_re == null:
		_zod_anon_re = RegEx.new()
		_zod_anon_re.compile("^__schema\\d+$")

# ─── Schema compilation ──────────────────────────────────────────────────────

static func _inline_data_refs(node: Variant, defs: Dictionary, inlining: Dictionary) -> Variant:
	var t: int = typeof(node)
	if t == TYPE_DICTIONARY:
		var d: Dictionary = node
		if d.has("$ref") and typeof(d["$ref"]) == TYPE_STRING:
			var ref: String = d["$ref"]
			if not defs.has(ref) or inlining.has(ref):
				return node
			var next_inlining: Dictionary = inlining.duplicate()
			next_inlining[ref] = true
			var body: Variant = _inline_data_refs(defs[ref], defs, next_inlining)
			var merged: Dictionary = {}
			if typeof(body) == TYPE_DICTIONARY:
				for bk in (body as Dictionary):
					merged[bk] = (body as Dictionary)[bk]
			for k in d:
				if k != "$ref":
					merged[k] = _inline_data_refs(d[k], defs, inlining)
			return merged
		var copy: Dictionary = {}
		var changed: bool = false
		for k in d:
			var nv: Variant = _inline_data_refs(d[k], defs, inlining)
			copy[k] = nv
			if not is_same(nv, d[k]):
				changed = true
		return copy if changed else node
	if t == TYPE_ARRAY:
		var arr: Array = node
		var out: Array = []
		var changed: bool = false
		for item in arr:
			var nv: Variant = _inline_data_refs(item, defs, inlining)
			out.append(nv)
			if not is_same(nv, item):
				changed = true
		return out if changed else node
	return node

static func get_schema_default_value(property: Variant) -> Variant:
	if typeof(property) != TYPE_DICTIONARY:
		return OpenUISentinels.undefined()
	var d: Dictionary = property
	if d.has("default"):
		return d["default"]
	return OpenUISentinels.undefined()

static func _compile_params(def: Dictionary, defs: Dictionary) -> Array:
	var properties: Dictionary = def.get("properties", {}) if typeof(def.get("properties", null)) == TYPE_DICTIONARY else {}
	var req_arr: Array = def.get("required", []) if typeof(def.get("required", null)) == TYPE_ARRAY else []
	var req_set: Dictionary = {}
	for r in req_arr:
		req_set[str(r)] = true

	var params: Array = []
	for key in properties:
		var prop_schema: Variant = properties[key]
		var inlined: Variant = _inline_data_refs(prop_schema, defs, {}) if not defs.is_empty() else prop_schema
		params.append({
			"name": str(key),
			"required": req_set.has(str(key)),
			"default_value": get_schema_default_value(inlined),
			"schema": inlined,
		})
	return params

## Compile a LibrarySpec or LibraryJSONSchema Dictionary into a compiled_schema Dictionary.
static func compile_schema(spec_dict: Dictionary) -> Dictionary:
	_ensure_regexes()
	var schema: Dictionary = spec_dict
	var root_name: String = str(spec_dict.get("root", ""))
	var reactive_props: Dictionary = {}

	if spec_dict.has("schema") and typeof(spec_dict["schema"]) == TYPE_DICTIONARY:
		schema = spec_dict["schema"]

	# Extract $binding<...> reactive props from component signatures if present
	if spec_dict.has("components") and typeof(spec_dict["components"]) == TYPE_DICTIONARY:
		var spec_comps: Dictionary = spec_dict["components"]
		for comp_name in spec_comps:
			var entry: Variant = spec_comps[comp_name]
			if typeof(entry) == TYPE_DICTIONARY:
				var sig: String = str((entry as Dictionary).get("signature", ""))
				if sig.contains("$binding<"):
					var matches: Array = _binding_sig_re.search_all(sig)
					if not matches.is_empty():
						var rmap: Dictionary = reactive_props.get(str(comp_name), {})
						for m in matches:
							rmap[(m as RegExMatch).get_string(1)] = true
						reactive_props[str(comp_name)] = rmap

	# Also accept explicit reactive_props dictionary if provided
	if spec_dict.has("reactive_props") and typeof(spec_dict["reactive_props"]) == TYPE_DICTIONARY:
		var rp: Dictionary = spec_dict["reactive_props"]
		for comp_name in rp:
			var rmap: Dictionary = reactive_props.get(str(comp_name), {})
			var src_map: Variant = rp[comp_name]
			if typeof(src_map) == TYPE_DICTIONARY:
				for pk in (src_map as Dictionary):
					if (src_map as Dictionary)[pk]:
						rmap[str(pk)] = true
			elif typeof(src_map) == TYPE_ARRAY:
				for pk in (src_map as Array):
					rmap[str(pk)] = true
			reactive_props[str(comp_name)] = rmap

	var has_components: bool = schema.has("properties") and typeof(schema["properties"]) == TYPE_DICTIONARY
	var component_set: Dictionary = {}
	if has_components:
		for k in (schema["properties"] as Dictionary):
			component_set[str(k)] = true

	var action_names: Dictionary = {}
	for an in OpenUIBuiltins.ACTION_DEF_NAMES:
		action_names[an] = true
	if schema.has("actions") and typeof(schema["actions"]) == TYPE_DICTIONARY:
		for an in (schema["actions"] as Dictionary):
			action_names[str(an)] = true

	var raw_defs: Dictionary = schema.get("$defs", {}) if typeof(schema.get("$defs", null)) == TYPE_DICTIONARY else {}
	var data_defs: Dictionary = {}
	for def_name in raw_defs:
		var dn: String = str(def_name)
		if _zod_anon_re.search(dn) != null:
			continue
		var is_data: bool = (not component_set.has(dn)) if has_components else action_names.has(dn)
		if is_data:
			data_defs["#/$defs/" + dn] = raw_defs[def_name]

	var compiled_components: Dictionary = {}
	for def_name in raw_defs:
		var dn: String = str(def_name)
		var skip: bool = (not component_set.has(dn)) if has_components else data_defs.has("#/$defs/" + dn)
		if skip:
			continue
		var def_body: Variant = raw_defs[def_name]
		if typeof(def_body) == TYPE_DICTIONARY:
			var def_d: Dictionary = def_body
			compiled_components[dn] = { "params": _compile_params(def_d, data_defs) }
			# Check x-openui-reactive marker on properties
			if def_d.has("properties") and typeof(def_d["properties"]) == TYPE_DICTIONARY:
				var props_d: Dictionary = def_d["properties"]
				for pk in props_d:
					var pv: Variant = props_d[pk]
					if typeof(pv) == TYPE_DICTIONARY and (pv as Dictionary).get("x-openui-reactive", false):
						var rmap: Dictionary = reactive_props.get(dn, {})
						rmap[str(pk)] = true
						reactive_props[dn] = rmap

	var call_defs: Dictionary = OpenUIBuiltins.get_builtin_call_defs().duplicate(true)
	var compiled_functions: Dictionary = {}
	if schema.has("functions") and typeof(schema["functions"]) == TYPE_DICTIONARY:
		var fns: Dictionary = schema["functions"]
		for fn_name in fns:
			var fn_entry: Variant = fns[fn_name]
			if typeof(fn_entry) != TYPE_DICTIONARY:
				continue
			var fd: Dictionary = fn_entry
			var p_schema: Dictionary = fd.get("params", {}) if typeof(fd.get("params", null)) == TYPE_DICTIONARY else {}
			var inlined_p: Variant = _inline_data_refs(p_schema, data_defs, {}) if not data_defs.is_empty() else p_schema
			var inlined_r: Variant = null
			if fd.has("returns") and fd["returns"] != null:
				inlined_r = _inline_data_refs(fd["returns"], data_defs, {}) if not data_defs.is_empty() else fd["returns"]
			call_defs[str(fn_name)] = {
				"kind": "function",
				"params": _compile_params(inlined_p if typeof(inlined_p) == TYPE_DICTIONARY else {}, data_defs),
				"builtin": false,
				"lazy": false,
			}
			var fn_compiled: Dictionary = {
				"description": str(fd.get("description", "")),
				"params": inlined_p,
			}
			if inlined_r != null:
				fn_compiled["returns"] = inlined_r
			compiled_functions[str(fn_name)] = fn_compiled

	var compiled_actions: Dictionary = {}
	if schema.has("actions") and typeof(schema["actions"]) == TYPE_DICTIONARY:
		var acts: Dictionary = schema["actions"]
		for act_name in acts:
			var act_entry: Variant = acts[act_name]
			if typeof(act_entry) != TYPE_DICTIONARY:
				continue
			var ad: Dictionary = act_entry
			var p_schema: Dictionary = ad.get("params", {}) if typeof(ad.get("params", null)) == TYPE_DICTIONARY else {}
			var inlined_p: Variant = _inline_data_refs(p_schema, data_defs, {}) if not data_defs.is_empty() else p_schema
			call_defs[str(act_name)] = {
				"kind": "action",
				"params": _compile_params(inlined_p if typeof(inlined_p) == TYPE_DICTIONARY else {}, data_defs),
				"builtin": false,
				"lazy": false,
			}
			compiled_actions[str(act_name)] = {
				"description": str(ad.get("description", "")),
				"params": inlined_p,
			}

	return {
		"root": root_name,
		"components": compiled_components,
		"call_defs": call_defs,
		"functions": compiled_functions,
		"actions": compiled_actions,
		"reactive_props": reactive_props,
		"raw_schema": schema,
	}

# ─── Introspection & error formatting ────────────────────────────────────────

static func _js_type(value: Variant) -> String:
	var t: int = typeof(value)
	match t:
		TYPE_NIL:
			return "object"
		TYPE_BOOL:
			return "boolean"
		TYPE_INT, TYPE_FLOAT:
			return "number"
		TYPE_STRING:
			return "string"
		TYPE_ARRAY:
			return "array"
		_:
			return "object"

static func _js_scalar_typeof(value: Variant) -> String:
	var t: int = typeof(value)
	match t:
		TYPE_STRING:
			return "string"
		TYPE_INT, TYPE_FLOAT:
			return "number"
		TYPE_BOOL:
			return "boolean"
		_:
			return ""

static func _ref_name(s: Variant) -> String:
	if typeof(s) != TYPE_DICTIONARY:
		return ""
	var d: Dictionary = s
	if d.has("$ref") and typeof(d["$ref"]) == TYPE_STRING:
		var ref: String = d["$ref"]
		var slash: int = ref.rfind("/")
		return ref.substr(slash + 1) if slash != -1 else ref
	return ""

static func _is_composite_schema(s: Dictionary) -> bool:
	return s.has("$ref") or s.has("anyOf") or s.has("oneOf") or s.has("allOf")

static func get_scalar_type_info(s: Dictionary) -> Dictionary:
	if s.has("enum") and typeof(s["enum"]) == TYPE_ARRAY:
		return { "enum_values": s["enum"] }
	if s.has("const"):
		return { "enum_values": [s["const"]] }
	var t: Variant = s.get("type", null)
	if typeof(t) == TYPE_STRING:
		match t:
			"string":
				return { "expected_type": "string" }
			"number", "integer":
				return { "expected_type": "number" }
			"boolean":
				return { "expected_type": "boolean" }
	return {}

static func get_type_from_schema(property: Variant) -> String:
	if typeof(property) != TYPE_DICTIONARY:
		return ""
	var p: Dictionary = property
	var rname: String = _ref_name(p)
	if not rname.is_empty():
		return rname
	var leaf: Dictionary = get_scalar_type_info(p)
	if leaf.has("enum_values"):
		var parts: PackedStringArray = PackedStringArray()
		for v in (leaf["enum_values"] as Array):
			parts.append(OpenUICoercion.stable_stringify(v))
		return "|".join(parts)
	if leaf.has("expected_type"):
		return str(leaf["expected_type"])
	if typeof(p.get("type", null)) == TYPE_STRING:
		return str(p["type"])
	return ""

static func build_params_signature(component: String, params: Array) -> String:
	var rendered: PackedStringArray = PackedStringArray()
	for p in params:
		var t_str: String = get_type_from_schema(p.get("schema", null))
		var marked: String = ("%s*" % p["name"]) if p.get("required", false) else str(p["name"])
		rendered.append(("%s: %s" % [marked, t_str]) if not t_str.is_empty() else marked)
	return "%s(%s)" % [component, ", ".join(rendered)]

static func _enum_contains(enum_values: Array, value: Variant) -> bool:
	for ev in enum_values:
		if OpenUICoercion.deep_equal(ev, value):
			return true
	return false

static func _check_type_mismatch(value: Variant, info: Dictionary) -> Variant:
	var actual_scalar: String = _js_scalar_typeof(value)
	if info.has("enum_values"):
		if actual_scalar.is_empty():
			return null
		var evals: Array = info["enum_values"]
		if _enum_contains(evals, value):
			return null
		var parts: PackedStringArray = PackedStringArray()
		for ev in evals:
			parts.append(OpenUICoercion.stable_stringify(ev))
		return {
			"expected": "one of [%s]" % ", ".join(parts),
			"actual": OpenUICoercion.stable_stringify(value),
		}
	if info.has("expected_type"):
		var expected: String = str(info["expected_type"])
		if expected != actual_scalar:
			return {
				"expected": expected,
				"actual": _js_type(value),
			}
	return null

static func _validation_message(component: String, path: String, issue: Dictionary) -> String:
	var code: String = str(issue.get("code", ""))
	match code:
		"type-mismatch":
			return 'field "%s" expects %s but got %s' % [path, str(issue.get("expected", "")), str(issue.get("actual", ""))]
		"missing-required":
			var sig: String = str(issue.get("signature", ""))
			return 'missing required field "%s"%s' % [path, (" — signature: " + sig) if not sig.is_empty() else ""]
		"null-required":
			var sig: String = str(issue.get("signature", ""))
			return 'required field "%s" cannot be null%s' % [path, (" — signature: " + sig) if not sig.is_empty() else ""]
		"unknown-component":
			var avail: Array = issue.get("available", [])
			var suffix: String = (". Available components: " + ", ".join(PackedStringArray(avail))) if not avail.is_empty() else ""
			return 'Unknown component "%s" — not found in catalog or builtins%s' % [component, suffix]
		"inline-reserved":
			return "%s() must be declared as a top-level statement, not used inline as a value" % component
		"excess-args":
			var decl: int = int(issue.get("declared", 0))
			var got: int = int(issue.get("got", 0))
			return "%s takes %d arg(s), got %d (%d excess dropped)" % [component, decl, got, got - decl]
		"unknown-function":
			return 'Unknown function "@%s": not a built-in or action step. The call evaluates to null' % component
		"query-cycle":
			var cyc: Array = issue.get("cycle", [])
			return "Queries %s read each other's results, so none of them can run first. They do not run" % ", ".join(PackedStringArray(cyc))
		"no-root":
			var reason: String = str(issue.get("reason", "missing"))
			if reason == "not-component":
				return "root does not evaluate to a component"
			if reason == "fallback":
				return "No root statement. Rendering the first statement that calls the root component %s" % component
			return ("No root statement, and no statement calls the root component %s" % component) if not component.is_empty() else "No root statement"
		_:
			return code

static func push_validation_issue(ctx: Dictionary, component: String, path: String, issue: Dictionary) -> void:
	var code: String = str(issue.get("code", ""))
	var sev: String = "warning" if (code == "no-root" and str(issue.get("reason", "")) == "fallback") else ""
	var err := OpenUITypes.OpenUIError.new(
		"parser",
		code,
		_validation_message(component, path, issue),
		str(ctx.get("current_statement_id", "")),
		component,
		path,
		"",
		"",
		sev
	)
	(ctx["errors"] as Array).append(err)

# ─── Edge rule & recursive validation ────────────────────────────────────────

static func resolve_invalid_value(required: bool, default_value: Variant) -> Variant:
	if not OpenUISentinels.is_undefined(default_value):
		return default_value
	return OpenUISentinels.invalid() if required else OpenUISentinels.undefined()

static func _validate_element_position(
	element: OpenUITypes.ElementNode,
	s: Dictionary,
	component: String,
	path: String,
	ctx: Dictionary
) -> bool:
	if _is_composite_schema(s):
		return false
	if typeof(s.get("type", null)) == TYPE_STRING or (s.has("enum") and typeof(s["enum"]) == TYPE_ARRAY) or s.has("const"):
		var expected: String = str(s["type"]) if typeof(s.get("type", null)) == TYPE_STRING else "a literal value"
		push_validation_issue(ctx, component, path, {
			"code": "type-mismatch",
			"expected": expected,
			"actual": 'component "%s"' % element.type_name,
		})
		return true
	return false

static func _slot_ref_names(s: Dictionary) -> Array:
	var options: Array = []
	if s.has("anyOf") and typeof(s["anyOf"]) == TYPE_ARRAY:
		options = s["anyOf"]
	elif s.has("oneOf") and typeof(s["oneOf"]) == TYPE_ARRAY:
		options = s["oneOf"]
	else:
		options = [s]
	var out: Array = []
	for opt in options:
		out.append(_ref_name(opt))
	return out

static func _is_only_component_slot(s: Dictionary, ctx: Dictionary) -> bool:
	var compiled: Dictionary = ctx.get("compiled_schema", {})
	var comps: Dictionary = compiled.get("components", {})
	if comps.is_empty():
		return false
	var names: Array = _slot_ref_names(s)
	if names.is_empty():
		return false
	for n in names:
		var ns: String = str(n)
		if ns.is_empty() or not comps.has(ns):
			return false
	return true

static func _validate_object_value(
	value: Variant,
	s: Dictionary,
	component: String,
	path: String,
	ctx: Dictionary,
	depth: int
) -> Variant:
	if typeof(value) != TYPE_DICTIONARY:
		push_validation_issue(ctx, component, path, {
			"code": "type-mismatch",
			"expected": "object",
			"actual": _js_type(value),
		})
		return OpenUISentinels.invalid()

	var obj: Dictionary = value
	var out: Variant = null
	var props: Dictionary = s.get("properties", {}) if typeof(s.get("properties", null)) == TYPE_DICTIONARY else {}
	var required: Array = s.get("required", []) if typeof(s.get("required", null)) == TYPE_ARRAY else []
	var req_set: Dictionary = {}
	for r in required:
		req_set[str(r)] = true

	var invalid: bool = false
	var partial: bool = bool(ctx.get("partial", false))
	if not partial:
		for rk in required:
			var key: String = str(rk)
			var present: bool = obj.has(key)
			if not present or obj[key] == null:
				var fallback: Variant = get_schema_default_value(props.get(key, null))
				if not OpenUISentinels.is_undefined(fallback):
					if out == null:
						out = obj.duplicate()
					(out as Dictionary)[key] = fallback
					continue
				push_validation_issue(ctx, component, "%s/%s" % [path, key], {
					"code": "null-required" if present else "missing-required",
				})
				invalid = true

	for pk in props:
		var key: String = str(pk)
		if not obj.has(key):
			continue
		var sub: Variant = props[pk]
		var next: Variant = validate_schema_value(obj[key], sub, component, "%s/%s" % [path, key], ctx, depth + 1)
		if OpenUISentinels.is_invalid(next):
			next = resolve_invalid_value(req_set.has(key), get_schema_default_value(sub))
			if OpenUISentinels.is_invalid(next):
				invalid = true
				continue
		if is_same(next, obj[key]) and typeof(next) == typeof(obj[key]):
			continue
		if out == null:
			out = obj.duplicate()
		if OpenUISentinels.is_undefined(next):
			(out as Dictionary).erase(key)
		else:
			(out as Dictionary)[key] = next

	if invalid:
		return OpenUISentinels.invalid()
	return out if out != null else obj

static func _validate_array_value(
	value: Variant,
	s: Dictionary,
	component: String,
	path: String,
	ctx: Dictionary,
	depth: int
) -> Variant:
	if typeof(value) != TYPE_ARRAY:
		push_validation_issue(ctx, component, path, {
			"code": "type-mismatch",
			"expected": "array",
			"actual": _js_type(value),
		})
		return OpenUISentinels.invalid()

	var arr: Array = value
	var items: Variant = s.get("items", null)
	if typeof(items) != TYPE_DICTIONARY:
		return arr

	var out: Variant = null
	for i in range(arr.size()):
		var elem: Variant = arr[i]
		var next: Variant = validate_schema_value(elem, items, component, "%s/%d" % [path, i], ctx, depth + 1)
		var changed: bool = OpenUISentinels.is_invalid(next) or not (is_same(next, elem) and typeof(next) == typeof(elem))
		if changed and out == null:
			out = arr.slice(0, i)
		if out != null and not OpenUISentinels.is_invalid(next):
			(out as Array).append(next)

	return out if out != null else arr

static func _validate_leaf_value(
	value: Variant,
	s: Dictionary,
	component: String,
	path: String,
	ctx: Dictionary
) -> bool:
	var leaf: Dictionary = get_scalar_type_info(s)
	if not leaf.has("expected_type") and not leaf.has("enum_values"):
		return false
	if leaf.has("enum_values") and bool(ctx.get("partial", false)):
		return false
	var mismatch: Variant = _check_type_mismatch(value, leaf)
	if mismatch != null:
		var mm: Dictionary = mismatch
		push_validation_issue(ctx, component, path, {
			"code": "type-mismatch",
			"expected": mm["expected"],
			"actual": mm["actual"],
		})
		return true
	return false

## Recursively validate a materialized value against a JSON Schema fragment.
## Never mutates input; returns original value, cleaned copy, or OpenUISentinels.INVALID.
static func validate_schema_value(
	value: Variant,
	schema: Variant,
	component: String,
	path: String,
	ctx: Dictionary,
	depth: int = 0
) -> Variant:
	if depth > 128 or typeof(schema) != TYPE_DICTIONARY:
		return value
	if value == null or OpenUISentinels.is_undefined(value):
		return value
	if OpenUITypes.is_ast_node(value):
		return value

	var s: Dictionary = schema
	if OpenUITypes.is_element_node(value):
		return OpenUISentinels.invalid() if _validate_element_position(value, s, component, path, ctx) else value

	if _is_composite_schema(s):
		if not _is_only_component_slot(s, ctx):
			return value
		var names: Array = _slot_ref_names(s)
		var actual_str: String = "array" if typeof(value) == TYPE_ARRAY else ("plain object" if typeof(value) == TYPE_DICTIONARY else _js_type(value))
		push_validation_issue(ctx, component, path, {
			"code": "type-mismatch",
			"expected": " | ".join(PackedStringArray(names)),
			"actual": actual_str,
		})
		return OpenUISentinels.invalid()

	var stype: Variant = s.get("type", null)
	if typeof(stype) == TYPE_STRING:
		if stype == "object":
			return _validate_object_value(value, s, component, path, ctx, depth)
		if stype == "array":
			return _validate_array_value(value, s, component, path, ctx, depth)

	return OpenUISentinels.invalid() if _validate_leaf_value(value, s, component, path, ctx) else value
