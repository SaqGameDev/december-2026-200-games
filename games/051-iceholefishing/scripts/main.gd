# Ice Hole Fishing — jig through drilled holes on a frozen lake.
# The line freezes a little more every second it sits in the water, so you
# must keep jigging: a steady rhythm also draws fish shadows in under the
# ice. Jig too fast and you spook them; stop jigging and the hole skins
# over solid, costing bait to crack free. Hook on the bobber dip, then
# tap fast to wind the fish up through the hole before it shakes loose.
extends "res://scripts/core.gd"

const PH_FISH := 0    # line in a hole, jigging / waiting for a bite
const PH_MOVE := 1    # walking the rod to another hole
const PH_BITE := 2    # bobber dipped — tap NOW to hook
const PH_REEL := 3    # hooked: tap repeatedly to wind it up
const PH_FROZEN := 4  # line frozen solid: tap to crack the ice free
const PH_CATCH := 5   # fish flopping on the ice, brief celebration

var phase: int = PH_FISH
var phase_t: float = 0.0
var holes: Array[Vector2] = [Vector2(172, 612), Vector2(548, 612), Vector2(360, 884)]
var active_hole: int = 2
var move_from: int = 2
var move_to: int = 2
var freeze: float = 0.0          # 0 open water .. 1 frozen solid
var crack_taps: int = 0
var jig_anim: float = 0.0        # rod lift animation after a jig
var since_jig: float = 9.0       # seconds since last jig (rhythm judging)
var fishes: Array = []           # {p, vel, tier, kg, interest, seed, name, col}
var hooked: Dictionary = {}
var bite_window: float = 0.0
var reel_prog: float = 0.0
var reel_time: float = 0.0
var bait: int = 9
var time_left: float = 80.0
var target_kg: float = 5.5
var caught_kg: float = 0.0
var caught_count: int = 0
var streak: int = 0
var msg: String = ""
var msg_t: float = 0.0
var snow: Array = []             # {p, v, r}

func game_config() -> Dictionary:
	return {
		"title": "Ice Hole Fishing",
		"subtitle": "Keep jigging — or the line freezes.",
		"howto": "Three holes are drilled in the frozen lake. TAP a hole to drop your line there, then TAP it again and again to jig.\n\nYour line freezes a little more every second it sits still — the FREEZE meter over the hole shows the ice skinning over. Jigging cracks it back and draws fish shadows in under the ice. A steady rhythm (about one jig a second) works best: jigging frantically spooks the fish.\n\nWhen the bobber dips and the ! flashes, TAP fast to hook, then keep tapping to wind the fish up through the hole. If the line freezes solid, tap to crack it free — but it costs you a bait.\n\nReach the catch-weight target before the timer or your bait runs out.",
		"hint": "Tap the hole to jig — don't let it freeze!",
		"motif": "icehole",
		"has_levels": true,
		"bg_top": Color(0.18, 0.35, 0.55), "bg_bot": Color(0.09, 0.16, 0.25),
		"accent": Color(1.0, 0.70, 0.28), "accent2": Color(0.50, 0.89, 1.0),
		"panel": Color(0.08, 0.18, 0.30, 0.94),
	}

func _freeze_rate() -> float:
	return 0.085 + float(mini(level - 1, 11)) * 0.012  # cap freeze rate at L12: past it a 1-jig/s rhythm could not hold the ice off (Pass 10)

func reset_game() -> void:
	phase = PH_FISH
	phase_t = 0.0
	active_hole = 2
	move_from = 2
	move_to = 2
	freeze = 0.12
	crack_taps = 0
	jig_anim = 0.0
	since_jig = 9.0
	fishes.clear()
	hooked.clear()
	bait = 9
	time_left = 80.0
	target_kg = 4.5 + float(mini(level, 8)) * 1.0  # cap 12.5kg: 9 bait, heaviest fish 3.6kg; 29.5kg at L25 was 92% of the 32.4kg absolute max (Pass 10)
	caught_kg = 0.0
	caught_count = 0
	streak = 0
	msg = "Tap your hole to jig — steady rhythm!"
	msg_t = 2.4
	# fish shadows under the ice; one curious perch starts near your hole
	_spawn_fish(0, holes[2] + Vector2(-150, 40), 0.45)
	_spawn_fish(1, Vector2(150, 470), 0.0)
	_spawn_fish(0, Vector2(580, 760), 0.0)
	_spawn_fish(2, Vector2(360, 1040), 0.0)
	_spawn_fish(1, Vector2(620, 440), 0.0)
	snow.clear()
	for i in 46:
		snow.append({"p": Vector2(rng.randf_range(0, 720), rng.randf_range(0, 1280)),
			"v": rng.randf_range(26.0, 64.0), "r": rng.randf_range(2.0, 4.6)})

func _species(tier: int) -> Dictionary:
	if tier == 0:
		var n0: Array[String] = ["Perch", "Bluegill", "Roach"]
		return {"name": n0[rng.randi_range(0, 2)], "kg": rng.randf_range(0.5, 1.1),
			"col": Color(0.45, 0.72, 0.42)}
	if tier == 1:
		var n1: Array[String] = ["Walleye", "Rainbow Trout", "Crappie"]
		return {"name": n1[rng.randi_range(0, 2)], "kg": rng.randf_range(1.3, 2.2),
			"col": Color(0.55, 0.68, 0.55)}
	var n2: Array[String] = ["Northern Pike", "Lake Trout", "Burbot"]
	return {"name": n2[rng.randi_range(0, 2)], "kg": rng.randf_range(2.4, 3.6),
		"col": Color(0.42, 0.60, 0.72)}

func _spawn_fish(tier: int, pos: Vector2, interest: float) -> void:
	var sp := _species(tier)
	var ang := rng.randf() * TAU
	fishes.append({"p": pos, "vel": Vector2(cos(ang), sin(ang) * 0.45),
		"tier": tier, "kg": float(sp["kg"]), "name": str(sp["name"]),
		"col": sp["col"], "interest": interest, "seed": rng.randf() * TAU,
		"spook": 0.0})

func _hole_at(pos: Vector2) -> int:
	var best := -1
	var best_d := 150.0
	for i in holes.size():
		var d := pos.distance_to(holes[i])
		if d < best_d:
			best_d = d
			best = i
	return best

func press(pos: Vector2) -> void:
	match phase:
		PH_FISH:
			var h := _hole_at(pos)
			if h < 0:
				return
			if h != active_hole:
				move_from = active_hole
				move_to = h
				phase = PH_MOVE
				phase_t = 0.0
				sfx("tap", 0.9)
			else:
				_jig()
		PH_BITE:
			if _hole_at(pos) == active_hole:
				_hook()
		PH_REEL:
			if _hole_at(pos) == active_hole:
				reel_prog += 0.085
				jig_anim = 1.0
				sfx("tap", 1.25)
				if reel_prog >= 1.0:
					_land_fish()
		PH_FROZEN:
			if _hole_at(pos) == active_hole:
				crack_taps += 1
				freeze = maxf(0.0, freeze - 0.34)
				burst(holes[active_hole], Color(0.85, 0.95, 1.0), 14, 220.0)
				sfx("hit", 0.8 + float(crack_taps) * 0.18)
				buzz(35)
				if freeze <= 0.02:
					freeze = 0.18
					phase = PH_FISH
					phase_t = 0.0
					msg = "Cracked free! That cost a bait — keep jigging!"
					msg_t = 2.0
					_spend_bait()
		_:
			pass

func _jig() -> void:
	jig_anim = 1.0
	freeze = maxf(0.0, freeze - 0.30)
	sfx("pop", 1.15)
	buzz(14)
	# rhythm judging: steady ~0.55–1.5 s between jigs attracts,
	# frantic jigging spooks anything close
	var quality := 0.0
	if since_jig >= 0.55 and since_jig <= 1.6:
		quality = 1.0
	elif since_jig > 1.6:
		quality = 0.55
	else:
		quality = -0.7
	since_jig = 0.0
	var hp := holes[active_hole]
	burst(hp, Color(0.80, 0.93, 1.0), 8, 150.0)
	for i in fishes.size():
		var f: Dictionary = fishes[i]
		var fp: Vector2 = f["p"]
		var d := fp.distance_to(hp)
		if d < 320.0:
			var gain := quality * 0.34 * (1.0 - d / 420.0)
			f["interest"] = clampf(float(f["interest"]) + gain, 0.0, 1.2)
			if quality < 0.0 and d < 170.0:
				f["spook"] = 1.4
	if quality < 0.0:
		msg = "Too frantic — you'll spook them!"
		msg_t = 1.1

func _start_bite(f: Dictionary) -> void:
	hooked = f
	fishes.erase(f)
	phase = PH_BITE
	phase_t = 0.0
	bite_window = maxf(0.62, 1.0 - float(level - 1) * 0.05)
	sfx("hit", 1.3)
	buzz(50)
	burst(holes[active_hole], Color(0.85, 0.96, 1.0), 16, 210.0)

func _hook() -> void:
	phase = PH_REEL
	phase_t = 0.0
	reel_prog = 0.12
	reel_time = 5.2
	streak += 1
	msg = "Hooked a %s — TAP TAP TAP to wind it up!" % str(hooked["name"])
	msg_t = 1.8
	sfx("success", 1.1)
	buzz(45)

func _land_fish() -> void:
	phase = PH_CATCH
	phase_t = 0.0
	var kg := float(hooked["kg"])
	var tier := int(hooked["tier"])
	caught_kg += kg
	caught_count += 1
	var pts := int(round(kg * 30.0)) + tier * 15 + mini(streak, 6) * 5
	add_score(pts, holes[active_hole] + Vector2(0, 118), Color(1.0, 0.88, 0.42))
	msg = "★ %s — %.1f kg! Bucket: %d" % [str(hooked["name"]), kg, caught_count]
	msg_t = 2.2
	burst(holes[active_hole] + Vector2(0, -30), Color(0.90, 0.97, 1.0), 26, 300.0)
	burst(holes[active_hole] + Vector2(0, -30), accent(), 14, 230.0)
	sfx("success", 1.05)
	sfx("collect", 1.15)
	buzz(45)
	_spend_bait()
	# a fresh shadow drifts in to replace it
	var roll := rng.randf()
	var tier2 := 0 if roll < 0.45 else (1 if roll < 0.82 else 2)
	_spawn_fish(tier2, Vector2(rng.randf_range(70, 650), rng.randf_range(430, 1060)), 0.0)

func _escape(text: String) -> void:
	phase = PH_FISH
	phase_t = 0.0
	streak = 0
	msg = text
	msg_t = 2.0
	sfx("fail", 0.95)
	do_shake(4.0)
	buzz(55)
	_spend_bait()
	# the fish that got away sulks off, interest reset
	if not hooked.is_empty():
		hooked["interest"] = 0.0
		hooked["spook"] = 2.0
		fishes.append(hooked)
		hooked = {}

func _spend_bait() -> void:
	bait -= 1

func _check_end() -> bool:
	if caught_kg >= target_kg:
		game_over(true, "Level %d complete: %.1f kg caught, %d fish, %d bait to spare." % [level, caught_kg, caught_count, maxi(bait, 0)])
		return true
	if bait <= 0:
		game_over(false, "Out of bait at %.1f kg — the level needed %.1f kg." % [caught_kg, target_kg])
		return true
	if time_left <= 0.0:
		game_over(false, "Darkness fell at %.1f kg — the level needed %.1f kg." % [caught_kg, target_kg])
		return true
	return false

func tick_game(delta: float) -> void:
	msg_t = maxf(0.0, msg_t - delta)
	phase_t += delta
	since_jig += delta
	jig_anim = maxf(0.0, jig_anim - delta * 3.2)
	time_left -= delta
	# falling snow
	for i in snow.size():
		var s: Dictionary = snow[i]
		var p: Vector2 = s["p"]
		p.y += float(s["v"]) * delta
		p.x += sin(time_alive * 1.4 + float(i)) * 16.0 * delta
		if p.y > 1290.0:
			p.y = -10.0
			p.x = rng.randf_range(0, 720)
		s["p"] = p
	# fish shadows wander under the ice, drift toward an interesting jig
	var hp := holes[active_hole]
	for i in fishes.size():
		var f: Dictionary = fishes[i]
		var fp: Vector2 = f["p"]
		var vel: Vector2 = f["vel"]
		var interest := float(f["interest"])
		var spook := maxf(0.0, float(f["spook"]) - delta)
		f["spook"] = spook
		interest = maxf(0.0, interest - delta * 0.045)
		f["interest"] = interest
		var speed := (34.0 + float(int(f["tier"])) * 9.0) * (1.0 + float(mini(level - 1, 10)) * 0.06)  # cap fish speed growth at L11 (Pass 10)
		if spook > 0.0:
			var away := (fp - hp).normalized()
			vel = vel.lerp(away, delta * 2.4)
			speed *= 2.1
		elif interest > 0.25 and phase == PH_FISH:
			var toward := (hp - fp).normalized()
			vel = vel.lerp(toward, delta * (0.7 + interest * 1.1))
			speed *= 0.75 + interest * 0.8
		else:
			var wob := sin(time_alive * 0.7 + float(f["seed"])) * 0.55
			vel = vel.rotated(wob * delta).normalized()
		fp += vel * speed * delta
		# keep shadows on the lake, bouncing off the edges
		if fp.x < 56.0 or fp.x > 664.0:
			vel.x = -vel.x
			fp.x = clampf(fp.x, 56.0, 664.0)
		if fp.y < 420.0 or fp.y > 1080.0:
			vel.y = -vel.y
			fp.y = clampf(fp.y, 420.0, 1080.0)
		f["p"] = fp
		f["vel"] = vel.normalized()
	match phase:
		PH_MOVE:
			if phase_t >= 0.45:
				active_hole = move_to
				phase = PH_FISH
				phase_t = 0.0
				since_jig = 9.0
				sfx("pop", 0.85)
				burst(holes[active_hole], Color(0.85, 0.95, 1.0), 10, 160.0)
		PH_FISH:
			freeze += _freeze_rate() * delta
			if freeze >= 1.0:
				freeze = 1.0
				crack_taps = 0
				phase = PH_FROZEN
				phase_t = 0.0
				streak = 0
				msg = "❄ FROZEN SOLID! Tap the hole to crack free!"
				msg_t = 2.4
				sfx("fail", 0.75)
				do_shake(6.0)
				buzz(80)
				return
			# an interested fish right at the hole takes the jig
			for i in fishes.size():
				var f2: Dictionary = fishes[i]
				var fp2: Vector2 = f2["p"]
				if float(f2["interest"]) >= 0.95 and fp2.distance_to(hp) < 118.0:
					_start_bite(f2)
					break
		PH_BITE:
			freeze = maxf(0.0, freeze - delta * 0.2)
			if phase_t >= bite_window:
				_escape("It spat the jig out — tap the moment it dips!")
				if _check_end():
					return
		PH_REEL:
			reel_time -= delta
			var drag_back := 0.13 + float(int(hooked["tier"])) * 0.045 + float(mini(level - 1, 8)) * 0.008  # cap reel drag at L9: past it landing beat the 5.2s reel clock only above ~6 taps/s (Pass 10)
			reel_prog = maxf(0.0, reel_prog - drag_back * delta)
			if reel_time <= 0.0:
				_escape("It shook the hook under the ice…")
				if _check_end():
					return
		PH_CATCH:
			if phase_t >= 1.0:
				hooked = {}
				if _check_end():
					return
				phase = PH_FISH
				phase_t = 0.0
		PH_FROZEN:
			if phase_t >= 6.0:
				# the cold wins: line snaps, bait and jig lost
				freeze = 0.25
				phase = PH_FISH
				phase_t = 0.0
				msg = "The line snapped in the ice! Bait lost."
				msg_t = 2.0
				sfx("fail", 0.7)
				_spend_bait()
				if _check_end():
					return
	if phase != PH_CATCH:
		_check_end()

func hud_text() -> String:
	return "L%d  %ds  Bait %d" % [level, int(ceil(maxf(time_left, 0.0))), maxi(bait, 0)]

# ---------------------------------------------------------------- drawing
func _ellipse_pts(center: Vector2, rx: float, ry: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in 41:
		var a := float(i) / 40.0 * TAU
		pts.append(center + Vector2(cos(a) * rx, sin(a) * ry))
	return pts

func _draw_shadow(c: Control, p: Vector2, size: float, flip: float, wiggle: float, interest: float) -> void:
	var colr := Color(0.10, 0.24, 0.38, 0.52)
	var body := PackedVector2Array()
	for i in 25:
		var a := float(i) / 24.0 * TAU
		body.append(p + Vector2(cos(a) * size * flip,
			sin(a) * size * 0.40 + sin(a * 2.0 + wiggle) * size * 0.05))
	c.draw_polygon(body, PackedColorArray([colr]))
	var tail := p + Vector2(-size * 0.9 * flip, 0)
	var wag := sin(wiggle * 2.4) * size * 0.24
	c.draw_polygon(PackedVector2Array([tail,
		tail + Vector2(-size * 0.55 * flip, -size * 0.46 + wag),
		tail + Vector2(-size * 0.55 * flip, size * 0.46 + wag)]),
		PackedColorArray([colr]))
	if interest > 0.3:
		# rising bubbles betray an interested fish
		for k in 3:
			var bt := fmod(time_alive * 0.9 + float(k) * 0.33, 1.0)
			c.draw_arc(p + Vector2(size * 0.7 * flip, -bt * 44.0), 4.0 + bt * 5.0,
				0, TAU, 14, Color(1, 1, 1, 0.55 * (1.0 - bt)), 2.5, true)

func _draw_fish_full(c: Control, p: Vector2, size: float, colr: Color, flip: float, wiggle: float) -> void:
	var body := PackedVector2Array()
	for i in 25:
		var a := float(i) / 24.0 * TAU
		body.append(p + Vector2(cos(a) * size * flip,
			sin(a) * size * 0.42 + sin(a * 2.0 + wiggle) * size * 0.05))
	c.draw_polygon(body, PackedColorArray([colr]))
	var tail := p + Vector2(-size * 0.92 * flip, 0)
	var wag := sin(wiggle * 2.6) * size * 0.26
	c.draw_polygon(PackedVector2Array([tail,
		tail + Vector2(-size * 0.58 * flip, -size * 0.50 + wag),
		tail + Vector2(-size * 0.58 * flip, size * 0.50 + wag)]),
		PackedColorArray([colr.darkened(0.18)]))
	c.draw_polygon(PackedVector2Array([p + Vector2(-size * 0.1 * flip, -size * 0.36),
		p + Vector2(size * 0.26 * flip, -size * 0.74), p + Vector2(size * 0.42 * flip, -size * 0.30)]),
		PackedColorArray([colr.darkened(0.12)]))
	c.draw_circle(p + Vector2(size * 0.60 * flip, -size * 0.10), size * 0.11, Color.WHITE)
	c.draw_circle(p + Vector2(size * 0.63 * flip, -size * 0.10), size * 0.055, Color(0.08, 0.12, 0.18))

func _rod_tip(hp: Vector2) -> Vector2:
	var lift := jig_anim * 26.0
	var bend := 0.0
	if phase == PH_REEL:
		bend = 20.0 + sin(time_alive * 13.0) * 7.0
	elif phase == PH_BITE:
		bend = 14.0
	return hp + Vector2(-118.0 + bend, -128.0 - lift)

func draw_game(c: Control) -> void:
	var w := W()
	var h := H()
	# dawn sky, low sun, snowy hills and pine shore
	c.draw_circle(Vector2(w * 0.80, 268.0), 44.0, Color(1.0, 0.82, 0.55, 0.95))
	c.draw_circle(Vector2(w * 0.80, 268.0), 74.0, Color(1.0, 0.82, 0.55, 0.25))
	for i in 3:
		var hx := -80.0 + float(i) * 320.0
		c.draw_polygon(PackedVector2Array([Vector2(hx, 392), Vector2(hx + 200, 258 + float(i % 2) * 36),
			Vector2(hx + 400, 392)]), PackedColorArray([Color(0.42, 0.55, 0.72)]))
		c.draw_polygon(PackedVector2Array([Vector2(hx + 158, 300 + float(i % 2) * 36),
			Vector2(hx + 200, 258 + float(i % 2) * 36), Vector2(hx + 242, 300 + float(i % 2) * 36),
			Vector2(hx + 214, 292 + float(i % 2) * 36), Vector2(hx + 192, 306 + float(i % 2) * 36)]),
			PackedColorArray([Color(0.95, 0.98, 1.0)]))
	for i in 18:
		var tx := 14.0 + float(i) * (w - 28.0) / 17.0
		var th := 52.0 + fmod(float(i) * 31.0, 38.0)
		c.draw_polygon(PackedVector2Array([Vector2(tx - 19, 400), Vector2(tx, 400 - th),
			Vector2(tx + 19, 400)]), PackedColorArray([Color(0.14, 0.34, 0.32)]))
		c.draw_polygon(PackedVector2Array([Vector2(tx - 12, 400 - th * 0.55), Vector2(tx, 400 - th),
			Vector2(tx + 12, 400 - th * 0.55)]), PackedColorArray([Color(0.90, 0.96, 1.0, 0.85)]))
	# the frozen lake
	c.draw_rect(Rect2(0, 392, w, h - 392), Color(0.78, 0.88, 0.95))
	c.draw_rect(Rect2(0, 392, w, 26), Color(0.92, 0.97, 1.0))
	for i in 9:
		var yy := 470.0 + float(i) * 92.0
		c.draw_rect(Rect2(0, yy, w, 34), Color(0.62, 0.78, 0.90, 0.20))
	# pressure cracks and snow drifts on the ice
	var crack_seeds: Array = [[90, 500], [470, 540], [240, 760], [610, 920], [120, 1010], [430, 1120]]
	for cs in crack_seeds:
		var base := Vector2(float(cs[0]), float(cs[1]))
		var pts := PackedVector2Array()
		for k in 6:
			pts.append(base + Vector2(float(k) * 34.0 - 80.0,
				sin(float(k) * 1.9 + base.x) * 16.0 + float(k) * 5.0))
		c.draw_polyline(pts, Color(0.55, 0.72, 0.86, 0.65), 3.0, true)
	for i in 7:
		var dx := 60.0 + fmod(float(i) * 173.0, 600.0)
		var dy := 452.0 + fmod(float(i) * 211.0, 720.0)
		c.draw_polygon(_ellipse_pts(Vector2(dx, dy), 74.0, 17.0),
			PackedColorArray([Color(0.95, 0.98, 1.0, 0.75)]))
	# fish shadows gliding under the ice
	for f in fishes:
		var fp: Vector2 = f["p"]
		var vel: Vector2 = f["vel"]
		var size: float = [34.0, 48.0, 64.0][int(f["tier"])]
		_draw_shadow(c, fp, size, 1.0 if vel.x >= 0.0 else -1.0,
			time_alive * 3.4 + float(f["seed"]), float(f["interest"]))
	# the three drilled holes
	for i in holes.size():
		var hp := holes[i]
		var is_active := i == active_hole and phase != PH_MOVE
		# slushy snow rim + dark water
		c.draw_polygon(_ellipse_pts(hp + Vector2(0, 6), 118.0, 56.0),
			PackedColorArray([Color(0.93, 0.97, 1.0)]))
		c.draw_polygon(_ellipse_pts(hp, 104.0, 48.0),
			PackedColorArray([Color(0.10, 0.30, 0.46)]))
		c.draw_polygon(_ellipse_pts(hp + Vector2(-16, -8), 66.0, 28.0),
			PackedColorArray([Color(0.16, 0.42, 0.60)]))
		# ice shavings piled beside the hole
		c.draw_polygon(_ellipse_pts(hp + Vector2(112, 22), 40.0, 15.0),
			PackedColorArray([Color(0.96, 0.99, 1.0)]))
		c.draw_polygon(_ellipse_pts(hp + Vector2(-108, 26), 32.0, 12.0),
			PackedColorArray([Color(0.94, 0.97, 1.0)]))
		if is_active:
			var pulse := 1.0 + 0.035 * sin(time_alive * 4.0)
			c.draw_polyline(_ellipse_pts(hp, 116.0 * pulse, 55.0 * pulse), accent(), 5.0, true)
		else:
			c.draw_polyline(_ellipse_pts(hp, 104.0, 48.0), Color(0.65, 0.80, 0.90, 0.8), 3.5, true)
			dtext(c, "tap to move", hp + Vector2(0, 78), 25, Color(0.08, 0.26, 0.40))
	# skin of new ice creeping over the active hole as freeze rises
	var ahp := holes[active_hole]
	if phase != PH_MOVE and freeze > 0.04:
		var skin := clampf(freeze, 0.0, 1.0)
		c.draw_polygon(_ellipse_pts(ahp, 104.0 * skin, 48.0 * skin),
			PackedColorArray([Color(0.82, 0.92, 0.98, 0.35 + skin * 0.55)]))
		for k in 6:
			var a := float(k) * TAU / 6.0 + 0.4
			var edge := ahp + Vector2(cos(a) * 104.0 * skin, sin(a) * 48.0 * skin)
			c.draw_line(edge, edge + Vector2(cos(a) * 22.0, sin(a) * 12.0),
				Color(0.95, 0.99, 1.0, 0.9), 3.5, true)
	# angler on a bucket beside the active hole (slides over while moving)
	var seat := ahp + Vector2(-196, 6)
	if phase == PH_MOVE:
		var t := clampf(phase_t / 0.45, 0.0, 1.0)
		seat = (holes[move_from] + Vector2(-196, 6)).lerp(holes[move_to] + Vector2(-196, 6), t)
	seat.x = clampf(seat.x, 74.0, w - 240.0)
	var bob := sin(time_alive * 1.9) * 2.0 - jig_anim * 5.0
	# bucket seat + boots
	rrect(c, Rect2(seat.x - 34, seat.y + 34, 68, 58), 9, Color(0.85, 0.42, 0.30),
		Color(0.55, 0.24, 0.16), 3)
	rrect(c, Rect2(seat.x - 40, seat.y + 26, 80, 17), 8, Color(0.95, 0.55, 0.38),
		Color(0.55, 0.24, 0.16), 2)
	for i in mini(caught_count, 5):
		var tx2 := seat.x - 22.0 + float(i) * 12.0
		c.draw_polygon(PackedVector2Array([Vector2(tx2, seat.y + 30), Vector2(tx2 - 8, seat.y + 2),
			Vector2(tx2 + 9, seat.y + 4)]), PackedColorArray([accent2().darkened(0.15)]))
	c.draw_line(seat + Vector2(4, 40 + bob), seat + Vector2(38, 74), Color(0.22, 0.26, 0.42), 17.0, true)
	c.draw_line(seat + Vector2(38, 74), seat + Vector2(66, 92), Color(0.16, 0.14, 0.16), 14.0, true)
	c.draw_line(seat + Vector2(-8, 40 + bob), seat + Vector2(16, 80), Color(0.22, 0.26, 0.42), 17.0, true)
	c.draw_line(seat + Vector2(16, 80), seat + Vector2(44, 96), Color(0.16, 0.14, 0.16), 14.0, true)
	# parka body, hood, face, scarf
	c.draw_line(seat + Vector2(0, -58 + bob), seat + Vector2(2, 40 + bob), Color(0.88, 0.38, 0.26), 42.0, true)
	c.draw_line(seat + Vector2(0, -58 + bob), seat + Vector2(2, 40 + bob), Color(0.95, 0.48, 0.32), 30.0, true)
	c.draw_circle(seat + Vector2(4, -88 + bob), 30.0, Color(0.98, 0.80, 0.64))
	c.draw_arc(seat + Vector2(2, -92 + bob), 33.0, PI * 0.92, PI * 2.08, 22, Color(0.96, 0.94, 0.90), 15.0, true)
	c.draw_arc(seat + Vector2(2, -92 + bob), 38.0, PI * 0.95, PI * 2.05, 22, Color(0.75, 0.28, 0.20), 9.0, true)
	c.draw_circle(seat + Vector2(15, -88 + bob), 3.6, Color(0.10, 0.12, 0.16))
	c.draw_arc(seat + Vector2(13, -78 + bob), 8.0, 0.2, 1.6, 10, Color(0.10, 0.12, 0.16), 3.0, true)
	rrect(c, Rect2(seat.x - 20, seat.y - 66 + bob, 48, 17), 8, accent())
	# rod, line, bobber and jig
	var hand := seat + Vector2(40, -26 + bob)
	var tip := _rod_tip(ahp)
	if phase == PH_MOVE:
		tip = hand + Vector2(96, -84)
	c.draw_line(seat + Vector2(8, -44 + bob), hand, Color(0.88, 0.38, 0.26), 16.0, true)
	c.draw_circle(hand, 10.0, Color(0.20, 0.22, 0.30))
	var rod_pts := PackedVector2Array()
	for i in 13:
		var t2 := float(i) / 12.0
		var p := hand.lerp(tip, t2)
		p.y -= sin(t2 * PI) * 12.0
		rod_pts.append(p)
	c.draw_polyline(rod_pts, Color(0.32, 0.20, 0.12), 6.0, true)
	if phase != PH_MOVE:
		var dip := 0.0
		if phase == PH_BITE:
			dip = 13.0 + sin(time_alive * 16.0) * 4.0
		elif phase == PH_REEL:
			dip = 8.0 + sin(time_alive * 11.0) * 6.0
		var bobber := ahp + Vector2(0, -6 + dip - jig_anim * 9.0)
		c.draw_line(tip, bobber, Color(1, 1, 1, 0.9), 2.5, true)
		c.draw_circle(bobber, 11.0, Color(0.95, 0.35, 0.30))
		c.draw_arc(bobber, 11.0, PI, TAU, 16, Color.WHITE, 6.0, true)
		c.draw_line(bobber + Vector2(0, -11), bobber + Vector2(0, -24), Color(0.95, 0.35, 0.30), 4.0, true)
		# jig lure glinting below the surface
		var lure := ahp + Vector2(sin(time_alive * 2.4) * 7.0, 20.0 - jig_anim * 13.0)
		c.draw_line(bobber, lure, Color(1, 1, 1, 0.45), 2.0, true)
		c.draw_circle(lure, 6.5, accent())
		c.draw_circle(lure + Vector2(-2, -2), 2.4, Color.WHITE)
	# bite / reel / frozen callouts over the active hole
	if phase == PH_BITE:
		var pulse2 := 1.0 + 0.16 * sin(time_alive * 14.0)
		c.draw_circle(ahp + Vector2(0, -118), 34.0 * pulse2, Color(0.95, 0.35, 0.30))
		c.draw_arc(ahp + Vector2(0, -118), 34.0 * pulse2, 0, TAU, 28, Color.WHITE, 4.0, true)
		dtext(c, "!", ahp + Vector2(0, -116), 52, Color.WHITE)
		dtext(c, "TAP!", ahp + Vector2(0, -168), 38, Color(0.82, 0.18, 0.14))
	elif phase == PH_REEL and not hooked.is_empty():
		var fcol: Color = hooked["col"]
		var fp3 := ahp + Vector2(sin(time_alive * 9.0) * 26.0, -14.0 - reel_prog * 66.0)
		_draw_fish_full(c, fp3, 34.0 + float(int(hooked["tier"])) * 13.0, fcol,
			-1.0, time_alive * 10.0)
		c.draw_polyline(_ellipse_pts(ahp, 62.0 + 10.0 * sin(time_alive * 8.0), 26.0),
			Color(1, 1, 1, 0.7), 4.0, true)
		# wind-up meter
		var mw := 330.0
		var mx := w * 0.5 - mw * 0.5
		var my := 1016.0
		rrect(c, Rect2(mx - 14, my - 52, mw + 52, 104), 22, Color(0.06, 0.16, 0.26, 0.80),
			Color(1, 1, 1, 0.35), 2)
		dtext(c, "TAP TO WIND IT UP!", Vector2(w * 0.5, my - 26), 26, Color.WHITE)
		rrect(c, Rect2(mx, my, mw, 26), 13, Color(1, 1, 1, 0.20))
		rrect(c, Rect2(mx, my, mw * clampf(reel_prog, 0.0, 1.0), 26), 13, accent2())
		dtext(c, "%.0fs" % ceilf(maxf(reel_time, 0.0)), Vector2(mx + mw + 2, my - 26), 26, accent())
	elif phase == PH_CATCH and not hooked.is_empty():
		var t3 := clampf(phase_t / 1.0, 0.0, 1.0)
		var fp4 := ahp + Vector2(60.0 * t3, -90.0 * sin(t3 * PI) - 18.0)
		var fcol2: Color = hooked["col"]
		_draw_fish_full(c, fp4, 36.0 + float(int(hooked["tier"])) * 13.0, fcol2,
			1.0, time_alive * 12.0)
	elif phase == PH_FROZEN:
		dtext(c, "❄ FROZEN! ❄", ahp + Vector2(0, -128), 42, Color(0.12, 0.42, 0.72))
		dtext(c, "tap the hole to crack free", ahp + Vector2(0, -88), 27, Color(0.10, 0.32, 0.52))
	# freeze meter over the active hole
	if phase == PH_FISH or phase == PH_FROZEN:
		var fw := 236.0
		var fx := clampf(ahp.x - fw * 0.5, 18.0, w - fw - 18.0)
		# below the bottom hole so it never covers the two upper holes
		var fy := ahp.y + 128.0 if active_hole == 2 else ahp.y - 196.0
		rrect(c, Rect2(fx - 10, fy - 40, fw + 20, 76), 18, Color(0.06, 0.16, 0.26, 0.72),
			Color(1, 1, 1, 0.30), 2)
		dtext(c, "❄ FREEZE", Vector2(fx + fw * 0.5, fy - 18), 26,
			Color(0.75, 0.92, 1.0) if freeze < 0.7 else Color(1.0, 0.68, 0.60))
		rrect(c, Rect2(fx, fy, fw, 20), 10, Color(1, 1, 1, 0.22))
		var fcol3 := accent2().lerp(Color(0.95, 0.38, 0.32), clampf(freeze, 0.0, 1.0))
		rrect(c, Rect2(fx, fy, fw * clampf(freeze, 0.0, 1.0), 20), 10, fcol3)
	# info chips: catch progress + timer (below the HUD band)
	rrect(c, Rect2(24, 100, w - 48, 92), 24, Color(0.06, 0.16, 0.26, 0.78),
		Color(1, 1, 1, 0.30), 2)
	dtext(c, "Bucket  %.1f / %.1f kg" % [caught_kg, target_kg], Vector2(168, 132), 30, Color.WHITE)
	dtext(c, "Fish x%d" % caught_count, Vector2(424, 132), 30, accent2())
	dtext(c, "Bait x%d" % maxi(bait, 0), Vector2(544, 132), 30, accent())
	dtext(c, "%ds" % int(ceil(maxf(time_left, 0.0))), Vector2(648, 132), 30,
		Color(1.0, 0.55, 0.48) if time_left < 15.0 else Color.WHITE)
	rrect(c, Rect2(48, 158, w - 96, 18), 9, Color(1, 1, 1, 0.20))
	rrect(c, Rect2(48, 158, (w - 96) * clampf(caught_kg / target_kg, 0.0, 1.0), 18), 9, accent2())
	if streak >= 2:
		dtext(c, "♨ Hook streak x%d" % streak, Vector2(w * 0.5, 228), 30, accent())
	# falling snow over everything
	for s in snow:
		var sp: Vector2 = s["p"]
		c.draw_circle(sp, float(s["r"]), Color(1, 1, 1, 0.75))
	# message pill low on the ice, clear of the chips and holes
	if msg_t > 0.0 and msg != "":
		rrect(c, Rect2(10, h - 196, w - 20, 70), 22, Color(0.06, 0.16, 0.26, 0.82))
		dtext(c, msg, Vector2(w * 0.5, h - 160), 23, Color.WHITE)

func draw_menu_art(c: Control) -> void:
	var center := Vector2(W() * 0.5, H() * 0.365 + sin(time_alive * 2.2) * 6.0)
	c.draw_circle(center, 132.0, Color(accent2(), 0.16))
	c.draw_circle(center, 104.0, Color(1, 1, 1, 0.12))
	c.draw_arc(center, 132.0, 0, TAU, 48, Color(1, 1, 1, 0.35), 3.0, true)
	# ice sheet with a drilled hole
	c.draw_polygon(_ellipse_pts(center + Vector2(0, 74), 178.0, 62.0),
		PackedColorArray([Color(0.84, 0.92, 0.97)]))
	c.draw_polygon(_ellipse_pts(center + Vector2(0, 66), 96.0, 40.0),
		PackedColorArray([Color(0.10, 0.30, 0.46)]))
	c.draw_polygon(_ellipse_pts(center + Vector2(-14, 58), 58.0, 24.0),
		PackedColorArray([Color(0.16, 0.42, 0.60)]))
	c.draw_polyline(_ellipse_pts(center + Vector2(0, 66), 108.0, 46.0), accent(), 5.0, true)
	# fish shadow circling under the ice
	var fa := time_alive * 0.9
	var fpos := center + Vector2(cos(fa) * 118.0, 66.0 + sin(fa) * 34.0)
	_draw_shadow(c, fpos, 44.0, 1.0 if cos(fa) >= 0.0 else -1.0, time_alive * 4.0, 0.0)
	# rod, line and bobber over the hole
	var tip := center + Vector2(-96, -118 + sin(time_alive * 2.6) * 7.0)
	c.draw_line(center + Vector2(-168, 34), tip, Color(0.32, 0.20, 0.12), 7.0, true)
	c.draw_circle(center + Vector2(-168, 34), 12.0, Color(0.20, 0.22, 0.30))
	c.draw_line(tip, center + Vector2(0, 52), Color(1, 1, 1, 0.9), 2.5, true)
	c.draw_circle(center + Vector2(0, 56), 13.0, Color(0.95, 0.35, 0.30))
	c.draw_arc(center + Vector2(0, 56), 13.0, PI, TAU, 16, Color.WHITE, 7.0, true)
	# snowflakes and a sparkle
	for k in 7:
		var sx := center.x - 140.0 + float(k) * 46.0
		var sy := center.y - 118.0 + fmod(time_alive * 30.0 + float(k) * 37.0, 120.0)
		c.draw_circle(Vector2(sx + sin(time_alive * 2.0 + float(k)) * 6.0, sy),
			4.5, Color(1, 1, 1, 0.85))
	c.draw_polygon(star_points(center + Vector2(138, -96), 22, 10),
		PackedColorArray([accent()]))

func selftest_step(i: int) -> void:
	match phase:
		PH_BITE:
			press(holes[active_hole])
		PH_REEL:
			if i % 4 == 0:
				press(holes[active_hole])
		PH_FROZEN:
			if i % 6 == 0:
				press(holes[active_hole])
		PH_FISH:
			# jig on a steady rhythm; move if a big interested fish is
			# clearly closer to another hole than to ours
			var hp := holes[active_hole]
			var near_interest := 0.0
			for f in fishes:
				var fp: Vector2 = f["p"]
				if fp.distance_to(hp) < 300.0:
					near_interest = maxf(near_interest, float(f["interest"]))
			if near_interest < 0.25:
				var best_hole := -1
				var best_score := 0.0
				for f2 in fishes:
					var fp2: Vector2 = f2["p"]
					for hi in holes.size():
						if hi == active_hole:
							continue
						var d := fp2.distance_to(holes[hi])
						var sc := (float(int(f2["tier"])) + 1.0) * 200.0 - d
						if d < 230.0 and sc > best_score:
							best_score = sc
							best_hole = hi
				if best_hole >= 0 and i % 90 == 0:
					press(holes[best_hole])
					return
			if i % 21 == 0:
				press(hp)
		_:
			pass
