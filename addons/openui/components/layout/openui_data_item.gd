class_name OpenUIDataItemComponent
extends Control
## Lightweight fallback Control for data-carrier sub-components (TabItem, SelectItem,
## Col, Series, Slice, Point, etc.) in case one is ever rendered standalone.

var _last_props: Dictionary = {}


func _init() -> void:
	visible = false
	custom_minimum_size = Vector2.ZERO


func apply_openui_props(props: Dictionary, _ctx: Variant) -> void:
	_last_props = props
	visible = false
