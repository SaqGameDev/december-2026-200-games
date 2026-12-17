# Train Window Memory — memory pairs on a moving train. Picture cards
# scroll past the carriage window like scenery: each card enters
# face-up for a brief glimpse, then flips face-down as it travels.
# Tap two cards to flip them and match the pair before either one
# leaves the window — a card that scrolls out unmatched costs a
# heart, and its mate becomes a lost single you can tap to claim.
# Pairs are dealt so mates are never more than five cards apart, so
# every pair is matchable in time; the train speeds up each level.
extends "res://scripts/core.gd"

var cards: Array = []        # {id, pair, kind, x, state, t, orphan, seed}
var queue: Array = []        # upcoming {pair, kind, orphan}
var next_id: int = 0
var first_pick: int = -1     # card id flipped up, awaiting its mate
var first_t: float = 0.0     # seconds before the first pick flips back
var lock_t: float = 0.0      # mismatch pause
var pending: Array = []      # ids of a mismatched pair flipping back
var quota: int = 9
var collected: int = 0
var hearts: int = 3
var streak: int = 0
var speed: float = 82.0
var glimpse_dur: float = 1.55
var scroll_dist: float = 0.0
var dist_since_spawn: float = 0.0
var game_t: float = 0.0
var bot_seen: Dictionary = {}
var bot_next_i: int = 0
const CARD_W := 118.0
const CARD_H := 172.0
const CARD_Y := 336.0
const SPACING := 134.0
const SPAWN_X := 1210.0
const EXIT_X := 66.0

var kind_names := ["Mountain", "Sun", "Pine", "Cottage", "Bridge",
	"Sailboat", "Balloon", "Windmill", "Sheep", "Tent", "Lighthouse",
	"Signal"]
var kind_cols: Array[Color] = [
	Color(0.42, 0.48, 0.72), Color(0.98, 0.72, 0.22),
	Color(0.24, 0.58, 0.34), Color(0.85, 0.45, 0.32),
	Color(0.55, 0.42, 0.66), Color(0.22, 0.58, 0.78),
	Color(0.90, 0.36, 0.48), Color(0.72, 0.55, 0.30),
	Color(0.62, 0.66, 0.58), Color(0.88, 0.58, 0.24),
	Color(0.88, 0.30, 0.28), Color(0.30, 0.66, 0.62)]

func game_config() -> Dictionary:
	return {
		"title": "Train Window Memory",
		"subtitle": "Match pairs before they pass.",
		"howto": "Picture cards scroll past the train window like scenery. Each card enters face-up for a brief glimpse, then flips face-down as it travels — remember what you saw and where it is heading.\n\nTap a card to flip it up, then tap its mate. Match the pair to collect it. A flipped card turns back down after a few seconds, and a wrong pair flips back too. If a card leaves the window unmatched you lose a heart, and its mate becomes a lost single: tap it to claim it for a few points.\n\nMates are never dealt more than five cards apart, so every pair can be matched in time. Collect the quota of pairs before the journey ends. The train runs faster and glimpses get shorter on higher levels.",
		"hint": "Match pairs before they pass",
		"motif": "trainwindow",
		"has_levels": true,
		"bg_top": Color(0.10, 0.16, 0.30), "bg_bot": Color(0.05, 0.09, 0.18),
		"accent": Color(1.0, 0.62, 0.30), "accent2": Color(0.45, 0.85, 0.90),
		"panel": Color(0.06, 0.12, 0.20, 0.94),
	}

func _msg_pos() -> Vector2:
	return Vector2(640.0, 650.0)

func reset_game() -> void:
	quota = mini(8 + level, 16)
	collected = 0
	hearts = 3
	streak = 0
	speed = minf(82.0 + float(level - 1) * 11.0, 168.0)
	glimpse_dur = maxf(0.85, 1.55 - float(level - 1) * 0.09)
	scroll_dist = 0.0
	game_t = 0.0
	first_pick = -1
	first_t = 0.0
	lock_t = 0.0
	pending.clear()
	bot_seen.clear()
	bot_next_i = 0
	next_id = 0
	# deal pairs in blocks of three pairs, shuffled within the block,
	# so mates are never more than five cards apart in the stream
	var total_pairs := quota + 4
	queue.clear()
	var pair_id := 0
	while pair_id < total_pairs:
		var block_pairs := mini(3, total_pairs - pair_id)
		var kinds_avail: Array = []
		for k in kind_names.size():
			kinds_avail.append(k)
		kinds_avail.shuffle()
		var block: Array = []
		for b in block_pairs:
			block.append({"pair": pair_id, "kind": int(kinds_avail[b]),
				"orphan": false})
			block.append({"pair": pair_id, "kind": int(kinds_avail[b]),
				"orphan": false})
			pair_id += 1
		block.shuffle()
		for item in block:
			queue.append(item)
	cards.clear()
	# pre-fill the window so the journey is already rolling
	# Patch 11: was 8 cards from x=190 — the leftmost card left the
	# window before its glimpse even ended, a near-guaranteed heart
	# loss in the first seconds. Start further right.
	for i in 7:
		if queue.is_empty():
			break
		_spawn_card(320.0 + float(i) * SPACING,
			glimpse_dur + float(i) * 0.14)
	dist_since_spawn = 52.0

func _spawn_card(x: float, glimpse_t: float) -> void:
	var item: Dictionary = queue.pop_front()
	cards.append({"id": next_id, "pair": int(item["pair"]),
		"kind": int(item["kind"]), "x": x, "state": "glimpse",
		"t": glimpse_t, "orphan": bool(item["orphan"]),
		"seed": rng.randi_range(0, 40)})
	next_id += 1

func _card_by_id(id: int) -> Dictionary:
	for card in cards:
		if int(card["id"]) == id:
			return card
	return {}

func _card_rect(card: Dictionary) -> Rect2:
	return Rect2(float(card["x"]) - CARD_W / 2.0, CARD_Y - CARD_H / 2.0,
		CARD_W, CARD_H)

func press(pos: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 4 viewport
	if lock_t > 0.0:
		return
	# topmost card under the tap (rightmost drawn last)
	var hit: Dictionary = {}
	for card in cards:
		if str(card["state"]) == "matched":
			continue
		if _card_rect(card).has_point(pos):
			hit = card
	if hit.is_empty():
		return
	var id := int(hit["id"])
	# a lost single is claimed with one tap
	if bool(hit["orphan"]):
		hit["state"] = "matched"
		hit["t"] = 0.45
		if first_pick == id:
			first_pick = -1
		add_score(15, Vector2(float(hit["x"]), CARD_Y - 110.0), accent2())
		popup(_msg_pos(), "Lost single claimed", accent2())
		burst(Vector2(float(hit["x"]), CARD_Y), accent2(), 14, 210.0)
		sfx("collect", 1.1)
		buzz(16)
		return
	if str(hit["state"]) == "up":
		return
	hit["state"] = "up"
	hit["t"] = 0.0
	sfx("pop", 1.2)
	buzz(12)
	burst(Vector2(float(hit["x"]), CARD_Y - CARD_H / 2.0),
		Color(1.0, 0.90, 0.65), 8, 150.0)
	if first_pick < 0:
		first_pick = id
		first_t = 3.2
		return
	var first := _card_by_id(first_pick)
	if first.is_empty():
		first_pick = id
		first_t = 3.2
		return
	# Patch 11: match on picture alone. Kinds repeat across deal
	# blocks, so identical-looking cards from different pairs are
	# common on screen; requiring the dealt pair made them read as
	# a wrong pair. Any two cards showing the same picture match.
	if int(first["kind"]) == int(hit["kind"]):
		first["state"] = "matched"
		first["t"] = 0.45
		hit["state"] = "matched"
		hit["t"] = 0.45
		first_pick = -1
		collected += 1
		streak += 1
		var mid := Vector2((float(first["x"]) + float(hit["x"])) / 2.0,
			CARD_Y - 116.0)
		add_score(100 + (streak - 1) * 25, mid, accent())
		burst(Vector2(float(first["x"]), CARD_Y), accent(), 20, 270.0)
		burst(Vector2(float(hit["x"]), CARD_Y), accent(), 20, 270.0)
		sfx("success", 0.95 + float(streak) * 0.06)
		buzz(24)
		if collected >= quota:
			add_score(hearts * 100)
			game_over(true, "Quota collected with %d hearts to spare. " \
				% hearts + "Next station, please!")
	else:
		streak = 0
		pending = [first_pick, id]
		lock_t = 0.8
		first_pick = -1
		popup(_msg_pos(), "Not a pair — watch them pass",
			Color(1.0, 0.62, 0.42))
		sfx("fail", 1.2)
		buzz(36)

func _card_left(card: Dictionary) -> void:
	var id := int(card["id"])
	if first_pick == id:
		first_pick = -1
	if pending.has(id):
		pending.clear()
		lock_t = 0.0
	if bool(card["orphan"]):
		return
	# the mate, wherever it is in the stream, becomes a lost single
	for other in cards:
		if int(other["pair"]) == int(card["pair"]) \
				and int(other["id"]) != id \
				and str(other["state"]) != "matched":
			other["orphan"] = true
	for item in queue:
		if int(item["pair"]) == int(card["pair"]):
			item["orphan"] = true
	hearts -= 1
	streak = 0
	do_shake(9.0)
	sfx("fail", 0.8)
	buzz(60)
	if hearts <= 0:
		game_over(false, "Three cards left the window unmatched.")
	else:
		popup(_msg_pos(), "A card left the window! %d hearts" % hearts,
			Color(1.0, 0.55, 0.45))

func tick_game(delta: float) -> void:
	game_t += delta
	var spd := minf(speed + float(collected) * 2.0, 178.0)
	scroll_dist += spd * delta
	# spawn from the right as the belt travels
	dist_since_spawn += spd * delta
	if dist_since_spawn >= SPACING and not queue.is_empty():
		dist_since_spawn -= SPACING
		_spawn_card(SPAWN_X, glimpse_dur)
	if lock_t > 0.0:
		lock_t -= delta
		if lock_t <= 0.0:
			for pid in pending:
				var pc := _card_by_id(int(pid))
				if not pc.is_empty() and str(pc["state"]) == "up":
					pc["state"] = "down"
			pending.clear()
	if first_pick >= 0:
		first_t -= delta
		if first_t <= 0.0:
			var fc := _card_by_id(first_pick)
			if not fc.is_empty() and str(fc["state"]) == "up":
				fc["state"] = "down"
			first_pick = -1
	var i := cards.size() - 1
	while i >= 0:
		var card: Dictionary = cards[i]
		card["x"] = float(card["x"]) - spd * delta
		var st := str(card["state"])
		if st == "glimpse":
			# the glimpse only counts once the card is inside the window
			if float(card["x"]) < 1130.0:
				card["t"] = float(card["t"]) - delta
				if float(card["t"]) <= 0.0:
					card["state"] = "down"
		elif st == "matched":
			card["t"] = float(card["t"]) - delta
			if float(card["t"]) <= 0.0:
				cards.remove_at(i)
				i -= 1
				continue
		if float(card["x"]) < EXIT_X and st != "matched":
			cards.remove_at(i)
			_card_left(card)
			if state != ST_PLAYING:
				return
		i -= 1
	# journey over: nothing left to collect
	if queue.is_empty() and cards.is_empty() and state == ST_PLAYING:
		if collected >= quota:
			game_over(true, "Quota collected. Next station, please!")
		else:
			game_over(false, "The journey ended at %d of %d pairs." \
				% [collected, quota])

func hud_text() -> String:
	return "Pairs %d/%d ♥%d" % [collected, quota, hearts]

# ---------------------------------------------------------------- drawing
func _ellipse(c: Control, center: Vector2, rx: float, ry: float, colr: Color) -> void:
	var pts := PackedVector2Array()
	for i in 28:
		var a := TAU * float(i) / 28.0
		pts.append(center + Vector2(cos(a) * rx, sin(a) * ry))
	c.draw_polygon(pts, PackedColorArray([colr]))

func _draw_kind_icon(c: Control, pos: Vector2, kind: int, r: float) -> void:
	var colr: Color = kind_cols[kind]
	var dark := Color(0.16, 0.18, 0.28)
	match kind:
		0: # mountain with snow cap
			c.draw_polygon(PackedVector2Array([pos + Vector2(-r, r * 0.8),
				pos + Vector2(-r * 0.1, -r * 0.85),
				pos + Vector2(r * 0.45, r * 0.1),
				pos + Vector2(r * 0.72, -r * 0.35),
				pos + Vector2(r, r * 0.8)]), PackedColorArray([colr]))
			c.draw_polygon(PackedVector2Array([pos + Vector2(-r * 0.34, -r * 0.38),
				pos + Vector2(-r * 0.1, -r * 0.85),
				pos + Vector2(r * 0.14, -r * 0.38),
				pos + Vector2(0, -r * 0.52)]),
				PackedColorArray([Color(0.97, 0.98, 1.0)]))
		1: # sun
			for k in 8:
				var a := float(k) * TAU / 8.0
				c.draw_line(pos + Vector2(cos(a), sin(a)) * r * 0.62,
					pos + Vector2(cos(a), sin(a)) * r * 0.95, colr, r * 0.18, true)
			c.draw_circle(pos, r * 0.55, colr)
			c.draw_circle(pos + Vector2(-r * 0.18, -r * 0.1), r * 0.09, dark)
			c.draw_circle(pos + Vector2(r * 0.18, -r * 0.1), r * 0.09, dark)
			c.draw_arc(pos + Vector2(0, r * 0.08), r * 0.28,
				PI * 0.15, PI * 0.85, 14, dark, r * 0.1, true)
		2: # pine tree
			c.draw_rect(Rect2(pos.x - r * 0.12, pos.y + r * 0.45,
				r * 0.24, r * 0.45), Color(0.42, 0.28, 0.16))
			for tier in 3:
				var tw := r * (1.5 - float(tier) * 0.38)
				var ty := pos.y + r * 0.55 - float(tier) * r * 0.48
				c.draw_polygon(PackedVector2Array([
					pos + Vector2(-tw / 2.0, ty - pos.y),
					pos + Vector2(tw / 2.0, ty - pos.y),
					pos + Vector2(0, ty - pos.y - r * 0.72)]),
					PackedColorArray([colr.darkened(float(tier) * 0.08)]))
		3: # cottage
			rrect(c, Rect2(pos.x - r * 0.62, pos.y - r * 0.05,
				r * 1.24, r * 0.85), 5, Color(0.96, 0.90, 0.78),
				dark, 3)
			c.draw_polygon(PackedVector2Array([pos + Vector2(-r * 0.8, -r * 0.02),
				pos + Vector2(r * 0.8, -r * 0.02),
				pos + Vector2(0, -r * 0.85)]), PackedColorArray([colr]))
			rrect(c, Rect2(pos.x - r * 0.18, pos.y + r * 0.28,
				r * 0.36, r * 0.52), 4, Color(0.42, 0.28, 0.16))
			c.draw_rect(Rect2(pos.x + r * 0.34, pos.y + r * 0.16,
				r * 0.3, r * 0.3), Color(1.0, 0.85, 0.45))
			c.draw_rect(Rect2(pos.x + r * 0.42, pos.y - r * 0.78,
				r * 0.24, r * 0.42), Color(0.55, 0.42, 0.36))
		4: # bridge over a river
			c.draw_arc(pos + Vector2(0, r * 0.55), r * 0.85,
				PI, TAU, 24, colr, r * 0.22, true)
			c.draw_line(pos + Vector2(-r, -r * 0.3),
				pos + Vector2(r, -r * 0.3), colr, r * 0.2, true)
			for k in 5:
				var lx := pos.x + (float(k) - 2.0) * r * 0.42
				c.draw_line(Vector2(lx, pos.y - r * 0.3),
					Vector2(lx, pos.y + r * 0.3), colr, r * 0.12, true)
			c.draw_line(pos + Vector2(-r, r * 0.78),
				pos + Vector2(r, r * 0.78), Color(0.35, 0.65, 0.90), r * 0.16, true)
			c.draw_line(pos + Vector2(-r * 0.6, r * 0.95),
				pos + Vector2(r * 0.5, r * 0.95),
				Color(0.35, 0.65, 0.90), r * 0.12, true)
		5: # sailboat
			c.draw_polygon(PackedVector2Array([pos + Vector2(-r * 0.85, r * 0.45),
				pos + Vector2(r * 0.85, r * 0.45),
				pos + Vector2(r * 0.55, r * 0.85),
				pos + Vector2(-r * 0.55, r * 0.85)]),
				PackedColorArray([Color(0.55, 0.36, 0.20)]))
			c.draw_line(pos + Vector2(0, r * 0.45), pos + Vector2(0, -r * 0.9),
				dark, r * 0.14, true)
			c.draw_polygon(PackedVector2Array([pos + Vector2(r * 0.08, -r * 0.85),
				pos + Vector2(r * 0.08, r * 0.35),
				pos + Vector2(r * 0.72, r * 0.35)]),
				PackedColorArray([colr]))
			c.draw_polygon(PackedVector2Array([pos + Vector2(-r * 0.08, -r * 0.7),
				pos + Vector2(-r * 0.08, r * 0.35),
				pos + Vector2(-r * 0.58, r * 0.35)]),
				PackedColorArray([Color(0.97, 0.94, 0.86)]))
		6: # hot-air balloon
			c.draw_circle(pos + Vector2(0, -r * 0.28), r * 0.68, colr)
			c.draw_polygon(PackedVector2Array([
				pos + Vector2(-r * 0.24, -r * 0.9),
				pos + Vector2(r * 0.24, -r * 0.9),
				pos + Vector2(r * 0.2, r * 0.3),
				pos + Vector2(-r * 0.2, r * 0.3)]),
				PackedColorArray([Color(0.97, 0.90, 0.78)]))
			c.draw_line(pos + Vector2(-r * 0.35, r * 0.28),
				pos + Vector2(-r * 0.22, r * 0.62), dark, r * 0.09, true)
			c.draw_line(pos + Vector2(r * 0.35, r * 0.28),
				pos + Vector2(r * 0.22, r * 0.62), dark, r * 0.09, true)
			rrect(c, Rect2(pos.x - r * 0.3, pos.y + r * 0.6,
				r * 0.6, r * 0.38), 4, Color(0.55, 0.38, 0.22))
		7: # windmill
			c.draw_polygon(PackedVector2Array([pos + Vector2(-r * 0.42, r * 0.9),
				pos + Vector2(r * 0.42, r * 0.9),
				pos + Vector2(r * 0.24, -r * 0.25),
				pos + Vector2(-r * 0.24, -r * 0.25)]),
				PackedColorArray([Color(0.94, 0.88, 0.76)]))
			c.draw_polygon(PackedVector2Array([pos + Vector2(-r * 0.34, -r * 0.22),
				pos + Vector2(r * 0.34, -r * 0.22),
				pos + Vector2(0, -r * 0.62)]), PackedColorArray([colr]))
			var hub := pos + Vector2(0, -r * 0.42)
			for k in 4:
				var a2 := float(k) * PI / 2.0 + 0.5
				var tip := hub + Vector2(cos(a2), sin(a2)) * r * 0.72
				c.draw_line(hub, tip, dark, r * 0.13, true)
				c.draw_polygon(PackedVector2Array([tip,
					tip + Vector2(cos(a2 + 1.57), sin(a2 + 1.57)) * r * 0.3,
					hub + Vector2(cos(a2), sin(a2)) * r * 0.3]),
					PackedColorArray([colr.lightened(0.25)]))
			c.draw_circle(hub, r * 0.14, dark)
			rrect(c, Rect2(pos.x - r * 0.16, pos.y + r * 0.42,
				r * 0.32, r * 0.48), 4, Color(0.42, 0.28, 0.16))
		8: # sheep
			for k in 7:
				var a3 := float(k) / 7.0 * TAU
				c.draw_circle(pos + Vector2(cos(a3) * r * 0.5,
					sin(a3) * r * 0.34 - r * 0.05), r * 0.34,
					Color(0.96, 0.94, 0.90))
			c.draw_circle(pos + Vector2(0, -r * 0.05), r * 0.48,
				Color(0.96, 0.94, 0.90))
			_ellipse(c, pos + Vector2(r * 0.72, -r * 0.18), r * 0.3, r * 0.36,
				Color(0.30, 0.28, 0.34))
			c.draw_circle(pos + Vector2(r * 0.8, -r * 0.28), r * 0.07,
				Color.WHITE)
			for k in 2:
				var lx2 := pos.x + (float(k) - 0.5) * r * 0.7
				c.draw_line(Vector2(lx2, pos.y + r * 0.4),
					Vector2(lx2, pos.y + r * 0.9),
					Color(0.30, 0.28, 0.34), r * 0.14, true)
		9: # tent
			c.draw_polygon(PackedVector2Array([pos + Vector2(-r, r * 0.8),
				pos + Vector2(r, r * 0.8), pos + Vector2(0, -r * 0.8)]),
				PackedColorArray([colr]))
			c.draw_polygon(PackedVector2Array([pos + Vector2(-r * 0.34, r * 0.8),
				pos + Vector2(r * 0.34, r * 0.8),
				pos + Vector2(0, -r * 0.12)]),
				PackedColorArray([Color(0.30, 0.20, 0.14)]))
			c.draw_line(pos, pos + Vector2(0, -r * 0.8),
				colr.darkened(0.3), r * 0.1, true)
			c.draw_polygon(PackedVector2Array([pos + Vector2(0, -r * 0.8),
				pos + Vector2(r * 0.42, -r * 0.68),
				pos + Vector2(0, -r * 0.52)]),
				PackedColorArray([Color(0.90, 0.34, 0.30)]))
		10: # lighthouse
			c.draw_polygon(PackedVector2Array([pos + Vector2(-r * 0.34, r * 0.9),
				pos + Vector2(r * 0.34, r * 0.9),
				pos + Vector2(r * 0.22, -r * 0.45),
				pos + Vector2(-r * 0.22, -r * 0.45)]),
				PackedColorArray([Color(0.96, 0.94, 0.90)]))
			for k in 2:
				var by := pos.y + r * (0.28 - float(k) * 0.52)
				var bw2 := r * (0.31 - float(k) * 0.045)
				c.draw_polygon(PackedVector2Array([
					Vector2(pos.x - bw2, by), Vector2(pos.x + bw2, by),
					Vector2(pos.x + bw2 - r * 0.03, by - r * 0.3),
					Vector2(pos.x - bw2 + r * 0.03, by - r * 0.3)]),
					PackedColorArray([colr]))
			rrect(c, Rect2(pos.x - r * 0.26, pos.y - r * 0.78,
				r * 0.52, r * 0.36), 4, Color(1.0, 0.85, 0.42), dark, 3)
			c.draw_polygon(PackedVector2Array([pos + Vector2(-r * 0.36, -r * 0.78),
				pos + Vector2(r * 0.36, -r * 0.78),
				pos + Vector2(0, -r * 1.05)]), PackedColorArray([dark]))
			c.draw_line(pos + Vector2(-r * 0.3, -r * 0.6),
				pos + Vector2(-r * 0.95, -r * 0.85),
				Color(1.0, 0.85, 0.42, 0.7), r * 0.12, true)
			c.draw_line(pos + Vector2(r * 0.3, -r * 0.6),
				pos + Vector2(r * 0.95, -r * 0.85),
				Color(1.0, 0.85, 0.42, 0.7), r * 0.12, true)
		11: # railway signal
			c.draw_line(pos + Vector2(0, r * 0.9), pos + Vector2(0, -r * 0.55),
				dark, r * 0.18, true)
			rrect(c, Rect2(pos.x - r * 0.3, pos.y - r * 0.95,
				r * 0.6, r * 0.95), 8, Color(0.18, 0.20, 0.28))
			c.draw_circle(pos + Vector2(0, -r * 0.68), r * 0.17,
				Color(0.92, 0.30, 0.28))
			c.draw_circle(pos + Vector2(0, -r * 0.28), r * 0.17,
				Color(0.35, 0.90, 0.45))
			c.draw_line(pos + Vector2(-r * 0.45, r * 0.9),
				pos + Vector2(r * 0.45, r * 0.9), dark, r * 0.16, true)

func _draw_card(c: Control, card: Dictionary) -> void:
	var x := float(card["x"])
	var st := str(card["state"])
	var alpha := 1.0
	var y_off := 0.0
	if st == "matched":
		var t := clampf(float(card["t"]) / 0.45, 0.0, 1.0)
		alpha = t
		y_off = (1.0 - t) * -46.0
	var rect := Rect2(x - CARD_W / 2.0, CARD_Y - CARD_H / 2.0 + y_off,
		CARD_W, CARD_H)
	var ctr := rect.get_center()
	# soft shadow on the windowsill
	_ellipse(c, Vector2(x, CARD_Y + CARD_H / 2.0 + 14.0), CARD_W * 0.46, 10,
		Color(0, 0, 0, 0.22 * alpha))
	if st == "down":
		# face down: deep teal back with a route line and window arch
		var back := Color(0.10, 0.34, 0.40, alpha)
		if bool(card["orphan"]):
			back = Color(0.34, 0.36, 0.40, alpha)
		rrect(c, rect, 16, back, Color(1, 1, 1, 0.65 * alpha), 3)
		rrect(c, rect.grow(-9), 12, Color(0, 0, 0, 0),
			Color(1.0, 0.85, 0.50, 0.75 * alpha), 2)
		c.draw_arc(ctr + Vector2(0, -18), 30.0, PI, TAU, 24,
			Color(1.0, 0.85, 0.50, 0.9 * alpha), 5.0, true)
		c.draw_line(ctr + Vector2(-30, -18), ctr + Vector2(-30, 34),
			Color(1.0, 0.85, 0.50, 0.9 * alpha), 5.0, true)
		c.draw_line(ctr + Vector2(30, -18), ctr + Vector2(30, 34),
			Color(1.0, 0.85, 0.50, 0.9 * alpha), 5.0, true)
		for k in 3:
			c.draw_circle(ctr + Vector2((float(k) - 1.0) * 26.0, 52),
				5.0, Color(1, 1, 1, 0.8 * alpha))
		if bool(card["orphan"]):
			# grey ribbon marks a lost single: tap to claim
			c.draw_polygon(PackedVector2Array([
				rect.position + Vector2(84, 0), rect.position + Vector2(106, 0),
				rect.position + Vector2(106, 44),
				rect.position + Vector2(95, 33),
				rect.position + Vector2(84, 44)]),
				PackedColorArray([Color(0.85, 0.85, 0.88, alpha)]))
			dtext(c, "?", ctr + Vector2(0, 6), 44,
				Color(1, 1, 1, 0.92 * alpha))
	else:
		# face up (glimpse / flipped / collecting)
		var face := Color(0.97, 0.94, 0.86, alpha)
		rrect(c, rect, 16, face, Color(0.30, 0.24, 0.20, alpha), 3)
		var band: Color = kind_cols[int(card["kind"])]
		band.a = alpha
		rrect(c, Rect2(rect.position, Vector2(CARD_W, 30)), 14, band)
		c.draw_rect(Rect2(rect.position + Vector2(0, 16),
			Vector2(CARD_W, 14)), band)
		_draw_kind_icon(c, ctr + Vector2(0, -8), int(card["kind"]), 42.0)
		var kname: String = kind_names[int(card["kind"])]
		# measured fit in the 118px card: short names bold 26,
		# 8-char names reg 24, "Lighthouse" reg 21 (116px)
		var ksize: int = 26 if kname.length() <= 7 \
			else (24 if kname.length() == 8 else 21)
		dtext(c, kname, ctr + Vector2(0, 62), ksize,
			Color(0.22, 0.20, 0.28, alpha), kname.length() <= 7)
		if bool(card["orphan"]):
			c.draw_polygon(PackedVector2Array([
				rect.position + Vector2(84, 0), rect.position + Vector2(106, 0),
				rect.position + Vector2(106, 44),
				rect.position + Vector2(95, 33),
				rect.position + Vector2(84, 44)]),
				PackedColorArray([Color(0.55, 0.57, 0.62, alpha)]))
	if int(card["id"]) == first_pick and st == "up":
		# selection ring + flip-back timer bar under the card
		c.draw_arc(ctr, CARD_W * 0.62, 0, TAU, 40, accent(), 5.0, true)
		var frac := clampf(first_t / 3.2, 0.0, 1.0)
		rrect(c, Rect2(x - 46, CARD_Y + CARD_H / 2.0 + 24, 92, 12), 6,
			Color(0, 0, 0, 0.45))
		rrect(c, Rect2(x - 46, CARD_Y + CARD_H / 2.0 + 24, 92.0 * frac, 12),
			6, accent())

func _draw_scene(c: Control) -> void:
	var w := 1280.0  # fixed scene width, Patch Pass 4 viewport
	var h := 720.0  # fixed scene height, Patch Pass 4 viewport
	# carriage interior wall above the window: route map + straps
	rrect(c, Rect2(430, 96, 420, 40), 12, Color(0.94, 0.92, 0.84),
		Color(0.45, 0.38, 0.30), 2)
	c.draw_line(Vector2(462, 116), Vector2(818, 116),
		Color(0.85, 0.35, 0.30), 5.0, true)
	for k in 6:
		var sx := 462.0 + float(k) * 71.2
		c.draw_circle(Vector2(sx, 116), 8.0, Color(0.94, 0.92, 0.84))
		c.draw_arc(Vector2(sx, 116), 8.0, 0, TAU, 18,
			Color(0.30, 0.28, 0.36), 3.5, true)
	var prog := clampf(float(collected) / float(maxi(quota, 1)), 0.0, 1.0)
	var train_x := 462.0 + prog * 356.0
	rrect(c, Rect2(train_x - 17, 104, 34, 18), 6, accent())
	c.draw_circle(Vector2(train_x - 9, 126), 5.0, Color(0.25, 0.24, 0.30))
	c.draw_circle(Vector2(train_x + 9, 126), 5.0, Color(0.25, 0.24, 0.30))
	for k in 3:
		var hx := 180.0 + float(k) * 460.0
		var sway := sin(game_t * 2.1 + float(k) * 1.7) * 7.0
		c.draw_line(Vector2(hx, 88), Vector2(hx + sway, 126),
			Color(0.55, 0.42, 0.30), 6.0, true)
		c.draw_arc(Vector2(hx + sway, 140), 15.0, 0, TAU, 22,
			Color(0.75, 0.60, 0.42), 6.0, true)
	# window opening: sky, parallax hills, passing poles and trees
	var win := Rect2(36, 150, w - 72, 372)
	rrect(c, win, 36, Color(0.55, 0.78, 0.92))
	c.draw_rect(Rect2(win.position + Vector2(0, 150),
		Vector2(win.size.x, 90)), Color(0.72, 0.86, 0.95))
	var sun := Vector2(190.0, 222.0)
	c.draw_circle(sun, 58.0, Color(1.0, 0.85, 0.45, 0.35))
	c.draw_circle(sun, 38.0, Color(1.0, 0.88, 0.52))
	for k in 4:
		var cx2 := fmod(240.0 + float(k) * 330.0 - scroll_dist * 0.12,
			1420.0) - 70.0
		var cy2 := 205.0 + float(k % 2) * 42.0
		_ellipse(c, Vector2(cx2, cy2), 62, 20, Color(1, 1, 1, 0.85))
		_ellipse(c, Vector2(cx2 + 38, cy2 + 6), 44, 16, Color(1, 1, 1, 0.8))
	# far hills
	var hill := PackedVector2Array()
	for s in 33:
		var hx2 := 36.0 + float(s) * (win.size.x / 32.0)
		hill.append(Vector2(hx2, 392.0 \
			+ sin((hx2 + scroll_dist * 0.30) * 0.006) * 46.0 \
			+ sin((hx2 + scroll_dist * 0.30) * 0.017) * 16.0))
	hill.append(Vector2(win.position.x + win.size.x, 522))
	hill.append(Vector2(36, 522))
	c.draw_polygon(hill, PackedColorArray([Color(0.38, 0.62, 0.52)]))
	# near meadow
	var meadow := PackedVector2Array()
	for s in 33:
		var mx := 36.0 + float(s) * (win.size.x / 32.0)
		meadow.append(Vector2(mx, 462.0 \
			+ sin((mx + scroll_dist * 0.62) * 0.008) * 22.0))
	meadow.append(Vector2(win.position.x + win.size.x, 522))
	meadow.append(Vector2(36, 522))
	c.draw_polygon(meadow, PackedColorArray([Color(0.42, 0.74, 0.42)]))
	# telegraph poles rushing past at belt speed
	for k in 5:
		var px := fmod(float(k) * 310.0 - scroll_dist, 1550.0)
		if px < 0.0:
			px += 1550.0
		px += 10.0
		if px < 46.0 or px > w - 46.0:
			continue
		c.draw_line(Vector2(px, 300), Vector2(px, 500),
			Color(0.36, 0.26, 0.18), 9.0, true)
		c.draw_line(Vector2(px - 34, 322), Vector2(px + 34, 322),
			Color(0.36, 0.26, 0.18), 7.0, true)
		c.draw_line(Vector2(px - 26, 348), Vector2(px + 26, 348),
			Color(0.36, 0.26, 0.18), 6.0, true)
	# windowsill the cards ride on
	rrect(c, Rect2(52, CARD_Y + CARD_H / 2.0 + 8, w - 104, 20), 9,
		Color(0.46, 0.32, 0.20), Color(0.62, 0.45, 0.28), 2)
	# interior panelling below the window
	rrect(c, Rect2(-ox(), 522, w + 2.0 * ox(), h - 522 + oy()), 0, Color(0.13, 0.10, 0.16))  # stretch panelling to edges
	for k in 6:
		var px2 := 110.0 + float(k) * 212.0
		c.draw_line(Vector2(px2, 600), Vector2(px2, h),
			Color(1, 1, 1, 0.06), 3.0, true)
	# seat backs in the bottom corners
	for side in 2:
		var seat_x := -30.0 if side == 0 else w - 250.0
		rrect(c, Rect2(seat_x, 616, 280, 130), 34, Color(0.16, 0.34, 0.44),
			Color(0.28, 0.52, 0.62), 3)
		rrect(c, Rect2(seat_x + 26, 640, 228, 60), 24,
			Color(0.20, 0.42, 0.54))

func _draw_frame(c: Control) -> void:
	var w := 1280.0  # fixed scene width, Patch Pass 4 viewport
	# curtains hide cards entering and leaving the window
	for side in 2:
		var cx0 := 36.0 if side == 0 else w - 124.0
		rrect(c, Rect2(cx0, 150, 88, 372), 26, Color(0.62, 0.22, 0.28),
			Color(0.45, 0.14, 0.20), 3)
		for k in 4:
			var fx := cx0 + 16.0 + float(k) * 19.0
			c.draw_line(Vector2(fx, 168), Vector2(fx, 504),
				Color(0.45, 0.14, 0.20, 0.8), 6.0, true)
		var tie_y := 400.0
		c.draw_line(Vector2(cx0 + 4, tie_y), Vector2(cx0 + 84, tie_y),
			Color(1.0, 0.82, 0.42), 8.0, true)
	# scalloped valance along the top
	for k in 12:
		var vx := 92.0 + float(k) * 100.0
		c.draw_circle(Vector2(vx, 158), 52.0, Color(0.62, 0.22, 0.28))
	rrect(c, Rect2(36, 146, w - 72, 34), 16, Color(0.68, 0.26, 0.32))
	# wooden window frame over everything
	rrect(c, Rect2(36, 150, w - 72, 372), 36, Color(0, 0, 0, 0),
		Color(0.40, 0.27, 0.17), 14)
	rrect(c, Rect2(36, 150, w - 72, 372), 36, Color(0, 0, 0, 0),
		Color(0.58, 0.41, 0.26), 4)

func _draw_panel(c: Control) -> void:
	var w := 1280.0  # fixed scene width, Patch Pass 4 viewport
	rrect(c, Rect2(150, 532, w - 300, 58), 24, panel_col(),
		Color(1, 1, 1, 0.22), 2)
	dtext(c, "Pairs", Vector2(216, 562), 27, ink())
	for i in quota:
		var pp := Vector2(282.0 + float(i) * 34.0, 560.0)
		var pcol := accent() if i < collected else Color(1, 1, 1, 0.20)
		c.draw_circle(pp, 12.0, pcol)
		c.draw_arc(pp, 12.0, 0, TAU, 22, Color(1, 1, 1, 0.5), 2.5, true)
	if streak >= 2:
		dtext(c, "Streak x%d" % streak, Vector2(880, 562), 27, accent2())
	for i in 3:
		var hp := Vector2(1010.0 + float(i) * 46.0, 560.0)
		var hcol := Color(0.95, 0.36, 0.42) if i < hearts \
			else Color(1, 1, 1, 0.22)
		c.draw_polygon(heart_points(hp, 17.0), PackedColorArray([hcol]))

# Patch Pass 4 viewport: fixed base-size scene centred on wide/
# tall/tablet screens. draw_game draws at +_scene_off(),
# press/drag/release subtract it, and burst/popup positions
# (scene coords) gain it here. Strict no-op at base size,
# where ox() == oy() == 0.
func _scene_off() -> Vector2:
	return Vector2(ox(), oy())
func burst(pos: Vector2, color: Color, count: int = 18,
		speed: float = 260.0) -> void:
	super.burst(pos + _scene_off(), color, count, speed)
func popup(pos: Vector2, text: String,
		color: Color = Color(1, 0.9, 0.4)) -> void:
	super.popup(pos + _scene_off(), text, color)

func draw_game(c: Control) -> void:
	c.draw_set_transform(scene_off(), 0.0, Vector2.ONE)  # Patch Pass 4 viewport
	_draw_scene(c)
	for card in cards:
		_draw_card(c, card)
	_draw_frame(c)
	_draw_panel(c)
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)  # Patch Pass 4 viewport

func selftest_step(i: int) -> void:
	# remember every card actually glimpsed or flipped
	for card in cards:
		if str(card["state"]) != "down":
			bot_seen[int(card["id"])] = int(card["kind"])
	if lock_t > 0.0 or i < bot_next_i:
		return
	bot_next_i = i + 11
	# claim a lost single when one is in reach
	for card in cards:
		if bool(card["orphan"]) and str(card["state"]) != "matched" \
				and float(card["x"]) > 130.0 and float(card["x"]) < 1140.0:
			press(_scene_off() + (Vector2(float(card["x"]), CARD_Y)))
			return
	if first_pick >= 0:
		var want := int(bot_seen.get(first_pick, -1))
		for card in cards:
			if int(card["id"]) != first_pick \
					and str(card["state"]) == "down" \
					and int(bot_seen.get(int(card["id"]), -2)) == want \
					and float(card["x"]) > 110.0:
				press(_scene_off() + (Vector2(float(card["x"]), CARD_Y)))
				return
		# mate not remembered yet: flip an unknown card, not the
		# one about to leave
		for card in cards:
			if str(card["state"]) == "down" \
					and not bot_seen.has(int(card["id"])) \
					and float(card["x"]) > 300.0:
				press(_scene_off() + (Vector2(float(card["x"]), CARD_Y)))
				return
		return
	# start on a remembered pair, leftmost card first
	var best: Dictionary = {}
	for a in cards:
		if str(a["state"]) != "down" or not bot_seen.has(int(a["id"])):
			continue
		for b in cards:
			if int(b["id"]) != int(a["id"]) \
					and str(b["state"]) == "down" \
					and int(bot_seen.get(int(b["id"]), -2)) \
						== int(bot_seen[int(a["id"])]) \
					and float(b["x"]) > 110.0:
				if best.is_empty() \
						or float(a["x"]) < float(best["x"]):
					best = a
	if not best.is_empty():
		press(_scene_off() + (Vector2(float(best["x"]), CARD_Y)))
		return
	# explore: flip an unknown card away from the exit edge
	for card in cards:
		if str(card["state"]) == "down" \
				and not bot_seen.has(int(card["id"])) \
				and float(card["x"]) > 300.0:
			press(_scene_off() + (Vector2(float(card["x"]), CARD_Y)))
			return

# Menu motif (extracted verbatim from core draw_menu_art, "trainwindow" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	# carriage window: scenery scrolling past, picture cards
	# riding the sill, curtains and a scalloped valance
	var twm_win := Rect2(center + Vector2(-196, -122),
		Vector2(392, 244))
	rrect(c, twm_win, 30, Color(0.55, 0.78, 0.92))
	c.draw_rect(Rect2(twm_win.position + Vector2(0, 96),
		Vector2(392, 60)), Color(0.72, 0.86, 0.95))
	var twm_sun: Vector2 = center + Vector2(-128, -76)
	c.draw_circle(twm_sun, 40.0, Color(1.0, 0.85, 0.45, 0.35))
	c.draw_circle(twm_sun, 26.0, Color(1.0, 0.88, 0.52))
	for twm_k in 3:
		var twm_cx: float = fmod(60.0 + float(twm_k) * 170.0 \
			- time_alive * 14.0, 510.0) - 255.0
		var twm_cy: float = -92.0 + float(twm_k % 2) * 30.0
		var twm_cloud := PackedVector2Array()
		for twm_s in 28:
			var twm_a: float = TAU * float(twm_s) / 28.0
			twm_cloud.append(center + Vector2(
				twm_cx + cos(twm_a) * 44.0,
				twm_cy + sin(twm_a) * 14.0))
		c.draw_polygon(twm_cloud,
			PackedColorArray([Color(1, 1, 1, 0.85)]))
	var twm_hill := PackedVector2Array()
	for twm_s in 25:
		var twm_hx: float = -196.0 + float(twm_s) * 16.4
		twm_hill.append(center + Vector2(twm_hx, 52.0 \
			+ sin((twm_hx + time_alive * 34.0) * 0.012) * 26.0))
	twm_hill.append(center + Vector2(196, 122))
	twm_hill.append(center + Vector2(-196, 122))
	c.draw_polygon(twm_hill,
		PackedColorArray([Color(0.38, 0.62, 0.52)]))
	var twm_meadow := PackedVector2Array()
	for twm_s in 25:
		var twm_mx: float = -196.0 + float(twm_s) * 16.4
		twm_meadow.append(center + Vector2(twm_mx, 92.0 \
			+ sin((twm_mx + time_alive * 62.0) * 0.016) * 13.0))
	twm_meadow.append(center + Vector2(196, 122))
	twm_meadow.append(center + Vector2(-196, 122))
	c.draw_polygon(twm_meadow,
		PackedColorArray([Color(0.42, 0.74, 0.42)]))
	for twm_k in 3:
		var twm_px: float = fmod(float(twm_k) * 190.0 \
			- time_alive * 88.0, 570.0)
		if twm_px < 0.0:
			twm_px += 570.0
		twm_px -= 250.0
		if twm_px > -180.0 and twm_px < 180.0:
			c.draw_line(center + Vector2(twm_px, -34),
				center + Vector2(twm_px, 108),
				Color(0.36, 0.26, 0.18), 7.0, true)
			c.draw_line(center + Vector2(twm_px - 24, -18),
				center + Vector2(twm_px + 24, -18),
				Color(0.36, 0.26, 0.18), 6.0, true)
	# windowsill the cards ride on
	rrect(c, Rect2(center + Vector2(-182, 78), Vector2(364, 15)), 7,
		Color(0.46, 0.32, 0.20), Color(0.62, 0.45, 0.28), 2)
	# three cards: face-up mountain, face-down, face-up sun
	var twm_cards: Array = [[-118.0, 0], [0.0, -1], [118.0, 1]]
	for twm_ci in twm_cards.size():
		var twm_off: float = float(twm_cards[twm_ci][0]) \
			+ sin(time_alive * 1.3 + float(twm_ci)) * 4.0
		var twm_kind: int = int(twm_cards[twm_ci][1])
		var twm_rect := Rect2(center + Vector2(twm_off - 44, -58),
			Vector2(88, 136))
		var twm_ctr: Vector2 = twm_rect.get_center()
		if twm_kind < 0:
			rrect(c, twm_rect, 13, Color(0.10, 0.34, 0.40),
				Color(1, 1, 1, 0.65), 3)
			rrect(c, twm_rect.grow(-8), 10, Color(0, 0, 0, 0),
				Color(1.0, 0.85, 0.50, 0.75), 2)
			c.draw_arc(twm_ctr + Vector2(0, -14), 23.0, PI, TAU,
				24, Color(1.0, 0.85, 0.50, 0.9), 4.5, true)
			c.draw_line(twm_ctr + Vector2(-23, -14),
				twm_ctr + Vector2(-23, 26),
				Color(1.0, 0.85, 0.50, 0.9), 4.5, true)
			c.draw_line(twm_ctr + Vector2(23, -14),
				twm_ctr + Vector2(23, 26),
				Color(1.0, 0.85, 0.50, 0.9), 4.5, true)
			for twm_k in 3:
				c.draw_circle(twm_ctr + Vector2(
					(float(twm_k) - 1.0) * 20.0, 42), 4.5,
					Color(1, 1, 1, 0.8))
		else:
			rrect(c, twm_rect, 13, Color(0.97, 0.94, 0.86),
				Color(0.30, 0.24, 0.20), 3)
			var twm_band: Color = Color(0.42, 0.48, 0.72) \
				if twm_kind == 0 else Color(0.98, 0.72, 0.22)
			rrect(c, Rect2(twm_rect.position, Vector2(88, 24)), 11,
				twm_band)
			c.draw_rect(Rect2(twm_rect.position + Vector2(0, 13),
				Vector2(88, 11)), twm_band)
			if twm_kind == 0:
				c.draw_polygon(PackedVector2Array([
					twm_ctr + Vector2(-32, 26),
					twm_ctr + Vector2(-3, -27),
					twm_ctr + Vector2(14, 3),
					twm_ctr + Vector2(23, -11),
					twm_ctr + Vector2(32, 26)]),
					PackedColorArray([Color(0.42, 0.48, 0.72)]))
				c.draw_polygon(PackedVector2Array([
					twm_ctr + Vector2(-11, -12),
					twm_ctr + Vector2(-3, -27),
					twm_ctr + Vector2(5, -12),
					twm_ctr + Vector2(-3, -16)]),
					PackedColorArray([Color(0.97, 0.98, 1.0)]))
				dtext(c, "Mountain", twm_ctr + Vector2(0, 48), 22,
					Color(0.22, 0.20, 0.28), false)
			else:
				for twm_k in 8:
					var twm_a2: float = float(twm_k) * TAU / 8.0
					c.draw_line(twm_ctr + Vector2(cos(twm_a2),
						sin(twm_a2)) * 20.0,
						twm_ctr + Vector2(cos(twm_a2),
						sin(twm_a2)) * 31.0,
						Color(0.98, 0.72, 0.22), 6.0, true)
				c.draw_circle(twm_ctr, 18.0, Color(0.98, 0.72, 0.22))
				c.draw_circle(twm_ctr + Vector2(-6, -3), 3.0,
					Color(0.16, 0.18, 0.28))
				c.draw_circle(twm_ctr + Vector2(6, -3), 3.0,
					Color(0.16, 0.18, 0.28))
				dtext(c, "Sun", twm_ctr + Vector2(0, 48), 26,
					Color(0.22, 0.20, 0.28))
	# curtains and scalloped valance over the window edges
	for twm_side in 2:
		var twm_cx0: float = -196.0 if twm_side == 0 else 140.0
		rrect(c, Rect2(center + Vector2(twm_cx0, -122),
			Vector2(56, 244)), 20, Color(0.62, 0.22, 0.28),
			Color(0.45, 0.14, 0.20), 3)
		for twm_k in 3:
			var twm_fx: float = twm_cx0 + 13.0 + float(twm_k) * 15.0
			c.draw_line(center + Vector2(twm_fx, -108),
				center + Vector2(twm_fx, 108),
				Color(0.45, 0.14, 0.20, 0.8), 5.0, true)
		c.draw_line(center + Vector2(twm_cx0 + 3, 62),
			center + Vector2(twm_cx0 + 53, 62),
			Color(1.0, 0.82, 0.42), 7.0, true)
	for twm_k in 8:
		c.draw_circle(center + Vector2(-168.0 + float(twm_k) * 48.0,
			-120), 27.0, Color(0.62, 0.22, 0.28))
	rrect(c, Rect2(center + Vector2(-196, -126), Vector2(392, 26)),
		13, Color(0.68, 0.26, 0.32))
	rrect(c, twm_win, 30, Color(0, 0, 0, 0),
		Color(0.40, 0.27, 0.17), 12)
	rrect(c, twm_win, 30, Color(0, 0, 0, 0),
		Color(0.58, 0.41, 0.26), 4)
	# route dots under the window
	c.draw_line(center + Vector2(-150, 148), center + Vector2(150, 148),
		Color(0.85, 0.35, 0.30), 5.0, true)
	for twm_k in 5:
		var twm_sx: float = -150.0 + float(twm_k) * 75.0
		c.draw_circle(center + Vector2(twm_sx, 148), 8.0,
			Color(0.94, 0.92, 0.84))
		c.draw_arc(center + Vector2(twm_sx, 148), 8.0, 0, TAU, 18,
			Color(0.30, 0.28, 0.36), 3.5, true)
	var twm_tx: float = -150.0 + fmod(time_alive * 26.0, 300.0)
	rrect(c, Rect2(center + Vector2(twm_tx - 16, 132),
		Vector2(32, 17)), 6, accent())
	c.draw_circle(center + Vector2(twm_tx - 8, 153), 5.0,
		Color(0.25, 0.24, 0.30))
	c.draw_circle(center + Vector2(twm_tx + 8, 153), 5.0,
		Color(0.25, 0.24, 0.30))
