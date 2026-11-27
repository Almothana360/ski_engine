local State = require("shared.state")

engine.log("Booting Ski Survivors (Ski Engine v" .. engine.version .. ")")
State.load_profile()

engine.scene.register("title",    "scenes/title.lua")
engine.scene.register("play",     "scenes/play.lua")
engine.scene.register("levelup",  "scenes/levelup.lua")
engine.scene.register("pause",    "scenes/pause.lua")
engine.scene.register("gameover", "scenes/gameover.lua")

-- In --headless CI mode, jump straight into the arena for automated verification
if engine.headless then
    State.reset_run()
    engine.scene.load("play")
else
    engine.scene.load("title")
end