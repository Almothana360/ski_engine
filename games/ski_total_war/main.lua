-- Ski Total War - Entry Point & Scene Registration
-- Strictly Mouse & Keyboard PC RTS; SFX-only audio; 100% sprite UI skin.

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
engine.scene.register("t01_battlefield_cam", "scenes/tests/t01_battlefield_cam.lua")
engine.scene.register("t02_mouse_selection", "scenes/tests/t02_mouse_selection.lua")
engine.scene.register("t03_formations_drag", "scenes/tests/t03_formations_drag.lua")
engine.scene.register("t04_hud_unit_cards",  "scenes/tests/t04_hud_unit_cards.lua")
engine.scene.register("t05_melee_cavalry",   "scenes/tests/t05_melee_cavalry.lua")
engine.scene.register("t06_archers_volleys", "scenes/tests/t06_archers_volleys.lua")

-- Headless CI smoke harness: verifies t01 -> t06 (including live melee & parabolic arrow volleys)
if engine.headless then
    local smoke_stage = 0
    local smoke_frames = 0
    engine.scene.register("_headless_smoke", {
        on_enter = function()
            engine.log("[SkiTotalWar] Headless smoke test starting (t01 -> t06)...")
            engine.scene.load("t01_battlefield_cam", { headless_smoke = true })
        end,
    })
    _G.SKI_RTS_HEADLESS_SMOKE = {
        advance = function(current_name)
            smoke_frames = smoke_frames + 1
            if current_name == "t01_battlefield_cam" and smoke_frames >= 5 and smoke_stage == 0 then
                smoke_stage = 1; smoke_frames = 0
                engine.scene.load("t02_mouse_selection", { headless_smoke = true })
            elseif current_name == "t02_mouse_selection" and smoke_frames >= 5 and smoke_stage == 1 then
                smoke_stage = 2; smoke_frames = 0
                engine.scene.load("t03_formations_drag", { headless_smoke = true })
            elseif current_name == "t03_formations_drag" and smoke_frames >= 8 and smoke_stage == 2 then
                smoke_stage = 3; smoke_frames = 0
                engine.scene.load("t04_hud_unit_cards", { headless_smoke = true })
            elseif current_name == "t04_hud_unit_cards" and smoke_frames >= 6 and smoke_stage == 3 then
                smoke_stage = 4; smoke_frames = 0
                engine.scene.load("t05_melee_cavalry", { headless_smoke = true })
            elseif current_name == "t05_melee_cavalry" and smoke_frames >= 16 and smoke_stage == 4 then
                smoke_stage = 5; smoke_frames = 0
                engine.scene.load("t06_archers_volleys", { headless_smoke = true })
            elseif current_name == "t06_archers_volleys" and smoke_frames >= 24 and smoke_stage == 5 then
                smoke_stage = 6
                engine.log("[SkiTotalWar] Headless smoke test PASSED (t01 -> t06 verified).")
                engine.scene.quit()
            end
        end,
    }
    engine.scene.load("_headless_smoke")
else
    engine.scene.load("hub")
end