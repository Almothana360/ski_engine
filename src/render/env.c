#include "render/env.h"
#include "raymath.h"
#include "rlgl.h"
#include <math.h>
#include <string.h>

static unsigned char EnvFloatToByte(float v) {
    return (unsigned char)Clamp(v * 255.0f + 0.5f, 0.0f, 255.0f);
}

static void RecomputeSunDirFromAngles(SkiEnv *env) {
    float elev = Clamp(env->sun_elevation, 0.12f, 1.48f);
    env->sun_elevation = elev;
    float cosE = cosf(elev);
    env->sun_dir = (Vector3){
        cosE * cosf(env->sun_azimuth),
        sinf(elev),
        cosE * sinf(env->sun_azimuth)
    };
}

SkiEnv SkiEnvInit(const SkiShaderBundle *shaders, Shader defaultShader, bool headless) {
    SkiEnv env = { 0 };
    env.headless            = headless;
    env.default_shader      = defaultShader;
    env.sun_orbit           = false;
    env.sun_orbit_speed     = 0.35f;
    env.outlines_enabled    = true;
    env.outline_width       = 0.0038f;
    env.style_mode          = SKI_STYLE_COMIC_HATCH;
    env.shadow_frustum_size = 26.0f;
    env.shadow_distance     = 24.0f;
    env.shadow_near         = 2.0f;
    env.shadow_far          = 60.0f;

    SkiEnvApplyPreset(&env, SKI_ENV_DAY);

    if (!headless) {
        env.toon_ramp  = SkiShadersCreateToonRamp(env.ramp_bands);
        env.ramp_dirty = false;
        env.sky_model  = LoadModelFromMesh(GenMeshSphere(1.0f, 32, 24));
        if (shaders && shaders->loaded) {
            env.sky_model.materials[0].shader = shaders->sky;
        }
    }

    return env;
}

void SkiEnvBindShaders(SkiEnv *env, const SkiShaderBundle *shaders) {
    if (!env || env->headless || !shaders || !shaders->loaded) return;
    env->sky_model.materials[0].shader = shaders->sky;
}

void SkiEnvUnload(SkiEnv *env) {
    if (!env || env->headless) return;
    if (env->sky_model.meshCount > 0) {
        env->sky_model.materials[0].shader = env->default_shader;
        UnloadModel(env->sky_model);
    }
    if (env->toon_ramp.id != 0) {
        UnloadTexture(env->toon_ramp);
        env->toon_ramp.id = 0;
    }
}

void SkiEnvApplyPreset(SkiEnv *env, SkiEnvPreset preset) {
    if (!env) return;

    if (preset == SKI_ENV_DAY) {
        SkiEnvSetSunAngles(env, 0.65f, 0.84f);
        env->sun_color           = (Vector3){ 1.06f, 1.02f, 0.92f };
        env->horizon_color       = (Vector3){ 0.76f, 0.90f, 0.98f };
        env->mid_sky_color       = (Vector3){ 0.44f, 0.76f, 0.96f };
        env->zenith_color        = (Vector3){ 0.19f, 0.50f, 0.87f };
        env->ground_bounce_color = (Vector3){ 0.32f, 0.58f, 0.28f };
        env->outline_color       = (Vector3){ 0.08f, 0.09f, 0.15f };
        env->fog_enabled         = true;
        env->fog_start           = 22.0f;
        env->fog_density         = 0.032f;
        env->clouds_enabled      = true;

        const Vector4 bands[4] = {
            { 0.36f, 0.46f, 0.72f, 0.00f }, // Cool sky-indigo shadow
            { 0.65f, 0.60f, 0.72f, 0.36f }, // Hue-shifted terminator bridge
            { 0.85f, 0.82f, 0.76f, 0.72f }, // Warm daylight midtone
            { 1.00f, 0.96f, 0.86f, 1.00f }  // Sunlit highlight peak
        };
        SkiEnvSetToonRamp(env, bands);
    } else if (preset == SKI_ENV_SUNSET) {
        SkiEnvSetSunAngles(env, 2.35f, 0.34f);
        env->sun_color           = (Vector3){ 1.12f, 0.72f, 0.46f };
        env->horizon_color       = (Vector3){ 0.98f, 0.66f, 0.48f };
        env->mid_sky_color       = (Vector3){ 0.78f, 0.44f, 0.56f };
        env->zenith_color        = (Vector3){ 0.24f, 0.24f, 0.48f };
        env->ground_bounce_color = (Vector3){ 0.52f, 0.36f, 0.24f };
        env->outline_color       = (Vector3){ 0.15f, 0.07f, 0.14f };
        env->fog_enabled         = true;
        env->fog_start           = 16.0f;
        env->fog_density         = 0.042f;
        env->clouds_enabled      = true;

        const Vector4 bands[4] = {
            { 0.28f, 0.24f, 0.46f, 0.00f }, // Deep plum shadow
            { 0.62f, 0.38f, 0.48f, 0.36f }, // Warm magenta terminator
            { 0.92f, 0.60f, 0.42f, 0.72f }, // Amber midtone
            { 1.00f, 0.84f, 0.62f, 1.00f }  // Golden hour highlight
        };
        SkiEnvSetToonRamp(env, bands);
    } else { // SKI_ENV_NIGHT
        SkiEnvSetSunAngles(env, 4.10f, 0.78f);
        env->sun_color           = (Vector3){ 0.68f, 0.80f, 1.02f };
        env->horizon_color       = (Vector3){ 0.12f, 0.18f, 0.30f };
        env->mid_sky_color       = (Vector3){ 0.07f, 0.11f, 0.22f };
        env->zenith_color        = (Vector3){ 0.03f, 0.05f, 0.12f };
        env->ground_bounce_color = (Vector3){ 0.10f, 0.18f, 0.24f };
        env->outline_color       = (Vector3){ 0.03f, 0.04f, 0.09f };
        env->fog_enabled         = true;
        env->fog_start           = 14.0f;
        env->fog_density         = 0.048f;
        env->clouds_enabled      = true;

        const Vector4 bands[4] = {
            { 0.10f, 0.14f, 0.28f, 0.00f }, // Deep midnight shadow
            { 0.22f, 0.30f, 0.48f, 0.36f }, // Cool slate terminator
            { 0.42f, 0.54f, 0.74f, 0.72f }, // Moonlit midtone
            { 0.66f, 0.78f, 0.96f, 1.00f }  // Crisp silver moonlight
        };
        SkiEnvSetToonRamp(env, bands);
    }
}

void SkiEnvSetSunDirection(SkiEnv *env, Vector3 dir) {
    if (!env) return;
    if (Vector3LengthSqr(dir) < 1e-6f) return;

    Vector3 n = Vector3Normalize(dir);
    env->sun_azimuth   = atan2f(n.z, n.x);
    env->sun_elevation = asinf(Clamp(n.y, 0.12f, 0.996f));
    RecomputeSunDirFromAngles(env);
}

void SkiEnvSetSunAngles(SkiEnv *env, float azimuthRad, float elevationRad) {
    if (!env) return;
    env->sun_azimuth   = azimuthRad;
    env->sun_elevation = elevationRad;
    RecomputeSunDirFromAngles(env);
}

void SkiEnvSetSunColor(SkiEnv *env, Vector3 rgb) {
    if (!env) return;
    env->sun_color = rgb;
}

void SkiEnvSetSkyColors(SkiEnv *env, Vector3 horizon, Vector3 mid, Vector3 zenith) {
    if (!env) return;
    env->horizon_color = horizon;
    env->mid_sky_color = mid;
    env->zenith_color  = zenith;
}

void SkiEnvSetGroundBounce(SkiEnv *env, Vector3 rgb) {
    if (!env) return;
    env->ground_bounce_color = rgb;
}

void SkiEnvSetFog(SkiEnv *env, bool enabled, float start, float density) {
    if (!env) return;
    env->fog_enabled = enabled;
    env->fog_start   = fmaxf(0.0f, start);
    env->fog_density = fmaxf(0.0f, density);
}

void SkiEnvSetClouds(SkiEnv *env, bool enabled) {
    if (!env) return;
    env->clouds_enabled = enabled;
}

void SkiEnvSetOutline(SkiEnv *env, bool enabled, float width, Vector3 color) {
    if (!env) return;
    env->outlines_enabled = enabled;
    env->outline_width    = Clamp(width, 0.0005f, 0.03f);
    env->outline_color    = color;
}

void SkiEnvSetStyleMode(SkiEnv *env, int styleMode) {
    if (!env) return;
    if (styleMode < 0) styleMode = 0;
    env->style_mode = styleMode % 3;
}

void SkiEnvSetToonRamp(SkiEnv *env, const Vector4 bands[4]) {
    if (!env || !bands) return;
    memcpy(env->ramp_bands, bands, sizeof(env->ramp_bands));
    env->ramp_dirty = true;
}

void SkiEnvClearPointLights(SkiEnv *env) {
    if (!env) return;
    env->point_light_count = 0;
}

bool SkiEnvAddPointLight(SkiEnv *env, Vector3 pos, Vector3 color, float radius, float intensity) {
    if (!env || env->point_light_count >= SKI_MAX_POINT_LIGHTS) return false;
    if (radius <= 0.01f || intensity <= 0.001f) return false;

    SkiPointLight *pl = &env->point_lights[env->point_light_count++];
    pl->position  = pos;
    pl->radius    = radius;
    pl->color     = color;
    pl->intensity = Clamp(intensity, 0.0f, 8.0f);
    return true;
}

void SkiEnvUpdate(SkiEnv *env, float dt) {
    if (!env) return;
    env->time += dt;

    if (env->sun_orbit) {
        env->sun_azimuth += dt * env->sun_orbit_speed;
        RecomputeSunDirFromAngles(env);
    }

    if (!env->headless && env->ramp_dirty && env->toon_ramp.id != 0) {
        SkiShadersUpdateToonRamp(env->toon_ramp, env->ramp_bands);
        env->ramp_dirty = false;
    }
}

Camera3D SkiEnvBuildLightCamera(const SkiEnv *env, Vector3 focusCenter) {
    Camera3D cam = { 0 };
    cam.target     = (Vector3){ focusCenter.x, 0.0f, focusCenter.z };
    cam.position   = Vector3Add(cam.target, Vector3Scale(env->sun_dir, env->shadow_distance));
    cam.up         = (Vector3){ 0.0f, 1.0f, 0.0f };
    cam.fovy       = env->shadow_frustum_size;
    cam.projection = CAMERA_ORTHOGRAPHIC;
    return cam;
}

Matrix SkiEnvBuildSnappedLightProj(const SkiEnv *env, Matrix lightView, int shadowMapRes) {
    float halfSize = env->shadow_frustum_size * 0.5f;
    float texelWorldSize = env->shadow_frustum_size / (float)(shadowMapRes > 0 ? shadowMapRes : 2048);

    Vector3 originLS = Vector3Transform((Vector3){ 0.0f, 0.0f, 0.0f }, lightView);
    float offsetX = originLS.x - floorf(originLS.x / texelWorldSize) * texelWorldSize;
    float offsetY = originLS.y - floorf(originLS.y / texelWorldSize) * texelWorldSize;

    return MatrixOrtho(
        -halfSize + offsetX, halfSize + offsetX,
        -halfSize + offsetY, halfSize + offsetY,
        env->shadow_near, env->shadow_far
    );
}

void SkiEnvPushUniforms(const SkiEnv *env, const SkiShaderBundle *shaders, Vector3 viewPos, Matrix lightVP) {
    if (!env || env->headless || !shaders || !shaders->loaded) return;

    int fogFlag    = env->fog_enabled ? 1 : 0;
    int cloudsFlag = env->clouds_enabled ? 1 : 0;
    int styleMode  = env->style_mode;

    // Sky dome uniforms
    SetShaderValue(shaders->sky, shaders->skyLoc.lightDir, &env->sun_dir, SHADER_UNIFORM_VEC3);
    SetShaderValue(shaders->sky, shaders->skyLoc.horizonColor, &env->horizon_color, SHADER_UNIFORM_VEC3);
    SetShaderValue(shaders->sky, shaders->skyLoc.midSkyColor, &env->mid_sky_color, SHADER_UNIFORM_VEC3);
    SetShaderValue(shaders->sky, shaders->skyLoc.zenithColor, &env->zenith_color, SHADER_UNIFORM_VEC3);
    SetShaderValue(shaders->sky, shaders->skyLoc.time, &env->time, SHADER_UNIFORM_FLOAT);
    SetShaderValue(shaders->sky, shaders->skyLoc.cloudsEnabled, &cloudsFlag, SHADER_UNIFORM_INT);

    // Toon shader uniforms
    SetShaderValue(shaders->toon, shaders->toonLoc.lightDir, &env->sun_dir, SHADER_UNIFORM_VEC3);
    SetShaderValue(shaders->toon, shaders->toonLoc.sunColor, &env->sun_color, SHADER_UNIFORM_VEC3);
    SetShaderValue(shaders->toon, shaders->toonLoc.horizonColor, &env->horizon_color, SHADER_UNIFORM_VEC3);
    SetShaderValue(shaders->toon, shaders->toonLoc.groundBounceColor, &env->ground_bounce_color, SHADER_UNIFORM_VEC3);
    SetShaderValue(shaders->toon, shaders->toonLoc.viewPos, &viewPos, SHADER_UNIFORM_VEC3);
    SetShaderValue(shaders->toon, shaders->toonLoc.time, &env->time, SHADER_UNIFORM_FLOAT);
    SetShaderValue(shaders->toon, shaders->toonLoc.fogStart, &env->fog_start, SHADER_UNIFORM_FLOAT);
    SetShaderValue(shaders->toon, shaders->toonLoc.fogDensity, &env->fog_density, SHADER_UNIFORM_FLOAT);
    SetShaderValue(shaders->toon, shaders->toonLoc.fogEnabled, &fogFlag, SHADER_UNIFORM_INT);
    SetShaderValue(shaders->toon, shaders->toonLoc.styleMode, &styleMode, SHADER_UNIFORM_INT);
    SetShaderValue(shaders->toon, shaders->toonLoc.cloudsEnabled, &cloudsFlag, SHADER_UNIFORM_INT);
    SetShaderValueMatrix(shaders->toon, shaders->toonLoc.lightVP, lightVP);

    int plCount = env->point_light_count;
    if (plCount > SKI_MAX_POINT_LIGHTS) plCount = SKI_MAX_POINT_LIGHTS;
    if (shaders->toonLoc.pointLightCount >= 0) {
        SetShaderValue(shaders->toon, shaders->toonLoc.pointLightCount, &plCount, SHADER_UNIFORM_INT);
    }
    if (plCount > 0) {
        float posRad[SKI_MAX_POINT_LIGHTS * 4];
        float colInt[SKI_MAX_POINT_LIGHTS * 4];
        for (int i = 0; i < plCount; i++) {
            const SkiPointLight *pl = &env->point_lights[i];
            posRad[i * 4 + 0] = pl->position.x;
            posRad[i * 4 + 1] = pl->position.y;
            posRad[i * 4 + 2] = pl->position.z;
            posRad[i * 4 + 3] = pl->radius;

            colInt[i * 4 + 0] = pl->color.x;
            colInt[i * 4 + 1] = pl->color.y;
            colInt[i * 4 + 2] = pl->color.z;
            colInt[i * 4 + 3] = pl->intensity;
        }
        if (shaders->toonLoc.pointLightPosRadius >= 0) {
            SetShaderValueV(shaders->toon, shaders->toonLoc.pointLightPosRadius,
                            posRad, SHADER_UNIFORM_VEC4, plCount);
        }
        if (shaders->toonLoc.pointLightColorInt >= 0) {
            SetShaderValueV(shaders->toon, shaders->toonLoc.pointLightColorInt,
                            colInt, SHADER_UNIFORM_VEC4, plCount);
        }
    }

    // Outline shader uniforms
    SetShaderValue(shaders->outline, shaders->outLoc.viewPos, &viewPos, SHADER_UNIFORM_VEC3);
    SetShaderValue(shaders->outline, shaders->outLoc.lightDir, &env->sun_dir, SHADER_UNIFORM_VEC3);
    SetShaderValue(shaders->outline, shaders->outLoc.horizonColor, &env->horizon_color, SHADER_UNIFORM_VEC3);
    SetShaderValue(shaders->outline, shaders->outLoc.fogStart, &env->fog_start, SHADER_UNIFORM_FLOAT);
    SetShaderValue(shaders->outline, shaders->outLoc.fogDensity, &env->fog_density, SHADER_UNIFORM_FLOAT);
    SetShaderValue(shaders->outline, shaders->outLoc.fogEnabled, &fogFlag, SHADER_UNIFORM_INT);
    SetShaderValue(shaders->outline, shaders->outLoc.outlineWidth, &env->outline_width, SHADER_UNIFORM_FLOAT);
    SetShaderValue(shaders->outline, shaders->outLoc.outlineColor, &env->outline_color, SHADER_UNIFORM_VEC3);
    if (shaders->outLoc.time >= 0) {
        SetShaderValue(shaders->outline, shaders->outLoc.time, &env->time, SHADER_UNIFORM_FLOAT);
    }
}

void SkiEnvDrawSkyDome(const SkiEnv *env, Vector3 cameraPos) {
    if (!env || env->headless || env->sky_model.meshCount == 0) return;

    rlDisableBackfaceCulling();
    rlDisableDepthMask();
    rlDisableDepthTest();
    DrawModel(env->sky_model, cameraPos, 10.0f, WHITE);
    rlDrawRenderBatchActive();
    rlEnableDepthTest();
    rlEnableDepthMask();
    rlEnableBackfaceCulling();
}

Color SkiEnvGetClearColor(const SkiEnv *env) {
    if (!env) return SKYBLUE;
    return (Color){
        EnvFloatToByte(env->horizon_color.x),
        EnvFloatToByte(env->horizon_color.y),
        EnvFloatToByte(env->horizon_color.z),
        255
    };
}