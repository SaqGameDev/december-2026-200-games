# Snowball Slope Platformer — roll the slope, manage your size.
# Twist: the snowball itself is the mechanic. Rolling on snow
# packs on more snow and the ball grows; bare rocky patches
# scrape it smaller, and a SHED tap throws off a chunk on the
# spot. Low rock arches only let a small ball squeeze under,
# while ice walls only smash for a big ball travelling fast —
# so every slope is a size puzzle: grow for the wall, shrink
# for the arch, and never arrive the wrong shape.
extends "res://scripts/core.gd"

const GRAV := 1850.0
const R_MIN := 16.0
const R_MAX := 52.0
const SMASH_SPEED := 235.0

# Hand-built slopes. segs are [width, dy, kind] laid end to end:
# 0 snow (grow), 1 bare rock (shrink), 2 ice (fast, no growth),
# 3 checkpoint snow, 4 finish snow, 9 gap. gates are
# [seg, offset, type, value]: type 0 = low arch, value is the
# clearance height (ball diameter must be under it); type 1 =
# ice wall, value is the radius needed to smash it at speed.
# Every wall has a long snow run-up before it and every arch a
# rock patch or shed room before it, so each gate is always
# satisfiable. flakes are [seg, offset, height above ground].
const LEVELS: Array = [
    { # 1 — learn both gates: grow for the wall, shrink for the arch
        "segs": [[750, 45, 0], [850, 15, 0], [520, -10, 1],
            [650, 10, 0], [280, 35, 9], [700, -15, 3],
            [950, -25, 0], [650, 15, 4]],
        "gates": [[1, 700, 1, 38], [3, 420, 0, 72], [6, 800, 1, 40]],
        "flakes": [[0, 420, 90], [1, 300, 90], [2, 260, 80],
            [3, 200, 90], [4, 140, 110], [5, 380, 90],
            [6, 420, 90], [7, 200, 90]],
    },
    { # 2 — ice keeps your size and your speed
        "segs": [[800, 40, 0], [700, 10, 2], [450, -20, 1],
            [600, 0, 0], [240, 30, 9], [650, -10, 3],
            [800, 20, 0], [500, -30, 1], [700, 10, 0], [600, 0, 4]],
        "gates": [[1, 600, 1, 40], [3, 380, 0, 68], [7, 380, 0, 66],
            [8, 580, 1, 42]],
        "flakes": [[0, 450, 90], [1, 320, 80], [2, 220, 80],
            [3, 180, 90], [4, 120, 110], [5, 360, 90],
            [6, 420, 90], [7, 180, 80], [8, 300, 90]],
    },
    { # 3 — smash, then squeeze, back to back
        "segs": [[900, 35, 0], [380, 0, 1], [550, 15, 0],
            [300, 40, 9], [650, -20, 3], [850, -10, 0],
            [650, 25, 2], [480, -15, 1], [600, 0, 0], [650, 10, 4]],
        "gates": [[0, 780, 1, 38], [2, 400, 0, 64], [6, 520, 1, 42],
            [8, 420, 0, 66]],
        "flakes": [[0, 420, 90], [1, 190, 80], [2, 200, 90],
            [3, 150, 110], [4, 360, 90], [5, 450, 90],
            [6, 260, 80], [7, 220, 80], [8, 220, 90]],
    },
    { # 4 — uphill wall, arch over ice (shed, you cannot shrink)
        "segs": [[700, 30, 0], [600, -40, 0], [520, 20, 1],
            [420, 0, 2], [320, 45, 9], [650, -25, 3],
            [900, 15, 0], [420, -10, 1], [580, 20, 0], [700, 0, 4]],
        "gates": [[1, 480, 1, 40], [3, 300, 0, 68], [6, 760, 1, 43],
            [8, 400, 0, 64]],
        "flakes": [[0, 400, 90], [1, 240, 90], [2, 260, 80],
            [3, 160, 80], [4, 160, 115], [5, 360, 90],
            [6, 450, 90], [7, 200, 80], [8, 220, 90]],
    },
    { # 5 — bigger walls, tighter arches
        "segs": [[850, 50, 0], [750, 0, 2], [600, -25, 1],
            [260, 30, 9], [600, 10, 0], [650, -15, 3],
            [800, 20, 0], [550, -35, 0], [500, 15, 1],
            [620, 0, 0], [650, 10, 4]],
        "gates": [[1, 620, 1, 42], [2, 480, 0, 66], [7, 430, 1, 44],
            [9, 450, 0, 62]],
        "flakes": [[0, 460, 90], [1, 340, 80], [2, 240, 80],
            [3, 130, 110], [4, 330, 90], [5, 360, 90],
            [6, 420, 90], [7, 220, 90], [8, 240, 80], [9, 240, 90]],
    },
    { # 6 — an arch first: do not over-grow on the opening snow
        "segs": [[750, 35, 0], [800, 15, 0], [400, -20, 1],
            [500, 10, 2], [340, 40, 9], [650, -20, 3],
            [900, -15, 0], [450, 10, 1], [600, 15, 0], [680, 0, 4]],
        "gates": [[0, 600, 0, 70], [1, 680, 1, 40], [3, 380, 0, 64],
            [6, 780, 1, 44], [8, 430, 0, 62]],
        "flakes": [[0, 320, 90], [1, 400, 90], [2, 200, 80],
            [3, 200, 80], [4, 170, 115], [5, 360, 90],
            [6, 450, 90], [7, 220, 80], [8, 240, 90]],
    },
    { # 7 — the long slope: three walls, two squeezes
        "segs": [[900, 45, 0], [650, -10, 2], [380, -15, 1],
            [520, 20, 0], [300, 35, 9], [620, -10, 0],
            [650, -20, 3], [850, 25, 0], [520, -20, 1],
            [800, 0, 0], [720, 10, 4]],
        "gates": [[1, 540, 1, 43], [3, 400, 0, 62], [7, 720, 1, 45],
            [8, 400, 0, 64], [9, 680, 1, 42]],
        "flakes": [[0, 480, 90], [1, 300, 80], [2, 190, 80],
            [3, 200, 90], [4, 150, 110], [5, 340, 90],
            [6, 360, 90], [7, 440, 90], [8, 200, 80], [9, 400, 90]],
    },
    { # 8 — the great slope: everything, at full size
        "segs": [[800, 40, 0], [420, 0, 1], [560, 15, 2],
            [320, 40, 9], [700, -25, 3], [900, -10, 0],
            [600, 30, 2], [460, -15, 1], [620, 10, 0],
            [850, -5, 0], [700, 15, 4]],
        "gates": [[0, 680, 1, 40], [2, 440, 0, 62], [6, 480, 1, 45],
            [8, 460, 0, 60], [9, 730, 1, 44]],
        "flakes": [[0, 400, 90], [1, 210, 80], [2, 240, 80],
            [3, 160, 115], [4, 380, 90], [5, 470, 90],
            [6, 260, 80], [7, 220, 80], [8, 240, 90], [9, 420, 90]],
    },
]

var segs: Array = []    # {x, w, y0, y1, kind, taken}
var gates: Array = []   # {x, gy, type, val, broken, warned}
var flakes: Array = []  # {x, y, taken, phase}
var px: float = 180.0
var py: float = 416.0
var vx: float = 0.0
var vy: float = 0.0
var ball_r: float = 24.0
var grounded: bool = true
var ground_seg: int = 0
var roll_left: bool = false
var roll_right: bool = false
var jump_held: bool = false
var coyote: float = 0.0
var jump_buffer: float = 0.0
var shed_cd: float = 0.0
var rot: float = 0.0
var hearts: int = 3
var flakes_got: int = 0
var walls_smashed: int = 0
var cam: float = 0.0
var world_w: float = 5400.0
var finish_x: float = 5000.0
var respawn_x: float = 180.0
var game_t: float = 0.0
var finished: bool = false
var invuln_t: float = 0.0
var popup_side: int = 1
var gate_msg_cd: float = 0.0
var spray_t: float = 0.0
var bot_back: bool = false

func game_config() -> Dictionary:
    return {
        "title": "Snowball Slope Platformer",
        "subtitle": "Grow big. Shed small.",
        "howto": "Roll your snowball down each slope to the finish flag.\n\nHold the arrow buttons to roll, tap JUMP to hop gaps. Rolling on snow packs on more snow and you grow; bare rocky patches scrape you smaller, and ice is fast but adds nothing. Tap SHED to throw off a chunk and shrink on the spot.\n\nSize is the puzzle: low rock arches only let a small ball squeeze under, and ice walls only smash for a big ball travelling fast. Grow on the snow before a wall, shrink on the rock (or shed) before an arch, and never arrive the wrong shape. Catch snowflakes for points. Falling in a gap costs a heart; you have three, and striped flags are checkpoints.",
        "hint": "Grow on snow. Shed for gaps!",
        "motif": "snowballslope", "has_levels": true,
        "bg_top": Color(0.204, 0.435, 0.761),
        "bg_bot": Color(0.663, 0.847, 0.949),
        "accent": Color(0.949, 0.416, 0.188),
        "accent2": Color(0.106, 0.639, 0.710),
        "ink": Color(0.055, 0.188, 0.322),
        "panel": Color(0.078, 0.263, 0.431, 0.94), }

func hash01(n: float) -> float:
    var v: float = sin(n * 12.9898) * 43758.5453
    return v - floor(v)

func left_rect() -> Rect2:
    return Rect2(22.0, H() - 128.0, 118.0, 104.0)

func right_rect() -> Rect2:
    return Rect2(156.0, H() - 128.0, 118.0, 104.0)

func shed_rect() -> Rect2:
    return Rect2(W() - 330.0, H() - 128.0, 140.0, 104.0)

func jump_rect() -> Rect2:
    return Rect2(W() - 176.0, H() - 140.0, 154.0, 116.0)

func slope_index() -> int:
    return (level - 1) % LEVELS.size()

func seg_top_at(sg: Dictionary, x: float) -> float:
    var t: float = clampf((x - float(sg["x"])) / float(sg["w"]), 0.0, 1.0)
    return lerpf(float(sg["y0"]), float(sg["y1"]), t)

func ground_at(x: float) -> int:
    for i in segs.size():
        var sg: Dictionary = segs[i]
        if int(sg["kind"]) == 9:
            continue
        if x >= float(sg["x"]) and x < float(sg["x"]) + float(sg["w"]):
            return i
    return -1

# ---------------------------------------------------------------- setup
func reset_game() -> void:
    segs.clear()
    gates.clear()
    flakes.clear()
    hearts = 3
    flakes_got = 0
    walls_smashed = 0
    game_t = 0.0
    finished = false
    invuln_t = 0.0
    roll_left = false
    roll_right = false
    jump_held = false
    vx = 0.0
    vy = 0.0
    ball_r = 24.0
    rot = 0.0
    popup_side = 1
    gate_msg_cd = 0.0
    shed_cd = 0.0
    bot_back = false
    var def: Dictionary = LEVELS[slope_index()]
    var x: float = 0.0
    var y: float = 440.0
    for s in def["segs"]:
        var sa: Array = s
        var w: float = float(sa[0])
        var y1: float = y + float(sa[1])
        segs.append({"x": x, "w": w, "y0": y, "y1": y1,
            "kind": int(sa[2]), "taken": false})
        x += w
        y = y1
    world_w = x
    for g in def["gates"]:
        var ga: Array = g
        var sg: Dictionary = segs[int(ga[0])]
        var gx: float = float(sg["x"]) + float(ga[1])
        gates.append({"x": gx, "gy": seg_top_at(sg, gx),
            "type": int(ga[2]), "val": float(ga[3]),
            "broken": false, "warned": false})
    for f in def["flakes"]:
        var fa: Array = f
        var fsg: Dictionary = segs[int(fa[0])]
        var fx: float = float(fsg["x"]) + float(fa[1])
        var gy: float = seg_top_at(fsg, fx)
        if int(fsg["kind"]) == 9:
            gy = float(fsg["y0"])
        flakes.append({"x": fx, "y": gy - float(fa[2]),
            "taken": false, "phase": rng.randf() * TAU})
    var last: Dictionary = segs[segs.size() - 1]
    finish_x = float(last["x"]) + 300.0
    px = 180.0
    respawn_x = 180.0
    ground_seg = 0
    py = seg_top_at(segs[0], px) - ball_r
    grounded = true
    cam = 0.0

# ---------------------------------------------------------------- input
func press(pos: Vector2) -> void:
    if finished:
        return
    if jump_rect().has_point(pos):
        jump_held = true
        jump_buffer = 0.14
    elif shed_rect().has_point(pos):
        do_shed()
    elif left_rect().has_point(pos):
        roll_left = true
    elif right_rect().has_point(pos):
        roll_right = true
    elif pos.y < H() * 0.5:
        jump_held = true
        jump_buffer = 0.14
    elif pos.x < W() * 0.5:
        roll_left = true
    else:
        roll_right = true

func release(pos: Vector2) -> void:
    if jump_rect().has_point(pos) or pos.y < H() * 0.5:
        jump_held = false
    if left_rect().has_point(pos) or (pos.y >= H() * 0.5 and pos.x < W() * 0.5):
        roll_left = false
    if right_rect().has_point(pos) or (pos.y >= H() * 0.5 and pos.x >= W() * 0.5):
        roll_right = false

func drag(pos: Vector2, _rel: Vector2) -> void:
    if finished:
        return
    if pos.y >= H() * 0.5 and not jump_rect().has_point(pos) \
            and not shed_rect().has_point(pos):
        roll_left = pos.x < W() * 0.5
        roll_right = pos.x >= W() * 0.5

func do_shed() -> void:
    if finished or shed_cd > 0.0:
        return
    shed_cd = 0.45
    if ball_r <= R_MIN + 0.5:
        popup(Vector2(clampf(px - cam, 110.0, W() - 110.0), py - 150.0),
            "ALREADY TINY", accent2())
        sfx("tap", 0.8)
        return
    ball_r = maxf(R_MIN, ball_r - 8.0)
    if grounded:
        py = seg_top_at(segs[ground_seg], px) - ball_r
    burst(Vector2(px - cam - signf(vx) * ball_r, py + ball_r * 0.4),
        Color(0.95, 0.98, 1.0), 16, 210.0)
    popup_side = -popup_side
    popup(Vector2(clampf(px - cam + float(popup_side) * 96.0, 110.0, W() - 110.0),
        py - 158.0), "SHED!", accent2())
    sfx("pop", 0.75)
    buzz(18)

func do_jump() -> void:
    vy = -920.0 + (ball_r - R_MIN) * 2.2
    grounded = false
    coyote = 0.0
    jump_buffer = 0.0
    sfx("bounce", 1.1 - ball_r * 0.004)
    burst(Vector2(px - cam, py + ball_r), Color(0.95, 0.98, 1.0, 0.8), 8, 130.0)

# ---------------------------------------------------------------- tick
func tick_game(delta: float) -> void:
    if finished:
        return
    game_t += delta
    invuln_t = maxf(0.0, invuln_t - delta)
    coyote = maxf(0.0, coyote - delta)
    jump_buffer = maxf(0.0, jump_buffer - delta)
    shed_cd = maxf(0.0, shed_cd - delta)
    gate_msg_cd = maxf(0.0, gate_msg_cd - delta)
    var steps: int = maxi(1, int(ceil(delta / (1.0 / 60.0))))
    var dt: float = delta / float(steps)
    for s in steps:
        step_physics(dt)
        if finished:
            return
    var target_cam: float = clampf(px - W() * 0.38, 0.0,
        maxf(0.0, world_w - W()))
    cam = lerpf(cam, target_cam, minf(1.0, delta * 5.0))
    check_flakes()
    check_finish()

func step_physics(dt: float) -> void:
    var dir: int = (1 if roll_right else 0) - (1 if roll_left else 0)
    if grounded:
        coyote = 0.12
        var sg: Dictionary = segs[ground_seg]
        var kind: int = int(sg["kind"])
        var slope: float = (float(sg["y1"]) - float(sg["y0"])) / float(sg["w"])
        # gravity pulls the ball down the slope; a bigger ball
        # is slower to get moving but carries more momentum
        vx += 1500.0 * slope * dt
        var accel: float = 1750.0 / (1.0 + (ball_r - R_MIN) * 0.012)
        if dir != 0:
            vx += float(dir) * accel * dt
        else:
            var fric: float = 420.0
            if kind == 2:
                fric = 60.0
            elif kind == 1:
                fric = 720.0
            vx = move_toward(vx, 0.0, fric * dt)
        var vmax: float = 445.0 if kind == 2 else 415.0
        vx = clampf(vx, -vmax, vmax)
        # THE mechanic: snow packs on, rock scrapes off
        if absf(vx) > 45.0:
            if kind == 0 or kind == 3 or kind == 4:
                ball_r = minf(R_MAX, ball_r + dt * (4.5 + absf(vx) * 0.011))
            elif kind == 1:
                ball_r = maxf(R_MIN, ball_r - dt * 12.0)
        if jump_buffer > 0.0:
            do_jump()
    else:
        if dir != 0:
            vx = move_toward(vx, float(dir) * 415.0, 1500.0 * dt)
        var grav: float = GRAV
        if vy < 0.0 and not jump_held:
            grav = GRAV * 1.85
        vy += grav * dt
        if jump_buffer > 0.0 and coyote > 0.0:
            do_jump()
    var prev_px: float = px
    var prev_bottom: float = py + ball_r
    px += vx * dt
    py += vy * dt
    px = clampf(px, 40.0, world_w - 30.0)
    rot += vx * dt / maxf(ball_r, 1.0)
    # snow spray while rolling fast on snow
    spray_t -= dt
    if grounded and absf(vx) > 260.0 and spray_t <= 0.0:
        spray_t = 0.07
        burst(Vector2(px - cam - signf(vx) * ball_r * 0.8, py + ball_r * 0.7),
            Color(0.95, 0.98, 1.0, 0.75), 3, 110.0)
    if grounded:
        var gi: int = ground_at(px)
        if gi < 0:
            grounded = false
            vy = 0.0
        else:
            var gtop: float = seg_top_at(segs[gi], px)
            var cur_top: float = seg_top_at(segs[ground_seg], prev_px)
            if gtop < cur_top - 40.0:
                # a step too tall to climb: stop against it
                px = prev_px
                vx = 0.0
                gi = ground_seg
                gtop = seg_top_at(segs[gi], px)
            ground_seg = gi
            py = gtop - ball_r
            vy = 0.0
            check_checkpoint(gi)
    else:
        if vy >= 0.0:
            var gi2: int = ground_at(px)
            if gi2 >= 0:
                var gtop2: float = seg_top_at(segs[gi2], px)
                if prev_bottom <= gtop2 + 20.0 and py + ball_r >= gtop2:
                    grounded = true
                    ground_seg = gi2
                    py = gtop2 - ball_r
                    vy = 0.0
                    burst(Vector2(px - cam, py + ball_r),
                        Color(0.95, 0.98, 1.0, 0.7), 9, 140.0)
                    sfx("pop", 0.9)
                    check_checkpoint(gi2)
        if py > H() + 60.0:
            fall_in_gap()
            return
    check_gates(prev_px)

func check_checkpoint(gi: int) -> void:
    var sg: Dictionary = segs[gi]
    if int(sg["kind"]) == 3 and not bool(sg["taken"]):
        sg["taken"] = true
        respawn_x = float(sg["x"]) + 90.0
        popup_side = -popup_side
        add_score(25, Vector2(clampf(px - cam + float(popup_side) * 96.0,
            110.0, W() - 110.0), py - 196.0), accent2())
        popup(Vector2(clampf(px - cam, 130.0, W() - 130.0), py - 258.0),
            "CHECKPOINT", accent2())
        sfx("success", 1.1)

func check_gates(prev_px: float) -> void:
    for g in gates:
        var gate: Dictionary = g
        if bool(gate["broken"]):
            continue
        var gx: float = float(gate["x"])
        var gy: float = float(gate["gy"])
        var gtype: int = int(gate["type"])
        if gtype == 0:
            # low arch: slab from gy-clearance upward, 110 wide
            var clearance: float = float(gate["val"])
            if px + ball_r > gx - 55.0 and px - ball_r < gx + 55.0 \
                    and py - ball_r < gy - clearance + 2.0 \
                    and py + ball_r > gy - clearance:
                if prev_px <= gx:
                    px = gx - 55.0 - ball_r
                else:
                    px = gx + 55.0 + ball_r
                vx = 0.0
                if gate_msg_cd <= 0.0:
                    gate_msg_cd = 1.6
                    popup(Vector2(W() * 0.5, 196.0),
                        "TOO BIG — SHED OR SHRINK!", Color(0.92, 0.34, 0.24))
                    sfx("hit", 0.85)
                    buzz(40)
                    do_shake(5.0)
        else:
            # ice wall: smash it big and fast, or bounce off
            var need: float = float(gate["val"])
            if px + ball_r > gx - 27.0 and px - ball_r < gx + 27.0 \
                    and py + ball_r > gy - 258.0:  # Patch 13: taller than the 229px max jump, no jumping over
                if ball_r >= need and absf(vx) >= SMASH_SPEED:
                    gate["broken"] = true
                    walls_smashed += 1
                    ball_r = maxf(R_MIN, ball_r - 5.0)
                    vx *= 0.55
                    popup_side = -popup_side
                    add_score(60, Vector2(clampf(gx - cam
                        + float(popup_side) * 104.0, 110.0, W() - 110.0),
                        gy - 262.0), accent())
                    popup(Vector2(clampf(gx - cam, 130.0, W() - 130.0),
                        gy - 324.0), "SMASHED!", accent())
                    burst(Vector2(gx - cam, gy - 75.0),
                        Color(0.75, 0.92, 1.0), 34, 340.0)
                    burst(Vector2(gx - cam, gy - 130.0),
                        Color(0.95, 0.99, 1.0), 18, 260.0)
                    sfx("hit", 0.65)
                    sfx("success", 1.2)
                    buzz(55)
                    do_shake(9.0)
                else:
                    if prev_px <= gx:
                        px = gx - 27.0 - ball_r
                    else:
                        px = gx + 27.0 + ball_r
                    vx = -vx * 0.35
                    if gate_msg_cd <= 0.0:
                        gate_msg_cd = 1.6
                        var msg: String = "TOO SMALL — GROW ON SNOW!" \
                            if ball_r < need else "NEED MORE SPEED!"
                        popup(Vector2(W() * 0.5, 196.0), msg,
                            Color(0.92, 0.34, 0.24))
                        sfx("hit", 0.9)
                        buzz(45)
                        do_shake(6.0)

func fall_in_gap() -> void:
    if finished or invuln_t > 0.0:
        return
    hearts -= 1
    do_shake(10.0)
    buzz(70)
    sfx("hit", 0.75)
    if hearts <= 0:
        finished = true
        game_over(false, "The slope wins this time. Flakes %d, walls %d." \
            % [flakes_got, walls_smashed])
        return
    popup(Vector2(W() * 0.5, 196.0), "DOWN A GAP! %d hearts left" % hearts,
        Color(0.20, 0.45, 0.90))
    px = respawn_x
    ball_r = 26.0
    vx = 0.0
    vy = 0.0
    var gi: int = ground_at(px)
    ground_seg = maxi(gi, 0)
    py = seg_top_at(segs[ground_seg], px) - ball_r
    grounded = true
    roll_left = false
    roll_right = false
    jump_held = false
    invuln_t = 1.2
    bot_back = false

func check_flakes() -> void:
    for f in flakes:
        var fl: Dictionary = f
        if bool(fl["taken"]):
            continue
        var p := Vector2(float(fl["x"]),
            float(fl["y"]) + sin(game_t * 2.6 + float(fl["phase"])) * 8.0)
        if Vector2(px, py).distance_to(p) < ball_r + 42.0:
            fl["taken"] = true
            flakes_got += 1
            popup_side = -popup_side
            add_score(40, Vector2(clampf(p.x - cam
                + float(popup_side) * 88.0, 110.0, W() - 110.0),
                p.y - 66.0 - float(flakes_got % 2) * 62.0), accent())
            burst(Vector2(p.x - cam, p.y), Color(0.85, 0.95, 1.0), 14, 220.0)
            sfx("collect", 1.0 + float(flakes_got % 8) * 0.05)

func check_finish() -> void:
    if finished or not grounded:
        return
    if px >= finish_x:
        finished = true
        var bonus: int = 250 + hearts * 100 + flakes_got * 15 \
            + walls_smashed * 25
        add_score(bonus, Vector2(clampf(px - cam, 130.0, W() - 130.0),
            py - 220.0), Color(1.0, 0.82, 0.30))
        burst(Vector2(px - cam, py - 120.0), accent(), 34, 340.0)
        burst(Vector2(px - cam - 90.0, py - 160.0), accent2(), 22, 280.0)
        game_over(true, "Slope %d rolled! Flakes %d of %d, walls %d." \
            % [slope_index() + 1, flakes_got, flakes.size(), walls_smashed])

func hud_text() -> String:
    var hearts_s: String = ""
    for i in 3:
        hearts_s += ("♥" if i < hearts else "♡")
    return "%s  ❄ %d" % [hearts_s, flakes_got]

func next_gate() -> Dictionary:
    var best: Dictionary = {}
    var best_x: float = 1.0e9
    for g in gates:
        var gate: Dictionary = g
        if bool(gate["broken"]):
            continue
        var gx: float = float(gate["x"])
        if gx > px - 70.0 and gx < best_x:
            best_x = gx
            best = gate
    return best

# ---------------------------------------------------------------- drawing
func ellipse_pts(centre: Vector2, rx: float, ry: float) -> PackedVector2Array:
    var pts := PackedVector2Array()
    for i in 26:
        var a: float = float(i) / 26.0 * TAU
        pts.append(centre + Vector2(cos(a) * rx, sin(a) * ry))
    return pts

func draw_game(c: Control) -> void:
    draw_backdrop(c)
    for i in segs.size():
        draw_seg(c, i)
    for g in gates:
        draw_gate(c, g)
    draw_finish(c)
    for f in flakes:
        var fl: Dictionary = f
        if bool(fl["taken"]):
            continue
        var p := Vector2(float(fl["x"]) - cam,
            float(fl["y"]) + sin(game_t * 2.6 + float(fl["phase"])) * 8.0)
        if p.x > -60.0 and p.x < W() + 60.0:
            draw_flake(c, p, 1.0)
    draw_ball(c)
    draw_controls(c)
    draw_size_meter(c)
    # finish direction glint when the flag is off-screen
    if finish_x - cam > W() - 40.0:
        var ap := Vector2(W() - 56.0, 196.0 + sin(game_t * 5.0) * 7.0)
        c.draw_circle(ap, 34.0, Color(accent(), 0.35))
        c.draw_polygon(PackedVector2Array([ap + Vector2(-14, -30),
            ap + Vector2(-14, 30), ap + Vector2(20, 0)]),
            PackedColorArray([accent()]))

func draw_backdrop(c: Control) -> void:
    var w: float = W()
    var h: float = H()
    # pale winter sun + drifting clouds
    var sun := Vector2(w - 150.0, 112.0)
    c.draw_circle(sun, 54.0, Color(1.0, 0.92, 0.66, 0.40))
    c.draw_circle(sun, 38.0, Color(1.0, 0.94, 0.74))
    for i in 5:
        var cx2: float = fmod(float(i) * 360.0 - cam * 0.15 + game_t * 8.0,
            w + 380.0) - 190.0
        var cy2: float = 70.0 + hash01(float(i) * 13.0) * 86.0
        for k in 4:
            c.draw_circle(Vector2(cx2 + (float(k) - 1.5) * 44.0,
                cy2 + sin(float(k) * 1.7) * 9.0),
                30.0 - absf(float(k) - 1.5) * 5.0, Color(1, 1, 1, 0.85))
    # far snowy peaks (slow parallax)
    var spacing: float = 420.0
    var first: int = int(floor(cam * 0.30 / spacing))
    for i in range(-1, 5):
        var idx: int = first + i
        var bx: float = float(i) * spacing - fmod(cam * 0.30, spacing)
        var peak_h: float = 250.0 + hash01(float(idx) * 7.0) * 130.0
        var base_y: float = 560.0
        c.draw_polygon(PackedVector2Array([
            Vector2(bx - 30, base_y), Vector2(bx + 190, base_y - peak_h),
            Vector2(bx + 410, base_y)]),
            PackedColorArray([Color(0.55, 0.68, 0.86)]))
        c.draw_polygon(PackedVector2Array([
            Vector2(bx + 190, base_y - peak_h),
            Vector2(bx + 128, base_y - peak_h + 84),
            Vector2(bx + 170, base_y - peak_h + 62),
            Vector2(bx + 212, base_y - peak_h + 88),
            Vector2(bx + 254, base_y - peak_h + 80)]),
            PackedColorArray([Color(0.97, 0.99, 1.0)]))
    # nearer pine ridge
    var pspacing: float = 150.0
    var pfirst: int = int(floor(cam * 0.55 / pspacing))
    for i in range(-1, 11):
        var idx2: int = pfirst + i
        var tx: float = float(i) * pspacing - fmod(cam * 0.55, pspacing) \
            + hash01(float(idx2) * 3.0) * 50.0
        var th: float = 110.0 + hash01(float(idx2) * 11.0) * 80.0
        draw_pine(c, Vector2(tx, 572.0), th, Color(0.16, 0.42, 0.36))
    # falling snow
    for i in 46:
        var sx: float = fmod(hash01(float(i) * 17.0) * (w + 80.0)
            + game_t * (26.0 + hash01(float(i) * 19.0) * 30.0)
            - cam * 0.4, w + 80.0) - 40.0
        var sy: float = fmod(hash01(float(i) * 23.0) * h
            + game_t * (52.0 + hash01(float(i) * 29.0) * 46.0), h)
        c.draw_circle(Vector2(sx, sy), 2.6 + hash01(float(i) * 31.0) * 2.6,
            Color(1, 1, 1, 0.75))

func draw_pine(c: Control, base: Vector2, th: float, col: Color) -> void:
    c.draw_rect(Rect2(base.x - 6, base.y - th * 0.18, 12, th * 0.18),
        Color(0.42, 0.30, 0.18))
    for k in 3:
        var t: float = float(k) / 3.0
        var ww: float = th * 0.34 * (1.0 - t * 0.45)
        var yb: float = base.y - th * (0.12 + t * 0.30)
        var yt: float = base.y - th * (0.48 + t * 0.30)
        c.draw_polygon(PackedVector2Array([
            Vector2(base.x - ww, yb), Vector2(base.x, yt),
            Vector2(base.x + ww, yb)]), PackedColorArray([col]))
        c.draw_polygon(PackedVector2Array([
            Vector2(base.x - ww * 0.55, yb - th * 0.10),
            Vector2(base.x, yt), Vector2(base.x + ww * 0.55, yb - th * 0.10)]),
            PackedColorArray([Color(0.94, 0.97, 1.0, 0.85)]))

func draw_seg(c: Control, idx: int) -> void:
    var sg: Dictionary = segs[idx]
    var x0: float = float(sg["x"]) - cam
    var x1: float = x0 + float(sg["w"])
    if x1 < -60.0 or x0 > W() + 60.0:
        return
    var kind: int = int(sg["kind"])
    var y0: float = float(sg["y0"])
    var y1: float = float(sg["y1"])
    if kind == 9:
        # gap: cliff lips and cold mist below
        c.draw_polygon(PackedVector2Array([
            Vector2(x0 - 6, y0), Vector2(x0 + 26, y0 + 8),
            Vector2(x0 + 8, H()) , Vector2(x0 - 30, H())]),
            PackedColorArray([Color(0.42, 0.50, 0.64)]))
        c.draw_polygon(PackedVector2Array([
            Vector2(x1 + 6, y1), Vector2(x1 - 26, y1 + 8),
            Vector2(x1 - 8, H()), Vector2(x1 + 30, H())]),
            PackedColorArray([Color(0.42, 0.50, 0.64)]))
        for k in 4:
            var mx: float = x0 + (x1 - x0) * (0.2 + 0.2 * float(k)) \
                + sin(game_t * 1.4 + float(k) * 2.0) * 14.0
            c.draw_polygon(ellipse_pts(Vector2(mx, H() - 66.0
                - float(k % 2) * 34.0), 74.0, 24.0),
                PackedColorArray([Color(0.92, 0.96, 1.0, 0.55)]))
        # warning chevrons on the take-off lip
        for k in 2:
            var chx: float = x0 - 54.0 - float(k) * 44.0
            c.draw_polyline(PackedVector2Array([
                Vector2(chx - 14, y0 - 46), Vector2(chx + 14, y0 - 28),
                Vector2(chx - 14, y0 - 10)]),
                Color(accent(), 0.9 - float(k) * 0.3), 8.0, true)
        return
    # body of the slope
    var body := Color(0.62, 0.72, 0.86)
    if kind == 1:
        body = Color(0.48, 0.40, 0.34)
    elif kind == 2:
        body = Color(0.55, 0.78, 0.90)
    c.draw_polygon(PackedVector2Array([
        Vector2(x0, y0), Vector2(x1, y1), Vector2(x1, H()),
        Vector2(x0, H())]), PackedColorArray([body]))
    c.draw_polygon(PackedVector2Array([
        Vector2(x0, y0 + 64), Vector2(x1, y1 + 64), Vector2(x1, H()),
        Vector2(x0, H())]), PackedColorArray([body.darkened(0.16)]))
    # surface strip: the colour tells you what it does to you
    var surf := Color(0.98, 0.99, 1.0)
    if kind == 1:
        surf = Color(0.58, 0.48, 0.38)
    elif kind == 2:
        surf = Color(0.78, 0.94, 1.0)
    c.draw_polygon(PackedVector2Array([
        Vector2(x0, y0), Vector2(x1, y1), Vector2(x1, y1 + 26),
        Vector2(x0, y0 + 26)]), PackedColorArray([surf]))
    c.draw_line(Vector2(x0, y0), Vector2(x1, y1),
        surf.lightened(0.1), 5.0, true)
    # surface detail: sparkles on snow, cracks on ice, stones on rock
    var n: int = int(float(sg["w"]) / 90.0)
    for k in n:
        var fx: float = float(sg["x"]) + 45.0 + float(k) * 90.0 \
            + hash01(float(idx) * 41.0 + float(k) * 7.0) * 40.0
        var sx: float = fx - cam
        var sy: float = seg_top_at(sg, fx)
        if kind == 1:
            c.draw_polygon(ellipse_pts(Vector2(sx, sy + 12), 20.0, 10.0),
                PackedColorArray([Color(0.40, 0.33, 0.27)]))
            c.draw_polygon(ellipse_pts(Vector2(sx - 5, sy + 8), 12.0, 6.0),
                PackedColorArray([Color(0.68, 0.58, 0.46)]))
        elif kind == 2:
            c.draw_line(Vector2(sx - 26, sy + 14), Vector2(sx + 8, sy + 8),
                Color(1, 1, 1, 0.75), 3.5, true)
            c.draw_line(Vector2(sx + 8, sy + 8), Vector2(sx + 30, sy + 16),
                Color(1, 1, 1, 0.6), 3.5, true)
        else:
            c.draw_polygon(star_points(Vector2(sx, sy + 11), 7.0, 3.0),
                PackedColorArray([Color(0.80, 0.90, 1.0, 0.9)]))
            if k % 3 == 0:
                draw_pine(c, Vector2(sx + 26, sy + 4), 74.0,
                    Color(0.14, 0.38, 0.32))
    if kind == 3:
        # checkpoint flag
        var fx2: float = float(sg["x"]) + 90.0 - cam
        var fy: float = seg_top_at(sg, float(sg["x"]) + 90.0)
        c.draw_line(Vector2(fx2, fy), Vector2(fx2, fy - 118),
            Color(0.42, 0.30, 0.18), 7.0, true)
        var wave: float = sin(game_t * 6.0) * 6.0
        var fcol: Color = accent2() if bool(sg["taken"]) \
            else Color(0.62, 0.66, 0.70)
        c.draw_polygon(PackedVector2Array([
            Vector2(fx2, fy - 118), Vector2(fx2 + 62, fy - 102 + wave),
            Vector2(fx2, fy - 84)]), PackedColorArray([fcol]))
        c.draw_polygon(star_points(Vector2(fx2 + 20, fy - 101 + wave * 0.4),
            10.0, 4.5), PackedColorArray([Color.WHITE]))

func draw_gate(c: Control, gate: Dictionary) -> void:
    var gx: float = float(gate["x"]) - cam
    var gy: float = float(gate["gy"])
    if gx < -260.0 or gx > W() + 260.0:
        return
    if int(gate["type"]) == 0:
        var clearance: float = float(gate["val"])
        var slab_bot: float = gy - clearance
        # overhead rock slab with a snow cap and icicles
        c.draw_polygon(PackedVector2Array([
            Vector2(gx - 78, slab_bot), Vector2(gx - 62, slab_bot - 132),
            Vector2(gx + 30, slab_bot - 168), Vector2(gx + 84, slab_bot - 96),
            Vector2(gx + 66, slab_bot)]),
            PackedColorArray([Color(0.46, 0.52, 0.64)]))
        c.draw_polygon(PackedVector2Array([
            Vector2(gx - 62, slab_bot - 132), Vector2(gx + 30, slab_bot - 168),
            Vector2(gx + 84, slab_bot - 96), Vector2(gx + 40, slab_bot - 118),
            Vector2(gx - 20, slab_bot - 108)]),
            PackedColorArray([Color(0.97, 0.99, 1.0)]))
        for k in 5:
            var ix: float = gx - 52.0 + float(k) * 27.0
            var il: float = 20.0 + hash01(float(k) * 13.0 + gx) * 16.0
            c.draw_polygon(PackedVector2Array([
                Vector2(ix - 7, slab_bot), Vector2(ix + 7, slab_bot),
                Vector2(ix, slab_bot + il)]),
                PackedColorArray([Color(0.82, 0.93, 1.0, 0.95)]))
        # clearance guide line + SMALL sign before the arch
        var fits: bool = ball_r * 2.0 < clearance
        c.draw_line(Vector2(gx - 96, slab_bot), Vector2(gx + 96, slab_bot),
            Color(0.35, 0.85, 0.45, 0.8) if fits
            else Color(0.94, 0.36, 0.28, 0.85), 4.0, true)
        draw_sign(c, Vector2(gx - 168, gy), "SMALL ONLY",
            Color(0.35, 0.85, 0.45) if fits else Color(0.94, 0.36, 0.28))
    else:
        if bool(gate["broken"]):
            # rubble where the wall stood
            for k in 6:
                var rx: float = gx - 60.0 + float(k) * 24.0
                var rr: float = 13.0 + hash01(float(k) * 19.0 + gx) * 10.0
                c.draw_polygon(ellipse_pts(Vector2(rx, gy - 8), rr, rr * 0.55),
                    PackedColorArray([Color(0.78, 0.92, 1.0, 0.9)]))
            return
        var need: float = float(gate["val"])
        var can: bool = ball_r >= need
        # stacked ice blocks with cracks
        for row in 5:
            for col_i in 2:
                var bx: float = gx - 27.0 + float(col_i) * 27.0 \
                    + (13.0 if row % 2 == 1 else 0.0)
                var by: float = gy - 50.0 - float(row) * 50.0
                rrect(c, Rect2(bx, by, 52, 50), 9,
                    Color(0.72, 0.90, 1.0, 0.92),
                    Color(0.40, 0.68, 0.90), 3)
                c.draw_line(Vector2(bx + 8, by + 10),
                    Vector2(bx + 26, by + 28), Color(1, 1, 1, 0.8), 3.0, true)
                c.draw_line(Vector2(bx + 26, by + 28),
                    Vector2(bx + 20, by + 42), Color(1, 1, 1, 0.65), 3.0, true)
        c.draw_polygon(ellipse_pts(Vector2(gx, gy - 252), 46.0, 13.0),
            PackedColorArray([Color(0.97, 0.99, 1.0)]))
        draw_sign(c, Vector2(gx - 178, gy), "BIG + FAST",
            Color(0.35, 0.85, 0.45) if can else Color(0.94, 0.36, 0.28))

func draw_sign(c: Control, base: Vector2, text: String, col: Color) -> void:
    c.draw_line(base, base + Vector2(0, -64), Color(0.42, 0.30, 0.18), 7.0, true)
    var pill := Rect2(base.x - 108, base.y - 116, 216, 52)
    rrect(c, pill, 26, Color(0.08, 0.24, 0.38, 0.92), col, 4)
    dtext(c, text, pill.get_center(), 27, Color.WHITE)

func draw_finish(c: Control) -> void:
    var gx: float = finish_x - cam
    if gx < -220.0 or gx > W() + 220.0:
        return
    var last: Dictionary = segs[segs.size() - 1]
    var gy: float = seg_top_at(last, finish_x)
    for side in [-1.0, 1.0]:
        var post_x: float = gx + side * 92.0
        c.draw_line(Vector2(post_x, gy - 4), Vector2(post_x, gy - 208),
            Color(0.50, 0.36, 0.20), 11.0, true)
        c.draw_circle(Vector2(post_x, gy - 216), 11.0, accent())
    for i in 8:
        var t0: float = float(i) / 8.0
        var t1: float = float(i + 1) / 8.0
        var p0 := Vector2(gx - 92.0 + t0 * 184.0,
            gy - 208.0 + sin(t0 * PI) * 28.0)
        var p1 := Vector2(gx - 92.0 + t1 * 184.0,
            gy - 208.0 + sin(t1 * PI) * 28.0)
        var bcol: Color = accent() if i % 2 == 0 else accent2()
        c.draw_polygon(PackedVector2Array([p0, p1,
            (p0 + p1) * 0.5 + Vector2(0, 32)]), PackedColorArray([bcol]))
    c.draw_line(Vector2(gx, gy - 4), Vector2(gx, gy - 176),
        Color(0.42, 0.30, 0.18), 8.0, true)
    var wave: float = sin(game_t * 6.5) * 7.0
    c.draw_polygon(PackedVector2Array([
        Vector2(gx, gy - 176), Vector2(gx + 82, gy - 155 + wave),
        Vector2(gx, gy - 130)]), PackedColorArray([accent()]))
    c.draw_polygon(star_points(Vector2(gx + 27, gy - 153 + wave * 0.4),
        13.0, 6.0), PackedColorArray([Color.WHITE]))
    rrect(c, Rect2(gx - 88, gy - 282, 176, 52), 26,
        Color(0.08, 0.24, 0.38, 0.92), Color(1, 1, 1, 0.8), 3)
    dtext(c, "FINISH", Vector2(gx, gy - 256), 34, Color.WHITE)

func draw_flake(c: Control, p: Vector2, sc: float) -> void:
    c.draw_circle(p, 30.0 * sc, Color(0.85, 0.95, 1.0, 0.35))
    for k in 6:
        var a: float = float(k) * TAU / 6.0 + game_t * 0.8
        var tip: Vector2 = p + Vector2(cos(a), sin(a)) * 24.0 * sc
        c.draw_line(p, tip, Color.WHITE, 5.0 * sc, true)
        var mid: Vector2 = p + Vector2(cos(a), sin(a)) * 15.0 * sc
        for side in [-1.0, 1.0]:
            var ba: float = a + side * 0.8
            c.draw_line(mid, mid + Vector2(cos(ba), sin(ba)) * 9.0 * sc,
                Color.WHITE, 4.0 * sc, true)
    c.draw_circle(p, 6.0 * sc, accent())

func draw_ball(c: Control) -> void:
    if invuln_t > 0.0 and int(game_t * 12.0) % 2 == 0:
        return
    var p := Vector2(px - cam, py)
    if grounded:
        c.draw_polygon(ellipse_pts(Vector2(p.x, p.y + ball_r + 4),
            ball_r * 0.92, 8.0), PackedColorArray([Color(0, 0, 0, 0.25)]))
    # scarf trailing behind, longer when fast
    var trail: float = clampf(absf(vx) * 0.16, 14.0, 72.0)
    var sdir: float = -signf(vx) if absf(vx) > 20.0 else -1.0
    var neck := p + Vector2(sdir * ball_r * 0.45, -ball_r * 0.55)
    var wave: float = sin(game_t * 9.0) * 7.0
    c.draw_polygon(PackedVector2Array([
        neck + Vector2(0, -8),
        neck + Vector2(sdir * trail, -4 + wave),
        neck + Vector2(sdir * (trail + 12.0), 8 + wave),
        neck + Vector2(0, 10)]), PackedColorArray([accent()]))
    # the ball: shaded sphere with rolling speckles
    c.draw_circle(p, ball_r, Color(0.93, 0.96, 1.0))
    c.draw_arc(p, ball_r - 2.0, 0, TAU, 40, Color(0.62, 0.76, 0.92), 3.5, true)
    c.draw_circle(p + Vector2(-ball_r * 0.34, -ball_r * 0.38),
        ball_r * 0.42, Color(1, 1, 1, 0.85))
    for k in 7:
        var a: float = rot + float(k) * TAU / 7.0
        var sp: Vector2 = p + Vector2(cos(a), sin(a)) * ball_r * 0.68
        c.draw_circle(sp, maxf(2.5, ball_r * 0.07),
            Color(0.72, 0.84, 0.96, 0.9))
    # face rides on the front, scarf knot at the neck
    var fdir: float = signf(vx) if absf(vx) > 20.0 else 1.0
    var face := p + Vector2(fdir * ball_r * 0.30, -ball_r * 0.18)
    c.draw_circle(face + Vector2(fdir * ball_r * 0.22, -ball_r * 0.14),
        maxf(3.0, ball_r * 0.09), Color(0.10, 0.16, 0.24))
    c.draw_arc(face + Vector2(fdir * ball_r * 0.16, ball_r * 0.10),
        ball_r * 0.20, 0.15 * PI, 0.75 * PI, 12,
        Color(0.35, 0.45, 0.60), maxf(2.5, ball_r * 0.06), true)
    c.draw_circle(face + Vector2(-fdir * ball_r * 0.05, ball_r * 0.16),
        ball_r * 0.16, Color(0.98, 0.62, 0.58, 0.65))
    c.draw_circle(neck, maxf(7.0, ball_r * 0.24), accent().darkened(0.08))
    # carrot nose when small and cute, tucked away when huge
    if ball_r < 34.0:
        c.draw_polygon(PackedVector2Array([
            face + Vector2(fdir * ball_r * 0.30, -2),
            face + Vector2(fdir * (ball_r * 0.30 + 20.0), 3),
            face + Vector2(fdir * ball_r * 0.30, 8)]),
            PackedColorArray([Color(0.95, 0.52, 0.16)]))

func draw_size_meter(c: Control) -> void:
    # size readout under the score: where you are between tiny
    # and huge, and what the next gate wants from you
    var pill := Rect2(22.0, 98.0, 456.0, 62.0)
    rrect(c, pill, 31, Color(0.08, 0.24, 0.38, 0.88),
        Color(1, 1, 1, 0.55), 2)
    dtext(c, "SIZE", Vector2(70.0, 129.0), 27, Color.WHITE)
    var bar := Rect2(112.0, 116.0, 128.0, 26.0)
    rrect(c, bar, 13, Color(1, 1, 1, 0.22))
    var frac: float = (ball_r - R_MIN) / (R_MAX - R_MIN)
    rrect(c, Rect2(bar.position, Vector2(maxf(26.0, bar.size.x * frac),
        bar.size.y)), 13, accent2() if frac < 0.62 else accent())
    var gate: Dictionary = next_gate()
    var want: String = "FINISH →"
    if not gate.is_empty():
        if int(gate["type"]) == 0:
            want = "ARCH: SMALL"
        else:
            want = "WALL: BIG"
    dtext(c, want, Vector2(356.0, 129.0), 26, Color(1.0, 0.88, 0.55))

func draw_controls(c: Control) -> void:
    var lr: Rect2 = left_rect()
    var rr: Rect2 = right_rect()
    var sr: Rect2 = shed_rect()
    var jr: Rect2 = jump_rect()
    rrect(c, lr, 24, accent().darkened(0.30) if roll_left else panel_col(),
        Color(1, 1, 1, 0.65), 3)
    rrect(c, rr, 24, accent().darkened(0.30) if roll_right else panel_col(),
        Color(1, 1, 1, 0.65), 3)
    rrect(c, sr, 24, accent2().darkened(0.25) if shed_cd > 0.30
        else panel_col(), Color(1, 1, 1, 0.65), 3)
    rrect(c, jr, 28, accent2().darkened(0.25) if jump_held else panel_col(),
        Color(1, 1, 1, 0.75), 3)
    dtext(c, "◀", lr.get_center(), 52, Color.WHITE)
    dtext(c, "▶", rr.get_center(), 52, Color.WHITE)
    dtext(c, "SHED", sr.get_center(), 36, Color.WHITE)
    dtext(c, "JUMP", jr.get_center(), 40, Color.WHITE)

# ---------------------------------------------------------------- bot
# Rolls right and manages its size exactly as the game asks:
# sheds before a low arch until it fits, rolls back and forth
# on the snow to grow before an ice wall (and backs up for a
# run-up if it arrives slow), and jumps the gaps at the lip.
# The slope is long enough that it is still mid-run, with a
# smashed wall and flakes banked, when the shots end.
func selftest_step(_i: int) -> void:
    if finished or segs.is_empty():
        return
    jump_held = true
    var gate: Dictionary = next_gate()
    var dir: int = 1
    if not gate.is_empty():
        var gx: float = float(gate["x"])
        var dist_g: float = gx - px
        if int(gate["type"]) == 0:
            if ball_r * 2.0 > float(gate["val"]) - 6.0 and dist_g < 560.0:
                # too big for the arch: stop and shed until it fits
                dir = 0
                if grounded and shed_cd <= 0.0:
                    do_shed()
        else:
            var need: float = float(gate["val"])
            if ball_r < need + 1.0 and dist_g < 700.0:
                # too small for the wall: roll the snow to grow,
                # turning back before the wall and again at the
                # far end of the run-up
                if bot_back:
                    dir = -1
                    if dist_g > 560.0:
                        bot_back = false
                else:
                    dir = 1
                    if dist_g < 300.0:
                        bot_back = true
            elif dist_g < 300.0 and dist_g > 60.0 and vx < 235.0 \
                    and grounded and not bot_back:
                # big enough but too slow: back up for a run-up
                bot_back = true
            elif bot_back:
                dir = -1
                if dist_g > 560.0:
                    bot_back = false
    if bot_back and (gate.is_empty() or float(gate["x"]) - px > 640.0):
        bot_back = false
    roll_right = dir > 0
    roll_left = dir < 0
    # jump gaps at the lip, only when travelling toward them
    if grounded and dir > 0:
        var sg: Dictionary = segs[ground_seg]
        var edge: float = float(sg["x"]) + float(sg["w"])
        if ground_seg + 1 < segs.size() \
                and int(segs[ground_seg + 1]["kind"]) == 9 \
                and edge - px < 62.0 and vx > 120.0:
            jump_buffer = 0.14

# Menu motif (extracted verbatim from core draw_menu_art, "snowballslope" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
    center.y += 30
    # snowy slope: a big scarfed snowball rolling at an
    # ice wall, flakes falling, size pill below
    var sbs_panel := Rect2(center + Vector2(-196, -152),
        Vector2(392, 304))
    rrect(c, sbs_panel, 30, Color(0.55, 0.76, 0.95))
    c.draw_circle(center + Vector2(150, -108), 34,
        Color(1.0, 0.92, 0.66, 0.45))
    c.draw_circle(center + Vector2(150, -108), 24,
        Color(1.0, 0.94, 0.74))
    for sbs_k in 3:
        var sbs_px: float = -170.0 + float(sbs_k) * 104.0
        var sbs_ph: float = 118.0 + float(sbs_k % 2) * 36.0
        c.draw_polygon(PackedVector2Array([
            center + Vector2(sbs_px, 66),
            center + Vector2(sbs_px + 66, 66 - sbs_ph),
            center + Vector2(sbs_px + 132, 66)]),
            PackedColorArray([Color(0.55, 0.68, 0.86)]))
        c.draw_polygon(PackedVector2Array([
            center + Vector2(sbs_px + 66, 66 - sbs_ph),
            center + Vector2(sbs_px + 42, 66 - sbs_ph + 34),
            center + Vector2(sbs_px + 66, 66 - sbs_ph + 24),
            center + Vector2(sbs_px + 90, 66 - sbs_ph + 32)]),
            PackedColorArray([Color(0.97, 0.99, 1.0)]))
    # the slope itself, with a bare rock patch on it
    c.draw_polygon(PackedVector2Array([
        center + Vector2(-196, 78), center + Vector2(196, 122),
        center + Vector2(196, 124), center + Vector2(168, 152),
        center + Vector2(-168, 152), center + Vector2(-196, 124)]),
        PackedColorArray([Color(0.97, 0.99, 1.0)]))
    c.draw_polygon(PackedVector2Array([
        center + Vector2(-196, 104), center + Vector2(196, 148),
        center + Vector2(168, 152), center + Vector2(-168, 152),
        center + Vector2(-196, 124)]),
        PackedColorArray([Color(0.78, 0.87, 0.97)]))
    c.draw_polygon(PackedVector2Array([
        center + Vector2(-186, 82), center + Vector2(-118, 90),
        center + Vector2(-112, 104), center + Vector2(-182, 98)]),
        PackedColorArray([Color(0.58, 0.48, 0.38)]))
    # pine trees on the ridge
    for sbs_k2 in 3:
        var sbs_tx: float = -158.0 + float(sbs_k2) * 44.0
        var sbs_ty: float = 84.0 + float(sbs_k2) * 5.0
        c.draw_rect(Rect2(center + Vector2(sbs_tx - 4, sbs_ty - 16),
            Vector2(8, 16)), Color(0.42, 0.30, 0.18))
        for sbs_k3 in 3:
            var sbs_ww: float = 26.0 - float(sbs_k3) * 6.0
            var sbs_yb: float = sbs_ty - 12.0 - float(sbs_k3) * 17.0
            c.draw_polygon(PackedVector2Array([
                center + Vector2(sbs_tx - sbs_ww, sbs_yb),
                center + Vector2(sbs_tx, sbs_yb - 30),
                center + Vector2(sbs_tx + sbs_ww, sbs_yb)]),
                PackedColorArray([Color(0.16, 0.42, 0.36)]))
    # ice wall on the right, waiting to be smashed
    for sbs_row in 3:
        for sbs_col in 2:
            var sbs_bx: float = 78.0 + float(sbs_col) * 32.0 \
                + (14.0 if sbs_row % 2 == 1 else 0.0)
            var sbs_by: float = 66.0 - float(sbs_row) * 46.0
            rrect(c, Rect2(center + Vector2(sbs_bx, sbs_by),
                Vector2(56, 46)), 9, Color(0.72, 0.90, 1.0, 0.95),
                Color(0.40, 0.68, 0.90), 3)
            c.draw_line(center + Vector2(sbs_bx + 10, sbs_by + 10),
                center + Vector2(sbs_bx + 30, sbs_by + 28),
                Color(1, 1, 1, 0.8), 3.0, true)
    c.draw_circle(center + Vector2(150, -76), 15,
        Color(0.97, 0.99, 1.0))
    # the big snowball, scarf trailing, rolling at the wall
    var sbs_ball: Vector2 = center + Vector2(-46,
        42 + sin(time_alive * 2.4) * 3.0)
    var sbs_wave: float = sin(time_alive * 9.0) * 7.0
    c.draw_polygon(PackedVector2Array([
        sbs_ball + Vector2(-24, -34),
        sbs_ball + Vector2(-96, -40 + sbs_wave),
        sbs_ball + Vector2(-108, -22 + sbs_wave),
        sbs_ball + Vector2(-24, -16)]),
        PackedColorArray([accent()]))
    c.draw_circle(sbs_ball, 58.0, Color(0.93, 0.96, 1.0))
    c.draw_arc(sbs_ball, 56.0, 0, TAU, 44,
        Color(0.62, 0.76, 0.92), 3.5, true)
    c.draw_circle(sbs_ball + Vector2(-20, -22), 24.0,
        Color(1, 1, 1, 0.85))
    for sbs_k4 in 7:
        var sbs_a: float = time_alive * 2.2 \
            + float(sbs_k4) * TAU / 7.0
        c.draw_circle(sbs_ball + Vector2(cos(sbs_a), sin(sbs_a))
            * 40.0, 4.5, Color(0.72, 0.84, 0.96, 0.9))
    c.draw_circle(sbs_ball + Vector2(30, -14), 5.5,
        Color(0.10, 0.16, 0.24))
    c.draw_arc(sbs_ball + Vector2(24, 2), 12.0, 0.15 * PI,
        0.75 * PI, 12, Color(0.35, 0.45, 0.60), 4.0, true)
    c.draw_circle(sbs_ball + Vector2(8, 8), 9.0,
        Color(0.98, 0.62, 0.58, 0.65))
    c.draw_circle(sbs_ball + Vector2(-40, -16), 11.0,
        accent().darkened(0.08))
    # falling flakes + speed lines behind the ball
    for sbs_k5 in 9:
        var sbs_fx: float = -176.0 + float(sbs_k5) * 44.0
        var sbs_fy: float = -132.0 \
            + fmod(float(sbs_k5) * 53.0 + time_alive * 34.0, 150.0)
        c.draw_circle(center + Vector2(sbs_fx, sbs_fy), 4.0,
            Color(1, 1, 1, 0.9))
    for sbs_k6 in 3:
        var sbs_ly: float = 6.0 + float(sbs_k6) * 30.0
        c.draw_line(center + Vector2(-178, sbs_ly),
            center + Vector2(-128, sbs_ly),
            Color(1, 1, 1, 0.65), 5.0, true)
    rrect(c, Rect2(center + Vector2(-110, 104), Vector2(220, 44)),
        22, Color(0.08, 0.24, 0.38, 0.92), Color(1, 1, 1, 0.8), 3)
    dtext(c, "GROW • SHED", center + Vector2(0, 126),
        27, Color.WHITE)
    rrect(c, sbs_panel, 30, Color(0, 0, 0, 0),
        Color(0.16, 0.36, 0.58), 8)
