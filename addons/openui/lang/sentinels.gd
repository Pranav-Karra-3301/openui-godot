class_name OpenUISentinels
extends RefCounted

## Unique RefCounted sentinels to distinguish absent values (UNDEFINED) and
## validation rejections (INVALID) from JSON null or user-supplied values.

class _Sentinel extends RefCounted:
	var label: String
	func _init(p_label: String) -> void:
		label = p_label
	func _to_string() -> String:
		return "<OpenUISentinel:%s>" % label

static var UNDEFINED: RefCounted = null
static var INVALID: RefCounted = null

static func _static_init() -> void:
	UNDEFINED = _Sentinel.new("UNDEFINED")
	INVALID = _Sentinel.new("INVALID")

static func undefined() -> RefCounted:
	if UNDEFINED == null:
		UNDEFINED = _Sentinel.new("UNDEFINED")
	return UNDEFINED

static func invalid() -> RefCounted:
	if INVALID == null:
		INVALID = _Sentinel.new("INVALID")
	return INVALID

static func is_undefined(v: Variant) -> bool:
	return typeof(v) == TYPE_OBJECT and v == undefined()

static func is_invalid(v: Variant) -> bool:
	return typeof(v) == TYPE_OBJECT and v == invalid()
