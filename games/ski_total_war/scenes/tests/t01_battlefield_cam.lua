-- T01: Battlefield & RTS Camera Test Scene
-- Verifies: SKI_CAM_RTS pitch curve, WASD/Edge pan, MMB orbit, Q/E rotate, jump_to,
-- living battlefield shaders (windSway trees/banners, slope-rock, distance-faded outlines),
-- desynchronized soldier animations & altitude-aware wind SFX.
local tuning      = require("shared.tuning")
local ui_skin     = require("shared.ui_skin")
local sfx         = require("shared.sfx")
local battlefield = require("shared.battlefield")
local regiment    = require("shared.regiment")

local scene = {}
local STYLES = { "clean_cel", "comic_hatch", "halftone" }

function scene:on_enter(params)
    engine.time.set_scale(1.0)
    engine.tactical.clear()
    ui_skin.apply()
    ui_skin.set_cursor("pointer")

    self.headless_smoke = params and params.headless_smoke or false
    self.style_idx = 1
    self.paused = false

    self.bf        = battlefield.build({ cam_x = 0.0, cam_z = 8.0, style = STYLES[self.style_idx] })
    self.models    = regiment.load_scene_models()
    self.regiments = regiment.spawn_skirmish_armies(self.models)

    sfx.start_battlefield_wind()
    if not self.headless_smoke then
        sfx.play_horn(0.45)
    end
end

function scene:on_exit()
    engine.tactical.clear()
    sfx.stop_battlefield_wind()
    engine.time.set_scale(1.0)
end

function scene:on_update(dt)
    if self.headless_smoke and _G.SKI_RTS_HEADLESS_SMOKE then
        _G.SKI_RTS_HEADLESS_SMOKE.advance("t01_battlefield_cam")
    end

    if engine.input.is_pressed("esc") then
        sfx.play_ui("ui_click")
        engine.scene.load("hub")
        return
    end

    if engine.input.is_pressed("cycle_style") then
        self.style_idx = (self.style_idx % #STYLES) + 1
        engine.env.set_style(STYLES[self.style_idx])
        sfx.play_ui("ui_switch")
    end

    if engine.input.is_pressed("pause") then
        self.paused = not self.paused
        engine.time.set_scale(self.paused and 0.0 or 1.0)
        sfx.play_ui("ui_switch")
    end

    local rts = engine.camera.get_rts()
    sfx.update_wind_for_altitude(rts.zoom_t)
    battlefield.update_for_camera(rts)

    -- Rebuild terrain-hugging tactical peek when holding Space
    engine.tactical.clear()
    regiment.draw_tactical_overlays(self.regiments, engine.input.is_down("space"))
end

function scene:on_draw_ui()
    engine.ui.set_focus(-1)
    regiment.draw_floating_banners(self.regiments)

    local rts = engine.camera.get_rts()
    local top = engine.ui.anchor_rect("top_left", 14, 14, 370, 148)
    engine.ui.panel(top)
    engine.ui.label("T01: BATTLEFIELD & RTS CAMERA", top.x + 16, top.y + 12, 16, tuning.colors.gold, "left", ui_skin.fonts.header)
    engine.ui.label(string.format("Alt: %.1fm   Pitch: %.1f deg   Yaw: %.0f deg", rts.altitude, rts.pitch_deg, rts.yaw_deg),
                    top.x + 16, top.y + 38, 15, tuning.colors.parchment, "left", ui_skin.fonts.body)
    engine.ui.label(string.format("Style [F2]: %s   |   Sim [P]: %s", STYLES[self.style_idx], self.paused and "PAUSED (Cam Active)" or "1.0x"),
                    top.x + 16, top.y + 62, 14, tuning.colors.gold_soft, "left", ui_skin.fonts.body)
    engine.ui.label("WASD/Edge: Pan   Wheel: Zoom   MMB/Q,E: Orbit",
                    top.x + 16, top.y + 92, 13, tuning.colors.parchment, "left", ui_skin.fonts.body)
    engine.ui.label("Shift: Fast Pan   Hold Space: Tactical Peek   Esc: Hub",
                    top.x + 16, top.y + 114, 13, tuning.colors.parchment, "left", ui_skin.fonts.body)

    -- Quick Jump-To camera bookmarks (top-right)
    local nav = engine.ui.anchor_rect("top_right", 14, 14, 210, 198)
    engine.ui.panel(nav)
    engine.ui.label("CAMERA JUMP", nav.x + 105, nav.y + 10, 14, tuning.colors.gold, "center", ui_skin.fonts.header)

    if engine.ui.button({ x = nav.x + 16, y = nav.y + 36, w = 178, h = 32 }, "Player Line", { font = ui_skin.fonts.header }) then
        sfx.play_ui("ui_click")
        engine.camera.jump_to(0.0, 18.0, false)
    end
    if engine.ui.button({ x = nav.x + 16, y = nav.y + 74, w = 178, h = 32 }, "Enemy Line", { font = ui_skin.fonts.header }) then
        sfx.play_ui("ui_click")
        engine.camera.jump_to(0.0, -18.0, false)
    end
    if engine.ui.button({ x = nav.x + 16, y = nav.y + 112, w = 178, h = 32 }, "Cavalry Flank", { font = ui_skin.fonts.header }) then
        sfx.play_ui("ui_click")
        engine.camera.jump_to(32.0, 22.0, false)
    end
    if engine.ui.button({ x = nav.x + 16, y = nav.y + 150, w = 178, h = 34 }, "Next: T02 Selection", { font = ui_skin.fonts.header }) then
        sfx.play_ui("ui_order")
        engine.scene.load("t02_mouse_selection")
    end
end

return scene