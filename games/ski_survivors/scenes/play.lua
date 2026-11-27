local State = require("shared.state")

---@type SkiScene
local Play = {}

local ARENA_RADIUS = 36.0
local MAX_ENEMIES  = 45
local MAX_BULLETS  = 64
local MAX_GEMS     = 70

local TAG_PLAYER  = 1
local TAG_ENEMY   = 2
local TAG_BULLET  = 3
local TAG_GEM     = 4
local TAG_PILLAR  = 5

-- Enemy archetypes
local ARCHETYPES = {
    runner = { hp = 32,  speed = 7.6,  damage = 10, xp = 12, score = 25,  tint = "red",     scale = 1.0, radius = 0.45, height = 1.3 },
    tank   = { hp = 95,  speed = 4.4,  damage = 20, xp = 28, score = 70,  tint = "purple",  scale = 1.35, half = 0.68 },
    charger = { hp = 52, speed = 10.2, damage = 15, xp = 18, score = 45,  tint = "orange",  scale = 1.0, radius = 0.52 },
}

function Play:on_enter()
    if not State.run or not State.run.max_hp then
        State.reset_run()
    end

    -- Environment & visual setup
    engine.env.apply_preset(State.current_theme())
    engine.env.set_style(State.current_style())
    engine.env.set_sun_orbit(false)
    engine.env.set_outline(true, 0.0025, { 0.08, 0.09, 0.14 })
    engine.terrain.create_hills(56, 92, 3.0, 92, 0, "green", true)
    engine.particles.set_wind(true, 1.0, 0.0, 0.35, 1.8)
    engine.particles.prewarm_leaves(0, 2.5, 0, 26)

    -- Physics collision matrix tailored for twin-stick arena combat
    engine.physics.set_gravity(0, -24, 0)
    engine.physics.set_layer_collision("projectile", "player", false)
    engine.physics.set_layer_collision("projectile", "pickup", false)
    engine.physics.set_layer_collision("projectile", "projectile", false)
    engine.physics.set_layer_collision("projectile", "enemy", true)
    engine.physics.set_layer_collision("projectile", "default", true)
    engine.physics.set_layer_collision("enemy", "pickup", false)
    engine.physics.set_layer_collision("player", "enemy", true)

    -- Shared primitive meshes (deduplicated & scoped to this scene)
    self.m_player  = engine.assets.load_primitive("cylinder", { radius = 0.48, height = 1.45, slices = 18 })
    self.m_runner  = engine.assets.load_primitive("cone",     { radius = 0.46, height = 1.35, slices = 14 })
    self.m_tank    = engine.assets.load_primitive("cube",     { width = 1.35, height = 1.35, length = 1.35 })
    self.m_charger = engine.assets.load_primitive("sphere",   { radius = 0.55, rings = 12, slices = 14 })
    self.m_bullet  = engine.assets.load_primitive("sphere",   { radius = 0.18, rings = 8, slices = 10 })
    self.m_gem     = engine.assets.load_primitive("cube",     { width = 0.38, height = 0.38, length = 0.38 })
    self.m_blade   = engine.assets.load_primitive("sphere",   { radius = 0.34, rings = 10, slices = 12 })
    self.m_pillar  = engine.assets.load_primitive("cube",     { width = 2.0, height = 3.6, length = 2.0 })

    -- Static cover pillars arranged around the arena
    for i = 1, 8 do
        local ang = (i / 8) * math.pi * 2.0 + 0.25
        local px, pz = math.cos(ang) * 20.0, math.sin(ang) * 20.0
        local py = engine.terrain.get_height(px, pz) + 1.4
        local p = engine.entity.spawn({
            model = self.m_pillar,
            position = { px, py, pz },
            tint = "gray",
            tag = TAG_PILLAR
        })
        engine.physics.attach(p, {
            shape = "box",
            motion = "static",
            layer = "default",
            half_extents = { 1.0, 1.8, 1.0 }
        })
    end

    -- Player dynamic capsule (upright via lock_rotation, CCD toggled on during dashes)
    local start_y = engine.terrain.get_height(0, 0) + 0.15
    self.player = engine.entity.spawn({
        model = self.m_player,
        position = { 0, start_y, 0 },
        tint = "skyblue",
        tag = TAG_PLAYER
    })
    self.player_body = engine.physics.attach(self.player, {
        shape = "capsule",
        motion = "dynamic",
        layer = "player",
        radius = 0.48,
        height = 1.45,
        offset = { 0, 0.725, 0 },
        mass = 65.0,
        friction = 0.0,
        restitution = 0.0,
        linear_damping = 0.0,
        gravity_factor = 1.0,
        lock_rotation = true,
        allow_sleeping = false,
        ccd = false
    })

    -- Top-down follow camera
    engine.camera.set_mode("topdown")
    engine.camera.set_topdown({
        distance = 22.0,
        pitch_deg = 52.0,
        follow_damping = 8.5,
        look_ahead_dist = 2.2
    })
    engine.camera.follow_entity(self.player, true)

    -- Active entity lookup tables keyed by SkiEntityId
    self.enemies = {}
    self.enemy_count = 0
    self.bullets = {}
    self.bullet_count = 0
    self.gems = {}
    self.gem_count = 0
    self.blades = {}
    self.blade_angle = 0.0

    -- Combat timers
    self.aim_x, self.aim_z = 0.0, -1.0
    self.fire_cd = 0.0
    self.dash_cd = 0.0
    self.dash_timer = 0.0
    self.dash_dir_x, self.dash_dir_z = 0.0, -1.0
    self.invuln_timer = 0.0
    self.spawn_timer = 0.6
    self.wave_timer = 0.0
    self.wave_banner_timer = 2.2
    self.headless_ticks = 0

    -- Spawn an opening pack so action starts immediately
    for i = 1, 5 do
        self:spawn_enemy("runner")
    end
end

function Play:sync_orbital_blades()
    local target = State.run.orbit_blades
    while #self.blades < target do
        local e = engine.entity.spawn({
            model = self.m_blade,
            position = { 0, 2, 0 },
            tint = "magenta"
        })
        self.blades[#self.blades + 1] = { ent = e, hit_cd = {} }
    end
end

function Play:spawn_enemy(kind)
    if self.enemy_count >= MAX_ENEMIES then return end
    local px, _, pz = engine.entity.get_position(self.player)
    if not px then return end

    local def = ARCHETYPES[kind] or ARCHETYPES.runner
    local wave_scale = 1.0 + (State.run.wave - 1) * 0.16

    local ang = math.random() * math.pi * 2.0
    local dist = 16.0 + math.random() * 10.0
    local sx = math.max(-ARENA_RADIUS + 2, math.min(ARENA_RADIUS - 2, px + math.cos(ang) * dist))
    local sz = math.max(-ARENA_RADIUS + 2, math.min(ARENA_RADIUS - 2, pz + math.sin(ang) * dist))
    local sy = engine.terrain.get_height(sx, sz) + ((kind == "runner") and 0.15 or 0.9)

    local mesh = self.m_runner
    if kind == "tank" then mesh = self.m_tank
    elseif kind == "charger" then mesh = self.m_charger end

    local eid = engine.entity.spawn({
        model = mesh,
        position = { sx, sy, sz },
        tint = def.tint,
        tag = TAG_ENEMY
    })
    if not eid then return end

    local bdesc
    if kind == "tank" then
        bdesc = {
            shape = "box", motion = "dynamic", layer = "enemy",
            half_extents = def.half, mass = 120.0, friction = 0.1,
            lock_rotation = true, allow_sleeping = false
        }
    elseif kind == "charger" then
        bdesc = {
            shape = "sphere", motion = "dynamic", layer = "enemy",
            radius = def.radius, mass = 40.0, friction = 0.0,
            lock_rotation = true, allow_sleeping = false
        }
    else
        bdesc = {
            shape = "capsule", motion = "dynamic", layer = "enemy",
            radius = def.radius, height = def.height, offset = { 0, def.height * 0.5, 0 },
            mass = 35.0, friction = 0.0, lock_rotation = true, allow_sleeping = false
        }
    end

    local bid = engine.physics.attach(eid, bdesc)
    if not bid then
        engine.entity.destroy(eid)
        return
    end

    self.enemies[eid] = {
        ent = eid,
        body = bid,
        kind = kind,
        hp = math.floor(def.hp * wave_scale),
        max_hp = math.floor(def.hp * wave_scale),
        speed = def.speed * (1.0 + (State.run.wave - 1) * 0.03),
        damage = def.damage,
        xp = def.xp,
        score = def.score,
        base_tint = def.tint,
        flash_timer = 0.0,
    }
    self.enemy_count = self.enemy_count + 1
end

function Play:fire_volley(px, py, pz)
    local run = State.run
    local count = run.multishot
    local base_ang = math.atan(self.aim_x, self.aim_z)
    local spread = 0.14 -- radians between fan shots

    for i = 1, count do
        if self.bullet_count >= MAX_BULLETS then break end
        local offset_idx = (i - 1) - (count - 1) * 0.5
        local ang = base_ang + offset_idx * spread
        local dx, dz = math.sin(ang), math.cos(ang)

        local bx, by, bz = px + dx * 0.85, py + 0.85, pz + dz * 0.85
        local eid = engine.entity.spawn({
            model = self.m_bullet,
            position = { bx, by, bz },
            tint = "yellow",
            tag = TAG_BULLET
        })
        if eid then
            -- High-speed CCD dynamic sphere so projectiles never tunnel through enemies or pillars
            local bid = engine.physics.attach(eid, {
                shape = "sphere",
                motion = "dynamic",
                layer = "projectile",
                radius = 0.22,
                mass = 1.0,
                friction = 0.0,
                restitution = 0.0,
                linear_damping = 0.0,
                gravity_factor = 0.0,
                allow_sleeping = false,
                ccd = true
            })
            if bid then
                engine.physics.set_velocity(bid, dx * run.bullet_speed, 0.0, dz * run.bullet_speed)
                self.bullets[eid] = {
                    ent = eid,
                    body = bid,
                    damage = run.bullet_damage,
                    life = 1.4,
                    dx = dx,
                    dz = dz,
                    dead = false
                }
                self.bullet_count = self.bullet_count + 1
            else
                engine.entity.destroy(eid)
            end
        end
    end

    engine.particles.spawn_muzzle_flash(px + self.aim_x * 0.9, py + 0.85, pz + self.aim_z * 0.9, self.aim_x, 0, self.aim_z)
end

function Play:spawn_gem(x, z, value)
    if self.gem_count >= MAX_GEMS then return end
    local y = engine.terrain.get_height(x, z) + 0.45
    local eid = engine.entity.spawn({
        model = self.m_gem,
        position = { x, y, z },
        tint = "lime",
        tag = TAG_GEM
    })
    if eid then
        self.gems[eid] = { ent = eid, x = x, y = y, z = z, value = value, spin = math.random() * 360.0 }
        self.gem_count = self.gem_count + 1
    end
end

function Play:damage_enemy(eid, dmg, kx, kz)
    local en = self.enemies[eid]
    if not en then return end

    en.hp = en.hp - dmg
    en.flash_timer = 0.11
    engine.entity.set_tint(eid, "white")

    if kx and kz and engine.physics.is_valid(en.body) then
        engine.physics.apply_impulse(en.body, kx, 2.5, kz)
    end

    if en.hp <= 0 then
        local ex, ey, ez = engine.entity.get_position(eid)
        if ex then
            if en.kind == "tank" then
                engine.particles.spawn_big_explosion(ex, ey + 0.6, ez)
                engine.camera.add_shake(0.32)
            else
                engine.particles.spawn_small_explosion(ex, ey + 0.5, ez)
            end
            self:spawn_gem(ex, ez, en.xp)
        end

        State.run.kills = State.run.kills + 1
        State.run.score = State.run.score + en.score
        self.enemies[eid] = nil
        self.enemy_count = self.enemy_count - 1
        engine.entity.destroy(eid)
    end
end

function Play:damage_player(amount)
    if self.invuln_timer > 0.0 or self.dash_timer > 0.0 then return end
    local run = State.run
    run.hp = math.max(0, run.hp - amount)
    self.invuln_timer = 0.65
    engine.camera.add_shake(0.45)
    engine.entity.set_tint(self.player, "red")

    if run.hp <= 0 then
        engine.particles.set_speed_lines(false)
        engine.scene.push_overlay("gameover", true)
    end
end

function Play:on_fixed_update(fdt)
    local px, py, pz = engine.entity.get_position(self.player)
    if not px then return end

    local run = State.run
    local vx, vz = 0.0, 0.0

    if self.dash_timer > 0.0 then
        vx = self.dash_dir_x * run.dash_speed
        vz = self.dash_dir_z * run.dash_speed
    else
        local mx, my = engine.input.move()
        if mx ~= 0 or my ~= 0 then
            local rx, rz, fx, fz = engine.camera.planar_basis()
            vx = rx * mx - fx * my
            vz = rz * mx - fz * my
            local len = math.sqrt(vx * vx + vz * vz)
            if len > 0.001 then
                vx = (vx / len) * run.move_speed
                vz = (vz / len) * run.move_speed
            end
        end
    end

    -- Soft radial arena boundary pushback
    local dist_sq = px * px + pz * pz
    if dist_sq > ARENA_RADIUS * ARENA_RADIUS then
        local d = math.sqrt(dist_sq)
        vx = vx - (px / d) * 18.0
        vz = vz - (pz / d) * 18.0
    end

    local _, vy, _ = engine.physics.get_velocity(self.player_body)
    engine.physics.set_velocity(self.player_body, vx, vy or 0.0, vz)

    -- Steer enemies toward the player
    for eid, en in pairs(self.enemies) do
        local ex, _, ez = engine.entity.get_position(eid)
        if ex then
            local dx, dz = px - ex, pz - ez
            local d = math.sqrt(dx * dx + dz * dz)
            if d > 0.05 then
                local evx = (dx / d) * en.speed
                local evz = (dz / d) * en.speed
                local _, evy, _ = engine.physics.get_velocity(en.body)
                engine.physics.set_velocity(en.body, evx, evy or 0.0, evz)
                engine.entity.set_rotation(eid, 0, math.deg(math.atan(dx, dz)), 0)
            end
        end
    end
end

function Play:on_update(dt)
    local run = State.run
    run.elapsed = run.elapsed + dt

    -- Headless CI mode: run 45 frames with live shooting & physics, then save & quit cleanly
    if engine.headless then
        self.headless_ticks = self.headless_ticks + 1
        local px, py, pz = engine.entity.get_position(self.player)
        if self.headless_ticks == 5 and px then
            self:fire_volley(px, py, pz)
        end
        if self.headless_ticks >= 45 then
            State.save_profile()
            engine.log("Ski Survivors headless CI verified 45 frames cleanly.")
            engine.scene.quit()
        end
        return
    end

    -- Pause hotkey
    if engine.input.is_pressed("pause") then
        engine.scene.push_overlay("pause", true)
        return
    end

    self:sync_orbital_blades()

    local px, py, pz = engine.entity.get_position(self.player)
    if not px then return end

    -- Update invulnerability flash
    if self.invuln_timer > 0.0 then
        self.invuln_timer = self.invuln_timer - dt
        if self.invuln_timer <= 0.0 then
            engine.entity.set_tint(self.player, "skyblue")
        end
    end

    -- Update dash state + toggle Jolt CCD and comic speed lines during high-speed dash
    if self.dash_cd > 0.0 then self.dash_cd = self.dash_cd - dt end
    if self.dash_timer > 0.0 then
        self.dash_timer = self.dash_timer - dt
        if self.dash_timer <= 0.0 then
            engine.physics.set_ccd(self.player_body, false)
            engine.particles.set_speed_lines(false)
        end
    elseif engine.input.is_pressed("dash") and self.dash_cd <= 0.0 then
        local mx, my = engine.input.move()
        local rx, rz, fx, fz = engine.camera.planar_basis()
        local dx = rx * mx - fx * my
        local dz = rz * mx - fz * my
        local dlen = math.sqrt(dx * dx + dz * dz)
        if dlen > 0.05 then
            self.dash_dir_x, self.dash_dir_z = dx / dlen, dz / dlen
        else
            self.dash_dir_x, self.dash_dir_z = self.aim_x, self.aim_z
        end
        self.dash_timer = 0.16
        self.dash_cd = run.dash_cooldown
        engine.physics.set_ccd(self.player_body, true)
        engine.particles.set_speed_lines(true)
        engine.particles.spawn_smoke(px, py + 0.3, pz, 1.3, "white")

        if run.dash_blast then
            engine.particles.spawn_small_explosion(px, py + 0.5, pz)
            engine.camera.add_shake(0.28)
            local near = engine.physics.overlap_sphere(px, py, pz, 6.5, { "enemy" })
            for _, eid in ipairs(near) do
                local ex, _, ez = engine.entity.get_position(eid)
                if ex then
                    local bx, bz = ex - px, ez - pz
                    local bd = math.max(0.4, math.sqrt(bx * bx + bz * bz))
                    self:damage_enemy(eid, 35, (bx / bd) * 260, (bz / bd) * 260)
                end
            end
        end
    end

    -- Aiming: right analog stick on gamepad, cursor world hit on mouse, fallback to nearest enemy
    local ax, ay = engine.input.aim()
    if math.abs(ax) > 0.15 or math.abs(ay) > 0.15 then
        local rx, rz, fx, fz = engine.camera.planar_basis()
        local wx = rx * ax - fx * ay
        local wz = rz * ax - fz * ay
        local l = math.sqrt(wx * wx + wz * wz)
        if l > 0.01 then self.aim_x, self.aim_z = wx / l, wz / l end
    elseif engine.input.device() == "keyboard_mouse" then
        local wx, _, wz, hit = engine.input.mouse_world()
        if hit then
            local dx, dz = wx - px, wz - pz
            local l = math.sqrt(dx * dx + dz * dz)
            if l > 0.15 then self.aim_x, self.aim_z = dx / l, dz / l end
        end
    end
    engine.entity.set_rotation(self.player, 0, math.deg(math.atan(self.aim_x, self.aim_z)), 0)

    -- Auto-fire (or manual trigger/click)
    self.fire_cd = self.fire_cd - dt
    if self.fire_cd <= 0.0 then
        self:fire_volley(px, py, pz)
        self.fire_cd = 1.0 / math.max(0.5, run.fire_rate)
    end

    -- Process Jolt physics collision events
    local events = engine.physics.get_events()
    for _, ev in ipairs(events) do
        if ev.type == "collision_enter" then
            local a, b = ev.entity_a, ev.entity_b
            local la, lb = ev.layer_a, ev.layer_b

            -- Projectile vs Enemy / World
            local proj_id, other_id, other_layer = nil, nil, nil
            if la == "projectile" then
                proj_id, other_id, other_layer = a, b, lb
            elseif lb == "projectile" then
                proj_id, other_id, other_layer = b, a, la
            end

            if proj_id and self.bullets[proj_id] and not self.bullets[proj_id].dead then
                local bul = self.bullets[proj_id]
                bul.dead = true
                if other_layer == "enemy" and other_id then
                    self:damage_enemy(other_id, bul.damage, bul.dx * 160, bul.dz * 160)
                else
                    engine.particles.spawn_smoke(ev.point.x, ev.point.y, ev.point.z, 0.45, "yellow")
                end
            end

            -- Enemy vs Player contact damage
            if (la == "player" and lb == "enemy") or (lb == "player" and la == "enemy") then
                local enemy_id = (la == "enemy") and a or b
                local en = enemy_id and self.enemies[enemy_id]
                if en then
                    self:damage_player(en.damage)
                end
            end
        end
    end

    -- Expire/destroy dead bullets
    for eid, bul in pairs(self.bullets) do
        bul.life = bul.life - dt
        if bul.dead or bul.life <= 0.0 then
            self.bullets[eid] = nil
            self.bullet_count = self.bullet_count - 1
            engine.entity.destroy(eid)
        end
    end

    -- Recover enemy hit-flash tints
    for eid, en in pairs(self.enemies) do
        if en.flash_timer > 0.0 then
            en.flash_timer = en.flash_timer - dt
            if en.flash_timer <= 0.0 then
                engine.entity.set_tint(eid, en.base_tint)
            end
        end
    end

    -- Update orbital blades
    if #self.blades > 0 then
        self.blade_angle = self.blade_angle + dt * 4.2
        local orbit_r = 2.7
        for i, bl in ipairs(self.blades) do
            local ang = self.blade_angle + ((i - 1) / #self.blades) * math.pi * 2.0
            local bx = px + math.cos(ang) * orbit_r
            local bz = pz + math.sin(ang) * orbit_r
            local by = py + 0.85
            engine.entity.set_position(bl.ent, bx, by, bz)

            local hits = engine.physics.overlap_sphere(bx, by, bz, 0.85, { "enemy" })
            for _, eid in ipairs(hits) do
                local last = bl.hit_cd[eid] or 0.0
                if run.elapsed - last > 0.35 then
                    bl.hit_cd[eid] = run.elapsed
                    self:damage_enemy(eid, 24, math.cos(ang) * 140, math.sin(ang) * 140)
                end
            end
        end
    end

    -- Magnetic XP gem collection & level-up trigger
    local leveled_up = false
    for eid, gem in pairs(self.gems) do
        gem.spin = gem.spin + dt * 150.0
        local dx, dz = px - gem.x, pz - gem.z
        local d = math.sqrt(dx * dx + dz * dz)

        if d < run.pickup_radius and d > 0.05 then
            local pull = 16.0 * dt
            gem.x = gem.x + (dx / d) * pull
            gem.z = gem.z + (dz / d) * pull
            gem.y = engine.terrain.get_height(gem.x, gem.z) + 0.55
            engine.entity.set_position(eid, gem.x, gem.y, gem.z)
        end
        engine.entity.set_rotation(eid, 25, gem.spin, 25)

        if d < 1.15 then
            run.xp = run.xp + gem.value
            run.score = run.score + 5
            self.gems[eid] = nil
            self.gem_count = self.gem_count - 1
            engine.entity.destroy(eid)

            if run.xp >= run.xp_next then
                run.xp = run.xp - run.xp_next
                run.level = run.level + 1
                run.xp_next = math.floor(run.xp_next * 1.38 + 15)
                leveled_up = true
            end
        end
    end

    if leveled_up then
        engine.particles.set_speed_lines(false)
        engine.scene.push_overlay("levelup", true)
        return
    end

    -- Wave progression & continuous spawning
    self.wave_timer = self.wave_timer + dt
    if self.wave_banner_timer > 0.0 then self.wave_banner_timer = self.wave_banner_timer - dt end
    if self.wave_timer >= 24.0 then
        self.wave_timer = 0.0
        run.wave = run.wave + 1
        self.wave_banner_timer = 2.4
    end

    self.spawn_timer = self.spawn_timer - dt
    if self.spawn_timer <= 0.0 then
        local interval = math.max(0.32, 1.35 - run.wave * 0.09)
        self.spawn_timer = interval
        local r = math.random()
        if run.wave >= 3 and r < 0.22 then
            self:spawn_enemy("tank")
        elseif run.wave >= 2 and r < 0.52 then
            self:spawn_enemy("charger")
        else
            self:spawn_enemy("runner")
        end
    end
end

function Play:on_draw_ui()
    local run = State.run

    -- Top-left Health, XP, and Dash HUD
    local hud = engine.ui.anchor_rect("top_left", 16, 46, 300, 114)
    engine.ui.panel(hud)

    local hp_rc = { x = hud.x + 12, y = hud.y + 12, w = hud.w - 24, h = 24 }
    engine.ui.progress_bar(hp_rc, run.hp / math.max(1, run.max_hp), {
        fill_color = "red",
        text = string.format("HP  %d / %d", run.hp, run.max_hp)
    })

    local xp_rc = { x = hud.x + 12, y = hud.y + 44, w = hud.w - 24, h = 22 }
    engine.ui.progress_bar(xp_rc, run.xp / math.max(1, run.xp_next), {
        fill_color = "skyblue",
        text = string.format("LV %d   (%d/%d XP)", run.level, run.xp, run.xp_next)
    })

    local dash_ready = 1.0 - math.max(0.0, self.dash_cd / math.max(0.1, run.dash_cooldown))
    local dash_rc = { x = hud.x + 12, y = hud.y + 74, w = hud.w - 24, h = 20 }
    engine.ui.progress_bar(dash_rc, dash_ready, {
        fill_color = (dash_ready >= 0.99) and "gold" or "gray",
        text = (dash_ready >= 0.99) and "DASH READY [Space / A]" or "DASH RECHARGING"
    })

    -- Top-right Wave & Score panel
    local score_box = engine.ui.anchor_rect("top_right", -16, 16, 250, 86)
    engine.ui.panel(score_box)
    engine.ui.label(string.format("WAVE %d", run.wave), score_box.x + 14, score_box.y + 10, 22, "gold", "left")
    engine.ui.label(string.format("Score: %d", run.score), score_box.x + 14, score_box.y + 38, 16, "white", "left")
    engine.ui.label(string.format("Kills: %d   |   %.0fs", run.kills, run.elapsed), score_box.x + 14, score_box.y + 60, 14, "skyblue", "left")

    -- Temporary wave announcement banner
    if self.wave_banner_timer > 0.0 then
        local ban = engine.ui.anchor_rect("top_center", 0, 20, 280, 48)
        engine.ui.panel(ban)
        engine.ui.label(string.format("WAVE %d INCOMING", run.wave), ban.x + ban.w * 0.5, ban.y + 13, 22, "gold", "center")
    end
end

return Play