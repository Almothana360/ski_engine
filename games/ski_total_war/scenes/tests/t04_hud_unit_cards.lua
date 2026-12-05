-- T04: Complete Total War Battle HUD, Clickable Minimap, Balance Bar, Speed Controls & Stance Tray
-- Thin harness mounting all production Phase 3A + 3B modules.
local ui_skin     = require("shared.ui_skin")
local sfx         = require("shared.sfx")
local battlefield = require("shared.battlefield")
local regiment    = require("shared.regiment")
local selection   = require("shared.selection")
local orders      = require("shared.orders")
local battle_hud  = require("shared.battle_hud")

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
    self.ord_state = orders.new()
    self.hud       = battle_hud.new()
    self.selected  = {}

    -- Select Longbowmen & Swords initially so Stance Tray + Firing Arc are immediately visible
    for _, r in ipairs(self.regiments) do
        if r.is_player and (r.archetype == "archer" or r.name == "1st Swords") then
            r.selected = true
        end
    end
    self.selected = selection.get_selected(self.regiments)

    sfx.start_battlefield_wind()
    if not self.headless_smoke then
        sfx.play_horn(0.40)
    end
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
        sfx.play_ui("ui_click")
        engine.scene.load("hub")
        return
    end

    if engine.input.is_pressed("pause") then
        battle_hud.toggle_pause(self.hud)
    end

    local rts = engine.camera.get_rts()
    sfx.update_wind_for_altitude(rts.zoom_t)

    local hud_blocked = battle_hud.is_mouse_over_hud(self.hud)
    local alt_lock = engine.input.is_down("alt") and (#self.selected > 0)

    if not alt_lock and not self.ord_state.alt_dragging then
        self.selected = selection.update(self.sel_state, self.regiments, hud_blocked)
    else
        self.selected = selection.get_selected(self.regiments)
    end

    orders.update(self.ord_state, self.selected, hud_blocked)
    regiment.update_all(self.regiments, dt)

    engine.tactical.clear()
    regiment.draw_tactical_overlays(self.regiments, self.sel_state.tactical_peek)
    orders.draw_ghost_overlays(self.ord_state)
end

function scene:on_draw_ui()
    regiment.draw_floating_banners(self.regiments)
    selection.draw_marquee(self.sel_state)
    battle_hud.draw_all(self.hud, self.regiments, self.selected, self.ord_state, "T04: FULL BATTLE HUD")
end

return scene