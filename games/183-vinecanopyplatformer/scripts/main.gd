# Vine Canopy Platformer — swing the jungle canopy to the nest.
# Twist: the vine is a real pendulum and its length is yours to
# control. Grab a hanging vine (button, tap, or fly close to its
# tip), pump with the arrows, climb up to shorten and spin faster
# or slide down to lengthen and swing wider — then CUT the vine
# mid-swing and the tangential speed, plus a launch bonus, throws
# you across the gap. Letting go gently is always an option;
# cutting at the top of the arc is how the long gaps are crossed.
extends "res://scripts/core.gd"

const GRAV := 1500.0
const RUN_MAX := 345.0
const L_MIN := 150.0
const L_MAX := 470.0
const PLAYER_R := 24.0
const MODE_GROUND := 0
const MODE_SWING := 1
const MODE_AIR := 2

var branches: Array = []  # {x, w, y, checkpoint, visited}
var vines: Array = []     # {ax, ay, len0, cut_t, phase}
var fruits: Array = []    # {x, y, taken, gold, phase}
var falling: Array = []   # cut vine pieces {x, y, vx, vy, ang, len}
var px: float = 170.0
var py: float = 480.0
var vx: float = 0.0
var vy: float = 0.0
var mode: int = MODE_GROUND
var ground_idx: int = 0
var anchor_idx: int = -1
var theta: float = 0.0
var omega: float = 0.0
var vine_len: float = 320.0
var swing_t: float = 0.0
var grab_cd: float = 0.0
var held_left: bool = false
var held_right: bool = false
var held_up: bool = false
var held_down: bool = false
var hearts: int = 3
var fruit_got: int = 0
var cuts: int = 0
var cam: float = 0.0
var world_w: float = 6200.0
var nest_x: float = 5800.0
var respawn_x: float = 170.0
var respawn_idx: int = 0
var game_t: float = 0.0
var finished: bool = false
var invuln_t: float = 0.0
var popup_side: int = 1
var popup_row: int = 0
var msg_cd: float = 0.0
var face: int = 1
var run_phase: float = 0.0
var squash_t: float = 0.0

func game_config() -> Dictionary:
    return {
        "title": "Vine Canopy Platformer",
        "subtitle": "Swing. Lengthen. Cut!",
        "howto": "Cross the jungle canopy branch by branch and reach the nest at the far end. Collect mangoes on the way.\n\nRun with the arrow buttons. When a vine hangs in reach the GRAB button lights up — tap it or tap the upper screen to grab on; flying close to a vine tip grabs it automatically. While swinging, the arrows pump the swing, the up and down buttons (or dragging up and down) shorten or lengthen the vine: short vines spin fast, long vines swing wide and low.\n\nTap CUT mid-swing to slice the vine and launch with your swing speed plus a bonus — cut while rising past the bottom of the arc to fly furthest. Tap GRAB again to let go gently instead. Falling to the jungle floor costs a heart; flagged branches are checkpoints. You have three hearts.",
        "hint": "Grab a vine. Cut to fly!",
        "motif": "vinecanopy", "has_levels": true,
        "bg_top": Color(0.043, 0.239, 0.180),
        "bg_bot": Color(0.498, 0.788, 0.420),
        "accent": Color(1.0, 0.773, 0.239),
        "accent2": Color(0.184, 0.831, 0.549),
        "ink": Color(1.0, 1.0, 1.0),
        "panel": Color(0.051, 0.227, 0.165, 0.94), }

func hash01(n: float) -> float:
    var v: float = sin(n * 12.9898) * 43758.5453
    return v - floor(v)

func left_rect() -> Rect2:
    return Rect2(22.0, H() - 128.0, 118.0, 104.0)

func right_rect() -> Rect2:
    return Rect2(156.0, H() - 128.0, 118.0, 104.0)

func grab_rect() -> Rect2:
    return Rect2(W() - 346.0, H() - 128.0, 154.0, 104.0)

func cut_rect() -> Rect2:
    return Rect2(W() - 176.0, H() - 128.0, 154.0, 104.0)

func up_rect() -> Rect2:
    return Rect2(W() - 150.0, H() - 352.0, 128.0, 104.0)

func down_rect() -> Rect2:
    return Rect2(W() - 150.0, H() - 236.0, 128.0, 104.0)

func next_popup_pos() -> Vector2:
    # alternate two centre rows, 62px apart, clear of the status
    # pill above and the controls below
    popup_row = 1 - popup_row
    popup_side = -popup_side
    var y: float = 214.0 + float(popup_row) * 62.0
    var x: float = clampf(W() * 0.5 + float(popup_side) * 120.0,
        190.0, W() - 190.0)
    return Vector2(x, y)

func branch_at(x: float) -> int:
    for i in branches.size():
        var b: Dictionary = branches[i]
        if x >= float(b["x"]) - 4.0 \
                and x <= float(b["x"]) + float(b["w"]) + 4.0:
            return i
    return -1

# ---------------------------------------------------------------- setup
func reset_game() -> void:
    branches.clear()
    vines.clear()
    fruits.clear()
    falling.clear()
    hearts = 3
    fruit_got = 0
    cuts = 0
    game_t = 0.0
    finished = false
    invuln_t = 0.0
    grab_cd = 0.0
    msg_cd = 0.0
    mode = MODE_GROUND
    anchor_idx = -1
    vx = 0.0
    vy = 0.0
    held_left = false
    held_right = false
    held_up = false
    held_down = false
    face = 1
    popup_row = 0
    popup_side = 1
    var lv: int = mini(level, 10)
    var n_branch: int = 9 + mini(lv, 5)
    var x: float = 0.0
    var y: float = 505.0
    for i in n_branch:
        var h1: float = hash01(float(lv * 131 + i * 17 + 3))
        var h2: float = hash01(float(lv * 57 + i * 29 + 11))
        var bw: float = 360.0 + h1 * 150.0 - float(lv) * 7.0
        if i == 0:
            bw = 620.0
        elif i == n_branch - 1:
            bw = 660.0
        bw = maxf(bw, 300.0)
        if i > 0:
            y = clampf(y + (h2 - 0.5) * 104.0, 452.0, 548.0)
        var is_cp: bool = i % 3 == 0
        branches.append({"x": x, "w": bw, "y": y,
            "checkpoint": is_cp, "visited": i == 0})
        # a mango over every other branch, low enough to grab
        # on the run, a golden one now and then
        if i % 2 == 0 and i < n_branch - 1:
            fruits.append({"x": x + bw * (0.35 + h1 * 0.3),
                "y": y - 64.0, "taken": false,
                "gold": i == 4, "phase": h2 * TAU})
        if i < n_branch - 1:
            var gap: float = 305.0 + h2 * 65.0 + float(lv) * 9.0
            if i == 0:
                gap = 325.0
            var ax: float = x + bw + gap * 0.5
            var ay: float = 178.0 - float(lv) * 3.0 + h1 * 26.0
            vines.append({"ax": ax, "ay": ay, "len0": 300.0,
                "cut_t": 0.0, "phase": h1 * TAU, "scored": false})
            # mangoes strung along the swing arc and the flight out
            fruits.append({"x": ax - gap * 0.30, "y": ay + 268.0,
                "taken": false, "gold": false, "phase": h2 * TAU})
            fruits.append({"x": ax + gap * 0.34, "y": ay + 238.0,
                "taken": false, "gold": i % 4 == 3,
                "phase": h1 * TAU})
            x += bw + gap
        else:
            x += bw
    world_w = x + 240.0
    var last: Dictionary = branches[branches.size() - 1]
    nest_x = float(last["x"]) + float(last["w"]) - 150.0
    ground_idx = 0
    respawn_idx = 0
    respawn_x = 170.0
    px = 170.0
    var first: Dictionary = branches[0]
    py = float(first["y"]) - PLAYER_R
    cam = 0.0

# ---------------------------------------------------------------- input
func press(pos: Vector2) -> void:
    if finished:
        return
    if cut_rect().has_point(pos):
        do_cut()
    elif grab_rect().has_point(pos):
        do_grab()
    elif up_rect().has_point(pos):
        held_up = true
    elif down_rect().has_point(pos):
        held_down = true
    elif left_rect().has_point(pos):
        held_left = true
    elif right_rect().has_point(pos):
        held_right = true
    elif pos.y < H() * 0.46:
        do_grab()
    elif pos.x < W() * 0.5:
        held_left = true
    else:
        held_right = true

func release(pos: Vector2) -> void:
    if up_rect().has_point(pos):
        held_up = false
    if down_rect().has_point(pos):
        held_down = false
    if left_rect().has_point(pos) \
            or (pos.y >= H() * 0.46 and pos.x < W() * 0.5
            and not grab_rect().has_point(pos)
            and not cut_rect().has_point(pos)):
        held_left = false
    if right_rect().has_point(pos) \
            or (pos.y >= H() * 0.46 and pos.x >= W() * 0.5
            and not grab_rect().has_point(pos)
            and not cut_rect().has_point(pos)
            and not up_rect().has_point(pos)
            and not down_rect().has_point(pos)):
        held_right = false

func drag(_pos: Vector2, rel: Vector2) -> void:
    if finished:
        return
    # dragging up or down slides along the vine
    if mode == MODE_SWING and absf(rel.y) > 0.5:
        set_length(vine_len + rel.y * 0.85)

func nearest_vine() -> int:
    var best: int = -1
    var best_score: float = 1.0e9
    for i in vines.size():
        var v: Dictionary = vines[i]
        if float(v["cut_t"]) > 0.0:
            continue
        var dx: float = float(v["ax"]) - px
        var dy: float = py - float(v["ay"])
        if dx < -150.0 or dx > 450.0 or dy < 125.0 or dy > 475.0:
            continue
        var d: float = Vector2(dx, dy).length()
        if d < 170.0 or d > 478.0:
            continue
        var sc: float = d + (90.0 if dx < 0.0 else 0.0)
        if sc < best_score:
            best_score = sc
            best = i
    return best

func vine_tip(v: Dictionary) -> Vector2:
    var sway: float = sin(game_t * 1.25 + float(v["phase"])) * 0.085
    var l0: float = float(v["len0"])
    return Vector2(float(v["ax"]) + sin(sway) * l0,
        float(v["ay"]) + cos(sway) * l0)

func attach(idx: int) -> void:
    var v: Dictionary = vines[idx]
    var ax: float = float(v["ax"])
    var ay: float = float(v["ay"])
    theta = atan2(px - ax, py - ay)
    vine_len = clampf(Vector2(px - ax, py - ay).length(),
        L_MIN, L_MAX)
    var tangent := Vector2(cos(theta), -sin(theta))
    var vel := Vector2(vx, vy)
    if mode == MODE_GROUND:
        vel = Vector2(vx, 0.0)
    omega = vel.dot(tangent) / vine_len
    if mode == MODE_GROUND and omega < 0.55:
        # push off the branch so the swing always gets going
        omega = 0.55
    omega = clampf(omega, -3.0, 3.0)
    anchor_idx = idx
    mode = MODE_SWING
    swing_t = 0.0
    px = ax + sin(theta) * vine_len
    py = ay + cos(theta) * vine_len
    burst(Vector2(px - cam, py - 26.0),
        Color(0.45, 0.90, 0.45), 12, 190.0)
    popup(next_popup_pos(), "GRABBED!", accent2())
    sfx("pop", 1.15)
    buzz(18)

func do_grab() -> void:
    if finished:
        return
    if mode == MODE_SWING:
        # let go gently: keep the tangential speed, no bonus
        var tangent := Vector2(cos(theta), -sin(theta))
        var vel: Vector2 = tangent * (omega * vine_len)
        vx = vel.x
        vy = vel.y
        mode = MODE_AIR
        anchor_idx = -1
        grab_cd = 0.55
        popup(next_popup_pos(), "LET GO", Color.WHITE)
        sfx("tap", 0.9)
        return
    if grab_cd > 0.0:
        return
    var idx: int = nearest_vine()
    if idx >= 0:
        attach(idx)
    elif mode == MODE_GROUND:
        # no vine in reach: no hop — the gaps are vine crossings,
        # and a running hop with air steering sailed over them
        if msg_cd <= 0.0:
            msg_cd = 0.9
            popup(next_popup_pos(), "NO VINE IN RANGE",
                Color(1.0, 0.85, 0.45))
            sfx("tap", 0.75)
    elif msg_cd <= 0.0:
        msg_cd = 0.9
        popup(next_popup_pos(), "NO VINE IN RANGE",
            Color(1.0, 0.85, 0.45))
        sfx("tap", 0.75)

func do_cut() -> void:
    if finished:
        return
    if mode != MODE_SWING or anchor_idx < 0 \
            or anchor_idx >= vines.size():
        if msg_cd <= 0.0:
            msg_cd = 0.9
            popup(next_popup_pos(), "GRAB A VINE FIRST",
                Color(1.0, 0.85, 0.45))
            sfx("tap", 0.75)
        return
    var v: Dictionary = vines[anchor_idx]
    var tangent := Vector2(cos(theta), -sin(theta))
    var speed: float = omega * vine_len
    # tangential velocity plus the cut launch bonus
    var launch: float = speed + 110.0 * signf(speed)
    if absf(speed) < 60.0:
        launch = speed
    vx = tangent.x * launch
    vy = tangent.y * launch
    falling.append({"x": px, "y": py, "vx": vx * 0.35,
        "vy": vy * 0.3, "ang": theta, "len": vine_len * 0.8})
    v["cut_t"] = 3.2
    # only the first cut of each vine scores/counts, so regrown
    # vines cannot be farmed for cut points and win bonus
    var first_cut: bool = not bool(v.get("scored", false))
    v["scored"] = true
    if first_cut:
        cuts += 1
    mode = MODE_AIR
    anchor_idx = -1
    grab_cd = 0.75
    popup(next_popup_pos(), "VINE CUT!", Color(1.0, 0.62, 0.35))
    if first_cut and speed > 170.0:
        var pts: int = mini(45, 10 + int(speed / 30.0))
        add_score(pts, next_popup_pos(), accent())
    burst(Vector2(px - cam, py - 20.0),
        Color(0.55, 0.95, 0.50), 18, 260.0)
    sfx("shoot", 1.35)
    sfx("pop", 1.6)
    buzz(28)

func set_length(nl: float) -> void:
    var clamped: float = clampf(nl, L_MIN, L_MAX)
    if absf(clamped - vine_len) < 0.01:
        return
    # climbing in spins you faster, sliding out slows the spin
    var ratio: float = vine_len / clamped
    omega = clampf(omega * pow(ratio, 1.2), -2.7, 2.7)
    vine_len = clamped

# ---------------------------------------------------------------- tick
func tick_game(delta: float) -> void:
    if finished:
        return
    game_t += delta
    invuln_t = maxf(0.0, invuln_t - delta)
    grab_cd = maxf(0.0, grab_cd - delta)
    msg_cd = maxf(0.0, msg_cd - delta)
    squash_t = maxf(0.0, squash_t - delta)
    for i in vines.size():
        var v: Dictionary = vines[i]
        if float(v["cut_t"]) > 0.0:
            v["cut_t"] = maxf(0.0, float(v["cut_t"]) - delta)
    var fi: int = falling.size() - 1
    while fi >= 0:
        var f: Dictionary = falling[fi]
        f["vy"] = float(f["vy"]) + GRAV * 0.8 * delta
        f["x"] = float(f["x"]) + float(f["vx"]) * delta
        f["y"] = float(f["y"]) + float(f["vy"]) * delta
        f["ang"] = float(f["ang"]) + delta * 2.4
        if float(f["y"]) > 760.0:
            falling.remove_at(fi)
        fi -= 1
    var steps: int = maxi(1, int(ceil(delta / (1.0 / 60.0))))
    var dt: float = delta / float(steps)
    for s in steps:
        step_physics(dt)
        if finished:
            return
    var target_cam: float = clampf(px - W() * 0.38, 0.0,
        maxf(0.0, world_w - W()))
    cam = lerpf(cam, target_cam, minf(1.0, delta * 5.0))
    check_fruits()
    check_nest()

func step_physics(dt: float) -> void:
    var dir: int = (1 if held_right else 0) - (1 if held_left else 0)
    if dir != 0:
        face = dir
    if mode == MODE_GROUND:
        if ground_idx < 0 or ground_idx >= branches.size():
            ground_idx = maxi(branch_at(px), 0)
        var b: Dictionary = branches[ground_idx]
        if dir != 0:
            vx = move_toward(vx, float(dir) * RUN_MAX, 2300.0 * dt)
        else:
            vx = move_toward(vx, 0.0, 2600.0 * dt)
        px += vx * dt
        run_phase += absf(vx) * dt * 0.045
        py = float(b["y"]) - PLAYER_R
        vy = 0.0
        if px < 46.0:
            px = 46.0
            vx = maxf(vx, 0.0)
        var under: int = branch_at(px)
        if under < 0:
            mode = MODE_AIR
            vy = 0.0
        elif under != ground_idx:
            ground_idx = under
            land_on(under, false)
    elif mode == MODE_SWING:
        swing_t += dt
        if held_up:
            set_length(vine_len - 208.0 * dt)
        if held_down:
            set_length(vine_len + 208.0 * dt)
        # honest pendulum: gravity torque plus the pump
        var alpha: float = -(GRAV / vine_len) * sin(theta)
        alpha += float(dir) * 400.0 / vine_len
        omega += alpha * dt
        omega *= exp(-0.055 * dt)
        omega = clampf(omega, -2.7, 2.7)
        theta += omega * dt
        if anchor_idx < 0 or anchor_idx >= vines.size():
            mode = MODE_AIR
            return
        var v: Dictionary = vines[anchor_idx]
        px = float(v["ax"]) + sin(theta) * vine_len
        py = float(v["ay"]) + cos(theta) * vine_len
        var tangent := Vector2(cos(theta), -sin(theta))
        vx = tangent.x * omega * vine_len
        vy = tangent.y * omega * vine_len
        if absf(vx) > 40.0:
            face = 1 if vx > 0.0 else -1
        # swing gently onto a branch when the arc meets it
        var under2: int = branch_at(px)
        if under2 >= 0 and swing_t > 0.25:
            var bb: Dictionary = branches[under2]
            var feet: float = py + PLAYER_R
            if feet >= float(bb["y"]) - 6.0 \
                    and feet <= float(bb["y"]) + 42.0 \
                    and vy > -60.0 and theta > 0.02:
                land_on(under2, true)
    else:
        # airborne: gravity, a little air steering, auto-grab
        var prev_feet: float = py + PLAYER_R
        vy = minf(vy + GRAV * dt, 1020.0)
        if dir != 0:
            vx = clampf(vx + float(dir) * 430.0 * dt,
                -780.0, 780.0)
        px += vx * dt
        py += vy * dt
        if absf(vx) > 40.0:
            face = 1 if vx > 0.0 else -1
        if px < 46.0:
            px = 46.0
            vx = maxf(vx, 0.0)
        if vy >= 0.0:
            var under3: int = branch_at(px)
            if under3 >= 0:
                var bb2: Dictionary = branches[under3]
                var top: float = float(bb2["y"])
                var feet2: float = py + PLAYER_R
                # land on the top, with a forgiving ledge catch
                if prev_feet <= top + 52.0 and feet2 >= top - 4.0 \
                        and feet2 <= top + 66.0:
                    land_on(under3, true)
                    return
        if grab_cd <= 0.0 and vy > -280.0:
            for i in vines.size():
                var v2: Dictionary = vines[i]
                if float(v2["cut_t"]) > 0.0:
                    continue
                var tip: Vector2 = vine_tip(v2)
                if Vector2(px, py).distance_to(tip) < 94.0 \
                        and px < float(v2["ax"]) + 70.0:
                    attach(i)
                    return
        if py > 692.0:
            fall_to_floor()

func land_on(idx: int, with_fx: bool) -> void:
    if idx < 0 or idx >= branches.size():
        return
    var b: Dictionary = branches[idx]
    var was_air: bool = mode != MODE_GROUND
    mode = MODE_GROUND
    ground_idx = idx
    anchor_idx = -1
    py = float(b["y"]) - PLAYER_R
    vy = 0.0
    vx = clampf(vx, -RUN_MAX, RUN_MAX)
    if with_fx and was_air:
        squash_t = 0.16
        burst(Vector2(px - cam, py + PLAYER_R),
            Color(0.55, 0.85, 0.45, 0.85), 10, 150.0)
        sfx("tap", 0.85)
    if bool(b["checkpoint"]) and not bool(b["visited"]):
        b["visited"] = true
        respawn_idx = idx
        respawn_x = float(b["x"]) + 90.0
        popup(next_popup_pos(), "CHECKPOINT", accent2())
        add_score(25, next_popup_pos(), accent2())
        sfx("success", 1.05)

func fall_to_floor() -> void:
    if finished or invuln_t > 0.0:
        return
    hearts -= 1
    do_shake(10.0)
    buzz(75)
    sfx("hit", 0.75)
    burst(Vector2(px - cam, 660.0), Color(0.35, 0.65, 0.35),
        22, 280.0)
    if hearts <= 0:
        finished = true
        game_over(false,
            "The canopy wins this time. Mangoes %d, cuts %d."
            % [fruit_got, cuts])
        return
    popup(next_popup_pos(),
        "DOWN TO THE FLOOR! %d hearts left" % hearts,
        Color(1.0, 0.62, 0.40))
    respawn_idx = clampi(respawn_idx, 0, branches.size() - 1)
    var b: Dictionary = branches[respawn_idx]
    px = respawn_x
    py = float(b["y"]) - PLAYER_R
    vx = 0.0
    vy = 0.0
    mode = MODE_GROUND
    ground_idx = respawn_idx
    anchor_idx = -1
    held_left = false
    held_right = false
    held_up = false
    held_down = false
    invuln_t = 1.2
    cam = clampf(px - W() * 0.38, 0.0, maxf(0.0, world_w - W()))

func check_fruits() -> void:
    for i in fruits.size():
        var f: Dictionary = fruits[i]
        if bool(f["taken"]):
            continue
        var p := Vector2(float(f["x"]),
            float(f["y"]) + sin(game_t * 2.6
            + float(f["phase"])) * 7.0)
        if Vector2(px, py).distance_to(p) < 60.0:
            f["taken"] = true
            fruit_got += 1
            var gold: bool = bool(f["gold"])
            if gold:
                popup(next_popup_pos(), "GOLDEN MANGO!",
                    Color(1.0, 0.84, 0.25))
            add_score(75 if gold else 25, next_popup_pos(),
                Color(1.0, 0.84, 0.25) if gold else accent())
            burst(Vector2(p.x - cam, p.y),
                Color(1.0, 0.72, 0.30), 15, 230.0)
            sfx("collect", 1.0 + float(fruit_got % 8) * 0.05)

func check_nest() -> void:
    if finished or mode != MODE_GROUND:
        return
    if px >= nest_x - 26.0:
        finished = true
        var bonus: int = 250 + hearts * 100 + fruit_got * 15 \
            + cuts * 10
        add_score(bonus, next_popup_pos(), Color(1.0, 0.84, 0.30))
        burst(Vector2(px - cam, py - 90.0), accent(), 34, 340.0)
        burst(Vector2(px - cam - 90.0, py - 140.0),
            accent2(), 22, 280.0)
        game_over(true,
            "Nest reached! Mangoes %d of %d, vine cuts %d."
            % [fruit_got, fruits.size(), cuts])

func hud_text() -> String:
    var hearts_s: String = ""
    for i in 3:
        hearts_s += ("♥" if i < hearts else "♡")
    return "%s  Mango %d" % [hearts_s, fruit_got]

# ---------------------------------------------------------------- drawing
func ellipse_pts(centre: Vector2, rx: float, ry: float) -> PackedVector2Array:
    var pts := PackedVector2Array()
    for i in 26:
        var a: float = float(i) / 26.0 * TAU
        pts.append(centre + Vector2(cos(a) * rx, sin(a) * ry))
    return pts

func draw_game(c: Control) -> void:
    draw_backdrop(c)
    for i in branches.size():
        draw_branch(c, i)
    draw_nest(c)
    for i in vines.size():
        draw_vine(c, i)
    for i in falling.size():
        var f: Dictionary = falling[i]
        var p := Vector2(float(f["x"]) - cam, float(f["y"]))
        var dirv := Vector2(sin(float(f["ang"])),
            cos(float(f["ang"])))
        c.draw_line(p, p - dirv * float(f["len"]) * 0.55,
            Color(0.30, 0.62, 0.30), 7.0, true)
        c.draw_circle(p - dirv * float(f["len"]) * 0.55, 9.0,
            Color(0.40, 0.78, 0.38))
    for i in fruits.size():
        var fr: Dictionary = fruits[i]
        if bool(fr["taken"]):
            continue
        var p2 := Vector2(float(fr["x"]) - cam,
            float(fr["y"]) + sin(game_t * 2.6
            + float(fr["phase"])) * 7.0)
        if p2.x > -60.0 and p2.x < W() + 60.0:
            draw_mango(c, p2, 1.0, bool(fr["gold"]))
    draw_monkey(c)
    draw_status(c)
    draw_controls(c)
    if nest_x - cam > W() - 40.0:
        var ap := Vector2(W() - 56.0, 196.0
            + sin(game_t * 5.0) * 7.0)
        c.draw_circle(ap, 34.0, Color(accent(), 0.35))
        c.draw_polygon(PackedVector2Array([ap + Vector2(-14, -30),
            ap + Vector2(-14, 30), ap + Vector2(20, 0)]),
            PackedColorArray([accent()]))

func draw_backdrop(c: Control) -> void:
    var w: float = W()
    var h: float = H()
    # sunbeams through the canopy
    for i in 4:
        var bx: float = fmod(float(i) * 420.0 - cam * 0.12, w + 420.0)
        if bx < 0.0:
            bx += w + 420.0
        bx -= 210.0
        c.draw_polygon(PackedVector2Array([
            Vector2(bx, 0), Vector2(bx + 90, 0),
            Vector2(bx + 300, h * 0.72), Vector2(bx + 150, h * 0.72)]),
            PackedColorArray([Color(1.0, 0.95, 0.70, 0.10)]))
    # distant canopy layers, two parallax depths
    for layer in 2:
        var par: float = 0.22 + float(layer) * 0.20
        var base_y: float = 600.0 + float(layer) * 44.0
        var col: Color = Color(0.10, 0.42, 0.26, 0.55) \
            if layer == 0 else Color(0.07, 0.34, 0.20, 0.75)
        for i in 9:
            var cx2: float = fmod(float(i) * 260.0
                + float(layer) * 130.0 - cam * par, w + 520.0)
            if cx2 < 0.0:
                cx2 += w + 520.0
            cx2 -= 260.0
            var r: float = 120.0 + hash01(float(i * 7 + layer * 31)) * 70.0
            c.draw_circle(Vector2(cx2, base_y), r, col)
            c.draw_circle(Vector2(cx2 + r * 0.55, base_y + 26.0),
                r * 0.72, col)
    # hanging leaf strands from the top
    for i in 12:
        var sx: float = fmod(float(i) * 190.0 - cam * 0.45,
            w + 380.0)
        if sx < 0.0:
            sx += w + 380.0
        sx -= 190.0
        var sl: float = 60.0 + hash01(float(i * 13 + 5)) * 90.0
        c.draw_line(Vector2(sx, 0), Vector2(sx + 8, sl),
            Color(0.12, 0.45, 0.25, 0.8), 5.0, true)
        for k in 3:
            var lp := Vector2(sx + 4.0 + float(k) * 3.0,
                sl * (0.45 + float(k) * 0.24))
            c.draw_polygon(ellipse_pts(lp, 17.0, 9.0),
                PackedColorArray([Color(0.16, 0.58, 0.30, 0.9)]))
    # jungle floor: falling here costs a heart
    rrect(c, Rect2(-10, 652, w + 20, h - 642), 18,
        Color(0.05, 0.26, 0.14))
    for i in 16:
        var fx: float = fmod(float(i) * 150.0 - cam * 0.85,
            w + 300.0)
        if fx < 0.0:
            fx += w + 300.0
        fx -= 150.0
        c.draw_circle(Vector2(fx, 660.0), 42.0,
            Color(0.08, 0.36, 0.18))
        c.draw_circle(Vector2(fx + 44.0, 668.0), 30.0,
            Color(0.10, 0.42, 0.20))

func draw_branch(c: Control, idx: int) -> void:
    var b: Dictionary = branches[idx]
    var x: float = float(b["x"]) - cam
    var bw: float = float(b["w"])
    var y: float = float(b["y"])
    if x + bw < -80.0 or x > W() + 80.0:
        return
    # trunk dropping away below the branch
    var trunk_x: float = x + bw * 0.5
    c.draw_polygon(PackedVector2Array([
        Vector2(trunk_x - 34, y + 16), Vector2(trunk_x + 34, y + 16),
        Vector2(trunk_x + 52, 700), Vector2(trunk_x - 52, 700)]),
        PackedColorArray([Color(0.36, 0.23, 0.13)]))
    # the branch itself, tapered underneath
    c.draw_polygon(PackedVector2Array([
        Vector2(x, y), Vector2(x + bw, y),
        Vector2(x + bw - 26, y + 34), Vector2(x + 26, y + 34)]),
        PackedColorArray([Color(0.45, 0.29, 0.16)]))
    rrect(c, Rect2(x - 4, y - 12, bw + 8, 26), 13,
        Color(0.55, 0.36, 0.20))
    rrect(c, Rect2(x - 4, y - 12, bw + 8, 11), 6,
        Color(0.30, 0.68, 0.32))
    # bark grooves
    for i in 5:
        var gx: float = x + bw * (0.14 + float(i) * 0.18)
        c.draw_line(Vector2(gx, y + 12), Vector2(gx + 26, y + 10),
            Color(0.34, 0.21, 0.12), 4.0, true)
    # leaf clusters at both ends
    for side in 2:
        var ex: float = x + 8.0 if side == 0 else x + bw - 8.0
        for k in 4:
            var lp := Vector2(ex + (float(k) - 1.5) * 24.0
                * (1.0 if side == 0 else -1.0),
                y - 26.0 - float(k % 2) * 16.0)
            c.draw_circle(lp, 25.0 - float(k) * 2.5,
                Color(0.16, 0.62, 0.30) if k % 2 == 0
                else Color(0.22, 0.72, 0.36))
    if bool(b["checkpoint"]):
        var fx2: float = x + 90.0
        c.draw_line(Vector2(fx2, y - 10), Vector2(fx2, y - 104),
            Color(0.40, 0.26, 0.14), 7.0, true)
        var wave: float = sin(game_t * 6.0 + float(idx)) * 5.0
        var flag_col: Color = accent2() if bool(b["visited"]) \
            else Color(0.95, 0.95, 0.92)
        c.draw_polygon(PackedVector2Array([
            Vector2(fx2, y - 104), Vector2(fx2 + 52, y - 92 + wave),
            Vector2(fx2, y - 78)]), PackedColorArray([flag_col]))

func draw_nest(c: Control) -> void:
    var last: Dictionary = branches[branches.size() - 1]
    var nx: float = nest_x - cam
    var ny: float = float(last["y"]) - 12.0
    if nx < -160.0 or nx > W() + 160.0:
        return
    c.draw_circle(Vector2(nx, ny - 66), 58.0,
        Color(accent(), 0.22 + 0.08 * sin(game_t * 4.0)))
    # twiggy nest bowl
    for i in 7:
        var a: float = PI * (0.08 + float(i) * 0.14)
        var p1 := Vector2(nx - cos(a) * 74.0, ny - sin(a) * 30.0)
        var p2 := Vector2(nx + cos(a) * 74.0,
            ny - sin(a) * 30.0 + 8.0)
        c.draw_line(p1, p2, Color(0.42, 0.28, 0.15), 8.0, true)
    c.draw_polygon(ellipse_pts(Vector2(nx, ny - 8), 78.0, 30.0),
        PackedColorArray([Color(0.52, 0.35, 0.19)]))
    c.draw_polygon(ellipse_pts(Vector2(nx, ny - 20), 62.0, 22.0),
        PackedColorArray([Color(0.38, 0.25, 0.13)]))
    # three eggs
    for i in 3:
        var ep := Vector2(nx + float(i - 1) * 34.0, ny - 34.0
            - (10.0 if i == 1 else 0.0))
        c.draw_polygon(ellipse_pts(ep, 19.0, 25.0),
            PackedColorArray([Color(0.96, 0.93, 0.84)]))
        c.draw_circle(ep + Vector2(-5, -7), 4.0,
            Color(0.75, 0.62, 0.45))
        c.draw_circle(ep + Vector2(6, 3), 3.5,
            Color(0.75, 0.62, 0.45))
    # backing pill label over the branch
    rrect(c, Rect2(nx - 62, ny - 128, 124, 42), 21,
        Color(0.05, 0.26, 0.15, 0.88), Color(1, 1, 1, 0.5), 2)
    dtext(c, "NEST", Vector2(nx, ny - 107), 30, accent())

func draw_vine(c: Control, idx: int) -> void:
    var v: Dictionary = vines[idx]
    var ax: float = float(v["ax"]) - cam
    var ay: float = float(v["ay"])
    if ax < -340.0 or ax > W() + 340.0:
        return
    # the great limb the vine hangs from
    c.draw_line(Vector2(ax - 210, ay - 58), Vector2(ax + 230, ay - 84),
        Color(0.36, 0.23, 0.13), 30.0, true)
    c.draw_line(Vector2(ax - 210, ay - 66), Vector2(ax + 230, ay - 92),
        Color(0.30, 0.62, 0.30), 10.0, true)
    for k in 6:
        var lp := Vector2(ax - 190.0 + float(k) * 76.0,
            ay - 92.0 - float(k % 2) * 22.0)
        c.draw_circle(lp, 34.0 - float(k % 3) * 5.0,
            Color(0.14, 0.56, 0.28) if k % 2 == 0
            else Color(0.20, 0.68, 0.34))
    var occupied: bool = mode == MODE_SWING and anchor_idx == idx
    var cut_t: float = float(v["cut_t"])
    var tip: Vector2
    if occupied:
        tip = Vector2(px - cam, py)
    elif cut_t > 0.0:
        # stub regrowing after a cut
        var grown: float = 1.0 - cut_t / 3.2
        tip = Vector2(ax, ay + 40.0 + grown * 90.0)
    else:
        tip = vine_tip(v) - Vector2(cam, 0.0)
    # segmented vine with a gentle curve and leaves
    var segs: int = 12
    var prev := Vector2(ax, ay)
    for i in range(1, segs + 1):
        var t: float = float(i) / float(segs)
        var p: Vector2 = Vector2(ax, ay).lerp(tip, t)
        if not occupied:
            p.x += sin(t * PI) * 14.0
        c.draw_line(prev, p, Color(0.24, 0.58, 0.28),
            9.0 - t * 3.0, true)
        if i % 3 == 0 and i < segs:
            var side: float = 1.0 if (i / 3) % 2 == 0 else -1.0
            c.draw_polygon(ellipse_pts(
                p + Vector2(side * 20.0, 2.0), 18.0, 9.0),
                PackedColorArray([Color(0.28, 0.74, 0.36)]))
        prev = p
    if not occupied and cut_t <= 0.0:
        # grab loop at the tip, pulsing when in reach
        var in_range: bool = nearest_vine() == idx \
            and mode != MODE_SWING
        var pulse: float = 1.0 + 0.16 * sin(game_t * 6.0)
        if in_range:
            c.draw_circle(tip, 40.0 * pulse,
                Color(accent(), 0.30))
        c.draw_arc(tip, 21.0, 0, TAU, 28,
            accent() if in_range else Color(0.55, 0.85, 0.45),
            7.0, true)
        c.draw_circle(tip, 8.0, Color(0.30, 0.66, 0.32))

func draw_mango(c: Control, p: Vector2, sc: float, gold: bool) -> void:
    var body: Color = Color(1.0, 0.84, 0.22) if gold \
        else Color(1.0, 0.58, 0.22)
    c.draw_circle(p, 30.0 * sc, Color(body, 0.25))
    c.draw_polygon(ellipse_pts(p, 21.0 * sc, 26.0 * sc),
        PackedColorArray([body]))
    c.draw_polygon(ellipse_pts(p + Vector2(-6, -7) * sc,
        10.0 * sc, 14.0 * sc),
        PackedColorArray([body.lightened(0.35)]))
    c.draw_line(p + Vector2(0, -24) * sc, p + Vector2(4, -34) * sc,
        Color(0.40, 0.26, 0.14), 5.0, true)
    c.draw_polygon(ellipse_pts(p + Vector2(16, -32) * sc,
        15.0 * sc, 7.0 * sc),
        PackedColorArray([Color(0.24, 0.72, 0.34)]))
    if gold:
        c.draw_polygon(star_points(p + Vector2(20, -18) * sc,
            11.0 * sc, 5.0 * sc),
            PackedColorArray([Color(1.0, 0.95, 0.60)]))

func draw_monkey(c: Control) -> void:
    var p := Vector2(px - cam, py)
    if invuln_t > 0.0 and int(game_t * 14.0) % 2 == 0:
        return
    var squash: float = 1.0 - squash_t * 1.1
    var fur := Color(0.48, 0.30, 0.17)
    var fur_dark := Color(0.36, 0.21, 0.12)
    var skin := Color(0.96, 0.78, 0.58)
    # tail curling behind
    var tail_base: Vector2 = p + Vector2(-float(face) * 20.0, 12.0)
    var prev: Vector2 = tail_base
    for i in range(1, 7):
        var t: float = float(i) / 6.0
        var tp: Vector2 = tail_base + Vector2(
            -float(face) * (26.0 * t + sin(t * PI) * 16.0),
            -34.0 * t + sin(game_t * 5.0 + t * 4.0) * 5.0)
        c.draw_line(prev, tp, fur_dark, 8.0 - t * 3.0, true)
        prev = tp
    # legs: running cycle on branches, tucked in the air
    if mode == MODE_GROUND and absf(vx) > 30.0:
        for side in 2:
            var ph: float = run_phase + float(side) * PI
            var foot: Vector2 = p + Vector2(
                sin(ph) * 22.0, 24.0 - maxf(0.0, cos(ph)) * 10.0)
            c.draw_line(p + Vector2(0, 12), foot, fur_dark, 11.0, true)
            c.draw_circle(foot, 8.0, skin)
    else:
        for side2 in 2:
            var foot2: Vector2 = p + Vector2(
                float(side2 * 2 - 1) * 13.0, 27.0)
            c.draw_line(p + Vector2(0, 12), foot2, fur_dark, 11.0, true)
            c.draw_circle(foot2, 8.0, skin)
    # body and belly
    c.draw_polygon(ellipse_pts(p + Vector2(0, 4),
        25.0, 27.0 * squash), PackedColorArray([fur]))
    c.draw_polygon(ellipse_pts(p + Vector2(float(face) * 4.0, 10),
        15.0, 17.0 * squash), PackedColorArray([skin]))
    # arms: one up the vine while swinging, pumping otherwise
    if mode == MODE_SWING and anchor_idx >= 0 \
            and anchor_idx < vines.size():
        var v: Dictionary = vines[anchor_idx]
        var anchor := Vector2(float(v["ax"]) - cam, float(v["ay"]))
        var hand: Vector2 = p.lerp(anchor, 0.30)
        c.draw_line(p + Vector2(0, -8), hand, fur_dark, 12.0, true)
        c.draw_circle(hand, 10.0, skin)
        var free_hand: Vector2 = p + Vector2(
            -float(face) * 30.0, 6.0 + sin(game_t * 7.0) * 6.0)
        c.draw_line(p + Vector2(0, -6), free_hand, fur_dark, 11.0, true)
        c.draw_circle(free_hand, 9.0, skin)
    else:
        for side3 in 2:
            var swing_ph: float = sin(run_phase
                + float(side3) * PI) * 16.0 \
                if mode == MODE_GROUND else -20.0
            var hand2: Vector2 = p + Vector2(
                float(side3 * 2 - 1) * 27.0, swing_ph)
            c.draw_line(p + Vector2(0, -8), hand2, fur_dark, 11.0, true)
            c.draw_circle(hand2, 9.0, skin)
    # head, ears, face
    var head: Vector2 = p + Vector2(float(face) * 5.0, -34.0)
    for side4 in 2:
        var ear: Vector2 = head + Vector2(
            float(side4 * 2 - 1) * 23.0, -2.0)
        c.draw_circle(ear, 11.0, fur)
        c.draw_circle(ear, 6.0, skin)
    c.draw_circle(head, 24.0, fur)
    c.draw_polygon(ellipse_pts(head + Vector2(float(face) * 4.0, 5),
        17.0, 15.0), PackedColorArray([skin]))
    c.draw_circle(head + Vector2(float(face) * 10.0, -4), 4.2,
        Color(0.16, 0.10, 0.07))
    c.draw_circle(head + Vector2(float(face) * 1.0, -4), 4.2,
        Color(0.16, 0.10, 0.07))
    c.draw_arc(head + Vector2(float(face) * 6.0, 6),
        8.0, 0.15 * PI, 0.85 * PI, 12,
        Color(0.45, 0.26, 0.16), 3.5, true)
    # leaf cap
    c.draw_polygon(ellipse_pts(head + Vector2(-3, -21), 19.0, 9.0),
        PackedColorArray([Color(0.24, 0.72, 0.34)]))
    c.draw_line(head + Vector2(-3, -24), head + Vector2(8, -36),
        Color(0.20, 0.60, 0.28), 4.0, true)

func draw_status(c: Control) -> void:
    var pill := Rect2(W() * 0.5 - 290.0, 94.0, 580.0, 60.0)
    rrect(c, pill, 30, Color(0.05, 0.26, 0.15, 0.88),
        Color(1, 1, 1, 0.55), 2)
    var text: String = "Run to a vine, then GRAB"
    var col: Color = Color.WHITE
    if mode == MODE_SWING:
        text = "SWING! Arrows pump, CUT to fly"
        col = Color(1.0, 0.90, 0.55)
    elif mode == MODE_AIR:
        text = "Flying! Grab the next vine"
        col = Color(0.75, 0.98, 0.85)
    elif nearest_vine() >= 0:
        text = "VINE IN RANGE — GRAB!"
        col = accent()
    dtext(c, text, Vector2(W() * 0.5, 124.0), 30, col)
    if mode == MODE_SWING:
        # vine length meter under the pill
        var bar := Rect2(W() * 0.5 - 170.0, 162.0, 340.0, 26.0)
        rrect(c, bar, 13, Color(0.05, 0.26, 0.15, 0.80),
            Color(1, 1, 1, 0.45), 2)
        var frac: float = (vine_len - L_MIN) / (L_MAX - L_MIN)
        rrect(c, Rect2(bar.position,
            Vector2(maxf(26.0, bar.size.x * frac), bar.size.y)),
            13, accent2())
        rrect(c, Rect2(W() * 0.5 - 76.0, 162.0, 152.0, 26.0), 13,
            Color(0.03, 0.14, 0.09, 0.82))
        dtext(c, "VINE %d" % int(vine_len),
            Vector2(W() * 0.5, 175.0), 26, Color.WHITE)

func draw_controls(c: Control) -> void:
    var lr: Rect2 = left_rect()
    var rr: Rect2 = right_rect()
    var gr: Rect2 = grab_rect()
    var cr: Rect2 = cut_rect()
    var ur: Rect2 = up_rect()
    var dr: Rect2 = down_rect()
    var grab_ready: bool = mode == MODE_SWING \
        or nearest_vine() >= 0
    rrect(c, lr, 24, Color(0.62, 0.42, 0.08) if held_left
        else panel_col(), Color(1, 1, 1, 0.65), 3)
    rrect(c, rr, 24, Color(0.62, 0.42, 0.08) if held_right
        else panel_col(), Color(1, 1, 1, 0.65), 3)
    rrect(c, gr, 24, accent2().darkened(0.38) if grab_ready
        else panel_col(), Color(1, 1, 1, 0.75), 3)
    rrect(c, cr, 24, Color(0.74, 0.24, 0.16) if mode == MODE_SWING
        else panel_col(), Color(1, 1, 1, 0.75), 3)
    rrect(c, ur, 24, Color(0.62, 0.42, 0.08) if held_up
        else panel_col(), Color(1, 1, 1, 0.65), 3)
    rrect(c, dr, 24, Color(0.62, 0.42, 0.08) if held_down
        else panel_col(), Color(1, 1, 1, 0.65), 3)
    dtext(c, "◀", lr.get_center(), 52, Color.WHITE)
    dtext(c, "▶", rr.get_center(), 52, Color.WHITE)
    dtext(c, "LET GO" if mode == MODE_SWING else "GRAB",
        gr.get_center(), 36, Color.WHITE)
    dtext(c, "CUT", cr.get_center(), 40, Color.WHITE)
    dtext(c, "▲", ur.get_center() + Vector2(0, -16), 40,
        Color.WHITE)
    dtext(c, "SHORT", ur.get_center() + Vector2(0, 30), 26,
        Color.WHITE)
    dtext(c, "▼", dr.get_center() + Vector2(0, -16), 40,
        Color.WHITE)
    dtext(c, "LONG", dr.get_center() + Vector2(0, 30), 26,
        Color.WHITE)

# ---------------------------------------------------------------- bot
# Plays the swing loop for real: runs the branch, grabs the vine
# near the edge, lengthens or shortens toward a strong arc while
# pumping, then cuts while rising past the bottom so the launch
# carries onto the next branch. The canopy is long enough that
# it is still mid-crossing, mangoes banked, at the last shot.
func selftest_step(_i: int) -> void:
    if finished or branches.is_empty():
        return
    held_left = false
    held_right = false
    held_up = false
    held_down = false
    if mode == MODE_SWING:
        held_right = omega < 2.3
        if swing_t < 0.42 and vine_len < 335.0:
            held_down = true
        elif vine_len > 312.0:
            held_up = true
        if (theta > 0.50 and omega > 0.55) \
                or (swing_t > 2.8 and theta > 0.18 and omega > 0.3):
            do_cut()
            held_right = true
    elif mode == MODE_GROUND:
        held_right = true
        if ground_idx >= 0 and ground_idx < branches.size():
            var b: Dictionary = branches[ground_idx]
            var edge: float = float(b["x"]) + float(b["w"])
            if edge - px < 185.0 and ground_idx < branches.size() - 1:
                var idx: int = nearest_vine()
                if idx >= 0:
                    var v: Dictionary = vines[idx]
                    if float(v["ax"]) - px < 345.0:
                        do_grab()
                elif edge - px < 64.0:
                    do_grab()
    else:
        held_right = true
        if grab_cd <= 0.0 and vy > -120.0:
            var idx2: int = nearest_vine()
            if idx2 >= 0:
                var v2: Dictionary = vines[idx2]
                var dx: float = float(v2["ax"]) - px
                if dx > -70.0 and dx < 370.0:
                    do_grab()

# Menu motif (extracted verbatim from core draw_menu_art, "vinecanopy" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
    center.y += 30
    # jungle canopy panel: the monkey mid-swing on a
    # vine, mangoes on the arc, the nest waiting on
    # the far branch
    var vcp_panel := Rect2(center + Vector2(-196, -152),
        Vector2(392, 304))
    rrect(c, vcp_panel, 30, Color(0.05, 0.26, 0.17))
    # sunbeams slanting through the leaves
    for vcp_beam in 3:
        var vcp_bx: float = -170.0 + float(vcp_beam) * 130.0
        c.draw_polygon(PackedVector2Array([
            center + Vector2(vcp_bx, -152),
            center + Vector2(vcp_bx + 44, -152),
            center + Vector2(vcp_bx + 130, 90),
            center + Vector2(vcp_bx + 60, 90)]),
            PackedColorArray([Color(1.0, 0.95, 0.70, 0.13)]))
    # distant canopy mounds along the bottom
    for vcp_mound in 5:
        var vcp_mx: float = -190.0 + float(vcp_mound) * 96.0
        c.draw_circle(center + Vector2(vcp_mx, 140),
            48.0 - float(vcp_mound % 2) * 9.0,
            Color(0.08, 0.36, 0.20))
    # the great limb across the top
    c.draw_line(center + Vector2(-200, -108),
        center + Vector2(200, -132),
        Color(0.36, 0.23, 0.13), 30.0, true)
    c.draw_line(center + Vector2(-200, -117),
        center + Vector2(200, -141),
        Color(0.30, 0.62, 0.30), 10.0, true)
    for vcp_leaf in 7:
        var vcp_lp: Vector2 = center + Vector2(
            -182.0 + float(vcp_leaf) * 60.0,
            -124.0 - float(vcp_leaf % 2) * 14.0)
        c.draw_circle(vcp_lp, 27.0 - float(vcp_leaf % 3) * 4.0,
            Color(0.14, 0.56, 0.28) if vcp_leaf % 2 == 0
            else Color(0.20, 0.68, 0.34))
    # a spare vine hanging at the right, grab loop ready
    var vcp_tip2: Vector2 = center + Vector2(148, 6)
    var vcp_prev2: Vector2 = center + Vector2(140, -124)
    for vcp_seg2 in range(1, 9):
        var vcp_t2: float = float(vcp_seg2) / 8.0
        var vcp_p2: Vector2 = (center + Vector2(140, -124)) \
            .lerp(vcp_tip2, vcp_t2)
        vcp_p2.x += sin(vcp_t2 * PI) * 12.0
        c.draw_line(vcp_prev2, vcp_p2,
            Color(0.24, 0.58, 0.28), 8.0 - vcp_t2 * 3.0, true)
        vcp_prev2 = vcp_p2
    c.draw_arc(vcp_tip2, 19.0, 0, TAU, 26, accent(), 7.0, true)
    # dashed flight arc from the swing to the nest
    for vcp_dash in 6:
        var vcp_dt: float = float(vcp_dash) / 6.0
        var vcp_dp: Vector2 = center + Vector2(
            -6.0 + vcp_dt * 150.0,
            26.0 - sin(vcp_dt * PI) * 62.0)
        c.draw_circle(vcp_dp, 5.0,
            Color(1.0, 0.90, 0.50, 0.85))
    # the far branch with the nest and its eggs
    rrect(c, Rect2(center + Vector2(58, 104),
        Vector2(150, 24)), 12, Color(0.55, 0.36, 0.20))
    rrect(c, Rect2(center + Vector2(58, 104),
        Vector2(150, 10)), 5, Color(0.30, 0.68, 0.32))
    var vcp_nest: Vector2 = center + Vector2(140, 100)
    c.draw_circle(vcp_nest + Vector2(0, -34), 44.0,
        Color(accent(), 0.20))
    for vcp_twig in 5:
        var vcp_ta: float = PI * (0.12 + float(vcp_twig) * 0.19)
        c.draw_line(vcp_nest + Vector2(-cos(vcp_ta) * 52.0,
            -sin(vcp_ta) * 20.0),
            vcp_nest + Vector2(cos(vcp_ta) * 52.0,
            -sin(vcp_ta) * 20.0 + 6.0),
            Color(0.42, 0.28, 0.15), 7.0, true)
    var vcp_bowl := PackedVector2Array()
    for vcp_bw in 22:
        var vcp_bwa: float = float(vcp_bw) / 22.0 * TAU
        vcp_bowl.append(vcp_nest + Vector2(
            cos(vcp_bwa) * 54.0, -8.0 + sin(vcp_bwa) * 22.0))
    c.draw_polygon(vcp_bowl,
        PackedColorArray([Color(0.52, 0.35, 0.19)]))
    for vcp_egg in 3:
        var vcp_ep: Vector2 = vcp_nest + Vector2(
            float(vcp_egg - 1) * 26.0,
            -24.0 - (8.0 if vcp_egg == 1 else 0.0))
        var vcp_ell := PackedVector2Array()
        for vcp_e in 22:
            var vcp_ea: float = float(vcp_e) / 22.0 * TAU
            vcp_ell.append(vcp_ep + Vector2(
                cos(vcp_ea) * 15.0, sin(vcp_ea) * 20.0))
        c.draw_polygon(vcp_ell,
            PackedColorArray([Color(0.96, 0.93, 0.84)]))
    # mangoes strung along the swing arc
    for vcp_fruit in 3:
        var vcp_fp: Vector2 = center + Vector2(
            -150.0 + float(vcp_fruit) * 66.0,
            66.0 - float(vcp_fruit) * 26.0)
        c.draw_circle(vcp_fp, 24.0,
            Color(1.0, 0.58, 0.22, 0.25))
        var vcp_fell := PackedVector2Array()
        for vcp_fe in 22:
            var vcp_fa: float = float(vcp_fe) / 22.0 * TAU
            vcp_fell.append(vcp_fp + Vector2(
                cos(vcp_fa) * 17.0, sin(vcp_fa) * 21.0))
        c.draw_polygon(vcp_fell,
            PackedColorArray([Color(1.0, 0.58, 0.22)]))
        c.draw_circle(vcp_fp + Vector2(-5, -6), 7.0,
            Color(1.0, 0.78, 0.42))
        c.draw_circle(vcp_fp + Vector2(13, -20), 8.0,
            Color(0.24, 0.72, 0.34))
    # the monkey mid-swing, vine length in its hand
    var vcp_anchor: Vector2 = center + Vector2(-64, -122)
    var vcp_ang: float = sin(time_alive * 1.7) * 0.42
    var vcp_monkey: Vector2 = vcp_anchor + Vector2(
        sin(vcp_ang), cos(vcp_ang)) * 196.0
    var vcp_prev: Vector2 = vcp_anchor
    for vcp_seg in range(1, 11):
        var vcp_t: float = float(vcp_seg) / 10.0
        var vcp_p: Vector2 = vcp_anchor.lerp(vcp_monkey, vcp_t)
        c.draw_line(vcp_prev, vcp_p,
            Color(0.24, 0.58, 0.28), 9.0 - vcp_t * 3.0, true)
        if vcp_seg % 3 == 0 and vcp_seg < 10:
            var vcp_side: float = 1.0 \
                if (vcp_seg / 3) % 2 == 0 else -1.0
            c.draw_circle(vcp_p + Vector2(vcp_side * 18.0, 2),
                11.0, Color(0.28, 0.74, 0.36))
        vcp_prev = vcp_p
    # tail, legs, body, head
    var vcp_tail_prev: Vector2 = vcp_monkey + Vector2(-18, 12)
    for vcp_tail in range(1, 6):
        var vcp_tt: float = float(vcp_tail) / 5.0
        var vcp_tp: Vector2 = vcp_monkey + Vector2(
            -18.0 - 34.0 * vcp_tt, 12.0 - 40.0 * vcp_tt)
        c.draw_line(vcp_tail_prev, vcp_tp,
            Color(0.36, 0.21, 0.12), 8.0 - vcp_tt * 3.0, true)
        vcp_tail_prev = vcp_tp
    for vcp_leg in 2:
        var vcp_foot: Vector2 = vcp_monkey + Vector2(
            float(vcp_leg * 2 - 1) * 14.0, 34.0)
        c.draw_line(vcp_monkey + Vector2(0, 14), vcp_foot,
            Color(0.36, 0.21, 0.12), 12.0, true)
        c.draw_circle(vcp_foot, 9.0, Color(0.96, 0.78, 0.58))
    var vcp_body := PackedVector2Array()
    for vcp_be in 26:
        var vcp_ba: float = float(vcp_be) / 26.0 * TAU
        vcp_body.append(vcp_monkey + Vector2(
            cos(vcp_ba) * 27.0, 6.0 + sin(vcp_ba) * 29.0))
    c.draw_polygon(vcp_body,
        PackedColorArray([Color(0.48, 0.30, 0.17)]))
    c.draw_circle(vcp_monkey + Vector2(5, 13), 16.0,
        Color(0.96, 0.78, 0.58))
    var vcp_hand: Vector2 = vcp_monkey.lerp(vcp_anchor, 0.34)
    c.draw_line(vcp_monkey + Vector2(0, -8), vcp_hand,
        Color(0.36, 0.21, 0.12), 13.0, true)
    c.draw_circle(vcp_hand, 11.0, Color(0.96, 0.78, 0.58))
    c.draw_line(vcp_monkey + Vector2(0, -6),
        vcp_monkey + Vector2(34, 14),
        Color(0.36, 0.21, 0.12), 12.0, true)
    c.draw_circle(vcp_monkey + Vector2(34, 14), 10.0,
        Color(0.96, 0.78, 0.58))
    var vcp_head: Vector2 = vcp_monkey + Vector2(6, -36)
    for vcp_ear in 2:
        var vcp_earp: Vector2 = vcp_head + Vector2(
            float(vcp_ear * 2 - 1) * 25.0, -2)
        c.draw_circle(vcp_earp, 12.0, Color(0.48, 0.30, 0.17))
        c.draw_circle(vcp_earp, 7.0, Color(0.96, 0.78, 0.58))
    c.draw_circle(vcp_head, 26.0, Color(0.48, 0.30, 0.17))
    c.draw_circle(vcp_head + Vector2(5, 6), 17.0,
        Color(0.96, 0.78, 0.58))
    c.draw_circle(vcp_head + Vector2(11, -4), 4.5,
        Color(0.16, 0.10, 0.07))
    c.draw_circle(vcp_head + Vector2(1, -4), 4.5,
        Color(0.16, 0.10, 0.07))
    c.draw_arc(vcp_head + Vector2(7, 7), 8.0,
        0.15 * PI, 0.85 * PI, 12, Color(0.45, 0.26, 0.16), 3.5, true)
    c.draw_circle(vcp_head + Vector2(-3, -23), 13.0,
        Color(0.24, 0.72, 0.34))
    rrect(c, vcp_panel, 30, Color(0, 0, 0, 0),
        Color(0.10, 0.42, 0.26), 8)
