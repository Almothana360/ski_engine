local State = require("shared.state")

---@type SkiScene
local Title = {}

function Title:on_enter()
    engine.ui.reset_focus()
    engine.env.apply_preset(State.current_theme())
    engine.env.set_style(State.current_style())
    engine.env.set_outline(true, 0.0025, { 0.08, 0.09, 0.14 })
    engine.env.set_sun_orbit(true, 0.08)

    engine.terrain.create_hills(48, 90, 3.8, 90, 0, "green", false)
    engine.particles.set_wind(true, 1.0, 0.0, 0.35, 2.0)
    engine.particles.prewarm_leaves(0, 2.5, 0, 28)

    -- Scenic centerpiece props for the live orbital background
    local hero_mesh   = engine.assets.load_primitive("cylinder", { radius = 0.55, height = 1.6, slices = 20 })
    local pillar_mesh = engine.assets.load_primitive("cube", { width = 1.6, height = 3.8, length = 1.6 })
    local orb_mesh    = engine.assets.load_primitive("sphere", { radius = 0.38, rings = 14, slices = 14 })

    local cy = engine.terrain.get_height(0, 0)
    engine.entity.spawn({ model = hero_mesh, position = { 0, cy, 0 }, tint = "skyblue" })

    self.orbs = {}
    for i = 1, 6 do
        local ang = (i / 6) * math.pi * 2.0
        local px, pz = math.cos(ang) * 9.0, math.sin(ang) * 9.0
        local py = engine.terrain.get_height(px, pz) + 1.5
        engine.entity.spawn({ model = pillar_mesh, position = { px, py, pz }, tint = "gray" })

        local orb = engine.entity.spawn({ model = orb_mesh, position = { math.cos(ang) * 3.0, cy + 1.5, math.sin(ang) * 3.0 }, tint = "gold" })
        self.orbs[i] = { id = orb, base_ang = ang }
    end

    self.t = 0.0
    engine.camera.set_mode("orbital")
    engine.camera.set_target(0, cy + 1.2, 0)
    engine.camera.set_orbital({ distance = 18.0, pitch_deg = 28.0, yaw_deg = 0.0, auto_speed = 14.0 })
end

function Title:on_update(dt)
    self.t = self.t + dt
    local cy = engine.terrain.get_height(0, 0)
    for _, o in ipairs(self.orbs) do
        local a = o.base_ang + self.t * 1.4
        local y = cy + 1.4 + math.sin(self.t * 2.5 + o.base_ang) * 0.35
        engine.entity.set_position(o.id, math.cos(a) * 3.2, y, math.sin(a) * 3.2)
    end
end

function Title:on_draw_ui()
    local card = engine.ui.anchor_rect("center", 0, 10, 440, 390)
    engine.ui.panel(card)

    local cx = card.x + card.w * 0.5
    engine.ui.label("SKI SURVIVORS", cx, card.y + 24, 34, "gold", "center")
    engine.ui.label("3D Toon Arena  |  Jolt CCD  |  Lua 5.4", cx, card.y + 66, 15, "skyblue", "center")

    local stats_txt = string.format("Best Score: %d   |   Best Wave: %d   |   Kills: %d",
        State.profile.best_score, State.profile.best_wave, State.profile.total_kills)
    engine.ui.label(stats_txt, cx, card.y + 98, 15, "white", "center")

    local bx = card.x + 50
    local bw = card.w - 100

    if engine.ui.button({ x = bx, y = card.y + 140, w = bw, h = 48 }, "PLAY ARENA", true) then
        State.reset_run()
        engine.scene.load("play")
    end

    local theme_lbl = "Lighting: " .. string.upper(State.current_theme())
    if engine.ui.button({ x = bx, y = card.y + 202, w = bw, h = 42 }, theme_lbl, true) then
        State.cycle_theme()
    end

    local style_lbl = "Cel Style: " .. string.upper(State.current_style())
    if engine.ui.button({ x = bx, y = card.y + 256, w = bw, h = 42 }, style_lbl, true) then
        State.cycle_style()
    end

    if engine.ui.button({ x = bx, y = card.y + 314, w = bw, h = 42 }, "QUIT", true) then
        engine.scene.quit()
    end

    local hint = engine.ui.anchor_rect("bottom_center", 0, -18, 680, 30)
    engine.ui.label("WASD / Left Stick: Move  |  Mouse / Right Stick: Aim  |  Space / A: Dash  |  Esc / Start: Pause",
        hint.x + hint.w * 0.5, hint.y + 6, 14, "white", "center")
end

return Title