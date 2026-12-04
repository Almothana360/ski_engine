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