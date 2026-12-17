# Farmstead Fence Defense — landscape tower defense on a farm grid.
# Foxes pathfind (weighted Dijkstra) from the woods to the henhouse.
# The twist: layout is a live decision — fences can be built, sold
# and repaired MID-WAVE, and every change re-routes the foxes.
# Gates are cheap in fox pathing, so foxes funnel through them
# (slowly); fences block, but a fully fenced farm is never a
# soft-lock: foxes chew through the weakest fence instead.
# Defender dogs bark foxes away for wood and score; chickens are
# lives. Distinct from orchard/lighthouse/bakery/glacier/coral/
# mountain/library defenses: no fixed lanes, the maze is yours.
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
	var eco := _round_int(cf, "wood", 0, 100000)
	var liv := _round_int(cf, "chickens", 1, 99)
	var turn := _round_int(cf, "turned", 0, 100000)
	var leak := _round_int(cf, "leaks", 0, 100000)
	var reb := _round_int(cf, "rebuilt", 0, 100000)
	var sp_i := _round_int(cf, "spawn_i", 0, 100000)
	var raw: Variant = cf.get_value("round", "structs", null)
	if lvl == -9999 or wv == -9999 or scr == -9999 or eco == -9999 \
			or liv == -9999 or turn == -9999 or leak == -9999 \
			or reb == -9999 or sp_i == -9999 or not (raw is Array) \
			or (raw as Array).size() > COLS * ROWS \
			or wv >= 8 + mini(lvl - 1, 2):
		return {}
	var structs_s: Array = []
	var seen := {}
	var dogs := 0
	for e_v in raw:
		if not (e_v is Array) or (e_v as Array).size() != 5:
			return {}
		var e: Array = e_v
		var cx := _round_eint(e, 0, 1, COLS - 2)
		var cy := _round_eint(e, 1, 0, ROWS - 1)
		var hp_v := _round_efloat(e, 3, 0.0, 999.0)
		var inv := _round_eint(e, 4, 0, 100000)
		if cx == -9999 or cy == -9999 or hp_v == -99999.0 \
				or inv == -9999 or not (e[2] is String) \
				or not BUILD_TYPES.has(e[2]) or seen.has(cx * 100 + cy) \
				or hp_v > struct_hp(str(e[2])):
			return {}
		if str(e[2]) == "dog":
			dogs += 1
			if dogs > 4:
				return {}
		seen[cx * 100 + cy] = true
		structs_s.append([cx, cy, e[2], hp_v, inv])
	return {"level": lvl, "wave": wv, "score": scr, "wood": eco,
		"chickens": liv, "turned": turn, "leaks": leak, "rebuilt": reb,
		"spawn_i": sp_i, "structs": structs_s}

func _round_save() -> void:
	if not _round_active or wave_active or finished:
		return
	if wave == 0 and score == 0 and structs.is_empty() \
			and wood == 170 + mini(level, 12) * 10 and chickens == 10:
		return
	var structs_s: Array = []
	for p in structs.keys():
		var st: Dictionary = structs[p]
		structs_s.append([p.x, p.y, str(st["kind"]), float(st["hp"]),
			int(st["invested"])])
	var cf := ConfigFile.new()
	cf.set_value("round", "v", 1)
	cf.set_value("round", "level", level)
	cf.set_value("round", "wave", wave)
	cf.set_value("round", "score", score)
	cf.set_value("round", "wood", wood)
	cf.set_value("round", "chickens", chickens)
	cf.set_value("round", "turned", turned)
	cf.set_value("round", "leaks", leaks)
	cf.set_value("round", "rebuilt", rebuilt)
	cf.set_value("round", "spawn_i", spawn_i)
	cf.set_value("round", "structs", structs_s)
	cf.save("user://round.cfg")

func _round_apply(sv: Dictionary) -> void:
	wave = int(sv["wave"])
	score = int(sv["score"])
	wood = int(sv["wood"])
	chickens = int(sv["chickens"])
	turned = int(sv["turned"])
	leaks = int(sv["leaks"])
	rebuilt = int(sv["rebuilt"])
	spawn_i = int(sv["spawn_i"])
	structs.clear()
	for e in sv["structs"]:
		var p := Vector2i(int(e[0]), int(e[1]))
		if structs.has(p):
			continue
		structs[p] = {"kind": str(e[2]), "hp": float(e[3]),
			"maxhp": struct_hp(str(e[2])), "invested": int(e[4]),
			"flash": 0.0, "bark_t": 0.3, "ring_t": 0.0}
	sel_cell = Vector2i(-1, -1)
	build_type = ""
	banner_text = "Resumed — wave %d next" % (wave + 1)
	banner_t = 2.0

const COLS := 11
const ROWS := 7
const CELL := 76.0
const OX := 28.0
const OY := 128.0
const GOAL := Vector2i(10, 3)
const BUILD_TYPES: Array = ["fence", "gate", "dog"]
const SPAWN_ROWS: Array = [1, 3, 5]

var wood: int = 180
var chickens: int = 10
var wave: int = 0
var waves_total: int = 8
var wave_active: bool = false
var spawn_queue: Array = []
var spawn_t: float = 0.0
var spawn_i: int = 0
var speed_mult: int = 1
var structs: Dictionary = {}  # Vector2i -> {kind,hp,maxhp,invested,flash,bark_t,ring_t}
var foxes: Array = []  # {pos,path,path_i,hp,maxhp,spd,kind,slow_t,chew_t,seed,flash}
var floaters: Array = []  # {p,text,t,col}
var build_type: String = ""
var sel_cell := Vector2i(-1, -1)
var banner_text: String = ""
var banner_t: float = 0.0
var msg_text: String = ""
var msg_t: float = 0.0
var t_run: float = 0.0
var finished: bool = false
var turned: int = 0
var leaks: int = 0
var rebuilt: int = 0

func game_config() -> Dictionary:
	return {
		"title": "Farmstead Fence Defense",
		"subtitle": "Rebuild fences mid-wave!",
		"howto": "Foxes slip out of the woods and pathfind to the henhouse. Tap a card, then tap a field square to build. Survive every wave with your chickens safe.\n\nFences block foxes, but a fully fenced farm just makes them chew through — watch fence health and REPAIR or REBUILD mid-wave, because every change re-routes the foxes at once. Gates funnel foxes: they make for a gate and squeeze through slowly, so put a defender dog where the gate lets them out. Dogs bark foxes away for wood.\n\nTap a fence to repair or sell it. Selling a fence mid-wave to open a better route is fair play — the layout is part of every wave.",
		"hint": "Fence the foxes. Mid-wave too!",
		"motif": "farmsteadfence",
		"has_levels": true,
		"bg_top": Color(0.137, 0.251, 0.165), "bg_bot": Color(0.239, 0.173, 0.102),
		"accent": Color(1.0, 0.722, 0.302), "accent2": Color(0.498, 0.831, 0.498),
		"panel": Color(0.110, 0.165, 0.110, 0.95),
	}

# ---------------------------------------------------------------- layout
func panel_x() -> float:
	return W() - 308.0

func cell_centre(p: Vector2i) -> Vector2:
	return Vector2(OX + (float(p.x) + 0.5) * CELL,
		OY + (float(p.y) + 0.5) * CELL)

func cell_at(pos: Vector2) -> Vector2i:
	var gx: int = int(floor((pos.x - OX) / CELL))
	var gy: int = int(floor((pos.y - OY) / CELL))
	if gx < 0 or gy < 0 or gx >= COLS or gy >= ROWS:
		return Vector2i(-1, -1)
	return Vector2i(gx, gy)

func card_rect(i: int) -> Rect2:
	return Rect2(panel_x() + 12.0, 204.0 + float(i) * 80.0 + _panel_oy() * float(i + 1) / 3.0, 268.0, 74.0)

func repair_rect() -> Rect2:
	# Patch6 D: dead space below repair row reclaimed; repair/start rows 88 visual+hit
	return Rect2(panel_x() + 12.0, 448.0 + _panel_oy(), 150.0, 88.0)

func sell_rect() -> Rect2:
	return Rect2(panel_x() + 174.0, 448.0 + _panel_oy(), 106.0, 88.0)

func start_rect() -> Rect2:
	return Rect2(panel_x() + 12.0, 608.0 + _panel_oy(), 180.0, 88.0)

func speed_rect() -> Rect2:
	return Rect2(panel_x() + 200.0, 608.0 + _panel_oy(), 80.0, 88.0)

func hash01(n: float) -> float:
	var v: float = sin(n * 12.9898) * 43758.5453
	return v - floor(v)

# ---------------------------------------------------------------- economy
func build_cost(type: String) -> int:
	match type:
		"fence": return 10
		"gate": return 18
		"dog": return 55
	return 10

func build_name(type: String) -> String:
	match type:
		"fence": return "Fence"
		"gate": return "Gate"
		"dog": return "Defender Dog"
	return type

func struct_hp(type: String) -> float:
	match type:
		"fence": return 95.0
		"gate": return 70.0
		"dog": return 999.0
	return 95.0

func dog_count() -> int:
	var n: int = 0
	for k in structs.keys():
		if str(structs[k]["kind"]) == "dog":
			n += 1
	return n

func reset_game() -> void:
	var _sv := _round_take()
	if not _sv.is_empty():
		level = int(_sv["level"])
	_round_active = false
	wood = 170 + mini(level, 12) * 10
	chickens = 10
	wave = 0
	waves_total = 8 + mini(level - 1, 2)
	wave_active = false
	spawn_queue.clear()
	spawn_t = 0.0
	spawn_i = 0
	speed_mult = 1
	structs.clear()
	foxes.clear()
	floaters.clear()
	build_type = ""
	sel_cell = Vector2i(-1, -1)
	banner_text = ""
	banner_t = 0.0
	msg_text = ""
	msg_t = 0.0
	t_run = 0.0
	finished = false
	turned = 0
	leaks = 0
	rebuilt = 0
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

func add_floater(pos: Vector2, text: String, col: Color) -> void:
	floaters.append({"p": Vector2(clampf(pos.x, 150.0, 810.0),
		clampf(pos.y, 176.0, 640.0)), "text": text, "t": 0.0, "col": col})

# ---------------------------------------------------------------- pathing
# Weighted Dijkstra to the henhouse. Gates are cheap (foxes funnel
# to them), open field costs more, fences cost a fortune so foxes
# only chew when there is no other way — never a soft-lock. Dog
# squares are impassable; at most 4 dogs can never seal 7 rows.
func find_path(from: Vector2i) -> Array:
	if from == GOAL:
		return [GOAL]
	var dist: Dictionary = {from: 0}
	var prev: Dictionary = {from: from}
	var open_list: Array = [from]
	var dirs: Array = [Vector2i(1, 0), Vector2i(0, 1),
		Vector2i(0, -1), Vector2i(-1, 0)]
	while not open_list.is_empty():
		var best_i: int = 0
		var best_d: int = int(dist[open_list[0]])
		for i in range(1, open_list.size()):
			var d: int = int(dist[open_list[i]])
			if d < best_d:
				best_d = d
				best_i = i
		var cur: Vector2i = open_list[best_i]
		open_list.remove_at(best_i)
		if cur == GOAL:
			break
		for dir_v in dirs:
			var n: Vector2i = cur + dir_v
			if n.x < 0 or n.y < 0 or n.x >= COLS or n.y >= ROWS:
				continue
			var step_cost: int = 3
			if structs.has(n):
				var kind: String = str(structs[n]["kind"])
				if kind == "dog":
					continue
				elif kind == "gate":
					step_cost = 1
				else:
					step_cost = 60 + int(float(structs[n]["hp"]) / 8.0)
			var nd: int = best_d + step_cost
			if not dist.has(n) or nd < int(dist[n]):
				dist[n] = nd
				prev[n] = cur
				if not open_list.has(n):
					open_list.append(n)
	if not prev.has(GOAL):
		return []
	var path: Array = [GOAL]
	var cur2: Vector2i = GOAL
	while cur2 != from:
		cur2 = prev[cur2]
		path.push_front(cur2)
	return path

func repath_all() -> void:
	for fox_v in foxes:
		var fox: Dictionary = fox_v
		var here: Vector2i = cell_at(fox["pos"])
		if here.x < 0:
			here = Vector2i(0, 3)
		var path: Array = find_path(here)
		if path.size() >= 2:
			fox["path"] = path
			fox["path_i"] = 1

# ---------------------------------------------------------------- building
func fox_on_cell(p: Vector2i) -> bool:
	for fox_v in foxes:
		if cell_at(fox_v["pos"]) == p:
			return true
	return false

func try_build(p: Vector2i) -> bool:
	if p.x < 1 or p.x > COLS - 2 or p.y < 0 or p.y >= ROWS:
		show_msg("Build on the field.")
		sfx("fail", 0.9)
		return false
	if structs.has(p):
		var st: Dictionary = structs[p]
		if build_type == "fence" and str(st["kind"]) == "fence":
			return try_repair(p)
		sel_cell = p
		sfx("tap")
		return false
	if fox_on_cell(p):
		show_msg("A fox is standing there!")
		sfx("fail", 0.9)
		return false
	if build_type == "dog" and dog_count() >= 4:
		show_msg("Four dogs is plenty.")
		sfx("fail", 0.9)
		return false
	var cost: int = build_cost(build_type)
	if wood < cost:
		show_msg("Not enough wood.")
		sfx("fail", 0.9)
		return false
	wood -= cost
	structs[p] = {"kind": build_type, "hp": struct_hp(build_type),
		"maxhp": struct_hp(build_type), "invested": cost,
		"flash": 0.0, "bark_t": 0.3, "ring_t": 0.0}
	sel_cell = p
	if wave_active:
		rebuilt += 1
	burst(cell_centre(p), accent2(), 14, 200.0)
	sfx("pop", 0.9 if build_type == "fence" else 1.05)
	buzz(15)
	repath_all()
	return true

func repair_cost(p: Vector2i) -> int:
	if not structs.has(p):
		return 0
	var st: Dictionary = structs[p]
	var missing: float = float(st["maxhp"]) - float(st["hp"])
	return maxi(1, int(ceil(missing / 12.0)))

func try_repair(p: Vector2i) -> bool:
	if not structs.has(p):
		return false
	var st: Dictionary = structs[p]
	if str(st["kind"]) != "fence":
		show_msg("Only fences need repair.")
		return false
	if float(st["hp"]) >= float(st["maxhp"]) - 0.5:
		show_msg("That fence is sound.")
		sfx("tap", 0.8)
		return false
	var cost: int = repair_cost(p)
	if wood < cost:
		show_msg("Not enough wood.")
		sfx("fail", 0.9)
		return false
	wood -= cost
	st["hp"] = float(st["maxhp"])
	st["flash"] = 0.25
	sel_cell = p
	if wave_active:
		rebuilt += 1
	burst(cell_centre(p), accent(), 16, 220.0)
	sfx("collect", 1.15)
	buzz(15)
	add_floater(cell_centre(p) + Vector2(0, -62), "Repaired!",
		Color(0.75, 1.0, 0.70))
	repath_all()
	return true

func try_sell(p: Vector2i) -> void:
	if not structs.has(p):
		return
	var st: Dictionary = structs[p]
	var refund: int = int(round(float(int(st["invested"])) * 0.6))
	wood += refund
	structs.erase(p)
	sel_cell = Vector2i(-1, -1)
	if wave_active:
		rebuilt += 1
	burst(cell_centre(p), accent2(), 14, 210.0)
	sfx("collect", 0.9)
	add_floater(cell_centre(p) + Vector2(0, -62),
		"+%d wood" % refund, Color(1.0, 0.90, 0.60))
	repath_all()

# ---------------------------------------------------------------- waves
func start_wave() -> void:
	if wave_active or finished or wave >= waves_total:
		return
	wave += 1
	wave_active = true
	spawn_queue.clear()
	var count: int = 7 + wave * 2 + mini(level, 8)
	for i in count:
		var kind: int = 0
		var roll: float = rng.randf()
		if wave >= 3 and roll > 0.86:
			kind = 2
		elif wave >= 2 and roll > 0.58:
			kind = 1
		spawn_queue.append(kind)
	spawn_t = 0.35
	show_banner("Wave %d — foxes in the field!" % wave)
	sfx("select", 0.85)

func spawn_fox(kind: int) -> void:
	var hp_mul: float = (1.0 + float(wave - 1) * 0.26) \
		* (1.0 + float(mini(level - 1, 9)) * 0.08)
	var hp: float = 48.0
	var spd: float = 58.0
	if kind == 1:
		hp = 27.0
		spd = 84.0
	elif kind == 2:
		hp = 125.0
		spd = 46.0
	hp *= hp_mul
	var row: int = int(SPAWN_ROWS[spawn_i % SPAWN_ROWS.size()])
	spawn_i += 1
	var start := Vector2i(0, row)
	foxes.append({"pos": cell_centre(start) + Vector2(-34, 0),
		"path": find_path(start), "path_i": 0,
		"hp": hp, "maxhp": hp, "spd": spd * rng.randf_range(0.92, 1.08),
		"kind": kind, "slow_t": 0.0, "chew_t": 0.0,
		"seed": rng.randf() * 10.0, "flash": 0.0, "face": 1.0})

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
	if sel_cell.x >= 0 and structs.has(sel_cell):
		if repair_rect().has_point(pos) \
				and str(structs[sel_cell]["kind"]) == "fence":
			try_repair(sel_cell)
			return
		if sell_rect().has_point(pos):
			try_sell(sel_cell)
			return
	for i in BUILD_TYPES.size():
		if card_rect(i).has_point(pos):
			var type: String = BUILD_TYPES[i]
			build_type = "" if build_type == type else type
			sfx("tap")
			return
	if pos.x >= panel_x():
		return
	var p: Vector2i = cell_at(pos)
	if p.x < 0:
		return
	if build_type != "":
		try_build(p)
	elif structs.has(p):
		sel_cell = p
		sfx("tap")
	else:
		sel_cell = Vector2i(-1, -1)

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

func step_sim(dt: float) -> void:
	t_run += dt
	banner_t = maxf(0.0, banner_t - dt)
	msg_t = maxf(0.0, msg_t - dt)
	if wave_active and not spawn_queue.is_empty():
		spawn_t -= dt
		if spawn_t <= 0.0:
			spawn_fox(int(spawn_queue.pop_front()))
			spawn_t = clampf(1.05 - float(wave) * 0.05, 0.55, 1.05)
	# defender dogs bark at every fox in range
	for k in structs.keys():
		var st: Dictionary = structs[k]
		st["flash"] = maxf(0.0, float(st["flash"]) - dt)
		st["ring_t"] = maxf(0.0, float(st["ring_t"]) - dt)
		if str(st["kind"]) != "dog":
			continue
		st["bark_t"] = float(st["bark_t"]) - dt
		if float(st["bark_t"]) > 0.0:
			continue
		st["bark_t"] = 0.9
		var centre: Vector2 = cell_centre(k)
		var hit_any: bool = false
		for fox_v in foxes:
			var fox: Dictionary = fox_v
			if centre.distance_to(fox["pos"]) <= 158.0:
				fox["hp"] = float(fox["hp"]) - 16.0
				fox["slow_t"] = maxf(float(fox["slow_t"]), 1.0)
				fox["flash"] = 0.10
				hit_any = true
		if hit_any:
			st["ring_t"] = 0.45
			sfx("hit", 0.65)
			buzz(10)
	var dead: Array = []
	for fox_v in foxes:
		if float(fox_v["hp"]) <= 0.0:
			dead.append(fox_v)
	for fox_d in dead:
		turn_away(fox_d)
	# foxes walk their path, chew fences that bar the way
	var i: int = foxes.size() - 1
	while i >= 0:
		var fox: Dictionary = foxes[i]
		fox["flash"] = maxf(0.0, float(fox["flash"]) - dt)
		fox["slow_t"] = maxf(0.0, float(fox["slow_t"]) - dt)
		var path: Array = fox["path"]
		var path_i: int = int(fox["path_i"])
		if path_i >= path.size():
			fox_leaks(i)
			if finished:
				return
			i -= 1
			continue
		var target_cell: Vector2i = path[path_i]
		var target: Vector2 = cell_centre(target_cell)
		var pos: Vector2 = fox["pos"]
		var to_target: Vector2 = target - pos
		if to_target.x > 2.0:
			fox["face"] = 1.0
		elif to_target.x < -2.0:
			fox["face"] = -1.0
		var chewing: bool = false
		if structs.has(target_cell) \
				and str(structs[target_cell]["kind"]) == "fence":
			if to_target.length() <= CELL * 0.64:
				chewing = true
				var st2: Dictionary = structs[target_cell]
				var chew_dps: float = [10.0, 6.0, 22.0][int(fox["kind"])]
				st2["hp"] = float(st2["hp"]) - chew_dps * dt
				st2["flash"] = 0.12
				fox["chew_t"] = float(fox["chew_t"]) + dt
				if float(fox["chew_t"]) > 0.5:
					fox["chew_t"] = 0.0
					sfx("hit", 1.5)
					burst(pos + to_target.normalized() * 26.0,
						Color(0.85, 0.70, 0.45), 5, 130.0)
				if float(st2["hp"]) <= 0.0:
					structs.erase(target_cell)
					if sel_cell == target_cell:
						sel_cell = Vector2i(-1, -1)
					burst(target, Color(0.80, 0.65, 0.42), 20, 240.0)
					sfx("bounce", 0.7)
					buzz(30)
					add_floater(target + Vector2(0, -64),
						"Fence down!", Color(1.0, 0.62, 0.50))
					repath_all()
		if not chewing:
			var mul: float = 1.0
			var here: Vector2i = cell_at(pos)
			if here.x >= 0 and structs.has(here) \
					and str(structs[here]["kind"]) == "gate":
				mul = 0.42
			if float(fox["slow_t"]) > 0.0:
				mul *= 0.62
			var step: float = float(fox["spd"]) * mul * dt
			if to_target.length() <= maxf(step, 3.0):
				fox["pos"] = target
				fox["path_i"] = path_i + 1
				if target_cell == GOAL:
					fox_leaks(i)
					if finished:
						return
			else:
				fox["pos"] = pos + to_target.normalized() * step
		i -= 1
	var j: int = floaters.size() - 1
	while j >= 0:
		floaters[j]["t"] = float(floaters[j]["t"]) + dt
		if float(floaters[j]["t"]) > 1.1:
			floaters.remove_at(j)
		j -= 1
	if wave_active and spawn_queue.is_empty() and foxes.is_empty():
		wave_active = false
		var bonus: int = 26 + wave * 5
		wood += bonus
		add_score(70 + wave * 20)
		sfx("success", 1.0)
		if wave >= waves_total:
			var win_bonus: int = chickens * 45 + wood
			add_score(win_bonus)
			finish(true,
				"The hens sleep safe tonight!\nFoxes turned: %d  Rebuilt mid-wave: %d  Bonus +%d"
				% [turned, rebuilt, win_bonus])
		else:
			show_banner("Wave %d clear! +%d wood" % [wave, bonus])
			_round_save()

func turn_away(fox: Dictionary) -> void:
	var idx: int = foxes.find(fox)
	if idx < 0:
		return
	var p: Vector2 = fox["pos"]
	var kind: int = int(fox["kind"])
	foxes.remove_at(idx)
	turned += 1
	var reward: int = [6, 5, 14][kind]
	var pts: int = [25, 20, 60][kind]
	wood += reward
	add_score(pts, Vector2(
		clampf(p.x + float(turned % 3 - 1) * 62.0, 150.0, 810.0),
		clampf(p.y - 64.0, 176.0, 620.0)), accent())
	burst(p, Color(0.95, 0.62, 0.30), 16, 240.0)
	sfx("collect", 1.1)

func fox_leaks(idx: int) -> void:
	if idx < 0 or idx >= foxes.size():
		return
	var fox: Dictionary = foxes[idx]
	var dmg: int = 2 if int(fox["kind"]) == 2 else 1
	foxes.remove_at(idx)
	chickens -= dmg
	leaks += 1
	do_shake(8.0)
	buzz(70)
	sfx("hit", 0.8)
	burst(cell_centre(GOAL), Color(1.0, 0.95, 0.85), 22, 280.0)
	add_floater(cell_centre(GOAL) + Vector2(-70, -70),
		"-%d hen%s!" % [dmg, "s" if dmg > 1 else ""],
		Color(1.0, 0.58, 0.50))
	if chickens <= 0:
		finish(false,
			"The foxes emptied the henhouse.\nWaves held: %d of %d"
			% [wave - 1, waves_total])

func finish(win: bool, msg: String) -> void:
	if finished:
		return
	finished = true
	_round_finish()
	game_over(win, msg)

func hud_text() -> String:
	return "W%d/%d Hens %d" % [maxi(wave, 1), waves_total,
		maxi(chickens, 0)]

# ---------------------------------------------------------------- drawing
func ellipse_pts(centre: Vector2, rx: float, ry: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in 28:
		var a: float = float(i) / 28.0 * TAU
		pts.append(centre + Vector2(cos(a) * rx, sin(a) * ry))
	return pts

func draw_game(c: Control) -> void:
	draw_field(c)
	draw_path_preview(c)
	for k in structs.keys():
		draw_struct(c, k, structs[k])
	for fox_v in foxes:
		draw_fox(c, fox_v)
	draw_henhouse(c)
	if banner_t > 0.0:
		var bw: float = 500.0
		rrect(c, Rect2(470.0 - bw / 2.0, 112.0, bw, 54.0), 24,
			Color(0, 0, 0, 0.55))
		dtext(c, banner_text, Vector2(470, 139), 28, accent())
	for fl_v in floaters:
		var fl: Dictionary = fl_v
		var t: float = float(fl["t"])
		var col: Color = fl["col"]
		col.a = clampf(1.15 - t, 0.0, 1.0)
		dtext(c, str(fl["text"]),
			(fl["p"] as Vector2) + Vector2(0, -t * 58.0), 27, col)
	draw_panel(c)

func draw_field(c: Control) -> void:
	var field := Rect2(OX, OY, CELL * float(COLS), CELL * float(ROWS))
	rrect(c, Rect2(OX - 10, OY - 10, field.size.x + 20,
		field.size.y + 20), 22, Color(0.16, 0.26, 0.14),
		Color(0.55, 0.42, 0.24), 3)
	for gy in ROWS:
		for gx in COLS:
			var rect := Rect2(OX + float(gx) * CELL,
				OY + float(gy) * CELL, CELL, CELL)
			var grass: Color = Color(0.34, 0.55, 0.28) \
				if (gx + gy) % 2 == 0 else Color(0.30, 0.50, 0.25)
			if gx == 0:
				grass = Color(0.22, 0.38, 0.22)
			c.draw_rect(rect, grass)
			# grass tufts + occasional wildflower, deterministic
			for t_i in 3:
				var hx: float = hash01(float(gx * 31 + gy * 57 + t_i * 13))
				var hy: float = hash01(float(gx * 17 + gy * 41 + t_i * 29))
				var base: Vector2 = rect.position \
					+ Vector2(10.0 + hx * 56.0, 14.0 + hy * 52.0)
				c.draw_line(base, base + Vector2(-3, -9),
					Color(0.24, 0.44, 0.20), 2.5, true)
				c.draw_line(base, base + Vector2(3, -10),
					Color(0.27, 0.48, 0.22), 2.5, true)
			if hash01(float(gx * 71 + gy * 19)) > 0.82:
				var fp: Vector2 = rect.position + Vector2(52, 24)
				c.draw_circle(fp, 4.5, Color(1.0, 0.85, 0.45))
				c.draw_circle(fp, 2.0, Color(0.95, 0.55, 0.30))
	# crop rows on the far columns, dirt yard by the henhouse
	for gy in ROWS:
		var yard := Rect2(OX + 9.0 * CELL, OY + float(gy) * CELL,
			CELL * 2.0, CELL)
		c.draw_rect(yard, Color(0.55, 0.42, 0.27, 0.35))
	# woods the foxes slip out of
	for gy in ROWS:
		var base: Vector2 = cell_centre(Vector2i(0, gy))
		draw_tree(c, base + Vector2(-6, 6), 1.0)
		if gy % 2 == 0:
			draw_tree(c, base + Vector2(22, -18), 0.72)
	rrect(c, Rect2(14, 100, 128, 36), 16, Color(0, 0, 0, 0.55))
	dtext(c, "THE WOODS", Vector2(78, 118), 17, accent2())
	# buildable-square hints while a card is picked
	if build_type != "":
		var pulse: float = 0.35 + sin(t_run * 6.0) * 0.18
		for gy in ROWS:
			for gx in range(1, COLS - 1):
				var p := Vector2i(gx, gy)
				if structs.has(p):
					continue
				c.draw_arc(cell_centre(p), 13.0, 0, TAU, 20,
					Color(1.0, 0.95, 0.70, pulse), 3.0, true)

func draw_tree(c: Control, base: Vector2, sc: float) -> void:
	c.draw_rect(Rect2(base + Vector2(-5, -6) * sc,
		Vector2(10, 26) * sc), Color(0.38, 0.26, 0.16))
	c.draw_circle(base + Vector2(0, -26) * sc, 26.0 * sc,
		Color(0.16, 0.38, 0.20))
	c.draw_circle(base + Vector2(-16, -14) * sc, 19.0 * sc,
		Color(0.20, 0.44, 0.23))
	c.draw_circle(base + Vector2(16, -14) * sc, 19.0 * sc,
		Color(0.18, 0.41, 0.21))
	c.draw_circle(base + Vector2(-8, -34) * sc, 5.0 * sc,
		Color(0.85, 0.45, 0.30))

func draw_path_preview(c: Control) -> void:
	var path: Array = find_path(Vector2i(0, 3))
	if path.size() < 2:
		return
	for i in range(1, path.size()):
		var a: Vector2 = cell_centre(path[i - 1])
		var b: Vector2 = cell_centre(path[i])
		var through_fence: bool = structs.has(path[i]) \
			and str(structs[path[i]]["kind"]) == "fence"
		var through_gate: bool = structs.has(path[i]) \
			and str(structs[path[i]]["kind"]) == "gate"
		for s_i in 3:
			var t: float = (float(s_i) + 0.5) / 3.0 \
				+ sin(t_run * 3.0) * 0.03
			var p: Vector2 = a.lerp(b, clampf(t, 0.05, 0.95))
			var col: Color = Color(1.0, 0.95, 0.80, 0.40)
			if through_fence:
				col = Color(1.0, 0.45, 0.38, 0.75)
			elif through_gate:
				col = Color(0.65, 1.0, 0.70, 0.70)
			c.draw_circle(p, 5.0, col)
			c.draw_circle(p + Vector2(-6, -5), 2.6, col)
			c.draw_circle(p + Vector2(6, -5), 2.6, col)

func draw_struct(c: Control, p: Vector2i, st: Dictionary) -> void:
	var centre: Vector2 = cell_centre(p)
	var kind: String = str(st["kind"])
	var flash: float = float(st["flash"])
	if kind == "dog" and float(st["ring_t"]) > 0.0:
		var rt: float = 1.0 - float(st["ring_t"]) / 0.45
		c.draw_arc(centre, 30.0 + rt * 128.0, 0, TAU, 40,
			Color(1.0, 0.95, 0.75, 0.55 * (1.0 - rt)), 5.0, true)
	if p == sel_cell:
		c.draw_arc(centre, 42.0, 0, TAU, 36,
			Color(1.0, 0.92, 0.45), 4.0, true)
		if kind == "dog":
			c.draw_arc(centre, 158.0, 0, TAU, 48,
				Color(1.0, 0.92, 0.45, 0.45), 3.0, true)
	if kind == "fence":
		draw_fence(c, centre, 1.0, flash,
			clampf(float(st["hp"]) / float(st["maxhp"]), 0.0, 1.0))
	elif kind == "gate":
		draw_gate(c, centre, 1.0, flash)
	else:
		draw_dog(c, centre, 1.0, float(st["ring_t"]) > 0.0)
	# fence health bar once chewed
	if kind == "fence":
		var frac: float = clampf(float(st["hp"]) / float(st["maxhp"]),
			0.0, 1.0)
		if frac < 0.99:
			rrect(c, Rect2(centre.x - 30, centre.y - 52, 60, 11), 5,
				Color(0, 0, 0, 0.55))
			rrect(c, Rect2(centre.x - 28, centre.y - 50,
				56.0 * frac, 7), 4,
				Color(0.55, 0.88, 0.55) if frac > 0.35
				else Color(0.95, 0.45, 0.40))

func draw_fence(c: Control, centre: Vector2, sc: float,
		flash: float, frac: float) -> void:
	var wood_col: Color = Color(0.62, 0.45, 0.27)
	if flash > 0.0:
		wood_col = wood_col.lightened(0.4)
	c.draw_polygon(ellipse_pts(centre + Vector2(0, 30) * sc,
		36.0 * sc, 8.0 * sc), PackedColorArray([Color(0, 0, 0, 0.28)]))
	# two rails
	for ry in [-14.0, 12.0]:
		c.draw_rect(Rect2(centre + Vector2(-36, ry - 5) * sc,
			Vector2(72, 10) * sc), wood_col.darkened(0.12))
	# pickets, splintered as health falls
	var pickets: int = 5
	for i in pickets:
		var px: float = -30.0 + float(i) * 15.0
		var ph: float = 62.0
		if frac < 0.55 and i % 2 == 1:
			ph = 40.0
		if frac < 0.30 and i == 2:
			ph = 30.0
		var top: Vector2 = centre + Vector2(px, 30.0 - ph) * sc
		var pts := PackedVector2Array([
			top + Vector2(0, 8) * sc, top + Vector2(6, 0) * sc,
			top + Vector2(12, 8) * sc,
			centre + Vector2(px + 12.0, 30) * sc,
			centre + Vector2(px, 30) * sc])
		c.draw_polygon(pts, PackedColorArray([wood_col]))
		c.draw_polyline(PackedVector2Array([pts[0], pts[1], pts[2],
			pts[3], pts[4], pts[0]]), wood_col.darkened(0.4), 2.0, true)
	if frac < 0.75:
		c.draw_line(centre + Vector2(-18, -22) * sc,
			centre + Vector2(-6, 18) * sc, Color(0.35, 0.24, 0.14),
			3.0 * sc, true)
		c.draw_line(centre + Vector2(16, -26) * sc,
			centre + Vector2(24, 10) * sc, Color(0.35, 0.24, 0.14),
			3.0 * sc, true)

func draw_gate(c: Control, centre: Vector2, sc: float,
		flash: float) -> void:
	var post_col: Color = Color(0.48, 0.33, 0.19)
	if flash > 0.0:
		post_col = post_col.lightened(0.4)
	c.draw_polygon(ellipse_pts(centre + Vector2(0, 30) * sc,
		38.0 * sc, 8.0 * sc), PackedColorArray([Color(0, 0, 0, 0.28)]))
	# straw patch foxes squeeze over
	c.draw_polygon(ellipse_pts(centre + Vector2(0, 24) * sc,
		30.0 * sc, 9.0 * sc),
		PackedColorArray([Color(0.85, 0.70, 0.35, 0.8)]))
	# posts with ball tops
	for sx in [-1.0, 1.0]:
		c.draw_rect(Rect2(centre + Vector2(sx * 32.0 - 6.0, -34) * sc,
			Vector2(12, 66) * sc), post_col)
		c.draw_circle(centre + Vector2(sx * 32.0, -38) * sc,
			8.0 * sc, Color(0.72, 0.52, 0.30))
	# crossbar sign
	c.draw_rect(Rect2(centre + Vector2(-38, -46) * sc,
		Vector2(76, 11) * sc), post_col.darkened(0.08))
	# the gate door, ajar and swinging gently
	var swing: float = sin(t_run * 2.4 + centre.x * 0.05) * 0.16
	var hinge: Vector2 = centre + Vector2(-26, -26) * sc
	var door_w: float = 52.0 * sc
	var lean: float = swing
	var corners: Array = [Vector2(0, 0), Vector2(door_w, lean * 30.0),
		Vector2(door_w, 52.0 * sc + lean * 30.0), Vector2(0, 52.0 * sc)]
	var pts := PackedVector2Array()
	for cv in corners:
		pts.append(hinge + cv)
	c.draw_polygon(pts, PackedColorArray([Color(0.70, 0.50, 0.30)]))
	for i in 4:
		var t: float = float(i) / 3.0
		c.draw_line(hinge + Vector2(door_w * t, lean * 30.0 * t),
			hinge + Vector2(door_w * t, 52.0 * sc + lean * 30.0 * t),
			Color(0.50, 0.35, 0.20), 3.0 * sc, true)
	c.draw_line(hinge + Vector2(2, 6) * sc,
		hinge + Vector2(door_w - 2.0, 46.0 * sc + lean * 30.0),
		Color(0.50, 0.35, 0.20), 4.0 * sc, true)
	c.draw_circle(hinge + Vector2(door_w - 8.0,
		26.0 * sc + lean * 30.0), 4.5 * sc, Color(0.30, 0.22, 0.14))

func draw_dog(c: Control, centre: Vector2, sc: float,
		barking: bool) -> void:
	var bob: float = sin(t_run * 5.0 + centre.x * 0.05) * 2.0
	var p: Vector2 = centre + Vector2(0, bob)
	c.draw_polygon(ellipse_pts(centre + Vector2(0, 28) * sc,
		34.0 * sc, 8.0 * sc), PackedColorArray([Color(0, 0, 0, 0.30)]))
	var coat: Color = Color(0.92, 0.88, 0.80)
	var patch: Color = Color(0.45, 0.32, 0.20)
	# tail, wagging hard when barking
	var wag: float = sin(t_run * (18.0 if barking else 7.0)) * 0.5
	c.draw_line(p + Vector2(-26, 2) * sc,
		p + Vector2(-42, -14.0 + wag * 12.0) * sc, coat, 8.0 * sc, true)
	c.draw_circle(p + Vector2(-42, -14.0 + wag * 12.0) * sc,
		6.0 * sc, patch)
	# legs
	for lx in [-18.0, -8.0, 12.0, 22.0]:
		c.draw_line(p + Vector2(lx, 14) * sc,
			p + Vector2(lx, 30) * sc, coat.darkened(0.08), 7.0 * sc, true)
	# body with a saddle patch
	c.draw_polygon(ellipse_pts(p + Vector2(0, 2) * sc,
		32.0 * sc, 19.0 * sc), PackedColorArray([coat]))
	c.draw_polygon(ellipse_pts(p + Vector2(-8, -4) * sc,
		17.0 * sc, 12.0 * sc), PackedColorArray([patch]))
	# head, floppy ear, snout
	c.draw_circle(p + Vector2(30, -14) * sc, 16.0 * sc, coat)
	c.draw_polygon(ellipse_pts(p + Vector2(24, -20) * sc,
		8.0 * sc, 14.0 * sc), PackedColorArray([patch]))
	c.draw_polygon(ellipse_pts(p + Vector2(44, -8) * sc,
		11.0 * sc, 8.0 * sc), PackedColorArray([coat]))
	c.draw_circle(p + Vector2(53, -10) * sc, 4.5 * sc,
		Color(0.16, 0.13, 0.12))
	c.draw_circle(p + Vector2(34, -18) * sc, 3.5 * sc,
		Color(0.12, 0.10, 0.09))
	# red bandana collar
	c.draw_arc(p + Vector2(22, -4) * sc, 13.0 * sc, 0.4, 2.4, 14,
		Color(0.85, 0.28, 0.26), 6.0 * sc, true)
	if barking:
		for i in 3:
			var a: float = -0.5 + float(i) * 0.5
			var bp: Vector2 = p + Vector2(58, -10) * sc \
				+ Vector2(cos(a), sin(a)) * 16.0 * sc
			c.draw_arc(bp, 8.0 * sc, a - 0.7, a + 0.7, 10,
				Color(1.0, 0.95, 0.75, 0.9), 3.5 * sc, true)

func draw_henhouse(c: Control) -> void:
	var centre: Vector2 = cell_centre(GOAL)
	# coop on stilts with a ramp, right of the goal square
	var base: Vector2 = centre + Vector2(6, 0)
	c.draw_polygon(ellipse_pts(base + Vector2(0, 44), 52.0, 10.0),
		PackedColorArray([Color(0, 0, 0, 0.30)]))
	for sx in [-30.0, 30.0]:
		c.draw_rect(Rect2(base + Vector2(sx - 5, 8), Vector2(10, 38)),
			Color(0.45, 0.32, 0.20))
	rrect(c, Rect2(base + Vector2(-44, -52), Vector2(88, 64)), 10,
		Color(0.78, 0.34, 0.28), Color(0.52, 0.20, 0.17), 3)
	for i in 4:
		c.draw_line(base + Vector2(-44, -36 + float(i) * 16.0),
			base + Vector2(44, -36 + float(i) * 16.0),
			Color(0.62, 0.26, 0.22), 3.0, true)
	# roof
	c.draw_polygon(PackedVector2Array([
		base + Vector2(-54, -50), base + Vector2(0, -88),
		base + Vector2(54, -50)]),
		PackedColorArray([Color(0.42, 0.28, 0.18)]))
	c.draw_line(base + Vector2(-54, -50), base + Vector2(0, -88),
		Color(0.58, 0.40, 0.24), 5.0, true)
	c.draw_line(base + Vector2(54, -50), base + Vector2(0, -88),
		Color(0.58, 0.40, 0.24), 5.0, true)
	# round door + ramp
	c.draw_circle(base + Vector2(-12, -22), 17.0, Color(0.24, 0.15, 0.10))
	c.draw_arc(base + Vector2(-12, -22), 17.0, 0, TAU, 24,
		Color(0.95, 0.80, 0.50), 4.0, true)
	c.draw_polygon(PackedVector2Array([
		base + Vector2(-26, -6), base + Vector2(-2, -6),
		base + Vector2(-44, 44), base + Vector2(-62, 44)]),
		PackedColorArray([Color(0.62, 0.47, 0.30)]))
	# nesting window with an egg
	rrect(c, Rect2(base + Vector2(14, -40), Vector2(24, 24)), 6,
		Color(0.98, 0.88, 0.62), Color(0.52, 0.20, 0.17), 3)
	c.draw_polygon(ellipse_pts(base + Vector2(26, -26), 6.0, 8.0),
		PackedColorArray([Color(1.0, 0.98, 0.92)]))
	# hens pecking in the yard, one per life up to six drawn
	var shown: int = mini(maxi(chickens, 0), 6)
	for i in shown:
		var hx: float = -118.0 + float(i % 3) * 44.0
		var hy: float = -96.0 + float(i / 3) * 196.0
		if i >= 3:
			hx = -96.0 + float(i - 3) * 40.0
		draw_hen(c, centre + Vector2(hx, hy), 0.8,
			hash01(float(i * 37)) * 6.0)
	# heart badge with hens left
	c.draw_circle(Vector2(centre.x + 6, OY - 2), 27.0,
		Color(0, 0, 0, 0.55))
	c.draw_polygon(heart_points(Vector2(centre.x + 6, OY - 3), 18.0),
		PackedColorArray([Color(0.95, 0.40, 0.42)]))
	dtext(c, str(maxi(chickens, 0)), Vector2(centre.x + 6, OY - 2),
		22, Color.WHITE)

func draw_hen(c: Control, p: Vector2, sc: float, seed: float) -> void:
	var peck: float = maxf(0.0, sin(t_run * 2.6 + seed)) * 7.0
	c.draw_polygon(ellipse_pts(p + Vector2(0, 14) * sc,
		18.0 * sc, 5.0 * sc), PackedColorArray([Color(0, 0, 0, 0.25)]))
	for lx in [-6.0, 6.0]:
		c.draw_line(p + Vector2(lx, 6) * sc, p + Vector2(lx, 15) * sc,
			Color(0.92, 0.62, 0.25), 3.0 * sc, true)
	c.draw_polygon(ellipse_pts(p, 19.0 * sc, 14.0 * sc),
		PackedColorArray([Color(0.97, 0.95, 0.90)]))
	c.draw_polygon(PackedVector2Array([
		p + Vector2(-16, -4) * sc, p + Vector2(-28, -18) * sc,
		p + Vector2(-10, -14) * sc]),
		PackedColorArray([Color(0.90, 0.86, 0.78)]))
	var head: Vector2 = p + Vector2(16, -12 + peck) * sc
	c.draw_circle(head, 8.5 * sc, Color(0.97, 0.95, 0.90))
	c.draw_circle(head + Vector2(-2, -9) * sc, 4.5 * sc,
		Color(0.90, 0.28, 0.26))
	c.draw_circle(head + Vector2(4, -8) * sc, 4.0 * sc,
		Color(0.90, 0.28, 0.26))
	c.draw_polygon(PackedVector2Array([
		head + Vector2(7, -2) * sc, head + Vector2(15, 1) * sc,
		head + Vector2(7, 4) * sc]),
		PackedColorArray([Color(0.95, 0.65, 0.22)]))
	c.draw_circle(head + Vector2(3, -2) * sc, 2.2 * sc,
		Color(0.12, 0.10, 0.09))

func draw_fox(c: Control, fox: Dictionary) -> void:
	var p: Vector2 = fox["pos"]
	var kind: int = int(fox["kind"])
	var flash: float = float(fox["flash"])
	var face: float = float(fox["face"])
	var sc: float = [1.0, 0.78, 1.22][kind]
	var trot: float = sin(t_run * 11.0 + float(fox["seed"]) * 9.0)
	var bob: float = absf(trot) * 3.0
	var body_col: Color = Color(0.92, 0.52, 0.22)
	if kind == 2:
		body_col = Color(0.72, 0.38, 0.20)
	if flash > 0.0:
		body_col = Color(1.0, 0.82, 0.55)
	c.draw_polygon(ellipse_pts(p + Vector2(0, 20) * sc,
		30.0 * sc, 7.0 * sc), PackedColorArray([Color(0, 0, 0, 0.30)]))
	# bushy tail with a white tip, streaming behind
	var tail_base: Vector2 = p + Vector2(-26.0 * face, -4 - bob) * sc
	var tail_tip: Vector2 = p + Vector2(-56.0 * face,
		-16.0 + trot * 5.0) * sc
	c.draw_line(tail_base, tail_tip, body_col.darkened(0.08), 15.0 * sc, true)
	c.draw_circle(tail_tip, 9.0 * sc, Color(0.98, 0.95, 0.88))
	# legs trotting
	for i in 4:
		var lx: float = [-18.0, -10.0, 12.0, 20.0][i] * face
		var swing: float = trot * 8.0 * (1.0 if i % 2 == 0 else -1.0)
		c.draw_line(p + Vector2(lx, 10 - bob) * sc,
			p + Vector2(lx + swing * face, 24) * sc,
			body_col.darkened(0.25), 6.0 * sc, true)
	# body + cream belly
	c.draw_polygon(ellipse_pts(p + Vector2(0, -2 - bob) * sc,
		31.0 * sc, 17.0 * sc), PackedColorArray([body_col]))
	c.draw_polygon(ellipse_pts(p + Vector2(4.0 * face, 6 - bob) * sc,
		20.0 * sc, 10.0 * sc),
		PackedColorArray([Color(0.98, 0.90, 0.78)]))
	# head: pointed muzzle, tall ears
	var head: Vector2 = p + Vector2(30.0 * face, -16 - bob) * sc
	for ear in [-1.0, 1.0]:
		var ear_base: Vector2 = head + Vector2(ear * 7.0 * face, -8) * sc
		c.draw_polygon(PackedVector2Array([
			ear_base + Vector2(-6, 2) * sc,
			ear_base + Vector2(ear * 3.0, -17) * sc,
			ear_base + Vector2(7, 0) * sc]),
			PackedColorArray([body_col.darkened(0.12)]))
	c.draw_circle(head, 15.0 * sc, body_col)
	c.draw_polygon(PackedVector2Array([
		head + Vector2(8.0 * face, -5) * sc,
		head + Vector2(26.0 * face, 2) * sc,
		head + Vector2(7.0 * face, 8) * sc]),
		PackedColorArray([Color(0.98, 0.90, 0.78)]))
	c.draw_circle(head + Vector2(25.0 * face, 1) * sc, 3.8 * sc,
		Color(0.14, 0.11, 0.10))
	c.draw_circle(head + Vector2(6.0 * face, -4) * sc, 3.2 * sc,
		Color(0.12, 0.09, 0.08))
	if kind == 2:
		# old sly fox: grey muzzle, scar
		c.draw_line(head + Vector2(-2, -12) * sc,
			head + Vector2(6.0 * face, -2) * sc,
			Color(0.85, 0.80, 0.75), 2.5 * sc, true)
	# hp bar once barked at
	var frac: float = clampf(float(fox["hp"]) / float(fox["maxhp"]),
		0.0, 1.0)
	if frac < 0.99:
		rrect(c, Rect2(p.x - 27, p.y - 50.0 * sc, 54, 10), 5,
			Color(0, 0, 0, 0.55))
		rrect(c, Rect2(p.x - 25, p.y - 48.0 * sc, 50.0 * frac, 6), 3,
			Color(0.55, 0.88, 0.55) if frac > 0.35
			else Color(0.95, 0.45, 0.40))

func draw_panel(c: Control) -> void:
	var px: float = panel_x()
	rrect(c, Rect2(px, 104.0, W() - px - 16.0, H() - 120.0), 24,
		panel_col(), Color(1, 1, 1, 0.22), 2)
	var mid: float = px + 146.0
	dtext(c, "Wood %d" % wood, Vector2(mid, 132), 30, accent())
	dtext(c, "Foxes turned %d" % turned, Vector2(mid, 164), 23,
		Color(0.92, 0.90, 0.80))
	dtext(c, "Hens safe ♥ %d" % maxi(chickens, 0),
		Vector2(mid, 190), 22, Color(1.0, 0.74, 0.68))
	for i in BUILD_TYPES.size():
		var type: String = BUILD_TYPES[i]
		var rect: Rect2 = card_rect(i)
		var cost: int = build_cost(type)
		var afford: bool = wood >= cost
		var card_col: Color = Color(0.16, 0.26, 0.16)
		if build_type == type:
			card_col = Color(0.24, 0.42, 0.24)
		rrect(c, rect, 18, card_col,
			Color(1.0, 0.90, 0.35) if build_type == type
			else Color(1, 1, 1, 0.30),
			4 if build_type == type else 2)
		draw_card_icon(c, type, rect.position + Vector2(46, 40))
		var name_col: Color = Color(1, 1, 1) if afford \
			else Color(1, 1, 1, 0.45)
		dtext(c, build_name(type), rect.position + Vector2(182, 24),
			22, name_col)
		var desc: String = ""
		match type:
			"fence": desc = "Blocks; foxes chew"
			"gate": desc = "Foxes funnel + slow"
			"dog": desc = "Barks foxes away"
		dtext(c, desc, rect.position + Vector2(182, 47), 17,
			Color(1, 1, 1, 0.92))
		dtext(c, "%d wood" % cost, rect.position + Vector2(182, 67),
			20, accent() if afford else Color(1.0, 0.55, 0.5))
	# selected actions / hint line
	if sel_cell.x >= 0 and structs.has(sel_cell):
		var st: Dictionary = structs[sel_cell]
		var kind: String = str(st["kind"])
		var r_rect: Rect2 = repair_rect()
		if kind == "fence":
			var cost2: int = repair_cost(sel_cell)
			var sound: bool = float(st["hp"]) >= float(st["maxhp"]) - 0.5
			rrect(c, r_rect, 16,
				Color(0.35, 0.40, 0.45) if sound or wood < cost2
				else Color(0.16, 0.62, 0.40),
				Color(1, 1, 1, 0.35), 2)
			dtext(c, "Sound" if sound else "Repair %d" % cost2,
				r_rect.get_center(), 24, Color(1, 1, 1))
		else:
			dtext(c, "%s placed" % build_name(kind),
				r_rect.get_center(), 19, Color(1, 1, 1, 0.85))
		var s_rect: Rect2 = sell_rect()
		rrect(c, s_rect, 16, Color(0.62, 0.34, 0.30),
			Color(1, 1, 1, 0.35), 2)
		dtext(c, "Sell", s_rect.get_center(), 25, Color(1, 1, 1))
	else:
		var hint_line: String = "Pick a card to build"
		if build_type != "":
			hint_line = "Tap a field square"
		elif not wave_active and wave < waves_total:
			hint_line = "Build, then start wave"
		dtext(c, hint_line, Vector2(mid, 492 + _panel_oy()), 22,
			Color(1, 1, 1, 0.80))
	if msg_t > 0.0:
		dtext(c, msg_text, Vector2(mid, 552 + _panel_oy()), 19,
			Color(1.0, 0.72, 0.62))
	else:
		dtext(c, "Rebuild any time — even mid-wave",
			Vector2(mid, 552 + _panel_oy()), 17, Color(1, 1, 1, 0.78))
	dtext(c, "Paw prints show the fox route",
		Vector2(mid, 578 + _panel_oy()), 17, Color(1, 1, 1, 0.70))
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

func draw_card_icon(c: Control, type: String, centre: Vector2) -> void:
	if type == "fence":
		draw_fence(c, centre + Vector2(0, 2), 0.82, 0.0, 1.0)
	elif type == "gate":
		draw_gate(c, centre + Vector2(0, 4), 0.80, 0.0)
	else:
		draw_dog(c, centre + Vector2(-4, 2), 0.78, false)

func selftest_step(i: int) -> void:
	if finished:
		return
	# Bot: fence a funnel wall with a gate in the middle, park a dog
	# behind the gate, then run waves at double speed. Mid-wave it
	# repairs chewed fences and extends the layout with new wood.
	if i == 1:
		press(card_rect(0).get_center())
		return
	if i >= 2 and i <= 7:
		var wall: Array = [Vector2i(5, 0), Vector2i(5, 1),
			Vector2i(5, 2), Vector2i(5, 4), Vector2i(5, 5),
			Vector2i(5, 6)]
		press(cell_centre(wall[i - 2]))
		return
	if i == 8:
		press(card_rect(1).get_center())
		return
	if i == 9:
		press(cell_centre(Vector2i(5, 3)))
		return
	if i == 10:
		press(card_rect(2).get_center())
		return
	if i == 11:
		press(cell_centre(Vector2i(6, 3)))
		return
	if i == 12:
		press(speed_rect().get_center())
		return
	if i == 13:
		press(start_rect().get_center())
		return
	if i < 20 or i % 6 != 0:
		return
	# repair the most-chewed fence, mid-wave
	var worst := Vector2i(-1, -1)
	var worst_frac: float = 0.75
	for k in structs.keys():
		var st: Dictionary = structs[k]
		if str(st["kind"]) == "fence":
			var frac: float = float(st["hp"]) / float(st["maxhp"])
			if frac < worst_frac:
				worst_frac = frac
				worst = k
	if worst.x >= 0 and wood >= repair_cost(worst):
		press(card_rect(0).get_center())
		press(cell_centre(worst))
		return
	if not wave_active and wave < waves_total:
		press(start_rect().get_center())
		return
	# spend spare wood: second dog, then a second funnel wall
	if dog_count() < 2 and wood >= build_cost("dog") + 20:
		press(card_rect(2).get_center())
		press(cell_centre(Vector2i(8, 1)))
		return
	var extra: Array = [Vector2i(3, 0), Vector2i(3, 6),
		Vector2i(7, 0), Vector2i(7, 6), Vector2i(8, 5),
		Vector2i(8, 1)]
	for p_v in extra:
		var p: Vector2i = p_v
		if not structs.has(p) and wood >= build_cost("fence") + 10:
			press(card_rect(0).get_center())
			press(cell_centre(p))
			return

# Menu motif (extracted verbatim from core draw_menu_art, "farmsteadfence" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	center.y += 22
	# farm panel: woods and a fox left, a fence wall with a
	# gate in the middle, dog and henhouse right
	var frm_panel := Rect2(center + Vector2(-196, -152),
		Vector2(392, 304))
	rrect(c, frm_panel, 30, Color(0.30, 0.50, 0.26))
	# mown stripes + dirt yard by the henhouse
	for frm_i in 5:
		if frm_i == 0:
			c.draw_polygon(PackedVector2Array([
				center + Vector2(-196, -124),
				center + Vector2(-168, -152),
				center + Vector2(-117, -152),
				center + Vector2(-117, 152),
				center + Vector2(-168, 152),
				center + Vector2(-196, 124)]),
				PackedColorArray([Color(0.34, 0.55, 0.28)]))
		elif frm_i == 4:
			c.draw_polygon(PackedVector2Array([
				center + Vector2(120, -152),
				center + Vector2(168, -152),
				center + Vector2(196, -124),
				center + Vector2(196, 124),
				center + Vector2(168, 152),
				center + Vector2(120, 152)]),
				PackedColorArray([Color(0.34, 0.55, 0.28)]))
		elif frm_i % 2 == 0:
			c.draw_rect(Rect2(center + Vector2(
				-196.0 + float(frm_i) * 79.0, -152),
				Vector2(79, 304)), Color(0.34, 0.55, 0.28))
	c.draw_polygon(PackedVector2Array([
		center + Vector2(84, -152), center + Vector2(168, -152),
		center + Vector2(196, -124), center + Vector2(196, 124),
		center + Vector2(168, 152), center + Vector2(84, 152)]),
		PackedColorArray([Color(0.55, 0.42, 0.27, 0.45)]))
	# sun + clouds
	c.draw_circle(center + Vector2(150, -116), 26.0, accent())
	c.draw_circle(center + Vector2(150, -116), 19.0,
		Color(1.0, 0.86, 0.50))
	for frm_cl in [Vector2(-118, -122), Vector2(28, -130)]:
		c.draw_circle(center + frm_cl, 17.0,
			Color(1, 1, 1, 0.85))
		c.draw_circle(center + frm_cl + Vector2(20, 4), 13.0,
			Color(1, 1, 1, 0.85))
		c.draw_circle(center + frm_cl + Vector2(-20, 5), 12.0,
			Color(1, 1, 1, 0.85))
	# paw-print route: fox -> gate -> henhouse
	for frm_s in 9:
		var frm_t: float = float(frm_s) / 8.0
		var frm_pp: Vector2 = center + Vector2(
			lerpf(-128.0, 92.0, frm_t),
			sin(frm_t * PI) * -18.0 + 26.0)
		c.draw_circle(frm_pp, 5.0, Color(1.0, 0.95, 0.80, 0.65))
		c.draw_circle(frm_pp + Vector2(-6, -5), 2.8,
			Color(1.0, 0.95, 0.80, 0.65))
		c.draw_circle(frm_pp + Vector2(6, -5), 2.8,
			Color(1.0, 0.95, 0.80, 0.65))
	# woods trees down the left edge
	for frm_tr in [Vector2(-146, -96), Vector2(-136, -30),
			Vector2(-148, 44), Vector2(-136, 108)]:
		var frm_tb: Vector2 = center + frm_tr
		c.draw_rect(Rect2(frm_tb + Vector2(-5, 8),
			Vector2(10, 30)), Color(0.38, 0.26, 0.16))
		c.draw_circle(frm_tb + Vector2(0, -16), 30.0,
			Color(0.16, 0.38, 0.20))
		c.draw_circle(frm_tb + Vector2(-18, -2), 21.0,
			Color(0.20, 0.44, 0.23))
		c.draw_circle(frm_tb + Vector2(18, -2), 21.0,
			Color(0.18, 0.41, 0.21))
		c.draw_circle(frm_tb + Vector2(-9, -26), 5.5,
			Color(0.85, 0.45, 0.30))
	# fence wall with a gate gap in the middle
	var frm_fx: float = -34.0
	for frm_seg in [[-146.0, -44.0], [44.0, 146.0]]:
		var frm_y0: float = frm_seg[0]
		var frm_y1: float = frm_seg[1]
		for frm_rail in [-13.0, 13.0]:
			c.draw_rect(Rect2(center + Vector2(
				frm_fx + frm_rail - 4.0, frm_y0),
				Vector2(8, frm_y1 - frm_y0)),
				Color(0.54, 0.39, 0.23))
		var frm_py: float = frm_y0 + 8.0
		while frm_py < frm_y1 - 4.0:
			var frm_picket := PackedVector2Array([
				center + Vector2(frm_fx - 8, frm_py + 7),
				center + Vector2(frm_fx, frm_py - 4),
				center + Vector2(frm_fx + 8, frm_py + 7),
				center + Vector2(frm_fx + 8, frm_py + 20),
				center + Vector2(frm_fx - 8, frm_py + 20)])
			c.draw_polygon(frm_picket,
				PackedColorArray([Color(0.66, 0.48, 0.29)]))
			frm_py += 25.0
	# gate: posts, crossbar, door ajar
	for frm_sy in [-1.0, 1.0]:
		c.draw_rect(Rect2(center + Vector2(frm_fx - 7,
			frm_sy * 40.0 - 8.0), Vector2(14, 16)),
			Color(0.48, 0.33, 0.19))
		c.draw_circle(center + Vector2(frm_fx,
			frm_sy * 40.0), 8.0, Color(0.72, 0.52, 0.30))
	var frm_swing: float = sin(time_alive * 2.4) * 7.0
	var frm_door := PackedVector2Array([
		center + Vector2(frm_fx, -36),
		center + Vector2(frm_fx + 34.0 + frm_swing, -26),
		center + Vector2(frm_fx + 34.0 + frm_swing, 30),
		center + Vector2(frm_fx, 36)])
	c.draw_polygon(frm_door,
		PackedColorArray([Color(0.72, 0.52, 0.31)]))
	c.draw_line(frm_door[0], frm_door[2],
		Color(0.50, 0.35, 0.20), 5.0, true)
	c.draw_line(frm_door[3], frm_door[1],
		Color(0.50, 0.35, 0.20), 5.0, true)
	c.draw_circle(center + Vector2(frm_fx + 27.0 + frm_swing, 2),
		4.5, Color(0.30, 0.22, 0.14))
	# fox trotting toward the gate
	var frm_fox: Vector2 = center + Vector2(-104, 8) \
		+ Vector2(sin(time_alive * 2.0) * 6.0, 0)
	var frm_trot: float = sin(time_alive * 11.0)
	c.draw_line(frm_fox + Vector2(-24, -2),
		frm_fox + Vector2(-54, -16.0 + frm_trot * 5.0),
		Color(0.84, 0.47, 0.20), 15.0, true)
	c.draw_circle(frm_fox + Vector2(-54, -16.0 + frm_trot * 5.0),
		9.0, Color(0.98, 0.95, 0.88))
	for frm_leg in 4:
		var frm_lx: float = [-17.0, -9.0, 11.0, 19.0][frm_leg]
		var frm_sw: float = frm_trot * 8.0 \
			* (1.0 if frm_leg % 2 == 0 else -1.0)
		c.draw_line(frm_fox + Vector2(frm_lx, 10),
			frm_fox + Vector2(frm_lx + frm_sw, 25),
			Color(0.69, 0.39, 0.17), 6.0, true)
	var frm_body := PackedVector2Array()
	for frm_i2 in 21:
		var frm_a: float = float(frm_i2) / 20.0 * TAU
		frm_body.append(frm_fox + Vector2(cos(frm_a) * 31.0,
			-2.0 + sin(frm_a) * 17.0))
	c.draw_polygon(frm_body,
		PackedColorArray([Color(0.92, 0.52, 0.22)]))
	var frm_head: Vector2 = frm_fox + Vector2(30, -15)
	for frm_ear in [-1.0, 1.0]:
		c.draw_polygon(PackedVector2Array([
			frm_head + Vector2(frm_ear * 7.0 - 6.0, -6),
			frm_head + Vector2(frm_ear * 10.0, -24),
			frm_head + Vector2(frm_ear * 7.0 + 7.0, -8)]),
			PackedColorArray([Color(0.81, 0.46, 0.19)]))
	c.draw_circle(frm_head, 15.0, Color(0.92, 0.52, 0.22))
	c.draw_polygon(PackedVector2Array([
		frm_head + Vector2(8, -5), frm_head + Vector2(27, 2),
		frm_head + Vector2(7, 8)]),
		PackedColorArray([Color(0.98, 0.90, 0.78)]))
	c.draw_circle(frm_head + Vector2(26, 1), 3.8,
		Color(0.14, 0.11, 0.10))
	c.draw_circle(frm_head + Vector2(6, -4), 3.2,
		Color(0.12, 0.09, 0.08))
	# defender dog waiting behind the gate
	var frm_dog: Vector2 = center + Vector2(52, 44)
	var frm_wag: float = sin(time_alive * 9.0) * 8.0
	c.draw_line(frm_dog + Vector2(-24, 0),
		frm_dog + Vector2(-40, -16.0 + frm_wag),
		Color(0.92, 0.88, 0.80), 8.0, true)
	c.draw_circle(frm_dog + Vector2(-40, -16.0 + frm_wag),
		6.0, Color(0.45, 0.32, 0.20))
	for frm_lx2 in [-16.0, -7.0, 11.0, 20.0]:
		c.draw_line(frm_dog + Vector2(frm_lx2, 13),
			frm_dog + Vector2(frm_lx2, 29),
			Color(0.85, 0.81, 0.74), 7.0, true)
	var frm_dbody := PackedVector2Array()
	for frm_i3 in 21:
		var frm_a2: float = float(frm_i3) / 20.0 * TAU
		frm_dbody.append(frm_dog + Vector2(cos(frm_a2) * 30.0,
			2.0 + sin(frm_a2) * 18.0))
	c.draw_polygon(frm_dbody,
		PackedColorArray([Color(0.92, 0.88, 0.80)]))
	c.draw_circle(frm_dog + Vector2(-8, -4), 13.0,
		Color(0.45, 0.32, 0.20))
	c.draw_circle(frm_dog + Vector2(28, -13), 15.0,
		Color(0.92, 0.88, 0.80))
	c.draw_circle(frm_dog + Vector2(22, -20), 8.0,
		Color(0.45, 0.32, 0.20))
	c.draw_circle(frm_dog + Vector2(42, -7), 9.0,
		Color(0.92, 0.88, 0.80))
	c.draw_circle(frm_dog + Vector2(50, -9), 4.5,
		Color(0.16, 0.13, 0.12))
	c.draw_circle(frm_dog + Vector2(32, -17), 3.5,
		Color(0.12, 0.10, 0.09))
	c.draw_arc(frm_dog + Vector2(20, -3), 12.0, 0.4, 2.4, 14,
		Color(0.85, 0.28, 0.26), 6.0, true)
	# henhouse with hens in the yard
	var frm_coop: Vector2 = center + Vector2(140, -28)
	for frm_sx in [-28.0, 28.0]:
		c.draw_rect(Rect2(frm_coop + Vector2(frm_sx - 5, 26),
			Vector2(10, 36)), Color(0.45, 0.32, 0.20))
	rrect(c, Rect2(frm_coop + Vector2(-42, -34),
		Vector2(84, 62)), 10, Color(0.78, 0.34, 0.28),
		Color(0.52, 0.20, 0.17), 3)
	c.draw_polygon(PackedVector2Array([
		frm_coop + Vector2(-52, -32),
		frm_coop + Vector2(0, -70),
		frm_coop + Vector2(52, -32)]),
		PackedColorArray([Color(0.42, 0.28, 0.18)]))
	c.draw_circle(frm_coop + Vector2(-11, -4), 16.0,
		Color(0.24, 0.15, 0.10))
	c.draw_arc(frm_coop + Vector2(-11, -4), 16.0, 0, TAU, 24,
		Color(0.95, 0.80, 0.50), 4.0, true)
	rrect(c, Rect2(frm_coop + Vector2(13, -22),
		Vector2(23, 23)), 6, Color(0.98, 0.88, 0.62),
		Color(0.52, 0.20, 0.17), 3)
	for frm_hen in [Vector2(96, 104), Vector2(152, 96),
			Vector2(122, 128)]:
		var frm_hp: Vector2 = center + frm_hen
		c.draw_circle(frm_hp, 15.0, Color(0.97, 0.95, 0.90))
		c.draw_polygon(PackedVector2Array([
			frm_hp + Vector2(-12, -3),
			frm_hp + Vector2(-24, -15),
			frm_hp + Vector2(-7, -11)]),
			PackedColorArray([Color(0.90, 0.86, 0.78)]))
		c.draw_circle(frm_hp + Vector2(13, -10), 7.5,
			Color(0.97, 0.95, 0.90))
		c.draw_circle(frm_hp + Vector2(11, -18), 4.2,
			Color(0.90, 0.28, 0.26))
		c.draw_polygon(PackedVector2Array([
			frm_hp + Vector2(19, -12),
			frm_hp + Vector2(27, -9),
			frm_hp + Vector2(19, -6)]),
			PackedColorArray([Color(0.95, 0.65, 0.22)]))
		c.draw_circle(frm_hp + Vector2(15, -11), 2.0,
			Color(0.12, 0.10, 0.09))
	c.draw_polygon(heart_points(
		center + Vector2(92, -118), 17.0),
		PackedColorArray([Color(0.95, 0.40, 0.42)]))
	rrect(c, frm_panel, 30, Color(0, 0, 0, 0),
		Color(0.42, 0.30, 0.17), 8)
