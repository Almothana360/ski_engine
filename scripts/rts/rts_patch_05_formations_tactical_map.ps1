#Requires -Version 5.1
<#
.SYNOPSIS
  Patch 05 - Anti-Blob Reforming & Spacing, Full-Body Zoomed Selection, Hideable Unit Stats Panel,
  Bird's-Eye Tactical View, Deployment Phase + Fading Terrain Marker Tool, and General Unit.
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

Write-Host "=== Patch 05: Formations Fix, Full-Body Picking, Stats Panel, Bird's-Eye, Marker & General ===" -ForegroundColor Yellow

# =============================================================================
# 1. shared/tuning.lua (wider spacing, Bird's-Eye camera altitude, General archetype)
# =============================================================================
Write-GameFile -RelPath "shared/tuning.lua" -Content @'
-- Central game tuning, 60-30-10 color palette, camera configs & archetype stats
local M = {}

M.colors = {
    -- 60% muted olive-meadow ground
    terrain_tint    = { 122, 138, 86, 255 },
    -- 30% desaturated props & parchment UI
    parchment       = { 236, 224, 196, 255 },
    ink_dark        = { 24, 22, 20, 235 },
    gold            = { 238, 198, 92, 255 },
    gold_soft       = { 210, 178, 108, 255 },
    -- 10% high-contrast faction heraldry & tactical cues
    player_primary  = { 58, 128, 224, 255 },
    player_tint     = { 215, 232, 255, 255 },
    general_tint    = { 255, 240, 196, 255 },
    enemy_primary   = { 208, 56, 56, 255 },
    enemy_tint      = { 255, 208, 204, 255 },
    enemy_gen_tint  = { 255, 188, 176, 255 },
    select_ring     = { 104, 240, 138, 235 },
    select_fill     = { 90, 228, 124, 38 },
    hover_ring      = { 248, 224, 118, 220 },
    enemy_ring      = { 232, 82, 74, 215 },
    enemy_fill      = { 224, 68, 62, 32 },
    general_aura    = { 248, 212, 88, 175 },
    arc_stroke      = { 248, 214, 96, 190 },
    arc_fill        = { 248, 214, 96, 36 },
    hp_green        = { 86, 214, 108, 255 },
    morale_gold     = { 242, 204, 82, 255 },
    marquee_fill    = { 240, 198, 86, 36 },
    marquee_border  = { 248, 212, 96, 240 },
    deploy_stroke   = { 92, 178, 248, 205 },
    deploy_fill     = { 72, 152, 240, 26 },
}

M.battlefield = {
    size_x          = 160.0,
    size_z          = 160.0,
    max_y           = 1.8,
    grid_res        = 64,
    sun_azimuth_deg = 42.0,
    sun_elev_deg    = 36.0,
    sun_color       = { 0.98, 0.94, 0.84 },
    sky_horizon     = { 0.74, 0.84, 0.90 },
    sky_mid         = { 0.44, 0.67, 0.86 },
    sky_zenith      = { 0.19, 0.42, 0.70 },
    ground_bounce   = { 0.24, 0.34, 0.20 },
    fog_start       = 56.0,
    fog_density     = 0.010,
    outline_width   = 0.0025,
    outline_color   = { 0.09, 0.09, 0.12 },
}

-- Total War RTS Camera: smooth transition from eye-level (6.5m) up to full Bird's-Eye overview (125m, 82 deg)
M.camera_battle = {
    altitude           = 28.0,
    min_altitude       = 6.5,
    max_altitude       = 125.0,
    birdseye_threshold = 86.0,
    birdseye_altitude  = 118.0,
    tactical_altitude  = 30.0,
    pitch_low_deg      = 22.0,
    pitch_high_deg     = 82.0,
    pitch_offset_deg   = 0.0,
    yaw_deg            = 0.0,
    pan_speed_min      = 16.0,
    pan_speed_max      = 88.0,
    fast_pan_mult      = 2.0,
    zoom_speed         = 0.16,
    rotate_speed_deg   = 78.0,
    mmb_yaw_sens       = 0.26,
    mmb_pitch_sens     = 0.18,
    edge_scroll_margin = 14.0,
    damping            = 10.5,
    target_y_offset    = 1.1,
    min_x              = -68.0,
    max_x              = 68.0,
    min_z              = -68.0,
    max_z              = 68.0,
    clamp_to_bounds    = true,
    clamp_to_terrain   = true,
    allow_wasd         = true,
    allow_qe_rotate    = true,
    allow_edge_scroll  = true,
    allow_mmb_orbit    = true,
    allow_wheel_zoom   = true,
}

-- Unit Archetypes (wider soldier spacing + separation radii + vertical hit height + General)
M.archetypes = {
    swordsman = {
        id             = "swordsman",
        name           = "Swordsmen",
        short          = "SWD",
        model_key      = "swordsman",
        men            = 24,
        default_cols   = 8,
        spacing_x      = 1.65,
        spacing_z      = 1.80,
        sep_radius     = 0.72,
        hit_height     = 2.05,
        hit_radius     = 0.55,
        jitter         = 0.16,
        scale          = 0.95,
        walk_speed     = 3.4,
        run_speed      = 6.2,
        turn_rate_deg  = 210.0,
        hp             = 100,
        morale         = 100,
        attack         = 18,
        defense        = 16,
        range          = 1.8,
        portrait_key   = "portrait_swordsman",
    },
    spearman = {
        id             = "spearman",
        name           = "Spearmen",
        short          = "SPR",
        model_key      = "spearman",
        men            = 24,
        default_cols   = 8,
        spacing_x      = 1.62,
        spacing_z      = 1.78,
        sep_radius     = 0.72,
        hit_height     = 2.15,
        hit_radius     = 0.56,
        jitter         = 0.14,
        scale          = 0.96,
        walk_speed     = 3.2,
        run_speed      = 5.7,
        turn_rate_deg  = 190.0,
        hp             = 105,
        morale         = 105,
        attack         = 15,
        defense        = 20,
        anti_cav_mult  = 2.2,
        range          = 2.2,
        portrait_key   = "portrait_spearman",
    },
    archer = {
        id             = "archer",
        name           = "Archers",
        short          = "ARC",
        model_key      = "archer",
        men            = 18,
        default_cols   = 9,
        spacing_x      = 1.80,
        spacing_z      = 1.90,
        sep_radius     = 0.76,
        hit_height     = 2.00,
        hit_radius     = 0.54,
        jitter         = 0.20,
        scale          = 0.92,
        walk_speed     = 3.5,
        run_speed      = 6.4,
        turn_rate_deg  = 230.0,
        hp             = 75,
        morale         = 85,
        attack         = 12,
        defense        = 8,
        range          = 34.0,
        min_range      = 4.5,
        arc_sweep_deg  = 74.0,
        portrait_key   = "portrait_archer",
    },
    cavalry = {
        id             = "cavalry",
        name           = "Knights",
        short          = "CAV",
        model_key      = "cavalry",
        men            = 12,
        default_cols   = 6,
        spacing_x      = 2.65,
        spacing_z      = 3.10,
        sep_radius     = 1.18,
        hit_height     = 2.65,
        hit_radius     = 0.95,
        jitter         = 0.24,
        scale          = 0.62,
        walk_speed     = 5.2,
        run_speed      = 10.8,
        turn_rate_deg  = 145.0,
        hp             = 145,
        morale         = 115,
        attack         = 24,
        charge_bonus   = 26,
        defense        = 15,
        range          = 2.4,
        portrait_key   = "portrait_cavalry",
    },
    general = {
        id             = "general",
        name           = "General's Guard",
        short          = "GEN",
        model_key      = "cavalry",
        is_general     = true,
        aura_radius    = 18.0,
        men            = 8,
        default_cols   = 4,
        spacing_x      = 2.75,
        spacing_z      = 3.15,
        sep_radius     = 1.24,
        hit_height     = 2.85,
        hit_radius     = 1.02,
        jitter         = 0.18,
        scale          = 0.68,
        walk_speed     = 5.5,
        run_speed      = 11.2,
        turn_rate_deg  = 155.0,
        hp             = 190,
        morale         = 150,
        attack         = 28,
        charge_bonus   = 30,
        defense        = 22,
        range          = 2.5,
        portrait_key   = "portrait_cavalry",
        abilities      = {
            { id = "rally",   name = "Rally",   desc = "Restore nearby morale (Phase 3D)", cooldown = 45.0 },
            { id = "inspire", name = "Inspire", desc = "+20% melee boost aura (Phase 3D)",  cooldown = 60.0 },
        },
    },
}

return M
'@

# =============================================================================
# 2. shared/battlefield.lua (dynamic altitude fog so Bird's-Eye stays crystal clear)
# =============================================================================
Write-GameFile -RelPath "shared/battlefield.lua" -Content @'
-- Production Battlefield Setup: Semi-Flat 60-30-10 Terrain, Lighting & Bird's-Eye Fog Scaling
local manifest = require("shared.assets_manifest")
local tuning   = require("shared.tuning")

local M = {}

local function deterministic_rand(seed)
    local x = math.sin(seed * 12.9898 + 78.233) * 43758.5453
    return x - math.floor(x)
end

-- Smoothly pushes horizon fog back as camera climbs into Bird's-Eye overview
function M.update_for_camera(rts)
    if not rts then return end
    local bf = tuning.battlefield
    local extra_alt = math.max(0.0, (rts.altitude or 28.0) - 34.0)
    local fog_start = bf.fog_start + extra_alt * 1.95
    local fog_dens  = bf.fog_density / (1.0 + extra_alt * 0.015)
    engine.env.set_fog(true, fog_start, fog_dens)
end

function M.is_birdseye(rts)
    if not rts then return false end
    return (rts.altitude or 0.0) >= (tuning.camera_battle.birdseye_threshold or 86.0)
end

function M.build(opts)
    opts = opts or {}
    local bf = tuning.battlefield

    engine.terrain.create_hills(
        bf.grid_res,
        bf.size_x,
        opts.max_y or bf.max_y,
        bf.size_z,
        0.0,
        tuning.colors.terrain_tint,
        false
    )

    engine.env.apply_preset("day")
    engine.env.set_sun_angles(bf.sun_azimuth_deg, bf.sun_elev_deg)
    engine.env.set_sun_color(bf.sun_color)
    engine.env.set_sky_colors(bf.sky_horizon, bf.sky_mid, bf.sky_zenith)
    engine.env.set_ground_bounce(bf.ground_bounce)
    engine.env.set_fog(true, bf.fog_start, bf.fog_density)
    engine.env.set_clouds(true)
    engine.env.set_outline(true, bf.outline_width, bf.outline_color)
    engine.env.set_style(opts.style or "clean_cel")
    engine.env.set_shadow_bounds(76.0, 58.0, 2.0, 150.0)
    engine.env.clear_point_lights()

    if engine.entity.set_outline_max_dist then
        engine.entity.set_outline_max_dist(28.0)
    end

    engine.particles.clear()
    engine.particles.set_wind(true, 0.85, -0.10, 0.35, 2.4)
    engine.particles.prewarm_leaves(0.0, 3.0, 0.0, 18)

    local env_paths = manifest.models.env
    local tree_models = {
        engine.assets.load_model(env_paths.tree_oak_1,  { build_outline = false }),
        engine.assets.load_model(env_paths.tree_oak_2,  { build_outline = false }),
        engine.assets.load_model(env_paths.tree_pine_1, { build_outline = false }),
        engine.assets.load_model(env_paths.tree_pine_2, { build_outline = false }),
    }
    local bush_model = engine.assets.load_model(env_paths.bush_1, { build_outline = false })
    local rock_models = {
        engine.assets.load_model(env_paths.rock_1, { build_outline = true }),
        engine.assets.load_model(env_paths.rock_2, { build_outline = true }),
    }

    local props = {}
    local tree_count = opts.tree_count or 44
    for i = 1, tree_count do
        local r1 = deterministic_rand(i * 3.1 + 1.0)
        local r2 = deterministic_rand(i * 5.7 + 2.0)
        local r3 = deterministic_rand(i * 7.3 + 4.0)

        local x, z
        if i <= 26 then
            local side = (i % 2 == 0) and 1.0 or -1.0
            x = side * (42.0 + r1 * 28.0)
            z = (r2 - 0.5) * 118.0
        else
            local side = (i % 2 == 0) and 1.0 or -1.0
            x = (r1 - 0.5) * 126.0
            z = side * (50.0 + r2 * 20.0)
        end

        if engine.terrain.is_inside(x, z) then
            local y = engine.terrain.get_height(x, z)
            local mdl = tree_models[(i % #tree_models) + 1]
            if mdl then
                local sc = 0.85 + r3 * 0.55
                local id = engine.entity.spawn({
                    model       = mdl,
                    position    = { x, y - 0.10, z },
                    rotation    = { 0, r1 * 360.0, 0 },
                    scale       = sc,
                    tint        = { 218, 224, 210, 255 },
                    outline     = false,
                    cast_shadow = true,
                    wind_sway   = 0.14 + r3 * 0.08,
                })
                if id then props[#props + 1] = id end
            end
        end
    end

    for i = 1, 18 do
        local r1 = deterministic_rand(100 + i * 4.3)
        local r2 = deterministic_rand(200 + i * 6.1)
        local side = (i % 2 == 0) and 1.0 or -1.0
        local x = side * (34.0 + r1 * 32.0)
        local z = (r2 - 0.5) * 108.0
        if engine.terrain.is_inside(x, z) then
            local y = engine.terrain.get_height(x, z)
            local mdl = (i % 3 == 0) and bush_model or rock_models[(i % #rock_models) + 1]
            if mdl then
                local id = engine.entity.spawn({
                    model       = mdl,
                    position    = { x, y - 0.06, z },
                    rotation    = { 0, r2 * 360.0, 0 },
                    scale       = 0.80 + r1 * 0.65,
                    tint        = { 205, 206, 198, 255 },
                    outline     = (i % 3 ~= 0),
                    cast_shadow = true,
                    wind_sway   = (i % 3 == 0) and 0.16 or 0.0,
                })
                if id then props[#props + 1] = id end
            end
        end
    end

    engine.camera.set_mode("rts")
    local cam_cfg = {}
    for k, v in pairs(tuning.camera_battle) do cam_cfg[k] = v end
    if opts.altitude then cam_cfg.altitude = opts.altitude end
    engine.camera.set_rts(cam_cfg)
    engine.camera.jump_to(opts.cam_x or 0.0, opts.cam_z or 6.0, true)

    return {
        props = props,
    }
end

return M
'@

# =============================================================================
# 3. shared/regiment.lua (2-opt non-crossing slot matching, pairwise separation, General unit, instant deploy)
# =============================================================================
Write-GameFile -RelPath "shared/regiment.lua" -Content @'
-- Production Regiment & Soldier Module
-- Features: 2-opt non-crossing slot assignment (clean 180-deg rank turns), pairwise soldier separation,
-- 4-bucket GPU pose sharing, General's Guard unit & aura, instant deployment reposition, per-soldier rings.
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
    local start_frame = 0.0
    if loop and fc > 1 then
        start_frame = ((global_anim_clock * s.anim_fps) + (s.bucket * 0.25 * fc)) % fc
    end
    engine.entity.play_anim(s.entity, clip_idx, loop, s.anim_fps, start_frame)
end

-- Minimizes total squared travel distance via fast 2-opt swaps so soldier paths NEVER cross
-- when reversing direction (eliminates the blob/clumping effect on 180-degree turns!).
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
        -- General stands slightly larger at the front-center slot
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

    -- Deep-copy General ability stubs so each General tracks independent cooldowns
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

    -- Player Army (South, facing North) — includes dedicated General's Guard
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

    -- Enemy Army (North, facing South) — includes Enemy Warlord General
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

local function clamp_to_bounds(x, z, bounds)
    local min_x = bounds and bounds.min_x or -(tuning.battlefield.size_x * 0.5 - 6.0)
    local max_x = bounds and bounds.max_x or  (tuning.battlefield.size_x * 0.5 - 6.0)
    local min_z = bounds and bounds.min_z or -(tuning.battlefield.size_z * 0.5 - 6.0)
    local max_z = bounds and bounds.max_z or  (tuning.battlefield.size_z * 0.5 - 6.0)
    return math.max(min_x, math.min(max_x, x)), math.max(min_z, math.min(max_z, z))
end

-- Instant placement for Deployment Phase (snaps regiment cleanly inside deployment box)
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
                s.step_delay = 0.0; s.moving   = false
                if s.entity then
                    engine.entity.set_position(s.entity, s.x, s.y, s.z)
                    engine.entity.set_rotation(s.entity, 0.0, s.yaw_deg, 0.0)
                end
                set_soldier_anim(reg, s, "idle")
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
    reg.order.active = false
    reg.order.slots  = nil

    if reg.banner_entity then
        local rad = math.rad(yaw_deg)
        reg.banner_x = cx - math.sin(rad) * ((rows * 0.5 + 0.45) * arch.spacing_z)
        reg.banner_z = cz - math.cos(rad) * ((rows * 0.5 + 0.45) * arch.spacing_z)
        local by = has_terrain and engine.terrain.get_height(reg.banner_x, reg.banner_z) or 0.0
        engine.entity.set_position(reg.banner_entity, reg.banner_x, by, reg.banner_z)
        engine.entity.set_rotation(reg.banner_entity, 0.0, yaw_deg, 0.0)
    end
end

-- Issues a formation march/run order with 2-opt non-crossing slot matching
function M.issue_move_order(reg, cx, cz, yaw_deg, cols, run)
    if not reg or reg.alive_count <= 0 then return end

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

-- Per-frame movement with pairwise personal-space separation (eliminates unit blobbing!)
function M.update_all(regiments, dt)
    if dt <= 0.0 then return end
    global_anim_clock = global_anim_clock + dt
    if global_step_sfx_cd > 0.0 then
        global_step_sfx_cd = global_step_sfx_cd - dt
    end

    local has_terrain = engine.terrain.is_loaded()

    for _, reg in ipairs(regiments) do
        if reg.alive_count > 0 then
            -- Tick General ability cooldowns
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
                        local des_vx = (dx / dist) * max_speed
                        local des_vz = (dz / dist) * max_speed

                        -- Soft separation push from nearby squadmates so soldiers walk around each other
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
                        s.yaw_deg = step_angle_deg(s.yaw_deg, move_yaw, turn_rate * dt)

                        local ang_err = math.abs(wrap_angle_deg(move_yaw - s.yaw_deg))
                        local turn_factor = (ang_err > 65.0) and 0.50 or 1.0
                        local step_scale = math.min(1.0, dist / math.max(0.001, spd * dt)) * turn_factor

                        s.x = s.x + vx * dt * step_scale
                        s.z = s.z + vz * dt * step_scale
                        s.y = has_terrain and engine.terrain.get_height(s.x, s.z) or 0.0

                        if s.entity then
                            engine.entity.set_position(s.entity, s.x, s.y, s.z)
                            engine.entity.set_rotation(s.entity, 0.0, s.yaw_deg, 0.0)
                        end
                        set_soldier_anim(reg, s, is_run and "run" or "walk")
                    end
                else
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

            reg.alive_count  = ln
            reg.moving_count = moving_n

            if ln > 0 then
                reg.x = sum_x / ln
                reg.z = sum_z / ln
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
                    -- Clean NATO-style battlefield footprint rectangle in Bird's-Eye planning mode (fast & readable!)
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

                -- General's Command Aura Ring (dashed gold circle)
                if reg.is_general and reg.aura_radius > 0.0 and (reg.selected or tactical_peek or birdseye_mode) then
                    engine.tactical.ring(reg.x, reg.z, reg.aura_radius, {
                        thickness  = 0.24,
                        color      = tuning.colors.general_aura,
                        fill_color = { 244, 206, 88, 16 },
                        dashed     = true,
                        segments   = 44,
                    })
                end

                -- Crisp facing arrow ahead of front rank
                local rad = math.rad(reg.yaw_deg)
                local fx, fz = math.sin(rad), math.cos(rad)
                local front = reg.half_d + 0.35
                engine.tactical.arrow(
                    reg.x + fx * front,         reg.z + fz * front,
                    reg.x + fx * (front + 2.4), reg.z + fz * (front + 2.4),
                    { width = 0.26, head_width = 0.92, head_length = 1.10, color = ring_col }
                )

                -- Active move-order path arrow + destination pips
                if reg.order and reg.order.active then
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
                    local lbl_col = reg.is_general and tuning.colors.gold or tuning.colors.parchment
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
# 4. shared/selection.lua (full-body feet-to-head per-soldier screen hitbox picking!)
# =============================================================================
Write-GameFile -RelPath "shared/selection.lua" -Content @'
-- Production PC RTS Mouse Selection & Control Group Controller
-- Fixes close-up picking: tests full-body feet-to-head screen hitboxes on every living soldier!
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

-- Tests full vertical body (feet -> head/shoulders/weapon) of every living soldier in screen space,
-- plus floating regiment banners and ground footprint fallback.
function M.pick_regiment_at_mouse(regiments, mx, my, wx, wz, has_world)
    local best = nil
    local best_depth = 1e9
    local cam_x, cam_y, cam_z = engine.camera.get_position()

    -- 1. Per-soldier full-body vertical screen-space hitbox (works cleanly at max eye-level zoom!)
    for _, reg in ipairs(regiments) do
        if reg.alive_count > 0 then
            local h_world = (reg.arch and reg.arch.hit_height) or 2.1
            local r_ratio = ((reg.arch and reg.arch.hit_radius) or 0.55) / math.max(0.5, h_world)

            for _, s in ipairs(reg.soldiers) do
                if s.alive then
                    local vis_b, bx, by = engine.camera.world_to_screen(s.x, s.y, s.z)
                    local vis_t, tx, ty = engine.camera.world_to_screen(s.x, s.y + h_world, s.z)
                    if vis_b and vis_t then
                        local top_y = math.min(by, ty) - 6.0
                        local bot_y = math.max(by, ty) + 4.0
                        local h_px  = math.max(14.0, bot_y - top_y)
                        local half_w = math.max(10.0, h_px * r_ratio * 0.85)
                        local cx = 0.5 * (bx + tx)

                        if mx >= (cx - half_w) and mx <= (cx + half_w) and my >= top_y and my <= bot_y then
                            local d2 = (s.x - cam_x) ^ 2 + (s.y - cam_y) ^ 2 + (s.z - cam_z) ^ 2
                            if d2 < best_depth then
                                best_depth = d2
                                best = reg
                            end
                        end
                    end
                end
            end
        end
    end
    if best then return best end

    -- 2. Check floating regiment banner badge
    local best_score = 1e9
    for _, reg in ipairs(regiments) do
        if reg.alive_count > 0 then
            local vis, sx, sy = engine.camera.world_to_screen(reg.x, reg.y + 3.4, reg.z)
            if vis then
                if math.abs(mx - sx) <= 44.0 and my >= (sy - 36.0) and my <= (sy + 6.0) then
                    local d2 = (sx - mx) ^ 2 + (sy - my) ^ 2
                    if d2 < best_score then
                        best_score = d2
                        best = reg
                    end
                end
            end
        end
    end
    if best then return best end

    -- 3. Ground footprint radius fallback (helpful in Bird's-Eye view)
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

-- Checks if any living soldier (or center) of a regiment falls inside screen marquee box
local function regiment_in_marquee(reg, x0, y0, x1, y1)
    local vis, sx, sy = engine.camera.world_to_screen(reg.x, reg.y + 1.1, reg.z)
    if vis and sx >= x0 and sx <= x1 and sy >= y0 and sy <= y1 then
        return true
    end
    for _, s in ipairs(reg.soldiers) do
        if s.alive then
            local sv, ssx, ssy = engine.camera.world_to_screen(s.x, s.y + 1.0, s.z)
            if sv and ssx >= x0 and ssx <= x1 and ssy >= y0 and ssy <= y1 then
                return true
            end
        end
    end
    return false
end

function M.update(state, regiments, hud_blocked)
    local mx, my = engine.input.mouse_pos()
    local wx, _, wz, has_world = engine.input.mouse_world()
    local shift_down = engine.input.is_down("shift")
    local ctrl_down  = engine.input.is_down("ctrl")
    local now        = engine.time.unscaled_elapsed()

    state.tactical_peek = engine.input.is_down("space")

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

    if not hud_blocked and engine.input.is_pressed("lmb") then
        state.dragging     = true
        state.drag_start_x = mx
        state.drag_start_y = my
        state.drag_curr_x  = mx
        state.drag_curr_y  = my
    end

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
                if reg.is_player and reg.alive_count > 0 and regiment_in_marquee(reg, x0, y0, x1, y1) then
                    reg.hovered = true
                end
            end
        end
    end

    if state.dragging and engine.input.is_released("lmb") then
        state.dragging = false
        local dx = math.abs(state.drag_curr_x - state.drag_start_x)
        local dy = math.abs(state.drag_curr_y - state.drag_start_y)

        if dx >= state.drag_threshold or dy >= state.drag_threshold then
            local x0 = math.min(state.drag_start_x, state.drag_curr_x)
            local x1 = math.max(state.drag_start_x, state.drag_curr_x)
            local y0 = math.min(state.drag_start_y, state.drag_curr_y)
            local y1 = math.max(state.drag_start_y, state.drag_curr_y)

            if not shift_down then M.clear_selection(regiments) end
            local hits = 0
            for _, reg in ipairs(regiments) do
                if reg.is_player and reg.alive_count > 0 and regiment_in_marquee(reg, x0, y0, x1, y1) then
                    reg.selected = true
                    hits = hits + 1
                end
            end
            if hits > 0 then sfx.play_ui("ui_click", 0.50) end
        else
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

    if engine.input.is_pressed("select_all") then
        for _, reg in ipairs(regiments) do
            if reg.is_player and reg.alive_count > 0 then
                reg.selected = true
            end
        end
        sfx.play_ui("ui_switch", 0.50)
    end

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
'@

# =============================================================================
# 5. shared/tactical_draw.lua (NEW - Multiplayer Planning Marker & Fading Terrain Strokes)
# =============================================================================
Write-GameFile -RelPath "shared/tactical_draw.lua" -Content @'
-- Production Multiplayer Tactical Planning Marker (Deployment Phase & Bird's-Eye Drawing)
-- Lets players draw temporary terrain-hugging lines & ping spots that automatically fade out.
-- Serializable stroke/ping table structure ready for ENet multiplayer broadcast.
local sfx = require("shared.sfx")

local M = {}

local STROKE_TTL = 8.5   -- Seconds before drawn plan fades out completely
local PING_TTL   = 6.0   -- Seconds before spot marker fades out
local MIN_SEG_DIST = 1.8 -- World units between vertices (keeps command buffer lean)
local MAX_STROKES  = 16
local MAX_PINGS    = 12

function M.new()
    return {
        enabled       = false,
        drawing       = false,
        active_stroke = nil,
        strokes       = {},
        pings         = {},
        color_rgb     = { 248, 212, 86 }, -- Allied gold planning chalk
    }
end

function M.set_enabled(state, enabled)
    state.enabled = enabled and true or false
    if not state.enabled then
        state.drawing       = false
        state.active_stroke = nil
    end
end

function M.toggle(state)
    M.set_enabled(state, not state.enabled)
    sfx.play_ui("ui_switch", 0.45)
end

function M.clear_all(state)
    state.strokes       = {}
    state.pings         = {}
    state.drawing       = false
    state.active_stroke = nil
end

-- Network-ready ingestion helpers (usable locally or from ENet packets)
function M.add_ping(state, x, z, rgb)
    local c = rgb or state.color_rgb
    state.pings[#state.pings + 1] = {
        x       = x,
        z       = z,
        r       = c[1], g = c[2], b = c[3],
        age     = 0.0,
        ttl     = PING_TTL,
    }
    if #state.pings > MAX_PINGS then
        table.remove(state.pings, 1)
    end
end

function M.update(state, hud_blocked)
    local dt_u = engine.time.unscaled_dt()

    -- Expire old strokes & pings smoothly (uses unscaled dt so drawings fade even while paused/deploying)
    for i = #state.strokes, 1, -1 do
        local st = state.strokes[i]
        st.age = st.age + dt_u
        if st.age >= st.ttl then
            table.remove(state.strokes, i)
        end
    end
    for i = #state.pings, 1, -1 do
        local pg = state.pings[i]
        pg.age = pg.age + dt_u
        if pg.age >= pg.ttl then
            table.remove(state.pings, i)
        end
    end

    if not state.enabled then return false end

    local wx, _, wz, has_world = engine.input.mouse_world()

    if not hud_blocked and has_world and engine.input.is_pressed("lmb") then
        state.drawing = true
        state.active_stroke = {
            points = { { wx, wz } },
            r      = state.color_rgb[1],
            g      = state.color_rgb[2],
            b      = state.color_rgb[3],
            age    = 0.0,
            ttl    = STROKE_TTL,
        }
    end

    if state.drawing and state.active_stroke then
        if has_world and engine.input.is_down("lmb") then
            local pts = state.active_stroke.points
            local last = pts[#pts]
            local dx = wx - last[1]
            local dz = wz - last[2]
            if (dx * dx + dz * dz) >= (MIN_SEG_DIST * MIN_SEG_DIST) and #pts < 48 then
                pts[#pts + 1] = { wx, wz }
            end
        end

        if engine.input.is_released("lmb") then
            local st = state.active_stroke
            state.drawing       = false
            state.active_stroke = nil

            if #st.points >= 2 then
                state.strokes[#state.strokes + 1] = st
                if #state.strokes > MAX_STROKES then
                    table.remove(state.strokes, 1)
                end
                sfx.play_ui("ui_order", 0.35)
            else
                -- Quick click drops a pulsing tactical spot marker
                local pt = st.points[1]
                M.add_ping(state, pt[1], pt[2], state.color_rgb)
                sfx.play_ui("ui_click", 0.50)
            end
        end
    end

    return true
end

local function draw_one_stroke(st)
    local fade = 1.0 - math.max(0.0, (st.age - (st.ttl - 2.2)) / 2.2)
    local a = math.floor(math.max(0.0, math.min(1.0, fade)) * 235)
    if a <= 4 or #st.points < 2 then return end

    engine.tactical.polyline(st.points, {
        width       = 0.55,
        head_width  = 1.90,
        head_length = 2.40,
        arrow_end   = true,
        color       = { st.r, st.g, st.b, a },
        y_offset    = 0.16,
    })
end

function M.draw_overlays(state)
    for _, st in ipairs(state.strokes) do
        draw_one_stroke(st)
    end
    if state.active_stroke and #state.active_stroke.points >= 2 then
        draw_one_stroke(state.active_stroke)
    end

    for _, pg in ipairs(state.pings) do
        local fade = 1.0 - math.max(0.0, (pg.age - (pg.ttl - 1.5)) / 1.5)
        local a = math.floor(math.max(0.0, math.min(1.0, fade)) * 240)
        if a > 4 then
            local pulse = 1.6 + math.sin(pg.age * 7.5) * 0.45
            local col = { pg.r, pg.g, pg.b, a }
            engine.tactical.ring(pg.x, pg.z, pulse, {
                thickness  = 0.30,
                color      = col,
                fill_color = { pg.r, pg.g, pg.b, math.floor(a * 0.20) },
                segments   = 20,
                y_offset   = 0.18,
            })
            engine.tactical.dot(pg.x, pg.z, 0.55, {
                color        = col,
                border_color = { 255, 255, 255, a },
                segments     = 12,
                y_offset     = 0.19,
            })
        end
    end
end

-- Draws the terrain-hugging Allied Deployment Zone border during Deployment Phase
function M.draw_deployment_zone(bounds, color, fill)
    if not bounds then return end
    local c1 = { bounds.min_x, bounds.min_z }
    local c2 = { bounds.max_x, bounds.min_z }
    local c3 = { bounds.max_x, bounds.max_z }
    local c4 = { bounds.min_x, bounds.max_z }
    engine.tactical.polyline({ c1, c2, c3, c4, c1 }, {
        width       = 0.45,
        color       = color or { 92, 178, 248, 210 },
        dashed      = true,
        dash_length = 2.6,
        y_offset    = 0.14,
    })
end

return M
'@

# =============================================================================
# 6. shared/orders.lua (supports instant Deployment Phase repositioning!)
# =============================================================================
Write-GameFile -RelPath "shared/orders.lua" -Content @'
-- Production PC RTS Order Controller
-- Supports: Live Battle orders + instant Deployment Phase repositioning (with bounds clamp).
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

        local seg_center = (n == 1)
            and (total_len * 0.5)
            or  (cursor + per_reg_w * 0.5)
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

function M.update(state, selected, hud_blocked, deploy_opts)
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
    local alt_down = engine.input.is_down("alt")
    local now      = engine.time.unscaled_elapsed()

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
            state.order_status_text = (deploy_opts and deploy_opts.active) and "LOCKED DEPLOY" or "LOCKED FORMATION ADVANCE"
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
            if drag_dist >= state.drag_min_world and #state.ghosts > 0 then
                local force_run = engine.input.is_down("shift")
                for _, g in ipairs(state.ghosts) do
                    local use_run = force_run or g.reg.stance_run
                    apply_unit_placement(g.reg, g.cx, g.cz, g.yaw_deg, g.cols, use_run, deploy_opts)
                end
                sfx.play_ui("ui_order", 0.55)
                if force_run and not (deploy_opts and deploy_opts.active) then sfx.play_horn(0.32) end
                state.order_status_text = string.format("REFORM LINE (%d cols)", state.ghosts[1].cols)
                state.order_status_time = 1.6
            else
                local dprev = math.sqrt(
                    (state.rmb_curr_x - state.last_rmb_x) ^ 2 +
                    (state.rmb_curr_z - state.last_rmb_z) ^ 2
                )
                local is_double = ((now - state.last_rmb_time) <= 0.36) and (dprev < 5.0)
                M.issue_quick_move(state, selected, state.rmb_curr_x, state.rmb_curr_z, is_double and true or nil, deploy_opts)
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
# 7. shared/battle_hud.lua (adds Hideable Unit Stat Panel, Bird's-Eye button, Marker toggle & General abilities)
# =============================================================================
Write-GameFile -RelPath "shared/battle_hud.lua" -Content @'
-- Production Total War Battle HUD (100% Asset-Driven Sprite UI)
-- Includes: Balance of Power + Speed Controls, Clickable Minimap + Bird's-Eye & Marker tools,
-- Elevating Unit Cards (double-click jump), Hideable Selected Unit Stats Panel, and Stance Tray.
local tuning        = require("shared.tuning")
local ui_skin       = require("shared.ui_skin")
local sfx           = require("shared.sfx")
local regiment      = require("shared.regiment")
local selection     = require("shared.selection")
local orders        = require("shared.orders")
local battlefield   = require("shared.battlefield")
local tactical_draw = require("shared.tactical_draw")

local M = {}

function M.new()
    return {
        hud_rects            = {},
        speed_scale          = 1.0,
        last_nonzero_scale   = 1.0,
        last_card_click_id   = nil,
        last_card_click_time = -10.0,
        minimap_dragging     = false,
        show_stats_panel     = true, -- Toggleable with [I] or Hide/Show button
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

function M.toggle_birdseye()
    local rts = engine.camera.get_rts()
    if battlefield.is_birdseye(rts) then
        engine.camera.set_rts({ altitude = tuning.camera_battle.tactical_altitude })
    else
        engine.camera.set_rts({ altitude = tuning.camera_battle.birdseye_altitude })
    end
    sfx.play_ui("ui_switch", 0.45)
end

local function compute_balance(regiments)
    local p_men, e_men = 0, 0
    local p_pwr, e_pwr = 0.0, 0.0
    for _, r in ipairs(regiments) do
        if r.alive_count > 0 then
            local w = (r.archetype == "general") and 2.8 or ((r.archetype == "cavalry") and 2.2 or 1.0)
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

-- 1. Top-Center Balance of Power & Speed Controls (or Deployment Start Battle Bar)
function M.draw_top_bar(hud, regiments, order_state, deploy_opts)
    local ratio, p_men, e_men = compute_balance(regiments)
    local deploying = deploy_opts and deploy_opts.active

    local bar_w, bar_h = 430, 76
    local box = engine.ui.anchor_rect("top_center", 0, 10, bar_w, bar_h)
    hud.hud_rects[#hud.hud_rects + 1] = box
    engine.ui.panel(box)

    local bp = { x = box.x + 18, y = box.y + 11, w = bar_w - 36, h = 16 }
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
        engine.ui.image(ui_skin.tex.bar_fill, { x = inner_x + split_w - 1, y = inner_y - 1, w = 3, h = inner_h + 2 }, tuning.colors.gold)
    end

    engine.ui.label("BLUE  " .. tostring(p_men), bp.x + 4, bp.y + 18, 12, { 155, 208, 255, 255 }, "left", ui_skin.fonts.header)
    engine.ui.label(tostring(e_men) .. "  RED",  bp.x + bp.w - 4, bp.y + 18, 12, { 255, 152, 148, 255 }, "right", ui_skin.fonts.header)

    if deploying then
        local start_r = { x = box.x + (bar_w - 190) * 0.5, y = box.y + 37, w = 190, h = 30 }
        if engine.ui.button(start_r, "START BATTLE", { font = ui_skin.fonts.header }) then
            if deploy_opts.on_start then deploy_opts.on_start() end
        end
    else
        local speeds = {
            { label = "II",   val = 0.0 },
            { label = "0.5x", val = 0.5 },
            { label = "1x",   val = 1.0 },
            { label = "2x",   val = 2.0 },
        }
        local bw, bh, gap = 54, 26, 6
        local total_bw = #speeds * bw + (#speeds - 1) * gap
        local sx = box.x + (bar_w - total_bw) * 0.5
        local sy = box.y + 39

        for i, sp in ipairs(speeds) do
            local r = { x = sx + (i - 1) * (bw + gap), y = sy, w = bw, h = bh }
            local active = (math.abs(hud.speed_scale - sp.val) < 0.05)
            local lbl = active and ("[" .. sp.label .. "]") or sp.label
            if engine.ui.button(r, lbl, { font = ui_skin.fonts.header }) then
                M.set_speed(hud, sp.val)
                sfx.play_ui("ui_switch", 0.48)
            end
        end
    end

    if order_state and order_state.order_status_time > 0.0 and order_state.order_status_text ~= "" then
        local vw = engine.ui.virtual_size()
        engine.ui.label(order_state.order_status_text, vw * 0.5, box.y + bar_h + 6, 15,
                        tuning.colors.gold, "center", ui_skin.fonts.header)
    end
end

-- 2. Top-Right Clickable Minimap + Bird's-Eye View [V] & Multiplayer Marker [M] buttons
function M.draw_minimap(hud, regiments, selected, order_state, draw_state, deploy_opts)
    local map_sz = 166
    local frame_w, frame_h = map_sz + 20, map_sz + 74
    local box = engine.ui.anchor_rect("top_right", 12, 10, frame_w, frame_h)
    hud.hud_rects[#hud.hud_rects + 1] = box
    engine.ui.panel(box)

    local rts = engine.camera.get_rts()
    local is_be = battlefield.is_birdseye(rts)
    engine.ui.label(is_be and "BIRD'S-EYE PLAN" or "TACTICAL MAP",
                    box.x + frame_w * 0.5, box.y + 7, 12, tuning.colors.gold, "center", ui_skin.fonts.header)

    local inner = { x = box.x + 10, y = box.y + 26, w = map_sz, h = map_sz }
    local fill_tex = ui_skin.tex.bar_fill

    if fill_tex then
        engine.ui.image(fill_tex, inner, { 52, 66, 44, 240 })
        engine.ui.image(fill_tex, { x = inner.x + map_sz * 0.5, y = inner.y, w = 1, h = map_sz }, { 195, 185, 145, 45 })
        engine.ui.image(fill_tex, { x = inner.x, y = inner.y + map_sz * 0.5, w = map_sz, h = 1 }, { 195, 185, 145, 45 })
    end

    if ui_skin.tex.compass_rose then
        engine.ui.image(ui_skin.tex.compass_rose, { x = inner.x + map_sz - 28, y = inner.y + 4, w = 24, h = 24 }, { 255, 240, 200, 120 })
    end

    local size_x = tuning.battlefield.size_x
    local size_z = tuning.battlefield.size_z

    local function world_to_map(wx, wz)
        local nx = math.max(0.02, math.min(0.98, (wx / size_x) + 0.5))
        local nz = math.max(0.02, math.min(0.98, (wz / size_z) + 0.5))
        return inner.x + nx * inner.w, inner.y + nz * inner.h
    end

    local function map_to_world(vmx, vmy)
        local nx = math.max(0.0, math.min(1.0, (vmx - inner.x) / inner.w))
        local nz = math.max(0.0, math.min(1.0, (vmy - inner.y) / inner.h))
        return (nx - 0.5) * size_x, (nz - 0.5) * size_z
    end

    if fill_tex then
        for _, reg in ipairs(regiments) do
            if reg.alive_count > 0 then
                local px, py = world_to_map(reg.x, reg.z)
                local col = reg.is_player
                    and (reg.selected and { 255, 224, 92, 255 }
                         or (reg.is_general and { 248, 204, 72, 255 } or { 72, 152, 248, 245 }))
                    or  { 226, 66, 62, 245 }
                local pw = reg.is_general and 10 or 8
                local ph = reg.is_general and 7 or 5
                engine.ui.image(fill_tex, { x = px - pw * 0.5, y = py - ph * 0.5, w = pw, h = ph }, col)
            end
        end

        local tx, _, tz = engine.camera.get_target()
        local cx, cy = world_to_map(tx, tz)
        local box_s = math.min(map_sz - 6, 12 + (rts.zoom_t or 0.3) * 34)
        engine.ui.image(fill_tex, { x = cx - box_s * 0.5, y = cy - box_s * 0.5, w = box_s, h = 1.5 }, tuning.colors.parchment)
        engine.ui.image(fill_tex, { x = cx - box_s * 0.5, y = cy + box_s * 0.5, w = box_s, h = 1.5 }, tuning.colors.parchment)
        engine.ui.image(fill_tex, { x = cx - box_s * 0.5, y = cy - box_s * 0.5, w = 1.5, h = box_s }, tuning.colors.parchment)
        engine.ui.image(fill_tex, { x = cx + box_s * 0.5, y = cy - box_s * 0.5, w = 1.5, h = box_s }, tuning.colors.parchment)
    end

    -- Tactical buttons below minimap: Bird's-Eye [V] + Plan Marker [M]
    local btn_y = inner.y + map_sz + 8
    local be_rect = { x = box.x + 10, y = btn_y, w = 80, h = 28 }
    if engine.ui.button(be_rect, is_be and "[V] Close" or "[V] Map", { font = ui_skin.fonts.header }) then
        M.toggle_birdseye()
    end

    if draw_state then
        local mk_rect = { x = box.x + 96, y = btn_y, w = 80, h = 28 }
        local mk_lbl  = draw_state.enabled and "[M] Draw*" or "[M] Draw"
        if engine.ui.button(mk_rect, mk_lbl, { font = ui_skin.fonts.header }) then
            tactical_draw.toggle(draw_state)
        end
    end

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
        orders.issue_quick_move(order_state, selected, wx, wz, nil, deploy_opts)
    end
end

-- 3. Bottom-Center Elevating Sprite Unit Cards (Double-Click Jumps Camera to Regiment!)
function M.draw_unit_card_strip(hud, regiments)
    local player_regs = {}
    for _, reg in ipairs(regiments) do
        if reg.is_player then player_regs[#player_regs + 1] = reg end
    end
    if #player_regs == 0 then return end

    local card_w, card_h, gap = 80, 112, 7
    local strip_w = #player_regs * card_w + math.max(0, #player_regs - 1) * gap + 22
    local tray = engine.ui.anchor_rect("bottom_center", 0, 10, strip_w, card_h + 20)
    hud.hud_rects[#hud.hud_rects + 1] = tray
    engine.ui.panel(tray)

    local shift_down = engine.input.is_down("shift")
    local ctrl_down  = engine.input.is_down("ctrl")
    local now        = engine.time.unscaled_elapsed()

    for i, reg in ipairs(player_regs) do
        local cr = {
            x = tray.x + 11 + (i - 1) * (card_w + gap),
            y = tray.y + 10,
            w = card_w,
            h = card_h,
        }
        local badge = reg.is_general and "GEN" or (reg.control_group and tostring(reg.control_group) or "")
        local clicked, hovered = engine.ui.unit_card(cr, {
            portrait     = ui_skin.get_icon(reg.arch.portrait_key),
            label        = badge,
            count_text   = tostring(reg.alive_count),
            hp           = regiment.get_hp_ratio(reg),
            morale       = reg.morale / math.max(1, reg.max_morale),
            hp_color     = tuning.colors.hp_green,
            morale_color = tuning.colors.morale_gold,
            accent       = reg.is_general and tuning.colors.gold or tuning.colors.player_primary,
            selected     = reg.selected,
            routing      = reg.routing,
            enabled      = (reg.alive_count > 0),
            font         = ui_skin.fonts.header,
        })

        if hovered then reg.hovered = true end

        if clicked then
            local is_double = (hud.last_card_click_id == reg.id) and ((now - hud.last_card_click_time) <= 0.36)
            if is_double then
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

-- 4. Hideable Selected Unit Stats Panel (Anchored bottom-left above Stance Tray; toggle with [I] or button)
function M.draw_unit_stats_panel(hud, selected, hovered_reg)
    local focus = (selected and selected[1]) or hovered_reg
    local panel_w = 310

    if not hud.show_stats_panel then
        local tab = engine.ui.anchor_rect("bottom_left", 12, 112, 134, 30)
        hud.hud_rects[#hud.hud_rects + 1] = tab
        if engine.ui.button(tab, "[I] Show Stats", { font = ui_skin.fonts.header }) then
            hud.show_stats_panel = true
            sfx.play_ui("ui_switch", 0.45)
        end
        return
    end

    if not focus then return end

    local arch    = focus.arch
    local is_gen  = focus.is_general
    local panel_h = is_gen and 236 or 194
    local box     = engine.ui.anchor_rect("bottom_left", 12, 112, panel_w, panel_h)
    hud.hud_rects[#hud.hud_rects + 1] = box
    engine.ui.panel(box)

    -- Header + Hide button
    local title = focus.name .. (is_gen and "  [GENERAL]" or "")
    engine.ui.label(title, box.x + 14, box.y + 10, 14,
                    is_gen and tuning.colors.gold or tuning.colors.parchment,
                    "left", ui_skin.fonts.header)

    local hide_r = { x = box.x + panel_w - 64, y = box.y + 8, w = 52, h = 22 }
    if engine.ui.button(hide_r, "Hide", { font = ui_skin.fonts.header }) then
        hud.show_stats_panel = false
        sfx.play_ui("ui_switch", 0.45)
    end

    -- Portrait thumbnail + Headcount & HP/Morale bars
    local portrait = ui_skin.get_icon(arch.portrait_key)
    if portrait then
        engine.ui.image(portrait, { x = box.x + 14, y = box.y + 36, w = 58, h = 68 }, { 255, 255, 255, 255 })
    end

    local bx = box.x + 82
    local bw = panel_w - 96
    engine.ui.label(string.format("%s   |   Men: %d / %d", arch.name, focus.alive_count, focus.max_count),
                    bx, box.y + 36, 13, tuning.colors.gold_soft, "left", ui_skin.fonts.body)

    local hp_r  = regiment.get_hp_ratio(focus)
    local mor_r = focus.morale / math.max(1, focus.max_morale)
    engine.ui.progress_bar({ x = bx, y = box.y + 58, w = bw, h = 16 }, hp_r, {
        fill_color = tuning.colors.hp_green,
        text       = string.format("HP  %d%%", math.floor(hp_r * 100 + 0.5)),
        font       = ui_skin.fonts.header,
    })
    engine.ui.progress_bar({ x = bx, y = box.y + 80, w = bw, h = 16 }, mor_r, {
        fill_color = tuning.colors.morale_gold,
        text       = string.format("Morale  %d", math.floor(focus.morale + 0.5)),
        font       = ui_skin.fonts.header,
    })

    -- 2-column combat stats readout
    local sy = box.y + 114
    local col2 = box.x + 164
    engine.ui.label("Attack:  " .. tostring(arch.attack),   box.x + 16, sy,      14, tuning.colors.parchment, "left", ui_skin.fonts.body)
    engine.ui.label("Defense: " .. tostring(arch.defense),  col2,       sy,      14, tuning.colors.parchment, "left", ui_skin.fonts.body)
    engine.ui.label(string.format("Speed:   %.1f / %.1f", arch.walk_speed, arch.run_speed),
                    box.x + 16, sy + 22, 14, tuning.colors.parchment, "left", ui_skin.fonts.body)
    local bonus_txt = arch.charge_bonus and ("Charge:  +" .. tostring(arch.charge_bonus))
                   or (arch.anti_cav_mult and ("Anti-Cav: x" .. tostring(arch.anti_cav_mult))
                   or ("Range:   " .. tostring(arch.range) .. "m"))
    engine.ui.label(bonus_txt, col2, sy + 22, 14, tuning.colors.gold_soft, "left", ui_skin.fonts.body)

    local stance_str = (focus.stance_run and "Run" or "Walk")
                    .. (focus.stance_guard and " | Guard" or "")
                    .. (focus.archetype == "archer" and (focus.stance_fire and " | Fire" or " | Hold Fire") or "")
    engine.ui.label("Stance:  " .. stance_str, box.x + 16, sy + 46, 13, tuning.colors.parchment, "left", ui_skin.fonts.body)

    -- General aura & future ability slots
    if is_gen and focus.abilities then
        engine.ui.label(string.format("Command Aura: %.0fm  (Abilities unlock in Phase 3D)", focus.aura_radius),
                        box.x + 16, sy + 72, 12, tuning.colors.gold, "left", ui_skin.fonts.body)
        local aw = 132
        for idx, ab in ipairs(focus.abilities) do
            local ar = { x = box.x + 16 + (idx - 1) * (aw + 12), y = sy + 92, w = aw, h = 24 }
            if engine.ui.button(ar, ab.name .. " (Preview)", { enabled = true, font = ui_skin.fonts.header }) then
                sfx.play_horn(0.45)
            end
        end
    end
end

-- 5. Bottom-Left Contextual Stance Tray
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
            if order_state then orders.apply_stance_toggle(order_state, selected, b.key) end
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

-- Master HUD draw call (supports live battle + deployment phase + tactical marker + unit stats)
function M.draw_all(hud, regiments, selected, hovered_reg, order_state, draw_state, deploy_opts, title_text)
    hud.hud_rects = {}

    M.draw_top_bar(hud, regiments, order_state, deploy_opts)
    M.draw_minimap(hud, regiments, selected, order_state, draw_state, deploy_opts)
    M.draw_unit_card_strip(hud, regiments)
    M.draw_unit_stats_panel(hud, selected, hovered_reg)
    M.draw_stance_tray(hud, selected, order_state)

    if title_text then
        local badge = engine.ui.anchor_rect("top_left", 12, 10, 310, 74)
        hud.hud_rects[#hud.hud_rects + 1] = badge
        engine.ui.panel(badge)
        local phase_tag = (deploy_opts and deploy_opts.active) and " [DEPLOYMENT]" or ""
        engine.ui.label(title_text .. phase_tag, badge.x + 14, badge.y + 10, 13, tuning.colors.gold, "left", ui_skin.fonts.header)
        local line2 = (draw_state and draw_state.enabled)
            and "MARKER ACTIVE: LMB Drag=Line | Click=Ping"
            or  "[V] Bird's-Eye  [M] Marker  [I] Stats"
        engine.ui.label(line2, badge.x + 14, badge.y + 31, 12,
                        (draw_state and draw_state.enabled) and tuning.colors.gold or tuning.colors.parchment,
                        "left", ui_skin.fonts.body)
        engine.ui.label("2xClick Card: Jump  |  Esc: Hub", badge.x + 14, badge.y + 49, 12, tuning.colors.gold_soft, "left", ui_skin.fonts.body)
    end
end

return M
'@

# =============================================================================
# 8. Update main.lua (add key bindings: I = stats, M = marker, V = bird's-eye)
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

-- Headless CI smoke harness: verifies t01 -> t02 -> t03 (marching) -> t04 (deploy/HUD/marker)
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
# 9. Update T01, T02, T03 & T04 (dynamic Bird's-Eye fog, Deployment Phase, Marker, Stats Panel)
# =============================================================================
$t01Path = Join-Path $GameRoot "scenes\tests\t01_battlefield_cam.lua"
if (Test-Path $t01Path) {
    $t01 = ([System.IO.File]::ReadAllText($t01Path) -replace "`r`n", "`n")
    if (-not $t01.Contains("battlefield.update_for_camera")) {
        $t01 = $t01.Replace(
            "sfx.update_wind_for_altitude(rts.zoom_t)",
            "sfx.update_wind_for_altitude(rts.zoom_t)`n    battlefield.update_for_camera(rts)"
        )
        [System.IO.File]::WriteAllText($t01Path, $t01, $Utf8NoBom)
        Write-Host "  [PATCH] games/ski_total_war/scenes/tests/t01_battlefield_cam.lua" -ForegroundColor Green
    }
}

$t03Path = Join-Path $GameRoot "scenes\tests\t03_formations_drag.lua"
if (Test-Path $t03Path) {
    $t03 = ([System.IO.File]::ReadAllText($t03Path) -replace "`r`n", "`n")
    if (-not $t03.Contains("battlefield.update_for_camera")) {
        $t03 = $t03.Replace(
            "sfx.update_wind_for_altitude(rts.zoom_t)",
            "sfx.update_wind_for_altitude(rts.zoom_t)`n    battlefield.update_for_camera(rts)"
        )
        $t03 = $t03.Replace(
            "regiment.draw_tactical_overlays(self.regiments, self.sel_state.tactical_peek)",
            "regiment.draw_tactical_overlays(self.regiments, self.sel_state.tactical_peek, battlefield.is_birdseye(rts))"
        )
        [System.IO.File]::WriteAllText($t03Path, $t03, $Utf8NoBom)
        Write-Host "  [PATCH] games/ski_total_war/scenes/tests/t03_formations_drag.lua" -ForegroundColor Green
    }
}

Write-GameFile -RelPath "scenes/tests/t04_hud_unit_cards.lua" -Content @'
-- T04: Full Battle HUD, Deployment Phase, Bird's-Eye Overview, Tactical Marker, Unit Stats & General
local tuning        = require("shared.tuning")
local ui_skin       = require("shared.ui_skin")
local sfx           = require("shared.sfx")
local battlefield   = require("shared.battlefield")
local regiment      = require("shared.regiment")
local selection     = require("shared.selection")
local orders        = require("shared.orders")
local battle_hud    = require("shared.battle_hud")
local tactical_draw = require("shared.tactical_draw")

local scene = {}

function scene:on_enter(params)
    engine.time.set_scale(1.0)
    engine.tactical.clear()
    ui_skin.apply()

    self.headless_smoke = params and params.headless_smoke or false
    -- Start T04 in Bird's-Eye Deployment Phase so you can immediately test planning & markers!
    self.bf        = battlefield.build({ cam_x = 0.0, cam_z = 8.0, altitude = 114.0 })
    self.models    = regiment.load_scene_models()
    self.regiments = regiment.spawn_skirmish_armies(self.models)
    self.sel_state = selection.new()
    self.ord_state = orders.new()
    self.hud       = battle_hud.new()
    self.draw_st   = tactical_draw.new()
    self.selected  = {}

    self.deploy_opts = {
        active = true,
        bounds = { min_x = -62.0, max_x = 62.0, min_z = 8.0, max_z = 56.0 },
        on_start = function()
            self.deploy_opts.active = false
            tactical_draw.set_enabled(self.draw_st, false)
            engine.camera.set_rts({ altitude = tuning.camera_battle.tactical_altitude })
            engine.camera.jump_to(0.0, 14.0, false)
            sfx.play_horn(0.55)
            self.ord_state.order_status_text = "BATTLE COMMENCED!"
            self.ord_state.order_status_time = 2.0
        end,
    }

    -- Pre-select the General so the Unit Stats Panel & Golden Aura show immediately
    for _, r in ipairs(self.regiments) do
        if r.is_player and r.is_general then
            r.selected = true
        end
    end
    self.selected = selection.get_selected(self.regiments)

    if self.headless_smoke then
        tactical_draw.add_ping(self.draw_st, 0.0, 10.0)
        self.deploy_opts.on_start()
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
        _G.SKI_RTS_HEADLESS_SMOKE.advance("t04_hud_unit_cards")
    end

    if engine.input.is_pressed("esc") then
        if self.draw_st.enabled then
            tactical_draw.set_enabled(self.draw_st, false)
            sfx.play_ui("ui_click")
            return
        end
        sfx.play_ui("ui_click")
        engine.scene.load("hub")
        return
    end

    if engine.input.is_pressed("pause") and not self.deploy_opts.active then
        battle_hud.toggle_pause(self.hud)
    end
    if engine.input.is_pressed("toggle_stats") then
        self.hud.show_stats_panel = not self.hud.show_stats_panel
        sfx.play_ui("ui_switch", 0.45)
    end
    if engine.input.is_pressed("toggle_birdseye") then
        battle_hud.toggle_birdseye()
    end
    if engine.input.is_pressed("toggle_marker") then
        tactical_draw.toggle(self.draw_st)
    end

    local rts = engine.camera.get_rts()
    local is_be = battlefield.is_birdseye(rts)
    battlefield.update_for_camera(rts)
    sfx.update_wind_for_altitude(rts.zoom_t)

    local hud_blocked = battle_hud.is_mouse_over_hud(self.hud)

    -- When Tactical Marker tool is active, LMB draws/pings terrain instead of marquee selecting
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

    orders.update(self.ord_state, self.selected, hud_blocked, self.deploy_opts)
    if not self.deploy_opts.active then
        regiment.update_all(self.regiments, dt)
    end

    engine.tactical.clear()
    if self.deploy_opts.active then
        tactical_draw.draw_deployment_zone(self.deploy_opts.bounds, tuning.colors.deploy_stroke, tuning.colors.deploy_fill)
    end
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
        self.deploy_opts,
        "T04: BATTLE HUD & DEPLOY"
    )
end

return scene
'@

Write-Host "`nPatch 05 complete!" -ForegroundColor Green
Write-Host "  1) Headless CI check: .\cmake-build-debug\ski.exe --headless games\ski_total_war" -ForegroundColor Yellow
Write-Host "  2) Launch windowed:   .\cmake-build-debug\ski.exe games\ski_total_war" -ForegroundColor Yellow