-- T04: Full Battle HUD, Deployment Phase, Bird's-Eye Overview, Tactical Marker, Unit Stats & General
local tuning        = require("shared.tuning")
local ui_skin       = require("shared.ui_skin")
local sfx           = require("shared.sfx")
local battlefield   = require("shared.battlefield")
local regiment      = require("shared.regiment")
local selection     = require("shared.selection")
local orders        = require("shared.orders")
local battle_hud    = require("shared.battle_hud")
local tactical_draw = require("shared.tactical_draw")

local scene = {}

function scene:on_enter(params)
    engine.time.set_scale(1.0)
    engine.tactical.clear()
    ui_skin.apply()

    self.headless_smoke = params and params.headless_smoke or false
    -- Start T04 in Bird's-Eye Deployment Phase so you can immediately test planning & markers!
    self.bf        = battlefield.build({ cam_x = 0.0, cam_z = 8.0, altitude = 114.0 })
    self.models    = regiment.load_scene_models()
    self.regiments = regiment.spawn_skirmish_armies(self.models)
    self.sel_state = selection.new()
    self.ord_state = orders.new()
    self.hud       = battle_hud.new()
    self.draw_st   = tactical_draw.new()
    self.selected  = {}

    self.deploy_opts = {
        active = true,
        bounds = { min_x = -62.0, max_x = 62.0, min_z = 8.0, max_z = 56.0 },
        on_start = function()
            self.deploy_opts.active = false
            tactical_draw.set_enabled(self.draw_st, false)
            engine.camera.set_rts({ altitude = tuning.camera_battle.tactical_altitude })
            engine.camera.jump_to(0.0, 14.0, false)
            sfx.play_horn(0.55)
            self.ord_state.order_status_text = "BATTLE COMMENCED!"
            self.ord_state.order_status_time = 2.0
        end,
    }

    -- Pre-select the General so the Unit Stats Panel & Golden Aura show immediately
    for _, r in ipairs(self.regiments) do
        if r.is_player and r.is_general then
            r.selected = true
        end
    end
    self.selected = selection.get_selected(self.regiments)

    if self.headless_smoke then
        tactical_draw.add_ping(self.draw_st, 0.0, 10.0)
        self.deploy_opts.on_start()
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
        _G.SKI_RTS_HEADLESS_SMOKE.advance("t04_hud_unit_cards")
    end

    if engine.input.is_pressed("esc") then
        if self.draw_st.enabled then
            tactical_draw.set_enabled(self.draw_st, false)
            sfx.play_ui("ui_click")
            return
        end
        sfx.play_ui("ui_click")
        engine.scene.load("hub")
        return
    end

    if engine.input.is_pressed("pause") and not self.deploy_opts.active then
        battle_hud.toggle_pause(self.hud)
    end
    if engine.input.is_pressed("toggle_stats") then
        self.hud.show_stats_panel = not self.hud.show_stats_panel
        sfx.play_ui("ui_switch", 0.45)
    end
    if engine.input.is_pressed("toggle_birdseye") then
        battle_hud.toggle_birdseye()
    end
    if engine.input.is_pressed("toggle_marker") then
        tactical_draw.toggle(self.draw_st)
    end

    local rts = engine.camera.get_rts()
    local is_be = battlefield.is_birdseye(rts)
    battlefield.update_for_camera(rts)
    sfx.update_wind_for_altitude(rts.zoom_t)

    local hud_blocked = battle_hud.is_mouse_over_hud(self.hud)

    -- When Tactical Marker tool is active, LMB draws/pings terrain instead of marquee selecting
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

    orders.update(self.ord_state, self.selected, hud_blocked, self.deploy_opts)
    if not self.deploy_opts.active then
        regiment.update_all(self.regiments, dt)
    end

    engine.tactical.clear()
    if self.deploy_opts.active then
        tactical_draw.draw_deployment_zone(self.deploy_opts.bounds, tuning.colors.deploy_stroke, tuning.colors.deploy_fill)
    end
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
        self.deploy_opts,
        "T04: BATTLE HUD & DEPLOY"
    )
end

return scene