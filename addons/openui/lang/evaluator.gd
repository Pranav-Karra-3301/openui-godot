class_name OpenUIEvaluator
extends RefCounted

## AST & ElementNode tree evaluator for OpenUI Lang 1.0/1.1.
## Exact parity with lang-core runtime/evaluator.ts, evaluate-prop.ts, evaluate-tree.ts,
## plus untrusted-LLM budgets (128 depth, 1M steps, 4 MiB strings), DAG memoization,
## and canonical conformance summarizer.

class EvalContext extends RefCounted:
	var get_state: Callable = Callable()
	var get_query_result: Callable = Callable()
	var get_mutation_result: Callable = Callable()
	var resolve_ref: Callable = Callable()
	var custom_functions: Dictionary = {}
	var compiled_schema: Dictionary = {}
	var errors: Array = [] # Array of OpenUITypes.OpenUIError
	var extra_scope: Dictionary = {}
	var steps: int = 0
	var max_steps: int = 1000000
	var max_depth: int = 128
	var max_string_len: int = 4194304
	var memo: Dictionary = {}
	var element_memo: Dictionary = {}
	var _report_error: Callable = Callable()
	var _budget_hit: bool = false

	func clone_with_scope(new_scope: Dictionary) -> EvalContext:
		var c := EvalContext.new()
		c.get_state = get_state
		c.get_query_result = get_query_result
		c.get_mutation_result = get_mutation_result
		c.resolve_ref = resolve_ref
		c.custom_functions = custom_functions
		c.compiled_schema = compiled_schema
		c.errors = errors
		c.extra_scope = new_scope
		c.steps = steps
		c.max_steps = max_steps
		c.max_depth = max_depth
		c.max_string_len = max_string_len
		c.memo = {}
		c.element_memo = {}
		c._report_error = _report_error
		c._budget_hit = _budget_hit
		return c

	## Release callable/dictionary references to break any GDScript refcount cycles.
	func dispose() -> void:
		get_state = Callable()
		get_query_result = Callable()
		get_mutation_result = Callable()
		resolve_ref = Callable()
		_report_error = Callable()
		custom_functions = {}
		extra_scope = {}
		memo.clear()
		element_memo.clear()

static func _check_budget(ctx: EvalContext, depth: int) -> bool:
	if depth > ctx.max_depth:
		if not ctx._budget_hit:
			ctx._budget_hit = true
			if ctx._report_error.is_valid():
				ctx._report_error.call("Evaluation exceeded max nesting depth (%d)" % ctx.max_depth)
		return false
	ctx.steps += 1
	if ctx.steps > ctx.max_steps:
		if not ctx._budget_hit:
			ctx._budget_hit = true
			if ctx._report_error.is_valid():
				ctx._report_error.call("Evaluation exceeded max step budget (%d)" % ctx.max_steps)
		return false
	return true

static func _is_reactive_prop(ctx: EvalContext, comp_name: String, prop_key: String) -> bool:
	var rprops: Dictionary = ctx.compiled_schema.get("reactive_props", {})
	if not rprops.has(comp_name):
		return false
	var cmap: Variant = rprops[comp_name]
	return typeof(cmap) == TYPE_DICTIONARY and bool((cmap as Dictionary).get(prop_key, false))

static func _has_schema_ctx(ctx: EvalContext) -> bool:
	return not ctx.compiled_schema.is_empty()

## Public AST evaluation entry point.
static func evaluate(ast: Variant, ctx: EvalContext, depth: int = 0) -> Variant:
	if not OpenUITypes.is_ast_node(ast):
		return ast
	return _eval_ast(ast as OpenUITypes.AstNode, ctx, depth, false)

static func _eval_ast(node: OpenUITypes.AstNode, ctx: EvalContext, depth: int, with_schema: bool) -> Variant:
	if node == null:
		return null
	if not _check_budget(ctx, depth):
		return null

	# DAG memoization per evaluation pass (each clone_with_scope gets a fresh memo)
	var can_memo: bool = node.k != "Assign"
	var memo_key: String = ""
	if can_memo:
		memo_key = "%d:%d" % [node.get_instance_id(), 1 if with_schema else 0]
		if ctx.memo.has(memo_key):
			return ctx.memo[memo_key]

	var res: Variant = _eval_ast_uncached(node, ctx, depth, with_schema)
	if can_memo:
		ctx.memo[memo_key] = res
	return res

static func _eval_ast_uncached(node: OpenUITypes.AstNode, ctx: EvalContext, depth: int, with_schema: bool) -> Variant:
	match node.k:
		"Str", "Num", "Bool", "LitVal":
			return node.v
		"Null", "Ph":
			return null

		"StateRef":
			if ctx.extra_scope.has(node.n):
				return ctx.extra_scope[node.n]
			if ctx.get_state.is_valid():
				return ctx.get_state.call(node.n)
			return null

		"Ref":
			if ctx.extra_scope.has(node.n):
				return ctx.extra_scope[node.n]
			if ctx.resolve_ref.is_valid():
				return ctx.resolve_ref.call(node.n)
			return null

		"RuntimeRef":
			if node.ref_type == "query" and ctx.get_query_result.is_valid():
				return ctx.get_query_result.call(node.n)
			if node.ref_type == "mutation" and ctx.get_mutation_result.is_valid():
				return ctx.get_mutation_result.call(node.n)
			if ctx.resolve_ref.is_valid():
				return ctx.resolve_ref.call(node.n)
			return null

		"Arr":
			var out: Array = []
			for el in node.els:
				out.append(_eval_ast(el, ctx, depth + 1, false))
			return out

		"Obj":
			var out_d: Dictionary = {}
			for entry in node.entries:
				out_d[entry[0]] = _eval_ast(entry[1], ctx, depth + 1, false)
			return out_d

		"Comp":
			return _eval_comp(node, ctx, depth, with_schema)

		"BinOp":
			if node.op == "&&":
				var lv: Variant = _eval_ast(node.left, ctx, depth + 1, false)
				return _eval_ast(node.right, ctx, depth + 1, false) if OpenUICoercion.to_boolean(lv) else lv
			if node.op == "||":
				var lv: Variant = _eval_ast(node.left, ctx, depth + 1, false)
				return lv if OpenUICoercion.to_boolean(lv) else _eval_ast(node.right, ctx, depth + 1, false)

			var left: Variant = _eval_ast(node.left, ctx, depth + 1, false)
			var right: Variant = _eval_ast(node.right, ctx, depth + 1, false)
			match node.op:
				"+":
					if typeof(left) == TYPE_STRING or typeof(right) == TYPE_STRING:
						var s: String = OpenUICoercion.to_js_string_or_empty(left) + OpenUICoercion.to_js_string_or_empty(right)
						if s.length() > ctx.max_string_len:
							return s.substr(0, ctx.max_string_len)
						return s
					return OpenUICoercion.normalize_number(OpenUICoercion.to_number(left) + OpenUICoercion.to_number(right))
				"-":
					return OpenUICoercion.normalize_number(OpenUICoercion.to_number(left) - OpenUICoercion.to_number(right))
				"*":
					return OpenUICoercion.normalize_number(OpenUICoercion.to_number(left) * OpenUICoercion.to_number(right))
				"/":
					var rnum: float = OpenUICoercion.to_number(right)
					return 0 if rnum == 0.0 else OpenUICoercion.normalize_number(OpenUICoercion.to_number(left) / rnum)
				"%":
					var rnum: float = OpenUICoercion.to_number(right)
					return 0 if rnum == 0.0 else OpenUICoercion.normalize_number(fmod(OpenUICoercion.to_number(left), rnum))
				"==":
					return OpenUICoercion.loose_eq(left, right)
				"!=":
					return not OpenUICoercion.loose_eq(left, right)
				">":
					return OpenUICoercion.to_number(left) > OpenUICoercion.to_number(right)
				"<":
					return OpenUICoercion.to_number(left) < OpenUICoercion.to_number(right)
				">=":
					return OpenUICoercion.to_number(left) >= OpenUICoercion.to_number(right)
				"<=":
					return OpenUICoercion.to_number(left) <= OpenUICoercion.to_number(right)
				_:
					return null

		"UnaryOp":
			if node.op == "!":
				return not OpenUICoercion.to_boolean(_eval_ast(node.operand, ctx, depth + 1, false))
			if node.op == "-":
				return OpenUICoercion.normalize_number(-OpenUICoercion.to_number(_eval_ast(node.operand, ctx, depth + 1, false)))
			return null

		"Ternary":
			var cond_val: Variant = _eval_ast(node.cond, ctx, depth + 1, false)
			if OpenUICoercion.to_boolean(cond_val):
				return _eval_ast(node.then_branch, ctx, depth + 1, with_schema)
			return _eval_ast(node.else_branch, ctx, depth + 1, with_schema)

		"Member":
			var obj: Variant = _eval_ast(node.obj, ctx, depth + 1, false)
			if obj == null:
				return null
			if typeof(obj) == TYPE_ARRAY:
				var arr: Array = obj
				if node.field == "length":
					return arr.size()
				var plucked: Array = []
				for item in arr:
					plucked.append(_read_member(item, node.field))
				return plucked
			return _read_member(obj, node.field)

		"Index":
			var obj: Variant = _eval_ast(node.obj, ctx, depth + 1, false)
			var idx: Variant = _eval_ast(node.index, ctx, depth + 1, false)
			if obj == null or idx == null:
				return null
			if typeof(obj) == TYPE_ARRAY:
				var arr: Array = obj
				var f: float = OpenUICoercion.to_number(idx)
				if not is_nan(f) and f == floor(f):
					var ii: int = int(f)
					if ii >= 0 and ii < arr.size():
						return arr[ii]
				return null
			if typeof(obj) == TYPE_DICTIONARY:
				return (obj as Dictionary).get(OpenUICoercion.to_js_string(idx), null)
			if typeof(obj) == TYPE_STRING:
				var s: String = obj
				var f: float = OpenUICoercion.to_number(idx)
				if not is_nan(f) and f == floor(f):
					var ii: int = int(f)
					if ii >= 0 and ii < s.length():
						return s.substr(ii, 1)
				return null
			return null

		"Assign":
			return OpenUITypes.ReactiveAssign.new(node.target, node.value)

		_:
			return null

static func _read_member(item: Variant, field: String) -> Variant:
	if item == null:
		return null
	var t: int = typeof(item)
	if t == TYPE_DICTIONARY:
		var d: Dictionary = item
		return d[field] if d.has(field) else null
	if t == TYPE_ARRAY:
		var arr: Array = item
		if field == "length":
			return arr.size()
		if field.is_valid_int():
			var idx: int = field.to_int()
			if idx >= 0 and idx < arr.size() and str(idx) == field:
				return arr[idx]
		return null
	if t == TYPE_STRING:
		var s: String = item
		if field == "length":
			return s.length()
		if field.is_valid_int():
			var idx: int = field.to_int()
			if idx >= 0 and idx < s.length() and str(idx) == field:
				return s.substr(idx, 1)
		return null
	return null

# ─── Component, Builtin, Function, Action Evaluation ─────────────────────────

static func _eval_comp(node: OpenUITypes.AstNode, ctx: EvalContext, depth: int, with_schema: bool) -> Variant:
	var cname: String = node.name

	# 1. Built-in functions
	if OpenUIBuiltins.is_builtin_function(cname):
		if cname == "Each":
			return _eval_each(node.args, ctx, depth, with_schema)
		var builtin_def: Dictionary = OpenUIBuiltins.get_builtin_call_defs()[cname]
		var b_args: Dictionary = _eval_args(node, ctx, builtin_def["params"], depth)
		return OpenUIBuiltins.eval_builtin_function(cname, b_args)

	# 2. Built-in action steps & Action([...])
	if OpenUIBuiltins.is_step(cname):
		return _eval_action_call(node, ctx, depth)

	# 3. Registered custom library functions
	var schema_fns: Dictionary = ctx.compiled_schema.get("functions", {})
	if ctx.custom_functions.has(cname):
		return _call_custom_function(cname, ctx.custom_functions[cname], schema_fns.get(cname, {}), node, ctx, depth)

	# 4. Registered custom library actions
	var schema_acts: Dictionary = ctx.compiled_schema.get("actions", {})
	if schema_acts.has(cname):
		var act_def: Dictionary = schema_acts[cname]
		var params_schema: Dictionary = act_def.get("params", {}) if typeof(act_def.get("params", null)) == TYPE_DICTIONARY else {}
		var raw_args: Dictionary = _call_args(node, ctx, params_schema, depth)
		if _misses_required(raw_args, params_schema):
			return OpenUITypes.ActionPlan.new([])
		var checked: Variant = _check_value(raw_args, params_schema, cname, "", ctx, true)
		if OpenUISentinels.is_invalid(checked):
			return OpenUITypes.ActionPlan.new([])
		var step := OpenUITypes.ActionStep.new("custom_action")
		step.action_name = cname
		step.params = checked if typeof(checked) == TYPE_DICTIONARY else {}
		step.is_trusted_custom = true
		return OpenUITypes.ActionPlan.new([step])

	# 5. Catalog component with mapped_props (inside expressions like Ternary / @Each)
	if node.has_mapped_props:
		var props: Dictionary = {}
		for key in node.mapped_props:
			var val_ast: OpenUITypes.AstNode = node.mapped_props[key]
			if val_ast.k == "StateRef" and with_schema and _is_reactive_prop(ctx, cname, str(key)):
				props[key] = OpenUITypes.ReactiveAssign.new(val_ast.n, OpenUITypes.make_state_ref("$value"))
			elif val_ast.k == "StateRef":
				if with_schema:
					props[key] = ctx.get_state.call(val_ast.n) if ctx.get_state.is_valid() else null
				else:
					props[key] = val_ast
			else:
				props[key] = _eval_ast(val_ast, ctx, depth + 1, with_schema)

		var stmt_id: String = node.component_id if (not node.component_id.is_empty() and not node.component_id.contains(".")) else ""
		var el := OpenUITypes.ElementNode.new(cname, props, false, stmt_id, node.component_id, true)
		if with_schema:
			for key in props:
				var pv: Variant = props[key]
				if OpenUITypes.is_element_node(pv):
					props[key] = _eval_element_inline(pv, ctx, depth + 1)
				elif typeof(pv) == TYPE_ARRAY:
					var next_arr: Array = []
					for item in (pv as Array):
						next_arr.append(_eval_element_inline(item, ctx, depth + 1) if OpenUITypes.is_element_node(item) else item)
					props[key] = next_arr
		return el

	return null

static func _eval_args(node: OpenUITypes.AstNode, ctx: EvalContext, params: Array, depth: int) -> Dictionary:
	var named: Dictionary = node.mapped_props if node.has_mapped_props else OpenUIBuiltins.name_args(node.args, params)
	var out: Dictionary = {}
	for key in named:
		out[key] = _eval_ast(named[key], ctx, depth + 1, false)
	return out

static func _call_args(node: OpenUITypes.AstNode, ctx: EvalContext, params_schema: Dictionary, depth: int) -> Dictionary:
	var props: Dictionary = params_schema.get("properties", {}) if typeof(params_schema.get("properties", null)) == TYPE_DICTIONARY else {}
	var req_arr: Array = params_schema.get("required", []) if typeof(params_schema.get("required", null)) == TYPE_ARRAY else []
	var req_set: Dictionary = {}
	for r in req_arr:
		req_set[str(r)] = true

	var param_defs: Array = []
	for k in props:
		param_defs.append({ "name": str(k), "required": false })

	var args: Dictionary = _eval_args(node, ctx, param_defs, depth)
	var to_erase: Array = []
	for key in args:
		if args[key] == null and not req_set.has(str(key)):
			to_erase.append(key)
	for key in to_erase:
		args.erase(key)
	return args

static func _misses_required(args: Dictionary, params_schema: Dictionary) -> bool:
	var req_arr: Array = params_schema.get("required", []) if typeof(params_schema.get("required", null)) == TYPE_ARRAY else []
	var props: Dictionary = params_schema.get("properties", {}) if typeof(params_schema.get("properties", null)) == TYPE_DICTIONARY else {}
	for rk in req_arr:
		var key: String = str(rk)
		var val: Variant = args.get(key, null)
		if val == null and OpenUISentinels.is_undefined(OpenUISchemaValidator.get_schema_default_value(props.get(key, null))):
			return true
	return false

static func _check_value(value: Variant, schema: Variant, fn_name: String, path: String, ctx: EvalContext, strict: bool = false) -> Variant:
	var vctx: Dictionary = {
		"compiled_schema": ctx.compiled_schema,
		"errors": [],
		"partial": false,
		"current_statement_id": "",
	}
	var checked: Variant = OpenUISchemaValidator.validate_schema_value(value, schema, fn_name, path, vctx)
	var errs: Array = vctx["errors"]
	for e in errs:
		if ctx._report_error.is_valid():
			ctx._report_error.call("@%s: %s" % [fn_name, (e as OpenUITypes.OpenUIError).message])
	if strict and not errs.is_empty():
		return OpenUISentinels.invalid()
	return checked

static func _call_custom_function(
	fn_name: String,
	fn_entry: Variant,
	schema_def: Dictionary,
	node: OpenUITypes.AstNode,
	ctx: EvalContext,
	depth: int
) -> Variant:
	var fn_callable: Callable = Callable()
	var params_schema: Dictionary = schema_def.get("params", {}) if typeof(schema_def.get("params", null)) == TYPE_DICTIONARY else {}
	var returns_schema: Variant = schema_def.get("returns", null)

	if fn_entry is Callable:
		fn_callable = fn_entry
	elif typeof(fn_entry) == TYPE_DICTIONARY:
		var d: Dictionary = fn_entry
		if d.get("fn", null) is Callable:
			fn_callable = d["fn"]
		if params_schema.is_empty() and typeof(d.get("params", null)) == TYPE_DICTIONARY:
			params_schema = d["params"]
		if returns_schema == null and d.has("returns"):
			returns_schema = d["returns"]

	if not fn_callable.is_valid():
		return null

	var raw_args: Dictionary = _call_args(node, ctx, params_schema, depth)
	if _misses_required(raw_args, params_schema):
		return null
	var checked_args: Variant = _check_value(raw_args, params_schema, fn_name, "", ctx, false)
	if OpenUISentinels.is_invalid(checked_args):
		return null

	var result: Variant = fn_callable.call(checked_args)
	if returns_schema == null:
		return result
	var checked_ret: Variant = _check_value(result, returns_schema, fn_name, "/returns", ctx, false)
	if OpenUISentinels.is_invalid(checked_ret):
		return null
	return null if checked_ret == null else checked_ret

# ─── Action Plans & Custom Step Protection ───────────────────────────────────

static func own_steps(plan: OpenUITypes.ActionPlan) -> OpenUITypes.ActionPlan:
	var all_ok: bool = true
	for s in plan.steps:
		if not OpenUITypes.is_action_step(s):
			all_ok = false
			break
		var step: OpenUITypes.ActionStep = s
		if step.step_type == "custom_action" and not step.is_trusted_custom:
			all_ok = false
			break
	if all_ok:
		return plan
	var kept: Array = []
	for s in plan.steps:
		if OpenUITypes.is_action_step(s):
			var step: OpenUITypes.ActionStep = s
			if step.step_type != "custom_action" or step.is_trusted_custom:
				kept.append(step)
	return OpenUITypes.ActionPlan.new(kept)

static func _flatten_plans(values: Array) -> OpenUITypes.ActionPlan:
	var steps: Array = []
	for v in values:
		if OpenUITypes.is_action_plan(v):
			for s in (v as OpenUITypes.ActionPlan).steps:
				steps.append(s)
		elif OpenUITypes.is_action_step(v):
			steps.append(v)
		elif typeof(v) == TYPE_DICTIONARY:
			# Legacy JSON action objects ({type: "open_url", url: ...} / continue_conversation)
			# Plain dictionaries can NEVER spoof custom_action, run, set, or reset!
			var d: Dictionary = v
			var stype: String = str(d.get("type", ""))
			if stype == "open_url":
				var st := OpenUITypes.ActionStep.new("open_url")
				st.url = OpenUICoercion.to_js_string_or_empty(d.get("url", ""))
				steps.append(st)
			elif stype == "continue_conversation":
				var st := OpenUITypes.ActionStep.new("continue_conversation")
				st.message = OpenUICoercion.to_js_string_or_empty(d.get("message", ""))
				if d.has("context") and d["context"] != null:
					st.context = d["context"]
					st.has_context = true
				steps.append(st)
	return own_steps(OpenUITypes.ActionPlan.new(steps))

static func _eval_action_call(node: OpenUITypes.AstNode, ctx: EvalContext, depth: int) -> OpenUITypes.ActionPlan:
	var cname: String = node.name
	if cname == "Action":
		var list_val: Variant = _eval_ast(node.args[0], ctx, depth + 1, false) if not node.args.is_empty() else []
		return _flatten_plans(list_val if typeof(list_val) == TYPE_ARRAY else [])

	var step: OpenUITypes.ActionStep = null
	if cname == "ToAssistant" or cname == "OpenUrl":
		var def: Dictionary = OpenUIBuiltins.get_builtin_call_defs()[cname]
		var args: Dictionary = _eval_args(node, ctx, def["params"], depth)
		step = OpenUIBuiltins.eval_builtin_step(cname, args)
	else:
		step = _eval_lazy_step(cname, node.args)
	return OpenUITypes.ActionPlan.new([step] if step != null else [])

static func _eval_lazy_step(cname: String, args: Array) -> OpenUITypes.ActionStep:
	match cname:
		"Run":
			if args.is_empty():
				return null
			var ref_node: OpenUITypes.AstNode = args[0]
			if ref_node == null or ref_node.k != "RuntimeRef":
				return null
			var step := OpenUITypes.ActionStep.new("run")
			step.statement_id = ref_node.n
			step.ref_type = ref_node.ref_type
			return step
		"Set":
			if args.size() < 2:
				return null
			var var_node: OpenUITypes.AstNode = args[0]
			if var_node == null or var_node.k != "StateRef":
				return null
			var step := OpenUITypes.ActionStep.new("set")
			step.target = var_node.n
			step.value_ast = args[1]
			return step
		"Reset":
			var targets: Array = []
			for a in args:
				if OpenUITypes.is_ast_node(a) and (a as OpenUITypes.AstNode).k == "StateRef":
					targets.append((a as OpenUITypes.AstNode).n)
			if targets.is_empty():
				return null
			var step := OpenUITypes.ActionStep.new("reset")
			step.targets = targets
			return step
		_:
			return null

# ─── @Each loop variable substitution ────────────────────────────────────────

static func substitute_ref(
	node: OpenUITypes.AstNode,
	var_name: String,
	val: Variant,
	depth: int = 0,
	ctx: EvalContext = null,
	memo: Dictionary = {}
) -> OpenUITypes.AstNode:
	if node == null or depth > 128:
		return node
	if ctx != null and not _check_budget(ctx, depth):
		return node
	var memo_key: String = "%d:%s" % [node.get_instance_id(), var_name]
	if memo.has(memo_key):
		return memo[memo_key] as OpenUITypes.AstNode

	var result: OpenUITypes.AstNode = node
	match node.k:
		"Ref":
			result = OpenUITypes.to_literal_ast(val) if node.n == var_name else node
		"Member":
			if node.obj != null:
				var sub_obj: OpenUITypes.AstNode = substitute_ref(node.obj, var_name, val, depth + 1, ctx, memo)
				var matched_entry: bool = false
				if sub_obj.k == "Obj":
					for entry in sub_obj.entries:
						if entry[0] == node.field:
							result = entry[1]
							matched_entry = true
							break
				if not matched_entry:
					var copy := node.duplicate_shallow()
					copy.obj = sub_obj
					result = copy
		"Index":
			var copy := node.duplicate_shallow()
			copy.obj = substitute_ref(node.obj, var_name, val, depth + 1, ctx, memo)
			copy.index = substitute_ref(node.index, var_name, val, depth + 1, ctx, memo)
			result = copy
		"BinOp":
			var copy := node.duplicate_shallow()
			copy.left = substitute_ref(node.left, var_name, val, depth + 1, ctx, memo)
			copy.right = substitute_ref(node.right, var_name, val, depth + 1, ctx, memo)
			result = copy
		"UnaryOp":
			var copy := node.duplicate_shallow()
			copy.operand = substitute_ref(node.operand, var_name, val, depth + 1, ctx, memo)
			result = copy
		"Ternary":
			var copy := node.duplicate_shallow()
			copy.cond = substitute_ref(node.cond, var_name, val, depth + 1, ctx, memo)
			copy.then_branch = substitute_ref(node.then_branch, var_name, val, depth + 1, ctx, memo)
			copy.else_branch = substitute_ref(node.else_branch, var_name, val, depth + 1, ctx, memo)
			result = copy
		"Arr":
			var copy := node.duplicate_shallow()
			var els: Array = []
			for e in node.els:
				if ctx != null and ctx._budget_hit:
					break
				els.append(substitute_ref(e, var_name, val, depth + 1, ctx, memo))
			copy.els = els
			result = copy
		"Obj":
			var copy := node.duplicate_shallow()
			var entries: Array = []
			for entry in node.entries:
				if ctx != null and ctx._budget_hit:
					break
				entries.append([entry[0], substitute_ref(entry[1], var_name, val, depth + 1, ctx, memo)])
			copy.entries = entries
			result = copy
		"Comp":
			var copy := node.duplicate_shallow()
			var next_args: Array = []
			for a in node.args:
				if ctx != null and ctx._budget_hit:
					break
				next_args.append(substitute_ref(a, var_name, val, depth + 1, ctx, memo))
			copy.args = next_args
			if node.has_mapped_props:
				var next_mp: Dictionary = {}
				for k in node.mapped_props:
					if ctx != null and ctx._budget_hit:
						break
					next_mp[k] = substitute_ref(node.mapped_props[k], var_name, val, depth + 1, ctx, memo)
				copy.mapped_props = next_mp
				copy.has_mapped_props = true
			result = copy
		"Assign":
			var copy := node.duplicate_shallow()
			copy.value = substitute_ref(node.value, var_name, val, depth + 1, ctx, memo)
			result = copy
		_:
			result = node

	memo[memo_key] = result
	return result

static func _eval_each(args: Array, ctx: EvalContext, depth: int, with_schema: bool) -> Array:
	if args.size() < 3:
		return []
	var arr_val: Variant = _eval_ast(args[0], ctx, depth + 1, false)
	if typeof(arr_val) != TYPE_ARRAY:
		return []
	var var_arg: OpenUITypes.AstNode = args[1]
	var var_name: String = ""
	if var_arg != null:
		if var_arg.k == "Ref":
			var_name = var_arg.n
		elif var_arg.k == "Str":
			var_name = str(var_arg.v)
	if var_name.is_empty():
		return []

	var template: OpenUITypes.AstNode = args[2]
	var out: Array = []
	for item in (arr_val as Array):
		if not _check_budget(ctx, depth):
			break
		var substituted: OpenUITypes.AstNode = substitute_ref(template, var_name, item, depth + 1, ctx, {})
		if ctx._budget_hit:
			break
		var next_scope: Dictionary = ctx.extra_scope.duplicate()
		next_scope[var_name] = item
		var child_ctx: EvalContext = ctx.clone_with_scope(next_scope)
		var res: Variant = _eval_ast(substituted, child_ctx, depth + 1, with_schema)
		ctx.steps = child_ctx.steps
		ctx._budget_hit = child_ctx._budget_hit
		if with_schema and OpenUITypes.is_element_node(res):
			res = _eval_element_inline(res, child_ctx, depth + 1)
			ctx.steps = child_ctx.steps
			ctx._budget_hit = child_ctx._budget_hit
		child_ctx.dispose()
		out.append(res)
	return out

# ─── Tree & Prop Evaluation ──────────────────────────────────────────────────

static func strip_reactive_assign(value: Variant, ctx: EvalContext) -> Variant:
	if not OpenUITypes.is_reactive_assign(value):
		return value
	var ra: OpenUITypes.ReactiveAssign = value
	return ctx.get_state.call(ra.target) if ctx.get_state.is_valid() else null

static func _eval_prop_value(
	value: Variant,
	ctx: EvalContext,
	is_reactive: bool,
	depth: int,
	inline_mode: bool
) -> Variant:
	if value == null:
		return null
	var t: int = typeof(value)
	if t != TYPE_OBJECT and t != TYPE_ARRAY and t != TYPE_DICTIONARY:
		return value
	if not _check_budget(ctx, depth):
		return null

	if OpenUITypes.is_reactive_assign(value):
		if is_reactive:
			return value
		var ra: OpenUITypes.ReactiveAssign = value
		return ctx.get_state.call(ra.target) if ctx.get_state.is_valid() else null

	if OpenUITypes.is_ast_node(value):
		var ast: OpenUITypes.AstNode = value
		if ast.k == "StateRef" and is_reactive:
			return OpenUITypes.ReactiveAssign.new(ast.n, OpenUITypes.make_state_ref("$value"))
		var res: Variant = _eval_ast(ast, ctx, depth + 1, _has_schema_ctx(ctx))
		if OpenUITypes.is_element_node(res):
			return _eval_element_inline(res, ctx, depth + 1) if inline_mode else _eval_element_tree(res, ctx, depth + 1)
		if typeof(res) == TYPE_ARRAY:
			var next_arr: Array = []
			for item in (res as Array):
				if ctx._budget_hit:
					break
				if OpenUITypes.is_element_node(item):
					next_arr.append(_eval_element_inline(item, ctx, depth + 1) if inline_mode else _eval_element_tree(item, ctx, depth + 1))
				else:
					next_arr.append(item)
			return next_arr
		if OpenUITypes.is_reactive_assign(res) and not is_reactive:
			var ra: OpenUITypes.ReactiveAssign = res
			return ctx.get_state.call(ra.target) if ctx.get_state.is_valid() else null
		if OpenUITypes.is_action_plan(res):
			return own_steps(res)
		return res

	if t == TYPE_ARRAY:
		var out: Array = []
		for item in (value as Array):
			if ctx._budget_hit:
				break
			out.append(_eval_prop_value(item, ctx, is_reactive, depth + 1, inline_mode))
		return out

	if OpenUITypes.is_element_node(value):
		return _eval_element_inline(value, ctx, depth + 1) if inline_mode else _eval_element_tree(value, ctx, depth + 1)

	if OpenUITypes.is_action_plan(value):
		return own_steps(value)

	if t == TYPE_DICTIONARY:
		var d: Dictionary = value
		var needs_eval: bool = false
		for dv in d.values():
			var dt: int = typeof(dv)
			if dt == TYPE_OBJECT or dt == TYPE_ARRAY or dt == TYPE_DICTIONARY:
				needs_eval = true
				break
		if needs_eval:
			var out_d: Dictionary = {}
			for k in d:
				if ctx._budget_hit:
					break
				out_d[k] = _eval_prop_value(d[k], ctx, is_reactive, depth + 1, inline_mode)
			return out_d
		return d

	return value

static func _eval_element_inline(el: OpenUITypes.ElementNode, ctx: EvalContext, depth: int) -> OpenUITypes.ElementNode:
	if el == null:
		return null
	if not _check_budget(ctx, depth):
		return el
	if not el.has_dynamic_props:
		return el
	var memo_key: String = "%d:1" % el.get_instance_id()
	if ctx.element_memo.has(memo_key):
		return ctx.element_memo[memo_key] as OpenUITypes.ElementNode
	var evaluated: Dictionary = {}
	for key in el.props:
		if ctx._budget_hit:
			break
		var reactive: bool = _is_reactive_prop(ctx, el.type_name, str(key))
		evaluated[key] = _eval_prop_value(el.props[key], ctx, reactive, depth + 1, true)
	var out := el.duplicate_shallow()
	out.props = evaluated
	ctx.element_memo[memo_key] = out
	return out

static func _eval_element_tree(el: OpenUITypes.ElementNode, ctx: EvalContext, depth: int) -> OpenUITypes.ElementNode:
	if el == null:
		return null
	if not _check_budget(ctx, depth):
		return el
	if not el.has_dynamic_props:
		return el
	var memo_key: String = "%d:0" % el.get_instance_id()
	if ctx.element_memo.has(memo_key):
		return ctx.element_memo[memo_key] as OpenUITypes.ElementNode
	var evaluated: Dictionary = {}
	var prev_report: Callable = ctx._report_error
	var current_key: Array = [""] # mutable box for closure
	ctx._report_error = func(msg: String) -> void:
		var err := OpenUITypes.OpenUIError.new(
			"runtime",
			"runtime-error",
			'Evaluating prop "%s" on %s failed: %s' % [current_key[0], el.type_name, msg],
			el.statement_id,
			el.type_name,
			"",
			"",
			'Check the expression used for prop "%s"' % current_key[0]
		)
		ctx.errors.append(err)

	for prop_key in el.props:
		if ctx._budget_hit:
			break
		current_key[0] = str(prop_key)
		var reactive: bool = _is_reactive_prop(ctx, el.type_name, str(prop_key))
		evaluated[prop_key] = _eval_prop_value(el.props[prop_key], ctx, reactive, depth + 1, false)

	ctx._report_error = prev_report
	var out := el.duplicate_shallow()
	out.props = evaluated
	ctx.element_memo[memo_key] = out
	return out

## Evaluate all AST nodes in an ElementNode tree's props.
static func evaluate_element_props(el: OpenUITypes.ElementNode, ctx: EvalContext) -> OpenUITypes.ElementNode:
	if el == null:
		return null
	ctx.element_memo.clear()
	return _eval_element_tree(el, ctx, 0)

## Evaluate ParseResult.root or runtime ParseResult.root_expression.
static func evaluate_root(parse_result: OpenUITypes.ParseResult, ctx: EvalContext) -> OpenUITypes.ElementNode:
	if parse_result == null:
		return null
	ctx.memo.clear()
	ctx.element_memo.clear()
	if parse_result.root != null:
		return _eval_element_tree(parse_result.root, ctx, 0)
	if parse_result.root_expression == null:
		return null
	var value: Variant = _eval_ast(parse_result.root_expression, ctx, 0, _has_schema_ctx(ctx))
	if OpenUITypes.is_element_node(value):
		return _eval_element_tree(value, ctx, 0)
	var err := OpenUITypes.OpenUIError.new(
		"runtime",
		"no-root",
		"root does not evaluate to a component",
		"root"
	)
	ctx.errors.append(err)
	return null

# ─── Conformance Summarizer ──────────────────────────────────────────────────

static func _summarize_action_step(step: OpenUITypes.ActionStep, ctx: EvalContext) -> Dictionary:
	match step.step_type:
		"continue_conversation":
			var args: Array = [step.message]
			if step.has_context and step.context != null:
				args.append(_summarize_val(step.context, ctx))
			return { "action": "ToAssistant", "args": args }
		"open_url":
			return { "action": "OpenUrl", "args": [step.url] }
		"set":
			var val: Variant = _eval_ast(step.value_ast, ctx, 0, false) if step.value_ast != null else null
			return { "action": "Set", "args": [step.target, _summarize_val(val, ctx)] }
		"reset":
			return { "action": "Reset", "args": step.targets.duplicate() }
		"run":
			return { "action": "Run", "args": [step.statement_id] }
		_:
			var actions: Dictionary = ctx.compiled_schema.get("actions", {})
			var keys: Array = []
			if actions.has(step.action_name):
				var act_def: Dictionary = actions[step.action_name]
				var p_schema: Dictionary = act_def.get("params", {}) if typeof(act_def.get("params", null)) == TYPE_DICTIONARY else {}
				var props: Dictionary = p_schema.get("properties", {}) if typeof(p_schema.get("properties", null)) == TYPE_DICTIONARY else {}
				keys = props.keys()
			else:
				keys = step.params.keys()
			var args: Array = []
			for k in keys:
				args.append(_summarize_val(step.params.get(k, null), ctx))
			return { "action": step.action_name, "args": args }

static func _summarize_val(v: Variant, ctx: EvalContext, depth: int = 0) -> Variant:
	if v == null or OpenUISentinels.is_undefined(v) or depth > 128:
		return null
	if OpenUITypes.is_element_node(v):
		var el: OpenUITypes.ElementNode = v
		var out_props: Dictionary = {}
		for k in el.props:
			var sv: Variant = _summarize_val(el.props[k], ctx, depth + 1)
			if sv != null:
				out_props[k] = sv
		return { "type": el.type_name, "props": out_props }
	if OpenUITypes.is_action_plan(v):
		var plan: OpenUITypes.ActionPlan = v
		var act_list: Array = []
		for s in plan.steps:
			if OpenUITypes.is_action_step(s):
				act_list.append(_summarize_action_step(s, ctx))
		return { "actions": act_list }
	if OpenUITypes.is_reactive_assign(v):
		var ra: OpenUITypes.ReactiveAssign = v
		return { "$binding": ra.target }
	var t: int = typeof(v)
	if t == TYPE_ARRAY:
		var out: Array = []
		for item in (v as Array):
			out.append(_summarize_val(item, ctx, depth + 1))
		return out
	if t == TYPE_DICTIONARY:
		var d: Dictionary = v
		var out_d: Dictionary = {}
		for k in d:
			out_d[k] = _summarize_val(d[k], ctx, depth + 1)
		return out_d
	return v

## Produce canonical conformance JSON summary matching spec/fixtures/1.0/README.md.
static func summarize_for_conformance(
	parse_result: OpenUITypes.ParseResult,
	eval_root: Variant,
	ctx: EvalContext
) -> Dictionary:
	var all_error_objects: Array = []
	var all_errors_compact: Array = []

	for e in parse_result.errors:
		var oe: OpenUITypes.OpenUIError = e
		all_error_objects.append(oe.to_dict())
		var compact: Dictionary = { "code": oe.code }
		if not oe.statement_id.is_empty():
			compact["statementId"] = oe.statement_id
		all_errors_compact.append(compact)

	for e in ctx.errors:
		var oe: OpenUITypes.OpenUIError = e
		all_error_objects.append(oe.to_dict())
		var compact: Dictionary = { "code": oe.code }
		if not oe.statement_id.is_empty():
			compact["statementId"] = oe.statement_id
		all_errors_compact.append(compact)

	return {
		"root": _summarize_val(eval_root, ctx),
		"errors": all_errors_compact,
		"errorObjects": all_error_objects,
		"unresolved": parse_result.unresolved.duplicate(),
		"orphans": parse_result.orphans.duplicate(),
		"incomplete": parse_result.incomplete,
		"state": parse_result.state_declarations.duplicate(true),
	}
