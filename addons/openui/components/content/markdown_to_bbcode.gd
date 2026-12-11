class_name OpenUIMarkdownToBBCode
extends RefCounted
## Pure-GDScript Markdown -> Godot RichTextLabel BBCode converter.
## Supports headings (#..####), **bold**, *italic*, ~~strike~~, `inline code`,
## fenced code blocks, [links](url), bullet/numbered lists, blockquotes, and rules.
## Safely escapes raw '[' brackets so untrusted LLM text never breaks BBCode parsing.

static var _re_code_inline: RegEx = null
static var _re_link: RegEx = null
static var _re_bold_star: RegEx = null
static var _re_bold_under: RegEx = null
static var _re_italic_star: RegEx = null
static var _re_italic_under: RegEx = null
static var _re_strike: RegEx = null
static var _re_ordered_list: RegEx = null


static func _ensure_regexes() -> void:
	if _re_code_inline != null:
		return
	_re_code_inline = RegEx.new()
	_re_code_inline.compile("`([^`]+)`")
	_re_link = RegEx.new()
	_re_link.compile("\\[([^\\]]+)\\]\\(([^)\\s]+)\\)")
	_re_bold_star = RegEx.new()
	_re_bold_star.compile("\\*\\*(.+?)\\*\\*")
	_re_bold_under = RegEx.new()
	_re_bold_under.compile("__(.+?)__")
	_re_italic_star = RegEx.new()
	_re_italic_star.compile("(?<!\\*)\\*([^\\*\\n]+?)\\*(?!\\*)")
	_re_italic_under = RegEx.new()
	_re_italic_under.compile("(?<!\\w)_([^_\\n]+?)_(?!\\w)")
	_re_strike = RegEx.new()
	_re_strike.compile("~~(.+?)~~")
	_re_ordered_list = RegEx.new()
	_re_ordered_list.compile("^(\\s*)(\\d+)\\.\\s+(.*)$")


static func escape_bbcode(s: String) -> String:
	return s.replace("[", "[lb]")


static func _color_hex(c: Color) -> String:
	return "#" + c.to_html(false)


static func _is_safe_url(url: String) -> bool:
	var u := url.strip_edges().to_lower()
	return u.begins_with("https://") or u.begins_with("http://")


## Convert inline markdown (bold, italic, inline code, links, strikethrough) to BBCode.
static func convert_inline(text: String, theme_tokens: OpenUITheme = null) -> String:
	if text.is_empty():
		return ""
	_ensure_regexes()
	var t: OpenUITheme = theme_tokens if theme_tokens != null else OpenUITheme.dark()
	var link_hex := _color_hex(t.text_link())
	var code_hex := _color_hex(t.semantic_text("info"))
	var code_bg_hex := _color_hex(t.surface_sunk())

	# Step 1: Extract inline code spans before escaping/formatting
	var tokens: Array = []
	var work := ""
	var last_end := 0
	for m in _re_code_inline.search_all(text):
		var rm: RegExMatch = m
		work += text.substr(last_end, rm.get_start() - last_end)
		var idx := tokens.size()
		var inner := escape_bbcode(rm.get_string(1))
		tokens.append("[bgcolor=%s][color=%s][code] %s [/code][/color][/bgcolor]" % [code_bg_hex, code_hex, inner])
		work += "\u0001CODE%d\u0002" % idx
		last_end = rm.get_end()
	work += text.substr(last_end)

	# Step 2: Extract markdown links [label](url) before escaping '['
	var linked := ""
	last_end = 0
	for m in _re_link.search_all(work):
		var rm: RegExMatch = m
		linked += work.substr(last_end, rm.get_start() - last_end)
		var label_raw := escape_bbcode(rm.get_string(1))
		var url_raw := rm.get_string(2).strip_edges()
		var idx := tokens.size()
		if _is_safe_url(url_raw):
			var safe_url := url_raw.replace("]", "%5D").replace("[", "%5B")
			tokens.append("[color=%s][u][url=%s]%s[/url][/u][/color]" % [link_hex, safe_url, label_raw])
		else:
			tokens.append("[color=%s]%s[/color]" % [link_hex, label_raw])
		linked += "\u0001LINK%d\u0002" % idx
		last_end = rm.get_end()
	linked += work.substr(last_end)

	# Step 3: Escape remaining raw '[' so BBCode tags stay valid
	var out := escape_bbcode(linked)

	# Step 4: Bold, italic, strikethrough
	out = _re_bold_star.sub(out, "[b]$1[/b]", true)
	out = _re_bold_under.sub(out, "[b]$1[/b]", true)
	out = _re_strike.sub(out, "[s]$1[/s]", true)
	out = _re_italic_star.sub(out, "[i]$1[/i]", true)
	out = _re_italic_under.sub(out, "[i]$1[/i]", true)

	# Step 5: Restore protected code/link placeholders
	for i in range(tokens.size()):
		out = out.replace("\u0001CODE%d\u0002" % i, str(tokens[i]))
		out = out.replace("\u0001LINK%d\u0002" % i, str(tokens[i]))
	return out


## Convert full multi-line markdown document to Godot RichTextLabel BBCode.
static func convert(md: String, theme_tokens: OpenUITheme = null) -> String:
	if md.is_empty():
		return ""
	_ensure_regexes()
	var t: OpenUITheme = theme_tokens if theme_tokens != null else OpenUITheme.dark()
	var secondary_hex := _color_hex(t.text_secondary())
	var tertiary_hex := _color_hex(t.text_tertiary())
	var primary_hex := _color_hex(t.text_primary())
	var code_bg_hex := _color_hex(t.surface_sunk())
	var accent_hex := _color_hex(t.accent())

	var normalized := md.replace("\r\n", "\n").replace("\r", "\n")
	var lines := normalized.split("\n")
	var out_lines: PackedStringArray = PackedStringArray()
	var in_fence := false
	var fence_buf: PackedStringArray = PackedStringArray()

	for raw_line in lines:
		var line: String = raw_line
		var trimmed := line.strip_edges()

		# Fenced code blocks
		if trimmed.begins_with("```"):
			if not in_fence:
				in_fence = true
				fence_buf = PackedStringArray()
			else:
				in_fence = false
				var body := escape_bbcode("\n".join(fence_buf))
				out_lines.append("[bgcolor=%s][code]%s[/code][/bgcolor]" % [code_bg_hex, body])
				fence_buf = PackedStringArray()
			continue

		if in_fence:
			fence_buf.append(line)
			continue

		# Blank line
		if trimmed.is_empty():
			out_lines.append("")
			continue

		# Horizontal rule
		if trimmed == "---" or trimmed == "***" or trimmed == "___":
			out_lines.append("[color=%s]────────────────────────────────────────[/color]" % tertiary_hex)
			continue

		# Headings
		if trimmed.begins_with("#### "):
			out_lines.append("[font_size=%d][b][color=%s]%s[/color][/b][/font_size]" % [OpenUITheme.FONT_MD, primary_hex, convert_inline(trimmed.substr(5), t)])
			continue
		if trimmed.begins_with("### "):
			out_lines.append("[font_size=%d][b][color=%s]%s[/color][/b][/font_size]" % [OpenUITheme.FONT_LG, primary_hex, convert_inline(trimmed.substr(4), t)])
			continue
		if trimmed.begins_with("## "):
			out_lines.append("[font_size=%d][b][color=%s]%s[/color][/b][/font_size]" % [OpenUITheme.FONT_XL, primary_hex, convert_inline(trimmed.substr(3), t)])
			continue
		if trimmed.begins_with("# "):
			out_lines.append("[font_size=%d][b][color=%s]%s[/color][/b][/font_size]" % [OpenUITheme.FONT_2XL, primary_hex, convert_inline(trimmed.substr(2), t)])
			continue

		# Blockquote
		if trimmed.begins_with(">"):
			var qtext := trimmed.substr(1).strip_edges()
			out_lines.append("[color=%s]┃[/color] [i][color=%s]%s[/color][/i]" % [accent_hex, secondary_hex, convert_inline(qtext, t)])
			continue

		# Unordered list
		if trimmed.begins_with("- ") or trimmed.begins_with("* ") or trimmed.begins_with("+ "):
			var indent_spaces := line.length() - line.lstrip(" \t").length()
			var pad := "  ".repeat(mini(4, indent_spaces / 2))
			out_lines.append("%s[color=%s]•[/color] %s" % [pad, secondary_hex, convert_inline(trimmed.substr(2), t)])
			continue

		# Ordered list
		var om := _re_ordered_list.search(line)
		if om != null:
			var pad := "  ".repeat(mini(4, om.get_string(1).length() / 2))
			var num_str := om.get_string(2)
			var body_str := om.get_string(3)
			out_lines.append("%s[color=%s]%s.[/color] %s" % [pad, secondary_hex, num_str, convert_inline(body_str, t)])
			continue

		# Regular paragraph line
		out_lines.append(convert_inline(line, t))

	# Close unclosed fence (common during streaming!)
	if in_fence and not fence_buf.is_empty():
		var body := escape_bbcode("\n".join(fence_buf))
		out_lines.append("[bgcolor=%s][code]%s[/code][/bgcolor]" % [code_bg_hex, body])

	return "\n".join(out_lines)


## Wire a RichTextLabel's meta_clicked signal to OpenUI's @OpenUrl action system.
static func open_meta_url(meta: Variant, ctx: Variant) -> void:
	var url := str(meta).strip_edges()
	if not _is_safe_url(url):
		return
	if ctx != null and ctx.has_method("trigger_action"):
		var step := OpenUITypes.ActionStep.new("open_url")
		step.url = url
		var plan := OpenUITypes.ActionPlan.new([step])
		ctx.trigger_action(url, plan, false)
