-- T06: Archers, Parabolic 3D Arrow Volleys, Air Trails, Stuck Arrows & Skirmish Mode
local tuning        = require("shared.tuning")
local ui_skin       = require("shared.ui_skin")
local sfx           = require("shared.sfx")
local battlefield   = require("shared.battlefield")
local regiment      = require("shared.regiment")
local selection     = require("shared.selection")
local orders        = require("shared.orders")
local battle_hud    = require("shared.battle_hud")
local tactical_draw = require("shared.tactical_draw")
local combat        = require("shared.combat")
local projectiles   = require("shared.projectiles")

local scene = {}

function scene:spawn_scenario()
    regiment.reset_ids()
    local regs = {}

    -- Player Forces: 2 Archer batteries behind a Spearman shield wall + General
    local p_units = {
        { archetype = "archer",   x = -11.0, z =  18.0, yaw_deg = 180, name = "1st Longbows",   control_group = 1 },
        { archetype = "archer",   x =  11.0, z =  18.0, yaw_deg = 180, name = "2nd Longbows",   control_group = 1 },
        { archetype = "spearman", x =   0.0, z =  10.0, yaw_deg = 180, name = "Vanguard Pikes", control_group = 2 },
        { archetype = "general",  x =   0.0, z =  28.0, yaw_deg = 180, name = "Lord Commander", control_group = 3 },
    }
    for _, d in ipairs(p_units) do
        d.faction = "player"
        regs[#regs + 1] = regiment.spawn(self.models, d)
    end

    -- Enemy Forces: Advancing Swordsmen & Flank Raiders inside archer volley range!
    local e_units = {
        { archetype = "swordsman", x = -10.0, z = -10.0, yaw_deg = 0, name = "Crimson Foot W" },
        { archetype = "swordsman", x =  10.0, z = -10.0, yaw_deg = 0, name = "Crimson Foot E" },
        { archetype = "archer",    x =   0.0, z = -20.0, yaw_deg = 0, name = "Raider Bows" },
        { archetype = "cavalry",   x = -24.0, z = -18.0, yaw_deg = 0, name = "Outriders" },
    }
    for _, d in ipairs(e_units) do
        d.faction = "enemy"
        regs[#regs + 1] = regiment.spawn(self.models, d)
    end

    -- Select both player archer regiments immediately so firing arcs & stance tray are live
    regs[1].selected = true
    regs[2].selected = true
    return regs
end

function scene:send_enemy_advance()
    local pikes = self.regiments[3]
    local bows1 = self.regiments[1]
    if self.regiments[5] and self.regiments[5].alive_count > 0 and pikes and pikes.alive_count > 0 then
        regiment.issue_attack_order(self.regiments[5], pikes, false)
    end
    if self.regiments[6] and self.regiments[6].alive_count > 0 and pikes and pikes.alive_count > 0 then
        regiment.issue_attack_order(self.regiments[6], pikes, false)
    end
    if self.regiments[8] and self.regiments[8].alive_count > 0 and bows1 and bows1.alive_count > 0 then
        regiment.issue_attack_order(self.regiments[8], bows1, true)
    end
    sfx.play_horn(0.42)
    self.ord_state.order_status_text = "ENEMY INFANTRY & RIDERS ADVANCING!"
    self.ord_state.order_status_time = 2.0
end

function scene:on_enter(params)
    engine.time.set_scale(1.0)
    engine.tactical.clear()
    ui_skin.apply()

    self.headless_smoke = params and params.headless_smoke or false
    self.bf        = battlefield.build({ cam_x = 0.0, cam_z = 6.0, altitude = 36.0 })
    self.models    = regiment.load_scene_models()
    self.regiments = self:spawn_scenario()
    self.sel_state = selection.new()
    self.ord_state = orders.new()
    self.hud       = battle_hud.new()
    self.draw_st   = tactical_draw.new()
    self.combat_st = combat.new()
    self.proj_sys  = projectiles.new()
    self.selected  = selection.get_selected(self.regiments)

    if self.headless_smoke then
        self.regiments[1].volley_cd = 0.0
    end

    sfx.start_battlefield_wind()
end

function scene:on_exit()
    engine.tactical.clear()
    sfx.stop_battlefield_wind()
    engine.time.set_scale(1.0)
end

function scene:on_update(dt)
    if self.headless_smoke and _G.SKI_RTS_HEADLESS_SMOKE then
        _G.SKI_RTS_HEADLESS_SMOKE.advance("t06_archers_volleys")
    end

    if engine.input.is_pressed("esc") then
        if self.draw_st.enabled then
            tactical_draw.set_enabled(self.draw_st, false)
            return
        end
        sfx.play_ui("ui_click")
        engine.scene.load("hub")
        return
    end

    if engine.input.is_pressed("pause")           then battle_hud.toggle_pause(self.hud) end
    if engine.input.is_pressed("toggle_stats")    then self.hud.show_stats_panel = not self.hud.show_stats_panel; sfx.play_ui("ui_switch", 0.45) end
    if engine.input.is_pressed("toggle_birdseye") then battle_hud.toggle_birdseye() end
    if engine.input.is_pressed("toggle_marker")   then tactical_draw.toggle(self.draw_st) end

    local rts   = engine.camera.get_rts()
    local is_be = battlefield.is_birdseye(rts)
    battlefield.update_for_camera(rts)
    sfx.update_wind_for_altitude(rts.zoom_t)

    local hud_blocked = battle_hud.is_mouse_over_hud(self.hud)
    local marker_active = tactical_draw.update(self.draw_st, hud_blocked)
    if marker_active then
        ui_skin.set_cursor("shoot")
        self.selected = selection.get_selected(self.regiments)
    else
        local alt_lock = engine.input.is_down("alt") and (#self.selected > 0)
        if not alt_lock and not self.ord_state.alt_dragging then
            self.selected = selection.update(self.sel_state, self.regiments, hud_blocked)
        else
            self.selected = selection.get_selected(self.regiments)
        end
    end

    orders.update(self.ord_state, self.selected, hud_blocked, nil, self.sel_state.hovered_reg)
    combat.update(self.combat_st, self.regiments, dt)
    projectiles.update(self.proj_sys, self.regiments, dt)
    regiment.update_all(self.regiments, dt)

    engine.tactical.clear()
    regiment.draw_tactical_overlays(self.regiments, self.sel_state.tactical_peek, is_be)
    orders.draw_ghost_overlays(self.ord_state)
    projectiles.draw_trails(self.proj_sys)
    tactical_draw.draw_overlays(self.draw_st)
end

function scene:on_draw_ui()
    regiment.draw_floating_banners(self.regiments)
    if not self.draw_st.enabled then
        selection.draw_marquee(self.sel_state)
    end

    battle_hud.draw_all(
        self.hud,
        self.regiments,
        self.selected,
        self.sel_state.hovered_reg,
        self.ord_state,
        self.draw_st,
        nil,
        "T06: ARCHERS & VOLLEYS"
    )

    if self.combat_st.banner_time > 0.0 and self.combat_st.banner_text ~= "" then
        local vw = engine.ui.virtual_size()
        engine.ui.label(self.combat_st.banner_text, vw * 0.5, 108, 18, self.combat_st.banner_color, "center", ui_skin.fonts.title)
    end

    local ctrl = engine.ui.anchor_rect("top_left", 12, 92, 238, 134)
    self.hud.hud_rects[#self.hud.hud_rects + 1] = ctrl
    engine.ui.panel(ctrl)
    engine.ui.label(string.format("Arrows: %d live | %d stuck | %d hits",
                    #self.proj_sys.active, #self.proj_sys.stuck, self.proj_sys.total_hits),
                    ctrl.x + 12, ctrl.y + 10, 12, tuning.colors.gold_soft, "left", ui_skin.fonts.body)

    if engine.ui.button({ x = ctrl.x + 12, y = ctrl.y + 34, w = 214, h = 28 }, "Send Enemy Advance", { font = ui_skin.fonts.header }) then
        self:send_enemy_advance()
    end
    if engine.ui.button({ x = ctrl.x + 12, y = ctrl.y + 68, w = 214, h = 28 }, "Reset Volley Range", { font = ui_skin.fonts.header }) then
        sfx.play_ui("ui_click")
        engine.scene.reload()
    end
    if engine.ui.button({ x = ctrl.x + 12, y = ctrl.y + 100, w = 214, h = 26 }, "Back to Hub", { font = ui_skin.fonts.header }) then
        sfx.play_ui("ui_click")
        engine.scene.load("hub")
    end
end

return scene