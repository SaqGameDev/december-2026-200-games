# Volcano Brick Quarry — brick breaker in a volcanic quarry. Lava bricks
# erupt when broken, blasting their eight neighbours (chains included) but
# heating the paddle so it shrinks until it cools. Obsidian and gem bricks,
# cooling / wide / multi-ball / slow / life power-ups.
extends "res://scripts/core.gd"

const COLS := 8
const BRICK_H := 44.0
const BRICK_TOP := 198.0
var bricks: Array = []        # {col, row, hp, maxhp, kind, alive, power, colr}
var balls: Array = []         # {p, v}
var paddle_x: float = 0.0
var paddle_w: float = 168.0
var paddle_base_w: float = 168.0
var heat: float = 0.0         # 0..100, shrinks the paddle
var heat_delay: float = 0.0
var wide_timer: float = 0.0
var slow_timer: float = 0.0
var lives: int = 3
var falling: Array = []       # power-ups {p, kind}
var eruptions: Array = []     # pending lava bricks (chain queue)
var flashes: Array = []       # eruption rings {p, t}
var serve_wait: float = 0.0
var steam_timer: float = 0.0
var strata_cols: Array[Color] = [
	Color(0.85, 0.38, 0.28), Color(0.92, 0.55, 0.30), Color(0.88, 0.70, 0.42),
	Color(0.55, 0.52, 0.58), Color(0.72, 0.42, 0.34), Color(0.45, 0.40, 0.44)]

func game_config() -> Dictionary:
	return {
		"title": "Volcano Brick Quarry",
		"subtitle": "Quarry the volcano. Mind the lava.",
		"howto": "Drag to move the paddle. Keep the molten ball bouncing and smash every brick in the quarry wall.\n\nLAVA bricks erupt when broken, blasting all eight neighbouring bricks — eruptions can chain. But each eruption heats your paddle, and a hot paddle shrinks until it cools. Catch a C capsule to cool it instantly.\n\nSturdy bricks crack before they break, obsidian takes four hits, and gem bricks pay a bonus. Other capsules widen the paddle (W), split the ball (M), slow it down (S) or grant a life (+).\n\nClear the whole wall to finish the level. Don't drop the ball in the lava pool.",
		"hint": "Drag to move — lava bricks erupt!",
		"motif": "volcano",
		"has_levels": true,
		"bg_top": Color(0.10, 0.05, 0.10), "bg_bot": Color(0.24, 0.08, 0.06),
		"accent": Color(1.0, 0.48, 0.16), "accent2": Color(0.30, 0.90, 0.85),
		"panel": Color(0.16, 0.08, 0.10, 0.94),
	}

func _paddle_y() -> float: return H() - 170.0

func reset_game() -> void:
	lives = 3
	paddle_x = W() / 2.0
	paddle_w = paddle_base_w
	heat = 0.0
	heat_delay = 0.0
	wide_timer = 0.0
	slow_timer = 0.0
	falling.clear()
	eruptions.clear()
	flashes.clear()
	_build_level()
	_serve()

func _brick_rect(col_i: int, row: int) -> Rect2:
	var bw: float = (W() - 72.0) / COLS
	return Rect2(36.0 + col_i * bw + 4.0, BRICK_TOP + row * (BRICK_H + 8.0), bw - 8.0, BRICK_H)

func _set_kind(br: Dictionary, kind: String) -> void:
	br["kind"] = kind
	match kind:
		"sturdy": br["hp"] = 2
		"obsidian": br["hp"] = 4
		_: br["hp"] = 1
	br["maxhp"] = br["hp"]

func _build_level() -> void:
	bricks.clear()
	var rows: int = mini(7 + (level - 1) / 2, 9)
	var r := RandomNumberGenerator.new()
	r.seed = 7300 + level * 97
	var pattern: int = (level - 1) % 6
	for row in rows:
		for col_i in COLS:
			if not _include(pattern, row, col_i, rows):
				continue
			var br := {
				"col": col_i, "row": row, "hp": 1, "maxhp": 1, "kind": "normal",
				"alive": true, "power": "",
				"colr": strata_cols[(row + (level - 1)) % strata_cols.size()],
			}
			var roll: float = r.randf()
			var lava_chance: float = 0.13 + minf(float(level), 10.0) * 0.006
			if roll < lava_chance:
				_set_kind(br, "lava")
			elif roll < lava_chance + 0.06:
				_set_kind(br, "gem")
			elif level >= 3 and roll < lava_chance + 0.06 + 0.05:
				_set_kind(br, "obsidian")
			elif r.randf() < 0.16 + float(level) * 0.01:
				_set_kind(br, "sturdy")
			if r.randf() < 0.13:
				var kinds: Array = ["cool", "cool", "wide", "multi", "slow", "life"]
				br["power"] = kinds[r.randi_range(0, kinds.size() - 1)]
			bricks.append(br)
	_force_showcase(rows, r)

func _include(pattern: int, row: int, col_i: int, rows: int) -> bool:
	match pattern:
		0:  # volcano cone, widening downward
			return absi(col_i * 2 - 7) <= 1 + row * 2
		1:  # crater walls
			return row == 0 or row == rows - 1 or col_i == 0 or col_i == COLS - 1 or (row + col_i) % 3 == 0
		2:  # lava falls: hanging columns
			return col_i % 2 == 0 or row < 2
		3:  # quarry terraces
			return row % 2 == 0 or col_i % 3 != 2
		4:  # obsidian core wall
			return true
		_:  # scattered strata
			return (col_i * 3 + row * 5) % 6 != 0

func _force_showcase(rows: int, r: RandomNumberGenerator) -> void:
	# guarantee the twist is visible early: lava low in the wall, a gem,
	# obsidian up top — whatever the pattern rolled
	var bottom: Array = []
	var top: Array = []
	var middle: Array = []
	var lava_count: int = 0
	for br in bricks:
		if str(br["kind"]) == "lava":
			lava_count += 1
		if int(br["row"]) >= rows - 2:
			bottom.append(br)
		elif int(br["row"]) == 0:
			top.append(br)
		else:
			middle.append(br)
	if bottom.size() >= 2:
		_set_kind(bottom[bottom.size() / 4], "lava")
		_set_kind(bottom[mini(bottom.size() - 1, bottom.size() * 3 / 4 + 2)], "lava")
		lava_count = maxi(lava_count, 2)
	var guard: int = 0
	while lava_count < 4 and guard < 60:
		guard += 1
		var br: Dictionary = bricks[r.randi_range(0, bricks.size() - 1)]
		if str(br["kind"]) == "normal":
			_set_kind(br, "lava")
			lava_count += 1
	if middle.size() > 0:
		_set_kind(middle[middle.size() / 2], "gem")
	if top.size() >= 2:
		_set_kind(top[0], "obsidian")
		_set_kind(top[top.size() - 1], "obsidian")

func _serve() -> void:
	balls = [{"p": Vector2(paddle_x, _paddle_y() - 26.0),
		"v": Vector2(rng.randf_range(-0.42, 0.42), -1.0).normalized() * _ball_speed()}]
	serve_wait = 0.35

func _ball_speed() -> float:
	return minf(580.0 + float(level) * 20.0, 800.0) * (0.62 if slow_timer > 0.0 else 1.0)

func _clamp_paddle() -> void:
	paddle_x = clampf(paddle_x, paddle_w / 2.0 + 8.0, W() - paddle_w / 2.0 - 8.0)

func press(pos: Vector2) -> void:
	paddle_x = pos.x
	_clamp_paddle()

func release(_pos: Vector2) -> void:
	pass

func drag(pos: Vector2, _rel: Vector2) -> void:
	paddle_x = pos.x
	_clamp_paddle()

func tick_game(delta: float) -> void:
	wide_timer = maxf(0.0, wide_timer - delta)
	slow_timer = maxf(0.0, slow_timer - delta)
	if heat_delay > 0.0:
		heat_delay -= delta
	else:
		heat = maxf(0.0, heat - 16.0 * delta)
	var heat_factor: float = 1.0 - 0.42 * heat / 100.0
	paddle_w = paddle_base_w * heat_factor * (1.5 if wide_timer > 0.0 else 1.0)
	_clamp_paddle()
	# steam wisps off a hot paddle — the cooling visual
	if heat > 25.0:
		steam_timer -= delta
		if steam_timer <= 0.0:
			steam_timer = 0.14
			burst(Vector2(paddle_x + rng.randf_range(-paddle_w, paddle_w) * 0.4, _paddle_y() - 6.0),
				Color(1, 1, 1, 0.45), 2, 55.0)
	var fi: int = flashes.size() - 1
	while fi >= 0:
		flashes[fi]["t"] = float(flashes[fi]["t"]) + delta
		if float(flashes[fi]["t"]) > 0.45:
			flashes.remove_at(fi)
		fi -= 1
	if serve_wait > 0.0:
		serve_wait -= delta
		if balls.size() > 0:
			balls[0]["p"] = Vector2(paddle_x, _paddle_y() - 26.0)
		return
	var steps: int = 4
	var sub: float = delta / float(steps)
	for s in steps:
		_move_balls(sub)
		if state != ST_PLAYING:
			return
	var i: int = falling.size() - 1
	while i >= 0:
		var f: Dictionary = falling[i]
		f["p"] = (f["p"] as Vector2) + Vector2(0, 300.0) * delta
		var p: Vector2 = f["p"]
		if p.y > _paddle_y() - 16.0 and p.y < _paddle_y() + 36.0 and absf(p.x - paddle_x) < paddle_w / 2.0 + 24.0:
			_apply_power(str(f["kind"]), p)
			falling.remove_at(i)
		elif p.y > H() + 40.0:
			falling.remove_at(i)
		i -= 1

func _move_balls(delta: float) -> void:
	var i: int = balls.size() - 1
	while i >= 0:
		var b: Dictionary = balls[i]
		var p: Vector2 = b["p"]
		var v: Vector2 = b["v"]
		v = v.normalized() * _ball_speed()
		p += v * delta
		var r: float = 15.0
		if p.x < r + 10.0:
			p.x = r + 10.0; v.x = absf(v.x); sfx("bounce", 0.9)
		if p.x > W() - r - 10.0:
			p.x = W() - r - 10.0; v.x = -absf(v.x); sfx("bounce", 0.9)
		if p.y < 158.0 + r:
			p.y = 158.0 + r; v.y = absf(v.y); sfx("bounce", 0.9)
		var py: float = _paddle_y()
		if v.y > 0.0 and p.y + r >= py and p.y - r <= py + 28.0 and absf(p.x - paddle_x) <= paddle_w / 2.0 + r:
			var rel: float = clampf((p.x - paddle_x) / (paddle_w / 2.0), -1.0, 1.0)
			var ang: float = -PI / 2.0 + rel * 1.05
			v = Vector2(cos(ang), sin(ang)) * _ball_speed()
			p.y = py - r - 1.0
			sfx("bounce", 1.1)
			burst(p, accent() if heat > 40.0 else accent2(), 5, 150.0)
		for br in bricks:
			if not br["alive"]:
				continue
			var rect := _brick_rect(int(br["col"]), int(br["row"]))
			if rect.grow(r * 0.72).has_point(p):
				var prev: Vector2 = p - v * delta
				if prev.y + r * 0.72 <= rect.position.y or prev.y - r * 0.72 >= rect.position.y + rect.size.y:
					v.y = -v.y
				else:
					v.x = -v.x
				_damage_brick(br, 1)
				_process_eruptions()
				break
		b["p"] = p
		b["v"] = v
		if state != ST_PLAYING:
			return
		if p.y > H() - 60.0:
			balls.remove_at(i)
			if balls.is_empty():
				lives -= 1
				heat = maxf(0.0, heat - 40.0)
				sfx("fail")
				buzz(70)
				do_shake(9.0)
				burst(Vector2(p.x, H() - 84.0), accent(), 26, 300.0)
				if lives <= 0:
					game_over(false, "The last ball sank into the lava pool.")
					return
				popup(Vector2(W() / 2.0, _paddle_y() - 120.0), "%d lives left" % lives, accent())
				_serve()
		i -= 1

func _brick_score(kind: String) -> int:
	match kind:
		"lava": return 80
		"gem": return 250
		"obsidian": return 150
		"sturdy": return 75
		_: return 50

func _damage_brick(br: Dictionary, dmg: int) -> void:
	if not br["alive"]:
		return
	br["hp"] = int(br["hp"]) - dmg
	var rect := _brick_rect(int(br["col"]), int(br["row"]))
	var ctr := rect.get_center()
	var kind: String = str(br["kind"])
	if int(br["hp"]) > 0:
		add_score(10, ctr, Color(1, 1, 1, 0.8))
		sfx("hit", 1.2 if kind == "obsidian" else 1.0)
		burst(ctr, Color(0.85, 0.75, 0.65), 6, 180.0)
		return
	br["alive"] = false
	add_score(_brick_score(kind), ctr, accent() if kind == "lava" else accent2() if kind == "gem" else br["colr"])
	match kind:
		"lava":
			eruptions.append(br)
		"gem":
			burst(ctr, accent2(), 24, 320.0)
			popup(ctr + Vector2(0, -34), "GEM!", accent2())
			sfx("collect", 1.35)
		_:
			burst(ctr, br["colr"], 14, 260.0)
			sfx("pop", rng.randf_range(0.95, 1.2))
	if str(br["power"]) != "":
		falling.append({"p": ctr, "kind": str(br["power"])})

func _process_eruptions() -> void:
	while eruptions.size() > 0:
		var br: Dictionary = eruptions.pop_front()
		var ctr := _brick_rect(int(br["col"]), int(br["row"])).get_center()
		heat = minf(100.0, heat + 30.0)
		heat_delay = 0.9
		flashes.append({"p": ctr, "t": 0.0})
		burst(ctr, Color(1.0, 0.52, 0.16), 34, 400.0)
		burst(ctr, Color(1.0, 0.85, 0.35), 16, 280.0)
		popup(ctr + Vector2(0, -40), "ERUPTION!", accent())
		sfx("hit", 0.55)
		sfx("pop", 0.65)
		buzz(45)
		do_shake(7.0)
		for dr in range(-1, 2):
			for dc in range(-1, 2):
				if dc == 0 and dr == 0:
					continue
				var nb := _brick_at(int(br["col"]) + dc, int(br["row"]) + dr)
				if nb.size() > 0 and nb["alive"]:
					burst(_brick_rect(int(nb["col"]), int(nb["row"])).get_center(),
						Color(1.0, 0.65, 0.25), 7, 220.0)
					_damage_brick(nb, 1)  # lava neighbours chain-erupt
	_check_clear()

func _brick_at(col_i: int, row: int) -> Dictionary:
	for br in bricks:
		if int(br["col"]) == col_i and int(br["row"]) == row:
			return br
	return {}

func _check_clear() -> void:
	if state != ST_PLAYING:
		return
	for br in bricks:
		if br["alive"]:
			return
	add_score(lives * 150 + int(100.0 - heat), Vector2(W() / 2.0, 320), accent())
	game_over(true, "Quarry %d cleared with %d lives to spare." % [level, lives])

func _apply_power(kind: String, p: Vector2) -> void:
	sfx("collect")
	match kind:
		"cool":
			heat = 0.0
			heat_delay = 0.0
			popup(p, "COOLED!", Color(0.55, 0.92, 1.0))
			burst(p, Color(0.55, 0.92, 1.0), 18, 240.0)
		"wide":
			wide_timer = 14.0
			popup(p, "WIDE PADDLE!", accent2())
		"slow":
			slow_timer = 10.0
			popup(p, "SLOW BALL!", accent2())
		"life":
			lives = mini(lives + 1, 6)
			popup(p, "+1 LIFE!", Color(0.5, 1.0, 0.6))
		"multi":
			popup(p, "MULTI-BALL!", accent())
			var extra: Array = []
			for b in balls:
				for ang in [-0.5, 0.5]:
					extra.append({"p": b["p"], "v": (b["v"] as Vector2).rotated(ang)})
			for e in extra:
				if balls.size() < 6:
					balls.append(e)

func _bricks_left() -> int:
	var n: int = 0
	for br in bricks:
		if br["alive"]:
			n += 1
	return n

func hud_text() -> String:
	return "Lv %d • ♥ %d • %d left" % [level, lives, _bricks_left()]

# ---------------------------------------------------------------- drawing
func draw_game(c: Control) -> void:
	_draw_volcano(c)
	_draw_quarry_walls(c)
	_draw_heat_meter(c)
	for br in bricks:
		if br["alive"]:
			_draw_brick(c, br)
	for f in flashes:
		var t: float = float(f["t"]) / 0.45
		c.draw_arc(f["p"], 30.0 + t * 130.0, 0, TAU, 40, Color(1.0, 0.62, 0.22, 0.75 * (1.0 - t)), 7.0, true)
		c.draw_circle(f["p"], 44.0 * (1.0 - t), Color(1.0, 0.80, 0.35, 0.35 * (1.0 - t)))
	_draw_falling(c)
	_draw_lava_pool(c)
	_draw_paddle(c)
	for b in balls:
		var p: Vector2 = b["p"]
		var v: Vector2 = b["v"]
		for t in range(4, 0, -1):
			c.draw_circle(p - v.normalized() * float(t) * 13.0, 15.0 - float(t) * 2.6,
				Color(1.0, 0.55, 0.20, 0.10 + float(4 - t) * 0.05))
		c.draw_circle(p, 17.0, Color(1.0, 0.52, 0.16, 0.35))
		c.draw_circle(p, 15.0, Color(0.30, 0.16, 0.12))
		c.draw_circle(p + Vector2(-4, -4), 8.0, Color(1.0, 0.62, 0.20))
		c.draw_circle(p + Vector2(-5, -6), 4.0, Color(1.0, 0.88, 0.45))
	if serve_wait > 0.0:
		dtext(c, "Get ready…", Vector2(W() / 2.0, _paddle_y() - 90.0), 34, accent())

func _draw_volcano(c: Control) -> void:
	var cx: float = W() / 2.0
	var peak := Vector2(cx, 168.0)
	c.draw_polygon(PackedVector2Array([
		Vector2(cx - 330, H() - 90), peak + Vector2(-46, 0), peak + Vector2(46, 0),
		Vector2(cx + 330, H() - 90)]), PackedColorArray([Color(0.16, 0.09, 0.11, 0.85)]))
	# glowing crater
	var glow: float = 0.75 + sin(time_alive * 2.6) * 0.25
	c.draw_circle(peak + Vector2(0, 4), 52.0 * glow, Color(1.0, 0.50, 0.16, 0.20))
	rrect(c, Rect2(peak + Vector2(-48, -8), Vector2(96, 20)), 10, Color(1.0, 0.55, 0.18))
	rrect(c, Rect2(peak + Vector2(-34, -5), Vector2(68, 12)), 6, Color(1.0, 0.82, 0.35))
	# lava streaks running down the cone
	for i in 5:
		var sx: float = cx + (float(i) - 2.0) * 34.0
		var pts := PackedVector2Array()
		for k in 7:
			var t: float = float(k) / 6.0
			pts.append(Vector2(sx + (float(i) - 2.0) * t * 62.0 + sin(t * 9.0 + float(i)) * 7.0,
				186.0 + t * (H() - 348.0)))
		c.draw_polyline(pts, Color(1.0, 0.50, 0.16, 0.16), 7.0, true)
	# smoke puffs + rising embers
	for i in 6:
		var t: float = fmod(time_alive * 0.09 + float(i) / 6.0, 1.0)
		var p := peak + Vector2(sin(time_alive * 0.8 + float(i) * 2.0) * 16.0 + t * 60.0,
			-26.0 - t * 120.0)
		c.draw_circle(p, 14.0 + t * 30.0, Color(0.75, 0.72, 0.75, 0.16 * (1.0 - t)))
	for i in 22:
		var fx: float = fmod(float(i) * 0.439 + 0.07, 1.0)
		var rise: float = fmod(time_alive * (26.0 + float(i % 4) * 9.0) + float(i) * 131.0, H() - 220.0)
		var p := Vector2(fx * W() + sin(time_alive * 2.2 + float(i)) * 8.0, H() - 110.0 - rise)
		c.draw_circle(p, 2.6, Color(1.0, 0.66, 0.28, 0.55))

func _draw_quarry_walls(c: Control) -> void:
	for side in 2:
		var x: float = 0.0 if side == 0 else W() - 26.0
		var y: float = 170.0
		var row_i: int = 0
		while y < H() - 100.0:
			var off: float = 6.0 if row_i % 2 == 0 else -2.0
			rrect(c, Rect2(x + off, y, 30, 40), 6,
				Color(0.34, 0.28, 0.30) if row_i % 2 == 0 else Color(0.42, 0.34, 0.34),
				Color(0, 0, 0, 0.35), 2)
			y += 44.0
			row_i += 1

func _draw_heat_meter(c: Control) -> void:
	rrect(c, Rect2(28, 102, W() - 56, 48), 22, panel_col(), Color(1, 1, 1, 0.20), 2)
	var frac: float = clampf(heat / 100.0, 0.0, 1.0)
	var label: String = "PADDLE HEAT"
	if heat > 60.0:
		label = "PADDLE HEAT — SHRUNK!"
	elif heat > 5.0:
		label = "PADDLE HEAT — cooling…"
	dtext(c, label, Vector2(W() / 2.0, 118), 26,
		Color(1.0, 0.68, 0.55) if heat > 60.0 else Color(1, 1, 1))
	rrect(c, Rect2(52, 130, W() - 104, 12), 6, Color(1, 1, 1, 0.16))
	if frac > 0.01:
		var hc := Color(0.45, 0.90, 0.55).lerp(Color(1.0, 0.35, 0.18), frac)
		rrect(c, Rect2(52, 130, (W() - 104) * frac, 12), 6, hc)

func _draw_brick(c: Control, br: Dictionary) -> void:
	var rect := _brick_rect(int(br["col"]), int(br["row"]))
	var kind: String = str(br["kind"])
	var colr: Color = br["colr"]
	var dmg: float = 1.0 - float(br["hp"]) / float(br["maxhp"])
	match kind:
		"lava":
			var pulse: float = 0.5 + 0.5 * sin(time_alive * 4.5 + float(br["col"] * 2 + br["row"]))
			rrect(c, rect, 11, Color(0.22, 0.11, 0.10), Color(1.0, 0.55, 0.20, 0.75), 2)
			var crack := Color(1.0, 0.52 + pulse * 0.25, 0.14)
			c.draw_polyline(PackedVector2Array([
				rect.position + Vector2(8, rect.size.y * 0.7),
				rect.position + Vector2(rect.size.x * 0.35, rect.size.y * 0.35),
				rect.position + Vector2(rect.size.x * 0.55, rect.size.y * 0.75),
				rect.position + Vector2(rect.size.x - 8, rect.size.y * 0.3)]), crack, 4.0, true)
			c.draw_circle(rect.get_center() + Vector2(0, -6), 5.0 + pulse * 2.5, Color(1.0, 0.80, 0.32))
			return
		"obsidian":
			rrect(c, rect, 11, Color(0.09, 0.07, 0.16).lightened(dmg * 0.25),
				Color(0.62, 0.50, 1.0, 0.65), 2)
			c.draw_polygon(PackedVector2Array([
				rect.position + Vector2(10, rect.size.y - 6),
				rect.position + Vector2(rect.size.x * 0.45, 5),
				rect.position + Vector2(rect.size.x * 0.68, 5),
				rect.position + Vector2(rect.size.x * 0.33, rect.size.y - 6)]),
				PackedColorArray([Color(1, 1, 1, 0.16)]))
		"gem":
			rrect(c, rect, 11, Color(0.40, 0.36, 0.42), Color(1, 1, 1, 0.5), 2)
			var ctr := rect.get_center()
			var sparkle: float = 0.85 + sin(time_alive * 5.0 + float(br["col"])) * 0.15
			c.draw_polygon(PackedVector2Array([
				ctr + Vector2(0, -15) * sparkle, ctr + Vector2(12, 0),
				ctr + Vector2(0, 15) * sparkle, ctr + Vector2(-12, 0)]),
				PackedColorArray([accent2()]))
			c.draw_circle(ctr + Vector2(-4, -5), 3.5, Color(1, 1, 1, 0.9))
			return
		"sturdy":
			rrect(c, rect, 11, colr.darkened(0.28 + dmg * 0.25), Color(1, 1, 1, 0.55), 2)
			for sx in [10.0, rect.size.x - 10.0]:
				c.draw_circle(rect.position + Vector2(sx, 10), 3.5, Color(0.85, 0.85, 0.88))
				c.draw_circle(rect.position + Vector2(sx, rect.size.y - 10), 3.5, Color(0.85, 0.85, 0.88))
		_:
			rrect(c, rect, 11, colr.darkened(dmg * 0.3), Color(1, 1, 1, 0.5), 2)
	rrect(c, Rect2(rect.position + Vector2(5, 4), Vector2(rect.size.x - 10, rect.size.y * 0.34)),
		7, Color(1, 1, 1, 0.24))
	if dmg > 0.0:
		c.draw_line(rect.position + Vector2(9, 6),
			rect.position + Vector2(rect.size.x * 0.5, rect.size.y - 6), Color(0, 0, 0, 0.45), 2.5, true)
		c.draw_line(rect.position + Vector2(rect.size.x * 0.5, rect.size.y - 6),
			rect.position + Vector2(rect.size.x - 11, 8), Color(0, 0, 0, 0.45), 2.5, true)
	if int(br["maxhp"]) > 1:
		c.draw_circle(rect.get_center(), 15.0, Color(0, 0, 0, 0.58))
		dtext(c, str(br["hp"]), rect.get_center(), 26, Color(1, 1, 1))

func _draw_falling(c: Control) -> void:
	var labels := {"cool": "C", "wide": "W", "multi": "M", "slow": "S", "life": "+"}
	var cols := {"cool": Color(0.45, 0.88, 1.0), "wide": Color(0.45, 0.92, 0.55),
		"multi": Color(0.78, 0.55, 1.0), "slow": Color(0.45, 0.65, 1.0),
		"life": Color(1.0, 0.55, 0.70)}
	for f in falling:
		var p: Vector2 = f["p"]
		var kind: String = str(f["kind"])
		var bob: float = sin(time_alive * 6.0) * 2.5
		rrect(c, Rect2(p + Vector2(-26, -20 + bob), Vector2(52, 40)), 20, cols[kind], Color.WHITE, 3)
		dtext(c, labels[kind], p + Vector2(0, bob), 30, Color(0.10, 0.08, 0.10))

func _draw_lava_pool(c: Control) -> void:
	var top: float = H() - 92.0
	rrect(c, Rect2(0, top, W(), 92), 0, Color(0.55, 0.16, 0.06))
	rrect(c, Rect2(0, top, W(), 26), 0, Color(0.92, 0.36, 0.10))
	var pts := PackedVector2Array()
	for x in range(0, int(W()) + 40, 40):
		pts.append(Vector2(float(x), top + 4.0 + sin(time_alive * 2.8 + float(x) * 0.025) * 4.0))
	c.draw_polyline(pts, Color(1.0, 0.78, 0.30), 5.0, true)
	for i in 9:
		var fx: float = fmod(float(i) * 0.173 + 0.05, 1.0)
		var by: float = top + 30.0 + fmod(float(i) * 37.0, 48.0)
		var brad: float = 5.0 + sin(time_alive * 3.4 + float(i) * 1.7) * 2.0
		c.draw_circle(Vector2(fx * W(), by), brad, Color(1.0, 0.62, 0.20, 0.8))

func _draw_paddle(c: Control) -> void:
	var py: float = _paddle_y()
	var rect := Rect2(paddle_x - paddle_w / 2.0, py, paddle_w, 30)
	rrect(c, rect, 15, Color(0.36, 0.30, 0.34), Color(0.85, 0.80, 0.78), 2)
	if heat > 3.0:
		# the slab glows as it heats — and visibly shrinks
		rrect(c, rect, 15, Color(1.0, 0.42, 0.14, heat / 100.0 * 0.78))
		c.draw_polyline(PackedVector2Array([
			rect.position + Vector2(12, 22), rect.position + Vector2(paddle_w * 0.4, 9),
			rect.position + Vector2(paddle_w * 0.65, 22),
			rect.position + Vector2(paddle_w - 12, 10)]),
			Color(1.0, 0.85, 0.35, heat / 100.0), 3.5, true)
	rrect(c, Rect2(rect.position + Vector2(8, 4), Vector2(paddle_w - 16, 9)), 5, Color(1, 1, 1, 0.38))
	for sx in [16.0, paddle_w - 16.0]:
		c.draw_circle(rect.position + Vector2(sx, 15), 4.5, Color(0.88, 0.86, 0.84))

# ---------------------------------------------------------------- bot
func selftest_step(_i: int) -> void:
	var target_x: float = paddle_x
	var chosen: Dictionary = {}
	for b in balls:
		var v: Vector2 = b["v"]
		if v.y > 0.0 and (chosen.is_empty() or (b["p"] as Vector2).y > (chosen["p"] as Vector2).y):
			chosen = b
	if chosen.is_empty() and falling.size() > 0:
		target_x = (falling[0]["p"] as Vector2).x
	elif not chosen.is_empty():
		var bp: Vector2 = chosen["p"]
		# offset for angle variety, easing off as the ball nears the paddle
		var near: float = clampf((_paddle_y() - bp.y) / 320.0, 0.2, 1.0)
		target_x = bp.x + sin(time_alive * 2.6) * 36.0 * near
	elif balls.size() > 0:
		target_x = (balls[0]["p"] as Vector2).x
	drag(Vector2(target_x, _paddle_y()), Vector2.ZERO)

# Menu motif (extracted verbatim from core draw_menu_art, "volcano" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	c.draw_polygon(PackedVector2Array([center + Vector2(-102, 92), center + Vector2(-34, -48),
		center + Vector2(34, -48), center + Vector2(102, 92)]), PackedColorArray([Color(0.36, 0.26, 0.31)]))
	c.draw_polygon(PackedVector2Array([center + Vector2(-34, -48), center + Vector2(34, -48),
		center + Vector2(18, -24), center + Vector2(-18, -24)]), PackedColorArray([Color(1, 0.43, 0.16)]))
	for dx in [-15.0, 2.0, 19.0]:
		c.draw_line(center + Vector2(dx, -30), center + Vector2(dx - 8, 84), Color(1, 0.55, 0.16), 10.0, true)
		c.draw_line(center + Vector2(dx, -30), center + Vector2(dx - 8, 84), Color(1, 0.84, 0.35), 4.0, true)
	var bob2 := sin(time_alive * 5.0) * 5.0
	c.draw_circle(center + Vector2(0, -82 + bob2), 30, Color(1, 0.67, 0.24))
	c.draw_circle(center + Vector2(-38, -64 - bob2), 19, Color(1, 0.47, 0.2))
	c.draw_circle(center + Vector2(40, -68 + bob2), 21, Color(1, 0.78, 0.35))
	rrect(c, Rect2(center + Vector2(-62, 98), Vector2(124, 20)), 10, accent2(), Color.WHITE, 2)
	c.draw_circle(center + Vector2(66, 66), 14, Color.WHITE)
