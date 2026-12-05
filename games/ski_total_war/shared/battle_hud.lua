-- Production Total War Battle HUD (100% Asset-Driven Sprite UI)
-- Includes: Balance of Power + Speed Controls, Clickable Minimap + Bird's-Eye & Marker tools,
-- Elevating Unit Cards (double-click jump), Hideable Unit Stats Panel with live General Rally/Inspire,
-- Stance Tray, and Victory/Defeat Summary Modal.
local tuning        = require("shared.tuning")
local ui_skin       = require("shared.ui_skin")
local sfx           = require("shared.sfx")
local regiment      = require("shared.regiment")
local selection     = require("shared.selection")
local orders        = require("shared.orders")
local battlefield   = require("shared.battlefield")
local tactical_draw = require("shared.tactical_draw")
local morale_mod    = require("shared.morale")

local M = {}

function M.new()
    return {
        hud_rects            = {},
        speed_scale          = 1.0,
        last_nonzero_scale   = 1.0,
        last_card_click_id   = nil,
        last_card_click_time = -10.0,
        minimap_dragging     = false,
        show_stats_panel     = true,
    }
end

function M.is_mouse_over_hud(hud)
    for _, r in ipairs(hud.hud_rects) do
        if engine.ui.is_hovered(r) then
            return true
        end
    end
    return hud.minimap_dragging
end

function M.set_speed(hud, scale)
    if scale > 0.01 then
        hud.last_nonzero_scale = scale
    end
    hud.speed_scale = scale
    engine.time.set_scale(scale)
end

function M.toggle_pause(hud)
    if hud.speed_scale <= 0.01 then
        M.set_speed(hud, hud.last_nonzero_scale or 1.0)
    else
        M.set_speed(hud, 0.0)
    end
    sfx.play_ui("ui_switch", 0.48)
end

function M.toggle_birdseye()
    local rts = engine.camera.get_rts()
    if battlefield.is_birdseye(rts) then
        engine.camera.set_rts({ altitude = tuning.camera_battle.tactical_altitude })
    else
        engine.camera.set_rts({ altitude = tuning.camera_battle.birdseye_altitude })
    end
    sfx.play_ui("ui_switch", 0.45)
end

local function compute_balance(regiments)
    local p_men, e_men = 0, 0
    local p_pwr, e_pwr = 0.0, 0.0
    for _, r in ipairs(regiments) do
        if r.alive_count > 0 then
            local w = (r.archetype == "general") and 2.8 or ((r.archetype == "cavalry") and 2.2 or 1.0)
            local rout_mult = r.routing and 0.25 or 1.0
            local pwr = r.alive_count * w * rout_mult * (0.4 + 0.6 * regiment.get_hp_ratio(r))
            if r.is_player then
                p_men = p_men + r.alive_count
                p_pwr = p_pwr + pwr
            else
                e_men = e_men + r.alive_count
                e_pwr = e_pwr + pwr
            end
        end
    end
    local total = p_pwr + e_pwr
    local ratio = (total > 0.001) and (p_pwr / total) or 0.5
    return ratio, p_men, e_men
end

function M.draw_top_bar(hud, regiments, order_state, deploy_opts)
    local ratio, p_men, e_men = compute_balance(regiments)
    local deploying = deploy_opts and deploy_opts.active

    local bar_w, bar_h = 430, 76
    local box = engine.ui.anchor_rect("top_center", 0, 10, bar_w, bar_h)
    hud.hud_rects[#hud.hud_rects + 1] = box
    engine.ui.panel(box)

    local bp = { x = box.x + 18, y = box.y + 11, w = bar_w - 36, h = 16 }
    engine.ui.panel(bp, { tint = { 185, 170, 140, 255 } })
    local inner_x = bp.x + 3
    local inner_y = bp.y + 3
    local inner_w = bp.w - 6
    local inner_h = bp.h - 6
    local split_w = math.floor(inner_w * ratio + 0.5)
    if ui_skin.tex.bar_fill then
        if split_w > 1 then
            engine.ui.image(ui_skin.tex.bar_fill, { x = inner_x, y = inner_y, w = split_w, h = inner_h }, tuning.colors.player_primary)
        end
        if inner_w - split_w > 1 then
            engine.ui.image(ui_skin.tex.bar_fill, { x = inner_x + split_w, y = inner_y, w = inner_w - split_w, h = inner_h }, tuning.colors.enemy_primary)
        end
        engine.ui.image(ui_skin.tex.bar_fill, { x = inner_x + split_w - 1, y = inner_y - 1, w = 3, h = inner_h + 2 }, tuning.colors.gold)
    end

    engine.ui.label("BLUE  " .. tostring(p_men), bp.x + 4, bp.y + 18, 12, { 155, 208, 255, 255 }, "left", ui_skin.fonts.header)
    engine.ui.label(tostring(e_men) .. "  RED",  bp.x + bp.w - 4, bp.y + 18, 12, { 255, 152, 148, 255 }, "right", ui_skin.fonts.header)

    if deploying then
        local start_r = { x = box.x + (bar_w - 190) * 0.5, y = box.y + 37, w = 190, h = 30 }
        if engine.ui.button(start_r, "START BATTLE", { font = ui_skin.fonts.header }) then
            if deploy_opts.on_start then deploy_opts.on_start() end
        end
    else
        local speeds = {
            { label = "II",   val = 0.0 },
            { label = "0.5x", val = 0.5 },
            { label = "1x",   val = 1.0 },
            { label = "2x",   val = 2.0 },
        }
        local bw, bh, gap = 54, 26, 6
        local total_bw = #speeds * bw + (#speeds - 1) * gap
        local sx = box.x + (bar_w - total_bw) * 0.5
        local sy = box.y + 39

        for i, sp in ipairs(speeds) do
            local r = { x = sx + (i - 1) * (bw + gap), y = sy, w = bw, h = bh }
            local active = (math.abs(hud.speed_scale - sp.val) < 0.05)
            local lbl = active and ("[" .. sp.label .. "]") or sp.label
            if engine.ui.button(r, lbl, { font = ui_skin.fonts.header }) then
                M.set_speed(hud, sp.val)
                sfx.play_ui("ui_switch", 0.48)
            end
        end
    end

    if order_state and order_state.order_status_time > 0.0 and order_state.order_status_text ~= "" then
        local vw = engine.ui.virtual_size()
        engine.ui.label(order_state.order_status_text, vw * 0.5, box.y + bar_h + 6, 15,
                        tuning.colors.gold, "center", ui_skin.fonts.header)
    end
end

function M.draw_minimap(hud, regiments, selected, order_state, draw_state, deploy_opts)
    local map_sz = 166
    local frame_w, frame_h = map_sz + 20, map_sz + 74
    local box = engine.ui.anchor_rect("top_right", 12, 10, frame_w, frame_h)
    hud.hud_rects[#hud.hud_rects + 1] = box
    engine.ui.panel(box)

    local rts = engine.camera.get_rts()
    local is_be = battlefield.is_birdseye(rts)
    engine.ui.label(is_be and "BIRD'S-EYE PLAN" or "TACTICAL MAP",
                    box.x + frame_w * 0.5, box.y + 7, 12, tuning.colors.gold, "center", ui_skin.fonts.header)

    local inner = { x = box.x + 10, y = box.y + 26, w = map_sz, h = map_sz }
    local fill_tex = ui_skin.tex.bar_fill

    if fill_tex then
        engine.ui.image(fill_tex, inner, { 52, 66, 44, 240 })
        engine.ui.image(fill_tex, { x = inner.x + map_sz * 0.5, y = inner.y, w = 1, h = map_sz }, { 195, 185, 145, 45 })
        engine.ui.image(fill_tex, { x = inner.x, y = inner.y + map_sz * 0.5, w = map_sz, h = 1 }, { 195, 185, 145, 45 })
    end

    if ui_skin.tex.compass_rose then
        engine.ui.image(ui_skin.tex.compass_rose, { x = inner.x + map_sz - 28, y = inner.y + 4, w = 24, h = 24 }, { 255, 240, 200, 120 })
    end

    local size_x = tuning.battlefield.size_x
    local size_z = tuning.battlefield.size_z

    local function world_to_map(wx, wz)
        local nx = math.max(0.02, math.min(0.98, (wx / size_x) + 0.5))
        local nz = math.max(0.02, math.min(0.98, (wz / size_z) + 0.5))
        return inner.x + nx * inner.w, inner.y + nz * inner.h
    end

    local function map_to_world(vmx, vmy)
        local nx = math.max(0.0, math.min(1.0, (vmx - inner.x) / inner.w))
        local nz = math.max(0.0, math.min(1.0, (vmy - inner.y) / inner.h))
        return (nx - 0.5) * size_x, (nz - 0.5) * size_z
    end

    if fill_tex then
        for _, reg in ipairs(regiments) do
            if reg.alive_count > 0 then
                local px, py = world_to_map(reg.x, reg.z)
                local col = reg.routing and { 235, 235, 235, 235 }
                         or (reg.is_player
                             and (reg.selected and { 255, 224, 92, 255 }
                                  or (reg.is_general and { 248, 204, 72, 255 } or { 72, 152, 248, 245 }))
                             or  { 226, 66, 62, 245 })
                local pw = reg.is_general and 10 or 8
                local ph = reg.is_general and 7 or 5
                engine.ui.image(fill_tex, { x = px - pw * 0.5, y = py - ph * 0.5, w = pw, h = ph }, col)
            end
        end

        local tx, _, tz = engine.camera.get_target()
        local cx, cy = world_to_map(tx, tz)
        local box_s = math.min(map_sz - 6, 12 + (rts.zoom_t or 0.3) * 34)
        engine.ui.image(fill_tex, { x = cx - box_s * 0.5, y = cy - box_s * 0.5, w = box_s, h = 1.5 }, tuning.colors.parchment)
        engine.ui.image(fill_tex, { x = cx - box_s * 0.5, y = cy + box_s * 0.5, w = box_s, h = 1.5 }, tuning.colors.parchment)
        engine.ui.image(fill_tex, { x = cx - box_s * 0.5, y = cy - box_s * 0.5, w = 1.5, h = box_s }, tuning.colors.parchment)
        engine.ui.image(fill_tex, { x = cx + box_s * 0.5, y = cy - box_s * 0.5, w = 1.5, h = box_s }, tuning.colors.parchment)
    end

    local btn_y = inner.y + map_sz + 8
    local be_rect = { x = box.x + 10, y = btn_y, w = 80, h = 28 }
    if engine.ui.button(be_rect, is_be and "[V] Close" or "[V] Map", { font = ui_skin.fonts.header }) then
        M.toggle_birdseye()
    end

    if draw_state then
        local mk_rect = { x = box.x + 96, y = btn_y, w = 80, h = 28 }
        local mk_lbl  = draw_state.enabled and "[M] Draw*" or "[M] Draw"
        if engine.ui.button(mk_rect, mk_lbl, { font = ui_skin.fonts.header }) then
            tactical_draw.toggle(draw_state)
        end
    end

    local hovered = engine.ui.is_hovered(inner)
    local sc = engine.ui.scale()
    if sc <= 0.001 then sc = 1.0 end
    local mx, my = engine.input.mouse_pos()
    local vmx, vmy = mx / sc, my / sc

    if hovered and engine.input.is_pressed("lmb") then
        hud.minimap_dragging = true
    end
    if hud.minimap_dragging then
        if engine.input.is_down("lmb") then
            local wx, wz = map_to_world(vmx, vmy)
            engine.camera.jump_to(wx, wz, false)
        else
            hud.minimap_dragging = false
        end
    elseif hovered and engine.input.is_pressed("rmb") and selected and #selected > 0 and order_state then
        local wx, wz = map_to_world(vmx, vmy)
        orders.issue_quick_move(order_state, selected, wx, wz, nil, deploy_opts)
    end
end

function M.draw_unit_card_strip(hud, regiments)
    local player_regs = {}
    for _, reg in ipairs(regiments) do
        if reg.is_player then player_regs[#player_regs + 1] = reg end
    end
    if #player_regs == 0 then return end

    local card_w, card_h, gap = 78, 110, 7
    local strip_w = #player_regs * card_w + math.max(0, #player_regs - 1) * gap + 22
    local tray = engine.ui.anchor_rect("bottom_center", 0, 10, strip_w, card_h + 20)
    hud.hud_rects[#hud.hud_rects + 1] = tray
    engine.ui.panel(tray)

    local shift_down = engine.input.is_down("shift")
    local ctrl_down  = engine.input.is_down("ctrl")
    local now        = engine.time.unscaled_elapsed()

    for i, reg in ipairs(player_regs) do
        local cr = {
            x = tray.x + 11 + (i - 1) * (card_w + gap),
            y = tray.y + 10,
            w = card_w,
            h = card_h,
        }
        local badge = reg.routing and "FLEE" or (reg.is_general and "GEN" or (reg.control_group and tostring(reg.control_group) or ""))
        local clicked, hovered = engine.ui.unit_card(cr, {
            portrait     = ui_skin.get_icon(reg.arch.portrait_key),
            label        = badge,
            count_text   = tostring(reg.alive_count),
            hp           = regiment.get_hp_ratio(reg),
            morale       = reg.morale / math.max(1, reg.max_morale),
            hp_color     = tuning.colors.hp_green,
            morale_color = reg.routing and { 255, 96, 86, 255 } or tuning.colors.morale_gold,
            accent       = reg.is_general and tuning.colors.gold or tuning.colors.player_primary,
            selected     = reg.selected,
            routing      = reg.routing,
            enabled      = (reg.alive_count > 0 and not reg.routing),
            font         = ui_skin.fonts.header,
        })

        if hovered then reg.hovered = true end

        if clicked and not reg.routing then
            local is_double = (hud.last_card_click_id == reg.id) and ((now - hud.last_card_click_time) <= 0.36)
            if is_double then
                if not shift_down then selection.clear_selection(regiments) end
                reg.selected = true
                engine.camera.jump_to(reg.x, reg.z, false)
                sfx.play_ui("ui_order", 0.55)
                hud.last_card_click_id = nil
            else
                if ctrl_down then
                    selection.select_same_type(regiments, reg.archetype, shift_down)
                    sfx.play_ui("ui_switch", 0.55)
                elseif shift_down then
                    reg.selected = not reg.selected
                    sfx.play_ui("ui_click", 0.45)
                else
                    selection.clear_selection(regiments)
                    reg.selected = true
                    sfx.play_ui("ui_click", 0.48)
                end
                hud.last_card_click_id   = reg.id
                hud.last_card_click_time = now
            end
        end
    end
end

function M.draw_unit_stats_panel(hud, regiments, selected, hovered_reg, morale_st)
    local focus = (selected and selected[1]) or hovered_reg
    local panel_w = 310

    if not hud.show_stats_panel then
        local tab = engine.ui.anchor_rect("bottom_left", 12, 112, 134, 30)
        hud.hud_rects[#hud.hud_rects + 1] = tab
        if engine.ui.button(tab, "[I] Show Stats", { font = ui_skin.fonts.header }) then
            hud.show_stats_panel = true
            sfx.play_ui("ui_switch", 0.45)
        end
        return
    end

    if not focus then return end

    local arch    = focus.arch
    local is_gen  = focus.is_general
    local panel_h = is_gen and 236 or 194
    local box     = engine.ui.anchor_rect("bottom_left", 12, 112, panel_w, panel_h)
    hud.hud_rects[#hud.hud_rects + 1] = box
    engine.ui.panel(box)

    local title = focus.name .. (is_gen and "  [GENERAL]" or "")
    engine.ui.label(title, box.x + 14, box.y + 10, 14,
                    is_gen and tuning.colors.gold or tuning.colors.parchment,
                    "left", ui_skin.fonts.header)

    local hide_r = { x = box.x + panel_w - 64, y = box.y + 8, w = 52, h = 22 }
    if engine.ui.button(hide_r, "Hide", { font = ui_skin.fonts.header }) then
        hud.show_stats_panel = false
        sfx.play_ui("ui_switch", 0.45)
    end

    local portrait = ui_skin.get_icon(arch.portrait_key)
    if portrait then
        engine.ui.image(portrait, { x = box.x + 14, y = box.y + 36, w = 58, h = 68 }, { 255, 255, 255, 255 })
    end

    local bx = box.x + 82
    local bw = panel_w - 96
    engine.ui.label(string.format("%s  |  Men: %d/%d  Kills: %d", arch.short, focus.alive_count, focus.max_count, focus.kills or 0),
                    bx, box.y + 36, 12, tuning.colors.gold_soft, "left", ui_skin.fonts.body)

    local hp_r  = regiment.get_hp_ratio(focus)
    local mor_r = focus.morale / math.max(1, focus.max_morale)
    local m_lbl = focus.morale_state or "STEADY"
    engine.ui.progress_bar({ x = bx, y = box.y + 58, w = bw, h = 16 }, hp_r, {
        fill_color = tuning.colors.hp_green,
        text       = string.format("HP  %d%%", math.floor(hp_r * 100 + 0.5)),
        font       = ui_skin.fonts.header,
    })
    engine.ui.progress_bar({ x = bx, y = box.y + 80, w = bw, h = 16 }, mor_r, {
        fill_color = focus.routing and { 242, 82, 76, 255 } or tuning.colors.morale_gold,
        text       = string.format("%s  (%d)", m_lbl, math.floor(focus.morale + 0.5)),
        font       = ui_skin.fonts.header,
    })

    local sy = box.y + 114
    local col2 = box.x + 162
    engine.ui.label("Attack:  " .. tostring(arch.attack),   box.x + 16, sy,      14, tuning.colors.parchment, "left", ui_skin.fonts.body)
    engine.ui.label("Defense: " .. tostring(arch.defense),  col2,       sy,      14, tuning.colors.parchment, "left", ui_skin.fonts.body)
    engine.ui.label(string.format("Speed:   %.1f / %.1f", arch.walk_speed, arch.run_speed),
                    box.x + 16, sy + 22, 14, tuning.colors.parchment, "left", ui_skin.fonts.body)
    local bonus_txt = arch.anti_cav_mult and ("Anti-Cav: x" .. tostring(arch.anti_cav_mult))
                   or ((arch.range and arch.range > 5.0) and ("Range:   " .. tostring(arch.range) .. "m")
                   or (string.format("Chg:+%d  M:%.1f", arch.charge_bonus or 0, arch.mass or 1.0)))
    engine.ui.label(bonus_txt, col2, sy + 22, 13, tuning.colors.gold_soft, "left", ui_skin.fonts.body)

    local stance_str = (focus.stance_run and "Run" or "Walk")
                    .. (focus.stance_guard and " | Guard" or "")
                    .. (focus.archetype == "archer" and (focus.stance_fire and " | Fire" or " | Hold Fire") or "")
    engine.ui.label("Stance:  " .. stance_str, box.x + 16, sy + 46, 13, tuning.colors.parchment, "left", ui_skin.fonts.body)

    -- Live General Abilities (Rally + Inspire) with real cooldowns
    if is_gen and focus.abilities and focus.is_player then
        engine.ui.label(string.format("Command Aura: %.0fm   |   Active Abilities:", focus.aura_radius),
                        box.x + 16, sy + 72, 12, tuning.colors.gold, "left", ui_skin.fonts.body)
        local aw = 132
        for idx, ab in ipairs(focus.abilities) do
            local ready = ((ab.timer or 0.0) <= 0.0) and (not focus.routing)
            local lbl = ready and ab.name or string.format("%s (%ds)", ab.name, math.ceil(ab.timer))
            local ar = { x = box.x + 16 + (idx - 1) * (aw + 12), y = sy + 92, w = aw, h = 24 }
            if engine.ui.button(ar, lbl, { enabled = ready, font = ui_skin.fonts.header }) then
                if morale_st then
                    morale_mod.trigger_ability(morale_st, focus, ab.id, regiments)
                else
                    sfx.play_horn(0.45)
                end
            end
        end
    end
end

function M.draw_stance_tray(hud, selected, order_state)
    local has_sel = (selected and #selected > 0)
    local has_archer = false
    local any_run, any_guard, any_skirm, any_fire = false, false, false, false

    if has_sel then
        for _, r in ipairs(selected) do
            if r.stance_run   then any_run   = true end
            if r.stance_guard then any_guard = true end
            if r.archetype == "archer" then
                has_archer = true
                if r.stance_skirmish then any_skirm = true end
                if r.stance_fire     then any_fire  = true end
            end
        end
    end

    local tray_w, tray_h = 310, 96
    local box = engine.ui.anchor_rect("bottom_left", 12, 10, tray_w, tray_h)
    hud.hud_rects[#hud.hud_rects + 1] = box
    engine.ui.panel(box)

    local hdr_txt = has_sel
        and string.format("ORDERS  (%d SELECTED)", #selected)
        or  "ORDERS  (SELECT A REGIMENT)"
    engine.ui.label(hdr_txt, box.x + 14, box.y + 8, 12, tuning.colors.gold, "left", ui_skin.fonts.header)

    local btns = {
        { key = "run",      icon = "stance_run",      hotkey = "R", active = any_run,   enabled = has_sel },
        { key = "guard",    icon = "stance_guard",    hotkey = "G", active = any_guard, enabled = has_sel },
        { key = "skirmish", icon = "stance_skirmish", hotkey = "K", active = any_skirm, enabled = has_archer },
        { key = "fire",     icon = "stance_fire",     hotkey = "F", active = any_fire,  enabled = has_archer },
        { key = "halt",     icon = "stance_halt",     hotkey = "H", active = false,     enabled = has_sel },
    }

    local bw, bh, gap = 52, 54, 6
    local start_x = box.x + 12
    local start_y = box.y + 30

    for i, b in ipairs(btns) do
        local r = { x = start_x + (i - 1) * (bw + gap), y = start_y, w = bw, h = bh }
        if engine.ui.button(r, "", { enabled = b.enabled }) then
            if order_state then orders.apply_stance_toggle(order_state, selected, b.key) end
        end

        local ic = ui_skin.get_icon(b.icon)
        if ic then
            local ic_col = (not b.enabled) and { 110, 108, 104, 140 }
                        or (b.active and tuning.colors.gold or tuning.colors.parchment)
            engine.ui.image(ic, { x = r.x + 11, y = r.y + 7, w = 30, h = 30 }, ic_col)
        end

        local lbl_col = b.active and tuning.colors.gold or { 190, 184, 170, 220 }
        engine.ui.label(b.hotkey, r.x + bw * 0.5, r.y + 37, 11, lbl_col, "center", ui_skin.fonts.header)
    end
end

-- Post-Battle Victory / Defeat Modal (returns clicked action: "continue" | "rematch" | "hub" | nil)
function M.draw_outcome_modal(hud, regiments, morale_st, is_campaign)
    if not morale_st or not morale_st.outcome then return nil end

    local p_alive, p_lost, e_alive, e_lost = 0, 0, 0, 0
    for _, r in ipairs(regiments) do
        if r.is_player then
            p_alive = p_alive + r.alive_count
            p_lost  = p_lost  + (r.casualties or 0)
        else
            e_alive = e_alive + r.alive_count
            e_lost  = e_lost  + (r.casualties or 0)
        end
    end

    local vw = engine.ui.virtual_size()
    engine.ui.dim_backdrop(0.62)

    local pw, ph = 560, 310
    local box = engine.ui.anchor_rect("center", 0, 0, pw, ph)
    hud.hud_rects[#hud.hud_rects + 1] = box
    engine.ui.panel(box)

    local won = (morale_st.outcome == "victory")
    local title = won and "DECISIVE VICTORY!" or "CRUSHING DEFEAT"
    local t_col = won and tuning.colors.gold or { 255, 98, 88, 255 }
    engine.ui.label(title, vw * 0.5, box.y + 24, 30, t_col, "center", ui_skin.fonts.title)
    engine.ui.label(morale_st.outcome_reason or "", vw * 0.5, box.y + 66, 14, tuning.colors.parchment, "center", ui_skin.fonts.body)

    local stat_box = { x = box.x + 30, y = box.y + 104, w = pw - 60, h = 112 }
    engine.ui.panel(stat_box, { tint = { 195, 186, 165, 230 } })
    engine.ui.label("BLUE ARMY", stat_box.x + 24, stat_box.y + 16, 14, { 150, 206, 255, 255 }, "left", ui_skin.fonts.header)
    engine.ui.label(string.format("Remaining: %d", p_alive),  stat_box.x + 24, stat_box.y + 44, 15, tuning.colors.parchment, "left", ui_skin.fonts.body)
    engine.ui.label(string.format("Casualties: %d", p_lost),  stat_box.x + 24, stat_box.y + 70, 15, { 255, 168, 158, 255 }, "left", ui_skin.fonts.body)

    engine.ui.label("RED ARMY", stat_box.x + stat_box.w - 24, stat_box.y + 16, 14, { 255, 148, 142, 255 }, "right", ui_skin.fonts.header)
    engine.ui.label(string.format("Remaining: %d", e_alive),  stat_box.x + stat_box.w - 24, stat_box.y + 44, 15, tuning.colors.parchment, "right", ui_skin.fonts.body)
    engine.ui.label(string.format("Casualties: %d", e_lost),  stat_box.x + stat_box.w - 24, stat_box.y + 70, 15, { 255, 168, 158, 255 }, "right", ui_skin.fonts.body)

    local by = box.y + ph - 64
    if is_campaign then
        if engine.ui.button({ x = vw * 0.5 - 120, y = by, w = 240, h = 40 }, "RETURN TO CAMPAIGN", { font = ui_skin.fonts.header }) then
            return "continue"
        end
    else
        if engine.ui.button({ x = box.x + 60, y = by, w = 200, h = 40 }, "REMATCH", { font = ui_skin.fonts.header }) then
            return "rematch"
        end
        if engine.ui.button({ x = box.x + pw - 260, y = by, w = 200, h = 40 }, "BACK TO HUB", { font = ui_skin.fonts.header }) then
            return "hub"
        end
    end
    return nil
end

function M.draw_all(hud, regiments, selected, hovered_reg, order_state, draw_state, deploy_opts, title_text, morale_st)
    engine.ui.set_focus(-1)
    hud.hud_rects = {}

    M.draw_top_bar(hud, regiments, order_state, deploy_opts)
    M.draw_minimap(hud, regiments, selected, order_state, draw_state, deploy_opts)
    M.draw_unit_card_strip(hud, regiments)
    M.draw_unit_stats_panel(hud, regiments, selected, hovered_reg, morale_st)
    M.draw_stance_tray(hud, selected, order_state)

    if title_text then
        local badge = engine.ui.anchor_rect("top_left", 12, 10, 310, 74)
        hud.hud_rects[#hud.hud_rects + 1] = badge
        engine.ui.panel(badge)
        local phase_tag = (deploy_opts and deploy_opts.active) and " [DEPLOYMENT]" or ""
        engine.ui.label(title_text .. phase_tag, badge.x + 14, badge.y + 10, 13, tuning.colors.gold, "left", ui_skin.fonts.header)
        local line2 = (draw_state and draw_state.enabled)
            and "MARKER ACTIVE: LMB Drag=Line | Click=Ping"
            or  "[V] Bird's-Eye  [M] Marker  [I] Stats"
        engine.ui.label(line2, badge.x + 14, badge.y + 31, 12,
                        (draw_state and draw_state.enabled) and tuning.colors.gold or tuning.colors.parchment,
                        "left", ui_skin.fonts.body)
        engine.ui.label("2xClick Card: Jump  |  Esc: Hub", badge.x + 14, badge.y + 49, 12, tuning.colors.gold_soft, "left", ui_skin.fonts.body)
    end
end

return M