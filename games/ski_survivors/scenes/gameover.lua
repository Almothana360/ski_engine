local State = require("shared.state")

---@type SkiScene
local GameOver = {}

function GameOver:on_enter()
    engine.ui.reset_focus()
    State.commit_run_to_profile()
end

function GameOver:on_draw_ui()
    engine.ui.dim_backdrop(0.72)

    local panel = engine.ui.anchor_rect("center", 0, 0, 420, 340)
    engine.ui.panel(panel)

    local cx = panel.x + panel.w * 0.5
    local run = State.run

    engine.ui.label("RUN ENDED", cx, panel.y + 22, 32, "red", "center")
    if run.new_record then
        engine.ui.label("NEW HIGH SCORE!", cx, panel.y + 62, 18, "gold", "center")
    end

    engine.ui.label(string.format("Score: %d   (Best: %d)", run.score, State.profile.best_score),
        cx, panel.y + 98, 18, "white", "center")
    engine.ui.label(string.format("Wave Reached: %d   |   Level: %d", run.wave, run.level),
        cx, panel.y + 128, 16, "skyblue", "center")
    engine.ui.label(string.format("Enemies Defeated: %d   |   Time: %.1fs", run.kills, run.elapsed),
        cx, panel.y + 154, 15, "gray", "center")

    local bx, bw = panel.x + 56, panel.w - 112

    if engine.ui.button({ x = bx, y = panel.y + 204, w = bw, h = 46 }, "PLAY AGAIN", true) then
        State.reset_run()
        engine.scene.clear_overlays()
        engine.scene.reload()
    end

    if engine.ui.button({ x = bx, y = panel.y + 264, w = bw, h = 44 }, "TITLE SCREEN", true) then
        engine.scene.clear_overlays()
        engine.scene.load("title")
    end
end

return GameOver