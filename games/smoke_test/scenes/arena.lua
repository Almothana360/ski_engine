local Arena = {}

function Arena:on_enter(params)
    self.crates = {}
    self.speed = 9.80
    self.elapsed = 0.0
    self.headless_ticks = 0

    -- Bind gameplay controls
    engine.input.bind("pause_menu", "key_escape")
    engine.input.bind("pause_menu", "key_p")
    engine.input.bind("boom", "key_space")
    engine.input.bind("boom", "pad_a")
    engine.input.bind("spawn_crate", "key_e")

    -- Lighting, wind, and procedural hills synced to Jolt
    engine.env.apply_preset("day")
    engine.env.set_outline(true, 0.0025, { 0.08, 0.09, 0.14 })
    engine.terrain.create_hills(48, 80, 3.2, 80, 0, "green", true)
    engine.particles.set_wind(true, 1.0, 0.0, 0.35, 1.8)
    engine.particles.prewarm_leaves(0, 2.5, 0, 24)

    -- Shared primitive models
    self.player_model = engine.assets.load_primitive("cylinder", { radius = 0.45, height = 1.4, slices = 16 })
    self.crate_model  = engine.assets.load_primitive("cube", { width = 1.0, height = 1.0, length = 1.0 })

    -- Dynamic capsule driven by velocity so Jolt resolves crate & terrain collisions
    local start_y = engine.terrain.get_height(0, 0) + 0.15
    self.player = engine.entity.spawn({
        model = self.player_model,
        position = { 0, start_y, 0 },
        tint = "skyblue",
        tag = 1
    })
    self.player_body = engine.physics.attach(self.player, {
        shape = "capsule",
        motion = "dynamic",
        layer = "player",
        radius = 0.45,
        height = 1.4,
        offset = { 0, 0.7, 0 },
        mass = 60.0,
        friction = 0.0,
        restitution = 0.0,
        linear_damping = 0.0,
        gravity_factor = 1.0,
        lock_rotation = true,
        allow_sleeping = false
    })

    -- Top-down follow camera
    engine.camera.set_mode("topdown")
    engine.camera.set_topdown({ distance = 18.0, pitch_deg = 50.0, follow_damping = 8.0 })
    engine.camera.follow_entity(self.player, true)

    -- Drop initial physics crates around the player
    local count = (params and params.start_crates) or 6
    for i = 1, count do
        local ang = (i / count) * math.pi * 2.0
        self:spawn_crate(math.cos(ang) * 6.5, 6.0 + i * 0.6, math.sin(ang) * 6.5)
    end
end

function Arena:spawn_crate(x, y, z)
    local e = engine.entity.spawn({
        model = self.crate_model,
        position = { x, y, z },
        tint = "orange",
        tag = 2
    })
    local b = engine.physics.attach(e, {
        shape = "box",
        motion = "dynamic",
        layer = "prop",
        half_extents = 0.5,
        restitution = 0.25
    })
    self.crates[#self.crates + 1] = { ent = e, body = b }
end

function Arena:on_fixed_update(fdt)
    if engine.headless then return end

    local mx, my = engine.input.move()
    local vx, vz = 0.0, 0.0

    if mx ~= 0 or my ~= 0 then
        local rx, rz, fx, fz = engine.camera.planar_basis()
        vx = rx * mx - fx * my
        vz = rz * mx - fz * my
        local len = math.sqrt(vx * vx + vz * vz)
        if len > 0.001 then
            vx = (vx / len) * self.speed
            vz = (vz / len) * self.speed
        end
        local yaw = math.deg(math.atan(vx, vz))
        engine.physics.set_rotation(self.player_body, 0, yaw, 0, true)
    end

    -- Preserve Jolt vertical velocity so gravity and hill slopes work naturally
    local _, vy, _ = engine.physics.get_velocity(self.player_body)
    engine.physics.set_velocity(self.player_body, vx, vy or 0.0, vz)
end

function Arena:on_update(dt)
    self.elapsed = self.elapsed + dt

    -- Clean auto-exit when running in --headless CI mode
    if engine.headless then
        self.headless_ticks = self.headless_ticks + 1
        if self.headless_ticks >= 30 then
            engine.log("Smoke test headless run verified 30 ticks cleanly.")
            engine.scene.quit()
        end
        return
    end

    if engine.input.is_pressed("pause_menu") then
        engine.scene.push_overlay("pause", true)
        return
    end

    -- Read resolved position back from Jolt/Entity
    local px, py, pz = engine.entity.get_position(self.player)
    if not px then return end

    -- Radial explosion impulse on Space / Pad A
    if engine.input.is_pressed("boom") then
        engine.particles.spawn_small_explosion(px, py + 0.5, pz)
        engine.camera.add_shake(0.55)
        local near = engine.physics.overlap_sphere(px, py, pz, 9.0, { "prop" })
        for _, eid in ipairs(near) do
            local b = engine.physics.get_body(eid)
            local ex, ey, ez = engine.entity.get_position(eid)
            if b and ex then
                local dx, dz = ex - px, ez - pz
                local d = math.max(0.5, math.sqrt(dx * dx + dz * dz))
                engine.physics.apply_impulse(b, (dx / d) * 14.0, 12.0, (dz / d) * 14.0)
            end
        end
    end

    -- Drop new crate at cursor world hit on E
    if engine.input.is_pressed("spawn_crate") then
        local wx, wy, wz, hit = engine.input.mouse_world()
        if hit then
            self:spawn_crate(wx, wy + 5.0, wz)
        else
            self:spawn_crate(px, py + 6.0, pz)
        end
    end
end

function Arena:on_draw_ui()
    local hud = engine.ui.anchor_rect("top_left", 16, 48, 360, 108)
    engine.ui.panel(hud)
    engine.ui.label("SKI ENGINE SMOKE TEST", hud.x + 14, hud.y + 12, 18, "gold", "left")
    engine.ui.label("WASD / Stick: Move   |   Space: Blast", hud.x + 14, hud.y + 40, 15, "white", "left")
    engine.ui.label("E: Drop Crate  |  P/Esc: Pause  |  F6: Reload", hud.x + 14, hud.y + 62, 14, "skyblue", "left")
    engine.ui.label(string.format("Entities: %d   |   Time: %.1fs", engine.entity.count(), self.elapsed),
                    hud.x + 14, hud.y + 84, 14, "gray", "left")
end

return Arena