#Requires -Version 5.1
<#
.SYNOPSIS
  Patch 04 - Semi-flat terrain, remove stray camp banners, per-soldier selection circles,
  4-bucket pose sharing + 28m outline culling, and polished Main Hub.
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

Write-Host "=== Patch 04: Semi-Flat Terrain, Per-Soldier Rings, 4-Bucket Anims & Polished Hub ===" -ForegroundColor Yellow

# -----------------------------------------------------------------------------
# 1. Patch shared/tuning.lua (semi-flat terrain max_y=1.8 + gold marquee colors)
# -----------------------------------------------------------------------------
$tuningPath = Join-Path $GameRoot "shared\tuning.lua"
if (-not (Test-Path $tuningPath)) {
    throw "Missing file: $tuningPath"
}
$tuningTxt = ([System.IO.File]::ReadAllText($tuningPath) -replace "`r`n", "`n")
$tuningTxt = $tuningTxt -replace "max_y\s*=\s*[0-9.]+,",            "max_y           = 1.8,"
$tuningTxt = $tuningTxt -replace "marquee_fill\s*=\s*\{[^}]+\}",   "marquee_fill    = { 240, 198, 86, 36 }"
$tuningTxt = $tuningTxt -replace "marquee_border\s*=\s*\{[^}]+\}", "marquee_border  = { 248, 212, 96, 240 }"
[System.IO.File]::WriteAllText($tuningPath, $tuningTxt, $Utf8NoBom)
Write-Host "  [PATCH] games/ski_total_war/shared/tuning.lua (max_y=1.8, gold marquee)" -ForegroundColor Green

# -----------------------------------------------------------------------------
# 2. Rewrite shared/battlefield.lua (no stray banners + 28m outline cull)
# -----------------------------------------------------------------------------
Write-GameFile -RelPath "shared/battlefield.lua" -Content @'
-- Production Battlefield Setup: Semi-Flat 60-30-10 Stylized Terrain, Lighting & Perimeter Scenery
local manifest = require("shared.assets_manifest")
local tuning   = require("shared.tuning")

local M = {}

local function deterministic_rand(seed)
    local x = math.sin(seed * 12.9898 + 78.233) * 43758.5453
    return x - math.floor(x)
end

function M.build(opts)
    opts = opts or {}
    local bf = tuning.battlefield

    -- 1. Semi-flat rolling valley (macro-meadow + subtle slope rock)
    engine.terrain.create_hills(
        bf.grid_res,
        bf.size_x,
        opts.max_y or bf.max_y,
        bf.size_z,
        0.0,
        tuning.colors.terrain_tint,
        false
    )

    -- 2. Golden-angle stylized daylight & distance-culled outlines (high FPS at tactical zoom)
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

    -- 3. Subtle drifting wind leaves
    engine.particles.clear()
    engine.particles.set_wind(true, 0.85, -0.10, 0.35, 2.4)
    engine.particles.prewarm_leaves(0.0, 3.0, 0.0, 18)

    -- 4. Perimeter forests, boulders & bushes (central valley stays clear for formations)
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
            x = side * (36.0 + r1 * 32.0)
            z = (r2 - 0.5) * 116.0
        else
            local side = (i % 2 == 0) and 1.0 or -1.0
            x = (r1 - 0.5) * 124.0
            z = side * (46.0 + r2 * 22.0)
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
        local x = side * (28.0 + r1 * 34.0)
        local z = (r2 - 0.5) * 105.0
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

    -- 5. Configure RTS Camera
    engine.camera.set_mode("rts")
    engine.camera.set_rts(tuning.camera_battle)
    engine.camera.jump_to(opts.cam_x or 0.0, opts.cam_z or 6.0, true)

    return {
        props = props,
    }
end

return M
'@

# -----------------------------------------------------------------------------
# 3. Rewrite shared/regiment.lua (4-bucket pose sharing + per-soldier circles)
# -----------------------------------------------------------------------------
Write-GameFile -RelPath "shared/regiment.lua" -Content @'
-- Production Regiment & Soldier Module
-- Features: 4-bucket GPU pose sharing, per-soldier ground selection circles, grounded banners & 3D portraits.
local manifest = require("shared.assets_manifest")
local clips    = require("shared.anim_clips")
local tuning   = require("shared.tuning")
local ui_skin  = require("shared.ui_skin")

local M = {}

local next_regiment_id = 1

function M.reset_ids()
    next_regiment_id = 1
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

-- Computes rectangular formation slot coordinates (with deterministic micro-jitter)
function M.compute_slots(cx, cz, yaw_deg, count, cols, spacing_x, spacing_z, jitter)
    cols = math.max(1, math.min(count, cols))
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

        -- 4 staggered phase buckets per archetype: organic variety + maximum GPU bone-pose reuse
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
            yaw_deg    = yaw,
            target_x   = s.x,
            target_z   = s.z,
            hp         = arch.hp,
            max_hp     = arch.hp,
            alive      = true,
            anim_state = "idle",
            anim_fps   = base_fps,
            bucket     = bucket,
        }
    end

    -- Grounded regiment standard banner standing right behind the formation center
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
        selected        = false,
        hovered         = false,
        control_group   = desc.control_group or nil,
        stance_run      = false,
        stance_guard    = false,
        stance_skirmish = (desc.archetype == "archer"),
        stance_fire     = (desc.archetype == "archer"),
        routing         = false,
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

function M.get_hp_ratio(reg)
    if reg.max_count <= 0 then return 0.0 end
    local sum = 0.0
    for _, s in ipairs(reg.soldiers) do
        if s.alive then sum = sum + s.hp end
    end
    return math.max(0.0, math.min(1.0, sum / (reg.max_count * reg.arch.hp)))
end

-- Draws individual ground circles under every living soldier + facing arrow + archer firing arc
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

                -- Crisp facing arrow ahead of the front rank
                local rad = math.rad(reg.yaw_deg)
                local fx, fz = math.sin(rad), math.cos(rad)
                local front = reg.half_d + 0.35
                engine.tactical.arrow(
                    reg.x + fx * front,         reg.z + fz * front,
                    reg.x + fx * (front + 2.2), reg.z + fz * (front + 2.2),
                    { width = 0.24, head_width = 0.88, head_length = 1.05, color = ring_col }
                )

                -- Firing arc for selected/peeked archers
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

-- Compact world_to_screen floating regiment badges with true-color 3D portraits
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

# -----------------------------------------------------------------------------
# 4. Rewrite scenes/hub.lua (polished medieval iron & antique-gold layout)
# -----------------------------------------------------------------------------
Write-GameFile -RelPath "scenes/hub.lua" -Content @'
-- Ski Total War - Main Hub & Test-Scene Ladder (100% Sprite UI)
local tuning  = require("shared.tuning")
local ui_skin = require("shared.ui_skin")
local sfx     = require("shared.sfx")

local scene = {}

local LADDER = {
    { id = "t01_battlefield_cam", title = "T01  Battlefield & RTS Camera",     ready = true,  desc = "Semi-flat valley, GPU skinning, RTS zoom & pitch" },
    { id = "t02_mouse_selection", title = "T02  Mouse Selection & Groups",     ready = true,  desc = "Per-soldier rings, gold marquee, 1-6, 3D cards" },
    { id = "t03_formations_drag", title = "T03  RMB Formations & March",       ready = false, desc = "RMB drag width/facing ghosting & marching" },
    { id = "t04_hud_unit_cards",  title = "T04  Battle HUD & Minimap",         ready = false, desc = "Minimap, balance bar, speed controls & stances" },
    { id = "t05_melee_cavalry",   title = "T05  Melee Clash & Cavalry Charge", ready = false, desc = "Front-rank pairing, spear brace, flank shock" },
    { id = "t06_archers_volleys", title = "T06  Archers & Parabolic Volleys",  ready = false, desc = "Firing arcs, arrow trails & stuck arrows" },
    { id = "t07_morale_audio_ai", title = "T07  Morale, Audio & Skirmish AI",  ready = false, desc = "Routing, diegetic SFX & tactical AI opponent" },
    { id = "t08_campaign_map",    title = "T08  3D Campaign Map & Army Prep",  ready = false, desc = "Turn map, settlement flags, recruit/disband/merge" },
}

function scene:on_enter()
    engine.time.set_scale(1.0)
    engine.tactical.clear()
    ui_skin.apply()
    sfx.stop_battlefield_wind()

    engine.terrain.create_hills(48, 120.0, 1.8, 120.0, 0.0, tuning.colors.terrain_tint, false)
    engine.env.apply_preset("day")
    engine.env.set_sun_angles(44.0, 34.0)
    engine.env.set_fog(true, 42.0, 0.014)
    engine.env.set_style("clean_cel")

    engine.camera.set_mode("orbital")
    engine.camera.set_target(0.0, 1.2, 0.0)
    engine.camera.set_orbital({ yaw_deg = 25.0, pitch_deg = 22.0, distance = 36.0, auto_speed = 5.0 })
end

function scene:on_update(dt)
    if engine.input.is_pressed("esc") then
        engine.scene.quit()
    end
end

function scene:on_draw_ui()
    local vw, vh = engine.ui.virtual_size()
    engine.ui.dim_backdrop(0.45)

    local panel_w, panel_h = 840, 610
    local box = engine.ui.anchor_rect("center", 0, 0, panel_w, panel_h)
    engine.ui.panel(box)

    local hdr = { x = box.x + 22, y = box.y + 18, w = panel_w - 44, h = 76 }
    engine.ui.panel(hdr, { tint = { 210, 194, 162, 255 } })

    local icon = ui_skin.get_icon("hud_banner")
    if icon then
        engine.ui.image(icon, { x = hdr.x + 22, y = hdr.y + 16, w = 44, h = 44 }, tuning.colors.gold)
        engine.ui.image(icon, { x = hdr.x + hdr.w - 66, y = hdr.y + 16, w = 44, h = 44 }, tuning.colors.gold)
    end
    engine.ui.label("SKI TOTAL WAR", vw * 0.5, hdr.y + 12, 34, tuning.colors.gold, "center", ui_skin.fonts.title)
    engine.ui.label("TACTICAL ENGINE & TEST-SCENE LADDER",
                    vw * 0.5, hdr.y + 52, 13, tuning.colors.parchment, "center", ui_skin.fonts.header)

    local col_w = 382
    local row_h = 92
    local gap_x = 24
    local gap_y = 14
    local start_x = box.x + (panel_w - (col_w * 2 + gap_x)) * 0.5
    local start_y = hdr.y + hdr.h + 18

    for idx, item in ipairs(LADDER) do
        local col = (idx - 1) % 2
        local row = math.floor((idx - 1) / 2)
        local rx = start_x + col * (col_w + gap_x)
        local ry = start_y + row * (row_h + gap_y)

        local slot_rect = { x = rx, y = ry, w = col_w, h = row_h }
        engine.ui.panel(slot_rect, { tint = item.ready and { 255, 255, 255, 238 } or { 170, 165, 160, 160 } })

        local btn_rect = { x = rx + 12, y = ry + 12, w = col_w - 24, h = 42 }
        local label = item.ready and item.title or (item.title .. "  [WIP]")
        if engine.ui.button(btn_rect, label, { enabled = item.ready, font = ui_skin.fonts.header }) then
            sfx.play_horn(0.45)
            engine.scene.load(item.id)
        end
        engine.ui.label(item.desc, rx + 16, ry + 62, 13,
                        item.ready and tuning.colors.parchment or { 148, 144, 138, 200 },
                        "left", ui_skin.fonts.body)
    end

    local quit_rect = { x = vw * 0.5 - 120, y = box.y + panel_h - 56, w = 240, h = 38 }
    if engine.ui.button(quit_rect, "QUIT TO DESKTOP", { font = ui_skin.fonts.header }) then
        sfx.play_ui("ui_click")
        engine.scene.quit()
    end
end

return scene
'@

Write-Host "`nPatch 04 complete! Run headless smoke check and launch Ski Total War to verify." -ForegroundColor Green