-- Ski Total War - Test-Scene Ladder Hub (100% Sprite UI)
local tuning  = require("shared.tuning")
local ui_skin = require("shared.ui_skin")
local sfx     = require("shared.sfx")

local scene = {}

local LADDER = {
    { id = "t01_battlefield_cam", title = "T01 - Battlefield & RTS Camera",     ready = true,  desc = "Hills, slope-rock, wind sway, RTS cam & armies" },
    { id = "t02_mouse_selection", title = "T02 - Mouse Selection & Groups",     ready = true,  desc = "Marquee drag, Shift/Ctrl/double-click, 1-6, cursors" },
    { id = "t03_formations_drag", title = "T03 - RMB Formations & March",       ready = false, desc = "Next: RMB drag width/facing ghosts & marching" },
    { id = "t04_hud_unit_cards",  title = "T04 - Battle HUD & Unit Cards",      ready = false, desc = "Next: Elevating cards, minimap, speed & stances" },
    { id = "t05_melee_cavalry",   title = "T05 - Melee Clash & Cavalry Charge", ready = false, desc = "Next: Front-rank pairing, spear brace, flank shock" },
    { id = "t06_archers_volleys", title = "T06 - Archers & Parabolic Volleys",  ready = false, desc = "Next: Firing arcs, arrow trails, stuck arrows" },
    { id = "t07_morale_audio_ai", title = "T07 - Morale, Audio & Skirmish AI",  ready = false, desc = "Next: Routing, diegetic SFX & tactical AI" },
    { id = "t08_campaign_map",    title = "T08 - 3D Campaign Map & Army Prep",  ready = false, desc = "Next: Turn map, flags, recruit/disband/merge" },
}

function scene:on_enter()
    engine.time.set_scale(1.0)
    engine.tactical.clear()
    ui_skin.apply()
    sfx.stop_battlefield_wind()

    -- Ambient scenic backdrop behind menu
    engine.terrain.create_hills(48, 120.0, 5.5, 120.0, 0.0, tuning.colors.terrain_tint, false)
    engine.env.apply_preset("day")
    engine.env.set_sun_angles(44.0, 34.0)
    engine.env.set_fog(true, 40.0, 0.015)
    engine.env.set_style("clean_cel")

    engine.camera.set_mode("orbital")
    engine.camera.set_target(0.0, 2.5, 0.0)
    engine.camera.set_orbital({ yaw_deg = 25.0, pitch_deg = 24.0, distance = 38.0, auto_speed = 6.0 })
end

function scene:on_update(dt)
    if engine.input.is_pressed("esc") then
        engine.scene.quit()
    end
end

function scene:on_draw_ui()
    local vw, vh = engine.ui.virtual_size()
    engine.ui.dim_backdrop(0.32)

    local panel_w, panel_h = 740, 580
    local box = engine.ui.anchor_rect("center", 0, 0, panel_w, panel_h)
    engine.ui.panel(box)

    -- Crest & Title
    local icon = ui_skin.get_icon("hud_banner")
    if icon then
        engine.ui.image(icon, { x = box.x + 34, y = box.y + 24, w = 44, h = 44 }, tuning.colors.gold)
        engine.ui.image(icon, { x = box.x + panel_w - 78, y = box.y + 24, w = 44, h = 44 }, tuning.colors.gold)
    end
    engine.ui.label("SKI TOTAL WAR", vw * 0.5, box.y + 24, 34, tuning.colors.gold, "center", ui_skin.fonts.title)
    engine.ui.label("TEST-SCENE LADDER  |  PHASE 3A  |  MOUSE & KEYBOARD ONLY",
                    vw * 0.5, box.y + 64, 14, tuning.colors.parchment, "center", ui_skin.fonts.header)

    -- 2-column grid of test-scene buttons
    local col_w = 320
    local row_h = 84
    local gap_x = 24
    local gap_y = 14
    local start_x = box.x + (panel_w - (col_w * 2 + gap_x)) * 0.5
    local start_y = box.y + 104

    for idx, item in ipairs(LADDER) do
        local col = (idx - 1) % 2
        local row = math.floor((idx - 1) / 2)
        local rx = start_x + col * (col_w + gap_x)
        local ry = start_y + row * (row_h + gap_y)

        local btn_rect = { x = rx, y = ry, w = col_w, h = 44 }
        local label = item.ready and item.title or (item.title .. " [WIP]")
        if engine.ui.button(btn_rect, label, { enabled = item.ready, font = ui_skin.fonts.header }) then
            sfx.play_horn(0.45)
            engine.scene.load(item.id)
        end
        engine.ui.label(item.desc, rx + 8, ry + 48, 13,
                        item.ready and tuning.colors.parchment or { 150, 145, 135, 210 },
                        "left", ui_skin.fonts.body)
    end

    local quit_rect = { x = vw * 0.5 - 110, y = box.y + panel_h - 62, w = 220, h = 40 }
    if engine.ui.button(quit_rect, "QUIT TO DESKTOP", { font = ui_skin.fonts.header }) then
        sfx.play_ui("ui_click")
        engine.scene.quit()
    end
end

return scene