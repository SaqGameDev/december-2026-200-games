# Castle Archery Tournament — head-to-head archery in the castle lists.
# You and a rival archer take turns on the shooting mark: loose your
# arrow at the ring target, then watch the rival step up, draw and
# answer with his own arrow sticking in the same target. Six rounds,
# highest total wins the match and climbs the tournament ladder
# (quarter-final, semi-final, final, then champion's defences against
# ever steadier rivals). From the later rounds a great shield slides
# across the target face on chains — an arrow that meets it clangs off
# for nothing, so time the loose or aim around it. Ties go to a
# shoot-off.
extends "res://scripts/core.gd"

# --- Patch Pass 3: mid-session save/resume (game-local, user://round.cfg) ---
# Checkpoint semantics: progress is written on meaningful state changes
# (shot taken, ball/arrow/kick settled, stage advanced) and on core
# save_game() calls (pause/background/menu/quit). Quitting mid-flight
# resumes at the last rest/aim checkpoint with the shot already counted.
# Pressing PLAY untouched resumes; changing the level with the menu
# arrows, Restart, or Play Again starts fresh and abandons the save.
# Reset progress (core settings) clears it. Corrupt/stale saves are
# validated field by field and discarded, never trusted blindly.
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
		# Only core's Reset progress zeroes all four at once (a live round
		# implies total_plays >= 1), so this is a reset: drop the round.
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
		if f >= lo and f <= hi:
			return f
	return -99999.0

func _round_resume_label(sv: Dictionary) -> String:
	return "▶  RESUME ROUND %d" % int(sv["round"])

func _round_load() -> Dictionary:
	var cf := ConfigFile.new()
	if cf.load("user://round.cfg") != OK or _round_int(cf, "v", 1, 1) == -9999:
		return {}
	var lvl := _round_int(cf, "level", 1, 999)
	var rnd := _round_int(cf, "round", 1, 10)
	var yp := _round_int(cf, "you_pts", 0, 100)
	var rp := _round_int(cf, "rival_pts", 0, 100)
	var yb := _round_int(cf, "you_bulls", 0, 10)
	var rb := _round_int(cf, "rival_bulls", 0, 10)
	var scr := _round_int(cf, "score", 0, 60000)
	var ph: Variant = cf.get_value("round", "phase", "")
	var stk: Variant = cf.get_value("round", "stuck", "")
	var win := _round_int(cf, "end_win", 0, 1)
	if lvl == -9999 or rnd == -9999 or yp == -9999 or rp == -9999 or yb == -9999 \
			or rb == -9999 or scr == -9999 or win == -9999 \
			or not (ph is String) or not (stk is String) \
			or ph not in ["aim", "rival", "end"]:
		return {}
	var arrows: Array = []
	if (stk as String) != "":
		for part in (stk as String).split(","):
			var bits := part.split(":")
			if bits.size() != 2 or bits[1] not in ["you", "rival"] \
					or not bits[0].is_valid_float() \
					or absf(float(bits[0])) > TARGET_R:
				return {}
			arrows.append({"dy": float(bits[0]), "who": bits[1], "idx": arrows.size()})
	if arrows.size() > 20:
		return {}
	return {"level": lvl, "round": rnd, "you_pts": yp, "rival_pts": rp,
		"you_bulls": yb, "rival_bulls": rb, "score": scr, "phase": ph,
		"stuck": arrows, "end_win": win}

func _round_save() -> void:
	if not _round_active:
		return
	var ph := ""
	if phase == "aim":
		ph = "aim"
	elif phase == "beat" and _swap_to == "rival":
		ph = "rival"  # your arrow resolved; rival still to answer
	elif phase == "end":
		ph = "end"
	else:
		return  # mid-flight/swap: keep the previous checkpoint
	if round_no == 1 and you_pts == 0 and rival_pts == 0 and score == 0 and ph == "aim":
		return
	var parts: Array[String] = []
	for a in stuck:
		parts.append("%.1f:%s" % [float(a["dy"]), str(a["who"])])
	var cf := ConfigFile.new()
	cf.set_value("round", "v", 1)
	cf.set_value("round", "level", level)
	cf.set_value("round", "round", round_no)
	cf.set_value("round", "you_pts", you_pts)
	cf.set_value("round", "rival_pts", rival_pts)
	cf.set_value("round", "you_bulls", you_bulls)
	cf.set_value("round", "rival_bulls", rival_bulls)
	cf.set_value("round", "score", score)
	cf.set_value("round", "phase", ph)
	cf.set_value("round", "stuck", ",".join(parts))
	cf.set_value("round", "end_win", 1 if end_win else 0)
	cf.save("user://round.cfg")

func _round_apply(sv: Dictionary) -> void:
	round_no = int(sv["round"])
	you_pts = int(sv["you_pts"])
	rival_pts = int(sv["rival_pts"])
	you_bulls = int(sv["you_bulls"])
	rival_bulls = int(sv["rival_bulls"])
	score = int(sv["score"])
	stuck = sv["stuck"]
	arrow.clear()
	debris.clear()
	last_result = "You %d — %d %s" % [you_pts, rival_pts, rival_short]
	match str(sv["phase"]):
		"rival":
			phase = "beat"
			beat_next = "swap"
			_swap_to = "rival"
			phase_t = 0.4
			msg = "Resumed — %s to answer…" % rival_short
		"end":
			# Quit during the match-won/lost beat: bonus already in
			# score, so just replay into game_over.
			end_win = int(sv["end_win"]) == 1
			end_t = 0.9
			phase = "end"
			msg = "Match won %d–%d!" % [you_pts, rival_pts] if end_win \
				else "%s wins %d–%d" % [rival_name, rival_pts, you_pts]
		_:
			phase = "aim"
			msg = "Resumed — round %d, your shot" % round_no
	msg_t = 1.8

var stage_name: String = "Quarter-final"
var rival_name: String = "Squire Bram"
var rival_short: String = "Bram"
var rival_tunic := Color(0.20, 0.52, 0.34)
var rival_trim := Color(0.85, 0.78, 0.45)
var rival_sigma: float = 61.0       # aim spread in px; shrinks per level
var round_no: int = 1
var rounds_total: int = 6
var shield_from: int = 3
var shield_speed: float = 0.95
var you_pts: int = 0
var rival_pts: int = 0
var you_bulls: int = 0
var rival_bulls: int = 0
var phase: String = "aim"           # aim/p_fly/beat/swap/r_aim/r_fly/end
var phase_t: float = 0.0
var beat_next: String = ""
var arrow: Dictionary = {}          # flying {p, v, who}
var debris: Dictionary = {}         # deflected arrow {p, v, spin, t}
var stuck: Array = []               # {dy, who, idx} arrows in the target
var aiming: bool = false
var aim_from := Vector2.ZERO
var aim_to := Vector2.ZERO
var rival_angle: float = -0.12      # rival bow angle while drawing
var rival_draw: float = 0.0         # 0..1 draw amount
var rival_waited: float = 0.0
var clock: float = 0.0              # own clock: shield/flags freeze on pause
var end_t: float = -1.0
var end_win: bool = false
var msg: String = ""
var msg_t: float = 0.0
var last_result: String = "Your shot first"
var bot_cooldown: int = 0
var bot_waits: int = 0
var shot_rng := RandomNumberGenerator.new()

const GRAV := 620.0
const TARGET_R := 148.0

func game_config() -> Dictionary:
	return {
		"title": "Castle Archery Tournament",
		"subtitle": "Outshoot the rival archer.",
		"howto": "Drag back from your bow to aim, then release to loose. Gravity bends the arrow down over the lists, so arc it onto the target: gold centre scores 10, then 8, 6, 4 and 2 for the outer rings.\n\nThis is a duel. After your arrow lands, your rival steps onto the mark, draws and answers with an arrow of his own into the same target. Six rounds each — finish with the higher total to win the match and climb from quarter-final to semi-final to final. A tie goes to a shoot-off.\n\nFrom the later rounds a great shield slides across the target face on chains. An arrow that meets it clangs away for nothing, whoever loosed it — so time your shot for a clear face, or aim for the rings it has left open. Steadier rivals wait for the shield to clear; you should too.",
		"hint": "Beat the rival — mind the shield",
		"motif": "castlearchery",
		"has_levels": true,
		"bg_top": Color(0.169, 0.200, 0.345), "bg_bot": Color(0.478, 0.290, 0.227),
		"accent": Color(0.851, 0.227, 0.227), "accent2": Color(0.949, 0.702, 0.239),
		"panel": Color(0.10, 0.11, 0.22, 0.95),
	}

func _target() -> Vector2:
	return Vector2(1046.0, 336.0)

func _ground_y() -> float:
	return 616.0

func _mark() -> Vector2:
	return Vector2(218.0, _ground_y())

func _wait_spot() -> Vector2:
	return Vector2(104.0, _ground_y())

func _bow_of(feet: Vector2) -> Vector2:
	return feet + Vector2(46.0, -148.0)

func _shield_active() -> bool:
	return round_no >= shield_from

func _shield_y(t: float) -> float:
	return _target().y + sin(t * shield_speed + 0.7) * 94.0

func _shield_rect(t: float) -> Rect2:
	# the shield hangs in front of the face, left of centre
	return Rect2(_target().x - 104.0, _shield_y(t) - 64.0, 92.0, 128.0)

func reset_game() -> void:
	var _sv := _round_take()
	if not _sv.is_empty():
		level = int(_sv["level"])
	var stages: Array = [
		["Quarter-final", "Squire Bram", "Bram",
			Color(0.20, 0.52, 0.34), Color(0.85, 0.78, 0.45)],
		["Semi-final", "Lady Wren", "Wren",
			Color(0.45, 0.28, 0.62), Color(0.92, 0.85, 0.95)],
		["Final", "Sir Aldric", "Aldric",
			Color(0.16, 0.16, 0.20), Color(0.95, 0.75, 0.30)],
		["Champion's Defence", "Master Yara", "Yara",
			Color(0.10, 0.45, 0.52), Color(0.98, 0.60, 0.30)],
		["Champion's Defence", "Old Fenwick", "Fenwick",
			Color(0.52, 0.36, 0.18), Color(0.90, 0.88, 0.80)],
	]
	var st: Array = stages[mini(level - 1, stages.size() - 1)]
	stage_name = str(st[0])
	rival_name = str(st[1])
	rival_short = str(st[2])
	rival_tunic = st[3]
	rival_trim = st[4]
	rival_sigma = maxf(20.0, 72.0 - float(level) * 11.0)
	shield_from = 3 if level <= 1 else 2
	shield_speed = 0.95 + float(mini(level, 6) - 1) * 0.11
	round_no = 1
	you_pts = 0
	rival_pts = 0
	you_bulls = 0
	rival_bulls = 0
	phase = "aim"
	phase_t = 0.0
	arrow.clear()
	debris.clear()
	stuck.clear()
	aiming = false
	rival_angle = -0.12
	rival_draw = 0.0
	clock = 0.0
	end_t = -1.0
	msg = "%s — you vs %s" % [stage_name, rival_name]
	msg_t = 2.6
	last_result = "Your shot first"
	bot_cooldown = 7
	bot_waits = 0
	shot_rng.seed = 15100 + level * 733
	_round_active = true
	_round_wiped = false
	if not _sv.is_empty():
		_round_apply(_sv)
	_round_save()

func press(pos: Vector2) -> void:
	if phase != "aim" or end_t >= 0.0:
		return
	aiming = true
	aim_from = pos
	aim_to = pos

func drag(pos: Vector2, _rel: Vector2) -> void:
	if aiming:
		aim_to = pos

func release(_pos: Vector2) -> void:
	if not aiming:
		return
	aiming = false
	if phase != "aim":
		return
	var pull := aim_from - aim_to
	if pull.length() < 26.0:
		return
	var power := clampf(pull.length() * 5.2, 320.0, 1520.0)
	var dirv := pull.normalized()
	if dirv.x < 0.15:
		dirv.x = 0.15
		dirv = dirv.normalized()
	_loose("you", dirv * power)

func _loose(who: String, vel: Vector2) -> void:
	var feet := _mark()
	arrow = {"p": _bow_of(feet) + vel.normalized() * 40.0, "v": vel, "who": who}
	phase = "p_fly" if who == "you" else "r_fly"
	sfx("shoot", 0.9 if who == "you" else 0.78)
	buzz(14)

func _ring_points(dy: float) -> int:
	var d := absf(dy)
	if d <= 24.0:
		return 10
	if d <= 54.0:
		return 8
	if d <= 84.0:
		return 6
	if d <= 114.0:
		return 4
	if d <= TARGET_R:
		return 2
	return 0

func _ring_label(pts: int) -> String:
	match pts:
		10:
			return "Bullseye!"
		8:
			return "Inner gold"
		6:
			return "Red ring"
		4:
			return "Blue ring"
		2:
			return "Outer ring"
		_:
			return "Off the target"

func tick_game(delta: float) -> void:
	clock += delta
	msg_t = maxf(0.0, msg_t - delta)
	if not debris.is_empty():
		var dv: Vector2 = debris["v"]
		dv.y += GRAV * delta
		debris["v"] = dv
		debris["p"] = (debris["p"] as Vector2) + dv * delta
		debris["spin"] = float(debris["spin"]) + delta * 9.0
		debris["t"] = float(debris["t"]) - delta
		if float(debris["t"]) <= 0.0 or (debris["p"] as Vector2).y > _ground_y() + 6.0:
			debris.clear()
	if end_t >= 0.0:
		end_t -= delta
		if end_t < 0.0:
			_round_finish()
			if end_win:
				game_over(true, "%s won %d–%d against %s. %d bullseyes." \
					% [stage_name, you_pts, rival_pts, rival_name, you_bulls])
			else:
				game_over(false, "%s takes it %d–%d. Your bullseyes: %d." \
					% [rival_name, rival_pts, you_pts, you_bulls])
		return
	match phase:
		"p_fly", "r_fly":
			_step_arrow(delta)
		"beat":
			phase_t -= delta
			if phase_t <= 0.0:
				phase = beat_next
				phase_t = 0.45
		"swap":
			phase_t -= delta
			if phase_t <= 0.0:
				if _swap_to == "rival":
					phase = "r_aim"
					rival_draw = 0.0
					rival_waited = 0.0
				else:
					phase = "aim"
					bot_cooldown = 6
					bot_waits = 0
		"r_aim":
			rival_draw = minf(1.0, rival_draw + delta / 0.62)
			rival_waited += delta
			# steadier rivals hold the draw until the shield clears
			# the gold; a novice looses whenever he is ready
			var shield_blocks: bool = _shield_active() \
				and absf(_shield_y(clock + 0.62) - _target().y) < 78.0
			var patient: bool = level >= 2 and shield_blocks \
				and rival_waited < 2.1
			if rival_draw >= 1.0 and not patient:
				_rival_loose()
		_:
			pass

func _step_arrow(delta: float) -> void:
	var steps := 5
	for s in steps:
		if arrow.is_empty():
			return
		var dt := delta / float(steps)
		var p: Vector2 = arrow["p"]
		var v: Vector2 = arrow["v"]
		v.y += GRAV * dt
		p += v * dt
		arrow["p"] = p
		arrow["v"] = v
		var who: String = str(arrow["who"])
		# the sliding shield hangs in front of the face
		if _shield_active() and _shield_rect(clock).has_point(p):
			arrow.clear()
			debris = {"p": p, "v": Vector2(-300.0, -190.0),
				"spin": v.angle(), "t": 1.15}
			burst(p, Color(1.0, 0.85, 0.40), 16, 300.0)
			sfx("hit", 1.65)
			buzz(38)
			do_shake(3.5)
			_resolve(who, 0, true)
			return
		# target plane
		if p.x >= _target().x - 4.0 and v.x > 0.0:
			var dy: float = p.y - _target().y
			arrow.clear()
			if absf(dy) <= TARGET_R:
				stuck.append({"dy": dy, "who": who, "idx": stuck.size()})
				burst(Vector2(_target().x, p.y), Color(0.92, 0.84, 0.62),
					10, 170.0)
				sfx("hit", 0.8)
			else:
				sfx("fail", 1.1)
			_resolve(who, _ring_points(dy), false)
			return
		if p.y >= _ground_y() + 2.0:
			arrow.clear()
			burst(p, Color(0.75, 0.66, 0.50), 8, 140.0)
			sfx("fail", 1.15)
			_resolve(who, 0, false)
			return
		if p.x > W() + 40.0 or p.y < -200.0:
			arrow.clear()
			_resolve(who, 0, false)
			return

func _resolve(who: String, pts: int, clanged: bool) -> void:
	var label := _ring_label(pts)
	if clanged:
		label = "Clang! Off the shield"
	if who == "you":
		you_pts += pts
		if pts == 10:
			you_bulls += 1
		if pts > 0:
			add_score(pts * 10, _target() + Vector2(0, -TARGET_R - 42.0),
				Color(1.0, 0.86, 0.36) if pts >= 8 else Color.WHITE)
			sfx("success" if pts >= 8 else "collect",
				0.95 + float(pts) * 0.02)
			buzz(26 if pts >= 8 else 16)
		last_result = "You: %s (%d)" % [label, pts]
		msg = "%s — %d points. %s to answer…" % [label, pts, rival_short]
		msg_t = 1.9
		phase = "beat"
		phase_t = 0.38
		beat_next = "swap"
		_swap_to = "rival"
	else:
		rival_pts += pts
		if pts == 10:
			rival_bulls += 1
		if pts > 0:
			popup(_target() + Vector2(0, TARGET_R + 46.0),
				"%s +%d" % [rival_short, pts], Color(0.62, 0.92, 0.95))
			sfx("pop", 0.8 + float(pts) * 0.015)
		last_result = "%s: %s (%d)" % [rival_short, label, pts]
		var lead := "Level pegging"
		if you_pts > rival_pts:
			lead = "You lead by %d" % (you_pts - rival_pts)
		elif rival_pts > you_pts:
			lead = "%s leads by %d" % [rival_short, rival_pts - you_pts]
		msg = "%s scores %d — %s" % [rival_short, pts, lead]
		msg_t = 1.9
		_after_round()
	_round_save()

var _swap_to: String = "rival"

func _after_round() -> void:
	var decided := false
	if round_no >= rounds_total and you_pts != rival_pts:
		decided = true
	if round_no >= rounds_total + 4:
		decided = true
	if decided:
		_swap_to = "you"
		var win := you_pts > rival_pts \
			or (you_pts == rival_pts and you_bulls >= rival_bulls)
		end_win = win
		end_t = 1.6
		phase = "end"
		if win:
			var bonus: int = 250 + maxi(you_pts - rival_pts, 0) * 30
			add_score(bonus, Vector2(W() * 0.5, 320.0), Color(1.0, 0.88, 0.42))
			msg = "★ Match won %d–%d!" % [you_pts, rival_pts]
			sfx("levelup", 1.0)
			buzz(55)
			burst(Vector2(W() * 0.5, 300.0), accent2(), 34, 360.0)
		else:
			msg = "%s wins %d–%d" % [rival_name, rival_pts, you_pts]
			sfx("gameover", 0.9)
		msg_t = 2.4
		_round_save()  # end-beat checkpoint (bonus already in score)
		return
	round_no += 1
	if round_no == rounds_total + 1:
		msg = "Tied %d–%d — shoot-off!" % [you_pts, rival_pts]
		msg_t = 2.2
		sfx("select", 1.1)
	elif round_no == shield_from:
		msg = "The shield joins the lists!"
		msg_t = 2.2
		sfx("select", 0.9)
	phase = "beat"
	phase_t = 0.42
	beat_next = "swap"
	_swap_to = "you"
	_round_save()

func _rival_loose() -> void:
	# pick a landing spot from his skill spread, then solve the loose
	var g: float = (shot_rng.randf() + shot_rng.randf() + shot_rng.randf()
		- 1.5) / 1.5
	var want_dy: float = clampf(g * rival_sigma * 1.85, -196.0, 196.0)
	var power := 1240.0
	var lo := -0.62
	var hi := 0.22
	for i in 20:
		var mid := (lo + hi) * 0.5
		var dy := _sim_dy(mid, power)
		if dy < want_dy:
			lo = mid
		else:
			hi = mid
	var ang := (lo + hi) * 0.5
	rival_angle = ang
	_loose("rival", Vector2(cos(ang), sin(ang)) * power)

func _sim_dy(ang: float, power: float) -> float:
	# landing offset from target centre for a loose from the mark;
	# 999 if it falls short into the ground
	var p: Vector2 = _bow_of(_mark()) + Vector2(cos(ang), sin(ang)) * 40.0
	var v := Vector2(cos(ang), sin(ang)) * power
	var dt := 1.0 / 120.0
	for step in 240:
		v.y += GRAV * dt
		p += v * dt
		if p.x >= _target().x - 4.0:
			return p.y - _target().y
		if p.y >= _ground_y() + 2.0:
			return 999.0
	return 999.0

func hud_text() -> String:
	if round_no > rounds_total:
		return "S-off • %d–%d" % [you_pts, rival_pts]
	return "Rd %d/%d • %d–%d" % [round_no, rounds_total, you_pts, rival_pts]

# ---------------------------------------------------------------- drawing
func _draw_arrow(c: Control, p: Vector2, angle: float, fletch: Color,
		scale_f: float = 1.0) -> void:
	var d := Vector2(cos(angle), sin(angle))
	var n := d.rotated(PI / 2.0)
	var L := 46.0 * scale_f
	c.draw_line(p - d * L, p + d * L * 0.62, Color(0.62, 0.44, 0.26),
		5.0 * scale_f, true)
	c.draw_polygon(PackedVector2Array([p + d * L,
		p + d * L * 0.58 + n * 7.0 * scale_f,
		p + d * L * 0.58 - n * 7.0 * scale_f]),
		PackedColorArray([Color(0.90, 0.92, 0.96)]))
	c.draw_polygon(PackedVector2Array([p - d * L,
		p - d * L * 0.62 + n * 14.0 * scale_f, p - d * L * 0.42]),
		PackedColorArray([fletch]))
	c.draw_polygon(PackedVector2Array([p - d * L,
		p - d * L * 0.62 - n * 14.0 * scale_f, p - d * L * 0.42]),
		PackedColorArray([fletch.lightened(0.32)]))

func _archer_feet(who: String) -> Vector2:
	# archers swap places between turns; lerp during the swap phase
	var you_at_mark: bool = phase in ["aim", "p_fly"] \
		or (phase == "beat" and _swap_to == "rival") \
		or (phase == "end")
	if phase == "swap":
		var t: float = clampf(1.0 - phase_t / 0.45, 0.0, 1.0)
		t = t * t * (3.0 - 2.0 * t)
		if _swap_to == "rival":
			return _mark().lerp(_wait_spot(), t) if who == "you" \
				else _wait_spot().lerp(_mark(), t)
		else:
			return _wait_spot().lerp(_mark(), t) if who == "you" \
				else _mark().lerp(_wait_spot(), t)
	if you_at_mark:
		return _mark() if who == "you" else _wait_spot()
	return _wait_spot() if who == "you" else _mark()

func _draw_archer(c: Control, feet: Vector2, tunic: Color, trim: Color,
		bow_ang: float, draw_amt: float, nocked: bool, helmet: bool,
		phase_off: float) -> void:
	var bob: float = sin(clock * 2.1 + phase_off) * 2.0
	var hip := feet + Vector2(0, -92 + bob)
	var shoulder := feet + Vector2(2, -156 + bob)
	c.draw_circle(feet + Vector2(2, 8), 46, Color(0, 0, 0, 0.20))
	# legs and boots
	c.draw_line(hip, feet + Vector2(-26, -4), Color(0.30, 0.24, 0.20), 17.0, true)
	c.draw_line(hip, feet + Vector2(30, -4), Color(0.34, 0.27, 0.22), 17.0, true)
	rrect(c, Rect2(feet + Vector2(-46, -12), Vector2(36, 13)), 6,
		Color(0.22, 0.16, 0.12))
	rrect(c, Rect2(feet + Vector2(16, -12), Vector2(38, 13)), 6,
		Color(0.22, 0.16, 0.12))
	# tunic with skirt, belt and trim
	c.draw_polygon(PackedVector2Array([
		shoulder + Vector2(-24, -6), shoulder + Vector2(26, -6),
		hip + Vector2(30, 34), hip + Vector2(-30, 34)]),
		PackedColorArray([tunic]))
	c.draw_polygon(PackedVector2Array([
		shoulder + Vector2(2, -6), shoulder + Vector2(26, -6),
		hip + Vector2(30, 34), hip + Vector2(4, 34)]),
		PackedColorArray([tunic.darkened(0.14)]))
	c.draw_rect(Rect2(hip + Vector2(-27, -8), Vector2(56, 13)),
		Color(0.36, 0.24, 0.14))
	c.draw_rect(Rect2(hip + Vector2(-6, -8), Vector2(13, 13)), trim)
	c.draw_line(shoulder + Vector2(-22, 2), shoulder + Vector2(24, 2),
		trim, 6.0, true)
	# quiver on the back
	c.draw_line(shoulder + Vector2(-26, -8), hip + Vector2(-34, 22),
		Color(0.48, 0.33, 0.20), 17.0, true)
	for qi in 3:
		_draw_arrow(c, shoulder + Vector2(-34 + qi * 8, -26), -1.25,
			trim, 0.62)
	# head: skin, hair or helmet with plume
	var head := shoulder + Vector2(4, -34)
	c.draw_circle(head, 25, Color(0.97, 0.79, 0.62))
	c.draw_circle(head + Vector2(13, -3), 3.8, Color(0.16, 0.13, 0.12))
	c.draw_arc(head + Vector2(10, 7), 7.5, 0.3, 2.3, 10,
		Color(0.62, 0.36, 0.26), 3.2, true)
	if helmet:
		c.draw_arc(head + Vector2(0, -3), 26, PI * 0.95, TAU * 1.02, 20,
			Color(0.62, 0.66, 0.72), 15.0, true)
		c.draw_line(head + Vector2(-26, -6), head + Vector2(27, -6),
			Color(0.50, 0.54, 0.60), 6.0, true)
		var plume := PackedVector2Array()
		for k in 9:
			var t: float = float(k) / 8.0
			plume.append(head + Vector2(6.0 - t * 44.0,
				-30.0 - sin(t * PI) * 13.0 + sin(clock * 5.0 + t * 4.0) * 2.0))
		c.draw_polyline(plume, trim, 9.0, true)
	else:
		c.draw_arc(head + Vector2(-2, -6), 24, PI * 0.9, TAU * 1.05, 18,
			Color(0.34, 0.22, 0.14), 14.0, true)
		c.draw_line(head + Vector2(-20, -16), head + Vector2(24, -20),
			trim, 7.0, true)
	# bow arm reaching to the grip, draw arm pulling the string
	var grip := _bow_of(feet) + Vector2(0, bob)
	c.draw_line(shoulder + Vector2(10, 6), grip, Color(0.97, 0.79, 0.62), 14.0, true)
	c.draw_line(shoulder + Vector2(10, 6),
		shoulder.lerp(grip, 0.45), tunic.darkened(0.08), 17.0, true)
	var dirv := Vector2(cos(bow_ang), sin(bow_ang))
	var perp := dirv.rotated(PI / 2.0)
	var top: Vector2 = grip + perp * -90.0 + dirv * 11.0
	var bot: Vector2 = grip + perp * 90.0 + dirv * 11.0
	var bow_pts := PackedVector2Array()
	for i in 17:
		var t: float = float(i) / 16.0
		var a: float = lerpf(-1.22, 1.22, t)
		var local := Vector2(cos(a) * 30.0, sin(a) * 96.0)
		bow_pts.append(grip + dirv * local.x + perp * local.y)
	c.draw_polyline(bow_pts, Color(0.52, 0.34, 0.18), 8.0, true)
	var nock: Vector2 = grip - dirv * (6.0 + draw_amt * 52.0)
	c.draw_line(top, nock, Color(1, 1, 1, 0.85), 2.5, true)
	c.draw_line(bot, nock, Color(1, 1, 1, 0.85), 2.5, true)
	var elbow: Vector2 = shoulder + Vector2(-16, 16) \
		- dirv * draw_amt * 30.0 + Vector2(0, draw_amt * 10.0)
	c.draw_line(shoulder + Vector2(-4, 8), elbow, tunic.darkened(0.08), 15.0, true)
	c.draw_line(elbow, nock, Color(0.97, 0.79, 0.62), 12.0, true)
	if nocked:
		_draw_arrow(c, nock + dirv * 44.0, bow_ang, trim, 0.95)

func draw_game(c: Control) -> void:
	var gy := _ground_y()
	var tp := _target()
	# low sun and drifting clouds
	var sun := Vector2(248.0, 138.0)
	c.draw_circle(sun, 74.0, Color(1.0, 0.72, 0.42, 0.30))
	c.draw_circle(sun, 46.0, Color(1.0, 0.80, 0.50))
	for i in 4:
		var cx: float = 180.0 + float(i) * 300.0 \
			+ sin(clock * 0.14 + float(i) * 1.9) * 20.0
		var cy: float = 66.0 + float(i % 2) * 36.0
		c.draw_circle(Vector2(cx, cy), 27, Color(1, 0.92, 0.88, 0.55))
		c.draw_circle(Vector2(cx + 33, cy + 8), 20, Color(1, 0.92, 0.88, 0.55))
		c.draw_circle(Vector2(cx - 33, cy + 9), 18, Color(1, 0.92, 0.88, 0.55))
	# distant castle silhouette with pennants, left horizon
	var sil := Color(0.20, 0.20, 0.34, 0.85)
	c.draw_rect(Rect2(300, 300, 210, gy - 300), sil)
	c.draw_rect(Rect2(282, 238, 58, gy - 238), sil)
	c.draw_rect(Rect2(486, 262, 54, gy - 262), sil)
	for i in 7:
		c.draw_rect(Rect2(304 + i * 30, 282, 18, 22), sil)
	c.draw_polygon(PackedVector2Array([Vector2(282, 238), Vector2(311, 196),
		Vector2(340, 238)]), PackedColorArray([Color(0.36, 0.20, 0.26, 0.9)]))
	c.draw_polygon(PackedVector2Array([Vector2(486, 262), Vector2(513, 224),
		Vector2(540, 262)]), PackedColorArray([Color(0.36, 0.20, 0.26, 0.9)]))
	for i in 5:
		var wx: float = 330.0 + float(i % 3) * 62.0
		var wy: float = 356.0 + float(i / 3) * 84.0
		rrect(c, Rect2(wx, wy, 15, 24), 7, Color(1.0, 0.78, 0.42, 0.9))
	var flag_wave: float = sin(clock * 6.0) * 4.0
	c.draw_line(Vector2(311, 196), Vector2(311, 158), sil, 4.0, true)
	c.draw_polygon(PackedVector2Array([Vector2(311, 158),
		Vector2(311 + 40, 166 + flag_wave), Vector2(311, 176)]),
		PackedColorArray([accent()]))
	# main keep wall behind the target
	var wall := Rect2(866, 168, W() - 866, gy - 168)
	c.draw_rect(wall, Color(0.52, 0.50, 0.52))
	for row in 9:
		var ry: float = wall.position.y + float(row) * 50.0
		c.draw_line(Vector2(wall.position.x, ry), Vector2(W(), ry),
			Color(0.42, 0.40, 0.43), 3.0, true)
		for col_i in 5:
			var bx: float = wall.position.x + 44.0 + float(col_i) * 84.0 \
				+ float(row % 2) * 42.0
			c.draw_line(Vector2(bx, ry), Vector2(bx, ry + 50.0),
				Color(0.44, 0.42, 0.45), 3.0, true)
	for i in 6:
		c.draw_rect(Rect2(874 + i * 68, 132, 42, 40), Color(0.56, 0.54, 0.56))
		c.draw_rect(Rect2(874 + i * 68, 132, 42, 9), Color(0.64, 0.62, 0.64))
	c.draw_rect(Rect2(866, 168, W() - 866, 10), Color(0.62, 0.60, 0.62))
	# heraldic banners either side of the target
	for bi in 2:
		var bx2: float = 884.0 if bi == 0 else 1208.0
		var bcol: Color = accent() if bi == 0 else rival_tunic
		var sway: float = sin(clock * 2.4 + float(bi) * 2.0) * 3.0
		c.draw_line(Vector2(bx2 - 26, 196), Vector2(bx2 + 26, 196),
			Color(0.36, 0.26, 0.16), 6.0, true)
		c.draw_polygon(PackedVector2Array([
			Vector2(bx2 - 24, 198), Vector2(bx2 + 24, 198),
			Vector2(bx2 + 24 + sway, 330), Vector2(bx2 + sway, 306),
			Vector2(bx2 - 24 + sway, 330)]), PackedColorArray([bcol]))
		c.draw_circle(Vector2(bx2 + sway * 0.5, 248), 15,
			Color(0.97, 0.94, 0.88))
		c.draw_circle(Vector2(bx2 + sway * 0.5, 248), 8, accent2())
	# courtyard ground: paving with a grass lists strip
	c.draw_rect(Rect2(0, gy, W(), H() - gy), Color(0.46, 0.40, 0.34))
	c.draw_rect(Rect2(0, gy, W(), 8), Color(0.58, 0.52, 0.44))
	for i in 13:
		c.draw_line(Vector2(float(i) * 104.0, gy + 10),
			Vector2(float(i) * 104.0 - 26.0, H()), Color(0.38, 0.33, 0.28), 3.0, true)
	c.draw_rect(Rect2(120, gy - 6, 760, 12), Color(0.36, 0.58, 0.34))
	c.draw_rect(Rect2(120, gy - 6, 760, 4), Color(0.46, 0.70, 0.42))
	# crowd behind a rope fence along the lists
	c.draw_line(Vector2(360, gy - 34), Vector2(852, gy - 34),
		Color(0.72, 0.60, 0.40), 4.0, true)
	for i in 12:
		var hx: float = 384.0 + float(i) * 41.0
		var hop: float = absf(sin(clock * 3.2 + float(i) * 1.37)) * 5.0
		c.draw_circle(Vector2(hx, gy - 52 - hop), 13,
			Color(0.24, 0.20, 0.28, 0.9))
		c.draw_rect(Rect2(hx - 14, gy - 42 - hop, 28, 42),
			Color(0.28, 0.23, 0.33, 0.9))
	# target stand, straw boss and rings with values
	c.draw_circle(Vector2(tp.x, gy + 12), 96, Color(0, 0, 0, 0.18))
	c.draw_line(tp + Vector2(-52, 96), Vector2(tp.x - 92, gy + 4),
		Color(0.42, 0.30, 0.18), 13.0, true)
	c.draw_line(tp + Vector2(52, 96), Vector2(tp.x + 92, gy + 4),
		Color(0.42, 0.30, 0.18), 13.0, true)
	c.draw_line(tp + Vector2(-70, 138), tp + Vector2(70, 138),
		Color(0.48, 0.35, 0.21), 9.0, true)
	c.draw_circle(tp + Vector2(5, 7), TARGET_R + 9, Color(0, 0, 0, 0.22))
	# ring colours outer->inner; values rise to the gold centre
	var rings: Array = [
		[1.0, Color(0.96, 0.94, 0.90), "2"],
		[0.77, Color(0.30, 0.52, 0.85), "4"],
		[0.57, Color(0.85, 0.26, 0.24), "6"],
		[0.365, Color(0.96, 0.94, 0.90), "8"],
		[0.165, Color(1.0, 0.80, 0.30), "10"],
	]
	for ring in rings:
		c.draw_circle(tp, TARGET_R * float(ring[0]), ring[1])
		c.draw_arc(tp, TARGET_R * float(ring[0]), 0, TAU, 56,
			Color(0.30, 0.26, 0.22, 0.55), 3.0, true)
	c.draw_circle(tp, 7, Color(0.55, 0.36, 0.14))
	for ri in rings.size():
		var rr: float = TARGET_R * float(rings[ri][0])
		var lab_r: float = rr - 17.0 if ri < 4 else 0.0
		if ri < 4:
			var lab_p: Vector2 = tp + Vector2(lab_r * 0.72, -lab_r * 0.72)
			c.draw_circle(lab_p, 16.0, Color(0, 0, 0, 0.62))
			dtext(c, str(rings[ri][2]), lab_p, 25, Color.WHITE)
	# stuck arrows: crimson fletching yours, rival colour his
	for st in stuck:
		var idx: int = int(st["idx"])
		var jx: float = float((idx * 37) % 45) - 22.0
		var lp := Vector2(tp.x + jx, tp.y + float(st["dy"]))
		var droop: float = 0.30 + float(idx % 3) * 0.05
		var fcol: Color = accent() if str(st["who"]) == "you" else rival_trim
		_draw_arrow(c, lp - Vector2(cos(droop), sin(droop)) * 42.0,
			droop, fcol, 0.92)
	# the sliding shield on its chains and beam
	if _shield_active():
		var sr := _shield_rect(clock)
		var sc := sr.get_center()
		c.draw_rect(Rect2(tp.x - 140, 148, 180, 14), Color(0.40, 0.29, 0.17))
		for chain_x in [sc.x - 30.0, sc.x + 30.0]:
			var ly: float = 162.0
			while ly < sr.position.y:
				c.draw_arc(Vector2(chain_x, ly + 7), 6.5, 0, TAU, 10,
					Color(0.30, 0.30, 0.34), 3.0, true)
				ly += 15.0
		var shield_pts := PackedVector2Array([
			sr.position + Vector2(4, 6), sr.position + Vector2(88, 6),
			sr.position + Vector2(88, 74), sc + Vector2(0, 64),
			sr.position + Vector2(4, 74)])
		c.draw_polygon(shield_pts, PackedColorArray([Color(0.58, 0.62, 0.70)]))
		var inner_pts := PackedVector2Array([
			sr.position + Vector2(14, 15), sr.position + Vector2(78, 15),
			sr.position + Vector2(78, 70), sc + Vector2(0, 52),
			sr.position + Vector2(14, 70)])
		c.draw_polygon(inner_pts, PackedColorArray([Color(0.24, 0.30, 0.52)]))
		c.draw_polygon(star_points(sc + Vector2(0, -8), 26.0, 11.0),
			PackedColorArray([accent2()]))
		c.draw_polyline(PackedVector2Array([shield_pts[0], shield_pts[1],
			shield_pts[2], shield_pts[3], shield_pts[4], shield_pts[0]]),
			Color(0.34, 0.37, 0.44), 6.0, true)
		for rivet in [Vector2(14, 16), Vector2(78, 16), Vector2(14, 66),
				Vector2(78, 66)]:
			c.draw_circle(sr.position + rivet, 5.0, Color(0.82, 0.85, 0.90))
	# torches flanking the target
	for ti in 2:
		var tx: float = 890.0 if ti == 0 else 1216.0
		c.draw_line(Vector2(tx, gy), Vector2(tx, gy - 96),
			Color(0.36, 0.26, 0.16), 10.0, true)
		var fl: float = sin(clock * 11.0 + float(ti) * 2.4) * 4.0
		c.draw_circle(Vector2(tx, gy - 112), 26, Color(1.0, 0.62, 0.25, 0.30))
		c.draw_polygon(PackedVector2Array([
			Vector2(tx - 11, gy - 96), Vector2(tx + fl, gy - 138),
			Vector2(tx + 11, gy - 96)]),
			PackedColorArray([Color(1.0, 0.66, 0.28)]))
		c.draw_polygon(PackedVector2Array([
			Vector2(tx - 6, gy - 96), Vector2(tx + fl * 0.6, gy - 122),
			Vector2(tx + 6, gy - 96)]),
			PackedColorArray([Color(1.0, 0.88, 0.48)]))
	# archers: waiting one first so the shooter stands in front
	var you_feet := _archer_feet("you")
	var rival_feet := _archer_feet("rival")
	var you_ang := -0.12
	var you_draw := 0.0
	if aiming:
		var pull := aim_from - aim_to
		if pull.length() > 8.0:
			you_ang = pull.angle()
		you_draw = clampf(pull.length() / 290.0, 0.0, 1.0)
	var rival_ang := -0.12
	if phase == "r_aim":
		rival_ang = lerpf(-0.55, -0.16, rival_draw) \
			+ sin(clock * 26.0) * 0.004 * rival_draw
	elif phase == "r_fly":
		rival_ang = rival_angle
	var order: Array = ["rival", "you"] if you_feet.x >= rival_feet.x \
		else ["you", "rival"]
	for who in order:
		if who == "you":
			_draw_archer(c, you_feet, accent(), accent2(), you_ang, you_draw,
				phase == "aim", false, 0.0)
		else:
			_draw_archer(c, rival_feet, rival_tunic, rival_trim, rival_ang,
				rival_draw if phase == "r_aim" else 0.0,
				phase == "r_aim", level >= 3, 2.2)
	# name plates under the archers
	rrect(c, Rect2(you_feet + Vector2(-52, 2), Vector2(104, 34)), 17,
		Color(0, 0, 0, 0.45))
	dtext(c, "YOU", you_feet + Vector2(0, 20), 26, Color.WHITE)
	rrect(c, Rect2(rival_feet + Vector2(-62, 2), Vector2(124, 34)), 17,
		Color(0, 0, 0, 0.45))
	dtext(c, rival_short.to_upper(), rival_feet + Vector2(0, 20), 26,
		Color(0.75, 0.95, 0.97))
	# aim guide and power bar
	if aiming and phase == "aim":
		var pull2 := aim_from - aim_to
		var power := clampf(pull2.length() * 5.2, 320.0, 1520.0)
		var dirv := pull2.normalized()
		if dirv.x < 0.15:
			dirv.x = 0.15
			dirv = dirv.normalized()
		var p: Vector2 = _bow_of(you_feet) + dirv * 40.0
		var v: Vector2 = dirv * power
		for i in 18:
			var dt := 0.05
			v.y += GRAV * dt
			p += v * dt
			if p.y > gy or p.x > tp.x:
				break
			c.draw_circle(p, 5.5 - float(i) * 0.22,
				Color(1, 1, 1, 0.82 - float(i) * 0.04))
		rrect(c, Rect2(you_feet.x - 102, gy - 262, 204, 20), 10,
			Color(0, 0, 0, 0.45))
		rrect(c, Rect2(you_feet.x - 98, gy - 258,
			196.0 * power / 1520.0, 12), 6, accent())
	# flying and deflected arrows
	if not arrow.is_empty():
		var av: Vector2 = arrow["v"]
		var fcol2: Color = accent() if str(arrow["who"]) == "you" \
			else rival_trim
		_draw_arrow(c, arrow["p"], av.angle(), fcol2)
	if not debris.is_empty():
		_draw_arrow(c, debris["p"], float(debris["spin"]), accent())
	# scoreboard sign: stage, head-to-head score, round pips
	var sign := Rect2(W() / 2 - 262, 88, 524, 80)
	c.draw_line(sign.position + Vector2(60, 0), sign.position + Vector2(60, -26),
		Color(0.36, 0.26, 0.16), 7.0, true)
	c.draw_line(sign.position + Vector2(464, 0),
		sign.position + Vector2(464, -26), Color(0.36, 0.26, 0.16), 7.0, true)
	rrect(c, sign, 16, Color(0.30, 0.20, 0.13), Color(0.48, 0.34, 0.20), 5)
	dtext(c, stage_name.to_upper(), Vector2(W() / 2, 112), 27, accent2())
	dtext(c, "YOU %d — %d %s" % [you_pts, rival_pts, rival_short.to_upper()],
		Vector2(W() / 2, 146), 36, Color.WHITE)
	for i in rounds_total:
		var px: float = W() / 2 - float(rounds_total - 1) * 17.0 \
			+ float(i) * 34.0
		var done: bool = i < round_no - 1 or phase == "end"
		var current: bool = i == round_no - 1 and phase != "end"
		c.draw_circle(Vector2(px, 184), 9,
			accent2() if done else (Color.WHITE if current
				else Color(1, 1, 1, 0.35)))
		if current:
			c.draw_arc(Vector2(px, 184), 13.5, 0, TAU, 20, accent(), 3.5, true)
	if round_no > rounds_total:
		rrect(c, Rect2(W() / 2 - 105, 166, 210, 40), 20, Color(0, 0, 0, 0.55))
		dtext(c, "SHOOT-OFF", Vector2(W() / 2, 186), 27, Color(1.0, 0.62, 0.55))
	# message pill below the sign, clear of the target popup column
	if msg_t > 0.0 and msg != "":
		rrect(c, Rect2(W() / 2 - 340, 204, 680, 56), 28, Color(0, 0, 0, 0.50))
		dtext(c, msg, Vector2(W() / 2, 233), 31, Color(1.0, 0.97, 0.86))
	# bottom pills: round/shield state left, last result right
	rrect(c, Rect2(20, H() - 66, 384, 50), 25, Color(0, 0, 0, 0.42))
	var left_txt := "Round %d of %d" % [mini(round_no, rounds_total), rounds_total]
	if round_no > rounds_total:
		left_txt = "Shoot-off round"
	elif _shield_active():
		left_txt += " • shield up"
	elif round_no == shield_from - 1:
		left_txt += " • shield next"
	dtext(c, left_txt, Vector2(212, H() - 40), 26, Color.WHITE)
	rrect(c, Rect2(W() - 492, H() - 66, 472, 50), 25, Color(0, 0, 0, 0.42))
	dtext(c, last_result, Vector2(W() - 256, H() - 40), 25, Color.WHITE)

func _bot_shot_cost(ang: float, power: float) -> float:
	# simulate the loose with the shield moving during flight
	var p: Vector2 = _bow_of(_mark()) + Vector2(cos(ang), sin(ang)) * 40.0
	var v := Vector2(cos(ang), sin(ang)) * power
	var dt := 1.0 / 60.0
	for step in 150:
		v.y += GRAV * dt
		p += v * dt
		if _shield_active() \
				and _shield_rect(clock + float(step) * dt).has_point(p):
			return 500.0
		if p.x >= _target().x - 4.0:
			return absf(p.y - _target().y)
		if p.y >= _ground_y() + 2.0:
			return 700.0
	return 700.0

func selftest_step(_i: int) -> void:
	if phase != "aim" or aiming or end_t >= 0.0:
		return
	if bot_cooldown > 0:
		bot_cooldown -= 1
		return
	# search angle/power against the real flight and the moving shield;
	# if the shield owns the gold right now, hold and let it slide away
	var best_cost := 1e12
	var best_ang := -0.3
	var best_power := 1150.0
	var ang := -0.58
	while ang <= 0.16:
		var power := 760.0
		while power <= 1460.0:
			var cost := _bot_shot_cost(ang, power)
			if cost < best_cost:
				best_cost = cost
				best_ang = ang
				best_power = power
			power += 58.0
		ang += 0.024
	var rang := best_ang - 0.03
	while rang <= best_ang + 0.03:
		var rpower := best_power - 70.0
		while rpower <= best_power + 70.0:
			if rpower >= 400.0 and rpower <= 1500.0:
				var rcost := _bot_shot_cost(rang, rpower)
				if rcost < best_cost:
					best_cost = rcost
					best_ang = rang
					best_power = rpower
			rpower += 14.0
		rang += 0.006
	if best_cost > 60.0 and bot_waits < 5:
		bot_waits += 1
		bot_cooldown = 7
		return
	bot_cooldown = 6
	bot_waits = 0
	var pull := Vector2(cos(best_ang), sin(best_ang)) * (best_power / 5.2)
	press(_mark())
	drag(_mark() - pull, Vector2.ZERO)
	release(_mark() - pull)

# Menu motif (extracted verbatim from core draw_menu_art, "castlearchery" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	center.y += 30
	# tournament lists at dusk: two archers, ring target
	# on the keep wall, shield sliding across its face
	var cat_panel := Rect2(center + Vector2(-196, -152),
		Vector2(392, 304))
	rrect(c, cat_panel, 30, Color(0.23, 0.26, 0.42))
	c.draw_circle(center + Vector2(-142, -98), 34,
		Color(1.0, 0.72, 0.42, 0.35))
	c.draw_circle(center + Vector2(-142, -98), 21,
		Color(1.0, 0.80, 0.50))
	# distant tower silhouette with pennant
	c.draw_rect(Rect2(center + Vector2(-188, -58),
		Vector2(52, 162)), Color(0.17, 0.18, 0.31))
	c.draw_polygon(PackedVector2Array([
		center + Vector2(-192, -58), center + Vector2(-162, -96),
		center + Vector2(-132, -58)]),
		PackedColorArray([Color(0.34, 0.19, 0.25)]))
	c.draw_line(center + Vector2(-162, -96),
		center + Vector2(-162, -122), Color(0.17, 0.18, 0.31), 3.5, true)
	c.draw_polygon(PackedVector2Array([
		center + Vector2(-162, -122),
		center + Vector2(-128, -115 + sin(time_alive * 6.0) * 3.0),
		center + Vector2(-162, -106)]),
		PackedColorArray([accent()]))
	rrect(c, Rect2(center + Vector2(-170, -34), Vector2(13, 20)),
		6, Color(1.0, 0.78, 0.42))
	# keep wall behind the target, battlements and banner
	c.draw_rect(Rect2(center + Vector2(74, -96), Vector2(122, 200)),
		Color(0.52, 0.50, 0.52))
	for cat_k in 4:
		c.draw_rect(Rect2(center + Vector2(80 + cat_k * 30, -118),
			Vector2(20, 24)), Color(0.56, 0.54, 0.56))
	for cat_row in 4:
		c.draw_line(center + Vector2(74, -52 + cat_row * 42),
			center + Vector2(196, -52 + cat_row * 42),
			Color(0.43, 0.41, 0.44), 3.0, true)
	var cat_sway: float = sin(time_alive * 2.4) * 2.5
	c.draw_polygon(PackedVector2Array([
		center + Vector2(168, -88), center + Vector2(192, -88),
		center + Vector2(192 + cat_sway, -22),
		center + Vector2(180 + cat_sway, -34),
		center + Vector2(168 + cat_sway, -22)]),
		PackedColorArray([Color(0.12, 0.46, 0.50)]))
	c.draw_circle(center + Vector2(180 + cat_sway * 0.5, -62), 8,
		Color(0.97, 0.94, 0.88))
	# courtyard ground and grass lists strip
	rrect(c, Rect2(center + Vector2(-196, 104), Vector2(392, 48)),
		30, Color(0.46, 0.40, 0.34))
	c.draw_rect(Rect2(center + Vector2(-196, 104), Vector2(392, 26)),
		Color(0.46, 0.40, 0.34))
	c.draw_rect(Rect2(center + Vector2(-196, 104), Vector2(392, 6)),
		Color(0.58, 0.52, 0.44))
	c.draw_rect(Rect2(center + Vector2(-180, 100), Vector2(250, 8)),
		Color(0.36, 0.58, 0.34))
	# ring target on its stand, values rising to the gold
	var cat_tp: Vector2 = center + Vector2(112, 2)
	c.draw_line(cat_tp + Vector2(-30, 52),
		center + Vector2(58, 106), Color(0.42, 0.30, 0.18), 8.0, true)
	c.draw_line(cat_tp + Vector2(30, 52),
		center + Vector2(166, 106), Color(0.42, 0.30, 0.18), 8.0, true)
	var cat_rings: Array = [
		[74.0, Color(0.96, 0.94, 0.90)],
		[57.0, Color(0.30, 0.52, 0.85)],
		[42.0, Color(0.85, 0.26, 0.24)],
		[27.0, Color(0.96, 0.94, 0.90)],
		[12.0, Color(1.0, 0.80, 0.30)],
	]
	for cat_ring in cat_rings:
		c.draw_circle(cat_tp, float(cat_ring[0]), cat_ring[1])
		c.draw_arc(cat_tp, float(cat_ring[0]), 0, TAU, 44,
			Color(0.30, 0.26, 0.22, 0.55), 2.5, true)
	c.draw_circle(cat_tp, 4, Color(0.55, 0.36, 0.14))
	# stuck arrows: crimson yours, teal-trimmed the rival's
	var cat_stuck: Array = [[-40.0, 0], [-9.0, 1], [20.0, 0],
		[46.0, 1]]
	for cat_si in cat_stuck.size():
		var cat_dy: float = float(cat_stuck[cat_si][0])
		var cat_fcol: Color = accent() \
			if int(cat_stuck[cat_si][1]) == 0 \
			else Color(0.35, 0.85, 0.88)
		var cat_lp: Vector2 = cat_tp + Vector2(
			float((cat_si * 23) % 25) - 12.0, cat_dy)
		var cat_dir := Vector2(cos(0.32), sin(0.32))
		c.draw_line(cat_lp - cat_dir * 62.0, cat_lp,
			Color(0.62, 0.44, 0.26), 4.0, true)
		c.draw_polygon(PackedVector2Array([
			cat_lp - cat_dir * 62.0,
			cat_lp - cat_dir * 44.0 + Vector2(4, -11),
			cat_lp - cat_dir * 38.0]),
			PackedColorArray([cat_fcol]))
		c.draw_polygon(PackedVector2Array([
			cat_lp - cat_dir * 62.0,
			cat_lp - cat_dir * 44.0 + Vector2(-4, 11),
			cat_lp - cat_dir * 38.0]),
			PackedColorArray([cat_fcol.lightened(0.3)]))
	# the sliding shield on chains from a beam
	var cat_sy: float = 2.0 + sin(time_alive * 1.15) * 42.0
	var cat_sc: Vector2 = center + Vector2(58, cat_sy)
	c.draw_rect(Rect2(center + Vector2(16, -104), Vector2(96, 10)),
		Color(0.40, 0.29, 0.17))
	for cat_cx in [cat_sc.x - 17.0, cat_sc.x + 17.0]:
		var cat_ly: float = center.y - 94.0
		while cat_ly < cat_sc.y - 36.0:
			c.draw_arc(Vector2(cat_cx, cat_ly + 5), 4.5, 0, TAU, 8,
				Color(0.30, 0.30, 0.34), 2.5, true)
			cat_ly += 11.0
	var cat_shield := PackedVector2Array([
		cat_sc + Vector2(-26, -36), cat_sc + Vector2(26, -36),
		cat_sc + Vector2(26, 14), cat_sc + Vector2(0, 38),
		cat_sc + Vector2(-26, 14)])
	c.draw_polygon(cat_shield,
		PackedColorArray([Color(0.58, 0.62, 0.70)]))
	var cat_inner := PackedVector2Array([
		cat_sc + Vector2(-18, -28), cat_sc + Vector2(18, -28),
		cat_sc + Vector2(18, 11), cat_sc + Vector2(0, 28),
		cat_sc + Vector2(-18, 11)])
	c.draw_polygon(cat_inner,
		PackedColorArray([Color(0.24, 0.30, 0.52)]))
	c.draw_polygon(star_points(cat_sc + Vector2(0, -6), 15.0, 6.5),
		PackedColorArray([accent2()]))
	c.draw_polyline(PackedVector2Array([cat_shield[0],
		cat_shield[1], cat_shield[2], cat_shield[3], cat_shield[4],
		cat_shield[0]]), Color(0.34, 0.37, 0.44), 4.0, true)
	# the two archers: rival waiting behind, you on the mark
	var cat_archers: Array = [
		[Vector2(-140, 104), Color(0.12, 0.46, 0.50),
			Color(0.35, 0.85, 0.88), -0.10, 0.82],
		[Vector2(-72, 108), accent(), accent2(), -0.34, 1.0],
	]
	for cat_ai in cat_archers.size():
		var cat_feet: Vector2 = center \
			+ (cat_archers[cat_ai][0] as Vector2)
		var cat_tunic: Color = cat_archers[cat_ai][1]
		var cat_trim: Color = cat_archers[cat_ai][2]
		var cat_ang: float = float(cat_archers[cat_ai][3])
		var cat_sc2: float = float(cat_archers[cat_ai][4])
		var cat_hip: Vector2 = cat_feet + Vector2(0, -52) * cat_sc2
		var cat_sh: Vector2 = cat_feet + Vector2(1, -88) * cat_sc2
		c.draw_circle(cat_feet + Vector2(1, 4), 26.0 * cat_sc2,
			Color(0, 0, 0, 0.20))
		c.draw_line(cat_hip, cat_feet + Vector2(-15, -2) * cat_sc2,
			Color(0.30, 0.24, 0.20), 10.0 * cat_sc2, true)
		c.draw_line(cat_hip, cat_feet + Vector2(17, -2) * cat_sc2,
			Color(0.34, 0.27, 0.22), 10.0 * cat_sc2, true)
		c.draw_polygon(PackedVector2Array([
			cat_sh + Vector2(-14, -3) * cat_sc2,
			cat_sh + Vector2(15, -3) * cat_sc2,
			cat_hip + Vector2(17, 19) * cat_sc2,
			cat_hip + Vector2(-17, 19) * cat_sc2]),
			PackedColorArray([cat_tunic]))
		c.draw_rect(Rect2(cat_hip + Vector2(-15, -5) * cat_sc2,
			Vector2(32, 8) * cat_sc2), Color(0.36, 0.24, 0.14))
		var cat_head: Vector2 = cat_sh + Vector2(2, -19) * cat_sc2
		c.draw_circle(cat_head, 14.0 * cat_sc2,
			Color(0.97, 0.79, 0.62))
		c.draw_arc(cat_head + Vector2(-1, -3) * cat_sc2,
			13.0 * cat_sc2, PI * 0.9, TAU * 1.05, 14,
			Color(0.34, 0.22, 0.14), 8.0 * cat_sc2, true)
		c.draw_line(cat_head + Vector2(-11, -9) * cat_sc2,
			cat_head + Vector2(13, -11) * cat_sc2, cat_trim,
			4.5 * cat_sc2, true)
		var cat_grip: Vector2 = cat_feet \
			+ Vector2(26, -82) * cat_sc2
		c.draw_line(cat_sh + Vector2(6, 3) * cat_sc2, cat_grip,
			Color(0.97, 0.79, 0.62), 8.0 * cat_sc2, true)
		var cat_dirv := Vector2(cos(cat_ang), sin(cat_ang))
		var cat_perp := cat_dirv.rotated(PI / 2.0)
		var cat_bow := PackedVector2Array()
		for cat_bi in 13:
			var cat_bt: float = float(cat_bi) / 12.0
			var cat_ba: float = lerpf(-1.22, 1.22, cat_bt)
			var cat_local := Vector2(cos(cat_ba) * 17.0,
				sin(cat_ba) * 54.0) * cat_sc2
			cat_bow.append(cat_grip + cat_dirv * cat_local.x
				+ cat_perp * cat_local.y)
		c.draw_polyline(cat_bow, Color(0.52, 0.34, 0.18),
			5.0 * cat_sc2, true)
		var cat_nock: Vector2 = cat_grip - cat_dirv * 26.0 * cat_sc2
		c.draw_line(cat_bow[0], cat_nock, Color(1, 1, 1, 0.85), 2.0, true)
		c.draw_line(cat_bow[12], cat_nock, Color(1, 1, 1, 0.85), 2.0, true)
		c.draw_line(cat_sh + Vector2(-3, 5) * cat_sc2, cat_nock,
			Color(0.97, 0.79, 0.62), 7.0 * cat_sc2, true)
		if cat_ai == 1:
			c.draw_line(cat_nock, cat_nock + cat_dirv * 58.0,
				Color(0.62, 0.44, 0.26), 4.0, true)
			c.draw_polygon(PackedVector2Array([
				cat_nock + cat_dirv * 66.0,
				cat_nock + cat_dirv * 52.0 + cat_perp * 5.0,
				cat_nock + cat_dirv * 52.0 - cat_perp * 5.0]),
				PackedColorArray([Color(0.90, 0.92, 0.96)]))
			c.draw_polygon(PackedVector2Array([
				cat_nock, cat_nock + cat_dirv * 14.0
				+ cat_perp * 9.0, cat_nock + cat_dirv * 20.0]),
				PackedColorArray([accent()]))
	rrect(c, cat_panel, 30, Color(0, 0, 0, 0),
		Color(0.13, 0.14, 0.26), 8)
