engine.log("Booting Ski Smoke Test game (v" .. engine.version .. ")")

engine.scene.register("arena", "scenes/arena.lua")
engine.scene.register("pause", "scenes/pause.lua")

engine.scene.load("arena", { start_crates = 6 })