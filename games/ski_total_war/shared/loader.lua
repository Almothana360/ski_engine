-- Staged Non-Freezing Loading Screen (100% Sprite UI; instant flush in --headless CI)
local tuning  = require("shared.tuning")
local ui_skin = require("shared.ui_skin")

local M = {}

local TIPS = {
    "HAMMER & ANVIL: Pin enemy infantry in front, then charge their rear with Knights for maximum morale shatter.",
    "BRACED SPEARS: Stationary Spearmen hard-counter frontal cavalry charges by reflecting kinetic impact damage.",
    "FORMATIONS: Hold RMB and drag across the terrain to set regiment width, depth, and facing direction.",
    "BIRD'S-EYE DEPLOYMENT: Press [V] for an overhead tactical view and [M] to draw fading battle plans.",
    "GENERAL AURA: Keep your Lord Commander within 18m of the battle line to steady morale and trigger Rally.",
    "SKIRMISH ARCHERS: Toggle [K] so Longbowmen automatically fall back behind your shield wall when charged.",
}

function M.new(opts)
    opts = opts or {}
    local tip_idx = (math.floor(engine.time.unscaled_elapsed() * 3.0) % #TIPS) + 1
    return {
        title        = opts.title or "PREPARING BATTLEFIELD",
        subtitle     = opts.subtitle or "Mustering regiments and surveying terrain...",
        steps        = {},
        idx          = 1,
        done         = false,
        painted_once = false,
        tip          = opts.tip or TIPS[tip_idx],
    }
end

function M:add(label, fn)
    self.steps[#self.steps + 1] = { label = label, fn = fn }
end

function M:step()
    if self.done then return true end
    if #self.steps == 0 then
        self.done = true
        return true
    end

    -- Headless CI runs all steps immediately so smoke tests finish in milliseconds
    if engine.headless then
        while self.idx <= #self.steps do
            self.steps[self.idx].fn()
            self.idx = self.idx + 1
        end
        self.done = true
        return true
    end

    -- Wait until Frame 1 paints the loading screen so the window never freezes on the prior menu
    if not self.painted_once then
        return false
    end

    local cur = self.steps[self.idx]
    if cur and cur.fn then
        cur.fn()
    end
    self.idx = self.idx + 1
    if self.idx > #self.steps then
        self.done = true
    end
    return self.done
end

function M:draw_ui()
    self.painted_once = true
    engine.ui.set_focus(-1)

    local vw, vh = engine.ui.virtual_size()
    engine.ui.dim_backdrop(0.88)

    local pw, ph = 660, 270
    local box = engine.ui.anchor_rect("center", 0, 0, pw, ph)
    engine.ui.panel(box)

    local icon = ui_skin.get_icon("hud_banner")
    if icon then
        engine.ui.image(icon, { x = box.x + 26, y = box.y + 22, w = 40, h = 40 }, tuning.colors.gold)
        engine.ui.image(icon, { x = box.x + pw - 66, y = box.y + 22, w = 40, h = 40 }, tuning.colors.gold)
    end

    engine.ui.label(self.title, vw * 0.5, box.y + 22, 26, tuning.colors.gold, "center", ui_skin.fonts.title)
    engine.ui.label(self.subtitle, vw * 0.5, box.y + 58, 14, tuning.colors.parchment, "center", ui_skin.fonts.body)

    local total = math.max(1, #self.steps)
    local ratio = math.max(0.05, math.min(1.0, (self.idx - 1) / total))
    local step_label = (self.steps[self.idx] and self.steps[self.idx].label) or "Finalizing..."

    engine.ui.progress_bar({ x = box.x + 38, y = box.y + 106, w = pw - 76, h = 28 }, ratio, {
        fill_color = tuning.colors.gold,
        text       = string.format("%s  (%d%%)", step_label, math.floor(ratio * 100 + 0.5)),
        font       = ui_skin.fonts.header,
    })

    local tip_box = { x = box.x + 32, y = box.y + 156, w = pw - 64, h = 84 }
    engine.ui.panel(tip_box, { tint = { 195, 184, 160, 225 } })
    engine.ui.label("TACTICAL DOCTRINE", vw * 0.5, tip_box.y + 10, 12, tuning.colors.gold, "center", ui_skin.fonts.header)
    engine.ui.label(self.tip, vw * 0.5, tip_box.y + 36, 13, tuning.colors.parchment, "center", ui_skin.fonts.body)
end

-- Attach metatable so loader:add / :step / :draw_ui work cleanly
M.__index = M
local orig_new = M.new
function M.new(opts)
    return setmetatable(orig_new(opts), M)
end

return M