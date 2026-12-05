-- Production Total War Battle HUD (100% Asset-Driven Sprite UI)
-- Includes: Balance of Power + Speed Controls, Clickable Minimap, Elevating Unit Cards
-- (with double-click camera jump), and Contextual Stance Tray.
local tuning    = require("shared.tuning")
local ui_skin   = require("shared.ui_skin")
local sfx       = require("shared.sfx")
local regiment  = require("shared.regiment")
local selection = require("shared.selection")
local orders    = require("shared.orders")

local M = {}

function M.new()
    return {
        hud_rects            = {},
        speed_scale          = 1.0,
        last_nonzero_scale   = 1.0,
        last_card_click_id   = nil,
        last_card_click_time = -10.0,
        minimap_dragging     = false,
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

-- Computes total army power & headcounts for Balance of Power bar
local function compute_balance(regiments)
    local p_men, e_men = 0, 0
    local p_pwr, e_pwr = 0.0, 0.0
    for _, r in ipairs(regiments) do
        if r.alive_count > 0 then
            local w = (r.archetype == "cavalry") and 2.2 or 1.0
            local pwr = r.alive_count * w * (0.4 + 0.6 * regiment.get_hp_ratio(r))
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

-- 1. Top-Center Balance of Power & Speed Controls (Pause / 0.5x / 1x / 2x)
function M.draw_top_bar(hud, regiments, order_state)
    local ratio, p_men, e_men = compute_balance(regiments)

    local bar_w, bar_h = 420, 74
    local box = engine.ui.anchor_rect("top_center", 0, 10, bar_w, bar_h)
    hud.hud_rects[#hud.hud_rects + 1] = box
    engine.ui.panel(box)

    -- Balance of Power bar (Blue left vs Red right using sprite fill)
    local bp = { x = box.x + 18, y = box.y + 12, w = bar_w - 36, h = 16 }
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
        -- Gold center balance divider pip
        engine.ui.image(ui_skin.tex.bar_fill, { x = inner_x + split_w - 1, y = inner_y - 1, w = 3, h = inner_h + 2 }, tuning.colors.gold)
    end

    engine.ui.label("BLUE  " .. tostring(p_men), bp.x + 4, bp.y + 18, 13, { 155, 208, 255, 255 }, "left", ui_skin.fonts.header)
    engine.ui.label(tostring(e_men) .. "  RED",  bp.x + bp.w - 4, bp.y + 18, 13, { 255, 152, 148, 255 }, "right", ui_skin.fonts.header)

    -- Speed control buttons: II (0x), 0.5x, 1x, 2x
    local speeds = {
        { label = "II",   val = 0.0 },
        { label = "0.5x", val = 0.5 },
        { label = "1x",   val = 1.0 },
        { label = "2x",   val = 2.0 },
    }
    local bw, bh, gap = 54, 26, 6
    local total_bw = #speeds * bw + (#speeds - 1) * gap
    local sx = box.x + (bar_w - total_bw) * 0.5
    local sy = box.y + 38

    for i, sp in ipairs(speeds) do
        local r = { x = sx + (i - 1) * (bw + gap), y = sy, w = bw, h = bh }
        local active = (math.abs(hud.speed_scale - sp.val) < 0.05)
        local lbl = active and ("[" .. sp.label .. "]") or sp.label
        if engine.ui.button(r, lbl, { font = ui_skin.fonts.header }) then
            M.set_speed(hud, sp.val)
            sfx.play_ui("ui_switch", 0.48)
        end
    end

    -- Subtle floating order confirmation banner right below the top bar
    if order_state and order_state.order_status_time > 0.0 and order_state.order_status_text ~= "" then
        local vw = engine.ui.virtual_size()
        engine.ui.label(order_state.order_status_text, vw * 0.5, box.y + bar_h + 6, 15,
                        tuning.colors.gold, "center", ui_skin.fonts.header)
    end
end

-- 2. Top-Right Clickable Minimap (LMB jump/drag camera; RMB quick-march selected units)
function M.draw_minimap(hud, regiments, selected, order_state)
    local map_sz = 166
    local frame_w, frame_h = map_sz + 20, map_sz + 38
    local box = engine.ui.anchor_rect("top_right", 12, 10, frame_w, frame_h)
    hud.hud_rects[#hud.hud_rects + 1] = box
    engine.ui.panel(box)

    engine.ui.label("TACTICAL MAP", box.x + frame_w * 0.5, box.y + 7, 12, tuning.colors.gold, "center", ui_skin.fonts.header)

    local inner = { x = box.x + 10, y = box.y + 26, w = map_sz, h = map_sz }
    local fill_tex = ui_skin.tex.bar_fill

    -- Muted olive terrain canvas + subtle quadrant gridlines (100% sprite textures)
    if fill_tex then
        engine.ui.image(fill_tex, inner, { 52, 66, 44, 240 })
        engine.ui.image(fill_tex, { x = inner.x + map_sz * 0.5, y = inner.y, w = 1, h = map_sz }, { 195, 185, 145, 45 })
        engine.ui.image(fill_tex, { x = inner.x, y = inner.y + map_sz * 0.5, w = map_sz, h = 1 }, { 195, 185, 145, 45 })
    end

    if ui_skin.tex.compass_rose then
        engine.ui.image(ui_skin.tex.compass_rose, { x = inner.x + map_sz - 30, y = inner.y + 4, w = 26, h = 26 }, { 255, 240, 200, 120 })
    end

    local size_x = tuning.battlefield.size_x
    local size_z = tuning.battlefield.size_z

    local function world_to_map(wx, wz)
        local nx = (wx / size_x) + 0.5
        local nz = (wz / size_z) + 0.5
        nx = math.max(0.02, math.min(0.98, nx))
        nz = math.max(0.02, math.min(0.98, nz))
        return inner.x + nx * inner.w, inner.y + nz * inner.h
    end

    local function map_to_world(vmx, vmy)
        local nx = math.max(0.0, math.min(1.0, (vmx - inner.x) / inner.w))
        local nz = math.max(0.0, math.min(1.0, (vmy - inner.y) / inner.h))
        return (nx - 0.5) * size_x, (nz - 0.5) * size_z
    end

    -- Draw live regiment pips on minimap
    if fill_tex then
        for _, reg in ipairs(regiments) do
            if reg.alive_count > 0 then
                local px, py = world_to_map(reg.x, reg.z)
                local col = reg.is_player
                    and (reg.selected and { 255, 224, 92, 255 } or { 72, 152, 248, 245 })
                    or  { 226, 66, 62, 245 }
                local pw = (reg.archetype == "cavalry") and 9 or 8
                local ph = 5
                engine.ui.image(fill_tex, { x = px - pw * 0.5, y = py - ph * 0.5, w = pw, h = ph }, col)
            end
        end

        -- Draw current camera target indicator box
        local tx, _, tz = engine.camera.get_target()
        local cx, cy = world_to_map(tx, tz)
        local rts = engine.camera.get_rts()
        local box_s = 12 + (rts.zoom_t or 0.3) * 18
        engine.ui.image(fill_tex, { x = cx - box_s * 0.5, y = cy - box_s * 0.5, w = box_s, h = 1.5 }, tuning.colors.parchment)
        engine.ui.image(fill_tex, { x = cx - box_s * 0.5, y = cy + box_s * 0.5, w = box_s, h = 1.5 }, tuning.colors.parchment)
        engine.ui.image(fill_tex, { x = cx - box_s * 0.5, y = cy - box_s * 0.5, w = 1.5, h = box_s }, tuning.colors.parchment)
        engine.ui.image(fill_tex, { x = cx + box_s * 0.5, y = cy - box_s * 0.5, w = 1.5, h = box_s }, tuning.colors.parchment)
    end

    -- Handle Minimap LMB jump/drag & RMB quick march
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
        orders.issue_quick_move(order_state, selected, wx, wz, nil)
    end
end

-- 3. Bottom-Center Elevating Sprite Unit Cards (Double-Click Jumps Camera to Regiment!)
function M.draw_unit_card_strip(hud, regiments)
    local player_regs = {}
    for _, reg in ipairs(regiments) do
        if reg.is_player then player_regs[#player_regs + 1] = reg end
    end
    if #player_regs == 0 then return end

    local card_w, card_h, gap = 82, 114, 8
    local strip_w = #player_regs * card_w + math.max(0, #player_regs - 1) * gap + 24
    local tray = engine.ui.anchor_rect("bottom_center", 0, 10, strip_w, card_h + 20)
    hud.hud_rects[#hud.hud_rects + 1] = tray
    engine.ui.panel(tray)

    local shift_down = engine.input.is_down("shift")
    local ctrl_down  = engine.input.is_down("ctrl")
    local now        = engine.time.unscaled_elapsed()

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
            enabled      = (reg.alive_count > 0),
            font         = ui_skin.fonts.header,
        })

        if hovered then
            reg.hovered = true
        end

        if clicked then
            local is_double = (hud.last_card_click_id == reg.id) and ((now - hud.last_card_click_time) <= 0.36)
            if is_double then
                -- Double-click on unit card: focus selection & smoothly jump camera to unit!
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

-- 4. Bottom-Left Contextual Stance Tray (Walk/Run, Guard, Skirmish, Fire-at-Will, Halt)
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
            if order_state then
                orders.apply_stance_toggle(order_state, selected, b.key)
            end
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

-- Convenience master draw call for full battle scenes (T04+)
function M.draw_all(hud, regiments, selected, order_state, title_text)
    hud.hud_rects = {}

    M.draw_top_bar(hud, regiments, order_state)
    M.draw_minimap(hud, regiments, selected, order_state)
    M.draw_unit_card_strip(hud, regiments)
    M.draw_stance_tray(hud, selected, order_state)

    if title_text then
        local badge = engine.ui.anchor_rect("top_left", 12, 10, 260, 56)
        hud.hud_rects[#hud.hud_rects + 1] = badge
        engine.ui.panel(badge)
        engine.ui.label(title_text, badge.x + 14, badge.y + 10, 13, tuning.colors.gold, "left", ui_skin.fonts.header)
        engine.ui.label("2xClick Card: Jump | Esc: Hub", badge.x + 14, badge.y + 30, 12, tuning.colors.parchment, "left", ui_skin.fonts.body)
    end
end

return M