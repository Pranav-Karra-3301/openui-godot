class_name OpenUIRenderContext
extends RefCounted

## Render context passed to every OpenUI component's `apply_openui_props(props, ctx)`.
## Implements the Wave 2 Component Protocol contract in docs/ARCHITECTURE_CONTRACT.md.

var _session_ref: WeakRef = null
var session: Variant:
	get:
		return _session_ref.get_ref() if _session_ref != null else null
	set(value):
		_session_ref = weakref(value) if value != null else null

var is_streaming: bool = false
var theme_tokens: OpenUITheme = null
var form_name: String = ""
var form_scope: Variant = null # OpenUIFormScope or null

var _owner_control_id: int = 0

var _shadow_node_ref: WeakRef = null
var shadow_node: Variant:
	get:
		return _shadow_node_ref.get_ref() if _shadow_node_ref != null else null
	set(value):
		_shadow_node_ref = weakref(value) if value != null else null
		if value != null and value.control != null and is_instance_valid(value.control):
			_owner_control_id = value.control.get_instance_id()
		else:
			_owner_control_id = 0

var statement_id: String = ""
var component_id: String = ""

## Reconcile an Array of child ElementNodes (or nested Arrays / scalars) inside `container`
## in exact positional order, reusing existing Controls in place.
func sync_children(
	container: Node,
	slot_key: String,
	elements: Array,
	child_form_scope: Variant = null,
	child_form_name: String = ""
) -> void:
	if session == null or container == null or shadow_node == null:
		return
	var eff_scope: Variant = child_form_scope if child_form_scope != null else form_scope
	var eff_form: String = child_form_name if not child_form_name.is_empty() else form_name
	session.node_tree.sync_children(
		shadow_node,
		container,
		slot_key,
		elements,
		eff_scope,
		eff_form,
		session,
		is_streaming,
		theme_tokens
	)

## Single-child version of `sync_children`. Clears the slot and returns null if `element == null`.
func render_slot(
	container: Node,
	slot_key: String,
	element: Variant,
	child_form_scope: Variant = null,
	child_form_name: String = ""
) -> Control:
	if session == null or container == null or shadow_node == null:
		return null
	var eff_scope: Variant = child_form_scope if child_form_scope != null else form_scope
	var eff_form: String = child_form_name if not child_form_name.is_empty() else form_name
	var list: Array = [] if element == null else [element]
	var mounted: Array = session.node_tree.sync_children(
		shadow_node,
		container,
		slot_key,
		list,
		eff_scope,
		eff_form,
		session,
		is_streaming,
		theme_tokens
	)
	if mounted.is_empty():
		return null
	return mounted[0] as Control

## Returns a persistent OpenUIFormScope anchored to the current shadow_node so
## form validation state survives streaming patches.
func get_or_create_form_scope(f_name: String) -> Variant:
	if shadow_node != null:
		if shadow_node.form_scope == null:
			shadow_node.form_scope = OpenUIFormScope.new(f_name)
		else:
			(shadow_node.form_scope as OpenUIFormScope).form_name = f_name
		return shadow_node.form_scope
	return OpenUIFormScope.new(f_name)

## Resolve a bindable input/select/checkbox/slider field against either a `$var`
## ReactiveAssign binding or a form/page-level `{ value, componentType }` bucket.
## Uses weakref(session) inside returned Callables to prevent RefCounted cycles.
func resolve_state_field(
	field_name: String,
	prop_value: Variant,
	component_type: String = "input",
	default_value: Variant = null
) -> Dictionary:
	var sn: Variant = shadow_node
	if sn != null:
		sn.subtree_reads_store = true
	var session_ref: WeakRef = weakref(session) if session != null else null

	# Case 1: Two-way `$var` reactive binding
	if OpenUITypes.is_reactive_assign(prop_value) and session != null:
		var ra: OpenUITypes.ReactiveAssign = prop_value
		var target: String = ra.target
		var expr: OpenUITypes.AstNode = ra.expr
		var raw_val: Variant = session.store.get_val(target)
		var resolved_val: Variant = raw_val if raw_val != null else default_value
		var set_value := func(new_val: Variant) -> void:
			var s: Variant = session_ref.get_ref() if session_ref != null else null
			if s == null or s.is_disposed():
				return
			var next_val: Variant = s.evaluate_assign_expr(expr, new_val)
			s.write_state_var(target, next_val, false)
		var clear_fn := func() -> void:
			set_value.call(default_value)
		return {
			"value": resolved_val,
			"raw_value": raw_val,
			"is_bound": true,
			"set_value": set_value,
			"clear": clear_fn,
		}

	# Case 2: Unbound form field or page-level field
	var captured_form: String = form_name
	var has_stored: bool = session.has_field_value(field_name, captured_form) if session != null else false
	var raw_field: Variant = session.get_field_value(field_name, captured_form) if session != null else null
	var value_out: Variant = default_value
	if has_stored:
		value_out = raw_field
	elif prop_value != null:
		value_out = prop_value
	else:
		value_out = default_value

	var set_field := func(new_val: Variant) -> void:
		var s: Variant = session_ref.get_ref() if session_ref != null else null
		if s == null or s.is_disposed():
			return
		s.set_field_value(field_name, new_val, component_type, captured_form)
	var clear_field := func() -> void:
		set_field.call(default_value)
	return {
		"value": value_out,
		"raw_value": raw_field,
		"is_bound": false,
		"set_value": set_field,
		"clear": clear_field,
	}

func get_field_value(field_name: String, target_form_name: String = "") -> Variant:
	var sn: Variant = shadow_node
	if sn != null:
		sn.subtree_reads_store = true
	if session == null:
		return null
	var eff_form: String = target_form_name if not target_form_name.is_empty() else form_name
	return session.get_field_value(field_name, eff_form)

func set_field_value(
	field_name: String,
	value: Variant,
	component_type: String = "input",
	target_form_name: String = ""
) -> void:
	if session == null:
		return
	var eff_form: String = target_form_name if not target_form_name.is_empty() else form_name
	session.set_field_value(field_name, value, component_type, eff_form)

func register_form_field(field_name: String, rules: Variant, value_getter: Callable, owner_id: int = 0) -> void:
	if form_scope != null:
		var eff_owner: int = owner_id if owner_id != 0 else _owner_control_id
		(form_scope as OpenUIFormScope).register_field(field_name, rules, value_getter, eff_owner)

func unregister_form_field(field_name: String, owner_id: int = 0) -> void:
	if form_scope != null:
		var eff_owner: int = owner_id if owner_id != 0 else _owner_control_id
		(form_scope as OpenUIFormScope).unregister_field(field_name, eff_owner)

func validate_field(field_name: String) -> bool:
	if form_scope != null:
		return (form_scope as OpenUIFormScope).validate_field(field_name)
	return true

func clear_field_error(field_name: String) -> void:
	if form_scope != null:
		(form_scope as OpenUIFormScope).clear_field_error(field_name)

func get_field_error(field_name: String) -> String:
	if form_scope != null:
		return (form_scope as OpenUIFormScope).get_field_error(field_name)
	return ""

func trigger_action(
	label: String,
	action_plan: Variant = null,
	validates_form: bool = false,
	item_context: Variant = null
) -> void:
	if session == null:
		return
	session.trigger_action(label, action_plan, form_name, form_scope, validates_form, item_context)

func action_requires_form_validation(action_plan: Variant) -> bool:
	return OpenUIActionRunner.action_requires_form_validation(action_plan)

func is_query_loading() -> bool:
	var sn: Variant = shadow_node
	if sn != null:
		sn.subtree_reads_query_loading = true
	if session == null:
		return false
	return session.is_query_loading()

func report_render_error(message: String) -> void:
	if session == null:
		return
	var comp_name: String = ""
	if shadow_node != null and shadow_node.last_element != null:
		comp_name = (shadow_node.last_element as OpenUITypes.ElementNode).type_name
	session.report_render_error(shadow_node, comp_name, statement_id, message)
