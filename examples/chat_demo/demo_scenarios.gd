class_name OpenUIDemoScenarios
extends RefCounted
## Five curated, 100%-valid OpenUI Lang 1.0 showcase programs + incremental edit patches
## for the `openui-godot` interactive demo application.

const WEATHER_CARD_SCENE: PackedScene = preload("res://examples/chat_demo/custom_weather_card.tscn")

const SCENARIO_ORDER: Array[String] = [
	"analytics",
	"form",
	"tools",
	"custom_ui",
	"edit_merge",
]

const SCENARIO_ANALYTICS := """$region = "all"
regions_data = [{region: "NA", name: "North America", revK: 620, playersK: 20.4, retention: 96.2, growth: "+21.4%", status: "Exceeding"}, {region: "EU", name: "Europe", revK: 410, playersK: 14.2, retention: 94.8, growth: "+16.8%", status: "On Track"}, {region: "APAC", name: "Asia Pacific", revK: 290, playersK: 9.8, retention: 95.4, growth: "+24.2%", status: "Exceeding"}, {region: "LATAM", name: "Latin America", revK: 100, playersK: 3.8, retention: 92.0, growth: "+11.2%", status: "Scaling"}]
filtered = $region == "all" ? regions_data : @Filter(regions_data, "region", "==", $region)
total_rev_k = @Sum(filtered.revK)
rev_display = total_rev_k >= 1000 ? ("$" + @Round(total_rev_k / 1000, 2) + "M") : ("$" + @Round(total_rev_k, 0) + "K")
players_display = @Round(@Sum(filtered.playersK), 1) + "K"
retention_display = @Round(@Avg(filtered.retention), 1) + "%"
rev_delta = $region == "all" ? "+18.4%" : (@Count(filtered) + " region")
root = Stack([top_bar, kpis, charts_tabs, regional_card], "column", "m")
top_bar = Stack([hdr, filter_bar], "row", "m", "center", "between")
hdr = CardHeader("Live Telemetry & Revenue Analytics", "Reactive @Filter / @Sum / @Count KPIs & native _draw() charts")
filter_bar = Stack([region_select, count_tag], "row", "s", "center")
region_select = Select("region", [SelectItem("all", "All Regions (4)"), SelectItem("NA", "North America"), SelectItem("EU", "Europe"), SelectItem("APAC", "Asia Pacific"), SelectItem("LATAM", "Latin America")], "Filter region", null, $region, "small")
count_tag = Tag(@Count(filtered) + " active", "globe", "md", "info")
kpis = Stack([kpi_rev, kpi_players, kpi_ret], "row", "m")
kpi_rev = Metric("Revenue", rev_display, rev_delta, "up")
kpi_players = Metric("Active Players", players_display, "+12.1%", "up")
kpi_ret = Metric("Retention", retention_display, "+3.2%", "up")
charts_tabs = Tabs([tab_growth, tab_breakdown])
tab_growth = TabItem("growth", "Revenue & Growth", [growth_row])
growth_row = Stack([bar_card, area_card], "row", "m")
bar_card = Card([InlineHeader("Monthly Revenue ($K)", "Actual vs Target"), BarChart(["Jan", "Feb", "Mar", "Apr", "May", "Jun"], [Series("Actual", [185, 210, 228, 245, 264, 288]), Series("Target", [175, 198, 215, 232, 250, 270])], "grouped", "Month", "$K", 210)])
area_card = Card([InlineHeader("Player Activity (K)", "Daily & Returning Players"), AreaChart(["Jan", "Feb", "Mar", "Apr", "May", "Jun"], [Series("Active", [31.2, 34.8, 38.4, 41.9, 45.1, 48.2]), Series("Returning", [26.4, 29.5, 33.1, 36.8, 40.2, 43.9])], "natural", "Month", "Players (K)", 210)])
tab_breakdown = TabItem("breakdown", "Breakdown & Cohorts", [breakdown_row])
breakdown_row = Stack([pie_card, scatter_card], "row", "m")
pie_card = Card([InlineHeader("Revenue Share by Tier", "Subscription Mix"), PieChart(["Enterprise", "Studio Pro", "Indie", "Academic"], [48, 29, 16, 7], "donut", "circular", 210)])
scatter_card = Card([InlineHeader("Session Depth vs Retention", "Cohort Bubble Plot"), ScatterChart([ScatterSeries("NA & EU", [Point(14, 92, 10), Point(22, 95, 16), Point(31, 97, 20)]), ScatterSeries("APAC & LATAM", [Point(12, 89, 8), Point(19, 93, 13), Point(28, 96, 17)])], "Avg Session (min)", "Retention (%)", 210)])
regional_card = Card([InlineHeader("Regional Performance Breakdown", "Click any column header to sort"), regional_table])
regional_table = Table([Col("Region", filtered.name), Col("Revenue ($K)", filtered.revK, "number"), Col("Players (K)", filtered.playersK, "number"), Col("Growth", filtered.growth), Col("Status", @Each(filtered, "r", Tag(r.status, null, "sm", r.status == "Exceeding" ? "success" : (r.status == "On Track" ? "info" : "warning"))))])"""

const SCENARIO_FORM := """$full_name = ""
$email = ""
$plan = "pro"
$launch_date = "2026-06-15"
$seats = 12
$addons = ["shaders", "analytics"]
$terms = {accept_tos: false, accept_sla: false}
$prefs = {email_alerts: true, beta_access: true, autosave: false}
root = Stack([form_card], "column", "m")
form_card = Card([hdr, banner, booking_form])
hdr = CardHeader("Studio Seat Booking & Onboarding", "Live OpenUI Form validation, two-way $state bindings, and host action dispatch")
banner = Callout("info", "Interactive Validation Scope", "Submit with empty or invalid required fields to inspect live error feedback directly inside Godot.")
booking_form = Form("booking", form_buttons, [f_name, f_email, f_plan, f_date, f_seats, f_addons, f_terms, f_prefs])
f_name = FormControl("Team or Contact Name", Input("full_name", "e.g. Elena Vance", "text", {required: true, minLength: 2}, $full_name), "Minimum 2 characters — displayed on license certificates")
f_email = FormControl("Work Email", Input("email", "ops@studio.dev", "email", {required: true, email: true}, $email), "We will send your deployment key and receipt here")
f_plan = FormControl("Plan Tier", Select("plan", [SelectItem("starter", "Starter — $29/mo"), SelectItem("pro", "Studio Pro — $89/mo"), SelectItem("enterprise", "Enterprise — Custom SLA")], "Select plan tier", null, $plan))
f_date = FormControl("Target Launch Date", DatePicker("launch_date", "single", null, $launch_date), "ISO YYYY-MM-DD format or use the quick-pick pills")
f_seats = FormControl("Team Licenses (" + $seats + " seats)", Slider("seats", "discrete", 1, 50, 1, null, "Active Seats", null, $seats))
f_addons = FormControl("Optional Add-Ons", Chips("addons", "multiple", [ChipItem("shaders", "Custom Shaders", "sparkles"), ChipItem("analytics", "Telemetry Export", "trending-up"), ChipItem("vpc", "Dedicated VPC", "shield"), ChipItem("priority", "24/7 Priority SLA", "zap")], null, null, $addons))
f_terms = FormControl("Agreements", CheckBoxGroup("terms", [CheckBoxItem("Accept Terms of Service", "Required before provisioning workspace seats", "accept_tos", false), CheckBoxItem("Accept Enterprise Security Policy", "SOC2 Type II & zero-retention telemetry notice", "accept_sla", false)], {required: true}, $terms))
f_prefs = FormControl("Workspace Preferences", SwitchGroup("prefs", [SwitchItem("Release Notifications", "Notify team leads on new OpenUI runtime patches", "email_alerts", true), SwitchItem("Early Access Renderer Features", "Enable experimental chart & shader widgets", "beta_access", true), SwitchItem("Auto-Snapshot Form State", "Persist draft bindings across sessions", "autosave", false)], "sunk", $prefs))
form_buttons = Buttons([submit_btn, reset_btn])
submit_btn = Button("Submit Booking", @ToAssistant("Create " + $plan + " booking for " + $full_name + " (" + $seats + " seats)"), "primary")
reset_btn = Button("Reset Form", @Reset($full_name, $email, $plan, $launch_date, $seats, $addons, $terms, $prefs), "secondary")"""

const SCENARIO_TOOLS := """$status = "all"
$new_title = ""
$new_priority = "high"
tickets = Query("get_tickets", {status: $status}, {rows: [], total: 0, openCount: 0, inProgressCount: 0, resolvedCount: 0})
create_res = Mutation("create_ticket", {title: $new_title, priority: $new_priority})
mut_variant = create_res.status == "success" ? "success" : (create_res.status == "error" ? "error" : "info")
mut_title = "Mutation Status: " + create_res.status
mut_desc = create_res.status == "success" ? create_res.data.message : (create_res.status == "error" ? create_res.error : "Enter a title below and click Create Ticket to invoke Mutation(\\"create_ticket\\") and auto-refresh Query(\\"get_tickets\\").")
root = Stack([hdr_row, stats_row, toolbar, tbl_card, create_card, mut_callout], "column", "m")
hdr_row = CardHeader("Live Host Tools (Query + Mutation)", "Backed by real GDScript tool Callables registered on OpenUIView")
stats_row = Stack([m_total, m_open, m_wip], "row", "m")
m_total = Metric("Matching Tickets", @Count(tickets.rows), tickets.total + " total in store", "neutral")
m_open = Metric("Open Queue", tickets.openCount, "Needs triage", "down")
m_wip = Metric("In Progress", tickets.inProgressCount, "Active sprint", "up")
toolbar = Card([Stack([status_select, refresh_btn, live_tags], "row", "m", "center")], "sunk")
status_select = Select("status", [SelectItem("all", "All Statuses"), SelectItem("open", "Open Only"), SelectItem("in_progress", "In Progress"), SelectItem("resolved", "Resolved")], "Filter status", null, $status, "small")
refresh_btn = Button("Refresh Query", @Run(tickets), "secondary", "normal", "small")
live_tags = TagBlock([Tag("Tool: get_tickets", "terminal", "sm", "info"), Tag("Tool: create_ticket", "zap", "sm", "purple")])
tbl_card = Card([InlineHeader("Live Issue Queue", "Populated directly from Godot host memory via Query(\\"get_tickets\\")"), tickets_tbl])
tickets_tbl = Table([Col("ID", tickets.rows.id), Col("Issue Title", tickets.rows.title), Col("Owner", tickets.rows.owner), Col("Priority", @Each(tickets.rows, "t", Tag(t.priority, null, "sm", t.priority == "high" ? "danger" : (t.priority == "medium" ? "warning" : "neutral")))), Col("Status", @Each(tickets.rows, "t", Tag(t.status, null, "sm", t.status == "resolved" ? "success" : (t.status == "in_progress" ? "info" : "purple"))))])
create_card = Card([InlineHeader("Create Ticket via Host Mutation", "Runs create_ticket, refreshes get_tickets, and resets $new_title in one Action chain"), create_row])
create_row = Stack([title_input, prio_select, create_btn], "row", "s", "center")
title_input = Input("new_title", "Describe a bug or feature (e.g. 'Add Vulkan MSAA toggle')...", "text", null, $new_title)
prio_select = Select("new_priority", [SelectItem("high", "High"), SelectItem("medium", "Medium"), SelectItem("low", "Low")], "Priority", null, $new_priority, "medium")
create_btn = Button("Create Ticket", Action([@Run(create_res), @Run(tickets), @Reset($new_title)]), "primary")
mut_callout = Callout(mut_variant, mut_title, mut_desc)"""

const SCENARIO_CUSTOM_UI := """$show_modal = false
weather_q = Query("refresh_weather", {city: "San Francisco"}, {city: "San Francisco", temperature: "19°C", condition: "Partly Cloudy", humidity: "62%", wind: "14 km/h", uv: "5 Moderate", feelsLike: "Feels like 18°C · Clear coastal breeze"})
root = Stack([top_row, weather_card, split_row, details_accordion, lower_row, detail_modal], "column", "m")
top_row = Stack([hdr, modal_actions], "row", "m", "center", "between")
hdr = CardHeader("Custom Godot .tscn Component & Rich UI", "Register custom Godot scenes alongside 59 standard OpenUI components")
modal_actions = Buttons([open_modal_btn, docs_btn])
open_modal_btn = Button("Open Live Modal", @Set($show_modal, true), "primary", "normal", "small")
docs_btn = Button("OpenUI Spec", @OpenUrl("https://openui.com/docs"), "secondary", "normal", "small")
weather_card = WeatherCard(weather_q.city, weather_q.temperature, weather_q.condition, weather_q.humidity, weather_q.wind, weather_q.uv, weather_q.feelsLike, @Run(weather_q))
split_row = Stack([steps_card, code_card], "row", "m")
steps_card = Card([InlineHeader("Register a Custom Scene", "Three lines of GDScript"), Steps([StepsItem("Author a Control .tscn", "Design any **PanelContainer** or Control hierarchy in the Godot Editor with unique child names."), StepsItem("Implement apply_openui_props", "Update labels, textures, and buttons **in place** using `props` and `ctx.theme_tokens`."), StepsItem("Call register_scene()", "Attach your `PackedScene` and prop schema to `OpenUILibrary` and pass it to `OpenUIView`.")])])
code_card = Card([InlineHeader("GDScript Integration", "Click Copy to place on clipboard"), CodeBlock("gdscript", "var lib := OpenUIStandardLibrary.create()\\nvar card := preload(\\"res://.../custom_weather_card.tscn\\")\\nlib.register_scene(\\"WeatherCard\\", card, {\\n  \\"props\\": {\\n    \\"city\\": OpenUILibrary.prop_string(),\\n    \\"temperature\\": OpenUILibrary.prop_string(),\\n    \\"on_refresh\\": OpenUILibrary.prop_action(),\\n  }\\n})\\nopenui_view.set_library(lib)")])
details_accordion = Accordion([acc_arch, acc_specs])
acc_arch = AccordionItem("arch", "Zero-Churn In-Place Reconciliation", [MarkDownRenderer("Every streamed chunk updates **only changed Controls** via `OpenUINodeTree` shadow identity matching.\\n\\n- **Focus & caret preserved** while users type in inputs or drag sliders\\n- **Live Dark / Light theme switching** re-styles every surface token in place\\n- **Pure GDScript** with zero GDExtension or external runtime dependencies", "clear")])
acc_specs = AccordionItem("specs", "Runtime Telemetry & Specifications", [EntityList([{left: "OpenUI Lang Spec", right: "1.0 / 1.1", rightVariant: "text"}, {left: "Built-in Components", right: "59 Controls", rightVariant: "number"}, {left: "Native Chart Widgets", right: "6 (_draw())", rightVariant: "number"}, {left: "Custom Scene Protocol", right: "apply_openui_props()", rightVariant: "text"}], "default", {left: "Capability", right: "Value"}, {left: "Dependencies", right: "Pure GDScript"})])
lower_row = Stack([quick_actions_card, summary_card], "row", "m")
quick_actions_card = Card([InlineHeader("Interactive Action List", "Click any row to trigger a host ActionEvent"), ListBlock([ListItem("Inspect Weather Telemetry", "Runs refresh_weather host tool in place", null, "Refresh", @Run(weather_q)), ListItem("Open Component Modal", "Toggles reactive $show_modal boolean", null, "Open", @Set($show_modal, true)), ListItem("Ask Assistant for Changes", "Emits continue_conversation event to host", null, "Send", @ToAssistant("Customize the WeatherCard layout for Tokyo"))], "number", "small")])
summary_card = Card([InlineHeader("Library Surface Summary", "Key architecture guarantees"), EntityList([{left: "Streaming Parser", right: "Incremental / Auto-Close", rightVariant: "text"}, {left: "SSE Transport", right: "HTTPClient Non-Blocking", rightVariant: "text"}, {left: "Form Validation", right: "9 Built-in Rules", rightVariant: "number"}, {left: "Edit Merging", right: "Statement-Level Patch", rightVariant: "text"}], "small")])
detail_modal = Modal("Custom Scene Integration Inspector", $show_modal, [Callout("success", "Reactive Modal Active", "This Modal is bound directly to $show_modal. Press Escape or click Close to dismiss without remounting the page."), MarkDownRenderer("`WeatherCard` is a genuine **Godot 4 PackedScene** (`custom_weather_card.tscn`) registered via `library.register_scene()`. Clicking its **Refresh** button calls `ctx.trigger_action(\\"Refresh\\", props.get(\\"on_refresh\\"), false)`.", "sunk"), Buttons([Button("Close Inspector", @Set($show_modal, false), "primary")])], "md")"""

const SCENARIO_EDIT_MERGE := """$notes = ""
root = Stack([hdr, status_note, kpis, chart_card, notes_card], "column", "m")
hdr = CardHeader("Incremental Edit Merge Showcase", "Patch specific statements in place while preserving user input & Control identity")
status_note = Callout("info", "Ready for 3-Line Incremental Edit Patch", "Type anything into the Live Operator Notes input below, then click \\"Apply Edit Patch\\" in the left sidebar — only m1, chart, and this Callout will update.")
kpis = Stack([m1, m2, m3], "row", "m")
m1 = Metric("Quarterly Revenue", "$1.42M", "+18.4%", "up")
m2 = Metric("Conversion Rate", "6.4%", "+0.8%", "up")
m3 = Metric("Avg Latency", "14.2 ms", "-2.1 ms", "up")
chart_card = Card([InlineHeader("Quarterly Forecast ($K)", "Updates in place when Apply Edit Patch is clicked"), chart])
chart = BarChart(["Q1", "Q2", "Q3", "Q4"], [Series("Actual ($K)", [295, 340, 385, 400]), Series("Target ($K)", [280, 325, 360, 390])], "grouped", "Quarter", "$K", 210)
notes_card = Card([InlineHeader("Live Operator Notes (Preserved Across Patch)", "State & Godot LineEdit Control instance survive OpenUIMerge untouched"), FormControl("Release Notes Draft", Input("notes", "Type your own note here before clicking Apply Edit Patch...", "text", null, $notes), "Try typing a sentence, then click Apply Edit Patch in the sidebar")])"""

## Matching 3-line incremental edit patch for Scenario 5 (Edit Merge).
## Updates `m1`, `chart`, and `status_note` while leaving `$notes` and all other nodes untouched!
const EDIT_PATCH := """m1 = Metric("Quarterly Revenue", "$1.86M", "+31.2%", "up")
chart = BarChart(["Q1", "Q2", "Q3", "Q4"], [Series("Actual ($K)", [340, 415, 495, 610]), Series("Target ($K)", [320, 390, 460, 540])], "grouped", "Quarter", "$K", 210)
status_note = Callout("success", "3-Line Edit Patch Merged In Place!", "Updated m1 ($1.42M → $1.86M) and BarChart via openui_view.apply_edit_patch() — your $notes Input was preserved untouched.")"""

## Optional 3-line patch compatible with Scenario 1 (Analytics) if clicked while on Analytics.
const ANALYTICS_EDIT_PATCH := """hdr = CardHeader("Live Telemetry & Revenue Analytics (Patched)", "3-line incremental patch merged in place without resetting your $region filter")
bar_card = Card([InlineHeader("Monthly Revenue ($K) — Q2 Revised", "Updated via apply_edit_patch()"), BarChart(["Jan", "Feb", "Mar", "Apr", "May", "Jun"], [Series("Actual", [205, 232, 258, 281, 309, 342]), Series("Target", [190, 210, 230, 250, 275, 300])], "grouped", "Month", "$K", 210)])
kpi_ret = Metric("Retention", retention_display, "+5.4% patched", "up")"""


static func build_demo_library() -> OpenUILibrary:
	var lib: OpenUILibrary = OpenUIStandardLibrary.create()
	lib.register_scene("WeatherCard", WEATHER_CARD_SCENE, {
		"description": "Custom Godot 4 .tscn weather card displaying live city telemetry, condition badge, humidity/wind/UV pills, and an interactive refresh button.",
		"props": {
			"city": OpenUILibrary.prop_string(),
			"temperature": OpenUILibrary.prop_union([
				OpenUILibrary.prop_string(),
				OpenUILibrary.prop_number(),
			]),
			"condition": OpenUILibrary.prop_string({ "optional": true }),
			"humidity": OpenUILibrary.prop_string({ "optional": true }),
			"wind": OpenUILibrary.prop_string({ "optional": true }),
			"uv": OpenUILibrary.prop_string({ "optional": true }),
			"feelsLike": OpenUILibrary.prop_string({ "optional": true }),
			"on_refresh": OpenUILibrary.prop_action({ "optional": true }),
		},
	})
	lib.define_tool("get_tickets", {
		"description": "Fetch issue tracker tickets filtered by status ('all', 'open', 'in_progress', or 'resolved').",
		"input_schema": {
			"type": "object",
			"properties": {
				"status": { "type": "string", "enum": ["all", "open", "in_progress", "resolved"] },
			},
		},
		"output_schema": {
			"type": "object",
			"properties": {
				"rows": {
					"type": "array",
					"items": {
						"type": "object",
						"properties": {
							"id": { "type": "string" },
							"title": { "type": "string" },
							"owner": { "type": "string" },
							"priority": { "type": "string" },
							"status": { "type": "string" },
						},
					},
				},
				"total": { "type": "number" },
				"openCount": { "type": "number" },
				"inProgressCount": { "type": "number" },
				"resolvedCount": { "type": "number" },
			},
		},
		"annotations": { "readOnlyHint": true },
	})
	lib.define_tool("create_ticket", {
		"description": "Create a new ticket in the host issue tracker with a title and optional priority.",
		"input_schema": {
			"type": "object",
			"properties": {
				"title": { "type": "string" },
				"priority": { "type": "string", "enum": ["high", "medium", "low"] },
			},
			"required": ["title"],
		},
		"output_schema": {
			"type": "object",
			"properties": {
				"created": { "type": "object" },
				"total": { "type": "number" },
				"message": { "type": "string" },
			},
		},
	})
	lib.define_tool("refresh_weather", {
		"description": "Fetch the latest weather telemetry snapshot for a city.",
		"input_schema": {
			"type": "object",
			"properties": {
				"city": { "type": "string" },
			},
		},
		"output_schema": {
			"type": "object",
			"properties": {
				"city": { "type": "string" },
				"temperature": { "type": "string" },
				"condition": { "type": "string" },
				"humidity": { "type": "string" },
				"wind": { "type": "string" },
				"uv": { "type": "string" },
				"feelsLike": { "type": "string" },
			},
		},
		"annotations": { "readOnlyHint": true },
	})
	return lib


static func get_scenarios() -> Array[Dictionary]:
	return [
		{
			"id": "analytics",
			"icon": "▣",
			"title": "Analytics Dashboard",
			"subtitle": "KPIs, 4 Charts, Tabs & @Filter Table",
			"code": SCENARIO_ANALYTICS,
			"edit_patch": ANALYTICS_EDIT_PATCH,
		},
		{
			"id": "form",
			"icon": "✎",
			"title": "Interactive Form",
			"subtitle": "Validation, Slider, Chips & DatePicker",
			"code": SCENARIO_FORM,
			"edit_patch": "",
		},
		{
			"id": "tools",
			"icon": "⚡",
			"title": "Live Host Tools",
			"subtitle": "Godot Query() & Mutation() Callables",
			"code": SCENARIO_TOOLS,
			"edit_patch": "",
		},
		{
			"id": "custom_ui",
			"icon": "✦",
			"title": "Custom Scene & UI",
			"subtitle": "WeatherCard .tscn, Steps, Code & Modal",
			"code": SCENARIO_CUSTOM_UI,
			"edit_patch": "",
		},
		{
			"id": "edit_merge",
			"icon": "↻",
			"title": "Incremental Edit Merge",
			"subtitle": "3-line patch preserving $notes input",
			"code": SCENARIO_EDIT_MERGE,
			"edit_patch": EDIT_PATCH,
		},
	]


static func get_scenario(scenario_id: String) -> Dictionary:
	for s in get_scenarios():
		if str(s["id"]) == scenario_id:
			return s
	return get_scenarios()[0]


static func match_prompt_to_scenario(prompt_text: String) -> Dictionary:
	var q := prompt_text.strip_edges().to_lower()
	if q.contains("edit") or q.contains("patch") or q.contains("merge") or q.contains("update"):
		return get_scenario("edit_merge")
	if q.contains("form") or q.contains("book") or q.contains("signup") or q.contains("onboard") or q.contains("valid"):
		return get_scenario("form")
	if q.contains("tool") or q.contains("ticket") or q.contains("query") or q.contains("mutation") or q.contains("issue"):
		return get_scenario("tools")
	if q.contains("weather") or q.contains("custom") or q.contains("scene") or q.contains("modal") or q.contains("code") or q.contains("step"):
		return get_scenario("custom_ui")
	return get_scenario("analytics")
