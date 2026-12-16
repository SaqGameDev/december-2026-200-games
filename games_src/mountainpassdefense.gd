# Mountain Pass Defense — landscape tower defense. Raiders climb
# a switchback pass toward the summit gate. The twist is supply:
# rockfall towers are by far the strongest, but every shot spends
# a boulder from the stockpile, and boulders only arrive by cable
# car from the valley. The car loads over time — dispatch it early
# for a small load sooner, or wait for a full load — and it can be
# upgraded for capacity and speed. Slingers and avalanche horns
# fire for free between deliveries.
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

func press(pos: Vector2) -> void:
	_press_impl(pos)
	_round_save()  # build/upgrade/sell checkpoint (build phase only)

func _panel_oy() -> float:
	# Patch Pass 3 layout: extra height beyond the 720 base (tablet /
	# tall landscape). Cards spread by it, action rows bottom-anchor;
	# at base height this is 0 and the layout is unchanged.
	return maxf(0.0, H() - 720.0)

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
	var bold := _round_int(cf, "boulders", 0, STOCK_CAP)
	var liv := _round_int(cf, "lives", 1, 99)
	var kil := _round_int(cf, "kills", 0, 100000)
	var leak := _round_int(cf, "leaks", 0, 100000)
	var fired := _round_int(cf, "boulders_fired", 0, 100000)
	var deliv := _round_int(cf, "deliveries", 0, 100000)
	var cstate: Variant = cf.get_value("round", "car_state", "")
	var ct := _round_float(cf, "car_t", 0.0, 1.0)
	var cload := _round_float(cf, "car_load_t", 0.0, 600.0)
	var clvl := _round_int(cf, "car_lvl", 1, 3)
	var cauto := _round_float(cf, "car_auto_t", 0.0, 60.0)
	var raw: Variant = cf.get_value("round", "towers", null)
	if lvl == -9999 or wv == -9999 or scr == -9999 or eco == -9999 \
			or bold == -9999 or liv == -9999 or kil == -9999 \
			or leak == -9999 or fired == -9999 or deliv == -9999 \
			or not (cstate is String) \
			or not ["loading", "to_summit", "returning"].has(cstate) \
			or ct == -99999.0 or cload == -99999.0 or clvl == -9999 \
			or cauto == -99999.0 or not (raw is Array) \
			or (raw as Array).size() > 12 or wv >= 7 + mini(lvl, 3):
		return {}
	var towers_s: Array = []
	var seen := {}
	for e_v in raw:
		if not (e_v is Array) or (e_v as Array).size() != 4:
			return {}
		var e: Array = e_v
		var pad := _round_eint(e, 0, 0, 11)
		var tlvl := _round_eint(e, 2, 1, 3)
		var inv := _round_eint(e, 3, 0, 100000)
		if pad == -9999 or tlvl == -9999 or inv == -9999 \
				or not (e[1] is String) or not TOWER_TYPES.has(e[1]) \
				or seen.has(pad):
			return {}
		seen[pad] = true
		towers_s.append([pad, e[1], tlvl, inv])
	return {"level": lvl, "wave": wv, "score": scr, "coins": eco,
		"boulders": bold, "lives": liv, "kills": kil, "leaks": leak,
		"boulders_fired": fired, "deliveries": deliv, "car_state": cstate,
		"car_t": ct, "car_load_t": cload, "car_lvl": clvl,
		"car_auto_t": cauto, "towers": towers_s}

func _round_save() -> void:
	if not _round_active or wave_active or finished:
		return
	if wave == 0 and score == 0 and towers.is_empty() \
			and coins == 205 + level * 10 and lives == 12 \
			and boulders == 5 and car_lvl == 1:
		return
	var towers_s: Array = []
	for t in towers:
		towers_s.append([int(t["pad"]), str(t["type"]), int(t["lvl"]),
			int(t["invested"])])
	var cf := ConfigFile.new()
	cf.set_value("round", "v", 1)
	cf.set_value("round", "level", level)
	cf.set_value("round", "wave", wave)
	cf.set_value("round", "score", score)
	cf.set_value("round", "coins", coins)
	cf.set_value("round", "boulders", boulders)
	cf.set_value("round", "lives", lives)
	cf.set_value("round", "kills", kills)
	cf.set_value("round", "leaks", leaks)
	cf.set_value("round", "boulders_fired", boulders_fired)
	cf.set_value("round", "deliveries", deliveries)
	cf.set_value("round", "car_state", car_state)
	cf.set_value("round", "car_t", car_t)
	cf.set_value("round", "car_load_t", car_load_t)
	cf.set_value("round", "car_lvl", car_lvl)
	cf.set_value("round", "car_auto_t", car_auto_t)
	cf.set_value("round", "towers", towers_s)
	cf.save("user://round.cfg")

func _round_apply(sv: Dictionary) -> void:
	wave = int(sv["wave"])
	score = int(sv["score"])
	coins = int(sv["coins"])
	boulders = int(sv["boulders"])
	lives = int(sv["lives"])
	kills = int(sv["kills"])
	leaks = int(sv["leaks"])
	boulders_fired = int(sv["boulders_fired"])
	deliveries = int(sv["deliveries"])
	car_state = str(sv["car_state"])
	car_t = float(sv["car_t"])
	car_load_t = float(sv["car_load_t"])
	car_lvl = int(sv["car_lvl"])
	car_auto_t = float(sv["car_auto_t"])
	towers.clear()
	var pads: Array = pad_points()
	for e in sv["towers"]:
		var pad := int(e[0])
		if pad >= pads.size() or tower_at_pad(pad) >= 0:
			continue
		towers.append({"pad": pad, "centre": pads[pad], "type": str(e[1]),
			"lvl": int(e[2]), "cd": 0.25, "invested": int(e[3]),
			"flash": 0.0, "angle": 0.0, "seed": rng.randf() * 10.0})
	sel_idx = -1
	build_type = ""
	banner_text = "Resumed — wave %d next" % (wave + 1)
	banner_t = 2.0

const TOWER_TYPES: Array = ["slinger", "rockfall", "horn"]
const STOCK_CAP := 12

var coins: int = 215
var boulders: int = 5
var lives: int = 12
var wave: int = 0
var waves_total: int = 8
var wave_active: bool = false
var spawn_queue: Array = []
var spawn_t: float = 0.0
var speed_mult: int = 1
var towers: Array = []   # {pad, centre, type, lvl, cd, invested, flash, angle}
var foes: Array = []     # {kind, p, wp, prog, hp, maxhp, spd, slow_t, slow_amt, seed, flash}
var shots: Array = []    # {from, p, foe, last_p, t, dur, dmg, splash, kind}
var rings: Array = []    # {p, r, t} horn pulses
var floaters: Array = [] # {p, text, t, col}
var sel_idx: int = -1
var build_type: String = ""
var banner_text: String = ""
var banner_t: float = 0.0
var msg_text: String = ""
var msg_t: float = 0.0
var t_run: float = 0.0
var finished: bool = false
var kills: int = 0
var leaks: int = 0
var boulders_fired: int = 0
var deliveries: int = 0
# cable car: loading at the valley, hauling to the summit, returning
var car_state: String = "loading"
var car_t: float = 0.0        # 0..1 along the cable when travelling
var car_load_t: float = 4.4   # seconds spent loading (starts with 3)
var car_lvl: int = 1
var car_auto_t: float = 0.0   # full-load auto-dispatch grace timer

func game_config() -> Dictionary:
	return {
		"title": "Mountain Pass Defense",
		"subtitle": "Haul boulders. Hold the pass.",
		"howto": "Raiders climb the switchback pass to the summit gate. Tap a tower card, then tap a stone pad on the slopes to build. Stop every wave.\n\nRockfall towers crush raiders with splash damage, but each shot spends one boulder from the stockpile. Boulders arrive by cable car from the valley: the car loads over time, so tap Dispatch (or the car itself) to send a small load early, or wait for a full one. Upgrade the car for bigger, faster loads.\n\nSlingers throw free fast stones and avalanche horns slow whole groups. Shield-bearers shrug off stones — save boulders for them. Tap a tower to upgrade or sell it.",
		"hint": "Build towers - dispatch the car",
		"motif": "mountainpass",
		"has_levels": true,
		"bg_top": Color(0.086, 0.157, 0.235), "bg_bot": Color(0.200, 0.322, 0.247),
		"accent": Color(1.0, 0.620, 0.302), "accent2": Color(0.561, 0.847, 1.0),
		"panel": Color(0.078, 0.133, 0.180, 0.95),
	}

# ---------------------------------------------------------------- layout
func panel_x() -> float:
	return W() - 308.0

func field_rect() -> Rect2:
	return Rect2(24.0, 118.0, panel_x() - 40.0, H() - 136.0)

func rel_point(rx: float, ry: float) -> Vector2:
	var f: Rect2 = field_rect()
	return Vector2(f.position.x + rx * f.size.x, f.position.y + ry * f.size.y)

func path_points() -> Array:
	var raw: Array = [[-0.03, 0.88], [0.66, 0.88], [0.80, 0.74],
		[0.24, 0.66], [0.13, 0.53], [0.66, 0.46], [0.80, 0.32],
		[0.30, 0.24], [0.20, 0.10], [0.97, 0.10]]
	var pts: Array = []
	for r_v in raw:
		var r: Array = r_v
		pts.append(rel_point(float(r[0]), float(r[1])))
	return pts

func pad_points() -> Array:
	var raw: Array = [[0.32, 0.77], [0.55, 0.77], [0.88, 0.60],
		[0.42, 0.56], [0.62, 0.56], [0.06, 0.40], [0.36, 0.35],
		[0.58, 0.34], [0.88, 0.20], [0.10, 0.16], [0.90, 0.82],
		[0.08, 0.72]]
	var pts: Array = []
	for r_v in raw:
		var r: Array = r_v
		pts.append(rel_point(float(r[0]), float(r[1])))
	return pts

func valley_station() -> Vector2:
	return rel_point(0.045, 0.95)

func summit_station() -> Vector2:
	return rel_point(0.925, 0.045)

func car_pos() -> Vector2:
	var a: Vector2 = valley_station()
	var b: Vector2 = summit_station()
	if car_state == "loading":
		return a
	var t: float = car_t if car_state == "to_summit" else 1.0 - car_t
	return a.lerp(b, t) + Vector2(0, sin(t * PI) * 20.0)

func card_rect(i: int) -> Rect2:
	# Patch6 D: cards 86->72 tall so dispatch/upgrade/start rows are 88 visual+hit
	return Rect2(panel_x() + 12.0, 274.0 + float(i) * 78.0 + _panel_oy() * float(i + 1) / 3.0, 260.0, 72.0)

func dispatch_rect() -> Rect2:
	return Rect2(panel_x() + 12.0, 180.0, 152.0, 88.0)

func car_up_rect() -> Rect2:
	return Rect2(panel_x() + 172.0, 180.0, 100.0, 88.0)

func upgrade_rect() -> Rect2:
	return Rect2(panel_x() + 12.0, 510.0 + _panel_oy(), 152.0, 88.0)

func sell_rect() -> Rect2:
	return Rect2(panel_x() + 172.0, 510.0 + _panel_oy(), 100.0, 88.0)

func start_rect() -> Rect2:
	return Rect2(panel_x() + 12.0, 606.0 + _panel_oy(), 172.0, 88.0)

func speed_rect() -> Rect2:
	return Rect2(panel_x() + 192.0, 606.0 + _panel_oy(), 80.0, 88.0)

func hash01(n: float) -> float:
	var v: float = sin(n * 12.9898) * 43758.5453
	return v - floor(v)

# ---------------------------------------------------------------- economy
func tower_cost(type: String) -> int:
	match type:
		"slinger": return 45
		"rockfall": return 90
		"horn": return 65
	return 45

func upgrade_cost(type: String, lvl: int) -> int:
	return int(round(float(tower_cost(type)) * (0.85 if lvl == 1 else 1.35)))

func tower_stats(type: String, lvl: int) -> Dictionary:
	var m: float = 1.0 + float(lvl - 1) * 0.60
	match type:
		"slinger":
			return {"range": 195.0 + float(lvl - 1) * 16.0,
				"dmg": 10.0 * m, "rate": 0.55}
		"rockfall":
			return {"range": 255.0 + float(lvl - 1) * 18.0,
				"dmg": 60.0 * m, "rate": 2.3,
				"splash": 82.0 + float(lvl - 1) * 14.0}
		"horn":
			return {"range": 175.0 + float(lvl - 1) * 18.0,
				"dmg": 5.0 * m, "rate": 2.7,
				"slow": 0.45 + float(lvl - 1) * 0.10}
	return {}

func tower_name(type: String) -> String:
	match type:
		"slinger": return "Slinger"
		"rockfall": return "Rockfall"
		"horn": return "War Horn"
	return type

func car_capacity() -> int:
	return [4, 6, 8][car_lvl - 1]

func car_load_interval() -> float:
	return [2.2, 1.8, 1.45][car_lvl - 1]

func car_speed_mult() -> float:
	return [1.0, 1.35, 1.7][car_lvl - 1]

func car_load() -> int:
	if car_state != "loading":
		return 0
	return mini(car_capacity(), 1 + int(car_load_t / car_load_interval()))

func car_upgrade_cost() -> int:
	return 70 if car_lvl == 1 else 115

func reset_game() -> void:
	var _sv := _round_take()
	if not _sv.is_empty():
		level = int(_sv["level"])
	_round_active = false
	coins = 205 + level * 10
	boulders = 5
	lives = 12
	wave = 0
	waves_total = 7 + mini(level, 3)
	wave_active = false
	spawn_queue.clear()
	spawn_t = 0.0
	speed_mult = 1
	towers.clear()
	foes.clear()
	shots.clear()
	rings.clear()
	floaters.clear()
	sel_idx = -1
	build_type = ""
	banner_text = ""
	banner_t = 0.0
	msg_text = ""
	msg_t = 0.0
	t_run = 0.0
	finished = false
	kills = 0
	leaks = 0
	boulders_fired = 0
	deliveries = 0
	car_state = "loading"
	car_t = 0.0
	car_load_t = 4.4
	car_lvl = 1
	car_auto_t = 0.0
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

func tower_at_pad(pad: int) -> int:
	for i in towers.size():
		var t: Dictionary = towers[i]
		if int(t["pad"]) == pad:
			return i
	return -1

func build_tower(pad: int, type: String) -> bool:
	var cost: int = tower_cost(type)
	if coins < cost:
		show_msg("Not enough coins.")
		sfx("fail", 0.9)
		return false
	if tower_at_pad(pad) >= 0:
		return false
	coins -= cost
	var centre: Vector2 = pad_points()[pad]
	towers.append({"pad": pad, "centre": centre, "type": type, "lvl": 1,
		"cd": 0.25, "invested": cost, "flash": 0.0, "angle": 0.0,
		"seed": rng.randf() * 10.0})
	sel_idx = towers.size() - 1
	build_type = ""
	burst(centre, accent(), 16, 220.0)
	sfx("pop", 0.9)
	buzz(15)
	return true

func dispatch_car() -> bool:
	if car_state != "loading" or car_load() <= 0:
		return false
	if boulders >= STOCK_CAP:
		show_msg("Stockpile full!")
		sfx("fail", 0.9)
		return false
	car_state = "to_summit"
	car_t = 0.0
	car_auto_t = 0.0
	sfx("select", 1.05)
	buzz(15)
	_round_save()
	return true

func start_wave() -> void:
	if wave_active or finished or wave >= waves_total:
		return
	wave += 1
	wave_active = true
	spawn_queue.clear()
	var count: int = 8 + wave * 2 + mini(level, 10)
	for i in count:
		var kind: int = 0
		var roll: float = rng.randf()
		if wave >= 4 and roll > 0.88:
			kind = 3
		elif wave >= 3 and roll > 0.78:
			kind = 2
		elif wave >= 2 and roll > 0.58:
			kind = 1
		spawn_queue.append(kind)
	spawn_t = 0.4
	show_banner("Wave %d climbs the pass!" % wave)
	sfx("select", 0.85)

func spawn_foe(kind: int) -> void:
	var pts: Array = path_points()
	var hp_mul: float = (1.0 + float(wave - 1) * 0.30) \
		* (1.0 + float(mini(level - 1, 9)) * 0.18)
	var hp: float = 48.0
	var spd: float = 60.0
	if kind == 1:
		hp = 30.0
		spd = 94.0
	elif kind == 2:
		hp = 265.0
		spd = 34.0
	elif kind == 3:
		hp = 98.0
		spd = 52.0
	hp *= hp_mul
	foes.append({"kind": kind, "p": pts[0], "wp": 1, "prog": 0.0,
		"hp": hp, "maxhp": hp, "spd": spd * rng.randf_range(0.92, 1.08),
		"slow_t": 0.0, "slow_amt": 0.0, "seed": rng.randf() * 10.0,
		"flash": 0.0})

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
	if dispatch_rect().has_point(pos):
		if not dispatch_car() and car_state != "loading":
			show_msg("Car is on the cable.")
		return
	if car_up_rect().has_point(pos):
		if car_lvl >= 3:
			show_msg("Car is max level.")
		elif coins >= car_upgrade_cost():
			coins -= car_upgrade_cost()
			car_lvl += 1
			sfx("levelup", 1.1)
			burst(car_pos(), accent2(), 20, 260.0)
			floaters.append({"p": car_pos() + Vector2(0, -56),
				"text": "Car level %d!" % car_lvl, "t": 0.0,
				"col": Color(0.75, 0.92, 1.0)})
		else:
			show_msg("Not enough coins.")
			sfx("fail", 0.9)
		return
	# tapping the car itself dispatches it
	if car_state == "loading" and pos.distance_to(car_pos()) < 78.0:
		dispatch_car()
		return
	if sel_idx >= 0 and sel_idx < towers.size():
		var sel_t: Dictionary = towers[sel_idx]
		if upgrade_rect().has_point(pos):
			var lvl: int = int(sel_t["lvl"])
			if lvl < 3:
				var cost: int = upgrade_cost(str(sel_t["type"]), lvl)
				if coins >= cost:
					coins -= cost
					sel_t["lvl"] = lvl + 1
					sel_t["invested"] = int(sel_t["invested"]) + cost
					sfx("levelup", 1.05)
					burst(sel_t["centre"], accent(), 22, 280.0)
					floaters.append({"p": (sel_t["centre"] as Vector2)
						+ Vector2(0, -58), "text": "Level %d!" % (lvl + 1),
						"t": 0.0, "col": Color(1.0, 0.85, 0.4)})
				else:
					show_msg("Not enough coins.")
			return
		if sell_rect().has_point(pos):
			var refund: int = int(round(float(int(sel_t["invested"])) * 0.7))
			coins += refund
			burst(sel_t["centre"], accent2(), 16, 230.0)
			floaters.append({"p": (sel_t["centre"] as Vector2) + Vector2(0, -54),
				"text": "+%d coins" % refund, "t": 0.0,
				"col": Color(1.0, 0.9, 0.6)})
			towers.remove_at(sel_idx)
			sel_idx = -1
			sfx("collect", 0.9)
			return
	for i in TOWER_TYPES.size():
		if card_rect(i).has_point(pos):
			var type: String = TOWER_TYPES[i]
			if build_type == type:
				build_type = ""
			else:
				build_type = type
				sel_idx = -1
			sfx("tap")
			return
	var pads: Array = pad_points()
	for pad in pads.size():
		if pos.distance_to(pads[pad]) < 52.0:
			var occ: int = tower_at_pad(pad)
			if occ >= 0:
				sel_idx = occ
				build_type = ""
				sfx("tap")
			elif build_type != "":
				build_tower(pad, build_type)
			else:
				sel_idx = -1
			return
	if field_rect().has_point(pos):
		sel_idx = -1
		build_type = ""

func release(_pos: Vector2) -> void:
	pass

func drag(_pos: Vector2, _rel: Vector2) -> void:
	pass

# ---------------------------------------------------------------- tick
func tick_game(delta: float) -> void:
	if finished:
		return
	var clamped: float = minf(delta, 0.05)
	var steps: int = maxi(1, int(ceil(clamped / (1.0 / 60.0)))) * speed_mult
	var dt: float = clamped * float(speed_mult) / float(steps)
	for s in steps:
		step_sim(dt)
		if finished:
			return

func step_car(dt: float) -> void:
	if car_state == "loading":
		car_load_t += dt
		if car_load() >= car_capacity():
			# a full car leaves on its own after a short grace period,
			# so supply never stalls if the player is busy building
			car_auto_t += dt
			if car_auto_t > 1.2 and boulders < STOCK_CAP:
				dispatch_car()
	elif car_state == "to_summit":
		car_t += dt * car_speed_mult() / 6.5
		if car_t >= 1.0:
			var load: int = mini(car_capacity(),
				1 + int(car_load_t / car_load_interval()))
			var delivered: int = mini(load, STOCK_CAP - boulders)
			boulders += delivered
			deliveries += 1
			car_state = "returning"
			_round_save()
			car_t = 0.0
			burst(summit_station(), accent2(), 18, 240.0)
			sfx("collect", 0.95)
			floaters.append({"p": summit_station() + Vector2(-70, 44),
				"text": "+%d boulders" % delivered, "t": 0.0,
				"col": Color(0.80, 0.93, 1.0)})
	elif car_state == "returning":
		car_t += dt * car_speed_mult() / 4.5
		if car_t >= 1.0:
			car_state = "loading"
			car_t = 0.0
			car_load_t = 0.0
			car_auto_t = 0.0

func step_sim(dt: float) -> void:
	t_run += dt
	banner_t = maxf(0.0, banner_t - dt)
	msg_t = maxf(0.0, msg_t - dt)
	step_car(dt)
	if wave_active and not spawn_queue.is_empty():
		spawn_t -= dt
		if spawn_t <= 0.0:
			spawn_foe(int(spawn_queue.pop_front()))
			spawn_t = clampf(1.0 - float(wave) * 0.05, 0.5, 1.0)
	var pts: Array = path_points()
	# foes climb the switchbacks waypoint by waypoint
	var i: int = foes.size() - 1
	while i >= 0:
		var foe: Dictionary = foes[i]
		var p: Vector2 = foe["p"]
		var slow_mul: float = 1.0
		if float(foe["slow_t"]) > 0.0:
			foe["slow_t"] = float(foe["slow_t"]) - dt
			slow_mul = 1.0 - float(foe["slow_amt"])
		foe["flash"] = maxf(0.0, float(foe["flash"]) - dt)
		var move: float = float(foe["spd"]) * slow_mul * dt
		foe["prog"] = float(foe["prog"]) + move
		while move > 0.0 and int(foe["wp"]) < pts.size():
			var target: Vector2 = pts[int(foe["wp"])]
			var d: float = p.distance_to(target)
			if d <= move:
				p = target
				move -= d
				foe["wp"] = int(foe["wp"]) + 1
			else:
				p += (target - p) / d * move
				move = 0.0
		foe["p"] = p
		if int(foe["wp"]) >= pts.size():
			var dmg: int = 3 if int(foe["kind"]) == 2 else 1
			lives -= dmg
			leaks += 1
			foes.remove_at(i)
			do_shake(8.0)
			buzz(70)
			sfx("hit", 0.8)
			burst(p + Vector2(-24, 0), accent(), 22, 280.0)
			floaters.append({"p": p + Vector2(-96, -48),
				"text": "-%d ♥" % dmg, "t": 0.0,
				"col": Color(1.0, 0.55, 0.5)})
			if lives <= 0:
				finish(false, "The raiders took the summit gate.\nWaves held: %d of %d"
					% [wave - 1, waves_total])
				return
		i -= 1
	# towers fire; rockfall towers hold fire with an empty stockpile
	for t_v in towers:
		var t: Dictionary = t_v
		t["cd"] = float(t["cd"]) - dt
		t["flash"] = maxf(0.0, float(t["flash"]) - dt)
		if float(t["cd"]) > 0.0:
			continue
		var st: Dictionary = tower_stats(str(t["type"]), int(t["lvl"]))
		var target: Dictionary = pick_target(t, st)
		if target.is_empty():
			t["cd"] = 0.08
			continue
		if str(t["type"]) == "rockfall" and boulders <= 0:
			t["cd"] = 0.35
			continue
		t["cd"] = float(st["rate"])
		t["flash"] = 0.18
		t["angle"] = (t["centre"] as Vector2).angle_to_point(target["p"])
		fire(t, st, target)
	# projectiles arc to their target (or its last position)
	i = shots.size() - 1
	while i >= 0:
		var sh: Dictionary = shots[i]
		var foe_ref: Dictionary = sh["foe"]
		if not foe_ref.is_empty() and foes.has(foe_ref):
			sh["last_p"] = foe_ref["p"]
		sh["t"] = float(sh["t"]) + dt / float(sh["dur"])
		var tt: float = clampf(float(sh["t"]), 0.0, 1.0)
		var arc_h: float = 52.0 if str(sh["kind"]) == "rockfall" else 20.0
		sh["p"] = (sh["from"] as Vector2).lerp(sh["last_p"], tt) \
			+ Vector2(0, -sin(tt * PI) * arc_h)
		if float(sh["t"]) >= 1.0:
			land_shot(sh)
			shots.remove_at(i)
		i -= 1
	i = rings.size() - 1
	while i >= 0:
		rings[i]["t"] = float(rings[i]["t"]) + dt
		if float(rings[i]["t"]) > 0.55:
			rings.remove_at(i)
		i -= 1
	i = floaters.size() - 1
	while i >= 0:
		floaters[i]["t"] = float(floaters[i]["t"]) + dt
		if float(floaters[i]["t"]) > 1.1:
			floaters.remove_at(i)
		i -= 1
	# wave cleared?
	if wave_active and spawn_queue.is_empty() and foes.is_empty():
		wave_active = false
		var bonus: int = 26 + wave * 5
		coins += bonus
		add_score(70 + wave * 20)
		sfx("success", 1.0)
		if wave >= waves_total:
			var win_bonus: int = lives * 40 + coins + boulders * 10
			add_score(win_bonus)
			finish(true, "The pass is held!\nRaiders stopped: %d  Deliveries: %d  Bonus +%d"
				% [kills, deliveries, win_bonus])
		else:
			show_banner("Wave %d clear! +%d coins" % [wave, bonus])
			_round_save()

func pick_target(t: Dictionary, st: Dictionary) -> Dictionary:
	var centre: Vector2 = t["centre"]
	var range_px: float = float(st["range"])
	var best: Dictionary = {}
	var best_prog: float = -1.0
	for foe_v in foes:
		var foe: Dictionary = foe_v
		if centre.distance_to(foe["p"]) <= range_px \
				and float(foe["prog"]) > best_prog:
			best_prog = float(foe["prog"])
			best = foe
	return best

func fire(t: Dictionary, st: Dictionary, target: Dictionary) -> void:
	var centre: Vector2 = t["centre"]
	var type: String = str(t["type"])
	if type == "horn":
		rings.append({"p": centre, "r": float(st["range"]), "t": 0.0})
		sfx("bounce", 0.65)
		# pulse slows and chips everything in reach
		var victims: Array = []
		for foe_v in foes:
			var foe: Dictionary = foe_v
			if centre.distance_to(foe["p"]) <= float(st["range"]):
				victims.append(foe)
		for foe2_v in victims:
			var foe2: Dictionary = foe2_v
			foe2["slow_t"] = 1.7
			foe2["slow_amt"] = maxf(float(foe2["slow_amt"]), float(st["slow"]))
			damage_foe(foe2, float(st["dmg"]), "horn")
		return
	if type == "rockfall":
		boulders -= 1
		boulders_fired += 1
		sfx("shoot", 0.7)
	else:
		sfx("shoot", 1.25)
	var dist: float = centre.distance_to(target["p"])
	shots.append({"from": centre + Vector2(0, -26), "p": centre,
		"foe": target, "last_p": target["p"], "t": 0.0,
		"dur": clampf(dist / (330.0 if type == "rockfall" else 560.0),
			0.22, 0.95),
		"dmg": float(st["dmg"]),
		"splash": float(st.get("splash", 0.0)), "kind": type})

func land_shot(sh: Dictionary) -> void:
	var at: Vector2 = sh["last_p"]
	if str(sh["kind"]) == "rockfall":
		burst(at, Color(0.72, 0.64, 0.54), 24, 300.0)
		burst(at, Color(0.55, 0.48, 0.42), 14, 200.0)
		do_shake(3.5)
		sfx("hit", 0.75)
		var victims: Array = []
		for foe_v in foes:
			var foe: Dictionary = foe_v
			if at.distance_to(foe["p"]) <= float(sh["splash"]) + 20.0:
				victims.append(foe)
		for foe2_v in victims:
			damage_foe(foe2_v, float(sh["dmg"]), "rockfall")
	else:
		var foe_ref: Dictionary = sh["foe"]
		if not foe_ref.is_empty() and foes.has(foe_ref):
			damage_foe(foe_ref, float(sh["dmg"]), "slinger")
		else:
			burst(at, Color(0.75, 0.70, 0.62), 6, 140.0)

func damage_foe(foe: Dictionary, dmg: float, source: String) -> bool:
	# shield-bearers shrug off stones and horn blasts, not boulders
	var dealt: float = dmg
	if int(foe["kind"]) == 3 and source != "rockfall":
		dealt *= 0.45
	foe["hp"] = float(foe["hp"]) - dealt
	foe["flash"] = 0.14
	if float(foe["hp"]) > 0.0:
		return false
	var idx: int = foes.find(foe)
	if idx < 0:
		return false
	var p: Vector2 = foe["p"]
	var kind: int = int(foe["kind"])
	foes.remove_at(idx)
	kills += 1
	var reward: int = 9
	var pts: int = 20
	if kind == 1:
		reward = 10
		pts = 25
	elif kind == 2:
		reward = 36
		pts = 90
	elif kind == 3:
		reward = 16
		pts = 40
	coins += reward
	add_score(pts, Vector2(p.x + float(kills % 3 - 1) * 38.0,
		maxf(150.0, p.y - 52.0)), accent())
	burst(p, Color(0.85, 0.78, 0.66), 18, 260.0)
	sfx("collect", 1.05)
	return true

func finish(win: bool, msg: String) -> void:
	if finished:
		return
	finished = true
	_round_finish()
	game_over(win, msg)

func hud_text() -> String:
	return "W%d/%d ♥%d" % [maxi(wave, 1), waves_total, maxi(lives, 0)]

# ---------------------------------------------------------------- drawing
func ellipse_pts(centre: Vector2, rx: float, ry: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in 24:
		var a: float = float(i) / 24.0 * TAU
		pts.append(centre + Vector2(cos(a) * rx, sin(a) * ry))
	return pts

func draw_game(c: Control) -> void:
	var f: Rect2 = field_rect()
	draw_mountain(c, f)
	draw_path(c)
	draw_pads(c)
	# selected tower range
	if sel_idx >= 0 and sel_idx < towers.size():
		var t: Dictionary = towers[sel_idx]
		var centre: Vector2 = t["centre"]
		var st: Dictionary = tower_stats(str(t["type"]), int(t["lvl"]))
		var rr: float = float(st["range"])
		c.draw_circle(centre, rr, Color(1.0, 0.90, 0.35, 0.09))
		c.draw_arc(centre, rr, 0, TAU, 52, Color(1.0, 0.90, 0.35, 0.7), 3.0, true)
		c.draw_arc(centre, 48.0, 0, TAU, 32, Color(1.0, 0.90, 0.35), 4.0, true)
	draw_gate_and_camp(c)
	draw_cable(c)
	for t_v in towers:
		draw_tower(c, t_v)
	for foe_v in foes:
		draw_foe(c, foe_v)
	# horn pulse rings
	for r_v in rings:
		var r: Dictionary = r_v
		var frac: float = clampf(float(r["t"]) / 0.55, 0.0, 1.0)
		c.draw_arc(r["p"], float(r["r"]) * frac, 0, TAU, 44,
			Color(0.65, 0.88, 1.0, (1.0 - frac) * 0.8), 5.0, true)
	# projectiles with ground shadows
	for sh_v in shots:
		var sh: Dictionary = sh_v
		var p: Vector2 = sh["p"]
		var last_p: Vector2 = sh["last_p"]
		if str(sh["kind"]) == "rockfall":
			c.draw_polygon(ellipse_pts(last_p + Vector2(0, 16), 26, 10),
				PackedColorArray([Color(0, 0, 0, 0.30)]))
			draw_boulder(c, p, 21.0, float(sh["t"]) * 5.0)
		else:
			c.draw_circle(p, 7.0, Color(0.62, 0.58, 0.52))
			c.draw_circle(p + Vector2(-2, -2), 3.0, Color(0.85, 0.82, 0.76))
	for fl_v in floaters:
		var fl: Dictionary = fl_v
		var fp: Vector2 = fl["p"]
		var fc: Color = fl["col"]
		fc.a = clampf(1.15 - float(fl["t"]), 0.0, 1.0)
		dtext(c, str(fl["text"]), fp + Vector2(0, -float(fl["t"]) * 56.0), 29, fc)
	draw_panel(c)
	if banner_t > 0.0:
		var bw2: float = 540.0
		var rect := Rect2(f.position.x + (f.size.x - bw2) * 0.5, 130.0, bw2, 60.0)
		rrect(c, rect, 20, Color(0.06, 0.12, 0.18, 0.88),
			Color(1, 1, 1, 0.35), 2)
		dtext(c, banner_text, rect.get_center(), 30, Color(1.0, 0.94, 0.80))

func draw_mountain(c: Control, f: Rect2) -> void:
	rrect(c, f, 22, Color(0.36, 0.46, 0.42))
	# distant snow peaks along the top
	for k in 5:
		var px: float = f.position.x + 60.0 + float(k) * (f.size.x - 80.0) / 4.0
		var peak_h: float = 120.0 + hash01(float(k * 19)) * 70.0
		var base_y: float = f.position.y + 168.0
		c.draw_polygon(PackedVector2Array([
			Vector2(px - 150, base_y), Vector2(px, base_y - peak_h),
			Vector2(px + 150, base_y)]),
			PackedColorArray([Color(0.30, 0.38, 0.46)]))
		c.draw_polygon(PackedVector2Array([
			Vector2(px - 42, base_y - peak_h + 52),
			Vector2(px, base_y - peak_h),
			Vector2(px + 42, base_y - peak_h + 52),
			Vector2(px + 16, base_y - peak_h + 40),
			Vector2(px, base_y - peak_h + 54),
			Vector2(px - 18, base_y - peak_h + 38)]),
			PackedColorArray([Color(0.94, 0.97, 1.0)]))
	# slope shading bands falling to the valley
	for band in 4:
		var by: float = f.position.y + 150.0 + float(band) * 118.0
		c.draw_polygon(PackedVector2Array([
			Vector2(f.position.x, by + 40.0),
			Vector2(f.position.x + f.size.x * 0.45, by),
			Vector2(f.position.x + f.size.x, by + 56.0),
			Vector2(f.position.x + f.size.x, by + 118.0),
			Vector2(f.position.x, by + 118.0)]),
			PackedColorArray([Color(0.30, 0.44, 0.36, 0.55) if band % 2 == 0
				else Color(0.42, 0.50, 0.40, 0.45)]))
	# scattered pines and rocks
	for k2 in 34:
		var tx: float = f.position.x + 30.0 \
			+ hash01(float(k2 * 37)) * (f.size.x - 60.0)
		var ty: float = f.position.y + 130.0 \
			+ hash01(float(k2 * 23)) * (f.size.y - 160.0)
		var ts: float = 0.75 + hash01(float(k2 * 11)) * 0.6
		c.draw_line(Vector2(tx, ty), Vector2(tx, ty - 12.0 * ts),
			Color(0.32, 0.22, 0.14), 5.0, true)
		for layer in 3:
			var lw: float = (26.0 - float(layer) * 6.0) * ts
			var ly: float = ty - 10.0 * ts - float(layer) * 15.0 * ts
			c.draw_polygon(PackedVector2Array([
				Vector2(tx - lw * 0.5, ly), Vector2(tx, ly - 24.0 * ts),
				Vector2(tx + lw * 0.5, ly)]),
				PackedColorArray([Color(0.14, 0.38, 0.26)]))
	for k3 in 16:
		var rx: float = f.position.x + 40.0 \
			+ hash01(float(k3 * 41)) * (f.size.x - 80.0)
		var ry: float = f.position.y + 150.0 \
			+ hash01(float(k3 * 29)) * (f.size.y - 180.0)
		draw_boulder(c, Vector2(rx, ry), 6.0 + hash01(float(k3 * 7)) * 5.0,
			hash01(float(k3)) * 3.0)

func draw_boulder(c: Control, centre: Vector2, r: float, rot: float) -> void:
	var pts := PackedVector2Array()
	for k in 8:
		var a: float = rot + float(k) * TAU / 8.0
		var rr: float = r * (0.82 + hash01(rot * 13.0 + float(k * 7)) * 0.30)
		pts.append(centre + Vector2(cos(a), sin(a)) * rr)
	c.draw_polygon(pts, PackedColorArray([Color(0.52, 0.50, 0.50)]))
	c.draw_polyline(PackedVector2Array([pts[0], pts[1], pts[2], pts[3],
		pts[4], pts[5], pts[6], pts[7], pts[0]]),
		Color(0.30, 0.29, 0.30), 3.0, true)
	c.draw_circle(centre + Vector2(-r * 0.3, -r * 0.32), r * 0.34,
		Color(0.68, 0.66, 0.66))
	c.draw_line(centre + Vector2(-r * 0.5, r * 0.25),
		centre + Vector2(r * 0.1, -r * 0.1), Color(0.36, 0.35, 0.36), 3.0, true)

func draw_path(c: Control) -> void:
	var pts: Array = path_points()
	# road bed, surface, then centre dashes
	for pass_i in 2:
		var width: float = 58.0 if pass_i == 0 else 48.0
		var col: Color = Color(0.42, 0.36, 0.28) if pass_i == 0 \
			else Color(0.76, 0.66, 0.50)
		for k in range(1, pts.size()):
			c.draw_line(pts[k - 1], pts[k], col, width, true)
		for k2 in pts.size():
			c.draw_circle(pts[k2], width * 0.5, col)
	for k3 in range(1, pts.size()):
		var a: Vector2 = pts[k3 - 1]
		var b: Vector2 = pts[k3]
		var seg_len: float = a.distance_to(b)
		var dirn: Vector2 = (b - a) / seg_len
		var d: float = 26.0
		while d < seg_len - 20.0:
			var dp: Vector2 = a + dirn * d
			c.draw_line(dp - dirn * 13.0, dp + dirn * 13.0,
				Color(0.92, 0.86, 0.70, 0.75), 5.0, true)
			d += 64.0
	# edge stones along the bends
	for k4 in range(1, pts.size() - 1):
		var bp: Vector2 = pts[k4]
		draw_boulder(c, bp + Vector2(0, -40), 12.0, float(k4))
		draw_boulder(c, bp + Vector2(0, 40), 10.0, float(k4) + 2.0)

func draw_pads(c: Control) -> void:
	var pads: Array = pad_points()
	for pad in pads.size():
		var centre: Vector2 = pads[pad]
		c.draw_polygon(ellipse_pts(centre + Vector2(0, 5), 33, 22),
			PackedColorArray([Color(0.40, 0.38, 0.36)]))
		c.draw_polygon(ellipse_pts(centre, 31, 20),
			PackedColorArray([Color(0.62, 0.60, 0.56)]))
		c.draw_arc(centre, 23.0, 0, TAU, 26, Color(0.44, 0.42, 0.40), 3.0, true)
		c.draw_line(centre + Vector2(-18, 3), centre + Vector2(15, -5),
			Color(0.48, 0.46, 0.44), 3.0, true)
		if tower_at_pad(pad) < 0 and build_type != "":
			var pulse: float = 0.55 + 0.35 * sin(t_run * 5.0 + float(pad))
			dtext(c, "+", centre + Vector2(0, -2), 38,
				Color(1, 1, 1, pulse))

func draw_gate_and_camp(c: Control) -> void:
	var pts: Array = path_points()
	var gate: Vector2 = pts[pts.size() - 1]
	# summit gate: stone towers, arch, banner
	for side in [-1.0, 1.0]:
		var tx: float = gate.x - 8.0
		var ty: float = gate.y + side * 52.0
		rrect(c, Rect2(tx - 22.0, ty - 30.0, 44.0, 60.0), 7,
			Color(0.56, 0.54, 0.52), Color(0.34, 0.33, 0.32), 3)
		c.draw_polygon(PackedVector2Array([Vector2(tx - 28, ty - 30),
			Vector2(tx, ty - 54), Vector2(tx + 28, ty - 30)]),
			PackedColorArray([Color(0.62, 0.30, 0.24)]))
		c.draw_rect(Rect2(tx - 7.0, ty - 16.0, 14.0, 20.0),
			Color(1.0, 0.85, 0.45))
	c.draw_line(gate + Vector2(-8, -52), gate + Vector2(-8, 52),
		Color(0.48, 0.34, 0.20), 12.0, true)
	var wave_flag: float = sin(t_run * 6.0) * 4.0
	c.draw_polygon(PackedVector2Array([gate + Vector2(-8, -52),
		gate + Vector2(-48, -44 + wave_flag),
		gate + Vector2(-8, -32)]), PackedColorArray([accent()]))
	rrect(c, Rect2(gate + Vector2(-190, -86), Vector2(188, 38)), 12,
		Color(0.06, 0.12, 0.18, 0.88))
	dtext(c, "SUMMIT ♥%d" % maxi(lives, 0), gate + Vector2(-96, -67), 25,
		Color(1.0, 0.90, 0.82))
	# valley camp at the path start
	var camp: Vector2 = rel_point(0.055, 0.80)
	for k in 2:
		var tp: Vector2 = camp + Vector2(float(k) * 58.0, float(k) * 16.0)
		c.draw_polygon(PackedVector2Array([tp + Vector2(-30, 16),
			tp + Vector2(0, -26), tp + Vector2(30, 16)]),
			PackedColorArray([Color(0.66, 0.42, 0.28) if k == 0
				else Color(0.44, 0.50, 0.58)]))
		c.draw_polygon(PackedVector2Array([tp + Vector2(-9, 16),
			tp + Vector2(0, -6), tp + Vector2(9, 16)]),
			PackedColorArray([Color(0.16, 0.12, 0.10)]))
	rrect(c, Rect2(camp + Vector2(-52, -66), Vector2(112, 34)), 12,
		Color(0.06, 0.12, 0.18, 0.85))
	dtext(c, "VALLEY", camp + Vector2(4, -49), 23, Color(0.85, 0.93, 1.0))

func draw_cable(c: Control) -> void:
	var a: Vector2 = valley_station()
	var b: Vector2 = summit_station()
	# station masts and wheels
	for st_p in [a, b]:
		c.draw_line(st_p + Vector2(-16, 34), st_p + Vector2(0, -6),
			Color(0.30, 0.24, 0.18), 8.0, true)
		c.draw_line(st_p + Vector2(16, 34), st_p + Vector2(0, -6),
			Color(0.30, 0.24, 0.18), 8.0, true)
		c.draw_circle(st_p + Vector2(0, -8), 13.0, Color(0.24, 0.24, 0.28))
		c.draw_circle(st_p + Vector2(0, -8), 6.0, accent2())
	# twin cables with a sagging midpoint
	var mid: Vector2 = a.lerp(b, 0.5) + Vector2(0, 20.0)
	for off in [-5.0, 5.0]:
		c.draw_polyline(PackedVector2Array([a + Vector2(0, -8 + off),
			mid + Vector2(0, off), b + Vector2(0, -8 + off)]),
			Color(0.14, 0.15, 0.18, 0.85), 3.5, true)
	# summit stockpile beside the top station
	var pile: Vector2 = b + Vector2(-64, 40)
	var shown: int = mini(boulders, 8)
	for k in shown:
		var row: int = 0 if k < 5 else 1
		var col_i: int = k if k < 5 else k - 5
		draw_boulder(c, pile + Vector2(float(col_i) * 24.0 - 48.0,
			-float(row) * 22.0), 14.0, float(k) * 1.3)
	rrect(c, Rect2(pile + Vector2(-58, 16), Vector2(116, 32)), 11,
		Color(0.06, 0.12, 0.18, 0.88))
	dtext(c, "● %d/%d" % [boulders, STOCK_CAP], pile + Vector2(0, 32), 23,
		Color(0.88, 0.94, 1.0) if boulders > 0 else Color(1.0, 0.55, 0.5))
	# the car itself: hanger, cabin, boulders aboard, load pips
	var cp: Vector2 = car_pos()
	c.draw_line(cp + Vector2(0, -8), cp + Vector2(0, 22),
		Color(0.20, 0.20, 0.24), 6.0, true)
	c.draw_circle(cp + Vector2(0, -8), 9.0, Color(0.24, 0.24, 0.28))
	var cabin := Rect2(cp + Vector2(-36, 22), Vector2(72, 54))
	rrect(c, cabin, 12, Color(0.84, 0.36, 0.24),
		Color(0.42, 0.16, 0.12), 3)
	rrect(c, Rect2(cp + Vector2(-36, 22), Vector2(72, 16)), 8,
		Color(0.96, 0.94, 0.90))
	var aboard: int = car_load() if car_state == "loading" else \
		(mini(car_capacity(), 1 + int(car_load_t / car_load_interval()))
		if car_state == "to_summit" else 0)
	for k2 in aboard:
		draw_boulder(c, cp + Vector2(-22.0 + float(k2 % 4) * 15.0,
			58.0 - float(k2 / 4) * 16.0), 10.0, float(k2) * 2.1)
	if car_state == "loading":
		# load pips + dispatch prompt ring
		for k3 in car_capacity():
			var pip_c: Vector2 = cp + Vector2(
				-float(car_capacity() - 1) * 11.0 + float(k3) * 22.0, 92.0)
			c.draw_circle(pip_c, 8.0,
				accent2() if k3 < car_load() else Color(1, 1, 1, 0.30))
		var pulse: float = 0.5 + 0.3 * sin(t_run * 5.0)
		c.draw_arc(cp + Vector2(0, 48), 54.0, 0, TAU, 36,
			Color(1.0, 0.85, 0.40, pulse), 3.5, true)

func draw_tower(c: Control, t: Dictionary) -> void:
	var centre: Vector2 = t["centre"]
	var type: String = str(t["type"])
	var lvl: int = int(t["lvl"])
	var seed: float = float(t["seed"])
	var flash: float = float(t["flash"])
	if type == "slinger":
		# stone cairn and a slinger winding up
		draw_boulder(c, centre + Vector2(-16, 14), 15.0, seed)
		draw_boulder(c, centre + Vector2(16, 16), 13.0, seed + 2.0)
		draw_boulder(c, centre + Vector2(0, 20), 16.0, seed + 4.0)
		var body: Vector2 = centre + Vector2(0, -6)
		c.draw_line(body + Vector2(0, 8), body + Vector2(-9, 26),
			Color(0.30, 0.36, 0.52), 7.0, true)
		c.draw_line(body + Vector2(0, 8), body + Vector2(10, 26),
			Color(0.30, 0.36, 0.52), 7.0, true)
		c.draw_line(body + Vector2(0, 10), body + Vector2(0, -14),
			Color(0.72, 0.40, 0.24), 11.0, true)
		c.draw_circle(body + Vector2(0, -24), 11.0, Color(0.96, 0.78, 0.60))
		c.draw_arc(body + Vector2(0, -26), 11.5, PI, TAU, 14,
			Color(0.36, 0.48, 0.30), 6.0, true)
		var spin: float = t_run * (9.0 if flash > 0.0 else 3.2) + seed * 5.0
		var hand: Vector2 = body + Vector2(10, -10)
		var stone_p: Vector2 = hand + Vector2(cos(spin), sin(spin)) * 24.0
		c.draw_line(body + Vector2(0, -8), hand, Color(0.96, 0.78, 0.60), 6.0, true)
		c.draw_line(hand, stone_p, Color(0.92, 0.88, 0.78), 3.5, true)
		c.draw_circle(stone_p, 6.5, Color(0.62, 0.58, 0.52))
	elif type == "rockfall":
		# timber frame with a boulder cradled on top — grey and
		# flagged when the stockpile cannot feed it
		var starved: bool = boulders <= 0
		for side in [-1.0, 1.0]:
			c.draw_line(centre + Vector2(side * 30.0, 28.0),
				centre + Vector2(side * 13.0, -22.0),
				Color(0.42, 0.30, 0.18), 10.0, true)
		c.draw_line(centre + Vector2(-26, 6), centre + Vector2(26, 6),
			Color(0.48, 0.35, 0.21), 8.0, true)
		c.draw_line(centre + Vector2(-30, 28), centre + Vector2(30, 28),
			Color(0.38, 0.27, 0.16), 9.0, true)
		# chute planks angled toward the last shot
		var ang: float = float(t["angle"])
		var chute_dir: Vector2 = Vector2(cos(ang), sin(ang))
		c.draw_line(centre + Vector2(0, -18),
			centre + Vector2(0, -18) + chute_dir * 40.0,
			Color(0.56, 0.41, 0.25), 11.0, true)
		if starved:
			c.draw_arc(centre + Vector2(0, -34), 19.0, 0, TAU, 24,
				Color(1, 1, 1, 0.35), 3.5, true)
			dtext(c, "!", centre + Vector2(0, -34), 34,
				Color(1.0, 0.55, 0.48))
		else:
			draw_boulder(c, centre + Vector2(0, -36), 20.0, seed)
		if flash > 0.0:
			c.draw_circle(centre + Vector2(0, -30), 30.0,
				Color(1.0, 0.88, 0.60, flash * 1.8))
	else:
		# avalanche horn on a carved post
		c.draw_line(centre + Vector2(0, 28), centre + Vector2(0, -12),
			Color(0.40, 0.29, 0.18), 12.0, true)
		draw_boulder(c, centre + Vector2(-18, 22), 13.0, seed)
		draw_boulder(c, centre + Vector2(18, 24), 12.0, seed + 3.0)
		var ang2: float = float(t["angle"])
		var dirn: Vector2 = Vector2(cos(ang2), sin(ang2))
		var mouth: Vector2 = centre + Vector2(0, -24)
		var bell: Vector2 = mouth + dirn * 40.0
		c.draw_line(mouth, bell, Color(0.85, 0.62, 0.28), 13.0, true)
		c.draw_circle(bell, 17.0, Color(0.95, 0.72, 0.32))
		c.draw_circle(bell, 11.0, Color(0.62, 0.42, 0.18))
		c.draw_circle(mouth, 8.0, Color(0.72, 0.50, 0.22))
		if flash > 0.0:
			c.draw_circle(bell, 26.0, Color(0.75, 0.90, 1.0, flash * 1.6))
	# level pips on a backing pill
	if lvl > 1:
		rrect(c, Rect2(centre + Vector2(-26, 32), Vector2(52, 20)), 10,
			Color(0.06, 0.12, 0.18, 0.85))
		for k in lvl:
			c.draw_circle(centre + Vector2(-13.0 + float(k) * 13.0, 42),
				4.5, accent())

func draw_foe(c: Control, foe: Dictionary) -> void:
	var p: Vector2 = foe["p"]
	var kind: int = int(foe["kind"])
	var seed: float = float(foe["seed"])
	var flash: float = float(foe["flash"])
	var pts: Array = path_points()
	var wp: int = mini(int(foe["wp"]), pts.size() - 1)
	var dirn: Vector2 = (pts[wp] as Vector2) - p
	dirn = dirn.normalized() if dirn.length() > 1.0 else Vector2.RIGHT
	var side: Vector2 = dirn.orthogonal()
	var step_phase: float = sin(t_run * 9.0 + seed * 6.0)
	var body_col := Color(0.48, 0.30, 0.44)
	if kind == 1:
		body_col = Color(0.24, 0.52, 0.58)
	elif kind == 3:
		body_col = Color(0.55, 0.36, 0.22)
	if flash > 0.0:
		body_col = body_col.lerp(Color(1, 1, 1), clampf(flash * 4.0, 0.0, 0.75))
	# soft shadow
	c.draw_polygon(ellipse_pts(p + Vector2(0, 20), 24, 9),
		PackedColorArray([Color(0, 0, 0, 0.25)]))
	if kind == 2:
		# armoured ram cart
		var cart := PackedVector2Array([
			p - dirn * 36.0 - side * 24.0, p + dirn * 30.0 - side * 24.0,
			p + dirn * 44.0, p + dirn * 30.0 + side * 24.0,
			p - dirn * 36.0 + side * 24.0])
		c.draw_polygon(cart, PackedColorArray([body_col.darkened(0.1)]))
		c.draw_polyline(PackedVector2Array([cart[0], cart[1], cart[2],
			cart[3], cart[4], cart[0]]), Color(0.24, 0.18, 0.14), 4.0, true)
		for k in 3:
			var plank_c: Vector2 = p + dirn * (-22.0 + float(k) * 20.0)
			c.draw_line(plank_c - side * 21.0, plank_c + side * 21.0,
				Color(0.40, 0.30, 0.20), 6.0, true)
		c.draw_circle(p + dirn * 38.0, 11.0, Color(0.62, 0.60, 0.60))
		for wheel_side in [-1.0, 1.0]:
			for wheel_along in [-24.0, 20.0]:
				var wc: Vector2 = p + dirn * wheel_along \
					+ side * wheel_side * 27.0
				c.draw_circle(wc, 10.0, Color(0.30, 0.22, 0.16))
				c.draw_circle(wc, 4.5, Color(0.62, 0.50, 0.36))
		c.draw_circle(p - dirn * 14.0, 12.0, Color(0.96, 0.78, 0.60))
		c.draw_arc(p - dirn * 14.0, 12.5, PI, TAU, 14,
			Color(0.36, 0.30, 0.34), 7.0, true)
	else:
		# walking raider / climber / shield-bearer
		var lean: float = 7.0 if kind == 1 else 3.0
		var hip: Vector2 = p + dirn * lean * 0.4
		for leg_side in [-1.0, 1.0]:
			var foot: Vector2 = p + side * leg_side * 9.0 \
				+ dirn * step_phase * leg_side * 11.0 + Vector2(0, 20)
			c.draw_line(hip + Vector2(0, 6), foot,
				Color(0.26, 0.24, 0.30), 7.0, true)
		# cloak body
		c.draw_polygon(PackedVector2Array([
			hip + Vector2(0, -26) + dirn * lean,
			hip - side * 17.0 + Vector2(0, 14),
			hip + side * 17.0 + Vector2(0, 14)]),
			PackedColorArray([body_col]))
		# sack of loot on the back
		c.draw_circle(hip - dirn * 15.0 + Vector2(0, -12), 11.0,
			Color(0.78, 0.64, 0.42))
		# hooded head, eyes toward the gate
		var head: Vector2 = hip + Vector2(0, -30) + dirn * lean
		c.draw_circle(head, 12.5, body_col.darkened(0.18))
		c.draw_circle(head + dirn * 4.0, 9.5, Color(0.96, 0.78, 0.60))
		c.draw_circle(head + dirn * 8.0 + side * 4.0, 2.2,
			Color(0.10, 0.08, 0.10))
		c.draw_circle(head + dirn * 8.0 - side * 4.0, 2.2,
			Color(0.10, 0.08, 0.10))
		if kind == 1:
			# rope coil and hook
			c.draw_arc(hip + side * 15.0, 9.0, 0, TAU, 18,
				Color(0.82, 0.70, 0.48), 4.5, true)
			c.draw_arc(head + dirn * 20.0, 8.0, -0.4, 2.4, 12,
				Color(0.62, 0.62, 0.66), 4.0, true)
		elif kind == 3:
			# big round shield facing the towers ahead
			var shield_c: Vector2 = p + dirn * 24.0 + Vector2(0, -8)
			c.draw_circle(shield_c, 24.0, Color(0.58, 0.44, 0.30))
			c.draw_arc(shield_c, 24.0, 0, TAU, 28,
				Color(0.36, 0.26, 0.17), 5.0, true)
			c.draw_arc(shield_c, 15.0, 0, TAU, 24,
				Color(0.72, 0.56, 0.38), 4.0, true)
			c.draw_circle(shield_c, 7.0, Color(0.66, 0.64, 0.64))
	if float(foe["slow_t"]) > 0.0:
		c.draw_arc(p + Vector2(0, -6), 32.0, 0, TAU, 28,
			Color(0.65, 0.88, 1.0, 0.75), 3.5, true)
	# hp bar
	var frac: float = clampf(float(foe["hp"]) / float(foe["maxhp"]), 0.0, 1.0)
	if frac < 0.999:
		var bw3: float = 54.0
		rrect(c, Rect2(p + Vector2(-bw3 * 0.5, -58.0), Vector2(bw3, 9)), 4,
			Color(0, 0, 0, 0.55))
		rrect(c, Rect2(p + Vector2(-bw3 * 0.5 + 1.5, -56.5),
			Vector2(maxf(2.0, (bw3 - 3.0) * frac), 6)), 3,
			Color(0.45, 0.95, 0.55) if frac > 0.35
			else Color(1.0, 0.45, 0.40))

func draw_panel(c: Control) -> void:
	var px: float = panel_x()
	rrect(c, Rect2(px, 104.0, W() - px - 16.0, H() - 120.0), 24,
		panel_col(), Color(1, 1, 1, 0.22), 2)
	dtext(c, "Coins %d" % coins, Vector2(px + 146, 124), 32, accent())
	var bcol: Color = Color(0.88, 0.94, 1.0) if boulders > 0 \
		else Color(1.0, 0.55, 0.5)
	dtext(c, "Boulders ● %d/%d" % [boulders, STOCK_CAP],
		Vector2(px + 146, 150), 27, bcol)
	# cable-car status line
	var status: String = ""
	if car_state == "loading":
		status = "Car loading: %d/%d" % [car_load(), car_capacity()]
	elif car_state == "to_summit":
		status = "Hauling boulders…"
	else:
		status = "Car returning…"
	if msg_t > 0.0:
		dtext(c, msg_text, Vector2(px + 146, 172), 23, Color(1.0, 0.70, 0.62))
	else:
		dtext(c, status, Vector2(px + 146, 172), 23, Color(0.82, 0.93, 1.0))
	# dispatch + car upgrade buttons
	var d_rect: Rect2 = dispatch_rect()
	var can_dispatch: bool = car_state == "loading" and car_load() > 0 \
		and boulders < STOCK_CAP
	rrect(c, d_rect, 16,
		Color(0.16, 0.62, 0.55) if can_dispatch else Color(0.32, 0.38, 0.44),
		Color(1, 1, 1, 0.40), 2)
	dtext(c, "Dispatch %d" % car_load() if car_state == "loading"
		else "Dispatch", d_rect.get_center(), 24, Color(1, 1, 1))
	var cu_rect: Rect2 = car_up_rect()
	var cu_text: String = "Car MAX" if car_lvl >= 3 \
		else "Car⬆ %d" % car_upgrade_cost()
	rrect(c, cu_rect, 16,
		Color(0.20, 0.40, 0.62) if car_lvl < 3 and coins >= car_upgrade_cost()
		else Color(0.32, 0.38, 0.44), Color(1, 1, 1, 0.40), 2)
	var cu_parts: PackedStringArray = cu_text.split(" ")
	dtext(c, cu_parts[0], cu_rect.get_center() + Vector2(0, -16), 25, Color(1, 1, 1))
	dtext(c, cu_parts[1], cu_rect.get_center() + Vector2(0, 16), 25, Color(1, 1, 1))
	# tower cards
	for i in TOWER_TYPES.size():
		var type: String = TOWER_TYPES[i]
		var rect: Rect2 = card_rect(i)
		var cost: int = tower_cost(type)
		var afford: bool = coins >= cost
		var card_col: Color = Color(0.14, 0.28, 0.34)
		if build_type == type:
			card_col = Color(0.20, 0.44, 0.42)
		rrect(c, rect, 18, card_col,
			Color(1.0, 0.90, 0.35) if build_type == type
			else Color(1, 1, 1, 0.30),
			4 if build_type == type else 2)
		draw_card_icon(c, type, rect.position + Vector2(46, 36))
		var name_col: Color = Color(1, 1, 1) if afford \
			else Color(1, 1, 1, 0.45)
		dtext(c, tower_name(type), rect.position + Vector2(174, 18), 26, name_col)
		var desc: String = ""
		match type:
			"slinger": desc = "Free fast stones"
			"rockfall": desc = "Splash — 1 boulder"
			"horn": desc = "Slow pulse, free"
		dtext(c, desc, rect.position + Vector2(168, 42), 20,
			Color(1, 1, 1, 0.92))
		dtext(c, "%d coins" % cost, rect.position + Vector2(168, 63), 23,
			accent() if afford else Color(1.0, 0.72, 0.66))
	# selected tower actions / hint line
	if sel_idx >= 0 and sel_idx < towers.size():
		var t: Dictionary = towers[sel_idx]
		var lvl: int = int(t["lvl"])
		var up_rect: Rect2 = upgrade_rect()
		var up_col: Color = Color(0.16, 0.62, 0.40)
		var up_text: String = "MAX LEVEL"
		if lvl < 3:
			var cost2: int = upgrade_cost(str(t["type"]), lvl)
			up_text = "Upgrade %d" % cost2
			if coins < cost2:
				up_col = Color(0.35, 0.40, 0.45)
		else:
			up_col = Color(0.35, 0.40, 0.45)
		rrect(c, up_rect, 16, up_col, Color(1, 1, 1, 0.35), 2)
		var up_parts: PackedStringArray = up_text.split(" ")
		dtext(c, up_parts[0], up_rect.get_center() + Vector2(0, -17), 26, Color(1, 1, 1))
		dtext(c, up_parts[1], up_rect.get_center() + Vector2(0, 17), 26, Color(1, 1, 1))
		var s_rect: Rect2 = sell_rect()
		rrect(c, s_rect, 16, Color(0.62, 0.34, 0.30),
			Color(1, 1, 1, 0.35), 2)
		dtext(c, "Sell", s_rect.get_center(), 27, Color(1, 1, 1))
	else:
		var hint_line: String = "Pick a tower card"
		if build_type != "":
			hint_line = "Tap a stone pad"
		elif not wave_active and wave < waves_total:
			hint_line = "Build, then start wave"
		dtext(c, hint_line, Vector2(px + 146, 554 + _panel_oy()), 24,
			Color(1, 1, 1, 0.92))
	# start + speed buttons
	var st_rect: Rect2 = start_rect()
	var can_start: bool = not wave_active and wave < waves_total
	rrect(c, st_rect, 18,
		Color(0.16, 0.65, 0.38) if can_start else Color(0.32, 0.38, 0.44),
		Color(1, 1, 1, 0.40), 2)
	var start_text: String = "▶ Wave %d" % (wave + 1)
	if wave_active:
		start_text = "Wave %d…" % wave
	dtext(c, start_text, st_rect.get_center(), 27, Color(1, 1, 1))
	var sp_rect: Rect2 = speed_rect()
	rrect(c, sp_rect, 18, Color(0.20, 0.36, 0.58),
		Color(1, 1, 1, 0.40), 2)
	dtext(c, "%d×" % speed_mult, sp_rect.get_center(), 32, Color(1, 1, 1))

func draw_card_icon(c: Control, type: String, centre: Vector2) -> void:
	if type == "slinger":
		c.draw_circle(centre + Vector2(0, -14), 11.0, Color(0.96, 0.78, 0.60))
		c.draw_arc(centre + Vector2(0, -16), 11.5, PI, TAU, 14,
			Color(0.36, 0.48, 0.30), 6.0, true)
		c.draw_line(centre + Vector2(0, -2), centre + Vector2(0, 18),
			Color(0.72, 0.40, 0.24), 11.0, true)
		var spin: float = t_run * 4.0
		var hand: Vector2 = centre + Vector2(12, -6)
		var stone_p: Vector2 = hand + Vector2(cos(spin), sin(spin)) * 20.0
		c.draw_line(centre + Vector2(0, 0), hand, Color(0.96, 0.78, 0.60), 6.0, true)
		c.draw_line(hand, stone_p, Color(0.92, 0.88, 0.78), 3.5, true)
		c.draw_circle(stone_p, 6.0, Color(0.62, 0.58, 0.52))
	elif type == "rockfall":
		for side in [-1.0, 1.0]:
			c.draw_line(centre + Vector2(side * 26.0, 26.0),
				centre + Vector2(side * 11.0, -10.0),
				Color(0.42, 0.30, 0.18), 9.0, true)
		c.draw_line(centre + Vector2(-22, 8), centre + Vector2(22, 8),
			Color(0.48, 0.35, 0.21), 7.0, true)
		draw_boulder(c, centre + Vector2(0, -22), 18.0, 1.0)
	else:
		c.draw_line(centre + Vector2(-6, 28), centre + Vector2(-6, -8),
			Color(0.40, 0.29, 0.18), 11.0, true)
		c.draw_line(centre + Vector2(-6, -14), centre + Vector2(24, -22),
			Color(0.85, 0.62, 0.28), 12.0, true)
		c.draw_circle(centre + Vector2(28, -23), 15.0, Color(0.95, 0.72, 0.32))
		c.draw_circle(centre + Vector2(28, -23), 9.5, Color(0.62, 0.42, 0.18))
		c.draw_arc(centre + Vector2(28, -23), 24.0, -0.9, 0.9, 16,
			Color(0.65, 0.88, 1.0, 0.8), 4.0, true)

func selftest_step(i: int) -> void:
	if finished:
		return
	# Bot: rockfall + slinger + horn on the early switchbacks, keep
	# the boulder supply flowing (dispatch a decent load, or a small
	# one when the stockpile is nearly dry), then keep building,
	# upgrade the car once, and upgrade towers with spare coins.
	if car_state == "loading" and i > 5:
		if car_load() >= car_capacity() \
				or (boulders <= 1 and car_load() >= 2) \
				or (boulders <= 3 and car_load() >= 3):
			press(dispatch_rect().get_center())
	if i == 1:
		bot_build("rockfall", 0)
		return
	if i == 2:
		bot_build("slinger", 1)
		return
	if i == 3:
		bot_build("horn", 3)
		return
	if i == 4:
		press(speed_rect().get_center())
		return
	if i == 5:
		press(start_rect().get_center())
		return
	if i < 14 or i % 9 != 0:
		return
	if not wave_active and wave < waves_total:
		press(start_rect().get_center())
		return
	if car_lvl == 1 and coins >= 170:
		press(car_up_rect().get_center())
		return
	var spots: Array = [6, 2, 7, 4, 8, 5, 10, 9, 11]
	var want: Array = ["horn", "rockfall", "slinger", "slinger",
		"rockfall", "horn", "rockfall", "slinger", "slinger"]
	for k in spots.size():
		var pad: int = int(spots[k])
		if tower_at_pad(pad) < 0:
			if bot_build(str(want[k]), pad):
				return
			if bot_build("slinger", pad):
				return
			break
	# otherwise upgrade the weakest tower we can afford
	for t_v in towers:
		var t: Dictionary = t_v
		if int(t["lvl"]) < 3 \
				and coins >= upgrade_cost(str(t["type"]), int(t["lvl"])):
			press(t["centre"])
			press(upgrade_rect().get_center())
			return

func bot_build(type: String, pad: int) -> bool:
	if coins < tower_cost(type) or tower_at_pad(pad) >= 0:
		return false
	var idx: int = TOWER_TYPES.find(type)
	press(card_rect(idx).get_center())
	press(pad_points()[pad])
	return tower_at_pad(pad) >= 0

# Menu motif (extracted verbatim from core draw_menu_art, "mountainpass" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	center.y += 30
	# switchback pass: rockfall tower below, cable car
	# hauling boulders up to the summit stockpile
	var mpd_panel := Rect2(center + Vector2(-196, -152),
		Vector2(392, 304))
	rrect(c, mpd_panel, 30, Color(0.42, 0.52, 0.46))
	# snow peaks along the top
	for mpd_k in 3:
		var mpd_px: float = -104.0 + float(mpd_k) * 104.0
		var mpd_ph: float = 82.0 + float(mpd_k % 2) * 20.0
		c.draw_polygon(PackedVector2Array([
			center + Vector2(mpd_px - 88, -38),
			center + Vector2(mpd_px, -38 - mpd_ph),
			center + Vector2(mpd_px + 88, -38)]),
			PackedColorArray([Color(0.30, 0.38, 0.46)]))
		c.draw_polygon(PackedVector2Array([
			center + Vector2(mpd_px - 30, -38 - mpd_ph + 38),
			center + Vector2(mpd_px, -38 - mpd_ph),
			center + Vector2(mpd_px + 30, -38 - mpd_ph + 38),
			center + Vector2(mpd_px + 10, -38 - mpd_ph + 28),
			center + Vector2(mpd_px, -38 - mpd_ph + 40),
			center + Vector2(mpd_px - 12, -38 - mpd_ph + 27)]),
			PackedColorArray([Color(0.94, 0.97, 1.0)]))
	# slope shading
	c.draw_polygon(PackedVector2Array([
		center + Vector2(-196, 30), center + Vector2(-30, -6),
		center + Vector2(196, 44), center + Vector2(196, 152),
		center + Vector2(-196, 152)]),
		PackedColorArray([Color(0.34, 0.48, 0.38, 0.65)]))
	# pines on the slopes
	for mpd_k2 in 9:
		var mpd_tx: float = -176.0 + float(mpd_k2) * 44.0 \
			+ (18.0 if mpd_k2 % 2 == 0 else -8.0)
		var mpd_ty: float = 128.0 - float(mpd_k2 % 3) * 44.0
		c.draw_line(center + Vector2(mpd_tx, mpd_ty),
			center + Vector2(mpd_tx, mpd_ty - 10),
			Color(0.32, 0.22, 0.14), 5.0, true)
		for mpd_layer in 3:
			var mpd_lw: float = 26.0 - float(mpd_layer) * 6.0
			var mpd_ly: float = mpd_ty - 8.0 \
				- float(mpd_layer) * 14.0
			c.draw_polygon(PackedVector2Array([
				center + Vector2(mpd_tx - mpd_lw * 0.5, mpd_ly),
				center + Vector2(mpd_tx, mpd_ly - 22),
				center + Vector2(mpd_tx + mpd_lw * 0.5, mpd_ly)]),
				PackedColorArray([Color(0.14, 0.38, 0.26)]))
	# switchback road climbing to the summit gate
	var mpd_road: Array = [Vector2(-188, 112), Vector2(-36, 118),
		Vector2(34, 72), Vector2(-118, 40), Vector2(-158, -4),
		Vector2(42, -32), Vector2(112, -68), Vector2(188, -76)]
	for mpd_pass in 2:
		var mpd_w: float = 42.0 if mpd_pass == 0 else 33.0
		var mpd_col := Color(0.42, 0.36, 0.28) if mpd_pass == 0 \
			else Color(0.76, 0.66, 0.50)
		for mpd_k3 in range(1, mpd_road.size()):
			c.draw_line(center + (mpd_road[mpd_k3 - 1] as Vector2),
				center + (mpd_road[mpd_k3] as Vector2),
				mpd_col, mpd_w, true)
		for mpd_p in mpd_road:
			c.draw_circle(center + (mpd_p as Vector2),
				mpd_w * 0.5, mpd_col)
	# raiders climbing the lower switchback
	for mpd_k4 in 3:
		var mpd_rp: Vector2 = center + Vector2(
			-150.0 + float(mpd_k4) * 52.0,
			112.0 - float(mpd_k4) * 4.0
			+ sin(time_alive * 7.0 + float(mpd_k4) * 2.0) * 2.0)
		c.draw_polygon(PackedVector2Array([
			mpd_rp + Vector2(0, -20), mpd_rp + Vector2(-13, 12),
			mpd_rp + Vector2(13, 12)]),
			PackedColorArray([Color(0.48, 0.30, 0.44)]))
		c.draw_circle(mpd_rp + Vector2(3, -24), 8.5,
			Color(0.96, 0.78, 0.60))
		c.draw_circle(mpd_rp + Vector2(-11, -12), 8.0,
			Color(0.78, 0.64, 0.42))
	# summit gate at the road's end
	var mpd_gate: Vector2 = center + Vector2(164, -78)
	for mpd_gside in [-1.0, 1.0]:
		rrect(c, Rect2(mpd_gate + Vector2(-16,
			mpd_gside * 34.0 - 20.0), Vector2(32, 40)), 6,
			Color(0.56, 0.54, 0.52), Color(0.34, 0.33, 0.32), 3)
		c.draw_polygon(PackedVector2Array([
			mpd_gate + Vector2(-21, mpd_gside * 34.0 - 20.0),
			mpd_gate + Vector2(0, mpd_gside * 34.0 - 36.0),
			mpd_gate + Vector2(21, mpd_gside * 34.0 - 20.0)]),
			PackedColorArray([Color(0.62, 0.30, 0.24)]))
	c.draw_polygon(PackedVector2Array([
		mpd_gate + Vector2(-4, -56),
		mpd_gate + Vector2(-36, -49 + sin(time_alive * 6.0) * 3.0),
		mpd_gate + Vector2(-4, -40)]),
		PackedColorArray([accent()]))
	# rockfall tower on a pad below the road, boulder cradled
	var mpd_tower: Vector2 = center + Vector2(-88, 66)
	c.draw_circle(mpd_tower + Vector2(0, 24), 29.0,
		Color(0.62, 0.60, 0.56))
	for mpd_tside in [-1.0, 1.0]:
		c.draw_line(mpd_tower + Vector2(mpd_tside * 26.0, 26.0),
			mpd_tower + Vector2(mpd_tside * 11.0, -18.0),
			Color(0.42, 0.30, 0.18), 9.0, true)
	c.draw_line(mpd_tower + Vector2(-22, 4),
		mpd_tower + Vector2(22, 4), Color(0.48, 0.35, 0.21), 7.0, true)
	c.draw_circle(mpd_tower + Vector2(0, -32), 19.0,
		Color(0.52, 0.50, 0.50))
	c.draw_arc(mpd_tower + Vector2(0, -32), 19.0, 0, TAU, 24,
		Color(0.30, 0.29, 0.30), 3.5, true)
	c.draw_circle(mpd_tower + Vector2(-6, -38), 6.5,
		Color(0.68, 0.66, 0.66))
	# avalanche horn on the far slope
	var mpd_horn: Vector2 = center + Vector2(96, 30)
	c.draw_line(mpd_horn + Vector2(0, 26), mpd_horn + Vector2(0, -10),
		Color(0.40, 0.29, 0.18), 11.0, true)
	c.draw_line(mpd_horn + Vector2(-16, -18),
		mpd_horn + Vector2(18, -26), Color(0.85, 0.62, 0.28), 12.0, true)
	c.draw_circle(mpd_horn + Vector2(22, -27), 15.0,
		Color(0.95, 0.72, 0.32))
	c.draw_circle(mpd_horn + Vector2(22, -27), 9.0,
		Color(0.62, 0.42, 0.18))
	c.draw_arc(mpd_horn + Vector2(22, -27), 26.0, -0.9, 0.9, 16,
		Color(0.65, 0.88, 1.0, 0.8), 4.0, true)
	# cable from valley to summit, car hauling boulders up
	var mpd_valley: Vector2 = center + Vector2(-160, 124)
	var mpd_summit: Vector2 = center + Vector2(148, -120)
	var mpd_mid: Vector2 = mpd_valley.lerp(mpd_summit, 0.5) \
		+ Vector2(0, 16)
	for mpd_off in [-4.0, 4.0]:
		c.draw_polyline(PackedVector2Array([
			mpd_valley + Vector2(0, mpd_off),
			mpd_mid + Vector2(0, mpd_off),
			mpd_summit + Vector2(0, mpd_off)]),
			Color(0.14, 0.15, 0.18, 0.9), 3.5, true)
	for mpd_st in [mpd_valley, mpd_summit]:
		c.draw_line(mpd_st + Vector2(-13, 26), mpd_st,
			Color(0.30, 0.24, 0.18), 7.0, true)
		c.draw_line(mpd_st + Vector2(13, 26), mpd_st,
			Color(0.30, 0.24, 0.18), 7.0, true)
		c.draw_circle(mpd_st, 11.0, Color(0.24, 0.24, 0.28))
		c.draw_circle(mpd_st, 5.0, accent2())
	# summit stockpile
	for mpd_k5 in 5:
		var mpd_row: int = 0 if mpd_k5 < 3 else 1
		var mpd_col_i: int = mpd_k5 if mpd_k5 < 3 else mpd_k5 - 3
		c.draw_circle(mpd_summit + Vector2(
			-58.0 + float(mpd_col_i) * 22.0,
			34.0 - float(mpd_row) * 20.0), 12.0,
			Color(0.52, 0.50, 0.50))
		c.draw_arc(mpd_summit + Vector2(
			-58.0 + float(mpd_col_i) * 22.0,
			34.0 - float(mpd_row) * 20.0), 12.0, 0, TAU, 18,
			Color(0.30, 0.29, 0.30), 3.0, true)
	# the car, swaying gently on the cable
	var mpd_car_t: float = 0.62 + sin(time_alive * 0.55) * 0.05
	var mpd_car: Vector2 = mpd_valley.lerp(mpd_summit, mpd_car_t) \
		+ Vector2(0, sin(mpd_car_t * PI) * 16.0)
	c.draw_line(mpd_car, mpd_car + Vector2(0, 26),
		Color(0.20, 0.20, 0.24), 6.0, true)
	c.draw_circle(mpd_car, 8.0, Color(0.24, 0.24, 0.28))
	rrect(c, Rect2(mpd_car + Vector2(-32, 26), Vector2(64, 48)),
		11, Color(0.84, 0.36, 0.24), Color(0.42, 0.16, 0.12), 3)
	rrect(c, Rect2(mpd_car + Vector2(-32, 26), Vector2(64, 14)),
		7, Color(0.96, 0.94, 0.90))
	for mpd_k6 in 4:
		c.draw_circle(mpd_car + Vector2(
			-20.0 + float(mpd_k6 % 3) * 18.0,
			58.0 - float(mpd_k6 / 3) * 15.0), 9.5,
			Color(0.52, 0.50, 0.50))
		c.draw_arc(mpd_car + Vector2(
			-20.0 + float(mpd_k6 % 3) * 18.0,
			58.0 - float(mpd_k6 / 3) * 15.0), 9.5, 0, TAU, 16,
			Color(0.30, 0.29, 0.30), 2.5, true)
	rrect(c, mpd_panel, 30, Color(0, 0, 0, 0),
		Color(0.12, 0.24, 0.20), 8)
