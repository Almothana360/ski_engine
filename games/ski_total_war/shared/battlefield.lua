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