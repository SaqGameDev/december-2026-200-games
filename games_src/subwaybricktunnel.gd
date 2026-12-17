# Subway Brick Tunnel — brick breaker in a maintenance tunnel. The brick
# field advances toward your cart like tunnel segments, row after row.
# Breaking a glowing signal brick pauses the advance. Break the quota of
# bricks to reach the station before the tunnel reaches the danger line.
extends "res://scripts/core.gd"

const COLS := 8
const BRICK_H := 40.0
const PITCH := 48.0
const SPAWN_Y := 170.0
var row_cols: Array[Color] = [
	Color(0.36, 0.45, 0.55),         # slate
	Color(0.20, 0.55, 0.52),         # teal
	Color(0.72, 0.42, 0.30),         # rust
	Color(0.48, 0.40, 0.58)]         # mauve
var signal_col := Color(1.00, 0.69, 0.18)

var bricks: Array = []               # {rect, hp, maxhp, alive, signal, col}
var ball_p := Vector2.ZERO
var ball_v := Vector2.ZERO
var paddle_x: float = 360.0
var paddle_w: float = 176.0
var lives: int = 3
var broken: int = 0
var quota: int = 10
var advance_speed: float = 8.0
var pause_timer: float = 0.0
var pause_len: float = 6.0
var serve_wait: float = 0.0
var row_counter: int = 0
var signals_broken: int = 0

func game_config() -> Dictionary:
	return {
		"title": "Subway Brick Tunnel",
		"subtitle": "Hold back the advancing tunnel.",
		"howto": "Drag to move the maintenance cart and keep the headlamp ball bouncing.\n\nThe brick field advances toward you like tunnel segments, and new rows keep arriving at the far end. Break the quota of bricks to reach the station.\n\nGlowing amber signal bricks are the brake: breaking one pauses the advance for a few seconds. Watch the status pill at the top.\n\nIf the bricks cross the red danger line you lose a life and the emergency brake shoves the tunnel back. Losing the ball also costs a life. Higher levels: faster advance, bigger quota, riveted bricks.",
		"hint": "Drag the cart — break signal bricks!",
		"motif": "subwaytunnel",
		"has_levels": true,
		"bg_top": Color(0.08, 0.09, 0.12), "bg_bot": Color(0.14, 0.16, 0.20),
		"accent": Color(1.00, 0.69, 0.18), "accent2": Color(0.18, 0.77, 0.71),
		"panel": Color(0.10, 0.12, 0.16, 0.94),
	}

func _paddle_y() -> float: return H() - 150.0
func _danger_y() -> float: return H() - 265.0
func _ball_speed() -> float:
	return minf(1120.0, 920.0 + level * 25.0)

func reset_game() -> void:
	lives = 3
	broken = 0
	signals_broken = 0
	quota = 6 + mini(level - 1, 10) * 3  # cap 36: difficulty caps L9, quota was pure endurance (Pass 10)
	advance_speed = minf(20.0, 8.0 + (level - 1) * 1.6)
	pause_len = maxf(3.5, 6.5 - level * 0.3)
	pause_timer = 0.0
	paddle_x = W() / 2.0
	bricks.clear()
	row_counter = 0
	var rows := mini(8 + (level - 1) / 2, 10)
	for r in rows:
		_spawn_row(SPAWN_Y + 26.0 + r * PITCH)
	_serve()

func _spawn_row(y: float) -> void:
	var bw := (W() - 64.0) / COLS
	# 0-2 gap columns so the ball can slip into the field and ricochet
	var gaps := {}
	var gap_count := rng.randi_range(0, 2)
	while gaps.size() < gap_count:
		gaps[rng.randi_range(0, COLS - 1)] = true
	var present: Array[int] = []
	for ci in COLS:
		if not gaps.has(ci):
			present.append(ci)
	# every row carries 1-2 signal bricks: the brake is always reachable
	var signals := {}
	var signal_count := 1 + (1 if rng.randf() < 0.30 else 0)
	while signals.size() < mini(signal_count, present.size()):
		signals[present[rng.randi_range(0, present.size() - 1)]] = true
	var rivet_chance := 0.0 if level < 2 else minf(0.30, 0.08 + level * 0.02)
	for ci in present:
		var is_signal := signals.has(ci)
		var hp := 1
		if not is_signal and rng.randf() < rivet_chance:
			hp = 2
		bricks.append({
			"rect": Rect2(32 + ci * bw + 3, y, bw - 6, BRICK_H),
			"hp": hp, "maxhp": hp, "alive": true, "signal": is_signal,
			"col": signal_col if is_signal
				else row_cols[row_counter % row_cols.size()],
		})
	row_counter += 1

func _serve() -> void:
	ball_p = Vector2(paddle_x, _paddle_y() - 26.0)
	ball_v = Vector2(rng.randf_range(-0.38, 0.38), -1.0).normalized() \
		* _ball_speed()
	serve_wait = 0.35

func press(pos: Vector2) -> void:
	paddle_x = clampf(pos.x, paddle_w / 2.0 + 8, W() - paddle_w / 2.0 - 8)

func drag(pos: Vector2, _rel: Vector2) -> void:
	paddle_x = clampf(pos.x, paddle_w / 2.0 + 8, W() - paddle_w / 2.0 - 8)

func tick_game(delta: float) -> void:
	if serve_wait > 0.0:
		serve_wait -= delta
		ball_p = Vector2(paddle_x, _paddle_y() - 26.0)
	else:
		var steps := 4
		var sub := delta / steps
		for s in steps:
			_move_ball(sub)
			if state != ST_PLAYING:
				return
			if serve_wait > 0.0:
				break
	# the tunnel advances (unless a signal brick bought a pause)
	if pause_timer > 0.0:
		pause_timer = maxf(0.0, pause_timer - delta)
	else:
		var dy := advance_speed * delta
		var min_y := 1e9
		for br in bricks:
			var rect: Rect2 = br["rect"]
			rect.position.y += dy
			br["rect"] = rect
			min_y = minf(min_y, rect.position.y)
		if min_y - PITCH >= SPAWN_Y - 2.0:
			_spawn_row(min_y - PITCH)
		_check_danger()

func _check_danger() -> void:
	var lowest := 0.0
	for br in bricks:
		if br["alive"]:
			var rect: Rect2 = br["rect"]
			lowest = maxf(lowest, rect.position.y + rect.size.y)
	if lowest < _danger_y():
		return
	lives -= 1
	do_shake(11.0)
	buzz(90)
	sfx("fail")
	if lives <= 0:
		game_over(false,
			"The tunnel reached the platform. Bricks broken: %d / %d."
			% [broken, quota])
		return
	# emergency brake: shove the whole field back up the tunnel
	var shift := lowest - (_danger_y() - 200.0)
	for br in bricks:
		var rect: Rect2 = br["rect"]
		rect.position.y -= shift
		br["rect"] = rect
	pause_timer = maxf(pause_timer, 3.0)
	popup(Vector2(W() / 2, 560), "EMERGENCY BRAKE!", Color(1.0, 0.55, 0.45))
	popup(Vector2(W() / 2, 622), "Lives left: %d" % lives,
		Color(1, 1, 1, 0.9))

func _move_ball(delta: float) -> void:
	ball_v = ball_v.normalized() * _ball_speed()
	ball_p += ball_v * delta
	var r := 15.0
	if ball_p.x < r + 10:
		ball_p.x = r + 10
		ball_v.x = absf(ball_v.x)
		sfx("bounce", 0.9)
	if ball_p.x > W() - r - 10:
		ball_p.x = W() - r - 10
		ball_v.x = -absf(ball_v.x)
		sfx("bounce", 0.9)
	if ball_p.y < 146.0 + r:
		ball_p.y = 146.0 + r
		ball_v.y = absf(ball_v.y)
		sfx("bounce", 0.9)
	# cart paddle
	var py := _paddle_y()
	if ball_v.y > 0 and ball_p.y + r >= py and ball_p.y - r <= py + 26 \
			and absf(ball_p.x - paddle_x) <= paddle_w / 2.0 + r:
		var rel := clampf((ball_p.x - paddle_x) / (paddle_w / 2.0), -1.0, 1.0)
		var ang := -PI / 2.0 + rel * 1.05
		ball_v = Vector2(cos(ang), sin(ang)) * _ball_speed()
		ball_p.y = py - r - 1
		sfx("bounce", 1.1)
		burst(ball_p, accent2(), 5, 150.0)
	# bricks (lowest first so the front of the tunnel takes the hit)
	var hit: Dictionary = {}
	var hit_bottom := -1.0
	for br in bricks:
		if not br["alive"]:
			continue
		var rect: Rect2 = br["rect"]
		if rect.grow(r * 0.72).has_point(ball_p) \
				and rect.position.y + rect.size.y > hit_bottom:
			hit = br
			hit_bottom = rect.position.y + rect.size.y
	if not hit.is_empty():
		var rect: Rect2 = hit["rect"]
		var prev := ball_p - ball_v * delta
		if prev.y + r * 0.72 <= rect.position.y \
				or prev.y - r * 0.72 >= rect.position.y + rect.size.y:
			ball_v.y = -ball_v.y
		else:
			ball_v.x = -ball_v.x
		_hit_brick(hit)
	if ball_p.y > H() + 30:
		lives -= 1
		sfx("fail")
		buzz(70)
		do_shake(9.0)
		if lives <= 0:
			game_over(false,
				"The last headlamp went dark. Bricks broken: %d / %d."
				% [broken, quota])
			return
		popup(Vector2(W() / 2, 560), "BALL LOST!", Color(1.0, 0.55, 0.45))
		_serve()

func _hit_brick(br: Dictionary) -> void:
	br["hp"] = int(br["hp"]) - 1
	var rect: Rect2 = br["rect"]
	var ctr := rect.get_center()
	if int(br["hp"]) > 0:
		add_score(25, ctr, Color(1, 1, 1, 0.85))
		sfx("hit", 1.25)
		burst(ctr, br["col"], 6, 180.0)
		return
	br["alive"] = false
	broken += 1
	if br["signal"]:
		signals_broken += 1
		pause_timer = maxf(pause_timer, pause_len)
		add_score(150, ctr, signal_col.lightened(0.3))
		popup(Vector2(W() / 2, ctr.y + 58), "SIGNAL! ADVANCE PAUSED",
			Color(0.55, 1.0, 0.65))
		burst(ctr, signal_col, 24, 320.0)
		sfx("success", 1.05)
		buzz(35)
	else:
		add_score(50, ctr, (br["col"] as Color).lightened(0.35))
		burst(ctr, br["col"], 14, 260.0)
		sfx("pop", rng.randf_range(0.95, 1.2))
	if broken >= quota:
		add_score(lives * 150, Vector2(W() / 2, 300), accent())
		game_over(true,
			"Station reached! %d signal bricks held the tunnel back."
			% signals_broken)

func hud_text() -> String:
	return "Lv %d  •  ♥ %d  •  %d/%d" % [level, lives, broken, quota]

func draw_game(c: Control) -> void:
	# tunnel arch rings receding into the dark
	for i in 4:
		var rad := 348.0 - i * 44.0
		c.draw_arc(Vector2(W() / 2, 300), rad, PI, TAU, 48,
			Color(0.75, 0.82, 0.95, 0.10 + i * 0.03), 10.0, true)
	# side walls with brick courses
	for side_x in [0.0, W() - 24.0]:
		c.draw_rect(Rect2(side_x, 0, 24, H()), Color(0.16, 0.15, 0.18, 0.9))
		for k in 22:
			var wy := 60.0 + k * 56.0
			c.draw_line(Vector2(side_x, wy), Vector2(side_x + 24, wy),
				Color(0, 0, 0, 0.45), 3.0, true)
	# wall lamps
	for lamp_y in [320.0, 580.0, 840.0]:
		for lamp_x in [40.0, W() - 40.0]:
			c.draw_circle(Vector2(lamp_x, lamp_y), 34.0,
				Color(1.0, 0.80, 0.45, 0.13))
			c.draw_circle(Vector2(lamp_x, lamp_y), 10.0,
				Color(1.0, 0.85, 0.55))
			c.draw_arc(Vector2(lamp_x, lamp_y), 13.0, 0, TAU, 20,
				Color(0.55, 0.58, 0.65), 3.0, true)
	# ceiling cables and a station sign deep in the tunnel
	for cable_y in [688.0, 724.0]:
		var cable_pts := PackedVector2Array()
		for k in 25:
			var fx := float(k) / 24.0
			cable_pts.append(Vector2(24.0 + fx * (W() - 48.0),
				cable_y + sin(fx * PI) * 16.0))
		c.draw_polyline(cable_pts, Color(0.55, 0.58, 0.65, 0.28), 3.0, true)
	var sign := Rect2(44, 768, 196, 52)
	rrect(c, sign, 12, Color(0.10, 0.20, 0.34, 0.88),
		Color(1, 1, 1, 0.45), 2)
	dtext(c, "STATION →", sign.get_center(), 30, Color(0.92, 0.96, 1.0))
	# status pill: advancing vs signal-paused
	var pill := Rect2(W() / 2 - 215, 94, 430, 46)
	if pause_timer > 0.0:
		rrect(c, pill, 23, Color(0.08, 0.30, 0.16, 0.92),
			Color(0.45, 1.0, 0.60, 0.8), 2)
		dtext(c, "❚❚ SIGNAL PAUSED  %ds" % int(ceil(pause_timer)),
			pill.get_center(), 27, Color(0.75, 1.0, 0.82))
	else:
		var blink := 0.75 + 0.25 * sin(time_alive * 5.0)
		rrect(c, pill, 23, Color(0.34, 0.12, 0.10, 0.92),
			Color(1.0, 0.45, 0.38, blink), 2)
		dtext(c, "▼ TUNNEL ADVANCING", pill.get_center(), 27,
			Color(1.0, 0.80, 0.72))
	# bricks
	for br in bricks:
		if not br["alive"]:
			continue
		var rect: Rect2 = br["rect"]
		if rect.position.y > H():
			continue
		var colr: Color = br["col"]
		var dmg := 1.0 - float(br["hp"]) / float(br["maxhp"])
		if br["signal"]:
			var glow := 0.16 + 0.10 * sin(time_alive * 5.0)
			rrect(c, rect.grow(6), 14, Color(signal_col, glow))
		rrect(c, rect, 9, colr.darkened(dmg * 0.35),
			Color(1, 1, 1, 0.55) if br["signal"] else Color(0, 0, 0, 0.45),
			2)
		rrect(c, Rect2(rect.position + Vector2(5, 4),
			Vector2(rect.size.x - 10, rect.size.y * 0.34)), 6,
			Color(1, 1, 1, 0.22))
		# rivets in the corners
		for corner in [Vector2(9, 9), Vector2(rect.size.x - 9, 9),
				Vector2(9, rect.size.y - 9),
				Vector2(rect.size.x - 9, rect.size.y - 9)]:
			c.draw_circle(rect.position + corner, 3.2, Color(0, 0, 0, 0.40))
		if br["signal"]:
			# three signal lamps: red, amber, green — green lit = paused
			var dot_cols: Array[Color] = [Color(0.95, 0.30, 0.28),
				Color(1.0, 0.75, 0.25), Color(0.35, 0.95, 0.50)]
			for di in 3:
				var dp := rect.get_center() + Vector2((di - 1) * 22.0, 2)
				var lit := (di == 2) == (pause_timer > 0.0)
				c.draw_circle(dp, 8.5, Color(0.10, 0.10, 0.12))
				c.draw_circle(dp, 6.5,
					dot_cols[di] if lit else dot_cols[di].darkened(0.62))
		elif int(br["maxhp"]) > 1:
			c.draw_circle(rect.get_center(), 15.0, Color(0, 0, 0, 0.55))
			dtext(c, str(br["hp"]), rect.get_center(), 26, Color.WHITE)
		if dmg > 0.0:
			c.draw_line(rect.position + Vector2(8, 6),
				rect.position + Vector2(rect.size.x * 0.5, rect.size.y - 6),
				Color(0, 0, 0, 0.45), 2.5, true)
			c.draw_line(rect.position + Vector2(rect.size.x * 0.5,
				rect.size.y - 6),
				rect.position + Vector2(rect.size.x - 10, 8),
				Color(0, 0, 0, 0.45), 2.5, true)
	# danger line
	var dy := _danger_y()
	var dash_x := 30.0
	while dash_x < W() - 30.0:
		c.draw_line(Vector2(dash_x, dy), Vector2(dash_x + 34, dy),
			Color(1.0, 0.35, 0.30, 0.85), 5.0, true)
		dash_x += 52.0
	var tag := Rect2(W() - 174, dy - 42, 144, 38)
	rrect(c, tag, 19, Color(0.34, 0.10, 0.08, 0.92),
		Color(1.0, 0.45, 0.38, 0.8), 2)
	dtext(c, "DANGER", tag.get_center(), 25, Color(1.0, 0.78, 0.70))
	# tracks under the cart
	for k in 13:
		var sx := 44.0 + k * 54.0
		rrect(c, Rect2(sx, H() - 92, 34, 14), 4, Color(0.30, 0.22, 0.15))
	c.draw_line(Vector2(20, H() - 86), Vector2(W() - 20, H() - 86),
		Color(0.62, 0.66, 0.72), 6.0, true)
	c.draw_line(Vector2(20, H() - 64), Vector2(W() - 20, H() - 64),
		Color(0.45, 0.48, 0.55), 5.0, true)
	# maintenance cart paddle
	var py := _paddle_y()
	for wx in [-paddle_w * 0.32, paddle_w * 0.32]:
		c.draw_circle(Vector2(paddle_x + wx, py + 48), 17.0,
			Color(0.16, 0.17, 0.20))
		c.draw_circle(Vector2(paddle_x + wx, py + 48), 7.0,
			Color(0.62, 0.66, 0.72))
	rrect(c, Rect2(paddle_x - paddle_w / 2, py, paddle_w, 32), 14,
		accent(), Color(1, 1, 1, 0.65), 2)
	rrect(c, Rect2(paddle_x - paddle_w / 2 + 8, py + 5,
		paddle_w - 16, 10), 5, Color(1, 1, 1, 0.42))
	rrect(c, Rect2(paddle_x - 34, py - 24, 68, 26), 8,
		Color(0.20, 0.55, 0.52), Color(1, 1, 1, 0.5), 2)
	c.draw_circle(Vector2(paddle_x, py - 11), 8.0, Color(1.0, 0.90, 0.60))
	# headlamp ball with trail
	for t in range(4, 0, -1):
		c.draw_circle(ball_p - ball_v.normalized() * t * 13.0,
			15.0 - t * 2.6, Color(1.0, 0.88, 0.55, 0.10 + (4 - t) * 0.05))
	c.draw_circle(ball_p, 21.0, Color(1.0, 0.85, 0.45, 0.22))
	c.draw_circle(ball_p, 15.0, Color(1.0, 0.96, 0.85))
	c.draw_circle(ball_p + Vector2(-5, -5), 5.5, Color(1.0, 0.85, 0.55))
	if serve_wait > 0.0:
		dtext(c, "Get ready…", Vector2(W() / 2, py - 96), 34, accent())

func _target_brick() -> Vector2:
	# lowest signal brick first (the brake), else lowest brick
	var best := Vector2(W() / 2, 300)
	var best_y := -1.0
	for br in bricks:
		if br["alive"] and br["signal"]:
			var rect: Rect2 = br["rect"]
			if rect.position.y > best_y:
				best_y = rect.position.y
				best = rect.get_center()
	if best_y >= 0.0:
		return best
	for br in bricks:
		if br["alive"]:
			var rect: Rect2 = br["rect"]
			if rect.position.y > best_y:
				best_y = rect.position.y
				best = rect.get_center()
	return best

func selftest_step(_i: int) -> void:
	var target := _target_brick()
	var desired := paddle_x
	if serve_wait > 0.0:
		desired = target.x
	elif ball_v.y > 0.0:
		# predict the landing point, folding in wall bounces
		var t := (_paddle_y() - ball_p.y) / ball_v.y
		var lx := ball_p.x + ball_v.x * maxf(t, 0.0)
		var lo := 25.0
		var hi := W() - 25.0
		var span := hi - lo
		var folded := fmod(lx - lo, span * 2.0)
		if folded < 0.0:
			folded += span * 2.0
		if folded > span:
			folded = span * 2.0 - folded
		var intercept := lo + folded
		# offset the cart so the rebound aims at the target brick
		var aim := atan2(target.x - intercept, _paddle_y() - target.y)
		var rel := clampf(aim / 1.05, -0.92, 0.92)
		desired = intercept - rel * paddle_w / 2.0
	else:
		desired = ball_p.x + ball_v.x * 0.30
	desired = clampf(desired, paddle_w / 2.0 + 8, W() - paddle_w / 2.0 - 8)
	# move like a fast thumb, not a teleport
	var step := clampf(desired - paddle_x, -52.0, 52.0)
	drag(Vector2(paddle_x + step, _paddle_y()), Vector2.ZERO)

# Menu motif (extracted verbatim from core draw_menu_art, "subwaytunnel" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	center.y += 30
	# tunnel panel: arch rings, advancing brick rows with
	# one amber signal brick, headlamp ball, cart on rails
	var sbt_panel := Rect2(center + Vector2(-196, -152),
		Vector2(392, 304))
	rrect(c, sbt_panel, 30, Color(0.08, 0.09, 0.12))
	for sbt_i in 4:
		var sbt_rad: float = 192.0 - float(sbt_i) * 30.0
		c.draw_arc(center + Vector2(0, 96), sbt_rad, PI, TAU,
			48, Color(0.75, 0.82, 0.95, 0.10 + sbt_i * 0.04),
			9.0, true)
	for sbt_side in [-1.0, 1.0]:
		var sbt_wx: float = center.x + sbt_side * 184.0 - 12.0
		c.draw_rect(Rect2(sbt_wx, center.y - 152, 24, 304),
			Color(0.16, 0.15, 0.18))
		for sbt_k in 6:
			var sbt_wy: float = center.y - 122.0 \
				+ float(sbt_k) * 48.0
			c.draw_line(Vector2(sbt_wx, sbt_wy),
				Vector2(sbt_wx + 24, sbt_wy),
				Color(0, 0, 0, 0.45), 3.0, true)
		var sbt_lamp: Vector2 = center + Vector2(
			sbt_side * 156.0, 34)
		c.draw_circle(sbt_lamp, 30.0,
			Color(1.0, 0.80, 0.45, 0.13))
		c.draw_circle(sbt_lamp, 9.0, Color(1.0, 0.85, 0.55))
		c.draw_arc(sbt_lamp, 12.0, 0, TAU, 20,
			Color(0.55, 0.58, 0.65), 3.0, true)
	# brick rows; the amber one is a signal brick
	var sbt_row_cols: Array[Color] = [Color(0.36, 0.45, 0.55),
		Color(0.20, 0.55, 0.52), Color(0.72, 0.42, 0.30)]
	for sbt_row in 3:
		for sbt_col in 5:
			if sbt_row == 2 and (sbt_col == 0 or sbt_col == 4):
				continue
			var sbt_rect := Rect2(center + Vector2(
				-160.0 + float(sbt_col) * 66.0,
				-128.0 + float(sbt_row) * 44.0),
				Vector2(60, 36))
			var sbt_signal: bool = sbt_row == 1 and sbt_col == 2
			if sbt_signal:
				var sbt_glow: float = 0.16 + 0.10 * sin(
					time_alive * 5.0)
				rrect(c, sbt_rect.grow(6), 13,
					Color(1.0, 0.69, 0.18, sbt_glow))
			rrect(c, sbt_rect, 8,
				Color(1.0, 0.69, 0.18) if sbt_signal
					else sbt_row_cols[sbt_row],
				Color(1, 1, 1, 0.55) if sbt_signal
					else Color(0, 0, 0, 0.45), 2)
			rrect(c, Rect2(sbt_rect.position + Vector2(4, 3),
				Vector2(52, 12)), 5, Color(1, 1, 1, 0.22))
			if sbt_signal:
				var sbt_dots: Array[Color] = [
					Color(0.95, 0.30, 0.28).darkened(0.62),
					Color(1.0, 0.75, 0.25).darkened(0.62),
					Color(0.35, 0.95, 0.50)]
				for sbt_di in 3:
					var sbt_dp: Vector2 = sbt_rect.get_center() \
						+ Vector2(float(sbt_di - 1) * 19.0, 2)
					c.draw_circle(sbt_dp, 8.0,
						Color(0.10, 0.10, 0.12))
					c.draw_circle(sbt_dp, 6.0, sbt_dots[sbt_di])
	# danger line
	var sbt_dx: float = -164.0
	while sbt_dx < 164.0:
		c.draw_line(center + Vector2(sbt_dx, 62),
			center + Vector2(sbt_dx + 30, 62),
			Color(1.0, 0.35, 0.30, 0.85), 5.0, true)
		sbt_dx += 46.0
	# headlamp ball with trail, heading for the signal brick
	var sbt_ball: Vector2 = center + Vector2(38,
		26.0 + sin(time_alive * 2.6) * 6.0)
	for sbt_t in range(4, 0, -1):
		c.draw_circle(sbt_ball + Vector2(
			float(sbt_t) * 9.0, float(sbt_t) * 12.0),
			14.0 - sbt_t * 2.4,
			Color(1.0, 0.88, 0.55, 0.10 + (4 - sbt_t) * 0.05))
	c.draw_circle(sbt_ball, 20.0, Color(1.0, 0.85, 0.45, 0.22))
	c.draw_circle(sbt_ball, 14.0, Color(1.0, 0.96, 0.85))
	c.draw_circle(sbt_ball + Vector2(-5, -5), 5.0,
		Color(1.0, 0.85, 0.55))
	# maintenance cart on rails
	for sbt_k in 7:
		var sbt_sx: float = -156.0 + float(sbt_k) * 52.0
		rrect(c, Rect2(center + Vector2(sbt_sx, 128),
			Vector2(34, 13)), 4, Color(0.30, 0.22, 0.15))
	c.draw_line(center + Vector2(-172, 126),
		center + Vector2(172, 126), Color(0.62, 0.66, 0.72),
		6.0, true)
	for sbt_wx2 in [-52.0, 52.0]:
		c.draw_circle(center + Vector2(sbt_wx2, 108), 16.0,
			Color(0.16, 0.17, 0.20))
		c.draw_circle(center + Vector2(sbt_wx2, 108), 7.0,
			Color(0.62, 0.66, 0.72))
	rrect(c, Rect2(center + Vector2(-84, 76), Vector2(168, 30)),
		14, accent(), Color(1, 1, 1, 0.65), 2)
	rrect(c, Rect2(center + Vector2(-76, 81), Vector2(152, 9)),
		4, Color(1, 1, 1, 0.42))
	rrect(c, Rect2(center + Vector2(-32, 52), Vector2(64, 25)),
		8, Color(0.20, 0.55, 0.52), Color(1, 1, 1, 0.5), 2)
	c.draw_circle(center + Vector2(0, 64), 8.0,
		Color(1.0, 0.90, 0.60))
	rrect(c, sbt_panel, 30, Color(0, 0, 0, 0),
		Color(0.62, 0.66, 0.72), 8)
