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