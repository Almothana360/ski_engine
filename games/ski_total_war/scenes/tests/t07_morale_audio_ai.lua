-- T07: Full Skirmish Battle (Staged Loading Screen, Deployment, Morale/Routing,
-- General Rally & Inspire, Hammer & Anvil Charges, Archers & Tactical Skirmish AI)
local tuning         = require("shared.tuning")
local ui_skin        = require("shared.ui_skin")
local sfx            = require("shared.sfx")
local loader_mod     = require("shared.loader")
local battlefield    = require("shared.battlefield")
local regiment       = require("shared.regiment")
local selection      = require("shared.selection")
local orders         = require("shared.orders")
local battle_hud     = require("shared.battle_hud")
local tactical_draw  = require("shared.tactical_draw")
local combat         = require("shared.combat")
local projectiles    = require("shared.projectiles")
local morale         = require("shared.morale")
local skirmish_ai    = require("shared.skirmish_ai")
local campaign_state = require("shared.campaign_state")

local scene = {}

local function spawn_roster_army(models, roster, faction, z_base, yaw_deg)
    local out = {}
    local n = #roster
    local spacing = 14.0
    local start_x = -((n - 1) * spacing) * 0.5
    for i, u in ipairs(roster) do
        local is_gen = (u.archetype == "general")
        local is_arc = (u.archetype == "archer")
        local z_off  = is_gen and (faction == "player" and 14.0 or -14.0)
                    or (is_arc and (faction == "player" and 7.5 or -7.5) or 0.0)
        out[#out + 1] = regiment.spawn(models, {
            archetype     = u.archetype,
            faction       = faction,
            men           = u.men,
            x             = start_x + (i - 1) * spacing,
            z             = z_base + z_off,
            yaw_deg       = yaw_deg,
            name          = u.name,
            control_group = (faction == "player") and math.min(6, i) or nil,
        })
    end
    return out
end

function scene:on_enter(params)
    engine.time.set_scale(1.0)
    engine.tactical.clear()
    ui_skin.apply()

    self.headless_smoke  = params and params.headless_smoke or false
    self.campaign_battle = params and params.campaign_battle or nil
    self.ready           = false
    self.regiments       = {}

    local sub = self.campaign_battle
        and ("Battle for " .. (self.campaign_battle.settlement_name or "Settlement"))
        or  "Mustering armies for full Skirmish Battle (AI + Morale + Routing)"

    self.loader = loader_mod.new({
        title    = self.campaign_battle and "CAMPAIGN BATTLE" or "T07  FULL SKIRMISH BATTLE",
        subtitle = sub,
    })

    -- Staged frame-by-frame loading steps (zero freeze!)
    self.loader:add("Sculpting valley terrain & lighting...", function()
        self.bf = battlefield.build({ cam_x = 0.0, cam_z = 8.0, altitude = 108.0 })
    end)

    self.loader:add("Loading rigged 3D regiments & banners...", function()
        self.models = regiment.load_scene_models()
    end)

    self.loader:add("Loading parabolic arrow meshes...", function()
        self.proj_sys = projectiles.new()
    end)

    self.loader:add("Deploying player & enemy battle lines...", function()
        if self.campaign_battle then
            regiment.reset_ids()
            self.regiments = {}
            local p_list = spawn_roster_army(self.models, self.campaign_battle.player_roster, "player", 20.0, 180.0)
            local e_list = spawn_roster_army(self.models, self.campaign_battle.enemy_roster,  "enemy", -20.0,   0.0)
            for _, r in ipairs(p_list) do self.regiments[#self.regiments + 1] = r end
            for _, r in ipairs(e_list) do self.regiments[#self.regiments + 1] = r end
        else
            self.regiments = regiment.spawn_skirmish_armies(self.models)
        end
    end)

    self.loader:add("Initializing Morale, Combat & Skirmish AI...", function()
        self.sel_state = selection.new()
        self.ord_state = orders.new()
        self.hud       = battle_hud.new()
        self.draw_st   = tactical_draw.new()
        self.combat_st = combat.new()
        self.morale_st = morale.new()
        self.ai_state  = skirmish_ai.new()

        self.deploy_opts = {
            active = true,
            bounds = { min_x = -62.0, max_x = 62.0, min_z = 8.0, max_z = 56.0 },
            on_start = function()
                self.deploy_opts.active = false
                tactical_draw.set_enabled(self.draw_st, false)
                engine.camera.set_rts({ altitude = 34.0 })
                engine.camera.jump_to(0.0, 10.0, false)
                sfx.play_horn(0.60)
                self.ord_state.order_status_text = "BATTLE COMMENCED! HOLD THE LINE!"
                self.ord_state.order_status_time = 2.2
            end,
        }

        for _, r in ipairs(self.regiments) do
            if r.is_player and r.is_general then r.selected = true end
        end
        self.selected = selection.get_selected(self.regiments)

        if self.headless_smoke then
            self.deploy_opts.on_start()
        end

        sfx.start_battlefield_wind()
        self.ready = true
    end)
end

function scene:on_exit()
    engine.tactical.clear()
    sfx.stop_battlefield_wind()
    engine.time.set_scale(1.0)
end

function scene:on_update(dt)
    if not self.ready then
        self.loader:step()
        return
    end

    if self.headless_smoke and _G.SKI_RTS_HEADLESS_SMOKE then
        _G.SKI_RTS_HEADLESS_SMOKE.advance("t07_morale_audio_ai")
    end

    if engine.input.is_pressed("esc") then
        if self.draw_st.enabled then
            tactical_draw.set_enabled(self.draw_st, false)
            return
        end
        sfx.play_ui("ui_click")
        engine.scene.load(self.campaign_battle and "t08_campaign_map" or "hub")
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

    local rts   = engine.camera.get_rts()
    local is_be = battlefield.is_birdseye(rts)
    battlefield.update_for_camera(rts)
    sfx.update_wind_for_altitude(rts.zoom_t)

    local hud_blocked = battle_hud.is_mouse_over_hud(self.hud) or (self.morale_st.outcome ~= nil)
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

    if not self.morale_st.outcome then
        orders.update(self.ord_state, self.selected, hud_blocked, self.deploy_opts, self.sel_state.hovered_reg)
    end

    if not self.deploy_opts.active then
        skirmish_ai.update(self.ai_state, self.regiments, self.morale_st, dt)
        combat.update(self.combat_st, self.regiments, dt)
        projectiles.update(self.proj_sys, self.regiments, dt)
        morale.update(self.morale_st, self.regiments, dt)
        regiment.update_all(self.regiments, dt)
    end

    engine.tactical.clear()
    if self.deploy_opts.active then
        tactical_draw.draw_deployment_zone(self.deploy_opts.bounds, tuning.colors.deploy_stroke, tuning.colors.deploy_fill)
    end
    regiment.draw_tactical_overlays(self.regiments, self.sel_state.tactical_peek, is_be)
    orders.draw_ghost_overlays(self.ord_state)
    projectiles.draw_trails(self.proj_sys)
    morale.draw_overlays(self.morale_st)
    tactical_draw.draw_overlays(self.draw_st)
end

function scene:on_draw_ui()
    if not self.ready then
        self.loader:draw_ui()
        return
    end

    regiment.draw_floating_banners(self.regiments)
    if not self.draw_st.enabled and not self.morale_st.outcome then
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
        self.campaign_battle and ("BATTLE: " .. string.upper(self.campaign_battle.settlement_name)) or "T07: FULL SKIRMISH",
        self.morale_st
    )

    local vw = engine.ui.virtual_size()
    if self.combat_st.banner_time > 0.0 and self.combat_st.banner_text ~= "" then
        engine.ui.label(self.combat_st.banner_text, vw * 0.5, 108, 18, self.combat_st.banner_color, "center", ui_skin.fonts.title)
    elseif self.morale_st.event_time > 0.0 and self.morale_st.event_text ~= "" then
        engine.ui.label(self.morale_st.event_text, vw * 0.5, 108, 17, self.morale_st.event_color, "center", ui_skin.fonts.title)
    end

    -- Post-Battle Victory / Defeat Modal
    if self.morale_st.outcome then
        local action = battle_hud.draw_outcome_modal(self.hud, self.regiments, self.morale_st, self.campaign_battle ~= nil)
        if action == "continue" and self.campaign_battle then
            local survivors = {}
            for _, r in ipairs(self.regiments) do
                if r.is_player and (r.alive_count > 0 or r.is_general) then
                    survivors[#survivors + 1] = {
                        archetype = r.archetype,
                        name      = r.name,
                        men       = math.max(r.is_general and 1 or 0, r.alive_count),
                        max_men   = r.max_count,
                    }
                end
            end
            campaign_state.apply_battle_result(self.campaign_battle.settlement_id, self.morale_st.outcome == "victory", survivors)
            sfx.play_ui("settlement_capture", 0.65)
            engine.scene.load("t08_campaign_map")
        elseif action == "rematch" then
            sfx.play_ui("ui_order")
            engine.scene.reload()
        elseif action == "hub" then
            sfx.play_ui("ui_click")
            engine.scene.load("hub")
        end
    end
end

return scene