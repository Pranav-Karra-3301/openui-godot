class_name OpenUIStreamParser
extends RefCounted

## Incremental streaming parser for OpenUI Lang 1.0/1.1.
## Maintains a completed-statement watermark and cache; invalidates and re-scans
## automatically when late fences shift the preprocessed prefix.
## Exact parity with lang-core parser/parser.ts (createStreamParser).

var _compiled_schema: Dictionary = {}
var _buf: String = ""
var _cleaned: String = ""
var _completed_end: int = 0
var _completed_stmt_map: Dictionary = {} # String -> OpenUITypes.Statement
var _completed_count: int = 0

static var _tail_state_re: RegEx = null

static func _ensure_regex() -> void:
	if _tail_state_re == null:
		_tail_state_re = RegEx.new()
		_tail_state_re.compile("\\$\\w+$")

func _init(p_compiled_schema: Dictionary = {}) -> void:
	_compiled_schema = p_compiled_schema

func reset() -> void:
	_buf = ""
	_cleaned = ""
	_completed_end = 0
	_completed_stmt_map.clear()
	_completed_count = 0

func push(chunk: String, complete: bool = false) -> OpenUITypes.ParseResult:
	_buf += chunk
	return get_result(complete)

func set_text(full_text: String, complete: bool = false) -> OpenUITypes.ParseResult:
	if full_text.length() < _buf.length() or not full_text.begins_with(_buf):
		reset()
	var delta: String = full_text.substr(_buf.length())
	if not delta.is_empty():
		_buf += delta
	return get_result(complete)

func _add_stmt(text: String) -> void:
	var t: String = text.strip_edges()
	if t.is_empty():
		return
	var raw_stmts: Array = OpenUIPreprocess.split(OpenUILexer.tokenize(t))
	for s in raw_stmts:
		var raw: OpenUITypes.RawStatement = s
		var expr: OpenUITypes.AstNode = OpenUIExpressions.parse_expression(raw.tokens)
		var stmt: OpenUITypes.Statement = OpenUIMaterialize.classify_statement(raw, expr)
		_completed_stmt_map[raw.id] = stmt
		_completed_count += 1

func _refresh_cleaned() -> void:
	var next: String = OpenUIPreprocess.preprocess(_buf)
	var prefix: String = _cleaned.substr(0, _completed_end)
	if not next.begins_with(prefix):
		_completed_end = 0
		_completed_stmt_map.clear()
		_completed_count = 0
	_cleaned = next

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

func get_result(complete: bool = false) -> OpenUITypes.ParseResult:
	_ensure_regex()
	_refresh_cleaned()
	var pending_start: int = _scan_new_completed()
	var pending_text: String = _cleaned.substr(pending_start).strip_edges()

	if pending_text.is_empty():
		if _completed_count == 0:
			return OpenUIMaterialize.empty_result(true, _compiled_schema)
		return OpenUIMaterialize.build_result(
			_completed_stmt_map,
			_completed_stmt_map.values(),
			false,
			_completed_count,
			_compiled_schema,
			_cleaned
		)

	var closed_info: Dictionary = OpenUIPreprocess.auto_close(pending_text)
	var closed: String = closed_info["text"]
	var was_incomplete: bool = bool(closed_info["was_incomplete"])
	var raw_stmts: Array = OpenUIPreprocess.split(OpenUILexer.tokenize(closed))

	if raw_stmts.is_empty():
		if _completed_count == 0:
			return OpenUIMaterialize.empty_result(was_incomplete, _compiled_schema)
		return OpenUIMaterialize.build_result(
			_completed_stmt_map,
			_completed_stmt_map.values(),
			was_incomplete,
			_completed_count,
			_compiled_schema,
			_cleaned
		)

	# New IDs render progressively; existing completed IDs are NOT overwritten while incomplete
	var all_stmt_map: Dictionary = _completed_stmt_map.duplicate()
	var pending_stmts: Dictionary = {} # Statement -> true
	for s in raw_stmts:
		var raw: OpenUITypes.RawStatement = s
		if _completed_stmt_map.has(raw.id) and was_incomplete:
			continue
		var expr: OpenUITypes.AstNode = OpenUIExpressions.parse_expression(raw.tokens)
		var stmt: OpenUITypes.Statement = OpenUIMaterialize.classify_statement(raw, expr)
		all_stmt_map[raw.id] = stmt
		pending_stmts[stmt] = true

	# Guard against prematurely auto-declaring a truncated $name at end of stream
	var partial_ref: Dictionary = {}
	if not complete:
		var m: RegExMatch = _tail_state_re.search(_buf)
		if m != null:
			var tail: String = m.get_string(0)
			if pending_text.ends_with(tail):
				var before_tail: String = pending_text.substr(0, pending_text.length() - tail.length())
				if not _contains_whole_var(before_tail, tail):
					partial_ref = { "name": tail, "stmts": pending_stmts }

	return OpenUIMaterialize.build_result(
		all_stmt_map,
		all_stmt_map.values(),
		was_incomplete,
		_completed_count + raw_stmts.size(),
		_compiled_schema,
		_cleaned,
		partial_ref
	)
