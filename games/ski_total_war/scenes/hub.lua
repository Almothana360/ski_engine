-- Ski Total War - Main Hub & Test-Scene Ladder (100% Sprite UI)
local tuning  = require("shared.tuning")
local ui_skin = require("shared.ui_skin")
local sfx     = require("shared.sfx")

local scene = {}

local LADDER = {
    { id = "t01_battlefield_cam", title = "T01  Battlefield & RTS Camera",     ready = true,  desc = "Semi-flat valley, GPU skinning, RTS zoom & pitch" },
    { id = "t02_mouse_selection", title = "T02  Mouse Selection & Groups",     ready = true,  desc = "Per-soldier rings, gold marquee, 1-6, 3D cards" },
    { id = "t03_formations_drag", title = "T03  RMB Formations & March",       ready = true,  desc = "RMB drag width/facing ghosting & marching" },
    { id = "t04_hud_unit_cards",  title = "T04  Battle HUD & Minimap",         ready = true,  desc = "Minimap, balance bar, speed controls & stances" },
    { id = "t05_melee_cavalry",   title = "T05  Melee Clash & Cavalry Charge", ready = true,  desc = "Front-rank pairing, spear brace, flank shock" },
    { id = "t06_archers_volleys", title = "T06  Archers & Parabolic Volleys",  ready = true,  desc = "Firing arcs, arrow trails & stuck arrows" },
    { id = "t07_morale_audio_ai", title = "T07  Morale, Audio & Skirmish AI",  ready = false, desc = "Routing, diegetic SFX & tactical AI opponent" },
    { id = "t08_campaign_map",    title = "T08  3D Campaign Map & Army Prep",  ready = false, desc = "Turn map, settlement flags, recruit/disband/merge" },
}

function scene:on_enter()
    engine.time.set_scale(1.0)
    engine.tactical.clear()
    ui_skin.apply()
    sfx.stop_battlefield_wind()

    engine.terrain.create_hills(48, 120.0, 1.8, 120.0, 0.0, tuning.colors.terrain_tint, false)
    engine.env.apply_preset("day")
    engine.env.set_sun_angles(44.0, 34.0)
    engine.env.set_fog(true, 42.0, 0.014)
    engine.env.set_style("clean_cel")

    engine.camera.set_mode("orbital")
    engine.camera.set_target(0.0, 1.2, 0.0)
    engine.camera.set_orbital({ yaw_deg = 25.0, pitch_deg = 22.0, distance = 36.0, auto_speed = 5.0 })
end

function scene:on_update(dt)
    if engine.input.is_pressed("esc") then
        engine.scene.quit()
    end
end

function scene:on_draw_ui()
    engine.ui.set_focus(-1)
    local vw, vh = engine.ui.virtual_size()
    engine.ui.dim_backdrop(0.45)

    local panel_w, panel_h = 840, 610
    local box = engine.ui.anchor_rect("center", 0, 0, panel_w, panel_h)
    engine.ui.panel(box)

    local hdr = { x = box.x + 22, y = box.y + 18, w = panel_w - 44, h = 76 }
    engine.ui.panel(hdr, { tint = { 210, 194, 162, 255 } })

    local icon = ui_skin.get_icon("hud_banner")
    if icon then
        engine.ui.image(icon, { x = hdr.x + 22, y = hdr.y + 16, w = 44, h = 44 }, tuning.colors.gold)
        engine.ui.image(icon, { x = hdr.x + hdr.w - 66, y = hdr.y + 16, w = 44, h = 44 }, tuning.colors.gold)
    end
    engine.ui.label("SKI TOTAL WAR", vw * 0.5, hdr.y + 12, 34, tuning.colors.gold, "center", ui_skin.fonts.title)
    engine.ui.label("TACTICAL ENGINE & TEST-SCENE LADDER",
                    vw * 0.5, hdr.y + 52, 13, tuning.colors.parchment, "center", ui_skin.fonts.header)

    local col_w = 382
    local row_h = 92
    local gap_x = 24
    local gap_y = 14
    local start_x = box.x + (panel_w - (col_w * 2 + gap_x)) * 0.5
    local start_y = hdr.y + hdr.h + 18

    for idx, item in ipairs(LADDER) do
        local col = (idx - 1) % 2
        local row = math.floor((idx - 1) / 2)
        local rx = start_x + col * (col_w + gap_x)
        local ry = start_y + row * (row_h + gap_y)

        local slot_rect = { x = rx, y = ry, w = col_w, h = row_h }
        engine.ui.panel(slot_rect, { tint = item.ready and { 255, 255, 255, 238 } or { 170, 165, 160, 160 } })

        local btn_rect = { x = rx + 12, y = ry + 12, w = col_w - 24, h = 42 }
        local label = item.ready and item.title or (item.title .. "  [WIP]")
        if engine.ui.button(btn_rect, label, { enabled = item.ready, font = ui_skin.fonts.header }) then
            sfx.play_horn(0.45)
            engine.scene.load(item.id)
        end
        engine.ui.label(item.desc, rx + 16, ry + 62, 13,
                        item.ready and tuning.colors.parchment or { 148, 144, 138, 200 },
                        "left", ui_skin.fonts.body)
    end

    local quit_rect = { x = vw * 0.5 - 120, y = box.y + panel_h - 56, w = 240, h = 38 }
    if engine.ui.button(quit_rect, "QUIT TO DESKTOP", { font = ui_skin.fonts.header }) then
        sfx.play_ui("ui_click")
        engine.scene.quit()
    end
end

return scene