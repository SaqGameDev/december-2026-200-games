# Library Archive Defense — landscape tower defense between the
# shelf aisles. Silverfish, booklice, carpet beetles and clothes
# moths crawl down three aisles toward the rare-books vault.
# Reading lamps are the towers: they do not shoot, they shine —
# pests inside the light pool burn and slow, but a lamp that burns
# too long overheats and cuts out, so switching lamps off to cool
# is part of the defence. Bookmark traps laid on an aisle stick
# the first pests that cross them fast; bookends block an aisle
# until chewed through. Moths fly over traps and bookends but are
# dazzled by lamplight; beetles shrug off half the light.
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
	var eco := _round_int(cf, "stamps", 0, 100000)
	var liv := _round_int(cf, "books", 1, 99)
	var kil := _round_int(cf, "kills", 0, 100000)
	var leak := _round_int(cf, "leaks", 0, 100000)
	var trap := _round_int(cf, "trapped", 0, 100000)
	var oh := _round_int(cf, "overheats", 0, 100000)
	var raw_l: Variant = cf.get_value("round", "lamps", null)
	var raw_i: Variant = cf.get_value("round", "items", null)
	if lvl == -9999 or wv == -9999 or scr == -9999 or eco == -9999 \
			or liv == -9999 or kil == -9999 or leak == -9999 \
			or trap == -9999 or oh == -9999 or not (raw_l is Array) \
			or (raw_l as Array).size() > 16 or not (raw_i is Array) \
			or (raw_i as Array).size() > 60 \
			or wv >= 8 + mini(lvl - 1, 2):
		return {}
	var lamps_s: Array = []
	var seen := {}
	for e_v in raw_l:
		if not (e_v is Array) or (e_v as Array).size() != 6:
			return {}
		var e: Array = e_v
		var pad := _round_eint(e, 0, 0, 15)
		var llvl := _round_eint(e, 1, 1, 3)
		var inv := _round_eint(e, 2, 0, 100000)
		var heat_v := _round_efloat(e, 3, 0.0, 100.0)
		var sw := _round_eint(e, 4, 0, 1)
		var oh_t := _round_efloat(e, 5, 0.0, 10.0)
		if pad == -9999 or llvl == -9999 or inv == -9999 \
				or heat_v == -99999.0 or sw == -9999 or oh_t == -99999.0 \
				or seen.has(pad):
			return {}
		seen[pad] = true
		lamps_s.append([pad, llvl, inv, heat_v, sw, oh_t])
	var items_s: Array = []
	for e_v in raw_i:
		if not (e_v is Array) or (e_v as Array).size() != 6:
			return {}
		var e: Array = e_v
		var lane := _round_eint(e, 1, 0, 2)
		var x := _round_efloat(e, 2, 120.0, 850.0)
		var chg := _round_eint(e, 3, 0, 3)
		var hp_v := _round_efloat(e, 4, 0.0, 280.0)
		var inv := _round_eint(e, 5, 0, 100000)
		if lane == -9999 or x == -99999.0 or chg == -9999 \
				or hp_v == -99999.0 or inv == -9999 \
				or not (e[0] is String) \
				or not ["trap", "bookend"].has(e[0]):
			return {}
		items_s.append([e[0], lane, x, chg, hp_v, inv])
	return {"level": lvl, "wave": wv, "score": scr, "stamps": eco,
		"books": liv, "kills": kil, "leaks": leak, "trapped": trap,
		"overheats": oh, "lamps": lamps_s, "items": items_s}

func _round_save() -> void:
	if not _round_active or wave_active or finished:
		return
	if wave == 0 and score == 0 and lamps.is_empty() and items.is_empty() \
			and stamps == 280 + 30 * mini(level, 10) and books == 10:
		return
	var lamps_s: Array = []
	for l in lamps:
		lamps_s.append([int(l["pad"]), int(l["lvl"]), int(l["invested"]),
			float(l["heat"]), 1 if bool(l["switch_on"]) else 0,
			float(l["overheat_t"])])
	var items_s: Array = []
	for it in items:
		items_s.append([str(it["kind"]), int(it["lane"]), float(it["x"]),
			int(it["charges"]), float(it["hp"]), int(it["invested"])])
	var cf := ConfigFile.new()
	cf.set_value("round", "v", 1)
	cf.set_value("round", "level", level)
	cf.set_value("round", "wave", wave)
	cf.set_value("round", "score", score)
	cf.set_value("round", "stamps", stamps)
	cf.set_value("round", "books", books)
	cf.set_value("round", "kills", kills)
	cf.set_value("round", "leaks", leaks)
	cf.set_value("round", "trapped", trapped)
	cf.set_value("round", "overheats", overheats)
	cf.set_value("round", "lamps", lamps_s)
	cf.set_value("round", "items", items_s)
	cf.save("user://round.cfg")

func _round_apply(sv: Dictionary) -> void:
	wave = int(sv["wave"])
	score = int(sv["score"])
	stamps = int(sv["stamps"])
	books = int(sv["books"])
	kills = int(sv["kills"])
	leaks = int(sv["leaks"])
	trapped = int(sv["trapped"])
	overheats = int(sv["overheats"])
	lamps.clear()
	var pads: Array = pad_points()
	for e in sv["lamps"]:
		var pad := int(e[0])
		if pad >= pads.size() or lamp_at_pad(pad) >= 0:
			continue
		lamps.append({"pad": pad, "centre": pads[pad], "lvl": int(e[1]),
			"invested": int(e[2]), "heat": float(e[3]),
			"switch_on": int(e[4]) == 1, "overheat_t": float(e[5]),
			"burning": false})
	items.clear()
	for e in sv["items"]:
		items.append({"kind": str(e[0]), "lane": int(e[1]),
			"x": float(e[2]), "charges": int(e[3]), "hp": float(e[4]),
			"maxhp": 280.0, "invested": int(e[5]), "flash": 0.0})
	sel_lamp = -1
	sel_item = -1
	build_type = ""
	banner_text = "Resumed — wave %d next" % (wave + 1)
	banner_t = 2.0

const BUILD_TYPES: Array = ["lamp", "trap", "bookend"]
const LANE_Y: Array = [235.0, 395.0, 555.0]
const PAD_ROWS: Array = [155.0, 315.0, 475.0, 650.0]
const PAD_COLS: Array = [190.0, 400.0, 610.0, 820.0]
const VAULT_X := 892.0

var stamps: int = 310  # L1 start; Patch 5: 280+30*mini(L,10) in reset
var books: int = 10
var wave: int = 0
var waves_total: int = 8
var wave_active: bool = false
var spawn_queue: Array = []
var spawn_t: float = 0.0
var speed_mult: int = 1
var lamps: Array = []   # {pad, centre, lvl, invested, heat, switch_on, overheat_t, burning}
var items: Array = []   # {kind, lane, x, charges, hp, maxhp, invested, flash}
var foes: Array = []    # {kind, lane, x, hp, maxhp, spd, root_t, flash, seed, chew_t}
var floaters: Array = [] # {p, text, t, col}
var sel_lamp: int = -1
var sel_item: int = -1
var build_type: String = ""
var banner_text: String = ""
var banner_t: float = 0.0
var msg_text: String = ""
var msg_t: float = 0.0
var t_run: float = 0.0
var finished: bool = false
var kills: int = 0
var leaks: int = 0
var trapped: int = 0
var overheats: int = 0

func game_config() -> Dictionary:
	return {
		"title": "Library Archive Defense",
		"subtitle": "Lamps on. Silverfish out.",
		"howto": "Silverfish crawl down the three shelf aisles toward the rare-books vault. Tap a card, then tap a reading desk or an aisle to build. Survive every wave.\n\nReading lamps shine a pool of light: pests inside it burn and slow down, but a lamp that burns too long overheats and cuts out. Tap a lamp and use Switch to rest it before it overheats. Bookmark traps laid on an aisle stick pests fast, and bookends block an aisle until chewed through.\n\nMoths fly over traps and bookends but are dazzled by lamplight. Carpet beetles shrug off half the light — trap and block them. Overlapping pools do not burn brighter, so upgrade a lamp for a hotter pool rather than crowding desks. Tap a lamp to upgrade or sell it.",
		"hint": "Build lamps, trap the aisles",
		"motif": "libraryarchive",
		"has_levels": true,
		"bg_top": Color(0.078, 0.125, 0.122), "bg_bot": Color(0.165, 0.114, 0.086),
		"accent": Color(1.0, 0.722, 0.302), "accent2": Color(0.498, 0.831, 0.757),
		"panel": Color(0.075, 0.110, 0.102, 0.95),
	}

# ---------------------------------------------------------------- layout
func panel_x() -> float:
	return W() - 308.0

func pad_points() -> Array:
	var pts: Array = []
	for row in PAD_ROWS.size():
		for col_i in PAD_COLS.size():
			pts.append(Vector2(float(PAD_COLS[col_i]),
				float(PAD_ROWS[row])))
	return pts

func card_rect(i: int) -> Rect2:
	# Patch6 D: header/cards compressed so upgrade/start rows are 88 visual+hit
	return Rect2(panel_x() + 12.0, 212.0 + float(i) * 92.0 + _panel_oy() * float(i + 1) / 3.0, 268.0, 86.0)

func upgrade_rect() -> Rect2:
	return Rect2(panel_x() + 12.0, 490.0 + _panel_oy(), 120.0, 88.0)

func sell_rect() -> Rect2:
	return Rect2(panel_x() + 138.0, 490.0 + _panel_oy(), 68.0, 88.0)

func switch_rect() -> Rect2:
	return Rect2(panel_x() + 212.0, 490.0 + _panel_oy(), 68.0, 88.0)

func start_rect() -> Rect2:
	return Rect2(panel_x() + 12.0, 608.0 + _panel_oy(), 180.0, 88.0)

func speed_rect() -> Rect2:
	return Rect2(panel_x() + 200.0, 608.0 + _panel_oy(), 80.0, 88.0)

func lane_at(pos: Vector2) -> int:
	for lane in LANE_Y.size():
		if absf(pos.y - float(LANE_Y[lane])) <= 44.0:
			return lane
	return -1

func hash01(n: float) -> float:
	var v: float = sin(n * 12.9898) * 43758.5453
	return v - floor(v)

# ---------------------------------------------------------------- economy
func build_cost(type: String) -> int:
	match type:
		"lamp": return 70
		"trap": return 25
		"bookend": return 40
	return 70

func build_name(type: String) -> String:
	match type:
		"lamp": return "Reading Lamp"
		"trap": return "Bookmark Trap"
		"bookend": return "Bookend"
	return type

# Patch Pass 4 (worker F perf): const tables instead of an array
# literal allocated on every call (lamp_radius/dps run per foe x lamp
# per substep). Values unchanged.
const LAMP_RADIUS: Array = [158.0, 178.0, 198.0]
const LAMP_DPS: Array = [30.0, 46.0, 66.0]
const LAMP_HEAT_RATE: Array = [15.0, 13.0, 11.0]

func lamp_radius(lvl: int) -> float:
	return float(LAMP_RADIUS[lvl - 1])

func lamp_dps(lvl: int) -> float:
	return float(LAMP_DPS[lvl - 1])

func lamp_heat_rate(lvl: int) -> float:
	return float(LAMP_HEAT_RATE[lvl - 1])

func upgrade_cost(lvl: int) -> int:
	return 60 if lvl == 1 else 95

func reset_game() -> void:
	var _sv := _round_take()
	if not _sv.is_empty():
		level = int(_sv["level"])
	_round_active = false
	# Patch Pass 5: was 300+10L. L1 unchanged (310); higher levels
	# start richer (L5 430, L10+ 580) to match foe scaling.
	stamps = 280 + 30 * mini(level, 10)
	books = 10
	wave = 0
	waves_total = 8 + mini(level - 1, 2)
	wave_active = false
	spawn_queue.clear()
	spawn_t = 0.0
	speed_mult = 1
	lamps.clear()
	items.clear()
	foes.clear()
	floaters.clear()
	sel_lamp = -1
	sel_item = -1
	build_type = ""
	banner_text = ""
	banner_t = 0.0
	msg_text = ""
	msg_t = 0.0
	t_run = 0.0
	finished = false
	kills = 0
	leaks = 0
	trapped = 0
	overheats = 0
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

func lamp_at_pad(pad: int) -> int:
	for i in lamps.size():
		if int(lamps[i]["pad"]) == pad:
			return i
	return -1

func build_lamp(pad: int) -> bool:
	var cost: int = build_cost("lamp")
	if stamps < cost:
		show_msg("Not enough stamps.")
		sfx("fail", 0.9)
		return false
	if lamp_at_pad(pad) >= 0:
		return false
	stamps -= cost
	var centre: Vector2 = pad_points()[pad]
	lamps.append({"pad": pad, "centre": centre, "lvl": 1,
		"invested": cost, "heat": 0.0, "switch_on": true,
		"overheat_t": 0.0, "burning": false})
	sel_lamp = lamps.size() - 1
	sel_item = -1
	build_type = ""
	burst(centre + Vector2(0, -18), accent(), 16, 220.0)
	sfx("pop", 1.05)
	buzz(15)
	return true

func build_item(kind: String, lane: int, x: float) -> bool:
	var cost: int = build_cost(kind)
	if stamps < cost:
		show_msg("Not enough stamps.")
		sfx("fail", 0.9)
		return false
	var bx: float = clampf(x, 120.0, 850.0)
	for it_v in items:
		var it: Dictionary = it_v
		if int(it["lane"]) == lane and absf(float(it["x"]) - bx) < 72.0:
			show_msg("Too close to the last one.")
			sfx("fail", 0.9)
			return false
	stamps -= cost
	items.append({"kind": kind, "lane": lane, "x": bx,
		"charges": 3, "hp": 280.0, "maxhp": 280.0,
		"invested": cost, "flash": 0.0})
	sel_item = items.size() - 1
	sel_lamp = -1
	build_type = ""
	burst(Vector2(bx, float(LANE_Y[lane])), accent2(), 14, 200.0)
	sfx("pop", 0.85)
	buzz(15)
	return true

func start_wave() -> void:
	if wave_active or finished or wave >= waves_total:
		return
	wave += 1
	wave_active = true
	spawn_queue.clear()
	# Patch Pass 5: count bonus was mini(level, 10) (L10+ +10/wave);
	# now +1 at L1 (unchanged), +3 at L5, +6 at L10, capped +7.
	var count: int = 9 + wave * 2 + mini(1 + level / 2, 7)
	for i in count:
		var kind: int = 0
		var roll: float = rng.randf()
		if wave >= 4 and roll > 0.87:
			kind = 3
		elif wave >= 3 and roll > 0.76:
			kind = 2
		elif wave >= 2 and roll > 0.55:
			kind = 1
		spawn_queue.append(kind)
	spawn_t = 0.35
	show_banner("Wave %d in the aisles!" % wave)
	sfx("select", 0.85)

func spawn_foe(kind: int) -> void:
	# Patch Pass 4 balance: wave HP factor 0.28 -> 0.24. (Worker F:
	# the comment must not sit before the line-continuation backslash
	# -- that was a parse error hanging self-test/probe to timeout.)
	# Patch Pass 5: level HP factor 0.15 -> 0.05 (L5 x1.60 -> x1.20,
	# L10+ x2.35 -> x1.45; L1 unchanged) -- high-level cliff fix.
	var hp_mul: float = (1.0 + float(wave - 1) * 0.24) \
		* (1.0 + float(mini(level - 1, 9)) * 0.05)
	var hp: float = 55.0
	var spd: float = 56.0
	if kind == 1:
		hp = 26.0
		spd = 94.0
	elif kind == 2:
		hp = 250.0  # Patch Pass 4: beetle was 330 (wave-3 wall)
		spd = 31.0
	elif kind == 3:
		hp = 72.0
		spd = 67.0
	hp *= hp_mul
	foes.append({"kind": kind, "lane": rng.randi_range(0, 2),
		"x": 18.0, "hp": hp, "maxhp": hp,
		"spd": spd * rng.randf_range(0.92, 1.08),
		"root_t": 0.0, "flash": 0.0, "seed": rng.randf() * 10.0,
		"chew_t": 0.0})

func foe_pos(foe: Dictionary) -> Vector2:
	var wig: float = sin(t_run * 5.0 + float(foe["seed"]) * 6.0) * 9.0
	if int(foe["kind"]) == 3:
		wig = sin(t_run * 3.2 + float(foe["seed"]) * 6.0) * 16.0
	return Vector2(float(foe["x"]),
		float(LANE_Y[int(foe["lane"])]) + wig)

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
	if sel_lamp >= 0 and sel_lamp < lamps.size():
		var lamp: Dictionary = lamps[sel_lamp]
		if upgrade_rect().has_point(pos):
			var lvl: int = int(lamp["lvl"])
			if lvl < 3:
				var cost: int = upgrade_cost(lvl)
				if stamps >= cost:
					stamps -= cost
					lamp["lvl"] = lvl + 1
					lamp["invested"] = int(lamp["invested"]) + cost
					sfx("levelup", 1.05)
					burst(lamp["centre"], accent(), 22, 280.0)
					floaters.append({"p": (lamp["centre"] as Vector2)
						+ Vector2(0, -62),
						"text": "Lamp level %d!" % (lvl + 1),
						"t": 0.0, "col": Color(1.0, 0.85, 0.4)})
				else:
					show_msg("Not enough stamps.")
					sfx("fail", 0.9)
			return
		if switch_rect().has_point(pos):
			lamp["switch_on"] = not bool(lamp["switch_on"])
			sfx("tap", 1.3 if bool(lamp["switch_on"]) else 0.7)
			floaters.append({"p": (lamp["centre"] as Vector2)
				+ Vector2(104, -62),
				"text": "Lamp on" if bool(lamp["switch_on"])
					else "Lamp resting",
				"t": 0.0, "col": Color(0.85, 0.95, 1.0)})
			return
		if sell_rect().has_point(pos):
			var refund: int = int(round(
				float(int(lamp["invested"])) * 0.7))
			stamps += refund
			burst(lamp["centre"], accent2(), 16, 230.0)
			floaters.append({"p": (lamp["centre"] as Vector2)
				+ Vector2(0, -62), "text": "+%d stamps" % refund,
				"t": 0.0, "col": Color(1.0, 0.9, 0.6)})
			lamps.remove_at(sel_lamp)
			sel_lamp = -1
			sfx("collect", 0.9)
			return
	if sel_item >= 0 and sel_item < items.size():
		if sell_rect().has_point(pos):
			var it: Dictionary = items[sel_item]
			var frac: float = 1.0
			if str(it["kind"]) == "trap":
				frac = float(int(it["charges"])) / 3.0
			else:
				frac = float(it["hp"]) / float(it["maxhp"])
			var refund2: int = int(round(
				float(int(it["invested"])) * 0.6 * frac))
			stamps += refund2
			var ip := Vector2(float(it["x"]),
				float(LANE_Y[int(it["lane"])]))
			burst(ip, accent2(), 14, 210.0)
			floaters.append({"p": ip + Vector2(0, -58),
				"text": "+%d stamps" % refund2, "t": 0.0,
				"col": Color(1.0, 0.9, 0.6)})
			items.remove_at(sel_item)
			sel_item = -1
			sfx("collect", 0.9)
			return
	for i in BUILD_TYPES.size():
		if card_rect(i).has_point(pos):
			var type: String = BUILD_TYPES[i]
			if build_type == type:
				build_type = ""
			else:
				build_type = type
				sel_lamp = -1
				sel_item = -1
			sfx("tap")
			return
	if pos.x >= panel_x():
		return
	# field taps: build, or select what is already there
	if build_type == "lamp":
		var pads: Array = pad_points()
		for pad in pads.size():
			if pos.distance_to(pads[pad]) < 54.0:
				if lamp_at_pad(pad) >= 0:
					sel_lamp = lamp_at_pad(pad)
					sel_item = -1
					build_type = ""
					sfx("tap")
				else:
					build_lamp(pad)
				return
		return
	if build_type == "trap" or build_type == "bookend":
		var lane: int = lane_at(pos)
		if lane >= 0:
			build_item(build_type, lane, pos.x)
		else:
			show_msg("Lay it on an aisle.")
			sfx("fail", 0.9)
		return
	var pads2: Array = pad_points()
	for pad in pads2.size():
		if pos.distance_to(pads2[pad]) < 54.0 \
				and lamp_at_pad(pad) >= 0:
			sel_lamp = lamp_at_pad(pad)
			sel_item = -1
			sfx("tap")
			return
	for i in items.size():
		var it2: Dictionary = items[i]
		var ip2 := Vector2(float(it2["x"]),
			float(LANE_Y[int(it2["lane"])]))
		if pos.distance_to(ip2) < 52.0:
			sel_item = i
			sel_lamp = -1
			sfx("tap")
			return
	sel_lamp = -1
	sel_item = -1

func release(_pos: Vector2) -> void:
	pass

func drag(_pos: Vector2, _rel: Vector2) -> void:
	pass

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

func lamp_lit(lamp: Dictionary) -> bool:
	return bool(lamp["switch_on"]) and float(lamp["overheat_t"]) <= 0.0

func step_sim(dt: float) -> void:
	t_run += dt
	banner_t = maxf(0.0, banner_t - dt)
	msg_t = maxf(0.0, msg_t - dt)
	if wave_active and not spawn_queue.is_empty():
		spawn_t -= dt
		if spawn_t <= 0.0:
			spawn_foe(int(spawn_queue.pop_front()))
			spawn_t = clampf(0.92 - float(wave) * 0.04, 0.52, 0.92)
	# lamplight: burn + slow everything in the pool, build heat
	for lamp_v in lamps:
		var lamp: Dictionary = lamp_v
		lamp["burning"] = false
		if float(lamp["overheat_t"]) > 0.0:
			lamp["overheat_t"] = float(lamp["overheat_t"]) - dt
			lamp["heat"] = maxf(0.0, float(lamp["heat"]) - 34.0 * dt)
			if float(lamp["overheat_t"]) <= 0.0:
				lamp["heat"] = 0.0
				sfx("pop", 1.2)
				floaters.append({"p": (lamp["centre"] as Vector2)
					+ Vector2(0, -62), "text": "Lamp back on",
					"t": 0.0, "col": Color(0.85, 0.95, 1.0)})
	if not foes.is_empty():
		# Patch Pass 4 (worker F perf): resolve lit lamps' centre /
		# radius / dps once per substep instead of per foe x lamp pair
		# (dict lookups + function calls), and early-out on |dx|/|dy|
		# before distance_to. Exact same light_dps/burning result:
		# distance >= |dx| and >= |dy|, so a skipped pair was never
		# in range; max-not-sum is order-independent.
		var lit_lamps: Array = []
		var lit_centres: Array = []
		var lit_radii: Array = []
		var lit_dps: Array = []
		for lamp_v in lamps:
			var lamp2: Dictionary = lamp_v
			if lamp_lit(lamp2):
				var llvl: int = int(lamp2["lvl"])
				lit_lamps.append(lamp2)
				lit_centres.append(lamp2["centre"])
				lit_radii.append(lamp_radius(llvl))
				lit_dps.append(lamp_dps(llvl))
		var dead: Array = []
		for foe_v in foes:
			var foe: Dictionary = foe_v
			var fp: Vector2 = foe_pos(foe)
			var light_dps: float = 0.0
			for li in lit_lamps.size():
				var centre: Vector2 = lit_centres[li]
				var radius: float = float(lit_radii[li])
				if absf(fp.x - centre.x) > radius \
						or absf(fp.y - centre.y) > radius:
					continue
				if centre.distance_to(fp) <= radius:
					(lit_lamps[li] as Dictionary)["burning"] = true
					light_dps = maxf(light_dps, float(lit_dps[li]))
			foe["lit"] = light_dps > 0.0
			if light_dps > 0.0:
				var mul: float = 1.0
				if int(foe["kind"]) == 2:
					mul = 0.5
				elif int(foe["kind"]) == 3:
					mul = 1.6
				foe["hp"] = float(foe["hp"]) - light_dps * mul * dt
				foe["flash"] = 0.08
				if float(foe["hp"]) <= 0.0:
					dead.append(foe)
		for foe_d in dead:
			kill_foe(foe_d)
	# heat bookkeeping after burning is known
	for lamp_v in lamps:
		var lamp3: Dictionary = lamp_v
		if float(lamp3["overheat_t"]) > 0.0:
			continue
		if lamp_lit(lamp3) and bool(lamp3["burning"]):
			lamp3["heat"] = float(lamp3["heat"]) \
				+ lamp_heat_rate(int(lamp3["lvl"])) * dt
			if float(lamp3["heat"]) >= 100.0:
				lamp3["heat"] = 100.0
				lamp3["overheat_t"] = 3.6
				overheats += 1
				sfx("fail", 1.25)
				burst((lamp3["centre"] as Vector2) + Vector2(0, -30),
					Color(0.75, 0.78, 0.82), 18, 190.0)
				floaters.append({"p": (lamp3["centre"] as Vector2)
					+ Vector2(0, -66), "text": "OVERHEATED!",
					"t": 0.0, "col": Color(1.0, 0.55, 0.45)})
		else:
			var cool: float = 30.0 if not bool(lamp3["switch_on"]) \
				else 17.0
			lamp3["heat"] = maxf(0.0, float(lamp3["heat"]) - cool * dt)
	# pests crawl the aisles
	var i: int = foes.size() - 1
	while i >= 0:
		var foe2: Dictionary = foes[i]
		foe2["flash"] = maxf(0.0, float(foe2["flash"]) - dt)
		if float(foe2["root_t"]) > 0.0:
			foe2["root_t"] = float(foe2["root_t"]) - dt
			i -= 1
			continue
		var slow_mul: float = 1.0
		if bool(foe2.get("lit", false)):
			slow_mul = 0.45 if int(foe2["kind"]) == 3 else 0.68
		var prev_x: float = float(foe2["x"])
		var new_x: float = prev_x + float(foe2["spd"]) * slow_mul * dt
		var kind: int = int(foe2["kind"])
		# Worker F perf: track trap-kill removal with a flag instead
		# of foes.has(foe2) below (Array.has deep-compares every foe
		# dictionary). The trap branch is the only removal here.
		var alive: bool = true
		if kind != 3:
			# bookends block: stop and chew
			var blocked: bool = false
			for it_v in items:
				var it: Dictionary = it_v
				if str(it["kind"]) != "bookend" \
						or int(it["lane"]) != int(foe2["lane"]):
					continue
				var stop_x: float = float(it["x"]) - 30.0
				if prev_x <= stop_x and new_x >= stop_x:
					new_x = stop_x
					blocked = true
					it["hp"] = float(it["hp"]) \
						- (26.0 if kind == 2 else 11.0) * dt
					it["flash"] = 0.12
					foe2["chew_t"] = float(foe2["chew_t"]) + dt
					if float(foe2["chew_t"]) > 0.55:
						foe2["chew_t"] = 0.0
						sfx("hit", 1.5)
						burst(Vector2(float(it["x"]) - 16.0,
							float(LANE_Y[int(it["lane"])]) - 8.0),
							Color(0.85, 0.72, 0.50), 5, 130.0)
			# bookmark traps stick whoever crosses them
			if not blocked:
				for it_v2 in items:
					var it2: Dictionary = it_v2
					if str(it2["kind"]) != "trap" \
							or int(it2["lane"]) != int(foe2["lane"]) \
							or int(it2["charges"]) <= 0:
						continue
					var tx: float = float(it2["x"])
					if prev_x < tx and new_x >= tx:
						it2["charges"] = int(it2["charges"]) - 1
						it2["flash"] = 0.25
						foe2["root_t"] = 1.1 if kind == 2 else 2.3
						foe2["hp"] = float(foe2["hp"]) - 14.0
						trapped += 1
						new_x = tx
						sfx("pop", 0.7)
						buzz(20)
						burst(foe_pos(foe2), Color(0.92, 0.35, 0.32),
							14, 210.0)
						floaters.append({"p": Vector2(
							clampf(tx, 150.0, 820.0),
							float(LANE_Y[int(foe2["lane"])]) - 58.0),
							"text": "STUCK!", "t": 0.0,
							"col": Color(1.0, 0.72, 0.62)})
						if float(foe2["hp"]) <= 0.0:
							kill_foe(foe2)
							alive = false
						break
		if alive:
			foe2["x"] = new_x
			if new_x >= VAULT_X:
				var dmg: int = 2 if kind == 2 else 1
				books -= dmg
				leaks += 1
				foes.remove_at(i)  # foe2 is foes[i]; no find() scan
				do_shake(8.0)
				buzz(70)
				sfx("hit", 0.8)
				burst(Vector2(VAULT_X, float(LANE_Y[int(foe2["lane"])])),
					Color(0.95, 0.80, 0.55), 22, 280.0)
				floaters.append({"p": Vector2(796.0,
					float(LANE_Y[int(foe2["lane"])]) - 62.0),
					"text": "-%d book%s" % [dmg, "s" if dmg > 1 else ""],
					"t": 0.0, "col": Color(1.0, 0.55, 0.5)})
				if books <= 0:
					finish(false,
						"The silverfish ate the rare books.\nWaves held: %d of %d"
						% [wave - 1, waves_total])
					return
		i -= 1
	# spent traps and chewed-through bookends are cleared away
	var j: int = items.size() - 1
	while j >= 0:
		var it3: Dictionary = items[j]
		it3["flash"] = maxf(0.0, float(it3["flash"]) - dt)
		var spent: bool = (str(it3["kind"]) == "trap" \
			and int(it3["charges"]) <= 0) \
			or (str(it3["kind"]) == "bookend" \
			and float(it3["hp"]) <= 0.0)
		if spent:
			var ip := Vector2(float(it3["x"]),
				float(LANE_Y[int(it3["lane"])]))
			burst(ip, Color(0.80, 0.70, 0.55), 12, 180.0)
			sfx("bounce", 0.7)
			if sel_item == j:
				sel_item = -1
			elif sel_item > j:
				sel_item -= 1
			items.remove_at(j)
		j -= 1
	var k: int = floaters.size() - 1
	while k >= 0:
		floaters[k]["t"] = float(floaters[k]["t"]) + dt
		if float(floaters[k]["t"]) > 1.1:
			floaters.remove_at(k)
		k -= 1
	# wave cleared?
	if wave_active and spawn_queue.is_empty() and foes.is_empty():
		wave_active = false
		var bonus: int = 24 + wave * 5
		stamps += bonus
		add_score(70 + wave * 20)
		sfx("success", 1.0)
		if wave >= waves_total:
			var win_bonus: int = books * 45 + stamps
			add_score(win_bonus)
			finish(true,
				"The archive is safe and quiet!\nPests stopped: %d  Trapped: %d  Bonus +%d"
				% [kills, trapped, win_bonus])
		else:
			show_banner("Wave %d clear! +%d stamps" % [wave, bonus])
			_round_save()

func kill_foe(foe: Dictionary) -> void:
	var idx: int = foes.find(foe)
	if idx < 0:
		return
	var p: Vector2 = foe_pos(foe)
	var kind: int = int(foe["kind"])
	foes.remove_at(idx)
	kills += 1
	var reward: int = [8, 7, 30, 14][kind]
	var pts: int = [20, 15, 80, 35][kind]
	stamps += reward
	add_score(pts, Vector2(
		clampf(p.x + float(kills % 3 - 1) * 62.0, 130.0, 830.0),
		maxf(150.0, p.y - 54.0)), accent())
	burst(p, Color(0.92, 0.86, 0.70), 16, 240.0)
	sfx("collect", 1.1)

func finish(win: bool, msg: String) -> void:
	if finished:
		return
	finished = true
	_round_finish()
	game_over(win, msg)

func hud_text() -> String:
	return "W%d/%d ♥%d" % [maxi(wave, 1), waves_total, maxi(books, 0)]

# ---------------------------------------------------------------- drawing
func ellipse_pts(centre: Vector2, rx: float, ry: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in 28:
		var a: float = float(i) / 28.0 * TAU
		pts.append(centre + Vector2(cos(a) * rx, sin(a) * ry))
	return pts

func draw_game(c: Control) -> void:
	draw_library(c)
	# lamp light pools under everything that crawls
	for lamp_v in lamps:
		var lamp: Dictionary = lamp_v
		if lamp_lit(lamp):
			var centre: Vector2 = lamp["centre"]
			var r: float = lamp_radius(int(lamp["lvl"]))
			var flicker: float = 0.90 + sin(t_run * 7.0
				+ centre.x * 0.05) * 0.10
			c.draw_circle(centre, r,
				Color(1.0, 0.78, 0.42, 0.13 * flicker))
			c.draw_circle(centre, r * 0.62,
				Color(1.0, 0.82, 0.48, 0.13 * flicker))
			c.draw_arc(centre, r, 0, TAU, 44,
				Color(1.0, 0.80, 0.45, 0.35), 3.0, true)
	for it_i in items.size():
		draw_item(c, items[it_i], it_i)
	draw_desks(c)
	for foe_v in foes:
		draw_foe(c, foe_v)
	draw_vault(c)
	# banner + floaters
	if banner_t > 0.0:
		var bw: float = 470.0
		rrect(c, Rect2(470.0 - bw / 2.0, 118.0, bw, 56.0), 24,
			Color(0, 0, 0, 0.55))
		dtext(c, banner_text, Vector2(470, 146), 29, accent())
	for fl_v in floaters:
		var fl: Dictionary = fl_v
		var t: float = float(fl["t"])
		var col: Color = fl["col"]
		col.a = clampf(1.15 - t, 0.0, 1.0)
		dtext(c, str(fl["text"]),
			(fl["p"] as Vector2) + Vector2(0, -t * 58.0), 27, col)
	draw_panel(c)

func draw_library(c: Control) -> void:
	var w: float = panel_x()
	# wooden floor
	c.draw_rect(Rect2(0, 104, w, H() - 104), Color(0.30, 0.21, 0.14))
	for i in 13:
		var fy: float = 118.0 + float(i) * 48.0
		c.draw_line(Vector2(0, fy), Vector2(w, fy),
			Color(0.24, 0.16, 0.10, 0.7), 3.0, true)
	# shelf bands above, between and below the aisles
	var bands: Array = [[104.0, 191.0], [279.0, 351.0],
		[439.0, 511.0], [599.0, 712.0]]
	var spine_cols: Array = [Color(0.72, 0.28, 0.26),
		Color(0.20, 0.48, 0.52), Color(0.82, 0.58, 0.22),
		Color(0.42, 0.34, 0.66), Color(0.30, 0.56, 0.34),
		Color(0.62, 0.40, 0.24)]
	for b in bands.size():
		var y0: float = float(bands[b][0])
		var y1: float = float(bands[b][1])
		c.draw_rect(Rect2(0, y0, w, y1 - y0), Color(0.20, 0.13, 0.09))
		var rows: int = 1 if y1 - y0 < 90.0 else 2
		for row in rows:
			var shelf_y: float = y0 + (y1 - y0) \
				* float(row + 1) / float(rows)
			var x: float = 8.0
			var n: int = 0
			while x < w - 26.0:
				var bw2: float = 20.0 + hash01(float(b * 131
					+ row * 57 + n * 7)) * 16.0
				var bh: float = (y1 - y0) / float(rows) - 14.0 \
					- hash01(float(n * 13 + b)) * 10.0
				var col: Color = spine_cols[int(hash01(
					float(b * 71 + row * 31 + n * 17)) * 6.0) % 6]
				c.draw_rect(Rect2(x, shelf_y - bh, bw2 - 3.0, bh), col)
				c.draw_line(Vector2(x + 3.0, shelf_y - bh + 12.0),
					Vector2(x + bw2 - 6.0, shelf_y - bh + 12.0),
					Color(1, 1, 1, 0.45), 3.0, true)
				x += bw2
				n += 1
			c.draw_rect(Rect2(0, shelf_y - 5.0, w, 9.0),
				Color(0.38, 0.26, 0.16))
	# aisle carpet runners with brass studs
	for lane in LANE_Y.size():
		var ly: float = float(LANE_Y[lane])
		c.draw_rect(Rect2(0, ly - 42.0, w, 84.0),
			Color(0.36, 0.16, 0.18))
		c.draw_rect(Rect2(0, ly - 34.0, w, 68.0),
			Color(0.43, 0.20, 0.21))
		c.draw_line(Vector2(0, ly - 34.0), Vector2(w, ly - 34.0),
			Color(0.85, 0.66, 0.34), 3.0, true)
		c.draw_line(Vector2(0, ly + 34.0), Vector2(w, ly + 34.0),
			Color(0.85, 0.66, 0.34), 3.0, true)
		for i in 12:
			c.draw_circle(Vector2(46.0 + float(i) * 80.0, ly), 4.0,
				Color(0.85, 0.66, 0.34, 0.55))
		# dark stacks entrance the pests pour from
		c.draw_rect(Rect2(0, ly - 42.0, 52.0, 84.0),
			Color(0.05, 0.04, 0.05))
		c.draw_arc(Vector2(52, ly), 42.0, -PI / 2.0, PI / 2.0, 20,
			Color(0.55, 0.40, 0.24), 6.0, true)
	rrect(c, Rect2(8, 106, 152, 44), 16, Color(0, 0, 0, 0.55))
	dtext(c, "THE STACKS", Vector2(84, 128), 20, accent2())

func draw_desks(c: Control) -> void:
	var pads: Array = pad_points()
	for pad in pads.size():
		var centre: Vector2 = pads[pad]
		# round reading desk in its alcove
		c.draw_circle(centre + Vector2(0, 6), 34.0,
			Color(0, 0, 0, 0.35))
		c.draw_circle(centre, 34.0, Color(0.42, 0.29, 0.18))
		c.draw_arc(centre, 34.0, 0, TAU, 32,
			Color(0.78, 0.60, 0.34), 4.0, true)
		c.draw_circle(centre, 25.0, Color(0.48, 0.34, 0.21))
		var li: int = lamp_at_pad(pad)
		if li < 0:
			if build_type == "lamp":
				var pulse: float = 0.55 + sin(t_run * 6.0) * 0.35
				c.draw_arc(centre, 40.0, 0, TAU, 32,
					Color(1.0, 0.85, 0.45, pulse), 4.0, true)
				dtext(c, "+", centre, 34,
					Color(1.0, 0.90, 0.60, pulse + 0.3))
			continue
		var lamp: Dictionary = lamps[li]
		draw_lamp(c, centre, int(lamp["lvl"]), lamp_lit(lamp), 1.0)
		# heat gauge ring around the desk
		var heat: float = float(lamp["heat"]) / 100.0
		c.draw_arc(centre, 41.0, 0, TAU, 36,
			Color(1, 1, 1, 0.18), 6.0, true)
		if heat > 0.02:
			var hcol: Color = Color(0.45, 0.85, 0.55).lerp(
				Color(0.95, 0.35, 0.28), heat)
			c.draw_arc(centre, 41.0, -PI / 2.0,
				-PI / 2.0 + heat * TAU, 36, hcol, 6.0, true)
		if li == sel_lamp:
			c.draw_arc(centre, 48.0, 0, TAU, 36,
				Color(1.0, 0.92, 0.45), 4.0, true)
			c.draw_arc(centre, lamp_radius(int(lamp["lvl"])), 0, TAU,
				48, Color(1.0, 0.92, 0.45, 0.55), 3.0, true)
		if float(lamp["overheat_t"]) > 0.0:
			rrect(c, Rect2(centre.x - 84, centre.y - 84, 168, 38),
				16, Color(0, 0, 0, 0.62))
			dtext(c, "COOLING %ds" % int(ceil(
				float(lamp["overheat_t"]))),
				centre + Vector2(0, -65), 22, Color(1.0, 0.62, 0.52))
		elif not bool(lamp["switch_on"]):
			rrect(c, Rect2(centre.x - 64, centre.y - 84, 128, 38),
				16, Color(0, 0, 0, 0.62))
			dtext(c, "RESTING", centre + Vector2(0, -65), 22,
				Color(0.82, 0.92, 1.0))
		# level pips
		for p in int(lamp["lvl"]):
			c.draw_circle(centre + Vector2(
				(float(p) - float(int(lamp["lvl"]) - 1) / 2.0) * 18.0,
				52.0), 5.5, accent())

func draw_lamp(c: Control, centre: Vector2, lvl: int, lit: bool,
		sc: float) -> void:
	# brass stem, green banker's shade, warm bulb
	c.draw_circle(centre + Vector2(0, 20.0 * sc), 17.0 * sc,
		Color(0.72, 0.55, 0.28))
	c.draw_line(centre + Vector2(0, 18.0 * sc),
		centre + Vector2(0, -12.0 * sc), Color(0.78, 0.60, 0.32),
		8.0 * sc, true)
	var shade_col: Color = Color(0.16, 0.52, 0.38) if lit \
		else Color(0.13, 0.32, 0.26)
	var shade := PackedVector2Array()
	for i in 17:
		var a: float = PI + float(i) / 16.0 * PI
		shade.append(centre + Vector2(cos(a) * 34.0,
			-12.0 + sin(a) * 24.0) * sc)
	shade.append(centre + Vector2(34, -8) * sc)
	shade.append(centre + Vector2(-34, -8) * sc)
	c.draw_polygon(shade, PackedColorArray([shade_col]))
	c.draw_arc(centre + Vector2(0, -12.0 * sc), 34.0 * sc, PI, TAU,
		24, shade_col.lightened(0.35), 4.0 * sc, true)
	if lit:
		c.draw_circle(centre + Vector2(0, -6.0 * sc), 13.0 * sc,
			Color(1.0, 0.86, 0.52))
		c.draw_circle(centre + Vector2(0, -6.0 * sc), 7.0 * sc,
			Color(1.0, 0.96, 0.82))
	else:
		c.draw_circle(centre + Vector2(0, -6.0 * sc), 9.0 * sc,
			Color(0.55, 0.58, 0.60))
	for p in lvl - 1:
		c.draw_circle(centre + Vector2(
			(-14.0 + float(p) * 28.0) * sc, 34.0 * sc), 5.0 * sc,
			accent())

func draw_item(c: Control, it: Dictionary, it_idx: int) -> void:
	var lane: int = int(it["lane"])
	var p := Vector2(float(it["x"]), float(LANE_Y[lane]))
	var flash: float = float(it["flash"])
	if str(it["kind"]) == "trap":
		# sticky red bookmark ribbon laid across the aisle
		var col: Color = Color(0.82, 0.24, 0.26)
		if flash > 0.0:
			col = col.lightened(0.45)
		var ribbon := PackedVector2Array([
			p + Vector2(-17, -40), p + Vector2(17, -40),
			p + Vector2(17, 40), p + Vector2(0, 24),
			p + Vector2(-17, 40)])
		c.draw_polygon(ribbon, PackedColorArray([col]))
		c.draw_polyline(PackedVector2Array([ribbon[0], ribbon[1],
			ribbon[2], ribbon[3], ribbon[4], ribbon[0]]),
			Color(0.55, 0.14, 0.16), 3.0, true)
		c.draw_line(p + Vector2(0, -32), p + Vector2(0, 16),
			Color(1.0, 0.85, 0.55), 4.0, true)
		c.draw_circle(p + Vector2(0, -26), 6.0,
			Color(1.0, 0.85, 0.55))
		# remaining charges as brass pips
		for ch in int(it["charges"]):
			c.draw_circle(p + Vector2(-14.0 + float(ch) * 14.0, -52.0),
				5.5, accent())
	else:
		# L-shaped bookend with a leaning book, chewed over time
		var frac: float = clampf(float(it["hp"]) / float(it["maxhp"]),
			0.0, 1.0)
		var col2: Color = Color(0.55, 0.42, 0.26)
		if flash > 0.0:
			col2 = col2.lightened(0.4)
		c.draw_rect(Rect2(p.x - 8, p.y - 44, 34, 88), col2)
		c.draw_rect(Rect2(p.x - 8, p.y + 30, 52, 14), col2)
		c.draw_rect(Rect2(p.x - 8, p.y - 44, 34, 88),
			Color(0, 0, 0, 0), false, 3.0)
		# the leaning book it props up
		var lean: float = -0.22
		var book_c: Vector2 = p + Vector2(44, -6)
		var corners: Array = [Vector2(-13, -38), Vector2(13, -38),
			Vector2(13, 38), Vector2(-13, 38)]
		var pts := PackedVector2Array()
		for cv in corners:
			pts.append(book_c + (cv as Vector2).rotated(lean))
		c.draw_polygon(pts, PackedColorArray([Color(0.24, 0.48, 0.52)]))
		c.draw_line(book_c + Vector2(-13, -20).rotated(lean),
			book_c + Vector2(13, -20).rotated(lean),
			Color(1, 1, 1, 0.6), 3.0, true)
		# chew marks + hp bar
		if frac < 0.99:
			for m in 3:
				var mp: Vector2 = p + Vector2(-8,
					-28.0 + float(m) * 26.0)
				c.draw_circle(mp, 7.0, Color(0.43, 0.20, 0.21))
			rrect(c, Rect2(p.x - 30, p.y - 64, 84, 13), 6,
				Color(0, 0, 0, 0.55))
			rrect(c, Rect2(p.x - 28, p.y - 62, 80.0 * frac, 9), 5,
				Color(0.55, 0.88, 0.55) if frac > 0.35
				else Color(0.95, 0.45, 0.40))
	if it_idx == sel_item:  # was items.find(it): deep-compare scan
		c.draw_arc(p, 56.0, 0, TAU, 32, Color(1.0, 0.92, 0.45), 4.0, true)

func draw_vault(c: Control) -> void:
	# rare-books vault cabinet guarding the right end of the aisles
	var vx: float = VAULT_X + 6.0
	rrect(c, Rect2(vx, 150, 58, 470), 16, Color(0.24, 0.16, 0.10),
		Color(0.85, 0.66, 0.34), 4)
	for row in 5:
		var sy: float = 196.0 + float(row) * 92.0
		for b in 3:
			var col: Color = [Color(0.72, 0.28, 0.26),
				Color(0.85, 0.66, 0.30),
				Color(0.30, 0.52, 0.48)][(b + row) % 3]
			c.draw_rect(Rect2(vx + 8.0 + float(b) * 15.0, sy - 58.0,
				12.0, 58.0), col)
			c.draw_line(Vector2(vx + 10.0 + float(b) * 15.0, sy - 46.0),
				Vector2(vx + 18.0 + float(b) * 15.0, sy - 46.0),
				Color(1, 1, 1, 0.7), 2.5, true)
		c.draw_rect(Rect2(vx + 4, sy, 50, 8), Color(0.42, 0.30, 0.18))
	# glass shine + heart badge with the books left
	c.draw_line(Vector2(vx + 12, 600), Vector2(vx + 40, 180),
		Color(1, 1, 1, 0.16), 10.0, true)
	c.draw_circle(Vector2(vx + 29, 128), 30.0, Color(0, 0, 0, 0.55))
	c.draw_polygon(heart_points(Vector2(vx + 29, 128), 20.0),
		PackedColorArray([Color(0.95, 0.40, 0.42)]))
	dtext(c, str(maxi(books, 0)), Vector2(vx + 29, 129), 24,
		Color.WHITE)

func draw_foe(c: Control, foe: Dictionary) -> void:
	var p: Vector2 = foe_pos(foe)
	var kind: int = int(foe["kind"])
	var flash: float = float(foe["flash"])
	var rooted: bool = float(foe["root_t"]) > 0.0
	var wig: float = sin(t_run * 14.0 + float(foe["seed"]) * 9.0)
	if rooted:
		wig = sin(t_run * 30.0 + float(foe["seed"]) * 9.0)
	c.draw_polygon(ellipse_pts(p + Vector2(0, 16), 26.0, 8.0),
		PackedColorArray([Color(0, 0, 0, 0.30)]))
	if kind == 0:
		# silverfish: tapered segmented body, three tail filaments
		var body: Color = Color(0.78, 0.80, 0.84)
		if flash > 0.0:
			body = Color(1.0, 0.92, 0.70)
		for leg in 3:
			var lx: float = 8.0 - float(leg) * 10.0
			c.draw_line(p + Vector2(lx, 6),
				p + Vector2(lx - 6.0 + wig * 3.0, 20),
				Color(0.55, 0.57, 0.62), 3.5, true)
			c.draw_line(p + Vector2(lx, -6),
				p + Vector2(lx - 6.0 - wig * 3.0, -20),
				Color(0.55, 0.57, 0.62), 3.5, true)
		var pts := PackedVector2Array()
		for i in 13:
			var t: float = float(i) / 12.0
			var bx: float = lerpf(26.0, -30.0, t)
			var br: float = sin(t * PI * 0.85) * 13.0 + 2.0
			pts.append(p + Vector2(bx, -br))
		for i in range(12, -1, -1):
			var t2: float = float(i) / 12.0
			var bx2: float = lerpf(26.0, -30.0, t2)
			var br2: float = sin(t2 * PI * 0.85) * 13.0 + 2.0
			pts.append(p + Vector2(bx2, br2))
		c.draw_polygon(pts, PackedColorArray([body]))
		for seg in 4:
			var sx: float = 12.0 - float(seg) * 11.0
			c.draw_line(p + Vector2(sx, -10), p + Vector2(sx - 3, 10),
				Color(0.58, 0.60, 0.66), 3.0, true)
		for fil in [-1.0, 0.0, 1.0]:
			c.draw_line(p + Vector2(-30, fil * 4.0),
				p + Vector2(-52, fil * 14.0 + wig * 2.0),
				Color(0.65, 0.67, 0.72), 2.5, true)
		c.draw_line(p + Vector2(24, -6),
			p + Vector2(42, -18 + wig * 2.0),
			Color(0.65, 0.67, 0.72), 2.5, true)
		c.draw_line(p + Vector2(24, 6),
			p + Vector2(42, 18 - wig * 2.0),
			Color(0.65, 0.67, 0.72), 2.5, true)
		c.draw_circle(p + Vector2(18, -5), 3.5, Color(0.10, 0.10, 0.12))
		c.draw_circle(p + Vector2(18, 5), 3.5, Color(0.10, 0.10, 0.12))
	elif kind == 1:
		# booklouse: small pale round body, long antennae, fast legs
		var body2: Color = Color(0.90, 0.84, 0.68)
		if flash > 0.0:
			body2 = Color(1.0, 0.94, 0.74)
		for leg2 in 3:
			var lx2: float = 6.0 - float(leg2) * 8.0
			c.draw_line(p + Vector2(lx2, 5),
				p + Vector2(lx2 - 4.0 + wig * 4.0, 16),
				Color(0.70, 0.64, 0.50), 3.0, true)
			c.draw_line(p + Vector2(lx2, -5),
				p + Vector2(lx2 - 4.0 - wig * 4.0, -16),
				Color(0.70, 0.64, 0.50), 3.0, true)
		c.draw_polygon(ellipse_pts(p, 19.0, 14.0),
			PackedColorArray([body2]))
		c.draw_circle(p + Vector2(15, 0), 9.0, body2.darkened(0.12))
		c.draw_line(p + Vector2(20, -5),
			p + Vector2(44, -22 + wig * 3.0),
			Color(0.75, 0.70, 0.56), 2.5, true)
		c.draw_line(p + Vector2(20, 5),
			p + Vector2(44, 22 - wig * 3.0),
			Color(0.75, 0.70, 0.56), 2.5, true)
		c.draw_circle(p + Vector2(17, -4), 3.0, Color(0.12, 0.10, 0.08))
		c.draw_circle(p + Vector2(17, 4), 3.0, Color(0.12, 0.10, 0.08))
	elif kind == 2:
		# carpet beetle larva: banded armoured oval, light-resistant
		var body3: Color = Color(0.45, 0.30, 0.20)
		if flash > 0.0:
			body3 = Color(0.78, 0.58, 0.36)
		for leg3 in 3:
			var lx3: float = 14.0 - float(leg3) * 14.0
			c.draw_line(p + Vector2(lx3, 12),
				p + Vector2(lx3 - 6.0 + wig * 2.0, 28),
				Color(0.30, 0.20, 0.13), 5.0, true)
			c.draw_line(p + Vector2(lx3, -12),
				p + Vector2(lx3 - 6.0 - wig * 2.0, -28),
				Color(0.30, 0.20, 0.13), 5.0, true)
		c.draw_polygon(ellipse_pts(p, 36.0, 25.0),
			PackedColorArray([body3]))
		for band in 5:
			var bx3: float = 22.0 - float(band) * 12.0
			var br3: float = 25.0 * sqrt(maxf(0.05,
				1.0 - pow(bx3 / 36.0, 2.0)))
			c.draw_line(p + Vector2(bx3, -br3 + 3.0),
				p + Vector2(bx3 - 4.0, br3 - 3.0),
				Color(0.72, 0.55, 0.34), 5.0, true)
		c.draw_circle(p + Vector2(32, 0), 13.0, body3.darkened(0.25))
		# chewing jaws
		var jaw: float = 6.0 + absf(wig) * 5.0
		c.draw_line(p + Vector2(42, -6), p + Vector2(56, -jaw),
			Color(0.25, 0.17, 0.11), 5.0, true)
		c.draw_line(p + Vector2(42, 6), p + Vector2(56, jaw),
			Color(0.25, 0.17, 0.11), 5.0, true)
		c.draw_circle(p + Vector2(36, -6), 3.5, Color(0.08, 0.06, 0.05))
		c.draw_circle(p + Vector2(36, 6), 3.5, Color(0.08, 0.06, 0.05))
		# pale shield badge: lamplight only half-works on this one
		c.draw_circle(p + Vector2(-6, -34), 11.0,
			Color(0.92, 0.90, 0.84, 0.92))
		dtext(c, "½", p + Vector2(-6, -33), 19, Color(0.25, 0.17, 0.12))
	else:
		# clothes moth: fluttering wings, flies over aisle items
		var flap: float = sin(t_run * 26.0 + float(foe["seed"]) * 9.0)
		var wing: Color = Color(0.88, 0.78, 0.60, 0.92)
		if flash > 0.0:
			wing = Color(1.0, 0.90, 0.68)
		for side in [-1.0, 1.0]:
			var wpts := PackedVector2Array([
				p + Vector2(6, side * 4.0),
				p + Vector2(-16, side * (26.0 + flap * 12.0)),
				p + Vector2(-34, side * (14.0 + flap * 8.0)),
				p + Vector2(-12, side * 2.0)])
			c.draw_polygon(wpts, PackedColorArray([wing]))
			c.draw_circle(p + Vector2(-18,
				side * (16.0 + flap * 8.0)), 5.0,
				Color(0.55, 0.42, 0.30))
		c.draw_polygon(ellipse_pts(p, 24.0, 10.0),
			PackedColorArray([Color(0.66, 0.54, 0.38)]))
		c.draw_circle(p + Vector2(22, 0), 9.0, Color(0.58, 0.46, 0.32))
		c.draw_line(p + Vector2(28, -4),
			p + Vector2(44, -14 + wig * 2.0),
			Color(0.58, 0.46, 0.32), 3.0, true)
		c.draw_line(p + Vector2(28, 4),
			p + Vector2(44, 14 - wig * 2.0),
			Color(0.58, 0.46, 0.32), 3.0, true)
		c.draw_circle(p + Vector2(25, -4), 3.5, Color(0.10, 0.08, 0.06))
		c.draw_circle(p + Vector2(25, 4), 3.5, Color(0.10, 0.08, 0.06))
	if rooted:
		# sticky bookmark strands pinning it down
		for s_i in 3:
			var sx2: float = -16.0 + float(s_i) * 16.0
			c.draw_line(p + Vector2(sx2, -30), p + Vector2(sx2 + 6, 26),
				Color(0.92, 0.40, 0.36, 0.85), 4.0, true)
	# hp bar once hurt
	var frac: float = clampf(float(foe["hp"]) / float(foe["maxhp"]),
		0.0, 1.0)
	if frac < 0.99:
		rrect(c, Rect2(p.x - 28, p.y - 46, 56, 10), 5,
			Color(0, 0, 0, 0.55))
		rrect(c, Rect2(p.x - 26, p.y - 44, 52.0 * frac, 6), 3,
			Color(0.55, 0.88, 0.55) if frac > 0.35
			else Color(0.95, 0.45, 0.40))

func draw_panel(c: Control) -> void:
	var px: float = panel_x()
	rrect(c, Rect2(px, 104.0, W() - px - 16.0, H() - 120.0), 24,
		panel_col(), Color(1, 1, 1, 0.22), 2)
	dtext(c, "Stamps %d" % stamps, Vector2(px + 146, 126), 32, accent())
	var lit_count: int = 0
	for lamp_v in lamps:
		if lamp_lit(lamp_v):
			lit_count += 1
	dtext(c, "Lamps lit %d/%d" % [lit_count, lamps.size()],
		Vector2(px + 146, 154), 26, Color(0.92, 0.88, 0.78))
	dtext(c, "Books safe ♥ %d" % maxi(books, 0),
		Vector2(px + 146, 180), 26, Color(1.0, 0.72, 0.66))
	for i in BUILD_TYPES.size():
		var type: String = BUILD_TYPES[i]
		var rect: Rect2 = card_rect(i)
		var cost: int = build_cost(type)
		var afford: bool = stamps >= cost
		var card_col: Color = Color(0.13, 0.22, 0.20)
		if build_type == type:
			card_col = Color(0.20, 0.38, 0.34)
		rrect(c, rect, 18, card_col,
			Color(1.0, 0.90, 0.35) if build_type == type
			else Color(1, 1, 1, 0.30),
			4 if build_type == type else 2)
		draw_card_icon(c, type, rect.position + Vector2(46, 43))
		var name_col: Color = Color(1, 1, 1) if afford \
			else Color(1, 1, 1, 0.68)
		dtext(c, build_name(type), rect.position + Vector2(174, 27),
			22, name_col)
		var desc: String = ""
		match type:
			"lamp": desc = "Burns + slows pests"
			"trap": desc = "Sticks 3 pests fast"
			"bookend": desc = "Blocks until chewed"
		dtext(c, desc, rect.position + Vector2(174, 54), 18,
			Color(1, 1, 1, 0.90), false)
		dtext(c, "%d stamps" % cost, rect.position + Vector2(174, 78),
			22, accent() if afford else Color(1.0, 0.55, 0.5))
	# selected actions / hint line
	if sel_lamp >= 0 and sel_lamp < lamps.size():
		var lamp: Dictionary = lamps[sel_lamp]
		var lvl: int = int(lamp["lvl"])
		var up_rect: Rect2 = upgrade_rect()
		var up_col: Color = Color(0.10, 0.45, 0.28)
		var up_text: String = "MAX LEVEL"
		if lvl < 3:
			var cost2: int = upgrade_cost(lvl)
			up_text = "Upgrade %d" % cost2
			if stamps < cost2:
				up_col = Color(0.35, 0.40, 0.45)
		else:
			up_col = Color(0.35, 0.40, 0.45)
		rrect(c, up_rect, 16, up_col, Color(1, 1, 1, 0.35), 2)
		var up_parts: PackedStringArray = up_text.split(" ")
		dtext(c, up_parts[0], up_rect.get_center() + Vector2(0, -16), 24, Color(1, 1, 1))
		dtext(c, up_parts[1], up_rect.get_center() + Vector2(0, 16), 24, Color(1, 1, 1))
		var s_rect: Rect2 = sell_rect()
		rrect(c, s_rect, 16, Color(0.62, 0.34, 0.30),
			Color(1, 1, 1, 0.35), 2)
		dtext(c, "Sell", s_rect.get_center(), 27, Color(1, 1, 1))
		var sw_rect: Rect2 = switch_rect()
		rrect(c, sw_rect, 16,
			Color(0.55, 0.38, 0.10) if bool(lamp["switch_on"])
			else Color(0.30, 0.42, 0.55),
			Color(1, 1, 1, 0.35), 2)
		dtext(c, "Off" if bool(lamp["switch_on"]) else "On",
			sw_rect.get_center(), 27, Color(1, 1, 1))
	elif sel_item >= 0 and sel_item < items.size():
		var it: Dictionary = items[sel_item]
		var info: String = ""
		if str(it["kind"]) == "trap":
			info = "Trap: %d sticks left" % int(it["charges"])
		else:
			info = "Bookend: %d%% left" % int(round(
				float(it["hp"]) / float(it["maxhp"]) * 100.0))
		dtext(c, info, Vector2(px + 146, 534 + _panel_oy()), 23,
			Color(1, 1, 1, 0.95))
		var s_rect2: Rect2 = sell_rect()
		rrect(c, s_rect2, 16, Color(0.62, 0.34, 0.30),
			Color(1, 1, 1, 0.35), 2)
		dtext(c, "Sell", s_rect2.get_center(), 27, Color(1, 1, 1))
	else:
		var hint_line: String = "Pick a card to build"
		if build_type == "lamp":
			hint_line = "Tap a reading desk"
		elif build_type != "":
			hint_line = "Tap an aisle to lay it"
		elif not wave_active and wave < waves_total:
			hint_line = "Build, then start wave"
		dtext(c, hint_line, Vector2(px + 146, 534 + _panel_oy()), 25,
			Color(1, 1, 1, 0.92), false)
	if msg_t > 0.0:
		var mfs: int = 23
		while mfs > 19 and font_bold.get_string_size(msg_text,
				HORIZONTAL_ALIGNMENT_LEFT, -1, mfs).x > 276.0:
			mfs -= 1
		dtext(c, msg_text, Vector2(px + 146, 593 + _panel_oy()), mfs,
			Color(1.0, 0.70, 0.62))
	else:
		dtext(c, "Rest hot lamps in time",
			Vector2(px + 146, 593 + _panel_oy()), 23, Color(1, 1, 1, 0.85), false)
	var st_rect: Rect2 = start_rect()
	var can_start: bool = not wave_active and wave < waves_total
	rrect(c, st_rect, 18,
		Color(0.10, 0.48, 0.27) if can_start else Color(0.32, 0.38, 0.44),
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
	if type == "lamp":
		c.draw_circle(centre, 36.0, Color(1.0, 0.80, 0.45, 0.22))
		draw_lamp(c, centre + Vector2(0, 4), 1, true, 0.85)
	elif type == "trap":
		var ribbon := PackedVector2Array([
			centre + Vector2(-16, -34), centre + Vector2(16, -34),
			centre + Vector2(16, 34), centre + Vector2(0, 19),
			centre + Vector2(-16, 34)])
		c.draw_polygon(ribbon,
			PackedColorArray([Color(0.82, 0.24, 0.26)]))
		c.draw_line(centre + Vector2(0, -26), centre + Vector2(0, 12),
			Color(1.0, 0.85, 0.55), 4.0, true)
		c.draw_circle(centre + Vector2(0, -20), 6.0,
			Color(1.0, 0.85, 0.55))
		for ch in 3:
			c.draw_circle(centre + Vector2(
				-14.0 + float(ch) * 14.0, -44.0), 5.0, accent())
	else:
		c.draw_rect(Rect2(centre.x - 26, centre.y - 34, 26, 68),
			Color(0.55, 0.42, 0.26))
		c.draw_rect(Rect2(centre.x - 26, centre.y + 22, 44, 12),
			Color(0.55, 0.42, 0.26))
		var lean: float = -0.22
		var book_c: Vector2 = centre + Vector2(20, -2)
		var corners: Array = [Vector2(-11, -32), Vector2(11, -32),
			Vector2(11, 32), Vector2(-11, 32)]
		var pts := PackedVector2Array()
		for cv in corners:
			pts.append(book_c + (cv as Vector2).rotated(lean))
		c.draw_polygon(pts, PackedColorArray([Color(0.24, 0.48, 0.52)]))

func selftest_step(i: int) -> void:
	if finished:
		return
	# Bot: two lamps covering all three aisles from the middle desk
	# rows, a bookmark trap, then waves at double speed. It rests a
	# lamp that is about to overheat when another lamp is lit, keeps
	# building outward, lays fresh traps/bookends and upgrades.
	if i == 1:
		bot_build_lamp(5)
		return
	if i == 2:
		bot_build_lamp(9)
		return
	if i == 3:
		bot_build_item("trap", 1, 520.0)
		return
	if i == 4:
		press(speed_rect().get_center())
		return
	if i == 5:
		press(start_rect().get_center())
		return
	if i < 14 or i % 7 != 0:
		return
	# rest a near-overheating lamp if the aisles still have light,
	# and switch rested lamps back on once cool
	var lit_now: int = 0
	for lamp_v in lamps:
		if lamp_lit(lamp_v):
			lit_now += 1
	for lamp_v in lamps:
		var lamp: Dictionary = lamp_v
		if not bool(lamp["switch_on"]) \
				and float(lamp["overheat_t"]) <= 0.0 \
				and float(lamp["heat"]) < 18.0:
			press(lamp["centre"])
			press(switch_rect().get_center())
			return
		if lamp_lit(lamp) and float(lamp["heat"]) > 82.0 \
				and lit_now >= 2:
			press(lamp["centre"])
			press(switch_rect().get_center())
			return
	if not wave_active and wave < waves_total:
		press(start_rect().get_center())
		return
	var lamp_spots: Array = [6, 10, 1, 13, 2, 14, 0, 12, 3, 15, 7, 11,
		4, 8]
	for pad_v in lamp_spots:
		var pad: int = int(pad_v)
		if lamp_at_pad(pad) < 0:
			if bot_build_lamp(pad):
				return
			break
	# fresh aisle items on lanes that have none
	for lane in 3:
		var has_item: bool = false
		for it_v in items:
			if int(it_v["lane"]) == lane:
				has_item = true
		if not has_item:
			if bot_build_item("bookend" if lane == 1 else "trap",
					lane, 640.0):
				return
	# otherwise upgrade the coolest lamp we can afford
	for lamp_v2 in lamps:
		var lamp2: Dictionary = lamp_v2
		if int(lamp2["lvl"]) < 3 \
				and stamps >= upgrade_cost(int(lamp2["lvl"])):
			press(lamp2["centre"])
			press(upgrade_rect().get_center())
			return

func bot_build_lamp(pad: int) -> bool:
	if stamps < build_cost("lamp") or lamp_at_pad(pad) >= 0:
		return false
	press(card_rect(0).get_center())
	press(pad_points()[pad])
	return lamp_at_pad(pad) >= 0

func bot_build_item(kind: String, lane: int, x: float) -> bool:
	if stamps < build_cost(kind):
		return false
	var before: int = items.size()
	press(card_rect(BUILD_TYPES.find(kind)).get_center())
	press(Vector2(x, float(LANE_Y[lane])))
	return items.size() > before

# Menu motif (extracted verbatim from core draw_menu_art, "libraryarchive" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	center.y += 24
	# archive panel: shelf aisles, a lit reading lamp in the
	# middle, silverfish left, bookmark trap, rare books right
	var lad_panel := Rect2(center + Vector2(-196, -150),
		Vector2(392, 300))
	rrect(c, lad_panel, 30, Color(0.13, 0.17, 0.16))
	var lad_cols: Array = [Color(0.72, 0.28, 0.26),
		Color(0.20, 0.48, 0.52), Color(0.82, 0.58, 0.22),
		Color(0.42, 0.34, 0.66), Color(0.30, 0.56, 0.34)]
	# shelf bands top and bottom, two carpet aisles between
	for lad_band in 3:
		var lad_by: float = -138.0 + float(lad_band) * 96.0
		for lad_k in 11:
			var lad_g: int = (lad_k + lad_band * 2) % 5
			var lad_bx: float = -184.0 + float(lad_k) * 34.0
			var lad_bh: float = 40.0 + fmod(
				float(lad_k * 29 + lad_band * 11), 8.0)
			var lad_col: Color = lad_cols[lad_g]
			rrect(c, Rect2(center + Vector2(lad_bx,
				lad_by + 46.0 - lad_bh), Vector2(28, lad_bh)),
				4, lad_col, lad_col.darkened(0.45), 2)
		rrect(c, Rect2(center + Vector2(-188, lad_by + 46),
			Vector2(376, 10)), 4, Color(0.42, 0.30, 0.18))
	for lad_lane in 2:
		var lad_ly: float = -34.0 + float(lad_lane) * 96.0
		c.draw_rect(Rect2(center + Vector2(-188, lad_ly - 20),
			Vector2(376, 40)), Color(0.43, 0.20, 0.21))
		c.draw_line(center + Vector2(-188, lad_ly - 20),
			center + Vector2(188, lad_ly - 20),
			Color(0.85, 0.66, 0.34), 3.0, true)
		c.draw_line(center + Vector2(-188, lad_ly + 20),
			center + Vector2(188, lad_ly + 20),
			Color(0.85, 0.66, 0.34), 3.0, true)
	# lamp light pool over the middle shelf band
	var lad_lamp: Vector2 = center + Vector2(-6, 14)
	var lad_flicker: float = 0.92 + sin(time_alive * 7.0) * 0.08
	c.draw_circle(lad_lamp, 118.0,
		Color(1.0, 0.78, 0.42, 0.20 * lad_flicker))
	c.draw_circle(lad_lamp, 74.0,
		Color(1.0, 0.82, 0.48, 0.20 * lad_flicker))
	c.draw_arc(lad_lamp, 118.0, 0, TAU, 44,
		Color(1.0, 0.80, 0.45, 0.45), 3.0, true)
	# reading desk + banker's lamp
	c.draw_circle(lad_lamp + Vector2(0, 34), 42.0,
		Color(0, 0, 0, 0.35))
	c.draw_circle(lad_lamp + Vector2(0, 28), 42.0,
		Color(0.42, 0.29, 0.18))
	c.draw_arc(lad_lamp + Vector2(0, 28), 42.0, 0, TAU, 32,
		Color(0.78, 0.60, 0.34), 4.0, true)
	c.draw_circle(lad_lamp + Vector2(0, 44), 17.0,
		Color(0.72, 0.55, 0.28))
	c.draw_line(lad_lamp + Vector2(0, 42),
		lad_lamp + Vector2(0, 2), Color(0.78, 0.60, 0.32), 8.0, true)
	var lad_shade := PackedVector2Array()
	for lad_i in 17:
		var lad_a: float = PI + float(lad_i) / 16.0 * PI
		lad_shade.append(lad_lamp + Vector2(
			cos(lad_a) * 40.0, -2.0 + sin(lad_a) * 28.0))
	lad_shade.append(lad_lamp + Vector2(40, 3))
	lad_shade.append(lad_lamp + Vector2(-40, 3))
	c.draw_polygon(lad_shade,
		PackedColorArray([Color(0.16, 0.52, 0.38)]))
	c.draw_arc(lad_lamp + Vector2(0, -2), 40.0, PI, TAU, 24,
		Color(0.35, 0.72, 0.55), 4.0, true)
	c.draw_circle(lad_lamp + Vector2(0, 5), 14.0,
		Color(1.0, 0.86, 0.52))
	c.draw_circle(lad_lamp + Vector2(0, 5), 8.0,
		Color(1.0, 0.96, 0.82))
	# silverfish crawling the top aisle toward the light
	var lad_fish: Vector2 = center + Vector2(-128, -34) \
		+ Vector2(sin(time_alive * 2.0) * 8.0, 0)
	var lad_wig: float = sin(time_alive * 14.0)
	for lad_leg in 3:
		var lad_lx: float = 8.0 - float(lad_leg) * 11.0
		c.draw_line(lad_fish + Vector2(lad_lx, 6),
			lad_fish + Vector2(lad_lx - 6.0 + lad_wig * 3.0, 19),
			Color(0.55, 0.57, 0.62), 3.5, true)
		c.draw_line(lad_fish + Vector2(lad_lx, -6),
			lad_fish + Vector2(lad_lx - 6.0 - lad_wig * 3.0, -19),
			Color(0.55, 0.57, 0.62), 3.5, true)
	var lad_body := PackedVector2Array()
	for lad_i2 in 13:
		var lad_t: float = float(lad_i2) / 12.0
		lad_body.append(lad_fish + Vector2(
			lerpf(28.0, -32.0, lad_t),
			-(sin(lad_t * PI * 0.85) * 14.0 + 2.0)))
	for lad_i3 in range(12, -1, -1):
		var lad_t2: float = float(lad_i3) / 12.0
		lad_body.append(lad_fish + Vector2(
			lerpf(28.0, -32.0, lad_t2),
			sin(lad_t2 * PI * 0.85) * 14.0 + 2.0))
	c.draw_polygon(lad_body,
		PackedColorArray([Color(0.80, 0.82, 0.86)]))
	for lad_seg in 4:
		var lad_sx: float = 13.0 - float(lad_seg) * 12.0
		c.draw_line(lad_fish + Vector2(lad_sx, -11),
			lad_fish + Vector2(lad_sx - 3, 11),
			Color(0.58, 0.60, 0.66), 3.0, true)
	for lad_fil in [-1.0, 0.0, 1.0]:
		c.draw_line(lad_fish + Vector2(-32, lad_fil * 4.0),
			lad_fish + Vector2(-56, lad_fil * 15.0),
			Color(0.65, 0.67, 0.72), 2.5, true)
	c.draw_circle(lad_fish + Vector2(19, -5), 3.5,
		Color(0.10, 0.10, 0.12))
	c.draw_circle(lad_fish + Vector2(19, 5), 3.5,
		Color(0.10, 0.10, 0.12))
	# bookmark trap on the lower aisle
	var lad_trap: Vector2 = center + Vector2(96, 62)
	var lad_ribbon := PackedVector2Array([
		lad_trap + Vector2(-17, -26), lad_trap + Vector2(17, -26),
		lad_trap + Vector2(17, 26), lad_trap + Vector2(0, 12),
		lad_trap + Vector2(-17, 26)])
	c.draw_polygon(lad_ribbon,
		PackedColorArray([Color(0.82, 0.24, 0.26)]))
	c.draw_line(lad_trap + Vector2(0, -19),
		lad_trap + Vector2(0, 6), Color(1.0, 0.85, 0.55), 4.0, true)
	c.draw_circle(lad_trap + Vector2(0, -14), 6.0,
		Color(1.0, 0.85, 0.55))
	for lad_ch in 3:
		c.draw_circle(lad_trap + Vector2(
			-14.0 + float(lad_ch) * 14.0, -38.0), 5.5, accent())
	# rare-books vault at the right end of the top aisle
	var lad_vault := Rect2(center + Vector2(146, -86),
		Vector2(42, 104))
	rrect(c, lad_vault, 10, Color(0.24, 0.16, 0.10),
		Color(0.85, 0.66, 0.34), 4)
	for lad_b in 3:
		var lad_vcol: Color = lad_cols[(lad_b + 1) % 5]
		c.draw_rect(Rect2(lad_vault.position
			+ Vector2(6.0 + float(lad_b) * 11.0, 14),
			Vector2(9, 62)), lad_vcol)
	c.draw_polygon(heart_points(
		lad_vault.position + Vector2(21, -16), 17.0),
		PackedColorArray([Color(0.95, 0.40, 0.42)]))
	rrect(c, lad_panel, 30, Color(0, 0, 0, 0),
		Color(0.48, 0.36, 0.22), 8)
