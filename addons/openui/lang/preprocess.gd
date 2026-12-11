class_name OpenUIPreprocess
extends RefCounted

## Preprocessing (fence stripping, comment stripping), streaming auto-close,
## and depth-0 statement splitting for OpenUI Lang 1.0/1.1.

static var _stmt_start_re: RegEx = null
static var _fence_line_re: RegEx = null
static var _eq_not_eqeq_re: RegEx = null

static func _ensure_regexes() -> void:
	if _stmt_start_re == null:
		_stmt_start_re = RegEx.new()
		_stmt_start_re.compile("^\\s*\\$?[A-Za-z_]\\w*\\s*=(?!=)")
	if _fence_line_re == null:
		_fence_line_re = RegEx.new()
		_fence_line_re.compile("^[ \\t]*```[ \\t]*([\\w.+-]*)[ \\t]*(.*?)[ \\t]*\\r?$")
	if _eq_not_eqeq_re == null:
		_eq_not_eqeq_re = RegEx.new()
		_eq_not_eqeq_re.compile("^=(?!=)")

static func _opener_code(tag: String, rest: String) -> Variant:
	_ensure_regexes()
	if _stmt_start_re.search(rest) != null:
		return rest
	if not tag.is_empty() and _eq_not_eqeq_re.search(rest) != null:
		return tag + " " + rest
	return null

static func _scan_code(line: String, state: Dictionary) -> void:
	var n: int = line.length()
	var i: int = 0
	var is_open: bool = state["open"]
	var depth: int = state["depth"]
	while i < n:
		var cp: int = line.unicode_at(i)
		if is_open:
			if cp == 92: # '\'
				i += 2
				continue
			elif cp == 34: # '"'
				is_open = false
		elif cp == 34: # '"'
			is_open = true
		elif cp == 40 or cp == 91 or cp == 123: # ( [ {
			depth += 1
		elif (cp == 41 or cp == 93 or cp == 125) and depth > 0: # ) ] }
			depth -= 1
		i += 1
	state["open"] = is_open
	state["depth"] = depth

static func _starts_program(block: String) -> bool:
	_ensure_regexes()
	var lines: PackedStringArray = block.split("\n")
	for line in lines:
		var t: String = line.strip_edges()
		if t.is_empty():
			continue
		if t.begins_with("//") or t.begins_with("#"):
			continue
		return _stmt_start_re.search(line) != null
	return false

## Extract the program from markdown code fences, or return the input when no fence holds one.
static func strip_fences(input: String) -> String:
	if not input.contains("```"):
		return input
	_ensure_regexes()
	var blocks: Array = []
	var outside: PackedStringArray = PackedStringArray()
	var in_body: bool = false
	var body: PackedStringArray = PackedStringArray()
	var is_script: bool = false
	var scan: Dictionary = { "open": false, "depth": 0 }

	for line in input.split("\n"):
		var fence: RegExMatch = null if scan["open"] else _fence_line_re.search(line)
		if fence == null:
			if is_script:
				continue
			if in_body:
				body.append(line)
			else:
				outside.append(line)
			if scan["open"] or int(scan["depth"]) > 0 or in_body or _stmt_start_re.search(line) != null:
				_scan_code(line, scan)
			continue

		scan["depth"] = 0
		var tag: String = fence.get_string(1)
		var rest: String = fence.get_string(2)
		if in_body:
			if not is_script:
				blocks.append("\n".join(body))
			in_body = false
			body = PackedStringArray()
			is_script = false
			continue
		if rest.contains("```"):
			continue # inline ``` pair on one line
		var code: Variant = _opener_code(tag, rest)
		is_script = tag.to_lower() == "openui-js"
		in_body = true
		body = PackedStringArray()
		if code != null:
			body.append(str(code))

	if in_body and not is_script:
		blocks.append("\n".join(body))

	for b in blocks:
		if _starts_program(b):
			return "\n".join(PackedStringArray(blocks))

	var unfenced: bool = false
	for l in outside:
		if _stmt_start_re.search(l) != null:
			unfenced = true
			break
	var all_blocks_empty: bool = true
	for b in blocks:
		if not (b as String).strip_edges().is_empty():
			all_blocks_empty = false
			break
	if unfenced or all_blocks_empty:
		return "\n".join(outside)
	return "\n".join(PackedStringArray(blocks))

## Strip // and # line comments from a single line given incoming string quote state
## (0 = none, 34 = '"', 39 = "'"). Returns [stripped_line: String, next_in_str: int].
static func strip_comments_line(line: String, in_str: int) -> Array:
	var n: int = line.length()
	if n == 0:
		return ["", in_str]
	if in_str == 0 and not line.contains("\"") and not line.contains("'") and not line.contains("//") and not line.contains("#"):
		return [line, 0]
	var i: int = 0
	var cut: int = -1
	while i < n:
		var cp: int = line.unicode_at(i)
		if in_str != 0:
			if cp == 92 and i + 1 < n: # '\'
				i += 2
				continue
			if cp == in_str:
				in_str = 0
			i += 1
			continue
		if cp == 34 or cp == 39:
			in_str = cp
			i += 1
			continue
		if cp == 47 and i + 1 < n and line.unicode_at(i + 1) == 47: # '//'
			cut = i
			break
		if cp == 35: # '#'
			cut = i
			break
		i += 1
	if cut != -1:
		return [line.substr(0, cut).strip_edges(false, true), in_str]
	return [line, in_str]

## Strip // and # line comments outside of strings (handles both " and ' delimiters).
static func strip_comments(input: String) -> String:
	if not input.contains("//") and not input.contains("#"):
		return input
	var in_str: int = 0 # 0 = none, 34 = '"', 39 = "'"
	var out_lines: PackedStringArray = PackedStringArray()
	for line in input.split("\n"):
		var n: int = line.length()
		var i: int = 0
		var cut: int = -1
		while i < n:
			var cp: int = line.unicode_at(i)
			if in_str != 0:
				if cp == 92 and i + 1 < n: # '\'
					i += 2
					continue
				if cp == in_str:
					in_str = 0
				i += 1
				continue
			if cp == 34 or cp == 39:
				in_str = cp
				i += 1
				continue
			if cp == 47 and i + 1 < n and line.unicode_at(i + 1) == 47: # '//'
				cut = i
				break
			if cp == 35: # '#'
				cut = i
				break
			i += 1
		if cut != -1:
			out_lines.append(line.substr(0, cut).strip_edges(false, true))
		else:
			out_lines.append(line)
	return "\n".join(out_lines)

## Clean LLM response: strip fences, comments, whitespace.
static func preprocess(input: String) -> String:
	return strip_comments(strip_fences(input.strip_edges())).strip_edges()

## Auto-close unclosed strings and brackets so partial/streaming input parses cleanly.
## Returns { "text": String, "was_incomplete": bool }.
static func auto_close(input: String) -> Dictionary:
	var stack: Array = [] # Array of int codepoints: 40='(', 91='[', 123='{'
	var in_str: int = 0 # 0 = none, 34 = '"', 39 = "'"
	var esc: bool = false
	var n: int = input.length()

	for i in range(n):
		var cp: int = input.unicode_at(i)
		if esc:
			esc = false
			continue
		if cp == 92 and in_str != 0:
			esc = true
			continue
		if in_str != 0:
			if cp == in_str:
				in_str = 0
			continue
		if cp == 34 or cp == 39:
			in_str = cp
			continue
		if cp == 40 or cp == 91 or cp == 123:
			stack.append(cp)
		elif cp == 41 and not stack.is_empty() and stack[stack.size() - 1] == 40:
			stack.pop_back()
		elif cp == 93 and not stack.is_empty() and stack[stack.size() - 1] == 91:
			stack.pop_back()
		elif cp == 125 and not stack.is_empty() and stack[stack.size() - 1] == 123:
			stack.pop_back()

	var was_incomplete: bool = in_str != 0 or not stack.is_empty()
	if not was_incomplete:
		return { "text": input, "was_incomplete": false }

	var suffix: PackedStringArray = PackedStringArray()
	if in_str != 0:
		if esc:
			suffix.append("\\")
		suffix.append(String.chr(in_str))
	for j in range(stack.size() - 1, -1, -1):
		var opener: int = stack[j]
		if opener == 40:
			suffix.append(")")
		elif opener == 91:
			suffix.append("]")
		else:
			suffix.append("}")

	return { "text": input + "".join(suffix), "was_incomplete": true }

## Split a flat token stream into RawStatement objects (exact parity with statements.ts).
static func split(tokens: Array) -> Array:
	var stmts: Array = []
	var pos: int = 0
	var count: int = tokens.size()

	while pos < count:
		while pos < count and (tokens[pos] as OpenUITokens.Token).t == OpenUITokens.NEWLINE:
			pos += 1
		if pos >= count or (tokens[pos] as OpenUITokens.Token).t == OpenUITokens.EOF:
			break

		var tok: OpenUITokens.Token = tokens[pos]
		if tok.t != OpenUITokens.IDENT and tok.t != OpenUITokens.TYPE and tok.t != OpenUITokens.STATE_VAR:
			while pos < count and (tokens[pos] as OpenUITokens.Token).t != OpenUITokens.NEWLINE and (tokens[pos] as OpenUITokens.Token).t != OpenUITokens.EOF:
				pos += 1
			continue

		var id: String = str(tok.v)
		var id_token_type: int = tok.t
		var stmt_start: int = tok.start
		pos += 1

		if pos >= count or (tokens[pos] as OpenUITokens.Token).t != OpenUITokens.EQUALS:
			while pos < count and (tokens[pos] as OpenUITokens.Token).t != OpenUITokens.NEWLINE and (tokens[pos] as OpenUITokens.Token).t != OpenUITokens.EOF:
				pos += 1
			continue
		pos += 1

		var expr: Array = []
		var depth: int = 0
		var ternary_depth: int = 0
		while pos < count and (tokens[pos] as OpenUITokens.Token).t != OpenUITokens.EOF:
			var cur_tok: OpenUITokens.Token = tokens[pos]
			var tt: int = cur_tok.t
			if tt == OpenUITokens.NEWLINE and depth <= 0 and ternary_depth <= 0:
				var peek: int = pos + 1
				while peek < count and (tokens[peek] as OpenUITokens.Token).t == OpenUITokens.NEWLINE:
					peek += 1
				var next_t: int = (tokens[peek] as OpenUITokens.Token).t if peek < count else OpenUITokens.EOF
				if next_t == OpenUITokens.QUESTION or (next_t == OpenUITokens.COLON and ternary_depth > 0):
					pos += 1
					continue
				break
			if tt == OpenUITokens.NEWLINE:
				pos += 1
				continue
			if tt == OpenUITokens.LPAREN or tt == OpenUITokens.LBRACK or tt == OpenUITokens.LBRACE:
				depth += 1
			elif (tt == OpenUITokens.RPAREN or tt == OpenUITokens.RBRACK or tt == OpenUITokens.RBRACE) and depth > 0:
				depth -= 1
			elif tt == OpenUITokens.QUESTION and depth == 0:
				ternary_depth += 1
			elif tt == OpenUITokens.COLON and depth == 0 and ternary_depth > 0:
				ternary_depth -= 1
			expr.append(cur_tok)
			pos += 1

		if not expr.is_empty():
			var end_offset: int = (tokens[pos] as OpenUITokens.Token).start if pos < count else -1
			stmts.append(OpenUITypes.RawStatement.new(id, id_token_type, expr, stmt_start, end_offset))

	return stmts
