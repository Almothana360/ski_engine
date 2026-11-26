#include "raylib.h"
#include "raymath.h"
#include "rlgl.h"
#include "core/paths.h"
#include "core/config.h"
#include "render/shaders.h"
#include "render/env.h"
#include "render/particles.h"
#include "render/assets.h"
#include "render/terrain.h"
#include "scenes/no_game.h"
#include "world/entity.h"
#include "world/scene.h"
#include "render/camera_ctrl.h"
#include <stdio.h>
#include <stdlib.h>
#include "core/input.h"
#include <math.h>
#include <string.h>
#include <audio/audio.h>
#include "core/storage.h"
#include "physics/physics.h"
#include "core/debug_ui.h"
#include "ui/ui.h"
#include "script/lua_vm.h"

static int RunHeadlessSelfTests(SkiConfig *cfg, const SkiPaths *paths) {
    setvbuf(stdout, NULL, _IONBF, 0);
    bool all_ok = true;

    printf("[Ski] Headless mode: %s\n", paths->status_reason);
    if (!paths->has_game) {
        printf("[Ski] Pass a valid game folder containing %s to run headless.\n", paths->entry_script);
    }

    // -------------------------------------------------------------------------
    // Step 7: Asset Cache (deduplication + scoped unload)
    // -------------------------------------------------------------------------
    SkiAssetCache assets = SkiAssetsInit(paths, NULL, (Shader){ 0 }, true);
    SkiAssetId p1 = SkiAssetsLoadPrimitive(&assets,
        (SkiPrimitiveDesc){ .shape = SKI_PRIM_SPHERE, .a = 1.0f, .seg_a = 16, .seg_b = 16 },
        (SkiModelLoadOpts){ .scope = SKI_ASSET_SCOPE_SCENE, .build_outline = true });
    SkiAssetId p2 = SkiAssetsLoadPrimitive(&assets,
        (SkiPrimitiveDesc){ .shape = SKI_PRIM_SPHERE, .a = 1.0f, .seg_a = 16, .seg_b = 16 },
        (SkiModelLoadOpts){ .scope = SKI_ASSET_SCOPE_SCENE, .build_outline = true });
    SkiAssetsUnloadScope(&assets, SKI_ASSET_SCOPE_SCENE);

    bool step7_ok = SKI_HANDLE_EQ(p1, p2) && !SkiAssetsIsValid(&assets, p1);
    all_ok &= step7_ok;
    printf("[Ski] Step 7  headless asset check:   dedup=%s, scoped_unload=%s\n",
           SKI_HANDLE_EQ(p1, p2) ? "OK" : "FAIL",
           !SkiAssetsIsValid(&assets, p1) ? "OK" : "FAIL");

    // -------------------------------------------------------------------------
    // Step 8: Terrain (procedural hills + raycast + barycentric height match)
    // -------------------------------------------------------------------------
    SkiTerrain terrain = SkiTerrainInit(paths, NULL, (Shader){ 0 }, true);
    SkiTerrainCreateProceduralHills(&terrain, 64, 120.0f, 8.0f, 120.0f, 0.0f, GREEN);
    Ray testRay = { .position = { 18.0f, 30.0f, 12.0f }, .direction = { 0.0f, -1.0f, 0.0f } };
    Vector3 hit = { 0 }, nrm = { 0 };
    bool hitOk = SkiTerrainRaycast(&terrain, testRay, 60.0f, &hit, &nrm);
    float hSample = SkiTerrainGetHeight(&terrain, 18.0f, 12.0f);

    bool step8_ok = hitOk && (fabsf(hit.y - hSample) < 0.02f) && (nrm.y > 0.5f);
    all_ok &= step8_ok;
    printf("[Ski] Step 8  headless terrain check: hit=%s, y=%.3f (sample=%.3f), ny=%.3f\n",
           hitOk ? "OK" : "FAIL", hit.y, hSample, nrm.y);

    // -------------------------------------------------------------------------
    // Step 9: Entity Pool (deferred destroy + generational reuse + persistent)
    // -------------------------------------------------------------------------
    SkiEntityPool entities = SkiEntitiesInit(true);
    SkiEntitySpawnDesc d1 = SkiEntityDefaultSpawnDesc(SKI_INVALID_ASSET);
    d1.position = (Vector3){ 2.0f, 1.0f, -3.0f };
    SkiEntityId e1 = SkiEntitiesSpawn(&entities, d1);

    SkiEntitySpawnDesc d2 = SkiEntityDefaultSpawnDesc(SKI_INVALID_ASSET);
    d2.flags |= SKI_ENTITY_PERSISTENT;
    SkiEntityId e2 = SkiEntitiesSpawn(&entities, d2);

    SkiEntitiesDestroy(&entities, e1);
    bool invalidAfterQueue = !SkiEntitiesIsValid(&entities, e1);
    SkiEntitiesFlushDestroy(&entities);
    SkiEntityId e3 = SkiEntitiesSpawn(&entities, d1); // Reuses slot 0 with generation 2

    SkiEntitiesClearScene(&entities); // Clears e3, keeps persistent e2
    bool genOk     = (SkiHandleIndex(e1.raw) == SkiHandleIndex(e3.raw) && SkiHandleGen(e3.raw) == 2);
    bool persistOk = SkiEntitiesIsValid(&entities, e2) && !SkiEntitiesIsValid(&entities, e3);
    bool step9_ok  = invalidAfterQueue && genOk && persistOk && (entities.active_count == 1);
    all_ok &= step9_ok;
    printf("[Ski] Step 9  headless entity check:  deferred=%s, gen_bump=%s, persist=%s (active=%d)\n",
           invalidAfterQueue ? "OK" : "FAIL",
           genOk ? "OK" : "FAIL",
           persistOk ? "OK" : "FAIL",
           entities.active_count);

    // -------------------------------------------------------------------------
    // Step 11: Input System (default actions + string token bindings)
    // -------------------------------------------------------------------------
    SkiInput input = SkiInputInit(true);
    bool bindOk = SkiInputBindByName(&input, "level_up_reroll", "pad_y")
               && SkiInputBindByName(&input, "level_up_reroll", "key_r");
    SkiInputUpdate(&input, 1.0f / 60.0f);

    bool step11_ok = bindOk && (input.action_count >= 9);
    all_ok &= step11_ok;
    printf("[Ski] Step 11 headless input check:   actions=%d, custom_bind=%s, device=%s\n",
           input.action_count, bindOk ? "OK" : "FAIL", SkiInputGetActiveDeviceName(&input));

    // -------------------------------------------------------------------------
    // Step 12: Camera Controller (top-down entity follow + shake offset)
    // -------------------------------------------------------------------------
    SkiCameraCtrl camCtrl = SkiCameraInit(true);
    SkiEntityId followTarget = SkiEntitiesSpawn(&entities, (SkiEntitySpawnDesc){
        .model_id = SKI_INVALID_ASSET,
        .position = { 10.0f, 0.0f, -6.0f }
    });
    SkiCameraFollowEntity(&camCtrl, followTarget, true);
    SkiCameraAddShake(&camCtrl, 0.75f);
    SkiCameraUpdate(&camCtrl, 1.0f / 60.0f, &entities, &input, &terrain);
    Camera3D baseC   = SkiCameraGetBase(&camCtrl);
    Camera3D shakenC = SkiCameraGetRender(&camCtrl, NULL);

    bool followOk  = (fabsf(baseC.target.x - 10.0f) < 0.01f && fabsf(baseC.target.z + 6.0f) < 0.01f);
    bool shakeOk   = (Vector3Distance(baseC.position, shakenC.position) > 0.001f);
    bool step12_ok = followOk && shakeOk;
    all_ok &= step12_ok;
    printf("[Ski] Step 12 headless camera check:  mode=%s, follow=%s, shake=%s (pos=%.1f,%.1f,%.1f)\n",
           SkiCameraGetModeName(camCtrl.mode),
           followOk ? "OK" : "FAIL",
           shakeOk ? "OK" : "FAIL",
           baseC.position.x, baseC.position.y, baseC.position.z);

    SkiCameraClearFollow(&camCtrl);
    SkiEntitiesDestroy(&entities, followTarget);
    SkiEntitiesFlushDestroy(&entities);

    // -------------------------------------------------------------------------
    // Step 13: Audio Manager (headless muted no-op + volume state)
    // -------------------------------------------------------------------------
    SkiAudio audio = SkiAudioInit(paths, true);
    SkiAudioSetMasterVolume(&audio, 0.8f);
    SkiAudioSetSfxVolume(&audio, 0.75f);
    SkiAudioUpdate(&audio, 1.0f / 60.0f);

    bool step13_ok = !audio.device_ready
                  && (fabsf(audio.master_volume - 0.8f) < 0.001f)
                  && (fabsf(audio.sfx_volume - 0.75f) < 0.001f);
    all_ok &= step13_ok;
    printf("[Ski] Step 13 headless audio check:   device_ready=%s, master=%.2f, sfx=%.2f\n",
           audio.device_ready ? "YES" : "NO(expected)", audio.master_volume, audio.sfx_volume);

    // -------------------------------------------------------------------------
    // Step 14: Sandboxed Storage & cJSON (traversal block + JSON roundtrip)
    // -------------------------------------------------------------------------
    SkiStorage storage = SkiStorageInit(paths);
    bool blockedTraversal = !SkiStorageSaveText(&storage, "../escape.txt", "nope");

    cJSON *saveDoc = cJSON_CreateObject();
    cJSON_AddNumberToObject(saveDoc, "best_level", 14);
    cJSON_AddNumberToObject(saveDoc, "sfx_volume", 0.85);
    cJSON_AddStringToObject(saveDoc, "last_weapon", "orbital_blades");

    bool savedOk = SkiStorageSaveJSON(&storage, "_selftest/profile.json", saveDoc, true);
    cJSON_Delete(saveDoc);

    cJSON *loadedDoc = SkiStorageLoadJSON(&storage, "_selftest/profile.json");
    bool loadedOk = false;
    if (loadedDoc) {
        const cJSON *lvl = cJSON_GetObjectItemCaseSensitive(loadedDoc, "best_level");
        const cJSON *wpn = cJSON_GetObjectItemCaseSensitive(loadedDoc, "last_weapon");
        loadedOk = cJSON_IsNumber(lvl) && (lvl->valueint == 14) &&
                   cJSON_IsString(wpn) && (strcmp(wpn->valuestring, "orbital_blades") == 0);
        cJSON_Delete(loadedDoc);
    }
    bool deletedOk = SkiStorageDelete(&storage, "_selftest/profile.json");

    bool step14_ok = blockedTraversal && savedOk && loadedOk && deletedOk;
    all_ok &= step14_ok;
    printf("[Ski] Step 14 headless storage check: sandbox=%s, json_roundtrip=%s, delete=%s\n",
           blockedTraversal ? "OK" : "FAIL",
           (savedOk && loadedOk) ? "OK" : "FAIL",
           deletedOk ? "OK" : "FAIL");

    // -------------------------------------------------------------------------
    // Step 16: Jolt Physics (terrain sync + gravity + trigger + ray + overlap + auto-detach)
    // -------------------------------------------------------------------------
    SkiPhysicsWorld *physics = SkiPhysicsCreate(SkiPhysicsDefaultConfig());
    SkiEntitiesSetDestroyCallback(&entities, SkiPhysicsOnEntityDestroyed, physics);

    SkiTerrainCreateFlat(&terrain, 120.0f, 120.0f, 0.0f, GREEN);
    bool terrainSyncOk = SkiPhysicsSyncTerrain(physics, &terrain);

    SkiEntityId boxEnt = SkiEntitiesSpawn(&entities, (SkiEntitySpawnDesc){
        .model_id = SKI_INVALID_ASSET,
        .position = { 0.0f, 3.0f, 0.0f }
    });
    SkiBodyDesc boxDesc = SkiBodyDefaultDesc(SKI_SHAPE_BOX, SKI_BODY_DYNAMIC);
    boxDesc.layer = SKI_LAYER_ENEMY;
    boxDesc.half_extents = (Vector3){ 0.5f, 0.5f, 0.5f };
    SkiBodyId boxBody = SkiPhysicsAttachBody(physics, &entities, &assets, boxEnt, boxDesc);

    SkiEntityId trigEnt = SkiEntitiesSpawn(&entities, (SkiEntitySpawnDesc){
        .model_id = SKI_INVALID_ASSET,
        .position = { 0.0f, 0.5f, 0.0f }
    });
    SkiBodyDesc trigDesc = SkiBodyDefaultDesc(SKI_SHAPE_SPHERE, SKI_BODY_TRIGGER);
    trigDesc.layer  = SKI_LAYER_TRIGGER;
    trigDesc.radius = 1.2f;
    SkiPhysicsAttachBody(physics, &entities, &assets, trigEnt, trigDesc);

    bool triggerFired = false;
    for (int tick = 0; tick < 60; tick++) {
        SkiPhysicsStep(physics, &entities, 1.0f / 60.0f);
        int evCount = 0;
        const SkiPhysicsEvent *evs = SkiPhysicsGetEvents(physics, &evCount);
        for (int e = 0; e < evCount; e++) {
            if (evs[e].type == SKI_PHYS_EVENT_TRIGGER_ENTER) {
                triggerFired = true;
            }
        }
        SkiPhysicsClearEvents(physics);
    }

    const SkiEntity *landed = SkiEntitiesGetConst(&entities, boxEnt);
    bool landedOk = (landed != NULL && landed->position.y > 0.35f && landed->position.y < 0.70f);

    SkiRaycastHit rHit = { 0 };
    bool rayOk = SkiPhysicsRaycast(physics,
                                   (Vector3){ 0.0f, 5.0f, 0.0f },
                                   (Vector3){ 0.0f, -1.0f, 0.0f },
                                   10.0f,
                                   SKI_LAYER_BIT(SKI_LAYER_ENEMY),
                                   SKI_INVALID_ENTITY,
                                   &rHit)
              && SKI_HANDLE_EQ(rHit.entity_id, boxEnt);

    SkiEntityId overlapIds[8] = { 0 };
    int overlapCount = SkiPhysicsOverlapSphere(physics,
                                               (Vector3){ 0.0f, 0.5f, 0.0f },
                                               2.0f,
                                               SKI_LAYER_BIT(SKI_LAYER_ENEMY),
                                               SKI_INVALID_ENTITY,
                                               overlapIds, 8);

    SkiEntitiesDestroy(&entities, boxEnt);
    SkiEntitiesFlushDestroy(&entities);
    bool autoDetachOk = !SkiPhysicsIsBodyValid(physics, boxBody);

    bool step16_ok = terrainSyncOk && landedOk && triggerFired && rayOk && (overlapCount == 1) && autoDetachOk;
    all_ok &= step16_ok;
    printf("[Ski] Step 16 headless Jolt check:    terrain=%s, land=%.2f(%s), trigger=%s, ray=%s, overlap=%d, auto_detach=%s\n",
           terrainSyncOk ? "OK" : "FAIL",
           landed ? landed->position.y : -1.0f,
           landedOk ? "OK" : "FAIL",
           triggerFired ? "OK" : "FAIL",
           rayOk ? "OK" : "FAIL",
           overlapCount,
           autoDetachOk ? "OK" : "FAIL");

    // -------------------------------------------------------------------------
    // Step 10: Scene Manager (deferred switch + scoped physics/entity cleanup + overlay pause)
    // -------------------------------------------------------------------------
    SkiSceneManager scenes = SkiSceneInit((SkiSceneCleanupTargets){
        .entities      = &entities,
        .assets        = &assets,
        .terrain       = &terrain,
        .particles     = NULL,
        .clear_physics = SkiPhysicsClearScene,
        .physics_user  = physics
    });
    SkiSceneRegister(&scenes, "survivor", "scenes/survivor.lua");
    SkiSceneRegister(&scenes, "levelup",  "scenes/levelup.lua");

    SkiSceneRequestLoad(&scenes, "survivor");
    SkiSceneProcessPending(&scenes); // Cleans non-persistent trigEnt + Jolt bodies, keeps persistent e2

    SkiSceneRequestPushOverlay(&scenes, "levelup", true);
    SkiSceneProcessPending(&scenes);
    bool pausedByOverlay = SkiSceneIsWorldPaused(&scenes);

    SkiSceneRequestPopOverlay(&scenes);
    SkiSceneProcessPending(&scenes);
    bool resumedAfterPop = !SkiSceneIsWorldPaused(&scenes);

    SkiPhysicsStats postCleanStats = SkiPhysicsGetStats(physics);
    bool step10_ok = (strcmp(SkiSceneGetActiveName(&scenes), "survivor") == 0)
                  && pausedByOverlay && resumedAfterPop
                  && (entities.active_count == 1)
                  && (postCleanStats.total_bodies == 0);
    all_ok &= step10_ok;
    printf("[Ski] Step 10 headless scene check:   active=%s, pause_overlay=%s, resume=%s, kept_persist=%d, phys_cleared=%s\n",
           SkiSceneGetActiveName(&scenes),
           pausedByOverlay ? "OK" : "FAIL",
           resumedAfterPop ? "OK" : "FAIL",
           entities.active_count,
           (postCleanStats.total_bodies == 0) ? "OK" : "FAIL");

    // -------------------------------------------------------------------------
    // Step 17: Debug UI (headless safe no-op, zero wireframe buffer allocated)
    // -------------------------------------------------------------------------
    SkiDebugUI debugUI = SkiDebugInit(true);
    SkiDebugUpdate(&debugUI, 1.0f / 60.0f);
    bool step17_ok = (debugUI.headless && debugUI.body_buf == NULL);
    all_ok &= step17_ok;
    printf("[Ski] Step 17 headless debug check:   noop=%s\n", step17_ok ? "OK" : "FAIL");

    // -------------------------------------------------------------------------
    // Step 18: UI System (virtual layout + anchor math + focus counting)
    // -------------------------------------------------------------------------
    SkiUI ui = SkiUIInit(720.0f, true);
    SkiUIBeginFrame(&ui, &input, 1.0f / 60.0f);
    Rectangle centerBtn = SkiUIAnchorRect(&ui, SKI_ANCHOR_CENTER, 0.0f, 0.0f, 240.0f, 60.0f);
    SkiUIButton(&ui, &assets, SKI_INVALID_ASSET, centerBtn, "Start Run", true);
    SkiUIButton(&ui, &assets, SKI_INVALID_ASSET, centerBtn, "Options", true);
    SkiUIEndFrame(&ui);

    bool centerOk  = (fabsf(centerBtn.x - 520.0f) < 0.01f && fabsf(centerBtn.y - 330.0f) < 0.01f);
    bool step18_ok = centerOk && (ui.prev_focusable_count == 2) && (SkiUIGetFocus(&ui) == 0);
    all_ok &= step18_ok;
    printf("[Ski] Step 18 headless UI check:      vres=%.0fx%.0f, anchor_center=%s, focusables=%d, focus=%d\n",
           SkiUIGetVirtualWidth(&ui), SkiUIGetVirtualHeight(&ui),
           centerOk ? "OK" : "FAIL", ui.prev_focusable_count, SkiUIGetFocus(&ui));

    // -------------------------------------------------------------------------
    // Step 19: Lua 5.4 VM (sandbox + escape block + clean reset)
    // -------------------------------------------------------------------------
    SkiEngineContext headlessCtx = {
        .headless = true,
        .paths    = paths,
        .config   = cfg,
        .input    = &input,
        .storage  = &storage,
        .audio    = &audio,
        .assets   = &assets,
        .terrain  = &terrain,
        .camera   = &camCtrl,
        .ui       = &ui,
        .entities = &entities,
        .scenes   = &scenes,
        .physics  = physics,
        .debug_ui = &debugUI
    };

    SkiLuaVM luaVM = SkiLuaInit(headlessCtx);
    bool basicOk = SkiLuaDoString(&luaVM,
        "assert(engine.version == '0.1.0')\n"
        "assert(engine.headless == true)\n"
        "assert(io == nil and os == nil and debug == nil)\n"
        "assert(dofile == nil and loadfile == nil and load == nil)\n"
        "local x = math.floor(math.sqrt(144))\n"
        "assert(x == 12)\n",
        "step19_sandbox_test");

    bool blockedEscape = !SkiLuaDoString(&luaVM, "require('../escape')", "step19_escape_test")
                      && SkiLuaHasError(&luaVM);
    SkiLuaClearError(&luaVM);

    bool resetOk   = SkiLuaReset(&luaVM) && !SkiLuaHasError(&luaVM);
    bool step19_ok = luaVM.initialized && basicOk && blockedEscape && resetOk;
    all_ok &= step19_ok;
    printf("[Ski] Step 19 headless Lua 5.4 check: init=%s, sandbox=%s, escape_blocked=%s, reset=%s\n",
           luaVM.initialized ? "OK" : "FAIL",
           basicOk ? "OK" : "FAIL",
           blockedEscape ? "OK" : "FAIL",
           resetOk ? "OK" : "FAIL");

    // -------------------------------------------------------------------------
    // Clean Reverse-Order Teardown
    // -------------------------------------------------------------------------
    SkiLuaShutdown(&luaVM);
    SkiDebugShutdown(&debugUI);
    SkiSceneShutdown(&scenes);
    SkiEntitiesSetDestroyCallback(&entities, NULL, NULL);
    SkiEntitiesShutdown(&entities);
    SkiPhysicsDestroy(physics);
    SkiAudioShutdown(&audio);
    SkiTerrainUnload(&terrain);
    SkiAssetsUnloadAll(&assets);

    printf("[Ski] Headless self-test suite: %s\n", all_ok ? "ALL PASSED" : "FAILED");
    return all_ok ? 0 : 1;
}

int main(int argc, char **argv) {
    srand(42);

    SkiConfig cfg;
    SkiConfigSetDefaults(&cfg);
    if (!SkiConfigParseCLI(&cfg, argc, argv)) return 0;

    SkiPaths paths;
    SkiPathsInit(&paths, cfg.game_dir_arg);

    char conf_err[256] = { 0 };
    if (!SkiConfigLoadConfLua(&cfg, &paths, conf_err, sizeof(conf_err))) {
        printf("[Ski] %s\n", conf_err);
    }
    SkiPathsApplyEntryScript(&paths, cfg.entry_script);

    if (cfg.headless) {
        return RunHeadlessSelfTests(&cfg, &paths);
    }
    SetConfigFlags(SkiConfigBuildWindowFlags(&cfg));
    InitWindow(cfg.window_width, cfg.window_height, cfg.title);
    if (cfg.target_fps > 0) SetTargetFPS(cfg.target_fps);

    // Input Initilizing
    SkiInput input = SkiInputInit(false);

    SkiCameraCtrl camera = SkiCameraInit(false);

    SkiAudio audio = SkiAudioInit(&paths, false);
    SkiSoundId shutterSfx = SKI_INVALID_SOUND;
    char shutterProbe[SKI_PATH_MAX];
    if ((SkiPathsResolveGame(&paths, "assets/audio/shutter.wav", shutterProbe, sizeof(shutterProbe)) && FileExists(shutterProbe)) ||
        (SkiPathsResolveEngine(&paths, "assets/audio/shutter.wav", shutterProbe, sizeof(shutterProbe)) && FileExists(shutterProbe))) {
        shutterSfx = SkiAudioLoadSound(&audio, "assets/audio/shutter.wav", SKI_AUDIO_SCOPE_PERSISTENT);
        }

    SkiStorage storage = SkiStorageInit(&paths);

    // Grab raylib's built-in default shader safely for restore-before-unload cleanup
    Material tmpMat = LoadMaterialDefault();
    Shader defaultShader = tmpMat.shader;
    UnloadMaterial(tmpMat);

    SkiShaderBundle shaders = { 0 };
    if (!SkiShadersReload(&shaders, &paths, defaultShader)) {
        TraceLog(LOG_ERROR, "SKI: Failed to load core shaders from shaders/ directory");
        CloseWindow();
        return 1;
    }
    SkiAssetCache assets = SkiAssetsInit(&paths, &shaders, defaultShader, false);
    SkiTerrain terrain = SkiTerrainInit(&paths, &shaders, defaultShader, false);
    SkiEntityPool entities = SkiEntitiesInit(false);
    SkiPhysicsWorld *physics = SkiPhysicsCreate(SkiPhysicsDefaultConfig());
    SkiEntitiesSetDestroyCallback(&entities, SkiPhysicsOnEntityDestroyed, physics);
    SkiEnv env = SkiEnvInit(&shaders, defaultShader, false);
    SkiParticleSystem particles = SkiParticlesInit(&shaders, defaultShader, false);
    SkiParticleSfxBank defaultSfx = { 0 }; // Populated by games via engine.assets/engine.audio
    SkiParticlesBindAudio(&particles, &audio, defaultSfx);
    RenderTexture2D shadowMap = SkiShadersLoadShadowmap(cfg.shadow_resolution, cfg.shadow_resolution);
    SkiSceneManager scenes = SkiSceneInit((SkiSceneCleanupTargets){
    .entities  = &entities,
    .assets    = &assets,
    .terrain   = &terrain,
    .particles = &particles,
    .clear_physics = SkiPhysicsClearScene,
    .physics_user = physics
    });

    SkiDebugUI debugUI = SkiDebugInit(false);

    SkiUI ui = SkiUIInit(720.0f, false);
    SkiEngineContext engineCtx = {
        .headless  = false,
        .paths     = &paths,
        .config    = &cfg,
        .input     = &input,
        .storage   = &storage,
        .audio     = &audio,
        .shaders   = &shaders,
        .env       = &env,
        .particles = &particles,
        .assets    = &assets,
        .terrain   = &terrain,
        .camera    = &camera,
        .ui        = &ui,
        .entities  = &entities,
        .scenes    = &scenes,
        .physics   = physics,
        .debug_ui  = &debugUI
    };
    SkiLuaVM luaVM = SkiLuaInit(engineCtx);

    // Built-in fallback scene (Lua game runner attaches in Milestone 6)
    SkiNoGameScene noGame = SkiNoGameInit(&shaders, defaultShader, &env, &particles, false);

    int screenshotIndex = 1;
    char statusMsg[96] = { 0 };
    float statusTimer  = 0.0f;

    while (!WindowShouldClose()) {
        float dt = GetFrameTime();
        if (dt > 0.1f) dt = 0.1f;
        if (statusTimer > 0.0f) statusTimer -= dt;

        // Input catching
        SkiInputUpdate(&input, dt);

        SkiDebugUpdate(&debugUI, dt);

        // Global Engine Hotkeys
        if (IsKeyPressed(KEY_F5)) {
            if (SkiShadersReload(&shaders, &paths, defaultShader)) {
                SkiEnvBindShaders(&env, &shaders);
                SkiParticlesBindShaders(&particles, &shaders);
                SkiNoGameBindShaders(&noGame, &shaders);
                SkiAssetsBindShaders(&assets, &shaders); // runs after new shader IDs are created
                SkiTerrainBindShaders(&terrain, &shaders);
                snprintf(statusMsg, sizeof(statusMsg), "Shaders hot-reloaded!");
            } else {
                snprintf(statusMsg, sizeof(statusMsg), "Shader reload failed (kept previous)");
            }
            statusTimer = 2.5f;
        }
        bool captureScreenshot = IsKeyPressed(KEY_F1);

        SkiNoGameUpdate(&noGame, &env, &particles, dt);

        // ---------------------------------------------------------------------
        // PASS 1: Texel-snapped directional shadow depth pass
        // ---------------------------------------------------------------------
        Camera3D lightCam = SkiEnvBuildLightCamera(&env, SkiNoGameGetShadowFocus(&noGame));
        Matrix lightView = { 0 };
        Matrix lightProj = { 0 };

        BeginTextureMode(shadowMap);
            ClearBackground(WHITE);
            BeginMode3D(lightCam);
                lightView = rlGetMatrixModelview();
                lightProj = SkiEnvBuildSnappedLightProj(&env, lightView, cfg.shadow_resolution);
                rlSetMatrixProjection(lightProj);
                SkiNoGameDrawShadowPass(&noGame, &shaders);
            EndMode3D();
        EndTextureMode();

        Matrix lightVP = MatrixMultiply(lightView, lightProj);

        // ---------------------------------------------------------------------
        // PASS 2: Sky dome + toon scene + ink outlines + particles + HUD
        // ---------------------------------------------------------------------
        Camera3D renderCam = SkiNoGameGetRenderCamera(&noGame, &particles);
        SkiInputUpdateWorldRay(&input, renderCam, &terrain, 0.0f);
        SkiAudioSetListener(&audio, renderCam);
        SkiAudioUpdate(&audio, dt);

        // debug view
        SkiDebugContext dbgCtx = {
            .input      = &input,
            .camera     = &camera,
            .env        = &env,
            .assets     = &assets,
            .entities   = &entities,
            .particles  = &particles,
            .audio      = &audio,
            .scenes     = &scenes,
            .physics    = physics,
            .shadow_map = shadowMap
        };

        BeginDrawing();
            ClearBackground(SkiEnvGetClearColor(&env));
            SkiEnvPushUniforms(&env, &shaders, renderCam.position, lightVP);

            BeginMode3D(renderCam);
                SkiEnvDrawSkyDome(&env, renderCam.position);
                SkiShadersBindExtraTextures(shadowMap, env.toon_ramp);

                SkiNoGameDrawMainPass(&noGame, &shaders, &env);
                SkiParticlesDrawToon(&particles, &shaders);
                SkiParticlesDrawUnlit(&particles, &env);
                SkiDebugDraw3D(&debugUI, &dbgCtx);
            EndMode3D();


            SkiShadersUnbindExtraTextures();
            SkiParticlesDrawSpeedLines2D(&particles, &env, GetScreenWidth(), GetScreenHeight());
            SkiNoGameDrawHUD(&noGame, &paths, &env, &particles);
            SkiUIBeginFrame(&ui, &input, dt);
            SkiSceneDrawUI(&scenes);
            SkiUIEndFrame(&ui);
            SkiDebugDraw2D(&debugUI, &dbgCtx);

            if (captureScreenshot) {
                char filename[64];
                do {
                    snprintf(filename, sizeof(filename), "screenshot_%03d.png", screenshotIndex++);
                } while (FileExists(filename));

                TakeScreenshot(filename);
                if (SKI_HANDLE_VALID(shutterSfx)) {
                    SkiPlayOpts opt = SkiAudioDefaultPlayOpts();
                    opt.volume = 0.65f;
                    SkiAudioPlay(&audio, shutterSfx, opt);
                }
                snprintf(statusMsg, sizeof(statusMsg), "Saved %s", filename);
                statusTimer = 2.0f;
            }

            if (statusTimer > 0.0f) {
                int sh = GetScreenHeight();
                DrawRectangle(16, sh - 46, 400, 32, Fade(BLACK, 0.72f));
                DrawText(statusMsg, 26, sh - 38, 17, RAYWHITE);
            }
        EndDrawing();
    }

    SkiNoGameUnload(&noGame);
    SkiParticlesUnload(&particles);
    SkiEnvUnload(&env);
    SkiShadersUnloadShadowmap(shadowMap);
    SkiLuaShutdown(&luaVM);
    SkiDebugShutdown(&debugUI);
    SkiSceneShutdown(&scenes);
    SkiEntitiesShutdown(&entities);
    SkiPhysicsDestroy(physics);
    SkiTerrainUnload(&terrain);
    SkiAssetsUnloadAll(&assets);
    SkiShadersUnload(&shaders);
    CloseWindow();
    SkiAudioShutdown(&audio);

    return 0;
}
