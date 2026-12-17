# Coral Colony Merge — slide-and-merge a reef from polyp to Reef Crown.
# Merging up to a big coral attracts a fish; fish often drop a pearl tile
# onto the reef, and two pearls merge into treasure that frees space.
extends "res://scripts/core.gd"

const N := 4
const MAX_TIER := 9
const PEARL := 10
const FISH_TIER := 4        # merges creating this tier or higher attract a fish
const TREASURE_POINTS := 500

var board: Array = []        # board[y][x] 0=empty, 1..9 coral tier, 10=pearl
var cell: float = 154.0
var origin := Vector2.ZERO
var swipe_start := Vector2.ZERO
var swiping: bool = false
var best_tier: int = 1
var goal_tier: int = 6
var target_score: int = 2500
var goal_announced: bool = false
var treasures: int = 0
var fish_seen: int = 0
var fish_since_pearl: int = 0
var moves_made: int = 0
var anim: Dictionary = {}    # "x,y" -> pop scale timer
var fishes: Array = []       # {p, dir, speed, hue, dropped, will_drop}
var chest_t: float = 0.0     # treasure chest celebration timer
var chest_pos := Vector2.ZERO
var tier_names := ["", "Polyp", "Bud Coral", "Branch", "Fan Coral", "Staghorn",
	"Brain Coral", "Anemone", "Reef Spire", "Reef Crown"]
var tier_cols: Array[Color] = [Color(0, 0, 0, 0), Color(1.0, 0.72, 0.62),
	Color(1.0, 0.55, 0.48), Color(0.98, 0.42, 0.42), Color(0.95, 0.50, 0.72),
	Color(0.85, 0.42, 0.85), Color(0.55, 0.62, 0.98), Color(0.30, 0.85, 0.78),
	Color(0.35, 0.78, 0.55), Color(1.0, 0.80, 0.35)]
var fish_cols: Array[Color] = [Color(1.0, 0.72, 0.30), Color(0.35, 0.80, 1.0),
	Color(1.0, 0.50, 0.68), Color(0.55, 0.95, 0.60)]

func game_config() -> Dictionary:
	return {
		"title": "Coral Colony Merge",
		"subtitle": "Grow the reef. The fish bring pearls.",
		"howto": "Swipe in any direction to slide every tile. Two matching corals merge into the next stage: Polyp, Bud Coral, Branch, Fan Coral, Staghorn and beyond, up to the Reef Crown.\n\nBig corals attract fish. Whenever a merge creates a Fan Coral or bigger, a fish swims across the reef — and fish often drop a pearl tile onto an empty cell. Slide two pearls together and they merge into treasure: big points, and both cells freed. Every third fish always drops a pearl.\n\nGrow the goal coral and reach the score target to complete the level. If the reef fills up with no merges left — pearls included — the colony is stranded.",
		"hint": "Swipe to slide and merge coral",
		"motif": "coralcolony",
		"has_levels": true,
		"bg_top": Color(0.016, 0.165, 0.239), "bg_bot": Color(0.027, 0.380, 0.420),
		"accent": Color(1.0, 0.498, 0.361), "accent2": Color(0.247, 0.878, 0.753),
		"panel": Color(0.024, 0.220, 0.290, 0.94),
	}

func _layout() -> void:
	cell = minf((W() - 72.0) / N, 162.0)
	origin = Vector2((W() - cell * N) / 2.0, 330.0)

func reset_game() -> void:
	_layout()
	board.clear()
	for y in N:
		var row: Array = []
		for x in N:
			row.append(0)
		board.append(row)
	goal_tier = mini(5 + (level + 1) / 2, MAX_TIER)
	target_score = 1800 + mini(level, 12) * 700  # bound at L12 value: score is farmable, but levels run past 25 (Pass 10)
	best_tier = 1
	goal_announced = false
	treasures = 0
	fish_seen = 0
	fish_since_pearl = 0
	moves_made = 0
	swiping = false
	chest_t = 0.0
	anim.clear()
	fishes.clear()
	_spawn()
	_spawn()

func _empty_cells() -> Array:
	var out: Array = []
	for y in N:
		for x in N:
			if board[y][x] == 0:
				out.append(Vector2i(x, y))
	return out

func _spawn() -> void:
	var empties := _empty_cells()
	if empties.is_empty():
		return
	var p: Vector2i = empties[rng.randi_range(0, empties.size() - 1)]
	board[p.y][p.x] = 2 if rng.randf() < 0.15 else 1
	anim["%d,%d" % [p.x, p.y]] = 0.0

func _copy_board(src: Array) -> Array:
	var out: Array = []
	for row in src:
		out.append((row as Array).duplicate())
	return out

func press(pos: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 4 viewport
	swipe_start = pos
	swiping = true

func drag(pos: Vector2, _rel: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 4 viewport
	if not swiping:
		return
	var d := pos - swipe_start
	if d.length() > 56.0:
		swiping = false
		if absf(d.x) > absf(d.y):
			_move(Vector2i(1 if d.x > 0 else -1, 0))
		else:
			_move(Vector2i(0, 1 if d.y > 0 else -1))

func release(_pos: Vector2) -> void:
	swiping = false

func _center(p: Vector2i) -> Vector2:
	return origin + Vector2((p.x + 0.5) * cell, (p.y + 0.5) * cell)

func _attract_fish(at: Vector2i, new_tier: int) -> void:
	if fishes.size() >= 6:
		return
	var from_left := rng.randf() < 0.5
	var start_x := -70.0 if from_left else W() + 70.0
	var swim_y := origin.y + (at.y + 0.5) * cell + rng.randf_range(-26.0, 26.0)
	fish_seen += 1
	fish_since_pearl += 1
	# Fish often carry a pearl; every third fish is guaranteed to.
	var will_drop := fish_since_pearl >= 3 or rng.randf() < 0.42 + float(new_tier) * 0.05
	if will_drop:
		fish_since_pearl = 0
	fishes.append({
		"p": Vector2(start_x, swim_y),
		"dir": 1.0 if from_left else -1.0,
		"speed": rng.randf_range(430.0, 560.0),
		"col": fish_cols[rng.randi_range(0, fish_cols.size() - 1)],
		"will_drop": will_drop,
		"dropped": false,
		"phase": rng.randf() * TAU,
	})

func _drop_pearl(fish_pos: Vector2) -> void:
	var empties := _empty_cells()
	if empties.is_empty():
		add_score(120, fish_pos, Color(0.95, 0.97, 1.0))
		popup(fish_pos + Vector2(0, -54), "Pearl sold +120", Color(0.95, 0.97, 1.0))
		sfx("collect", 1.1)
		return
	var p: Vector2i = empties[rng.randi_range(0, empties.size() - 1)]
	board[p.y][p.x] = PEARL
	anim["%d,%d" % [p.x, p.y]] = 0.0
	burst(_center(p), Color(0.95, 0.97, 1.0), 16, 230.0)
	popup(_center(p) + Vector2(0, -cell * 0.42), "Pearl!", Color(0.95, 0.97, 1.0))
	sfx("collect", 1.25)
	_check_end()

func _move(dirv: Vector2i) -> void:
	var moved := false
	var gained := 0
	var xs: Array = [0, 1, 2, 3]
	var ys: Array = [0, 1, 2, 3]
	if dirv.x == 1:
		xs.reverse()
	if dirv.y == 1:
		ys.reverse()
	var merged_this: Dictionary = {}
	var fish_spots: Array = []
	for y in ys:
		for x in xs:
			var tier: int = board[y][x]
			if tier == 0:
				continue
			var cx: int = x
			var cy: int = y
			while true:
				var nx: int = cx + dirv.x
				var ny: int = cy + dirv.y
				if nx < 0 or ny < 0 or nx >= N or ny >= N:
					break
				var target: int = board[ny][nx]
				if target == 0:
					board[ny][nx] = tier
					board[cy][cx] = 0
					cx = nx
					cy = ny
					moved = true
				elif target == tier and not merged_this.has("%d,%d" % [nx, ny]):
					board[cy][cx] = 0
					merged_this["%d,%d" % [nx, ny]] = true
					moved = true
					if tier == PEARL:
						# Two pearls become treasure and both cells clear.
						board[ny][nx] = 0
						treasures += 1
						gained += TREASURE_POINTS + level * 50
						chest_t = 1.1
						chest_pos = _center(Vector2i(nx, ny))
						burst(chest_pos, Color(1.0, 0.84, 0.40), 30, 320.0)
						popup(chest_pos + Vector2(0, -cell * 0.46), "TREASURE! ★", Color(1.0, 0.86, 0.45))
						sfx("levelup", 1.1)
						buzz(45)
					elif tier >= MAX_TIER:
						board[ny][nx] = MAX_TIER
						gained += 900
						burst(_center(Vector2i(nx, ny)), tier_cols[MAX_TIER], 24, 300.0)
					else:
						board[ny][nx] = tier + 1
						anim["%d,%d" % [nx, ny]] = 0.0
						best_tier = maxi(best_tier, tier + 1)
						gained += int(pow(2.0, tier + 1)) * 5
						burst(_center(Vector2i(nx, ny)), tier_cols[tier + 1], 12, 220.0)
						if tier + 1 >= FISH_TIER:
							fish_spots.append(Vector2i(nx, ny))
					break
				else:
					break
	if not moved:
		sfx("tap", 0.75)
		return
	moves_made += 1
	if gained > 0:
		add_score(gained, Vector2(W() / 2.0, origin.y + 34.0), accent())
		sfx("merge", 0.9 + mini(best_tier, 8) * 0.05)
	else:
		sfx("tap", 1.05)
	for spot in fish_spots:
		var sp: Vector2i = spot
		_attract_fish(sp, int(board[sp.y][sp.x]))
	if fish_spots.size() > 0:
		popup(Vector2(W() / 2.0, origin.y + 40.0), "A fish visits the reef!", accent2())
	_spawn()
	_check_end()

func _any_merge() -> bool:
	for y in N:
		for x in N:
			var t: int = board[y][x]
			if t == 0:
				continue
			if x + 1 < N and board[y][x + 1] == t:
				return true
			if y + 1 < N and board[y + 1][x] == t:
				return true
	return false

func _check_end() -> void:
	if best_tier >= goal_tier and not goal_announced:
		goal_announced = true
		popup(Vector2(W() / 2.0, 262.0), "%s grown! Now reach %d" % [tier_names[goal_tier], target_score], accent())
		sfx("success")
	if best_tier >= goal_tier and score >= target_score:
		add_score(600, Vector2(W() / 2.0, 262.0), accent())
		game_over(true, "You grew a %s with %d treasure%s banked. The reef thrives!" % [
			tier_names[goal_tier], treasures, "" if treasures == 1 else "s"])
		return
	if _empty_cells().is_empty() and not _any_merge() and fishes.is_empty():
		if best_tier >= goal_tier:
			game_over(false, "Reef full. %s grown, but score %d missed the %d target." % [tier_names[goal_tier], score, target_score])
		else:
			game_over(false, "The reef is full with no merges left. Best coral: %s (goal: %s)." % [tier_names[best_tier], tier_names[goal_tier]])

func tick_game(delta: float) -> void:
	var done: Array = []
	for k in anim.keys():
		anim[k] = float(anim[k]) + delta * 4.2
		if float(anim[k]) >= 1.0:
			done.append(k)
	for k in done:
		anim.erase(k)
	chest_t = maxf(0.0, chest_t - delta)
	var i := fishes.size() - 1
	while i >= 0:
		var f: Dictionary = fishes[i]
		var p: Vector2 = f["p"]
		var dirf := float(f["dir"])
		p.x += dirf * float(f["speed"]) * delta
		p.y += sin(time_alive * 3.2 + float(f["phase"])) * 34.0 * delta
		f["p"] = p
		if bool(f["will_drop"]) and not bool(f["dropped"]):
			var crossed := (dirf > 0.0 and p.x > W() * 0.45) or (dirf < 0.0 and p.x < W() * 0.55)
			if crossed:
				f["dropped"] = true
				_drop_pearl(p)
		if p.x < -110.0 or p.x > W() + 110.0:
			fishes.remove_at(i)
			# A departing fish may have been the last hope on a full reef.
			_check_end()
		i -= 1

func hud_text() -> String:
	return "Lv %d • %s" % [level, tier_names[goal_tier]]

func _draw_coral(c: Control, center: Vector2, tier: int, s: float) -> void:
	var colr: Color = tier_cols[tier]
	var base := center + Vector2(0, s * 0.62)
	# sandy mound every coral grows from
	c.draw_circle(base + Vector2(0, s * 0.10), s * 0.58, Color(0.85, 0.72, 0.48, 0.55))
	match tier:
		1: # single polyp
			c.draw_circle(center + Vector2(0, s * 0.34), s * 0.34, colr)
			for k in 8:
				var a := float(k) * TAU / 8.0
				var tip := center + Vector2(0, s * 0.34) + Vector2(cos(a), sin(a)) * s * 0.46
				c.draw_line(center + Vector2(0, s * 0.34), tip, colr.lightened(0.25), 5.0, true)
				c.draw_circle(tip, s * 0.09, colr.lightened(0.4))
			c.draw_circle(center + Vector2(0, s * 0.34), s * 0.15, Color(1, 0.95, 0.85))
		2: # bud cluster
			for off in [Vector2(-s * 0.34, s * 0.36), Vector2(s * 0.34, s * 0.36), Vector2(0, s * 0.02)]:
				c.draw_circle(center + off, s * 0.34, colr)
				c.draw_circle(center + off + Vector2(-s * 0.11, -s * 0.12), s * 0.12, Color(1, 1, 1, 0.55))
				c.draw_circle(center + off, s * 0.13, colr.darkened(0.22))
		3, 5, 8: # branching staghorn family, taller each time
			var hgt := s * (0.85 + float(tier) * 0.10)
			var sway := sin(time_alive * 1.6 + center.x * 0.01) * s * 0.04
			c.draw_line(base, center + Vector2(sway, s * 0.62 - hgt), colr, 13.0, true)
			var branches := 2 + tier / 2
			for k in branches:
				var t := 0.30 + 0.62 * float(k) / float(maxi(branches - 1, 1))
				var bp := base.lerp(center + Vector2(sway, s * 0.62 - hgt), t)
				var side := 1.0 if k % 2 == 0 else -1.0
				var tip := bp + Vector2(side * s * (0.42 - t * 0.14), -s * 0.34)
				c.draw_line(bp, tip, colr, 9.0, true)
				c.draw_line(tip, tip + Vector2(side * s * 0.16, -s * 0.24), colr.lightened(0.15), 6.0, true)
				c.draw_circle(tip + Vector2(side * s * 0.16, -s * 0.24), s * 0.10, colr.lightened(0.45))
			c.draw_circle(center + Vector2(sway, s * 0.62 - hgt), s * 0.13, colr.lightened(0.45))
			if tier >= 8:
				c.draw_polygon(star_points(center + Vector2(sway, -s * 0.78), s * 0.26, s * 0.12),
					PackedColorArray([Color(1.0, 0.88, 0.45)]))
		4: # sea fan
			for k in 7:
				var a := -PI / 2.0 + (float(k) - 3.0) * 0.34
				var tip := base + Vector2(cos(a), sin(a)) * s * 1.05
				c.draw_line(base, tip, colr, 6.0, true)
				c.draw_circle(tip, s * 0.10, colr.lightened(0.4))
			for ring in [0.45, 0.72, 0.98]:
				c.draw_arc(base, s * ring, -PI * 0.86, -PI * 0.14, 28, Color(colr, 0.55), 3.5, true)
		6: # brain coral dome with grooves
			var dome := center + Vector2(0, s * 0.18)
			c.draw_circle(dome, s * 0.62, colr)
			for k in 4:
				c.draw_arc(dome, s * (0.50 - k * 0.12), PI * 0.95, PI * 2.05, 26,
					colr.darkened(0.30), 5.0, true)
				c.draw_arc(dome + Vector2(s * 0.18, s * 0.10), s * (0.34 - k * 0.08),
					-PI * 0.15, PI * 0.85, 22, colr.lightened(0.28), 4.0, true)
			c.draw_circle(dome + Vector2(-s * 0.24, -s * 0.28), s * 0.14, Color(1, 1, 1, 0.45))
		7: # anemone with waving tentacles
			c.draw_circle(center + Vector2(0, s * 0.42), s * 0.44, colr.darkened(0.18))
			for k in 11:
				var a := -PI / 2.0 + (float(k) - 5.0) * 0.30
				var wave := sin(time_alive * 3.4 + float(k) * 0.9 + center.x * 0.02) * s * 0.10
				var root := center + Vector2(cos(a) * s * 0.20, s * 0.34 + sin(a) * s * 0.16)
				var tip := root + Vector2(cos(a) * s * 0.52 + wave, sin(a) * s * 0.62)
				c.draw_line(root, tip, colr, 7.0, true)
				c.draw_circle(tip, s * 0.11, colr.lightened(0.45))
			c.draw_circle(center + Vector2(0, s * 0.34), s * 0.17, Color(1, 0.97, 0.88))
		_: # reef crown
			for k in 5:
				var a := -PI / 2.0 + (float(k) - 2.0) * 0.42
				var tip := base + Vector2(cos(a), sin(a)) * s * 1.02
				c.draw_line(base + Vector2(0, -s * 0.18), tip, colr, 11.0, true)
				c.draw_circle(tip, s * 0.15, colr.lightened(0.35))
			c.draw_circle(center + Vector2(0, s * 0.10), s * 0.40, colr.darkened(0.10))
			c.draw_polygon(star_points(center + Vector2(0, -s * 0.34), s * 0.42, s * 0.19),
				PackedColorArray([Color(1.0, 0.92, 0.55)]))
			c.draw_circle(center + Vector2(0, s * 0.30), s * 0.16, Color(0.98, 0.99, 1.0))

func _draw_pearl_tile(c: Control, center: Vector2, s: float) -> void:
	# open shell cradling a pearl
	var shell := Color(0.98, 0.62, 0.72)
	var base := center + Vector2(0, s * 0.52)
	for k in 5:
		var a := PI + float(k) * PI / 4.0
		var tip := base + Vector2(cos(a), sin(a)) * s * 0.78
		c.draw_line(base, tip, shell.darkened(0.12), 8.0, true)
	var fan := PackedVector2Array()
	fan.append(base)
	for k in 13:
		var a2 := PI + float(k) * PI / 12.0
		fan.append(base + Vector2(cos(a2), sin(a2)) * s * 0.80)
	c.draw_polygon(fan, PackedColorArray([Color(shell, 0.85)]))
	rrect(c, Rect2(center + Vector2(-s * 0.72, s * 0.34), Vector2(s * 1.44, s * 0.34)), 14,
		shell.darkened(0.28), Color(1, 1, 1, 0.55), 2)
	var glow := 0.55 + 0.20 * sin(time_alive * 3.6 + center.x * 0.02)
	c.draw_circle(center + Vector2(0, -s * 0.05), s * 0.52, Color(1, 1, 1, glow * 0.35))
	c.draw_circle(center + Vector2(0, -s * 0.05), s * 0.38, Color(0.97, 0.98, 1.0))
	c.draw_arc(center + Vector2(0, -s * 0.05), s * 0.38, 0, TAU, 32, Color(0.75, 0.85, 0.95), 3.0, true)
	c.draw_circle(center + Vector2(-s * 0.14, -s * 0.20), s * 0.13, Color(1, 1, 1, 0.95))
	c.draw_polygon(star_points(center + Vector2(s * 0.34, -s * 0.38), s * 0.17, s * 0.08),
		PackedColorArray([Color(1.0, 0.90, 0.55)]))

func _draw_fish(c: Control, p: Vector2, dirf: float, colr: Color, phase: float, carrying: bool) -> void:
	var wig := sin(time_alive * 9.0 + phase) * 7.0
	var body := PackedVector2Array([
		p + Vector2(dirf * 46, 0), p + Vector2(dirf * 14, -24), p + Vector2(-dirf * 30, -18),
		p + Vector2(-dirf * 38, 0), p + Vector2(-dirf * 30, 18), p + Vector2(dirf * 14, 24)])
	c.draw_polygon(PackedVector2Array([
		p + Vector2(-dirf * 34, 0), p + Vector2(-dirf * 62, -26 + wig),
		p + Vector2(-dirf * 56, 24 + wig)]), PackedColorArray([colr.darkened(0.18)]))
	c.draw_polygon(body, PackedColorArray([colr]))
	c.draw_polygon(PackedVector2Array([p + Vector2(dirf * 2, -22), p + Vector2(-dirf * 16, -40),
		p + Vector2(-dirf * 24, -16)]), PackedColorArray([colr.darkened(0.12)]))
	for k in 2:
		var sx := p.x + dirf * (8.0 - k * 20.0)
		c.draw_line(Vector2(sx, p.y - 19), Vector2(sx - dirf * 5.0, p.y + 19),
			Color(1, 1, 1, 0.65), 6.0, true)
	c.draw_circle(p + Vector2(dirf * 30, -7), 7.5, Color.WHITE)
	c.draw_circle(p + Vector2(dirf * 33, -7), 4.0, Color(0.06, 0.14, 0.20))
	# pearl glint under fish that are carrying one
	if carrying:
		c.draw_circle(p + Vector2(0, 30), 6.0, Color(1, 1, 1, 0.85))

func _draw_reef_backdrop(c: Control) -> void:
	var w := W()
	var h := H()
	# god rays slanting down through the water
	for k in 4:
		var x0 := 60.0 + k * 185.0 + sin(time_alive * 0.35 + k * 1.9) * 22.0
		c.draw_polygon(PackedVector2Array([Vector2(x0, 0), Vector2(x0 + 74, 0),
			Vector2(x0 + 210, h * 0.72), Vector2(x0 + 96, h * 0.72)]),
			PackedColorArray([Color(0.75, 0.98, 0.94, 0.055)]))
	# ambient bubbles drifting up
	for k in 26:
		var bx := fmod(float(k) * 173.0 + 40.0, w - 40.0) + 20.0
		var by := h - fmod(time_alive * (26.0 + float(k % 5) * 9.0) + float(k) * 211.0, h)
		var br := 3.0 + float(k % 4) * 2.2
		c.draw_arc(Vector2(bx + sin(time_alive * 1.8 + k) * 6.0, by), br, 0, TAU, 18,
			Color(1, 1, 1, 0.38), 2.0, true)
	# sandy floor with side coral silhouettes
	var floor_y := h - 92.0
	var sand := PackedVector2Array()
	for k in 17:
		var t := float(k) / 16.0
		sand.append(Vector2(t * w, floor_y + sin(t * PI * 3.0 + 1.2) * 16.0))
	sand.append(Vector2(w, h))
	sand.append(Vector2(0, h))
	c.draw_polygon(sand, PackedColorArray([Color(0.76, 0.63, 0.42, 0.92)]))
	for side in [-1.0, 1.0]:
		var bx: float = w / 2.0 + float(side) * (w / 2.0 - 44.0)
		var sil := Color(0.55, 0.24, 0.30, 0.9) if side < 0.0 else Color(0.20, 0.48, 0.44, 0.9)
		var base := Vector2(bx, floor_y + 34.0)
		c.draw_line(base, base + Vector2(side * 6.0, -118), sil, 15.0, true)
		for k in 4:
			var bp := base + Vector2(side * float(k) * 2.0, -34.0 - k * 26.0)
			var tip := bp + Vector2(-side * (34.0 - k * 5.0), -38.0)
			c.draw_line(bp, tip, sil, 10.0, true)
			c.draw_circle(tip, 10.0, sil.lightened(0.25))
		c.draw_circle(base + Vector2(side * 6.0, -124), 12.0, sil.lightened(0.3))
	# anemone tufts on the sand
	for k in 5:
		var ax := 90.0 + k * (w - 180.0) / 4.0
		var ay := floor_y + 44.0 + float(k % 2) * 22.0
		for j in 7:
			var a := -PI / 2.0 + (float(j) - 3.0) * 0.34
			var tip2 := Vector2(ax, ay) + Vector2(cos(a), sin(a)) * 30.0
			tip2.x += sin(time_alive * 2.8 + j + k * 2.0) * 5.0
			c.draw_line(Vector2(ax, ay), tip2, Color(0.92, 0.45, 0.66, 0.9), 5.0, true)
			c.draw_circle(tip2, 5.5, Color(1.0, 0.72, 0.85, 0.95))

# Patch Pass 4 viewport: scene block centred vertically on tall
# screens (oy() = half the height beyond the 1280/720 base);
# draw_game draws at +_scene_off() after the backdrop, press/drag
# subtract it, burst/popup positions (scene coords) gain it here.
# Strict no-op at base size, where oy() == 0.
func _scene_off() -> Vector2:
	return Vector2(0.0, oy())
func burst(pos: Vector2, color: Color, count: int = 18,
		speed: float = 260.0) -> void:
	super.burst(pos + _scene_off(), color, count, speed)
func popup(pos: Vector2, text: String,
		color: Color = Color(1, 0.9, 0.4)) -> void:
	super.popup(pos + _scene_off(), text, color)

func draw_game(c: Control) -> void:
	_layout()
	_draw_reef_backdrop(c)
	c.draw_set_transform(scene_off() - Vector2(ox(), 0.0), 0.0, Vector2.ONE)  # Patch Pass 4 viewport
	# goal card
	rrect(c, Rect2(28, 100, W() - 56, 204), 26, panel_col(), Color(1, 1, 1, 0.22), 2)
	_draw_coral(c, Vector2(118, 196), goal_tier, 56.0)
	dtext(c, "Grow a %s" % tier_names[goal_tier], Vector2(W() / 2.0 + 48, 152), 38, ink())
	dtext(c, "Best: %s" % tier_names[best_tier], Vector2(W() / 2.0 + 48, 202), 30,
		Color(1, 1, 1, 0.88), false)
	dtext(c, "Target %d  •  ★ %d" % [target_score, treasures], Vector2(W() / 2.0 + 48, 250), 30, accent())
	dtext(c, "Fish visits: %d" % fish_seen, Vector2(W() / 2.0, 292), 26, accent2())
	# board
	rrect(c, Rect2(origin - Vector2(16, 16), Vector2(cell * N + 32, cell * N + 32)), 30,
		Color(0.03, 0.20, 0.27, 0.90), Color(0.45, 0.95, 0.88, 0.35), 2)
	for y in N:
		for x in N:
			var rect := Rect2(origin + Vector2(x * cell + 7, y * cell + 7), Vector2(cell - 14, cell - 14))
			rrect(c, rect, 22, Color(0.06, 0.32, 0.40))
			c.draw_arc(rect.get_center() + Vector2(0, cell * 0.30), cell * 0.30, PI, TAU, 20,
				Color(1, 1, 1, 0.10), 4.0, true)
			var tier: int = board[y][x]
			if tier > 0:
				var pop := 1.0
				var key := "%d,%d" % [x, y]
				if anim.has(key):
					var at := float(anim[key])
					pop = 0.55 + 0.45 * at + sin(at * PI) * 0.14
				var ctr := rect.get_center()
				var sz := rect.size * pop
				var tile_col := Color(0.92, 0.96, 1.0) if tier == PEARL else tier_cols[tier].lerp(Color(0.92, 0.98, 0.97), 0.58)
				var edge_col := Color(0.80, 0.88, 0.98) if tier == PEARL else tier_cols[tier]
				rrect(c, Rect2(ctr - sz / 2.0, sz), 22, tile_col, edge_col, 3)
				if tier == PEARL:
					_draw_pearl_tile(c, ctr - Vector2(0, 14), cell * 0.40 * pop)
					dtext(c, "Pearl", ctr + Vector2(0, cell * 0.355), 26, Color(0.30, 0.38, 0.52))
				else:
					_draw_coral(c, ctr - Vector2(0, 14), tier, cell * 0.40 * pop)
					dtext(c, tier_names[tier], ctr + Vector2(0, cell * 0.355), 26, Color(0.10, 0.30, 0.34))
					c.draw_circle(rect.position + Vector2(24, 24), 17.0, tier_cols[tier])
					dtext(c, str(tier), rect.position + Vector2(24, 24), 26, Color.WHITE)
	# treasure chest celebration where pearls merged
	if chest_t > 0.0:
		var rise := (1.1 - chest_t) * 46.0
		var cp := chest_pos - Vector2(0, rise)
		var cs := 1.0 + sin(chest_t * PI) * 0.25
		rrect(c, Rect2(cp + Vector2(-52, -6) * cs, Vector2(104, 58) * cs), 12,
			Color(0.55, 0.34, 0.18), Color(1, 0.88, 0.55), 3)
		rrect(c, Rect2(cp + Vector2(-52, -40) * cs, Vector2(104, 40) * cs), 16,
			Color(0.68, 0.43, 0.22), Color(1, 0.88, 0.55), 3)
		rrect(c, Rect2(cp + Vector2(-13, -34) * cs, Vector2(26, 74) * cs), 8, Color(1.0, 0.80, 0.32))
		c.draw_circle(cp + Vector2(0, 2) * cs, 13.0 * cs, Color(1.0, 0.90, 0.50))
		c.draw_polygon(star_points(cp + Vector2(-66, -52) * cs, 18, 8), PackedColorArray([Color(1.0, 0.88, 0.45)]))
		c.draw_polygon(star_points(cp + Vector2(66, -60) * cs, 15, 7), PackedColorArray([Color(1.0, 0.88, 0.45)]))
	# visiting fish swim over the reef
	for f in fishes:
		var fd: Dictionary = f
		var p: Vector2 = fd["p"]
		var colr: Color = fd["col"]
		_draw_fish(c, p, float(fd["dir"]), colr, float(fd["phase"]), bool(fd["will_drop"]) and not bool(fd["dropped"]))
	dtext(c, "Merge Fan Coral+ → fish → pearls → treasure",
		Vector2(W() / 2.0, origin.y + cell * N + 58.0), 27, Color(1, 1, 1, 0.92))
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)  # Patch Pass 4 viewport

func selftest_step(i: int) -> void:
	if i % 3 != 0:
		return
	# Greedy bot: simulate every swipe, value merges (pearl treasure and
	# fish-attracting tiers most), keep empty cells, avoid dead boards.
	var dirs: Array[Vector2i] = [Vector2i(0, 1), Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, -1)]
	var best_dir := dirs[(i / 3) % 4]
	var best_value := -100000
	for d in dirs:
		var sim := _copy_board(board)
		var value := _simulate(sim, d)
		if value > best_value:
			best_value = value
			best_dir = d
	_move(best_dir)

func _simulate(sim: Array, dirv: Vector2i) -> int:
	var xs: Array = [0, 1, 2, 3]
	var ys: Array = [0, 1, 2, 3]
	if dirv.x == 1:
		xs.reverse()
	if dirv.y == 1:
		ys.reverse()
	var merged: Dictionary = {}
	var value := 0
	var moved := false
	for y in ys:
		for x in xs:
			var tier: int = sim[y][x]
			if tier == 0:
				continue
			var cx: int = x
			var cy: int = y
			while true:
				var nx: int = cx + dirv.x
				var ny: int = cy + dirv.y
				if nx < 0 or ny < 0 or nx >= N or ny >= N:
					break
				if sim[ny][nx] == 0:
					sim[ny][nx] = tier
					sim[cy][cx] = 0
					cx = nx
					cy = ny
					moved = true
				elif sim[ny][nx] == tier and not merged.has("%d,%d" % [nx, ny]):
					merged["%d,%d" % [nx, ny]] = true
					sim[cy][cx] = 0
					moved = true
					if tier == PEARL:
						sim[ny][nx] = 0
						value += 900
					elif tier >= MAX_TIER:
						sim[ny][nx] = MAX_TIER
						value += 500
					else:
						sim[ny][nx] = tier + 1
						value += tier * tier * 12
						if tier + 1 >= FISH_TIER:
							value += 160
					break
				else:
					break
	if not moved:
		return -100000
	var empties := 0
	var max_tier := 0
	for y in N:
		for x in N:
			var t: int = sim[y][x]
			if t == 0:
				empties += 1
			elif t != PEARL:
				max_tier = maxi(max_tier, t)
	value += empties * 26 + max_tier * 18
	return value

# Menu motif (extracted verbatim from core draw_menu_art, "coralcolony" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	# branching coral colony on sand, a visiting fish above,
	# an open shell with a pearl and rising bubbles
	for k in 3:
		var ray_x := -84.0 + k * 78.0 + sin(time_alive * 0.5 + k * 2.0) * 8.0
		c.draw_polygon(PackedVector2Array([center + Vector2(ray_x, -112),
			center + Vector2(ray_x + 30, -112), center + Vector2(ray_x + 74, 62),
			center + Vector2(ray_x + 34, 62)]),
			PackedColorArray([Color(0.75, 0.98, 0.94, 0.10)]))
	var sand_pts := PackedVector2Array()
	for k in 13:
		var st := float(k) / 12.0
		sand_pts.append(center + Vector2(-112 + st * 224.0, 92.0 + sin(st * PI * 3.0) * 8.0))
	sand_pts.append(center + Vector2(112, 112))
	sand_pts.append(center + Vector2(-112, 112))
	c.draw_polygon(sand_pts, PackedColorArray([Color(0.82, 0.69, 0.47)]))
	var colony_base := center + Vector2(-26, 96)
	c.draw_line(colony_base, center + Vector2(-30, -6), accent(), 17.0, true)
	for spec in [[-30.0, 30.0, -78.0, -34.0], [-29.0, -2.0, 16.0, -52.0],
		[-30.0, 58.0, -88.0, 6.0], [-28.0, 44.0, 24.0, -6.0]]:
		var bp := center + Vector2(float(spec[0]), float(spec[1]))
		var tip := center + Vector2(float(spec[2]), float(spec[3]))
		c.draw_line(bp, tip, accent(), 12.0, true)
		c.draw_line(tip, tip + Vector2(signf(float(spec[2]) - float(spec[0])) * 14.0, -26),
			accent().lightened(0.18), 8.0, true)
		c.draw_circle(tip + Vector2(signf(float(spec[2]) - float(spec[0])) * 14.0, -28),
			10.0, accent().lightened(0.45))
	c.draw_circle(center + Vector2(-30, -14), 13.0, accent().lightened(0.45))
	for off in [Vector2(-76, 74), Vector2(-48, 84), Vector2(6, 82)]:
		c.draw_circle(center + off, 17.0, Color(0.98, 0.48, 0.62))
		c.draw_circle(center + off + Vector2(-6, -6), 6.0, Color(1, 1, 1, 0.55))
	var anem := center + Vector2(58, 84)
	c.draw_circle(anem, 20.0, Color(0.20, 0.72, 0.66))
	for k in 9:
		var aa := -PI / 2.0 + (float(k) - 4.0) * 0.34
		var wave := sin(time_alive * 3.4 + k * 0.9) * 5.0
		var atip := anem + Vector2(cos(aa) * 34.0 + wave, sin(aa) * 40.0)
		c.draw_line(anem, atip, accent2(), 7.0, true)
		c.draw_circle(atip, 7.0, accent2().lightened(0.45))
	var shell_base := center + Vector2(66, 96)
	var fan_pts := PackedVector2Array([shell_base])
	for k in 9:
		var fa := PI + float(k) * PI / 8.0
		fan_pts.append(shell_base + Vector2(cos(fa), sin(fa)) * 42.0)
	c.draw_polygon(fan_pts, PackedColorArray([Color(0.98, 0.62, 0.72, 0.9)]))
	c.draw_circle(shell_base + Vector2(0, -16), 24.0, Color(1, 1, 1, 0.30))
	c.draw_circle(shell_base + Vector2(0, -16), 17.0, Color(0.97, 0.98, 1.0))
	c.draw_circle(shell_base + Vector2(-6, -23), 6.0, Color(1, 1, 1, 0.95))
	var fish_p := center + Vector2(34.0 + sin(time_alive * 1.4) * 10.0,
		-72.0 + cos(time_alive * 2.2) * 6.0)
	var wig := sin(time_alive * 9.0) * 6.0
	c.draw_polygon(PackedVector2Array([fish_p + Vector2(-30, 0),
		fish_p + Vector2(-56, -23 + wig), fish_p + Vector2(-50, 21 + wig)]),
		PackedColorArray([Color(1.0, 0.62, 0.22)]))
	c.draw_polygon(PackedVector2Array([fish_p + Vector2(42, 0), fish_p + Vector2(12, -22),
		fish_p + Vector2(-27, -16), fish_p + Vector2(-34, 0),
		fish_p + Vector2(-27, 16), fish_p + Vector2(12, 22)]),
		PackedColorArray([Color(1.0, 0.74, 0.30)]))
	c.draw_line(fish_p + Vector2(6, -18), fish_p + Vector2(1, 18), Color(1, 1, 1, 0.7), 6.0, true)
	c.draw_circle(fish_p + Vector2(27, -6), 7.0, Color.WHITE)
	c.draw_circle(fish_p + Vector2(30, -6), 3.5, Color(0.06, 0.14, 0.20))
	c.draw_circle(fish_p + Vector2(0, 30), 6.0, Color(1, 1, 1, 0.9))
	for spec2 in [[-88.0, -58.0, 9.0], [-64.0, -86.0, 6.0], [96.0, -18.0, 7.0],
		[84.0, 26.0, 5.0]]:
		var bub := center + Vector2(float(spec2[0]),
			float(spec2[1]) - fmod(time_alive * 16.0 + float(spec2[0]) * 3.0, 36.0))
		c.draw_arc(bub, float(spec2[2]), 0, TAU, 20, Color(1, 1, 1, 0.55), 2.5, true)
		c.draw_circle(bub + Vector2(-3, -3), 2.5, Color(1, 1, 1, 0.8))
