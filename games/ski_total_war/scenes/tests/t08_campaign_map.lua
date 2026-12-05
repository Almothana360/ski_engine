-- T08: 3D Turn-Based Campaign Map, Settlement Flags, Economy, Army Prep (Recruit/Disband/Reorder/Merge)
-- and Seamless Launch into Live 3D Skirmish Battles (T07).
local manifest       = require("shared.assets_manifest")
local tuning         = require("shared.tuning")
local ui_skin        = require("shared.ui_skin")
local sfx            = require("shared.sfx")
local loader_mod     = require("shared.loader")
local campaign_state = require("shared.campaign_state")

local scene = {}

local function dist_xz(ax, az, bx, bz)
    return math.sqrt((ax - bx) ^ 2 + (az - bz) ^ 2)
end

function scene:spawn_settlement_flag(s)
    if s.flag_eid then
        engine.entity.destroy(s.flag_eid)
        s.flag_eid = nil
    end
    local mdl = (s.owner == "player") and self.models.flag_blue
             or ((s.owner == "enemy") and self.models.flag_red or self.models.flag_white)
    if not mdl then return end
    local y = engine.terrain.get_height(s.x + 4.2, s.z - 2.0)
    s.flag_eid = engine.entity.spawn({
        model     = mdl,
        position  = { s.x + 4.2, y, s.z - 2.0 },
        rotation  = { 0, 180, 0 },
        scale     = 1.55,
        wind_sway = 0.22,
    })
end

function scene:rebuild_army_pawns()
    for _, eid in ipairs(self.army_eids or {}) do
        engine.entity.destroy(eid)
    end
    self.army_eids = {}
    for _, a in ipairs(campaign_state.armies) do
        local s = campaign_state.get_settlement(a.settlement_id)
        if s then
            a.x = s.x - 4.4
            a.z = s.z + 3.2
        end
        local y = engine.terrain.get_height(a.x, a.z)
        local mdl = (a.faction == "player") and self.models.pawn_player or self.models.pawn_enemy
        local eid = engine.entity.spawn({
            model    = mdl,
            position = { a.x, y, a.z },
            rotation = { 0, a.faction == "player" and 180 or 0, 0 },
            scale    = 1.15,
            tint     = (a.faction == "player") and tuning.colors.general_tint or tuning.colors.enemy_gen_tint,
        })
        a.pawn_eid = eid
        self.army_eids[#self.army_eids + 1] = eid
    end
end

function scene:on_enter(params)
    engine.time.set_scale(1.0)
    engine.tactical.clear()
    ui_skin.apply()
    campaign_state.ensure_init()

    self.headless_smoke  = params and params.headless_smoke or false
    self.ready           = false
    self.hud_rects       = {}
    self.selected_army   = campaign_state.armies[1]
    self.selected_slot   = 1
    self.pending_battle  = nil
    self.moving_anim     = nil
    self.army_eids       = {}

    self.loader = loader_mod.new({
        title    = "T08  3D CAMPAIGN MAP",
        subtitle = "Charting provinces, fortresses, trade roads & armies...",
    })

    self.loader:add("Sculpting strategic realm terrain...", function()
        engine.terrain.create_hills(64, 170.0, 2.4, 170.0, 0.0, { 126, 144, 92, 255 }, false)
        engine.env.apply_preset("day")
        engine.env.set_sun_angles(38.0, 42.0)
        engine.env.set_fog(true, 115.0, 0.004)
        engine.env.set_clouds(true)
        engine.env.set_outline(true, 0.0028, { 0.09, 0.09, 0.12 })
        engine.env.set_style("clean_cel")
        engine.env.set_shadow_bounds(92.0, 74.0, 2.0, 180.0)
        if engine.entity.set_outline_max_dist then engine.entity.set_outline_max_dist(90.0) end
    end)

    self.loader:add("Loading 3D castles, towns & mountain ranges...", function()
        local sm = manifest.models.settlements
        local bm = manifest.models.banners
        local um = manifest.models.units
        self.models = {
            capital        = engine.assets.load_model(sm.capital,        { scope = "scene", build_outline = true }),
            fort           = engine.assets.load_model(sm.fort,           { scope = "scene", build_outline = true }),
            town           = engine.assets.load_model(sm.town,           { scope = "scene", build_outline = true }),
            village        = engine.assets.load_model(sm.village,        { scope = "scene", build_outline = true }),
            mountain       = engine.assets.load_model(sm.mountain,       { scope = "scene", build_outline = false }),
            mountain_group = engine.assets.load_model(sm.mountain_group, { scope = "scene", build_outline = false }),
            forest_group   = engine.assets.load_model(sm.forest_group,   { scope = "scene", build_outline = false }),
            flag_blue      = engine.assets.load_model(bm.blue,           { scope = "scene", build_outline = true }),
            flag_red       = engine.assets.load_model(bm.red,            { scope = "scene", build_outline = true }),
            flag_white     = engine.assets.load_model(bm.white,          { scope = "scene", build_outline = true }),
            pawn_player    = engine.assets.load_model(um.cavalry,        { scope = "scene", build_outline = true }),
            pawn_enemy     = engine.assets.load_model(um.cavalry_white or um.cavalry, { scope = "scene", build_outline = true }),
        }
    end)

    self.loader:add("Placing settlements, mountains & forest provinces...", function()
        -- Mountains & forests framing the campaign valley
        local decor = {
            { mdl = self.models.mountain_group, x = -62, z = -34, sc = 4.2, yaw = 20 },
            { mdl = self.models.mountain_group, x =  62, z =  32, sc = 4.5, yaw = 140 },
            { mdl = self.models.mountain,       x = -58, z =  10, sc = 3.6, yaw = 60 },
            { mdl = self.models.mountain,       x =  56, z = -12, sc = 3.8, yaw = 210 },
            { mdl = self.models.mountain,       x = -14, z = -54, sc = 4.0, yaw = 90 },
            { mdl = self.models.mountain,       x =  16, z =  58, sc = 3.8, yaw = 10 },
            { mdl = self.models.forest_group,   x = -34, z =  26, sc = 2.6, yaw = 30 },
            { mdl = self.models.forest_group,   x =   8, z =  28, sc = 2.4, yaw = 120 },
            { mdl = self.models.forest_group,   x = -10, z =  -4, sc = 2.5, yaw = 220 },
            { mdl = self.models.forest_group,   x =  32, z = -14, sc = 2.8, yaw = 80 },
            { mdl = self.models.forest_group,   x = -42, z = -16, sc = 2.5, yaw = 300 },
        }
        for _, d in ipairs(decor) do
            if d.mdl then
                local y = engine.terrain.get_height(d.x, d.z)
                engine.entity.spawn({
                    model    = d.mdl,
                    position = { d.x, y - 0.15, d.z },
                    rotation = { 0, d.yaw, 0 },
                    scale    = d.sc,
                    tint     = { 216, 222, 208, 255 },
                    outline  = false,
                })
            end
        end

        -- 6 Interactive 3D Settlements + Ownership Flags
        for _, s in ipairs(campaign_state.settlements) do
            local mdl = self.models[s.kind] or self.models.town
            local y   = engine.terrain.get_height(s.x, s.z)
            local sc  = (s.kind == "capital") and 2.5 or ((s.kind == "fort") and 2.2 or 2.0)
            s.eid = engine.entity.spawn({
                model    = mdl,
                position = { s.x, y - 0.08, s.z },
                rotation = { 0, (s.owner == "player") and 180 or 0, 0 },
                scale    = sc,
            })
            self:spawn_settlement_flag(s)
        end
    end)

    self.loader:add("Mustering campaign armies...", function()
        self:rebuild_army_pawns()
        engine.camera.set_mode("rts")
        local cfg = {}
        for k, v in pairs(tuning.camera_battle) do cfg[k] = v end
        cfg.altitude     = 72.0
        cfg.min_altitude = 24.0
        cfg.max_altitude = 122.0
        cfg.pitch_low_deg  = 34.0
        cfg.pitch_high_deg = 78.0
        engine.camera.set_rts(cfg)
        engine.camera.jump_to(-4.0, 12.0, true)

        sfx.start_battlefield_wind()
        self.ready = true
    end)
end

function scene:on_exit()
    engine.tactical.clear()
    sfx.stop_battlefield_wind()
end

function scene:is_mouse_over_hud()
    for _, r in ipairs(self.hud_rects) do
        if engine.ui.is_hovered(r) then return true end
    end
    return false
end

function scene:pick_settlement(wx, wz)
    local best, best_d = nil, 9.0
    for _, s in ipairs(campaign_state.settlements) do
        local d = dist_xz(wx, wz, s.x, s.z)
        if d < best_d then best_d = d; best = s end
    end
    return best
end

function scene:command_army_to_settlement(army, dst_s)
    if not army or not dst_s or army.settlement_id == dst_s.id then return end
    local src_s = campaign_state.get_settlement(army.settlement_id)
    if not campaign_state.is_linked(src_s, dst_s.id) then
        campaign_state.banner_msg  = "Must march along a connected road!"
        campaign_state.banner_time = 2.2
        sfx.play_ui("ui_click")
        return
    end
    if army.mp <= 0 then
        campaign_state.banner_msg  = "Out of movement points â€” click END TURN!"
        campaign_state.banner_time = 2.2
        sfx.play_ui("ui_click")
        return
    end

    army.mp = army.mp - 1
    sfx.play_ui("ui_order", 0.55)
    self.moving_anim = {
        army = army,
        dst  = dst_s,
        sx   = army.x, sz = army.z,
        tx   = dst_s.x - 4.4, tz = dst_s.z + 3.2,
        t    = 0.0, dur = 0.65,
    }
end

function scene:on_update(dt)
    if not self.ready then
        self.loader:step()
        return
    end

    if self.headless_smoke and _G.SKI_RTS_HEADLESS_SMOKE then
        _G.SKI_RTS_HEADLESS_SMOKE.advance("t08_campaign_map")
    end

    if engine.input.is_pressed("esc") then
        if self.pending_battle then
            self.pending_battle = nil
            return
        end
        sfx.play_ui("ui_click")
        engine.scene.load("hub")
        return
    end

    if campaign_state.banner_time > 0.0 then
        campaign_state.banner_time = math.max(0.0, campaign_state.banner_time - engine.time.unscaled_dt())
    end

    -- Smooth 3D army pawn march along road
    if self.moving_anim then
        local m = self.moving_anim
        m.t = math.min(1.0, m.t + engine.time.unscaled_dt() / m.dur)
        local k = m.t * m.t * (3.0 - 2.0 * m.t)
        m.army.x = m.sx + (m.tx - m.sx) * k
        m.army.z = m.sz + (m.tz - m.sz) * k
        local y = engine.terrain.get_height(m.army.x, m.army.z)
        local yaw = math.deg(math.atan(m.tx - m.sx, m.tz - m.sz))
        if m.army.pawn_eid then
            engine.entity.set_position(m.army.pawn_eid, m.army.x, y, m.army.z)
            engine.entity.set_rotation(m.army.pawn_eid, 0, yaw, 0)
        end

        if m.t >= 1.0 then
            local dst = m.dst
            local army = m.army
            self.moving_anim = nil

            local enemy_gar = campaign_state.get_army_at(dst.id, "enemy")
            if dst.owner == "enemy" or enemy_gar then
                -- Open Pre-Battle Engagement Modal (Fight in 3D or Auto-Resolve!)
                self.pending_battle = {
                    settlement = dst,
                    player_army = army,
                    enemy_roster = enemy_gar and enemy_gar.roster or {
                        { archetype = "swordsman", name = "Town Watch", men = 20, max_men = 24 },
                        { archetype = "archer",    name = "Militia Bows", men = 14, max_men = 18 },
                    },
                }
                sfx.play_horn(0.50)
            else
                army.settlement_id = dst.id
                if dst.owner == "neutral" then
                    dst.owner = "player"
                    self:spawn_settlement_flag(dst)
                    sfx.play_ui("settlement_capture", 0.65)
                    campaign_state.banner_msg  = "Annexed neutral " .. dst.name .. "! (+" .. dst.income .. "g/turn)"
                    campaign_state.banner_time = 3.5
                end
            end
        end
    end

    -- Mouse picking on 3D Campaign Map
    local hud_blocked = self:is_mouse_over_hud() or (self.pending_battle ~= nil) or (self.moving_anim ~= nil)
    local wx, _, wz, has_world = engine.input.mouse_world()
    self.hovered_settlement = (not hud_blocked and has_world) and self:pick_settlement(wx, wz) or nil

    if not hud_blocked and has_world then
        if engine.input.is_pressed("lmb") then
            if self.hovered_settlement then
                local pa = campaign_state.get_army_at(self.hovered_settlement.id, "player")
                if pa then
                    self.selected_army = pa
                    sfx.play_ui("ui_click")
                end
            end
        elseif engine.input.is_pressed("rmb") and self.selected_army and self.hovered_settlement then
            self:command_army_to_settlement(self.selected_army, self.hovered_settlement)
        end
    end

    -- Draw road network & reachable destination rings on the 3D terrain
    engine.tactical.clear()
    local drawn = {}
    for _, s in ipairs(campaign_state.settlements) do
        for _, lid in ipairs(s.links) do
            local key = (s.id < lid) and (s.id .. "_" .. lid) or (lid .. "_" .. s.id)
            if not drawn[key] then
                drawn[key] = true
                local o = campaign_state.get_settlement(lid)
                if o then
                    engine.tactical.line(s.x, s.z, o.x, o.z, {
                        width       = 0.55,
                        color       = { 216, 198, 152, 165 },
                        dashed      = true,
                        dash_length = 2.8,
                        y_offset    = 0.16,
                    })
                end
            end
        end

        local ring_col = (s.owner == "player") and { 82, 164, 248, 210 }
                      or ((s.owner == "enemy") and { 235, 78, 72, 210 } or { 222, 218, 200, 190 })
        if self.hovered_settlement == s then ring_col = tuning.colors.gold end
        engine.tactical.ring(s.x, s.z, 6.2, {
            thickness = (self.hovered_settlement == s) and 0.40 or 0.24,
            color     = ring_col,
            segments  = 28,
            y_offset  = 0.14,
        })
    end

    -- Highlight reachable linked roads & green destination rings for selected army
    if self.selected_army and self.selected_army.mp > 0 and not self.moving_anim then
        local cur_s = campaign_state.get_settlement(self.selected_army.settlement_id)
        if cur_s then
            engine.tactical.ring(self.selected_army.x, self.selected_army.z, 2.8, {
                thickness = 0.32, color = tuning.colors.gold, segments = 20, y_offset = 0.18,
            })
            for _, lid in ipairs(cur_s.links) do
                local dst = campaign_state.get_settlement(lid)
                if dst then
                    local col = (dst.owner == "enemy") and { 255, 104, 86, 230 } or { 118, 244, 146, 225 }
                    engine.tactical.arrow(cur_s.x, cur_s.z, dst.x, dst.z, {
                        width = 0.45, head_width = 1.6, head_length = 2.2, color = col, y_offset = 0.22,
                    })
                end
            end
        end
    end
end

function scene:on_draw_ui()
    if not self.ready then
        self.loader:draw_ui()
        return
    end

    engine.ui.set_focus(-1)
    self.hud_rects = {}

    local sc = engine.ui.scale()
    if sc <= 0.001 then sc = 1.0 end
    local vw = engine.ui.virtual_size()

    -- 1. Floating Settlement Nameplates above each 3D town/castle
    for _, s in ipairs(campaign_state.settlements) do
        local vis, sx, sy = engine.camera.world_to_screen(s.x, engine.terrain.get_height(s.x, s.z) + 5.8, s.z)
        if vis then
            local vx, vy = sx / sc, sy / sc
            local bw, bh = 122, 34
            local r = { x = vx - bw * 0.5, y = vy - bh, w = bw, h = bh }
            local tint = (s.owner == "player") and { 172, 208, 255, 240 }
                      or ((s.owner == "enemy") and { 255, 162, 158, 240 } or { 224, 218, 204, 230 })
            engine.ui.panel(r, { tint = tint })
            engine.ui.label(s.name, vx, r.y + 4, 13, tuning.colors.gold, "center", ui_skin.fonts.header)
            engine.ui.label(string.format("%s | +%dg", s.kind, s.income), vx, r.y + 18, 11, tuning.colors.parchment, "center", ui_skin.fonts.body)
        end
    end

    -- 2. Top-Center Campaign Treasury & Turn Bar
    local top_w, top_h = 540, 62
    local top = engine.ui.anchor_rect("top_center", 0, 10, top_w, top_h)
    self.hud_rects[#self.hud_rects + 1] = top
    engine.ui.panel(top)
    engine.ui.label(string.format("TURN %d   |   TREASURY: %dg (+%dg/turn)",
                    campaign_state.turn, campaign_state.gold, campaign_state.get_player_income()),
                    top.x + 18, top.y + 12, 15, tuning.colors.gold, "left", ui_skin.fonts.header)
    engine.ui.label("RMB a connected settlement to march/attack   |   Esc: Hub",
                    top.x + 18, top.y + 36, 12, tuning.colors.parchment, "left", ui_skin.fonts.body)

    if engine.ui.button({ x = top.x + top_w - 134, y = top.y + 13, w = 120, h = 36 }, "END TURN", { font = ui_skin.fonts.header }) then
        campaign_state.end_turn()
        for _, s in ipairs(campaign_state.settlements) do self:spawn_settlement_flag(s) end
        self:rebuild_army_pawns()
        sfx.play_horn(0.42)
    end

    if campaign_state.banner_time > 0.0 and campaign_state.banner_msg ~= "" then
        engine.ui.label(campaign_state.banner_msg, vw * 0.5, top.y + top_h + 8, 15, tuning.colors.gold, "center", ui_skin.fonts.header)
    end

    -- 3. Top-Right Reset / Hub Box
    local nav = engine.ui.anchor_rect("top_right", 12, 10, 168, 86)
    self.hud_rects[#self.hud_rects + 1] = nav
    engine.ui.panel(nav)
    if engine.ui.button({ x = nav.x + 12, y = nav.y + 10, w = 144, h = 30 }, "New Campaign", { font = ui_skin.fonts.header }) then
        campaign_state.reset()
        sfx.play_ui("ui_click")
        engine.scene.reload()
    end
    if engine.ui.button({ x = nav.x + 12, y = nav.y + 46, w = 144, h = 30 }, "Back to Hub", { font = ui_skin.fonts.header }) then
        sfx.play_ui("ui_click")
        engine.scene.load("hub")
    end

    -- 4. Bottom-Left Recruitment & Army Management Panel (Recruit, Reorder, Merge, Disband)
    local army = self.selected_army
    if army then
        local cur_s = campaign_state.get_settlement(army.settlement_id)
        local can_recruit = (cur_s and cur_s.owner == "player")

        local rec = engine.ui.anchor_rect("bottom_left", 12, 10, 290, 232)
        self.hud_rects[#self.hud_rects + 1] = rec
        engine.ui.panel(rec)
        engine.ui.label(string.format("%s  (MP: %d/%d)", army.name, army.mp, army.max_mp),
                        rec.x + 14, rec.y + 10, 13, tuning.colors.gold, "left", ui_skin.fonts.header)
        engine.ui.label("RECRUIT AT " .. (cur_s and string.upper(cur_s.name) or "FIELD"),
                        rec.x + 14, rec.y + 30, 12, tuning.colors.gold_soft, "left", ui_skin.fonts.body)

        for idx, cat in ipairs(campaign_state.RECRUIT_CATALOG) do
            local r = { x = rec.x + 14, y = rec.y + 52 + (idx - 1) * 32, w = 262, h = 28 }
            local ok = can_recruit and (campaign_state.gold >= cat.cost) and (#army.roster < 10)
            local lbl = string.format("+ %s  (%dg)", cat.name, cat.cost)
            if engine.ui.button(r, lbl, { enabled = ok, font = ui_skin.fonts.header }) then
                local succ, msg = campaign_state.recruit_unit(army, cat.archetype)
                campaign_state.banner_msg  = msg
                campaign_state.banner_time = 2.2
                sfx.play_ui(succ and "ui_order" or "ui_click", 0.50)
            end
        end

        -- Reorder / Merge / Disband toolbar for currently highlighted army card
        local ty = rec.y + 188
        if engine.ui.button({ x = rec.x + 14, y = ty, w = 44, h = 30 }, "<", { font = ui_skin.fonts.header }) then
            local ok, ni = campaign_state.reorder_unit(army, self.selected_slot, -1)
            if ok then self.selected_slot = ni; sfx.play_ui("ui_click") end
        end
        if engine.ui.button({ x = rec.x + 62, y = ty, w = 44, h = 30 }, ">", { font = ui_skin.fonts.header }) then
            local ok, ni = campaign_state.reorder_unit(army, self.selected_slot, 1)
            if ok then self.selected_slot = ni; sfx.play_ui("ui_click") end
        end
        if engine.ui.button({ x = rec.x + 112, y = ty, w = 78, h = 30 }, "Merge", { font = ui_skin.fonts.header }) then
            local m = campaign_state.merge_wounded(army)
            campaign_state.banner_msg  = (m > 0) and ("Merged " .. m .. " wounded regiment(s).") or "No wounded pairs to merge."
            campaign_state.banner_time = 2.2
            sfx.play_ui("ui_switch")
        end
        if engine.ui.button({ x = rec.x + 196, y = ty, w = 80, h = 30 }, "Disband", { font = ui_skin.fonts.header }) then
            local ok, msg = campaign_state.disband_unit(army, self.selected_slot)
            if ok then self.selected_slot = math.max(1, math.min(#army.roster, self.selected_slot)) end
            campaign_state.banner_msg  = msg or ""
            campaign_state.banner_time = 2.0
            sfx.play_ui("ui_click")
        end

        -- 5. Bottom-Center Army Roster Card Strip
        local card_w, card_h, gap = 74, 104, 6
        local strip_w = math.max(180, #army.roster * card_w + math.max(0, #army.roster - 1) * gap + 22)
        local tray = engine.ui.anchor_rect("bottom_center", 120, 10, strip_w, card_h + 20)
        self.hud_rects[#self.hud_rects + 1] = tray
        engine.ui.panel(tray)

        for i, u in ipairs(army.roster) do
            local arch = tuning.archetypes[u.archetype] or tuning.archetypes.swordsman
            local cr = { x = tray.x + 11 + (i - 1) * (card_w + gap), y = tray.y + 10, w = card_w, h = card_h }
            local clicked = engine.ui.unit_card(cr, {
                portrait     = ui_skin.get_icon(arch.portrait_key),
                label        = (u.archetype == "general") and "GEN" or arch.short,
                count_text   = tostring(u.men),
                hp           = u.men / math.max(1, u.max_men),
                morale       = 1.0,
                hp_color     = tuning.colors.hp_green,
                morale_color = tuning.colors.morale_gold,
                accent       = (u.archetype == "general") and tuning.colors.gold or tuning.colors.player_primary,
                selected     = (self.selected_slot == i),
                font         = ui_skin.fonts.header,
            })
            if clicked then
                self.selected_slot = i
                sfx.play_ui("ui_click")
            end
        end
    end

    -- 6. Pre-Battle Engagement Modal (Fight Live 3D Battle in T07 OR Auto-Resolve!)
    if self.pending_battle then
        local pb = self.pending_battle
        engine.ui.dim_backdrop(0.58)
        local pw, ph = 560, 260
        local box = engine.ui.anchor_rect("center", 0, 0, pw, ph)
        self.hud_rects[#self.hud_rects + 1] = box
        engine.ui.panel(box)

        engine.ui.label("BATTLE FOR " .. string.upper(pb.settlement.name), vw * 0.5, box.y + 22, 26, tuning.colors.gold, "center", ui_skin.fonts.title)
        engine.ui.label(string.format("Your Host (%d regiments) vs. Enemy Garrison (%d regiments)",
                        #pb.player_army.roster, #pb.enemy_roster),
                        vw * 0.5, box.y + 66, 15, tuning.colors.parchment, "center", ui_skin.fonts.body)

        local by = box.y + ph - 72
        if engine.ui.button({ x = box.x + 28, y = by, w = 175, h = 42 }, "FIGHT 3D BATTLE", { font = ui_skin.fonts.header }) then
            sfx.play_horn(0.55)
            engine.scene.load("t07_morale_audio_ai", {
                campaign_battle = {
                    settlement_id   = pb.settlement.id,
                    settlement_name = pb.settlement.name,
                    player_roster   = pb.player_army.roster,
                    enemy_roster    = pb.enemy_roster,
                },
            })
            return
        end
        if engine.ui.button({ x = box.x + 215, y = by, w = 160, h = 42 }, "AUTO-RESOLVE", { font = ui_skin.fonts.header }) then
            local p_str, e_str = #pb.player_army.roster, #pb.enemy_roster
            local won = (p_str >= e_str)
            for _, u in ipairs(pb.player_army.roster) do
                if u.archetype ~= "general" then
                    u.men = math.max(4, math.floor(u.men * (won and 0.80 or 0.55)))
                end
            end
            campaign_state.apply_battle_result(pb.settlement.id, won, pb.player_army.roster)
            self:spawn_settlement_flag(pb.settlement)
            self:rebuild_army_pawns()
            self.pending_battle = nil
            sfx.play_ui("settlement_capture", 0.65)
            return
        end
        if engine.ui.button({ x = box.x + 388, y = by, w = 144, h = 42 }, "RETREAT", { font = ui_skin.fonts.header }) then
            self.pending_battle = nil
            sfx.play_ui("ui_click")
        end
    elseif campaign_state.check_campaign_victory() then
        engine.ui.dim_backdrop(0.58)
        local box = engine.ui.anchor_rect("center", 0, 0, 520, 220)
        self.hud_rects[#self.hud_rects + 1] = box
        engine.ui.panel(box)
        engine.ui.label("REALM CONQUERED!", vw * 0.5, box.y + 28, 30, tuning.colors.gold, "center", ui_skin.fonts.title)
        engine.ui.label("All enemy provinces have fallen under your banner in " .. campaign_state.turn .. " turns!",
                        vw * 0.5, box.y + 78, 15, tuning.colors.parchment, "center", ui_skin.fonts.body)
        if engine.ui.button({ x = vw * 0.5 - 110, y = box.y + 144, w = 220, h = 40 }, "NEW CAMPAIGN", { font = ui_skin.fonts.header }) then
            campaign_state.reset()
            engine.scene.reload()
        end
    end
end

return scene