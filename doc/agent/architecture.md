# Engine Architecture & Frame Lifecycle

This document describes how `src/main.c` boots the engine, wires subsystems via `SkiEngineContext`, executes each frame, and tears down resources safely.

## 1. Execution Modes

`main()` branches into four modes based on `--headless` and `paths.has_game`:

| Command | `cfg.headless` | `paths.has_game` | Execution Path |
|---|---|---|---|
| `ski.exe --headless` | `true` | `false` | `RunHeadlessSelfTests()` — runs automated C + Lua regression checks (Steps 7–26) and exits `0` (pass) or `1` (fail). |
| `ski.exe --headless <game_dir>` | `true` | `true` | `RunHeadlessGame()` — boots `<game_dir>/main.lua` with zero GPU/audio, ticks up to `600` fixed frames (or exits early on `engine.scene.quit()`), exits `0` or `1` on Lua error. |
| `ski.exe <game_dir>` *(or zero-arg shipping folder)* | `false` | `true` | Windowed live game loop with `SetExitKey(KEY_NULL)` so `Escape` is available for pause overlays. |
| `ski.exe` *(no sibling game)* | `false` | `false` | Windowed `NoGame` showcase (`src/scenes/no_game.c`) demonstrating toon lighting, particles, and engine status. |

---

## 2. Boot Sequence

1. **Defaults & CLI:** `SkiConfigSetDefaults(&cfg)` -> `SkiConfigParseCLI(&cfg, argc, argv)`. If `--help` is passed, `SkiConfigParseCLI` prints usage and returns `false` (clean exit `0`).
2. **Path Discovery:** `SkiPathsInit(&paths, cfg.game_dir_arg)` resolves `engine_root` (`GetApplicationDirectory()`), `game_root` (CLI arg, `.lua` file arg, or zero-arg shipping fallback), and `save_root`.
3. **Pre-Window Config:** `SkiConfigLoadConfLua(&cfg, &paths, ...)` executes `<game_root>/conf.lua` inside an isolated temporary Lua state before `InitWindow()`. Explicit CLI flags (`cli_set_*`) always override `conf.lua`.
4. **Entry Re-Validation:** `SkiPathsApplyEntryScript(&paths, cfg.entry_script)` re-checks that the configured entry script exists inside `game_root`.
5. **Window & GPU Init (windowed only):**
    * `SetConfigFlags(SkiConfigBuildWindowFlags(&cfg))` -> `InitWindow(...)` -> `SetTargetFPS(...)`.
    * Capture raylib's built-in `defaultShader` via a temporary `LoadMaterialDefault()` / `UnloadMaterial()` so models can safely detach shared shaders before unloading.
    * Load the 4 core shaders via `SkiShadersReload(&shaders, &paths, defaultShader)`.
6. **Subsystem Initialization:**
    * Core: `SkiInputInit`, `SkiCameraInit`, `SkiAudioInit`, `SkiStorageInit`, `SkiDebugInit`, `SkiUIInit`.
    * Render: `SkiAssetsInit`, `SkiTerrainInit`, `SkiEnvInit`, `SkiParticlesInit`, `SkiShadersLoadShadowmap`.
    * World & Physics: `SkiEntitiesInit`, `SkiPhysicsCreate`, wire `SkiEntitiesSetDestroyCallback(&entities, SkiPhysicsOnEntityDestroyed, physics)`.
    * Scene Manager: `SkiSceneInit` wired with `SkiSceneCleanupTargets` (`entities`, `assets`, `terrain`, `particles`, `SkiPhysicsClearScene`).
7. **Lua VM & Game Runner:**
    * Populate `SkiEngineContext` with pointers to all subsystems.
    * `SkiLuaInit(engineCtx)` creates the sandboxed Lua 5.4 state and stores `&vm` in the Lua registry.
    * `SkiGameRunnerInit(headless)` -> if `paths.has_game`, call `SkiGameRunnerBoot(&runner, &luaVM)` which binds all `engine.*` modules, attaches scene hooks, executes `entry_script`, and immediately calls `SkiSceneProcessPending(&scenes)` so initial `on_enter` errors surface at boot.

---

## 3. `SkiEngineContext` Ownership Model

Defined in `src/script/lua_vm.h`, `SkiEngineContext` is a non-owning pointer bag:

```c
typedef struct SkiEngineContext {
    bool headless;
    const SkiPaths *paths;
    SkiConfig *config;
    SkiInput *input;
    SkiStorage *storage;
    SkiAudio *audio;
    SkiShaderBundle *shaders;
    SkiEnv *env;
    SkiParticleSystem *particles;
    SkiAssetCache *assets;
    SkiTerrain *terrain;
    SkiCameraCtrl *camera;
    SkiUI *ui;
    SkiEntityPool *entities;
    SkiSceneManager *scenes;
    SkiPhysicsWorld *physics;
    SkiDebugUI *debug_ui;
} SkiEngineContext;
```

* `main()` / `RunHeadlessGame()` owns every struct on the stack (and `SkiPhysicsWorld *` on the heap).
* Lua C bindings retrieve the context via `SkiLuaGetContext(L)`—never via file-scope global variables.
* On `F6` hot-reload (`SkiGameRunnerReload`), `SkiEngineContext` pointers remain valid while each subsystem's scene-scoped state is reset and `SkiLuaReset(vm)` creates a fresh `lua_State`.

---

## 4. Per-Frame Execution Order (Windowed Game Mode)

The order in `src/main.c` is intentional—changing it breaks physics event delivery, raycasting, or pause overlays:

1. **Delta Clamp & Time Tick:** Clamp raw frame `dt` to `0.1f`. Call `gameDt = SkiLuaTimeTick(&luaVM, dt, fixedDt)` (applies `engine.time.set_scale()`).
2. **Input & Dev Controls:**
    * `SkiInputUpdate(&input, dt)` (always unscaled so menus and hotkeys stay responsive at `time_scale = 0`).
    * `#ifndef SKI_SHIPPING_BUILD`: `SkiDebugUpdate(&debugUI, dt)` (`F3`/`F4`), `KEY_F5` shader hot-reload (rebinds `env`, `particles`, `noGame`, `assets`, `terrain`).
    * `KEY_F1` flags screenshot capture (saved at end of frame).
    * `SkiGameRunnerUpdate(&runner, &luaVM, dt)` polls `F6`/`F7` and `.lua` file timestamps; resets `fixedAccum = 0.0f` if a reload fired.
3. **Simulation Phase** *(skipped when `SkiLuaHasError(&luaVM)` is true so the error overlay stays frozen)*:
    * `SkiSceneProcessPending(&scenes)` executes queued scene loads, reloads, and overlay pushes/pops.
    * **If `!SkiSceneIsWorldPaused(&scenes)`:**
        * Accumulate `fixedAccum += gameDt`; while `fixedAccum >= fixedDt` (default `1/60s`):
            1. `SkiSceneFixedUpdate(&scenes, fixedDt)` — Lua sets velocities/forces.
            2. `SkiPhysicsStep(physics, &entities, fixedDt)` — Jolt pre-syncs transforms, steps simulation, buffers contact events, post-syncs transforms back to `SkiEntityPool`.
        * `SkiSceneUpdate(&scenes, gameDt)` — Lua reads `engine.physics.get_events()`, spawns/destroys entities, moves camera.
        * `SkiEntitiesUpdateAnimations(&entities, &assets, gameDt)`
        * `SkiEnvUpdate(&env, gameDt)`
        * `SkiCameraUpdate(&camera, gameDt, &entities, &input, &terrain)`
        * `SkiParticlesUpdate(&particles, gameDt, shadowFocus, camMoveSpeed)`
    * **Else (world paused by overlay or `set_paused(true)`):**
        * Fixed update, physics, animations, env, camera, and particles stay frozen.
        * `SkiSceneUpdate(&scenes, dt)` ticks **only** active overlay scenes with unscaled `dt`.
    * **End-of-tick flush:**
        * `SkiPhysicsClearEvents(physics)` — clears events after Lua had its chance to consume them.
        * `SkiEntitiesFlushDestroy(&entities)` — frees queued entities and fires `SkiPhysicsOnEntityDestroyed` to remove their Jolt bodies.
4. **Render Pass 1 — Shadow Depth Map (`shadowMap`):**
    * Build `lightCam = SkiEnvBuildLightCamera(&env, shadowFocus)` and texel-snapped ortho `lightProj = SkiEnvBuildSnappedLightProj(&env, lightView, cfg.shadow_resolution)`.
    * Render `SkiTerrainDrawShadowPass` + `SkiEntitiesDrawShadowPass` (or `SkiNoGameDrawShadowPass`).
    * Compute `lightVP = MatrixMultiply(lightView, lightProj)`.
5. **World Ray & Audio Sync:**
    * Fetch shaken `renderCam = SkiCameraGetRender(&camera, &particles)`.
    * `SkiInputUpdateWorldRay(&input, renderCam, &terrain, fallbackY)` (raycasts mouse against terrain or fallback ground plane).
    * `SkiAudioSetListener(&audio, renderCam)` and `SkiAudioUpdate(&audio, dt)` (pumps streaming music decks, crossfades, and 3D SFX loops).
6. **Render Pass 2 — Main 3D & 2D Draw (`BeginDrawing` / `EndDrawing`):**
    * `ClearBackground(SkiEnvGetClearColor(&env))` -> `SkiEnvPushUniforms(&env, &shaders, renderCam.position, lightVP)`.
    * **3D (`BeginMode3D`):**
        1. `SkiEnvDrawSkyDome(&env, renderCam.position)`
        2. `SkiShadersBindExtraTextures(shadowMap, env.toon_ramp)` (texture slots 10 & 11)
        3. `SkiTerrainDraw` -> `SkiEntitiesDrawToonPass` -> `SkiEntitiesDrawOutlinePass`
        4. `SkiParticlesDrawToon` -> `SkiParticlesDrawUnlit`
        5. `SkiDebugDraw3D(&debugUI, &dbgCtx)` (Jolt wireframes & mouse ray crosshair when `F4` enabled)
    * `SkiShadersUnbindExtraTextures()`
    * **2D Overlay:**
        1. `SkiParticlesDrawSpeedLines2D`
        2. `SkiNoGameDrawHUD` *(only when no game loaded)*
        3. If `!luaErr`: `SkiUIBeginFrame` -> `SkiSceneDrawUI` (base scene then overlays bottom-to-top) -> `SkiUIEndFrame`.
        4. If `luaErr`: `SkiGameRunnerDrawErrorOverlay(&runner, &luaVM)`.
        5. Simple FPS badge (if `cfg.show_fps && !debugUI.visible`), `SkiDebugDraw2D` (`F3` panel), `F1` screenshot capture, and bottom-left status toast.

---

## 5. Reverse-Order Teardown Contract

Windowed shutdown must follow this exact sequence to prevent dangling callbacks, use-after-free in Jolt, or GL double-frees:

```c
if (hasNoGame) SkiNoGameUnload(&noGame);
SkiParticlesUnload(&particles);
SkiEnvUnload(&env);
SkiShadersUnloadShadowmap(shadowMap);
SkiLuaSceneAttach(NULL, &scenes);           // 1. Detach Lua hooks before closing VM
SkiLuaShutdown(&luaVM);                     // 2. Close lua_State
SkiDebugShutdown(&debugUI);                 // 3. Free wireframe heap buffer
SkiSceneShutdown(&scenes);                  // 4. Exit scenes cleanly
SkiEntitiesSetDestroyCallback(&entities, NULL, NULL); // 5. Prevent callback into dead Jolt world
SkiEntitiesShutdown(&entities);             // 6. Free entity pool buffers
SkiPhysicsDestroy(physics);                 // 7. Destroy Jolt world & release global Jolt refcount
SkiTerrainUnload(&terrain);                 // 8. Unload terrain mesh + CPU height grid
SkiAssetsUnloadAll(&assets);                // 9. Restore default_shader & unload models/textures/fonts
SkiShadersUnload(&shaders);                 // 10. Unload the 4 shared GPU shaders
CloseWindow();                              // 11. Destroy OpenGL context
SkiAudioShutdown(&audio);                   // 12. Stop music/loops, unload sounds, CloseAudioDevice()
```

---

## 6. Shipping Build Mode (`SKI_SHIPPING_BUILD`)

When configured with `-DSKI_SHIPPING=ON` (`shipping` preset):
* `SkiGameRunnerInit` sets `auto_reload_enabled = false`.
* `SkiGameRunnerUpdate` returns early (disabling `F6`/`F7` and background `.lua` directory polling).
* `main.c` compiles out `SkiDebugUpdate` (`F3`/`F4`) and `KEY_F5` shader hot-reload.
* `F1` screenshots and the Lua error overlay remain available as safety nets.