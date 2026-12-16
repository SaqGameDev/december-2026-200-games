# Coral Reef Defense — landscape tower defense. Crown-of-thorns
# starfish drift in from the open sea toward the reef heart.
# The current is the twist: it changes direction every wave (and
# can swing mid-wave), pushing starfish up or down as they cross,
# bending urchin spikes in flight, and stretching anemone reach
# down-current. Read the current arrow, build anemone, urchin
# and pearl-clam towers on coral pads, upgrade them, hold the reef.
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
	var eco := _round_int(cf, "pearls", 0, 100000)
	var liv := _round_int(cf, "lives", 1, 99)
	var kil := _round_int(cf, "kills", 0, 100000)
	var leak := _round_int(cf, "leaks", 0, 100000)
	var cdir := _round_int(cf, "current_dir", -1, 1)
	var ndir := _round_int(cf, "next_dir", -1, 1)
	var cstr := _round_float(cf, "current_str", 0.0, 200.0)
	var ct := _round_float(cf, "current_t", 0.0, 120.0)
	var raw: Variant = cf.get_value("round", "towers", null)
	if lvl == -9999 or wv == -9999 or scr == -9999 or eco == -9999 \
			or liv == -9999 or kil == -9999 or leak == -9999 \
			or cdir == 0 or cdir == -9999 or ndir == 0 or ndir == -9999 \
			or cstr == -99999.0 or ct == -99999.0 \
			or not (raw is Array) or (raw as Array).size() > COLS * ROWS \
			or wv >= 7 + mini(lvl, 3):
		return {}
	var towers_s: Array = []
	var seen := {}
	for e_v in raw:
		if not (e_v is Array) or (e_v as Array).size() != 5:
			return {}
		var e: Array = e_v
		var col := _round_eint(e, 0, 0, COLS - 1)
		var row := _round_eint(e, 1, 0, ROWS - 1)
		var tlvl := _round_eint(e, 3, 1, 3)
		var inv := _round_eint(e, 4, 0, 100000)
		if col == -9999 or row == -9999 or tlvl == -9999 or inv == -9999 \
				or not (e[2] is String) or not TOWER_TYPES.has(e[2]) \
				or seen.has(col * 100 + row):
			return {}
		seen[col * 100 + row] = true
		towers_s.append([col, row, e[2], tlvl, inv])
	return {"level": lvl, "wave": wv, "score": scr, "pearls": eco,
		"lives": liv, "kills": kil, "leaks": leak, "current_dir": cdir,
		"next_dir": ndir, "current_str": cstr, "current_t": ct,
		"towers": towers_s}

func _round_save() -> void:
	if not _round_active or wave_active or finished:
		return
	if wave == 0 and score == 0 and towers.is_empty() \
			and pearls == 230 + level * 10 and lives == 14:
		return
	var towers_s: Array = []
	for t in towers:
		towers_s.append([int(t["col"]), int(t["row"]), str(t["type"]),
			int(t["lvl"]), int(t["invested"])])
	var cf := ConfigFile.new()
	cf.set_value("round", "v", 1)
	cf.set_value("round", "level", level)
	cf.set_value("round", "wave", wave)
	cf.set_value("round", "score", score)
	cf.set_value("round", "pearls", pearls)
	cf.set_value("round", "lives", lives)
	cf.set_value("round", "kills", kills)
	cf.set_value("round", "leaks", leaks)
	cf.set_value("round", "current_dir", current_dir)
	cf.set_value("round", "next_dir", next_dir)
	cf.set_value("round", "current_str", current_str)
	cf.set_value("round", "current_t", current_t)
	cf.set_value("round", "towers", towers_s)
	cf.save("user://round.cfg")

func _round_apply(sv: Dictionary) -> void:
	wave = int(sv["wave"])
	score = int(sv["score"])
	pearls = int(sv["pearls"])
	lives = int(sv["lives"])
	kills = int(sv["kills"])
	leaks = int(sv["leaks"])
	current_dir = int(sv["current_dir"])
	next_dir = int(sv["next_dir"])
	current_str = float(sv["current_str"])
	current_t = float(sv["current_t"])
	towers.clear()
	for e in sv["towers"]:
		var col := int(e[0])
		var row := int(e[1])
		if tower_at(col, row) >= 0:
			continue
		towers.append({"col": col, "row": row,
			"centre": pad_centre(col, row), "type": str(e[2]),
			"lvl": int(e[3]), "cd": 0.2, "invested": int(e[4]),
			"flash": 0.0, "angle": 0.0, "seed": rng.randf() * 10.0})
	sel_idx = -1
	build_type = ""
	banner_text = "Resumed — wave %d next" % (wave + 1)
	banner_t = 2.0

const COLS := 8
const ROWS := 5
const TOWER_TYPES: Array = ["anemone", "urchin", "clam"]

var pearls: int = 240
var lives: int = 14
var wave: int = 0
var waves_total: int = 8
var wave_active: bool = false
var spawn_queue: Array = []
var spawn_t: float = 0.0
var speed_mult: int = 1
var towers: Array = []       # {col,row,centre,type,lvl,cd,invested,flash,angle}
var foes: Array = []         # {kind,p,hp,maxhp,spd,slow_t,seed,wob}
var spikes: Array = []       # {p,v,target,dmg,splash,t}
var stings: Array = []       # {a,b,t} anemone tentacle visuals
var floaters: Array = []     # {p,text,t,col}
var sel_idx: int = -1        # index into towers, -1 = none
var build_type: String = ""
var banner_text: String = ""
var banner_t: float = 0.0
var msg_text: String = ""
var msg_t: float = 0.0
var t_run: float = 0.0
var finished: bool = false
var kills: int = 0
var leaks: int = 0
# current: -1 pushes up, +1 pushes down, strength in px/s of drift
var current_dir: int = 1
var current_str: float = 26.0
var current_t: float = 14.0   # seconds until it may swing mid-wave
var next_dir: int = -1

func game_config() -> Dictionary:
	return {
		"title": "Coral Reef Defense",
		"subtitle": "Starfish ride the current. Read it.",
		"howto": "Crown-of-thorns starfish drift from the open sea toward the reef heart. Tap a tower card, then tap a coral pad to build. Stop every wave.\n\nThe current changes each wave and can swing mid-wave — watch the arrow. It pushes starfish up or down as they cross, bends urchin spikes in flight, and stretches anemone tentacles down-current, so placement against the drift matters.\n\nAnemones sting fast and slow starfish, urchins launch splashing spikes, pearl clams earn pearls each wave. Earn pearls per starfish stopped; tap a tower to upgrade or sell it.",
		"hint": "Tap a card, then tap a pad",
		"motif": "coralreef",
		"has_levels": true,
		"bg_top": Color(0.020, 0.263, 0.404), "bg_bot": Color(0.043, 0.478, 0.541),
		"accent": Color(1.0, 0.478, 0.420), "accent2": Color(1.0, 0.792, 0.341),
		"panel": Color(0.024, 0.180, 0.278, 0.95),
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

func pad_centre(col: int, row: int) -> Vector2:
	var f: Rect2 = field_rect()
	return Vector2(f.position.x + (float(col) + 0.5) * cell_w(),
		f.position.y + (float(row) + 0.5) * cell_h())

func card_rect(i: int) -> Rect2:
	# Patch6 D: cards 96->88 tall so upgrade/start rows are 88 visual+hit
	return Rect2(panel_x() + 12.0, 196.0 + float(i) * 94.0 + _panel_oy() * float(i + 1) / 3.0, 260.0, 88.0)

func upgrade_rect() -> Rect2:
	return Rect2(panel_x() + 12.0, 480.0 + _panel_oy(), 152.0, 88.0)

func sell_rect() -> Rect2:
	return Rect2(panel_x() + 172.0, 480.0 + _panel_oy(), 100.0, 88.0)

func start_rect() -> Rect2:
	return Rect2(panel_x() + 12.0, 608.0 + _panel_oy(), 172.0, 88.0)

func speed_rect() -> Rect2:
	return Rect2(panel_x() + 192.0, 608.0 + _panel_oy(), 80.0, 88.0)

func hash01(n: float) -> float:
	var v: float = sin(n * 12.9898) * 43758.5453
	return v - floor(v)

func tower_cost(type: String) -> int:
	match type:
		"anemone": return 50
		"urchin": return 85
		"clam": return 70
	return 50

func upgrade_cost(type: String, lvl: int) -> int:
	return int(round(float(tower_cost(type)) * (0.8 if lvl == 1 else 1.3)))

func tower_stats(type: String, lvl: int) -> Dictionary:
	var m: float = 1.0 + float(lvl - 1) * 0.55
	match type:
		"anemone":
			return {"range": 168.0 + float(lvl - 1) * 18.0, "dmg": 8.5 * m,
				"rate": 0.42, "slow": 0.45 + float(lvl - 1) * 0.12}
		"urchin":
			return {"range": 238.0 + float(lvl - 1) * 22.0, "dmg": 30.0 * m,
				"rate": 1.35, "splash": 62.0 + float(lvl - 1) * 14.0}
		"clam":
			return {"range": 128.0, "dmg": 5.0 * m, "rate": 0.8,
				"income": 14 + (lvl - 1) * 12}
	return {}

func tower_name(type: String) -> String:
	match type:
		"anemone": return "Anemone"
		"urchin": return "Urchin"
		"clam": return "Pearl Clam"
	return type

func reset_game() -> void:
	var _sv := _round_take()
	if not _sv.is_empty():
		level = int(_sv["level"])
	_round_active = false
	pearls = 230 + level * 10
	lives = 14
	wave = 0
	waves_total = 7 + mini(level, 3)
	wave_active = false
	spawn_queue.clear()
	spawn_t = 0.0
	speed_mult = 1
	towers.clear()
	foes.clear()
	spikes.clear()
	stings.clear()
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
	current_dir = 1 if level % 2 == 1 else -1
	next_dir = -current_dir
	current_str = 24.0 + float(mini(level, 6)) * 3.0
	current_t = 16.0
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

func tower_at(col: int, row: int) -> int:
	for i in towers.size():
		var t: Dictionary = towers[i]
		if int(t["col"]) == col and int(t["row"]) == row:
			return i
	return -1

func build_tower(col: int, row: int, type: String) -> bool:
	var cost: int = tower_cost(type)
	if pearls < cost:
		show_msg("Not enough pearls.")
		sfx("fail", 0.9)
		return false
	if tower_at(col, row) >= 0:
		return false
	pearls -= cost
	towers.append({"col": col, "row": row, "centre": pad_centre(col, row),
		"type": type, "lvl": 1, "cd": 0.2, "invested": cost,
		"flash": 0.0, "angle": 0.0, "seed": rng.randf() * 10.0})
	sel_idx = towers.size() - 1
	build_type = ""
	burst(pad_centre(col, row), accent2(), 16, 220.0)
	sfx("pop", 0.9)
	buzz(15)
	return true

func start_wave() -> void:
	if wave_active or finished or wave >= waves_total:
		return
	wave += 1
	wave_active = true
	# the current turns with each new wave; forecast shows next
	current_dir = next_dir if wave > 1 else current_dir
	next_dir = -current_dir
	current_str = 22.0 + float(wave) * 3.5 + float(mini(level, 6)) * 2.0
	current_t = rng.randf_range(13.0, 19.0)
	spawn_queue.clear()
	var count: int = 7 + wave * 3 + mini(level, 10)
	for i in count:
		var kind: int = 0
		var roll: float = rng.randf()
		if wave >= 3 and roll > 0.86:
			kind = 2
		elif wave >= 2 and roll > 0.62:
			kind = 1
		spawn_queue.append(kind)
	spawn_t = 0.4
	show_banner("Wave %d — current %s" % [wave, "▼ down" if current_dir > 0 else "▲ up"])
	sfx("select", 0.85)

func spawn_foe(kind: int) -> void:
	var f: Rect2 = field_rect()
	var row: int = rng.randi_range(0, ROWS - 1)
	var y: float = pad_centre(0, row).y + rng.randf_range(-26.0, 26.0)
	var hp_mul: float = (1.0 + float(wave - 1) * 0.34) * (1.0 + float(mini(level - 1, 9)) * 0.16)
	var hp: float = 42.0
	var spd: float = 50.0
	if kind == 1:
		hp = 26.0
		spd = 82.0
	elif kind == 2:
		hp = 190.0
		spd = 30.0
	hp *= hp_mul
	foes.append({"kind": kind, "p": Vector2(f.position.x - 34.0, y),
		"hp": hp, "maxhp": hp, "spd": spd * rng.randf_range(0.9, 1.1),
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
	if sel_idx >= 0 and sel_idx < towers.size():
		var sel_t: Dictionary = towers[sel_idx]
		if upgrade_rect().has_point(pos):
			var lvl: int = int(sel_t["lvl"])
			if lvl < 3:
				var cost: int = upgrade_cost(str(sel_t["type"]), lvl)
				if pearls >= cost:
					pearls -= cost
					sel_t["lvl"] = lvl + 1
					sel_t["invested"] = int(sel_t["invested"]) + cost
					sfx("levelup", 1.05)
					burst(sel_t["centre"], accent2(), 22, 280.0)
					floaters.append({"p": (sel_t["centre"] as Vector2) + Vector2(0, -58),
						"text": "Level %d!" % (lvl + 1), "t": 0.0,
						"col": Color(1.0, 0.85, 0.4)})
				else:
					show_msg("Not enough pearls.")
			return
		if sell_rect().has_point(pos):
			var refund: int = int(round(float(int(sel_t["invested"])) * 0.7))
			pearls += refund
			burst(sel_t["centre"], accent(), 16, 230.0)
			floaters.append({"p": (sel_t["centre"] as Vector2) + Vector2(0, -54),
				"text": "+%d pearls" % refund, "t": 0.0,
				"col": Color(0.75, 0.95, 1.0)})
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
	var f: Rect2 = field_rect()
	if f.has_point(pos):
		var col: int = clampi(int((pos.x - f.position.x) / cell_w()), 0, COLS - 1)
		var row: int = clampi(int((pos.y - f.position.y) / cell_h()), 0, ROWS - 1)
		var occ: int = tower_at(col, row)
		if occ >= 0:
			sel_idx = occ
			build_type = ""
			sfx("tap")
		elif build_type != "":
			build_tower(col, row, build_type)
		else:
			sel_idx = -1
		return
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

func step_sim(dt: float) -> void:
	t_run += dt
	banner_t = maxf(0.0, banner_t - dt)
	msg_t = maxf(0.0, msg_t - dt)
	# mid-wave current swing, announced by the forecast arrow
	if wave_active:
		current_t -= dt
		if current_t <= 0.0:
			current_dir = -current_dir
			next_dir = -current_dir
			current_t = rng.randf_range(14.0, 20.0)
			show_banner("Current swings %s!" % ("▼ down" if current_dir > 0 else "▲ up"))
			sfx("bounce", 0.8)
	# spawning
	if wave_active and not spawn_queue.is_empty():
		spawn_t -= dt
		if spawn_t <= 0.0:
			spawn_foe(int(spawn_queue.pop_front()))
			spawn_t = clampf(1.05 - float(wave) * 0.06, 0.45, 1.05)
	var f: Rect2 = field_rect()
	# foes drift right, pushed vertically by the current
	var i: int = foes.size() - 1
	while i >= 0:
		var foe: Dictionary = foes[i]
		var p: Vector2 = foe["p"]
		var slow_mul: float = 1.0
		if float(foe["slow_t"]) > 0.0:
			foe["slow_t"] = float(foe["slow_t"]) - dt
			slow_mul = 1.0 - float(foe["slow_amt"])
		foe["flash"] = maxf(0.0, float(foe["flash"]) - dt)
		p.x += float(foe["spd"]) * slow_mul * dt
		p.y += (float(current_dir) * current_str * slow_mul
			+ sin(t_run * 2.2 + float(foe["seed"]) * 4.0) * 9.0) * dt
		p.y = clampf(p.y, f.position.y + 34.0, f.position.y + f.size.y - 34.0)
		foe["p"] = p
		if p.x > f.position.x + f.size.x - 6.0:
			var dmg: int = 3 if int(foe["kind"]) == 2 else 1
			lives -= dmg
			leaks += 1
			foes.remove_at(i)
			do_shake(8.0)
			buzz(70)
			sfx("hit", 0.8)
			burst(Vector2(f.position.x + f.size.x - 16.0, p.y), accent(), 22, 280.0)
			floaters.append({"p": Vector2(f.position.x + f.size.x - 86.0, p.y - 44.0),
				"text": "-%d ♥" % dmg, "t": 0.0, "col": Color(1.0, 0.55, 0.5)})
			if lives <= 0:
				finish(false, "The starfish stripped the reef bare.\nWaves held: %d of %d" % [wave - 1, waves_total])
				return
		i -= 1
	# towers fire
	for t_v in towers:
		var t: Dictionary = t_v
		t["cd"] = float(t["cd"]) - dt
		t["flash"] = maxf(0.0, float(t["flash"]) - dt)
		if float(t["cd"]) > 0.0:
			continue
		var st: Dictionary = tower_stats(str(t["type"]), int(t["lvl"]))
		var centre: Vector2 = t["centre"]
		var target: Dictionary = pick_target(t, st)
		if target.is_empty():
			t["cd"] = 0.08
			continue
		t["cd"] = float(st["rate"])
		t["flash"] = 0.16
		t["angle"] = (target["p"] as Vector2).angle_to_point(centre)
		fire(t, st, target)
	# spikes fly, bent by the current
	i = spikes.size() - 1
	while i >= 0:
		var sp: Dictionary = spikes[i]
		var p2: Vector2 = sp["p"]
		var v: Vector2 = sp["v"]
		v.y += float(current_dir) * current_str * 1.6 * dt
		p2 += v * dt
		sp["p"] = p2
		sp["v"] = v
		sp["t"] = float(sp["t"]) + dt
		var hit_done: bool = false
		for foe_v in foes:
			var foe2: Dictionary = foe_v
			if p2.distance_to(foe2["p"]) < 30.0:
				splash_damage(p2, float(sp["dmg"]), float(sp["splash"]))
				hit_done = true
				break
		if hit_done or float(sp["t"]) > 2.2 or p2.x > W() or p2.y < 60.0 or p2.y > H():
			spikes.remove_at(i)
		i -= 1
	# visuals
	i = stings.size() - 1
	while i >= 0:
		stings[i]["t"] = float(stings[i]["t"]) + dt
		if float(stings[i]["t"]) > 0.22:
			stings.remove_at(i)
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
		var income: int = 0
		for t_v2 in towers:
			var t2: Dictionary = t_v2
			if str(t2["type"]) == "clam":
				income += int(tower_stats("clam", int(t2["lvl"]))["income"])
		var bonus: int = 24 + wave * 4 + income
		pearls += bonus
		add_score(60 + wave * 15)
		sfx("success", 1.0)
		if wave >= waves_total:
			var win_bonus: int = lives * 40 + pearls
			add_score(win_bonus)
			finish(true, "The reef heart is safe!\nStarfish stopped: %d  Bonus +%d" % [kills, win_bonus])
		else:
			show_banner("Wave %d clear! +%d pearls" % [wave, bonus])
			_round_save()
			if income > 0:
				floaters.append({"p": Vector2(f.position.x + f.size.x * 0.5, 168.0),
					"text": "Clams +%d" % income, "t": 0.0, "col": Color(1.0, 0.9, 0.6)})

func pick_target(t: Dictionary, st: Dictionary) -> Dictionary:
	var centre: Vector2 = t["centre"]
	var range_px: float = float(st["range"])
	var best: Dictionary = {}
	var best_x: float = -1e9
	for foe_v in foes:
		var foe: Dictionary = foe_v
		var p: Vector2 = foe["p"]
		var d: float = centre.distance_to(p)
		var reach: float = range_px
		if str(t["type"]) == "anemone":
			# tentacles stretch down-current, shrink up-current
			var dy: float = (p.y - centre.y) * float(current_dir)
			reach = range_px + clampf(dy, -60.0, 90.0) * 0.55
		if d <= reach and p.x > best_x:
			best_x = p.x
			best = foe
	return best

func fire(t: Dictionary, st: Dictionary, target: Dictionary) -> void:
	var centre: Vector2 = t["centre"]
	var tp: Vector2 = target["p"]
	var type: String = str(t["type"])
	if type == "urchin":
		# lead the target, but the current will bend the spike —
		# aim up-current to compensate, like a player must learn
		var flight: float = centre.distance_to(tp) / 430.0
		var aim: Vector2 = tp + Vector2(float(target["spd"]) * flight, 0)
		var v: Vector2 = (aim - centre).normalized() * 430.0
		spikes.append({"p": centre + Vector2(0, -14), "v": v,
			"dmg": float(st["dmg"]), "splash": float(st["splash"]), "t": 0.0})
		sfx("shoot", 0.8)
	elif type == "anemone":
		stings.append({"a": centre + Vector2(0, -18), "b": tp, "t": 0.0,
			"seed": rng.randf() * 10.0})
		target["slow_t"] = 1.1
		target["slow_amt"] = maxf(float(target["slow_amt"]), float(st["slow"]))
		damage_foe(target, float(st["dmg"]))
		sfx("pop", 1.35)
	else:
		stings.append({"a": centre + Vector2(0, -10), "b": tp, "t": 0.0,
			"seed": rng.randf() * 10.0})
		damage_foe(target, float(st["dmg"]))
		sfx("pop", 0.95)

func splash_damage(at: Vector2, dmg: float, radius: float) -> void:
	burst(at, Color(0.35, 0.30, 0.42), 14, 240.0)
	sfx("hit", 1.15)
	var i: int = foes.size() - 1
	while i >= 0:
		var foe: Dictionary = foes[i]
		if at.distance_to(foe["p"]) <= radius + 22.0:
			if damage_foe(foe, dmg):
				i = mini(i, foes.size())
		i -= 1

func damage_foe(foe: Dictionary, dmg: float) -> bool:
	# returns true if the foe died (and was removed)
	foe["hp"] = float(foe["hp"]) - dmg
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
		reward = 8
		pts = 25
	elif kind == 2:
		reward = 34
		pts = 90
	pearls += reward
	add_score(pts, Vector2(p.x, maxf(150.0, p.y - 52.0)), accent2())
	burst(p, accent(), 20, 280.0)
	burst(p, Color(0.75, 0.95, 1.0), 10, 180.0)
	sfx("collect", 1.1)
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
	# lagoon water with light rays and current streaks
	rrect(c, f, 22, Color(0.05, 0.42, 0.55))
	for k in 6:
		var rx: float = f.position.x + 90.0 + float(k) * 150.0 + sin(t_run * 0.4 + float(k)) * 18.0
		c.draw_polygon(PackedVector2Array([Vector2(rx, f.position.y),
			Vector2(rx + 54, f.position.y),
			Vector2(rx - 40, f.position.y + f.size.y),
			Vector2(rx - 104, f.position.y + f.size.y)]),
			PackedColorArray([Color(1, 1, 1, 0.055)]))
	# current streaks show drift direction over the whole field
	for k2 in 26:
		var sx: float = f.position.x + hash01(float(k2 * 31)) * f.size.x
		var speed_y: float = float(current_dir) * (26.0 + current_str)
		var sy: float = f.position.y + fmod(hash01(float(k2 * 17)) * f.size.y
			+ t_run * speed_y, f.size.y)
		if sy < f.position.y:
			sy += f.size.y
		var dir_v: Vector2 = Vector2(30.0, float(current_dir) * 16.0)
		c.draw_line(Vector2(sx, sy), Vector2(sx, sy) + dir_v,
			Color(0.80, 0.97, 1.0, 0.30), 3.5, true)
	# sandy floor with shells and seaweed
	c.draw_rect(Rect2(f.position.x, f.position.y + f.size.y - 40.0, f.size.x, 40.0),
		Color(0.93, 0.82, 0.58))
	for k3 in 14:
		var wx: float = f.position.x + 36.0 + float(k3) * (f.size.x - 60.0) / 13.0
		var sway: float = sin(t_run * 1.8 + float(k3) * 1.3) * 9.0 \
			+ float(current_dir) * 7.0
		var base: Vector2 = Vector2(wx, f.position.y + f.size.y - 6.0)
		c.draw_polyline(PackedVector2Array([base,
			base + Vector2(sway * 0.5, -30), base + Vector2(sway, -58)]),
			Color(0.16, 0.62, 0.42), 6.0, true)
	# coral pads
	for col in COLS:
		for row in ROWS:
			var centre: Vector2 = pad_centre(col, row)
			var hsh: float = hash01(float(level * 71 + row * 13 + col * 7))
			c.draw_polygon(ellipse_pts(centre + Vector2(0, 7), 40, 27),
				PackedColorArray([Color(0.78, 0.52, 0.46)]))
			c.draw_polygon(ellipse_pts(centre, 38, 25),
				PackedColorArray([Color(0.96, 0.66, 0.56)]))
			c.draw_arc(centre, 29.0, 0, TAU, 26, Color(0.82, 0.50, 0.44), 3.0, true)
			if hsh < 0.4:
				c.draw_circle(centre + Vector2(-18, 4), 6.0, Color(1.0, 0.80, 0.70))
				c.draw_circle(centre + Vector2(14, -6), 5.0, Color(1.0, 0.80, 0.70))
			if tower_at(col, row) < 0 and build_type != "":
				var pulse: float = 0.55 + 0.35 * sin(t_run * 5.0 + float(col + row))
				dtext(c, "+", centre + Vector2(0, -2), 38, Color(1, 1, 1, pulse))
	# selected tower range (anemone ellipse stretches down-current)
	if sel_idx >= 0 and sel_idx < towers.size():
		var t: Dictionary = towers[sel_idx]
		var centre2: Vector2 = t["centre"]
		var st: Dictionary = tower_stats(str(t["type"]), int(t["lvl"]))
		var rr: float = float(st["range"])
		if str(t["type"]) == "anemone":
			var shift: float = float(current_dir) * 30.0
			c.draw_polygon(ellipse_pts(centre2 + Vector2(0, shift), rr, rr + 26.0),
				PackedColorArray([Color(1.0, 0.90, 0.35, 0.10)]))
			c.draw_polyline(ellipse_pts(centre2 + Vector2(0, shift), rr, rr + 26.0),
				Color(1.0, 0.90, 0.35, 0.7), 3.0, true)
		else:
			c.draw_circle(centre2, rr, Color(1.0, 0.90, 0.35, 0.09))
			c.draw_arc(centre2, rr, 0, TAU, 52, Color(1.0, 0.90, 0.35, 0.7), 3.0, true)
		c.draw_arc(centre2, 46.0, 0, TAU, 32, Color(1.0, 0.90, 0.35), 4.0, true)
	draw_reef_heart(c)
	for t_v in towers:
		var t2: Dictionary = t_v
		draw_tower(c, t2)
	for foe_v in foes:
		var foe: Dictionary = foe_v
		draw_foe(c, foe)
	# sting tentacles
	for s_v in stings:
		var s: Dictionary = s_v
		var a: Vector2 = s["a"]
		var b: Vector2 = s["b"]
		var mid: Vector2 = a.lerp(b, 0.5) + Vector2(0, float(current_dir) * 18.0
			+ sin(float(s["seed"]) * 7.0) * 14.0)
		var alpha: float = clampf(1.0 - float(s["t"]) / 0.22, 0.0, 1.0)
		c.draw_polyline(PackedVector2Array([a, mid, b]),
			Color(1.0, 0.62, 0.85, alpha * 0.9), 5.0, true)
		c.draw_circle(b, 7.0, Color(1.0, 0.80, 0.92, alpha))
	# urchin spikes
	for sp_v in spikes:
		var sp: Dictionary = sp_v
		var p: Vector2 = sp["p"]
		var v: Vector2 = sp["v"]
		var dirn: Vector2 = v.normalized()
		c.draw_line(p - dirn * 15.0, p + dirn * 9.0, Color(0.16, 0.13, 0.24), 6.0, true)
		c.draw_circle(p + dirn * 9.0, 4.5, Color(0.85, 0.80, 0.95))
	# floaters
	for fl_v in floaters:
		var fl: Dictionary = fl_v
		var fp: Vector2 = fl["p"]
		var fc: Color = fl["col"]
		fc.a = clampf(1.15 - float(fl["t"]), 0.0, 1.0)
		dtext(c, str(fl["text"]), fp + Vector2(0, -float(fl["t"]) * 56.0), 30, fc)
	draw_panel(c)
	if banner_t > 0.0:
		var bw2: float = 560.0
		var rect := Rect2(f.position.x + (f.size.x - bw2) * 0.5, 132.0, bw2, 62.0)
		rrect(c, rect, 20, Color(0.02, 0.16, 0.26, 0.88), Color(1, 1, 1, 0.35), 2)
		dtext(c, banner_text, rect.get_center(), 31, Color(1.0, 0.94, 0.80))

func draw_reef_heart(c: Control) -> void:
	var f: Rect2 = field_rect()
	var hx: float = f.position.x + f.size.x - 26.0
	var pulse: float = 0.5 + 0.5 * sin(t_run * 2.6)
	# coral wall the starfish are heading for
	for k in 7:
		var y: float = f.position.y + 44.0 + float(k) * (f.size.y - 88.0) / 6.0
		c.draw_circle(Vector2(hx, y), 30.0, Color(0.98, 0.52, 0.46))
		c.draw_circle(Vector2(hx - 14, y - 16), 19.0, Color(1.0, 0.66, 0.54))
		c.draw_circle(Vector2(hx + 6, y + 14), 16.0, Color(0.94, 0.44, 0.52))
	var heart_c: Vector2 = Vector2(hx - 4, f.position.y + f.size.y * 0.5)
	c.draw_circle(heart_c, 52.0 + pulse * 8.0, Color(1.0, 0.55, 0.50, 0.22))
	c.draw_polygon(heart_points(heart_c, 34.0), PackedColorArray([Color(1.0, 0.42, 0.48)]))
	c.draw_polygon(heart_points(heart_c + Vector2(-8, -8), 15.0),
		PackedColorArray([Color(1.0, 0.72, 0.70)]))
	rrect(c, Rect2(heart_c + Vector2(-122, -87), Vector2(148, 36)), 12,
		Color(0.02, 0.16, 0.26, 0.85))
	dtext(c, "REEF ♥%d" % maxi(lives, 0), heart_c + Vector2(-48, -69), 25, Color(1.0, 0.90, 0.82))
	# entry label
	rrect(c, Rect2(f.position + Vector2(10, 10), Vector2(140, 36)), 12,
		Color(0.02, 0.16, 0.26, 0.80))
	dtext(c, "OPEN SEA", f.position + Vector2(80, 28), 23, Color(0.82, 0.95, 1.0))

func draw_tower(c: Control, t: Dictionary) -> void:
	var centre: Vector2 = t["centre"]
	var type: String = str(t["type"])
	var lvl: int = int(t["lvl"])
	var seed: float = float(t["seed"])
	var flash: float = float(t["flash"])
	var sway: float = sin(t_run * 2.0 + seed * 3.0) * 4.0 + float(current_dir) * 3.0
	if type == "anemone":
		c.draw_polygon(ellipse_pts(centre + Vector2(0, 14), 30, 18),
			PackedColorArray([Color(0.82, 0.34, 0.55)]))
		for k in 9:
			var a: float = -PI * 0.92 + float(k) / 8.0 * PI * 0.84
			var base: Vector2 = centre + Vector2(cos(a) * 16.0, 8.0 + sin(a) * 6.0)
			var tip: Vector2 = centre + Vector2(cos(a) * (34.0 + float(lvl) * 4.0) + sway,
				-26.0 + sin(a) * 20.0 + float(current_dir) * 6.0)
			var mid: Vector2 = base.lerp(tip, 0.55) + Vector2(sway * 0.6, -8)
			c.draw_polyline(PackedVector2Array([base, mid, tip]),
				Color(1.0, 0.55, 0.78), 8.0, true)
			c.draw_circle(tip, 6.5, Color(1.0, 0.82, 0.92))
		c.draw_circle(centre + Vector2(sway * 0.4, -6), 13.0, Color(0.95, 0.45, 0.68))
		if flash > 0.0:
			c.draw_circle(centre + Vector2(0, -10), 26.0, Color(1.0, 0.85, 0.95, flash * 2.4))
	elif type == "urchin":
		var body_r: float = 24.0 + float(lvl) * 2.5
		for k2 in 14:
			var a2: float = float(k2) / 14.0 * TAU + seed
			var len2: float = body_r + 17.0 + sin(t_run * 3.0 + float(k2)) * 2.5
			c.draw_line(centre + Vector2(cos(a2), sin(a2)) * body_r * 0.6,
				centre + Vector2(cos(a2), sin(a2)) * len2,
				Color(0.16, 0.13, 0.26), 5.5, true)
		c.draw_circle(centre, body_r, Color(0.24, 0.19, 0.38))
		c.draw_circle(centre + Vector2(-7, -8), body_r * 0.42, Color(0.38, 0.30, 0.55))
		c.draw_circle(centre + Vector2(-6, -2), 4.0, Color(1, 1, 1))
		c.draw_circle(centre + Vector2(7, -2), 4.0, Color(1, 1, 1))
		c.draw_circle(centre + Vector2(-6, -2), 2.0, Color(0.08, 0.06, 0.12))
		c.draw_circle(centre + Vector2(7, -2), 2.0, Color(0.08, 0.06, 0.12))
		if flash > 0.0:
			c.draw_circle(centre, body_r + 12.0, Color(0.85, 0.80, 1.0, flash * 1.8))
	else:
		# pearl clam: open shell, pearl grows with level
		var open_a: float = 0.42 + sin(t_run * 1.6 + seed * 3.0) * 0.10 + flash * 1.6
		var shell_col := Color(0.55, 0.42, 0.78)
		var top_pts := PackedVector2Array()
		top_pts.append(centre + Vector2(-34, 12))
		for k3 in 13:
			var a3: float = PI + float(k3) / 12.0 * PI
			top_pts.append(centre + Vector2(cos(a3) * 36.0,
				12.0 + sin(a3) * 30.0 - open_a * 34.0 * (1.0 - absf(cos(a3)))))
		top_pts.append(centre + Vector2(34, 12))
		c.draw_polygon(top_pts, PackedColorArray([shell_col]))
		var bot_pts := PackedVector2Array()
		bot_pts.append(centre + Vector2(-36, 10))
		for k4 in 13:
			var a4: float = float(k4) / 12.0 * PI
			bot_pts.append(centre + Vector2(cos(a4) * 36.0, 10.0 + sin(a4) * 24.0))
		bot_pts.append(centre + Vector2(36, 10))
		c.draw_polygon(bot_pts, PackedColorArray([shell_col.darkened(0.18)]))
		c.draw_polygon(ellipse_pts(centre + Vector2(0, 9), 27, 11),
			PackedColorArray([Color(0.98, 0.80, 0.86)]))
		var pr: float = 9.0 + float(lvl) * 3.0
		c.draw_circle(centre + Vector2(0, 2), pr + 7.0, Color(1.0, 0.95, 0.85, 0.35))
		c.draw_circle(centre + Vector2(0, 2), pr, Color(0.99, 0.97, 0.94))
		c.draw_circle(centre + Vector2(-pr * 0.35, 2 - pr * 0.35), pr * 0.34,
			Color(1.0, 1.0, 1.0))
	# level pips on a backing pill
	if lvl > 1:
		rrect(c, Rect2(centre + Vector2(-26, 30), Vector2(52, 20)), 10,
			Color(0.02, 0.16, 0.26, 0.85))
		for k5 in lvl:
			c.draw_circle(centre + Vector2(-13.0 + float(k5) * 13.0, 40), 4.5, accent2())

func draw_foe(c: Control, foe: Dictionary) -> void:
	var p: Vector2 = foe["p"]
	var kind: int = int(foe["kind"])
	var seed: float = float(foe["seed"])
	var flash: float = float(foe["flash"])
	var r_out: float = 30.0
	var arms: int = 9
	var body_col := Color(0.72, 0.38, 0.62)
	if kind == 1:
		r_out = 22.0
		arms = 7
		body_col = Color(0.85, 0.48, 0.66)
	elif kind == 2:
		r_out = 46.0
		arms = 12
		body_col = Color(0.52, 0.28, 0.55)
	if flash > 0.0:
		body_col = body_col.lerp(Color(1, 1, 1), clampf(flash * 4.0, 0.0, 0.75))
	var rot: float = t_run * 0.7 + seed * 5.0
	# crown of thorns: many spiky arms
	var pts := PackedVector2Array()
	for k in arms * 2:
		var a: float = rot + float(k) * PI / float(arms)
		var rr: float = r_out if k % 2 == 0 else r_out * 0.52
		pts.append(p + Vector2(cos(a), sin(a)) * rr)
	c.draw_polygon(pts, PackedColorArray([body_col.darkened(0.22)]))
	var pts2 := PackedVector2Array()
	for k2 in arms * 2:
		var a2: float = rot + float(k2) * PI / float(arms)
		var rr2: float = (r_out * 0.82) if k2 % 2 == 0 else r_out * 0.44
		pts2.append(p + Vector2(cos(a2), sin(a2)) * rr2)
	c.draw_polygon(pts2, PackedColorArray([body_col]))
	# thorn dots along the arms
	for k3 in arms:
		var a3: float = rot + float(k3) * TAU / float(arms)
		c.draw_circle(p + Vector2(cos(a3), sin(a3)) * r_out * 0.62, 3.4,
			Color(0.98, 0.80, 0.55))
		c.draw_circle(p + Vector2(cos(a3), sin(a3)) * r_out * 0.86, 2.6,
			Color(0.98, 0.80, 0.55))
	c.draw_circle(p, r_out * 0.34, body_col.lightened(0.22))
	# grumpy eyes looking toward the reef
	var eye_off: float = r_out * 0.16
	c.draw_circle(p + Vector2(4, -eye_off), 4.6, Color(1, 1, 1))
	c.draw_circle(p + Vector2(4, eye_off), 4.6, Color(1, 1, 1))
	c.draw_circle(p + Vector2(6, -eye_off), 2.4, Color(0.10, 0.06, 0.12))
	c.draw_circle(p + Vector2(6, eye_off), 2.4, Color(0.10, 0.06, 0.12))
	if float(foe["slow_t"]) > 0.0:
		c.draw_arc(p, r_out + 6.0, 0, TAU, 28, Color(1.0, 0.62, 0.85, 0.75), 3.5, true)
	# hp bar
	var frac: float = clampf(float(foe["hp"]) / float(foe["maxhp"]), 0.0, 1.0)
	if frac < 0.999:
		var bw3: float = r_out * 1.7
		rrect(c, Rect2(p + Vector2(-bw3 * 0.5, -r_out - 17.0), Vector2(bw3, 9)), 4,
			Color(0, 0, 0, 0.55))
		rrect(c, Rect2(p + Vector2(-bw3 * 0.5 + 1.5, -r_out - 15.5),
			Vector2(maxf(2.0, (bw3 - 3.0) * frac), 6)), 3,
			Color(0.45, 0.95, 0.55) if frac > 0.35 else Color(1.0, 0.45, 0.40))

func draw_panel(c: Control) -> void:
	var px: float = panel_x()
	rrect(c, Rect2(px, 104.0, W() - px - 16.0, H() - 120.0), 24, panel_col(),
		Color(1, 1, 1, 0.22), 2)
	dtext(c, "Pearls %d" % pearls, Vector2(px + 146, 126), 33, accent2())
	# current readout + forecast
	var cur_text: String = "Current ▼ down" if current_dir > 0 else "Current ▲ up"
	dtext(c, cur_text, Vector2(px + 146, 158), 27, Color(0.82, 0.95, 1.0))
	var next_text: String = "next wave ▼" if next_dir > 0 else "next wave ▲"
	if wave_active:
		next_text = "may swing in %ds" % int(ceil(current_t))
	dtext(c, next_text, Vector2(px + 146, 184), 24, Color(1, 1, 1, 0.88))
	# tower cards
	for i in TOWER_TYPES.size():
		var type: String = TOWER_TYPES[i]
		var rect: Rect2 = card_rect(i)
		var cost: int = tower_cost(type)
		var afford: bool = pearls >= cost
		var card_col: Color = Color(0.10, 0.34, 0.48)
		if build_type == type:
			card_col = Color(0.16, 0.52, 0.62)
		rrect(c, rect, 18, card_col,
			Color(1.0, 0.90, 0.35) if build_type == type else Color(1, 1, 1, 0.30),
			4 if build_type == type else 2)
		var icon_c: Vector2 = rect.position + Vector2(48, 44)
		draw_card_icon(c, type, icon_c)
		var name_col: Color = Color(1, 1, 1) if afford else Color(1, 1, 1, 0.45)
		dtext(c, tower_name(type), rect.position + Vector2(166, 24), 27, name_col)
		var desc: String = ""
		match type:
			"anemone": desc = "Fast sting + slow"
			"urchin": desc = "Splash spikes"
			"clam": desc = "Pearls each wave"
		dtext(c, desc, rect.position + Vector2(166, 52), 21, Color(1, 1, 1, 0.92))
		dtext(c, "%d pearls" % cost, rect.position + Vector2(166, 76), 24,
			accent2() if afford else Color(1.0, 0.72, 0.66))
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
			if pearls < cost2:
				up_col = Color(0.35, 0.40, 0.45)
		else:
			up_col = Color(0.35, 0.40, 0.45)
		rrect(c, up_rect, 16, up_col, Color(1, 1, 1, 0.35), 2)
		var up_parts: PackedStringArray = up_text.split(" ")
		dtext(c, up_parts[0], up_rect.get_center() + Vector2(0, -17), 26, Color(1, 1, 1))
		dtext(c, up_parts[1], up_rect.get_center() + Vector2(0, 17), 26, Color(1, 1, 1))
		var s_rect: Rect2 = sell_rect()
		rrect(c, s_rect, 16, Color(0.62, 0.34, 0.30), Color(1, 1, 1, 0.35), 2)
		dtext(c, "Sell", s_rect.get_center(), 27, Color(1, 1, 1))
	else:
		var hint_line: String = "Pick a tower card"
		if build_type != "":
			hint_line = "Tap a coral pad"
		elif not wave_active and wave < waves_total:
			hint_line = "Build, then start wave"
		dtext(c, hint_line, Vector2(px + 146, 524 + _panel_oy()), 24, Color(1, 1, 1, 0.92))
	if msg_t > 0.0:
		dtext(c, msg_text, Vector2(px + 146, 588 + _panel_oy()), 24, Color(1.0, 0.70, 0.62))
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
	rrect(c, sp_rect, 18, Color(0.20, 0.36, 0.58), Color(1, 1, 1, 0.40), 2)
	dtext(c, "%d×" % speed_mult, sp_rect.get_center(), 32, Color(1, 1, 1))

func draw_card_icon(c: Control, type: String, centre: Vector2) -> void:
	if type == "anemone":
		for k in 7:
			var a: float = -PI * 0.9 + float(k) / 6.0 * PI * 0.8
			var tip: Vector2 = centre + Vector2(cos(a) * 30.0, -16.0 + sin(a) * 16.0)
			c.draw_line(centre + Vector2(0, 12), tip, Color(1.0, 0.55, 0.78), 7.0, true)
			c.draw_circle(tip, 5.5, Color(1.0, 0.82, 0.92))
		c.draw_polygon(ellipse_pts(centre + Vector2(0, 16), 24, 14),
			PackedColorArray([Color(0.82, 0.34, 0.55)]))
	elif type == "urchin":
		for k2 in 12:
			var a2: float = float(k2) / 12.0 * TAU
			c.draw_line(centre, centre + Vector2(cos(a2), sin(a2)) * 34.0,
				Color(0.16, 0.13, 0.26), 5.0, true)
		c.draw_circle(centre, 20.0, Color(0.24, 0.19, 0.38))
		c.draw_circle(centre + Vector2(-5, -6), 8.0, Color(0.38, 0.30, 0.55))
	else:
		c.draw_polygon(ellipse_pts(centre + Vector2(0, -8), 30, 20),
			PackedColorArray([Color(0.55, 0.42, 0.78)]))
		c.draw_polygon(ellipse_pts(centre + Vector2(0, 14), 30, 16),
			PackedColorArray([Color(0.45, 0.34, 0.66)]))
		c.draw_circle(centre + Vector2(0, 4), 12.0, Color(0.99, 0.97, 0.94))
		c.draw_circle(centre + Vector2(-4, 0), 4.0, Color(1, 1, 1))

func selftest_step(i: int) -> void:
	if finished:
		return
	# Bot: build a spread that covers lanes against the drift,
	# start waves promptly, keep building/upgrading with pearls.
	if i == 1:
		bot_build("anemone", 3, 1)
		return
	if i == 2:
		bot_build("urchin", 4, 3)
		return
	if i == 3:
		bot_build("anemone", 5, 2)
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
	var spots: Array = [[2, 3], [4, 1], [6, 2], [3, 4], [5, 0], [6, 4],
		[2, 1], [4, 2], [6, 0], [3, 2], [5, 4], [7, 2]]
	var want: Array = ["clam", "urchin", "anemone", "anemone", "urchin",
		"clam", "anemone", "urchin", "anemone", "clam", "urchin", "anemone"]
	for k in spots.size():
		var col: int = int(spots[k][0])
		var row: int = int(spots[k][1])
		if tower_at(col, row) < 0:
			if bot_build(str(want[k]), col, row):
				return
			if bot_build("anemone", col, row):
				return
			break
	# otherwise upgrade the weakest tower we can afford
	for t_v in towers:
		var t: Dictionary = t_v
		if int(t["lvl"]) < 3 and pearls >= upgrade_cost(str(t["type"]), int(t["lvl"])):
			press(t["centre"])
			press(upgrade_rect().get_center())
			return

func bot_build(type: String, col: int, row: int) -> bool:
	if pearls < tower_cost(type) or tower_at(col, row) >= 0:
		return false
	var idx: int = TOWER_TYPES.find(type)
	press(card_rect(idx).get_center())
	press(pad_centre(col, row))
	return tower_at(col, row) >= 0

# Menu motif (extracted verbatim from core draw_menu_art, "coralreef" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	# lagoon scene: current arrows, drifting starfish,
	# anemone and urchin towers, reef heart on the right
	var crd_sea := Rect2(center + Vector2(-198, -148), Vector2(396, 296))
	rrect(c, crd_sea, 42, Color(0.05, 0.42, 0.55), Color(1, 1, 1, 0.40), 3)
	for crd_k in 4:
		var crd_rx: float = -118.0 + float(crd_k) * 92.0 \
			+ sin(time_alive * 0.5 + float(crd_k)) * 10.0
		c.draw_polygon(PackedVector2Array([
			center + Vector2(crd_rx, -148), center + Vector2(crd_rx + 36, -148),
			center + Vector2(crd_rx - 26, 148), center + Vector2(crd_rx - 68, 148)]),
			PackedColorArray([Color(1, 1, 1, 0.06)]))
	# current arrows sweeping down-right
	for crd_k2 in 3:
		var crd_ay: float = -104.0 + float(crd_k2) * 62.0
		var crd_ax: float = -168.0 + fmod(time_alive * 46.0 \
			+ float(crd_k2) * 130.0, 300.0)
		var crd_from: Vector2 = center + Vector2(crd_ax, crd_ay)
		var crd_to: Vector2 = crd_from + Vector2(56, 30)
		c.draw_line(crd_from, crd_to, Color(0.80, 0.97, 1.0, 0.55), 6.0, true)
		c.draw_line(crd_to, crd_to + Vector2(-20, -3),
			Color(0.80, 0.97, 1.0, 0.55), 6.0, true)
		c.draw_line(crd_to, crd_to + Vector2(-9, -19),
			Color(0.80, 0.97, 1.0, 0.55), 6.0, true)
	# sandy floor and seaweed
	c.draw_rect(Rect2(center + Vector2(-198, 104), Vector2(396, 44)),
		Color(0.93, 0.82, 0.58))
	for crd_k3 in 7:
		var crd_wx: float = -168.0 + float(crd_k3) * 56.0
		var crd_sway: float = sin(time_alive * 1.8 + float(crd_k3) * 1.3) * 8.0
		var crd_base: Vector2 = center + Vector2(crd_wx, 146)
		c.draw_polyline(PackedVector2Array([crd_base,
			crd_base + Vector2(crd_sway * 0.5, -30),
			crd_base + Vector2(crd_sway + 6, -56)]),
			Color(0.16, 0.62, 0.42), 7.0, true)
	# reef heart wall on the right
	for crd_k4 in 5:
		var crd_hy: float = -96.0 + float(crd_k4) * 52.0
		c.draw_circle(center + Vector2(172, crd_hy), 27.0, Color(0.98, 0.52, 0.46))
		c.draw_circle(center + Vector2(158, crd_hy - 15), 17.0, Color(1.0, 0.66, 0.54))
	var crd_heart: Vector2 = center + Vector2(166, 6)
	var crd_pulse: float = 0.5 + 0.5 * sin(time_alive * 2.6)
	c.draw_circle(crd_heart, 46.0 + crd_pulse * 7.0, Color(1.0, 0.55, 0.50, 0.25))
	c.draw_polygon(heart_points(crd_heart, 31.0),
		PackedColorArray([Color(1.0, 0.42, 0.48)]))
	c.draw_polygon(heart_points(crd_heart + Vector2(-7, -7), 14.0),
		PackedColorArray([Color(1.0, 0.72, 0.70)]))
	# drifting crown-of-thorns starfish
	var crd_stars: Array = [[-128.0, -66.0, 34.0], [-58.0, -6.0, 26.0], [34.0, -84.0, 22.0]]
	for crd_si in crd_stars.size():
		var crd_sp: Vector2 = center + Vector2(float(crd_stars[crd_si][0]),
			float(crd_stars[crd_si][1]) + sin(time_alive * 1.6 + float(crd_si) * 2.1) * 7.0)
		var crd_sr: float = float(crd_stars[crd_si][2])
		var crd_rot: float = time_alive * 0.6 + float(crd_si) * 1.7
		var crd_pts := PackedVector2Array()
		for crd_k5 in 18:
			var crd_a: float = crd_rot + float(crd_k5) * PI / 9.0
			var crd_rr: float = crd_sr if crd_k5 % 2 == 0 else crd_sr * 0.52
			crd_pts.append(crd_sp + Vector2(cos(crd_a), sin(crd_a)) * crd_rr)
		c.draw_polygon(crd_pts, PackedColorArray([Color(0.56, 0.30, 0.48)]))
		var crd_pts2 := PackedVector2Array()
		for crd_k6 in 18:
			var crd_a2: float = crd_rot + float(crd_k6) * PI / 9.0
			var crd_rr2: float = crd_sr * 0.82 if crd_k6 % 2 == 0 else crd_sr * 0.44
			crd_pts2.append(crd_sp + Vector2(cos(crd_a2), sin(crd_a2)) * crd_rr2)
		c.draw_polygon(crd_pts2, PackedColorArray([Color(0.72, 0.38, 0.62)]))
		for crd_k7 in 9:
			var crd_a3: float = crd_rot + float(crd_k7) * TAU / 9.0
			c.draw_circle(crd_sp + Vector2(cos(crd_a3), sin(crd_a3)) * crd_sr * 0.62,
				3.2, Color(0.98, 0.80, 0.55))
		c.draw_circle(crd_sp, crd_sr * 0.34, Color(0.85, 0.52, 0.74))
		c.draw_circle(crd_sp + Vector2(4, -5), 4.2, Color(1, 1, 1))
		c.draw_circle(crd_sp + Vector2(4, 5), 4.2, Color(1, 1, 1))
		c.draw_circle(crd_sp + Vector2(6, -5), 2.2, Color(0.10, 0.06, 0.12))
		c.draw_circle(crd_sp + Vector2(6, 5), 2.2, Color(0.10, 0.06, 0.12))
	# anemone tower on its coral pad
	var crd_an: Vector2 = center + Vector2(-118, 66)
	var crd_pad := PackedVector2Array()
	for crd_k8 in 24:
		var crd_pa: float = float(crd_k8) / 24.0 * TAU
		crd_pad.append(crd_an + Vector2(cos(crd_pa) * 52.0, 34.0 + sin(crd_pa) * 24.0))
	c.draw_polygon(crd_pad, PackedColorArray([Color(0.96, 0.66, 0.56)]))
	for crd_k9 in 9:
		var crd_ta: float = -PI * 0.92 + float(crd_k9) / 8.0 * PI * 0.84
		var crd_tbase: Vector2 = crd_an + Vector2(cos(crd_ta) * 20.0, 12.0)
		var crd_ttip: Vector2 = crd_an + Vector2(
			cos(crd_ta) * 46.0 + sin(time_alive * 2.2 + float(crd_k9)) * 5.0,
			-34.0 + sin(crd_ta) * 24.0)
		c.draw_polyline(PackedVector2Array([crd_tbase,
			crd_tbase.lerp(crd_ttip, 0.55) + Vector2(4, -10), crd_ttip]),
			Color(1.0, 0.55, 0.78), 10.0, true)
		c.draw_circle(crd_ttip, 8.0, Color(1.0, 0.82, 0.92))
	c.draw_circle(crd_an + Vector2(0, 2), 17.0, Color(0.95, 0.45, 0.68))
	# urchin tower launching a spike
	var crd_ur: Vector2 = center + Vector2(28, 78)
	var crd_pad2 := PackedVector2Array()
	for crd_k10 in 24:
		var crd_pa2: float = float(crd_k10) / 24.0 * TAU
		crd_pad2.append(crd_ur + Vector2(cos(crd_pa2) * 52.0, 30.0 + sin(crd_pa2) * 24.0))
	c.draw_polygon(crd_pad2, PackedColorArray([Color(0.96, 0.66, 0.56)]))
	for crd_k11 in 14:
		var crd_ua: float = float(crd_k11) / 14.0 * TAU + 0.4
		c.draw_line(crd_ur + Vector2(cos(crd_ua), sin(crd_ua)) * 16.0,
			crd_ur + Vector2(cos(crd_ua), sin(crd_ua)) * 46.0,
			Color(0.16, 0.13, 0.26), 6.0, true)
	c.draw_circle(crd_ur, 29.0, Color(0.24, 0.19, 0.38))
	c.draw_circle(crd_ur + Vector2(-8, -9), 12.0, Color(0.38, 0.30, 0.55))
	c.draw_circle(crd_ur + Vector2(-7, -2), 4.5, Color(1, 1, 1))
	c.draw_circle(crd_ur + Vector2(8, -2), 4.5, Color(1, 1, 1))
	c.draw_circle(crd_ur + Vector2(-7, -2), 2.4, Color(0.08, 0.06, 0.12))
	c.draw_circle(crd_ur + Vector2(8, -2), 2.4, Color(0.08, 0.06, 0.12))
	var crd_spike_t: float = fmod(time_alive * 0.55, 1.0)
	var crd_spike_p: Vector2 = crd_ur.lerp(center + Vector2(-58, -6), crd_spike_t) \
		+ Vector2(0, sin(crd_spike_t * PI) * -34.0 + crd_spike_t * crd_spike_t * 30.0)
	c.draw_line(crd_spike_p + Vector2(13, 9), crd_spike_p - Vector2(8, 5),
		Color(0.16, 0.13, 0.24), 7.0, true)
	c.draw_circle(crd_spike_p - Vector2(8, 5), 5.0, Color(0.85, 0.80, 0.95))
	# rising bubbles
	for crd_k12 in 8:
		var crd_bx: float = -176.0 + fmod(float(crd_k12) * 67.0, 330.0)
		var crd_by: float = 128.0 - fmod(time_alive * 34.0 + float(crd_k12) * 41.0, 250.0)
		c.draw_arc(center + Vector2(crd_bx, crd_by), 6.0 + float(crd_k12 % 3) * 2.5,
			0, TAU, 16, Color(1, 1, 1, 0.55), 2.5, true)
	# current label pill
	rrect(c, Rect2(center + Vector2(-104, -140), Vector2(208, 34)), 15,
		Color(0.02, 0.16, 0.26, 0.88), Color(1, 1, 1, 0.35), 2)
	dtext(c, "Current ▼ down", center + Vector2(0, -123), 23, Color(0.82, 0.95, 1.0))
