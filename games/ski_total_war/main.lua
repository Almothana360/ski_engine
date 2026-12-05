-- Ski Total War - Entry Point & Full Scene Registration (T01 -> T08 + Loading Screen)
local ui_skin = require("shared.ui_skin")
local sfx     = require("shared.sfx")

local function bind_any(action, tokens)
    engine.input.clear_action(action)
    for _, tok in ipairs(tokens) do
        engine.input.bind(action, tok)
    end
end

local function setup_rts_bindings()
    -- Mouse-only PC RTS: disable engine's default gamepad/keyboard UI confirm & stick drift
    engine.input.clear_action("confirm")
    engine.input.clear_action("cancel")
    engine.input.set_deadzone(0.85)

    bind_any("lmb",   { "mouse_left" })
    bind_any("rmb",   { "mouse_right" })
    bind_any("mmb",   { "mouse_middle" })
    bind_any("shift", { "key_left_shift", "key_right_shift", "key_lshift", "key_rshift" })
    bind_any("ctrl",  { "key_left_control", "key_right_control", "key_left_ctrl", "key_right_ctrl", "key_lctrl", "key_rctrl" })
    bind_any("alt",   { "key_left_alt", "key_right_alt", "key_lalt", "key_ralt" })
    bind_any("space", { "key_space" })
    bind_any("esc",   { "key_escape", "key_esc" })
    bind_any("pause", { "key_p" })
    bind_any("toggle_run",      { "key_r" })
    bind_any("toggle_guard",    { "key_g" })
    bind_any("toggle_skirmish", { "key_k" })
    bind_any("toggle_fire",     { "key_f" })
    bind_any("halt",            { "key_h", "key_backspace" })
    bind_any("toggle_stats",    { "key_i" })
    bind_any("toggle_marker",   { "key_m" })
    bind_any("toggle_birdseye", { "key_v" })
    bind_any("cycle_style",     { "key_f2" })
    bind_any("select_all",      { "key_tab" })

    for i = 1, 6 do
        bind_any("group_" .. i, { "key_" .. i })
    end
end

setup_rts_bindings()
ui_skin.load_persistent()
sfx.load_persistent()

engine.scene.register("hub",                 "scenes/hub.lua")
engine.scene.register("loading",             "scenes/loading.lua")
engine.scene.register("t01_battlefield_cam", "scenes/tests/t01_battlefield_cam.lua")
engine.scene.register("t02_mouse_selection", "scenes/tests/t02_mouse_selection.lua")
engine.scene.register("t03_formations_drag", "scenes/tests/t03_formations_drag.lua")
engine.scene.register("t04_hud_unit_cards",  "scenes/tests/t04_hud_unit_cards.lua")
engine.scene.register("t05_melee_cavalry",   "scenes/tests/t05_melee_cavalry.lua")
engine.scene.register("t06_archers_volleys", "scenes/tests/t06_archers_volleys.lua")
engine.scene.register("t07_morale_audio_ai", "scenes/tests/t07_morale_audio_ai.lua")
engine.scene.register("t08_campaign_map",    "scenes/tests/t08_campaign_map.lua")

-- Headless CI smoke harness: verifies every single rung t01 -> t08 end-to-end
if engine.headless then
    local order = {
        { name = "t01_battlefield_cam", frames = 4 },
        { name = "t02_mouse_selection", frames = 4 },
        { name = "t03_formations_drag", frames = 6 },
        { name = "t04_hud_unit_cards",  frames = 5 },
        { name = "t05_melee_cavalry",   frames = 12 },
        { name = "t06_archers_volleys", frames = 16 },
        { name = "t07_morale_audio_ai", frames = 20 },
        { name = "t08_campaign_map",    frames = 8 },
    }
    local idx = 1
    local fcnt = 0
    engine.scene.register("_headless_smoke", {
        on_enter = function()
            engine.log("[SkiTotalWar] Headless smoke test starting (t01 -> t08)...")
            engine.scene.load(order[1].name, { headless_smoke = true })
        end,
    })
    _G.SKI_RTS_HEADLESS_SMOKE = {
        advance = function(current_name)
            local cur = order[idx]
            if not cur or current_name ~= cur.name then return end
            fcnt = fcnt + 1
            if fcnt >= cur.frames then
                idx = idx + 1
                fcnt = 0
                if idx <= #order then
                    engine.scene.load(order[idx].name, { headless_smoke = true })
                else
                    engine.log("[SkiTotalWar] Headless smoke test PASSED (all 8 scenes t01 -> t08 verified).")
                    engine.scene.quit()
                end
            end
        end,
    }
    engine.scene.load("_headless_smoke")
else
    engine.scene.load("hub")
end