-- Production Parabolic Arrow Volley & Archer Behavior Module
-- Features: 3D arrows oriented along parabolic velocity, air trails, stuck arrows embedded in terrain,
-- Fire-at-Will arc acquisition, Focus-Fire orders, Skirmish auto-retreat & staggered volley SFX.
local manifest = require("shared.assets_manifest")
local regiment = require("shared.regiment")
local sfx      = require("shared.sfx")

local M = {}

local GRAVITY          = 24.0
local MAX_STUCK_ARROWS = 96
local STUCK_TTL        = 11.0
local RELOAD_TIME      = 3.4

function M.new()
    local arrow_model = engine.assets.load_model(manifest.models.combat.arrow, {
        scope         = "scene",
        build_outline = false,
    })
    return {
        arrow_model    = arrow_model,
        active         = {},
        pending        = {}, -- Staggered volley release queue
        stuck          = {}, -- FIFO stuck arrows embedded in terrain
        whoosh_sfx_cd  = 0.0,
        hit_sfx_cd     = 0.0,
        total_fired    = 0,
        total_hits     = 0,
    }
end

local function spawn_arrow(sys, sx, sy, sz, tx, ty, tz, faction, dmg, shooter_reg, target_reg)
    if not sys.arrow_model then return end

    local dx = tx - sx
    local dz = tz - sz
    local horiz = math.sqrt(dx * dx + dz * dz)
    local flight_t = math.max(0.35, math.min(2.15, horiz / 25.0))
    local vx = dx / flight_t
    local vz = dz / flight_t
    local vy = ((ty - sy) + 0.5 * GRAVITY * flight_t * flight_t) / flight_t

    local yaw_deg   = math.deg(math.atan(vx, vz))
    local pitch_deg = math.deg(math.atan(-vy, math.max(0.01, math.sqrt(vx * vx + vz * vz))))

    local eid = engine.entity.spawn({
        model       = sys.arrow_model,
        position    = { sx, sy, sz },
        rotation    = { pitch_deg, yaw_deg, 0.0 },
        scale       = 1.15,
        tint        = { 245, 232, 198, 255 },
        cast_shadow = false,
        outline     = false,
    })
    if not eid then return end

    sys.active[#sys.active + 1] = {
        entity      = eid,
        x           = sx,
        y           = sy,
        z           = sz,
        prev_x      = sx,
        prev_z      = sz,
        vx          = vx,
        vy          = vy,
        vz          = vz,
        faction     = faction,
        damage      = dmg,
        shooter_reg = shooter_reg,
        target_reg  = target_reg,
        age         = 0.0,
    }
    sys.total_fired = sys.total_fired + 1
end

local function embed_stuck_arrow(sys, ar, hit_y)
    -- Keep arrow entity embedded cleanly at impact angle; recycle oldest if over cap
    if ar.entity then
        engine.entity.set_position(ar.entity, ar.x, hit_y + 0.06, ar.z)
        sys.stuck[#sys.stuck + 1] = {
            entity = ar.entity,
            age    = 0.0,
            ttl    = STUCK_TTL,
        }
        if #sys.stuck > MAX_STUCK_ARROWS then
            local oldest = table.remove(sys.stuck, 1)
            if oldest and oldest.entity then
                engine.entity.destroy(oldest.entity)
            end
        end
    end
end

-- Checks if enemy regiment lies inside archer firing arc (range & sweep angle)
local function is_in_firing_arc(archer_reg, enemy_reg)
    local dx = enemy_reg.x - archer_reg.x
    local dz = enemy_reg.z - archer_reg.z
    local dist = math.sqrt(dx * dx + dz * dz)
    local min_r = archer_reg.arch.min_range or 4.5
    local max_r = archer_reg.arch.range or 34.0
    if dist < min_r or dist > max_r then return false, dist end

    local half_sweep = ((archer_reg.arch.arc_sweep_deg or 74.0) * 0.5) + 6.0
    local aim_yaw = math.deg(math.atan(dx, dz))
    local err = math.abs(regiment.wrap_angle_deg(aim_yaw - archer_reg.yaw_deg))
    return (err <= half_sweep), dist
end

local function queue_volley(sys, archer_reg, target_reg)
    local living_archers = {}
    for _, s in ipairs(archer_reg.soldiers) do
        if s.alive and not s.in_melee then living_archers[#living_archers + 1] = s end
    end
    local living_targets = {}
    for _, es in ipairs(target_reg.soldiers) do
        if es.alive then living_targets[#living_targets + 1] = es end
    end
    if #living_archers == 0 or #living_targets == 0 then return end

    local aim_yaw = math.deg(math.atan(target_reg.x - archer_reg.x, target_reg.z - archer_reg.z))
    local dist = math.sqrt((target_reg.x - archer_reg.x) ^ 2 + (target_reg.z - archer_reg.z) ^ 2)
    local spread = 0.65 + (dist / 34.0) * 1.45

    -- Play bow-release audio once for the volley
    if sfx.sounds.bow_shoot then
        engine.audio.play_3d(sfx.sounds.bow_shoot, archer_reg.x, archer_reg.y + 1.5, archer_reg.z, {
            volume       = 0.48,
            pitch_jitter = 0.08,
            min_dist     = 8.0,
            max_dist     = 75.0,
        })
    end
    if sys.whoosh_sfx_cd <= 0.0 then
        sys.whoosh_sfx_cd = 0.45
        sfx.play_pool_3d("arrow_whoosh", archer_reg.x, archer_reg.y + 2.0, archer_reg.z, 0.44)
    end

    for i, s in ipairs(living_archers) do
        local tgt_s = living_targets[((i - 1) % #living_targets) + 1]
        local jitter_x = (math.random() - 0.5) * 2.0 * spread
        local jitter_z = (math.random() - 0.5) * 2.0 * spread

        s.yaw_deg   = aim_yaw
        s.anim_lock = 0.95
        if s.entity then
            engine.entity.set_rotation(s.entity, 0.0, s.yaw_deg, 0.0)
        end
        regiment.set_soldier_anim(archer_reg, s, "attack", true)

        sys.pending[#sys.pending + 1] = {
            delay       = (i - 1) * 0.022 + math.random() * 0.14,
            shooter_reg = archer_reg,
            shooter     = s,
            target_reg  = target_reg,
            tx          = tgt_s.x + jitter_x,
            ty          = tgt_s.y + 0.95,
            tz          = tgt_s.z + jitter_z,
        }
    end
end

function M.update(sys, regiments, dt)
    if dt <= 0.0 then return end
    if sys.whoosh_sfx_cd > 0.0 then sys.whoosh_sfx_cd = sys.whoosh_sfx_cd - dt end
    if sys.hit_sfx_cd    > 0.0 then sys.hit_sfx_cd    = sys.hit_sfx_cd    - dt end

    local has_terrain = engine.terrain.is_loaded()

    -- 1. Archer Regiments: Skirmish auto-retreat + Fire-at-Will / Focus-Fire volleys
    for _, reg in ipairs(regiments) do
        if reg.alive_count > 0 and reg.archetype == "archer" and not reg.engaged_with then
            -- Skirmish retreat if enemy melee/cavalry closes within 11m
            if reg.stance_skirmish and reg.skirmish_cd <= 0.0 then
                local threat = nil
                local threat_d = 11.0
                for _, other in ipairs(regiments) do
                    if other.alive_count > 0 and other.faction ~= reg.faction and other.archetype ~= "archer" then
                        local d = math.sqrt((other.x - reg.x) ^ 2 + (other.z - reg.z) ^ 2)
                        if d < threat_d then
                            threat_d = d
                            threat = other
                        end
                    end
                end
                if threat then
                    local away_x = reg.x - threat.x
                    local away_z = reg.z - threat.z
                    local len = math.max(0.01, math.sqrt(away_x * away_x + away_z * away_z))
                    local retreat_x = reg.x + (away_x / len) * 15.0
                    local retreat_z = reg.z + (away_z / len) * 15.0
                    local face_enemy_yaw = math.deg(math.atan(-away_x, -away_z))
                    regiment.issue_move_order(reg, retreat_x, retreat_z, face_enemy_yaw, reg.cols, true, false)
                    reg.skirmish_cd = 2.6
                end
            end

            -- Reload & acquire target when stationary
            reg.volley_cd = (reg.volley_cd or 0.0) - dt
            if reg.moving_count == 0 and reg.volley_cd <= 0.0 then
                local chosen = nil
                if reg.attack_target and reg.attack_target.alive_count > 0 then
                    local dx = reg.attack_target.x - reg.x
                    local dz = reg.attack_target.z - reg.z
                    local d = math.sqrt(dx * dx + dz * dz)
                    if d <= (reg.arch.range or 34.0) and d >= (reg.arch.min_range or 4.5) then
                        chosen = reg.attack_target
                        reg.yaw_deg = math.deg(math.atan(dx, dz))
                    end
                elseif reg.stance_fire then
                    local best_d = 1e9
                    for _, other in ipairs(regiments) do
                        if other.alive_count > 0 and other.faction ~= reg.faction then
                            local ok, d = is_in_firing_arc(reg, other)
                            if ok and d < best_d then
                                best_d = d
                                chosen = other
                            end
                        end
                    end
                end

                if chosen then
                    queue_volley(sys, reg, chosen)
                    reg.volley_cd = RELOAD_TIME + math.random() * 0.45
                else
                    reg.volley_cd = 0.35
                end
            end
        end
    end

    -- 2. Drain staggered volley launch queue
    for i = #sys.pending, 1, -1 do
        local p = sys.pending[i]
        p.delay = p.delay - dt
        if p.delay <= 0.0 then
            table.remove(sys.pending, i)
            if p.shooter and p.shooter.alive and p.shooter_reg.alive_count > 0 then
                local dmg = (p.shooter_reg.arch.attack or 12) * 2.1
                spawn_arrow(
                    sys,
                    p.shooter.x, p.shooter.y + 1.55, p.shooter.z,
                    p.tx, p.ty, p.tz,
                    p.shooter_reg.faction, dmg,
                    p.shooter_reg, p.target_reg
                )
            end
        end
    end

    -- 3. Integrate active parabolic arrows & test soldier/terrain impacts
    for i = #sys.active, 1, -1 do
        local ar = sys.active[i]
        ar.prev_x = ar.x
        ar.prev_z = ar.z
        ar.age    = ar.age + dt
        ar.vy     = ar.vy - GRAVITY * dt
        ar.x      = ar.x + ar.vx * dt
        ar.y      = ar.y + ar.vy * dt
        ar.z      = ar.z + ar.vz * dt

        local horiz_spd = math.max(0.01, math.sqrt(ar.vx * ar.vx + ar.vz * ar.vz))
        local yaw_deg   = math.deg(math.atan(ar.vx, ar.vz))
        local pitch_deg = math.deg(math.atan(-ar.vy, horiz_spd))

        if ar.entity then
            engine.entity.set_position(ar.entity, ar.x, ar.y, ar.z)
            engine.entity.set_rotation(ar.entity, pitch_deg, yaw_deg, 0.0)
        end

        local hit = false
        -- Check hit against enemy soldiers when descending near body height
        if ar.vy < 4.0 and ar.age > 0.15 then
            for _, reg in ipairs(regiments) do
                if reg.alive_count > 0 and reg.faction ~= ar.faction then
                    local rdx, rdz = ar.x - reg.x, ar.z - reg.z
                    local rr = reg.radius + 1.2
                    if (rdx * rdx + rdz * rdz) <= (rr * rr) then
                        local hit_r2 = (reg.arch.hit_radius or 0.55) ^ 2 * 1.65
                        local hit_h  = (reg.arch.hit_height or 2.0)
                        for _, s in ipairs(reg.soldiers) do
                            if s.alive and ar.y >= (s.y - 0.1) and ar.y <= (s.y + hit_h) then
                                local sdx, sdz = ar.x - s.x, ar.z - s.z
                                if (sdx * sdx + sdz * sdz) <= hit_r2 then
                                    regiment.damage_soldier(reg, s, ar.damage, ar.shooter_reg, { 1.0, 0.96, 0.72 })
                                    reg.morale = math.max(0.0, reg.morale - 0.45)
                                    sys.total_hits = sys.total_hits + 1
                                    if sys.hit_sfx_cd <= 0.0 then
                                        sys.hit_sfx_cd = 0.09
                                        sfx.play_pool_3d("arrow_hit", ar.x, ar.y, ar.z, 0.46)
                                    end
                                    if ar.entity then engine.entity.destroy(ar.entity) end
                                    hit = true
                                    break
                                end
                            end
                        end
                    end
                end
                if hit then break end
            end
        end

        if hit then
            table.remove(sys.active, i)
        else
            local ground_y = has_terrain and engine.terrain.get_height(ar.x, ar.z) or 0.0
            if ar.y <= ground_y or ar.age > 4.5 then
                if ar.y <= ground_y then
                    embed_stuck_arrow(sys, ar, ground_y)
                    if sys.hit_sfx_cd <= 0.0 then
                        sys.hit_sfx_cd = 0.12
                        sfx.play_pool_3d("arrow_hit", ar.x, ground_y, ar.z, 0.28)
                    end
                elseif ar.entity then
                    engine.entity.destroy(ar.entity)
                end
                table.remove(sys.active, i)
            end
        end
    end

    -- 4. Age out stuck terrain arrows cleanly
    for i = #sys.stuck, 1, -1 do
        local st = sys.stuck[i]
        st.age = st.age + dt
        if st.age >= st.ttl then
            if st.entity then engine.entity.destroy(st.entity) end
            table.remove(sys.stuck, i)
        end
    end
end

-- Draws subtle ground-projected flight shadow streaks under active arrow volleys
function M.draw_trails(sys)
    for _, ar in ipairs(sys.active) do
        local tail_x = ar.x - ar.vx * 0.075
        local tail_z = ar.z - ar.vz * 0.075
        engine.tactical.line(tail_x, tail_z, ar.x, ar.z, {
            width    = 0.10,
            color    = { 255, 244, 198, 125 },
            y_offset = math.max(0.15, ar.y - (engine.terrain.is_loaded() and engine.terrain.get_height(ar.x, ar.z) or 0.0)),
        })
    end
end

return M