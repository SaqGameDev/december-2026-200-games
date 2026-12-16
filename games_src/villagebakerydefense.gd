# Village Bakery Defense — landscape tower defense. Raccoons trot down
# the village lanes to the bakery, grab a loaf and flee back the way
# they came: stop the carrier and the loaf is saved. Flour cannons lob
# blinding AoE puffs from garden plots, rolling-pin barricades sit ON
# the lanes and physically block them — raccoons reroute down another
# lane if one is open, or stop and chew through if it is not — and jam
# slicks make a lane cell sticky. Currency is flour sacks. Survive
# every wave with loaves on the shelf.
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
	var eco := _round_int(cf, "flour", 0, 100000)
	var liv := _round_int(cf, "loaves", 1, 99)
	var kil := _round_int(cf, "kills", 0, 100000)
	var saved := _round_int(cf, "loaves_saved", 0, 100000)
	var raw: Variant = cf.get_value("round", "defences", null)
	if lvl == -9999 or wv == -9999 or scr == -9999 or eco == -9999 \
			or liv == -9999 or kil == -9999 or saved == -9999 \
			or not (raw is Array) or (raw as Array).size() > COLS * ROWS \
			or wv >= 6 + mini(lvl, 3):
		return {}
	var defs_s: Array = []
	var seen := {}
	for e_v in raw:
		if not (e_v is Array) or (e_v as Array).size() != 6:
			return {}
		var e: Array = e_v
		var cell := _round_eint(e, 0, 0, COLS * ROWS - 1)
		var dlvl := _round_eint(e, 2, 1, 3)
		var hp_v := _round_efloat(e, 3, 0.0, 10000.0)
		var chg := _round_efloat(e, 4, 0.0, 1000.0)
		var inv := _round_eint(e, 5, 0, 100000)
		if cell == -9999 or dlvl == -9999 or hp_v == -99999.0 \
				or chg == -99999.0 or inv == -9999 \
				or not (e[1] is String) or not DEF_TYPES.has(e[1]) \
				or seen.has(cell):
			return {}
		seen[cell] = true
		defs_s.append([cell, e[1], dlvl, hp_v, chg, inv])
	return {"level": lvl, "wave": wv, "score": scr, "flour": eco,
		"loaves": liv, "kills": kil, "loaves_saved": saved,
		"defences": defs_s}

func _round_save() -> void:
	if not _round_active or wave_active or finished:
		return
	if wave == 0 and score == 0 and defences.is_empty() \
			and flour == 180 + level * 10 and loaves == 10:
		return
	var defs_s: Array = []
	for d in defences:
		defs_s.append([int(d["cell"]), str(d["type"]), int(d["lvl"]),
			float(d["hp"]), float(d["charges"]), int(d["invested"])])
	var cf := ConfigFile.new()
	cf.set_value("round", "v", 1)
	cf.set_value("round", "level", level)
	cf.set_value("round", "wave", wave)
	cf.set_value("round", "score", score)
	cf.set_value("round", "flour", flour)
	cf.set_value("round", "loaves", loaves)
	cf.set_value("round", "kills", kills)
	cf.set_value("round", "loaves_saved", loaves_saved)
	cf.set_value("round", "defences", defs_s)
	cf.save("user://round.cfg")

func _round_apply(sv: Dictionary) -> void:
	wave = int(sv["wave"])
	score = int(sv["score"])
	flour = int(sv["flour"])
	loaves = int(sv["loaves"])
	kills = int(sv["kills"])
	loaves_saved = int(sv["loaves_saved"])
	defences.clear()
	for e in sv["defences"]:
		var cell := int(e[0])
		var type := str(e[1])
		var dlvl := int(e[2])
		if cell >= cells.size() or int(cells[cell]["occ"]) >= 0:
			continue
		var kind := str(cells[cell]["kind"])
		if (type == "cannon") != (kind == "plot"):
			continue  # cannons on plots, pins/slicks on lanes
		var st: Dictionary = def_stats(type, dlvl)
		cells[cell]["occ"] = defences.size()
		defences.append({"cell": cell, "type": type, "lvl": dlvl,
			"hp": float(e[3]), "maxhp": float(st.get("hp", 0.0)),
			"charges": float(e[4]),
			"maxcharges": float(st.get("charges", 0.0)),
			"cd": 0.2, "angle": -PI / 2.0, "recoil": 0.0,
			"invested": int(e[5])})
	sel_cell = -1
	build_type = ""
	banner_text = "Resumed — wave %d next" % (wave + 1)
	banner_t = 2.0

const COLS := 11
const ROWS := 7
const DEF_TYPES: Array = ["cannon", "pin", "slick"]
const GOAL := Vector2i(9, 3)

var flour: int = 190
var loaves: int = 10
var wave: int = 0
var waves_total: int = 7
var wave_active: bool = false
var spawn_queue: Array = []
var spawn_t: float = 0.0
var speed_mult: int = 1
var cells: Array = []        # {col,row,centre,kind,occ} kind: street|plot|blocked
var defences: Array = []     # {cell,type,lvl,hp,maxhp,cd,angle,recoil,invested,charges}
var raccoons: Array = []     # {kind,p,cell,path,hp,...}
var projectiles: Array = []  # {p,aim,target,dmg,splash,t}
var floaters: Array = []     # {p,text,t,col}
var sel_cell: int = -1
var build_type: String = ""
var banner_text: String = ""
var banner_t: float = 0.0
var msg_text: String = ""
var msg_t: float = 0.0
var t_run: float = 0.0
var finished: bool = false
var kills: int = 0
var loaves_saved: int = 0

func game_config() -> Dictionary:
	return {
		"title": "Village Bakery Defense",
		"subtitle": "Flour cannons and rolling pins vs. raccoons.",
		"howto": "Raccoons trot down the village lanes to the bakery, grab a loaf and flee. Stop a loaf carrier and the loaf goes back on the shelf — let it escape and the loaf is gone.\n\nTap a card, then tap a spot: flour cannons go on garden plots and lob blinding puffs that slow a whole group; rolling-pin barricades sit on the lanes and block them, so raccoons detour down another lane or stop to chew through; jam slicks make a lane cell sticky.\n\nEarn flour sacks for every raccoon stopped. Tap a defence to upgrade or sell it. Survive every wave with loaves to spare.",
		"hint": "Tap a card, then tap a spot",
		"motif": "villagebakery",
		"has_levels": true,
		"bg_top": Color(0.36, 0.55, 0.72), "bg_bot": Color(0.55, 0.72, 0.52),
		"accent": Color(0.96, 0.62, 0.25), "accent2": Color(0.85, 0.35, 0.45),
		"panel": Color(0.30, 0.22, 0.16, 0.95),
	}

# ---------------------------------------------------------------- layout
func panel_x() -> float:
	return W() - 308.0

func field_rect() -> Rect2:
	return Rect2(24.0, 118.0, panel_x() - 40.0, H() - 136.0)

func cell_w() -> float:
	return field_rect().size.x / float(COLS)

func cell_h() -> float:
	return field_rect().size.y / float(ROWS)

func cell_centre(col: float, row: float) -> Vector2:
	var f: Rect2 = field_rect()
	return Vector2(f.position.x + (col + 0.5) * cell_w(),
		f.position.y + (row + 0.5) * cell_h())

func card_rect(i: int) -> Rect2:
	# Patch6 D: cards 104->88 tall so upgrade/start rows are 88 visual+hit
	return Rect2(panel_x() + 12.0, 224.0 + float(i) * 94.0 + _panel_oy() * float(i + 1) / 3.0, 260.0, 88.0)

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

func is_street(col: int, row: int) -> bool:
	if col < 0 or col >= COLS or row < 0 or row >= ROWS:
		return false
	return row == 1 or row == 3 or row == 5 or col == 3 or col == 7

func cell_index(col: int, row: int) -> int:
	return row * COLS + col

func reset_game() -> void:
	var _sv := _round_take()
	if not _sv.is_empty():
		level = int(_sv["level"])
	_round_active = false
	flour = 180 + level * 10
	loaves = 10
	wave = 0
	waves_total = 6 + mini(level, 3)
	wave_active = false
	spawn_queue.clear()
	spawn_t = 0.0
	speed_mult = 1
	defences.clear()
	raccoons.clear()
	projectiles.clear()
	floaters.clear()
	sel_cell = -1
	build_type = ""
	banner_text = ""
	banner_t = 0.0
	msg_text = ""
	msg_t = 0.0
	t_run = 0.0
	finished = false
	kills = 0
	loaves_saved = 0
	cells.clear()
	for row in ROWS:
		for col in COLS:
			var kind: String = "plot"
			if is_street(col, row):
				kind = "street"
			elif col == 10 and row >= 2 and row <= 4:
				kind = "blocked"   # the bakery building itself
			cells.append({"col": col, "row": row,
				"centre": cell_centre(float(col), float(row)),
				"kind": kind, "occ": -1})
	_round_active = true
	_round_wiped = false
	if not _sv.is_empty():
		_round_apply(_sv)
	_round_save()

# ---------------------------------------------------------------- stats
func def_stats(type: String, lvl: int) -> Dictionary:
	var base: Dictionary = {}
	match type:
		"cannon":
			base = {"cost": 70, "name": "Flour Cannon", "role": "Blinding AoE puff",
				"range": 218.0, "dmg": 20.0, "rate": 1.15, "splash": 84.0}
		"pin":
			base = {"cost": 40, "name": "Rolling Pins", "role": "Blocks a lane cell",
				"hp": 270.0}
		"slick":
			base = {"cost": 35, "name": "Jam Slick", "role": "Sticky lane cell",
				"charges": 18.0}
	if type == "cannon":
		var dmg_mult: Array = [1.0, 1.7, 2.6]
		var range_mult: Array = [1.0, 1.12, 1.24]
		base["dmg"] = float(base["dmg"]) * float(dmg_mult[lvl - 1])
		base["range"] = float(base["range"]) * float(range_mult[lvl - 1])
		base["splash"] = float(base["splash"]) + float(lvl - 1) * 13.0
	elif type == "pin":
		base["hp"] = float(base["hp"]) + float(lvl - 1) * 190.0
	elif type == "slick":
		base["charges"] = float(base["charges"]) + float(lvl - 1) * 10.0
	return base

func upgrade_cost(type: String, lvl: int) -> int:
	var base_cost: int = int(def_stats(type, 1)["cost"])
	if lvl == 1:
		return int(round(float(base_cost) * 0.85))
	return int(round(float(base_cost) * 1.35))

func raccoon_stats(kind: String) -> Dictionary:
	match kind:
		"swift":
			return {"hp": 25.0, "speed": 104.0, "reward": 11, "score": 20,
				"steal": 1, "r": 18.0, "chew": 22.0}
		"chunky":
			return {"hp": 135.0, "speed": 43.0, "reward": 16, "score": 30,
				"steal": 2, "r": 25.0, "chew": 42.0}
		"boss":
			return {"hp": 640.0, "speed": 37.0, "reward": 90, "score": 200,
				"steal": 3, "r": 34.0, "chew": 72.0}
	return {"hp": 37.0, "speed": 65.0, "reward": 9, "score": 15,
		"steal": 1, "r": 20.0, "chew": 27.0}

# ---------------------------------------------------------------- pathing
func enter_cost(cell: Vector2i) -> float:
	var occ: int = int(cells[cell_index(cell.x, cell.y)]["occ"])
	if occ >= 0:
		var type: String = str(defences[occ]["type"])
		if type == "pin":
			return 16.0   # chewing through is slow: detour if one exists
		if type == "slick":
			return 1.7
	return 1.0

# Dijkstra over street cells; returns cells after `start`, ending at a goal.
func find_path(start: Vector2i, goals: Array) -> Array:
	var dist: Dictionary = {}
	var prev: Dictionary = {}
	var open: Array = [start]
	dist[start] = 0.0
	var found: Vector2i = Vector2i(-99, -99)
	while not open.is_empty():
		var best_i: int = 0
		var best_d: float = 1e18
		for i in open.size():
			var cc: Vector2i = open[i]
			if float(dist[cc]) < best_d:
				best_d = float(dist[cc])
				best_i = i
		var cur: Vector2i = open[best_i]
		open.remove_at(best_i)
		if goals.has(cur) and cur != start:
			found = cur
			break
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var nb: Vector2i = cur + d
			if not is_street(nb.x, nb.y):
				continue
			var nd: float = float(dist[cur]) + enter_cost(nb)
			if not dist.has(nb) or nd < float(dist[nb]):
				dist[nb] = nd
				prev[nb] = cur
				if not open.has(nb):
					open.append(nb)
	var path: Array = []
	if found.x == -99:
		return path
	var cur2: Vector2i = found
	while cur2 != start:
		path.push_front(cur2)
		cur2 = prev[cur2]
	return path

func goals_for(state: String) -> Array:
	if state == "flee":
		return [Vector2i(0, 1), Vector2i(0, 3), Vector2i(0, 5)]
	return [GOAL]

func repath(r: Dictionary) -> void:
	var state: String = str(r["state"])
	var cell: Vector2i = r["cell"]
	var path: Array = r["path"]
	if cell.x < 0:
		# still walking in from off-screen
		var entry := Vector2i(0, cell.y)
		var rest: Array = find_path(entry, goals_for(state))
		r["path"] = [entry] + rest
		return
	if not path.is_empty():
		var heading: Vector2i = path[0]
		if heading.x >= 0 and heading != cell:
			var hp: Vector2 = cell_centre(float(heading.x), float(heading.y))
			if (r["p"] as Vector2).distance_to(hp) < cell_w() * 0.42:
				# committed to this cell: keep it, replan from there
				r["path"] = [heading] + find_path(heading, goals_for(state))
				return
	r["path"] = find_path(cell, goals_for(state))

func repath_all() -> void:
	for r_v in raccoons:
		var r: Dictionary = r_v
		if bool(r["alive"]):
			repath(r)

# ---------------------------------------------------------------- waves
func start_wave() -> void:
	if wave_active or finished or wave >= waves_total:
		return
	wave += 1
	wave_active = true
	spawn_queue.clear()
	var count: int = 6 + wave * 2 + mini(level, 10)
	var is_boss: bool = wave % 5 == 0
	if is_boss:
		count = maxi(6, count - 4)
	for i in count:
		var kind: String = "regular"
		if i >= 3:
			var roll: float = rng.randf()
			if wave >= 3 and roll < 0.16:
				kind = "chunky"
			elif wave >= 2 and roll < 0.42:
				kind = "swift"
		spawn_queue.append(kind)
	if is_boss:
		spawn_queue.append("boss")
	spawn_t = 0.0
	banner_text = "Wave %d%s" % [wave, " — BIG BANDIT!" if is_boss else ""]
	banner_t = 1.7
	sfx("select", 0.9 if is_boss else 1.0)

func spawn_raccoon(kind: String) -> void:
	var st: Dictionary = raccoon_stats(kind)
	var hp_scale: float = 1.0 + float(wave - 1) * 0.16 + float(mini(level - 1, 9)) * 0.30
	var hp: float = float(st["hp"]) * hp_scale
	var lane_row: int = [1, 3, 5][rng.randi_range(0, 2)]
	var r: Dictionary = {"kind": kind,
		"p": cell_centre(-1.0, float(lane_row)),
		"cell": Vector2i(-1, lane_row), "path": [],
		"hp": hp, "maxhp": hp,
		"speed": float(st["speed"]) * rng.randf_range(0.94, 1.06),
		"reward": int(st["reward"]), "score_v": int(st["score"]),
		"steal": int(st["steal"]), "r": float(st["r"]),
		"chew": float(st["chew"]), "state": "in", "carrying": 0,
		"blind_t": 0.0, "slow_t": 0.0, "flash": 0.0, "alive": true,
		"seed": rng.randf() * 100.0, "chew_sfx_t": 0.0, "face": 1.0}
	raccoons.append(r)
	repath(r)

# ---------------------------------------------------------------- building
func plot_coverage(centre: Vector2, range_px: float) -> int:
	var n: int = 0
	for cell_v in cells:
		var cell: Dictionary = cell_v
		if str(cell["kind"]) != "street":
			continue
		if centre.distance_to(cell["centre"]) <= range_px:
			n += 1
	return n

func best_plot() -> int:
	var range_px: float = float(def_stats("cannon", 1)["range"])
	var best: int = -1
	var best_score: int = -1
	for i in cells.size():
		var cell: Dictionary = cells[i]
		if str(cell["kind"]) != "plot" or int(cell["occ"]) >= 0:
			continue
		var cov: int = plot_coverage(cell["centre"], range_px)
		if cov > best_score:
			best_score = cov
			best = i
	return best

func show_msg(text: String) -> void:
	msg_text = text
	msg_t = 1.6
	sfx("fail", 1.15)

func build_defence(cell_idx: int, type: String) -> bool:
	var cell: Dictionary = cells[cell_idx]
	var kind: String = str(cell["kind"])
	if type == "cannon" and kind != "plot":
		show_msg("Cannons need a garden plot.")
		return false
	if type != "cannon" and kind != "street":
		show_msg("That goes on a lane cell.")
		return false
	if int(cell["occ"]) >= 0:
		show_msg("That spot is taken.")
		return false
	var centre: Vector2 = cell["centre"]
	if type != "cannon":
		for r_v in raccoons:
			var r: Dictionary = r_v
			if bool(r["alive"]) and (r["p"] as Vector2).distance_to(centre) < 52.0:
				show_msg("A raccoon is standing there!")
				return false
	var cost: int = int(def_stats(type, 1)["cost"])
	if flour < cost:
		show_msg("Not enough flour sacks.")
		return false
	flour -= cost
	var st: Dictionary = def_stats(type, 1)
	cell["occ"] = defences.size()
	defences.append({"cell": cell_idx, "type": type, "lvl": 1,
		"hp": float(st.get("hp", 0.0)), "maxhp": float(st.get("hp", 0.0)),
		"charges": float(st.get("charges", 0.0)),
		"maxcharges": float(st.get("charges", 0.0)),
		"cd": 0.2, "angle": -PI / 2.0, "recoil": 0.0, "invested": cost})
	sel_cell = cell_idx
	build_type = ""
	sfx("success", 1.0)
	burst(centre, Color(0.98, 0.85, 0.55), 16, 220.0)
	floaters.append({"p": centre + Vector2(0, -48 - float(defences.size() % 2) * 34.0),
		"text": str(st["name"]) + "!", "t": 0.0, "col": Color(0.45, 0.30, 0.12)})
	if type == "pin":
		repath_all()
	return true

func remove_defence(def_idx: int) -> void:
	var def: Dictionary = defences[def_idx]
	var type: String = str(def["type"])
	cells[int(def["cell"])]["occ"] = -1
	defences.remove_at(def_idx)
	for i in defences.size():
		cells[int(defences[i]["cell"])]["occ"] = i
	if type == "pin":
		repath_all()

func selected_defence() -> Dictionary:
	if sel_cell < 0:
		return {}
	var occ: int = int(cells[sel_cell]["occ"])
	if occ < 0:
		return {}
	return defences[occ]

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
	var sel_d: Dictionary = selected_defence()
	if not sel_d.is_empty() and upgrade_rect().has_point(pos):
		var lvl: int = int(sel_d["lvl"])
		if lvl < 3:
			var cost: int = upgrade_cost(str(sel_d["type"]), lvl)
			if flour >= cost:
				flour -= cost
				sel_d["lvl"] = lvl + 1
				sel_d["invested"] = int(sel_d["invested"]) + cost
				var st: Dictionary = def_stats(str(sel_d["type"]), lvl + 1)
				if str(sel_d["type"]) == "pin":
					sel_d["maxhp"] = float(st["hp"])
					sel_d["hp"] = float(st["hp"])
				elif str(sel_d["type"]) == "slick":
					sel_d["maxcharges"] = float(st["charges"])
					sel_d["charges"] = float(st["charges"])
				sfx("levelup", 1.05)
				burst(cells[sel_cell]["centre"], Color(1.0, 0.85, 0.35), 22, 280.0)
				floaters.append({"p": (cells[sel_cell]["centre"] as Vector2) + Vector2(0, -50),
					"text": "Level %d!" % (lvl + 1), "t": 0.0,
					"col": Color(0.55, 0.38, 0.08)})
			else:
				show_msg("Not enough flour sacks.")
		return
	if not sel_d.is_empty() and sell_rect().has_point(pos):
		var refund: int = int(round(float(int(sel_d["invested"])) * 0.7))
		flour += refund
		var occ: int = int(cells[sel_cell]["occ"])
		burst(cells[sel_cell]["centre"], Color(1.0, 0.85, 0.35), 16, 230.0)
		floaters.append({"p": (cells[sel_cell]["centre"] as Vector2) + Vector2(0, -46),
			"text": "+%d flour" % refund, "t": 0.0, "col": Color(0.55, 0.38, 0.08)})
		remove_defence(occ)
		sfx("collect", 0.9)
		return
	for i in DEF_TYPES.size():
		if card_rect(i).has_point(pos):
			var type: String = DEF_TYPES[i]
			if build_type == type:
				build_type = ""
			else:
				build_type = type
				sel_cell = -1
			sfx("tap")
			return
	# field cells
	var best: int = -1
	var best_d: float = 1e9
	for i in cells.size():
		var centre: Vector2 = cells[i]["centre"]
		var d: float = pos.distance_to(centre)
		if d < best_d:
			best_d = d
			best = i
	if best >= 0 and best_d <= maxf(cell_w(), cell_h()) * 0.62:
		if int(cells[best]["occ"]) >= 0:
			sel_cell = best
			build_type = ""
			sfx("tap")
		elif build_type != "":
			build_defence(best, build_type)
		else:
			sel_cell = best
			sfx("tap")
		return
	if field_rect().has_point(pos):
		sel_cell = -1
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
	banner_t = maxf(0.0, banner_t - clamped)
	msg_t = maxf(0.0, msg_t - clamped)

func step_sim(dt: float) -> void:
	t_run += dt
	if wave_active and not spawn_queue.is_empty():
		spawn_t -= dt
		if spawn_t <= 0.0 and raccoons.size() < 55:
			spawn_t = maxf(0.36, 0.58 - float(wave) * 0.02)
			spawn_raccoon(str(spawn_queue.pop_front()))
	_move_raccoons(dt)
	if finished:
		return
	_fire_cannons(dt)
	_move_projectiles(dt)
	# floaters
	var i: int = floaters.size() - 1
	while i >= 0:
		floaters[i]["t"] = float(floaters[i]["t"]) + dt
		var fp: Vector2 = floaters[i]["p"]
		floaters[i]["p"] = fp + Vector2(0, -34.0) * dt
		if float(floaters[i]["t"]) > 1.15:
			floaters.remove_at(i)
		i -= 1
	# lose check: shelf empty and no carrier left to recover a loaf from
	if loaves <= 0 and not finished:
		var carrier_out: bool = false
		for r_v in raccoons:
			var r: Dictionary = r_v
			if bool(r["alive"]) and int(r["carrying"]) > 0:
				carrier_out = true
		if not carrier_out:
			finished = true
			_round_finish()
			game_over(false, "The raccoons emptied the shelf on wave %d. Stopped: %d." % [wave, kills])
			return
	# wave cleared?
	if wave_active and spawn_queue.is_empty() and raccoons.is_empty() and not finished:
		wave_active = false
		var bonus: int = 24 + wave * 5
		flour += bonus
		add_score(60 + wave * 15)
		if wave >= waves_total:
			add_score(loaves * 50)
			finished = true
			_round_finish()
			game_over(true, "Bakery saved! %d loaves left, %d raccoons stopped." % [loaves, kills])
		else:
			banner_text = "Wave %d cleared!  +%d flour" % [wave, bonus]
			banner_t = 1.9
			sfx("success", 1.1)
			_round_save()

func slick_factor_at(p: Vector2) -> float:
	var f: Rect2 = field_rect()
	var col: int = int(floor((p.x - f.position.x) / cell_w()))
	var row: int = int(floor((p.y - f.position.y) / cell_h()))
	if col < 0 or col >= COLS or row < 0 or row >= ROWS:
		return 1.0
	var occ: int = int(cells[cell_index(col, row)]["occ"])
	if occ >= 0 and str(defences[occ]["type"]) == "slick":
		var lvl: int = int(defences[occ]["lvl"])
		return [0.45, 0.38, 0.30][lvl - 1]
	return 1.0

func drain_slicks(dt: float) -> void:
	var i: int = defences.size() - 1
	while i >= 0:
		var def: Dictionary = defences[i]
		if str(def["type"]) == "slick":
			var centre: Vector2 = cells[int(def["cell"])]["centre"]
			var drain: float = 0.0
			for r_v in raccoons:
				var r: Dictionary = r_v
				if bool(r["alive"]) and (r["p"] as Vector2).distance_to(centre) < cell_w() * 0.55:
					drain += dt * 0.9
			if drain > 0.0:
				def["charges"] = float(def["charges"]) - drain
				if float(def["charges"]) <= 0.0:
					burst(centre, Color(0.85, 0.35, 0.50), 14, 200.0)
					floaters.append({"p": centre + Vector2(0, -44),
						"text": "Slick used up", "t": 0.0, "col": Color(0.60, 0.20, 0.35)})
					if sel_cell == int(def["cell"]):
						sel_cell = -1
					remove_defence(i)
		i -= 1

func _move_raccoons(dt: float) -> void:
	drain_slicks(dt)
	var i: int = raccoons.size() - 1
	while i >= 0:
		var r: Dictionary = raccoons[i]
		if not bool(r["alive"]):
			raccoons.remove_at(i)
			i -= 1
			continue
		r["flash"] = maxf(0.0, float(r["flash"]) - dt)
		r["blind_t"] = maxf(0.0, float(r["blind_t"]) - dt)
		r["slow_t"] = maxf(0.0, float(r["slow_t"]) - dt)
		r["chew_sfx_t"] = maxf(0.0, float(r["chew_sfx_t"]) - dt)
		var path: Array = r["path"]
		if path.is_empty():
			_reach_end(r)
			if finished:
				return
			if not bool(r["alive"]):
				raccoons.remove_at(i)
			i -= 1
			continue
		if float(r["blind_t"]) > 0.0:
			i -= 1
			continue
		var heading: Vector2i = path[0]
		var target: Vector2 = cell_centre(float(heading.x), float(heading.y))
		var p: Vector2 = r["p"]
		# barricade in the way? stop and chew
		if heading.x >= 0 and heading != (r["cell"] as Vector2i):
			var occ: int = int(cells[cell_index(heading.x, heading.y)]["occ"])
			if occ >= 0 and str(defences[occ]["type"]) == "pin" \
					and p.distance_to(target) <= cell_w() * 0.60:
				_chew(r, occ, dt)
				i -= 1
				continue
		var sf: float = slick_factor_at(p)
		if float(r["slow_t"]) > 0.0:
			sf = minf(sf, 0.55)
		var spd: float = float(r["speed"]) * sf
		if str(r["state"]) == "flee":
			spd *= 1.22
		var move: float = spd * dt
		var d: float = p.distance_to(target)
		if d > 1.0:
			r["face"] = 1.0 if target.x >= p.x else -1.0
		if d <= move:
			r["p"] = target
			r["cell"] = heading
			path.pop_front()
			r["path"] = path
			if path.is_empty():
				_reach_end(r)
				if finished:
					return
				if not bool(r["alive"]):
					raccoons.remove_at(i)
		else:
			r["p"] = p + (target - p).normalized() * move
		i -= 1

func _chew(r: Dictionary, def_idx: int, dt: float) -> void:
	var def: Dictionary = defences[def_idx]
	def["hp"] = float(def["hp"]) - float(r["chew"]) * dt
	var centre: Vector2 = cells[int(def["cell"])]["centre"]
	if float(r["chew_sfx_t"]) <= 0.0:
		r["chew_sfx_t"] = 0.38
		sfx("bounce", rng.randf_range(0.55, 0.75))
		burst(centre + Vector2(-18, 6), Color(0.85, 0.68, 0.42), 5, 150.0)
	if float(def["hp"]) <= 0.0:
		burst(centre, Color(0.85, 0.68, 0.42), 26, 320.0)
		popup(centre + Vector2(0, -64), "PINS CHEWED!", accent2())
		sfx("hit", 0.8)
		do_shake(6.0)
		if sel_cell == int(def["cell"]):
			sel_cell = -1
		remove_defence(def_idx)   # also repaths everyone through the gap

func _reach_end(r: Dictionary) -> void:
	if str(r["state"]) == "in":
		# at the bakery door: grab loaves and flee
		var grab: int = mini(int(r["steal"]), loaves)
		loaves -= grab
		r["carrying"] = grab
		r["state"] = "flee"
		var door: Vector2 = cell_centre(float(GOAL.x), float(GOAL.y))
		burst(door + Vector2(24, -20), Color(0.96, 0.75, 0.45), 20, 280.0)
		popup(door + Vector2(-30, -96), "-%d LOAF%s!" % [grab, "S" if grab > 1 else ""], accent2())
		sfx("fail", 0.95)
		do_shake(6.0)
		buzz(45)
		repath(r)
		# append the off-screen exit step
		var path: Array = r["path"]
		if not path.is_empty():
			var exit_cell: Vector2i = path[path.size() - 1]
			path.append(Vector2i(-1, exit_cell.y))
			r["path"] = path
	else:
		# escaped with the loot
		r["alive"] = false
		if int(r["carrying"]) > 0:
			popup(Vector2(120, (r["p"] as Vector2).y - 70), "LOAF GONE!", accent2())
			sfx("fail", 0.8)

func _fire_cannons(dt: float) -> void:
	for def_v in defences:
		var def: Dictionary = def_v
		if str(def["type"]) != "cannon":
			continue
		def["cd"] = float(def["cd"]) - dt
		def["recoil"] = maxf(0.0, float(def["recoil"]) - dt * 4.5)
		var centre: Vector2 = cells[int(def["cell"])]["centre"]
		var st: Dictionary = def_stats("cannon", int(def["lvl"]))
		# target: loaf carriers first, then whoever is closest to the bakery
		var best: Dictionary = {}
		var best_score: float = -1e9
		for r_v in raccoons:
			var r: Dictionary = r_v
			if not bool(r["alive"]):
				continue
			var rp: Vector2 = r["p"]
			if centre.distance_to(rp) > float(st["range"]):
				continue
			var sc: float = rp.x + (420.0 if int(r["carrying"]) > 0 else 0.0)
			if sc > best_score:
				best_score = sc
				best = r
		if not best.is_empty():
			var tp: Vector2 = best["p"]
			def["angle"] = (tp - centre).angle()
			if float(def["cd"]) <= 0.0 and projectiles.size() < 90:
				def["cd"] = float(st["rate"])
				def["recoil"] = 1.0
				projectiles.append({"p": centre + Vector2(0, -26),
					"aim": tp, "target": best, "dmg": float(st["dmg"]),
					"splash": float(st["splash"]), "t": 0.0})
				sfx("shoot", rng.randf_range(0.62, 0.78))
				burst(centre + Vector2(cos(float(def["angle"])), sin(float(def["angle"]))) * 34.0 + Vector2(0, -26),
					Color(1, 1, 1, 0.9), 6, 130.0)

func _move_projectiles(dt: float) -> void:
	var i: int = projectiles.size() - 1
	while i >= 0:
		var proj: Dictionary = projectiles[i]
		var target: Dictionary = proj["target"]
		if bool(target.get("alive", false)):
			proj["aim"] = target["p"]
		var p: Vector2 = proj["p"]
		var aim: Vector2 = proj["aim"]
		proj["t"] = float(proj["t"]) + dt
		var step_len: float = 520.0 * dt
		if p.distance_to(aim) <= step_len + 10.0 or float(proj["t"]) > 1.6:
			_flour_burst(aim, float(proj["dmg"]), float(proj["splash"]))
			projectiles.remove_at(i)
		else:
			proj["p"] = p + (aim - p).normalized() * step_len
		i -= 1

func _flour_burst(at: Vector2, dmg: float, splash: float) -> void:
	burst(at, Color(1, 1, 1), 22, 300.0)
	burst(at, Color(0.98, 0.92, 0.80), 12, 190.0)
	sfx("pop", rng.randf_range(0.75, 0.95))
	for r_v in raccoons:
		var r: Dictionary = r_v
		if not bool(r["alive"]):
			continue
		if (r["p"] as Vector2).distance_to(at) <= splash + float(r["r"]) * 0.5:
			r["blind_t"] = maxf(float(r["blind_t"]), 0.85)
			r["slow_t"] = maxf(float(r["slow_t"]), 1.6)
			_damage(r, dmg)

func _damage(r: Dictionary, dmg: float) -> void:
	if not bool(r["alive"]):
		return
	r["hp"] = float(r["hp"]) - dmg
	r["flash"] = 0.12
	if float(r["hp"]) > 0.0:
		return
	r["alive"] = false
	kills += 1
	flour += int(r["reward"])
	add_score(int(r["score_v"]))
	var p: Vector2 = r["p"]
	burst(p, Color(0.75, 0.72, 0.78), 20, 300.0)
	floaters.append({"p": p + Vector2(0, -44),
		"text": "+%d flour" % int(r["reward"]), "t": 0.0,
		"col": Color(0.45, 0.32, 0.10)})
	sfx("collect", rng.randf_range(0.95, 1.2))
	if int(r["carrying"]) > 0:
		loaves += int(r["carrying"])
		loaves_saved += int(r["carrying"])
		r["carrying"] = 0
		popup(p + Vector2(0, -96), "LOAF SAVED!", Color(0.45, 0.95, 0.50))
		burst(p + Vector2(0, -30), Color(1.0, 0.85, 0.40), 24, 320.0)
		sfx("success", 1.15)

func hud_text() -> String:
	return "W%d/%d Loaves %d" % [maxi(wave, 1), waves_total, loaves]

# ---------------------------------------------------------------- drawing
func dtext_left(c: Control, text: String, pos: Vector2, fsize: int, color: Color) -> void:
	var tw: float = font_bold.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize).x
	dtext(c, text, pos + Vector2(tw * 0.5, 0), fsize, color)

func ellipse_pts(centre: Vector2, rx: float, ry: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in 22:
		var a: float = float(i) / 22.0 * TAU
		pts.append(centre + Vector2(cos(a) * rx, sin(a) * ry))
	return pts

func draw_game(c: Control) -> void:
	var f: Rect2 = field_rect()
	rrect(c, f, 22, Color(0.52, 0.74, 0.44))
	# village green mow stripes + flowers
	for col in COLS:
		if col % 2 == 0:
			c.draw_rect(Rect2(f.position.x + col * cell_w(), f.position.y,
				cell_w(), f.size.y), Color(1, 1, 1, 0.05))
	for row in ROWS:
		for col in COLS:
			if hash01(float(level * 71 + row * 13 + col * 7)) < 0.32:
				var fp: Vector2 = cell_centre(float(col), float(row)) + Vector2(
					(hash01(float(col * 3 + row)) - 0.5) * 48.0,
					(hash01(float(row * 5 + col)) - 0.5) * 48.0)
				c.draw_circle(fp, 3.4, Color(1.0, 0.92, 0.55, 0.85))
				c.draw_circle(fp + Vector2(8, 4), 2.6, Color(1.0, 0.75, 0.85, 0.8))
	# cobbled lanes
	for cell_v in cells:
		var cell: Dictionary = cell_v
		if str(cell["kind"]) != "street":
			continue
		var centre: Vector2 = cell["centre"]
		var rect := Rect2(centre - Vector2(cell_w(), cell_h()) * 0.5,
			Vector2(cell_w(), cell_h()))
		c.draw_rect(rect, Color(0.78, 0.68, 0.52))
		c.draw_rect(rect, Color(0.62, 0.52, 0.38, 0.55), false, 2.0)
		for k in 3:
			var sp: Vector2 = centre + Vector2(
				(hash01(float(int(cell["col"]) * 7 + int(cell["row"]) * 13 + k)) - 0.5) * 52.0,
				(hash01(float(int(cell["col"]) * 3 + int(cell["row"]) * 17 + k * 5)) - 0.5) * 52.0)
			c.draw_arc(sp, 9.0, 0, TAU, 12, Color(0.66, 0.56, 0.42, 0.7), 2.5, true)
	# lane entry signs
	for lane_row in [1, 3, 5]:
		var ep: Vector2 = cell_centre(0.0, float(lane_row))
		rrect(c, Rect2(ep + Vector2(-34, -58), Vector2(68, 30)), 8,
			Color(0.55, 0.40, 0.24), Color(0.38, 0.27, 0.15), 3)
		dtext(c, "LANE", ep + Vector2(0, -43), 19, Color(1.0, 0.95, 0.85))
	# garden plots
	for i in cells.size():
		var cell: Dictionary = cells[i]
		if str(cell["kind"]) != "plot":
			continue
		var centre: Vector2 = cell["centre"]
		var rect := Rect2(centre - Vector2(cell_w(), cell_h()) * 0.40,
			Vector2(cell_w(), cell_h()) * 0.80)
		rrect(c, rect, 14, Color(0.58, 0.44, 0.30), Color(0.44, 0.32, 0.20), 3)
		for k in 3:
			var yy: float = rect.position.y + rect.size.y * (0.28 + float(k) * 0.22)
			c.draw_line(Vector2(rect.position.x + 9, yy),
				Vector2(rect.position.x + rect.size.x - 9, yy),
				Color(0.47, 0.35, 0.23), 4.0, true)
		if int(cell["occ"]) < 0:
			c.draw_line(centre + Vector2(0, 10), centre + Vector2(0, -8),
				Color(0.32, 0.66, 0.30), 4.0, true)
			c.draw_circle(centre + Vector2(-8, -12), 7.0, Color(0.40, 0.80, 0.38))
			c.draw_circle(centre + Vector2(8, -14), 7.0, Color(0.47, 0.87, 0.42))
			if flour >= 70:
				var pulse: float = 0.55 + 0.35 * sin(t_run * 3.5 + float(i))
				dtext(c, "+", centre + Vector2(0, -30), 34, Color(1, 1, 1, pulse))
	# selected cell highlight + cannon range ring
	if sel_cell >= 0:
		var centre2: Vector2 = cells[sel_cell]["centre"]
		var rect2 := Rect2(centre2 - Vector2(cell_w(), cell_h()) * 0.46,
			Vector2(cell_w(), cell_h()) * 0.92)
		var pulse2: float = 0.65 + 0.35 * sin(t_run * 6.0)
		c.draw_rect(rect2, Color(1.0, 0.90, 0.35, pulse2), false, 5.0)
		var sel_d: Dictionary = selected_defence()
		if not sel_d.is_empty() and str(sel_d["type"]) == "cannon":
			var rng_px: float = float(def_stats("cannon", int(sel_d["lvl"]))["range"])
			c.draw_circle(centre2, rng_px, Color(1.0, 0.90, 0.35, 0.10))
			c.draw_arc(centre2, rng_px, 0, TAU, 56, Color(1.0, 0.90, 0.35, 0.75), 3.0, true)
	_draw_bakery(c)
	# defences: slicks under, then pins and cannons
	for def_v in defences:
		var def: Dictionary = def_v
		if str(def["type"]) == "slick":
			_draw_slick(c, cells[int(def["cell"])]["centre"], def)
	for def_v in defences:
		var def: Dictionary = def_v
		if str(def["type"]) == "pin":
			_draw_pin(c, cells[int(def["cell"])]["centre"], def)
		elif str(def["type"]) == "cannon":
			_draw_cannon(c, cells[int(def["cell"])]["centre"], def, 1.0)
	# raccoons back-to-front
	var sorted: Array = raccoons.duplicate()
	sorted.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return (a["p"] as Vector2).y < (b["p"] as Vector2).y)
	for r_v in sorted:
		var r: Dictionary = r_v
		if bool(r["alive"]):
			_draw_raccoon(c, r)
	for proj_v in projectiles:
		var proj: Dictionary = proj_v
		var p: Vector2 = proj["p"]
		c.draw_circle(p, 15.0, Color(1, 1, 1, 0.55))
		c.draw_circle(p, 10.0, Color(1, 1, 1, 0.95))
		c.draw_circle(p + Vector2(-4, -4), 4.0, Color(0.98, 0.94, 0.86))
	for fl_v in floaters:
		var fl: Dictionary = fl_v
		var col: Color = fl["col"]
		col.a = clampf(1.15 - float(fl["t"]), 0.0, 1.0)
		dtext(c, str(fl["text"]), fl["p"], 26, col)
	c.draw_rect(f, Color(0.40, 0.58, 0.34), false, 5.0)
	if banner_t > 0.0 and banner_text != "":
		var ba: float = clampf(banner_t, 0.0, 1.0)
		rrect(c, Rect2(f.position.x + f.size.x * 0.5 - 270.0, f.position.y + 14.0,
			540.0, 58.0), 20, Color(0.24, 0.17, 0.11, 0.85 * ba))
		dtext(c, banner_text, Vector2(f.position.x + f.size.x * 0.5,
			f.position.y + 43.0), 34, Color(1, 1, 1, ba))
	elif msg_t > 0.0 and msg_text != "":
		rrect(c, Rect2(f.position.x + f.size.x * 0.5 - 250.0, f.position.y + 14.0,
			500.0, 54.0), 20, Color(0.45, 0.16, 0.14, 0.88))
		dtext(c, msg_text, Vector2(f.position.x + f.size.x * 0.5,
			f.position.y + 41.0), 28, Color(1, 1, 1))
	draw_panel(c)

func _draw_bakery(c: Control) -> void:
	var f: Rect2 = field_rect()
	var door: Vector2 = cell_centre(float(GOAL.x), float(GOAL.y))
	var bx: float = f.position.x + f.size.x - 78.0
	var top: float = door.y - 138.0
	# walls + roof + chimney
	rrect(c, Rect2(bx, top + 52, 84, 224), 12, Color(0.98, 0.90, 0.76),
		Color(0.62, 0.45, 0.30), 4)
	c.draw_polygon(PackedVector2Array([Vector2(bx - 12, top + 62),
		Vector2(bx + 42, top - 6), Vector2(bx + 88, top + 62)]),
		PackedColorArray([Color(0.78, 0.38, 0.30)]))
	rrect(c, Rect2(bx + 58, top - 26, 20, 44), 5, Color(0.62, 0.45, 0.38),
		Color(0.45, 0.32, 0.26), 3)
	var puff: float = fmod(t_run * 22.0, 46.0)
	c.draw_circle(Vector2(bx + 68 + puff * 0.25, top - 36 - puff),
		9.0 + puff * 0.22, Color(1, 1, 1, 0.55 - puff * 0.009))
	# striped awning + window of loaves
	for s_i in 4:
		var sx: float = bx - 8.0 + float(s_i) * 25.0
		var stripe: Color = accent2() if s_i % 2 == 0 else Color(0.99, 0.96, 0.90)
		c.draw_polygon(PackedVector2Array([Vector2(sx, top + 96),
			Vector2(sx + 25, top + 96), Vector2(sx + 18, top + 126),
			Vector2(sx - 7, top + 126)]), PackedColorArray([stripe]))
	rrect(c, Rect2(bx + 8, top + 130, 68, 62), 9, Color(0.55, 0.75, 0.85),
		Color(0.62, 0.45, 0.30), 4)
	for k in mini(loaves, 6):
		var lp := Vector2(bx + 22.0 + float(k % 3) * 22.0,
			top + 152.0 + float(k / 3) * 26.0)
		_draw_loaf(c, lp, 0.62)
	# door + sign with loaf count
	rrect(c, Rect2(bx + 18, top + 204, 48, 72), 10, Color(0.55, 0.38, 0.22),
		Color(0.40, 0.27, 0.15), 4)
	c.draw_circle(Vector2(bx + 56, top + 242), 5.0, Color(0.98, 0.82, 0.35))
	rrect(c, Rect2(bx - 34, top + 58, 124, 40), 12, Color(0.55, 0.38, 0.22),
		Color(0.38, 0.26, 0.14), 3)
	dtext(c, "BAKERY %d" % loaves, Vector2(bx + 24, top + 78), 20,
		Color(1.0, 0.94, 0.80))

func _draw_loaf(c: Control, p: Vector2, sc: float) -> void:
	c.draw_polygon(ellipse_pts(p, 17.0 * sc, 11.0 * sc),
		PackedColorArray([Color(0.88, 0.62, 0.34)]))
	c.draw_polygon(ellipse_pts(p + Vector2(0, -3) * sc, 14.0 * sc, 8.0 * sc),
		PackedColorArray([Color(0.95, 0.72, 0.42)]))
	for k in 3:
		var sx: float = -8.0 + float(k) * 8.0
		c.draw_line(p + Vector2(sx - 3, -8) * sc, p + Vector2(sx + 3, -2) * sc,
			Color(0.72, 0.48, 0.24), 2.5 * sc, true)

func _draw_slick(c: Control, centre: Vector2, def: Dictionary) -> void:
	var frac: float = clampf(float(def["charges"]) / maxf(1.0, float(def["maxcharges"])), 0.0, 1.0)
	var rx: float = cell_w() * 0.46 * (0.55 + 0.45 * frac)
	var ry: float = cell_h() * 0.30 * (0.55 + 0.45 * frac)
	c.draw_polygon(ellipse_pts(centre, rx, ry),
		PackedColorArray([Color(0.82, 0.30, 0.48, 0.88)]))
	c.draw_polygon(ellipse_pts(centre + Vector2(-rx * 0.25, -ry * 0.25), rx * 0.45, ry * 0.4),
		PackedColorArray([Color(0.95, 0.52, 0.66, 0.9)]))
	c.draw_arc(centre, rx * 0.72, PI * 1.05, PI * 1.65, 18,
		Color(1, 1, 1, 0.75), 4.0, true)
	for k in int(def["lvl"]):
		c.draw_circle(centre + Vector2(-14.0 + float(k) * 14.0, ry * 0.55), 4.5,
			Color(1.0, 0.88, 0.45))

func _draw_pin(c: Control, centre: Vector2, def: Dictionary) -> void:
	var frac: float = clampf(float(def["hp"]) / maxf(1.0, float(def["maxhp"])), 0.0, 1.0)
	var shake_x: float = 0.0
	if frac < 0.45:
		shake_x = sin(t_run * 26.0 + centre.y) * 1.6
	var base: Vector2 = centre + Vector2(shake_x, 0)
	c.draw_polygon(ellipse_pts(base + Vector2(0, 34), 44, 11),
		PackedColorArray([Color(0, 0, 0, 0.20)]))
	# crate supports either side
	for side in [-1.0, 1.0]:
		rrect(c, Rect2(base + Vector2(side * 34.0 - 13, -6), Vector2(26, 42)), 6,
			Color(0.66, 0.48, 0.29), Color(0.46, 0.32, 0.18), 3)
	# stacked rolling pins across the lane
	for k in 3:
		var py: float = -26.0 + float(k) * 24.0
		var pin_col: Color = Color(0.88, 0.70, 0.47) if k % 2 == 0 else Color(0.82, 0.62, 0.40)
		rrect(c, Rect2(base + Vector2(-40, py - 10), Vector2(80, 20)), 10,
			pin_col, Color(0.58, 0.42, 0.24), 3)
		c.draw_line(base + Vector2(-52, py), base + Vector2(-40, py),
			Color(0.55, 0.38, 0.22), 8.0, true)
		c.draw_line(base + Vector2(40, py), base + Vector2(52, py),
			Color(0.55, 0.38, 0.22), 8.0, true)
	# level pips + chew damage cracks and HP bar
	for k in int(def["lvl"]):
		c.draw_circle(base + Vector2(-14.0 + float(k) * 14.0, -44), 5.0,
			Color(1.0, 0.88, 0.45))
	if frac < 0.7:
		c.draw_polyline(PackedVector2Array([base + Vector2(-24, -34),
			base + Vector2(-10, -14), base + Vector2(-20, 4),
			base + Vector2(-6, 24)]), Color(0.40, 0.28, 0.16), 3.0, true)
	if frac < 0.4:
		c.draw_polyline(PackedVector2Array([base + Vector2(26, -30),
			base + Vector2(12, -8), base + Vector2(24, 12)]),
			Color(0.40, 0.28, 0.16), 3.0, true)
	var bar := Rect2(centre + Vector2(-36, 42), Vector2(72, 10))
	rrect(c, bar, 5, Color(0, 0, 0, 0.40))
	if frac > 0.02:
		rrect(c, Rect2(bar.position, Vector2(72.0 * frac, 10)), 5,
			Color(0.45, 0.90, 0.45).lerp(Color(0.98, 0.40, 0.30), 1.0 - frac))

func _draw_cannon(c: Control, centre: Vector2, def: Dictionary, alpha: float) -> void:
	var angle: float = float(def["angle"])
	var recoil: float = float(def["recoil"])
	c.draw_polygon(ellipse_pts(centre + Vector2(0, 32), 40, 12),
		PackedColorArray([Color(0, 0, 0, 0.20 * alpha)]))
	# flour sacks at the base
	for side in [-1.0, 1.0]:
		var sp: Vector2 = centre + Vector2(side * 30.0, 20.0)
		rrect(c, Rect2(sp - Vector2(16, 20), Vector2(32, 38)), 12,
			Color(0.94, 0.88, 0.74, alpha), Color(0.66, 0.56, 0.40, alpha), 3)
		c.draw_line(sp + Vector2(-16, -8), sp + Vector2(16, -8),
			Color(0.66, 0.56, 0.40, alpha), 4.0, true)
	# wooden mortar body
	rrect(c, Rect2(centre - Vector2(30, 6), Vector2(60, 40)), 12,
		Color(0.62, 0.44, 0.27, alpha), Color(0.44, 0.30, 0.17, alpha), 4)
	# barrel aimed at the target, kicking back on fire
	var dir := Vector2(cos(angle), sin(angle))
	var pivot: Vector2 = centre + Vector2(0, -16) - dir * recoil * 7.0
	var muzzle: Vector2 = pivot + dir * 46.0
	var perp := Vector2(-dir.y, dir.x)
	c.draw_polygon(PackedVector2Array([pivot + perp * 15.0, pivot - perp * 15.0,
		muzzle - perp * 19.0, muzzle + perp * 19.0]),
		PackedColorArray([Color(0.48, 0.50, 0.56, alpha)]))
	c.draw_line(muzzle + perp * 19.0, muzzle - perp * 19.0,
		Color(0.30, 0.32, 0.38, alpha), 7.0, true)
	c.draw_circle(pivot, 17.0, Color(0.72, 0.52, 0.32, alpha))
	c.draw_circle(pivot, 8.0, Color(0.50, 0.36, 0.21, alpha))
	# flour dusting + level pips
	c.draw_circle(centre + Vector2(-12, -30), 7.0, Color(1, 1, 1, 0.85 * alpha))
	c.draw_circle(centre + Vector2(10, -34), 5.5, Color(1, 1, 1, 0.75 * alpha))
	for k in int(def["lvl"]):
		c.draw_circle(centre + Vector2(-14.0 + float(k) * 14.0, 44), 5.0,
			Color(1.0, 0.88, 0.45, alpha))

func _draw_raccoon(c: Control, r: Dictionary) -> void:
	var p: Vector2 = r["p"]
	var seed_v: float = float(r["seed"])
	var face: float = float(r["face"])
	var rr: float = float(r["r"])
	var kind: String = str(r["kind"])
	var grey := Color(0.55, 0.55, 0.60)
	if kind == "chunky" or kind == "boss":
		grey = Color(0.48, 0.47, 0.54)
	if float(r["flash"]) > 0.0:
		grey = Color(1, 1, 1)
	var trot: float = sin(t_run * 11.0 + seed_v * 3.0)
	var blind: bool = float(r["blind_t"]) > 0.0
	c.draw_polygon(ellipse_pts(p + Vector2(0, rr * 0.95), rr * 1.05, rr * 0.34),
		PackedColorArray([Color(0, 0, 0, 0.20)]))
	# striped tail trailing behind
	var tail_base: Vector2 = p + Vector2(-face * rr * 0.85, rr * 0.25)
	for k in 4:
		var tp: Vector2 = tail_base + Vector2(-face * float(k) * rr * 0.34,
			-float(k) * rr * 0.16 + sin(t_run * 6.0 + seed_v + float(k)) * 3.0)
		c.draw_circle(tp, rr * (0.34 - float(k) * 0.035),
			grey.darkened(0.35) if k % 2 == 0 else grey.lightened(0.25))
	# legs
	for lx in [-0.55, 0.55]:
		var lp: Vector2 = p + Vector2(lx * rr, rr * 0.72)
		c.draw_line(lp, lp + Vector2(trot * 7.0 * signf(lx), rr * 0.42),
			grey.darkened(0.30), rr * 0.34, true)
	# body + belly
	c.draw_polygon(ellipse_pts(p, rr * 1.12, rr * 0.88), PackedColorArray([grey]))
	c.draw_polygon(ellipse_pts(p + Vector2(face * rr * 0.18, rr * 0.30), rr * 0.68, rr * 0.48),
		PackedColorArray([grey.lightened(0.35)]))
	# head with mask, ears and snout
	var head: Vector2 = p + Vector2(face * rr * 0.95, -rr * 0.55)
	for side in [-1.0, 1.0]:
		c.draw_polygon(PackedVector2Array([
			head + Vector2(side * rr * 0.42 - rr * 0.22, -rr * 0.42),
			head + Vector2(side * rr * 0.42, -rr * 0.95),
			head + Vector2(side * rr * 0.42 + rr * 0.26, -rr * 0.40)]),
			PackedColorArray([grey.darkened(0.18)]))
	c.draw_circle(head, rr * 0.62, grey.lightened(0.12))
	c.draw_polygon(ellipse_pts(head + Vector2(face * rr * 0.30, rr * 0.28), rr * 0.42, rr * 0.30),
		PackedColorArray([Color(0.94, 0.92, 0.90)]))
	c.draw_circle(head + Vector2(face * rr * 0.66, rr * 0.16), rr * 0.13,
		Color(0.16, 0.14, 0.16))
	# bandit mask
	c.draw_polygon(ellipse_pts(head + Vector2(0, -rr * 0.10), rr * 0.58, rr * 0.30),
		PackedColorArray([Color(0.20, 0.19, 0.24)]))
	if blind:
		# flour-white face, dizzy stars
		c.draw_circle(head, rr * 0.60, Color(1, 1, 1, 0.88))
		c.draw_polygon(star_points(head + Vector2(-rr * 0.7, -rr * 0.9), rr * 0.34, rr * 0.16),
			PackedColorArray([Color(1.0, 0.88, 0.40)]))
		c.draw_polygon(star_points(head + Vector2(rr * 0.75, -rr * 0.75), rr * 0.27, rr * 0.13),
			PackedColorArray([Color(1.0, 0.88, 0.40)]))
	else:
		c.draw_circle(head + Vector2(-rr * 0.24, -rr * 0.12), rr * 0.11, Color.WHITE)
		c.draw_circle(head + Vector2(rr * 0.24, -rr * 0.12), rr * 0.11, Color.WHITE)
		c.draw_circle(head + Vector2(-rr * 0.24 + face * 2.0, -rr * 0.12), rr * 0.06,
			Color(0.12, 0.10, 0.12))
		c.draw_circle(head + Vector2(rr * 0.24 + face * 2.0, -rr * 0.12), rr * 0.06,
			Color(0.12, 0.10, 0.12))
	# stolen loaf held overhead
	if int(r["carrying"]) > 0:
		_draw_loaf(c, p + Vector2(0, -rr * 1.55 + trot * 2.5), rr / 20.0)
	# hp bar when hurt
	var frac: float = clampf(float(r["hp"]) / maxf(1.0, float(r["maxhp"])), 0.0, 1.0)
	if frac < 0.999:
		var bar := Rect2(p + Vector2(-rr, -rr * 2.05), Vector2(rr * 2.0, 8))
		rrect(c, bar, 4, Color(0, 0, 0, 0.40))
		if frac > 0.02:
			rrect(c, Rect2(bar.position, Vector2(rr * 2.0 * frac, 8)), 4,
				Color(0.45, 0.90, 0.45).lerp(Color(0.98, 0.40, 0.30), 1.0 - frac))

func draw_panel(c: Control) -> void:
	var px: float = panel_x()
	var panel := Rect2(px, 118.0, 284.0, H() - 136.0)
	rrect(c, panel, 22, Color(0.98, 0.93, 0.80), Color(0.55, 0.42, 0.26), 4)
	var ink_dark := Color(0.24, 0.20, 0.14)
	var pills: Array = [
		["%d flour" % flour, Color(0.96, 0.88, 0.66)],
		["%d loaves" % loaves, Color(0.98, 0.80, 0.50)],
		["Wave %d/%d" % [maxi(wave, 1), waves_total], Color(0.70, 0.86, 0.66)],
	]
	for i in 3:
		var rect := Rect2(px + 12.0 + float(i) * 88.0, 126.0, 84.0, 40.0)
		rrect(c, rect, 14, pills[i][1], Color(0, 0, 0, 0.18), 2)
		dtext(c, str(pills[i][0]), rect.get_center(), 15, ink_dark)
	var info1: String = "Tap a card, then a spot."
	var info2: String = "Cannons: plots. Pins: lanes."
	var sel_d: Dictionary = selected_defence()
	if build_type != "":
		info1 = "%s chosen." % str(def_stats(build_type, 1)["name"])
		info2 = "Now tap where it goes."
	elif not sel_d.is_empty():
		var st: Dictionary = def_stats(str(sel_d["type"]), int(sel_d["lvl"]))
		info1 = "%s  Lv %d" % [str(st["name"]), int(sel_d["lvl"])]
		if str(sel_d["type"]) == "cannon":
			info2 = "Dmg %d  Range %d" % [int(round(float(st["dmg"]))),
				int(round(float(st["range"])))]
		elif str(sel_d["type"]) == "pin":
			info2 = "Pins %d/%d HP" % [int(float(sel_d["hp"])),
				int(float(sel_d["maxhp"]))]
		else:
			info2 = "Stickiness %d left" % int(float(sel_d["charges"]))
	dtext(c, info1, Vector2(px + 142.0, 184.0), 24, ink_dark)
	dtext(c, info2, Vector2(px + 142.0, 208.0), 21, Color(0.38, 0.32, 0.22))
	# defence cards
	for i in DEF_TYPES.size():
		var type: String = DEF_TYPES[i]
		var st2: Dictionary = def_stats(type, 1)
		var rect2: Rect2 = card_rect(i)
		var afford: bool = flour >= int(st2["cost"])
		var chosen: bool = build_type == type
		var card_col: Color = Color(1.0, 0.98, 0.90) if afford else Color(0.88, 0.85, 0.78)
		if chosen:
			card_col = Color(1.0, 0.93, 0.62)
		rrect(c, rect2, 16, card_col,
			Color(0.95, 0.72, 0.20) if chosen else Color(0.65, 0.55, 0.40),
			5 if chosen else 3)
		_draw_card_icon(c, rect2.position + Vector2(48, 52), type,
			1.0 if afford else 0.45)
		var text_col: Color = ink_dark if afford else Color(0.55, 0.52, 0.46)
		dtext_left(c, str(st2["name"]), rect2.position + Vector2(84, 22), 19, text_col)
		dtext_left(c, str(st2["role"]), rect2.position + Vector2(88, 46), 16,
			Color(0.42, 0.37, 0.27) if afford else text_col)
		var where: String = "Garden plot" if type == "cannon" else "Lane cell"
		dtext_left(c, where, rect2.position + Vector2(88, 70), 17,
			Color(0.42, 0.37, 0.27) if afford else text_col)
		var coin_p: Vector2 = rect2.position + Vector2(232, 24)
		c.draw_circle(coin_p, 17.0, Color(0.96, 0.88, 0.66) if afford
			else Color(0.78, 0.74, 0.66))
		c.draw_arc(coin_p, 17.0, 0, TAU, 24, Color(0.66, 0.52, 0.28), 3.0, true)
		dtext(c, str(int(st2["cost"])), coin_p, 20, Color(0.45, 0.33, 0.06))
	# upgrade / sell row
	if not sel_d.is_empty():
		var lvl: int = int(sel_d["lvl"])
		var up_rect: Rect2 = upgrade_rect()
		if lvl < 3:
			var cost: int = upgrade_cost(str(sel_d["type"]), lvl)
			var can: bool = flour >= cost
			rrect(c, up_rect, 16, Color(0.35, 0.72, 0.38) if can
				else Color(0.72, 0.74, 0.70), Color(0, 0, 0, 0.20), 3)
			dtext(c, "Upgrade", up_rect.get_center() + Vector2(0, -17), 26, Color.WHITE)
			dtext(c, str(cost), up_rect.get_center() + Vector2(0, 17), 26, Color.WHITE)
		else:
			rrect(c, up_rect, 16, Color(0.72, 0.74, 0.70), Color(0, 0, 0, 0.20), 3)
			dtext(c, "MAX LEVEL", up_rect.get_center(), 24, Color.WHITE)
		var refund: int = int(round(float(int(sel_d["invested"])) * 0.7))
		rrect(c, sell_rect(), 16, Color(0.85, 0.55, 0.30), Color(0, 0, 0, 0.20), 3)
		dtext(c, "Sell", sell_rect().get_center() + Vector2(0, -17), 26, Color.WHITE)
		dtext(c, str(refund), sell_rect().get_center() + Vector2(0, 17), 26, Color.WHITE)
	else:
		dtext(c, "Raccoons left: %d" % (raccoons.size() + spawn_queue.size()),
			Vector2(px + 142.0, 554.0 + _panel_oy()), 26, Color(0.38, 0.32, 0.22))
	# start wave + speed
	var s_rect: Rect2 = start_rect()
	if wave_active:
		rrect(c, s_rect, 18, Color(0.72, 0.74, 0.70), Color(0, 0, 0, 0.20), 3)
		dtext(c, "Wave %d..." % wave, s_rect.get_center(), 27, Color.WHITE)
	elif wave >= waves_total:
		rrect(c, s_rect, 18, Color(0.72, 0.74, 0.70), Color(0, 0, 0, 0.20), 3)
		dtext(c, "Done", s_rect.get_center(), 27, Color.WHITE)
	else:
		var pulse: float = 0.5 + 0.5 * sin(t_run * 4.5)
		rrect(c, s_rect, 18, Color(0.85, 0.45, 0.25).lightened(pulse * 0.12),
			Color(1, 1, 1, 0.65), 3)
		dtext(c, "Start Wave %d" % (wave + 1), s_rect.get_center(), 27, Color.WHITE)
	rrect(c, speed_rect(), 18, Color(0.30, 0.50, 0.85), Color(1, 1, 1, 0.55), 3)
	dtext(c, "%dx" % speed_mult, speed_rect().get_center(), 34, Color.WHITE)

func _draw_card_icon(c: Control, centre: Vector2, type: String, alpha: float) -> void:
	if type == "cannon":
		# mini mortar: sack, wooden body, tilted barrel
		rrect(c, Rect2(centre + Vector2(-30, 8), Vector2(24, 28)), 9,
			Color(0.94, 0.88, 0.74, alpha), Color(0.66, 0.56, 0.40, alpha), 3)
		rrect(c, Rect2(centre - Vector2(20, 2), Vector2(44, 34)), 10,
			Color(0.62, 0.44, 0.27, alpha), Color(0.44, 0.30, 0.17, alpha), 3)
		var dir := Vector2(0.62, -0.78)
		var pivot: Vector2 = centre + Vector2(2, -8)
		var muzzle: Vector2 = pivot + dir * 38.0
		var perp := Vector2(-dir.y, dir.x)
		c.draw_polygon(PackedVector2Array([pivot + perp * 11.0, pivot - perp * 11.0,
			muzzle - perp * 14.0, muzzle + perp * 14.0]),
			PackedColorArray([Color(0.48, 0.50, 0.56, alpha)]))
		c.draw_line(muzzle + perp * 14.0, muzzle - perp * 14.0,
			Color(0.30, 0.32, 0.38, alpha), 6.0, true)
		c.draw_circle(pivot, 12.0, Color(0.72, 0.52, 0.32, alpha))
		c.draw_circle(muzzle + dir * 12.0, 8.0, Color(1, 1, 1, 0.85 * alpha))
	elif type == "pin":
		for k in 3:
			var py: float = -24.0 + float(k) * 24.0
			rrect(c, Rect2(centre + Vector2(-30, py - 9), Vector2(60, 18)), 9,
				Color(0.88, 0.70, 0.47, alpha), Color(0.58, 0.42, 0.24, alpha), 3)
			c.draw_line(centre + Vector2(-40, py), centre + Vector2(-30, py),
				Color(0.55, 0.38, 0.22, alpha), 7.0, true)
			c.draw_line(centre + Vector2(30, py), centre + Vector2(40, py),
				Color(0.55, 0.38, 0.22, alpha), 7.0, true)
	else:
		c.draw_polygon(ellipse_pts(centre, 36, 24),
			PackedColorArray([Color(0.82, 0.30, 0.48, 0.88 * alpha)]))
		c.draw_polygon(ellipse_pts(centre + Vector2(-9, -6), 17, 10),
			PackedColorArray([Color(0.95, 0.52, 0.66, 0.9 * alpha)]))
		c.draw_arc(centre, 26.0, PI * 1.05, PI * 1.6, 16,
			Color(1, 1, 1, 0.75 * alpha), 4.0, true)

# ---------------------------------------------------------------- bot
func bot_build(type: String, cell_idx: int) -> void:
	if cell_idx < 0:
		return
	press(card_rect(DEF_TYPES.find(type)).get_center())
	press(cells[cell_idx]["centre"])

func def_count(type: String) -> int:
	var n: int = 0
	for def_v in defences:
		if str(def_v["type"]) == type:
			n += 1
	return n

func selftest_step(i: int) -> void:
	if finished:
		return
	if i == 1:
		bot_build("cannon", best_plot())
		return
	if i == 2:
		bot_build("cannon", best_plot())
		return
	if i == 3:
		bot_build("pin", cell_index(5, 3))   # block the middle lane
		return
	if i == 4:
		press(start_rect().get_center())
		return
	if i == 5:
		press(speed_rect().get_center())   # 2x so the wave plays out
		return
	if i < 12 or i % 10 != 0:
		return
	# spend flour sensibly: slick, more pins, more cannons, then upgrades
	if def_count("slick") == 0 and flour >= 35:
		bot_build("slick", cell_index(6, 3))
	elif def_count("pin") < 2 and flour >= 40:
		bot_build("pin", cell_index(5, 1))
	elif def_count("cannon") < 5 and flour >= 70:
		bot_build("cannon", best_plot())
	elif def_count("pin") < 3 and flour >= 40:
		bot_build("pin", cell_index(5, 5))
	else:
		for def_v in defences:
			var def: Dictionary = def_v
			if str(def["type"]) == "cannon" and int(def["lvl"]) < 3 \
					and flour >= upgrade_cost("cannon", int(def["lvl"])):
				press(cells[int(def["cell"])]["centre"])
				press(upgrade_rect().get_center())
				break
	if not wave_active and wave < waves_total:
		press(start_rect().get_center())

# Menu motif (extracted verbatim from core draw_menu_art, "villagebakery" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	# village bakery with a loaf-stealing raccoon sneaking off
	# and a rolling pin barricading the lane in front
	var vbd_hx := center.x - 62.0
	# chimney + smoke puffs
	rrect(c, Rect2(vbd_hx + 52, center.y - 158, 30, 62), 7,
		Color(0.62, 0.45, 0.38), Color(0.45, 0.32, 0.26), 3)
	for vbd_k in 3:
		var vbd_puff := fmod(time_alive * 20.0 + float(vbd_k) * 30.0, 90.0)
		c.draw_circle(Vector2(vbd_hx + 67 + vbd_puff * 0.35,
			center.y - 172 - vbd_puff * 0.55), 11.0 + vbd_puff * 0.16,
			Color(1, 1, 1, 0.60 - vbd_puff * 0.006))
	# walls, roof, awning
	rrect(c, Rect2(vbd_hx - 108, center.y - 62, 216, 168), 16,
		Color(0.98, 0.90, 0.76), Color(0.62, 0.45, 0.30), 5)
	c.draw_polygon(PackedVector2Array([
		Vector2(vbd_hx - 128, center.y - 52), Vector2(vbd_hx, center.y - 142),
		Vector2(vbd_hx + 128, center.y - 52)]),
		PackedColorArray([Color(0.78, 0.38, 0.30)]))
	for vbd_k in 5:
		var vbd_sx := vbd_hx - 100.0 + float(vbd_k) * 40.0
		var vbd_col: Color = accent2() if vbd_k % 2 == 0 else Color(0.99, 0.96, 0.90)
		c.draw_polygon(PackedVector2Array([
			Vector2(vbd_sx, center.y - 34), Vector2(vbd_sx + 40, center.y - 34),
			Vector2(vbd_sx + 32, center.y - 2), Vector2(vbd_sx - 8, center.y - 2)]),
			PackedColorArray([vbd_col]))
	# window full of loaves + door + sign
	rrect(c, Rect2(vbd_hx - 88, center.y + 12, 104, 76), 11,
		Color(0.55, 0.75, 0.85), Color(0.62, 0.45, 0.30), 4)
	for vbd_k in 6:
		var vbd_lp := Vector2(vbd_hx - 62.0 + float(vbd_k % 3) * 34.0,
			center.y + 36.0 + float(vbd_k / 3) * 34.0)
		c.draw_circle(vbd_lp, 15.0, Color(0.92, 0.68, 0.38))
		c.draw_arc(vbd_lp + Vector2(0, -3), 11.0, PI, TAU, 14,
			Color(0.72, 0.48, 0.24), 4.0, true)
	rrect(c, Rect2(vbd_hx + 38, center.y + 22, 56, 84), 12,
		Color(0.55, 0.38, 0.22), Color(0.40, 0.27, 0.15), 4)
	c.draw_circle(Vector2(vbd_hx + 82, center.y + 66), 6.0,
		Color(0.98, 0.82, 0.35))
	rrect(c, Rect2(vbd_hx - 76, center.y - 96, 152, 40), 13,
		Color(0.55, 0.38, 0.22), Color(0.38, 0.26, 0.14), 3)
	dtext(c, "BAKERY", Vector2(vbd_hx, center.y - 76), 30,
		Color(1.0, 0.94, 0.80))
	# raccoon sneaking off with a loaf overhead
	var vbd_rp := center + Vector2(148, 62 + sin(time_alive * 5.0) * 4.0)
	for vbd_k in 4:
		var vbd_tp := vbd_rp + Vector2(44.0 + float(vbd_k) * 17.0,
			16.0 - float(vbd_k) * 9.0)
		c.draw_circle(vbd_tp, 15.0 - float(vbd_k) * 1.6,
			Color(0.36, 0.35, 0.40) if vbd_k % 2 == 0 else Color(0.72, 0.72, 0.76))
	c.draw_circle(vbd_rp, 44.0, Color(0.55, 0.55, 0.60))
	c.draw_circle(vbd_rp + Vector2(-6, 14), 27.0, Color(0.72, 0.72, 0.76))
	var vbd_head := vbd_rp + Vector2(-40, -30)
	for vbd_side in [-1.0, 1.0]:
		c.draw_polygon(PackedVector2Array([
			vbd_head + Vector2(vbd_side * 17.0 - 10, -18),
			vbd_head + Vector2(vbd_side * 17.0, -42),
			vbd_head + Vector2(vbd_side * 17.0 + 12, -16)]),
			PackedColorArray([Color(0.45, 0.45, 0.50)]))
	c.draw_circle(vbd_head, 28.0, Color(0.62, 0.62, 0.66))
	c.draw_circle(vbd_head + Vector2(-12, 10), 15.0, Color(0.94, 0.92, 0.90))
	c.draw_circle(vbd_head + Vector2(-24, 4), 5.5, Color(0.16, 0.14, 0.16))
	rrect(c, Rect2(vbd_head - Vector2(27, 13), Vector2(54, 22)), 11,
		Color(0.20, 0.19, 0.24))
	c.draw_circle(vbd_head + Vector2(-11, -2), 5.0, Color.WHITE)
	c.draw_circle(vbd_head + Vector2(11, -2), 5.0, Color.WHITE)
	c.draw_circle(vbd_head + Vector2(-12, -2), 2.6, Color(0.12, 0.10, 0.12))
	c.draw_circle(vbd_head + Vector2(10, -2), 2.6, Color(0.12, 0.10, 0.12))
	# stolen loaf held high
	var vbd_loaf := vbd_rp + Vector2(-8, -74 + sin(time_alive * 5.0) * 3.0)
	c.draw_circle(vbd_loaf, 24.0, Color(0.92, 0.68, 0.38))
	c.draw_arc(vbd_loaf + Vector2(0, -5), 17.0, PI, TAU, 18,
		Color(0.72, 0.48, 0.24), 6.0, true)
	# rolling pin barricade across the lane in front
	var vbd_pin := center + Vector2(-6, 138)
	rrect(c, Rect2(vbd_pin - Vector2(118, 17), Vector2(236, 34)), 17,
		Color(0.88, 0.70, 0.47), Color(0.58, 0.42, 0.24), 4)
	c.draw_line(vbd_pin + Vector2(-152, 0), vbd_pin + Vector2(-118, 0),
		Color(0.55, 0.38, 0.22), 13.0, true)
	c.draw_line(vbd_pin + Vector2(118, 0), vbd_pin + Vector2(152, 0),
		Color(0.55, 0.38, 0.22), 13.0, true)
	c.draw_polygon(star_points(center + Vector2(196, -96), 20, 9),
		PackedColorArray([accent()]))
