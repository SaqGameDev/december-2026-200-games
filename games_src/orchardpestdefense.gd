# Orchard Pest Defense — tower defense in an apple orchard. Scarecrows,
# sprinklers and beehives defend the apple trees from waves of pests
# marching along garden paths. Build on soil plots beside the path,
# upgrade towers twice, sell them back, and survive every wave of the
# level before the pests steal all the apples. Landscape.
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
	var liv := _round_int(cf, "apples", 1, 99)
	var kil := _round_int(cf, "kills", 0, 100000)
	var raw: Variant = cf.get_value("round", "towers", null)
	if lvl == -9999 or wv == -9999 or scr == -9999 or eco == -9999 \
			or liv == -9999 or kil == -9999 or not (raw is Array) \
			or (raw as Array).size() > 80 or wv >= 6 + mini(lvl, 4):
		return {}
	var towers_s: Array = []
	var seen := {}
	for e_v in raw:
		if not (e_v is Array) or (e_v as Array).size() != 4:
			return {}
		var e: Array = e_v
		var plot := _round_eint(e, 0, 0, 200)
		var tlvl := _round_eint(e, 2, 1, 3)
		var inv := _round_eint(e, 3, 0, 100000)
		if plot == -9999 or tlvl == -9999 or inv == -9999 \
				or not (e[1] is String) or not TOWER_TYPES.has(e[1]) \
				or seen.has(plot):
			return {}
		seen[plot] = true
		towers_s.append([plot, e[1], tlvl, inv])
	return {"level": lvl, "wave": wv, "score": scr, "coins": eco,
		"apples": liv, "kills": kil, "towers": towers_s}

func _round_save() -> void:
	if not _round_active or wave_active or finished:
		return  # wave-boundary checkpoint only; mid-wave keeps the last
	if wave == 0 and score == 0 and towers.is_empty() \
			and coins == 150 + level * 10 and apples == 12:
		return  # pristine: nothing to resume
	var towers_s: Array = []
	for t in towers:
		towers_s.append([int(t["plot"]), str(t["type"]), int(t["lvl"]),
			int(t["invested"])])
	var cf := ConfigFile.new()
	cf.set_value("round", "v", 1)
	cf.set_value("round", "level", level)
	cf.set_value("round", "wave", wave)
	cf.set_value("round", "score", score)
	cf.set_value("round", "coins", coins)
	cf.set_value("round", "apples", apples)
	cf.set_value("round", "kills", kills)
	cf.set_value("round", "towers", towers_s)
	cf.save("user://round.cfg")

func _round_apply(sv: Dictionary) -> void:
	wave = int(sv["wave"])
	score = int(sv["score"])
	coins = int(sv["coins"])
	apples = int(sv["apples"])
	kills = int(sv["kills"])
	towers.clear()
	for e in sv["towers"]:
		var plot := int(e[0])
		if plot >= plots.size() or int(plots[plot]["tower"]) >= 0:
			continue
		plots[plot]["tower"] = towers.size()
		towers.append({"plot": plot, "type": str(e[1]), "lvl": int(e[2]),
			"cd": 0.15, "angle": -PI / 2.0, "invested": int(e[3]),
			"recoil": 0.0, "spin": rng.randf() * TAU})
	sel_plot = -1
	preview_type = ""
	build_type = ""
	banner_text = "Resumed — wave %d next" % (wave + 1)
	banner_t = 2.0

const COLS := 11
const ROWS := 7
const TOWER_TYPES: Array = ["scarecrow", "sprinkler", "beehive"]

var coins: int = 160
var apples: int = 12
var wave: int = 0
var waves_total: int = 7
var wave_active: bool = false
var spawn_queue: Array = []
var spawn_t: float = 0.0
var speed_mult: int = 1
var plots: Array = []          # {col,row,centre,tower:int}
var towers: Array = []         # {plot,type,lvl,cd,angle,invested,recoil,spin}
var pests: Array = []          # {kind,p,wp,dist,hp,maxhp,...}
var projectiles: Array = []    # {p,aim,target,kind,dmg,splash,...}
var floaters: Array = []       # {p,text,t,col}
var path_pts: Array = []       # screen-space waypoints
var path_samples: Array = []   # points every ~28px for coverage scoring
var path_cells: Dictionary = {}
# Patch Pass 5 perf: static field layer batched into an ArrayMesh
var _field_mesh: ArrayMesh = null
var _field_sig: Array = []
var sel_plot: int = -1
var preview_type: String = ""
var build_type: String = ""
var banner_text: String = ""
var banner_t: float = 0.0
var t_run: float = 0.0
var finished: bool = false
var kills: int = 0

func game_config() -> Dictionary:
	return {
		"title": "Orchard Pest Defense",
		"subtitle": "Scarecrows, sprinklers and bees vs. the pests.",
		"howto": "Pests march along the path to steal apples from the trees. Tap a soil plot, then tap a tower card twice to build.\n\nScarecrow: long range, heavy shots, bonus vs crows. Sprinkler: splash damage that slows groups. Beehive: cheap, fast bees, short range.\n\nTap a tower to upgrade or sell it. Survive every wave with apples to spare.",
		"hint": "Tap a soil plot to build a tower",
		"motif": "tree",
		"has_levels": true,
		"bg_top": Color(0.10, 0.35, 0.28), "bg_bot": Color(0.16, 0.48, 0.30),
		"accent": Color(0.92, 0.30, 0.28), "accent2": Color(0.35, 0.72, 0.38),
		"panel": Color(0.13, 0.26, 0.18, 0.95),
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

func layout_waypoints() -> Array:
	match (level - 1) % 3:
		0:
			return [Vector2(-0.7, 1), Vector2(8, 1), Vector2(8, 3),
				Vector2(2, 3), Vector2(2, 5), Vector2(10.7, 5)]
		1:
			return [Vector2(-0.7, 5), Vector2(3, 5), Vector2(3, 1),
				Vector2(7, 1), Vector2(7, 4), Vector2(10.7, 4)]
		_:
			return [Vector2(-0.7, 2), Vector2(2, 2), Vector2(2, 5),
				Vector2(5, 5), Vector2(5, 1), Vector2(8, 1), Vector2(8, 4),
				Vector2(10.7, 4)]

func reset_game() -> void:
	_field_mesh = null  # Patch Pass 5 perf: rebuild static field mesh
	var _sv := _round_take()
	if not _sv.is_empty():
		level = int(_sv["level"])
	_round_active = false
	coins = 150 + level * 10
	apples = 12
	wave = 0
	waves_total = 6 + mini(level, 4)
	wave_active = false
	spawn_queue.clear()
	spawn_t = 0.0
	speed_mult = 1
	towers.clear()
	pests.clear()
	projectiles.clear()
	floaters.clear()
	sel_plot = -1
	preview_type = ""
	build_type = ""
	banner_text = ""
	banner_t = 0.0
	t_run = 0.0
	finished = false
	kills = 0
	# path geometry
	path_pts.clear()
	for wp in layout_waypoints():
		var g: Vector2 = wp
		path_pts.append(cell_centre(g.x, g.y))
	path_samples.clear()
	path_cells.clear()
	for s in range(path_pts.size() - 1):
		var a: Vector2 = path_pts[s]
		var b: Vector2 = path_pts[s + 1]
		var seg_len: float = a.distance_to(b)
		var steps: int = maxi(1, int(seg_len / 28.0))
		for i in range(steps + 1):
			path_samples.append(a.lerp(b, float(i) / float(steps)))
	var grid_pts: Array = layout_waypoints()
	for s in range(grid_pts.size() - 1):
		var a2: Vector2 = grid_pts[s]
		var b2: Vector2 = grid_pts[s + 1]
		var steps2: int = int(maxf(absf(b2.x - a2.x), absf(b2.y - a2.y)) * 4.0) + 1
		for i in range(steps2 + 1):
			var p: Vector2 = a2.lerp(b2, float(i) / float(steps2))
			var cc: int = int(round(p.x))
			var rr: int = int(round(p.y))
			if cc >= 0 and cc < COLS and rr >= 0 and rr < ROWS:
				path_cells["%d,%d" % [cc, rr]] = true
	# build plots: non-path cells beside the path
	plots.clear()
	for row in ROWS:
		for col in COLS:
			if path_cells.has("%d,%d" % [col, row]):
				continue
			var beside: bool = false
			for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				if path_cells.has("%d,%d" % [col + d.x, row + d.y]):
					beside = true
			if beside:
				plots.append({"col": col, "row": row,
					"centre": cell_centre(float(col), float(row)), "tower": -1})
	_round_active = true
	_round_wiped = false
	if not _sv.is_empty():
		_round_apply(_sv)
	_round_save()

# ---------------------------------------------------------------- stats
func tower_stats(type: String, lvl: int) -> Dictionary:
	var base: Dictionary = {}
	match type:
		"scarecrow":
			base = {"cost": 70, "range": 268.0, "dmg": 27.0, "rate": 0.85,
				"name": "Scarecrow", "role": "Long range, heavy",
				"splash": 0.0, "slow_f": 1.0, "slow_t": 0.0, "proj_speed": 640.0}
		"sprinkler":
			base = {"cost": 60, "range": 192.0, "dmg": 10.0, "rate": 1.05,
				"name": "Sprinkler", "role": "Splash + slow",
				"splash": 80.0, "slow_f": 0.62, "slow_t": 1.3, "proj_speed": 460.0}
		"beehive":
			base = {"cost": 50, "range": 158.0, "dmg": 7.5, "rate": 0.32,
				"name": "Beehive", "role": "Fast bees, short rng",
				"splash": 0.0, "slow_f": 1.0, "slow_t": 0.0, "proj_speed": 560.0}
	var dmg_mult: Array = [1.0, 1.75, 2.7]
	var range_mult: Array = [1.0, 1.13, 1.26]
	var rate_mult: Array = [1.0, 0.92, 0.84]
	base["dmg"] = float(base["dmg"]) * float(dmg_mult[lvl - 1])
	base["range"] = float(base["range"]) * float(range_mult[lvl - 1])
	base["rate"] = float(base["rate"]) * float(rate_mult[lvl - 1])
	if type == "sprinkler":
		base["splash"] = float(base["splash"]) + float(lvl - 1) * 14.0
		base["slow_f"] = float(base["slow_f"]) - float(lvl - 1) * 0.07
	return base

func upgrade_cost(type: String, lvl: int) -> int:
	var base_cost: int = int(tower_stats(type, 1)["cost"])
	if lvl == 1:
		return int(round(float(base_cost) * 0.85))
	return int(round(float(base_cost) * 1.35))

func pest_stats(kind: String) -> Dictionary:
	match kind:
		"aphid":
			return {"hp": 26.0, "speed": 64.0, "reward": 7, "score": 10,
				"armor": 0.0, "steal": 1, "r": 17.0}
		"beetle":
			return {"hp": 105.0, "speed": 41.0, "reward": 12, "score": 18,
				"armor": 3.0, "steal": 1, "r": 21.0}
		"wasp":
			return {"hp": 44.0, "speed": 98.0, "reward": 11, "score": 16,
				"armor": 0.0, "steal": 1, "r": 17.0}
		"crow":
			return {"hp": 74.0, "speed": 90.0, "reward": 14, "score": 20,
				"armor": 0.0, "steal": 1, "r": 20.0}
		"caterpillar":
			return {"hp": 230.0, "speed": 31.0, "reward": 18, "score": 26,
				"armor": 1.0, "steal": 1, "r": 24.0}
		"boss":
			return {"hp": 880.0, "speed": 30.0, "reward": 130, "score": 250,
				"armor": 2.0, "steal": 3, "r": 38.0}
	return {"hp": 26.0, "speed": 64.0, "reward": 7, "score": 10,
		"armor": 0.0, "steal": 1, "r": 17.0}

# ---------------------------------------------------------------- waves
func start_wave() -> void:
	if wave_active or finished or wave >= waves_total:
		return
	wave += 1
	wave_active = true
	spawn_queue.clear()
	var count: int = 7 + wave * 2 + mini(level, 10)
	var is_boss: bool = wave % 5 == 0
	if is_boss:
		count = maxi(6, count - 5)
	for i in count:
		var kind: String = "aphid"
		if i >= 3:
			var roll: float = rng.randf()
			if wave >= 4 and roll < 0.13:
				kind = "caterpillar"
			elif wave >= 3 and roll < 0.30:
				kind = "crow"
			elif wave >= 3 and roll < 0.47:
				kind = "wasp"
			elif wave >= 2 and roll < 0.68:
				kind = "beetle"
		spawn_queue.append(kind)
	if is_boss:
		spawn_queue.append("boss")
	spawn_t = 0.0
	banner_text = "Wave %d%s" % [wave, " — BOSS GRUB!" if is_boss else ""]
	banner_t = 1.6
	sfx("select", 0.9 if is_boss else 1.0)

func spawn_pest(kind: String) -> void:
	var st: Dictionary = pest_stats(kind)
	var hp_scale: float = 1.0 + float(wave - 1) * 0.15 + float(mini(level - 1, 9)) * 0.35
	var hp: float = float(st["hp"]) * hp_scale
	pests.append({"kind": kind, "p": path_pts[0], "wp": 1, "dist": 0.0,
		"hp": hp, "maxhp": hp, "speed": float(st["speed"]) * rng.randf_range(0.94, 1.06),
		"reward": int(st["reward"]), "score": int(st["score"]),
		"armor": float(st["armor"]), "steal": int(st["steal"]), "r": float(st["r"]),
		"slow_t": 0.0, "slow_f": 1.0, "alive": true, "flash": 0.0,
		"seed": rng.randf() * 100.0, "lane": rng.randf_range(-13.0, 13.0)})

# ---------------------------------------------------------------- building
func plot_coverage(plot: Dictionary, range_px: float) -> int:
	var centre: Vector2 = plot["centre"]
	var n: int = 0
	for s in path_samples:
		var p: Vector2 = s
		if centre.distance_to(p) <= range_px:
			n += 1
	return n

func best_plot(type: String) -> int:
	var range_px: float = float(tower_stats(type, 1)["range"])
	var best: int = -1
	var best_score: int = -1
	for i in plots.size():
		var plot: Dictionary = plots[i]
		if int(plot["tower"]) >= 0:
			continue
		var cov: int = plot_coverage(plot, range_px)
		if cov > best_score:
			best_score = cov
			best = i
	return best

func build_tower(plot_idx: int, type: String) -> bool:
	var plot: Dictionary = plots[plot_idx]
	var cost: int = int(tower_stats(type, 1)["cost"])
	if int(plot["tower"]) >= 0 or coins < cost:
		sfx("fail", 1.1)
		return false
	coins -= cost
	plot["tower"] = towers.size()
	towers.append({"plot": plot_idx, "type": type, "lvl": 1, "cd": 0.15,
		"angle": -PI / 2.0, "invested": cost, "recoil": 0.0,
		"spin": rng.randf() * TAU})
	sel_plot = plot_idx
	preview_type = ""
	build_type = ""
	sfx("success", 1.0)
	burst(plot["centre"], Color(0.55, 0.85, 0.45), 16, 220.0)
	floaters.append({"p": (plot["centre"] as Vector2) + Vector2(0, -46),
		"text": str(tower_stats(type, 1)["name"]) + "!", "t": 0.0,
		"col": Color(0.25, 0.55, 0.25)})
	return true

func selected_tower() -> Dictionary:
	if sel_plot < 0:
		return {}
	var ti: int = int(plots[sel_plot]["tower"])
	if ti < 0:
		return {}
	return towers[ti]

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
	var sel_t: Dictionary = selected_tower()
	if not sel_t.is_empty() and upgrade_rect().has_point(pos):
		var lvl: int = int(sel_t["lvl"])
		if lvl < 3:
			var cost: int = upgrade_cost(str(sel_t["type"]), lvl)
			if coins >= cost:
				coins -= cost
				sel_t["lvl"] = lvl + 1
				sel_t["invested"] = int(sel_t["invested"]) + cost
				sfx("levelup", 1.05)
				burst(plots[sel_plot]["centre"], Color(1.0, 0.85, 0.35), 22, 280.0)
				floaters.append({"p": (plots[sel_plot]["centre"] as Vector2) + Vector2(0, -50),
					"text": "Level %d!" % (lvl + 1), "t": 0.0,
					"col": Color(0.75, 0.55, 0.10)})
			else:
				sfx("fail", 1.1)
		return
	if not sel_t.is_empty() and sell_rect().has_point(pos):
		var refund: int = int(round(float(int(sel_t["invested"])) * 0.7))
		coins += refund
		var plot_idx: int = int(sel_t["plot"])
		burst(plots[plot_idx]["centre"], Color(1.0, 0.85, 0.35), 16, 230.0)
		floaters.append({"p": (plots[plot_idx]["centre"] as Vector2) + Vector2(0, -46),
			"text": "+%d coins" % refund, "t": 0.0, "col": Color(0.75, 0.55, 0.10)})
		towers.remove_at(int(plots[plot_idx]["tower"]))
		plots[plot_idx]["tower"] = -1
		for i in towers.size():
			plots[int(towers[i]["plot"])]["tower"] = i
		sel_plot = plot_idx
		sfx("collect", 0.9)
		return
	for i in TOWER_TYPES.size():
		if card_rect(i).has_point(pos):
			var type: String = TOWER_TYPES[i]
			if sel_plot >= 0 and int(plots[sel_plot]["tower"]) < 0:
				if preview_type == type:
					build_tower(sel_plot, type)
				else:
					preview_type = type
					sfx("tap")
			else:
				build_type = "" if build_type == type else type
				sel_plot = -1
				preview_type = ""
				sfx("tap")
			return
	# plots / towers in the field
	var best: int = -1
	var best_d: float = 1e9
	for i in plots.size():
		var centre: Vector2 = plots[i]["centre"]
		var d: float = pos.distance_to(centre)
		if d < best_d:
			best_d = d
			best = i
	if best >= 0 and best_d <= maxf(cell_w(), cell_h()) * 0.62:
		if int(plots[best]["tower"]) >= 0:
			sel_plot = best
			preview_type = ""
			build_type = ""
			sfx("tap")
		elif build_type != "":
			build_tower(best, build_type)
		else:
			sel_plot = best
			preview_type = ""
			sfx("tap")
		return
	if field_rect().has_point(pos):
		sel_plot = -1
		preview_type = ""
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

func step_sim(dt: float) -> void:
	t_run += dt
	# spawning
	if wave_active and not spawn_queue.is_empty():
		spawn_t -= dt
		if spawn_t <= 0.0 and pests.size() < 55:
			spawn_t = maxf(0.34, 0.52 - float(wave) * 0.015)
			spawn_pest(str(spawn_queue.pop_front()))
	# pests march
	var i: int = pests.size() - 1
	while i >= 0:
		var pest: Dictionary = pests[i]
		if not bool(pest["alive"]):
			pests.remove_at(i)
			i -= 1
			continue
		pest["flash"] = maxf(0.0, float(pest["flash"]) - dt)
		pest["slow_t"] = maxf(0.0, float(pest["slow_t"]) - dt)
		var sf: float = float(pest["slow_f"]) if float(pest["slow_t"]) > 0.0 else 1.0
		var move: float = float(pest["speed"]) * sf * dt
		var p: Vector2 = pest["p"]
		var wp: int = int(pest["wp"])
		while move > 0.0 and wp < path_pts.size():
			var target: Vector2 = path_pts[wp]
			var d: float = p.distance_to(target)
			if d <= move:
				p = target
				pest["dist"] = float(pest["dist"]) + d
				move -= d
				wp += 1
			else:
				p = p + (target - p).normalized() * move
				pest["dist"] = float(pest["dist"]) + move
				move = 0.0
		pest["p"] = p
		pest["wp"] = wp
		if wp >= path_pts.size():
			pest["alive"] = false
			apples -= int(pest["steal"])
			burst(p + Vector2(-16, -30), Color(0.92, 0.30, 0.28), 24, 300.0)
			popup(p + Vector2(-70, -84), "-%d APPLE%s" % [int(pest["steal"]),
				"S" if int(pest["steal"]) > 1 else ""], accent())
			sfx("fail", 0.9)
			do_shake(7.0)
			buzz(55)
			pests.remove_at(i)
			if apples <= 0:
				finished = true
				_round_finish()
				game_over(false, "The pests stripped the trees on wave %d. Kills: %d." % [wave, kills])
				return
		i -= 1
	# towers fire
	for t in towers:
		var tower: Dictionary = t
		var plot: Dictionary = plots[int(tower["plot"])]
		var centre: Vector2 = plot["centre"]
		var st: Dictionary = tower_stats(str(tower["type"]), int(tower["lvl"]))
		tower["cd"] = float(tower["cd"]) - dt
		tower["recoil"] = maxf(0.0, float(tower["recoil"]) - dt * 5.0)
		tower["spin"] = float(tower["spin"]) + dt * 2.6
		var target: Dictionary = acquire_target(centre, st, str(tower["type"]))
		if not target.is_empty():
			var tp: Vector2 = pest_draw_pos(target)
			tower["angle"] = (tp - centre).angle()
			if float(tower["cd"]) <= 0.0 and projectiles.size() < 120:
				tower["cd"] = float(st["rate"])
				tower["recoil"] = 1.0
				projectiles.append({"p": centre + Vector2(0, -30),
					"aim": tp, "target": target, "kind": str(tower["type"]),
					"dmg": float(st["dmg"]), "splash": float(st["splash"]),
					"slow_f": float(st["slow_f"]), "slow_t": float(st["slow_t"]),
					"speed": float(st["proj_speed"]), "t": 0.0})
				if str(tower["type"]) != "beehive" or rng.randf() < 0.4:
					sfx("shoot", rng.randf_range(0.9, 1.25))
	# projectiles
	i = projectiles.size() - 1
	while i >= 0:
		var proj: Dictionary = projectiles[i]
		var target2: Dictionary = proj["target"]
		if bool(target2.get("alive", false)):
			proj["aim"] = pest_draw_pos(target2)
		var p2: Vector2 = proj["p"]
		var aim: Vector2 = proj["aim"]
		var d2: float = p2.distance_to(aim)
		var step_len: float = float(proj["speed"]) * dt
		proj["t"] = float(proj["t"]) + dt
		if d2 <= step_len + 8.0 or float(proj["t"]) > 2.2:
			hit_projectile(proj, aim)
			projectiles.remove_at(i)
		else:
			proj["p"] = p2 + (aim - p2).normalized() * step_len
		i -= 1
	# floaters
	i = floaters.size() - 1
	while i >= 0:
		floaters[i]["t"] = float(floaters[i]["t"]) + dt
		var fp: Vector2 = floaters[i]["p"]
		floaters[i]["p"] = fp + Vector2(0, -34.0) * dt
		if float(floaters[i]["t"]) > 1.15:
			floaters.remove_at(i)
		i -= 1
	# wave cleared?
	if wave_active and spawn_queue.is_empty() and pests.is_empty() and not finished:
		wave_active = false
		var bonus: int = 20 + wave * 4
		coins += bonus
		add_score(50 + wave * 10)
		if wave >= waves_total:
			add_score(apples * 40)
			finished = true
			_round_finish()
			game_over(true, "Orchard saved! %d apples left, %d pests stopped." % [apples, kills])
		else:
			banner_text = "Wave %d cleared!  +%d coins" % [wave, bonus]
			banner_t = 1.8
			sfx("success", 1.1)
			_round_save()

func acquire_target(centre: Vector2, st: Dictionary, type: String) -> Dictionary:
	var range_px: float = float(st["range"])
	var best: Dictionary = {}
	var best_key: float = -1e9
	for pest_v in pests:
		var pest: Dictionary = pest_v
		if not bool(pest["alive"]):
			continue
		var p: Vector2 = pest["p"]
		if centre.distance_to(p) > range_px:
			continue
		var key: float = float(pest["dist"])
		if type == "sprinkler":
			var neighbours: int = 0
			for other_v in pests:
				var other: Dictionary = other_v
				if bool(other["alive"]) and p.distance_to(other["p"]) <= float(st["splash"]):
					neighbours += 1
			key = float(neighbours) * 10000.0 + float(pest["dist"])
		if key > best_key:
			best_key = key
			best = pest
	return best

func hit_projectile(proj: Dictionary, at: Vector2) -> void:
	var kind: String = str(proj["kind"])
	if kind == "sprinkler":
		burst(at, Color(0.45, 0.80, 1.0, 0.9), 16, 240.0)
		sfx("pop", 0.8)
		for pest_v in pests:
			var pest: Dictionary = pest_v
			if bool(pest["alive"]) and at.distance_to(pest["p"]) <= float(proj["splash"]):
				pest["slow_t"] = float(proj["slow_t"])
				pest["slow_f"] = float(proj["slow_f"])
				damage_pest(pest, float(proj["dmg"]), kind)
	else:
		var target: Dictionary = proj["target"]
		if bool(target.get("alive", false)):
			damage_pest(target, float(proj["dmg"]), kind)
		burst(at, Color(1.0, 0.85, 0.40, 0.9) if kind == "beehive"
			else Color(0.95, 0.80, 0.45, 0.9), 7, 170.0)

func damage_pest(pest: Dictionary, dmg: float, source: String) -> void:
	if not bool(pest["alive"]):
		return
	var eff: float = dmg
	if source == "scarecrow" and str(pest["kind"]) == "crow":
		eff *= 1.8
	var armor: float = float(pest["armor"])
	if source == "sprinkler":
		armor *= 0.5
	eff = maxf(1.0, eff - armor)
	pest["hp"] = float(pest["hp"]) - eff
	pest["flash"] = 0.12
	if float(pest["hp"]) <= 0.0:
		pest["alive"] = false
		kills += 1
		coins += int(pest["reward"])
		add_score(int(pest["score"]))
		var p: Vector2 = pest_draw_pos(pest)
		var leaf := Color(0.45, 0.85, 0.40)
		if str(pest["kind"]) == "boss":
			burst(p, Color(1.0, 0.85, 0.35), 44, 400.0)
			popup(p + Vector2(0, -60), "BOSS DOWN! +%d" % int(pest["reward"]),
				Color(1.0, 0.85, 0.35))
			sfx("levelup", 0.9)
			do_shake(8.0)
		else:
			burst(p, leaf, 12, 230.0)
			floaters.append({"p": p + Vector2(0, -30),
				"text": "+%d" % int(pest["reward"]), "t": 0.0,
				"col": Color(0.72, 0.52, 0.08)})
			if rng.randf() < 0.35:
				sfx("pop", rng.randf_range(1.0, 1.35))

func pest_draw_pos(pest: Dictionary) -> Vector2:
	var p: Vector2 = pest["p"]
	# lane offset perpendicular-ish (vertical bob is enough on screen)
	var bob: float = sin(t_run * 9.0 + float(pest["seed"])) * 3.0
	if str(pest["kind"]) == "crow" or str(pest["kind"]) == "wasp":
		return p + Vector2(0, -26.0 + bob)
	return p + Vector2(0, bob * 0.5)

func hud_text() -> String:
	return "Lv %d  Wave %d/%d  Coins %d  Apples %d" % [
		level, maxi(wave, 1), waves_total, coins, apples]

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

func draw_tree(c: Control, base: Vector2, sc: float, apple_count: int, seed_v: float) -> void:
	c.draw_polygon(ellipse_pts(base + Vector2(0, 4), 34.0 * sc, 9.0 * sc),
		PackedColorArray([Color(0, 0, 0, 0.18)]))
	c.draw_rect(Rect2(base + Vector2(-7, -44) * sc, Vector2(14, 46) * sc),
		Color(0.42, 0.28, 0.16))
	c.draw_line(base + Vector2(0, -34) * sc, base + Vector2(-24, -58) * sc,
		Color(0.42, 0.28, 0.16), 8.0 * sc, true)
	c.draw_line(base + Vector2(0, -38) * sc, base + Vector2(25, -62) * sc,
		Color(0.42, 0.28, 0.16), 8.0 * sc, true)
	var canopy: Vector2 = base + Vector2(0, -78) * sc
	var greens: Array = [Color(0.20, 0.55, 0.26), Color(0.26, 0.65, 0.30),
		Color(0.33, 0.72, 0.34)]
	for i in 5:
		var off := Vector2((hash01(seed_v + float(i) * 3.0) - 0.5) * 62.0,
			(hash01(seed_v + float(i) * 7.0) - 0.5) * 40.0) * sc
		c.draw_circle(canopy + off, (30.0 - float(i) * 2.0) * sc, greens[i % 3])
	for i in apple_count:
		var a: float = hash01(seed_v + float(i) * 11.0) * TAU
		var rr: float = (14.0 + hash01(seed_v + float(i) * 5.0) * 30.0) * sc
		var ap: Vector2 = canopy + Vector2(cos(a) * rr, sin(a) * rr * 0.72)
		c.draw_circle(ap, 6.5 * sc, Color(0.92, 0.28, 0.26))
		c.draw_circle(ap + Vector2(-2, -2) * sc, 2.2 * sc, Color(1, 1, 1, 0.75))


# --- Patch Pass 5 perf: static field mesh batching ---
func _m_tri(verts: PackedVector3Array, cols: PackedColorArray,
		a: Vector2, b: Vector2, d: Vector2, col: Color) -> void:
	verts.append(Vector3(a.x, a.y, 0.0))
	verts.append(Vector3(b.x, b.y, 0.0))
	verts.append(Vector3(d.x, d.y, 0.0))
	cols.append(col)
	cols.append(col)
	cols.append(col)

func _m_quad(verts: PackedVector3Array, cols: PackedColorArray,
		a: Vector2, b: Vector2, d: Vector2, e: Vector2, col: Color) -> void:
	_m_tri(verts, cols, a, b, d, col)
	_m_tri(verts, cols, a, d, e, col)

func _m_rect(verts: PackedVector3Array, cols: PackedColorArray,
		rect: Rect2, col: Color) -> void:
	_m_quad(verts, cols, rect.position,
		rect.position + Vector2(rect.size.x, 0),
		rect.position + rect.size,
		rect.position + Vector2(0, rect.size.y), col)

func _m_circle(verts: PackedVector3Array, cols: PackedColorArray,
		centre: Vector2, r: float, col: Color) -> void:
	var prev := centre + Vector2(r, 0)
	for i in range(1, 13):
		var a: float = float(i) / 12.0 * TAU
		var pt := centre + Vector2(cos(a) * r, sin(a) * r)
		_m_tri(verts, cols, centre, prev, pt, col)
		prev = pt

func _m_ellipse(verts: PackedVector3Array, cols: PackedColorArray,
		centre: Vector2, rx: float, ry: float, col: Color) -> void:
	var prev := centre + Vector2(rx, 0)
	for i in range(1, 17):
		var a: float = float(i) / 16.0 * TAU
		var pt := centre + Vector2(cos(a) * rx, sin(a) * ry)
		_m_tri(verts, cols, centre, prev, pt, col)
		prev = pt

func _m_line(verts: PackedVector3Array, cols: PackedColorArray,
		a: Vector2, b: Vector2, col: Color, width: float) -> void:
	var side: Vector2 = (b - a).normalized().orthogonal() * width * 0.5
	_m_quad(verts, cols, a - side, b - side, b + side, a + side, col)
	_m_circle(verts, cols, a, width * 0.5, col)
	_m_circle(verts, cols, b, width * 0.5, col)

func _m_tree(verts: PackedVector3Array, cols: PackedColorArray,
		base: Vector2, sc: float, apple_count: int, seed_v: float) -> void:
	_m_ellipse(verts, cols, base + Vector2(0, 4), 34.0 * sc, 9.0 * sc,
		Color(0, 0, 0, 0.18))
	_m_rect(verts, cols, Rect2(base + Vector2(-7, -44) * sc,
		Vector2(14, 46) * sc), Color(0.42, 0.28, 0.16))
	_m_line(verts, cols, base + Vector2(0, -34) * sc,
		base + Vector2(-24, -58) * sc, Color(0.42, 0.28, 0.16), 8.0 * sc)
	_m_line(verts, cols, base + Vector2(0, -38) * sc,
		base + Vector2(25, -62) * sc, Color(0.42, 0.28, 0.16), 8.0 * sc)
	var canopy: Vector2 = base + Vector2(0, -78) * sc
	var greens: Array = [Color(0.20, 0.55, 0.26), Color(0.26, 0.65, 0.30),
		Color(0.33, 0.72, 0.34)]
	for i in 5:
		var off := Vector2((hash01(seed_v + float(i) * 3.0) - 0.5) * 62.0,
			(hash01(seed_v + float(i) * 7.0) - 0.5) * 40.0) * sc
		_m_circle(verts, cols, canopy + off, (30.0 - float(i) * 2.0) * sc,
			greens[i % 3])
	for i in apple_count:
		var a: float = hash01(seed_v + float(i) * 11.0) * TAU
		var rr: float = (14.0 + hash01(seed_v + float(i) * 5.0) * 30.0) * sc
		var ap: Vector2 = canopy + Vector2(cos(a) * rr, sin(a) * rr * 0.72)
		_m_circle(verts, cols, ap, 6.5 * sc, Color(0.92, 0.28, 0.26))
		_m_circle(verts, cols, ap + Vector2(-2, -2) * sc, 2.2 * sc,
			Color(1, 1, 1, 0.75))

func _ensure_field_mesh() -> void:
	var f: Rect2 = field_rect()
	var sig := [level, f, plots.size(), path_pts.size()]
	if _field_mesh != null and sig == _field_sig:
		return
	_field_sig = sig
	var verts := PackedVector3Array()
	var cols := PackedColorArray()
	for col in COLS:
		if col % 2 == 0:
			_m_rect(verts, cols, Rect2(f.position.x + col * cell_w(),
				f.position.y, cell_w(), f.size.y), Color(1, 1, 1, 0.055))
	for row in ROWS:
		for col in COLS:
			if hash01(float(level * 91 + row * 13 + col * 7)) < 0.30:
				var fp: Vector2 = cell_centre(float(col), float(row)) + Vector2(
					(hash01(float(col * 3 + row)) - 0.5) * 44.0,
					(hash01(float(row * 5 + col)) - 0.5) * 44.0)
				_m_circle(verts, cols, fp, 3.4, Color(1.0, 0.92, 0.55, 0.85))
				_m_circle(verts, cols, fp + Vector2(7, 4), 2.6,
					Color(1.0, 0.75, 0.85, 0.8))
	for pass_i in 3:
		var pcol: Color = [Color(0.52, 0.40, 0.26), Color(0.76, 0.62, 0.42),
			Color(0.82, 0.69, 0.49)][pass_i]
		var pw: float = cell_h() * [0.78, 0.64, 0.40][pass_i]
		for i in range(path_pts.size() - 1):
			_m_line(verts, cols, path_pts[i], path_pts[i + 1], pcol, pw)
	for i in path_samples.size():
		if i % 3 == 0:
			var sp: Vector2 = path_samples[i]
			var off := Vector2((hash01(float(i) * 3.0) - 0.5) * 34.0,
				(hash01(float(i) * 7.0) - 0.5) * 34.0)
			_m_circle(verts, cols, sp + off, 3.6, Color(0.62, 0.50, 0.34, 0.8))
	var entry: Vector2 = path_pts[0] + Vector2(cell_w() * 0.55, 0)
	for i in 4:
		_m_circle(verts, cols, entry + Vector2(-16.0 + float(i) * 11.0,
			-26.0 + hash01(float(i) * 9.0) * 46.0), 21.0, Color(0.16, 0.44, 0.22))
	for row in ROWS:
		for col in COLS:
			if path_cells.has("%d,%d" % [col, row]):
				continue
			var is_plot: bool = false
			for plot_v in plots:
				var plot: Dictionary = plot_v
				if int(plot["col"]) == col and int(plot["row"]) == row:
					is_plot = true
					break
			if not is_plot and hash01(float(level * 57 + row * 19 + col * 23)) < 0.42:
				_m_tree(verts, cols,
					cell_centre(float(col), float(row)) + Vector2(0, 30),
					0.72, 4, float(col * 31 + row * 17))
	for i in plots.size():
		var plot2: Dictionary = plots[i]
		var centre: Vector2 = plot2["centre"]
		var rect := Rect2(centre - Vector2(cell_w(), cell_h()) * 0.40,
			Vector2(cell_w(), cell_h()) * 0.80)
		_m_rect(verts, cols, rect, Color(0.48, 0.35, 0.22))
		_m_rect(verts, cols, Rect2(rect.position, Vector2(rect.size.x, 3)),
			Color(0.36, 0.25, 0.15))
		_m_rect(verts, cols, Rect2(rect.position + Vector2(0, rect.size.y - 3),
			Vector2(rect.size.x, 3)), Color(0.36, 0.25, 0.15))
		_m_rect(verts, cols, Rect2(rect.position, Vector2(3, rect.size.y)),
			Color(0.36, 0.25, 0.15))
		_m_rect(verts, cols, Rect2(rect.position + Vector2(rect.size.x - 3, 0),
			Vector2(3, rect.size.y)), Color(0.36, 0.25, 0.15))
		for k in 3:
			var yy: float = rect.position.y + rect.size.y * (0.28 + float(k) * 0.22)
			_m_line(verts, cols, Vector2(rect.position.x + 9, yy),
				Vector2(rect.position.x + rect.size.x - 9, yy),
				Color(0.38, 0.27, 0.17), 4.0)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_COLOR] = cols
	_field_mesh = ArrayMesh.new()
	_field_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)

func draw_game(c: Control) -> void:
	var f: Rect2 = field_rect()
	# grass with mow stripes (Patch Pass 5 perf: static field is one
	# batched mesh -- stripes/flowers/path/pebbles/hedge/deco trees/
	# plot soil; identical geometry, colours and order)
	rrect(c, f, 22, Color(0.36, 0.68, 0.34))
	_ensure_field_mesh()
	c.draw_mesh(_field_mesh, null)
	# entry sign
	var entry: Vector2 = path_pts[0] + Vector2(cell_w() * 0.55, 0)
	rrect(c, Rect2(entry + Vector2(-8, -64), Vector2(76, 34)), 9,
		Color(0.55, 0.40, 0.24), Color(0.38, 0.27, 0.15), 3)
	dtext(c, "PESTS", entry + Vector2(30, -47), 21, Color(1.0, 0.95, 0.85))
	# apple grove at the exit
	var exit_p: Vector2 = path_pts[path_pts.size() - 1]
	draw_tree(c, Vector2(f.position.x + f.size.x - 34.0, exit_p.y - 52.0),
		0.95, mini(apples, 6), 77.0)
	draw_tree(c, Vector2(f.position.x + f.size.x - 30.0, exit_p.y + 62.0),
		0.85, mini(maxi(apples - 6, 0), 6), 131.0)
	# range preview under everything else
	draw_range_preview(c)
	# soil plots (soil itself is in the static field mesh)
	for i in plots.size():
		var plot: Dictionary = plots[i]
		var centre: Vector2 = plot["centre"]
		var rect := Rect2(centre - Vector2(cell_w(), cell_h()) * 0.40,
			Vector2(cell_w(), cell_h()) * 0.80)
		if int(plot["tower"]) < 0:
			# sprout + build hint
			c.draw_line(centre + Vector2(0, 10), centre + Vector2(0, -8),
				Color(0.30, 0.65, 0.30), 4.0, true)
			c.draw_circle(centre + Vector2(-8, -12), 7.0, Color(0.38, 0.78, 0.36))
			c.draw_circle(centre + Vector2(8, -14), 7.0, Color(0.45, 0.85, 0.40))
			if coins >= 50:
				var pulse: float = 0.55 + 0.35 * sin(t_run * 3.5 + float(i))
				dtext(c, "+", centre + Vector2(0, -30), 34,
					Color(1, 1, 1, pulse))
		if i == sel_plot:
			var pulse2: float = 0.65 + 0.35 * sin(t_run * 6.0)
			c.draw_rect(rect.grow(5.0), Color(1.0, 0.90, 0.35, pulse2), false, 5.0)
	# ghost of the tower being placed
	if sel_plot >= 0 and preview_type != "" \
			and int(plots[sel_plot]["tower"]) < 0:
		draw_tower(c, plots[sel_plot]["centre"], preview_type, 1, -PI / 2.0,
			0.0, t_run * 2.6, 0.55)
	# towers, then pests, then projectiles
	for t in towers:
		var tower: Dictionary = t
		draw_tower(c, plots[int(tower["plot"])]["centre"], str(tower["type"]),
			int(tower["lvl"]), float(tower["angle"]), float(tower["recoil"]),
			float(tower["spin"]), 1.0)
	for pest_v in pests:
		var pest: Dictionary = pest_v
		if bool(pest["alive"]):
			draw_pest(c, pest)
	for proj_v in projectiles:
		var proj: Dictionary = proj_v
		var p: Vector2 = proj["p"]
		match str(proj["kind"]):
			"scarecrow":
				var dir: Vector2 = ((proj["aim"] as Vector2) - p).normalized()
				c.draw_line(p - dir * 16.0, p + dir * 8.0,
					Color(0.95, 0.80, 0.45), 6.0, true)
				c.draw_circle(p + dir * 10.0, 5.0, Color(0.55, 0.42, 0.25))
			"sprinkler":
				c.draw_circle(p, 9.0, Color(0.45, 0.80, 1.0, 0.9))
				c.draw_circle(p + Vector2(-3, -3), 3.4, Color(1, 1, 1, 0.9))
			"beehive":
				var wig: float = sin(t_run * 40.0 + p.x * 0.2) * 4.0
				c.draw_circle(p + Vector2(0, wig * 0.4), 8.0, Color(1.0, 0.82, 0.25))
				c.draw_line(p + Vector2(-3, -7), p + Vector2(-3, 7),
					Color(0.20, 0.16, 0.10), 4.0, true)
				c.draw_circle(p + Vector2(2, -9), 5.5, Color(1, 1, 1, 0.75))
	for fl_v in floaters:
		var fl: Dictionary = fl_v
		var col: Color = fl["col"]
		col.a = clampf(1.15 - float(fl["t"]), 0.0, 1.0)
		dtext(c, str(fl["text"]), fl["p"], 26, col)
	# field border
	c.draw_rect(f, Color(0.30, 0.48, 0.26), false, 5.0)
	if banner_t > 0.0 and banner_text != "":
		var ba: float = clampf(banner_t, 0.0, 1.0)
		rrect(c, Rect2(f.position.x + f.size.x * 0.5 - 270.0, f.position.y + 14.0,
			540.0, 58.0), 20, Color(0.10, 0.24, 0.14, 0.82 * ba))
		dtext(c, banner_text, Vector2(f.position.x + f.size.x * 0.5,
			f.position.y + 43.0), 34, Color(1, 1, 1, ba))
	draw_panel(c)

func draw_range_preview(c: Control) -> void:
	if sel_plot < 0:
		return
	var centre: Vector2 = plots[sel_plot]["centre"]
	var range_px: float = 0.0
	var ring_col := Color(1.0, 0.90, 0.35, 0.85)
	var sel_t: Dictionary = selected_tower()
	if not sel_t.is_empty():
		range_px = float(tower_stats(str(sel_t["type"]), int(sel_t["lvl"]))["range"])
	elif preview_type != "":
		range_px = float(tower_stats(preview_type, 1)["range"])
	else:
		range_px = float(tower_stats("scarecrow", 1)["range"])
		ring_col = Color(1.0, 0.90, 0.35, 0.38)
	c.draw_circle(centre, range_px, Color(1.0, 0.95, 0.55, 0.10))
	for i in 28:
		var a0: float = float(i) / 28.0 * TAU + t_run * 0.25
		c.draw_arc(centre, range_px, a0, a0 + 0.13, 6, ring_col, 4.0, true)

func draw_tower(c: Control, centre: Vector2, type: String, lvl: int,
		angle: float, recoil: float, spin: float, alpha: float) -> void:
	var base: Vector2 = centre + Vector2(0, 26)
	c.draw_polygon(ellipse_pts(base + Vector2(0, 4), 30.0, 8.0),
		PackedColorArray([Color(0, 0, 0, 0.20 * alpha)]))
	match type:
		"scarecrow":
			c.draw_line(base, centre + Vector2(0, -38), Color(0.45, 0.32, 0.18, alpha), 9.0, true)
			var arm_dir := Vector2(cos(angle), sin(angle))
			var arm_c: Vector2 = centre + Vector2(0, -22)
			c.draw_line(arm_c - arm_dir * 30.0, arm_c + arm_dir * 34.0,
				Color(0.45, 0.32, 0.18, alpha), 8.0, true)
			for s in [-1.0, 1.0]:
				var hand: Vector2 = arm_c + arm_dir * 34.0 * s
				for k in 3:
					c.draw_line(hand, hand + Vector2(s * 10.0, -6.0 + float(k) * 6.0),
						Color(0.95, 0.80, 0.40, alpha), 4.0, true)
			var shirt := PackedVector2Array([centre + Vector2(-19, -34),
				centre + Vector2(19, -34), centre + Vector2(15, 8),
				centre + Vector2(-15, 8)])
			c.draw_polygon(shirt, PackedColorArray([Color(0.30, 0.50, 0.85, alpha)]))
			c.draw_rect(Rect2(centre + Vector2(-15, -12), Vector2(30, 7)),
				Color(0.92, 0.36, 0.36, alpha))
			var head: Vector2 = centre + Vector2(0, -50)
			c.draw_circle(head, 16.0, Color(0.96, 0.78, 0.55, alpha))
			c.draw_circle(head + Vector2(-6, -2), 2.8, Color(0.15, 0.12, 0.10, alpha))
			c.draw_circle(head + Vector2(6, -2), 2.8, Color(0.15, 0.12, 0.10, alpha))
			c.draw_arc(head + Vector2(0, 4), 7.0, 0.2, PI - 0.2, 10,
				Color(0.45, 0.30, 0.18, alpha), 3.0, true)
			c.draw_polygon(ellipse_pts(head + Vector2(0, -12), 27.0, 7.0),
				PackedColorArray([Color(0.95, 0.78, 0.35, alpha)]))
			rrect(c, Rect2(head + Vector2(-14, -30), Vector2(28, 19)), 6,
				Color(0.90, 0.70, 0.30, alpha))
		"sprinkler":
			rrect(c, Rect2(base + Vector2(-22, -14), Vector2(44, 16)), 7,
				Color(0.35, 0.55, 0.75, alpha), Color(0.20, 0.38, 0.58, alpha), 3)
			c.draw_line(base + Vector2(0, -12), centre + Vector2(0, -26),
				Color(0.45, 0.52, 0.60, alpha), 10.0, true)
			var head2: Vector2 = centre + Vector2(0, -32)
			for k in 3:
				var a: float = spin + float(k) * TAU / 3.0
				var tip: Vector2 = head2 + Vector2(cos(a), sin(a) * 0.45) * 26.0
				c.draw_line(head2, tip, Color(0.55, 0.65, 0.75, alpha), 7.0, true)
				c.draw_circle(tip, 6.0, Color(0.30, 0.55, 0.85, alpha))
				if recoil > 0.25:
					for d in 3:
						var dp: Vector2 = tip + Vector2(cos(a), sin(a) * 0.45) \
							* (12.0 + float(d) * 13.0) + Vector2(0, float(d) * 5.0)
						c.draw_circle(dp, 3.6, Color(0.55, 0.85, 1.0, 0.8 * alpha))
			c.draw_circle(head2, 10.0, Color(0.30, 0.55, 0.85, alpha))
			c.draw_circle(head2 + Vector2(-3, -3), 3.6, Color(1, 1, 1, 0.8 * alpha))
		"beehive":
			c.draw_line(base + Vector2(-16, 0), centre + Vector2(-8, -6),
				Color(0.45, 0.32, 0.18, alpha), 8.0, true)
			c.draw_line(base + Vector2(16, 0), centre + Vector2(8, -6),
				Color(0.45, 0.32, 0.18, alpha), 8.0, true)
			var widths: Array = [46.0, 52.0, 46.0, 34.0]
			for i in 4:
				var ww: float = float(widths[i])
				rrect(c, Rect2(centre + Vector2(-ww * 0.5, -8.0 - float(i) * 15.0),
					Vector2(ww, 17.0)), 8,
					Color(0.96, 0.72, 0.28, alpha).darkened(float(i) * 0.05),
					Color(0.72, 0.50, 0.16, alpha), 2)
			c.draw_circle(centre + Vector2(0, -2), 7.0, Color(0.30, 0.20, 0.10, alpha))
			for k in 3:
				var a2: float = t_run * 2.8 + float(k) * TAU / 3.0 + spin
				var bp: Vector2 = centre + Vector2(cos(a2) * 40.0,
					-30.0 + sin(a2) * 16.0)
				c.draw_circle(bp, 6.5, Color(1.0, 0.82, 0.25, alpha))
				c.draw_line(bp + Vector2(-2, -6), bp + Vector2(-2, 6),
					Color(0.20, 0.16, 0.10, alpha), 3.0, true)
				c.draw_circle(bp + Vector2(2, -7), 4.5, Color(1, 1, 1, 0.7 * alpha))
	# level pips
	for i in lvl:
		c.draw_circle(base + Vector2(-14.0 + float(i) * 14.0, 14.0), 5.5,
			Color(1.0, 0.85, 0.30, alpha))
		c.draw_arc(base + Vector2(-14.0 + float(i) * 14.0, 14.0), 5.5, 0, TAU, 14,
			Color(0.55, 0.40, 0.10, alpha), 2.0, true)

func draw_pest(c: Control, pest: Dictionary) -> void:
	var kind: String = str(pest["kind"])
	var ground: Vector2 = pest["p"]
	var p: Vector2 = pest_draw_pos(pest)
	var r: float = float(pest["r"])
	var wig: float = sin(t_run * 11.0 + float(pest["seed"]))
	# shadow (bigger gap for flyers)
	var fly: bool = kind == "crow" or kind == "wasp"
	c.draw_polygon(ellipse_pts(ground + Vector2(0, r * 0.55),
		r * (0.8 if fly else 1.0), r * 0.28),
		PackedColorArray([Color(0, 0, 0, 0.16 if fly else 0.22)]))
	match kind:
		"aphid":
			for k in 3:
				var lx: float = -10.0 + float(k) * 10.0
				c.draw_line(p + Vector2(lx, 8), p + Vector2(lx + wig * 4.0, 17),
					Color(0.20, 0.40, 0.18), 4.0, true)
			c.draw_circle(p, r, Color(0.45, 0.80, 0.35))
			c.draw_circle(p + Vector2(12, -4), 10.0, Color(0.38, 0.72, 0.30))
			c.draw_line(p + Vector2(16, -12), p + Vector2(24, -22),
				Color(0.20, 0.40, 0.18), 3.5, true)
			c.draw_line(p + Vector2(10, -13), p + Vector2(14, -24),
				Color(0.20, 0.40, 0.18), 3.5, true)
			c.draw_circle(p + Vector2(15, -6), 3.0, Color(0.10, 0.14, 0.10))
		"beetle":
			for k in 3:
				var lx2: float = -12.0 + float(k) * 12.0
				c.draw_line(p + Vector2(lx2, 10), p + Vector2(lx2 + wig * 4.0, 20),
					Color(0.16, 0.12, 0.20), 5.0, true)
			c.draw_polygon(ellipse_pts(p, r * 1.15, r * 0.92),
				PackedColorArray([Color(0.32, 0.24, 0.48)]))
			c.draw_line(p + Vector2(-r, 0), p + Vector2(r, 0),
				Color(0.18, 0.13, 0.30), 4.0, true)
			c.draw_circle(p + Vector2(-9, -7), 5.0, Color(0.55, 0.45, 0.78, 0.8))
			c.draw_circle(p + Vector2(17, -3), 9.0, Color(0.22, 0.16, 0.36))
			c.draw_line(p + Vector2(23, -8), p + Vector2(33, -15),
				Color(0.16, 0.12, 0.20), 4.0, true)
			c.draw_circle(p + Vector2(19, -5), 2.8, Color(1.0, 0.45, 0.40))
		"wasp":
			var flap: float = sin(t_run * 34.0 + float(pest["seed"])) * 9.0
			c.draw_polygon(ellipse_pts(p + Vector2(-4, -16 - flap * 0.4), 17.0, 7.0),
				PackedColorArray([Color(1, 1, 1, 0.65)]))
			c.draw_polygon(ellipse_pts(p + Vector2(6, -15 + flap * 0.4), 15.0, 6.0),
				PackedColorArray([Color(1, 1, 1, 0.5)]))
			c.draw_polygon(ellipse_pts(p, r * 1.2, r * 0.8),
				PackedColorArray([Color(0.98, 0.78, 0.20)]))
			for k in 3:
				var sx: float = -12.0 + float(k) * 11.0
				c.draw_line(p + Vector2(sx, -11), p + Vector2(sx, 11),
					Color(0.18, 0.15, 0.10), 6.0, true)
			c.draw_polygon(PackedVector2Array([p + Vector2(-r * 1.2, 0),
				p + Vector2(-r * 1.2 - 13, 4), p + Vector2(-r * 1.05, 8)]),
				PackedColorArray([Color(0.18, 0.15, 0.10)]))
			c.draw_circle(p + Vector2(15, -4), 8.0, Color(0.25, 0.20, 0.12))
			c.draw_circle(p + Vector2(17, -6), 3.0, Color(0.95, 0.35, 0.30))
		"crow":
			var flap2: float = sin(t_run * 13.0 + float(pest["seed"])) * 15.0
			c.draw_polygon(PackedVector2Array([p + Vector2(-4, -4),
				p + Vector2(-30, -22 - flap2), p + Vector2(-34, -2),
				p + Vector2(-10, 6)]), PackedColorArray([Color(0.16, 0.17, 0.26)]))
			c.draw_polygon(PackedVector2Array([p + Vector2(2, -4),
				p + Vector2(24, -26 - flap2), p + Vector2(30, -4),
				p + Vector2(10, 6)]), PackedColorArray([Color(0.22, 0.23, 0.34)]))
			c.draw_polygon(ellipse_pts(p, r * 1.25, r * 0.85),
				PackedColorArray([Color(0.20, 0.21, 0.32)]))
			c.draw_polygon(PackedVector2Array([p + Vector2(-22, 2),
				p + Vector2(-40, 10), p + Vector2(-20, 12)]),
				PackedColorArray([Color(0.14, 0.15, 0.24)]))
			c.draw_circle(p + Vector2(19, -7), 11.0, Color(0.24, 0.25, 0.38))
			c.draw_polygon(PackedVector2Array([p + Vector2(28, -9),
				p + Vector2(43, -4), p + Vector2(28, -1)]),
				PackedColorArray([Color(0.98, 0.72, 0.25)]))
			c.draw_circle(p + Vector2(21, -9), 3.2, Color(1.0, 0.85, 0.35))
		"caterpillar", "boss":
			var segs: int = 5 if kind == "caterpillar" else 6
			var seg_r: float = r * (0.62 if kind == "caterpillar" else 0.72)
			for k in range(segs - 1, -1, -1):
				var sx2: float = -float(k) * seg_r * 1.05
				var sy: float = sin(t_run * 8.0 + float(pest["seed"]) - float(k) * 1.1) * 4.0
				var col: Color = Color(0.55, 0.78, 0.32) if kind == "caterpillar" \
					else Color(0.85, 0.62, 0.42)
				if k % 2 == 1:
					col = col.darkened(0.14)
				c.draw_circle(p + Vector2(sx2, sy), seg_r, col)
				c.draw_circle(p + Vector2(sx2 - 4, sy - seg_r * 0.4), seg_r * 0.28,
					Color(1, 1, 1, 0.35))
			var head_p: Vector2 = p + Vector2(seg_r * 0.55, -2)
			c.draw_circle(head_p + Vector2(4, -4), 3.4, Color(0.12, 0.14, 0.10))
			c.draw_arc(head_p + Vector2(6, 4), 6.0, 0.2, PI * 0.8, 10,
				Color(0.35, 0.25, 0.15), 3.0, true)
			if kind == "boss":
				c.draw_polygon(PackedVector2Array([head_p + Vector2(-12, -seg_r),
					head_p + Vector2(-4, -seg_r - 17), head_p + Vector2(2, -seg_r)]),
					PackedColorArray([Color(0.98, 0.80, 0.30)]))
				c.draw_polygon(PackedVector2Array([head_p + Vector2(0, -seg_r),
					head_p + Vector2(8, -seg_r - 20), head_p + Vector2(14, -seg_r)]),
					PackedColorArray([Color(0.98, 0.80, 0.30)]))
	if float(pest["flash"]) > 0.0:
		c.draw_circle(p, r * 1.05, Color(1, 1, 1, float(pest["flash"]) * 3.2))
	if float(pest["slow_t"]) > 0.0:
		c.draw_circle(p + Vector2(r * 0.7, -r - 8.0), 7.0,
			Color(0.45, 0.80, 1.0, 0.9))
		c.draw_polygon(PackedVector2Array([p + Vector2(r * 0.7, -r - 22.0),
			p + Vector2(r * 0.7 - 5, -r - 10.0), p + Vector2(r * 0.7 + 5, -r - 10.0)]),
			PackedColorArray([Color(0.45, 0.80, 1.0, 0.9)]))
	# health bar
	var frac: float = clampf(float(pest["hp"]) / float(pest["maxhp"]), 0.0, 1.0)
	if frac < 0.999:
		var bw: float = maxf(44.0, r * 2.2)
		var bar := Rect2(p + Vector2(-bw * 0.5, -r - 20.0), Vector2(bw, 9.0))
		rrect(c, bar, 4, Color(0.12, 0.16, 0.12, 0.85))
		if frac > 0.02:
			rrect(c, Rect2(bar.position + Vector2(2, 2),
				Vector2((bw - 4.0) * frac, 5.0)), 3,
				Color(0.45, 0.90, 0.40) if frac > 0.35 else Color(0.95, 0.45, 0.35))

func draw_panel(c: Control) -> void:
	var px: float = panel_x()
	var panel := Rect2(px, 118.0, 284.0, H() - 136.0)
	rrect(c, panel, 22, Color(0.98, 0.93, 0.80), Color(0.55, 0.42, 0.26), 4)
	var ink_dark := Color(0.24, 0.20, 0.14)
	# stat pills: coins / apples / wave
	var pills: Array = [
		["%d coins" % coins, Color(0.98, 0.82, 0.35)],
		["%d apples" % apples, Color(0.95, 0.55, 0.50)],
		["Wave %d/%d" % [maxi(wave, 1), waves_total], Color(0.62, 0.85, 0.60)],
	]
	for i in 3:
		var rect := Rect2(px + 12.0 + float(i) * 88.0, 126.0, 84.0, 40.0)
		rrect(c, rect, 14, pills[i][1], Color(0, 0, 0, 0.18), 2)
		dtext(c, str(pills[i][0]), rect.get_center(), 15, ink_dark)
	# info lines
	var info1: String = "Tap a soil plot to build."
	var info2: String = "Tap a tower to upgrade it."
	var sel_t: Dictionary = selected_tower()
	if build_type != "":
		info1 = "%s chosen." % str(tower_stats(build_type, 1)["name"])
		info2 = "Now tap a soil plot."
	elif not sel_t.is_empty():
		var st: Dictionary = tower_stats(str(sel_t["type"]), int(sel_t["lvl"]))
		info1 = "%s  Level %d" % [str(st["name"]), int(sel_t["lvl"])]
		info2 = "Dmg %d  Range %d" % [int(round(float(st["dmg"]))),
			int(round(float(st["range"])))]
	elif sel_plot >= 0:
		if preview_type != "":
			info1 = "%s — range shown." % str(tower_stats(preview_type, 1)["name"])
			info2 = "Tap its card again to build."
		else:
			info1 = "Plot selected."
			info2 = "Tap a tower card to preview."
	dtext(c, info1, Vector2(px + 142.0, 184.0), 21, ink_dark)
	dtext(c, info2, Vector2(px + 142.0, 208.0), 19, Color(0.38, 0.32, 0.22))
	# tower cards
	for i in TOWER_TYPES.size():
		var type: String = TOWER_TYPES[i]
		var st2: Dictionary = tower_stats(type, 1)
		var rect2: Rect2 = card_rect(i)
		var afford: bool = coins >= int(st2["cost"])
		var chosen: bool = preview_type == type or build_type == type
		var card_col: Color = Color(1.0, 0.98, 0.90) if afford else Color(0.88, 0.85, 0.78)
		if chosen:
			card_col = Color(1.0, 0.93, 0.62)
		rrect(c, rect2, 16, card_col,
			Color(0.95, 0.72, 0.20) if chosen else Color(0.65, 0.55, 0.40),
			5 if chosen else 3)
		draw_tower(c, rect2.position + Vector2(48, 54), type, 1, -PI / 2.0,
			0.0, t_run * 2.6, 1.0 if afford else 0.45)
		var text_col: Color = ink_dark if afford else Color(0.55, 0.52, 0.46)
		dtext_left(c, str(st2["name"]), rect2.position + Vector2(84, 22), 20, text_col)
		dtext_left(c, str(st2["role"]), rect2.position + Vector2(84, 46), 15,
			Color(0.42, 0.37, 0.27) if afford else text_col)
		dtext_left(c, "Dmg %d  Rng %d" % [int(round(float(st2["dmg"]))),
			int(round(float(st2["range"])))], rect2.position + Vector2(84, 70), 16,
			Color(0.42, 0.37, 0.27) if afford else text_col)
		# cost coin
		var coin_p: Vector2 = rect2.position + Vector2(232, 24)
		c.draw_circle(coin_p, 17.0, Color(0.98, 0.82, 0.30) if afford
			else Color(0.78, 0.74, 0.66))
		c.draw_arc(coin_p, 17.0, 0, TAU, 24, Color(0.72, 0.54, 0.12), 3.0, true)
		dtext(c, str(int(st2["cost"])), coin_p, 20, Color(0.45, 0.33, 0.06))
	# upgrade / sell row
	if not sel_t.is_empty():
		var lvl: int = int(sel_t["lvl"])
		var up_rect: Rect2 = upgrade_rect()
		if lvl < 3:
			var cost: int = upgrade_cost(str(sel_t["type"]), lvl)
			var can: bool = coins >= cost
			rrect(c, up_rect, 16, Color(0.35, 0.72, 0.38) if can
				else Color(0.72, 0.74, 0.70), Color(0, 0, 0, 0.20), 3)
			dtext(c, "Upgrade", up_rect.get_center() + Vector2(0, -17), 26, Color.WHITE)
			dtext(c, str(cost), up_rect.get_center() + Vector2(0, 17), 26, Color.WHITE)
		else:
			rrect(c, up_rect, 16, Color(0.72, 0.74, 0.70), Color(0, 0, 0, 0.20), 3)
			dtext(c, "MAX LEVEL", up_rect.get_center(), 24, Color.WHITE)
		var refund: int = int(round(float(int(sel_t["invested"])) * 0.7))
		rrect(c, sell_rect(), 16, Color(0.85, 0.55, 0.30), Color(0, 0, 0, 0.20), 3)
		dtext(c, "Sell", sell_rect().get_center() + Vector2(0, -17), 26, Color.WHITE)
		dtext(c, str(refund), sell_rect().get_center() + Vector2(0, 17), 26, Color.WHITE)
	else:
		dtext(c, "Pests left: %d" % (pests.size() + spawn_queue.size()),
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
		rrect(c, s_rect, 18, Color(0.85, 0.32, 0.30).lightened(pulse * 0.12),
			Color(1, 1, 1, 0.65), 3)
		dtext(c, "Start Wave %d" % (wave + 1), s_rect.get_center(), 27, Color.WHITE)
	rrect(c, speed_rect(), 18, Color(0.30, 0.50, 0.85), Color(1, 1, 1, 0.55), 3)
	dtext(c, "%dx" % speed_mult, speed_rect().get_center(), 34, Color.WHITE)

func draw_menu_art(c: Control) -> void:
	var w: float = W()
	var ground_y: float = H() * 0.50
	# orchard row behind the menu buttons
	c.draw_rect(Rect2(0, ground_y, w, H() - ground_y), Color(0.24, 0.55, 0.28, 0.85))
	var path_line := PackedVector2Array([Vector2(-20, ground_y + 66),
		Vector2(w * 0.38, ground_y + 66), Vector2(w * 0.38, ground_y + 130),
		Vector2(w + 20, ground_y + 130)])
	c.draw_polyline(path_line, Color(0.76, 0.62, 0.42, 0.9), 44.0, true)
	draw_tree(c, Vector2(w * 0.16, ground_y + 26), 1.15, 8, 41.0)
	draw_tree(c, Vector2(w * 0.84, ground_y + 20), 1.25, 9, 97.0)
	draw_tree(c, Vector2(w * 0.62, ground_y - 6), 0.85, 6, 63.0)
	# scarecrow + beehive guards
	draw_tower(c, Vector2(w * 0.38, ground_y + 6), "scarecrow", 2, -0.4, 0.0, 0.0, 1.0)
	draw_tower(c, Vector2(w * 0.52, ground_y + 22), "beehive", 1, 0.0, 0.0, 1.0, 1.0)
	# a couple of pests sneaking along the path
	var sneak: float = fmod(time_alive * 46.0, w * 0.55)
	var fake: Dictionary = {"kind": "caterpillar", "p": Vector2(w * 0.06 + sneak, ground_y + 66),
		"r": 24.0, "seed": 5.0, "hp": 10.0, "maxhp": 10.0, "flash": 0.0, "slow_t": 0.0}
	draw_pest(c, fake)
	var fake2: Dictionary = {"kind": "crow", "p": Vector2(w * 0.70 - fmod(time_alive * 30.0, 180.0),
		ground_y - 74.0), "r": 20.0, "seed": 9.0, "hp": 10.0, "maxhp": 10.0,
		"flash": 0.0, "slow_t": 0.0}
	draw_pest(c, fake2)

# ---------------------------------------------------------------- bot
func bot_build(type: String) -> void:
	var plot_idx: int = best_plot(type)
	if plot_idx < 0:
		return
	press(plots[plot_idx]["centre"])
	var card_i: int = TOWER_TYPES.find(type)
	press(card_rect(card_i).get_center())
	press(card_rect(card_i).get_center())

func tower_count(type: String) -> int:
	var n: int = 0
	for t in towers:
		if str(t["type"]) == type:
			n += 1
	return n

func selftest_step(i: int) -> void:
	if finished:
		return
	if i == 1:
		bot_build("scarecrow")
		return
	if i == 2:
		bot_build("beehive")
		return
	if i == 3:
		press(start_rect().get_center())
		return
	if i == 4:
		press(speed_rect().get_center())   # 2x so the wave plays out
		return
	if i < 12 or i % 12 != 0:
		return
	# spend coins sensibly: sprinkler first, then more towers, then upgrades
	if tower_count("sprinkler") == 0 and coins >= 60:
		bot_build("sprinkler")
	elif towers.size() < 6 and coins >= 70:
		bot_build("scarecrow" if tower_count("scarecrow") <= tower_count("beehive")
			else "beehive")
	elif towers.size() >= 4:
		var upgraded: bool = false
		for t in towers:
			var tower: Dictionary = t
			if int(tower["lvl"]) < 3 \
					and coins >= upgrade_cost(str(tower["type"]), int(tower["lvl"])):
				press(plots[int(tower["plot"])]["centre"])
				press(upgrade_rect().get_center())
				upgraded = true
				break
		if not upgraded and coins >= 50 and towers.size() < 9:
			bot_build("beehive")
	elif coins >= 50:
		bot_build("beehive")
	if not wave_active and wave < waves_total:
		press(start_rect().get_center())
