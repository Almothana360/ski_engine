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