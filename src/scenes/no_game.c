#include "scenes/no_game.h"
#include "raymath.h"
#include "rlgl.h"
#include <math.h>
#include <stdio.h>

static void DrawShowcaseMeshes(const Model *models, float spinTime, bool isOutlinePass) {
    // [1] Sphere
    DrawModel(models[1], (Vector3){ 0.0f, 1.2f, 0.0f }, 1.0f, (Color){ 232, 72, 68, 255 });

    // [2] Torus
    DrawModelEx(models[2], (Vector3){ -3.8f, 1.6f, 0.5f },
                (Vector3){ 1.0f, 0.5f, 0.0f }, spinTime * 40.0f,
                (Vector3){ 1.0f, 1.0f, 1.0f }, (Color){ 245, 198, 56, 255 });

    // [3] Textured Cube (WHITE tint for full albedo texture; blue tint for harmonized outline ink)
    Color cubeColor = isOutlinePass ? (Color){ 68, 142, 235, 255 } : WHITE;
    DrawModelEx(models[3], (Vector3){ 3.8f, 1.6f, 0.5f },
                (Vector3){ 0.4f, 1.0f, 0.2f }, spinTime * 35.0f,
                (Vector3){ 1.0f, 1.0f, 1.0f }, cubeColor);

    // [4] Cylinder (chimney for continuous smoke emitter)
    DrawModel(models[4], (Vector3){ -2.6f, 0.0f, -3.4f }, 1.0f, (Color){ 58, 192, 170, 255 });

    // [5] Cone
    DrawModel(models[5], (Vector3){ 2.6f, 0.0f, -3.4f }, 1.0f, (Color){ 242, 128, 62, 255 });

    // [6] Trefoil Knot
    DrawModelEx(models[6], (Vector3){ 0.0f, 1.7f, 3.6f },
                (Vector3){ 0.0f, 1.0f, 0.0f }, spinTime * 30.0f,
                (Vector3){ 1.0f, 1.0f, 1.0f }, (Color){ 162, 92, 224, 255 });
}

SkiNoGameScene SkiNoGameInit(const SkiShaderBundle *shaders, Shader defaultShader,
                             SkiEnv *env, SkiParticleSystem *particles, bool headless) {
    SkiNoGameScene scene = { 0 };
    scene.headless       = headless;
    scene.default_shader = defaultShader;
    scene.spin_objects   = true;
    scene.show_hud       = true;
    scene.active_preset  = SKI_ENV_DAY;

    scene.camera = (Camera3D){
        .position   = { 9.5f, 6.2f, 10.5f },
        .target     = { 0.0f, 1.2f, 0.0f },
        .up         = { 0.0f, 1.0f, 0.0f },
        .fovy       = 45.0f,
        .projection = CAMERA_PERSPECTIVE
    };

    if (env) {
        SkiEnvApplyPreset(env, SKI_ENV_DAY);
        env->sun_orbit = true;
        env->sun_orbit_speed = 0.40f;
        env->style_mode = SKI_STYLE_COMIC_HATCH;
        env->outlines_enabled = true;
    }

    if (particles) {
        SkiParticlesClear(particles);
        SkiParticlesSetSmokeEmitter(particles, true, (Vector3){ -2.6f, 2.50f, -3.4f });
        SkiParticlesSetWind(particles, true, (Vector3){ 1.0f, 0.0f, 0.35f }, 3.6f);
        SkiParticlesPrewarmLeaves(particles, (Vector3){ 0.0f, 0.0f, 0.0f }, 22);
    }

    if (headless) {
        return scene;
    }

    scene.models[0] = LoadModelFromMesh(GenMeshPlane(140.0f, 140.0f, 1, 1));
    scene.models[1] = LoadModelFromMesh(GenMeshSphere(1.2f, 48, 48));
    scene.models[2] = LoadModelFromMesh(GenMeshTorus(0.35f, 1.8f, 20, 40));
    scene.models[3] = LoadModelFromMesh(GenMeshCube(1.7f, 1.7f, 1.7f));
    scene.models[4] = LoadModelFromMesh(GenMeshCylinder(0.85f, 2.4f, 32));
    scene.models[5] = LoadModelFromMesh(GenMeshCone(1.1f, 2.5f, 32));
    scene.models[6] = LoadModelFromMesh(GenMeshKnot(0.8f, 1.8f, 20, 128));

    // Procedural checkerboard albedo texture on the cube to verify texture0 + toon shading
    Image checkedImg = GenImageChecked(256, 256, 32, 32,
                                       (Color){ 245, 198, 56, 255 },
                                       (Color){ 68, 142, 235, 255 });
    scene.checker_tex = LoadTextureFromImage(checkedImg);
    UnloadImage(checkedImg);
    SetTextureFilter(scene.checker_tex, TEXTURE_FILTER_BILINEAR);
    scene.models[3].materials[0].maps[MATERIAL_MAP_DIFFUSE].texture = scene.checker_tex;

    for (int i = 1; i < SKI_NOGAME_MODEL_COUNT; i++) {
        scene.outline_models[i] = SkiShadersCreateSmoothOutlineModel(scene.models[i].meshes[0]);
    }

    scene.loaded = true;
    SkiNoGameBindShaders(&scene, shaders);
    return scene;
}

void SkiNoGameBindShaders(SkiNoGameScene *scene, const SkiShaderBundle *shaders) {
    if (!scene || !scene->loaded || !shaders || !shaders->loaded) return;

    scene->models[0].materials[0].shader = shaders->toon;
    for (int i = 1; i < SKI_NOGAME_MODEL_COUNT; i++) {
        scene->models[i].materials[0].shader = shaders->toon;
        scene->outline_models[i].materials[0].shader = shaders->outline;
    }
}

void SkiNoGameUpdate(SkiNoGameScene *scene, SkiEnv *env, SkiParticleSystem *particles, float dt) {
    if (!scene || scene->headless) return;

    // Scene & Environment toggles
    if (IsKeyPressed(KEY_H))     scene->show_hud = !scene->show_hud;
    if (IsKeyPressed(KEY_R))     scene->spin_objects = !scene->spin_objects;
    if (IsKeyPressed(KEY_SPACE) && env) env->sun_orbit = !env->sun_orbit;
    if (IsKeyPressed(KEY_O) && env)     env->outlines_enabled = !env->outlines_enabled;
    if (IsKeyPressed(KEY_T) && env)     SkiEnvSetStyleMode(env, env->style_mode + 1);
    if (IsKeyPressed(KEY_F) && env)     SkiEnvSetFog(env, !env->fog_enabled, env->fog_start, env->fog_density);
    if (IsKeyPressed(KEY_G) && env)     SkiEnvSetClouds(env, !env->clouds_enabled);

    if (IsKeyPressed(KEY_SEVEN) && env) { scene->active_preset = SKI_ENV_DAY;    SkiEnvApplyPreset(env, SKI_ENV_DAY); }
    if (IsKeyPressed(KEY_EIGHT) && env) { scene->active_preset = SKI_ENV_SUNSET; SkiEnvApplyPreset(env, SKI_ENV_SUNSET); }
    if (IsKeyPressed(KEY_NINE)  && env) { scene->active_preset = SKI_ENV_NIGHT;  SkiEnvApplyPreset(env, SKI_ENV_NIGHT); }

    if (IsKeyPressed(KEY_C)) {
        scene->free_camera = !scene->free_camera;
        if (scene->free_camera) DisableCursor();
        else EnableCursor();
    }

    // VFX triggers (Keyboard 1-6 + basic Gamepad face buttons preview)
    bool pad = IsGamepadAvailable(0);
    if (particles) {
        if (IsKeyPressed(KEY_ONE)) {
            SkiParticlesSetSmokeEmitter(particles, !particles->smoke_emitter_enabled, particles->smoke_origin);
            if (particles->smoke_emitter_enabled) {
                SkiParticlesSpawnSmoke(particles, particles->smoke_origin, 1.25f, (Color){ 214, 218, 226, 255 });
            }
        }
        if (IsKeyPressed(KEY_TWO) || (pad && IsGamepadButtonPressed(0, GAMEPAD_BUTTON_RIGHT_FACE_DOWN))) {
            SkiParticlesSpawnSmallExplosion(particles, (Vector3){ 1.9f, 0.35f, 1.9f });
        }
        if (IsKeyPressed(KEY_THREE) || (pad && IsGamepadButtonPressed(0, GAMEPAD_BUTTON_RIGHT_FACE_LEFT))) {
            SkiParticlesSpawnMuzzleFlash(particles, (Vector3){ 1.35f, 1.35f, 0.45f }, (Vector3){ 0.88f, 0.08f, 0.46f });
        }
        if (IsKeyPressed(KEY_FOUR) || (pad && IsGamepadButtonPressed(0, GAMEPAD_BUTTON_RIGHT_FACE_UP))) {
            SkiParticlesSpawnBigExplosion(particles, (Vector3){ 0.0f, 0.20f, 1.6f });
        }
        if (IsKeyPressed(KEY_FIVE) || (pad && IsGamepadButtonPressed(0, GAMEPAD_BUTTON_RIGHT_FACE_RIGHT))) {
            SkiParticlesSetSpeedLines(particles, !particles->speed_lines_manual);
        }
        if (IsKeyPressed(KEY_SIX)) {
            SkiParticlesSetWind(particles, !particles->wind_enabled, particles->wind_direction, particles->wind_strength);
        }
    }

    if (pad && env) {
        if (IsGamepadButtonPressed(0, GAMEPAD_BUTTON_RIGHT_TRIGGER_1)) {
            scene->active_preset = (scene->active_preset + 1) % 3;
            SkiEnvApplyPreset(env, (SkiEnvPreset)scene->active_preset);
        }
        if (IsGamepadButtonPressed(0, GAMEPAD_BUTTON_LEFT_TRIGGER_1)) {
            SkiEnvSetStyleMode(env, env->style_mode + 1);
        }
    }

    if (scene->spin_objects) scene->spin_time += dt;
    if (env) SkiEnvUpdate(env, dt);

    // Camera movement (+ Shift+W boost in Free mode for auto speed lines)
    Vector3 prevCamPos = scene->camera.position;
    UpdateCamera(&scene->camera, scene->free_camera ? CAMERA_FREE : CAMERA_ORBITAL);
    if (scene->free_camera && IsKeyDown(KEY_LEFT_SHIFT) && IsKeyDown(KEY_W)) {
        Vector3 fwd = Vector3Normalize(Vector3Subtract(scene->camera.target, scene->camera.position));
        Vector3 boost = Vector3Scale(fwd, 15.0f * dt);
        scene->camera.position = Vector3Add(scene->camera.position, boost);
        scene->camera.target   = Vector3Add(scene->camera.target, boost);
    }

    float camSpeed = (scene->free_camera && dt > 0.0001f)
        ? (Vector3Distance(scene->camera.position, prevCamPos) / dt)
        : 0.0f;

    if (particles) {
        SkiParticlesUpdate(particles, dt, (Vector3){ 0.0f, 0.0f, 0.0f }, camSpeed);
    }
}

Camera3D SkiNoGameGetRenderCamera(const SkiNoGameScene *scene, const SkiParticleSystem *particles) {
    if (!scene) return (Camera3D){ 0 };
    return SkiParticlesApplyCameraShake(particles, scene->camera);
}

Vector3 SkiNoGameGetShadowFocus(const SkiNoGameScene *scene) {
    if (!scene) return (Vector3){ 0.0f, 0.0f, 0.0f };
    return (Vector3){
        Clamp(scene->camera.target.x, -6.0f, 6.0f),
        0.0f,
        Clamp(scene->camera.target.z, -6.0f, 6.0f)
    };
}

void SkiNoGameDrawShadowPass(SkiNoGameScene *scene, const SkiShaderBundle *shaders) {
    if (!scene || !scene->loaded || !shaders || !shaders->loaded) return;

    for (int i = 1; i < SKI_NOGAME_MODEL_COUNT; i++) {
        scene->models[i].materials[0].shader = shaders->shadowDepth;
    }
    DrawShowcaseMeshes(scene->models, scene->spin_time, false);
}

void SkiNoGameDrawMainPass(SkiNoGameScene *scene, const SkiShaderBundle *shaders, const SkiEnv *env) {
    if (!scene || !scene->loaded || !shaders || !shaders->loaded) return;

    for (int i = 1; i < SKI_NOGAME_MODEL_COUNT; i++) {
        scene->models[i].materials[0].shader = shaders->toon;
    }

    // 1. Procedural two-tone meadow ground
    SkiShadersSetMaterialFinish(shaders, 0.0f, 1.0f, 0.0f, 1);
    DrawModel(scene->models[0], (Vector3){ 0.0f, 0.0f, 0.0f }, 1.0f, (Color){ 118, 188, 96, 255 });

    // 2. Six showcase geometries
    SkiShadersSetMaterialFinish(shaders, 0.24f, 96.0f, 0.22f, 0);
    DrawShowcaseMeshes(scene->models, scene->spin_time, false);

    // 3. Watertight inverted-hull ink outlines
    if (!env || env->outlines_enabled) {
        rlDrawRenderBatchActive();
        rlSetCullFace(RL_CULL_FACE_FRONT);
        DrawShowcaseMeshes(scene->outline_models, scene->spin_time, true);
        rlDrawRenderBatchActive();
        rlSetCullFace(RL_CULL_FACE_BACK);
    }
}

void SkiNoGameDrawHUD(const SkiNoGameScene *scene, const SkiPaths *paths,
                      const SkiEnv *env, const SkiParticleSystem *particles) {
    if (!scene || scene->headless) return;

    int sw = GetScreenWidth();
    int sh = GetScreenHeight();
    float s = Clamp((float)sh / 720.0f, 0.75f, 2.5f);

    // Centered top title banner (always scaled smoothly with screen height)
    int bannerW = (int)(560.0f * s);
    int bannerH = (int)(92.0f * s);
    int bannerX = (sw - bannerW) / 2;
    int bannerY = (int)(16.0f * s);

    DrawRectangleRounded((Rectangle){ (float)bannerX, (float)bannerY, (float)bannerW, (float)bannerH },
                         0.16f, 8, Fade((Color){ 18, 24, 40, 255 }, 0.80f));
    DrawRectangleRoundedLinesEx((Rectangle){ (float)bannerX, (float)bannerY, (float)bannerW, (float)bannerH },
                                0.16f, 8, fmaxf(1.5f, 2.0f * s), Fade(SKYBLUE, 0.65f));

    const char *titleText = "SKI ENGINE  -  NO GAME LOADED";
    int titleSize = (int)(22.0f * s);
    int titleW = MeasureText(titleText, titleSize);
    DrawText(titleText, (sw - titleW) / 2, bannerY + (int)(12.0f * s), titleSize, RAYWHITE);

    const char *reasonText = (paths && paths->status_reason[0] != '\0')
        ? paths->status_reason
        : "No game folder provided";
    int subSize = (int)(15.0f * s);
    int reasonW = MeasureText(reasonText, subSize);
    DrawText(reasonText, (sw - reasonW) / 2, bannerY + (int)(41.0f * s), subSize, GOLD);

    const char *hintText = "Drop a game folder onto ski.exe  or  run: ski.exe <game_folder>";
    int hintSize = (int)(14.0f * s);
    int hintW = MeasureText(hintText, hintSize);
    DrawText(hintText, (sw - hintW) / 2, bannerY + (int)(64.0f * s), hintSize, LIGHTGRAY);

    // Compact FPS badge in top-right
    DrawFPS(sw - (int)(96.0f * s), (int)(16.0f * s));

    if (!scene->show_hud) {
        const char *showHint = "H: Show Controls";
        DrawText(showHint, (int)(16.0f * s), sh - (int)(28.0f * s), (int)(15.0f * s), Fade(RAYWHITE, 0.85f));
        return;
    }

    const char *presetNames[3] = { "DAY", "SUNSET", "NIGHT" };
    const char *styleNames[3]  = { "CLEAN CEL", "COMIC HATCH", "HALFTONE" };

    int pad    = (int)(14.0f * s);
    int fontSz = (int)(15.0f * s);
    int lineH  = (int)(22.0f * s);

    // Bottom-left: Scene & Environment Controls
    int leftW = (int)(355.0f * s);
    int leftH = (int)(152.0f * s);
    int leftX = pad;
    int leftY = sh - leftH - pad;

    DrawRectangleRounded((Rectangle){ (float)leftX, (float)leftY, (float)leftW, (float)leftH },
                         0.12f, 6, Fade(RAYWHITE, 0.82f));
    DrawText(TextFormat("7/8/9: Env [%s] | SPACE: Sun | R: Spin", presetNames[scene->active_preset]),
             leftX + (int)(12.0f * s), leftY + (int)(10.0f * s), fontSz, DARKGRAY);
    DrawText(TextFormat("T: Style [%s] | O: Outlines [%s]",
                        env ? styleNames[env->style_mode] : "-",
                        (env && env->outlines_enabled) ? "ON" : "OFF"),
             leftX + (int)(12.0f * s), leftY + (int)(10.0f * s) + lineH, fontSz, DARKGRAY);
    DrawText(TextFormat("F: Fog [%s] | G: Clouds [%s]",
                        (env && env->fog_enabled) ? "ON" : "OFF",
                        (env && env->clouds_enabled) ? "ON" : "OFF"),
             leftX + (int)(12.0f * s), leftY + (int)(10.0f * s) + lineH * 2, fontSz, DARKGRAY);
    DrawText(scene->free_camera ? "C: Camera [FREE - WASD/Shift+W]" : "C: Camera [ORBITAL]",
             leftX + (int)(12.0f * s), leftY + (int)(10.0f * s) + lineH * 3, fontSz, DARKGRAY);
    DrawText("F1: Screenshot | F5: Reload Shaders | H: Hide HUD",
             leftX + (int)(12.0f * s), leftY + (int)(10.0f * s) + lineH * 4, fontSz, DARKBLUE);
    DrawText(TextFormat("Particles: %d / %d  %s",
                        particles ? particles->active_count : 0,
                        SKI_MAX_PARTICLES,
                        IsGamepadAvailable(0) ? "| Gamepad Ready" : ""),
             leftX + (int)(12.0f * s), leftY + (int)(10.0f * s) + lineH * 5, fontSz, (Color){ 32, 92, 54, 255 });

    // Bottom-right: VFX Triggers
    int rightW = (int)(265.0f * s);
    int rightH = (int)(152.0f * s);
    int rightX = sw - rightW - pad;
    int rightY = sh - rightH - pad;

    DrawRectangleRounded((Rectangle){ (float)rightX, (float)rightY, (float)rightW, (float)rightH },
                         0.12f, 6, Fade(RAYWHITE, 0.82f));
    DrawText(TextFormat("1: Smoke [%s]", (particles && particles->smoke_emitter_enabled) ? "ON" : "OFF"),
             rightX + (int)(12.0f * s), rightY + (int)(10.0f * s), fontSz, DARKGRAY);
    DrawText("2 / A: Small Explosion",
             rightX + (int)(12.0f * s), rightY + (int)(10.0f * s) + lineH, fontSz, DARKGRAY);
    DrawText("3 / X: Muzzle Flash",
             rightX + (int)(12.0f * s), rightY + (int)(10.0f * s) + lineH * 2, fontSz, DARKGRAY);
    DrawText("4 / Y: Big Explosion",
             rightX + (int)(12.0f * s), rightY + (int)(10.0f * s) + lineH * 3, fontSz, DARKGRAY);
    DrawText(TextFormat("5 / B: Speed Lines [%s]", (particles && particles->speed_lines_manual) ? "ON" : "OFF"),
             rightX + (int)(12.0f * s), rightY + (int)(10.0f * s) + lineH * 4, fontSz, DARKGRAY);
    DrawText(TextFormat("6: Wind Breeze [%s]", (particles && particles->wind_enabled) ? "ON" : "OFF"),
             rightX + (int)(12.0f * s), rightY + (int)(10.0f * s) + lineH * 5, fontSz, DARKGRAY);
}

void SkiNoGameUnload(SkiNoGameScene *scene) {
    if (!scene || !scene->loaded) return;

    // Restore default diffuse texture on the cube before unloading
    scene->models[3].materials[0].maps[MATERIAL_MAP_DIFFUSE].texture.id = rlGetTextureIdDefault();

    for (int i = 0; i < SKI_NOGAME_MODEL_COUNT; i++) {
        if (scene->models[i].meshCount > 0) {
            scene->models[i].materials[0].shader = scene->default_shader;
            UnloadModel(scene->models[i]);
        }
    }
    for (int i = 1; i < SKI_NOGAME_MODEL_COUNT; i++) {
        if (scene->outline_models[i].meshCount > 0) {
            scene->outline_models[i].materials[0].shader = scene->default_shader;
            UnloadModel(scene->outline_models[i]);
        }
    }

    if (scene->checker_tex.id != 0) {
        UnloadTexture(scene->checker_tex);
        scene->checker_tex.id = 0;
    }

    scene->loaded = false;
}