# Castle Bowling Hall — bowling down a torch-lit medieval hall lane
# with heavy WOODEN pins: they thud, slide a little and stop, so chain
# reactions are rare — hit the pocket hard or leave a split. The court
# JESTER interferes: before most throws he telegraphs which pin he
# means to move and where. Spend a BRIBE coin to flip his trick into
# a favour, or let him make mischief and save the coin. On some frames
# the PORTCULLIS guards rise over the gutters and bounce stray balls
# back into play.
extends "res://scripts/core.gd"

# --- Patch Pass 3 (worker G): mid-session save/resume (game-local,
# user://round.cfg; no core change). Checkpoint semantics: BALL-START only, as #128 Farmyard Bowling
# League. Written when a ball is ready to throw (and on core
# save_game() calls in that phase): level, frame, ball, score and the
# standing/cleared pin rack. Quitting mid-roll resumes at the start
# of that ball with the rack as it was; pin points already banked in
# score stay banked.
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

func _round_pins_load(cf: ConfigFile) -> Array:
	var raw: Variant = cf.get_value("round", "pins", null)
	if not (raw is Array) or (raw as Array).size() != 10:
		return []
	var pins_s: Array = []
	for e_v in raw:
		if not (e_v is Array) or (e_v as Array).size() != 5:
			return []
		var e: Array = e_v
		var px := _round_efloat(e, 0, -1.5, 1.5)
		var pt := _round_efloat(e, 1, 0.0, 1.2)
		var standing := _round_eint(e, 2, 0, 1)
		var cleared := _round_eint(e, 3, 0, 1)
		var moved := _round_eint(e, 4, 0, 1)
		if px == -99999.0 or pt == -99999.0 or standing == -9999 \
				or cleared == -9999 or (standing == 1 and cleared == 1) or moved == -9999:
			return []
		pins_s.append([px, pt, standing, cleared, moved])
	return pins_s

func _round_resume_label(sv: Dictionary) -> String:
	return "▶  RESUME FRAME %d" % int(sv["frame"])

func _round_load() -> Dictionary:
	var cf := ConfigFile.new()
	if cf.load("user://round.cfg") != OK or _round_int(cf, "v", 1, 1) == -9999:
		return {}
	var lvl := _round_int(cf, "level", 1, 999)
	var frame := _round_int(cf, "frame", 1, 5)
	var balln := _round_int(cf, "ball", 1, 2)
	var scr := _round_int(cf, "score", 0, 1000000)
	var coins_v := _round_int(cf, "coins", 0, 3)
	var guards := _round_int(cf, "guards_up", 0, 1)
	var bribed := _round_int(cf, "bribed_this_frame", 0, 1)
	var ph := _round_int(cf, "phase", 0, 4)
	var intent := _round_int(cf, "jester_intent", 0, 2)
	var jpin := _round_int(cf, "jester_pin", -1, 9)
	var jdx := _round_float(cf, "jester_dest_x", -1.5, 1.5)
	var jdt := _round_float(cf, "jester_dest_t", 0.0, 1.2)
	var pins_s := _round_pins_load(cf)
	if lvl == -9999 or frame == -9999 or balln == -9999 or scr == -9999 \
			or coins_v == -9999 or guards == -9999 or bribed == -9999 \
			or ph == -9999 or intent == -9999 or jpin == -9999 \
			or jdx == -99999.0 or jdt == -99999.0 or pins_s.is_empty():
		return {}
	if ph != PH_AIM and ph != PH_DECIDE and ph != PH_JESTER:
		return {}
	if ph == PH_AIM and intent != 0:
		return {}
	if ph == PH_DECIDE and intent != 1:
		return {}
	if ph == PH_JESTER and intent == 0:
		return {}
	if ph != PH_AIM:
		if jpin < 0 or int(pins_s[jpin][2]) != 1:
			return {}  # the jester carries a standing pin
	if balln == 1:
		for e in pins_s:
			if int(e[2]) != 1:
				return {}
	return {"level": lvl, "frame": frame, "ball": balln, "score": scr,
		"coins": coins_v, "guards_up": guards,
		"bribed_this_frame": bribed, "phase": ph, "jester_intent": intent,
		"jester_pin": jpin, "jester_dest_x": jdx, "jester_dest_t": jdt,
		"pins": pins_s}

func _round_save() -> void:
	if not _round_active:
		return
	if phase != PH_AIM and phase != PH_DECIDE and phase != PH_JESTER:
		return  # ball-start / jester-decision checkpoint only
	if frame_no == 1 and ball_no == 1 and score == 0 and phase == PH_AIM:
		return
	var pins_s: Array = []
	for p in pins:
		pins_s.append([float(p["x"]), float(p["t"]),
			1 if bool(p["standing"]) else 0,
			1 if bool(p["cleared"]) else 0,
			1 if bool(p["moved"]) else 0])
	var cf := ConfigFile.new()
	cf.set_value("round", "v", 1)
	cf.set_value("round", "level", level)
	cf.set_value("round", "frame", frame_no)
	cf.set_value("round", "ball", ball_no)
	cf.set_value("round", "score", score)
	cf.set_value("round", "coins", coins)
	cf.set_value("round", "guards_up", 1 if guards_up else 0)
	cf.set_value("round", "bribed_this_frame", 1 if bribed_this_frame else 0)
	cf.set_value("round", "phase", phase)
	cf.set_value("round", "jester_intent", jester_intent)
	cf.set_value("round", "jester_pin", jester_pin)
	cf.set_value("round", "jester_dest_x", jester_dest.x)
	cf.set_value("round", "jester_dest_t", jester_dest.y)
	cf.set_value("round", "pins", pins_s)
	cf.save("user://round.cfg")

func _round_apply(sv: Dictionary) -> void:
	frame_no = int(sv["frame"])
	ball_no = int(sv["ball"])
	score = int(sv["score"])
	coins = int(sv["coins"])
	guards_up = int(sv["guards_up"]) == 1
	guard_msg_shown = guards_up
	bribed_this_frame = int(sv["bribed_this_frame"]) == 1
	_rack_pins()
	for i in pins.size():
		var e: Array = sv["pins"][i]
		pins[i]["x"] = float(e[0])
		pins[i]["t"] = float(e[1])
		pins[i]["rx"] = float(e[0])
		pins[i]["rt"] = float(e[1])
		pins[i]["standing"] = int(e[2]) == 1
		pins[i]["cleared"] = int(e[3]) == 1
		pins[i]["moved"] = int(e[4]) == 1
		if not bool(pins[i]["standing"]):
			pins[i]["fall"] = 1.0
	_reset_ball()  # aim phase; jester state restored below
	jester_intent = int(sv["jester_intent"])
	jester_pin = int(sv["jester_pin"])
	jester_dest = Vector2(float(sv["jester_dest_x"]),
		float(sv["jester_dest_t"]))
	if int(sv["phase"]) == PH_DECIDE:
		phase = PH_DECIDE
		msg = "The jester has a plan…"
		msg_t = 2.4
	elif int(sv["phase"]) == PH_JESTER:
		_start_jester_move()  # replays the carry from the pin's spot
		msg = "Resumed — frame %d, ball %d" % [frame_no, ball_no]
		msg_t = 1.8
	else:
		msg = "Resumed — frame %d, ball %d" % [frame_no, ball_no]
		msg_t = 1.8

const PH_AIM := 0
const PH_ROLL := 1
const PH_SETTLE := 2
const PH_DECIDE := 3            # jester telegraphs; bribe or let him
const PH_JESTER := 4            # jester carries the pin
const PH_DONE := 5

var phase: int = PH_AIM
var frame_no: int = 1
var frames_total: int = 5
var ball_no: int = 1
var target_score: int = 255
var pins: Array = []            # wooden pin dicts (see _rack_pins)
var coins: int = 2              # bribe coins; strikes earn more
var guards_up: bool = false     # portcullis gutter guards this frame
var guard_msg_shown: bool = false
var jester_intent: int = 0      # 0 none, 1 mischief, 2 kind / bribed
var jester_pin: int = -1
var jester_dest := Vector2.ZERO # lane coords (lx, t)
var jester_t: float = 0.0
var jester_from := Vector2.ZERO
var bribed_this_frame: bool = false
var ball_lx: float = 0.0        # lane coords: -1..1 across, t 0..1 down lane
var ball_t: float = 0.02
var ball_vx: float = 0.0
var ball_speed: float = 0.0
var spin: float = 0.0
var power: float = 0.0
var gutter: bool = false
var roll_time: float = 0.0
var settle_t: float = 0.0
var dragging: bool = false
var drag_start := Vector2.ZERO
var drag_now := Vector2.ZERO
var msg: String = ""
var msg_t: float = 0.0

func game_config() -> Dictionary:
	return {
		"title": "Castle Bowling Hall",
		"subtitle": "Bribe the jester. Mind the pins.",
		"howto": "Bowling in the great hall, with heavy WOODEN pins. Tap to position the iron ball, SWIPE UP to bowl, swipe sideways for spin. Wooden pins thud and stop where they fall — chains are rare, so strike the pocket hard or the split will mock you.\n\nThe court JESTER interferes. Before most throws he shows you the pin he means to move and where he will put it. Tap BRIBE to spend a coin and flip his trick into a favour — or LET HIM, save the coin, and bowl around the mischief. Strikes earn coins back.\n\nOn some frames the PORTCULLIS guards rise over the gutters and bounce stray balls back into play.\n\n10 pins (+10 each), two balls per frame. Strike = +50, spare = +30. Beat the target over 5 frames.",
		"hint": "Swipe up — mind the jester",
		"motif": "castlebowl",
		"has_levels": true,
		"bg_top": Color(0.161, 0.102, 0.180), "bg_bot": Color(0.231, 0.141, 0.078),
		"accent": Color(1.0, 0.604, 0.235), "accent2": Color(0.902, 0.231, 0.310),
		"panel": Color(0.12, 0.07, 0.10, 0.94),
		"ink": Color(1, 1, 1),
	}

# ------------------------------------------------------------ lane mapping
func _lane_y(t: float) -> float:
	return lerpf(1152.0, 336.0, pow(clampf(t, 0.0, 1.0), 0.94))

func _half_w(t: float) -> float:
	return lerpf(238.0, 150.0, clampf(t, 0.0, 1.0))

func _sx(lx: float, t: float) -> float:
	return W() * 0.5 + lx * _half_w(t)

func _screen(lx: float, t: float) -> Vector2:
	return Vector2(_sx(lx, t), _lane_y(t))

func _bribe_rect() -> Rect2:
	return Rect2(28, 1078, 312, 104)

func _let_rect() -> Rect2:
	return Rect2(380, 1078, 312, 104)

func reset_game() -> void:
	var _sv := _round_take()
	if not _sv.is_empty():
		level = int(_sv["level"])
	_round_active = false
	frame_no = 1
	ball_no = 1
	frames_total = 5
	# Patch9 fresh-eyes: old target (235+40/level, unbounded) exceeded the
	# theoretical max 850 (5 frames x pins/strike/gift) from L16.
	target_score = 235 + mini(level, 5) * 40
	coins = 2
	msg = ""
	msg_t = 0.0
	_new_frame()
	_round_active = true
	_round_wiped = false
	if not _sv.is_empty():
		_round_apply(_sv)
	_round_save()

func _rack_pins() -> void:
	pins.clear()
	for row in 4:
		for i in row + 1:
			var px := (float(i) - float(row) * 0.5) * 0.36
			var pt := 0.845 + float(row) * 0.038
			pins.append({
				"x": px, "t": pt, "rx": px, "rt": pt,
				"vx": 0.0, "vt": 0.0, "standing": true, "cleared": false,
				"wobble": 0.0, "will_fall": false, "fall": 0.0,
				"moved": false,
			})

func _new_frame() -> void:
	_rack_pins()
	ball_no = 1
	bribed_this_frame = false
	# portcullis guards on frames 2 and 4 (frame 5 too at higher levels)
	guards_up = frame_no == 2 or frame_no == 4 or (level >= 3 and frame_no == 5)
	guard_msg_shown = false
	_reset_ball()
	if frame_no >= 2:
		_jester_telegraph()
	else:
		jester_intent = 0
		msg = "Frame 1 — the jester watches…"
		msg_t = 1.8

func _reset_ball() -> void:
	phase = PH_AIM
	ball_lx = 0.0
	ball_t = 0.02
	ball_vx = 0.0
	ball_speed = 0.0
	spin = 0.0
	power = 0.0
	gutter = false
	roll_time = 0.0
	dragging = false
	_round_save()

# ------------------------------------------------------------ the jester
func _standing_idx() -> Array[int]:
	var out: Array[int] = []
	for i in pins.size():
		if bool(pins[i]["standing"]):
			out.append(i)
	return out

func _dest_free(dest: Vector2, ignore: int) -> bool:
	for i in pins.size():
		if i == ignore or not bool(pins[i]["standing"]):
			continue
		var dx := float(pins[i]["x"]) - dest.x
		var dt := (float(pins[i]["t"]) - dest.y) * 3.0
		if sqrt(dx * dx + dt * dt) < 0.27:
			return false
	return true

func _mischief_move() -> void:
	# steal a pin from the heart of the rack, strand it by the wall
	var standing := _standing_idx()
	jester_pin = standing[0]
	var best_d := 1e9
	for i in standing:
		var d := absf(float(pins[i]["x"])) + absf(float(pins[i]["t"]) - 0.90)
		if d < best_d:
			best_d = d
			jester_pin = i
	var spots: Array = [Vector2(-0.82, 0.965), Vector2(0.82, 0.965),
		Vector2(-0.86, 0.90), Vector2(0.86, 0.90), Vector2(0.0, 0.985)]
	jester_dest = spots[0]
	for s in spots:
		var sv: Vector2 = s
		if _dest_free(sv, jester_pin):
			jester_dest = sv
			break

func _kind_move() -> void:
	# fetch the loneliest pin and tuck it into the rack / next to a friend
	var standing := _standing_idx()
	jester_pin = standing[0]
	var best_iso := -1.0
	for i in standing:
		var nearest := 1e9
		for j in standing:
			if j == i:
				continue
			var dx := float(pins[i]["x"]) - float(pins[j]["x"])
			var dt := (float(pins[i]["t"]) - float(pins[j]["t"])) * 3.0
			nearest = minf(nearest, sqrt(dx * dx + dt * dt))
		if nearest > best_iso:
			best_iso = nearest
			jester_pin = i
	var spots: Array = [Vector2(0.0, 0.845), Vector2(-0.18, 0.883),
		Vector2(0.18, 0.883), Vector2(0.0, 0.921), Vector2(-0.36, 0.921),
		Vector2(0.36, 0.921), Vector2(0.0, 0.959)]
	jester_dest = Vector2(0.0, 0.90)
	for s in spots:
		var sv: Vector2 = s
		if _dest_free(sv, jester_pin):
			jester_dest = sv
			break

func _jester_telegraph() -> void:
	if _standing_idx().size() < 2:
		jester_intent = 0
		phase = PH_AIM
		return
	var mischief_p := minf(0.62 + float(level) * 0.05, 0.85)
	if rng.randf() < mischief_p:
		jester_intent = 1
		_mischief_move()
		phase = PH_DECIDE
		msg = "The jester has a plan…"
		msg_t = 2.4
		sfx("pop", 0.8)
		_round_save()
	else:
		jester_intent = 2
		_kind_move()
		msg = "The jester feels kind!"
		msg_t = 1.8
		_start_jester_move()

func _start_jester_move() -> void:
	phase = PH_JESTER
	_round_save()
	jester_t = 0.0
	jester_from = Vector2(float(pins[jester_pin]["x"]), float(pins[jester_pin]["t"]))
	sfx("bounce", 1.4)

func _finish_jester_move() -> void:
	var p: Dictionary = pins[jester_pin]
	p["x"] = jester_dest.x
	p["t"] = jester_dest.y
	p["rx"] = jester_dest.x
	p["rt"] = jester_dest.y
	p["moved"] = true
	p["wobble"] = 0.4
	p["will_fall"] = false
	var at := _screen(jester_dest.x, jester_dest.y) + Vector2(0, -70)
	burst(at, accent(), 14, 200.0)
	if jester_intent == 1:
		popup(at + Vector2(0, -8), "Mischief!", accent2())
		sfx("fail", 1.3)
	else:
		popup(at + Vector2(0, -8), "A favour!", accent())
		sfx("collect", 1.1)
	jester_intent = 0
	jester_pin = -1
	_reset_ball()

# ------------------------------------------------------------ input
func press(pos: Vector2) -> void:
	if phase == PH_DECIDE:
		if _bribe_rect().has_point(pos):
			if coins > 0:
				coins -= 1
				bribed_this_frame = true
				jester_intent = 2
				_kind_move()
				msg = "Bribed! He flips the trick."
				msg_t = 1.8
				sfx("collect", 1.2)
				buzz(25)
				_start_jester_move()
			else:
				sfx("fail", 0.9)
				popup(_bribe_rect().get_center() + Vector2(0, -84),
					"No coins!", accent2())
		elif _let_rect().has_point(pos):
			msg = "You let him scheme…"
			msg_t = 1.6
			sfx("tap", 1.0)
			_start_jester_move()
		return
	if phase != PH_AIM:
		return
	dragging = true
	drag_start = pos
	drag_now = pos
	ball_lx = clampf((pos.x - W() * 0.5) / _half_w(0.02), -0.85, 0.85)
	spin = 0.0
	power = 0.0

func drag(pos: Vector2, _rel: Vector2) -> void:
	if not dragging or phase != PH_AIM:
		return
	drag_now = pos
	spin = clampf((pos.x - drag_start.x) / 170.0, -1.0, 1.0)
	power = clampf((drag_start.y - pos.y) / 300.0, 0.0, 1.0)

func release(_pos: Vector2) -> void:
	if not dragging or phase != PH_AIM:
		return
	dragging = false
	if power < 0.22:
		spin = 0.0
		power = 0.0
		sfx("tap", 1.0)
		return
	phase = PH_ROLL
	ball_vx = 0.0
	ball_speed = 0.56 + power * 0.60
	roll_time = 0.0
	sfx("shoot", 0.6 + power * 0.5)
	buzz(25)
	burst(_screen(ball_lx, ball_t) + Vector2(0, 32), Color(0.85, 0.65, 0.40), 12, 150.0)

# ------------------------------------------------------------ simulation
func tick_game(delta: float) -> void:
	msg_t = maxf(0.0, msg_t - delta)
	_update_pins(delta)
	if phase == PH_JESTER:
		jester_t += delta / 1.15
		if jester_t >= 1.0:
			_finish_jester_move()
	elif phase == PH_ROLL:
		roll_time += delta
		ball_speed = maxf(0.0, ball_speed - delta * 0.045)
		ball_t += ball_speed * delta
		if not gutter:
			var hook := clampf((ball_t - 0.42) / 0.42, 0.0, 1.0)
			ball_vx += spin * 0.74 * hook * delta
			ball_lx += ball_vx * delta
			if absf(ball_lx) > 0.98 and ball_t < 0.62 and guards_up:
				# portcullis bars clang the ball back into the lane
				ball_lx = signf(ball_lx) * 0.98
				ball_vx = -ball_vx * 0.55 - signf(ball_lx) * 0.14
				ball_speed = maxf(0.34, ball_speed - 0.06)
				var at := _screen(ball_lx, ball_t)
				burst(at, Color(1, 0.85, 0.45), 16, 260.0)
				sfx("hit", 0.55)
				buzz(35)
				do_shake(4.0)
				if not guard_msg_shown:
					guard_msg_shown = true
					msg = "Portcullis bounce!"
					msg_t = 1.4
			elif absf(ball_lx) > 1.04 and ball_t < 0.80:
				gutter = true
				ball_lx = signf(ball_lx) * 1.16
				ball_vx = 0.0
				msg = "INTO THE GUTTER!"
				msg_t = 1.5
				sfx("fail", 0.9)
			_check_ball_hits()
		if ball_t >= 1.04 or roll_time > 3.4 or (ball_speed < 0.14 and ball_t < 0.80):
			phase = PH_SETTLE
			settle_t = 1.0
	elif phase == PH_SETTLE:
		settle_t -= delta
		if settle_t <= 0.0:
			_after_ball()

func _check_ball_hits() -> void:
	var reach := 0.24 + power * 0.045
	for i in pins.size():
		var p: Dictionary = pins[i]
		if not bool(p["standing"]):
			continue
		if ball_t < float(p["t"]) - 0.012:
			continue
		var dx := absf(ball_lx - float(p["x"]))
		if dx < reach:
			var dir := signf(float(p["x"]) - ball_lx)
			_knock(i, dir if dir != 0.0 else 1.0, 0.5 + power * 0.65)
			# heavy wood shoves back: the ball deflects and slows
			ball_vx += -dir * 0.15
			ball_speed = maxf(0.30, ball_speed - 0.085)
		elif dx < reach + 0.12 and float(p["wobble"]) <= 0.0:
			p["wobble"] = 0.6
			p["will_fall"] = dx < reach + 0.03 and power > 0.72
			sfx("bounce", 0.85)

func _knock(i: int, dir: float, strength: float) -> void:
	var p: Dictionary = pins[i]
	if not bool(p["standing"]):
		return
	p["standing"] = false
	p["wobble"] = 0.0
	p["fall"] = 0.0
	p["rx"] = float(p["x"])
	p["rt"] = float(p["t"])
	# wooden pins slide a little and stop — no rolling chains
	p["vx"] = dir * (0.20 + strength * 0.30)
	p["vt"] = 0.06 + strength * 0.07
	var at := _screen(float(p["x"]), float(p["t"])) + Vector2(0, -64)
	add_score(10, at, accent())
	burst(at + Vector2(0, 26), Color(0.85, 0.65, 0.40), 10, 180.0)
	sfx("hit", rng.randf_range(0.6, 0.9))
	buzz(18)

func _update_pins(delta: float) -> void:
	for i in pins.size():
		var p: Dictionary = pins[i]
		if bool(p["cleared"]):
			continue
		if bool(p["standing"]):
			if float(p["wobble"]) > 0.0:
				p["wobble"] = float(p["wobble"]) - delta
				if float(p["wobble"]) <= 0.0 and bool(p["will_fall"]):
					_knock(i, 1.0 if float(p["x"]) >= 0.0 else -1.0, 0.3)
			continue
		p["fall"] = minf(1.0, float(p["fall"]) + delta * 3.2)
		var vx := float(p["vx"])
		var vt := float(p["vt"])
		if absf(vx) < 0.02 and vt < 0.01:
			continue
		vx = move_toward(vx, 0.0, delta * 0.95)
		vt = move_toward(vt, 0.0, delta * 0.45)
		p["vx"] = vx
		p["vt"] = vt
		p["rx"] = float(p["rx"]) + vx * delta
		p["rt"] = float(p["rt"]) + vt * delta
		if absf(vx) > 0.20:
			for j in pins.size():
				var q: Dictionary = pins[j]
				if not bool(q["standing"]):
					continue
				var dx := float(q["x"]) - float(p["rx"])
				var dt := (float(q["t"]) - float(p["rt"])) * 3.0
				if sqrt(dx * dx + dt * dt) < 0.30:
					_knock(j, signf(dx) if dx != 0.0 else signf(vx), 0.4)
					p["vx"] = vx * 0.35

func _standing_count() -> int:
	var n := 0
	for p in pins:
		if bool(p["standing"]):
			n += 1
	return n

func _after_ball() -> void:
	var down := 10 - _standing_count()
	if ball_no == 1 and down == 10:
		add_score(50, Vector2(W() * 0.5, 470), accent())
		msg = "STRIKE! +50"
		if bribed_this_frame:
			add_score(25)
			msg = "STRIKE! Jester's gift +75"
		if coins < 3:
			coins += 1
			msg += "  •  +1 coin"
		msg_t = 1.9
		sfx("levelup", 1.0)
		burst(Vector2(W() * 0.5, 420), accent(), 34, 350.0)
		burst(Vector2(W() * 0.5, 420), accent2(), 22, 280.0)
		do_shake(6.0)
		_end_frame()
		return
	if ball_no == 1:
		ball_no = 2
		for p in pins:
			if not bool(p["standing"]):
				p["cleared"] = true
		msg = "%d down — %d standing. Ball 2!" % [down, _standing_count()]
		msg_t = 1.6
		_reset_ball()
		# sometimes he sneaks back between throws
		if _standing_count() >= 2 and rng.randf() < 0.42:
			_jester_telegraph()
		return
	if down == 10:
		add_score(30, Vector2(W() * 0.5, 470), accent())
		msg = "SPARE! +30"
		msg_t = 1.8
		sfx("success", 1.0)
	_end_frame()

func _end_frame() -> void:
	if frame_no >= frames_total:
		_round_finish()
		phase = PH_DONE
		if score >= target_score:
			game_over(true, "Champion of the hall! %d points, target was %d." % [score, target_score])
		else:
			game_over(false, "%d points — the target was %d. Bribe the jester sooner!" % [score, target_score])
		return
	frame_no += 1
	_new_frame()
	if guards_up:
		msg = "Portcullis guards rise!"
		msg_t = 1.8

func hud_text() -> String:
	return "Frame %d/%d • B%d" % [frame_no, frames_total, ball_no]

# ------------------------------------------------------------ drawing
func _draw_pin(c: Control, base: Vector2, s: float, tilt: float, alpha: float, moved: bool) -> void:
	# wooden pin: turned-wood profile, crimson neck band, gold crown
	var wood := Color(0.87, 0.68, 0.45, alpha)
	var wood_d := Color(0.66, 0.48, 0.29, alpha)
	c.draw_circle(base + Vector2(0, 4), s * 0.62, Color(0.10, 0.06, 0.04, 0.35 * alpha))
	var lean := Vector2(sin(tilt), 0) * s * 0.9
	var lift := -absf(cos(tilt)) * 0.0
	var pts := PackedVector2Array()
	var profile: Array = [[-0.52, 0.0], [-0.58, -0.55], [-0.40, -1.15],
		[-0.24, -1.55], [-0.30, -1.95], [-0.20, -2.30], [0.0, -2.42],
		[0.20, -2.30], [0.30, -1.95], [0.24, -1.55], [0.40, -1.15],
		[0.58, -0.55], [0.52, 0.0]]
	for pt in profile:
		var pv: Array = pt
		var frac := -float(pv[1]) / 2.42
		pts.append(base + Vector2(float(pv[0]) * s, float(pv[1]) * s + lift) + lean * frac)
	c.draw_polygon(pts, PackedColorArray([wood]))
	for i in pts.size():
		c.draw_line(pts[i], pts[(i + 1) % pts.size()], wood_d, 2.5, true)
	# grain lines
	for gx in [-0.28, 0.0, 0.28]:
		var g0 := base + Vector2(gx * s, -0.12 * s)
		var g1 := base + Vector2(gx * s * 0.7, -1.05 * s) + lean * 0.43
		c.draw_line(g0, g1, Color(0.72, 0.53, 0.33, alpha), 2.2, true)
	# neck band + crown
	var band_c := base + Vector2(0, -1.72 * s) + lean * 0.71
	rrect(c, Rect2(band_c + Vector2(-0.30 * s, -0.13 * s), Vector2(0.60 * s, 0.26 * s)),
		int(s * 0.10), Color(accent2(), alpha))
	var crown_c := base + Vector2(0, -2.34 * s) + lean
	c.draw_circle(crown_c, s * 0.17, Color(1.0, 0.80, 0.30, alpha))
	if moved:
		# a tiny jester bell marks the pin he touched
		var bell := base + Vector2(0.42 * s, -2.05 * s) + lean * 0.85
		c.draw_circle(bell, s * 0.16, Color(1.0, 0.85, 0.35, alpha))
		c.draw_arc(bell, s * 0.16, 0.3, PI - 0.3, 12, Color(0.55, 0.38, 0.10, alpha), 2.2, true)

func _draw_ball(c: Control, p: Vector2, r: float) -> void:
	c.draw_circle(p + Vector2(0, r * 0.66), r * 0.92, Color(0.08, 0.05, 0.03, 0.45))
	c.draw_circle(p, r, Color(0.16, 0.15, 0.20))
	c.draw_arc(p, r, 0, TAU, 40, Color(0.55, 0.58, 0.68), 3.5, true)
	var rot := ball_t * 13.0
	# iron bands + rivets
	c.draw_arc(p, r * 0.72, rot, rot + PI * 1.2, 28, Color(0.42, 0.44, 0.52), 5.0, true)
	c.draw_arc(p, r * 0.72, rot + PI, rot + PI * 2.2, 28, Color(0.42, 0.44, 0.52), 5.0, true)
	for i in 4:
		var a := rot * 0.8 + i * TAU / 4.0
		c.draw_circle(p + Vector2(cos(a), sin(a)) * r * 0.72, r * 0.09, Color(0.72, 0.75, 0.84))
	c.draw_circle(p + Vector2(-r * 0.34, -r * 0.40), r * 0.24, Color(1, 1, 1, 0.75))
	# finger holes
	for i in 3:
		var a2 := rot + i * 0.6
		c.draw_circle(p + Vector2(cos(a2), sin(a2)) * r * 0.34, r * 0.10, Color(0.04, 0.04, 0.06))

func _draw_jester(c: Control, pos: Vector2, s: float, hop: float, carry: bool) -> void:
	# motley jester: crimson/gold halves, three-point bell hat, big grin
	var y := pos.y - absf(sin(hop)) * 14.0 * s
	var base := Vector2(pos.x, y)
	var red := accent2()
	var gold := Color(1.0, 0.78, 0.28)
	# legs mid-hop, curled shoes
	var kick := sin(hop * 2.0) * 10.0 * s
	c.draw_line(base + Vector2(-8 * s, -34 * s), base + Vector2(-20 * s, -4 * s + kick), red, 11.0 * s, true)
	c.draw_line(base + Vector2(8 * s, -34 * s), base + Vector2(20 * s, -4 * s - kick), gold, 11.0 * s, true)
	c.draw_circle(base + Vector2(-23 * s, -4 * s + kick), 7.0 * s, gold)
	c.draw_circle(base + Vector2(23 * s, -4 * s - kick), 7.0 * s, red)
	# torso split motley
	rrect(c, Rect2(base + Vector2(-21 * s, -78 * s), Vector2(21 * s, 48 * s)), int(9 * s), red)
	rrect(c, Rect2(base + Vector2(0, -78 * s), Vector2(21 * s, 48 * s)), int(9 * s), gold)
	c.draw_circle(base + Vector2(0, -64 * s), 4.5 * s, Color.WHITE)
	c.draw_circle(base + Vector2(0, -48 * s), 4.5 * s, Color.WHITE)
	# arms: overhead carrying, or pointing at his scheme
	var hand_l := base + Vector2(-34 * s, -112 * s) if carry else base + Vector2(-40 * s, -58 * s)
	var hand_r := base + Vector2(34 * s, -112 * s) if carry else base + Vector2(44 * s, -86 * s)
	c.draw_line(base + Vector2(-18 * s, -70 * s), hand_l, gold, 10.0 * s, true)
	c.draw_line(base + Vector2(18 * s, -70 * s), hand_r, red, 10.0 * s, true)
	c.draw_circle(hand_l, 8.0 * s, Color(0.92, 0.72, 0.55))
	c.draw_circle(hand_r, 8.0 * s, Color(0.92, 0.72, 0.55))
	# head + grin
	var head := base + Vector2(0, -96 * s)
	c.draw_circle(head, 19.0 * s, Color(0.96, 0.80, 0.64))
	c.draw_circle(head + Vector2(-7 * s, -3 * s), 2.8 * s, Color(0.12, 0.10, 0.10))
	c.draw_circle(head + Vector2(7 * s, -3 * s), 2.8 * s, Color(0.12, 0.10, 0.10))
	c.draw_arc(head + Vector2(0, 3 * s), 9.0 * s, 0.1 * PI, 0.9 * PI, 16, Color(0.55, 0.16, 0.20), 3.2 * s, true)
	c.draw_circle(head + Vector2(-13 * s, 5 * s), 4.5 * s, Color(0.96, 0.55, 0.50, 0.8))
	c.draw_circle(head + Vector2(13 * s, 5 * s), 4.5 * s, Color(0.96, 0.55, 0.50, 0.8))
	# three-point hat with bells
	var hat_cols: Array[Color] = [red, gold, red]
	for i in 3:
		var a := -PI / 2.0 + float(i - 1) * 0.85
		var tip := head + Vector2(cos(a) * 34.0 * s, sin(a) * 30.0 * s - 8.0 * s)
		var side := Vector2(-sin(a), cos(a)) * 10.0 * s
		c.draw_polygon(PackedVector2Array([
			head + Vector2(0, -12 * s) + side, head + Vector2(0, -12 * s) - side, tip]),
			PackedColorArray([hat_cols[i]]))
		c.draw_circle(tip, 6.0 * s, Color(1.0, 0.85, 0.35))
	rrect(c, Rect2(head + Vector2(-19 * s, -17 * s), Vector2(38 * s, 10 * s)), int(5 * s), red)

func _draw_torch(c: Control, pos: Vector2, s: float) -> void:
	c.draw_line(pos + Vector2(0, 44 * s), pos, Color(0.30, 0.20, 0.12), 9.0 * s, true)
	rrect(c, Rect2(pos + Vector2(-13 * s, -8 * s), Vector2(26 * s, 16 * s)), int(6 * s),
		Color(0.35, 0.33, 0.38))
	var flick := sin(time_alive * 11.0 + pos.x * 0.1) * 3.0 * s
	c.draw_circle(pos + Vector2(0, -26 * s), 30.0 * s, Color(1.0, 0.62, 0.22, 0.16))
	c.draw_polygon(PackedVector2Array([
		pos + Vector2(-11 * s, -8 * s), pos + Vector2(11 * s, -8 * s),
		pos + Vector2(flick, -46 * s)]), PackedColorArray([Color(1.0, 0.55, 0.18)]))
	c.draw_polygon(PackedVector2Array([
		pos + Vector2(-6 * s, -8 * s), pos + Vector2(6 * s, -8 * s),
		pos + Vector2(flick * 0.6, -34 * s)]), PackedColorArray([Color(1.0, 0.85, 0.40)]))

func draw_game(c: Control) -> void:
	var w := W()
	var h := H()
	var cx := w * 0.5
	# --- stone hall walls
	c.draw_rect(Rect2(0, 96, w, h - 96), Color(0.30, 0.25, 0.30))
	var stone_r := RandomNumberGenerator.new()
	stone_r.seed = 4242
	for row in 14:
		for col_i in 6:
			var sx := col_i * 122.0 + (60.0 if row % 2 == 1 else 0.0) - 30.0
			var sy := 110.0 + row * 86.0
			var shade := 0.26 + stone_r.randf() * 0.07
			rrect(c, Rect2(sx, sy, 114, 78), 10, Color(shade, shade * 0.88, shade * 1.08))
	# arched window behind the pins, moonlit
	var arch := PackedVector2Array()
	for k in 17:
		var a := PI + float(k) / 16.0 * PI
		arch.append(Vector2(cx + cos(a) * 168.0, 330.0 + sin(a) * 150.0))
	arch.append(Vector2(cx + 168, 380))
	arch.append(Vector2(cx - 168, 380))
	c.draw_polygon(arch, PackedColorArray([Color(0.10, 0.16, 0.34)]))
	c.draw_circle(Vector2(cx + 78, 252), 30, Color(0.94, 0.96, 1.0))
	c.draw_circle(Vector2(cx + 64, 244), 26, Color(0.10, 0.16, 0.34))
	for i in 12:
		var star_p := Vector2(cx - 140.0 + fmod(float(i) * 67.0, 280.0),
			210.0 + fmod(float(i) * 41.0, 120.0))
		c.draw_circle(star_p, 2.6, Color(1, 1, 1, 0.8))
	c.draw_line(Vector2(cx, 182), Vector2(cx, 380), Color(0.20, 0.17, 0.22), 10.0, true)
	c.draw_line(Vector2(cx - 168, 300), Vector2(cx + 168, 300), Color(0.20, 0.17, 0.22), 10.0, true)
	# banners flanking the window
	for side in [-1.0, 1.0]:
		var bx: float = cx + float(side) * 252.0
		c.draw_polygon(PackedVector2Array([
			Vector2(bx - 42, 150), Vector2(bx + 42, 150), Vector2(bx + 42, 330),
			Vector2(bx, 292), Vector2(bx - 42, 330)]),
			PackedColorArray([accent2() if side < 0.0 else Color(0.16, 0.30, 0.58)]))
		c.draw_polygon(star_points(Vector2(bx, 292), 26, 12),
			PackedColorArray([Color(1.0, 0.80, 0.30)]))
		c.draw_line(Vector2(bx - 52, 146), Vector2(bx + 52, 146), Color(0.45, 0.34, 0.20), 8.0, true)
	# --- sign
	rrect(c, Rect2(104, 108, w - 268, 76), 20, Color(0.36, 0.24, 0.14, 0.97), accent(), 3)
	dtext(c, "GREAT HALL LANES", Vector2(cx - 26, 136), 36, Color(1, 0.93, 0.80))
	dtext(c, "Target %d  •  Lv %d" % [target_score, level], Vector2(cx - 26, 168), 27, Color(1, 1, 1, 0.92), false)
	# coin purse pill (top left, clear of HUD score)
	rrect(c, Rect2(18, 196, 178, 50), 24, Color(0, 0, 0, 0.52))
	c.draw_circle(Vector2(50, 221), 15, Color(1.0, 0.80, 0.30))
	dtext(c, "C", Vector2(50, 221), 24, Color(0.42, 0.28, 0.06))
	dtext(c, "x %d bribe" % coins, Vector2(128, 221), 25, Color.WHITE)
	if guards_up:
		rrect(c, Rect2(cx - 107, 196, 214, 50), 24, Color(0, 0, 0, 0.52))
		dtext(c, "GUARDS UP", Vector2(cx, 221), 27, accent())
	# --- wooden lane with plank seams + gutters
	c.draw_polygon(PackedVector2Array([
		Vector2(_sx(-1, 0), _lane_y(0) + 76), Vector2(_sx(1, 0), _lane_y(0) + 76),
		Vector2(_sx(1, 1), _lane_y(1)), Vector2(_sx(-1, 1), _lane_y(1))]),
		PackedColorArray([Color(0.72, 0.52, 0.32)]))
	for side in [-1.0, 1.0]:
		c.draw_polygon(PackedVector2Array([
			Vector2(_sx(side * 1.0, 0), _lane_y(0) + 76), Vector2(_sx(side * 1.28, 0), _lane_y(0) + 76),
			Vector2(_sx(side * 1.28, 1), _lane_y(1)), Vector2(_sx(side * 1.0, 1), _lane_y(1))]),
			PackedColorArray([Color(0.34, 0.24, 0.16)]))
	for i in range(-4, 5):
		var lx := float(i) * 0.22
		c.draw_line(_screen(lx, 0.0) + Vector2(0, 72), _screen(lx, 1.0),
			Color(0.52, 0.36, 0.20, 0.55 if i % 2 == 0 else 0.30), 3.5, true)
	for i in 6:
		var t := 0.10 + float(i) * 0.15
		c.draw_line(_screen(-1, t), _screen(1, t), Color(0.52, 0.36, 0.20, 0.35), 3.0, true)
	# lane arrows (inlaid brass)
	for i in range(-2, 3):
		var p := _screen(float(i) * 0.36, 0.30)
		c.draw_polygon(PackedVector2Array([p + Vector2(-9, 16), p + Vector2(9, 16),
			p + Vector2(0, -18)]), PackedColorArray([Color(0.85, 0.66, 0.30, 0.8)]))
	# pin deck
	c.draw_polygon(PackedVector2Array([
		Vector2(_sx(-1.05, 0.80), _lane_y(0.80)), Vector2(_sx(1.05, 0.80), _lane_y(0.80)),
		Vector2(_sx(1.05, 1.0), _lane_y(1.0)), Vector2(_sx(-1.05, 1.0), _lane_y(1.0))]),
		PackedColorArray([Color(0.62, 0.43, 0.26)]))
	# --- portcullis guards over the gutters
	if guards_up:
		for side in [-1.0, 1.0]:
			for i in 9:
				var t := 0.03 + float(i) * 0.072
				var p := _screen(side * 1.06, t)
				var bar_h := lerpf(64.0, 34.0, t)
				c.draw_line(p + Vector2(0, 6), p + Vector2(0, -bar_h),
					Color(0.58, 0.62, 0.72), 8.0, true)
				c.draw_polygon(PackedVector2Array([
					p + Vector2(-7, -bar_h), p + Vector2(7, -bar_h),
					p + Vector2(0, -bar_h - 15)]), PackedColorArray([Color(0.85, 0.66, 0.30)]))
			c.draw_line(_screen(side * 1.06, 0.02) + Vector2(0, -58),
				_screen(side * 1.06, 0.62) + Vector2(0, -32), Color(0.42, 0.45, 0.55), 9.0, true)
	# torches on the walls
	_draw_torch(c, Vector2(44, 520), 1.0)
	_draw_torch(c, Vector2(w - 44, 520), 1.0)
	_draw_torch(c, Vector2(40, 880), 1.15)
	_draw_torch(c, Vector2(w - 40, 880), 1.15)
	# --- jester telegraph: ghost pin + dashed arrow
	if phase == PH_DECIDE and jester_pin >= 0:
		var from_p := _screen(float(pins[jester_pin]["x"]), float(pins[jester_pin]["t"]))
		var to_p := _screen(jester_dest.x, jester_dest.y)
		var glow := 0.55 + sin(time_alive * 7.0) * 0.30
		c.draw_arc(from_p + Vector2(0, -34), 40, 0, TAU, 36, Color(accent2(), glow), 5.0, true)
		_draw_pin(c, to_p, 27.0, 0.0, 0.38, false)
		c.draw_arc(to_p + Vector2(0, -34), 40, 0, TAU, 36, Color(accent(), glow), 4.0, true)
		for k in range(1, 9):
			var t := float(k) / 9.0
			var p := from_p.lerp(to_p, t) + Vector2(0, -96 - sin(t * PI) * 44.0)
			c.draw_circle(p, 5.5, Color(1, 1, 1, 0.85))
	# --- pins (back row first)
	for i in range(pins.size() - 1, -1, -1):
		var p: Dictionary = pins[i]
		if bool(p["cleared"]):
			continue
		if phase == PH_JESTER and i == jester_pin:
			continue        # drawn in the jester's hands below
		if bool(p["standing"]):
			var base := _screen(float(p["x"]), float(p["t"]))
			var s := lerpf(34.0, 26.0, float(p["t"]))
			var tilt := 0.0
			if float(p["wobble"]) > 0.0:
				tilt = sin(time_alive * 24.0) * 0.16 * clampf(float(p["wobble"]) / 0.6, 0.0, 1.0)
			_draw_pin(c, base, s, tilt, 1.0, bool(p["moved"]))
		else:
			var pos := _screen(clampf(float(p["rx"]), -1.3, 1.3), clampf(float(p["rt"]), 0.0, 1.05))
			var s2 := lerpf(34.0, 26.0, clampf(float(p["rt"]), 0.0, 1.0))
			var fall_tilt := float(p["fall"]) * 1.35 * (1.0 if float(p["vx"]) >= 0.0 else -1.0)
			_draw_pin(c, pos, s2, fall_tilt, 0.92, bool(p["moved"]))
	# --- jester: idle at the deck, deciding, or carrying
	var jester_home := Vector2(w - 78, 470)
	if phase == PH_DECIDE:
		_draw_jester(c, jester_home, 0.95, time_alive * 6.0, false)
		# speech bubble
		rrect(c, Rect2(w - 252, 300, 216, 56), 24, Color(0.98, 0.96, 0.90), accent2(), 3)
		dtext(c, "He'll move that pin!", Vector2(w - 144, 328), 19, Color(0.30, 0.14, 0.16))
		c.draw_polygon(PackedVector2Array([Vector2(w - 96, 356), Vector2(w - 66, 356),
			Vector2(w - 84, 384)]), PackedColorArray([Color(0.98, 0.96, 0.90)]))
	elif phase == PH_JESTER:
		var t := clampf(jester_t, 0.0, 1.0)
		var from_p := _screen(jester_from.x, jester_from.y)
		var to_p := _screen(jester_dest.x, jester_dest.y)
		var jp: Vector2
		if t < 0.30:
			jp = jester_home.lerp(from_p + Vector2(46, 6), t / 0.30)
		elif t < 0.75:
			jp = (from_p + Vector2(46, 6)).lerp(to_p + Vector2(46, 6), (t - 0.30) / 0.45)
		else:
			jp = (to_p + Vector2(46, 6)).lerp(jester_home, (t - 0.75) / 0.25)
		_draw_jester(c, jp, 0.95, time_alive * 9.0, t >= 0.30 and t < 0.75)
		if t >= 0.30 and t < 0.75:
			_draw_pin(c, jp + Vector2(0, -118), 24.0, sin(time_alive * 9.0) * 0.10, 1.0, true)
	else:
		_draw_jester(c, jester_home, 0.95, time_alive * 3.2, false)
	# aim preview (spin hook simulated)
	if phase == PH_AIM and dragging and power > 0.05:
		var lx := ball_lx
		var vx := 0.0
		var t := 0.02
		var speed := 0.56 + power * 0.60
		var dt := 1.0 / 45.0
		for step in 60:
			speed = maxf(0.0, speed - dt * 0.045)
			t += speed * dt
			var hook := clampf((t - 0.42) / 0.42, 0.0, 1.0)
			vx += spin * 0.74 * hook * dt
			lx += vx * dt
			if guards_up and absf(lx) > 0.98 and t < 0.62:
				lx = signf(lx) * 0.98
				vx = -vx * 0.55 - signf(lx) * 0.14
			if step % 2 == 0:
				c.draw_circle(_screen(clampf(lx, -1.2, 1.2), minf(t, 1.0)),
					6.5 - step * 0.06, Color(accent(), 0.85 - step * 0.011))
			if t > 0.98:
				break
	# ball
	if phase != PH_DONE:
		var bp := _screen(ball_lx, ball_t)
		var br := lerpf(46.0, 21.0, clampf(ball_t, 0.0, 1.0))
		if phase == PH_AIM:
			c.draw_arc(bp, br + 12.0 + sin(time_alive * 5.0) * 3.0, 0, TAU, 40, Color(accent(), 0.85), 4.0, true)
		_draw_ball(c, bp, br)
	# spare iron balls on a rack (bottom left)
	rrect(c, Rect2(16, h - 196, 116, 168), 20, Color(0.36, 0.24, 0.14, 0.96), accent(), 3)
	dtext(c, "SPARES", Vector2(74, h - 170), 23, Color(1, 0.93, 0.80))
	for i in 3:
		_draw_ball(c, Vector2(74, h - 132 + i * 42), 19.0)
	# --- decide buttons
	if phase == PH_DECIDE:
		var br_rect := _bribe_rect()
		var can_bribe := coins > 0
		rrect(c, br_rect, 26, Color(0.72, 0.52, 0.12) if can_bribe else Color(0.35, 0.33, 0.34),
			Color(1, 1, 1, 0.8), 3)
		dtext(c, "BRIBE  x%d" % coins, br_rect.get_center() + Vector2(0, -18), 38, Color.WHITE)
		dtext(c, "flip his trick", br_rect.get_center() + Vector2(0, 26), 26, Color(1, 1, 1, 0.9), false)
		var lt_rect := _let_rect()
		rrect(c, lt_rect, 26, accent2().darkened(0.12), Color(1, 1, 1, 0.8), 3)
		dtext(c, "LET HIM", lt_rect.get_center() + Vector2(0, -18), 38, Color.WHITE)
		dtext(c, "save the coin", lt_rect.get_center() + Vector2(0, 26), 26, Color(1, 1, 1, 0.9), false)
	# meters while dragging
	elif phase == PH_AIM and dragging:
		var pb := Rect2(w - 148, h - 330, 44, 270)
		rrect(c, pb, 20, Color(0, 0, 0, 0.5))
		rrect(c, Rect2(pb.position + Vector2(5, pb.size.y * (1.0 - power) + 5),
			Vector2(34, maxf(0.0, pb.size.y * power - 10))), 15, accent())
		dtext(c, "PWR", Vector2(pb.get_center().x, pb.position.y - 22), 26, Color.WHITE)
		var sb := Rect2(cx - 150, h - 62, 300, 30)
		rrect(c, sb, 15, Color(0, 0, 0, 0.5))
		c.draw_line(sb.get_center() + Vector2(0, -12), sb.get_center() + Vector2(0, 12), Color.WHITE, 3.0, true)
		c.draw_circle(sb.get_center() + Vector2(spin * 132.0, 0), 13, accent2())
		dtext(c, "SPIN", Vector2(sb.get_center().x, sb.position.y - 20), 26, Color.WHITE)
	elif phase == PH_AIM:
		rrect(c, Rect2(cx - 272, h - 78, 544, 52), 24, Color(0, 0, 0, 0.45))
		dtext(c, "Tap to position • swipe up to bowl", Vector2(cx, h - 51), 27, Color(1, 1, 1, 0.95))
	# frame pips
	for i in frames_total:
		var p := Vector2(w - 178.0 + i * 36.0, 220)
		var colr := Color(accent(), 0.95) if i + 1 == frame_no else \
			(Color(0.35, 0.95, 0.6, 0.9) if i + 1 < frame_no else Color(1, 1, 1, 0.30))
		c.draw_circle(p, 13.5, colr)
		dtext(c, str(i + 1), p, 22, Color(0.14, 0.10, 0.08))
	if msg_t > 0.0 and msg != "" and phase != PH_DECIDE:
		rrect(c, Rect2(50, 256, w - 100, 50), 24, Color(0, 0, 0, 0.58))
		dtext(c, msg, Vector2(cx, 281), 30, accent())

func draw_menu_art(c: Control) -> void:
	var center := Vector2(W() * 0.5, H() * 0.365 + sin(time_alive * 2.2) * 6.0)
	c.draw_circle(center, 122, Color(accent(), 0.15))
	c.draw_arc(center, 122, 0, TAU, 48, Color(1, 1, 1, 0.4), 3.0, true)
	# wooden lane sliver
	c.draw_polygon(PackedVector2Array([center + Vector2(-104, 118), center + Vector2(104, 118),
		center + Vector2(70, 8), center + Vector2(-70, 8)]),
		PackedColorArray([Color(0.72, 0.52, 0.32)]))
	for i in range(-2, 3):
		c.draw_line(center + Vector2(i * 38.0, 116), center + Vector2(i * 26.0, 12),
			Color(0.52, 0.36, 0.20, 0.6), 3.0, true)
	# wooden pin rack
	var spots: Array = [Vector2(0, 6), Vector2(-44, -26), Vector2(44, -26),
		Vector2(-84, -58), Vector2(0, -58), Vector2(84, -58)]
	for i in range(spots.size() - 1, -1, -1):
		var sp: Vector2 = spots[i]
		_draw_pin(c, center + sp, 27.0, 0.0, 1.0, i == 4)
	# jester sneaking in with a pin, iron ball waiting
	_draw_jester(c, center + Vector2(108, 66), 0.72, time_alive * 6.0, true)
	_draw_pin(c, center + Vector2(108, -22), 19.0, 0.12, 1.0, true)
	_draw_ball(c, center + Vector2(-52, 92), 30)
	_draw_torch(c, center + Vector2(-112, -66), 0.8)
	c.draw_polygon(star_points(center + Vector2(-104, 66), 18, 8.5), PackedColorArray([accent()]))

func selftest_step(_i: int) -> void:
	if phase == PH_DECIDE:
		# bribe the mischief away while coins last
		if coins > 0:
			press(_bribe_rect().get_center())
		else:
			press(_let_rect().get_center())
		return
	if phase != PH_AIM or dragging:
		return
	# search start + spin, simulating hook, portcullis bounce and the
	# heavy pins' short chain reach, and bowl the best pocket line
	var best_start := 0.0
	var best_spin := 0.0
	var best_value := -1e9
	var try_power := 0.90
	for si in range(-10, 11):
		var start_lx := float(si) * 0.08
		for spi in range(-10, 11):
			var try_spin := float(spi) * 0.1
			var lx := start_lx
			var vx := 0.0
			var t := 0.02
			var speed := 0.56 + try_power * 0.60
			var dt := 1.0 / 60.0
			var hit_set: Array[int] = []
			for step in 110:
				speed = maxf(0.0, speed - dt * 0.045)
				t += speed * dt
				var hook := clampf((t - 0.42) / 0.42, 0.0, 1.0)
				vx += try_spin * 0.74 * hook * dt
				lx += vx * dt
				if guards_up and absf(lx) > 0.98 and t < 0.62:
					lx = signf(lx) * 0.98
					vx = -vx * 0.55 - signf(lx) * 0.14
				if absf(lx) > 1.04 and t < 0.80:
					break
				for pi in pins.size():
					var p: Dictionary = pins[pi]
					if not bool(p["standing"]) or pi in hit_set:
						continue
					if t >= float(p["t"]) - 0.012 and absf(lx - float(p["x"])) < 0.28:
						hit_set.append(pi)
				if t > 1.0:
					break
			var reached: Array[int] = hit_set.duplicate()
			var grew := true
			while grew:
				grew = false
				for pi in pins.size():
					if pi in reached or not bool(pins[pi]["standing"]):
						continue
					for qi in reached:
						var dx := float(pins[pi]["x"]) - float(pins[qi]["x"])
						var dtt := (float(pins[pi]["t"]) - float(pins[qi]["t"])) * 3.0
						if sqrt(dx * dx + dtt * dtt) < 0.36:
							reached.append(pi)
							grew = true
							break
			var value := float(reached.size()) * 10.0 + float(hit_set.size())
			if value > best_value:
				best_value = value
				best_start = start_lx
				best_spin = try_spin
	var press_pos := Vector2(_sx(best_start, 0.02), 1080)
	press(press_pos)
	drag(press_pos + Vector2(best_spin * 170.0, -try_power * 300.0), Vector2.ZERO)
	release(press_pos)
