# Glacier Outpost Defense — landscape tower defense. Raiders cross the
# glacier path to the ice outpost. Your towers are carved from ice:
# during sunny waves the sun timer melts them (damage, range and ice
# integrity all fall, and the towers visibly shrink into puddles),
# while night waves refreeze them back to full strength with a deep-
# freeze bonus. Odd waves are sunny, even waves are night; if a wave
# outlasts the sun timer the phase flips mid-wave. Spend ice shards,
# upgrade towers, and hold every wave.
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
	var eco := _round_int(cf, "shards", 0, 100000)
	var liv := _round_int(cf, "lives", 1, 99)
	var kil := _round_int(cf, "kills", 0, 100000)
	var leak := _round_int(cf, "leaks", 0, 100000)
	var ph: Variant = cf.get_value("round", "phase", "")
	var ph_t := _round_float(cf, "phase_t", 0.0, 120.0)
	var melt_v := _round_float(cf, "melt", 0.0, 1.0)
	var raw: Variant = cf.get_value("round", "towers", null)
	if lvl == -9999 or wv == -9999 or scr == -9999 or eco == -9999 \
			or liv == -9999 or kil == -9999 or leak == -9999 \
			or not (ph is String) or (ph != "day" and ph != "night") \
			or ph_t == -99999.0 or melt_v == -99999.0 \
			or not (raw is Array) or (raw as Array).size() > COLS * ROWS \
			or wv >= 6 + mini(lvl, 3):
		return {}
	var towers_s: Array = []
	var seen := {}
	for e_v in raw:
		if not (e_v is Array) or (e_v as Array).size() != 4:
			return {}
		var e: Array = e_v
		var cell := _round_eint(e, 0, 0, COLS * ROWS - 1)
		var tlvl := _round_eint(e, 2, 1, 3)
		var inv := _round_eint(e, 3, 0, 100000)
		if cell == -9999 or tlvl == -9999 or inv == -9999 \
				or not (e[1] is String) or not TOWER_TYPES.has(e[1]) \
				or seen.has(cell):
			return {}
		seen[cell] = true
		towers_s.append([cell, e[1], tlvl, inv])
	return {"level": lvl, "wave": wv, "score": scr, "shards": eco,
		"lives": liv, "kills": kil, "leaks": leak, "phase": ph,
		"phase_t": ph_t, "melt": melt_v, "towers": towers_s}

func _round_save() -> void:
	if not _round_active or wave_active or finished:
		return
	if wave == 0 and score == 0 and towers.is_empty() \
			and shards == 250 + level * 10 and lives == 12:
		return
	var towers_s: Array = []
	for t in towers:
		towers_s.append([int(t["cell"]), str(t["type"]), int(t["lvl"]),
			int(t["invested"])])
	var cf := ConfigFile.new()
	cf.set_value("round", "v", 1)
	cf.set_value("round", "level", level)
	cf.set_value("round", "wave", wave)
	cf.set_value("round", "score", score)
	cf.set_value("round", "shards", shards)
	cf.set_value("round", "lives", lives)
	cf.set_value("round", "kills", kills)
	cf.set_value("round", "leaks", leaks)
	cf.set_value("round", "phase", phase)
	cf.set_value("round", "phase_t", phase_t)
	cf.set_value("round", "melt", melt)
	cf.set_value("round", "towers", towers_s)
	cf.save("user://round.cfg")

func _round_apply(sv: Dictionary) -> void:
	wave = int(sv["wave"])
	score = int(sv["score"])
	shards = int(sv["shards"])
	lives = int(sv["lives"])
	kills = int(sv["kills"])
	leaks = int(sv["leaks"])
	phase = str(sv["phase"])
	phase_t = float(sv["phase_t"])
	melt = float(sv["melt"])
	towers.clear()
	for e in sv["towers"]:
		var cell := int(e[0])
		if cell >= cells.size() or int(cells[cell]["occ"]) >= 0 \
				or str(cells[cell]["kind"]) != "pad":
			continue
		cells[cell]["occ"] = towers.size()
		towers.append({"cell": cell, "type": str(e[1]), "lvl": int(e[2]),
			"cd": 0.2, "angle": -PI / 2.0, "recoil": 0.0,
			"invested": int(e[3]), "flash": 0.0})
	sel_cell = -1
	build_type = ""
	banner_text = "Resumed — wave %d next" % (wave + 1)
	banner_t = 2.0

const COLS := 11
const ROWS := 7
const TOWER_TYPES: Array = ["spire", "cannon", "prism"]
const PATH_CELLS: Array = [
	Vector2i(0, 3), Vector2i(1, 3), Vector2i(2, 3), Vector2i(3, 3),
	Vector2i(3, 2), Vector2i(3, 1), Vector2i(4, 1), Vector2i(5, 1),
	Vector2i(6, 1), Vector2i(6, 2), Vector2i(6, 3), Vector2i(6, 4),
	Vector2i(6, 5), Vector2i(7, 5), Vector2i(8, 5), Vector2i(9, 5),
	Vector2i(9, 4), Vector2i(9, 3), Vector2i(10, 3),
]

var shards: int = 260
var lives: int = 12
var wave: int = 0
var waves_total: int = 7
var wave_active: bool = false
var spawn_queue: Array = []
var spawn_t: float = 0.0
var speed_mult: int = 1
var cells: Array = []        # {col,row,centre,kind,occ} kind: path|pad|blocked
var towers: Array = []       # {cell,type,lvl,cd,angle,recoil,invested,flash}
var foes: Array = []         # {kind,p,wp,hp,maxhp,...}
var projectiles: Array = []  # {p,aim,target,dmg,splash,kind,t}
var beams: Array = []        # {a,b,t} prism chain visuals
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
var leaks: int = 0
# day/night cycle: phase flips on the sun timer during waves
var phase: String = "day"    # day = melting, night = refreezing
var phase_t: float = 30.0    # seconds left in this phase
var melt: float = 0.0        # 0 = deep frozen, 1 = fully melted

func game_config() -> Dictionary:
	return {
		"title": "Glacier Outpost Defense",
		"subtitle": "Ice towers melt by day, refreeze by night.",
		"howto": "Raiders cross the glacier to your ice outpost. Tap a tower card, then tap a stone pad to build. Stop every wave before the outpost falls.\n\nYour towers are carved from ice. Odd waves are sunny: the sun timer melts them, cutting damage and range (watch the ice % meter) while they shrink — melted towers weaken but never collapse. Even waves are night: towers refreeze to full strength, and fully frozen towers hit harder. A long wave flips phase when the timer runs out.\n\nFrost Spires are fast and slow foes, Glacier Cannons splash groups, Aurora Prisms chain lightning-ice at long range. Earn ice shards for every foe stopped; tap a tower to upgrade or sell it.",
		"hint": "Tap a card, then tap a pad",
		"motif": "glacieroutpost",
		"has_levels": true,
		"bg_top": Color(0.10, 0.22, 0.42), "bg_bot": Color(0.55, 0.75, 0.92),
		"accent": Color(0.45, 0.85, 1.0), "accent2": Color(1.0, 0.72, 0.30),
		"panel": Color(0.08, 0.18, 0.34, 0.95),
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
	# Patch6 D: cards 100->88 tall so upgrade/start rows are 88 visual+hit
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

func cell_index(col: int, row: int) -> int:
	return row * COLS + col

func is_path(col: int, row: int) -> bool:
	return PATH_CELLS.has(Vector2i(col, row))

func reset_game() -> void:
	var _sv := _round_take()
	if not _sv.is_empty():
		level = int(_sv["level"])
	_round_active = false
	shards = 250 + level * 10
	lives = 12
	wave = 0
	waves_total = 6 + mini(level, 3)
	wave_active = false
	spawn_queue.clear()
	spawn_t = 0.0
	speed_mult = 1
	towers.clear()
	foes.clear()
	projectiles.clear()
	beams.clear()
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
	leaks = 0
	phase = "day"
	phase_t = phase_length()
	melt = 0.0
	cells.clear()
	for row in ROWS:
		for col in COLS:
			var kind: String = "pad"
			if is_path(col, row):
				kind = "path"
			if col == 10 and (row == 2 or row == 4):
				kind = "blocked"   # outpost walls flank the gate
			cells.append({"col": col, "row": row,
				"centre": cell_centre(float(col), float(row)),
				"kind": kind, "occ": -1})
	_round_active = true
	_round_wiped = false
	if not _sv.is_empty():
		_round_apply(_sv)
	_round_save()

# ---------------------------------------------------------------- cycle
func phase_length() -> float:
	return maxf(22.0, 32.0 - float(mini(level, 6)) * 1.2)

# Melt scales every tower stat: full freeze 1.0 (+deep-freeze bonus at
# night), fully melted 0.45. Integrity (tower HP) follows the same curve.
func strength() -> float:
	var s: float = 1.0 - melt * 0.55
	if phase == "night" and melt <= 0.01:
		s += 0.15
	return s

func integrity_pct() -> int:
	return int(round((1.0 - melt * 0.55) * 100.0))

func _step_cycle(dt: float) -> void:
	if not wave_active:
		return
	phase_t -= dt
	if phase == "day":
		melt = clampf(melt + dt / 24.0, 0.0, 1.0)
	else:
		melt = clampf(melt - dt / 15.0, 0.0, 1.0)
	if phase_t <= 0.0:
		phase = "night" if phase == "day" else "day"
		phase_t = phase_length()
		if phase == "night":
			banner_text = "Night falls — towers refreeze!"
			sfx("success", 0.85)
		else:
			banner_text = "Sunrise — the ice melts!"
			sfx("fail", 1.1)
		banner_t = 2.0

# ---------------------------------------------------------------- stats
func tower_stats(type: String, lvl: int) -> Dictionary:
	var base: Dictionary = {}
	match type:
		"spire":
			base = {"cost": 60, "name": "Frost Spire", "role": "Fast, slows foes",
				"range": 205.0, "dmg": 13.0, "rate": 0.55, "splash": 0.0}
		"cannon":
			base = {"cost": 110, "name": "Glacier Cannon", "role": "Splash ice bombs",
				"range": 225.0, "dmg": 34.0, "rate": 1.5, "splash": 86.0}
		"prism":
			base = {"cost": 90, "name": "Aurora Prism", "role": "Long-range chains",
				"range": 285.0, "dmg": 30.0, "rate": 1.15, "splash": 0.0}
	var dmg_mult: Array = [1.0, 1.75, 2.7]
	var range_mult: Array = [1.0, 1.12, 1.25]
	base["dmg"] = float(base["dmg"]) * float(dmg_mult[lvl - 1])
	base["range"] = float(base["range"]) * float(range_mult[lvl - 1])
	if type == "cannon":
		base["splash"] = float(base["splash"]) + float(lvl - 1) * 14.0
	return base

func upgrade_cost(type: String, lvl: int) -> int:
	var base_cost: int = int(tower_stats(type, 1)["cost"])
	if lvl == 1:
		return int(round(float(base_cost) * 0.85))
	return int(round(float(base_cost) * 1.35))

func foe_stats(kind: String) -> Dictionary:
	match kind:
		"imp":
			return {"hp": 30.0, "speed": 108.0, "reward": 10, "score": 20,
				"leak": 1, "r": 17.0}
		"wolf":
			return {"hp": 44.0, "speed": 118.0, "reward": 12, "score": 25,
				"leak": 1, "r": 19.0}
		"golem":
			return {"hp": 320.0, "speed": 40.0, "reward": 34, "score": 80,
				"leak": 3, "r": 27.0}
		"boss":
			return {"hp": 1500.0, "speed": 33.0, "reward": 160, "score": 300,
				"leak": 6, "r": 36.0}
	return {"hp": 52.0, "speed": 64.0, "reward": 9, "score": 15,
		"leak": 1, "r": 20.0}

# ---------------------------------------------------------------- waves
func start_wave() -> void:
	if wave_active or finished or wave >= waves_total:
		return
	wave += 1
	wave_active = true
	# odd waves are sunny (melting), even waves are night (refreezing)
	phase = "day" if wave % 2 == 1 else "night"
	phase_t = phase_length()
	spawn_queue.clear()
	var count: int = 7 + wave * 2 + mini(level, 10)
	var is_final: bool = wave == waves_total
	if is_final:
		count = maxi(8, count - 3)
	for i in count:
		var kind: String = "raider"
		var roll: float = rng.randf()
		if phase == "day":
			if i >= 2 and roll < 0.34:
				kind = "imp"
			elif wave >= 3 and roll > 0.88:
				kind = "golem"
		else:
			if i >= 2 and roll < 0.38:
				kind = "wolf"
			elif wave >= 4 and roll > 0.90:
				kind = "golem"
		spawn_queue.append(kind)
	if is_final:
		spawn_queue.append("boss")
	spawn_t = 0.0
	if phase == "day":
		banner_text = "Wave %d — SUNNY: ice melts!" % wave
	else:
		banner_text = "Wave %d — NIGHT: refreeze!" % wave
	if is_final:
		banner_text = "Final wave — the Melt Golem!"
	banner_t = 2.0
	sfx("select", 0.9 if is_final else 1.0)

func spawn_foe(kind: String) -> void:
	var st: Dictionary = foe_stats(kind)
	var hp_scale: float = 1.0 + float(wave - 1) * 0.17 + float(mini(level - 1, 9)) * 0.30
	var hp: float = float(st["hp"]) * hp_scale
	var start: Vector2 = cell_centre(-1.0, 3.0)
	foes.append({"kind": kind, "p": start, "wp": 0,
		"hp": hp, "maxhp": hp,
		"speed": float(st["speed"]) * rng.randf_range(0.94, 1.06),
		"reward": int(st["reward"]), "score_v": int(st["score"]),
		"leak": int(st["leak"]), "r": float(st["r"]),
		"slow_t": 0.0, "flash": 0.0, "alive": true,
		"seed": rng.randf() * 100.0, "face": 1.0,
		"dist": 0.0})

# ---------------------------------------------------------------- building
func pad_coverage(centre: Vector2, range_px: float) -> int:
	var n: int = 0
	for cell_v in PATH_CELLS:
		var pc: Vector2i = cell_v
		if centre.distance_to(cell_centre(float(pc.x), float(pc.y))) <= range_px:
			n += 1
	return n

func best_pad(range_px: float) -> int:
	var best: int = -1
	var best_score: int = -1
	for i in cells.size():
		var cell: Dictionary = cells[i]
		if str(cell["kind"]) != "pad" or int(cell["occ"]) >= 0:
			continue
		var cov: int = pad_coverage(cell["centre"], range_px)
		if cov > best_score:
			best_score = cov
			best = i
	return best

func show_msg(text: String) -> void:
	msg_text = text
	msg_t = 1.6
	sfx("fail", 1.15)

func build_tower(cell_idx: int, type: String) -> bool:
	var cell: Dictionary = cells[cell_idx]
	if str(cell["kind"]) != "pad":
		show_msg("Towers need a stone pad.")
		return false
	if int(cell["occ"]) >= 0:
		show_msg("That pad is taken.")
		return false
	var cost: int = int(tower_stats(type, 1)["cost"])
	if shards < cost:
		show_msg("Not enough ice shards.")
		return false
	shards -= cost
	cell["occ"] = towers.size()
	towers.append({"cell": cell_idx, "type": type, "lvl": 1,
		"cd": 0.2, "angle": -PI / 2.0, "recoil": 0.0,
		"invested": cost, "flash": 0.0})
	sel_cell = cell_idx
	build_type = ""
	sfx("success", 1.05)
	burst(cell["centre"], accent(), 18, 240.0)
	floaters.append({"p": (cell["centre"] as Vector2)
		+ Vector2(0, -52 - float(towers.size() % 2) * 34.0),
		"text": str(tower_stats(type, 1)["name"]) + "!", "t": 0.0,
		"col": Color(0.10, 0.32, 0.55)})
	return true

func remove_tower(t_idx: int) -> void:
	cells[int(towers[t_idx]["cell"])]["occ"] = -1
	towers.remove_at(t_idx)
	for i in towers.size():
		cells[int(towers[i]["cell"])]["occ"] = i

func selected_tower() -> Dictionary:
	if sel_cell < 0:
		return {}
	var occ: int = int(cells[sel_cell]["occ"])
	if occ < 0:
		return {}
	return towers[occ]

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
			if shards >= cost:
				shards -= cost
				sel_t["lvl"] = lvl + 1
				sel_t["invested"] = int(sel_t["invested"]) + cost
				sfx("levelup", 1.05)
				burst(cells[sel_cell]["centre"], accent2(), 22, 280.0)
				floaters.append({"p": (cells[sel_cell]["centre"] as Vector2)
					+ Vector2(0, -56), "text": "Level %d!" % (lvl + 1),
					"t": 0.0, "col": Color(0.55, 0.38, 0.08)})
			else:
				show_msg("Not enough ice shards.")
		return
	if not sel_t.is_empty() and sell_rect().has_point(pos):
		var refund: int = int(round(float(int(sel_t["invested"])) * 0.7))
		shards += refund
		var occ: int = int(cells[sel_cell]["occ"])
		burst(cells[sel_cell]["centre"], accent(), 16, 230.0)
		floaters.append({"p": (cells[sel_cell]["centre"] as Vector2)
			+ Vector2(0, -50), "text": "+%d shards" % refund, "t": 0.0,
			"col": Color(0.10, 0.32, 0.55)})
		remove_tower(occ)
		sfx("collect", 0.9)
		return
	for i in TOWER_TYPES.size():
		if card_rect(i).has_point(pos):
			var type: String = TOWER_TYPES[i]
			if build_type == type:
				build_type = ""
			else:
				build_type = type
				sel_cell = -1
			sfx("tap")
			return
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
			build_tower(best, build_type)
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
	_step_cycle(dt)
	if wave_active and not spawn_queue.is_empty():
		spawn_t -= dt
		if spawn_t <= 0.0 and foes.size() < 55:
			spawn_t = maxf(0.42, 0.68 - float(wave) * 0.025)
			spawn_foe(str(spawn_queue.pop_front()))
	_move_foes(dt)
	if finished:
		return
	_fire_towers(dt)
	_move_projectiles(dt)
	var i: int = beams.size() - 1
	while i >= 0:
		beams[i]["t"] = float(beams[i]["t"]) + dt
		if float(beams[i]["t"]) > 0.22:
			beams.remove_at(i)
		i -= 1
	i = floaters.size() - 1
	while i >= 0:
		floaters[i]["t"] = float(floaters[i]["t"]) + dt
		var fp: Vector2 = floaters[i]["p"]
		floaters[i]["p"] = fp + Vector2(0, -34.0) * dt
		if float(floaters[i]["t"]) > 1.15:
			floaters.remove_at(i)
		i -= 1
	if wave_active and spawn_queue.is_empty() and foes.is_empty() \
			and not finished:
		wave_active = false
		var bonus: int = 26 + wave * 5
		shards += bonus
		add_score(60 + wave * 15)
		if wave >= waves_total:
			add_score(lives * 50)
			finished = true
			_round_finish()
			game_over(true, "Outpost held! %d hearts left, %d raiders stopped." % [lives, kills])
		else:
			var next_phase: String = "sunny" if (wave + 1) % 2 == 1 else "night"
			banner_text = "Wave %d cleared! +%d shards — next: %s" % [wave, bonus, next_phase]
			banner_t = 2.0
			sfx("success", 1.1)
			_round_save()

func _move_foes(dt: float) -> void:
	var i: int = foes.size() - 1
	while i >= 0:
		var f: Dictionary = foes[i]
		if not bool(f["alive"]):
			foes.remove_at(i)
			i -= 1
			continue
		f["flash"] = maxf(0.0, float(f["flash"]) - dt)
		f["slow_t"] = maxf(0.0, float(f["slow_t"]) - dt)
		var wp: int = int(f["wp"])
		if wp >= PATH_CELLS.size():
			_leak(f)
			foes.remove_at(i)
			if finished:
				return
			i -= 1
			continue
		var pc: Vector2i = PATH_CELLS[wp]
		var target: Vector2 = cell_centre(float(pc.x), float(pc.y))
		var p: Vector2 = f["p"]
		var spd: float = float(f["speed"])
		if float(f["slow_t"]) > 0.0:
			spd *= 0.55
		# sun imps hurry in sunshine, wolves hurry at night
		if str(f["kind"]) == "imp" and phase == "day":
			spd *= 1.18
		if str(f["kind"]) == "wolf" and phase == "night":
			spd *= 1.15
		var move: float = spd * dt
		var d: float = p.distance_to(target)
		if d > 1.0:
			f["face"] = 1.0 if target.x >= p.x else -1.0
		if d <= move:
			f["p"] = target
			f["wp"] = wp + 1
			f["dist"] = float(f["dist"]) + d
		else:
			f["p"] = p + (target - p).normalized() * move
			f["dist"] = float(f["dist"]) + move
		i -= 1

func _leak(f: Dictionary) -> void:
	lives -= int(f["leak"])
	leaks += 1
	var gate: Vector2 = cell_centre(10.0, 3.0)
	burst(gate, Color(1.0, 0.55, 0.45), 26, 340.0)
	popup(gate + Vector2(-70, -104), "-%d ♥" % int(f["leak"]),
		Color(1.0, 0.45, 0.40))
	sfx("fail", 0.9)
	do_shake(8.0)
	buzz(55)
	if lives <= 0 and not finished:
		finished = true
		_round_finish()
		game_over(false, "The outpost fell on wave %d. %d raiders stopped." % [wave, kills])

func _fire_towers(dt: float) -> void:
	var str_now: float = strength()
	for t_v in towers:
		var t: Dictionary = t_v
		t["cd"] = float(t["cd"]) - dt
		t["recoil"] = maxf(0.0, float(t["recoil"]) - dt * 4.5)
		t["flash"] = maxf(0.0, float(t["flash"]) - dt)
		var centre: Vector2 = cells[int(t["cell"])]["centre"]
		var st: Dictionary = tower_stats(str(t["type"]), int(t["lvl"]))
		# melted towers reach less far and hit softer
		var range_px: float = float(st["range"]) * (0.72 + 0.28 * str_now)
		var best: Dictionary = {}
		var best_dist: float = -1.0
		for f_v in foes:
			var f: Dictionary = f_v
			if not bool(f["alive"]):
				continue
			if centre.distance_to(f["p"]) > range_px:
				continue
			if float(f["dist"]) > best_dist:
				best_dist = float(f["dist"])
				best = f
		if not best.is_empty():
			var tp: Vector2 = best["p"]
			t["angle"] = (tp - centre).angle()
			if float(t["cd"]) <= 0.0 and projectiles.size() < 90:
				t["cd"] = float(st["rate"]) * (1.25 - 0.25 * str_now)
				t["recoil"] = 1.0
				projectiles.append({"p": centre + Vector2(0, -34),
					"aim": tp, "target": best,
					"dmg": float(st["dmg"]) * str_now,
					"splash": float(st["splash"]), "kind": str(t["type"]),
					"t": 0.0})
				sfx("shoot", rng.randf_range(1.25, 1.5)
					if str(t["type"]) == "spire" else rng.randf_range(0.7, 0.9))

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
		var spd: float = 640.0 if str(proj["kind"]) == "prism" else 520.0
		var step_len: float = spd * dt
		if p.distance_to(aim) <= step_len + 10.0 or float(proj["t"]) > 1.6:
			_impact(aim, proj)
			projectiles.remove_at(i)
		else:
			proj["p"] = p + (aim - p).normalized() * step_len
		i -= 1

func _impact(at: Vector2, proj: Dictionary) -> void:
	var kind: String = str(proj["kind"])
	var dmg: float = float(proj["dmg"])
	if kind == "cannon":
		burst(at, Color(0.75, 0.92, 1.0), 24, 320.0)
		burst(at, Color(1, 1, 1), 12, 200.0)
		sfx("pop", rng.randf_range(0.7, 0.9))
		for f_v in foes:
			var f: Dictionary = f_v
			if bool(f["alive"]) and (f["p"] as Vector2).distance_to(at) \
					<= float(proj["splash"]) + float(f["r"]) * 0.5:
				f["slow_t"] = maxf(float(f["slow_t"]), 0.7)
				_damage(f, dmg)
		return
	var target: Dictionary = proj["target"]
	if not bool(target.get("alive", false)):
		burst(at, accent(), 8, 180.0)
		return
	burst(at, accent(), 10, 220.0)
	if kind == "spire":
		target["slow_t"] = maxf(float(target["slow_t"]), 1.1)
		_damage(target, dmg)
	else:
		# prism chains to the nearest other foe for half damage
		_damage(target, dmg)
		var best: Dictionary = {}
		var best_d: float = 150.0
		for f_v in foes:
			var f: Dictionary = f_v
			if f == target or not bool(f["alive"]):
				continue
			var d: float = (f["p"] as Vector2).distance_to(at)
			if d < best_d:
				best_d = d
				best = f
		if not best.is_empty():
			beams.append({"a": at, "b": best["p"], "t": 0.0})
			burst(best["p"], Color(0.65, 1.0, 0.85), 10, 220.0)
			_damage(best, dmg * 0.5)

func _damage(f: Dictionary, dmg: float) -> void:
	if not bool(f["alive"]):
		return
	f["hp"] = float(f["hp"]) - dmg
	f["flash"] = 0.12
	if float(f["hp"]) > 0.0:
		return
	f["alive"] = false
	kills += 1
	shards += int(f["reward"])
	add_score(int(f["score_v"]))
	var p: Vector2 = f["p"]
	burst(p, Color(0.80, 0.93, 1.0), 20, 300.0)
	floaters.append({"p": p + Vector2(0, -44),
		"text": "+%d shards" % int(f["reward"]), "t": 0.0,
		"col": Color(0.10, 0.32, 0.55)})
	sfx("collect", rng.randf_range(0.95, 1.2))

func hud_text() -> String:
	return "W%d/%d ♥%d" % [maxi(wave, 1), waves_total, maxi(lives, 0)]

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
	# glacier ice field with tile seams and snow drifts
	rrect(c, f, 22, Color(0.74, 0.87, 0.97))
	for col in COLS:
		for row in ROWS:
			var centre: Vector2 = cell_centre(float(col), float(row))
			var rect := Rect2(centre - Vector2(cell_w(), cell_h()) * 0.5,
				Vector2(cell_w(), cell_h()))
			if (col + row) % 2 == 0:
				c.draw_rect(rect, Color(1, 1, 1, 0.10))
			c.draw_rect(rect, Color(0.55, 0.72, 0.90, 0.45), false, 2.0)
			var hsh: float = hash01(float(level * 91 + row * 17 + col * 7))
			if hsh < 0.30 and not is_path(col, row):
				c.draw_polygon(ellipse_pts(centre + Vector2(
					(hash01(float(col * 3 + row)) - 0.5) * 44.0,
					(hash01(float(row * 5 + col)) - 0.5) * 40.0), 26, 10),
					PackedColorArray([Color(0.96, 0.99, 1.0, 0.85)]))
			elif hsh > 0.88 and not is_path(col, row):
				# crevasse crack
				var cp: Vector2 = centre + Vector2(-18, 8)
				c.draw_polyline(PackedVector2Array([cp, cp + Vector2(14, -10),
					cp + Vector2(26, 2), cp + Vector2(42, -8)]),
					Color(0.30, 0.52, 0.78), 4.0, true)
	# packed-snow path with edge stones
	for pc_v in PATH_CELLS:
		var pc: Vector2i = pc_v
		var centre2: Vector2 = cell_centre(float(pc.x), float(pc.y))
		var rect2 := Rect2(centre2 - Vector2(cell_w(), cell_h()) * 0.5,
			Vector2(cell_w(), cell_h()))
		c.draw_rect(rect2, Color(0.93, 0.96, 1.0))
		c.draw_rect(rect2, Color(0.68, 0.80, 0.94, 0.6), false, 2.0)
		for k in 3:
			var sp: Vector2 = centre2 + Vector2(
				(hash01(float(pc.x * 7 + pc.y * 13 + k)) - 0.5) * 56.0,
				(hash01(float(pc.x * 3 + pc.y * 17 + k * 5)) - 0.5) * 56.0)
			c.draw_arc(sp, 8.0, 0, TAU, 12, Color(0.78, 0.87, 0.97), 2.5, true)
	# path direction chevrons
	for idx in range(1, PATH_CELLS.size() - 1, 2):
		var a_cell: Vector2i = PATH_CELLS[idx]
		var b_cell: Vector2i = PATH_CELLS[idx + 1]
		var ap: Vector2 = cell_centre(float(a_cell.x), float(a_cell.y))
		var bp: Vector2 = cell_centre(float(b_cell.x), float(b_cell.y))
		var dir: Vector2 = (bp - ap).normalized()
		var perp := Vector2(-dir.y, dir.x)
		var mid: Vector2 = (ap + bp) * 0.5
		c.draw_polyline(PackedVector2Array([mid - dir * 10.0 + perp * 12.0,
			mid + dir * 12.0, mid - dir * 10.0 - perp * 12.0]),
			Color(0.45, 0.65, 0.88, 0.8), 5.0, true)
	# entry sign
	var entry: Vector2 = cell_centre(0.0, 3.0)
	rrect(c, Rect2(entry + Vector2(-36, -62), Vector2(72, 30)), 8,
		Color(0.30, 0.42, 0.62), Color(0.18, 0.28, 0.46), 3)
	dtext(c, "PASS", entry + Vector2(0, -47), 19, Color(1.0, 0.96, 0.88))
	# stone pads
	for i in cells.size():
		var cell: Dictionary = cells[i]
		if str(cell["kind"]) != "pad":
			continue
		var centre3: Vector2 = cell["centre"]
		c.draw_polygon(ellipse_pts(centre3 + Vector2(0, 6), 38, 30),
			PackedColorArray([Color(0.52, 0.58, 0.68)]))
		c.draw_polygon(ellipse_pts(centre3, 36, 28),
			PackedColorArray([Color(0.68, 0.73, 0.82)]))
		c.draw_arc(centre3, 27.0, 0, TAU, 28, Color(0.50, 0.56, 0.68), 3.0, true)
		if int(cell["occ"]) < 0:
			var pulse: float = 0.45 + 0.35 * sin(t_run * 3.5 + float(i))
			dtext(c, "+", centre3 + Vector2(0, -2), 36,
				Color(0.20, 0.38, 0.60, pulse + 0.25))
	# phase tint over the field: warm sun glare or night blue
	if phase == "day":
		c.draw_rect(f, Color(1.0, 0.82, 0.42, 0.05 + melt * 0.10))
	else:
		c.draw_rect(f, Color(0.05, 0.10, 0.34, 0.24))
		for k in 26:
			var sx: float = f.position.x + hash01(float(k * 31)) * f.size.x
			var sy2: float = f.position.y + hash01(float(k * 17)) * f.size.y * 0.5
			var tw: float = 0.4 + 0.6 * absf(sin(t_run * 2.0 + float(k)))
			c.draw_circle(Vector2(sx, sy2), 2.6, Color(1, 1, 1, 0.75 * tw))
	# selected pad + range ring (range shrinks as the tower melts)
	if sel_cell >= 0:
		var centre4: Vector2 = cells[sel_cell]["centre"]
		var rect4 := Rect2(centre4 - Vector2(cell_w(), cell_h()) * 0.46,
			Vector2(cell_w(), cell_h()) * 0.92)
		var pulse2: float = 0.65 + 0.35 * sin(t_run * 6.0)
		c.draw_rect(rect4, Color(1.0, 0.90, 0.35, pulse2), false, 5.0)
		var sel_t: Dictionary = selected_tower()
		if not sel_t.is_empty():
			var st: Dictionary = tower_stats(str(sel_t["type"]),
				int(sel_t["lvl"]))
			var rng_px: float = float(st["range"]) \
				* (0.72 + 0.28 * strength())
			c.draw_circle(centre4, rng_px, Color(1.0, 0.90, 0.35, 0.10))
			c.draw_arc(centre4, rng_px, 0, TAU, 56,
				Color(1.0, 0.90, 0.35, 0.75), 3.0, true)
	_draw_outpost(c)
	for t_v in towers:
		var t: Dictionary = t_v
		_draw_tower(c, cells[int(t["cell"])]["centre"], t, 1.0)
	var sorted: Array = foes.duplicate()
	sorted.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return (a["p"] as Vector2).y < (b["p"] as Vector2).y)
	for f_v in sorted:
		var foe: Dictionary = f_v
		if bool(foe["alive"]):
			_draw_foe(c, foe)
	for proj_v in projectiles:
		var proj: Dictionary = proj_v
		var p: Vector2 = proj["p"]
		var kind: String = str(proj["kind"])
		if kind == "cannon":
			c.draw_circle(p, 15.0, Color(0.75, 0.92, 1.0, 0.6))
			c.draw_circle(p, 11.0, Color(0.88, 0.96, 1.0))
			c.draw_circle(p + Vector2(-4, -4), 4.5, Color.WHITE)
		elif kind == "prism":
			c.draw_polygon(star_points(p, 14.0, 6.0, t_run * 6.0),
				PackedColorArray([Color(0.65, 1.0, 0.85)]))
		else:
			c.draw_polygon(PackedVector2Array([p + Vector2(0, -13),
				p + Vector2(7, 8), p + Vector2(-7, 8)]),
				PackedColorArray([Color(0.80, 0.95, 1.0)]))
	for beam_v in beams:
		var beam: Dictionary = beam_v
		var ba: float = clampf(1.0 - float(beam["t"]) / 0.22, 0.0, 1.0)
		c.draw_line(beam["a"], beam["b"], Color(0.65, 1.0, 0.85, ba), 6.0, true)
		c.draw_line(beam["a"], beam["b"], Color(1, 1, 1, ba), 2.5, true)
	for fl_v in floaters:
		var fl: Dictionary = fl_v
		var col: Color = fl["col"]
		col.a = clampf(1.15 - float(fl["t"]), 0.0, 1.0)
		# backing pill so floater text reads over ice
		var tw2: float = font_bold.get_string_size(str(fl["text"]),
			HORIZONTAL_ALIGNMENT_LEFT, -1, 24).x
		rrect(c, Rect2((fl["p"] as Vector2) - Vector2(tw2 * 0.5 + 10.0, 19.0),
			Vector2(tw2 + 20.0, 38.0)), 16, Color(1, 1, 1, 0.72 * col.a))
		dtext(c, str(fl["text"]), fl["p"], 24, col)
	c.draw_rect(f, Color(0.40, 0.60, 0.85), false, 5.0)
	_draw_sun_dial(c)
	if banner_t > 0.0 and banner_text != "":
		var ba2: float = clampf(banner_t, 0.0, 1.0)
		rrect(c, Rect2(f.position.x + f.size.x * 0.5 - 300.0,
			f.position.y + 14.0, 600.0, 58.0), 20,
			Color(0.08, 0.20, 0.40, 0.88 * ba2))
		dtext(c, banner_text, Vector2(f.position.x + f.size.x * 0.5,
			f.position.y + 43.0), 31, Color(1, 1, 1, ba2))
	elif msg_t > 0.0 and msg_text != "":
		rrect(c, Rect2(f.position.x + f.size.x * 0.5 - 250.0,
			f.position.y + 14.0, 500.0, 54.0), 20,
			Color(0.45, 0.16, 0.14, 0.88))
		dtext(c, msg_text, Vector2(f.position.x + f.size.x * 0.5,
			f.position.y + 41.0), 28, Color(1, 1, 1))
	draw_panel(c)

func _draw_sun_dial(c: Control) -> void:
	# sun/moon with the phase timer arc, top-left of the field
	var f: Rect2 = field_rect()
	var centre: Vector2 = f.position + Vector2(58, 62)
	rrect(c, Rect2(centre - Vector2(52, 52), Vector2(104, 104)), 24,
		Color(0.08, 0.20, 0.40, 0.72), Color(1, 1, 1, 0.45), 2)
	var frac: float = clampf(phase_t / phase_length(), 0.0, 1.0)
	if phase == "day":
		for k in 8:
			var a: float = float(k) / 8.0 * TAU + t_run * 0.4
			c.draw_line(centre + Vector2(cos(a), sin(a)) * 26.0,
				centre + Vector2(cos(a), sin(a)) * 36.0,
				Color(1.0, 0.78, 0.30), 5.0, true)
		c.draw_circle(centre, 22.0, Color(1.0, 0.85, 0.35))
		c.draw_circle(centre + Vector2(-6, -6), 7.0, Color(1.0, 0.95, 0.65))
	else:
		c.draw_circle(centre, 21.0, Color(0.95, 0.97, 1.0))
		c.draw_circle(centre + Vector2(10, -7), 17.0, Color(0.10, 0.22, 0.42))
		c.draw_polygon(star_points(centre + Vector2(22, 16), 8.0, 3.5),
			PackedColorArray([Color(1.0, 0.92, 0.55)]))
	c.draw_arc(centre, 44.0, -PI / 2.0, -PI / 2.0 + frac * TAU, 40,
		accent2() if phase == "day" else accent(), 6.0, true)
	dtext(c, "%ds" % int(ceil(phase_t)), centre + Vector2(0, 40), 19,
		Color.WHITE)

func _draw_outpost(c: Control) -> void:
	var gate: Vector2 = cell_centre(10.0, 3.0)
	var bx: float = gate.x - 6.0
	# ice walls flanking the gate
	for wy in [gate.y - 118.0, gate.y + 34.0]:
		rrect(c, Rect2(bx, wy, 66, 84), 12, Color(0.62, 0.82, 0.97),
			Color(0.36, 0.58, 0.85), 4)
		for k in 3:
			c.draw_rect(Rect2(bx + 4.0 + float(k) * 22.0, wy - 14.0, 15, 18),
				Color(0.62, 0.82, 0.97))
		c.draw_line(Vector2(bx + 8, wy + 30), Vector2(bx + 58, wy + 30),
			Color(0.45, 0.68, 0.92), 4.0, true)
		c.draw_line(Vector2(bx + 8, wy + 56), Vector2(bx + 58, wy + 56),
			Color(0.45, 0.68, 0.92), 4.0, true)
	# gate arch + heart banner
	rrect(c, Rect2(bx - 4, gate.y - 44, 72, 88), 12, Color(0.45, 0.68, 0.92),
		Color(0.28, 0.50, 0.80), 4)
	rrect(c, Rect2(bx + 10, gate.y - 26, 44, 70), 16, Color(0.16, 0.30, 0.52))
	c.draw_polygon(heart_points(Vector2(bx + 32, gate.y - 58), 30.0),
		PackedColorArray([Color(0.95, 0.35, 0.42)]))
	dtext(c, "%d" % maxi(lives, 0), Vector2(bx + 32, gate.y - 58), 22,
		Color.WHITE)
	# flag on the north wall
	var fp := Vector2(bx + 33, gate.y - 118.0)
	c.draw_line(fp, fp + Vector2(0, -52), Color(0.30, 0.32, 0.40), 5.0, true)
	var wave: float = sin(t_run * 7.0) * 5.0
	c.draw_polygon(PackedVector2Array([fp + Vector2(0, -52),
		fp + Vector2(40, -44 + wave), fp + Vector2(0, -34)]),
		PackedColorArray([accent2()]))

func _draw_tower(c: Control, centre: Vector2, t: Dictionary, alpha: float) -> void:
	var type: String = str(t["type"])
	var lvl: int = int(t["lvl"])
	# melt shrink: towers slump as melt rises, puddle spreads
	var slump: float = 1.0 - melt * 0.38
	var puddle_r: float = 30.0 + melt * 26.0
	c.draw_polygon(ellipse_pts(centre + Vector2(0, 30), puddle_r, puddle_r * 0.34),
		PackedColorArray([Color(0.45, 0.72, 0.98, (0.35 + melt * 0.4) * alpha)]))
	c.draw_polygon(ellipse_pts(centre + Vector2(0, 32), 38, 12),
		PackedColorArray([Color(0.30, 0.45, 0.70, 0.35 * alpha)]))
	var ice: Color = Color(0.62, 0.86, 1.0, alpha).lerp(
		Color(0.78, 0.90, 0.98, alpha), melt)
	var ice_dark: Color = Color(0.34, 0.62, 0.92, alpha)
	var ice_lite: Color = Color(0.88, 0.96, 1.0, alpha)
	if type == "spire":
		# tall crystal shard cluster
		var hgt: float = (86.0 + float(lvl) * 10.0) * slump
		for shard_i in 3:
			var sx: float = centre.x + (float(shard_i) - 1.0) * 20.0
			var sh: float = hgt * (1.0 if shard_i == 1 else 0.62)
			var lean: float = (float(shard_i) - 1.0) * 8.0 + melt * 6.0
			c.draw_polygon(PackedVector2Array([
				Vector2(sx - 15, centre.y + 30), Vector2(sx + 15, centre.y + 30),
				Vector2(sx + lean, centre.y + 30 - sh)]),
				PackedColorArray([ice if shard_i == 1 else ice_dark]))
			c.draw_polygon(PackedVector2Array([
				Vector2(sx - 6, centre.y + 30),
				Vector2(sx + lean, centre.y + 30 - sh),
				Vector2(sx + 4, centre.y + 30)]),
				PackedColorArray([ice_lite]))
		c.draw_circle(centre + Vector2(melt * 6.0, 30.0 - hgt), 7.0,
			Color(0.85, 0.97, 1.0, alpha))
	elif type == "cannon":
		# squat ice mortar with a barrel aimed at the target
		var body_h: float = 52.0 * slump
		rrect(c, Rect2(centre + Vector2(-32, 30 - body_h),
			Vector2(64, body_h)), 14, ice, ice_dark, 4)
		for k in 3:
			c.draw_circle(centre + Vector2(-20.0 + float(k) * 20.0,
				30.0 - body_h * 0.35), 8.0, ice_lite)
		var angle: float = float(t["angle"])
		var dir := Vector2(cos(angle), sin(angle))
		var pivot: Vector2 = centre + Vector2(0, 18 - body_h) \
			- dir * float(t["recoil"]) * 7.0
		var muzzle: Vector2 = pivot + dir * 44.0
		var perp := Vector2(-dir.y, dir.x)
		c.draw_polygon(PackedVector2Array([pivot + perp * 14.0,
			pivot - perp * 14.0, muzzle - perp * 18.0, muzzle + perp * 18.0]),
			PackedColorArray([ice_dark]))
		c.draw_line(muzzle + perp * 18.0, muzzle - perp * 18.0,
			Color(0.20, 0.42, 0.72, alpha), 7.0, true)
		c.draw_circle(pivot, 15.0, ice_lite)
		c.draw_circle(pivot, 7.0, ice_dark)
	else:
		# aurora prism: floating crystal over an ice plinth
		var plinth_h: float = 30.0 * slump
		rrect(c, Rect2(centre + Vector2(-28, 30 - plinth_h),
			Vector2(56, plinth_h)), 10, ice, ice_dark, 4)
		var bob: float = sin(t_run * 2.6 + centre.x * 0.05) * 5.0
		var pc: Vector2 = centre + Vector2(0, -34.0 * slump + bob)
		var pr: float = (30.0 + float(lvl) * 4.0) * (1.0 - melt * 0.25)
		var aurora: Color = Color(0.45, 1.0, 0.80, alpha) if phase == "night" \
			else Color(0.55, 0.90, 1.0, alpha)
		c.draw_circle(pc, pr * 1.25, Color(aurora, 0.22 * alpha))
		c.draw_polygon(PackedVector2Array([pc + Vector2(0, -pr),
			pc + Vector2(pr * 0.72, 0), pc + Vector2(0, pr),
			pc + Vector2(-pr * 0.72, 0)]), PackedColorArray([aurora]))
		c.draw_polygon(PackedVector2Array([pc + Vector2(0, -pr),
			pc + Vector2(pr * 0.72, 0), pc]),
			PackedColorArray([Color(1, 1, 1, 0.75 * alpha)]))
		c.draw_circle(pc, 6.0, Color(1, 1, 1, alpha))
	# drip sparkles while melting hard
	if melt > 0.45 and alpha > 0.9:
		var drip_x: float = centre.x + sin(t_run * 5.0 + centre.y) * 22.0
		var drip_y: float = centre.y - 6.0 + fmod(t_run * 90.0 + centre.x, 38.0)
		c.draw_circle(Vector2(drip_x, drip_y), 4.0,
			Color(0.55, 0.82, 1.0, 0.9))
	# level pips + integrity bar
	for k in lvl:
		c.draw_circle(centre + Vector2(-14.0 + float(k) * 14.0, 46), 5.0,
			Color(1.0, 0.88, 0.45, alpha))
	if alpha > 0.9:
		var frac: float = clampf(1.0 - melt * 0.55, 0.0, 1.0)
		var bar := Rect2(centre + Vector2(-32, 54), Vector2(64, 9))
		rrect(c, bar, 4, Color(0, 0, 0, 0.35))
		rrect(c, Rect2(bar.position, Vector2(64.0 * frac, 9)), 4,
			Color(0.45, 0.85, 1.0).lerp(Color(1.0, 0.62, 0.30), melt))

func _draw_foe(c: Control, foe: Dictionary) -> void:
	var p: Vector2 = foe["p"]
	var kind: String = str(foe["kind"])
	var rr: float = float(foe["r"])
	var face: float = float(foe["face"])
	var seed_v: float = float(foe["seed"])
	var flash: bool = float(foe["flash"]) > 0.0
	var trot: float = sin(t_run * 11.0 + seed_v * 3.0)
	c.draw_polygon(ellipse_pts(p + Vector2(0, rr * 0.95), rr * 1.05, rr * 0.34),
		PackedColorArray([Color(0.30, 0.45, 0.70, 0.35)]))
	if kind == "wolf":
		var fur: Color = Color(1, 1, 1) if flash else Color(0.42, 0.46, 0.56)
		# tail, legs, body, head
		c.draw_line(p + Vector2(-face * rr * 0.9, -rr * 0.1),
			p + Vector2(-face * rr * 1.5, -rr * 0.55 + trot * 3.0), fur, rr * 0.36, true)
		for lx in [-0.55, 0.55]:
			var lp: Vector2 = p + Vector2(lx * rr, rr * 0.55)
			c.draw_line(lp, lp + Vector2(trot * 7.0 * signf(lx), rr * 0.55),
				fur.darkened(0.25), rr * 0.32, true)
		c.draw_polygon(ellipse_pts(p, rr * 1.15, rr * 0.72),
			PackedColorArray([fur]))
		c.draw_polygon(ellipse_pts(p + Vector2(face * rr * 0.15, rr * 0.28),
			rr * 0.7, rr * 0.42), PackedColorArray([fur.lightened(0.35)]))
		var head: Vector2 = p + Vector2(face * rr * 1.05, -rr * 0.45)
		for side in [-1.0, 1.0]:
			c.draw_polygon(PackedVector2Array([
				head + Vector2(side * rr * 0.34 - rr * 0.18, -rr * 0.36),
				head + Vector2(side * rr * 0.34, -rr * 0.92),
				head + Vector2(side * rr * 0.34 + rr * 0.24, -rr * 0.34)]),
				PackedColorArray([fur.darkened(0.18)]))
		c.draw_circle(head, rr * 0.55, fur.lightened(0.10))
		c.draw_polygon(ellipse_pts(head + Vector2(face * rr * 0.45, rr * 0.18),
			rr * 0.42, rr * 0.28), PackedColorArray([fur.lightened(0.4)]))
		c.draw_circle(head + Vector2(face * rr * 0.80, rr * 0.10), rr * 0.12,
			Color(0.14, 0.12, 0.16))
		c.draw_circle(head + Vector2(face * rr * 0.18, -rr * 0.16), rr * 0.11,
			Color(1.0, 0.85, 0.35))
	elif kind == "imp":
		var body: Color = Color(1, 1, 1) if flash else Color(0.96, 0.50, 0.18)
		# flame hair, round body, stubby legs, grin
		for k in 3:
			var fx: float = (float(k) - 1.0) * rr * 0.5
			var fh: float = rr * (1.15 + 0.25 * sin(t_run * 13.0 + float(k) * 2.0))
			c.draw_polygon(PackedVector2Array([
				p + Vector2(fx - rr * 0.3, -rr * 0.55),
				p + Vector2(fx + rr * 0.3, -rr * 0.55),
				p + Vector2(fx + trot * 3.0, -rr * 0.55 - fh)]),
				PackedColorArray([Color(1.0, 0.72, 0.25)]))
		for lx in [-0.45, 0.45]:
			var lp2: Vector2 = p + Vector2(lx * rr, rr * 0.7)
			c.draw_line(lp2, lp2 + Vector2(trot * 6.0 * signf(lx), rr * 0.4),
				body.darkened(0.3), rr * 0.36, true)
		c.draw_circle(p, rr * 0.95, body)
		c.draw_polygon(ellipse_pts(p + Vector2(0, rr * 0.35), rr * 0.55, rr * 0.45),
			PackedColorArray([Color(1.0, 0.85, 0.55)]))
		c.draw_circle(p + Vector2(-rr * 0.34, -rr * 0.22), rr * 0.15, Color.WHITE)
		c.draw_circle(p + Vector2(rr * 0.34, -rr * 0.22), rr * 0.15, Color.WHITE)
		c.draw_circle(p + Vector2(-rr * 0.34 + face * 2.0, -rr * 0.22),
			rr * 0.08, Color(0.16, 0.10, 0.08))
		c.draw_circle(p + Vector2(rr * 0.34 + face * 2.0, -rr * 0.22),
			rr * 0.08, Color(0.16, 0.10, 0.08))
		c.draw_arc(p + Vector2(0, rr * 0.12), rr * 0.42, 0.15 * PI, 0.85 * PI,
			14, Color(0.45, 0.18, 0.06), 4.0, true)
	elif kind == "golem" or kind == "boss":
		var rock: Color = Color(1, 1, 1) if flash else Color(0.55, 0.62, 0.72)
		var sc: float = rr / 27.0
		# lumbering ice-rock giant with crystal shoulders
		for lx in [-0.5, 0.5]:
			var lp3: Vector2 = p + Vector2(lx * rr, rr * 0.62)
			c.draw_line(lp3, lp3 + Vector2(trot * 5.0 * signf(lx), rr * 0.5),
				rock.darkened(0.3), rr * 0.5, true)
		for side in [-1.0, 1.0]:
			var sh: Vector2 = p + Vector2(side * rr * 0.95, -rr * 0.55)
			c.draw_line(sh, sh + Vector2(side * rr * 0.3, rr * 0.85 + trot * 3.0),
				rock.darkened(0.15), rr * 0.52, true)
			c.draw_circle(sh + Vector2(side * rr * 0.3, rr * 0.9), rr * 0.34,
				rock.darkened(0.25))
			c.draw_polygon(PackedVector2Array([
				sh + Vector2(-rr * 0.3, 0), sh + Vector2(rr * 0.3, 0),
				sh + Vector2(0, -rr * 0.85)]),
				PackedColorArray([Color(0.62, 0.86, 1.0)]))
		rrect(c, Rect2(p - Vector2(rr * 0.85, rr * 0.95),
			Vector2(rr * 1.7, rr * 1.65)), int(16.0 * sc), rock,
			rock.darkened(0.35), 4)
		c.draw_line(p + Vector2(-rr * 0.5, -rr * 0.1),
			p + Vector2(-rr * 0.15, rr * 0.35), rock.darkened(0.35), 4.0, true)
		c.draw_line(p + Vector2(rr * 0.45, rr * 0.05),
			p + Vector2(rr * 0.15, rr * 0.45), rock.darkened(0.35), 4.0, true)
		c.draw_circle(p + Vector2(-rr * 0.32, -rr * 0.55), rr * 0.13,
			Color(1.0, 0.55, 0.30))
		c.draw_circle(p + Vector2(rr * 0.32, -rr * 0.55), rr * 0.13,
			Color(1.0, 0.55, 0.30))
		rrect(c, Rect2(p + Vector2(-rr * 0.4, -rr * 0.28),
			Vector2(rr * 0.8, rr * 0.2)), 6, rock.darkened(0.45))
		if kind == "boss":
			c.draw_polygon(star_points(p + Vector2(0, -rr * 1.45), rr * 0.4,
				rr * 0.18), PackedColorArray([Color(1.0, 0.85, 0.35)]))
	else:
		# hooded raider with a pack and spear
		var coat: Color = Color(1, 1, 1) if flash else Color(0.62, 0.30, 0.34)
		for lx in [-0.4, 0.4]:
			var lp4: Vector2 = p + Vector2(lx * rr, rr * 0.65)
			c.draw_line(lp4, lp4 + Vector2(trot * 7.0 * signf(lx), rr * 0.5),
				Color(0.30, 0.28, 0.36), rr * 0.34, true)
		c.draw_line(p + Vector2(face * rr * 0.8, rr * 0.5),
			p + Vector2(face * rr * 1.15, -rr * 1.5), Color(0.45, 0.32, 0.20), 5.0, true)
		c.draw_polygon(PackedVector2Array([
			p + Vector2(face * rr * 1.15, -rr * 1.85),
			p + Vector2(face * rr * 1.32, -rr * 1.42),
			p + Vector2(face * rr * 0.98, -rr * 1.42)]),
			PackedColorArray([Color(0.80, 0.84, 0.90)]))
		c.draw_polygon(PackedVector2Array([
			p + Vector2(-rr * 0.72, rr * 0.85), p + Vector2(rr * 0.72, rr * 0.85),
			p + Vector2(rr * 0.5, -rr * 0.55), p + Vector2(-rr * 0.5, -rr * 0.55)]),
			PackedColorArray([coat]))
		rrect(c, Rect2(p + Vector2(-face * rr * 0.95 - rr * 0.3, -rr * 0.5),
			Vector2(rr * 0.6, rr * 0.85)), 8, Color(0.55, 0.42, 0.28),
			Color(0.40, 0.30, 0.19), 3)
		var head2: Vector2 = p + Vector2(0, -rr * 0.85)
		c.draw_circle(head2, rr * 0.52, Color(0.96, 0.76, 0.58))
		c.draw_arc(head2, rr * 0.55, PI * 0.9, PI * 2.1, 18,
			coat.darkened(0.15), rr * 0.42, true)
		c.draw_circle(head2 + Vector2(-rr * 0.2, 0), rr * 0.09,
			Color(0.14, 0.12, 0.16))
		c.draw_circle(head2 + Vector2(rr * 0.2, 0), rr * 0.09,
			Color(0.14, 0.12, 0.16))
		c.draw_line(p + Vector2(-rr * 0.45, -rr * 0.1),
			p + Vector2(rr * 0.45, -rr * 0.1), Color(0.98, 0.85, 0.55), 6.0, true)
	if float(foe["slow_t"]) > 0.0:
		c.draw_arc(p, rr * 1.25, 0, TAU, 28, Color(0.65, 0.90, 1.0, 0.8), 4.0, true)
	var frac: float = clampf(float(foe["hp"]) / maxf(1.0, float(foe["maxhp"])),
		0.0, 1.0)
	if frac < 0.999:
		var bar := Rect2(p + Vector2(-rr, -rr * 2.0), Vector2(rr * 2.0, 8))
		rrect(c, bar, 4, Color(0, 0, 0, 0.40))
		if frac > 0.02:
			rrect(c, Rect2(bar.position, Vector2(rr * 2.0 * frac, 8)), 4,
				Color(0.45, 0.90, 0.45).lerp(Color(0.98, 0.40, 0.30),
					1.0 - frac))

func draw_panel(c: Control) -> void:
	var px: float = panel_x()
	var panel := Rect2(px, 118.0, 284.0, H() - 136.0)
	rrect(c, panel, 22, Color(0.92, 0.96, 1.0), Color(0.36, 0.56, 0.82), 4)
	var ink_dark := Color(0.12, 0.24, 0.42)
	var pills: Array = [
		["%d shards" % shards, Color(0.78, 0.90, 1.0)],
		["♥ %d" % maxi(lives, 0), Color(1.0, 0.82, 0.80)],
		["Wave %d/%d" % [maxi(wave, 1), waves_total], Color(0.80, 0.92, 0.84)],
	]
	for i in 3:
		var rect := Rect2(px + 12.0 + float(i) * 88.0, 124.0, 84.0, 40.0)
		rrect(c, rect, 14, pills[i][1], Color(0, 0, 0, 0.18), 2)
		dtext(c, str(pills[i][0]), rect.get_center(), 15, ink_dark)
	# melt meter: the heart of the twist, always visible
	var melt_bar := Rect2(px + 14.0, 170.0, 256.0, 20.0)
	rrect(c, melt_bar, 10, Color(0.16, 0.30, 0.52), Color(0, 0, 0, 0.25), 2)
	if melt > 0.01:
		rrect(c, Rect2(melt_bar.position,
			Vector2(melt_bar.size.x * melt, melt_bar.size.y)), 10,
			Color(1.0, 0.72, 0.30))
	var phase_label: String
	if phase == "day":
		phase_label = "☀ MELTING  ice %d%%" % integrity_pct()
	else:
		phase_label = "☾ REFREEZING  ice %d%%" % integrity_pct()
		if melt <= 0.01:
			phase_label = "☾ DEEP FREEZE +15% dmg"
	dtext(c, phase_label, Vector2(px + 142.0, 180.0), 18, Color.WHITE)
	var info1: String = "Tap a card, then a pad."
	var info2: String = "Sun melts, night refreezes."
	var sel_t: Dictionary = selected_tower()
	if build_type != "":
		info1 = "%s chosen." % str(tower_stats(build_type, 1)["name"])
		info2 = "Now tap a stone pad."
	elif not sel_t.is_empty():
		var st: Dictionary = tower_stats(str(sel_t["type"]), int(sel_t["lvl"]))
		info1 = "%s  Lv %d" % [str(st["name"]), int(sel_t["lvl"])]
		info2 = "Dmg %d  Range %d" % [
			int(round(float(st["dmg"]) * strength())),
			int(round(float(st["range"]) * (0.72 + 0.28 * strength())))]
	dtext(c, info1, Vector2(px + 142.0, 206.0), 22, ink_dark)
	# cards
	for i in TOWER_TYPES.size():
		var type: String = TOWER_TYPES[i]
		var st2: Dictionary = tower_stats(type, 1)
		var rect2: Rect2 = card_rect(i)
		var afford: bool = shards >= int(st2["cost"])
		var chosen: bool = build_type == type
		var card_col: Color = Color(1.0, 1.0, 1.0) if afford \
			else Color(0.86, 0.89, 0.94)
		if chosen:
			card_col = Color(1.0, 0.94, 0.68)
		rrect(c, rect2, 16, card_col,
			Color(0.95, 0.72, 0.20) if chosen else Color(0.55, 0.68, 0.86),
			5 if chosen else 3)
		_draw_card_icon(c, rect2.position + Vector2(46, 44), type,
			1.0 if afford else 0.45)
		var text_col: Color = ink_dark if afford else Color(0.55, 0.58, 0.64)
		dtext_left(c, str(st2["name"]), rect2.position + Vector2(70, 22), 15,
			text_col)
		dtext_left(c, str(st2["role"]), rect2.position + Vector2(84, 46), 15,
			Color(0.30, 0.42, 0.60) if afford else text_col)
		dtext_left(c, "Stone pad", rect2.position + Vector2(88, 70), 17,
			Color(0.30, 0.42, 0.60) if afford else text_col)
		var coin_p: Vector2 = rect2.position + Vector2(242, 24)
		c.draw_circle(coin_p, 17.0, Color(0.78, 0.90, 1.0) if afford
			else Color(0.78, 0.82, 0.88))
		c.draw_arc(coin_p, 17.0, 0, TAU, 24, Color(0.36, 0.58, 0.85), 3.0, true)
		dtext(c, str(int(st2["cost"])), coin_p, 20, Color(0.12, 0.32, 0.55))
	if not sel_t.is_empty():
		var lvl: int = int(sel_t["lvl"])
		var up_rect: Rect2 = upgrade_rect()
		if lvl < 3:
			var cost: int = upgrade_cost(str(sel_t["type"]), lvl)
			var can: bool = shards >= cost
			rrect(c, up_rect, 16, Color(0.35, 0.72, 0.38) if can
				else Color(0.72, 0.74, 0.78), Color(0, 0, 0, 0.20), 3)
			dtext(c, "Upgrade", up_rect.get_center() + Vector2(0, -17), 26, Color.WHITE)
			dtext(c, str(cost), up_rect.get_center() + Vector2(0, 17), 26, Color.WHITE)
		else:
			rrect(c, up_rect, 16, Color(0.72, 0.74, 0.78),
				Color(0, 0, 0, 0.20), 3)
			dtext(c, "MAX LEVEL", up_rect.get_center(), 24, Color.WHITE)
		var refund: int = int(round(float(int(sel_t["invested"])) * 0.7))
		rrect(c, sell_rect(), 16, Color(0.85, 0.55, 0.30),
			Color(0, 0, 0, 0.20), 3)
		dtext(c, "Sell", sell_rect().get_center() + Vector2(0, -17), 26, Color.WHITE)
		dtext(c, str(refund), sell_rect().get_center() + Vector2(0, 17), 26, Color.WHITE)
	else:
		dtext(c, "Raiders left: %d" % (foes.size() + spawn_queue.size()),
			Vector2(px + 142.0, 554.0 + _panel_oy()), 26, Color(0.30, 0.42, 0.60))
	var s_rect: Rect2 = start_rect()
	if wave_active:
		rrect(c, s_rect, 18, Color(0.72, 0.74, 0.78), Color(0, 0, 0, 0.20), 3)
		dtext(c, "Wave %d..." % wave, s_rect.get_center(), 27, Color.WHITE)
	elif wave >= waves_total:
		rrect(c, s_rect, 18, Color(0.72, 0.74, 0.78), Color(0, 0, 0, 0.20), 3)
		dtext(c, "Done", s_rect.get_center(), 27, Color.WHITE)
	else:
		var pulse: float = 0.5 + 0.5 * sin(t_run * 4.5)
		var next_sunny: bool = (wave + 1) % 2 == 1
		rrect(c, s_rect, 18,
			(Color(0.92, 0.58, 0.20) if next_sunny
			else Color(0.24, 0.38, 0.78)).lightened(pulse * 0.12),
			Color(1, 1, 1, 0.65), 3)
		dtext(c, "Start Wave %d %s" % [wave + 1, "☀" if next_sunny else "☾"],
			s_rect.get_center(), 25, Color.WHITE)
	rrect(c, speed_rect(), 18, Color(0.30, 0.50, 0.85),
		Color(1, 1, 1, 0.55), 3)
	dtext(c, "%dx" % speed_mult, speed_rect().get_center(), 34, Color.WHITE)

func _draw_card_icon(c: Control, centre: Vector2, type: String, alpha: float) -> void:
	# simplified card icons matching the field towers
	if type == "spire":
		for shard_i in 3:
			var sx: float = centre.x + (float(shard_i) - 1.0) * 15.0
			var sh: float = 58.0 if shard_i == 1 else 38.0
			c.draw_polygon(PackedVector2Array([
				Vector2(sx - 11, centre.y + 26), Vector2(sx + 11, centre.y + 26),
				Vector2(sx + (float(shard_i) - 1.0) * 5.0, centre.y + 26 - sh)]),
				PackedColorArray([Color(0.62, 0.86, 1.0, alpha)
					if shard_i == 1 else Color(0.34, 0.62, 0.92, alpha)]))
	elif type == "cannon":
		rrect(c, Rect2(centre + Vector2(-26, -6), Vector2(52, 36)), 12,
			Color(0.62, 0.86, 1.0, alpha), Color(0.34, 0.62, 0.92, alpha), 3)
		var dir := Vector2(0.62, -0.78)
		var pivot: Vector2 = centre + Vector2(2, -12)
		var muzzle: Vector2 = pivot + dir * 36.0
		var perp := Vector2(-dir.y, dir.x)
		c.draw_polygon(PackedVector2Array([pivot + perp * 11.0,
			pivot - perp * 11.0, muzzle - perp * 14.0, muzzle + perp * 14.0]),
			PackedColorArray([Color(0.34, 0.62, 0.92, alpha)]))
		c.draw_line(muzzle + perp * 14.0, muzzle - perp * 14.0,
			Color(0.20, 0.42, 0.72, alpha), 6.0, true)
		c.draw_circle(pivot, 12.0, Color(0.88, 0.96, 1.0, alpha))
		c.draw_circle(muzzle + dir * 12.0, 8.0, Color(1, 1, 1, 0.9 * alpha))
	else:
		rrect(c, Rect2(centre + Vector2(-24, 12), Vector2(48, 20)), 8,
			Color(0.62, 0.86, 1.0, alpha), Color(0.34, 0.62, 0.92, alpha), 3)
		var pc: Vector2 = centre + Vector2(0, -18)
		c.draw_circle(pc, 30.0, Color(0.45, 1.0, 0.80, 0.22 * alpha))
		c.draw_polygon(PackedVector2Array([pc + Vector2(0, -26),
			pc + Vector2(19, 0), pc + Vector2(0, 26), pc + Vector2(-19, 0)]),
			PackedColorArray([Color(0.45, 1.0, 0.80, alpha)]))
		c.draw_polygon(PackedVector2Array([pc + Vector2(0, -26),
			pc + Vector2(19, 0), pc]),
			PackedColorArray([Color(1, 1, 1, 0.75 * alpha)]))

# ---------------------------------------------------------------- bot
func bot_build(type: String, cell_idx: int) -> void:
	if cell_idx < 0:
		return
	press(card_rect(TOWER_TYPES.find(type)).get_center())
	press(cells[cell_idx]["centre"])

func tower_count(type: String) -> int:
	var n: int = 0
	for t_v in towers:
		if str(t_v["type"]) == type:
			n += 1
	return n

func selftest_step(i: int) -> void:
	if finished:
		return
	if i == 1:
		bot_build("spire", best_pad(205.0))
		return
	if i == 2:
		bot_build("cannon", best_pad(225.0))
		return
	if i == 3:
		bot_build("prism", best_pad(285.0))
		return
	if i == 4:
		press(start_rect().get_center())
		return
	if i == 5:
		press(speed_rect().get_center())
		return
	if i < 12 or i % 10 != 0:
		return
	if tower_count("spire") < 3 and shards >= 60:
		bot_build("spire", best_pad(205.0))
	elif tower_count("cannon") < 3 and shards >= 110:
		bot_build("cannon", best_pad(225.0))
	elif tower_count("prism") < 3 and shards >= 90:
		bot_build("prism", best_pad(285.0))
	else:
		for t_v in towers:
			var t: Dictionary = t_v
			if int(t["lvl"]) < 3 \
					and shards >= upgrade_cost(str(t["type"]), int(t["lvl"])):
				press(cells[int(t["cell"])]["centre"])
				press(upgrade_rect().get_center())
				break
	if not wave_active and wave < waves_total:
		press(start_rect().get_center())

# Menu motif (extracted verbatim from core draw_menu_art, "glacieroutpost" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	# glacier pass: sun melting a spire on the left, moon and
	# aurora refreezing a prism on the right, outpost centre
	for go_k in 5:
		var go_aurora := PackedVector2Array()
		for go_j in 17:
			var go_t: float = float(go_j) / 16.0
			go_aurora.append(center + Vector2(-150.0 + go_t * 300.0,
				-150.0 + float(go_k) * 13.0
				+ sin(go_t * 6.2 + float(go_k)) * 16.0))
		c.draw_polyline(go_aurora,
			Color(0.45, 1.0, 0.80, 0.20 - float(go_k) * 0.03), 9.0, true)
	# sun top-left with rays
	var go_sun := center + Vector2(-118, -104)
	for go_k in 8:
		var go_a: float = float(go_k) / 8.0 * TAU + time_alive * 0.4
		c.draw_line(go_sun + Vector2(cos(go_a), sin(go_a)) * 34.0,
			go_sun + Vector2(cos(go_a), sin(go_a)) * 48.0,
			Color(1.0, 0.78, 0.30), 6.0, true)
	c.draw_circle(go_sun, 29.0, Color(1.0, 0.85, 0.35))
	c.draw_circle(go_sun + Vector2(-8, -8), 9.0,
		Color(1.0, 0.95, 0.65))
	# moon and stars top-right
	var go_moon := center + Vector2(122, -108)
	c.draw_circle(go_moon, 27.0, Color(0.95, 0.97, 1.0))
	c.draw_circle(go_moon + Vector2(13, -9), 22.0,
		Color(0.16, 0.30, 0.55))
	for go_k in 5:
		var go_star := center + Vector2(66.0 + float((go_k * 29) % 84),
			-146.0 + float((go_k * 41) % 66))
		c.draw_polygon(star_points(go_star, 8.0, 3.5),
			PackedColorArray([Color(1.0, 0.92, 0.55)]))
	# glacier field and winding path
	var go_field := PackedVector2Array([center + Vector2(-152, 148),
		center + Vector2(-138, 6), center + Vector2(138, 6),
		center + Vector2(152, 148)])
	c.draw_polygon(go_field, PackedColorArray([Color(0.74, 0.87, 0.97)]))
	var go_path := PackedVector2Array()
	for go_k in 25:
		var go_t2: float = float(go_k) / 24.0
		go_path.append(center + Vector2(-142.0 + go_t2 * 284.0,
			104.0 + sin(go_t2 * 9.4) * 30.0))
	c.draw_polyline(go_path, Color(0.95, 0.97, 1.0), 34.0, true)
	c.draw_polyline(go_path, Color(0.82, 0.90, 0.98), 24.0, true)
	for go_k in 7:
		var go_drift := center + Vector2(-128.0 + float(go_k) * 42.0,
			34.0 + float((go_k * 31) % 24))
		c.draw_circle(go_drift, 13.0, Color(0.96, 0.99, 1.0, 0.9))
	# ice outpost centre: walls, gate, heart banner, flag
	var go_fort := center + Vector2(0, 62)
	for go_side in [-1.0, 1.0]:
		var go_wall := Rect2(go_fort + Vector2(go_side * 62.0 - 30.0,
			-58.0), Vector2(60, 104))
		rrect(c, go_wall, 12, Color(0.62, 0.82, 0.97),
			Color(0.36, 0.58, 0.85), 4)
		for go_k in 3:
			c.draw_rect(Rect2(go_wall.position
				+ Vector2(4.0 + float(go_k) * 20.0, -15.0),
				Vector2(14, 18)), Color(0.62, 0.82, 0.97))
		c.draw_line(go_wall.position + Vector2(8, 34),
			go_wall.position + Vector2(52, 34),
			Color(0.45, 0.68, 0.92), 4.0, true)
		c.draw_line(go_wall.position + Vector2(8, 66),
			go_wall.position + Vector2(52, 66),
			Color(0.45, 0.68, 0.92), 4.0, true)
		c.draw_rect(Rect2(go_fort + Vector2(go_side * 62.0 - 11.0,
			-34.0), Vector2(22, 30)), Color(1.0, 0.85, 0.45))
		c.draw_rect(Rect2(go_fort + Vector2(go_side * 62.0 - 11.0,
			-34.0), Vector2(22, 30)), Color(0.36, 0.58, 0.85),
			false, 3.0)
	rrect(c, Rect2(go_fort + Vector2(-34, -44), Vector2(68, 90)), 12,
		Color(0.45, 0.68, 0.92), Color(0.28, 0.50, 0.80), 4)
	rrect(c, Rect2(go_fort + Vector2(-20, -24), Vector2(40, 70)), 16,
		Color(0.16, 0.30, 0.52))
	c.draw_polygon(heart_points(go_fort + Vector2(0, -66), 34.0),
		PackedColorArray([Color(0.95, 0.35, 0.42)]))
	var go_pole := go_fort + Vector2(62, -73)
	c.draw_line(go_pole, go_pole + Vector2(0, -54),
		Color(0.30, 0.32, 0.40), 5.0, true)
	var go_wave: float = sin(time_alive * 7.0) * 5.0
	c.draw_polygon(PackedVector2Array([go_pole + Vector2(0, -54),
		go_pole + Vector2(42, -46 + go_wave),
		go_pole + Vector2(0, -36)]), PackedColorArray([accent2()]))
	# melting frost spire under the sun, puddle spreading
	var go_spire := center + Vector2(-118, 96)
	c.draw_circle(go_spire + Vector2(0, 38), 34.0,
		Color(0.45, 0.72, 0.98, 0.75))
	c.draw_circle(go_spire + Vector2(0, 40), 24.0,
		Color(0.62, 0.84, 1.0, 0.9))
	for go_shard in 3:
		var go_sx: float = go_spire.x + (float(go_shard) - 1.0) * 19.0
		var go_sh: float = 62.0 if go_shard == 1 else 40.0
		c.draw_polygon(PackedVector2Array([
			Vector2(go_sx - 14, go_spire.y + 36),
			Vector2(go_sx + 14, go_spire.y + 36),
			Vector2(go_sx + 9.0, go_spire.y + 36.0 - go_sh)]),
			PackedColorArray([Color(0.62, 0.86, 1.0) if go_shard == 1
				else Color(0.34, 0.62, 0.92)]))
		c.draw_polygon(PackedVector2Array([
			Vector2(go_sx - 5, go_spire.y + 36),
			Vector2(go_sx + 9.0, go_spire.y + 36.0 - go_sh),
			Vector2(go_sx + 4, go_spire.y + 36)]),
			PackedColorArray([Color(0.88, 0.96, 1.0)]))
	for go_k in 3:
		var go_drip := go_spire + Vector2(-16.0 + float(go_k) * 16.0,
			-6.0 + fmod(time_alive * 70.0 + float(go_k) * 17.0, 40.0))
		c.draw_circle(go_drip, 4.5, Color(0.55, 0.82, 1.0))
	# refrozen aurora prism under the moon, glowing
	var go_prism := center + Vector2(118, 96)
	rrect(c, Rect2(go_prism + Vector2(-27, 8), Vector2(54, 30)), 10,
		Color(0.62, 0.86, 1.0), Color(0.34, 0.62, 0.92), 4)
	var go_bob: float = sin(time_alive * 2.6) * 5.0
	var go_pc := go_prism + Vector2(0, -34 + go_bob)
	c.draw_circle(go_pc, 42.0, Color(0.45, 1.0, 0.80, 0.22))
	c.draw_polygon(PackedVector2Array([go_pc + Vector2(0, -34),
		go_pc + Vector2(25, 0), go_pc + Vector2(0, 34),
		go_pc + Vector2(-25, 0)]),
		PackedColorArray([Color(0.45, 1.0, 0.80)]))
	c.draw_polygon(PackedVector2Array([go_pc + Vector2(0, -34),
		go_pc + Vector2(25, 0), go_pc]),
		PackedColorArray([Color(1, 1, 1, 0.75)]))
	c.draw_circle(go_pc, 6.5, Color.WHITE)
	for go_k in 4:
		var go_spark := go_pc + Vector2(
			sin(time_alive * 2.2 + float(go_k) * 1.7) * 44.0,
			cos(time_alive * 2.2 + float(go_k) * 1.7) * 34.0)
		c.draw_polygon(star_points(go_spark, 7.0, 3.0),
			PackedColorArray([Color(0.75, 1.0, 0.90)]))
	# glacier cannon front-left of the gate, barrel raised
	var go_cannon := center + Vector2(-52, 128)
	rrect(c, Rect2(go_cannon + Vector2(-30, -22), Vector2(60, 44)), 13,
		Color(0.62, 0.86, 1.0), Color(0.34, 0.62, 0.92), 4)
	var go_dir := Vector2(-0.62, -0.78)
	var go_pivot := go_cannon + Vector2(-2, -24)
	var go_muzzle: Vector2 = go_pivot + go_dir * 42.0
	var go_perp := Vector2(-go_dir.y, go_dir.x)
	c.draw_polygon(PackedVector2Array([go_pivot + go_perp * 13.0,
		go_pivot - go_perp * 13.0, go_muzzle - go_perp * 17.0,
		go_muzzle + go_perp * 17.0]),
		PackedColorArray([Color(0.34, 0.62, 0.92)]))
	c.draw_line(go_muzzle + go_perp * 17.0, go_muzzle - go_perp * 17.0,
		Color(0.20, 0.42, 0.72), 7.0, true)
	c.draw_circle(go_pivot, 14.0, Color(0.88, 0.96, 1.0))
	c.draw_circle(go_muzzle + go_dir * 16.0, 10.0, Color.WHITE)
	# hooded raider sneaking up the path
	var go_foe := center + Vector2(58, 132)
	c.draw_polygon(PackedVector2Array([go_foe + Vector2(-17, 20),
		go_foe + Vector2(17, 20), go_foe + Vector2(12, -14),
		go_foe + Vector2(-12, -14)]),
		PackedColorArray([Color(0.62, 0.30, 0.34)]))
	c.draw_circle(go_foe + Vector2(0, -22), 13.0,
		Color(0.96, 0.76, 0.58))
	c.draw_arc(go_foe + Vector2(0, -22), 13.5, PI * 0.9, PI * 2.1, 18,
		Color(0.52, 0.25, 0.29), 10.0, true)
	c.draw_circle(go_foe + Vector2(-5, -20), 2.6,
		Color(0.14, 0.12, 0.16))
	c.draw_circle(go_foe + Vector2(5, -20), 2.6,
		Color(0.14, 0.12, 0.16))
	c.draw_line(go_foe + Vector2(16, 12), go_foe + Vector2(24, -34),
		Color(0.45, 0.32, 0.20), 5.0, true)
	c.draw_polygon(PackedVector2Array([go_foe + Vector2(24, -44),
		go_foe + Vector2(30, -32), go_foe + Vector2(18, -32)]),
		PackedColorArray([Color(0.80, 0.84, 0.90)]))
