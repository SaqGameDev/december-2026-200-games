# Lightning Reflex Storm — spatial reaction game. Twist: a lightning
# bolt strikes a point over the rooftops and a thunder ring closes in
# on it; tap inside the strike circle before the ring shuts. Every hit
# chains the next strike sooner with a shorter window, so a hot streak
# literally speeds the storm up; a miss breaks the chain and costs a
# heart. Pale sheet-lightning glows are decoys — no bolt, no ring —
# and tapping one also costs a heart. Reach the strike target before
# the storm clock runs out. Distinct from Traffic Light Reaction (#28,
# amber fakes), Colour Word Reaction (#54, Stroop) and Whack Garden
# Moles (#80, fixed holes): here targets appear anywhere in the sky,
# the timer is a closing ring you read spatially, and speed comes from
# your own chain.
extends "res://scripts/core.gd"

var target_hits: int = 14
var hits: int = 0
var hearts: int = 3
var chain: int = 0               # consecutive hits (drives storm speed)
var best_chain: int = 0
var perfects: int = 0
var decoys_dodged: int = 0
var time_left: float = 60.0
var total_time: float = 60.0
var elapsed: float = 0.0
# active strike
var strike_on: bool = false
var strike_pos := Vector2.ZERO
var strike_t: float = 0.0        # age
var strike_window: float = 1.2   # seconds before the ring closes
var strike_seed: float = 0.0
var gap_t: float = 0.5           # countdown to next strike
# decoy sheet-lightning glow
var decoy_on: bool = false
var decoy_pos := Vector2.ZERO
var decoy_t: float = 0.0
var decoy_dur: float = 0.9
# fading bolt after a hit / expiry, tap ripples, rain
var bolt_fade_t: float = 0.0
var bolt_fade_pos := Vector2.ZERO
var bolt_fade_seed: float = 0.0
var bolt_fade_col := Color(1, 1, 1)
var ripples: Array = []          # {p, t, col}
var flash_t: float = 0.0         # whole-sky flash on strike spawn
var msg: String = ""
var msg_t: float = 0.0
var popup_flip: bool = false

const TAP_R: float = 80.0        # tap circle radius around the strike
const RING_R0: float = 178.0     # thunder ring start radius

func game_config() -> Dictionary:
	return {
		"title": "Lightning Reflex Storm",
		"subtitle": "Tap the strike before the ring closes!",
		"howto": "Lightning is striking over the rooftops. When a bolt hits, a thunder ring closes in on the strike point — tap inside the glowing circle before the ring shuts.\n\nEvery hit chains the storm faster: the next strike comes sooner and its ring closes quicker, and your combo multiplier grows. Miss a strike, or tap a pale sheet-lightning glow (no bolt, no ring — those are decoys), and you lose a heart and your chain. Tapping empty sky breaks the chain and costs points too.\n\nReach the strike target before the storm clock runs out. Later levels start faster, chain harder and throw more decoys.",
		"hint": "Tap the bolt before ring closes!",
		"motif": "lightningstorm",
		"has_levels": true,
		"bg_top": Color(0.10, 0.10, 0.26), "bg_bot": Color(0.20, 0.14, 0.34),
		"accent": Color(1.0, 0.86, 0.30), "accent2": Color(0.55, 0.80, 1.0),
		"panel": Color(0.10, 0.10, 0.28, 0.94),
	}

func _mult() -> int:
	return mini(1 + chain / 6, 3)

func _window_for_chain() -> float:
	var base: float = maxf(0.78, 1.34 - float(level) * 0.07)
	return maxf(0.52, base - float(chain) * 0.020)

func _gap_for_chain() -> float:
	return maxf(0.13, 0.46 - float(level) * 0.02 - float(chain) * 0.022)

func reset_game() -> void:
	# Patch 10: cap target+clock at L12 — window/gap/decoys all cap
	# by ~L8; uncapped meant 86 hits in a 180s session at L25.
	target_hits = 11 + mini(level, 12) * 3
	total_time = 55.0 + float(mini(level, 12)) * 5.0
	time_left = total_time
	hits = 0
	hearts = 3
	chain = 0
	best_chain = 0
	perfects = 0
	decoys_dodged = 0
	elapsed = 0.0
	strike_on = false
	gap_t = 0.55
	decoy_on = false
	bolt_fade_t = 0.0
	ripples.clear()
	flash_t = 0.0
	msg = ""
	msg_t = 0.0
	popup_flip = false

func _show_msg(t: String) -> void:
	msg = t
	msg_t = 1.9

func _sky_point(avoid: Vector2, min_dist: float) -> Vector2:
	var p := Vector2(W() / 2.0, H() * 0.42)
	for tries in 24:
		p = Vector2(rng.randf_range(96.0, W() - 96.0),
			rng.randf_range(238.0, H() - 360.0))
		if avoid.x < 0.0 or p.distance_to(avoid) >= min_dist:
			break
	return p

func _spawn_strike() -> void:
	strike_on = true
	strike_pos = _sky_point(decoy_pos if decoy_on else Vector2(-1, -1),
		210.0)
	strike_t = 0.0
	strike_window = _window_for_chain()
	strike_seed = rng.randf() * 100.0
	flash_t = 0.16
	sfx("shoot", 1.5)
	# decoys ride along with some strikes, well away from the real one
	var decoy_chance: float = minf(0.20 + float(level) * 0.035, 0.45)
	if not decoy_on and rng.randf() < decoy_chance:
		_spawn_decoy()

func _spawn_decoy() -> void:
	decoy_on = true
	decoy_pos = _sky_point(strike_pos if strike_on else Vector2(-1, -1),
		230.0)
	decoy_t = 0.0
	decoy_dur = rng.randf_range(0.8, 1.1)

func _lose_heart(why: String) -> void:
	hearts -= 1
	chain = 0
	do_shake(9.0)
	buzz(85)
	sfx("fail", 0.9)
	_show_msg(why)
	if hearts <= 0:
		game_over(false, "The storm won. %d/%d strikes, best chain %d." % [
			hits, target_hits, best_chain])

func _expire_strike() -> void:
	strike_on = false
	bolt_fade_t = 0.35
	bolt_fade_pos = strike_pos
	bolt_fade_seed = strike_seed
	bolt_fade_col = Color(1.0, 0.55, 0.45)
	gap_t = 0.55
	burst(strike_pos, Color(1.0, 0.60, 0.45), 20, 260.0)
	sfx("hit", 0.55)
	_lose_heart("Too slow — the thunder ring closed!")

func tick_game(delta: float) -> void:
	msg_t = maxf(0.0, msg_t - delta)
	flash_t = maxf(0.0, flash_t - delta)
	bolt_fade_t = maxf(0.0, bolt_fade_t - delta)
	elapsed += delta
	time_left -= delta
	if time_left <= 0.0:
		time_left = 0.0
		game_over(false, "The storm passed. %d/%d strikes, best chain %d." % [
			hits, target_hits, best_chain])
		return
	var i: int = ripples.size() - 1
	while i >= 0:
		ripples[i]["t"] = float(ripples[i]["t"]) + delta
		if float(ripples[i]["t"]) > 0.45:
			ripples.remove_at(i)
		i -= 1
	if decoy_on:
		decoy_t += delta
		if decoy_t >= decoy_dur:
			decoy_on = false
			decoys_dodged += 1
			add_score(5)
	if strike_on:
		strike_t += delta
		if strike_t >= strike_window:
			_expire_strike()
	else:
		gap_t -= delta
		if gap_t <= 0.0:
			_spawn_strike()

func press(pos: Vector2) -> void:
	# decoy first: its glow is far from any real strike by construction
	if decoy_on and pos.distance_to(decoy_pos) <= 96.0:
		decoy_on = false
		ripples.append({"p": pos, "t": 0.0,
			"col": Color(1.0, 0.55, 0.45)})
		burst(decoy_pos, Color(0.80, 0.85, 1.0), 18, 220.0)
		_popup_low("Sheet lightning! -♥", Color(1.0, 0.60, 0.50))
		_lose_heart("That was sheet lightning — no bolt, no tap!")
		return
	if strike_on and pos.distance_to(strike_pos) <= TAP_R:
		var frac_left: float = clampf(
			1.0 - strike_t / strike_window, 0.0, 1.0)
		chain += 1
		best_chain = maxi(best_chain, chain)
		hits += 1
		var mult: int = _mult()
		var pts: int = int(round((20.0 + frac_left * 40.0))) * mult
		var perfect: bool = strike_t <= 0.28
		if perfect:
			perfects += 1
			pts += 15 * mult
		add_score(pts)
		var py: float = strike_pos.y - 104.0 if strike_pos.y > 440.0 \
			else strike_pos.y + 152.0
		popup(Vector2(strike_pos.x, py),
			("PERFECT +%d" if perfect else "+%d") % pts,
			Color(1.0, 0.92, 0.45) if perfect else Color(1, 1, 1))
		burst(strike_pos, accent(), 26, 340.0)
		burst(strike_pos, Color(1, 1, 1), 14, 230.0)
		ripples.append({"p": strike_pos, "t": 0.0, "col": accent()})
		sfx("hit", 1.15 + float(mult) * 0.10)
		sfx("collect", 1.0 + frac_left * 0.5)
		buzz(24)
		if chain > 0 and chain % 6 == 0 and mult > 1:
			_popup_low("CHAIN x%d — storm speeds up!" % mult, accent())
			sfx("success", 1.2)
		bolt_fade_t = 0.30
		bolt_fade_pos = strike_pos
		bolt_fade_seed = strike_seed
		bolt_fade_col = accent()
		strike_on = false
		gap_t = _gap_for_chain()
		if hits >= target_hits:
			var bonus: int = hearts * 150 + int(time_left) * 5 \
				+ perfects * 25
			add_score(bonus)
			game_over(true,
				"%d strikes, best chain %d, %d perfect. Bonus +%d." % [
					hits, best_chain, perfects, bonus])
		return
	# empty sky: chain breaks, small penalty, no heart lost
	if chain >= 3:
		_show_msg("Empty sky — chain broken!")
	chain = 0
	score = maxi(0, score - 10)
	ripples.append({"p": pos, "t": 0.0, "col": Color(0.75, 0.82, 1.0)})
	sfx("tap", 0.6)

func _popup_low(text: String, col: Color) -> void:
	popup_flip = not popup_flip
	var py: float = H() - 372.0 if popup_flip else H() - 310.0
	popup(Vector2(W() / 2.0, py), text, col)

func release(_pos: Vector2) -> void:
	pass

func drag(_pos: Vector2, _rel: Vector2) -> void:
	pass

func hud_text() -> String:
	var hearts_s: String = ""
	for k in 3:
		hearts_s += "♥" if k < hearts else "♡"
	return "Lv%d ★%d/%d %s" % [level, hits, target_hits, hearts_s]

# ---------------------------------------------------------------- drawing
func _hash1(n: float) -> float:
	var v: float = sin(n * 127.1) * 43758.5453
	return v - floor(v)

func _bolt_points(top: Vector2, bottom: Vector2, seed_v: float) -> Array:
	var pts: Array = [top]
	var segs: int = 7
	for i in range(1, segs):
		var t: float = float(i) / float(segs)
		var jitter: float = (_hash1(seed_v + float(i) * 3.7) - 0.5) \
			* 74.0 * sin(t * PI)
		pts.append(top.lerp(bottom, t) + Vector2(jitter, 0))
	pts.append(bottom)
	return pts

func _draw_bolt(c: Control, bottom: Vector2, seed_v: float,
		alpha: float, col: Color, top_y: float = 168.0) -> void:
	var top := Vector2(bottom.x + (_hash1(seed_v) - 0.5) * 130.0, top_y)
	var pts: Array = _bolt_points(top, bottom, seed_v)
	var flicker: float = 0.82 + 0.18 * sin(time_alive * 47.0 + seed_v)
	# glow, body, core
	for pass_i in 3:
		var wdt: float = [17.0, 8.5, 3.6][pass_i]
		var pcol: Color = [Color(col, alpha * 0.30 * flicker),
			Color(col, alpha * 0.85 * flicker),
			Color(1, 1, 1, alpha * flicker)][pass_i]
		for i in pts.size() - 1:
			c.draw_line(pts[i], pts[i + 1], pcol, wdt, true)
			c.draw_circle(pts[i], wdt * 0.5, pcol)
	# two branches
	for b in 2:
		var from_i: int = 2 + b * 2
		var bp: Vector2 = pts[from_i]
		var dir_s: float = 1.0 if _hash1(seed_v + float(b) * 9.1) > 0.5 \
			else -1.0
		var mid: Vector2 = bp + Vector2(dir_s * 44.0, 52.0)
		var end: Vector2 = mid + Vector2(dir_s * 26.0, 58.0)
		c.draw_line(bp, mid, Color(col, alpha * 0.75 * flicker), 4.5, true)
		c.draw_line(mid, end, Color(col, alpha * 0.6 * flicker), 3.0, true)
	c.draw_circle(bottom, 30.0, Color(col, alpha * 0.35 * flicker))
	c.draw_circle(bottom, 13.0, Color(1, 1, 1, alpha * flicker))

func _draw_clouds(c: Control) -> void:
	for k in 7:
		var cx2: float = fmod(float(k) * 173.0 + time_alive * (9.0
			+ float(k % 3) * 5.0), W() + 260.0) - 130.0
		var cy2: float = 128.0 + float(k % 3) * 34.0 \
			+ sin(time_alive * 0.7 + float(k)) * 5.0
		var tone: Color = Color(0.16, 0.16, 0.34) if k % 2 == 0 \
			else Color(0.20, 0.19, 0.40)
		for j in 4:
			var off := Vector2((float(j) - 1.5) * 44.0,
				absf(float(j) - 1.5) * 9.0)
			c.draw_circle(Vector2(cx2, cy2) + off,
				52.0 - absf(float(j) - 1.5) * 9.0, tone)
		c.draw_circle(Vector2(cx2 - 20.0, cy2 - 18.0), 30.0,
			Color(0.30, 0.30, 0.52, 0.8))

func _draw_rooftops(c: Control) -> void:
	var base_y: float = H()
	# back row
	var x: float = -20.0
	var idx: int = 0
	while x < W() + 20.0:
		var bw: float = 92.0 + _hash1(float(idx) * 3.3) * 70.0
		var bh: float = 118.0 + _hash1(float(idx) * 7.9) * 74.0
		rrect(c, Rect2(x, base_y - bh, bw, bh), 4,
			Color(0.13, 0.12, 0.28))
		x += bw + 6.0
		idx += 1
	# front row with lit windows, antennas, a water tower
	x = -30.0
	idx = 0
	while x < W() + 30.0:
		var bw2: float = 118.0 + _hash1(float(idx) * 5.1 + 40.0) * 84.0
		var bh2: float = 84.0 + _hash1(float(idx) * 9.4 + 9.0) * 62.0
		var top_y: float = base_y - bh2
		rrect(c, Rect2(x, top_y, bw2, bh2 + 6.0), 5,
			Color(0.08, 0.08, 0.20))
		rrect(c, Rect2(x - 3.0, top_y - 7.0, bw2 + 6.0, 12.0), 5,
			Color(0.16, 0.15, 0.34))
		for wy in 3:
			for wx in 4:
				var lit: float = _hash1(float(idx * 31 + wy * 7 + wx)
					* 1.37)
				var wpos := Vector2(x + 16.0 + float(wx) * (bw2 - 32.0)
					/ 3.0, top_y + 22.0 + float(wy) * 30.0)
				if wpos.y > base_y - 16.0:
					continue
				var wcol: Color = Color(1.0, 0.80, 0.42, 0.95) \
					if lit > 0.45 else Color(0.22, 0.26, 0.46)
				rrect(c, Rect2(wpos - Vector2(7, 9), Vector2(14, 18)),
					3, wcol)
		if idx % 2 == 0:
			var ax: float = x + bw2 * 0.5
			c.draw_line(Vector2(ax, top_y - 6.0), Vector2(ax, top_y - 52.0),
				Color(0.30, 0.32, 0.52), 4.0, true)
			c.draw_line(Vector2(ax - 16.0, top_y - 40.0),
				Vector2(ax + 16.0, top_y - 40.0),
				Color(0.30, 0.32, 0.52), 3.0, true)
			var blink: float = 1.0 if fmod(time_alive * 0.8
				+ float(idx) * 0.37, 1.0) < 0.5 else 0.4
			c.draw_circle(Vector2(ax, top_y - 56.0), 5.0,
				Color(1.0, 0.35, 0.35, blink))
		x += bw2 + 10.0
		idx += 1

func draw_game(c: Control) -> void:
	if flash_t > 0.0:
		c.draw_rect(Rect2(0, 0, W(), H()),
			Color(0.85, 0.90, 1.0, flash_t * 1.1))
	# rain streaks
	for k in 46:
		var rx: float = fmod(float(k) * 97.0 + time_alive * 130.0,
			W() + 60.0) - 30.0
		var ry: float = fmod(float(k) * 211.0 + time_alive * 620.0,
			H() - 120.0) + 110.0
		c.draw_line(Vector2(rx, ry), Vector2(rx - 7.0, ry + 26.0),
			Color(0.70, 0.82, 1.0, 0.30), 2.5, true)
	_draw_clouds(c)
	# decoy sheet lightning: soft pale glow, no bolt, no ring
	if decoy_on:
		var fade: float = sin(clampf(decoy_t / decoy_dur, 0.0, 1.0) * PI)
		for ring_i in 4:
			var rr: float = 96.0 - float(ring_i) * 20.0
			c.draw_circle(decoy_pos, rr,
				Color(0.78, 0.84, 1.0, fade * (0.05 + float(ring_i)
					* 0.045)))
		c.draw_circle(decoy_pos, 26.0,
			Color(0.88, 0.92, 1.0, fade * 0.35))
	# fading bolt after hit/expiry
	if bolt_fade_t > 0.0:
		_draw_bolt(c, bolt_fade_pos, bolt_fade_seed,
			clampf(bolt_fade_t / 0.32, 0.0, 1.0), bolt_fade_col)
	# active strike: bolt + tap circle + closing thunder ring
	if strike_on:
		var frac: float = clampf(strike_t / strike_window, 0.0, 1.0)
		_draw_bolt(c, strike_pos, strike_seed, 1.0, accent())
		# tap circle
		c.draw_circle(strike_pos, TAP_R, Color(accent(), 0.13))
		c.draw_arc(strike_pos, TAP_R, 0, TAU, 48,
			Color(1, 1, 1, 0.85), 4.0, true)
		c.draw_arc(strike_pos, TAP_R * 0.55, 0, TAU, 36,
			Color(accent(), 0.8), 3.0, true)
		for k in 4:
			var a: float = float(k) * PI / 2.0 + PI / 4.0
			var dir := Vector2(cos(a), sin(a))
			c.draw_line(strike_pos + dir * (TAP_R - 14.0),
				strike_pos + dir * (TAP_R + 4.0),
				Color(1, 1, 1, 0.9), 5.0, true)
		# thunder ring closing in; turns red as it shuts
		var ring_r: float = lerpf(RING_R0, TAP_R, frac)
		var ring_col: Color = accent2().lerp(Color(1.0, 0.42, 0.35), frac)
		c.draw_arc(strike_pos, ring_r, 0, TAU, 56,
			Color(ring_col, 0.35), 13.0, true)
		c.draw_arc(strike_pos, ring_r, -PI / 2.0,
			-PI / 2.0 + TAU * (1.0 - frac), 56, ring_col, 7.0, true)
		if frac > 0.72:
			dtext(c, "!", strike_pos + Vector2(0, -TAP_R - 30.0), 40,
				Color(1.0, 0.55, 0.45))
	for r in ripples:
		var rt: float = float(r["t"]) / 0.45
		c.draw_arc(r["p"], 16.0 + rt * 74.0, 0, TAU, 36,
			Color(r["col"], (1.0 - rt) * 0.8), 4.0, true)
	_draw_rooftops(c)
	# legend strip under the HUD
	var legend := Rect2(24, 88, W() - 48.0, 62)
	rrect(c, legend, 24, Color(0.06, 0.06, 0.20, 0.92),
		Color(1, 1, 1, 0.30), 2)
	# contained bolt+ring icon: _draw_bolt's fixed jitter/branches
	# spill far outside a legend-sized slot and over the label
	var icon := Vector2(62, 119)
	c.draw_arc(icon, 22.0, 0, TAU, 28, Color(1, 1, 1), 3.0, true)
	c.draw_polygon(PackedVector2Array([
		icon + Vector2(7, -19), icon + Vector2(-9, 3),
		icon + Vector2(-1, 3), icon + Vector2(-7, 19),
		icon + Vector2(10, -4), icon + Vector2(2, -4)]),
		PackedColorArray([accent()]))
	dtext(c, "bolt + ring: TAP!", Vector2(228, 119), 26,
		Color(1, 1, 1, 0.97))
	c.draw_circle(Vector2(404, 119), 23.0, Color(0.78, 0.84, 1.0, 0.30))
	c.draw_circle(Vector2(404, 119), 12.0, Color(0.88, 0.92, 1.0, 0.45))
	dtext(c, "pale glow: DON'T", Vector2(556, 119), 26,
		Color(1.0, 0.70, 0.62))
	if chain >= 2:
		dtext(c, "chain %d  x%d" % [chain, _mult()],
			Vector2(W() / 2.0, 182.0), 27, accent())
	# bottom bars above the rooftops: strikes progress + storm clock
	var bar_y: float = H() - 252.0
	var pbar := Rect2(60, bar_y, W() - 120.0, 34)
	rrect(c, pbar, 16, Color(0.06, 0.06, 0.20, 0.92),
		Color(1, 1, 1, 0.35), 2)
	var pfrac: float = clampf(float(hits) / float(target_hits), 0.0, 1.0)
	if pfrac > 0.02:
		rrect(c, Rect2(pbar.position + Vector2(3, 3),
			Vector2((pbar.size.x - 6.0) * pfrac, pbar.size.y - 6.0)), 13,
			Color(0.82, 0.60, 0.08))
	# Patch Pass 8: dark pill so the label survives the gold fill
	rrect(c, Rect2(pbar.get_center() - Vector2(120, 15),
		Vector2(240, 30)), 15, Color(0.06, 0.06, 0.20, 0.92))
	dtext(c, "★ %d/%d strikes" % [hits, target_hits], pbar.get_center(),
		26, Color(1, 1, 1, 0.97))
	var tbar := Rect2(60, bar_y + 46.0, W() - 120.0, 32)
	rrect(c, tbar, 13, Color(0.06, 0.06, 0.20, 0.92),
		Color(1, 1, 1, 0.35), 2)
	var tfrac: float = clampf(time_left / total_time, 0.0, 1.0)
	if tfrac > 0.02:
		rrect(c, Rect2(tbar.position + Vector2(3, 3),
			Vector2((tbar.size.x - 6.0) * tfrac, tbar.size.y - 6.0)), 10,
			Color(0.28, 0.58, 0.95) if time_left > 10.0
			else Color(0.90, 0.38, 0.30))
	rrect(c, Rect2(tbar.get_center() - Vector2(130, 15),
		Vector2(260, 30)), 15, Color(0.06, 0.06, 0.20, 0.92))
	dtext(c, "◷ %ds of storm" % int(ceil(time_left)), tbar.get_center(),
		26, Color(1, 1, 1, 0.97))
	if msg_t > 0.0 and msg != "":
		rrect(c, Rect2(W() / 2.0 - 280.0, bar_y - 62.0, 560.0, 48.0), 22,
			Color(0, 0, 0, 0.52))
		dtext(c, msg, Vector2(W() / 2.0, bar_y - 38.0), 27, accent())

func draw_menu_art(c: Control) -> void:
	var center := Vector2(W() * 0.5, H() * 0.365)
	c.draw_circle(center, 118.0, Color(accent(), 0.16))
	c.draw_circle(center, 92.0, Color(accent2(), 0.20))
	c.draw_arc(center, 118.0, 0, TAU, 48, Color(1, 1, 1, 0.35), 3.0, true)
	# storm cloud, bolt into a closing ring, rooftops, decoy glow
	for j in 4:
		var off := Vector2((float(j) - 1.5) * 52.0,
			absf(float(j) - 1.5) * 10.0)
		c.draw_circle(center + Vector2(0, -108) + off,
			56.0 - absf(float(j) - 1.5) * 10.0, Color(0.18, 0.18, 0.38))
	c.draw_circle(center + Vector2(-24, -128), 32.0,
		Color(0.32, 0.32, 0.56, 0.85))
	var strike := center + Vector2(6, 62)
	_draw_bolt(c, strike, 21.0, 1.0, accent(), center.y - 92.0)
	c.draw_circle(strike, 56.0, Color(accent(), 0.14))
	c.draw_arc(strike, 56.0, 0, TAU, 40, Color(1, 1, 1, 0.9), 4.0, true)
	var ring_r: float = 96.0 + sin(time_alive * 2.6) * 14.0
	c.draw_arc(strike, ring_r, -PI / 2.0, -PI / 2.0 + TAU * 0.72, 48,
		accent2(), 7.0, true)
	c.draw_circle(center + Vector2(-142, -6), 40.0,
		Color(0.78, 0.84, 1.0, 0.22))
	c.draw_circle(center + Vector2(-142, -6), 22.0,
		Color(0.88, 0.92, 1.0, 0.30))
	# rooftop silhouettes
	for k in 3:
		var bx: float = center.x - 168.0 + float(k) * 118.0
		var bh: float = 52.0 + float((k * 37) % 30)
		rrect(c, Rect2(bx, center.y + 138.0 - bh, 104.0, bh), 5,
			Color(0.09, 0.09, 0.22))
		for wx in 3:
			rrect(c, Rect2(bx + 14.0 + float(wx) * 32.0,
				center.y + 138.0 - bh + 16.0, 15.0, 19.0), 3,
				Color(1.0, 0.80, 0.42, 0.95))

func selftest_step(_i: int) -> void:
	# Bot: taps the real strike after a human-ish reaction delay;
	# never touches sheet-lightning decoys.
	if strike_on and strike_t >= 0.16:
		press(strike_pos)
