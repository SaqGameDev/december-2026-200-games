# Harbour Crane Platformer — cross a busy harbour at dawn by
# riding the machinery. Twist: the platforms are crane hooks,
# trolleys and shipping containers being lifted and lowered —
# stand on a hook and the trolley carries you along the jib,
# stand on a container and the crane hoists you to the next
# stack. Timing the transfer between a moving load and the
# next dock is the whole game. Distinct from the spring,
# tightrope, lantern, sinking-stone, gear, snowball and vine
# platformers: nothing here is static except the docks, and
# every ride runs on the harbour's schedule, not yours.
extends "res://scripts/core.gd"

const GRAV: float = 1500.0
const RUN_MAX: float = 345.0
const JUMP_V: float = -800.0
const PLAYER_HW: float = 20.0
const PLAYER_HH: float = 30.0
const WATER_Y: float = 648.0

# platforms: {x, y, w, h, kind, col, bx, by, axis, amp, speed,
#             phase, dx, dy, crane_x}
# kind: dock | stack | lift (container hoisted up/down) |
#       hook (trolley platform travelling along a jib) |
#       ferry (container carried sideways)
var platforms: Array = []
var tags: Array = []        # {x, y, taken, gold, phase}
var flags: Array = []       # {x, y, hit}
var px: float = 170.0
var py: float = 470.0
var vx: float = 0.0
var vy: float = 0.0
var on_ground: bool = false
var ground_idx: int = -1
var coyote: float = 0.0
var jump_buf: float = 0.0
var held_left: bool = false
var held_right: bool = false
var hearts: int = 3
var tags_got: int = 0
var rides: int = 0
var cam: float = 0.0
var world_w: float = 5600.0
var goal_x: float = 5300.0
var goal_y: float = 470.0
var respawn_x: float = 170.0
var respawn_y: float = 470.0
var game_t: float = 0.0
var time_left: float = 240.0
var finished: bool = false
var invuln_t: float = 0.0
var face: int = 1
var run_phase: float = 0.0
var squash_t: float = 0.0
var popup_row: int = 0
var popup_side: int = 1
var msg: String = ""
var msg_t: float = 0.0
var bot_wait: int = 24
var last_sec: int = -1

const CONT_COLS: Array = [
    Color(0.85, 0.32, 0.25), Color(0.20, 0.50, 0.80),
    Color(0.25, 0.68, 0.42), Color(0.95, 0.62, 0.18),
    Color(0.55, 0.40, 0.80), Color(0.85, 0.45, 0.60)]

func game_config() -> Dictionary:
    return {
        "title": "Harbour Crane Platformer",
        "subtitle": "Ride the hooks. Mind the drop.",
        "howto": "Cross the harbour at dawn and reach the ship's gangway. Run with the arrow buttons and jump with the big button.\n\nThe cranes are working: stand on a hook platform and its trolley carries you along the jib; stand on a container and the crane hoists, lowers or ferries it sideways on its cables. Ride each load, then time your jump to the next dock or stack before it swings back. Golden cargo tags are worth points, flagged lamps are checkpoints, and the harbour water costs one of three hearts. The ship sails when the shift timer runs out. Later shifts run faster cranes and longer crossings.",
        "hint": "Ride hooks and containers!",
        "motif": "harbourcrane", "has_levels": true,
        "bg_top": Color(0.145, 0.227, 0.420),
        "bg_bot": Color(0.980, 0.620, 0.380),
        "accent": Color(1.0, 0.773, 0.239),
        "accent2": Color(0.220, 0.820, 0.780),
        "panel": Color(0.075, 0.145, 0.275, 0.94), }

func hash01(n: float) -> float:
    var v: float = sin(n * 12.9898) * 43758.5453
    return v - floor(v)

# ---------------------------------------------------------------- layout
func left_rect() -> Rect2:
    return Rect2(22.0, H() - 128.0, 118.0, 104.0)

func right_rect() -> Rect2:
    return Rect2(156.0, H() - 128.0, 118.0, 104.0)

func jump_rect() -> Rect2:
    return Rect2(W() - 196.0, H() - 140.0, 174.0, 116.0)

func _next_popup_pos() -> Vector2:
    # alternate two centre rows, 62px apart, clear of the HUD
    # and status pill above and the controls below
    popup_row = 1 - popup_row
    popup_side = -popup_side
    var y: float = 222.0 + float(popup_row) * 62.0
    var x: float = clampf(W() * 0.5 + float(popup_side) * 130.0,
        200.0, W() - 200.0)
    return Vector2(x, y)

# ---------------------------------------------------------------- setup
func _add_plat(x: float, y: float, w: float, h: float,
        kind: String, col: Color, axis: String = "",
        amp: float = 0.0, speed: float = 0.0,
        phase: float = 0.0, crane_x: float = 0.0) -> void:
    platforms.append({"x": x, "y": y, "w": w, "h": h,
        "kind": kind, "col": col, "bx": x, "by": y,
        "axis": axis, "amp": amp, "speed": speed,
        "phase": phase, "dx": 0.0, "dy": 0.0,
        "crane_x": crane_x})

func reset_game() -> void:
    platforms.clear()
    tags.clear()
    flags.clear()
    hearts = 3
    tags_got = 0
    rides = 0
    game_t = 0.0
    finished = false
    invuln_t = 0.0
    held_left = false
    held_right = false
    vx = 0.0
    vy = 0.0
    face = 1
    popup_row = 0
    popup_side = 1
    bot_wait = 24
    last_sec = -1
    var lv: int = mini(level, 10)
    time_left = maxf(170.0, 260.0 - float(lv - 1) * 10.0)
    var spd: float = 0.62 + float(lv) * 0.045
    # The crossing is a chain of bays. Each bay: a dock or stack
    # to land on, then a working crane ride over the water.
    # Heights stay within one jump (about 200px) of each other.
    var x: float = 0.0
    var y: float = 500.0
    _add_plat(-80.0, y, 700.0, 170.0, "dock",
        Color(0.42, 0.36, 0.34))
    flags.append({"x": 150.0, "y": y, "hit": true})
    _add_tag(330.0, y - 70.0, false)
    _add_tag(470.0, y - 70.0, false)
    x = 620.0
    var bays: int = 6 + mini(lv, 4)
    for i in bays:
        var h1: float = hash01(float(lv * 97 + i * 31 + 7))
        var h2: float = hash01(float(lv * 57 + i * 43 + 13))
        var kind_i: int = i % 3
        var ride_y: float = clampf(y + (h2 - 0.5) * 90.0,
            380.0, 520.0)
        if kind_i == 0:
            # hoisted container: rises and sinks on its cables
            var amp: float = 78.0 + h1 * 30.0
            _add_plat(x + 130.0, ride_y, 210.0, 74.0, "lift",
                CONT_COLS[i % CONT_COLS.size()], "y", amp,
                spd * (0.85 + h1 * 0.3), h2 * TAU, x + 235.0)
            _add_tag(x + 235.0, ride_y - amp - 64.0, i % 3 == 0)
            x += 470.0
        elif kind_i == 1:
            # hook platform: the trolley travels along the jib
            var amp2: float = 150.0 + h1 * 40.0
            _add_plat(x + 190.0, ride_y, 150.0, 26.0, "hook",
                Color(0.95, 0.62, 0.18), "x", amp2,
                spd * (0.80 + h1 * 0.3), h2 * TAU, x + 265.0)
            _add_tag(x + 265.0, ride_y - 78.0, i % 3 == 1)
            x += 560.0
        else:
            # container carried sideways by its crane
            var amp3: float = 120.0 + h1 * 35.0
            _add_plat(x + 170.0, ride_y, 220.0, 74.0, "ferry",
                CONT_COLS[(i + 2) % CONT_COLS.size()], "x", amp3,
                spd * (0.85 + h1 * 0.3), h2 * TAU, x + 280.0)
            _add_tag(x + 280.0, ride_y - 150.0, i % 3 == 2)
            x += 540.0
        # landing: dock pier or a stack of containers
        var land_y: float = clampf(ride_y + (h1 - 0.5) * 110.0,
            400.0, 540.0)
        var land_w: float = 360.0 + h2 * 130.0
        if i % 2 == 0:
            _add_plat(x, land_y, land_w, 720.0 - land_y, "dock",
                Color(0.42, 0.36, 0.34))
        else:
            _add_plat(x, land_y, land_w, 84.0, "stack",
                CONT_COLS[(i + 3) % CONT_COLS.size()])
            _add_plat(x + 26.0, land_y + 84.0, land_w - 52.0,
                84.0, "stack",
                CONT_COLS[(i + 4) % CONT_COLS.size()])
        if i % 2 == 1:
            flags.append({"x": x + 70.0, "y": land_y,
                "hit": false})
        _add_tag(x + land_w * 0.55, land_y - 70.0, false)
        y = land_y
        x += land_w
    # final dock with the ship's gangway
    _add_plat(x + 60.0, y, 760.0, 720.0 - y, "dock",
        Color(0.42, 0.36, 0.34))
    goal_x = x + 560.0
    goal_y = y
    world_w = x + 900.0
    flags.append({"x": x + 150.0, "y": y, "hit": false})
    _add_tag(x + 330.0, y - 80.0, true)
    respawn_x = 170.0
    respawn_y = 500.0 - PLAYER_HH
    px = respawn_x
    py = respawn_y
    cam = 0.0
    _update_platforms(0.0)
    msg = "Ride the cranes to the ship!"
    msg_t = 3.0

func _add_tag(x: float, y: float, gold: bool) -> void:
    tags.append({"x": x, "y": y, "taken": false, "gold": gold,
        "phase": hash01(x * 0.37 + y) * TAU})

# ---------------------------------------------------------------- input
func press(pos: Vector2) -> void:
    if finished:
        return
    if jump_rect().has_point(pos):
        jump_buf = 0.14
    elif left_rect().has_point(pos):
        held_left = true
    elif right_rect().has_point(pos):
        held_right = true
    elif pos.y < H() * 0.42:
        jump_buf = 0.14
    elif pos.x < W() * 0.5:
        held_left = true
    else:
        held_right = true

func release(pos: Vector2) -> void:
    if left_rect().has_point(pos) \
            or (pos.y >= H() * 0.42 and pos.x < W() * 0.5):
        held_left = false
    if right_rect().has_point(pos) \
            or (pos.y >= H() * 0.42 and pos.x >= W() * 0.5
            and not jump_rect().has_point(pos)):
        held_right = false

func drag(_pos: Vector2, _rel: Vector2) -> void:
    pass

# ---------------------------------------------------------------- physics
func _update_platforms(t: float) -> void:
    for i in platforms.size():
        var p: Dictionary = platforms[i]
        var old_x: float = float(p["x"])
        var old_y: float = float(p["y"])
        var off: float = sin(t * float(p["speed"])
            + float(p["phase"])) * float(p["amp"])
        if str(p["axis"]) == "x":
            p["x"] = float(p["bx"]) + off
        elif str(p["axis"]) == "y":
            p["y"] = float(p["by"]) + off
        p["dx"] = float(p["x"]) - old_x
        p["dy"] = float(p["y"]) - old_y
        platforms[i] = p

func tick_game(delta: float) -> void:
    if finished:
        return
    game_t += delta
    msg_t = maxf(0.0, msg_t - delta)
    invuln_t = maxf(0.0, invuln_t - delta)
    squash_t = maxf(0.0, squash_t - delta)
    time_left -= delta
    var sec: int = int(ceil(time_left))
    if sec != last_sec:
        last_sec = sec
        if sec <= 10 and sec > 0:
            sfx("tap", 1.4)
    if time_left <= 0.0:
        time_left = 0.0
        finished = true
        game_over(false,
            "The ship sailed without you — %d tags collected."
            % tags_got)
        return
    _update_platforms(game_t)
    # a ride carries its passenger
    if on_ground and ground_idx >= 0 \
            and ground_idx < platforms.size():
        var gp: Dictionary = platforms[ground_idx]
        px += float(gp["dx"])
        py += float(gp["dy"])
    var steps: int = 2
    var dt: float = delta / float(steps)
    for s in steps:
        _step(dt)
    var target_cam: float = clampf(px - W() * 0.38, 0.0,
        maxf(0.0, world_w - W()))
    cam = lerpf(cam, target_cam, clampf(delta * 7.0, 0.0, 1.0))
    _check_tags()
    _check_flags()
    if px >= goal_x and absf(py + PLAYER_HH - goal_y) < 90.0:
        finished = true
        var bonus: int = hearts * 100 + int(time_left)
        add_score(bonus)
        burst(Vector2(px - cam, py - 40.0), accent(), 36, 360.0)
        game_over(true,
            "Aboard! %d tags, %d crane rides. Bonus +%d." % [
            tags_got, rides, bonus])

func _step(dt: float) -> void:
    coyote = maxf(0.0, coyote - dt)
    jump_buf = maxf(0.0, jump_buf - dt)
    var dir: int = (1 if held_right else 0) \
        - (1 if held_left else 0)
    if dir != 0:
        face = dir
        vx = move_toward(vx, float(dir) * RUN_MAX,
            (2600.0 if on_ground else 1700.0) * dt)
        if on_ground:
            run_phase += dt * 11.0
    else:
        vx = move_toward(vx, 0.0,
            (3000.0 if on_ground else 500.0) * dt)
    if jump_buf > 0.0 and (on_ground or coyote > 0.0):
        vy = JUMP_V
        on_ground = false
        ground_idx = -1
        coyote = 0.0
        jump_buf = 0.0
        squash_t = 0.16
        sfx("bounce", 1.15)
        burst(Vector2(px - cam, py + PLAYER_HH),
            Color(1, 1, 1, 0.8), 7, 150.0)
    vy = minf(vy + GRAV * dt, 1150.0)
    var prev_feet: float = py + PLAYER_HH
    px += vx * dt
    py += vy * dt
    px = clampf(px, 30.0, world_w - 40.0)
    var was_ground: bool = on_ground
    var prev_ground: int = ground_idx
    on_ground = false
    ground_idx = -1
    if vy >= -60.0:
        for i in platforms.size():
            var p: Dictionary = platforms[i]
            var top: float = float(p["y"])
            if px + PLAYER_HW * 0.72 < float(p["x"]) \
                    or px - PLAYER_HW * 0.72 \
                    > float(p["x"]) + float(p["w"]):
                continue
            var feet: float = py + PLAYER_HH
            # land when crossing the top, or keep standing on a
            # ride that is moving under us
            if feet >= top - 2.0 and prev_feet <= top + 26.0 \
                    and feet <= top + 44.0:
                py = top - PLAYER_HH
                if not was_ground and vy > 320.0:
                    squash_t = 0.18
                    burst(Vector2(px - cam, top),
                        Color(1, 1, 1, 0.7), 8, 160.0)
                vy = 0.0
                on_ground = true
                ground_idx = i
                if i != prev_ground and str(p["kind"]) != "dock" \
                        and str(p["kind"]) != "stack":
                    rides += 1
                    sfx("collect", 0.9)
                    if rides == 1:
                        msg = "Riding! Jump at the far end."
                        msg_t = 2.6
                break
    if on_ground:
        coyote = 0.11
    if py - PLAYER_HH > WATER_Y + 30.0:
        _fall_in_water()

func _fall_in_water() -> void:
    if finished:
        return
    hearts -= 1
    sfx("fail", 0.8)
    buzz(70)
    do_shake(7.0)
    burst(Vector2(px - cam, WATER_Y), accent2(), 30, 320.0)
    if hearts <= 0:
        finished = true
        game_over(false,
            "Three dunkings — the harbour wins this shift. "
            + "%d tags collected." % tags_got)
        return
    popup(_next_popup_pos(), "SPLASH! -1 heart",
        Color(0.65, 0.92, 1.0))
    msg = "Back to the last lamp. %d hearts left." % hearts
    msg_t = 2.6
    px = respawn_x
    py = respawn_y
    vx = 0.0
    vy = 0.0
    invuln_t = 1.2
    cam = clampf(px - W() * 0.38, 0.0,
        maxf(0.0, world_w - W()))

func _check_tags() -> void:
    for i in tags.size():
        var t: Dictionary = tags[i]
        if bool(t["taken"]):
            continue
        var dx: float = float(t["x"]) - px
        var dy: float = float(t["y"]) - py
        if dx * dx + dy * dy < 56.0 * 56.0:
            t["taken"] = true
            tags[i] = t
            tags_got += 1
            var pts: int = 120 if bool(t["gold"]) else 50
            add_score(pts)
            popup(_next_popup_pos(), "+%d tag" % pts,
                accent() if bool(t["gold"]) else accent2())
            sfx("collect", 1.25 if bool(t["gold"]) else 1.05)
            burst(Vector2(float(t["x"]) - cam, float(t["y"])),
                accent(), 16, 240.0)

func _check_flags() -> void:
    for i in flags.size():
        var f: Dictionary = flags[i]
        if bool(f["hit"]):
            continue
        if absf(px - float(f["x"])) < 46.0 \
                and absf(py + PLAYER_HH - float(f["y"])) < 80.0:
            f["hit"] = true
            flags[i] = f
            respawn_x = float(f["x"])
            respawn_y = float(f["y"]) - PLAYER_HH
            add_score(60)
            popup(_next_popup_pos(), "+60 checkpoint",
                Color(0.55, 1.0, 0.65))
            sfx("success", 1.1)
            burst(Vector2(px - cam, py - 50.0),
                Color(0.55, 1.0, 0.65), 18, 260.0)
            msg = "Checkpoint lamp lit."
            msg_t = 2.2

func hud_text() -> String:
    var hearts_s: String = ""
    for i in 3:
        hearts_s += "♥" if i < hearts else "♡"
    return "Lv%d %s ★%d" % [level, hearts_s, tags_got]

# ---------------------------------------------------------------- draw
func draw_game(c: Control) -> void:
    _draw_backdrop(c)
    _draw_cranes(c)
    for i in platforms.size():
        _draw_platform(c, i)
    _draw_goal(c)
    for i in flags.size():
        _draw_flag(c, i)
    for i in tags.size():
        _draw_tag(c, i)
    _draw_water(c)
    _draw_player(c)
    _draw_status(c)
    _draw_controls(c)

func _draw_backdrop(c: Control) -> void:
    var w: float = W()
    # dawn sun low over the water, parallax with the camera
    var sun_x: float = w * 0.78 - fmod(cam * 0.06, 240.0)
    c.draw_circle(Vector2(sun_x, 470), 74,
        Color(1.0, 0.72, 0.38, 0.35))
    c.draw_circle(Vector2(sun_x, 470), 52,
        Color(1.0, 0.82, 0.50, 0.95))
    # distant crane silhouettes
    var sil: Color = Color(0.16, 0.20, 0.38, 0.55)
    for i in 4:
        var bx: float = fmod(float(i) * 430.0 - cam * 0.25,
            w + 520.0) - 260.0
        c.draw_rect(Rect2(bx, 300, 16, 330), sil)
        c.draw_rect(Rect2(bx + 150, 300, 16, 330), sil)
        c.draw_rect(Rect2(bx - 30, 284, 260, 18), sil)
        c.draw_line(Vector2(bx + 8, 302), Vector2(bx + 158, 420),
            sil, 6.0, true)
        c.draw_line(Vector2(bx + 158, 302), Vector2(bx + 8, 420),
            sil, 6.0, true)
        c.draw_line(Vector2(bx + 110, 302), Vector2(bx + 110, 400),
            sil, 4.0, true)
        c.draw_rect(Rect2(bx + 74, 400, 72, 34), sil)
    # a moored ship silhouette on the horizon
    var ship_x: float = fmod(900.0 - cam * 0.16, w + 900.0) - 450.0
    var hull := PackedVector2Array([
        Vector2(ship_x, 612), Vector2(ship_x + 380, 612),
        Vector2(ship_x + 330, 648), Vector2(ship_x + 40, 648)])
    c.draw_polygon(hull,
        PackedColorArray([Color(0.14, 0.18, 0.34, 0.65)]))
    c.draw_rect(Rect2(ship_x + 60, 566, 90, 46),
        Color(0.14, 0.18, 0.34, 0.65))
    for i in 5:
        c.draw_rect(Rect2(ship_x + 170 + float(i) * 38, 580, 32,
            32), Color(0.14, 0.18, 0.34, 0.55))
    # gulls
    for i in 5:
        var gx: float = fmod(float(i) * 311.0 + time_alive * 26.0
            - cam * 0.35, w + 120.0) - 60.0
        var gy: float = 120.0 + float(i % 3) * 44.0 \
            + sin(time_alive * 2.0 + float(i)) * 8.0
        var flap: float = sin(time_alive * 9.0 + float(i) * 2.0) \
            * 7.0
        c.draw_line(Vector2(gx - 16, gy + flap), Vector2(gx, gy),
            Color(1, 1, 1, 0.8), 4.0, true)
        c.draw_line(Vector2(gx, gy), Vector2(gx + 16, gy + flap),
            Color(1, 1, 1, 0.8), 4.0, true)

func _draw_cranes(c: Control) -> void:
    # gantry frame + cables for every working ride
    for i in platforms.size():
        var p: Dictionary = platforms[i]
        var kind: String = str(p["kind"])
        if kind == "dock" or kind == "stack":
            continue
        var cxp: float = float(p["crane_x"]) - cam
        if cxp < -700.0 or cxp > W() + 700.0:
            continue
        var steel: Color = Color(0.20, 0.26, 0.42)
        var steel_lt: Color = Color(0.32, 0.40, 0.60)
        var jib_y: float = 128.0
        var reach: float = float(p["amp"]) \
            + float(p["w"]) * 0.5 + 130.0
        if kind == "lift":
            reach = 300.0
        # legs either side of the bay, lattice jib across the top
        for leg_x in [cxp - reach, cxp + reach]:
            c.draw_rect(Rect2(leg_x - 13, jib_y, 26,
                WATER_Y - jib_y), steel)
            c.draw_rect(Rect2(leg_x - 13, jib_y, 8,
                WATER_Y - jib_y), steel_lt)
            for rung in 7:
                var ry: float = jib_y + 56.0 + float(rung) * 68.0
                c.draw_line(Vector2(leg_x - 13, ry),
                    Vector2(leg_x + 13, ry + 34.0), steel_lt, 5.0, true)
        c.draw_rect(Rect2(cxp - reach - 26, jib_y - 24,
            reach * 2.0 + 52.0, 30), steel)
        c.draw_rect(Rect2(cxp - reach - 26, jib_y - 24,
            reach * 2.0 + 52.0, 9), accent())
        var truss_n: int = int(reach * 2.0 / 64.0)
        for t_i in truss_n:
            var tx: float = cxp - reach + float(t_i) * 64.0
            c.draw_line(Vector2(tx, jib_y + 6),
                Vector2(tx + 32.0, jib_y - 20), steel_lt, 5.0, true)
        # trolley above the load, cables down to it
        var load_cx: float = float(p["x"]) - cam \
            + float(p["w"]) * 0.5
        var trolley_x: float = load_cx if kind != "lift" else cxp
        rrect(c, Rect2(trolley_x - 34, jib_y - 6, 68, 34), 8,
            Color(0.95, 0.62, 0.18), Color(0.30, 0.20, 0.10), 3)
        c.draw_circle(Vector2(trolley_x - 18, jib_y + 32), 9,
            Color(0.16, 0.18, 0.26))
        c.draw_circle(Vector2(trolley_x + 18, jib_y + 32), 9,
            Color(0.16, 0.18, 0.26))
        var top_y: float = float(p["y"])
        var spread: float = float(p["w"]) * 0.36
        for sx in [-1.0, 1.0]:
            c.draw_line(Vector2(trolley_x + sx * 16.0, jib_y + 28),
                Vector2(load_cx + sx * spread, top_y),
                Color(0.12, 0.14, 0.22), 5.0, true)
        if kind == "hook":
            # the hook block itself, gripping the platform
            c.draw_circle(Vector2(load_cx, top_y - 16), 13,
                Color(0.95, 0.62, 0.18))
            c.draw_arc(Vector2(load_cx, top_y - 2), 12.0,
                PI * 0.9, PI * 2.15, 16,
                Color(0.30, 0.20, 0.10), 7.0, true)

func _draw_platform(c: Control, i: int) -> void:
    var p: Dictionary = platforms[i]
    var x: float = float(p["x"]) - cam
    var y: float = float(p["y"])
    var w: float = float(p["w"])
    var h: float = float(p["h"])
    if x + w < -60.0 or x > W() + 60.0:
        return
    var kind: String = str(p["kind"])
    var col: Color = p["col"]
    if kind == "dock":
        rrect(c, Rect2(x, y, w, h), 10, col)
        rrect(c, Rect2(x, y, w, 26), 10,
            Color(0.55, 0.48, 0.44))
        # deck planks + edge stripe + bollards
        var plank_x: float = x + 18.0
        while plank_x < x + w - 10.0:
            c.draw_line(Vector2(plank_x, y + 30),
                Vector2(plank_x, y + h - 8),
                Color(0, 0, 0, 0.16), 4.0, true)
            plank_x += 54.0
        var stripe_x: float = x + 8.0
        while stripe_x < x + w - 30.0:
            c.draw_line(Vector2(stripe_x, y + 20),
                Vector2(stripe_x + 22.0, y + 4),
                Color(1.0, 0.78, 0.25, 0.85), 7.0, true)
            stripe_x += 46.0
        for b_i in 3:
            var bx: float = x + 60.0 + float(b_i) * (w - 120.0) \
                / 2.0
            if bx > x + 30.0 and bx < x + w - 30.0:
                rrect(c, Rect2(bx - 13, y - 30, 26, 32), 8,
                    Color(0.18, 0.20, 0.30))
                rrect(c, Rect2(bx - 17, y - 38, 34, 14), 6,
                    Color(0.26, 0.30, 0.44))
    elif kind == "hook":
        rrect(c, Rect2(x, y, w, h), 10, col,
            Color(0.30, 0.20, 0.10), 3)
        rrect(c, Rect2(x, y, w, 9), 5, col.lightened(0.30))
        for rivet in 5:
            c.draw_circle(Vector2(x + 18.0 + float(rivet)
                * (w - 36.0) / 4.0, y + h - 8.0), 4.0,
                Color(0.30, 0.20, 0.10))
        # hanging warning stripes under the hook platform
        var sx2: float = x + 10.0
        while sx2 < x + w - 24.0:
            c.draw_line(Vector2(sx2, y + h - 3),
                Vector2(sx2 + 16.0, y + h - 15),
                Color(0.16, 0.14, 0.12, 0.8), 6.0, true)
            sx2 += 34.0
    else:
        _draw_container(c, x, y, w, h, col,
            kind == "lift" or kind == "ferry")

func _draw_container(c: Control, x: float, y: float, w: float,
        h: float, col: Color, lifted: bool) -> void:
    rrect(c, Rect2(x, y, w, h), 8, col, col.darkened(0.35), 3)
    rrect(c, Rect2(x, y, w, 12), 6, col.lightened(0.28))
    # corrugated ribs
    var rib_x: float = x + 16.0
    while rib_x < x + w - 12.0:
        c.draw_line(Vector2(rib_x, y + 14), Vector2(rib_x, y + h - 8),
            Color(0, 0, 0, 0.20), 6.0, true)
        c.draw_line(Vector2(rib_x + 5, y + 14),
            Vector2(rib_x + 5, y + h - 8),
            Color(1, 1, 1, 0.16), 3.0, true)
        rib_x += 30.0
    # corner castings + door frame at the right end
    for corner in [Vector2(x + 6, y + 6), Vector2(x + w - 22, y + 6),
            Vector2(x + 6, y + h - 22),
            Vector2(x + w - 22, y + h - 22)]:
        rrect(c, Rect2(corner, Vector2(16, 16)), 4,
            col.darkened(0.30))
    c.draw_rect(Rect2(x + w - 44, y + 12, 32, h - 24),
        Color(0, 0, 0, 0.18))
    c.draw_line(Vector2(x + w - 28, y + 12),
        Vector2(x + w - 28, y + h - 12),
        Color(0, 0, 0, 0.35), 4.0, true)
    if lifted:
        # lifting lugs the cables grip
        for sx in [-1.0, 1.0]:
            var lug_x: float = x + w * 0.5 + sx * w * 0.36
            rrect(c, Rect2(lug_x - 9, y - 14, 18, 16), 5,
                Color(0.20, 0.22, 0.32))

func _draw_goal(c: Control) -> void:
    var gx: float = goal_x - cam
    if gx < -420.0 or gx > W() + 420.0:
        return
    # the ship: hull wall, gangway ramp, lit doorway
    var hull_top: float = goal_y - 300.0
    rrect(c, Rect2(gx + 40, hull_top, 340, goal_y - hull_top + 170),
        18, Color(0.16, 0.24, 0.44), Color(0.10, 0.15, 0.30), 3)
    rrect(c, Rect2(gx + 40, hull_top, 340, 34), 14,
        Color(0.85, 0.32, 0.25))
    for row_i in 3:
        for col_i in 5:
            var lit: bool = (row_i + col_i) % 2 == 0
            rrect(c, Rect2(gx + 76 + float(col_i) * 58,
                hull_top + 58 + float(row_i) * 56, 34, 34), 8,
                Color(1.0, 0.85, 0.45) if lit
                else Color(0.30, 0.42, 0.66))
    dtext(c, "SS DAWN", Vector2(gx + 210, hull_top + 17), 26,
        Color.WHITE)
    # gangway from the dock up to the doorway
    var ramp := PackedVector2Array([
        Vector2(gx - 130, goal_y), Vector2(gx + 46, goal_y - 96),
        Vector2(gx + 46, goal_y - 70), Vector2(gx - 130,
        goal_y + 22)])
    c.draw_polygon(ramp,
        PackedColorArray([Color(0.55, 0.48, 0.44)]))
    c.draw_line(Vector2(gx - 130, goal_y - 34),
        Vector2(gx + 46, goal_y - 130),
        Color(0.85, 0.85, 0.90), 6.0, true)
    for post_i in 4:
        var t: float = float(post_i) / 3.0
        var post_base: Vector2 = Vector2(gx - 130, goal_y) \
            .lerp(Vector2(gx + 46, goal_y - 96), t)
        c.draw_line(post_base, post_base + Vector2(0, -34),
            Color(0.85, 0.85, 0.90), 5.0, true)
    # doorway glow at the top of the gangway
    var glow: float = 0.55 + 0.25 * sin(time_alive * 3.2)
    rrect(c, Rect2(gx + 46, goal_y - 196, 74, 104), 12,
        Color(1.0, 0.85, 0.45, glow), Color.WHITE, 3)
    c.draw_polygon(star_points(Vector2(gx + 83, goal_y - 238),
        24.0, 11.0), PackedColorArray([accent()]))
    dtext(c, "SHIP", Vector2(gx + 83, goal_y - 282), 30, accent())

func _draw_flag(c: Control, i: int) -> void:
    var f: Dictionary = flags[i]
    var x: float = float(f["x"]) - cam
    var y: float = float(f["y"])
    if x < -80.0 or x > W() + 80.0:
        return
    var hit: bool = bool(f["hit"])
    c.draw_line(Vector2(x, y), Vector2(x, y - 108),
        Color(0.20, 0.24, 0.36), 8.0, true)
    var wave: float = sin(time_alive * 6.0 + float(i)) * 5.0
    var flag_pts := PackedVector2Array([
        Vector2(x, y - 108), Vector2(x + 52, y - 96 + wave),
        Vector2(x, y - 78)])
    c.draw_polygon(flag_pts, PackedColorArray([
        Color(0.30, 0.90, 0.50) if hit
        else Color(0.75, 0.78, 0.85)]))
    # lamp head
    var lamp_col: Color = Color(1.0, 0.85, 0.45) if hit \
        else Color(0.55, 0.58, 0.66)
    if hit:
        c.draw_circle(Vector2(x, y - 122), 30,
            Color(1.0, 0.85, 0.45, 0.28))
    c.draw_circle(Vector2(x, y - 122), 14, lamp_col)
    c.draw_arc(Vector2(x, y - 122), 14.0, PI, TAU, 14,
        Color(0.20, 0.24, 0.36), 6.0, true)

func _draw_tag(c: Control, i: int) -> void:
    var t: Dictionary = tags[i]
    if bool(t["taken"]):
        return
    var x: float = float(t["x"]) - cam
    if x < -70.0 or x > W() + 70.0:
        return
    var y: float = float(t["y"]) \
        + sin(time_alive * 2.6 + float(t["phase"])) * 7.0
    var gold: bool = bool(t["gold"])
    var col: Color = accent() if gold else accent2()
    c.draw_circle(Vector2(x, y), 30.0, Color(col, 0.25))
    # cargo tag: rounded label with a string hole and star
    var tilt: float = sin(time_alive * 2.2 + float(t["phase"])) \
        * 0.16
    var pts := PackedVector2Array()
    for corner in [Vector2(-21, -26), Vector2(21, -26),
            Vector2(21, 26), Vector2(-21, 26)]:
        pts.append(Vector2(x, y) + corner.rotated(tilt))
    c.draw_polygon(pts, PackedColorArray([col]))
    var hole: Vector2 = Vector2(x, y) \
        + Vector2(0, -17).rotated(tilt)
    c.draw_circle(hole, 6.0, Color(0.16, 0.20, 0.34))
    c.draw_polygon(star_points(Vector2(x, y + 6), 14.0, 6.5),
        PackedColorArray([Color(1, 1, 1, 0.92)]))
    if gold:
        c.draw_arc(Vector2(x, y), 36.0, time_alive * 2.0,
            time_alive * 2.0 + PI * 1.3, 24,
            Color(accent(), 0.8), 5.0, true)

func _draw_water(c: Control) -> void:
    var w: float = W()
    c.draw_rect(Rect2(0, WATER_Y, w, H() - WATER_Y),
        Color(0.10, 0.36, 0.52, 0.92))
    c.draw_rect(Rect2(0, WATER_Y, w, 10),
        Color(0.45, 0.85, 0.90, 0.8))
    for row_i in 3:
        var wy: float = WATER_Y + 22.0 + float(row_i) * 20.0
        var off: float = fmod(time_alive * (30.0
            + float(row_i) * 14.0) + cam * 0.7, 92.0)
        var wx: float = -off
        while wx < w + 60.0:
            c.draw_arc(Vector2(wx, wy), 26.0, PI * 1.08,
                PI * 1.92, 14,
                Color(0.75, 0.95, 1.0, 0.55 - float(row_i) * 0.13),
                4.0, true)
            wx += 92.0
    # dawn glitter path
    for i in 16:
        var gx2: float = fmod(float(i) * 173.0 + cam * 0.4,
            w + 80.0) - 40.0
        var gy2: float = WATER_Y + 14.0 + float(i % 4) * 15.0
        var gl: float = 12.0 + float(i % 3) * 9.0
        c.draw_line(Vector2(gx2 - gl, gy2), Vector2(gx2 + gl, gy2),
            Color(1.0, 0.78, 0.45, 0.5), 4.0, true)

func _draw_player(c: Control) -> void:
    if invuln_t > 0.0 and int(time_alive * 12.0) % 2 == 0:
        return
    var x: float = px - cam
    var y: float = py
    var squash: float = 1.0
    if squash_t > 0.0:
        squash = 0.82 + (0.18 - squash_t) * 1.0
    var f: float = float(face)
    # shadow on the platform below
    if on_ground:
        c.draw_circle(Vector2(x, y + PLAYER_HH + 4), 22.0,
            Color(0, 0, 0, 0.25))
    var hip: Vector2 = Vector2(x, y + 8.0 * squash)
    var moving: bool = on_ground and absf(vx) > 40.0
    # legs
    for leg_i in 2:
        var swing: float = 0.0
        if moving:
            swing = sin(run_phase + float(leg_i) * PI) * 17.0
        elif not on_ground:
            swing = (14.0 if leg_i == 0 else -10.0) * f
        var foot: Vector2 = Vector2(x + swing * f,
            y + PLAYER_HH - (6.0 if moving
            and sin(run_phase + float(leg_i) * PI) > 0.4 else 0.0))
        c.draw_line(hip, foot, Color(0.16, 0.22, 0.42), 13.0, true)
        rrect(c, Rect2(foot + Vector2(-11, -6), Vector2(24, 11)),
            5, Color(0.24, 0.16, 0.12))
    # hi-vis vest torso
    var torso := Rect2(x - 19, y - 26.0 * squash, 38,
        40.0 * squash)
    rrect(c, torso, 13, Color(0.98, 0.55, 0.14),
        Color(0.55, 0.28, 0.06), 3)
    rrect(c, Rect2(x - 19, y - 12.0 * squash, 38, 9), 4,
        Color(0.92, 0.95, 0.55))
    rrect(c, Rect2(x - 19, y + 2.0 * squash, 38, 8), 4,
        Color(0.85, 0.88, 0.92))
    # arms pumping / raised on a ride
    for arm_i in 2:
        var shoulder: Vector2 = Vector2(x + f * 6.0,
            y - 18.0 * squash)
        var hand: Vector2
        if not on_ground:
            hand = shoulder + Vector2(f * (26.0
                - float(arm_i) * 40.0), -30.0)
        elif moving:
            hand = shoulder + Vector2(
                sin(run_phase + float(arm_i) * PI) * 16.0 * f,
                24.0)
        else:
            hand = shoulder + Vector2(f * 10.0, 26.0)
        c.draw_line(shoulder, hand, Color(0.98, 0.55, 0.14), 11.0, true)
        c.draw_circle(hand, 8.0, Color(0.98, 0.80, 0.62))
    # head with hard hat
    var head: Vector2 = Vector2(x + f * 3.0, y - 42.0 * squash)
    c.draw_circle(head, 17.0, Color(0.98, 0.80, 0.62))
    c.draw_circle(head + Vector2(f * 8.0, -2), 3.4,
        Color(0.16, 0.12, 0.10))
    c.draw_arc(head + Vector2(f * 5.0, 5.0), 6.5,
        0.1 * PI, 0.75 * PI, 10, Color(0.45, 0.26, 0.16), 3.0, true)
    c.draw_arc(head + Vector2(0, -4), 18.0, PI, TAU, 18,
        Color(1.0, 0.78, 0.20), 13.0, true)
    rrect(c, Rect2(head + Vector2(-23, -9), Vector2(46, 8)), 4,
        Color(1.0, 0.78, 0.20))
    rrect(c, Rect2(head + Vector2(-5, -27), Vector2(10, 12)), 4,
        Color(0.95, 0.62, 0.14))

func _draw_status(c: Control) -> void:
    var pill := Rect2(W() * 0.5 - 250.0, 92.0, 500.0, 56.0)
    rrect(c, pill, 26, Color(0, 0, 0, 0.48))
    var text: String = ""
    var col: Color = ink()
    if msg != "" and msg_t > 0.0:
        text = msg
    elif on_ground and ground_idx >= 0:
        var gp: Dictionary = platforms[ground_idx]
        var kind: String = str(gp["kind"])
        if kind == "lift":
            text = "Riding the hoist..."
            col = accent()
        elif kind == "hook":
            text = "Riding the hook..."
            col = accent()
        elif kind == "ferry":
            text = "Riding the container..."
            col = accent()
        else:
            text = "Ship %dm ahead · %ds" % [
                int((goal_x - px) / 50.0), int(ceil(time_left))]
    else:
        text = "Ship %dm ahead · %ds" % [
            int(maxf(0.0, goal_x - px) / 50.0),
            int(ceil(time_left))]
    var fs: int = 30 if text.length() <= 30 else 24
    dtext(c, text, Vector2(W() * 0.5, 120.0), fs, col)
    # progress rope along the top of the pill
    var prog: float = clampf(px / goal_x, 0.0, 1.0)
    rrect(c, Rect2(pill.position.x + 24, 140, pill.size.x - 48, 7),
        4, Color(1, 1, 1, 0.25))
    if prog > 0.01:
        rrect(c, Rect2(pill.position.x + 24, 140,
            (pill.size.x - 48.0) * prog, 7), 4, accent2())

func _draw_controls(c: Control) -> void:
    var lr: Rect2 = left_rect()
    var rr: Rect2 = right_rect()
    var jr: Rect2 = jump_rect()
    for pair in [[lr, "◀", held_left], [rr, "▶", held_right]]:
        var r: Rect2 = pair[0]
        var held: bool = bool(pair[2])
        rrect(c, Rect2(r.position + Vector2(0, 5), r.size), 26,
            Color(0, 0, 0, 0.25))
        rrect(c, r, 26,
            accent2().darkened(0.05) if held else panel_col(),
            Color(1, 1, 1, 0.40), 2)
        dtext(c, str(pair[1]), r.get_center() + Vector2(0, 2), 48,
            Color(0.05, 0.20, 0.20) if held else ink())
    rrect(c, Rect2(jr.position + Vector2(0, 5), jr.size), 28,
        Color(0, 0, 0, 0.25))
    rrect(c, jr, 28, accent(), Color(1, 1, 1, 0.45), 3)
    dtext(c, "JUMP", jr.get_center() + Vector2(0, -12), 38,
        Color(0.32, 0.20, 0.04))
    dtext(c, "▲", jr.get_center() + Vector2(0, 30), 34,
        Color(0.32, 0.20, 0.04))

# ---------------------------------------------------------------- bot
func _support_at(x: float, feet_y: float) -> int:
    for i in platforms.size():
        var p: Dictionary = platforms[i]
        if x >= float(p["x"]) - 6.0 \
                and x <= float(p["x"]) + float(p["w"]) + 6.0 \
                and absf(float(p["y"]) - feet_y) < 70.0:
            return i
    return -1

func _next_platform_right() -> int:
    var best: int = -1
    var best_x: float = 1e9
    for i in platforms.size():
        var p: Dictionary = platforms[i]
        if i == ground_idx:
            continue
        var right_edge: float = float(p["x"]) + float(p["w"])
        if right_edge > px + 30.0 and float(p["x"]) < best_x \
                and float(p["x"]) > px - 420.0:
            best = i
            best_x = float(p["x"])
    return best

func selftest_step(_i: int) -> void:
    # Play like a dockworker: run right, ride each crane load,
    # and jump the transfer when the next landing is in reach.
    # Wait at an edge while a ride is still travelling in, and
    # ride a hoist until it is level with the far dock.
    if finished:
        return
    if bot_wait > 0:
        bot_wait -= 1
        held_left = false
        held_right = false
        return
    held_left = false
    if not on_ground:
        held_right = true
        return
    var feet_y: float = py + PLAYER_HH
    var gp: Dictionary = platforms[ground_idx]
    var kind: String = str(gp["kind"])
    var ground_right: float = float(gp["x"]) + float(gp["w"])
    var nxt: int = _next_platform_right()
    if kind == "dock" or kind == "stack":
        var ahead: int = _support_at(px + 86.0, feet_y)
        if ahead >= 0:
            held_right = true
            return
        # at an edge: jump only if the next landing (or ride)
        # is close enough and not far above us; else wait
        if nxt >= 0:
            var np: Dictionary = platforms[nxt]
            var gap: float = float(np["x"]) - ground_right
            var rise: float = feet_y - float(np["y"])
            if gap < 210.0 and rise < 130.0:
                held_right = true
                jump_buf = 0.14
            else:
                held_right = px < ground_right - 56.0
        else:
            held_right = true
        return
    # on a ride: stay aboard until the far landing is in reach
    if nxt >= 0:
        var np2: Dictionary = platforms[nxt]
        var gap2: float = float(np2["x"]) - ground_right
        var rise2: float = feet_y - float(np2["y"])
        if gap2 < 190.0 and rise2 < 140.0:
            # run to the leading edge, then leap
            held_right = true
            if px > ground_right - 64.0:
                jump_buf = 0.14
            return
    # otherwise ride near the middle of the load
    var mid: float = float(gp["x"]) + float(gp["w"]) * 0.55
    held_right = px < mid - 10.0
    held_left = px > mid + 26.0

# Menu motif (extracted verbatim from core draw_menu_art, "harbourcrane" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, bob: float) -> void:
    center.y += 26
    # dawn harbour panel: gantry crane carrying the
    # worker on its hook, a container on the rise
    var hcr_panel := Rect2(center + Vector2(-196, -152),
        Vector2(392, 304))
    rrect(c, hcr_panel, 30, Color(0.16, 0.24, 0.44))
    # dawn glow and sun over the water
    c.draw_circle(center + Vector2(118, 66), 74.0,
        Color(1.0, 0.70, 0.36, 0.30))
    c.draw_circle(center + Vector2(118, 66), 48.0,
        Color(1.0, 0.82, 0.50))
    for hcr_cloud in 3:
        var hcr_cx: float = -140.0 \
            + float(hcr_cloud) * 118.0
        var hcr_cy: float = -118.0 \
            + float(hcr_cloud % 2) * 26.0
        c.draw_circle(center + Vector2(hcr_cx, hcr_cy),
            24.0, Color(1.0, 0.78, 0.62, 0.55))
        c.draw_circle(center + Vector2(hcr_cx + 30.0,
            hcr_cy + 6.0), 18.0,
            Color(1.0, 0.78, 0.62, 0.45))
    # distant ship silhouette
    var hcr_hull := PackedVector2Array([
        center + Vector2(52, 108),
        center + Vector2(196, 108),
        center + Vector2(172, 130),
        center + Vector2(76, 130)])
    c.draw_polygon(hcr_hull,
        PackedColorArray([Color(0.10, 0.15, 0.30, 0.8)]))
    rrect(c, Rect2(center + Vector2(84, 76),
        Vector2(46, 32)), 5, Color(0.10, 0.15, 0.30, 0.8))
    # water with dawn glitter
    rrect(c, Rect2(center + Vector2(-196, 112),
        Vector2(392, 40)), 16, Color(0.08, 0.34, 0.50))
    for hcr_glit in 7:
        var hcr_gx: float = -168.0 \
            + float(hcr_glit) * 52.0
        var hcr_gy: float = 124.0 \
            + float(hcr_glit % 3) * 10.0
        c.draw_line(center + Vector2(hcr_gx, hcr_gy),
            center + Vector2(hcr_gx + 26.0, hcr_gy),
            Color(1.0, 0.78, 0.45, 0.65), 4.0, true)
    # dock at the left with stacked containers
    rrect(c, Rect2(center + Vector2(-196, 84),
        Vector2(150, 68)), 10, Color(0.42, 0.36, 0.34))
    rrect(c, Rect2(center + Vector2(-196, 84),
        Vector2(150, 16)), 8, Color(0.56, 0.49, 0.45))
    rrect(c, Rect2(center + Vector2(-188, 34),
        Vector2(118, 50)), 7, Color(0.20, 0.50, 0.80),
        Color(0.12, 0.32, 0.54), 3)
    for hcr_rib in 4:
        var hcr_rx: float = -172.0 + float(hcr_rib) * 27.0
        c.draw_line(center + Vector2(hcr_rx, 40),
            center + Vector2(hcr_rx, 78),
            Color(0, 0, 0, 0.20), 5.0, true)
    # gantry legs and lattice jib
    var hcr_steel := Color(0.13, 0.18, 0.32)
    var hcr_steel_lt := Color(0.30, 0.38, 0.58)
    for hcr_leg in [-168.0, 168.0]:
        c.draw_rect(Rect2(center
            + Vector2(hcr_leg - 11.0, -104),
            Vector2(22, 216)), hcr_steel)
        for hcr_rung in 4:
            var hcr_ry: float = -72.0 \
                + float(hcr_rung) * 48.0
            c.draw_line(center
                + Vector2(hcr_leg - 11.0, hcr_ry),
                center + Vector2(hcr_leg + 11.0,
                hcr_ry + 24.0), hcr_steel_lt, 4.0, true)
    c.draw_rect(Rect2(center + Vector2(-196, -128),
        Vector2(392, 26)), hcr_steel)
    c.draw_rect(Rect2(center + Vector2(-196, -128),
        Vector2(392, 8)), accent())
    for hcr_truss in 6:
        var hcr_tx: float = -180.0 \
            + float(hcr_truss) * 62.0
        c.draw_line(center + Vector2(hcr_tx, -102),
            center + Vector2(hcr_tx + 31.0, -124),
            hcr_steel_lt, 4.0, true)
    # trolley travelling with the hook platform
    var hcr_sway: float = sin(time_alive * 1.4) * 26.0
    var hcr_hook: Vector2 = center \
        + Vector2(-16.0 + hcr_sway, 30.0 + bob * 0.5)
    rrect(c, Rect2(center + Vector2(
        -48.0 + hcr_sway, -108), Vector2(64, 30)), 8,
        Color(0.95, 0.62, 0.18),
        Color(0.30, 0.20, 0.10), 3)
    c.draw_circle(center + Vector2(
        -32.0 + hcr_sway, -72), 8.0, hcr_steel)
    c.draw_circle(center + Vector2(
        0.0 + hcr_sway, -72), 8.0, hcr_steel)
    for hcr_sx in [-1.0, 1.0]:
        c.draw_line(center + Vector2(
            -16.0 + hcr_sway + hcr_sx * 15.0, -78),
            hcr_hook + Vector2(hcr_sx * 52.0, 0),
            Color(0.08, 0.10, 0.18), 5.0, true)
    c.draw_circle(hcr_hook + Vector2(0, -14), 12.0,
        Color(0.95, 0.62, 0.18))
    c.draw_arc(hcr_hook + Vector2(0, -2), 11.0,
        PI * 0.9, PI * 2.15, 16,
        Color(0.30, 0.20, 0.10), 6.0, true)
    # hook platform with the worker riding it
    rrect(c, Rect2(hcr_hook + Vector2(-72, 0),
        Vector2(144, 24)), 9, Color(0.95, 0.62, 0.18),
        Color(0.30, 0.20, 0.10), 3)
    rrect(c, Rect2(hcr_hook + Vector2(-72, 0),
        Vector2(144, 8)), 4, Color(1.0, 0.78, 0.38))
    var hcr_man: Vector2 = hcr_hook + Vector2(-6, 0)
    c.draw_line(hcr_man + Vector2(-4, -26),
        hcr_man + Vector2(-13, 0),
        Color(0.16, 0.22, 0.42), 11.0, true)
    c.draw_line(hcr_man + Vector2(4, -26),
        hcr_man + Vector2(14, 0),
        Color(0.16, 0.22, 0.42), 11.0, true)
    rrect(c, Rect2(hcr_man + Vector2(-17, -58),
        Vector2(34, 36)), 11, Color(0.98, 0.55, 0.14),
        Color(0.55, 0.28, 0.06), 3)
    rrect(c, Rect2(hcr_man + Vector2(-17, -44),
        Vector2(34, 8)), 4, Color(0.92, 0.95, 0.55))
    c.draw_line(hcr_man + Vector2(8, -50),
        hcr_man + Vector2(34, -72),
        Color(0.98, 0.55, 0.14), 10.0, true)
    c.draw_circle(hcr_man + Vector2(34, -72), 7.0,
        Color(0.98, 0.80, 0.62))
    c.draw_line(hcr_man + Vector2(-8, -50),
        hcr_man + Vector2(-26, -28),
        Color(0.98, 0.55, 0.14), 10.0, true)
    var hcr_head: Vector2 = hcr_man + Vector2(2, -72)
    c.draw_circle(hcr_head, 15.0,
        Color(0.98, 0.80, 0.62))
    c.draw_circle(hcr_head + Vector2(7, -2), 3.0,
        Color(0.16, 0.12, 0.10))
    c.draw_arc(hcr_head + Vector2(0, -4), 16.0, PI, TAU,
        18, Color(1.0, 0.78, 0.20), 12.0, true)
    rrect(c, Rect2(hcr_head + Vector2(-21, -9),
        Vector2(42, 7)), 4, Color(1.0, 0.78, 0.20))
    # a container rising on the right, cables taut
    var hcr_lift: Vector2 = center + Vector2(96, -6) \
        + Vector2(0, sin(time_alive * 1.1) * 9.0)
    for hcr_sx2 in [-1.0, 1.0]:
        c.draw_line(center + Vector2(
            96.0 + hcr_sx2 * 14.0, -102),
            hcr_lift + Vector2(hcr_sx2 * 44.0, 0),
            Color(0.08, 0.10, 0.18), 5.0, true)
    rrect(c, Rect2(center + Vector2(70, -112),
        Vector2(52, 24)), 7, Color(0.95, 0.62, 0.18),
        Color(0.30, 0.20, 0.10), 3)
    rrect(c, Rect2(hcr_lift + Vector2(-62, 0),
        Vector2(124, 52)), 7, Color(0.85, 0.32, 0.25),
        Color(0.55, 0.18, 0.14), 3)
    rrect(c, Rect2(hcr_lift + Vector2(-62, 0),
        Vector2(124, 11)), 5, Color(0.95, 0.48, 0.38))
    for hcr_rib2 in 4:
        var hcr_rx2: float = -42.0 \
            + float(hcr_rib2) * 28.0
        c.draw_line(hcr_lift + Vector2(hcr_rx2, 13),
            hcr_lift + Vector2(hcr_rx2, 45),
            Color(0, 0, 0, 0.20), 5.0, true)
    # golden cargo tag and a gull
    c.draw_polygon(star_points(
        center + Vector2(-118, -34), 17.0, 8.0),
        PackedColorArray([accent()]))
    var hcr_flap: float = sin(time_alive * 9.0) * 6.0
    var hcr_gull: Vector2 = center + Vector2(150, -66)
    c.draw_line(hcr_gull + Vector2(-15, hcr_flap),
        hcr_gull, Color(1, 1, 1, 0.9), 4.0, true)
    c.draw_line(hcr_gull,
        hcr_gull + Vector2(15, hcr_flap),
        Color(1, 1, 1, 0.9), 4.0, true)
    rrect(c, hcr_panel, 30, Color(0, 0, 0, 0),
        Color(0.20, 0.34, 0.56), 8)
