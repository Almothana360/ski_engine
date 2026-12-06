# Engine Architecture & Lifecycle

This document defines subsystem ownership, `SkiEngineContext`, exact windowed and headless frame execution order, hot-reload cleanup rules, and the built-in headless CI test suite.

## 1. Subsystem Dependency Graph & `SkiEngineContext`

All subsystems are allocated in `src/main.c` and wired into Lua via `SkiEngineContext` (`src/script/lua_vm.h`):

```c
typedef struct SkiEngineContext {
    bool headless;
    const SkiPaths *paths;
    const SkiConfig *config;
    SkiInput *input;
    SkiStorage *storage;
    SkiAudio *audio;
    SkiShaderBundle *shaders;
    SkiEnv *env;
    SkiParticleSystem *particles;
    SkiAssetCache *assets;
    SkiTerrain *terrain;
    SkiTacticalOverlay *tactical;
    SkiCameraCtrl *camera;
    SkiUI *ui;
    SkiEntityPool *entities;
    SkiSceneManager *scenes;
    SkiPhysicsWorld *physics;
    SkiDebugUI *debug_ui;
} SkiEngineContext;
```

### Cross-Subsystem Callbacks
* **Entity -> Physics auto-detach:** `SkiEntitiesSetDestroyCallback(&entities, SkiPhysicsOnEntityDestroyed, physics)` guarantees destroying an entity automatically removes its Jolt body on flush.
* **Scene -> Scoped Cleanup (`SkiSceneCleanupTargets`):** Switching base scenes clears non-persistent entities (`SkiEntitiesClearScene`), physics bodies/terrain (`SkiPhysicsClearScene`), particles (`SkiParticlesClear`), terrain (`SkiTerrainUnload`), and scene-scoped assets (`SkiAssetsUnloadScope(..., SKI_ASSET_SCOPE_SCENE)`). Note that `tactical` is retained-until-clear by Lua during a scene and cleared explicitly on `F6` full hot-reload (`game_runner.c`).

## 2. Initialization & Reverse-Order Teardown (`src/main.c`)

### Windowed Initialization Order
1. `SkiConfigSetDefaults` -> `SkiConfigParseCLI` -> `SkiPathsInit` -> `SkiConfigLoadConfLua` -> `SkiPathsApplyEntryScript`
2. `SetConfigFlags` -> `InitWindow` -> `SetTargetFPS` -> `SetExitKey(KEY_NULL)` (when `paths.has_game`)
3. Non-GPU core: `SkiInputInit`, `SkiCameraInit`, `SkiAudioInit`, `SkiStorageInit`
4. Capture `defaultShader` via `LoadMaterialDefault()` -> `SkiShadersReload`
5. World & render: `SkiAssetsInit`, `SkiTerrainInit`, `SkiTacticalInit`, `SkiEntitiesInit`, `SkiPhysicsCreate` (+ destroy callback), `SkiEnvInit`, `SkiParticlesInit` (+ audio bind), `SkiShadersLoadShadowmap`
6. Scene, debug & UI: `SkiSceneInit`, `SkiDebugInit`, `SkiUIInit`
7. Scripting: `SkiLuaInit(engineCtx)` -> `SkiGameRunnerInit` -> `SkiGameRunnerBoot` (or `SkiNoGameInit` when no game folder is provided)

### Reverse-Order Shutdown
1. `SkiNoGameUnload` *(if active)*
2. `SkiParticlesUnload` -> `SkiEnvUnload` -> `SkiShadersUnloadShadowmap`
3. `SkiLuaSceneAttach(NULL, &scenes)` -> `SkiLuaShutdown`
4. `SkiDebugShutdown` -> `SkiSceneShutdown`
5. `SkiEntitiesSetDestroyCallback(&entities, NULL, NULL)` -> `SkiEntitiesShutdown`
6. `SkiPhysicsDestroy` -> `SkiTacticalShutdown` -> `SkiTerrainUnload` -> `SkiAssetsUnloadAll`
7. `SkiShadersUnload` -> `SkiUIClearCursor` -> `CloseWindow` -> `SkiAudioShutdown`

## 3. Windowed Frame Loop Order (`src/main.c`)

Every frame executes in strict deterministic order:

1. **Frame Timing & Input:**
   * Clamp `dt = GetFrameTime()` to `<= 0.1f`.
   * `gameDt = SkiLuaTimeTick(&luaVM, dt, fixedDt)` (applies `engine.time.set_scale`).
   * `SkiInputUpdate(&input, dt)` (always unscaled).
2. **Dev Hotkeys & Hot-Reload *(compiled out under `SKI_SHIPPING_BUILD`)*:**
   * `SkiDebugUpdate(&debugUI, dt)` (`F3` telemetry, `F4` physics wireframes).
   * `F5`: `SkiShadersReload` -> rebinds `env`, `particles`, `noGame`, `assets`, `terrain`.
   * `F1`: queues PNG screenshot capture.
   * `SkiGameRunnerUpdate(&runner, &luaVM, dt)` (`F6` manual reload, `F7` toggle file-watcher auto-reload). On reload, resets `fixedAccum = 0.0f` and `entities.render_alpha = 1.0f`.
3. **Simulation & Scene Update (when `gameMode && !luaErr`):**
   * `SkiSceneProcessPending(&scenes)` â€” executes queued `load`, `reload`, `push_overlay`, `pop_overlay`, `clear_overlays`.
   * If `!SkiSceneIsWorldPaused(&scenes)`:
     * Fixed-step accumulator (`while (fixedAccum >= fixedDt)`):
       1. `SkiEntitiesSnapshotPrevTransforms(&entities)` (captures pre-step transforms for 144 Hz interpolation).
       2. `SkiSceneFixedUpdate(&scenes, fixedDt)` (flushes deferred destroys at end).
       3. `SkiPhysicsStep(physics, &entities, fixedDt)`.
       4. `fixedAccum -= fixedDt`.
     * `entities.render_alpha = Clamp(fixedAccum / fixedDt, 0.0f, 1.0f)`.
     * `SkiSceneUpdate(&scenes, gameDt)`.
     * `SkiEntitiesUpdateAnimations(&entities, &assets, gameDt)`.
     * `SkiEnvUpdate(&env, gameDt)`.
     * **RTS Pause-Safe Camera Step:** `float camDt = (camera.mode == SKI_CAM_RTS) ? dt : gameDt;` -> `SkiCameraUpdate(&camera, camDt, &entities, &input, &terrain)`. Using unscaled `dt` in RTS mode allows smooth tactical panning/zooming when `engine.time.set_scale(0)` freezes battle simulation.
     * `SkiParticlesUpdate(&particles, gameDt, SkiCameraGetShadowFocus(&camera), SkiCameraGetMoveSpeed(&camera))`.
   * Else (world paused by manual pause or pausing overlay):
     * `SkiSceneUpdate(&scenes, dt)` â€” base scene is skipped; topmost overlay ticks with unscaled `dt`.
   * `SkiPhysicsClearEvents(physics)` -> `SkiEntitiesFlushDestroy(&entities)`.
4. **Pass 1 â€” Texel-Snapped Shadow Depth Map (`shadowMap` FBO):**
   * Build `lightCam` around `SkiCameraGetShadowFocus(&camera)` and texel-snapped orthographic `lightProj`.
   * Draw `SkiTerrainDrawShadowPass` -> `SkiEntitiesDrawShadowPass`.
   * Compute `lightVP = MatrixMultiply(lightView, lightProj)`.
5. **Pass 2 â€” Main 3D Scene + Overlays + 2D UI:**
   * Compute `renderCam = SkiCameraGetRender(&camera, &particles)`.
   * Update cursor world ray (`SkiInputUpdateWorldRay`), 3D audio listener (`SkiAudioSetListener`), and streaming audio (`SkiAudioUpdate`).
   * Feed camera position to entity pool for outline distance culling: `SkiEntitiesSetViewPos(&entities, renderCam.position)`.
   * `SkiEnvPushUniforms(&env, &shaders, renderCam.position, lightVP)`.
   * Inside `BeginMode3D(renderCam)`:
     1. `SkiEnvDrawSkyDome(&env, renderCam.position)`
     2. `SkiShadersBindExtraTextures(shadowMap, env.toon_ramp)` (slots 10 & 11)
     3. `SkiTerrainDraw(&terrain, &shaders)`
     4. `SkiTacticalDraw(&tactical, &terrain)` *(3D terrain-hugging rings/dots/lines/arrows/arcs)*
     5. `SkiEntitiesDrawToonPass(&entities, &assets, &shaders)`
     6. `SkiEntitiesDrawOutlinePass(&entities, &assets, &shaders, &env)`
     7. `SkiParticlesDrawToon` -> `SkiParticlesDrawUnlit` -> `SkiDebugDraw3D`
   * `SkiShadersUnbindExtraTextures()`.
   * `SkiParticlesDrawSpeedLines2D(...)`.
   * If `!luaErr`: `SkiUIBeginFrame(&ui, &input, dt)` -> `SkiSceneDrawUI(&scenes)` -> `SkiUIEndFrame(&ui)` -> `SkiUIDrawCursor(&ui, &assets)`.
   * Draw Lua error overlay (if `luaErr`), FPS badge, `SkiDebugDraw2D`, screenshot capture, and status toast.

## 4. Full Hot-Reload Cleanup Matrix (`src/script/game_runner.c`)

When `F6` or file-change auto-reload triggers `ResetGameSubsystemsForReload()`, every subsystem is reset to a pristine boot state before recreating the Lua VM:

| Subsystem | Reset Action |
| :--- | :--- |
| `scenes` | `SkiSceneShutdown` and re-init preserving `SkiSceneCleanupTargets` |
| `entities` | `render_alpha = 1.0f`, `SkiEntitiesSetOutlineMaxDist(0.0f)`, `ClearAll`, `FlushDestroy` |
| `physics` | `SkiPhysicsClearScene` (bodies, terrain body, events) |
| `terrain` | `SkiTerrainUnload` |
| `tactical` | `SkiTacticalClear` |
| `particles` | `Clear`, disable speed lines, wind, and smoke emitter |
| `assets` | `SkiAssetsUnloadAll` |
| `audio` | `StopMusic(0)`, `StopAllLoops`, `UnloadScope(SKI_AUDIO_SCOPE_SCENE)` |
| `camera` | `SkiCameraReset` |
| `ui` | `SetDefaultFont(INVALID)`, `SkiUIClearSkin`, `SkiUIClearCursor`, `ResetFocus` |
| `env` | `SkiEnvApplyPreset(SKI_ENV_DAY)`, `SkiEnvClearPointLights` |
| `input` | `SetCursorLocked(false)`, `RegisterDefaultActions` |

## 5. Headless Execution & Built-In Self-Test Suite (`src/main.c`)

* `ski.exe --headless <game_dir>` runs `RunHeadlessGame()` up to 600 fixed ticks (or until `engine.scene.quit()`), exiting `0` on clean run and `1` on any Lua error. In headless mode, RTS camera ticks on `fixedDt`.
* `ski.exe --headless` (no game dir) executes `RunHeadlessSelfTests()`:

| Step | Subsystem Verified | Key Assertions |
| :--- | :--- | :--- |
| 7 | `assets` | Primitive deduplication + scoped unload invalidation |
| 8 | `terrain` | Procedural hills, raycast hit, barycentric height & normal match |
| 9 | `entity` | Deferred destroy, generational slot reuse, persistent flag survival |
| 10 | `scene` | Deferred load, overlay world pause/resume, scoped physics & entity cleanup |
| 11 | `input` | Default action registry + string token rebinding |
| 12 | `camera_ctrl` | Top-down follow snap + camera shake displacement |
| 13 | `audio` | Headless muted no-op + volume persistence |
| 14 | `storage` | `..` traversal rejection + `cJSON` save/load/delete roundtrip |
| 16 | `physics_jolt` | Terrain sync, dynamic landing, trigger enter, raycast, overlap sphere, auto-detach |
| 17 | `debug_ui` | Headless safe no-op with zero wireframe allocation |
| 18 | `ui` | Virtual 720p anchor layout + focusable widget counting |
| 19 | `lua_vm` | Sandbox stripping (`io`/`os`/`debug`/`load`), `require('../')` block, VM reset |
| 20 | `lua_scene` | `engine.scene.*` hooks, params pass-through, pausing overlay, reload |
| 21 | `lua_core` | `input`, `audio`, `storage` JSON roundtrip, `time.set_scale` |
| 22 | `lua_world` | `assets`, `entity`, `terrain`, `camera` Lua APIs |
| 23 | `lua_gameplay` | `physics`, `env`, `particles`, `ui` Lua APIs |
| 24 | `game_runner` | `SkiGameRunnerBindAll` table checks + clean no-game guard |
| 26 | `audio` + `physics` | Streaming music bus headless safety + 180 u/s LinearCast CCD vs thin wall |
| 27 | `entity` + `env` | `render_alpha` transform interpolation, `set_hit_flash`, `set_emissive`, `add_point_light` |
| 28 | `camera` + `entity` | `SKI_CAM_RTS` altitude-to-pitch curve, `jump_to`, bounds clamping, `wind_sway`, `play_anim` `start_frame` |
| 29 | `tactical` | `engine.tactical.*` ring/dot/line/arrow/arc/polyline queueing, height offset, headless no-op, `clear()` |
| 30 | `ui` | `set_skin` 9-slice margins, `unit_card`, `marquee`, `is_hovered`, `set_cursor`/`clear_cursor`, `clear_skin` |