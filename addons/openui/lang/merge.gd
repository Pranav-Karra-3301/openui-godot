class_name OpenUIMerge
extends RefCounted

## Statement-level edit merge & reachability garbage collection for OpenUI Lang 1.0/1.1.
## Exact parity with packages/lang-core/src/parser/merge.ts.

static func _parse_statements(input: String) -> Array:
	var raw_stmts: Array = OpenUIPreprocess.split(OpenUILexer.tokenize(input))
	var out: Array = []
	for s in raw_stmts:
		var raw: OpenUITypes.RawStatement = s
		var ast: OpenUITypes.AstNode = OpenUIExpressions.parse_expression(raw.tokens)
		var slice_end: int = raw.end if raw.end >= 0 else input.length()
		var slice_start: int = maxi(0, raw.start)
		var raw_text: String = input.substr(slice_start, slice_end - slice_start).strip_edges(false, true)
		out.append({
			"id": raw.id,
			"ast": ast,
			"raw": raw_text,
		})
	return out

static func _collect_refs(node: OpenUITypes.AstNode, out: Dictionary) -> void:
	OpenUITypes.walk_ast(node, func(cur: OpenUITypes.AstNode) -> void:
		if cur.k == "Ref" or cur.k == "RuntimeRef":
			out[cur.n] = true
	)

static func _gc_unreachable(order: Array, merged: Dictionary, asts: Dictionary, root_id: String) -> void:
	if not asts.has(root_id):
		return # no root -> skip GC

	var reachable: Dictionary = { root_id: true }
	var queue: Array = [root_id]
	while not queue.is_empty():
		var cur_id: String = str(queue.pop_back())
		var ast: OpenUITypes.AstNode = asts.get(cur_id, null)
		if ast == null:
			continue
		var refs: Dictionary = {}
		_collect_refs(ast, refs)
		for ref in refs:
			var rs: String = str(ref)
			if not reachable.has(rs) and asts.has(rs):
				reachable[rs] = true
				queue.append(rs)

	# Preserve $state declarations (referenced at runtime, not via Ref nodes)
	for id in order:
		var sid: String = str(id)
		if sid.begins_with("$"):
			reachable[sid] = true

	for i in range(order.size() - 1, -1, -1):
		var sid: String = str(order[i])
		if not reachable.has(sid):
			merged.erase(sid)
			order.remove_at(i)

## Merge a patch into an existing OpenUI Lang program.
## Patch statements override by name; `name = null` deletes a statement;
## unreachable non-$ statements are garbage collected when root exists.
static func merge_statements(existing: String, patch: String, root_id: String = "root") -> String:
	var existing_stmts: Array = _parse_statements(existing)
	var patch_stmts: Array = _parse_statements(OpenUIPreprocess.strip_fences(patch))

	if existing_stmts.is_empty():
		var parts: PackedStringArray = PackedStringArray()
		for s in patch_stmts:
			parts.append(str(s["raw"]))
		return "\n".join(parts)

	if patch_stmts.is_empty():
		return existing

	var merged: Dictionary = {}
	var asts: Dictionary = {}
	var order: Array = []

	for s in existing_stmts:
		var sid: String = str(s["id"])
		if not merged.has(sid):
			order.append(sid)
		merged[sid] = str(s["raw"])
		asts[sid] = s["ast"]

	for s in patch_stmts:
		var sid: String = str(s["id"])
		var ast: OpenUITypes.AstNode = s["ast"]
		if ast.k == "Null":
			merged.erase(sid)
			asts.erase(sid)
			var idx: int = order.find(sid)
			if idx != -1:
				order.remove_at(idx)
			continue
		if not merged.has(sid):
			order.append(sid)
		merged[sid] = str(s["raw"])
		asts[sid] = ast

	_gc_unreachable(order, merged, asts, root_id)

	var out: PackedStringArray = PackedStringArray()
	for id in order:
		var sid: String = str(id)
		if merged.has(sid):
			out.append(str(merged[sid]))
	return "\n".join(out)
