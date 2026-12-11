extends SceneTree

## Comprehensive Headless Runtime Verification Suite for openui-godot Layer 2.
## Tests:
##  1. In-place node identity, LineEdit focus/caret/typed text, and ScrollContainer scroll_vertical survival across 40 streaming chunks
##  2. Edit merging in-place (apply_edit_patch) preserving untouched Input identity and user text
##  3. Async Query execution, waitFor dependency chains, $var refetch with stale-while-revalidate, Mutation lifecycle (idle -> loading -> success / error halt), tool-not-found with hint, polling & 20-query cap
##  4. Form validation (required, email, minLength) blocking submit & clearing on valid edit
##  5. Error lifecycle (suppressed during streaming, emitted once at end, deduplicated, cleared on recovery, parse-failed)
##  6. Security (@OpenUrl scheme allowlist blocking javascript:/data:/file: while allowing https:)
##  7. Custom PackedScene component registration, streaming mount, and in-place patching
##  8. Message protocol export_message / restore_message roundtrip with formState & $vars
##  9. Live theme_mode toggling (dark <-> light) preserving node identity

class ScrollAreaWidget extends ScrollContainer:
	var inner_box: VBoxContainer

	func _init() -> void:
		custom_minimum_size = Vector2(360, 120)
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		inner_box = VBoxContainer.new()
		inner_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		inner_box.add_theme_constant_override("separation", 8)
		add_child(inner_box)

	func apply_openui_props(props: Dictionary, ctx: OpenUIRenderContext) -> void:
		var children: Array = props.get("children", []) if typeof(props.get("children", null)) == TYPE_ARRAY else []
		ctx.sync_children(inner_box, "children", children)

class CountingLeafWidget extends Label:
	var apply_count: int = 0

	func apply_openui_props(props: Dictionary, _ctx: OpenUIRenderContext) -> void:
		apply_count += 1
		text = OpenUICoercion.to_js_string_or_empty(props.get("text", ""))

class MultiSlotWidget extends VBoxContainer:
	var header: Label

	func _init() -> void:
		header = Label.new()
		header.text = "STATIC_HEADER"
		add_child(header)

	func apply_openui_props(props: Dictionary, ctx: OpenUIRenderContext) -> void:
		var top_items: Array = props.get("top", []) if typeof(props.get("top", null)) == TYPE_ARRAY else []
		var bot_items: Array = props.get("bottom", []) if typeof(props.get("bottom", null)) == TYPE_ARRAY else []
		ctx.sync_children(self, "top", top_items)
		ctx.sync_children(self, "bottom", bot_items)

class RenderErrorWidget extends Control:
	func apply_openui_props(props: Dictionary, ctx: OpenUIRenderContext) -> void:
		if bool(props.get("fail", false)):
			ctx.report_render_error("simulated render boom")

var _passed: int = 0
var _failed: int = 0
var _current_errors: Array = []

func _initialize() -> void:
	_run_all()

func _expect(cond: bool, msg: String) -> void:
	if not cond:
		_current_errors.append(msg)

func _run_test(test_name: String, fn: Callable) -> void:
	_current_errors = []
	await fn.call()
	await process_frame
	await process_frame
	if _current_errors.is_empty():
		_passed += 1
		print("PASS  %s" % test_name)
	else:
		_failed += 1
		printerr("FAIL  %s" % test_name)
		for e in _current_errors:
			printerr("  - %s" % str(e))

func _make_base_library() -> OpenUILibrary:
	return OpenUIFixtureLibrary.create_default()

func _make_scroll_library() -> OpenUILibrary:
	var base := _make_base_library()
	var ext := base.extend({})
	ext.define_component("ScrollArea", {
		"description": "Scrollable container",
		"props": {
			"children": OpenUILibrary.prop_children(),
		},
		"factory": func() -> Control: return ScrollAreaWidget.new(),
	})
	return ext

func _mount_view(lib: OpenUILibrary) -> OpenUIView:
	var view := OpenUIView.new()
	view.position = Vector2.ZERO
	view.size = Vector2(800, 600)
	view.set_library(lib)
	get_root().add_child(view)
	return view

func _unmount_view(view: OpenUIView) -> void:
	if is_instance_valid(view):
		if view.get_parent() != null:
			view.get_parent().remove_child(view)
		view.free()

func _split_into_chunks(text: String, num_chunks: int) -> Array:
	var out: Array = []
	var total_len: int = text.length()
	var pos: int = 0
	for i in range(num_chunks):
		var target_end: int = int(floor(float(i + 1) * float(total_len) / float(num_chunks)))
		if i == num_chunks - 1:
			target_end = total_len
		out.append(text.substr(pos, target_end - pos))
		pos = target_end
	return out

func _run_all() -> void:
	await _run_test("streaming_40_chunks_preserves_identity_caret_and_scroll", _test_streaming_identity_caret_scroll)
	await _run_test("edit_merge_preserves_untouched_input_identity_and_text", _test_edit_merge_in_place)
	await _run_test("queries_async_waitfor_swr_polling_and_mutations", _test_queries_and_mutations)
	await _run_test("polling_pause_when_hidden_and_20_query_cap", _test_polling_and_cap)
	await _run_test("form_validation_blocks_invalid_and_clears_on_edit", _test_form_validation)
	await _run_test("error_lifecycle_streaming_dedup_recovery_parse_failed", _test_error_lifecycle)
	await _run_test("security_open_url_scheme_allowlist", _test_security_open_url)
	await _run_test("custom_packed_scene_component_mounts_and_patches_in_place", _test_custom_packed_scene)
	await _run_test("message_protocol_export_and_restore_roundtrip", _test_message_protocol_roundtrip)
	await _run_test("theme_mode_toggle_preserves_node_identity", _test_theme_toggle)
	await _run_test("openui_view_reparent_survival_and_session_remount", _test_view_reparent_survival)
	await _run_test("sibling_insertion_before_focused_required_input", _test_sibling_insertion_before_focused_required_input)
	await _run_test("ternary_switching_parent_around_required_input", _test_ternary_switching_parent_around_required_input)
	await _run_test("restored_state_user_edit_survives_edit_patch_and_framed_end", _test_restored_state_user_edit_and_framed_end)
	await _run_test("query_manager_tool_call_opt_in_and_cache_leak_prevention", _test_query_manager_leak_prevention)
	await _run_test("program_replacement_aborts_in_flight_mutation_followups", _test_program_replacement_aborts_mutation)
	await _run_test("structural_skip_multi_slot_ordering_and_deferred_render_error", _test_structural_skip_slots_and_render_error)

	await process_frame
	await process_frame

	print("")
	print("=== OpenUI Godot Runtime Test Summary ===")
	print("Tests: %d/%d passed (%d failed)" % [_passed, _passed + _failed, _failed])
	quit(0 if _failed == 0 else 1)

# ─── Test 1: 40-Chunk Streaming Identity, Caret & Scroll Survival ────────────

func _test_streaming_identity_caret_scroll() -> void:
	var lib := _make_scroll_library()
	var view := _mount_view(lib)

	# Build a multi-section program where Form/Input & ScrollArea appear in the first half,
	# and additional Cards/Metrics stream in the second half.
	var scroll_items: PackedStringArray = PackedStringArray()
	for i in range(18):
		scroll_items.append('Text("Scroll row %d with enough text to ensure tall scroll content height")' % i)

	var first_half: String = "\n".join(PackedStringArray([
		'$draft = ""',
		'root = Stack([frm, scroller, tail1, tail2, tail3])',
		'frm = Form("notes", [noteInput])',
		'noteInput = Input("note", "Write a note", $draft)',
		'scroller = ScrollArea([%s])' % ", ".join(scroll_items),
	]))
	var second_half: String = "\n" + "\n".join(PackedStringArray([
		'tail1 = Card("Streamed Card 1", [Text("Arrived in later chunks"), Tag("Live", "green")])',
		'tail2 = Card("Streamed Card 2", [Metric("Throughput", 98.6), Text("Still streaming cleanly")])',
		'tail3 = Card("Streamed Card 3", [Text("Final section mounted after chunk 40")])',
	]))

	var chunks_a: Array = _split_into_chunks(first_half, 20)
	var chunks_b: Array = _split_into_chunks(second_half, 20)
	_expect(chunks_a.size() + chunks_b.size() == 40, "expected 40 total chunks")

	# Stream first 20 chunks (testing frame coalescing on some chunks and flush_now on others)
	for i in range(chunks_a.size()):
		view.append_chunk(str(chunks_a[i]))
		if i % 4 == 3:
			await process_frame
		else:
			view.flush_now()
	view.flush_now()
	await process_frame
	await process_frame

	var input_ctrl: Control = view.find_control_by_statement_id("noteInput")
	var scroll_ctrl: Control = view.find_control_by_statement_id("scroller")
	_expect(input_ctrl != null, "noteInput should be mounted midway through streaming")
	_expect(scroll_ctrl != null, "scroller should be mounted midway through streaming")
	if input_ctrl == null or scroll_ctrl == null:
		_unmount_view(view)
		return

	var line_edit: LineEdit = input_ctrl.call("get_line_edit")
	var scroll: ScrollContainer = scroll_ctrl as ScrollContainer
	var orig_input_id: int = line_edit.get_instance_id()
	var orig_scroll_id: int = scroll.get_instance_id()

	# User types midway through streaming and places caret at column 5, scrolls to 120
	line_edit.grab_focus()
	input_ctrl.call("simulate_type", "hello world")
	line_edit.caret_column = 5
	scroll.scroll_vertical = 120
	await process_frame

	_expect(line_edit.text == "hello world", "mid-stream typed text should be 'hello world'")
	_expect(line_edit.caret_column == 5, "mid-stream caret_column should be 5")
	_expect(scroll.scroll_vertical == 120, "mid-stream scroll_vertical should be 120, got %d" % scroll.scroll_vertical)

	# Stream remaining 20 chunks and finish stream
	for i in range(chunks_b.size()):
		view.append_chunk(str(chunks_b[i]))
		if i % 5 == 4:
			await process_frame
		else:
			view.flush_now()
	view.finish_stream()
	await process_frame

	var post_input_ctrl: Control = view.find_control_by_statement_id("noteInput")
	var post_scroll_ctrl: Control = view.find_control_by_statement_id("scroller")
	var tail3_ctrl: Control = view.find_control_by_statement_id("tail3")
	_expect(post_input_ctrl != null, "noteInput should remain mounted after finish_stream")
	_expect(post_scroll_ctrl != null, "scroller should remain mounted after finish_stream")
	_expect(tail3_ctrl != null, "tail3 from later chunks should now be mounted")

	if post_input_ctrl != null and post_scroll_ctrl != null:
		var post_le: LineEdit = post_input_ctrl.call("get_line_edit")
		var post_scroll: ScrollContainer = post_scroll_ctrl as ScrollContainer
		_expect(post_le.get_instance_id() == orig_input_id, "LineEdit instance ID must NOT change across streaming")
		_expect(post_le.text == "hello world", "LineEdit text must survive streaming, got '%s'" % post_le.text)
		_expect(post_le.caret_column == 5, "LineEdit caret_column must stay 5, got %d" % post_le.caret_column)
		_expect(post_scroll.get_instance_id() == orig_scroll_id, "ScrollContainer instance ID must NOT change across streaming")
		_expect(post_scroll.scroll_vertical == 120, "ScrollContainer scroll_vertical must stay 120, got %d" % post_scroll.scroll_vertical)

	_unmount_view(view)

# ─── Test 2: Edit Merge In-Place ─────────────────────────────────────────────

func _test_edit_merge_in_place() -> void:
	var lib := _make_base_library()
	var view := _mount_view(lib)

	var initial: String = "\n".join(PackedStringArray([
		'root = Stack([search, summary])',
		'search = Input("q", "Search...")',
		'summary = Card("Original Title", [Text("Original Body")])',
	]))
	view.set_source(initial, false)
	await process_frame

	var search_ctrl: Control = view.find_control_by_statement_id("search")
	var summary_ctrl: Control = view.find_control_by_statement_id("summary")
	_expect(search_ctrl != null and summary_ctrl != null, "initial controls mounted")
	if search_ctrl == null or summary_ctrl == null:
		_unmount_view(view)
		return

	var le: LineEdit = search_ctrl.call("get_line_edit")
	var orig_le_id: int = le.get_instance_id()
	var orig_card_id: int = summary_ctrl.get_instance_id()
	search_ctrl.call("simulate_type", "draft notes")
	le.caret_column = 5

	# Apply edit patch replacing ONLY `summary`
	view.apply_edit_patch('summary = Card("Updated Title", [Text("Patched Body")])')
	await process_frame

	var post_search: Control = view.find_control_by_statement_id("search")
	var post_summary: Control = view.find_control_by_statement_id("summary")
	_expect(post_search != null and post_summary != null, "controls remain mounted after edit patch")
	if post_search != null and post_summary != null:
		var post_le: LineEdit = post_search.call("get_line_edit")
		_expect(post_le.get_instance_id() == orig_le_id, "untouched LineEdit instance ID must survive edit merge")
		_expect(post_le.text == "draft notes", "untouched user typed text must survive edit merge, got '%s'" % post_le.text)
		_expect(post_le.caret_column == 5, "untouched caret_column must survive edit merge")
		_expect(post_summary.get_instance_id() == orig_card_id, "patched Card should update in place")
		var title_lbl: Label = post_summary.get("title_label")
		_expect(title_lbl != null and title_lbl.text == "Updated Title", "patched Card title should be 'Updated Title'")

	_unmount_view(view)

# ─── Test 3: Queries (Async, waitFor, SWR, tool-not-found) & Mutations ───────

func _test_queries_and_mutations() -> void:
	var lib := _make_base_library()
	var view := _mount_view(lib)

	var seen_events: Array = []
	var seen_errors_box: Array = [[]]
	view.action_triggered.connect(func(ev: Dictionary) -> void: seen_events.append(ev))
	view.errors_changed.connect(func(errs: Array) -> void: seen_errors_box[0] = errs)

	var user_fetches: Array = [0]
	var orders_calls: Array = []
	var release_second_orders: Array = [false]
	var release_mutation: Array = [false]

	view.register_tool("getUser", func(_args: Dictionary) -> Variant:
		user_fetches[0] = int(user_fetches[0]) + 1
		await process_frame
		return { "id": 42, "name": "Ada" }
	)
	view.register_tool("getOrders", func(args: Dictionary) -> Variant:
		orders_calls.append(args.duplicate(true))
		var status_val: String = str(args.get("status", "open"))
		if status_val == "closed":
			# Hold in flight so we can observe stale-while-revalidate!
			while not bool(release_second_orders[0]):
				await process_frame
			return { "items": ["Order-C1", "Order-C2", "Order-C3"] }
		await process_frame
		return { "items": ["Order-A1"] }
	)
	view.register_tool("saveOrder", func(args: Dictionary) -> Variant:
		while not bool(release_mutation[0]):
			await process_frame
		if bool(args.get("fail", false)):
			return OpenUIQueryManager.make_tool_error("disk full")
		return { "savedId": 99 }
	)

	var prog: String = "\n".join(PackedStringArray([
		'$status = "open"',
		'$shouldFail = false',
		'root = Stack([statusTxt, countMetric, mutTxt, setClosedBtn, saveBtn, failBtn])',
		'user = Query("getUser", {}, {id: 0, name: "Loading"})',
		'orders = Query("getOrders", {userId: user.id, status: $status}, {items: []})',
		'missing = Query("nonExistentTool", {}, {ok: false})',
		'saveMut = Mutation("saveOrder", {fail: $shouldFail})',
		'statusTxt = Text("User: " + user.name)',
		'countMetric = Metric("Orders", @Count(orders.items))',
		'mutTxt = Text("Mut: " + saveMut.status)',
		'setClosedBtn = Button("Close", @Set($status, "closed"))',
		'saveBtn = Button("Save", Action([@Run(saveMut), @ToAssistant("Saved ok")]))',
		'failBtn = Button("Fail", Action([@Set($shouldFail, true), @Run(saveMut), @ToAssistant("Should not run")]))',
	]))

	view.set_source(prog, false)
	# Immediately after set_source, async getUser is in flight, so orders must be waiting (0 calls yet)
	_expect(int(user_fetches[0]) == 1, "getUser should start immediately, got %d" % int(user_fetches[0]))
	_expect(orders_calls.is_empty(), "orders must waitFor getUser before calling getOrders")

	# Wait for getUser -> waitFor triggers getOrders -> getOrders settles
	for _i in range(6):
		await process_frame

	_expect(orders_calls.size() == 1, "getOrders should have run once after getUser resolved, got %d" % orders_calls.size())
	if orders_calls.size() >= 1:
		_expect(int(orders_calls[0].get("userId", -1)) == 42, "getOrders should receive userId=42 from chained query")
	var status_lbl: Label = view.find_control_by_statement_id("statusTxt") as Label
	_expect(status_lbl != null and status_lbl.text == "User: Ada", "UI should render resolved query user.name")
	var qm: OpenUIQueryManager = view.get_query_manager()
	var orders_res: Variant = qm.get_result("orders")
	_expect(typeof(orders_res) == TYPE_DICTIONARY and (orders_res["items"] as Array).size() == 1, "orders result should have 1 item")

	# Check tool-not-found error with Available tools hint
	var found_not_found: bool = false
	for err in (seen_errors_box[0] as Array):
		var oe: OpenUITypes.OpenUIError = err
		if oe.code == "tool-not-found" and oe.tool_name == "nonExistentTool":
			found_not_found = true
			_expect(oe.hint.contains("getUser"), "tool-not-found hint should list available tools, got '%s'" % oe.hint)
	_expect(found_not_found, "unregistered query tool must emit tool-not-found error")

	# Trigger $status = "closed" -> refetch with stale-while-revalidate!
	var close_btn: BaseButton = view.find_control_by_statement_id("setClosedBtn") as BaseButton
	close_btn.pressed.emit()
	await process_frame

	_expect(qm.is_loading("orders"), "orders should be loading while second fetch is in flight")
	var swr_val: Variant = qm.get_result("orders")
	_expect(
		typeof(swr_val) == TYPE_DICTIONARY and (swr_val["items"] as Array) == ["Order-A1"],
		"stale-while-revalidate must keep previous fetched data while refetching, got %s" % str(swr_val)
	)

	# Release second fetch
	release_second_orders[0] = true
	for _i in range(4):
		await process_frame

	_expect(not qm.is_loading("orders"), "orders should finish loading")
	var fresh_val: Variant = qm.get_result("orders")
	_expect(
		typeof(fresh_val) == TYPE_DICTIONARY and (fresh_val["items"] as Array).size() == 3,
		"orders should update to 3 items after refetch completes"
	)

	# Test Mutation lifecycle: idle -> loading -> success
	_expect(str(qm.get_mutation_result("saveMut")["status"]) == "idle", "mutation starts idle")
	var save_btn: BaseButton = view.find_control_by_statement_id("saveBtn") as BaseButton
	save_btn.pressed.emit()
	await process_frame
	_expect(str(qm.get_mutation_result("saveMut")["status"]) == "loading", "mutation must enter loading state while in flight")
	_expect(seen_events.is_empty(), "@ToAssistant must wait until @Run(mutation) completes")

	release_mutation[0] = true
	for _i in range(4):
		await process_frame
	_expect(str(qm.get_mutation_result("saveMut")["status"]) == "success", "mutation should become success")
	_expect(OpenUICoercion.deep_equal(qm.get_mutation_result("saveMut")["data"], { "savedId": 99 }), "mutation data should be {savedId: 99}")
	_expect(seen_events.size() == 1 and seen_events[0]["humanFriendlyMessage"] == "Saved ok", "@ToAssistant should fire after mutation succeeds")

	# Test Mutation failure HALTS remaining steps in Action([...])
	var fail_btn: BaseButton = view.find_control_by_statement_id("failBtn") as BaseButton
	fail_btn.pressed.emit()
	for _i in range(4):
		await process_frame
	_expect(str(qm.get_mutation_result("saveMut")["status"]) == "error", "failed mutation should have status='error'")
	_expect(seen_events.size() == 1, "failed mutation MUST halt subsequent @ToAssistant step in Action plan")

	_unmount_view(view)

# ─── Test 4: Polling Clamping, Pause When Hidden & 20-Query Cap ──────────────

func _test_polling_and_cap() -> void:
	var lib := _make_base_library()
	var view := _mount_view(lib)
	var poll_hits: Array = [0]
	view.register_tool("ping", func(args: Dictionary) -> Variant:
		poll_hits[0] = int(poll_hits[0]) + 1
		return { "n": int(poll_hits[0]), "id": args.get("id", 0) }
	)

	# 21 polling queries (interval 0.2 should clamp to 1.0s; 21st should emit size-limit)
	var lines: PackedStringArray = PackedStringArray()
	var refs: PackedStringArray = PackedStringArray()
	for i in range(21):
		lines.append('q%d = Query("ping", {id: %d}, {n: 0}, 0.2)' % [i, i])
		refs.append('Text("q%d=" + q%d.n)' % [i, i])
	lines.insert(0, "root = Stack([%s])" % ", ".join(refs))

	var last_errors_box: Array = [[]]
	view.errors_changed.connect(func(errs: Array) -> void: last_errors_box[0] = errs)
	view.set_source("\n".join(lines), false)
	await process_frame

	_expect(int(poll_hits[0]) == 21, "all 21 queries should execute initial fetch, got %d" % int(poll_hits[0]))
	var has_size_limit: bool = false
	for e in (last_errors_box[0] as Array):
		if (e as OpenUITypes.OpenUIError).code == "size-limit":
			has_size_limit = true
	_expect(has_size_limit, "more than 20 polling queries must report size-limit error")

	# Tick while hidden -> must NOT poll!
	var hits_before: int = int(poll_hits[0])
	view.session.tick_polling(5.0, false)
	_expect(int(poll_hits[0]) == hits_before, "polling must pause when view is hidden")

	# Tick 0.5s while visible -> clamped to 1.0s so must NOT poll yet
	view.session.tick_polling(0.5, true)
	_expect(int(poll_hits[0]) == hits_before, "0.2s interval must be clamped to >= 1.0s")

	# Tick another 0.6s (total 1.1s >= 1.0s) -> exactly 20 polling queries refetch (NOT 21!)
	view.session.tick_polling(0.6, true)
	_expect(int(poll_hits[0]) == hits_before + 20, "exactly 20 capped queries should poll after 1.1s, got delta %d" % (int(poll_hits[0]) - hits_before))

	_unmount_view(view)

# ─── Test 5: Form Validation ─────────────────────────────────────────────────

func _test_form_validation() -> void:
	var lib := _make_base_library()
	var view := _mount_view(lib)

	var events: Array = []
	view.action_triggered.connect(func(ev: Dictionary) -> void: events.append(ev))

	var prog: String = "\n".join(PackedStringArray([
		'root = Stack([Form("signup", [email, pass, submit])])',
		'email = Input("email", "Email", null, {required: true, email: true})',
		'pass = Input("password", "Password", null, {required: true, minLength: 6})',
		'submit = Button("Submit", Action([@ToAssistant("Submitted")]), "primary")',
	]))
	view.set_source(prog, false)
	await process_frame

	var email_ctrl: Control = view.find_control_by_statement_id("email")
	var pass_ctrl: Control = view.find_control_by_statement_id("pass")
	var submit_btn: BaseButton = view.find_control_by_statement_id("submit") as BaseButton
	_expect(email_ctrl != null and pass_ctrl != null and submit_btn != null, "form controls should mount")

	# 1. Click submit while empty -> blocked!
	submit_btn.pressed.emit()
	await process_frame
	_expect(events.is_empty(), "invalid empty form must block submit action")
	var email_err_lbl: Label = email_ctrl.get("error_label")
	var pass_err_lbl: Label = pass_ctrl.get("error_label")
	_expect(email_err_lbl != null and email_err_lbl.visible and not email_err_lbl.text.is_empty(), "email required error must display")
	_expect(pass_err_lbl != null and pass_err_lbl.visible and not pass_err_lbl.text.is_empty(), "password required error must display")

	# 2. Type invalid email + too-short password -> still blocked!
	email_ctrl.call("simulate_type", "not-an-email")
	pass_ctrl.call("simulate_type", "123")
	submit_btn.pressed.emit()
	await process_frame
	_expect(events.is_empty(), "invalid email/minLength must block submit")
	_expect(email_err_lbl.text.to_lower().contains("email"), "email error should mention email, got '%s'" % email_err_lbl.text)
	_expect(pass_err_lbl.text.contains("6"), "password error should mention minLength 6, got '%s'" % pass_err_lbl.text)

	# 3. Type valid email -> error clears immediately!
	email_ctrl.call("simulate_type", "alice@example.com")
	_expect(not email_err_lbl.visible and email_err_lbl.text.is_empty(), "typing valid text should clear field error")

	# 4. Type valid password -> submit succeeds!
	pass_ctrl.call("simulate_type", "secret99")
	submit_btn.pressed.emit()
	await process_frame
	_expect(events.size() == 1, "valid form must fire submit event")
	if events.size() == 1:
		_expect(events[0]["formName"] == "signup", "event formName must be 'signup'")
		_expect(events[0]["humanFriendlyMessage"] == "Submitted", "event message must be 'Submitted'")

	_unmount_view(view)

# ─── Test 6: Error Lifecycle ─────────────────────────────────────────────────

func _test_error_lifecycle() -> void:
	var lib := _make_base_library()
	var view := _mount_view(lib)

	var emissions: Array = []
	view.errors_changed.connect(func(errs: Array) -> void:
		var codes: Array = []
		for e in errs:
			codes.append((e as OpenUITypes.OpenUIError).code)
		emissions.append(codes)
	)

	# 1. Stream invalid component -> suppressed during streaming!
	view.append_chunk('root = Stack([')
	view.flush_now()
	view.append_chunk('FakeWidget("oops")])')
	view.flush_now()
	_expect(emissions.is_empty(), "errors must be suppressed while streaming, got %s" % str(emissions))

	# 2. Finish stream -> emitted ONCE
	view.finish_stream()
	_expect(emissions.size() == 1, "errors must emit once when stream ends, got %d" % emissions.size())
	_expect(emissions.size() >= 1 and (emissions[0] as Array).has("unknown-component"), "should report unknown-component")

	# 3. Identical re-render -> deduplicated (no new emission)
	view.set_source('root = Stack([FakeWidget("oops")])', false)
	_expect(emissions.size() == 1, "identical settled errors must be deduplicated, got %d emissions" % emissions.size())

	# 4. Start new stream -> emits [] immediately to clear stale errors while streaming
	view.set_source('root = Stack([Text("Recovering', true)
	_expect(emissions.size() == 2 and (emissions[1] as Array).is_empty(), "starting new stream must emit [] to clear prior errors, got %s" % str(emissions))

	# 5. Finish stream cleanly -> recovers with []
	view.append_chunk('")])')
	view.finish_stream()
	var last_codes: Array = emissions[emissions.size() - 1]
	_expect(last_codes.is_empty(), "recovered valid program must have empty errors")

	# 6. Non-empty unparseable text -> reports parse-failed
	view.set_source("not valid openui at all ???", false)
	var latest: Array = emissions[emissions.size() - 1]
	_expect(latest.has("parse-failed"), "non-empty text with 0 statements must report parse-failed, got %s" % str(latest))

	_unmount_view(view)

# ─── Test 7: Security (@OpenUrl Allowlist) ───────────────────────────────────

func _test_security_open_url() -> void:
	var lib := _make_base_library()
	var view := _mount_view(lib)

	var events: Array = []
	view.action_triggered.connect(func(ev: Dictionary) -> void: events.append(ev))

	var prog: String = "\n".join(PackedStringArray([
		'root = Stack([b1, b2, b3, b4])',
		'b1 = Button("JS", @OpenUrl("javascript:alert(1)"))',
		'b2 = Button("Data", @OpenUrl("data:text/html,<script>alert(1)</script>"))',
		'b3 = Button("File", @OpenUrl("file:///etc/passwd"))',
		'b4 = Button("Safe", @OpenUrl("https://openui.com/docs"))',
	]))
	view.set_source(prog, false)
	await process_frame

	for bid in ["b1", "b2", "b3", "b4"]:
		var btn: BaseButton = view.find_control_by_statement_id(bid) as BaseButton
		_expect(btn != null, "button %s should mount" % bid)
		if btn != null:
			btn.pressed.emit()
	await process_frame

	_expect(events.size() == 1, "only https URL should emit open_url, got %d events: %s" % [events.size(), str(events)])
	if events.size() == 1:
		_expect(events[0]["type"] == "open_url", "event type must be open_url")
		_expect(events[0]["params"]["url"] == "https://openui.com/docs", "allowed URL must match")

	_unmount_view(view)

# ─── Test 8: Custom PackedScene Component ────────────────────────────────────

func _test_custom_packed_scene() -> void:
	# Dynamically build and pack a custom PanelContainer PackedScene with apply_openui_props
	var script := GDScript.new()
	script.source_code = """extends PanelContainer

func apply_openui_props(props: Dictionary, _ctx: OpenUIRenderContext) -> void:
	var title_lbl: Label = get_node("Box/Title") as Label
	var badge_lbl: Label = get_node("Box/Badge") as Label
	title_lbl.text = OpenUICoercion.to_js_string_or_empty(props.get("title", ""))
	badge_lbl.text = OpenUICoercion.to_js_string_or_empty(props.get("badge", ""))
"""
	var compile_err: int = script.reload()
	_expect(compile_err == OK, "custom GDScript for PackedScene must compile")

	var template := PanelContainer.new()
	template.name = "HeroBanner"
	template.set_script(script)
	var box := VBoxContainer.new()
	box.name = "Box"
	template.add_child(box)
	box.owner = template
	var t_lbl := Label.new()
	t_lbl.name = "Title"
	box.add_child(t_lbl)
	t_lbl.owner = template
	var b_lbl := Label.new()
	b_lbl.name = "Badge"
	box.add_child(b_lbl)
	b_lbl.owner = template

	var packed := PackedScene.new()
	var pack_err: int = packed.pack(template)
	template.free()
	_expect(pack_err == OK, "PackedScene.pack should succeed")

	var lib := _make_base_library().extend({})
	lib.register_scene("HeroBanner", packed, {
		"description": "Custom banner PackedScene",
		"props": {
			"title": OpenUILibrary.prop_string(),
			"badge": OpenUILibrary.prop_string({ "optional": true }),
		},
	})

	var view := _mount_view(lib)
	view.append_chunk('root = Stack([hero])\nhero = HeroBanner("Launch Day", "v1.0")')
	view.finish_stream()
	await process_frame

	var hero_ctrl: Control = view.find_control_by_statement_id("hero")
	_expect(hero_ctrl != null and hero_ctrl is PanelContainer, "HeroBanner PackedScene should mount")
	if hero_ctrl != null:
		var orig_id: int = hero_ctrl.get_instance_id()
		var mounted_title: Label = hero_ctrl.get_node("Box/Title") as Label
		var mounted_badge: Label = hero_ctrl.get_node("Box/Badge") as Label
		_expect(mounted_title.text == "Launch Day", "initial PackedScene title should be 'Launch Day'")
		_expect(mounted_badge.text == "v1.0", "initial PackedScene badge should be 'v1.0'")

		# Patch in place!
		view.apply_edit_patch('hero = HeroBanner("Launch Day 2", "v2.0")')
		await process_frame
		var patched_hero: Control = view.find_control_by_statement_id("hero")
		_expect(patched_hero != null and patched_hero.get_instance_id() == orig_id, "PackedScene component must patch in place with same instance ID")
		if patched_hero != null:
			_expect((patched_hero.get_node("Box/Title") as Label).text == "Launch Day 2", "patched title should be 'Launch Day 2'")
			_expect((patched_hero.get_node("Box/Badge") as Label).text == "v2.0", "patched badge should be 'v2.0'")

	_unmount_view(view)

# ─── Test 9: Message Protocol Export & Restore Roundtrip ─────────────────────

func _test_message_protocol_roundtrip() -> void:
	var lib := _make_base_library()
	var view1 := _mount_view(lib)

	var prog: String = "\n".join(PackedStringArray([
		'$count = 1',
		'root = Stack([inc, Form("prefs", [nick]), Text("Count: " + $count)])',
		'inc = Button("Inc", @Set($count, $count + 1))',
		'nick = Input("nick", "Nickname")',
	]))
	view1.set_source(prog, false)
	await process_frame

	(view1.find_control_by_statement_id("inc") as BaseButton).pressed.emit()
	(view1.find_control_by_statement_id("inc") as BaseButton).pressed.emit()
	view1.find_control_by_statement_id("nick").call("simulate_type", "godot_dev")
	await process_frame

	var exported: String = view1.export_message(true)
	_expect(exported.contains("]]>openui:content"), "exported message must contain content marker")
	_expect(exported.contains("]]>openui:context"), "exported message must contain context marker")
	_expect(exported.contains("]]>openui:end"), "exported message must contain end marker")
	_unmount_view(view1)

	var view2 := _mount_view(lib)
	view2.restore_message(exported)
	await process_frame

	_expect(int(view2.get_store().get_val("$count")) == 3, "restored $count must be 3, got %s" % str(view2.get_store().get_val("$count")))
	var nick_ctrl: Control = view2.find_control_by_statement_id("nick")
	_expect(nick_ctrl != null, "restored nick Input should mount")
	if nick_ctrl != null:
		var le: LineEdit = nick_ctrl.call("get_line_edit")
		_expect(le.text == "godot_dev", "restored form Input text must be 'godot_dev', got '%s'" % le.text)

	_unmount_view(view2)

# ─── Test 10: Live Theme Mode Toggle ─────────────────────────────────────────

func _test_theme_toggle() -> void:
	var lib := _make_base_library()
	var view := _mount_view(lib)
	view.set_source('root = Stack([card])\ncard = Card("Theme Test", [Text("Hello")])', false)
	await process_frame

	var card_ctrl: Control = view.find_control_by_statement_id("card")
	_expect(card_ctrl != null, "card should mount")
	var orig_id: int = card_ctrl.get_instance_id() if card_ctrl != null else 0

	view.theme_mode = "light"
	await process_frame
	var card_after: Control = view.find_control_by_statement_id("card")
	_expect(view.session.theme_tokens.is_light(), "theme tokens should switch to light")
	_expect(card_after != null and card_after.get_instance_id() == orig_id, "theme toggle must preserve node identity in place")

	_unmount_view(view)

# ─── Test 11 [Mandatory #2]: OpenUIView Reparent Survival ────────────────────

func _test_view_reparent_survival() -> void:
	var lib := _make_base_library()
	var parent_a := Control.new()
	var parent_b := Control.new()
	parent_a.size = Vector2(800, 600)
	parent_b.size = Vector2(800, 600)
	get_root().add_child(parent_a)
	get_root().add_child(parent_b)

	var view := OpenUIView.new()
	view.size = Vector2(800, 600)
	view.set_library(lib)
	parent_a.add_child(view)

	view.set_source('$count = 1\nroot = Stack([lbl])\nlbl = Text("Count: " + $count)', false)
	await process_frame

	var lbl_before: Label = view.find_control_by_statement_id("lbl") as Label
	_expect(lbl_before != null and lbl_before.text == "Count: 1", "initial label should render 'Count: 1'")
	var orig_lbl_id: int = lbl_before.get_instance_id() if lbl_before != null else 0

	# Reparent OpenUIView from parent_a -> parent_b!
	view.reparent(parent_b)
	await process_frame

	_expect(not view.session.is_disposed(), "reparent() must NOT dispose session")
	_expect(view.session.is_active, "session must resume active after reparent()")

	# Mutate $state after reparent and verify Label updates live!
	view.session.write_state_var("$count", 42)
	await process_frame

	var lbl_after: Label = view.find_control_by_statement_id("lbl") as Label
	_expect(lbl_after != null and lbl_after.get_instance_id() == orig_lbl_id, "Label instance must survive reparent")
	_expect(lbl_after != null and lbl_after.text == "Count: 42", "Label must update live to 'Count: 42' after reparent, got '%s'" % (lbl_after.text if lbl_after != null else "null"))

	# Also verify explicit dispose() + remount on session reconnects signals cleanly
	var remount_box := VBoxContainer.new()
	parent_b.add_child(remount_box)
	var sess := OpenUISession.new(lib)
	sess.mount(remount_box)
	sess.set_source('$v = "a"\nroot = Stack([t])\nt = Text($v)', false)
	sess.dispose(true)
	sess.mount(remount_box)
	sess.set_source('$v = "b"\nroot = Stack([t])\nt = Text($v)', false)
	sess.write_state_var("$v", "c")
	var t_lbl: Label = sess.find_control_by_statement_id("t") as Label
	_expect(t_lbl != null and t_lbl.text == "c", "remounted session must reconnect store.changed and update live")
	sess.dispose(true)

	view.dispose(true)
	parent_a.get_parent().remove_child(parent_a)
	parent_b.get_parent().remove_child(parent_b)
	parent_a.free()
	parent_b.free()

# ─── Test 12 [Mandatory #3]: Sibling Insertion Before Focused Required Input ─

func _test_sibling_insertion_before_focused_required_input() -> void:
	var lib := OpenUIStandardLibrary.create()
	var view := _mount_view(lib)

	var events: Array = []
	view.action_triggered.connect(func(ev: Dictionary) -> void: events.append(ev))

	var initial: String = "\n".join(PackedStringArray([
		'root = Stack([frm])',
		'frm = Form("signup", [submitBtn], [emailField])',
		'emailField = FormControl("Email", emailInput)',
		'emailInput = Input("email", "you@example.com", "email", {required: true, email: true})',
		'submitBtn = Button("Submit", Action([@ToAssistant("Submitted")]), "primary")',
	]))
	view.set_source(initial, false)
	await process_frame

	var email_ctrl: Control = view.find_control_by_statement_id("emailInput")
	var frm_ctrl: Control = view.find_control_by_statement_id("frm")
	_expect(email_ctrl != null and email_ctrl is LineEdit, "StandardLibrary Input should mount as LineEdit")
	if email_ctrl == null or not (email_ctrl is LineEdit):
		_unmount_view(view)
		return

	var le: LineEdit = email_ctrl as LineEdit
	var orig_le_id: int = le.get_instance_id()
	le.grab_focus()
	await process_frame
	_expect(le.has_focus(), "LineEdit should have focus before sibling insertion")

	# Apply edit patch inserting a new FormControl BEFORE emailField!
	var patch: String = "\n".join(PackedStringArray([
		'frm = Form("signup", [submitBtn], [nameField, emailField])',
		'nameField = FormControl("Name", Input("name", "Your name"))',
	]))
	view.apply_edit_patch(patch)
	await process_frame

	var post_email: Control = view.find_control_by_statement_id("emailInput")
	var post_name: Control = view.find_control_by_statement_id("nameField")
	var submit_btn: BaseButton = view.find_control_by_statement_id("submitBtn") as BaseButton
	_expect(post_name != null, "inserted FormControl should mount")
	_expect(post_email != null and post_email.get_instance_id() == orig_le_id, "SAME LineEdit instance ID must survive sibling insertion before it")
	if post_email is LineEdit:
		_expect((post_email as LineEdit).has_focus(), "focus on LineEdit must survive sibling insertion before it")

	# Verify validate_form() STILL returns false and submit is blocked!
	var frm_shadow: OpenUINodeTree.ShadowNode = _find_shadow_by_control(view.session.node_tree.get_root_shadow(), frm_ctrl)
	_expect(frm_shadow != null and frm_shadow.form_scope != null, "Form shadow should have FormScope")
	if frm_shadow != null and frm_shadow.form_scope != null:
		_expect(frm_shadow.form_scope.validate_form() == false, "validate_form() MUST still return false for empty required email after sibling insertion")

	submit_btn.pressed.emit()
	await process_frame
	_expect(events.is_empty(), "submit MUST remain blocked when required email is empty after sibling insertion")

	_unmount_view(view)

func _find_shadow_by_control(shadow: OpenUINodeTree.ShadowNode, ctrl: Control) -> OpenUINodeTree.ShadowNode:
	if shadow == null:
		return null
	if shadow.control == ctrl:
		return shadow
	for sk in shadow.slot_order:
		var sm: Dictionary = shadow.child_slots.get(sk, {})
		for ch in sm.values():
			var found: OpenUINodeTree.ShadowNode = _find_shadow_by_control(ch as OpenUINodeTree.ShadowNode, ctrl)
			if found != null:
				return found
	return null

# ─── Test 13 [Mandatory #4]: Ternary Switching Parent Around Required Input ──

func _test_ternary_switching_parent_around_required_input() -> void:
	var lib := OpenUIStandardLibrary.create()
	var view := _mount_view(lib)

	var events: Array = []
	view.action_triggered.connect(func(ev: Dictionary) -> void: events.append(ev))

	var prog: String = "\n".join(PackedStringArray([
		'$alt = false',
		'root = Stack([toggleBtn, frm])',
		'toggleBtn = Button("Switch", @Set($alt, true))',
		'frm = Form("signup", [submitBtn], [$alt ? fieldB : fieldA])',
		'fieldA = FormControl("Email A", Input("email", "Main email", "email", {required: true}))',
		'fieldB = FormControl("Email B", Input("email", "Alt email", "email", {required: true}))',
		'submitBtn = Button("Submit", Action([@ToAssistant("Submitted")]), "primary")',
	]))
	view.set_source(prog, false)
	await process_frame

	var field_a_ctrl: Control = view.find_control_by_statement_id("fieldA")
	var frm_ctrl: Control = view.find_control_by_statement_id("frm")
	_expect(field_a_ctrl != null, "fieldA should mount initially")
	var old_input: LineEdit = _find_first_line_edit(field_a_ctrl)
	_expect(old_input != null, "initial Input('email') should mount inside fieldA")
	var old_input_id: int = old_input.get_instance_id() if old_input != null else 0

	# Switch ternary branch -> brand-new fieldB + Input("email") mounts while old fieldA exits!
	(view.find_control_by_statement_id("toggleBtn") as BaseButton).pressed.emit()
	await process_frame
	await process_frame

	var field_b_ctrl: Control = view.find_control_by_statement_id("fieldB")
	_expect(field_b_ctrl != null, "fieldB should mount after ternary flip")
	var new_input: LineEdit = _find_first_line_edit(field_b_ctrl)
	_expect(new_input != null and new_input.get_instance_id() != old_input_id, "a brand-new Input('email') instance must have mounted")

	# Verify submit is STILL blocked by required validation (old exiting Input did NOT unregister new Input!)
	var frm_shadow: OpenUINodeTree.ShadowNode = _find_shadow_by_control(view.session.node_tree.get_root_shadow(), frm_ctrl)
	_expect(frm_shadow != null and frm_shadow.form_scope != null and not frm_shadow.form_scope.validate_form(), "validate_form() MUST return false after ternary switched required Input parent")
	(view.find_control_by_statement_id("submitBtn") as BaseButton).pressed.emit()
	await process_frame
	_expect(events.is_empty(), "submit MUST still be blocked by required validation after ternary parent switch")

	# Typing valid text into the new Input then allows submit!
	if new_input != null:
		new_input.text = "valid@example.com"
		new_input.text_changed.emit("valid@example.com")
	(view.find_control_by_statement_id("submitBtn") as BaseButton).pressed.emit()
	await process_frame
	_expect(events.size() == 1, "submit should succeed once new Input('email') is filled")

	_unmount_view(view)

func _find_first_line_edit(node: Node) -> LineEdit:
	if node == null:
		return null
	if node is LineEdit:
		return node as LineEdit
	for ch in node.get_children():
		var found: LineEdit = _find_first_line_edit(ch)
		if found != null:
			return found
	return null

# ─── Test 14 [Mandatory #5]: Restored State + User Edit + Edit Patch + Framed End

func _test_restored_state_user_edit_and_framed_end() -> void:
	var lib := _make_base_library()
	var view := _mount_view(lib)

	var restored_msg: String = OpenUIMessageProtocol.build_message({
		"content": "\n".join(PackedStringArray([
			'$name = ""',
			'root = Stack([nameIn, nameOut])',
			'nameIn = Input("name", "Name", $name)',
			'nameOut = Text("Hello " + $name)',
		])),
		"context": { "formState": { "$name": "Alice" } },
		"end": true,
	})
	view.restore_message(restored_msg)
	await process_frame

	_expect(view.get_store().get_val("$name") == "Alice", "restored $name should be 'Alice'")
	var name_in: Control = view.find_control_by_statement_id("nameIn")
	_expect(name_in != null, "nameIn should mount")

	# User edits $name = "Bob"
	name_in.call("simulate_type", "Bob")
	await process_frame
	_expect(view.get_store().get_val("$name") == "Bob", "user edit should set $name to 'Bob'")

	# Apply edit patch adding $extra = 1
	view.apply_edit_patch('$extra = 1\nnameOut = Text("Hello " + $name + " #" + $extra)')
	await process_frame

	_expect(view.get_store().get_val("$name") == "Bob", "$name MUST remain 'Bob' after edit patch, got '%s'" % str(view.get_store().get_val("$name")))
	_expect(int(view.get_store().get_val("$extra")) == 1, "$extra should be initialized to 1")
	var name_out: Label = view.find_control_by_statement_id("nameOut") as Label
	_expect(name_out != null and name_out.text == "Hello Bob #1", "UI should render 'Hello Bob #1', got '%s'" % (name_out.text if name_out != null else "null"))

	# Also verify framed streaming with context applied ONCE + ]]>openui:end completes cleanly
	var view2 := _mount_view(lib)
	var finished_count: Array = [0]
	view2.stream_finished.connect(func(_pr: Variant) -> void: finished_count[0] = int(finished_count[0]) + 1)
	view2.append_chunk("]]>openui:content\n$name = \"\"\nroot = Stack([Text($name)])\n]]>openui:context\n{\"formState\":{\"$name\":\"Alice\"}}\n")
	view2.flush_now()
	_expect(view2.get_store().get_val("$name") == "Alice", "context should apply once when parsed during stream")
	view2.session.write_state_var("$name", "Carol")
	view2.append_chunk("]]>openui:end")
	view2.flush_now()
	_expect(not view2.session.is_streaming, "framed ]]>openui:end must settle streaming state cleanly")
	_expect(int(finished_count[0]) == 1, "framed ]]>openui:end must emit stream_finished once, got %d" % int(finished_count[0]))
	_expect(view2.get_store().get_val("$name") == "Carol", "context must NOT overwrite user edit on ]]>openui:end")
	view2.finish_stream()
	_expect(int(finished_count[0]) == 1, "subsequent finish_stream must NOT duplicate stream_finished")
	_expect(view2.get_store().get_val("$name") == "Carol", "finish_stream must NOT re-apply context over user edit")

	_unmount_view(view)
	_unmount_view(view2)

# ─── Test 15: QueryManager Opt-In Recording & Superseded Cache Pruning ───────

func _test_query_manager_leak_prevention() -> void:
	var lib := _make_base_library()
	var view := _mount_view(lib)
	var qm: OpenUIQueryManager = view.get_query_manager()
	_expect(qm.record_tool_calls == false, "record_tool_calls must default to false")

	var release_k2: Array = [false]
	var release_k3: Array = [false]
	view.register_tool("search", func(args: Dictionary) -> Variant:
		var q: String = str(args.get("q", ""))
		if q == "k2":
			while not bool(release_k2[0]):
				await process_frame
			return { "hit": "K2_DATA" }
		if q == "k3":
			while not bool(release_k3[0]):
				await process_frame
			return { "hit": "K3_DATA" }
		return { "hit": "K1_DATA" }
	)

	var prog: String = "\n".join(PackedStringArray([
		'$q = "k1"',
		'res = Query("search", {q: $q}, {hit: "DEFAULT"})',
		'root = Stack([Text(res.hit)])',
	]))
	view.set_source(prog, false)
	await process_frame
	_expect(qm.get_tool_calls().is_empty(), "tool calls must NOT be recorded while record_tool_calls is false")
	_expect(qm.get_result("res")["hit"] == "K1_DATA", "K1 should settle immediately")

	# Enable opt-in recording and test rapid K1 -> K2 (in flight) -> K3 (in flight)
	qm.record_tool_calls = true
	view.session.write_state_var("$q", "k2")
	await process_frame
	_expect(qm.get_result("res")["hit"] == "K1_DATA", "SWR should keep K1_DATA while K2 is in flight")

	view.session.write_state_var("$q", "k3")
	await process_frame
	_expect(qm.get_result("res")["hit"] == "K1_DATA", "rapid K2->K3 while K2 is in flight must keep K1_DATA (NO flicker to DEFAULT!), got: %s" % str(qm.get_result("res")))
	_expect(qm._cache.size() <= 2, "superseded K2 cache entry should be pruned, got %d entries" % qm._cache.size())

	# Release K3 first, then stale K2 later
	release_k3[0] = true
	for _i in range(3):
		await process_frame
	_expect(qm.get_result("res")["hit"] == "K3_DATA", "K3 should settle cleanly")
	_expect(qm._cache.size() == 1, "only K3 cache entry should remain after K3 settles, got %d" % qm._cache.size())

	release_k2[0] = true
	for _i in range(3):
		await process_frame
	_expect(qm.get_result("res")["hit"] == "K3_DATA", "late K2 completion must not clobber K3_DATA")
	_expect(qm._cache.size() == 1, "late K2 completion must not leak into _cache, got %d" % qm._cache.size())
	_expect(qm.get_tool_calls().size() == 2, "opt-in tool call recording should capture K2 and K3")

	qm.reset_all()
	_expect(qm.get_tool_calls().is_empty(), "reset_all() must clear recorded tool calls")
	_unmount_view(view)

# ─── Test 16: Program Replacement Aborts In-Flight Mutation Follow-ups ───────

func _test_program_replacement_aborts_mutation() -> void:
	var lib := _make_base_library()
	var view := _mount_view(lib)

	var events: Array = []
	view.action_triggered.connect(func(ev: Dictionary) -> void: events.append(ev))
	var release_mut: Array = [false]
	view.register_tool("slowSave", func(_args: Dictionary) -> Variant:
		while not bool(release_mut[0]):
			await process_frame
		return { "ok": true }
	)

	view.set_source("\n".join(PackedStringArray([
		'm = Mutation("slowSave", {})',
		'root = Stack([btn])',
		'btn = Button("Go", Action([@Run(m), @ToAssistant("Should be aborted")]))',
	])), false)
	await process_frame

	(view.find_control_by_statement_id("btn") as BaseButton).pressed.emit()
	await process_frame

	# Replace program via set_source() while mutation is still in flight!
	view.set_source('root = Stack([Text("Brand new program")])', false)
	await process_frame

	# Let old mutation finish -> follow-up @ToAssistant must NOT fire!
	release_mut[0] = true
	for _i in range(4):
		await process_frame
	_expect(events.is_empty(), "replacing program via set_source() must bump generation and abort in-flight mutation follow-up steps")

	_unmount_view(view)

# ─── Test 17: Structural Skip, Multi-Slot Order & Deferred Render Error ──────

func _test_structural_skip_slots_and_render_error() -> void:
	var lib := _make_base_library().extend({})
	lib.define_component("CountingLeaf", {
		"description": "Counts apply_openui_props calls",
		"props": { "text": OpenUILibrary.prop_string() },
		"factory": func() -> Control: return CountingLeafWidget.new(),
	})
	lib.define_component("MultiSlot", {
		"description": "Two slots in one container after static header",
		"props": {
			"top": OpenUILibrary.prop_children(),
			"bottom": OpenUILibrary.prop_children(),
		},
		"factory": func() -> Control: return MultiSlotWidget.new(),
	})
	lib.define_component("RenderErr", {
		"description": "Reports render error during apply_openui_props",
		"props": { "fail": OpenUILibrary.prop_boolean() },
		"factory": func() -> Control: return RenderErrorWidget.new(),
	})

	var view := _mount_view(lib)

	# 1. Structural skip across streaming chunks for unchanged CountingLeaf
	view.append_chunk('root = Stack([leaf, t1, t2, t3])\nleaf = CountingLeaf("Stable")\n')
	view.flush_now()
	var leaf_ctrl: CountingLeafWidget = view.find_control_by_statement_id("leaf") as CountingLeafWidget
	_expect(leaf_ctrl != null and leaf_ctrl.apply_count == 1, "leaf should apply once on initial mount")
	view.append_chunk('t1 = Text("chunk 1")\n')
	view.flush_now()
	view.append_chunk('t2 = Text("chunk 2")\n')
	view.flush_now()
	view.append_chunk('t3 = Text("chunk 3")\n')
	view.flush_now()
	_expect(leaf_ctrl.apply_count == 1, "structural skip must avoid redundant apply_openui_props on unchanged leaf across streaming chunks, got %d" % leaf_ctrl.apply_count)
	view.finish_stream()
	_expect(leaf_ctrl.apply_count == 2, "leaf should apply once more when is_streaming flips to false, got %d" % leaf_ctrl.apply_count)

	# 2. Multi-slot ordering: empty top slot then refill top slot keeps [STATIC_HEADER, top, bottom]
	view.set_source('$showTop = true\nroot = MultiSlot($showTop ? [Text("TOP")] : [], [Text("BOTTOM")])', false)
	await process_frame
	var ms: MultiSlotWidget = view.session.node_tree.get_root_control() as MultiSlotWidget
	_expect(ms != null and ms.get_child_count() == 3, "MultiSlot should have 3 children initially")
	view.session.write_state_var("$showTop", false)
	await process_frame
	_expect(ms.get_child_count() == 2, "MultiSlot should have 2 children when top is empty")
	view.session.write_state_var("$showTop", true)
	await process_frame
	_expect(ms.get_child_count() == 3, "MultiSlot should have 3 children after refilling top")
	if ms.get_child_count() == 3:
		var order: Array = [(ms.get_child(0) as Label).text, (ms.get_child(1) as Label).text, (ms.get_child(2) as Label).text]
		_expect(order == ["STATIC_HEADER", "TOP", "BOTTOM"], "multi-slot order must stay [STATIC_HEADER, TOP, BOTTOM], got %s" % str(order))

	# 3. Deferred report_render_error during reconcile (no re-entrant errors_changed mid-reconcile!)
	var mid_reconcile_emitted: Array = [false]
	var render_err_emissions: Array = [0]
	view.errors_changed.connect(func(errs: Array) -> void:
		if view.session._in_reconcile:
			mid_reconcile_emitted[0] = true
		for e in errs:
			if (e as OpenUITypes.OpenUIError).code == "render-error":
				render_err_emissions[0] = int(render_err_emissions[0]) + 1
	)
	view.set_source('root = Stack([RenderErr(true)])', false)
	await process_frame
	_expect(not bool(mid_reconcile_emitted[0]), "errors_changed must NOT emit mid-reconcile")
	_expect(int(render_err_emissions[0]) == 1, "render-error must publish once right after reconcile, got %d" % int(render_err_emissions[0]))

	_unmount_view(view)
