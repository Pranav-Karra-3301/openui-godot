class_name OpenUIQueryManager
extends RefCounted

## Reactive Query & Mutation execution engine for OpenUI Lang 1.0/1.1.
## Parity with lang-core runtime/queryManager.ts + swift-lang Queries/QueryManager.swift:
## - Sync & async (await-able) tool Callables + generic tool_provider fallback
## - Canonical cache keys via OpenUICoercion.stable_stringify
## - wait_for dependency chains with bounded reader re-evaluation
## - Stale-while-revalidate (prev_cache_key), monotonic fetch_token stale guard, needs_refetch
## - Polling clamped to [1.0, 2147483.0]s, max 20 polling queries, pauses cleanly when hidden
## - Mutations with idle/loading/success/error states, double-submit guard, structured errors

signal changed()

const MIN_REFRESH_SEC: float = 1.0
const MAX_REFRESH_SEC: float = 2147483.0
const MAX_POLLING_QUERIES: int = 20

class QueryEntry extends RefCounted:
	var statement_id: String = ""
	var tool_name: String = ""
	var args: Variant = null
	var defaults: Variant = null
	var cache_key: String = ""
	var prev_cache_key: String = ""
	var loading: bool = false
	var ever_fetched: bool = false
	var refresh_interval: float = 0.0
	var poll_elapsed: float = 0.0
	var needs_refetch: bool = false
	var waiting: bool = false
	var wait_for: Array = []
	var error: OpenUITypes.OpenUIError = null

class CacheEntry extends RefCounted:
	var has_data: bool = false
	var data: Variant = null
	var in_flight_token: int = 0
	var settled_token: int = 0
	var failed: bool = false

class MutationEntry extends RefCounted:
	var statement_id: String = ""
	var tool_name: String = ""
	var result: Dictionary = { "status": "idle", "data": null, "error": null }
	var error: OpenUITypes.OpenUIError = null

var record_tool_calls: bool = false

var _tools: Dictionary = {} # tool_name -> Callable
var _tool_provider: Callable = Callable() # (tool_name: String, args: Dictionary) -> Variant
var _tool_calls: Array = [] # Array[{ "tool": String, "args": Variant }]

var _queries: Dictionary = {} # sid -> QueryEntry
var _query_order: Array = [] # Array[String]
var _mutations: Dictionary = {} # sid -> MutationEntry
var _mutation_order: Array = [] # Array[String]
var _cache: Dictionary = {} # cache_key -> CacheEntry

var _statements: Array = [] # Array[OpenUITypes.QueryStatementInfo]
var _eval_ctx_factory: Callable = Callable()
var _nodes: Dictionary = {} # sid -> Dictionary (evaluated query node)
var _seen: Dictionary = {} # sid -> Dictionary[dep_sid -> Variant (sentinel UNDEFINED if no data)]

var _polling_limit_error: OpenUITypes.OpenUIError = null
var _invalid_interval_errors: Array = []

var _snapshot: Dictionary = {
	"results": {},
	"mutations": {},
	"loading": [],
	"refetching": [],
	"errors": [],
}
var _snapshot_key: String = ""

var _fetch_token: int = 0
var _generation: int = 0
var _disposed: bool = false
var _in_reevaluate: bool = false
var _reevaluate_pending: bool = false

# ─── Error Result Helpers (for GDScript tools) ───────────────────────────────

static func make_tool_error(message: String) -> Dictionary:
	return {
		"__openui_tool_error": true,
		"code": "tool-error",
		"message": message,
	}

static func make_mcp_error(message: String) -> Dictionary:
	return {
		"__openui_tool_error": true,
		"isError": true,
		"code": "mcp-error",
		"message": message,
	}

static func make_tool_not_found(tool_name: String, available: Array = []) -> Dictionary:
	return {
		"__openui_tool_error": true,
		"code": "tool-not-found",
		"toolName": tool_name,
		"availableTools": available.duplicate(),
		"message": 'Tool "%s" not found' % tool_name,
	}

# ─── Tool Registry ───────────────────────────────────────────────────────────

func register_tool(tool_name: String, callable: Callable) -> void:
	if tool_name.is_empty():
		return
	_tools[tool_name] = callable

func unregister_tool(tool_name: String) -> void:
	_tools.erase(tool_name)

func clear_tools() -> void:
	_tools.clear()
	_tool_provider = Callable()

func set_tool_provider(callable: Callable) -> void:
	_tool_provider = callable

func has_any_tools() -> bool:
	return not _tools.is_empty() or _tool_provider.is_valid()

func get_tool_names() -> Array:
	var names: Array = _tools.keys()
	names.sort()
	return names

func get_tool_calls() -> Array:
	return _tool_calls.duplicate(true)

func clear_tool_calls() -> void:
	_tool_calls.clear()

# ─── Cache Key & Interval Helpers ────────────────────────────────────────────

static func build_cache_key(tool_name: String, args: Variant, deps: Variant) -> String:
	var deps_key: String = ""
	if typeof(deps) == TYPE_DICTIONARY and not (deps as Dictionary).is_empty():
		deps_key = "::" + OpenUICoercion.stable_stringify(deps)
	return tool_name + "::" + OpenUICoercion.stable_stringify(args) + deps_key

static func parse_poll_interval(val: Variant) -> Dictionary:
	if val == null or OpenUISentinels.is_undefined(val):
		return { "seconds": 0.0, "invalid": false }
	var t: int = typeof(val)
	if t != TYPE_INT and t != TYPE_FLOAT:
		return { "seconds": 0.0, "invalid": true }
	var f: float = float(val)
	if is_nan(f) or is_inf(f) or f < 0.0:
		return { "seconds": 0.0, "invalid": true }
	if f == 0.0:
		return { "seconds": 0.0, "invalid": false }
	return { "seconds": clampf(f, MIN_REFRESH_SEC, MAX_REFRESH_SEC), "invalid": false }

# ─── Snapshot & Notification ─────────────────────────────────────────────────

func _rebuild_snapshot() -> bool:
	var results: Dictionary = {}
	var muts: Dictionary = {}
	var loading: Array = []
	var refetching: Array = []
	var errors: Array = []
	var err_dicts: Array = []

	for sid in _query_order:
		var sid_s: String = str(sid)
		if not _queries.has(sid_s):
			continue
		var q: QueryEntry = _queries[sid_s]
		results[sid_s] = get_result(sid_s)
		if is_loading(sid_s):
			loading.append(sid_s)
			if q.ever_fetched:
				refetching.append(sid_s)
		if q.error != null:
			errors.append(q.error)
			err_dicts.append(q.error.to_dict())

	for ie in _invalid_interval_errors:
		var err: OpenUITypes.OpenUIError = ie
		errors.append(err)
		err_dicts.append(err.to_dict())
	if _polling_limit_error != null:
		errors.append(_polling_limit_error)
		err_dicts.append(_polling_limit_error.to_dict())

	for sid in _mutation_order:
		var sid_s: String = str(sid)
		if not _mutations.has(sid_s):
			continue
		var m: MutationEntry = _mutations[sid_s]
		muts[sid_s] = m.result.duplicate()
		if m.error != null:
			errors.append(m.error)
			err_dicts.append(m.error.to_dict())

	var key: String = OpenUICoercion.stable_stringify({
		"results": results,
		"mutations": muts,
		"loading": loading,
		"refetching": refetching,
		"errors": err_dicts,
	})
	if key == _snapshot_key:
		return false

	_snapshot_key = key
	_snapshot = {
		"results": results,
		"mutations": muts,
		"loading": loading,
		"refetching": refetching,
		"errors": errors,
	}
	return true

func _notify() -> void:
	if not _disposed:
		changed.emit()

# ─── Tool Invocation & Error Classification ──────────────────────────────────

static func _extract_error_info(res: Variant, tool_name: String, available_tools: Array) -> Dictionary:
	# Returns { "is_error": bool, "code": String, "message": String, "hint": String }
	if res is OpenUITypes.OpenUIError:
		var e: OpenUITypes.OpenUIError = res
		return {
			"is_error": true,
			"code": e.code if not e.code.is_empty() else "tool-error",
			"message": e.message,
			"hint": e.hint,
		}
	if typeof(res) == TYPE_DICTIONARY:
		var d: Dictionary = res
		if bool(d.get("__openui_tool_error", false)):
			var code: String = str(d.get("code", "tool-error"))
			var msg: String = str(d.get("message", d.get("error", "Tool failed")))
			var hint: String = ""
			if code == "tool-not-found":
				var avail: Array = d.get("availableTools", available_tools)
				if typeof(avail) == TYPE_ARRAY and not (avail as Array).is_empty():
					hint = "Available tools: %s" % ", ".join(PackedStringArray(avail))
			return { "is_error": true, "code": code, "message": msg, "hint": hint }
		if d.has("isError") and typeof(d["isError"]) == TYPE_BOOL and bool(d["isError"]):
			var msg: String = ""
			if d.has("message"):
				msg = str(d["message"])
			elif d.has("error"):
				msg = str(d["error"])
			elif d.has("content"):
				var c: Variant = d["content"]
				if typeof(c) == TYPE_STRING:
					msg = c
				elif typeof(c) == TYPE_ARRAY:
					var parts: PackedStringArray = PackedStringArray()
					for item in (c as Array):
						if typeof(item) == TYPE_DICTIONARY and (item as Dictionary).has("text"):
							parts.append(str((item as Dictionary)["text"]))
						else:
							parts.append(str(item))
					msg = "\n".join(parts)
				else:
					msg = str(c)
			if msg.is_empty():
				msg = 'Tool "%s" returned an error' % tool_name
			return { "is_error": true, "code": "mcp-error", "message": msg, "hint": "" }
	return { "is_error": false }

func _make_failure_error(
	source: String,
	component: String,
	statement_id: String,
	tool_name: String,
	info: Dictionary
) -> OpenUITypes.OpenUIError:
	var code: String = str(info.get("code", "tool-error"))
	var raw_msg: String = str(info.get("message", ""))
	var hint: String = str(info.get("hint", ""))
	var prefix: String = "Query" if source == "query" else "Mutation"
	var msg: String = raw_msg
	if code == "tool-not-found":
		msg = '%s tool "%s" not found' % [prefix, tool_name]
		if hint.is_empty():
			var names: Array = get_tool_names()
			if not names.is_empty():
				hint = "Available tools: %s" % ", ".join(PackedStringArray(names))
	elif code == "mcp-error":
		msg = '%s "%s" returned an error: %s' % [prefix, tool_name, raw_msg]
	else:
		if not raw_msg.begins_with(prefix):
			msg = '%s "%s" failed: %s' % [prefix, tool_name, raw_msg]
	return OpenUITypes.OpenUIError.new(
		source,
		code,
		msg,
		statement_id,
		component,
		"",
		tool_name,
		hint
	)

func _invoke_tool(tool_name: String, call_args: Dictionary) -> Dictionary:
	# Returns { "ok": bool, "data": Variant, "error_info": Dictionary }
	var has_named: bool = _tools.has(tool_name) and (_tools[tool_name] is Callable) and (_tools[tool_name] as Callable).is_valid()
	if not has_named and not _tool_provider.is_valid():
		var names: Array = get_tool_names()
		var hint: String = ("Available tools: %s" % ", ".join(PackedStringArray(names))) if not names.is_empty() else ""
		return {
			"ok": false,
			"data": null,
			"error_info": {
				"is_error": true,
				"code": "tool-not-found",
				"message": 'Tool "%s" not found' % tool_name,
				"hint": hint,
			},
		}

	var args_copy: Dictionary = call_args.duplicate(true)
	if has_named:
		if record_tool_calls:
			_tool_calls.append({ "tool": tool_name, "args": args_copy })
		var fn: Callable = _tools[tool_name]
		var res: Variant = await fn.call(args_copy)
		var einfo: Dictionary = _extract_error_info(res, tool_name, get_tool_names())
		if bool(einfo.get("is_error", false)):
			return { "ok": false, "data": null, "error_info": einfo }
		return { "ok": true, "data": res, "error_info": {} }

	# Generic tool_provider(tool_name, args)
	var provider_res: Variant = await _tool_provider.call(tool_name, args_copy)
	var peinfo: Dictionary = _extract_error_info(provider_res, tool_name, get_tool_names())
	if bool(peinfo.get("is_error", false)):
		return { "ok": false, "data": null, "error_info": peinfo }
	if record_tool_calls:
		_tool_calls.append({ "tool": tool_name, "args": args_copy })
	return { "ok": true, "data": provider_res, "error_info": {} }

# ─── Query Execution ─────────────────────────────────────────────────────────

func _execute_fetch(cache_key: String, sid: String) -> void:
	if _disposed or not has_any_tools() or not _queries.has(sid):
		return
	var q: QueryEntry = _queries[sid]
	var tool_name: String = q.tool_name
	var call_args: Dictionary = q.args if typeof(q.args) == TYPE_DICTIONARY else {}

	_fetch_token += 1
	var token: int = _fetch_token
	var gen: int = _generation

	var entry: CacheEntry = _cache.get(cache_key, null)
	if entry == null:
		entry = CacheEntry.new()
		_cache[cache_key] = entry
	entry.in_flight_token = token
	q.loading = true
	if _rebuild_snapshot():
		_notify()

	var outcome: Dictionary = await _invoke_tool(tool_name, call_args)
	_finish_fetch(outcome, cache_key, sid, tool_name, token, gen)

func _finish_fetch(
	outcome: Dictionary,
	cache_key: String,
	sid: String,
	tool_name: String,
	token: int,
	gen: int
) -> void:
	var entry: CacheEntry = _cache.get(cache_key, null)
	if entry != null and entry.in_flight_token == token:
		entry.in_flight_token = 0

	if _disposed or gen != _generation:
		return

	var is_stale_token: bool = entry != null and token < entry.settled_token
	if not is_stale_token and entry != null:
		entry.settled_token = token

	if not is_stale_token:
		if bool(outcome.get("ok", false)):
			var any_active: bool = false
			for qid in _query_order:
				var qe: QueryEntry = _queries.get(qid, null)
				if qe != null and qe.cache_key == cache_key:
					any_active = true
					break
			if any_active:
				if entry == null:
					entry = CacheEntry.new()
					_cache[cache_key] = entry
				entry.has_data = true
				entry.data = outcome.get("data", null)
				entry.failed = false
				for qid in _query_order:
					var qe: QueryEntry = _queries.get(qid, null)
					if qe != null and qe.cache_key == cache_key:
						qe.ever_fetched = true
						qe.error = null
						if not qe.prev_cache_key.is_empty() and qe.prev_cache_key != cache_key:
							var prev_key: String = qe.prev_cache_key
							qe.prev_cache_key = ""
							_cleanup_cache_entry(prev_key)
		else:
			var einfo: Dictionary = outcome.get("error_info", {})
			if entry != null:
				entry.failed = true
			for qid in _query_order:
				var qe: QueryEntry = _queries.get(qid, null)
				if qe != null and qe.cache_key == cache_key:
					qe.error = _make_failure_error("query", "Query", str(qid), tool_name, einfo)

	# Clear loading state on all queries using this cache_key if no newer fetch is in flight
	var refetch_sid: String = ""
	if entry == null or entry.in_flight_token == 0:
		for qid in _query_order:
			var qe: QueryEntry = _queries.get(qid, null)
			if qe != null and qe.cache_key == cache_key:
				qe.loading = false
				if qe.needs_refetch:
					qe.needs_refetch = false
					if refetch_sid.is_empty():
						refetch_sid = str(qid)

	# Prune superseded cache entries that are no longer referenced by any query
	_cleanup_cache_entry(cache_key)

	if _rebuild_snapshot():
		_notify()

	if not refetch_sid.is_empty():
		_execute_fetch(cache_key, refetch_sid)

	_reevaluate_readers()

func _cleanup_cache_entry(cache_key: String) -> void:
	for qe in _queries.values():
		var q: QueryEntry = qe
		if q.cache_key == cache_key or q.prev_cache_key == cache_key:
			return
	_cache.erase(cache_key)

# ─── Query Statement Evaluation & Reader Chaining ────────────────────────────

func _to_query_node(info: OpenUITypes.QueryStatementInfo) -> Dictionary:
	var ctx: OpenUIEvaluator.EvalContext = _eval_ctx_factory.call() if _eval_ctx_factory.is_valid() else OpenUIEvaluator.EvalContext.new()
	var tool_val: Variant = OpenUIEvaluator.evaluate(info.tool_ast, ctx) if info.tool_ast != null else ""
	var tool_name: String = OpenUICoercion.to_js_string_or_empty(tool_val)
	var deps: Dictionary = {}
	for ref in info.deps:
		var ref_s: String = str(ref)
		deps[ref_s] = ctx.get_state.call(ref_s) if ctx.get_state.is_valid() else null
	var args_val: Variant = OpenUIEvaluator.evaluate(info.args_ast, ctx) if info.args_ast != null else null
	var defaults_val: Variant = OpenUIEvaluator.evaluate(info.defaults_ast, ctx) if info.defaults_ast != null else null
	var refresh_val: Variant = OpenUIEvaluator.evaluate(info.refresh_ast, ctx) if info.refresh_ast != null else null
	ctx.dispose()
	return {
		"statement_id": info.statement_id,
		"tool_name": tool_name,
		"args": args_val,
		"defaults": defaults_val,
		"refresh_interval": refresh_val,
		"deps": deps,
		"complete": info.complete,
		"wait_for": info.wait_for.duplicate(),
	}

func _build_node(info: OpenUITypes.QueryStatementInfo) -> Dictionary:
	var reads: Dictionary = {}
	for dep_id in info.wait_for:
		var ds: String = str(dep_id)
		reads[ds] = _get_data_or_undefined(ds)
	var node: Dictionary = _to_query_node(info)
	_seen[info.statement_id] = reads
	_nodes[info.statement_id] = node
	return node

func evaluate_statements(statements: Array, eval_ctx_factory: Callable) -> void:
	if _disposed:
		return
	_statements = statements.duplicate()
	_eval_ctx_factory = eval_ctx_factory
	_nodes.clear()
	_seen.clear()
	var built: Array = []
	for s in _statements:
		built.append(_build_node(s as OpenUITypes.QueryStatementInfo))
	_apply_nodes(built)
	_reevaluate_readers()

func _reevaluate_readers() -> void:
	if _in_reevaluate:
		_reevaluate_pending = true
		return
	_in_reevaluate = true
	var max_rounds: int = _statements.size() + 1
	var round_idx: int = 0
	while round_idx < max_rounds:
		round_idx += 1
		_reevaluate_pending = false
		if _disposed or not _eval_ctx_factory.is_valid():
			break
		var stale_ids: Dictionary = {}
		for s in _statements:
			var info: OpenUITypes.QueryStatementInfo = s
			var prev_reads: Dictionary = _seen.get(info.statement_id, {})
			for dep_id in info.wait_for:
				var ds: String = str(dep_id)
				var cur_v: Variant = _get_data_or_undefined(ds)
				var old_v: Variant = prev_reads.get(ds, OpenUISentinels.undefined())
				var cur_undef: bool = OpenUISentinels.is_undefined(cur_v)
				var old_undef: bool = OpenUISentinels.is_undefined(old_v)
				if cur_undef != old_undef or (not cur_undef and not OpenUICoercion.deep_equal(cur_v, old_v)):
					stale_ids[info.statement_id] = true
					break
		if stale_ids.is_empty():
			if not _reevaluate_pending:
				break
			continue
		var next_nodes: Array = []
		for s in _statements:
			var info: OpenUITypes.QueryStatementInfo = s
			if stale_ids.has(info.statement_id) or not _nodes.has(info.statement_id):
				next_nodes.append(_build_node(info))
			else:
				next_nodes.append(_nodes[info.statement_id])
		_apply_nodes(next_nodes)
	_in_reevaluate = false

func _apply_nodes(query_nodes: Array) -> void:
	if _disposed:
		return

	var active: Dictionary = {}
	for n in query_nodes:
		active[str((n as Dictionary)["statement_id"])] = true

	# Clean up removed queries
	var kept_order: Array = []
	for sid in _query_order:
		var sid_s: String = str(sid)
		if not active.has(sid_s):
			var old_q: QueryEntry = _queries.get(sid_s, null)
			_queries.erase(sid_s)
			if old_q != null:
				_cleanup_cache_entry(old_q.cache_key)
				if not old_q.prev_cache_key.is_empty():
					_cleanup_cache_entry(old_q.prev_cache_key)
		else:
			kept_order.append(sid_s)
	_query_order = kept_order

	var polling_count: int = 0
	_polling_limit_error = null
	_invalid_interval_errors.clear()
	var to_fetch: Array = [] # Array[[cache_key, sid]]

	for n in query_nodes:
		var node: Dictionary = n
		if not bool(node.get("complete", true)):
			continue
		var sid: String = str(node["statement_id"])
		var tool_name: String = str(node["tool_name"])
		var args_val: Variant = node.get("args", null)
		var defaults_val: Variant = node.get("defaults", null)
		var deps_val: Variant = node.get("deps", {})
		var cache_key: String = build_cache_key(tool_name, args_val, deps_val)

		var q: QueryEntry = _queries.get(sid, null)
		if q != null:
			if q.cache_key != cache_key:
				var old_key: String = q.cache_key
				var old_prev: String = q.prev_cache_key
				var old_entry: CacheEntry = _cache.get(old_key, null)
				# Preserve prev_cache_key pointing to the most recent key with settled data
				if old_entry != null and old_entry.has_data:
					q.prev_cache_key = old_key
				if q.prev_cache_key == cache_key:
					q.prev_cache_key = ""
				q.cache_key = cache_key
				if old_key != q.prev_cache_key:
					_cleanup_cache_entry(old_key)
				if not old_prev.is_empty() and old_prev != q.prev_cache_key and old_prev != cache_key:
					_cleanup_cache_entry(old_prev)
			q.tool_name = tool_name
			q.args = args_val
			q.defaults = defaults_val
		else:
			q = QueryEntry.new()
			q.statement_id = sid
			q.tool_name = tool_name
			q.args = args_val
			q.defaults = defaults_val
			q.cache_key = cache_key
			_queries[sid] = q
			_query_order.append(sid)

		var wait_for: Array = node.get("wait_for", [])
		q.wait_for = wait_for
		var is_waiting: bool = false
		for dep in wait_for:
			if not has_data(str(dep)):
				is_waiting = true
				break
		q.waiting = is_waiting
		if is_waiting:
			continue

		var entry: CacheEntry = _cache.get(cache_key, null)
		var settled: bool = entry != null and (entry.has_data or entry.failed)
		var in_flight: bool = entry != null and entry.in_flight_token > 0
		if has_any_tools() and not settled and not in_flight:
			to_fetch.append([cache_key, sid])
		else:
			q.loading = in_flight

		# Polling setup
		var poll_info: Dictionary = parse_poll_interval(node.get("refresh_interval", null))
		if bool(poll_info["invalid"]):
			_invalid_interval_errors.append(OpenUITypes.OpenUIError.new(
				"runtime",
				"runtime-error",
				"Query refreshInterval must be a number of seconds, 0 or more; it does not poll",
				sid,
				"Query",
				"",
				tool_name
			))
		var interval: float = float(poll_info["seconds"])
		if interval > 0.0:
			polling_count += 1
			if polling_count > MAX_POLLING_QUERIES:
				interval = 0.0
				if _polling_limit_error == null:
					_polling_limit_error = OpenUITypes.OpenUIError.new(
						"runtime",
						"size-limit",
						"More than %d queries poll (refreshInterval); the rest do not poll" % MAX_POLLING_QUERIES,
						sid,
						"Query"
					)
		if not is_equal_approx(interval, q.refresh_interval):
			q.refresh_interval = interval
			q.poll_elapsed = 0.0

	if _rebuild_snapshot():
		_notify()

	# Start queued fetches AFTER all queries have been registered (prevents sync re-entrancy issues)
	for pair in to_fetch:
		var ck: String = str(pair[0])
		var qsid: String = str(pair[1])
		var q_check: QueryEntry = _queries.get(qsid, null)
		if q_check == null or q_check.cache_key != ck or q_check.waiting:
			continue
		var entry: CacheEntry = _cache.get(ck, null)
		if entry != null and (entry.has_data or entry.failed or entry.in_flight_token > 0):
			continue
		_execute_fetch(ck, qsid)

# ─── Polling (driven by OpenUIView._process) ─────────────────────────────────

func tick_polling(delta: float, is_visible: bool) -> void:
	if _disposed or not is_visible or not has_any_tools() or delta <= 0.0:
		return
	var to_poll: Array = []
	for sid in _query_order:
		var q: QueryEntry = _queries.get(sid, null)
		if q == null or q.refresh_interval <= 0.0 or q.waiting:
			continue
		q.poll_elapsed += delta
		if q.poll_elapsed >= q.refresh_interval:
			q.poll_elapsed = fmod(q.poll_elapsed, q.refresh_interval)
			var entry: CacheEntry = _cache.get(q.cache_key, null)
			if entry == null or entry.in_flight_token == 0:
				to_poll.append([q.cache_key, str(sid)])
	for pair in to_poll:
		_execute_fetch(str(pair[0]), str(pair[1]))

# ─── Query Accessors & Invalidation ──────────────────────────────────────────

func _get_data_or_undefined(sid: String) -> Variant:
	var q: QueryEntry = _queries.get(sid, null)
	if q == null:
		return OpenUISentinels.undefined()
	var cur: CacheEntry = _cache.get(q.cache_key, null)
	if cur != null and cur.has_data:
		return cur.data
	if not q.prev_cache_key.is_empty():
		var prev: CacheEntry = _cache.get(q.prev_cache_key, null)
		if prev != null and prev.has_data:
			return prev.data
	return OpenUISentinels.undefined()

func has_query(sid: String) -> bool:
	return _queries.has(sid)

func has_data(sid: String) -> bool:
	return not OpenUISentinels.is_undefined(_get_data_or_undefined(sid))

func get_result(sid: String) -> Variant:
	var q: QueryEntry = _queries.get(sid, null)
	if q == null:
		return null
	var data: Variant = _get_data_or_undefined(sid)
	if not OpenUISentinels.is_undefined(data):
		return data
	return q.defaults

func _is_pending(sid: String, visited: Dictionary) -> bool:
	if visited.has(sid) or not _queries.has(sid):
		return false
	visited[sid] = true
	var q: QueryEntry = _queries[sid]
	if q.loading:
		return true
	if q.waiting:
		for dep in q.wait_for:
			if _is_pending(str(dep), visited):
				return true
	return false

func is_loading(sid: String) -> bool:
	return _is_pending(sid, {})

func is_any_loading() -> bool:
	for sid in _query_order:
		if is_loading(str(sid)):
			return true
	return false

func get_errors() -> Array:
	return (_snapshot.get("errors", []) as Array).duplicate()

func get_failed_query_ids() -> Array:
	var out: Array = []
	for sid in _query_order:
		var q: QueryEntry = _queries.get(sid, null)
		if q != null and q.error != null:
			out.append(str(sid))
	return out

func get_snapshot() -> Dictionary:
	return _snapshot

func invalidate(statement_ids: Array = []) -> void:
	if _disposed or not has_any_tools():
		return
	var targets: Array = []
	if statement_ids.is_empty():
		targets = _query_order.duplicate()
	else:
		for sid in statement_ids:
			var s: String = str(sid)
			if _queries.has(s):
				targets.append(s)

	var to_fetch: Array = []
	for sid in targets:
		var q: QueryEntry = _queries.get(sid, null)
		if q == null or q.waiting:
			continue
		var entry: CacheEntry = _cache.get(q.cache_key, null)
		if entry != null and entry.in_flight_token > 0:
			q.needs_refetch = true
		else:
			to_fetch.append([q.cache_key, str(sid)])

	for pair in to_fetch:
		_execute_fetch(str(pair[0]), str(pair[1]))

# ─── Mutations ───────────────────────────────────────────────────────────────

func register_mutations(nodes: Array) -> void:
	# nodes: Array[{ "statement_id": String, "tool_name": String }]
	var active: Dictionary = {}
	for n in nodes:
		active[str((n as Dictionary)["statement_id"])] = true

	var kept: Array = []
	for sid in _mutation_order:
		var sid_s: String = str(sid)
		if active.has(sid_s):
			kept.append(sid_s)
		else:
			_mutations.erase(sid_s)
	_mutation_order = kept

	for n in nodes:
		var d: Dictionary = n
		var sid: String = str(d["statement_id"])
		var tool_name: String = str(d["tool_name"])
		var existing: MutationEntry = _mutations.get(sid, null)
		if existing != null:
			if existing.tool_name != tool_name:
				existing.tool_name = tool_name
				existing.result = { "status": "idle", "data": null, "error": null }
				existing.error = null
		else:
			var m := MutationEntry.new()
			m.statement_id = sid
			m.tool_name = tool_name
			m.result = { "status": "idle", "data": null, "error": null }
			_mutations[sid] = m
			_mutation_order.append(sid)

	if _rebuild_snapshot():
		_notify()

func has_mutation(sid: String) -> bool:
	return _mutations.has(sid)

func get_mutation_result(sid: String) -> Variant:
	var m: MutationEntry = _mutations.get(sid, null)
	if m == null:
		return null
	return m.result.duplicate()

func fire_mutation(statement_id: String, evaluated_args: Dictionary, refresh_query_ids: Array = []) -> bool:
	if _disposed or not _mutations.has(statement_id):
		return false
	var m: MutationEntry = _mutations[statement_id]
	# Double-submit guard
	if str(m.result.get("status", "")) == "loading":
		return false

	var gen: int = _generation
	var tool_name: String = m.tool_name
	m.result = { "status": "loading", "data": null, "error": null }
	if _rebuild_snapshot():
		_notify()

	var outcome: Dictionary = await _invoke_tool(tool_name, evaluated_args)
	if _disposed or gen != _generation or not _mutations.has(statement_id):
		return false
	var m_cur: MutationEntry = _mutations[statement_id]
	if m_cur.tool_name != tool_name:
		return false

	var success: bool = false
	if bool(outcome.get("ok", false)):
		m.result = { "status": "success", "data": outcome.get("data", null), "error": null }
		m.error = null
		success = true
	else:
		var einfo: Dictionary = outcome.get("error_info", {})
		var msg: String = str(einfo.get("message", "Mutation failed"))
		m.result = { "status": "error", "data": null, "error": msg }
		m.error = _make_failure_error("mutation", "Mutation", statement_id, tool_name, einfo)

	if _rebuild_snapshot():
		_notify()

	if success and not refresh_query_ids.is_empty():
		invalidate(refresh_query_ids)

	return success

# ─── Lifecycle ───────────────────────────────────────────────────────────────

func activate() -> void:
	_disposed = false

func reset_all() -> void:
	_generation += 1
	_queries.clear()
	_query_order.clear()
	_mutations.clear()
	_mutation_order.clear()
	_cache.clear()
	_tool_calls.clear()
	_statements.clear()
	_nodes.clear()
	_seen.clear()
	_polling_limit_error = null
	_invalid_interval_errors.clear()
	_eval_ctx_factory = Callable()
	_rebuild_snapshot()

func dispose() -> void:
	_disposed = true
	_generation += 1
	_eval_ctx_factory = Callable()
	_tool_provider = Callable()
	_tools.clear()
	_tool_calls.clear()
	for q in _queries.values():
		var qe: QueryEntry = q
		qe.refresh_interval = 0.0
		qe.loading = false
		qe.needs_refetch = false
	for ce in _cache.values():
		(ce as CacheEntry).in_flight_token = 0
	_cache.clear()
	_mutations.clear()
	_mutation_order.clear()
	_statements.clear()
	_nodes.clear()
	_seen.clear()
	_rebuild_snapshot()
