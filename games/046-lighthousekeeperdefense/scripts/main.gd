# Lighthouse Keeper Defense — active tower defense on a foggy coast.
# The great beam is your main tower and you aim it yourself: drag to sweep
# it across the sea lanes. Foes caught in the beam burn and slow, but the
# lamp heats up while it scorches — park it on one lane and it overheats,
# so keep sweeping to cool it. Side lamps (steady lamp, flare mortar, bell
# buoy) are bought with salvage, auto-fire, and upgrade twice. Fog
# wraiths, storm gulls, shadow boats and a fog leviathan drift for the
# rock; do not let the lamp oil run dry. Landscape.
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
	var eco := _round_int(cf, "salvage", 0, 100000)
	var liv := _round_int(cf, "oil", 1, 99)
	var kil := _round_int(cf, "kills", 0, 100000)
	var bang := _round_float(cf, "beam_angle", -7.0, 7.0)
	var btgt := _round_float(cf, "beam_target", -7.0, 7.0)
	var heat_v := _round_float(cf, "heat", 0.0, 100.0)
	var oh := _round_float(cf, "overheated_t", 0.0, 10.0)
	var raw: Variant = cf.get_value("round", "towers", null)
	if lvl == -9999 or wv == -9999 or scr == -9999 or eco == -9999 \
			or liv == -9999 or kil == -9999 or bang == -99999.0 \
			or btgt == -99999.0 or heat_v == -99999.0 or oh == -99999.0 \
			or not (raw is Array) or (raw as Array).size() > 9 \
			or wv >= 7 + mini(lvl, 3):
		return {}
	var towers_s: Array = []
	var seen := {}
	for e_v in raw:
		if not (e_v is Array) or (e_v as Array).size() != 4:
			return {}
		var e: Array = e_v
		var plot := _round_eint(e, 0, 0, 8)
		var tlvl := _round_eint(e, 2, 1, 3)
		var inv := _round_eint(e, 3, 0, 100000)
		if plot == -9999 or tlvl == -9999 or inv == -9999 \
				or not (e[1] is String) or not LAMP_TYPES.has(e[1]) \
				or seen.has(plot):
			return {}
		seen[plot] = true
		towers_s.append([plot, e[1], tlvl, inv])
	return {"level": lvl, "wave": wv, "score": scr, "salvage": eco,
		"oil": liv, "kills": kil, "beam_angle": bang, "beam_target": btgt,
		"heat": heat_v, "overheated_t": oh, "towers": towers_s}

func _round_save() -> void:
	if not _round_active or wave_active or finished:
		return
	if wave == 0 and score == 0 and towers.is_empty() \
			and salvage == 200 + level * 10 and oil == 12:
		return
	var towers_s: Array = []
	for t in towers:
		towers_s.append([int(t["plot"]), str(t["type"]), int(t["lvl"]),
			int(t["invested"])])
	var cf := ConfigFile.new()
	cf.set_value("round", "v", 1)
	cf.set_value("round", "level", level)
	cf.set_value("round", "wave", wave)
	cf.set_value("round", "score", score)
	cf.set_value("round", "salvage", salvage)
	cf.set_value("round", "oil", oil)
	cf.set_value("round", "kills", kills)
	cf.set_value("round", "beam_angle", beam_angle)
	cf.set_value("round", "beam_target", beam_target)
	cf.set_value("round", "heat", heat)
	cf.set_value("round", "overheated_t", overheated_t)
	cf.set_value("round", "towers", towers_s)
	cf.save("user://round.cfg")

func _round_apply(sv: Dictionary) -> void:
	wave = int(sv["wave"])
	score = int(sv["score"])
	salvage = int(sv["salvage"])
	oil = int(sv["oil"])
	kills = int(sv["kills"])
	beam_angle = float(sv["beam_angle"])
	beam_target = float(sv["beam_target"])
	heat = float(sv["heat"])
	overheated_t = float(sv["overheated_t"])
	aiming = false
	towers.clear()
	for e in sv["towers"]:
		var plot := int(e[0])
		if plot >= plots.size() or int(plots[plot]["tower"]) >= 0:
			continue
		plots[plot]["tower"] = towers.size()
		towers.append({"plot": plot, "type": str(e[1]), "lvl": int(e[2]),
			"cd": 0.15, "angle": PI, "invested": int(e[3]), "recoil": 0.0})
	sel_plot = -1
	preview_type = ""
	build_type = ""
	banner_text = "Resumed — wave %d next" % (wave + 1)
	banner_t = 2.0

const LAMP_TYPES: Array = ["steady", "flare", "bell"]
const BEAM_HALF := 0.17
const BEAM_RANGE := 950.0
const BEAM_DPS := 64.0

var salvage: int = 210
var oil: int = 12
var wave: int = 0
var waves_total: int = 8
var wave_active: bool = false
var spawn_queue: Array = []
var spawn_t: float = 0.0
var speed_mult: int = 1
var plots: Array = []       # {p,tower:int}
var towers: Array = []      # {plot,type,lvl,cd,angle,invested,recoil}
var foes: Array = []        # {kind,p,hp,maxhp,speed,reward,score,r,steal,...}
var projectiles: Array = [] # {p,aim,target,kind,dmg,splash,speed,t,from}
var rings: Array = []       # {p,r,maxr,t,col}
var floaters: Array = []    # {p,text,t,col}
var sel_plot: int = -1
var preview_type: String = ""
var build_type: String = ""
var banner_text: String = ""
var banner_t: float = 0.0
var t_run: float = 0.0
var finished: bool = false
var kills: int = 0
var beam_angle: float = PI
var beam_target: float = PI
var beam_angvel: float = 0.0
var aiming: bool = false
var heat: float = 0.0
var overheated_t: float = 0.0
var beam_hits: int = 0

func game_config() -> Dictionary:
	return {
		"title": "Lighthouse Keeper Defense",
		"subtitle": "Sweep the beam. Hold back the fog.",
		"howto": "Drag on the sea to aim the great beam. Foes caught in it burn and slow down — but the lamp heats up while it scorches. Park the beam on one lane and it overheats and goes dark, so keep sweeping: moving through empty sea cools it fastest.\n\nSpend salvage on side lamps: the steady lamp auto-fires bolts, the flare mortar lobs splashing flares, and the bell buoy pulses to slow everything near it. Tap a lamp card, then a rock or buoy spot. Tap a placed lamp to upgrade or sell it.\n\nShadow boats shrug off lamp fire — only the beam truly hurts them. Survive every wave before the lamp oil runs dry.",
		"hint": "Drag to sweep the beam — don't let it overheat",
		"motif": "lighthousebeam",
		"has_levels": true,
		"bg_top": Color(0.04, 0.12, 0.23), "bg_bot": Color(0.07, 0.23, 0.36),
		"accent": Color(1.0, 0.82, 0.40), "accent2": Color(0.44, 0.89, 0.76),
		"panel": Color(0.07, 0.14, 0.24, 0.95),
	}

# ---------------------------------------------------------------- layout
func panel_x() -> float:
	return W() - 324.0

func lamp_pos() -> Vector2:
	return Vector2(W() - 408.0, 296.0)

func rock_pos() -> Vector2:
	return Vector2(W() - 408.0, 402.0)

func card_rect(i: int) -> Rect2:
	# Patch6 D: cards 100->86 tall so upgrade/start rows are 88 visual+hit
	return Rect2(panel_x() + 14.0, 234.0 + float(i) * 92.0 + _panel_oy() * float(i + 1) / 3.0, 296.0, 86.0)

func upgrade_rect() -> Rect2:
	return Rect2(panel_x() + 14.0, 514.0 + _panel_oy(), 176.0, 88.0)

func sell_rect() -> Rect2:
	return Rect2(panel_x() + 202.0, 514.0 + _panel_oy(), 108.0, 88.0)

func start_rect() -> Rect2:
	return Rect2(panel_x() + 14.0, 610.0 + _panel_oy(), 196.0, 88.0)

func speed_rect() -> Rect2:
	return Rect2(panel_x() + 222.0, 610.0 + _panel_oy(), 88.0, 88.0)

func hash01(n: float) -> float:
	var v: float = sin(n * 12.9898) * 43758.5453
	return v - floor(v)

func reset_game() -> void:
	var _sv := _round_take()
	if not _sv.is_empty():
		level = int(_sv["level"])
	_round_active = false
	salvage = 200 + level * 10
	oil = 12
	wave = 0
	waves_total = 7 + mini(level, 3)
	wave_active = false
	spawn_queue.clear()
	spawn_t = 0.0
	speed_mult = 1
	towers.clear()
	foes.clear()
	projectiles.clear()
	rings.clear()
	floaters.clear()
	sel_plot = -1
	preview_type = ""
	build_type = ""
	banner_text = ""
	banner_t = 0.0
	t_run = 0.0
	finished = false
	kills = 0
	beam_angle = PI
	beam_target = PI
	beam_angvel = 0.0
	aiming = false
	heat = 0.0
	overheated_t = 0.0
	beam_hits = 0
	plots.clear()
	var spots: Array = [Vector2(176, 196), Vector2(176, 548), Vector2(352, 356),
		Vector2(352, 612), Vector2(528, 196), Vector2(528, 548),
		Vector2(688, 348), Vector2(688, 612), Vector2(300, 486)]
	for sp in spots:
		plots.append({"p": sp, "tower": -1})
	_round_active = true
	_round_wiped = false
	if not _sv.is_empty():
		_round_apply(_sv)
	_round_save()

# ---------------------------------------------------------------- stats
func lamp_stats(type: String, lvl: int) -> Dictionary:
	var base: Dictionary = {}
	match type:
		"steady":
			base = {"cost": 50, "range": 238.0, "dmg": 17.0, "rate": 0.55,
				"name": "Steady Lamp", "role": "Fast auto-fire bolts",
				"splash": 0.0, "proj_speed": 640.0}
		"flare":
			base = {"cost": 80, "range": 312.0, "dmg": 34.0, "rate": 1.7,
				"name": "Flare Mortar", "role": "Splash flares",
				"splash": 90.0, "proj_speed": 440.0}
		"bell":
			base = {"cost": 60, "range": 218.0, "dmg": 6.0, "rate": 1.45,
				"name": "Bell Buoy", "role": "Pulse slows nearby",
				"splash": 0.0, "proj_speed": 0.0}
	var dmg_mult: Array = [1.0, 1.8, 2.8]
	var range_mult: Array = [1.0, 1.12, 1.25]
	base["dmg"] = float(base["dmg"]) * float(dmg_mult[lvl - 1])
	base["range"] = float(base["range"]) * float(range_mult[lvl - 1])
	return base

func upgrade_cost(type: String, lvl: int) -> int:
	var base_cost: int = int(lamp_stats(type, 1)["cost"])
	if lvl == 1:
		return int(round(float(base_cost) * 0.8))
	return int(round(float(base_cost) * 1.3))

func foe_stats(kind: String) -> Dictionary:
	match kind:
		"wraith":
			return {"hp": 48.0, "speed": 47.0, "reward": 8, "score": 12,
				"r": 22.0, "steal": 1}
		"gull":
			return {"hp": 32.0, "speed": 92.0, "reward": 10, "score": 16,
				"r": 19.0, "steal": 1}
		"boat":
			return {"hp": 165.0, "speed": 31.0, "reward": 16, "score": 24,
				"r": 30.0, "steal": 2}
		"leviathan":
			return {"hp": 950.0, "speed": 23.0, "reward": 140, "score": 300,
				"r": 52.0, "steal": 3}
	return {"hp": 48.0, "speed": 47.0, "reward": 8, "score": 12,
		"r": 22.0, "steal": 1}

# ---------------------------------------------------------------- waves
func start_wave() -> void:
	if wave_active or finished or wave >= waves_total:
		return
	wave += 1
	wave_active = true
	spawn_queue.clear()
	var count: int = 8 + wave * 2 + mini(level, 10)
	var is_boss: bool = wave % 5 == 0
	if is_boss:
		count = maxi(7, count - 6)
	for i in count:
		var kind: String = "wraith"
		if i >= 3:
			var roll: float = rng.randf()
			if wave >= 3 and roll < 0.20:
				kind = "boat"
			elif wave >= 2 and roll < 0.46:
				kind = "gull"
		spawn_queue.append(kind)
	if is_boss:
		spawn_queue.append("leviathan")
	spawn_t = 0.0
	banner_text = "Wave %d%s" % [wave, " — FOG LEVIATHAN!" if is_boss else ""]
	banner_t = 1.7
	sfx("select", 0.85 if is_boss else 1.0)

func spawn_foe(kind: String) -> void:
	var st: Dictionary = foe_stats(kind)
	var hp_scale: float = 1.0 + float(wave - 1) * 0.16 + float(mini(level - 1, 9)) * 0.38
	var hp: float = float(st["hp"]) * hp_scale
	var lanes: Array = [168.0, 282.0, 402.0, 522.0, 622.0]
	var y: float = float(lanes[rng.randi_range(0, lanes.size() - 1)])
	y += rng.randf_range(-26.0, 26.0)
	foes.append({"kind": kind, "p": Vector2(-46.0, y), "hp": hp, "maxhp": hp,
		"speed": float(st["speed"]) * rng.randf_range(0.94, 1.06),
		"reward": int(st["reward"]), "score": int(st["score"]),
		"r": float(st["r"]), "steal": int(st["steal"]),
		"slow_t": 0.0, "slow_f": 1.0, "alive": true, "flash": 0.0,
		"seed": rng.randf() * 100.0})

# ---------------------------------------------------------------- building
func plot_coverage(plot: Dictionary, range_px: float) -> int:
	var centre: Vector2 = plot["p"]
	var n: int = 0
	for lane_y in [168.0, 282.0, 402.0, 522.0, 622.0]:
		var a := Vector2(-40.0, lane_y)
		var b: Vector2 = rock_pos()
		for s in 25:
			var p: Vector2 = a.lerp(b, float(s) / 24.0)
			if centre.distance_to(p) <= range_px:
				n += 1
	return n

func best_plot(type: String) -> int:
	var range_px: float = float(lamp_stats(type, 1)["range"])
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

func build_lamp(plot_idx: int, type: String) -> bool:
	var plot: Dictionary = plots[plot_idx]
	var cost: int = int(lamp_stats(type, 1)["cost"])
	if int(plot["tower"]) >= 0 or salvage < cost:
		sfx("fail", 1.1)
		return false
	salvage -= cost
	plot["tower"] = towers.size()
	towers.append({"plot": plot_idx, "type": type, "lvl": 1, "cd": 0.15,
		"angle": PI, "invested": cost, "recoil": 0.0})
	sel_plot = plot_idx
	preview_type = ""
	build_type = ""
	sfx("success", 1.0)
	burst(plot["p"], accent(), 16, 220.0)
	floaters.append({"p": (plot["p"] as Vector2) + Vector2(0, -52),
		"text": str(lamp_stats(type, 1)["name"]) + "!", "t": 0.0, "col": accent()})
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
			if salvage >= cost:
				salvage -= cost
				sel_t["lvl"] = lvl + 1
				sel_t["invested"] = int(sel_t["invested"]) + cost
				sfx("levelup", 1.05)
				burst(plots[sel_plot]["p"], accent(), 22, 280.0)
				floaters.append({"p": (plots[sel_plot]["p"] as Vector2) + Vector2(0, -54),
					"text": "Level %d!" % (lvl + 1), "t": 0.0, "col": accent()})
			else:
				sfx("fail", 1.1)
		return
	if not sel_t.is_empty() and sell_rect().has_point(pos):
		var refund: int = int(round(float(int(sel_t["invested"])) * 0.7))
		salvage += refund
		var plot_idx: int = int(sel_t["plot"])
		burst(plots[plot_idx]["p"], accent(), 16, 230.0)
		floaters.append({"p": (plots[plot_idx]["p"] as Vector2) + Vector2(0, -50),
			"text": "+%d salvage" % refund, "t": 0.0, "col": accent()})
		towers.remove_at(int(plots[plot_idx]["tower"]))
		plots[plot_idx]["tower"] = -1
		for i in towers.size():
			plots[int(towers[i]["plot"])]["tower"] = i
		sel_plot = plot_idx
		sfx("collect", 0.9)
		return
	for i in LAMP_TYPES.size():
		if card_rect(i).has_point(pos):
			var type: String = LAMP_TYPES[i]
			if sel_plot >= 0 and int(plots[sel_plot]["tower"]) < 0:
				if preview_type == type:
					build_lamp(sel_plot, type)
				else:
					preview_type = type
					sfx("tap")
			else:
				build_type = "" if build_type == type else type
				sel_plot = -1
				preview_type = ""
				sfx("tap")
			return
	# plots on the sea
	var best: int = -1
	var best_d: float = 1e9
	for i in plots.size():
		var centre: Vector2 = plots[i]["p"]
		var d: float = pos.distance_to(centre)
		if d < best_d:
			best_d = d
			best = i
	if best >= 0 and best_d <= 58.0:
		if int(plots[best]["tower"]) >= 0:
			sel_plot = best
			preview_type = ""
			build_type = ""
			sfx("tap")
		elif build_type != "":
			build_lamp(best, build_type)
		else:
			sel_plot = best
			preview_type = ""
			sfx("tap")
		return
	# anywhere else on the sea: aim the beam
	if pos.x < panel_x():
		aiming = true
		beam_target = (pos - lamp_pos()).angle()
		sel_plot = -1
		preview_type = ""
		build_type = ""

func drag(pos: Vector2, _rel: Vector2) -> void:
	if pos.x < panel_x() + 30.0:
		aiming = true
		beam_target = (pos - lamp_pos()).angle()

func release(_pos: Vector2) -> void:
	aiming = false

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

func angle_diff(a: float, b: float) -> float:
	var d: float = fmod(a - b + PI, TAU)
	if d < 0.0:
		d += TAU
	return d - PI

func step_sim(dt: float) -> void:
	t_run += dt
	# spawning
	if wave_active and not spawn_queue.is_empty():
		spawn_t -= dt
		if spawn_t <= 0.0 and foes.size() < 48:
			spawn_t = maxf(0.38, 0.62 - float(wave) * 0.02)
			spawn_foe(str(spawn_queue.pop_front()))
	# foes drift for the rock
	var i: int = foes.size() - 1
	while i >= 0:
		var foe: Dictionary = foes[i]
		if not bool(foe["alive"]):
			foes.remove_at(i)
			i -= 1
			continue
		foe["flash"] = maxf(0.0, float(foe["flash"]) - dt)
		foe["slow_t"] = maxf(0.0, float(foe["slow_t"]) - dt)
		var sf: float = float(foe["slow_f"]) if float(foe["slow_t"]) > 0.0 else 1.0
		var p: Vector2 = foe["p"]
		var to_rock: Vector2 = rock_pos() - p
		var dir: Vector2 = to_rock.normalized()
		var wob: float = sin(t_run * 1.7 + float(foe["seed"])) * 0.35
		if str(foe["kind"]) == "gull":
			wob = sin(t_run * 5.2 + float(foe["seed"])) * 0.85
		dir = dir.rotated(wob * 0.35)
		p += dir * float(foe["speed"]) * sf * dt
		p.y = clampf(p.y, 128.0, H() - 44.0)
		foe["p"] = p
		if to_rock.length() < 88.0 + float(foe["r"]) * 0.4:
			foe["alive"] = false
			oil -= int(foe["steal"])
			burst(p, Color(0.75, 0.85, 1.0), 26, 320.0)
			popup(p + Vector2(-40, -70), "-%d OIL" % int(foe["steal"]), Color(1.0, 0.55, 0.5))
			sfx("fail", 0.9)
			do_shake(8.0)
			buzz(60)
			foes.remove_at(i)
			if oil <= 0:
				finished = true
				_round_finish()
				game_over(false, "The lamp went dark on wave %d. Foes stopped: %d." % [wave, kills])
				return
		i -= 1
	# ---- the great beam: rotate toward the keeper's aim
	var diff: float = angle_diff(beam_target, beam_angle)
	var max_step: float = 2.6 * dt
	var step: float = clampf(diff, -max_step, max_step)
	beam_angle += step
	beam_angvel = step / maxf(dt, 0.001)
	overheated_t = maxf(0.0, overheated_t - dt)
	beam_hits = 0
	if overheated_t <= 0.0:
		for foe_v in foes:
			var foe2: Dictionary = foe_v
			if not bool(foe2["alive"]):
				continue
			var fp: Vector2 = foe2["p"]
			var rel: Vector2 = fp - lamp_pos()
			var dist: float = rel.length()
			if dist > BEAM_RANGE or dist < 36.0:
				continue
			if absf(angle_diff(rel.angle(), beam_angle)) <= BEAM_HALF:
				beam_hits += 1
				foe2["slow_t"] = maxf(float(foe2["slow_t"]), 0.25)
				foe2["slow_f"] = minf(float(foe2["slow_f"]), 0.45) \
					if float(foe2["slow_t"]) > 0.25 else 0.45
				var falloff: float = clampf(1.18 - dist / 1500.0, 0.55, 1.18)
				damage_foe(foe2, BEAM_DPS * falloff * dt, "beam")
	# heat: scorching heats the lamp; sweeping through empty sea cools it
	var sweep: float = clampf(absf(beam_angvel) / 2.0, 0.0, 1.0)
	if overheated_t > 0.0:
		heat = maxf(30.0, heat - 34.0 * dt)
	elif beam_hits > 0:
		heat += dt * (13.5 - sweep * 9.0)
	else:
		heat -= dt * (11.0 + sweep * 22.0)
	heat = clampf(heat, 0.0, 100.0)
	if heat >= 100.0 and overheated_t <= 0.0:
		overheated_t = 2.4
		popup(lamp_pos() + Vector2(-90, -86), "OVERHEATED!", Color(1.0, 0.55, 0.45))
		sfx("fail", 0.8)
		do_shake(6.0)
		buzz(70)
		burst(lamp_pos(), Color(1.0, 0.6, 0.4), 22, 280.0)
	# ---- side lamps
	for t_v in towers:
		var tower: Dictionary = t_v
		var plot: Dictionary = plots[int(tower["plot"])]
		var centre: Vector2 = plot["p"]
		var type: String = str(tower["type"])
		var st: Dictionary = lamp_stats(type, int(tower["lvl"]))
		tower["cd"] = float(tower["cd"]) - dt
		tower["recoil"] = maxf(0.0, float(tower["recoil"]) - dt * 5.0)
		if type == "bell":
			if float(tower["cd"]) <= 0.0:
				var any_in: bool = false
				for foe_v in foes:
					var foe3: Dictionary = foe_v
					if bool(foe3["alive"]) and centre.distance_to(foe3["p"]) <= float(st["range"]):
						any_in = true
						break
				if any_in:
					tower["cd"] = float(st["rate"])
					tower["recoil"] = 1.0
					rings.append({"p": centre, "r": 18.0, "maxr": float(st["range"]),
						"t": 0.0, "col": accent2()})
					sfx("pop", 0.62)
					var slow_f: float = 0.52 - float(int(tower["lvl"]) - 1) * 0.07
					for foe_v in foes:
						var foe4: Dictionary = foe_v
						if bool(foe4["alive"]) and centre.distance_to(foe4["p"]) <= float(st["range"]):
							foe4["slow_t"] = maxf(float(foe4["slow_t"]), 1.6)
							foe4["slow_f"] = slow_f
							damage_foe(foe4, float(st["dmg"]), "bell")
				else:
					tower["cd"] = 0.12
			continue
		var target: Dictionary = acquire_target(centre, float(st["range"]))
		if not target.is_empty():
			var tp: Vector2 = target["p"]
			tower["angle"] = (tp - centre).angle()
			if float(tower["cd"]) <= 0.0 and projectiles.size() < 110:
				tower["cd"] = float(st["rate"])
				tower["recoil"] = 1.0
				projectiles.append({"p": centre + Vector2(0, -34), "aim": tp,
					"target": target, "kind": type, "dmg": float(st["dmg"]),
					"splash": float(st["splash"]), "speed": float(st["proj_speed"]),
					"t": 0.0, "from": centre + Vector2(0, -34)})
				sfx("shoot", rng.randf_range(0.95, 1.2) if type == "steady" else 0.72)
	# projectiles
	i = projectiles.size() - 1
	while i >= 0:
		var proj: Dictionary = projectiles[i]
		var target2: Dictionary = proj["target"]
		if bool(target2.get("alive", false)):
			proj["aim"] = target2["p"]
		var p2: Vector2 = proj["p"]
		var aim: Vector2 = proj["aim"]
		var d2: float = p2.distance_to(aim)
		var step_len: float = float(proj["speed"]) * dt
		proj["t"] = float(proj["t"]) + dt
		if d2 <= step_len + 9.0 or float(proj["t"]) > 2.4:
			hit_projectile(proj, aim)
			projectiles.remove_at(i)
		else:
			proj["p"] = p2 + (aim - p2).normalized() * step_len
		i -= 1
	# rings + floaters
	i = rings.size() - 1
	while i >= 0:
		rings[i]["t"] = float(rings[i]["t"]) + dt
		rings[i]["r"] = lerpf(18.0, float(rings[i]["maxr"]),
			clampf(float(rings[i]["t"]) / 0.55, 0.0, 1.0))
		if float(rings[i]["t"]) > 0.6:
			rings.remove_at(i)
		i -= 1
	i = floaters.size() - 1
	while i >= 0:
		floaters[i]["t"] = float(floaters[i]["t"]) + dt
		var fp2: Vector2 = floaters[i]["p"]
		floaters[i]["p"] = fp2 + Vector2(0, -36.0) * dt
		if float(floaters[i]["t"]) > 1.15:
			floaters.remove_at(i)
		i -= 1
	# wave cleared?
	if wave_active and spawn_queue.is_empty() and foes.is_empty() and not finished:
		wave_active = false
		var bonus: int = 24 + wave * 5
		salvage += bonus
		add_score(60 + wave * 12)
		if wave >= waves_total:
			add_score(oil * 45)
			finished = true
			_round_finish()
			game_over(true, "Dawn breaks! %d oil left, %d foes stopped." % [oil, kills])
		else:
			banner_text = "Wave %d cleared!  +%d salvage" % [wave, bonus]
			banner_t = 1.9
			sfx("success", 1.1)
			_round_save()

func acquire_target(centre: Vector2, range_px: float) -> Dictionary:
	var best: Dictionary = {}
	var best_d: float = 1e9
	for foe_v in foes:
		var foe: Dictionary = foe_v
		if not bool(foe["alive"]):
			continue
		var p: Vector2 = foe["p"]
		if centre.distance_to(p) > range_px:
			continue
		var d_rock: float = p.distance_to(rock_pos())
		if d_rock < best_d:
			best_d = d_rock
			best = foe
	return best

func hit_projectile(proj: Dictionary, at: Vector2) -> void:
	var kind: String = str(proj["kind"])
	if kind == "flare":
		burst(at, Color(1.0, 0.72, 0.35), 20, 300.0)
		rings.append({"p": at, "r": 14.0, "maxr": float(proj["splash"]),
			"t": 0.0, "col": Color(1.0, 0.72, 0.35)})
		sfx("pop", 0.78)
		for foe_v in foes:
			var foe: Dictionary = foe_v
			if bool(foe["alive"]) and at.distance_to(foe["p"]) <= float(proj["splash"]):
				damage_foe(foe, float(proj["dmg"]), kind)
	else:
		var target: Dictionary = proj["target"]
		if bool(target.get("alive", false)):
			damage_foe(target, float(proj["dmg"]), kind)
		burst(at, Color(1.0, 0.88, 0.5), 7, 180.0)

func damage_foe(foe: Dictionary, dmg: float, source: String) -> void:
	if not bool(foe["alive"]):
		return
	var eff: float = dmg
	# shadow boats shrug off lamp fire; the beam (and bell) still bite
	if str(foe["kind"]) == "boat" and (source == "steady" or source == "flare"):
		eff *= 0.45
	foe["hp"] = float(foe["hp"]) - eff
	foe["flash"] = 0.10
	if float(foe["hp"]) <= 0.0:
		foe["alive"] = false
		kills += 1
		salvage += int(foe["reward"])
		add_score(int(foe["score"]))
		var p: Vector2 = foe["p"]
		if str(foe["kind"]) == "leviathan":
			burst(p, accent(), 48, 430.0)
			popup(p + Vector2(0, -76), "LEVIATHAN DOWN! +%d" % int(foe["reward"]), accent())
			sfx("levelup", 0.9)
			do_shake(9.0)
		else:
			burst(p, Color(0.80, 0.90, 1.0), 13, 240.0)
			floaters.append({"p": p + Vector2(0, -34),
				"text": "+%d" % int(foe["reward"]), "t": 0.0, "col": accent()})
			if rng.randf() < 0.30:
				sfx("pop", rng.randf_range(1.0, 1.35))

func hud_text() -> String:
	return "Wave %d/%d Oil %d" % [maxi(wave, 1), waves_total, maxi(oil, 0)]

# ---------------------------------------------------------------- drawing
func dtext_left(c: Control, text: String, pos: Vector2, fsize: int, color: Color) -> void:
	var tw: float = font_bold.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize).x
	dtext(c, text, pos + Vector2(tw * 0.5, 0), fsize, color)

func ellipse_pts(centre: Vector2, rx: float, ry: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in 24:
		var a: float = float(i) / 24.0 * TAU
		pts.append(centre + Vector2(cos(a) * rx, sin(a) * ry))
	return pts

func draw_beam(c: Control) -> void:
	var o: Vector2 = lamp_pos()
	if overheated_t > 0.0:
		# sputtering stub while the lamp cools
		if int(t_run * 9.0) % 3 != 0:
			var dir := Vector2(cos(beam_angle), sin(beam_angle))
			c.draw_line(o, o + dir * 90.0, Color(1.0, 0.6, 0.4, 0.35), 7.0, true)
		return
	var heat_f: float = heat / 100.0
	var base_col := Color(1.0, 0.93, 0.62).lerp(Color(1.0, 0.62, 0.38), heat_f)
	for layer in 3:
		var half: float = BEAM_HALF * (1.0 - float(layer) * 0.30)
		var alpha: float = 0.13 + float(layer) * 0.10
		if beam_hits > 0:
			alpha += 0.05
		var pts := PackedVector2Array([o])
		for k in 13:
			var a: float = beam_angle - half + (2.0 * half) * float(k) / 12.0
			pts.append(o + Vector2(cos(a), sin(a)) * BEAM_RANGE)
		var col: Color = base_col
		col.a = alpha
		c.draw_polygon(pts, PackedColorArray([col]))
	for sgn in [-1.0, 1.0]:
		var ea: float = beam_angle + sgn * BEAM_HALF
		c.draw_line(o, o + Vector2(cos(ea), sin(ea)) * BEAM_RANGE,
			Color(1.0, 0.95, 0.70, 0.35), 2.5, true)
	c.draw_circle(o, 30.0 + sin(t_run * 7.0) * 3.0, Color(1.0, 0.92, 0.60, 0.35))
	c.draw_circle(o, 15.0, Color(1.0, 0.98, 0.85))

func draw_lighthouse(c: Control) -> void:
	var base: Vector2 = rock_pos()
	# rocky islet
	c.draw_polygon(PackedVector2Array([
		base + Vector2(-118, 92), base + Vector2(-78, 34), base + Vector2(-40, 58),
		base + Vector2(6, 30), base + Vector2(58, 52), base + Vector2(104, 88),
		base + Vector2(70, 118), base + Vector2(-70, 118)]),
		PackedColorArray([Color(0.23, 0.27, 0.36)]))
	c.draw_polygon(PackedVector2Array([
		base + Vector2(-78, 34), base + Vector2(-40, 58), base + Vector2(6, 30),
		base + Vector2(-16, 78), base + Vector2(-58, 76)]),
		PackedColorArray([Color(0.32, 0.38, 0.50)]))
	for k in 3:
		var wy: float = base.y + 112.0 + float(k) * 16.0
		var pts := PackedVector2Array()
		for s in 17:
			var t: float = float(s) / 16.0
			pts.append(Vector2(base.x - 150.0 + t * 300.0,
				wy + sin(t * PI * 4.0 + t_run * 2.4 + float(k)) * 4.0))
		c.draw_polyline(pts, Color(0.75, 0.90, 1.0, 0.55 - float(k) * 0.14), 4.0, true)
	# striped tower
	var top_y: float = lamp_pos().y + 26.0
	var bot_y: float = base.y + 52.0
	for i in 5:
		var t0: float = float(i) / 5.0
		var t1: float = float(i + 1) / 5.0
		var y0: float = lerpf(bot_y, top_y, t0)
		var y1: float = lerpf(bot_y, top_y, t1)
		var w0: float = lerpf(46.0, 30.0, t0)
		var w1: float = lerpf(46.0, 30.0, t1)
		c.draw_polygon(PackedVector2Array([
			Vector2(base.x - w0, y0), Vector2(base.x + w0, y0),
			Vector2(base.x + w1, y1), Vector2(base.x - w1, y1)]),
			PackedColorArray([Color(0.90, 0.26, 0.28) if i % 2 == 0 else Color(0.96, 0.95, 0.92)]))
	# keeper's window + door
	rrect(c, Rect2(base + Vector2(-10, -6), Vector2(20, 28)), 8, Color(1.0, 0.85, 0.45))
	rrect(c, Rect2(base + Vector2(-13, 18), Vector2(26, 36)), 10, Color(0.30, 0.20, 0.14))
	# gallery + lamp room + roof
	rrect(c, Rect2(lamp_pos() + Vector2(-40, 14), Vector2(80, 13)), 5, Color(0.18, 0.20, 0.30))
	rrect(c, Rect2(lamp_pos() + Vector2(-26, -24), Vector2(52, 40)), 6,
		Color(1.0, 0.87, 0.43) if overheated_t <= 0.0 else Color(0.55, 0.42, 0.34),
		Color.WHITE, 3)
	c.draw_polygon(PackedVector2Array([lamp_pos() + Vector2(-36, -24),
		lamp_pos() + Vector2(36, -24), lamp_pos() + Vector2(0, -56)]),
		PackedColorArray([Color(0.16, 0.18, 0.30)]))
	# heat arc around the lamp room
	var heat_col: Color = Color(0.45, 0.95, 0.65).lerp(Color(1.0, 0.35, 0.30), heat / 100.0)
	c.draw_arc(lamp_pos(), 52.0, -PI * 0.75, -PI * 0.75 + TAU * 0.75, 36,
		Color(1, 1, 1, 0.22), 7.0, true)
	if heat > 1.0:
		c.draw_arc(lamp_pos(), 52.0, -PI * 0.75,
			-PI * 0.75 + TAU * 0.75 * heat / 100.0, 36, heat_col, 7.0, true)

func draw_lamp(c: Control, centre: Vector2, type: String, lvl: int,
		angle: float, recoil: float, alpha: float) -> void:
	var a: float = alpha
	# buoy / rock base
	c.draw_polygon(ellipse_pts(centre + Vector2(0, 26), 42.0, 13.0),
		PackedColorArray([Color(0.25, 0.30, 0.40, a)]))
	c.draw_polygon(ellipse_pts(centre + Vector2(0, 20), 34.0, 11.0),
		PackedColorArray([Color(0.36, 0.43, 0.56, a)]))
	if type == "steady":
		c.draw_line(centre + Vector2(0, 22), centre + Vector2(0, -18),
			Color(0.30, 0.24, 0.18, a), 9.0, true)
		var head: Vector2 = centre + Vector2(0, -30) + Vector2(cos(angle), sin(angle)) * -recoil * 5.0
		c.draw_circle(head, 21.0, Color(1.0, 0.85, 0.45, 0.35 * a))
		rrect(c, Rect2(head - Vector2(15, 17), Vector2(30, 34)), 8,
			Color(1.0, 0.82, 0.40, a), Color(0.45, 0.32, 0.14, a), 3)
		c.draw_circle(head, 8.0, Color(1.0, 0.97, 0.85, a))
		c.draw_polygon(PackedVector2Array([head + Vector2(-19, -17),
			head + Vector2(19, -17), head + Vector2(0, -32)]),
			PackedColorArray([Color(0.85, 0.30, 0.28, a)]))
	elif type == "flare":
		rrect(c, Rect2(centre + Vector2(-24, -6), Vector2(48, 30)), 8,
			Color(0.42, 0.34, 0.26, a), Color(0.25, 0.19, 0.13, a), 3)
		var dir := Vector2(cos(angle), sin(angle))
		var muzzle: Vector2 = centre + Vector2(0, -14) + dir * 42.0
		c.draw_line(centre + Vector2(0, -8), muzzle, Color(0.22, 0.22, 0.28, a), 15.0, true)
		c.draw_circle(muzzle, 10.0, Color(0.16, 0.16, 0.22, a))
		c.draw_circle(centre + Vector2(-16, 18), 8.0, Color(0.25, 0.20, 0.16, a))
		c.draw_circle(centre + Vector2(16, 18), 8.0, Color(0.25, 0.20, 0.16, a))
		if recoil > 0.6:
			c.draw_circle(muzzle + dir * 16.0, 13.0, Color(1.0, 0.75, 0.40, 0.8 * a))
	else:  # bell buoy
		c.draw_polygon(PackedVector2Array([centre + Vector2(-27, 24),
			centre + Vector2(27, 24), centre + Vector2(17, 8), centre + Vector2(-17, 8)]),
			PackedColorArray([Color(0.85, 0.32, 0.30, a)]))
		c.draw_line(centre + Vector2(-27, 24), centre + Vector2(27, 24),
			Color(0.96, 0.95, 0.92, a), 5.0, true)
		c.draw_line(centre + Vector2(-16, 4), centre + Vector2(0, -30),
			Color(0.35, 0.28, 0.20, a), 7.0, true)
		c.draw_line(centre + Vector2(16, 4), centre + Vector2(0, -30),
			Color(0.35, 0.28, 0.20, a), 7.0, true)
		var swing: float = sin(t_run * 2.6 + centre.x) * 0.16 + recoil * 0.3
		var bell_c: Vector2 = centre + Vector2(sin(swing) * 30.0, -30.0 + cos(swing) * 30.0)
		c.draw_polygon(PackedVector2Array([bell_c + Vector2(-18, 13),
			bell_c + Vector2(18, 13), bell_c + Vector2(10, -13), bell_c + Vector2(-10, -13)]),
			PackedColorArray([Color(0.95, 0.78, 0.35, a)]))
		c.draw_line(bell_c + Vector2(-18, 13), bell_c + Vector2(18, 13),
			Color(0.70, 0.52, 0.18, a), 5.0, true)
		c.draw_circle(bell_c + Vector2(0, 15), 6.0, Color(0.70, 0.52, 0.18, a))
	# level pips
	for i in lvl:
		c.draw_circle(centre + Vector2(-14.0 + float(i) * 14.0, 44.0), 5.5,
			Color(1.0, 0.85, 0.40, a))

func draw_foe(c: Control, foe: Dictionary) -> void:
	var p: Vector2 = foe["p"]
	var kind: String = str(foe["kind"])
	var flash: bool = float(foe["flash"]) > 0.0
	var seed_v: float = float(foe["seed"])
	if kind == "wraith":
		var body := Color(0.82, 0.90, 1.0, 0.88) if not flash else Color(1, 1, 1)
		var pts := PackedVector2Array()
		for k in 13:
			var t: float = float(k) / 12.0
			var ang: float = PI + t * PI
			pts.append(p + Vector2(cos(ang) * 23.0, sin(ang) * 27.0 - 4.0))
		for k in 5:
			var t2: float = float(k) / 4.0
			pts.append(p + Vector2(23.0 - t2 * 46.0,
				22.0 + sin(t_run * 6.0 + seed_v + t2 * 9.0) * 6.0))
		c.draw_polygon(pts, PackedColorArray([body]))
		c.draw_circle(p + Vector2(6, -12), 5.0, Color(0.10, 0.16, 0.30))
		c.draw_circle(p + Vector2(16, -12), 5.0, Color(0.10, 0.16, 0.30))
		c.draw_arc(p + Vector2(11, 0), 6.0, 0.15 * PI, 0.85 * PI, 12,
			Color(0.10, 0.16, 0.30), 3.5, true)
	elif kind == "gull":
		var flap: float = sin(t_run * 13.0 + seed_v) * 15.0
		var body2 := Color(0.94, 0.96, 1.0) if not flash else Color(1.0, 0.85, 0.6)
		c.draw_polygon(PackedVector2Array([p + Vector2(-6, 0),
			p + Vector2(-34, -12 - flap), p + Vector2(-12, 8)]),
			PackedColorArray([body2.darkened(0.12)]))
		c.draw_polygon(PackedVector2Array([p + Vector2(2, -2),
			p + Vector2(-16, -26 - flap), p + Vector2(10, 4)]),
			PackedColorArray([body2]))
		c.draw_polygon(ellipse_pts(p, 24.0, 12.0), PackedColorArray([body2]))
		c.draw_circle(p + Vector2(20, -6), 10.0, body2)
		c.draw_polygon(PackedVector2Array([p + Vector2(28, -8), p + Vector2(44, -3),
			p + Vector2(28, 0)]), PackedColorArray([Color(1.0, 0.62, 0.25)]))
		c.draw_circle(p + Vector2(23, -8), 3.0, Color(0.10, 0.12, 0.18))
	elif kind == "boat":
		var hull := Color(0.13, 0.15, 0.24) if not flash else Color(0.45, 0.42, 0.55)
		c.draw_polygon(PackedVector2Array([p + Vector2(-40, 8), p + Vector2(42, 8),
			p + Vector2(28, 30), p + Vector2(-26, 30)]), PackedColorArray([hull]))
		c.draw_line(p + Vector2(-40, 8), p + Vector2(42, 8), Color(0.55, 0.30, 0.28), 5.0, true)
		c.draw_line(p + Vector2(0, 8), p + Vector2(0, -52), Color(0.35, 0.26, 0.18), 6.0, true)
		c.draw_polygon(PackedVector2Array([p + Vector2(4, -50), p + Vector2(4, 2),
			p + Vector2(36, 2)]), PackedColorArray([Color(0.62, 0.66, 0.78, 0.92)]))
		c.draw_polygon(PackedVector2Array([p + Vector2(-4, -40), p + Vector2(-4, 2),
			p + Vector2(-28, 2)]), PackedColorArray([Color(0.45, 0.50, 0.66, 0.92)]))
		c.draw_circle(p + Vector2(34, -2), 7.0, Color(1.0, 0.80, 0.42))
		c.draw_circle(p + Vector2(34, -2), 13.0, Color(1.0, 0.80, 0.42, 0.30))
	else:  # leviathan
		var body3 := Color(0.55, 0.68, 0.92, 0.85) if not flash else Color(0.9, 0.95, 1.0)
		c.draw_polygon(ellipse_pts(p, 74.0, 40.0), PackedColorArray([body3]))
		c.draw_polygon(PackedVector2Array([p + Vector2(-66, 0), p + Vector2(-104, -34),
			p + Vector2(-96, 30)]), PackedColorArray([body3.darkened(0.15)]))
		for k in 4:
			var fx: float = -34.0 + float(k) * 26.0
			c.draw_polygon(PackedVector2Array([p + Vector2(fx, -34),
				p + Vector2(fx + 14, -58), p + Vector2(fx + 24, -30)]),
				PackedColorArray([body3.darkened(0.25)]))
		c.draw_circle(p + Vector2(46, -12), 8.0, Color(1.0, 0.92, 0.55))
		c.draw_circle(p + Vector2(48, -12), 4.0, Color(0.08, 0.10, 0.20))
		c.draw_arc(p + Vector2(52, 12), 16.0, -0.1 * PI, 0.55 * PI, 14,
			Color(0.10, 0.16, 0.32), 4.5, true)
	# slow tint + hp bar
	if float(foe["slow_t"]) > 0.0:
		c.draw_arc(p, float(foe["r"]) + 9.0, 0, TAU, 28, Color(0.44, 0.89, 0.76, 0.65), 3.5, true)
	var hp_f: float = clampf(float(foe["hp"]) / float(foe["maxhp"]), 0.0, 1.0)
	if hp_f < 0.999:
		var bw: float = maxf(46.0, float(foe["r"]) * 1.7)
		var bp: Vector2 = p + Vector2(-bw * 0.5, -float(foe["r"]) - 26.0)
		rrect(c, Rect2(bp, Vector2(bw, 9)), 4, Color(0, 0, 0, 0.55))
		rrect(c, Rect2(bp, Vector2(bw * hp_f, 9)), 4,
			Color(0.45, 0.95, 0.60) if hp_f > 0.4 else Color(1.0, 0.45, 0.40))

func draw_range_preview(c: Control) -> void:
	var type: String = ""
	var centre := Vector2.ZERO
	if build_type != "":
		type = build_type
		centre = Vector2(-999, -999)
	elif sel_plot >= 0 and preview_type != "":
		type = preview_type
		centre = plots[sel_plot]["p"]
	elif sel_plot >= 0 and int(plots[sel_plot]["tower"]) >= 0:
		var t: Dictionary = towers[int(plots[sel_plot]["tower"])]
		type = str(t["type"])
		centre = plots[sel_plot]["p"]
		var st: Dictionary = lamp_stats(type, int(t["lvl"]))
		c.draw_arc(centre, float(st["range"]), 0, TAU, 56, Color(1, 1, 1, 0.45), 3.0, true)
		c.draw_circle(centre, float(st["range"]), Color(1, 1, 1, 0.06))
		return
	if type == "":
		return
	var st2: Dictionary = lamp_stats(type, 1)
	if centre.x > -100.0:
		c.draw_arc(centre, float(st2["range"]), 0, TAU, 56, Color(1.0, 0.85, 0.40, 0.7), 3.5, true)
		c.draw_circle(centre, float(st2["range"]), Color(1.0, 0.85, 0.40, 0.07))

func draw_game(c: Control) -> void:
	# moon
	var moon := Vector2(120.0, 150.0)
	c.draw_circle(moon, 52.0, Color(0.95, 0.97, 1.0, 0.16))
	c.draw_circle(moon, 34.0, Color(0.95, 0.97, 1.0, 0.92))
	c.draw_circle(moon + Vector2(-10, -6), 7.0, Color(0.82, 0.86, 0.94))
	c.draw_circle(moon + Vector2(12, 10), 5.0, Color(0.82, 0.86, 0.94))
	# sea wave lines
	for row in 9:
		var yy: float = 150.0 + float(row) * 66.0
		var pts := PackedVector2Array()
		for k in 25:
			var t: float = float(k) / 24.0
			pts.append(Vector2(t * panel_x(),
				yy + sin(t * PI * 7.0 + t_run * 1.6 + float(row) * 1.7) * 5.0))
		c.draw_polyline(pts, Color(0.65, 0.85, 1.0, 0.13), 3.5, true)
	# faint approach lanes
	for lane_y in [168.0, 282.0, 402.0, 522.0, 622.0]:
		var a := Vector2(6.0, lane_y)
		var b: Vector2 = rock_pos()
		for s in 16:
			var p: Vector2 = a.lerp(b, float(s) / 15.0)
			c.draw_circle(p, 3.0, Color(1, 1, 1, 0.10))
	# drifting fog banks
	for i in 6:
		var fx: float = fmod(hash01(float(i) * 41.0) * 1200.0 + t_run * (14.0 + float(i) * 3.0),
			panel_x() + 360.0) - 180.0
		var fy: float = 180.0 + hash01(float(i) * 67.0) * 470.0
		var fog := Color(0.85, 0.92, 1.0, 0.10)
		c.draw_polygon(ellipse_pts(Vector2(fx, fy), 130.0, 30.0), PackedColorArray([fog]))
		c.draw_polygon(ellipse_pts(Vector2(fx + 70.0, fy + 12.0), 90.0, 24.0), PackedColorArray([fog]))
	draw_range_preview(c)
	# plots
	for i in plots.size():
		var plot: Dictionary = plots[i]
		var centre: Vector2 = plot["p"]
		if int(plot["tower"]) < 0:
			var inviting: bool = build_type != "" or (sel_plot == i and preview_type != "")
			var ring_col := Color(1.0, 0.85, 0.40, 0.9) if inviting else Color(1, 1, 1, 0.35)
			for k in 12:
				var a0: float = float(k) / 12.0 * TAU + t_run * 0.5
				c.draw_arc(centre, 40.0, a0, a0 + 0.32, 6, ring_col, 3.5, true)
			c.draw_polygon(ellipse_pts(centre + Vector2(0, 18), 34.0, 11.0),
				PackedColorArray([Color(0.30, 0.36, 0.48)]))
			c.draw_circle(centre + Vector2(0, 4), 7.0, Color(1, 1, 1, 0.5))
		if sel_plot == i:
			c.draw_arc(centre, 52.0, 0, TAU, 36, Color(1.0, 0.85, 0.40), 4.0, true)
	# bell / flare rings under foes
	for ring_v in rings:
		var ring: Dictionary = ring_v
		var col: Color = ring["col"]
		col.a = 0.75 * (1.0 - clampf(float(ring["t"]) / 0.6, 0.0, 1.0))
		c.draw_arc(ring["p"], float(ring["r"]), 0, TAU, 44, col, 5.0, true)
	for t_v in towers:
		var tower: Dictionary = t_v
		draw_lamp(c, plots[int(tower["plot"])]["p"], str(tower["type"]),
			int(tower["lvl"]), float(tower["angle"]), float(tower["recoil"]), 1.0)
	for foe_v in foes:
		if bool(foe_v["alive"]):
			draw_foe(c, foe_v)
	# projectiles
	for proj_v in projectiles:
		var proj: Dictionary = proj_v
		var p: Vector2 = proj["p"]
		if str(proj["kind"]) == "flare":
			var from: Vector2 = proj["from"]
			var aim: Vector2 = proj["aim"]
			var total: float = maxf(from.distance_to(aim), 1.0)
			var prog: float = clampf(1.0 - p.distance_to(aim) / total, 0.0, 1.0)
			var lift: float = sin(prog * PI) * 74.0
			c.draw_circle(p + Vector2(0, -lift), 17.0, Color(1.0, 0.72, 0.35, 0.35))
			c.draw_circle(p + Vector2(0, -lift), 9.0, Color(1.0, 0.80, 0.42))
			c.draw_circle(p, 6.0, Color(0, 0, 0, 0.30))
		else:
			c.draw_circle(p, 13.0, Color(1.0, 0.88, 0.50, 0.35))
			c.draw_circle(p, 7.0, Color(1.0, 0.94, 0.70))
	# beam over the sea, lighthouse over the beam root
	draw_beam(c)
	draw_lighthouse(c)
	for fl_v in floaters:
		var fl: Dictionary = fl_v
		var col2: Color = fl["col"]
		col2.a = clampf(1.15 - float(fl["t"]), 0.0, 1.0)
		dtext(c, str(fl["text"]), fl["p"], 26, col2)
	if banner_t > 0.0:
		rrect(c, Rect2(panel_x() * 0.5 - 280.0, 104.0, 560.0, 62.0), 24, Color(0, 0, 0, 0.50))
		dtext(c, banner_text, Vector2(panel_x() * 0.5, 135.0), 31, accent())
	draw_panel(c)

func draw_panel(c: Control) -> void:
	var px: float = panel_x()
	var panel := Rect2(px, 104.0, 310.0, H() - 118.0)
	rrect(c, panel, 22, Color(0.08, 0.15, 0.26, 0.96), Color(1.0, 0.85, 0.40, 0.45), 3)
	var pills: Array = [
		["Salv %d" % salvage, Color(0.98, 0.82, 0.35)],
		["Oil %d" % maxi(oil, 0), Color(0.98, 0.62, 0.52)],
		["W %d/%d" % [maxi(wave, 1), waves_total], Color(0.55, 0.88, 0.78)],
	]
	for i in 3:
		var rect := Rect2(px + 12.0 + float(i) * 98.0, 112.0, 94.0, 40.0)
		rrect(c, rect, 14, pills[i][1], Color(0, 0, 0, 0.18), 2)
		dtext(c, str(pills[i][0]), rect.get_center(), 18, Color(0.16, 0.14, 0.10))
	# beam heat meter
	dtext_left(c, "Heat", Vector2(px + 16.0, 170.0), 22, Color(1, 1, 1, 0.95))
	var heat_rect := Rect2(px + 84.0, 158.0, 212.0, 24.0)
	rrect(c, heat_rect, 12, Color(0, 0, 0, 0.45))
	var heat_col: Color = Color(0.45, 0.95, 0.65).lerp(Color(1.0, 0.35, 0.30), heat / 100.0)
	if heat > 1.0:
		rrect(c, Rect2(heat_rect.position, Vector2(heat_rect.size.x * heat / 100.0, 24.0)),
			12, heat_col)
	if overheated_t > 0.0:
		dtext(c, "OVERHEATED", heat_rect.get_center(), 19, Color.WHITE)
	# info lines
	var info1: String = "Drag the sea to aim the beam."
	var info2: String = "Tap a card, then a spot, to build."
	var sel_t: Dictionary = selected_tower()
	if build_type != "":
		info1 = "%s chosen." % str(lamp_stats(build_type, 1)["name"])
		info2 = "Now tap a rock or buoy spot."
	elif not sel_t.is_empty():
		var st: Dictionary = lamp_stats(str(sel_t["type"]), int(sel_t["lvl"]))
		info1 = "%s  Level %d" % [str(st["name"]), int(sel_t["lvl"])]
		info2 = "Dmg %d  Range %d" % [int(round(float(st["dmg"]))),
			int(round(float(st["range"])))]
	elif sel_plot >= 0:
		if preview_type != "":
			info1 = "%s — range shown." % str(lamp_stats(preview_type, 1)["name"])
			info2 = "Tap its card again to build."
		else:
			info1 = "Spot selected."
			info2 = "Tap a lamp card to preview."
	dtext(c, info1, Vector2(px + 155.0, 198.0), 21, Color.WHITE)
	dtext(c, info2, Vector2(px + 155.0, 222.0), 18, Color(1, 1, 1, 0.88))
	# lamp cards
	for i in LAMP_TYPES.size():
		var type: String = LAMP_TYPES[i]
		var st2: Dictionary = lamp_stats(type, 1)
		var rect2: Rect2 = card_rect(i)
		var afford: bool = salvage >= int(st2["cost"])
		var chosen: bool = preview_type == type or build_type == type
		var card_col := Color(0.13, 0.24, 0.38) if afford else Color(0.16, 0.20, 0.28)
		if chosen:
			card_col = Color(0.30, 0.34, 0.30)
		rrect(c, rect2, 16, card_col,
			Color(1.0, 0.85, 0.40) if chosen else Color(1, 1, 1, 0.28),
			5 if chosen else 3)
		draw_lamp(c, rect2.position + Vector2(52, 52), type, 1, PI,
			0.0, 1.0 if afford else 0.45)
		var text_col: Color = Color.WHITE if afford else Color(1, 1, 1, 0.5)
		dtext_left(c, str(st2["name"]), rect2.position + Vector2(92, 22), 22, text_col)
		dtext_left(c, str(st2["role"]), rect2.position + Vector2(96, 46), 17,
			Color(1, 1, 1, 0.88) if afford else text_col)
		dtext_left(c, "Dmg %d  Rng %d" % [int(round(float(st2["dmg"]))),
			int(round(float(st2["range"])))], rect2.position + Vector2(96, 70), 17,
			Color(1, 1, 1, 0.88) if afford else text_col)
		var coin_p: Vector2 = rect2.position + Vector2(270, 24)
		c.draw_circle(coin_p, 18.0, Color(0.98, 0.82, 0.30) if afford
			else Color(0.55, 0.52, 0.46))
		c.draw_arc(coin_p, 18.0, 0, TAU, 24, Color(0.72, 0.54, 0.12), 3.0, true)
		dtext(c, str(int(st2["cost"])), coin_p, 20, Color(0.45, 0.33, 0.06))
	# upgrade / sell row
	if not sel_t.is_empty():
		var lvl: int = int(sel_t["lvl"])
		var up_rect: Rect2 = upgrade_rect()
		if lvl < 3:
			var cost: int = upgrade_cost(str(sel_t["type"]), lvl)
			var can: bool = salvage >= cost
			rrect(c, up_rect, 16, Color(0.22, 0.66, 0.38) if can
				else Color(0.40, 0.44, 0.48), Color(0, 0, 0, 0.20), 3)
			dtext(c, "Upgrade", up_rect.get_center() + Vector2(0, -17), 27, Color.WHITE)
			dtext(c, str(cost), up_rect.get_center() + Vector2(0, 17), 27, Color.WHITE)
		else:
			rrect(c, up_rect, 16, Color(0.40, 0.44, 0.48), Color(0, 0, 0, 0.20), 3)
			dtext(c, "MAX LEVEL", up_rect.get_center(), 26, Color.WHITE)
		var refund: int = int(round(float(int(sel_t["invested"])) * 0.7))
		rrect(c, sell_rect(), 16, Color(0.85, 0.50, 0.28), Color(0, 0, 0, 0.20), 3)
		dtext(c, "Sell", sell_rect().get_center() + Vector2(0, -17), 26, Color.WHITE)
		dtext(c, str(refund), sell_rect().get_center() + Vector2(0, 17), 26, Color.WHITE)
	else:
		dtext(c, "Foes left: %d" % (foes.size() + spawn_queue.size()),
			Vector2(px + 155.0, 558.0 + _panel_oy()), 25, Color(1, 1, 1, 0.92))
	# start wave + speed
	var s_rect: Rect2 = start_rect()
	if wave_active:
		rrect(c, s_rect, 18, Color(0.40, 0.44, 0.48), Color(0, 0, 0, 0.20), 3)
		dtext(c, "Wave %d..." % wave, s_rect.get_center(), 27, Color.WHITE)
	elif wave >= waves_total:
		rrect(c, s_rect, 18, Color(0.40, 0.44, 0.48), Color(0, 0, 0, 0.20), 3)
		dtext(c, "Done", s_rect.get_center(), 27, Color.WHITE)
	else:
		var pulse: float = 0.5 + 0.5 * sin(t_run * 4.5)
		rrect(c, s_rect, 18, Color(0.85, 0.34, 0.30).lightened(pulse * 0.14),
			Color(1, 1, 1, 0.65), 3)
		dtext(c, "Start Wave %d" % (wave + 1), s_rect.get_center(), 26, Color.WHITE)
	rrect(c, speed_rect(), 18, Color(0.28, 0.48, 0.85), Color(1, 1, 1, 0.55), 3)
	dtext(c, "%dx" % speed_mult, speed_rect().get_center(), 34, Color.WHITE)

# ---------------------------------------------------------------- bot
func bot_build(type: String) -> void:
	var plot_idx: int = best_plot(type)
	if plot_idx < 0:
		return
	press(plots[plot_idx]["p"])
	var card_i: int = LAMP_TYPES.find(type)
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
		bot_build("steady")
		return
	if i == 2:
		bot_build("bell")
		return
	if i == 3:
		bot_build("flare")
		return
	if i == 4:
		press(start_rect().get_center())
		return
	if i == 5:
		press(speed_rect().get_center())   # 2x so waves play out
		return
	# sweep the beam onto the foe closest to the rock; ease off when hot
	var target: Dictionary = {}
	var best_d: float = 1e9
	for foe_v in foes:
		var foe: Dictionary = foe_v
		if not bool(foe["alive"]):
			continue
		var d: float = (foe["p"] as Vector2).distance_to(rock_pos())
		# prefer boats: only the beam really hurts them
		if str(foe["kind"]) == "boat":
			d -= 260.0
		if d < best_d:
			best_d = d
			target = foe
	if not target.is_empty() and heat < 82.0:
		drag(target["p"], Vector2.ZERO)
	elif heat >= 82.0:
		# sweep away through empty sea to cool the lamp
		var cool_ang: float = beam_angle + 1.15
		drag(lamp_pos() + Vector2(cos(cool_ang), sin(cool_ang)) * 420.0, Vector2.ZERO)
	else:
		var sway: float = PI + sin(float(i) * 0.11) * 0.55
		drag(lamp_pos() + Vector2(cos(sway), sin(sway)) * 420.0, Vector2.ZERO)
	# spend salvage between sweeps
	if i >= 24 and i % 18 == 0:
		if towers.size() < 6 and salvage >= 80:
			bot_build("flare" if tower_count("flare") <= tower_count("steady") else "steady")
		elif towers.size() >= 4:
			var upgraded: bool = false
			for t in towers:
				var tower: Dictionary = t
				if int(tower["lvl"]) < 3 \
						and salvage >= upgrade_cost(str(tower["type"]), int(tower["lvl"])):
					press(plots[int(tower["plot"])]["p"])
					press(upgrade_rect().get_center())
					upgraded = true
					break
			if not upgraded and salvage >= 50 and towers.size() < 9:
				bot_build("steady")
		elif salvage >= 50:
			bot_build("steady")
		if not wave_active and wave < waves_total:
			press(start_rect().get_center())

# Menu motif (extracted verbatim from core draw_menu_art, "lighthousebeam" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	# moon + gull over a night sea
	c.draw_circle(center + Vector2(-86, -86), 30, Color(0.95, 0.97, 1.0, 0.16))
	c.draw_circle(center + Vector2(-86, -86), 20, Color(0.95, 0.97, 1.0, 0.92))
	var lb_flap: float = sin(time_alive * 9.0) * 8.0
	var lb_gp: Vector2 = center + Vector2(-18, -96)
	c.draw_polyline(PackedVector2Array([lb_gp + Vector2(-26, -lb_flap),
		lb_gp, lb_gp + Vector2(26, -lb_flap)]), Color(0.94, 0.96, 1.0), 5.0, true)
	c.draw_circle(lb_gp + Vector2(8, 2), 7, Color(0.94, 0.96, 1.0))
	# the great beam sweeping left, widening over the water
	var lb_lamp: Vector2 = center + Vector2(58, -62)
	var lb_sweep: float = sin(time_alive * 0.9) * 26.0
	for lb_layer in 3:
		var lb_spread: float = 44.0 - float(lb_layer) * 12.0
		c.draw_polygon(PackedVector2Array([lb_lamp,
			center + Vector2(-124, -34 + lb_sweep - lb_spread),
			center + Vector2(-124, -34 + lb_sweep + lb_spread)]),
			PackedColorArray([Color(1.0, 0.93, 0.62, 0.13 + float(lb_layer) * 0.10)]))
	c.draw_circle(lb_lamp, 26, Color(1.0, 0.92, 0.60, 0.35))
	# fog wraith caught in the beam
	var lb_wp: Vector2 = center + Vector2(-72, -30 + lb_sweep * 0.8)
	var lb_wpts := PackedVector2Array()
	for lb_k in 13:
		var lb_t: float = float(lb_k) / 12.0
		var lb_ang: float = PI + lb_t * PI
		lb_wpts.append(lb_wp + Vector2(cos(lb_ang) * 21.0, sin(lb_ang) * 25.0 - 4.0))
	for lb_k2 in 5:
		var lb_t2: float = float(lb_k2) / 4.0
		lb_wpts.append(lb_wp + Vector2(21.0 - lb_t2 * 42.0,
			20.0 + sin(time_alive * 6.0 + lb_t2 * 9.0) * 5.0))
	c.draw_polygon(lb_wpts, PackedColorArray([Color(0.82, 0.90, 1.0, 0.92)]))
	c.draw_circle(lb_wp + Vector2(5, -11), 4.5, Color(0.10, 0.16, 0.30))
	c.draw_circle(lb_wp + Vector2(14, -11), 4.5, Color(0.10, 0.16, 0.30))
	# striped tower on its rock (right of centre, one beam only)
	for lb_i in 5:
		var lb_t0: float = float(lb_i) / 5.0
		var lb_t1: float = float(lb_i + 1) / 5.0
		var lb_y0: float = lerpf(74.0, -36.0, lb_t0)
		var lb_y1: float = lerpf(74.0, -36.0, lb_t1)
		var lb_w0: float = lerpf(38.0, 25.0, lb_t0)
		var lb_w1: float = lerpf(38.0, 25.0, lb_t1)
		c.draw_polygon(PackedVector2Array([
			center + Vector2(58 - lb_w0, lb_y0), center + Vector2(58 + lb_w0, lb_y0),
			center + Vector2(58 + lb_w1, lb_y1), center + Vector2(58 - lb_w1, lb_y1)]),
			PackedColorArray([Color(0.90, 0.26, 0.28) if lb_i % 2 == 0
				else Color(0.96, 0.95, 0.92)]))
	rrect(c, Rect2(center + Vector2(50, 22), Vector2(16, 22)), 6, Color(1.0, 0.85, 0.45))
	rrect(c, Rect2(lb_lamp + Vector2(-32, 12), Vector2(64, 11)), 5, Color(0.18, 0.20, 0.30))
	rrect(c, Rect2(lb_lamp + Vector2(-21, -20), Vector2(42, 34)), 6,
		Color(1.0, 0.87, 0.43), Color.WHITE, 3)
	c.draw_polygon(PackedVector2Array([lb_lamp + Vector2(-30, -20),
		lb_lamp + Vector2(30, -20), lb_lamp + Vector2(0, -46)]),
		PackedColorArray([Color(0.16, 0.18, 0.30)]))
	c.draw_circle(lb_lamp, 11, Color(1.0, 0.98, 0.85))
	# heat arc around the lamp room
	c.draw_arc(lb_lamp, 42, -PI * 0.75, -PI * 0.75 + TAU * 0.75, 32,
		Color(1, 1, 1, 0.25), 6.0, true)
	c.draw_arc(lb_lamp, 42, -PI * 0.75,
		-PI * 0.75 + TAU * 0.75 * (0.45 + 0.25 * sin(time_alive * 1.4)), 32,
		Color(1.0, 0.62, 0.38), 6.0, true)
	c.draw_polygon(PackedVector2Array([center + Vector2(-6, 96),
		center + Vector2(24, 66), center + Vector2(62, 80),
		center + Vector2(102, 66), center + Vector2(124, 96),
		center + Vector2(96, 112), center + Vector2(20, 112)]),
		PackedColorArray([Color(0.23, 0.27, 0.36)]))
	# bell buoy + steady lamp on the water
	var lb_bell: Vector2 = center + Vector2(-88, 62 + sin(time_alive * 2.4) * 3.0)
	c.draw_polygon(PackedVector2Array([lb_bell + Vector2(-24, 20),
		lb_bell + Vector2(24, 20), lb_bell + Vector2(14, 2), lb_bell + Vector2(-14, 2)]),
		PackedColorArray([Color(0.85, 0.32, 0.30)]))
	c.draw_line(lb_bell + Vector2(-14, 4), lb_bell + Vector2(0, -26),
		Color(0.35, 0.28, 0.20), 6.0, true)
	c.draw_line(lb_bell + Vector2(14, 4), lb_bell + Vector2(0, -26),
		Color(0.35, 0.28, 0.20), 6.0, true)
	c.draw_polygon(PackedVector2Array([lb_bell + Vector2(-13, 2),
		lb_bell + Vector2(13, 2), lb_bell + Vector2(8, -20), lb_bell + Vector2(-8, -20)]),
		PackedColorArray([Color(0.95, 0.78, 0.35)]))
	c.draw_arc(lb_bell, 40 + sin(time_alive * 3.0) * 5.0, 0, TAU, 32,
		Color(accent2(), 0.55), 4.0, true)
	var lb_steady: Vector2 = center + Vector2(-18, 78)
	c.draw_line(lb_steady + Vector2(0, 20), lb_steady + Vector2(0, -14),
		Color(0.30, 0.24, 0.18), 8.0, true)
	c.draw_circle(lb_steady + Vector2(0, -24), 19, Color(1.0, 0.85, 0.45, 0.35))
	rrect(c, Rect2(lb_steady + Vector2(-13, -39), Vector2(26, 30)), 7,
		Color(1.0, 0.82, 0.40), Color(0.45, 0.32, 0.14), 3)
	c.draw_circle(lb_steady + Vector2(0, -24), 7, Color(1.0, 0.97, 0.85))
	# sea waves
	for lb_row in 2:
		var lb_pts := PackedVector2Array()
		for lb_s in 17:
			var lb_t3: float = float(lb_s) / 16.0
			lb_pts.append(center + Vector2(-122 + lb_t3 * 244.0,
				104.0 + float(lb_row) * 15.0
				+ sin(lb_t3 * PI * 4.0 + time_alive * 2.4 + float(lb_row)) * 3.5))
		c.draw_polyline(lb_pts, Color(0.75, 0.90, 1.0, 0.65 - float(lb_row) * 0.25), 4.0, true)
	c.draw_polygon(star_points(center + Vector2(104, -96), 17, 8),
		PackedColorArray([accent()]))
