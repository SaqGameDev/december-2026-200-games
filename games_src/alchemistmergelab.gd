# Alchemist Merge Lab — slide-and-merge potions from vial to Philosopher's
# Stone. Merges can fizzle into unstable brews: merge them again before
# their countdown ends or they explode, clearing a neighbouring cell and
# costing score. Undo, transmute and vanish tools help you survive.
extends "res://scripts/core.gd"

const N := 5
const MAX_TIER := 10
const TOOL_NONE := 0
const TOOL_TRANSMUTE := 1
const TOOL_VANISH := 2

var board: Array = []        # board[y][x] tier 0=empty, 1..10
var unstable: Array = []     # unstable[y][x] moves left before it explodes, 0=stable
var cell: float = 129.0
var origin := Vector2.ZERO
var swipe_start := Vector2.ZERO
var swiping: bool = false
var undo_left: int = 3
var transmute_left: int = 2
var vanish_left: int = 2
var tool_mode: int = TOOL_NONE
var prev_board: Array = []
var prev_unstable: Array = []
var prev_score: int = 0
var prev_best: int = 1
var best_tier: int = 1
var goal_tier: int = 7
var target_score: int = 2200
var tier_announced: bool = false
var moves_made: int = 0
var anim: Dictionary = {}    # "x,y" -> pop scale timer
var tier_names := ["", "Vial", "Flask", "Tonic", "Potion", "Elixir",
	"Essence", "Catalyst", "Ambrosia", "Panacea", "Stone"]
var tier_full := ["", "Vial", "Flask", "Tonic", "Potion", "Elixir",
	"Essence", "Catalyst", "Ambrosia", "Panacea", "Philosopher's Stone"]
var tier_cols: Array[Color] = [Color(0, 0, 0, 0), Color(0.35, 0.85, 0.95),
	Color(0.40, 0.90, 0.45), Color(0.75, 0.92, 0.30), Color(1.0, 0.78, 0.25),
	Color(1.0, 0.55, 0.25), Color(1.0, 0.42, 0.62), Color(0.72, 0.45, 1.0),
	Color(0.40, 0.55, 1.0), Color(0.95, 0.85, 0.35), Color(1.0, 0.95, 0.75)]

func game_config() -> Dictionary:
	return {
		"title": "Alchemist Merge Lab",
		"subtitle": "Merge potions. Mind the unstable brews.",
		"howto": "Swipe to slide every potion. Two matching potions merge into the next brew: Vial, Flask, Tonic, Potion, Elixir and beyond, up to the Philosopher's Stone.\n\nReach the goal brew and the score target to complete the level. If the bench fills up with no merges left, the experiment ends.\n\nBeware: merges can fizzle into unstable brews with a countdown. Merge an unstable brew again to stabilise it for bonus points — if the countdown runs out it explodes, clearing a neighbouring potion and costing you score.\n\nTools refill each level: Undo rewinds a move, Transmute raises one potion a tier and stabilises it, Vanish removes one potion.",
		"hint": "Swipe to slide and merge potions",
		"motif": "flask",
		"has_levels": true,
		"bg_top": Color(0.106, 0.063, 0.20), "bg_bot": Color(0.20, 0.102, 0.322),
		"accent": Color(0.180, 0.902, 0.573), "accent2": Color(1.0, 0.722, 0.302),
		"panel": Color(0.15, 0.10, 0.28, 0.94),
	}

func _layout() -> void:
	cell = minf((720.0 - 72.0) / N, 150.0)
	origin = Vector2((720.0 - cell * N) / 2.0, 312.0)

func reset_game() -> void:
	_layout()
	board.clear()
	unstable.clear()
	for y in N:
		var row: Array = []
		var urow: Array = []
		for x in N:
			row.append(0)
			urow.append(0)
		board.append(row)
		unstable.append(urow)
	goal_tier = mini(6 + (level + 1) / 2, MAX_TIER)
	target_score = 1600 + mini(level, 12) * 600  # bound at L12 value: score is farmable, but levels run past 25 (Pass 10)
	best_tier = 1
	tier_announced = false
	moves_made = 0
	undo_left = 3
	transmute_left = 2
	vanish_left = 2
	tool_mode = TOOL_NONE
	prev_board.clear()
	prev_unstable.clear()
	anim.clear()
	_spawn()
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
	unstable[p.y][p.x] = 0
	anim["%d,%d" % [p.x, p.y]] = 0.0

func _copy_grid(src: Array) -> Array:
	var out: Array = []
	for row in src:
		out.append((row as Array).duplicate())
	return out

func _center(p: Vector2i) -> Vector2:
	return origin + Vector2((p.x + 0.5) * cell, (p.y + 0.5) * cell)

func _tool_rect(i: int) -> Rect2:
	var bw := (720.0 - 72.0 - 32.0) / 3.0
	return Rect2(36.0 + float(i) * (bw + 16.0), origin.y + cell * N + 36.0, bw, 84.0)

func press(pos: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 4 viewport
	# tool buttons (drawn, hit-tested here)
	for i in 3:
		if _tool_rect(i).has_point(pos):
			_press_tool(i)
			return
	if tool_mode != TOOL_NONE:
		var lx := int(floor((pos.x - origin.x) / cell))
		var ly := int(floor((pos.y - origin.y) / cell))
		if lx >= 0 and ly >= 0 and lx < N and ly < N and board[ly][lx] > 0:
			_apply_tool(Vector2i(lx, ly))
		else:
			tool_mode = TOOL_NONE
			sfx("tap", 0.8)
		return
	swipe_start = pos
	swiping = true

func _press_tool(i: int) -> void:
	if i == 0: # undo
		if undo_left > 0 and not prev_board.is_empty():
			board = _copy_grid(prev_board)
			unstable = _copy_grid(prev_unstable)
			score = prev_score
			best_tier = prev_best
			undo_left -= 1
			prev_board.clear()
			prev_unstable.clear()
			tool_mode = TOOL_NONE
			sfx("select")
			popup(Vector2(720.0 / 2, origin.y - 34), "Move undone", accent())
		else:
			sfx("fail", 1.2)
	elif i == 1: # transmute
		if transmute_left > 0:
			tool_mode = TOOL_NONE if tool_mode == TOOL_TRANSMUTE else TOOL_TRANSMUTE
			sfx("tap")
			if tool_mode == TOOL_TRANSMUTE:
				popup(Vector2(720.0 / 2, origin.y - 34), "Tap a potion to transmute it up a tier", accent())
		else:
			sfx("fail", 1.2)
	else: # vanish
		if vanish_left > 0:
			tool_mode = TOOL_NONE if tool_mode == TOOL_VANISH else TOOL_VANISH
			sfx("tap")
			if tool_mode == TOOL_VANISH:
				popup(Vector2(720.0 / 2, origin.y - 34), "Tap a potion to vanish it", accent())
		else:
			sfx("fail", 1.2)

func _apply_tool(p: Vector2i) -> void:
	if tool_mode == TOOL_TRANSMUTE:
		if int(board[p.y][p.x]) >= MAX_TIER:
			sfx("fail", 1.2)
			popup(_center(p), "Already perfect!", accent2())
			return
		board[p.y][p.x] = int(board[p.y][p.x]) + 1
		unstable[p.y][p.x] = 0
		best_tier = maxi(best_tier, int(board[p.y][p.x]))
		transmute_left -= 1
		anim["%d,%d" % [p.x, p.y]] = 0.0
		burst(_center(p), tier_cols[int(board[p.y][p.x])], 22, 280.0)
		add_score(100, _center(p), accent())
		sfx("levelup", 1.1)
		popup(_center(p) - Vector2(0, 52), "Transmuted: %s!" % tier_names[int(board[p.y][p.x])], accent())
	else:
		burst(_center(p), Color(0.80, 0.70, 1.0), 20, 260.0)
		board[p.y][p.x] = 0
		unstable[p.y][p.x] = 0
		vanish_left -= 1
		sfx("collect")
		popup(_center(p), "Vanished!", Color(0.80, 0.70, 1.0))
	tool_mode = TOOL_NONE
	_check_end()

func drag(pos: Vector2, _rel: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 4 viewport
	if not swiping:
		return
	var d := pos - swipe_start
	if d.length() > 52.0:
		swiping = false
		if absf(d.x) > absf(d.y):
			_move(Vector2i(1 if d.x > 0 else -1, 0))
		else:
			_move(Vector2i(0, 1 if d.y > 0 else -1))

func release(_pos: Vector2) -> void:
	swiping = false

func _fizzle_chance(new_tier: int) -> float:
	if new_tier < 3:
		return 0.0
	return minf(0.14 + float(new_tier) * 0.035 + float(level) * 0.012, 0.48)

func _move(dirv: Vector2i) -> void:
	prev_board = _copy_grid(board)
	prev_unstable = _copy_grid(unstable)
	prev_score = score
	prev_best = best_tier
	var moved := false
	var gained := 0
	var xs: Array = [0, 1, 2, 3, 4]
	var ys: Array = [0, 1, 2, 3, 4]
	if dirv.x == 1:
		xs.reverse()
	if dirv.y == 1:
		ys.reverse()
	var merged_this: Dictionary = {}
	var fresh_unstable: Dictionary = {}
	for y in ys:
		for x in xs:
			var tier: int = board[y][x]
			if tier == 0:
				continue
			var timer: int = unstable[y][x]
			var cx: int = x
			var cy: int = y
			while true:
				var nx: int = cx + dirv.x
				var ny: int = cy + dirv.y
				if nx < 0 or ny < 0 or nx >= N or ny >= N:
					break
				if board[ny][nx] == 0:
					board[ny][nx] = tier
					unstable[ny][nx] = timer
					board[cy][cx] = 0
					unstable[cy][cx] = 0
					cx = nx
					cy = ny
					moved = true
				elif board[ny][nx] == tier and tier < MAX_TIER and not merged_this.has("%d,%d" % [nx, ny]):
					var new_tier := tier + 1
					var was_unstable := timer > 0 or int(unstable[ny][nx]) > 0
					board[ny][nx] = new_tier
					board[cy][cx] = 0
					unstable[cy][cx] = 0
					merged_this["%d,%d" % [nx, ny]] = true
					anim["%d,%d" % [nx, ny]] = 0.0
					best_tier = maxi(best_tier, new_tier)
					var pts := int(pow(2.0, new_tier)) * 10
					if was_unstable:
						# merging an unstable brew stabilises it, with a bonus
						unstable[ny][nx] = 0
						pts += 60 * new_tier
						popup(_center(Vector2i(nx, ny)) - Vector2(0, 54), "Stabilised!", accent())
						sfx("success", 1.1)
					elif rng.randf() < _fizzle_chance(new_tier):
						unstable[ny][nx] = 4
						fresh_unstable["%d,%d" % [nx, ny]] = true
						popup(_center(Vector2i(nx, ny)) - Vector2(0, 54), "UNSTABLE!", Color(1.0, 0.45, 0.40))
						sfx("hit", 1.25)
						buzz(30)
					else:
						unstable[ny][nx] = 0
					gained += pts
					burst(_center(Vector2i(nx, ny)), tier_cols[new_tier], 14, 240.0)
					moved = true
					break
				else:
					break
	if not moved:
		prev_board.clear()
		prev_unstable.clear()
		sfx("tap", 0.75)
		_check_end()
		return
	moves_made += 1
	if gained > 0:
		add_score(gained, Vector2(720.0 / 2, origin.y - 40), accent2())
		sfx("merge", 0.9 + mini(best_tier, 9) * 0.05)
	else:
		sfx("tap", 1.05)
	_tick_unstable(fresh_unstable)
	_spawn()
	_check_end()

# Countdowns tick once per successful move; expired brews explode,
# clearing themselves and one neighbouring potion, and costing score.
func _tick_unstable(fresh: Dictionary) -> void:
	var expired: Array = []
	for y in N:
		for x in N:
			var t: int = unstable[y][x]
			if t > 0 and not fresh.has("%d,%d" % [x, y]):
				t -= 1
				unstable[y][x] = t
				if t <= 0 and board[y][x] > 0:
					expired.append(Vector2i(x, y))
	for p_v in expired:
		var p: Vector2i = p_v
		if board[p.y][p.x] == 0:
			continue # already cleared by an earlier blast
		burst(_center(p), Color(1.0, 0.55, 0.30), 34, 380.0)
		burst(_center(p), Color(1.0, 0.85, 0.40), 18, 280.0)
		board[p.y][p.x] = 0
		unstable[p.y][p.x] = 0
		# the blast clears one neighbouring cell too
		var victims: Array = []
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var nx: int = p.x + d.x
			var ny: int = p.y + d.y
			if nx >= 0 and ny >= 0 and nx < N and ny < N and board[ny][nx] > 0:
				victims.append(Vector2i(nx, ny))
		if not victims.is_empty():
			var v: Vector2i = victims[rng.randi_range(0, victims.size() - 1)]
			burst(_center(v), tier_cols[int(board[v.y][v.x])], 16, 260.0)
			board[v.y][v.x] = 0
			unstable[v.y][v.x] = 0
		add_score(-150, _center(p), Color(1.0, 0.50, 0.45))
		popup(_center(p) - Vector2(0, 58), "BOOM!", Color(1.0, 0.55, 0.40))
		sfx("hit", 0.7)
		buzz(70)
		do_shake(10.0)

func _any_merge() -> bool:
	for y in N:
		for x in N:
			var t: int = board[y][x]
			if t == 0 or t >= MAX_TIER:
				continue
			if x + 1 < N and board[y][x + 1] == t:
				return true
			if y + 1 < N and board[y + 1][x] == t:
				return true
	return false

func _unstable_count() -> int:
	var n := 0
	for y in N:
		for x in N:
			if unstable[y][x] > 0:
				n += 1
	return n

func _check_end() -> void:
	if state == ST_OVER:
		return
	if best_tier >= goal_tier and not tier_announced:
		tier_announced = true
		if score < target_score:
			popup(Vector2(720.0 / 2, 250), "%s brewed! Now reach %d points." % [tier_full[goal_tier], target_score], accent())
	if best_tier >= goal_tier and score >= target_score:
		add_score(500, Vector2(720.0 / 2, 250), accent())
		game_over(true, "You brewed the %s in %d moves." % [tier_full[goal_tier], moves_made])
	elif _empty_cells().is_empty() and not _any_merge():
		game_over(false, "The bench is full. Best brew: %s (goal: %s)." % [tier_full[best_tier], tier_full[goal_tier]])

func tick_game(delta: float) -> void:
	for k in anim.keys():
		anim[k] = float(anim[k]) + delta * 4.2
		if float(anim[k]) >= 1.0:
			anim.erase(k)

func hud_text() -> String:
	return "Level %d" % level

func _draw_bottle(c: Control, center: Vector2, tier: int, s: float, timer: int) -> void:
	var colr: Color = tier_cols[tier]
	var w := s * minf(0.52 + float(tier) * 0.045, 0.92)
	var h := s * minf(0.78 + float(tier) * 0.035, 1.08)
	var top := center.y - h * 0.5
	var bot := center.y + h * 0.5
	var neck_w := w * 0.34
	var shoulder := top + h * 0.30
	# liquid, level rising with tier
	var level_frac := 0.38 + float(tier) * 0.055
	var liquid_top := bot - h * 0.62 * level_frac
	var wobble := sin(time_alive * (6.0 if timer > 0 else 2.0) + float(tier)) * 2.5
	var liquid := PackedVector2Array([
		Vector2(center.x - w * 0.44, liquid_top + wobble),
		Vector2(center.x + w * 0.44, liquid_top - wobble),
		Vector2(center.x + w * 0.50, bot - 4.0),
		Vector2(center.x - w * 0.50, bot - 4.0)])
	c.draw_polygon(liquid, PackedColorArray([colr]))
	# bubbles in the liquid
	for i in 4:
		var bx := center.x + sin(float(i) * 2.4 + float(tier)) * w * 0.30
		var span := maxf(bot - liquid_top - 10.0, 6.0)
		var by := bot - 6.0 - fmod(time_alive * (26.0 + float(i) * 9.0) + float(i) * 31.0, span)
		c.draw_circle(Vector2(bx, by), 3.5 + float(i % 2) * 1.8, Color(1, 1, 1, 0.55))
	# glass body outline
	var body := PackedVector2Array([
		Vector2(center.x - neck_w, top), Vector2(center.x + neck_w, top),
		Vector2(center.x + neck_w, shoulder - h * 0.10),
		Vector2(center.x + w * 0.5, shoulder + h * 0.12),
		Vector2(center.x + w * 0.5, bot - 6.0),
		Vector2(center.x + w * 0.34, bot), Vector2(center.x - w * 0.34, bot),
		Vector2(center.x - w * 0.5, bot - 6.0),
		Vector2(center.x - w * 0.5, shoulder + h * 0.12),
		Vector2(center.x - neck_w, shoulder - h * 0.10),
		Vector2(center.x - neck_w, top)])
	c.draw_polyline(body, Color(1, 1, 1, 0.85), 3.5, true)
	c.draw_line(Vector2(center.x - w * 0.34, shoulder + h * 0.16),
		Vector2(center.x - w * 0.34, bot - h * 0.18), Color(1, 1, 1, 0.45), 5.0, true)
	# cork
	rrect(c, Rect2(center.x - neck_w * 0.92, top - s * 0.13, neck_w * 1.84, s * 0.16), 5,
		Color(0.78, 0.58, 0.36), Color(0.55, 0.38, 0.20), 2)
	if tier >= 9: # master brews sparkle
		c.draw_polygon(star_points(Vector2(center.x + w * 0.52, top - s * 0.10),
			s * 0.20, s * 0.09, time_alive * 1.6), PackedColorArray([Color(1.0, 0.90, 0.45)]))
	if timer > 0:
		# cracks + countdown badge on unstable brews
		var crack := Color(0.25, 0.10, 0.10, 0.8)
		c.draw_line(center + Vector2(-w * 0.2, -h * 0.1), center + Vector2(w * 0.05, h * 0.12), crack, 3.0, true)
		c.draw_line(center + Vector2(w * 0.05, h * 0.12), center + Vector2(-w * 0.12, h * 0.34), crack, 3.0, true)
		c.draw_line(center + Vector2(w * 0.05, h * 0.12), center + Vector2(w * 0.30, h * 0.30), crack, 3.0, true)
		var badge := Vector2(center.x + w * 0.55, top - s * 0.08)
		var pulse := 1.0 + sin(time_alive * 8.0) * 0.12
		c.draw_circle(badge, 21.0 * pulse, Color(0.85, 0.22, 0.20))
		c.draw_arc(badge, 21.0 * pulse, 0, TAU, 24, Color(1, 1, 1), 3.0, true)
		dtext(c, str(timer), badge, 28, Color.WHITE)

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
	# goal card
	rrect(c, Rect2(28, 96, 720.0 - 56, 192), 26, panel_col(), Color(1, 1, 1, 0.22), 2)
	_draw_bottle(c, Vector2(112, 186), goal_tier, 86.0, 0)
	dtext(c, tier_names[goal_tier], Vector2(112, 262), 27,
		tier_cols[goal_tier].lightened(0.20))
	dtext(c, "Brew a %s" % tier_full[goal_tier], Vector2(720.0 / 2 + 52, 146), 36, ink())
	dtext(c, "Best: %s  •  Target %d pts" % [tier_names[best_tier], target_score],
		Vector2(720.0 / 2 + 52, 198), 29, Color(1, 1, 1, 0.88), false)
	var uc := _unstable_count()
	if uc > 0:
		dtext(c, "⚠ %d unstable — merge fast!" % uc, Vector2(720.0 / 2 + 52, 248), 29,
			Color(1.0, 0.55, 0.45))
	else:
		dtext(c, "Moves %d" % moves_made, Vector2(720.0 / 2 + 52, 248), 29, Color(1, 1, 1, 0.75), false)
	# bench board
	rrect(c, Rect2(origin - Vector2(16, 16), Vector2(cell * N + 32, cell * N + 32)), 30,
		Color(0.16, 0.11, 0.30, 0.92), Color(1, 1, 1, 0.25), 2)
	for y in N:
		for x in N:
			var rect := Rect2(origin + Vector2(x * cell + 6, y * cell + 6), Vector2(cell - 12, cell - 12))
			rrect(c, rect, 20, Color(0.23, 0.17, 0.40))
			var tier: int = board[y][x]
			if tier > 0:
				var timer: int = unstable[y][x]
				var pop := 1.0
				var key := "%d,%d" % [x, y]
				if anim.has(key):
					pop = 0.55 + 0.45 * float(anim[key]) + sin(float(anim[key]) * PI) * 0.14
				var ctr := rect.get_center()
				var sz := rect.size * pop
				var tile_col: Color = tier_cols[tier].lerp(Color(0.13, 0.09, 0.24), 0.68)
				if timer > 0:
					var flash := 0.5 + 0.5 * sin(time_alive * 8.0)
					tile_col = tile_col.lerp(Color(0.75, 0.20, 0.18), 0.35 + 0.35 * flash)
				rrect(c, Rect2(ctr - sz / 2, sz), 20, tile_col,
					Color(1.0, 0.40, 0.35) if timer > 0 else tier_cols[tier],
					4 if timer > 0 else 3)
				_draw_bottle(c, ctr - Vector2(0, cell * 0.10 * pop), tier, cell * 0.62 * pop, timer)
				# reg 26 fits the 118px tile; 8-char names reg 24
				dtext(c, tier_names[tier], ctr + Vector2(0, cell * 0.38),
					26 if tier_names[tier].length() <= 7 else 24,
					Color.WHITE, false)
				var pip := Vector2(rect.position.x + 20, rect.position.y + 20)
				c.draw_circle(pip, 17.0, Color(0, 0, 0, 0.55))
				dtext(c, str(tier), pip, 24, tier_cols[tier].lightened(0.35))
	# tool buttons
	var labels := ["↩ Undo (%d)" % undo_left, "⚗ Transmute (%d)" % transmute_left,
		"✦ Vanish (%d)" % vanish_left]
	var counts := [undo_left, transmute_left, vanish_left]
	var modes := [TOOL_NONE, TOOL_TRANSMUTE, TOOL_VANISH]
	for i in 3:
		var rect2 := _tool_rect(i)
		var active: bool = i > 0 and tool_mode == modes[i]
		var base := Color(0.30, 0.55, 0.85) if i == 0 else (Color(0.16, 0.65, 0.42) if i == 1 else Color(0.52, 0.38, 0.85))
		if counts[i] <= 0:
			base = Color(0.42, 0.42, 0.48)
		rrect(c, rect2, 24, base.lightened(0.22) if active else base,
			Color(1, 0.9, 0.4) if active else Color(1, 1, 1, 0.5), 4 if active else 2)
		dtext(c, labels[i], rect2.get_center(), 29, Color.WHITE)
	var hint_y := origin.y + cell * N + 36.0 + 84.0 + 42.0
	if tool_mode == TOOL_TRANSMUTE:
		dtext(c, "Tap a potion to raise it one tier", Vector2(720.0 / 2, hint_y), 29, accent())
	elif tool_mode == TOOL_VANISH:
		dtext(c, "Tap a potion to vanish it", Vector2(720.0 / 2, hint_y), 29, Color(0.82, 0.72, 1.0))
	else:
		dtext(c, "Swipe to slide • merge unstable brews fast!",
			Vector2(720.0 / 2, hint_y), 27, Color(1, 1, 1, 0.82), false)
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func selftest_step(i: int) -> void:
	if i % 3 != 0:
		return
	# bot: simulate every swipe, pick the best merge haul — stabilising an
	# unstable brew (especially a low-countdown one) outranks everything
	var dirs: Array[Vector2i] = [Vector2i(0, 1), Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, -1)]
	var best_dir := dirs[(i / 3) % 4]
	var best_gain := -100000
	for d in dirs:
		var gain := _simulate(_copy_grid(board), _copy_grid(unstable), d)
		if gain > best_gain:
			best_gain = gain
			best_dir = d
	if best_gain <= -100000 and vanish_left > 0:
		# bench jammed: vanish the smallest potion through the tool path
		var low := Vector2i(-1, -1)
		var low_tier := MAX_TIER + 1
		for y in N:
			for x in N:
				var t: int = board[y][x]
				if t > 0 and t < low_tier:
					low_tier = t
					low = Vector2i(x, y)
		if low.x >= 0:
			press(_scene_off() + (_tool_rect(2).get_center()))
			press(_scene_off() + (_center(low)))
			return
	_move(best_dir)

func _simulate(sim: Array, sim_u: Array, dirv: Vector2i) -> int:
	var xs: Array = [0, 1, 2, 3, 4]
	var ys: Array = [0, 1, 2, 3, 4]
	if dirv.x == 1:
		xs.reverse()
	if dirv.y == 1:
		ys.reverse()
	var merged: Dictionary = {}
	var gain := 0
	var moved := false
	for y in ys:
		for x in xs:
			var tier: int = sim[y][x]
			if tier == 0:
				continue
			var timer: int = sim_u[y][x]
			var cx: int = x
			var cy: int = y
			while true:
				var nx: int = cx + dirv.x
				var ny: int = cy + dirv.y
				if nx < 0 or ny < 0 or nx >= N or ny >= N:
					break
				if sim[ny][nx] == 0:
					sim[ny][nx] = tier
					sim_u[ny][nx] = timer
					sim[cy][cx] = 0
					sim_u[cy][cx] = 0
					cx = nx
					cy = ny
					moved = true
				elif sim[ny][nx] == tier and tier < MAX_TIER and not merged.has("%d,%d" % [nx, ny]):
					sim[ny][nx] = tier + 1
					sim[cy][cx] = 0
					merged["%d,%d" % [nx, ny]] = true
					gain += (tier + 1) * (tier + 1) * 10
					if timer > 0 or int(sim_u[ny][nx]) > 0:
						gain += 900 - mini(timer if timer > 0 else int(sim_u[ny][nx]), 4) * 120
					sim_u[ny][nx] = 0
					sim_u[cy][cx] = 0
					moved = true
					break
				else:
					break
	if not moved:
		return -100000
	# prefer keeping space free and not letting a countdown expire
	var empties := 0
	for y in N:
		for x in N:
			if sim[y][x] == 0:
				empties += 1
			elif int(sim_u[y][x]) == 1:
				gain -= 650
	gain += empties * 18
	if dirv == Vector2i(0, 1) or dirv == Vector2i(-1, 0):
		gain += 6 # gentle corner bias keeps big brews parked
	return gain

# Menu motif (extracted verbatim from core draw_menu_art, "flask" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	c.draw_circle(center + Vector2(0, 34), 66, Color(0.88, 0.96, 1, 0.35))
	c.draw_arc(center + Vector2(0, 34), 66, 0, TAU, 48, Color.WHITE, 4.0, true)
	var liquid := PackedVector2Array()
	for k in 17:
		var t := float(k) / 16.0
		liquid.append(center + Vector2(-58 + t * 116.0, 30.0 + sin(t * PI * 2.0 + time_alive * 3.0) * 5.0))
	for k in 17:
		var a := float(k) / 16.0 * PI
		liquid.append(center + Vector2(cos(a) * 60.0, 34.0 + sin(a) * 60.0))
	c.draw_polygon(liquid, PackedColorArray([accent()]))
	rrect(c, Rect2(center + Vector2(-19, -92), Vector2(38, 62)), 7, Color(0.88, 0.96, 1, 0.4), Color.WHITE, 3)
	rrect(c, Rect2(center + Vector2(-26, -106), Vector2(52, 22)), 7, Color(0.67, 0.45, 0.25), Color.WHITE, 2)
	for i in 5:
		var bx := -34.0 + i * 17.0
		var by := 74.0 - fmod(time_alive * 34.0 + i * 23.0, 52.0)
		c.draw_circle(center + Vector2(bx, by), 6.0 + (i % 3) * 2.5, Color(1, 1, 1, 0.75))
