# Firefly Hollow Platformer — cross the night hollow to the
# lantern tree. Twist: tap anywhere in reach and a swarm of
# fireflies gathers into a temporary platform at that spot.
# Only three firefly platforms can burn at once — placing a
# fourth makes the oldest fade — and each one burns out after
# a few seconds, blinking before it goes. Wide gaps and high
# ledges are crossed by chaining your own glowing steps.
extends "res://scripts/core.gd"

const GRAV := 1750.0
const RUN_MAX := 320.0
const JUMP_V := -810.0
const PLAYER_R := 24.0
const MAX_STEPS := 3
const STEP_W := 152.0
const REACH := 545.0

var plats: Array = []     # {id,x,w,y,kind,cp,visited,age,life,phase}
var dews: Array = []      # {x,y,taken,gold,phase}
var px: float = 170.0
var py: float = 500.0
var vx: float = 0.0
var vy: float = 0.0
var on_ground: bool = true
var ground_plat: Dictionary = {}
var held_left: bool = false
var held_right: bool = false
var hearts: int = 3
var dew_got: int = 0
var steps_made: int = 0
var cam: float = 0.0
var world_w: float = 6400.0
var door_x: float = 6000.0
var respawn_x: float = 170.0
var respawn_y: float = 530.0
var game_t: float = 0.0
var finished: bool = false
var invuln_t: float = 0.0
var popup_row: int = 0
var popup_side: int = 1
var msg_cd: float = 0.0
var face: int = 1
var run_phase: float = 0.0
var squash_t: float = 0.0
var next_id: int = 1
var last_place_t: float = -10.0
var place_flash_t: float = 0.0
var place_flash_pos: Vector2 = Vector2.ZERO

func game_config() -> Dictionary:
    return {
        "title": "Firefly Hollow Platformer",
        "subtitle": "Tap fireflies into steps.",
        "howto": "Cross the firefly hollow to the lantern tree, gathering dew drops on the way. Run with the arrow buttons and tap JUMP to leap.\n\nTap anywhere within reach and fireflies gather into a glowing platform at that spot — tap mid-air to build your own steps across wide gaps and up to high ledges. Only three firefly platforms can burn at once: placing a fourth makes the oldest fade, shown by the pips above each step. Every step also burns out after a few seconds and blinks before it goes, so keep moving.\n\nMushroom flags are checkpoints. Falling into the dark costs one of three hearts.",
        "hint": "Tap mid-air: firefly step!",
        "motif": "fireflyhollow", "has_levels": true,
        "bg_top": Color(0.05, 0.10, 0.28),
        "bg_bot": Color(0.10, 0.32, 0.34),
        "accent": Color(1.0, 0.85, 0.35),
        "accent2": Color(0.35, 0.95, 0.70),
        "ink": Color(1.0, 1.0, 1.0),
        "panel": Color(0.06, 0.14, 0.24, 0.94), }

func hash01(n: float) -> float:
    var v: float = sin(n * 12.9898) * 43758.5453
    return v - floor(v)

func left_rect() -> Rect2:
    return Rect2(22.0, H() - 128.0, 118.0, 104.0)

func right_rect() -> Rect2:
    return Rect2(156.0, H() - 128.0, 118.0, 104.0)

func jump_rect() -> Rect2:
    return Rect2(W() - 196.0, H() - 128.0, 174.0, 104.0)

func next_popup_pos() -> Vector2:
    popup_row = 1 - popup_row
    popup_side = -popup_side
    var y: float = 202.0 + float(popup_row) * 62.0
    var x: float = clampf(W() * 0.5 + float(popup_side) * 130.0,
        200.0, W() - 200.0)
    return Vector2(x, y)

func add_plat(x: float, w: float, y: float,
        cp: bool = false) -> void:
    plats.append({"id": next_id, "x": x, "w": w, "y": y,
        "kind": "solid", "cp": cp, "visited": false,
        "age": 0.0, "life": 0.0, "phase": hash01(x * 0.31) * TAU,
        "landed": true})
    next_id += 1

func add_dew(x: float, y: float, gold: bool = false) -> void:
    dews.append({"x": x, "y": y, "taken": false,
        "gold": gold, "phase": hash01(x * 0.43) * TAU})

func step_life() -> float:
    var lv: int = mini(level, 10)
    return maxf(4.6, 6.6 - float(lv - 1) * 0.22)

# ---------------------------------------------------------------- setup
func reset_game() -> void:
    plats.clear()
    dews.clear()
    next_id = 1
    hearts = 3
    dew_got = 0
    steps_made = 0
    game_t = 0.0
    finished = false
    invuln_t = 0.0
    msg_cd = 0.0
    last_place_t = -10.0
    place_flash_t = 0.0
    vx = 0.0
    vy = 0.0
    held_left = false
    held_right = false
    face = 1
    popup_row = 0
    popup_side = 1
    var lv: int = mini(level, 10)
    var extra: float = float(lv - 1) * 7.0
    var x: float = 0.0
    # start branch; the first gap is far too wide to jump
    add_plat(x, 620.0, 530.0, true)
    add_dew(360.0, 452.0)
    add_dew(540.0, 452.0)
    x += 620.0 + 455.0 + extra
    add_dew(x - 228.0, 398.0)
    add_plat(x, 430.0, 498.0, true)
    add_dew(x + 215.0, 420.0)
    # a two-step gap
    x += 430.0 + 625.0 + extra
    add_dew(x - 420.0, 392.0)
    add_dew(x - 205.0, 392.0, true)
    add_plat(x, 460.0, 468.0, true)
    # high ledge: stack steps upward
    x += 460.0 + 320.0
    add_dew(x - 160.0, 300.0)
    add_plat(x, 470.0, 302.0, true)
    add_dew(x + 235.0, 224.0)
    # long drop gap, then a three-step crossing
    x += 470.0 + 520.0 + extra
    add_dew(x - 260.0, 356.0)
    add_plat(x, 440.0, 458.0, true)
    x += 440.0 + 715.0 + extra
    add_dew(x - 530.0, 380.0)
    add_dew(x - 330.0, 380.0)
    add_dew(x - 150.0, 380.0, true)
    add_plat(x, 470.0, 430.0, true)
    # last wide gap to the lantern tree
    x += 470.0 + 500.0 + extra
    add_dew(x - 250.0, 392.0)
    add_plat(x, 780.0, 472.0, true)
    add_dew(x + 210.0, 394.0)
    door_x = x + 580.0
    world_w = x + 780.0 + 160.0
    px = 170.0
    py = 530.0 - PLAYER_R
    respawn_x = 170.0
    respawn_y = 530.0
    on_ground = true
    ground_plat = plats[0]
    ground_plat["visited"] = true
    cam = 0.0

# ---------------------------------------------------------------- input
func press(pos: Vector2) -> void:
    if finished:
        return
    if jump_rect().has_point(pos):
        do_jump()
    elif left_rect().has_point(pos):
        held_left = true
    elif right_rect().has_point(pos):
        held_right = true
    else:
        # anywhere else: fireflies gather at the tap
        place_step(Vector2(pos.x + cam, pos.y))

func release(pos: Vector2) -> void:
    if left_rect().has_point(pos):
        held_left = false
    if right_rect().has_point(pos):
        held_right = false

func drag(_pos: Vector2, _rel: Vector2) -> void:
    pass

func do_jump() -> void:
    if finished or not on_ground:
        return
    on_ground = false
    ground_plat = {}
    vy = JUMP_V
    sfx("bounce", 1.12)
    burst(Vector2(px - cam, py + PLAYER_R),
        Color(0.65, 0.95, 0.70, 0.85), 8, 140.0)

func firefly_steps() -> Array:
    var out: Array = []
    for i in plats.size():
        var p: Dictionary = plats[i]
        if str(p["kind"]) == "firefly":
            out.append(p)
    return out

func place_step(world_pos: Vector2) -> void:
    if finished:
        return
    var target: Vector2 = world_pos
    var centre := Vector2(px, py)
    var offset: Vector2 = target - centre
    if offset.length() > REACH:
        target = centre + offset.normalized() * REACH
        if msg_cd <= 0.0:
            msg_cd = 1.0
            popup(next_popup_pos(), "AT REACH LIMIT",
                Color(1.0, 0.88, 0.55))
    target.x = clampf(target.x, 90.0, world_w - 90.0)
    target.y = clampf(target.y, 150.0, 628.0)
    # three at a time: the oldest fades for the fourth
    var steps: Array = firefly_steps()
    if steps.size() >= MAX_STEPS:
        var oldest: Dictionary = steps[0]
        var oc := Vector2(float(oldest["x"])
            + float(oldest["w"]) * 0.5, float(oldest["y"]))
        burst(Vector2(oc.x - cam, oc.y),
            Color(1.0, 0.85, 0.40), 16, 200.0)
        if on_ground and not ground_plat.is_empty() \
                and int(ground_plat["id"]) == int(oldest["id"]):
            on_ground = false
            ground_plat = {}
            vy = 40.0
            popup(next_popup_pos(), "OLDEST FADED!",
                Color(1.0, 0.80, 0.45))
        plats.erase(oldest)
    plats.append({"id": next_id, "x": target.x - STEP_W * 0.5,
        "w": STEP_W, "y": target.y, "kind": "firefly",
        "cp": false, "visited": false, "age": 0.0,
        "life": step_life(), "phase": hash01(float(next_id)
        * 7.31) * TAU, "landed": false})
    next_id += 1
    steps_made += 1
    last_place_t = game_t
    place_flash_t = 0.35
    place_flash_pos = target
    burst(Vector2(target.x - cam, target.y),
        Color(1.0, 0.88, 0.45), 18, 220.0)
    sfx("pop", 1.35)
    buzz(16)

# ---------------------------------------------------------------- tick
func tick_game(delta: float) -> void:
    if finished:
        return
    game_t += delta
    invuln_t = maxf(0.0, invuln_t - delta)
    msg_cd = maxf(0.0, msg_cd - delta)
    squash_t = maxf(0.0, squash_t - delta)
    place_flash_t = maxf(0.0, place_flash_t - delta)
    tick_steps(delta)
    var steps: int = maxi(1, int(ceil(delta / (1.0 / 60.0))))
    var dt: float = delta / float(steps)
    for s in steps:
        step_physics(dt)
        if finished:
            return
    var target_cam: float = clampf(px - W() * 0.38, 0.0,
        maxf(0.0, world_w - W()))
    cam = lerpf(cam, target_cam, minf(1.0, delta * 5.0))
    check_dews()
    check_door()

func tick_steps(delta: float) -> void:
    var i: int = plats.size() - 1
    while i >= 0:
        var p: Dictionary = plats[i]
        if str(p["kind"]) == "firefly":
            p["age"] = float(p["age"]) + delta
            if float(p["age"]) >= float(p["life"]):
                var pc := Vector2(float(p["x"])
                    + float(p["w"]) * 0.5, float(p["y"]))
                burst(Vector2(pc.x - cam, pc.y),
                    Color(1.0, 0.85, 0.40, 0.9), 14, 180.0)
                if on_ground and not ground_plat.is_empty() \
                        and int(ground_plat["id"]) == int(p["id"]):
                    on_ground = false
                    ground_plat = {}
                    vy = 40.0
                    popup(next_popup_pos(), "STEP BURNED OUT!",
                        Color(1.0, 0.80, 0.45))
                    sfx("fail", 1.2)
                plats.remove_at(i)
        i -= 1

func support_under() -> Dictionary:
    var feet: float = py + PLAYER_R
    var best: Dictionary = {}
    var best_d: float = 1.0e9
    for i in plats.size():
        var p: Dictionary = plats[i]
        if px < float(p["x"]) - 6.0 \
                or px > float(p["x"]) + float(p["w"]) + 6.0:
            continue
        var d: float = absf(float(p["y"]) - feet)
        if d < 48.0 and d < best_d:
            best_d = d
            best = p
    return best

func step_physics(dt: float) -> void:
    var dir: int = (1 if held_right else 0) \
        - (1 if held_left else 0)
    if dir != 0:
        face = dir
    if on_ground:
        if dir != 0:
            vx = move_toward(vx, float(dir) * RUN_MAX,
                2400.0 * dt)
        else:
            vx = move_toward(vx, 0.0, 2800.0 * dt)
        px += vx * dt
        run_phase += absf(vx) * dt * 0.045
        if px < 46.0:
            px = 46.0
            vx = maxf(vx, 0.0)
        var sup: Dictionary = support_under()
        if sup.is_empty():
            on_ground = false
            ground_plat = {}
            vy = 0.0
        else:
            var changed: bool = ground_plat.is_empty() \
                or int(sup["id"]) != int(ground_plat["id"])
            ground_plat = sup
            py = float(sup["y"]) - PLAYER_R
            vy = 0.0
            if changed:
                land_on(sup, false)
    else:
        var prev_feet: float = py + PLAYER_R
        vy = minf(vy + GRAV * dt, 1050.0)
        if dir != 0:
            vx = clampf(vx + float(dir) * 380.0 * dt,
                -430.0, 430.0)
        else:
            vx = move_toward(vx, 0.0, 260.0 * dt)
        px += vx * dt
        py += vy * dt
        if absf(vx) > 40.0:
            face = 1 if vx > 0.0 else -1
        if px < 46.0:
            px = 46.0
            vx = maxf(vx, 0.0)
        if vy >= 0.0:
            var feet: float = py + PLAYER_R
            var best: Dictionary = {}
            var best_top: float = 1.0e9
            for i in plats.size():
                var p: Dictionary = plats[i]
                if px < float(p["x"]) - 8.0 \
                        or px > float(p["x"]) + float(p["w"]) + 8.0:
                    continue
                var top: float = float(p["y"])
                if prev_feet <= top + 54.0 and feet >= top - 4.0 \
                        and feet <= top + 68.0 and top < best_top:
                    best_top = top
                    best = p
            if not best.is_empty():
                land_on(best, true)
                return
        if py > 706.0:
            fall_to_dark()

func land_on(p: Dictionary, with_fx: bool) -> void:
    var was_air: bool = not on_ground
    on_ground = true
    ground_plat = p
    py = float(p["y"]) - PLAYER_R
    vy = 0.0
    vx = clampf(vx, -RUN_MAX, RUN_MAX)
    if with_fx and was_air:
        squash_t = 0.16
        burst(Vector2(px - cam, py + PLAYER_R),
            Color(0.70, 0.95, 0.75, 0.85), 9, 150.0)
        sfx("tap", 0.95)
    if str(p["kind"]) == "firefly" and not bool(p["landed"]):
        p["landed"] = true
        add_score(5, next_popup_pos(), Color(1.0, 0.88, 0.45))
        sfx("collect", 1.3)
    if bool(p["cp"]) and not bool(p["visited"]):
        p["visited"] = true
        respawn_x = float(p["x"]) + 90.0
        respawn_y = float(p["y"])
        popup(next_popup_pos(), "CHECKPOINT",
            Color(0.55, 0.98, 0.78))
        add_score(25, next_popup_pos(), Color(0.55, 0.98, 0.78))
        sfx("success", 1.05)

func fall_to_dark() -> void:
    if finished or invuln_t > 0.0:
        return
    hearts -= 1
    do_shake(10.0)
    buzz(75)
    sfx("hit", 0.75)
    burst(Vector2(px - cam, 668.0), Color(0.45, 0.85, 0.70),
        22, 280.0)
    if hearts <= 0:
        finished = true
        game_over(false,
            "The hollow goes dark. Dew %d, steps lit %d."
            % [dew_got, steps_made])
        return
    popup(next_popup_pos(),
        "INTO THE DARK! %d hearts left" % hearts,
        Color(1.0, 0.72, 0.55))
    # clear lit steps so the retry starts clean
    var i: int = plats.size() - 1
    while i >= 0:
        var p: Dictionary = plats[i]
        if str(p["kind"]) == "firefly":
            plats.remove_at(i)
        i -= 1
    px = respawn_x
    py = respawn_y - PLAYER_R
    vx = 0.0
    vy = 0.0
    on_ground = true
    ground_plat = support_under()
    held_left = false
    held_right = false
    invuln_t = 1.2
    cam = clampf(px - W() * 0.38, 0.0,
        maxf(0.0, world_w - W()))

func check_dews() -> void:
    for i in dews.size():
        var d: Dictionary = dews[i]
        if bool(d["taken"]):
            continue
        var p := Vector2(float(d["x"]),
            float(d["y"]) + sin(game_t * 2.6
            + float(d["phase"])) * 7.0)
        if Vector2(px, py).distance_to(p) < 60.0:
            d["taken"] = true
            dew_got += 1
            var gold: bool = bool(d["gold"])
            if gold:
                popup(next_popup_pos(), "GOLDEN DEW!",
                    Color(1.0, 0.88, 0.45))
            add_score(75 if gold else 25, next_popup_pos(),
                Color(0.65, 0.95, 1.0) if not gold
                else Color(1.0, 0.88, 0.45))
            burst(Vector2(p.x - cam, p.y),
                Color(0.65, 0.95, 1.0), 15, 230.0)
            sfx("collect", 1.0 + float(dew_got % 8) * 0.05)

func check_door() -> void:
    if finished or not on_ground:
        return
    if px >= door_x - 26.0:
        finished = true
        var bonus: int = 250 + hearts * 100 + dew_got * 15
        add_score(bonus, next_popup_pos(),
            Color(1.0, 0.88, 0.45))
        burst(Vector2(px - cam, py - 90.0), accent(), 34, 340.0)
        burst(Vector2(px - cam - 90.0, py - 140.0),
            accent2(), 22, 280.0)
        game_over(true,
            "Lantern tree reached! Dew %d of %d, steps lit %d."
            % [dew_got, dews.size(), steps_made])

func hud_text() -> String:
    var hearts_s: String = ""
    for i in 3:
        hearts_s += ("♥" if i < hearts else "♡")
    return "%s Dew %d ·%d/3" % [hearts_s, dew_got,
        firefly_steps().size()]

# ---------------------------------------------------------------- drawing
func ellipse_pts(centre: Vector2, rx: float, ry: float) -> PackedVector2Array:
    var pts := PackedVector2Array()
    for i in 26:
        var a: float = float(i) / 26.0 * TAU
        pts.append(centre + Vector2(cos(a) * rx, sin(a) * ry))
    return pts

func draw_game(c: Control) -> void:
    draw_backdrop(c)
    for i in plats.size():
        var p: Dictionary = plats[i]
        if str(p["kind"]) == "solid":
            draw_branch(c, p)
    draw_door(c)
    var steps: Array = firefly_steps()
    for i in steps.size():
        var sp: Dictionary = steps[i]
        draw_step(c, sp, i)
    if place_flash_t > 0.0:
        var fp := Vector2(place_flash_pos.x - cam,
            place_flash_pos.y)
        var fr: float = 30.0 + (0.35 - place_flash_t) * 190.0
        c.draw_arc(fp, fr, 0, TAU, 36,
            Color(1.0, 0.88, 0.45, place_flash_t * 1.8), 4.0, true)
    for i in dews.size():
        var d: Dictionary = dews[i]
        if bool(d["taken"]):
            continue
        var p2 := Vector2(float(d["x"]) - cam,
            float(d["y"]) + sin(game_t * 2.6
            + float(d["phase"])) * 7.0)
        if p2.x > -60.0 and p2.x < W() + 60.0:
            draw_dew(c, p2, bool(d["gold"]))
    draw_fox(c)
    draw_status(c)
    draw_controls(c)
    if door_x - cam > W() - 40.0:
        var ap := Vector2(W() - 56.0, 196.0
            + sin(game_t * 5.0) * 7.0)
        c.draw_circle(ap, 34.0, Color(accent(), 0.35))
        c.draw_polygon(PackedVector2Array([ap + Vector2(-14, -30),
            ap + Vector2(-14, 30), ap + Vector2(20, 0)]),
            PackedColorArray([accent()]))

func draw_backdrop(c: Control) -> void:
    var w: float = W()
    var h: float = H()
    # moon and halo
    var moon := Vector2(w * 0.82 - fmod(cam * 0.02, 120.0), 116.0)
    c.draw_circle(moon, 92.0, Color(0.85, 0.92, 1.0, 0.16))
    c.draw_circle(moon, 54.0, Color(0.94, 0.97, 1.0))
    c.draw_circle(moon + Vector2(-16, -10), 11.0,
        Color(0.80, 0.86, 0.95))
    c.draw_circle(moon + Vector2(14, 16), 8.0,
        Color(0.80, 0.86, 0.95))
    c.draw_circle(moon + Vector2(20, -20), 6.0,
        Color(0.84, 0.90, 0.97))
    # stars, two parallax depths
    for layer in 2:
        var par: float = 0.05 + float(layer) * 0.07
        for i in 34:
            var sx: float = fmod(hash01(float(i * 17 + layer * 61))
                * (w + 200.0) - cam * par, w + 200.0)
            if sx < 0.0:
                sx += w + 200.0
            sx -= 100.0
            var sy: float = 40.0 + hash01(float(i * 23
                + layer * 37)) * 330.0
            var tw: float = 0.45 + 0.55 * absf(sin(game_t * 1.8
                + float(i) * 1.7))
            c.draw_circle(Vector2(sx, sy),
                2.2 + float(layer) * 1.1,
                Color(1, 1, 1, 0.55 * tw))
    # far tree line
    for i in 10:
        var tx: float = fmod(float(i) * 300.0 - cam * 0.22,
            w + 600.0)
        if tx < 0.0:
            tx += w + 600.0
        tx -= 300.0
        var th: float = 300.0 + hash01(float(i * 13 + 4)) * 170.0
        c.draw_polygon(PackedVector2Array([
            Vector2(tx - 16, 668), Vector2(tx - 7, 668 - th),
            Vector2(tx + 7, 668 - th), Vector2(tx + 16, 668)]),
            PackedColorArray([Color(0.05, 0.16, 0.20, 0.85)]))
        for k in 3:
            var cy2: float = 668.0 - th + float(k) * 54.0
            var cr: float = 74.0 - float(k) * 13.0
            c.draw_circle(Vector2(tx, cy2), cr,
                Color(0.06, 0.20, 0.22, 0.85))
            c.draw_circle(Vector2(tx + cr * 0.6, cy2 + 22.0),
                cr * 0.66, Color(0.06, 0.20, 0.22, 0.85))
    # nearer hollow trees with lit knotholes
    for i in 6:
        var tx2: float = fmod(float(i) * 520.0 + 190.0
            - cam * 0.45, w + 1040.0)
        if tx2 < 0.0:
            tx2 += w + 1040.0
        tx2 -= 520.0
        var th2: float = 380.0 + hash01(float(i * 19 + 8)) * 130.0
        c.draw_polygon(PackedVector2Array([
            Vector2(tx2 - 30, 680), Vector2(tx2 - 13, 680 - th2),
            Vector2(tx2 + 13, 680 - th2), Vector2(tx2 + 30, 680)]),
            PackedColorArray([Color(0.08, 0.13, 0.16, 0.95)]))
        for k in 3:
            var cy3: float = 680.0 - th2 + float(k) * 62.0
            var cr2: float = 92.0 - float(k) * 16.0
            c.draw_circle(Vector2(tx2, cy3), cr2,
                Color(0.07, 0.24, 0.24, 0.95))
            c.draw_circle(Vector2(tx2 - cr2 * 0.62, cy3 + 26.0),
                cr2 * 0.62, Color(0.07, 0.24, 0.24, 0.95))
        var knot := Vector2(tx2, 680.0 - th2 * 0.42)
        c.draw_circle(knot, 17.0, Color(1.0, 0.80, 0.35, 0.28))
        c.draw_circle(knot, 9.0, Color(1.0, 0.82, 0.40, 0.85))
    # ambient fireflies drifting through the hollow
    for i in 26:
        var seed: float = float(i * 31 + 7)
        var fx: float = fmod(hash01(seed) * (w + 160.0)
            - cam * 0.6 + sin(game_t * 0.7 + seed) * 36.0,
            w + 160.0)
        if fx < 0.0:
            fx += w + 160.0
        fx -= 80.0
        var fy: float = 190.0 + hash01(seed + 3.0) * 430.0 \
            + cos(game_t * 0.9 + seed * 1.3) * 22.0
        var glow: float = 0.35 + 0.65 * pow(
            0.5 + 0.5 * sin(game_t * 2.2 + seed * 2.1), 2.0)
        c.draw_circle(Vector2(fx, fy), 11.0,
            Color(1.0, 0.88, 0.45, 0.16 * glow))
        c.draw_circle(Vector2(fx, fy), 3.4,
            Color(1.0, 0.90, 0.50, 0.95 * glow))
    # the dark below
    rrect(c, Rect2(-10, 668, w + 20, h - 658), 16,
        Color(0.03, 0.09, 0.12))
    for i in 12:
        var gx: float = fmod(float(i) * 190.0 - cam * 0.9,
            w + 380.0)
        if gx < 0.0:
            gx += w + 380.0
        gx -= 190.0
        c.draw_circle(Vector2(gx, 678.0), 34.0,
            Color(0.05, 0.17, 0.18))
        # glowing mushrooms on the hollow floor
        if i % 2 == 0:
            var mp := Vector2(gx + 62.0, 676.0)
            c.draw_line(mp, mp + Vector2(0, -20),
                Color(0.85, 0.90, 0.85), 8.0, true)
            c.draw_polygon(ellipse_pts(mp + Vector2(0, -24),
                22.0, 12.0),
                PackedColorArray([Color(0.25, 0.85, 0.72, 0.9)]))
            c.draw_circle(mp + Vector2(0, -24), 30.0,
                Color(0.35, 0.95, 0.70, 0.14))

func draw_branch(c: Control, p: Dictionary) -> void:
    var x: float = float(p["x"]) - cam
    var w: float = float(p["w"])
    var y: float = float(p["y"])
    if x + w < -90.0 or x > W() + 90.0:
        return
    # trunk dropping into the dark
    var trunk_x: float = x + w * 0.5
    c.draw_polygon(PackedVector2Array([
        Vector2(trunk_x - 30, y + 18), Vector2(trunk_x + 30, y + 18),
        Vector2(trunk_x + 46, 700), Vector2(trunk_x - 46, 700)]),
        PackedColorArray([Color(0.13, 0.10, 0.12)]))
    # mossy branch body
    c.draw_polygon(PackedVector2Array([
        Vector2(x, y), Vector2(x + w, y),
        Vector2(x + w - 28, y + 36), Vector2(x + 28, y + 36)]),
        PackedColorArray([Color(0.23, 0.16, 0.14)]))
    rrect(c, Rect2(x - 4, y - 10, w + 8, 26), 13,
        Color(0.32, 0.22, 0.17))
    rrect(c, Rect2(x - 4, y - 10, w + 8, 12), 6,
        Color(0.20, 0.55, 0.38))
    for i in 6:
        var gx: float = x + w * (0.10 + float(i) * 0.16)
        c.draw_line(Vector2(gx, y + 12), Vector2(gx + 30, y + 10),
            Color(0.16, 0.11, 0.10), 4.0, true)
        c.draw_circle(Vector2(gx + 14.0, y - 12.0), 9.0,
            Color(0.26, 0.66, 0.44))
    # leaf clusters and hanging moss at the ends
    for side in 2:
        var ex: float = x + 10.0 if side == 0 else x + w - 10.0
        for k in 3:
            var lp := Vector2(ex + (float(k) - 1.0) * 26.0
                * (1.0 if side == 0 else -1.0),
                y - 30.0 - float(k % 2) * 15.0)
            c.draw_circle(lp, 24.0 - float(k) * 3.0,
                Color(0.12, 0.42, 0.32) if k % 2 == 0
                else Color(0.16, 0.52, 0.38))
        for k in 3:
            var mx: float = ex + float(k - 1) * 18.0
            var ml: float = 42.0 + hash01(mx * 0.13) * 40.0
            c.draw_line(Vector2(mx, y + 14), Vector2(mx + 4, y + ml),
                Color(0.16, 0.48, 0.34, 0.8), 5.0, true)
    if bool(p["cp"]):
        draw_mushroom_flag(c, x + 66.0, y, bool(p["visited"]))

func draw_mushroom_flag(c: Control, x: float, y: float,
        visited: bool) -> void:
    # checkpoint: a glowing mushroom with a little flag
    c.draw_circle(Vector2(x, y - 44.0), 46.0,
        Color(0.35, 0.95, 0.70, 0.16))
    rrect(c, Rect2(x - 11, y - 46, 22, 46), 9,
        Color(0.88, 0.90, 0.84))
    c.draw_polygon(ellipse_pts(Vector2(x, y - 50.0), 38.0, 22.0),
        PackedColorArray([accent2() if visited
            else Color(0.55, 0.62, 0.66)]))
    c.draw_circle(Vector2(x - 14, y - 56), 6.0,
        Color(1, 1, 1, 0.85))
    c.draw_circle(Vector2(x + 12, y - 48), 5.0,
        Color(1, 1, 1, 0.85))
    c.draw_line(Vector2(x + 34, y), Vector2(x + 34, y - 96),
        Color(0.30, 0.22, 0.16), 6.0, true)
    var wave: float = sin(game_t * 6.0 + x * 0.05) * 5.0
    c.draw_polygon(PackedVector2Array([
        Vector2(x + 34, y - 96),
        Vector2(x + 82, y - 84 + wave),
        Vector2(x + 34, y - 70)]),
        PackedColorArray([accent() if visited
            else Color(0.92, 0.94, 0.96)]))

func draw_step(c: Control, p: Dictionary, order_idx: int) -> void:
    var x: float = float(p["x"]) - cam
    var w: float = float(p["w"])
    var y: float = float(p["y"])
    if x + w < -110.0 or x > W() + 110.0:
        return
    var remain: float = float(p["life"]) - float(p["age"])
    var alpha: float = 1.0
    if remain < 1.5:
        alpha = 0.45 + 0.55 * absf(sin(game_t * 11.0))
    var centre := Vector2(x + w * 0.5, y)
    var bob: float = sin(game_t * 3.1 + float(p["phase"])) * 3.0
    centre.y += bob
    # halo and the gathered swarm disc
    c.draw_polygon(ellipse_pts(centre + Vector2(0, 8),
        w * 0.62, 34.0),
        PackedColorArray([Color(1.0, 0.86, 0.42, 0.20 * alpha)]))
    c.draw_polygon(ellipse_pts(centre + Vector2(0, 6),
        w * 0.52, 24.0),
        PackedColorArray([Color(1.0, 0.88, 0.48, 0.38 * alpha)]))
    # bright standing surface
    rrect(c, Rect2(x, y + bob - 5.0, w, 13), 7,
        Color(1.0, 0.92, 0.58, 0.95 * alpha))
    rrect(c, Rect2(x, y + bob - 5.0, w, 6), 3,
        Color(1.0, 0.98, 0.82, alpha))
    # individual fireflies orbiting the rim, wings fluttering
    for i in 9:
        var a: float = float(i) / 9.0 * TAU \
            + game_t * 0.9 + float(p["phase"])
        var fp: Vector2 = centre + Vector2(cos(a) * w * 0.46,
            6.0 + sin(a) * 17.0
            + sin(game_t * 6.0 + float(i) * 2.3) * 3.0)
        var wing: float = sin(game_t * 26.0 + float(i) * 3.1) * 7.0
        c.draw_line(fp, fp + Vector2(-9, -7 - wing),
            Color(1, 1, 1, 0.55 * alpha), 3.0, true)
        c.draw_line(fp, fp + Vector2(9, -7 + wing),
            Color(1, 1, 1, 0.55 * alpha), 3.0, true)
        c.draw_circle(fp, 10.0,
            Color(1.0, 0.88, 0.45, 0.35 * alpha))
        c.draw_circle(fp, 5.2,
            Color(1.0, 0.92, 0.55, alpha))
        c.draw_circle(fp + Vector2(0, -6), 3.6,
            Color(0.25, 0.20, 0.14, alpha))
    # order pips: one pip = oldest, first to fade
    for i in order_idx + 1:
        var pip := Vector2(centre.x
            + (float(i) - float(order_idx) * 0.5) * 22.0,
            y + bob - 34.0)
        c.draw_circle(pip, 8.0,
            Color(1.0, 0.55, 0.30, alpha) if order_idx == 0
            else Color(0.45, 0.98, 0.72, alpha))
        c.draw_arc(pip, 8.0, 0, TAU, 16,
            Color(1, 1, 1, 0.8 * alpha), 2.5, true)
    # burn-down bar under the step
    var frac: float = clampf(remain / float(p["life"]), 0.0, 1.0)
    rrect(c, Rect2(centre.x - 46.0, y + bob + 30.0, 92, 10), 5,
        Color(0.05, 0.12, 0.18, 0.75 * alpha))
    if frac > 0.02:
        rrect(c, Rect2(centre.x - 46.0, y + bob + 30.0,
            maxf(10.0, 92.0 * frac), 10), 5,
            Color(1.0, 0.85, 0.40, alpha) if remain > 1.5
            else Color(1.0, 0.50, 0.32, alpha))

func draw_door(c: Control) -> void:
    var last: Dictionary = plats[0]
    for i in plats.size():
        var p: Dictionary = plats[i]
        if str(p["kind"]) == "solid":
            last = p
    var dx: float = door_x - cam
    var dy: float = float(last["y"])
    if dx < -240.0 or dx > W() + 240.0:
        return
    c.draw_circle(Vector2(dx, dy - 110.0), 110.0,
        Color(1.0, 0.85, 0.40, 0.22
        + 0.06 * sin(game_t * 4.0)))
    # the great hollow tree
    c.draw_polygon(PackedVector2Array([
        Vector2(dx - 96, dy), Vector2(dx - 58, dy - 300),
        Vector2(dx + 58, dy - 300), Vector2(dx + 96, dy)]),
        PackedColorArray([Color(0.16, 0.12, 0.14)]))
    for side in 2:
        var bx: float = dx + float(side * 2 - 1) * 120.0
        c.draw_line(Vector2(dx + float(side * 2 - 1) * 40.0,
            dy - 268.0), Vector2(bx, dy - 336.0),
            Color(0.16, 0.12, 0.14), 26.0, true)
        c.draw_circle(Vector2(bx, dy - 348.0), 66.0,
            Color(0.10, 0.36, 0.30))
        c.draw_circle(Vector2(bx + float(side * 2 - 1) * 44.0,
            dy - 318.0), 46.0, Color(0.13, 0.44, 0.36))
    c.draw_circle(Vector2(dx, dy - 356.0), 78.0,
        Color(0.10, 0.36, 0.30))
    c.draw_circle(Vector2(dx, dy - 392.0), 54.0,
        Color(0.13, 0.44, 0.36))
    # lanterns hanging in the branches
    for i in 5:
        var lx: float = dx - 150.0 + float(i) * 75.0
        var ly: float = dy - 300.0 + hash01(float(i * 7)) * 46.0
        c.draw_line(Vector2(lx, ly - 34), Vector2(lx, ly),
            Color(0.30, 0.22, 0.16), 3.5, true)
        c.draw_circle(Vector2(lx, ly + 14), 26.0,
            Color(1.0, 0.82, 0.40, 0.28))
        rrect(c, Rect2(lx - 13, ly, 26, 32), 9,
            Color(1.0, 0.84, 0.42))
        rrect(c, Rect2(lx - 16, ly - 7, 32, 10), 5,
            Color(0.35, 0.22, 0.14))
    # glowing hollow doorway
    c.draw_polygon(ellipse_pts(Vector2(dx, dy - 96.0),
        58.0, 100.0), PackedColorArray([Color(0.10, 0.07, 0.08)]))
    c.draw_polygon(ellipse_pts(Vector2(dx, dy - 92.0),
        46.0, 88.0),
        PackedColorArray([Color(1.0, 0.82, 0.42, 0.95)]))
    c.draw_polygon(ellipse_pts(Vector2(dx, dy - 88.0),
        33.0, 74.0),
        PackedColorArray([Color(1.0, 0.92, 0.64)]))
    rrect(c, Rect2(dx - 126, dy - 254, 252, 46), 23,
        Color(0.06, 0.14, 0.24, 0.90),
        Color(1, 1, 1, 0.55), 2)
    dtext(c, "LANTERN TREE", Vector2(dx, dy - 231.0), 27, accent())

func draw_dew(c: Control, p: Vector2, gold: bool) -> void:
    var body: Color = Color(1.0, 0.84, 0.30) if gold \
        else Color(0.45, 0.85, 1.0)
    c.draw_circle(p, 28.0, Color(body, 0.26))
    var drop := PackedVector2Array()
    drop.append(p + Vector2(0, -27))
    for i in 17:
        var a: float = float(i) / 16.0 * PI
        drop.append(p + Vector2(cos(a) * 16.0,
            4.0 + sin(a) * 17.0))
    c.draw_polygon(drop, PackedColorArray([body]))
    c.draw_circle(p + Vector2(-5, 6), 5.5,
        Color(1, 1, 1, 0.85))
    if gold:
        c.draw_polygon(star_points(p + Vector2(19, -18),
            11.0, 5.0),
            PackedColorArray([Color(1.0, 0.95, 0.60)]))

func draw_fox(c: Control) -> void:
    var p := Vector2(px - cam, py)
    if invuln_t > 0.0 and int(game_t * 14.0) % 2 == 0:
        return
    var squash: float = 1.0 - squash_t * 1.1
    var f: float = float(face)
    if on_ground and not ground_plat.is_empty():
        c.draw_polygon(ellipse_pts(
            Vector2(p.x, float(ground_plat["y"]) + 8.0),
            30.0, 8.0),
            PackedColorArray([Color(0.02, 0.06, 0.08, 0.45)]))
    var orange := Color(0.94, 0.52, 0.20)
    var orange_dark := Color(0.80, 0.40, 0.15)
    var cream := Color(0.99, 0.92, 0.80)
    # big tail with a glowing firefly tip
    var tail_base: Vector2 = p + Vector2(-f * 20.0, 8.0)
    var tail_tip: Vector2 = p + Vector2(-f * 58.0,
        -16.0 + sin(game_t * 5.0) * 6.0)
    var prev: Vector2 = tail_base
    for i in range(1, 6):
        var t: float = float(i) / 5.0
        var tp: Vector2 = tail_base.lerp(tail_tip, t)
        tp.y -= sin(t * PI) * 14.0
        c.draw_line(prev, tp, orange_dark if i % 2 == 0
            else orange, 19.0 - t * 6.0, true)
        prev = tp
    c.draw_circle(tail_tip, 15.0, cream)
    c.draw_circle(tail_tip, 24.0,
        Color(1.0, 0.88, 0.45, 0.30
        + 0.12 * sin(game_t * 6.0)))
    c.draw_circle(tail_tip, 6.0, Color(1.0, 0.92, 0.55))
    # legs
    if on_ground and absf(vx) > 30.0:
        for side in 2:
            var ph: float = run_phase + float(side) * PI
            var foot: Vector2 = p + Vector2(
                sin(ph) * 21.0, 24.0 - maxf(0.0, cos(ph)) * 10.0)
            c.draw_line(p + Vector2(0, 12), foot, orange_dark, 11.0, true)
            c.draw_circle(foot, 8.0, Color(0.30, 0.18, 0.12))
    else:
        for side2 in 2:
            var foot2: Vector2 = p + Vector2(
                float(side2 * 2 - 1) * 12.0, 26.0)
            c.draw_line(p + Vector2(0, 12), foot2, orange_dark, 11.0, true)
            c.draw_circle(foot2, 8.0, Color(0.30, 0.18, 0.12))
    # body and cream chest
    c.draw_polygon(ellipse_pts(p + Vector2(0, 2),
        26.0, 24.0 * squash), PackedColorArray([orange]))
    c.draw_polygon(ellipse_pts(p + Vector2(f * 10.0, 10.0),
        14.0, 15.0), PackedColorArray([cream]))
    # head: pointed ears, muzzle, bright eye
    var head: Vector2 = p + Vector2(f * 14.0, -30.0)
    for side3 in 2:
        var ear_base: Vector2 = head + Vector2(
            float(side3 * 2 - 1) * 13.0 - f * 4.0, -14.0)
        c.draw_polygon(PackedVector2Array([
            ear_base + Vector2(-11, 4),
            ear_base + Vector2(float(side3 * 2 - 1) * 4.0, -30),
            ear_base + Vector2(11, 2)]),
            PackedColorArray([orange_dark]))
        c.draw_polygon(PackedVector2Array([
            ear_base + Vector2(-5, 0),
            ear_base + Vector2(float(side3 * 2 - 1) * 3.0, -19),
            ear_base + Vector2(5, -1)]),
            PackedColorArray([Color(0.98, 0.75, 0.62)]))
    c.draw_circle(head, 22.0, orange)
    c.draw_polygon(ellipse_pts(head + Vector2(f * 13.0, 7.0),
        15.0, 11.0), PackedColorArray([cream]))
    c.draw_circle(head + Vector2(f * 25.0, 3.0), 5.5,
        Color(0.16, 0.10, 0.08))
    c.draw_circle(head + Vector2(f * 8.0, -5.0), 4.6,
        Color(0.16, 0.10, 0.08))
    c.draw_circle(head + Vector2(f * 9.5, -6.5), 1.7,
        Color.WHITE)
    c.draw_circle(head + Vector2(-f * 8.0, 6.0), 6.5,
        Color(0.98, 0.62, 0.45, 0.65))

func draw_status(c: Control) -> void:
    var pill := Rect2(W() * 0.5 - 280.0, 94.0, 560.0, 60.0)
    rrect(c, pill, 30, Color(0.06, 0.14, 0.24, 0.88),
        Color(1, 1, 1, 0.55), 2)
    var lit: int = firefly_steps().size()
    var text: String = "Tap to place a firefly step"
    var col: Color = Color.WHITE
    if lit >= MAX_STEPS:
        text = "3 lit — next fades the oldest"
        col = Color(1.0, 0.85, 0.55)
    elif on_ground and not ground_plat.is_empty() \
            and str(ground_plat["kind"]) == "firefly":
        text = "It burns out soon — keep moving!"
        col = Color(1.0, 0.90, 0.60)
    elif not on_ground:
        text = "Tap mid-air for another step"
        col = Color(0.80, 0.98, 0.88)
    elif lit > 0:
        text = "%d of 3 steps lit" % lit
        col = Color(1.0, 0.94, 0.75)
    dtext(c, text, Vector2(W() * 0.5, 124.0), 28, col)

func draw_controls(c: Control) -> void:
    var lr: Rect2 = left_rect()
    var rr: Rect2 = right_rect()
    var jr: Rect2 = jump_rect()
    rrect(c, lr, 24, accent().darkened(0.12) if held_left
        else panel_col(), Color(1, 1, 1, 0.65), 3)
    rrect(c, rr, 24, accent().darkened(0.12) if held_right
        else panel_col(), Color(1, 1, 1, 0.65), 3)
    rrect(c, jr, 24, accent2().darkened(0.15) if on_ground
        else panel_col(), Color(1, 1, 1, 0.75), 3)
    dtext(c, "◀", lr.get_center(), 52, Color(0.16, 0.12, 0.02) if held_left else Color.WHITE)
    dtext(c, "▶", rr.get_center(), 52, Color(0.16, 0.12, 0.02) if held_right else Color.WHITE)
    dtext(c, "JUMP", jr.get_center(), 38, Color(0.03, 0.16, 0.10) if on_ground else Color.WHITE)
    # lit-step pips beside the jump button
    var lit: int = firefly_steps().size()
    for i in MAX_STEPS:
        var pip := Vector2(W() - 252.0 + float(i) * 34.0,
            H() - 76.0)
        c.draw_circle(pip, 13.0, Color(1.0, 0.88, 0.45)
            if i < lit else Color(1, 1, 1, 0.18))
        c.draw_arc(pip, 13.0, 0, TAU, 20,
            Color(1, 1, 1, 0.65), 2.5, true)

# ---------------------------------------------------------------- bot
# Plays the tap-to-build loop for real: runs each branch, and
# at a wide gap or high ledge taps a firefly step into the air
# ahead (higher when the ledge is high), jumps onto it, then
# repeats until the next branch is in jump range. A falling
# fox with nothing below taps an emergency step under itself.
# The hollow is long enough that it is still mid-crossing,
# dew banked, at the last screenshot.
func selftest_step(_i: int) -> void:
    if finished or plats.is_empty():
        return
    held_left = false
    held_right = true
    if not on_ground and vy > 0.0:
        # brake over a platform below so the jump drops onto
        # the firefly step instead of sailing past it
        var feet0: float = py + PLAYER_R
        for j in plats.size():
            var bp: Dictionary = plats[j]
            if px + 30.0 >= float(bp["x"]) \
                    and px + 30.0 <= float(bp["x"]) + float(bp["w"]) \
                    and float(bp["y"]) >= feet0 \
                    and float(bp["y"]) <= feet0 + 230.0:
                held_right = false
                if vx > 210.0:
                    held_left = true
    if on_ground and not ground_plat.is_empty():
        var edge: float = float(ground_plat["x"]) \
            + float(ground_plat["w"])
        var cur_y: float = float(ground_plat["y"])
        var next_x: float = 1.0e9
        var next_y: float = cur_y
        for j in plats.size():
            var p: Dictionary = plats[j]
            var sx: float = float(p["x"])
            if sx >= edge - 6.0 and sx < next_x:
                next_x = sx
                next_y = float(p["y"])
        if next_x < 1.0e8 and edge - px < 64.0:
            var gap: float = next_x - edge
            var rise: float = cur_y - next_y
            if gap <= 295.0 and rise <= 125.0:
                do_jump()
            elif game_t - last_place_t > 0.40:
                var top: float = cur_y - 6.0
                if rise > 125.0:
                    top = cur_y - 105.0
                place_step(Vector2(edge + 262.0, top))
                do_jump()
    elif not on_ground and vy > 380.0 and py > 470.0 \
            and game_t - last_place_t > 0.55:
        # emergency step if nothing solid waits below
        var feet: float = py + PLAYER_R
        var safe: bool = false
        for j in plats.size():
            var p: Dictionary = plats[j]
            if px + 90.0 >= float(p["x"]) \
                    and px + 90.0 <= float(p["x"]) + float(p["w"]) \
                    and float(p["y"]) >= feet \
                    and float(p["y"]) <= feet + 200.0:
                safe = true
        if not safe:
            place_step(Vector2(px + 112.0, feet + 56.0))

# Menu motif (extracted verbatim from core draw_menu_art, "fireflyhollow" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, bob: float) -> void:
    center.y += 26
    # firefly hollow panel: three glowing steps chained
    # across the dark, the fox mid-leap between them,
    # the lantern tree waiting at the right
    var fhp_panel := Rect2(center + Vector2(-196, -152),
        Vector2(392, 304))
    rrect(c, fhp_panel, 30, Color(0.05, 0.10, 0.28))
    # moon, halo and stars
    var fhp_moon: Vector2 = center + Vector2(-138, -104)
    c.draw_circle(fhp_moon, 46.0,
        Color(0.85, 0.92, 1.0, 0.18))
    c.draw_circle(fhp_moon, 33.0, Color(0.94, 0.97, 1.0))
    c.draw_circle(fhp_moon + Vector2(-10, -6), 7.0,
        Color(0.80, 0.86, 0.95))
    c.draw_circle(fhp_moon + Vector2(9, 10), 5.0,
        Color(0.80, 0.86, 0.95))
    for fhp_star in 16:
        var fhp_sxp: float = -180.0 \
            + fmod(float(fhp_star) * 67.0, 360.0)
        var fhp_syp: float = -140.0 \
            + fmod(float(fhp_star) * 43.0, 150.0)
        var fhp_tw: float = 0.45 + 0.55 * absf(
            sin(time_alive * 1.8 + float(fhp_star) * 1.7))
        c.draw_circle(center + Vector2(fhp_sxp, fhp_syp),
            2.6, Color(1, 1, 1, 0.7 * fhp_tw))
    # hollow tree silhouettes
    for fhp_tree in 3:
        var fhp_tx: float = -146.0 + float(fhp_tree) * 118.0
        var fhp_th: float = 190.0 \
            + float(fhp_tree % 2) * 44.0
        c.draw_polygon(PackedVector2Array([
            center + Vector2(fhp_tx - 15, 128),
            center + Vector2(fhp_tx - 7, 128.0 - fhp_th),
            center + Vector2(fhp_tx + 7, 128.0 - fhp_th),
            center + Vector2(fhp_tx + 15, 128)]),
            PackedColorArray([Color(0.05, 0.16, 0.20)]))
        for fhp_k in 3:
            c.draw_circle(center + Vector2(fhp_tx,
                128.0 - fhp_th + float(fhp_k) * 36.0),
                42.0 - float(fhp_k) * 7.0,
                Color(0.06, 0.20, 0.22))
        c.draw_circle(center + Vector2(fhp_tx,
            128.0 - fhp_th * 0.42), 8.0,
            Color(1.0, 0.82, 0.40, 0.85))
    # the dark below with glowing mushrooms
    c.draw_polygon(PackedVector2Array([
        center + Vector2(-196, 118), center + Vector2(196, 118),
        center + Vector2(196, 124), center + Vector2(168, 152),
        center + Vector2(-168, 152), center + Vector2(-196, 124)]),
        PackedColorArray([Color(0.03, 0.09, 0.12)]))
    for fhp_shroom in 4:
        var fhp_mx: float = -150.0 \
            + float(fhp_shroom) * 96.0
        c.draw_line(center + Vector2(fhp_mx, 128),
            center + Vector2(fhp_mx, 112),
            Color(0.85, 0.90, 0.85), 7.0, true)
        c.draw_circle(center + Vector2(fhp_mx, 108),
            17.0, Color(0.35, 0.95, 0.70, 0.20))
        rrect(c, Rect2(center + Vector2(fhp_mx - 17, 100),
            Vector2(34, 15)), 7, accent2())
    # start branch with a mushroom checkpoint
    rrect(c, Rect2(center + Vector2(-196, 58),
        Vector2(104, 24)), 11, Color(0.32, 0.22, 0.17))
    rrect(c, Rect2(center + Vector2(-196, 58),
        Vector2(104, 11)), 5, Color(0.20, 0.55, 0.38))
    rrect(c, Rect2(center + Vector2(-168, 26),
        Vector2(18, 34)), 8, Color(0.88, 0.90, 0.84))
    rrect(c, Rect2(center + Vector2(-182, 8),
        Vector2(46, 22)), 11, accent2())
    c.draw_circle(center + Vector2(-170, 17), 5.0,
        Color(1, 1, 1, 0.9))
    c.draw_circle(center + Vector2(-152, 21), 4.0,
        Color(1, 1, 1, 0.9))
    # lantern tree at the right
    c.draw_polygon(PackedVector2Array([
        center + Vector2(112, 96),
        center + Vector2(134, -96),
        center + Vector2(172, -96),
        center + Vector2(196, 96)]),
        PackedColorArray([Color(0.16, 0.12, 0.14)]))
    c.draw_circle(center + Vector2(146, -104), 44.0,
        Color(0.10, 0.36, 0.30))
    c.draw_circle(center + Vector2(112, -92), 36.0,
        Color(0.13, 0.44, 0.36))
    c.draw_circle(center + Vector2(162, -88), 30.0,
        Color(0.13, 0.44, 0.36))
    for fhp_lant in 3:
        var fhp_lx: float = 104.0 + float(fhp_lant) * 34.0
        var fhp_ly: float = -84.0 \
            + float(fhp_lant % 2) * 22.0
        c.draw_line(center + Vector2(fhp_lx, fhp_ly - 24),
            center + Vector2(fhp_lx, fhp_ly),
            Color(0.30, 0.22, 0.16), 3.0, true)
        c.draw_circle(center + Vector2(fhp_lx, fhp_ly + 11),
            19.0, Color(1.0, 0.82, 0.40, 0.30))
        rrect(c, Rect2(center + Vector2(fhp_lx - 10,
            fhp_ly), Vector2(20, 25)), 7,
            Color(1.0, 0.84, 0.42))
    c.draw_circle(center + Vector2(154, 26), 42.0,
        Color(1.0, 0.85, 0.40, 0.26))
    rrect(c, Rect2(center + Vector2(128, -34),
        Vector2(52, 116)), 24, Color(1.0, 0.82, 0.42))
    rrect(c, Rect2(center + Vector2(139, -22),
        Vector2(30, 104)), 15, Color(1.0, 0.92, 0.64))
    rrect(c, Rect2(center + Vector2(104, 82),
        Vector2(92, 22)), 10, Color(0.32, 0.22, 0.17))
    rrect(c, Rect2(center + Vector2(104, 82),
        Vector2(92, 10)), 5, Color(0.20, 0.55, 0.38))
    # three firefly steps chained across the gap,
    # pips showing the oldest first
    for fhp_step in 3:
        var fhp_sx: float = -66.0 + float(fhp_step) * 62.0
        var fhp_sy: float = 44.0 - float(fhp_step) * 26.0 \
            + sin(time_alive * 3.1
            + float(fhp_step) * 1.9) * 3.0
        var fhp_sc: Vector2 = center \
            + Vector2(fhp_sx, fhp_sy)
        c.draw_circle(fhp_sc + Vector2(0, 6), 34.0,
            Color(1.0, 0.86, 0.42, 0.20))
        rrect(c, Rect2(fhp_sc + Vector2(-30, -4),
            Vector2(60, 12)), 6,
            Color(1.0, 0.92, 0.58))
        rrect(c, Rect2(fhp_sc + Vector2(-30, -4),
            Vector2(60, 6)), 3, Color(1.0, 0.98, 0.82))
        for fhp_fly in 7:
            var fhp_fa: float = float(fhp_fly) / 7.0 * TAU \
                + time_alive * 0.9 \
                + float(fhp_step) * 1.9
            var fhp_fp: Vector2 = fhp_sc + Vector2(
                cos(fhp_fa) * 27.0,
                5.0 + sin(fhp_fa) * 11.0)
            c.draw_circle(fhp_fp, 7.0,
                Color(1.0, 0.88, 0.45, 0.38))
            c.draw_circle(fhp_fp, 4.0,
                Color(1.0, 0.92, 0.55))
            c.draw_circle(fhp_fp + Vector2(0, -5), 2.8,
                Color(0.25, 0.20, 0.14))
        for fhp_pip in fhp_step + 1:
            var fhp_pp: Vector2 = fhp_sc + Vector2(
                (float(fhp_pip)
                - float(fhp_step) * 0.5) * 17.0, -24.0)
            c.draw_circle(fhp_pp, 6.5,
                Color(1.0, 0.55, 0.30)
                if fhp_step == 0 else accent2())
            c.draw_arc(fhp_pp, 6.5, 0, TAU, 14,
                Color(1, 1, 1, 0.85), 2.0, true)
    # dew drop over the chain
    var fhp_dew: Vector2 = center + Vector2(30, -78)
    c.draw_circle(fhp_dew, 22.0,
        Color(0.45, 0.85, 1.0, 0.28))
    c.draw_polygon(PackedVector2Array([
        fhp_dew + Vector2(0, -21),
        fhp_dew + Vector2(13, 8),
        fhp_dew + Vector2(0, 16),
        fhp_dew + Vector2(-13, 8)]),
        PackedColorArray([Color(0.45, 0.85, 1.0)]))
    c.draw_circle(fhp_dew + Vector2(-4, 5), 4.5,
        Color(1, 1, 1, 0.9))
    # the fox mid-leap onto the second step
    var fhp_fox: Vector2 = center + Vector2(-34,
        -16.0 + bob * 0.7)
    var fhp_tip: Vector2 = fhp_fox + Vector2(-52, -22)
    c.draw_line(fhp_fox + Vector2(-18, 6), fhp_tip,
        Color(0.80, 0.40, 0.15), 17.0, true)
    c.draw_circle(fhp_tip, 13.0, Color(0.99, 0.92, 0.80))
    c.draw_circle(fhp_tip, 21.0,
        Color(1.0, 0.88, 0.45, 0.32))
    c.draw_circle(fhp_tip, 5.5, Color(1.0, 0.92, 0.55))
    for fhp_leg in 2:
        var fhp_foot: Vector2 = fhp_fox + Vector2(
            float(fhp_leg * 2 - 1) * 12.0, 27.0)
        c.draw_line(fhp_fox + Vector2(0, 12), fhp_foot,
            Color(0.80, 0.40, 0.15), 11.0, true)
        c.draw_circle(fhp_foot, 8.0,
            Color(0.30, 0.18, 0.12))
    c.draw_circle(fhp_fox + Vector2(0, 2), 24.0,
        Color(0.94, 0.52, 0.20))
    c.draw_circle(fhp_fox + Vector2(10, 11), 14.0,
        Color(0.99, 0.92, 0.80))
    var fhp_head: Vector2 = fhp_fox + Vector2(15, -28)
    for fhp_ear in 2:
        var fhp_eb: Vector2 = fhp_head + Vector2(
            float(fhp_ear * 2 - 1) * 12.0 - 4.0, -13.0)
        c.draw_polygon(PackedVector2Array([
            fhp_eb + Vector2(-10, 4),
            fhp_eb + Vector2(
                float(fhp_ear * 2 - 1) * 4.0, -27),
            fhp_eb + Vector2(10, 2)]),
            PackedColorArray([Color(0.80, 0.40, 0.15)]))
    c.draw_circle(fhp_head, 21.0, Color(0.94, 0.52, 0.20))
    c.draw_circle(fhp_head + Vector2(13, 7), 12.0,
        Color(0.99, 0.92, 0.80))
    c.draw_circle(fhp_head + Vector2(23, 3), 5.0,
        Color(0.16, 0.10, 0.08))
    c.draw_circle(fhp_head + Vector2(8, -5), 4.4,
        Color(0.16, 0.10, 0.08))
    c.draw_circle(fhp_head + Vector2(9.5, -6.5), 1.6,
        Color.WHITE)
    rrect(c, fhp_panel, 30, Color(0, 0, 0, 0),
        Color(0.16, 0.36, 0.40), 8)
