-- Production PC RTS Mouse Selection & Control Group Controller
-- Fixes close-up picking: tests full-body feet-to-head screen hitboxes on every living soldier!
local ui_skin = require("shared.ui_skin")
local sfx     = require("shared.sfx")

local M = {}

function M.new()
    return {
        dragging         = false,
        drag_start_x     = 0.0,
        drag_start_y     = 0.0,
        drag_curr_x      = 0.0,
        drag_curr_y      = 0.0,
        drag_threshold   = 7.0,
        last_click_time  = -10.0,
        last_click_reg   = nil,
        hovered_reg      = nil,
        tactical_peek    = false,
    }
end

local function dist_xz(ax, az, bx, bz)
    local dx, dz = ax - bx, az - bz
    return math.sqrt(dx * dx + dz * dz)
end

-- Tests full vertical body (feet -> head/shoulders/weapon) of every living soldier in screen space,
-- plus floating regiment banners and ground footprint fallback.
function M.pick_regiment_at_mouse(regiments, mx, my, wx, wz, has_world)
    local best = nil
    local best_depth = 1e9
    local cam_x, cam_y, cam_z = engine.camera.get_position()

    -- 1. Per-soldier full-body vertical screen-space hitbox (works cleanly at max eye-level zoom!)
    for _, reg in ipairs(regiments) do
        if reg.alive_count > 0 then
            local h_world = (reg.arch and reg.arch.hit_height) or 2.1
            local r_ratio = ((reg.arch and reg.arch.hit_radius) or 0.55) / math.max(0.5, h_world)

            for _, s in ipairs(reg.soldiers) do
                if s.alive then
                    local vis_b, bx, by = engine.camera.world_to_screen(s.x, s.y, s.z)
                    local vis_t, tx, ty = engine.camera.world_to_screen(s.x, s.y + h_world, s.z)
                    if vis_b and vis_t then
                        local top_y = math.min(by, ty) - 6.0
                        local bot_y = math.max(by, ty) + 4.0
                        local h_px  = math.max(14.0, bot_y - top_y)
                        local half_w = math.max(10.0, h_px * r_ratio * 0.85)
                        local cx = 0.5 * (bx + tx)

                        if mx >= (cx - half_w) and mx <= (cx + half_w) and my >= top_y and my <= bot_y then
                            local d2 = (s.x - cam_x) ^ 2 + (s.y - cam_y) ^ 2 + (s.z - cam_z) ^ 2
                            if d2 < best_depth then
                                best_depth = d2
                                best = reg
                            end
                        end
                    end
                end
            end
        end
    end
    if best then return best end

    -- 2. Check floating regiment banner badge
    local best_score = 1e9
    for _, reg in ipairs(regiments) do
        if reg.alive_count > 0 then
            local vis, sx, sy = engine.camera.world_to_screen(reg.x, reg.y + 3.4, reg.z)
            if vis then
                if math.abs(mx - sx) <= 44.0 and my >= (sy - 36.0) and my <= (sy + 6.0) then
                    local d2 = (sx - mx) ^ 2 + (sy - my) ^ 2
                    if d2 < best_score then
                        best_score = d2
                        best = reg
                    end
                end
            end
        end
    end
    if best then return best end

    -- 3. Ground footprint radius fallback (helpful in Bird's-Eye view)
    if has_world then
        for _, reg in ipairs(regiments) do
            if reg.alive_count > 0 then
                local d = dist_xz(wx, wz, reg.x, reg.z)
                if d <= reg.radius * 0.95 and d < best_score then
                    best_score = d
                    best = reg
                end
            end
        end
    end
    return best
end

function M.get_selected(regiments)
    local out = {}
    for _, reg in ipairs(regiments) do
        if reg.is_player and reg.alive_count > 0 and reg.selected then
            out[#out + 1] = reg
        end
    end
    return out
end

function M.clear_selection(regiments)
    for _, reg in ipairs(regiments) do
        reg.selected = false
    end
end

function M.select_same_type(regiments, archetype, additive)
    if not additive then M.clear_selection(regiments) end
    for _, reg in ipairs(regiments) do
        if reg.is_player and reg.alive_count > 0 and reg.archetype == archetype then
            reg.selected = true
        end
    end
end

-- Checks if any living soldier (or center) of a regiment falls inside screen marquee box
local function regiment_in_marquee(reg, x0, y0, x1, y1)
    local vis, sx, sy = engine.camera.world_to_screen(reg.x, reg.y + 1.1, reg.z)
    if vis and sx >= x0 and sx <= x1 and sy >= y0 and sy <= y1 then
        return true
    end
    for _, s in ipairs(reg.soldiers) do
        if s.alive then
            local sv, ssx, ssy = engine.camera.world_to_screen(s.x, s.y + 1.0, s.z)
            if sv and ssx >= x0 and ssx <= x1 and ssy >= y0 and ssy <= y1 then
                return true
            end
        end
    end
    return false
end

function M.update(state, regiments, hud_blocked)
    local mx, my = engine.input.mouse_pos()
    local wx, _, wz, has_world = engine.input.mouse_world()
    local shift_down = engine.input.is_down("shift")
    local ctrl_down  = engine.input.is_down("ctrl")
    local now        = engine.time.unscaled_elapsed()

    state.tactical_peek = engine.input.is_down("space")

    for _, reg in ipairs(regiments) do
        reg.hovered = false
    end
    state.hovered_reg = nil

    if not hud_blocked then
        state.hovered_reg = M.pick_regiment_at_mouse(regiments, mx, my, wx, wz, has_world)
        if state.hovered_reg then
            state.hovered_reg.hovered = true
        end
    end

    if not hud_blocked and engine.input.is_pressed("lmb") then
        state.dragging     = true
        state.drag_start_x = mx
        state.drag_start_y = my
        state.drag_curr_x  = mx
        state.drag_curr_y  = my
    end

    if state.dragging and engine.input.is_down("lmb") then
        state.drag_curr_x = mx
        state.drag_curr_y = my
        local dx = math.abs(state.drag_curr_x - state.drag_start_x)
        local dy = math.abs(state.drag_curr_y - state.drag_start_y)
        if dx >= state.drag_threshold or dy >= state.drag_threshold then
            local x0 = math.min(state.drag_start_x, state.drag_curr_x)
            local x1 = math.max(state.drag_start_x, state.drag_curr_x)
            local y0 = math.min(state.drag_start_y, state.drag_curr_y)
            local y1 = math.max(state.drag_start_y, state.drag_curr_y)
            for _, reg in ipairs(regiments) do
                if reg.is_player and reg.alive_count > 0 and regiment_in_marquee(reg, x0, y0, x1, y1) then
                    reg.hovered = true
                end
            end
        end
    end

    if state.dragging and engine.input.is_released("lmb") then
        state.dragging = false
        local dx = math.abs(state.drag_curr_x - state.drag_start_x)
        local dy = math.abs(state.drag_curr_y - state.drag_start_y)

        if dx >= state.drag_threshold or dy >= state.drag_threshold then
            local x0 = math.min(state.drag_start_x, state.drag_curr_x)
            local x1 = math.max(state.drag_start_x, state.drag_curr_x)
            local y0 = math.min(state.drag_start_y, state.drag_curr_y)
            local y1 = math.max(state.drag_start_y, state.drag_curr_y)

            if not shift_down then M.clear_selection(regiments) end
            local hits = 0
            for _, reg in ipairs(regiments) do
                if reg.is_player and reg.alive_count > 0 and regiment_in_marquee(reg, x0, y0, x1, y1) then
                    reg.selected = true
                    hits = hits + 1
                end
            end
            if hits > 0 then sfx.play_ui("ui_click", 0.50) end
        else
            local picked = state.hovered_reg
            if picked and picked.is_player then
                local is_double = (state.last_click_reg == picked) and ((now - state.last_click_time) <= 0.34)
                if is_double or ctrl_down then
                    M.select_same_type(regiments, picked.archetype, shift_down)
                    sfx.play_ui("ui_switch", 0.55)
                elseif shift_down then
                    picked.selected = not picked.selected
                    sfx.play_ui("ui_click", 0.45)
                else
                    M.clear_selection(regiments)
                    picked.selected = true
                    sfx.play_ui("ui_click", 0.48)
                end
                state.last_click_reg  = picked
                state.last_click_time = now
            elseif not shift_down then
                M.clear_selection(regiments)
            end
        end
    end

    if engine.input.is_pressed("select_all") then
        for _, reg in ipairs(regiments) do
            if reg.is_player and reg.alive_count > 0 then
                reg.selected = true
            end
        end
        sfx.play_ui("ui_switch", 0.50)
    end

    for g = 1, 6 do
        if engine.input.is_pressed("group_" .. g) then
            if ctrl_down then
                for _, reg in ipairs(regiments) do
                    if reg.is_player then
                        if reg.selected then
                            reg.control_group = g
                        elseif reg.control_group == g then
                            reg.control_group = nil
                        end
                    end
                end
                sfx.play_ui("ui_order", 0.55)
            else
                if not shift_down then M.clear_selection(regiments) end
                local sum_x, sum_z, cnt = 0.0, 0.0, 0
                for _, reg in ipairs(regiments) do
                    if reg.is_player and reg.alive_count > 0 and reg.control_group == g then
                        reg.selected = true
                        sum_x = sum_x + reg.x
                        sum_z = sum_z + reg.z
                        cnt = cnt + 1
                    end
                end
                if cnt > 0 then
                    sfx.play_ui("ui_click", 0.48)
                    if state.last_group_key == g and (now - (state.last_group_time or -10)) < 0.35 then
                        engine.camera.jump_to(sum_x / cnt, sum_z / cnt, false)
                    end
                    state.last_group_key  = g
                    state.last_group_time = now
                end
            end
        end
    end

    local sel = M.get_selected(regiments)
    if hud_blocked or state.dragging then
        ui_skin.set_cursor("pointer")
    elseif #sel > 0 and state.hovered_reg and not state.hovered_reg.is_player then
        local has_archer = false
        for _, r in ipairs(sel) do
            if r.archetype == "archer" then has_archer = true; break end
        end
        ui_skin.set_cursor(has_archer and "shoot" or "attack")
    elseif #sel > 0 and has_world and not state.hovered_reg then
        ui_skin.set_cursor("move")
    else
        ui_skin.set_cursor("pointer")
    end

    return sel
end

function M.draw_marquee(state)
    if not state.dragging then return end
    local dx = math.abs(state.drag_curr_x - state.drag_start_x)
    local dy = math.abs(state.drag_curr_y - state.drag_start_y)
    if dx < state.drag_threshold and dy < state.drag_threshold then return end

    local sc = engine.ui.scale()
    if sc <= 0.001 then sc = 1.0 end
    local rect = {
        x = state.drag_start_x / sc,
        y = state.drag_start_y / sc,
        w = (state.drag_curr_x - state.drag_start_x) / sc,
        h = (state.drag_curr_y - state.drag_start_y) / sc,
    }
    engine.ui.marquee(rect)
end

return M