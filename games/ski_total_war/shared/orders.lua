-- Production PC RTS Order Controller (Phase 3C Combat-Ready)
-- Supports: RMB click march, RMB click enemy attack/focus-fire, RMB 2x-click run/charge,
-- RMB hold+drag width/facing ghosts, Alt-drag locked group move, and Deployment Phase instant snap.
local regiment = require("shared.regiment")
local sfx      = require("shared.sfx")

local M = {}

function M.new()
    return {
        rmb_dragging      = false,
        rmb_start_x       = 0.0,
        rmb_start_z       = 0.0,
        rmb_curr_x        = 0.0,
        rmb_curr_z        = 0.0,
        rmb_target_enemy  = nil,
        drag_min_world    = 1.8,

        alt_dragging      = false,
        alt_btn           = nil,
        alt_start_x       = 0.0,
        alt_start_z       = 0.0,
        alt_curr_x        = 0.0,
        alt_curr_z        = 0.0,

        last_rmb_time     = -10.0,
        last_rmb_x        = 0.0,
        last_rmb_z        = 0.0,

        ghosts            = {},
        order_status_text = "",
        order_status_time = 0.0,
    }
end

local function compute_group_centroid(selected)
    local sx, sz = 0.0, 0.0
    for _, r in ipairs(selected) do
        sx = sx + r.x
        sz = sz + r.z
    end
    local n = math.max(1, #selected)
    return sx / n, sz / n
end

local function build_line_drag_ghosts(selected, x0, z0, x1, z1)
    local dx, dz = x1 - x0, z1 - z0
    local total_len = math.sqrt(dx * dx + dz * dz)
    if total_len < 0.01 then return {} end

    local line_x, line_z = dx / total_len, dz / total_len
    local fx, fz = dz / total_len, -dx / total_len
    local yaw_deg = math.deg(math.atan(fx, fz))

    local gap = 3.0
    local n = #selected
    local usable_len = math.max(2.0, total_len - gap * math.max(0, n - 1))
    local per_reg_w  = usable_len / math.max(1, n)

    local ghosts = {}
    local cursor = 0.0
    for _, reg in ipairs(selected) do
        local arch = reg.arch
        local min_cols = math.min(reg.alive_count, (reg.archetype == "cavalry" or reg.archetype == "general") and 3 or 4)
        local max_cols = reg.alive_count
        local cols = math.floor(per_reg_w / arch.spacing_x) + 1
        cols = math.max(min_cols, math.min(max_cols, cols))
        local rows = math.ceil(reg.alive_count / cols)
        local actual_w = math.max(arch.spacing_x, (cols - 1) * arch.spacing_x)

        local seg_center = (n == 1) and (total_len * 0.5) or (cursor + per_reg_w * 0.5)
        cursor = cursor + per_reg_w + gap

        local front_x = x0 + line_x * seg_center
        local front_z = z0 + line_z * seg_center
        local back_shift = ((rows - 1) * 0.5) * arch.spacing_z
        local cx = front_x - fx * back_shift
        local cz = front_z - fz * back_shift

        local slots = regiment.compute_slots(
            cx, cz, yaw_deg, reg.alive_count, cols,
            arch.spacing_x, arch.spacing_z, arch.jitter
        )

        ghosts[#ghosts + 1] = {
            reg     = reg,
            cx      = cx,
            cz      = cz,
            yaw_deg = yaw_deg,
            cols    = cols,
            rows    = rows,
            width   = actual_w,
            slots   = slots,
        }
    end
    return ghosts
end

local function build_locked_group_ghosts(selected, dx, dz)
    local ghosts = {}
    for _, reg in ipairs(selected) do
        local cx = reg.x + dx
        local cz = reg.z + dz
        local arch = reg.arch
        local slots = regiment.compute_slots(
            cx, cz, reg.yaw_deg, reg.alive_count, reg.cols,
            arch.spacing_x, arch.spacing_z, arch.jitter
        )
        ghosts[#ghosts + 1] = {
            reg     = reg,
            cx      = cx,
            cz      = cz,
            yaw_deg = reg.yaw_deg,
            cols    = reg.cols,
            rows    = reg.rows,
            slots   = slots,
        }
    end
    return ghosts
end

local function apply_unit_placement(reg, cx, cz, yaw_deg, cols, run, deploy_opts)
    if deploy_opts and deploy_opts.active then
        regiment.deploy_instant(reg, cx, cz, yaw_deg, cols, deploy_opts.bounds)
    else
        regiment.issue_move_order(reg, cx, cz, yaw_deg, cols, run)
    end
end

function M.issue_quick_move(state, selected, tx, tz, force_run, deploy_opts)
    if #selected == 0 then return end

    local gcx, gcz = compute_group_centroid(selected)
    local dx, dz = tx - gcx, tz - gcz
    local dist = math.sqrt(dx * dx + dz * dz)
    local yaw_deg = (deploy_opts and deploy_opts.active)
        and selected[1].yaw_deg
        or  ((dist > 0.5) and math.deg(math.atan(dx, dz)) or selected[1].yaw_deg)

    local yaw_rad = math.rad(yaw_deg)
    local rx, rz  = math.cos(yaw_rad), -math.sin(yaw_rad)

    local gap = 3.0
    local total_w = 0.0
    local widths = {}
    for i, reg in ipairs(selected) do
        local w = math.max(2.4, (reg.cols - 1) * reg.arch.spacing_x + 1.6)
        widths[i] = w
        total_w = total_w + w + ((i > 1) and gap or 0.0)
    end

    local offset = -total_w * 0.5
    for i, reg in ipairs(selected) do
        local w = widths[i]
        local slot_off = offset + w * 0.5
        offset = offset + w + gap
        local cx = tx + rx * slot_off
        local cz = tz + rz * slot_off
        local use_run = (force_run ~= nil) and force_run or reg.stance_run
        apply_unit_placement(reg, cx, cz, yaw_deg, reg.cols, use_run, deploy_opts)
    end

    if deploy_opts and deploy_opts.active then
        sfx.play_ui("ui_click", 0.50)
        state.order_status_text = "DEPLOYED FORMATION"
    elseif force_run then
        sfx.play_horn(0.36)
        sfx.play_ui("ui_order", 0.55)
        state.order_status_text = "CHARGE / DOUBLE-TIME"
    else
        sfx.play_ui("ui_order", 0.50)
        state.order_status_text = "MARCH ORDER"
    end
    state.order_status_time = 1.6
end

function M.issue_attack_order(state, selected, enemy_reg, charge)
    if #selected == 0 or not enemy_reg or enemy_reg.alive_count <= 0 then return end
    local all_archers = true
    for _, reg in ipairs(selected) do
        if reg.archetype ~= "archer" then all_archers = false end
        regiment.issue_attack_order(reg, enemy_reg, charge)
    end

    if all_archers then
        sfx.play_ui("ui_order", 0.55)
        state.order_status_text = "FOCUS VOLLEY: " .. enemy_reg.name
    elseif charge then
        sfx.play_horn(0.42)
        sfx.play_ui("ui_order", 0.55)
        state.order_status_text = "CHARGE: " .. enemy_reg.name
    else
        sfx.play_ui("ui_order", 0.55)
        state.order_status_text = "ATTACK: " .. enemy_reg.name
    end
    state.order_status_time = 1.8
end

function M.apply_stance_toggle(state, selected, kind)
    if #selected == 0 then return end
    if kind == "run" then
        local any_walk = false
        for _, r in ipairs(selected) do
            if not r.stance_run then any_walk = true; break end
        end
        for _, r in ipairs(selected) do regiment.set_run_stance(r, any_walk) end
        state.order_status_text = any_walk and "STANCE: RUN" or "STANCE: WALK"
    elseif kind == "guard" then
        local any_off = false
        for _, r in ipairs(selected) do
            if not r.stance_guard then any_off = true; break end
        end
        for _, r in ipairs(selected) do r.stance_guard = any_off end
        state.order_status_text = any_off and "GUARD MODE: ON" or "GUARD MODE: OFF"
    elseif kind == "skirmish" then
        local any_off = false
        for _, r in ipairs(selected) do
            if r.archetype == "archer" and not r.stance_skirmish then any_off = true; break end
        end
        for _, r in ipairs(selected) do
            if r.archetype == "archer" then r.stance_skirmish = any_off end
        end
        state.order_status_text = any_off and "SKIRMISH: ON" or "SKIRMISH: OFF"
    elseif kind == "fire" then
        local any_off = false
        for _, r in ipairs(selected) do
            if r.archetype == "archer" and not r.stance_fire then any_off = true; break end
        end
        for _, r in ipairs(selected) do
            if r.archetype == "archer" then r.stance_fire = any_off end
        end
        state.order_status_text = any_off and "FIRE AT WILL: ON" or "FIRE AT WILL: HOLD"
    elseif kind == "halt" then
        for _, r in ipairs(selected) do regiment.halt(r) end
        state.order_status_text = "HALT!"
    end
    state.order_status_time = 1.4
    sfx.play_ui("ui_switch", 0.50)
end

function M.update(state, selected, hud_blocked, deploy_opts, hovered_reg)
    local dt_u = engine.time.unscaled_dt()
    if state.order_status_time > 0.0 then
        state.order_status_time = math.max(0.0, state.order_status_time - dt_u)
    end

    state.ghosts = {}
    if #selected == 0 then
        state.rmb_dragging = false
        state.alt_dragging = false
        return
    end

    if engine.input.is_pressed("toggle_run")      then M.apply_stance_toggle(state, selected, "run") end
    if engine.input.is_pressed("toggle_guard")    then M.apply_stance_toggle(state, selected, "guard") end
    if engine.input.is_pressed("toggle_skirmish") then M.apply_stance_toggle(state, selected, "skirmish") end
    if engine.input.is_pressed("toggle_fire")     then M.apply_stance_toggle(state, selected, "fire") end
    if engine.input.is_pressed("halt")            then M.apply_stance_toggle(state, selected, "halt") end

    local wx, _, wz, has_world = engine.input.mouse_world()
    local alt_down  = engine.input.is_down("alt")
    local deploying = deploy_opts and deploy_opts.active
    local now       = engine.time.unscaled_elapsed()

    -- 1. Alt-Drag Locked Group Move
    if not hud_blocked and has_world and alt_down and not state.rmb_dragging and not state.alt_dragging then
        if engine.input.is_pressed("lmb") then
            state.alt_dragging = true; state.alt_btn = "lmb"
            state.alt_start_x, state.alt_start_z = wx, wz
            state.alt_curr_x,  state.alt_curr_z  = wx, wz
        elseif engine.input.is_pressed("rmb") then
            state.alt_dragging = true; state.alt_btn = "rmb"
            state.alt_start_x, state.alt_start_z = wx, wz
            state.alt_curr_x,  state.alt_curr_z  = wx, wz
        end
    end

    if state.alt_dragging then
        if has_world then state.alt_curr_x, state.alt_curr_z = wx, wz end
        local dx = state.alt_curr_x - state.alt_start_x
        local dz = state.alt_curr_z - state.alt_start_z
        state.ghosts = build_locked_group_ghosts(selected, dx, dz)

        if engine.input.is_released(state.alt_btn) then
            state.alt_dragging = false
            for _, g in ipairs(state.ghosts) do
                apply_unit_placement(g.reg, g.cx, g.cz, g.yaw_deg, g.cols, g.reg.stance_run, deploy_opts)
            end
            sfx.play_ui("ui_order", 0.55)
            state.order_status_text = deploying and "LOCKED DEPLOY" or "LOCKED FORMATION ADVANCE"
            state.order_status_time = 1.6
            state.ghosts = {}
        end
        return
    end

    -- 2. Standard RMB Click (Enemy Attack OR Ground March) / Double-Click / Hold+Drag Formation
    if not hud_blocked and has_world and engine.input.is_pressed("rmb") then
        state.rmb_dragging = true
        state.rmb_start_x, state.rmb_start_z = wx, wz
        state.rmb_curr_x,  state.rmb_curr_z  = wx, wz
        state.rmb_target_enemy = (not deploying and hovered_reg and not hovered_reg.is_player) and hovered_reg or nil
    end

    if state.rmb_dragging then
        if has_world then state.rmb_curr_x, state.rmb_curr_z = wx, wz end
        local dx = state.rmb_curr_x - state.rmb_start_x
        local dz = state.rmb_curr_z - state.rmb_start_z
        local drag_dist = math.sqrt(dx * dx + dz * dz)

        if drag_dist >= state.drag_min_world then
            state.ghosts = build_line_drag_ghosts(
                selected,
                state.rmb_start_x, state.rmb_start_z,
                state.rmb_curr_x,  state.rmb_curr_z
            )
        end

        if engine.input.is_released("rmb") then
            state.rmb_dragging = false
            local tgt_enemy = state.rmb_target_enemy
            state.rmb_target_enemy = nil

            if drag_dist >= state.drag_min_world and #state.ghosts > 0 then
                local force_run = engine.input.is_down("shift")
                for _, g in ipairs(state.ghosts) do
                    local use_run = force_run or g.reg.stance_run
                    apply_unit_placement(g.reg, g.cx, g.cz, g.yaw_deg, g.cols, use_run, deploy_opts)
                end
                sfx.play_ui("ui_order", 0.55)
                if force_run and not deploying then sfx.play_horn(0.32) end
                state.order_status_text = string.format("REFORM LINE (%d cols)", state.ghosts[1].cols)
                state.order_status_time = 1.6
            else
                local dprev = math.sqrt(
                    (state.rmb_curr_x - state.last_rmb_x) ^ 2 +
                    (state.rmb_curr_z - state.last_rmb_z) ^ 2
                )
                local is_double = ((now - state.last_rmb_time) <= 0.36) and (dprev < 5.0)
                if tgt_enemy and tgt_enemy.alive_count > 0 and not deploying then
                    M.issue_attack_order(state, selected, tgt_enemy, is_double and true or nil)
                else
                    M.issue_quick_move(state, selected, state.rmb_curr_x, state.rmb_curr_z, is_double and true or nil, deploy_opts)
                end
                state.last_rmb_time = now
                state.last_rmb_x    = state.rmb_curr_x
                state.last_rmb_z    = state.rmb_curr_z
            end
            state.ghosts = {}
        end
    end
end

function M.draw_ghost_overlays(state)
    if not state.ghosts or #state.ghosts == 0 then return end

    local shift_run = engine.input.is_down("shift")
    local pip_col = state.alt_dragging
        and { 118, 212, 255, 225 }
        or  (shift_run and { 250, 178, 72, 230 } or { 244, 212, 102, 230 })
    local rim_col = { 255, 252, 232, 235 }

    if state.rmb_dragging then
        engine.tactical.line(state.rmb_start_x, state.rmb_start_z, state.rmb_curr_x, state.rmb_curr_z, {
            width       = 0.22,
            color       = { 248, 216, 108, 175 },
            dashed      = true,
            dash_length = 1.0,
        })
    end

    for _, g in ipairs(state.ghosts) do
        local pip_r = (g.reg.archetype == "cavalry" or g.reg.archetype == "general") and 0.48 or 0.30
        for _, sl in ipairs(g.slots) do
            engine.tactical.dot(sl.x, sl.z, pip_r, {
                color        = pip_col,
                border_color = rim_col,
                segments     = 10,
            })
        end

        local rad = math.rad(g.yaw_deg)
        local fx, fz = math.sin(rad), math.cos(rad)
        local half_d = (g.rows * g.reg.arch.spacing_z) * 0.5 + 0.5
        engine.tactical.arrow(
            g.cx + fx * half_d,         g.cz + fz * half_d,
            g.cx + fx * (half_d + 2.6), g.cz + fz * (half_d + 2.6),
            { width = 0.28, head_width = 1.0, head_length = 1.2, color = pip_col }
        )

        if g.reg.archetype == "archer" then
            engine.tactical.arc(
                g.cx, g.cz,
                g.reg.arch.min_range or 4.5,
                g.reg.arch.range or 34.0,
                g.yaw_deg,
                g.reg.arch.arc_sweep_deg or 74.0,
                {
                    thickness  = 0.14,
                    color      = { 248, 214, 96, 165 },
                    fill_color = { 248, 214, 96, 28 },
                }
            )
        end
    end
end

return M