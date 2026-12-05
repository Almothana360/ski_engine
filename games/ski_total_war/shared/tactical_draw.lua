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