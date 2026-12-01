local play = {}

function play:on_enter()
    engine.env.apply_preset('day')
    engine.env.set_style("clean_cel")
    engine.env.set_outline(true, 0.0025, { 0.08, 0.09, 0.14 })

    engine.terrain.create_hills(48, 80, 3, 80, 0, "green", true)

     self.hero_mesh = engine.assets.load_primitive("cylinder", {
        radius = 0.48,
        height = 1.45,
        slices = 18
    })

    local start_y = engine.terrain.get_height(0, 0)
    self.player = engine.entity.spawn({
        model = self.hero_mesh,
        position = {0, start_y, 0},
        tint = 'skyblue',
        tag = 1
    })

    engine.camera.set_mode('topdown')
    engine.camera.set_topdown({
        distance = 18,
        pitch_deg = 50,
        follow_damping = 8
    })
    engine.camera.follow_entity(self.player, true)

    self.elapsed = 0.0
    self.ci_ticks = 0
end

function play:on_update(dt)
    self.elapsed = self.elapsed + dt
    engine.entity. set_rotation(self.player, 0, self.elapsed * 60.0, 0)
end

function play:on_draw_ui()
     local hud = engine.ui.anchor_rect("top_left", 16, 46, 310, 74)
     engine.ui.panel(hud)
     engine.ui.label("MY FIRST SKI ARENA", hud.x + 14, hud.y + 12, 18, "gold", "left")
     engine.ui.label(string.format("Entities: %d  |  Time: %.1fs", engine.entity.count(), self.elapsed),
         hud.x + 14, hud.y + 42, 14, "white", "left")
 end
return play