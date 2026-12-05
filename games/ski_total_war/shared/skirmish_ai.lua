-- Tactical Skirmish AI Opponent
-- Coordinates infantry pinning, spear anti-cav defense, archer focus-fire,
-- cavalry Hammer & Anvil flank/rear charges, and General Rally/Inspire abilities.
local regiment = require("shared.regiment")
local morale   = require("shared.morale")

local M = {}

function M.new()
    return {
        think_cd = 0.65,
    }
end

local function dist_xz(ax, az, bx, bz)
    return math.sqrt((ax - bx) ^ 2 + (az - bz) ^ 2)
end

local function find_nearest_player(reg, players, filter_fn)
    local best, best_d = nil, 1e9
    for _, p in ipairs(players) do
        if p.alive_count > 0 and (not p.routing) and ((not filter_fn) or filter_fn(p)) then
            local d = dist_xz(reg.x, reg.z, p.x, p.z)
            if d < best_d then
                best_d = d
                best   = p
            end
        end
    end
    return best, best_d
end

function M.update(ai, regiments, morale_st, dt)
    if dt <= 0.0 then return end
    ai.think_cd = ai.think_cd - dt
    if ai.think_cd > 0.0 then return end
    ai.think_cd = 0.90

    local players, enemies = {}, {}
    for _, r in ipairs(regiments) do
        if r.alive_count > 0 and not r.routing then
            if r.is_player then players[#players + 1] = r
            else enemies[#enemies + 1] = r end
        end
    end
    if #players == 0 or #enemies == 0 then return end

    -- Compute enemy frontline center so General stays safely behind the shield wall
    local line_x, line_z, line_n = 0.0, 0.0, 0
    for _, e in ipairs(enemies) do
        if e.archetype == "swordsman" or e.archetype == "spearman" then
            line_x = line_x + e.x
            line_z = line_z + e.z
            line_n = line_n + 1
        end
    end
    if line_n > 0 then
        line_x = line_x / line_n
        line_z = line_z / line_n
    end

    for _, e in ipairs(enemies) do
        if not e.engaged_with then
            -- 1. SWORDSMEN: Advance and pin player frontline infantry
            if e.archetype == "swordsman" then
                local tgt = find_nearest_player(e, players, function(p)
                    return p.archetype == "swordsman" or p.archetype == "spearman"
                end) or find_nearest_player(e, players)
                if tgt then
                    regiment.issue_attack_order(e, tgt, false)
                end

            -- 2. SPEARMEN: Guard flanks against player cavalry; halt & brace when knights approach!
            elseif e.archetype == "spearman" then
                local cav, cav_d = find_nearest_player(e, players, function(p)
                    return p.archetype == "cavalry" or p.archetype == "general"
                end)
                if cav and cav_d < 30.0 then
                    local yaw = math.deg(math.atan(cav.x - e.x, cav.z - e.z))
                    if cav_d < 20.0 then
                        -- Stand fast and face incoming horses to trigger Braced Spear Wall!
                        regiment.issue_move_order(e, e.x, e.z, yaw, e.cols, false, false)
                    else
                        local mx = e.x + (cav.x - e.x) * 0.35
                        local mz = e.z + (cav.z - e.z) * 0.35
                        regiment.issue_move_order(e, mx, mz, yaw, e.cols, false, false)
                    end
                else
                    local tgt = find_nearest_player(e, players)
                    if tgt then regiment.issue_attack_order(e, tgt, false) end
                end

            -- 3. ARCHERS: Focus-fire player archers or nearest infantry at optimal range
            elseif e.archetype == "archer" then
                e.stance_fire     = true
                e.stance_skirmish = true
                local tgt, d = find_nearest_player(e, players, function(p) return p.archetype == "archer" end)
                if not tgt or d > 36.0 then
                    tgt, d = find_nearest_player(e, players)
                end
                if tgt then
                    if d <= (e.arch.range or 34.0) * 0.94 then
                        e.attack_target = tgt
                        local yaw = math.deg(math.atan(tgt.x - e.x, tgt.z - e.z))
                        if math.abs(regiment.wrap_angle_deg(yaw - e.yaw_deg)) > 20.0 then
                            regiment.issue_move_order(e, e.x, e.z, yaw, e.cols, false, true)
                        end
                    else
                        regiment.issue_attack_order(e, tgt, false)
                    end
                end

            -- 4. CAVALRY: Hammer & Anvil! Swing behind pinned player infantry, or raid archers
            elseif e.archetype == "cavalry" then
                local pinned_tgt = find_nearest_player(e, players, function(p)
                    return (p.engaged_with ~= nil) and (p.archetype ~= "spearman")
                end)
                if pinned_tgt then
                    -- Plot a wide rear staging point behind the pinned player unit before charging home
                    local rad = math.rad(pinned_tgt.yaw_deg)
                    local back_x = pinned_tgt.x - math.sin(rad) * 11.0
                    local back_z = pinned_tgt.z - math.cos(rad) * 11.0
                    local d_back = dist_xz(e.x, e.z, back_x, back_z)
                    local d_tgt  = dist_xz(e.x, e.z, pinned_tgt.x, pinned_tgt.z)
                    if d_back < 10.0 or d_tgt < 14.0 then
                        regiment.issue_attack_order(e, pinned_tgt, true)
                    else
                        local yaw = math.deg(math.atan(back_x - e.x, back_z - e.z))
                        regiment.issue_move_order(e, back_x, back_z, yaw, e.cols, true, false)
                    end
                else
                    local archers = find_nearest_player(e, players, function(p) return p.archetype == "archer" end)
                    local tgt = archers or find_nearest_player(e, players, function(p) return p.archetype ~= "spearman" end) or find_nearest_player(e, players)
                    if tgt then
                        regiment.issue_attack_order(e, tgt, true)
                    end
                end

            -- 5. ENEMY GENERAL: Maintain aura behind line; fire Rally/Inspire; counter-charge when needed
            elseif e.is_general then
                local any_wavering = false
                local any_clashing = false
                for _, ally in ipairs(enemies) do
                    if ally.morale < 45.0 then any_wavering = true end
                    if ally.engaged_with  then any_clashing = true end
                end
                if morale_st then
                    if any_wavering then morale.trigger_ability(morale_st, e, "rally", regiments) end
                    if any_clashing then morale.trigger_ability(morale_st, e, "inspire", regiments) end
                end

                if line_n > 0 then
                    local gx = line_x
                    local gz = line_z - 12.0
                    if dist_xz(e.x, e.z, gx, gz) > 6.0 then
                        regiment.issue_move_order(e, gx, gz, 0.0, e.cols, false, false)
                    end
                else
                    local tgt = find_nearest_player(e, players)
                    if tgt then regiment.issue_attack_order(e, tgt, true) end
                end
            end
        end
    end
end

return M