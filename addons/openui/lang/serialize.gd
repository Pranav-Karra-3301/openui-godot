class_name OpenUISerialize
extends RefCounted

## ElementNode & AstNode -> OpenUI Lang source text serializer.
## Exact parity with packages/lang-core/src/parser/serialize.ts.

const PRECEDENCE: Dictionary = {
	"||": 2,
	"&&": 3,
	"==": 4,
	"!=": 4,
	">": 5,
	"<": 5,
	">=": 5,
	"<=": 5,
	"+": 6,
	"-": 6,
	"*": 7,
	"/": 7,
	"%": 7,
}

const RESERVED_KEYS: Dictionary = {
	"true": true,
	"false": true,
	"null": true,
}

static var _ident_key_re: RegEx = null

static func _ensure_regex() -> void:
	if _ident_key_re == null:
		_ident_key_re = RegEx.new()
		_ident_key_re.compile("^[A-Za-z_][\\w]*$")

class _StatementCollector extends RefCounted:
	var statements: Array = [] # Array of { id, text }
	var registered: Dictionary = {}

	func register(id: String, text: String) -> void:
		if registered.has(id):
			return
		registered[id] = true
		statements.append({ "id": id, "text": text })

	func has_id(id: String) -> bool:
		return registered.has(id)

static func _format_key(k: String) -> String:
	_ensure_regex()
	if k.begins_with("$") or RESERVED_KEYS.has(k):
		return JSON.stringify(k)
	return k if _ident_key_re.search(k) != null else JSON.stringify(k)

static func _operand(node: OpenUITypes.AstNode, min_prec: int, call_defs: Dictionary) -> String:
	var inner: String = serialize_ast_node(node, call_defs)
	var prec: int = 10
	if node.k == "Ternary":
		prec = 1
	elif node.k == "BinOp":
		prec = int(PRECEDENCE.get(node.op, 0))
	elif node.k == "UnaryOp":
		prec = 8
	return ("(%s)" % inner) if prec < min_prec else inner

static func serialize_ast_node(node: OpenUITypes.AstNode, call_defs: Dictionary) -> String:
	if node == null:
		return "null"
	match node.k:
		"Str":
			return JSON.stringify(str(node.v))
		"Num":
			return OpenUICoercion.to_js_string(node.v)
		"Bool":
			return "true" if bool(node.v) else "false"
		"Null":
			return "null"
		"Ph", "StateRef", "RuntimeRef", "Ref":
			return node.n
		"Arr":
			var parts: PackedStringArray = PackedStringArray()
			for el in node.els:
				parts.append(serialize_ast_node(el, call_defs))
			return "[%s]" % ", ".join(parts)
		"Obj":
			var parts: PackedStringArray = PackedStringArray()
			for entry in node.entries:
				parts.append("%s: %s" % [_format_key(str(entry[0])), serialize_ast_node(entry[1], call_defs)])
			return "{%s}" % ", ".join(parts)
		"BinOp":
			var prec: int = int(PRECEDENCE.get(node.op, 0))
			return "%s %s %s" % [
				_operand(node.left, prec, call_defs),
				node.op,
				_operand(node.right, prec + 1, call_defs),
			]
		"UnaryOp":
			return "%s%s" % [node.op, _operand(node.operand, 8, call_defs)]
		"Ternary":
			return "%s ? %s : %s" % [
				_operand(node.cond, 2, call_defs),
				_operand(node.then_branch, 2, call_defs),
				_operand(node.else_branch, 2, call_defs),
			]
		"Member":
			return "%s.%s" % [_operand(node.obj, 9, call_defs), node.field]
		"Index":
			return "%s[%s]" % [_operand(node.obj, 9, call_defs), serialize_ast_node(node.index, call_defs)]
		"Assign":
			return "%s = %s" % [node.target, serialize_ast_node(node.value, call_defs)]
		"Comp":
			var args_parts: PackedStringArray = PackedStringArray()
			for a in node.args:
				args_parts.append(serialize_ast_node(a, call_defs))
			var args_str: String = ", ".join(args_parts)
			if call_defs.has(node.name) and node.name != "Action":
				return "@%s(%s)" % [node.name, args_str]
			return "%s(%s)" % [node.name, args_str]
		_:
			return "null"

static func _serialize_action_step(step: OpenUITypes.ActionStep, compiled_schema: Dictionary, collector: _StatementCollector) -> String:
	var call_defs: Dictionary = OpenUIBuiltins.get_call_defs(compiled_schema)
	match step.step_type:
		"continue_conversation":
			if step.has_context and step.context != null:
				return "@ToAssistant(%s, %s)" % [JSON.stringify(step.message), _serialize_value(step.context, compiled_schema, collector)]
			return "@ToAssistant(%s)" % JSON.stringify(step.message)
		"open_url":
			return "@OpenUrl(%s)" % JSON.stringify(step.url)
		"set":
			return "@Set(%s, %s)" % [step.target, serialize_ast_node(step.value_ast, call_defs)]
		"reset":
			return "@Reset(%s)" % ", ".join(PackedStringArray(step.targets))
		"run":
			return "@Run(%s)" % step.statement_id
		"custom_action":
			var actions: Dictionary = compiled_schema.get("actions", {})
			var keys: Array = []
			if actions.has(step.action_name):
				var p_schema: Dictionary = (actions[step.action_name] as Dictionary).get("params", {})
				var props: Dictionary = p_schema.get("properties", {}) if typeof(p_schema.get("properties", null)) == TYPE_DICTIONARY else {}
				keys = props.keys()
			else:
				keys = step.params.keys()
			var args: PackedStringArray = PackedStringArray()
			for k in keys:
				args.append(_serialize_value(step.params.get(k, null), compiled_schema, collector))
			return "@%s(%s)" % [step.action_name, ", ".join(args)]
		_:
			return "null"

static func _serialize_value(value: Variant, compiled_schema: Dictionary, collector: _StatementCollector) -> String:
	if value == null or OpenUISentinels.is_undefined(value):
		return "null"
	var t: int = typeof(value)
	if t == TYPE_STRING:
		return JSON.stringify(value)
	if t == TYPE_INT or t == TYPE_FLOAT:
		return OpenUICoercion.to_js_string(value)
	if t == TYPE_BOOL:
		return "true" if value else "false"

	if OpenUITypes.is_element_node(value):
		return _serialize_element_value(value, compiled_schema, collector)
	if OpenUITypes.is_ast_node(value):
		var ast_node: OpenUITypes.AstNode = value
		if ast_node.k == "LitVal":
			return _serialize_value(ast_node.v, compiled_schema, collector)
		return serialize_ast_node(ast_node, OpenUIBuiltins.get_call_defs(compiled_schema))
	if OpenUITypes.is_reactive_assign(value):
		var ra: OpenUITypes.ReactiveAssign = value
		if ra.expr != null and ra.expr.k == "StateRef" and ra.expr.n == "$value":
			return ra.target
		return "%s = %s" % [ra.target, serialize_ast_node(ra.expr, OpenUIBuiltins.get_call_defs(compiled_schema))]
	if OpenUITypes.is_action_plan(value):
		var plan: OpenUITypes.ActionPlan = value
		if plan.steps.size() == 1:
			return _serialize_action_step(plan.steps[0], compiled_schema, collector)
		var parts: PackedStringArray = PackedStringArray()
		for s in plan.steps:
			parts.append(_serialize_action_step(s, compiled_schema, collector))
		return "Action([%s])" % ", ".join(parts)

	if t == TYPE_ARRAY:
		var parts: PackedStringArray = PackedStringArray()
		for item in (value as Array):
			parts.append(_serialize_value(item, compiled_schema, collector))
		return "[%s]" % ", ".join(parts)

	if t == TYPE_DICTIONARY:
		var d: Dictionary = value
		var parts: PackedStringArray = PackedStringArray()
		for k in d:
			parts.append("%s: %s" % [_format_key(str(k)), _serialize_value(d[k], compiled_schema, collector)])
		return "{%s}" % ", ".join(parts)

	return "null"

static func _serialize_element_value(
	node: OpenUITypes.ElementNode,
	compiled_schema: Dictionary,
	collector: _StatementCollector
) -> String:
	if not node.statement_id.is_empty():
		if not collector.has_id(node.statement_id):
			var expr: String = _serialize_element_expr(node, compiled_schema, collector)
			collector.register(node.statement_id, "%s = %s" % [node.statement_id, expr])
		return node.statement_id
	return _serialize_element_expr(node, compiled_schema, collector)

static func _serialize_element_expr(
	node: OpenUITypes.ElementNode,
	compiled_schema: Dictionary,
	collector: _StatementCollector
) -> String:
	var comps: Dictionary = compiled_schema.get("components", {})
	if comps.has(node.type_name):
		var params: Array = comps[node.type_name]["params"]
		var args: Array = []
		for param in params:
			var pname: String = str(param["name"])
			var val: Variant = node.props.get(pname, null) if node.props.has(pname) else null
			args.append(_serialize_value(val, compiled_schema, collector))

		while not args.is_empty():
			var last: String = args[args.size() - 1]
			if last != "null":
				break
			var param_idx: int = args.size() - 1
			if param_idx >= params.size():
				break
			if bool(params[param_idx].get("required", false)):
				break
			args.pop_back()

		return "%s(%s)" % [node.type_name, ", ".join(PackedStringArray(args))]

	var fallback: PackedStringArray = PackedStringArray()
	for v in node.props.values():
		fallback.append(_serialize_value(v, compiled_schema, collector))
	return "%s(%s)" % [node.type_name, ", ".join(fallback)]

## Convert an ElementNode tree back to OpenUI Lang source text.
static func json_to_openui(
	root_node: OpenUITypes.ElementNode,
	compiled_schema: Dictionary,
	options: Dictionary = {}
) -> String:
	if root_node == null:
		return ""
	var collector := _StatementCollector.new()
	var root_expr: String = _serialize_element_expr(root_node, compiled_schema, collector)
	var root_id: String = root_node.statement_id if not root_node.statement_id.is_empty() else "root"

	var lines: PackedStringArray = PackedStringArray()
	lines.append("%s = %s" % [root_id, root_expr])

	for stmt in collector.statements:
		if str(stmt["id"]) == root_id:
			continue
		lines.append(str(stmt["text"]))

	if options.has("state_declarations") and typeof(options["state_declarations"]) == TYPE_DICTIONARY:
		var state_decls: Dictionary = options["state_declarations"]
		for k in state_decls:
			var val: Variant = state_decls[k]
			if val == null:
				continue
			lines.append("%s = %s" % [str(k), _serialize_value(val, compiled_schema, collector)])

	return "\n".join(lines)
