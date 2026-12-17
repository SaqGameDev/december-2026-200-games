# Coral Maze Diver — air-management maze (landscape).
# Twist: you dive a coral maze on a draining air tank. Bubble vents
# refill your air, but only while you stop and rest on them — and
# every vent you use attracts a curious turtle that swims across
# the reef and parks itself on that vent, physically blocking the
# corridor until it wanders off. Collect enough pearls to open the
# exit grotto before your air runs out. The maze is seeded and
# loopy, vents sit on non-bridge cells, and the turtle refuses to
# enter any cell that would cut you off from the grotto, a pearl
# or (when air is low) a vent — it can block a route, never seal
# the reef. Distinct from Hedge Maze Escape (#27, regrowing
# hedges), Cave Crystal Maze (#53, shrinking lantern), Market
# Alley Maze (#79, stalls on a schedule), Ice Maze Skater (#105,
# slide physics) and Library Stacks Maze (#131, rolling carts):
# here the pressure is your air, and the moving obstacle is one
# you summon yourself every time you breathe.
extends "res://scripts/core.gd"

const DIRS: Array = [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1),
	Vector2i(-1, 0)]
const CORAL_COLS: Array = [
	Color(0.96, 0.48, 0.38), Color(0.98, 0.62, 0.30),
	Color(0.85, 0.38, 0.55), Color(0.62, 0.42, 0.85),
	Color(0.95, 0.45, 0.62), Color(0.90, 0.55, 0.25)]

var cols: int = 15
var rows: int = 9
var walls: Dictionary = {}        # Vector2i -> true (coral)
var pearls: Dictionary = {}       # Vector2i -> true
var vents: Dictionary = {}        # Vector2i -> true (bubble vents)
var vent_cd: Dictionary = {}      # Vector2i -> summon cooldown secs
var visited: Dictionary = {}
var start_cell := Vector2i(1, 7)
var exit_cell := Vector2i(13, 1)
var pearls_got: int = 0
var pearls_need: int = 3
var player_cell := Vector2i(1, 7)
var player_pos := Vector2(1, 7)   # float cell coords
var move_target := Vector2i(-1, -1)
var cur_dir := Vector2i(0, -1)
var want_dir := Vector2i.ZERO
var face_dir := Vector2i(1, 0)
var air: float = 100.0
var elapsed: float = 0.0          # own clock: pause freezes play
var msg: String = ""
var msg_t: float = 0.0
var bump_t: float = 0.0
var block_msg_cd: float = 0.0
var popup_flip: bool = false
var cell_px: float = 56.0
var origin := Vector2.ZERO
var swipe_acc := Vector2.ZERO
var press_pos := Vector2.ZERO
var dpad: Dictionary = {}         # Vector2i dir (ZERO = stop) -> Rect2
var vent_use_cell := Vector2i(-1, -1)
var vent_use_t: float = 0.0
var bubble_t: float = 0.0
var warned_low: bool = false
var warned_crit: bool = false
# turtle: state absent/incoming/waiting/loiter/leaving
var turtle: Dictionary = {"state": "absent", "cell": Vector2i(-1, -1),
	"pos": Vector2(-9, -9), "path": [], "vent": Vector2i(-1, -1),
	"pending": Vector2i(-1, -1), "loiter": 0.0, "wait": 0.0,
	"face": Vector2(-1, 0), "check_t": 0.0, "stuck": 0.0}
var srng := RandomNumberGenerator.new()

func game_config() -> Dictionary:
	return {
		"title": "Coral Maze Diver",
		"subtitle": "Mind your air, mind the turtle!",
		"howto": "Swipe, tap a direction, or use the pad to swim the coral maze. Your air tank drains as you swim — faster while moving — so plan your route.\n\nBubble vents refill your air, but only while you stop and rest on one (tap yourself or the pad centre). Every vent you use attracts a curious turtle: it swims over and parks on that vent, blocking the corridor until it wanders off. It can block a route, never seal the reef — swim around it or use another vent.\n\nCollect enough pearls to open the exit grotto, then reach it before your air runs out. Later dives are bigger, with more pearls and faster air drain.",
		"hint": "Swipe to swim — rest on vents!",
		"motif": "coralmaze",
		"has_levels": true,
		"bg_top": Color(0.024, 0.165, 0.227),
		"bg_bot": Color(0.016, 0.078, 0.122),
		"accent": Color(1.0, 0.478, 0.349),
		"accent2": Color(0.247, 0.878, 0.773),
		"panel": Color(0.03, 0.13, 0.18, 0.94),
	}

func _layout() -> void:
	# board left, info + D-pad panel right (landscape 1280x720)
	cell_px = minf(916.0 / float(cols), 588.0 / float(rows))
	origin = Vector2(20.0 + (916.0 - cell_px * float(cols)) / 2.0,
		98.0 + (588.0 - cell_px * float(rows)) / 2.0)
	var cx: float = 1104.0
	var cy: float = 560.0
	var b: float = 78.0
	var off: float = 82.0
	dpad = {
		Vector2i(0, -1): Rect2(cx - b / 2.0, cy - off - b / 2.0, b, b),
		Vector2i(0, 1): Rect2(cx - b / 2.0, cy + off - b / 2.0, b, b),
		Vector2i(-1, 0): Rect2(cx - off - b / 2.0, cy - b / 2.0, b, b),
		Vector2i(1, 0): Rect2(cx + off - b / 2.0, cy - b / 2.0, b, b),
		Vector2i.ZERO: Rect2(cx - b / 2.0, cy - b / 2.0, b, b),
	}

func _center(p: Vector2i) -> Vector2:
	return origin + Vector2((float(p.x) + 0.5) * cell_px,
		(float(p.y) + 0.5) * cell_px)

func _pos_px(p: Vector2) -> Vector2:
	return origin + Vector2((p.x + 0.5) * cell_px, (p.y + 0.5) * cell_px)

func _in_bounds(p: Vector2i) -> bool:
	return p.x >= 0 and p.y >= 0 and p.x < cols and p.y < rows

func _open(p: Vector2i) -> bool:
	return _in_bounds(p) and not walls.has(p)

func _bfs_path(from: Vector2i, to: Vector2i, blocked: Dictionary) -> Array:
	if from == to:
		return []
	var prev: Dictionary = {from: from}
	var queue: Array = [from]
	var head: int = 0
	while head < queue.size():
		var cur: Vector2i = queue[head]
		head += 1
		for di in 4:
			var nxt: Vector2i = cur + DIRS[di]
			if prev.has(nxt) or not _open(nxt) or blocked.has(nxt):
				continue
			prev[nxt] = cur
			if nxt == to:
				var path: Array = []
				var k: Vector2i = to
				while k != from:
					path.push_front(k)
					k = prev[k]
				return path
			queue.append(nxt)
	return []

func _bfs_dist(from: Vector2i, blocked: Dictionary = {}) -> Dictionary:
	var dist: Dictionary = {from: 0}
	var queue: Array = [from]
	var head: int = 0
	while head < queue.size():
		var cur: Vector2i = queue[head]
		head += 1
		for di in 4:
			var nxt: Vector2i = cur + DIRS[di]
			if dist.has(nxt) or not _open(nxt) or blocked.has(nxt):
				continue
			dist[nxt] = int(dist[cur]) + 1
			queue.append(nxt)
	return dist

func reset_game() -> void:
	if level <= 1:
		cols = 15
		rows = 9
	elif level <= 3:
		cols = 17
		rows = 11
	else:
		cols = 19
		rows = 11
	srng.seed = 157000 + level * 131
	_layout()
	_gen_maze()
	start_cell = Vector2i(1, rows - 2)
	exit_cell = Vector2i(cols - 2, 1)
	_place_pearls_and_vents()
	pearls_got = 0
	air = 100.0
	elapsed = 0.0
	player_cell = start_cell
	player_pos = Vector2(start_cell)
	move_target = Vector2i(-1, -1)
	cur_dir = Vector2i(1, 0)
	want_dir = Vector2i.ZERO
	face_dir = Vector2i(1, 0)
	visited = {start_cell: true}
	msg = ""
	msg_t = 0.0
	bump_t = 0.0
	block_msg_cd = 0.0
	popup_flip = false
	swipe_acc = Vector2.ZERO
	vent_use_cell = Vector2i(-1, -1)
	vent_use_t = 0.0
	bubble_t = 0.0
	warned_low = false
	warned_crit = false
	turtle = {"state": "absent", "cell": Vector2i(-1, -1),
		"pos": Vector2(-9, -9), "path": [], "vent": Vector2i(-1, -1),
		"pending": Vector2i(-1, -1), "loiter": 0.0, "wait": 0.0,
		"face": Vector2(-1, 0), "check_t": 0.0, "stuck": 0.0}
	_show_msg("Pearls open the grotto!")

func _gen_maze() -> void:
	walls.clear()
	for y in rows:
		for x in cols:
			walls[Vector2i(x, y)] = true
	var stack: Array = [Vector2i(1, 1)]
	walls.erase(Vector2i(1, 1))
	while not stack.is_empty():
		var cur: Vector2i = stack[stack.size() - 1]
		var opts: Array = []
		for di in 4:
			var nxt: Vector2i = cur + DIRS[di] * 2
			if nxt.x >= 1 and nxt.y >= 1 and nxt.x < cols - 1 \
					and nxt.y < rows - 1 and walls.has(nxt):
				opts.append(di)
		if opts.is_empty():
			stack.pop_back()
			continue
		var di2: int = int(opts[srng.randi() % opts.size()])
		walls.erase(cur + DIRS[di2])
		walls.erase(cur + DIRS[di2] * 2)
		stack.append(cur + DIRS[di2] * 2)
	# knock extra coral gaps so channels loop — the turtle can block
	# a route, never the only route
	var loops: int = cols * rows / 16
	var guard: int = 0
	while loops > 0 and guard < 600:
		guard += 1
		var p := Vector2i(1 + srng.randi() % (cols - 2),
			1 + srng.randi() % (rows - 2))
		if not walls.has(p):
			continue
		var horiz: bool = _open(p + Vector2i(-1, 0)) \
			and _open(p + Vector2i(1, 0))
		var vert: bool = _open(p + Vector2i(0, -1)) \
			and _open(p + Vector2i(0, 1))
		if horiz != vert:
			walls.erase(p)
			loops -= 1

func _place_pearls_and_vents() -> void:
	var dist: Dictionary = _bfs_dist(start_cell)
	pearls.clear()
	var want_pearls: int = 4 + mini(level - 1, 3)
	var guard: int = 0
	while pearls.size() < want_pearls and guard < 800:
		guard += 1
		var p := Vector2i(1 + srng.randi() % (cols - 2),
			1 + srng.randi() % (rows - 2))
		if not _open(p) or p == start_cell or p == exit_cell \
				or pearls.has(p):
			continue
		if int(dist.get(p, 0)) < 6:
			continue
		var spread: bool = true
		for q in pearls.keys():
			if absi(p.x - q.x) + absi(p.y - q.y) < 4:
				spread = false
		if spread or guard > 500:
			pearls[p] = true
	pearls_need = maxi(1, pearls.size() - 1)  # one pearl may be skipped
	vents.clear()
	vent_cd.clear()
	var want_vents: int = 3 if level < 4 else 4
	guard = 0
	while vents.size() < want_vents and guard < 1200:
		guard += 1
		var p2 := Vector2i(1 + srng.randi() % (cols - 2),
			1 + srng.randi() % (rows - 2))
		if not _open(p2) or p2 == start_cell or p2 == exit_cell \
				or pearls.has(p2) or vents.has(p2):
			continue
		if int(dist.get(p2, 0)) < 5:
			continue
		# a vent must never be a bridge: with it blocked, the route
		# from start to grotto still exists, so a turtle parked on
		# the vent cannot seal the reef
		if _bfs_path(start_cell, exit_cell, {p2: true}).is_empty():
			continue
		var spread2: bool = true
		for q2 in vents.keys():
			if absi(p2.x - q2.x) + absi(p2.y - q2.y) < 5:
				spread2 = false
		if spread2 or guard > 800:
			vents[p2] = true
			vent_cd[p2] = 0.0

func _show_msg(t: String) -> void:
	msg = t
	msg_t = 2.8

func _popup_near(text: String, col: Color) -> void:
	popup_flip = not popup_flip
	var p: Vector2 = _pos_px(player_pos) \
		+ Vector2(104.0 if popup_flip else -104.0, -72.0)
	p.x = clampf(p.x, 150.0, 806.0)
	p.y = clampf(p.y, 168.0, 640.0)
	popup(p, text, col)

func _turtle_blocked() -> Dictionary:
	var blocked: Dictionary = {}
	if str(turtle["state"]) != "absent":
		blocked[turtle["cell"]] = true
		var path: Array = turtle["path"]
		if not path.is_empty():
			blocked[path[0]] = true
	return blocked

# May the turtle occupy `cell` without sealing the diver in?
# The grotto must stay reachable, some pearl must stay reachable
# while the quota is unmet, and while air is low some other vent
# must stay reachable too.
func _turtle_cell_ok(cell: Vector2i) -> bool:
	var anchor: Vector2i = move_target if move_target.x >= 0 \
		else player_cell
	if cell == anchor:
		return false
	var dist: Dictionary = _bfs_dist(anchor, {cell: true})
	if not dist.has(exit_cell):
		return false
	if pearls_got < pearls_need:
		var any_pearl: bool = false
		for p in pearls.keys():
			if dist.has(p):
				any_pearl = true
		if not any_pearl:
			return false
	if air < 55.0:
		var any_vent: bool = false
		for v in vents.keys():
			if v != cell and dist.has(v):
				any_vent = true
		if not any_vent:
			return false
	return true

func _summon_turtle(vent: Vector2i) -> void:
	if str(turtle["state"]) != "absent":
		# one turtle at a time: it visits this vent next
		if Vector2i(turtle["vent"]) != vent:
			turtle["pending"] = vent
		return
	# Spawn about ten cells from the vent (never on the diver, the
	# grotto or the vent itself), on a route whose every cell
	# passes the no-seal check — otherwise the turtle could freeze
	# in a bridge corridor it is forbidden to enter.
	var dist: Dictionary = _bfs_dist(vent)
	var best := Vector2i(-1, -1)
	var best_score: float = 1e9
	for k in dist.keys():
		var p: Vector2i = k
		if p == vent or p == exit_cell or p == player_cell \
				or p == move_target:
			continue
		var d: int = int(dist[k])
		if d < 6:
			continue
		var route_blocked: Dictionary = {exit_cell: true}
		if player_cell != vent:
			route_blocked[player_cell] = true
		var route: Array = _bfs_path(p, vent, route_blocked)
		if route.is_empty():
			continue
		var clear: bool = true
		for cell_v in route:
			if cell_v != vent and not _turtle_cell_ok(cell_v):
				clear = false
				break
		if not clear or not _turtle_cell_ok(p):
			continue
		var score_v: float = absf(float(d) - 10.0)
		if score_v < best_score:
			best_score = score_v
			best = p
	if best.x < 0:
		return
	turtle["state"] = "incoming"
	turtle["cell"] = best
	turtle["pos"] = Vector2(best)
	turtle["vent"] = vent
	turtle["pending"] = Vector2i(-1, -1)
	turtle["path"] = []
	turtle["wait"] = 0.0
	_show_msg("Bubbles! Turtle coming")
	sfx("pop", 0.7)
	burst(_center(best), accent2(), 16, 200.0)

func _turtle_goal() -> Vector2i:
	# where the turtle is heading right now
	var st: String = str(turtle["state"])
	if st == "leaving":
		var dist: Dictionary = _bfs_dist(player_cell)
		var best := Vector2i(-1, -1)
		var best_d: int = -1
		for k in dist.keys():
			var p: Vector2i = k
			if p == exit_cell or p == player_cell:
				continue
			if int(dist[k]) > best_d:
				best_d = int(dist[k])
				best = p
		return best
	var vent: Vector2i = turtle["vent"]
	if vent == player_cell or vent == move_target:
		# diver still resting on the vent: wait on a neighbouring
		# cell (one that does not seal the diver in) until they go
		var cell: Vector2i = turtle["cell"]
		var best2 := Vector2i(-1, -1)
		var best_d2: int = 9999
		for di in 4:
			var n: Vector2i = vent + DIRS[di]
			if not _open(n) or n == player_cell or n == move_target \
					or n == exit_cell:
				continue
			if not _turtle_cell_ok(n):
				continue
			var d: int = absi(n.x - cell.x) + absi(n.y - cell.y)
			if d < best_d2:
				best_d2 = d
				best2 = n
		return best2
	return vent

func _turtle_repath() -> void:
	var goal: Vector2i = _turtle_goal()
	var cell: Vector2i = turtle["cell"]
	if goal.x < 0 or goal == cell:
		turtle["path"] = []
		return
	var blocked: Dictionary = {exit_cell: true}
	if player_cell != goal:
		blocked[player_cell] = true
	if move_target.x >= 0 and move_target != goal:
		blocked[move_target] = true
	turtle["path"] = _bfs_path(cell, goal, blocked)

func _tick_turtle(delta: float) -> void:
	var st: String = str(turtle["state"])
	if st == "absent":
		return
	var cell: Vector2i = turtle["cell"]
	if st == "loiter":
		turtle["loiter"] = float(turtle["loiter"]) - delta
		turtle["check_t"] = float(turtle["check_t"]) - delta
		var seal: bool = false
		if float(turtle["check_t"]) <= 0.0:
			turtle["check_t"] = 0.6
			seal = not _turtle_cell_ok(cell)
		if float(turtle["loiter"]) <= 0.0 or seal:
			var pending: Vector2i = turtle["pending"]
			turtle["pending"] = Vector2i(-1, -1)
			if pending.x >= 0 and pending != cell:
				turtle["vent"] = pending
				turtle["state"] = "incoming"
				_show_msg("Turtle seeks more bubbles")
			else:
				turtle["state"] = "leaving"
				_show_msg("Turtle wandered off")
				sfx("pop", 1.3)
			turtle["path"] = []
		return
	if st == "waiting":
		# parked beside the vent while the diver rests on it
		var vent: Vector2i = turtle["vent"]
		if vent != player_cell and vent != move_target:
			turtle["state"] = "incoming"
			turtle["path"] = []
		else:
			turtle["check_t"] = float(turtle["check_t"]) - delta
			if float(turtle["check_t"]) <= 0.0:
				turtle["check_t"] = 0.6
				if not _turtle_cell_ok(cell):
					turtle["state"] = "leaving"
					turtle["path"] = []
					_show_msg("Turtle wandered off")
			return
	# incoming / leaving: glide along the BFS path, repathing often
	var path: Array = turtle["path"]
	if path.is_empty():
		_turtle_repath()
		path = turtle["path"]
		if path.is_empty():
			# at the goal (or no route this moment)
			_turtle_arrived()
			return
	var nxt: Vector2i = path[0]
	if nxt == player_cell or nxt == move_target \
			or not _turtle_cell_ok(nxt):
		# never swim into the diver, and never seal the reef:
		# wait a beat, then look for another way round. If it is
		# stuck for good (the diver moved into a spot where every
		# route would seal them in), it loses interest and goes.
		turtle["stuck"] = float(turtle["stuck"]) + delta
		if float(turtle["stuck"]) > 4.5:
			burst(_center(cell), accent2(), 16, 200.0)
			turtle["state"] = "absent"
			turtle["cell"] = Vector2i(-1, -1)
			turtle["pos"] = Vector2(-9, -9)
			turtle["vent"] = Vector2i(-1, -1)
			turtle["pending"] = Vector2i(-1, -1)
			turtle["path"] = []
			turtle["stuck"] = 0.0
			_show_msg("Turtle lost interest")
			sfx("pop", 1.3)
			return
		turtle["wait"] = float(turtle["wait"]) + delta
		if float(turtle["wait"]) > 0.5:
			turtle["wait"] = 0.0
			var goal: Vector2i = _turtle_goal()
			var blocked: Dictionary = {exit_cell: true, nxt: true}
			if player_cell != goal:
				blocked[player_cell] = true
			if move_target.x >= 0 and move_target != goal:
				blocked[move_target] = true
			var alt: Array = _bfs_path(cell, goal, blocked) \
				if goal.x >= 0 else []
			if not alt.is_empty():
				turtle["path"] = alt
		return
	turtle["wait"] = 0.0
	turtle["stuck"] = 0.0
	var pos: Vector2 = turtle["pos"]
	var dest := Vector2(nxt)
	var d: Vector2 = dest - pos
	if d.length() > 0.01:
		turtle["face"] = d.normalized()
	var step: float = 2.7 * delta
	if d.length() <= step:
		turtle["pos"] = dest
		turtle["cell"] = nxt
		path.pop_front()
		turtle["path"] = path
		if path.is_empty():
			_turtle_arrived()
	else:
		turtle["pos"] = pos + d.normalized() * step

func _turtle_arrived() -> void:
	var st: String = str(turtle["state"])
	var cell: Vector2i = turtle["cell"]
	var vent: Vector2i = turtle["vent"]
	if st == "leaving":
		turtle["state"] = "absent"
		turtle["cell"] = Vector2i(-1, -1)
		turtle["pos"] = Vector2(-9, -9)
		turtle["vent"] = Vector2i(-1, -1)
		burst(_center(cell), accent2(), 14, 180.0)
		return
	if st == "incoming":
		if cell == vent:
			turtle["state"] = "loiter"
			turtle["loiter"] = minf(7.0 + float(level) * 0.5, 11.0)
			turtle["check_t"] = 0.6
			_show_msg("Turtle hogs the vent!")
			sfx("bounce", 0.8)
			buzz(30)
		elif vent == player_cell or vent == move_target:
			turtle["state"] = "waiting"
			turtle["check_t"] = 0.6
			_show_msg("Turtle waits for bubbles")
			sfx("bounce", 1.1)
		# else: no route this moment — _tick_turtle repaths

func _try_start_step(dir: Vector2i) -> bool:
	var target: Vector2i = player_cell + dir
	face_dir = dir
	if not _open(target):
		bump_t = 0.2
		sfx("tap", 0.55)
		want_dir = Vector2i.ZERO
		return false
	if target == exit_cell and pearls_got < pearls_need:
		bump_t = 0.2
		sfx("hit", 0.7)
		_show_msg("Need %d more pearls" % (pearls_need - pearls_got))
		want_dir = Vector2i.ZERO
		return false
	if _turtle_blocked().has(target):
		if block_msg_cd <= 0.0:
			_show_msg("Turtle blocks the way")
			sfx("bounce", 1.3)
			block_msg_cd = 2.2
		return false  # keep want_dir: resume when it wanders off
	cur_dir = dir
	move_target = target
	return true

func _enter_cell(cell: Vector2i) -> void:
	if not visited.has(cell):
		visited[cell] = true
		add_score(3)
	if pearls.has(cell):
		pearls.erase(cell)
		pearls_got += 1
		add_score(80)
		_popup_near("Pearl +80", Color(1.0, 0.92, 0.75))
		burst(_center(cell), Color(1.0, 0.90, 0.80), 24, 280.0)
		sfx("collect", 1.15 + float(pearls_got) * 0.08)
		buzz(25)
		if pearls_got == pearls_need:
			_show_msg("Grotto open — swim!")
			sfx("success", 1.1)
		elif pearls_got < pearls_need:
			_show_msg("Pearl %d of %d" % [pearls_got, pearls_need])
	if cell == exit_cell and pearls_got >= pearls_need:
		var bonus: int = 250 + int(air) * 6 + level * 50 \
			+ pearls_got * 25
		add_score(bonus)
		burst(_center(cell), accent(), 40, 400.0)
		burst(_center(cell), accent2(), 26, 300.0)
		game_over(true, "Through the grotto with %d%% air left. "
			% int(air) + "%d pearls. Bonus +%d." % [pearls_got, bonus])

func _air_drain() -> float:
	var base: float = 3.4 + float(mini(level - 1, 9)) * 0.22  # Patch 10: cap air drain (maze/vents cap at L4; was 41 cells/tank at L25)
	return base if move_target.x >= 0 else base * 0.45

func tick_game(delta: float) -> void:
	msg_t = maxf(0.0, msg_t - delta)
	bump_t = maxf(0.0, bump_t - delta)
	block_msg_cd = maxf(0.0, block_msg_cd - delta)
	elapsed += delta
	for v in vent_cd.keys():
		vent_cd[v] = maxf(0.0, float(vent_cd[v]) - delta)
	_tick_turtle(delta)
	# --- air: rest on a vent to refill, otherwise drain ---
	var resting_on_vent: bool = move_target.x < 0 \
		and vents.has(player_cell)
	if resting_on_vent and air < 100.0:
		var before: float = air
		air = minf(100.0, air + 34.0 * delta)
		bubble_t -= delta
		if bubble_t <= 0.0:
			bubble_t = 0.22
			burst(_pos_px(player_pos) + Vector2(0, -cell_px * 0.3),
				Color(0.75, 0.97, 1.0), 5, 90.0)
			sfx("pop", 1.1 + air * 0.006)
		if vent_use_cell != player_cell:
			vent_use_cell = player_cell
			vent_use_t = 0.0
		vent_use_t += delta
		# breathing from a vent attracts the turtle
		if vent_use_t >= 0.7 and float(vent_cd[player_cell]) <= 0.0:
			vent_cd[player_cell] = 14.0
			vent_use_t = 0.0
			_summon_turtle(player_cell)
		if air >= 100.0 and before < 100.0:
			_popup_near("AIR FULL", accent2())
			sfx("success", 1.3)
			warned_low = false
			warned_crit = false
	else:
		vent_use_cell = Vector2i(-1, -1)
		vent_use_t = 0.0
		air -= _air_drain() * delta
	if air > 45.0:
		warned_low = false
		warned_crit = false
	if air < 30.0 and not warned_low:
		warned_low = true
		_show_msg("Air low! Find a vent")
		sfx("fail", 0.8)
		buzz(50)
	if air < 15.0 and not warned_crit:
		warned_crit = true
		_show_msg("Air critical!")
		sfx("fail", 1.1)
		buzz(80)
		do_shake(5.0)
	if air <= 0.0:
		air = 0.0
		game_over(false, "Out of air in the coral maze. "
			+ "%d of %d pearls found." % [pearls_got, pearls_need])
		return
	# --- swimming ---
	if move_target.x < 0:
		if want_dir != Vector2i.ZERO:
			_try_start_step(want_dir)
		return
	var dest := Vector2(move_target)
	var d: Vector2 = dest - player_pos
	var step: float = 3.6 * delta  # cells per second
	if d.length() <= step:
		player_pos = dest
		player_cell = move_target
		move_target = Vector2i(-1, -1)
		_enter_cell(player_cell)
		if state != ST_PLAYING:
			return
		if want_dir != Vector2i.ZERO and want_dir != cur_dir:
			if not _try_start_step(want_dir):
				want_dir = cur_dir
				_try_start_step(cur_dir)
		elif want_dir != Vector2i.ZERO:
			_try_start_step(cur_dir)
	else:
		player_pos += d.normalized() * step

func _set_want(dir: Vector2i) -> void:
	want_dir = dir
	face_dir = dir

func press(pos: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 3 viewport
	_layout()
	press_pos = pos
	swipe_acc = Vector2.ZERO
	for dir in dpad.keys():
		if (dpad[dir] as Rect2).has_point(pos):
			if dir == Vector2i.ZERO:
				want_dir = Vector2i.ZERO
				sfx("tap", 0.8)
				if vents.has(player_cell) and move_target.x < 0:
					_show_msg("Resting… air refilling")
			else:
				_set_want(dir)
				sfx("tap", 1.0)
			return

func drag(_pos: Vector2, rel: Vector2) -> void:
	swipe_acc += rel
	if swipe_acc.length() < 30.0:
		return
	if absf(swipe_acc.x) > absf(swipe_acc.y):
		_set_want(Vector2i(1 if swipe_acc.x > 0.0 else -1, 0))
	else:
		_set_want(Vector2i(0, 1 if swipe_acc.y > 0.0 else -1))
	swipe_acc = Vector2.ZERO

func release(pos: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 3 viewport
	if pos.distance_to(press_pos) > 30.0:
		return
	for dir in dpad.keys():
		if (dpad[dir] as Rect2).has_point(pos):
			return  # pad already handled on press
	var rel: Vector2 = pos - _pos_px(player_pos)
	if rel.length() < 52.0:
		want_dir = Vector2i.ZERO  # tap yourself to stop and breathe
		sfx("tap", 0.8)
		if vents.has(player_cell) and move_target.x < 0:
			_show_msg("Resting… air refilling")
		return
	if absf(rel.x) > absf(rel.y):
		_set_want(Vector2i(1 if rel.x > 0.0 else -1, 0))
	else:
		_set_want(Vector2i(0, 1 if rel.y > 0.0 else -1))

func hud_text() -> String:
	return "Lv%d Air %d%%" % [level, int(ceil(air))]

# ---------------------------------------------------------------- drawing
func _hash2(x: int, y: int, k: int) -> float:
	var v: int = (x * 374761393 + y * 668265263 + k * 1442695041) \
		& 0x7fffffff
	return float(v % 1000) / 1000.0

func _draw_coral(c: Control, p: Vector2i) -> void:
	var rect := Rect2(origin + Vector2(float(p.x) * cell_px,
		float(p.y) * cell_px), Vector2(cell_px, cell_px))
	var col: Color = CORAL_COLS[int(_hash2(p.x, p.y, 7)
		* float(CORAL_COLS.size())) % CORAL_COLS.size()]
	c.draw_rect(rect, Color(0.10, 0.23, 0.30))
	# branching coral: trunk + arms with polyp tips
	var base: Vector2 = rect.get_center() + Vector2(0, cell_px * 0.34)
	var sway: float = sin(elapsed * 1.6 + float(p.x * 3 + p.y)) * 2.0
	for arm in 3:
		var spread: float = (float(arm) - 1.0) * cell_px * 0.26
		var hgt: float = cell_px * (0.52
			+ _hash2(p.x, p.y, arm + 20) * 0.30)
		var tip: Vector2 = base + Vector2(spread + sway, -hgt)
		var mid: Vector2 = base + Vector2(spread * 0.45, -hgt * 0.55)
		c.draw_line(base, mid, col.darkened(0.18), cell_px * 0.17, true)
		c.draw_line(mid, tip, col, cell_px * 0.13, true)
		c.draw_circle(tip, cell_px * 0.10, col.lightened(0.25))
		c.draw_circle(mid + Vector2(cell_px * 0.10, -cell_px * 0.06),
			cell_px * 0.065, col.lightened(0.12))
	c.draw_circle(base, cell_px * 0.20, col.darkened(0.28))
	# seaweed strands on some coral
	if _hash2(p.x, p.y, 41) > 0.55:
		for k in 2:
			var sx: float = rect.position.x + cell_px \
				* (0.22 + float(k) * 0.5)
			var pts := PackedVector2Array()
			for s_i in 6:
				var t: float = float(s_i) / 5.0
				pts.append(Vector2(sx + sin(elapsed * 2.2
					+ t * 4.0 + float(p.x + k)) * 4.0 * t,
					rect.position.y + cell_px - t * cell_px * 0.72))
			c.draw_polyline(pts, Color(0.20, 0.68, 0.42, 0.85), 4.0, true)
	c.draw_rect(rect, Color(0.03, 0.12, 0.18, 0.6), false, 2.0)

func _draw_vent(c: Control, p: Vector2i) -> void:
	var center: Vector2 = _center(p)
	var s: float = cell_px
	var occupied: bool = str(turtle["state"]) == "loiter" \
		and Vector2i(turtle["cell"]) == p
	# rock ring
	for k in 7:
		var a: float = float(k) / 7.0 * TAU
		c.draw_circle(center + Vector2(cos(a), sin(a) * 0.72)
			* s * 0.34, s * 0.13, Color(0.30, 0.36, 0.42))
	c.draw_circle(center, s * 0.30, Color(0.13, 0.30, 0.38))
	c.draw_arc(center, s * 0.30, 0, TAU, 24, accent2(), 3.0, true)
	# rising bubble column
	for k in 5:
		var t: float = fmod(elapsed * 0.55 + float(k) * 0.21
			+ _hash2(p.x, p.y, 3), 1.0)
		var bp: Vector2 = center + Vector2(
			sin(elapsed * 3.0 + float(k) * 1.7) * s * 0.08,
			-s * 0.08 - t * s * 0.42)
		var br: float = s * (0.05 + t * 0.055)
		c.draw_arc(bp, br, 0, TAU, 14,
			Color(0.80, 0.97, 1.0, 0.85 - t * 0.5), 2.5, true)
		c.draw_circle(bp - Vector2(br * 0.35, br * 0.35), br * 0.28,
			Color(1, 1, 1, 0.7 - t * 0.4))
	if not occupied:
		rrect(c, Rect2(center + Vector2(-s * 0.30, s * 0.30),
			Vector2(s * 0.60, 17)), 8, Color(0, 0, 0, 0.55))
		dtext(c, "AIR", center + Vector2(0, s * 0.30 + 9), 14,
			accent2())

func _draw_pearl(c: Control, p: Vector2i) -> void:
	var center: Vector2 = _center(p) \
		+ Vector2(0, sin(elapsed * 2.6 + float(p.x + p.y)) * 2.0)
	var s: float = cell_px
	c.draw_circle(center, s * 0.34,
		Color(1.0, 0.92, 0.78, 0.22 + 0.08 * sin(elapsed * 4.0)))
	# open clam shell
	for sx in [-1.0, 1.0]:
		c.draw_polygon(PackedVector2Array([
			center + Vector2(0, s * 0.20),
			center + Vector2(sx * s * 0.38, s * 0.10),
			center + Vector2(sx * s * 0.34, -s * 0.22),
			center + Vector2(sx * s * 0.10, -s * 0.30),
			center + Vector2(0, -s * 0.16)]),
			PackedColorArray([Color(0.85, 0.52, 0.62)]))
		for rib in 3:
			var t: float = 0.3 + float(rib) * 0.28
			c.draw_line(center + Vector2(0, s * 0.16),
				center + Vector2(sx * s * 0.36 * t,
					s * 0.14 - s * 0.38 * t),
				Color(0.62, 0.34, 0.44, 0.8), 2.5, true)
	c.draw_circle(center + Vector2(0, s * 0.16), s * 0.30,
		Color(0.96, 0.72, 0.74))
	# the pearl
	c.draw_circle(center - Vector2(0, s * 0.04), s * 0.17,
		Color(0.99, 0.96, 0.90))
	c.draw_arc(center - Vector2(0, s * 0.04), s * 0.17, 0, TAU, 20,
		Color(0.85, 0.78, 0.68), 2.5, true)
	c.draw_circle(center + Vector2(-s * 0.06, -s * 0.11), s * 0.055,
		Color(1, 1, 1))

func _draw_grotto(c: Control, center: Vector2, s: float) -> void:
	var open_now: bool = pearls_got >= pearls_need
	if open_now:
		c.draw_circle(center, s * 0.58,
			Color(0.35, 0.95, 0.75, 0.24 + 0.10 * sin(elapsed * 4.0)))
	# rock arch
	for k in 9:
		var a: float = PI + float(k) / 8.0 * PI
		c.draw_circle(center + Vector2(cos(a) * s * 0.42,
			sin(a) * s * 0.46 + s * 0.18), s * 0.17,
			Color(0.32, 0.38, 0.46))
	for sx in [-1.0, 1.0]:
		c.draw_circle(center + Vector2(sx * s * 0.42, s * 0.30),
			s * 0.18, Color(0.28, 0.34, 0.42))
	# dark mouth with light inside when open
	var mouth := PackedVector2Array()
	for k in 13:
		var a2: float = PI + float(k) / 12.0 * PI
		mouth.append(center + Vector2(cos(a2) * s * 0.32,
			sin(a2) * s * 0.38 + s * 0.20))
	mouth.append(center + Vector2(s * 0.32, s * 0.44))
	mouth.append(center + Vector2(-s * 0.32, s * 0.44))
	c.draw_polygon(mouth, PackedColorArray([
		Color(0.55, 0.95, 0.85) if open_now else Color(0.05, 0.10, 0.16)]))
	if open_now:
		for k in 4:
			var t: float = fmod(elapsed * 0.4 + float(k) * 0.27, 1.0)
			c.draw_arc(center + Vector2(sin(float(k) * 2.1) * s * 0.14,
				s * 0.30 - t * s * 0.55), s * 0.05, 0, TAU, 10,
				Color(1, 1, 1, 0.8 - t * 0.5), 2.0, true)
		c.draw_polygon(star_points(center + Vector2(0, -s * 0.02),
			s * 0.14, s * 0.06),
			PackedColorArray([Color(1.0, 0.90, 0.45)]))
	else:
		# pearl lock: how many still needed
		c.draw_circle(center + Vector2(0, s * 0.02), s * 0.15,
			Color(0.99, 0.96, 0.90))
		c.draw_arc(center + Vector2(0, s * 0.02), s * 0.15, 0, TAU, 18,
			Color(0.85, 0.78, 0.68), 2.5, true)
		dtext(c, "x%d" % (pearls_need - pearls_got),
			center + Vector2(0, s * 0.34), 19, Color(1.0, 0.92, 0.75))
	rrect(c, Rect2(center + Vector2(-s * 0.64, s * 0.40),
		Vector2(s * 1.28, 17)), 8, Color(0, 0, 0, 0.60))
	dtext(c, "GROTTO", center + Vector2(0, s * 0.40 + 9), 13,
		Color(0.55, 1.0, 0.85) if open_now else Color(1.0, 0.80, 0.60))

func _draw_turtle(c: Control, center: Vector2, s: float,
		face: Vector2) -> void:
	var fwd: Vector2 = face.normalized() if face.length() > 0.01 \
		else Vector2(-1, 0)
	var side := Vector2(-fwd.y, fwd.x)
	var moving: bool = str(turtle["state"]) in ["incoming", "leaving"]
	var paddle: float = sin(elapsed * (7.0 if moving else 2.4)) * 0.35
	# flippers
	for sx in [-1.0, 1.0]:
		for fx in [0.24, -0.26]:
			var fp: Vector2 = center + fwd * s * fx \
				+ side * sx * s * 0.34
			var tip: Vector2 = fp + side * sx * s * 0.20 \
				+ fwd * s * paddle * (0.10 if fx > 0.0 else -0.10)
			c.draw_line(fp, tip, Color(0.30, 0.62, 0.42), s * 0.13, true)
			c.draw_circle(tip, s * 0.085, Color(0.36, 0.70, 0.46))
	# shell (ellipse approximated by polygon)
	var shell := PackedVector2Array()
	for k in 20:
		var a: float = float(k) / 20.0 * TAU
		shell.append(center + fwd * cos(a) * s * 0.42
			+ side * sin(a) * s * 0.34)
	c.draw_polygon(shell, PackedColorArray([Color(0.24, 0.55, 0.36)]))
	var inner := PackedVector2Array()
	for k in 20:
		var a2: float = float(k) / 20.0 * TAU
		inner.append(center + fwd * cos(a2) * s * 0.31
			+ side * sin(a2) * s * 0.24)
	c.draw_polygon(inner, PackedColorArray([Color(0.34, 0.68, 0.42)]))
	# shell scutes
	for k in 5:
		var off: Vector2 = fwd * (float(k) - 2.0) * s * 0.13
		c.draw_arc(center + off, s * 0.085, 0, TAU, 12,
			Color(0.18, 0.42, 0.26, 0.9), 2.5, true)
	for sx2 in [-1.0, 1.0]:
		c.draw_arc(center + side * sx2 * s * 0.16, s * 0.07, 0, TAU,
			10, Color(0.18, 0.42, 0.26, 0.9), 2.5, true)
	# head with a curious eye
	var head: Vector2 = center + fwd * s * 0.50
	c.draw_circle(head, s * 0.17, Color(0.42, 0.76, 0.50))
	c.draw_circle(head + fwd * s * 0.05 - side * s * 0.07, s * 0.045,
		Color(0.08, 0.14, 0.12))
	c.draw_circle(head + fwd * s * 0.05 + side * s * 0.07, s * 0.045,
		Color(0.08, 0.14, 0.12))
	c.draw_arc(head + fwd * s * 0.08, s * 0.07,
		fwd.angle() - 0.7, fwd.angle() + 0.7, 10,
		Color(0.16, 0.40, 0.24), 2.5, true)
	# tail
	c.draw_polygon(PackedVector2Array([
		center - fwd * s * 0.40 + side * s * 0.08,
		center - fwd * s * 0.56,
		center - fwd * s * 0.40 - side * s * 0.08]),
		PackedColorArray([Color(0.30, 0.62, 0.42)]))

func _draw_diver(c: Control, center: Vector2, s: float) -> void:
	var moving: bool = move_target.x >= 0
	var fwd := Vector2(face_dir)
	var side := Vector2(-fwd.y, fwd.x)
	var bob: float = sin(elapsed * (6.0 if moving else 2.6)) * 1.8
	var p: Vector2 = center + Vector2(0, bob)
	if bump_t > 0.0:
		p += fwd * bump_t * 16.0
	c.draw_circle(center + Vector2(0, s * 0.36), s * 0.32,
		Color(0, 0, 0, 0.28))
	# flippers kicking behind
	var kick: float = sin(elapsed * (11.0 if moving else 3.0)) * s * 0.10
	for sx in [-1.0, 1.0]:
		var hip: Vector2 = p - fwd * s * 0.18 + side * sx * s * 0.11
		var foot: Vector2 = p - fwd * s * 0.42 \
			+ side * sx * s * 0.13 + side * kick * sx
		c.draw_line(hip, foot, Color(0.10, 0.16, 0.30), s * 0.13, true)
		c.draw_polygon(PackedVector2Array([
			foot, foot - fwd * s * 0.20 + side * sx * s * 0.10,
			foot - fwd * s * 0.24 - side * sx * s * 0.04]),
			PackedColorArray([Color(1.0, 0.80, 0.25)]))
	# body (wetsuit) along facing
	var body := PackedVector2Array()
	for k in 16:
		var a: float = float(k) / 16.0 * TAU
		body.append(p + fwd * cos(a) * s * 0.30
			+ side * sin(a) * s * 0.19)
	c.draw_polygon(body, PackedColorArray([Color(0.12, 0.22, 0.42)]))
	# air tank on the back, gauge colour follows remaining air
	var tank_col: Color = Color(0.35, 0.85, 0.55) if air > 30.0 \
		else Color(0.95, 0.40, 0.32)
	c.draw_line(p - fwd * s * 0.16, p + fwd * s * 0.10,
		Color(0.85, 0.88, 0.92), s * 0.17, true)
	c.draw_line(p - fwd * s * 0.16, p - fwd * s * 0.16
		+ fwd * s * 0.26 * clampf(air / 100.0, 0.0, 1.0),
		tank_col, s * 0.17, true)
	# arms paddling
	for sx2 in [-1.0, 1.0]:
		var sh: Vector2 = p + fwd * s * 0.16 + side * sx2 * s * 0.17
		var hand: Vector2 = sh + fwd * s * 0.16 \
			+ side * sx2 * s * (0.10 + (kick / s) * sx2)
		c.draw_line(sh, hand, Color(0.12, 0.22, 0.42), s * 0.11, true)
		c.draw_circle(hand, s * 0.065, Color(0.98, 0.80, 0.64))
	# head, mask, snorkel bubbles
	var head: Vector2 = p + fwd * s * 0.38
	c.draw_circle(head, s * 0.19, Color(0.98, 0.80, 0.64))
	c.draw_arc(head - fwd * s * 0.03, s * 0.19,
		fwd.angle() + PI * 0.55, fwd.angle() + PI * 1.45, 14,
		Color(0.25, 0.16, 0.10), s * 0.13, true)
	c.draw_line(head - side * s * 0.15 + fwd * s * 0.06,
		head + side * s * 0.15 + fwd * s * 0.06,
		Color(0.15, 0.55, 0.75), s * 0.15, true)
	for sx3 in [-1.0, 1.0]:
		c.draw_circle(head + fwd * s * 0.09 + side * sx3 * s * 0.075,
			s * 0.038, Color(0.08, 0.12, 0.18))
	if moving or (vents.has(player_cell) and move_target.x < 0):
		for k in 3:
			var t: float = fmod(elapsed * 0.9 + float(k) * 0.33, 1.0)
			var bp: Vector2 = head + fwd * s * 0.10 \
				+ Vector2(sin(elapsed * 4.0 + float(k)) * 3.0,
					-t * s * 0.42)
			c.draw_arc(bp, 3.0 + t * 4.0, 0, TAU, 10,
				Color(0.85, 0.97, 1.0, 0.8 - t * 0.5), 2.0, true)

# Patch Pass 3 viewport: fixed 1280x720 scene centred on tall/wide/
# tablet screens. draw_game draws at +_scene_off(), press/drag/release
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
	# --- reef board ---
	var board := Rect2(origin - Vector2(12, 12),
		Vector2(cell_px * float(cols) + 24.0,
			cell_px * float(rows) + 24.0))
	rrect(c, board.grow(6.0), 26, Color(0.05, 0.20, 0.28),
		Color(0.45, 0.90, 0.85, 0.45), 2)
	rrect(c, board, 20, Color(0.07, 0.26, 0.34))
	for y in rows:
		for x in cols:
			var p := Vector2i(x, y)
			if walls.has(p):
				continue
			var rect := Rect2(origin + Vector2(float(x) * cell_px,
				float(y) * cell_px), Vector2(cell_px, cell_px))
			var sand: Color = Color(0.13, 0.38, 0.44) \
				if (x + y) % 2 == 0 else Color(0.11, 0.34, 0.40)
			if visited.has(p):
				sand = sand.lightened(0.08)
			c.draw_rect(rect, sand)
			# caustic shimmer
			var ph: float = _hash2(x, y, 9) * TAU
			c.draw_arc(rect.get_center(), cell_px * 0.30,
				ph + elapsed * 0.7, ph + elapsed * 0.7 + 1.6, 10,
				Color(0.65, 0.95, 1.0, 0.16), 2.5, true)
	for p in walls.keys():
		_draw_coral(c, p)
	# start label
	rrect(c, Rect2(_center(start_cell) + Vector2(-cell_px * 0.40,
		cell_px * 0.30), Vector2(cell_px * 0.80, 17)), 8,
		Color(0, 0, 0, 0.55))
	dtext(c, "START", _center(start_cell)
		+ Vector2(0, cell_px * 0.30 + 9), 13, Color(1, 1, 1, 0.95))
	for p in vents.keys():
		_draw_vent(c, p)
	for p in pearls.keys():
		_draw_pearl(c, p)
	_draw_grotto(c, _center(exit_cell), cell_px * 0.98)
	# turtle telegraph: dotted swim path to its goal
	if str(turtle["state"]) in ["incoming", "leaving"]:
		var path: Array = turtle["path"]
		var prev_px: Vector2 = _pos_px(turtle["pos"])
		for cell_v in path:
			var cp: Vector2 = _center(cell_v)
			var dots: int = 3
			for k in dots:
				c.draw_circle(prev_px.lerp(cp,
					float(k + 1) / float(dots + 1)), 3.4,
					Color(0.65, 1.0, 0.75, 0.45))
			prev_px = cp
	if str(turtle["state"]) != "absent":
		_draw_turtle(c, _pos_px(turtle["pos"]), cell_px * 0.98,
			turtle["face"])
		if str(turtle["state"]) == "loiter":
			# countdown ring: it will wander off
			var tc: Vector2 = _pos_px(turtle["pos"])
			var frac: float = clampf(float(turtle["loiter"])
				/ minf(7.0 + float(level) * 0.5, 11.0), 0.0, 1.0)
			c.draw_arc(tc, cell_px * 0.52, -PI / 2.0,
				-PI / 2.0 + frac * TAU, 28,
				Color(0.65, 1.0, 0.75, 0.85), 4.0, true)
	_draw_diver(c, _pos_px(player_pos), cell_px * 0.96)
	# --- side panel: air, pearls, legend, message, D-pad ---
	var panel := Rect2(952, 92, 304, 600)
	rrect(c, panel, 24, Color(0.03, 0.13, 0.18, 0.92),
		Color(1, 1, 1, 0.28), 2)
	dtext(c, "AIR", Vector2(1104, 120), 26, accent2())
	var bar := Rect2(976, 138, 256, 34)
	rrect(c, bar, 17, Color(0.02, 0.08, 0.12, 0.95),
		Color(1, 1, 1, 0.40), 2)
	var afrac: float = clampf(air / 100.0, 0.0, 1.0)
	if afrac > 0.02:
		var acol: Color = Color(0.25, 0.85, 0.70) if air > 30.0 \
			else Color(0.95, 0.42, 0.32)
		if air <= 15.0 and sin(elapsed * 8.0) > 0.0:
			acol = Color(1.0, 0.25, 0.20)
		rrect(c, Rect2(bar.position + Vector2(3, 3),
			Vector2((bar.size.x - 6.0) * afrac, bar.size.y - 6.0)),
			14, acol)
	dtext(c, "%d%%" % int(ceil(air)), bar.get_center(), 25,
		Color(1, 1, 1, 0.98))
	_draw_pearl_icon(c, Vector2(1006, 202), 30.0)
	dtext(c, "Pearls %d/%d" % [pearls_got, pearls_need],
		Vector2(1136, 202), 27, Color(1.0, 0.92, 0.75))
	dtext(c, "Reach the grotto!" if pearls_got >= pearls_need
		else "Pearls open the grotto", Vector2(1104, 238), 23,
		Color(0.55, 1.0, 0.85) if pearls_got >= pearls_need
		else Color(1, 1, 1, 0.90))
	c.draw_line(Vector2(976, 260), Vector2(1232, 260),
		Color(1, 1, 1, 0.22), 2.0, true)
	# legend: vent + turtle
	_draw_vent_icon(c, Vector2(1004, 294), 34.0)
	dtext(c, "vent = rest for air", Vector2(1130, 294), 21,
		Color(1, 1, 1, 0.94))
	_draw_turtle(c, Vector2(1004, 340), 44.0, Vector2(1, 0))
	dtext(c, "turtle blocks vents", Vector2(1130, 340), 21,
		Color(0.75, 1.0, 0.82))
	# message pill (clear of score popups on the board)
	if msg_t > 0.0 and msg != "":
		rrect(c, Rect2(964, 364, 280, 58), 24, Color(0, 0, 0, 0.52))
		dtext(c, msg, Vector2(1104, 393), 22, accent())
	# D-pad
	for dir in dpad.keys():
		var r: Rect2 = dpad[dir]
		var active: bool = dir == want_dir and dir != Vector2i.ZERO
		rrect(c, r, 20, Color(0.16, 0.42, 0.50) if active
			else Color(0.08, 0.24, 0.32, 0.95),
			Color(1, 1, 1, 0.45 if active else 0.28), 2)
		var ctr: Vector2 = r.get_center()
		if dir == Vector2i.ZERO:
			# stop / breathe button: bubble glyph
			c.draw_arc(ctr + Vector2(-8, 6), 11.0, 0, TAU, 16,
				Color(0.80, 0.97, 1.0), 3.0, true)
			c.draw_arc(ctr + Vector2(12, -10), 7.0, 0, TAU, 12,
				Color(0.80, 0.97, 1.0), 2.5, true)
			dtext(c, "REST", ctr + Vector2(0, 26), 18, accent2())
		else:
			var fwd := Vector2(dir)
			var side := Vector2(-fwd.y, fwd.x)
			c.draw_polygon(PackedVector2Array([
				ctr + fwd * 20.0, ctr - fwd * 12.0 + side * 16.0,
				ctr - fwd * 12.0 - side * 16.0]),
				PackedColorArray([Color(1, 1, 1, 0.95)]))
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func _draw_pearl_icon(c: Control, center: Vector2, s: float) -> void:
	c.draw_circle(center + Vector2(0, s * 0.16), s * 0.42,
		Color(0.96, 0.72, 0.74))
	c.draw_circle(center - Vector2(0, s * 0.06), s * 0.26,
		Color(0.99, 0.96, 0.90))
	c.draw_arc(center - Vector2(0, s * 0.06), s * 0.26, 0, TAU, 18,
		Color(0.85, 0.78, 0.68), 2.5, true)
	c.draw_circle(center + Vector2(-s * 0.09, -s * 0.16), s * 0.08,
		Color(1, 1, 1))

func _draw_vent_icon(c: Control, center: Vector2, s: float) -> void:
	for k in 7:
		var a: float = float(k) / 7.0 * TAU
		c.draw_circle(center + Vector2(cos(a), sin(a) * 0.72)
			* s * 0.36, s * 0.14, Color(0.30, 0.36, 0.42))
	c.draw_circle(center, s * 0.32, Color(0.13, 0.30, 0.38))
	c.draw_arc(center, s * 0.32, 0, TAU, 20, accent2(), 3.0, true)
	for k in 3:
		var t: float = fmod(elapsed * 0.55 + float(k) * 0.33, 1.0)
		c.draw_arc(center + Vector2(0, -s * 0.10 - t * s * 0.45),
			s * (0.08 + t * 0.07), 0, TAU, 12,
			Color(0.80, 0.97, 1.0, 0.9 - t * 0.5), 2.5, true)

func selftest_step(i: int) -> void:
	# Bot: BFS to the nearest pearl until the quota is met, then the
	# grotto; when air runs low it swims to the nearest free vent
	# and rests there to refill (summoning the turtle, then routing
	# around it). Short browsing pauses pace it so it cannot finish
	# during the screenshot sequence.
	if i < 200 and (i % 90) >= 72 and air > 45.0:
		want_dir = Vector2i.ZERO
		return
	var anchor: Vector2i = move_target if move_target.x >= 0 \
		else player_cell
	var blocked: Dictionary = _turtle_blocked()
	if pearls_got < pearls_need:
		blocked[exit_cell] = true
	# resting on a vent (or swimming onto one): stay until full
	if vents.has(anchor) and air < 93.0 \
			and (air < 60.0 or vent_use_cell == player_cell):
		want_dir = Vector2i.ZERO
		return
	var goal := Vector2i(-1, -1)
	if air < 52.0:
		var best_d: int = 9999
		for v in vents.keys():
			if blocked.has(v):
				continue
			if anchor == v:
				best_d = 0
				goal = v
				continue
			var path0: Array = _bfs_path(anchor, v, blocked)
			if not path0.is_empty() and path0.size() < best_d:
				best_d = path0.size()
				goal = v
	if goal.x < 0 and pearls_got < pearls_need:
		var best_d2: int = 9999
		for p in pearls.keys():
			var path1: Array = _bfs_path(anchor, p, blocked)
			if not path1.is_empty() and path1.size() < best_d2:
				best_d2 = path1.size()
				goal = p
	if goal.x < 0:
		goal = exit_cell
		blocked.erase(exit_cell)
	var path: Array = _bfs_path(anchor, goal, blocked)
	if path.is_empty():
		want_dir = Vector2i.ZERO
		return
	_set_want(path[0] - anchor)

# Menu motif (extracted verbatim from core draw_menu_art, "coralmaze" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	center.y += 26
	# coral maze: diver resting on a bubble vent while the
	# curious turtle swims in to park on it, pearl beyond
	var cmd_panel := Rect2(center + Vector2(-196, -152),
		Vector2(392, 304))
	rrect(c, cmd_panel, 30, Color(0.07, 0.34, 0.44))
	# sandy channel winding through the reef
	var cmd_chan: Array = [Vector2(-158, 96), Vector2(-96, 84),
		Vector2(-88, -6), Vector2(6, -22), Vector2(20, 66),
		Vector2(104, 78), Vector2(156, 44)]
	for cmd_pass in 2:
		var cmd_w: float = 74.0 if cmd_pass == 0 else 60.0
		var cmd_col := Color(0.10, 0.42, 0.50) \
			if cmd_pass == 0 else Color(0.16, 0.52, 0.58)
		for cmd_k in range(1, cmd_chan.size()):
			c.draw_line(center + (cmd_chan[cmd_k - 1] as Vector2),
				center + (cmd_chan[cmd_k] as Vector2),
				cmd_col, cmd_w, true)
		for cmd_p in cmd_chan:
			c.draw_circle(center + (cmd_p as Vector2),
				cmd_w * 0.5, cmd_col)
	# coral heads filling the rest of the maze
	var cmd_corals: Array = [
		[-158, -108, 0], [-84, -118, 1], [-8, -104, 2],
		[66, -118, 3], [142, -104, 4], [-156, -30, 5],
		[156, -34, 0], [-150, 104, 2], [-30, 100, 1],
		[58, 106, 5], [150, 102, 3], [104, -34, 1],
		[-40, -128, 4], [110, 108, 0]]
	var cmd_ccols: Array = [Color(0.96, 0.48, 0.38),
		Color(0.98, 0.62, 0.30), Color(0.85, 0.38, 0.55),
		Color(0.62, 0.42, 0.85), Color(0.95, 0.45, 0.62),
		Color(0.90, 0.55, 0.25)]
	for cmd_ci in cmd_corals:
		var cmd_base: Vector2 = center + Vector2(
			float(cmd_ci[0]), float(cmd_ci[1]) + 26.0)
		var cmd_cc: Color = cmd_ccols[int(cmd_ci[2])]
		for cmd_arm in 3:
			var cmd_spread: float = (float(cmd_arm) - 1.0) * 17.0
			var cmd_tip: Vector2 = cmd_base + Vector2(
				cmd_spread + sin(time_alive * 1.6
					+ float(cmd_ci[0])) * 2.0,
				-40.0 - float(cmd_arm % 2) * 12.0)
			var cmd_mid: Vector2 = cmd_base + Vector2(
				cmd_spread * 0.45, -24.0)
			c.draw_line(cmd_base, cmd_mid,
				cmd_cc.darkened(0.18), 13.0, true)
			c.draw_line(cmd_mid, cmd_tip, cmd_cc, 10.0, true)
			c.draw_circle(cmd_tip, 7.5, cmd_cc.lightened(0.25))
		c.draw_circle(cmd_base, 15.0, cmd_cc.darkened(0.28))
	# bubble vent, bottom left of the channel
	var cmd_vent: Vector2 = center + Vector2(-118, 88)
	for cmd_k2 in 7:
		var cmd_a: float = float(cmd_k2) / 7.0 * TAU
		c.draw_circle(cmd_vent + Vector2(cos(cmd_a) * 30.0,
			sin(cmd_a) * 21.0), 11.0, Color(0.30, 0.36, 0.42))
	c.draw_circle(cmd_vent, 26.0, Color(0.13, 0.30, 0.38))
	c.draw_arc(cmd_vent, 26.0, 0, TAU, 24, accent2(), 3.5, true)
	for cmd_k3 in 5:
		var cmd_t: float = fmod(time_alive * 0.55
			+ float(cmd_k3) * 0.21, 1.0)
		var cmd_bp: Vector2 = cmd_vent + Vector2(
			sin(time_alive * 3.0 + float(cmd_k3) * 1.7) * 7.0,
			-8.0 - cmd_t * 52.0)
		c.draw_arc(cmd_bp, 4.5 + cmd_t * 5.0, 0, TAU, 14,
			Color(0.80, 0.97, 1.0, 0.9 - cmd_t * 0.5), 2.5, true)
	# pearl in its clam, top right
	var cmd_pearl: Vector2 = center + Vector2(138, -72)
	c.draw_circle(cmd_pearl, 34.0,
		Color(1.0, 0.92, 0.78, 0.28))
	for cmd_sx in [-1.0, 1.0]:
		c.draw_polygon(PackedVector2Array([
			cmd_pearl + Vector2(0, 18),
			cmd_pearl + Vector2(cmd_sx * 34, 8),
			cmd_pearl + Vector2(cmd_sx * 30, -20),
			cmd_pearl + Vector2(cmd_sx * 9, -27),
			cmd_pearl + Vector2(0, -14)]),
			PackedColorArray([Color(0.85, 0.52, 0.62)]))
	c.draw_circle(cmd_pearl + Vector2(0, 14), 26.0,
		Color(0.96, 0.72, 0.74))
	c.draw_circle(cmd_pearl - Vector2(0, 4), 15.0,
		Color(0.99, 0.96, 0.90))
	c.draw_circle(cmd_pearl + Vector2(-5, -10), 5.0,
		Color(1, 1, 1))
	# exit grotto arch, right end of the channel
	var cmd_grot: Vector2 = center + Vector2(146, 52)
	for cmd_k4 in 7:
		var cmd_a2: float = PI + float(cmd_k4) / 6.0 * PI
		c.draw_circle(cmd_grot + Vector2(cos(cmd_a2) * 34.0,
			sin(cmd_a2) * 38.0 + 14.0), 14.0,
			Color(0.32, 0.38, 0.46))
	c.draw_circle(cmd_grot + Vector2(0, 10), 20.0,
		Color(0.55, 0.95, 0.85))
	c.draw_polygon(star_points(cmd_grot + Vector2(0, 2),
		12.0, 5.5), PackedColorArray([Color(1.0, 0.90, 0.45)]))
	# diver resting over the vent, bubbles rising
	var cmd_div: Vector2 = center + Vector2(-96, 34
		+ sin(time_alive * 2.6) * 3.0)
	for cmd_sx2 in [-1.0, 1.0]:
		var cmd_foot: Vector2 = cmd_div + Vector2(-38,
			cmd_sx2 * 12.0
			+ sin(time_alive * 3.0) * 4.0 * cmd_sx2)
		c.draw_line(cmd_div + Vector2(-16, cmd_sx2 * 10.0),
			cmd_foot, Color(0.10, 0.16, 0.30), 12.0, true)
		c.draw_polygon(PackedVector2Array([cmd_foot,
			cmd_foot + Vector2(-20, cmd_sx2 * 9.0),
			cmd_foot + Vector2(-22, -cmd_sx2 * 4.0)]),
			PackedColorArray([Color(1.0, 0.80, 0.25)]))
	var cmd_body := PackedVector2Array()
	for cmd_k5 in 16:
		var cmd_a3: float = float(cmd_k5) / 16.0 * TAU
		cmd_body.append(cmd_div + Vector2(cos(cmd_a3) * 30.0,
			sin(cmd_a3) * 18.0))
	c.draw_polygon(cmd_body,
		PackedColorArray([Color(0.12, 0.22, 0.42)]))
	c.draw_line(cmd_div + Vector2(-16, 0),
		cmd_div + Vector2(10, 0), Color(0.85, 0.88, 0.92),
		16.0, true)
	c.draw_line(cmd_div + Vector2(-16, 0),
		cmd_div + Vector2(2, 0), Color(0.35, 0.85, 0.55), 16.0, true)
	var cmd_head: Vector2 = cmd_div + Vector2(38, 0)
	c.draw_circle(cmd_head, 18.0, Color(0.98, 0.80, 0.64))
	c.draw_line(cmd_head + Vector2(5, -14),
		cmd_head + Vector2(5, 14), Color(0.15, 0.55, 0.75),
		14.0, true)
	c.draw_circle(cmd_head + Vector2(9, -7), 3.6,
		Color(0.08, 0.12, 0.18))
	c.draw_circle(cmd_head + Vector2(9, 7), 3.6,
		Color(0.08, 0.12, 0.18))
	# the curious turtle swimming in, dotted path to vent
	var cmd_turt: Vector2 = center + Vector2(52
		+ sin(time_alive * 0.9) * 8.0, 58)
	for cmd_k6 in 6:
		var cmd_dp: Vector2 = cmd_turt.lerp(cmd_vent,
			float(cmd_k6 + 1) / 7.0)
		c.draw_circle(cmd_dp, 3.6,
			Color(0.65, 1.0, 0.75, 0.55))
	var cmd_paddle: float = sin(time_alive * 7.0) * 5.0
	for cmd_sx3 in [-1.0, 1.0]:
		for cmd_fx in [22.0, -24.0]:
			var cmd_fp: Vector2 = cmd_turt + Vector2(cmd_fx,
				cmd_sx3 * 30.0)
			var cmd_tip2: Vector2 = cmd_fp + Vector2(
				cmd_paddle * (1.0 if cmd_fx > 0.0 else -1.0),
				cmd_sx3 * 18.0)
			c.draw_line(cmd_fp, cmd_tip2,
				Color(0.30, 0.62, 0.42), 12.0, true)
			c.draw_circle(cmd_tip2, 8.0,
				Color(0.36, 0.70, 0.46))
	var cmd_shell := PackedVector2Array()
	for cmd_k7 in 20:
		var cmd_a4: float = float(cmd_k7) / 20.0 * TAU
		cmd_shell.append(cmd_turt + Vector2(cos(cmd_a4) * 40.0,
			sin(cmd_a4) * 32.0))
	c.draw_polygon(cmd_shell,
		PackedColorArray([Color(0.24, 0.55, 0.36)]))
	var cmd_inner := PackedVector2Array()
	for cmd_k8 in 20:
		var cmd_a5: float = float(cmd_k8) / 20.0 * TAU
		cmd_inner.append(cmd_turt + Vector2(cos(cmd_a5) * 29.0,
			sin(cmd_a5) * 22.0))
	c.draw_polygon(cmd_inner,
		PackedColorArray([Color(0.34, 0.68, 0.42)]))
	for cmd_k9 in 5:
		c.draw_arc(cmd_turt + Vector2(
			(float(cmd_k9) - 2.0) * 12.0, 0), 8.0, 0, TAU, 12,
			Color(0.18, 0.42, 0.26, 0.9), 2.5, true)
	var cmd_thead: Vector2 = cmd_turt + Vector2(-48, 0)
	c.draw_circle(cmd_thead, 16.0, Color(0.42, 0.76, 0.50))
	c.draw_circle(cmd_thead + Vector2(-5, -6), 4.2,
		Color(0.08, 0.14, 0.12))
	c.draw_circle(cmd_thead + Vector2(-5, 6), 4.2,
		Color(0.08, 0.14, 0.12))
	rrect(c, cmd_panel, 30, Color(0, 0, 0, 0),
		Color(0.04, 0.20, 0.28), 8)
