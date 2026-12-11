class_name OpenUIMaterialize
extends RefCounted

## Single-pass schema-aware materialization, hoisting, reference resolution,
## cycle/orphan tracking, componentId stamping, state defaults & auto-declare,
## Query/Mutation extraction, and entry-point resolution.
## Exact parity with lang-core parser/materialize.ts + parser/parser.ts (buildResult).

const DEFAULT_ROOT_STATEMENT_ID: String = "root"
const MAX_STATE_DEFAULT_STEPS: int = 100000
const MAX_DYNAMIC_WALK_STEPS: int = 100000
const MAX_MATERIALIZE_STEPS: int = 200000

static var _prop_path_cache: Dictionary = {}

static func _prop_path(pname: String) -> String:
	var cached: Variant = _prop_path_cache.get(pname, null)
	if cached != null:
		return cached as String
	var p: String = "/" + pname
	if _prop_path_cache.size() < 2048:
		_prop_path_cache[pname] = p
	return p

static func empty_result(incomplete: bool = true, compiled_schema: Dictionary = {}) -> OpenUITypes.ParseResult:
	var r := OpenUITypes.ParseResult.new()
	r.incomplete = incomplete
	r.compiled_schema = compiled_schema
	return r

## Classify raw statement + expression AST into value / state / query / mutation.
## Checks Query/Mutation BEFORE StateVar so `$foo = Query(...)` classifies as query!
static func classify_statement(raw: OpenUITypes.RawStatement, expr: OpenUITypes.AstNode) -> OpenUITypes.Statement:
	if expr.k == "Comp" and expr.name == "Query":
		var st := OpenUITypes.Statement.new("query", raw.id, expr)
		st.call_callee = "Query"
		st.call_args = expr.args
		return st
	if expr.k == "Comp" and expr.name == "Mutation":
		var st := OpenUITypes.Statement.new("mutation", raw.id, expr)
		st.call_callee = "Mutation"
		st.call_args = expr.args
		return st
	if raw.id_token_type == OpenUITokens.STATE_VAR:
		return OpenUITypes.Statement.new("state", raw.id, expr)
	return OpenUITypes.Statement.new("value", raw.id, expr)

static func is_component_call(node: OpenUITypes.AstNode) -> bool:
	return (
		node != null
		and node.k == "Comp"
		and not node.fn
		and not OpenUIBuiltins.is_builtin(node.name)
		and not OpenUIBuiltins.is_reserved_call(node.name)
	)

static func contains_component(node: OpenUITypes.AstNode) -> bool:
	var found: Array = [false]
	OpenUITypes.walk_ast(node, func(cur: OpenUITypes.AstNode) -> void:
		if is_component_call(cur):
			found[0] = true
	)
	return found[0]

static func _only_builtin_functions(node: OpenUITypes.AstNode) -> bool:
	var ok: Array = [true]
	OpenUITypes.walk_ast(node, func(cur: OpenUITypes.AstNode) -> void:
		if cur.k == "Comp" and not OpenUIBuiltins.is_builtin_function(cur.name):
			ok[0] = false
	)
	return ok[0]

static func _stamp_ast_rec(node: OpenUITypes.AstNode, stmt_id: String, root_expr: OpenUITypes.AstNode, counter: Array, depth: int) -> void:
	if node == null or depth > 128:
		return
	match node.k:
		"Comp":
			if not node.fn and not OpenUIBuiltins.is_builtin(node.name) and not OpenUIBuiltins.is_reserved_call(node.name):
				if node == root_expr:
					node.component_id = stmt_id
				else:
					node.component_id = "%s.%d" % [stmt_id, int(counter[0])]
					counter[0] = int(counter[0]) + 1
			for a in node.args:
				_stamp_ast_rec(a, stmt_id, root_expr, counter, depth + 1)
			if node.has_mapped_props:
				for mk in node.mapped_props:
					_stamp_ast_rec(node.mapped_props[mk], stmt_id, root_expr, counter, depth + 1)
		"Arr":
			for e in node.els:
				_stamp_ast_rec(e, stmt_id, root_expr, counter, depth + 1)
		"Obj":
			for entry in node.entries:
				_stamp_ast_rec(entry[1], stmt_id, root_expr, counter, depth + 1)
		"BinOp":
			_stamp_ast_rec(node.left, stmt_id, root_expr, counter, depth + 1)
			_stamp_ast_rec(node.right, stmt_id, root_expr, counter, depth + 1)
		"UnaryOp":
			_stamp_ast_rec(node.operand, stmt_id, root_expr, counter, depth + 1)
		"Ternary":
			_stamp_ast_rec(node.cond, stmt_id, root_expr, counter, depth + 1)
			_stamp_ast_rec(node.then_branch, stmt_id, root_expr, counter, depth + 1)
			_stamp_ast_rec(node.else_branch, stmt_id, root_expr, counter, depth + 1)
		"Member":
			_stamp_ast_rec(node.obj, stmt_id, root_expr, counter, depth + 1)
		"Index":
			_stamp_ast_rec(node.obj, stmt_id, root_expr, counter, depth + 1)
			_stamp_ast_rec(node.index, stmt_id, root_expr, counter, depth + 1)
		"Assign":
			_stamp_ast_rec(node.value, stmt_id, root_expr, counter, depth + 1)

static func stamp_statement_ast(stmt_id: String, expr: OpenUITypes.AstNode) -> void:
	if expr == null or expr.stamped:
		return
	expr.stamped = true
	var counter: Array = [0]
	_stamp_ast_rec(expr, stmt_id, expr, counter, 0)

static func collect_state_refs_into(node: Variant, out_refs: Dictionary, depth: int = 0) -> void:
	if depth > 128 or not OpenUITypes.is_ast_node(node):
		return
	var cur: OpenUITypes.AstNode = node as OpenUITypes.AstNode
	match cur.k:
		"StateRef":
			out_refs[cur.n] = true
		"Comp":
			for a in cur.args:
				collect_state_refs_into(a, out_refs, depth + 1)
			if cur.has_mapped_props:
				for mk in cur.mapped_props:
					collect_state_refs_into(cur.mapped_props[mk], out_refs, depth + 1)
		"Arr":
			for e in cur.els:
				collect_state_refs_into(e, out_refs, depth + 1)
		"Obj":
			for entry in cur.entries:
				collect_state_refs_into(entry[1], out_refs, depth + 1)
		"BinOp":
			collect_state_refs_into(cur.left, out_refs, depth + 1)
			collect_state_refs_into(cur.right, out_refs, depth + 1)
		"UnaryOp":
			collect_state_refs_into(cur.operand, out_refs, depth + 1)
		"Ternary":
			collect_state_refs_into(cur.cond, out_refs, depth + 1)
			collect_state_refs_into(cur.then_branch, out_refs, depth + 1)
			collect_state_refs_into(cur.else_branch, out_refs, depth + 1)
		"Member":
			collect_state_refs_into(cur.obj, out_refs, depth + 1)
		"Index":
			collect_state_refs_into(cur.obj, out_refs, depth + 1)
			collect_state_refs_into(cur.index, out_refs, depth + 1)
		"Assign":
			collect_state_refs_into(cur.value, out_refs, depth + 1)

static func collect_query_deps(node: Variant) -> Array:
	if not OpenUITypes.is_ast_node(node):
		return []
	var refs: Dictionary = {}
	collect_state_refs_into(node, refs, 0)
	return refs.keys()

static func _collect_query_reads(nodes: Array) -> Array:
	var reads: Dictionary = {}
	for n in nodes:
		if not OpenUITypes.is_ast_node(n):
			continue
		OpenUITypes.walk_ast(n as OpenUITypes.AstNode, func(cur: OpenUITypes.AstNode) -> void:
			if cur.k == "RuntimeRef" and cur.ref_type == "query":
				reads[cur.n] = true
		)
	return reads.keys()

static func _find_query_cycles(queries: Array) -> Array:
	var order: Dictionary = {}
	var reads: Dictionary = {}
	for i in range(queries.size()):
		var q: OpenUITypes.QueryStatementInfo = queries[i]
		order[q.statement_id] = i
		reads[q.statement_id] = q.wait_for

	var done: Dictionary = {}
	var path: Array = []
	var cycles: Array = []

	for q in queries:
		var qid: String = (q as OpenUITypes.QueryStatementInfo).statement_id
		if not done.has(qid):
			_dfs_query_cycles(qid, order, reads, done, path, cycles)
	return cycles

static func _dfs_query_cycles(
	id: String,
	order: Dictionary,
	reads: Dictionary,
	done: Dictionary,
	path: Array,
	cycles: Array
) -> void:
	path.append(id)
	var deps: Array = reads.get(id, [])
	for dep in deps:
		var ds: String = str(dep)
		var at: int = path.find(ds)
		if at >= 0:
			var cyc: Array = path.slice(at)
			cyc.sort_custom(func(a: String, b: String) -> bool:
				return int(order.get(a, 0)) < int(order.get(b, 0))
			)
			cycles.append(cyc)
		elif reads.has(ds) and not done.has(ds):
			_dfs_query_cycles(ds, order, reads, done, path, cycles)
	path.pop_back()
	done[id] = true

static func _state_default(
	value: Variant,
	declared: Dictionary,
	depth: int = 0,
	memo: Dictionary = {},
	steps: Array = [0],
	ectx: OpenUIEvaluator.EvalContext = null
) -> Variant:
	if depth > 128:
		return null
	steps[0] = int(steps[0]) + 1
	if int(steps[0]) > MAX_STATE_DEFAULT_STEPS:
		return null
	if OpenUITypes.is_ast_node(value):
		var ast: OpenUITypes.AstNode = value
		var ast_id: int = ast.get_instance_id()
		if memo.has(ast_id):
			return memo[ast_id]
		if _only_builtin_functions(ast):
			var eval_ctx: OpenUIEvaluator.EvalContext = ectx
			var owns_ctx: bool = false
			if eval_ctx == null:
				eval_ctx = OpenUIEvaluator.EvalContext.new()
				eval_ctx.get_state = func(name: String) -> Variant:
					return declared.get(name, null)
				eval_ctx.resolve_ref = func(_name: String) -> Variant:
					return null
				owns_ctx = true
			var res: Variant = OpenUIEvaluator.evaluate(ast, eval_ctx)
			if owns_ctx:
				eval_ctx.dispose()
			memo[ast_id] = res
			return res
		memo[ast_id] = null
		return null
	if typeof(value) == TYPE_ARRAY:
		var out: Array = []
		for item in (value as Array):
			if int(steps[0]) > MAX_STATE_DEFAULT_STEPS:
				break
			out.append(_state_default(item, declared, depth + 1, memo, steps, ectx))
		return out
	if typeof(value) == TYPE_DICTIONARY:
		var d: Dictionary = value
		var out_d: Dictionary = {}
		for k in d:
			if int(steps[0]) > MAX_STATE_DEFAULT_STEPS:
				break
			out_d[k] = _state_default(d[k], declared, depth + 1, memo, steps, ectx)
		return out_d
	return value

# ─── Dynamic prop detection & statementId tagging ────────────────────────────

static func _contains_dynamic_rec(v: Variant, depth: int, steps: Array) -> bool:
	var t: int = typeof(v)
	if t == TYPE_NIL or t == TYPE_BOOL or t == TYPE_INT or t == TYPE_FLOAT or t == TYPE_STRING or depth > 128:
		return false
	steps[0] = int(steps[0]) + 1
	if int(steps[0]) > MAX_DYNAMIC_WALK_STEPS:
		return false
	if t == TYPE_OBJECT:
		if OpenUITypes.is_ast_node(v):
			return true
		if OpenUITypes.is_element_node(v):
			return (v as OpenUITypes.ElementNode).has_dynamic_props
		return false
	if t == TYPE_ARRAY:
		for item in (v as Array):
			if int(steps[0]) > MAX_DYNAMIC_WALK_STEPS:
				return false
			if _contains_dynamic_rec(item, depth + 1, steps):
				return true
		return false
	if t == TYPE_DICTIONARY:
		var d: Dictionary = v
		if d.has("steps") and typeof(d["steps"]) == TYPE_ARRAY:
			return true
		for dk in d:
			if int(steps[0]) > MAX_DYNAMIC_WALK_STEPS:
				return false
			if _contains_dynamic_rec(d[dk], depth + 1, steps):
				return true
		return false
	return false

static func contains_dynamic_value(v: Variant, depth: int = 0, steps: Array = []) -> bool:
	var t: int = typeof(v)
	if t == TYPE_NIL or t == TYPE_BOOL or t == TYPE_INT or t == TYPE_FLOAT or t == TYPE_STRING or depth > 128:
		return false
	if t == TYPE_OBJECT:
		if OpenUITypes.is_ast_node(v):
			return true
		if OpenUITypes.is_element_node(v):
			return (v as OpenUITypes.ElementNode).has_dynamic_props
		return false
	var st: Array = steps if not steps.is_empty() else [0]
	return _contains_dynamic_rec(v, depth, st)

static func with_statement_id(el: OpenUITypes.ElementNode, id: String) -> OpenUITypes.ElementNode:
	if el.statement_id.is_empty() or el.statement_id == id:
		el.statement_id = id
		return el
	var copy := el.duplicate_shallow()
	copy.statement_id = id
	return copy

static func _get_cdefs(ctx: Dictionary) -> Dictionary:
	if ctx.has("cdefs"):
		return ctx["cdefs"]
	return OpenUIBuiltins.get_call_defs(ctx.get("compiled_schema", {}))

static func _get_comps(ctx: Dictionary) -> Dictionary:
	if ctx.has("comps"):
		return ctx["comps"]
	return (ctx.get("compiled_schema", {}) as Dictionary).get("components", {})

static func _is_runtime_call(name: String, ctx: Dictionary) -> bool:
	var cdefs: Dictionary = _get_cdefs(ctx)
	return cdefs.has(name) or OpenUIBuiltins.is_reserved_call(name)

# ─── Reference resolution (hoisting + memoization + cycle tracking) ──────────

static func _resolve_ref(name: String, ctx: Dictionary, mode: String, depth: int, scoped_refs: Dictionary = {}) -> Variant:
	var steps: int = int(ctx.get("steps", 0)) + 1
	ctx["steps"] = steps
	if steps > MAX_MATERIALIZE_STEPS:
		return OpenUITypes.make_ph(name) if mode == "expr" else null
	var visited: Dictionary = ctx["visited"]
	var syms: Dictionary = ctx["syms"]
	if visited.has(name):
		ctx["cycle_hits"] = int(ctx.get("cycle_hits", 0)) + 1
		(ctx["unres"] as Array).append(name)
		return OpenUITypes.make_ph(name) if mode == "expr" else null
	if not syms.has(name) or depth > 128:
		(ctx["unres"] as Array).append(name)
		return OpenUITypes.make_ph(name) if mode == "expr" else null

	var target: OpenUITypes.AstNode = syms[name]
	var streaming_fast: bool = bool(ctx.get("streaming_fast", false))
	if not streaming_fast:
		var unreached: Dictionary = ctx["unreached"]
		unreached.erase(name)

	if target.k == "Comp" and OpenUIBuiltins.is_reserved_call(target.name):
		var ref_type: String = "mutation" if target.name == "Mutation" else "query"
		return OpenUITypes.make_runtime_ref(name, ref_type)

	var use_mat_cache: bool = ctx.has("mat_cache")
	var is_pending: bool = false
	if use_mat_cache:
		var pending_ids: Dictionary = ctx["pending_ids"]
		is_pending = pending_ids.has(name)
		if is_pending:
			ctx["pending_hits"] = int(ctx["pending_hits"]) + 1
		elif mode == "value":
			var mat_cache: Dictionary = ctx["mat_cache"]
			if mat_cache.has(name):
				return mat_cache[name]

	var scope_sig: String = ""
	if mode == "expr" and not scoped_refs.is_empty():
		var skeys: Array = scoped_refs.keys()
		skeys.sort()
		scope_sig = "|" + ",".join(PackedStringArray(skeys))
	var key: String = "%s:%s%s" % [mode, name, scope_sig]
	var memo: Dictionary = ctx["memo"]
	if memo.has(key):
		if use_mat_cache and (ctx["impure_memo"] as Dictionary).has(key):
			ctx["pending_hits"] = int(ctx["pending_hits"]) + 1
		return memo[key]

	visited[name] = true
	var prev_stmt: String = str(ctx.get("current_statement_id", ""))
	ctx["current_statement_id"] = name
	var cycle_hits_before: int = int(ctx.get("cycle_hits", 0))
	var unres_before: int = (ctx["unres"] as Array).size()
	var pending_before: int = int(ctx.get("pending_hits", 0))
	var prev_partial: bool = bool(ctx.get("partial", false))
	if use_mat_cache:
		ctx["partial"] = bool(ctx["stream_was_incomplete"]) if is_pending else false

	var value: Variant = materialize_value(target, ctx, depth) if mode == "value" else _materialize_expr_internal(target, ctx, scoped_refs, depth)
	if mode == "value" and OpenUITypes.is_element_node(value):
		value = with_statement_id(value, name)

	var no_cycles: bool = int(ctx.get("cycle_hits", 0)) == cycle_hits_before
	if no_cycles:
		memo[key] = value

	if use_mat_cache:
		ctx["partial"] = prev_partial
		var is_pure: bool = (
			not is_pending
			and no_cycles
			and (ctx["unres"] as Array).size() == unres_before
			and int(ctx.get("pending_hits", 0)) == pending_before
			and int(ctx.get("steps", 0)) <= MAX_MATERIALIZE_STEPS
		)
		if is_pure and mode == "value":
			(ctx["mat_cache"] as Dictionary)[name] = value
		elif not is_pure:
			(ctx["impure_memo"] as Dictionary)[key] = true

	ctx["current_statement_id"] = prev_stmt
	visited.erase(name)
	return value

# ─── Function & action call argument validation at parse time ────────────────

static func _map_call_args(name: String, args: Array, def: Dictionary, ctx: Dictionary) -> Variant:
	var params: Array = def.get("params", [])
	if args.size() > params.size():
		OpenUISchemaValidator.push_validation_issue(ctx, name, "", {
			"code": "excess-args",
			"declared": params.size(),
			"got": args.size(),
		})
	var mapped: Dictionary = OpenUIBuiltins.name_args(args, params)
	var invalid: bool = false
	var errors_before: int = (ctx["errors"] as Array).size()

	for p in params:
		var pname: String = str(p["name"])
		var has_arg: bool = mapped.has(pname)
		var arg_ast: OpenUITypes.AstNode = mapped[pname] if has_arg else null
		var lit: Variant = OpenUITypes.literal_value(arg_ast) if has_arg else null
		if has_arg and OpenUISentinels.is_undefined(lit):
			continue # dynamic expression — validate at runtime
		if lit == null:
			var req: bool = bool(p.get("required", false))
			var def_val: Variant = p.get("default_value", OpenUISentinels.undefined())
			if not req or not OpenUISentinels.is_undefined(def_val):
				continue
			OpenUISchemaValidator.push_validation_issue(ctx, name, "/%s" % pname, {
				"code": "null-required" if has_arg else "missing-required",
				"signature": OpenUISchemaValidator.build_params_signature(name, params),
			})
			invalid = true
			continue

		var next: Variant = OpenUISchemaValidator.validate_schema_value(lit, p.get("schema", null), name, "/%s" % pname, ctx)
		if OpenUISentinels.is_invalid(next):
			next = OpenUISchemaValidator.resolve_invalid_value(bool(p.get("required", false)), p.get("default_value", OpenUISentinels.undefined()))
		if OpenUISentinels.is_invalid(next):
			invalid = true
		elif OpenUISentinels.is_undefined(next):
			mapped.erase(pname)
		elif not (is_same(next, lit) and typeof(next) == typeof(lit)):
			mapped[pname] = OpenUITypes.to_literal_ast(next)

	if str(def.get("kind", "")) == "action" and (ctx["errors"] as Array).size() > errors_before:
		invalid = true
	return null if invalid else mapped

static func _materialize_call(node: OpenUITypes.AstNode, ctx: Dictionary, mat_arg: Callable) -> OpenUITypes.AstNode:
	var next_args: Array = []
	for a in node.args:
		next_args.append(mat_arg.call(a))
	var cdefs: Dictionary = _get_cdefs(ctx)
	var def: Variant = cdefs.get(node.name, null)
	if typeof(def) != TYPE_DICTIONARY or bool((def as Dictionary).get("lazy", false)):
		var copy := node.duplicate_shallow()
		copy.args = next_args
		return copy

	var def_d: Dictionary = def
	var mapped_props: Variant = (
		OpenUIBuiltins.name_args(next_args, def_d.get("params", []))
		if bool(def_d.get("builtin", false))
		else _map_call_args(node.name, next_args, def_d, ctx)
	)
	if mapped_props != null:
		var copy := node.duplicate_shallow()
		copy.args = next_args
		copy.mapped_props = mapped_props
		copy.has_mapped_props = true
		return copy

	if str(def_d.get("kind", "")) == "action":
		var empty_action := OpenUITypes.AstNode.new("Comp")
		empty_action.name = "Action"
		var empty_arr := OpenUITypes.AstNode.new("Arr")
		empty_arr.els = []
		empty_action.args = [empty_arr]
		return empty_action
	return OpenUITypes.make_null()

static func _materialize_lazy_builtin(node: OpenUITypes.AstNode, ctx: Dictionary, scoped_refs: Dictionary, depth: int) -> OpenUITypes.AstNode:
	var cdefs: Dictionary = _get_cdefs(ctx)
	var def: Variant = cdefs.get(node.name, null)
	if typeof(def) != TYPE_DICTIONARY:
		return null
	var def_d: Dictionary = def
	if str(def_d.get("kind", "")) != "function" or not bool(def_d.get("lazy", false)) or node.args.size() < 3:
		return null
	var var_arg: OpenUITypes.AstNode = node.args[1]
	var var_name: String = ""
	if var_arg != null:
		if var_arg.k == "Ref":
			var_name = var_arg.n
		elif var_arg.k == "Str":
			var_name = str(var_arg.v)
	if var_name.is_empty():
		return null

	var next_scoped: Dictionary = scoped_refs.duplicate()
	next_scoped[var_name] = true
	var recursed: Array = []
	for i in range(node.args.size()):
		if i == 1:
			recursed.append(node.args[i])
		else:
			recursed.append(_materialize_expr_internal(node.args[i], ctx, next_scoped, depth + 1))
	var copy := node.duplicate_shallow()
	copy.args = recursed
	return copy

# ─── Expression materialization ──────────────────────────────────────────────

static func _materialize_expr_internal(node: OpenUITypes.AstNode, ctx: Dictionary, scoped_refs: Dictionary, depth: int) -> OpenUITypes.AstNode:
	if node == null or depth > 128:
		return node
	var steps: int = int(ctx.get("steps", 0)) + 1
	ctx["steps"] = steps
	if steps > MAX_MATERIALIZE_STEPS:
		return node
	match node.k:
		"Ref":
			if scoped_refs.has(node.n):
				return node
			var resolved: Variant = _resolve_ref(node.n, ctx, "expr", depth + 1, scoped_refs)
			return resolved if OpenUITypes.is_ast_node(resolved) else OpenUITypes.make_null()

		"Ph":
			return node

		"Comp":
			if node.fn and not _is_runtime_call(node.name, ctx):
				OpenUISchemaValidator.push_validation_issue(ctx, node.name, "", { "code": "unknown-function" })
				return OpenUITypes.make_null()
			var lazy: OpenUITypes.AstNode = _materialize_lazy_builtin(node, ctx, scoped_refs, depth)
			if lazy != null:
				return lazy
			if _is_runtime_call(node.name, ctx):
				return _materialize_call(node, ctx, func(a: OpenUITypes.AstNode) -> OpenUITypes.AstNode:
					return _materialize_expr_internal(a, ctx, scoped_refs, depth + 1)
				)
			var recursed: Array = []
			for a in node.args:
				recursed.append(_materialize_expr_internal(a, ctx, scoped_refs, depth + 1))
			var comps: Dictionary = _get_comps(ctx)
			if comps.has(node.name):
				var params: Array = comps[node.name]["params"]
				var mp: Dictionary = {}
				var limit: int = mini(params.size(), recursed.size())
				for i in range(limit):
					mp[params[i]["name"]] = recursed[i]
				var copy := node.duplicate_shallow()
				copy.args = recursed
				copy.mapped_props = mp
				copy.has_mapped_props = true
				return copy
			OpenUISchemaValidator.push_validation_issue(ctx, node.name, "", {
				"code": "unknown-component",
				"available": comps.keys(),
			})
			var copy := node.duplicate_shallow()
			copy.args = recursed
			return copy

		"Arr":
			var copy := node.duplicate_shallow()
			var next_els: Array = []
			for e in node.els:
				next_els.append(_materialize_expr_internal(e, ctx, scoped_refs, depth + 1))
			copy.els = next_els
			return copy

		"Obj":
			var copy := node.duplicate_shallow()
			var next_entries: Array = []
			for entry in node.entries:
				next_entries.append([entry[0], _materialize_expr_internal(entry[1], ctx, scoped_refs, depth + 1)])
			copy.entries = next_entries
			return copy

		"BinOp":
			var copy := node.duplicate_shallow()
			copy.left = _materialize_expr_internal(node.left, ctx, scoped_refs, depth + 1)
			copy.right = _materialize_expr_internal(node.right, ctx, scoped_refs, depth + 1)
			return copy

		"UnaryOp":
			var copy := node.duplicate_shallow()
			copy.operand = _materialize_expr_internal(node.operand, ctx, scoped_refs, depth + 1)
			return copy

		"Ternary":
			var copy := node.duplicate_shallow()
			copy.cond = _materialize_expr_internal(node.cond, ctx, scoped_refs, depth + 1)
			copy.then_branch = _materialize_expr_internal(node.then_branch, ctx, scoped_refs, depth + 1)
			copy.else_branch = _materialize_expr_internal(node.else_branch, ctx, scoped_refs, depth + 1)
			return copy

		"Member":
			var copy := node.duplicate_shallow()
			copy.obj = _materialize_expr_internal(node.obj, ctx, scoped_refs, depth + 1)
			return copy

		"Index":
			var copy := node.duplicate_shallow()
			copy.obj = _materialize_expr_internal(node.obj, ctx, scoped_refs, depth + 1)
			copy.index = _materialize_expr_internal(node.index, ctx, scoped_refs, depth + 1)
			return copy

		"Assign":
			var copy := node.duplicate_shallow()
			copy.value = _materialize_expr_internal(node.value, ctx, scoped_refs, depth + 1)
			return copy

		_:
			return node

static func materialize_expr(node: OpenUITypes.AstNode, ctx: Dictionary, depth: int = 0) -> OpenUITypes.AstNode:
	return _materialize_expr_internal(node, ctx, {}, depth)

# ─── Value materialization ───────────────────────────────────────────────────

static func materialize_value(node: OpenUITypes.AstNode, ctx: Dictionary, depth: int = 0) -> Variant:
	if node == null or depth > 128:
		return null
	match node.k:
		"Ref":
			return _resolve_ref(node.n, ctx, "value", depth + 1)
		"Str", "Num", "Bool":
			return node.v
		"Null", "Ph":
			return null

		"Arr":
			var items: Array = []
			for e in node.els:
				var ea: OpenUITypes.AstNode = e
				if ea.k == "Ph":
					continue
				var val: Variant = materialize_value(ea, ctx, depth + 1)
				if val == null and (ea.k == "Comp" or ea.k == "Ref"):
					continue
				items.append(val)
			return items

		"Obj":
			var out: Dictionary = {}
			for entry in node.entries:
				out[entry[0]] = materialize_value(entry[1], ctx, depth + 1)
			return out

		"Comp":
			var cname: String = node.name
			var args: Array = node.args

			if node.fn and not _is_runtime_call(cname, ctx):
				OpenUISchemaValidator.push_validation_issue(ctx, cname, "", { "code": "unknown-function" })
				return null

			if OpenUIBuiltins.is_reserved_call(cname):
				OpenUISchemaValidator.push_validation_issue(ctx, cname, "", { "code": "inline-reserved" })
				return null

			if _is_runtime_call(cname, ctx):
				var lazy: OpenUITypes.AstNode = _materialize_lazy_builtin(node, ctx, {}, depth)
				if lazy != null:
					return lazy
				return _materialize_call(node, ctx, func(a: OpenUITypes.AstNode) -> OpenUITypes.AstNode:
					return materialize_expr(a, ctx, depth + 1)
				)

			var comps: Dictionary = _get_comps(ctx)
			if not comps.has(cname):
				OpenUISchemaValidator.push_validation_issue(ctx, cname, "", {
					"code": "unknown-component",
					"available": comps.keys(),
				})
				return null

			var def_params: Array = comps[cname]["params"]
			var props: Dictionary = {}
			var drop_component: bool = false
			var limit: int = mini(def_params.size(), args.size())

			for i in range(limit):
				var param: Dictionary = def_params[i]
				var pname: String = str(param["name"])
				var val: Variant = materialize_value(args[i], ctx, depth + 1)
				props[pname] = val
				var pschema: Variant = param.get("schema", null)
				if pschema == null:
					continue
				var next: Variant = OpenUISchemaValidator.validate_schema_value(val, pschema, cname, _prop_path(pname), ctx)
				if OpenUISentinels.is_invalid(next):
					next = OpenUISchemaValidator.resolve_invalid_value(
						bool(param.get("required", false)),
						param.get("default_value", OpenUISentinels.undefined())
					)
					if OpenUISentinels.is_invalid(next):
						drop_component = true
					elif OpenUISentinels.is_undefined(next):
						props.erase(pname)
				if not OpenUISentinels.is_invalid(next) and not OpenUISentinels.is_undefined(next):
					props[pname] = next

			if args.size() > def_params.size():
				OpenUISchemaValidator.push_validation_issue(ctx, cname, "", {
					"code": "excess-args",
					"declared": def_params.size(),
					"got": args.size(),
				})

			# Validate required props — try default_value first before dropping
			var still_invalid: Array = []
			for p in def_params:
				if not bool(p.get("required", false)):
					continue
				var pname: String = str(p["name"])
				if not props.has(pname) or props[pname] == null:
					var dval: Variant = p.get("default_value", OpenUISentinels.undefined())
					if not OpenUISentinels.is_undefined(dval):
						props[pname] = dval
					else:
						still_invalid.append(p)

			if not still_invalid.is_empty():
				var sig: String = OpenUISchemaValidator.build_params_signature(cname, def_params)
				for p in still_invalid:
					var pname: String = str(p["name"])
					OpenUISchemaValidator.push_validation_issue(ctx, cname, _prop_path(pname), {
						"code": "null-required" if props.has(pname) else "missing-required",
						"signature": sig,
					})
				return null

			if drop_component:
				return null

			var has_dyn: bool = false
			for pk in props:
				if contains_dynamic_value(props[pk]):
					has_dyn = true
					break

			return OpenUITypes.ElementNode.new(
				cname,
				props,
				bool(ctx.get("partial", false)),
				"",
				node.component_id,
				has_dyn
			)

		_:
			if OpenUITypes.is_runtime_expr(node):
				return materialize_expr(node, ctx, depth + 1)
			return node

# ─── Entry point & ParseResult builder ───────────────────────────────────────

static func _pick_entry(stmt_map: Dictionary, root_name: String) -> Dictionary:
	if stmt_map.has(DEFAULT_ROOT_STATEMENT_ID):
		return { "found": true, "id": DEFAULT_ROOT_STATEMENT_ID, "fallback": false }
	if not root_name.is_empty():
		for id in stmt_map:
			var stmt: OpenUITypes.Statement = stmt_map[id]
			if stmt.kind == "value" and is_component_call(stmt.expr) and stmt.expr.name == root_name:
				return { "found": true, "id": str(id), "fallback": true }
	return { "found": false, "id": "", "fallback": false }

static func _resolves_to_component_call(node: OpenUITypes.AstNode, syms: Dictionary) -> bool:
	var seen: Dictionary = {}
	var cur: OpenUITypes.AstNode = node
	while cur != null and cur.k == "Ref" and not seen.has(cur.n):
		seen[cur.n] = true
		cur = syms.get(cur.n, null)
	return is_component_call(cur)

static func _extract_single_statement(
	stmt: OpenUITypes.Statement,
	ctx: Dictionary,
	state_declarations: Dictionary,
	queries: Array,
	mutations: Array
) -> void:
	match stmt.kind:
		"state":
			var mat_val: Variant = materialize_value(stmt.expr, ctx)
			var mt: int = typeof(mat_val)
			if mt == TYPE_NIL or mt == TYPE_BOOL or mt == TYPE_INT or mt == TYPE_FLOAT or mt == TYPE_STRING:
				state_declarations[stmt.id] = mat_val
			else:
				var state_ectx := OpenUIEvaluator.EvalContext.new()
				state_ectx.get_state = func(name: String) -> Variant:
					return state_declarations.get(name, null)
				state_ectx.resolve_ref = func(_name: String) -> Variant:
					return null
				state_declarations[stmt.id] = _state_default(mat_val, state_declarations, 0, {}, [0], state_ectx)
				state_ectx.dispose()
		"query":
			var prev_id: String = str(ctx.get("current_statement_id", ""))
			ctx["current_statement_id"] = stmt.id
			var qargs: Array = []
			for a in stmt.call_args:
				qargs.append(materialize_expr(a, ctx))
			ctx["current_statement_id"] = prev_id

			var info := OpenUITypes.QueryStatementInfo.new()
			info.statement_id = stmt.id
			info.tool_ast = qargs[0] if qargs.size() > 0 else null
			info.args_ast = qargs[1] if qargs.size() > 1 else null
			info.defaults_ast = qargs[2] if qargs.size() > 2 else null
			info.refresh_ast = qargs[3] if qargs.size() > 3 else null
			info.deps = collect_query_deps(info.args_ast)
			info.wait_for = _collect_query_reads([info.tool_ast, info.args_ast])
			info.complete = true
			queries.append(info)
		"mutation":
			var prev_id: String = str(ctx.get("current_statement_id", ""))
			ctx["current_statement_id"] = stmt.id
			var margs: Array = []
			for a in stmt.call_args:
				margs.append(materialize_expr(a, ctx))
			ctx["current_statement_id"] = prev_id

			var minfo := OpenUITypes.MutationStatementInfo.new()
			minfo.statement_id = stmt.id
			minfo.tool_ast = margs[0] if margs.size() > 0 else null
			minfo.args_ast = margs[1] if margs.size() > 1 else null
			mutations.append(minfo)

static func _extract_statements(
	stmts: Array,
	ctx: Dictionary,
	partial_ref: Dictionary,
	stream_opts: Dictionary = {}
) -> Dictionary:
	var state_declarations: Dictionary = {}
	var queries: Array = []
	var mutations: Array = []
	var streaming_fast: bool = bool(ctx.get("streaming_fast", false))
	var has_fast_meta: bool = stream_opts.has("completed_auto_vars")

	if has_fast_meta:
		var c_states: Array = stream_opts["completed_state_stmts"]
		var c_queries: Array = stream_opts["completed_query_stmts"]
		var c_mutations: Array = stream_opts["completed_mutation_stmts"]
		var p_stmts: Array = stream_opts["pending_stmts_list"]
		for s in c_states:
			_extract_single_statement(s as OpenUITypes.Statement, ctx, state_declarations, queries, mutations)
		for s in c_queries:
			_extract_single_statement(s as OpenUITypes.Statement, ctx, state_declarations, queries, mutations)
		for s in c_mutations:
			_extract_single_statement(s as OpenUITypes.Statement, ctx, state_declarations, queries, mutations)
		for s in p_stmts:
			var st: OpenUITypes.Statement = s
			if st.kind != "value":
				_extract_single_statement(st, ctx, state_declarations, queries, mutations)
	else:
		for s in stmts:
			var stmt: OpenUITypes.Statement = s
			if stmt.kind != "value":
				_extract_single_statement(stmt, ctx, state_declarations, queries, mutations)

	# Detect query dependency cycles (skip mid-stream when queries won't execute yet)
	if not queries.is_empty() and not streaming_fast:
		var cycles: Array = _find_query_cycles(queries)
		var cycled_ids: Dictionary = {}
		for cycle in cycles:
			for cid in (cycle as Array):
				cycled_ids[str(cid)] = true
			var prev_id: String = str(ctx.get("current_statement_id", ""))
			ctx["current_statement_id"] = str((cycle as Array)[0])
			OpenUISchemaValidator.push_validation_issue(ctx, "Query", "", {
				"code": "query-cycle",
				"cycle": cycle,
			})
			ctx["current_statement_id"] = prev_id
		for q in queries:
			var qi: OpenUITypes.QueryStatementInfo = q
			if cycled_ids.has(qi.statement_id):
				qi.has_cycle = true

	# Auto-declare any $var referenced in statements but not explicitly declared -> null default
	var pref_name: String = str(partial_ref.get("name", ""))
	var pref_stmts: Dictionary = partial_ref.get("stmts", {})
	if has_fast_meta:
		var completed_auto: Dictionary = stream_opts["completed_auto_vars"]
		for ds in completed_auto:
			if not state_declarations.has(ds):
				state_declarations[ds] = null
		var p_stmts: Array = stream_opts["pending_stmts_list"]
		if not p_stmts.is_empty():
			for s in p_stmts:
				var stmt: OpenUITypes.Statement = s
				var p_refs: Dictionary = {}
				if stmt.kind == "state" or stmt.kind == "value":
					collect_state_refs_into(stmt.expr, p_refs, 0)
				elif stmt.kind == "query" or stmt.kind == "mutation":
					for a in stmt.call_args:
						collect_state_refs_into(a, p_refs, 0)
				for ds in p_refs:
					if not pref_name.is_empty() and ds == pref_name and pref_stmts.has(stmt):
						continue
					if not state_declarations.has(ds):
						state_declarations[ds] = null
	else:
		var all_refs: Dictionary = {}
		for s in stmts:
			var stmt: OpenUITypes.Statement = s
			all_refs.clear()
			if stmt.kind == "state" or stmt.kind == "value":
				collect_state_refs_into(stmt.expr, all_refs, 0)
			elif stmt.kind == "query" or stmt.kind == "mutation":
				for a in stmt.call_args:
					collect_state_refs_into(a, all_refs, 0)
			for ds in all_refs:
				if not pref_name.is_empty() and ds == pref_name and pref_stmts.has(stmt):
					continue
				if not state_declarations.has(ds):
					state_declarations[ds] = null

	return {
		"state_declarations": state_declarations,
		"queries": queries,
		"mutations": mutations,
	}

static func build_result(
	stmt_map: Dictionary,
	typed_stmts: Array,
	was_incomplete: bool,
	stmt_count: int,
	compiled_schema: Dictionary,
	raw_code: String = "",
	partial_ref: Dictionary = {},
	stream_opts: Dictionary = {}
) -> OpenUITypes.ParseResult:
	var root_name: String = str(compiled_schema.get("root", ""))
	var entry: Dictionary = _pick_entry(stmt_map, root_name)
	var has_entry: bool = bool(entry["found"])
	var entry_id: String = str(entry["id"])
	var streaming_fast: bool = bool(stream_opts.get("streaming_fast", false))

	# Build (or reuse pre-stamped) symbol table
	var syms: Dictionary
	if stream_opts.has("syms"):
		syms = stream_opts["syms"]
	else:
		syms = {}
		for id in stmt_map:
			var stmt: OpenUITypes.Statement = stmt_map[id]
			var expr: OpenUITypes.AstNode = stmt.expr
			syms[id] = expr
			if expr != null and not expr.stamped:
				stamp_statement_ast(str(id), expr)

	var unres: Array = []
	var errors: Array = []
	var unreached: Dictionary = {}
	if not streaming_fast:
		for id in stmt_map:
			var sid: String = str(id)
			if has_entry and sid == entry_id:
				continue
			var stmt: OpenUITypes.Statement = stmt_map[id]
			if stmt.kind == "state" or stmt.kind == "query" or stmt.kind == "mutation":
				continue
			unreached[sid] = true

	var cdefs: Dictionary = OpenUIBuiltins.get_call_defs(compiled_schema)
	var comps: Dictionary = compiled_schema.get("components", {})

	var use_mat_cache: bool = streaming_fast and stream_opts.has("mat_cache")
	var pending_ids: Dictionary = stream_opts.get("pending_ids", {}) if use_mat_cache else {}
	var entry_is_pending: bool = use_mat_cache and has_entry and pending_ids.has(entry_id)
	var initial_partial: bool = was_incomplete if (not use_mat_cache or entry_is_pending) else false

	var ctx: Dictionary = {
		"syms": syms,
		"compiled_schema": compiled_schema,
		"cdefs": cdefs,
		"comps": comps,
		"errors": errors,
		"unres": unres,
		"visited": {},
		"partial": initial_partial,
		"current_statement_id": entry_id if has_entry else "",
		"unreached": unreached,
		"memo": {},
		"streaming_fast": streaming_fast,
	}
	if use_mat_cache:
		ctx["mat_cache"] = stream_opts["mat_cache"]
		ctx["pending_ids"] = pending_ids
		ctx["pending_hits"] = 0
		ctx["impure_memo"] = {}
		ctx["stream_was_incomplete"] = was_incomplete

	var root_el: OpenUITypes.ElementNode = null
	var root_expr: OpenUITypes.AstNode = null
	if has_entry:
		var materialized: Variant = null
		if use_mat_cache and not entry_is_pending and (ctx["mat_cache"] as Dictionary).has(entry_id):
			materialized = (ctx["mat_cache"] as Dictionary)[entry_id]
		else:
			var unres_before: int = unres.size()
			var pending_before: int = int(ctx.get("pending_hits", 0))
			var cycle_before: int = int(ctx.get("cycle_hits", 0))
			materialized = materialize_value(syms[entry_id], ctx)
			if OpenUITypes.is_element_node(materialized):
				materialized = with_statement_id(materialized, entry_id)
			if use_mat_cache and not entry_is_pending and unres.size() == unres_before and int(ctx.get("pending_hits", 0)) == pending_before and int(ctx.get("cycle_hits", 0)) == cycle_before and int(ctx.get("steps", 0)) <= MAX_MATERIALIZE_STEPS:
				(ctx["mat_cache"] as Dictionary)[entry_id] = materialized
		if OpenUITypes.is_element_node(materialized):
			root_el = with_statement_id(materialized, entry_id)
		elif OpenUITypes.is_ast_node(materialized) and contains_component(materialized):
			root_expr = materialized

	var extracted: Dictionary = _extract_statements(typed_stmts, ctx, partial_ref, stream_opts)

	if not streaming_fast:
		ctx["current_statement_id"] = entry_id if has_entry else ""
		if not has_entry:
			OpenUISchemaValidator.push_validation_issue(ctx, root_name, "", {
				"code": "no-root",
				"reason": "missing",
			})
		elif root_el == null and root_expr == null and not _resolves_to_component_call(syms.get(entry_id, null), syms):
			OpenUISchemaValidator.push_validation_issue(ctx, root_name, "", {
				"code": "no-root",
				"reason": "not-component",
			})
		elif bool(entry["fallback"]):
			OpenUISchemaValidator.push_validation_issue(ctx, root_name, "", {
				"code": "no-root",
				"reason": "fallback" if root_el != null else "missing",
			})

	var res := OpenUITypes.ParseResult.new()
	res.root = root_el
	res.root_expression = root_expr
	res.state_declarations = extracted["state_declarations"]
	res.queries = extracted["queries"]
	res.mutations = extracted["mutations"]
	res.errors = errors
	res.unresolved = unres
	res.orphans = unreached.keys() if (has_entry and not streaming_fast) else []
	res.incomplete = was_incomplete
	res.statement_count = stmt_count
	res.entry_id = entry_id
	res.raw_code = raw_code
	res.compiled_schema = compiled_schema
	return res
