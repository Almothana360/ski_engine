local State = require("shared.state")

---@type SkiScene
local Pause = {}

function Pause:on_enter()
    engine.ui.reset_focus()
end

function Pause:on_update(dt)
    if engine.input.is_pressed("pause") or engine.input.is_pressed("cancel") then
        engine.scene.pop_overlay()
    end
end

function Pause:on_draw_ui()
    engine.ui.dim_backdrop(0.58)

    local panel = engine.ui.anchor_rect("center", 0, 0, 340, 350)
    engine.ui.panel(panel)
    engine.ui.label("PAUSED", panel.x + panel.w * 0.5, panel.y + 20, 28, "gold", "center")

    local bx, bw = panel.x + 36, panel.w - 72

    if engine.ui.button({ x = bx, y = panel.y + 72, w = bw, h = 42 }, "Resume", true) then
        engine.scene.pop_overlay()
    end

    local style_lbl = "Style: " .. string.upper(State.current_style())
    if engine.ui.button({ x = bx, y = panel.y + 124, w = bw, h = 42 }, style_lbl, true) then
        State.cycle_style()
    end

    local theme_lbl = "Lighting: " .. string.upper(State.current_theme())
    if engine.ui.button({ x = bx, y = panel.y + 176, w = bw, h = 42 }, theme_lbl, true) then
        State.cycle_theme()
    end

    if engine.ui.button({ x = bx, y = panel.y + 228, w = bw, h = 42 }, "Restart Run", true) then
        State.reset_run()
        engine.scene.clear_overlays()
        engine.scene.reload()
    end

    if engine.ui.button({ x = bx, y = panel.y + 280, w = bw, h = 42 }, "Title Screen", true) then
        engine.scene.clear_overlays()
        engine.scene.load("title")
    end
end

return Pause