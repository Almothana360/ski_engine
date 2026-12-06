# Extending Ski Engine & Active Technical Debt

## 1. Checklist: Adding a New Engine Subsystem or Lua API

1. **C99 Header & Implementation (`src/<domain>/<name>.h/.c`):**
   * Accept `bool headless` in `Init`; guard all GPU/window calls.
   * Register the `.c` file in `SKI_SOURCES` inside `CMakeLists.txt`.
   * If the subsystem holds per-frame or scene state, wire it into `SkiEngineContext` (`src/script/lua_vm.h`), `src/main.c` (init, loop, reverse teardown), and `ResetGameSubsystemsForReload()` (`src/script/game_runner.c`).
2. **Lua Bindings (`src/script/lua_*.c`):**
   * Register functions via `SkiLuaRegisterModule()` and validate handles/args cleanly.
3. **LSP Types (`types/ski_api.lua`):**
   * Add `---@class`, `---@alias`, and function signatures matching exact Lua argument/return order.
4. **Headless Self-Test (`src/main.c`):**
   * Add a new Step in `RunHeadlessSelfTests()` verifying both C state and Lua bindings.
5. **Documentation Sync:**
   * Update the relevant `doc/agent/*.md` file, `doc/html/api/*.html`, and `doc/html/assets/search_index.js`.

## 2. Pattern: Retained Immediate 3D Overlays (`src/render/tactical.h/.c`)

When adding lightweight debug or gameplay overlays (ranges, waypoints, formation ghosts):
* Store flat POD commands in a fixed-capacity heap array (`SKI_MAX_TACTICAL_CMDS = 2048`) cleared explicitly by Lua (`clear()`) and on `F6` reload.
* Sample `SkiTerrainGetHeight()` per vertex with a small configurable `y_offset` (`0.09f`) and render right after `SkiTerrainDraw()` using `rlgl` (`rlDisableDepthMask`, `rlDisableBackfaceCulling`, `rlSetTexture(0)`) before restoring GL state.
* Keep `Draw()` a strict no-op when `headless == true` while still allowing command queueing/counting for headless self-tests.

## 3. Active Follow-Up Backlog & Technical Debt

Tracked from the `rts-engine` merge into `master`:

1. **Native Keyboard/Gamepad UI Navigation Toggle (`engine.ui.set_nav_enabled(bool)`):**
   * Mouse-only PC games currently clear the default `"confirm"` action and call `engine.ui.set_focus(-1)` every frame so WASD/Space/Enter don't focus or click HUD buttons. Add `ui->nav_enabled` inside `SkiUIBeginFrame()` / `RegisterFocusable()` in `src/ui/ui.c`.
2. **Sync `windSway` + `time` in `shaders/shadow_depth.vs`:**
   * `toon.vs` and `outline.vs` apply vertex `windSway`, but `shadow_depth.vs` does not yet include it, causing swaying trees and banners to cast rigid shadows. Mirror the sway block in `shadow_depth.vs` and upload `time` + `windSway` to `shaders->shadowDepth`.
3. **Batch Material Shader Swaps in `SkiEntitiesDrawOutlinePass()` (`src/world/entity.c`):**
   * Animated outline draws currently swap `asset->model.materials[m].shader` to `shaders->outline` and restore `shaders->toon` on every entity. Since `s_draw_order` is already sorted by `model_raw`, swap only on `model_raw` transitions and restore once per model group.
4. **Terrain Style Uniform in `shaders/toon.fs`:**
   * `isGround == 1` globally renders macro-meadow grass + slope-rock exposure. Verify `games/ski_survivors_v2` visually and add a terrain style uniform if both simple two-tone grass and macro-meadow/rock need to coexist.
5. **Future Army Scaling (500-2,000+ Animated Units):**
   * Current GPU skinning + pose-sorted batching handles ~228 animated soldiers at ~100 FPS. For larger armies, add **camera frustum culling** in `entity.c` and **GPU instanced rendering / Vertex Animation Textures (VAT)**.
6. **Eliminate File-Scope `s_draw_order` Static Buffer (`src/world/entity.c`):**
   * Move `static SkiDrawSortItem s_draw_order[SKI_MAX_ENTITIES]` onto `SkiEntityPool` or a per-frame scratch arena before introducing multi-threaded render queues or multiple simultaneous pools.