#Requires -Version 5.1
<#
.SYNOPSIS
  Phase 3B - Production Orders, Marching/Formations (T03) & Full Total War Battle HUD (T04).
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

Write-Host "=== Phase 3B: Formations, Orders (T03) & Full Battle HUD + Minimap (T04) ===" -ForegroundColor Yellow

# =============================================================================
# 1. shared/regiment.lua (adds marching, staggered step-off, turn rate, dust & order overlays)
# =============================================================================
Write-GameFile -RelPath "shared/regiment.lua" -Content @'
-- Production Regiment & Soldier Module
-- Features: 4-bucket phase-locked GPU skinning, staggered rank step-off, angular turn rate,
-- terrain grounding, dust plumes, march/gallop SFX, per-soldier rings & order overlays.
local manifest = require("shared.assets_manifest")
local clips    = require("shared.anim_clips")
local tuning   = require("shared.tuning")
local ui_skin  = require("shared.ui_skin")
local sfx      = require("shared.sfx")

local M = {}

local next_regiment_id = 1
local global_anim_clock = 0.0
local global_step_sfx_cd = 0.0

function M.reset_ids()
    next_regiment_id = 1
    global_anim_clock = 0.0
    global_step_sfx_cd = 0.0
end

local function wrap_angle_deg(a)
    while a > 180.0 do a = a - 360.0 end
    while a < -180.0 do a = a + 360.0 end
    return a
end

local function step_angle_deg(curr, target, max_step)
    local diff = wrap_angle_deg(target - curr)
    if math.abs(diff) <= max_step then
        return target
    end
    return wrap_angle_deg(curr + (diff > 0 and max_step or -max_step))
end

local function set_soldier_anim(reg, s, state_name)
    if s.anim_state == state_name then return end
    s.anim_state = state_name
    if not s.entity or not reg.clips then return end

    local clip_idx = reg.clips[state_name] or reg.clips.idle or 0
    local fc = (reg.clips.frames and reg.clips.frames[state_name]) or 30
    local loop = (state_name ~= "death")
    -- Phase-lock to global clock + 4-bucket offset so moving soldiers keep sharing GPU skin poses
    local start_frame = 0.0
    if loop and fc > 1 then
        start_frame = ((global_anim_clock * s.anim_fps) + (s.bucket * 0.25 * fc)) % fc
    end
    engine.entity.play_anim(s.entity, clip_idx, loop, s.anim_fps, start_frame)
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
    models.banners.enemy = engine.assets.load_model(manifest.models.banners.regiment_red, {
        scope         = "scene",
        build_outline = true,
    })
    return models
end

-- Computes rectangular formation slot coordinates (row 0 = front rank)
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
    local count = desc.men or arch.men
    local cols  = desc.cols or arch.default_cols
    local cx    = desc.x or 0.0
    local cz    = desc.z or 0.0
    local yaw   = desc.yaw_deg or (is_player and 180.0 or 0.0)

    local model_key = desc.archetype
    if model_key == "cavalry" and not is_player and models.units.cavalry_white then
        model_key = "cavalry_white"
    end

    local unit_model = models.units[model_key]
    local clip_info  = clips[model_key] or clips[desc.archetype] or clips.swordsman
    local unit_tint  = is_player and tuning.colors.player_tint or tuning.colors.enemy_tint

    local slots, rows, used_cols = M.compute_slots(
        cx, cz, yaw, count, cols, arch.spacing_x, arch.spacing_z, arch.jitter
    )

    local soldiers = {}
    local max_idle_frames = (clip_info and clip_info.frames and clip_info.frames.idle) or 30
    local base_fps        = (clip_info and clip_info.fps) or 30.0

    for i, s in ipairs(slots) do
        local y = engine.terrain.is_loaded() and engine.terrain.get_height(s.x, s.z) or 0.0
        local yaw_jitter = math.sin(i * 11.7) * 4.0
        local eid = engine.entity.spawn({
            model    = unit_model,
            position = { s.x, y, s.z },
            rotation = { 0.0, yaw + yaw_jitter, 0.0 },
            scale    = arch.scale,
            tint     = unit_tint,
        })

        local bucket      = (i % 4)
        local start_frame = math.floor((bucket * 0.25) * math.max(1, max_idle_frames - 1))
        if eid and clip_info then
            engine.entity.play_anim(eid, clip_info.idle, true, base_fps, start_frame)
        end

        soldiers[i] = {
            entity     = eid,
            x          = s.x,
            y          = y,
            z          = s.z,
            yaw_deg    = yaw + yaw_jitter,
            target_x   = s.x,
            target_z   = s.z,
            target_yaw = yaw + yaw_jitter,
            step_delay = 0.0,
            moving     = false,
            hp         = arch.hp,
            max_hp     = arch.hp,
            alive      = true,
            anim_state = "idle",
            anim_fps   = base_fps,
            bucket     = bucket,
        }
    end

    local by_x = cx - math.sin(math.rad(yaw)) * ((rows * 0.5 + 0.45) * arch.spacing_z)
    local by_z = cz - math.cos(math.rad(yaw)) * ((rows * 0.5 + 0.45) * arch.spacing_z)
    local by_y = engine.terrain.is_loaded() and engine.terrain.get_height(by_x, by_z) or 0.0
    local banner_mdl = is_player and models.banners.player or models.banners.enemy
    local banner_eid = nil
    if banner_mdl then
        banner_eid = engine.entity.spawn({
            model     = banner_mdl,
            position  = { by_x, by_y, by_z },
            rotation  = { 0.0, yaw, 0.0 },
            scale     = 0.90,
            wind_sway = 0.16,
        })
    end

    local half_w = (used_cols * arch.spacing_x) * 0.5 + 0.6
    local half_d = (rows * arch.spacing_z) * 0.5 + 0.6
    local radius = math.sqrt(half_w * half_w + half_d * half_d)

    local reg = {
        id              = next_regiment_id,
        name            = desc.name or arch.name,
        faction         = faction,
        is_player       = is_player,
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
        { archetype = "swordsman", x = -7.5,  z =  16.0, yaw_deg = 180, name = "1st Swords",    control_group = 1 },
        { archetype = "swordsman", x =  7.5,  z =  16.0, yaw_deg = 180, name = "2nd Swords",    control_group = 1 },
        { archetype = "spearman",  x = -21.0, z =  17.5, yaw_deg = 180, name = "Left Spears",   control_group = 2 },
        { archetype = "spearman",  x =  21.0, z =  17.5, yaw_deg = 180, name = "Right Spears",  control_group = 2 },
        { archetype = "archer",    x =   0.0, z =  25.5, yaw_deg = 180, name = "Longbowmen",    control_group = 3 },
        { archetype = "cavalry",   x =  33.0, z =  24.0, yaw_deg = 180, name = "Royal Lancers", control_group = 4 },
    }
    for _, d in ipairs(p_layout) do
        d.faction = "player"
        regs[#regs + 1] = M.spawn(models, d)
    end

    local e_layout = {
        { archetype = "swordsman", x = -7.5,  z = -16.0, yaw_deg = 0, name = "Iron Guard" },
        { archetype = "swordsman", x =  7.5,  z = -16.0, yaw_deg = 0, name = "Red Blades" },
        { archetype = "spearman",  x = -21.0, z = -17.5, yaw_deg = 0, name = "Pike Wall W" },
        { archetype = "spearman",  x =  21.0, z = -17.5, yaw_deg = 0, name = "Pike Wall E" },
        { archetype = "archer",    x =   0.0, z = -25.5, yaw_deg = 0, name = "Raider Bows" },
        { archetype = "cavalry",   x = -33.0, z = -24.0, yaw_deg = 0, name = "Black Riders" },
    }
    for _, d in ipairs(e_layout) do
        d.faction = "enemy"
        regs[#regs + 1] = M.spawn(models, d)
    end

    return regs
end

-- Clamps destination safely inside playable battlefield bounds
local function clamp_to_battlefield(x, z)
    local hx = tuning.battlefield.size_x * 0.5 - 6.0
    local hz = tuning.battlefield.size_z * 0.5 - 6.0
    return math.max(-hx, math.min(hx, x)), math.max(-hz, math.min(hz, z))
end

-- Issues a formation march/run order with staggered rank step-off
function M.issue_move_order(reg, cx, cz, yaw_deg, cols, run)
    if not reg or reg.alive_count <= 0 then return end

    cx, cz = clamp_to_battlefield(cx, cz)
    local arch = reg.arch
    local desired_cols = math.max(1, math.min(reg.alive_count, math.floor((cols or reg.cols) + 0.5)))
    local slots, rows, used_cols = M.compute_slots(
        cx, cz, yaw_deg, reg.alive_count, desired_cols,
        arch.spacing_x, arch.spacing_z, arch.jitter
    )

    -- Collect living soldiers and assign slots cleanly (front ranks step off first)
    local slot_i = 1
    for i, s in ipairs(reg.soldiers) do
        if s.alive then
            local sl = slots[slot_i]
            if sl then
                s.target_x   = sl.x
                s.target_z   = sl.z
                s.target_yaw = yaw_deg + math.sin(i * 11.7) * 3.5
                -- Staggered rank step-off feels organic without feeling sluggish
                local already_moving = s.moving
                s.step_delay = already_moving and 0.0 or (sl.row * 0.11 + (sl.col % 3) * 0.035)
                s.moving     = true
            end
            slot_i = slot_i + 1
        end
    end

    reg.cols   = used_cols
    reg.rows   = rows
    reg.half_w = (used_cols * arch.spacing_x) * 0.5 + 0.6
    reg.half_d = (rows * arch.spacing_z) * 0.5 + 0.6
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

function M.set_run_stance(reg, enabled)
    if not reg then return end
    reg.stance_run = enabled and true or false
    if reg.order and reg.order.active then
        reg.order.run = reg.stance_run
    end
end

function M.halt(reg)
    if not reg then return end
    reg.order.active = false
    reg.order.type   = "idle"
    reg.order.slots  = nil
    for _, s in ipairs(reg.soldiers) do
        if s.alive then
            s.target_x   = s.x
            s.target_z   = s.z
            s.target_yaw = s.yaw_deg
            s.step_delay = 0.0
            s.moving     = false
            set_soldier_anim(reg, s, "idle")
        end
    end
end

-- Per-frame movement, staggered step-off, angular turning, dust plumes & march SFX
function M.update_all(regiments, dt)
    if dt <= 0.0 then return end
    global_anim_clock = global_anim_clock + dt
    if global_step_sfx_cd > 0.0 then
        global_step_sfx_cd = global_step_sfx_cd - dt
    end

    local has_terrain = engine.terrain.is_loaded()

    for _, reg in ipairs(regiments) do
        if reg.alive_count > 0 then
            local arch      = reg.arch
            local is_run    = reg.stance_run or (reg.order and reg.order.active and reg.order.run)
            local max_speed = is_run and arch.run_speed or arch.walk_speed
            local turn_rate = arch.turn_rate_deg or 200.0

            local sum_x, sum_z = 0.0, 0.0
            local alive_n = 0
            local moving_n = 0

            for _, s in ipairs(reg.soldiers) do
                if s.alive then
                    alive_n = alive_n + 1
                    local dx = s.target_x - s.x
                    local dz = s.target_z - s.z
                    local dist2 = dx * dx + dz * dz

                    if dist2 > 0.04 then
                        moving_n = moving_n + 1
                        s.moving = true
                        if s.step_delay > 0.0 then
                            s.step_delay = s.step_delay - dt
                            set_soldier_anim(reg, s, "idle")
                        else
                            local dist = math.sqrt(dist2)
                            local move_yaw = math.deg(math.atan(dx, dz))
                            s.yaw_deg = step_angle_deg(s.yaw_deg, move_yaw, turn_rate * dt)

                            -- Weighty turning: slightly reduce forward speed when pivoting sharply
                            local ang_err = math.abs(wrap_angle_deg(move_yaw - s.yaw_deg))
                            local turn_factor = (ang_err > 55.0) and 0.45 or 1.0
                            local step = math.min(dist, max_speed * turn_factor * dt)

                            s.x = s.x + (dx / dist) * step
                            s.z = s.z + (dz / dist) * step
                            s.y = has_terrain and engine.terrain.get_height(s.x, s.z) or 0.0

                            if s.entity then
                                engine.entity.set_position(s.entity, s.x, s.y, s.z)
                                engine.entity.set_rotation(s.entity, 0.0, s.yaw_deg, 0.0)
                            end
                            set_soldier_anim(reg, s, is_run and "run" or "walk")
                        end
                    else
                        -- Arrived at formation slot: smoothly reform facing angle
                        if s.moving then
                            s.x = s.target_x
                            s.z = s.target_z
                            s.y = has_terrain and engine.terrain.get_height(s.x, s.z) or 0.0
                            s.moving = false
                        end
                        local prev_yaw = s.yaw_deg
                        s.yaw_deg = step_angle_deg(s.yaw_deg, s.target_yaw, turn_rate * dt)
                        if s.entity and math.abs(s.yaw_deg - prev_yaw) > 0.05 then
                            engine.entity.set_position(s.entity, s.x, s.y, s.z)
                            engine.entity.set_rotation(s.entity, 0.0, s.yaw_deg, 0.0)
                        end
                        set_soldier_anim(reg, s, "idle")
                    end

                    sum_x = sum_x + s.x
                    sum_z = sum_z + s.z
                end
            end

            reg.alive_count  = alive_n
            reg.moving_count = moving_n

            if alive_n > 0 then
                reg.x = sum_x / alive_n
                reg.z = sum_z / alive_n
                reg.y = has_terrain and engine.terrain.get_height(reg.x, reg.z) or 0.0

                if reg.order and reg.order.active then
                    reg.yaw_deg = step_angle_deg(reg.yaw_deg, reg.order.yaw_deg, 130.0 * dt)
                    if moving_n == 0 then
                        reg.yaw_deg      = reg.order.yaw_deg
                        reg.order.active = false
                        reg.order.type   = "idle"
                        reg.order.slots  = nil
                    end
                end

                -- Smoothly carry the grounded regiment standard behind the formation center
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

                -- Subtle dust plumes & throttled 3D march/gallop SFX while moving
                if moving_n >= 2 then
                    reg.dust_timer = reg.dust_timer - dt
                    if reg.dust_timer <= 0.0 then
                        local is_cav = (reg.archetype == "cavalry")
                        reg.dust_timer = is_cav and (is_run and 0.14 or 0.28) or (is_run and 0.26 or 0.55)
                        if is_cav or is_run then
                            local pick = reg.soldiers[math.random(1, #reg.soldiers)]
                            if pick and pick.alive and pick.moving then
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
                        local is_cav = (reg.archetype == "cavalry")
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

-- Draws individual ground circles under every living soldier, active move arrows & archer arcs
function M.draw_tactical_overlays(regiments, tactical_peek)
    for _, reg in ipairs(regiments) do
        if reg.alive_count > 0 then
            local show = reg.selected or reg.hovered or tactical_peek
            if show then
                local ring_col = reg.is_player and tuning.colors.select_ring or tuning.colors.enemy_ring
                local fill_col = reg.is_player and { 104, 240, 138, 44 } or { 232, 82, 74, 38 }
                if not reg.selected and reg.hovered and reg.is_player then
                    ring_col = tuning.colors.hover_ring
                    fill_col = { 248, 224, 118, 36 }
                elseif not reg.selected and not reg.hovered and tactical_peek then
                    ring_col = reg.is_player and { 112, 198, 252, 180 } or { 232, 92, 84, 165 }
                    fill_col = { 0, 0, 0, 0 }
                end

                local soldier_r  = (reg.archetype == "cavalry") and 0.82 or 0.46
                local ring_thick = reg.selected and 0.11 or 0.08
                for _, s in ipairs(reg.soldiers) do
                    if s.alive then
                        engine.tactical.ring(s.x, s.z, soldier_r, {
                            thickness  = ring_thick,
                            color      = ring_col,
                            fill_color = fill_col,
                            segments   = 14,
                        })
                    end
                end

                local rad = math.rad(reg.yaw_deg)
                local fx, fz = math.sin(rad), math.cos(rad)
                local front = reg.half_d + 0.35
                engine.tactical.arrow(
                    reg.x + fx * front,         reg.z + fz * front,
                    reg.x + fx * (front + 2.2), reg.z + fz * (front + 2.2),
                    { width = 0.24, head_width = 0.88, head_length = 1.05, color = ring_col }
                )

                -- Active move-order path arrow + destination ghost pips
                if reg.order and reg.order.active then
                    local order_col = reg.order.run and { 248, 178, 72, 225 } or { 112, 238, 148, 215 }
                    engine.tactical.arrow(reg.x, reg.z, reg.order.x, reg.order.z, {
                        width       = 0.28,
                        head_width  = 0.95,
                        head_length = 1.15,
                        color       = order_col,
                        dashed      = true,
                        dash_length = 1.35,
                    })
                    if reg.order.slots then
                        local pip_r = (reg.archetype == "cavalry") and 0.44 or 0.26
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
            local vis, sx, sy = engine.camera.world_to_screen(reg.x, reg.y + 3.2, reg.z)
            if vis then
                local vx = sx / ui_scale
                local vy = sy / ui_scale
                if vx > -60 and vx < vw + 60 and vy > -40 and vy < vh + 40 then
                    local bw, bh = 78, 30
                    local rect = { x = vx - bw * 0.5, y = vy - bh, w = bw, h = bh }
                    local tint = reg.is_player
                        and (reg.selected and { 255, 232, 148, 255 } or { 190, 218, 255, 235 })
                        or  { 255, 172, 168, 235 }

                    engine.ui.panel(rect, { tint = tint })

                    local portrait = ui_skin.get_icon(reg.arch.portrait_key)
                    if portrait then
                        engine.ui.image(portrait, { x = rect.x + 5, y = rect.y + 4, w = 18, h = 22 }, { 255, 255, 255, 255 })
                    end

                    local count_str = tostring(reg.alive_count)
                    if reg.control_group and reg.is_player then
                        count_str = "[" .. reg.control_group .. "] " .. count_str
                    end
                    engine.ui.label(count_str, rect.x + 27, rect.y + 4, 13, tuning.colors.parchment, "left", ui_skin.fonts.header)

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
# 2. shared/orders.lua (RMB click march, double-click run, RMB drag ghosts, Alt-drag locked group)
# =============================================================================
Write-GameFile -RelPath "shared/orders.lua" -Content @'
-- Production PC RTS Order Controller
-- Supports: RMB click march, RMB double-click run/charge, RMB hold+drag formation width/depth/facing ghosting,
-- Alt+drag locked group move, and tactical stance hotkeys (R/G/K/F/H).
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

-- Computes Total War front-line drag placement for 1 or multiple regiments
local function build_line_drag_ghosts(selected, x0, z0, x1, z1)
    local dx, dz = x1 - x0, z1 - z0
    local total_len = math.sqrt(dx * dx + dz * dz)
    if total_len < 0.01 then return {} end

    -- Dragging left-to-right faces perpendicular-left (North when camera looks North)
    local line_x, line_z = dx / total_len, dz / total_len
    local fx, fz = dz / total_len, -dx / total_len
    local yaw_deg = math.deg(math.atan(fx, fz))

    local gap = 2.6
    local n = #selected
    local usable_len = math.max(2.0, total_len - gap * math.max(0, n - 1))
    local per_reg_w  = usable_len / math.max(1, n)

    local ghosts = {}
    local cursor = 0.0
    for idx, reg in ipairs(selected) do
        local arch = reg.arch
        local min_cols = math.min(reg.alive_count, (reg.archetype == "cavalry") and 3 or 4)
        local max_cols = reg.alive_count
        local cols = math.floor(per_reg_w / arch.spacing_x) + 1
        cols = math.max(min_cols, math.min(max_cols, cols))
        local rows = math.ceil(reg.alive_count / cols)
        local actual_w = math.max(arch.spacing_x, (cols - 1) * arch.spacing_x)

        local seg_center = (n == 1)
            and (total_len * 0.5)
            or  (cursor + per_reg_w * 0.5)
        cursor = cursor + per_reg_w + gap

        -- Front rank sits directly on the user's drag line; center shifts rearward by half-depth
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

-- Computes locked-group Alt-drag placement (preserves exact relative offsets & facing)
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

-- Quick RMB click placement (preserves battle line order side-by-side facing destination)
function M.issue_quick_move(state, selected, tx, tz, force_run)
    if #selected == 0 then return end

    local gcx, gcz = compute_group_centroid(selected)
    local dx, dz = tx - gcx, tz - gcz
    local dist = math.sqrt(dx * dx + dz * dz)
    local yaw_deg = (dist > 0.5) and math.deg(math.atan(dx, dz)) or selected[1].yaw_deg

    local yaw_rad = math.rad(yaw_deg)
    local rx, rz  = math.cos(yaw_rad), -math.sin(yaw_rad)

    -- Compute total width of selected battle line
    local gap = 2.4
    local total_w = 0.0
    local widths = {}
    for i, reg in ipairs(selected) do
        local w = math.max(2.0, (reg.cols - 1) * reg.arch.spacing_x + 1.4)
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
        regiment.issue_move_order(reg, cx, cz, yaw_deg, reg.cols, use_run)
    end

    if force_run then
        sfx.play_horn(0.36)
        sfx.play_ui("ui_order", 0.55)
        state.order_status_text = "CHARGE / DOUBLE-TIME"
    else
        sfx.play_ui("ui_order", 0.50)
        state.order_status_text = "MARCH ORDER"
    end
    state.order_status_time = 1.6
end

function M.apply_stance_toggle(state, selected, kind)
    if #selected == 0 then return end
    if kind == "run" then
        local any_walk = false
        for _, r in ipairs(selected) do
            if not r.stance_run then any_walk = true; break end
        end
        for _, r in ipairs(selected) do
            regiment.set_run_stance(r, any_walk)
        end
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

function M.update(state, selected, hud_blocked)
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

    -- Stance hotkeys (work anytime units are selected, even while paused)
    if engine.input.is_pressed("toggle_run")      then M.apply_stance_toggle(state, selected, "run") end
    if engine.input.is_pressed("toggle_guard")    then M.apply_stance_toggle(state, selected, "guard") end
    if engine.input.is_pressed("toggle_skirmish") then M.apply_stance_toggle(state, selected, "skirmish") end
    if engine.input.is_pressed("toggle_fire")     then M.apply_stance_toggle(state, selected, "fire") end
    if engine.input.is_pressed("halt")            then M.apply_stance_toggle(state, selected, "halt") end

    local wx, _, wz, has_world = engine.input.mouse_world()
    local alt_down = engine.input.is_down("alt")
    local now      = engine.time.unscaled_elapsed()

    -- 1. Alt-Drag Locked Group Move (Alt + LMB or Alt + RMB)
    if not hud_blocked and has_world and alt_down and not state.rmb_dragging and not state.alt_dragging then
        if engine.input.is_pressed("lmb") then
            state.alt_dragging = true
            state.alt_btn      = "lmb"
            state.alt_start_x, state.alt_start_z = wx, wz
            state.alt_curr_x,  state.alt_curr_z  = wx, wz
        elseif engine.input.is_pressed("rmb") then
            state.alt_dragging = true
            state.alt_btn      = "rmb"
            state.alt_start_x, state.alt_start_z = wx, wz
            state.alt_curr_x,  state.alt_curr_z  = wx, wz
        end
    end

    if state.alt_dragging then
        if has_world then
            state.alt_curr_x, state.alt_curr_z = wx, wz
        end
        local dx = state.alt_curr_x - state.alt_start_x
        local dz = state.alt_curr_z - state.alt_start_z
        state.ghosts = build_locked_group_ghosts(selected, dx, dz)

        if engine.input.is_released(state.alt_btn) then
            state.alt_dragging = false
            for _, g in ipairs(state.ghosts) do
                regiment.issue_move_order(g.reg, g.cx, g.cz, g.yaw_deg, g.cols, g.reg.stance_run)
            end
            sfx.play_ui("ui_order", 0.55)
            state.order_status_text = "LOCKED FORMATION ADVANCE"
            state.order_status_time = 1.6
            state.ghosts = {}
        end
        return
    end

    -- 2. Standard RMB Click / Double-Click / Hold+Drag Formation Ghosting
    if not hud_blocked and has_world and engine.input.is_pressed("rmb") then
        state.rmb_dragging = true
        state.rmb_start_x, state.rmb_start_z = wx, wz
        state.rmb_curr_x,  state.rmb_curr_z  = wx, wz
    end

    if state.rmb_dragging then
        if has_world then
            state.rmb_curr_x, state.rmb_curr_z = wx, wz
        end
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
            if drag_dist >= state.drag_min_world and #state.ghosts > 0 then
                local force_run = engine.input.is_down("shift")
                for _, g in ipairs(state.ghosts) do
                    local use_run = force_run or g.reg.stance_run
                    regiment.issue_move_order(g.reg, g.cx, g.cz, g.yaw_deg, g.cols, use_run)
                end
                sfx.play_ui("ui_order", 0.55)
                if force_run then sfx.play_horn(0.32) end
                state.order_status_text = string.format("REFORM LINE (%d cols)", state.ghosts[1].cols)
                state.order_status_time = 1.6
            else
                -- Quick RMB click vs double-click Run/Charge
                local dprev = math.sqrt(
                    (state.rmb_curr_x - state.last_rmb_x) ^ 2 +
                    (state.rmb_curr_z - state.last_rmb_z) ^ 2
                )
                local is_double = ((now - state.last_rmb_time) <= 0.36) and (dprev < 5.0)
                M.issue_quick_move(state, selected, state.rmb_curr_x, state.rmb_curr_z, is_double and true or nil)
                state.last_rmb_time = now
                state.last_rmb_x    = state.rmb_curr_x
                state.last_rmb_z    = state.rmb_curr_z
            end
            state.ghosts = {}
        end
    end
end

-- Renders terrain-hugging ghost formation pips & facing arrows during RMB/Alt drag
function M.draw_ghost_overlays(state)
    if not state.ghosts or #state.ghosts == 0 then return end

    local shift_run = engine.input.is_down("shift")
    local pip_col = state.alt_dragging
        and { 118, 212, 255, 225 }
        or  (shift_run and { 250, 178, 72, 230 } or { 244, 212, 102, 230 })
    local rim_col = { 255, 252, 232, 235 }

    -- Show baseline drag span during RMB width drag
    if state.rmb_dragging then
        engine.tactical.line(state.rmb_start_x, state.rmb_start_z, state.rmb_curr_x, state.rmb_curr_z, {
            width  = 0.22,
            color  = { 248, 216, 108, 175 },
            dashed = true,
            dash_length = 1.0,
        })
    end

    for _, g in ipairs(state.ghosts) do
        local pip_r = (g.reg.archetype == "cavalry") and 0.46 or 0.28
        for _, sl in ipairs(g.slots) do
            engine.tactical.dot(sl.x, sl.z, pip_r, {
                color        = pip_col,
                border_color = rim_col,
                segments     = 10,
            })
        end

        -- Facing arrow ahead of ghost front rank
        local rad = math.rad(g.yaw_deg)
        local fx, fz = math.sin(rad), math.cos(rad)
        local half_d = (g.rows * g.reg.arch.spacing_z) * 0.5 + 0.5
        engine.tactical.arrow(
            g.cx + fx * half_d,         g.cz + fz * half_d,
            g.cx + fx * (half_d + 2.6), g.cz + fz * (half_d + 2.6),
            { width = 0.28, head_width = 1.0, head_length = 1.2, color = pip_col }
        )

        -- Live archer firing arc preview while dragging archers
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
# 3. shared/battle_hud.lua (Full Total War Battle HUD - 100% Sprite UI + Double-Click Card Jump)
# =============================================================================
Write-GameFile -RelPath "shared/battle_hud.lua" -Content @'
-- Production Total War Battle HUD (100% Asset-Driven Sprite UI)
-- Includes: Balance of Power + Speed Controls, Clickable Minimap, Elevating Unit Cards
-- (with double-click camera jump), and Contextual Stance Tray.
local tuning    = require("shared.tuning")
local ui_skin   = require("shared.ui_skin")
local sfx       = require("shared.sfx")
local regiment  = require("shared.regiment")
local selection = require("shared.selection")
local orders    = require("shared.orders")

local M = {}

function M.new()
    return {
        hud_rects            = {},
        speed_scale          = 1.0,
        last_nonzero_scale   = 1.0,
        last_card_click_id   = nil,
        last_card_click_time = -10.0,
        minimap_dragging     = false,
    }
end

function M.is_mouse_over_hud(hud)
    for _, r in ipairs(hud.hud_rects) do
        if engine.ui.is_hovered(r) then
            return true
        end
    end
    return hud.minimap_dragging
end

function M.set_speed(hud, scale)
    if scale > 0.01 then
        hud.last_nonzero_scale = scale
    end
    hud.speed_scale = scale
    engine.time.set_scale(scale)
end

function M.toggle_pause(hud)
    if hud.speed_scale <= 0.01 then
        M.set_speed(hud, hud.last_nonzero_scale or 1.0)
    else
        M.set_speed(hud, 0.0)
    end
    sfx.play_ui("ui_switch", 0.48)
end

-- Computes total army power & headcounts for Balance of Power bar
local function compute_balance(regiments)
    local p_men, e_men = 0, 0
    local p_pwr, e_pwr = 0.0, 0.0
    for _, r in ipairs(regiments) do
        if r.alive_count > 0 then
            local w = (r.archetype == "cavalry") and 2.2 or 1.0
            local pwr = r.alive_count * w * (0.4 + 0.6 * regiment.get_hp_ratio(r))
            if r.is_player then
                p_men = p_men + r.alive_count
                p_pwr = p_pwr + pwr
            else
                e_men = e_men + r.alive_count
                e_pwr = e_pwr + pwr
            end
        end
    end
    local total = p_pwr + e_pwr
    local ratio = (total > 0.001) and (p_pwr / total) or 0.5
    return ratio, p_men, e_men
end

-- 1. Top-Center Balance of Power & Speed Controls (Pause / 0.5x / 1x / 2x)
function M.draw_top_bar(hud, regiments, order_state)
    local ratio, p_men, e_men = compute_balance(regiments)

    local bar_w, bar_h = 420, 74
    local box = engine.ui.anchor_rect("top_center", 0, 10, bar_w, bar_h)
    hud.hud_rects[#hud.hud_rects + 1] = box
    engine.ui.panel(box)

    -- Balance of Power bar (Blue left vs Red right using sprite fill)
    local bp = { x = box.x + 18, y = box.y + 12, w = bar_w - 36, h = 16 }
    engine.ui.panel(bp, { tint = { 185, 170, 140, 255 } })
    local inner_x = bp.x + 3
    local inner_y = bp.y + 3
    local inner_w = bp.w - 6
    local inner_h = bp.h - 6
    local split_w = math.floor(inner_w * ratio + 0.5)
    if ui_skin.tex.bar_fill then
        if split_w > 1 then
            engine.ui.image(ui_skin.tex.bar_fill, { x = inner_x, y = inner_y, w = split_w, h = inner_h }, tuning.colors.player_primary)
        end
        if inner_w - split_w > 1 then
            engine.ui.image(ui_skin.tex.bar_fill, { x = inner_x + split_w, y = inner_y, w = inner_w - split_w, h = inner_h }, tuning.colors.enemy_primary)
        end
        -- Gold center balance divider pip
        engine.ui.image(ui_skin.tex.bar_fill, { x = inner_x + split_w - 1, y = inner_y - 1, w = 3, h = inner_h + 2 }, tuning.colors.gold)
    end

    engine.ui.label("BLUE  " .. tostring(p_men), bp.x + 4, bp.y + 18, 13, { 155, 208, 255, 255 }, "left", ui_skin.fonts.header)
    engine.ui.label(tostring(e_men) .. "  RED",  bp.x + bp.w - 4, bp.y + 18, 13, { 255, 152, 148, 255 }, "right", ui_skin.fonts.header)

    -- Speed control buttons: II (0x), 0.5x, 1x, 2x
    local speeds = {
        { label = "II",   val = 0.0 },
        { label = "0.5x", val = 0.5 },
        { label = "1x",   val = 1.0 },
        { label = "2x",   val = 2.0 },
    }
    local bw, bh, gap = 54, 26, 6
    local total_bw = #speeds * bw + (#speeds - 1) * gap
    local sx = box.x + (bar_w - total_bw) * 0.5
    local sy = box.y + 38

    for i, sp in ipairs(speeds) do
        local r = { x = sx + (i - 1) * (bw + gap), y = sy, w = bw, h = bh }
        local active = (math.abs(hud.speed_scale - sp.val) < 0.05)
        local lbl = active and ("[" .. sp.label .. "]") or sp.label
        if engine.ui.button(r, lbl, { font = ui_skin.fonts.header }) then
            M.set_speed(hud, sp.val)
            sfx.play_ui("ui_switch", 0.48)
        end
    end

    -- Subtle floating order confirmation banner right below the top bar
    if order_state and order_state.order_status_time > 0.0 and order_state.order_status_text ~= "" then
        local vw = engine.ui.virtual_size()
        engine.ui.label(order_state.order_status_text, vw * 0.5, box.y + bar_h + 6, 15,
                        tuning.colors.gold, "center", ui_skin.fonts.header)
    end
end

-- 2. Top-Right Clickable Minimap (LMB jump/drag camera; RMB quick-march selected units)
function M.draw_minimap(hud, regiments, selected, order_state)
    local map_sz = 166
    local frame_w, frame_h = map_sz + 20, map_sz + 38
    local box = engine.ui.anchor_rect("top_right", 12, 10, frame_w, frame_h)
    hud.hud_rects[#hud.hud_rects + 1] = box
    engine.ui.panel(box)

    engine.ui.label("TACTICAL MAP", box.x + frame_w * 0.5, box.y + 7, 12, tuning.colors.gold, "center", ui_skin.fonts.header)

    local inner = { x = box.x + 10, y = box.y + 26, w = map_sz, h = map_sz }
    local fill_tex = ui_skin.tex.bar_fill

    -- Muted olive terrain canvas + subtle quadrant gridlines (100% sprite textures)
    if fill_tex then
        engine.ui.image(fill_tex, inner, { 52, 66, 44, 240 })
        engine.ui.image(fill_tex, { x = inner.x + map_sz * 0.5, y = inner.y, w = 1, h = map_sz }, { 195, 185, 145, 45 })
        engine.ui.image(fill_tex, { x = inner.x, y = inner.y + map_sz * 0.5, w = map_sz, h = 1 }, { 195, 185, 145, 45 })
    end

    if ui_skin.tex.compass_rose then
        engine.ui.image(ui_skin.tex.compass_rose, { x = inner.x + map_sz - 30, y = inner.y + 4, w = 26, h = 26 }, { 255, 240, 200, 120 })
    end

    local size_x = tuning.battlefield.size_x
    local size_z = tuning.battlefield.size_z

    local function world_to_map(wx, wz)
        local nx = (wx / size_x) + 0.5
        local nz = (wz / size_z) + 0.5
        nx = math.max(0.02, math.min(0.98, nx))
        nz = math.max(0.02, math.min(0.98, nz))
        return inner.x + nx * inner.w, inner.y + nz * inner.h
    end

    local function map_to_world(vmx, vmy)
        local nx = math.max(0.0, math.min(1.0, (vmx - inner.x) / inner.w))
        local nz = math.max(0.0, math.min(1.0, (vmy - inner.y) / inner.h))
        return (nx - 0.5) * size_x, (nz - 0.5) * size_z
    end

    -- Draw live regiment pips on minimap
    if fill_tex then
        for _, reg in ipairs(regiments) do
            if reg.alive_count > 0 then
                local px, py = world_to_map(reg.x, reg.z)
                local col = reg.is_player
                    and (reg.selected and { 255, 224, 92, 255 } or { 72, 152, 248, 245 })
                    or  { 226, 66, 62, 245 }
                local pw = (reg.archetype == "cavalry") and 9 or 8
                local ph = 5
                engine.ui.image(fill_tex, { x = px - pw * 0.5, y = py - ph * 0.5, w = pw, h = ph }, col)
            end
        end

        -- Draw current camera target indicator box
        local tx, _, tz = engine.camera.get_target()
        local cx, cy = world_to_map(tx, tz)
        local rts = engine.camera.get_rts()
        local box_s = 12 + (rts.zoom_t or 0.3) * 18
        engine.ui.image(fill_tex, { x = cx - box_s * 0.5, y = cy - box_s * 0.5, w = box_s, h = 1.5 }, tuning.colors.parchment)
        engine.ui.image(fill_tex, { x = cx - box_s * 0.5, y = cy + box_s * 0.5, w = box_s, h = 1.5 }, tuning.colors.parchment)
        engine.ui.image(fill_tex, { x = cx - box_s * 0.5, y = cy - box_s * 0.5, w = 1.5, h = box_s }, tuning.colors.parchment)
        engine.ui.image(fill_tex, { x = cx + box_s * 0.5, y = cy - box_s * 0.5, w = 1.5, h = box_s }, tuning.colors.parchment)
    end

    -- Handle Minimap LMB jump/drag & RMB quick march
    local hovered = engine.ui.is_hovered(inner)
    local sc = engine.ui.scale()
    if sc <= 0.001 then sc = 1.0 end
    local mx, my = engine.input.mouse_pos()
    local vmx, vmy = mx / sc, my / sc

    if hovered and engine.input.is_pressed("lmb") then
        hud.minimap_dragging = true
    end
    if hud.minimap_dragging then
        if engine.input.is_down("lmb") then
            local wx, wz = map_to_world(vmx, vmy)
            engine.camera.jump_to(wx, wz, false)
        else
            hud.minimap_dragging = false
        end
    elseif hovered and engine.input.is_pressed("rmb") and selected and #selected > 0 and order_state then
        local wx, wz = map_to_world(vmx, vmy)
        orders.issue_quick_move(order_state, selected, wx, wz, nil)
    end
end

-- 3. Bottom-Center Elevating Sprite Unit Cards (Double-Click Jumps Camera to Regiment!)
function M.draw_unit_card_strip(hud, regiments)
    local player_regs = {}
    for _, reg in ipairs(regiments) do
        if reg.is_player then player_regs[#player_regs + 1] = reg end
    end
    if #player_regs == 0 then return end

    local card_w, card_h, gap = 82, 114, 8
    local strip_w = #player_regs * card_w + math.max(0, #player_regs - 1) * gap + 24
    local tray = engine.ui.anchor_rect("bottom_center", 0, 10, strip_w, card_h + 20)
    hud.hud_rects[#hud.hud_rects + 1] = tray
    engine.ui.panel(tray)

    local shift_down = engine.input.is_down("shift")
    local ctrl_down  = engine.input.is_down("ctrl")
    local now        = engine.time.unscaled_elapsed()

    for i, reg in ipairs(player_regs) do
        local cr = {
            x = tray.x + 12 + (i - 1) * (card_w + gap),
            y = tray.y + 10,
            w = card_w,
            h = card_h,
        }
        local clicked, hovered = engine.ui.unit_card(cr, {
            portrait     = ui_skin.get_icon(reg.arch.portrait_key),
            label        = reg.control_group and tostring(reg.control_group) or "",
            count_text   = tostring(reg.alive_count),
            hp           = regiment.get_hp_ratio(reg),
            morale       = reg.morale / math.max(1, reg.max_morale),
            hp_color     = tuning.colors.hp_green,
            morale_color = tuning.colors.morale_gold,
            accent       = tuning.colors.player_primary,
            selected     = reg.selected,
            routing      = reg.routing,
            enabled      = (reg.alive_count > 0),
            font         = ui_skin.fonts.header,
        })

        if hovered then
            reg.hovered = true
        end

        if clicked then
            local is_double = (hud.last_card_click_id == reg.id) and ((now - hud.last_card_click_time) <= 0.36)
            if is_double then
                -- Double-click on unit card: focus selection & smoothly jump camera to unit!
                if not shift_down then selection.clear_selection(regiments) end
                reg.selected = true
                engine.camera.jump_to(reg.x, reg.z, false)
                sfx.play_ui("ui_order", 0.55)
                hud.last_card_click_id = nil
            else
                if ctrl_down then
                    selection.select_same_type(regiments, reg.archetype, shift_down)
                    sfx.play_ui("ui_switch", 0.55)
                elseif shift_down then
                    reg.selected = not reg.selected
                    sfx.play_ui("ui_click", 0.45)
                else
                    selection.clear_selection(regiments)
                    reg.selected = true
                    sfx.play_ui("ui_click", 0.48)
                end
                hud.last_card_click_id   = reg.id
                hud.last_card_click_time = now
            end
        end
    end
end

-- 4. Bottom-Left Contextual Stance Tray (Walk/Run, Guard, Skirmish, Fire-at-Will, Halt)
function M.draw_stance_tray(hud, selected, order_state)
    local has_sel = (selected and #selected > 0)
    local has_archer = false
    local any_run, any_guard, any_skirm, any_fire = false, false, false, false

    if has_sel then
        for _, r in ipairs(selected) do
            if r.stance_run   then any_run   = true end
            if r.stance_guard then any_guard = true end
            if r.archetype == "archer" then
                has_archer = true
                if r.stance_skirmish then any_skirm = true end
                if r.stance_fire     then any_fire  = true end
            end
        end
    end

    local tray_w, tray_h = 310, 96
    local box = engine.ui.anchor_rect("bottom_left", 12, 10, tray_w, tray_h)
    hud.hud_rects[#hud.hud_rects + 1] = box
    engine.ui.panel(box)

    local hdr_txt = has_sel
        and string.format("ORDERS  (%d SELECTED)", #selected)
        or  "ORDERS  (SELECT A REGIMENT)"
    engine.ui.label(hdr_txt, box.x + 14, box.y + 8, 12, tuning.colors.gold, "left", ui_skin.fonts.header)

    local btns = {
        { key = "run",      icon = "stance_run",      hotkey = "R", active = any_run,   enabled = has_sel },
        { key = "guard",    icon = "stance_guard",    hotkey = "G", active = any_guard, enabled = has_sel },
        { key = "skirmish", icon = "stance_skirmish", hotkey = "K", active = any_skirm, enabled = has_archer },
        { key = "fire",     icon = "stance_fire",     hotkey = "F", active = any_fire,  enabled = has_archer },
        { key = "halt",     icon = "stance_halt",     hotkey = "H", active = false,     enabled = has_sel },
    }

    local bw, bh, gap = 52, 54, 6
    local start_x = box.x + 12
    local start_y = box.y + 30

    for i, b in ipairs(btns) do
        local r = { x = start_x + (i - 1) * (bw + gap), y = start_y, w = bw, h = bh }
        if engine.ui.button(r, "", { enabled = b.enabled }) then
            if order_state then
                orders.apply_stance_toggle(order_state, selected, b.key)
            end
        end

        local ic = ui_skin.get_icon(b.icon)
        if ic then
            local ic_col = (not b.enabled) and { 110, 108, 104, 140 }
                        or (b.active and tuning.colors.gold or tuning.colors.parchment)
            engine.ui.image(ic, { x = r.x + 11, y = r.y + 7, w = 30, h = 30 }, ic_col)
        end

        local lbl_col = b.active and tuning.colors.gold or { 190, 184, 170, 220 }
        engine.ui.label(b.hotkey, r.x + bw * 0.5, r.y + 37, 11, lbl_col, "center", ui_skin.fonts.header)
    end
end

-- Convenience master draw call for full battle scenes (T04+)
function M.draw_all(hud, regiments, selected, order_state, title_text)
    hud.hud_rects = {}

    M.draw_top_bar(hud, regiments, order_state)
    M.draw_minimap(hud, regiments, selected, order_state)
    M.draw_unit_card_strip(hud, regiments)
    M.draw_stance_tray(hud, selected, order_state)

    if title_text then
        local badge = engine.ui.anchor_rect("top_left", 12, 10, 260, 56)
        hud.hud_rects[#hud.hud_rects + 1] = badge
        engine.ui.panel(badge)
        engine.ui.label(title_text, badge.x + 14, badge.y + 10, 13, tuning.colors.gold, "left", ui_skin.fonts.header)
        engine.ui.label("2xClick Card: Jump | Esc: Hub", badge.x + 14, badge.y + 30, 12, tuning.colors.parchment, "left", ui_skin.fonts.body)
    end
end

return M
'@

# =============================================================================
# 4. scenes/tests/t03_formations_drag.lua
# =============================================================================
Write-GameFile -RelPath "scenes/tests/t03_formations_drag.lua" -Content @'
-- T03: RMB Formation Drag Ghosting, Locked Group Move & Staggered Marching
-- Mounts production battlefield, regiment, selection, orders & unit card strip (with 2x-click jump).
local tuning      = require("shared.tuning")
local ui_skin     = require("shared.ui_skin")
local sfx         = require("shared.sfx")
local battlefield = require("shared.battlefield")
local regiment    = require("shared.regiment")
local selection   = require("shared.selection")
local orders      = require("shared.orders")
local battle_hud  = require("shared.battle_hud")

local scene = {}

function scene:on_enter(params)
    engine.time.set_scale(1.0)
    engine.tactical.clear()
    ui_skin.apply()

    self.headless_smoke = params and params.headless_smoke or false
    self.bf        = battlefield.build({ cam_x = 0.0, cam_z = 14.0 })
    self.models    = regiment.load_scene_models()
    self.regiments = regiment.spawn_skirmish_armies(self.models)
    self.sel_state = selection.new()
    self.ord_state = orders.new()
    self.hud       = battle_hud.new()
    self.selected  = {}

    -- Pre-select 1st & 2nd Swords so RMB drag can be tested immediately
    for _, r in ipairs(self.regiments) do
        if r.is_player and r.archetype == "swordsman" then
            r.selected = true
        end
    end
    self.selected = selection.get_selected(self.regiments)

    if self.headless_smoke then
        orders.issue_quick_move(self.ord_state, self.selected, 0.0, 4.0, true)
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
        _G.SKI_RTS_HEADLESS_SMOKE.advance("t03_formations_drag")
    end

    if engine.input.is_pressed("esc") then
        sfx.play_ui("ui_click")
        engine.scene.load("hub")
        return
    end

    if engine.input.is_pressed("pause") then
        battle_hud.toggle_pause(self.hud)
    end

    local rts = engine.camera.get_rts()
    sfx.update_wind_for_altitude(rts.zoom_t)

    local hud_blocked = battle_hud.is_mouse_over_hud(self.hud)
    local alt_lock = engine.input.is_down("alt") and (#self.selected > 0)

    if not alt_lock and not self.ord_state.alt_dragging then
        self.selected = selection.update(self.sel_state, self.regiments, hud_blocked)
    else
        self.selected = selection.get_selected(self.regiments)
    end

    orders.update(self.ord_state, self.selected, hud_blocked)
    regiment.update_all(self.regiments, dt)

    engine.tactical.clear()
    regiment.draw_tactical_overlays(self.regiments, self.sel_state.tactical_peek)
    orders.draw_ghost_overlays(self.ord_state)
end

function scene:on_draw_ui()
    regiment.draw_floating_banners(self.regiments)
    selection.draw_marquee(self.sel_state)

    self.hud.hud_rects = {}

    -- Top-left control guide
    local top = engine.ui.anchor_rect("top_left", 14, 14, 430, 144)
    self.hud.hud_rects[#self.hud.hud_rects + 1] = top
    engine.ui.panel(top)
    engine.ui.label("T03: FORMATIONS, RMB DRAG & MARCH", top.x + 16, top.y + 12, 15, tuning.colors.gold, "left", ui_skin.fonts.header)
    engine.ui.label("RMB Click: March   |   RMB 2xClick: Run / Charge",
                    top.x + 16, top.y + 38, 14, tuning.colors.parchment, "left", ui_skin.fonts.body)
    engine.ui.label("RMB Hold + Drag: Set Width, Depth & Facing Ghosts",
                    top.x + 16, top.y + 62, 14, tuning.colors.gold_soft, "left", ui_skin.fonts.body)
    engine.ui.label("Alt + Drag: Locked Group Move   |   R: Run   H: Halt",
                    top.x + 16, top.y + 86, 13, tuning.colors.parchment, "left", ui_skin.fonts.body)
    engine.ui.label("2xClick Unit Card: Jump Camera   |   P: Tactical Pause",
                    top.x + 16, top.y + 110, 13, tuning.colors.parchment, "left", ui_skin.fonts.body)

    -- Top-right navigation
    local nav = engine.ui.anchor_rect("top_right", 14, 14, 196, 102)
    self.hud.hud_rects[#self.hud.hud_rects + 1] = nav
    engine.ui.panel(nav)
    if engine.ui.button({ x = nav.x + 14, y = nav.y + 12, w = 168, h = 34 }, "Next: T04 Full HUD", { font = ui_skin.fonts.header }) then
        sfx.play_ui("ui_order")
        engine.scene.load("t04_hud_unit_cards")
    end
    if engine.ui.button({ x = nav.x + 14, y = nav.y + 54, w = 168, h = 34 }, "Back to Hub", { font = ui_skin.fonts.header }) then
        sfx.play_ui("ui_click")
        engine.scene.load("hub")
    end

    -- Order feedback banner
    if self.ord_state.order_status_time > 0.0 and self.ord_state.order_status_text ~= "" then
        local vw = engine.ui.virtual_size()
        engine.ui.label(self.ord_state.order_status_text, vw * 0.5, 22, 18, tuning.colors.gold, "center", ui_skin.fonts.header)
    end

    -- Production elevating unit card strip (includes double-click camera jump!)
    battle_hud.draw_unit_card_strip(self.hud, self.regiments)
end

return scene
'@

# =============================================================================
# 5. scenes/tests/t04_hud_unit_cards.lua
# =============================================================================
Write-GameFile -RelPath "scenes/tests/t04_hud_unit_cards.lua" -Content @'
-- T04: Complete Total War Battle HUD, Clickable Minimap, Balance Bar, Speed Controls & Stance Tray
-- Thin harness mounting all production Phase 3A + 3B modules.
local ui_skin     = require("shared.ui_skin")
local sfx         = require("shared.sfx")
local battlefield = require("shared.battlefield")
local regiment    = require("shared.regiment")
local selection   = require("shared.selection")
local orders      = require("shared.orders")
local battle_hud  = require("shared.battle_hud")

local scene = {}

function scene:on_enter(params)
    engine.time.set_scale(1.0)
    engine.tactical.clear()
    ui_skin.apply()

    self.headless_smoke = params and params.headless_smoke or false
    self.bf        = battlefield.build({ cam_x = 0.0, cam_z = 12.0 })
    self.models    = regiment.load_scene_models()
    self.regiments = regiment.spawn_skirmish_armies(self.models)
    self.sel_state = selection.new()
    self.ord_state = orders.new()
    self.hud       = battle_hud.new()
    self.selected  = {}

    -- Select Longbowmen & Swords initially so Stance Tray + Firing Arc are immediately visible
    for _, r in ipairs(self.regiments) do
        if r.is_player and (r.archetype == "archer" or r.name == "1st Swords") then
            r.selected = true
        end
    end
    self.selected = selection.get_selected(self.regiments)

    sfx.start_battlefield_wind()
    if not self.headless_smoke then
        sfx.play_horn(0.40)
    end
end

function scene:on_exit()
    engine.tactical.clear()
    sfx.stop_battlefield_wind()
    engine.time.set_scale(1.0)
end

function scene:on_update(dt)
    if self.headless_smoke and _G.SKI_RTS_HEADLESS_SMOKE then
        _G.SKI_RTS_HEADLESS_SMOKE.advance("t04_hud_unit_cards")
    end

    if engine.input.is_pressed("esc") then
        sfx.play_ui("ui_click")
        engine.scene.load("hub")
        return
    end

    if engine.input.is_pressed("pause") then
        battle_hud.toggle_pause(self.hud)
    end

    local rts = engine.camera.get_rts()
    sfx.update_wind_for_altitude(rts.zoom_t)

    local hud_blocked = battle_hud.is_mouse_over_hud(self.hud)
    local alt_lock = engine.input.is_down("alt") and (#self.selected > 0)

    if not alt_lock and not self.ord_state.alt_dragging then
        self.selected = selection.update(self.sel_state, self.regiments, hud_blocked)
    else
        self.selected = selection.get_selected(self.regiments)
    end

    orders.update(self.ord_state, self.selected, hud_blocked)
    regiment.update_all(self.regiments, dt)

    engine.tactical.clear()
    regiment.draw_tactical_overlays(self.regiments, self.sel_state.tactical_peek)
    orders.draw_ghost_overlays(self.ord_state)
end

function scene:on_draw_ui()
    regiment.draw_floating_banners(self.regiments)
    selection.draw_marquee(self.sel_state)
    battle_hud.draw_all(self.hud, self.regiments, self.selected, self.ord_state, "T04: FULL BATTLE HUD")
end

return scene
'@

# =============================================================================
# 6. Update main.lua (register t03 & t04 + extend headless CI smoke check)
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

-- Headless CI smoke harness: verifies t01 -> t02 -> t03 (marching) -> t04 (full HUD)
if engine.headless then
    local smoke_stage = 0
    local smoke_frames = 0
    engine.scene.register("_headless_smoke", {
        on_enter = function()
            engine.log("[SkiTotalWar] Headless smoke test starting (t01 -> t04)...")
            engine.scene.load("t01_battlefield_cam", { headless_smoke = true })
        end,
    })
    _G.SKI_RTS_HEADLESS_SMOKE = {
        advance = function(current_name)
            smoke_frames = smoke_frames + 1
            if current_name == "t01_battlefield_cam" and smoke_frames >= 6 and smoke_stage == 0 then
                smoke_stage = 1; smoke_frames = 0
                engine.scene.load("t02_mouse_selection", { headless_smoke = true })
            elseif current_name == "t02_mouse_selection" and smoke_frames >= 6 and smoke_stage == 1 then
                smoke_stage = 2; smoke_frames = 0
                engine.scene.load("t03_formations_drag", { headless_smoke = true })
            elseif current_name == "t03_formations_drag" and smoke_frames >= 12 and smoke_stage == 2 then
                smoke_stage = 3; smoke_frames = 0
                engine.scene.load("t04_hud_unit_cards", { headless_smoke = true })
            elseif current_name == "t04_hud_unit_cards" and smoke_frames >= 8 and smoke_stage == 3 then
                smoke_stage = 4
                engine.log("[SkiTotalWar] Headless smoke test PASSED (t01 + t02 + t03 + t04 verified).")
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
# 7. Update scenes/hub.lua (unlock T03 & T04 buttons)
# =============================================================================
$hubPath = Join-Path $GameRoot "scenes\hub.lua"
if (Test-Path $hubPath) {
    $hubTxt = ([System.IO.File]::ReadAllText($hubPath) -replace "`r`n", "`n")
    $hubTxt = $hubTxt -replace '(\{ id = "t03_formations_drag",[^}]+)ready = false,', '$1ready = true, '
    $hubTxt = $hubTxt -replace '(\{ id = "t04_hud_unit_cards",[^}]+)ready = false,',  '$1ready = true, '
    [System.IO.File]::WriteAllText($hubPath, $hubTxt, $Utf8NoBom)
    Write-Host "  [PATCH] games/ski_total_war/scenes/hub.lua (unlocked T03 & T04)" -ForegroundColor Green
}

Write-Host "`nPhase 3B complete!" -ForegroundColor Green
Write-Host "  1) Headless CI check: .\cmake-build-debug\ski.exe --headless games\ski_total_war" -ForegroundColor Yellow
Write-Host "  2) Launch windowed:   .\cmake-build-debug\ski.exe games\ski_total_war" -ForegroundColor Yellow