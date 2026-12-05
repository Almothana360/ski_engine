-- Quick Transition Loading Screen (prevents UI freeze when launching T01-T06 from Hub)
local loader  = require("shared.loader")
local ui_skin = require("shared.ui_skin")

local scene = {}

function scene:on_enter(params)
    params = params or {}
    ui_skin.apply()
    self.target        = params.target or "hub"
    self.target_params = params.target_params
    self.frames        = 0
    self.ui            = loader.new({
        title    = params.title or "LOADING SCENE",
        subtitle = params.subtitle or "Preparing battlefield assets...",
    })
    self.ui:add("Loading models & terrain...", function() end)
end

function scene:on_update(dt)
    self.frames = self.frames + 1
    if engine.headless or self.frames >= 2 then
        engine.scene.load(self.target, self.target_params)
    end
end

function scene:on_draw_ui()
    self.ui:draw_ui()
end

return scene