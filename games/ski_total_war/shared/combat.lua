-- Production Melee Combat Engine
-- Features: Front-rank pairing, rear-rank gap filling, flank/rear shock bonuses,
-- spear wall bracing vs. cavalry charge counter, arcade hit-flash & throttled 3D clash SFX.
local regiment = require("shared.regiment")
local sfx      = require("shared.sfx")

local M = {}

function M.new()
    return {
        clash_sfx_cd = 0.0,
        banner_text  = "",
        banner_color = { 248, 212, 92, 255 },
        banner_time  = 0.0,
    }
end

local function post_banner(state, text, color)
    state.banner_text  = text
    state.banner_color = color or { 248, 212, 92, 255 }
    state.banner_time  = 2.2
end

local function is_cavalry(reg)
    return reg.archetype == "cavalry" or reg.archetype == "general"
end

-- Returns "rear", "flank", or "front" based on attacker position relative to defender facing
local function classify_impact_angle(attacker, defender)
    local dx = attacker.x - defender.x
    local dz = attacker.z - defender.z
    local len = math.sqrt(dx * dx + dz * dz)
    if len < 0.01 then return "front" end
    local rad = math.rad(defender.yaw_deg)
    local fx, fz = math.sin(rad), math.cos(rad)
    local dot = (dx / len) * fx + (dz / len) * fz
    if dot < -0.28 then return "rear" end
    if dot <  0.38 then return "flank" end
    return "front"
end

local function collect_living(reg)
    local out = {}
    for _, s in ipairs(reg.soldiers) do
        if s.alive then out[#out + 1] = s end
    end
    return out
end

-- Resolves dramatic initial charge impact (cavalry shock OR braced spear wall impale)
local function resolve_charge_impact(state, attacker, defender)
    local angle = classify_impact_angle(attacker, defender)
    local atk_cav = is_cavalry(attacker)
    local def_braced_spears = (defender.archetype == "spearman" and defender.braced)

    -- 1. BRACED SPEAR WALL COUNTER VS FRONTAL CAVALRY CHARGE!
    if atk_cav and def_braced_spears and angle == "front" then
        attacker.charge_timer = 0.0
        local anti_mult = defender.arch.anti_cav_mult or 2.2
        local atk_living = collect_living(attacker)
        local impaled = 0
        for i = 1, math.min(4, #atk_living) do
            local dmg = (defender.arch.attack * anti_mult) + math.random(8, 20)
            if regiment.damage_soldier(attacker, atk_living[i], dmg, defender, { 0.55, 0.90, 1.0 }) then
                impaled = impaled + 1
            end
        end
        attacker.morale = math.max(0.0, attacker.morale - 18.0)
        sfx.play_pool_3d("shield_thud", defender.x, defender.y, defender.z, 0.78)
        sfx.play_pool_3d("sword_heavy", defender.x, defender.y, defender.z, 0.72)
        engine.camera.add_shake(0.28)
        engine.particles.spawn_smoke(defender.x, defender.y + 0.4, defender.z, 1.15, { 196, 186, 162, 170 })
        post_banner(state, "SPEAR WALL BRACED! CAVALRY SHOCK BROKEN", { 128, 224, 250, 255 })
        return
    end

    -- 2. RUNNING CHARGE / FLANK / REAR SHOCK IMPACT!
    local bonus = attacker.arch.charge_bonus or (attacker.stance_run and 10 or 0)
    if bonus <= 0 and angle == "front" then return end

    local mult = (angle == "rear") and 1.85 or ((angle == "flank") and 1.45 or 1.0)
    attacker.charge_timer = atk_cav and 3.4 or 2.0

    local def_living = collect_living(defender)
    local hits = math.min(atk_cav and 5 or 3, #def_living)
    for i = 1, hits do
        local s = def_living[i]
        local dmg = (bonus * 0.75 + attacker.arch.attack * 0.55) * mult + math.random(2, 10)
        regiment.damage_soldier(defender, s, dmg, attacker, { 1.0, 0.78, 0.40 })
    end

    defender.morale = math.max(0.0, defender.morale - ((angle == "rear") and 22.0 or ((angle == "flank") and 14.0 or 8.0)))
    sfx.play_pool_3d("sword_heavy", defender.x, defender.y, defender.z, 0.72)
    sfx.play_pool_3d("shield_thud", defender.x, defender.y, defender.z, 0.65)
    engine.particles.spawn_smoke(defender.x, defender.y + 0.3, defender.z, 1.05, { 198, 186, 158, 165 })
    if atk_cav then engine.camera.add_shake(0.24) end

    if angle == "rear" then
        post_banner(state, "REAR CHARGE! MASSIVE MORALE SHOCK", { 255, 132, 92, 255 })
    elseif angle == "flank" then
        post_banner(state, "FLANK SHOCK! ENEMY LINE SHAKEN", { 255, 198, 86, 255 })
    elseif atk_cav then
        post_banner(state, "CAVALRY CHARGE IMPACT!", { 248, 214, 92, 255 })
    end
end

-- Drives front-rank melee pairing & rear-rank gap filling for an engaged regiment
local function step_melee_soldiers(state, reg, enemy, dt)
    local my_living = collect_living(reg)
    local en_living = collect_living(enemy)
    if #my_living == 0 or #en_living == 0 then return end

    local has_terrain = engine.terrain.is_loaded()
    local arch        = reg.arch
    local reach       = (arch.range or 1.9) + 0.55
    local reach2      = reach * reach
    local step_speed  = arch.walk_speed * 1.15
    local turn_rate   = arch.turn_rate_deg or 220.0
    local sep_d       = (arch.sep_radius or 0.72) * 1.85
    local sep_d2      = sep_d * sep_d

    local impact_angle = classify_impact_angle(reg, enemy)
    local angle_mult   = (impact_angle == "rear") and 1.45 or ((impact_angle == "flank") and 1.25 or 1.0)
    local charge_add   = (reg.charge_timer > 0.0) and ((arch.charge_bonus or 8) * 0.55) or 0.0
    local anti_cav     = (reg.archetype == "spearman" and is_cavalry(enemy)) and (arch.anti_cav_mult or 2.0) or 1.0

    local ln = #my_living
    for i = 1, ln do
        local s = my_living[i]
        s.in_melee = true

        -- Find closest living enemy soldier (front-rank pairing; rear ranks flow into open gaps)
        local nearest = nil
        local best_d2 = 1e9
        for _, es in ipairs(en_living) do
            if es.alive then
                local d2 = (es.x - s.x) ^ 2 + (es.z - s.z) ^ 2
                if d2 < best_d2 then
                    best_d2 = d2
                    nearest = es
                end
            end
        end

        if nearest then
            local dx = nearest.x - s.x
            local dz = nearest.z - s.z
            local dist = math.sqrt(best_d2)
            local face_yaw = math.deg(math.atan(dx, dz))
            s.yaw_deg = regiment.step_angle_deg(s.yaw_deg, face_yaw, turn_rate * dt)

            if best_d2 <= reach2 then
                -- Front-rank clash: face opponent and swing on cooldown
                s.moving = false
                if s.entity then
                    engine.entity.set_rotation(s.entity, 0.0, s.yaw_deg, 0.0)
                end

                s.attack_cd = s.attack_cd - dt
                if s.attack_cd <= 0.0 then
                    s.attack_cd = 0.85 + math.random() * 0.50
                    s.anim_lock = 0.65
                    regiment.set_soldier_anim(reg, s, "attack", true)

                    -- Compute melee damage vs enemy defense
                    local raw_atk = (arch.attack + charge_add) * anti_cav * angle_mult
                    local mit     = math.max(0.35, 1.0 - (enemy.arch.defense * 0.018))
                    local dmg     = raw_atk * mit * (0.80 + math.random() * 0.40)
                    regiment.damage_soldier(enemy, nearest, dmg, reg)

                    if state.clash_sfx_cd <= 0.0 then
                        state.clash_sfx_cd = 0.14 + math.random() * 0.10
                        local roll = math.random()
                        if roll < 0.50 then
                            sfx.play_pool_3d("sword_clash", s.x, s.y, s.z, 0.42)
                        elseif roll < 0.78 then
                            sfx.play_pool_3d("shield_thud", s.x, s.y, s.z, 0.40)
                        else
                            sfx.play_pool_3d("melee_hit", s.x, s.y, s.z, 0.40)
                        end
                    end
                elseif s.anim_lock <= 0.0 then
                    regiment.set_soldier_anim(reg, s, "block")
                end
            else
                -- Rear-rank gap filling: step smoothly toward opponent while respecting personal space
                local vx = (dx / math.max(0.01, dist)) * step_speed
                local vz = (dz / math.max(0.01, dist)) * step_speed

                for j = 1, ln do
                    if j ~= i then
                        local o = my_living[j]
                        local ox = s.x - o.x
                        local oz = s.z - o.z
                        local od2 = ox * ox + oz * oz
                        if od2 > 0.0001 and od2 < sep_d2 then
                            local od = math.sqrt(od2)
                            local push = ((sep_d - od) / sep_d) * step_speed * 1.05
                            vx = vx + (ox / od) * push
                            vz = vz + (oz / od) * push
                        end
                    end
                end

                local spd = math.sqrt(vx * vx + vz * vz)
                if spd > step_speed then
                    vx = (vx / spd) * step_speed
                    vz = (vz / spd) * step_speed
                end
                s.x = s.x + vx * dt
                s.z = s.z + vz * dt
                s.y = has_terrain and engine.terrain.get_height(s.x, s.z) or 0.0
                s.moving = true

                if s.entity then
                    engine.entity.set_position(s.entity, s.x, s.y, s.z)
                    engine.entity.set_rotation(s.entity, 0.0, s.yaw_deg, 0.0)
                end
                if s.anim_lock <= 0.0 then
                    regiment.set_soldier_anim(reg, s, "walk")
                end
            end
        end
    end
end

function M.update(state, regiments, dt)
    if state.banner_time > 0.0 then
        state.banner_time = math.max(0.0, state.banner_time - engine.time.unscaled_dt())
    end
    if dt <= 0.0 then return end
    if state.clash_sfx_cd > 0.0 then
        state.clash_sfx_cd = state.clash_sfx_cd - dt
    end

    -- Clear stale target references & reset per-tick melee flags before evaluation
    for _, reg in ipairs(regiments) do
        if reg.attack_target and reg.attack_target.alive_count <= 0 then
            reg.attack_target = nil
        end
        if reg.engaged_with and reg.engaged_with.alive_count <= 0 then
            reg.engaged_with = nil
            for _, s in ipairs(reg.soldiers) do s.in_melee = false end
        end
    end

    for _, reg in ipairs(regiments) do
        if reg.alive_count > 0 then
            -- 1. Check proximity engagement against nearest enemy regiment
            local best_enemy = nil
            local best_dist  = 1e9
            for _, other in ipairs(regiments) do
                if other.alive_count > 0 and other.faction ~= reg.faction then
                    local d = math.sqrt((other.x - reg.x) ^ 2 + (other.z - reg.z) ^ 2)
                    local engage_r = (reg.half_d + other.half_d) * 0.92 + 2.2
                    if d <= engage_r and d < best_dist then
                        best_dist  = d
                        best_enemy = other
                    end
                end
            end

            if best_enemy then
                -- Trigger charge/brace shock once when freshly locking into combat
                if reg.engaged_with ~= best_enemy then
                    if reg.stance_run or reg.moving_count > 0 then
                        resolve_charge_impact(state, reg, best_enemy)
                    end
                    reg.engaged_with = best_enemy
                    if not best_enemy.engaged_with then
                        best_enemy.engaged_with = reg
                    end
                end
                step_melee_soldiers(state, reg, best_enemy, dt)
            else
                -- Disengaged from melee
                if reg.engaged_with then
                    reg.engaged_with = nil
                    for _, s in ipairs(reg.soldiers) do
                        s.in_melee = false
                    end
                end

                -- 2. Melee pursuit toward attack_target (if ordered to attack & not guard-locked)
                if reg.attack_target and reg.attack_target.alive_count > 0 and reg.archetype ~= "archer" then
                    reg.pursuit_timer = (reg.pursuit_timer or 0.0) - dt
                    if reg.pursuit_timer <= 0.0 then
                        reg.pursuit_timer = 0.35
                        local tgt = reg.attack_target
                        local dx, dz = tgt.x - reg.x, tgt.z - reg.z
                        local dist = math.sqrt(dx * dx + dz * dz)
                        if reg.stance_guard and dist > 16.0 then
                            reg.attack_target = nil
                        else
                            local yaw = math.deg(math.atan(dx, dz))
                            -- Auto-accelerate into charge inside 24m!
                            local charge_run = reg.stance_run or (dist <= 24.0)
                            regiment.issue_move_order(reg, tgt.x, tgt.z, yaw, reg.cols, charge_run, true)
                        end
                    end
                end
            end
        end
    end
end

return M