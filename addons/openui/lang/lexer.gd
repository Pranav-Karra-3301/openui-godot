class_name OpenUILexer
extends RefCounted

## Tokenizer for OpenUI Lang 1.0/1.1 (exact parity with lang-core parser/lexer.ts).

static func _is_digit(cp: int) -> bool:
	return cp >= 48 and cp <= 57

static func _is_alpha(cp: int) -> bool:
	return (cp >= 97 and cp <= 122) or (cp >= 65 and cp <= 90) or cp == 95

static func _is_ident_char(cp: int) -> bool:
	return _is_alpha(cp) or _is_digit(cp)

static func _is_upper(cp: int) -> bool:
	return cp >= 65 and cp <= 90

static func _hex_val(cp: int) -> int:
	if cp >= 48 and cp <= 57:
		return cp - 48
	if cp >= 65 and cp <= 70:
		return cp - 55
	if cp >= 97 and cp <= 102:
		return cp - 87
	return -1

## RFC 8259 JSON string unescaper. Returns { ok: bool, value: String }.
## Matches JS JSON.parse(jsonStr) behavior including surrogate pairs and control-char rejection.
static func _parse_json_string(json_str: String) -> Dictionary:
	var n: int = json_str.length()
	if n < 2 or json_str.unicode_at(0) != 34 or json_str.unicode_at(n - 1) != 34:
		return { "ok": false, "value": "" }
	var out: PackedStringArray = PackedStringArray()
	var i: int = 1
	var end: int = n - 1
	while i < end:
		var cp: int = json_str.unicode_at(i)
		if cp < 0x20:
			return { "ok": false, "value": "" }
		if cp == 34: # unescaped quote before end
			return { "ok": false, "value": "" }
		if cp == 92: # '\'
			i += 1
			if i >= end:
				return { "ok": false, "value": "" }
			var esc: int = json_str.unicode_at(i)
			match esc:
				34: # '"'
					out.append("\"")
					i += 1
				92: # '\'
					out.append("\\")
					i += 1
				47: # '/'
					out.append("/")
					i += 1
				98: # 'b'
					out.append(String.chr(8))
					i += 1
				102: # 'f'
					out.append(String.chr(12))
					i += 1
				110: # 'n'
					out.append("\n")
					i += 1
				114: # 'r'
					out.append("\r")
					i += 1
				116: # 't'
					out.append("\t")
					i += 1
				117: # 'u'
					if i + 4 >= end:
						return { "ok": false, "value": "" }
					var h0: int = _hex_val(json_str.unicode_at(i + 1))
					var h1: int = _hex_val(json_str.unicode_at(i + 2))
					var h2: int = _hex_val(json_str.unicode_at(i + 3))
					var h3: int = _hex_val(json_str.unicode_at(i + 4))
					if h0 < 0 or h1 < 0 or h2 < 0 or h3 < 0:
						return { "ok": false, "value": "" }
					var code_unit: int = (h0 << 12) | (h1 << 8) | (h2 << 4) | h3
					i += 5
					# UTF-16 surrogate pair handling
					if code_unit >= 0xD800 and code_unit <= 0xDBFF:
						if i + 5 < end and json_str.unicode_at(i) == 92 and json_str.unicode_at(i + 1) == 117:
							var l0: int = _hex_val(json_str.unicode_at(i + 2))
							var l1: int = _hex_val(json_str.unicode_at(i + 3))
							var l2: int = _hex_val(json_str.unicode_at(i + 4))
							var l3: int = _hex_val(json_str.unicode_at(i + 5))
							if l0 >= 0 and l1 >= 0 and l2 >= 0 and l3 >= 0:
								var low_unit: int = (l0 << 12) | (l1 << 8) | (l2 << 4) | l3
								if low_unit >= 0xDC00 and low_unit <= 0xDFFF:
									var combined: int = 0x10000 + ((code_unit - 0xD800) << 10) + (low_unit - 0xDC00)
									out.append(String.chr(combined))
									i += 6
									continue
						out.append(String.chr(0xFFFD))
					elif code_unit >= 0xDC00 and code_unit <= 0xDFFF:
						out.append(String.chr(0xFFFD))
					else:
						out.append(String.chr(code_unit))
				_:
					return { "ok": false, "value": "" }
		else:
			var run_start: int = i
			i += 1
			while i < end:
				var next_cp: int = json_str.unicode_at(i)
				if next_cp < 0x20 or next_cp == 34 or next_cp == 92:
					break
				i += 1
			out.append(json_str.substr(run_start, i - run_start))
	return { "ok": true, "value": "".join(out) }

static func _strip_outer_dquotes(raw: String) -> String:
	var s: String = raw
	if s.begins_with("\""):
		s = s.substr(1)
	if s.ends_with("\""):
		s = s.substr(0, s.length() - 1)
	return s

static func tokenize(src: String) -> Array:
	var tokens: Array = []
	var i: int = 0
	var n: int = src.length()

	while i < n:
		# Skip horizontal whitespace (newlines are significant)
		while i < n:
			var ws: int = src.unicode_at(i)
			if ws == 32 or ws == 9 or ws == 13: # ' ', '\t', '\r'
				i += 1
			else:
				break
		if i >= n:
			break

		var cp: int = src.unicode_at(i)

		# Newline
		if cp == 10: # '\n'
			tokens.append(OpenUITokens.make(OpenUITokens.NEWLINE, null, i))
			i += 1
			continue

		# Single-char punctuation
		match cp:
			40: # '('
				tokens.append(OpenUITokens.make(OpenUITokens.LPAREN))
				i += 1
				continue
			41: # ')'
				tokens.append(OpenUITokens.make(OpenUITokens.RPAREN))
				i += 1
				continue
			91: # '['
				tokens.append(OpenUITokens.make(OpenUITokens.LBRACK))
				i += 1
				continue
			93: # ']'
				tokens.append(OpenUITokens.make(OpenUITokens.RBRACK))
				i += 1
				continue
			123: # '{'
				tokens.append(OpenUITokens.make(OpenUITokens.LBRACE))
				i += 1
				continue
			125: # '}'
				tokens.append(OpenUITokens.make(OpenUITokens.RBRACE))
				i += 1
				continue
			44: # ','
				tokens.append(OpenUITokens.make(OpenUITokens.COMMA))
				i += 1
				continue
			58: # ':'
				tokens.append(OpenUITokens.make(OpenUITokens.COLON))
				i += 1
				continue
			46: # '.'
				tokens.append(OpenUITokens.make(OpenUITokens.DOT))
				i += 1
				continue
			63: # '?'
				tokens.append(OpenUITokens.make(OpenUITokens.QUESTION))
				i += 1
				continue
			43: # '+'
				tokens.append(OpenUITokens.make(OpenUITokens.PLUS))
				i += 1
				continue
			42: # '*'
				tokens.append(OpenUITokens.make(OpenUITokens.STAR))
				i += 1
				continue
			37: # '%'
				tokens.append(OpenUITokens.make(OpenUITokens.PERCENT))
				i += 1
				continue

		# Equals / EqEq
		if cp == 61: # '='
			if i + 1 < n and src.unicode_at(i + 1) == 61:
				tokens.append(OpenUITokens.make(OpenUITokens.EQ_EQ))
				i += 2
			else:
				tokens.append(OpenUITokens.make(OpenUITokens.EQUALS))
				i += 1
			continue

		# Not / NotEq
		if cp == 33: # '!'
			if i + 1 < n and src.unicode_at(i + 1) == 61:
				tokens.append(OpenUITokens.make(OpenUITokens.NOT_EQ))
				i += 2
			else:
				tokens.append(OpenUITokens.make(OpenUITokens.NOT_TOK))
				i += 1
			continue

		# Greater / GreaterEq
		if cp == 62: # '>'
			if i + 1 < n and src.unicode_at(i + 1) == 61:
				tokens.append(OpenUITokens.make(OpenUITokens.GREATER_EQ))
				i += 2
			else:
				tokens.append(OpenUITokens.make(OpenUITokens.GREATER))
				i += 1
			continue

		# Less / LessEq
		if cp == 60: # '<'
			if i + 1 < n and src.unicode_at(i + 1) == 61:
				tokens.append(OpenUITokens.make(OpenUITokens.LESS_EQ))
				i += 2
			else:
				tokens.append(OpenUITokens.make(OpenUITokens.LESS))
				i += 1
			continue

		# And (& or &&)
		if cp == 38: # '&'
			if i + 1 < n and src.unicode_at(i + 1) == 38:
				tokens.append(OpenUITokens.make(OpenUITokens.AND_TOK))
				i += 2
			else:
				tokens.append(OpenUITokens.make(OpenUITokens.AND_TOK))
				i += 1
			continue

		# Or (| or ||)
		if cp == 124: # '|'
			if i + 1 < n and src.unicode_at(i + 1) == 124:
				tokens.append(OpenUITokens.make(OpenUITokens.OR_TOK))
				i += 2
			else:
				tokens.append(OpenUITokens.make(OpenUITokens.OR_TOK))
				i += 1
			continue

		# Line comments: # or // to end of line
		if cp == 35 or (cp == 47 and i + 1 < n and src.unicode_at(i + 1) == 47):
			while i < n and src.unicode_at(i) != 10:
				i += 1
			continue

		# Slash
		if cp == 47: # '/'
			tokens.append(OpenUITokens.make(OpenUITokens.SLASH))
			i += 1
			continue

		# Double-quoted string literal: "..."
		if cp == 34: # '"'
			var start: int = i
			i += 1
			var is_closed: bool = false
			while i < n:
				var sc: int = src.unicode_at(i)
				if sc == 92: # '\'
					i += 2
				elif sc == 34: # '"'
					i += 1
					is_closed = true
					break
				else:
					i += 1
			var end_idx: int = mini(i, n)
			var raw_str: String = src.substr(start, end_idx - start)
			var candidate: String = raw_str if is_closed else (raw_str + "\"")
			var parsed: Dictionary = _parse_json_string(candidate)
			if parsed["ok"]:
				tokens.append(OpenUITokens.make(OpenUITokens.STR, parsed["value"]))
			else:
				tokens.append(OpenUITokens.make(OpenUITokens.STR, _strip_outer_dquotes(raw_str)))
			continue

		# Single-quoted string literal: '...'
		if cp == 39: # "'"
			i += 1
			var parts: PackedStringArray = PackedStringArray()
			while i < n:
				var sc: int = src.unicode_at(i)
				if sc == 92: # '\'
					i += 1
					if i < n:
						var esc: int = src.unicode_at(i)
						if esc == 39:
							parts.append("'")
						elif esc == 92:
							parts.append("\\")
						elif esc == 110:
							parts.append("\n")
						elif esc == 116:
							parts.append("\t")
						else:
							parts.append(src.substr(i, 1))
						i += 1
				elif sc == 39: # "'"
					i += 1
					break
				else:
					var run_start: int = i
					i += 1
					while i < n and src.unicode_at(i) != 92 and src.unicode_at(i) != 39:
						i += 1
					parts.append(src.substr(run_start, i - run_start))
			tokens.append(OpenUITokens.make(OpenUITokens.STR, "".join(parts)))
			continue

		# Minus: negative number literal or subtraction operator (afterValue rule)
		if cp == 45: # '-'
			var after_value: bool = false
			if not tokens.is_empty():
				var prev_t: int = (tokens[tokens.size() - 1] as OpenUITokens.Token).t
				after_value = (
					prev_t == OpenUITokens.NUM
					or prev_t == OpenUITokens.STR
					or prev_t == OpenUITokens.IDENT
					or prev_t == OpenUITokens.TYPE
					or prev_t == OpenUITokens.RPAREN
					or prev_t == OpenUITokens.RBRACK
					or prev_t == OpenUITokens.TRUE_TOK
					or prev_t == OpenUITokens.FALSE_TOK
					or prev_t == OpenUITokens.NULL_TOK
					or prev_t == OpenUITokens.STATE_VAR
					or prev_t == OpenUITokens.BUILTIN_CALL
				)
			if not after_value and i + 1 < n and _is_digit(src.unicode_at(i + 1)):
				# Fall through to number literal parsing
				pass
			else:
				tokens.append(OpenUITokens.make(OpenUITokens.MINUS))
				i += 1
				continue

		# Number literal: 42, -3, 1.5, 1e10
		if _is_digit(cp) or (cp == 45 and i + 1 < n and _is_digit(src.unicode_at(i + 1))):
			var start: int = i
			if src.unicode_at(i) == 45:
				i += 1
			while i < n and _is_digit(src.unicode_at(i)):
				i += 1
			if i < n and src.unicode_at(i) == 46 and i + 1 < n and _is_digit(src.unicode_at(i + 1)):
				i += 1
				while i < n and _is_digit(src.unicode_at(i)):
					i += 1
			if i < n and (src.unicode_at(i) == 101 or src.unicode_at(i) == 69):
				i += 1
				if i < n and (src.unicode_at(i) == 43 or src.unicode_at(i) == 45):
					i += 1
				while i < n and _is_digit(src.unicode_at(i)):
					i += 1
			var num_str: String = src.substr(start, i - start)
			var num_f: float = OpenUICoercion.js_number_strict(num_str)
			tokens.append(OpenUITokens.make(OpenUITokens.NUM, OpenUICoercion.normalize_number(num_f)))
			continue

		# State variable: $identifier
		if cp == 36 and i + 1 < n and _is_alpha(src.unicode_at(i + 1)): # '$'
			var start: int = i
			i += 1
			while i < n and _is_ident_char(src.unicode_at(i)):
				i += 1
			tokens.append(OpenUITokens.make(OpenUITokens.STATE_VAR, src.substr(start, i - start), start))
			continue

		# Keyword or identifier
		if _is_alpha(cp):
			var start: int = i
			while i < n and _is_ident_char(src.unicode_at(i)):
				i += 1
			var word: String = src.substr(start, i - start)
			if word == "true":
				tokens.append(OpenUITokens.make(OpenUITokens.TRUE_TOK))
				continue
			if word == "false":
				tokens.append(OpenUITokens.make(OpenUITokens.FALSE_TOK))
				continue
			if word == "null":
				tokens.append(OpenUITokens.make(OpenUITokens.NULL_TOK))
				continue
			var kind: int = OpenUITokens.TYPE if _is_upper(cp) else OpenUITokens.IDENT
			tokens.append(OpenUITokens.make(kind, word, start))
			continue

		# Builtin call: @identifier
		if cp == 64 and i + 1 < n and _is_alpha(src.unicode_at(i + 1)): # '@'
			i += 1
			var start: int = i
			while i < n and _is_ident_char(src.unicode_at(i)):
				i += 1
			tokens.append(OpenUITokens.make(OpenUITokens.BUILTIN_CALL, src.substr(start, i - start)))
			continue

		# Unknown character (e.g., emojis, stray semicolons) — skip
		i += 1

	tokens.append(OpenUITokens.make(OpenUITokens.EOF, null, n))
	return tokens
