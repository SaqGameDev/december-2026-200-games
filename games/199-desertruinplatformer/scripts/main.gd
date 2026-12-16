# Desert Ruin Platformer — cross the crumbling ruins to the
# temple door. Twist: crumbling slabs collapse in a telegraphed
# sequence — landing on the first slab of a chain starts every
# slab in that chain cracking, numbered in collapse order, each
# dropping in turn, so you must keep moving. Sand geysers erupt
# on a cycle (rumble warning, then a lifting column) and are
# the only way up to the high ledges a jump cannot reach.
extends "res://scripts/core.gd"

const GRAV := 1700.0
const RUN_MAX := 335.0
const JUMP_V := -880.0
const PLAYER_R := 24.0

var plats: Array = []     # {id,x,w,y,kind,chain,order,state,
                          #  collapse_at,crack_dur,regrow_at,cp,visited}
var geysers: Array = []   # {x,base_y,off,period,lift_cycle,puff_t}
var gems: Array = []      # {x,y,taken,gold,phase}
var px: float = 170.0
var py: float = 500.0
var vx: float = 0.0
var vy: float = 0.0
var on_ground: bool = true
var ground_plat: Dictionary = {}
var held_left: bool = false
var held_right: bool = false
var hearts: int = 3
var gem_got: int = 0
var lifts: int = 0
var cam: float = 0.0
var world_w: float = 6400.0
var door_x: float = 6000.0
var respawn_x: float = 170.0
var respawn_y: float = 540.0
var game_t: float = 0.0
var finished: bool = false
var invuln_t: float = 0.0
var popup_row: int = 0
var popup_side: int = 1
var msg_cd: float = 0.0
var face: int = 1
var run_phase: float = 0.0
var squash_t: float = 0.0
var chain_on: Array = [false, false, false, false]
var next_id: int = 1

func game_config() -> Dictionary:
    return {
        "title": "Desert Ruin Platformer",
        "subtitle": "Crumbling ruins, sand geysers.",
        "howto": "Cross the desert ruins to the temple door, collecting golden scarabs on the way. Run with the arrow buttons and tap JUMP to leap.\n\nCrumbling slabs are numbered. Land on the first slab of a chain and the whole chain starts cracking in number order, each slab dropping in turn — keep moving and never wait on a cracking slab. Fallen slabs regrow after a few seconds.\n\nSand geysers rumble, then erupt. Stand in the column to be lifted to ledges no jump can reach, and steer with the arrows while you rise. Flagged obelisks are checkpoints. Falling into the chasm costs one of three hearts.",
        "hint": "Run, jump — slabs collapse!",
        "motif": "desertruin", "has_levels": true,
        "bg_top": Color(0.98, 0.62, 0.30),
        "bg_bot": Color(0.99, 0.85, 0.55),
        "accent": Color(0.82, 0.48, 0.06),
        "accent2": Color(0.85, 0.35, 0.18),
        "ink": Color(1.0, 1.0, 1.0),
        "panel": Color(0.35, 0.18, 0.10, 0.94), }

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

func add_plat(x: float, w: float, y: float, kind: String,
        chain: int = -1, order: int = 0, cp: bool = false) -> void:
    plats.append({"id": next_id, "x": x, "w": w, "y": y,
        "kind": kind, "chain": chain, "order": order,
        "state": 0, "collapse_at": 0.0, "crack_dur": 1.0,
        "regrow_at": 0.0, "cp": cp, "visited": false})
    next_id += 1

func add_gem(x: float, y: float, gold: bool = false) -> void:
    gems.append({"x": x, "y": y, "taken": false,
        "gold": gold, "phase": hash01(x * 0.37) * TAU})

# ---------------------------------------------------------------- setup
func reset_game() -> void:
    plats.clear()
    geysers.clear()
    gems.clear()
    chain_on = [false, false, false, false]
    next_id = 1
    hearts = 3
    gem_got = 0
    lifts = 0
    game_t = 0.0
    finished = false
    invuln_t = 0.0
    msg_cd = 0.0
    vx = 0.0
    vy = 0.0
    held_left = false
    held_right = false
    face = 1
    popup_row = 0
    popup_side = 1
    var lv: int = mini(level, 10)
    var extra: float = float(lv - 1) * 3.0
    var x: float = 0.0
    # start plateau, then a teaching ledge
    add_plat(x, 640.0, 540.0, "solid", -1, 0, true)
    add_gem(380.0, 462.0)
    add_gem(560.0, 462.0)
    x += 640.0 + 165.0 + extra
    add_plat(x, 430.0, 498.0, "solid")
    add_gem(x + 215.0, 420.0)
    x += 430.0 + 140.0
    # chain A: five numbered slabs over the chasm
    for i in 5:
        add_plat(x, 150.0, 468.0 - float(i) * 12.0,
            "crumble", 0, i)
        if i == 2:
            add_gem(x + 75.0, 372.0)
        x += 150.0 + 55.0 + extra * 0.4
    x += 65.0
    add_plat(x, 460.0, 428.0, "solid", -1, 0, true)
    add_gem(x + 230.0, 350.0)
    # geyser pit: drop to the vent mound, ride the eruption
    # up to a ledge far beyond jump reach
    var mound_x: float = x + 460.0 + 140.0
    add_plat(mound_x, 210.0, 618.0, "mound")
    geysers.append({"x": mound_x + 105.0, "base_y": 618.0,
        "off": 1.1, "period": 4.4, "lift_cycle": -1,
        "puff_t": 0.0})
    var high_x: float = mound_x + 210.0 + 165.0
    add_plat(high_x, 540.0, 252.0, "solid", -1, 0, true)
    add_gem(high_x + 150.0, 172.0, true)
    add_gem(high_x + 360.0, 172.0)
    x = high_x + 540.0 + 130.0
    # chain B: six slabs stepping down
    for i in 6:
        add_plat(x, 142.0, 292.0 + float(i) * 30.0,
            "crumble", 1, i)
        if i == 3:
            add_gem(x + 71.0, 300.0)
        x += 142.0 + 58.0 + extra * 0.4
    x += 60.0
    add_plat(x, 470.0, 472.0, "solid", -1, 0, true)
    add_gem(x + 235.0, 394.0)
    x += 470.0 + 175.0 + extra
    add_plat(x, 400.0, 428.0, "solid")
    # second geyser, shorter ride to a mid ledge
    var mound2_x: float = x + 400.0 + 135.0
    add_plat(mound2_x, 210.0, 618.0, "mound")
    geysers.append({"x": mound2_x + 105.0, "base_y": 618.0,
        "off": 2.6, "period": 4.0, "lift_cycle": -1,
        "puff_t": 0.0})
    var mid_x: float = mound2_x + 210.0 + 150.0
    add_plat(mid_x, 480.0, 330.0, "solid", -1, 0, true)
    add_gem(mid_x + 240.0, 252.0, true)
    x = mid_x + 480.0 + 125.0
    # chain C: five slabs climbing to the temple plateau
    for i in 5:
        add_plat(x, 148.0, 318.0 - float(i) * 16.0,
            "crumble", 2, i)
        if i == 2:
            add_gem(x + 74.0, 212.0)
        x += 148.0 + 56.0 + extra * 0.4
    x += 70.0
    add_plat(x, 760.0, 268.0, "solid", -1, 0, true)
    add_gem(x + 200.0, 190.0)
    door_x = x + 560.0
    world_w = x + 760.0 + 160.0
    px = 170.0
    py = 540.0 - PLAYER_R
    respawn_x = 170.0
    respawn_y = 540.0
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
    elif pos.x < W() * 0.32:
        held_left = true
    elif pos.x > W() * 0.68 and pos.y < H() * 0.55:
        do_jump()
    else:
        held_right = true

func release(pos: Vector2) -> void:
    if left_rect().has_point(pos) or pos.x < W() * 0.32:
        held_left = false
    if right_rect().has_point(pos) \
            or (pos.x >= W() * 0.32 and pos.y >= H() * 0.55):
        held_right = false

func drag(_pos: Vector2, _rel: Vector2) -> void:
    pass

func do_jump() -> void:
    if finished or not on_ground:
        return
    on_ground = false
    ground_plat = {}
    vy = JUMP_V
    sfx("bounce", 1.08)
    burst(Vector2(px - cam, py + PLAYER_R),
        Color(0.95, 0.80, 0.52, 0.85), 8, 140.0)

# ---------------------------------------------------------------- tick
func geyser_phase(g: Dictionary) -> float:
    return fmod(game_t + float(g["off"]), float(g["period"]))

func geyser_erupting(g: Dictionary) -> bool:
    return geyser_phase(g) < 1.75

func geyser_warning(g: Dictionary) -> bool:
    return geyser_phase(g) > float(g["period"]) - 0.95

func tick_game(delta: float) -> void:
    if finished:
        return
    game_t += delta
    invuln_t = maxf(0.0, invuln_t - delta)
    msg_cd = maxf(0.0, msg_cd - delta)
    squash_t = maxf(0.0, squash_t - delta)
    tick_plats(delta)
    tick_geysers(delta)
    var steps: int = maxi(1, int(ceil(delta / (1.0 / 60.0))))
    var dt: float = delta / float(steps)
    for s in steps:
        step_physics(dt)
        if finished:
            return
    var target_cam: float = clampf(px - W() * 0.38, 0.0,
        maxf(0.0, world_w - W()))
    cam = lerpf(cam, target_cam, minf(1.0, delta * 5.0))
    check_gems()
    check_door()

func tick_plats(_delta: float) -> void:
    for i in plats.size():
        var p: Dictionary = plats[i]
        if str(p["kind"]) != "crumble":
            continue
        var st: int = int(p["state"])
        if st == 1 and game_t >= float(p["collapse_at"]):
            p["state"] = 2
            p["regrow_at"] = game_t + 4.5
            var cxp: float = float(p["x"]) + float(p["w"]) * 0.5
            burst(Vector2(cxp - cam, float(p["y"]) + 14.0),
                Color(0.88, 0.70, 0.45), 20, 240.0)
            if cxp - cam > -80.0 and cxp - cam < W() + 80.0:
                sfx("hit", 0.62)
                do_shake(4.0)
            if on_ground and not ground_plat.is_empty() \
                    and int(ground_plat["id"]) == int(p["id"]):
                on_ground = false
                ground_plat = {}
                vy = 60.0
                if msg_cd <= 0.0:
                    msg_cd = 1.0
                    popup(next_popup_pos(), "IT DROPPED!",
                        Color(0.72, 0.22, 0.10))
        elif st == 2 and game_t >= float(p["regrow_at"]):
            p["state"] = 0
            var ch: int = int(p["chain"])
            var all_back: bool = true
            for j in plats.size():
                var q: Dictionary = plats[j]
                if str(q["kind"]) == "crumble" \
                        and int(q["chain"]) == ch \
                        and int(q["state"]) != 0:
                    all_back = false
            if all_back and ch >= 0 and ch < chain_on.size():
                chain_on[ch] = false

func tick_geysers(delta: float) -> void:
    for i in geysers.size():
        var g: Dictionary = geysers[i]
        var gx: float = float(g["x"])
        var sx: float = gx - cam
        g["puff_t"] = float(g["puff_t"]) - delta
        if sx < -120.0 or sx > W() + 120.0:
            continue
        if geyser_erupting(g) and float(g["puff_t"]) <= 0.0:
            g["puff_t"] = 0.14
            burst(Vector2(sx + rng.randf_range(-26.0, 26.0),
                float(g["base_y"]) - rng.randf_range(40.0, 330.0)),
                Color(0.97, 0.82, 0.52, 0.9), 3, 90.0)
        elif geyser_warning(g) and float(g["puff_t"]) <= 0.0:
            g["puff_t"] = 0.22
            burst(Vector2(sx + rng.randf_range(-30.0, 30.0),
                float(g["base_y"]) - 8.0),
                Color(0.92, 0.74, 0.46, 0.9), 4, 110.0)

func support_under() -> Dictionary:
    var feet: float = py + PLAYER_R
    var best: Dictionary = {}
    var best_d: float = 1.0e9
    for i in plats.size():
        var p: Dictionary = plats[i]
        if int(p["state"]) == 2:
            continue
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
    # geyser lift overrides gravity inside an erupting column
    var lifted: bool = false
    for i in geysers.size():
        var g: Dictionary = geysers[i]
        if not geyser_erupting(g):
            continue
        var gx: float = float(g["x"])
        var base_y: float = float(g["base_y"])
        if absf(px - gx) < 58.0 and py + PLAYER_R > base_y - 400.0 \
                and py < base_y + 10.0:
            lifted = true
            on_ground = false
            ground_plat = {}
            vy = move_toward(vy, -655.0, 2700.0 * dt)
            var cycle: int = int((game_t + float(g["off"]))
                / float(g["period"]))
            if cycle != int(g["lift_cycle"]):
                g["lift_cycle"] = cycle
                lifts += 1
                popup(next_popup_pos(), "GEYSER LIFT!",
                    Color(0.62, 0.30, 0.08))
                add_score(15, next_popup_pos(),
                    Color(0.62, 0.30, 0.08))
                sfx("shoot", 0.85)
                buzz(24)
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
        if not lifted:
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
        if vy >= 0.0 and not lifted:
            var feet: float = py + PLAYER_R
            var best: Dictionary = {}
            var best_top: float = 1.0e9
            for i in plats.size():
                var p: Dictionary = plats[i]
                if int(p["state"]) == 2:
                    continue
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
            fall_to_chasm()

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
            Color(0.95, 0.80, 0.52, 0.85), 9, 150.0)
        sfx("tap", 0.85)
    if str(p["kind"]) == "crumble":
        trigger_chain(int(p["chain"]))
    if bool(p["cp"]) and not bool(p["visited"]):
        p["visited"] = true
        respawn_x = float(p["x"]) + 90.0
        respawn_y = float(p["y"])
        popup(next_popup_pos(), "CHECKPOINT",
            Color(0.55, 0.28, 0.08))
        add_score(25, next_popup_pos(), Color(0.55, 0.28, 0.08))
        sfx("success", 1.05)

func trigger_chain(ch: int) -> void:
    if ch < 0 or ch >= chain_on.size() or bool(chain_on[ch]):
        return
    chain_on[ch] = true
    var lv: int = mini(level, 10)
    var base: float = maxf(0.68, 1.05 - float(lv - 1) * 0.045)
    var stagger: float = 0.58
    for i in plats.size():
        var p: Dictionary = plats[i]
        if str(p["kind"]) == "crumble" \
                and int(p["chain"]) == ch \
                and int(p["state"]) == 0:
            var delay: float = base + float(int(p["order"])) * stagger
            p["state"] = 1
            p["collapse_at"] = game_t + delay
            p["crack_dur"] = delay
    popup(next_popup_pos(), "THE SLABS CRACK!",
        Color(0.72, 0.22, 0.10))
    sfx("hit", 0.8)
    buzz(30)
    do_shake(5.0)

func reset_chains() -> void:
    for i in plats.size():
        var p: Dictionary = plats[i]
        if str(p["kind"]) == "crumble":
            p["state"] = 0
    chain_on = [false, false, false, false]

func fall_to_chasm() -> void:
    if finished or invuln_t > 0.0:
        return
    hearts -= 1
    do_shake(10.0)
    buzz(75)
    sfx("hit", 0.75)
    burst(Vector2(px - cam, 668.0), Color(0.90, 0.68, 0.40),
        22, 280.0)
    if hearts <= 0:
        finished = true
        game_over(false,
            "The ruins keep their secret. Scarabs %d, lifts %d."
            % [gem_got, lifts])
        return
    popup(next_popup_pos(),
        "INTO THE CHASM! %d hearts left" % hearts,
        Color(0.72, 0.22, 0.10))
    reset_chains()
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

func check_gems() -> void:
    for i in gems.size():
        var g: Dictionary = gems[i]
        if bool(g["taken"]):
            continue
        var p := Vector2(float(g["x"]),
            float(g["y"]) + sin(game_t * 2.6
            + float(g["phase"])) * 7.0)
        if Vector2(px, py).distance_to(p) < 60.0:
            g["taken"] = true
            gem_got += 1
            var gold: bool = bool(g["gold"])
            if gold:
                popup(next_popup_pos(), "SUN DISC!",
                    Color(0.62, 0.38, 0.04))
            add_score(75 if gold else 25, next_popup_pos(),
                Color(0.62, 0.38, 0.04))
            burst(Vector2(p.x - cam, p.y),
                Color(1.0, 0.80, 0.30), 15, 230.0)
            sfx("collect", 1.0 + float(gem_got % 8) * 0.05)

func check_door() -> void:
    if finished or not on_ground:
        return
    if px >= door_x - 26.0:
        finished = true
        var bonus: int = 250 + hearts * 100 + gem_got * 15 \
            + lifts * 20
        add_score(bonus, next_popup_pos(),
            Color(0.62, 0.38, 0.04))
        burst(Vector2(px - cam, py - 90.0), accent(), 34, 340.0)
        burst(Vector2(px - cam - 90.0, py - 140.0),
            accent2(), 22, 280.0)
        game_over(true,
            "Temple reached! Scarabs %d of %d, geyser lifts %d."
            % [gem_got, gems.size(), lifts])

func hud_text() -> String:
    var hearts_s: String = ""
    for i in 3:
        hearts_s += ("♥" if i < hearts else "♡")
    return "%s  Scarab %d" % [hearts_s, gem_got]

# ---------------------------------------------------------------- drawing
func ellipse_pts(centre: Vector2, rx: float, ry: float) -> PackedVector2Array:
    var pts := PackedVector2Array()
    for i in 26:
        var a: float = float(i) / 26.0 * TAU
        pts.append(centre + Vector2(cos(a) * rx, sin(a) * ry))
    return pts

func draw_game(c: Control) -> void:
    draw_backdrop(c)
    for i in geysers.size():
        draw_geyser(c, i)
    for i in plats.size():
        draw_plat(c, i)
    draw_door(c)
    for i in gems.size():
        var g: Dictionary = gems[i]
        if bool(g["taken"]):
            continue
        var p := Vector2(float(g["x"]) - cam,
            float(g["y"]) + sin(game_t * 2.6
            + float(g["phase"])) * 7.0)
        if p.x > -60.0 and p.x < W() + 60.0:
            draw_scarab(c, p, bool(g["gold"]))
    draw_explorer(c)
    draw_status(c)
    draw_controls(c)
    if door_x - cam > W() - 40.0:
        var ap := Vector2(W() - 56.0, 196.0
            + sin(game_t * 5.0) * 7.0)
        c.draw_circle(ap, 34.0, Color(0.45, 0.20, 0.08, 0.40))
        c.draw_polygon(PackedVector2Array([ap + Vector2(-14, -30),
            ap + Vector2(-14, 30), ap + Vector2(20, 0)]),
            PackedColorArray([Color(0.55, 0.26, 0.10)]))

func draw_backdrop(c: Control) -> void:
    var w: float = W()
    var h: float = H()
    # low desert sun with a halo
    var sun := Vector2(w * 0.80 - fmod(cam * 0.03, 160.0), 128.0)
    c.draw_circle(sun, 96.0, Color(1.0, 0.92, 0.62, 0.35))
    c.draw_circle(sun, 62.0, Color(1.0, 0.88, 0.50, 0.95))
    c.draw_circle(sun, 48.0, Color(1.0, 0.95, 0.72))
    # heat shimmer bands
    for i in 3:
        var yy: float = 300.0 + float(i) * 90.0 \
            + sin(game_t * 1.4 + float(i) * 2.0) * 5.0
        c.draw_line(Vector2(0, yy), Vector2(w, yy + 14.0),
            Color(1.0, 0.95, 0.80, 0.10), 16.0, true)
    # pyramids on the far parallax layer
    for i in 4:
        var bx: float = fmod(float(i) * 760.0 - cam * 0.14,
            w + 900.0)
        if bx < 0.0:
            bx += w + 900.0
        bx -= 450.0
        var ph: float = 240.0 + hash01(float(i * 7 + 2)) * 90.0
        c.draw_polygon(PackedVector2Array([
            Vector2(bx - 300, 640), Vector2(bx, 640 - ph),
            Vector2(bx + 300, 640)]),
            PackedColorArray([Color(0.88, 0.62, 0.36, 0.55)]))
        c.draw_polygon(PackedVector2Array([
            Vector2(bx, 640 - ph), Vector2(bx + 300, 640),
            Vector2(bx + 60, 640)]),
            PackedColorArray([Color(0.78, 0.50, 0.28, 0.55)]))
    # ruined colonnade, nearer layer
    for i in 9:
        var cx2: float = fmod(float(i) * 330.0 - cam * 0.34,
            w + 660.0)
        if cx2 < 0.0:
            cx2 += w + 660.0
        cx2 -= 330.0
        var ch: float = 190.0 + hash01(float(i * 11 + 5)) * 190.0
        var broken: bool = i % 3 == 1
        if broken:
            ch *= 0.55
        rrect(c, Rect2(cx2 - 26, 652 - ch, 52, ch), 8,
            Color(0.80, 0.58, 0.34, 0.75))
        rrect(c, Rect2(cx2 - 38, 640 - ch, 76, 22), 7,
            Color(0.72, 0.48, 0.27, 0.80))
        if not broken:
            rrect(c, Rect2(cx2 - 38, 626 - ch, 76, 18), 7,
                Color(0.85, 0.63, 0.38, 0.80))
        for k in 3:
            c.draw_line(Vector2(cx2 - 14 + float(k) * 14, 648 - ch),
                Vector2(cx2 - 14 + float(k) * 14, 648),
                Color(0.62, 0.40, 0.22, 0.55), 4.0, true)
    # dune ridge behind the chasm
    var dune := PackedVector2Array()
    for i in 25:
        var dx: float = float(i) / 24.0 * (w + 80.0) - 40.0
        var dy: float = 618.0 + sin((dx + cam * 0.55) * 0.006) * 26.0
        dune.append(Vector2(dx, dy))
    dune.append(Vector2(w + 40, h))
    dune.append(Vector2(-40, h))
    c.draw_polygon(dune,
        PackedColorArray([Color(0.93, 0.70, 0.40, 0.85)]))
    # the chasm floor: shadowed sand far below
    rrect(c, Rect2(-10, 672, w + 20, h - 662), 16,
        Color(0.52, 0.32, 0.17))
    for i in 14:
        var fx: float = fmod(float(i) * 170.0 - cam * 0.9,
            w + 340.0)
        if fx < 0.0:
            fx += w + 340.0
        fx -= 170.0
        c.draw_polygon(ellipse_pts(Vector2(fx, 688.0),
            56.0, 15.0),
            PackedColorArray([Color(0.62, 0.40, 0.22)]))
        c.draw_circle(Vector2(fx + 70.0, 682.0), 7.0,
            Color(0.72, 0.50, 0.30))

func draw_geyser(c: Control, idx: int) -> void:
    var g: Dictionary = geysers[idx]
    var gx: float = float(g["x"]) - cam
    var base_y: float = float(g["base_y"])
    if gx < -220.0 or gx > W() + 220.0:
        return
    var erupting: bool = geyser_erupting(g)
    var warning: bool = geyser_warning(g)
    var shake_x: float = 0.0
    if warning:
        shake_x = sin(game_t * 46.0) * 3.5
    if erupting:
        # layered sand column, widest at the vent
        var ph: float = geyser_phase(g)
        var grow: float = clampf(ph / 0.22, 0.0, 1.0) \
            * clampf((1.75 - ph) / 0.30, 0.0, 1.0)
        var col_h: float = 405.0 * grow
        for layer in 3:
            var half_w: float = 52.0 - float(layer) * 13.0
            var sway: float = sin(game_t * 7.0
                + float(layer) * 1.7) * 9.0
            var col: Color = Color(0.96, 0.78, 0.46,
                0.30 + float(layer) * 0.20)
            c.draw_polygon(PackedVector2Array([
                Vector2(gx - half_w, base_y),
                Vector2(gx - half_w * 0.55 + sway, base_y - col_h),
                Vector2(gx + half_w * 0.55 + sway, base_y - col_h),
                Vector2(gx + half_w, base_y)]),
                PackedColorArray([col]))
        # grains streaming upward inside the column
        for i in 16:
            var t: float = fmod(game_t * 1.9
                + hash01(float(i * 13 + idx * 7)), 1.0)
            var gy: float = base_y - t * col_h
            var gw: float = lerpf(44.0, 22.0, t)
            var gx2: float = gx + (hash01(float(i * 29)) - 0.5) \
                * 2.0 * gw
            c.draw_circle(Vector2(gx2, gy), 4.5 - t * 1.8,
                Color(0.99, 0.86, 0.56, 0.95))
        c.draw_polygon(ellipse_pts(
            Vector2(gx, base_y - col_h), 58.0 * grow, 20.0),
            PackedColorArray([Color(0.97, 0.82, 0.52, 0.75)]))
    # the vent mound itself is drawn as a platform; here the
    # dark vent mouth and its warning bubbles
    c.draw_polygon(ellipse_pts(
        Vector2(gx + shake_x, base_y + 4.0), 44.0, 13.0),
        PackedColorArray([Color(0.34, 0.20, 0.11)]))
    c.draw_polygon(ellipse_pts(
        Vector2(gx + shake_x, base_y + 2.0), 30.0, 9.0),
        PackedColorArray([Color(0.16, 0.09, 0.05)]))
    if warning:
        for i in 5:
            var bt: float = fmod(game_t * 2.4
                + float(i) * 0.21, 1.0)
            var bp := Vector2(gx + (hash01(float(i * 17)) - 0.5)
                * 62.0, base_y - 6.0 - bt * 44.0)
            c.draw_circle(bp, 4.0 + bt * 5.0,
                Color(0.97, 0.82, 0.52, 0.9 - bt * 0.5))
        var warn_p := Vector2(gx, base_y - 84.0
            + sin(game_t * 8.0) * 5.0)
        c.draw_circle(warn_p, 25.0, Color(0.72, 0.22, 0.10, 0.92))
        dtext(c, "!", warn_p, 36, Color.WHITE)

func draw_plat(c: Control, idx: int) -> void:
    var p: Dictionary = plats[idx]
    var x: float = float(p["x"]) - cam
    var w: float = float(p["w"])
    var y: float = float(p["y"])
    if x + w < -90.0 or x > W() + 90.0:
        return
    var kind: String = str(p["kind"])
    if kind == "mound":
        # sand mound the vent sits in
        c.draw_polygon(PackedVector2Array([
            Vector2(x - 26, y + 78), Vector2(x + 18, y + 6),
            Vector2(x + w - 18, y + 6), Vector2(x + w + 26, y + 78)]),
            PackedColorArray([Color(0.92, 0.70, 0.40)]))
        rrect(c, Rect2(x, y, w, 26), 13,
            Color(0.96, 0.77, 0.47))
        for i in 6:
            var sx: float = x + 24.0 + float(i) * (w - 48.0) / 5.0
            c.draw_circle(Vector2(sx, y + 40.0
                + hash01(float(i * 7 + idx)) * 22.0), 5.0,
                Color(0.82, 0.58, 0.32))
        return
    var st: int = int(p["state"])
    if kind == "crumble" and st == 2:
        # ghost outline while the slab regrows
        var left: float = float(p["regrow_at"]) - game_t
        var a: float = clampf(0.55 - left * 0.09, 0.14, 0.5)
        rrect(c, Rect2(x, y, w, 30), 10,
            Color(0.85, 0.66, 0.42, a),
            Color(0.55, 0.36, 0.20, a + 0.25), 3)
        return
    var jx: float = 0.0
    var crack_frac: float = 0.0
    if kind == "crumble" and st == 1:
        var remain: float = float(p["collapse_at"]) - game_t
        crack_frac = clampf(1.0 - remain
            / maxf(0.1, float(p["crack_dur"])), 0.0, 1.0)
        jx = sin(game_t * (30.0 + crack_frac * 34.0)
            + float(idx)) * (1.0 + crack_frac * 3.4)
    x += jx
    # stone body tapering underneath, sand cap on top
    var body: Color = Color(0.78, 0.56, 0.33) \
        if kind == "solid" else Color(0.72, 0.50, 0.30)
    if kind == "crumble" and st == 1:
        body = body.lerp(Color(0.62, 0.30, 0.18), crack_frac * 0.65)
    c.draw_polygon(PackedVector2Array([
        Vector2(x, y + 8), Vector2(x + w, y + 8),
        Vector2(x + w - 30, y + 58), Vector2(x + 30, y + 58)]),
        PackedColorArray([body.darkened(0.16)]))
    rrect(c, Rect2(x - 4, y, w + 8, 30), 12, body)
    rrect(c, Rect2(x - 4, y, w + 8, 12), 6,
        Color(0.96, 0.77, 0.47))
    # block joints and hieroglyph ticks
    var joints: int = maxi(2, int(w / 110.0))
    for i in range(1, joints):
        var jxp: float = x + w * float(i) / float(joints)
        c.draw_line(Vector2(jxp, y + 13), Vector2(jxp, y + 28),
            Color(0.55, 0.36, 0.20, 0.8), 4.0, true)
    for i in 4:
        var hx: float = x + 26.0 + float(i) * (w - 52.0) / 3.0
        var glyph: int = int(hash01(float(idx * 31 + i * 7)) * 3.0)
        if glyph == 0:
            c.draw_circle(Vector2(hx, y + 40.0), 6.0,
                Color(0.50, 0.32, 0.18, 0.85))
        elif glyph == 1:
            c.draw_line(Vector2(hx - 8, y + 46), Vector2(hx, y + 33),
                Color(0.50, 0.32, 0.18, 0.85), 4.0, true)
            c.draw_line(Vector2(hx, y + 33), Vector2(hx + 8, y + 46),
                Color(0.50, 0.32, 0.18, 0.85), 4.0, true)
        else:
            c.draw_arc(Vector2(hx, y + 40.0), 7.0, 0, TAU, 14,
                Color(0.50, 0.32, 0.18, 0.85), 3.5, true)
    if kind == "crumble":
        # collapse-order number in a carved disc
        var np := Vector2(x + w * 0.5, y - 30.0)
        var disc: Color = Color(0.45, 0.26, 0.14, 0.92)
        if st == 1:
            disc = Color(0.72, 0.22, 0.10, 0.95)
        c.draw_circle(np, 21.0, disc)
        c.draw_arc(np, 21.0, 0, TAU, 24,
            Color(1.0, 0.90, 0.66, 0.9), 3.0, true)
        dtext(c, str(int(p["order"]) + 1), np, 28, Color.WHITE)
        if st == 1:
            # cracks spread with the countdown, dust sifts off
            var cracks: int = 2 + int(crack_frac * 5.0)
            for i in cracks:
                var cx0: float = x + 18.0 + hash01(
                    float(idx * 41 + i * 13)) * (w - 36.0)
                var pts := PackedVector2Array()
                var cp2 := Vector2(cx0, y + 4.0)
                pts.append(cp2)
                for k in 3:
                    cp2 += Vector2((hash01(float(i * 7 + k * 3
                        + idx)) - 0.5) * 30.0, 11.0)
                    pts.append(cp2)
                c.draw_polyline(pts, Color(0.30, 0.17, 0.09), 3.5, true)
            if crack_frac > 0.72:
                rrect(c, Rect2(x - 4, y, w + 8, 30), 12,
                    Color(0.85, 0.25, 0.12, 0.30
                    + 0.22 * sin(game_t * 18.0)))
    if bool(p["cp"]):
        draw_obelisk(c, x + 62.0, y, bool(p["visited"]))

func draw_obelisk(c: Control, x: float, y: float,
        visited: bool) -> void:
    c.draw_polygon(PackedVector2Array([
        Vector2(x - 15, y), Vector2(x - 10, y - 92),
        Vector2(x, y - 116), Vector2(x + 10, y - 92),
        Vector2(x + 15, y)]),
        PackedColorArray([Color(0.66, 0.45, 0.26)]))
    c.draw_polygon(PackedVector2Array([
        Vector2(x, y - 116), Vector2(x + 10, y - 92),
        Vector2(x + 15, y), Vector2(x, y)]),
        PackedColorArray([Color(0.55, 0.36, 0.20)]))
    c.draw_circle(Vector2(x, y - 70.0), 9.0,
        accent() if visited else Color(0.92, 0.88, 0.80))
    var wave: float = sin(game_t * 6.0 + x * 0.05) * 5.0
    c.draw_line(Vector2(x + 16, y), Vector2(x + 16, y - 104),
        Color(0.40, 0.26, 0.14), 6.0, true)
    c.draw_polygon(PackedVector2Array([
        Vector2(x + 16, y - 104),
        Vector2(x + 64, y - 92 + wave),
        Vector2(x + 16, y - 78)]),
        PackedColorArray([accent2() if visited
            else Color(0.95, 0.93, 0.88)]))

func draw_door(c: Control) -> void:
    var last: Dictionary = plats[plats.size() - 1]
    var dx: float = door_x - cam
    var dy: float = float(last["y"])
    if dx < -220.0 or dx > W() + 220.0:
        return
    c.draw_circle(Vector2(dx, dy - 96.0), 92.0,
        Color(1.0, 0.85, 0.40, 0.30
        + 0.08 * sin(game_t * 4.0)))
    # twin pylons and lintel
    for side in 2:
        var tx: float = dx + float(side * 2 - 1) * 78.0
        c.draw_polygon(PackedVector2Array([
            Vector2(tx - 30, dy), Vector2(tx - 20, dy - 196),
            Vector2(tx + 20, dy - 196), Vector2(tx + 30, dy)]),
            PackedColorArray([Color(0.74, 0.52, 0.30)]))
        rrect(c, Rect2(tx - 34, dy - 216, 68, 26), 8,
            Color(0.85, 0.35, 0.18))
        c.draw_circle(Vector2(tx, dy - 150.0), 11.0, accent())
        c.draw_circle(Vector2(tx, dy - 104.0), 8.0,
            Color(0.50, 0.32, 0.18))
    rrect(c, Rect2(dx - 112, dy - 238, 224, 34), 12,
        Color(0.80, 0.58, 0.34))
    c.draw_circle(Vector2(dx, dy - 221.0), 15.0, accent())
    c.draw_polygon(star_points(Vector2(dx, dy - 221.0),
        11.0, 5.0), PackedColorArray([Color(0.62, 0.30, 0.08)]))
    # glowing doorway
    rrect(c, Rect2(dx - 52, dy - 196, 104, 196), 16,
        Color(0.30, 0.17, 0.09))
    rrect(c, Rect2(dx - 40, dy - 184, 80, 184), 12,
        Color(1.0, 0.82, 0.38, 0.92))
    rrect(c, Rect2(dx - 28, dy - 172, 56, 172), 10,
        Color(1.0, 0.92, 0.62))
    rrect(c, Rect2(dx - 64, dy - 268, 128, 42), 21,
        Color(0.35, 0.18, 0.10, 0.90),
        Color(1, 1, 1, 0.55), 2)
    dtext(c, "TEMPLE", Vector2(dx, dy - 247.0), 27, accent())

func draw_scarab(c: Control, p: Vector2, gold: bool) -> void:
    var body: Color = Color(1.0, 0.84, 0.22) if gold \
        else Color(0.20, 0.62, 0.62)
    c.draw_circle(p, 30.0, Color(body, 0.28))
    for side in 2:
        for leg in 3:
            var ly: float = -8.0 + float(leg) * 10.0
            var dirf: float = float(side * 2 - 1)
            c.draw_line(p + Vector2(dirf * 13.0, ly),
                p + Vector2(dirf * 27.0, ly + 8.0),
                Color(0.25, 0.18, 0.10), 4.5, true)
    c.draw_polygon(ellipse_pts(p, 19.0, 23.0),
        PackedColorArray([body]))
    c.draw_polygon(ellipse_pts(p + Vector2(-6, -7), 8.0, 12.0),
        PackedColorArray([body.lightened(0.35)]))
    c.draw_line(p + Vector2(0, -20), p + Vector2(0, 20),
        Color(0.25, 0.18, 0.10, 0.7), 3.5, true)
    c.draw_circle(p + Vector2(0, -25), 9.0,
        body.darkened(0.18))
    if gold:
        c.draw_polygon(star_points(p + Vector2(20, -20),
            11.0, 5.0),
            PackedColorArray([Color(1.0, 0.95, 0.60)]))

func draw_explorer(c: Control) -> void:
    var p := Vector2(px - cam, py)
    if invuln_t > 0.0 and int(game_t * 14.0) % 2 == 0:
        return
    var squash: float = 1.0 - squash_t * 1.1
    var f: float = float(face)
    # soft shadow on the platform below
    if on_ground and not ground_plat.is_empty():
        c.draw_polygon(ellipse_pts(
            Vector2(p.x, float(ground_plat["y"]) + 8.0),
            30.0, 8.0),
            PackedColorArray([Color(0.40, 0.22, 0.10, 0.35)]))
    # scarf streaming behind
    var scarf_prev: Vector2 = p + Vector2(-f * 12.0, -24.0)
    for i in range(1, 5):
        var t: float = float(i) / 4.0
        var sp: Vector2 = p + Vector2(
            -f * (12.0 + 34.0 * t),
            -24.0 + 12.0 * t + sin(game_t * 9.0 + t * 5.0) * 5.0)
        c.draw_line(scarf_prev, sp, Color(0.85, 0.35, 0.18),
            10.0 - t * 4.0, true)
        scarf_prev = sp
    # legs: run cycle on stone, tucked in the air
    var trouser := Color(0.42, 0.34, 0.24)
    if on_ground and absf(vx) > 30.0:
        for side in 2:
            var ph: float = run_phase + float(side) * PI
            var foot: Vector2 = p + Vector2(
                sin(ph) * 21.0, 24.0 - maxf(0.0, cos(ph)) * 10.0)
            c.draw_line(p + Vector2(0, 10), foot, trouser, 11.0, true)
            c.draw_circle(foot, 8.0, Color(0.35, 0.22, 0.14))
    else:
        for side2 in 2:
            var foot2: Vector2 = p + Vector2(
                float(side2 * 2 - 1) * 12.0, 26.0)
            c.draw_line(p + Vector2(0, 10), foot2, trouser, 11.0, true)
            c.draw_circle(foot2, 8.0, Color(0.35, 0.22, 0.14))
    # backpack, torso, belt
    rrect(c, Rect2(p.x - f * 30.0 - 13.0, p.y - 22.0, 26, 38),
        10, Color(0.55, 0.38, 0.20))
    rrect(c, Rect2(p.x - f * 30.0 - 13.0, p.y - 22.0, 26, 13),
        7, Color(0.85, 0.35, 0.18))
    c.draw_polygon(ellipse_pts(p + Vector2(0, -2),
        22.0, 26.0 * squash),
        PackedColorArray([Color(0.92, 0.84, 0.66)]))
    rrect(c, Rect2(p.x - 20.0, p.y + 8.0, 40, 11), 5,
        Color(0.45, 0.30, 0.16))
    c.draw_circle(p + Vector2(f * 6.0, 13.0), 6.0, accent())
    # arms pumping as he runs
    for side3 in 2:
        var swing_ph: float = sin(run_phase
            + float(side3) * PI) * 15.0 \
            if on_ground else -18.0
        var hand: Vector2 = p + Vector2(
            float(side3 * 2 - 1) * 25.0, swing_ph - 4.0)
        c.draw_line(p + Vector2(0, -14), hand,
            Color(0.92, 0.84, 0.66), 11.0, true)
        c.draw_circle(hand, 8.5, Color(0.88, 0.64, 0.44))
    # head with a wide-brim hat
    var head: Vector2 = p + Vector2(f * 4.0, -38.0)
    c.draw_circle(head, 20.0, Color(0.88, 0.64, 0.44))
    c.draw_circle(head + Vector2(f * 9.0, -3.0), 3.8,
        Color(0.18, 0.12, 0.08))
    c.draw_arc(head + Vector2(f * 6.0, 5.0), 7.0,
        0.15 * PI, 0.85 * PI, 12, Color(0.45, 0.26, 0.16), 3.5, true)
    c.draw_polygon(ellipse_pts(head + Vector2(0, -13.0),
        33.0, 9.0), PackedColorArray([Color(0.78, 0.58, 0.30)]))
    c.draw_polygon(ellipse_pts(head + Vector2(0, -19.0),
        20.0, 13.0), PackedColorArray([Color(0.85, 0.65, 0.35)]))
    rrect(c, Rect2(head.x - 20.0, head.y - 17.0, 40, 8), 4,
        Color(0.85, 0.35, 0.18))

func draw_status(c: Control) -> void:
    var pill := Rect2(W() * 0.5 - 270.0, 94.0, 540.0, 60.0)
    rrect(c, pill, 30, Color(0.35, 0.18, 0.10, 0.88),
        Color(1, 1, 1, 0.55), 2)
    var text: String = "Cross the ruins to the temple"
    var col: Color = Color.WHITE
    var near_geyser: bool = false
    var warn_geyser: bool = false
    var erupt_geyser: bool = false
    for i in geysers.size():
        var g: Dictionary = geysers[i]
        if absf(float(g["x"]) - px) < 430.0:
            near_geyser = true
            warn_geyser = geyser_warning(g)
            erupt_geyser = geyser_erupting(g)
    if on_ground and not ground_plat.is_empty() \
            and str(ground_plat["kind"]) == "crumble":
        text = "SLABS CRACKING — KEEP MOVING!"
        col = Color(1.0, 0.80, 0.55)
    elif erupt_geyser and near_geyser:
        text = "GEYSER UP — RIDE THE COLUMN!"
        col = Color(1.0, 0.90, 0.55)
    elif warn_geyser and near_geyser:
        text = "The vent rumbles... get ready"
        col = Color(1.0, 0.85, 0.60)
    elif near_geyser:
        text = "Wait on the mound for the geyser"
        col = Color(1.0, 0.92, 0.75)
    elif not on_ground:
        text = "Mind the numbered slabs"
        col = Color(1.0, 0.94, 0.80)
    dtext(c, text, Vector2(W() * 0.5, 124.0), 28, col)

func draw_controls(c: Control) -> void:
    var lr: Rect2 = left_rect()
    var rr: Rect2 = right_rect()
    var jr: Rect2 = jump_rect()
    rrect(c, lr, 24, accent().darkened(0.12) if held_left
        else panel_col(), Color(1, 1, 1, 0.65), 3)
    rrect(c, rr, 24, accent().darkened(0.12) if held_right
        else panel_col(), Color(1, 1, 1, 0.65), 3)
    rrect(c, jr, 24, accent2() if on_ground
        else panel_col(), Color(1, 1, 1, 0.75), 3)
    dtext(c, "◀", lr.get_center(), 52, Color.WHITE)
    dtext(c, "▶", rr.get_center(), 52, Color.WHITE)
    dtext(c, "JUMP", jr.get_center(), 38, Color.WHITE)

# ---------------------------------------------------------------- bot
# Runs the ruin route for real: jumps gaps and rises, sprints
# the numbered chains before they drop, and at a vent mound
# walks to the vent centre, waits out the rumble, then steers
# right once the column has lifted it above the high ledge.
# The ruin is long enough that it is still mid-crossing, with
# scarabs banked, at the last screenshot.
func selftest_step(_i: int) -> void:
    if finished or plats.is_empty():
        return
    held_left = false
    held_right = false
    # at a vent mound: centre on the vent and wait for lift
    for i in geysers.size():
        var g: Dictionary = geysers[i]
        var gx: float = float(g["x"])
        if absf(px - gx) < 300.0 and py > 470.0:
            if px < gx - 14.0:
                held_right = true
            elif px > gx + 14.0:
                held_left = true
            return
        if absf(px - gx) < 300.0 and py <= 470.0 \
                and not on_ground and vy < -80.0:
            # riding the column: drift right toward the ledge
            if py < 300.0:
                held_right = true
            return
    held_right = true
    if not on_ground and vy > 0.0:
        # brake over a platform below so the jump drops onto
        # it instead of sailing past the checkpoint or mound
        var feet: float = py + PLAYER_R
        for j in plats.size():
            var bp: Dictionary = plats[j]
            if int(bp["state"]) == 2:
                continue
            if px + 30.0 >= float(bp["x"]) \
                    and px + 30.0 <= float(bp["x"]) + float(bp["w"]) \
                    and float(bp["y"]) >= feet \
                    and float(bp["y"]) <= feet + 230.0:
                held_right = false
    if on_ground and not ground_plat.is_empty():
        var edge: float = float(ground_plat["x"]) \
            + float(ground_plat["w"])
        var cur_y: float = float(ground_plat["y"])
        # nearest intact platform starting past this edge
        var next_x: float = 1.0e9
        var next_y: float = cur_y
        for j in plats.size():
            var p: Dictionary = plats[j]
            if int(p["state"]) == 2:
                continue
            var sx: float = float(p["x"])
            if sx >= edge - 6.0 and sx < next_x:
                next_x = sx
                next_y = float(p["y"])
        if next_x < 1.0e8 and edge - px < 80.0:
            var gap: float = next_x - edge
            var rise: float = cur_y - next_y
            if gap > 108.0 or rise > 38.0:
                do_jump()

# Menu motif (extracted verbatim from core draw_menu_art, "desertruin" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, bob: float) -> void:
    center.y += 26
    # desert ruin panel: numbered slabs cracking in
    # sequence over the chasm, a sand geyser lifting
    # the explorer toward the temple ledge
    var drp_panel := Rect2(center + Vector2(-196, -152),
        Vector2(392, 304))
    rrect(c, drp_panel, 30, Color(0.98, 0.62, 0.30))
    # low sun with halo
    var drp_sun: Vector2 = center + Vector2(128, -96)
    c.draw_circle(drp_sun, 58.0,
        Color(1.0, 0.92, 0.62, 0.40))
    c.draw_circle(drp_sun, 40.0, Color(1.0, 0.95, 0.72))
    # pyramids on the horizon
    for drp_pyr in 2:
        var drp_px: float = -118.0 + float(drp_pyr) * 196.0
        var drp_ph: float = 118.0 - float(drp_pyr) * 34.0
        c.draw_polygon(PackedVector2Array([
            center + Vector2(drp_px - 104, 96),
            center + Vector2(drp_px, 96.0 - drp_ph),
            center + Vector2(drp_px + 104, 96)]),
            PackedColorArray([Color(0.88, 0.62, 0.36)]))
        c.draw_polygon(PackedVector2Array([
            center + Vector2(drp_px, 96.0 - drp_ph),
            center + Vector2(drp_px + 104, 96),
            center + Vector2(drp_px + 22, 96)]),
            PackedColorArray([Color(0.78, 0.50, 0.28)]))
    # broken colonnade silhouettes
    for drp_col in 3:
        var drp_cx: float = -168.0 + float(drp_col) * 62.0
        var drp_ch: float = 132.0 \
            - float(drp_col % 2) * 46.0
        rrect(c, Rect2(center + Vector2(drp_cx - 13,
            96.0 - drp_ch), Vector2(26, drp_ch)), 6,
            Color(0.80, 0.58, 0.34))
        rrect(c, Rect2(center + Vector2(drp_cx - 19,
            88.0 - drp_ch), Vector2(38, 14)), 5,
            Color(0.72, 0.48, 0.27))
    # chasm shadow along the bottom
    rrect(c, Rect2(center + Vector2(-196, 116),
        Vector2(392, 36)), 14, Color(0.52, 0.32, 0.17))
    # start ledge with an obelisk checkpoint
    rrect(c, Rect2(center + Vector2(-196, 52),
        Vector2(118, 26)), 10, Color(0.78, 0.56, 0.33))
    rrect(c, Rect2(center + Vector2(-196, 52),
        Vector2(118, 11)), 5, Color(0.96, 0.77, 0.47))
    c.draw_polygon(PackedVector2Array([
        center + Vector2(-158, 52),
        center + Vector2(-152, -22),
        center + Vector2(-146, -40),
        center + Vector2(-140, -22),
        center + Vector2(-134, 52)]),
        PackedColorArray([Color(0.66, 0.45, 0.26)]))
    c.draw_circle(center + Vector2(-146, -6), 7.0, accent())
    # three numbered slabs, cracks spreading in order
    for drp_slab in 3:
        var drp_sx: float = -58.0 + float(drp_slab) * 74.0
        var drp_sy: float = 34.0 - float(drp_slab) * 16.0
        var drp_jx: float = sin(time_alive * 34.0
            + float(drp_slab) * 2.0) \
            * (0.6 + float(drp_slab) * 0.9)
        var drp_rect := Rect2(center + Vector2(
            drp_sx + drp_jx, drp_sy), Vector2(58, 22))
        rrect(c, drp_rect, 9, Color(0.72, 0.50, 0.30)
            .lerp(Color(0.62, 0.30, 0.18),
            0.22 + float(drp_slab) * 0.26))
        rrect(c, Rect2(drp_rect.position,
            Vector2(58, 9)), 4, Color(0.96, 0.77, 0.47))
        for drp_crack in drp_slab + 1:
            var drp_kx: float = drp_sx + drp_jx + 12.0 \
                + float(drp_crack) * 15.0
            c.draw_line(center + Vector2(drp_kx, drp_sy + 3),
                center + Vector2(drp_kx - 6, drp_sy + 13),
                Color(0.30, 0.17, 0.09), 3.0, true)
            c.draw_line(center + Vector2(drp_kx - 6,
                drp_sy + 13),
                center + Vector2(drp_kx + 3, drp_sy + 20),
                Color(0.30, 0.17, 0.09), 3.0, true)
        var drp_np: Vector2 = center + Vector2(
            drp_sx + 29.0, drp_sy - 24.0)
        c.draw_circle(drp_np, 16.0,
            Color(0.72, 0.22, 0.10))
        c.draw_arc(drp_np, 16.0, 0, TAU, 22,
            Color(1.0, 0.90, 0.66), 2.5, true)
    # temple ledge, high at the right
    rrect(c, Rect2(center + Vector2(118, -64),
        Vector2(78, 24)), 10, Color(0.78, 0.56, 0.33))
    rrect(c, Rect2(center + Vector2(118, -64),
        Vector2(78, 10)), 5, Color(0.96, 0.77, 0.47))
    rrect(c, Rect2(center + Vector2(140, -138),
        Vector2(40, 74)), 8, Color(0.30, 0.17, 0.09))
    rrect(c, Rect2(center + Vector2(147, -130),
        Vector2(26, 66)), 7, Color(1.0, 0.85, 0.42))
    rrect(c, Rect2(center + Vector2(130, -152),
        Vector2(60, 16)), 7, Color(0.85, 0.35, 0.18))
    c.draw_polygon(star_points(center + Vector2(160, -144),
        9.0, 4.0),
        PackedColorArray([Color(1.0, 0.95, 0.62)]))
    # sand geyser erupting under the explorer
    var drp_gx: float = 86.0
    for drp_layer in 3:
        var drp_hw: float = 34.0 - float(drp_layer) * 9.0
        var drp_sway: float = sin(time_alive * 7.0
            + float(drp_layer) * 1.7) * 6.0
        c.draw_polygon(PackedVector2Array([
            center + Vector2(drp_gx - drp_hw, 118),
            center + Vector2(drp_gx - drp_hw * 0.55
                + drp_sway, -34),
            center + Vector2(drp_gx + drp_hw * 0.55
                + drp_sway, -34),
            center + Vector2(drp_gx + drp_hw, 118)]),
            PackedColorArray([Color(0.97, 0.82, 0.52,
                0.42 + float(drp_layer) * 0.20)]))
    for drp_grain in 12:
        var drp_gt: float = fmod(time_alive * 1.9
            + float(drp_grain) * 0.37, 1.0)
        c.draw_circle(center + Vector2(
            drp_gx + sin(float(drp_grain) * 7.3) * 22.0
            * (1.0 - drp_gt * 0.5),
            112.0 - drp_gt * 142.0), 3.6,
            Color(0.99, 0.88, 0.58))
    c.draw_polygon(PackedVector2Array([
        center + Vector2(drp_gx - 52, 128),
        center + Vector2(drp_gx - 30, 106),
        center + Vector2(drp_gx + 30, 106),
        center + Vector2(drp_gx + 52, 128)]),
        PackedColorArray([Color(0.92, 0.70, 0.40)]))
    # explorer riding the column, hat and scarf flying
    var drp_hero: Vector2 = center + Vector2(drp_gx,
        -58.0 + bob * 0.7)
    c.draw_line(drp_hero + Vector2(-10, -16),
        drp_hero + Vector2(-40, -6
        + sin(time_alive * 9.0) * 5.0),
        Color(0.85, 0.35, 0.18), 9.0, true)
    for drp_leg in 2:
        var drp_foot: Vector2 = drp_hero + Vector2(
            float(drp_leg * 2 - 1) * 13.0, 30.0)
        c.draw_line(drp_hero + Vector2(0, 12), drp_foot,
            Color(0.42, 0.34, 0.24), 11.0, true)
        c.draw_circle(drp_foot, 8.0,
            Color(0.35, 0.22, 0.14))
    rrect(c, Rect2(drp_hero + Vector2(-34, -20),
        Vector2(24, 36)), 9, Color(0.55, 0.38, 0.20))
    c.draw_circle(drp_hero + Vector2(0, -2), 23.0,
        Color(0.92, 0.84, 0.66))
    rrect(c, Rect2(drp_hero + Vector2(-19, 8),
        Vector2(38, 10)), 5, Color(0.45, 0.30, 0.16))
    c.draw_line(drp_hero + Vector2(4, -12),
        drp_hero + Vector2(30, -30),
        Color(0.92, 0.84, 0.66), 11.0, true)
    c.draw_circle(drp_hero + Vector2(30, -30), 8.5,
        Color(0.88, 0.64, 0.44))
    var drp_head: Vector2 = drp_hero + Vector2(5, -36)
    c.draw_circle(drp_head, 19.0, Color(0.88, 0.64, 0.44))
    c.draw_circle(drp_head + Vector2(9, -3), 3.6,
        Color(0.18, 0.12, 0.08))
    c.draw_arc(drp_head + Vector2(6, 5), 7.0,
        0.15 * PI, 0.85 * PI, 12,
        Color(0.45, 0.26, 0.16), 3.5, true)
    rrect(c, Rect2(drp_head + Vector2(-32, -16),
        Vector2(64, 10)), 5, Color(0.78, 0.58, 0.30))
    c.draw_circle(drp_head + Vector2(0, -17), 15.0,
        Color(0.85, 0.65, 0.35))
    rrect(c, Rect2(drp_head + Vector2(-16, -16),
        Vector2(32, 7)), 3, accent2())
    # golden scarab over the slabs
    var drp_scarab: Vector2 = center + Vector2(-6, -52)
    c.draw_circle(drp_scarab, 24.0,
        Color(accent(), 0.30))
    c.draw_circle(drp_scarab, 15.0, accent())
    c.draw_line(drp_scarab + Vector2(0, -14),
        drp_scarab + Vector2(0, 14),
        Color(0.40, 0.26, 0.08), 3.5, true)
    c.draw_circle(drp_scarab + Vector2(0, -19), 7.0,
        accent().darkened(0.18))
    rrect(c, drp_panel, 30, Color(0, 0, 0, 0),
        Color(0.62, 0.34, 0.16), 8)
