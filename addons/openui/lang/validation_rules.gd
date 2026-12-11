class_name OpenUIValidationRules
extends RefCounted

## Form & field validation rules (OpenUI Lang spec section 5.4).
## Implements all 9 built-in rules: required, email, url, numeric, min, max,
## minLength, maxLength, pattern (with PCRE2 safety guard).

const NUMERIC_RULES: Dictionary = {
	"min": true,
	"max": true,
	"minLength": true,
	"maxLength": true,
}

const MAX_PATTERN_LENGTH: int = 512
const MAX_REGEX_CACHE: int = 128

static var _email_re: RegEx = null
static var _scheme_re: RegEx = null
static var _pattern_cache: Dictionary = {} # pat: String -> RegEx or null
static var _pattern_lru: Array = [] # Array[String], oldest at 0

static func _ensure_regexes() -> void:
	if _email_re == null:
		_email_re = RegEx.new()
		_email_re.compile("^[^\\s@]+@[^\\s@]+\\.[^\\s@]+$")
	if _scheme_re == null:
		_scheme_re = RegEx.new()
		_scheme_re.compile("^[A-Za-z][A-Za-z0-9+.-]*:")

static func parse_rule(rule: String) -> Dictionary:
	var colon_idx: int = rule.find(":")
	if colon_idx == -1:
		return { "type": rule }
	var rule_type: String = rule.substr(0, colon_idx)
	var raw_arg: String = rule.substr(colon_idx + 1)
	if NUMERIC_RULES.has(rule_type):
		var num: float = OpenUICoercion.js_number_strict(raw_arg)
		if not is_nan(num):
			return { "type": rule_type, "arg": OpenUICoercion.normalize_number(num) }
	return { "type": rule_type, "arg": raw_arg }

static func parse_rules(rules: Variant) -> Array:
	if typeof(rules) != TYPE_ARRAY:
		return []
	var out: Array = []
	for r in (rules as Array):
		if typeof(r) == TYPE_STRING:
			out.append(parse_rule(r))
	return out

static func parse_structured_rules(rules: Variant) -> Array:
	if typeof(rules) != TYPE_DICTIONARY:
		return []
	var obj: Dictionary = rules
	var out: Array = []
	for key in obj:
		var val: Variant = obj[key]
		if val == null or (typeof(val) == TYPE_BOOL and val == false):
			continue
		if typeof(val) == TYPE_BOOL and val == true:
			out.append({ "type": str(key) })
		else:
			out.append({ "type": str(key), "arg": val })
	return out

static func _is_empty(value: Variant, depth: int = 0) -> bool:
	if depth > 32:
		return true
	if value == null:
		return true
	var t: int = typeof(value)
	if t == TYPE_STRING:
		return (value as String).is_empty()
	if t == TYPE_ARRAY:
		return (value as Array).is_empty()
	if t == TYPE_DICTIONARY:
		var d: Dictionary = value
		if d.has("value"):
			return _is_empty(d["value"], depth + 1)
		return d.is_empty()
	return false

static func _is_valid_url(s: String) -> bool:
	_ensure_regexes()
	var m: RegExMatch = _scheme_re.search(s)
	if m == null:
		return false
	var colon_pos: int = s.find(":")
	var scheme: String = s.substr(0, colon_pos).to_lower()
	var rest: String = s.substr(colon_pos + 1)
	# Reject ASCII control chars or spaces in URL
	for i in range(s.length()):
		var cp: int = s.unicode_at(i)
		if cp <= 32 or cp == 127:
			return false
	# Special WHATWG schemes require // + non-empty host (except file://)
	if scheme in ["http", "https", "ws", "wss", "ftp"]:
		if not rest.begins_with("//"):
			return false
		var after_slashes: String = rest.substr(2)
		if after_slashes.is_empty():
			return false
		var host_end: int = after_slashes.length()
		for sep in ["/", "?", "#"]:
			var idx: int = after_slashes.find(sep)
			if idx != -1 and idx < host_end:
				host_end = idx
		var authority: String = after_slashes.substr(0, host_end)
		if authority.is_empty():
			return false
		# Strip optional userinfo@
		var at_idx: int = authority.rfind("@")
		var host_port: String = authority.substr(at_idx + 1) if at_idx != -1 else authority
		if host_port.is_empty():
			return false
		# Handle IPv6 [::1]:port vs host:port
		if host_port.begins_with("["):
			var close_br: int = host_port.find("]")
			if close_br <= 1:
				return false
			var after_br: String = host_port.substr(close_br + 1)
			if not after_br.is_empty():
				if not after_br.begins_with(":"):
					return false
				var port_s: String = after_br.substr(1)
				if not port_s.is_empty() and not port_s.is_valid_int():
					return false
			return true
		var port_colon: int = host_port.rfind(":")
		var host: String = host_port
		if port_colon != -1:
			var port_s: String = host_port.substr(port_colon + 1)
			if not port_s.is_empty():
				if not port_s.is_valid_int():
					return false
				var port_i: int = port_s.to_int()
				if port_i < 0 or port_i > 65535:
					return false
			host = host_port.substr(0, port_colon)
		return not host.is_empty()
	if scheme == "file":
		return rest.begins_with("//") or rest.begins_with("/")
	return true

static func _parse_brace_quantifier(pat: String, start_pos: int) -> Dictionary:
	var n: int = pat.length()
	var i: int = start_pos + 1
	var m_start: int = i
	while i < n and pat.unicode_at(i) >= 48 and pat.unicode_at(i) <= 57:
		i += 1
	if i == m_start or i >= n:
		return { "ok": false }
	var m_val: int = pat.substr(m_start, i - m_start).to_int()
	var sep: int = pat.unicode_at(i)
	if sep == 125: # '}' -> {m}
		return { "ok": true, "end": i + 1, "repeating": m_val >= 2, "variable": false }
	if sep != 44: # ','
		return { "ok": false }
	i += 1
	var max_start: int = i
	while i < n and pat.unicode_at(i) >= 48 and pat.unicode_at(i) <= 57:
		i += 1
	if i >= n or pat.unicode_at(i) != 125: # '}'
		return { "ok": false }
	if i == max_start: # {m,} unbounded
		return { "ok": true, "end": i + 1, "repeating": true, "variable": true }
	var max_val: int = pat.substr(max_start, i - max_start).to_int()
	return { "ok": true, "end": i + 1, "repeating": max_val >= 2, "variable": m_val != max_val }

static func _is_safe_pattern(pat: String) -> bool:
	if pat.length() > MAX_PATTERN_LENGTH:
		return false
	# Reject PCRE2 callouts and recursion
	if pat.contains("(?C") or pat.contains("(?R") or pat.contains("(?0") or pat.contains("(?&") or pat.contains("(?P>"):
		return false

	var n: int = pat.length()
	var group_stack: Array = [] # Array[{ has_quantifier, has_alternation, has_backref }]
	var in_char_class: bool = false
	var class_start: int = -1
	var i: int = 0

	while i < n:
		var ch: int = pat.unicode_at(i)
		if ch == 92: # '\'
			i += 1
			if i < n:
				if not in_char_class:
					var esc_ch: int = pat.unicode_at(i)
					if esc_ch >= 49 and esc_ch <= 57 and not group_stack.is_empty():
						(group_stack[group_stack.size() - 1] as Dictionary)["has_backref"] = true
				i += 1
			continue

		if in_char_class:
			if ch == 93 and i > class_start: # ']'
				in_char_class = false
			i += 1
			continue

		if ch == 91: # '['
			in_char_class = true
			class_start = i + 1
			if class_start < n and pat.unicode_at(class_start) == 94: # '^'
				class_start += 1
			i += 1
			continue

		if ch == 40: # '('
			if group_stack.size() >= 32:
				return false
			group_stack.append({ "has_quantifier": false, "has_alternation": false, "has_backref": false })
			i += 1
			if i < n and pat.unicode_at(i) == 63: # '(?'
				i += 1
				if i < n:
					var mch: int = pat.unicode_at(i)
					if mch == 58 or mch == 61 or mch == 33: # ':', '=', '!'
						i += 1
					elif mch == 60: # '<'
						if i + 1 < n and (pat.unicode_at(i + 1) == 61 or pat.unicode_at(i + 1) == 33):
							i += 2
						else:
							var gt: int = pat.find(">", i + 1)
							i = (gt + 1) if gt != -1 else (i + 1)
					elif mch == 80 and i + 1 < n and pat.unicode_at(i + 1) == 60: # 'P<'
						var gt: int = pat.find(">", i + 2)
						i = (gt + 1) if gt != -1 else (i + 2)
					else:
						while i < n:
							var fch: int = pat.unicode_at(i)
							if (fch >= 65 and fch <= 90) or (fch >= 97 and fch <= 122) or fch == 45:
								i += 1
							else:
								break
						if i < n and pat.unicode_at(i) == 58: # ':'
							i += 1
			continue

		if ch == 124: # '|'
			if not group_stack.is_empty():
				(group_stack[group_stack.size() - 1] as Dictionary)["has_alternation"] = true
			i += 1
			continue

		if ch == 41: # ')'
			i += 1
			if group_stack.is_empty():
				continue
			var frame: Dictionary = group_stack.pop_back()
			var group_repeating: bool = false
			var group_variable: bool = false
			if i < n:
				var next_ch: int = pat.unicode_at(i)
				if next_ch == 43 or next_ch == 42: # '+' or '*'
					group_repeating = true
					group_variable = true
					i += 1
					if i < n and (pat.unicode_at(i) == 63 or pat.unicode_at(i) == 43):
						i += 1
				elif next_ch == 63: # '?'
					group_variable = true
					i += 1
					if i < n and (pat.unicode_at(i) == 63 or pat.unicode_at(i) == 43):
						i += 1
				elif next_ch == 123: # '{'
					var bq: Dictionary = _parse_brace_quantifier(pat, i)
					if bool(bq.get("ok", false)):
						group_repeating = bool(bq["repeating"])
						group_variable = bool(bq["variable"])
						i = int(bq["end"])
						if i < n and (pat.unicode_at(i) == 63 or pat.unicode_at(i) == 43):
							i += 1
			if group_repeating:
				if bool(frame["has_quantifier"]) or bool(frame["has_alternation"]) or bool(frame["has_backref"]):
					return false
			if not group_stack.is_empty():
				var parent: Dictionary = group_stack[group_stack.size() - 1]
				if bool(frame["has_quantifier"]) or group_variable or group_repeating:
					parent["has_quantifier"] = true
				if bool(frame["has_alternation"]):
					parent["has_alternation"] = true
				if bool(frame["has_backref"]):
					parent["has_backref"] = true
			continue

		if ch == 43 or ch == 42 or ch == 63: # '+', '*', '?'
			if not group_stack.is_empty():
				(group_stack[group_stack.size() - 1] as Dictionary)["has_quantifier"] = true
			i += 1
			if i < n and (pat.unicode_at(i) == 63 or pat.unicode_at(i) == 43):
				i += 1
			continue

		if ch == 123: # '{'
			var bq: Dictionary = _parse_brace_quantifier(pat, i)
			if bool(bq.get("ok", false)):
				if not group_stack.is_empty() and (bool(bq["variable"]) or bool(bq["repeating"])):
					(group_stack[group_stack.size() - 1] as Dictionary)["has_quantifier"] = true
				i = int(bq["end"])
				if i < n and (pat.unicode_at(i) == 63 or pat.unicode_at(i) == 43):
					i += 1
				continue

		i += 1

	return true

static func _get_compiled_pattern(pat: String) -> RegEx:
	if _pattern_cache.has(pat):
		var idx: int = _pattern_lru.find(pat)
		if idx != -1 and idx != _pattern_lru.size() - 1:
			_pattern_lru.remove_at(idx)
			_pattern_lru.append(pat)
		return _pattern_cache[pat] as RegEx
	var re := RegEx.new()
	var compiled: RegEx = re if re.compile(pat) == OK else null
	if _pattern_lru.size() >= MAX_REGEX_CACHE:
		var evict_key: String = str(_pattern_lru.pop_front())
		_pattern_cache.erase(evict_key)
	_pattern_cache[pat] = compiled
	_pattern_lru.append(pat)
	return compiled

static func _run_builtin(rule_type: String, value: Variant, arg: Variant) -> Variant:
	_ensure_regexes()
	match rule_type:
		"required":
			if _is_empty(value):
				return "This field is required"
			if typeof(value) == TYPE_DICTIONARY:
				var vals: Array = (value as Dictionary).values()
				if not vals.is_empty():
					var all_bool: bool = true
					var any_true: bool = false
					for v in vals:
						if typeof(v) != TYPE_BOOL:
							all_bool = false
							break
						if v:
							any_true = true
					if all_bool and not any_true:
						return "At least one option is required"
			return null

		"email":
			if _is_empty(value):
				return null
			if typeof(value) != TYPE_STRING:
				return "Please enter a valid email"
			return null if _email_re.search(value) != null else "Please enter a valid email"

		"url":
			if _is_empty(value):
				return null
			if typeof(value) != TYPE_STRING:
				return "Please enter a valid URL"
			return null if _is_valid_url(value) else "Please enter a valid URL"

		"numeric":
			if _is_empty(value):
				return null
			var t: int = typeof(value)
			if t == TYPE_INT:
				return null
			if t == TYPE_FLOAT and not is_nan(value):
				return null
			if t == TYPE_STRING:
				var s: String = value
				if not s.strip_edges().is_empty() and not is_nan(OpenUICoercion.js_parse_float(s)):
					return null
			return "Must be a number"

		"min":
			if _is_empty(value):
				return null
			var n: float = float(value) if (typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT) else OpenUICoercion.js_parse_float(OpenUICoercion.to_js_string(value))
			if is_nan(n):
				return null
			var min_v: float = OpenUICoercion.to_number(arg)
			return null if n >= min_v else ("Must be at least %s" % OpenUICoercion.to_js_string(min_v))

		"max":
			if _is_empty(value):
				return null
			var n: float = float(value) if (typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT) else OpenUICoercion.js_parse_float(OpenUICoercion.to_js_string(value))
			if is_nan(n):
				return null
			var max_v: float = OpenUICoercion.to_number(arg)
			return null if n <= max_v else ("Must be no more than %s" % OpenUICoercion.to_js_string(max_v))

		"minLength":
			if _is_empty(value):
				return null
			if typeof(value) != TYPE_STRING:
				return null
			var min_len: float = OpenUICoercion.to_number(arg)
			return null if float((value as String).length()) >= min_len else ("Must be at least %s characters" % OpenUICoercion.to_js_string(min_len))

		"maxLength":
			if _is_empty(value):
				return null
			if typeof(value) != TYPE_STRING:
				return null
			var max_len: float = OpenUICoercion.to_number(arg)
			return null if float((value as String).length()) <= max_len else ("Must be no more than %s characters" % OpenUICoercion.to_js_string(max_len))

		"pattern":
			if _is_empty(value):
				return null
			if typeof(value) != TYPE_STRING or typeof(arg) != TYPE_STRING:
				return null
			var pat: String = arg
			if not _is_safe_pattern(pat):
				return null
			var re: RegEx = _get_compiled_pattern(pat)
			if re == null:
				return null
			return null if re.search(value) != null else "Invalid format"

		_:
			return null

## Run all rules against a value. Returns null if valid, or first error String.
static func validate(value: Variant, rules: Array, custom_validators: Dictionary = {}) -> Variant:
	for rule in rules:
		if typeof(rule) != TYPE_DICTIONARY:
			continue
		var rtype: String = str(rule.get("type", ""))
		var arg: Variant = rule.get("arg", null)
		if custom_validators.has(rtype) and custom_validators[rtype] is Callable:
			var err: Variant = (custom_validators[rtype] as Callable).call(value, arg)
			if err != null and not str(err).is_empty():
				return str(err)
			continue
		var err: Variant = _run_builtin(rtype, value, arg)
		if err != null:
			return err
	return null
