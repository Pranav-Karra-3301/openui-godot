class_name OpenUIStore
extends RefCounted

## Reactive state store for OpenUI Lang $variables with pristine tracking.
## Matches packages/lang-core/src/runtime/store.ts.

signal changed(snapshot: Dictionary)
signal key_written(key: String, pristine: bool)

var version: int = 0

var _state: Dictionary = {}
var _pristine: Dictionary = {} # key -> true
var _snapshot: Dictionary = {}

static func _same_val(a: Variant, b: Variant) -> bool:
	var ta: int = typeof(a)
	var tb: int = typeof(b)
	if ta == TYPE_FLOAT and tb == TYPE_FLOAT:
		if is_nan(a) and is_nan(b):
			return true
		return a == b
	if (ta == TYPE_INT or ta == TYPE_FLOAT) and (tb == TYPE_INT or tb == TYPE_FLOAT):
		return float(a) == float(b)
	if ta != tb:
		return false
	if ta == TYPE_ARRAY or ta == TYPE_DICTIONARY or ta == TYPE_OBJECT:
		return is_same(a, b)
	return a == b

static func _shallow_dict_equal(a: Dictionary, b: Dictionary) -> bool:
	if a.size() != b.size():
		return false
	for k in a:
		if not b.has(k):
			return false
		if not _same_val(a[k], b[k]):
			return false
	return true

func _rebuild_snapshot() -> void:
	_snapshot = _state.duplicate()

func has_key(key: String) -> bool:
	return _state.has(key)

func get_val(key: String) -> Variant:
	return _state.get(key, null)

func set_val(key: String, value: Variant, pristine: bool = false) -> void:
	if pristine:
		_pristine[key] = true
	else:
		_pristine.erase(key)
	key_written.emit(key, pristine)

	if _state.has(key):
		var existing: Variant = _state[key]
		if _same_val(existing, value):
			return
		if typeof(existing) == TYPE_DICTIONARY and typeof(value) == TYPE_DICTIONARY:
			if _shallow_dict_equal(existing, value):
				return

	_state[key] = value
	version += 1
	_rebuild_snapshot()
	changed.emit(_snapshot)

func get_snapshot() -> Dictionary:
	return _snapshot.duplicate()

func initialize(defaults: Dictionary, persisted: Dictionary = {}) -> void:
	var did_change: bool = false
	for key in persisted:
		var k: String = str(key)
		_pristine.erase(k)
		if not _state.has(k) or not _same_val(_state[k], persisted[key]):
			_state[k] = persisted[key]
			did_change = true

	for key in defaults:
		var k: String = str(key)
		if not _state.has(k):
			_state[k] = defaults[key]
			_pristine[k] = true
			did_change = true
		elif _pristine.has(k) and not _same_val(_state[k], defaults[key]):
			_state[k] = defaults[key]
			did_change = true

	if did_change:
		version += 1
		_rebuild_snapshot()
		changed.emit(_snapshot)

func dispose() -> void:
	_state.clear()
	_pristine.clear()
	_snapshot.clear()

## Unwrap form field wrapper `{ "value": ..., "componentType": ... }` to its raw value.
static func unwrap_field_value(v: Variant) -> Variant:
	if typeof(v) == TYPE_DICTIONARY:
		var d: Dictionary = v
		if d.has("value") and d.has("componentType"):
			return d["value"]
	return v
