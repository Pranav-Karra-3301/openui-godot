class_name OpenUICoercion
extends RefCounted

## ECMA-262 / OpenUI Lang coercion, rounding, locale collation, and equality helpers.

## Latin diacritic decomposition table: codepoint -> [base_codepoint, accent_rank, is_upper]
static var _ACCENT_MAP: Dictionary = {}
static var _ACCENT_MAP_INIT: bool = false

static func _init_accent_map() -> void:
	if _ACCENT_MAP_INIT:
		return
	_ACCENT_MAP_INIT = true
	# Format: char -> [base_lower_str, accent_rank (1..), is_upper (0 or 1)]
	var entries: Array = [
		# A
		["á", "a", 1, 0], ["Á", "a", 1, 1],
		["à", "a", 2, 0], ["À", "a", 2, 1],
		["â", "a", 3, 0], ["Â", "a", 3, 1],
		["ä", "a", 4, 0], ["Ä", "a", 4, 1],
		["ã", "a", 5, 0], ["Ã", "a", 5, 1],
		["å", "a", 6, 0], ["Å", "a", 6, 1],
		["ā", "a", 7, 0], ["Ā", "a", 7, 1],
		["ă", "a", 8, 0], ["Ă", "a", 8, 1],
		["ą", "a", 9, 0], ["Ą", "a", 9, 1],
		# C
		["ć", "c", 1, 0], ["Ć", "c", 1, 1],
		["ĉ", "c", 2, 0], ["Ĉ", "c", 2, 1],
		["ċ", "c", 3, 0], ["Ċ", "c", 3, 1],
		["č", "c", 4, 0], ["Č", "c", 4, 1],
		["ç", "c", 5, 0], ["Ç", "c", 5, 1],
		# D
		["ď", "d", 1, 0], ["Ď", "d", 1, 1],
		["đ", "d", 2, 0], ["Đ", "d", 2, 1],
		# E
		["é", "e", 1, 0], ["É", "e", 1, 1],
		["è", "e", 2, 0], ["È", "e", 2, 1],
		["ê", "e", 3, 0], ["Ê", "e", 3, 1],
		["ë", "e", 4, 0], ["Ë", "e", 4, 1],
		["ē", "e", 5, 0], ["Ē", "e", 5, 1],
		["ĕ", "e", 6, 0], ["Ĕ", "e", 6, 1],
		["ė", "e", 7, 0], ["Ė", "e", 7, 1],
		["ę", "e", 8, 0], ["Ę", "e", 8, 1],
		["ě", "e", 9, 0], ["Ě", "e", 9, 1],
		# G
		["ĝ", "g", 1, 0], ["Ĝ", "g", 1, 1],
		["ğ", "g", 2, 0], ["Ğ", "g", 2, 1],
		["ġ", "g", 3, 0], ["Ġ", "g", 3, 1],
		["ģ", "g", 4, 0], ["Ģ", "g", 4, 1],
		# H
		["ĥ", "h", 1, 0], ["Ĥ", "h", 1, 1],
		["ħ", "h", 2, 0], ["Ħ", "h", 2, 1],
		# I
		["í", "i", 1, 0], ["Í", "i", 1, 1],
		["ì", "i", 2, 0], ["Ì", "i", 2, 1],
		["î", "i", 3, 0], ["Î", "i", 3, 1],
		["ï", "i", 4, 0], ["Ï", "i", 4, 1],
		["ĩ", "i", 5, 0], ["Ĩ", "i", 5, 1],
		["ī", "i", 6, 0], ["Ī", "i", 6, 1],
		["ĭ", "i", 7, 0], ["Ĭ", "i", 7, 1],
		["į", "i", 8, 0], ["Į", "i", 8, 1],
		["ı", "i", 9, 0], ["İ", "i", 9, 1],
		# J
		["ĵ", "j", 1, 0], ["Ĵ", "j", 1, 1],
		# K
		["ķ", "k", 1, 0], ["Ķ", "k", 1, 1],
		# L
		["ĺ", "l", 1, 0], ["Ĺ", "l", 1, 1],
		["ļ", "l", 2, 0], ["Ļ", "l", 2, 1],
		["ľ", "l", 3, 0], ["Ľ", "l", 3, 1],
		["ł", "l", 4, 0], ["Ł", "l", 4, 1],
		# N
		["ń", "n", 1, 0], ["Ń", "n", 1, 1],
		["ñ", "n", 2, 0], ["Ñ", "n", 2, 1],
		["ņ", "n", 3, 0], ["Ņ", "n", 3, 1],
		["ň", "n", 4, 0], ["Ň", "n", 4, 1],
		# O
		["ó", "o", 1, 0], ["Ó", "o", 1, 1],
		["ò", "o", 2, 0], ["Ò", "o", 2, 1],
		["ô", "o", 3, 0], ["Ô", "o", 3, 1],
		["ö", "o", 4, 0], ["Ö", "o", 4, 1],
		["õ", "o", 5, 0], ["Õ", "o", 5, 1],
		["ø", "o", 6, 0], ["Ø", "o", 6, 1],
		["ō", "o", 7, 0], ["Ō", "o", 7, 1],
		["ŏ", "o", 8, 0], ["Ŏ", "o", 8, 1],
		["ő", "o", 9, 0], ["Ő", "o", 9, 1],
		# R
		["ŕ", "r", 1, 0], ["Ŕ", "r", 1, 1],
		["ŗ", "r", 2, 0], ["Ŗ", "r", 2, 1],
		["ř", "r", 3, 0], ["Ř", "r", 3, 1],
		# S
		["ś", "s", 1, 0], ["Ś", "s", 1, 1],
		["ŝ", "s", 2, 0], ["Ŝ", "s", 2, 1],
		["ş", "s", 3, 0], ["Ş", "s", 3, 1],
		["š", "s", 4, 0], ["Š", "s", 4, 1],
		# T
		["ţ", "t", 1, 0], ["Ţ", "t", 1, 1],
		["ť", "t", 2, 0], ["Ť", "t", 2, 1],
		["ŧ", "t", 3, 0], ["Ŧ", "t", 3, 1],
		# U
		["ú", "u", 1, 0], ["Ú", "u", 1, 1],
		["ù", "u", 2, 0], ["Ù", "u", 2, 1],
		["û", "u", 3, 0], ["Û", "u", 3, 1],
		["ü", "u", 4, 0], ["Ü", "u", 4, 1],
		["ũ", "u", 5, 0], ["Ũ", "u", 5, 1],
		["ū", "u", 6, 0], ["Ū", "u", 6, 1],
		["ŭ", "u", 7, 0], ["Ŭ", "u", 7, 1],
		["ů", "u", 8, 0], ["Ů", "u", 8, 1],
		["ű", "u", 9, 0], ["Ű", "u", 9, 1],
		["ų", "u", 10, 0], ["Ų", "u", 10, 1],
		# W
		["ŵ", "w", 1, 0], ["Ŵ", "w", 1, 1],
		# Y
		["ý", "y", 1, 0], ["Ý", "y", 1, 1],
		["ÿ", "y", 2, 0], ["Ÿ", "y", 2, 1],
		["ŷ", "y", 3, 0], ["Ŷ", "y", 3, 1],
		# Z
		["ź", "z", 1, 0], ["Ź", "z", 1, 1],
		["ż", "z", 2, 0], ["Ż", "z", 2, 1],
		["ž", "z", 3, 0], ["Ž", "z", 3, 1],
	]
	for e in entries:
		var cp: int = (e[0] as String).unicode_at(0)
		var base_cp: int = (e[1] as String).unicode_at(0)
		_ACCENT_MAP[cp] = [base_cp, e[2], e[3]]

## ECMA-262 Number(str): returns NAN when invalid, 0.0 for empty/whitespace-only strings.
static func js_number_strict(s: String) -> float:
	var trimmed: String = s.strip_edges()
	if trimmed.is_empty():
		return 0.0
	if trimmed == "Infinity" or trimmed == "+Infinity":
		return INF
	if trimmed == "-Infinity":
		return -INF
	# Hexadecimal 0x / 0X
	if trimmed.length() > 2 and (trimmed.begins_with("0x") or trimmed.begins_with("0X")):
		var hex_part: String = trimmed.substr(2)
		if hex_part.is_valid_hex_number(false):
			return float(hex_part.hex_to_int())
		return NAN
	# Binary 0b / 0B
	if trimmed.length() > 2 and (trimmed.begins_with("0b") or trimmed.begins_with("0B")):
		var acc: float = 0.0
		for i in range(2, trimmed.length()):
			var ch: int = trimmed.unicode_at(i)
			if ch == 48:
				acc = acc * 2.0
			elif ch == 49:
				acc = acc * 2.0 + 1.0
			else:
				return NAN
		return acc
	# Octal 0o / 0O
	if trimmed.length() > 2 and (trimmed.begins_with("0o") or trimmed.begins_with("0O")):
		var acc: float = 0.0
		for i in range(2, trimmed.length()):
			var ch: int = trimmed.unicode_at(i)
			if ch >= 48 and ch <= 55:
				acc = acc * 8.0 + float(ch - 48)
			else:
				return NAN
		return acc
	# Decimal literal validation: ^[+-]?(\d+(\.\d*)?|\.\d+)([eE][+-]?\d+)?$
	var idx: int = 0
	var n: int = trimmed.length()
	if idx < n and (trimmed.unicode_at(idx) == 43 or trimmed.unicode_at(idx) == 45):
		idx += 1
	var int_digits: int = 0
	while idx < n and trimmed.unicode_at(idx) >= 48 and trimmed.unicode_at(idx) <= 57:
		int_digits += 1
		idx += 1
	var frac_digits: int = 0
	if idx < n and trimmed.unicode_at(idx) == 46: # '.'
		idx += 1
		while idx < n and trimmed.unicode_at(idx) >= 48 and trimmed.unicode_at(idx) <= 57:
			frac_digits += 1
			idx += 1
	if int_digits == 0 and frac_digits == 0:
		return NAN
	if idx < n and (trimmed.unicode_at(idx) == 101 or trimmed.unicode_at(idx) == 69): # 'e'/'E'
		idx += 1
		if idx < n and (trimmed.unicode_at(idx) == 43 or trimmed.unicode_at(idx) == 45):
			idx += 1
		var exp_digits: int = 0
		while idx < n and trimmed.unicode_at(idx) >= 48 and trimmed.unicode_at(idx) <= 57:
			exp_digits += 1
			idx += 1
		if exp_digits == 0:
			return NAN
	if idx != n:
		return NAN
	return trimmed.to_float()

## ECMA-262 parseFloat(str): parses leading decimal float prefix, returns NAN if none.
static func js_parse_float(s: String) -> float:
	var trimmed: String = s.strip_edges(true, false)
	if trimmed.is_empty():
		return NAN
	if trimmed.begins_with("Infinity") or trimmed.begins_with("+Infinity"):
		return INF
	if trimmed.begins_with("-Infinity"):
		return -INF
	var idx: int = 0
	var n: int = trimmed.length()
	if idx < n and (trimmed.unicode_at(idx) == 43 or trimmed.unicode_at(idx) == 45):
		idx += 1
	var int_digits: int = 0
	while idx < n and trimmed.unicode_at(idx) >= 48 and trimmed.unicode_at(idx) <= 57:
		int_digits += 1
		idx += 1
	var frac_digits: int = 0
	if idx < n and trimmed.unicode_at(idx) == 46:
		idx += 1
		while idx < n and trimmed.unicode_at(idx) >= 48 and trimmed.unicode_at(idx) <= 57:
			frac_digits += 1
			idx += 1
	if int_digits == 0 and frac_digits == 0:
		return NAN
	var end_valid: int = idx
	if idx < n and (trimmed.unicode_at(idx) == 101 or trimmed.unicode_at(idx) == 69):
		var exp_idx: int = idx + 1
		if exp_idx < n and (trimmed.unicode_at(exp_idx) == 43 or trimmed.unicode_at(exp_idx) == 45):
			exp_idx += 1
		var exp_digits: int = 0
		while exp_idx < n and trimmed.unicode_at(exp_idx) >= 48 and trimmed.unicode_at(exp_idx) <= 57:
			exp_digits += 1
			exp_idx += 1
		if exp_digits > 0:
			end_valid = exp_idx
	return trimmed.substr(0, end_valid).to_float()

## True when a value is numeric for @Sort (number or non-empty valid numeric string).
static func is_js_numeric(v: Variant) -> bool:
	var t: int = typeof(v)
	if t == TYPE_INT:
		return true
	if t == TYPE_FLOAT:
		return not is_nan(v)
	if t == TYPE_STRING:
		var s: String = v
		if s.is_empty():
			return false
		return not is_nan(js_number_strict(s))
	return false

## OpenUI Lang toNumber coercion (matches lang-core builtins.ts: NaN/non-numeric -> 0).
static func to_number(v: Variant) -> float:
	var t: int = typeof(v)
	if t == TYPE_INT:
		return float(v)
	if t == TYPE_FLOAT:
		return v
	if t == TYPE_BOOL:
		return 1.0 if v else 0.0
	if t == TYPE_STRING:
		var n: float = js_number_strict(v)
		return 0.0 if is_nan(n) else n
	return 0.0

## ECMA-262 ToBoolean: [] and {} are truthy; 0, -0, NaN, "", null, false, undefined are falsy.
static func to_boolean(v: Variant) -> bool:
	var t: int = typeof(v)
	if t == TYPE_NIL:
		return false
	if t == TYPE_BOOL:
		return v
	if t == TYPE_INT:
		return v != 0
	if t == TYPE_FLOAT:
		return v != 0.0 and not is_nan(v)
	if t == TYPE_STRING:
		return not (v as String).is_empty()
	if t == TYPE_OBJECT:
		if OpenUISentinels.is_undefined(v) or OpenUISentinels.is_invalid(v):
			return false
		return true
	# Array and Dictionary are always truthy in JS (even when empty).
	return true

## ECMA-262 Abstract Equality Comparison (==).
static func loose_eq(a: Variant, b: Variant) -> bool:
	var a_null: bool = a == null or OpenUISentinels.is_undefined(a)
	var b_null: bool = b == null or OpenUISentinels.is_undefined(b)
	if a_null and b_null:
		return true
	if a_null or b_null:
		return false

	var ta: int = typeof(a)
	var tb: int = typeof(b)
	var a_num: bool = ta == TYPE_INT or ta == TYPE_FLOAT
	var b_num: bool = tb == TYPE_INT or tb == TYPE_FLOAT

	if a_num and b_num:
		var fa: float = float(a)
		var fb: float = float(b)
		if is_nan(fa) or is_nan(fb):
			return false
		return fa == fb
	if ta == TYPE_STRING and tb == TYPE_STRING:
		return a == b
	if ta == TYPE_BOOL and tb == TYPE_BOOL:
		return a == b
	if ta == TYPE_BOOL:
		return loose_eq(1.0 if a else 0.0, b)
	if tb == TYPE_BOOL:
		return loose_eq(a, 1.0 if b else 0.0)
	if a_num and tb == TYPE_STRING:
		var nb: float = js_number_strict(b)
		if is_nan(nb):
			return false
		var fa: float = float(a)
		if is_nan(fa):
			return false
		return fa == nb
	if ta == TYPE_STRING and b_num:
		var na: float = js_number_strict(a)
		if is_nan(na):
			return false
		var fb: float = float(b)
		if is_nan(fb):
			return false
		return na == fb
	var a_obj: bool = ta == TYPE_ARRAY or ta == TYPE_DICTIONARY or ta == TYPE_OBJECT
	var b_obj: bool = tb == TYPE_ARRAY or tb == TYPE_DICTIONARY or tb == TYPE_OBJECT
	if a_obj and b_obj:
		return is_same(a, b)
	if a_obj and (b_num or tb == TYPE_STRING):
		return loose_eq(to_js_string(a), b)
	if (a_num or ta == TYPE_STRING) and b_obj:
		return loose_eq(a, to_js_string(b))
	return false

## Convert any value to its JavaScript String(v) representation.
static func to_js_string(v: Variant, depth: int = 0) -> String:
	if depth > 64:
		return ""
	var t: int = typeof(v)
	if t == TYPE_NIL:
		return "null"
	if t == TYPE_BOOL:
		return "true" if v else "false"
	if t == TYPE_INT:
		return str(v)
	if t == TYPE_FLOAT:
		return _float_to_js_string(v)
	if t == TYPE_STRING:
		return v
	if t == TYPE_ARRAY:
		var parts: PackedStringArray = PackedStringArray()
		for item in (v as Array):
			if item == null or OpenUISentinels.is_undefined(item):
				parts.append("")
			else:
				parts.append(to_js_string(item, depth + 1))
		return ",".join(parts)
	if t == TYPE_DICTIONARY:
		return "[object Object]"
	if t == TYPE_OBJECT:
		if OpenUISentinels.is_undefined(v):
			return "undefined"
		return "[object Object]"
	return str(v)

## Equivalent to JS `String(v ?? "")` used in `+` string concatenation, `@Sort`, `@Filter`.
static func to_js_string_or_empty(v: Variant) -> String:
	if v == null or OpenUISentinels.is_undefined(v):
		return ""
	return to_js_string(v)

static func _float_to_js_string(f: float) -> String:
	if is_nan(f):
		return "NaN"
	if is_inf(f):
		return "-Infinity" if f < 0.0 else "Infinity"
	if f == 0.0:
		return "0"
	# Whole numbers representable cleanly as int (avoids "1.0", "5.0")
	if f == floor(f) and abs(f) < 9007199254740992.0:
		return str(int(f))
	return str(f)

## Normalize numeric Variant to int when an exact safe integer, else float (for clean JSON/ops).
static func normalize_number(f: float) -> Variant:
	if is_nan(f) or is_inf(f):
		return f
	if f == 0.0:
		return 0
	if f == floor(f) and abs(f) <= 9007199254740991.0:
		return int(f)
	return f

## JavaScript Math.round(x): round half toward +Infinity (floor(x + 0.5)).
static func js_round(x: float) -> float:
	if is_nan(x) or is_inf(x):
		return x
	var r: float = floor(x + 0.5)
	return 0.0 if r == 0.0 else r

## Extract [primary_key, accent_rank, case_rank] for one Unicode codepoint.
static func _collation_key(cp: int) -> Array:
	_init_accent_map()
	if _ACCENT_MAP.has(cp):
		return _ACCENT_MAP[cp]
	# ASCII lowercase a-z
	if cp >= 97 and cp <= 122:
		return [cp, 0, 0]
	# ASCII uppercase A-Z
	if cp >= 65 and cp <= 90:
		return [cp + 32, 0, 1]
	# Digits 0-9 (sort before letters in UCA)
	if cp >= 48 and cp <= 57:
		return [cp, 0, 0]
	# Other characters: fold lowercase for basic Unicode scripts
	var ch: String = String.chr(cp)
	var low: String = ch.to_lower()
	if low != ch and low.length() == 1:
		return [low.unicode_at(0), 0, 1]
	return [cp, 0, 0]

## Multi-level UCA / JS en-US localeCompare:
## Level 1: base char (diacritic & case insensitive), Level 2: accent, Level 3: lowercase < uppercase, Level 4: codepoint.
## Passes ["b","B","a","é","Z"] -> ["a","b","B","é","Z"].
static func locale_compare(a: String, b: String) -> int:
	if a == b:
		return 0
	var la: int = a.length()
	var lb: int = b.length()
	var min_len: int = mini(la, lb)

	# Level 1: Primary (base letter)
	for i in range(min_len):
		var ka: Array = _collation_key(a.unicode_at(i))
		var kb: Array = _collation_key(b.unicode_at(i))
		if ka[0] != kb[0]:
			return -1 if ka[0] < kb[0] else 1
	if la != lb:
		return -1 if la < lb else 1

	# Level 2: Secondary (diacritics)
	for i in range(min_len):
		var ka: Array = _collation_key(a.unicode_at(i))
		var kb: Array = _collation_key(b.unicode_at(i))
		if ka[1] != kb[1]:
			return -1 if ka[1] < kb[1] else 1

	# Level 3: Tertiary (case: lowercase=0 before uppercase=1)
	for i in range(min_len):
		var ka: Array = _collation_key(a.unicode_at(i))
		var kb: Array = _collation_key(b.unicode_at(i))
		if ka[2] != kb[2]:
			return -1 if ka[2] < kb[2] else 1

	# Level 4: Raw codepoint tie-breaker
	for i in range(min_len):
		var ca: int = a.unicode_at(i)
		var cb: int = b.unicode_at(i)
		if ca != cb:
			return -1 if ca < cb else 1
	return 0

## Deterministic JSON stringify with sorted keys and a hard length cap.
static func stable_stringify(v: Variant, max_len: int = 4194304) -> String:
	var buf: Array = [] # Array of String pieces
	var state: Dictionary = { "len": 0, "max": max_len, "exceeded": false }
	_stringify_walk(v, buf, state, 0)
	var out: String = "".join(PackedStringArray(buf))
	if out.length() > max_len:
		return out.substr(0, max_len)
	return out

static func _append_piece(piece: String, buf: Array, state: Dictionary) -> void:
	if state["exceeded"]:
		return
	buf.append(piece)
	state["len"] = int(state["len"]) + piece.length()
	if int(state["len"]) >= int(state["max"]):
		state["exceeded"] = true

static func _stringify_walk(v: Variant, buf: Array, state: Dictionary, depth: int) -> void:
	if state["exceeded"]:
		return
	if depth > 128:
		_append_piece("null", buf, state)
		return
	var t: int = typeof(v)
	if t == TYPE_NIL:
		_append_piece("null", buf, state)
		return
	if t == TYPE_BOOL:
		_append_piece("true" if v else "false", buf, state)
		return
	if t == TYPE_INT:
		_append_piece(str(v), buf, state)
		return
	if t == TYPE_FLOAT:
		if is_nan(v) or is_inf(v):
			_append_piece("null", buf, state)
		else:
			_append_piece(_float_to_js_string(v), buf, state)
		return
	if t == TYPE_STRING:
		_append_piece(JSON.stringify(v), buf, state)
		return
	if t == TYPE_ARRAY:
		_append_piece("[", buf, state)
		var arr: Array = v
		for i in range(arr.size()):
			if state["exceeded"]:
				break
			if i > 0:
				_append_piece(",", buf, state)
			_stringify_walk(arr[i], buf, state, depth + 1)
		_append_piece("]", buf, state)
		return
	if t == TYPE_DICTIONARY:
		_append_piece("{", buf, state)
		var dict: Dictionary = v
		var keys: Array = dict.keys()
		keys.sort()
		var first: bool = true
		for k in keys:
			if state["exceeded"]:
				break
			var val: Variant = dict[k]
			if OpenUISentinels.is_undefined(val):
				continue
			if not first:
				_append_piece(",", buf, state)
			first = false
			_append_piece(JSON.stringify(str(k)) + ":", buf, state)
			_stringify_walk(val, buf, state, depth + 1)
		_append_piece("}", buf, state)
		return
	_append_piece("null", buf, state)

## Strict deep structural equality for JSON values (treats int 1 == float 1.0, never bool == int).
static func deep_equal(a: Variant, b: Variant, depth: int = 0) -> bool:
	if depth > 128:
		return false
	var a_null: bool = a == null or OpenUISentinels.is_undefined(a)
	var b_null: bool = b == null or OpenUISentinels.is_undefined(b)
	if a_null and b_null:
		return true
	if a_null or b_null:
		return false

	var ta: int = typeof(a)
	var tb: int = typeof(b)
	var a_num: bool = ta == TYPE_INT or ta == TYPE_FLOAT
	var b_num: bool = tb == TYPE_INT or tb == TYPE_FLOAT
	if a_num and b_num:
		var fa: float = float(a)
		var fb: float = float(b)
		if is_nan(fa) or is_nan(fb):
			return is_nan(fa) and is_nan(fb)
		return fa == fb
	if ta != tb:
		return false
	if ta == TYPE_BOOL or ta == TYPE_STRING:
		return a == b
	if ta == TYPE_ARRAY:
		var aa: Array = a
		var ab: Array = b
		if aa.size() != ab.size():
			return false
		for i in range(aa.size()):
			if not deep_equal(aa[i], ab[i], depth + 1):
				return false
		return true
	if ta == TYPE_DICTIONARY:
		var da: Dictionary = a
		var db: Dictionary = b
		if da.size() != db.size():
			return false
		for k in da:
			if not db.has(k):
				return false
			if not deep_equal(da[k], db[k], depth + 1):
				return false
		return true
	return a == b
