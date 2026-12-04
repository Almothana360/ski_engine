-- Production PC RTS Mouse Selection & Control Group Controller
-- Supports: LMB click, marquee drag (live highlight), Shift toggle, Ctrl/double-click same-type, 1-6 groups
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

-- Finds the closest regiment under mouse world ray or screen banner
function M.pick_regiment_at_mouse(regiments, mx, my, wx, wz, has_world)
    local best = nil
    local best_score = 1e9

    -- 1. Check screen-space proximity to regiment banner / center first (generous & crisp)
    for _, reg in ipairs(regiments) do
        if reg.alive_count > 0 then
            local vis, sx, sy = engine.camera.world_to_screen(reg.x, reg.y + 1.4, reg.z)
            if vis then
                local d2 = (sx - mx) * (sx - mx) + (sy - my) * (sy - my)
                if d2 < 46.0 * 46.0 and d2 < best_score then
                    best_score = d2
                    best = reg
                end
            end
        end
    end
    if best then return best end

    -- 2. Fallback to ground footprint radius check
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

function M.update(state, regiments, hud_blocked)
    local mx, my = engine.input.mouse_pos()
    local wx, _, wz, has_world = engine.input.mouse_world()
    local shift_down = engine.input.is_down("shift")
    local ctrl_down  = engine.input.is_down("ctrl")
    local now        = engine.time.unscaled_elapsed()

    state.tactical_peek = engine.input.is_down("space")

    -- Clear transient hover flags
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

    -- Start LMB press / marquee
    if not hud_blocked and engine.input.is_pressed("lmb") then
        state.dragging     = true
        state.drag_start_x = mx
        state.drag_start_y = my
        state.drag_curr_x  = mx
        state.drag_curr_y  = my
    end

    -- Active marquee drag: live-highlight friendly regiments inside screen box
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
                if reg.is_player and reg.alive_count > 0 then
                    local vis, sx, sy = engine.camera.world_to_screen(reg.x, reg.y + 1.0, reg.z)
                    if vis and sx >= x0 and sx <= x1 and sy >= y0 and sy <= y1 then
                        reg.hovered = true
                    end
                end
            end
        end
    end

    -- Release LMB: finalize click or marquee box
    if state.dragging and engine.input.is_released("lmb") then
        state.dragging = false
        local dx = math.abs(state.drag_curr_x - state.drag_start_x)
        local dy = math.abs(state.drag_curr_y - state.drag_start_y)

        if dx >= state.drag_threshold or dy >= state.drag_threshold then
            -- Marquee selection
            local x0 = math.min(state.drag_start_x, state.drag_curr_x)
            local x1 = math.max(state.drag_start_x, state.drag_curr_x)
            local y0 = math.min(state.drag_start_y, state.drag_curr_y)
            local y1 = math.max(state.drag_start_y, state.drag_curr_y)

            if not shift_down then M.clear_selection(regiments) end
            local hits = 0
            for _, reg in ipairs(regiments) do
                if reg.is_player and reg.alive_count > 0 then
                    local vis, sx, sy = engine.camera.world_to_screen(reg.x, reg.y + 1.0, reg.z)
                    if vis and sx >= x0 and sx <= x1 and sy >= y0 and sy <= y1 then
                        reg.selected = true
                        hits = hits + 1
                    end
                end
            end
            if hits > 0 then sfx.play_ui("ui_click", 0.50) end
        else
            -- Single / Double / Ctrl / Shift Click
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

    -- Tab selects all friendly regiments
    if engine.input.is_pressed("select_all") then
        for _, reg in ipairs(regiments) do
            if reg.is_player and reg.alive_count > 0 then
                reg.selected = true
            end
        end
        sfx.play_ui("ui_switch", 0.50)
    end

    -- Number keys 1..6: Ctrl+N assigns control group; N recalls group (double-tap jumps camera)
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

    -- Contextual Sprite Cursor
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