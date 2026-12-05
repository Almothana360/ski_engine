#Requires -Version 5.1
<#
.SYNOPSIS
  Phase 3C - Melee Clash, Spear Bracing vs Cavalry Shock, Persistent Fallen Bodies (T05)
  and Archers, Parabolic 3D Arrow Volleys, Air Trails, Stuck Arrows & Skirmish Mode (T06).
.DESCRIPTION
  Pure ASCII, UTF-8 (no BOM), idempotent. Supports optional -GameRoot override.
#>
param(
    [string] $GameRoot = ""
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

function Resolve-OptPath([string]$Val, [string]$DefaultPath) {
    if ([string]::IsNullOrWhiteSpace($Val)) { return $DefaultPath }
    if (Test-Path $Val) { return (Resolve-Path $Val).Path }
    if ([System.IO.Path]::IsPathRooted($Val)) { return $Val }
    return [System.IO.Path]::GetFullPath((Join-Path (Get-Location).Path $Val))
}

$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
if (-not (Test-Path (Join-Path $RepoRoot "CMakeLists.txt"))) {
    throw "Expected ski_engine repo root at '$RepoRoot'."
}

$GameRoot  = Resolve-OptPath $GameRoot (Join-Path $RepoRoot "games\ski_total_war")
$Utf8NoBom = New-Object System.Text.UTF8Encoding($false)

function Write-GameFile {
    param(
        [Parameter(Mandatory)] [string] $RelPath,
        [Parameter(Mandatory)] [string] $Content
    )
    $full = Join-Path $GameRoot $RelPath
    $dir  = Split-Path -Parent $full
    if (-not (Test-Path $dir)) {
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
    }
    $norm = ($Content -replace "`r`n", "`n").TrimStart("`n")
    [System.IO.File]::WriteAllText($full, $norm, $Utf8NoBom)
    Write-Host "  [WRITE] games/ski_total_war/$RelPath" -ForegroundColor Cyan
}

Write-Host "=== Phase 3C: Melee Clash, Cavalry Charge, Archers & Parabolic Volleys (T05 + T06) ===" -ForegroundColor Yellow

# =============================================================================
# 1. shared/regiment.lua (adds combat hooks, hit-flash, spear bracing, persistent fallen bodies)
# =============================================================================
Write-GameFile -RelPath "shared/regiment.lua" -Content @'
-- Production Regiment & Soldier Module (Phase 3C Combat-Ready)
-- Features: 2-opt non-crossing slot matching, pairwise separation, 4-bucket GPU pose sharing,
-- General's Guard & aura, hit-flash decay, spear bracing, attack-order arrows & persistent fallen bodies.
local manifest = require("shared.assets_manifest")
local clips    = require("shared.anim_clips")
local tuning   = require("shared.tuning")
local ui_skin  = require("shared.ui_skin")
local sfx      = require("shared.sfx")

local M = {}

local next_regiment_id   = 1
local global_anim_clock  = 0.0
local global_step_sfx_cd = 0.0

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

-- 2-opt minimum squared-distance slot matching (eliminates cross-through blobbing on 180-deg turns)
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

-- Persistent fallen body on terrain (plays death clip once, drops outline/shadow so living men stay crisp)
function M.kill_soldier(reg, s, killer_reg)
    if not s or not s.alive then return end
    s.alive      = false
    s.hp         = 0.0
    s.moving     = false
    s.in_melee   = false
    s.hit_flash  = 0.0

    reg.alive_count = math.max(0, reg.alive_count - 1)
    reg.casualties  = (reg.casualties or 0) + 1
    reg.morale      = math.max(0.0, reg.morale - (s.is_commander and 18.0 or 2.6))
    if killer_reg then
        killer_reg.kills = (killer_reg.kills or 0) + 1
    end

    if s.entity then
        engine.entity.set_hit_flash(s.entity, 0.0)
        -- Bit 1 = SKI_ENTITY_VISIBLE only (drops outline & shadow on corpses for performance + readability)
        engine.entity.set_flags(s.entity, 1)
        engine.entity.set_tint(s.entity, { 148, 142, 136, 255 })
        local y = engine.terrain.is_loaded() and engine.terrain.get_height(s.x, s.z) or s.y
        engine.entity.set_position(s.entity, s.x, y + 0.02, s.z)
        M.set_soldier_anim(reg, s, "death", true)
    end

    if reg.alive_count == 0 then
        reg.selected      = false
        reg.attack_target = nil
        reg.engaged_with  = nil
        reg.order.active  = false
        if reg.banner_entity then
            -- Tip the fallen regiment's banner onto the battlefield ground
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
    reg.order.active  = false
    reg.order.slots   = nil
    reg.attack_target = nil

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
        reg.attack_target = nil
        reg.engaged_with  = nil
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
            s.step_delay = already_moving and 0.0 or (sl.row * 0.08 + (sl.col % 3) * 0.025)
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

    -- Archers pivot toward target and shoot if in range; melee units advance immediately
    if reg.archetype == "archer" then
        local dx, dz = target_reg.x - reg.x, target_reg.z - reg.z
        local dist = math.sqrt(dx * dx + dz * dz)
        local yaw  = math.deg(math.atan(dx, dz))
        if dist <= (reg.arch.range or 34.0) * 0.96 then
            M.issue_move_order(reg, reg.x, reg.z, yaw, reg.cols, reg.stance_run, true)
        else
            local approach = dist - ((reg.arch.range or 34.0) * 0.85)
            M.issue_move_order(reg, reg.x + (dx / dist) * approach, reg.z + (dz / dist) * approach, yaw, reg.cols, reg.stance_run, true)
        end
    else
        local dx, dz = target_reg.x - reg.x, target_reg.z - reg.z
        local yaw = math.deg(math.atan(dx, dz))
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
    reg.order.active  = false
    reg.order.type    = "idle"
    reg.order.slots   = nil
    reg.attack_target = nil
    reg.engaged_with  = nil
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

function M.update_all(regiments, dt)
    if dt <= 0.0 then return end
    global_anim_clock = global_anim_clock + dt
    if global_step_sfx_cd > 0.0 then
        global_step_sfx_cd = global_step_sfx_cd - dt
    end

    local has_terrain = engine.terrain.is_loaded()

    for _, reg in ipairs(regiments) do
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
            local is_run    = reg.stance_run or (reg.order and reg.order.active and reg.order.run)
            local max_speed = is_run and arch.run_speed or arch.walk_speed
            local turn_rate = arch.turn_rate_deg or 200.0
            local sep_r     = arch.sep_radius or 0.72
            local sep_d     = sep_r * 2.0
            local sep_d2    = sep_d * sep_d

            local living = {}
            for _, s in ipairs(reg.soldiers) do
                if s.alive then living[#living + 1] = s end
            end

            local sum_x, sum_z = 0.0, 0.0
            local moving_n = 0
            local ln = #living

            for i = 1, ln do
                local s = living[i]

                -- Decay arcade hit-flash cleanly
                if s.hit_flash > 0.0 then
                    s.hit_flash = s.hit_flash - dt
                    if s.hit_flash <= 0.0 then
                        s.hit_flash = 0.0
                        if s.entity then engine.entity.set_hit_flash(s.entity, 0.0) end
                    end
                end
                if s.anim_lock > 0.0 then
                    s.anim_lock = math.max(0.0, s.anim_lock - dt)
                end

                -- Soldiers actively fighting in melee are moved & animated by shared/combat.lua
                if not s.in_melee then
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
                                        local push = ((sep_d - od) / sep_d) * max_speed * 0.95
                                        rep_x = rep_x + (ox / od) * push
                                        rep_z = rep_z + (oz / od) * push
                                    elseif od2 <= 0.0001 then
                                        rep_x = rep_x + math.cos(i * 2.3) * 1.2
                                        rep_z = rep_z + math.sin(i * 2.3) * 1.2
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
                            local turn_factor = (ang_err > 65.0) and 0.50 or 1.0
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

                sum_x = sum_x + s.x
                sum_z = sum_z + s.z
            end

            reg.alive_count  = ln
            reg.moving_count = moving_n
            reg.braced       = (reg.archetype == "spearman" and moving_n == 0 and not reg.routing and not reg.engaged_with)

            if ln > 0 then
                reg.x = sum_x / ln
                reg.z = sum_z / ln
                reg.y = has_terrain and engine.terrain.get_height(reg.x, reg.z) or 0.0

                if reg.order and reg.order.active then
                    reg.yaw_deg = M.step_angle_deg(reg.yaw_deg, reg.order.yaw_deg, 130.0 * dt)
                    if moving_n == 0 and not reg.engaged_with then
                        reg.yaw_deg      = reg.order.yaw_deg
                        reg.order.active = false
                        reg.order.type   = "idle"
                        reg.order.slots  = nil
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

                if moving_n >= 2 then
                    local is_cav = (reg.archetype == "cavalry" or reg.archetype == "general")
                    reg.dust_timer = reg.dust_timer - dt
                    if reg.dust_timer <= 0.0 then
                        reg.dust_timer = is_cav and (is_run and 0.14 or 0.28) or (is_run and 0.26 or 0.55)
                        if is_cav or is_run then
                            local pick = living[math.random(1, ln)]
                            if pick and pick.moving then
                                engine.particles.spawn_smoke(
                                    pick.x, pick.y + 0.15, pick.z,
                                    is_cav and 0.65 or 0.40,
                                    { 192, 182, 158, 130 }
                                )
                            end
                        end
                    end

                    reg.step_sfx_timer = reg.step_sfx_timer - dt
                    if reg.step_sfx_timer <= 0.0 and global_step_sfx_cd <= 0.0 then
                        reg.step_sfx_timer = is_cav and (is_run and 0.42 or 0.68) or (is_run and 0.46 or 0.72)
                        global_step_sfx_cd = 0.18
                        sfx.play_pool_3d(
                            is_cav and "gallop" or "march_grass",
                            reg.x, reg.y, reg.z,
                            is_cav and 0.42 or 0.26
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

                -- Braced Spear Wall indicator bar along front rank
                if reg.braced and (reg.selected or tactical_peek) then
                    local rad = math.rad(reg.yaw_deg)
                    local fx, fz = math.sin(rad), math.cos(rad)
                    local rx, rz = math.cos(rad), -math.sin(rad)
                    local front = reg.half_d + 0.15
                    local hw = reg.half_w * 0.92
                    engine.tactical.line(
                        reg.x - rx * hw + fx * front, reg.z - rz * hw + fz * front,
                        reg.x + rx * hw + fx * front, reg.z + rz * hw + fz * front,
                        { width = 0.34, color = { 128, 224, 248, 215 } }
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

                -- Crimson Attack / Focus-Fire Order Arrow
                if reg.attack_target and reg.attack_target.alive_count > 0 then
                    local atk_col = (reg.archetype == "archer")
                        and { 248, 198, 72, 235 }
                        or  { 242, 74, 68, 235 }
                    engine.tactical.arrow(reg.x, reg.z, reg.attack_target.x, reg.attack_target.z, {
                        width       = 0.34,
                        head_width  = 1.15,
                        head_length = 1.35,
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
                    local lbl_col = reg.engaged_with and { 255, 165, 115, 255 }
                                 or (reg.is_general and tuning.colors.gold or tuning.colors.parchment)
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
'@

# =============================================================================
# 2. shared/combat.lua (NEW - Front-Rank Melee Pairing, Gap Filling, Spear Bracing & Cavalry Shock)
# =============================================================================
Write-GameFile -RelPath "shared/combat.lua" -Content @'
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
'@

# =============================================================================
# 3. shared/projectiles.lua (NEW - Parabolic 3D Arrows, Air Trails, Stuck Arrows & Archer Volleys)
# =============================================================================
Write-GameFile -RelPath "shared/projectiles.lua" -Content @'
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
'@

# =============================================================================
# 4. shared/orders.lua (adds RMB click enemy -> Attack / Charge / Focus-Fire Order)
# =============================================================================
Write-GameFile -RelPath "shared/orders.lua" -Content @'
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
'@

# =============================================================================
# 5. scenes/tests/t05_melee_cavalry.lua
# =============================================================================
Write-GameFile -RelPath "scenes/tests/t05_melee_cavalry.lua" -Content @'
-- T05: Melee Clash, Spear Wall Bracing vs. Cavalry Shock & Persistent Fallen Bodies
local tuning        = require("shared.tuning")
local ui_skin       = require("shared.ui_skin")
local sfx           = require("shared.sfx")
local battlefield   = require("shared.battlefield")
local regiment      = require("shared.regiment")
local selection     = require("shared.selection")
local orders        = require("shared.orders")
local battle_hud    = require("shared.battle_hud")
local tactical_draw = require("shared.tactical_draw")
local combat        = require("shared.combat")

local scene = {}

function scene:spawn_scenario()
    regiment.reset_ids()
    local regs = {}

    -- Player Forces (South): Center Swords, Left Braced Spears, Right Flanking Knights + General
    local p_units = {
        { archetype = "swordsman", x =   0.0, z =  12.0, yaw_deg = 180, name = "1st Swords",     control_group = 1 },
        { archetype = "spearman",  x = -22.0, z =  13.0, yaw_deg = 180, name = "Iron Pikes",     control_group = 2 },
        { archetype = "cavalry",   x =  26.0, z =  16.0, yaw_deg = 210, name = "Royal Lancers",  control_group = 3 },
        { archetype = "general",   x =  10.0, z =  26.0, yaw_deg = 180, name = "Lord Commander", control_group = 4 },
    }
    for _, d in ipairs(p_units) do
        d.faction = "player"
        regs[#regs + 1] = regiment.spawn(self.models, d)
    end

    -- Enemy Forces (North): Center Guard, Left Charging Riders (aimed at braced spears!), Right Flank Blades
    local e_units = {
        { archetype = "swordsman", x =   0.0, z = -12.0, yaw_deg = 0, name = "Crimson Guard" },
        { archetype = "cavalry",   x = -22.0, z = -22.0, yaw_deg = 0, name = "Black Riders" },
        { archetype = "swordsman", x =  18.0, z = -13.0, yaw_deg = 0, name = "Raider Blades" },
        { archetype = "general",   x =   0.0, z = -28.0, yaw_deg = 0, name = "Enemy Warlord" },
    }
    for _, d in ipairs(e_units) do
        d.faction = "enemy"
        regs[#regs + 1] = regiment.spawn(self.models, d)
    end

    -- Pre-select Royal Lancers so player can immediately execute a flank charge
    regs[3].selected = true
    return regs
end

function scene:trigger_enemy_cav_charge()
    local spears = self.regiments[2]
    local riders = self.regiments[6]
    if spears and riders and spears.alive_count > 0 and riders.alive_count > 0 then
        regiment.issue_attack_order(riders, spears, true)
        sfx.play_horn(0.45)
        self.ord_state.order_status_text = "ENEMY CAVALRY CHARGING BRACED SPEARS!"
        self.ord_state.order_status_time = 2.2
    end
end

function scene:on_enter(params)
    engine.time.set_scale(1.0)
    engine.tactical.clear()
    ui_skin.apply()

    self.headless_smoke = params and params.headless_smoke or false
    self.bf        = battlefield.build({ cam_x = 0.0, cam_z = 4.0, altitude = 34.0 })
    self.models    = regiment.load_scene_models()
    self.regiments = self:spawn_scenario()
    self.sel_state = selection.new()
    self.ord_state = orders.new()
    self.hud       = battle_hud.new()
    self.draw_st   = tactical_draw.new()
    self.combat_st = combat.new()
    self.selected  = selection.get_selected(self.regiments)

    -- Start center infantry clash immediately so combat action begins on entry
    regiment.issue_attack_order(self.regiments[1], self.regiments[5], false)
    regiment.issue_attack_order(self.regiments[5], self.regiments[1], false)

    if self.headless_smoke then
        self:trigger_enemy_cav_charge()
    end

    sfx.start_battlefield_wind()
end

function scene:on_exit()
    engine.tactical.clear()
    sfx.stop_battlefield_wind()
    engine.time.set_scale(1.0)
end

function scene:on_update(dt)
    if self.headless_smoke and _G.SKI_RTS_HEADLESS_SMOKE then
        _G.SKI_RTS_HEADLESS_SMOKE.advance("t05_melee_cavalry")
    end

    if engine.input.is_pressed("esc") then
        if self.draw_st.enabled then
            tactical_draw.set_enabled(self.draw_st, false)
            return
        end
        sfx.play_ui("ui_click")
        engine.scene.load("hub")
        return
    end

    if engine.input.is_pressed("pause")           then battle_hud.toggle_pause(self.hud) end
    if engine.input.is_pressed("toggle_stats")    then self.hud.show_stats_panel = not self.hud.show_stats_panel; sfx.play_ui("ui_switch", 0.45) end
    if engine.input.is_pressed("toggle_birdseye") then battle_hud.toggle_birdseye() end
    if engine.input.is_pressed("toggle_marker")   then tactical_draw.toggle(self.draw_st) end

    local rts   = engine.camera.get_rts()
    local is_be = battlefield.is_birdseye(rts)
    battlefield.update_for_camera(rts)
    sfx.update_wind_for_altitude(rts.zoom_t)

    local hud_blocked = battle_hud.is_mouse_over_hud(self.hud)
    local marker_active = tactical_draw.update(self.draw_st, hud_blocked)
    if marker_active then
        ui_skin.set_cursor("shoot")
        self.selected = selection.get_selected(self.regiments)
    else
        local alt_lock = engine.input.is_down("alt") and (#self.selected > 0)
        if not alt_lock and not self.ord_state.alt_dragging then
            self.selected = selection.update(self.sel_state, self.regiments, hud_blocked)
        else
            self.selected = selection.get_selected(self.regiments)
        end
    end

    orders.update(self.ord_state, self.selected, hud_blocked, nil, self.sel_state.hovered_reg)
    combat.update(self.combat_st, self.regiments, dt)
    regiment.update_all(self.regiments, dt)

    engine.tactical.clear()
    regiment.draw_tactical_overlays(self.regiments, self.sel_state.tactical_peek, is_be)
    orders.draw_ghost_overlays(self.ord_state)
    tactical_draw.draw_overlays(self.draw_st)
end

function scene:on_draw_ui()
    regiment.draw_floating_banners(self.regiments)
    if not self.draw_st.enabled then
        selection.draw_marquee(self.sel_state)
    end

    battle_hud.draw_all(
        self.hud,
        self.regiments,
        self.selected,
        self.sel_state.hovered_reg,
        self.ord_state,
        self.draw_st,
        nil,
        "T05: MELEE & CAVALRY"
    )

    -- Combat event callout banner (Spear Wall Braced / Flank Shock / Charge Impact)
    if self.combat_st.banner_time > 0.0 and self.combat_st.banner_text ~= "" then
        local vw = engine.ui.virtual_size()
        engine.ui.label(self.combat_st.banner_text, vw * 0.5, 108, 18, self.combat_st.banner_color, "center", ui_skin.fonts.title)
    end

    -- Test controls box below top-left badge
    local ctrl = engine.ui.anchor_rect("top_left", 12, 92, 232, 118)
    self.hud.hud_rects[#self.hud.hud_rects + 1] = ctrl
    engine.ui.panel(ctrl)
    if engine.ui.button({ x = ctrl.x + 12, y = ctrl.y + 10, w = 208, h = 28 }, "Trigger Enemy Cav Charge", { font = ui_skin.fonts.header }) then
        self:trigger_enemy_cav_charge()
    end
    if engine.ui.button({ x = ctrl.x + 12, y = ctrl.y + 44, w = 208, h = 28 }, "Reset Melee Clash", { font = ui_skin.fonts.header }) then
        sfx.play_ui("ui_click")
        engine.scene.reload()
    end
    if engine.ui.button({ x = ctrl.x + 12, y = ctrl.y + 78, w = 208, h = 28 }, "Next: T06 Archers", { font = ui_skin.fonts.header }) then
        sfx.play_ui("ui_order")
        engine.scene.load("t06_archers_volleys")
    end
end

return scene
'@

# =============================================================================
# 6. scenes/tests/t06_archers_volleys.lua
# =============================================================================
Write-GameFile -RelPath "scenes/tests/t06_archers_volleys.lua" -Content @'
-- T06: Archers, Parabolic 3D Arrow Volleys, Air Trails, Stuck Arrows & Skirmish Mode
local tuning        = require("shared.tuning")
local ui_skin       = require("shared.ui_skin")
local sfx           = require("shared.sfx")
local battlefield   = require("shared.battlefield")
local regiment      = require("shared.regiment")
local selection     = require("shared.selection")
local orders        = require("shared.orders")
local battle_hud    = require("shared.battle_hud")
local tactical_draw = require("shared.tactical_draw")
local combat        = require("shared.combat")
local projectiles   = require("shared.projectiles")

local scene = {}

function scene:spawn_scenario()
    regiment.reset_ids()
    local regs = {}

    -- Player Forces: 2 Archer batteries behind a Spearman shield wall + General
    local p_units = {
        { archetype = "archer",   x = -11.0, z =  18.0, yaw_deg = 180, name = "1st Longbows",   control_group = 1 },
        { archetype = "archer",   x =  11.0, z =  18.0, yaw_deg = 180, name = "2nd Longbows",   control_group = 1 },
        { archetype = "spearman", x =   0.0, z =  10.0, yaw_deg = 180, name = "Vanguard Pikes", control_group = 2 },
        { archetype = "general",  x =   0.0, z =  28.0, yaw_deg = 180, name = "Lord Commander", control_group = 3 },
    }
    for _, d in ipairs(p_units) do
        d.faction = "player"
        regs[#regs + 1] = regiment.spawn(self.models, d)
    end

    -- Enemy Forces: Advancing Swordsmen & Flank Raiders inside archer volley range!
    local e_units = {
        { archetype = "swordsman", x = -10.0, z = -10.0, yaw_deg = 0, name = "Crimson Foot W" },
        { archetype = "swordsman", x =  10.0, z = -10.0, yaw_deg = 0, name = "Crimson Foot E" },
        { archetype = "archer",    x =   0.0, z = -20.0, yaw_deg = 0, name = "Raider Bows" },
        { archetype = "cavalry",   x = -24.0, z = -18.0, yaw_deg = 0, name = "Outriders" },
    }
    for _, d in ipairs(e_units) do
        d.faction = "enemy"
        regs[#regs + 1] = regiment.spawn(self.models, d)
    end

    -- Select both player archer regiments immediately so firing arcs & stance tray are live
    regs[1].selected = true
    regs[2].selected = true
    return regs
end

function scene:send_enemy_advance()
    local pikes = self.regiments[3]
    local bows1 = self.regiments[1]
    if self.regiments[5] and self.regiments[5].alive_count > 0 and pikes and pikes.alive_count > 0 then
        regiment.issue_attack_order(self.regiments[5], pikes, false)
    end
    if self.regiments[6] and self.regiments[6].alive_count > 0 and pikes and pikes.alive_count > 0 then
        regiment.issue_attack_order(self.regiments[6], pikes, false)
    end
    if self.regiments[8] and self.regiments[8].alive_count > 0 and bows1 and bows1.alive_count > 0 then
        regiment.issue_attack_order(self.regiments[8], bows1, true)
    end
    sfx.play_horn(0.42)
    self.ord_state.order_status_text = "ENEMY INFANTRY & RIDERS ADVANCING!"
    self.ord_state.order_status_time = 2.0
end

function scene:on_enter(params)
    engine.time.set_scale(1.0)
    engine.tactical.clear()
    ui_skin.apply()

    self.headless_smoke = params and params.headless_smoke or false
    self.bf        = battlefield.build({ cam_x = 0.0, cam_z = 6.0, altitude = 36.0 })
    self.models    = regiment.load_scene_models()
    self.regiments = self:spawn_scenario()
    self.sel_state = selection.new()
    self.ord_state = orders.new()
    self.hud       = battle_hud.new()
    self.draw_st   = tactical_draw.new()
    self.combat_st = combat.new()
    self.proj_sys  = projectiles.new()
    self.selected  = selection.get_selected(self.regiments)

    if self.headless_smoke then
        self.regiments[1].volley_cd = 0.0
    end

    sfx.start_battlefield_wind()
end

function scene:on_exit()
    engine.tactical.clear()
    sfx.stop_battlefield_wind()
    engine.time.set_scale(1.0)
end

function scene:on_update(dt)
    if self.headless_smoke and _G.SKI_RTS_HEADLESS_SMOKE then
        _G.SKI_RTS_HEADLESS_SMOKE.advance("t06_archers_volleys")
    end

    if engine.input.is_pressed("esc") then
        if self.draw_st.enabled then
            tactical_draw.set_enabled(self.draw_st, false)
            return
        end
        sfx.play_ui("ui_click")
        engine.scene.load("hub")
        return
    end

    if engine.input.is_pressed("pause")           then battle_hud.toggle_pause(self.hud) end
    if engine.input.is_pressed("toggle_stats")    then self.hud.show_stats_panel = not self.hud.show_stats_panel; sfx.play_ui("ui_switch", 0.45) end
    if engine.input.is_pressed("toggle_birdseye") then battle_hud.toggle_birdseye() end
    if engine.input.is_pressed("toggle_marker")   then tactical_draw.toggle(self.draw_st) end

    local rts   = engine.camera.get_rts()
    local is_be = battlefield.is_birdseye(rts)
    battlefield.update_for_camera(rts)
    sfx.update_wind_for_altitude(rts.zoom_t)

    local hud_blocked = battle_hud.is_mouse_over_hud(self.hud)
    local marker_active = tactical_draw.update(self.draw_st, hud_blocked)
    if marker_active then
        ui_skin.set_cursor("shoot")
        self.selected = selection.get_selected(self.regiments)
    else
        local alt_lock = engine.input.is_down("alt") and (#self.selected > 0)
        if not alt_lock and not self.ord_state.alt_dragging then
            self.selected = selection.update(self.sel_state, self.regiments, hud_blocked)
        else
            self.selected = selection.get_selected(self.regiments)
        end
    end

    orders.update(self.ord_state, self.selected, hud_blocked, nil, self.sel_state.hovered_reg)
    combat.update(self.combat_st, self.regiments, dt)
    projectiles.update(self.proj_sys, self.regiments, dt)
    regiment.update_all(self.regiments, dt)

    engine.tactical.clear()
    regiment.draw_tactical_overlays(self.regiments, self.sel_state.tactical_peek, is_be)
    orders.draw_ghost_overlays(self.ord_state)
    projectiles.draw_trails(self.proj_sys)
    tactical_draw.draw_overlays(self.draw_st)
end

function scene:on_draw_ui()
    regiment.draw_floating_banners(self.regiments)
    if not self.draw_st.enabled then
        selection.draw_marquee(self.sel_state)
    end

    battle_hud.draw_all(
        self.hud,
        self.regiments,
        self.selected,
        self.sel_state.hovered_reg,
        self.ord_state,
        self.draw_st,
        nil,
        "T06: ARCHERS & VOLLEYS"
    )

    if self.combat_st.banner_time > 0.0 and self.combat_st.banner_text ~= "" then
        local vw = engine.ui.virtual_size()
        engine.ui.label(self.combat_st.banner_text, vw * 0.5, 108, 18, self.combat_st.banner_color, "center", ui_skin.fonts.title)
    end

    local ctrl = engine.ui.anchor_rect("top_left", 12, 92, 238, 134)
    self.hud.hud_rects[#self.hud.hud_rects + 1] = ctrl
    engine.ui.panel(ctrl)
    engine.ui.label(string.format("Arrows: %d live | %d stuck | %d hits",
                    #self.proj_sys.active, #self.proj_sys.stuck, self.proj_sys.total_hits),
                    ctrl.x + 12, ctrl.y + 10, 12, tuning.colors.gold_soft, "left", ui_skin.fonts.body)

    if engine.ui.button({ x = ctrl.x + 12, y = ctrl.y + 34, w = 214, h = 28 }, "Send Enemy Advance", { font = ui_skin.fonts.header }) then
        self:send_enemy_advance()
    end
    if engine.ui.button({ x = ctrl.x + 12, y = ctrl.y + 68, w = 214, h = 28 }, "Reset Volley Range", { font = ui_skin.fonts.header }) then
        sfx.play_ui("ui_click")
        engine.scene.reload()
    end
    if engine.ui.button({ x = ctrl.x + 12, y = ctrl.y + 100, w = 214, h = 26 }, "Back to Hub", { font = ui_skin.fonts.header }) then
        sfx.play_ui("ui_click")
        engine.scene.load("hub")
    end
end

return scene
'@

# =============================================================================
# 7. Update main.lua (register T05 & T06 + extend headless smoke test t01 -> t06)
# =============================================================================
Write-GameFile -RelPath "main.lua" -Content @'
-- Ski Total War - Entry Point & Scene Registration
-- Strictly Mouse & Keyboard PC RTS; SFX-only audio; 100% sprite UI skin.

local ui_skin = require("shared.ui_skin")
local sfx     = require("shared.sfx")

local function bind_any(action, tokens)
    engine.input.clear_action(action)
    for _, tok in ipairs(tokens) do
        engine.input.bind(action, tok)
    end
end

local function setup_rts_bindings()
    -- Mouse-only PC RTS: disable engine's default gamepad/keyboard UI confirm & stick drift
    engine.input.clear_action("confirm")
    engine.input.clear_action("cancel")
    engine.input.set_deadzone(0.85)

    bind_any("lmb",   { "mouse_left" })
    bind_any("rmb",   { "mouse_right" })
    bind_any("mmb",   { "mouse_middle" })
    bind_any("shift", { "key_left_shift", "key_right_shift", "key_lshift", "key_rshift" })
    bind_any("ctrl",  { "key_left_control", "key_right_control", "key_left_ctrl", "key_right_ctrl", "key_lctrl", "key_rctrl" })
    bind_any("alt",   { "key_left_alt", "key_right_alt", "key_lalt", "key_ralt" })
    bind_any("space", { "key_space" })
    bind_any("esc",   { "key_escape", "key_esc" })
    bind_any("pause", { "key_p" })
    bind_any("toggle_run",      { "key_r" })
    bind_any("toggle_guard",    { "key_g" })
    bind_any("toggle_skirmish", { "key_k" })
    bind_any("toggle_fire",     { "key_f" })
    bind_any("halt",            { "key_h", "key_backspace" })
    bind_any("toggle_stats",    { "key_i" })
    bind_any("toggle_marker",   { "key_m" })
    bind_any("toggle_birdseye", { "key_v" })
    bind_any("cycle_style",     { "key_f2" })
    bind_any("select_all",      { "key_tab" })

    for i = 1, 6 do
        bind_any("group_" .. i, { "key_" .. i })
    end
end

setup_rts_bindings()
ui_skin.load_persistent()
sfx.load_persistent()

engine.scene.register("hub",                 "scenes/hub.lua")
engine.scene.register("t01_battlefield_cam", "scenes/tests/t01_battlefield_cam.lua")
engine.scene.register("t02_mouse_selection", "scenes/tests/t02_mouse_selection.lua")
engine.scene.register("t03_formations_drag", "scenes/tests/t03_formations_drag.lua")
engine.scene.register("t04_hud_unit_cards",  "scenes/tests/t04_hud_unit_cards.lua")
engine.scene.register("t05_melee_cavalry",   "scenes/tests/t05_melee_cavalry.lua")
engine.scene.register("t06_archers_volleys", "scenes/tests/t06_archers_volleys.lua")

-- Headless CI smoke harness: verifies t01 -> t06 (including live melee & parabolic arrow volleys)
if engine.headless then
    local smoke_stage = 0
    local smoke_frames = 0
    engine.scene.register("_headless_smoke", {
        on_enter = function()
            engine.log("[SkiTotalWar] Headless smoke test starting (t01 -> t06)...")
            engine.scene.load("t01_battlefield_cam", { headless_smoke = true })
        end,
    })
    _G.SKI_RTS_HEADLESS_SMOKE = {
        advance = function(current_name)
            smoke_frames = smoke_frames + 1
            if current_name == "t01_battlefield_cam" and smoke_frames >= 5 and smoke_stage == 0 then
                smoke_stage = 1; smoke_frames = 0
                engine.scene.load("t02_mouse_selection", { headless_smoke = true })
            elseif current_name == "t02_mouse_selection" and smoke_frames >= 5 and smoke_stage == 1 then
                smoke_stage = 2; smoke_frames = 0
                engine.scene.load("t03_formations_drag", { headless_smoke = true })
            elseif current_name == "t03_formations_drag" and smoke_frames >= 8 and smoke_stage == 2 then
                smoke_stage = 3; smoke_frames = 0
                engine.scene.load("t04_hud_unit_cards", { headless_smoke = true })
            elseif current_name == "t04_hud_unit_cards" and smoke_frames >= 6 and smoke_stage == 3 then
                smoke_stage = 4; smoke_frames = 0
                engine.scene.load("t05_melee_cavalry", { headless_smoke = true })
            elseif current_name == "t05_melee_cavalry" and smoke_frames >= 16 and smoke_stage == 4 then
                smoke_stage = 5; smoke_frames = 0
                engine.scene.load("t06_archers_volleys", { headless_smoke = true })
            elseif current_name == "t06_archers_volleys" and smoke_frames >= 24 and smoke_stage == 5 then
                smoke_stage = 6
                engine.log("[SkiTotalWar] Headless smoke test PASSED (t01 -> t06 verified).")
                engine.scene.quit()
            end
        end,
    }
    engine.scene.load("_headless_smoke")
else
    engine.scene.load("hub")
end
'@

# =============================================================================
# 8. Update scenes/hub.lua (unlock T05 & T06 buttons)
# =============================================================================
$hubPath = Join-Path $GameRoot "scenes\hub.lua"
if (Test-Path $hubPath) {
    $hubTxt = ([System.IO.File]::ReadAllText($hubPath) -replace "`r`n", "`n")
    $hubTxt = $hubTxt -replace '(\{ id = "t05_melee_cavalry",[^}]+)ready = false,',   '$1ready = true, '
    $hubTxt = $hubTxt -replace '(\{ id = "t06_archers_volleys",[^}]+)ready = false,', '$1ready = true, '
    [System.IO.File]::WriteAllText($hubPath, $hubTxt, $Utf8NoBom)
    Write-Host "  [PATCH] games/ski_total_war/scenes/hub.lua (unlocked T05 & T06)" -ForegroundColor Green
}

Write-Host "`nPhase 3C complete!" -ForegroundColor Green
Write-Host "  1) Headless CI check: .\cmake-build-debug\ski.exe --headless games\ski_total_war" -ForegroundColor Yellow
Write-Host "  2) Launch windowed:   .\cmake-build-debug\ski.exe games\ski_total_war" -ForegroundColor Yellow