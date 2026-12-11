class_name OpenUINodeTree
extends RefCounted

## Persistent in-place Godot Control reconciler for evaluated OpenUI ElementNode trees.
## Preserves Control instance identity (focus, caret, typed text, scroll position) across
## streaming chunks, reactive state updates, query refreshes, and edit merges.
## Enforces MAX_NODES (10,000), MAX_DEPTH (128), and MAX_WALK_STEPS (200,000).

const MAX_NODES: int = 10000
const MAX_DEPTH: int = 128
const MAX_WALK_STEPS: int = 200000
const STRUCTURAL_EQ_BUDGET: int = 256
const MAX_PENDING_SHIMMERS: int = 64
const _SHIMMER_SHADER_PATH := "res://addons/openui/theme/openui_shimmer.gdshader"

static var _shimmer_shader: Shader = null

class ShadowNode extends RefCounted:
	var key: String = ""
	var type_name: String = ""
	var control: Control = null
	var last_element: OpenUITypes.ElementNode = null
	var last_props: Dictionary = {}
	var last_statement_id: String = ""
	var last_component_id: String = ""
	var last_partial: bool = false
	var last_is_streaming: bool = false
	var last_theme_mode: String = ""
	var last_form_name: String = ""
	var last_form_scope: Variant = null
	var last_store_version: int = -1
	var last_query_loading: bool = false
	var last_pending_placeholder: String = "omit"
	var last_animate_placeholders: bool = true
	var last_pending_refs_sig: String = ""
	var last_global_pending_sig: String = ""
	var subtree_reads_store: bool = false
	var subtree_reads_query_loading: bool = false
	var subtree_has_shimmers: bool = false
	var child_slots: Dictionary = {} # slot_key: String -> Dictionary[child_key: String -> ShadowNode]
	var slot_controls: Dictionary = {} # slot_key: String -> Array[Control]
	var slot_containers: Dictionary = {} # slot_key: String -> int (container instance_id)
	var slot_order: Array = [] # Array[String]
	var form_scope: OpenUIFormScope = null
	var subtree_node_count: int = 1
	var subtree_limit_errors: Array = []

var pending_placeholder: String = "omit" # "omit" | "shimmer"
var animate_placeholders: bool = true

var _root_shadow: ShadowNode = null
var _root_shimmer_control: Control = null
var _pass_node_count: int = 0
var _pass_walk_steps: int = 0
var _pass_depth: int = 0
var _pass_limit_errors: Array = []
var _reported_node_cap: bool = false
var _reported_depth_cap: bool = false
var _reported_walk_cap: bool = false
var _active_touched_slots_stack: Array = [] # Stack of Dictionary[slot_key -> true]
var _pending_refs_cache_code: String = ""
var _pending_refs_cache_unres: String = ""
var _pending_refs_by_stmt: Dictionary = {} # stmt_id: String -> Array[String]
var _pass_pending_sig: String = ""
var _pass_claimed_pending_stmts: Dictionary = {} # stmt_id: String -> String (slot_key)

func get_root_shadow() -> ShadowNode:
	return _root_shadow

func get_root_control() -> Control:
	if _root_shadow != null and is_instance_valid(_root_shadow.control):
		return _root_shadow.control
	return null

func get_limit_errors() -> Array:
	return _pass_limit_errors.duplicate()

## Reconcile the evaluated root ElementNode into `container` in place.
func reconcile_root(
	element: OpenUITypes.ElementNode,
	container: Node,
	session: Variant,
	is_streaming: bool,
	theme_tokens: OpenUITheme,
	force_dirty: bool = false
) -> Control:
	_pass_node_count = 0
	_pass_walk_steps = 0
	_pass_depth = 0
	_pass_limit_errors.clear()
	_reported_node_cap = false
	_reported_depth_cap = false
	_reported_walk_cap = false
	_active_touched_slots_stack.clear()
	_pass_claimed_pending_stmts.clear()

	if container == null or not is_instance_valid(container):
		return null

	var shimmer_active: bool = (pending_placeholder == "shimmer") and is_streaming
	var pr: OpenUITypes.ParseResult = null
	if shimmer_active and session != null and session.has_method("get_parse_result"):
		pr = session.get_parse_result()
	if shimmer_active and pr != null:
		_refresh_pending_refs_map(pr)
	else:
		_pass_pending_sig = ""

	if element == null:
		if _root_shadow != null:
			_detach_shadow_node(_root_shadow, false)
			_root_shadow = null
		if shimmer_active and pr != null and (not pr.unresolved.is_empty() or pr.incomplete):
			return _ensure_root_shimmer(container, theme_tokens)
		_detach_root_shimmer(false)
		return null

	_detach_root_shimmer(false)

	var existing: ShadowNode = null
	if _root_shadow != null and _root_shadow.type_name == element.type_name and is_instance_valid(_root_shadow.control):
		existing = _root_shadow
	elif _root_shadow != null:
		_detach_shadow_node(_root_shadow, false)
		_root_shadow = null

	if not _charge_node(element.type_name):
		return get_root_control()

	var shadow: ShadowNode = _reconcile_element(
		existing,
		"__root__|" + element.type_name,
		element,
		container,
		null,
		"",
		session,
		is_streaming,
		theme_tokens,
		force_dirty
	)
	_root_shadow = shadow
	if shadow != null and is_instance_valid(shadow.control):
		if shadow.control.get_parent() != container:
			if shadow.control.get_parent() != null:
				shadow.control.get_parent().remove_child(shadow.control)
			container.add_child(shadow.control)
		if shadow.control.get_index() != 0:
			container.move_child(shadow.control, 0)
		return shadow.control
	return null

## Reconcile an Array of child elements (including nested Arrays from @Each and scalars)
## inside `container` under `slot_key`, reusing existing Controls in place.
func sync_children(
	parent_shadow: ShadowNode,
	container: Node,
	slot_key: String,
	elements: Array,
	form_scope: Variant,
	form_name: String,
	session: Variant,
	is_streaming: bool,
	theme_tokens: OpenUITheme,
	force_dirty: bool = false
) -> Array:
	if parent_shadow == null or container == null or not is_instance_valid(container):
		return []

	if not _active_touched_slots_stack.is_empty():
		var top: Dictionary = _active_touched_slots_stack[_active_touched_slots_stack.size() - 1]
		top[slot_key] = true

	var prev_slot_map: Dictionary = parent_shadow.child_slots.get(slot_key, {})
	var next_slot_map: Dictionary = {}
	var ordered_controls: Array = []

	# Flatten elements while preserving stable hierarchical index paths (e.g., "0", "1.0", "1.1", "2")
	var flat_entries: Array = [] # Array[{ "path": String, "item": Variant }]
	_flatten_elements(elements, "", flat_entries, parent_shadow.type_name, slot_key, 0)

	# Count identity IDs across this slot so unique statement_id / component_id elements
	# get identity-stable keys (`sid:<id>`) that survive sibling insertions/reordering,
	# while anonymous or duplicated elements (e.g. `[a, a]` or `@Each`) fall back to positional keys.
	var id_counts: Dictionary = {}
	for entry in flat_entries:
		var item: Variant = entry["item"]
		if OpenUITypes.is_element_node(item):
			var el: OpenUITypes.ElementNode = item
			var eid: String = el.statement_id if not el.statement_id.is_empty() else el.component_id
			if not eid.is_empty():
				id_counts[eid] = int(id_counts.get(eid, 0)) + 1

	var shimmer_active: bool = (pending_placeholder == "shimmer") and is_streaming
	var rendered_shimmer_refs: Dictionary = {}
	var rendered_stmt_ids: Dictionary = {}

	_pass_depth += 1
	if _pass_depth > MAX_DEPTH:
		_report_depth_limit(parent_shadow.type_name, slot_key)
	else:
		for entry in flat_entries:
			var item: Variant = entry["item"]
			var path: String = str(entry["path"])
			if item == null:
				continue

			if OpenUITypes.is_element_node(item):
				var el: OpenUITypes.ElementNode = item
				if not _charge_node(el.type_name):
					break
				var eid: String = el.statement_id if not el.statement_id.is_empty() else el.component_id
				if not el.statement_id.is_empty():
					rendered_stmt_ids[el.statement_id] = true
				var child_key: String
				if not eid.is_empty() and int(id_counts.get(eid, 0)) == 1:
					child_key = "%s|sid:%s|%s" % [slot_key, eid, el.type_name]
				else:
					child_key = "%s|idx:%s|%s" % [slot_key, path, el.type_name]
				var existing: ShadowNode = prev_slot_map.get(child_key, null)
				if existing != null and not is_instance_valid(existing.control):
					existing = null
				var shadow: ShadowNode = _reconcile_element(
					existing,
					child_key,
					el,
					container,
					form_scope,
					form_name,
					session,
					is_streaming,
					theme_tokens,
					force_dirty
				)
				if shadow != null and is_instance_valid(shadow.control):
					next_slot_map[child_key] = shadow
					ordered_controls.append(shadow.control)
					if shadow.subtree_reads_store:
						parent_shadow.subtree_reads_store = true
					if shadow.subtree_reads_query_loading:
						parent_shadow.subtree_reads_query_loading = true
					if shadow.subtree_has_shimmers:
						parent_shadow.subtree_has_shimmers = true
			elif OpenUITypes.is_ast_node(item) and (item as OpenUITypes.AstNode).k == "Ph":
				if shimmer_active:
					if not _charge_node("__shimmer__"):
						break
					var ph_name: String = (item as OpenUITypes.AstNode).n
					var ph_key: String = "%s|__shimmer_ph__|%s|%s" % [slot_key, path, ph_name]
					var existing_ph: ShadowNode = prev_slot_map.get(ph_key, null)
					if existing_ph != null and not is_instance_valid(existing_ph.control):
						existing_ph = null
					var shadow_ph: ShadowNode = _reconcile_shimmer(
						existing_ph,
						ph_key,
						ph_name,
						container,
						theme_tokens
					)
					if shadow_ph != null and is_instance_valid(shadow_ph.control):
						next_slot_map[ph_key] = shadow_ph
						ordered_controls.append(shadow_ph.control)
						if not ph_name.is_empty():
							rendered_shimmer_refs[ph_name] = true
						parent_shadow.subtree_has_shimmers = true
			else:
				var it: int = typeof(item)
				if it == TYPE_STRING or it == TYPE_INT or it == TYPE_FLOAT or it == TYPE_BOOL:
					if not _charge_node(parent_shadow.type_name):
						break
					var scalar_key: String = "%s|idx:%s|__scalar__" % [slot_key, path]
					var existing_s: ShadowNode = prev_slot_map.get(scalar_key, null)
					if existing_s != null and not is_instance_valid(existing_s.control):
						existing_s = null
					var shadow_s: ShadowNode = _reconcile_scalar(
						existing_s,
						scalar_key,
						OpenUICoercion.to_js_string(item),
						container,
						theme_tokens
					)
					if shadow_s != null and is_instance_valid(shadow_s.control):
						next_slot_map[scalar_key] = shadow_s
						ordered_controls.append(shadow_s.control)

		if shimmer_active and not parent_shadow.last_statement_id.is_empty():
			var p_stmt_id: String = parent_shadow.last_statement_id
			if _pending_refs_by_stmt.has(p_stmt_id) and not _pass_claimed_pending_stmts.has(p_stmt_id):
				_pass_claimed_pending_stmts[p_stmt_id] = slot_key
				var pending_list: Array = _pending_refs_by_stmt[p_stmt_id]
				for ref_item in pending_list:
					var ref_name: String = str(ref_item)
					if ref_name.is_empty() or rendered_shimmer_refs.has(ref_name) or rendered_stmt_ids.has(ref_name):
						continue
					if not _charge_node("__shimmer__"):
						break
					var sh_key: String = "%s|__shimmer__|%s" % [slot_key, ref_name]
					var existing_sh: ShadowNode = prev_slot_map.get(sh_key, null)
					if existing_sh != null and not is_instance_valid(existing_sh.control):
						existing_sh = null
					var shadow_sh: ShadowNode = _reconcile_shimmer(
						existing_sh,
						sh_key,
						ref_name,
						container,
						theme_tokens
					)
					if shadow_sh != null and is_instance_valid(shadow_sh.control):
						next_slot_map[sh_key] = shadow_sh
						ordered_controls.append(shadow_sh.control)
						rendered_shimmer_refs[ref_name] = true
						parent_shadow.subtree_has_shimmers = true
	_pass_depth -= 1

	# Detach stale children no longer present in this slot
	for old_key in prev_slot_map:
		if not next_slot_map.has(old_key):
			_detach_shadow_node(prev_slot_map[old_key] as ShadowNode, false)

	var container_id: int = container.get_instance_id()
	parent_shadow.child_slots[slot_key] = next_slot_map
	parent_shadow.slot_controls[slot_key] = ordered_controls
	parent_shadow.slot_containers[slot_key] = container_id
	if not parent_shadow.slot_order.has(slot_key):
		parent_shadow.slot_order.append(slot_key)

	# Keep exact child order across all slots sharing `container` (preserving unmanaged prefix children)
	var all_managed_ids: Dictionary = {}
	for sk in parent_shadow.slot_order:
		if int(parent_shadow.slot_containers.get(sk, 0)) != container_id:
			continue
		var ctrls: Array = parent_shadow.slot_controls.get(sk, [])
		for c in ctrls:
			if is_instance_valid(c):
				all_managed_ids[(c as Control).get_instance_id()] = true

	var unmanaged_prefix_count: int = 0
	for i in range(container.get_child_count()):
		var ch: Node = container.get_child(i)
		if not all_managed_ids.has(ch.get_instance_id()):
			unmanaged_prefix_count += 1
		else:
			break

	var cursor: int = unmanaged_prefix_count
	for sk in parent_shadow.slot_order:
		if int(parent_shadow.slot_containers.get(sk, 0)) != container_id:
			continue
		var ctrls: Array = parent_shadow.slot_controls.get(sk, [])
		for c in ctrls:
			var ctrl: Control = c as Control
			if ctrl == null or not is_instance_valid(ctrl):
				continue
			if ctrl.get_parent() != container:
				if ctrl.get_parent() != null:
					ctrl.get_parent().remove_child(ctrl)
				container.add_child(ctrl)
			var target_idx: int = mini(cursor, container.get_child_count() - 1)
			if ctrl.get_index() != target_idx:
				container.move_child(ctrl, target_idx)
			cursor += 1

	return ordered_controls

func _flatten_elements(
	items: Array,
	prefix: String,
	out: Array,
	parent_type: String,
	slot_key: String,
	depth: int
) -> void:
	if depth > MAX_DEPTH:
		_report_depth_limit(parent_type, slot_key)
		return
	for i in range(items.size()):
		if not _charge_walk_step(parent_type, slot_key):
			return
		var item: Variant = items[i]
		var path: String = str(i) if prefix.is_empty() else ("%s.%d" % [prefix, i])
		if typeof(item) == TYPE_ARRAY:
			_flatten_elements(item as Array, path, out, parent_type, slot_key, depth + 1)
		elif item != null:
			out.append({ "path": path, "item": item })

static func _action_steps_equal(a: Variant, b: Variant, budget: Array, depth: int) -> bool:
	if not OpenUITypes.is_action_step(a) or not OpenUITypes.is_action_step(b):
		return false
	var sa: OpenUITypes.ActionStep = a
	var sb: OpenUITypes.ActionStep = b
	if sa.step_type != sb.step_type or sa.message != sb.message or sa.has_context != sb.has_context:
		return false
	if sa.url != sb.url or sa.target != sb.target or sa.statement_id != sb.statement_id:
		return false
	if sa.ref_type != sb.ref_type or sa.action_name != sb.action_name or sa.is_trusted_custom != sb.is_trusted_custom:
		return false
	if sa.value_ast != sb.value_ast:
		if sa.value_ast == null or sb.value_ast == null:
			return false
		if OpenUISerialize.serialize_ast_node(sa.value_ast, {}) != OpenUISerialize.serialize_ast_node(sb.value_ast, {}):
			return false
	if not _values_structurally_equal(sa.targets, sb.targets, budget, depth + 1):
		return false
	if not _values_structurally_equal(sa.params, sb.params, budget, depth + 1):
		return false
	if sa.has_context and not _values_structurally_equal(sa.context, sb.context, budget, depth + 1):
		return false
	return true

static func _values_structurally_equal(a: Variant, b: Variant, budget: Array, depth: int = 0) -> bool:
	if depth > 32:
		return false
	budget[0] = int(budget[0]) - 1
	if int(budget[0]) <= 0:
		return false
	if a == null and b == null:
		return true
	if a == null or b == null:
		return false
	var ta: int = typeof(a)
	var tb: int = typeof(b)
	if ta != tb:
		if (ta == TYPE_INT or ta == TYPE_FLOAT) and (tb == TYPE_INT or tb == TYPE_FLOAT):
			var fa: float = float(a)
			var fb: float = float(b)
			if is_nan(fa) or is_nan(fb):
				return is_nan(fa) and is_nan(fb)
			return fa == fb
		return false
	if ta == TYPE_BOOL or ta == TYPE_INT or ta == TYPE_STRING:
		return a == b
	if ta == TYPE_FLOAT:
		if is_nan(a) or is_nan(b):
			return is_nan(a) and is_nan(b)
		return a == b
	if ta == TYPE_ARRAY:
		var aa: Array = a
		var ab: Array = b
		if aa.size() != ab.size():
			return false
		for i in range(aa.size()):
			if not _values_structurally_equal(aa[i], ab[i], budget, depth + 1):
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
			if not _values_structurally_equal(da[k], db[k], budget, depth + 1):
				return false
		return true
	if ta == TYPE_OBJECT:
		if is_same(a, b):
			return true
		if OpenUITypes.is_element_node(a) and OpenUITypes.is_element_node(b):
			var ea: OpenUITypes.ElementNode = a
			var eb: OpenUITypes.ElementNode = b
			if ea.type_name != eb.type_name or ea.statement_id != eb.statement_id or ea.component_id != eb.component_id or ea.partial != eb.partial:
				return false
			return _values_structurally_equal(ea.props, eb.props, budget, depth + 1)
		if OpenUITypes.is_reactive_assign(a) and OpenUITypes.is_reactive_assign(b):
			var ra: OpenUITypes.ReactiveAssign = a
			var rb: OpenUITypes.ReactiveAssign = b
			if ra.target != rb.target:
				return false
			if is_same(ra.expr, rb.expr):
				return true
			if ra.expr == null or rb.expr == null:
				return false
			return OpenUISerialize.serialize_ast_node(ra.expr, {}) == OpenUISerialize.serialize_ast_node(rb.expr, {})
		if OpenUITypes.is_action_plan(a) and OpenUITypes.is_action_plan(b):
			var pa: OpenUITypes.ActionPlan = a
			var pb: OpenUITypes.ActionPlan = b
			if pa.steps.size() != pb.steps.size():
				return false
			for i in range(pa.steps.size()):
				if not _action_steps_equal(pa.steps[i], pb.steps[i], budget, depth + 1):
					return false
			return true
		return false
	return a == b

func _reconcile_element(
	existing: ShadowNode,
	key: String,
	element: OpenUITypes.ElementNode,
	container: Node,
	form_scope: Variant,
	form_name: String,
	session: Variant,
	is_streaming: bool,
	theme_tokens: OpenUITheme,
	force_dirty: bool
) -> ShadowNode:
	var theme_mode: String = theme_tokens.mode if theme_tokens != null else "dark"
	var store_version: int = session.store.version if (session != null and session.store != null) else -1
	var query_loading: bool = session.is_query_loading() if session != null else false
	var cur_pending_refs_sig: String = ""
	if pending_placeholder == "shimmer" and is_streaming and not element.statement_id.is_empty() and _pending_refs_by_stmt.has(element.statement_id):
		cur_pending_refs_sig = ",".join(PackedStringArray(_pending_refs_by_stmt[element.statement_id]))

	var context_matches: bool = (
		existing != null
		and is_instance_valid(existing.control)
		and existing.type_name == element.type_name
		and existing.last_statement_id == element.statement_id
		and existing.last_component_id == element.component_id
		and existing.last_partial == element.partial
		and existing.last_is_streaming == is_streaming
		and existing.last_theme_mode == theme_mode
		and existing.last_form_name == form_name
		and existing.last_form_scope == form_scope
		and existing.last_pending_placeholder == pending_placeholder
		and existing.last_animate_placeholders == animate_placeholders
		and existing.last_pending_refs_sig == cur_pending_refs_sig
		and ((not existing.subtree_has_shimmers) or (existing.last_global_pending_sig == _pass_pending_sig))
		and ((not existing.subtree_reads_store) or (existing.last_store_version == store_version))
		and ((not existing.subtree_reads_query_loading) or (existing.last_query_loading == query_loading))
		and not force_dirty
		and (_pass_node_count - 1) + existing.subtree_node_count <= MAX_NODES
	)

	# 1. O(1) identity skip for static unchanged subtrees
	var can_skip: bool = context_matches and existing.last_element == element and not element.has_dynamic_props
	# 2. Structural NodeContent equality skip for fresh ElementNodes across streaming/state frames
	if not can_skip and context_matches:
		var eq_budget: Array = [STRUCTURAL_EQ_BUDGET]
		if _values_structurally_equal(existing.last_props, element.props, eq_budget, 0):
			can_skip = true

	if can_skip:
		existing.last_element = element
		_pass_node_count += maxi(0, existing.subtree_node_count - 1)
		for err in existing.subtree_limit_errors:
			_pass_limit_errors.append(err)
		return existing

	var shadow: ShadowNode = existing
	var created_new: bool = false
	if shadow == null:
		shadow = ShadowNode.new()
		shadow.key = key
		shadow.type_name = element.type_name
		shadow.control = _instantiate_control(element.type_name, session)
		created_new = true

	if shadow.control == null or not is_instance_valid(shadow.control):
		return null

	# Mount into container BEFORE applying props so child controls enter tree consistently
	if created_new and container != null and is_instance_valid(container):
		container.add_child(shadow.control)

	shadow.control.set_meta("openui_statement_id", element.statement_id)
	shadow.control.set_meta("openui_component_id", element.component_id)
	shadow.control.set_meta("openui_type_name", element.type_name)

	var ctx := OpenUIRenderContext.new()
	ctx.session = session
	ctx.is_streaming = is_streaming
	ctx.theme_tokens = theme_tokens
	ctx.form_name = form_name
	ctx.form_scope = form_scope
	ctx.shadow_node = shadow
	ctx.statement_id = element.statement_id
	ctx.component_id = element.component_id

	var start_nodes: int = _pass_node_count - 1
	var start_errors: int = _pass_limit_errors.size()
	var touched_slots: Dictionary = {}
	_active_touched_slots_stack.append(touched_slots)

	shadow.last_element = element
	shadow.last_props = element.props
	shadow.last_statement_id = element.statement_id
	shadow.last_component_id = element.component_id
	shadow.last_partial = element.partial
	shadow.last_is_streaming = is_streaming
	shadow.last_theme_mode = theme_mode
	shadow.last_form_name = form_name
	shadow.last_form_scope = form_scope
	shadow.last_store_version = store_version
	shadow.last_query_loading = query_loading
	shadow.last_pending_placeholder = pending_placeholder
	shadow.last_animate_placeholders = animate_placeholders
	shadow.last_pending_refs_sig = cur_pending_refs_sig
	shadow.last_global_pending_sig = _pass_pending_sig
	shadow.subtree_reads_store = false
	shadow.subtree_reads_query_loading = false
	shadow.subtree_has_shimmers = false

	if shadow.control.has_method("apply_openui_props"):
		shadow.control.call("apply_openui_props", element.props, ctx)
	elif shadow.control.has_meta("openui_fallback"):
		_apply_fallback_props(shadow.control, element.props, ctx)

	_active_touched_slots_stack.pop_back()

	# Clean up any child slots that were NOT touched during this render pass
	var stale_slots: Array = []
	for sk in shadow.child_slots:
		if not touched_slots.has(sk):
			stale_slots.append(sk)
	for sk in stale_slots:
		var slot_map: Dictionary = shadow.child_slots[sk]
		for old_child in slot_map.values():
			_detach_shadow_node(old_child as ShadowNode, false)
		shadow.child_slots.erase(sk)
		shadow.slot_controls.erase(sk)
		shadow.slot_containers.erase(sk)
		var sidx: int = shadow.slot_order.find(sk)
		if sidx != -1:
			shadow.slot_order.remove_at(sidx)

	shadow.subtree_node_count = maxi(1, _pass_node_count - start_nodes)
	shadow.subtree_limit_errors = _pass_limit_errors.slice(start_errors)
	return shadow

func _reconcile_scalar(
	existing: ShadowNode,
	key: String,
	text_val: String,
	container: Node,
	theme_tokens: OpenUITheme
) -> ShadowNode:
	var shadow: ShadowNode = existing
	if shadow == null:
		shadow = ShadowNode.new()
		shadow.key = key
		shadow.type_name = "__scalar__"
		var lbl := Label.new()
		lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		shadow.control = lbl
		if container != null and is_instance_valid(container):
			container.add_child(lbl)

	var label: Label = shadow.control as Label
	if label != null:
		if label.text != text_val:
			label.text = text_val
		if theme_tokens != null:
			label.add_theme_color_override("font_color", theme_tokens.text_primary())
	shadow.subtree_node_count = 1
	return shadow

# ─── Streaming Shimmer Placeholders ──────────────────────────────────────────

static func _get_shimmer_shader() -> Shader:
	if _shimmer_shader != null:
		return _shimmer_shader
	if FileAccess.file_exists(_SHIMMER_SHADER_PATH) and ResourceLoader.exists(_SHIMMER_SHADER_PATH):
		var res: Resource = ResourceLoader.load(_SHIMMER_SHADER_PATH)
		if res is Shader:
			_shimmer_shader = res as Shader
	return _shimmer_shader

func _refresh_pending_refs_map(pr: OpenUITypes.ParseResult) -> void:
	var unres_list: Array = []
	var unres_set: Dictionary = {}
	for raw_name in pr.unresolved:
		var ident: String = str(raw_name).strip_edges()
		if ident.is_empty() or unres_set.has(ident):
			continue
		unres_set[ident] = true
		unres_list.append(ident)
		if unres_list.size() >= MAX_PENDING_SHIMMERS:
			break

	if unres_list.is_empty():
		_pending_refs_by_stmt.clear()
		_pending_refs_cache_code = pr.raw_code
		_pending_refs_cache_unres = ""
		_pass_pending_sig = "%s|%d|" % [pending_placeholder, 1 if animate_placeholders else 0]
		return

	var unres_sig: String = ",".join(PackedStringArray(unres_list))
	_pass_pending_sig = "%s|%d|%s" % [pending_placeholder, 1 if animate_placeholders else 0, unres_sig]
	if pr.raw_code == _pending_refs_cache_code and unres_sig == _pending_refs_cache_unres:
		return

	_pending_refs_cache_code = pr.raw_code
	_pending_refs_cache_unres = unres_sig
	_pending_refs_by_stmt.clear()

	if pr.raw_code.strip_edges().is_empty():
		return

	var closed_info: Dictionary = OpenUIPreprocess.auto_close(pr.raw_code)
	var closed_code: String = str(closed_info.get("text", pr.raw_code))
	var tokens: Array = OpenUILexer.tokenize(closed_code)
	var raw_stmts: Array = OpenUIPreprocess.split(tokens)
	for raw_item in raw_stmts:
		var raw: OpenUITypes.RawStatement = raw_item
		var refs_here: Array = []
		var seen_here: Dictionary = {}
		var rtoks: Array = raw.tokens
		var rlen: int = rtoks.size()
		for i in range(rlen):
			var tok: OpenUITokens.Token = rtoks[i]
			if tok.t != OpenUITokens.IDENT:
				continue
			var ident: String = str(tok.v)
			if not unres_set.has(ident) or seen_here.has(ident):
				continue
			if i > 0 and (rtoks[i - 1] as OpenUITokens.Token).t == OpenUITokens.DOT:
				continue
			if i + 1 < rlen and (rtoks[i + 1] as OpenUITokens.Token).t == OpenUITokens.COLON:
				continue
			seen_here[ident] = true
			refs_here.append(ident)
		if not refs_here.is_empty():
			_pending_refs_by_stmt[raw.id] = refs_here

func _configure_shimmer_panel(panel: Panel, ref_name: String, theme_tokens: OpenUITheme) -> void:
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.custom_minimum_size = Vector2(120, 44)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.set_meta("openui_flex_grow", true)
	panel.set_meta("openui_placeholder", true)
	panel.set_meta("openui_placeholder_ref", ref_name)

	var is_dark: bool = theme_tokens.is_dark() if theme_tokens != null else true
	var base_col: Color = theme_tokens.surface_sunk() if theme_tokens != null else (Color("#18181C") if is_dark else Color("#EFEFF2"))
	var hi_col: Color = theme_tokens.surface_pressed() if theme_tokens != null else (Color("#2A2A31") if is_dark else Color("#E6E6EC"))
	var border_col: Color = theme_tokens.border() if theme_tokens != null else Color(1.0, 1.0, 1.0, 0.08)

	var shader: Shader = _get_shimmer_shader() if animate_placeholders else null

	var sb := StyleBoxFlat.new()
	OpenUITheme.apply_crisp_corners(sb, OpenUITheme.RADIUS_L, 16)
	# When the shimmer shader is attached, StyleBoxFlat provides the crisp rounded alpha mask
	# (COLOR.a = 1.0 inside the rounded rect) while the shader paints base_color -> highlight_color.
	sb.bg_color = Color(1.0, 1.0, 1.0, 1.0) if shader != null else base_col
	sb.border_color = border_col
	sb.set_border_width_all(1)
	panel.add_theme_stylebox_override("panel", sb)

	if shader != null:
		var mat: ShaderMaterial = panel.material as ShaderMaterial
		if mat == null or mat.shader != shader:
			mat = ShaderMaterial.new()
			mat.shader = shader
			panel.material = mat
		var code: String = shader.code
		if code.contains("base_color"):
			mat.set_shader_parameter("base_color", base_col)
		if code.contains("highlight_color"):
			mat.set_shader_parameter("highlight_color", hi_col)
		if code.contains("shimmer_color"):
			mat.set_shader_parameter("shimmer_color", hi_col)
		if code.contains("speed"):
			mat.set_shader_parameter("speed", 1.4 if animate_placeholders else 0.0)
	else:
		panel.material = null

func _reconcile_shimmer(
	existing: ShadowNode,
	key: String,
	ref_name: String,
	container: Node,
	theme_tokens: OpenUITheme
) -> ShadowNode:
	var shadow: ShadowNode = existing
	var created_new: bool = false
	if shadow == null or not is_instance_valid(shadow.control) or not (shadow.control is Panel):
		shadow = ShadowNode.new()
		shadow.key = key
		shadow.type_name = "__shimmer__"
		var panel := Panel.new()
		panel.name = "OpenUIShimmer_%s" % (ref_name if not ref_name.is_empty() else "pending")
		shadow.control = panel
		created_new = true
		if container != null and is_instance_valid(container):
			container.add_child(panel)

	var shimmer_panel: Panel = shadow.control as Panel
	if shimmer_panel != null:
		_configure_shimmer_panel(shimmer_panel, ref_name, theme_tokens)
		if created_new and animate_placeholders and shimmer_panel.is_inside_tree() and DisplayServer.get_name().to_lower() != "headless":
			shimmer_panel.modulate.a = 0.0
			var tw := shimmer_panel.create_tween()
			tw.tween_property(shimmer_panel, "modulate:a", 1.0, 0.14)
		else:
			shimmer_panel.modulate.a = 1.0
	shadow.last_pending_placeholder = pending_placeholder
	shadow.last_animate_placeholders = animate_placeholders
	shadow.subtree_has_shimmers = true
	shadow.subtree_node_count = 1
	return shadow

func _ensure_root_shimmer(container: Node, theme_tokens: OpenUITheme) -> Control:
	var created_new: bool = false
	if _root_shimmer_control == null or not is_instance_valid(_root_shimmer_control) or not (_root_shimmer_control is Panel):
		var panel := Panel.new()
		panel.name = "OpenUIShimmer_root"
		_root_shimmer_control = panel
		created_new = true
	var shimmer_panel: Panel = _root_shimmer_control as Panel
	if shimmer_panel.get_parent() != container:
		if shimmer_panel.get_parent() != null:
			shimmer_panel.get_parent().remove_child(shimmer_panel)
		container.add_child(shimmer_panel)
	if shimmer_panel.get_index() != 0:
		container.move_child(shimmer_panel, 0)
	_configure_shimmer_panel(shimmer_panel, "root", theme_tokens)
	if created_new and animate_placeholders and shimmer_panel.is_inside_tree() and DisplayServer.get_name().to_lower() != "headless":
		shimmer_panel.modulate.a = 0.0
		var tw := shimmer_panel.create_tween()
		tw.tween_property(shimmer_panel, "modulate:a", 1.0, 0.14)
	else:
		shimmer_panel.modulate.a = 1.0
	return shimmer_panel

func _detach_root_shimmer(immediate: bool) -> void:
	if _root_shimmer_control == null:
		return
	if is_instance_valid(_root_shimmer_control):
		var parent: Node = _root_shimmer_control.get_parent()
		if parent != null:
			parent.remove_child(_root_shimmer_control)
		if immediate:
			if not _root_shimmer_control.is_queued_for_deletion():
				_root_shimmer_control.free()
		else:
			_root_shimmer_control.queue_free()
	_root_shimmer_control = null

func count_placeholders() -> int:
	var total: int = 1 if (_root_shimmer_control != null and is_instance_valid(_root_shimmer_control)) else 0
	if _root_shadow != null:
		total += _count_placeholders_recursive(_root_shadow)
	return total

func _count_placeholders_recursive(shadow: ShadowNode) -> int:
	if shadow == null:
		return 0
	var count: int = 1 if (shadow.type_name == "__shimmer__" and is_instance_valid(shadow.control)) else 0
	for sk in shadow.slot_order:
		var slot_map: Dictionary = shadow.child_slots.get(sk, {})
		for child_shadow in slot_map.values():
			count += _count_placeholders_recursive(child_shadow as ShadowNode)
	return count

func _instantiate_control(type_name: String, session: Variant) -> Control:
	if session != null and session.library != null:
		var factory: Variant = session.library.get_component_factory(type_name)
		if factory is Callable and (factory as Callable).is_valid():
			var produced: Variant = (factory as Callable).call()
			if produced is Control:
				return produced as Control
			if produced is Node:
				(produced as Node).queue_free()
			session.report_render_error(null, type_name, "", 'Factory for component "%s" did not return a Control' % type_name)
		elif factory is PackedScene:
			var inst: Node = (factory as PackedScene).instantiate()
			if inst is Control:
				return inst as Control
			if inst != null:
				inst.queue_free()
			session.report_render_error(null, type_name, "", 'PackedScene for component "%s" root is not a Control' % type_name)

	# Graceful fallback container so unknown/unregistered components never crash
	var fallback := VBoxContainer.new()
	fallback.name = "OpenUIFallback_%s" % type_name
	fallback.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fallback.set_meta("openui_fallback", true)
	return fallback

func _apply_fallback_props(container: Control, props: Dictionary, ctx: OpenUIRenderContext) -> void:
	if props.has("children") and typeof(props["children"]) == TYPE_ARRAY:
		ctx.sync_children(container, "children", props["children"])
		return
	var collected: Array = []
	for pv in props.values():
		if OpenUITypes.is_element_node(pv):
			collected.append(pv)
		elif typeof(pv) == TYPE_ARRAY:
			for item in (pv as Array):
				if OpenUITypes.is_element_node(item):
					collected.append(item)
	if not collected.is_empty():
		ctx.sync_children(container, "fallback_children", collected)

# ─── Budget Tracking ─────────────────────────────────────────────────────────

func _charge_node(component_name: String) -> bool:
	if _pass_node_count < MAX_NODES:
		_pass_node_count += 1
		return true
	if not _reported_node_cap:
		_reported_node_cap = true
		_pass_limit_errors.append(OpenUITypes.OpenUIError.new(
			"runtime",
			"size-limit",
			"The message has more than %d components and values; the rest is not shown" % MAX_NODES,
			"",
			component_name,
			"",
			"",
			"Show fewer items, or page the data with a Query"
		))
	return false

func _charge_walk_step(component_name: String, prop_path: String) -> bool:
	if _pass_walk_steps < MAX_WALK_STEPS:
		_pass_walk_steps += 1
		return true
	if not _reported_walk_cap:
		_reported_walk_cap = true
		_pass_limit_errors.append(OpenUITypes.OpenUIError.new(
			"runtime",
			"size-limit",
			"%s.%s holds more than %d values; the rest is not searched for components" % [component_name, prop_path, MAX_WALK_STEPS],
			"",
			component_name,
			prop_path,
			"",
			"Show fewer items, or page the data with a Query"
		))
	return false

func _report_depth_limit(component_name: String, prop_path: String) -> void:
	if _reported_depth_cap:
		return
	_reported_depth_cap = true
	_pass_limit_errors.append(OpenUITypes.OpenUIError.new(
		"runtime",
		"depth-limit",
		"%s.%s is nested deeper than %d levels; the deeper part is not shown" % [component_name, prop_path, MAX_DEPTH],
		"",
		component_name,
		prop_path,
		"",
		"Flatten the structure"
	))

# ─── Lookup Helpers ──────────────────────────────────────────────────────────

func find_control_by_statement_id(statement_id: String) -> Control:
	if statement_id.is_empty() or _root_shadow == null:
		return null
	return _find_by_stmt_recursive(_root_shadow, statement_id)

func _find_by_stmt_recursive(shadow: ShadowNode, statement_id: String) -> Control:
	if shadow == null:
		return null
	if shadow.last_element != null and shadow.last_element.statement_id == statement_id:
		if is_instance_valid(shadow.control):
			return shadow.control
	for sk in shadow.slot_order:
		var slot_map: Dictionary = shadow.child_slots.get(sk, {})
		for child_shadow in slot_map.values():
			var found: Control = _find_by_stmt_recursive(child_shadow as ShadowNode, statement_id)
			if found != null:
				return found
	return null

func find_control_by_component_id(component_id: String) -> Control:
	if component_id.is_empty() or _root_shadow == null:
		return null
	return _find_by_comp_recursive(_root_shadow, component_id)

func _find_by_comp_recursive(shadow: ShadowNode, component_id: String) -> Control:
	if shadow == null:
		return null
	if shadow.last_element != null and shadow.last_element.component_id == component_id:
		if is_instance_valid(shadow.control):
			return shadow.control
	for sk in shadow.slot_order:
		var slot_map: Dictionary = shadow.child_slots.get(sk, {})
		for child_shadow in slot_map.values():
			var found: Control = _find_by_comp_recursive(child_shadow as ShadowNode, component_id)
			if found != null:
				return found
	return null

# ─── Detach, Clear & Dispose ─────────────────────────────────────────────────

func _detach_shadow_node(shadow: ShadowNode, immediate: bool) -> void:
	if shadow == null:
		return
	for slot_map in shadow.child_slots.values():
		for child_shadow in (slot_map as Dictionary).values():
			_detach_shadow_node(child_shadow as ShadowNode, immediate)
	shadow.child_slots.clear()
	shadow.slot_controls.clear()
	shadow.slot_containers.clear()
	shadow.slot_order.clear()
	if shadow.form_scope != null:
		shadow.form_scope.dispose()
		shadow.form_scope = null
	if shadow.control != null and is_instance_valid(shadow.control):
		var ctrl: Control = shadow.control
		var parent: Node = ctrl.get_parent()
		if parent != null:
			parent.remove_child(ctrl)
		if immediate:
			if not ctrl.is_queued_for_deletion():
				ctrl.free()
		else:
			ctrl.queue_free()
	shadow.control = null
	shadow.last_element = null
	shadow.last_props.clear()
	shadow.last_form_scope = null
	shadow.subtree_limit_errors.clear()

func clear() -> void:
	_detach_root_shimmer(false)
	if _root_shadow != null:
		_detach_shadow_node(_root_shadow, false)
		_root_shadow = null

func dispose(immediate: bool = false) -> void:
	_detach_root_shimmer(immediate)
	if _root_shadow != null:
		_detach_shadow_node(_root_shadow, immediate)
		_root_shadow = null
	_pass_limit_errors.clear()
	_active_touched_slots_stack.clear()
	_pending_refs_by_stmt.clear()
	_pending_refs_cache_code = ""
	_pending_refs_cache_unres = ""
	_pass_pending_sig = ""
	_pass_claimed_pending_stmts.clear()
