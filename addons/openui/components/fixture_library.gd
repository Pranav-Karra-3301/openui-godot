class_name OpenUIFixtureLibrary
extends RefCounted

## Native Godot Control implementations for the 12 OpenUI 1.0 conformance fixture
## components (`tests/fixtures/1.0/library.json`) plus the `@Upper(text)` function.
## Used by Level 2 interaction conformance tests and runtime verification tests.

# ─── Component Control Classes ───────────────────────────────────────────────

class FixtureStack extends BoxContainer:
	func _init() -> void:
		vertical = true
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		add_theme_constant_override("separation", OpenUITheme.SPACE_S)

	func apply_openui_props(props: Dictionary, ctx: OpenUIRenderContext) -> void:
		var dir: String = str(props.get("direction", "column"))
		vertical = (dir != "row")
		var children: Array = props.get("children", []) if typeof(props.get("children", null)) == TYPE_ARRAY else []
		ctx.sync_children(self, "children", children)

class FixtureCard extends PanelContainer:
	var title_label: Label
	var body_box: VBoxContainer

	func _init() -> void:
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var outer := VBoxContainer.new()
		outer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		outer.add_theme_constant_override("separation", OpenUITheme.SPACE_S)
		add_child(outer)

		title_label = Label.new()
		title_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		outer.add_child(title_label)

		body_box = VBoxContainer.new()
		body_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		body_box.add_theme_constant_override("separation", OpenUITheme.SPACE_S)
		outer.add_child(body_box)

	func apply_openui_props(props: Dictionary, ctx: OpenUIRenderContext) -> void:
		var t: String = OpenUICoercion.to_js_string_or_empty(props.get("title", ""))
		if title_label.text != t:
			title_label.text = t
		if ctx.theme_tokens != null:
			add_theme_stylebox_override("panel", ctx.theme_tokens.make_panel("card"))
			title_label.add_theme_color_override("font_color", ctx.theme_tokens.text_primary())
			title_label.add_theme_font_size_override("font_size", OpenUITheme.FONT_MD)
		var children: Array = props.get("children", []) if typeof(props.get("children", null)) == TYPE_ARRAY else []
		ctx.sync_children(body_box, "children", children)

class FixtureText extends Label:
	func _init() -> void:
		autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		size_flags_horizontal = Control.SIZE_EXPAND_FILL

	func apply_openui_props(props: Dictionary, ctx: OpenUIRenderContext) -> void:
		var next_text: String = OpenUICoercion.to_js_string_or_empty(props.get("text", ""))
		if text != next_text:
			text = next_text
		var variant: String = str(props.get("variant", "body"))
		add_theme_font_size_override("font_size", OpenUITheme.FONT_LG if variant == "heading" else OpenUITheme.FONT_SM)
		if ctx.theme_tokens != null:
			add_theme_color_override("font_color", ctx.theme_tokens.text_primary())

class FixtureTag extends PanelContainer:
	var label: Label

	func _init() -> void:
		label = Label.new()
		add_child(label)

	func apply_openui_props(props: Dictionary, ctx: OpenUIRenderContext) -> void:
		var next_text: String = OpenUICoercion.to_js_string_or_empty(props.get("text", ""))
		if label.text != next_text:
			label.text = next_text
		var color_name: String = str(props.get("color", "gray"))
		if ctx.theme_tokens != null:
			add_theme_stylebox_override("panel", ctx.theme_tokens.make_tag(color_name))
			label.add_theme_color_override("font_color", ctx.theme_tokens.semantic_text(color_name))

class FixtureMetric extends VBoxContainer:
	var label_node: Label
	var value_node: Label

	func _init() -> void:
		add_theme_constant_override("separation", OpenUITheme.SPACE_2XS)
		label_node = Label.new()
		value_node = Label.new()
		add_child(label_node)
		add_child(value_node)

	func apply_openui_props(props: Dictionary, ctx: OpenUIRenderContext) -> void:
		var lbl: String = OpenUICoercion.to_js_string_or_empty(props.get("label", ""))
		var val_s: String = OpenUICoercion.to_js_string_or_empty(props.get("value", ""))
		if label_node.text != lbl:
			label_node.text = lbl
		if value_node.text != val_s:
			value_node.text = val_s
		if ctx.theme_tokens != null:
			label_node.add_theme_color_override("font_color", ctx.theme_tokens.text_secondary())
			value_node.add_theme_color_override("font_color", ctx.theme_tokens.text_primary())
			value_node.add_theme_font_size_override("font_size", OpenUITheme.FONT_XL)

class FixtureButton extends Button:
	var _label: String = ""
	var _action: Variant = null
	var _form_name: String = ""
	var _form_scope_ref: WeakRef = null
	var _session_ref: WeakRef = null

	func _init() -> void:
		pressed.connect(_on_pressed)

	func apply_openui_props(props: Dictionary, ctx: OpenUIRenderContext) -> void:
		_label = OpenUICoercion.to_js_string_or_empty(props.get("label", ""))
		if text != _label:
			text = _label
		_action = props.get("action", null)
		_form_name = ctx.form_name
		_form_scope_ref = weakref(ctx.form_scope) if ctx.form_scope != null else null
		_session_ref = weakref(ctx.session) if ctx.session != null else null
		var variant: String = str(props.get("variant", "secondary"))
		if ctx.theme_tokens != null:
			add_theme_stylebox_override("normal", ctx.theme_tokens.make_button(variant, "normal"))
			add_theme_stylebox_override("hover", ctx.theme_tokens.make_button(variant, "hover"))
			add_theme_stylebox_override("pressed", ctx.theme_tokens.make_button(variant, "pressed"))

	func _on_pressed() -> void:
		var s: Variant = _session_ref.get_ref() if _session_ref != null else null
		if s == null or s.is_disposed():
			return
		var scope: OpenUIFormScope = _form_scope_ref.get_ref() if _form_scope_ref != null else null
		var validates: bool = OpenUIActionRunner.action_requires_form_validation(_action)
		s.trigger_action(_label, _action, _form_name, scope, validates)

class FixtureForm extends VBoxContainer:
	func _init() -> void:
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		add_theme_constant_override("separation", OpenUITheme.SPACE_S)

	func apply_openui_props(props: Dictionary, ctx: OpenUIRenderContext) -> void:
		var fname: String = OpenUICoercion.to_js_string_or_empty(props.get("name", ""))
		var scope: OpenUIFormScope = ctx.get_or_create_form_scope(fname)
		var children: Array = props.get("children", []) if typeof(props.get("children", null)) == TYPE_ARRAY else []
		ctx.sync_children(self, "children", children, scope, fname)

class FixtureInput extends VBoxContainer:
	var line_edit: LineEdit
	var error_label: Label

	var _field_name: String = ""
	var _updating_from_props: bool = false
	var _set_value: Callable = Callable()
	var _form_scope_ref: WeakRef = null
	var _connected_scope_id: int = 0

	func _init() -> void:
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		add_theme_constant_override("separation", OpenUITheme.SPACE_2XS)

		line_edit = LineEdit.new()
		line_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		line_edit.text_changed.connect(_on_text_changed)
		line_edit.focus_exited.connect(_on_focus_exited)
		add_child(line_edit)

		error_label = Label.new()
		error_label.visible = false
		error_label.add_theme_font_size_override("font_size", OpenUITheme.FONT_XS)
		add_child(error_label)

	func get_line_edit() -> LineEdit:
		return line_edit

	func simulate_type(next_text: String) -> void:
		line_edit.text = next_text
		line_edit.text_changed.emit(next_text)

	func apply_openui_props(props: Dictionary, ctx: OpenUIRenderContext) -> void:
		var prev_field_name: String = _field_name
		_field_name = OpenUICoercion.to_js_string_or_empty(props.get("name", ""))
		var placeholder: String = OpenUICoercion.to_js_string_or_empty(props.get("placeholder", ""))
		var prop_val: Variant = props.get("value", null)
		var rules: Variant = props.get("rules", null)

		var field: Dictionary = ctx.resolve_state_field(_field_name, prop_val, "input", "")
		_set_value = field["set_value"]

		if line_edit.placeholder_text != placeholder:
			line_edit.placeholder_text = placeholder

		var next_text: String = OpenUICoercion.to_js_string_or_empty(field["value"])
		_updating_from_props = true
		if line_edit.text != next_text:
			var prev_caret: int = line_edit.caret_column
			line_edit.text = next_text
			line_edit.caret_column = mini(prev_caret, next_text.length())
		_updating_from_props = false

		# Hook into FormScope for validation & error display
		var prev_scope: OpenUIFormScope = _form_scope_ref.get_ref() if _form_scope_ref != null else null
		if prev_scope != null and (prev_scope != ctx.form_scope or prev_field_name != _field_name):
			if not prev_field_name.is_empty():
				prev_scope.unregister_field(prev_field_name)
			if prev_scope != ctx.form_scope and prev_scope.errors_changed.is_connected(_on_scope_errors_changed):
				prev_scope.errors_changed.disconnect(_on_scope_errors_changed)
				_connected_scope_id = 0

		if ctx.form_scope != null:
			var scope: OpenUIFormScope = ctx.form_scope
			_form_scope_ref = weakref(scope)
			var le_ref: WeakRef = weakref(line_edit)
			ctx.register_form_field(_field_name, rules, func() -> Variant:
				var le: LineEdit = le_ref.get_ref()
				return le.text if le != null and is_instance_valid(le) else ""
			)
			if _connected_scope_id != scope.get_instance_id():
				if not scope.errors_changed.is_connected(_on_scope_errors_changed):
					scope.errors_changed.connect(_on_scope_errors_changed)
				_connected_scope_id = scope.get_instance_id()
			_refresh_error_display(scope.get_field_error(_field_name), ctx.theme_tokens)
		else:
			_form_scope_ref = null
			_connected_scope_id = 0
			_refresh_error_display("", ctx.theme_tokens)

	func _refresh_error_display(err: String, theme_tokens: OpenUITheme = null) -> void:
		error_label.text = err
		error_label.visible = not err.is_empty()
		if theme_tokens != null:
			error_label.add_theme_color_override("font_color", theme_tokens.destructive())
			line_edit.add_theme_stylebox_override("normal", theme_tokens.make_input("error" if not err.is_empty() else "normal"))

	func _on_scope_errors_changed(_errors: Dictionary) -> void:
		var scope: OpenUIFormScope = _form_scope_ref.get_ref() if _form_scope_ref != null else null
		if scope == null:
			return
		_refresh_error_display(scope.get_field_error(_field_name))

	func _on_text_changed(new_text: String) -> void:
		if _updating_from_props:
			return
		if _set_value.is_valid():
			_set_value.call(new_text)
		var scope: OpenUIFormScope = _form_scope_ref.get_ref() if _form_scope_ref != null else null
		if scope != null and not _field_name.is_empty():
			scope.clear_field_error(_field_name)

	func _on_focus_exited() -> void:
		var scope: OpenUIFormScope = _form_scope_ref.get_ref() if _form_scope_ref != null else null
		if scope != null and not _field_name.is_empty():
			scope.validate_field(_field_name)

class FixtureSelect extends VBoxContainer:
	var option_button: OptionButton

	var _field_name: String = ""
	var _values: Array = []
	var _last_options_key: String = ""
	var _updating_from_props: bool = false
	var _set_value: Callable = Callable()

	func _init() -> void:
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		option_button = OptionButton.new()
		option_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		option_button.item_selected.connect(_on_item_selected)
		add_child(option_button)

	func apply_openui_props(props: Dictionary, ctx: OpenUIRenderContext) -> void:
		_field_name = OpenUICoercion.to_js_string_or_empty(props.get("name", ""))
		var items: Array = props.get("items", []) if typeof(props.get("items", null)) == TYPE_ARRAY else []
		var prop_val: Variant = props.get("value", null)
		var field: Dictionary = ctx.resolve_state_field(_field_name, prop_val, "select", "")
		_set_value = field["set_value"]

		var next_options: Array = []
		var next_values: Array = []
		for item in items:
			if OpenUITypes.is_element_node(item):
				var el: OpenUITypes.ElementNode = item
				var v: String = OpenUICoercion.to_js_string_or_empty(el.props.get("value", ""))
				var l: String = OpenUICoercion.to_js_string_or_empty(el.props.get("label", v))
				next_options.append([v, l])
				next_values.append(v)

		var opt_key: String = OpenUICoercion.stable_stringify(next_options)
		_updating_from_props = true
		if opt_key != _last_options_key:
			_last_options_key = opt_key
			_values = next_values
			option_button.clear()
			for pair in next_options:
				option_button.add_item(str(pair[1]))

		var cur_val: String = OpenUICoercion.to_js_string_or_empty(field["value"])
		var target_idx: int = _values.find(cur_val)
		if target_idx >= 0 and option_button.selected != target_idx:
			option_button.select(target_idx)
		_updating_from_props = false

	func _on_item_selected(index: int) -> void:
		if _updating_from_props:
			return
		if index >= 0 and index < _values.size() and _set_value.is_valid():
			_set_value.call(_values[index])

class FixtureDataCarrier extends Label:
	func apply_openui_props(props: Dictionary, _ctx: OpenUIRenderContext) -> void:
		var lbl: String = OpenUICoercion.to_js_string_or_empty(props.get("label", props.get("value", "")))
		if text != lbl:
			text = lbl

class FixtureTable extends VBoxContainer:
	var grid: GridContainer
	var _last_key: String = ""

	func _init() -> void:
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid = GridContainer.new()
		grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		add_child(grid)

	func apply_openui_props(props: Dictionary, ctx: OpenUIRenderContext) -> void:
		var cols: Array = props.get("columns", []) if typeof(props.get("columns", null)) == TYPE_ARRAY else []
		var col_defs: Array = []
		var max_rows: int = 0
		for c in cols:
			if OpenUITypes.is_element_node(c):
				var el: OpenUITypes.ElementNode = c
				var lbl: String = OpenUICoercion.to_js_string_or_empty(el.props.get("label", ""))
				var data: Array = el.props.get("data", []) if typeof(el.props.get("data", null)) == TYPE_ARRAY else []
				col_defs.append({ "label": lbl, "data": data })
				max_rows = maxi(max_rows, data.size())

		var key: String = OpenUICoercion.stable_stringify(col_defs) + "|" + (ctx.theme_tokens.mode if ctx.theme_tokens != null else "dark")
		if key == _last_key:
			return
		_last_key = key

		for ch in grid.get_children():
			grid.remove_child(ch)
			ch.queue_free()

		if col_defs.is_empty():
			return
		grid.columns = col_defs.size()
		for cd in col_defs:
			var hdr := Label.new()
			hdr.text = str(cd["label"])
			if ctx.theme_tokens != null:
				hdr.add_theme_color_override("font_color", ctx.theme_tokens.text_secondary())
			grid.add_child(hdr)
		for r in range(max_rows):
			for cd in col_defs:
				var data: Array = cd["data"]
				var cell := Label.new()
				cell.text = OpenUICoercion.to_js_string_or_empty(data[r]) if r < data.size() else ""
				if ctx.theme_tokens != null:
					cell.add_theme_color_override("font_color", ctx.theme_tokens.text_primary())
				grid.add_child(cell)

# ─── Library Factory ─────────────────────────────────────────────────────────

static func create_from_spec(spec_dict: Dictionary) -> OpenUILibrary:
	var lib := OpenUILibrary.from_spec(spec_dict)
	lib.set_function_impl("Upper", func(fn_args: Dictionary) -> Variant:
		return OpenUICoercion.to_js_string_or_empty(fn_args.get("text", null)).to_upper()
	)
	lib.set_component_factory("Stack", func() -> Control: return FixtureStack.new())
	lib.set_component_factory("Card", func() -> Control: return FixtureCard.new())
	lib.set_component_factory("Text", func() -> Control: return FixtureText.new())
	lib.set_component_factory("Tag", func() -> Control: return FixtureTag.new())
	lib.set_component_factory("Metric", func() -> Control: return FixtureMetric.new())
	lib.set_component_factory("Button", func() -> Control: return FixtureButton.new())
	lib.set_component_factory("Form", func() -> Control: return FixtureForm.new())
	lib.set_component_factory("Input", func() -> Control: return FixtureInput.new())
	lib.set_component_factory("Select", func() -> Control: return FixtureSelect.new())
	lib.set_component_factory("SelectItem", func() -> Control: return FixtureDataCarrier.new())
	lib.set_component_factory("Table", func() -> Control: return FixtureTable.new())
	lib.set_component_factory("Col", func() -> Control: return FixtureDataCarrier.new())
	return lib

static func create_default(fixtures_dir: String = "res://tests/fixtures/1.0") -> OpenUILibrary:
	var path: String = ProjectSettings.globalize_path(fixtures_dir).path_join("library.json")
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return OpenUILibrary.new("Stack", "fixtures")
	var txt: String = f.get_as_text()
	f.close()
	var parsed: Variant = JSON.parse_string(txt)
	if typeof(parsed) != TYPE_DICTIONARY:
		return OpenUILibrary.new("Stack", "fixtures")
	return create_from_spec(parsed as Dictionary)
