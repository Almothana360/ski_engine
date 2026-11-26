#ifndef SKI_PARTICLES_H
#define SKI_PARTICLES_H

#include "raylib.h"
#include "render/shaders.h"
#include "render/env.h"
#include "audio/audio.h"
#include <stdbool.h>

#define SKI_MAX_PARTICLES 1024

typedef enum SkiParticleType {
    SKI_PARTICLE_SMOKE = 0,
    SKI_PARTICLE_FIRE,
    SKI_PARTICLE_DEBRIS,
    SKI_PARTICLE_SPARK,
    SKI_PARTICLE_SHOCKWAVE,
    SKI_PARTICLE_MUZZLE_FLASH,
    SKI_PARTICLE_LEAF,
    SKI_PARTICLE_WIND_STREAK
} SkiParticleType;

typedef struct SkiParticle {
    bool active;
    SkiParticleType type;
    Vector3 pos;
    Vector3 vel;
    Vector3 dir;
    Vector3 rot_axis;
    float rot_angle;
    float rot_speed;
    float age;
    float lifetime;
    float start_size;
    float end_size;
    float gravity;
    float drag;
    float phase;
    Color start_color;
    Color end_color;
} SkiParticle;

typedef struct SkiParticleSfxBank {
    SkiSoundId smoke_puff;
    SkiSoundId smoke_loop;
    SkiSoundId small_explosion;
    SkiSoundId big_explosion;
    SkiSoundId muzzle_flash;
    SkiSoundId debris_bounce;
    SkiSoundId wind_loop;
    SkiSoundId wind_gust;
    SkiSoundId speed_lines_loop;
} SkiParticleSfxBank;

typedef struct SkiParticleSystem {
    bool headless;
    SkiParticle pool[SKI_MAX_PARTICLES];
    int active_count;

    Model toon_sphere;
    Model toon_cube;
    Model unlit_sphere;
    Shader default_shader;

    // Continuous smoke emitter
    bool smoke_emitter_enabled;
    Vector3 smoke_origin;
    float smoke_spawn_timer;

    // Continuous breeze (drifting leaves & wind ribbons)
    bool wind_enabled;
    Vector3 wind_direction;
    float wind_strength;
    float leaf_spawn_timer;
    float streak_spawn_timer;
    float gust_timer;
    float time;

    // Screen-border comic speed lines
    bool speed_lines_manual;
    float speed_lines_intensity;
    float speed_lines_tick_timer;
    unsigned int speed_lines_seed;

    // Camera impact shake (0.0 - 1.0)
    float camera_shake;

    // Optional SFX audio binding
    SkiAudio *audio;
    SkiParticleSfxBank sfx;
    SkiLoopId active_smoke_loop;
    SkiLoopId active_wind_loop;
    SkiLoopId active_speed_loop;
} SkiParticleSystem;

SkiParticleSystem SkiParticlesInit(const SkiShaderBundle *shaders, Shader defaultShader, bool headless);
void SkiParticlesBindShaders(SkiParticleSystem *ps, const SkiShaderBundle *shaders);
void SkiParticlesBindAudio(SkiParticleSystem *ps, SkiAudio *audio, SkiParticleSfxBank bank);
void SkiParticlesClear(SkiParticleSystem *ps);
void SkiParticlesUnload(SkiParticleSystem *ps);

// Emitter & screen-effect controls (called from C scenes and future engine.vfx.* Lua API)
void SkiParticlesSetSmokeEmitter(SkiParticleSystem *ps, bool enabled, Vector3 origin);
void SkiParticlesSetWind(SkiParticleSystem *ps, bool enabled, Vector3 dir, float strength);
void SkiParticlesPrewarmLeaves(SkiParticleSystem *ps, Vector3 focusPos, int count);
void SkiParticlesSetSpeedLines(SkiParticleSystem *ps, bool enabled);
void SkiParticlesAddShake(SkiParticleSystem *ps, float amount);

// One-shot VFX spawners
void SkiParticlesSpawnSmoke(SkiParticleSystem *ps, Vector3 origin, float scale, Color tint);
void SkiParticlesSpawnSmallExplosion(SkiParticleSystem *ps, Vector3 origin);
void SkiParticlesSpawnMuzzleFlash(SkiParticleSystem *ps, Vector3 origin, Vector3 forward);
void SkiParticlesSpawnBigExplosion(SkiParticleSystem *ps, Vector3 origin);

// Simulation & rendering
void SkiParticlesUpdate(SkiParticleSystem *ps, float dt, Vector3 focusPos, float cameraMoveSpeed);
Camera3D SkiParticlesApplyCameraShake(const SkiParticleSystem *ps, Camera3D baseCam);

void SkiParticlesDrawToon(const SkiParticleSystem *ps, const SkiShaderBundle *shaders);
void SkiParticlesDrawUnlit(const SkiParticleSystem *ps, const SkiEnv *env);
void SkiParticlesDrawSpeedLines2D(const SkiParticleSystem *ps, const SkiEnv *env,
                                  int screenWidth, int screenHeight);

#endif