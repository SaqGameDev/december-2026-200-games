# Starlane Dodger — endless lane dodger: weave through asteroids, grab energy
# cores, near-misses pay bonus, shields save you once. Speed never stops rising.
extends "res://scripts/core.gd"

var ship := Vector2.ZERO
var ship_target := Vector2.ZERO
var rocks: Array = []       # {p, r, v, rot, vr, seed}
var cores: Array = []       # {p, v, kind} kind: energy|shield|magnet
var stars_bg: Array = []
var speed: float = 420.0
var distance: float = 0.0
var spawn_t: float = 0.0
var core_t: float = 2.0
var shield: bool = false
var magnet_t: float = 0.0
var invuln_t: float = 0.0
var near_misses: int = 0
var cores_got: int = 0
var dragging: bool = false
var trail: Array = []

func game_config() -> Dictionary:
	return {
		"title": "Starlane Dodger",
		"subtitle": "Weave the asteroid lane. Chase the cores.",
		"howto": "Drag to steer. Your ship flies just\nabove your finger.\n\nDodge asteroids. Skimming past\none earns a near-miss bonus.\n\nGold star: points. Blue ring: shield\nfor one crash. Pink magnet pulls\nstars in.\n\nSpeed rises, then tops out.\nOne hit without a shield\nends the run.",
		"hint": "Drag to steer your ship",
		"motif": "rocket",
		"has_levels": false,
		"bg_top": Color(0.03, 0.04, 0.16), "bg_bot": Color(0.10, 0.06, 0.30),
		"accent": Color(1.0, 0.72, 0.30), "accent2": Color(0.40, 0.90, 1.0),
		"panel": Color(0.08, 0.10, 0.32, 0.94),
	}

func reset_game() -> void:
	ship = Vector2(W() / 2.0, H() - 300.0)
	ship_target = ship
	rocks.clear()
	cores.clear()
	trail.clear()
	speed = 340.0
	distance = 0.0
	spawn_t = 0.4
	core_t = 1.6
	shield = false
	magnet_t = 0.0
	invuln_t = 0.0
	near_misses = 0
	cores_got = 0
	stars_bg.clear()
	for i in 90:
		stars_bg.append({"p": Vector2(rng.randf() * W(), rng.randf() * H()),
			"s": rng.randf_range(0.25, 1.0)})

func press(pos: Vector2) -> void:
	dragging = true
	ship_target = pos + Vector2(0, -70)
func drag(pos: Vector2, _rel: Vector2) -> void:
	if dragging:
		ship_target = pos + Vector2(0, -70)
func release(_pos: Vector2) -> void:
	dragging = false

func tick_game(delta: float) -> void:
	distance += speed * delta / 90.0
	speed = minf(340.0 + distance * 1.7, 920.0)
	invuln_t = maxf(0.0, invuln_t - delta)
	magnet_t = maxf(0.0, magnet_t - delta)
	# ship follows finger with smoothing; slight banking
	ship = ship.lerp(Vector2(clampf(ship_target.x, 46, W() - 46),
		clampf(ship_target.y, 180, H() - 130)), minf(1.0, delta * 11.0))
	trail.push_front(ship + Vector2(0, 44))
	if trail.size() > 16:
		trail.pop_back()
	for s in stars_bg:
		var p: Vector2 = s["p"]
		p.y += speed * float(s["s"]) * delta
		if p.y > H() + 6:
			p = Vector2(rng.randf() * W(), -6)
		s["p"] = p
	# spawn rocks
	spawn_t -= delta
	if spawn_t <= 0.0:
		spawn_t = clampf(760.0 / speed, 0.55, 1.5) * rng.randf_range(0.75, 1.2)
		# Pass 15: full-width spawns, some aimed near the ship, so parking
		# in a corner no longer out-survives active play.
		var rock_x := rng.randf_range(36, W() - 36)
		if rng.randf() < 0.30:
			rock_x = clampf(ship.x + rng.randf_range(-170.0, 170.0), 36.0, W() - 36.0)
		rocks.append({"p": Vector2(rock_x, -70.0),
			"r": rng.randf_range(30.0, 62.0), "vx": rng.randf_range(-55.0, 55.0),
			"rot": rng.randf() * TAU, "vr": rng.randf_range(-1.4, 1.4),
			"seed": rng.randf() * 100.0, "passed": false})
	core_t -= delta
	if core_t <= 0.0:
		core_t = rng.randf_range(1.5, 2.8)
		var roll := rng.randf()
		var kind := "energy"
		if roll > 0.90:
			kind = "shield"
		elif roll > 0.80:
			kind = "magnet"
		cores.append({"p": Vector2(rng.randf_range(60, W() - 60), -50.0), "kind": kind})
	# move rocks + collide
	var i := rocks.size() - 1
	while i >= 0:
		var r: Dictionary = rocks[i]
		var p: Vector2 = r["p"]
		p.y += speed * delta
		p.x += float(r["vx"]) * delta
		r["rot"] = float(r["rot"]) + float(r["vr"]) * delta
		r["p"] = p
		var d := p.distance_to(ship)
		var rr := float(r["r"])
		if d < rr + 24.0 and invuln_t <= 0.0:
			if shield:
				shield = false
				invuln_t = 1.6
				burst(p, accent2(), 34, 380.0)
				popup(ship + Vector2(0, -80), "SHIELD SAVED YOU!", accent2())
				sfx("levelup", 0.9)
				do_shake(11.0)
				buzz(70)
				rocks.remove_at(i)
				i -= 1
				continue
			burst(ship, Color(1, 0.55, 0.35), 46, 440.0)
			do_shake(14.0)
			game_over(false, "Crashed after %dm. Cores: %d, near misses: %d." % [int(distance), cores_got, near_misses])
			return
		if not r["passed"] and p.y > ship.y + rr:
			r["passed"] = true  # Pass 15: no passive pass score (corner-park farm)
			if absf(p.x - ship.x) < rr + 86.0:
				near_misses += 1
				add_score(50, ship + Vector2(0, -74), accent())
				popup(ship + Vector2(0, -116), "NEAR MISS!", accent())
				sfx("collect", 1.35)
		if p.y > H() + 90:
			rocks.remove_at(i)
		i -= 1
	# cores
	i = cores.size() - 1
	while i >= 0:
		var cdict: Dictionary = cores[i]
		var p: Vector2 = cdict["p"]
		p.y += speed * 0.92 * delta
		if magnet_t > 0.0 and p.distance_to(ship) < 300.0:
			p = p.lerp(ship, minf(1.0, delta * 6.5))
		cdict["p"] = p
		if p.distance_to(ship) < 58.0:
			var kind := str(cdict["kind"])
			cores_got += 1
			match kind:
				"energy":
					add_score(100, p, accent())
					sfx("collect", 1.0 + cores_got * 0.015)
				"shield":
					shield = true
					popup(p, "◆ SHIELD!", accent2())
					add_score(50, p, accent2())
					sfx("success")
				"magnet":
					magnet_t = 7.0
					popup(p, "∩ MAGNET!", Color(1, 0.6, 0.8))
					add_score(50, p, Color(1, 0.6, 0.8))
					sfx("success", 1.15)
			burst(p, accent(), 14, 240.0)
			cores.remove_at(i)
		elif p.y > H() + 60:
			cores.remove_at(i)
		i -= 1

func hud_text() -> String:
	return "%dm%s" % [int(distance), "  Shield" if shield else ""]

func draw_game(c: Control) -> void:
	for s in stars_bg:
		var p: Vector2 = s["p"]
		var sc := float(s["s"])
		c.draw_line(p, p + Vector2(0, 10.0 + sc * 26.0 * speed / 700.0),
			Color(1, 1, 1, 0.25 + sc * 0.6), 1.0 + sc * 2.2, true)
	# trail
	for i in trail.size():
		var t := float(i) / 16.0
		c.draw_circle(trail[i], 20.0 * (1.0 - t), Color(1.0, 0.62, 0.30, 0.30 * (1.0 - t)))
	# cores
	for cdict in cores:
		var p: Vector2 = cdict["p"]
		var pulse := 1.0 + sin(time_alive * 6.0 + p.x) * 0.14
		match str(cdict["kind"]):
			"energy":
				c.draw_circle(p, 30.0 * pulse, Color(1.0, 0.78, 0.30, 0.30))
				c.draw_polygon(star_points(p, 24.0 * pulse, 11.0 * pulse), PackedColorArray([accent()]))
			"shield":
				c.draw_circle(p, 30.0 * pulse, Color(0.40, 0.90, 1.0, 0.32))
				c.draw_arc(p, 22.0 * pulse, 0, TAU, 30, accent2(), 6.0, true)
				c.draw_circle(p, 9.0, accent2())
			"magnet":
				c.draw_circle(p, 30.0 * pulse, Color(1.0, 0.55, 0.80, 0.32))
				c.draw_arc(p, 20.0 * pulse, PI, TAU, 24, Color(1.0, 0.45, 0.70), 11.0, true)
				c.draw_rect(Rect2(p + Vector2(-26, -4), Vector2(12, 20)), Color(1, 1, 1, 0.9))
				c.draw_rect(Rect2(p + Vector2(14, -4), Vector2(12, 20)), Color(1, 1, 1, 0.9))
	# rocks
	for r in rocks:
		var p: Vector2 = r["p"]
		var rr := float(r["r"])
		var pts := PackedVector2Array()
		for k in 9:
			var a := float(r["rot"]) + float(k) / 9.0 * TAU
			var wob := 0.82 + 0.30 * absf(sin(float(r["seed"]) + k * 2.7))
			pts.append(p + Vector2(cos(a), sin(a)) * rr * wob)
		c.draw_polygon(pts, PackedColorArray([Color(0.48, 0.42, 0.50)]))
		var outline := PackedVector2Array(pts)
		outline.append(pts[0])
		c.draw_polyline(outline, Color(0.72, 0.66, 0.76), 3.0, true)
		c.draw_circle(p + Vector2(-rr * 0.28, -rr * 0.20), rr * 0.20, Color(0.34, 0.30, 0.38))
		c.draw_circle(p + Vector2(rr * 0.24, rr * 0.30), rr * 0.15, Color(0.34, 0.30, 0.38))
	# ship
	var bank := clampf((ship_target.x - ship.x) * 0.0016, -0.38, 0.38)
	var blink := invuln_t > 0.0 and int(time_alive * 14.0) % 2 == 0
	if not blink:
		var pts := PackedVector2Array()
		for q in [Vector2(0, -52), Vector2(16, -8), Vector2(46, 34), Vector2(18, 26),
				Vector2(10, 44), Vector2(-10, 44), Vector2(-18, 26), Vector2(-46, 34), Vector2(-16, -8)]:
			pts.append(ship + q.rotated(bank))
		c.draw_polygon(pts, PackedColorArray([Color(0.92, 0.96, 1.0)]))
		var wing := PackedVector2Array()
		for q in [Vector2(-46, 34), Vector2(-16, -8), Vector2(-14, 26), Vector2(-30, 34)]:
			wing.append(ship + q.rotated(bank))
		c.draw_polygon(wing, PackedColorArray([accent()]))
		var wing2 := PackedVector2Array()
		for q in [Vector2(46, 34), Vector2(16, -8), Vector2(14, 26), Vector2(30, 34)]:
			wing2.append(ship + q.rotated(bank))
		c.draw_polygon(wing2, PackedColorArray([accent()]))
		c.draw_circle(ship + Vector2(0, -14).rotated(bank), 13.0, accent2())
		c.draw_circle(ship + Vector2(-4, -18).rotated(bank), 5.0, Color(1, 1, 1, 0.8))
		# flame
		var fl := 30.0 + sin(time_alive * 34.0) * 9.0
		c.draw_polygon(PackedVector2Array([ship + Vector2(-11, 44).rotated(bank),
			ship + Vector2(11, 44).rotated(bank), ship + Vector2(0, 44 + fl).rotated(bank)]),
			PackedColorArray([Color(1.0, 0.62, 0.25, 0.9)]))
	if shield:
		c.draw_arc(ship, 66.0 + sin(time_alive * 4.0) * 4.0, 0, TAU, 40, Color(0.40, 0.90, 1.0, 0.75), 4.0, true)
	if magnet_t > 0.0:
		c.draw_arc(ship, 120.0, 0, TAU, 40, Color(1.0, 0.55, 0.80, 0.30), 3.0, true)

func selftest_step(_i: int) -> void:
	# dodge: pick x lane with most clearance ahead, chase cores when safe
	var best_x := ship.x
	var best_clear := -1.0
	for cand in [90.0, 200.0, 310.0, 420.0, 530.0, 640.0]:
		var clear := 1e9
		for r in rocks:
			var p: Vector2 = r["p"]
			if p.y < ship.y and p.y > ship.y - 560.0:
				clear = minf(clear, absf(p.x - cand) - float(r["r"]))
		if clear > best_clear:
			best_clear = clear
			best_x = cand
	press(Vector2(best_x, ship.y + 70.0))

# Menu motif (extracted verbatim from core draw_menu_art, "rocket" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	var pts2 := PackedVector2Array([center + Vector2(0, -88), center + Vector2(34, 30),
		center + Vector2(12, 18), center + Vector2(-12, 18), center + Vector2(-34, 30)])
	c.draw_polygon(pts2, PackedColorArray([Color(0.93, 0.96, 1)]))
	c.draw_polygon(PackedVector2Array([center + Vector2(-34, 30), center + Vector2(-62, 66),
		center + Vector2(-12, 48)]), PackedColorArray([accent()]))
	c.draw_polygon(PackedVector2Array([center + Vector2(34, 30), center + Vector2(62, 66),
		center + Vector2(12, 48)]), PackedColorArray([accent()]))
	c.draw_circle(center + Vector2(0, -30), 16, accent2())
	c.draw_polygon(PackedVector2Array([center + Vector2(-13, 34), center + Vector2(13, 34),
		center + Vector2(0, 92 + sin(time_alive * 16.0) * 8.0)]),
		PackedColorArray([Color(1, 0.66, 0.28)]))
