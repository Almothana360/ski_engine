#ifndef SKI_ENV_H
#define SKI_ENV_H

#include "raylib.h"
#include "render/shaders.h"
#include <stdbool.h>

#define SKI_MAX_POINT_LIGHTS 12

typedef enum SkiEnvPreset {
    SKI_ENV_DAY = 0,
    SKI_ENV_SUNSET,
    SKI_ENV_NIGHT
} SkiEnvPreset;

typedef enum SkiStyleMode {
    SKI_STYLE_CLEAN_CEL = 0,
    SKI_STYLE_COMIC_HATCH,
    SKI_STYLE_HALFTONE
} SkiStyleMode;

typedef struct SkiPointLight {
    Vector3 position;
    float radius;
    Vector3 color;
    float intensity;
} SkiPointLight;

typedef struct SkiEnv {
    bool headless;
    float time;

    // Directional sun / moon
    Vector3 sun_dir;
    float sun_azimuth;
    float sun_elevation;
    bool sun_orbit;
    float sun_orbit_speed;
    Vector3 sun_color;

    // Sky dome & ground bounce
    Vector3 horizon_color;
    Vector3 mid_sky_color;
    Vector3 zenith_color;
    Vector3 ground_bounce_color;

    // Aerial distance fog & clouds
    bool fog_enabled;
    float fog_start;
    float fog_density;
    bool clouds_enabled;

    // Ink outlines & cel-shading style
    bool outlines_enabled;
    float outline_width;
    Vector3 outline_color;
    int style_mode;

    // Live-updatable 1D hue-shifted toon ramp LUT
    Vector4 ramp_bands[4];
    bool ramp_dirty;
    Texture2D toon_ramp;

    // Shadow frustum bounds
    float shadow_frustum_size;
    float shadow_distance;
    float shadow_near;
    float shadow_far;

    // Sky dome GPU mesh (unused in headless mode)
    Model sky_model;
    Shader default_shader;

    // Dynamic cel-shaded point lights (projectiles, muzzle flashes, explosions)
    SkiPointLight point_lights[SKI_MAX_POINT_LIGHTS];
    int point_light_count;
} SkiEnv;

SkiEnv SkiEnvInit(const SkiShaderBundle *shaders, Shader defaultShader, bool headless);
void SkiEnvBindShaders(SkiEnv *env, const SkiShaderBundle *shaders);
void SkiEnvUnload(SkiEnv *env);

// Built-in time-of-day presets & granular setters (for C and future engine.env.* Lua API)
void SkiEnvApplyPreset(SkiEnv *env, SkiEnvPreset preset);
void SkiEnvSetSunDirection(SkiEnv *env, Vector3 dir);
void SkiEnvSetSunAngles(SkiEnv *env, float azimuthRad, float elevationRad);
void SkiEnvSetSunColor(SkiEnv *env, Vector3 rgb);
void SkiEnvSetSkyColors(SkiEnv *env, Vector3 horizon, Vector3 mid, Vector3 zenith);
void SkiEnvSetGroundBounce(SkiEnv *env, Vector3 rgb);
void SkiEnvSetFog(SkiEnv *env, bool enabled, float start, float density);
void SkiEnvSetClouds(SkiEnv *env, bool enabled);
void SkiEnvSetOutline(SkiEnv *env, bool enabled, float width, Vector3 color);
void SkiEnvSetStyleMode(SkiEnv *env, int styleMode);
void SkiEnvSetToonRamp(SkiEnv *env, const Vector4 bands[4]);
void SkiEnvClearPointLights(SkiEnv *env);
bool SkiEnvAddPointLight(SkiEnv *env, Vector3 pos, Vector3 color, float radius, float intensity);

// Advances environment clock, sun orbit, and uploads dirty LUT changes
void SkiEnvUpdate(SkiEnv *env, float dt);

// Shadow camera & texel-snapped orthographic projection helpers
Camera3D SkiEnvBuildLightCamera(const SkiEnv *env, Vector3 focusCenter);
Matrix SkiEnvBuildSnappedLightProj(const SkiEnv *env, Matrix lightView, int shadowMapRes);

// Pushes all environment uniforms to sky, toon, and outline shaders
void SkiEnvPushUniforms(const SkiEnv *env, const SkiShaderBundle *shaders, Vector3 viewPos, Matrix lightVP);
void SkiEnvDrawSkyDome(const SkiEnv *env, Vector3 cameraPos);
Color SkiEnvGetClearColor(const SkiEnv *env);

#endif