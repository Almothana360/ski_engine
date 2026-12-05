#Requires -Version 5.1
<#
.SYNOPSIS
  Patch 07 - Mass & Momentum Charge Physics, Cavalry Knockback/Trample, Braced Spear Impale,
  Infantry Sprint-Slam & Organic Melee Press/Wrap-Around.
.DESCRIPTION
  Pure ASCII, UTF-8 (no BOM), idempotent. No engine rebuild required. Supports optional -GameRoot.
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

Write-Host "=== Patch 07: Mass/Momentum Charge Physics, Cavalry Trample & Melee Scrum ===" -ForegroundColor Yellow

# =============================================================================
# 1. shared/tuning.lua (add mass, charge_speed, charge_dist, charge_bonus, trample_hits)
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

-- Unit Archetypes: physical mass, sprint charge speed, trample depth & anti-cav bracing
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
        mass           = 1.20,
        walk_speed     = 3.4,
        run_speed      = 6.2,
        charge_speed   = 7.8,
        charge_dist    = 16.0,
        charge_bonus   = 18,
        trample_hits   = 1,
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
        mass           = 1.35,
        braced_mass    = 4.80,
        walk_speed     = 3.2,
        run_speed      = 5.7,
        charge_speed   = 6.9,
        charge_dist    = 13.0,
        charge_bonus   = 10,
        trample_hits   = 1,
        turn_rate_deg  = 190.0,
        hp             = 105,
        morale         = 105,
        attack         = 15,
        defense        = 20,
        anti_cav_mult  = 2.6,
        range          = 2.3,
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
        mass           = 0.85,
        walk_speed     = 3.5,
        run_speed      = 6.4,
        charge_speed   = 6.8,
        charge_dist    = 0.0,
        charge_bonus   = 4,
        trample_hits   = 0,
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
        mass           = 5.00,
        walk_speed     = 5.2,
        run_speed      = 10.8,
        charge_speed   = 14.6,
        charge_dist    = 32.0,
        charge_bonus   = 44,
        trample_hits   = 3,
        turn_rate_deg  = 145.0,
        hp             = 145,
        morale         = 115,
        attack         = 22,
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
        mass           = 5.80,
        walk_speed     = 5.5,
        run_speed      = 11.2,
        charge_speed   = 15.2,
        charge_dist    = 34.0,
        charge_bonus   = 52,
        trample_hits   = 4,
        turn_rate_deg  = 155.0,
        hp             = 190,
        morale         = 150,
        attack         = 26,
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
# 2. shared/regiment.lua (adds impulse/knockback arcs, corpse launch slide & charge speed)
# =============================================================================
Write-GameFile -RelPath "shared/regiment.lua" -Content @'
-- Production Regiment & Soldier Module (Phase 3C+ Charge Physics Ready)
-- Features: 2-opt non-crossing slot matching, pairwise separation, airborne knockback & corpse-flight
-- physics, charge sprint velocity, 4-bucket GPU pose sharing, General's Guard & braced spear overlays.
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
            -- Physical charge & knockback state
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

-- Applies physical knockback impulse (launches infantry through the air on cavalry impact!)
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

-- Persistent fallen body on terrain (preserves knockback flight arc if killed by a cavalry charge!)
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

-- Integrates knockback flight & ground slide (shared by alive soldiers & flying fresh corpses)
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

            local sum_x, sum_z = 0.0, 0.0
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

                sum_x = sum_x + s.x
                sum_z = sum_z + s.z
            end

            reg.alive_count  = ln
            reg.moving_count = moving_n
            reg.braced       = (reg.archetype == "spearman" and moving_n <= 2 and not reg.routing and not reg.charging)

            if ln > 0 then
                reg.x = sum_x / ln
                reg.z = sum_z / ln
                reg.y = has_terrain and engine.terrain.get_height(reg.x, reg.z) or 0.0

                if reg.order and reg.order.active then
                    reg.yaw_deg = M.step_angle_deg(reg.yaw_deg, reg.order.yaw_deg, 130.0 * dt)
                    if moving_n == 0 and not reg.engaged_with then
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

                if moving_n >= 2 then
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

                -- Braced Spear Wall indicator along front rank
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
'@

# =============================================================================
# 3. shared/combat.lua (Mass-Based Kinetic Charges, Cavalry Trample, Spear Impale & Organic Scrum)
# =============================================================================
Write-GameFile -RelPath "shared/combat.lua" -Content @'
-- Production Melee & Charge Physics Engine (Mass, Momentum, Knockback, Braced Spears & Organic Scrum)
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
    state.banner_time  = 2.3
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

local function begin_charge(reg, target_reg)
    if reg.charging then return end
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

-- Resolves per-soldier physical mass & momentum collisions during active charges / trample penetration
local function resolve_kinetic_collisions(state, attacker, defender, atk_living, def_living)
    local mom = attacker.charge_momentum or 0.0
    if mom < 0.20 then return end

    local atk_cav = is_cavalry(attacker)
    local angle   = classify_impact_angle(attacker, defender)
    local def_braced_spears = (defender.archetype == "spearman") and (defender.braced or defender.moving_count <= 2) and (angle == "front")

    local atk_mass = attacker.arch.mass or 1.2
    local def_mass = def_braced_spears and (defender.arch.braced_mass or 4.8) or (defender.arch.mass or 1.2)
    local mass_ratio = atk_mass / math.max(0.4, def_mass)
    local angle_mult = (angle == "rear") and 1.75 or ((angle == "flank") and 1.40 or 1.0)

    local col_r  = atk_cav and 1.85 or 1.32
    local col_r2 = col_r * col_r

    local dir_x = attacker.charge_dir_x or math.sin(math.rad(attacker.yaw_deg))
    local dir_z = attacker.charge_dir_z or math.cos(math.rad(attacker.yaw_deg))

    local any_impale = false
    local any_slam   = false

    for _, s in ipairs(atk_living) do
        if s.alive and (s.trample_hits or 0) > 0 and (s.knocked_t or 0.0) <= 0.0 then
            for _, es in ipairs(def_living) do
                if es.alive and (es.slam_cd or 0.0) <= 0.0 then
                    local dx = es.x - s.x
                    local dz = es.z - s.z
                    local d2 = dx * dx + dz * dz
                    if d2 <= col_r2 then
                        es.slam_cd = 0.52

                        -- CASE 1: CAVALRY CHARGING FRONTALLY INTO BRACED SPEARS -> MASSIVE IMPALE LOSS!
                        if atk_cav and def_braced_spears then
                            s.trample_hits = 0
                            any_impale     = true

                            -- Dead-stop rider & recoil backward off the spear wall
                            regiment.apply_impulse(attacker, s, -dir_x * 3.4, 0.8, -dir_z * 3.4, 0.50)

                            -- Reflect the horse's own kinetic energy back through spear anti-cav multiplier!
                            local anti_mult = defender.arch.anti_cav_mult or 2.6
                            local impale_dmg = (defender.arch.attack * anti_mult) * (0.95 + mom * 1.25) + math.random(14, 28)
                            regiment.damage_soldier(attacker, s, impale_dmg, defender, { 0.45, 0.92, 1.0 })

                            -- Spearman lunges forward in brace counter
                            es.anim_lock = 0.60
                            regiment.set_soldier_anim(defender, es, "attack", true)

                            attacker.morale = math.max(0.0, attacker.morale - 6.5)
                            attacker.charge_momentum = math.max(0.0, attacker.charge_momentum - 0.28)
                            break

                        -- CASE 2: CAVALRY BOWLING THROUGH INFANTRY / ARCHERS / FLANKED SPEARS!
                        elseif atk_cav then
                            s.trample_hits = s.trample_hits - 1
                            any_slam       = true

                            -- Bowling-pin outward scatter angle + forward momentum launch!
                            local side = (math.random() - 0.5) * 0.72
                            local px = dir_x - dir_z * side
                            local pz = dir_z + dir_x * side
                            local plen = math.max(0.01, math.sqrt(px * px + pz * pz))
                            px, pz = px / plen, pz / plen

                            local launch_spd = math.min(16.0, (5.2 + mom * 6.8) * math.sqrt(mass_ratio * 0.55))
                            local launch_vy  = math.min(6.6, 2.4 + mom * 3.2)
                            regiment.apply_impulse(defender, es, px * launch_spd, launch_vy, pz * launch_spd, 0.90)

                            local raw_dmg = (attacker.arch.attack * 0.55 + (attacker.arch.charge_bonus or 44) * mom) * angle_mult
                            local mit = math.max(0.45, 1.0 - (defender.arch.defense * 0.014))
                            local dmg = raw_dmg * mit * (0.85 + math.random() * 0.35)
                            regiment.damage_soldier(defender, es, dmg, attacker, { 1.0, 0.72, 0.28 })

                            defender.morale = math.max(0.0, defender.morale - (2.8 * angle_mult))

                            -- Horseman pushes right through the gap while trample energy remains
                            s.x = s.x + dir_x * 0.42
                            s.z = s.z + dir_z * 0.42
                            if s.trample_hits <= 0 then break end

                        -- CASE 3: INFANTRY SPRINT-CHARGE SLAM INTO OPPOSING LINE!
                        else
                            s.trample_hits = 0
                            any_slam       = true

                            local shove_spd = math.min(7.5, (2.6 + mom * 3.4) * mass_ratio)
                            local shove_vy  = 1.25 + mom * 0.85
                            regiment.apply_impulse(defender, es, dir_x * shove_spd, shove_vy, dir_z * shove_spd, 0.36)

                            -- Mutual physical impact feedback on the charger too
                            if defender.charging or def_mass >= atk_mass then
                                regiment.apply_impulse(attacker, s, -dir_x * 1.4, 0.0, -dir_z * 1.4, 0.16)
                            end

                            local raw_dmg = (attacker.arch.attack * 0.45 + (attacker.arch.charge_bonus or 16) * mom) * angle_mult
                            local mit = math.max(0.38, 1.0 - (defender.arch.defense * 0.018))
                            local dmg = raw_dmg * mit * (0.85 + math.random() * 0.30)
                            regiment.damage_soldier(defender, es, dmg, attacker, { 1.0, 0.86, 0.48 })

                            s.anim_lock = 0.55
                            regiment.set_soldier_anim(attacker, s, "attack", true)
                            defender.morale = math.max(0.0, defender.morale - (1.2 * angle_mult))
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
    elseif any_slam then
        if state.impact_sfx_cd <= 0.0 then
            state.impact_sfx_cd = 0.20
            sfx.play_pool_3d("sword_heavy", defender.x, defender.y, defender.z, atk_cav and 0.82 or 0.65)
            sfx.play_pool_3d("shield_thud", defender.x, defender.y, defender.z, atk_cav and 0.76 or 0.68)
            engine.particles.spawn_smoke(defender.x, defender.y + 0.28, defender.z, atk_cav and 1.25 or 0.90, { 196, 186, 158, 170 })
            if atk_cav then
                engine.camera.add_shake(0.30)
            else
                engine.camera.add_shake(0.14)
            end
        end
        if atk_cav then
            if angle == "rear" then
                post_banner(state, "REAR CAVALRY CRUSH! RANKS SHATTERED", { 255, 122, 82, 255 })
            elseif angle == "flank" then
                post_banner(state, "FLANK CAVALRY IMPACT! MASS SHOCK", { 255, 192, 82, 255 })
            else
                post_banner(state, "HEAVY CAVALRY TRAMPLE IMPACT!", { 248, 214, 92, 255 })
            end
        elseif angle == "rear" or angle == "flank" then
            post_banner(state, "INFANTRY FLANK CHARGE SLAM!", { 248, 206, 98, 255 })
        end
    end
end

-- Drives organic melee scrum/press: tight shoulder-to-shoulder compression, flank wrap-around & cavalry punch-through
local function step_melee_scrum(state, reg, enemy, dt)
    local my_living = collect_living(reg)
    local en_living = collect_living(enemy)
    if #my_living == 0 or #en_living == 0 then return end

    -- Resolve any active kinetic charge / trample collisions first!
    if reg.charging or (reg.charge_timer or 0.0) > 0.0 then
        resolve_kinetic_collisions(state, reg, enemy, my_living, en_living)
    end

    local has_terrain = engine.terrain.is_loaded()
    local arch        = reg.arch
    local atk_cav     = is_cavalry(reg)
    local reach       = (arch.range or 1.9) + 0.45
    local reach2      = reach * reach
    local press_speed = atk_cav and (arch.walk_speed * 1.30) or (arch.walk_speed * 1.38)
    local charge_spd  = arch.charge_speed or arch.run_speed
    local turn_rate   = arch.turn_rate_deg or 230.0

    -- Tight melee scrum spacing (much tighter than marching grid so units compress into a fierce brawl!)
    local sep_d  = (arch.sep_radius or 0.72) * (atk_cav and 1.40 or 1.12)
    local sep_d2 = sep_d * sep_d

    local impact_angle = classify_impact_angle(reg, enemy)
    local angle_mult   = (impact_angle == "rear") and 1.45 or ((impact_angle == "flank") and 1.25 or 1.0)
    local charge_add   = ((reg.charge_timer or 0.0) > 0.0) and ((arch.charge_bonus or 10) * 0.55 * (reg.charge_momentum or 0.6)) or 0.0
    local anti_cav     = (reg.archetype == "spearman" and is_cavalry(enemy)) and (arch.anti_cav_mult or 2.4) or 1.0

    local ln = #my_living
    for i = 1, ln do
        local s = my_living[i]
        if s.alive then
            s.in_melee = true

            if (s.knocked_t or 0.0) <= 0.0 and (s.air_y or 0.0) <= 0.01 then
                -- If cavalryman still has trample energy during charge window, keep driving deep through enemy formation!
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
                    -- Find closest living enemy soldier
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
                            -- Front-rank clash: press tightly into enemy & trade blows
                            s.moving = false
                            if s.entity then
                                engine.entity.set_rotation(s.entity, 0.0, s.yaw_deg, 0.0)
                            end

                            s.attack_cd = s.attack_cd - dt
                            if s.attack_cd <= 0.0 then
                                s.attack_cd = 0.80 + math.random() * 0.48
                                s.anim_lock = 0.62
                                regiment.set_soldier_anim(reg, s, "attack", true)

                                local raw_atk = (arch.attack + charge_add) * anti_cav * angle_mult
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
                            -- Rear-rank aggressive scrum press & wrap-around envelopment!
                            -- Blend direct enemy pull + enemy center press so soldiers swarm into a tight melee blob
                            local cdx = enemy.x - s.x
                            local cdz = enemy.z - s.z
                            local cdist = math.max(0.01, math.sqrt(cdx * cdx + cdz * cdz))
                            local vx = (nx * 0.78 + (cdx / cdist) * 0.22) * press_speed
                            local vz = (nz * 0.78 + (cdz / cdist) * 0.22) * press_speed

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
                                            local push = ((sep_d - od) / sep_d) * press_speed * 0.92
                                            vx = vx + (ox / od) * push
                                            vz = vz + (oz / od) * push
                                            -- If ally is directly ahead of us, slide tangentially around the flank!
                                            if ((-ox / od) * nx + (-oz / od) * nz) > 0.45 then
                                                blocked = blocked + 1.0
                                            end
                                        end
                                    end
                                end
                            end

                            -- Tangential wrap-around spill so rear soldiers swarm around the edges of the melee
                            if blocked > 0.0 then
                                local sign = s.flank_sign or 1.0
                                vx = vx + (-nz * sign) * press_speed * 0.70
                                vz = vz + ( nx * sign) * press_speed * 0.70
                            end

                            local spd = math.sqrt(vx * vx + vz * vz)
                            if spd > press_speed then
                                vx = (vx / spd) * press_speed
                                vz = (vz / spd) * press_speed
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
        if reg.attack_target and reg.attack_target.alive_count <= 0 then
            reg.attack_target   = nil
            reg.charging        = false
            reg.charge_momentum = 0.0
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
                    local engage_r = (reg.half_d + other.half_d) * 0.96 + (is_cavalry(reg) and 3.4 or 2.4)
                    if d <= engage_r and d < best_dist then
                        best_dist  = d
                        best_enemy = other
                    end
                end
            end

            if best_enemy then
                -- Freshly locked into melee: convert active sprint charge into trample/impact window!
                if reg.engaged_with ~= best_enemy then
                    if reg.charging or reg.stance_run then
                        if not reg.charging then
                            begin_charge(reg, best_enemy)
                            reg.charge_momentum = math.max(reg.charge_momentum, 0.45)
                        end
                        reg.charge_timer = is_cavalry(reg) and 1.35 or 0.75
                    end
                    reg.engaged_with = best_enemy
                    if not best_enemy.engaged_with then
                        best_enemy.engaged_with = reg
                    end
                end

                step_melee_scrum(state, reg, best_enemy, dt)

                -- Bleed off charge momentum once bogged down in melee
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

                -- 2. Approach & Charge Sprint Activation (both infantry & cavalry!)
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
                            -- Aim slightly through the enemy center so charging ranks drive deep on impact
                            local push_through = reg.charging and (is_cavalry(reg) and 4.5 or 1.8) or 0.0
                            local len = math.max(0.01, dist)
                            local tx = tgt.x + (dx / len) * push_through
                            local tz = tgt.z + (dz / len) * push_through
                            regiment.issue_move_order(reg, tx, tz, yaw, reg.cols, reg.charging or reg.stance_run, true)
                        end
                    end
                elseif reg.charging then
                    -- Decay momentum if charge order was cancelled
                    reg.charging        = false
                    reg.charge_momentum = math.max(0.0, (reg.charge_momentum or 0.0) - dt * 1.2)
                end
            end
        end
    end
end

return M
'@

# =============================================================================
# 4. shared/battle_hud.lua (show Mass & Anti-Cav cleanly in Unit Stats Panel)
# =============================================================================
$hudPath = Join-Path $GameRoot "shared\battle_hud.lua"
if (Test-Path $hudPath) {
    $hudTxt = ([System.IO.File]::ReadAllText($hudPath) -replace "`r`n", "`n")
    $oldStat = @'
    local bonus_txt = arch.charge_bonus and ("Charge:  +" .. tostring(arch.charge_bonus))
                   or (arch.anti_cav_mult and ("Anti-Cav: x" .. tostring(arch.anti_cav_mult))
                   or ("Range:   " .. tostring(arch.range) .. "m"))
    engine.ui.label(bonus_txt, col2, sy + 22, 14, tuning.colors.gold_soft, "left", ui_skin.fonts.body)
'@ -replace "`r`n", "`n"

    $newStat = @'
    local bonus_txt = arch.anti_cav_mult and ("Anti-Cav: x" .. tostring(arch.anti_cav_mult))
                   or ((arch.range and arch.range > 5.0) and ("Range:   " .. tostring(arch.range) .. "m")
                   or (string.format("Chg:+%d  M:%.1f", arch.charge_bonus or 0, arch.mass or 1.0)))
    engine.ui.label(bonus_txt, col2, sy + 22, 13, tuning.colors.gold_soft, "left", ui_skin.fonts.body)
'@ -replace "`r`n", "`n"

    if ($hudTxt.Contains($oldStat)) {
        $hudTxt = $hudTxt.Replace($oldStat, $newStat)
        [System.IO.File]::WriteAllText($hudPath, $hudTxt, $Utf8NoBom)
        Write-Host "  [PATCH] games/ski_total_war/shared/battle_hud.lua (Mass/Charge/Anti-Cav readout)" -ForegroundColor Green
    } else {
        Write-Host "  [SKIP] games/ski_total_war/shared/battle_hud.lua (already updated)" -ForegroundColor DarkGray
    }
}

# =============================================================================
# 5. scenes/tests/t05_melee_cavalry.lua (wide charge runway + 1-click Flank Charge test button)
# =============================================================================
Write-GameFile -RelPath "scenes/tests/t05_melee_cavalry.lua" -Content @'
-- T05: Mass/Momentum Charges, Cavalry Trample Knockback, Braced Spear Impale & Organic Melee Scrum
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

    -- Player Forces (South): Center Swords (18m runway to build sprint charge!), Left Braced Spears, Right Flanking Knights + General
    local p_units = {
        { archetype = "swordsman", x =   0.0, z =  15.0, yaw_deg = 180, name = "1st Swords",     control_group = 1 },
        { archetype = "spearman",  x = -24.0, z =  14.0, yaw_deg = 180, name = "Iron Pikes",     control_group = 2 },
        { archetype = "cavalry",   x =  28.0, z =  18.0, yaw_deg = 215, name = "Royal Lancers",  control_group = 3 },
        { archetype = "general",   x =  10.0, z =  28.0, yaw_deg = 180, name = "Lord Commander", control_group = 4 },
    }
    for _, d in ipairs(p_units) do
        d.faction = "player"
        regs[#regs + 1] = regiment.spawn(self.models, d)
    end

    -- Enemy Forces (North): Center Guard (charges player swords), Left Riders (for spear brace test), Right Raider Blades (for knight flank test)
    local e_units = {
        { archetype = "swordsman", x =   0.0, z = -15.0, yaw_deg = 0, name = "Crimson Guard" },
        { archetype = "cavalry",   x = -24.0, z = -22.0, yaw_deg = 0, name = "Black Riders" },
        { archetype = "swordsman", x =  20.0, z = -14.0, yaw_deg = 0, name = "Raider Blades" },
        { archetype = "general",   x =   0.0, z = -30.0, yaw_deg = 0, name = "Enemy Warlord" },
    }
    for _, d in ipairs(e_units) do
        d.faction = "enemy"
        regs[#regs + 1] = regiment.spawn(self.models, d)
    end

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

function scene:trigger_player_knight_charge()
    local knights = self.regiments[3]
    local raiders = self.regiments[7]
    if knights and raiders and knights.alive_count > 0 and raiders.alive_count > 0 then
        regiment.issue_attack_order(knights, raiders, true)
        sfx.play_horn(0.48)
        self.ord_state.order_status_text = "ROYAL LANCERS FULL CHARGE!"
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

    -- Launch both center infantry units into a sprint charge slam right away!
    regiment.issue_attack_order(self.regiments[1], self.regiments[5], true)
    regiment.issue_attack_order(self.regiments[5], self.regiments[1], true)

    if self.headless_smoke then
        self:trigger_enemy_cav_charge()
        self:trigger_player_knight_charge()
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
        "T05: CHARGE PHYSICS"
    )

    if self.combat_st.banner_time > 0.0 and self.combat_st.banner_text ~= "" then
        local vw = engine.ui.virtual_size()
        engine.ui.label(self.combat_st.banner_text, vw * 0.5, 108, 18, self.combat_st.banner_color, "center", ui_skin.fonts.title)
    end

    local ctrl = engine.ui.anchor_rect("top_left", 12, 92, 238, 152)
    self.hud.hud_rects[#self.hud.hud_rects + 1] = ctrl
    engine.ui.panel(ctrl)
    if engine.ui.button({ x = ctrl.x + 12, y = ctrl.y + 10, w = 214, h = 28 }, "Charge Knights vs Foot", { font = ui_skin.fonts.header }) then
        self:trigger_player_knight_charge()
    end
    if engine.ui.button({ x = ctrl.x + 12, y = ctrl.y + 44, w = 214, h = 28 }, "Enemy Cav vs Braced Spears", { font = ui_skin.fonts.header }) then
        self:trigger_enemy_cav_charge()
    end
    if engine.ui.button({ x = ctrl.x + 12, y = ctrl.y + 78, w = 214, h = 28 }, "Reset Charge Arena", { font = ui_skin.fonts.header }) then
        sfx.play_ui("ui_click")
        engine.scene.reload()
    end
    if engine.ui.button({ x = ctrl.x + 12, y = ctrl.y + 112, w = 214, h = 28 }, "Next: T06 Archers", { font = ui_skin.fonts.header }) then
        sfx.play_ui("ui_order")
        engine.scene.load("t06_archers_volleys")
    end
end

return scene
'@

Write-Host "`nPatch 07 complete! Run headless smoke test and launch T05 to feel the charge impact." -ForegroundColor Green