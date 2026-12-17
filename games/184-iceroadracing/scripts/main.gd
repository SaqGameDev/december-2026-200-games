# Ice Road Racing — the frozen lake road where brakes barely work.
# Twist: momentum is the whole game. Steering only nudges a heavy
# lateral drift that keeps sliding long after you let go, the
# brake sheds speed at a crawl (the chevron strip ahead of the
# truck shows your true stopping distance), and the downhill
# keeps building speed. The only real control is steering EARLY:
# line up for each gate long before you reach it, respect the
# black-ice patches where grip almost vanishes, and use the
# snowbanks as the brake the pedal never was.
extends "res://scripts/core.gd"

const ROAD_L := 108.0
const ROAD_R := 612.0
const BRAKE_DECEL := 150.0
const STEER_ACCEL := 640.0

var gates: Array = []      # {d, cx, half, done, hit}
var obstacles: Array = []  # {d, x, kind, r, passed, seed} 0 block 1 pine 2 drums
var patches: Array = []    # {d0, d1, x0, x1, warned} black ice
var dist: float = 0.0
var rx: float = 360.0
var rvx: float = 0.0
var speed: float = 420.0
var cruise: float = 700.0
var held_left: bool = false
var held_right: bool = false
var held_brake: bool = false
var drag_target: float = -1.0
var hull: int = 3
var invuln_t: float = 0.0
var dist_target: float = 16200.0
var gates_hit: int = 0
var gates_needed: int = 6
var near_misses: int = 0
var game_t: float = 0.0
var finished: bool = false
var popup_side: int = 1
var popup_row: int = 0
var score_mark: float = 0.0
var spray_t: float = 0.0
var in_patch: bool = false
var in_bank: bool = false
var bank_msg_cd: float = 0.0
var wheel_phase: float = 0.0

func game_config() -> Dictionary:
    return {
        "title": "Ice Road Racing",
        "subtitle": "Brakes barely work. Steer early.",
        "howto": "Drive the ice road across the frozen lake to the finish banner, threading the flag gates on the way. You must clear most of the gates to win the run.\n\nThis is ice: steering only nudges a heavy sideways drift that keeps sliding after you let go, and the brake is weak — the chevron strip ahead of your truck shows how far you will travel before stopping, and it is a long way. The downhill keeps building speed. Steer early, in small nudges, and plan each gate long before you reach it.\n\nBlack-ice patches take away almost all grip. Snowbanks at the road edge slow you down fast but throw up spray. Dodge ice blocks, fallen pines and fuel drums — three hits wreck the truck — and shave past them for near-miss bonuses. Dead-centre gates pay a perfect-line bonus.",
        "hint": "Steer early. Brakes are weak!",
        "motif": "iceroad", "has_levels": true,
        "bg_top": Color(0.078, 0.188, 0.373),
        "bg_bot": Color(0.639, 0.816, 0.949),
        "accent": Color(0.961, 0.478, 0.188),
        "accent2": Color(0.173, 0.651, 0.847),
        "ink": Color(1.0, 1.0, 1.0),
        "panel": Color(0.071, 0.196, 0.341, 0.94), }

func hash01(n: float) -> float:
    var v: float = sin(n * 12.9898) * 43758.5453
    return v - floor(v)

func truck_y() -> float:
    return H() * 0.68

func left_rect() -> Rect2:
    return Rect2(18.0, H() - 152.0, 148.0, 126.0)

func right_rect() -> Rect2:
    return Rect2(W() - 166.0, H() - 152.0, 148.0, 126.0)

func brake_rect() -> Rect2:
    return Rect2(W() * 0.5 - 96.0, H() - 152.0, 192.0, 126.0)

func next_popup_pos() -> Vector2:
    # alternate two rows above the truck, 62px apart, clear of
    # the status pill, the progress pill and the controls
    popup_row = 1 - popup_row
    popup_side = -popup_side
    var y: float = truck_y() - 262.0 + float(popup_row) * 62.0
    var x: float = clampf(rx + float(popup_side) * 104.0,
        150.0, W() - 150.0)
    return Vector2(x, y)

func alert_pos() -> Vector2:
    return Vector2(W() * 0.5, 238.0)

func grip_factor() -> float:
    return 0.55 if in_patch else 1.0

func stop_distance() -> float:
    # honest braking distance at the weak brake decel, in metres
    return speed * speed / (2.0 * BRAKE_DECEL) / 10.0

# ---------------------------------------------------------------- setup
func reset_game() -> void:
    gates.clear()
    obstacles.clear()
    patches.clear()
    dist = 0.0
    rx = 360.0
    rvx = 0.0
    var lv: int = mini(level, 10)
    cruise = 665.0 + float(lv) * 16.0
    speed = cruise * 0.58
    held_left = false
    held_right = false
    held_brake = false
    drag_target = -1.0
    hull = 3
    invuln_t = 0.0
    dist_target = 15000.0 + float(lv) * 1200.0
    gates_hit = 0
    near_misses = 0
    game_t = 0.0
    finished = false
    popup_side = 1
    popup_row = 0
    score_mark = 0.0
    spray_t = 0.0
    in_patch = false
    in_bank = false
    bank_msg_cd = 0.0
    gen_course()
    gates_needed = int(ceil(float(gates.size()) * 0.55))

func gen_course() -> void:
    var lv: int = mini(level, 10)
    var course_end: float = dist_target + 6000.0
    # gates first: centres swing side to side, never further
    # than a planned early drift can reach
    var gd: float = 1450.0
    var cx: float = 360.0
    var gi: int = 0
    var gate_side: float = 1.0
    while gd < dist_target - 500.0:
        var h1: float = hash01(float(lv * 211 + gi * 37 + 5))
        if gi > 0:
            # alternate sides so every gate asks for a fresh
            # early drift; now and then two in a row one side
            if h1 < 0.82:
                gate_side = -gate_side
            cx = 360.0 + gate_side * (78.0 + h1 * 82.0
                + float(lv) * 3.0)
            cx = clampf(cx, 205.0, 515.0)
        var half: float = maxf(88.0, 118.0 - float(lv) * 3.0)
        gates.append({"d": gd, "cx": cx, "half": half,
            "done": false, "hit": false})
        gd += 1480.0 + h1 * 260.0
        gi += 1
    # black-ice patches between gates, offset from the gate line
    var pd: float = 2250.0
    var pi2: int = 0
    while pd < course_end:
        var h2: float = hash01(float(lv * 97 + pi2 * 53 + 9))
        var px0: float = 130.0 + h2 * 300.0
        patches.append({"d0": pd, "d1": pd + 780.0 + h2 * 420.0,
            "x0": px0, "x1": px0 + 190.0 + h2 * 90.0,
            "warned": false})
        pd += 2350.0 + h2 * 650.0
        pi2 += 1
    # obstacle rows that always leave a wide way through and
    # never sit on a gate line
    var row_d: float = 1050.0
    var ri: int = 0
    while row_d < course_end:
        var h3: float = hash01(float(lv * 61 + ri * 41 + 2))
        var n_ob: int = 1
        if h3 > 0.78 and row_d > 2600.0:
            n_ob = 2
        for k in n_ob:
            var h4: float = hash01(float(lv * 83 + ri * 67
                + k * 101 + 7))
            var ox: float = 165.0 + h4 * 390.0
            if k == 1:
                ox = clampf(720.0 - ox, 165.0, 555.0)
            var blocked: bool = false
            for g in gates:
                var gt: Dictionary = g
                if absf(row_d - float(gt["d"])) < 560.0 \
                        and absf(ox - float(gt["cx"])) < 175.0:
                    blocked = true
                    break
            if blocked:
                continue
            var kind: int = int(h4 * 3.0) % 3
            obstacles.append({"d": row_d + h4 * 90.0, "x": ox,
                "kind": kind, "r": 46.0 if kind == 1 else 40.0,
                "passed": false, "seed": h4 * 100.0})
        row_d += 790.0 + h3 * 190.0 - float(lv) * 5.0
        ri += 1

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
    bank_msg_cd = maxf(0.0, bank_msg_cd - delta)
    # where are we? black ice and snowbank state for this frame
    in_patch = false
    for p in patches:
        var pt: Dictionary = p
        if dist >= float(pt["d0"]) and dist <= float(pt["d1"]) \
                and rx >= float(pt["x0"]) and rx <= float(pt["x1"]):
            in_patch = true
            if not bool(pt["warned"]):
                pt["warned"] = true
                popup(alert_pos(), "BLACK ICE — NO GRIP!",
                    Color(0.55, 0.85, 1.0))
                sfx("fail", 1.25)
            break
    var was_bank: bool = in_bank
    in_bank = rx < ROAD_L + 34.0 or rx > ROAD_R - 34.0
    if in_bank and not was_bank and speed > 520.0 \
            and bank_msg_cd <= 0.0:
        bank_msg_cd = 2.2
        popup(alert_pos(), "SNOWBANK SLOWS YOU",
            Color(0.85, 0.93, 1.0))
        sfx("pop", 0.7)
    # steering: a nudge to a heavy drift. Grip scales both the
    # shove and how fast the slide dies away — on ice, barely.
    var steer: int = (1 if held_right else 0) \
        - (1 if held_left else 0)
    if drag_target >= 0.0:
        # drag aims where you want to BE; the truck still has
        # to drift there, so anticipation is built in
        var predicted: float = rx + rvx * 0.55
        steer = 0
        if drag_target - predicted > 30.0:
            steer = 1
        elif drag_target - predicted < -30.0:
            steer = -1
    var grip: float = grip_factor()
    if steer != 0:
        rvx += float(steer) * STEER_ACCEL * grip * delta
    else:
        rvx = move_toward(rvx, 0.0,
            (105.0 if in_patch else 230.0) * delta)
    rvx = clampf(rvx, -445.0, 445.0)
    rx += rvx * delta
    # snowbanks: deep snow grabs the wheels and kills speed
    if rx < 74.0:
        rx = 74.0
        rvx = maxf(rvx, 60.0)
    elif rx > 646.0:
        rx = 646.0
        rvx = minf(rvx, -60.0)
    # forward speed: the downhill builds it, the brake barely
    # dents it, the snowbank is the real brake
    var slope_push: float = 46.0 + float(mini(level, 10)) * 2.0
    if held_brake:
        # the downhill fights the weak brake: holding it all the
        # way down still leaves most of the cruise speed on, so
        # the whole course cannot be crawled at walking pace
        speed -= maxf(40.0, BRAKE_DECEL - slope_push) * delta
        var brake_floor: float = cruise * 0.78
        if speed < brake_floor:
            speed = brake_floor
    elif in_bank:
        speed = move_toward(speed, 360.0, 620.0 * delta)
    else:
        speed += slope_push * delta
        var cap: float = cruise + 150.0
        if speed > cap:
            speed = move_toward(speed, cap, 90.0 * delta)
    speed = clampf(speed, 240.0, 860.0)
    dist += speed * delta
    wheel_phase += delta * speed * 0.030
    if dist - score_mark >= 500.0:
        score_mark = dist
        add_score(5)
    # spray from the wheels, heavier in the bank or braking
    spray_t -= delta
    if spray_t <= 0.0 and speed > 430.0:
        spray_t = 0.07 if in_bank else 0.12
        var n_spray: int = 4 if in_bank else 2
        burst(Vector2(rx + rng.randf_range(-34.0, 34.0),
            truck_y() + 74.0), Color(0.94, 0.98, 1.0, 0.75),
            n_spray, 105.0)
    step_gates()
    if finished:
        return
    step_obstacles()
    if finished:
        return
    if dist >= dist_target:
        finished = true
        if gates_hit >= gates_needed:
            var bonus: int = 200 + hull * 60 + gates_hit * 30 \
                + near_misses * 10
            add_score(bonus, next_popup_pos(),
                Color(1.0, 0.84, 0.30))
            burst(Vector2(rx, truck_y() - 110.0), accent(),
                32, 330.0)
            burst(Vector2(rx - 90.0, truck_y() - 170.0),
                accent2(), 22, 280.0)
            game_over(true,
                "Ice road crossed! Gates %d of %d, hull %d."
                % [gates_hit, gates.size(), hull])
        else:
            game_over(false,
                "Finished, but gates fell short: %d of %d needed."
                % [gates_hit, gates_needed])

func step_gates() -> void:
    for g in gates:
        var gt: Dictionary = g
        if bool(gt["done"]):
            continue
        var rel: float = float(gt["d"]) - dist
        if rel < -70.0:
            gt["done"] = true
            var off: float = absf(rx - float(gt["cx"]))
            if off <= float(gt["half"]):
                gt["hit"] = true
                gates_hit += 1
                popup(next_popup_pos(), "GATE %d/%d!"
                    % [gates_hit, gates.size()], accent2())
                if off < 38.0:
                    add_score(120, next_popup_pos(),
                        Color(1.0, 0.84, 0.30))
                    popup(next_popup_pos(), "PERFECT LINE!",
                        Color(1.0, 0.84, 0.30))
                else:
                    add_score(80, next_popup_pos(), accent())
                burst(Vector2(rx, truck_y() - 80.0),
                    accent2(), 18, 260.0)
                sfx("success", 1.05)
                buzz(24)
            else:
                popup(alert_pos(), "GATE MISSED",
                    Color(1.0, 0.62, 0.40))
                sfx("fail", 0.95)

func step_obstacles() -> void:
    for o in obstacles:
        var ob: Dictionary = o
        var rel: float = float(ob["d"]) - dist
        if rel < -200.0 or rel > 260.0:
            continue
        var dx: float = absf(rx - float(ob["x"]))
        var hit_r: float = float(ob["r"]) + 28.0
        if absf(rel) < 62.0 and dx < hit_r:
            if invuln_t <= 0.0:
                crash(ob)
                if finished:
                    return
        elif not bool(ob["passed"]) and rel < -62.0:
            ob["passed"] = true
            if dx < hit_r + 46.0 and invuln_t <= 0.0:
                near_misses += 1
                add_score(25, next_popup_pos(), accent())
                popup(next_popup_pos(), "NEAR MISS!", accent())
                sfx("pop", 1.45)

func crash(ob: Dictionary) -> void:
    hull -= 1
    invuln_t = 1.5
    speed *= 0.45
    rvx = 230.0 if rx >= float(ob["x"]) else -230.0
    do_shake(12.0)
    buzz(85)
    sfx("hit", 0.8)
    burst(Vector2(rx, truck_y() - 40.0),
        Color(0.85, 0.93, 1.0), 26, 310.0)
    burst(Vector2(rx, truck_y() - 95.0), accent(), 14, 240.0)
    if hull <= 0:
        finished = true
        game_over(false,
            "The truck is wrecked on the ice. Gates %d of %d."
            % [gates_hit, gates.size()])
        return
    popup(alert_pos(), "CRASH! HULL %d" % hull,
        Color(1.0, 0.50, 0.38))

func hud_text() -> String:
    var hearts_s: String = ""
    for i in 3:
        hearts_s += ("♥" if i < hull else "♡")
    return "%s  Gate %d/%d" % [hearts_s, gates_hit, gates.size()]

func next_gate() -> Dictionary:
    var best: Dictionary = {}
    var best_rel: float = 1.0e9
    for g in gates:
        var gt: Dictionary = g
        if bool(gt["done"]):
            continue
        var rel: float = float(gt["d"]) - dist
        if rel > -70.0 and rel < best_rel:
            best_rel = rel
            best = gt
    return best

# ---------------------------------------------------------------- drawing
func ellipse_pts(centre: Vector2, rx2: float, ry: float) -> PackedVector2Array:
    var pts := PackedVector2Array()
    for i in 26:
        var a: float = float(i) / 26.0 * TAU
        pts.append(centre + Vector2(cos(a) * rx2, sin(a) * ry))
    return pts

func screen_y(d: float) -> float:
    return truck_y() - (d - dist)

func draw_game(c: Control) -> void:
    draw_road(c)
    for p in patches:
        draw_patch(c, p)
    draw_brake_telegraph(c)
    for g in gates:
        draw_gate(c, g)
    draw_finish(c)
    for o in obstacles:
        var ob: Dictionary = o
        var y: float = screen_y(float(ob["d"]))
        if y > -140.0 and y < H() + 140.0:
            draw_obstacle(c, ob, y)
    draw_truck(c, Vector2(rx, truck_y()), 1.0)
    draw_status(c)
    draw_controls(c)

func draw_road(c: Control) -> void:
    var w: float = W()
    var h: float = H()
    # snowfields either side of the ice road
    rrect(c, Rect2(-10, -10, w + 20, h + 20), 1,
        Color(0.90, 0.95, 1.0))
    # distant shore hills along the top
    for i in 5:
        var hx: float = float(i) * 190.0 - 60.0
        c.draw_polygon(PackedVector2Array([
            Vector2(hx, 120), Vector2(hx + 110, 30),
            Vector2(hx + 230, 120)]),
            PackedColorArray([Color(0.62, 0.78, 0.94)]))
        c.draw_polygon(PackedVector2Array([
            Vector2(hx + 78, 58), Vector2(hx + 110, 30),
            Vector2(hx + 144, 58), Vector2(hx + 124, 66),
            Vector2(hx + 108, 54), Vector2(hx + 92, 66)]),
            PackedColorArray([Color(0.97, 0.99, 1.0)]))
    # the ice road itself
    rrect(c, Rect2(ROAD_L, -10, ROAD_R - ROAD_L, h + 20), 1,
        Color(0.66, 0.84, 0.97))
    rrect(c, Rect2(ROAD_L + 26, -10, ROAD_R - ROAD_L - 52, h + 20),
        1, Color(0.74, 0.89, 0.99))
    # polished wheel tracks scrolling past
    var track_off: float = fmod(dist, 190.0)
    for lane_x in [218.0, 360.0, 502.0]:
        var yy: float = -190.0 + track_off
        while yy < h + 60.0:
            rrect(c, Rect2(lane_x - 34, yy, 68, 104), 30,
                Color(0.86, 0.94, 1.0, 0.55))
            yy += 190.0
    # hairline cracks in the ice, scrolling with the road
    for i in 14:
        var seg: float = floor(dist / 340.0) + float(i)
        var cy: float = truck_y() - (seg * 340.0 - dist)
        if cy < -80.0 or cy > h + 80.0:
            continue
        var cx2: float = 150.0 + hash01(seg * 3.7) * 420.0
        var pts := PackedVector2Array()
        for k in 5:
            pts.append(Vector2(cx2 + (hash01(seg + float(k)) - 0.5)
                * 90.0 + float(k) * 22.0,
                cy + float(k) * 17.0))
        for k2 in range(pts.size() - 1):
            c.draw_line(pts[k2], pts[k2 + 1],
                Color(0.45, 0.68, 0.90, 0.65), 3.0, true)
    # snowbank edges: chunky, bright, clearly the slow stuff
    for side in 2:
        var ex: float = ROAD_L if side == 0 else ROAD_R
        var off2: float = fmod(dist, 128.0)
        var yy2: float = -128.0 + off2
        var row: int = 0
        while yy2 < h + 80.0:
            var bump: float = hash01(floor(dist / 128.0)
                + float(row) + float(side) * 40.0) * 14.0
            c.draw_circle(Vector2(ex + (6.0 if side == 0 else -6.0),
                yy2), 40.0 + bump, Color(0.97, 0.99, 1.0))
            c.draw_circle(Vector2(ex + (-26.0 if side == 0 else 26.0),
                yy2 + 44.0), 32.0 + bump * 0.6,
                Color(0.93, 0.97, 1.0))
            yy2 += 128.0
            row += 1
    # pines on the snowfields, scrolling slower than the road
    for i in 10:
        var seg2: float = floor(dist / 430.0) + float(i)
        var py2: float = truck_y() - (seg2 * 430.0 - dist) * 0.92
        if py2 < -120.0 or py2 > h + 120.0:
            continue
        var side2: int = int(seg2) % 2
        var tx: float = 52.0 if side2 == 0 else w - 52.0
        tx += (hash01(seg2 * 7.1) - 0.5) * 26.0
        draw_pine(c, Vector2(tx, py2), 0.9
            + hash01(seg2 * 3.3) * 0.35)

func draw_pine(c: Control, base: Vector2, sc: float) -> void:
    c.draw_line(base + Vector2(0, 26 * sc), base,
        Color(0.36, 0.23, 0.13), 9.0 * sc, true)
    for i in 3:
        var ty: float = base.y - float(i) * 30.0 * sc
        var tw: float = (52.0 - float(i) * 13.0) * sc
        c.draw_polygon(PackedVector2Array([
            Vector2(base.x - tw, ty), Vector2(base.x + tw, ty),
            Vector2(base.x, ty - 52.0 * sc)]),
            PackedColorArray([Color(0.13, 0.42, 0.30)
                if i % 2 == 0 else Color(0.16, 0.50, 0.35)]))
        c.draw_polygon(PackedVector2Array([
            Vector2(base.x - tw * 0.55, ty - 18.0 * sc),
            Vector2(base.x + tw * 0.55, ty - 18.0 * sc),
            Vector2(base.x, ty - 52.0 * sc)]),
            PackedColorArray([Color(0.95, 0.98, 1.0, 0.85)]))

func draw_patch(c: Control, pt: Dictionary) -> void:
    var y_top: float = screen_y(float(pt["d1"]))
    var y_bot: float = screen_y(float(pt["d0"]))
    if y_bot < -60.0 or y_top > H() + 60.0:
        return
    var rect := Rect2(float(pt["x0"]), y_top,
        float(pt["x1"]) - float(pt["x0"]), y_bot - y_top)
    rrect(c, rect, 36, Color(0.16, 0.34, 0.58, 0.78),
        Color(0.75, 0.90, 1.0, 0.8), 3)
    # glassy streaks and crack stars on the black ice
    for i in 4:
        var sx: float = rect.position.x + rect.size.x \
            * (0.18 + float(i) * 0.21)
        c.draw_line(Vector2(sx, y_top + 26),
            Vector2(sx + 30, y_bot - 26),
            Color(0.80, 0.92, 1.0, 0.55), 6.0, true)
    var label_y: float = clampf(y_bot - 34.0, 196.0, H() - 300.0)
    if y_bot > 150.0 and y_top < H() - 260.0:
        rrect(c, Rect2(rect.get_center().x - 92, label_y - 21,
            184, 42), 21, Color(0.07, 0.20, 0.38, 0.88),
            Color(1, 1, 1, 0.5), 2)
        dtext(c, "BLACK ICE", Vector2(rect.get_center().x, label_y),
            25, Color(0.75, 0.92, 1.0))

func draw_brake_telegraph(c: Control) -> void:
    # the chevron strip: how far the truck travels before the
    # weak brake could actually stop it
    var stop_px: float = speed * speed / (2.0 * BRAKE_DECEL)
    var show_len: float = minf(stop_px, 640.0)
    var top_y: float = truck_y() - 84.0 - show_len
    var bright: float = 0.55 if held_brake else 0.30
    var col := Color(0.95, 0.35, 0.22, bright)
    c.draw_line(Vector2(rx - 52, truck_y() - 84),
        Vector2(rx - 52, top_y), col, 5.0, true)
    c.draw_line(Vector2(rx + 52, truck_y() - 84),
        Vector2(rx + 52, top_y), col, 5.0, true)
    var yy: float = truck_y() - 120.0
    while yy > top_y + 16.0:
        c.draw_polygon(PackedVector2Array([
            Vector2(rx - 44, yy), Vector2(rx + 44, yy),
            Vector2(rx, yy - 34)]), PackedColorArray([col]))
        yy -= 76.0
    if stop_px > 640.0:
        dtext(c, "▲", Vector2(rx, top_y - 8), 34,
            Color(0.95, 0.35, 0.22, 0.85))

func draw_gate(c: Control, gt: Dictionary) -> void:
    var y: float = screen_y(float(gt["d"]))
    if y < -120.0 or y > H() + 120.0:
        return
    var cx: float = float(gt["cx"])
    var half: float = float(gt["half"])
    var done: bool = bool(gt["done"])
    var hit: bool = bool(gt["hit"])
    var line_col: Color = Color(0.30, 0.85, 0.45, 0.85) if hit \
        else (Color(0.65, 0.70, 0.78, 0.6) if done
        else Color(1.0, 0.72, 0.25, 0.9))
    # the gate line across the gap you must thread
    var xx: float = cx - half
    while xx < cx + half - 26.0:
        c.draw_line(Vector2(xx, y), Vector2(xx + 30, y),
            line_col, 7.0, true)
        xx += 48.0
    for side in 2:
        var px2: float = cx - half if side == 0 else cx + half
        c.draw_line(Vector2(px2, y + 44), Vector2(px2, y - 74),
            Color(0.85, 0.30, 0.22), 10.0, true)
        c.draw_circle(Vector2(px2, y - 80), 11.0,
            Color(1.0, 0.84, 0.30))
        var wave: float = sin(game_t * 7.0 + float(side) * 2.0) * 6.0
        var dirv: float = 1.0 if side == 0 else -1.0
        c.draw_polygon(PackedVector2Array([
            Vector2(px2, y - 74),
            Vector2(px2 + dirv * 54.0, y - 60 + wave),
            Vector2(px2, y - 44)]),
            PackedColorArray([accent() if not done
                else Color(0.70, 0.74, 0.80)]))
        c.draw_circle(Vector2(px2, y + 48), 20.0,
            Color(0.96, 0.98, 1.0))
    if not done:
        # backing pill so the label reads over the ice
        rrect(c, Rect2(cx - 58, y - 138, 116, 42), 21,
            Color(0.07, 0.20, 0.38, 0.88),
            Color(1, 1, 1, 0.5), 2)
        dtext(c, "GATE", Vector2(cx, y - 117), 26, accent())

func draw_finish(c: Control) -> void:
    var y: float = screen_y(dist_target)
    if y < -220.0 or y > H() + 160.0:
        return
    for side in 2:
        var px2: float = ROAD_L + 16.0 if side == 0 \
            else ROAD_R - 16.0
        c.draw_line(Vector2(px2, y + 60), Vector2(px2, y - 150),
            Color(0.30, 0.34, 0.48), 13.0, true)
    # checkered banner
    var bx: float = ROAD_L + 16.0
    var bw: float = ROAD_R - ROAD_L - 32.0
    for row in 2:
        for col_i in 12:
            var sq_col: Color = Color(0.10, 0.12, 0.20) \
                if (row + col_i) % 2 == 0 else Color.WHITE
            rrect(c, Rect2(bx + float(col_i) * bw / 12.0,
                y - 150.0 + float(row) * 34.0, bw / 12.0, 34),
                2, sq_col)
    rrect(c, Rect2(W() * 0.5 - 104, y - 216, 208, 48), 24,
        Color(0.07, 0.20, 0.38, 0.90), Color(1, 1, 1, 0.55), 2)
    dtext(c, "FINISH", Vector2(W() * 0.5, y - 192), 30, accent())
    # checkered line on the ice
    for col_i2 in 12:
        var sq2: Color = Color(0.10, 0.12, 0.20) \
            if col_i2 % 2 == 0 else Color.WHITE
        rrect(c, Rect2(bx + float(col_i2) * bw / 12.0, y,
            bw / 12.0, 30), 2, sq2)

func draw_obstacle(c: Control, ob: Dictionary, y: float) -> void:
    var p := Vector2(float(ob["x"]), y)
    var kind: int = int(ob["kind"])
    # shadow blob on the ice
    c.draw_polygon(ellipse_pts(p + Vector2(6, 16), 52.0, 20.0),
        PackedColorArray([Color(0.35, 0.55, 0.80, 0.45)]))
    if kind == 0:
        # jagged ice block
        var pts := PackedVector2Array()
        for i in 8:
            var a: float = float(i) / 8.0 * TAU
            var r: float = 34.0 + hash01(float(ob["seed"])
                + float(i)) * 20.0
            pts.append(p + Vector2(cos(a) * r, sin(a) * r * 0.82))
        c.draw_polygon(pts,
            PackedColorArray([Color(0.78, 0.92, 1.0)]))
        c.draw_polygon(ellipse_pts(p + Vector2(-8, -12), 24.0, 16.0),
            PackedColorArray([Color(0.93, 0.98, 1.0)]))
        c.draw_line(p + Vector2(-26, 8), p + Vector2(4, -18),
            Color(0.45, 0.68, 0.90), 4.0, true)
        c.draw_line(p + Vector2(4, -18), p + Vector2(28, 4),
            Color(0.45, 0.68, 0.90), 4.0, true)
    elif kind == 1:
        # fallen pine across the road
        var ang: float = (hash01(float(ob["seed"])) - 0.5) * 0.7
        var dirv := Vector2(cos(ang), sin(ang))
        c.draw_line(p - dirv * 58.0, p + dirv * 58.0,
            Color(0.36, 0.23, 0.13), 17.0, true)
        for i in 5:
            var t: float = -0.8 + float(i) * 0.4
            var bp: Vector2 = p + dirv * 58.0 * t
            c.draw_circle(bp + Vector2(0, -14), 25.0
                - absf(t) * 8.0, Color(0.14, 0.46, 0.32))
            c.draw_circle(bp + Vector2(-6, -24), 15.0,
                Color(0.94, 0.98, 1.0, 0.9))
        c.draw_circle(p - dirv * 58.0, 13.0,
            Color(0.72, 0.52, 0.32))
        c.draw_circle(p - dirv * 58.0, 7.0,
            Color(0.55, 0.38, 0.22))
    else:
        # fuel drums, one tipped over
        for i in 3:
            var dp: Vector2 = p + Vector2(float(i - 1) * 34.0,
                8.0 if i == 1 else -4.0)
            rrect(c, Rect2(dp.x - 19, dp.y - 26, 38, 52), 9,
                Color(0.85, 0.32, 0.20) if i != 1
                else Color(0.20, 0.45, 0.75),
                Color(0.16, 0.20, 0.32), 3)
            c.draw_line(dp + Vector2(-19, -8), dp + Vector2(19, -8),
                Color(1, 1, 1, 0.75), 5.0, true)
            c.draw_line(dp + Vector2(-19, 10), dp + Vector2(19, 10),
                Color(1, 1, 1, 0.75), 5.0, true)
            c.draw_polygon(ellipse_pts(dp + Vector2(0, -26),
                19.0, 7.0),
                PackedColorArray([Color(0.95, 0.96, 0.98)]))

func draw_truck(c: Control, p: Vector2, sc: float) -> void:
    if invuln_t > 0.0 and int(game_t * 14.0) % 2 == 0:
        return
    # drift tilt: the truck points where it travels, not where
    # the nose aims — the slide made visible
    var tilt: float = clampf(rvx / maxf(speed, 300.0), -0.5, 0.5)
    var fwd := Vector2(sin(tilt), -cos(tilt))
    var side := Vector2(cos(tilt), sin(tilt))
    var shadow: Vector2 = p + Vector2(8, 14)
    c.draw_polygon(ellipse_pts(shadow, 56.0 * sc, 86.0 * sc),
        PackedColorArray([Color(0.35, 0.55, 0.80, 0.45)]))
    # wheels, steered into the drift
    for wx in [-1.0, 1.0]:
        for wy in [-1.0, 1.0]:
            var wp: Vector2 = p + side * wx * 46.0 * sc \
                + fwd * wy * 56.0 * sc
            rrect(c, Rect2(wp.x - 13 * sc, wp.y - 21 * sc,
                26 * sc, 42 * sc), 9, Color(0.12, 0.14, 0.22))
            c.draw_circle(wp, 8.0 * sc, Color(0.62, 0.68, 0.78))
    # cargo bed with crates and a tarpaulin
    var bed_c: Vector2 = p - fwd * 26.0 * sc
    var bed_pts := PackedVector2Array([
        bed_c - side * 46 * sc - fwd * 52 * sc,
        bed_c + side * 46 * sc - fwd * 52 * sc,
        bed_c + side * 46 * sc + fwd * 34 * sc,
        bed_c - side * 46 * sc + fwd * 34 * sc])
    c.draw_polygon(bed_pts,
        PackedColorArray([Color(0.22, 0.48, 0.72)]))
    var tarp_c: Vector2 = p - fwd * 34.0 * sc
    var tarp_pts := PackedVector2Array([
        tarp_c - side * 40 * sc - fwd * 40 * sc,
        tarp_c + side * 40 * sc - fwd * 40 * sc,
        tarp_c + side * 40 * sc + fwd * 26 * sc,
        tarp_c - side * 40 * sc + fwd * 26 * sc])
    c.draw_polygon(tarp_pts,
        PackedColorArray([Color(0.96, 0.55, 0.20)]))
    for i in 3:
        var strap: Vector2 = tarp_c + fwd * (float(i - 1) * 26.0) * sc
        c.draw_line(strap - side * 40 * sc, strap + side * 40 * sc,
            Color(0.62, 0.34, 0.12), 6.0 * sc, true)
    # cab
    var cab_c: Vector2 = p + fwd * 48.0 * sc
    var cab_pts := PackedVector2Array([
        cab_c - side * 44 * sc - fwd * 34 * sc,
        cab_c + side * 44 * sc - fwd * 34 * sc,
        cab_c + side * 40 * sc + fwd * 36 * sc,
        cab_c - side * 40 * sc + fwd * 36 * sc])
    c.draw_polygon(cab_pts, PackedColorArray([accent()]))
    var glass_c: Vector2 = p + fwd * 62.0 * sc
    var glass_pts := PackedVector2Array([
        glass_c - side * 34 * sc - fwd * 13 * sc,
        glass_c + side * 34 * sc - fwd * 13 * sc,
        glass_c + side * 31 * sc + fwd * 13 * sc,
        glass_c - side * 31 * sc + fwd * 13 * sc])
    c.draw_polygon(glass_pts,
        PackedColorArray([Color(0.62, 0.85, 0.98)]))
    c.draw_line(glass_c - side * 20 * sc - fwd * 8 * sc,
        glass_c + side * 6 * sc + fwd * 8 * sc,
        Color(1, 1, 1, 0.8), 5.0 * sc, true)
    # roof beacon and headlights
    c.draw_circle(p + fwd * 38.0 * sc, 9.0 * sc,
        Color(1.0, 0.84, 0.30))
    for hx in [-1.0, 1.0]:
        var hp: Vector2 = p + fwd * 86.0 * sc + side * hx * 30.0 * sc
        c.draw_circle(hp, 16.0 * sc, Color(1.0, 0.95, 0.70, 0.35))
        c.draw_circle(hp, 8.0 * sc, Color(1.0, 0.97, 0.82))
    # brake lights flare when the weak brake is held
    for bx in [-1.0, 1.0]:
        var bp2: Vector2 = p - fwd * 80.0 * sc + side * bx * 34.0 * sc
        if held_brake:
            c.draw_circle(bp2, 17.0 * sc,
                Color(1.0, 0.25, 0.18, 0.45))
        c.draw_circle(bp2, 8.0 * sc,
            Color(1.0, 0.30, 0.22) if held_brake
            else Color(0.65, 0.22, 0.18))

func draw_status(c: Control) -> void:
    # dark backing behind the white/orange core HUD labels so the
    # snowfields cannot swallow the Score/Gate text (Patch 5)
    rrect(c, Rect2(14.0, 10.0, W() - 132.0, 64.0), 20,
        Color(0.07, 0.20, 0.38, 0.88), Color(1, 1, 1, 0.45), 2)
    # speed + honest stopping distance pill under the HUD
    var pill := Rect2(W() * 0.5 - 224.0, 94.0, 448.0, 60.0)
    rrect(c, pill, 30, Color(0.07, 0.20, 0.38, 0.90),
        Color(1, 1, 1, 0.55), 2)
    var kmh: int = int(speed * 0.115)
    dtext(c, "%d km/h" % kmh, Vector2(W() * 0.5 - 118.0, 124.0),
        30, Color.WHITE)
    var stop_col: Color = Color(1.0, 0.55, 0.42) if held_brake \
        else Color(1.0, 0.88, 0.55)
    dtext(c, "STOP %dm" % int(stop_distance()),
        Vector2(W() * 0.5 + 104.0, 124.0), 30, stop_col)
    if in_patch:
        rrect(c, Rect2(W() * 0.5 - 128.0, 162.0, 256.0, 44.0), 22,
            Color(0.55, 0.16, 0.12, 0.90),
            Color(1, 1, 1, 0.55), 2)
        dtext(c, "NO GRIP!", Vector2(W() * 0.5, 184.0), 26,
            Color.WHITE)
    # progress + gates pill, clear of the controls
    var pill2 := Rect2(W() * 0.5 - 296.0, H() - 254.0, 592.0, 58.0)
    rrect(c, pill2, 29, Color(0.07, 0.20, 0.38, 0.88),
        Color(1, 1, 1, 0.5), 2)
    var bar := Rect2(pill2.position.x + 22.0,
        pill2.position.y + 17.0, 210.0, 24.0)
    rrect(c, bar, 12, Color(1, 1, 1, 0.22))
    var frac: float = clampf(dist / dist_target, 0.0, 1.0)
    rrect(c, Rect2(bar.position,
        Vector2(maxf(24.0, bar.size.x * frac), bar.size.y)),
        12, accent2())
    dtext(c, "GATES %d/%d NEED %d"
        % [gates_hit, gates.size(), gates_needed],
        Vector2(pill2.position.x + 414.0, pill2.position.y + 29.0),
        25, Color.WHITE)

func draw_controls(c: Control) -> void:
    var lr: Rect2 = left_rect()
    var rr: Rect2 = right_rect()
    var br: Rect2 = brake_rect()
    rrect(c, lr, 24, accent().darkened(0.12) if held_left
        else panel_col(), Color(1, 1, 1, 0.65), 3)
    rrect(c, rr, 24, accent().darkened(0.12) if held_right
        else panel_col(), Color(1, 1, 1, 0.65), 3)
    rrect(c, br, 24, Color(0.72, 0.26, 0.22) if held_brake
        else panel_col(), Color(1, 1, 1, 0.65), 3)
    dtext(c, "◀", lr.get_center(), 54, Color.WHITE)
    dtext(c, "▶", rr.get_center(), 54, Color.WHITE)
    dtext(c, "BRAKE", br.get_center() + Vector2(0, -14), 38,
        Color.WHITE)
    dtext(c, "(weak!)", br.get_center() + Vector2(0, 30), 23,
        Color(1, 1, 1, 0.85))

# ---------------------------------------------------------------- bot
# Drives the anticipation game for real: it picks its line from
# the next gate up to 2,600px out — long before the gate is
# close — scores candidate lines for obstacle clearance, and
# steers by desired drift velocity, easing off early so the
# slide settles on the gate centre. It brakes only when a line
# is truly blocked, knowing the brake will not save it late.
# The run is long enough that it is still mid-road, gates
# banked, when the screenshots end.
func selftest_step(_i: int) -> void:
    if finished:
        return
    var gate: Dictionary = next_gate()
    var gate_cx: float = 360.0
    var gate_rel: float = 1.0e9
    if not gate.is_empty():
        gate_cx = float(gate["cx"])
        gate_rel = float(gate["d"]) - dist
    # candidate lines across the road, scored on clearance from
    # obstacles in the next stretch and closeness to the gate
    var gate_weight: float = 0.25
    if gate_rel < 2600.0:
        gate_weight = lerpf(1.6, 0.45,
            clampf(gate_rel / 2600.0, 0.0, 1.0))
    var best_x: float = gate_cx
    var best_cost: float = 1.0e9
    for cand in [175.0, 240.0, 305.0, 360.0, 415.0, 480.0,
            545.0, gate_cx]:
        var cost: float = absf(cand - gate_cx) * gate_weight \
            + absf(cand - rx) * 0.22
        for o in obstacles:
            var ob: Dictionary = o
            var rel: float = float(ob["d"]) - dist
            if rel > -40.0 and rel < 1500.0:
                var clear: float = absf(cand - float(ob["x"]))
                if clear < 170.0:
                    cost += (170.0 - clear) * 11.0 \
                        * (1.0 - rel / 1650.0)
        if cost < best_cost:
            best_cost = cost
            best_x = cand
    # desired drift: fast when far, settling as the line nears,
    # so the slide is killed before the gate, not at it
    var desired_rvx: float = clampf((best_x - rx) * 0.92,
        -325.0, 325.0)
    held_right = rvx < desired_rvx - 26.0
    held_left = rvx > desired_rvx + 26.0
    # brake only for a genuinely blocked line at speed, early
    var blocked: bool = false
    for o2 in obstacles:
        var ob2: Dictionary = o2
        var rel2: float = float(ob2["d"]) - dist
        var eta: float = rel2 / maxf(speed, 300.0)
        if rel2 > 60.0 and rel2 < 760.0 \
                and absf(rx + rvx * eta - float(ob2["x"])) < 92.0:
            blocked = true
            break
    held_brake = blocked and speed > 800.0

# Menu motif (extracted verbatim from core draw_menu_art, "iceroad" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
    center.y += 26
    # frozen lake road panel: the truck drifting up
    # the ice toward a flag gate, brake chevrons
    # showing how far stopping really takes
    var irr_panel := Rect2(center + Vector2(-196, -152),
        Vector2(392, 304))
    rrect(c, irr_panel, 30, Color(0.90, 0.95, 1.0))
    # distant shore hills
    for irr_hill in 3:
        var irr_hx: float = -198.0 + float(irr_hill) * 150.0
        c.draw_polygon(PackedVector2Array([
            center + Vector2(irr_hx, -96),
            center + Vector2(irr_hx + 88, -150),
            center + Vector2(irr_hx + 186, -96)]),
            PackedColorArray([Color(0.62, 0.78, 0.94)]))
        c.draw_polygon(PackedVector2Array([
            center + Vector2(irr_hx + 68, -128),
            center + Vector2(irr_hx + 88, -150),
            center + Vector2(irr_hx + 124, -128),
            center + Vector2(irr_hx + 106, -120),
            center + Vector2(irr_hx + 92, -132),
            center + Vector2(irr_hx + 80, -120)]),
            PackedColorArray([Color(0.97, 0.99, 1.0)]))
    # the ice road in perspective
    c.draw_polygon(PackedVector2Array([
        center + Vector2(-66, -104),
        center + Vector2(66, -104),
        center + Vector2(168, 152),
        center + Vector2(-168, 152)]),
        PackedColorArray([Color(0.66, 0.84, 0.97)]))
    c.draw_polygon(PackedVector2Array([
        center + Vector2(-48, -104),
        center + Vector2(48, -104),
        center + Vector2(128, 152),
        center + Vector2(-128, 152)]),
        PackedColorArray([Color(0.74, 0.89, 0.99)]))
    # polished tracks and hairline cracks
    for irr_track in 3:
        var irr_tx: float = -58.0 + float(irr_track) * 58.0
        c.draw_line(center + Vector2(irr_tx * 0.45, -100),
            center + Vector2(irr_tx * 1.7, 148),
            Color(0.88, 0.95, 1.0, 0.8), 13.0, true)
    for irr_crack in 4:
        var irr_cx: float = -90.0 + float(irr_crack) * 58.0
        var irr_cy: float = -52.0 + float(irr_crack % 2) * 66.0
        c.draw_line(center + Vector2(irr_cx, irr_cy),
            center + Vector2(irr_cx + 30, irr_cy + 20),
            Color(0.45, 0.68, 0.90, 0.8), 3.0, true)
        c.draw_line(center + Vector2(irr_cx + 30, irr_cy + 20),
            center + Vector2(irr_cx + 18, irr_cy + 44),
            Color(0.45, 0.68, 0.90, 0.8), 3.0, true)
    # black-ice patch on the left of the road
    rrect(c, Rect2(center + Vector2(-118, 34),
        Vector2(104, 74)), 26, Color(0.16, 0.34, 0.58, 0.85),
        Color(0.75, 0.90, 1.0, 0.9), 3)
    c.draw_line(center + Vector2(-96, 44),
        center + Vector2(-72, 98),
        Color(0.80, 0.92, 1.0, 0.7), 6.0, true)
    c.draw_line(center + Vector2(-62, 44),
        center + Vector2(-38, 98),
        Color(0.80, 0.92, 1.0, 0.7), 6.0, true)
    # snowbank bumps along both edges
    for irr_side in 2:
        for irr_bump in 5:
            var irr_bt: float = float(irr_bump) / 4.0
            var irr_bx: float = lerpf(80.0, 186.0, irr_bt) \
                * (1.0 if irr_side == 1 else -1.0)
            var irr_by: float = lerpf(-92.0, 138.0, irr_bt)
            c.draw_circle(center + Vector2(irr_bx, irr_by),
                lerpf(14.0, 30.0, irr_bt),
                Color(0.97, 0.99, 1.0))
    # pines on the snowfields
    for irr_pine in 4:
        var irr_px: float = -156.0 if irr_pine % 2 == 0 \
            else 156.0
        var irr_py: float = -58.0 \
            + float(irr_pine / 2) * 128.0
        var irr_ps: float = 0.75 + float(irr_pine / 2) * 0.4
        c.draw_line(center + Vector2(irr_px, irr_py + 22),
            center + Vector2(irr_px, irr_py),
            Color(0.36, 0.23, 0.13), 8.0 * irr_ps, true)
        for irr_tier in 3:
            var irr_ty: float = irr_py \
                - float(irr_tier) * 26.0 * irr_ps
            var irr_tw: float = (38.0
                - float(irr_tier) * 11.0) * irr_ps
            c.draw_polygon(PackedVector2Array([
                center + Vector2(irr_px - irr_tw, irr_ty),
                center + Vector2(irr_px + irr_tw, irr_ty),
                center + Vector2(irr_px,
                irr_ty - 44.0 * irr_ps)]),
                PackedColorArray([Color(0.13, 0.42, 0.30)
                    if irr_tier % 2 == 0
                    else Color(0.16, 0.50, 0.35)]))
    # the flag gate ahead, label on a backing pill
    var irr_gate_y: float = -78.0
    var irr_dash_x: float = -52.0
    while irr_dash_x < 34.0:
        c.draw_line(center + Vector2(irr_dash_x, irr_gate_y),
            center + Vector2(irr_dash_x + 24, irr_gate_y),
            Color(1.0, 0.72, 0.25, 0.95), 6.0, true)
        irr_dash_x += 38.0
    for irr_gside in 2:
        var irr_gx: float = -58.0 if irr_gside == 0 else 58.0
        c.draw_line(center + Vector2(irr_gx, irr_gate_y + 30),
            center + Vector2(irr_gx, irr_gate_y - 46),
            Color(0.85, 0.30, 0.22), 8.0, true)
        c.draw_circle(center + Vector2(irr_gx, irr_gate_y - 51),
            9.0, Color(1.0, 0.84, 0.30))
        var irr_gdir: float = 1.0 if irr_gside == 0 else -1.0
        var irr_wave: float = sin(time_alive * 7.0
            + float(irr_gside) * 2.0) * 5.0
        c.draw_polygon(PackedVector2Array([
            center + Vector2(irr_gx, irr_gate_y - 46),
            center + Vector2(irr_gx + irr_gdir * 42.0,
            irr_gate_y - 36 + irr_wave),
            center + Vector2(irr_gx, irr_gate_y - 24)]),
            PackedColorArray([accent()]))
    rrect(c, Rect2(center + Vector2(-48, irr_gate_y - 92),
        Vector2(96, 36)), 18, Color(0.07, 0.20, 0.38, 0.90),
        Color(1, 1, 1, 0.55), 2)
    dtext(c, "GATE", center + Vector2(0, irr_gate_y - 74),
        24, accent())
    # brake chevrons: the long stopping distance
    for irr_chev in 3:
        var irr_cy2: float = 6.0 - float(irr_chev) * 40.0
        var irr_cw: float = 40.0 - float(irr_chev) * 7.0
        c.draw_polygon(PackedVector2Array([
            center + Vector2(18.0 - irr_cw, irr_cy2),
            center + Vector2(18.0 + irr_cw, irr_cy2),
            center + Vector2(18, irr_cy2 - 28)]),
            PackedColorArray([Color(0.95, 0.35, 0.22, 0.55)]))
    # the truck, drifting, spray at its wheels
    var irr_truck: Vector2 = center + Vector2(18, 86)
    c.draw_polygon(PackedVector2Array([
        irr_truck + Vector2(-52, -66),
        irr_truck + Vector2(52, -66),
        irr_truck + Vector2(58, 66),
        irr_truck + Vector2(-58, 66)]),
        PackedColorArray([Color(0.35, 0.55, 0.80, 0.45)]))
    for irr_wx in [-1.0, 1.0]:
        for irr_wy in [-1.0, 1.0]:
            var irr_wp: Vector2 = irr_truck + Vector2(
                irr_wx * 48.0, irr_wy * 44.0)
            rrect(c, Rect2(irr_wp + Vector2(-12, -19),
                Vector2(24, 38)), 8, Color(0.12, 0.14, 0.22))
            c.draw_circle(irr_wp, 7.0,
                Color(0.62, 0.68, 0.78))
    rrect(c, Rect2(irr_truck + Vector2(-46, -6),
        Vector2(92, 68)), 10, Color(0.22, 0.48, 0.72))
    rrect(c, Rect2(irr_truck + Vector2(-40, 2),
        Vector2(80, 52)), 8, Color(0.96, 0.55, 0.20))
    for irr_strap in 3:
        var irr_sy: float = 12.0 + float(irr_strap) * 18.0
        c.draw_line(irr_truck + Vector2(-40, irr_sy),
            irr_truck + Vector2(40, irr_sy),
            Color(0.62, 0.34, 0.12), 6.0, true)
    rrect(c, Rect2(irr_truck + Vector2(-44, -64),
        Vector2(88, 60)), 12, accent())
    rrect(c, Rect2(irr_truck + Vector2(-34, -58),
        Vector2(68, 24)), 8, Color(0.62, 0.85, 0.98))
    c.draw_line(irr_truck + Vector2(-20, -52),
        irr_truck + Vector2(4, -40),
        Color(1, 1, 1, 0.85), 5.0, true)
    c.draw_circle(irr_truck + Vector2(0, -24), 9.0,
        Color(1.0, 0.84, 0.30))
    for irr_hx in [-1.0, 1.0]:
        var irr_hp: Vector2 = irr_truck + Vector2(
            irr_hx * 30.0, -66)
        c.draw_circle(irr_hp, 15.0,
            Color(1.0, 0.95, 0.70, 0.40))
        c.draw_circle(irr_hp, 8.0, Color(1.0, 0.97, 0.82))
        var irr_bp: Vector2 = irr_truck + Vector2(
            irr_hx * 34.0, 64)
        c.draw_circle(irr_bp, 15.0,
            Color(1.0, 0.25, 0.18, 0.45))
        c.draw_circle(irr_bp, 8.0, Color(1.0, 0.30, 0.22))
    for irr_spray in 6:
        var irr_sp: Vector2 = irr_truck + Vector2(
            -56.0 + float(irr_spray % 3) * 52.0,
            58.0 + float(irr_spray / 3) * 18.0)
        c.draw_circle(irr_sp, 7.0 - float(irr_spray % 3),
            Color(0.97, 0.99, 1.0, 0.9))
    rrect(c, irr_panel, 30, Color(0, 0, 0, 0),
        Color(0.45, 0.68, 0.90), 8)
