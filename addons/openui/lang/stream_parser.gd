class_name OpenUIStreamParser
extends RefCounted

## High-performance incremental streaming parser for OpenUI Lang 1.0/1.1.
## Maintains:
##   - O(delta + line) incremental comment stripping (auto-fallback on late ``` fences)
##   - Completed-statement watermark, pre-stamped AST symbol table, and state/query/mutation index
##   - Persistent completed-subtree materialization cache (_mat_cache) preserving exact
##     ElementNode pointer identity across streaming chunks for O(1) evaluator & reconciler skips
## Exact parity with lang-core parser/parser.ts (createStreamParser).

var _compiled_schema: Dictionary = {}
var _buf: String = ""
var _cleaned: String = ""
var _completed_end: int = 0
var _completed_stmt_map: Dictionary = {} # String -> OpenUITypes.Statement
var _completed_syms: Dictionary = {}     # String -> OpenUITypes.AstNode (stamped)
var _completed_count: int = 0
var _completed_version: int = 0

# Incremental comment-stripper state (active while _has_fence == false)
var _has_fence: bool = false
var _buf_scanned_len: int = 0
var _sc_in_str: int = 0
var _sc_has_non_ws: bool = false
var _sc_committed_out: String = ""
var _sc_cur_line_raw: String = ""

# Completed-statement metadata & materialized-value cache
var _mat_cache: Dictionary = {} # stmt_id: String -> Variant
var _completed_state_stmts: Array = []
var _completed_query_stmts: Array = []
var _completed_mutation_stmts: Array = []
var _completed_auto_vars: Dictionary = {}

# Cached mid-stream result when no pending statement exists
var _cached_no_pending_ver: int = -1
var _cached_no_pending_res: OpenUITypes.ParseResult = null

func _init(p_compiled_schema: Dictionary = {}) -> void:
	_compiled_schema = p_compiled_schema

func _invalidate_completed() -> void:
	_completed_end = 0
	_completed_stmt_map.clear()
	_completed_syms.clear()
	_completed_count = 0
	_completed_version += 1
	_mat_cache.clear()
	_completed_state_stmts.clear()
	_completed_query_stmts.clear()
	_completed_mutation_stmts.clear()
	_completed_auto_vars.clear()
	_cached_no_pending_ver = -1
	_cached_no_pending_res = null

func reset() -> void:
	_buf = ""
	_cleaned = ""
	_has_fence = false
	_buf_scanned_len = 0
	_sc_in_str = 0
	_sc_has_non_ws = false
	_sc_committed_out = ""
	_sc_cur_line_raw = ""
	_invalidate_completed()

func push(chunk: String, complete: bool = false) -> OpenUITypes.ParseResult:
	if not chunk.is_empty():
		_buf += chunk
	return get_result(complete)

func set_text(full_text: String, complete: bool = false) -> OpenUITypes.ParseResult:
	if full_text.length() < _buf.length() or not full_text.begins_with(_buf):
		reset()
	var delta: String = full_text.substr(_buf.length())
	if not delta.is_empty():
		_buf += delta
	return get_result(complete)

func _rebuild_completed_metadata() -> void:
	_completed_state_stmts.clear()
	_completed_query_stmts.clear()
	_completed_mutation_stmts.clear()
	_completed_auto_vars.clear()
	for id in _completed_stmt_map:
		var stmt: OpenUITypes.Statement = _completed_stmt_map[id]
		_index_completed_stmt(stmt)

func _index_completed_stmt(stmt: OpenUITypes.Statement) -> void:
	match stmt.kind:
		"state":
			_completed_state_stmts.append(stmt)
			OpenUIMaterialize.collect_state_refs_into(stmt.expr, _completed_auto_vars, 0)
		"query":
			_completed_query_stmts.append(stmt)
			for a in stmt.call_args:
				OpenUIMaterialize.collect_state_refs_into(a, _completed_auto_vars, 0)
		"mutation":
			_completed_mutation_stmts.append(stmt)
			for a in stmt.call_args:
				OpenUIMaterialize.collect_state_refs_into(a, _completed_auto_vars, 0)
		_:
			OpenUIMaterialize.collect_state_refs_into(stmt.expr, _completed_auto_vars, 0)

func _add_stmt(text: String) -> void:
	var t: String = text.strip_edges()
	if t.is_empty():
		return
	var raw_stmts: Array = OpenUIPreprocess.split(OpenUILexer.tokenize(t))
	for s in raw_stmts:
		var raw: OpenUITypes.RawStatement = s
		var expr: OpenUITypes.AstNode = OpenUIExpressions.parse_expression(raw.tokens)
		var stmt: OpenUITypes.Statement = OpenUIMaterialize.classify_statement(raw, expr)
		OpenUIMaterialize.stamp_statement_ast(raw.id, expr)
		var was_overwrite: bool = _completed_stmt_map.has(raw.id)
		_completed_stmt_map[raw.id] = stmt
		_completed_syms[raw.id] = expr
		_completed_count += 1
		_completed_version += 1
		if was_overwrite:
			# Rare duplicate statement ID: drop cached subtrees & rebuild special-stmt index
			_mat_cache.clear()
			_rebuild_completed_metadata()
		else:
			_index_completed_stmt(stmt)

func _refresh_cleaned_full() -> void:
	var next: String = OpenUIPreprocess.preprocess(_buf)
	var prefix: String = _cleaned.substr(0, _completed_end)
	if not next.begins_with(prefix):
		_invalidate_completed()
	_cleaned = next
	_buf_scanned_len = _buf.length()

func _refresh_cleaned() -> void:
	if _buf.length() == _buf_scanned_len:
		return

	if _has_fence:
		_refresh_cleaned_full()
		return

	# Check whether the newly appended region (plus 2-char boundary) introduces ```
	var check_from: int = maxi(0, _buf_scanned_len - 2)
	if _buf.find("```", check_from) != -1:
		_has_fence = true
		_refresh_cleaned_full()
		return

	var delta: String = _buf.substr(_buf_scanned_len)
	_buf_scanned_len = _buf.length()

	var nl: int = delta.find("\n")
	if nl == -1:
		_sc_cur_line_raw += delta
	else:
		var pos: int = 0
		var dlen: int = delta.length()
		while nl != -1:
			var raw_line: String = _sc_cur_line_raw + delta.substr(pos, nl - pos)
			_sc_cur_line_raw = ""
			pos = nl + 1
			if not _sc_has_non_ws:
				raw_line = raw_line.strip_edges(true, false)
				if raw_line.is_empty():
					nl = delta.find("\n", pos)
					continue
			var pair: Array = OpenUIPreprocess.strip_comments_line(raw_line, _sc_in_str)
			var stripped_line: String = pair[0]
			_sc_in_str = int(pair[1])
			if not _sc_has_non_ws:
				stripped_line = stripped_line.strip_edges(true, false)
				if stripped_line.is_empty():
					nl = delta.find("\n", pos)
					continue
				_sc_has_non_ws = true
			_sc_committed_out += stripped_line + "\n"
			nl = delta.find("\n", pos)
		if pos < dlen:
			_sc_cur_line_raw = delta.substr(pos)

	var tail_raw: String = _sc_cur_line_raw.strip_edges(false, true)
	if not _sc_has_non_ws:
		tail_raw = tail_raw.strip_edges(true, false)
	var tail_stripped: String = ""
	if not tail_raw.is_empty():
		var tp: Array = OpenUIPreprocess.strip_comments_line(tail_raw, _sc_in_str)
		tail_stripped = tp[0]
		if not _sc_has_non_ws:
			tail_stripped = tail_stripped.strip_edges(true, false)

	if tail_stripped.is_empty():
		_cleaned = _sc_committed_out.strip_edges(false, true)
	else:
		_cleaned = (_sc_committed_out + tail_stripped).strip_edges(false, true)

	if _completed_end > _cleaned.length():
		_invalidate_completed()

func _scan_new_completed() -> int:
	var depth: int = 0
	var ternary_depth: int = 0
	var in_str: int = 0 # 0 = none, 34 = '"', 39 = "'"
	var esc: bool = false
	var stmt_start: int = _completed_end
	var n: int = _cleaned.length()

	for i in range(_completed_end, n):
		var cp: int = _cleaned.unicode_at(i)
		if esc:
			esc = false
			continue
		if cp == 92 and in_str != 0: # '\'
			esc = true
			continue
		if in_str != 0:
			if cp == in_str:
				in_str = 0
			continue
		if cp == 34 or cp == 39:
			in_str = cp
			continue

		if cp == 40 or cp == 91 or cp == 123: # ( [ {
			depth += 1
		elif cp == 41 or cp == 93 or cp == 125: # ) ] }
			depth = maxi(0, depth - 1)
		elif cp == 63 and depth == 0: # '?'
			ternary_depth += 1
		elif cp == 58 and depth == 0 and ternary_depth > 0: # ':'
			ternary_depth -= 1
		elif cp == 10 and depth <= 0 and ternary_depth <= 0: # '\n'
			var peek: int = i + 1
			while peek < n:
				var pc: int = _cleaned.unicode_at(peek)
				if pc == 32 or pc == 9 or pc == 13 or pc == 10:
					peek += 1
				else:
					break
			if peek < n:
				var pcp: int = _cleaned.unicode_at(peek)
				if pcp == 63 or (pcp == 58 and ternary_depth > 0):
					continue
			var t: String = _cleaned.substr(stmt_start, i - stmt_start).strip_edges()
			if not t.is_empty():
				_add_stmt(t)
			stmt_start = i + 1
			_completed_end = i + 1

	return stmt_start

static func _is_word_char(cp: int) -> bool:
	return (cp >= 97 and cp <= 122) or (cp >= 65 and cp <= 90) or (cp >= 48 and cp <= 57) or cp == 95

static func _extract_tail_state_var(s: String) -> String:
	var n: int = s.length()
	if n < 2:
		return ""
	var i: int = n - 1
	while i >= 0 and _is_word_char(s.unicode_at(i)):
		i -= 1
	if i >= 0 and i < n - 1 and s.unicode_at(i) == 36: # '$'
		return s.substr(i)
	return ""

static func _contains_whole_var(haystack: String, needle: String) -> bool:
	var nlen: int = needle.length()
	var hlen: int = haystack.length()
	var pos: int = 0
	while pos <= hlen - nlen:
		var idx: int = haystack.find(needle, pos)
		if idx == -1:
			return false
		var after: int = idx + nlen
		if after >= hlen or not _is_word_char(haystack.unicode_at(after)):
			return true
		pos = idx + 1
	return false

func _clone_cached_no_pending(was_incomplete: bool) -> OpenUITypes.ParseResult:
	var src: OpenUITypes.ParseResult = _cached_no_pending_res
	if src.incomplete == was_incomplete and src.raw_code == _cleaned:
		return src
	var r := OpenUITypes.ParseResult.new()
	r.root = src.root
	r.root_expression = src.root_expression
	r.state_declarations = src.state_declarations
	r.queries = src.queries
	r.mutations = src.mutations
	r.errors = src.errors
	r.unresolved = src.unresolved
	r.orphans = src.orphans
	r.incomplete = was_incomplete
	r.statement_count = src.statement_count
	r.entry_id = src.entry_id
	r.raw_code = _cleaned
	r.compiled_schema = _compiled_schema
	return r

func _build_completed_only(was_incomplete: bool, complete: bool) -> OpenUITypes.ParseResult:
	if not complete and _cached_no_pending_ver == _completed_version and _cached_no_pending_res != null:
		return _clone_cached_no_pending(was_incomplete)

	var stream_opts: Dictionary = {
		"syms": _completed_syms,
		"completed_state_stmts": _completed_state_stmts,
		"completed_query_stmts": _completed_query_stmts,
		"completed_mutation_stmts": _completed_mutation_stmts,
		"completed_auto_vars": _completed_auto_vars,
		"pending_stmts_list": [],
	}
	if not complete:
		stream_opts["streaming_fast"] = true
		stream_opts["mat_cache"] = _mat_cache
		stream_opts["pending_ids"] = {}

	var res: OpenUITypes.ParseResult = OpenUIMaterialize.build_result(
		_completed_stmt_map,
		[],
		was_incomplete,
		_completed_count,
		_compiled_schema,
		_cleaned,
		{},
		stream_opts
	)
	if not complete:
		_cached_no_pending_ver = _completed_version
		_cached_no_pending_res = res
	return res

func get_result(complete: bool = false) -> OpenUITypes.ParseResult:
	_refresh_cleaned()
	var pending_start: int = _scan_new_completed()
	var pending_text: String = _cleaned.substr(pending_start).strip_edges()

	if pending_text.is_empty():
		if _completed_count == 0:
			return OpenUIMaterialize.empty_result(true, _compiled_schema)
		return _build_completed_only(false, complete)

	var closed_info: Dictionary = OpenUIPreprocess.auto_close(pending_text)
	var closed: String = closed_info["text"]
	var was_incomplete: bool = bool(closed_info["was_incomplete"])
	var raw_stmts: Array = OpenUIPreprocess.split(OpenUILexer.tokenize(closed))

	if raw_stmts.is_empty():
		if _completed_count == 0:
			return OpenUIMaterialize.empty_result(was_incomplete, _compiled_schema)
		return _build_completed_only(was_incomplete, complete)

	# New IDs render progressively; existing completed IDs are NOT overwritten while incomplete
	var pending_list: Array = []
	var pending_stmts: Dictionary = {} # Statement -> true
	var pending_ids: Dictionary = {}   # String -> true
	var has_collision: bool = false

	for s in raw_stmts:
		var raw: OpenUITypes.RawStatement = s
		var exists_in_completed: bool = _completed_stmt_map.has(raw.id)
		if exists_in_completed and was_incomplete:
			continue
		if exists_in_completed:
			has_collision = true
		var expr: OpenUITypes.AstNode = OpenUIExpressions.parse_expression(raw.tokens)
		var stmt: OpenUITypes.Statement = OpenUIMaterialize.classify_statement(raw, expr)
		OpenUIMaterialize.stamp_statement_ast(raw.id, expr)
		pending_list.append(stmt)
		pending_stmts[stmt] = true
		pending_ids[raw.id] = true

	if pending_list.is_empty():
		if _completed_count == 0:
			return OpenUIMaterialize.empty_result(was_incomplete, _compiled_schema)
		return _build_completed_only(was_incomplete, complete)

	# Guard against prematurely auto-declaring a truncated $name at end of stream (O(1) tail scan)
	var partial_ref: Dictionary = {}
	if not complete:
		var tail: String = _extract_tail_state_var(_buf)
		if not tail.is_empty() and pending_text.ends_with(tail):
			var before_tail: String = pending_text.substr(0, pending_text.length() - tail.length())
			if not _contains_whole_var(before_tail, tail):
				partial_ref = { "name": tail, "stmts": pending_stmts }

	# Rare collision path (complete pending stmt overwriting an earlier completed stmt with same ID)
	if has_collision:
		var all_stmt_map: Dictionary = _completed_stmt_map.duplicate()
		for st in pending_list:
			var pst: OpenUITypes.Statement = st
			all_stmt_map[pst.id] = pst
		var col_opts: Dictionary = { "streaming_fast": true } if not complete else {}
		return OpenUIMaterialize.build_result(
			all_stmt_map,
			all_stmt_map.values(),
			was_incomplete,
			_completed_count + raw_stmts.size(),
			_compiled_schema,
			_cleaned,
			partial_ref,
			col_opts
		)

	# Fast zero-copy path: temporarily insert pending statements, materialize, and restore
	for st in pending_list:
		var pst: OpenUITypes.Statement = st
		_completed_stmt_map[pst.id] = pst
		_completed_syms[pst.id] = pst.expr

	var stream_opts: Dictionary = {
		"syms": _completed_syms,
		"completed_state_stmts": _completed_state_stmts,
		"completed_query_stmts": _completed_query_stmts,
		"completed_mutation_stmts": _completed_mutation_stmts,
		"completed_auto_vars": _completed_auto_vars,
		"pending_stmts_list": pending_list,
	}
	if not complete:
		stream_opts["streaming_fast"] = true
		stream_opts["mat_cache"] = _mat_cache
		stream_opts["pending_ids"] = pending_ids

	var result: OpenUITypes.ParseResult = OpenUIMaterialize.build_result(
		_completed_stmt_map,
		[],
		was_incomplete,
		_completed_count + raw_stmts.size(),
		_compiled_schema,
		_cleaned,
		partial_ref,
		stream_opts
	)

	for pid in pending_ids:
		_completed_stmt_map.erase(pid)
		_completed_syms.erase(pid)

	return result
