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