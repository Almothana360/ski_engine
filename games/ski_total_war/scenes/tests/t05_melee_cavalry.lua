-- T05: Mass/Momentum Charges, Cavalry Trample Knockback, Braced Spear Impale & Organic Melee Scrum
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

local scene = {}

function scene:spawn_scenario()
    regiment.reset_ids()
    local regs = {}

    -- Player Forces (South): Center Swords (18m runway to build sprint charge!), Left Braced Spears, Right Flanking Knights + General
    local p_units = {
        { archetype = "swordsman", x =   0.0, z =  15.0, yaw_deg = 180, name = "1st Swords",     control_group = 1 },
        { archetype = "spearman",  x = -24.0, z =  14.0, yaw_deg = 180, name = "Iron Pikes",     control_group = 2 },
        { archetype = "cavalry",   x =  28.0, z =  18.0, yaw_deg = 215, name = "Royal Lancers",  control_group = 3 },
        { archetype = "general",   x =  10.0, z =  28.0, yaw_deg = 180, name = "Lord Commander", control_group = 4 },
    }
    for _, d in ipairs(p_units) do
        d.faction = "player"
        regs[#regs + 1] = regiment.spawn(self.models, d)
    end

    -- Enemy Forces (North): Center Guard (charges player swords), Left Riders (for spear brace test), Right Raider Blades (for knight flank test)
    local e_units = {
        { archetype = "swordsman", x =   0.0, z = -15.0, yaw_deg = 0, name = "Crimson Guard" },
        { archetype = "cavalry",   x = -24.0, z = -22.0, yaw_deg = 0, name = "Black Riders" },
        { archetype = "swordsman", x =  20.0, z = -14.0, yaw_deg = 0, name = "Raider Blades" },
        { archetype = "general",   x =   0.0, z = -30.0, yaw_deg = 0, name = "Enemy Warlord" },
    }
    for _, d in ipairs(e_units) do
        d.faction = "enemy"
        regs[#regs + 1] = regiment.spawn(self.models, d)
    end

    regs[3].selected = true
    return regs
end

function scene:trigger_enemy_cav_charge()
    local spears = self.regiments[2]
    local riders = self.regiments[6]
    if spears and riders and spears.alive_count > 0 and riders.alive_count > 0 then
        regiment.issue_attack_order(riders, spears, true)
        sfx.play_horn(0.45)
        self.ord_state.order_status_text = "ENEMY CAVALRY CHARGING BRACED SPEARS!"
        self.ord_state.order_status_time = 2.2
    end
end

function scene:trigger_player_knight_charge()
    local knights = self.regiments[3]
    local raiders = self.regiments[7]
    if knights and raiders and knights.alive_count > 0 and raiders.alive_count > 0 then
        regiment.issue_attack_order(knights, raiders, true)
        sfx.play_horn(0.48)
        self.ord_state.order_status_text = "ROYAL LANCERS FULL CHARGE!"
        self.ord_state.order_status_time = 2.2
    end
end

function scene:on_enter(params)
    engine.time.set_scale(1.0)
    engine.tactical.clear()
    ui_skin.apply()

    self.headless_smoke = params and params.headless_smoke or false
    self.bf        = battlefield.build({ cam_x = 0.0, cam_z = 4.0, altitude = 34.0 })
    self.models    = regiment.load_scene_models()
    self.regiments = self:spawn_scenario()
    self.sel_state = selection.new()
    self.ord_state = orders.new()
    self.hud       = battle_hud.new()
    self.draw_st   = tactical_draw.new()
    self.combat_st = combat.new()
    self.selected  = selection.get_selected(self.regiments)

    -- Launch both center infantry units into a sprint charge slam right away!
    regiment.issue_attack_order(self.regiments[1], self.regiments[5], true)
    regiment.issue_attack_order(self.regiments[5], self.regiments[1], true)

    if self.headless_smoke then
        self:trigger_enemy_cav_charge()
        self:trigger_player_knight_charge()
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
        _G.SKI_RTS_HEADLESS_SMOKE.advance("t05_melee_cavalry")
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
    regiment.update_all(self.regiments, dt)

    engine.tactical.clear()
    regiment.draw_tactical_overlays(self.regiments, self.sel_state.tactical_peek, is_be)
    orders.draw_ghost_overlays(self.ord_state)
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
        "T05: CHARGE PHYSICS"
    )

    if self.combat_st.banner_time > 0.0 and self.combat_st.banner_text ~= "" then
        local vw = engine.ui.virtual_size()
        engine.ui.label(self.combat_st.banner_text, vw * 0.5, 108, 18, self.combat_st.banner_color, "center", ui_skin.fonts.title)
    end

    local ctrl = engine.ui.anchor_rect("top_left", 12, 92, 238, 152)
    self.hud.hud_rects[#self.hud.hud_rects + 1] = ctrl
    engine.ui.panel(ctrl)
    if engine.ui.button({ x = ctrl.x + 12, y = ctrl.y + 10, w = 214, h = 28 }, "Charge Knights vs Foot", { font = ui_skin.fonts.header }) then
        self:trigger_player_knight_charge()
    end
    if engine.ui.button({ x = ctrl.x + 12, y = ctrl.y + 44, w = 214, h = 28 }, "Enemy Cav vs Braced Spears", { font = ui_skin.fonts.header }) then
        self:trigger_enemy_cav_charge()
    end
    if engine.ui.button({ x = ctrl.x + 12, y = ctrl.y + 78, w = 214, h = 28 }, "Reset Charge Arena", { font = ui_skin.fonts.header }) then
        sfx.play_ui("ui_click")
        engine.scene.reload()
    end
    if engine.ui.button({ x = ctrl.x + 12, y = ctrl.y + 112, w = 214, h = 28 }, "Next: T06 Archers", { font = ui_skin.fonts.header }) then
        sfx.play_ui("ui_order")
        engine.scene.load("t06_archers_volleys")
    end
end

return scene