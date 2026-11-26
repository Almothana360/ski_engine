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

static void DrawStickGauge(Vector2 center, float radius, float deadzone, Vector2 value, const char *label) {
    DrawCircleV(center, radius, Fade(BLACK, 0.35f));
    DrawCircleLines((int)center.x, (int)center.y, radius, Fade(LIGHTGRAY, 0.65f));
    DrawCircleLines((int)center.x, (int)center.y, radius * deadzone, Fade(GOLD, 0.45f));

    // Crosshair
    DrawLine((int)(center.x - radius), (int)center.y, (int)(center.x + radius), (int)center.y, Fade(GRAY, 0.35f));
    DrawLine((int)center.x, (int)(center.y - radius), (int)center.x, (int)(center.y + radius), Fade(GRAY, 0.35f));

    // Live stick dot
    Vector2 dot = {
        center.x + value.x * (radius - 4.0f),
        center.y + value.y * (radius - 4.0f)
    };
    bool active = (fabsf(value.x) > 0.01f || fabsf(value.y) > 0.01f);
    DrawLineEx(center, dot, 2.0f, active ? SKYBLUE : DARKGRAY);
    DrawCircleV(dot, 5.0f, active ? GREEN : LIGHTGRAY);

    DrawText(label, (int)(center.x - radius), (int)(center.y + radius + 5), 12, LIGHTGRAY);
    DrawText(TextFormat("%.2f, %.2f", value.x, value.y),
             (int)(center.x - radius), (int)(center.y + radius + 19), 12, active ? RAYWHITE : GRAY);
}

static void DrawTriggerBar(int x, int y, int w, int h, float value, float threshold, const char *label) {
    DrawText(label, x, y + 1, 13, LIGHTGRAY);
    int barX = x + 28;
    int barW = w - 72;

    DrawRectangle(barX, y, barW, h, Fade(BLACK, 0.45f));
    Color fill = (value >= threshold) ? LIME : SKYBLUE;
    DrawRectangle(barX, y, (int)(barW * value), h, fill);

    // Threshold tick mark
    int tickX = barX + (int)(barW * threshold);
    DrawLine(tickX, y - 1, tickX, y + h + 1, GOLD);
    DrawRectangleLines(barX, y, barW, h, Fade(LIGHTGRAY, 0.5f));

    DrawText(TextFormat("%.2f", value), barX + barW + 6, y + 1, 13, RAYWHITE);
}

static void DrawInputTestHUD(const SkiInput *in) {
    const int x = 16;
    const int y = 16;
    const int w = 290;
    const int h = 236;

    DrawRectangleRounded((Rectangle){ (float)x, (float)y, (float)w, (float)h },
                         0.08f, 6, Fade((Color){ 16, 20, 34, 255 }, 0.84f));
    DrawRectangleRoundedLinesEx((Rectangle){ (float)x, (float)y, (float)w, (float)h },
                                0.08f, 6, 1.5f, Fade(SKYBLUE, 0.55f));

    // Header: connection & active device
    DrawText(in->gamepad_connected ? "PAD: CONNECTED" : "PAD: NONE",
             x + 12, y + 10, 14, in->gamepad_connected ? LIME : ORANGE);

    const char *dev = SkiInputGetActiveDeviceName(in);
    DrawText(TextFormat("ACTIVE: %s", dev),
             x + 148, y + 10, 13,
             (in->active_device == SKI_INPUT_DEVICE_GAMEPAD) ? SKYBLUE : GOLD);

    if (in->gamepad_connected) {
        DrawText(TextFormat("%.34s", in->gamepad_name), x + 12, y + 28, 12, GRAY);
    } else {
        DrawText("Connect controller or test WASD/Mouse", x + 12, y + 28, 12, GRAY);
    }

    // Stick gauges
    DrawStickGauge((Vector2){ (float)(x + 74),  (float)(y + 84) }, 34.0f, in->stick_deadzone, in->move_stick, "MOVE (L/WASD)");
    DrawStickGauge((Vector2){ (float)(x + 214), (float)(y + 84) }, 34.0f, in->stick_deadzone, in->aim_stick,  "AIM (R-STICK)");

    // Analog triggers
    DrawTriggerBar(x + 12, y + 158, w - 24, 14, in->left_trigger,  in->trigger_threshold, "LT");
    DrawTriggerBar(x + 12, y + 178, w - 24, 14, in->right_trigger, in->trigger_threshold, "RT");

    // Semantic action pills
    const char *acts[5] = { "fire", "alt_fire", "dash", "confirm", "pause" };
    const char *tags[5] = { "FIRE", "ALT",      "DASH", "OK",      "PAUSE" };
    int px = x + 12;
    int py = y + 202;
    for (int i = 0; i < 5; i++) {
        bool down = SkiInputIsActionDown(in, acts[i]);
        int pw = 50;
        DrawRectangleRounded((Rectangle){ (float)px, (float)py, (float)pw, 22.0f },
                             0.25f, 4, down ? LIME : Fade(DARKGRAY, 0.65f));
        DrawText(tags[i], px + 6, py + 5, 11, down ? BLACK : LIGHTGRAY);
        px += pw + 4;
    }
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

        SkiInput input = SkiInputInit(true);
        bool bindOk = SkiInputBindByName(&input, "level_up_reroll", "pad_y")
                   && SkiInputBindByName(&input, "level_up_reroll", "key_r");
        SkiInputUpdate(&input, 1.0f / 60.0f);
        printf("[Ski] Step 11 headless input check: actions=%d, custom_bind=%s, device=%s\n",
               input.action_count, bindOk ? "OK" : "FAIL", SkiInputGetActiveDeviceName(&input));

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
        bool followOk = (fabsf(baseC.target.x - 10.0f) < 0.01f && fabsf(baseC.target.z + 6.0f) < 0.01f);
        bool shakeOk  = (Vector3Distance(baseC.position, shakenC.position) > 0.001f);
        printf("[Ski] Step 12 headless camera check: mode=%s, follow=%s, shake=%s (pos=%.1f,%.1f,%.1f)\n",
               SkiCameraGetModeName(camCtrl.mode),
               followOk ? "OK" : "FAIL",
               shakeOk ? "OK" : "FAIL",
               baseC.position.x, baseC.position.y, baseC.position.z);

        SkiAudio audio = SkiAudioInit(&paths, true);
        SkiAudioSetMasterVolume(&audio, 0.8f);
        SkiAudioSetSfxVolume(&audio, 0.75f);
        SkiAudioUpdate(&audio, 1.0f / 60.0f);
        printf("[Ski] Step 13 headless audio check: device_ready=%s, master=%.2f, sfx=%.2f\n",
               audio.device_ready ? "YES" : "NO(expected)", audio.master_volume, audio.sfx_volume);
        SkiAudioShutdown(&audio);

        SkiStorage storage = SkiStorageInit(&paths);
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
        printf("[Ski] Step 14 headless storage check: sandbox=%s, json_roundtrip=%s, delete=%s\n",
               blockedTraversal ? "OK" : "FAIL",
               (savedOk && loadedOk) ? "OK" : "FAIL",
               deletedOk ? "OK" : "FAIL");

        SkiEntitiesShutdown(&entities);
        return 0;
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

    // Built-in fallback scene (Lua game runner attaches in Milestone 6)
    SkiNoGameScene noGame = SkiNoGameInit(&shaders, defaultShader, &env, &particles, false);

    int screenshotIndex = 1;
    char statusMsg[96] = { 0 };
    float statusTimer  = 0.0f;

    bool showInputTest = true;

    while (!WindowShouldClose()) {
        float dt = GetFrameTime();
        if (dt > 0.1f) dt = 0.1f;
        if (statusTimer > 0.0f) statusTimer -= dt;

        // Input catching
        SkiInputUpdate(&input, dt);

        if (IsKeyPressed(KEY_F2)) showInputTest = !showInputTest;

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
            if (showInputTest) {
                DrawInputTestHUD(&input);
            }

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
