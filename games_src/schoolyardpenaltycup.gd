# Schoolyard Penalty Cup — a tournament ladder of five schoolyard
# keepers, each with a readable TELL and an exploitable habit:
# Stan the Statue never moves (corners are free, centre is his),
# Early Eddie dives before you kick (wait for the sprawl, go the
# other way), Guessing Gus glances where he will dive, Watchful
# Wanda follows your aim (fake one side, flick to the other), and
# High Hilda guards the top from a bench (keep it low). Drag to
# place your shot, release to strike. Score 2 past each keeper
# before 2 misses to climb the ladder and lift the cup.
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
	return "▶  RESUME KEEPER %d/5" % (int(sv["keeper"]) + 1)

func _round_load() -> Dictionary:
	var cf := ConfigFile.new()
	if cf.load("user://round.cfg") != OK or _round_int(cf, "v", 1, 1) == -9999:
		return {}
	var lvl := _round_int(cf, "level", 1, 999)
	var keeper := _round_int(cf, "keeper", 0, 4)
	var kicks := _round_int(cf, "kicks", 0, 3)
	var goals := _round_int(cf, "goals", 0, 2)
	var tot := _round_int(cf, "total_goals", 0, 10)
	var scr := _round_int(cf, "score", 0, 60000)
	var res := _round_int(cf, "result", 0, 1)
	var kstate: Variant = cf.get_value("round", "keeper_state", "")
	if lvl == -9999 or keeper == -9999 or kicks == -9999 or goals == -9999 \
			or tot == -9999 or scr == -9999 or res == -9999 \
			or not (kstate is String) or (kstate as String).length() != 5:
		return {}
	for ch in kstate as String:
		if ch != "0" and ch != "1":
			return {}
	return {"level": lvl, "keeper": keeper, "kicks": kicks, "goals": goals,
		"total_goals": tot, "score": scr, "result": res, "keeper_state": kstate}

func _round_save() -> void:
	if not _round_active or phase == PH_FLIGHT or phase == PH_DONE:
		return  # checkpoint is kick-start (aim) or kick-resolved (result)
	if keeper_idx == 0 and kicks_used == 0 and goals_this == 0 and score == 0:
		return
	var ks := ""
	for s in keeper_state:
		ks += str(s)
	var cf := ConfigFile.new()
	cf.set_value("round", "v", 1)
	cf.set_value("round", "level", level)
	cf.set_value("round", "keeper", keeper_idx)
	cf.set_value("round", "kicks", kicks_used)
	cf.set_value("round", "goals", goals_this)
	cf.set_value("round", "total_goals", total_goals)
	cf.set_value("round", "score", score)
	cf.set_value("round", "result", 1 if phase == PH_RESULT else 0)
	cf.set_value("round", "keeper_state", ks)
	cf.save("user://round.cfg")

func _round_apply(sv: Dictionary) -> void:
	keeper_idx = int(sv["keeper"])
	kicks_used = int(sv["kicks"])
	goals_this = int(sv["goals"])
	total_goals = int(sv["total_goals"])
	score = int(sv["score"])
	var ks := str(sv["keeper_state"])
	for i in 5:
		keeper_state[i] = 1 if ks[i] == "1" else 0
	if int(sv["result"]) == 1:
		# Quit during the result beat: replay it into _after_kick(),
		# which applies the keeper-beaten bonus / next keeper / cup
		# result exactly once (none of that had run yet when saved).
		phase = PH_RESULT
		result_t = 0.7
		outcome = 0
		hit_post = false
		result_text = ""
		ball_pos = _spot()
	else:
		_new_kick()  # fresh tell for the resumed kick; counters kept
	msg = "Resumed — keeper %d: %s" % [keeper_idx + 1, NAMES[keeper_idx]]
	msg_t = 1.8

const PH_AIM := 0
const PH_FLIGHT := 1
const PH_RESULT := 2
const PH_DONE := 3
# keeper ids in ladder order
const K_STAN := 0
const K_EDDIE := 1
const K_GUS := 2
const K_WANDA := 3
const K_HILDA := 4

const NAMES: Array = ["Stan the Statue", "Early Eddie", "Guessing Gus",
	"Watchful Wanda", "High Hilda"]
const HABITS: Array = [
	"Stan never moves. Corners are free!",
	"Eddie dives EARLY. Wait, go the other way!",
	"Gus glances where he dives. Go opposite!",
	"Wanda watches your aim. Fake, then flick!",
	"Hilda guards the top. Keep it low!"]
const SHIRTS: Array = [Color(0.55, 0.58, 0.65), Color(0.95, 0.55, 0.15),
	Color(0.25, 0.65, 0.35), Color(0.85, 0.30, 0.55), Color(0.30, 0.45, 0.90)]
const SKINS: Array = [Color(0.92, 0.72, 0.55), Color(0.62, 0.42, 0.30),
	Color(0.80, 0.58, 0.42), Color(0.96, 0.80, 0.64), Color(0.55, 0.36, 0.26)]

var phase: int = PH_AIM
var keeper_idx: int = 0
var kicks_used: int = 0         # this keeper
var goals_this: int = 0         # this keeper (need 2)
var total_goals: int = 0
var keeper_state: Array[int] = [0, 0, 0, 0, 0]  # 0 waiting 1 beaten
var aiming: bool = false
var aim_pos := Vector2(640, 300)
var eddie_t: float = 0.0
var eddie_side: int = 1
var gus_side: int = 1
var gus_glance: int = 1
var wanda_x: float = 640.0
var shot_pos := Vector2.ZERO
var ball_pos := Vector2(640, 625)
var ball_t: float = 0.0
var outcome: int = 0            # 1 goal, 0 miss/post, -1 saved
var outcome_pts: int = 0
var exploit: bool = false
var hit_post: bool = false
var result_text: String = ""
var result_t: float = 0.0
var msg: String = ""
var msg_t: float = 0.0
var kids: Array = []
var bot_stage: int = 0
var bot_wait: int = 0

func game_config() -> Dictionary:
	return {
		"title": "Schoolyard Penalty Cup",
		"subtitle": "Read the keeper. Beat the ladder.",
		"howto": "Five schoolyard keepers stand between you and the cup. Each has a TELL — a habit you can read and punish.\n\nStan the Statue never moves: corners are free, the centre is his. Early Eddie dives before you kick: wait for him to sprawl, then put it the other way. Guessing Gus glances at the side he will dive to. Watchful Wanda follows your aim, so fake one side and flick to the other. High Hilda guards the top of the goal from a bench: keep it low.\n\nDrag on the goal to place your shot, release to strike. Mind the posts! Score 2 past each keeper before 2 misses, climb the whole ladder, and lift the cup.",
		"hint": "Read his tell, then place it",
		"motif": "schoolpenalty",
		"has_levels": true,
		"bg_top": Color(0.357, 0.663, 0.910), "bg_bot": Color(0.855, 0.663, 0.427),
		"accent": Color(0.902, 0.212, 0.212), "accent2": Color(1.0, 0.831, 0.0),
		"panel": Color(0.08, 0.14, 0.30, 0.94),
		"ink": Color(1, 1, 1),
	}

func _goal() -> Rect2:
	return Rect2(340, 140, 600, 310)

func _spot() -> Vector2:
	return Vector2(640, 625)

func reset_game() -> void:
	var _sv := _round_take()
	if not _sv.is_empty():
		level = int(_sv["level"])
	keeper_idx = 0
	total_goals = 0
	keeper_state = [0, 0, 0, 0, 0]
	msg = ""
	msg_t = 0.0
	kids.clear()
	var r := RandomNumberGenerator.new()
	r.seed = 10101 + level
	var cols: Array[Color] = [Color(0.90, 0.35, 0.32), Color(0.30, 0.55, 0.95),
		Color(0.95, 0.85, 0.45), Color(0.35, 0.80, 0.55), Color(0.85, 0.45, 0.85)]
	for i in 14:
		var left_side := i < 7
		kids.append({"x": r.randf_range(36.0, 292.0) if left_side else r.randf_range(988.0, 1244.0),
			"y": r.randf_range(486.0, 600.0), "c": cols[r.randi_range(0, 4)],
			"s": SKINS[r.randi_range(0, 4)], "ph": r.randf() * TAU})
	_new_keeper()
	_round_active = true
	_round_wiped = false
	if not _sv.is_empty():
		_round_apply(_sv)
	_round_save()

func _new_keeper() -> void:
	kicks_used = 0
	goals_this = 0
	msg = "Keeper %d: %s" % [keeper_idx + 1, NAMES[keeper_idx]]
	msg_t = 2.0
	_new_kick()

func _new_kick() -> void:
	phase = PH_AIM
	aiming = false
	aim_pos = Vector2(640, 300)
	ball_pos = _spot()
	ball_t = 0.0
	eddie_t = 0.0
	eddie_side = 1 if rng.randf() < 0.5 else -1
	gus_side = 1 if rng.randf() < 0.5 else -1
	# his glance is honest early on; at higher levels he sometimes fakes it
	var fake_p := clampf(0.10 * float(level - 1), 0.0, 0.35)
	gus_glance = -gus_side if rng.randf() < fake_p else gus_side
	wanda_x = 640.0
	bot_stage = 0
	bot_wait = 0
	_round_save()

# ---------------------------------------------------------------- input
func press(pos: Vector2) -> void:
	if phase != PH_AIM or pos.y > 540.0:
		return
	aiming = true
	aim_pos = _clamp_aim(pos)
	sfx("tap", 1.1)

func drag(pos: Vector2, _rel: Vector2) -> void:
	if aiming and phase == PH_AIM:
		aim_pos = _clamp_aim(pos)

func release(_pos: Vector2) -> void:
	if not aiming or phase != PH_AIM:
		return
	aiming = false
	_shoot()

func _clamp_aim(pos: Vector2) -> Vector2:
	return Vector2(clampf(pos.x, 252.0, 1028.0), clampf(pos.y, 66.0, 526.0))

# ------------------------------------------------------------ keeper logic
func _eddie_cycle() -> float:
	return maxf(2.5, 3.4 - 0.25 * float(level - 1))

func _eddie_frac() -> float:
	return fmod(eddie_t, _eddie_cycle()) / _eddie_cycle()

func _eddie_sprawled() -> bool:
	var f := _eddie_frac()
	return f >= 0.30 and f < 0.68

func _shoot() -> void:
	shot_pos = aim_pos
	var g := _goal()
	var inside := g.has_point(shot_pos)
	hit_post = inside and (shot_pos.x < g.position.x + 17.0
		or shot_pos.x > g.position.x + g.size.x - 17.0
		or shot_pos.y < g.position.y + 15.0)
	exploit = false
	var saved := false
	var dx := shot_pos.x - 640.0
	match keeper_idx:
		K_STAN:
			saved = absf(dx) < 162.0 + float(mini(level, 8)) * 6.0  # cap: reach 210 < post 253, else Stan saves everything L16+ (Pass 10)
			exploit = absf(dx) >= 200.0
		K_EDDIE:
			if _eddie_sprawled():
				saved = signf(dx) == float(eddie_side) and absf(dx) > 50.0 \
					and shot_pos.y > 298.0
				exploit = true
			else:
				var glove := Vector2(640.0 + float(eddie_side) * 185.0, 302.0)
				saved = shot_pos.distance_to(glove) < 104.0
		K_GUS:
			var glove2 := Vector2(640.0 + float(gus_side) * 198.0, 296.0)
			saved = signf(dx) == float(gus_side) and absf(dx) > 58.0 \
				and shot_pos.distance_to(glove2) < 126.0
			exploit = signf(dx) != float(gus_side) and absf(dx) > 58.0
		K_WANDA:
			saved = shot_pos.distance_to(Vector2(wanda_x, 304.0)) < 117.0
			exploit = absf(shot_pos.x - wanda_x) > 195.0
		K_HILDA:
			if shot_pos.y < 268.0:
				saved = absf(dx) < 252.0
			elif shot_pos.y < 336.0:
				saved = absf(dx) < 146.0
			exploit = shot_pos.y >= 336.0
	if not inside or hit_post:
		outcome = 0
		exploit = false
	elif saved:
		outcome = -1
		exploit = false
	else:
		outcome = 1
	outcome_pts = 0
	if outcome == 1:
		var corner := absf(dx) > 185.0 and (shot_pos.y < 238.0 or shot_pos.y > 356.0)
		outcome_pts = 150 if corner else 100
	phase = PH_FLIGHT
	ball_t = 0.0
	sfx("shoot", 0.95)
	buzz(28)
	burst(_spot() + Vector2(0, 20), Color(0.95, 0.90, 0.80), 12, 180.0)

func tick_game(delta: float) -> void:
	msg_t = maxf(0.0, msg_t - delta)
	if phase == PH_AIM:
		if keeper_idx == K_EDDIE:
			var before := int(eddie_t / _eddie_cycle())
			eddie_t += delta
			if int(eddie_t / _eddie_cycle()) != before:
				eddie_side = 1 if rng.randf() < 0.5 else -1
		elif keeper_idx == K_WANDA:
			var target := clampf(aim_pos.x, 412.0, 868.0) if aiming else 640.0
			var rate := 2.1 + float(mini(level, 8)) * 0.35  # cap Wanda tracking (Pass 10)
			wanda_x += (target - wanda_x) * (1.0 - exp(-rate * delta))
	elif phase == PH_FLIGHT:
		ball_t += delta / 0.48
		var t := clampf(ball_t, 0.0, 1.0)
		var e := 1.0 - pow(1.0 - t, 1.8)
		ball_pos = _spot().lerp(shot_pos, e)
		ball_pos.y -= sin(t * PI) * 26.0
		if ball_t >= 1.0:
			_resolve()
	elif phase == PH_RESULT:
		result_t -= delta
		if outcome == -1:
			ball_pos += Vector2(signf(shot_pos.x - 640.0) * 130.0 + 40.0, 190.0) * delta
		elif outcome == 0 and hit_post:
			ball_pos += Vector2(-signf(shot_pos.x - 640.0) * 170.0, 150.0) * delta
		if result_t <= 0.0:
			_after_kick()

func _resolve() -> void:
	phase = PH_RESULT
	result_t = 0.95
	kicks_used += 1
	var pop_y := maxf(shot_pos.y - 58.0, 196.0)
	if outcome == 1:
		goals_this += 1
		total_goals += 1
		result_text = "GOAL!"
		add_score(outcome_pts, Vector2(shot_pos.x, pop_y), accent2())
		if exploit:
			add_score(50)
			popup(Vector2(shot_pos.x, pop_y + 70.0), "Read the tell! +50", accent())
		burst(shot_pos, accent2(), 26, 320.0)
		burst(shot_pos, accent(), 16, 240.0)
		sfx("success", 1.05)
		buzz(45)
	elif outcome == -1:
		result_text = "SAVED!"
		var why: String = ["Stan didn't even blink!", "Eddie was already there!",
			"Gus guessed right!", "Wanda read your aim!", "Hilda owns the top!"][keeper_idx]
		popup(Vector2(shot_pos.x, pop_y), why, Color.WHITE)
		burst(shot_pos, Color.WHITE, 14, 220.0)
		sfx("hit", 0.85)
		do_shake(4.0)
	else:
		result_text = "OFF THE POST!" if hit_post else "WIDE!"
		popup(Vector2(shot_pos.x, pop_y),
			"Clang! Too cute." if hit_post else "Into the fence!", Color.WHITE)
		sfx("bounce", 0.7) if hit_post else sfx("fail", 1.1)
		if hit_post:
			do_shake(5.0)
			burst(shot_pos, Color(1, 0.9, 0.5), 16, 260.0)
	_round_save()

func _after_kick() -> void:
	if goals_this >= 2:
		keeper_state[keeper_idx] = 1
		add_score(150)
		if keeper_idx >= 4:
			phase = PH_DONE
			_round_finish()
			game_over(true, "Cup lifted! All five keepers beaten, %d goals scored." % total_goals)
			return
		popup(Vector2(640, 512), "%s beaten! +150" % NAMES[keeper_idx], accent2())
		sfx("levelup", 1.0)
		keeper_idx += 1
		_new_keeper()
		return
	if kicks_used - goals_this >= 2:
		phase = PH_DONE
		_round_finish()
		game_over(false, "%s stops your cup run. Watch the tell, then punish it!" % NAMES[keeper_idx])
		return
	_new_kick()

func hud_text() -> String:
	return "Cup %d/5 • G %d/2" % [keeper_idx + 1, goals_this]

# ---------------------------------------------------------------- drawing
# No draw_set_transform anywhere: menu art stays centre-relative so
# core's landscape two-column menu transform remains intact.
func _draw_keeper(c: Control, center: Vector2, lean: float, arms: float,
		sprawl: float, folded: bool, glance: float, kid: int) -> void:
	var skin: Color = SKINS[kid]
	var shirt: Color = SHIRTS[kid]
	var top := center + Vector2(lean * 46.0, -52.0 + sprawl * 66.0)
	var splay := 30.0 + sprawl * 74.0
	# legs (sprawl splays them wide)
	c.draw_line(center + Vector2(-9, 26), center + Vector2(-splay - lean * 14.0, 90 + sprawl * 6.0),
		Color(0.16, 0.18, 0.30), 15.0, true)
	c.draw_line(center + Vector2(9, 26), center + Vector2(splay - lean * 14.0, 90 + sprawl * 6.0),
		Color(0.16, 0.18, 0.30), 15.0, true)
	c.draw_circle(center + Vector2(-splay - lean * 14.0, 94 + sprawl * 6.0), 10, Color(0.95, 0.95, 0.95))
	c.draw_circle(center + Vector2(splay - lean * 14.0, 94 + sprawl * 6.0), 10, Color(0.95, 0.95, 0.95))
	# torso with school stripe
	rrect(c, Rect2(top + Vector2(-30, 0), Vector2(60, 64)), 14, shirt, Color(1, 1, 1, 0.55), 2)
	c.draw_rect(Rect2(top + Vector2(-30, 40), Vector2(60, 9)), Color.WHITE)
	# arms: folded (Stan), wide/up (others), flung out when sprawled
	if folded:
		c.draw_line(top + Vector2(-26, 16), top + Vector2(20, 38), shirt.darkened(0.15), 14.0, true)
		c.draw_line(top + Vector2(26, 16), top + Vector2(-20, 38), shirt.darkened(0.28), 14.0, true)
		c.draw_circle(top + Vector2(22, 39), 9, skin)
		c.draw_circle(top + Vector2(-22, 39), 9, skin)
	else:
		var hand_l := top + Vector2(-80 + lean * 34.0 - sprawl * 26.0,
			14.0 - arms * 56.0 + sprawl * 52.0)
		var hand_r := top + Vector2(80 + lean * 34.0 + sprawl * 26.0,
			14.0 - arms * 56.0 + sprawl * 52.0)
		c.draw_line(top + Vector2(-25, 12), hand_l, shirt.darkened(0.12), 14.0, true)
		c.draw_line(top + Vector2(25, 12), hand_r, shirt.darkened(0.12), 14.0, true)
		c.draw_circle(hand_l, 13, skin)
		c.draw_circle(hand_r, 13, skin)
	# head; glance shifts the eyes (Gus's tell, Wanda's stare)
	var head := top + Vector2(glance * 5.0, -25)
	c.draw_circle(head, 23, skin)
	match kid:
		K_STAN:  # flat cap, utterly unbothered
			rrect(c, Rect2(head + Vector2(-24, -26), Vector2(48, 15)), 7, Color(0.30, 0.32, 0.40))
			c.draw_rect(Rect2(head + Vector2(-27, -13), Vector2(54, 6)), Color(0.22, 0.24, 0.32))
		K_EDDIE:  # backwards cap
			c.draw_arc(head + Vector2(0, -6), 23, PI, TAU, 18, Color(0.95, 0.55, 0.15), 13.0, true)
			c.draw_rect(Rect2(head + Vector2(-38, -16), Vector2(22, 7)), Color(0.85, 0.45, 0.10))
		K_GUS:  # big glasses
			c.draw_arc(head + Vector2(0, -7), 23, PI * 1.05, PI * 1.95, 18, Color(0.25, 0.16, 0.10), 12.0, true)
			c.draw_arc(head + Vector2(-10, -1), 9, 0, TAU, 18, Color(0.15, 0.15, 0.20), 3.0, true)
			c.draw_arc(head + Vector2(10, -1), 9, 0, TAU, 18, Color(0.15, 0.15, 0.20), 3.0, true)
		K_WANDA:  # ponytail
			c.draw_arc(head + Vector2(0, -6), 23, PI * 1.02, PI * 1.98, 18, Color(0.35, 0.20, 0.10), 13.0, true)
			c.draw_line(head + Vector2(19, -14), head + Vector2(34, 22), Color(0.35, 0.20, 0.10), 11.0, true)
			c.draw_circle(head + Vector2(20, -15), 6, accent())
		K_HILDA:  # bun + headband
			c.draw_circle(head + Vector2(0, -27), 11, Color(0.16, 0.12, 0.10))
			c.draw_arc(head + Vector2(0, -5), 23, PI * 1.08, PI * 1.92, 18, accent2(), 8.0, true)
	c.draw_circle(head + Vector2(-8 + glance * 4.0, -1), 3.2, Color(0.10, 0.10, 0.12))
	c.draw_circle(head + Vector2(8 + glance * 4.0, -1), 3.2, Color(0.10, 0.10, 0.12))
	if sprawl > 0.4:
		c.draw_arc(head + Vector2(0, 15), 8, PI * 1.15, PI * 1.85, 14, Color(0.35, 0.18, 0.12), 3.5, true)
	elif folded:
		c.draw_line(head + Vector2(-7, 11), head + Vector2(7, 11), Color(0.35, 0.18, 0.12), 3.5, true)
	else:
		c.draw_arc(head + Vector2(0, 7), 8, 0.15 * PI, 0.85 * PI, 14, Color(0.35, 0.18, 0.12), 3.5, true)

func _keeper_pose() -> Array:
	# [center, lean, arms, sprawl, folded, glance]
	var base := Vector2(640, 356)
	var bounce := absf(sin(time_alive * 4.4)) * 7.0
	if phase == PH_AIM:
		match keeper_idx:
			K_STAN:
				return [base, 0.0, 0.0, 0.0, true, 0.0]
			K_EDDIE:
				var f := _eddie_frac()
				if f < 0.16:
					return [base + Vector2(0, -bounce), 0.0, 0.3, 0.0, false, float(eddie_side) * 0.4]
				elif f < 0.30:  # the tell: deep crouch, leaning his way
					var k := (f - 0.16) / 0.14
					return [base + Vector2(float(eddie_side) * 26.0 * k, 16.0 * k),
						float(eddie_side) * 0.55 * k, -0.2, 0.0, false, float(eddie_side)]
				elif f < 0.68:  # sprawled: strike now, other side!
					return [base + Vector2(float(eddie_side) * 150.0, 30), float(eddie_side), 0.2, 1.0, false, 0.0]
				else:  # scrambling up
					var k2 := (f - 0.68) / 0.17
					return [base + Vector2(float(eddie_side) * 150.0 * (1.0 - k2), 30.0 * (1.0 - k2)),
						float(eddie_side) * (1.0 - k2), 0.3, 1.0 - k2, false, 0.0]
			K_GUS:
				return [base + Vector2(float(gus_glance) * 12.0, -bounce),
					float(gus_glance) * 0.22, 0.35, 0.0, false, float(gus_glance)]
			K_WANDA:
				var stare := clampf((aim_pos.x - wanda_x) / 220.0, -1.0, 1.0) if aiming else 0.0
				return [Vector2(wanda_x, 356 - bounce * 0.5), stare * 0.3, 0.4, 0.0, false, stare]
			K_HILDA:
				return [Vector2(640, 252 - bounce * 0.4), sin(time_alive * 2.0) * 0.10, 0.85, 0.0, false, 0.0]
	if phase == PH_FLIGHT or phase == PH_RESULT:
		var t := clampf(ball_t, 0.0, 1.0)
		var e := 1.0 - pow(1.0 - t, 2.0)
		match keeper_idx:
			K_STAN:
				return [base, 0.0, 0.0, 0.0, true, signf(shot_pos.x - 640.0)]
			K_EDDIE:
				if exploit or (_eddie_sprawled() and outcome != -1):
					return [base + Vector2(float(eddie_side) * 150.0, 30), float(eddie_side), 0.2, 1.0, false, 0.0]
				var dive := Vector2(640.0 + float(eddie_side) * 150.0, 372)
				return [base.lerp(dive, e), float(eddie_side) * e, e, e * 0.7, false, 0.0]
			K_GUS:
				var dive2 := Vector2(640.0 + float(gus_side) * 162.0, 366)
				return [base.lerp(dive2, e), float(gus_side) * e, e, e * 0.6, false, float(gus_side)]
			K_WANDA:
				var dive3 := Vector2(wanda_x + clampf(shot_pos.x - wanda_x, -90.0, 90.0) * e, 356)
				return [dive3, clampf((shot_pos.x - wanda_x) / 200.0, -1.0, 1.0) * e, e, 0.0, false,
					clampf((shot_pos.x - wanda_x) / 200.0, -1.0, 1.0)]
			K_HILDA:
				return [Vector2(640 + clampf(shot_pos.x - 640.0, -120.0, 120.0) * e, 252), 0.0, 0.9, 0.0, false, 0.0]
	return [base, 0.0, 0.0, 0.0, false, 0.0]

func _draw_ball(c: Control, p: Vector2, r: float) -> void:
	c.draw_circle(p + Vector2(0, r * 0.7), r * 0.95, Color(0, 0, 0, 0.25))
	c.draw_circle(p, r, Color(0.98, 0.98, 0.99))
	c.draw_arc(p, r, 0, TAU, 32, Color(0.35, 0.38, 0.45), 2.5, true)
	var spin := time_alive * 1.2 + ball_t * 12.0
	c.draw_circle(p, r * 0.33, accent())
	for i in 5:
		var a := spin + i * TAU / 5.0
		c.draw_circle(p + Vector2(cos(a), sin(a)) * r * 0.78, r * 0.19, Color(0.16, 0.20, 0.35))
	c.draw_circle(p + Vector2(-r * 0.36, -r * 0.42), r * 0.22, Color(1, 1, 1, 0.9))

func draw_game(c: Control) -> void:
	var w := W()
	var h := H()
	var g := _goal()
	# --- school building behind the goal
	c.draw_rect(Rect2(0, 96, w, 354), Color(0.72, 0.42, 0.30))
	for row in 9:
		for col_i in 16:
			var bx := col_i * 82.0 + (41.0 if row % 2 == 1 else 0.0) - 20.0
			c.draw_rect(Rect2(bx, 104 + row * 40, 74, 32), Color(0.76, 0.46, 0.33))
	for i in 6:  # classroom windows with paper stars
		var wx := 66.0 + i * 208.0
		if wx > 300.0 and wx < 900.0:
			continue
		rrect(c, Rect2(wx, 150, 118, 128), 8, Color(0.62, 0.80, 0.95), Color(0.95, 0.93, 0.88), 6)
		c.draw_line(Vector2(wx + 59, 150), Vector2(wx + 59, 278), Color(0.95, 0.93, 0.88), 5.0, true)
		c.draw_polygon(star_points(Vector2(wx + 30, 196), 15, 7), PackedColorArray([accent2()]))
		c.draw_polygon(star_points(Vector2(wx + 88, 232), 12, 5.5), PackedColorArray([accent()]))
	rrect(c, Rect2(430, 104, 420, 44), 12, Color(0.16, 0.22, 0.45, 0.95))
	dtext(c, "RIVERSIDE SCHOOL", Vector2(640, 126), 30, Color.WHITE)
	# bunting across the yard
	for i in 17:
		var bx2 := 24.0 + i * 76.0
		var by := 168.0 + sin(float(i) / 16.0 * PI) * 26.0
		var bcol: Color = [accent(), accent2(), Color(0.30, 0.75, 0.45), Color(0.35, 0.60, 0.95)][i % 4]
		c.draw_polygon(PackedVector2Array([Vector2(bx2 - 17, by), Vector2(bx2 + 17, by),
			Vector2(bx2, by + 34)]), PackedColorArray([bcol]))
	# --- asphalt yard with chalk lines
	c.draw_rect(Rect2(0, 450, w, h - 450), Color(0.42, 0.43, 0.47))
	for i in 7:
		c.draw_rect(Rect2(i * w / 7.0, 450, w / 7.0, h - 450),
			Color(0.45, 0.46, 0.50) if i % 2 == 0 else Color(0.40, 0.41, 0.45))
	var chalk := Color(1, 1, 1, 0.8)
	c.draw_line(Vector2(250, 474), Vector2(1030, 474), chalk, 5.0, true)
	c.draw_line(Vector2(250, 474), Vector2(140, 720), chalk, 5.0, true)
	c.draw_line(Vector2(1030, 474), Vector2(1140, 720), chalk, 5.0, true)
	c.draw_arc(_spot() + Vector2(0, 24), 118, PI * 0.08, PI * 0.92, 36, chalk, 5.0, true)
	c.draw_circle(_spot() + Vector2(0, 28), 7, chalk)
	# hopscotch chalk, lower left
	for i in 4:
		rrect(c, Rect2(66 + (i % 2) * 56, 596 + (i / 2) * 52, 50, 46), 6,
			Color(1, 1, 1, 0.10), chalk, 3)
	# watching kids along both sides
	for kid in kids:
		var kp := Vector2(float(kid["x"]), float(kid["y"])
			- absf(sin(time_alive * 5.0 + float(kid["ph"]))) * 6.0)
		c.draw_circle(kp + Vector2(0, 34), 17, Color(0, 0, 0, 0.18))
		rrect(c, Rect2(kp + Vector2(-15, -6), Vector2(30, 38)), 10, kid["c"])
		c.draw_circle(kp + Vector2(0, -22), 15, kid["s"])
		c.draw_line(kp + Vector2(-13, 2), kp + Vector2(-26, -22), kid["s"], 9.0, true)
		c.draw_line(kp + Vector2(13, 2), kp + Vector2(26, -22), kid["s"], 9.0, true)
	# --- goal: net, zone tints, coats for posts (schoolyard!)
	c.draw_rect(g, Color(0.10, 0.16, 0.30, 0.82))
	if phase == PH_AIM:
		var zw := g.size.x / 3.0
		var zh := g.size.y / 2.0
		for row_i in 2:
			for col_i in 3:
				var gold := col_i != 1
				c.draw_rect(Rect2(g.position + Vector2(col_i * zw, row_i * zh), Vector2(zw, zh)),
					Color(accent2() if gold else accent(), 0.13 if gold else 0.10))
	for i in range(0, 13):
		var x := g.position.x + i * g.size.x / 12.0
		c.draw_line(Vector2(x, g.position.y), Vector2(x, g.position.y + g.size.y),
			Color(1, 1, 1, 0.30), 2.0, true)
	for i in range(0, 7):
		var y := g.position.y + i * g.size.y / 6.0
		c.draw_line(Vector2(g.position.x, y), Vector2(g.position.x + g.size.x, y),
			Color(1, 1, 1, 0.26), 2.0, true)
	# Hilda's bench
	if keeper_idx == K_HILDA:
		rrect(c, Rect2(512, 348, 256, 20), 6, Color(0.55, 0.36, 0.20), Color(0.40, 0.25, 0.13), 3)
		c.draw_rect(Rect2(532, 368, 16, 82), Color(0.45, 0.29, 0.16))
		c.draw_rect(Rect2(732, 368, 16, 82), Color(0.45, 0.29, 0.16))
	# keeper
	var pose := _keeper_pose()
	_draw_keeper(c, pose[0], float(pose[1]), float(pose[2]), float(pose[3]),
		bool(pose[4]), float(pose[5]), keeper_idx)
	# white frame + jumper piles at the posts
	var frame_col := Color(0.97, 0.97, 0.98)
	c.draw_line(g.position + Vector2(0, g.size.y + 8), g.position + Vector2(0, -4), frame_col, 13.0, true)
	c.draw_line(g.position + Vector2(g.size.x, g.size.y + 8), g.position + Vector2(g.size.x, -4), frame_col, 13.0, true)
	c.draw_line(g.position + Vector2(-8, 0), g.position + Vector2(g.size.x + 8, 0), frame_col, 13.0, true)
	for px in [g.position.x, g.position.x + g.size.x]:
		rrect(c, Rect2(px - 30, 442, 60, 26), 10, Color(0.25, 0.40, 0.75))
		rrect(c, Rect2(px - 24, 424, 48, 22), 9, accent())
	# --- name plate (top left) + ladder panel (right)
	rrect(c, Rect2(18, 196, 308, 104), 18, Color(0, 0, 0, 0.55))
	dtext(c, NAMES[keeper_idx], Vector2(172, 228), 29, accent2())
	dtext(c, "Score 2 to beat %s" % NAMES[keeper_idx].split(" ")[-1],
		Vector2(172, 264), 26, Color.WHITE, false)
	for i in 2:
		var p := Vector2(132 + i * 76, 292 - 14)
		c.draw_circle(p, 13, Color(0.35, 0.95, 0.55) if i < goals_this else Color(1, 1, 1, 0.30))
		c.draw_arc(p, 13, 0, TAU, 24, Color.WHITE, 2.5, true)
	var lp := Rect2(980, 196, 276, 262)
	rrect(c, lp, 18, Color(0, 0, 0, 0.55))
	dtext(c, "CUP LADDER", lp.get_center() + Vector2(0, -104), 26, accent2())
	for i in 5:
		var ry := lp.position.y + 66.0 + i * 40.0
		var cur := i == keeper_idx
		if cur:
			rrect(c, Rect2(lp.position.x + 10, ry - 17, 256, 34), 10, Color(accent(), 0.85))
		var mark := "✓" if keeper_state[i] == 1 else ("▶" if cur else "•")
		dtext(c, "%s %s" % [mark, NAMES[i]], Vector2(lp.get_center().x, ry), 24,
			Color.WHITE if cur or keeper_state[i] == 1 else Color(1, 1, 1, 0.85))
	# trophy waiting by the ladder
	var tp := Vector2(1130, 522)
	c.draw_polygon(PackedVector2Array([tp + Vector2(-34, -44), tp + Vector2(34, -44),
		tp + Vector2(24, 2), tp + Vector2(-24, 2)]), PackedColorArray([Color(1.0, 0.80, 0.25)]))
	c.draw_arc(tp + Vector2(-36, -30), 16, PI * 0.5, PI * 1.5, 16, Color(1.0, 0.80, 0.25), 7.0, true)
	c.draw_arc(tp + Vector2(36, -30), 16, -PI * 0.5, PI * 0.5, 16, Color(1.0, 0.80, 0.25), 7.0, true)
	c.draw_rect(Rect2(tp + Vector2(-7, 2), Vector2(14, 22)), Color(0.85, 0.64, 0.16))
	rrect(c, Rect2(tp + Vector2(-28, 24), Vector2(56, 14)), 5, Color(0.45, 0.29, 0.16))
	c.draw_polygon(star_points(tp + Vector2(0, -24), 13, 6), PackedColorArray([accent()]))
	# --- aim reticle + dotted line
	if phase == PH_AIM and aiming:
		for k in range(1, 13):
			var t := float(k) / 15.0
			c.draw_circle(_spot().lerp(aim_pos, t), 6.5 - t * 2.5,
				Color(accent2(), 0.9 - t * 0.4))
		var ok := g.has_point(aim_pos)
		c.draw_arc(aim_pos, 30, 0, TAU, 36, accent2() if ok else accent(), 5.0, true)
		c.draw_circle(aim_pos, 6, accent2() if ok else accent())
	# ball
	var br := 29.0
	if phase == PH_FLIGHT:
		br = lerpf(29.0, 17.0, clampf(ball_t, 0.0, 1.0))
	elif phase == PH_RESULT:
		br = 17.0
	_draw_ball(c, ball_pos if phase != PH_AIM else _spot(), br)
	if phase == PH_AIM and not aiming:
		c.draw_arc(_spot(), 45.0 + sin(time_alive * 5.0) * 4.0, 0, TAU, 40,
			Color(accent2(), 0.8), 4.0, true)
	# --- habit plate (bottom) + messages
	rrect(c, Rect2(290, 656, 700, 50), 24, Color(0, 0, 0, 0.55))
	dtext(c, HABITS[keeper_idx], Vector2(640, 681), 26, Color.WHITE)
	if phase == PH_RESULT and result_text != "":
		rrect(c, Rect2(415, 492, 450, 84), 24, Color(0, 0, 0, 0.50))
		dtext(c, result_text, Vector2(640, 534), 54,
			Color(0.45, 1.0, 0.62) if outcome == 1 else accent2())
	elif msg_t > 0.0 and msg != "":
		rrect(c, Rect2(390, 492, 500, 52), 24, Color(0, 0, 0, 0.55))
		dtext(c, msg, Vector2(640, 518), 27, accent2())

func draw_menu_art(c: Control) -> void:
	# centre-relative only; never resets the canvas transform.
	var center := Vector2(W() * 0.5, H() * 0.36 + sin(time_alive * 2.2) * 6.0)
	c.draw_circle(center, 124, Color(accent2(), 0.18))
	c.draw_arc(center, 124, 0, TAU, 48, Color(1, 1, 1, 0.4), 3.0, true)
	# asphalt + mini goal
	rrect(c, Rect2(center + Vector2(-122, 66), Vector2(244, 50)), 10, Color(0.42, 0.43, 0.47))
	var g := Rect2(center + Vector2(-108, -84), Vector2(216, 140))
	c.draw_rect(g, Color(0.10, 0.16, 0.30, 0.85))
	for i in range(1, 7):
		var x := g.position.x + i * g.size.x / 7.0
		c.draw_line(Vector2(x, g.position.y), Vector2(x, g.position.y + g.size.y),
			Color(1, 1, 1, 0.35), 2.0, true)
	for i in range(1, 4):
		var y := g.position.y + i * g.size.y / 4.0
		c.draw_line(Vector2(g.position.x, y), Vector2(g.position.x + g.size.x, y),
			Color(1, 1, 1, 0.30), 2.0, true)
	c.draw_line(g.position + Vector2(0, g.size.y), g.position + Vector2(0, -4), Color.WHITE, 11.0, true)
	c.draw_line(g.position + Vector2(g.size.x, g.size.y), g.position + Vector2(g.size.x, -4), Color.WHITE, 11.0, true)
	c.draw_line(g.position + Vector2(-8, 0), g.position + Vector2(g.size.x + 8, 0), Color.WHITE, 11.0, true)
	# Eddie sprawled the wrong way, ball in the other corner
	_draw_keeper(c, center + Vector2(-44, 8), -1.0, 0.2, 1.0, false, 0.0, K_EDDIE)
	_draw_ball(c, center + Vector2(80, 36), 19)
	# trophy
	var tp := center + Vector2(112, -96)
	c.draw_polygon(PackedVector2Array([tp + Vector2(-26, -32), tp + Vector2(26, -32),
		tp + Vector2(18, 2), tp + Vector2(-18, 2)]), PackedColorArray([Color(1.0, 0.80, 0.25)]))
	c.draw_rect(Rect2(tp + Vector2(-5, 2), Vector2(10, 16)), Color(0.85, 0.64, 0.16))
	rrect(c, Rect2(tp + Vector2(-21, 18), Vector2(42, 11)), 4, Color(0.45, 0.29, 0.16))
	c.draw_polygon(star_points(center + Vector2(-112, -100), 19, 9), PackedColorArray([accent()]))

func selftest_step(_i: int) -> void:
	if phase != PH_AIM:
		return
	bot_wait += 1
	# play the tell, exactly as a human who read the habit plate would
	match keeper_idx:
		K_STAN:
			if bot_stage == 0 and bot_wait >= 4:
				press(Vector2(438, 402))
				bot_stage = 1
				bot_wait = 0
			elif bot_stage == 1 and bot_wait >= 4:
				release(aim_pos)
		K_EDDIE:
			# wait for the sprawl, then put it the other way
			if bot_stage == 0 and _eddie_frac() >= 0.36 and _eddie_frac() < 0.60:
				press(Vector2(640.0 - float(eddie_side) * 202.0, 218))
				bot_stage = 1
				bot_wait = 0
			elif bot_stage == 1 and bot_wait >= 3:
				release(aim_pos)
		K_GUS:
			if bot_stage == 0 and bot_wait >= 5:
				press(Vector2(640.0 - float(gus_glance) * 202.0, 402))
				bot_stage = 1
				bot_wait = 0
			elif bot_stage == 1 and bot_wait >= 4:
				release(aim_pos)
		K_WANDA:
			# fake left until she shuffles over, flick right, strike
			if bot_stage == 0 and bot_wait >= 3:
				press(Vector2(442, 402))
				bot_stage = 1
				bot_wait = 0
			elif bot_stage == 1 and bot_wait >= 22:
				drag(Vector2(842, 402), Vector2.ZERO)
				release(aim_pos)
		K_HILDA:
			if bot_stage == 0 and bot_wait >= 4:
				press(Vector2(438, 408))
				bot_stage = 1
				bot_wait = 0
			elif bot_stage == 1 and bot_wait >= 4:
				release(aim_pos)
