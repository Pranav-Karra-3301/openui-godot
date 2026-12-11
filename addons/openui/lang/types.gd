class_name OpenUITypes
extends RefCounted

## Typed RefCounted data structures for OpenUI Lang 1.0/1.1.
## Using typed RefCounted classes ensures plain Dictionary data from JSON/tools
## can NEVER spoof internal AST nodes, elements, bindings, or action plans.

class AstNode extends RefCounted:
	var k: String = ""
	var v: Variant = null               # Str, Num, Bool
	var n: String = ""                  # Ref, Ph, StateRef, RuntimeRef
	var ref_type: String = ""           # "query" | "mutation" (RuntimeRef)
	var name: String = ""               # Comp
	var args: Array = []                # Comp: Array[AstNode]
	var mapped_props: Dictionary = {}   # Comp: String -> AstNode
	var has_mapped_props: bool = false
	var fn: bool = false                # Comp: @Name(...) non-builtin call
	var component_id: String = ""       # Comp: stamped id (stmt or stmt.n)
	var els: Array = []                 # Arr: Array[AstNode]
	var entries: Array = []             # Obj: Array[[key: String, val: AstNode]]
	var op: String = ""                 # BinOp, UnaryOp
	var left: AstNode = null            # BinOp
	var right: AstNode = null           # BinOp
	var operand: AstNode = null         # UnaryOp
	var cond: AstNode = null            # Ternary
	var then_branch: AstNode = null     # Ternary
	var else_branch: AstNode = null     # Ternary
	var obj: AstNode = null             # Member, Index
	var field: String = ""              # Member
	var index: AstNode = null           # Index
	var target: String = ""             # Assign
	var value: AstNode = null           # Assign
	var stamped: bool = false

	func _init(p_k: String = "") -> void:
		k = p_k

	func duplicate_shallow() -> AstNode:
		var c := AstNode.new(k)
		c.v = v
		c.n = n
		c.ref_type = ref_type
		c.name = name
		c.args = args.duplicate()
		c.mapped_props = mapped_props.duplicate()
		c.has_mapped_props = has_mapped_props
		c.fn = fn
		c.component_id = component_id
		c.els = els.duplicate()
		c.entries = entries.duplicate()
		c.op = op
		c.left = left
		c.right = right
		c.operand = operand
		c.cond = cond
		c.then_branch = then_branch
		c.else_branch = else_branch
		c.obj = obj
		c.field = field
		c.index = index
		c.target = target
		c.value = value
		c.stamped = stamped
		return c

class ElementNode extends RefCounted:
	var type_name: String = ""
	var props: Dictionary = {}
	var partial: bool = false
	var statement_id: String = ""
	var component_id: String = ""
	var has_dynamic_props: bool = true

	func _init(
		p_type_name: String = "",
		p_props: Dictionary = {},
		p_partial: bool = false,
		p_statement_id: String = "",
		p_component_id: String = "",
		p_has_dynamic_props: bool = true
	) -> void:
		type_name = p_type_name
		props = p_props
		partial = p_partial
		statement_id = p_statement_id
		component_id = p_component_id
		has_dynamic_props = p_has_dynamic_props

	func duplicate_shallow() -> ElementNode:
		return ElementNode.new(
			type_name,
			props.duplicate(),
			partial,
			statement_id,
			component_id,
			has_dynamic_props
		)

class ReactiveAssign extends RefCounted:
	var target: String = ""
	var expr: AstNode = null

	func _init(p_target: String = "", p_expr: AstNode = null) -> void:
		target = p_target
		expr = p_expr

class ActionStep extends RefCounted:
	var step_type: String = "" # "continue_conversation"|"open_url"|"set"|"reset"|"run"|"custom_action"
	var message: String = ""
	var context: Variant = null
	var has_context: bool = false
	var url: String = ""
	var target: String = ""
	var value_ast: AstNode = null
	var targets: Array = []
	var statement_id: String = ""
	var ref_type: String = ""
	var action_name: String = ""
	var params: Dictionary = {}
	var is_trusted_custom: bool = false

	func _init(p_step_type: String = "") -> void:
		step_type = p_step_type

class ActionPlan extends RefCounted:
	var steps: Array = [] # Array of ActionStep

	func _init(p_steps: Array = []) -> void:
		steps = p_steps

class OpenUIError extends RefCounted:
	var source: String = "parser"
	var code: String = ""
	var message: String = ""
	var statement_id: String = ""
	var component: String = ""
	var path: String = ""
	var tool_name: String = ""
	var hint: String = ""
	var severity: String = ""

	func _init(
		p_source: String = "parser",
		p_code: String = "",
		p_message: String = "",
		p_statement_id: String = "",
		p_component: String = "",
		p_path: String = "",
		p_tool_name: String = "",
		p_hint: String = "",
		p_severity: String = ""
	) -> void:
		source = p_source
		code = p_code
		message = p_message
		statement_id = p_statement_id
		component = p_component
		path = p_path
		tool_name = p_tool_name
		hint = p_hint
		severity = p_severity

	func to_dict() -> Dictionary:
		var d: Dictionary = {
			"source": source,
			"code": code,
			"message": message,
		}
		if not component.is_empty():
			d["component"] = component
		if not path.is_empty():
			d["path"] = path
		if not statement_id.is_empty():
			d["statementId"] = statement_id
		if not tool_name.is_empty():
			d["toolName"] = tool_name
		if not hint.is_empty():
			d["hint"] = hint
		if not severity.is_empty():
			d["severity"] = severity
		return d

class QueryStatementInfo extends RefCounted:
	var statement_id: String = ""
	var tool_ast: AstNode = null
	var args_ast: AstNode = null
	var defaults_ast: AstNode = null
	var refresh_ast: AstNode = null
	var deps: Array = []
	var wait_for: Array = []
	var has_cycle: bool = false
	var complete: bool = true

class MutationStatementInfo extends RefCounted:
	var statement_id: String = ""
	var tool_ast: AstNode = null
	var args_ast: AstNode = null

class ParseResult extends RefCounted:
	var root: ElementNode = null
	var root_expression: AstNode = null
	var state_declarations: Dictionary = {}
	var queries: Array = []
	var mutations: Array = []
	var errors: Array = []
	var unresolved: Array = []
	var orphans: Array = []
	var incomplete: bool = false
	var statement_count: int = 0
	var entry_id: String = ""
	var raw_code: String = ""
	var compiled_schema: Dictionary = {}

class RawStatement extends RefCounted:
	var id: String = ""
	var id_token_type: int = 0
	var tokens: Array = []
	var start: int = -1
	var end: int = -1

	func _init(
		p_id: String = "",
		p_id_token_type: int = 0,
		p_tokens: Array = [],
		p_start: int = -1,
		p_end: int = -1
	) -> void:
		id = p_id
		id_token_type = p_id_token_type
		tokens = p_tokens
		start = p_start
		end = p_end

class Statement extends RefCounted:
	var kind: String = "value" # "value" | "state" | "query" | "mutation"
	var id: String = ""
	var expr: AstNode = null
	var call_callee: String = ""
	var call_args: Array = []

	func _init(p_kind: String = "value", p_id: String = "", p_expr: AstNode = null) -> void:
		kind = p_kind
		id = p_id
		expr = p_expr

# ─── AST helpers ─────────────────────────────────────────────────────────────

static func is_ast_node(v: Variant) -> bool:
	return v is AstNode

static func is_element_node(v: Variant) -> bool:
	return v is ElementNode

static func is_reactive_assign(v: Variant) -> bool:
	return v is ReactiveAssign

static func is_action_plan(v: Variant) -> bool:
	return v is ActionPlan

static func is_action_step(v: Variant) -> bool:
	return v is ActionStep

static func is_runtime_expr(node: AstNode) -> bool:
	if node == null:
		return false
	match node.k:
		"StateRef", "RuntimeRef", "BinOp", "UnaryOp", "Ternary", "Member", "Index", "Assign":
			return true
		_:
			return false

static func make_str(val: String) -> AstNode:
	var node := AstNode.new("Str")
	node.v = val
	return node

static func make_num(val: Variant) -> AstNode:
	var node := AstNode.new("Num")
	node.v = val
	return node

static func make_bool(val: bool) -> AstNode:
	var node := AstNode.new("Bool")
	node.v = val
	return node

static func make_null() -> AstNode:
	return AstNode.new("Null")

static func make_ref(ref_name: String) -> AstNode:
	var node := AstNode.new("Ref")
	node.n = ref_name
	return node

static func make_ph(ref_name: String) -> AstNode:
	var node := AstNode.new("Ph")
	node.n = ref_name
	return node

static func make_state_ref(ref_name: String) -> AstNode:
	var node := AstNode.new("StateRef")
	node.n = ref_name
	return node

static func make_runtime_ref(ref_name: String, rtype: String) -> AstNode:
	var node := AstNode.new("RuntimeRef")
	node.n = ref_name
	node.ref_type = rtype
	return node

static func make_lit_val(val: Variant) -> AstNode:
	var node := AstNode.new("LitVal")
	node.v = val
	return node

static func walk_ast(node: AstNode, visit: Callable, depth: int = 0, visited: Dictionary = {}) -> void:
	if node == null or depth > 128:
		return
	var nid: int = node.get_instance_id()
	if visited.has(nid):
		return
	visited[nid] = true
	visit.call(node)
	match node.k:
		"Comp":
			for a in node.args:
				walk_ast(a, visit, depth + 1, visited)
			if node.has_mapped_props:
				for mv in node.mapped_props.values():
					walk_ast(mv, visit, depth + 1, visited)
		"Arr":
			for e in node.els:
				walk_ast(e, visit, depth + 1, visited)
		"Obj":
			for entry in node.entries:
				walk_ast(entry[1], visit, depth + 1, visited)
		"BinOp":
			walk_ast(node.left, visit, depth + 1, visited)
			walk_ast(node.right, visit, depth + 1, visited)
		"UnaryOp":
			walk_ast(node.operand, visit, depth + 1, visited)
		"Ternary":
			walk_ast(node.cond, visit, depth + 1, visited)
			walk_ast(node.then_branch, visit, depth + 1, visited)
			walk_ast(node.else_branch, visit, depth + 1, visited)
		"Member":
			walk_ast(node.obj, visit, depth + 1, visited)
		"Index":
			walk_ast(node.obj, visit, depth + 1, visited)
			walk_ast(node.index, visit, depth + 1, visited)
		"Assign":
			walk_ast(node.value, visit, depth + 1, visited)

## Convert a plain JSON/GDScript value (or runtime object) into a literal AstNode.
static func to_literal_ast(val: Variant, depth: int = 0) -> AstNode:
	if val == null or depth > 128:
		return make_null()
	if is_ast_node(val):
		return val as AstNode
	if is_element_node(val) or is_action_plan(val) or is_action_step(val) or is_reactive_assign(val):
		return make_lit_val(val)
	var t: int = typeof(val)
	if t == TYPE_STRING:
		return make_str(val)
	if t == TYPE_INT or t == TYPE_FLOAT:
		return make_num(val)
	if t == TYPE_BOOL:
		return make_bool(val)
	if t == TYPE_ARRAY:
		var node := AstNode.new("Arr")
		var els: Array = []
		for item in (val as Array):
			els.append(to_literal_ast(item, depth + 1))
		node.els = els
		return node
	if t == TYPE_DICTIONARY:
		var node := AstNode.new("Obj")
		var entries: Array = []
		var d: Dictionary = val
		for key in d:
			entries.append([str(key), to_literal_ast(d[key], depth + 1)])
		node.entries = entries
		return node
	return make_null()

## Extract a plain literal value from an AstNode, or return OpenUISentinels.UNDEFINED if dynamic.
static func literal_value(node: AstNode, depth: int = 0) -> Variant:
	if node == null or depth > 128:
		return OpenUISentinels.undefined()
	match node.k:
		"Str", "Num", "Bool":
			return node.v
		"Null":
			return null
		"Arr":
			var out: Array = []
			for e in node.els:
				var lit: Variant = literal_value(e, depth + 1)
				if OpenUISentinels.is_undefined(lit):
					return OpenUISentinels.undefined()
				out.append(lit)
			return out
		"Obj":
			var out_dict: Dictionary = {}
			for entry in node.entries:
				var lit: Variant = literal_value(entry[1], depth + 1)
				if OpenUISentinels.is_undefined(lit):
					return OpenUISentinels.undefined()
				out_dict[entry[0]] = lit
			return out_dict
		_:
			return OpenUISentinels.undefined()
