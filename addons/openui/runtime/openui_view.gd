@tool
class_name OpenUIView
extends Control

## Drop-in Godot 4 Control node that renders streaming OpenUI Lang 1.0/1.1 programs
## into native Godot Controls in place with frame-coalesced streaming and live theming.

signal action_triggered(event: Dictionary)
signal errors_changed(errors: Array)
signal state_changed(snapshot: Dictionary)
signal stream_finished(parse_result: OpenUITypes.ParseResult)
signal tree_updated()

@export_enum("dark", "light") var theme_mode: String = "dark":
	set(value):
		theme_mode = "light" if value == "light" else "dark"
		if session != null:
			session.set_theme_mode(theme_mode)
			_rebuild_theme()

@export_enum("omit", "shimmer") var pending_placeholder: String = "omit":
	set(value):
		pending_placeholder = "shimmer" if value == "shimmer" else "omit"
		if session != null and session.node_tree != null:
			session.node_tree.pending_placeholder = pending_placeholder
			if session.is_streaming:
				session.invalidate()

@export var animate_placeholders: bool = true:
	set(value):
		animate_placeholders = value
		if session != null and session.node_tree != null:
			session.node_tree.animate_placeholders = animate_placeholders
			if session.is_streaming and pending_placeholder == "shimmer":
				session.invalidate()

@export var custom_theme: Theme = null:
	set(value):
		if custom_theme == value:
			return
		if custom_theme != null and custom_theme.changed.is_connected(_on_custom_theme_changed):
			custom_theme.changed.disconnect(_on_custom_theme_changed)
		custom_theme = value
		if custom_theme != null and not custom_theme.changed.is_connected(_on_custom_theme_changed):
			custom_theme.changed.connect(_on_custom_theme_changed)
		_rebuild_theme()

var session: OpenUISession = null

var _root_container: VBoxContainer = null
var _chunk_buffer: String = ""
var _has_buffered_chunks: bool = false
var _editing: bool = false
var _edit_buffer: String = ""
var _signals_connected: bool = false
var _is_in_tree: bool = false
var _was_exited: bool = false

func _init() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL

	_root_container = VBoxContainer.new()
	_root_container.name = "OpenUIRoot"
	_root_container.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_root_container.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_root_container.minimum_size_changed.connect(_on_root_min_size_changed)
	add_child(_root_container)

	session = OpenUISession.new(null, OpenUITheme.new(theme_mode))
	session.node_tree.pending_placeholder = pending_placeholder
	session.node_tree.animate_placeholders = animate_placeholders
	_rebuild_theme()
	_connect_session_signals()
	session.mount(_root_container)

func _enter_tree() -> void:
	_is_in_tree = true
	_connect_session_signals()
	if session != null and not session.is_disposed():
		session.is_active = true
		if _was_exited:
			_was_exited = false
			session.mount(_root_container)

func _ready() -> void:
	if session != null:
		session.set_theme_mode(theme_mode)
		if session.node_tree != null:
			session.node_tree.pending_placeholder = pending_placeholder
			session.node_tree.animate_placeholders = animate_placeholders
		_rebuild_theme()
		if not session.is_active and not session.is_disposed():
			session.mount(_root_container)

func _rebuild_theme() -> void:
	if session == null or session.theme_tokens == null:
		return
	var merged: Theme = session.theme_tokens.build_godot_theme()
	if custom_theme != null:
		merged.merge_with(custom_theme)
	theme = merged

func _on_custom_theme_changed() -> void:
	_rebuild_theme()

func _get_minimum_size() -> Vector2:
	if is_instance_valid(_root_container):
		return _root_container.get_combined_minimum_size()
	return Vector2.ZERO

func _on_root_min_size_changed() -> void:
	update_minimum_size()

func _connect_session_signals() -> void:
	if _signals_connected or session == null:
		return
	_signals_connected = true
	session.action_triggered.connect(_on_session_action_triggered)
	session.errors_changed.connect(_on_session_errors_changed)
	session.state_changed.connect(_on_session_state_changed)
	session.stream_finished.connect(_on_session_stream_finished)
	session.tree_updated.connect(_on_session_tree_updated)

func _disconnect_session_signals() -> void:
	if not _signals_connected or session == null:
		return
	_signals_connected = false
	if session.action_triggered.is_connected(_on_session_action_triggered):
		session.action_triggered.disconnect(_on_session_action_triggered)
	if session.errors_changed.is_connected(_on_session_errors_changed):
		session.errors_changed.disconnect(_on_session_errors_changed)
	if session.state_changed.is_connected(_on_session_state_changed):
		session.state_changed.disconnect(_on_session_state_changed)
	if session.stream_finished.is_connected(_on_session_stream_finished):
		session.stream_finished.disconnect(_on_session_stream_finished)
	if session.tree_updated.is_connected(_on_session_tree_updated):
		session.tree_updated.disconnect(_on_session_tree_updated)

func _on_session_action_triggered(event: Dictionary) -> void:
	action_triggered.emit(event)

func _on_session_errors_changed(errors: Array) -> void:
	errors_changed.emit(errors)

func _on_session_state_changed(snapshot: Dictionary) -> void:
	state_changed.emit(snapshot)

func _on_session_stream_finished(parse_result: OpenUITypes.ParseResult) -> void:
	stream_finished.emit(parse_result)

func _on_session_tree_updated() -> void:
	update_minimum_size()
	tree_updated.emit()

func _process(delta: float) -> void:
	if not _is_in_tree or session == null or session.is_disposed():
		return
	if _has_buffered_chunks:
		flush_now()
	session.tick_polling(delta, is_visible_in_tree())

func _exit_tree() -> void:
	_is_in_tree = false
	_was_exited = true
	if session != null and not session.is_disposed():
		session.is_active = false

func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		dispose(true)

func dispose(immediate: bool = false) -> void:
	_chunk_buffer = ""
	_has_buffered_chunks = false
	_editing = false
	_edit_buffer = ""
	_is_in_tree = false
	if custom_theme != null and custom_theme.changed.is_connected(_on_custom_theme_changed):
		custom_theme.changed.disconnect(_on_custom_theme_changed)
	_disconnect_session_signals()
	if session != null and not session.is_disposed():
		session.dispose(immediate)

# ─── Public Convenience API ──────────────────────────────────────────────────

func set_library(lib: OpenUILibrary) -> void:
	if session != null:
		session.set_library(lib)

func register_tool(tool_name: String, fn: Callable) -> void:
	if session != null:
		session.register_tool(tool_name, fn)

func unregister_tool(tool_name: String) -> void:
	if session != null:
		session.unregister_tool(tool_name)

func set_tool_provider(fn: Callable) -> void:
	if session != null:
		session.set_tool_provider(fn)

func set_source(text: String, is_streaming: bool = false) -> void:
	_chunk_buffer = ""
	_has_buffered_chunks = false
	_editing = false
	_edit_buffer = ""
	if session != null:
		session.set_source(text, is_streaming)

## Buffers a streaming delta to be flushed at most once per frame in `_process()`.
## When `begin_edit()` is active, routes chunks into the edit patch buffer while
## keeping the mounted UI interactive.
## Call `flush_now()` to flush synchronously (e.g. in headless tests).
func append_chunk(delta: String) -> void:
	if delta.is_empty() or session == null or session.is_disposed():
		return
	if _editing:
		_edit_buffer += delta
		return
	_chunk_buffer += delta
	_has_buffered_chunks = true
	session.is_streaming = true

## Alias for `append_chunk(delta)` supporting both initial streaming and `begin_edit()` buffering.
func push(delta: String) -> void:
	append_chunk(delta)

func flush_now() -> void:
	if not _has_buffered_chunks or session == null or session.is_disposed():
		return
	var chunk: String = _chunk_buffer
	_chunk_buffer = ""
	_has_buffered_chunks = false
	session.append_chunk(chunk)

func finish_stream() -> void:
	flush_now()
	if session != null:
		session.finish_stream()

## Finishes the active stream, or commits the buffered patch when `begin_edit()` is active.
func end() -> void:
	if _editing:
		commit_edit()
		return
	finish_stream()

## Starts buffering a streamed edit patch while keeping the mounted UI interactive.
func begin_edit() -> void:
	if session == null or session.is_disposed():
		return
	flush_now()
	_editing = true
	_edit_buffer = ""

## Appends a streamed chunk to the pending edit patch buffer without disrupting mounted controls.
func push_edit_chunk(delta: String) -> void:
	if delta.is_empty() or session == null or session.is_disposed():
		return
	if not _editing:
		_editing = true
	_edit_buffer += delta

## Applies the buffered streamed edit patch in place via `apply_edit_patch()`.
func commit_edit() -> void:
	if not _editing:
		return
	var patch: String = _edit_buffer
	_editing = false
	_edit_buffer = ""
	if session != null and not session.is_disposed() and not patch.strip_edges().is_empty():
		apply_edit_patch(patch)

## Discards any buffered streamed edit patch cleanly without modifying the mounted UI.
func cancel_edit() -> void:
	_editing = false
	_edit_buffer = ""

func is_editing() -> bool:
	return _editing

func get_edit_buffer() -> String:
	return _edit_buffer

func apply_edit_patch(patch_text: String) -> void:
	_editing = false
	_edit_buffer = ""
	flush_now()
	if session != null:
		session.apply_edit_patch(patch_text)

func restore_message(raw_message: String) -> void:
	_chunk_buffer = ""
	_has_buffered_chunks = false
	_editing = false
	_edit_buffer = ""
	if session != null:
		session.restore_message(raw_message)

func export_message(ended: bool = true) -> String:
	flush_now()
	return session.export_message(ended) if session != null else ""

func set_initial_state(state_dict: Dictionary) -> void:
	if session != null:
		session.set_initial_state(state_dict)

func retry_failed_queries() -> void:
	if session != null:
		session.retry_failed_queries()

func reset() -> void:
	_chunk_buffer = ""
	_has_buffered_chunks = false
	_editing = false
	_edit_buffer = ""
	if session != null:
		session.reset()

func find_control_by_statement_id(statement_id: String) -> Control:
	return session.find_control_by_statement_id(statement_id) if session != null else null

func get_store() -> OpenUIStore:
	return session.store if session != null else null

func get_query_manager() -> OpenUIQueryManager:
	return session.query_manager if session != null else null

func get_parse_result() -> OpenUITypes.ParseResult:
	return session.get_parse_result() if session != null else null

func get_errors() -> Array:
	return session.get_errors() if session != null else []

func get_root_container() -> VBoxContainer:
	return _root_container

func get_active_placeholder_count() -> int:
	return session.node_tree.count_placeholders() if (session != null and session.node_tree != null) else 0
