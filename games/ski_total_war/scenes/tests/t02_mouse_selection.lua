-- T02: Mouse Selection, Marquee Drag, Control Groups & Elevating Unit Card Strip
-- Mounts production shared/battlefield, shared/regiment & shared/selection modules.
local tuning      = require("shared.tuning")
local ui_skin     = require("shared.ui_skin")
local sfx         = require("shared.sfx")
local battlefield = require("shared.battlefield")
local regiment    = require("shared.regiment")
local selection   = require("shared.selection")

local scene = {}

function scene:on_enter(params)
    engine.time.set_scale(1.0)
    engine.tactical.clear()
    ui_skin.apply()

    self.headless_smoke = params and params.headless_smoke or false
    self.bf        = battlefield.build({ cam_x = 0.0, cam_z = 12.0 })
    self.models    = regiment.load_scene_models()
    self.regiments = regiment.spawn_skirmish_armies(self.models)
    self.sel_state = selection.new()
    self.selected  = {}
    self.hud_rects = {}

    sfx.start_battlefield_wind()
end

function scene:on_exit()
    engine.tactical.clear()
    sfx.stop_battlefield_wind()
    engine.time.set_scale(1.0)
end

function scene:is_mouse_over_hud()
    for _, r in ipairs(self.hud_rects) do
        if engine.ui.is_hovered(r) then
            return true
        end
    end
    return false
end

function scene:on_update(dt)
    if self.headless_smoke and _G.SKI_RTS_HEADLESS_SMOKE then
        _G.SKI_RTS_HEADLESS_SMOKE.advance("t02_mouse_selection")
    end

    if engine.input.is_pressed("esc") then
        sfx.play_ui("ui_click")
        engine.scene.load("hub")
        return
    end

    local rts = engine.camera.get_rts()
    sfx.update_wind_for_altitude(rts.zoom_t)

    local hud_blocked = self:is_mouse_over_hud()
    self.selected = selection.update(self.sel_state, self.regiments, hud_blocked)

    engine.tactical.clear()
    regiment.draw_tactical_overlays(self.regiments, self.sel_state.tactical_peek)
end

function scene:on_draw_ui()
    engine.ui.set_focus(-1)
    regiment.draw_floating_banners(self.regiments)
    selection.draw_marquee(self.sel_state)

    self.hud_rects = {}

    -- Top-left selection telemetry & controls
    local top = engine.ui.anchor_rect("top_left", 14, 14, 390, 128)
    self.hud_rects[#self.hud_rects + 1] = top
    engine.ui.panel(top)
    engine.ui.label("T02: MOUSE SELECTION & GROUPS", top.x + 16, top.y + 12, 16, tuning.colors.gold, "left", ui_skin.fonts.header)
    engine.ui.label(string.format("Selected Regiments: %d   |   Hover: %s",
                    #self.selected,
                    self.sel_state.hovered_reg and self.sel_state.hovered_reg.name or "none"),
                    top.x + 16, top.y + 38, 15, tuning.colors.parchment, "left", ui_skin.fonts.body)
    engine.ui.label("LMB Click/Drag: Select   Shift: Toggle   Ctrl/2xClick: Type",
                    top.x + 16, top.y + 68, 13, tuning.colors.gold_soft, "left", ui_skin.fonts.body)
    engine.ui.label("1-6: Group (Ctrl+1-6 Assign)   Tab: All   Space: Peek",
                    top.x + 16, top.y + 92, 13, tuning.colors.parchment, "left", ui_skin.fonts.body)

    -- Top-right Hub button
    local nav = engine.ui.anchor_rect("top_right", 14, 14, 160, 56)
    self.hud_rects[#self.hud_rects + 1] = nav
    engine.ui.panel(nav)
    if engine.ui.button({ x = nav.x + 12, y = nav.y + 10, w = 136, h = 36 }, "Back to Hub", { font = ui_skin.fonts.header }) then
        sfx.play_ui("ui_click")
        engine.scene.load("hub")
    end

    -- Bottom-center elevating sprite Unit Cards (previewing our Phase 1C engine.ui.unit_card)
    local player_regs = {}
    for _, reg in ipairs(self.regiments) do
        if reg.is_player then player_regs[#player_regs + 1] = reg end
    end

    local card_w, card_h, gap = 82, 114, 8
    local strip_w = #player_regs * card_w + math.max(0, #player_regs - 1) * gap + 24
    local tray = engine.ui.anchor_rect("bottom_center", 0, 10, strip_w, card_h + 20)
    self.hud_rects[#self.hud_rects + 1] = tray
    engine.ui.panel(tray)

    local shift_down = engine.input.is_down("shift")
    local ctrl_down  = engine.input.is_down("ctrl")

    for i, reg in ipairs(player_regs) do
        local cr = {
            x = tray.x + 12 + (i - 1) * (card_w + gap),
            y = tray.y + 10,
            w = card_w,
            h = card_h,
        }
        local clicked, hovered = engine.ui.unit_card(cr, {
            portrait     = ui_skin.get_icon(reg.arch.portrait_key),
            label        = reg.control_group and tostring(reg.control_group) or "",
            count_text   = tostring(reg.alive_count),
            hp           = regiment.get_hp_ratio(reg),
            morale       = reg.morale / math.max(1, reg.max_morale),
            hp_color     = tuning.colors.hp_green,
            morale_color = tuning.colors.morale_gold,
            accent       = tuning.colors.player_primary,
            selected     = reg.selected,
            routing      = reg.routing,
            font         = ui_skin.fonts.header,
        })
        if hovered then
            reg.hovered = true
        end
        if clicked then
            if ctrl_down then
                selection.select_same_type(self.regiments, reg.archetype, shift_down)
                sfx.play_ui("ui_switch", 0.55)
            elseif shift_down then
                reg.selected = not reg.selected
                sfx.play_ui("ui_click", 0.45)
            else
                selection.clear_selection(self.regiments)
                reg.selected = true
                sfx.play_ui("ui_click", 0.48)
            end
        end
    end
end

return scene