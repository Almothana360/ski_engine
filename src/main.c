#include "raylib.h"
#include "raymath.h"
#include "rlgl.h"

#include "core/paths.h"
#include "core/config.h"
#include "core/input.h"
#include "core/storage.h"
#include "core/debug_ui.h"
#include "audio/audio.h"
#include "render/shaders.h"
#include "render/env.h"
#include "render/particles.h"
#include "render/assets.h"
#include "render/terrain.h"
#include "render/tactical.h"
#include "render/camera_ctrl.h"
#include "ui/ui.h"
#include "world/entity.h"
#include "world/scene.h"
#include "scenes/no_game.h"
#include "physics/physics.h"
#include "script/lua_vm.h"
#include "script/lua_scene.h"
#include "script/lua_core.h"
#include "script/lua_world.h"
#include "script/lua_gameplay.h"
#include "script/game_runner.h"

#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

// =============================================================================
// Headless Game Runner (when a valid game folder is passed with --headless)
// =============================================================================
static int RunHeadlessGame(SkiConfig *cfg, const SkiPaths *paths) {
    setvbuf(stdout, NULL, _IONBF, 0);
    printf("[Ski] Headless game runner: %s (%s)\n", paths->game_root, paths->entry_script);

    SkiAssetCache assets       = SkiAssetsInit(paths, NULL, (Shader){ 0 }, true);
    SkiTerrain terrain         = SkiTerrainInit(paths, NULL, (Shader){ 0 }, true);
    SkiTacticalOverlay tactical = SkiTacticalInit(true);
    SkiEntityPool entities     = SkiEntitiesInit(true);
    SkiPhysicsWorld *physics   = SkiPhysicsCreate(SkiPhysicsDefaultConfig());
    SkiEntitiesSetDestroyCallback(&entities, SkiPhysicsOnEntityDestroyed, physics);
    SkiInput input             = SkiInputInit(true);
    SkiCameraCtrl camera       = SkiCameraInit(true);
    SkiAudio audio             = SkiAudioInit(paths, true);
    SkiStorage storage         = SkiStorageInit(paths);
    SkiEnv env                 = SkiEnvInit(NULL, (Shader){ 0 }, true);
    SkiParticleSystem particles = SkiParticlesInit(NULL, (Shader){ 0 }, true);
    SkiDebugUI debugUI         = SkiDebugInit(true);

    float uiRefH = (cfg->ui_reference_height >= 240.0f) ? cfg->ui_reference_height : 720.0f;
    SkiUI ui = SkiUIInit(uiRefH, true);

    SkiSceneManager scenes = SkiSceneInit((SkiSceneCleanupTargets){
        .entities      = &entities,
        .assets        = &assets,
        .terrain       = &terrain,
        .particles     = &particles,
        .clear_physics = SkiPhysicsClearScene,
        .physics_user  = physics
    });

    SkiEngineContext ctx = {
        .headless  = true,
        .paths     = paths,
        .config    = cfg,
        .input     = &input,
        .storage   = &storage,
        .audio     = &audio,
        .env       = &env,
        .particles = &particles,
        .assets    = &assets,
        .terrain   = &terrain,
        .tactical  = &tactical,
        .camera    = &camera,
        .ui        = &ui,
        .entities  = &entities,
        .scenes    = &scenes,
        .physics   = physics,
        .debug_ui  = &debugUI
    };

    SkiLuaVM luaVM = SkiLuaInit(ctx);
    SkiGameRunner runner = SkiGameRunnerInit(true);

    bool ok = SkiGameRunnerBoot(&runner, &luaVM);
    const float fixedDt = (cfg->fixed_hz > 0) ? (1.0f / (float)cfg->fixed_hz) : (1.0f / 60.0f);
    const int maxFrames = 600;
    int ranFrames = 0;

    while (ok && !SkiSceneShouldQuit(&scenes) && !SkiLuaHasError(&luaVM) && ranFrames < maxFrames) {
        float gameDt = SkiLuaTimeTick(&luaVM, fixedDt, fixedDt);
        SkiInputUpdate(&input, fixedDt);
        SkiSceneProcessPending(&scenes);

        if (!SkiSceneIsWorldPaused(&scenes)) {
            SkiSceneFixedUpdate(&scenes, fixedDt);
            SkiPhysicsStep(physics, &entities, fixedDt);
            SkiSceneUpdate(&scenes, gameDt);
            SkiEntitiesUpdateAnimations(&entities, &assets, gameDt);
            SkiEnvUpdate(&env, gameDt);
            float camDt = (camera.mode == SKI_CAM_RTS) ? fixedDt : gameDt;
            SkiCameraUpdate(&camera, camDt, &entities, &input, &terrain);
            SkiParticlesUpdate(&particles, gameDt, SkiCameraGetShadowFocus(&camera), SkiCameraGetMoveSpeed(&camera));
        } else {
            SkiSceneUpdate(&scenes, fixedDt);
        }

        SkiPhysicsClearEvents(physics);
        SkiEntitiesFlushDestroy(&entities);

        SkiUIBeginFrame(&ui, &input, fixedDt);
        SkiSceneDrawUI(&scenes);
        SkiUIEndFrame(&ui);

        ranFrames++;
    }

    ok = ok && !SkiLuaHasError(&luaVM);
    printf("[Ski] Headless game finished: status=%s, frames=%d, scene=%s\n",
           ok ? "OK" : "ERROR",
           ranFrames,
           SkiSceneGetActiveName(&scenes) ? SkiSceneGetActiveName(&scenes) : "(none)");
    if (!ok && SkiLuaHasError(&luaVM)) {
        printf("[Ski] Last Lua error: %s\n", SkiLuaGetLastError(&luaVM));
    }

    SkiLuaSceneAttach(NULL, &scenes);
    SkiLuaShutdown(&luaVM);
    SkiParticlesUnload(&particles);
    SkiEnvUnload(&env);
    SkiDebugShutdown(&debugUI);
    SkiSceneShutdown(&scenes);
    SkiEntitiesSetDestroyCallback(&entities, NULL, NULL);
    SkiEntitiesShutdown(&entities);
    SkiPhysicsDestroy(physics);
    SkiAudioShutdown(&audio);
    SkiTacticalShutdown(&tactical);
    SkiTerrainUnload(&terrain);
    SkiAssetsUnloadAll(&assets);

    return ok ? 0 : 1;
}

// =============================================================================
// Headless Engine Self-Test Suite (Steps 7-24)
// =============================================================================
static int RunHeadlessSelfTests(SkiConfig *cfg, const SkiPaths *paths) {
    setvbuf(stdout, NULL, _IONBF, 0);
    bool all_ok = true;

    printf("[Ski] Headless mode: %s\n", paths->status_reason);
    printf("[Ski] Running built-in engine self-tests (pass a game folder to run main.lua headless).\n");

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
    SkiEntityId e3 = SkiEntitiesSpawn(&entities, d1);

    SkiEntitiesClearScene(&entities);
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
    float landedY = landed ? landed->position.y : -1.0f;
    bool landedOk = (landed != NULL && landedY > 0.35f && landedY < 0.70f);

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
           landedY,
           landedOk ? "OK" : "FAIL",
           triggerFired ? "OK" : "FAIL",
           rayOk ? "OK" : "FAIL",
           overlapCount,
           autoDetachOk ? "OK" : "FAIL");

    // -------------------------------------------------------------------------
    // Step 10: Scene Manager (deferred switch + scoped cleanup + overlay pause)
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
    SkiSceneProcessPending(&scenes);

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
    SkiEnv env = SkiEnvInit(NULL, (Shader){ 0 }, true);
    SkiParticleSystem particles = SkiParticlesInit(NULL, (Shader){ 0 }, true);
    SkiTacticalOverlay tactical = SkiTacticalInit(true);

    SkiEngineContext headlessCtx = {
        .headless  = true,
        .paths     = paths,
        .config    = cfg,
        .input     = &input,
        .storage   = &storage,
        .audio     = &audio,
        .env       = &env,
        .particles = &particles,
        .assets    = &assets,
        .terrain   = &terrain,
        .tactical  = &tactical,
        .camera    = &camCtrl,
        .ui        = &ui,
        .entities  = &entities,
        .scenes    = &scenes,
        .physics   = physics,
        .debug_ui  = &debugUI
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
    // Step 20: Lua Scene Lifecycle & engine.scene.* Bindings
    // -------------------------------------------------------------------------
    SkiLuaBindScene(&luaVM);
    SkiLuaSceneAttach(&luaVM, &scenes);

    bool step20_script_ok = SkiLuaDoString(&luaVM,
        "S20 = { enters = 0, exits = 0, updates = 0, fixed = 0, ui = 0, ovl_updates = 0, wave = 0 }\n"
        "assert(engine.scene.register('s20_play', {\n"
        "    on_enter = function(self, params)\n"
        "        S20.enters = S20.enters + 1\n"
        "        if params and params.wave then S20.wave = params.wave end\n"
        "    end,\n"
        "    on_update = function(self, dt) S20.updates = S20.updates + 1 end,\n"
        "    on_fixed_update = function(self, fdt) S20.fixed = S20.fixed + 1 end,\n"
        "    on_draw_ui = function(self) S20.ui = S20.ui + 1 end,\n"
        "    on_exit = function(self) S20.exits = S20.exits + 1 end,\n"
        "}))\n"
        "assert(engine.scene.register('s20_pause', {\n"
        "    on_update = function(self, dt) S20.ovl_updates = S20.ovl_updates + 1 end,\n"
        "    on_draw_ui = function(self) S20.ui = S20.ui + 1 end,\n"
        "}))\n"
        "assert(engine.scene.load('s20_play', { wave = 7 }))\n",
        "step20_setup");

    SkiSceneProcessPending(&scenes);
    SkiSceneFixedUpdate(&scenes, 1.0f / 60.0f);
    SkiSceneUpdate(&scenes, 1.0f / 60.0f);
    SkiSceneDrawUI(&scenes);

    SkiLuaDoString(&luaVM, "assert(engine.scene.push_overlay('s20_pause', true))", "step20_push");
    SkiSceneProcessPending(&scenes);
    SkiSceneFixedUpdate(&scenes, 1.0f / 60.0f);
    SkiSceneUpdate(&scenes, 1.0f / 60.0f);
    SkiSceneDrawUI(&scenes);

    SkiLuaDoString(&luaVM,
        "assert(engine.scene.is_paused() == true)\n"
        "assert(engine.scene.overlay_count() == 1)\n"
        "assert(engine.scene.pop_overlay())\n"
        "assert(engine.scene.reload())\n",
        "step20_pop_reload");
    SkiSceneProcessPending(&scenes);

    bool step20_verify_ok = SkiLuaDoString(&luaVM,
        "assert(S20.wave == 7)\n"
        "assert(S20.enters == 2)\n"
        "assert(S20.exits == 1)\n"
        "assert(S20.updates == 1)\n"
        "assert(S20.fixed == 1)\n"
        "assert(S20.ovl_updates == 1)\n"
        "assert(S20.ui == 3)\n"
        "assert(engine.scene.current() == 's20_play')\n"
        "assert(engine.scene.is_paused() == false)\n",
        "step20_assert");

    SkiLuaSceneAttach(NULL, &scenes);

    bool step20_ok = step20_script_ok && step20_verify_ok && !SkiLuaHasError(&luaVM);
    all_ok &= step20_ok;
    printf("[Ski] Step 20 headless Lua scene:     hooks=%s, pause_overlay=%s, reload=%s\n",
           step20_script_ok ? "OK" : "FAIL",
           step20_verify_ok ? "OK" : "FAIL",
           !SkiLuaHasError(&luaVM) ? "OK" : "FAIL");

    // -------------------------------------------------------------------------
    // Step 21: Lua Core Bindings (input, audio, storage JSON, time)
    // -------------------------------------------------------------------------
    bool coreBindOk = SkiLuaBindCore(&luaVM);
    SkiLuaTimeTick(&luaVM, 1.0f / 60.0f, 1.0f / 60.0f);

    bool step21_lua_ok = SkiLuaDoString(&luaVM,
        "assert(engine.input.bind('s21_special', 'key_q'))\n"
        "assert(engine.input.is_down('s21_special') == false)\n"
        "local mx, my = engine.input.move()\n"
        "assert(mx == 0 and my == 0)\n"
        "assert(engine.input.is_gamepad_connected() == false)\n"
        "engine.input.clear_action('s21_special')\n"
        "assert(engine.audio.is_ready() == false)\n"
        "engine.audio.set_master_volume(0.65)\n"
        "engine.audio.set_sfx_volume(0.50)\n"
        "assert(math.abs(engine.audio.get_master_volume() - 0.65) < 0.001)\n"
        "assert(math.abs(engine.audio.get_sfx_volume() - 0.50) < 0.001)\n"
        "assert(engine.audio.is_valid(nil) == false)\n"
        "engine.audio.stop_all_loops()\n"
        "assert(engine.storage.save_text('../lua_escape.txt', 'no') == false)\n"
        "assert(engine.storage.save_json('_selftest/lua_s21.json', {\n"
        "    level = 9, hero = 'knight', unlocked = true,\n"
        "    items = { 'sword', 'shield', 'potion' },\n"
        "    stats = { hp = 120, crit = 0.25 }\n"
        "}))\n"
        "assert(engine.storage.exists('_selftest/lua_s21.json') == true)\n"
        "local d = engine.storage.load_json('_selftest/lua_s21.json')\n"
        "assert(d.level == 9 and d.hero == 'knight' and d.unlocked == true)\n"
        "assert(#d.items == 3 and d.items[2] == 'shield')\n"
        "assert(d.stats.hp == 120 and math.abs(d.stats.crit - 0.25) < 0.001)\n"
        "assert(engine.storage.delete('_selftest/lua_s21.json') == true)\n"
        "assert(engine.time.frame() == 1)\n"
        "assert(engine.time.now() >= 0)\n"
        "engine.time.set_scale(0.5)\n"
        "assert(math.abs(engine.time.get_scale() - 0.5) < 0.001)\n",
        "step21_core_test");

    float scaledDt = SkiLuaTimeTick(&luaVM, 1.0f / 60.0f, 1.0f / 60.0f);
    bool step21_time_ok = (fabsf(scaledDt - (0.5f / 60.0f)) < 0.0001f)
                       && SkiLuaDoString(&luaVM, "assert(engine.time.frame() == 2)", "step21_time_frame");

    bool step21_ok = coreBindOk && step21_lua_ok && step21_time_ok && !SkiLuaHasError(&luaVM);
    all_ok &= step21_ok;
    printf("[Ski] Step 21 headless Lua core:      bind=%s, modules=%s, time_scale=%s\n",
           coreBindOk ? "OK" : "FAIL",
           step21_lua_ok ? "OK" : "FAIL",
           step21_time_ok ? "OK" : "FAIL");

    // -------------------------------------------------------------------------
    // Step 22: Lua World Bindings (assets, entity, terrain, camera)
    // -------------------------------------------------------------------------
    bool worldBindOk = SkiLuaBindWorld(&luaVM);
    bool step22_lua_ok = SkiLuaDoString(&luaVM,
        "local m1 = engine.assets.load_primitive('sphere', { radius = 1.0, rings = 12, slices = 12 })\n"
        "local m2 = engine.assets.load_primitive('sphere', { radius = 1.0, rings = 12, slices = 12 })\n"
        "assert(m1 ~= nil and m1 == m2)\n"
        "assert(engine.assets.is_valid(m1) and engine.assets.get_type(m1) == 'model')\n"
        "local beforeCount = engine.entity.count()\n"
        "local hero = engine.entity.spawn({ model = m1, position = { 4, 1, -2 }, scale = 1.5, tint = 'gold', tag = 77 })\n"
        "assert(hero ~= nil and engine.entity.is_valid(hero))\n"
        "assert(engine.entity.count() == beforeCount + 1)\n"
        "engine.entity.set_position(hero, 6, 2, -5)\n"
        "local px, py, pz = engine.entity.get_position(hero)\n"
        "assert(px == 6 and py == 2 and pz == -5)\n"
        "local sx, sy, sz = engine.entity.get_scale(hero)\n"
        "assert(math.abs(sx - 1.5) < 0.001 and math.abs(sz - 1.5) < 0.001)\n"
        "local found = engine.entity.find_by_tag(77)\n"
        "assert(#found == 1 and found[1] == hero)\n"
        "assert(engine.terrain.create_hills(32, 100, 6, 100, 0, 'green', true))\n"
        "assert(engine.terrain.is_loaded() and engine.terrain.is_inside(10, 10))\n"
        "local hy = engine.terrain.get_height(10, 10)\n"
        "local hit, hx, hhy, hz, nx, ny, nz = engine.terrain.raycast(10, 25, 10, 0, -1, 0, 50)\n"
        "assert(hit and math.abs(hhy - hy) < 0.05 and ny > 0.5)\n"
        "engine.camera.set_mode('topdown')\n"
        "engine.camera.set_topdown({ distance = 22, pitch_deg = 55 })\n"
        "engine.camera.follow_entity(hero, true)\n"
        "engine.camera.add_shake(0.5)\n"
        "local rx, rz, fx, fz = engine.camera.planar_basis()\n"
        "assert(math.abs(rx*rx + rz*rz - 1.0) < 0.01)\n"
        "engine.camera.clear_follow()\n"
        "assert(engine.entity.destroy(hero))\n"
        "assert(engine.entity.is_valid(hero) == false)\n"
        "engine.assets.unload_scope('scene')\n"
        "assert(engine.assets.is_valid(m1) == false)\n",
        "step22_world_test");

    SkiEntitiesFlushDestroy(&entities);
    bool step22_ok = worldBindOk && step22_lua_ok && !SkiLuaHasError(&luaVM);
    all_ok &= step22_ok;
    printf("[Ski] Step 22 headless Lua world:     bind=%s, modules=%s\n",
           worldBindOk ? "OK" : "FAIL",
           step22_lua_ok ? "OK" : "FAIL");

    // -------------------------------------------------------------------------
    // Step 23: Lua Gameplay Bindings (physics, env, particles, ui)
    // -------------------------------------------------------------------------
    bool gameplayBindOk = SkiLuaBindGameplay(&luaVM);
    bool step23_setup_ok = SkiLuaDoString(&luaVM,
        "assert(engine.terrain.create_flat(100, 100, 0, 'green', true))\n"
        "engine.physics.set_gravity(0, -20, 0)\n"
        "local gx, gy, gz = engine.physics.get_gravity()\n"
        "assert(gx == 0 and gy == -20 and gz == 0)\n"
        "S23_ENT = engine.entity.spawn({ position = { 0, 2.5, 0 } })\n"
        "S23_BODY = engine.physics.attach(S23_ENT, { shape = 'box', motion = 'dynamic', layer = 'enemy', half_extents = 0.5 })\n"
        "assert(S23_BODY ~= nil and engine.physics.is_valid(S23_BODY))\n"
        "assert(engine.physics.get_body(S23_ENT) == S23_BODY)\n"
        "engine.env.apply_preset('sunset')\n"
        "engine.env.set_sun_angles(45, 30)\n"
        "engine.env.set_fog(true, 35, 0.015)\n"
        "engine.env.set_outline(true, 0.03, { 0.1, 0.1, 0.12 })\n"
        "engine.env.set_style('halftone')\n"
        "engine.particles.clear()\n"
        "engine.particles.spawn_small_explosion(0, 1, 0)\n"
        "assert(engine.particles.count() >= 0)\n"
        "engine.particles.clear()\n"
        "assert(engine.particles.count() == 0)\n"
        "engine.particles.set_wind(true, 1, 0, 0, 3.0)\n"
        "engine.particles.set_speed_lines(true)\n"
        "engine.particles.add_shake(0.4)\n",
        "step23_setup");

    bool step23_vfx_ok = particles.wind_enabled
                      && particles.speed_lines_manual
                      && (fabsf(particles.wind_strength - 3.0f) < 0.001f);

    for (int tick = 0; tick < 60; tick++) {
        SkiPhysicsStep(physics, &entities, 1.0f / 60.0f);
    }

    SkiUIBeginFrame(&ui, &input, 1.0f / 60.0f);
    bool step23_verify_ok = SkiLuaDoString(&luaVM,
        "local _, by, _ = engine.physics.get_position(S23_BODY)\n"
        "assert(by ~= nil and by > 0.35 and by < 0.70)\n"
        "local hit = engine.physics.raycast(0, 5, 0, 0, -1, 0, 10, { 'enemy' })\n"
        "assert(hit ~= nil and hit.entity == S23_ENT and hit.layer == 'enemy')\n"
        "local near = engine.physics.overlap_sphere(0, 0.5, 0, 2.0, 'enemy')\n"
        "assert(#near == 1 and near[1] == S23_ENT)\n"
        "local st = engine.physics.stats()\n"
        "assert(st.total_bodies >= 1 and st.has_terrain_body == true)\n"
        "assert(engine.physics.detach(S23_ENT))\n"
        "assert(engine.physics.is_valid(S23_BODY) == false)\n"
        "assert(engine.entity.destroy(S23_ENT))\n"
        "engine.physics.clear_events()\n"
        "local vw, vh = engine.ui.virtual_size()\n"
        "assert(vw == 1280 and vh == 720)\n"
        "local rc = engine.ui.anchor_rect('center', 0, 0, 200, 50)\n"
        "assert(math.abs(rc.x - 540) < 0.01 and math.abs(rc.y - 335) < 0.01)\n"
        "engine.ui.panel(rc)\n"
        "engine.ui.label('HP', rc.x, rc.y, 18, 'white', 'center')\n"
        "engine.ui.progress_bar(rc, 0.75, { fill_color = 'lime', text = '75%' })\n"
        "engine.ui.button(rc, 'Resume', true)\n"
        "engine.ui.card(rc, { title = 'Blades', subtitle = 'Lv 2', body = '+20% speed', accent = 'gold' })\n"
        "assert(engine.ui.get_focus() == 0)\n",
        "step23_verify");
    SkiUIEndFrame(&ui);
    SkiEntitiesFlushDestroy(&entities);

    bool step23_ok = gameplayBindOk && step23_setup_ok && step23_vfx_ok && step23_verify_ok && !SkiLuaHasError(&luaVM);
    all_ok &= step23_ok;
    printf("[Ski] Step 23 headless Lua gameplay:  bind=%s, modules=%s\n",
           gameplayBindOk ? "OK" : "FAIL",
           (step23_setup_ok && step23_vfx_ok && step23_verify_ok) ? "OK" : "FAIL");

    // -------------------------------------------------------------------------
    // Step 24: Game Runner (bind_all + error capture + clean no-game guard)
    // -------------------------------------------------------------------------
    SkiGameRunner runner = SkiGameRunnerInit(true);
    bool runnerResetOk = SkiLuaReset(&luaVM) && SkiGameRunnerBindAll(&luaVM, &scenes);
    bool runnerModulesOk = SkiLuaDoString(&luaVM,
        "assert(type(engine.scene) == 'table')\n"
        "assert(type(engine.input) == 'table' and type(engine.audio) == 'table')\n"
        "assert(type(engine.storage) == 'table' and type(engine.time) == 'table')\n"
        "assert(type(engine.assets) == 'table' and type(engine.entity) == 'table')\n"
        "assert(type(engine.terrain) == 'table' and type(engine.camera) == 'table')\n"
        "assert(type(engine.physics) == 'table' and type(engine.env) == 'table')\n"
        "assert(type(engine.particles) == 'table' and type(engine.ui) == 'table')\n",
        "step24_bind_all_test");
    bool noGameSafe = !SkiGameRunnerBoot(&runner, &luaVM) && !SkiGameRunnerIsGameActive(&runner, &luaVM);
    SkiLuaSceneAttach(NULL, &scenes);

    bool step24_ok = runnerResetOk && runnerModulesOk && noGameSafe && !SkiLuaHasError(&luaVM);
    all_ok &= step24_ok;
    printf("[Ski] Step 24 headless game runner:   bind_all=%s, no_game_guard=%s\n",
           (runnerResetOk && runnerModulesOk) ? "OK" : "FAIL",
           noGameSafe ? "OK" : "FAIL");

    // -------------------------------------------------------------------------
    // Step 26: Streaming Music Bus & Jolt LinearCast CCD Anti-Tunneling
    // -------------------------------------------------------------------------
    bool step26_setup_ok = SkiLuaDoString(&luaVM,
        "-- Music bus & headless safety\n"
        "engine.audio.set_music_volume(0.45)\n"
        "assert(math.abs(engine.audio.get_music_volume() - 0.45) < 0.001)\n"
        "assert(engine.audio.is_music_playing() == false)\n"
        "assert(engine.audio.current_music() == nil)\n"
        "assert(engine.audio.play_music('_missing_track.ogg', 0.8, true, 0.5) == false)\n"
        "engine.audio.pause_music(true)\n"
        "engine.audio.stop_music(0.25)\n"
        "-- Jolt CCD: 180 u/s bullet vs 0.2-unit thin wall\n"
        "S26_WALL = engine.entity.spawn({ position = { 0, 2, 0 } })\n"
        "engine.physics.attach(S26_WALL, {\n"
        "    shape = 'box', motion = 'static', layer = 'default',\n"
        "    half_extents = { 5.0, 2.0, 0.1 }\n"
        "})\n"
        "S26_BULLET = engine.entity.spawn({ position = { 0, 2, -2.0 } })\n"
        "S26_BBODY = engine.physics.attach(S26_BULLET, {\n"
        "    shape = 'sphere', motion = 'dynamic', layer = 'projectile',\n"
        "    radius = 0.12, gravity_factor = 0.0, restitution = 0.0, ccd = true\n"
        "})\n"
        "assert(S26_BBODY ~= nil and engine.physics.get_ccd(S26_BBODY) == true)\n"
        "engine.physics.clear_events()\n"
        "engine.physics.set_velocity(S26_BBODY, 0, 0, 180.0)\n",
        "step26_setup");

    bool step26_hit_wall = false;
    for (int tick = 0; tick < 4; tick++) {
        SkiPhysicsStep(physics, &entities, 1.0f / 60.0f);
        int evCount = 0;
        const SkiPhysicsEvent *evs = SkiPhysicsGetEvents(physics, &evCount);
        for (int e = 0; e < evCount; e++) {
            if (evs[e].type == SKI_PHYS_EVENT_COLLISION_ENTER) {
                step26_hit_wall = true;
            }
        }
        SkiPhysicsClearEvents(physics);
    }

    bool step26_verify_ok = SkiLuaDoString(&luaVM,
        "local _, _, bz = engine.physics.get_position(S26_BBODY)\n"
        "assert(bz ~= nil and bz < 0.05)\n"
        "assert(engine.physics.set_ccd(S26_BBODY, false))\n"
        "assert(engine.physics.get_ccd(S26_BBODY) == false)\n"
        "assert(engine.entity.destroy(S26_BULLET))\n"
        "assert(engine.entity.destroy(S26_WALL))\n",
        "step26_verify");
    SkiEntitiesFlushDestroy(&entities);

    bool step26_ok = step26_setup_ok && step26_hit_wall && step26_verify_ok && !SkiLuaHasError(&luaVM);
    all_ok &= step26_ok;
    printf("[Ski] Step 26 headless music & CCD:   music=%s, ccd_blocked=%s\n",
           step26_setup_ok ? "OK" : "FAIL",
           (step26_hit_wall && step26_verify_ok) ? "OK" : "FAIL");

    // -------------------------------------------------------------------------
    // Step 27: Transform Interpolation, Hit-Flash, Emissive & Cel Point Lights
    // -------------------------------------------------------------------------
    bool step27_lua_ok = SkiLuaDoString(&luaVM,
        "S27_E = engine.entity.spawn({ position = { 0, 2, 0 }, emissive = 1.25 })\n"
        "assert(S27_E ~= nil)\n"
        "assert(engine.entity.set_hit_flash(S27_E, 0.85, 'gold'))\n"
        "assert(engine.entity.set_emissive(S27_E, 1.5))\n"
        "S27_B = engine.physics.attach(S27_E, { shape = 'sphere', motion = 'dynamic', radius = 0.3, gravity_factor = 0 })\n"
        "engine.physics.set_velocity(S27_B, 60.0, 0.0, 0.0)\n"
        "engine.env.clear_point_lights()\n"
        "assert(engine.env.add_point_light(1, 2, 3, 'yellow', 8.0, 1.4))\n",
        "step27_setup");

    SkiEntitiesSnapshotPrevTransforms(&entities);
    SkiPhysicsStep(physics, &entities, 1.0f / 60.0f);
    entities.render_alpha = 0.5f;

    bool step27_interp_ok = false;
    {
        SkiEntityId s27_id = SKI_INVALID_ENTITY;
        for (int i = 0; i <= entities.highest_used_slot; i++) {
            if (entities.slots[i].occupied && !entities.slots[i].pending_destroy &&
                entities.slots[i].emissive > 1.4f && entities.slots[i].hit_flash > 0.8f) {
                s27_id = (SkiEntityId){ SkiHandlePack((uint16_t)i, entities.slots[i].generation) };
                break;
            }
        }
        Vector3 mid = SkiEntitiesGetRenderPosition(&entities, s27_id);
        step27_interp_ok = SKI_HANDLE_VALID(s27_id) && (mid.x > 0.40f && mid.x < 0.60f);
    }
    bool step27_lights_ok = (env.point_light_count == 1);

    SkiLuaDoString(&luaVM,
        "engine.env.clear_point_lights()\n"
        "assert(engine.entity.destroy(S27_E))\n",
        "step27_cleanup");
    SkiEntitiesFlushDestroy(&entities);

    bool step27_ok = step27_lua_ok && step27_interp_ok && step27_lights_ok && !SkiLuaHasError(&luaVM);
    all_ok &= step27_ok;
    printf("[Ski] Step 27 headless interp & FX:   lua=%s, interp=%s, lights=%s\n",
           step27_lua_ok ? "OK" : "FAIL",
           step27_interp_ok ? "OK" : "FAIL",
           step27_lights_ok ? "OK" : "FAIL");

    // -------------------------------------------------------------------------
    // Step 28: RTS Camera (SKI_CAM_RTS), Wind Sway & Anim Start-Frame
    // -------------------------------------------------------------------------
    bool step28_setup_ok = SkiLuaDoString(&luaVM,
        "assert(engine.terrain.create_hills(32, 120, 8, 120, 0, 'green', false))\n"
        "engine.camera.set_mode('rts')\n"
        "assert(engine.camera.get_mode() == 'rts')\n"
        "engine.camera.set_rts({\n"
        "    min_altitude = 6, max_altitude = 70, altitude = 6,\n"
        "    pitch_low_deg = 20, pitch_high_deg = 68,\n"
        "    min_x = -40, max_x = 40, min_z = -40, max_z = 40,\n"
        "    clamp_to_bounds = true, clamp_to_terrain = true\n"
        "})\n"
        "engine.camera.jump_to(12, -15, true)\n"
        "S28_E = engine.entity.spawn({ position = { 0, 0, 0 }, wind_sway = 0.25 })\n"
        "assert(S28_E ~= nil)\n"
        "assert(engine.entity.set_wind_sway(S28_E, 0.65))\n"
        "assert(engine.entity.play_anim(S28_E, 0, true, 24.0, 14.5))\n",
        "step28_setup");

    SkiCameraUpdate(&camCtrl, 1.0f / 60.0f, &entities, &input, &terrain);
    float s28_low_pitch = SkiCameraGetRtsPitchDeg(&camCtrl);
    float s28_ground_y  = SkiTerrainGetHeight(&terrain, 12.0f, -15.0f);
    bool step28_jump_ok = (fabsf(camCtrl.base_cam.target.x - 12.0f) < 0.05f)
                       && (fabsf(camCtrl.base_cam.target.z + 15.0f) < 0.05f)
                       && (fabsf(camCtrl.base_cam.target.y - (s28_ground_y + camCtrl.rts.target_y_offset)) < 0.05f);

    bool step28_high_setup = SkiLuaDoString(&luaVM,
        "engine.camera.set_rts({ altitude = 70 })\n"
        "engine.camera.jump_to(250, -300, true)\n",
        "step28_high");
    SkiCameraUpdate(&camCtrl, 1.0f / 60.0f, &entities, &input, &terrain);
    float s28_high_pitch = SkiCameraGetRtsPitchDeg(&camCtrl);

    bool step28_pitch_ok = (s28_low_pitch < 24.0f) && (s28_high_pitch > 64.0f)
                        && (s28_high_pitch > s28_low_pitch + 35.0f);
    bool step28_clamp_ok = (fabsf(camCtrl.base_cam.target.x - 40.0f) < 0.05f)
                        && (fabsf(camCtrl.base_cam.target.z + 40.0f) < 0.05f);

    bool step28_sway_anim_ok = false;
    for (int i = 0; i <= entities.highest_used_slot; i++) {
        if (entities.slots[i].occupied && !entities.slots[i].pending_destroy &&
            entities.slots[i].wind_sway > 0.60f && entities.slots[i].anim_index == 0 &&
            entities.slots[i].anim_frame > 14.0f) {
            step28_sway_anim_ok = true;
            break;
        }
    }

    bool step28_verify_ok = SkiLuaDoString(&luaVM,
        "local r = engine.camera.get_rts()\n"
        "assert(r ~= nil and r.altitude > 69 and r.pitch_deg > 64 and r.zoom_t > 0.98)\n"
        "assert(engine.entity.destroy(S28_E))\n"
        "engine.camera.reset()\n",
        "step28_cleanup");
    SkiEntitiesFlushDestroy(&entities);

    bool step28_ok = step28_setup_ok && step28_high_setup && step28_jump_ok
                  && step28_pitch_ok && step28_clamp_ok && step28_sway_anim_ok
                  && step28_verify_ok && !SkiLuaHasError(&luaVM);
    all_ok &= step28_ok;
    printf("[Ski] Step 28 headless RTS cam/anim:  rts_cam=%s, pitch_curve=%s, clamp=%s, sway_anim=%s\n",
           (step28_setup_ok && step28_jump_ok && step28_verify_ok) ? "OK" : "FAIL",
           step28_pitch_ok ? "OK" : "FAIL",
           step28_clamp_ok ? "OK" : "FAIL",
           step28_sway_anim_ok ? "OK" : "FAIL");

    // -------------------------------------------------------------------------
    // Step 29: 3D Terrain-Hugging Tactical Overlay (engine.tactical.*)
    // -------------------------------------------------------------------------
    bool step29_lua_ok = SkiLuaDoString(&luaVM,
        "assert(type(engine.tactical) == 'table')\n"
        "engine.tactical.clear()\n"
        "assert(engine.tactical.count() == 0)\n"
        "engine.tactical.set_height_offset(0.12)\n"
        "assert(math.abs(engine.tactical.get_height_offset() - 0.12) < 0.001)\n"
        "assert(engine.tactical.ring(0, 0, 4.5, { thickness = 0.25, color = 'lime', fill_color = { 80, 220, 110, 45 }, dashed = true }))\n"
        "assert(engine.tactical.dot(2.0, -3.0, 0.35, { color = 'gold', border_color = 'white' }))\n"
        "assert(engine.tactical.line(-5, -5, 5, 5, { width = 0.2, color = 'skyblue', dashed = true }))\n"
        "assert(engine.tactical.arrow(0, 0, 12, -8, { width = 0.32, color = 'red' }))\n"
        "assert(engine.tactical.arc(0, 0, 4.0, 28.0, 45.0, 70.0, { color = 'yellow', fill_color = { 255, 220, 90, 50 } }))\n"
        "assert(engine.tactical.polyline({ {0, 0}, {4, 3}, {9, 6} }, { width = 0.22, arrow_end = true }))\n"
        "assert(engine.tactical.count() == 7)\n",
        "step29_tactical_test");

    bool step29_types_ok = (tactical.count == 7)
                        && (tactical.cmds[0].type == SKI_TAC_RING)
                        && (tactical.cmds[1].type == SKI_TAC_DOT)
                        && (tactical.cmds[2].type == SKI_TAC_LINE)
                        && (tactical.cmds[3].type == SKI_TAC_ARROW)
                        && (tactical.cmds[4].type == SKI_TAC_ARC)
                        && (tactical.cmds[5].type == SKI_TAC_LINE)
                        && (tactical.cmds[6].type == SKI_TAC_ARROW);

    // Headless draw must be a clean no-op and preserve commands until clear()
    SkiTacticalDraw(&tactical, &terrain);
    bool step29_clear_ok = (tactical.count == 7)
                        && SkiLuaDoString(&luaVM,
                                          "engine.tactical.clear()\nassert(engine.tactical.count() == 0)\n",
                                          "step29_clear");

    bool step29_ok = step29_lua_ok && step29_types_ok && step29_clear_ok && !SkiLuaHasError(&luaVM);
    all_ok &= step29_ok;
    printf("[Ski] Step 29 headless tactical:      lua=%s, primitives=%s, clear=%s\n",
           step29_lua_ok ? "OK" : "FAIL",
           step29_types_ok ? "OK" : "FAIL",
           step29_clear_ok ? "OK" : "FAIL");

    // -------------------------------------------------------------------------
    // Step 30: Sprite UI Skin, 4-State Buttons, Unit Cards, Marquee & Cursors
    // -------------------------------------------------------------------------
    SkiUIBeginFrame(&ui, &input, 1.0f / 60.0f);
    bool step30_lua_ok = SkiLuaDoString(&luaVM,
        "assert(engine.ui.has_skin() == false)\n"
        "engine.ui.set_skin({\n"
        "    panel_slice = { 10, 12, 10, 12 },\n"
        "    btn_slice = 8,\n"
        "    bar_slice = { left = 6, top = 4, right = 6, bottom = 4 },\n"
        "    bar_pad_x = 4, bar_pad_y = 3,\n"
        "    card_slice = 14,\n"
        "    marquee_slice = 5,\n"
        "    marquee_fill = { 70, 220, 120, 45 },\n"
        "    marquee_border = 'lime'\n"
        "})\n"
        "assert(engine.ui.has_skin() == true)\n"
        "local rc = engine.ui.anchor_rect('center', 0, 0, 180, 46)\n"
        "engine.ui.panel(rc, { tint = 'white' })\n"
        "assert(engine.ui.button(rc, 'Charge', true) == false)\n"
        "engine.ui.progress_bar(rc, 0.65, { fill_color = 'gold', text = '65%' })\n"
        "local uclicked, uhovered = engine.ui.unit_card({ x = 420, y = 570, w = 88, h = 128 }, {\n"
        "    label = '1', count_text = '24/24', hp = 0.85, morale = 0.92,\n"
        "    selected = true, routing = false, accent = 'skyblue'\n"
        "})\n"
        "assert(uclicked == false and uhovered == false)\n"
        "engine.ui.marquee({ x = 320, y = 260, w = -110, h = -75 })\n"
        "assert(engine.ui.is_hovered({ x = 0, y = 0, w = 120, h = 80 }) == false)\n"
        "engine.ui.set_cursor(nil)\n",
        "step30_sprite_ui_test");
    SkiUIEndFrame(&ui);

    bool step30_skin_ok = ui.skin.enabled
                       && (ui.skin.panel_slice.left == 10 && ui.skin.panel_slice.top == 12)
                       && (ui.skin.btn_slice.left == 8 && ui.skin.btn_slice.bottom == 8)
                       && (ui.skin.bar_slice.left == 6 && ui.skin.bar_slice.top == 4)
                       && (fabsf(ui.skin.bar_pad_x - 4.0f) < 0.01f)
                       && (ui.skin.card_slice.left == 14 && ui.skin.marquee_slice.left == 5);

    SkiAssetId s30_fake_cur = { SkiHandlePack(0, 1) };
    SkiUISetCursor(&ui, s30_fake_cur, 6.0f, 4.0f, 32.0f, 32.0f, WHITE);
    SkiUIDrawCursor(&ui, &assets);
    bool step30_cursor_ok = ui.cursor.active
                         && !ui.os_cursor_hidden
                         && (fabsf(ui.cursor.hotspot_x - 6.0f) < 0.01f)
                         && (fabsf(ui.cursor.width - 32.0f) < 0.01f);
    SkiUIClearCursor(&ui);
    step30_cursor_ok = step30_cursor_ok && !ui.cursor.active;

    bool step30_clear_ok = SkiLuaDoString(&luaVM,
        "engine.ui.clear_skin()\n"
        "engine.ui.clear_cursor()\n"
        "assert(engine.ui.has_skin() == false)\n",
        "step30_clear");

    bool step30_ok = step30_lua_ok && step30_skin_ok && step30_cursor_ok && step30_clear_ok && !SkiLuaHasError(&luaVM);
    all_ok &= step30_ok;
    printf("[Ski] Step 30 headless sprite UI:     lua=%s, skin=%s, cursor=%s, clear=%s\n",
           step30_lua_ok ? "OK" : "FAIL",
           step30_skin_ok ? "OK" : "FAIL",
           step30_cursor_ok ? "OK" : "FAIL",
           step30_clear_ok ? "OK" : "FAIL");

    // -------------------------------------------------------------------------
    // Clean Reverse-Order Teardown
    // -------------------------------------------------------------------------
    SkiLuaShutdown(&luaVM);
    SkiParticlesUnload(&particles);
    SkiEnvUnload(&env);
    SkiDebugShutdown(&debugUI);
    SkiSceneShutdown(&scenes);
    SkiEntitiesSetDestroyCallback(&entities, NULL, NULL);
    SkiEntitiesShutdown(&entities);
    SkiPhysicsDestroy(physics);
    SkiAudioShutdown(&audio);
    SkiTacticalShutdown(&tactical);
    SkiTerrainUnload(&terrain);
    SkiAssetsUnloadAll(&assets);

    printf("[Ski] Headless self-test suite: %s\n", all_ok ? "ALL PASSED" : "FAILED");
    return all_ok ? 0 : 1;
}

// =============================================================================
// Entry Point
// =============================================================================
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
        return paths.has_game
            ? RunHeadlessGame(&cfg, &paths)
            : RunHeadlessSelfTests(&cfg, &paths);
    }

    SetConfigFlags(SkiConfigBuildWindowFlags(&cfg));
    InitWindow(cfg.window_width, cfg.window_height, cfg.title);
    if (cfg.target_fps > 0) SetTargetFPS(cfg.target_fps);

    // Let games handle Escape for pause menus instead of closing the window abruptly
    if (paths.has_game) {
        SetExitKey(KEY_NULL);
    }

    // Core non-GPU subsystems
    SkiInput input       = SkiInputInit(false);
    SkiCameraCtrl camera = SkiCameraInit(false);
    SkiAudio audio       = SkiAudioInit(&paths, false);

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
        SkiAudioShutdown(&audio);
        return 1;
    }

    // World, rendering, physics, and UI subsystems
    SkiAssetCache assets       = SkiAssetsInit(&paths, &shaders, defaultShader, false);
    SkiTerrain terrain         = SkiTerrainInit(&paths, &shaders, defaultShader, false);
    SkiTacticalOverlay tactical = SkiTacticalInit(false);
    SkiEntityPool entities     = SkiEntitiesInit(false);
    SkiPhysicsWorld *physics   = SkiPhysicsCreate(SkiPhysicsDefaultConfig());
    SkiEntitiesSetDestroyCallback(&entities, SkiPhysicsOnEntityDestroyed, physics);
    SkiEnv env                 = SkiEnvInit(&shaders, defaultShader, false);
    SkiParticleSystem particles = SkiParticlesInit(&shaders, defaultShader, false);
    SkiParticleSfxBank defaultSfx = { 0 };
    SkiParticlesBindAudio(&particles, &audio, defaultSfx);
    RenderTexture2D shadowMap  = SkiShadersLoadShadowmap(cfg.shadow_resolution, cfg.shadow_resolution);

    SkiSceneManager scenes = SkiSceneInit((SkiSceneCleanupTargets){
        .entities      = &entities,
        .assets        = &assets,
        .terrain       = &terrain,
        .particles     = &particles,
        .clear_physics = SkiPhysicsClearScene,
        .physics_user  = physics
    });

    SkiDebugUI debugUI = SkiDebugInit(false);
    float uiRefH = (cfg.ui_reference_height >= 240.0f) ? cfg.ui_reference_height : 720.0f;
    SkiUI ui = SkiUIInit(uiRefH, false);

    // Lua 5.4 VM + Game Runner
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
        .tactical  = &tactical,
        .camera    = &camera,
        .ui        = &ui,
        .entities  = &entities,
        .scenes    = &scenes,
        .physics   = physics,
        .debug_ui  = &debugUI
    };
    SkiLuaVM luaVM = SkiLuaInit(engineCtx);
    SkiGameRunner runner = SkiGameRunnerInit(false);

    SkiNoGameScene noGame = { 0 };
    bool hasNoGame = false;

    if (paths.has_game) {
        SkiGameRunnerBoot(&runner, &luaVM);
    } else {
        SkiGameRunnerBindAll(&luaVM, &scenes);
        noGame = SkiNoGameInit(&shaders, defaultShader, &env, &particles, false);
        hasNoGame = true;
    }

    const float fixedDt = (cfg.fixed_hz > 0) ? (1.0f / (float)cfg.fixed_hz) : (1.0f / 60.0f);
    float fixedAccum    = 0.0f;
    int screenshotIndex = 1;
    char statusMsg[128] = { 0 };
    float statusTimer   = 0.0f;

    while (!WindowShouldClose() && !SkiSceneShouldQuit(&scenes)) {
        float dt = GetFrameTime();
        if (dt > 0.1f) dt = 0.1f;
        if (statusTimer > 0.0f) statusTimer -= dt;

        // 1. Advance Lua time & unscaled engine inputs
        float gameDt = SkiLuaTimeTick(&luaVM, dt, fixedDt);
        SkiInputUpdate(&input, dt);
        
#ifndef SKI_SHIPPING_BUILD
        SkiDebugUpdate(&debugUI, dt);

        if (IsKeyPressed(KEY_F5)) {
            if (SkiShadersReload(&shaders, &paths, defaultShader)) {
                SkiEnvBindShaders(&env, &shaders);
                SkiParticlesBindShaders(&particles, &shaders);
                if (hasNoGame) SkiNoGameBindShaders(&noGame, &shaders);
                SkiAssetsBindShaders(&assets, &shaders);
                SkiTerrainBindShaders(&terrain, &shaders);
                snprintf(statusMsg, sizeof(statusMsg), "Shaders hot-reloaded!");
            } else {
                snprintf(statusMsg, sizeof(statusMsg), "Shader reload failed (kept previous)");
            }
            statusTimer = 2.5f;
        }
#endif
        bool captureScreenshot = IsKeyPressed(KEY_F1);

        if (SkiGameRunnerUpdate(&runner, &luaVM, dt)) {
            fixedAccum = 0.0f;
            entities.render_alpha = 1.0f;
        }
        if (runner.status_timer > 0.0f && runner.status_note[0] != '\0') {
            snprintf(statusMsg, sizeof(statusMsg), "%s", runner.status_note);
            statusTimer = runner.status_timer;
            runner.status_note[0] = '\0';
        }

        bool gameMode = SkiGameRunnerIsGameActive(&runner, &luaVM);
        bool luaErr   = SkiLuaHasError(&luaVM);

        // 3. Simulation & scene updates
        if (gameMode) {
            if (!luaErr) {
                SkiSceneProcessPending(&scenes);
                bool paused = SkiSceneIsWorldPaused(&scenes);

                if (!paused) {
                    fixedAccum += gameDt;
                    while (fixedAccum >= fixedDt) {
                        SkiEntitiesSnapshotPrevTransforms(&entities);
                        SkiSceneFixedUpdate(&scenes, fixedDt);
                        SkiPhysicsStep(physics, &entities, fixedDt);
                        fixedAccum -= fixedDt;
                    }
                    entities.render_alpha = Clamp(fixedAccum / fixedDt, 0.0f, 1.0f);
                    SkiSceneUpdate(&scenes, gameDt);
                    SkiEntitiesUpdateAnimations(&entities, &assets, gameDt);
                    SkiEnvUpdate(&env, gameDt);
                    float camDt = (camera.mode == SKI_CAM_RTS) ? dt : gameDt;
                    SkiCameraUpdate(&camera, camDt, &entities, &input, &terrain);
                    SkiParticlesUpdate(&particles, gameDt,
                                       SkiCameraGetShadowFocus(&camera),
                                       SkiCameraGetMoveSpeed(&camera));
                } else {
                    // Base scene stays frozen; pause/level-up overlays still tick with unscaled dt
                    SkiSceneUpdate(&scenes, dt);
                }

                SkiPhysicsClearEvents(physics);
                SkiEntitiesFlushDestroy(&entities);
            }
        } else if (hasNoGame) {
            SkiNoGameUpdate(&noGame, &env, &particles, dt);
        }

        // ---------------------------------------------------------------------
        // PASS 1: Texel-snapped directional shadow depth pass
        // ---------------------------------------------------------------------
        Vector3 shadowFocus = gameMode
            ? SkiCameraGetShadowFocus(&camera)
            : SkiNoGameGetShadowFocus(&noGame);
        Camera3D lightCam = SkiEnvBuildLightCamera(&env, shadowFocus);
        Matrix lightView = { 0 };
        Matrix lightProj = { 0 };

        BeginTextureMode(shadowMap);
            ClearBackground(WHITE);
            BeginMode3D(lightCam);
                lightView = rlGetMatrixModelview();
                lightProj = SkiEnvBuildSnappedLightProj(&env, lightView, cfg.shadow_resolution);
                rlSetMatrixProjection(lightProj);
                if (gameMode) {
                    SkiTerrainDrawShadowPass(&terrain, &shaders);
                    SkiEntitiesDrawShadowPass(&entities, &assets, &shaders);
                } else if (hasNoGame) {
                    SkiNoGameDrawShadowPass(&noGame, &shaders);
                }
            EndMode3D();
        EndTextureMode();

        Matrix lightVP = MatrixMultiply(lightView, lightProj);

        // ---------------------------------------------------------------------
        // PASS 2: Sky dome + toon scene + ink outlines + particles + HUD
        // ---------------------------------------------------------------------
        Camera3D renderCam = gameMode
            ? SkiCameraGetRender(&camera, &particles)
            : SkiNoGameGetRenderCamera(&noGame, &particles);

        float fallbackY = terrain.loaded ? terrain.base_y : 0.0f;
        SkiInputUpdateWorldRay(&input, renderCam, &terrain, fallbackY);
        SkiAudioSetListener(&audio, renderCam);
        SkiAudioUpdate(&audio, dt);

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

        SkiEntitiesSetViewPos(&entities, renderCam.position);

        BeginDrawing();
            ClearBackground(SkiEnvGetClearColor(&env));
            SkiEnvPushUniforms(&env, &shaders, renderCam.position, lightVP);

            BeginMode3D(renderCam);
                SkiEnvDrawSkyDome(&env, renderCam.position);
                SkiShadersBindExtraTextures(shadowMap, env.toon_ramp);

                if (gameMode) {
                    SkiTerrainDraw(&terrain, &shaders);
                    SkiTacticalDraw(&tactical, &terrain);
                    SkiEntitiesDrawToonPass(&entities, &assets, &shaders);
                    SkiEntitiesDrawOutlinePass(&entities, &assets, &shaders, &env);
                } else if (hasNoGame) {
                    SkiNoGameDrawMainPass(&noGame, &shaders, &env);
                }

                SkiParticlesDrawToon(&particles, &shaders);
                SkiParticlesDrawUnlit(&particles, &env);
                SkiDebugDraw3D(&debugUI, &dbgCtx);
            EndMode3D();

            SkiShadersUnbindExtraTextures();
            SkiParticlesDrawSpeedLines2D(&particles, &env, GetScreenWidth(), GetScreenHeight());

            if (!gameMode && hasNoGame) {
                SkiNoGameDrawHUD(&noGame, &paths, &env, &particles);
            }

            if (!luaErr) {
                SkiUIBeginFrame(&ui, &input, dt);
                SkiSceneDrawUI(&scenes);
                SkiUIEndFrame(&ui);
                SkiUIDrawCursor(&ui, &assets);
            }

            if (luaErr) {
                SkiGameRunnerDrawErrorOverlay(&runner, &luaVM);
            }

            if (cfg.show_fps && !debugUI.visible) {
                DrawRectangle(12, 12, 86, 26, Fade(BLACK, 0.55f));
                DrawText(TextFormat("%d FPS", GetFPS()), 20, 17, 16, LIME);
            }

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
                DrawRectangle(16, sh - 46, 440, 32, Fade(BLACK, 0.72f));
                DrawText(statusMsg, 26, sh - 38, 17, RAYWHITE);
            }
        EndDrawing();
    }

    // Reverse-order shutdown
    if (hasNoGame) SkiNoGameUnload(&noGame);
    SkiParticlesUnload(&particles);
    SkiEnvUnload(&env);
    SkiShadersUnloadShadowmap(shadowMap);
    SkiLuaSceneAttach(NULL, &scenes);
    SkiLuaShutdown(&luaVM);
    SkiDebugShutdown(&debugUI);
    SkiSceneShutdown(&scenes);
    SkiEntitiesSetDestroyCallback(&entities, NULL, NULL);
    SkiEntitiesShutdown(&entities);
    SkiPhysicsDestroy(physics);
    SkiTacticalShutdown(&tactical);
    SkiTerrainUnload(&terrain);
    SkiAssetsUnloadAll(&assets);
    SkiShadersUnload(&shaders);
    SkiUIClearCursor(&ui);
    CloseWindow();
    SkiAudioShutdown(&audio);

    return 0;
}