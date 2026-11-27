local Pause = {}

function Pause:on_enter()
    engine.ui.reset_focus()
end

function Pause:on_update(dt)
    if engine.input.is_pressed("pause_menu") then
        engine.scene.pop_overlay()
    end
end

function Pause:on_draw_ui()
    engine.ui.dim_backdrop(0.55)

    local panel = engine.ui.anchor_rect("center", 0, 0, 320, 270)
    engine.ui.panel(panel)
    engine.ui.label("PAUSED", panel.x + panel.w * 0.5, panel.y + 24, 28, "gold", "center")

    local r1 = { x = panel.x + 36, y = panel.y + 82,  w = panel.w - 72, h = 44 }
    local r2 = { x = panel.x + 36, y = panel.y + 138, w = panel.w - 72, h = 44 }
    local r3 = { x = panel.x + 36, y = panel.y + 194, w = panel.w - 72, h = 44 }

    if engine.ui.button(r1, "Resume", true) then
        engine.scene.pop_overlay()
    end
    if engine.ui.button(r2, "Restart Arena", true) then
        engine.scene.clear_overlays()
        engine.scene.reload()
    end
    if engine.ui.button(r3, "Quit", true) then
        engine.scene.quit()
    end
end

return Pause