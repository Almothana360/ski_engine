local State    = require("shared.state")
local Upgrades = require("shared.upgrades")

---@type SkiScene
local LevelUp = {}

function LevelUp:on_enter()
    engine.ui.reset_focus()
    self.choices = Upgrades.roll(State.run, 3)
end

function LevelUp:on_draw_ui()
    engine.ui.dim_backdrop(0.62)

    local header = engine.ui.anchor_rect("top_center", 0, 52, 560, 74)
    engine.ui.panel(header)
    local hx = header.x + header.w * 0.5
    engine.ui.label(string.format("LEVEL %d REACHED!", State.run.level), hx, header.y + 12, 28, "gold", "center")
    engine.ui.label("Choose an upgrade (Click or D-Pad + A / Enter)", hx, header.y + 44, 15, "white", "center")

    local card_w, card_h, gap = 270, 310, 26
    local total_w = #self.choices * card_w + math.max(0, #self.choices - 1) * gap
    local vw, vh = engine.ui.virtual_size()
    local start_x = (vw - total_w) * 0.5
    local start_y = (vh - card_h) * 0.5 + 24

    for i, upg in ipairs(self.choices) do
        local rank = (State.run.upgrade_ranks[upg.id] or 0) + 1
        local rc = { x = start_x + (i - 1) * (card_w + gap), y = start_y, w = card_w, h = card_h }
        local picked = engine.ui.card(rc, {
            title = upg.title,
            subtitle = "Rank " .. tostring(rank),
            body = upg.body,
            accent = upg.accent
        })
        if picked then
            Upgrades.apply(State.run, upg)
            engine.scene.pop_overlay()
            return
        end
    end
end

return LevelUp