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
#include <stdio.h>
#include <stdlib.h>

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
        printf("[Ski] Headless mode: %s\n", paths.status_reason);
        if (!paths.has_game) {
            printf("[Ski] Pass a valid game folder containing %s to run headless.\n", paths.entry_script);
        }
        // In headless branch (optional verification):
        SkiAssetCache assets = SkiAssetsInit(&paths, NULL, (Shader){ 0 }, true);
        SkiAssetId p1 = SkiAssetsLoadPrimitive(&assets,
            (SkiPrimitiveDesc){ .shape = SKI_PRIM_SPHERE, .a = 1.0f, .seg_a = 16, .seg_b = 16 },
            (SkiModelLoadOpts){ .scope = SKI_ASSET_SCOPE_SCENE, .build_outline = true });
        SkiAssetId p2 = SkiAssetsLoadPrimitive(&assets,
            (SkiPrimitiveDesc){ .shape = SKI_PRIM_SPHERE, .a = 1.0f, .seg_a = 16, .seg_b = 16 },
            (SkiModelLoadOpts){ .scope = SKI_ASSET_SCOPE_SCENE, .build_outline = true });
        SkiAssetsUnloadScope(&assets, SKI_ASSET_SCOPE_SCENE);
        printf("[Ski] Step 7 headless asset check: dedup=%s, scoped_unload=%s\n",
               SKI_HANDLE_EQ(p1, p2) ? "OK" : "FAIL",
               !SkiAssetsIsValid(&assets, p1) ? "OK" : "FAIL");
        SkiAssetsUnloadAll(&assets);

        SkiTerrain terrain = SkiTerrainInit(&paths, NULL, (Shader){ 0 }, true);
        SkiTerrainCreateProceduralHills(&terrain, 64, 120.0f, 8.0f, 120.0f, 0.0f, GREEN);
        Ray testRay = { .position = { 18.0f, 30.0f, 12.0f }, .direction = { 0.0f, -1.0f, 0.0f } };
        Vector3 hit = { 0 }, nrm = { 0 };
        bool hitOk = SkiTerrainRaycast(&terrain, testRay, 60.0f, &hit, &nrm);
        float hSample = SkiTerrainGetHeight(&terrain, 18.0f, 12.0f);
        printf("[Ski] Step 8 headless terrain check: hit=%s, y=%.3f (sample=%.3f), ny=%.3f\n",
               hitOk ? "OK" : "FAIL", hit.y, hSample, nrm.y);
        SkiTerrainUnload(&terrain);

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
        printf("[Ski] Step 9 headless entity check: deferred=%s, gen_bump=%s, persist=%s (active=%d)\n",
               invalidAfterQueue ? "OK" : "FAIL",
               (SkiHandleIndex(e1.raw) == SkiHandleIndex(e3.raw) && SkiHandleGen(e3.raw) == 2) ? "OK" : "FAIL",
               (SkiEntitiesIsValid(&entities, e2) && !SkiEntitiesIsValid(&entities, e3)) ? "OK" : "FAIL",
               entities.active_count);
        SkiEntitiesShutdown(&entities);

        SkiSceneManager scenes = SkiSceneInit((SkiSceneCleanupTargets){
    .entities  = &entities,
    .assets    = &assets,
    .terrain   = &terrain,
    .particles = NULL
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

        printf("[Ski] Step 10 headless scene check: active=%s, pause_overlay=%s, resume=%s, cleaned_entities=%d\n",
               SkiSceneGetActiveName(&scenes),
               pausedByOverlay ? "OK" : "FAIL",
               resumedAfterPop ? "OK" : "FAIL",
               entities.active_count);
        SkiSceneShutdown(&scenes);
        return 0;
    }

    SetConfigFlags(SkiConfigBuildWindowFlags(&cfg));
    InitWindow(cfg.window_width, cfg.window_height, cfg.title);
    if (cfg.target_fps > 0) SetTargetFPS(cfg.target_fps);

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
    SkiEnv env = SkiEnvInit(&shaders, defaultShader, false);
    SkiParticleSystem particles = SkiParticlesInit(&shaders, defaultShader, false);
    RenderTexture2D shadowMap = SkiShadersLoadShadowmap(cfg.shadow_resolution, cfg.shadow_resolution);
    SkiSceneManager scenes = SkiSceneInit((SkiSceneCleanupTargets){
    .entities  = &entities,
    .assets    = &assets,
    .terrain   = &terrain,
    .particles = &particles
});

    // Built-in fallback scene (Lua game runner attaches in Milestone 6)
    SkiNoGameScene noGame = SkiNoGameInit(&shaders, defaultShader, &env, &particles, false);

    int screenshotIndex = 1;
    char statusMsg[96] = { 0 };
    float statusTimer  = 0.0f;

    while (!WindowShouldClose()) {
        float dt = GetFrameTime();
        if (dt > 0.1f) dt = 0.1f;
        if (statusTimer > 0.0f) statusTimer -= dt;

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

        BeginDrawing();
            ClearBackground(SkiEnvGetClearColor(&env));
            SkiEnvPushUniforms(&env, &shaders, renderCam.position, lightVP);

            BeginMode3D(renderCam);
                SkiEnvDrawSkyDome(&env, renderCam.position);
                SkiShadersBindExtraTextures(shadowMap, env.toon_ramp);

                SkiNoGameDrawMainPass(&noGame, &shaders, &env);
                SkiParticlesDrawToon(&particles, &shaders);
                SkiParticlesDrawUnlit(&particles, &env);
            EndMode3D();

            SkiShadersUnbindExtraTextures();
            SkiParticlesDrawSpeedLines2D(&particles, &env, GetScreenWidth(), GetScreenHeight());
            SkiNoGameDrawHUD(&noGame, &paths, &env, &particles);

            if (captureScreenshot) {
                char filename[64];
                do {
                    snprintf(filename, sizeof(filename), "screenshot_%03d.png", screenshotIndex++);
                } while (FileExists(filename));

                TakeScreenshot(filename);
                // TODO(SFX): Play subtle camera shutter click SFX here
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
    SkiSceneShutdown(&scenes);
    SkiEntitiesShutdown(&entities);
    SkiTerrainUnload(&terrain);
    SkiAssetsUnloadAll(&assets);
    SkiShadersUnload(&shaders);
    CloseWindow();

    return 0;
}