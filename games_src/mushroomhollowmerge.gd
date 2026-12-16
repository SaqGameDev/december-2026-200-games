# Mushroom Hollow Merge — merge mushrooms in a spore-dusted hollow.
# Drag (or tap-tap) two mushrooms of the same tier together to grow
# the next tier up: button, cap, toadstool, amanita, mooncap. Merge
# two mooncaps and the hollow blooms. But every merge shakes spores
# loose that seed baby mushrooms in empty cells, and a slow spore
# drift seeds more the longer you dawdle — the board fills itself.
# Bloom the goal number of times before the hollow jams solid.
extends "res://scripts/core.gd"

const COLS := 5
const ROWS := 5
const EMPTY := 0
const TOP_TIER := 5        # merging two tier-5 mooncaps blooms

var grid: Array = []       # grid[y][x] = tier 1..5 or EMPTY
var cell: float = 118.0
var origin := Vector2.ZERO
var selected := Vector2i(-1, -1)
var drag_pos := Vector2.ZERO
var drag_start := Vector2.ZERO
var dragging: bool = false
var moves: int = 0
var blooms: int = 0
var bloom_goal: int = 1
var spore_in: float = 6.0  # seconds until the next drifting spore lands
var busy: float = 0.0
var ended: bool = false
var anim: Dictionary = {}  # "x,y" -> pop timer
var bloom_rings: Array = []  # {pos: Vector2, t: float} expanding rings
var msg: String = ""
var msg_t: float = 0.0
var tier_names := ["", "Button", "Cap", "Toadstool", "Amanita", "Mooncap"]
var tier_cols: Array[Color] = [Color(0, 0, 0, 0),
	Color(0.92, 0.85, 0.70), Color(0.94, 0.62, 0.30), Color(0.92, 0.30, 0.30),
	Color(0.66, 0.42, 0.95), Color(0.40, 0.90, 0.95)]

func game_config() -> Dictionary:
	return {
		"title": "Mushroom Hollow Merge",
		"subtitle": "Merge mushrooms. Mind the spores.",
		"howto": "Drag a mushroom onto another of the same tier — or tap one, then tap its partner — to merge them into the next tier up: button becomes cap, then toadstool, amanita, and finally the glowing mooncap. Merge two mooncaps and the hollow blooms, popping every baby button mushroom for bonus points.\n\nEvery merge shakes spores loose, and they seed baby mushrooms in empty cells — bigger merges shake loose more spores. A slow spore drift also seeds a new baby every few seconds, faster on later levels, so dawdling fills the board all by itself. Merging briskly holds the drift back, while shuffling mushrooms around disturbs the hollow and brings it sooner.\n\nDrag a mushroom onto an empty cell to rearrange, or onto a different tier to swap places. Bloom the goal number of times before the hollow fills with no merges left!",
		"hint": "Merge two of a kind to grow",
		"motif": "mushroomhollow",
		"has_levels": true,
		"bg_top": Color(0.07, 0.16, 0.14), "bg_bot": Color(0.16, 0.10, 0.30),
		"accent": Color(0.95, 0.55, 0.45), "accent2": Color(0.45, 0.95, 0.90),
		"panel": Color(0.10, 0.22, 0.18, 0.94),
	}

func _layout() -> void:
	cell = minf((720.0 - 128.0) / COLS, 152.0)
	origin = Vector2((720.0 - cell * COLS) / 2.0, 292.0)

func _spore_interval() -> float:
	return maxf(3.6, 6.2 - 0.4 * float(level))

func reset_game() -> void:
	_layout()
	grid.clear()
	for y in ROWS:
		var row: Array = []
		for x in COLS:
			row.append(EMPTY)
		grid.append(row)
	selected = Vector2i(-1, -1)
	dragging = false
	moves = 0
	blooms = 0
	bloom_goal = mini(1 + (level - 1) / 2, 4)
	spore_in = _spore_interval()
	busy = 0.0
	ended = false
	anim.clear()
	bloom_rings.clear()
	msg = ""
	msg_t = 0.0
	# opening hollow: a working spread with merges ready
	var opening: Array = [1, 1, 1, 1, 1, 1, 1, 2, 2, 2, 3, 3, 4]
	if level >= 2:
		opening.append(1)
	if level >= 3:
		opening.append(2)
	if level >= 4:
		opening.append(1)
	var spots: Array = []
	for y in ROWS:
		for x in COLS:
			spots.append(Vector2i(x, y))
	spots.shuffle()
	for i in opening.size():
		var p: Vector2i = spots[i]
		grid[p.y][p.x] = int(opening[i])
		anim["%d,%d" % [p.x, p.y]] = 0.0

func _center(p: Vector2i) -> Vector2:
	return origin + Vector2((p.x + 0.5) * cell, (p.y + 0.5) * cell)

func _cell_at(pos: Vector2) -> Vector2i:
	var lx := int(floor((pos.x - origin.x) / cell))
	var ly := int(floor((pos.y - origin.y) / cell))
	if lx < 0 or ly < 0 or lx >= COLS or ly >= ROWS:
		return Vector2i(-1, -1)
	return Vector2i(lx, ly)

func _say(text: String) -> void:
	msg = text
	msg_t = 2.6

func _empty_cells() -> Array:
	var out: Array = []
	for y in ROWS:
		for x in COLS:
			if int(grid[y][x]) == EMPTY:
				out.append(Vector2i(x, y))
	return out

func _has_merge() -> bool:
	var counts := {}
	for y in ROWS:
		for x in COLS:
			var t: int = grid[y][x]
			if t >= 1 and t <= TOP_TIER:
				counts[t] = int(counts.get(t, 0)) + 1
				if int(counts[t]) >= 2:
					return true
	return false

func press(pos: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 4 viewport
	if busy > 0.0:
		return
	_layout()
	var cpos := _cell_at(pos)
	if cpos.x < 0:
		return
	var kind: int = grid[cpos.y][cpos.x]
	if selected.x >= 0 and cpos != selected:
		_drop_on(selected, cpos)
		return
	if kind == EMPTY:
		selected = Vector2i(-1, -1)
		return
	selected = cpos
	drag_start = pos
	drag_pos = pos
	dragging = true
	sfx("tap", 1.12)

func drag(pos: Vector2, _rel: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 4 viewport
	if dragging:
		drag_pos = pos

func release(pos: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 4 viewport
	if not dragging:
		return
	dragging = false
	if pos.distance_to(drag_start) < 42.0:
		return # a tap: keep it selected for tap-tap merging
	var cpos := _cell_at(pos)
	if cpos.x >= 0 and selected.x >= 0 and cpos != selected:
		_drop_on(selected, cpos)
	else:
		selected = Vector2i(-1, -1)

func _drop_on(from: Vector2i, to: Vector2i) -> void:
	var a: int = grid[from.y][from.x]
	var b: int = grid[to.y][to.x]
	selected = Vector2i(-1, -1)
	dragging = false
	if a == EMPTY:
		return
	moves += 1
	if b == EMPTY:
		grid[to.y][to.x] = a
		grid[from.y][from.x] = EMPTY
		anim["%d,%d" % [to.x, to.y]] = 0.0
		sfx("tap", 1.0)
		_disturb()
		_say("Rearranged - spores stir")
		_check_end()
		return
	if a == b:
		grid[from.y][from.x] = EMPTY
		busy = 0.16
		# brisk merging holds the spore drift back a little
		spore_in = minf(spore_in + 1.0, _spore_interval())
		if a >= TOP_TIER:
			_bloom(to)
		else:
			var result := a + 1
			grid[to.y][to.x] = result
			anim["%d,%d" % [to.x, to.y]] = 0.0
			burst(_center(to), tier_cols[result], 16, 250.0)
			add_score(30 * (1 << (result - 2)) if result >= 2 else 15,
				_center(to), Color(1, 0.92, 0.70))
			sfx("merge", 0.95 + 0.09 * float(result))
			# the merge shakes spores loose: bigger merges, more spores
			var seeded := _seed_spores(2 if result >= 4 else 1, to)
			if result >= TOP_TIER:
				popup(Vector2(720.0 / 2, origin.y + cell * ROWS + 48),
					"Mooncap grown - one more to bloom!", accent2())
				_say("Merge two mooncaps to bloom")
			elif seeded > 0:
				_say("%s grown - spores seeded %d" % [tier_names[result], seeded])
			else:
				_say("%s grown" % tier_names[result])
		_check_end()
		return
	# different tiers swap places — but the hollow is disturbed
	grid[to.y][to.x] = a
	grid[from.y][from.x] = b
	anim["%d,%d" % [to.x, to.y]] = 0.0
	anim["%d,%d" % [from.x, from.y]] = 0.0
	sfx("tap", 0.95)
	_disturb()
	_say("Swapped - spores stir")
	_check_end()

# Shuffling mushrooms around brings the spore drift sooner.
func _disturb() -> void:
	spore_in = maxf(spore_in - 1.2, 0.05)

# Seed baby button mushrooms in random empty cells. Returns how
# many actually landed.
func _seed_spores(count: int, from: Vector2i) -> int:
	var seeded := 0
	for i in count:
		var empties := _empty_cells()
		if empties.is_empty():
			break
		var p: Vector2i = empties[rng.randi_range(0, empties.size() - 1)]
		grid[p.y][p.x] = 1
		anim["%d,%d" % [p.x, p.y]] = 0.0
		burst(_center(p), Color(0.85, 0.95, 0.75), 9, 170.0)
		if from.x >= 0:
			burst(_center(from), Color(0.90, 0.98, 0.80), 5, 150.0)
		seeded += 1
	return seeded

# Two mooncaps bloom: both cells clear, every baby button pops for
# points, then the bloom itself shakes loose a pair of spores.
func _bloom(at: Vector2i) -> void:
	grid[at.y][at.x] = EMPTY
	blooms += 1
	bloom_rings.append({"pos": _center(at), "t": 0.0})
	burst(_center(at), Color(0.55, 0.98, 0.95), 34, 360.0)
	burst(_center(at), Color(1.0, 0.90, 0.55), 20, 280.0)
	add_score(700, _center(at), accent2())
	var popped := 0
	for y in ROWS:
		for x in COLS:
			if int(grid[y][x]) == 1:
				grid[y][x] = EMPTY
				popped += 1
				burst(_center(Vector2i(x, y)), tier_cols[1], 8, 190.0)
	if popped > 0:
		add_score(popped * 25, Vector2(720.0 / 2, origin.y + cell * ROWS - 24),
			Color(0.90, 0.98, 0.80))
	_seed_spores(2, at)
	popup(Vector2(720.0 / 2, origin.y + cell * ROWS + 48),
		"The hollow blooms! %d/%d" % [blooms, bloom_goal], accent2())
	if popped > 0:
		popup(Vector2(720.0 / 2, origin.y + cell * ROWS + 114),
			"%d baby buttons popped!" % popped, Color(0.90, 0.98, 0.80))
	sfx("success", 0.95)
	sfx("collect", 1.15)
	buzz(45)
	do_shake(5.0)
	_say("Bloom! Space cleared")

func _check_end() -> void:
	if state == ST_OVER or ended:
		return
	if blooms >= bloom_goal:
		ended = true
		add_score(maxi(0, 500 - moves * 5),
			Vector2(720.0 / 2, origin.y + cell * ROWS + 48), accent())
		game_over(true, "The hollow is in full bloom! %d blooms in %d moves."
			% [blooms, moves])
	elif _empty_cells().is_empty() and not _has_merge():
		ended = true
		game_over(false, "The hollow has jammed solid with spores. You bloomed %d of %d times - merge briskly and grow big mushrooms to keep space clear."
			% [blooms, bloom_goal])

func tick_game(delta: float) -> void:
	busy = maxf(0.0, busy - delta)
	msg_t = maxf(0.0, msg_t - delta)
	# the slow spore drift: dawdle and the board fills itself
	spore_in -= delta
	if spore_in <= 0.0 and not ended:
		spore_in = _spore_interval()
		var seeded := _seed_spores(1, Vector2i(-1, -1))
		if seeded > 0:
			sfx("bounce", 1.25)
			if _empty_cells().size() <= 2:
				popup(Vector2(720.0 / 2, origin.y + cell * ROWS + 114),
					"Spores are filling the hollow!", Color(1.0, 0.70, 0.55))
		_check_end()
	var done: Array = []
	for k in anim.keys():
		anim[k] = float(anim[k]) + delta * 3.2
		if float(anim[k]) >= 1.0:
			done.append(k)
	for k2 in done:
		anim.erase(k2)
	var i := bloom_rings.size() - 1
	while i >= 0:
		var r: Dictionary = bloom_rings[i]
		r["t"] = float(r["t"]) + delta
		if float(r["t"]) > 1.1:
			bloom_rings.remove_at(i)
		i -= 1

func hud_text() -> String:
	return "Lv%d Bloom %d/%d" % [level, blooms, bloom_goal]

func _draw_shroom(c: Control, ctr: Vector2, tier: int, s: float) -> void:
	# s = half-size of the mushroom art; bigger tiers grow taller
	var colr: Color = tier_cols[tier]
	var grow := 0.62 + float(tier) * 0.11
	var cap_w := s * grow
	var cap_y := ctr.y - s * 0.18 * grow
	if tier >= TOP_TIER:
		var glow := 0.30 + sin(time_alive * 3.2 + ctr.x * 0.02) * 0.12
		c.draw_circle(Vector2(ctr.x, cap_y), cap_w * 1.35,
			Color(0.45, 0.95, 0.95, glow))
	# stem
	c.draw_polygon(PackedVector2Array([
		Vector2(ctr.x - cap_w * 0.30, cap_y + cap_w * 0.18),
		Vector2(ctr.x + cap_w * 0.30, cap_y + cap_w * 0.18),
		Vector2(ctr.x + cap_w * 0.42, ctr.y + s * 0.78),
		Vector2(ctr.x - cap_w * 0.42, ctr.y + s * 0.78)]),
		PackedColorArray([Color(0.96, 0.90, 0.78)]))
	c.draw_polygon(PackedVector2Array([
		Vector2(ctr.x + cap_w * 0.08, cap_y + cap_w * 0.18),
		Vector2(ctr.x + cap_w * 0.30, cap_y + cap_w * 0.18),
		Vector2(ctr.x + cap_w * 0.42, ctr.y + s * 0.78),
		Vector2(ctr.x + cap_w * 0.16, ctr.y + s * 0.78)]),
		PackedColorArray([Color(0.85, 0.76, 0.62)]))
	if tier >= 4:
		# amanita skirt ring on the stem
		c.draw_polygon(PackedVector2Array([
			Vector2(ctr.x - cap_w * 0.52, ctr.y + s * 0.34),
			Vector2(ctr.x + cap_w * 0.52, ctr.y + s * 0.34),
			Vector2(ctr.x + cap_w * 0.30, ctr.y + s * 0.52),
			Vector2(ctr.x - cap_w * 0.30, ctr.y + s * 0.52)]),
			PackedColorArray([Color(0.98, 0.94, 0.84)]))
	# gills under the cap
	c.draw_polygon(PackedVector2Array([
		Vector2(ctr.x - cap_w * 0.96, cap_y + cap_w * 0.16),
		Vector2(ctr.x + cap_w * 0.96, cap_y + cap_w * 0.16),
		Vector2(ctr.x + cap_w * 0.55, cap_y + cap_w * 0.34),
		Vector2(ctr.x - cap_w * 0.55, cap_y + cap_w * 0.34)]),
		PackedColorArray([Color(0.88, 0.78, 0.64)]))
	# cap dome
	var pts := PackedVector2Array()
	for i in 21:
		var a := PI + float(i) / 20.0 * PI
		pts.append(Vector2(ctr.x + cos(a) * cap_w,
			cap_y + cap_w * 0.16 + sin(a) * cap_w * 0.78))
	c.draw_polygon(pts, PackedColorArray([colr]))
	c.draw_arc(Vector2(ctr.x, cap_y + cap_w * 0.16), cap_w, PI, TAU, 28,
		colr.darkened(0.30), 3.0, true)
	c.draw_circle(Vector2(ctr.x - cap_w * 0.42, cap_y - cap_w * 0.42),
		cap_w * 0.20, Color(1, 1, 1, 0.40))
	if tier >= 3:
		# pale spots on the cap
		for off in [Vector2(-0.55, -0.30), Vector2(0.10, -0.58),
				Vector2(0.58, -0.24), Vector2(-0.18, -0.16)]:
			var sp: Vector2 = Vector2(ctr.x, cap_y) + off * cap_w
			c.draw_circle(sp, cap_w * 0.13, Color(1, 1, 1, 0.85))
	if tier >= TOP_TIER:
		# crescent moon on the mooncap, sparkles around it
		var mp := Vector2(ctr.x + cap_w * 0.30, cap_y - cap_w * 0.52)
		c.draw_circle(mp, cap_w * 0.24, Color(1.0, 0.95, 0.70))
		c.draw_circle(mp + Vector2(cap_w * 0.12, -cap_w * 0.06),
			cap_w * 0.20, colr)
		for i in 4:
			var a2 := time_alive * 1.6 + float(i) * TAU / 4.0
			var spp := Vector2(ctr.x, cap_y) \
				+ Vector2(cos(a2), sin(a2) * 0.6) * cap_w * 1.25
			c.draw_polygon(star_points(spp, cap_w * 0.16, cap_w * 0.07),
				PackedColorArray([Color(1.0, 0.95, 0.65, 0.90)]))
	# sleepy eyes on the stem
	for side in [-1.0, 1.0]:
		c.draw_circle(Vector2(ctr.x + side * cap_w * 0.17, ctr.y + s * 0.52),
			s * 0.045, Color(0.25, 0.18, 0.14))

# Patch Pass 4 viewport: fixed 720x1280 scene centred on tall/tablet
# screens. draw_game draws at +_scene_off(), press/drag/release
# subtract it, and burst/popup positions (scene coords) gain it here.
# Strict no-op at base size, where ox() == oy() == 0.
func _scene_off() -> Vector2:
	return Vector2(ox(), oy())
func burst(pos: Vector2, color: Color, count: int = 18,
		speed: float = 260.0) -> void:
	super.burst(pos + _scene_off(), color, count, speed)
func popup(pos: Vector2, text: String,
		color: Color = Color(1, 0.9, 0.4)) -> void:
	super.popup(pos + _scene_off(), text, color)

func draw_game(c: Control) -> void:
	c.draw_set_transform(scene_off(), 0.0, Vector2.ONE)
	_layout()
	# hollow goal card: blooms + moves + spore pressure
	rrect(c, Rect2(28, 96, 720.0 - 56, 168), 26, panel_col(),
		Color(1, 1, 1, 0.22), 2)
	_draw_shroom(c, Vector2(90, 192), TOP_TIER, 36.0)
	dtext(c, "Bloom the hollow", Vector2(720.0 / 2 - 30, 138), 33, ink())
	var frac := clampf(float(blooms) / float(bloom_goal), 0.0, 1.0)
	rrect(c, Rect2(164, 164, 720.0 - 380, 26), 13, Color(0, 0, 0, 0.45))
	if frac > 0.0:
		rrect(c, Rect2(164, 164, (720.0 - 380) * frac, 26), 13, accent2())
	dtext(c, "%d / %d blooms" % [blooms, bloom_goal], Vector2(720.0 / 2 - 34, 222),
		29, accent2())
	dtext(c, "Moves %d" % moves, Vector2(720.0 - 118, 122), 29, ink())
	var free_cells := _empty_cells().size()
	dtext(c, "Free %d" % free_cells, Vector2(720.0 - 118, 172), 27,
		Color(1.0, 0.55, 0.45) if free_cells <= 3 else Color(0.80, 0.98, 0.80))
	dtext(c, "Spore %ds" % int(ceil(spore_in)), Vector2(720.0 - 118, 220), 25,
		Color(1.0, 0.85, 0.50) if spore_in <= 1.5 else Color(1, 1, 1, 0.70))
	# the hollow: mossy log cells under drifting spores
	rrect(c, Rect2(origin - Vector2(14, 14),
		Vector2(cell * COLS + 28, cell * ROWS + 28)), 28,
		Color(0.09, 0.20, 0.16, 0.94), Color(1, 1, 1, 0.18), 2)
	for i in 18:
		var sx := origin.x + fmod(float(i * 173) + time_alive * (14.0 + float(i % 5) * 4.0),
			cell * COLS)
		var sy := origin.y + fmod(float(i * 211) + sin(time_alive * 0.9 + float(i)) * 26.0,
			cell * ROWS)
		c.draw_circle(Vector2(sx, sy), 3.2, Color(0.90, 0.98, 0.80, 0.35))
	for y in ROWS:
		for x in COLS:
			var p := Vector2i(x, y)
			var ctr := _center(p)
			var tile_rect := Rect2(origin + Vector2(x * cell + 5, y * cell + 5),
				Vector2(cell - 10, cell - 10))
			rrect(c, tile_rect, 20,
				Color(0.14, 0.30, 0.22) if (x + y) % 2 == 0
				else Color(0.11, 0.25, 0.19))
			# moss tufts in the cell corners
			c.draw_circle(tile_rect.position + Vector2(14, tile_rect.size.y - 10),
				9.0, Color(0.25, 0.55, 0.30, 0.70))
			c.draw_circle(tile_rect.position + Vector2(tile_rect.size.x - 16,
				tile_rect.size.y - 8), 7.0, Color(0.30, 0.62, 0.34, 0.60))
			var kind: int = grid[y][x]
			if kind == EMPTY:
				c.draw_arc(ctr, cell * 0.16, 0, TAU, 28,
					Color(1, 1, 1, 0.18), 3.0, true)
				c.draw_circle(ctr, 4.0, Color(0.90, 0.98, 0.80, 0.40))
			else:
				if selected == p:
					var pulse := 1.0 + sin(time_alive * 7.0) * 0.03
					rrect(c, Rect2(ctr - Vector2(cell, cell) * 0.49 * pulse,
						Vector2(cell, cell) * 0.98 * pulse), 20,
						Color(1, 0.85, 0.35, 0.32), Color(1, 0.85, 0.35), 4)
				elif selected.x >= 0 \
						and int(grid[selected.y][selected.x]) == kind:
					var glow := 0.55 + sin(time_alive * 6.0) * 0.30
					rrect(c, tile_rect, 20, Color(0.50, 1.0, 0.75, 0.14),
						Color(0.50, 1.0, 0.75, glow), 4)
				var pop := float(anim.get("%d,%d" % [x, y], 1.0))
				var scale := 0.55 + 0.45 * pop \
					+ (0.14 * sin(pop * PI) if pop < 1.0 else 0.0)
				var draw_ctr := ctr - Vector2(0, cell * 0.09)
				if dragging and selected == p:
					draw_ctr = drag_pos - Vector2(0, cell * 0.09)
				_draw_shroom(c, draw_ctr, kind, cell * 0.36 * scale)
				dtext(c, tier_names[kind], ctr + Vector2(0, cell * 0.40), 22,
					tier_cols[kind].lightened(0.25))
				for i in kind:
					c.draw_circle(ctr + Vector2(
						(float(i) - float(kind - 1) / 2.0) * 16.0, -cell * 0.43),
						5.0, accent2())
	# bloom rings expand over the board
	for r in bloom_rings:
		var rd: Dictionary = r
		var t := float(rd["t"])
		var rp: Vector2 = rd["pos"]
		c.draw_arc(rp, 30.0 + t * 260.0, 0, TAU, 44,
			Color(0.55, 0.98, 0.95, clampf(0.85 - t * 0.75, 0.0, 0.85)), 6.0, true)
		c.draw_arc(rp, 16.0 + t * 170.0, 0, TAU, 40,
			Color(1.0, 0.92, 0.60, clampf(0.70 - t * 0.62, 0.0, 0.70)), 4.0, true)
	# tier ladder under the hollow: button up to mooncap, then bloom
	var below := origin.y + cell * ROWS
	var ladder_y := below + 176.0
	for tier in range(1, TOP_TIER + 1):
		var lx := 720.0 / 2.0 + (float(tier) - 3.0) * 118.0
		_draw_shroom(c, Vector2(lx, ladder_y), tier, 34.0)
		dtext(c, tier_names[tier], Vector2(lx, ladder_y + 52.0), 22,
			tier_cols[tier].lightened(0.35))
		if tier < TOP_TIER:
			dtext(c, "›", Vector2(lx + 59.0, ladder_y), 34,
				Color(1, 1, 1, 0.55))
	dtext(c, "2 mooncaps = bloom!", Vector2(720.0 / 2, ladder_y + 92.0), 27,
		accent2())
	# message / hint line, clear of popup anchors and the ladder
	var line := msg if msg_t > 0.0 else "Merge two of a kind to grow"
	if free_cells <= 3 and msg_t <= 0.0:
		line = "Board nearly full - merge!"
	dtext(c, line, Vector2(720.0 / 2, below + 316.0), 28,
		Color(1, 1, 1, 0.92), false)
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func selftest_step(i: int) -> void:
	if i % 14 != 0 or busy > 0.0:
		return
	_layout()
	# bot: merge the highest-tier pair first (mooncaps bloom and pop
	# the babies); with no pair, rearrange so spores seed fresh pairs
	var best_a := Vector2i(-1, -1)
	var best_b := Vector2i(-1, -1)
	for tier in range(TOP_TIER, 0, -1):
		var first := Vector2i(-1, -1)
		for y in ROWS:
			for x in COLS:
				if int(grid[y][x]) == tier:
					if first.x < 0:
						first = Vector2i(x, y)
					elif best_a.x < 0:
						best_a = first
						best_b = Vector2i(x, y)
		if best_a.x >= 0:
			break
	if best_a.x >= 0:
		selected = Vector2i(-1, -1)
		press(_scene_off() + (_center(best_a)))
		press(_scene_off() + (_center(best_b)))
		return
	var empties := _empty_cells()
	if empties.is_empty():
		return
	var from := Vector2i(-1, -1)
	for y in ROWS:
		for x in COLS:
			if int(grid[y][x]) >= 1:
				from = Vector2i(x, y)
	if from.x >= 0:
		selected = Vector2i(-1, -1)
		press(_scene_off() + (_center(from)))
		press(_scene_off() + (_center(empties[0])))

# Menu motif (extracted verbatim from core draw_menu_art, "mushroomhollow" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	# hollow log arch, big toadstool and glowing mooncap,
	# baby buttons, drifting spores and a crescent moon
	var mhm_moon: Vector2 = center + Vector2(128, -112)
	c.draw_circle(mhm_moon, 26.0, Color(1.0, 0.95, 0.72))
	c.draw_circle(mhm_moon + Vector2(12, -7), 21.0,
		Color(0.10, 0.16, 0.24, 0.92))
	for mhm_k in 20:
		var mhm_sx: float = sin(float(mhm_k * 61) * 1.37
			+ time_alive * 0.35) * 162.0
		var mhm_sy: float = -118.0 + cos(float(mhm_k * 37) * 1.93
			- time_alive * 0.22) * 118.0
		var mhm_tw: float = 0.30 + 0.35 * sin(time_alive * 2.6 + float(mhm_k))
		c.draw_circle(center + Vector2(mhm_sx, mhm_sy), 3.0,
			Color(0.90, 0.98, 0.80, mhm_tw))
	# hollow log arch over the mushrooms
	var mhm_arch := PackedVector2Array()
	for mhm_i in 25:
		var mhm_a: float = PI + float(mhm_i) / 24.0 * PI
		mhm_arch.append(center + Vector2(cos(mhm_a) * 168.0,
			58.0 + sin(mhm_a) * 168.0))
	c.draw_polyline(mhm_arch, Color(0.36, 0.24, 0.15), 30.0, true)
	c.draw_polyline(mhm_arch, Color(0.48, 0.33, 0.20), 18.0, true)
	for mhm_k in 7:
		var mhm_a2: float = PI + (float(mhm_k) + 0.5) / 7.0 * PI
		var mhm_mp: Vector2 = center + Vector2(cos(mhm_a2) * 168.0,
			58.0 + sin(mhm_a2) * 168.0 - 13.0)
		c.draw_circle(mhm_mp, 15.0, Color(0.30, 0.62, 0.34))
		c.draw_circle(mhm_mp + Vector2(11, 5), 10.0,
			Color(0.38, 0.74, 0.40))
	# mossy ground
	rrect(c, Rect2(center + Vector2(-178, 104), Vector2(356, 44)), 22,
		Color(0.13, 0.34, 0.22), Color(0.45, 0.85, 0.50, 0.45), 2)
	for mhm_k in 9:
		var mhm_gx: float = -150.0 + float(mhm_k) * 37.0
		c.draw_line(center + Vector2(mhm_gx, 112),
			center + Vector2(mhm_gx - 5.0, 92.0),
			Color(0.40, 0.85, 0.45), 4.0, true)
		c.draw_line(center + Vector2(mhm_gx + 7.0, 112),
			center + Vector2(mhm_gx + 12.0, 94.0),
			Color(0.32, 0.72, 0.38), 4.0, true)
	# big red toadstool, left of centre
	var mhm_tp: Vector2 = center + Vector2(-72, 108)
	c.draw_polygon(PackedVector2Array([
		mhm_tp + Vector2(-24, -52), mhm_tp + Vector2(24, -52),
		mhm_tp + Vector2(34, 0), mhm_tp + Vector2(-34, 0)]),
		PackedColorArray([Color(0.96, 0.90, 0.78)]))
	c.draw_polygon(PackedVector2Array([
		mhm_tp + Vector2(8, -52), mhm_tp + Vector2(24, -52),
		mhm_tp + Vector2(34, 0), mhm_tp + Vector2(14, 0)]),
		PackedColorArray([Color(0.85, 0.76, 0.62)]))
	var mhm_cpts := PackedVector2Array()
	for mhm_i in 21:
		var mhm_a3: float = PI + float(mhm_i) / 20.0 * PI
		mhm_cpts.append(mhm_tp + Vector2(cos(mhm_a3) * 82.0,
			-46.0 + sin(mhm_a3) * 64.0))
	c.draw_polygon(mhm_cpts, PackedColorArray([Color(0.92, 0.30, 0.30)]))
	c.draw_arc(mhm_tp + Vector2(0, -46), 82.0, PI, TAU, 32,
		Color(0.66, 0.18, 0.20), 4.0, true)
	for mhm_off in [Vector2(-44, -72), Vector2(6, -94),
			Vector2(48, -66), Vector2(-14, -58)]:
		c.draw_circle(mhm_tp + mhm_off, 11.0, Color(1, 1, 1, 0.88))
	c.draw_circle(mhm_tp + Vector2(-34, -88), 15.0, Color(1, 1, 1, 0.35))
	for mhm_k in 2:
		var mhm_side: float = -1.0 if mhm_k == 0 else 1.0
		c.draw_circle(mhm_tp + Vector2(mhm_side * 13.0, -20.0), 4.5,
			Color(0.25, 0.18, 0.14))
	# glowing mooncap, right of centre, spore ring around it
	var mhm_cp: Vector2 = center + Vector2(84, 108)
	var mhm_glow: float = 0.28 + sin(time_alive * 3.0) * 0.10
	c.draw_circle(mhm_cp + Vector2(0, -66), 84.0,
		Color(0.45, 0.95, 0.95, mhm_glow))
	var mhm_ring: float = 66.0 + sin(time_alive * 2.2) * 7.0
	c.draw_arc(mhm_cp + Vector2(0, -58), mhm_ring, 0, TAU, 44,
		Color(0.55, 0.98, 0.95, 0.55), 4.0, true)
	c.draw_polygon(PackedVector2Array([
		mhm_cp + Vector2(-18, -44), mhm_cp + Vector2(18, -44),
		mhm_cp + Vector2(26, 0), mhm_cp + Vector2(-26, 0)]),
		PackedColorArray([Color(0.96, 0.90, 0.78)]))
	var mhm_cpts2 := PackedVector2Array()
	for mhm_i in 21:
		var mhm_a4: float = PI + float(mhm_i) / 20.0 * PI
		mhm_cpts2.append(mhm_cp + Vector2(cos(mhm_a4) * 62.0,
			-40.0 + sin(mhm_a4) * 48.0))
	c.draw_polygon(mhm_cpts2, PackedColorArray([Color(0.40, 0.90, 0.95)]))
	c.draw_arc(mhm_cp + Vector2(0, -40), 62.0, PI, TAU, 32,
		Color(0.22, 0.62, 0.70), 4.0, true)
	var mhm_cres: Vector2 = mhm_cp + Vector2(18, -66)
	c.draw_circle(mhm_cres, 15.0, Color(1.0, 0.95, 0.70))
	c.draw_circle(mhm_cres + Vector2(7, -4), 12.0, Color(0.40, 0.90, 0.95))
	for mhm_k in 4:
		var mhm_a5: float = time_alive * 1.5 + float(mhm_k) * TAU / 4.0
		var mhm_sp: Vector2 = mhm_cp + Vector2(cos(mhm_a5) * 78.0,
			-58.0 + sin(mhm_a5) * 44.0)
		c.draw_polygon(star_points(mhm_sp, 11.0, 5.0),
			PackedColorArray([Color(1.0, 0.95, 0.65, 0.92)]))
	# baby buttons seeded by the spores, along the ground
	for mhm_k in 4:
		var mhm_bp: Vector2 = center + Vector2(
			-138.0 + float(mhm_k) * 88.0 + float(mhm_k % 2) * 18.0, 128.0)
		var mhm_bs: float = 0.8 + float(mhm_k % 3) * 0.22
		c.draw_polygon(PackedVector2Array([
			mhm_bp + Vector2(-7.0 * mhm_bs, -14.0 * mhm_bs),
			mhm_bp + Vector2(7.0 * mhm_bs, -14.0 * mhm_bs),
			mhm_bp + Vector2(9.0 * mhm_bs, 0), mhm_bp + Vector2(-9.0 * mhm_bs, 0)]),
			PackedColorArray([Color(0.96, 0.90, 0.78)]))
		var mhm_bpts := PackedVector2Array()
		for mhm_i in 17:
			var mhm_a6: float = PI + float(mhm_i) / 16.0 * PI
			mhm_bpts.append(mhm_bp + Vector2(cos(mhm_a6) * 20.0 * mhm_bs,
				-12.0 * mhm_bs + sin(mhm_a6) * 15.0 * mhm_bs))
		c.draw_polygon(mhm_bpts,
			PackedColorArray([Color(0.92, 0.85, 0.70)]))
		c.draw_arc(mhm_bp + Vector2(0, -12.0 * mhm_bs), 20.0 * mhm_bs,
			PI, TAU, 22, Color(0.70, 0.62, 0.48), 2.5, true)
	# purple amanita peeking from behind the toadstool
	var mhm_ap: Vector2 = center + Vector2(-150, 108)
	c.draw_polygon(PackedVector2Array([
		mhm_ap + Vector2(-11, -30), mhm_ap + Vector2(11, -30),
		mhm_ap + Vector2(15, 0), mhm_ap + Vector2(-15, 0)]),
		PackedColorArray([Color(0.96, 0.90, 0.78)]))
	var mhm_apts := PackedVector2Array()
	for mhm_i in 19:
		var mhm_a7: float = PI + float(mhm_i) / 18.0 * PI
		mhm_apts.append(mhm_ap + Vector2(cos(mhm_a7) * 40.0,
			-26.0 + sin(mhm_a7) * 32.0))
	c.draw_polygon(mhm_apts, PackedColorArray([Color(0.66, 0.42, 0.95)]))
	for mhm_off2 in [Vector2(-18, -40), Vector2(10, -48), Vector2(22, -32)]:
		c.draw_circle(mhm_ap + mhm_off2, 6.0, Color(1, 1, 1, 0.85))
