# Harbour Buoy Defense — landscape tower defense on open water.
# Smuggler boats sail from the left toward the quay on the right;
# your towers are floating buoys — lantern, cannon and bell —
# moored wherever you drop them in the harbour. The twist: the
# tide never stops. A current runs through the harbour and its
# direction slowly veers, so every unanchored buoy drifts with
# it and your carefully placed defensive line quietly slides
# out of position. Drag a buoy to tow it back where it belongs:
# towing costs coins by distance and drops its anchor, holding
# it against the tide for a while before the anchor slips and
# the drift resumes. Distinct from earlier defenses: no lanes,
# no grid, no fixed towers — position itself decays, and
# re-anchoring is a running cost you must budget for.
extends "res://scripts/core.gd"

# --- Patch Pass 3 (worker G): mid-session save/resume (game-local,
# user://round.cfg; no core change). Checkpoint semantics: WAVE-BOUNDARY only. Written in the build
# phase (before wave 1 once anything is built, and after each cleared
# wave) on build/upgrade/sell and core save_game() calls (pause/
# background/menu/quit). It stores level, completed waves, lives,
# economy, score and every tower/defence (plot/cell + level). Mid-wave
# entity state is NOT saved: quitting mid-wave resumes in the build
# phase before that wave, with the pre-wave economy/towers, and the
# wave is replayed from its start. Builds made mid-wave are likewise
# only checkpointed once the wave is cleared.
# Pressing PLAY untouched resumes (the menu button relabels to
# RESUME ... so it is never silent); changing the level with the menu
# arrows, pause->Restart, and Play Again / Next Level all start fresh
# and abandon the save. Core Reset progress clears it. Corrupt/stale
# saves are validated field by field and discarded, never trusted.
# Completion (win or loss) clears it before game_over. Pristine
# sessions are not saved. Self-test mode bypasses resume.
var _round_active: bool = false
var _round_from_menu: bool = false
var _round_wiped: bool = false
var _menu_seen: bool = false
var _menu_changed: bool = false
var _menu_level: int = -1

func start_game() -> void:
	_round_from_menu = state == ST_MENU and not _menu_changed
	super.start_game()
	_menu_changed = false

func _show_menu() -> void:
	if _menu_seen and state == ST_MENU and level != _menu_level:
		_menu_changed = true  # level arrows re-show the menu from the menu
	_menu_seen = true
	_menu_level = level
	super._show_menu()
	if not _menu_changed:
		var sv := _round_load()
		if not sv.is_empty():
			for ch in ui.get_children():
				if ch is Button and (ch as Button).text.begins_with("▶"):
					(ch as Button).text = _round_resume_label(sv)
					break

func save_game() -> void:
	super.save_game()
	if total_plays == 0 and total_wins == 0 and best_score == 0 and unlocked_level == 1:
		# Only core's Reset progress zeroes all four at once (a live
		# session implies total_plays >= 1), so this is a reset.
		_round_clear()
		_round_wiped = true
	elif _round_active:
		_round_save()

func resume_game() -> void:
	if _round_wiped:
		_round_wiped = false
		_round_active = false
		_show_menu()
		return
	super.resume_game()

func _round_clear() -> void:
	var d := DirAccess.open("user://")
	if d != null and d.file_exists("round.cfg"):
		d.remove("round.cfg")

func _round_finish() -> void:
	_round_active = false
	_round_clear()

func _round_take() -> Dictionary:
	if _test_mode or not _round_from_menu:
		_round_clear()
		return {}
	var sv := _round_load()
	if sv.is_empty():
		_round_clear()  # missing/corrupt/stale: start clean
	return sv

func _round_int(cf: ConfigFile, key: String, lo: int, hi: int) -> int:
	if not cf.has_section_key("round", key):
		return -9999
	var v: Variant = cf.get_value("round", key)
	if v is int or v is float:
		var n := int(v)
		if n >= lo and n <= hi and float(n) == float(v):
			return n
	return -9999

func _round_float(cf: ConfigFile, key: String, lo: float, hi: float) -> float:
	if not cf.has_section_key("round", key):
		return -99999.0
	var v: Variant = cf.get_value("round", key)
	if v is int or v is float:
		var f := float(v)
		if f >= lo and f <= hi and not is_nan(f) and not is_inf(f):
			return f
	return -99999.0

func _round_num(v: Variant, lo: float, hi: float) -> float:
	if v is int or v is float:
		var f := float(v)
		if f >= lo and f <= hi and not is_nan(f) and not is_inf(f):
			return f
	return -99999.0

func _round_eint(e: Array, i: int, lo: int, hi: int) -> int:
	if i < 0 or i >= e.size():
		return -9999
	var f := _round_num(e[i], float(lo), float(hi))
	if f == -99999.0 or float(int(f)) != f:
		return -9999
	return int(f)

func _round_efloat(e: Array, i: int, lo: float, hi: float) -> float:
	if i < 0 or i >= e.size():
		return -99999.0
	return _round_num(e[i], lo, hi)

func _panel_oy() -> float:
	# Patch Pass 3 layout: extra height beyond the 720 base (tablet /
	# tall landscape). Cards spread by it, action rows bottom-anchor;
	# at base height this is 0 and the layout is unchanged.
	return maxf(0.0, H() - 720.0)

func press(pos: Vector2) -> void:
	_press_impl(pos)
	_round_save()  # place/anchor/sell checkpoint (build phase only)

func release(pos: Vector2) -> void:
	_release_impl(pos)
	_round_save()  # tow checkpoint (build phase only)

func _round_resume_label(sv: Dictionary) -> String:
	return "▶  RESUME WAVE %d" % (int(sv["wave"]) + 1)

func _round_load() -> Dictionary:
	var cf := ConfigFile.new()
	if cf.load("user://round.cfg") != OK or _round_int(cf, "v", 1, 1) == -9999:
		return {}
	var lvl := _round_int(cf, "level", 1, 999)
	var wv := _round_int(cf, "wave", 0, 12)
	var scr := _round_int(cf, "score", 0, 1000000)
	var eco := _round_int(cf, "coins", 0, 100000)
	var liv := _round_int(cf, "hull", 1, 99)
	var sunk_v := _round_int(cf, "sunk", 0, 100000)
	var leak := _round_int(cf, "leaks", 0, 100000)
	var reanch := _round_int(cf, "reanchored", 0, 100000)
	var tang := _round_float(cf, "tide_angle", -20.0, 20.0)
	var ttgt := _round_float(cf, "tide_target", -20.0, 20.0)
	var tt := _round_float(cf, "tide_t", 0.0, 60.0)
	var raw: Variant = cf.get_value("round", "buoys", null)
	if lvl == -9999 or wv == -9999 or scr == -9999 or eco == -9999 \
			or liv == -9999 or sunk_v == -9999 or leak == -9999 \
			or reanch == -9999 or tang == -99999.0 or ttgt == -99999.0 \
			or tt == -99999.0 or not (raw is Array) \
			or (raw as Array).size() > 60 \
			or wv >= 8 + mini(lvl - 1, 2):
		return {}
	var buoys_s: Array = []
	for e_v in raw:
		if not (e_v is Array) or (e_v as Array).size() != 8:
			return {}
		var e: Array = e_v
		var px := _round_efloat(e, 0, 64.0, DOCK_X - 44.0)
		var py := _round_efloat(e, 1, 142.0, 658.0)
		var hx := _round_efloat(e, 2, 64.0, DOCK_X - 44.0)
		var hy := _round_efloat(e, 3, 142.0, 658.0)
		var kind := _round_eint(e, 4, 0, 2)
		var anch := _round_efloat(e, 5, 0.0, 16.0)
		var towcd := _round_efloat(e, 6, 0.0, 5.0)
		var inv := _round_eint(e, 7, 0, 100000)
		if px == -99999.0 or py == -99999.0 or hx == -99999.0 \
				or hy == -99999.0 or kind == -9999 or anch == -99999.0 \
				or towcd == -99999.0 or inv == -9999:
			return {}
		buoys_s.append([px, py, hx, hy, kind, anch, towcd, inv])
	return {"level": lvl, "wave": wv, "score": scr, "coins": eco,
		"hull": liv, "sunk": sunk_v, "leaks": leak, "reanchored": reanch,
		"tide_angle": tang, "tide_target": ttgt, "tide_t": tt,
		"buoys": buoys_s}

func _round_save() -> void:
	if not _round_active or wave_active or finished:
		return
	if wave == 0 and score == 0 and buoys.is_empty() \
			and coins == 210 + mini(level, 12) * 18 and hull == 12:
		return
	var buoys_s: Array = []
	for b in buoys:
		var pos: Vector2 = b["pos"]
		var home: Vector2 = b["home"]
		buoys_s.append([pos.x, pos.y, home.x, home.y, int(b["kind"]),
			float(b["anchored"]), float(b["tow_cd"]), int(b["invested"])])
	var cf := ConfigFile.new()
	cf.set_value("round", "v", 1)
	cf.set_value("round", "level", level)
	cf.set_value("round", "wave", wave)
	cf.set_value("round", "score", score)
	cf.set_value("round", "coins", coins)
	cf.set_value("round", "hull", hull)
	cf.set_value("round", "sunk", sunk)
	cf.set_value("round", "leaks", leaks)
	cf.set_value("round", "reanchored", reanchored)
	cf.set_value("round", "tide_angle", tide_angle)
	cf.set_value("round", "tide_target", tide_target)
	cf.set_value("round", "tide_t", tide_t)
	cf.set_value("round", "buoys", buoys_s)
	cf.save("user://round.cfg")

func _round_apply(sv: Dictionary) -> void:
	wave = int(sv["wave"])
	score = int(sv["score"])
	coins = int(sv["coins"])
	hull = int(sv["hull"])
	sunk = int(sv["sunk"])
	leaks = int(sv["leaks"])
	reanchored = int(sv["reanchored"])
	tide_angle = float(sv["tide_angle"])
	tide_target = float(sv["tide_target"])
	tide_t = float(sv["tide_t"])
	buoys.clear()
	for e in sv["buoys"]:
		buoys.append({"pos": Vector2(float(e[0]), float(e[1])),
			"home": Vector2(float(e[2]), float(e[3])),
			"kind": int(e[4]), "cd": 0.2, "anchored": float(e[5]),
			"tow_cd": float(e[6]), "invested": int(e[7]),
			"flash": 0.0, "aim": 0.0, "ring_t": 0.0,
			"seed": rng.randf() * 10.0})
	sel = -1
	build_kind = -1
	towing = false
	banner_text = "Resumed — wave %d next" % (wave + 1)
	banner_t = 2.0

const WATER := Rect2(24, 104, 924, 592)
const DOCK_X := 884.0
const BUOY_NAMES: Array = ["Lantern Buoy", "Cannon Buoy", "Bell Buoy"]
const BUOY_COST: Array = [40, 90, 60]
const BUOY_RANGE: Array = [205.0, 252.0, 188.0]
const BUOY_DRIFT: Array = [1.0, 0.55, 0.8]  # heavier hulls drift less
const ANCHOR_COST := 8

var coins: int = 220
var hull: int = 12
var wave: int = 0
var waves_total: int = 8
var wave_active: bool = false
var spawn_queue: Array = []
var spawn_t: float = 0.0
var speed_mult: int = 1
var buoys: Array = []   # {pos,home,kind,cd,anchored,tow_cd,invested,flash,aim,ring_t}
var boats: Array = []   # {pos,hp,maxhp,spd,kind,slow_t,seed,flash,lane}
var shells: Array = []  # {pos,target,dmg,splash,kind}
var floaters: Array = []  # {p,text,t,col}
var build_kind: int = -1
var sel: int = -1
var towing: bool = false
var tow_pos := Vector2.ZERO
var tow_from := Vector2.ZERO
var tide_angle: float = 0.6
var tide_target: float = 0.6
var tide_t: float = 9.0
var banner_text: String = ""
var banner_t: float = 0.0
var msg_text: String = ""
var msg_t: float = 0.0
var t_run: float = 0.0
var finished: bool = false
var sunk: int = 0
var leaks: int = 0
var reanchored: int = 0
var floater_slot: int = 0

func game_config() -> Dictionary:
	return {
		"title": "Harbour Buoy Defense",
		"subtitle": "The tide moves your towers.",
		"howto": "Smuggler boats sail for the quay on the right. Tap a buoy card, then tap the water to moor it there. Lantern buoys shoot fast, cannon buoys splash hard from long range, and bell buoys slow every boat in earshot. Survive every wave with the quay intact.\n\nBut buoys float, and the tide never stops: the current veers slowly and drags every unanchored buoy with it, so your defensive line slides out of place. Drag a buoy to tow it back — towing costs coins by distance and drops its anchor, holding it fast for a while before the anchor slips. Or tap a buoy and pay to anchor it where it floats.\n\nWatch the tide arrow, budget coins for re-anchoring, and never let the line drift into a heap by the quay!",
		"hint": "Buoys drift! Drag to re-anchor",
		"motif": "harbourbuoy",
		"has_levels": true,
		"bg_top": Color(0.043, 0.180, 0.290), "bg_bot": Color(0.027, 0.110, 0.188),
		"accent": Color(1.0, 0.722, 0.302), "accent2": Color(0.208, 0.769, 0.847),
		"panel": Color(0.035, 0.145, 0.235, 0.95),
	}

# ---------------------------------------------------------------- layout
func panel_x() -> float:
	return W() - 308.0

func card_rect(i: int) -> Rect2:
	return Rect2(panel_x() + 12.0, 212.0 + float(i) * 78.0 + _panel_oy() * float(i + 1) / 3.0, 268.0, 72.0)

func anchor_rect() -> Rect2:
	# Patch6 D: dead space below anchor row reclaimed; anchor/start rows 88 visual+hit
	return Rect2(panel_x() + 12.0, 448.0 + _panel_oy(), 158.0, 88.0)

func sell_rect() -> Rect2:
	return Rect2(panel_x() + 182.0, 448.0 + _panel_oy(), 98.0, 88.0)

func start_rect() -> Rect2:
	return Rect2(panel_x() + 12.0, 608.0 + _panel_oy(), 180.0, 88.0)

func speed_rect() -> Rect2:
	return Rect2(panel_x() + 200.0, 608.0 + _panel_oy(), 80.0, 88.0)

func hash01(n: float) -> float:
	var v: float = sin(n * 12.9898) * 43758.5453
	return v - floor(v)

func tide_dir() -> Vector2:
	return Vector2(cos(tide_angle), sin(tide_angle))

func tide_strength() -> float:
	return 8.5 + float(wave) * 0.8 + float(mini(level - 1, 9)) * 0.4

func buoy_at(pos: Vector2) -> int:
	var best: int = -1
	var best_d: float = 52.0
	for i in buoys.size():
		var b: Dictionary = buoys[i]
		var d: float = pos.distance_to(b["pos"])
		if d < best_d:
			best_d = d
			best = i
	return best

func clamp_water(pos: Vector2) -> Vector2:
	return Vector2(clampf(pos.x, 64.0, DOCK_X - 44.0),
		clampf(pos.y, 142.0, 658.0))

func reset_game() -> void:
	var _sv := _round_take()
	if not _sv.is_empty():
		level = int(_sv["level"])
	_round_active = false
	coins = 210 + mini(level, 12) * 18
	hull = 12
	wave = 0
	waves_total = 8 + mini(level - 1, 2)
	wave_active = false
	spawn_queue.clear()
	spawn_t = 0.0
	speed_mult = 1
	buoys.clear()
	boats.clear()
	shells.clear()
	floaters.clear()
	build_kind = -1
	sel = -1
	towing = false
	tide_angle = rng.randf_range(-0.8, 0.8)
	tide_target = tide_angle
	tide_t = 9.0
	banner_text = ""
	banner_t = 0.0
	msg_text = ""
	msg_t = 0.0
	t_run = 0.0
	finished = false
	sunk = 0
	leaks = 0
	reanchored = 0
	floater_slot = 0
	_round_active = true
	_round_wiped = false
	if not _sv.is_empty():
		_round_apply(_sv)
	_round_save()

func show_msg(t: String) -> void:
	msg_text = t
	msg_t = 2.4

func show_banner(t: String) -> void:
	banner_text = t
	banner_t = 2.6

# Bounty popups are centre-clamped clear of the HUD and stacked
# 62px apart by slot so simultaneous sinkings never overlap.
func add_floater(pos: Vector2, text: String, col: Color) -> void:
	var y: float = clampf(pos.y - 56.0, 176.0, 520.0) \
		+ float(floater_slot % 3) * 62.0
	floater_slot += 1
	floaters.append({"p": Vector2(clampf(pos.x, 170.0, 800.0),
		minf(y, 640.0)), "text": text, "t": 0.0, "col": col})

# ---------------------------------------------------------------- buoys
func try_place(kind: int, pos: Vector2) -> bool:
	var at := clamp_water(pos)
	if pos.x > DOCK_X - 30.0 or not WATER.has_point(pos):
		show_msg("Moor it in open water.")
		sfx("fail", 0.9)
		return false
	for b_v in buoys:
		var b: Dictionary = b_v
		if at.distance_to(b["pos"]) < 58.0:
			show_msg("Too close to another buoy.")
			sfx("fail", 0.9)
			return false
	var cost: int = int(BUOY_COST[kind])
	if coins < cost:
		show_msg("Not enough coins.")
		sfx("fail", 0.9)
		return false
	coins -= cost
	buoys.append({"pos": at, "home": at, "kind": kind, "cd": 0.2,
		"anchored": 10.0, "tow_cd": 0.0, "invested": cost,
		"flash": 0.0, "aim": 0.0, "ring_t": 0.0,
		"seed": rng.randf() * 10.0})
	sel = buoys.size() - 1
	burst(at, accent2(), 16, 210.0)
	sfx("pop", 1.0)
	buzz(15)
	add_floater(at, "Anchored!", Color(0.75, 1.0, 0.85))
	return true

func tow_cost(dist: float) -> int:
	if dist < 26.0:
		return 0
	return maxi(5, int(ceil(dist / 16.0)))

func try_anchor(i: int) -> void:
	if i < 0 or i >= buoys.size():
		return
	var b: Dictionary = buoys[i]
	if float(b["anchored"]) > 6.0:
		show_msg("Anchor is holding fast.")
		sfx("tap", 0.8)
		return
	if coins < ANCHOR_COST:
		show_msg("Not enough coins.")
		sfx("fail", 0.9)
		return
	coins -= ANCHOR_COST
	b["anchored"] = 20.0
	b["home"] = b["pos"]
	reanchored += 1
	burst(b["pos"], accent2(), 14, 190.0)
	sfx("collect", 1.1)
	buzz(15)
	add_floater(b["pos"], "Re-anchored!", Color(0.75, 1.0, 0.85))

func try_sell(i: int) -> void:
	if i < 0 or i >= buoys.size():
		return
	var b: Dictionary = buoys[i]
	var refund: int = int(round(float(int(b["invested"])) * 0.6))
	coins += refund
	burst(b["pos"], accent(), 16, 210.0)
	add_floater(b["pos"], "+%d coins" % refund, Color(1.0, 0.90, 0.60))
	buoys.remove_at(i)
	sel = -1
	sfx("collect", 0.9)

# ---------------------------------------------------------------- waves
func start_wave() -> void:
	if wave_active or finished or wave >= waves_total:
		return
	wave += 1
	wave_active = true
	spawn_queue.clear()
	var count: int = 5 + wave * 2 + mini(level, 5)
	for i in count:
		var kind: int = 0
		var roll: float = rng.randf()
		if wave >= 4 and roll > 0.88:
			kind = 3
		elif wave >= 3 and roll > 0.74:
			kind = 2
		elif wave >= 2 and roll > 0.46:
			kind = 1
		spawn_queue.append(kind)
	spawn_t = 0.3
	show_banner("Wave %d — smugglers inbound!" % wave)
	sfx("select", 0.85)

func spawn_boat(kind: int) -> void:
	var hp_mul: float = (1.0 + float(wave - 1) * 0.22) \
		* (1.0 + float(mini(level - 1, 9)) * 0.03)
	var hp: float = 36.0
	var spd: float = 74.0
	if kind == 1:
		hp = 88.0
		spd = 56.0
	elif kind == 2:
		hp = 270.0
		spd = 38.0
	elif kind == 3:
		hp = 25.0
		spd = 110.0
	hp *= hp_mul
	var lane: float = rng.randf_range(198.0, 620.0)
	boats.append({"pos": Vector2(-46.0, lane), "hp": hp, "maxhp": hp,
		"spd": spd * rng.randf_range(0.92, 1.08), "kind": kind,
		"slow_t": 0.0, "seed": rng.randf() * 10.0, "flash": 0.0,
		"lane": lane})

# ---------------------------------------------------------------- input
func _press_impl(pos: Vector2) -> void:
	if finished:
		return
	if start_rect().has_point(pos):
		if not wave_active:
			start_wave()
		return
	if speed_rect().has_point(pos):
		speed_mult = 2 if speed_mult == 1 else 1
		sfx("tap", 1.2)
		return
	if sel >= 0 and sel < buoys.size():
		if anchor_rect().has_point(pos):
			try_anchor(sel)
			return
		if sell_rect().has_point(pos):
			try_sell(sel)
			return
	for i in 3:
		if card_rect(i).has_point(pos):
			build_kind = -1 if build_kind == i else i
			sfx("tap")
			return
	if pos.x >= panel_x():
		return
	if build_kind >= 0:
		try_place(build_kind, pos)
		return
	var hit: int = buoy_at(pos)
	if hit >= 0:
		sel = hit
		var b: Dictionary = buoys[hit]
		if float(b["tow_cd"]) <= 0.0:
			towing = true
			tow_from = b["pos"]
			tow_pos = b["pos"]
		else:
			show_msg("Tow crew resting...")
		sfx("tap")
	else:
		sel = -1

func drag(pos: Vector2, _rel: Vector2) -> void:
	if towing:
		tow_pos = clamp_water(pos)

func _release_impl(pos: Vector2) -> void:
	if not towing:
		return
	towing = false
	if sel < 0 or sel >= buoys.size():
		return
	tow_pos = clamp_water(pos)
	var dist: float = tow_from.distance_to(tow_pos)
	var cost: int = tow_cost(dist)
	if cost == 0:
		return # a tap: just selected
	if coins < cost:
		show_msg("Tow costs %d coins!" % cost)
		sfx("fail", 0.9)
		buzz(18)
		return
	coins -= cost
	var b: Dictionary = buoys[sel]
	b["pos"] = tow_pos
	b["home"] = tow_pos
	b["anchored"] = 18.0
	b["tow_cd"] = 5.0
	reanchored += 1
	burst(tow_pos, accent2(), 18, 230.0)
	sfx("collect", 1.05)
	buzz(20)
	add_floater(tow_pos, "Towed! -%d" % cost, Color(0.75, 1.0, 0.85))

# ---------------------------------------------------------------- tick
func tick_game(delta: float) -> void:
	if finished:
		return
	var clamped: float = minf(delta, 0.05)
	var steps: int = maxi(1, int(ceil(clamped / (1.0 / 60.0)))) \
		* speed_mult
	var dt: float = clamped * float(speed_mult) / float(steps)
	for s in steps:
		step_sim(dt)
		if finished:
			return

func step_sim(dt: float) -> void:
	t_run += dt
	banner_t = maxf(0.0, banner_t - dt)
	msg_t = maxf(0.0, msg_t - dt)
	# the tide veers: a new heading every so often, turned into
	# slowly so the drift direction is always readable
	tide_t -= dt
	if tide_t <= 0.0:
		tide_t = rng.randf_range(11.0, 16.0)
		tide_target = tide_angle + rng.randf_range(-2.4, 2.4)
		show_msg("The tide is turning...")
	var turn: float = clampf(angle_difference(tide_angle, tide_target),
		-0.16 * dt, 0.16 * dt)
	tide_angle += turn
	if wave_active and not spawn_queue.is_empty():
		spawn_t -= dt
		if spawn_t <= 0.0:
			spawn_boat(int(spawn_queue.pop_front()))
			spawn_t = clampf(1.0 - float(wave) * 0.045, 0.52, 1.0)
	# buoys drift with the tide unless their anchor holds
	var drift: Vector2 = tide_dir() * tide_strength()
	for b_v in buoys:
		var b: Dictionary = b_v
		b["flash"] = maxf(0.0, float(b["flash"]) - dt)
		b["ring_t"] = maxf(0.0, float(b["ring_t"]) - dt)
		b["tow_cd"] = maxf(0.0, float(b["tow_cd"]) - dt)
		b["anchored"] = maxf(0.0, float(b["anchored"]) - dt)
		b["cd"] = float(b["cd"]) - dt
		if float(b["anchored"]) <= 0.0 and not (towing and sel >= 0 \
				and buoys[sel] == b):
			var p: Vector2 = b["pos"]
			p += drift * float(BUOY_DRIFT[int(b["kind"])]) * dt
			b["pos"] = clamp_water(p)
	# buoys engage: lantern/cannon fire shells, bell tolls slow
	for b_v in buoys:
		var b: Dictionary = b_v
		var kind: int = int(b["kind"])
		var range_px: float = float(BUOY_RANGE[kind])
		var bpos: Vector2 = b["pos"]
		if kind == 2:
			var tolled: bool = false
			for boat_v in boats:
				var boat: Dictionary = boat_v
				if bpos.distance_to(boat["pos"]) <= range_px:
					boat["slow_t"] = maxf(float(boat["slow_t"]), 0.35)
					tolled = true
			if tolled and float(b["cd"]) <= 0.0:
				b["cd"] = 0.85
				b["ring_t"] = 0.6
				sfx("bounce", 0.55)
				for boat_v2 in boats:
					var boat2: Dictionary = boat_v2
					if bpos.distance_to(boat2["pos"]) <= range_px:
						boat2["hp"] = float(boat2["hp"]) - 4.0
						boat2["flash"] = 0.08
			continue
		if float(b["cd"]) > 0.0:
			continue
		var target: Dictionary = {}
		var best_x: float = -1.0e9
		for boat_v in boats:
			var boat: Dictionary = boat_v
			var bp: Vector2 = boat["pos"]
			if bpos.distance_to(bp) <= range_px and bp.x > best_x:
				best_x = bp.x
				target = boat
		if target.is_empty():
			continue
		b["aim"] = (target["pos"] as Vector2 - bpos).angle()
		b["flash"] = 0.10
		if kind == 0:
			b["cd"] = 0.55
			shells.append({"pos": bpos + Vector2(0, -26),
				"target": target, "dmg": 11.0, "splash": 0.0,
				"kind": 0})
			sfx("shoot", 1.25)
		else:
			b["cd"] = 1.55
			shells.append({"pos": bpos + Vector2(0, -30),
				"target": target, "dmg": 38.0, "splash": 58.0,
				"kind": 1})
			sfx("shoot", 0.65)
			buzz(8)
	# shells home in and burst
	var si: int = shells.size() - 1
	while si >= 0:
		var sh: Dictionary = shells[si]
		var tgt: Dictionary = sh["target"]
		if not boats.has(tgt) or float(tgt["hp"]) <= 0.0:
			shells.remove_at(si)
			si -= 1
			continue
		var tp: Vector2 = tgt["pos"]
		var sp: Vector2 = sh["pos"]
		var step: float = 520.0 * dt
		if sp.distance_to(tp) <= step + 12.0:
			var splash: float = float(sh["splash"])
			for boat_v in boats:
				var boat: Dictionary = boat_v
				var d: float = tp.distance_to(boat["pos"])
				if boat == tgt or (splash > 0.0 and d <= splash):
					boat["hp"] = float(boat["hp"]) \
						- float(sh["dmg"]) * (1.0 if boat == tgt else 0.55)
					boat["flash"] = 0.10
			burst(tp, accent() if int(sh["kind"]) == 1
				else Color(1.0, 0.92, 0.60),
				16 if splash > 0.0 else 8, 260.0 if splash > 0.0 else 180.0)
			if splash > 0.0:
				do_shake(3.0)
				sfx("hit", 0.6)
			shells.remove_at(si)
		else:
			sh["pos"] = sp + (tp - sp).normalized() * step
		si -= 1
	# sink the dead, pay bounties
	var dead: Array = []
	for boat_v in boats:
		if float(boat_v["hp"]) <= 0.0:
			dead.append(boat_v)
	for boat_d in dead:
		sink_boat(boat_d)
	# boats sail for the quay, slowed by bells, wobbling on swell
	var i: int = boats.size() - 1
	while i >= 0:
		var boat: Dictionary = boats[i]
		boat["flash"] = maxf(0.0, float(boat["flash"]) - dt)
		boat["slow_t"] = maxf(0.0, float(boat["slow_t"]) - dt)
		var p: Vector2 = boat["pos"]
		var spd: float = float(boat["spd"])
		if float(boat["slow_t"]) > 0.0:
			spd *= 0.52
		p.x += spd * dt
		var lane: float = float(boat["lane"])
		p.y = move_toward(p.y, lane + sin(t_run * 1.7
			+ float(boat["seed"])) * 14.0, 26.0 * dt)
		boat["pos"] = p
		if p.x >= DOCK_X - 6.0:
			boats.remove_at(i)
			leak_boat(boat)
			if finished:
				return
		i -= 1
	# floaters rise and fade
	var fi: int = floaters.size() - 1
	while fi >= 0:
		var f: Dictionary = floaters[fi]
		f["t"] = float(f["t"]) + dt
		if float(f["t"]) > 1.15:
			floaters.remove_at(fi)
		fi -= 1
	# wave cleared?
	if wave_active and spawn_queue.is_empty() and boats.is_empty() \
			and not finished:
		wave_active = false
		var bonus: int = 26 + wave * 5
		coins += bonus
		add_score(100 + wave * 20,
			Vector2(480, 300 + float(floater_slot % 3) * 62), accent2())
		floater_slot += 1
		if wave >= waves_total:
			finish(true, "Every wave turned back and the quay stands safe. %d boats sunk, %d re-anchors against the tide, %d hull to spare."
				% [sunk, reanchored, hull])
		else:
			show_banner("Wave %d clear! +%d coins" % [wave, bonus])
			_round_save()
			sfx("success")

func sink_boat(boat: Dictionary) -> void:
	if not boats.has(boat):
		return
	boats.erase(boat)
	sunk += 1
	var kind: int = int(boat["kind"])
	var bounty: int = [9, 14, 27, 12][kind]
	coins += bounty
	var p: Vector2 = boat["pos"]
	burst(p, Color(0.55, 0.85, 1.0), 22, 300.0)
	burst(p, accent(), 12, 220.0)
	add_score(25 + kind * 18, Vector2(clampf(p.x, 170.0, 800.0),
		clampf(p.y - 62.0, 176.0, 640.0)), Color(1.0, 0.94, 0.70))
	add_floater(p, "+%d coins" % bounty, Color(1.0, 0.90, 0.60))
	sfx("collect", 1.0)
	buzz(18)

func leak_boat(boat: Dictionary) -> void:
	leaks += 1
	var dmg: int = 2 if int(boat["kind"]) == 2 else 1
	hull -= dmg
	do_shake(9.0)
	buzz(70)
	sfx("fail", 0.8)
	burst(Vector2(DOCK_X, (boat["pos"] as Vector2).y),
		Color(1.0, 0.55, 0.40), 26, 320.0)
	show_banner("A boat reached the quay! -%d hull" % dmg)
	if hull <= 0:
		finish(false, "The smugglers overran the quay on wave %d of %d. You sank %d boats — re-anchor the line before the tide drags it apart."
			% [wave, waves_total, sunk])

func finish(win: bool, msg: String) -> void:
	if finished:
		return
	finished = true
	_round_finish()
	if win:
		add_score(hull * 60 + coins * 2, Vector2(480, 300), accent())
	game_over(win, msg)

func hud_text() -> String:
	return "Lv%d Wave %d/%d ♥%d" % [level, maxi(wave, 1), waves_total,
		maxi(hull, 0)]

func ellipse_pts(centre: Vector2, rx: float, ry: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in 28:
		var a := float(i) / 28.0 * TAU
		pts.append(centre + Vector2(cos(a) * rx, sin(a) * ry))
	return pts

func draw_water(c: Control) -> void:
	rrect(c, WATER, 26, Color(0.05, 0.30, 0.46),
		Color(0.35, 0.75, 0.90, 0.55), 3)
	# depth bands
	for i in 4:
		var by: float = WATER.position.y + 74.0 + float(i) * 148.0
		c.draw_line(Vector2(WATER.position.x + 18, by),
			Vector2(DOCK_X - 8, by), Color(1, 1, 1, 0.05), 26.0, true)
	# swell arcs drifting on the surface
	for i in 46:
		var hx: float = hash01(float(i) * 3.7)
		var hy: float = hash01(float(i) * 9.1)
		var wx: float = WATER.position.x + 30.0 \
			+ fmod(hx * 900.0 + t_run * 13.0, 830.0)
		var wy: float = WATER.position.y + 34.0 + hy * 524.0
		var wr: float = 13.0 + hash01(float(i) * 5.3) * 17.0
		c.draw_arc(Vector2(wx, wy), wr, PI * 1.08, PI * 1.72, 14,
			Color(0.75, 0.93, 1.0, 0.30), 3.5, true)
	# tide chevrons streaming with the current — the drift made
	# visible, so the player can read where buoys are heading
	var dir: Vector2 = tide_dir()
	var perp := Vector2(-dir.y, dir.x)
	for i in 26:
		var along: float = fmod(hash01(float(i) * 7.9) * 1100.0
			+ t_run * tide_strength() * 3.2, 1100.0) - 90.0
		var across: float = hash01(float(i) * 4.3) * 560.0
		var base: Vector2 = Vector2(WATER.position.x, WATER.position.y) \
			+ dir * along + perp * across
		if not WATER.grow(-16).has_point(base) or base.x > DOCK_X - 26.0:
			continue
		var tip: Vector2 = base + dir * 17.0
		c.draw_line(base + perp * 9.0, tip,
			Color(0.65, 0.95, 1.0, 0.42), 4.0, true)
		c.draw_line(base - perp * 9.0, tip,
			Color(0.65, 0.95, 1.0, 0.42), 4.0, true)
	# channel markers down the middle of the harbour
	for i in 5:
		var mp := Vector2(150.0 + float(i) * 165.0, 400.0
			+ sin(t_run * 1.8 + float(i) * 1.7) * 5.0)
		c.draw_circle(mp, 7.0, Color(0.95, 0.45, 0.35))
		c.draw_circle(mp + Vector2(0, -9), 4.0, Color(1, 1, 1, 0.85))
	draw_dock(c)

func draw_dock(c: Control) -> void:
	# the quay the smugglers are making for
	var quay := Rect2(DOCK_X, WATER.position.y, 64, WATER.size.y)
	rrect(c, quay, 14, Color(0.42, 0.34, 0.26),
		Color(1, 1, 1, 0.30), 2)
	for i in 12:
		var py: float = WATER.position.y + 24.0 + float(i) * 49.0
		c.draw_line(Vector2(DOCK_X + 6, py), Vector2(DOCK_X + 58, py),
			Color(0.30, 0.23, 0.17), 4.0, true)
	# mooring bollards and rope coils
	for i in 4:
		var bp := Vector2(DOCK_X + 16, 190.0 + float(i) * 140.0)
		c.draw_circle(bp, 9.0, Color(0.20, 0.20, 0.24))
		c.draw_arc(bp + Vector2(30, 6), 12.0, 0, TAU, 20,
			Color(0.85, 0.72, 0.48), 4.0, true)
	# crates and barrels stacked on the quay
	for i in 3:
		var cp := Vector2(DOCK_X + 32, 268.0 + float(i) * 168.0)
		rrect(c, Rect2(cp - Vector2(21, 21), Vector2(42, 42)), 6,
			Color(0.62, 0.45, 0.27), Color(0.40, 0.28, 0.16), 3)
		c.draw_line(cp - Vector2(21, 21), cp + Vector2(21, 21),
			Color(0.40, 0.28, 0.16), 3.5, true)
		c.draw_line(cp + Vector2(-21, 21), cp + Vector2(21, -21),
			Color(0.40, 0.28, 0.16), 3.5, true)
		c.draw_circle(cp + Vector2(0, 52), 15.0, Color(0.50, 0.34, 0.20))
		c.draw_arc(cp + Vector2(0, 52), 15.0, 0, TAU, 22,
			Color(0.32, 0.21, 0.12), 3.5, true)
	# little lighthouse at the quay head, beam sweeping the water
	var lh := Vector2(DOCK_X + 32, 150)
	var beam_a: float = PI + sin(t_run * 0.55) * 0.55
	var beam := PackedVector2Array([lh + Vector2(0, -34),
		lh + Vector2(cos(beam_a - 0.13), sin(beam_a - 0.13)) * 330.0
			+ Vector2(0, -34),
		lh + Vector2(cos(beam_a + 0.13), sin(beam_a + 0.13)) * 330.0
			+ Vector2(0, -34)])
	c.draw_polygon(beam, PackedColorArray([Color(1.0, 0.94, 0.62, 0.13)]))
	for i in 3:
		var seg_y: float = lh.y - float(i) * 22.0
		rrect(c, Rect2(lh.x - 15 + float(i) * 2.0, seg_y - 22,
			30 - float(i) * 4.0, 22), 4,
			Color(0.92, 0.35, 0.32) if i % 2 == 0 else Color(0.96, 0.94, 0.90))
	c.draw_circle(lh + Vector2(0, -72), 11.0, Color(1.0, 0.90, 0.50))
	c.draw_arc(lh + Vector2(0, -72), 14.0, PI, TAU, 16,
		Color(0.25, 0.25, 0.30), 6.0, true)
	dtext(c, "QUAY", Vector2(DOCK_X + 32, 668), 19,
		Color(1, 1, 1, 0.85))

func draw_buoy(c: Control, b: Dictionary, ghost: bool = false) -> void:
	var kind: int = int(b["kind"])
	var pos: Vector2 = tow_pos if ghost else b["pos"]
	var bob: float = sin(t_run * 2.3 + float(b["seed"])) * 3.5
	var ctr: Vector2 = pos + Vector2(0, bob)
	var alpha: float = 0.55 if ghost else 1.0
	# drift wake streaming behind an unanchored buoy
	if float(b["anchored"]) <= 0.0 and not ghost \
			and not bool(b.get("icon", false)):
		var back: Vector2 = -tide_dir()
		for i in 3:
			var wp: Vector2 = pos + back * (30.0 + float(i) * 22.0) \
				+ Vector2(0, 16)
			c.draw_arc(wp, 13.0 + float(i) * 6.0, PI * 1.1, PI * 1.9,
				14, Color(0.80, 0.95, 1.0, 0.40 - float(i) * 0.11), 3.5, true)
	# foam ring and hull float
	c.draw_arc(pos + Vector2(0, 15), 34.0, 0, TAU, 30,
		Color(0.85, 0.97, 1.0, 0.45 * alpha), 4.0, true)
	var hull_col: Color = [Color(0.92, 0.45, 0.28),
		Color(0.30, 0.34, 0.42), Color(0.85, 0.66, 0.25)][kind]
	hull_col.a = alpha
	c.draw_polygon(ellipse_pts(ctr + Vector2(0, 12), 34.0, 15.0),
		PackedColorArray([hull_col.darkened(0.25)]))
	c.draw_polygon(ellipse_pts(ctr + Vector2(0, 7), 34.0, 15.0),
		PackedColorArray([hull_col]))
	c.draw_polygon(ellipse_pts(ctr + Vector2(0, 3), 25.0, 10.0),
		PackedColorArray([hull_col.lightened(0.22)]))
	# mast
	c.draw_line(ctr + Vector2(0, 4), ctr + Vector2(0, -34),
		Color(0.35, 0.26, 0.18, alpha), 7.0, true)
	if kind == 0:
		# lantern: glowing lamp in a cage
		var flick: float = 0.85 + sin(t_run * 9.0
			+ float(b["seed"]) * 7.0) * 0.15
		c.draw_circle(ctr + Vector2(0, -46), 30.0,
			Color(1.0, 0.82, 0.40, 0.22 * flick * alpha))
		rrect(c, Rect2(ctr + Vector2(-14, -62), Vector2(28, 32)), 7,
			Color(0.22, 0.24, 0.30, alpha),
			Color(1, 1, 1, 0.5 * alpha), 2)
		c.draw_circle(ctr + Vector2(0, -46), 10.0,
			Color(1.0, 0.88, 0.45, alpha))
		c.draw_circle(ctr + Vector2(0, -46), 5.0,
			Color(1.0, 0.98, 0.85, alpha))
		var roof := PackedVector2Array([ctr + Vector2(-19, -62),
			ctr + Vector2(19, -62), ctr + Vector2(0, -78)])
		c.draw_polygon(roof, PackedColorArray(
			[Color(0.92, 0.45, 0.28, alpha)]))
	elif kind == 1:
		# cannon: armoured turret, barrel tracking its target
		var aim: float = float(b["aim"])
		var muzzle: Vector2 = ctr + Vector2(cos(aim), sin(aim)) * 44.0 \
			+ Vector2(0, -26)
		c.draw_line(ctr + Vector2(0, -26), muzzle,
			Color(0.16, 0.18, 0.24, alpha), 13.0, true)
		c.draw_circle(muzzle, 8.0, Color(0.10, 0.11, 0.15, alpha))
		if float(b["flash"]) > 0.0 and not ghost:
			c.draw_polygon(star_points(muzzle, 22.0, 9.0, aim),
				PackedColorArray([Color(1.0, 0.80, 0.35, 0.9)]))
		c.draw_circle(ctr + Vector2(0, -24), 23.0,
			Color(0.38, 0.43, 0.52, alpha))
		c.draw_arc(ctr + Vector2(0, -24), 23.0, PI * 1.05, PI * 1.6,
			16, Color(1, 1, 1, 0.55 * alpha), 5.0, true)
		c.draw_circle(ctr + Vector2(0, -24), 9.0,
			Color(0.92, 0.45, 0.28, alpha))
	else:
		# bell: brass bell swinging in its frame, toll rings
		if float(b["ring_t"]) > 0.0 and not ghost:
			var rf: float = 1.0 - float(b["ring_t"]) / 0.6
			c.draw_arc(ctr + Vector2(0, -40), 26.0 + rf * 120.0,
				0, TAU, 40, Color(1.0, 0.88, 0.50,
				(1.0 - rf) * 0.55), 4.0, true)
		c.draw_line(ctr + Vector2(-20, 2), ctr + Vector2(-14, -58),
			Color(0.35, 0.26, 0.18, alpha), 6.0, true)
		c.draw_line(ctr + Vector2(20, 2), ctr + Vector2(14, -58),
			Color(0.35, 0.26, 0.18, alpha), 6.0, true)
		c.draw_line(ctr + Vector2(-18, -58), ctr + Vector2(18, -58),
			Color(0.35, 0.26, 0.18, alpha), 7.0, true)
		var swing: float = sin(t_run * 3.4 + float(b["seed"])) * 0.30
		var bell_c: Vector2 = ctr + Vector2(sin(swing) * 26.0, -34)
		var bell := PackedVector2Array([
			bell_c + Vector2(-7, -18), bell_c + Vector2(7, -18),
			bell_c + Vector2(17, 12), bell_c + Vector2(-17, 12)])
		c.draw_polygon(bell, PackedColorArray(
			[Color(0.95, 0.74, 0.28, alpha)]))
		rrect(c, Rect2(bell_c + Vector2(-19, 10), Vector2(38, 9)), 4,
			Color(0.80, 0.58, 0.18, alpha))
		c.draw_circle(bell_c + Vector2(0, 24), 6.0,
			Color(0.55, 0.38, 0.12, alpha))
	# anchor badge + holding timer arc
	if float(b["anchored"]) > 0.0 and not ghost \
			and not bool(b.get("icon", false)):
		var frac: float = clampf(float(b["anchored"]) / 16.0, 0.0, 1.0)
		c.draw_arc(pos + Vector2(0, 15), 41.0, -PI / 2.0,
			-PI / 2.0 + frac * TAU, 36, Color(0.45, 1.0, 0.70, 0.85), 4.5, true)
		var ap: Vector2 = pos + Vector2(30, -34)
		c.draw_circle(ap, 13.0, Color(0.10, 0.35, 0.28, 0.92))
		c.draw_line(ap + Vector2(0, -7), ap + Vector2(0, 7),
			Color(1, 1, 1), 3.5, true)
		c.draw_arc(ap + Vector2(0, 2), 7.0, PI * 0.05, PI * 0.95, 12,
			Color(1, 1, 1), 3.5, true)
		c.draw_line(ap + Vector2(-5, -4), ap + Vector2(5, -4),
			Color(1, 1, 1), 3.5, true)
	elif not ghost and not bool(b.get("icon", false)):
		# drifting warning: small chevron in the drift direction
		var dir: Vector2 = tide_dir()
		var perp := Vector2(-dir.y, dir.x)
		var wp2: Vector2 = pos + Vector2(0, -52) \
			+ dir * sin(t_run * 5.0) * 4.0
		c.draw_line(wp2 + perp * 9.0 - dir * 8.0, wp2 + dir * 10.0,
			Color(1.0, 0.72, 0.40, 0.95), 5.0, true)
		c.draw_line(wp2 - perp * 9.0 - dir * 8.0, wp2 + dir * 10.0,
			Color(1.0, 0.72, 0.40, 0.95), 5.0, true)

func draw_boat(c: Control, boat: Dictionary) -> void:
	var kind: int = int(boat["kind"])
	var pos: Vector2 = boat["pos"]
	var bob: float = sin(t_run * 2.6 + float(boat["seed"]) * 3.0) * 3.0
	var ctr: Vector2 = pos + Vector2(0, bob)
	var sc: float = [0.85, 1.0, 1.3, 0.72][kind]
	# wake streaming behind
	for i in 3:
		var wp: Vector2 = pos + Vector2(-44.0 * sc - float(i) * 24.0, 15)
		c.draw_arc(wp, (13.0 + float(i) * 7.0) * sc, PI * 1.05,
			PI * 1.95, 14, Color(0.85, 0.96, 1.0, 0.42 - float(i) * 0.12),
			3.5, true)
	var hull_col: Color = [Color(0.55, 0.38, 0.24),
		Color(0.32, 0.36, 0.48), Color(0.40, 0.30, 0.34),
		Color(0.25, 0.55, 0.50)][kind]
	if float(boat["flash"]) > 0.0:
		hull_col = hull_col.lightened(0.45)
	# hull with a pointed bow to the right
	var hull := PackedVector2Array([
		ctr + Vector2(-42, -8) * sc, ctr + Vector2(30, -10) * sc,
		ctr + Vector2(50, 2) * sc, ctr + Vector2(28, 16) * sc,
		ctr + Vector2(-30, 16) * sc, ctr + Vector2(-44, 4) * sc])
	c.draw_polygon(hull, PackedColorArray([hull_col]))
	c.draw_line(ctr + Vector2(-42, -8) * sc, ctr + Vector2(34, -10) * sc,
		hull_col.lightened(0.35), 5.0 * sc, true)
	if kind == 0 or kind == 3:
		# mast and patched sail
		c.draw_line(ctr + Vector2(-2, -8) * sc, ctr + Vector2(-2, -58) * sc,
			Color(0.35, 0.26, 0.18), 5.0 * sc, true)
		var sail := PackedVector2Array([
			ctr + Vector2(0, -56) * sc, ctr + Vector2(0, -14) * sc,
			ctr + Vector2(30, -16) * sc])
		c.draw_polygon(sail, PackedColorArray(
			[Color(0.96, 0.92, 0.82) if kind == 0
			else Color(0.65, 0.92, 0.85)]))
		var sail2 := PackedVector2Array([
			ctr + Vector2(-5, -52) * sc, ctr + Vector2(-5, -14) * sc,
			ctr + Vector2(-28, -16) * sc])
		c.draw_polygon(sail2, PackedColorArray([Color(0.88, 0.82, 0.70)]))
		c.draw_circle(ctr + Vector2(11, -30) * sc, 6.0 * sc,
			Color(0.85, 0.55, 0.35, 0.8))
	else:
		# cabin, funnel smoke and smuggled cargo
		rrect(c, Rect2(ctr + Vector2(-30, -34) * sc,
			Vector2(36, 26) * sc), int(6.0 * sc),
			Color(0.88, 0.84, 0.76), Color(0, 0, 0, 0.25), 2)
		rrect(c, Rect2(ctr + Vector2(-24, -28) * sc,
			Vector2(11, 11) * sc), 3, Color(0.25, 0.45, 0.65))
		rrect(c, Rect2(ctr + Vector2(-8, -28) * sc,
			Vector2(11, 11) * sc), 3, Color(0.25, 0.45, 0.65))
		c.draw_line(ctr + Vector2(-34, -12) * sc,
			ctr + Vector2(-34, -42) * sc, Color(0.22, 0.22, 0.26),
			9.0 * sc, true)
		for i in 3:
			var f: float = fmod(t_run * 0.8 + float(i) * 0.33
				+ float(boat["seed"]), 1.0)
			c.draw_circle(ctr + Vector2(-34.0 * sc - f * 34.0,
				-46.0 * sc - f * 30.0), (5.0 + f * 9.0) * sc,
				Color(0.85, 0.86, 0.90, (1.0 - f) * 0.5))
		for i in 3:
			var cp: Vector2 = ctr + Vector2(
				(12.0 + float(i % 2) * 17.0) * sc,
				(-24.0 + float(i / 2) * 15.0) * sc)
			rrect(c, Rect2(cp - Vector2(8, 8) * sc, Vector2(16, 16) * sc),
				3, Color(0.62, 0.45, 0.27), Color(0.40, 0.28, 0.16), 2)
	if float(boat["slow_t"]) > 0.0:
		# bell-slowed: pale ring and a tiny bell mark
		c.draw_arc(ctr + Vector2(0, -14) * sc, 40.0 * sc, 0, TAU, 32,
			Color(1.0, 0.88, 0.50, 0.55), 3.5, true)
		dtext(c, "♪", ctr + Vector2(0, -72) * sc, int(26.0 * sc),
			Color(1.0, 0.90, 0.55))
	# health bar
	var frac: float = clampf(float(boat["hp"]) / float(boat["maxhp"]),
		0.0, 1.0)
	var bar := Rect2(ctr + Vector2(-34, -84) * sc, Vector2(68, 9) * sc)
	rrect(c, bar, 4, Color(0, 0, 0, 0.55))
	if frac > 0.0:
		rrect(c, Rect2(bar.position, Vector2(bar.size.x * frac,
			bar.size.y)), 4,
			Color(0.45, 0.95, 0.55) if frac > 0.4
			else Color(0.98, 0.45, 0.40))

func draw_game(c: Control) -> void:
	draw_water(c)
	# selected / towing range ring and tow line
	if sel >= 0 and sel < buoys.size():
		var b: Dictionary = buoys[sel]
		var centre: Vector2 = tow_pos if towing else b["pos"]
		c.draw_arc(centre, float(BUOY_RANGE[int(b["kind"])]), 0, TAU, 56,
			Color(1, 1, 1, 0.40), 3.0, true)
		c.draw_circle(centre, float(BUOY_RANGE[int(b["kind"])]),
			Color(1, 1, 1, 0.05))
		if towing:
			c.draw_line(b["pos"], tow_pos, Color(1.0, 0.90, 0.55, 0.85),
				4.0, true)
			var cost: int = tow_cost(tow_from.distance_to(tow_pos))
			dtext(c, "Tow %d" % cost if cost > 0 else "Drop anchor here",
				Vector2(clampf(tow_pos.x, 170.0, 800.0),
					clampf(tow_pos.y - 96.0, 176.0, 640.0)), 27,
				Color(1.0, 0.92, 0.60) if coins >= cost
				else Color(1.0, 0.55, 0.48))
	for boat_v in boats:
		draw_boat(c, boat_v)
	for b_v in buoys:
		var b: Dictionary = b_v
		if towing and sel >= 0 and buoys[sel] == b:
			draw_buoy(c, b, true)
		else:
			draw_buoy(c, b)
	# shells in flight
	for sh_v in shells:
		var sh: Dictionary = sh_v
		var sp: Vector2 = sh["pos"]
		if int(sh["kind"]) == 1:
			c.draw_circle(sp, 9.0, Color(0.16, 0.17, 0.22))
			c.draw_circle(sp + Vector2(-3, -3), 3.5, Color(1, 1, 1, 0.7))
		else:
			c.draw_circle(sp, 6.0, Color(1.0, 0.90, 0.50))
			c.draw_circle(sp, 11.0, Color(1.0, 0.85, 0.40, 0.30))
	# floaters
	for f_v in floaters:
		var f: Dictionary = f_v
		var col: Color = f["col"]
		col.a = clampf(1.2 - float(f["t"]), 0.0, 1.0)
		dtext(c, str(f["text"]),
			(f["p"] as Vector2) + Vector2(0, -float(f["t"]) * 46.0),
			27, col)
	if banner_t > 0.0:
		rrect(c, Rect2(240, 118, 560, 58), 20, Color(0, 0, 0, 0.55))
		dtext(c, banner_text, Vector2(520, 148), 29, Color(1, 1, 1))
	draw_panel(c)

func tide_compass() -> String:
	var names: Array = ["east", "south-east", "south", "south-west",
		"west", "north-west", "north", "north-east"]
	var idx: int = int(round(tide_angle / (PI / 4.0))) % 8
	if idx < 0:
		idx += 8
	return str(names[idx])

func draw_panel(c: Control) -> void:
	var px: float = panel_x()
	rrect(c, Rect2(px, 104.0, W() - px - 16.0, H() - 120.0), 24,
		panel_col(), Color(1, 1, 1, 0.22), 2)
	var mid: float = px + 146.0
	dtext(c, "Coins %d" % coins, Vector2(mid, 130), 31, accent())
	dtext(c, "Sunk %d   Quay ♥ %d" % [sunk, maxi(hull, 0)],
		Vector2(mid, 162), 23, Color(0.92, 0.94, 0.96))
	# tide arrow: direction and strength of the drift
	var arrow_c := Vector2(px + 52, 190)
	c.draw_circle(arrow_c, 17.0, Color(0.08, 0.32, 0.48))
	var dir: Vector2 = tide_dir()
	var perp := Vector2(-dir.y, dir.x)
	c.draw_line(arrow_c - dir * 11.0, arrow_c + dir * 12.0,
		Color(0.65, 0.95, 1.0), 4.5, true)
	c.draw_line(arrow_c + dir * 12.0,
		arrow_c + dir * 3.0 + perp * 7.0, Color(0.65, 0.95, 1.0), 4.5, true)
	c.draw_line(arrow_c + dir * 12.0,
		arrow_c + dir * 3.0 - perp * 7.0, Color(0.65, 0.95, 1.0), 4.5, true)
	dtext(c, "Tide: %s" % tide_compass(),
		Vector2(px + 190, 190), 21, accent2())
	var descs: Array = ["Fast, short range",
		"Long-range splash", "Slows nearby boats"]
	for i in 3:
		var rect: Rect2 = card_rect(i)
		var cost: int = int(BUOY_COST[i])
		var afford: bool = coins >= cost
		var card_col: Color = Color(0.07, 0.26, 0.40)
		if build_kind == i:
			card_col = Color(0.10, 0.42, 0.55)
		rrect(c, rect, 18, card_col,
			Color(1.0, 0.90, 0.35) if build_kind == i
			else Color(1, 1, 1, 0.30),
			4 if build_kind == i else 2)
		var icon_b: Dictionary = {"pos": rect.position + Vector2(46, 44),
			"kind": i, "anchored": 0.0, "seed": 1.0, "aim": -0.5,
			"flash": 0.0, "ring_t": 0.0, "icon": true}
		draw_buoy(c, icon_b)
		var name_col: Color = Color(1, 1, 1) if afford \
			else Color(1, 1, 1, 0.45)
		dtext(c, str(BUOY_NAMES[i]), rect.position + Vector2(172, 22),
			23, name_col)
		dtext(c, str(descs[i]), rect.position + Vector2(172, 45), 17,
			Color(1, 1, 1, 0.92))
		dtext(c, "%d coins" % cost, rect.position + Vector2(172, 64),
			20, accent() if afford else Color(1.0, 0.55, 0.5))
	# selected actions / hint line
	if sel >= 0 and sel < buoys.size():
		var b: Dictionary = buoys[sel]
		var a_rect: Rect2 = anchor_rect()
		var holding: bool = float(b["anchored"]) > 6.0
		rrect(c, a_rect, 16,
			Color(0.35, 0.40, 0.45) if holding or coins < ANCHOR_COST
			else Color(0.16, 0.62, 0.40),
			Color(1, 1, 1, 0.35), 2)
		dtext(c, "Anchored" if holding else "Anchor %d" % ANCHOR_COST,
			a_rect.get_center(), 24, Color(1, 1, 1))
		var s_rect: Rect2 = sell_rect()
		rrect(c, s_rect, 16, Color(0.62, 0.34, 0.30),
			Color(1, 1, 1, 0.35), 2)
		dtext(c, "Sell", s_rect.get_center(), 25, Color(1, 1, 1))
		dtext(c, "Drag buoy to tow it back", Vector2(mid, 552 + _panel_oy()), 20,
			Color(1, 1, 1, 0.80))
	else:
		var hint_line: String = "Pick a buoy card"
		if build_kind >= 0:
			hint_line = "Tap water to moor it"
		elif not wave_active and wave < waves_total:
			hint_line = "Moor buoys, start wave"
		dtext(c, hint_line, Vector2(mid, 492 + _panel_oy()), 21,
			Color(1, 1, 1, 0.85))
		dtext(c, "Anchors slip — watch drift", Vector2(mid, 552 + _panel_oy()), 18,
			Color(1, 1, 1, 0.85))
	if msg_t > 0.0:
		dtext(c, msg_text, Vector2(mid, 578 + _panel_oy()), 19,
			Color(1.0, 0.80, 0.62))
	else:
		dtext(c, "Re-anchor before lines break", Vector2(mid, 578 + _panel_oy()), 17,
			Color(1, 1, 1, 0.78))
	var st_rect: Rect2 = start_rect()
	var can_start: bool = not wave_active and wave < waves_total
	rrect(c, st_rect, 18,
		Color(0.16, 0.65, 0.38) if can_start else Color(0.32, 0.38, 0.44),
		Color(1, 1, 1, 0.40), 2)
	var start_text: String = "▶ Wave %d" % (wave + 1)
	if wave_active:
		start_text = "Wave %d…" % wave
	dtext(c, start_text, st_rect.get_center(), 26, Color(1, 1, 1))
	var sp_rect: Rect2 = speed_rect()
	rrect(c, sp_rect, 18, Color(0.20, 0.36, 0.58),
		Color(1, 1, 1, 0.40), 2)
	dtext(c, "%d×" % speed_mult, sp_rect.get_center(), 31, Color(1, 1, 1))

func selftest_step(i: int) -> void:
	if finished:
		return
	# Bot: moor a lantern line across the harbour, run at double
	# speed, then keep the line honest — tow the most-drifted
	# buoy back home, buy a cannon with bounties, start waves.
	if i == 1:
		press(card_rect(0).get_center())
		return
	if i >= 2 and i <= 4:
		var spots: Array = [Vector2(380, 215), Vector2(380, 405),
			Vector2(380, 590)]
		press(spots[i - 2])
		return
	if i == 5:
		press(card_rect(0).get_center())  # deselect build card
		return
	if i == 6:
		press(speed_rect().get_center())
		return
	if i == 7:
		press(start_rect().get_center())
		return
	if i < 16 or i % 10 != 0:
		return
	if build_kind >= 0:
		press(card_rect(build_kind).get_center())
		return
	if not wave_active and wave < waves_total:
		press(start_rect().get_center())
		return
	# tow the buoy that has drifted furthest from its mooring
	var worst: int = -1
	var worst_d: float = 74.0
	for j in buoys.size():
		var b: Dictionary = buoys[j]
		if float(b["tow_cd"]) > 0.0:
			continue
		var d: float = (b["pos"] as Vector2).distance_to(b["home"])
		if d > worst_d:
			worst_d = d
			worst = j
	if worst >= 0 and coins >= tow_cost(worst_d) + 10:
		var wb: Dictionary = buoys[worst]
		press(wb["pos"])
		drag(wb["home"], Vector2.ZERO)
		release(wb["home"])
		return
	# spend bounties: a cannon behind the line, then a bell
	if coins >= 100:
		var extras: Array = [Vector2(575, 310), Vector2(575, 500),
			Vector2(210, 405)]
		for spot_v in extras:
			var spot: Vector2 = spot_v
			var clear: bool = true
			for b_v in buoys:
				if spot.distance_to(b_v["pos"]) < 70.0:
					clear = false
			if clear:
				press(card_rect(1).get_center())
				press(spot)
				press(card_rect(1).get_center())
				return
	if coins >= 70 and buoys.size() < 7:
		var bell_spot := Vector2(520, 405)
		var clear2: bool = true
		for b_v in buoys:
			if bell_spot.distance_to(b_v["pos"]) < 70.0:
				clear2 = false
		if clear2:
			press(card_rect(2).get_center())
			press(bell_spot)
			press(card_rect(2).get_center())
			return
	# otherwise re-anchor whichever buoy is about to slip
	for j in buoys.size():
		var b: Dictionary = buoys[j]
		if float(b["anchored"]) < 2.0 and coins >= ANCHOR_COST + 20:
			sel = j
			press(anchor_rect().get_center())
			return

# Menu motif (extracted verbatim from core draw_menu_art, "harbourbuoy" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	center.y += 26
	# harbour panel: three buoy towers drifting on the
	# tide, a smuggler boat inbound, quay and lighthouse
	var hbd_panel := Rect2(center + Vector2(-196, -152),
		Vector2(392, 304))
	rrect(c, hbd_panel, 30, Color(0.05, 0.30, 0.46))
	# swell arcs on the water
	for hbd_swell in 12:
		var hbd_wx: float = -178.0 \
			+ fmod(float(hbd_swell) * 67.0, 300.0)
		var hbd_wy: float = -128.0 \
			+ fmod(float(hbd_swell) * 53.0, 256.0)
		c.draw_arc(center + Vector2(hbd_wx, hbd_wy),
			16.0 + float(hbd_swell % 3) * 6.0,
			PI * 1.08, PI * 1.72, 14,
			Color(0.75, 0.93, 1.0, 0.32), 3.5, true)
	# tide chevrons streaming right and down
	var hbd_dir := Vector2(0.86, 0.51).normalized()
	var hbd_perp := Vector2(-hbd_dir.y, hbd_dir.x)
	for hbd_chev in 9:
		var hbd_along: float = fmod(float(hbd_chev) * 83.0
			+ time_alive * 34.0, 430.0) - 215.0
		var hbd_across: float = -120.0 \
			+ float(hbd_chev % 4) * 76.0
		var hbd_base: Vector2 = center \
			+ hbd_dir * hbd_along + hbd_perp * hbd_across
		if hbd_base.x > center.x + 118.0 \
				or absf(hbd_base.y - center.y) > 138.0 \
				or hbd_base.x < center.x - 184.0:
			continue
		c.draw_line(hbd_base + hbd_perp * 10.0,
			hbd_base + hbd_dir * 19.0,
			Color(0.65, 0.95, 1.0, 0.45), 4.5, true)
		c.draw_line(hbd_base - hbd_perp * 10.0,
			hbd_base + hbd_dir * 19.0,
			Color(0.65, 0.95, 1.0, 0.45), 4.5, true)
	# the quay down the right edge, crates stacked
	rrect(c, Rect2(center + Vector2(128, -152),
		Vector2(68, 304)), 14, Color(0.42, 0.34, 0.26))
	for hbd_plank in 7:
		var hbd_py: float = -128.0 + float(hbd_plank) * 44.0
		c.draw_line(center + Vector2(134, hbd_py),
			center + Vector2(190, hbd_py),
			Color(0.30, 0.23, 0.17), 4.0, true)
	for hbd_crate in 2:
		var hbd_cp: Vector2 = center + Vector2(162,
			36.0 + float(hbd_crate) * 86.0)
		rrect(c, Rect2(hbd_cp - Vector2(22, 22),
			Vector2(44, 44)), 6, Color(0.62, 0.45, 0.27),
			Color(0.40, 0.28, 0.16), 3)
		c.draw_line(hbd_cp - Vector2(22, 22),
			hbd_cp + Vector2(22, 22),
			Color(0.40, 0.28, 0.16), 3.5, true)
		c.draw_line(hbd_cp + Vector2(-22, 22),
			hbd_cp + Vector2(22, -22),
			Color(0.40, 0.28, 0.16), 3.5, true)
	# lighthouse at the quay head, beam sweeping left
	var hbd_lh: Vector2 = center + Vector2(162, -78)
	var hbd_beam_a: float = PI + sin(time_alive * 0.55) * 0.4
	c.draw_polygon(PackedVector2Array([
		hbd_lh + Vector2(0, -52),
		hbd_lh + Vector2(0, -52) + Vector2(
			cos(hbd_beam_a - 0.14), sin(hbd_beam_a - 0.14))
			* 300.0,
		hbd_lh + Vector2(0, -52) + Vector2(
			cos(hbd_beam_a + 0.14), sin(hbd_beam_a + 0.14))
			* 300.0]),
		PackedColorArray([Color(1.0, 0.94, 0.62, 0.14)]))
	for hbd_seg in 3:
		rrect(c, Rect2(hbd_lh + Vector2(
			-16.0 + float(hbd_seg) * 2.0,
			-24.0 - float(hbd_seg) * 24.0),
			Vector2(32.0 - float(hbd_seg) * 4.0, 24)), 4,
			Color(0.92, 0.35, 0.32) if hbd_seg % 2 == 0
			else Color(0.96, 0.94, 0.90))
	c.draw_circle(hbd_lh + Vector2(0, -84), 12.0,
		Color(1.0, 0.90, 0.50))
	c.draw_arc(hbd_lh + Vector2(0, -84), 15.0, PI, TAU, 16,
		Color(0.25, 0.25, 0.30), 6.0, true)
	# smuggler boat inbound from the left
	var hbd_boat: Vector2 = center + Vector2(-138,
		-88.0 + sin(time_alive * 2.4) * 4.0)
	for hbd_wake in 3:
		c.draw_arc(hbd_boat + Vector2(
			-46.0 - float(hbd_wake) * 24.0, 16),
			13.0 + float(hbd_wake) * 7.0,
			PI * 1.05, PI * 1.95, 14,
			Color(0.85, 0.96, 1.0,
				0.42 - float(hbd_wake) * 0.12), 3.5, true)
	c.draw_polygon(PackedVector2Array([
		hbd_boat + Vector2(-42, -8), hbd_boat + Vector2(30, -10),
		hbd_boat + Vector2(50, 2), hbd_boat + Vector2(28, 16),
		hbd_boat + Vector2(-30, 16), hbd_boat + Vector2(-44, 4)]),
		PackedColorArray([Color(0.32, 0.36, 0.48)]))
	rrect(c, Rect2(hbd_boat + Vector2(-30, -34),
		Vector2(36, 26)), 6, Color(0.88, 0.84, 0.76),
		Color(0, 0, 0, 0.25), 2)
	rrect(c, Rect2(hbd_boat + Vector2(-24, -28),
		Vector2(11, 11)), 3, Color(0.25, 0.45, 0.65))
	rrect(c, Rect2(hbd_boat + Vector2(-8, -28),
		Vector2(11, 11)), 3, Color(0.25, 0.45, 0.65))
	for hbd_cargo in 2:
		rrect(c, Rect2(hbd_boat + Vector2(
			10.0 + float(hbd_cargo) * 17.0, -24),
			Vector2(16, 16)), 3, Color(0.62, 0.45, 0.27),
			Color(0.40, 0.28, 0.16), 2)
	# the three buoy towers, bobbing and drifting:
	# lantern, cannon and bell, each with a foam ring
	var hbd_spots: Array = [Vector2(-96, 66), Vector2(6, -16),
		Vector2(64, 92)]
	var hbd_hulls: Array[Color] = [Color(0.92, 0.45, 0.28),
		Color(0.30, 0.34, 0.42), Color(0.85, 0.66, 0.25)]
	for hbd_kind in 3:
		var hbd_spot: Vector2 = hbd_spots[hbd_kind]
		var hbd_bob: float = sin(time_alive * 2.3
			+ float(hbd_kind) * 2.1) * 4.0
		var hbd_pos: Vector2 = center + hbd_spot
		var hbd_ctr: Vector2 = hbd_pos + Vector2(0, hbd_bob)
		# drift wake behind the hull
		for hbd_dw in 2:
			c.draw_arc(hbd_pos - hbd_dir
				* (34.0 + float(hbd_dw) * 24.0)
				+ Vector2(0, 16),
				13.0 + float(hbd_dw) * 6.0,
				PI * 1.1, PI * 1.9, 14,
				Color(0.80, 0.95, 1.0,
					0.40 - float(hbd_dw) * 0.13), 3.5, true)
		c.draw_arc(hbd_pos + Vector2(0, 16), 36.0, 0, TAU, 30,
			Color(0.85, 0.97, 1.0, 0.45), 4.0, true)
		var hbd_float := PackedVector2Array()
		for hbd_fe in 28:
			var hbd_fa: float = float(hbd_fe) / 28.0 * TAU
			hbd_float.append(hbd_ctr + Vector2(0, 8) + Vector2(
				cos(hbd_fa) * 36.0, sin(hbd_fa) * 16.0))
		c.draw_polygon(hbd_float,
			PackedColorArray([hbd_hulls[hbd_kind]]))
		var hbd_deck := PackedVector2Array()
		for hbd_de in 28:
			var hbd_da: float = float(hbd_de) / 28.0 * TAU
			hbd_deck.append(hbd_ctr + Vector2(0, 3) + Vector2(
				cos(hbd_da) * 26.0, sin(hbd_da) * 11.0))
		c.draw_polygon(hbd_deck, PackedColorArray(
			[hbd_hulls[hbd_kind].lightened(0.22)]))
		c.draw_line(hbd_ctr + Vector2(0, 4),
			hbd_ctr + Vector2(0, -34),
			Color(0.35, 0.26, 0.18), 7.0, true)
		if hbd_kind == 0:
			c.draw_circle(hbd_ctr + Vector2(0, -48), 32.0,
				Color(1.0, 0.82, 0.40, 0.22))
			rrect(c, Rect2(hbd_ctr + Vector2(-15, -64),
				Vector2(30, 34)), 7, Color(0.22, 0.24, 0.30),
				Color(1, 1, 1, 0.5), 2)
			c.draw_circle(hbd_ctr + Vector2(0, -47), 11.0,
				Color(1.0, 0.88, 0.45))
			c.draw_circle(hbd_ctr + Vector2(0, -47), 5.5,
				Color(1.0, 0.98, 0.85))
			c.draw_polygon(PackedVector2Array([
				hbd_ctr + Vector2(-20, -64),
				hbd_ctr + Vector2(20, -64),
				hbd_ctr + Vector2(0, -82)]),
				PackedColorArray([Color(0.92, 0.45, 0.28)]))
		elif hbd_kind == 1:
			var hbd_aim: float = -2.55
			var hbd_muzzle: Vector2 = hbd_ctr \
				+ Vector2(cos(hbd_aim), sin(hbd_aim)) * 46.0 \
				+ Vector2(0, -26)
			c.draw_line(hbd_ctr + Vector2(0, -26), hbd_muzzle,
				Color(0.16, 0.18, 0.24), 13.0, true)
			c.draw_circle(hbd_muzzle, 8.0,
				Color(0.10, 0.11, 0.15))
			c.draw_circle(hbd_ctr + Vector2(0, -24), 24.0,
				Color(0.38, 0.43, 0.52))
			c.draw_arc(hbd_ctr + Vector2(0, -24), 24.0,
				PI * 1.05, PI * 1.6, 16,
				Color(1, 1, 1, 0.55), 5.0, true)
			c.draw_circle(hbd_ctr + Vector2(0, -24), 9.0,
				accent())
		else:
			var hbd_ring: float = fmod(time_alive * 0.8, 1.0)
			c.draw_arc(hbd_ctr + Vector2(0, -42),
				28.0 + hbd_ring * 74.0, 0, TAU, 40,
				Color(1.0, 0.88, 0.50,
					(1.0 - hbd_ring) * 0.5), 4.0, true)
			c.draw_line(hbd_ctr + Vector2(-21, 2),
				hbd_ctr + Vector2(-15, -60),
				Color(0.35, 0.26, 0.18), 6.0, true)
			c.draw_line(hbd_ctr + Vector2(21, 2),
				hbd_ctr + Vector2(15, -60),
				Color(0.35, 0.26, 0.18), 6.0, true)
			c.draw_line(hbd_ctr + Vector2(-19, -60),
				hbd_ctr + Vector2(19, -60),
				Color(0.35, 0.26, 0.18), 7.0, true)
			var hbd_swing: float = sin(time_alive * 3.4) * 0.30
			var hbd_bell: Vector2 = hbd_ctr + Vector2(
				sin(hbd_swing) * 27.0, -35)
			c.draw_polygon(PackedVector2Array([
				hbd_bell + Vector2(-7, -19),
				hbd_bell + Vector2(7, -19),
				hbd_bell + Vector2(18, 13),
				hbd_bell + Vector2(-18, 13)]),
				PackedColorArray([Color(0.95, 0.74, 0.28)]))
			rrect(c, Rect2(hbd_bell + Vector2(-20, 11),
				Vector2(40, 10)), 4, Color(0.80, 0.58, 0.18))
			c.draw_circle(hbd_bell + Vector2(0, 26), 6.5,
				Color(0.55, 0.38, 0.12))
		# anchor badge: this one is holding — for now
		if hbd_kind == 1:
			var hbd_ap: Vector2 = hbd_pos + Vector2(32, -36)
			c.draw_circle(hbd_ap, 14.0, Color(0.10, 0.35, 0.28))
			c.draw_line(hbd_ap + Vector2(0, -7),
				hbd_ap + Vector2(0, 7), Color(1, 1, 1), 3.5, true)
			c.draw_arc(hbd_ap + Vector2(0, 2), 7.0,
				PI * 0.05, PI * 0.95, 12, Color(1, 1, 1), 3.5, true)
			c.draw_line(hbd_ap + Vector2(-5, -4),
				hbd_ap + Vector2(5, -4), Color(1, 1, 1), 3.5, true)
	rrect(c, hbd_panel, 30, Color(0, 0, 0, 0),
		Color(0.22, 0.55, 0.72), 8)
