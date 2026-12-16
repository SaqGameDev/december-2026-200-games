# Pumpkin Patch Bounce — portrait brick breaker in a pumpkin patch.
# Pumpkin bricks take two hits: the first cracks them and they ROLL one
# cell in the direction of their carved arrow (squashing a neighbour if
# the way is blocked), the second smashes them. Scarecrow bricks deflect
# the ball at a wild angle toward their lean, then flip their lean.
# Smash every pumpkin to win; hay bales are plain one-hit bricks.
extends "res://scripts/core.gd"

const COLS := 7
const ROWS := 7
const BRICK_H := 46.0
const PITCH_Y := 56.0
const TOP_Y := 196.0
const BALL_R := 15.0
const DEFLECT := 0.66          # scarecrow spin, radians (~38 degrees)
const MIN_VY_FRAC := 0.45      # never leave the ball near-horizontal

var bricks: Array = []         # {cell, kind, hp, maxhp, alive, lean,
                               #  roll_dir, anim_from, anim_t, squash_t}
var ball_p := Vector2.ZERO
var ball_v := Vector2.ZERO
var paddle_x: float = 360.0
var paddle_w: float = 184.0
var lives: int = 3
var smashed: int = 0
var pumpkins_total: int = 0
var serve_wait: float = 0.0
var spin_popup_cd: float = 0.0
var roll_count: int = 0
var squash_count: int = 0

func game_config() -> Dictionary:
	return {
		"title": "Pumpkin Patch Bounce",
		"subtitle": "Crack them. They roll. Smash them.",
		"howto": "Drag to move the harvest cart and keep the jack-o'-lantern ball bouncing.\n\nPumpkin bricks take two hits. The first hit cracks a pumpkin — and a cracked pumpkin rolls one cell in the direction of its carved arrow, changing the layout. If another brick blocks the roll, the pumpkin squashes into it instead, damaging that neighbour. A second hit smashes the pumpkin for good. Smash every pumpkin in the patch to win.\n\nScarecrow bricks are trouble: they deflect the ball at a wild angle toward the way they lean (watch the hat), then flip their lean for the next hit. They take two hits to knock down. Hay bales break in one hit.\n\nLosing the ball costs a life. Higher levels: more pumpkins and scarecrows, faster ball.",
		"hint": "Drag cart — crack, roll, smash!",
		"motif": "pumpkinpatch",
		"has_levels": true,
		"bg_top": Color(0.16, 0.10, 0.26), "bg_bot": Color(0.30, 0.16, 0.24),
		"accent": Color(1.00, 0.55, 0.15), "accent2": Color(1.00, 0.80, 0.30),
		"panel": Color(0.20, 0.12, 0.24, 0.94),
	}

func _paddle_y() -> float: return H() - 158.0
func _ball_speed() -> float:
	return minf(1080.0, 880.0 + level * 28.0)
func _brick_w() -> float:
	return (W() - 56.0) / COLS

func _cell_rect(cell: Vector2i) -> Rect2:
	var bw := _brick_w()
	return Rect2(28.0 + cell.x * bw + 3.0, TOP_Y + cell.y * PITCH_Y,
		bw - 6.0, BRICK_H)

func _brick_at(cell: Vector2i) -> Dictionary:
	for br in bricks:
		if br["alive"] and (br["cell"] as Vector2i) == cell:
			return br
	return {}

func reset_game() -> void:
	lives = 3
	smashed = 0
	roll_count = 0
	squash_count = 0
	spin_popup_cd = 0.0
	paddle_x = W() / 2.0
	bricks.clear()
	# layout: rows of pumpkins with hay bales mixed in, scarecrows
	# planted among them; a few gaps so rolls have somewhere to go
	var rows := mini(5 + (level - 1) / 2, ROWS)
	var scarecrows_left := mini(2 + level / 2, 5)
	var cells: Array[Vector2i] = []
	for r in rows:
		for ci in COLS:
			cells.append(Vector2i(ci, r))
	cells.shuffle()
	var gap_count := 4
	var gaps := {}
	for i in gap_count:
		gaps[cells[i]] = true
	var scare_cells := {}
	var si := gap_count
	while scare_cells.size() < scarecrows_left and si < cells.size():
		var sc: Vector2i = cells[si]
		si += 1
		if sc.y == rows - 1:
			continue  # keep scarecrows off the front row
		scare_cells[sc] = true
	pumpkins_total = 0
	for r in rows:
		for ci in COLS:
			var cell := Vector2i(ci, r)
			if gaps.has(cell):
				continue
			var kind := "pumpkin"
			var hp := 2
			if scare_cells.has(cell):
				kind = "scarecrow"
			elif rng.randf() < 0.22:
				kind = "hay"
				hp = 1
			if kind == "pumpkin":
				pumpkins_total += 1
			bricks.append({
				"cell": cell, "kind": kind, "hp": hp, "maxhp": hp,
				"alive": true, "lean": 1 if rng.randf() < 0.5 else -1,
				"roll_dir": 1, "anim_from": cell, "anim_t": 1.0,
				"squash_t": 0.0})
	for br in bricks:
		if br["kind"] == "pumpkin":
			br["roll_dir"] = _pick_roll_dir(br)
	_serve()

func _pick_roll_dir(br: Dictionary) -> int:
	# carved-arrow direction: toward an empty side if there is one,
	# else toward the patch centre (deterministic, readable)
	var cell: Vector2i = br["cell"]
	var left_free := cell.x > 0 \
		and _brick_at(cell + Vector2i(-1, 0)).is_empty()
	var right_free := cell.x < COLS - 1 \
		and _brick_at(cell + Vector2i(1, 0)).is_empty()
	if left_free and not right_free:
		return -1
	if right_free and not left_free:
		return 1
	if left_free and right_free:
		return -1 if cell.x >= COLS / 2 else 1
	return -1 if cell.x >= COLS / 2 else 1

func _serve() -> void:
	ball_p = Vector2(paddle_x, _paddle_y() - 28.0)
	ball_v = Vector2(rng.randf_range(-0.36, 0.36), -1.0).normalized() \
		* _ball_speed()
	serve_wait = 0.4

func press(pos: Vector2) -> void:
	paddle_x = clampf(pos.x, paddle_w / 2.0 + 8, W() - paddle_w / 2.0 - 8)

func drag(pos: Vector2, _rel: Vector2) -> void:
	paddle_x = clampf(pos.x, paddle_w / 2.0 + 8, W() - paddle_w / 2.0 - 8)

func tick_game(delta: float) -> void:
	spin_popup_cd = maxf(0.0, spin_popup_cd - delta)
	for br in bricks:
		if float(br["anim_t"]) < 1.0:
			br["anim_t"] = minf(1.0, float(br["anim_t"]) + delta / 0.38)
		br["squash_t"] = maxf(0.0, float(br["squash_t"]) - delta * 2.4)
	if serve_wait > 0.0:
		serve_wait -= delta
		ball_p = Vector2(paddle_x, _paddle_y() - 28.0)
		return
	var steps := 5
	var sub := delta / steps
	for s in steps:
		_move_ball(sub)
		if state != ST_PLAYING or serve_wait > 0.0:
			return

func _enforce_min_vy() -> void:
	# after any wild deflection the ball keeps a healthy vertical
	# component, so it can never settle into a horizontal loop
	var sp := _ball_speed()
	if absf(ball_v.y) < sp * MIN_VY_FRAC:
		var sy := 1.0 if ball_v.y >= 0.0 else -1.0
		var sx := 1.0 if ball_v.x >= 0.0 else -1.0
		ball_v = Vector2(sx * sqrt(maxf(sp * sp
			- pow(sp * MIN_VY_FRAC, 2.0), 1.0)), sy * sp * MIN_VY_FRAC)

func _move_ball(delta: float) -> void:
	ball_v = ball_v.normalized() * _ball_speed()
	ball_p += ball_v * delta
	if ball_p.x < BALL_R + 12:
		ball_p.x = BALL_R + 12
		ball_v.x = absf(ball_v.x)
		sfx("bounce", 0.9)
	if ball_p.x > W() - BALL_R - 12:
		ball_p.x = W() - BALL_R - 12
		ball_v.x = -absf(ball_v.x)
		sfx("bounce", 0.9)
	if ball_p.y < 158.0 + BALL_R:
		ball_p.y = 158.0 + BALL_R
		ball_v.y = absf(ball_v.y)
		sfx("bounce", 0.9)
	# harvest cart paddle
	var py := _paddle_y()
	if ball_v.y > 0 and ball_p.y + BALL_R >= py \
			and ball_p.y - BALL_R <= py + 28 \
			and absf(ball_p.x - paddle_x) <= paddle_w / 2.0 + BALL_R:
		var rel := clampf((ball_p.x - paddle_x) / (paddle_w / 2.0),
			-1.0, 1.0)
		var ang := -PI / 2.0 + rel * 1.02
		ball_v = Vector2(cos(ang), sin(ang)) * _ball_speed()
		ball_p.y = py - BALL_R - 1
		sfx("bounce", 1.1)
		burst(ball_p, accent2(), 5, 150.0)
	# bricks: lowest overlapping brick takes the hit
	var hit: Dictionary = {}
	var hit_bottom := -1.0
	for br in bricks:
		if not br["alive"]:
			continue
		var rect := _brick_draw_rect(br)
		if rect.grow(BALL_R * 0.72).has_point(ball_p) \
				and rect.position.y + rect.size.y > hit_bottom:
			hit = br
			hit_bottom = rect.position.y + rect.size.y
	if not hit.is_empty():
		var rect := _brick_draw_rect(hit)
		var prev := ball_p - ball_v * delta
		if prev.y + BALL_R * 0.72 <= rect.position.y \
				or prev.y - BALL_R * 0.72 >= rect.position.y + rect.size.y:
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
				"The last lantern went out. Pumpkins smashed: %d / %d."
				% [smashed, pumpkins_total])
			return
		popup(Vector2(W() / 2, 620), "BALL LOST!", Color(1.0, 0.62, 0.45))
		popup(Vector2(W() / 2, 684), "Lives left: %d" % lives,
			Color(1, 1, 1, 0.92))
		_serve()

func _brick_draw_rect(br: Dictionary) -> Rect2:
	var rect := _cell_rect(br["cell"])
	var t := float(br["anim_t"])
	if t < 1.0:
		var from_rect := _cell_rect(br["anim_from"])
		var e := 1.0 - pow(1.0 - t, 2.0)
		rect.position = from_rect.position.lerp(rect.position, e)
		rect.position.y -= sin(t * PI) * 10.0  # little hop as it rolls
	var sq := float(br["squash_t"])
	if sq > 0.0:
		var wob := sin(sq * PI) * 0.16
		rect = rect.grow_individual(rect.size.x * wob * 0.5,
			-rect.size.y * wob * 0.5, rect.size.x * wob * 0.5,
			-rect.size.y * wob * 0.5)
	return rect

func _hit_brick(br: Dictionary) -> void:
	var kind: String = br["kind"]
	var ctr := _brick_draw_rect(br).get_center()
	if kind == "scarecrow":
		# wild deflection toward the lean, then the lean flips
		var lean := int(br["lean"])
		ball_v = ball_v.rotated(DEFLECT * float(lean))
		_enforce_min_vy()
		br["lean"] = -lean
		br["hp"] = int(br["hp"]) - 1
		burst(ctr, Color(0.95, 0.80, 0.40), 18, 300.0)
		sfx("shoot", 0.85 + 0.15 * float(lean > 0))
		buzz(30)
		if spin_popup_cd <= 0.0:
			spin_popup_cd = 1.4
			popup(Vector2(W() / 2, ctr.y + 64), "SCARECROW SPIN!",
				Color(1.0, 0.85, 0.45))
		if int(br["hp"]) <= 0:
			br["alive"] = false
			add_score(120, ctr, Color(1.0, 0.85, 0.45))
			burst(ctr, Color(0.80, 0.62, 0.35), 26, 340.0)
			sfx("pop", 0.8)
		else:
			add_score(60, ctr, Color(1, 1, 1, 0.9))
		return
	br["hp"] = int(br["hp"]) - 1
	if kind == "hay":
		br["alive"] = false
		add_score(40, ctr, Color(1.0, 0.88, 0.50))
		burst(ctr, Color(0.92, 0.78, 0.38), 14, 260.0)
		sfx("pop", rng.randf_range(1.0, 1.25))
		return
	# pumpkin
	if int(br["hp"]) > 0:
		add_score(50, ctr, Color(1.0, 0.72, 0.40))
		sfx("hit", 1.15)
		burst(ctr, accent(), 12, 240.0)
		_roll_pumpkin(br)
	else:
		br["alive"] = false
		smashed += 1
		add_score(100, ctr, accent().lightened(0.3))
		burst(ctr, accent(), 24, 340.0)
		burst(ctr, Color(0.35, 0.65, 0.30), 10, 220.0)
		sfx("pop", 0.85)
		buzz(22)
		if smashed >= pumpkins_total:
			add_score(lives * 150, Vector2(W() / 2, 330), accent2())
			game_over(true,
				"Patch cleared! %d rolls and %d squashes along the way."
				% [roll_count, squash_count])

func _roll_pumpkin(br: Dictionary) -> void:
	var cell: Vector2i = br["cell"]
	var rd := int(br["roll_dir"])
	var dest := cell + Vector2i(rd, 0)
	var ctr := _cell_rect(cell).get_center()
	if dest.x >= 0 and dest.x < COLS and _brick_at(dest).is_empty():
		br["anim_from"] = cell
		br["cell"] = dest
		br["anim_t"] = 0.0
		roll_count += 1
		popup(Vector2(W() / 2, ctr.y + 62),
			"IT ROLLS %s!" % ("RIGHT" if rd > 0 else "LEFT"),
			Color(1.0, 0.78, 0.45))
		sfx("bounce", 0.7)
	else:
		# blocked: squash into the neighbour (or the fence)
		br["squash_t"] = 1.0
		squash_count += 1
		do_shake(5.0)
		buzz(35)
		sfx("hit", 0.7)
		var neighbour := _brick_at(dest) if dest.x >= 0 and dest.x < COLS \
			else {}
		if not neighbour.is_empty():
			neighbour["squash_t"] = 1.0
			var nctr := _cell_rect(dest).get_center()
			popup(Vector2(W() / 2, ctr.y + 62), "SQUASH!",
				Color(1.0, 0.78, 0.45))
			_damage_neighbour(neighbour, nctr)
		else:
			popup(Vector2(W() / 2, ctr.y + 62), "SQUASHED ON THE FENCE!",
				Color(1.0, 0.78, 0.45))
			add_score(25, ctr + Vector2(0, -34), Color(1, 1, 1, 0.9))
	br["roll_dir"] = _pick_roll_dir(br)

func _damage_neighbour(br: Dictionary, ctr: Vector2) -> void:
	# squash damage never triggers a roll or a deflection (no chains)
	var kind: String = br["kind"]
	br["hp"] = int(br["hp"]) - 1
	burst(ctr, Color(1.0, 0.72, 0.40), 12, 240.0)
	if int(br["hp"]) > 0:
		add_score(25, ctr + Vector2(0, -34), Color(1, 1, 1, 0.9))
		return
	br["alive"] = false
	if kind == "pumpkin":
		smashed += 1
		add_score(100, ctr, accent().lightened(0.3))
		burst(ctr, accent(), 22, 320.0)
		if smashed >= pumpkins_total and state == ST_PLAYING:
			add_score(lives * 150, Vector2(W() / 2, 330), accent2())
			game_over(true,
				"Patch cleared by squash! %d rolls along the way."
				% roll_count)
	elif kind == "scarecrow":
		add_score(120, ctr, Color(1.0, 0.85, 0.45))
	else:
		add_score(40, ctr, Color(1.0, 0.88, 0.50))

func hud_text() -> String:
	return "Lv %d  Pump %d/%d" % [level, smashed, pumpkins_total]

func _draw_pumpkin(c: Control, rect: Rect2, cracked: bool,
		roll_dir: int, show_arrow: bool) -> void:
	var ctr := rect.get_center()
	var rx := rect.size.x * 0.46
	var ry := rect.size.y * 0.50
	var body := Color(0.96, 0.52, 0.14) if not cracked \
		else Color(0.88, 0.44, 0.12)
	var pts := PackedVector2Array()
	for k in 28:
		var a := float(k) / 28.0 * TAU
		pts.append(ctr + Vector2(cos(a) * rx, sin(a) * ry))
	c.draw_polygon(pts, PackedColorArray([body]))
	for rib in [-0.62, -0.32, 0.0, 0.32, 0.62]:
		var rib_pts := PackedVector2Array()
		for k in 13:
			var t := float(k) / 12.0
			var yy := lerpf(-ry * 0.92, ry * 0.92, t)
			var bulge := sqrt(maxf(1.0 - pow(yy / ry, 2.0), 0.0))
			rib_pts.append(ctr + Vector2(rib * rx * bulge, yy))
		c.draw_polyline(rib_pts, Color(0.72, 0.34, 0.08, 0.75), 3.0, true)
	c.draw_circle(ctr + Vector2(-rx * 0.38, -ry * 0.42), rx * 0.20,
		Color(1, 1, 1, 0.30))
	# stem + leaf
	rrect(c, Rect2(ctr + Vector2(-5, -ry - 11), Vector2(11, 15)), 4,
		Color(0.32, 0.52, 0.22), Color(0.20, 0.36, 0.14), 1)
	c.draw_circle(ctr + Vector2(15, -ry - 4), 8.0, Color(0.38, 0.66, 0.28))
	if cracked:
		var crack := PackedVector2Array([
			ctr + Vector2(-rx * 0.55, -ry * 0.55),
			ctr + Vector2(-rx * 0.18, -ry * 0.15),
			ctr + Vector2(-rx * 0.42, ry * 0.30),
			ctr + Vector2(-rx * 0.10, ry * 0.68)])
		c.draw_polyline(crack, Color(0.38, 0.16, 0.05), 4.0, true)
		var crack2 := PackedVector2Array([
			ctr + Vector2(rx * 0.30, -ry * 0.70),
			ctr + Vector2(rx * 0.52, -ry * 0.20),
			ctr + Vector2(rx * 0.34, ry * 0.35)])
		c.draw_polyline(crack2, Color(0.38, 0.16, 0.05), 4.0, true)
		# worried face on cracked pumpkins
		for s in [-1.0, 1.0]:
			c.draw_circle(ctr + Vector2(s * rx * 0.34, -ry * 0.12), 5.5,
				Color(0.30, 0.14, 0.05))
		c.draw_arc(ctr + Vector2(0, ry * 0.52), rx * 0.26, PI * 1.15,
			PI * 1.85, 14, Color(0.30, 0.14, 0.05), 4.0, true)
	if show_arrow:
		# carved roll arrow: where this pumpkin will roll when cracked
		var ap := ctr + Vector2(float(roll_dir) * rx * 0.62, ry * 0.58)
		var acol := Color(1.0, 0.92, 0.70, 0.95)
		c.draw_line(ap - Vector2(float(roll_dir) * 11.0, 0),
			ap + Vector2(float(roll_dir) * 9.0, 0), acol, 5.0, true)
		c.draw_polygon(PackedVector2Array([
			ap + Vector2(float(roll_dir) * 17.0, 0),
			ap + Vector2(float(roll_dir) * 6.0, -7),
			ap + Vector2(float(roll_dir) * 6.0, 7)]),
			PackedColorArray([acol]))

func _draw_scarecrow(c: Control, rect: Rect2, lean: int, hp: int) -> void:
	var ctr := rect.get_center()
	var tilt := float(lean) * 0.16
	# post + crossbar arms with straw hands
	c.draw_line(ctr + Vector2(0, rect.size.y * 0.52),
		ctr + Vector2(sin(tilt) * 30.0, -rect.size.y * 0.30),
		Color(0.45, 0.32, 0.18), 8.0, true)
	var shoulder := ctr + Vector2(sin(tilt) * 22.0, -rect.size.y * 0.08)
	var arm_dir := Vector2(cos(tilt), sin(tilt))
	c.draw_line(shoulder - arm_dir * rect.size.x * 0.46,
		shoulder + arm_dir * rect.size.x * 0.46,
		Color(0.45, 0.32, 0.18), 7.0, true)
	for s in [-1.0, 1.0]:
		var hand: Vector2 = shoulder + arm_dir * s * rect.size.x * 0.46
		for k in 3:
			var a := float(k - 1) * 0.5 + (0.0 if s > 0 else PI)
			c.draw_line(hand, hand + Vector2(cos(a), sin(a)) * 15.0,
				Color(0.92, 0.78, 0.38), 4.0, true)
	# plaid shirt body
	var shirt := Rect2(ctr + Vector2(-rect.size.x * 0.26,
		-rect.size.y * 0.16), Vector2(rect.size.x * 0.52,
		rect.size.y * 0.62))
	rrect(c, shirt, 8, Color(0.62, 0.26, 0.30) if hp > 1
		else Color(0.50, 0.22, 0.26), Color(0.34, 0.14, 0.16), 2)
	for k in 3:
		var lx := shirt.position.x + shirt.size.x * (0.25 + float(k) * 0.25)
		c.draw_line(Vector2(lx, shirt.position.y + 3),
			Vector2(lx, shirt.position.y + shirt.size.y - 3),
			Color(1, 1, 1, 0.28), 3.0, true)
	# head + hat tilted toward the lean (the deflection tell)
	var head := ctr + Vector2(sin(tilt) * 34.0, -rect.size.y * 0.38)
	c.draw_circle(head, 15.0, Color(0.94, 0.80, 0.58))
	for s in [-1.0, 1.0]:
		c.draw_circle(head + Vector2(s * 5.5, -2), 2.6,
			Color(0.24, 0.16, 0.10))
	c.draw_arc(head + Vector2(0, 3), 6.5, PI * 0.15, PI * 0.85, 10,
		Color(0.24, 0.16, 0.10), 2.5, true)
	var brim_dir := Vector2(cos(tilt * 1.6), sin(tilt * 1.6))
	c.draw_line(head - brim_dir * 24.0 + Vector2(0, -11),
		head + brim_dir * 24.0 + Vector2(0, -11),
		Color(0.85, 0.66, 0.30), 7.0, true)
	c.draw_polygon(PackedVector2Array([
		head + Vector2(-13, -12), head + Vector2(13, -12),
		head + Vector2(8 + float(lean) * 5.0, -30),
		head + Vector2(-8 + float(lean) * 5.0, -30)]),
		PackedColorArray([Color(0.92, 0.72, 0.34)]))
	# lean arrow chip under the scarecrow
	var ap := ctr + Vector2(0, rect.size.y * 0.60)
	c.draw_circle(ap, 11.0, Color(0.16, 0.10, 0.22, 0.88))
	dtext(c, "↗" if lean > 0 else "↖", ap, 19, Color(1.0, 0.85, 0.45))

func draw_game(c: Control) -> void:
	# dusk sky, moon, distant fence and soil rows
	c.draw_circle(Vector2(W() - 96, 218), 40.0, Color(0.98, 0.94, 0.82, 0.20))
	c.draw_circle(Vector2(W() - 96, 218), 29.0, Color(0.98, 0.94, 0.82))
	c.draw_circle(Vector2(W() - 106, 210), 6.0, Color(0.88, 0.84, 0.70))
	c.draw_circle(Vector2(W() - 86, 228), 4.5, Color(0.88, 0.84, 0.70))
	for k in 16:
		var sx := 30.0 + float((k * 173) % 660)
		var sy := 170.0 + float((k * 97) % 120)
		var tw := 0.35 + 0.30 * sin(time_alive * 2.4 + float(k * 2))
		c.draw_circle(Vector2(sx, sy), 2.6, Color(1, 1, 1, tw))
	var field := Rect2(16, TOP_Y - 34, W() - 32, ROWS * PITCH_Y + 46)
	rrect(c, field, 22, Color(0.30, 0.20, 0.16, 0.72),
		Color(0.95, 0.75, 0.45, 0.30), 2)
	for r in ROWS:
		var ry := TOP_Y + r * PITCH_Y + BRICK_H + 4.0
		c.draw_line(Vector2(30, ry), Vector2(W() - 30, ry),
			Color(0.20, 0.13, 0.10, 0.65), 5.0, true)
	# vines curling between rows
	for k in 7:
		var vx := 60.0 + float(k) * 100.0
		var vy := TOP_Y + ROWS * PITCH_Y + 2.0
		c.draw_arc(Vector2(vx, vy), 15.0, PI, TAU * 1.6, 18,
			Color(0.34, 0.58, 0.28, 0.8), 4.0, true)
		c.draw_circle(Vector2(vx + 20, vy - 8), 8.0,
			Color(0.40, 0.66, 0.32, 0.9))
	# status pill: what to do next, sized for longest text
	var pill := Rect2(W() / 2 - 240, 96, 480, 52)
	rrect(c, pill, 26, Color(0.22, 0.12, 0.20, 0.94),
		Color(1.0, 0.62, 0.30, 0.8), 2)
	dtext(c, "SMASH ALL %d PUMPKINS  •  ♥ %d" % [pumpkins_total, lives],
		pill.get_center(), 27, Color(1.0, 0.90, 0.76))
	# bricks
	for br in bricks:
		if not br["alive"]:
			continue
		var rect := _brick_draw_rect(br)
		var kind: String = br["kind"]
		if kind == "pumpkin":
			_draw_pumpkin(c, rect, int(br["hp"]) < int(br["maxhp"]),
				int(br["roll_dir"]), float(br["anim_t"]) >= 1.0)
		elif kind == "scarecrow":
			rrect(c, rect, 12, Color(0.36, 0.26, 0.38, 0.55),
				Color(0.95, 0.80, 0.45, 0.45), 2)
			_draw_scarecrow(c, rect, int(br["lean"]), int(br["hp"]))
		else:
			rrect(c, rect, 14, Color(0.90, 0.74, 0.34),
				Color(0.62, 0.48, 0.18), 2)
			var ctr := rect.get_center()
			for ring in 3:
				c.draw_arc(ctr, 8.0 + float(ring) * 7.0, 0, TAU, 24,
					Color(0.68, 0.52, 0.20, 0.8), 3.0, true)
			for k in 5:
				var lx := rect.position.x + 10.0 \
					+ float(k) * (rect.size.x - 20.0) / 4.0
				c.draw_line(Vector2(lx, rect.position.y + 5),
					Vector2(lx + 6, rect.position.y + rect.size.y - 5),
					Color(0.98, 0.86, 0.48, 0.65), 3.0, true)
	# ground + harvest cart paddle
	c.draw_rect(Rect2(0, H() - 96, W(), 96), Color(0.24, 0.16, 0.13, 0.9))
	for k in 12:
		var gx := 26.0 + float(k) * 58.0
		c.draw_line(Vector2(gx, H() - 96), Vector2(gx - 4, H() - 112),
			Color(0.38, 0.62, 0.30), 4.0, true)
		c.draw_line(Vector2(gx + 9, H() - 96), Vector2(gx + 14, H() - 110),
			Color(0.42, 0.68, 0.34), 4.0, true)
	var py := _paddle_y()
	for wx in [-paddle_w * 0.34, paddle_w * 0.34]:
		c.draw_circle(Vector2(paddle_x + wx, py + 46), 18.0,
			Color(0.30, 0.20, 0.12))
		c.draw_circle(Vector2(paddle_x + wx, py + 46), 12.0,
			Color(0.55, 0.38, 0.20))
		for spoke in 4:
			var a := float(spoke) * PI / 4.0
			c.draw_line(Vector2(paddle_x + wx, py + 46)
				- Vector2(cos(a), sin(a)) * 11.0,
				Vector2(paddle_x + wx, py + 46)
				+ Vector2(cos(a), sin(a)) * 11.0,
				Color(0.34, 0.23, 0.13), 3.0, true)
	rrect(c, Rect2(paddle_x - paddle_w / 2, py, paddle_w, 34), 12,
		Color(0.58, 0.38, 0.20), Color(0.36, 0.23, 0.12), 2)
	for k in 4:
		var lx := paddle_x - paddle_w / 2 + 14.0 \
			+ float(k) * (paddle_w - 28.0) / 3.0
		c.draw_line(Vector2(lx, py + 4), Vector2(lx, py + 30),
			Color(0.42, 0.27, 0.14), 4.0, true)
	rrect(c, Rect2(paddle_x - paddle_w / 2 + 6, py + 3,
		paddle_w - 12, 9), 5, Color(1, 1, 1, 0.28))
	# a spare pumpkin riding in the cart
	_draw_pumpkin(c, Rect2(paddle_x - 30, py - 34, 60, 38), false, 1, false)
	# jack-o'-lantern ball with glow trail
	for t in range(4, 0, -1):
		c.draw_circle(ball_p - ball_v.normalized() * t * 13.0,
			BALL_R - t * 2.6, Color(1.0, 0.62, 0.20, 0.10 + (4 - t) * 0.05))
	c.draw_circle(ball_p, BALL_R + 8.0, Color(1.0, 0.66, 0.22, 0.22))
	c.draw_circle(ball_p, BALL_R, Color(0.97, 0.56, 0.16))
	c.draw_arc(ball_p, BALL_R * 0.72, -PI * 0.42, PI * 0.42, 16,
		Color(0.74, 0.36, 0.09), 3.0, true)
	c.draw_arc(ball_p, BALL_R * 0.72, PI * 0.58, PI * 1.42, 16,
		Color(0.74, 0.36, 0.09), 3.0, true)
	rrect(c, Rect2(ball_p + Vector2(-3.5, -BALL_R - 7), Vector2(7, 9)), 3,
		Color(0.32, 0.52, 0.22))
	var glow := 0.85 + 0.15 * sin(time_alive * 6.0)
	for s in [-1.0, 1.0]:
		c.draw_polygon(PackedVector2Array([
			ball_p + Vector2(s * 4.0, -5), ball_p + Vector2(s * 10.0, -5),
			ball_p + Vector2(s * 7.0, 1)]),
			PackedColorArray([Color(1.0, 0.90, 0.45, glow)]))
	c.draw_polygon(PackedVector2Array([
		ball_p + Vector2(-8, 5), ball_p + Vector2(-3, 10),
		ball_p + Vector2(1, 5), ball_p + Vector2(5, 10),
		ball_p + Vector2(9, 4), ball_p + Vector2(6, 11),
		ball_p + Vector2(-5, 11)]),
		PackedColorArray([Color(1.0, 0.90, 0.45, glow)]))
	if serve_wait > 0.0:
		dtext(c, "Get ready…", Vector2(W() / 2, py - 104), 34, accent2())
	# bottom status pill, sized for its longest text
	var bpill := Rect2(W() / 2 - 255, H() - 64, 510, 48)
	rrect(c, bpill, 24, Color(0.20, 0.12, 0.20, 0.94),
		Color(1, 1, 1, 0.32), 2)
	dtext(c, "Rolls %d  •  Squashes %d  •  Lives ♥ %d" % [
		roll_count, squash_count, lives], bpill.get_center(), 26,
		Color(1.0, 0.92, 0.80))

func _target_brick() -> Vector2:
	# lowest cracked pumpkin first (finish it), else lowest pumpkin,
	# else lowest brick of any kind
	var best := Vector2(W() / 2, 300)
	var best_y := -1.0
	for pass_i in 3:
		best_y = -1.0
		for br in bricks:
			if not br["alive"]:
				continue
			var kind: String = br["kind"]
			if pass_i == 0 and not (kind == "pumpkin"
					and int(br["hp"]) < int(br["maxhp"])):
				continue
			if pass_i == 1 and kind != "pumpkin":
				continue
			var rect := _brick_draw_rect(br)
			if rect.position.y > best_y:
				best_y = rect.position.y
				best = rect.get_center()
		if best_y >= 0.0:
			return best
	return best

func selftest_step(_i: int) -> void:
	var target := _target_brick()
	var desired := paddle_x
	if serve_wait > 0.0:
		desired = target.x
	elif ball_v.y > 0.0:
		var t := (_paddle_y() - ball_p.y) / ball_v.y
		var lx := ball_p.x + ball_v.x * maxf(t, 0.0)
		var lo := BALL_R + 12.0
		var hi := W() - BALL_R - 12.0
		var span := hi - lo
		var folded := fmod(lx - lo, span * 2.0)
		if folded < 0.0:
			folded += span * 2.0
		if folded > span:
			folded = span * 2.0 - folded
		var intercept := lo + folded
		var aim := atan2(target.x - intercept, _paddle_y() - target.y)
		var rel := clampf(aim / 1.02, -0.90, 0.90)
		desired = intercept - rel * paddle_w / 2.0
	else:
		desired = ball_p.x + ball_v.x * 0.30
	desired = clampf(desired, paddle_w / 2.0 + 8, W() - paddle_w / 2.0 - 8)
	var step := clampf(desired - paddle_x, -54.0, 54.0)
	drag(Vector2(paddle_x + step, _paddle_y()), Vector2.ZERO)

# Menu motif (extracted verbatim from core draw_menu_art, "pumpkinpatch" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	center.y += 30
	# dusk patch: scarecrow, rolling cracked pumpkin, cart
	var ppb_panel := Rect2(center + Vector2(-196, -152),
		Vector2(392, 304))
	rrect(c, ppb_panel, 30, Color(0.23, 0.16, 0.38))
	c.draw_circle(center + Vector2(148, -106), 30,
		Color(0.98, 0.94, 0.82))
	c.draw_circle(center + Vector2(138, -114), 6,
		Color(0.88, 0.84, 0.70))
	c.draw_circle(center + Vector2(158, -96), 4.5,
		Color(0.88, 0.84, 0.70))
	for ppb_k in 12:
		var ppb_sx: float = -172.0 + float((ppb_k * 67) % 300)
		var ppb_sy: float = -136.0 + float((ppb_k * 41) % 84)
		var ppb_tw: float = 0.35 + 0.30 * sin(time_alive * 2.4
			+ float(ppb_k * 2))
		c.draw_circle(center + Vector2(ppb_sx, ppb_sy), 2.6,
			Color(1, 1, 1, ppb_tw))
	# soil field with furrows
	rrect(c, Rect2(center + Vector2(-196, 36), Vector2(392, 116)),
		24, Color(0.36, 0.24, 0.18))
	for ppb_k2 in 3:
		var ppb_fy: float = 66.0 + float(ppb_k2) * 34.0
		c.draw_line(center + Vector2(-182, ppb_fy),
			center + Vector2(182, ppb_fy),
			Color(0.24, 0.15, 0.11, 0.8), 5.0, true)
	# scarecrow leaning right, hat tilt is the deflection tell
	var ppb_sc := center + Vector2(-118, -34)
	c.draw_line(ppb_sc + Vector2(0, 86), ppb_sc + Vector2(10, -34),
		Color(0.45, 0.32, 0.18), 9.0, true)
	var ppb_shoulder: Vector2 = ppb_sc + Vector2(6, -8)
	c.draw_line(ppb_shoulder + Vector2(-56, -10),
		ppb_shoulder + Vector2(56, 10),
		Color(0.45, 0.32, 0.18), 8.0, true)
	for ppb_s in [-1.0, 1.0]:
		var ppb_hand: Vector2 = ppb_shoulder \
			+ Vector2(ppb_s * 56.0, ppb_s * 10.0)
		for ppb_k3 in 3:
			var ppb_ha: float = float(ppb_k3 - 1) * 0.5 \
				+ (0.0 if ppb_s > 0 else PI)
			c.draw_line(ppb_hand, ppb_hand
				+ Vector2(cos(ppb_ha), sin(ppb_ha)) * 17.0,
				Color(0.92, 0.78, 0.38), 4.5, true)
	var ppb_shirt := Rect2(ppb_sc + Vector2(-27, -2),
		Vector2(58, 62))
	rrect(c, ppb_shirt, 9, Color(0.62, 0.26, 0.30),
		Color(0.34, 0.14, 0.16), 2)
	for ppb_k4 in 3:
		var ppb_lx: float = ppb_shirt.position.x \
			+ ppb_shirt.size.x * (0.25 + float(ppb_k4) * 0.25)
		c.draw_line(Vector2(ppb_lx, ppb_shirt.position.y + 3),
			Vector2(ppb_lx, ppb_shirt.position.y
			+ ppb_shirt.size.y - 3), Color(1, 1, 1, 0.28), 3.0, true)
	var ppb_head: Vector2 = ppb_sc + Vector2(13, -46)
	c.draw_circle(ppb_head, 19.0, Color(0.94, 0.80, 0.58))
	for ppb_s2 in [-1.0, 1.0]:
		c.draw_circle(ppb_head + Vector2(ppb_s2 * 7.0, -2), 3.2,
			Color(0.24, 0.16, 0.10))
	c.draw_arc(ppb_head + Vector2(0, 4), 8.0, PI * 0.15,
		PI * 0.85, 10, Color(0.24, 0.16, 0.10), 3.0, true)
	c.draw_line(ppb_head + Vector2(-30, -18),
		ppb_head + Vector2(30, -8), Color(0.85, 0.66, 0.30), 8.0, true)
	c.draw_polygon(PackedVector2Array([
		ppb_head + Vector2(-16, -14), ppb_head + Vector2(16, -11),
		ppb_head + Vector2(14, -36), ppb_head + Vector2(-6, -38)]),
		PackedColorArray([Color(0.92, 0.72, 0.34)]))
	var ppb_chip: Vector2 = ppb_sc + Vector2(2, 74)
	c.draw_circle(ppb_chip, 14.0, Color(0.16, 0.10, 0.22, 0.9))
	dtext(c, "↗", ppb_chip, 23, Color(1.0, 0.85, 0.45))
	# pumpkins: whole, cracked-and-rolling, whole
	var ppb_pumps: Array = [
		[Vector2(2, 88), 40.0, false],
		[Vector2(104, 38), 48.0, true],
		[Vector2(164, 108), 36.0, false]]
	for ppb_p in ppb_pumps:
		var ppb_ctr: Vector2 = center + (ppb_p[0] as Vector2)
		var ppb_rx: float = float(ppb_p[1])
		var ppb_ry: float = ppb_rx * 0.82
		var ppb_cracked: bool = bool(ppb_p[2])
		if ppb_cracked:
			# roll motion arcs + carved arrow pointing right
			for ppb_k5 in 3:
				c.draw_arc(ppb_ctr + Vector2(-ppb_rx - 6.0
					- float(ppb_k5) * 13.0, 6), 17.0,
					PI * 0.7, PI * 1.5, 14,
					Color(1.0, 0.80, 0.45, 0.75
					- float(ppb_k5) * 0.2), 4.0, true)
		var ppb_pts := PackedVector2Array()
		for ppb_k6 in 28:
			var ppb_a: float = float(ppb_k6) / 28.0 * TAU
			ppb_pts.append(ppb_ctr + Vector2(cos(ppb_a) * ppb_rx,
				sin(ppb_a) * ppb_ry))
		c.draw_polygon(ppb_pts, PackedColorArray([
			Color(0.88, 0.44, 0.12) if ppb_cracked
			else Color(0.96, 0.52, 0.14)]))
		for ppb_rib in [-0.62, -0.32, 0.0, 0.32, 0.62]:
			var ppb_rib_pts := PackedVector2Array()
			for ppb_k7 in 13:
				var ppb_t: float = float(ppb_k7) / 12.0
				var ppb_yy: float = lerpf(-ppb_ry * 0.92,
					ppb_ry * 0.92, ppb_t)
				var ppb_bulge: float = sqrt(maxf(
					1.0 - pow(ppb_yy / ppb_ry, 2.0), 0.0))
				ppb_rib_pts.append(ppb_ctr
					+ Vector2(ppb_rib * ppb_rx * ppb_bulge, ppb_yy))
			c.draw_polyline(ppb_rib_pts,
				Color(0.72, 0.34, 0.08, 0.75), 3.0, true)
		c.draw_circle(ppb_ctr + Vector2(-ppb_rx * 0.38,
			-ppb_ry * 0.42), ppb_rx * 0.20, Color(1, 1, 1, 0.30))
		rrect(c, Rect2(ppb_ctr + Vector2(-6, -ppb_ry - 13),
			Vector2(13, 17)), 5, Color(0.32, 0.52, 0.22),
			Color(0.20, 0.36, 0.14), 1)
		c.draw_circle(ppb_ctr + Vector2(17, -ppb_ry - 5), 9.0,
			Color(0.38, 0.66, 0.28))
		if ppb_cracked:
			c.draw_polyline(PackedVector2Array([
				ppb_ctr + Vector2(-ppb_rx * 0.55, -ppb_ry * 0.55),
				ppb_ctr + Vector2(-ppb_rx * 0.18, -ppb_ry * 0.15),
				ppb_ctr + Vector2(-ppb_rx * 0.42, ppb_ry * 0.30),
				ppb_ctr + Vector2(-ppb_rx * 0.10, ppb_ry * 0.68)]),
				Color(0.38, 0.16, 0.05), 4.5, true)
			for ppb_s3 in [-1.0, 1.0]:
				c.draw_circle(ppb_ctr
					+ Vector2(ppb_s3 * ppb_rx * 0.34,
					-ppb_ry * 0.12), 6.0, Color(0.30, 0.14, 0.05))
			c.draw_arc(ppb_ctr + Vector2(0, ppb_ry * 0.52),
				ppb_rx * 0.26, PI * 1.15, PI * 1.85, 14,
				Color(0.30, 0.14, 0.05), 4.5, true)
			var ppb_ap: Vector2 = ppb_ctr \
				+ Vector2(ppb_rx * 0.62, ppb_ry * 0.58)
			c.draw_line(ppb_ap + Vector2(-13, 0),
				ppb_ap + Vector2(11, 0),
				Color(1.0, 0.92, 0.70), 6.0, true)
			c.draw_polygon(PackedVector2Array([
				ppb_ap + Vector2(21, 0), ppb_ap + Vector2(8, -8),
				ppb_ap + Vector2(8, 8)]),
				PackedColorArray([Color(1.0, 0.92, 0.70)]))
	# jack-o'-lantern ball on a dotted bounce arc
	var ppb_ball := center + Vector2(34, -78)
	for ppb_k8 in 9:
		var ppb_t2: float = float(ppb_k8) / 8.0
		var ppb_dp: Vector2 = center + Vector2(
			lerpf(-44.0, 104.0, ppb_t2),
			-34.0 - sin(ppb_t2 * PI) * 58.0 + ppb_t2 * 26.0)
		c.draw_circle(ppb_dp, 3.6, Color(1, 1, 1, 0.55))
	c.draw_circle(ppb_ball, 27.0, Color(1.0, 0.66, 0.22, 0.25))
	c.draw_circle(ppb_ball, 20.0, Color(0.97, 0.56, 0.16))
	rrect(c, Rect2(ppb_ball + Vector2(-4, -27), Vector2(9, 11)), 3,
		Color(0.32, 0.52, 0.22))
	for ppb_s4 in [-1.0, 1.0]:
		c.draw_polygon(PackedVector2Array([
			ppb_ball + Vector2(ppb_s4 * 5.0, -6),
			ppb_ball + Vector2(ppb_s4 * 13.0, -6),
			ppb_ball + Vector2(ppb_s4 * 9.0, 1)]),
			PackedColorArray([Color(1.0, 0.90, 0.45)]))
	c.draw_polygon(PackedVector2Array([
		ppb_ball + Vector2(-10, 6), ppb_ball + Vector2(-4, 12),
		ppb_ball + Vector2(1, 6), ppb_ball + Vector2(6, 12),
		ppb_ball + Vector2(11, 5), ppb_ball + Vector2(7, 14),
		ppb_ball + Vector2(-6, 14)]),
		PackedColorArray([Color(1.0, 0.90, 0.45)]))
	# harvest cart paddle, bottom-left
	var ppb_cart := Rect2(center + Vector2(-176, 92),
		Vector2(150, 30))
	for ppb_wx in [-48.0, 48.0]:
		var ppb_wheel: Vector2 = ppb_cart.get_center() \
			+ Vector2(ppb_wx, 20)
		c.draw_circle(ppb_wheel, 16.0, Color(0.30, 0.20, 0.12))
		c.draw_circle(ppb_wheel, 10.0, Color(0.55, 0.38, 0.20))
	rrect(c, ppb_cart, 11, Color(0.58, 0.38, 0.20),
		Color(0.36, 0.23, 0.12), 2)
	for ppb_k9 in 4:
		var ppb_lx2: float = ppb_cart.position.x + 16.0 \
			+ float(ppb_k9) * (ppb_cart.size.x - 32.0) / 3.0
		c.draw_line(Vector2(ppb_lx2, ppb_cart.position.y + 4),
			Vector2(ppb_lx2, ppb_cart.position.y
			+ ppb_cart.size.y - 4), Color(0.42, 0.27, 0.14), 4.0, true)
	rrect(c, ppb_panel, 30, Color(0, 0, 0, 0),
		Color(0.45, 0.26, 0.14), 8)
