class_name OpenUILibrary
extends RefCounted

## Component, function, action, and tool library registry with fluent prop schema
## builders, JSON Schema 2020-12 export (`to_spec` / `to_spec_json`), `from_spec`,
## `extend`, and compiled schema caching (`compile`).

var id: String = ""
var version: String = "1.0.0"
var root: String = ""

var _components: Dictionary = {} # name -> { description, props, required, factory, scene, raw_schema, signature }
var _functions: Dictionary = {}  # name -> { description, params, returns, fn, raw_params, raw_returns }
var _actions: Dictionary = {}    # name -> { description, params, raw_params }
var _tools: Dictionary = {}      # name -> { description, input_schema, output_schema, annotations }
var _groups: Array = []          # Array of { name, components, notes }
var _raw_spec_override: Dictionary = {}
var _compiled_cache: Dictionary = {}
var _dirty: bool = true

func _init(p_root: String = "", p_id: String = "", p_version: String = "1.0.0") -> void:
	root = p_root
	id = p_id
	version = p_version

# ─── Fluent Prop Schema Builders ─────────────────────────────────────────────

static func _apply_common_opts(schema: Dictionary, opts: Dictionary) -> Dictionary:
	if opts.has("optional") and bool(opts["optional"]):
		schema["_optional"] = true
	if opts.has("required") and not bool(opts["required"]):
		schema["_optional"] = true
	if opts.has("default"):
		schema["default"] = opts["default"]
		schema["_optional"] = true
	if opts.has("description") and not str(opts["description"]).is_empty():
		schema["description"] = str(opts["description"])
	return schema

static func prop_string(opts: Dictionary = {}) -> Dictionary:
	return _apply_common_opts({ "type": "string" }, opts)

static func prop_number(opts: Dictionary = {}) -> Dictionary:
	return _apply_common_opts({ "type": "number" }, opts)

static func prop_integer(opts: Dictionary = {}) -> Dictionary:
	return _apply_common_opts({ "type": "integer" }, opts)

static func prop_boolean(opts: Dictionary = {}) -> Dictionary:
	return _apply_common_opts({ "type": "boolean" }, opts)

static func prop_enum(values: Array, opts: Dictionary = {}) -> Dictionary:
	var s: Dictionary = { "type": "string", "enum": values.duplicate() }
	if not values.is_empty():
		var first_t: int = typeof(values[0])
		if first_t == TYPE_INT or first_t == TYPE_FLOAT:
			s["type"] = "number"
		elif first_t == TYPE_BOOL:
			s["type"] = "boolean"
	return _apply_common_opts(s, opts)

static func prop_array(items_schema: Variant = null, opts: Dictionary = {}) -> Dictionary:
	var s: Dictionary = { "type": "array" }
	if typeof(items_schema) == TYPE_DICTIONARY and not (items_schema as Dictionary).is_empty():
		s["items"] = (items_schema as Dictionary).duplicate(true)
	return _apply_common_opts(s, opts)

static func prop_object(properties: Dictionary = {}, required_keys: Array = [], opts: Dictionary = {}) -> Dictionary:
	var s: Dictionary = { "type": "object" }
	if not properties.is_empty():
		var props_out: Dictionary = {}
		var req_out: Array = required_keys.duplicate()
		for k in properties:
			var p: Dictionary = (properties[k] as Dictionary).duplicate(true)
			var is_opt: bool = bool(p.get("_optional", false))
			props_out[str(k)] = p
			if required_keys.is_empty() and not is_opt:
				req_out.append(str(k))
		s["properties"] = props_out
		if not req_out.is_empty():
			s["required"] = req_out
	return _apply_common_opts(s, opts)

static func prop_any(opts: Dictionary = {}) -> Dictionary:
	return _apply_common_opts({}, opts)

static func prop_component(component_name: String, opts: Dictionary = {}) -> Dictionary:
	return _apply_common_opts({ "$ref": "#/$defs/%s" % component_name }, opts)

static func prop_union(options: Array, opts: Dictionary = {}) -> Dictionary:
	return _apply_common_opts({ "anyOf": options.duplicate(true) }, opts)

static func prop_children(allowed_components: Array = [], opts: Dictionary = {}) -> Dictionary:
	var s: Dictionary = {
		"type": "array",
		"_children_allowed": allowed_components.duplicate(),
	}
	var excl: Variant = opts.get("exclude", [])
	if typeof(excl) == TYPE_ARRAY and not (excl as Array).is_empty():
		s["_children_exclude"] = (excl as Array).duplicate()
	return _apply_common_opts(s, opts)

static func prop_action(opts: Dictionary = {}) -> Dictionary:
	return _apply_common_opts({ "$ref": "#/$defs/ActionExpression", "_action_ref": "ActionExpression" }, opts)

static func prop_action_union(action_names: Array, opts: Dictionary = {}) -> Dictionary:
	var any_of: Array = []
	for an in action_names:
		any_of.append({ "$ref": "#/$defs/%s" % str(an), "_action_name": str(an) })
	return _apply_common_opts({ "anyOf": any_of, "_action_union": action_names.duplicate() }, opts)

static func prop_reactive(inner_schema: Dictionary, opts: Dictionary = {}) -> Dictionary:
	var s: Dictionary = inner_schema.duplicate(true)
	s["_reactive"] = true
	return _apply_common_opts(s, opts)

# ─── Registration API ────────────────────────────────────────────────────────

func define_component(comp_name: String, config: Dictionary) -> OpenUILibrary:
	_dirty = true
	_raw_spec_override.clear()
	_components[comp_name] = {
		"description": str(config.get("description", "")),
		"props": (config.get("props", {}) as Dictionary).duplicate(true),
		"required": (config.get("required", []) as Array).duplicate(),
		"factory": config.get("factory", null),
		"scene": config.get("scene", null),
		"signature": str(config.get("signature", "")),
	}
	return self

func register_scene(comp_name: String, packed_scene: PackedScene, config: Dictionary = {}) -> OpenUILibrary:
	var merged: Dictionary = config.duplicate(true)
	merged["scene"] = packed_scene
	if _components.has(comp_name):
		var existing: Dictionary = _components[comp_name]
		if not merged.has("props"):
			merged["props"] = existing["props"]
		if not merged.has("description"):
			merged["description"] = existing["description"]
		if not merged.has("required"):
			merged["required"] = existing["required"]
	return define_component(comp_name, merged)

func define_function(fn_name: String, config: Dictionary) -> OpenUILibrary:
	_dirty = true
	_raw_spec_override.clear()
	_functions[fn_name] = {
		"description": str(config.get("description", "")),
		"params": (config.get("params", {}) as Dictionary).duplicate(true),
		"returns": config.get("returns", null),
		"fn": config.get("fn", null),
	}
	return self

func define_action(act_name: String, config: Dictionary) -> OpenUILibrary:
	_dirty = true
	_raw_spec_override.clear()
	_actions[act_name] = {
		"description": str(config.get("description", "")),
		"params": (config.get("params", {}) as Dictionary).duplicate(true),
	}
	return self

func define_tool(tool_name: String, config: Dictionary) -> OpenUILibrary:
	_dirty = true
	_tools[tool_name] = {
		"name": tool_name,
		"description": str(config.get("description", "")),
		"inputSchema": config.get("input_schema", config.get("inputSchema", {})),
		"outputSchema": config.get("output_schema", config.get("outputSchema", {})),
		"annotations": config.get("annotations", {}),
	}
	return self

func add_group(group_name: String, components: Array, notes: Variant = "") -> OpenUILibrary:
	_dirty = true
	var notes_arr: Array = []
	if typeof(notes) == TYPE_ARRAY:
		notes_arr = (notes as Array).duplicate()
	elif typeof(notes) == TYPE_STRING and not (notes as String).is_empty():
		notes_arr = [notes]
	_groups.append({
		"name": group_name,
		"components": components.duplicate(),
		"notes": notes_arr,
	})
	return self

func extend(patch: Variant) -> OpenUILibrary:
	var derived := OpenUILibrary.new(root, id, version)
	for cn in _components:
		derived._components[cn] = (_components[cn] as Dictionary).duplicate(true)
	for fn in _functions:
		derived._functions[fn] = (_functions[fn] as Dictionary).duplicate(true)
	for an in _actions:
		derived._actions[an] = (_actions[an] as Dictionary).duplicate(true)
	for tn in _tools:
		derived._tools[tn] = (_tools[tn] as Dictionary).duplicate(true)
	derived._groups = _groups.duplicate(true)

	if patch is OpenUILibrary:
		var other: OpenUILibrary = patch
		if not other.root.is_empty():
			derived.root = other.root
		if not other.id.is_empty():
			derived.id = other.id
		for cn in other._components:
			derived._components[cn] = (other._components[cn] as Dictionary).duplicate(true)
		for fn in other._functions:
			derived._functions[fn] = (other._functions[fn] as Dictionary).duplicate(true)
		for an in other._actions:
			derived._actions[an] = (other._actions[an] as Dictionary).duplicate(true)
		for tn in other._tools:
			derived._tools[tn] = (other._tools[tn] as Dictionary).duplicate(true)
		for g in other._groups:
			derived._groups.append((g as Dictionary).duplicate(true))
		return derived

	if typeof(patch) == TYPE_DICTIONARY:
		var d: Dictionary = patch
		if d.has("root"):
			derived.root = str(d["root"])
		if d.has("id"):
			derived.id = str(d["id"])
		if d.has("components") and typeof(d["components"]) == TYPE_DICTIONARY:
			var c_ext: Dictionary = d["components"]
			for rm in c_ext.get("remove", []):
				derived._components.erase(str(rm))
			for entry in c_ext.get("add", []):
				if typeof(entry) == TYPE_DICTIONARY:
					var ed: Dictionary = entry
					if ed.has("name"):
						derived.define_component(str(ed["name"]), ed)
			for entry in c_ext.get("override", []):
				if typeof(entry) == TYPE_DICTIONARY:
					var ed: Dictionary = entry
					if ed.has("name"):
						derived.define_component(str(ed["name"]), ed)
		if d.has("functions") and typeof(d["functions"]) == TYPE_DICTIONARY:
			for entry in (d["functions"] as Dictionary).get("add", []):
				if typeof(entry) == TYPE_DICTIONARY and (entry as Dictionary).has("name"):
					derived.define_function(str((entry as Dictionary)["name"]), entry)
		if d.has("actions") and typeof(d["actions"]) == TYPE_DICTIONARY:
			for entry in (d["actions"] as Dictionary).get("add", []):
				if typeof(entry) == TYPE_DICTIONARY and (entry as Dictionary).has("name"):
					derived.define_action(str((entry as Dictionary)["name"]), entry)

	return derived

# ─── Renderer Lookup ─────────────────────────────────────────────────────────

func set_component_factory(comp_name: String, factory: Variant) -> OpenUILibrary:
	if _components.has(comp_name):
		if factory is PackedScene:
			(_components[comp_name] as Dictionary)["scene"] = factory
		else:
			(_components[comp_name] as Dictionary)["factory"] = factory
	return self

func set_function_impl(fn_name: String, fn_callable: Callable) -> OpenUILibrary:
	if _functions.has(fn_name):
		(_functions[fn_name] as Dictionary)["fn"] = fn_callable
	return self

func get_component_factory(comp_name: String) -> Variant:
	if not _components.has(comp_name):
		return null
	var entry: Dictionary = _components[comp_name]
	if entry.get("factory", null) is Callable and (entry["factory"] as Callable).is_valid():
		return entry["factory"]
	if entry.get("scene", null) is PackedScene:
		return entry["scene"]
	return null

func get_custom_functions() -> Dictionary:
	var out: Dictionary = {}
	for fn_name in _functions:
		var entry: Dictionary = _functions[fn_name]
		if entry.get("fn", null) is Callable and (entry["fn"] as Callable).is_valid():
			out[fn_name] = entry["fn"]
	return out

func get_component_names() -> Array:
	return _components.keys()

# ─── JSON Schema 2020-12 & Signature Export ──────────────────────────────────

static func _resolve_children_names(d: Dictionary, all_comp_names: Array) -> Array:
	var allowed: Array = d.get("_children_allowed", [])
	if not allowed.is_empty():
		return allowed
	var excl: Variant = d.get("_children_exclude", [])
	if typeof(excl) == TYPE_ARRAY and not (excl as Array).is_empty():
		var excl_set: Dictionary = {}
		for ex in (excl as Array):
			excl_set[str(ex)] = true
		var out_names: Array = []
		for cn in all_comp_names:
			if not excl_set.has(str(cn)):
				out_names.append(cn)
		return out_names
	return all_comp_names

func _clean_schema(node: Variant, all_comp_names: Array, used_action_defs: Dictionary) -> Variant:
	if typeof(node) == TYPE_ARRAY:
		var out: Array = []
		for item in (node as Array):
			out.append(_clean_schema(item, all_comp_names, used_action_defs))
		return out
	if typeof(node) != TYPE_DICTIONARY:
		return node

	var d: Dictionary = node
	# Expand _children_allowed (and optional _children_exclude) into standard JSON Schema array of component $refs
	if d.has("_children_allowed"):
		var names: Array = _resolve_children_names(d, all_comp_names)
		var out_c: Dictionary = { "type": "array" }
		if names.size() == 1:
			out_c["items"] = { "$ref": "#/$defs/%s" % str(names[0]) }
		elif names.size() > 1:
			var refs: Array = []
			for n in names:
				refs.append({ "$ref": "#/$defs/%s" % str(n) })
			out_c["items"] = { "anyOf": refs }
		if d.has("description"):
			out_c["description"] = d["description"]
		if d.has("default"):
			out_c["default"] = d["default"]
		return out_c

	if d.has("_action_ref"):
		used_action_defs[str(d["_action_ref"])] = true
	if d.has("_action_union"):
		for an in (d["_action_union"] as Array):
			used_action_defs[str(an)] = true
	if d.has("$ref") and typeof(d["$ref"]) == TYPE_STRING:
		var rname: String = str(d["$ref"]).split("/")[-1]
		if rname in OpenUIBuiltins.ACTION_DEF_NAMES or _actions.has(rname):
			used_action_defs[rname] = true

	var clean: Dictionary = {}
	for k in d:
		var ks: String = str(k)
		if ks.begins_with("_"):
			continue
		clean[ks] = _clean_schema(d[k], all_comp_names, used_action_defs)
	return clean

func _schema_to_sig_type(schema: Variant, all_comp_names: Array = []) -> String:
	if typeof(schema) != TYPE_DICTIONARY:
		return "any"
	var d: Dictionary = schema
	var is_reactive: bool = bool(d.get("_reactive", false))
	var base: String = _schema_to_base_sig(d, all_comp_names)
	return ("$binding<%s>" % base) if is_reactive else base

func _schema_to_base_sig(d: Dictionary, all_comp_names: Array = []) -> String:
	if d.has("_action_ref"):
		return str(d["_action_ref"])
	if d.has("_action_union"):
		var parts: PackedStringArray = PackedStringArray()
		for an in (d["_action_union"] as Array):
			parts.append("@%s" % str(an))
		return " | ".join(parts)
	if d.has("_children_allowed"):
		var allowed: Array = d["_children_allowed"]
		var has_exclude: bool = d.has("_children_exclude") and typeof(d["_children_exclude"]) == TYPE_ARRAY and not (d["_children_exclude"] as Array).is_empty()
		var resolved: Array = _resolve_children_names(d, all_comp_names) if (not allowed.is_empty() or (has_exclude and not all_comp_names.is_empty())) else []
		if resolved.is_empty():
			return "any[]"
		if resolved.size() == 1:
			return "%s[]" % str(resolved[0])
		return "(%s)[]" % " | ".join(PackedStringArray(resolved))
	if d.has("$ref"):
		var rname: String = str(d["$ref"]).split("/")[-1]
		if d.has("_action_name"):
			return "@%s" % str(d["_action_name"])
		return rname
	if d.has("anyOf") and typeof(d["anyOf"]) == TYPE_ARRAY:
		var parts: PackedStringArray = PackedStringArray()
		for opt in (d["anyOf"] as Array):
			parts.append(_schema_to_sig_type(opt, all_comp_names))
		return " | ".join(parts)
	if d.has("enum") and typeof(d["enum"]) == TYPE_ARRAY:
		var parts: PackedStringArray = PackedStringArray()
		for v in (d["enum"] as Array):
			parts.append(JSON.stringify(v) if typeof(v) == TYPE_STRING else OpenUICoercion.to_js_string(v))
		return " | ".join(parts)
	var stype: String = str(d.get("type", ""))
	match stype:
		"string":
			return "string"
		"number", "integer":
			return "number"
		"boolean":
			return "boolean"
		"array":
			if d.has("items"):
				return "%s[]" % _schema_to_sig_type(d["items"], all_comp_names)
			return "any[]"
		"object":
			var props: Dictionary = d.get("properties", {}) if typeof(d.get("properties", null)) == TYPE_DICTIONARY else {}
			if props.is_empty():
				return "{}"
			var req: Array = d.get("required", []) if typeof(d.get("required", null)) == TYPE_ARRAY else []
			var fields: PackedStringArray = PackedStringArray()
			for pk in props:
				var opt_s: String = "" if (req.has(pk) or not bool((props[pk] as Dictionary).get("_optional", false))) else "?"
				fields.append("%s%s: %s" % [str(pk), opt_s, _schema_to_sig_type(props[pk], all_comp_names)])
			return "{%s}" % ", ".join(fields)
		_:
			return "any"

func _build_params_schema_and_sig(entry_name: String, props: Dictionary, explicit_req: Array, all_comp_names: Array, used_action_defs: Dictionary, returns_schema: Variant = null) -> Dictionary:
	var properties_out: Dictionary = {}
	var required_out: Array = []
	var sig_parts: PackedStringArray = PackedStringArray()
	var use_explicit_req: bool = not explicit_req.is_empty()

	for k in props:
		var ks: String = str(k)
		var raw_p: Dictionary = props[k] if typeof(props[k]) == TYPE_DICTIONARY else {}
		var is_opt: bool = (not explicit_req.has(ks)) if use_explicit_req else bool(raw_p.get("_optional", false))
		if not is_opt:
			required_out.append(ks)
		properties_out[ks] = _clean_schema(raw_p, all_comp_names, used_action_defs)
		var sig_type: String = _schema_to_sig_type(raw_p, all_comp_names)
		sig_parts.append("%s%s: %s" % [ks, "?" if is_opt else "", sig_type])

	var obj_schema: Dictionary = {
		"type": "object",
		"properties": properties_out,
	}
	if not required_out.is_empty():
		obj_schema["required"] = required_out

	var sig: String = "%s(%s)" % [entry_name, ", ".join(sig_parts)]
	if returns_schema != null:
		sig += " → %s" % _schema_to_sig_type(returns_schema, all_comp_names)
	return { "schema": obj_schema, "signature": sig }

func to_spec() -> Dictionary:
	if not _raw_spec_override.is_empty():
		return _raw_spec_override.duplicate(true)

	var all_comp_names: Array = _components.keys()
	var used_action_defs: Dictionary = {}

	var schema_props: Dictionary = {}
	var schema_defs: Dictionary = {}
	var comp_specs: Dictionary = {}

	for cn in _components:
		var cname: String = str(cn)
		var entry: Dictionary = _components[cn]
		schema_props[cname] = { "$ref": "#/$defs/%s" % cname }
		var built: Dictionary = _build_params_schema_and_sig(
			cname,
			entry["props"],
			entry["required"],
			all_comp_names,
			used_action_defs
		)
		var def_obj: Dictionary = built["schema"]
		var desc: String = str(entry.get("description", ""))
		if not desc.is_empty():
			def_obj["description"] = desc
		schema_defs[cname] = def_obj
		var sig: String = str(entry.get("signature", ""))
		if sig.is_empty():
			sig = str(built["signature"])
		comp_specs[cname] = {
			"signature": sig,
			"description": desc,
		}

	# Add referenced built-in action defs and custom action defs to $defs
	var builtin_action_defs: Dictionary = OpenUIBuiltins.get_action_defs_schema()
	for an in used_action_defs:
		var aname: String = str(an)
		if schema_defs.has(aname):
			continue
		if builtin_action_defs.has(aname):
			schema_defs[aname] = (builtin_action_defs[aname] as Dictionary).duplicate(true)

	var fn_schemas: Dictionary = {}
	var fn_specs: Dictionary = {}
	for fn in _functions:
		var fname: String = str(fn)
		var entry: Dictionary = _functions[fn]
		var built: Dictionary = _build_params_schema_and_sig(
			fname,
			entry["params"],
			[],
			all_comp_names,
			used_action_defs,
			entry.get("returns", null)
		)
		var fn_s: Dictionary = {
			"description": str(entry.get("description", "")),
			"params": built["schema"],
		}
		if entry.get("returns", null) != null:
			fn_s["returns"] = _clean_schema(entry["returns"], all_comp_names, used_action_defs)
		fn_schemas[fname] = fn_s
		fn_specs[fname] = {
			"signature": built["signature"],
			"description": str(entry.get("description", "")),
		}

	var act_schemas: Dictionary = {}
	var act_specs: Dictionary = {}
	for an in _actions:
		var aname: String = str(an)
		var entry: Dictionary = _actions[an]
		var built: Dictionary = _build_params_schema_and_sig(
			aname,
			entry["params"],
			[],
			all_comp_names,
			used_action_defs
		)
		act_schemas[aname] = {
			"description": str(entry.get("description", "")),
			"params": built["schema"],
		}
		act_specs[aname] = {
			"signature": built["signature"],
			"description": str(entry.get("description", "")),
		}
		if used_action_defs.has(aname) and not schema_defs.has(aname):
			schema_defs[aname] = {
				"type": "object",
				"properties": {
					"type": { "type": "string", "const": aname },
					"params": built["schema"],
				},
				"required": ["type", "params"],
			}

	var schema_doc: Dictionary = {
		"properties": schema_props,
		"$defs": schema_defs,
	}
	if not fn_schemas.is_empty():
		schema_doc["functions"] = fn_schemas
	if not act_schemas.is_empty():
		schema_doc["actions"] = act_schemas

	var spec: Dictionary = {
		"version": version,
		"schema": schema_doc,
		"components": comp_specs,
	}
	if not id.is_empty():
		spec["id"] = id
	if not root.is_empty():
		spec["root"] = root
	if not _groups.is_empty():
		spec["componentGroups"] = _groups.duplicate(true)
	if not fn_specs.is_empty():
		spec["functions"] = fn_specs
	if not act_specs.is_empty():
		spec["actions"] = act_specs
	if not _tools.is_empty():
		spec["tools"] = _tools.values()
	return spec

func to_spec_json() -> String:
	return JSON.stringify(to_spec(), "  ", false)

static func from_spec(spec_dict: Dictionary) -> OpenUILibrary:
	var lib := OpenUILibrary.new(
		str(spec_dict.get("root", "")),
		str(spec_dict.get("id", "")),
		str(spec_dict.get("version", "1.0.0"))
	)
	var schema: Dictionary = spec_dict.get("schema", spec_dict) if typeof(spec_dict.get("schema", null)) == TYPE_DICTIONARY else spec_dict
	var defs: Dictionary = schema.get("$defs", {}) if typeof(schema.get("$defs", null)) == TYPE_DICTIONARY else {}
	var comp_meta: Dictionary = spec_dict.get("components", {}) if typeof(spec_dict.get("components", null)) == TYPE_DICTIONARY else {}
	var schema_props: Dictionary = schema.get("properties", {}) if typeof(schema.get("properties", null)) == TYPE_DICTIONARY else {}

	var comp_names: Array = schema_props.keys() if not schema_props.is_empty() else comp_meta.keys()
	for cn in comp_names:
		var cname: String = str(cn)
		var def_d: Dictionary = defs.get(cname, {}) if typeof(defs.get(cname, null)) == TYPE_DICTIONARY else {}
		var meta_d: Dictionary = comp_meta.get(cname, {}) if typeof(comp_meta.get(cname, null)) == TYPE_DICTIONARY else {}
		var props: Dictionary = def_d.get("properties", {}) if typeof(def_d.get("properties", null)) == TYPE_DICTIONARY else {}
		var req: Array = def_d.get("required", []) if typeof(def_d.get("required", null)) == TYPE_ARRAY else []
		lib.define_component(cname, {
			"description": str(meta_d.get("description", def_d.get("description", ""))),
			"props": props,
			"required": req,
			"signature": str(meta_d.get("signature", "")),
		})

	var fns: Dictionary = schema.get("functions", {}) if typeof(schema.get("functions", null)) == TYPE_DICTIONARY else {}
	for fn in fns:
		var fd: Dictionary = fns[fn]
		var p_d: Dictionary = fd.get("params", {}) if typeof(fd.get("params", null)) == TYPE_DICTIONARY else {}
		lib.define_function(str(fn), {
			"description": str(fd.get("description", "")),
			"params": p_d.get("properties", {}),
			"returns": fd.get("returns", null),
		})

	var acts: Dictionary = schema.get("actions", {}) if typeof(schema.get("actions", null)) == TYPE_DICTIONARY else {}
	for an in acts:
		var ad: Dictionary = acts[an]
		var p_d: Dictionary = ad.get("params", {}) if typeof(ad.get("params", null)) == TYPE_DICTIONARY else {}
		lib.define_action(str(an), {
			"description": str(ad.get("description", "")),
			"params": p_d.get("properties", {}),
		})

	if spec_dict.has("componentGroups") and typeof(spec_dict["componentGroups"]) == TYPE_ARRAY:
		lib._groups = (spec_dict["componentGroups"] as Array).duplicate(true)

	# Keep exact original spec for lossless compile() / to_spec() when unmodified
	lib._raw_spec_override = spec_dict.duplicate(true)
	lib._dirty = true
	return lib

func compile() -> Dictionary:
	if _dirty or _compiled_cache.is_empty():
		var spec: Dictionary = to_spec()
		# Also attach explicit reactive_props from _components so prop_reactive() always registers
		var explicit_reactive: Dictionary = {}
		for cn in _components:
			var props: Dictionary = (_components[cn] as Dictionary).get("props", {})
			for pk in props:
				var pv: Variant = props[pk]
				if typeof(pv) == TYPE_DICTIONARY and bool((pv as Dictionary).get("_reactive", false)):
					var rm: Dictionary = explicit_reactive.get(str(cn), {})
					rm[str(pk)] = true
					explicit_reactive[str(cn)] = rm
		if not explicit_reactive.is_empty():
			spec["reactive_props"] = explicit_reactive
		_compiled_cache = OpenUISchemaValidator.compile_schema(spec)
		_dirty = false
	return _compiled_cache
