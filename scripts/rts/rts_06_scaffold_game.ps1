#Requires -Version 5.1
<#
.SYNOPSIS
  Phase 3A - Scaffolds Ski Total War (conf.lua, main.lua, shared production modules, hub, t01, t02).
.DESCRIPTION
  Idempotent generator (pure ASCII, UTF-8 no BOM). Preserves auto-generated anim_clips.lua and assets_manifest.lua.
#>

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
$GameRoot = Join-Path $RepoRoot "games\ski_total_war"
if (-not (Test-Path (Join-Path $RepoRoot "CMakeLists.txt"))) {
    throw "Expected ski_engine repo root at '$RepoRoot'."
}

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

Write-Host "=== Phase 3A: Scaffolding Ski Total War (Shared Core + Hub + t01 + t02) ===" -ForegroundColor Yellow

# =============================================================================
# 1. conf.lua
# =============================================================================
Write-GameFile -RelPath "conf.lua" -Content @'
return {
    title               = "Ski Total War",
    window_width        = 1600,
    window_height       = 900,
    target_fps          = 144,
    fixed_hz            = 60,
    shadow_resolution   = 2048,
    fullscreen          = false,
    vsync               = false,
    msaa_4x             = true,
    resizable           = true,
    show_fps            = true,
    ui_reference_height = 720.0,
    entry_script        = "main.lua",
}
'@

# =============================================================================
# 2. main.lua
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

-- Headless CI smoke harness: steps hub -> t01 -> t02 cleanly and exits 0
if engine.headless then
    local smoke_stage = 0
    local smoke_frames = 0
    engine.scene.register("_headless_smoke", {
        on_enter = function()
            engine.log("[SkiTotalWar] Headless smoke test starting...")
            engine.scene.load("t01_battlefield_cam", { headless_smoke = true })
        end,
    })
    _G.SKI_RTS_HEADLESS_SMOKE = {
        advance = function(current_name)
            smoke_frames = smoke_frames + 1
            if current_name == "t01_battlefield_cam" and smoke_frames >= 8 and smoke_stage == 0 then
                smoke_stage = 1
                smoke_frames = 0
                engine.scene.load("t02_mouse_selection", { headless_smoke = true })
            elseif current_name == "t02_mouse_selection" and smoke_frames >= 8 and smoke_stage == 1 then
                smoke_stage = 2
                engine.log("[SkiTotalWar] Headless smoke test PASSED (t01 + t02 verified).")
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
# 3. shared/tuning.lua
# =============================================================================
Write-GameFile -RelPath "shared/tuning.lua" -Content @'
-- Central game tuning, 60-30-10 color palette, camera configs & archetype stats
local M = {}

-- 60-30-10 Color Palette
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
    enemy_primary   = { 208, 56, 56, 255 },
    enemy_tint      = { 255, 208, 204, 255 },
    select_ring     = { 104, 240, 138, 235 },
    select_fill     = { 90, 228, 124, 38 },
    hover_ring      = { 248, 224, 118, 220 },
    enemy_ring      = { 232, 82, 74, 215 },
    enemy_fill      = { 224, 68, 62, 32 },
    arc_stroke      = { 248, 214, 96, 190 },
    arc_fill        = { 248, 214, 96, 36 },
    hp_green        = { 86, 214, 108, 255 },
    morale_gold     = { 242, 204, 82, 255 },
    marquee_fill    = { 92, 232, 134, 42 },
    marquee_border  = { 142, 250, 168, 235 },
}

-- Battlefield dimensions & lighting (golden-angle 36 deg sun)
M.battlefield = {
    size_x          = 160.0,
    size_z          = 160.0,
    max_y           = 6.5,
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

-- Total War-style RTS Camera defaults
M.camera_battle = {
    altitude           = 28.0,
    min_altitude       = 6.5,
    max_altitude       = 68.0,
    pitch_low_deg      = 22.0,
    pitch_high_deg     = 66.0,
    pitch_offset_deg   = 0.0,
    yaw_deg            = 0.0,
    pan_speed_min      = 16.0,
    pan_speed_max      = 70.0,
    fast_pan_mult      = 2.0,
    zoom_speed         = 0.14,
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

-- Unit Archetypes (100-200 soldier prototype scale)
M.archetypes = {
    swordsman = {
        id             = "swordsman",
        name           = "Swordsmen",
        short          = "SWD",
        men            = 24,
        default_cols   = 8,
        spacing_x      = 1.25,
        spacing_z      = 1.35,
        jitter         = 0.14,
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
        men            = 24,
        default_cols   = 8,
        spacing_x      = 1.22,
        spacing_z      = 1.32,
        jitter         = 0.12,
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
        men            = 18,
        default_cols   = 9,
        spacing_x      = 1.35,
        spacing_z      = 1.45,
        jitter         = 0.18,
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
        men            = 12,
        default_cols   = 6,
        spacing_x      = 2.05,
        spacing_z      = 2.45,
        jitter         = 0.22,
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
}

return M
'@

# =============================================================================
# 4. shared/ui_skin.lua
# =============================================================================
Write-GameFile -RelPath "shared/ui_skin.lua" -Content @'
-- Persistent Sprite UI Skin, Fonts, Portraits, Stance Icons & Contextual Cursors
local manifest = require("shared.assets_manifest")

local M = {
    loaded         = false,
    tex            = {},
    icons          = {},
    cursors        = {},
    fonts          = {},
    current_cursor = nil,
}

local function load_tex_persistent(path)
    if not path then return nil end
    return engine.assets.load_texture(path, { scope = "persistent", bilinear = true })
end

function M.load_persistent()
    if M.loaded then
        M.apply()
        return
    end

    for k, path in pairs(manifest.ui) do
        M.tex[k] = load_tex_persistent(path)
    end
    for k, path in pairs(manifest.icons) do
        M.icons[k] = load_tex_persistent(path)
    end
    for k, path in pairs(manifest.cursors) do
        M.cursors[k] = load_tex_persistent(path)
    end

    M.fonts.title  = engine.assets.load_font(manifest.fonts.title,  44, { scope = "persistent" })
    M.fonts.header = engine.assets.load_font(manifest.fonts.header, 28, { scope = "persistent" })
    M.fonts.body   = engine.assets.load_font(manifest.fonts.body,   24, { scope = "persistent" })
    M.fonts.body_b = engine.assets.load_font(manifest.fonts.body_b, 24, { scope = "persistent" })

    M.loaded = true
    M.apply()
end

function M.apply()
    if M.fonts.body then
        engine.ui.set_default_font(M.fonts.body)
    end

    engine.ui.set_skin({
        enabled           = true,
        panel_tex         = M.tex.panel,
        panel_slice       = { 24, 24, 24, 24 },
        panel_tint        = { 255, 255, 255, 246 },
        btn_normal_tex    = M.tex.btn_normal,
        btn_hover_tex     = M.tex.btn_hover,
        btn_pressed_tex   = M.tex.btn_pressed,
        btn_disabled_tex  = M.tex.btn_disabled,
        btn_slice         = { 18, 16, 18, 16 },
        bar_bg_tex        = M.tex.bar_bg,
        bar_fill_tex      = M.tex.bar_fill,
        bar_slice         = { 10, 6, 10, 6 },
        bar_pad_x         = 4,
        bar_pad_y         = 3,
        card_tex          = M.tex.card_normal,
        card_hover_tex    = M.tex.card_hover,
        card_selected_tex = M.tex.card_selected,
        card_slice        = { 22, 22, 22, 22 },
        marquee_tex       = M.tex.marquee,
        marquee_slice     = { 18, 18, 18, 18 },
        marquee_tint      = { 135, 248, 165, 220 },
        marquee_fill      = { 92, 232, 134, 42 },
        marquee_border    = { 142, 250, 168, 235 },
    })

    M.set_cursor("pointer")
end

function M.set_cursor(kind)
    if M.current_cursor == kind then return end
    M.current_cursor = kind
    local tex = M.cursors[kind] or M.cursors.pointer
    if not tex then return end

    local hx, hy = 4, 4
    if kind == "move" or kind == "attack" or kind == "shoot" then
        hx, hy = 16, 16
    end
    engine.ui.set_cursor(tex, {
        hotspot_x = hx,
        hotspot_y = hy,
        width     = 30,
        height    = 30,
    })
end

function M.get_icon(key)
    return M.icons[key]
end

return M
'@

# =============================================================================
# 5. shared/sfx.lua
# =============================================================================
Write-GameFile -RelPath "shared/sfx.lua" -Content @'
-- SFX-Only Battlefield & UI Audio Bus (Zero Music; Altitude-Aware Wind Loop)
local manifest = require("shared.assets_manifest")

local M = {
    loaded    = false,
    sounds    = {},
    pools     = {},
    wind_loop = nil,
}

local function load_one(path)
    if not path then return nil end
    return engine.audio.load(path, "persistent")
end

local function load_pool(list)
    local out = {}
    if type(list) ~= "table" then return out end
    for _, p in ipairs(list) do
        local id = load_one(p)
        if id then out[#out + 1] = id end
    end
    return out
end

function M.load_persistent()
    if M.loaded then return end

    engine.audio.set_master_volume(0.85)
    engine.audio.set_sfx_volume(0.85)

    local s = manifest.sfx
    M.sounds.war_horn           = load_one(s.war_horn)
    M.sounds.wind_loop          = load_one(s.wind_loop)
    M.sounds.settlement_capture = load_one(s.settlement_capture)
    M.sounds.bow_shoot          = load_one(s.bow_shoot)
    M.sounds.ui_click           = load_one(s.ui_click)
    M.sounds.ui_hover           = load_one(s.ui_hover)
    M.sounds.ui_switch          = load_one(s.ui_switch)
    M.sounds.ui_order           = load_one(s.ui_order)

    M.pools.arrow_whoosh = load_pool(s.arrow_whoosh)
    M.pools.arrow_hit    = load_pool(s.arrow_hit)
    M.pools.sword_clash  = load_pool(s.sword_clash)
    M.pools.sword_heavy  = load_pool(s.sword_heavy)
    M.pools.shield_thud  = load_pool(s.shield_thud)
    M.pools.melee_hit    = load_pool(s.melee_hit)
    M.pools.blade_draw   = load_pool(s.blade_draw)
    M.pools.march_grass  = load_pool(s.march_grass)
    M.pools.gallop       = load_pool(s.gallop)

    M.loaded = true
end

function M.play_ui(key, volume)
    local id = M.sounds[key]
    if id then
        engine.audio.play(id, { volume = volume or 0.45, pitch_jitter = 0.04 })
    end
end

function M.play_horn(volume)
    if M.sounds.war_horn then
        engine.audio.play(M.sounds.war_horn, { volume = volume or 0.55, pitch = 0.96, pitch_jitter = 0.03 })
    end
end

function M.play_pool_3d(pool_key, x, y, z, volume)
    local pool = M.pools[pool_key]
    if not pool or #pool == 0 then return end
    local id = pool[math.random(1, #pool)]
    engine.audio.play_3d(id, x, y, z, {
        volume       = volume or 0.55,
        pitch_jitter = 0.10,
        min_dist     = 6.0,
        max_dist     = 72.0,
    })
end

function M.start_battlefield_wind()
    M.stop_battlefield_wind()
    if M.sounds.wind_loop then
        M.wind_loop = engine.audio.play_loop(M.sounds.wind_loop, 0.14, 0.92)
    end
end

function M.update_wind_for_altitude(zoom_t)
    if M.wind_loop and engine.audio.is_loop_valid(M.wind_loop) then
        -- Louder high-altitude mountain breeze when zoomed out; quiet ground clash when zoomed in
        local vol = 0.08 + math.max(0.0, math.min(1.0, zoom_t or 0.35)) * 0.22
        engine.audio.set_loop_volume(M.wind_loop, vol)
    end
end

function M.stop_battlefield_wind()
    if M.wind_loop then
        engine.audio.stop_loop(M.wind_loop)
        M.wind_loop = nil
    end
end

return M
'@

# =============================================================================
# 6. shared/battlefield.lua
# =============================================================================
Write-GameFile -RelPath "shared/battlefield.lua" -Content @'
-- Production Battlefield Setup: 60-30-10 Stylized Terrain, Lighting & Swaying Scenery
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

    -- 1. Rolling tactical hills (slope-rock + macro-meadow shader automatically active)
    engine.terrain.create_hills(
        bf.grid_res,
        bf.size_x,
        opts.max_y or bf.max_y,
        bf.size_z,
        0.0,
        tuning.colors.terrain_tint,
        false
    )

    -- 2. Golden-angle stylized daylight & crisp distance-faded outlines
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

    -- 3. Subtle drifting wind leaves
    engine.particles.clear()
    engine.particles.set_wind(true, 0.85, -0.10, 0.35, 2.4)
    engine.particles.prewarm_leaves(0.0, 3.0, 0.0, 18)

    -- 4. Perimeter forests, boulders, bushes & swaying faction camp banners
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
    local banner_blue = engine.assets.load_model(manifest.models.banners.blue, { build_outline = true })
    local banner_red  = engine.assets.load_model(manifest.models.banners.red,  { build_outline = true })

    local props = {}

    -- Place scenic tree groves along east/west flanks & perimeter (keeping central valley open for formations)
    local tree_count = opts.tree_count or 44
    for i = 1, tree_count do
        local r1 = deterministic_rand(i * 3.1 + 1.0)
        local r2 = deterministic_rand(i * 5.7 + 2.0)
        local r3 = deterministic_rand(i * 7.3 + 4.0)

        local x, z
        if i <= 26 then
            -- Flank groves left/right
            local side = (i % 2 == 0) and 1.0 or -1.0
            x = side * (34.0 + r1 * 34.0)
            z = (r2 - 0.5) * 116.0
        else
            -- Far north/south ridge lines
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
                    position    = { x, y - 0.12, z },
                    rotation    = { 0, r1 * 360.0, 0 },
                    scale       = sc,
                    tint        = { 218, 224, 210, 255 }, -- 30% desaturated scenery
                    outline     = false,
                    cast_shadow = true,
                    wind_sway   = 0.14 + r3 * 0.08,
                })
                if id then props[#props + 1] = id end
            end
        end
    end

    -- Scatter boulders & bushes around flanks
    for i = 1, 18 do
        local r1 = deterministic_rand(100 + i * 4.3)
        local r2 = deterministic_rand(200 + i * 6.1)
        local side = (i % 2 == 0) and 1.0 or -1.0
        local x = side * (26.0 + r1 * 36.0)
        local z = (r2 - 0.5) * 105.0
        if engine.terrain.is_inside(x, z) then
            local y = engine.terrain.get_height(x, z)
            local mdl = (i % 3 == 0) and bush_model or rock_models[(i % #rock_models) + 1]
            if mdl then
                local id = engine.entity.spawn({
                    model       = mdl,
                    position    = { x, y - 0.08, z },
                    rotation    = { 0, r2 * 360.0, 0 },
                    scale       = 0.80 + r1 * 0.70,
                    tint        = { 205, 206, 198, 255 },
                    outline     = (i % 3 ~= 0),
                    cast_shadow = true,
                    wind_sway   = (i % 3 == 0) and 0.16 or 0.0,
                })
                if id then props[#props + 1] = id end
            end
        end
    end

    -- Swaying army camp heraldry banners on south (Blue) & north (Red) ridges
    local banner_spots = {
        { x = -18, z =  30, mdl = banner_blue, yaw = 180 },
        { x =  18, z =  30, mdl = banner_blue, yaw = 180 },
        { x = -18, z = -30, mdl = banner_red,  yaw = 0 },
        { x =  18, z = -30, mdl = banner_red,  yaw = 0 },
    }
    for _, b in ipairs(banner_spots) do
        if b.mdl and engine.terrain.is_inside(b.x, b.z) then
            local y = engine.terrain.get_height(b.x, b.z)
            local id = engine.entity.spawn({
                model       = b.mdl,
                position    = { b.x, y, b.z },
                rotation    = { 0, b.yaw, 0 },
                scale       = 1.45,
                wind_sway   = 0.28,
            })
            if id then props[#props + 1] = id end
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

# =============================================================================
# 7. shared/regiment.lua
# =============================================================================
Write-GameFile -RelPath "shared/regiment.lua" -Content @'
-- Production Regiment & Soldier Module (Formations, Desynced Anims, Banners, Tactical Overlays)
local manifest = require("shared.assets_manifest")
local clips    = require("shared.anim_clips")
local tuning   = require("shared.tuning")
local ui_skin  = require("shared.ui_skin")

local M = {}

local next_regiment_id = 1

function M.reset_ids()
    next_regiment_id = 1
end

-- Preload all 4 archetype models + regiment banners for the current scene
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
    -- Forward = (sin yaw, cos yaw), Right = (cos yaw, -sin yaw)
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

        -- Subtle organic micro-offset jitter so ranks look like real soldiers, not robots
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

        -- Desynchronized idle phase & slight speed variance per soldier
        local start_frame = ((i * 7.31) % math.max(1, max_idle_frames - 1))
        local anim_fps    = (clip_info and clip_info.fps or 30.0) * (0.90 + (i % 5) * 0.045)
        if eid and clip_info then
            engine.entity.play_anim(eid, clip_info.idle, true, anim_fps, start_frame)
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
            anim_fps   = anim_fps,
        }
    end

    -- Regiment standard bearer banner standing cleanly at the rear center of the formation
    local by_x = cx - math.sin(math.rad(yaw)) * ((rows * 0.5 + 0.5) * arch.spacing_z)
    local by_z = cz - math.cos(math.rad(yaw)) * ((rows * 0.5 + 0.5) * arch.spacing_z)
    local by_y = engine.terrain.is_loaded() and engine.terrain.get_height(by_x, by_z) or 0.0
    local banner_mdl = is_player and models.banners.player or models.banners.enemy
    local banner_eid = nil
    if banner_mdl then
        banner_eid = engine.entity.spawn({
            model     = banner_mdl,
            position  = { by_x, by_y, by_z },
            rotation  = { 0.0, yaw, 0.0 },
            scale     = 0.95,
            wind_sway = 0.24,
        })
    end

    local half_w = (used_cols * arch.spacing_x) * 0.5 + 0.6
    local half_d = (rows * arch.spacing_z) * 0.5 + 0.6
    local radius = math.sqrt(half_w * half_w + half_d * half_d)

    local reg = {
        id             = next_regiment_id,
        name           = desc.name or arch.name,
        faction        = faction,
        is_player      = is_player,
        archetype      = desc.archetype,
        arch           = arch,
        clips          = clip_info,
        x              = cx,
        y              = engine.terrain.is_loaded() and engine.terrain.get_height(cx, cz) or 0.0,
        z              = cz,
        yaw_deg        = yaw,
        cols           = used_cols,
        rows           = rows,
        half_w         = half_w,
        half_d         = half_d,
        radius         = radius,
        soldiers       = soldiers,
        alive_count    = count,
        max_count      = count,
        morale         = arch.morale,
        max_morale     = arch.morale,
        banner_entity  = banner_eid,
        selected       = false,
        hovered        = false,
        control_group  = desc.control_group or nil,
        stance_run     = false,
        stance_guard   = false,
        stance_skirmish = (desc.archetype == "archer"),
        stance_fire    = (desc.archetype == "archer"),
        routing        = false,
    }
    next_regiment_id = next_regiment_id + 1
    return reg
end

function M.spawn_skirmish_armies(models)
    M.reset_ids()
    local regs = {}

    -- Player Army (South, facing North yaw = 180) - 6 regiments (~114 soldiers)
    local p_layout = {
        { archetype = "swordsman", x = -7.5,  z =  16.0, yaw_deg = 180, name = "1st Swords",   control_group = 1 },
        { archetype = "swordsman", x =  7.5,  z =  16.0, yaw_deg = 180, name = "2nd Swords",   control_group = 1 },
        { archetype = "spearman",  x = -21.0, z =  17.5, yaw_deg = 180, name = "Left Spears",  control_group = 2 },
        { archetype = "spearman",  x =  21.0, z =  17.5, yaw_deg = 180, name = "Right Spears", control_group = 2 },
        { archetype = "archer",    x =   0.0, z =  25.5, yaw_deg = 180, name = "Longbowmen",   control_group = 3 },
        { archetype = "cavalry",   x =  33.0, z =  24.0, yaw_deg = 180, name = "Royal Lancers", control_group = 4 },
    }
    for _, d in ipairs(p_layout) do
        d.faction = "player"
        regs[#regs + 1] = M.spawn(models, d)
    end

    -- Enemy Army (North, facing South yaw = 0) - 6 regiments (~114 soldiers)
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

-- Returns HP ratio 0..1 across living soldiers
function M.get_hp_ratio(reg)
    if reg.max_count <= 0 then return 0.0 end
    local sum = 0.0
    for _, s in ipairs(reg.soldiers) do
        if s.alive then sum = sum + s.hp end
    end
    return math.max(0.0, math.min(1.0, sum / (reg.max_count * reg.arch.hp)))
end

-- Draws terrain-hugging selection rings, archer firing arcs & Space tactical peek footprint
function M.draw_tactical_overlays(regiments, tactical_peek)
    for _, reg in ipairs(regiments) do
        if reg.alive_count > 0 then
            local show = reg.selected or reg.hovered or tactical_peek
            if show then
                local ring_col = reg.is_player and tuning.colors.select_ring or tuning.colors.enemy_ring
                local fill_col = reg.is_player and tuning.colors.select_fill or tuning.colors.enemy_fill
                if not reg.selected and reg.hovered and reg.is_player then
                    ring_col = tuning.colors.hover_ring
                    fill_col = { 248, 224, 118, 26 }
                elseif not reg.selected and not reg.hovered and tactical_peek then
                    ring_col = reg.is_player and { 90, 180, 248, 165 } or { 228, 86, 80, 155 }
                    fill_col = { 0, 0, 0, 0 }
                end

                engine.tactical.ring(reg.x, reg.z, reg.radius * 0.86, {
                    thickness  = reg.selected and 0.28 or 0.18,
                    color      = ring_col,
                    fill_color = fill_col,
                    dashed     = (not reg.selected and not reg.hovered),
                })

                -- Facing arrow tip at front of regiment
                local rad = math.rad(reg.yaw_deg)
                local fx, fz = math.sin(rad), math.cos(rad)
                local front = reg.half_d + 0.5
                engine.tactical.arrow(
                    reg.x + fx * (front * 0.55), reg.z + fz * (front * 0.55),
                    reg.x + fx * (front + 2.0),  reg.z + fz * (front + 2.0),
                    { width = 0.26, head_width = 0.95, head_length = 1.15, color = ring_col }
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
                            thickness  = 0.18,
                            color      = tuning.colors.arc_stroke,
                            fill_color = tuning.colors.arc_fill,
                        }
                    )
                end
            end
        end
    end
end

-- Compact world_to_screen floating regiment banners (sprite-framed, scale-aware)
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
                    local bw, bh = 74, 28
                    local rect = { x = vx - bw * 0.5, y = vy - bh, w = bw, h = bh }
                    local tint = reg.is_player
                        and (reg.selected and { 155, 225, 255, 255 } or { 210, 228, 255, 225 })
                        or  { 255, 185, 180, 225 }

                    engine.ui.panel(rect, { tint = tint })

                    local icon = ui_skin.get_icon(reg.arch.portrait_key)
                    if icon then
                        local ic_col = reg.is_player and tuning.colors.player_primary or tuning.colors.enemy_primary
                        engine.ui.image(icon, { x = rect.x + 5, y = rect.y + 4, w = 18, h = 18 }, ic_col)
                    end

                    local count_str = tostring(reg.alive_count)
                    if reg.control_group and reg.is_player then
                        count_str = "[" .. reg.control_group .. "] " .. count_str
                    end
                    engine.ui.label(count_str, rect.x + 26, rect.y + 3, 13, tuning.colors.parchment, "left", ui_skin.fonts.header)

                    -- Tiny HP bar at bottom of floating badge
                    local hp_ratio = M.get_hp_ratio(reg)
                    local bar_col = reg.is_player and tuning.colors.hp_green or tuning.colors.enemy_primary
                    engine.ui.progress_bar({ x = rect.x + 25, y = rect.y + 18, w = bw - 31, h = 6 }, hp_ratio, {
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
# 8. shared/selection.lua
# =============================================================================
Write-GameFile -RelPath "shared/selection.lua" -Content @'
-- Production PC RTS Mouse Selection & Control Group Controller
-- Supports: LMB click, marquee drag (live highlight), Shift toggle, Ctrl/double-click same-type, 1-6 groups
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

-- Finds the closest regiment under mouse world ray or screen banner
function M.pick_regiment_at_mouse(regiments, mx, my, wx, wz, has_world)
    local best = nil
    local best_score = 1e9

    -- 1. Check screen-space proximity to regiment banner / center first (generous & crisp)
    for _, reg in ipairs(regiments) do
        if reg.alive_count > 0 then
            local vis, sx, sy = engine.camera.world_to_screen(reg.x, reg.y + 1.4, reg.z)
            if vis then
                local d2 = (sx - mx) * (sx - mx) + (sy - my) * (sy - my)
                if d2 < 46.0 * 46.0 and d2 < best_score then
                    best_score = d2
                    best = reg
                end
            end
        end
    end
    if best then return best end

    -- 2. Fallback to ground footprint radius check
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

function M.update(state, regiments, hud_blocked)
    local mx, my = engine.input.mouse_pos()
    local wx, _, wz, has_world = engine.input.mouse_world()
    local shift_down = engine.input.is_down("shift")
    local ctrl_down  = engine.input.is_down("ctrl")
    local now        = engine.time.unscaled_elapsed()

    state.tactical_peek = engine.input.is_down("space")

    -- Clear transient hover flags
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

    -- Start LMB press / marquee
    if not hud_blocked and engine.input.is_pressed("lmb") then
        state.dragging     = true
        state.drag_start_x = mx
        state.drag_start_y = my
        state.drag_curr_x  = mx
        state.drag_curr_y  = my
    end

    -- Active marquee drag: live-highlight friendly regiments inside screen box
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
                if reg.is_player and reg.alive_count > 0 then
                    local vis, sx, sy = engine.camera.world_to_screen(reg.x, reg.y + 1.0, reg.z)
                    if vis and sx >= x0 and sx <= x1 and sy >= y0 and sy <= y1 then
                        reg.hovered = true
                    end
                end
            end
        end
    end

    -- Release LMB: finalize click or marquee box
    if state.dragging and engine.input.is_released("lmb") then
        state.dragging = false
        local dx = math.abs(state.drag_curr_x - state.drag_start_x)
        local dy = math.abs(state.drag_curr_y - state.drag_start_y)

        if dx >= state.drag_threshold or dy >= state.drag_threshold then
            -- Marquee selection
            local x0 = math.min(state.drag_start_x, state.drag_curr_x)
            local x1 = math.max(state.drag_start_x, state.drag_curr_x)
            local y0 = math.min(state.drag_start_y, state.drag_curr_y)
            local y1 = math.max(state.drag_start_y, state.drag_curr_y)

            if not shift_down then M.clear_selection(regiments) end
            local hits = 0
            for _, reg in ipairs(regiments) do
                if reg.is_player and reg.alive_count > 0 then
                    local vis, sx, sy = engine.camera.world_to_screen(reg.x, reg.y + 1.0, reg.z)
                    if vis and sx >= x0 and sx <= x1 and sy >= y0 and sy <= y1 then
                        reg.selected = true
                        hits = hits + 1
                    end
                end
            end
            if hits > 0 then sfx.play_ui("ui_click", 0.50) end
        else
            -- Single / Double / Ctrl / Shift Click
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

    -- Tab selects all friendly regiments
    if engine.input.is_pressed("select_all") then
        for _, reg in ipairs(regiments) do
            if reg.is_player and reg.alive_count > 0 then
                reg.selected = true
            end
        end
        sfx.play_ui("ui_switch", 0.50)
    end

    -- Number keys 1..6: Ctrl+N assigns control group; N recalls group (double-tap jumps camera)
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

    -- Contextual Sprite Cursor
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
# 9. scenes/hub.lua (Test-Scene Ladder Launcher)
# =============================================================================
Write-GameFile -RelPath "scenes/hub.lua" -Content @'
-- Ski Total War - Test-Scene Ladder Hub (100% Sprite UI)
local tuning  = require("shared.tuning")
local ui_skin = require("shared.ui_skin")
local sfx     = require("shared.sfx")

local scene = {}

local LADDER = {
    { id = "t01_battlefield_cam", title = "T01 - Battlefield & RTS Camera",     ready = true,  desc = "Hills, slope-rock, wind sway, RTS cam & armies" },
    { id = "t02_mouse_selection", title = "T02 - Mouse Selection & Groups",     ready = true,  desc = "Marquee drag, Shift/Ctrl/double-click, 1-6, cursors" },
    { id = "t03_formations_drag", title = "T03 - RMB Formations & March",       ready = false, desc = "Next: RMB drag width/facing ghosts & marching" },
    { id = "t04_hud_unit_cards",  title = "T04 - Battle HUD & Unit Cards",      ready = false, desc = "Next: Elevating cards, minimap, speed & stances" },
    { id = "t05_melee_cavalry",   title = "T05 - Melee Clash & Cavalry Charge", ready = false, desc = "Next: Front-rank pairing, spear brace, flank shock" },
    { id = "t06_archers_volleys", title = "T06 - Archers & Parabolic Volleys",  ready = false, desc = "Next: Firing arcs, arrow trails, stuck arrows" },
    { id = "t07_morale_audio_ai", title = "T07 - Morale, Audio & Skirmish AI",  ready = false, desc = "Next: Routing, diegetic SFX & tactical AI" },
    { id = "t08_campaign_map",    title = "T08 - 3D Campaign Map & Army Prep",  ready = false, desc = "Next: Turn map, flags, recruit/disband/merge" },
}

function scene:on_enter()
    engine.time.set_scale(1.0)
    engine.tactical.clear()
    ui_skin.apply()
    sfx.stop_battlefield_wind()

    -- Ambient scenic backdrop behind menu
    engine.terrain.create_hills(48, 120.0, 5.5, 120.0, 0.0, tuning.colors.terrain_tint, false)
    engine.env.apply_preset("day")
    engine.env.set_sun_angles(44.0, 34.0)
    engine.env.set_fog(true, 40.0, 0.015)
    engine.env.set_style("clean_cel")

    engine.camera.set_mode("orbital")
    engine.camera.set_target(0.0, 2.5, 0.0)
    engine.camera.set_orbital({ yaw_deg = 25.0, pitch_deg = 24.0, distance = 38.0, auto_speed = 6.0 })
end

function scene:on_update(dt)
    if engine.input.is_pressed("esc") then
        engine.scene.quit()
    end
end

function scene:on_draw_ui()
    local vw, vh = engine.ui.virtual_size()
    engine.ui.dim_backdrop(0.32)

    local panel_w, panel_h = 740, 580
    local box = engine.ui.anchor_rect("center", 0, 0, panel_w, panel_h)
    engine.ui.panel(box)

    -- Crest & Title
    local icon = ui_skin.get_icon("hud_banner")
    if icon then
        engine.ui.image(icon, { x = box.x + 34, y = box.y + 24, w = 44, h = 44 }, tuning.colors.gold)
        engine.ui.image(icon, { x = box.x + panel_w - 78, y = box.y + 24, w = 44, h = 44 }, tuning.colors.gold)
    end
    engine.ui.label("SKI TOTAL WAR", vw * 0.5, box.y + 24, 34, tuning.colors.gold, "center", ui_skin.fonts.title)
    engine.ui.label("TEST-SCENE LADDER  |  PHASE 3A  |  MOUSE & KEYBOARD ONLY",
                    vw * 0.5, box.y + 64, 14, tuning.colors.parchment, "center", ui_skin.fonts.header)

    -- 2-column grid of test-scene buttons
    local col_w = 320
    local row_h = 84
    local gap_x = 24
    local gap_y = 14
    local start_x = box.x + (panel_w - (col_w * 2 + gap_x)) * 0.5
    local start_y = box.y + 104

    for idx, item in ipairs(LADDER) do
        local col = (idx - 1) % 2
        local row = math.floor((idx - 1) / 2)
        local rx = start_x + col * (col_w + gap_x)
        local ry = start_y + row * (row_h + gap_y)

        local btn_rect = { x = rx, y = ry, w = col_w, h = 44 }
        local label = item.ready and item.title or (item.title .. " [WIP]")
        if engine.ui.button(btn_rect, label, { enabled = item.ready, font = ui_skin.fonts.header }) then
            sfx.play_horn(0.45)
            engine.scene.load(item.id)
        end
        engine.ui.label(item.desc, rx + 8, ry + 48, 13,
                        item.ready and tuning.colors.parchment or { 150, 145, 135, 210 },
                        "left", ui_skin.fonts.body)
    end

    local quit_rect = { x = vw * 0.5 - 110, y = box.y + panel_h - 62, w = 220, h = 40 }
    if engine.ui.button(quit_rect, "QUIT TO DESKTOP", { font = ui_skin.fonts.header }) then
        sfx.play_ui("ui_click")
        engine.scene.quit()
    end
end

return scene
'@

# =============================================================================
# 10. scenes/tests/t01_battlefield_cam.lua
# =============================================================================
Write-GameFile -RelPath "scenes/tests/t01_battlefield_cam.lua" -Content @'
-- T01: Battlefield & RTS Camera Test Scene
-- Verifies: SKI_CAM_RTS pitch curve, WASD/Edge pan, MMB orbit, Q/E rotate, jump_to,
-- living battlefield shaders (windSway trees/banners, slope-rock, distance-faded outlines),
-- desynchronized soldier animations & altitude-aware wind SFX.
local tuning      = require("shared.tuning")
local ui_skin     = require("shared.ui_skin")
local sfx         = require("shared.sfx")
local battlefield = require("shared.battlefield")
local regiment    = require("shared.regiment")

local scene = {}
local STYLES = { "clean_cel", "comic_hatch", "halftone" }

function scene:on_enter(params)
    engine.time.set_scale(1.0)
    engine.tactical.clear()
    ui_skin.apply()
    ui_skin.set_cursor("pointer")

    self.headless_smoke = params and params.headless_smoke or false
    self.style_idx = 1
    self.paused = false

    self.bf        = battlefield.build({ cam_x = 0.0, cam_z = 8.0, style = STYLES[self.style_idx] })
    self.models    = regiment.load_scene_models()
    self.regiments = regiment.spawn_skirmish_armies(self.models)

    sfx.start_battlefield_wind()
    if not self.headless_smoke then
        sfx.play_horn(0.45)
    end
end

function scene:on_exit()
    engine.tactical.clear()
    sfx.stop_battlefield_wind()
    engine.time.set_scale(1.0)
end

function scene:on_update(dt)
    if self.headless_smoke and _G.SKI_RTS_HEADLESS_SMOKE then
        _G.SKI_RTS_HEADLESS_SMOKE.advance("t01_battlefield_cam")
    end

    if engine.input.is_pressed("esc") then
        sfx.play_ui("ui_click")
        engine.scene.load("hub")
        return
    end

    if engine.input.is_pressed("cycle_style") then
        self.style_idx = (self.style_idx % #STYLES) + 1
        engine.env.set_style(STYLES[self.style_idx])
        sfx.play_ui("ui_switch")
    end

    if engine.input.is_pressed("pause") then
        self.paused = not self.paused
        engine.time.set_scale(self.paused and 0.0 or 1.0)
        sfx.play_ui("ui_switch")
    end

    local rts = engine.camera.get_rts()
    sfx.update_wind_for_altitude(rts.zoom_t)

    -- Rebuild terrain-hugging tactical peek when holding Space
    engine.tactical.clear()
    regiment.draw_tactical_overlays(self.regiments, engine.input.is_down("space"))
end

function scene:on_draw_ui()
    regiment.draw_floating_banners(self.regiments)

    local rts = engine.camera.get_rts()
    local top = engine.ui.anchor_rect("top_left", 14, 14, 370, 148)
    engine.ui.panel(top)
    engine.ui.label("T01: BATTLEFIELD & RTS CAMERA", top.x + 16, top.y + 12, 16, tuning.colors.gold, "left", ui_skin.fonts.header)
    engine.ui.label(string.format("Alt: %.1fm   Pitch: %.1f deg   Yaw: %.0f deg", rts.altitude, rts.pitch_deg, rts.yaw_deg),
                    top.x + 16, top.y + 38, 15, tuning.colors.parchment, "left", ui_skin.fonts.body)
    engine.ui.label(string.format("Style [F2]: %s   |   Sim [P]: %s", STYLES[self.style_idx], self.paused and "PAUSED (Cam Active)" or "1.0x"),
                    top.x + 16, top.y + 62, 14, tuning.colors.gold_soft, "left", ui_skin.fonts.body)
    engine.ui.label("WASD/Edge: Pan   Wheel: Zoom   MMB/Q,E: Orbit",
                    top.x + 16, top.y + 92, 13, tuning.colors.parchment, "left", ui_skin.fonts.body)
    engine.ui.label("Shift: Fast Pan   Hold Space: Tactical Peek   Esc: Hub",
                    top.x + 16, top.y + 114, 13, tuning.colors.parchment, "left", ui_skin.fonts.body)

    -- Quick Jump-To camera bookmarks (top-right)
    local nav = engine.ui.anchor_rect("top_right", 14, 14, 210, 198)
    engine.ui.panel(nav)
    engine.ui.label("CAMERA JUMP", nav.x + 105, nav.y + 10, 14, tuning.colors.gold, "center", ui_skin.fonts.header)

    if engine.ui.button({ x = nav.x + 16, y = nav.y + 36, w = 178, h = 32 }, "Player Line", { font = ui_skin.fonts.header }) then
        sfx.play_ui("ui_click")
        engine.camera.jump_to(0.0, 18.0, false)
    end
    if engine.ui.button({ x = nav.x + 16, y = nav.y + 74, w = 178, h = 32 }, "Enemy Line", { font = ui_skin.fonts.header }) then
        sfx.play_ui("ui_click")
        engine.camera.jump_to(0.0, -18.0, false)
    end
    if engine.ui.button({ x = nav.x + 16, y = nav.y + 112, w = 178, h = 32 }, "Cavalry Flank", { font = ui_skin.fonts.header }) then
        sfx.play_ui("ui_click")
        engine.camera.jump_to(32.0, 22.0, false)
    end
    if engine.ui.button({ x = nav.x + 16, y = nav.y + 150, w = 178, h = 34 }, "Next: T02 Selection", { font = ui_skin.fonts.header }) then
        sfx.play_ui("ui_order")
        engine.scene.load("t02_mouse_selection")
    end
end

return scene
'@

# =============================================================================
# 11. scenes/tests/t02_mouse_selection.lua
# =============================================================================
Write-GameFile -RelPath "scenes/tests/t02_mouse_selection.lua" -Content @'
-- T02: Mouse Selection, Marquee Drag, Control Groups & Elevating Unit Card Strip
-- Mounts production shared/battlefield, shared/regiment & shared/selection modules.
local tuning      = require("shared.tuning")
local ui_skin     = require("shared.ui_skin")
local sfx         = require("shared.sfx")
local battlefield = require("shared.battlefield")
local regiment    = require("shared.regiment")
local selection   = require("shared.selection")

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
    self.selected  = {}
    self.hud_rects = {}

    sfx.start_battlefield_wind()
end

function scene:on_exit()
    engine.tactical.clear()
    sfx.stop_battlefield_wind()
    engine.time.set_scale(1.0)
end

function scene:is_mouse_over_hud()
    for _, r in ipairs(self.hud_rects) do
        if engine.ui.is_hovered(r) then
            return true
        end
    end
    return false
end

function scene:on_update(dt)
    if self.headless_smoke and _G.SKI_RTS_HEADLESS_SMOKE then
        _G.SKI_RTS_HEADLESS_SMOKE.advance("t02_mouse_selection")
    end

    if engine.input.is_pressed("esc") then
        sfx.play_ui("ui_click")
        engine.scene.load("hub")
        return
    end

    local rts = engine.camera.get_rts()
    sfx.update_wind_for_altitude(rts.zoom_t)

    local hud_blocked = self:is_mouse_over_hud()
    self.selected = selection.update(self.sel_state, self.regiments, hud_blocked)

    engine.tactical.clear()
    regiment.draw_tactical_overlays(self.regiments, self.sel_state.tactical_peek)
end

function scene:on_draw_ui()
    regiment.draw_floating_banners(self.regiments)
    selection.draw_marquee(self.sel_state)

    self.hud_rects = {}

    -- Top-left selection telemetry & controls
    local top = engine.ui.anchor_rect("top_left", 14, 14, 390, 128)
    self.hud_rects[#self.hud_rects + 1] = top
    engine.ui.panel(top)
    engine.ui.label("T02: MOUSE SELECTION & GROUPS", top.x + 16, top.y + 12, 16, tuning.colors.gold, "left", ui_skin.fonts.header)
    engine.ui.label(string.format("Selected Regiments: %d   |   Hover: %s",
                    #self.selected,
                    self.sel_state.hovered_reg and self.sel_state.hovered_reg.name or "none"),
                    top.x + 16, top.y + 38, 15, tuning.colors.parchment, "left", ui_skin.fonts.body)
    engine.ui.label("LMB Click/Drag: Select   Shift: Toggle   Ctrl/2xClick: Type",
                    top.x + 16, top.y + 68, 13, tuning.colors.gold_soft, "left", ui_skin.fonts.body)
    engine.ui.label("1-6: Group (Ctrl+1-6 Assign)   Tab: All   Space: Peek",
                    top.x + 16, top.y + 92, 13, tuning.colors.parchment, "left", ui_skin.fonts.body)

    -- Top-right Hub button
    local nav = engine.ui.anchor_rect("top_right", 14, 14, 160, 56)
    self.hud_rects[#self.hud_rects + 1] = nav
    engine.ui.panel(nav)
    if engine.ui.button({ x = nav.x + 12, y = nav.y + 10, w = 136, h = 36 }, "Back to Hub", { font = ui_skin.fonts.header }) then
        sfx.play_ui("ui_click")
        engine.scene.load("hub")
    end

    -- Bottom-center elevating sprite Unit Cards (previewing our Phase 1C engine.ui.unit_card)
    local player_regs = {}
    for _, reg in ipairs(self.regiments) do
        if reg.is_player then player_regs[#player_regs + 1] = reg end
    end

    local card_w, card_h, gap = 82, 114, 8
    local strip_w = #player_regs * card_w + math.max(0, #player_regs - 1) * gap + 24
    local tray = engine.ui.anchor_rect("bottom_center", 0, 10, strip_w, card_h + 20)
    self.hud_rects[#self.hud_rects + 1] = tray
    engine.ui.panel(tray)

    local shift_down = engine.input.is_down("shift")
    local ctrl_down  = engine.input.is_down("ctrl")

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
            font         = ui_skin.fonts.header,
        })
        if hovered then
            reg.hovered = true
        end
        if clicked then
            if ctrl_down then
                selection.select_same_type(self.regiments, reg.archetype, shift_down)
                sfx.play_ui("ui_switch", 0.55)
            elseif shift_down then
                reg.selected = not reg.selected
                sfx.play_ui("ui_click", 0.45)
            else
                selection.clear_selection(self.regiments)
                reg.selected = true
                sfx.play_ui("ui_click", 0.48)
            end
        end
    end
end

return scene
'@

Write-Host "`nPhase 3A scaffold complete!" -ForegroundColor Green
Write-Host "  1) Headless CI check: .\cmake-build-debug\ski.exe --headless games\ski_total_war" -ForegroundColor Yellow
Write-Host "  2) Launch windowed:   .\cmake-build-debug\ski.exe games\ski_total_war" -ForegroundColor Yellow