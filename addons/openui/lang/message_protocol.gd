class_name OpenUIMessageProtocol
extends RefCounted

## OpenUI Message Protocol (spec section 7):
## Marker lines around a stored/streamed response:
## `]]>openui:content?library=x`, `]]>openui:context`, `]]>openui:end`,
## `]]>openui:scripts`, `]]>openui:config`.

const PREFIX: String = "]]>openui:"
const MAX_MESSAGE_BYTES: int = 1048576

static var _marker_re: RegEx = null
static var _retry_re: RegEx = null
static var _retry_cut_re: RegEx = null

static func _ensure_regexes() -> void:
	if _marker_re == null:
		_marker_re = RegEx.new()
		_marker_re.compile("^\\]\\]>openui:([a-z]+)(?:\\?(.*))?$")
	if _retry_re == null:
		_retry_re = RegEx.new()
		_retry_re.compile("([^\\n])(?=\\]\\]>openui:content(?:\\?|\\r?\\n|$))")
	if _retry_cut_re == null:
		_retry_cut_re = RegEx.new()
		_retry_cut_re.compile("[^\\n](\\]\\]>[a-z:]*)$")

## URLSearchParams-compatible percent encoding (matches lang-core message.ts).
static func _encode_param(s: String) -> String:
	var bytes: PackedByteArray = s.to_utf8_buffer()
	var out: PackedStringArray = PackedStringArray()
	for b in bytes:
		if (b >= 65 and b <= 90) or (b >= 97 and b <= 122) or (b >= 48 and b <= 57) or b == 45 or b == 46 or b == 95 or b == 42:
			# Unreserved characters matching URLSearchParams (A-Z a-z 0-9 - . _ *)
			out.append(String.chr(b))
		elif b == 32:
			out.append("+")
		else:
			out.append("%%%02X" % b)
	return "".join(out)

static func _decode_param(s: String) -> String:
	var plus_replaced: String = s.replace("+", " ")
	var bytes: PackedByteArray = PackedByteArray()
	var i: int = 0
	var n: int = plus_replaced.length()
	while i < n:
		if plus_replaced.unicode_at(i) == 37 and i + 2 < n: # '%'
			var hex: String = plus_replaced.substr(i + 1, 2)
			if hex.is_valid_hex_number(false):
				bytes.append(hex.hex_to_int())
				i += 3
				continue
		var ch_bytes: PackedByteArray = plus_replaced.substr(i, 1).to_utf8_buffer()
		bytes.append_array(ch_bytes)
		i += 1
	return bytes.get_string_from_utf8()

static func _read_attributes(query: String) -> Dictionary:
	var out: Dictionary = {}
	if query.is_empty():
		return out
	for pair in query.split("&"):
		var eq: int = pair.find("=")
		var key: String = _decode_param(pair if eq == -1 else pair.substr(0, eq))
		if not key.is_empty():
			out[key] = "" if eq == -1 else _decode_param(pair.substr(eq + 1))
	return out

static func _strip_trailing_cr(s: String) -> String:
	if s.ends_with("\r"):
		return s.substr(0, s.length() - 1)
	return s

## Parse a stored or streaming message into:
## { content: String, context: Variant, has_context: bool, attributes: Dictionary, ended: bool, has_markers: bool }
static func parse_message(raw: String, streaming: bool = false) -> Dictionary:
	_ensure_regexes()
	# Fast path: no `]]>` anywhere
	if raw.find("]]>") == -1:
		var nl: int = raw.rfind("\n")
		var last: String = raw.substr(nl + 1)
		var held: bool = streaming and not last.is_empty() and PREFIX.begins_with(last)
		var content: String = _strip_trailing_cr(raw.substr(0, maxi(nl, 0))) if held else raw
		return {
			"content": content,
			"context": null,
			"has_context": false,
			"attributes": {},
			"ended": false,
			"has_markers": false,
		}

	# Mid-line retry content marker starts on its own line so last content wins
	var text: String = _retry_re.sub(raw, "$1\n", true)
	if streaming:
		var cut: RegExMatch = _retry_cut_re.search(text)
		if cut != null:
			var matched_tail: String = cut.get_string(1)
			if (PREFIX + "content").begins_with(matched_tail):
				text = text.substr(0, cut.get_start(0) + 1)

	var raw_lines: PackedStringArray = text.split("\n")
	var lines: Array = []
	for l in raw_lines:
		lines.append(l)

	var last_line: String = lines[lines.size() - 1] if not lines.is_empty() else ""
	var is_complete_end: bool = _strip_trailing_cr(last_line) == PREFIX + "end"
	var held_line: bool = streaming and not last_line.is_empty() and not is_complete_end and (last_line.begins_with(PREFIX) or PREFIX.begins_with(last_line))
	if held_line:
		lines.pop_back()

	var sections: Array = [{ "kind": "", "attributes": {}, "lines": [] }]
	var has_markers: bool = false
	var end_at: int = -1

	for i in range(lines.size()):
		var line: String = lines[i]
		var m: RegExMatch = _marker_re.search(_strip_trailing_cr(line))
		if m == null:
			(sections[sections.size() - 1]["lines"] as Array).append(line)
			continue
		has_markers = true
		var prev_lines: Array = sections[sections.size() - 1]["lines"]
		if not prev_lines.is_empty():
			prev_lines[prev_lines.size() - 1] = _strip_trailing_cr(prev_lines[prev_lines.size() - 1])
		var kind: String = m.get_string(1)
		if kind == "end":
			end_at = sections.size() - 1
			if i == lines.size() - 2 and lines[i + 1] == "":
				break
			continue
		var query_str: String = m.get_string(2) if m.get_group_count() >= 2 else ""
		sections.append({
			"kind": kind,
			"attributes": _read_attributes(query_str),
			"lines": [],
		})

	if held_line:
		var cur_lines: Array = sections[sections.size() - 1]["lines"]
		if not cur_lines.is_empty():
			cur_lines[cur_lines.size() - 1] = _strip_trailing_cr(cur_lines[cur_lines.size() - 1])

	# Last `content` wins; text before first marker is content only when there is no `content` marker
	var win: int = 0
	for i in range(sections.size() - 1, -1, -1):
		if sections[i]["kind"] == "content":
			win = i
			break

	var ctx_idx: int = -1
	for i in range(sections.size() - 1, -1, -1):
		if sections[i]["kind"] == "context":
			ctx_idx = i
			break

	var has_context: bool = ctx_idx > win
	var context: Variant = null
	if has_context:
		var ctx_raw: String = "\n".join(PackedStringArray(sections[ctx_idx]["lines"]))
		var json := JSON.new()
		if json.parse(ctx_raw) == OK:
			context = json.data
		else:
			context = ctx_raw

	var winner: Dictionary = sections[win]
	var ended: bool = end_at >= win
	return {
		"content": "\n".join(PackedStringArray(winner["lines"])),
		"context": context,
		"has_context": has_context,
		"attributes": winner["attributes"],
		"ended": ended,
		"has_markers": has_markers,
	}

## Build a stored message with its marker lines.
## opts: { content: String, context?: Variant, attributes?: Dictionary, end?: bool, ended?: bool }
static func build_message(opts: Dictionary) -> String:
	var content: String = str(opts.get("content", ""))
	var attributes: Dictionary = opts.get("attributes", {})
	var query_parts: PackedStringArray = PackedStringArray()
	for k in attributes:
		query_parts.append("%s=%s" % [_encode_param(str(k)), _encode_param(str(attributes[k]))])
	var query: String = "&".join(query_parts)
	var out: String = "%scontent%s\n%s" % [PREFIX, ("?" + query) if not query.is_empty() else "", content]

	if opts.has("context") and opts["context"] != null:
		var ctx_val: Variant = opts["context"]
		var ctx_str: String = ctx_val if typeof(ctx_val) == TYPE_STRING else JSON.stringify(ctx_val)
		out += "\n%scontext\n%s" % [PREFIX, ctx_str]

	var should_end: bool = bool(opts.get("end", opts.get("ended", false)))
	if should_end:
		out += "\n%send" % PREFIX
	return out
