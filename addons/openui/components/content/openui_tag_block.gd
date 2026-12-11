class_name OpenUITagBlockComponent
extends HFlowContainer
## Wrapping flow container of Tag pills. Accepts both string[] and Tag ElementNode[] items.

const _H = preload("res://addons/openui/components/content/openui_ui_helpers.gd")
const _TagComp = preload("res://addons/openui/components/content/openui_tag.gd")

var _tags: Array = []


func _init() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("h_separation", OpenUITheme.SPACE_XS)
	add_theme_constant_override("v_separation", OpenUITheme.SPACE_XS)


func apply_openui_props(props: Dictionary, ctx: Variant) -> void:
	var raw_tags := _H.as_array(props.get("tags", []))
	var default_size := _H.prop_str(props, "size", "md")

	while _tags.size() > raw_tags.size():
		var old_tag: _TagComp = _tags.pop_back()
		remove_child(old_tag)
		old_tag.queue_free()

	for i in range(raw_tags.size()):
		var tag_ctrl: _TagComp
		if i < _tags.size():
			tag_ctrl = _tags[i]
		else:
			tag_ctrl = _TagComp.new()
			add_child(tag_ctrl)
			_tags.append(tag_ctrl)

		var item: Variant = raw_tags[i]
		if item is OpenUITypes.ElementNode:
			var ep: Dictionary = (item as OpenUITypes.ElementNode).props.duplicate()
			if not ep.has("size") or ep["size"] == null:
				ep["size"] = default_size
			tag_ctrl.apply_openui_props(ep, ctx)
		elif typeof(item) == TYPE_DICTIONARY:
			var dp: Dictionary = (item as Dictionary).duplicate()
			if not dp.has("size") or dp["size"] == null:
				dp["size"] = default_size
			tag_ctrl.apply_openui_props(dp, ctx)
		else:
			tag_ctrl.apply_openui_props({
				"text": _H.format_scalar(item),
				"size": default_size,
				"variant": "neutral",
			}, ctx)
