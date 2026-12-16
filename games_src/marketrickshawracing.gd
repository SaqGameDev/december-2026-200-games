# Market Rickshaw Racing — fares through the market streets.
# Twist: passengers are weight. Every fare you pick up at a
# kerbside stand rides in the seat behind you, and each one
# makes the rickshaw slower to accelerate and much slower to
# turn — but the fare grows with every metre you carry them,
# and dropping two or more at the same flag pays a combo.
# Thread the carts and crates, decide how many fares a crowded
# street is worth, and reach the finish banner before the
# clock runs out with the fare target beaten.
extends "res://scripts/core.gd"

const MAX_PAX := 4
const STREET_L := 96.0
const STREET_R := 624.0

var obstacles: Array = []  # {d, x, kind, r, passed, seed} 0 cart 1 crates 2 rival
var stands: Array = []     # {d, side, waiting, done, seed} pickup kerbs
var drops: Array = []      # {d, side, done} drop-off flags
var pax: Array = []        # {since, hue} passengers aboard, oldest first
var dist: float = 0.0
var rx: float = 360.0
var rvx: float = 0.0
var speed: float = 0.0
var cruise: float = 640.0
var held_left: bool = false
var held_right: bool = false
var held_brake: bool = false
var drag_target: float = -1.0
var hull: int = 3
var invuln_t: float = 0.0
var dist_target: float = 11800.0
var fare_target: int = 520
var time_left: float = 30.0
var fares_done: int = 0
var near_misses: int = 0
var game_t: float = 0.0
var finished: bool = false
var popup_side: int = 1
var score_mark: float = 0.0
var pedal_phase: float = 0.0
var dust_t: float = 0.0
var bell_cd: float = 0.0

func game_config() -> Dictionary:
    return {
        "title": "Market Rickshaw Racing",
        "subtitle": "Fares make you heavy.",
        "howto": "Race your rickshaw through the market streets to the finish banner before the clock runs out, with the fare target beaten.\n\nHold the arrow buttons (or drag) to steer, hold BRAKE to slow for tight spots. Passengers wait at kerbside stands — swing to their kerb to pick them up, then swing to a checkered drop flag to set them down and collect the fare. The fare grows with every metre you carry them, and dropping two or more at one flag pays a combo.\n\nPassengers are weight: each one aboard slows your acceleration and makes your turns heavy and wide. Four fares pay beautifully and steer like a wardrobe. Dodge the carts, crates and rival rickshaws — three hits end the race — and shave past them for near-miss bonuses.",
        "hint": "Pick up fares. Mind the weight!",
        "motif": "marketrickshaw", "has_levels": true,
        "bg_top": Color(0.976, 0.639, 0.259),
        "bg_bot": Color(0.780, 0.341, 0.231),
        "accent": Color(0.067, 0.627, 0.561),
        "accent2": Color(0.988, 0.812, 0.204),
        "ink": Color(0.278, 0.145, 0.094),
        "panel": Color(0.341, 0.180, 0.114, 0.94), }

func hash01(n: float) -> float:
    var v: float = sin(n * 12.9898) * 43758.5453
    return v - floor(v)

func rick_y() -> float:
    return H() * 0.70

func lane_x(lane: int) -> float:
    return 156.0 + float(lane) * 102.0

func kerb_x(side: int) -> float:
    # fixed to the 720-wide street, like the lanes
    return 138.0 if side < 0 else 582.0

func left_rect() -> Rect2:
    return Rect2(18.0, H() - 152.0, 148.0, 126.0)

func right_rect() -> Rect2:
    return Rect2(W() - 166.0, H() - 152.0, 148.0, 126.0)

func brake_rect() -> Rect2:
    return Rect2(W() * 0.5 - 96.0, H() - 152.0, 192.0, 126.0)

func load_factor() -> float:
    return 1.0 + float(pax.size()) * 0.5

func fare_aboard() -> int:
    var total: int = 0
    for p in pax:
        var pd: Dictionary = p
        total += 40 + int((dist - float(pd["since"])) / 25.0)
    return total

# ---------------------------------------------------------------- setup
func reset_game() -> void:
    obstacles.clear()
    stands.clear()
    drops.clear()
    pax.clear()
    dist = 0.0
    rx = 360.0
    rvx = 0.0
    cruise = 625.0 + float(mini(level, 10)) * 13.0
    speed = cruise * 0.55
    held_left = false
    held_right = false
    held_brake = false
    drag_target = -1.0
    hull = 3
    invuln_t = 0.0
    dist_target = 11200.0 + float(mini(level, 12)) * 650.0
    fare_target = 780 + mini(level, 12) * 70
    # generous clock: a clean loaded run beats it; crashes and
    # dawdling at every stand are what run it down
    time_left = dist_target / (cruise * 0.80) + 7.0
    fares_done = 0
    near_misses = 0
    game_t = 0.0
    finished = false
    popup_side = 1
    score_mark = 0.0
    pedal_phase = 0.0
    dust_t = 0.0
    bell_cd = 0.0
    gen_course()

func gen_course() -> void:
    # Stands and drop flags first, in a guaranteed rhythm —
    # pick up, drop off, sometimes pick up twice for the combo —
    # then obstacle rows that always leave two adjacent lanes
    # free and never block a kerb where a fare waits or lands.
    var course_end: float = dist_target + 8000.0
    var d: float = 950.0
    var side: int = -1
    var cycle: int = 0
    while d < course_end:
        side = -side
        var waiting: int = 1
        if cycle % 3 == 2:
            waiting = 2
        stands.append({"d": d, "side": side, "waiting": waiting,
            "done": false, "seed": rng.randf() * 100.0})
        var drop_d: float = d + rng.randf_range(1650.0, 2150.0)
        drops.append({"d": drop_d, "side": -side, "done": false})
        if cycle % 3 == 1:
            # a second stand before the drop: take both for a
            # combo, and feel the weight of the decision
            var d2: float = d + rng.randf_range(780.0, 980.0)
            stands.append({"d": d2, "side": side,
                "waiting": 1, "done": false,
                "seed": rng.randf() * 100.0})
        d = drop_d + rng.randf_range(620.0, 900.0)
        cycle += 1
    var row_d: float = 1250.0
    var density: float = clampf(0.30 + float(level) * 0.020, 0.30, 0.48)
    while row_d < course_end:
        var free_lane: int = rng.randi() % 4
        for lane in 5:
            if lane == free_lane or lane == free_lane + 1:
                continue
            if rng.randf() > density:
                continue
            var ox: float = lane_x(lane) + rng.randf_range(-20.0, 20.0)
            if kerb_blocked(row_d, ox):
                continue
            var roll: float = rng.randf()
            var kind: int = 0
            if roll > 0.78:
                kind = 2
            elif roll > 0.45:
                kind = 1
            obstacles.append({"d": row_d + rng.randf_range(-26.0, 26.0),
                "x": ox, "kind": kind,
                "r": 44.0 if kind == 2 else 40.0,
                "passed": false, "seed": rng.randf() * 100.0})
        row_d += rng.randf_range(640.0, 780.0) \
            - float(mini(level, 10)) * 10.0

func kerb_blocked(d: float, x: float) -> bool:
    for s in stands:
        var st: Dictionary = s
        if absf(d - float(st["d"])) < 460.0 \
                and absf(x - kerb_x(int(st["side"]))) < 120.0:
            return true
    for s2 in drops:
        var dr: Dictionary = s2
        if absf(d - float(dr["d"])) < 460.0 \
                and absf(x - kerb_x(int(dr["side"]))) < 120.0:
            return true
    return false

# ---------------------------------------------------------------- input
func press(pos: Vector2) -> void:
    if finished:
        return
    if brake_rect().has_point(pos):
        held_brake = true
    elif left_rect().has_point(pos):
        held_left = true
        drag_target = -1.0
    elif right_rect().has_point(pos):
        held_right = true
        drag_target = -1.0
    else:
        drag_target = pos.x

func drag(pos: Vector2, _rel: Vector2) -> void:
    if finished:
        return
    if pos.y < H() - 170.0:
        drag_target = pos.x

func release(pos: Vector2) -> void:
    if brake_rect().has_point(pos):
        held_brake = false
    if left_rect().has_point(pos):
        held_left = false
    if right_rect().has_point(pos):
        held_right = false
    if pos.y < H() - 170.0:
        drag_target = -1.0

# ---------------------------------------------------------------- tick
func tick_game(delta: float) -> void:
    if finished:
        return
    game_t += delta
    invuln_t = maxf(0.0, invuln_t - delta)
    bell_cd = maxf(0.0, bell_cd - delta)
    # steering: every passenger aboard makes the turn heavier —
    # less shove, a lower sideways top speed, wider arcs
    var steer: int = (1 if held_right else 0) - (1 if held_left else 0)
    if drag_target >= 0.0:
        var dx: float = drag_target - rx
        steer = 0
        if dx > 26.0:
            steer = 1
        elif dx < -26.0:
            steer = -1
    var load: float = load_factor()
    var lat_accel: float = 2750.0 / load
    var lat_max: float = 475.0 / (1.0 + float(pax.size()) * 0.38)
    if steer != 0:
        rvx += float(steer) * lat_accel * delta
    else:
        rvx = move_toward(rvx, 0.0, (1500.0 / load) * delta)
    rvx = clampf(rvx, -lat_max, lat_max)
    rx += rvx * delta
    if rx < STREET_L + 42.0:
        rx = STREET_L + 42.0
        rvx = maxf(rvx, 0.0)
    elif rx > STREET_R - 42.0:
        rx = STREET_R - 42.0
        rvx = minf(rvx, 0.0)
    # forward speed: weight drags the cruise down and stretches
    # every acceleration; the brake bites softer when loaded
    var target_speed: float = cruise - float(pax.size()) * 26.0
    if held_brake:
        target_speed = 315.0
    var accel_rate: float = 300.0 / load
    if held_brake:
        accel_rate = 560.0 / load
    speed = move_toward(speed, target_speed, accel_rate * delta)
    dist += speed * delta
    pedal_phase += delta * speed * 0.028
    if dist - score_mark >= 500.0:
        score_mark = dist
        add_score(5)
    dust_t -= delta
    if dust_t <= 0.0 and speed > 520.0:
        dust_t = 0.09
        burst(Vector2(rx + rng.randf_range(-26.0, 26.0), rick_y() + 62.0),
            Color(0.96, 0.85, 0.66, 0.55), 2, 80.0)
    # race clock
    if dist < dist_target:
        time_left -= delta
        if time_left <= 0.0:
            time_left = 0.0
            finished = true
            game_over(false, "Out of time at %dm. Fares %d, target %d." \
                % [int(dist / 10.0), fares_done, fare_target])
            return
    step_stands()
    if finished:
        return
    step_drops()
    step_obstacles()
    if finished:
        return
    if dist >= dist_target:
        finished = true
        if score >= fare_target:
            var bonus: int = 150 + hull * 50 + int(time_left) * 8
            add_score(bonus, Vector2(W() * 0.5, rick_y() - 300.0),
                Color(1.0, 0.82, 0.30))
            burst(Vector2(rx, rick_y() - 90.0), accent2(), 32, 320.0)
            burst(Vector2(rx - 90.0, rick_y() - 150.0), accent(), 22, 280.0)
            game_over(true, "Finish! Fares %d, near misses %d, hull %d." \
                % [fares_done, near_misses, hull])
        else:
            game_over(false, "Finished, but fares fell short: %d of %d." \
                % [score, fare_target])

func step_stands() -> void:
    for s in stands:
        var st: Dictionary = s
        if bool(st["done"]):
            continue
        var rel: float = float(st["d"]) - dist
        if rel < -130.0:
            st["done"] = true
            if pax.size() < MAX_PAX:
                popup(Vector2(W() * 0.5, 238.0), "FARE MISSED",
                    Color(0.85, 0.45, 0.30))
            continue
        if absf(rel) < 96.0 and absf(rx - kerb_x(int(st["side"]))) < 92.0:
            st["done"] = true
            var took: int = 0
            while took < int(st["waiting"]) and pax.size() < MAX_PAX:
                pax.append({"since": dist,
                    "hue": rng.randf()})
                took += 1
            if took > 0:
                popup_side = -popup_side
                add_score(15 * took, Vector2(clampf(rx
                    + float(popup_side) * 104.0, 110.0, W() - 110.0),
                    rick_y() - 210.0), Color(1.0, 0.96, 0.80))
                popup(Vector2(clampf(rx, 265.0, W() - 265.0),
                    rick_y() - 272.0),
                    "PICKED UP! LOAD %d" % pax.size(), Color(1.0, 0.96, 0.80))
                burst(Vector2(rx, rick_y() - 60.0), accent2(), 16, 230.0)
                sfx("collect", 1.05)
                if bell_cd <= 0.0:
                    bell_cd = 0.8
                    sfx("pop", 1.7)
                buzz(22)
            else:
                popup(Vector2(W() * 0.5, 238.0), "FULL! NO ROOM",
                    Color(0.92, 0.40, 0.28))
                sfx("fail", 1.1)

func step_drops() -> void:
    for s in drops:
        var dr: Dictionary = s
        if bool(dr["done"]):
            continue
        var rel: float = float(dr["d"]) - dist
        if rel < -130.0:
            dr["done"] = true
            if not pax.is_empty():
                popup(Vector2(W() * 0.5, 238.0), "DROP MISSED!",
                    Color(0.92, 0.40, 0.28))
                sfx("fail", 0.95)
            continue
        if absf(rel) < 100.0 and absf(rx - kerb_x(int(dr["side"]))) < 96.0:
            dr["done"] = true
            if pax.is_empty():
                popup(Vector2(W() * 0.5, 238.0), "NO FARE ABOARD",
                    Color(0.85, 0.60, 0.35))
                continue
            var n: int = pax.size()
            var fare: int = fare_aboard()
            if n >= 2:
                fare += 25 * n
            pax.clear()
            fares_done += n
            popup_side = -popup_side
            add_score(fare, Vector2(clampf(rx
                + float(popup_side) * 104.0, 110.0, W() - 110.0),
                rick_y() - 210.0), Color(1.0, 0.82, 0.30))
            var msg: String = "FARE PAID!"
            if n >= 2:
                msg = "COMBO x%d!" % n
            popup(Vector2(clampf(rx, 140.0, W() - 140.0),
                rick_y() - 272.0), msg, Color(1.0, 0.82, 0.30))
            burst(Vector2(rx, rick_y() - 70.0),
                Color(1.0, 0.85, 0.40), 24, 300.0)
            sfx("success", 1.1)
            sfx("collect", 1.35)
            buzz(30)

func step_obstacles() -> void:
    for o in obstacles:
        var ob: Dictionary = o
        var rel: float = float(ob["d"]) - dist
        if rel < -180.0 or rel > 240.0:
            continue
        var dx: float = absf(rx - float(ob["x"]))
        var hit_r: float = float(ob["r"]) + 36.0
        if absf(rel) < 58.0 and dx < hit_r:
            if invuln_t <= 0.0:
                crash(ob)
                if finished:
                    return
        elif not bool(ob["passed"]) and rel < -58.0:
            ob["passed"] = true
            if dx < hit_r + 44.0 and invuln_t <= 0.0:
                near_misses += 1
                popup_side = -popup_side
                add_score(20, Vector2(clampf(rx
                    + float(popup_side) * 104.0, 110.0, W() - 110.0),
                    rick_y() - 196.0), accent())
                popup(Vector2(clampf(rx, 140.0, W() - 140.0),
                    rick_y() - 258.0), "NEAR MISS!", accent())
                sfx("pop", 1.45)

func crash(ob: Dictionary) -> void:
    hull -= 1
    invuln_t = 1.4
    speed *= 0.42
    rvx = (140.0 if rx >= float(ob["x"]) else -140.0) / load_factor()
    do_shake(11.0)
    buzz(80)
    sfx("hit", 0.8)
    burst(Vector2(rx, rick_y() - 40.0), Color(0.95, 0.55, 0.30), 26, 300.0)
    burst(Vector2(rx, rick_y() - 90.0), Color(1.0, 0.85, 0.40), 14, 240.0)
    if hull <= 0:
        finished = true
        game_over(false, "The rickshaw is wrecked. Fares %d of %d." \
            % [score, fare_target])
        return
    popup(Vector2(W() * 0.5, 238.0), "CRASH! HULL %d" % hull,
        Color(0.92, 0.34, 0.24))
    if not pax.is_empty():
        # a shaken passenger pays no combo and tips less: the
        # oldest fare's meter resets to the crash point
        var oldest: Dictionary = pax[0]
        oldest["since"] = dist

func hud_text() -> String:
    var hearts_s: String = ""
    for i in 3:
        hearts_s += ("♥" if i < hull else "♡")
    return "%s  Pax %d" % [hearts_s, pax.size()]

# ---------------------------------------------------------------- drawing
func ellipse_pts(centre: Vector2, rx2: float, ry: float) -> PackedVector2Array:
    var pts := PackedVector2Array()
    for i in 26:
        var a: float = float(i) / 26.0 * TAU
        pts.append(centre + Vector2(cos(a) * rx2, sin(a) * ry))
    return pts

func screen_y(d: float) -> float:
    return rick_y() - (d - dist)

func draw_game(c: Control) -> void:
    draw_street(c)
    for s in drops:
        var dr: Dictionary = s
        if bool(dr["done"]):
            continue
        var y: float = screen_y(float(dr["d"]))
        if y > -160.0 and y < H() + 160.0:
            draw_drop(c, kerb_x(int(dr["side"])), y, int(dr["side"]))
    for s2 in stands:
        var st: Dictionary = s2
        if bool(st["done"]):
            continue
        var y2: float = screen_y(float(st["d"]))
        if y2 > -160.0 and y2 < H() + 160.0:
            draw_stand(c, st, y2)
    # finish banner across the street
    var fy: float = screen_y(dist_target)
    if fy > -220.0 and fy < H() + 220.0:
        draw_finish(c, fy)
    for o in obstacles:
        var ob: Dictionary = o
        var y3: float = screen_y(float(ob["d"]))
        if y3 > -170.0 and y3 < H() + 170.0:
            draw_obstacle(c, ob, y3)
    draw_rickshaw(c, Vector2(rx, rick_y()), 1.0, true)
    # cream backing behind the dark-ink core HUD labels so the
    # scrolling awnings cannot swallow the Score/Pax text (Patch 4)
    rrect(c, Rect2(14.0, 10.0, W() - 132.0, 64.0), 20,
        Color(0.97, 0.93, 0.82, 0.90), Color(0.34, 0.18, 0.11, 0.55), 2)
    draw_controls(c)
    draw_status(c)

func draw_street(c: Control) -> void:
    var w: float = W()
    var h: float = H()
    # packed-earth street between market rows
    c.draw_rect(Rect2(STREET_L, 0, STREET_R - STREET_L, h),
        Color(0.62, 0.48, 0.36))
    c.draw_rect(Rect2(STREET_L, 0, 14, h), Color(0.72, 0.58, 0.44))
    c.draw_rect(Rect2(STREET_R - 14, 0, 14, h), Color(0.72, 0.58, 0.44))
    # worn lane dashes scrolling with distance
    for lane in 4:
        var lx: float = 207.0 + float(lane) * 102.0
        var off: float = fmod(dist, 150.0)
        var y: float = -150.0 + off
        while y < h + 60.0:
            rrect(c, Rect2(lx - 5, y, 10, 64), 5,
                Color(0.94, 0.88, 0.72, 0.55))
            y += 150.0
    # cobble speckles
    for i in 34:
        var sx: float = STREET_L + 24.0 \
            + hash01(float(i) * 17.0) * (STREET_R - STREET_L - 48.0)
        var sy: float = fmod(hash01(float(i) * 23.0) * h + dist, h)
        c.draw_circle(Vector2(sx, sy), 4.0 + hash01(float(i) * 29.0) * 4.0,
            Color(0.52, 0.40, 0.29, 0.7))
    # market stalls crowding both kerbs, scrolling past
    var spacing: float = 252.0
    var first: int = int(floor(dist / spacing))
    for i in range(-1, 7):
        var idx: int = first + i
        var y: float = rick_y() - (float(idx) * spacing - dist) - 126.0
        draw_stall(c, Vector2(48.0, y), idx, -1)
        draw_stall(c, Vector2(w - 48.0, y + 126.0), idx + 40, 1)
    # lantern strings sagging across the street
    var lspacing: float = 840.0
    var lfirst: int = int(floor(dist / lspacing))
    for i in range(-1, 3):
        var idx2: int = lfirst + i
        var y2: float = rick_y() - (float(idx2) * lspacing - dist)
        if y2 < -80.0 or y2 > h + 80.0:
            continue
        var prev := Vector2(STREET_L - 30.0, y2)
        for k in range(1, 13):
            var t: float = float(k) / 12.0
            var p := Vector2(lerpf(STREET_L - 30.0, STREET_R + 30.0, t),
                y2 + sin(t * PI) * 44.0)
            c.draw_line(prev, p, Color(0.30, 0.18, 0.12, 0.8), 3.0, true)
            prev = p
            if k < 12:
                var lcols: Array[Color] = [Color(0.95, 0.42, 0.25),
                    Color(0.99, 0.81, 0.20), Color(0.10, 0.63, 0.56),
                    Color(0.95, 0.55, 0.75)]
                var lc: Color = lcols[(idx2 + k) % 4]
                c.draw_circle(p + Vector2(0, 16), 13.0, Color(lc, 0.35))
                c.draw_polygon(ellipse_pts(p + Vector2(0, 16), 10.0, 13.0),
                    PackedColorArray([lc]))
                c.draw_line(p, p + Vector2(0, 5), Color(0.30, 0.18, 0.12), 3.0, true)

func draw_stall(c: Control, centre: Vector2, idx: int, side: int) -> void:
    var awn_cols: Array[Color] = [Color(0.85, 0.30, 0.25),
        Color(0.10, 0.55, 0.60), Color(0.95, 0.62, 0.18),
        Color(0.55, 0.35, 0.75), Color(0.25, 0.65, 0.35)]
    var col: Color = awn_cols[abs(idx) % 5]
    # counter with goods
    rrect(c, Rect2(centre.x - 46, centre.y - 78, 92, 156), 12,
        Color(0.50, 0.34, 0.20), Color(0.36, 0.23, 0.13), 3)
    for k in 6:
        var gx: float = centre.x - 28.0 + float(k % 3) * 28.0
        var gy: float = centre.y - 44.0 + float(k / 3) * 62.0
        var gcols: Array[Color] = [Color(0.98, 0.62, 0.20),
            Color(0.85, 0.25, 0.28), Color(0.45, 0.78, 0.35),
            Color(0.99, 0.85, 0.35)]
        for m in 4:
            c.draw_circle(Vector2(gx + float(m % 2) * 13.0 - 6.0,
                gy + float(m / 2) * 13.0 - 6.0), 8.5,
                gcols[(idx + k + m) % 4])
    # striped awning overhanging the kerb
    var ax: float = centre.x + float(side) * -8.0
    for k in 5:
        var stripe_col: Color = col if k % 2 == 0 else Color(0.97, 0.94, 0.86)
        c.draw_polygon(PackedVector2Array([
            Vector2(ax - 58 + float(k) * 24.0, centre.y - 96),
            Vector2(ax - 34 + float(k) * 24.0, centre.y - 96),
            Vector2(ax - 26 + float(k) * 24.0, centre.y - 52),
            Vector2(ax - 50 + float(k) * 24.0, centre.y - 52)]),
            PackedColorArray([stripe_col]))
    for k in 6:
        c.draw_circle(Vector2(ax - 50 + float(k) * 24.0, centre.y - 50),
            9.0, col if k % 2 == 0 else Color(0.97, 0.94, 0.86))

func draw_stand(c: Control, st: Dictionary, y: float) -> void:
    var side: int = int(st["side"])
    var kx: float = kerb_x(side)
    # pickup zone painted on the street
    var zone := Rect2(kx - 62, y - 92, 124, 184)
    rrect(c, zone, 22, Color(accent2(), 0.20), Color(accent2(), 0.85), 4)
    # sign pole on the kerb
    var pole_x: float = kx + float(side) * 74.0
    c.draw_line(Vector2(pole_x, y + 60), Vector2(pole_x, y - 96),
        Color(0.36, 0.23, 0.13), 7.0, true)
    rrect(c, Rect2(pole_x - 52, y - 152, 104, 58), 16,
        Color(0.10, 0.45, 0.40, 0.95), Color(1, 1, 1, 0.85), 3)
    dtext(c, "FARE", Vector2(pole_x, y - 123), 34, Color.WHITE)
    # waiting passengers waving at the kerb edge
    var waiting: int = int(st["waiting"])
    for k in waiting:
        var p := Vector2(kx + float(side) * 52.0,
            y - 34.0 + float(k) * 68.0)
        draw_person(c, p, hash01(float(st["seed"]) + float(k) * 7.0), true)

func draw_drop(c: Control, kx: float, y: float, side: int) -> void:
    var zone := Rect2(kx - 62, y - 92, 124, 184)
    rrect(c, zone, 22, Color(1.0, 0.82, 0.30, 0.20),
        Color(1.0, 0.82, 0.30, 0.9), 4)
    var pole_x: float = kx + float(side) * 74.0
    c.draw_line(Vector2(pole_x, y + 60), Vector2(pole_x, y - 96),
        Color(0.36, 0.23, 0.13), 7.0, true)
    # checkered flag
    for row in 3:
        for col_i in 4:
            var sq_col: Color = Color(0.12, 0.12, 0.14) \
                if (row + col_i) % 2 == 0 else Color.WHITE
            c.draw_rect(Rect2(pole_x + 4 + float(col_i) * 17.0,
                y - 150 + float(row) * 17.0, 17, 17), sq_col)
    rrect(c, Rect2(pole_x - 52, y - 92, 104, 50), 16,
        Color(0.55, 0.36, 0.10, 0.95), Color(1, 1, 1, 0.85), 3)
    dtext(c, "DROP", Vector2(pole_x, y - 67), 32, Color.WHITE)

func draw_finish(c: Control, y: float) -> void:
    for row in 2:
        for col_i in 14:
            var sq_col: Color = Color(0.12, 0.12, 0.14) \
                if (row + col_i) % 2 == 0 else Color.WHITE
            c.draw_rect(Rect2(STREET_L + float(col_i) * 38.0,
                y - 19 + float(row) * 19.0, 38, 19), sq_col)
    for side in [-1.0, 1.0]:
        var post_x: float = W() * 0.5 + side * (STREET_R - STREET_L) * 0.5
        c.draw_line(Vector2(post_x, y + 30), Vector2(post_x, y - 150),
            Color(0.42, 0.28, 0.16), 10.0, true)
        c.draw_circle(Vector2(post_x, y - 158), 11.0, accent2())
    rrect(c, Rect2(W() * 0.5 - 110, y - 196, 220, 56), 28,
        Color(0.34, 0.18, 0.11, 0.94), Color(1, 1, 1, 0.85), 3)
    dtext(c, "FINISH", Vector2(W() * 0.5, y - 168), 36, Color.WHITE)

func draw_person(c: Control, p: Vector2, hue: float, waving: bool) -> void:
    var shirts: Array[Color] = [Color(0.85, 0.30, 0.35),
        Color(0.20, 0.55, 0.80), Color(0.95, 0.65, 0.20),
        Color(0.45, 0.75, 0.40), Color(0.70, 0.40, 0.85)]
    var shirt: Color = shirts[int(hue * 5.0) % 5]
    var skin := Color(0.96, 0.76, 0.58)
    c.draw_polygon(ellipse_pts(p + Vector2(0, 40), 22.0, 7.0),
        PackedColorArray([Color(0, 0, 0, 0.25)]))
    # legs, body, head
    c.draw_line(p + Vector2(-8, 12), p + Vector2(-10, 38),
        Color(0.30, 0.32, 0.48), 11.0, true)
    c.draw_line(p + Vector2(8, 12), p + Vector2(10, 38),
        Color(0.30, 0.32, 0.48), 11.0, true)
    c.draw_polygon(ellipse_pts(p + Vector2(0, -6), 19.0, 24.0),
        PackedColorArray([shirt]))
    c.draw_circle(p + Vector2(0, -40), 15.0, skin)
    c.draw_arc(p + Vector2(0, -44), 15.0, PI, TAU, 16,
        Color(0.22, 0.16, 0.12), 9.0, true)
    c.draw_circle(p + Vector2(-5, -40), 2.8, Color(0.12, 0.10, 0.12))
    c.draw_circle(p + Vector2(5, -40), 2.8, Color(0.12, 0.10, 0.12))
    if waving:
        var wave: float = sin(game_t * 7.0 + hue * 9.0) * 10.0
        c.draw_line(p + Vector2(16, -18), p + Vector2(34, -46 + wave),
            skin, 10.0, true)
        c.draw_circle(p + Vector2(36, -48 + wave), 8.0, skin)
        c.draw_line(p + Vector2(-16, -18), p + Vector2(-26, 6), skin, 10.0, true)
    else:
        c.draw_line(p + Vector2(16, -18), p + Vector2(26, 6), skin, 10.0, true)
        c.draw_line(p + Vector2(-16, -18), p + Vector2(-26, 6), skin, 10.0, true)

func draw_obstacle(c: Control, ob: Dictionary, y: float) -> void:
    var x: float = float(ob["x"])
    var kind: int = int(ob["kind"])
    var seed_v: float = float(ob["seed"])
    if kind == 2:
        # rival rickshaw, slower, with its own passenger
        draw_rickshaw_at(c, Vector2(x, y), 0.94,
            Color(0.55, 0.35, 0.75), 1, seed_v)
        return
    c.draw_polygon(ellipse_pts(Vector2(x, y + 44), 52.0, 12.0),
        PackedColorArray([Color(0, 0, 0, 0.28)]))
    if kind == 0:
        # hand cart piled with produce
        rrect(c, Rect2(x - 52, y - 34, 104, 72), 12,
            Color(0.56, 0.38, 0.22), Color(0.40, 0.26, 0.14), 4)
        for k in 4:
            c.draw_line(Vector2(x - 52 + float(k) * 35.0, y - 34),
                Vector2(x - 52 + float(k) * 35.0, y + 38),
                Color(0.44, 0.30, 0.17), 4.0, true)
        var goods: Array[Color] = [Color(0.98, 0.62, 0.20),
            Color(0.85, 0.25, 0.28), Color(0.45, 0.78, 0.35)]
        for k in 9:
            var gx: float = x - 34.0 + float(k % 3) * 34.0 \
                + hash01(seed_v + float(k)) * 10.0
            var gy: float = y - 44.0 + float(k / 3) * 24.0
            c.draw_circle(Vector2(gx, gy), 15.0, goods[(k + int(seed_v)) % 3])
            c.draw_circle(Vector2(gx - 5, gy - 5), 5.5,
                Color(1, 1, 1, 0.5))
        for side in [-1.0, 1.0]:
            c.draw_circle(Vector2(x + side * 54.0, y + 34), 17.0,
                Color(0.30, 0.20, 0.12))
            c.draw_circle(Vector2(x + side * 54.0, y + 34), 7.0,
                Color(0.72, 0.56, 0.36))
        c.draw_line(Vector2(x - 30, y + 38), Vector2(x - 44, y + 66),
            Color(0.44, 0.30, 0.17), 7.0, true)
        c.draw_line(Vector2(x + 30, y + 38), Vector2(x + 44, y + 66),
            Color(0.44, 0.30, 0.17), 7.0, true)
    else:
        # stacked crates, one teetering on top
        var crate_cols: Array[Color] = [Color(0.72, 0.52, 0.30),
            Color(0.64, 0.45, 0.26), Color(0.78, 0.58, 0.34)]
        var spots: Array = [Vector2(-30, 8), Vector2(30, 8),
            Vector2(0, -38)]
        for k in 3:
            var sp: Vector2 = spots[k]
            var rect := Rect2(x + sp.x - 31, y + sp.y - 31, 62, 62)
            rrect(c, rect, 8, crate_cols[k], Color(0.44, 0.30, 0.16), 4)
            c.draw_line(rect.position, rect.position + rect.size,
                Color(0.44, 0.30, 0.16, 0.8), 4.0, true)
            c.draw_line(rect.position + Vector2(rect.size.x, 0),
                rect.position + Vector2(0, rect.size.y),
                Color(0.44, 0.30, 0.16, 0.8), 4.0, true)

func draw_rickshaw(c: Control, p: Vector2, sc: float, is_player: bool) -> void:
    if is_player and invuln_t > 0.0 and int(game_t * 12.0) % 2 == 0:
        return
    draw_rickshaw_at(c, p, sc, accent(), pax.size(), 0.0)

func draw_rickshaw_at(c: Control, p: Vector2, sc: float,
        canopy_col: Color, n_pax: int, seed_v: float) -> void:
    var tilt: float = clampf(rvx * 0.00045, -0.16, 0.16) if seed_v == 0.0 else 0.0
    # suspension squash: the more fares aboard, the lower it sits
    var squash: float = 1.0 - float(n_pax) * 0.035
    c.draw_polygon(ellipse_pts(p + Vector2(0, 66 * sc), 58.0 * sc, 13.0 * sc),
        PackedColorArray([Color(0, 0, 0, 0.30)]))
    # wheels: two big rear, one front under the driver
    for side in [-1.0, 1.0]:
        var wp := p + Vector2(side * 52.0 * sc, 34.0 * sc)
        c.draw_circle(wp, 21.0 * sc, Color(0.16, 0.14, 0.16))
        c.draw_circle(wp, 13.0 * sc, Color(0.85, 0.88, 0.90))
        c.draw_circle(wp, 5.0 * sc, Color(0.40, 0.42, 0.46))
    c.draw_circle(p + Vector2(0, 74 * sc), 16.0 * sc, Color(0.16, 0.14, 0.16))
    c.draw_circle(p + Vector2(0, 74 * sc), 9.0 * sc, Color(0.85, 0.88, 0.90))
    # passenger bench with everyone aboard, heads in a row
    var bench_y: float = p.y + 6.0 * sc
    rrect(c, Rect2(p.x - 56 * sc, bench_y - 26 * sc * squash,
        112 * sc, 58 * sc * squash), int(16 * sc),
        Color(0.62, 0.24, 0.28), Color(0.44, 0.16, 0.20), 3)
    var shirts: Array[Color] = [Color(0.85, 0.30, 0.35),
        Color(0.20, 0.55, 0.80), Color(0.95, 0.65, 0.20),
        Color(0.45, 0.75, 0.40)]
    for k in n_pax:
        var hx: float = p.x + (float(k) - float(n_pax - 1) * 0.5) * 30.0 * sc
        var bob: float = sin(game_t * 8.0 + float(k) * 1.7 + seed_v) * 2.5 * sc
        var hy: float = bench_y - 34.0 * sc * squash + bob
        c.draw_polygon(ellipse_pts(Vector2(hx, hy + 22 * sc),
            15.0 * sc, 17.0 * sc), PackedColorArray([shirts[k % 4]]))
        c.draw_circle(Vector2(hx, hy), 14.0 * sc, Color(0.96, 0.76, 0.58))
        c.draw_arc(Vector2(hx, hy - 3 * sc), 14.0 * sc, PI, TAU, 14,
            Color(0.22, 0.16, 0.12), 8.0 * sc, true)
    # canopy over the bench, striped, tilting into turns
    var can_y: float = bench_y - 84.0 * sc * squash
    for k in 5:
        var stripe_col: Color = canopy_col if k % 2 == 0 \
            else Color(0.97, 0.94, 0.86)
        var x0: float = p.x - 62.0 * sc + float(k) * 25.0 * sc
        c.draw_polygon(PackedVector2Array([
            Vector2(x0 + tilt * 60.0, can_y),
            Vector2(x0 + 25.0 * sc + tilt * 60.0, can_y),
            Vector2(x0 + 29.0 * sc, can_y + 34.0 * sc),
            Vector2(x0 - 4.0 * sc, can_y + 34.0 * sc)]),
            PackedColorArray([stripe_col]))
    for k in 6:
        c.draw_circle(Vector2(p.x - 62.0 * sc + float(k) * 25.0 * sc,
            can_y + 36.0 * sc), 8.0 * sc,
            canopy_col if k % 2 == 0 else Color(0.97, 0.94, 0.86))
    for side in [-1.0, 1.0]:
        c.draw_line(p + Vector2(side * 56.0 * sc, 30.0 * sc),
            Vector2(p.x + side * 58.0 * sc + tilt * 60.0, can_y + 30.0 * sc),
            Color(0.36, 0.28, 0.20), 5.0 * sc, true)
    # driver pedalling ahead of the bench, bell on the bars
    var dp := p + Vector2(0, 62.0 * sc)
    var leg_phase: float = pedal_phase + seed_v
    for k in 2:
        var foot := dp + Vector2(sin(leg_phase + float(k) * PI) * 20.0 * sc,
            16.0 * sc + cos(leg_phase + float(k) * PI) * 9.0 * sc)
        c.draw_line(dp + Vector2(0, -6 * sc), foot,
            Color(0.30, 0.32, 0.48), 11.0 * sc, true)
        c.draw_circle(foot, 7.0 * sc, Color(0.25, 0.18, 0.12))
    c.draw_polygon(ellipse_pts(dp + Vector2(0, -22 * sc),
        20.0 * sc, 24.0 * sc), PackedColorArray([Color(0.12, 0.55, 0.50)]))
    c.draw_circle(dp + Vector2(0, -56 * sc), 16.0 * sc,
        Color(0.96, 0.76, 0.58))
    c.draw_arc(dp + Vector2(0, -60 * sc), 16.0 * sc, PI, TAU, 14,
        Color(0.85, 0.30, 0.25), 10.0 * sc, true)
    c.draw_line(dp + Vector2(-18 * sc, -34 * sc),
        dp + Vector2(-34 * sc, -2 * sc), Color(0.96, 0.76, 0.58), 10.0 * sc, true)
    c.draw_line(dp + Vector2(18 * sc, -34 * sc),
        dp + Vector2(34 * sc, -2 * sc), Color(0.96, 0.76, 0.58), 10.0 * sc, true)
    c.draw_line(dp + Vector2(-38 * sc, -2 * sc), dp + Vector2(38 * sc, -2 * sc),
        Color(0.36, 0.28, 0.20), 6.0 * sc, true)
    c.draw_circle(dp + Vector2(30 * sc, -10 * sc), 8.0 * sc,
        Color(0.99, 0.85, 0.35))

func draw_status(c: Control) -> void:
    # load + fare pill under the HUD, sized for its longest text
    var pill := Rect2(W() * 0.5 - 212.0, 96.0, 424.0, 60.0)
    rrect(c, pill, 30, Color(0.34, 0.18, 0.11, 0.96),
        Color(1, 1, 1, 0.55), 2)
    var load_s: String = "LOAD "
    for i in MAX_PAX:
        load_s += "●" if i < pax.size() else "○"
    dtext(c, load_s, Vector2(W() * 0.5 - 118.0, 126.0), 28, Color.WHITE)
    dtext(c, "FARE %d" % fare_aboard(), Vector2(W() * 0.5 + 108.0, 126.0),
        28, Color(1.0, 0.88, 0.55))
    # race progress + clock pill, clear of the controls
    var pill2 := Rect2(W() * 0.5 - 252.0, H() - 238.0, 504.0, 58.0)
    rrect(c, pill2, 29, Color(0.34, 0.18, 0.11, 0.85),
        Color(1, 1, 1, 0.5), 2)
    var bar := Rect2(pill2.position.x + 22.0, pill2.position.y + 17.0,
        250.0, 24.0)
    rrect(c, bar, 12, Color(1, 1, 1, 0.22))
    var frac: float = clampf(dist / dist_target, 0.0, 1.0)
    rrect(c, Rect2(bar.position, Vector2(maxf(24.0, bar.size.x * frac),
        bar.size.y)), 12, accent())
    var clock_col: Color = Color(0.94, 0.40, 0.30) if time_left < 6.0 \
        else Color.WHITE
    dtext(c, "%ds  %d/%d" % [int(ceil(time_left)), score, fare_target],
        Vector2(pill2.position.x + 392.0, pill2.position.y + 29.0),
        28, clock_col)

func draw_controls(c: Control) -> void:
    var lr: Rect2 = left_rect()
    var rr: Rect2 = right_rect()
    var br: Rect2 = brake_rect()
    rrect(c, lr, 24, accent().darkened(0.12) if held_left else panel_col(),
        Color(1, 1, 1, 0.65), 3)
    rrect(c, rr, 24, accent().darkened(0.12) if held_right else panel_col(),
        Color(1, 1, 1, 0.65), 3)
    rrect(c, br, 24, Color(0.72, 0.26, 0.22) if held_brake else panel_col(),
        Color(1, 1, 1, 0.65), 3)
    dtext(c, "◀", lr.get_center(), 54, Color.WHITE)
    dtext(c, "▶", rr.get_center(), 54, Color.WHITE)
    dtext(c, "BRAKE", br.get_center(), 38, Color.WHITE)

# ---------------------------------------------------------------- bot
# Drives the fare loop for real: swings to the kerb for the
# next stand while it has room, to the drop flag while loaded,
# and otherwise picks the clearest lane — always braking its
# line around the nearest obstacle row first, because a loaded
# rickshaw turns wide and the bot knows it. The race is long
# enough that it is still mid-street, fares banked, at the end
# of the screenshot sequence.
func selftest_step(_i: int) -> void:
    if finished:
        return
    var target_x: float = 360.0
    var want_kerb: bool = false
    if pax.size() >= 2:
        var best_drop: float = 1.0e9
        for s in drops:
            var dr: Dictionary = s
            if bool(dr["done"]):
                continue
            var rel: float = float(dr["d"]) - dist
            if rel > -60.0 and rel < best_drop:
                best_drop = rel
                target_x = kerb_x(int(dr["side"]))
                want_kerb = rel < 1500.0
    if not want_kerb and pax.size() < 3:
        var best_stand: float = 1.0e9
        for s2 in stands:
            var st: Dictionary = s2
            if bool(st["done"]):
                continue
            var rel2: float = float(st["d"]) - dist
            if rel2 > -60.0 and rel2 < best_stand:
                best_stand = rel2
                if rel2 < 1500.0:
                    target_x = kerb_x(int(st["side"]))
                    want_kerb = true
    if not want_kerb and not pax.is_empty():
        var best_drop2: float = 1.0e9
        for s3 in drops:
            var dr2: Dictionary = s3
            if bool(dr2["done"]):
                continue
            var rel3: float = float(dr2["d"]) - dist
            if rel3 > -60.0 and rel3 < best_drop2:
                best_drop2 = rel3
                if rel3 < 1500.0:
                    target_x = kerb_x(int(dr2["side"]))
                    want_kerb = true
    # obstacle avoidance overrides the fare line when a row is
    # close: choose the nearest lane clear for the next stretch
    var danger: bool = false
    for o in obstacles:
        var ob: Dictionary = o
        var rel4: float = float(ob["d"]) - dist
        var eta: float = rel4 / maxf(speed, 200.0)
        if rel4 > 40.0 and rel4 < 680.0 \
                and absf(rx + rvx * eta - float(ob["x"])) < 108.0:
            danger = true
            break
    if danger:
        var best_lane_x: float = rx
        var best_cost: float = 1.0e9
        for lane in 5:
            var lx: float = lane_x(lane)
            var clear: bool = true
            for o2 in obstacles:
                var ob2: Dictionary = o2
                var rel5: float = float(ob2["d"]) - dist
                if rel5 > -40.0 and rel5 < 980.0 \
                        and absf(lx - float(ob2["x"])) < 92.0:
                    clear = false
                    break
            if clear:
                var cost: float = absf(lx - rx) + absf(lx - target_x) * 0.4
                if cost < best_cost:
                    best_cost = cost
                    best_lane_x = lx
        target_x = best_lane_x
    var dx: float = target_x - rx
    # anticipate the heavy turn: start easing off early
    var lead: float = rvx * 0.32
    held_right = dx - lead > 24.0
    held_left = dx - lead < -24.0
    held_brake = danger and pax.size() >= 2 and speed > 520.0

# Menu motif (extracted verbatim from core draw_menu_art, "marketrickshaw" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
    center.y += 30
    # market street: striped stalls, lanterns, and a
    # loaded rickshaw under its canopy at a FARE stand
    var mrr_panel := Rect2(center + Vector2(-196, -152),
        Vector2(392, 304))
    rrect(c, mrr_panel, 30, Color(0.98, 0.80, 0.55))
    rrect(c, Rect2(center + Vector2(-104, -152), Vector2(208, 304)),
        0, Color(0.62, 0.48, 0.36))
    for mrr_k in 5:
        rrect(c, Rect2(center + Vector2(-6,
            -140.0 + float(mrr_k) * 64.0
            + fmod(time_alive * 60.0, 64.0)), Vector2(12, 38)),
            6, Color(0.94, 0.88, 0.72, 0.6))
    # stalls crowding both kerbs
    for mrr_side in [-1.0, 1.0]:
        for mrr_row in 2:
            var mrr_sx: float = mrr_side * 150.0
            var mrr_sy: float = -86.0 + float(mrr_row) * 158.0
            var mrr_cols: Array[Color] = [Color(0.85, 0.30, 0.25),
                Color(0.10, 0.55, 0.60), Color(0.95, 0.62, 0.18),
                Color(0.55, 0.35, 0.75)]
            var mrr_col: Color = mrr_cols[(mrr_row
                + (0 if mrr_side < 0.0 else 2)) % 4]
            rrect(c, Rect2(center + Vector2(mrr_sx - 44, mrr_sy - 34),
                Vector2(88, 104)), 10, Color(0.50, 0.34, 0.20),
                Color(0.36, 0.23, 0.13), 3)
            for mrr_k2 in 6:
                c.draw_circle(center + Vector2(
                    mrr_sx - 26.0 + float(mrr_k2 % 3) * 26.0,
                    mrr_sy + 6.0 + float(mrr_k2 / 3) * 34.0), 11.0,
                    mrr_cols[(mrr_k2 + mrr_row) % 4])
            for mrr_k3 in 4:
                var mrr_stripe: Color = mrr_col if mrr_k3 % 2 == 0 \
                    else Color(0.97, 0.94, 0.86)
                c.draw_polygon(PackedVector2Array([
                    center + Vector2(mrr_sx - 56
                        + float(mrr_k3) * 28.0, mrr_sy - 62),
                    center + Vector2(mrr_sx - 28
                        + float(mrr_k3) * 28.0, mrr_sy - 62),
                    center + Vector2(mrr_sx - 22
                        + float(mrr_k3) * 28.0, mrr_sy - 30),
                    center + Vector2(mrr_sx - 50
                        + float(mrr_k3) * 28.0, mrr_sy - 30)]),
                    PackedColorArray([mrr_stripe]))
    # lantern string across the street
    var mrr_prev: Vector2 = center + Vector2(-150, -132)
    for mrr_k4 in range(1, 11):
        var mrr_t: float = float(mrr_k4) / 10.0
        var mrr_p: Vector2 = center + Vector2(
            lerpf(-150.0, 150.0, mrr_t),
            -132.0 + sin(mrr_t * PI) * 34.0)
        c.draw_line(mrr_prev, mrr_p, Color(0.30, 0.18, 0.12, 0.8), 3.0, true)
        mrr_prev = mrr_p
        if mrr_k4 < 10:
            var mrr_lcols: Array[Color] = [Color(0.95, 0.42, 0.25),
                Color(0.99, 0.81, 0.20), Color(0.10, 0.63, 0.56),
                Color(0.95, 0.55, 0.75)]
            c.draw_circle(mrr_p + Vector2(0, 14), 11.0,
                mrr_lcols[mrr_k4 % 4])
    # the rickshaw: canopy, two passengers, pedalling driver
    var mrr_bob: float = sin(time_alive * 6.0) * 2.5
    var mrr_base: Vector2 = center + Vector2(0, 18 + mrr_bob)
    for mrr_side2 in [-1.0, 1.0]:
        c.draw_circle(mrr_base + Vector2(mrr_side2 * 56, 44),
            21.0, Color(0.16, 0.14, 0.16))
        c.draw_circle(mrr_base + Vector2(mrr_side2 * 56, 44),
            12.0, Color(0.85, 0.88, 0.90))
    c.draw_circle(mrr_base + Vector2(0, 96), 16.0,
        Color(0.16, 0.14, 0.16))
    c.draw_circle(mrr_base + Vector2(0, 96), 9.0,
        Color(0.85, 0.88, 0.90))
    rrect(c, Rect2(mrr_base + Vector2(-58, -6), Vector2(116, 56)),
        16, Color(0.62, 0.24, 0.28), Color(0.44, 0.16, 0.20), 3)
    var mrr_shirts: Array[Color] = [Color(0.85, 0.30, 0.35),
        Color(0.20, 0.55, 0.80)]
    for mrr_k5 in 2:
        var mrr_hx: float = -26.0 + float(mrr_k5) * 52.0
        c.draw_circle(mrr_base + Vector2(mrr_hx, 6), 17.0,
            mrr_shirts[mrr_k5])
        c.draw_circle(mrr_base + Vector2(mrr_hx, -18), 15.0,
            Color(0.96, 0.76, 0.58))
        c.draw_arc(mrr_base + Vector2(mrr_hx, -21), 15.0, PI, TAU,
            14, Color(0.22, 0.16, 0.12), 8.0, true)
    for mrr_k6 in 5:
        var mrr_stripe2: Color = accent() if mrr_k6 % 2 == 0 \
            else Color(0.97, 0.94, 0.86)
        c.draw_polygon(PackedVector2Array([
            mrr_base + Vector2(-66 + float(mrr_k6) * 27.0, -78),
            mrr_base + Vector2(-39 + float(mrr_k6) * 27.0, -78),
            mrr_base + Vector2(-35 + float(mrr_k6) * 27.0, -42),
            mrr_base + Vector2(-62 + float(mrr_k6) * 27.0, -42)]),
            PackedColorArray([mrr_stripe2]))
    for mrr_k7 in 6:
        c.draw_circle(mrr_base + Vector2(-64
            + float(mrr_k7) * 26.0, -40), 8.0,
            accent() if mrr_k7 % 2 == 0 else Color(0.97, 0.94, 0.86))
    # driver ahead of the bench
    var mrr_dp: Vector2 = mrr_base + Vector2(0, 84)
    c.draw_circle(mrr_dp + Vector2(0, -16), 21.0,
        Color(0.12, 0.55, 0.50))
    c.draw_circle(mrr_dp + Vector2(0, -50), 16.0,
        Color(0.96, 0.76, 0.58))
    c.draw_arc(mrr_dp + Vector2(0, -54), 16.0, PI, TAU, 14,
        Color(0.85, 0.30, 0.25), 10.0, true)
    c.draw_line(mrr_dp + Vector2(-36, 2), mrr_dp + Vector2(36, 2),
        Color(0.36, 0.28, 0.20), 6.0, true)
    c.draw_circle(mrr_dp + Vector2(30, -6), 8.0,
        Color(0.99, 0.85, 0.35))
    # FARE sign at the kerb
    c.draw_line(center + Vector2(126, 128), center + Vector2(126, 44),
        Color(0.36, 0.23, 0.13), 7.0, true)
    rrect(c, Rect2(center + Vector2(76, -8), Vector2(100, 52)),
        16, Color(0.10, 0.45, 0.40, 0.95), Color(1, 1, 1, 0.85), 3)
    dtext(c, "FARE", center + Vector2(126, 18), 34, Color.WHITE)
    rrect(c, Rect2(center + Vector2(-126, 104), Vector2(252, 44)),
        22, Color(0.34, 0.18, 0.11, 0.92), Color(1, 1, 1, 0.8), 3)
    dtext(c, "FARES ARE HEAVY", center + Vector2(0, 126),
        24, Color.WHITE)
    rrect(c, mrr_panel, 30, Color(0, 0, 0, 0),
        Color(0.48, 0.26, 0.14), 8)
