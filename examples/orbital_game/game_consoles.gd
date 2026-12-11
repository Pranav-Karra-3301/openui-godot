class_name OpenUIGameConsoles
extends RefCounted
## Low-clutter, gameplay-driven OpenUI Lang 1.0/1.1 consoles, custom scene registration,
## host tool schemas, and incremental edit patches for ORBITAL // ZERO.

const SHIP_MODULE_CARD_PATH := "res://examples/orbital_game/ship_module_card.tscn"

const CONSOLE_ORDER: Array[String] = [
	"bridge",
	"missions",
	"fabricator",
	"widgets",
]

# ─── 1. BRIDGE TELEMETRY ─────────────────────────────────────────────────────
# Reactive $thrust Slider & $systems SwitchGroup pilot the live 2D starship in real time!
const CONSOLE_BRIDGE := """$thrust = 65
$systems = {shields: true, auto_laser: true, cloak: false, disco: false}
ship = Query("get_ship_state", {}, {credits: 240, creditsDelta: "+40 Cr", hull: "94%", hullDelta: "Nominal", thrust: 65, sector: "Solaris Prime", coreEfficiency: 88, coreTemp: "412 K", coreStatus: "nominal", easterEggsFound: 0, easterEggsTotal: 4, shieldHistory: [84, 88, 91, 89, 94, 96], cargoLabels: ["Titanium", "Cobalt", "Aether", "Relics"], cargoValues: [42, 28, 18, 12], radar: [{x: 24, y: 68, z: 12}, {x: 62, y: 34, z: 16}, {x: 81, y: 72, z: 10}, {x: 40, y: 22, z: 8}]})
repair_mut = Mutation("repair_hull", {})
root = Stack([hdr, alert_slot, kpis, bridge_tabs, actions], "column", "s")
hdr = CardHeader("Bridge Telemetry", "SS OPENUI-04 · Live Orbit")
alert_slot = TagBlock([Tag("Orbit Nominal", "shield", "sm", "success"), Tag(ship.sector, "globe", "sm", "info"), Tag("Eggs " + ship.easterEggsFound + "/" + ship.easterEggsTotal, "sparkles", "sm", "purple")])
kpis = Stack([m_credits, m_hull, m_thrust], "row", "s")
m_credits = Metric("Credits", ship.credits + " Cr", ship.creditsDelta, "up")
m_hull = Metric("Hull", ship.hull, ship.hullDelta, "up")
m_thrust = Metric("Thrust", $thrust + "%", $thrust >= 80 ? "Burn" : "Cruise", $thrust >= 80 ? "up" : "neutral")
bridge_tabs = Tabs([tab_power, tab_radar])
tab_power = TabItem("power", "Power", [charts_row, controls_card])
charts_row = Stack([bar_card, area_card], "row", "s")
bar_card = Card([InlineHeader("Subsystem Draw", "MW"), BarChart(["Core", "Shld", "Lasr", "Nav"], [Series("Draw", [$thrust, 48, 36, 24])], "grouped", "", "MW", 122)])
area_card = Card([InlineHeader("Shield Telemetry", "%"), AreaChart(["T-5", "T-4", "T-3", "T-2", "T-1", "Now"], [Series("Shields", ship.shieldHistory)], "natural", "", "%", 122)])
controls_card = Card([thrust_slider, systems_group], "card", "column", "s")
thrust_slider = Slider("thrust", "continuous", 0, 100, 5, [65], "Thruster Output (%)", null, $thrust)
systems_group = SwitchGroup("systems", [SwitchItem("Shields", "Deflector dome", "shields", true), SwitchItem("Auto-Laser", "Mine rocks", "auto_laser", true), SwitchItem("Cloak", "Stealth field", "cloak", false), SwitchItem("Disco", "Party lights", "disco", false)], "sunk", $systems)
tab_radar = TabItem("radar", "Radar", [radar_row])
radar_row = Stack([cargo_card, radar_card], "row", "s")
cargo_card = Card([InlineHeader("Cargo Mix", "Ore %"), PieChart(ship.cargoLabels, ship.cargoValues, "donut", "circular", 175)])
radar_card = Card([InlineHeader("Sector Radar", "Live contacts"), ScatterChart([ScatterSeries("Contacts", @Each(ship.radar, "p", Point(p.x, p.y, p.z)))], "X", "Y", 175)])
actions = Buttons([btn_repair, btn_alert, btn_aura])
btn_repair = Button("Repair Hull", Action([@Run(repair_mut), @Run(ship)]), "primary", "normal", "small")
btn_alert = Button("Red Alert", @ToAssistant("red_alert_patch"), "secondary", "destructive", "small")
btn_aura = Button("Ask AURA", @ToAssistant("Suggest an upgrade for my ship"), "tertiary", "normal", "small")"""

# ─── 2. ORBITAL OPERATIONS (MISSIONS + CUSTOM .TSCN + TOOLS) ─────────────────
const CONSOLE_MISSIONS := """ship = Query("get_ship_state", {}, {credits: 240, hull: "94%", coreEfficiency: 88, coreTemp: "412 K", coreStatus: "nominal", sector: "Solaris Prime", dronesActive: 1, oreMined: 12})
missions_q = Query("get_missions", {}, {rows: [{id: "M-01", mission: "Ice Belt Harvest", target: "Titan Belt", reward: "120 Cr", status: "Active"}], activeCount: 1, completedCount: 0})
dispatch_mut = Mutation("dispatch_drone", {})
overclock_mut = Mutation("overclock_core", {})
root = Stack([hdr, core_card, tbl_card, ops_btns, sectors_card, specs_acc], "column", "m")
hdr = CardHeader("Orbital Operations", "Live Host Tools · Query + Mutation")
core_card = ShipModuleCard("Warp Core Mk.IV", "Tier IV", ship.coreEfficiency, ship.coreTemp, ship.coreStatus, Action([@Run(overclock_mut), @Run(ship)]))
tbl_card = Card([InlineHeader("Active Contracts", "Click headers to sort"), missions_tbl])
missions_tbl = Table([Col("Mission", missions_q.rows.mission), Col("Target", missions_q.rows.target), Col("Reward", missions_q.rows.reward), Col("Status", @Each(missions_q.rows, "m", Tag(m.status, null, "sm", m.status == "Active" ? "info" : (m.status == "Done" ? "success" : "warning"))))])
ops_btns = Buttons([btn_dispatch, btn_refresh])
btn_dispatch = Button("Dispatch Mining Drone", Action([@Run(dispatch_mut), @Run(missions_q), @Run(ship)]), "primary", "normal", "small")
btn_refresh = Button("Refresh", @Run(missions_q), "secondary", "normal", "small")
sectors_card = Card([InlineHeader("Quick Sector Jumps", "Shifts planet palette live"), sectors_list])
sectors_list = ListBlock([ListItem("Solaris Prime", "Gold desert world · Solar yield", null, "Jump", @ToAssistant("jump_sector", {sector: "solaris"})), ListItem("Titan Belt", "Cyan ice rings · Rich titanium", null, "Jump", @ToAssistant("jump_sector", {sector: "titan"})), ListItem("Kepler Ring", "Emerald gas giant · Aether veins", null, "Jump", @ToAssistant("jump_sector", {sector: "kepler"})), ListItem("Nebula 9", "Violet rift · Rare relics", null, "Jump", @ToAssistant("jump_sector", {sector: "nebula"}))], "number", "small")
specs_acc = Accordion([AccordionItem("specs", "Ship Specs", [EntityList([{left: "Registry", right: "SS OPENUI-04", rightVariant: "text"}, {left: "Sector", right: ship.sector, rightVariant: "text"}, {left: "Drones Active", right: "" + ship.dronesActive, rightVariant: "number"}, {left: "Ore Mined", right: "" + ship.oreMined + " t", rightVariant: "number"}], "small")])])"""

# ─── 3. DRONE FABRICATOR (VALIDATED FORM -> REAL 2D DRONE) ───────────────────
const CONSOLE_FABRICATOR := """$callsign = ""
$chassis = "miner"
$modules = ["laser", "magnet"]
$paint = "cobalt"
$payload = 60
$launch_date = "2026-12-11"
$checks = {armed: true}
root = Stack([fab_card], "column", "m")
fab_card = Card([hdr, fab_form])
hdr = CardHeader("Drone Fabricator", "Craft & Launch · 50 Cr")
fab_form = Form("fabricator", fab_buttons, [f_callsign, f_chassis, f_modules, f_paint, f_payload, f_date, f_checks])
f_callsign = FormControl("Callsign", Input("callsign", "NOVA-7", "text", {required: true, minLength: 2}, $callsign), "Painted on the live 2D drone")
f_chassis = FormControl("Chassis", Select("chassis", [SelectItem("scout", "Scout · Fast Recon"), SelectItem("miner", "Miner · Heavy Drill"), SelectItem("interceptor", "Interceptor · Escort")], "Select chassis", null, $chassis))
f_modules = FormControl("Modules", Chips("modules", "multiple", [ChipItem("laser", "Laser", "zap"), ChipItem("magnet", "Magnet", "sparkles"), ChipItem("turbo", "Turbo", "trending-up")], null, null, $modules))
f_paint = FormControl("Hull Paint", RadioGroup("paint", [RadioItem("Cobalt", "Deep orbital blue", "cobalt"), RadioItem("Ember", "Solar flare orange", "ember"), RadioItem("Emerald", "Kepler jade", "emerald"), RadioItem("Gold", "Aurelia alloy", "gold")], "cobalt", null, $paint))
f_payload = FormControl("Payload (" + $payload + "%)", Slider("payload", "discrete", 10, 100, 10, [60], "Cargo Hold", null, $payload))
f_date = FormControl("Launch Window", DatePicker("launch_date", "single", null, $launch_date))
f_checks = FormControl("Pre-Flight", CheckBoxGroup("checks", [CheckBoxItem("Thrusters Armed", "Authorize orbital launch", "armed", true)], {required: true}, $checks))
fab_buttons = Buttons([btn_launch, btn_reset])
btn_launch = Button("Craft & Launch (50 Cr)", @ToAssistant("launch_drone"), "primary")
btn_reset = Button("Reset", @Reset($callsign, $chassis, $modules, $paint, $payload, $launch_date, $checks), "secondary")"""

# ─── 4. COMPONENT ATLAS (COMPACT SHOWCASE OF REMAINING WIDGETS) ───────────────
const CONSOLE_WIDGETS := """$show_modal = false
$captain_log = ""
root = Stack([hdr, banners, tags, charts_row, mid_row, atlas_card, live_modal], "column", "m")
hdr = CardHeader("Component Atlas", "Native Godot 4 Controls")
banners = Stack([c_ok, c_note], "column", "xs")
c_ok = Callout("success", "Pure GDScript", "59 native Controls · Zero WebViews")
c_note = TextCallout("info", "Streaming Ready", "Every control patches in place.")
tags = TagBlock(["Godot 4.7", "OpenUI 1.0", "59/59 L1", "12/12 L2", "Gemini 4 Neon"])
charts_row = Stack([hbar_card, line_card], "row", "s")
hbar_card = Card([InlineHeader("Ore Yield", "t/hr"), HorizontalBarChart(["Ti", "Co", "Ae", "Au"], [Series("Rate", [48, 36, 29, 14])], "grouped", "", "", 140)])
line_card = Card([InlineHeader("Warp Flux", "GW"), LineChart(["01", "02", "03", "04", "05"], [Series("Flux", [1.4, 2.1, 1.9, 2.8, 3.2])], "natural", "", "", 140)])
mid_row = Stack([steps_card, code_card], "row", "s")
steps_card = Card([InlineHeader("Pipeline", "3 stages"), Steps([StepsItem("Stream SSE", "Chunks parse incrementally."), StepsItem("Evaluate", "Queries & $state resolve."), StepsItem("Reconcile", "Controls update in place.")])])
code_card = Card([InlineHeader("GDScript", "Copyable"), CodeBlock("gdscript", "var v := OpenUIView.new()\\nv.set_library(lib)\\nv.append_chunk(delta)\\nv.finish_stream()\\nadd_child(v)")])
atlas_card = Card([md_block, Separator("horizontal", true), spec_list, log_area, action_bar])
md_block = MarkDownRenderer("**Cockpit Stack**\\n- **Zero WebViews** — native `Control` + `_draw()`\\n- **Live Patch** — `apply_edit_patch()` in place", "clear")
spec_list = EntityList([{left: "Renderer", right: "OpenUIView", rightVariant: "text"}, {left: "Charts", right: "6 Native", rightVariant: "number"}, {left: "Theme", right: "Dark / Light", rightVariant: "text"}], "small")
log_area = FormControl("Captain Log", TextArea("captain_log", "Quick orbital log entry...", 2, null, $captain_log))
action_bar = Stack([Buttons([Button("Open Live Modal", @Set($show_modal, true), "primary", "normal", "small"), Button("Back to Bridge", @ToAssistant("nav_bridge"), "secondary", "normal", "small")]), IconButton("Ask AURA", "sparkles", @ToAssistant("Build a warp jump calculator"), "secondary", "small", "circle")], "row", "s", "center", "between")
live_modal = Modal("Live Native Modal", $show_modal, [Callout("info", "Reactive $show_modal", "Press Escape or Close to dismiss."), Buttons([Button("Close", @Set($show_modal, false), "primary", "normal", "small")])], "sm")"""

# ─── 5. 3-LINE INCREMENTAL EDIT PATCH (COMPATIBLE WITH CONSOLE_BRIDGE!) ──────
# Replaces `hdr`, `alert_slot`, and `m_hull` in place while keeping $thrust & $systems intact!
const RED_ALERT_PATCH := """hdr = CardHeader("RED ALERT — BATTLE STATIONS", "SS OPENUI-04 · Deflector Shields Maximized")
alert_slot = Callout("error", "RED ALERT — Shields to Maximum", "3-line apply_edit_patch() merged live in place!")
m_hull = Metric("Hull", ship.hull, "ALERT LOCK", "down")"""

const BRIDGE_NOMINAL_PATCH := """hdr = CardHeader("Bridge Telemetry", "SS OPENUI-04 · Live Orbit")
alert_slot = TagBlock([Tag("Orbit Nominal", "shield", "sm", "success"), Tag(ship.sector, "globe", "sm", "info"), Tag("Eggs " + ship.easterEggsFound + "/" + ship.easterEggsTotal, "sparkles", "sm", "purple")])
m_hull = Metric("Hull", ship.hull, ship.hullDelta, "up")"""

# ─── 6. BURN THE CHAT EASTER EGG REWARD CONSOLE ──────────────────────────────
const CONSOLE_BURN_THE_CHAT := """ship = Query("get_ship_state", {}, {easterEggsFound: 1, easterEggsTotal: 4, credits: 340})
root = Stack([hdr, kpis, badge_callout, steps_card, back_btns], "column", "m")
hdr = CardHeader("🔥 Chat Burned!", "Wall of text incinerated → Native Godot UI")
kpis = Stack([m_tok, m_fps, m_eggs], "row", "s")
m_tok = Metric("Tokens Saved", "-67%", "vs JSON UI", "up")
m_fps = Metric("Frame Rate", "60 FPS", "Native 2D", "up")
m_eggs = Metric("Easter Eggs", ship.easterEggsFound + " / " + ship.easterEggsTotal, "+100 Cr", "up")
badge_callout = Callout("success", "Achievement Unlocked", "You burned the chat inside Godot 4!")
steps_card = Card([InlineHeader("Why OpenUI Wins", "Zero chat walls"), Steps([StepsItem("Incinerate Prose", "Replace 500-word chat walls with controls."), StepsItem("Bind to Gameplay", "Sliders & switches pilot the 2D ship live."), StepsItem("Patch in Place", "Update UI with 3 lines, never reload.")])])
back_btns = Buttons([Button("Back to Bridge", @ToAssistant("nav_bridge"), "primary"), Button("Open Fabricator", @ToAssistant("nav_fabricator"), "secondary")])"""

# ─── 7. BONUS OFFLINE AURA CONSOLE: WARP JUMP CALCULATOR ─────────────────────
const CONSOLE_WARP_CALC := """$distance = 12
$warp_factor = 4
fuel_cost = @Round($distance * $warp_factor * 1.8, 1)
eta_min = @Round(($distance * 60) / ($warp_factor * $warp_factor + 1), 1)
root = Stack([hdr, kpis, calc_card, btns], "column", "m")
hdr = CardHeader("Warp Jump Calculator", "Reactive AURA Cockpit Tool")
kpis = Stack([m_dist, m_fuel, m_eta], "row", "s")
m_dist = Metric("Distance", $distance + " ly", "Target", "neutral")
m_fuel = Metric("Fuel Need", fuel_cost + " t", fuel_cost > 120 ? "High" : "Safe", fuel_cost > 120 ? "down" : "up")
m_eta = Metric("Jump ETA", eta_min + " min", "Warp " + $warp_factor, "up")
calc_card = Card([Slider("distance", "continuous", 1, 50, 1, [12], "Jump Distance (ly)", null, $distance), Slider("warp_factor", "discrete", 1, 9, 1, [4], "Warp Factor", null, $warp_factor)])
btns = Buttons([Button("Engage Sector Jump", @ToAssistant("jump_sector", {sector: "nebula"}), "primary", "normal", "small"), Button("Back to Bridge", @ToAssistant("nav_bridge"), "secondary", "normal", "small")])"""


static func _make_fallback_module_card() -> Control:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var lbl := Label.new()
	lbl.text = "Warp Core Mk.IV"
	panel.add_child(lbl)
	return panel


static func build_game_library() -> OpenUILibrary:
	var lib: OpenUILibrary = OpenUIStandardLibrary.create()

	var ship_card_props: Dictionary = {
		"title": OpenUILibrary.prop_string(),
		"tier": OpenUILibrary.prop_string({ "optional": true }),
		"efficiency": OpenUILibrary.prop_number({ "optional": true }),
		"temp": OpenUILibrary.prop_string({ "optional": true }),
		"status": OpenUILibrary.prop_enum(["nominal", "overclocked", "warning"], { "optional": true }),
		"on_overclock": OpenUILibrary.prop_action({ "optional": true }),
	}

	var packed_card: PackedScene = null
	if ResourceLoader.exists(SHIP_MODULE_CARD_PATH):
		var loaded: Resource = load(SHIP_MODULE_CARD_PATH)
		if loaded is PackedScene:
			packed_card = loaded as PackedScene

	if packed_card != null:
		lib.register_scene("ShipModuleCard", packed_card, {
			"description": "Custom Godot 4 .tscn starship module card showing title, tier badge, efficiency bar, core temperature, status badge, and an interactive Overclock button.",
			"props": ship_card_props,
		})
	else:
		lib.define_component("ShipModuleCard", {
			"description": "Custom Godot 4 .tscn starship module card showing title, tier badge, efficiency bar, core temperature, status badge, and an interactive Overclock button.",
			"props": ship_card_props,
			"factory": _make_fallback_module_card,
		})

	lib.define_tool("get_ship_state", {
		"description": "Fetch live SS OPENUI-04 telemetry including credits, hull integrity, thrust, sector, warp core metrics, cargo mix, and live radar contacts.",
		"input_schema": { "type": "object", "properties": {} },
		"output_schema": {
			"type": "object",
			"properties": {
				"credits": { "type": "number" },
				"creditsDelta": { "type": "string" },
				"hull": { "type": "string" },
				"hullDelta": { "type": "string" },
				"thrust": { "type": "number" },
				"sector": { "type": "string" },
				"coreEfficiency": { "type": "number" },
				"coreTemp": { "type": "string" },
				"coreStatus": { "type": "string" },
				"dronesActive": { "type": "number" },
				"oreMined": { "type": "number" },
				"easterEggsFound": { "type": "number" },
				"easterEggsTotal": { "type": "number" },
				"shieldHistory": { "type": "array", "items": { "type": "number" } },
				"cargoLabels": { "type": "array", "items": { "type": "string" } },
				"cargoValues": { "type": "array", "items": { "type": "number" } },
				"radar": { "type": "array", "items": { "type": "object" } },
			},
		},
		"annotations": { "readOnlyHint": true },
	})

	lib.define_tool("get_missions", {
		"description": "Fetch active and completed orbital mining contracts.",
		"input_schema": { "type": "object", "properties": {} },
		"output_schema": {
			"type": "object",
			"properties": {
				"rows": {
					"type": "array",
					"items": {
						"type": "object",
						"properties": {
							"id": { "type": "string" },
							"mission": { "type": "string" },
							"target": { "type": "string" },
							"reward": { "type": "string" },
							"status": { "type": "string" },
						},
					},
				},
				"activeCount": { "type": "number" },
				"completedCount": { "type": "number" },
			},
		},
		"annotations": { "readOnlyHint": true },
	})

	lib.define_tool("dispatch_drone", {
		"description": "Dispatch an autonomous mining drone from SS OPENUI-04 into the active asteroid belt.",
		"input_schema": { "type": "object", "properties": {} },
		"output_schema": {
			"type": "object",
			"properties": {
				"callsign": { "type": "string" },
				"message": { "type": "string" },
			},
		},
	})

	lib.define_tool("repair_hull", {
		"description": "Restore hull integrity using nanobot repair drones (costs 40 Cr).",
		"input_schema": { "type": "object", "properties": {} },
		"output_schema": {
			"type": "object",
			"properties": {
				"hull": { "type": "number" },
				"credits": { "type": "number" },
				"message": { "type": "string" },
			},
		},
	})

	lib.define_tool("overclock_core", {
		"description": "Toggle Warp Core Mk.IV overclock to boost output efficiency.",
		"input_schema": { "type": "object", "properties": {} },
		"output_schema": {
			"type": "object",
			"properties": {
				"coreEfficiency": { "type": "number" },
				"coreTemp": { "type": "string" },
				"coreStatus": { "type": "string" },
				"message": { "type": "string" },
			},
		},
	})

	return lib


static func get_consoles() -> Array[Dictionary]:
	return [
		{
			"id": "bridge",
			"title": "Bridge",
			"subtitle": "Telemetry, Power & Live Radar",
			"code": CONSOLE_BRIDGE,
		},
		{
			"id": "missions",
			"title": "Missions",
			"subtitle": "Contracts, Warp Core & Sector Jumps",
			"code": CONSOLE_MISSIONS,
		},
		{
			"id": "fabricator",
			"title": "Fabricator",
			"subtitle": "Craft & Launch Custom 2D Drones",
			"code": CONSOLE_FABRICATOR,
		},
		{
			"id": "widgets",
			"title": "Widgets",
			"subtitle": "Native Godot 4 Component Atlas",
			"code": CONSOLE_WIDGETS,
		},
	]


static func get_console(console_id: String) -> Dictionary:
	match console_id.strip_edges().to_lower():
		"bridge":
			return get_consoles()[0]
		"missions":
			return get_consoles()[1]
		"fabricator":
			return get_consoles()[2]
		"widgets":
			return get_consoles()[3]
		"burn_chat":
			return {
				"id": "burn_chat",
				"title": "🔥 Chat Burned",
				"subtitle": "Easter Egg Reward",
				"code": CONSOLE_BURN_THE_CHAT,
			}
		"warp_calc":
			return {
				"id": "warp_calc",
				"title": "Warp Calculator",
				"subtitle": "Reactive AURA Tool",
				"code": CONSOLE_WARP_CALC,
			}
		_:
			return get_consoles()[0]


static func match_offline_prompt(prompt_text: String) -> Dictionary:
	var q := prompt_text.strip_edges().to_lower()
	if q.contains("warp") or q.contains("calc") or q.contains("jump") or q.contains("fuel"):
		return get_console("warp_calc")
	if q.contains("drone") or q.contains("craft") or q.contains("fabricat") or q.contains("form") or q.contains("build"):
		return get_console("fabricator")
	if q.contains("mission") or q.contains("contract") or q.contains("core") or q.contains("sector") or q.contains("upgrade"):
		return get_console("missions")
	if q.contains("widget") or q.contains("atlas") or q.contains("modal") or q.contains("code") or q.contains("component"):
		return get_console("widgets")
	return get_console("bridge")
