# Glacier Merge Camp — drag-merge against the thaw.
# Drag (or tap-tap) two ice blocks of the same tier together to
# grow the next tier up: snowball, ice cube, ice block, glacier
# chunk, iceberg, aurora crystal. Drag-merge is deliberate here:
# unlike a slide board where everything moves at once, you choose
# exactly which block to merge, move or sacrifice. The catch is
# the thaw — every block carries its own melt clock, shown as a
# bar under it, and each merge ticks every other block's clock
# down. At zero a block melts one tier (snowballs vanish into
# puddles). Fresh merges start with a full clock, so chaining
# merges keeps your progress frozen. Earn cold-snap charges to
# refreeze the whole camp at once. Grow the goal number of aurora
# crystals before your merges run out.
extends "res://scripts/core.gd"

const COLS := 5
const ROWS := 5
const EMPTY := 0
const TOP_TIER := 6        # merging two tier-6 crystals lights the aurora

var grid: Array = []       # grid[y][x] = tier 1..6 or EMPTY
var melt: Array = []       # melt[y][x] = merges left before it thaws
var cell: float = 118.0
var origin := Vector2.ZERO
var selected := Vector2i(-1, -1)
var drag_pos := Vector2.ZERO
var drag_start := Vector2.ZERO
var dragging: bool = false
var merges: int = 0
var merges_left: int = 45
var crystals: int = 0
var crystal_goal: int = 1
var snaps: int = 1
var busy: float = 0.0
var ended: bool = false
var anim: Dictionary = {}
var aurora_rings: Array = []
var msg: String = ""
var msg_t: float = 0.0
var snap_rect := Rect2()
var popup_slot: int = 0
var tier_names := ["", "Snowball", "Ice Cube", "Ice Block",
	"Glacier Chunk", "Iceberg", "Aurora Crystal"]
var tier_short := ["", "Snowball", "Cube", "Block", "Chunk",
	"Iceberg", "Crystal"]
var tier_cols: Array[Color] = [Color(0, 0, 0, 0),
	Color(0.94, 0.97, 1.0), Color(0.72, 0.90, 1.0),
	Color(0.45, 0.78, 0.98), Color(0.28, 0.62, 0.95),
	Color(0.20, 0.48, 0.90), Color(0.45, 1.0, 0.78)]

func game_config() -> Dictionary:
	return {
		"title": "Glacier Merge Camp",
		"subtitle": "Merge the ice before it melts.",
		"howto": "Drag an ice block onto another of the same tier — or tap one, then tap its partner — to merge them into the next tier up: snowball, ice cube, ice block, glacier chunk, iceberg, and finally the aurora crystal. Merge two crystals to light the aurora over camp. A fresh block of snow falls after every merge.\n\nEvery block carries a melt clock, shown as the bar beneath it. Each merge ticks every other block's clock down by one, and at zero a block melts one tier — snowballs vanish into puddles. Fresh merges start with a full clock, and bigger blocks thaw slower than small ones, so keep chaining to keep your progress frozen. Rearranging and swapping are free and never tick the clocks.\n\nMerging earns cold-snap charges: tap the Cold Snap button to refreeze every clock at once. Light the goal number of auroras — merge two crystals for each — before your merges run out!",
		"hint": "Merge before the thaw ticks",
		"motif": "glaciermerge",
		"has_levels": true,
		"bg_top": Color(0.05, 0.12, 0.24), "bg_bot": Color(0.10, 0.25, 0.42),
		"accent": Color(0.55, 0.90, 1.0), "accent2": Color(0.45, 1.0, 0.75),
		"panel": Color(0.08, 0.18, 0.34, 0.94),
	}

func _layout() -> void:
	cell = minf((W() - 128.0) / COLS, 152.0)
	origin = Vector2((W() - cell * COLS) / 2.0, 292.0)
	snap_rect = Rect2(W() - 224, 178, 196, 68)

func _melt_max() -> int:
	return maxi(10, 14 - level)

# Patch Pass 4 balance: big ice thaws slower. The first aurora crystal
# melted while the second was still being built, so the goal was
# near-unreachable; chunk/iceberg/crystal clocks get +2/+4/+6 merges.
func _clock_for(tier: int) -> int:
	return _melt_max() + maxi(0, tier - 3) * 2

func reset_game() -> void:
	_layout()
	grid.clear()
	melt.clear()
	for y in ROWS:
		var row: Array = []
		var mrow: Array = []
		for x in COLS:
			row.append(EMPTY)
			mrow.append(0)
		grid.append(row)
		melt.append(mrow)
	selected = Vector2i(-1, -1)
	dragging = false
	merges = 0
	# Patch 14: cap merges 94 -> 110 (bot won only 6/12 at cap,
	# every loss stranded at 1/2 crystals with merges exhausted).
	merges_left = 62 + mini(level, 6) * 8
	crystals = 0
	crystal_goal = mini(1 + (level - 1) / 2, 2)  # Patch 4: cap was 3
	snaps = 1
	busy = 0.0
	ended = false
	anim.clear()
	aurora_rings.clear()
	msg = ""
	msg_t = 0.0
	# opening camp: a working spread with merges ready at every tier
	var opening: Array = [1, 1, 1, 1, 1, 2, 2, 2, 2, 2, 3, 3, 3, 4, 4]
	if level >= 3:
		opening.append(2)
	var spots: Array = []
	for y in ROWS:
		for x in COLS:
			spots.append(Vector2i(x, y))
	spots.shuffle()
	for i in opening.size():
		var p: Vector2i = spots[i]
		grid[p.y][p.x] = int(opening[i])
		melt[p.y][p.x] = _clock_for(int(opening[i]))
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

# Stacked below-board popups get successive anchors 62px apart.
func _below_popup(text: String, colr: Color) -> void:
	popup(Vector2(W() / 2, origin.y + cell * ROWS + 48 + popup_slot * 62),
		text, colr)
	popup_slot = mini(popup_slot + 1, 2)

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
			if t >= 1:
				counts[t] = int(counts.get(t, 0)) + 1
				if int(counts[t]) >= 2:
					return true
	return false

func press(pos: Vector2) -> void:
	if busy > 0.0 or ended:
		return
	_layout()
	var cpos := _cell_at(pos)
	if cpos.x < 0:
		if snap_rect.has_point(pos):
			_cold_snap()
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
	if dragging:
		drag_pos = pos

func release(pos: Vector2) -> void:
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
	if b == EMPTY:
		# rearranging is free: the thaw clocks do not tick
		grid[to.y][to.x] = a
		melt[to.y][to.x] = int(melt[from.y][from.x])
		grid[from.y][from.x] = EMPTY
		melt[from.y][from.x] = 0
		anim["%d,%d" % [to.x, to.y]] = 0.0
		sfx("tap", 1.0)
		_say("Rearranged - clocks hold")
		return
	if a == b:
		_merge(from, to)
		return
	# different tiers swap places, clocks travel with the blocks
	grid[to.y][to.x] = a
	grid[from.y][from.x] = b
	var ma: int = melt[from.y][from.x]
	melt[from.y][from.x] = int(melt[to.y][to.x])
	melt[to.y][to.x] = ma
	anim["%d,%d" % [to.x, to.y]] = 0.0
	anim["%d,%d" % [from.x, from.y]] = 0.0
	sfx("tap", 0.95)
	_say("Swapped - clocks hold")

func _merge(from: Vector2i, to: Vector2i) -> void:
	var a: int = grid[from.y][from.x]
	grid[from.y][from.x] = EMPTY
	melt[from.y][from.x] = 0
	popup_slot = 0
	merges += 1
	merges_left -= 1
	busy = 0.16
	if merges % 6 == 0 and snaps < 3:
		snaps += 1
		_below_popup("Cold snap earned!", accent())
	if a >= TOP_TIER:
		_light_aurora(to)
	else:
		var result := a + 1
		grid[to.y][to.x] = result
		melt[to.y][to.x] = _clock_for(result)
		anim["%d,%d" % [to.x, to.y]] = 0.0
		burst(_center(to), tier_cols[result], 16, 250.0)
		add_score(20 * (1 << (result - 1)), _center(to),
			Color(0.85, 0.96, 1.0))
		sfx("merge", 0.95 + 0.07 * float(result))
		if result >= TOP_TIER:
			_below_popup("Aurora crystal grown!", accent2())
			_say("Merge two crystals to light it")
		else:
			_say("%s grown - clock refilled" % tier_names[result])
	# every other block's melt clock ticks down
	_tick_thaw(to)
	# fresh snow falls into camp after every merge
	_spawn_snow()
	_guarantee_merge()
	_check_end()

# The thaw: all blocks except the fresh merge lose one tick.
# At zero a block melts one tier; snowballs become puddles.
func _tick_thaw(fresh: Vector2i) -> void:
	var melted := 0
	var vanished := 0
	for y in ROWS:
		for x in COLS:
			if Vector2i(x, y) == fresh:
				continue
			var t: int = grid[y][x]
			if t == EMPTY:
				continue
			melt[y][x] = int(melt[y][x]) - 1
			if int(melt[y][x]) <= 0:
				melted += 1
				if t <= 1:
					grid[y][x] = EMPTY
					melt[y][x] = 0
					vanished += 1
					burst(_center(Vector2i(x, y)),
						Color(0.55, 0.80, 1.0), 10, 170.0)
				else:
					grid[y][x] = t - 1
					melt[y][x] = _clock_for(t - 1)
					anim["%d,%d" % [x, y]] = 0.0
					burst(_center(Vector2i(x, y)),
						Color(0.65, 0.88, 1.0), 12, 190.0)
	if melted > 0:
		sfx("bounce", 0.7)
		buzz(26)
		_below_popup("Thaw! %d block%s melted%s" % [melted,
			"s" if melted > 1 else "",
			" away" if vanished == melted else ""],
			Color(1.0, 0.72, 0.50))
		_say("Melted blocks drop a tier")

func _spawn_snow() -> void:
	var empties := _empty_cells()
	if empties.is_empty():
		return
	var p: Vector2i = empties[rng.randi_range(0, empties.size() - 1)]
	grid[p.y][p.x] = 2 if rng.randf() < 0.40 else 1  # Patch 4: was 0.35
	melt[p.y][p.x] = _clock_for(int(grid[p.y][p.x]))
	anim["%d,%d" % [p.x, p.y]] = 0.0
	burst(_center(p), Color(1, 1, 1), 8, 150.0)

# Never soft-lock the camp: if no pair can merge, snowfall brings
# a matching block; on a full board the smallest block thaws away.
func _guarantee_merge() -> void:
	if _has_merge() or ended:
		return
	var empties := _empty_cells()
	if not empties.is_empty():
		var tiers: Array = []
		for y in ROWS:
			for x in COLS:
				if int(grid[y][x]) >= 1:
					tiers.append(int(grid[y][x]))
		if tiers.is_empty():
			return
		var p: Vector2i = empties[rng.randi_range(0, empties.size() - 1)]
		grid[p.y][p.x] = int(tiers[rng.randi_range(0, tiers.size() - 1)])
		melt[p.y][p.x] = _clock_for(int(grid[p.y][p.x]))
		anim["%d,%d" % [p.x, p.y]] = 0.0
		_say("Snowfall brings a match")
	else:
		var lowest := Vector2i(-1, -1)
		var lowest_tier := 99
		for y in ROWS:
			for x in COLS:
				var t: int = grid[y][x]
				if t >= 1 and t < lowest_tier:
					lowest_tier = t
					lowest = Vector2i(x, y)
		if lowest.x >= 0:
			grid[lowest.y][lowest.x] = EMPTY
			melt[lowest.y][lowest.x] = 0
			burst(_center(lowest), Color(0.55, 0.80, 1.0), 14, 200.0)
			_below_popup("Camp thawed a block clear", Color(1.0, 0.80, 0.55))
			_spawn_snow()

func _cold_snap() -> void:
	if snaps <= 0:
		sfx("fail", 1.1)
		buzz(18)
		_say("No cold snaps left - merge!")
		return
	popup_slot = 0
	snaps -= 1
	for y in ROWS:
		for x in COLS:
			if int(grid[y][x]) >= 1:
				melt[y][x] = _clock_for(int(grid[y][x]))
				burst(_center(Vector2i(x, y)), Color(0.80, 0.95, 1.0),
					5, 140.0)
	sfx("success", 1.2)
	buzz(35)
	do_shake(3.0)
	_below_popup("Cold snap! All clocks refilled", accent())
	_say("Camp refrozen solid")

func _light_aurora(at: Vector2i) -> void:
	grid[at.y][at.x] = EMPTY
	melt[at.y][at.x] = 0
	crystals += 1
	aurora_rings.append({"pos": _center(at), "t": 0.0})
	burst(_center(at), accent2(), 34, 360.0)
	burst(_center(at), Color(0.65, 0.85, 1.0), 22, 280.0)
	add_score(800, _center(at), accent2())
	_below_popup("The aurora lights the camp! %d/%d"
		% [crystals, crystal_goal], accent2())
	sfx("success", 0.95)
	sfx("collect", 1.15)
	buzz(45)
	do_shake(5.0)
	_say("Aurora lit over camp")

func _check_end() -> void:
	if state == ST_OVER or ended:
		return
	if crystals >= crystal_goal:
		ended = true
		add_score(maxi(0, merges_left * 15),
			Vector2(W() / 2, origin.y + cell * ROWS + 48
			+ popup_slot * 62), accent())
		game_over(true, "The aurora dances over Glacier Merge Camp! %d crystal%s lit with %d merges to spare."
			% [crystals, "s" if crystals > 1 else "", merges_left])
	elif merges_left <= 0:
		ended = true
		game_over(false, "The thaw won this time. You lit %d of %d aurora crystals - chain merges to refill clocks and save cold snaps for the big blocks."
			% [crystals, crystal_goal])

func tick_game(delta: float) -> void:
	busy = maxf(0.0, busy - delta)
	msg_t = maxf(0.0, msg_t - delta)
	var done: Array = []
	for k in anim.keys():
		anim[k] = float(anim[k]) + delta * 3.2
		if float(anim[k]) >= 1.0:
			done.append(k)
	for k2 in done:
		anim.erase(k2)
	var i := aurora_rings.size() - 1
	while i >= 0:
		var r: Dictionary = aurora_rings[i]
		r["t"] = float(r["t"]) + delta
		if float(r["t"]) > 1.1:
			aurora_rings.remove_at(i)
		i -= 1

func hud_text() -> String:
	return "Lv%d Crystal %d/%d" % [level, crystals, crystal_goal]

func _draw_block(c: Control, ctr: Vector2, tier: int, s: float) -> void:
	# s = half-size of the block art; bigger tiers loom larger
	var colr: Color = tier_cols[tier]
	var grow := 0.55 + float(tier) * 0.09
	var r := s * grow
	if tier >= TOP_TIER:
		var glow := 0.30 + sin(time_alive * 3.2 + ctr.x * 0.02) * 0.12
		c.draw_circle(ctr, r * 1.45, Color(accent2(), glow))
	match tier:
		1: # snowball
			c.draw_circle(ctr, r, colr)
			c.draw_arc(ctr, r, 0, TAU, 32, colr.darkened(0.18), 3.0, true)
			c.draw_circle(ctr + Vector2(-r * 0.3, -r * 0.35), r * 0.28,
				Color(1, 1, 1))
		2: # ice cube
			rrect(c, Rect2(ctr - Vector2(r, r) * 0.92,
				Vector2(r, r) * 1.84), int(r * 0.30), colr,
				colr.darkened(0.25), 3)
			c.draw_line(ctr + Vector2(-r * 0.6, -r * 0.2),
				ctr + Vector2(r * 0.1, r * 0.5),
				Color(1, 1, 1, 0.65), 4.0, true)
			c.draw_line(ctr + Vector2(r * 0.2, -r * 0.65),
				ctr + Vector2(r * 0.65, r * 0.1),
				Color(1, 1, 1, 0.5), 4.0, true)
		3, 4: # ice block / glacier chunk: faceted slab
			var pts := PackedVector2Array([
				ctr + Vector2(-r, r * 0.75), ctr + Vector2(-r * 0.8, -r * 0.55),
				ctr + Vector2(-r * 0.15, -r), ctr + Vector2(r * 0.7, -r * 0.7),
				ctr + Vector2(r, r * 0.75)])
			c.draw_polygon(pts, PackedColorArray([colr]))
			c.draw_polygon(PackedVector2Array([
				ctr + Vector2(-r * 0.15, -r), ctr + Vector2(r * 0.7, -r * 0.7),
				ctr + Vector2(r * 0.25, r * 0.75),
				ctr + Vector2(-r * 0.35, r * 0.75)]),
				PackedColorArray([colr.lightened(0.25)]))
			c.draw_line(ctr + Vector2(-r * 0.7, r * 0.2),
				ctr + Vector2(-r * 0.1, -r * 0.4),
				Color(1, 1, 1, 0.6), 4.0, true)
			if tier == 4:
				c.draw_polygon(PackedVector2Array([
					ctr + Vector2(-r * 0.15, -r), ctr + Vector2(r * 0.18, -r * 0.72),
					ctr + Vector2(-r * 0.45, -r * 0.68)]),
					PackedColorArray([Color(1, 1, 1)]))
		5: # iceberg with a waterline
			c.draw_polygon(PackedVector2Array([
				ctr + Vector2(-r, r * 0.25), ctr + Vector2(-r * 0.55, -r * 0.8),
				ctr + Vector2(0, -r), ctr + Vector2(r * 0.6, -r * 0.65),
				ctr + Vector2(r, r * 0.25)]), PackedColorArray([colr]))
			c.draw_polygon(PackedVector2Array([
				ctr + Vector2(-r, r * 0.25), ctr + Vector2(r, r * 0.25),
				ctr + Vector2(r * 0.45, r), ctr + Vector2(-r * 0.45, r)]),
				PackedColorArray([colr.darkened(0.22)]))
			c.draw_polygon(PackedVector2Array([
				ctr + Vector2(0, -r), ctr + Vector2(r * 0.6, -r * 0.65),
				ctr + Vector2(r * 0.15, r * 0.25),
				ctr + Vector2(-r * 0.3, r * 0.25)]),
				PackedColorArray([colr.lightened(0.28)]))
			c.draw_line(ctr + Vector2(-r, r * 0.25),
				ctr + Vector2(r, r * 0.25), Color(1, 1, 1, 0.8), 4.0, true)
		_: # aurora crystal
			c.draw_polygon(PackedVector2Array([
				ctr + Vector2(0, -r * 1.05), ctr + Vector2(r * 0.62, -r * 0.25),
				ctr + Vector2(r * 0.4, r * 0.9), ctr + Vector2(-r * 0.4, r * 0.9),
				ctr + Vector2(-r * 0.62, -r * 0.25)]),
				PackedColorArray([colr]))
			c.draw_polygon(PackedVector2Array([
				ctr + Vector2(0, -r * 1.05), ctr + Vector2(r * 0.3, -r * 0.2),
				ctr + Vector2(0, r * 0.9), ctr + Vector2(-r * 0.3, -r * 0.2)]),
				PackedColorArray([colr.lightened(0.30)]))
			for i in 4:
				var a2 := time_alive * 1.6 + float(i) * TAU / 4.0
				var spp := ctr + Vector2(cos(a2), sin(a2) * 0.6) * r * 1.3
				c.draw_polygon(star_points(spp, r * 0.20, r * 0.09),
					PackedColorArray([Color(0.85, 1.0, 0.90, 0.95)]))

func draw_game(c: Control) -> void:
	_layout()
	# camp card: crystal progress + merges + cold-snap button
	rrect(c, Rect2(28, 96, W() - 56, 168), 26, panel_col(),
		Color(1, 1, 1, 0.22), 2)
	_draw_block(c, Vector2(88, 182), TOP_TIER, 40.0)
	dtext(c, "Light the aurora", Vector2(W() / 2 - 64, 138), 33, ink())
	var frac := clampf(float(crystals) / float(crystal_goal), 0.0, 1.0)
	rrect(c, Rect2(156, 164, W() - 392, 26), 13, Color(0, 0, 0, 0.45))
	if frac > 0.0:
		rrect(c, Rect2(156, 164, (W() - 392) * frac, 26), 13, accent2())
	dtext(c, "%d / %d crystals" % [crystals, crystal_goal],
		Vector2(W() / 2 - 40, 222), 29, accent2())
	dtext(c, "Merges %d" % merges_left, Vector2(W() - 120, 122), 29,
		Color(1, 0.6, 0.55) if merges_left <= 8 else ink())
	var snap_col := Color(0.10, 0.42, 0.72) if snaps > 0 \
		else Color(0.30, 0.36, 0.48)
	rrect(c, snap_rect, 24, snap_col, Color(1, 1, 1, 0.55), 3)
	dtext(c, "Cold Snap x%d" % snaps, snap_rect.get_center(), 25,
		Color(1, 1, 1) if snaps > 0 else Color(1, 1, 1, 0.80))
	# the glacier shelf: icy cells under falling snow
	rrect(c, Rect2(origin - Vector2(14, 14),
		Vector2(cell * COLS + 28, cell * ROWS + 28)), 28,
		Color(0.10, 0.22, 0.40, 0.94), Color(1, 1, 1, 0.20), 2)
	for i in 22:
		var sx := origin.x + fmod(float(i * 167) + time_alive * 18.0,
			cell * COLS)
		var sy := origin.y + fmod(float(i * 197) + time_alive * 46.0,
			cell * ROWS)
		c.draw_circle(Vector2(sx, sy), 3.0, Color(1, 1, 1, 0.45))
	for y in ROWS:
		for x in COLS:
			var p := Vector2i(x, y)
			var ctr := _center(p)
			var tile_rect := Rect2(origin + Vector2(x * cell + 5, y * cell + 5),
				Vector2(cell - 10, cell - 10))
			rrect(c, tile_rect, 20,
				Color(0.16, 0.34, 0.58) if (x + y) % 2 == 0
				else Color(0.13, 0.29, 0.51))
			var kind: int = grid[y][x]
			if kind == EMPTY:
				c.draw_arc(ctr, cell * 0.15, 0, TAU, 28,
					Color(1, 1, 1, 0.16), 3.0, true)
			else:
				if selected == p:
					var pulse := 1.0 + sin(time_alive * 7.0) * 0.03
					rrect(c, Rect2(ctr - Vector2(cell, cell) * 0.49 * pulse,
						Vector2(cell, cell) * 0.98 * pulse), 20,
						Color(1, 0.85, 0.35, 0.32), Color(1, 0.85, 0.35), 4)
				elif selected.x >= 0 \
						and int(grid[selected.y][selected.x]) == kind:
					var glow := 0.55 + sin(time_alive * 6.0) * 0.30
					rrect(c, tile_rect, 20, Color(0.50, 1.0, 0.85, 0.14),
						Color(0.50, 1.0, 0.85, glow), 4)
				var pop := float(anim.get("%d,%d" % [x, y], 1.0))
				var scale := 0.55 + 0.45 * pop \
					+ (0.14 * sin(pop * PI) if pop < 1.0 else 0.0)
				var draw_ctr := ctr - Vector2(0, cell * 0.10)
				if dragging and selected == p:
					draw_ctr = drag_pos - Vector2(0, cell * 0.10)
				_draw_block(c, draw_ctr, kind, cell * 0.34 * scale)
				dtext(c, tier_short[kind], ctr + Vector2(0, cell * 0.34),
					22, tier_cols[kind].lightened(0.65), false)
				# melt clock bar: blue and long is safe, orange is thawing
				var mfrac := clampf(float(melt[y][x]) / float(_clock_for(kind)),
					0.0, 1.0)
				var bar := Rect2(ctr + Vector2(-cell * 0.34, cell * 0.42),
					Vector2(cell * 0.68, 9))
				rrect(c, bar, 5, Color(0, 0, 0, 0.45))
				if mfrac > 0.0:
					var bar_col := Color(0.45, 0.85, 1.0)
					if int(melt[y][x]) <= 2:
						bar_col = Color(1.0, 0.55, 0.35)
					elif int(melt[y][x]) <= 4:
						bar_col = Color(1.0, 0.82, 0.45)
					rrect(c, Rect2(bar.position,
						Vector2(bar.size.x * mfrac, bar.size.y)), 5, bar_col)
				if int(melt[y][x]) <= 2:
					# drips warn that this block thaws soon
					var drip := fmod(time_alive * 1.4 + float(x * 3 + y),
						1.0)
					c.draw_circle(ctr + Vector2(cell * 0.30,
						cell * 0.18 + drip * cell * 0.22), 4.5,
						Color(0.65, 0.88, 1.0, 0.9 - drip * 0.6))
	for r in aurora_rings:
		var rd: Dictionary = r
		var t := float(rd["t"])
		var rp: Vector2 = rd["pos"]
		c.draw_arc(rp, 30.0 + t * 260.0, 0, TAU, 44,
			Color(accent2(), clampf(0.85 - t * 0.75, 0.0, 0.85)), 6.0, true)
		c.draw_arc(rp, 16.0 + t * 170.0, 0, TAU, 40,
			Color(0.65, 0.85, 1.0, clampf(0.70 - t * 0.62, 0.0, 0.70)), 4.0, true)
	# tier ladder under the shelf, tents at the camp corners
	var below := origin.y + cell * ROWS
	for side in [-1.0, 1.0]:
		var tent := Vector2(W() / 2 + side * (W() / 2 - 50.0), below + 92.0)
		c.draw_polygon(PackedVector2Array([tent + Vector2(-36, 28),
			tent + Vector2(0, -32), tent + Vector2(36, 28)]),
			PackedColorArray([Color(0.92, 0.55, 0.28)]))
		c.draw_polygon(PackedVector2Array([tent + Vector2(-13, 28),
			tent + Vector2(0, -4), tent + Vector2(13, 28)]),
			PackedColorArray([Color(0.35, 0.20, 0.12)]))
		c.draw_circle(tent + Vector2(0, 16), 5.0,
			Color(1.0, 0.85, 0.45))
	var ladder_y := below + 176.0
	for tier in range(1, TOP_TIER + 1):
		var lx := W() / 2.0 + (float(tier) - 3.5) * 104.0
		_draw_block(c, Vector2(lx, ladder_y), tier, 34.0)
		dtext(c, tier_short[tier], Vector2(lx, ladder_y + 52.0), 22,
			tier_cols[tier].lightened(0.45), false)
		if tier < TOP_TIER:
			dtext(c, "›", Vector2(lx + 52.0, ladder_y), 32,
				Color(1, 1, 1, 0.55))
	var line := msg if msg_t > 0.0 else "Merge before the thaw ticks"
	dtext(c, line, Vector2(W() / 2, below + 262.0), 27,
		Color(1, 1, 1, 0.92), false)

func selftest_step(i: int) -> void:
	if i % 22 != 0 or busy > 0.0:
		return
	_layout()
	# bot: spend a cold snap when several big blocks are about to
	# thaw, otherwise merge the highest pair whose clocks are
	# shortest, so progress stays frozen like a careful camper
	var critical := 0
	for y in ROWS:
		for x in COLS:
			if int(grid[y][x]) >= 3 and int(melt[y][x]) <= 1:
				critical += 1
	if critical >= 3 and snaps > 0:
		_cold_snap()
		return
	var best_a := Vector2i(-1, -1)
	var best_b := Vector2i(-1, -1)
	var best_value := -100000
	for tier in range(TOP_TIER, 0, -1):
		var spots: Array = []
		for y in ROWS:
			for x in COLS:
				if int(grid[y][x]) == tier:
					spots.append(Vector2i(x, y))
		for si in spots.size():
			for sj in range(si + 1, spots.size()):
				var a: Vector2i = spots[si]
				var b: Vector2i = spots[sj]
				var urgency := (_clock_for(tier) - int(melt[a.y][a.x])) \
					+ (_clock_for(tier) - int(melt[b.y][b.x]))
				var value := tier * 100 + urgency * 4
				if value > best_value:
					best_value = value
					best_a = a
					best_b = b
		if best_a.x >= 0:
			break
	if best_a.x >= 0:
		selected = Vector2i(-1, -1)
		press(_center(best_a))
		press(_center(best_b))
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
		press(_center(from))
		press(_center(empties[0]))

# Menu motif (extracted verbatim from core draw_menu_art, "glaciermerge" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	center.y += 18
	# glacier camp panel: aurora ribbons over ice peaks,
	# tents on the shelf, blocks climbing to a crystal
	var gmc_panel := Rect2(center + Vector2(-196, -152),
		Vector2(392, 304))
	rrect(c, gmc_panel, 30, Color(0.07, 0.16, 0.34))
	for gmc_k in 26:
		var gmc_sx: float = -180.0 + fmod(float(gmc_k * 67), 360.0)
		var gmc_sy: float = -140.0 + fmod(float(gmc_k * 41), 120.0)
		c.draw_circle(center + Vector2(gmc_sx, gmc_sy), 2.6,
			Color(1, 1, 1, 0.75))
	# aurora ribbons
	for gmc_band in 3:
		var gmc_pts := PackedVector2Array()
		for gmc_k2 in 25:
			var gmc_fx: float = float(gmc_k2) / 24.0
			gmc_pts.append(center + Vector2(
				-196.0 + gmc_fx * 392.0,
				-118.0 + float(gmc_band) * 26.0
				+ sin(gmc_fx * PI * 2.2 + time_alive * 0.8
				+ float(gmc_band)) * 18.0))
		var gmc_acol: Color = accent2() if gmc_band != 1 \
			else accent()
		gmc_acol.a = 0.55 - float(gmc_band) * 0.13
		c.draw_polyline(gmc_pts, gmc_acol, 15.0, true)
	# ice peaks
	var gmc_peaks: Array = [
		[Vector2(-196, 46), Vector2(-118, -66), Vector2(-38, 46)],
		[Vector2(-70, 46), Vector2(22, -92), Vector2(116, 46)],
		[Vector2(72, 46), Vector2(142, -52), Vector2(196, 46)]]
	for gmc_pk in gmc_peaks:
		var gmc_tri := PackedVector2Array()
		for gmc_v in gmc_pk:
			gmc_tri.append(center + (gmc_v as Vector2))
		c.draw_polygon(gmc_tri,
			PackedColorArray([Color(0.42, 0.68, 0.94)]))
		var gmc_apex: Vector2 = center + (gmc_pk[1] as Vector2)
		c.draw_polygon(PackedVector2Array([
			gmc_apex, gmc_apex + Vector2(-24, 34),
			gmc_apex + Vector2(24, 34)]),
			PackedColorArray([Color(0.94, 0.98, 1.0)]))
	# glacier shelf
	rrect(c, Rect2(center + Vector2(-192, 40), Vector2(384, 108)),
		24, Color(0.78, 0.90, 1.0))
	rrect(c, Rect2(center + Vector2(-192, 40), Vector2(384, 30)),
		14, Color(0.92, 0.97, 1.0))
	for gmc_k3 in 4:
		var gmc_cx: float = -150.0 + float(gmc_k3) * 96.0
		c.draw_line(center + Vector2(gmc_cx, 84),
			center + Vector2(gmc_cx + 34.0, 118),
			Color(0.55, 0.78, 0.96), 4.0, true)
	# camp tents at the shelf corners
	for gmc_side in [-1.0, 1.0]:
		var gmc_tent: Vector2 = center + Vector2(
			gmc_side * 148.0, 96.0)
		c.draw_polygon(PackedVector2Array([
			gmc_tent + Vector2(-42, 34), gmc_tent + Vector2(0, -36),
			gmc_tent + Vector2(42, 34)]),
			PackedColorArray([Color(0.92, 0.55, 0.28)]))
		c.draw_polygon(PackedVector2Array([
			gmc_tent + Vector2(-15, 34), gmc_tent + Vector2(0, -4),
			gmc_tent + Vector2(15, 34)]),
			PackedColorArray([Color(0.35, 0.20, 0.12)]))
		c.draw_circle(gmc_tent + Vector2(0, 20), 6.0,
			Color(1.0, 0.85, 0.45))
	# merging blocks climbing to the aurora crystal
	var gmc_blocks: Array = [
		[Vector2(-72, 104), 24.0, Color(0.94, 0.97, 1.0)],
		[Vector2(-24, 100), 30.0, Color(0.45, 0.78, 0.98)],
		[Vector2(28, 92), 38.0, Color(0.20, 0.48, 0.90)]]
	for gmc_b in gmc_blocks:
		var gmc_bp: Vector2 = center + (gmc_b[0] as Vector2)
		var gmc_br: float = float(gmc_b[1])
		var gmc_bc: Color = gmc_b[2]
		rrect(c, Rect2(gmc_bp - Vector2(gmc_br, gmc_br),
			Vector2(gmc_br, gmc_br) * 2.0), int(gmc_br * 0.34),
			gmc_bc, gmc_bc.darkened(0.25), 3)
		c.draw_line(gmc_bp + Vector2(-gmc_br * 0.55, -gmc_br * 0.2),
			gmc_bp + Vector2(gmc_br * 0.1, gmc_br * 0.5),
			Color(1, 1, 1, 0.65), 4.0, true)
		# melt clock bar under each block, one nearly thawed
		var gmc_frac: float = 0.85 if gmc_br < 30.0 else 0.22
		rrect(c, Rect2(gmc_bp + Vector2(-gmc_br, gmc_br + 8.0),
			Vector2(gmc_br * 2.0, 8)), 4, Color(0.10, 0.22, 0.40))
		rrect(c, Rect2(gmc_bp + Vector2(-gmc_br, gmc_br + 8.0),
			Vector2(gmc_br * 2.0 * gmc_frac, 8)), 4,
			Color(0.45, 0.85, 1.0) if gmc_frac > 0.5
			else Color(1.0, 0.55, 0.35))
	var gmc_drip: float = fmod(time_alive * 1.3, 1.0)
	c.draw_circle(center + Vector2(62, 116.0 + gmc_drip * 22.0),
		5.0, Color(0.45, 0.75, 1.0, 0.95 - gmc_drip * 0.6))
	# the aurora crystal, glowing above the shelf
	var gmc_crys: Vector2 = center + Vector2(88, 6)
	var gmc_glow: float = 0.36 + sin(time_alive * 3.2) * 0.14
	c.draw_circle(gmc_crys, 56.0, Color(accent2(), gmc_glow))
	c.draw_polygon(PackedVector2Array([
		gmc_crys + Vector2(0, -52), gmc_crys + Vector2(31, -12),
		gmc_crys + Vector2(20, 46), gmc_crys + Vector2(-20, 46),
		gmc_crys + Vector2(-31, -12)]),
		PackedColorArray([accent2()]))
	c.draw_polygon(PackedVector2Array([
		gmc_crys + Vector2(0, -52), gmc_crys + Vector2(15, -10),
		gmc_crys + Vector2(0, 46), gmc_crys + Vector2(-15, -10)]),
		PackedColorArray([accent2().lightened(0.32)]))
	for gmc_k4 in 4:
		var gmc_a2: float = time_alive * 1.6 \
			+ float(gmc_k4) * TAU / 4.0
		c.draw_polygon(star_points(gmc_crys
			+ Vector2(cos(gmc_a2), sin(gmc_a2) * 0.6) * 62.0,
			11.0, 5.0), PackedColorArray([Color(0.85, 1.0, 0.90)]))
	rrect(c, gmc_panel, 30, Color(0, 0, 0, 0),
		Color(0.30, 0.55, 0.85), 8)
