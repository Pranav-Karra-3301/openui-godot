class_name OpenUIFormScope
extends RefCounted

## Scoped form validation registry for an OpenUI Form component.
## Holds field registrations, evaluates OpenUIValidationRules on demand,
## and emits `errors_changed` whenever field error messages change.

signal errors_changed(errors: Dictionary)

var form_name: String = ""

var _fields: Dictionary = {} # field_name -> { "rules": Array, "getter": Callable, "owner_id": int }
var _field_order: Array = [] # Array[String]
var _errors: Dictionary = {} # field_name -> String

func _init(p_form_name: String = "") -> void:
	form_name = p_form_name

## Normalize rules from either a structured Dictionary (`{ required: true, minLength: 3 }`),
## an Array of rule strings (`["required", "minLength:3"]`), or pre-parsed rule Dictionaries.
static func normalize_rules(rules: Variant) -> Array:
	if rules == null:
		return []
	var t: int = typeof(rules)
	if t == TYPE_DICTIONARY:
		return OpenUIValidationRules.parse_structured_rules(rules)
	if t == TYPE_ARRAY:
		var arr: Array = rules
		if arr.is_empty():
			return []
		var out: Array = []
		for item in arr:
			var it: int = typeof(item)
			if it == TYPE_STRING:
				out.append(OpenUIValidationRules.parse_rule(item))
			elif it == TYPE_DICTIONARY and (item as Dictionary).has("type"):
				out.append((item as Dictionary).duplicate())
		return out
	return []

func register_field(field_name: String, rules: Variant, value_getter: Callable, owner_id: int = 0) -> void:
	if field_name.is_empty():
		return
	var parsed_rules: Array = normalize_rules(rules)
	if not _fields.has(field_name):
		_field_order.append(field_name)
	_fields[field_name] = {
		"rules": parsed_rules,
		"getter": value_getter,
		"owner_id": owner_id,
	}

func unregister_field(field_name: String, owner_id: int = 0) -> void:
	if field_name.is_empty():
		return
	if not _fields.has(field_name):
		if owner_id == 0:
			clear_field_error(field_name)
		return
	if owner_id != 0:
		var stored_owner: int = int((_fields[field_name] as Dictionary).get("owner_id", 0))
		if stored_owner != owner_id:
			return
	_fields.erase(field_name)
	var idx: int = _field_order.find(field_name)
	if idx != -1:
		_field_order.remove_at(idx)
	clear_field_error(field_name)

func _read_field_value(entry: Dictionary) -> Variant:
	var getter: Variant = entry.get("getter", Callable())
	if getter is Callable and (getter as Callable).is_valid():
		return OpenUIStore.unwrap_field_value((getter as Callable).call())
	return null

func validate_field(field_name: String) -> bool:
	if not _fields.has(field_name):
		clear_field_error(field_name)
		return true
	var entry: Dictionary = _fields[field_name]
	var rules: Array = entry.get("rules", [])
	if rules.is_empty():
		clear_field_error(field_name)
		return true

	var val: Variant = _read_field_value(entry)
	var err: Variant = OpenUIValidationRules.validate(val, rules)
	if err == null or str(err).is_empty():
		clear_field_error(field_name)
		return true

	var err_str: String = str(err)
	if _errors.get(field_name, "") != err_str:
		_errors[field_name] = err_str
		errors_changed.emit(_errors.duplicate())
	return false

func validate_form() -> bool:
	var next_errors: Dictionary = {}
	for fname in _field_order:
		var field_name: String = str(fname)
		if not _fields.has(field_name):
			continue
		var entry: Dictionary = _fields[field_name]
		var rules: Array = entry.get("rules", [])
		if rules.is_empty():
			continue
		var val: Variant = _read_field_value(entry)
		var err: Variant = OpenUIValidationRules.validate(val, rules)
		if err != null and not str(err).is_empty():
			next_errors[field_name] = str(err)

	if not _dicts_equal(_errors, next_errors):
		_errors = next_errors
		errors_changed.emit(_errors.duplicate())
	return next_errors.is_empty()

func clear_field_error(field_name: String) -> void:
	if _errors.has(field_name):
		_errors.erase(field_name)
		errors_changed.emit(_errors.duplicate())

func clear_all_errors() -> void:
	if not _errors.is_empty():
		_errors.clear()
		errors_changed.emit({})

func get_field_error(field_name: String) -> String:
	return str(_errors.get(field_name, ""))

func get_errors() -> Dictionary:
	return _errors.duplicate()

func has_errors() -> bool:
	return not _errors.is_empty()

func dispose() -> void:
	_fields.clear()
	_field_order.clear()
	_errors.clear()

static func _dicts_equal(a: Dictionary, b: Dictionary) -> bool:
	if a.size() != b.size():
		return false
	for k in a:
		if not b.has(k) or str(a[k]) != str(b[k]):
			return false
	return true
