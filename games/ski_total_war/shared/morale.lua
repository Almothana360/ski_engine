-- Production Morale, Routing, General Active Abilities (Rally & Inspire) & Battle Outcome
local regiment = require("shared.regiment")
local sfx      = require("shared.sfx")

local M = {}

function M.new()
    return {
        player_general_fallen = false,
        enemy_general_fallen  = false,
        outcome               = nil,   -- nil | "victory" | "defeat"
        outcome_reason        = "",
        event_text            = "",
        event_color           = { 248, 212, 92, 255 },
        event_time            = 0.0,
        pulse_rings           = {},
    }
end

local function post_event(st, text, color)
    st.event_text  = text
    st.event_color = color or { 248, 212, 92, 255 }
    st.event_time  = 2.6
end

local function begin_rout(st, reg)
    if reg.routing then return end
    reg.routing         = true
    reg.rout_count      = (reg.rout_count or 0) + 1
    reg.shattered       = (reg.rout_count >= 3) or (reg.alive_count <= math.max(2, math.floor(reg.max_count * 0.22)))
    reg.selected        = false
    reg.attack_target   = nil
    reg.engaged_with    = nil
    reg.charging        = false
    reg.charge_momentum = 0.0
    reg.stance_run      = true
    reg.morale_state    = reg.shattered and "SHATTERED" or "ROUTING"

    for _, s in ipairs(reg.soldiers) do
        if s.alive then
            s.in_melee = false
            if s.entity then
                engine.entity.set_tint(s.entity, { 215, 215, 215, 255 })
            end
        end
    end

    local home_z = reg.is_player and 72.0 or -72.0
    local flee_x = math.max(-60.0, math.min(60.0, reg.x + (math.random() - 0.5) * 14.0))
    local yaw    = reg.is_player and 0.0 or 180.0
    regiment.issue_move_order(reg, flee_x, home_z, yaw, reg.cols, true, false)

    if reg.is_player then
        post_event(st, reg.name .. (reg.shattered and " SHATTERED!" or " IS ROUTING!"), { 255, 118, 96, 255 })
    else
        post_event(st, "ENEMY " .. reg.name .. " BROKEN!", { 122, 242, 148, 255 })
    end
end

local function rally_regiment(st, reg)
    if not reg.routing or reg.shattered or reg.alive_count <= 0 then return false end
    reg.routing      = false
    reg.morale       = math.max(reg.morale, 42.0)
    reg.morale_state = "STEADY"
    regiment.halt(reg)

    local tint = reg.is_player
        and (reg.is_general and { 255, 240, 196, 255 } or { 215, 232, 255, 255 })
        or  (reg.is_general and { 255, 188, 176, 255 } or { 255, 208, 204, 255 })
    for _, s in ipairs(reg.soldiers) do
        if s.alive and s.entity then
            engine.entity.set_tint(s.entity, tint)
        end
    end
    post_event(st, reg.name .. " RALLIED!", { 248, 224, 108, 255 })
    return true
end

-- Triggers General active abilities ("rally" or "inspire") with real cooldowns & aura pulse
function M.trigger_ability(st, gen_reg, ability_id, regiments)
    if not st or not gen_reg or not gen_reg.is_general or gen_reg.alive_count <= 0 or gen_reg.routing then
        return false
    end
    if not gen_reg.abilities then return false end

    local ab = nil
    for _, item in ipairs(gen_reg.abilities) do
        if item.id == ability_id then ab = item; break end
    end
    if not ab or (ab.timer or 0.0) > 0.0 then return false end

    ab.timer = ab.cooldown
    local radius = (ability_id == "rally") and 28.0 or (gen_reg.aura_radius + 6.0)
    local r2 = radius * radius

    if ability_id == "rally" then
        local rallied_n = 0
        for _, r in ipairs(regiments) do
            if r.alive_count > 0 and r.faction == gen_reg.faction then
                local d2 = (r.x - gen_reg.x) ^ 2 + (r.z - gen_reg.z) ^ 2
                if d2 <= r2 then
                    r.morale = math.min(r.max_morale, r.morale + 38.0)
                    if r.routing and not r.shattered then
                        if rally_regiment(st, r) then rallied_n = rallied_n + 1 end
                    end
                end
            end
        end
        st.pulse_rings[#st.pulse_rings + 1] = {
            x = gen_reg.x, z = gen_reg.z, max_r = radius, age = 0.0, ttl = 1.1,
            r = 250, g = 216, b = 92,
        }
        sfx.play_horn(0.60)
        post_event(st,
            gen_reg.name .. ": RALLY THE LINE!" .. (rallied_n > 0 and (" (" .. rallied_n .. " rallied)") or ""),
            { 252, 224, 96, 255 }
        )
        return true
    elseif ability_id == "inspire" then
        for _, r in ipairs(regiments) do
            if r.alive_count > 0 and r.faction == gen_reg.faction and not r.routing then
                local d2 = (r.x - gen_reg.x) ^ 2 + (r.z - gen_reg.z) ^ 2
                if d2 <= r2 then
                    r.inspire_timer = 15.0
                    r.morale = math.min(r.max_morale, r.morale + 18.0)
                end
            end
        end
        st.pulse_rings[#st.pulse_rings + 1] = {
            x = gen_reg.x, z = gen_reg.z, max_r = radius, age = 0.0, ttl = 1.1,
            r = 122, g = 228, b = 255,
        }
        sfx.play_horn(0.55)
        post_event(st, gen_reg.name .. ": INSPIRE! (+25% ATTACK / +15% SPEED)", { 132, 232, 255, 255 })
        return true
    end
    return false
end

function M.update(st, regiments, dt)
    local dt_u = engine.time.unscaled_dt()
    if st.event_time > 0.0 then
        st.event_time = math.max(0.0, st.event_time - dt_u)
    end

    for i = #st.pulse_rings, 1, -1 do
        local p = st.pulse_rings[i]
        p.age = p.age + dt_u
        if p.age >= p.ttl then table.remove(st.pulse_rings, i) end
    end

    if dt <= 0.0 then return end

    -- 1. Locate living Generals & check for General death shock
    local p_gen, e_gen = nil, nil
    for _, r in ipairs(regiments) do
        if r.is_general then
            if r.is_player then
                if r.alive_count > 0 and not r.routing then
                    p_gen = r
                elseif r.alive_count == 0 and not st.player_general_fallen then
                    st.player_general_fallen = true
                    for _, ally in ipairs(regiments) do
                        if ally.is_player and ally.alive_count > 0 then
                            ally.morale = math.max(0.0, ally.morale - 28.0)
                        end
                    end
                    sfx.play_horn(0.65)
                    post_event(st, "OUR GENERAL HAS FALLEN! MORALE PLUNGING!", { 255, 86, 76, 255 })
                end
            else
                if r.alive_count > 0 and not r.routing then
                    e_gen = r
                elseif r.alive_count == 0 and not st.enemy_general_fallen then
                    st.enemy_general_fallen = true
                    for _, foe in ipairs(regiments) do
                        if (not foe.is_player) and foe.alive_count > 0 then
                            foe.morale = math.max(0.0, foe.morale - 28.0)
                        end
                    end
                    sfx.play_horn(0.65)
                    post_event(st, "ENEMY WARLORD SLAIN! THEIR LINE WAVERS!", { 252, 218, 86, 255 })
                end
            end
        end
    end

    -- 2. Update every regiment's morale, routing flight & natural recovery
    local p_fighting, e_fighting = 0, 0

    for _, reg in ipairs(regiments) do
        if reg.alive_count > 0 then
            local my_gen = reg.is_player and p_gen or e_gen
            local in_gen_aura = false
            if my_gen and my_gen ~= reg then
                local ar = my_gen.aura_radius or 18.0
                if ((reg.x - my_gen.x) ^ 2 + (reg.z - my_gen.z) ^ 2) <= (ar * ar) then
                    in_gen_aura = true
                end
            end

            local delta = 0.0
            local loss_ratio = 1.0 - (reg.alive_count / math.max(1, reg.max_count))
            if loss_ratio > 0.55 then
                delta = delta - (loss_ratio - 0.50) * 6.0
            end

            -- Chain-rout check: nearby routing allies sap morale
            for _, other in ipairs(regiments) do
                if other ~= reg and other.faction == reg.faction and other.routing and other.alive_count > 0 then
                    local d2 = (other.x - reg.x) ^ 2 + (other.z - reg.z) ^ 2
                    if d2 <= (16.0 * 16.0) then
                        delta = delta - 2.6
                    end
                end
            end

            -- General aura steadies the line; disengaged units slowly recover
            if in_gen_aura then
                delta = delta + 3.2
            end
            if not reg.engaged_with then
                delta = delta + (reg.routing and 2.4 or 2.8)
            end

            reg.morale = math.max(0.0, math.min(reg.max_morale, reg.morale + delta * dt))

            if reg.routing then
                -- Keep routing men sprinting toward home edge; flee off map past |z| > 64
                if (reg.is_player and reg.z >= 64.0) or ((not reg.is_player) and reg.z <= -64.0) then
                    reg.fled_off_map = true
                    reg.alive_count  = 0
                    reg.selected     = false
                    for _, s in ipairs(reg.soldiers) do
                        if s.alive then
                            s.alive = false
                            if s.entity then engine.entity.set_flags(s.entity, 0) end
                        end
                    end
                    if reg.banner_entity then engine.entity.set_flags(reg.banner_entity, 0) end
                else
                    -- Re-issue flee waypoint if order finished before map edge
                    if not reg.order.active then
                        local home_z = reg.is_player and 72.0 or -72.0
                        regiment.issue_move_order(reg, reg.x, home_z, reg.is_player and 0.0 or 180.0, reg.cols, true, false)
                    end
                    -- Natural rally if far from danger and not shattered
                    if (not reg.shattered) and reg.morale >= 44.0 then
                        rally_regiment(st, reg)
                    end
                end
            else
                if reg.morale <= 12.0 then
                    begin_rout(st, reg)
                elseif reg.morale <= 32.0 then
                    reg.morale_state = "WAVERING"
                elseif reg.morale <= 60.0 then
                    reg.morale_state = "SHAKEN"
                else
                    reg.morale_state = ((reg.inspire_timer or 0.0) > 0.0) and "INSPIRED" or "STEADY"
                end
            end

            if reg.alive_count > 0 and not reg.routing then
                if reg.is_player then p_fighting = p_fighting + 1
                else e_fighting = e_fighting + 1 end
            end
        end
    end

    -- 3. Victory / Defeat detection
    if not st.outcome then
        if e_fighting == 0 and p_fighting > 0 then
            st.outcome        = "victory"
            st.outcome_reason = "All enemy regiments have been routed or destroyed."
            sfx.play_horn(0.75)
        elseif p_fighting == 0 and e_fighting > 0 then
            st.outcome        = "defeat"
            st.outcome_reason = "Your army has broken from the field."
            sfx.play_horn(0.65)
        end
    end
end

function M.draw_overlays(st)
    for _, p in ipairs(st.pulse_rings) do
        local t = p.age / math.max(0.01, p.ttl)
        local r = 2.0 + t * p.max_r
        local a = math.floor((1.0 - t) * 225)
        engine.tactical.ring(p.x, p.z, r, {
            thickness = 0.42,
            color     = { p.r, p.g, p.b, a },
            segments  = 36,
            y_offset  = 0.16,
        })
    end
end

return M