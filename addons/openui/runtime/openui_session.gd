class_name OpenUISession
extends RefCounted

## Central runtime coordinator for an OpenUI Lang message/session.
## Owns OpenUILibrary, OpenUIStreamParser, OpenUIStore, OpenUIQueryManager,
## OpenUIActionRunner, OpenUINodeTree, and OpenUITheme tokens.
## Handles streaming, edit merging, message protocol restore/export, reactive state,
## queries/mutations, action execution, and settled error lifecycle.

signal action_triggered(event: Dictionary)
signal errors_changed(errors: Array)
signal state_changed(snapshot: Dictionary)
signal stream_finished(parse_result: OpenUITypes.ParseResult)
signal tree_updated()

var library: OpenUILibrary = null
var compiled_schema: Dictionary = {}
var stream_parser: OpenUIStreamParser = null
var store: OpenUIStore = null
var query_manager: OpenUIQueryManager = null
var action_runner: OpenUIActionRunner = null
var node_tree: OpenUINodeTree = null
var theme_tokens: OpenUITheme = null

var is_streaming: bool = false
var is_active: bool = true

var _root_container: Node = null
var _raw_source: String = ""
var _current_code: String = ""
var _message_attributes: Dictionary = {}
var _parse_result: OpenUITypes.ParseResult = null
var _evaluated_root: OpenUITypes.ElementNode = null
var _persisted_bindings: Dictionary = {}
var _applied_context_sig: String = ""
var _last_declarations_key: String = ""
var _last_query_sync_key: String = ""
var _last_mutation_sync_key: String = ""

var _eval_errors: Array = []
var _render_errors: Dictionary = {} # key -> OpenUITypes.OpenUIError
var _text_limit_error: OpenUITypes.OpenUIError = null
var _last_error_key: String = ""
var _last_errors: Array = []

var _transaction_depth: int = 0
var _refresh_needed: bool = false
var _force_reconcile: bool = false
var _initializing_store: bool = false
var _in_reconcile: bool = false
var _stream_finished_emitted: bool = false
var _generation: int = 0
var _disposed: bool = false
var _parse_version: int = 0

func _init(p_library: OpenUILibrary = null, p_theme: OpenUITheme = null) -> void:
	store = OpenUIStore.new()
	query_manager = OpenUIQueryManager.new()
	action_runner = OpenUIActionRunner.new(self)
	node_tree = OpenUINodeTree.new()
	theme_tokens = p_theme if p_theme != null else OpenUITheme.dark()

	store.changed.connect(_on_store_changed)
	store.key_written.connect(_on_store_key_written)
	query_manager.changed.connect(_on_queries_changed)

	if p_library != null:
		set_library(p_library)
	else:
		stream_parser = OpenUIStreamParser.new({})

# ─── Configuration & Mounting ────────────────────────────────────────────────

func mount(container: Node) -> void:
	_root_container = container
	is_active = true
	_disposed = false
	if store != null:
		if not store.changed.is_connected(_on_store_changed):
			store.changed.connect(_on_store_changed)
		if not store.key_written.is_connected(_on_store_key_written):
			store.key_written.connect(_on_store_key_written)
	if query_manager != null and not query_manager.changed.is_connected(_on_queries_changed):
		query_manager.changed.connect(_on_queries_changed)
	if action_runner != null:
		action_runner.set_session(self)
	query_manager.activate()
	if _parse_result != null:
		_force_reconcile = true
		invalidate()

func set_library(lib: OpenUILibrary) -> void:
	library = lib
	compiled_schema = lib.compile() if lib != null else {}
	stream_parser = OpenUIStreamParser.new(compiled_schema)
	_last_query_sync_key = ""
	_last_mutation_sync_key = ""
	if not _current_code.is_empty():
		_parse_result = stream_parser.set_text(_current_code, not is_streaming)
		_parse_version += 1
		_force_reconcile = true
		invalidate()

func register_tool(tool_name: String, fn: Callable) -> void:
	query_manager.register_tool(tool_name, fn)
	_last_query_sync_key = ""
	if not is_streaming and is_active and _parse_result != null:
		invalidate()

func unregister_tool(tool_name: String) -> void:
	query_manager.unregister_tool(tool_name)
	_last_query_sync_key = ""

func set_tool_provider(fn: Callable) -> void:
	query_manager.set_tool_provider(fn)
	_last_query_sync_key = ""
	if not is_streaming and is_active and _parse_result != null:
		invalidate()

func set_theme_mode(mode: String) -> void:
	var prev_mode: String = theme_tokens.mode
	theme_tokens.set_mode(mode)
	if theme_tokens.mode != prev_mode:
		_force_reconcile = true
		invalidate()

func is_disposed() -> bool:
	return _disposed

func get_generation() -> int:
	return _generation

func get_parse_result() -> OpenUITypes.ParseResult:
	return _parse_result

func get_evaluated_root() -> OpenUITypes.ElementNode:
	return _evaluated_root

func get_current_code() -> String:
	return _current_code

func get_errors() -> Array:
	return _last_errors.duplicate()

func get_state_declarations() -> Dictionary:
	return _parse_result.state_declarations if _parse_result != null else {}

func is_registered_custom_action(action_name: String) -> bool:
	var acts: Dictionary = compiled_schema.get("actions", {})
	return acts.has(action_name)

func is_query_loading() -> bool:
	return query_manager.is_any_loading()

func find_control_by_statement_id(statement_id: String) -> Control:
	return node_tree.find_control_by_statement_id(statement_id)

# ─── Source, Streaming, Patching, Message Protocol ───────────────────────────

static func _truncate_utf8_bytes(text: String, max_bytes: int) -> Dictionary:
	var raw_bytes: PackedByteArray = text.to_utf8_buffer()
	if raw_bytes.size() <= max_bytes:
		return { "text": text, "truncated": false }
	# Walk back to a valid UTF-8 character boundary
	var cut: int = max_bytes
	while cut > 0 and (raw_bytes[cut] & 0xC0) == 0x80:
		cut -= 1
	return { "text": raw_bytes.slice(0, cut).get_string_from_utf8(), "truncated": true }

func set_source(text: String, streaming: bool = false) -> void:
	_set_source_internal(text, streaming, false)

func _set_source_internal(text: String, streaming: bool, preserve_generation: bool) -> void:
	if _disposed:
		return
	var prev_streaming: bool = is_streaming
	var bounded: Dictionary = _truncate_utf8_bytes(text, OpenUIMessageProtocol.MAX_MESSAGE_BYTES)
	var src: String = str(bounded["text"])
	if bool(bounded["truncated"]):
		_text_limit_error = OpenUITypes.OpenUIError.new(
			"parser",
			"size-limit",
			"The message is longer than %d bytes; the rest is not shown" % OpenUIMessageProtocol.MAX_MESSAGE_BYTES,
			"",
			"",
			"",
			"",
			"Ask for a shorter response"
		)
	else:
		_text_limit_error = null

	var is_stream_continuation: bool = streaming and not _raw_source.is_empty() and src.begins_with(_raw_source)
	var is_program_replacement: bool = not preserve_generation and not is_stream_continuation and not _raw_source.is_empty() and src != _raw_source
	if is_program_replacement:
		_generation += 1
		_applied_context_sig = ""
		_stream_finished_emitted = false

	_raw_source = src

	var msg: Dictionary = OpenUIMessageProtocol.parse_message(src, streaming)
	var content: String = str(msg.get("content", ""))
	_message_attributes = msg.get("attributes", {}) if typeof(msg.get("attributes", null)) == TYPE_DICTIONARY else {}

	var framed_ended: bool = bool(msg.get("has_markers", false)) and bool(msg.get("ended", false))
	is_streaming = streaming and not framed_ended
	if is_streaming:
		_stream_finished_emitted = false

	begin_transaction()
	_maybe_apply_message_context(msg)

	if stream_parser == null:
		stream_parser = OpenUIStreamParser.new(compiled_schema)

	_current_code = content
	if content.strip_edges().is_empty():
		stream_parser.reset()
		_parse_result = null
	else:
		_parse_result = stream_parser.set_text(content, not is_streaming)
	_parse_version += 1
	_render_errors.clear()
	mark_refresh_needed()
	end_transaction()

	if (prev_streaming or (streaming and framed_ended)) and not is_streaming and not _stream_finished_emitted:
		_stream_finished_emitted = true
		stream_finished.emit(_parse_result)

func append_chunk(delta: String) -> void:
	if _disposed or delta.is_empty():
		return
	_set_source_internal(_raw_source + delta, true, true)

func finish_stream() -> void:
	if _disposed:
		return
	var was_streaming: bool = is_streaming
	is_streaming = false
	var msg: Dictionary = OpenUIMessageProtocol.parse_message(_raw_source, false)
	var content: String = str(msg.get("content", ""))
	_message_attributes = msg.get("attributes", {}) if typeof(msg.get("attributes", null)) == TYPE_DICTIONARY else {}

	begin_transaction()
	_maybe_apply_message_context(msg)
	_current_code = content
	if stream_parser == null:
		stream_parser = OpenUIStreamParser.new(compiled_schema)
	if content.strip_edges().is_empty():
		stream_parser.reset()
		_parse_result = null
	else:
		_parse_result = stream_parser.set_text(content, true)
	_parse_version += 1
	_last_query_sync_key = ""
	_last_mutation_sync_key = ""
	mark_refresh_needed()
	end_transaction()

	if (was_streaming or _parse_result != null) and not _stream_finished_emitted:
		_stream_finished_emitted = true
		stream_finished.emit(_parse_result)

func apply_edit_patch(patch_text: String) -> void:
	if _disposed:
		return
	var root_id: String = "root"
	var merged: String = OpenUIMerge.merge_statements(_current_code, patch_text, root_id)
	# Preserves `store`, `query_manager` cache, and `_generation` while reconciling `node_tree` in place
	_set_source_internal(merged, false, true)

func restore_message(raw_message: String) -> void:
	if _disposed:
		return
	_applied_context_sig = ""
	set_source(raw_message, false)

func export_message(ended: bool = true) -> String:
	return OpenUIMessageProtocol.build_message({
		"content": _current_code,
		"context": { "formState": store.get_snapshot() },
		"attributes": _message_attributes,
		"end": ended,
	})

func _maybe_apply_message_context(msg: Dictionary) -> void:
	if not bool(msg.get("has_context", false)):
		return
	var ctx_val: Variant = msg.get("context", null)
	if typeof(ctx_val) != TYPE_DICTIONARY:
		return
	var ctx_sig: String = OpenUICoercion.stable_stringify(ctx_val)
	if ctx_sig == _applied_context_sig:
		return
	_applied_context_sig = ctx_sig
	_apply_message_context(ctx_val)

func _apply_message_context(ctx_val: Variant) -> void:
	if typeof(ctx_val) != TYPE_DICTIONARY:
		return
	var d: Dictionary = ctx_val
	if d.has("formState") and typeof(d["formState"]) == TYPE_DICTIONARY:
		set_initial_state(d["formState"])
	elif not d.is_empty():
		# Allow direct state dictionary in context as fallback
		set_initial_state(d)

# ─── State & Field Access ────────────────────────────────────────────────────

func set_initial_state(state_dict: Dictionary) -> void:
	if _disposed:
		return
	begin_transaction()
	_initializing_store = true
	var bindings: Dictionary = {}
	for key in state_dict:
		var ks: String = str(key)
		var v: Variant = state_dict[key]
		if ks.begins_with("$"):
			bindings[ks] = v
		else:
			store.set_val(ks, v, false)
	for k in bindings:
		_persisted_bindings[k] = bindings[k]
	store.initialize({}, _persisted_bindings)
	_last_declarations_key = ""
	_initializing_store = false
	mark_refresh_needed()
	end_transaction()

func has_field_value(field_name: String, form_name: String = "") -> bool:
	if form_name.is_empty():
		return store.has_key(field_name)
	var form_data: Variant = store.get_val(form_name)
	if typeof(form_data) != TYPE_DICTIONARY:
		return false
	return (form_data as Dictionary).has(field_name)

func get_field_value(field_name: String, form_name: String = "") -> Variant:
	if form_name.is_empty():
		return OpenUIStore.unwrap_field_value(store.get_val(field_name))
	var form_data: Variant = store.get_val(form_name)
	if typeof(form_data) != TYPE_DICTIONARY:
		return null
	var d: Dictionary = form_data
	if not d.has(field_name):
		return null
	return OpenUIStore.unwrap_field_value(d[field_name])

func set_field_value(
	field_name: String,
	value: Variant,
	component_type: String = "input",
	form_name: String = ""
) -> void:
	if _disposed or field_name.is_empty():
		return
	var wrapped: Dictionary = { "value": value, "componentType": component_type }
	begin_transaction()
	if form_name.is_empty():
		store.set_val(field_name, wrapped, false)
	else:
		var raw: Variant = store.get_val(form_name)
		var form_dict: Dictionary = (raw as Dictionary).duplicate() if typeof(raw) == TYPE_DICTIONARY else {}
		form_dict[field_name] = wrapped
		store.set_val(form_name, form_dict, false)
	mark_refresh_needed()
	end_transaction()

func write_state_var(target: String, value: Variant, pristine: bool = false) -> void:
	if _disposed:
		return
	begin_transaction()
	store.set_val(target, value, pristine)
	mark_refresh_needed()
	end_transaction()

func evaluate_assign_expr(expr: OpenUITypes.AstNode, new_val: Variant) -> Variant:
	if expr == null:
		return new_val
	var ectx: OpenUIEvaluator.EvalContext = create_eval_context()
	ectx.extra_scope = { "$value": new_val }
	var result: Variant = OpenUIEvaluator.evaluate(expr, ectx)
	ectx.dispose()
	return result

# ─── Actions, Queries, Polling & Errors ──────────────────────────────────────

func trigger_action(
	label: String,
	action_plan: Variant = null,
	form_name: String = "",
	form_scope: OpenUIFormScope = null,
	validates_form: bool = false,
	item_context: Variant = null
) -> void:
	if _disposed:
		return
	action_runner.execute(label, action_plan, form_name, form_scope, validates_form, item_context)

func emit_action_event(event: Dictionary) -> void:
	if not _disposed:
		action_triggered.emit(event)

func retry_failed_queries() -> void:
	if _disposed or is_streaming:
		return
	var failed: Array = query_manager.get_failed_query_ids()
	if not failed.is_empty():
		query_manager.invalidate(failed)

func tick_polling(delta: float, is_visible: bool) -> void:
	if _disposed or is_streaming or not is_active:
		return
	query_manager.tick_polling(delta, is_visible)

func report_render_error(
	shadow_node: Variant,
	component_name: String,
	statement_id: String,
	message: String
) -> void:
	if _disposed or is_streaming:
		return
	var key: String = "%s:%s:%s" % [
		str(shadow_node.get_instance_id()) if shadow_node != null else "global",
		component_name,
		statement_id,
	]
	_render_errors[key] = OpenUITypes.OpenUIError.new(
		"runtime",
		"render-error",
		"Component %s render failed: %s" % [component_name, message],
		statement_id,
		component_name
	)
	if not _in_reconcile:
		_publish_errors()

# ─── Evaluation Context ──────────────────────────────────────────────────────

func create_eval_context(errors_out: Array = []) -> OpenUIEvaluator.EvalContext:
	var ctx := OpenUIEvaluator.EvalContext.new()
	ctx.compiled_schema = compiled_schema
	ctx.custom_functions = library.get_custom_functions() if library != null else {}
	ctx.errors = errors_out

	var store_ref: OpenUIStore = store
	var qm_ref: OpenUIQueryManager = query_manager
	var pr_ref: OpenUITypes.ParseResult = _parse_result

	ctx.get_state = func(name: String) -> Variant:
		return OpenUIStore.unwrap_field_value(store_ref.get_val(name))
	ctx.get_query_result = func(name: String) -> Variant:
		if qm_ref.has_query(name):
			return qm_ref.get_result(name)
		return null
	ctx.get_mutation_result = func(name: String) -> Variant:
		if qm_ref.has_mutation(name):
			return qm_ref.get_mutation_result(name)
		if pr_ref != null:
			for m in pr_ref.mutations:
				if (m as OpenUITypes.MutationStatementInfo).statement_id == name:
					return { "status": "idle", "data": null, "error": null }
		return null
	ctx.resolve_ref = func(name: String) -> Variant:
		var mres: Variant = ctx.get_mutation_result.call(name)
		if mres != null:
			return mres
		return ctx.get_query_result.call(name)
	return ctx

# ─── Transaction & Refresh Pipeline ──────────────────────────────────────────

func begin_transaction() -> void:
	_transaction_depth += 1

func mark_refresh_needed() -> void:
	_refresh_needed = true

func end_transaction() -> void:
	if _transaction_depth <= 0:
		return
	if _transaction_depth == 1:
		var guard: int = 0
		while _refresh_needed and not _disposed and guard < 16:
			_refresh_needed = false
			guard += 1
			_refresh()
	_transaction_depth -= 1

func invalidate() -> void:
	if _disposed:
		return
	begin_transaction()
	mark_refresh_needed()
	end_transaction()

func _on_store_key_written(key: String, _pristine: bool) -> void:
	if _disposed or _initializing_store:
		return
	if _persisted_bindings.has(key):
		_persisted_bindings.erase(key)

func _on_store_changed(snapshot: Dictionary) -> void:
	if _disposed:
		return
	if not _initializing_store:
		state_changed.emit(snapshot)
	invalidate()

func _on_queries_changed() -> void:
	if _disposed:
		return
	invalidate()

func _refresh() -> void:
	if _disposed:
		return

	# 1. Initialize store from parsed state declarations (preserving user edits)
	if _parse_result != null:
		var decl_key: String = "%s::%s" % [
			OpenUICoercion.stable_stringify(_parse_result.state_declarations),
			OpenUICoercion.stable_stringify(_persisted_bindings),
		]
		if decl_key != _last_declarations_key:
			_last_declarations_key = decl_key
			_initializing_store = true
			store.initialize(_parse_result.state_declarations, _persisted_bindings)
			_initializing_store = false

	# 2. Sync Mutations & Queries ONLY when settled (not streaming) and active
	if not is_streaming and is_active and _parse_result != null:
		_sync_mutations(_parse_result)
		_sync_queries(_parse_result)
	elif not is_streaming and is_active and _parse_result == null:
		if _last_mutation_sync_key != "empty":
			_last_mutation_sync_key = "empty"
			query_manager.register_mutations([])
		if _last_query_sync_key != "empty":
			_last_query_sync_key = "empty"
			query_manager.evaluate_statements([], Callable(self, "_eval_ctx_for_queries"))

	# 3. Evaluate root element tree against live state, queries, and mutations
	_eval_errors.clear()
	if _parse_result != null:
		var ectx: OpenUIEvaluator.EvalContext = create_eval_context(_eval_errors)
		_evaluated_root = OpenUIEvaluator.evaluate_root(_parse_result, ectx)
		ectx.dispose()
	else:
		_evaluated_root = null

	# 4. Reconcile Godot Control tree in place
	var force_dir: bool = _force_reconcile
	_force_reconcile = false
	if _root_container != null and is_instance_valid(_root_container):
		_in_reconcile = true
		node_tree.reconcile_root(
			_evaluated_root,
			_root_container,
			self,
			is_streaming,
			theme_tokens,
			force_dir
		)
		_in_reconcile = false
		tree_updated.emit()

	# 5. Publish settled / deduplicated errors
	_publish_errors()

func _eval_ctx_for_queries() -> OpenUIEvaluator.EvalContext:
	return create_eval_context()

func _sync_mutations(pr: OpenUITypes.ParseResult) -> void:
	var key: String = "%d:%d" % [_parse_version, _generation]
	if key == _last_mutation_sync_key:
		return
	_last_mutation_sync_key = key

	var ectx: OpenUIEvaluator.EvalContext = create_eval_context()
	var nodes: Array = []
	for m in pr.mutations:
		var mi: OpenUITypes.MutationStatementInfo = m
		var tname: String = OpenUICoercion.to_js_string_or_empty(
			OpenUIEvaluator.evaluate(mi.tool_ast, ectx) if mi.tool_ast != null else ""
		)
		nodes.append({
			"statement_id": mi.statement_id,
			"tool_name": tname,
		})
	ectx.dispose()
	query_manager.register_mutations(nodes)

func _sync_queries(pr: OpenUITypes.ParseResult) -> void:
	var key: String = "%d:%d:%d" % [_parse_version, store.version, _generation]
	if key == _last_query_sync_key:
		return
	_last_query_sync_key = key
	query_manager.evaluate_statements(pr.queries, Callable(self, "_eval_ctx_for_queries"))

func _publish_errors() -> void:
	if is_streaming:
		if not _last_error_key.is_empty():
			_last_error_key = ""
			_last_errors = []
			errors_changed.emit([])
		return

	var collected: Array = []
	if _text_limit_error != null:
		collected.append(_text_limit_error)

	if not _current_code.strip_edges().is_empty() and (_parse_result == null or _parse_result.statement_count == 0):
		var root_comp: String = library.root if (library != null and not library.root.is_empty()) else "Root"
		collected.append(OpenUITypes.OpenUIError.new(
			"parser",
			"parse-failed",
			"Response could not be parsed as valid openui-lang",
			"",
			"",
			"",
			"",
			"The entire response must be valid openui-lang code starting with root = %s(...)" % root_comp
		))

	if _parse_result != null:
		for e in _parse_result.errors:
			collected.append(e)

	for e in _eval_errors:
		collected.append(e)

	for e in node_tree.get_limit_errors():
		collected.append(e)

	for e in _render_errors.values():
		collected.append(e)

	for e in query_manager.get_errors():
		collected.append(e)

	var dicts: Array = []
	for e in collected:
		if e is OpenUITypes.OpenUIError:
			dicts.append((e as OpenUITypes.OpenUIError).to_dict())
	var error_key: String = OpenUICoercion.stable_stringify(dicts)
	if error_key == _last_error_key:
		return

	_last_error_key = error_key
	_last_errors = collected
	errors_changed.emit(collected.duplicate())

# ─── Reset & Dispose ─────────────────────────────────────────────────────────

func reset() -> void:
	if _disposed:
		return
	_generation += 1
	_raw_source = ""
	_current_code = ""
	_message_attributes.clear()
	_parse_result = null
	_evaluated_root = null
	_persisted_bindings.clear()
	_applied_context_sig = ""
	_last_declarations_key = ""
	_last_query_sync_key = ""
	_last_mutation_sync_key = ""
	_eval_errors.clear()
	_render_errors.clear()
	_text_limit_error = null
	_last_error_key = ""
	_last_errors.clear()
	_in_reconcile = false
	_stream_finished_emitted = false
	is_streaming = false
	if stream_parser != null:
		stream_parser.reset()
	store.dispose()
	query_manager.reset_all()
	node_tree.clear()

func dispose(immediate: bool = false) -> void:
	if _disposed:
		return
	_disposed = true
	is_active = false
	_in_reconcile = false
	_stream_finished_emitted = false
	_applied_context_sig = ""
	_generation += 1
	if store != null:
		if store.changed.is_connected(_on_store_changed):
			store.changed.disconnect(_on_store_changed)
		if store.key_written.is_connected(_on_store_key_written):
			store.key_written.disconnect(_on_store_key_written)
	if query_manager != null and query_manager.changed.is_connected(_on_queries_changed):
		query_manager.changed.disconnect(_on_queries_changed)
	if node_tree != null:
		node_tree.dispose(immediate)
	if query_manager != null:
		query_manager.dispose()
	if action_runner != null:
		action_runner.dispose()
	if store != null:
		store.dispose()
	_root_container = null
	_parse_result = null
	_evaluated_root = null
	_eval_errors.clear()
	_render_errors.clear()
	_last_errors.clear()
