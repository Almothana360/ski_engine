-- Production Melee & Charge Physics Engine (Hammer & Anvil Flank/Rear Multipliers, Solid Contact & Inspire)
local regiment = require("shared.regiment")
local sfx      = require("shared.sfx")

local M = {}

function M.new()
    return {
        clash_sfx_cd  = 0.0,
        impact_sfx_cd = 0.0,
        banner_text   = "",
        banner_color  = { 248, 212, 92, 255 },
        banner_time   = 0.0,
    }
end

local function post_banner(state, text, color)
    state.banner_text  = text
    state.banner_color = color or { 248, 212, 92, 255 }
    state.banner_time  = 2.5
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

-- Hammer & Anvil multiplier table:
-- Rear (largest) > Flank (next) > Front (baseline), amplified further when defender is pinned in another combat!
local function compute_tactical_multipliers(attacker, defender)
    local angle = classify_impact_angle(attacker, defender)
    local pinned = (defender.engaged_with ~= nil and defender.engaged_with ~= attacker and defender.engaged_with.alive_count > 0)
    local routing_bonus = defender.routing and 1.35 or 1.0

    local dmg_mult, kb_mult, morale_mult = 1.0, 1.0, 1.0
    if angle == "rear" then
        dmg_mult    = pinned and 2.90 or 2.15
        kb_mult     = pinned and 1.65 or 1.40
        morale_mult = pinned and 3.90 or 2.55
    elseif angle == "flank" then
        dmg_mult    = pinned and 2.10 or 1.55
        kb_mult     = pinned and 1.45 or 1.25
        morale_mult = pinned and 2.75 or 1.75
    else
        dmg_mult    = 1.00
        kb_mult     = 1.00
        morale_mult = 1.00
    end

    return angle, pinned, dmg_mult * routing_bonus, kb_mult, morale_mult
end

local function collect_living(reg)
    local out = {}
    for _, s in ipairs(reg.soldiers) do
        if s.alive then out[#out + 1] = s end
    end
    return out
end

local function begin_charge(reg, target_reg)
    if reg.charging or reg.routing then return end
    local dx = target_reg.x - reg.x
    local dz = target_reg.z - reg.z
    local len = math.max(0.01, math.sqrt(dx * dx + dz * dz))

    reg.charging        = true
    reg.stance_run      = true
    reg.charge_dir_x    = dx / len
    reg.charge_dir_z    = dz / len
    reg.charge_momentum = math.max(reg.charge_momentum or 0.0, 0.25)

    local hits_per_man = reg.arch.trample_hits or 1
    for _, s in ipairs(reg.soldiers) do
        if s.alive then
            s.trample_hits = hits_per_man
            s.step_delay   = 0.0
        end
    end

    if is_cavalry(reg) then
        sfx.play_horn(0.34)
        sfx.play_pool_3d("gallop", reg.x, reg.y, reg.z, 0.65)
    else
        sfx.play_pool_3d("blade_draw", reg.x, reg.y, reg.z, 0.50)
    end
end

-- Resolves per-soldier physical mass & Hammer-and-Anvil charge impacts
local function resolve_kinetic_collisions(state, attacker, defender, atk_living, def_living)
    local mom = attacker.charge_momentum or 0.0
    if mom < 0.20 then return end

    local atk_cav = is_cavalry(attacker)
    local def_cav = is_cavalry(defender)
    local angle, pinned, dmg_mult, kb_mult, morale_mult = compute_tactical_multipliers(attacker, defender)
    local def_braced_spears = (defender.archetype == "spearman")
                          and (defender.braced or defender.moving_count <= 2)
                          and (angle == "front")
                          and (not pinned)
                          and (not defender.routing)
    local def_charging      = defender.charging or ((defender.charge_timer or 0.0) > 0.0)
    local inspire_mult      = ((attacker.inspire_timer or 0.0) > 0.0) and 1.25 or 1.0

    local atk_mass   = attacker.arch.mass or 1.2
    local def_mass   = def_braced_spears and (defender.arch.braced_mass or 4.8) or (defender.arch.mass or 1.2)
    local mass_ratio = atk_mass / math.max(0.4, def_mass)

    local atk_br = attacker.arch.body_radius or 0.54
    local def_br = defender.arch.body_radius or 0.54
    local col_r  = atk_br + def_br + (atk_cav and 0.44 or 0.28)
    local col_r2 = col_r * col_r

    local dir_x = attacker.charge_dir_x or math.sin(math.rad(attacker.yaw_deg))
    local dir_z = attacker.charge_dir_z or math.cos(math.rad(attacker.yaw_deg))

    local any_impale    = false
    local any_cav_clash = false
    local any_slam      = false

    for _, s in ipairs(atk_living) do
        if s.alive and (s.trample_hits or 0) > 0 and (s.knocked_t or 0.0) <= 0.0 then
            for _, es in ipairs(def_living) do
                if es.alive and (es.slam_cd or 0.0) <= 0.0 then
                    local dx = es.x - s.x
                    local dz = es.z - s.z
                    local d2 = dx * dx + dz * dz
                    if d2 <= col_r2 then
                        es.slam_cd = 0.50

                        -- CASE 1: CAVALRY FRONTALLY INTO UNPINNED BRACED SPEARS -> IMPALED & RECOILED
                        if atk_cav and def_braced_spears then
                            s.trample_hits = 0
                            any_impale     = true

                            regiment.apply_impulse(attacker, s, -dir_x * 3.8, 0.85, -dir_z * 3.8, 0.52)

                            local anti_mult  = defender.arch.anti_cav_mult or 2.6
                            local impale_dmg = (defender.arch.attack * anti_mult) * (0.95 + mom * 1.25) + math.random(14, 28)
                            regiment.damage_soldier(attacker, s, impale_dmg, defender, { 0.45, 0.92, 1.0 })

                            es.anim_lock = 0.60
                            regiment.set_soldier_anim(defender, es, "attack", true)

                            attacker.morale          = math.max(0.0, attacker.morale - 6.5)
                            attacker.charge_momentum = math.max(0.0, attacker.charge_momentum - 0.28)
                            break

                        -- CASE 2: CAVALRY VS CAVALRY -> HEAVY GROUNDED CLASH, REAR/FLANK STILL DEVASTATING
                        elseif atk_cav and def_cav then
                            s.trample_hits = 0
                            any_cav_clash  = true

                            local shove_base = (angle == "rear") and 3.6 or ((angle == "flank") and 2.7 or 1.55)
                            local def_shove  = math.min(4.8, shove_base * mass_ratio * kb_mult * (0.65 + mom * 0.45))
                            local atk_recoil = (angle == "front")
                                and ((def_charging and 2.25 or 1.75) / math.max(0.65, mass_ratio))
                                or  0.75

                            regiment.apply_impulse(defender, es, dir_x * def_shove, 0.0, dir_z * def_shove, (angle == "front") and 0.24 or 0.42)
                            regiment.apply_impulse(attacker, s, -dir_x * atk_recoil, 0.0, -dir_z * atk_recoil, 0.22)

                            local raw_dmg = (attacker.arch.attack * 0.65 + (attacker.arch.charge_bonus or 44) * 0.55 * mom) * dmg_mult * inspire_mult
                            local mit     = math.max(0.40, 1.0 - (defender.arch.defense * 0.016))
                            local dmg     = raw_dmg * mit * (0.85 + math.random() * 0.30)
                            regiment.damage_soldier(defender, es, dmg, attacker, { 1.0, 0.84, 0.45 })

                            if angle == "front" and (not defender.routing) and es.alive then
                                local c_bonus = def_charging and ((defender.arch.charge_bonus or 44) * 0.45) or 0.0
                                local c_raw   = defender.arch.attack * 0.55 + c_bonus
                                local c_mit   = math.max(0.40, 1.0 - (attacker.arch.defense * 0.016))
                                regiment.damage_soldier(attacker, s, c_raw * c_mit * (0.85 + math.random() * 0.30), defender, { 1.0, 0.84, 0.45 })
                                es.anim_lock = 0.55
                                regiment.set_soldier_anim(defender, es, "attack", true)
                            end

                            s.anim_lock = 0.55
                            regiment.set_soldier_anim(attacker, s, "attack", true)
                            defender.morale          = math.max(0.0, defender.morale - (2.4 * morale_mult))
                            attacker.charge_momentum = math.max(0.0, attacker.charge_momentum - 0.30)
                            break

                        -- CASE 3: CAVALRY TRAMPLE VS INFANTRY / ARCHERS / FLANKED-OR-REAR SPEARS
                        elseif atk_cav then
                            s.trample_hits = s.trample_hits - 1
                            any_slam       = true

                            local side = (math.random() - 0.5) * 0.82
                            local px = dir_x - dir_z * side
                            local pz = dir_z + dir_x * side
                            local plen = math.max(0.01, math.sqrt(px * px + pz * pz))
                            px, pz = px / plen, pz / plen

                            local launch_spd = math.min(18.5, (5.2 + mom * 6.6) * math.sqrt(mass_ratio * 0.55) * kb_mult)
                            local launch_vy  = math.min(7.6, (2.2 + mom * 2.8) * math.min(1.25, mass_ratio * 0.35) * math.min(1.4, kb_mult))
                            regiment.apply_impulse(defender, es, px * launch_spd, launch_vy, pz * launch_spd, 0.92)

                            local raw_dmg = (attacker.arch.attack * 0.55 + (attacker.arch.charge_bonus or 44) * mom) * dmg_mult * inspire_mult
                            local mit = math.max(0.45, 1.0 - (defender.arch.defense * 0.014))
                            local dmg = raw_dmg * mit * (0.85 + math.random() * 0.35)
                            regiment.damage_soldier(defender, es, dmg, attacker, { 1.0, 0.72, 0.28 })

                            defender.morale = math.max(0.0, defender.morale - (3.4 * morale_mult))
                            if s.trample_hits <= 0 then break end

                        -- CASE 4: INFANTRY SPRINT-CHARGE SLAM (amplified heavily on pinned flank/rear!)
                        else
                            s.trample_hits = 0
                            any_slam       = true

                            local shove_spd = math.min(9.5, (2.6 + mom * 3.4) * mass_ratio * kb_mult)
                            local shove_vy  = def_cav and 0.0 or (1.25 + mom * 0.85) * math.min(1.0, mass_ratio) * math.min(1.35, kb_mult)
                            regiment.apply_impulse(defender, es, dir_x * shove_spd, shove_vy, dir_z * shove_spd, def_cav and 0.14 or 0.40)

                            if angle == "front" and (defender.charging or def_mass >= atk_mass) then
                                regiment.apply_impulse(attacker, s, -dir_x * 1.4, 0.0, -dir_z * 1.4, 0.16)
                            end

                            local raw_dmg = (attacker.arch.attack * 0.45 + (attacker.arch.charge_bonus or 16) * mom) * dmg_mult * inspire_mult
                            local mit = math.max(0.38, 1.0 - (defender.arch.defense * 0.018))
                            local dmg = raw_dmg * mit * (0.85 + math.random() * 0.30)
                            regiment.damage_soldier(defender, es, dmg, attacker, { 1.0, 0.86, 0.48 })

                            s.anim_lock = 0.55
                            regiment.set_soldier_anim(attacker, s, "attack", true)
                            defender.morale = math.max(0.0, defender.morale - (1.8 * morale_mult))
                            break
                        end
                    end
                end
            end
        end
    end

    if any_impale then
        if state.impact_sfx_cd <= 0.0 then
            state.impact_sfx_cd = 0.24
            sfx.play_pool_3d("shield_thud", defender.x, defender.y, defender.z, 0.85)
            sfx.play_pool_3d("sword_heavy", defender.x, defender.y, defender.z, 0.78)
            engine.camera.add_shake(0.32)
            engine.particles.spawn_smoke(defender.x, defender.y + 0.35, defender.z, 1.20, { 200, 190, 165, 175 })
        end
        post_banner(state, "BRACED SPEARS IMPALE CAVALRY CHARGE!", { 128, 224, 250, 255 })
    elseif any_cav_clash then
        if state.impact_sfx_cd <= 0.0 then
            state.impact_sfx_cd = 0.22
            sfx.play_pool_3d("sword_heavy", defender.x, defender.y, defender.z, 0.82)
            sfx.play_pool_3d("shield_thud", defender.x, defender.y, defender.z, 0.78)
            engine.camera.add_shake(pinned and 0.32 or 0.24)
            engine.particles.spawn_smoke(defender.x, defender.y + 0.30, defender.z, 1.15, { 196, 186, 160, 165 })
        end
        if angle == "rear" then
            post_banner(state, pinned and "HAMMER & ANVIL! REAR CAVALRY SHATTER!" or "REAR CAVALRY AMBUSH!", { 255, 108, 74, 255 })
        elseif angle == "flank" then
            post_banner(state, pinned and "HAMMER & ANVIL: CAVALRY FLANK CRUSH!" or "CAVALRY FLANK INTERCEPT!", { 255, 192, 82, 255 })
        else
            post_banner(state, "HEAVY CAVALRY CLASH!", { 248, 214, 92, 255 })
        end
    elseif any_slam then
        if state.impact_sfx_cd <= 0.0 then
            state.impact_sfx_cd = 0.20
            sfx.play_pool_3d("sword_heavy", defender.x, defender.y, defender.z, atk_cav and 0.86 or 0.68)
            sfx.play_pool_3d("shield_thud", defender.x, defender.y, defender.z, atk_cav and 0.78 or 0.70)
            engine.particles.spawn_smoke(defender.x, defender.y + 0.28, defender.z, atk_cav and 1.30 or 0.95, { 196, 186, 158, 175 })
            engine.camera.add_shake((pinned and angle == "rear") and 0.40 or (atk_cav and 0.30 or 0.16))
        end
        if angle == "rear" then
            post_banner(state, pinned and "HAMMER & ANVIL! REAR CHARGE SHATTER!" or "DEVASTATING REAR CHARGE!", { 255, 104, 72, 255 })
        elseif angle == "flank" then
            post_banner(state, pinned and "HAMMER & ANVIL: FLANK CRUSH!" or "FLANK CHARGE SHOCK!", { 255, 188, 78, 255 })
        elseif atk_cav then
            post_banner(state, "HEAVY CAVALRY TRAMPLE IMPACT!", { 248, 214, 92, 255 })
        end
    end
end

-- Drives solid-contact organic melee scrum & ongoing flanking/rear encirclement penalties
local function step_melee_scrum(state, reg, enemy, dt)
    if reg.routing then return end

    local my_living = collect_living(reg)
    local en_living = collect_living(enemy)
    if #my_living == 0 or #en_living == 0 then return end

    if reg.charging or (reg.charge_timer or 0.0) > 0.0 then
        resolve_kinetic_collisions(state, reg, enemy, my_living, en_living)
    end

    local has_terrain = engine.terrain.is_loaded()
    local arch        = reg.arch
    local atk_cav     = is_cavalry(reg)
    local my_br       = arch.body_radius or 0.54
    local en_br       = (enemy.arch and enemy.arch.body_radius) or 0.54
    local contact_min = my_br + en_br + 0.06
    local reach       = math.max(contact_min + 0.55, (arch.range or 1.9) + 0.35)
    local reach2      = reach * reach

    local inspire_spd = ((reg.inspire_timer or 0.0) > 0.0) and 1.15 or 1.0
    local inspire_atk = ((reg.inspire_timer or 0.0) > 0.0) and 1.25 or 1.0
    local press_speed = (atk_cav and (arch.walk_speed * 1.25) or (arch.walk_speed * 1.32)) * inspire_spd
    local charge_spd  = (arch.charge_speed or arch.run_speed) * inspire_spd
    local turn_rate   = arch.turn_rate_deg or 230.0

    local sep_d  = (my_br * 2.0) + 0.24
    local sep_d2 = sep_d * sep_d

    local angle, pinned, dmg_mult, _, morale_mult = compute_tactical_multipliers(reg, enemy)
    local melee_angle_mult = (angle == "rear") and (pinned and 1.95 or 1.60)
                          or ((angle == "flank") and (pinned and 1.55 or 1.30) or 1.0)
    if enemy.routing then melee_angle_mult = melee_angle_mult * 1.45 end

    -- Continuous flank/rear morale erosion while encircling a pinned unit!
    if angle == "rear" then
        enemy.morale = math.max(0.0, enemy.morale - (pinned and 6.8 or 3.8) * dt)
    elseif angle == "flank" then
        enemy.morale = math.max(0.0, enemy.morale - (pinned and 4.0 or 2.0) * dt)
    end

    local charge_add = ((reg.charge_timer or 0.0) > 0.0) and ((arch.charge_bonus or 10) * 0.55 * (reg.charge_momentum or 0.6)) or 0.0
    local anti_cav   = (reg.archetype == "spearman" and is_cavalry(enemy)) and (arch.anti_cav_mult or 2.4) or 1.0

    local ln = #my_living
    for i = 1, ln do
        local s = my_living[i]
        if s.alive then
            s.in_melee = true

            if (s.knocked_t or 0.0) <= 0.0 and (s.air_y or 0.0) <= 0.01 then
                if atk_cav and (s.trample_hits or 0) > 0 and (reg.charge_timer or 0.0) > 0.0 and (reg.charge_momentum or 0.0) > 0.25 then
                    local dx = reg.charge_dir_x
                    local dz = reg.charge_dir_z
                    local spd = charge_spd * (0.65 + 0.35 * reg.charge_momentum)
                    s.x = s.x + dx * spd * dt
                    s.z = s.z + dz * spd * dt
                    s.y = has_terrain and engine.terrain.get_height(s.x, s.z) or 0.0
                    s.yaw_deg = math.deg(math.atan(dx, dz))
                    s.moving = true
                    if s.entity then
                        engine.entity.set_position(s.entity, s.x, s.y, s.z)
                        engine.entity.set_rotation(s.entity, 0.0, s.yaw_deg, 0.0)
                    end
                    regiment.set_soldier_anim(reg, s, "run")
                else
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
                        local dist = math.max(0.01, math.sqrt(best_d2))
                        local nx, nz = dx / dist, dz / dist
                        local face_yaw = math.deg(math.atan(dx, dz))
                        s.yaw_deg = regiment.step_angle_deg(s.yaw_deg, face_yaw, turn_rate * dt)

                        if best_d2 <= reach2 then
                            s.moving = false
                            if s.entity then
                                engine.entity.set_rotation(s.entity, 0.0, s.yaw_deg, 0.0)
                            end

                            s.attack_cd = s.attack_cd - dt
                            if s.attack_cd <= 0.0 then
                                s.attack_cd = 0.80 + math.random() * 0.48
                                s.anim_lock = 0.62
                                regiment.set_soldier_anim(reg, s, "attack", true)

                                local raw_atk = (arch.attack + charge_add) * anti_cav * melee_angle_mult * inspire_atk
                                local mit     = math.max(0.35, 1.0 - (enemy.arch.defense * 0.018))
                                local dmg     = raw_atk * mit * (0.80 + math.random() * 0.40)
                                regiment.damage_soldier(enemy, nearest, dmg, reg)

                                if state.clash_sfx_cd <= 0.0 then
                                    state.clash_sfx_cd = 0.13 + math.random() * 0.10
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
                            local cdx = enemy.x - s.x
                            local cdz = enemy.z - s.z
                            local cdist = math.max(0.01, math.sqrt(cdx * cdx + cdz * cdz))
                            local vx = (nx * 0.76 + (cdx / cdist) * 0.24) * press_speed
                            local vz = (nz * 0.76 + (cdz / cdist) * 0.24) * press_speed

                            local blocked = 0.0
                            for j = 1, ln do
                                if j ~= i then
                                    local o = my_living[j]
                                    if o.alive then
                                        local ox = s.x - o.x
                                        local oz = s.z - o.z
                                        local od2 = ox * ox + oz * oz
                                        if od2 > 0.0001 and od2 < sep_d2 then
                                            local od = math.sqrt(od2)
                                            local push = ((sep_d - od) / sep_d) * press_speed * 1.05
                                            vx = vx + (ox / od) * push
                                            vz = vz + (oz / od) * push
                                            if ((-ox / od) * nx + (-oz / od) * nz) > 0.42 then
                                                blocked = blocked + 1.0
                                            end
                                        end
                                    end
                                end
                            end

                            if blocked > 0.0 then
                                local sign = s.flank_sign or 1.0
                                vx = vx + (-nz * sign) * press_speed * 0.78
                                vz = vz + ( nx * sign) * press_speed * 0.78
                            end

                            local spd = math.sqrt(vx * vx + vz * vz)
                            if spd > press_speed then
                                vx = (vx / spd) * press_speed
                                vz = (vz / spd) * press_speed
                            end

                            local step_cap = math.max(0.0, dist - contact_min)
                            local move_d   = math.min(step_cap, math.sqrt(vx * vx + vz * vz) * dt)
                            local scale_m  = (spd > 0.001) and (move_d / (spd * dt)) or 0.0

                            s.x = s.x + vx * dt * scale_m
                            s.z = s.z + vz * dt * scale_m
                            s.y = has_terrain and engine.terrain.get_height(s.x, s.z) or 0.0
                            s.moving = (move_d > 0.002)

                            if s.entity then
                                engine.entity.set_position(s.entity, s.x, s.y, s.z)
                                engine.entity.set_rotation(s.entity, 0.0, s.yaw_deg, 0.0)
                            end
                            if s.anim_lock <= 0.0 then
                                regiment.set_soldier_anim(reg, s, (dist > 3.5) and "run" or "walk")
                            end
                        end
                    end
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
    if state.clash_sfx_cd  > 0.0 then state.clash_sfx_cd  = state.clash_sfx_cd  - dt end
    if state.impact_sfx_cd > 0.0 then state.impact_sfx_cd = state.impact_sfx_cd - dt end

    for _, reg in ipairs(regiments) do
        if (reg.inspire_timer or 0.0) > 0.0 then
            reg.inspire_timer = math.max(0.0, reg.inspire_timer - dt)
        end
        if reg.attack_target and reg.attack_target.alive_count <= 0 then
            reg.attack_target   = nil
            reg.charging        = false
            reg.charge_momentum = 0.0
        end
        if reg.engaged_with and (reg.engaged_with.alive_count <= 0 or reg.engaged_with.routing) then
            reg.engaged_with = nil
            for _, s in ipairs(reg.soldiers) do s.in_melee = false end
        end
    end

    for _, reg in ipairs(regiments) do
        if reg.alive_count > 0 and not reg.routing then
            local best_enemy = nil
            local best_dist  = 1e9
            for _, other in ipairs(regiments) do
                if other.alive_count > 0 and other.faction ~= reg.faction then
                    local d = math.sqrt((other.x - reg.x) ^ 2 + (other.z - reg.z) ^ 2)
                    local engage_r = (reg.half_d + other.half_d) * 0.96 + (is_cavalry(reg) and 3.4 or 2.4)
                    if d <= engage_r and d < best_dist then
                        best_dist  = d
                        best_enemy = other
                    end
                end
            end

            if best_enemy then
                if reg.engaged_with ~= best_enemy then
                    if reg.charging or reg.stance_run then
                        if not reg.charging then
                            begin_charge(reg, best_enemy)
                            reg.charge_momentum = math.max(reg.charge_momentum, 0.45)
                        end
                        reg.charge_timer = is_cavalry(reg) and 1.35 or 0.75
                    end
                    reg.engaged_with = best_enemy
                    -- Keep defender's primary front engagement intact so flanking/rear attackers see defender as PINNED!
                    if (not best_enemy.engaged_with) and (not best_enemy.routing) then
                        best_enemy.engaged_with = reg
                    end
                end

                step_melee_scrum(state, reg, best_enemy, dt)

                if reg.charge_timer <= 0.0 then
                    reg.charging = false
                    reg.charge_momentum = math.max(0.0, (reg.charge_momentum or 0.0) - dt * 1.4)
                else
                    reg.charge_momentum = math.max(0.0, (reg.charge_momentum or 0.0) - dt * 0.55)
                end
            else
                if reg.engaged_with then
                    reg.engaged_with = nil
                    for _, s in ipairs(reg.soldiers) do s.in_melee = false end
                end

                if reg.attack_target and reg.attack_target.alive_count > 0 and reg.archetype ~= "archer" then
                    local tgt = reg.attack_target
                    local dx, dz = tgt.x - reg.x, tgt.z - reg.z
                    local dist = math.sqrt(dx * dx + dz * dz)
                    local c_dist = reg.arch.charge_dist or 15.0

                    if dist <= c_dist and c_dist > 0.0 then
                        begin_charge(reg, tgt)
                        local build_rate = is_cavalry(reg) and 0.62 or 0.85
                        reg.charge_momentum = math.min(1.0, (reg.charge_momentum or 0.0) + dt * build_rate)
                        local len = math.max(0.01, dist)
                        reg.charge_dir_x = dx / len
                        reg.charge_dir_z = dz / len
                    end

                    reg.pursuit_timer = (reg.pursuit_timer or 0.0) - dt
                    if reg.pursuit_timer <= 0.0 then
                        reg.pursuit_timer = 0.28
                        if reg.stance_guard and dist > 18.0 then
                            reg.attack_target   = nil
                            reg.charging        = false
                            reg.charge_momentum = 0.0
                        else
                            local yaw = math.deg(math.atan(dx, dz))
                            local push_through = reg.charging and (is_cavalry(reg) and 4.5 or 1.8) or 0.0
                            local len = math.max(0.01, dist)
                            local tx = tgt.x + (dx / len) * push_through
                            local tz = tgt.z + (dz / len) * push_through
                            regiment.issue_move_order(reg, tx, tz, yaw, reg.cols, reg.charging or reg.stance_run, true)
                        end
                    end
                elseif reg.charging then
                    reg.charging        = false
                    reg.charge_momentum = math.max(0.0, (reg.charge_momentum or 0.0) - dt * 1.2)
                end
            end
        end
    end
end

return M