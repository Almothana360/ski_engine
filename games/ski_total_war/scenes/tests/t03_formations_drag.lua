-- T03: RMB Formation Drag Ghosting, Locked Group Move & Staggered Marching
-- Mounts production battlefield, regiment, selection, orders & unit card strip (with 2x-click jump).
local tuning      = require("shared.tuning")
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
    self.bf        = battlefield.build({ cam_x = 0.0, cam_z = 14.0 })
    self.models    = regiment.load_scene_models()
    self.regiments = regiment.spawn_skirmish_armies(self.models)
    self.sel_state = selection.new()
    self.ord_state = orders.new()
    self.hud       = battle_hud.new()
    self.selected  = {}

    -- Pre-select 1st & 2nd Swords so RMB drag can be tested immediately
    for _, r in ipairs(self.regiments) do
        if r.is_player and r.archetype == "swordsman" then
            r.selected = true
        end
    end
    self.selected = selection.get_selected(self.regiments)

    if self.headless_smoke then
        orders.issue_quick_move(self.ord_state, self.selected, 0.0, 4.0, true)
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
        _G.SKI_RTS_HEADLESS_SMOKE.advance("t03_formations_drag")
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
    battlefield.update_for_camera(rts)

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
    regiment.draw_tactical_overlays(self.regiments, self.sel_state.tactical_peek, battlefield.is_birdseye(rts))
    orders.draw_ghost_overlays(self.ord_state)
end

function scene:on_draw_ui()
    engine.ui.set_focus(-1)
    regiment.draw_floating_banners(self.regiments)
    selection.draw_marquee(self.sel_state)

    self.hud.hud_rects = {}

    -- Top-left control guide
    local top = engine.ui.anchor_rect("top_left", 14, 14, 430, 144)
    self.hud.hud_rects[#self.hud.hud_rects + 1] = top
    engine.ui.panel(top)
    engine.ui.label("T03: FORMATIONS, RMB DRAG & MARCH", top.x + 16, top.y + 12, 15, tuning.colors.gold, "left", ui_skin.fonts.header)
    engine.ui.label("RMB Click: March   |   RMB 2xClick: Run / Charge",
                    top.x + 16, top.y + 38, 14, tuning.colors.parchment, "left", ui_skin.fonts.body)
    engine.ui.label("RMB Hold + Drag: Set Width, Depth & Facing Ghosts",
                    top.x + 16, top.y + 62, 14, tuning.colors.gold_soft, "left", ui_skin.fonts.body)
    engine.ui.label("Alt + Drag: Locked Group Move   |   R: Run   H: Halt",
                    top.x + 16, top.y + 86, 13, tuning.colors.parchment, "left", ui_skin.fonts.body)
    engine.ui.label("2xClick Unit Card: Jump Camera   |   P: Tactical Pause",
                    top.x + 16, top.y + 110, 13, tuning.colors.parchment, "left", ui_skin.fonts.body)

    -- Top-right navigation
    local nav = engine.ui.anchor_rect("top_right", 14, 14, 196, 102)
    self.hud.hud_rects[#self.hud.hud_rects + 1] = nav
    engine.ui.panel(nav)
    if engine.ui.button({ x = nav.x + 14, y = nav.y + 12, w = 168, h = 34 }, "Next: T04 Full HUD", { font = ui_skin.fonts.header }) then
        sfx.play_ui("ui_order")
        engine.scene.load("t04_hud_unit_cards")
    end
    if engine.ui.button({ x = nav.x + 14, y = nav.y + 54, w = 168, h = 34 }, "Back to Hub", { font = ui_skin.fonts.header }) then
        sfx.play_ui("ui_click")
        engine.scene.load("hub")
    end

    -- Order feedback banner
    if self.ord_state.order_status_time > 0.0 and self.ord_state.order_status_text ~= "" then
        local vw = engine.ui.virtual_size()
        engine.ui.label(self.ord_state.order_status_text, vw * 0.5, 22, 18, tuning.colors.gold, "center", ui_skin.fonts.header)
    end

    -- Production elevating unit card strip (includes double-click camera jump!)
    battle_hud.draw_unit_card_strip(self.hud, self.regiments)
end

return scene