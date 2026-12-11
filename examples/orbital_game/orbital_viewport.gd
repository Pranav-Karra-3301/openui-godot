class_name OpenUIOrbitalViewport
extends Control
## Live 60 FPS procedural 2D space game canvas for "ORBITAL // ZERO" (openui-godot flagship demo).
## Crisp anti-aliased vector art via `_draw()`, interactive asteroid mining, autonomous drones,
## sector palettes, ship subsystems, Astro-Neko space cat, and Burn-the-Chat Easter Eggs.

signal asteroid_mined(credits_earned: int, ore_type: String)
signal drone_returned(callsign: String, credits_earned: int)
signal easter_egg_found(egg_id: String, title: String, bonus_credits: int)

const _DEFAULT_VIEWPORT := Vector2(760.0, 720.0)
const _ASTEROID_COUNT := 7
const _MAX_DRONES := 16
const _MAX_PARTICLES := 360
const _FIXED_DT := 1.0 / 60.0

const _ORE_TYPES := [
	{ "name": "Titanium", "color": Color("#38BDF8") },
	{ "name": "Aetherium", "color": Color("#C084FC") },
	{ "name": "Helium-3", "color": Color("#34D399") },
	{ "name": "Solarite", "color": Color("#FBBF24") },
]

const _SECTOR_PALETTES := {
	"titan": {
		"bg_top": Color("#050711"),
		"bg_mid": Color("#090F22"),
		"bg_bottom": Color("#0C142B"),
		"nebula_a": Color("#1D4ED8"),
		"nebula_b": Color("#06B6D4"),
		"nebula_c": Color("#6366F1"),
		"planet_light": Color("#7DD3FC"),
		"planet_base": Color("#2563EB"),
		"planet_band": Color("#38BDF8"),
		"planet_shadow": Color("#0A1330"),
		"ring_outer": Color("#BAE6FD"),
		"ring_inner": Color("#60A5FA"),
		"warp_tint": Color("#7DD3FC"),
	},
	"kepler": {
		"bg_top": Color("#030A0C"),
		"bg_mid": Color("#07181E"),
		"bg_bottom": Color("#0B2429"),
		"nebula_a": Color("#0D9488"),
		"nebula_b": Color("#10B981"),
		"nebula_c": Color("#38BDF8"),
		"planet_light": Color("#6EE7B7"),
		"planet_base": Color("#0F766E"),
		"planet_band": Color("#34D399"),
		"planet_shadow": Color("#052422"),
		"ring_outer": Color("#A7F3D0"),
		"ring_inner": Color("#FDE68A"),
		"warp_tint": Color("#6EE7B7"),
	},
	"nebula": {
		"bg_top": Color("#090514"),
		"bg_mid": Color("#160B2B"),
		"bg_bottom": Color("#220E3A"),
		"nebula_a": Color("#9333EA"),
		"nebula_b": Color("#EC4899"),
		"nebula_c": Color("#6366F1"),
		"planet_light": Color("#F0ABFC"),
		"planet_base": Color("#7E22CE"),
		"planet_band": Color("#E879F9"),
		"planet_shadow": Color("#1F0838"),
		"ring_outer": Color("#F5D0FE"),
		"ring_inner": Color("#F472B6"),
		"warp_tint": Color("#E879F9"),
	},
	"solaris": {
		"bg_top": Color("#100705"),
		"bg_mid": Color("#200E09"),
		"bg_bottom": Color("#2C150C"),
		"nebula_a": Color("#EA580C"),
		"nebula_b": Color("#F59E0B"),
		"nebula_c": Color("#DC2626"),
		"planet_light": Color("#FDE68A"),
		"planet_base": Color("#D97706"),
		"planet_band": Color("#FB923C"),
		"planet_shadow": Color("#3B1307"),
		"ring_outer": Color("#FEF08A"),
		"ring_inner": Color("#FDBA74"),
		"warp_tint": Color("#FDE68A"),
	},
}

const _DRONE_PAINTS := {
	"cobalt": {
		"primary": Color("#3894FF"),
		"glow": Color("#7DD3FC"),
		"dark": Color("#1D4ED8"),
	},
	"ember": {
		"primary": Color("#FF6B35"),
		"glow": Color("#FDBA74"),
		"dark": Color("#C2410C"),
	},
	"emerald": {
		"primary": Color("#16D983"),
		"glow": Color("#86EFAC"),
		"dark": Color("#047857"),
	},
	"gold": {
		"primary": Color("#FFD23F"),
		"glow": Color("#FEF08A"),
		"dark": Color("#B45309"),
	},
}

# Simulation clock & deterministic RNG
var _time: float = 0.0
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()

# Ship controls & visual states
var _thrust_target: float = 35.0
var _thrust_visual: float = 35.0
var _shields_enabled: bool = true
var _auto_laser_enabled: bool = false
var _cloak_enabled: bool = false
var _disco_enabled: bool = false
var _red_alert_enabled: bool = false
var _golden_hull_enabled: bool = false

var _shield_alpha: float = 1.0
var _cloak_alpha: float = 0.0
var _disco_alpha: float = 0.0
var _red_alert_alpha: float = 0.0
var _golden_alpha: float = 0.0

var _turret_angle: float = -PI * 0.5
var _auto_laser_cooldown: float = 1.1
var _repair_fx_timer: float = 0.0
var _repair_fx_duration: float = 1.65
var _exhaust_accum: float = 0.0
var _gold_trail_accum: float = 0.0
var _disco_spark_accum: float = 0.0

# Sector palette interpolation
var _sector_name: String = "titan"
var _cur_palette: Dictionary = {}
var _target_palette: Dictionary = {}

# Planet moon orbit
var _moon_angle: float = 0.85

# World entities
var _stars: Array = []
var _asteroids: Array = []
var _drones: Array = []
var _lasers: Array = []
var _particles: Array = []
var _floating_texts: Array = []
var _chat_bubbles: Array = []
var _next_asteroid_id: int = 1

# Astro-Neko space cat (Easter Egg)
var _cat_u: float = 0.62
var _cat_base_v: float = 0.148
var _cat_spin_timer: float = 0.0
var _cat_spin_duration: float = 1.15
var _cat_puff_accum: float = 0.0

# Easter egg badge state
var _eggs_found: int = 0
var _eggs_total: int = 4

# Pointer / hover state
var _hover_pos: Vector2 = Vector2(-1000.0, -1000.0)
var _is_hovered: bool = false
var _hovered_asteroid_idx: int = -1
var _hovered_cat: bool = false
var _hovered_burn_btn: bool = false
var _pressed_burn_btn: bool = false

# Reusable StyleBoxes for crisp zero-allocation corner HUD drawing
var _sb_pill: StyleBoxFlat = null
var _sb_egg_pill: StyleBoxFlat = null
var _sb_egg_pill_gold: StyleBoxFlat = null
var _sb_burn_btn: StyleBoxFlat = null
var _sb_burn_btn_hover: StyleBoxFlat = null
var _sb_drone_tag: StyleBoxFlat = null
var _sb_chat_bubble: StyleBoxFlat = null
var _sb_chat_char: StyleBoxFlat = null
var _bold_font: FontVariation = null
var _mono_font: SystemFont = null


func _init() -> void:
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	custom_minimum_size = Vector2(360.0, 320.0)

	_rng.seed = 4204
	_cur_palette = _copy_palette("titan")
	_target_palette = _copy_palette("titan")
	_init_styleboxes()
	_init_stars()
	_init_asteroids()


func _ready() -> void:
	set_process(true)
	queue_redraw()


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		queue_redraw()
	elif what == NOTIFICATION_MOUSE_EXIT:
		_is_hovered = false
		_hovered_asteroid_idx = -1
		_hovered_cat = false
		_hovered_burn_btn = false
		_pressed_burn_btn = false
		mouse_default_cursor_shape = Control.CURSOR_ARROW
		tooltip_text = ""
		queue_redraw()


func _process(delta: float) -> void:
	var dt := clampf(delta, 0.0, 0.05)
	_step_simulation(dt)
	queue_redraw()


# ==============================================================================
# PUBLIC API CONTRACT
# ==============================================================================

func set_thrust(pct: float) -> void:
	_thrust_target = clampf(pct, 0.0, 100.0)
	if not is_inside_tree():
		_thrust_visual = _thrust_target
	else:
		_thrust_visual = lerpf(_thrust_visual, _thrust_target, 0.35)
	queue_redraw()


func set_systems(shields: bool, auto_laser: bool, cloak: bool, disco: bool) -> void:
	var was_disco := _disco_enabled
	_shields_enabled = shields
	_auto_laser_enabled = auto_laser
	_cloak_enabled = cloak
	_disco_enabled = disco
	if not is_inside_tree():
		_shield_alpha = 1.0 if shields else 0.0
		_cloak_alpha = 1.0 if cloak else 0.0
		_disco_alpha = 1.0 if disco else 0.0
	if disco and not was_disco:
		_spawn_disco_burst()
	queue_redraw()


func set_red_alert(enabled: bool) -> void:
	_red_alert_enabled = enabled
	if not is_inside_tree():
		_red_alert_alpha = 1.0 if enabled else 0.0
	queue_redraw()


func set_golden_hull(enabled: bool) -> void:
	var was_golden := _golden_hull_enabled
	_golden_hull_enabled = enabled
	if not is_inside_tree():
		_golden_alpha = 1.0 if enabled else 0.0
	if enabled and not was_golden:
		_spawn_golden_celebration()
	queue_redraw()


func set_sector_palette(sector_name: String) -> void:
	var key := sector_name.strip_edges().to_lower()
	if not _SECTOR_PALETTES.has(key):
		key = "titan"
	_sector_name = key
	_target_palette = _copy_palette(key)
	if not is_inside_tree():
		_cur_palette = _copy_palette(key)
	queue_redraw()


func spawn_drone(callsign: String, chassis: String, paint: String, modules: Array = []) -> void:
	var clean_callsign := callsign.strip_edges()
	if clean_callsign.is_empty():
		clean_callsign = "DRN-%02d" % (_drones.size() + 1)

	if _drones.size() >= _MAX_DRONES:
		_drones.pop_front()

	var ship_pos := _get_ship_position()
	var target_idx := _pick_drone_target_asteroid_index()
	var fallback_target := _viewport_size() * Vector2(
		_rng.randf_range(0.24, 0.80),
		_rng.randf_range(0.26, 0.78)
	)
	var target_pos := _get_asteroid_position(_asteroids[target_idx]) if target_idx >= 0 else fallback_target
	var paint_info := _resolve_drone_paint(paint)
	var mod_flags := _parse_drone_modules(modules)
	var launch_side := -1.0 if (_drones.size() % 2 == 0) else 1.0

	var drone := {
		"callsign": clean_callsign,
		"chassis": chassis.strip_edges().to_lower(),
		"paint": paint_info,
		"modules": mod_flags,
		"phase": "launch",
		"phase_t": 0.0,
		"launch_dur": 1.15 if not bool(mod_flags["turbo"]) else 0.85,
		"mine_dur": 1.25 if not bool(mod_flags["twin_beam"]) else 0.95,
		"return_dur": 1.10 if not bool(mod_flags["turbo"]) else 0.82,
		"start_pos": ship_pos + Vector2(launch_side * 22.0, 18.0),
		"pos": ship_pos + Vector2(launch_side * 22.0, 18.0),
		"prev_pos": ship_pos + Vector2(launch_side * 22.0, 18.0),
		"target_asteroid_id": int(_asteroids[target_idx]["id"]) if target_idx >= 0 else -1,
		"target_pos": target_pos,
		"hover_offset": Vector2(_rng.randf_range(-34.0, 34.0), _rng.randf_range(-34.0, -18.0)),
		"ctrl_offset": Vector2(launch_side * _rng.randf_range(48.0, 86.0), _rng.randf_range(-42.0, 26.0)),
		"ore_color": _asteroids[target_idx]["ore_color"] if target_idx >= 0 else Color("#38BDF8"),
		"angle": -PI * 0.5,
		"trail": PackedVector2Array(),
		"spark_accum": 0.0,
	}
	_drones.append(drone)

	# Launch pop particles
	var p_col: Color = paint_info["glow"]
	for i in range(8):
		var a := _rng.randf_range(0.0, TAU)
		var spd := _rng.randf_range(24.0, 72.0)
		_add_particle({
			"kind": "dot",
			"pos": drone["pos"],
			"vel": Vector2(cos(a), sin(a)) * spd,
			"life": 0.0,
			"max_life": _rng.randf_range(0.25, 0.50),
			"size": _rng.randf_range(1.8, 3.6),
			"color": p_col,
		})
	queue_redraw()


func trigger_burn_the_chat() -> void:
	var vp := _viewport_size()
	var s := _viewport_scale(vp)
	var bw := clampf(226.0 * s, 178.0, 252.0)
	var bh := clampf(96.0 * s, 78.0, 108.0)

	var offset_idx := _chat_bubbles.size() % 3
	var cx := clampf(vp.x * (0.76 - offset_idx * 0.06), bw * 0.5 + 24.0, vp.x - bw * 0.5 - 20.0)
	var cy := clampf(vp.y * (0.33 + offset_idx * 0.09), bh * 0.5 + 56.0, vp.y - bh * 0.5 - 70.0)

	var bubble := {
		"pos": Vector2(cx, cy),
		"size": Vector2(bw, bh),
		"age": 0.0,
		"duration": 3.4,
		"ember_accum": 0.0,
		"seed_offset": _rng.randf_range(0.0, 100.0),
	}
	_chat_bubbles.append(bubble)
	if _chat_bubbles.size() > 4:
		_chat_bubbles.pop_front()

	# Initial ignition flash burst along bottom edge of bubble
	for i in range(22):
		var px := cx + _rng.randf_range(-bw * 0.45, bw * 0.45)
		var py := cy + bh * 0.42 + _rng.randf_range(-6.0, 6.0)
		_add_particle({
			"kind": "ember",
			"pos": Vector2(px, py),
			"vel": Vector2(_rng.randf_range(-32.0, 32.0), _rng.randf_range(-95.0, -35.0)),
			"life": 0.0,
			"max_life": _rng.randf_range(0.55, 1.25),
			"size": _rng.randf_range(2.2, 4.8),
			"color": Color("#FF8A00") if i % 2 == 0 else Color("#FFE066"),
		})

	_add_floating_text(
		Vector2(cx, cy - bh * 0.62),
		"BURN THE CHAT! +100 Cr",
		Color("#FFB020"),
		14
	)
	easter_egg_found.emit("burn_chat", "Chat Burned!", 100)
	queue_redraw()


func trigger_hull_repair_fx() -> void:
	_repair_fx_timer = _repair_fx_duration
	var ship_pos := _get_ship_position()
	var s := _viewport_scale(_viewport_size())
	for i in range(38):
		var angle := (float(i) / 38.0) * TAU + _rng.randf_range(-0.18, 0.18)
		var dist := _rng.randf_range(38.0, 78.0) * s
		var col := Color("#34D399") if i % 3 != 0 else Color("#A7F3D0")
		_add_particle({
			"kind": "plus" if i % 2 == 0 else "star",
			"pos": ship_pos + Vector2(cos(angle), sin(angle)) * dist,
			"vel": Vector2(-cos(angle), -sin(angle)) * _rng.randf_range(26.0, 52.0)
				+ Vector2(-sin(angle), cos(angle)) * _rng.randf_range(28.0, 58.0),
			"life": 0.0,
			"max_life": _rng.randf_range(0.75, 1.45),
			"size": _rng.randf_range(3.5, 6.2) * s,
			"color": col,
			"orbit_anchor": true,
		})
	_add_floating_text(ship_pos + Vector2(0.0, -76.0 * s), "+ HULL REPAIRED", Color("#34D399"), 13)
	queue_redraw()


func set_easter_egg_count(found: int, total: int) -> void:
	_eggs_found = maxi(0, found)
	_eggs_total = maxi(1, total)
	queue_redraw()


func get_radar_points() -> Array:
	var vp := _viewport_size()
	var w := maxf(1.0, vp.x)
	var h := maxf(1.0, vp.y)
	var points: Array = []

	for ast in _asteroids:
		var a: Dictionary = ast
		if not bool(a["alive"]):
			continue
		var pos := _get_asteroid_position(a)
		var nx := snappedf(clampf((pos.x / w) * 100.0, 2.0, 98.0), 0.1)
		var ny := snappedf(clampf((1.0 - (pos.y / h)) * 100.0, 2.0, 98.0), 0.1)
		var nz := snappedf(float(a["radius"]), 0.1)
		points.append({
			"x": nx,
			"y": ny,
			"z": nz,
			"label": str(a["ore_type"]),
		})

	for dr in _drones:
		var d: Dictionary = dr
		var dpos: Vector2 = d["pos"]
		var nx := snappedf(clampf((dpos.x / w) * 100.0, 2.0, 98.0), 0.1)
		var ny := snappedf(clampf((1.0 - (dpos.y / h)) * 100.0, 2.0, 98.0), 0.1)
		points.append({
			"x": nx,
			"y": ny,
			"z": 12.0,
			"label": str(d["callsign"]),
		})

	return points


func step_demo_time(seconds: float) -> void:
	var remaining := maxf(0.0, seconds)
	if remaining <= 0.0:
		queue_redraw()
		return
	var max_steps := 3600
	var steps := 0
	while remaining > 0.0001 and steps < max_steps:
		var dt := minf(_FIXED_DT, remaining)
		_step_simulation(dt)
		remaining -= dt
		steps += 1
	queue_redraw()


# ==============================================================================
# INITIALIZATION HELPERS
# ==============================================================================

func _init_styleboxes() -> void:
	_sb_pill = StyleBoxFlat.new()
	OpenUITheme.apply_crisp_corners(_sb_pill, OpenUITheme.RADIUS_PILL, OpenUITheme.RADIUS_PILL)
	_sb_pill.bg_color = Color(0.04, 0.06, 0.12, 0.80)
	_sb_pill.border_color = Color(0.55, 0.78, 1.0, 0.22)
	_sb_pill.set_border_width_all(1)

	_sb_egg_pill = StyleBoxFlat.new()
	OpenUITheme.apply_crisp_corners(_sb_egg_pill, OpenUITheme.RADIUS_PILL, OpenUITheme.RADIUS_PILL)
	_sb_egg_pill.bg_color = Color(1.0, 1.0, 1.0, 0.07)
	_sb_egg_pill.border_color = Color(1.0, 1.0, 1.0, 0.14)
	_sb_egg_pill.set_border_width_all(1)

	_sb_egg_pill_gold = StyleBoxFlat.new()
	OpenUITheme.apply_crisp_corners(_sb_egg_pill_gold, OpenUITheme.RADIUS_PILL, OpenUITheme.RADIUS_PILL)
	_sb_egg_pill_gold.bg_color = Color(0.98, 0.78, 0.16, 0.18)
	_sb_egg_pill_gold.border_color = Color(1.0, 0.84, 0.28, 0.55)
	_sb_egg_pill_gold.set_border_width_all(1)

	_sb_burn_btn = StyleBoxFlat.new()
	OpenUITheme.apply_crisp_corners(_sb_burn_btn, OpenUITheme.RADIUS_L, 12)
	_sb_burn_btn.bg_color = Color(0.07, 0.09, 0.16, 0.84)
	_sb_burn_btn.border_color = Color(1.0, 0.52, 0.18, 0.34)
	_sb_burn_btn.set_border_width_all(1)

	_sb_burn_btn_hover = StyleBoxFlat.new()
	OpenUITheme.apply_crisp_corners(_sb_burn_btn_hover, OpenUITheme.RADIUS_L, 12)
	_sb_burn_btn_hover.bg_color = Color(0.24, 0.11, 0.06, 0.92)
	_sb_burn_btn_hover.border_color = Color(1.0, 0.65, 0.22, 0.88)
	_sb_burn_btn_hover.set_border_width_all(1)

	_sb_drone_tag = StyleBoxFlat.new()
	OpenUITheme.apply_crisp_corners(_sb_drone_tag, OpenUITheme.RADIUS_S, 8)
	_sb_drone_tag.bg_color = Color(0.04, 0.06, 0.12, 0.82)
	_sb_drone_tag.border_color = Color(0.50, 0.76, 1.0, 0.40)
	_sb_drone_tag.set_border_width_all(1)

	_sb_chat_bubble = StyleBoxFlat.new()
	OpenUITheme.apply_crisp_corners(_sb_chat_bubble, OpenUITheme.RADIUS_PILL, OpenUITheme.RADIUS_PILL)
	_sb_chat_bubble.bg_color = Color(0.22, 0.24, 0.29, 0.95)
	_sb_chat_bubble.border_color = Color(0.45, 0.49, 0.58, 0.72)
	_sb_chat_bubble.set_border_width_all(1)

	_sb_chat_char = StyleBoxFlat.new()
	OpenUITheme.apply_crisp_corners(_sb_chat_char, OpenUITheme.RADIUS_PILL, OpenUITheme.RADIUS_PILL)
	_sb_chat_char.bg_color = Color(0.08, 0.05, 0.04, 0.94)
	_sb_chat_char.border_color = Color(1.0, 0.38, 0.06, 0.70)
	_sb_chat_char.set_border_width_all(1)


func _init_stars() -> void:
	_stars.clear()
	var tints := [
		Color("#FFFFFF"),
		Color("#DCEBFF"),
		Color("#C7E8FF"),
		Color("#FFEBD2"),
		Color("#D8D4FF"),
	]
	for i in range(108):
		var layer := 0
		if i >= 88:
			layer = 2
		elif i >= 52:
			layer = 1
		var star_sz := _rng.randf_range(0.75, 1.35)
		if layer == 1:
			star_sz = _rng.randf_range(1.2, 2.0)
		elif layer == 2:
			star_sz = _rng.randf_range(1.9, 2.85)
		_stars.append({
			"u": _rng.randf(),
			"v": _rng.randf(),
			"layer": layer,
			"size": star_sz,
			"phase": _rng.randf_range(0.0, TAU),
			"twinkle_speed": _rng.randf_range(1.3, 3.6),
			"tint": tints[_rng.randi_range(0, tints.size() - 1)],
		})


func _init_asteroids() -> void:
	_asteroids.clear()
	# Curated well-balanced orbital slots clear of ship center, planet, and corner HUD
	var configs := [
		{ "rx": 0.34, "ry": 0.28, "ang": 0.38, "spd": 0.14, "r": 24.0, "ore": 0 },
		{ "rx": 0.38, "ry": 0.31, "ang": 1.48, "spd": -0.11, "r": 21.0, "ore": 1 },
		{ "rx": 0.35, "ry": 0.27, "ang": 2.48, "spd": 0.12, "r": 26.0, "ore": 2 },
		{ "rx": 0.32, "ry": 0.25, "ang": 3.55, "spd": -0.15, "r": 18.5, "ore": 3 },
		{ "rx": 0.39, "ry": 0.32, "ang": 4.92, "spd": 0.10, "r": 23.0, "ore": 0 },
		{ "rx": 0.27, "ry": 0.23, "ang": 5.75, "spd": -0.13, "r": 19.5, "ore": 1 },
		{ "rx": 0.41, "ry": 0.24, "ang": 0.96, "spd": 0.09, "r": 22.0, "ore": 2 },
	]
	for i in range(mini(_ASTEROID_COUNT, configs.size())):
		var cfg: Dictionary = configs[i]
		_asteroids.append(_make_asteroid(
			float(cfg["rx"]),
			float(cfg["ry"]),
			float(cfg["ang"]),
			float(cfg["spd"]),
			float(cfg["r"]),
			int(cfg["ore"]),
			1.0
		))


func _make_asteroid(
	rx: float,
	ry: float,
	angle: float,
	speed: float,
	radius: float,
	ore_idx: int,
	initial_scale: float
) -> Dictionary:
	var ore_entry: Dictionary = _ORE_TYPES[posmod(ore_idx, _ORE_TYPES.size())]
	var vert_count := _rng.randi_range(8, 10)
	var verts := PackedVector2Array()
	for i in range(vert_count):
		var a := (float(i) / float(vert_count)) * TAU + _rng.randf_range(-0.14, 0.14)
		var rad := radius * _rng.randf_range(0.76, 1.14)
		verts.append(Vector2(cos(a) * rad, sin(a) * rad))

	var craters: Array = []
	var crater_count := _rng.randi_range(2, 3)
	for c in range(crater_count):
		var ca := _rng.randf_range(0.0, TAU)
		var cd := radius * _rng.randf_range(0.18, 0.46)
		craters.append({
			"offset": Vector2(cos(ca) * cd, sin(ca) * cd),
			"r": radius * _rng.randf_range(0.13, 0.23),
		})

	var crystal_angle := _rng.randf_range(0.0, TAU)
	var ast := {
		"id": _next_asteroid_id,
		"orbit_rx": rx,
		"orbit_ry": ry,
		"orbit_angle": angle,
		"orbit_speed": speed,
		"rot": _rng.randf_range(0.0, TAU),
		"rot_speed": _rng.randf_range(-0.65, 0.65),
		"radius": radius,
		"ore_type": str(ore_entry["name"]),
		"ore_color": ore_entry["color"],
		"verts": verts,
		"craters": craters,
		"crystal_angle": crystal_angle,
		"alive": true,
		"respawn_timer": 0.0,
		"scale_in": initial_scale,
		"hit_flash": 0.0,
	}
	_next_asteroid_id += 1
	return ast


func _copy_palette(key: String) -> Dictionary:
	var src: Dictionary = _SECTOR_PALETTES.get(key, _SECTOR_PALETTES["titan"])
	var out: Dictionary = {}
	for k in src.keys():
		out[k] = src[k]
	return out


func _resolve_drone_paint(paint: String) -> Dictionary:
	var key := paint.strip_edges().to_lower()
	if _DRONE_PAINTS.has(key):
		return _DRONE_PAINTS[key]
	if key.contains("blue") or key.contains("cyan"):
		return _DRONE_PAINTS["cobalt"]
	if key.contains("red") or key.contains("orange") or key.contains("fire"):
		return _DRONE_PAINTS["ember"]
	if key.contains("green") or key.contains("jade") or key.contains("mint"):
		return _DRONE_PAINTS["emerald"]
	if key.contains("yellow") or key.contains("amber"):
		return _DRONE_PAINTS["gold"]
	if Color.html_is_valid(key):
		var c := Color.html(key)
		return {
			"primary": c,
			"glow": c.lightened(0.35),
			"dark": c.darkened(0.35),
		}
	return _DRONE_PAINTS["cobalt"]


func _parse_drone_modules(modules: Array) -> Dictionary:
	var flags := {
		"shield": false,
		"twin_beam": false,
		"turbo": false,
	}
	for m in modules:
		var s := str(m).strip_edges().to_lower()
		if s.contains("shield") or s.contains("deflect") or s.contains("armor"):
			flags["shield"] = true
		if s.contains("laser") or s.contains("drill") or s.contains("beam") or s.contains("cutter"):
			flags["twin_beam"] = true
		if s.contains("boost") or s.contains("turbo") or s.contains("thruster") or s.contains("warp"):
			flags["turbo"] = true
	return flags


# ==============================================================================
# SIMULATION STEP (LIVE & DETERMINISTIC DEMO STEP)
# ==============================================================================

func _step_simulation(dt: float) -> void:
	_time += dt

	# Smoothly converge visual control states
	var fast_blend := minf(1.0, dt * 9.0)
	var sys_blend := minf(1.0, dt * 6.5)
	_thrust_visual = lerpf(_thrust_visual, _thrust_target, fast_blend)
	_shield_alpha = lerpf(_shield_alpha, 1.0 if _shields_enabled else 0.0, sys_blend)
	_cloak_alpha = lerpf(_cloak_alpha, 1.0 if _cloak_enabled else 0.0, sys_blend)
	_disco_alpha = lerpf(_disco_alpha, 1.0 if _disco_enabled else 0.0, sys_blend)
	_red_alert_alpha = lerpf(_red_alert_alpha, 1.0 if _red_alert_enabled else 0.0, sys_blend)
	_golden_alpha = lerpf(_golden_alpha, 1.0 if _golden_hull_enabled else 0.0, sys_blend)

	# Smooth sector palette lerp
	var pal_blend := minf(1.0, dt * 4.5)
	for k in _target_palette.keys():
		var cur_c: Color = _cur_palette.get(k, _target_palette[k])
		var tgt_c: Color = _target_palette[k]
		_cur_palette[k] = cur_c.lerp(tgt_c, pal_blend)

	# Planet moon orbit
	_moon_angle = fmod(_moon_angle + dt * 0.42, TAU)

	# Starfield downward drift + warp acceleration
	var thrust_norm := clampf(_thrust_visual / 100.0, 0.0, 1.0)
	var warp_boost := pow(clampf((_thrust_visual - 42.0) / 58.0, 0.0, 1.0), 1.45)
	for st in _stars:
		var sdict: Dictionary = st
		var layer := int(sdict["layer"])
		var base_speed := 0.008 + float(layer) * 0.011
		var speed := base_speed * (1.0 + thrust_norm * 1.4 + warp_boost * 9.5)
		sdict["v"] = fposmod(float(sdict["v"]) + speed * dt, 1.0)

	# Ship exhaust particles & golden stardust / disco sparkles
	var ship_pos := _get_ship_position()
	var s := _viewport_scale(_viewport_size())
	_exhaust_accum += dt * lerpf(10.0, 48.0, thrust_norm)
	while _exhaust_accum >= 1.0:
		_exhaust_accum -= 1.0
		var side := -1.0 if _rng.randf() < 0.5 else 1.0
		var nozzle := ship_pos + Vector2(side * 15.5 * s, 42.0 * s)
		var flame_col := _get_thruster_primary_color(side)
		_add_particle({
			"kind": "dot",
			"pos": nozzle + Vector2(_rng.randf_range(-2.5, 2.5) * s, 0.0),
			"vel": Vector2(_rng.randf_range(-14.0, 14.0), lerpf(70.0, 230.0, thrust_norm)) * s,
			"life": 0.0,
			"max_life": _rng.randf_range(0.22, 0.45),
			"size": _rng.randf_range(1.6, 3.6) * s,
			"color": flame_col,
		})

	if _golden_alpha > 0.15:
		_gold_trail_accum += dt * 24.0 * _golden_alpha
		while _gold_trail_accum >= 1.0:
			_gold_trail_accum -= 1.0
			var wing_x := _rng.randf_range(-46.0, 46.0) * s
			var wing_y := _rng.randf_range(-10.0, 34.0) * s
			_add_particle({
				"kind": "star",
				"pos": ship_pos + Vector2(wing_x, wing_y),
				"vel": Vector2(_rng.randf_range(-18.0, 18.0), lerpf(42.0, 128.0, thrust_norm)) * s,
				"life": 0.0,
				"max_life": _rng.randf_range(0.45, 0.95),
				"size": _rng.randf_range(2.6, 5.2) * s,
				"color": Color("#FFE066") if _rng.randf() > 0.35 else Color("#FFF8D6"),
			})

	if _disco_alpha > 0.2:
		_disco_spark_accum += dt * 16.0 * _disco_alpha
		while _disco_spark_accum >= 1.0:
			_disco_spark_accum -= 1.0
			var da := _rng.randf_range(0.0, TAU)
			var dr := _rng.randf_range(40.0, 74.0) * s
			var hue := fposmod(_time * 0.65 + _rng.randf(), 1.0)
			_add_particle({
				"kind": "star",
				"pos": ship_pos + Vector2(cos(da), sin(da)) * dr,
				"vel": Vector2(cos(da), sin(da)) * _rng.randf_range(18.0, 56.0) * s,
				"life": 0.0,
				"max_life": _rng.randf_range(0.4, 0.8),
				"size": _rng.randf_range(2.8, 5.4) * s,
				"color": Color.from_hsv(hue, 0.88, 1.0),
			})

	# Repair scan timer
	if _repair_fx_timer > 0.0:
		_repair_fx_timer = maxf(0.0, _repair_fx_timer - dt)

	# Asteroids orbit & respawn
	for i in range(_asteroids.size()):
		var a: Dictionary = _asteroids[i]
		if bool(a["alive"]):
			a["orbit_angle"] = fposmod(float(a["orbit_angle"]) + float(a["orbit_speed"]) * dt, TAU)
			a["rot"] = fposmod(float(a["rot"]) + float(a["rot_speed"]) * dt, TAU)
			a["scale_in"] = minf(1.0, float(a["scale_in"]) + dt * 2.4)
			a["hit_flash"] = maxf(0.0, float(a["hit_flash"]) - dt * 4.5)
		else:
			a["respawn_timer"] = float(a["respawn_timer"]) - dt
			if float(a["respawn_timer"]) <= 0.0:
				var next_ore := _rng.randi_range(0, _ORE_TYPES.size() - 1)
				var new_ast := _make_asteroid(
					float(a["orbit_rx"]),
					float(a["orbit_ry"]),
					fposmod(float(a["orbit_angle"]) + _rng.randf_range(0.9, 2.2), TAU),
					float(a["orbit_speed"]),
					_rng.randf_range(18.0, 26.5),
					next_ore,
					0.05
				)
				_asteroids[i] = new_ast

	# Auto-laser turret aiming & firing
	var nearest_idx := _find_nearest_alive_asteroid_index(ship_pos)
	if nearest_idx >= 0:
		var target_pos := _get_asteroid_position(_asteroids[nearest_idx])
		var desired_angle := (target_pos - (ship_pos + Vector2(0.0, -8.0 * s))).angle()
		_turret_angle = lerp_angle(_turret_angle, desired_angle, minf(1.0, dt * 7.5))
	else:
		_turret_angle = lerp_angle(_turret_angle, -PI * 0.5 + sin(_time * 1.4) * 0.4, minf(1.0, dt * 3.0))

	if _auto_laser_enabled:
		_auto_laser_cooldown -= dt
		if _auto_laser_cooldown <= 0.0 and nearest_idx >= 0:
			_auto_laser_cooldown = 2.25
			_mine_asteroid_at_index(nearest_idx, true)
	else:
		_auto_laser_cooldown = minf(_auto_laser_cooldown, 0.55)

	# Astro-Neko space cat drift & happy spin
	_cat_u = fposmod(_cat_u + dt * 0.028, 1.0)
	if _cat_spin_timer > 0.0:
		_cat_spin_timer = maxf(0.0, _cat_spin_timer - dt)
	_cat_puff_accum += dt * 7.5
	while _cat_puff_accum >= 1.0:
		_cat_puff_accum -= 1.0
		var cat_pos := _get_cat_position()
		_add_particle({
			"kind": "dot",
			"pos": cat_pos + Vector2(-17.0 * s, 5.0 * s),
			"vel": Vector2(_rng.randf_range(-28.0, -14.0), _rng.randf_range(-8.0, 10.0)) * s,
			"life": 0.0,
			"max_life": _rng.randf_range(0.42, 0.75),
			"size": _rng.randf_range(2.0, 4.2) * s,
			"color": Color("#F9A8D4") if _rng.randf() > 0.5 else Color("#A5F3FC"),
		})

	# Update autonomous mining drones
	_step_drones(dt, ship_pos, s)

	# Update active laser beams
	for i in range(_lasers.size() - 1, -1, -1):
		var beam: Dictionary = _lasers[i]
		beam["age"] = float(beam["age"]) + dt
		if float(beam["age"]) >= float(beam["duration"]):
			_lasers.remove_at(i)

	# Update burning AI chat bubbles
	_step_chat_bubbles(dt, s)

	# Update particles
	for i in range(_particles.size() - 1, -1, -1):
		var p: Dictionary = _particles[i]
		p["life"] = float(p["life"]) + dt
		if float(p["life"]) >= float(p["max_life"]):
			_particles.remove_at(i)
			continue
		var vel: Vector2 = p["vel"]
		var pos: Vector2 = p["pos"] + vel * dt
		if str(p["kind"]) == "ember":
			vel.x += sin(_time * 9.0 + pos.y * 0.05) * 42.0 * dt
			vel.y -= 18.0 * dt
		elif str(p["kind"]) == "shard":
			vel *= maxf(0.0, 1.0 - dt * 1.4)
			p["rot"] = float(p.get("rot", 0.0)) + float(p.get("rot_speed", 3.0)) * dt
		elif bool(p.get("orbit_anchor", false)):
			var to_ship := ship_pos - pos
			vel = vel.lerp(to_ship * 2.1, minf(1.0, dt * 3.5))
		p["pos"] = pos
		p["vel"] = vel

	# Update floating texts
	for i in range(_floating_texts.size() - 1, -1, -1):
		var ft: Dictionary = _floating_texts[i]
		ft["age"] = float(ft["age"]) + dt
		if float(ft["age"]) >= float(ft["duration"]):
			_floating_texts.remove_at(i)
			continue
		ft["pos"] = (ft["pos"] as Vector2) + Vector2(0.0, -34.0 * dt)


func _step_drones(dt: float, ship_pos: Vector2, s: float) -> void:
	for i in range(_drones.size() - 1, -1, -1):
		var d: Dictionary = _drones[i]
		d["prev_pos"] = d["pos"]
		var phase := str(d["phase"])
		var target_pos := _resolve_drone_target_pos(d)
		d["target_pos"] = target_pos

		if phase == "launch":
			d["phase_t"] = float(d["phase_t"]) + dt
			var dur := maxf(0.1, float(d["launch_dur"]))
			var t := clampf(float(d["phase_t"]) / dur, 0.0, 1.0)
			var ease_t := 1.0 - pow(1.0 - t, 3.0)
			var p0: Vector2 = d["start_pos"]
			var p2: Vector2 = target_pos + (d["hover_offset"] as Vector2) * s
			var p1: Vector2 = p0.lerp(p2, 0.5) + (d["ctrl_offset"] as Vector2) * s
			d["pos"] = _quad_bezier(p0, p1, p2, ease_t)
			if t >= 1.0:
				d["phase"] = "mining"
				d["phase_t"] = 0.0
		elif phase == "mining":
			d["phase_t"] = float(d["phase_t"]) + dt
			var dur := maxf(0.1, float(d["mine_dur"]))
			var t := clampf(float(d["phase_t"]) / dur, 0.0, 1.0)
			var orbit_ang := t * TAU * 0.75 + float(i)
			var hover_dist := 34.0 * s
			var desired := target_pos + Vector2(cos(orbit_ang), sin(orbit_ang)) * hover_dist
			d["pos"] = (d["pos"] as Vector2).lerp(desired, minf(1.0, dt * 8.0))
			d["angle"] = (target_pos - (d["pos"] as Vector2)).angle()
			d["spark_accum"] = float(d["spark_accum"]) + dt * 18.0
			while float(d["spark_accum"]) >= 1.0:
				d["spark_accum"] = float(d["spark_accum"]) - 1.0
				var sa := _rng.randf_range(0.0, TAU)
				var col: Color = d["ore_color"]
				_add_particle({
					"kind": "dot",
					"pos": target_pos + Vector2(_rng.randf_range(-6.0, 6.0), _rng.randf_range(-6.0, 6.0)),
					"vel": Vector2(cos(sa), sin(sa)) * _rng.randf_range(22.0, 68.0),
					"life": 0.0,
					"max_life": _rng.randf_range(0.20, 0.42),
					"size": _rng.randf_range(1.6, 3.2),
					"color": col,
				})
			if t >= 1.0:
				d["phase"] = "returning"
				d["phase_t"] = 0.0
				d["start_pos"] = d["pos"]
		else:
			d["phase_t"] = float(d["phase_t"]) + dt
			var dur := maxf(0.1, float(d["return_dur"]))
			var t := clampf(float(d["phase_t"]) / dur, 0.0, 1.0)
			var ease_t := t * t * (3.0 - 2.0 * t)
			var p0: Vector2 = d["start_pos"]
			var p2 := ship_pos + Vector2(0.0, 14.0 * s)
			var p1: Vector2 = p0.lerp(p2, 0.5) - (d["ctrl_offset"] as Vector2) * (0.45 * s)
			d["pos"] = _quad_bezier(p0, p1, p2, ease_t)
			if t >= 1.0:
				var callsign := str(d["callsign"])
				var paint_info: Dictionary = d["paint"]
				_spawn_dock_burst(p2, paint_info["glow"])
				_add_floating_text(
					ship_pos + Vector2(_rng.randf_range(-28.0, 28.0), -58.0 * s),
					"+45 Cr · %s" % callsign,
					Color("#34D399"),
					13
				)
				_drones.remove_at(i)
				drone_returned.emit(callsign, 45)
				continue

		# Update drone heading & ribbon trail
		if phase != "mining":
			var delta_v := (d["pos"] as Vector2) - (d["prev_pos"] as Vector2)
			if delta_v.length_squared() > 0.01:
				d["angle"] = lerp_angle(float(d["angle"]), delta_v.angle(), minf(1.0, dt * 12.0))

		var trail: PackedVector2Array = d["trail"]
		trail.append(d["pos"])
		if trail.size() > 14:
			trail.remove_at(0)
		d["trail"] = trail


func _step_chat_bubbles(dt: float, s: float) -> void:
	for i in range(_chat_bubbles.size() - 1, -1, -1):
		var b: Dictionary = _chat_bubbles[i]
		b["age"] = float(b["age"]) + dt
		var dur := float(b["duration"])
		var progress := clampf(float(b["age"]) / dur, 0.0, 1.0)
		if progress >= 1.0:
			_chat_bubbles.remove_at(i)
			continue

		var pos: Vector2 = b["pos"]
		var sz: Vector2 = b["size"]
		var burn_t := clampf((progress - 0.10) / 0.72, 0.0, 1.0)
		var flame_rate := lerpf(16.0, 56.0, sin(burn_t * PI))
		b["ember_accum"] = float(b["ember_accum"]) + dt * flame_rate
		while float(b["ember_accum"]) >= 1.0:
			b["ember_accum"] = float(b["ember_accum"]) - 1.0
			var front_y := pos.y + sz.y * 0.5 - sz.y * burn_t
			var px := pos.x + _rng.randf_range(-sz.x * 0.46, sz.x * 0.46)
			var py := front_y + _rng.randf_range(-8.0, 14.0) * s
			var col := Color("#FF5500")
			var r := _rng.randf()
			if r > 0.68:
				col = Color("#FFF3A1")
			elif r > 0.34:
				col = Color("#FF9E1B")
			_add_particle({
				"kind": "ember",
				"pos": Vector2(px, py),
				"vel": Vector2(_rng.randf_range(-26.0, 26.0), _rng.randf_range(-108.0, -44.0)) * s,
				"life": 0.0,
				"max_life": _rng.randf_range(0.45, 1.10),
				"size": _rng.randf_range(1.9, 4.6) * s,
				"color": col,
			})


func _spawn_golden_celebration() -> void:
	var ship_pos := _get_ship_position()
	var s := _viewport_scale(_viewport_size())
	for i in range(44):
		var a := (float(i) / 44.0) * TAU + _rng.randf_range(-0.1, 0.1)
		var spd := _rng.randf_range(46.0, 165.0) * s
		_add_particle({
			"kind": "star",
			"pos": ship_pos,
			"vel": Vector2(cos(a), sin(a)) * spd,
			"life": 0.0,
			"max_life": _rng.randf_range(0.70, 1.45),
			"size": _rng.randf_range(3.2, 6.8) * s,
			"color": Color("#FFD700") if i % 2 == 0 else Color("#FFF6B3"),
		})
	_add_floating_text(ship_pos + Vector2(0.0, -82.0 * s), "★ GOLDEN HULL ENGAGED!", Color("#FFD23F"), 15)


func _spawn_disco_burst() -> void:
	var ship_pos := _get_ship_position()
	var s := _viewport_scale(_viewport_size())
	for i in range(28):
		var a := (float(i) / 28.0) * TAU
		var hue := float(i) / 28.0
		_add_particle({
			"kind": "star",
			"pos": ship_pos,
			"vel": Vector2(cos(a), sin(a)) * _rng.randf_range(50.0, 130.0) * s,
			"life": 0.0,
			"max_life": _rng.randf_range(0.55, 1.0),
			"size": _rng.randf_range(3.5, 6.0) * s,
			"color": Color.from_hsv(hue, 0.9, 1.0),
		})


func _spawn_dock_burst(pos: Vector2, col: Color) -> void:
	for i in range(14):
		var a := (float(i) / 14.0) * TAU
		_add_particle({
			"kind": "star" if i % 2 == 0 else "dot",
			"pos": pos,
			"vel": Vector2(cos(a), sin(a)) * _rng.randf_range(30.0, 88.0),
			"life": 0.0,
			"max_life": _rng.randf_range(0.35, 0.72),
			"size": _rng.randf_range(2.2, 4.4),
			"color": col if i % 3 != 0 else Color("#6EE7B7"),
		})


# ==============================================================================
# INTERACTION & HIT TESTING
# ==============================================================================

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		_hover_pos = mm.position
		_is_hovered = true
		_update_hover_targets(_hover_pos)
		queue_redraw()
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_hover_pos = mb.position
				_is_hovered = true
				_update_hover_targets(_hover_pos)
				if _hovered_burn_btn:
					_pressed_burn_btn = true
					accept_event()
					queue_redraw()
					return
				if _hovered_cat:
					_pet_astro_neko()
					accept_event()
					queue_redraw()
					return
				if _hovered_asteroid_idx >= 0:
					_mine_asteroid_at_index(_hovered_asteroid_idx, false)
					accept_event()
					queue_redraw()
					return
			else:
				if _pressed_burn_btn:
					_pressed_burn_btn = false
					if _get_burn_button_rect().has_point(mb.position):
						trigger_burn_the_chat()
					accept_event()
					queue_redraw()


func _update_hover_targets(pos: Vector2) -> void:
	var s := _viewport_scale(_viewport_size())
	_hovered_burn_btn = _get_burn_button_rect().has_point(pos)
	_hovered_cat = false
	_hovered_asteroid_idx = -1

	if _hovered_burn_btn:
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		tooltip_text = "Burn the Chat! (Easter Egg)"
		return

	var cat_pos := _get_cat_position()
	if pos.distance_to(cat_pos) <= 29.0 * s:
		_hovered_cat = true
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		tooltip_text = "Pet Astro-Neko!"
		return

	var best_idx := -1
	var best_dist := INF
	for i in range(_asteroids.size()):
		var a: Dictionary = _asteroids[i]
		if not bool(a["alive"]) or float(a["scale_in"]) < 0.35:
			continue
		var apos := _get_asteroid_position(a)
		var hit_r := maxf(float(a["radius"]) * s + 12.0, 26.0)
		var d := pos.distance_to(apos)
		if d <= hit_r and d < best_dist:
			best_dist = d
			best_idx = i

	_hovered_asteroid_idx = best_idx
	if best_idx >= 0:
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		tooltip_text = "Click to mine %s (+15 Cr)" % str(_asteroids[best_idx]["ore_type"])
	else:
		mouse_default_cursor_shape = Control.CURSOR_ARROW
		tooltip_text = ""


func _mine_asteroid_at_index(idx: int, is_auto: bool) -> void:
	if idx < 0 or idx >= _asteroids.size():
		return
	var a: Dictionary = _asteroids[idx]
	if not bool(a["alive"]):
		return

	var ship_pos := _get_ship_position()
	var s := _viewport_scale(_viewport_size())
	var target_pos := _get_asteroid_position(a)
	var ore_type := str(a["ore_type"])
	var ore_color: Color = a["ore_color"]

	var origin := ship_pos + (Vector2(0.0, -8.0 * s) if is_auto else Vector2(0.0, -52.0 * s))
	_turret_angle = (target_pos - (ship_pos + Vector2(0.0, -8.0 * s))).angle()

	var beam_color := Color("#38BDF8")
	if _disco_enabled:
		beam_color = Color.from_hsv(fposmod(_time * 0.9, 1.0), 0.9, 1.0)
	elif _golden_hull_enabled:
		beam_color = Color("#FFD23F")
	elif is_auto:
		beam_color = Color("#F59E0B")

	_lasers.append({
		"from": origin,
		"to": target_pos,
		"color": beam_color,
		"age": 0.0,
		"duration": 0.28,
		"width": 3.4 if not is_auto else 2.8,
	})

	# Shatter particles: rock shards + glowing ore crystals
	for i in range(18):
		var ang := (float(i) / 18.0) * TAU + _rng.randf_range(-0.2, 0.2)
		var spd := _rng.randf_range(38.0, 145.0) * s
		var is_ore := (i % 2 == 0)
		_add_particle({
			"kind": "star" if is_ore else "shard",
			"pos": target_pos + Vector2(_rng.randf_range(-6.0, 6.0), _rng.randf_range(-6.0, 6.0)),
			"vel": Vector2(cos(ang), sin(ang)) * spd,
			"life": 0.0,
			"max_life": _rng.randf_range(0.45, 0.95),
			"size": _rng.randf_range(3.2, 6.5) * s,
			"color": ore_color if is_ore else Color("#7B89A6"),
			"rot": _rng.randf_range(0.0, TAU),
			"rot_speed": _rng.randf_range(-7.0, 7.0),
		})

	_add_floating_text(
		target_pos + Vector2(0.0, -14.0 * s),
		"+15 Cr · %s" % ore_type,
		ore_color.lightened(0.25),
		13
	)

	a["alive"] = false
	a["respawn_timer"] = _rng.randf_range(2.2, 3.4)
	if _hovered_asteroid_idx == idx:
		_hovered_asteroid_idx = -1

	asteroid_mined.emit(15, ore_type)


func _pet_astro_neko() -> void:
	_cat_spin_timer = _cat_spin_duration
	var cat_pos := _get_cat_position()
	var s := _viewport_scale(_viewport_size())
	for i in range(16):
		var a := (float(i) / 16.0) * TAU + _rng.randf_range(-0.14, 0.14)
		var spd := _rng.randf_range(34.0, 118.0) * s
		var is_heart := (i % 2 == 0)
		_add_particle({
			"kind": "heart" if is_heart else "star",
			"pos": cat_pos,
			"vel": Vector2(cos(a), sin(a)) * spd + Vector2(0.0, -18.0 * s),
			"life": 0.0,
			"max_life": _rng.randf_range(0.72, 1.32),
			"size": _rng.randf_range(4.5, 7.4) * s,
			"color": Color("#FF5CA8") if is_heart else Color("#FFE066"),
		})
	_add_floating_text(
		cat_pos + Vector2(0.0, -24.0 * s),
		"♥ Astro-Neko Purred! +50 Cr",
		Color("#FF79C6"),
		14
	)
	easter_egg_found.emit("space_cat", "Astro-Neko Purred!", 50)


# ==============================================================================
# SPATIAL HELPERS
# ==============================================================================

func _viewport_size() -> Vector2:
	if size.x >= 32.0 and size.y >= 32.0:
		return size
	return _DEFAULT_VIEWPORT


func _viewport_scale(vp: Vector2) -> float:
	return clampf(minf(vp.x, vp.y) / 680.0, 0.62, 1.35)


func _get_ship_position() -> Vector2:
	var vp := _viewport_size()
	var s := _viewport_scale(vp)
	var base := Vector2(vp.x * 0.50, vp.y * 0.54)
	var bob := Vector2(sin(_time * 1.15) * 4.5, sin(_time * 2.15) * 5.2) * s
	var thrust_norm := clampf(_thrust_visual / 100.0, 0.0, 1.0)
	var vib_amp := thrust_norm * thrust_norm * 1.9 * s
	var vib := Vector2(sin(_time * 61.0) * vib_amp, cos(_time * 79.0) * vib_amp)
	return base + bob + vib


func _get_asteroid_position(a: Dictionary) -> Vector2:
	var vp := _viewport_size()
	var cx := vp.x * 0.50
	var cy := vp.y * 0.54
	var ang := float(a["orbit_angle"])
	var x := cx + cos(ang) * (vp.x * float(a["orbit_rx"]))
	var y := cy + sin(ang) * (vp.y * float(a["orbit_ry"]))
	x = clampf(x, vp.x * 0.08, vp.x * 0.92)
	y = clampf(y, vp.y * 0.17, vp.y * 0.87)
	return Vector2(x, y)


func _get_cat_position() -> Vector2:
	var vp := _viewport_size()
	var s := _viewport_scale(vp)
	var x := lerpf(-28.0 * s, vp.x + 28.0 * s, _cat_u)
	var y := vp.y * _cat_base_v + sin(_time * 2.2) * 8.5 * s
	return Vector2(x, y)


func _get_burn_button_rect() -> Rect2:
	var vp := _viewport_size()
	var btn_sz := 38.0
	return Rect2(vp.x - btn_sz - 14.0, vp.y - btn_sz - 14.0, btn_sz, btn_sz)


func _find_nearest_alive_asteroid_index(origin: Vector2) -> int:
	var best_idx := -1
	var best_dist := INF
	for i in range(_asteroids.size()):
		var a: Dictionary = _asteroids[i]
		if not bool(a["alive"]) or float(a["scale_in"]) < 0.5:
			continue
		var d := origin.distance_to(_get_asteroid_position(a))
		if d < best_dist:
			best_dist = d
			best_idx = i
	return best_idx


func _pick_drone_target_asteroid_index() -> int:
	var alive_indices: Array = []
	for i in range(_asteroids.size()):
		if bool(_asteroids[i]["alive"]):
			alive_indices.append(i)
	if alive_indices.is_empty():
		return -1
	return int(alive_indices[_rng.randi_range(0, alive_indices.size() - 1)])


func _resolve_drone_target_pos(d: Dictionary) -> Vector2:
	var target_id := int(d["target_asteroid_id"])
	if target_id >= 0:
		for a in _asteroids:
			var ad: Dictionary = a
			if int(ad["id"]) == target_id and bool(ad["alive"]):
				return _get_asteroid_position(ad)
	# Re-acquire nearest alive asteroid if original was mined
	var nearest := _find_nearest_alive_asteroid_index(d["pos"])
	if nearest >= 0:
		d["target_asteroid_id"] = int(_asteroids[nearest]["id"])
		d["ore_color"] = _asteroids[nearest]["ore_color"]
		return _get_asteroid_position(_asteroids[nearest])
	return d["target_pos"]


func _add_particle(p: Dictionary) -> void:
	if _particles.size() >= _MAX_PARTICLES:
		_particles.pop_front()
	_particles.append(p)


func _add_floating_text(pos: Vector2, text_val: String, color: Color, font_size: int = 13) -> void:
	_floating_texts.append({
		"pos": pos,
		"text": text_val,
		"color": color,
		"font_size": font_size,
		"age": 0.0,
		"duration": 1.35,
	})


func _quad_bezier(p0: Vector2, p1: Vector2, p2: Vector2, t: float) -> Vector2:
	var inv := 1.0 - t
	return p0 * (inv * inv) + p1 * (2.0 * inv * t) + p2 * (t * t)


func _get_thruster_primary_color(side: float) -> Color:
	if _disco_alpha > 0.35:
		return Color.from_hsv(fposmod(_time * 0.85 + (0.22 if side > 0.0 else 0.0), 1.0), 0.90, 1.0)
	if _red_alert_alpha > 0.45:
		return Color("#FF4D3D").lerp(Color("#FF9933"), 0.35)
	if _golden_alpha > 0.35:
		return Color("#38BDF8").lerp(Color("#FFD23F"), _golden_alpha)
	return Color("#22D3EE")


func _get_font() -> Font:
	var f := get_theme_default_font()
	if f == null:
		f = ThemeDB.fallback_font
	return f


func _get_bold_font() -> Font:
	if _bold_font == null:
		var fv := FontVariation.new()
		var base := _get_font()
		if base != null:
			fv.base_font = base
		fv.variation_embolden = 0.50
		_bold_font = fv
	return _bold_font


func _get_mono_font() -> Font:
	if _mono_font == null:
		var sf := SystemFont.new()
		sf.font_names = PackedStringArray([
			"JetBrains Mono",
			"SF Mono",
			"Menlo",
			"Monaco",
			"Consolas",
			"monospace",
		])
		_mono_font = sf
	return _mono_font


# ==============================================================================
# MASTER RENDER PIPELINE (PAINTER'S ORDER)
# ==============================================================================

func _draw() -> void:
	var vp := _viewport_size()
	if vp.x < 16.0 or vp.y < 16.0:
		return
	var s := _viewport_scale(vp)

	_draw_backdrop_and_nebula(vp, s)
	_draw_starfield(vp, s)
	_draw_tactical_orbital_guides(vp, s)
	_draw_ringed_planet(vp, s)
	_draw_asteroids(s)
	_draw_astro_neko(s)
	_draw_drones(s)
	_draw_starship(s)
	_draw_lasers(s)
	_draw_particles()
	_draw_chat_bubbles(s)
	_draw_floating_texts()
	_draw_red_alert_overlay(vp, s)
	_draw_diegetic_hud(vp)


func _draw_backdrop_and_nebula(vp: Vector2, s: float) -> void:
	var c_top: Color = _cur_palette["bg_top"]
	var c_mid: Color = _cur_palette["bg_mid"]
	var c_bot: Color = _cur_palette["bg_bottom"]
	var mid_y := vp.y * 0.52

	draw_polygon(
		PackedVector2Array([
			Vector2(0.0, 0.0),
			Vector2(vp.x, 0.0),
			Vector2(vp.x, mid_y),
			Vector2(0.0, mid_y),
		]),
		PackedColorArray([c_top, c_top, c_mid, c_mid])
	)
	draw_polygon(
		PackedVector2Array([
			Vector2(0.0, mid_y),
			Vector2(vp.x, mid_y),
			Vector2(vp.x, vp.y),
			Vector2(0.0, vp.y),
		]),
		PackedColorArray([c_mid, c_mid, c_bot, c_bot])
	)

	# Soft layered radial nebula clouds (smooth zero-band radial gradients)
	var neb_a: Color = _cur_palette["nebula_a"]
	var neb_b: Color = _cur_palette["nebula_b"]
	var neb_c: Color = _cur_palette["nebula_c"]
	var drift_x := sin(_time * 0.18) * 18.0 * s
	var drift_y := cos(_time * 0.14) * 14.0 * s

	_draw_soft_glow(Vector2(vp.x * 0.78 + drift_x, vp.y * 0.24 + drift_y), 310.0 * s, neb_a, 0.26)
	_draw_soft_glow(Vector2(vp.x * 0.68 - drift_x * 0.7, vp.y * 0.36 + drift_y), 230.0 * s, neb_c, 0.20)
	_draw_soft_glow(Vector2(vp.x * 0.22 - drift_x, vp.y * 0.76 - drift_y), 295.0 * s, neb_b, 0.24)
	_draw_soft_glow(Vector2(vp.x * 0.50, vp.y * 0.54), 240.0 * s, neb_a.lerp(neb_b, 0.5), 0.14)


func _draw_soft_glow(center: Vector2, radius: float, color: Color, peak_alpha: float) -> void:
	if radius <= 1.0 or peak_alpha <= 0.001:
		return
	var segs := 28
	var mid_r := radius * 0.48
	var c_core := Color(color.r, color.g, color.b, peak_alpha)
	var c_mid := Color(color.r, color.g, color.b, peak_alpha * 0.34)
	var c_edge := Color(color.r, color.g, color.b, 0.0)

	for i in range(segs):
		var a0 := (float(i) / float(segs)) * TAU
		var a1 := (float(i + 1) / float(segs)) * TAU
		var d0 := Vector2(cos(a0), sin(a0))
		var d1 := Vector2(cos(a1), sin(a1))
		var m0 := center + d0 * mid_r
		var m1 := center + d1 * mid_r
		var o0 := center + d0 * radius
		var o1 := center + d1 * radius

		# Inner core -> mid ring triangle
		draw_polygon(
			PackedVector2Array([center, m0, m1]),
			PackedColorArray([c_core, c_mid, c_mid])
		)
		# Mid ring -> outer transparent edge quad (2 triangles for strict convexity)
		draw_polygon(
			PackedVector2Array([m0, o0, o1]),
			PackedColorArray([c_mid, c_edge, c_edge])
		)
		draw_polygon(
			PackedVector2Array([m0, o1, m1]),
			PackedColorArray([c_mid, c_edge, c_mid])
		)


func _draw_starfield(vp: Vector2, s: float) -> void:
	var warp := pow(clampf((_thrust_visual - 46.0) / 54.0, 0.0, 1.0), 1.35)
	var warp_tint: Color = _cur_palette["warp_tint"]

	for st in _stars:
		var sd: Dictionary = st
		var x := float(sd["u"]) * vp.x
		var y := float(sd["v"]) * vp.y
		var layer := int(sd["layer"])
		var rad := float(sd["size"]) * clampf(s, 0.75, 1.2)
		var twinkle := 0.68 + 0.32 * sin(_time * float(sd["twinkle_speed"]) + float(sd["phase"]))
		var tint: Color = sd["tint"]
		var base_alpha := (0.34 + float(layer) * 0.24) * twinkle

		if warp > 0.02:
			var streak_len := warp * (14.0 + float(layer) * 20.0) * s
			var head_col := tint.lerp(warp_tint, 0.45)
			head_col.a = minf(1.0, base_alpha + warp * 0.35)
			var tail_col := Color(warp_tint.r, warp_tint.g, warp_tint.b, head_col.a * 0.22)
			draw_line(
				Vector2(x, y - streak_len),
				Vector2(x, y),
				tail_col,
				maxf(1.0, rad * 0.95),
				true
			)
			draw_line(
				Vector2(x, y - streak_len * 0.42),
				Vector2(x, y),
				head_col,
				maxf(1.1, rad * 1.15),
				true
			)
			draw_circle(Vector2(x, y), rad * 0.85, Color(1.0, 1.0, 1.0, head_col.a), true, -1.0, true)
		else:
			var col := Color(tint.r, tint.g, tint.b, base_alpha)
			draw_circle(Vector2(x, y), rad, col, true, -1.0, true)
			if layer == 2 and twinkle > 0.86:
				var gl := rad * 2.6
				var gcol := Color(tint.r, tint.g, tint.b, base_alpha * 0.42)
				draw_line(Vector2(x - gl, y), Vector2(x + gl, y), gcol, 1.0, true)
				draw_line(Vector2(x, y - gl), Vector2(x, y + gl), gcol, 1.0, true)


func _draw_tactical_orbital_guides(vp: Vector2, s: float) -> void:
	var c := Vector2(vp.x * 0.50, vp.y * 0.54)
	var guide_col := Color(0.52, 0.78, 1.0, 0.055)
	var tick_col := Color(0.52, 0.78, 1.0, 0.11)
	for r_mult in [0.22, 0.34, 0.45]:
		var rx := vp.x * float(r_mult)
		var ry := vp.y * float(r_mult) * 0.84
		_draw_ellipse_arc(c, rx, ry, 0.0, 0.0, TAU, 72, guide_col, 1.0)
	# Subtle cardinal radar cross ticks
	var outer_x := vp.x * 0.45
	var outer_y := vp.y * 0.45 * 0.84
	var tk := 7.0 * s
	draw_line(c + Vector2(-outer_x - tk, 0.0), c + Vector2(-outer_x + tk, 0.0), tick_col, 1.1, true)
	draw_line(c + Vector2(outer_x - tk, 0.0), c + Vector2(outer_x + tk, 0.0), tick_col, 1.1, true)
	draw_line(c + Vector2(0.0, -outer_y - tk), c + Vector2(0.0, -outer_y + tk), tick_col, 1.1, true)
	draw_line(c + Vector2(0.0, outer_y - tk), c + Vector2(0.0, outer_y + tk), tick_col, 1.1, true)


func _draw_ringed_planet(vp: Vector2, s: float) -> void:
	var center := Vector2(vp.x * 0.165, vp.y * 0.225)
	var radius := 45.0 * s
	var tilt := -0.32

	var p_light: Color = _cur_palette["planet_light"]
	var p_base: Color = _cur_palette["planet_base"]
	var p_band: Color = _cur_palette["planet_band"]
	var p_shadow: Color = _cur_palette["planet_shadow"]
	var ring_outer: Color = _cur_palette["ring_outer"]
	var ring_inner: Color = _cur_palette["ring_inner"]

	# Soft atmospheric bloom
	_draw_soft_glow(center, radius * 2.1, p_light, 0.28)

	# Moon position (inclined orbit)
	var moon_local := Vector2(cos(_moon_angle) * radius * 2.35, sin(_moon_angle) * radius * 0.80)
	var moon_pos := center + moon_local.rotated(tilt + 0.18)
	var moon_behind := sin(_moon_angle) < 0.0

	if moon_behind:
		_draw_planet_moon(moon_pos, 6.2 * s, p_light, p_shadow)

	# Back ring arcs (PI -> TAU sits behind upper hemisphere of planet)
	_draw_ellipse_arc(center, radius * 2.15, radius * 0.56, tilt, PI, TAU, 44, Color(ring_outer.r, ring_outer.g, ring_outer.b, 0.30), 2.2 * s)
	_draw_ellipse_arc(center, radius * 1.84, radius * 0.48, tilt, PI, TAU, 44, Color(ring_outer.r, ring_outer.g, ring_outer.b, 0.46), 6.4 * s)
	_draw_ellipse_arc(center, radius * 1.46, radius * 0.38, tilt, PI, TAU, 40, Color(ring_inner.r, ring_inner.g, ring_inner.b, 0.34), 3.4 * s)

	# Planet disc & stylized crescent shading
	draw_circle(center, radius, p_shadow, true, -1.0, true)

	# Lit hemisphere offset slightly toward upper-left sun
	var lit_poly := _build_circle_intersection_crescent(center, radius, center + Vector2(-radius * 0.28, -radius * 0.24), radius * 0.96, 40)
	if lit_poly.size() >= 3:
		draw_colored_polygon(lit_poly, p_base)

	var highlight_poly := _build_circle_intersection_crescent(center, radius * 0.97, center + Vector2(-radius * 0.54, -radius * 0.48), radius * 0.78, 32)
	if highlight_poly.size() >= 3:
		draw_colored_polygon(highlight_poly, Color(p_light.r, p_light.g, p_light.b, 0.42))

	# Curved atmospheric bands clipped cleanly inside planet radius
	for band_cfg in [
		{ "y": -0.34, "w": 3.4, "a": 0.34 },
		{ "y": 0.04, "w": 4.2, "a": 0.28 },
		{ "y": 0.38, "w": 2.8, "a": 0.22 },
	]:
		var by := float(band_cfg["y"]) * radius
		var half_chord := sqrt(maxf(0.0, radius * radius - by * by)) * 0.94
		var pts := PackedVector2Array()
		for k in range(17):
			var u := lerpf(-1.0, 1.0, float(k) / 16.0)
			var lx := u * half_chord
			var ly := by + (1.0 - u * u) * radius * 0.14
			pts.append(center + Vector2(lx, ly).rotated(tilt))
		draw_polyline(pts, Color(p_band.r, p_band.g, p_band.b, float(band_cfg["a"])), float(band_cfg["w"]) * s, true)

	# Crisp sunlit atmospheric limb arc
	draw_arc(center, radius - 0.8, PI * 0.84, PI * 1.68, 32, Color(p_light.r, p_light.g, p_light.b, 0.78), 2.1 * s, true)
	draw_arc(center, radius, 0.0, TAU, 48, Color(p_light.r, p_light.g, p_light.b, 0.18), 1.0, true)

	# Front ring arcs (0 -> PI sweep cleanly in front of planet!)
	_draw_ellipse_arc(center, radius * 1.46, radius * 0.38, tilt, 0.0, PI, 40, Color(ring_inner.r, ring_inner.g, ring_inner.b, 0.54), 3.6 * s)
	_draw_ellipse_arc(center, radius * 1.84, radius * 0.48, tilt, 0.0, PI, 44, Color(ring_outer.r, ring_outer.g, ring_outer.b, 0.72), 6.8 * s)
	_draw_ellipse_arc(center, radius * 2.15, radius * 0.56, tilt, 0.0, PI, 44, Color(ring_outer.r, ring_outer.g, ring_outer.b, 0.45), 2.3 * s)

	if not moon_behind:
		_draw_planet_moon(moon_pos, 6.2 * s, p_light, p_shadow)


func _draw_planet_moon(pos: Vector2, r: float, light_col: Color, shadow_col: Color) -> void:
	draw_circle(pos, r * 1.7, Color(light_col.r, light_col.g, light_col.b, 0.14), true, -1.0, true)
	draw_circle(pos, r, shadow_col.lerp(Color("#334155"), 0.5), true, -1.0, true)
	draw_circle(pos + Vector2(-r * 0.24, -r * 0.22), r * 0.72, Color("#E2E8F0").lerp(light_col, 0.35), true, -1.0, true)


func _build_circle_intersection_crescent(
	c_clip: Vector2,
	r_clip: float,
	c_lit: Vector2,
	r_lit: float,
	steps: int
) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in range(steps):
		var a := (float(i) / float(steps)) * TAU
		var p := c_lit + Vector2(cos(a), sin(a)) * r_lit
		var rel := p - c_clip
		if rel.length() > r_clip:
			p = c_clip + rel.normalized() * r_clip
		pts.append(p)
	return pts


func _draw_ellipse_arc(
	center: Vector2,
	rx: float,
	ry: float,
	rotation_rad: float,
	start_ang: float,
	end_ang: float,
	segments: int,
	color: Color,
	width: float
) -> void:
	var pts := PackedVector2Array()
	for i in range(segments + 1):
		var t := float(i) / float(segments)
		var a := lerpf(start_ang, end_ang, t)
		var lp := Vector2(cos(a) * rx, sin(a) * ry).rotated(rotation_rad)
		pts.append(center + lp)
	draw_polyline(pts, color, width, true)


func _draw_asteroids(s: float) -> void:
	var light_dir := Vector2(-0.72, -0.69).normalized()
	var font := _get_font()

	for i in range(_asteroids.size()):
		var a: Dictionary = _asteroids[i]
		if not bool(a["alive"]):
			continue
		var sc := float(a["scale_in"]) * s
		if sc <= 0.04:
			continue

		var pos := _get_asteroid_position(a)
		var rot := float(a["rot"])
		var verts: PackedVector2Array = a["verts"]
		var ore_col: Color = a["ore_color"]
		var is_hl := (_is_hovered and _hovered_asteroid_idx == i)
		var count := verts.size()
		if count < 3:
			continue

		# Subtle mineral ambient glow
		var glow_r := float(a["radius"]) * sc * (1.55 if is_hl else 1.22)
		draw_circle(pos, glow_r, Color(ore_col.r, ore_col.g, ore_col.b, 0.14 if is_hl else 0.05), true, -1.0, true)

		# Flat-shaded faceted rock triangles around center
		var world_outline := PackedVector2Array()
		for vi in range(count):
			var v0 := verts[vi].rotated(rot) * sc
			var v1 := verts[(vi + 1) % count].rotated(rot) * sc
			world_outline.append(pos + v0)
			var mid_n := (v0 + v1).normalized()
			var ndotl := clampf(mid_n.dot(light_dir) * 0.5 + 0.5, 0.0, 1.0)
			var facet_col := Color("#263044").lerp(Color("#697896"), ndotl)
			if is_hl:
				facet_col = facet_col.lightened(0.14)
			draw_colored_polygon(
				PackedVector2Array([pos, pos + v0, pos + v1]),
				facet_col
			)
		world_outline.append(world_outline[0])
		draw_polyline(
			world_outline,
			Color(0.80, 0.89, 1.0, 0.42 if is_hl else 0.22),
			1.4 if is_hl else 1.0,
			true
		)

		# Shaded craters
		for c in (a["craters"] as Array):
			var cd: Dictionary = c
			var cpos := pos + (cd["offset"] as Vector2).rotated(rot) * sc
			var cr := float(cd["r"]) * sc
			draw_circle(cpos, cr, Color(0.11, 0.15, 0.24, 0.72), true, -1.0, true)
			draw_arc(cpos, cr, PI * 0.85, PI * 1.75, 12, Color(0.75, 0.84, 0.98, 0.22), 1.0, true)

		# Embedded glowing mineral crystal vein
		var c_ang := float(a["crystal_angle"]) + rot
		var rad := float(a["radius"]) * sc
		var c_base := pos + Vector2(cos(c_ang), sin(c_ang)) * (rad * 0.46)
		var c_tip := pos + Vector2(cos(c_ang), sin(c_ang)) * (rad * 0.94)
		var perp := Vector2(-sin(c_ang), cos(c_ang)) * (rad * 0.16)
		draw_colored_polygon(
			PackedVector2Array([c_base - perp, c_tip, c_base + perp, c_base - Vector2(cos(c_ang), sin(c_ang)) * (rad * 0.14)]),
			ore_col
		)
		var glint := 0.55 + 0.45 * sin(_time * 4.2 + float(i) * 1.7)
		draw_circle(c_tip.lerp(c_base, 0.35), 2.2 * sc, Color(1.0, 1.0, 1.0, 0.85 * glint), true, -1.0, true)

		# Hover targeting reticle brackets
		if is_hl:
			var br := float(a["radius"]) * sc + 9.0
			var bl := 7.0 * s
			var rcol := Color("#38BDF8")
			for corner in [
				[Vector2(-br, -br), Vector2(bl, 0.0), Vector2(0.0, bl)],
				[Vector2(br, -br), Vector2(-bl, 0.0), Vector2(0.0, bl)],
				[Vector2(-br, br), Vector2(bl, 0.0), Vector2(0.0, -bl)],
				[Vector2(br, br), Vector2(-bl, 0.0), Vector2(0.0, -bl)],
			]:
				var p0 := pos + (corner[0] as Vector2)
				draw_line(p0, p0 + (corner[1] as Vector2), rcol, 1.8, true)
				draw_line(p0, p0 + (corner[2] as Vector2), rcol, 1.8, true)
			if font != null:
				var lbl := "%s · +15 Cr" % str(a["ore_type"])
				draw_string(
					font,
					Vector2(pos.x - 52.0, pos.y + br + 15.0),
					lbl,
					HORIZONTAL_ALIGNMENT_CENTER,
					104.0,
					11,
					ore_col.lightened(0.32)
				)


func _draw_astro_neko(s: float) -> void:
	var pos := _get_cat_position()
	var spin_progress := 0.0
	var is_happy := _cat_spin_timer > 0.0
	var spin_angle := sin(_time * 1.8) * 0.14
	if is_happy:
		spin_progress = 1.0 - (_cat_spin_timer / _cat_spin_duration)
		var eased := 1.0 - pow(1.0 - spin_progress, 3.0)
		spin_angle = eased * TAU

	# Hover glow ring
	if _hovered_cat or is_happy:
		var pulse := 0.55 + 0.45 * sin(_time * 8.0)
		draw_circle(pos, 26.0 * s, Color(1.0, 0.44, 0.74, 0.16 * pulse), true, -1.0, true)
		draw_arc(pos, 24.0 * s, 0.0, TAU, 32, Color(1.0, 0.62, 0.84, 0.62), 1.4, true)

	draw_set_transform(pos, spin_angle, Vector2(s, s))

	# Mini silver jetpack behind cat
	draw_colored_polygon(
		PackedVector2Array([Vector2(-15.0, 1.0), Vector2(-9.0, 1.0), Vector2(-9.0, 13.0), Vector2(-15.0, 13.0)]),
		Color("#94A3B8")
	)
	draw_circle(Vector2(-15.5, 11.5), 2.5, Color("#67E8F9"), true, -1.0, true)

	# Curved space-cat tail
	var tail_pts := PackedVector2Array([
		Vector2(-8.0, 13.0),
		Vector2(-14.0, 15.0),
		Vector2(-18.0, 11.0 + sin(_time * 5.0) * 2.5),
		Vector2(-16.0, 6.0 + sin(_time * 5.0) * 2.5),
	])
	draw_polyline(tail_pts, Color("#F8FAFC"), 2.8, true)

	# Tiny white astronaut suit torso, paws & boots
	draw_colored_polygon(
		PackedVector2Array([
			Vector2(-7.5, 4.0),
			Vector2(7.5, 4.0),
			Vector2(8.5, 15.5),
			Vector2(-8.5, 15.5),
		]),
		Color("#F1F5F9")
	)
	# Cute teal chest stripe
	draw_line(Vector2(-5.5, 9.5), Vector2(5.5, 9.5), Color("#38BDF8"), 2.2, true)
	draw_circle(Vector2(0.0, 9.5), 1.8, Color("#F472B6"), true, -1.0, true)
	# Floating mittens & boots
	draw_circle(Vector2(-10.0, 8.5), 2.8, Color("#E2E8F0"), true, -1.0, true)
	draw_circle(Vector2(10.0, 7.0 + sin(_time * 4.5) * 1.5), 2.8, Color("#E2E8F0"), true, -1.0, true)
	draw_circle(Vector2(-4.5, 17.5), 2.7, Color("#CBD5E1"), true, -1.0, true)
	draw_circle(Vector2(4.5, 17.5), 2.7, Color("#CBD5E1"), true, -1.0, true)

	# Helmet neck collar
	draw_line(Vector2(-8.5, 4.5), Vector2(8.5, 4.5), Color("#60A5FA"), 3.0, true)

	# Cat ears (cream outer, pink inner)
	draw_colored_polygon(
		PackedVector2Array([Vector2(-9.5, -5.5), Vector2(-10.5, -14.0), Vector2(-3.2, -10.5)]),
		Color("#FFF7ED")
	)
	draw_colored_polygon(
		PackedVector2Array([Vector2(-8.7, -6.8), Vector2(-9.4, -12.0), Vector2(-4.8, -9.8)]),
		Color("#F9A8D4")
	)
	draw_colored_polygon(
		PackedVector2Array([Vector2(9.5, -5.5), Vector2(10.5, -14.0), Vector2(3.2, -10.5)]),
		Color("#FDBA74")
	)
	draw_colored_polygon(
		PackedVector2Array([Vector2(8.7, -6.8), Vector2(9.4, -12.0), Vector2(4.8, -9.8)]),
		Color("#F9A8D4")
	)

	# Cat head
	draw_circle(Vector2(0.0, -4.0), 10.2, Color("#FFFBF5"), true, -1.0, true)
	# Cute ginger calico patch on upper-right forehead
	draw_arc(Vector2(4.2, -9.8), 4.2, 0.2, 2.8, 12, Color("#FDBA74"), 3.2, true)

	# Eyes (happy ^ ^ arcs when petted, big glossy sparkly eyes normally!)
	if is_happy:
		draw_arc(Vector2(-3.8, -3.5), 2.5, PI * 1.15, PI * 1.85, 10, Color("#1E293B"), 1.6, true)
		draw_arc(Vector2(3.8, -3.5), 2.5, PI * 1.15, PI * 1.85, 10, Color("#1E293B"), 1.6, true)
	else:
		draw_circle(Vector2(-3.8, -4.2), 2.2, Color("#0F172A"), true, -1.0, true)
		draw_circle(Vector2(3.8, -4.2), 2.2, Color("#0F172A"), true, -1.0, true)
		draw_circle(Vector2(-4.4, -4.9), 0.75, Color("#FFFFFF"), true, -1.0, true)
		draw_circle(Vector2(3.2, -4.9), 0.75, Color("#FFFFFF"), true, -1.0, true)

	# Pink nose, blush & whiskers
	draw_colored_polygon(
		PackedVector2Array([Vector2(-1.4, -1.8), Vector2(1.4, -1.8), Vector2(0.0, -0.3)]),
		Color("#F472B6")
	)
	draw_circle(Vector2(-6.2, -1.6), 1.6, Color(1.0, 0.62, 0.76, 0.45), true, -1.0, true)
	draw_circle(Vector2(6.2, -1.6), 1.6, Color(1.0, 0.62, 0.76, 0.45), true, -1.0, true)
	draw_line(Vector2(-6.5, -1.8), Vector2(-10.5, -2.4), Color("#64748B"), 0.85, true)
	draw_line(Vector2(-6.5, -0.4), Vector2(-10.4, 0.2), Color("#64748B"), 0.85, true)
	draw_line(Vector2(6.5, -1.8), Vector2(10.5, -2.4), Color("#64748B"), 0.85, true)
	draw_line(Vector2(6.5, -0.4), Vector2(10.4, 0.2), Color("#64748B"), 0.85, true)

	# Glass space helmet dome & crisp specular highlight
	draw_circle(Vector2(0.0, -4.8), 15.2, Color(0.65, 0.90, 1.0, 0.14), true, -1.0, true)
	draw_arc(Vector2(0.0, -4.8), 15.2, 0.0, TAU, 32, Color(0.76, 0.95, 1.0, 0.78), 1.5, true)
	draw_arc(Vector2(0.0, -4.8), 11.8, PI * 1.12, PI * 1.48, 14, Color(1.0, 1.0, 1.0, 0.76), 1.9, true)

	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_drones(s: float) -> void:
	var font := _get_mono_font()

	for dr in _drones:
		var d: Dictionary = dr
		var pos: Vector2 = d["pos"]
		var ang := float(d["angle"])
		var paint: Dictionary = d["paint"]
		var p_col: Color = paint["primary"]
		var g_col: Color = paint["glow"]
		var d_col: Color = paint["dark"]
		var trail: PackedVector2Array = d["trail"]
		var phase := str(d["phase"])
		var mod_flags: Dictionary = d["modules"]

		# Glowing motion ribbon trail
		if trail.size() >= 2:
			for ti in range(trail.size() - 1):
				var frac := float(ti + 1) / float(trail.size())
				draw_line(
					trail[ti],
					trail[ti + 1],
					Color(g_col.r, g_col.g, g_col.b, frac * 0.42),
					lerpf(1.0, 3.0, frac) * s,
					true
				)

		# Active mini mining laser beam during mining phase
		if phase == "mining":
			var tgt: Vector2 = d["target_pos"]
			var flicker := 0.75 + 0.25 * sin(_time * 42.0)
			draw_line(pos, tgt, Color(g_col.r, g_col.g, g_col.b, 0.28 * flicker), 5.5 * s, true)
			draw_line(pos, tgt, Color(p_col.r, p_col.g, p_col.b, 0.90 * flicker), 2.1 * s, true)
			draw_line(pos, tgt, Color(1.0, 1.0, 1.0, 0.95 * flicker), 0.95 * s, true)
			if bool(mod_flags["twin_beam"]):
				var perp := (tgt - pos).normalized().orthogonal() * 3.2 * s
				draw_line(pos + perp, tgt, Color(g_col.r, g_col.g, g_col.b, 0.70 * flicker), 1.2 * s, true)
			draw_circle(tgt, (4.5 + 2.0 * flicker) * s, Color(g_col.r, g_col.g, g_col.b, 0.50), true, -1.0, true)

		# Glowing extracted ore crystal carried underneath on return
		if phase == "returning":
			var ore_col: Color = d["ore_color"]
			var cpos := pos + Vector2(0.0, 12.5 * s)
			draw_circle(cpos, 7.5 * s, Color(ore_col.r, ore_col.g, ore_col.b, 0.25), true, -1.0, true)
			draw_colored_polygon(
				PackedVector2Array([
					cpos + Vector2(0.0, -5.2 * s),
					cpos + Vector2(4.2 * s, 0.0),
					cpos + Vector2(0.0, 5.2 * s),
					cpos + Vector2(-4.2 * s, 0.0),
				]),
				ore_col
			)
			draw_circle(cpos + Vector2(-1.0 * s, -1.2 * s), 1.4 * s, Color("#FFFFFF"), true, -1.0, true)

		# Drone chassis silhouette
		draw_circle(pos, 15.0 * s, Color(p_col.r, p_col.g, p_col.b, 0.16), true, -1.0, true)
		draw_set_transform(pos, ang, Vector2(s, s))

		var chassis := str(d["chassis"])
		if chassis.contains("scout") or chassis.contains("intercept"):
			draw_colored_polygon(
				PackedVector2Array([Vector2(12.0, 0.0), Vector2(-8.0, -8.5), Vector2(-4.0, 0.0)]),
				g_col
			)
			draw_colored_polygon(
				PackedVector2Array([Vector2(12.0, 0.0), Vector2(-4.0, 0.0), Vector2(-8.0, 8.5)]),
				p_col
			)
			draw_colored_polygon(
				PackedVector2Array([Vector2(9.0, 0.0), Vector2(-4.0, -3.6), Vector2(-2.0, 0.0), Vector2(-4.0, 3.6)]),
				d_col
			)
		elif chassis.contains("haul") or chassis.contains("heavy"):
			draw_colored_polygon(
				PackedVector2Array([
					Vector2(8.5, -5.0), Vector2(8.5, 5.0),
					Vector2(2.0, 9.0), Vector2(-7.5, 8.0),
					Vector2(-9.5, 0.0), Vector2(-7.5, -8.0),
					Vector2(2.0, -9.0),
				]),
				d_col
			)
			draw_colored_polygon(
				PackedVector2Array([Vector2(6.5, -4.0), Vector2(6.5, 4.0), Vector2(-4.5, 5.0), Vector2(-4.5, -5.0)]),
				p_col
			)
		elif chassis.contains("miner") or chassis.contains("harvest"):
			draw_colored_polygon(
				PackedVector2Array([Vector2(6.0, -6.5), Vector2(6.0, 6.5), Vector2(-8.0, 7.0), Vector2(-9.5, 0.0), Vector2(-8.0, -7.0)]),
				p_col
			)
			draw_line(Vector2(5.5, -4.5), Vector2(12.5, -2.5), g_col, 2.2, true)
			draw_line(Vector2(5.5, 4.5), Vector2(12.5, 2.5), g_col, 2.2, true)
		else:
			draw_colored_polygon(
				PackedVector2Array([Vector2(10.5, 0.0), Vector2(0.0, -8.0), Vector2(-9.0, 0.0), Vector2(0.0, 8.0)]),
				p_col
			)
			draw_colored_polygon(
				PackedVector2Array([Vector2(7.0, 0.0), Vector2(0.0, -4.2), Vector2(-5.5, 0.0), Vector2(0.0, 4.2)]),
				d_col
			)

		# Glowing drone sensor core & mini thruster
		draw_circle(Vector2(1.0, 0.0), 3.0, Color("#FFFFFF"), true, -1.0, true)
		draw_circle(Vector2(1.0, 0.0), 4.6, Color(g_col.r, g_col.g, g_col.b, 0.55), true, -1.0, true)
		draw_circle(Vector2(-9.5, 0.0), 2.2, g_col, true, -1.0, true)

		if bool(mod_flags["shield"]):
			draw_arc(Vector2.ZERO, 13.5, 0.0, TAU, 24, Color("#38BDF8", 0.65), 1.2, true)

		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

		# Crisp callsign tag pill above drone
		if font != null:
			var tag := str(d["callsign"])
			var tag_sz := font.get_string_size(tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 10)
			var tw := tag_sz.x + 10.0
			var th := 16.0
			var rect := Rect2(pos.x - tw * 0.5, pos.y - 29.0 * s, tw, th)
			_sb_drone_tag.border_color = Color(g_col.r, g_col.g, g_col.b, 0.55)
			draw_style_box(_sb_drone_tag, rect)
			draw_string(
				font,
				Vector2(rect.position.x + 5.0, rect.position.y + 11.5),
				tag,
				HORIZONTAL_ALIGNMENT_LEFT,
				tw,
				10,
				g_col.lightened(0.28)
			)


func _draw_starship(s: float) -> void:
	var ship_pos := _get_ship_position()
	var bank := sin(_time * 0.92) * 0.036
	if _disco_alpha > 0.05:
		bank += sin(_time * 6.5) * 0.055 * _disco_alpha
	var hull_alpha := lerpf(1.0, 0.34, _cloak_alpha)
	var thrust_norm := clampf(_thrust_visual / 100.0, 0.0, 1.0)

	# 1. Disco expanding rainbow rings behind the ship
	if _disco_alpha > 0.02:
		for ri in range(3):
			var phase := fposmod(_time * 1.15 + float(ri) * 0.333, 1.0)
			var r_ring := lerpf(36.0, 122.0, phase) * s
			var hue := fposmod(_time * 0.55 + float(ri) * 0.33, 1.0)
			var col := Color.from_hsv(hue, 0.92, 1.0, (1.0 - phase) * 0.55 * _disco_alpha)
			draw_arc(ship_pos, r_ring, 0.0, TAU, 48, col, (3.2 - phase * 1.8) * s, true)
		# Rotating rainbow light beams
		for bi in range(6):
			var ba := _time * 1.4 + float(bi) * (TAU / 6.0)
			var bcol := Color.from_hsv(fposmod(float(bi) / 6.0 + _time * 0.4, 1.0), 0.85, 1.0, 0.14 * _disco_alpha)
			draw_line(
				ship_pos + Vector2(cos(ba), sin(ba)) * 22.0 * s,
				ship_pos + Vector2(cos(ba), sin(ba)) * 96.0 * s,
				bcol,
				4.0 * s,
				true
			)

	draw_set_transform(ship_pos, bank, Vector2(s, s))

	# 2. Twin main plasma thruster cones
	for side in [-1.0, 1.0]:
		var nx := float(side) * 15.5
		var ny := 39.5
		var flicker := 0.88 + 0.12 * sin(_time * 51.0 + float(side) * 2.1) + 0.07 * cos(_time * 83.0)
		var flame_len := lerpf(18.0, 88.0, thrust_norm) * flicker
		var flame_w := lerpf(6.5, 11.5, thrust_norm)
		var fcol := _get_thruster_primary_color(float(side))
		var outer_a := 0.24 * hull_alpha
		var mid_a := 0.86 * hull_alpha
		var core_a := 0.96 * hull_alpha

		# Soft outer thruster bloom
		draw_colored_polygon(
			PackedVector2Array([
				Vector2(nx - flame_w * 1.35, ny),
				Vector2(nx + flame_w * 1.35, ny),
				Vector2(nx, ny + flame_len * 1.18),
			]),
			Color(fcol.r, fcol.g, fcol.b, outer_a)
		)
		# Main plasma plume
		draw_colored_polygon(
			PackedVector2Array([
				Vector2(nx - flame_w * 0.82, ny),
				Vector2(nx + flame_w * 0.82, ny),
				Vector2(nx, ny + flame_len),
			]),
			Color(fcol.r, fcol.g, fcol.b, mid_a)
		)
		# White-hot inner core
		draw_colored_polygon(
			PackedVector2Array([
				Vector2(nx - flame_w * 0.36, ny),
				Vector2(nx + flame_w * 0.36, ny),
				Vector2(nx, ny + flame_len * 0.62),
			]),
			Color(1.0, 1.0, 1.0, core_a)
		)
		draw_circle(Vector2(nx, ny + 3.0), flame_w * 0.72, Color(fcol.r, fcol.g, fcol.b, 0.36 * hull_alpha), true, -1.0, true)

	# Hull color palette (smoothly blends standard titanium <-> brushed gold!)
	var hull_light := Color("#E2ECFA").lerp(Color("#FFF1A8"), _golden_alpha)
	var hull_mid := Color("#B5C6DF").lerp(Color("#F0C14B"), _golden_alpha)
	var hull_dark := Color("#7487A8").lerp(Color("#B87E16"), _golden_alpha)
	var hull_trim := Color("#38BDF8").lerp(Color("#FFE066"), _golden_alpha)
	var panel_dark := Color("#16233D").lerp(Color("#36260E"), _golden_alpha)
	var fin_cell := Color("#0E2242").lerp(Color("#2D210B"), _golden_alpha)
	var fin_grid := Color("#38BDF8").lerp(Color("#FCD34D"), _golden_alpha)
	hull_light.a = hull_alpha
	hull_mid.a = hull_alpha
	hull_dark.a = hull_alpha
	hull_trim.a = hull_alpha
	panel_dark.a = hull_alpha
	fin_cell.a = hull_alpha
	fin_grid.a = 0.55 * hull_alpha

	# 3. Dual solar / radiator collector fins
	for side in [-1.0, 1.0]:
		var sx := float(side)
		var fin_pts := PackedVector2Array([
			Vector2(sx * 36.0, 11.0),
			Vector2(sx * 64.0, 18.0),
			Vector2(sx * 60.0, 31.0),
			Vector2(sx * 34.0, 26.0),
		])
		draw_colored_polygon(fin_pts, fin_cell)
		draw_polyline(
			PackedVector2Array([fin_pts[0], fin_pts[1], fin_pts[2], fin_pts[3], fin_pts[0]]),
			Color(hull_trim.r, hull_trim.g, hull_trim.b, 0.75 * hull_alpha),
			1.25,
			true
		)
		# Solar cell grid ribs
		for g in [0.33, 0.66]:
			var top_p := fin_pts[0].lerp(fin_pts[1], float(g))
			var bot_p := fin_pts[3].lerp(fin_pts[2], float(g))
			draw_line(top_p, bot_p, fin_grid, 0.9, true)
		draw_line(fin_pts[0].lerp(fin_pts[3], 0.5), fin_pts[1].lerp(fin_pts[2], 0.5), fin_grid, 0.9, true)

	# 4. Swept delta primary wings
	# Port wing (sunlit left)
	draw_colored_polygon(
		PackedVector2Array([Vector2(-11.0, -14.0), Vector2(-50.0, 22.0), Vector2(-44.0, 31.0), Vector2(-12.0, 26.0)]),
		hull_mid
	)
	draw_colored_polygon(
		PackedVector2Array([Vector2(-12.0, -10.0), Vector2(-45.0, 21.0), Vector2(-26.0, 20.0), Vector2(-12.0, 6.0)]),
		hull_light
	)
	# Starboard wing (shaded right)
	draw_colored_polygon(
		PackedVector2Array([Vector2(11.0, -14.0), Vector2(50.0, 22.0), Vector2(44.0, 31.0), Vector2(12.0, 26.0)]),
		hull_dark
	)
	draw_colored_polygon(
		PackedVector2Array([Vector2(12.0, -10.0), Vector2(45.0, 21.0), Vector2(26.0, 20.0), Vector2(12.0, 6.0)]),
		hull_mid
	)

	# Wing seam accents & glowing wingtip navigation strobes
	draw_line(Vector2(-15.0, 3.0), Vector2(-43.0, 25.0), Color(panel_dark.r, panel_dark.g, panel_dark.b, 0.65 * hull_alpha), 1.3, true)
	draw_line(Vector2(15.0, 3.0), Vector2(43.0, 25.0), Color(panel_dark.r, panel_dark.g, panel_dark.b, 0.65 * hull_alpha), 1.3, true)
	var strobe_pulse := 0.55 + 0.45 * sin(_time * (12.0 if _red_alert_enabled else 4.2))
	var port_nav := Color("#EF4444", strobe_pulse * hull_alpha)
	var stbd_nav := Color("#EF4444", strobe_pulse * hull_alpha) if _red_alert_enabled else Color("#22C55E", strobe_pulse * hull_alpha)
	draw_circle(Vector2(-48.0, 24.5), 2.4, port_nav, true, -1.0, true)
	draw_circle(Vector2(-48.0, 24.5), 5.6, Color(port_nav.r, port_nav.g, port_nav.b, port_nav.a * 0.30), true, -1.0, true)
	draw_circle(Vector2(48.0, 24.5), 2.4, stbd_nav, true, -1.0, true)
	draw_circle(Vector2(48.0, 24.5), 5.6, Color(stbd_nav.r, stbd_nav.g, stbd_nav.b, stbd_nav.a * 0.30), true, -1.0, true)

	# 5. Forward canards
	draw_colored_polygon(
		PackedVector2Array([Vector2(-7.0, -33.0), Vector2(-23.0, -15.0), Vector2(-19.0, -11.0), Vector2(-9.0, -17.0)]),
		hull_light
	)
	draw_colored_polygon(
		PackedVector2Array([Vector2(7.0, -33.0), Vector2(23.0, -15.0), Vector2(19.0, -11.0), Vector2(9.0, -17.0)]),
		hull_dark
	)

	# 6. Twin engine housings & dark nozzles
	for side in [-1.0, 1.0]:
		var ex := float(side) * 15.5
		draw_colored_polygon(
			PackedVector2Array([
				Vector2(ex - 6.0, 18.0), Vector2(ex + 6.0, 18.0),
				Vector2(ex + 7.2, 36.0), Vector2(ex - 7.2, 36.0),
			]),
			panel_dark
		)
		draw_colored_polygon(
			PackedVector2Array([
				Vector2(ex - 5.2, 35.5), Vector2(ex + 5.2, 35.5),
				Vector2(ex + 6.5, 40.5), Vector2(ex - 6.5, 40.5),
			]),
			Color(0.28, 0.34, 0.45, hull_alpha)
		)
		draw_line(Vector2(ex - 4.0, 24.0), Vector2(ex + 4.0, 24.0), hull_trim, 1.2, true)

	# 7. Main sculpted fuselage (lit port bevel + shaded starboard bevel)
	draw_colored_polygon(
		PackedVector2Array([
			Vector2(0.0, -58.0),
			Vector2(-10.5, -28.0),
			Vector2(-14.5, 8.0),
			Vector2(-10.5, 36.0),
			Vector2(0.0, 40.0),
		]),
		hull_light
	)
	draw_colored_polygon(
		PackedVector2Array([
			Vector2(0.0, -58.0),
			Vector2(10.5, -28.0),
			Vector2(14.5, 8.0),
			Vector2(10.5, 36.0),
			Vector2(0.0, 40.0),
		]),
		hull_dark
	)
	# Crisp central ridge highlight & nose spire
	draw_line(Vector2(0.0, -58.0), Vector2(0.0, 38.0), Color(1.0, 1.0, 1.0, 0.42 * hull_alpha), 1.3, true)
	draw_line(Vector2(0.0, -58.0), Vector2(0.0, -66.5), hull_trim, 1.6, true)
	draw_circle(Vector2(0.0, -67.0), 1.9, Color(1.0, 1.0, 1.0, 0.85 * hull_alpha), true, -1.0, true)

	# Animated brushed-gold specular sheen sweep when Golden Hull is active
	if _golden_alpha > 0.15:
		var sheen_y := lerpf(-54.0, 36.0, fposmod(_time * 0.55, 1.0))
		draw_line(
			Vector2(-10.0, sheen_y),
			Vector2(10.0, sheen_y - 6.0),
			Color(1.0, 0.99, 0.85, 0.65 * _golden_alpha * hull_alpha),
			3.2,
			true
		)

	# 8. Glowing Reactor Core Ring with 3 spinning orbital nodes
	var core_pos := Vector2(0.0, 10.5)
	var core_col := hull_trim
	if _disco_alpha > 0.35:
		core_col = Color.from_hsv(fposmod(_time * 0.75, 1.0), 0.9, 1.0, hull_alpha)
	elif _red_alert_alpha > 0.45:
		core_col = Color("#FF3B30", hull_alpha)
	var core_pulse := 0.78 + 0.22 * sin(_time * 5.2)
	draw_circle(core_pos, 10.5, panel_dark, true, -1.0, true)
	draw_circle(core_pos, 13.5, Color(core_col.r, core_col.g, core_col.b, 0.20 * core_pulse * hull_alpha), true, -1.0, true)
	draw_arc(core_pos, 8.2, 0.0, TAU, 28, Color(core_col.r, core_col.g, core_col.b, 0.92 * hull_alpha), 2.1, true)
	draw_circle(core_pos, 3.8 * core_pulse, Color(1.0, 1.0, 1.0, 0.92 * hull_alpha), true, -1.0, true)
	for ni in range(3):
		var na := _time * 3.1 + float(ni) * (TAU / 3.0)
		var np := core_pos + Vector2(cos(na), sin(na)) * 8.2
		draw_circle(np, 2.0, Color(1.0, 1.0, 1.0, 0.95 * hull_alpha), true, -1.0, true)

	# 9. Glass Cockpit Canopy with curved specular glint
	draw_colored_polygon(
		PackedVector2Array([
			Vector2(0.0, -40.5),
			Vector2(-6.2, -25.0),
			Vector2(-5.2, -14.5),
			Vector2(0.0, -12.0),
			Vector2(5.2, -14.5),
			Vector2(6.2, -25.0),
		]),
		Color(0.05, 0.22, 0.42, 0.95 * hull_alpha)
	)
	draw_colored_polygon(
		PackedVector2Array([
			Vector2(0.0, -38.0),
			Vector2(-4.4, -25.0),
			Vector2(-3.4, -17.0),
			Vector2(0.0, -15.5),
		]),
		Color(0.22, 0.72, 0.98, 0.52 * hull_alpha)
	)
	draw_line(Vector2(-3.2, -31.0), Vector2(-3.8, -21.0), Color(1.0, 1.0, 1.0, 0.78 * hull_alpha), 1.6, true)

	# 10. Rotating Dorsal Auto-Laser Turret
	var turret_pos := Vector2(0.0, -6.5)
	var local_turret_ang := _turret_angle - bank
	var t_dir := Vector2(cos(local_turret_ang), sin(local_turret_ang))
	var t_perp := Vector2(-t_dir.y, t_dir.x)
	draw_circle(turret_pos, 4.6, panel_dark, true, -1.0, true)
	var turret_col := Color("#FBBF24", hull_alpha) if _auto_laser_enabled else Color(0.65, 0.76, 0.90, hull_alpha)
	draw_line(turret_pos + t_perp * 1.7, turret_pos + t_perp * 1.7 + t_dir * 10.5, turret_col, 1.6, true)
	draw_line(turret_pos - t_perp * 1.7, turret_pos - t_perp * 1.7 + t_dir * 10.5, turret_col, 1.6, true)
	if _auto_laser_enabled:
		draw_circle(turret_pos + t_dir * 10.5, 2.5, Color("#FDE68A", 0.85 * hull_alpha), true, -1.0, true)

	# 11. Cloak Holographic Shimmer & Scanlines
	if _cloak_alpha > 0.04:
		var jitter_x := sin(_time * 22.0) * 2.2 * _cloak_alpha
		var ghost_col := Color(0.35, 0.85, 1.0, 0.45 * _cloak_alpha)
		var ghost_pts := PackedVector2Array([
			Vector2(jitter_x, -58.0),
			Vector2(-10.5 + jitter_x, -28.0),
			Vector2(-50.0 + jitter_x, 22.0),
			Vector2(-10.5 + jitter_x, 36.0),
			Vector2(jitter_x, 40.0),
			Vector2(10.5 + jitter_x, 36.0),
			Vector2(50.0 + jitter_x, 22.0),
			Vector2(10.5 + jitter_x, -28.0),
			Vector2(jitter_x, -58.0),
		])
		draw_polyline(ghost_pts, ghost_col, 1.3, true)
		for si in range(5):
			var scan_y := lerpf(-54.0, 38.0, fposmod(_time * 0.85 + float(si) * 0.20, 1.0))
			var hw := lerpf(8.0, 42.0, clampf((scan_y + 54.0) / 92.0, 0.0, 1.0))
			draw_line(
				Vector2(-hw, scan_y),
				Vector2(hw, scan_y),
				Color(0.56, 0.92, 1.0, 0.48 * _cloak_alpha),
				1.3,
				true
			)

	# 12. Hull Repair Emerald Nanite Scan Ring
	if _repair_fx_timer > 0.0:
		var rp := 1.0 - (_repair_fx_timer / _repair_fx_duration)
		var scan_y := lerpf(-60.0, 44.0, rp)
		var fade := sin(rp * PI)
		draw_line(Vector2(-54.0, scan_y), Vector2(54.0, scan_y), Color(0.20, 0.92, 0.62, 0.82 * fade), 2.8, true)
		draw_line(Vector2(-54.0, scan_y - 3.0), Vector2(54.0, scan_y - 3.0), Color(0.65, 1.0, 0.85, 0.35 * fade), 5.0, true)

	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	# 13. Pulsing Deflector Shield Dome (world space around starship)
	if _shield_alpha > 0.02:
		var sr := (73.0 + sin(_time * 3.1) * 2.4) * s
		var sa := _shield_alpha
		var scol := Color("#38BDF8")
		if _disco_alpha > 0.35:
			scol = Color.from_hsv(fposmod(_time * 0.5 + 0.5, 1.0), 0.80, 1.0)
		elif _red_alert_alpha > 0.45:
			scol = scol.lerp(Color("#FB7185"), 0.45)

		draw_circle(ship_pos, sr, Color(scol.r, scol.g, scol.b, 0.065 * sa), true, -1.0, true)
		draw_arc(ship_pos, sr + 3.0 * s, 0.0, TAU, 56, Color(scol.r, scol.g, scol.b, 0.16 * sa), 5.0 * s, true)
		draw_arc(ship_pos, sr, 0.0, TAU, 56, Color(scol.r, scol.g, scol.b, 0.62 * sa), 1.8 * s, true)

		# Subtle hexagonal shield lattice facets
		var hex_r := 18.0 * s
		for hx in [-1, 0, 1]:
			for hy in [-1, 0, 1]:
				var off := Vector2(float(hx) * hex_r * 1.55, float(hy) * hex_r * 1.35 + (hex_r * 0.65 if hx != 0 else 0.0))
				if off.length() + hex_r * 0.85 > sr:
					continue
				var wave := 0.35 + 0.65 * sin(_time * 3.8 - off.length() * 0.05)
				_draw_hexagon(ship_pos + off, hex_r * 0.72, Color(scol.r, scol.g, scol.b, 0.15 * wave * sa), 1.0)

		# 3 rotating bright cyan deflector shimmer arcs
		for ai in range(3):
			var base_a := _time * 1.25 + float(ai) * (TAU / 3.0)
			draw_arc(
				ship_pos,
				sr,
				base_a,
				base_a + 0.68,
				18,
				Color(0.82, 0.97, 1.0, 0.82 * sa),
				2.6 * s,
				true
			)


func _draw_hexagon(center: Vector2, r: float, color: Color, width: float) -> void:
	var pts := PackedVector2Array()
	for i in range(7):
		var a := float(i % 6) * (TAU / 6.0) + PI / 6.0
		pts.append(center + Vector2(cos(a), sin(a)) * r)
	draw_polyline(pts, color, width, true)


func _draw_lasers(s: float) -> void:
	for b in _lasers:
		var beam: Dictionary = b
		var t := clampf(float(beam["age"]) / float(beam["duration"]), 0.0, 1.0)
		var alpha := 1.0 - pow(t, 1.6)
		var from_p: Vector2 = beam["from"]
		var to_p: Vector2 = beam["to"]
		var col: Color = beam["color"]
		var w := float(beam["width"]) * s * lerpf(1.25, 0.45, t)

		draw_line(from_p, to_p, Color(col.r, col.g, col.b, 0.24 * alpha), w * 3.4, true)
		draw_line(from_p, to_p, Color(col.r, col.g, col.b, 0.90 * alpha), w * 1.25, true)
		draw_line(from_p, to_p, Color(1.0, 1.0, 1.0, 0.96 * alpha), maxf(1.0, w * 0.48), true)

		# Muzzle flash & expanding impact shockwave ring
		draw_circle(from_p, (7.0 * (1.0 - t) + 2.0) * s, Color(1.0, 1.0, 1.0, 0.75 * alpha), true, -1.0, true)
		draw_arc(to_p, lerpf(6.0, 34.0, t) * s, 0.0, TAU, 24, Color(col.r, col.g, col.b, 0.80 * alpha), 2.0 * s, true)


func _draw_particles() -> void:
	for p in _particles:
		var pd: Dictionary = p
		var life_t := clampf(float(pd["life"]) / maxf(0.01, float(pd["max_life"])), 0.0, 1.0)
		var alpha := (1.0 - life_t) * (1.0 - life_t * 0.4)
		var pos: Vector2 = pd["pos"]
		var sz := float(pd["size"]) * lerpf(1.0, 0.35, life_t)
		var base_col: Color = pd["color"]
		var col := Color(base_col.r, base_col.g, base_col.b, base_col.a * alpha)
		var kind := str(pd["kind"])

		match kind:
			"star":
				_draw_four_point_star(pos, sz, col)
			"heart":
				_draw_vector_heart(pos, sz, col)
			"plus":
				draw_line(pos + Vector2(-sz, 0.0), pos + Vector2(sz, 0.0), col, 1.8, true)
				draw_line(pos + Vector2(0.0, -sz), pos + Vector2(0.0, sz), col, 1.8, true)
			"shard":
				var r := float(pd.get("rot", 0.0))
				draw_colored_polygon(
					PackedVector2Array([
						pos + Vector2(sz, 0.0).rotated(r),
						pos + Vector2(-sz * 0.6, sz * 0.75).rotated(r),
						pos + Vector2(-sz * 0.8, -sz * 0.65).rotated(r),
					]),
					col
				)
			"ember":
				draw_circle(pos, sz * 1.55, Color(col.r, col.g, col.b, col.a * 0.25), true, -1.0, true)
				draw_circle(pos, sz, col, true, -1.0, true)
			_:
				draw_circle(pos, sz, col, true, -1.0, true)


func _draw_four_point_star(center: Vector2, r: float, color: Color) -> void:
	var inner := r * 0.28
	draw_colored_polygon(
		PackedVector2Array([
			center + Vector2(0.0, -r),
			center + Vector2(inner, 0.0),
			center + Vector2(0.0, r),
			center + Vector2(-inner, 0.0),
		]),
		color
	)
	draw_colored_polygon(
		PackedVector2Array([
			center + Vector2(-r, 0.0),
			center + Vector2(0.0, -inner),
			center + Vector2(r, 0.0),
			center + Vector2(0.0, inner),
		]),
		color
	)


func _draw_vector_heart(center: Vector2, r: float, color: Color) -> void:
	var l := center + Vector2(-r * 0.36, -r * 0.20)
	var ri := center + Vector2(r * 0.36, -r * 0.20)
	draw_circle(l, r * 0.42, color, true, -1.0, true)
	draw_circle(ri, r * 0.42, color, true, -1.0, true)
	draw_colored_polygon(
		PackedVector2Array([
			center + Vector2(-r * 0.75, -r * 0.04),
			center + Vector2(r * 0.75, -r * 0.04),
			center + Vector2(0.0, r * 0.85),
		]),
		color
	)


func _draw_chat_bubbles(s: float) -> void:
	var font := _get_font()
	var bold := _get_bold_font()

	for b in _chat_bubbles:
		var bd: Dictionary = b
		var progress := clampf(float(bd["age"]) / float(bd["duration"]), 0.0, 1.0)
		var pos: Vector2 = bd["pos"]
		var sz: Vector2 = bd["size"]
		var seed_off := float(bd["seed_offset"])

		# Pop-in and dissolve alpha
		var pop := clampf(progress / 0.12, 0.0, 1.0)
		var pop_scale := 0.78 + 0.22 * (1.0 - pow(1.0 - pop, 3.0))
		var dissolve_alpha := 1.0 - clampf((progress - 0.74) / 0.26, 0.0, 1.0)
		var burn_t := clampf((progress - 0.10) / 0.68, 0.0, 1.0)

		var eff_sz := sz * pop_scale
		var top_left := pos - eff_sz * 0.5
		var rect := Rect2(top_left, eff_sz)

		# Ambient warm fire halo behind burning chat bubble
		if burn_t > 0.02:
			var glow_a := sin(clampf(progress, 0.0, 1.0) * PI) * 0.42
			_draw_soft_glow(pos + Vector2(0.0, eff_sz.y * 0.12), eff_sz.x * 0.92, Color("#FF6A00"), glow_a)

		if dissolve_alpha > 0.03:
			# Speech bubble tail (bottom-left)
			var tail_col := Color(0.22, 0.24, 0.29, 0.94 * dissolve_alpha).lerp(
				Color(0.08, 0.05, 0.04, 0.90 * dissolve_alpha),
				clampf(burn_t * 1.5, 0.0, 1.0)
			)
			draw_colored_polygon(
				PackedVector2Array([
					Vector2(rect.position.x + 18.0, rect.end.y - 2.0),
					Vector2(rect.position.x + 32.0, rect.end.y - 2.0),
					Vector2(rect.position.x + 11.0, rect.end.y + 12.0),
				]),
				tail_col
			)

			# Bloated grey AI chat bubble body
			_sb_chat_bubble.bg_color = Color(0.22, 0.24, 0.29, 0.95 * dissolve_alpha)
			_sb_chat_bubble.border_color = Color(0.46, 0.50, 0.60, 0.72 * dissolve_alpha)
			draw_style_box(_sb_chat_bubble, rect)

			# Header row ("AI Assistant") + verbose wall-of-text lines
			var text_col := Color(0.86, 0.89, 0.94, 0.92 * dissolve_alpha).lerp(
				Color(0.95, 0.52, 0.24, 0.85 * dissolve_alpha),
				burn_t * 0.65
			)
			var muted_col := Color(0.62, 0.66, 0.74, 0.82 * dissolve_alpha)
			draw_circle(rect.position + Vector2(18.0, 18.0), 6.0, Color(0.46, 0.50, 0.58, 0.9 * dissolve_alpha), true, -1.0, true)
			if bold != null:
				draw_string(bold, rect.position + Vector2(29.0, 22.0), "AI Assistant", HORIZONTAL_ALIGNMENT_LEFT, eff_sz.x - 40.0, 11, muted_col)
			if font != null:
				draw_string(font, rect.position + Vector2(13.0, 41.0), "Certainly! Here is a 6-paragraph", HORIZONTAL_ALIGNMENT_LEFT, eff_sz.x - 24.0, 11, text_col)
				draw_string(font, rect.position + Vector2(13.0, 56.0), "wall of text...", HORIZONTAL_ALIGNMENT_LEFT, eff_sz.x - 24.0, 11, text_col)

			# Faux-paragraph grey wall-of-text skeleton bars
			var bar_col := Color(0.44, 0.48, 0.56, 0.45 * dissolve_alpha)
			draw_rect(Rect2(rect.position + Vector2(13.0, 64.0), Vector2(eff_sz.x * 0.78, 5.0)), bar_col)
			draw_rect(Rect2(rect.position + Vector2(13.0, 73.0), Vector2(eff_sz.x * 0.66, 5.0)), bar_col)
			draw_rect(Rect2(rect.position + Vector2(13.0, 82.0), Vector2(eff_sz.x * 0.52, 5.0)), bar_col)

			# Rising charred soot overlay from bottom upward
			var char_h := eff_sz.y * clampf(burn_t * 1.08, 0.0, 1.0)
			if char_h > 4.0:
				var char_rect := Rect2(rect.position.x, rect.end.y - char_h, eff_sz.x, char_h)
				_sb_chat_char.bg_color = Color(0.07, 0.04, 0.03, 0.92 * dissolve_alpha)
				_sb_chat_char.border_color = Color(1.0, 0.42, 0.08, 0.80 * dissolve_alpha)
				draw_style_box(_sb_chat_char, char_rect)

				# Glowing molten char frontier line
				var front_y := rect.end.y - char_h
				var zig := PackedVector2Array()
				for zi in range(13):
					var zx := lerpf(rect.position.x + 4.0, rect.end.x - 4.0, float(zi) / 12.0)
					var zy := front_y + sin(_time * 16.0 + float(zi) * 1.4 + seed_off) * 3.2
					zig.append(Vector2(zx, zy))
				draw_polyline(zig, Color(1.0, 0.54, 0.10, 0.92 * dissolve_alpha), 2.8, true)
				draw_polyline(zig, Color(1.0, 0.94, 0.65, 0.85 * dissolve_alpha), 1.1, true)

		# Organic multi-layered roaring flames along the burn front!
		var flame_intensity := sin(clampf(progress, 0.0, 1.0) * PI)
		if flame_intensity > 0.04:
			var front_y := rect.end.y - eff_sz.y * burn_t
			var tongue_count := 13
			for ti in range(tongue_count):
				var frac := (float(ti) + 0.5) / float(tongue_count)
				var jitter_x := sin(float(ti) * 3.7 + seed_off) * 4.5 * s
				var fx := clampf(lerpf(rect.position.x + 12.0, rect.end.x - 12.0, frac) + jitter_x, rect.position.x + 8.0, rect.end.x - 8.0)
				# Natural flame silhouette: taller near center & varied peaks
				var arch := 0.72 + 0.52 * sin(frac * PI)
				var wave_a := absf(sin(_time * 10.5 + float(ti) * 2.1 + seed_off))
				var wave_b := 0.5 + 0.5 * cos(_time * 15.0 + float(ti) * 3.4)
				var sway := (sin(_time * 12.0 + float(ti) * 1.6 + seed_off) * 7.5 + cos(_time * 7.0 + float(ti)) * 3.5) * s
				var fh := (16.0 + 30.0 * wave_a * arch + 10.0 * wave_b) * flame_intensity * s
				var fw := (9.5 + 6.5 * arch * (0.6 + 0.4 * wave_b)) * s
				var stagger_y := sin(float(ti) * 2.9 + seed_off) * 5.0 * s
				var fy := clampf(front_y + 7.0 * s + stagger_y, rect.position.y + 8.0, rect.end.y + 3.0)

				# Soft glowing rounded flame base + leaning outer crimson-orange plume
				var c_outer := Color(1.0, 0.26, 0.02, 0.68 * flame_intensity)
				draw_circle(Vector2(fx, fy - fw * 0.25), fw * 0.85, c_outer, true, -1.0, true)
				draw_colored_polygon(
					PackedVector2Array([
						Vector2(fx - fw * 0.86, fy - fw * 0.15),
						Vector2(fx + fw * 0.86, fy - fw * 0.15),
						Vector2(fx + sway, fy - fh * 1.15),
					]),
					c_outer
				)
				# Mid luminous amber flame body
				var c_mid := Color(1.0, 0.62, 0.06, 0.86 * flame_intensity)
				draw_circle(Vector2(fx + sway * 0.12, fy - fw * 0.18), fw * 0.58, c_mid, true, -1.0, true)
				draw_colored_polygon(
					PackedVector2Array([
						Vector2(fx - fw * 0.56, fy - fw * 0.10),
						Vector2(fx + fw * 0.56, fy - fw * 0.10),
						Vector2(fx + sway * 0.72, fy - fh * 0.82),
					]),
					c_mid
				)
				# Inner white-gold hot flame core
				var c_core := Color(1.0, 0.96, 0.76, 0.95 * flame_intensity)
				draw_circle(Vector2(fx + sway * 0.14, fy - fw * 0.08), fw * 0.30, c_core, true, -1.0, true)
				draw_colored_polygon(
					PackedVector2Array([
						Vector2(fx - fw * 0.28, fy - fw * 0.05),
						Vector2(fx + fw * 0.28, fy - fw * 0.05),
						Vector2(fx + sway * 0.42, fy - fh * 0.48),
					]),
					c_core
				)


func _draw_floating_texts() -> void:
	var bold := _get_bold_font()
	if bold == null:
		return
	for ft in _floating_texts:
		var d: Dictionary = ft
		var t := clampf(float(d["age"]) / float(d["duration"]), 0.0, 1.0)
		var alpha := 1.0 - pow(t, 2.2)
		var pos: Vector2 = d["pos"]
		var txt := str(d["text"])
		var fsz := int(d["font_size"])
		var col: Color = d["color"]
		var draw_c := Color(col.r, col.g, col.b, alpha)
		var shadow_c := Color(0.0, 0.0, 0.0, 0.75 * alpha)
		draw_string(bold, pos + Vector2(-119.0, 1.0), txt, HORIZONTAL_ALIGNMENT_CENTER, 240.0, fsz, shadow_c)
		draw_string(bold, pos + Vector2(-120.0, 0.0), txt, HORIZONTAL_ALIGNMENT_CENTER, 240.0, fsz, draw_c)


func _draw_red_alert_overlay(vp: Vector2, s: float) -> void:
	if _red_alert_alpha <= 0.01:
		return
	var pulse := 0.45 + 0.55 * (0.5 + 0.5 * sin(_time * 7.2))
	var a := _red_alert_alpha * pulse
	var edge := 38.0 * s
	var c_out := Color(0.95, 0.08, 0.14, 0.36 * a)
	var c_in := Color(0.95, 0.08, 0.14, 0.0)

	# 4-edge crimson warning vignette
	draw_polygon(
		PackedVector2Array([Vector2(0, 0), Vector2(vp.x, 0), Vector2(vp.x, edge), Vector2(0, edge)]),
		PackedColorArray([c_out, c_out, c_in, c_in])
	)
	draw_polygon(
		PackedVector2Array([Vector2(0, vp.y - edge), Vector2(vp.x, vp.y - edge), Vector2(vp.x, vp.y), Vector2(0, vp.y)]),
		PackedColorArray([c_in, c_in, c_out, c_out])
	)
	draw_polygon(
		PackedVector2Array([Vector2(0, 0), Vector2(edge, 0), Vector2(edge, vp.y), Vector2(0, vp.y)]),
		PackedColorArray([c_out, c_in, c_in, c_out])
	)
	draw_polygon(
		PackedVector2Array([Vector2(vp.x - edge, 0), Vector2(vp.x, 0), Vector2(vp.x, vp.y), Vector2(vp.x - edge, vp.y)]),
		PackedColorArray([c_in, c_out, c_out, c_in])
	)

	# Crisp crimson perimeter hairline & warning label
	draw_rect(Rect2(1.5, 1.5, vp.x - 3.0, vp.y - 3.0), Color(1.0, 0.22, 0.26, 0.72 * a), false, 2.5)
	var bold := _get_bold_font()
	if bold != null:
		draw_string(
			bold,
			Vector2(vp.x * 0.5 - 90.0, 30.0),
			"⚠ RED ALERT",
			HORIZONTAL_ALIGNMENT_CENTER,
			180.0,
			12,
			Color(1.0, 0.45, 0.48, 0.92 * a)
		)


func _draw_diegetic_hud(vp: Vector2) -> void:
	var bold := _get_bold_font()
	var font := _get_font()
	var mono := _get_mono_font()

	# 1. Top-left sleek translucent pill: "ORBITAL // ZERO" + "★ found/total"
	var title_txt := "ORBITAL // ZERO"
	var egg_txt := "★ %d/%d" % [_eggs_found, _eggs_total]
	var title_w := bold.get_string_size(title_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x if bold != null else 108.0
	var egg_w := mono.get_string_size(egg_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x if mono != null else 38.0
	var egg_pill_w := egg_w + 16.0
	var pill_w := 14.0 + 12.0 + title_w + 12.0 + egg_pill_w + 8.0
	var pill_h := 32.0
	var pill_rect := Rect2(14.0, 14.0, pill_w, pill_h)

	draw_style_box(_sb_pill, pill_rect)

	# Live pulsing cyan/red status indicator dot
	var dot_col := Color("#EF4444") if _red_alert_enabled else (Color("#FFD23F") if _golden_hull_enabled else Color("#38BDF8"))
	var dot_pos := pill_rect.position + Vector2(15.0, pill_h * 0.5)
	draw_circle(dot_pos, 5.2, Color(dot_col.r, dot_col.g, dot_col.b, 0.26), true, -1.0, true)
	draw_circle(dot_pos, 2.8, dot_col, true, -1.0, true)

	if bold != null:
		draw_string(
			bold,
			pill_rect.position + Vector2(26.0, 20.5),
			title_txt,
			HORIZONTAL_ALIGNMENT_LEFT,
			title_w + 4.0,
			12,
			Color(0.95, 0.97, 1.0, 0.94)
		)

	# Easter egg counter sub-pill (glows warm gold once >= 1 found!)
	var egg_rect := Rect2(
		pill_rect.position.x + 26.0 + title_w + 10.0,
		pill_rect.position.y + 5.0,
		egg_pill_w,
		pill_h - 10.0
	)
	var has_egg := _eggs_found >= 1
	draw_style_box(_sb_egg_pill_gold if has_egg else _sb_egg_pill, egg_rect)
	if mono != null:
		draw_string(
			mono,
			Vector2(egg_rect.position.x, egg_rect.position.y + 15.0),
			egg_txt,
			HORIZONTAL_ALIGNMENT_CENTER,
			egg_rect.size.x,
			11,
			Color("#FFD23F") if has_egg else Color(0.74, 0.80, 0.90, 0.72)
		)

	# 2. Bottom-left subtle 1-line muted micro-hint
	if font != null:
		var hint_txt := "Click asteroids to mine · Pet Astro-Neko · Pilot via OpenUI HUD →"
		var max_hint_w := maxf(120.0, vp.x - 84.0)
		draw_string(
			font,
			Vector2(16.0, vp.y - 16.0),
			hint_txt,
			HORIZONTAL_ALIGNMENT_LEFT,
			max_hint_w,
			11,
			Color(0.72, 0.79, 0.90, 0.56)
		)

	# 3. Bottom-right small rounded Burn-the-Chat flame icon button
	var btn_rect := _get_burn_button_rect()
	draw_style_box(_sb_burn_btn_hover if (_hovered_burn_btn or _pressed_burn_btn) else _sb_burn_btn, btn_rect)
	_draw_crisp_flame_icon(btn_rect.get_center(), 10.5, _hovered_burn_btn or _pressed_burn_btn)


func _draw_crisp_flame_icon(center: Vector2, r: float, hot: bool) -> void:
	var sway := sin(_time * 6.5) * (1.2 if hot else 0.5)
	var c := center + Vector2(0.0, 2.0)
	if hot:
		draw_circle(center, r * 1.25, Color(1.0, 0.45, 0.10, 0.24), true, -1.0, true)

	# Outer vibrant flame drop
	draw_circle(c + Vector2(0.0, 1.8), r * 0.62, Color("#FF5A1F"), true, -1.0, true)
	draw_colored_polygon(
		PackedVector2Array([
			c + Vector2(-r * 0.62, 1.2),
			c + Vector2(r * 0.62, 1.2),
			c + Vector2(sway, -r * 1.15),
		]),
		Color("#FF5A1F")
	)
	# Mid amber flame
	draw_circle(c + Vector2(0.0, 2.6), r * 0.42, Color("#FFB020"), true, -1.0, true)
	draw_colored_polygon(
		PackedVector2Array([
			c + Vector2(-r * 0.40, 2.2),
			c + Vector2(r * 0.40, 2.2),
			c + Vector2(sway * 0.65, -r * 0.62),
		]),
		Color("#FFB020")
	)
	# Bright white-yellow core
	draw_circle(c + Vector2(0.0, 3.6), r * 0.22, Color("#FFF6B3"), true, -1.0, true)
