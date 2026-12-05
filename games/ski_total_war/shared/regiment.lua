-- Production Regiment & Soldier Module (Phase 3C+ Solid Body Collisions & Charge Physics)
-- Features: 2-opt non-crossing slot matching, global 2D spatial-hash mass-weighted hard-body
-- collision solver (all allies + enemies), airborne knockback arcs & 4-bucket GPU pose sharing.
local manifest = require("shared.assets_manifest")
local clips    = require("shared.anim_clips")
local tuning   = require("shared.tuning")
local ui_skin  = require("shared.ui_skin")
local sfx      = require("shared.sfx")

local M = {}

local next_regiment_id   = 1
local global_anim_clock  = 0.0
local global_step_sfx_cd = 0.0
local KNOCK_GRAVITY      = 23.0
local HASH_CELL_SIZE     = 2.4

function M.reset_ids()
    next_regiment_id   = 1
    global_anim_clock  = 0.0
    global_step_sfx_cd = 0.0
end

function M.wrap_angle_deg(a)
    while a > 180.0 do a = a - 360.0 end
    while a < -180.0 do a = a + 360.0 end
    return a
end

function M.step_angle_deg(curr, target, max_step)
    local diff = M.wrap_angle_deg(target - curr)
    if math.abs(diff) <= max_step then
        return target
    end
    return M.wrap_angle_deg(curr + (diff > 0 and max_step or -max_step))
end

function M.set_soldier_anim(reg, s, state_name, force_restart)
    if (not force_restart) and (s.anim_state == state_name) then return end
    s.anim_state = state_name
    if not s.entity or not reg.clips then return end

    local clip_idx = reg.clips[state_name] or reg.clips.idle or 0
    local fc = (reg.clips.frames and reg.clips.frames[state_name]) or 30
    local loop = (state_name ~= "death" and state_name ~= "attack" and state_name ~= "hit")
    local start_frame = 0.0
    if loop and fc > 1 then
        start_frame = ((global_anim_clock * s.anim_fps) + (s.bucket * 0.25 * fc)) % fc
    end
    engine.entity.play_anim(s.entity, clip_idx, loop, s.anim_fps, start_frame)
end

local function assign_non_crossing_slots(living, slots)
    local n = math.min(#living, #slots)
    local assign = {}
    for i = 1, n do assign[i] = i end

    for _ = 1, 10 do
        local improved = false
        for i = 1, n - 1 do
            local si = living[i]
            local ti = slots[assign[i]]
            local di_cur = (si.x - ti.x) ^ 2 + (si.z - ti.z) ^ 2
            for j = i + 1, n do
                local sj = living[j]
                local tj = slots[assign[j]]
                local cur_cost = di_cur + (sj.x - tj.x) ^ 2 + (sj.z - tj.z) ^ 2
                local swp_cost = ((si.x - tj.x) ^ 2 + (si.z - tj.z) ^ 2)
                               + ((sj.x - ti.x) ^ 2 + (sj.z - ti.z) ^ 2)
                if swp_cost + 0.001 < cur_cost then
                    assign[i], assign[j] = assign[j], assign[i]
                    ti = tj
                    di_cur = (si.x - ti.x) ^ 2 + (si.z - ti.z) ^ 2
                    improved = true
                end
            end
        end
        if not improved then break end
    end
    return assign
end

function M.load_scene_models()
    local models = {
        units = {},
        banners = {},
    }
    for key, path in pairs(manifest.models.units) do
        models.units[key] = engine.assets.load_model(path, {
            scope           = "scene",
            build_outline   = true,
            load_animations = true,
        })
    end
    models.banners.player = engine.assets.load_model(manifest.models.banners.regiment_blue, {
        scope         = "scene",
        build_outline = true,
    })
    models.banners.gold = engine.assets.load_model(manifest.models.banners.gold, {
        scope         = "scene",
        build_outline = true,
    })
    models.banners.enemy = engine.assets.load_model(manifest.models.banners.regiment_red, {
        scope         = "scene",
        build_outline = true,
    })
    return models
end

function M.compute_slots(cx, cz, yaw_deg, count, cols, spacing_x, spacing_z, jitter)
    cols = math.max(1, math.min(count, math.floor(cols + 0.5)))
    local rows = math.ceil(count / cols)
    local yaw = math.rad(yaw_deg)
    local fx, fz = math.sin(yaw), math.cos(yaw)
    local rx, rz = math.cos(yaw), -math.sin(yaw)

    local slots = {}
    for i = 1, count do
        local idx0 = i - 1
        local row  = math.floor(idx0 / cols)
        local col  = idx0 % cols

        local row_count = (row == rows - 1) and (count - row * cols) or cols
        local local_x = (col - (row_count - 1) * 0.5) * spacing_x
        local local_z = -((row - (rows - 1) * 0.5) * spacing_z)

        local jx = (math.sin(i * 19.37 + row * 3.1) * 0.5) * jitter
        local jz = (math.cos(i * 31.13 + col * 5.7) * 0.5) * jitter
        local_x = local_x + jx
        local_z = local_z + jz

        local wx = cx + rx * local_x + fx * local_z
        local wz = cz + rz * local_x + fz * local_z
        slots[i] = { x = wx, z = wz, row = row, col = col }
    end
    return slots, rows, cols
end

function M.spawn(models, desc)
    local arch = tuning.archetypes[desc.archetype] or tuning.archetypes.swordsman
    local faction = desc.faction or "player"
    local is_player = (faction == "player")
    local is_general = (desc.is_general == true) or (arch.is_general == true)
    local count = desc.men or arch.men
    local cols  = desc.cols or arch.default_cols
    local cx    = desc.x or 0.0
    local cz    = desc.z or 0.0
    local yaw   = desc.yaw_deg or (is_player and 180.0 or 0.0)

    local model_key = arch.model_key or desc.archetype
    if (model_key == "cavalry") and (not is_player) and models.units.cavalry_white then
        model_key = "cavalry_white"
    end

    local unit_model = models.units[model_key]
    local clip_info  = clips[model_key] or clips[desc.archetype] or clips.swordsman
    local unit_tint  = is_player
        and (is_general and tuning.colors.general_tint or tuning.colors.player_tint)
        or  (is_general and tuning.colors.enemy_gen_tint or tuning.colors.enemy_tint)

    local slots, rows, used_cols = M.compute_slots(
        cx, cz, yaw, count, cols, arch.spacing_x, arch.spacing_z, arch.jitter
    )

    local soldiers = {}
    local max_idle_frames = (clip_info and clip_info.frames and clip_info.frames.idle) or 30
    local base_fps        = (clip_info and clip_info.fps) or 30.0

    for i, s in ipairs(slots) do
        local y = engine.terrain.is_loaded() and engine.terrain.get_height(s.x, s.z) or 0.0
        local yaw_jitter = math.sin(i * 11.7) * 3.5
        local is_commander_model = is_general and (i == math.ceil(math.min(count, used_cols) * 0.5))
        local sc = arch.scale * (is_commander_model and 1.12 or 1.0)
        local eid = engine.entity.spawn({
            model    = unit_model,
            position = { s.x, y, s.z },
            rotation = { 0.0, yaw + yaw_jitter, 0.0 },
            scale    = sc,
            tint     = unit_tint,
        })

        local bucket      = (i % 4)
        local start_frame = math.floor((bucket * 0.25) * math.max(1, max_idle_frames - 1))
        if eid and clip_info then
            engine.entity.play_anim(eid, clip_info.idle, true, base_fps, start_frame)
        end

        soldiers[i] = {
            entity       = eid,
            x            = s.x,
            y            = y,
            z            = s.z,
            yaw_deg      = yaw + yaw_jitter,
            target_x     = s.x,
            target_z     = s.z,
            target_yaw   = yaw + yaw_jitter,
            step_delay   = 0.0,
            moving       = false,
            in_melee     = false,
            attack_cd    = 0.25 + (i % 5) * 0.14,
            anim_lock    = 0.0,
            hit_flash    = 0.0,
            imp_vx       = 0.0,
            imp_vy       = 0.0,
            imp_vz       = 0.0,
            air_y        = 0.0,
            knocked_t    = 0.0,
            slam_cd      = 0.0,
            trample_hits = 0,
            corpse_slide = 0.0,
            flank_sign   = (i % 2 == 0) and 1.0 or -1.0,
            hp           = arch.hp,
            max_hp       = arch.hp,
            alive        = true,
            is_commander = is_commander_model,
            anim_state   = "idle",
            anim_fps     = base_fps,
            bucket       = bucket,
        }
    end

    local by_x = cx - math.sin(math.rad(yaw)) * ((rows * 0.5 + 0.45) * arch.spacing_z)
    local by_z = cz - math.cos(math.rad(yaw)) * ((rows * 0.5 + 0.45) * arch.spacing_z)
    local by_y = engine.terrain.is_loaded() and engine.terrain.get_height(by_x, by_z) or 0.0
    local banner_mdl = is_player
        and ((is_general and models.banners.gold) or models.banners.player)
        or  models.banners.enemy
    local banner_eid = nil
    if banner_mdl then
        banner_eid = engine.entity.spawn({
            model     = banner_mdl,
            position  = { by_x, by_y, by_z },
            rotation  = { 0.0, yaw, 0.0 },
            scale     = is_general and 1.12 or 0.90,
            wind_sway = 0.16,
        })
    end

    local half_w = (used_cols * arch.spacing_x) * 0.5 + 0.7
    local half_d = (rows * arch.spacing_z) * 0.5 + 0.7
    local radius = math.sqrt(half_w * half_w + half_d * half_d)

    local abilities = nil
    if is_general and arch.abilities then
        abilities = {}
        for idx, ab in ipairs(arch.abilities) do
            abilities[idx] = {
                id       = ab.id,
                name     = ab.name,
                desc     = ab.desc,
                cooldown = ab.cooldown,
                timer    = 0.0,
            }
        end
    end

    local reg = {
        id              = next_regiment_id,
        name            = desc.name or arch.name,
        faction         = faction,
        is_player       = is_player,
        is_general      = is_general,
        aura_radius     = arch.aura_radius or 0.0,
        abilities       = abilities,
        archetype       = desc.archetype,
        arch            = arch,
        clips           = clip_info,
        x               = cx,
        y               = engine.terrain.is_loaded() and engine.terrain.get_height(cx, cz) or 0.0,
        z               = cz,
        yaw_deg         = yaw,
        cols            = used_cols,
        rows            = rows,
        half_w          = half_w,
        half_d          = half_d,
        radius          = radius,
        soldiers        = soldiers,
        alive_count     = count,
        max_count       = count,
        casualties      = 0,
        kills           = 0,
        morale          = arch.morale,
        max_morale      = arch.morale,
        banner_entity   = banner_eid,
        banner_x        = by_x,
        banner_z        = by_z,
        selected        = false,
        hovered         = false,
        control_group   = desc.control_group or nil,
        stance_run      = false,
        stance_guard    = false,
        stance_skirmish = (desc.archetype == "archer"),
        stance_fire     = (desc.archetype == "archer"),
        routing         = false,
        braced          = (desc.archetype == "spearman"),
        charging        = false,
        charge_momentum = 0.0,
        charge_dir_x    = math.sin(math.rad(yaw)),
        charge_dir_z    = math.cos(math.rad(yaw)),
        attack_target   = nil,
        engaged_with    = nil,
        charge_timer    = 0.0,
        pursuit_timer   = 0.0,
        volley_cd       = 0.6 + (next_regiment_id % 3) * 0.35,
        skirmish_cd     = 0.0,
        moving_count    = 0,
        dust_timer      = 0.15 + (next_regiment_id % 5) * 0.08,
        step_sfx_timer  = 0.30 + (next_regiment_id % 4) * 0.12,
        order           = {
            active  = false,
            type    = "idle",
            x       = cx,
            z       = cz,
            yaw_deg = yaw,
            cols    = used_cols,
            run     = false,
            slots   = nil,
        },
    }
    next_regiment_id = next_regiment_id + 1
    return reg
end

function M.spawn_skirmish_armies(models)
    M.reset_ids()
    local regs = {}

    local p_layout = {
        { archetype = "general",   x =   0.0, z =  36.0, yaw_deg = 180, name = "Lord Commander", control_group = 5 },
        { archetype = "swordsman", x =  -9.5, z =  17.0, yaw_deg = 180, name = "1st Swords",     control_group = 1 },
        { archetype = "swordsman", x =   9.5, z =  17.0, yaw_deg = 180, name = "2nd Swords",     control_group = 1 },
        { archetype = "spearman",  x = -26.0, z =  18.5, yaw_deg = 180, name = "Left Spears",    control_group = 2 },
        { archetype = "spearman",  x =  26.0, z =  18.5, yaw_deg = 180, name = "Right Spears",   control_group = 2 },
        { archetype = "archer",    x =   0.0, z =  27.0, yaw_deg = 180, name = "Longbowmen",     control_group = 3 },
        { archetype = "cavalry",   x =  38.0, z =  26.0, yaw_deg = 180, name = "Royal Lancers",  control_group = 4 },
    }
    for _, d in ipairs(p_layout) do
        d.faction = "player"
        regs[#regs + 1] = M.spawn(models, d)
    end

    local e_layout = {
        { archetype = "general",   x =   0.0, z = -36.0, yaw_deg = 0, name = "Enemy Warlord" },
        { archetype = "swordsman", x =  -9.5, z = -17.0, yaw_deg = 0, name = "Iron Guard" },
        { archetype = "swordsman", x =   9.5, z = -17.0, yaw_deg = 0, name = "Red Blades" },
        { archetype = "spearman",  x = -26.0, z = -18.5, yaw_deg = 0, name = "Pike Wall W" },
        { archetype = "spearman",  x =  26.0, z = -18.5, yaw_deg = 0, name = "Pike Wall E" },
        { archetype = "archer",    x =   0.0, z = -27.0, yaw_deg = 0, name = "Raider Bows" },
        { archetype = "cavalry",   x = -38.0, z = -26.0, yaw_deg = 0, name = "Black Riders" },
    }
    for _, d in ipairs(e_layout) do
        d.faction = "enemy"
        regs[#regs + 1] = M.spawn(models, d)
    end

    return regs
end

function M.apply_impulse(reg, s, vx, vy, vz, knocked_time)
    if not s then return end
    s.imp_vx = (s.imp_vx or 0.0) + vx
    s.imp_vz = (s.imp_vz or 0.0) + vz
    if vy and vy > (s.imp_vy or 0.0) then
        s.imp_vy = vy
    end
    if knocked_time and knocked_time > (s.knocked_t or 0.0) then
        s.knocked_t = knocked_time
    end
    if s.alive then
        s.anim_lock = math.max(s.anim_lock or 0.0, 0.38)
        M.set_soldier_anim(reg, s, "hit", true)
    end
end

function M.kill_soldier(reg, s, killer_reg)
    if not s or not s.alive then return end
    s.alive      = false
    s.hp         = 0.0
    s.moving     = false
    s.in_melee   = false
    s.hit_flash  = 0.0

    local has_vel = (math.abs(s.imp_vx or 0.0) > 0.4) or (math.abs(s.imp_vz or 0.0) > 0.4) or ((s.air_y or 0.0) > 0.05) or ((s.imp_vy or 0.0) > 0.1)
    s.corpse_slide = has_vel and 1.35 or 0.0

    reg.alive_count = math.max(0, reg.alive_count - 1)
    reg.casualties  = (reg.casualties or 0) + 1
    reg.morale      = math.max(0.0, reg.morale - (s.is_commander and 18.0 or 2.6))
    if killer_reg then
        killer_reg.kills = (killer_reg.kills or 0) + 1
    end

    if s.entity then
        engine.entity.set_hit_flash(s.entity, 0.0)
        engine.entity.set_flags(s.entity, 1)
        engine.entity.set_tint(s.entity, { 148, 142, 136, 255 })
        local y = engine.terrain.is_loaded() and engine.terrain.get_height(s.x, s.z) or s.y
        engine.entity.set_position(s.entity, s.x, y + (s.air_y or 0.0) + 0.02, s.z)
        M.set_soldier_anim(reg, s, "death", true)
    end

    if reg.alive_count == 0 then
        reg.selected        = false
        reg.attack_target   = nil
        reg.engaged_with    = nil
        reg.charging        = false
        reg.charge_momentum = 0.0
        reg.order.active    = false
        if reg.banner_entity then
            engine.entity.set_rotation(reg.banner_entity, 76.0, reg.yaw_deg, 18.0)
            engine.entity.set_wind_sway(reg.banner_entity, 0.0)
        end
    end
end

function M.damage_soldier(reg, s, dmg, attacker_reg, flash_col)
    if not s or not s.alive or dmg <= 0.0 then return false end
    s.hp = s.hp - dmg
    s.hit_flash = 0.16
    if s.entity then
        engine.entity.set_hit_flash(s.entity, 0.85, flash_col or { 1.0, 0.90, 0.65 })
    end
    if s.hp <= 0.0 then
        M.kill_soldier(reg, s, attacker_reg)
        return true
    end
    return false
end

local function clamp_to_bounds(x, z, bounds)
    local min_x = bounds and bounds.min_x or -(tuning.battlefield.size_x * 0.5 - 6.0)
    local max_x = bounds and bounds.max_x or  (tuning.battlefield.size_x * 0.5 - 6.0)
    local min_z = bounds and bounds.min_z or -(tuning.battlefield.size_z * 0.5 - 6.0)
    local max_z = bounds and bounds.max_z or  (tuning.battlefield.size_z * 0.5 - 6.0)
    return math.max(min_x, math.min(max_x, x)), math.max(min_z, math.min(max_z, z))
end

function M.deploy_instant(reg, cx, cz, yaw_deg, cols, deploy_bounds)
    if not reg or reg.alive_count <= 0 then return end
    cx, cz = clamp_to_bounds(cx, cz, deploy_bounds)

    local arch = reg.arch
    local desired_cols = math.max(1, math.min(reg.alive_count, math.floor((cols or reg.cols) + 0.5)))
    local slots, rows, used_cols = M.compute_slots(
        cx, cz, yaw_deg, reg.alive_count, desired_cols,
        arch.spacing_x, arch.spacing_z, arch.jitter
    )

    local has_terrain = engine.terrain.is_loaded()
    local slot_i = 1
    for i, s in ipairs(reg.soldiers) do
        if s.alive then
            local sl = slots[slot_i]
            if sl then
                s.x = sl.x; s.z = sl.z
                s.y = has_terrain and engine.terrain.get_height(s.x, s.z) or 0.0
                s.yaw_deg    = yaw_deg + math.sin(i * 11.7) * 3.5
                s.target_x   = s.x; s.target_z = s.z; s.target_yaw = s.yaw_deg
                s.step_delay = 0.0; s.moving   = false; s.in_melee = false
                s.imp_vx = 0.0; s.imp_vy = 0.0; s.imp_vz = 0.0; s.air_y = 0.0; s.knocked_t = 0.0
                if s.entity then
                    engine.entity.set_position(s.entity, s.x, s.y, s.z)
                    engine.entity.set_rotation(s.entity, 0.0, s.yaw_deg, 0.0)
                end
                M.set_soldier_anim(reg, s, "idle")
            end
            slot_i = slot_i + 1
        end
    end

    reg.x = cx; reg.z = cz
    reg.y = has_terrain and engine.terrain.get_height(cx, cz) or 0.0
    reg.yaw_deg = yaw_deg
    reg.cols    = used_cols
    reg.rows    = rows
    reg.half_w  = (used_cols * arch.spacing_x) * 0.5 + 0.7
    reg.half_d  = (rows * arch.spacing_z) * 0.5 + 0.7
    reg.radius  = math.sqrt(reg.half_w * reg.half_w + reg.half_d * reg.half_d)
    reg.order.active    = false
    reg.order.slots     = nil
    reg.attack_target   = nil
    reg.charging        = false
    reg.charge_momentum = 0.0

    if reg.banner_entity then
        local rad = math.rad(yaw_deg)
        reg.banner_x = cx - math.sin(rad) * ((rows * 0.5 + 0.45) * arch.spacing_z)
        reg.banner_z = cz - math.cos(rad) * ((rows * 0.5 + 0.45) * arch.spacing_z)
        local by = has_terrain and engine.terrain.get_height(reg.banner_x, reg.banner_z) or 0.0
        engine.entity.set_position(reg.banner_entity, reg.banner_x, by, reg.banner_z)
        engine.entity.set_rotation(reg.banner_entity, 0.0, yaw_deg, 0.0)
    end
end

function M.issue_move_order(reg, cx, cz, yaw_deg, cols, run, keep_attack_target)
    if not reg or reg.alive_count <= 0 then return end

    if not keep_attack_target then
        reg.attack_target   = nil
        reg.engaged_with    = nil
        reg.charging        = false
        reg.charge_momentum = 0.0
    end

    cx, cz = clamp_to_bounds(cx, cz, nil)
    local arch = reg.arch
    local desired_cols = math.max(1, math.min(reg.alive_count, math.floor((cols or reg.cols) + 0.5)))
    local slots, rows, used_cols = M.compute_slots(
        cx, cz, yaw_deg, reg.alive_count, desired_cols,
        arch.spacing_x, arch.spacing_z, arch.jitter
    )

    local living = {}
    for _, s in ipairs(reg.soldiers) do
        if s.alive then living[#living + 1] = s end
    end

    local assign = assign_non_crossing_slots(living, slots)
    for i, s in ipairs(living) do
        local sl = slots[assign[i]]
        if sl then
            s.target_x   = sl.x
            s.target_z   = sl.z
            s.target_yaw = yaw_deg + math.sin(i * 11.7) * 3.5
            local already_moving = s.moving
            s.step_delay = (already_moving or reg.charging) and 0.0 or (sl.row * 0.08 + (sl.col % 3) * 0.025)
            s.moving     = true
            if not keep_attack_target then
                s.in_melee = false
            end
        end
    end

    reg.cols   = used_cols
    reg.rows   = rows
    reg.half_w = (used_cols * arch.spacing_x) * 0.5 + 0.7
    reg.half_d = (rows * arch.spacing_z) * 0.5 + 0.7
    reg.radius = math.sqrt(reg.half_w * reg.half_w + reg.half_d * reg.half_d)

    local use_run = (run ~= nil) and run or reg.stance_run
    reg.stance_run = use_run

    reg.order = {
        active  = true,
        type    = "move",
        x       = cx,
        z       = cz,
        yaw_deg = yaw_deg,
        cols    = used_cols,
        run     = use_run,
        slots   = slots,
    }
end

function M.issue_attack_order(reg, target_reg, charge)
    if not reg or reg.alive_count <= 0 or not target_reg or target_reg.alive_count <= 0 then return end
    reg.attack_target = target_reg
    reg.pursuit_timer = 0.0
    if charge ~= nil then
        reg.stance_run = charge and true or false
    end

    local dx, dz = target_reg.x - reg.x, target_reg.z - reg.z
    local dist = math.max(0.01, math.sqrt(dx * dx + dz * dz))
    local yaw  = math.deg(math.atan(dx, dz))

    if reg.archetype == "archer" then
        if dist <= (reg.arch.range or 34.0) * 0.96 then
            M.issue_move_order(reg, reg.x, reg.z, yaw, reg.cols, reg.stance_run, true)
        else
            local approach = dist - ((reg.arch.range or 34.0) * 0.85)
            M.issue_move_order(reg, reg.x + (dx / dist) * approach, reg.z + (dz / dist) * approach, yaw, reg.cols, reg.stance_run, true)
        end
    else
        M.issue_move_order(reg, target_reg.x, target_reg.z, yaw, reg.cols, reg.stance_run, true)
    end
end

function M.set_run_stance(reg, enabled)
    if not reg then return end
    reg.stance_run = enabled and true or false
    if reg.order and reg.order.active then
        reg.order.run = reg.stance_run
    end
end

function M.halt(reg)
    if not reg then return end
    reg.order.active    = false
    reg.order.type      = "idle"
    reg.order.slots     = nil
    reg.attack_target   = nil
    reg.engaged_with    = nil
    reg.charging        = false
    reg.charge_momentum = 0.0
    for _, s in ipairs(reg.soldiers) do
        if s.alive then
            s.target_x   = s.x
            s.target_z   = s.z
            s.target_yaw = s.yaw_deg
            s.step_delay = 0.0
            s.moving     = false
            s.in_melee   = false
            M.set_soldier_anim(reg, s, "idle")
        end
    end
end

local function step_soldier_impulse(s, dt, has_terrain)
    local vx = s.imp_vx or 0.0
    local vz = s.imp_vz or 0.0
    local vy = s.imp_vy or 0.0
    local ay = s.air_y  or 0.0

    if math.abs(vx) <= 0.04 and math.abs(vz) <= 0.04 and ay <= 0.001 and vy <= 0.001 then
        s.imp_vx, s.imp_vy, s.imp_vz, s.air_y = 0.0, 0.0, 0.0, 0.0
        return false
    end

    local nx, nz = clamp_to_bounds(s.x + vx * dt, s.z + vz * dt, nil)
    s.x, s.z = nx, nz
    local ground_y = has_terrain and engine.terrain.get_height(s.x, s.z) or 0.0
    s.y = ground_y

    local was_air = (ay > 0.02 or vy > 0.05)
    if was_air then
        vy = vy - KNOCK_GRAVITY * dt
        ay = ay + vy * dt
        if ay <= 0.0 then
            ay = 0.0
            vy = 0.0
            if math.abs(vx) + math.abs(vz) > 4.5 then
                engine.particles.spawn_smoke(s.x, ground_y + 0.12, s.z, 0.45, { 188, 178, 152, 145 })
            end
        end
    end

    local drag = (ay > 0.01) and math.exp(-1.6 * dt) or math.exp(-8.5 * dt)
    s.imp_vx = vx * drag
    s.imp_vz = vz * drag
    s.imp_vy = vy
    s.air_y  = ay

    if s.entity then
        local pitch = s.alive and (-math.min(46.0, ay * 26.0)) or 0.0
        engine.entity.set_position(s.entity, s.x, ground_y + ay + (s.alive and 0.0 or 0.02), s.z)
        engine.entity.set_rotation(s.entity, pitch, s.yaw_deg, 0.0)
    end
    return true
end

-- Fast 2D spatial-hash PBD hard-body collision pass across ALL living soldiers (allies + enemies)
-- Guarantees zero mesh intersection while respecting mass (heavy cavalry physically part infantry!)
local function resolve_all_soldier_collisions(regiments, has_terrain)
    local all_s    = {}
    local all_r    = {}
    local all_invm = {}
    local all_reg  = {}
    local moved    = {}
    local n = 0

    for _, reg in ipairs(regiments) do
        if reg.alive_count > 0 then
            local rad = (reg.arch and reg.arch.body_radius) or 0.54
            local m   = (reg.braced and reg.arch.braced_mass) or (reg.arch.mass or 1.2)
            -- Charging units gain modest kinetic mass (bowls through infantry without tossing fellow cavalry)
            local charge_mass_mult = (reg.archetype == "cavalry" or reg.archetype == "general") and 0.35 or 0.65
            if reg.charging then
                m = m * (1.0 + (reg.charge_momentum or 0.0) * charge_mass_mult)
            end
            local invm = 1.0 / math.max(0.25, m)

            for _, s in ipairs(reg.soldiers) do
                -- Skip airborne flying bodies until they descend back near ground height
                if s.alive and (s.air_y or 0.0) <= 0.65 then
                    n = n + 1
                    all_s[n]    = s
                    all_r[n]    = rad
                    all_invm[n] = invm
                    all_reg[n]  = reg
                    moved[n]    = false
                end
            end
        end
    end
    if n < 2 then return end

    local inv_cell = 1.0 / HASH_CELL_SIZE

    for _ = 1, 2 do
        local grid = {}
        for i = 1, n do
            local s  = all_s[i]
            local cx = math.floor(s.x * inv_cell)
            local cz = math.floor(s.z * inv_cell)
            local key = cx * 4096 + cz
            local cell = grid[key]
            if not cell then
                cell = { i }
                grid[key] = cell
            else
                cell[#cell + 1] = i
            end
        end

        for i = 1, n do
            local si = all_s[i]
            local ri = all_r[i]
            local wi = all_invm[i]
            local cx = math.floor(si.x * inv_cell)
            local cz = math.floor(si.z * inv_cell)

            for ox = -1, 1 do
                local base_k = (cx + ox) * 4096
                for oz = -1, 1 do
                    local cell = grid[base_k + (cz + oz)]
                    if cell then
                        for k = 1, #cell do
                            local j = cell[k]
                            if j > i then
                                local sj = all_s[j]
                                local min_d = ri + all_r[j]
                                local dx = sj.x - si.x
                                local dz = sj.z - si.z
                                local d2 = dx * dx + dz * dz

                                if d2 < (min_d * min_d) then
                                    local nx, nz, pen
                                    if d2 > 0.00001 then
                                        local d = math.sqrt(d2)
                                        nx  = dx / d
                                        nz  = dz / d
                                        pen = min_d - d
                                    else
                                        local ang = (i * 1.618 + j * 0.73)
                                        nx  = math.cos(ang)
                                        nz  = math.sin(ang)
                                        pen = min_d * 0.5
                                    end

                                    local wj = all_invm[j]
                                    local wsum = wi + wj
                                    -- Slightly firm relaxation (0.85) resolves overlaps cleanly without explosive bounce
                                    local corr = (pen * 0.85) / wsum
                                    local pi = corr * wi
                                    local pj = corr * wj

                                    si.x = si.x - nx * pi
                                    si.z = si.z - nz * pi
                                    sj.x = sj.x + nx * pj
                                    sj.z = sj.z + nz * pj
                                    moved[i] = true
                                    moved[j] = true
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    -- Clamp to playable valley & sync final grounded positions to GPU entities
    for i = 1, n do
        if moved[i] then
            local s = all_s[i]
            s.x, s.z = clamp_to_bounds(s.x, s.z, nil)
            s.y = has_terrain and engine.terrain.get_height(s.x, s.z) or 0.0
            if s.entity then
                engine.entity.set_position(s.entity, s.x, s.y + (s.air_y or 0.0), s.z)
            end
        end
    end
end

function M.update_all(regiments, dt)
    if dt <= 0.0 then return end
    global_anim_clock = global_anim_clock + dt
    if global_step_sfx_cd > 0.0 then
        global_step_sfx_cd = global_step_sfx_cd - dt
    end

    local has_terrain = engine.terrain.is_loaded()

    for _, reg in ipairs(regiments) do
        -- Let recently killed soldiers launched by cavalry finish their airborne tumble onto the grass
        for _, s in ipairs(reg.soldiers) do
            if (not s.alive) and (s.corpse_slide or 0.0) > 0.0 then
                s.corpse_slide = math.max(0.0, s.corpse_slide - dt)
                if not step_soldier_impulse(s, dt, has_terrain) then
                    s.corpse_slide = 0.0
                end
            end
        end

        if reg.alive_count > 0 then
            if reg.charge_timer > 0.0 then
                reg.charge_timer = math.max(0.0, reg.charge_timer - dt)
            end
            if reg.skirmish_cd > 0.0 then
                reg.skirmish_cd = math.max(0.0, reg.skirmish_cd - dt)
            end
            if reg.abilities then
                for _, ab in ipairs(reg.abilities) do
                    if ab.timer > 0.0 then
                        ab.timer = math.max(0.0, ab.timer - dt)
                    end
                end
            end

            local arch      = reg.arch
            local is_charge = reg.charging
            local is_run    = is_charge or reg.stance_run or (reg.order and reg.order.active and reg.order.run)
            local max_speed = is_charge and (arch.charge_speed or arch.run_speed)
                           or (is_run and arch.run_speed or arch.walk_speed)
            local turn_rate = arch.turn_rate_deg or 200.0
            local sep_r     = arch.sep_radius or 0.72
            local sep_d     = sep_r * 2.0
            local sep_d2    = sep_d * sep_d

            local living = {}
            for _, s in ipairs(reg.soldiers) do
                if s.alive then living[#living + 1] = s end
            end

            local moving_n = 0
            local ln = #living

            for i = 1, ln do
                local s = living[i]

                if s.hit_flash > 0.0 then
                    s.hit_flash = s.hit_flash - dt
                    if s.hit_flash <= 0.0 then
                        s.hit_flash = 0.0
                        if s.entity then engine.entity.set_hit_flash(s.entity, 0.0) end
                    end
                end
                if s.anim_lock > 0.0 then s.anim_lock = math.max(0.0, s.anim_lock - dt) end
                if s.slam_cd   > 0.0 then s.slam_cd   = math.max(0.0, s.slam_cd   - dt) end
                if s.knocked_t > 0.0 then s.knocked_t = math.max(0.0, s.knocked_t - dt) end

                local moved_by_imp = step_soldier_impulse(s, dt, has_terrain)

                if (not s.in_melee) and (s.knocked_t <= 0.0) and (not moved_by_imp) then
                    local dx = s.target_x - s.x
                    local dz = s.target_z - s.z
                    local dist2 = dx * dx + dz * dz

                    if dist2 > 0.04 then
                        moving_n = moving_n + 1
                        s.moving = true
                        if s.step_delay > 0.0 then
                            s.step_delay = s.step_delay - dt
                            if s.anim_lock <= 0.0 then M.set_soldier_anim(reg, s, "idle") end
                        else
                            local dist = math.sqrt(dist2)
                            local des_vx = (dx / dist) * max_speed
                            local des_vz = (dz / dist) * max_speed

                            local rep_x, rep_z = 0.0, 0.0
                            for j = 1, ln do
                                if j ~= i then
                                    local o = living[j]
                                    local ox = s.x - o.x
                                    local oz = s.z - o.z
                                    local od2 = ox * ox + oz * oz
                                    if od2 > 0.0001 and od2 < sep_d2 then
                                        local od = math.sqrt(od2)
                                        local push = ((sep_d - od) / sep_d) * max_speed * 0.90
                                        rep_x = rep_x + (ox / od) * push
                                        rep_z = rep_z + (oz / od) * push
                                    end
                                end
                            end

                            local vx = des_vx + rep_x
                            local vz = des_vz + rep_z
                            local spd = math.sqrt(vx * vx + vz * vz)
                            if spd > max_speed then
                                vx = (vx / spd) * max_speed
                                vz = (vz / spd) * max_speed
                                spd = max_speed
                            end

                            local move_yaw = math.deg(math.atan(vx, vz))
                            s.yaw_deg = M.step_angle_deg(s.yaw_deg, move_yaw, turn_rate * dt)

                            local ang_err = math.abs(M.wrap_angle_deg(move_yaw - s.yaw_deg))
                            local turn_factor = (ang_err > 65.0) and 0.55 or 1.0
                            local step_scale = math.min(1.0, dist / math.max(0.001, spd * dt)) * turn_factor

                            s.x = s.x + vx * dt * step_scale
                            s.z = s.z + vz * dt * step_scale
                            s.y = has_terrain and engine.terrain.get_height(s.x, s.z) or 0.0

                            if s.entity then
                                engine.entity.set_position(s.entity, s.x, s.y, s.z)
                                engine.entity.set_rotation(s.entity, 0.0, s.yaw_deg, 0.0)
                            end
                            if s.anim_lock <= 0.0 then
                                M.set_soldier_anim(reg, s, is_run and "run" or "walk")
                            end
                        end
                    else
                        if s.moving then
                            s.x = s.target_x
                            s.z = s.target_z
                            s.y = has_terrain and engine.terrain.get_height(s.x, s.z) or 0.0
                            s.moving = false
                        end
                        local prev_yaw = s.yaw_deg
                        s.yaw_deg = M.step_angle_deg(s.yaw_deg, s.target_yaw, turn_rate * dt)
                        if s.entity and math.abs(s.yaw_deg - prev_yaw) > 0.05 then
                            engine.entity.set_position(s.entity, s.x, s.y, s.z)
                            engine.entity.set_rotation(s.entity, 0.0, s.yaw_deg, 0.0)
                        end
                        if s.anim_lock <= 0.0 then
                            M.set_soldier_anim(reg, s, "idle")
                        end
                    end
                end
            end

            reg.alive_count  = ln
            reg.moving_count = moving_n
            reg.braced       = (reg.archetype == "spearman" and moving_n <= 2 and not reg.routing and not reg.charging)
        end
    end

    -- Global hard-body collision resolution across ALL regiments (zero overlapping / clipping!)
    resolve_all_soldier_collisions(regiments, has_terrain)

    -- Refresh regiment centroids, banners, dust plumes & march/gallop SFX from final resolved positions
    for _, reg in ipairs(regiments) do
        if reg.alive_count > 0 then
            local arch      = reg.arch
            local is_charge = reg.charging
            local is_run    = is_charge or reg.stance_run or (reg.order and reg.order.active and reg.order.run)

            local sum_x, sum_z, ln = 0.0, 0.0, 0
            local living = {}
            for _, s in ipairs(reg.soldiers) do
                if s.alive then
                    ln = ln + 1
                    living[ln] = s
                    sum_x = sum_x + s.x
                    sum_z = sum_z + s.z
                end
            end
            reg.alive_count = ln

            if ln > 0 then
                reg.x = sum_x / ln
                reg.z = sum_z / ln
                reg.y = has_terrain and engine.terrain.get_height(reg.x, reg.z) or 0.0

                if reg.order and reg.order.active then
                    reg.yaw_deg = M.step_angle_deg(reg.yaw_deg, reg.order.yaw_deg, 130.0 * dt)
                    if reg.moving_count == 0 and not reg.engaged_with then
                        reg.yaw_deg         = reg.order.yaw_deg
                        reg.order.active    = false
                        reg.order.type      = "idle"
                        reg.order.slots     = nil
                        reg.charging        = false
                        reg.charge_momentum = 0.0
                    end
                end

                if reg.banner_entity then
                    local rad = math.rad(reg.yaw_deg)
                    local want_bx = reg.x - math.sin(rad) * ((reg.rows * 0.5 + 0.45) * arch.spacing_z)
                    local want_bz = reg.z - math.cos(rad) * ((reg.rows * 0.5 + 0.45) * arch.spacing_z)
                    local alpha = math.min(1.0, dt * 6.0)
                    reg.banner_x = reg.banner_x + (want_bx - reg.banner_x) * alpha
                    reg.banner_z = reg.banner_z + (want_bz - reg.banner_z) * alpha
                    local by = has_terrain and engine.terrain.get_height(reg.banner_x, reg.banner_z) or 0.0
                    engine.entity.set_position(reg.banner_entity, reg.banner_x, by, reg.banner_z)
                    engine.entity.set_rotation(reg.banner_entity, 0.0, reg.yaw_deg, 0.0)
                end

                if reg.moving_count >= 2 then
                    local is_cav = (reg.archetype == "cavalry" or reg.archetype == "general")
                    reg.dust_timer = reg.dust_timer - dt
                    if reg.dust_timer <= 0.0 then
                        reg.dust_timer = is_charge and (is_cav and 0.07 or 0.14)
                                      or (is_cav and (is_run and 0.14 or 0.28) or (is_run and 0.26 or 0.55))
                        if is_cav or is_run or is_charge then
                            local pick = living[math.random(1, ln)]
                            if pick and pick.moving then
                                engine.particles.spawn_smoke(
                                    pick.x, pick.y + 0.15, pick.z,
                                    is_cav and (is_charge and 0.90 or 0.65) or (is_charge and 0.55 or 0.40),
                                    { 196, 184, 158, is_charge and 160 or 125 }
                                )
                            end
                        end
                    end

                    reg.step_sfx_timer = reg.step_sfx_timer - dt
                    if reg.step_sfx_timer <= 0.0 and global_step_sfx_cd <= 0.0 then
                        reg.step_sfx_timer = is_charge and (is_cav and 0.28 or 0.34)
                                          or (is_cav and (is_run and 0.42 or 0.68) or (is_run and 0.46 or 0.72))
                        global_step_sfx_cd = 0.16
                        sfx.play_pool_3d(
                            is_cav and "gallop" or "march_grass",
                            reg.x, reg.y, reg.z,
                            is_cav and (is_charge and 0.62 or 0.42) or (is_charge and 0.40 or 0.26)
                        )
                    end
                end
            end
        end
    end
end

function M.get_hp_ratio(reg)
    if reg.max_count <= 0 then return 0.0 end
    local sum = 0.0
    for _, s in ipairs(reg.soldiers) do
        if s.alive then sum = sum + s.hp end
    end
    return math.max(0.0, math.min(1.0, sum / (reg.max_count * reg.arch.hp)))
end

function M.draw_tactical_overlays(regiments, tactical_peek, birdseye_mode)
    for _, reg in ipairs(regiments) do
        if reg.alive_count > 0 then
            local show = reg.selected or reg.hovered or tactical_peek or birdseye_mode
            if show then
                local ring_col = reg.is_player and tuning.colors.select_ring or tuning.colors.enemy_ring
                local fill_col = reg.is_player and { 104, 240, 138, 44 } or { 232, 82, 74, 38 }
                if reg.is_general and reg.is_player then
                    ring_col = tuning.colors.gold
                    fill_col = { 244, 206, 88, 50 }
                elseif not reg.selected and reg.hovered and reg.is_player then
                    ring_col = tuning.colors.hover_ring
                    fill_col = { 248, 224, 118, 36 }
                elseif not reg.selected and not reg.hovered and (tactical_peek or birdseye_mode) then
                    ring_col = reg.is_player and { 92, 178, 250, 210 } or { 232, 86, 78, 205 }
                    fill_col = reg.is_player and { 72, 152, 240, 48 } or { 224, 68, 62, 46 }
                end

                if birdseye_mode and not reg.selected and not reg.hovered then
                    local rad = math.rad(reg.yaw_deg)
                    local fx, fz = math.sin(rad), math.cos(rad)
                    local rx, rz = math.cos(rad), -math.sin(rad)
                    local hw, hd = reg.half_w, reg.half_d
                    local c1 = { reg.x - rx * hw + fx * hd, reg.z - rz * hw + fz * hd }
                    local c2 = { reg.x + rx * hw + fx * hd, reg.z + rz * hw + fz * hd }
                    local c3 = { reg.x + rx * hw - fx * hd, reg.z + rz * hw - fz * hd }
                    local c4 = { reg.x - rx * hw - fx * hd, reg.z - rz * hw - fz * hd }
                    engine.tactical.polyline({ c1, c2, c3, c4, c1 }, { width = 0.42, color = ring_col })
                else
                    local is_cav = (reg.archetype == "cavalry" or reg.archetype == "general")
                    local soldier_r  = is_cav and 0.90 or 0.52
                    local ring_thick = reg.selected and 0.12 or 0.08
                    for _, s in ipairs(reg.soldiers) do
                        if s.alive then
                            engine.tactical.ring(s.x, s.z, soldier_r, {
                                thickness  = ring_thick,
                                color      = ring_col,
                                fill_color = fill_col,
                                segments   = 12,
                            })
                        end
                    end
                end

                if reg.braced and (reg.selected or tactical_peek) then
                    local rad = math.rad(reg.yaw_deg)
                    local fx, fz = math.sin(rad), math.cos(rad)
                    local rx, rz = math.cos(rad), -math.sin(rad)
                    local front = reg.half_d + 0.15
                    local hw = reg.half_w * 0.92
                    engine.tactical.line(
                        reg.x - rx * hw + fx * front, reg.z - rz * hw + fz * front,
                        reg.x + rx * hw + fx * front, reg.z + rz * hw + fz * front,
                        { width = 0.36, color = { 128, 224, 248, 225 } }
                    )
                end

                if reg.is_general and reg.aura_radius > 0.0 and (reg.selected or tactical_peek or birdseye_mode) then
                    engine.tactical.ring(reg.x, reg.z, reg.aura_radius, {
                        thickness  = 0.24,
                        color      = tuning.colors.general_aura,
                        fill_color = { 244, 206, 88, 16 },
                        dashed     = true,
                        segments   = 44,
                    })
                end

                local rad = math.rad(reg.yaw_deg)
                local fx, fz = math.sin(rad), math.cos(rad)
                local front = reg.half_d + 0.35
                engine.tactical.arrow(
                    reg.x + fx * front,         reg.z + fz * front,
                    reg.x + fx * (front + 2.4), reg.z + fz * (front + 2.4),
                    { width = 0.26, head_width = 0.92, head_length = 1.10, color = ring_col }
                )

                if reg.attack_target and reg.attack_target.alive_count > 0 then
                    local atk_col = reg.charging and { 255, 138, 52, 245 }
                                 or ((reg.archetype == "archer") and { 248, 198, 72, 235 } or { 242, 74, 68, 235 })
                    engine.tactical.arrow(reg.x, reg.z, reg.attack_target.x, reg.attack_target.z, {
                        width       = reg.charging and 0.44 or 0.34,
                        head_width  = reg.charging and 1.35 or 1.15,
                        head_length = reg.charging and 1.55 or 1.35,
                        color       = atk_col,
                        dashed      = (reg.archetype == "archer"),
                        dash_length = 1.4,
                    })
                elseif reg.order and reg.order.active then
                    local order_col = reg.order.run and { 248, 178, 72, 225 } or { 112, 238, 148, 215 }
                    engine.tactical.arrow(reg.x, reg.z, reg.order.x, reg.order.z, {
                        width       = 0.30,
                        head_width  = 0.98,
                        head_length = 1.20,
                        color       = order_col,
                        dashed      = true,
                        dash_length = 1.35,
                    })
                    if reg.order.slots and not birdseye_mode then
                        local pip_r = (reg.archetype == "cavalry" or reg.archetype == "general") and 0.44 or 0.28
                        for _, sl in ipairs(reg.order.slots) do
                            engine.tactical.dot(sl.x, sl.z, pip_r, {
                                color        = { order_col[1], order_col[2], order_col[3], 130 },
                                border_color = { 255, 250, 220, 145 },
                                segments     = 8,
                            })
                        end
                    end
                end

                if reg.archetype == "archer" and (reg.selected or tactical_peek) then
                    engine.tactical.arc(
                        reg.x, reg.z,
                        reg.arch.min_range or 4.5,
                        reg.arch.range or 34.0,
                        reg.yaw_deg,
                        reg.arch.arc_sweep_deg or 74.0,
                        {
                            thickness  = 0.16,
                            color      = tuning.colors.arc_stroke,
                            fill_color = tuning.colors.arc_fill,
                        }
                    )
                end
            end
        end
    end
end

function M.draw_floating_banners(regiments)
    local ui_scale = engine.ui.scale()
    if ui_scale <= 0.001 then ui_scale = 1.0 end
    local vw, vh = engine.ui.virtual_size()

    for _, reg in ipairs(regiments) do
        if reg.alive_count > 0 then
            local vis, sx, sy = engine.camera.world_to_screen(reg.x, reg.y + 3.4, reg.z)
            if vis then
                local vx = sx / ui_scale
                local vy = sy / ui_scale
                if vx > -60 and vx < vw + 60 and vy > -40 and vy < vh + 40 then
                    local bw = reg.is_general and 92 or 78
                    local bh = 30
                    local rect = { x = vx - bw * 0.5, y = vy - bh, w = bw, h = bh }
                    local tint = reg.is_player
                        and (reg.selected and { 255, 232, 148, 255 }
                             or (reg.is_general and { 248, 220, 138, 245 } or { 190, 218, 255, 235 }))
                        or  (reg.is_general and { 255, 196, 138, 245 } or { 255, 172, 168, 235 })

                    engine.ui.panel(rect, { tint = tint })

                    local portrait = ui_skin.get_icon(reg.arch.portrait_key)
                    if portrait then
                        engine.ui.image(portrait, { x = rect.x + 5, y = rect.y + 4, w = 18, h = 22 }, { 255, 255, 255, 255 })
                    end

                    local count_str = tostring(reg.alive_count)
                    if reg.is_general then
                        count_str = "GEN " .. count_str
                    elseif reg.control_group and reg.is_player then
                        count_str = "[" .. reg.control_group .. "] " .. count_str
                    end
                    local lbl_col = reg.charging and { 255, 168, 72, 255 }
                                 or (reg.engaged_with and { 255, 135, 105, 255 }
                                 or (reg.is_general and tuning.colors.gold or tuning.colors.parchment))
                    engine.ui.label(count_str, rect.x + 27, rect.y + 4, 12, lbl_col, "left", ui_skin.fonts.header)

                    local hp_ratio = M.get_hp_ratio(reg)
                    local bar_col = reg.is_player and tuning.colors.hp_green or tuning.colors.enemy_primary
                    engine.ui.progress_bar({ x = rect.x + 26, y = rect.y + 19, w = bw - 32, h = 6 }, hp_ratio, {
                        fill_color = bar_col,
                    })
                end
            end
        end
    end
end

return M