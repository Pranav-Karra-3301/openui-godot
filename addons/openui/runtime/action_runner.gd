class_name OpenUIActionRunner
extends RefCounted

## Executes OpenUI ActionPlans sequentially with live expression evaluation,
## halt-on-mutation-failure, form validation, URL scheme safety checks,
## and per-step fresh formState payloads.
## Parity with lang-core runtime/renderer/actions.ts and swift-lang Actions.swift.

var _session_ref: WeakRef = null
var _running_count: int = 0

func _init(p_session: Variant = null) -> void:
	if p_session != null:
		_session_ref = weakref(p_session)

func set_session(p_session: Variant) -> void:
	_session_ref = weakref(p_session) if p_session != null else null

func is_running() -> bool:
	return _running_count > 0

func dispose() -> void:
	_session_ref = null

## Strict http/https scheme allowlist for @OpenUrl (case-insensitive, trimmed).
## Blocks javascript:, data:, file:, vbscript:, relative URLs, control chars, empty hosts.
static func is_safe_open_url(raw_url: String) -> bool:
	var u: String = raw_url.strip_edges()
	if u.is_empty():
		return false
	for i in range(u.length()):
		var cp: int = u.unicode_at(i)
		if cp <= 31 or cp == 127:
			return false
	var lower: String = u.to_lower()
	var after_scheme: String = ""
	if lower.begins_with("https://"):
		after_scheme = u.substr(8)
	elif lower.begins_with("http://"):
		after_scheme = u.substr(7)
	else:
		return false
	if after_scheme.is_empty():
		return false
	# Require non-empty authority/host before /, ?, #
	var host_end: int = after_scheme.length()
	for sep in ["/", "?", "#"]:
		var idx: int = after_scheme.find(sep)
		if idx != -1 and idx < host_end:
			host_end = idx
	var authority: String = after_scheme.substr(0, host_end).strip_edges()
	return not authority.is_empty()

## Returns true when triggering this action inside a Form should validate the form first.
static func action_requires_form_validation(action_plan: Variant) -> bool:
	if action_plan == null:
		return true
	if OpenUITypes.is_action_plan(action_plan):
		var plan: OpenUITypes.ActionPlan = action_plan
		for s in plan.steps:
			if not OpenUITypes.is_action_step(s):
				continue
			var step: OpenUITypes.ActionStep = s
			match step.step_type:
				"continue_conversation", "custom_action":
					return true
				"run":
					if step.ref_type == "mutation":
						return true
		return false
	if typeof(action_plan) == TYPE_DICTIONARY:
		var t: String = str((action_plan as Dictionary).get("type", ""))
		return t.is_empty() or t == "continue_conversation"
	return false

func _get_session() -> Variant:
	return _session_ref.get_ref() if _session_ref != null else null

func _get_form_payload(session: Variant, form_name: String) -> Dictionary:
	if not form_name.is_empty():
		var raw: Variant = session.store.get_val(form_name)
		if typeof(raw) == TYPE_DICTIONARY:
			return { form_name: (raw as Dictionary).duplicate(true) }
	return session.store.get_snapshot()

func _emit(session: Variant, event: Dictionary) -> void:
	session.emit_action_event(event)

func execute(
	label: String,
	action_plan: Variant,
	form_name: String,
	form_scope: OpenUIFormScope,
	validates_form: bool,
	item_context: Variant = null
) -> void:
	var session: Variant = _get_session()
	if session == null or session.is_disposed():
		return

	if validates_form and form_scope != null:
		if not form_scope.validate_form():
			return

	var gen: int = session.get_generation()
	var fn_or_null: Variant = form_name if not form_name.is_empty() else null

	# 1. Default action (no ActionPlan) -> continue_conversation with label
	if action_plan == null:
		var params: Dictionary = {}
		if item_context != null:
			params["context"] = item_context
		_emit(session, {
			"type": "continue_conversation",
			"humanFriendlyMessage": label,
			"params": params,
			"formState": _get_form_payload(session, form_name),
			"formName": fn_or_null,
		})
		return

	# 2. Legacy v0.1 Dictionary config ({ type?, params?, url?, context? })
	if typeof(action_plan) == TYPE_DICTIONARY:
		var d: Dictionary = action_plan
		var action_type: String = str(d.get("type", ""))
		if action_type.is_empty():
			action_type = "continue_conversation"
		# Legacy objects can NEVER spoof registered custom actions
		if session.is_registered_custom_action(action_type):
			return
		var params: Dictionary = {}
		if typeof(d.get("params", null)) == TYPE_DICTIONARY:
			params = (d["params"] as Dictionary).duplicate(true)
		if d.has("url") and d["url"] != null:
			params["url"] = str(d["url"])
		if d.has("context") and d["context"] != null:
			params["context"] = d["context"]
		if action_type == "open_url":
			var raw_url: String = str(params.get("url", ""))
			if not is_safe_open_url(raw_url):
				return
			params["url"] = raw_url.strip_edges()
		_emit(session, {
			"type": action_type,
			"humanFriendlyMessage": label,
			"params": params,
			"formState": _get_form_payload(session, form_name),
			"formName": fn_or_null,
		})
		return

	# 3. OpenUITypes.ActionPlan — sequential steps with halt-on-mutation-failure
	if not OpenUITypes.is_action_plan(action_plan):
		return

	var plan: OpenUITypes.ActionPlan = action_plan
	_running_count += 1
	session.begin_transaction()
	var in_tx: bool = true

	for s in plan.steps:
		session = _get_session()
		if session == null or session.is_disposed() or session.get_generation() != gen:
			break
		if not OpenUITypes.is_action_step(s):
			continue
		var step: OpenUITypes.ActionStep = s

		match step.step_type:
			"set":
				if step.value_ast != null:
					var ectx: OpenUIEvaluator.EvalContext = session.create_eval_context()
					var val: Variant = OpenUIEvaluator.evaluate(step.value_ast, ectx)
					ectx.dispose()
					session.store.set_val(step.target, val, false)
					session.mark_refresh_needed()

			"reset":
				var decls: Dictionary = session.get_state_declarations()
				for t in step.targets:
					var ts: String = str(t)
					session.store.set_val(ts, decls.get(ts, null), true)
				session.mark_refresh_needed()

			"continue_conversation":
				var params: Dictionary = {}
				if step.has_context:
					params["context"] = step.context
				_emit(session, {
					"type": "continue_conversation",
					"humanFriendlyMessage": step.message,
					"params": params,
					"formState": _get_form_payload(session, form_name),
					"formName": fn_or_null,
				})

			"open_url":
				if is_safe_open_url(step.url):
					_emit(session, {
						"type": "open_url",
						"humanFriendlyMessage": "",
						"params": { "url": step.url.strip_edges() },
						"formState": _get_form_payload(session, form_name),
						"formName": fn_or_null,
					})

			"custom_action":
				if step.is_trusted_custom:
					_emit(session, {
						"type": step.action_name,
						"humanFriendlyMessage": "",
						"params": step.params.duplicate(true),
						"formState": _get_form_payload(session, form_name),
						"formName": fn_or_null,
					})

			"run":
				if step.ref_type == "mutation":
					# Flush any prior @Set/@Reset updates before awaiting the mutation
					if in_tx:
						session.end_transaction()
						in_tx = false
					session = _get_session()
					if session == null or session.is_disposed() or session.get_generation() != gen:
						break
					var eval_args: Dictionary = _eval_mutation_args(session, step.statement_id)
					var ok: bool = await session.query_manager.fire_mutation(step.statement_id, eval_args)
					session = _get_session()
					if session == null or session.is_disposed() or session.get_generation() != gen:
						break
					if not ok:
						# Halt remaining steps on mutation failure!
						break
					session.begin_transaction()
					in_tx = true
				else:
					# Query invalidation never halts the plan
					session.query_manager.invalidate([step.statement_id])

	if in_tx:
		session = _get_session()
		if session != null and not session.is_disposed():
			session.end_transaction()
	_running_count = maxi(0, _running_count - 1)

func _eval_mutation_args(session: Variant, statement_id: String) -> Dictionary:
	var pr: OpenUITypes.ParseResult = session.get_parse_result()
	if pr == null:
		return {}
	for m in pr.mutations:
		var mi: OpenUITypes.MutationStatementInfo = m
		if mi.statement_id == statement_id:
			if mi.args_ast == null:
				return {}
			var ectx: OpenUIEvaluator.EvalContext = session.create_eval_context()
			var res: Variant = OpenUIEvaluator.evaluate(mi.args_ast, ectx)
			ectx.dispose()
			return res if typeof(res) == TYPE_DICTIONARY else {}
	return {}
