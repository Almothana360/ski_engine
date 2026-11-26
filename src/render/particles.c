#include "render/particles.h"
#include "raymath.h"
#include "rlgl.h"
#include <math.h>
#include <stdlib.h>
#include <string.h>

static float RandFloat(float minVal, float maxVal) {
    return minVal + ((float)rand() / (float)RAND_MAX) * (maxVal - minVal);
}

static Vector3 RandUnitVector(void) {
    float z = RandFloat(-1.0f, 1.0f);
    float a = RandFloat(0.0f, 2.0f * PI);
    float r = sqrtf(fmaxf(0.0f, 1.0f - z * z));
    return (Vector3){ r * cosf(a), z, r * sinf(a) };
}

static Vector3 SafeNormalize(Vector3 v, Vector3 fallback) {
    if (Vector3LengthSqr(v) < 1e-6f) return fallback;
    return Vector3Normalize(v);
}

static Color LerpColorRGBA(Color a, Color b, float t) {
    t = Clamp(t, 0.0f, 1.0f);
    return (Color){
        (unsigned char)(a.r + (b.r - a.r) * t),
        (unsigned char)(a.g + (b.g - a.g) * t),
        (unsigned char)(a.b + (b.b - a.b) * t),
        (unsigned char)(a.a + (b.a - a.a) * t)
    };
}

static unsigned char FloatToByte(float v) {
    return (unsigned char)Clamp(v * 255.0f + 0.5f, 0.0f, 255.0f);
}

static SkiParticle *AllocParticle(SkiParticleSystem *ps) {
    if (!ps || ps->headless) return NULL;
    for (int i = 0; i < SKI_MAX_PARTICLES; i++) {
        if (!ps->pool[i].active) {
            ps->pool[i] = (SkiParticle){ 0 };
            ps->pool[i].active = true;
            return &ps->pool[i];
        }
    }
    return NULL;
}

static void SpawnWindLeaf(SkiParticleSystem *ps, Vector3 focusPos, bool prewarm) {
    SkiParticle *p = AllocParticle(ps);
    if (!p) return;

    Vector3 windDir = SafeNormalize(ps->wind_direction, (Vector3){ 1.0f, 0.0f, 0.0f });
    Vector3 right   = SafeNormalize(Vector3CrossProduct((Vector3){ 0.0f, 1.0f, 0.0f }, windDir),
                                    (Vector3){ 0.0f, 0.0f, 1.0f });

    float along  = prewarm ? RandFloat(-16.0f, 16.0f) : RandFloat(-18.0f, -12.0f);
    float across = RandFloat(-13.0f, 13.0f);

    p->type = SKI_PARTICLE_LEAF;
    p->pos = Vector3Add(focusPos, Vector3Add(Vector3Scale(windDir, along), Vector3Scale(right, across)));
    p->pos.y = RandFloat(0.6f, 6.2f);
    p->vel = Vector3Scale(windDir, ps->wind_strength * RandFloat(0.75f, 1.35f));
    p->vel.y = RandFloat(-0.35f, 0.20f);
    p->rot_axis = RandUnitVector();
    p->rot_angle = RandFloat(0.0f, 360.0f);
    p->rot_speed = RandFloat(90.0f, 240.0f);
    p->lifetime = RandFloat(5.5f, 8.5f);
    p->age = prewarm ? RandFloat(0.0f, p->lifetime * 0.7f) : 0.0f;
    p->start_size = RandFloat(0.85f, 1.35f);
    p->end_size = p->start_size;
    p->phase = RandFloat(0.0f, 2.0f * PI);

    float roll = RandFloat(0.0f, 1.0f);
    if (roll < 0.55f)      p->start_color = (Color){ 98, 192, 74, 255 };
    else if (roll < 0.80f) p->start_color = (Color){ 148, 212, 82, 255 };
    else if (roll < 0.92f) p->start_color = (Color){ 238, 196, 68, 255 };
    else                   p->start_color = (Color){ 250, 178, 194, 255 };
    p->end_color = p->start_color;
}

static void SpawnWindStreak(SkiParticleSystem *ps, Vector3 focusPos) {
    SkiParticle *p = AllocParticle(ps);
    if (!p) return;

    Vector3 windDir = SafeNormalize(ps->wind_direction, (Vector3){ 1.0f, 0.0f, 0.0f });
    Vector3 right   = SafeNormalize(Vector3CrossProduct((Vector3){ 0.0f, 1.0f, 0.0f }, windDir),
                                    (Vector3){ 0.0f, 0.0f, 1.0f });

    p->type = SKI_PARTICLE_WIND_STREAK;
    p->pos = Vector3Add(focusPos, Vector3Add(Vector3Scale(windDir, RandFloat(-15.0f, -9.0f)),
                                             Vector3Scale(right, RandFloat(-10.0f, 10.0f))));
    p->pos.y = RandFloat(0.9f, 5.2f);
    p->dir = windDir;
    p->vel = Vector3Scale(windDir, ps->wind_strength * RandFloat(1.9f, 2.7f));
    p->lifetime = RandFloat(1.6f, 2.6f);
    p->start_size = RandFloat(1.8f, 3.2f);
    p->end_size = 0.045f;
    p->phase = RandFloat(0.0f, 2.0f * PI);
    p->start_color = (Color){ 245, 252, 255, 165 };
    p->end_color   = (Color){ 245, 252, 255, 0 };
}

SkiParticleSystem SkiParticlesInit(const SkiShaderBundle *shaders, Shader defaultShader, bool headless) {
    SkiParticleSystem ps = { 0 };
    ps.headless = headless;
    ps.default_shader = defaultShader;
    ps.wind_direction = SafeNormalize((Vector3){ 1.0f, 0.0f, 0.35f }, (Vector3){ 1.0f, 0.0f, 0.0f });
    ps.wind_strength = 3.6f;
    ps.speed_lines_seed = 1337u;

    if (!headless) {
        ps.toon_sphere  = LoadModelFromMesh(GenMeshSphere(1.0f, 14, 12));
        ps.toon_cube    = LoadModelFromMesh(GenMeshCube(1.0f, 1.0f, 1.0f));
        ps.unlit_sphere = LoadModelFromMesh(GenMeshSphere(1.0f, 12, 10));
        SkiParticlesBindShaders(&ps, shaders);
    }

    return ps;
}

void SkiParticlesBindShaders(SkiParticleSystem *ps, const SkiShaderBundle *shaders) {
    if (!ps || ps->headless || !shaders || !shaders->loaded) return;
    ps->toon_sphere.materials[0].shader = shaders->toon;
    ps->toon_cube.materials[0].shader   = shaders->toon;
}

void SkiParticlesBindAudio(SkiParticleSystem *ps, SkiAudio *audio, SkiParticleSfxBank bank) {
    if (!ps) return;
    if (ps->audio) {
        if (SKI_HANDLE_VALID(ps->active_smoke_loop)) SkiAudioStopLoop(ps->audio, ps->active_smoke_loop);
        if (SKI_HANDLE_VALID(ps->active_wind_loop))  SkiAudioStopLoop(ps->audio, ps->active_wind_loop);
        if (SKI_HANDLE_VALID(ps->active_speed_loop)) SkiAudioStopLoop(ps->audio, ps->active_speed_loop);
    }
    ps->active_smoke_loop = SKI_INVALID_LOOP;
    ps->active_wind_loop  = SKI_INVALID_LOOP;
    ps->active_speed_loop = SKI_INVALID_LOOP;
    ps->audio             = audio;
    ps->sfx               = bank;
}

void SkiParticlesClear(SkiParticleSystem *ps) {
    if (!ps) return;
    if (ps->audio) {
        if (SKI_HANDLE_VALID(ps->active_smoke_loop)) SkiAudioStopLoop(ps->audio, ps->active_smoke_loop);
        if (SKI_HANDLE_VALID(ps->active_wind_loop))  SkiAudioStopLoop(ps->audio, ps->active_wind_loop);
        if (SKI_HANDLE_VALID(ps->active_speed_loop)) SkiAudioStopLoop(ps->audio, ps->active_speed_loop);
    }
    ps->active_smoke_loop = SKI_INVALID_LOOP;
    ps->active_wind_loop  = SKI_INVALID_LOOP;
    ps->active_speed_loop = SKI_INVALID_LOOP;
    memset(ps->pool, 0, sizeof(ps->pool));
    ps->active_count = 0;
    ps->smoke_emitter_enabled = false;
    ps->smoke_spawn_timer = 0.0f;
    ps->wind_enabled = false;
    ps->leaf_spawn_timer = 0.0f;
    ps->streak_spawn_timer = 0.0f;
    ps->gust_timer = 0.0f;
    ps->speed_lines_manual = false;
    ps->speed_lines_intensity = 0.0f;
    ps->camera_shake = 0.0f;
}

void SkiParticlesUnload(SkiParticleSystem *ps) {
    if (!ps || ps->headless) return;
    if (ps->toon_sphere.meshCount > 0) {
        ps->toon_sphere.materials[0].shader = ps->default_shader;
        UnloadModel(ps->toon_sphere);
    }
    if (ps->toon_cube.meshCount > 0) {
        ps->toon_cube.materials[0].shader = ps->default_shader;
        UnloadModel(ps->toon_cube);
    }
    if (ps->unlit_sphere.meshCount > 0) {
        UnloadModel(ps->unlit_sphere);
    }
}

void SkiParticlesSetSmokeEmitter(SkiParticleSystem *ps, bool enabled, Vector3 origin) {
    if (!ps) return;
    bool was_enabled = ps->smoke_emitter_enabled;
    ps->smoke_emitter_enabled = enabled;
    ps->smoke_origin = origin;

    if (ps->audio && SKI_HANDLE_VALID(ps->sfx.smoke_loop)) {
        if (!was_enabled && enabled) {
            ps->active_smoke_loop = SkiAudioPlayLoop3D(ps->audio, ps->sfx.smoke_loop, origin, 0.35f, 1.0f, 3.0f, 24.0f);
        } else if (was_enabled && !enabled && SKI_HANDLE_VALID(ps->active_smoke_loop)) {
            SkiAudioStopLoop(ps->audio, ps->active_smoke_loop);
            ps->active_smoke_loop = SKI_INVALID_LOOP;
        } else if (enabled && SKI_HANDLE_VALID(ps->active_smoke_loop)) {
            SkiAudioSetLoopPosition(ps->audio, ps->active_smoke_loop, origin);
        }
    }
}

void SkiParticlesSetWind(SkiParticleSystem *ps, bool enabled, Vector3 dir, float strength) {
    if (!ps) return;
    bool was_enabled = ps->wind_enabled;
    ps->wind_enabled = enabled;
    ps->wind_direction = SafeNormalize((Vector3){ dir.x, 0.0f, dir.z }, (Vector3){ 1.0f, 0.0f, 0.0f });
    ps->wind_strength = fmaxf(0.2f, strength);

    if (ps->audio && SKI_HANDLE_VALID(ps->sfx.wind_loop)) {
        if (!was_enabled && enabled) {
            ps->active_wind_loop = SkiAudioPlayLoop(ps->audio, ps->sfx.wind_loop, 0.30f, 1.0f);
        } else if (was_enabled && !enabled && SKI_HANDLE_VALID(ps->active_wind_loop)) {
            SkiAudioStopLoop(ps->audio, ps->active_wind_loop);
            ps->active_wind_loop = SKI_INVALID_LOOP;
        }
    }
}

void SkiParticlesPrewarmLeaves(SkiParticleSystem *ps, Vector3 focusPos, int count) {
    if (!ps || ps->headless) return;
    for (int i = 0; i < count; i++) {
        SpawnWindLeaf(ps, focusPos, true);
    }
}

void SkiParticlesSetSpeedLines(SkiParticleSystem *ps, bool enabled) {
    if (!ps) return;
    ps->speed_lines_manual = enabled;
}

void SkiParticlesAddShake(SkiParticleSystem *ps, float amount) {
    if (!ps) return;
    ps->camera_shake = Clamp(fmaxf(ps->camera_shake, amount), 0.0f, 1.0f);
}

void SkiParticlesSpawnSmoke(SkiParticleSystem *ps, Vector3 origin, float scale, Color tint) {
    SkiParticle *p = AllocParticle(ps);
    if (!p) return;

    p->type = SKI_PARTICLE_SMOKE;
    p->pos = Vector3Add(origin, (Vector3){
        RandFloat(-0.18f, 0.18f) * scale,
        RandFloat(0.0f, 0.15f) * scale,
        RandFloat(-0.18f, 0.18f) * scale
    });
    p->vel = (Vector3){
        RandFloat(-0.35f, 0.35f),
        RandFloat(1.35f, 2.15f),
        RandFloat(-0.35f, 0.35f)
    };
    p->rot_axis = RandUnitVector();
    p->rot_angle = RandFloat(0.0f, 360.0f);
    p->rot_speed = RandFloat(-45.0f, 45.0f);
    p->lifetime = RandFloat(1.6f, 2.6f);
    p->start_size = RandFloat(0.22f, 0.34f) * scale;
    p->end_size   = RandFloat(0.75f, 1.10f) * scale;
    p->drag = 0.65f;
    p->start_color = tint;
    p->end_color = (Color){ 232, 236, 242, 255 };

    // TODO(SFX): Optional soft puff/vent hiss SFX when triggered as a discrete burst at `origin`
}

void SkiParticlesSpawnSmallExplosion(SkiParticleSystem *ps, Vector3 origin) {
    if (!ps || ps->headless) return;

    if (ps->audio && SKI_HANDLE_VALID(ps->sfx.small_explosion)) {
        SkiPlayOpts opt = SkiAudioDefaultPlayOpts();
        opt.volume = 0.85f;
        opt.pitch_jitter = 0.08f;
        SkiAudioPlay3D(ps->audio, ps->sfx.small_explosion, origin, opt);
    }
    SkiParticlesAddShake(ps, 0.28f);

    // 1. Expanding ground shockwave ring
    SkiParticle *ring = AllocParticle(ps);
    if (ring) {
        ring->type = SKI_PARTICLE_SHOCKWAVE;
        ring->pos = (Vector3){ origin.x, 0.04f, origin.z };
        ring->lifetime = 0.32f;
        ring->start_size = 0.30f;
        ring->end_size   = 2.60f;
        ring->start_color = (Color){ 255, 224, 130, 230 };
        ring->end_color   = (Color){ 255, 130, 50, 0 };
    }

    // 2. Fiery core puffs
    for (int i = 0; i < 12; i++) {
        SkiParticle *p = AllocParticle(ps);
        if (!p) break;

        Vector3 dir = RandUnitVector();
        dir.y = fabsf(dir.y) * 0.85f + 0.15f;

        p->type = SKI_PARTICLE_FIRE;
        p->pos = Vector3Add(origin, Vector3Scale(dir, RandFloat(0.05f, 0.35f)));
        p->vel = Vector3Scale(dir, RandFloat(2.2f, 5.0f));
        p->lifetime = RandFloat(0.24f, 0.44f);
        p->start_size = RandFloat(0.32f, 0.56f);
        p->end_size   = RandFloat(0.55f, 0.85f);
        p->drag = 3.5f;
        p->start_color = (Color){ 255, 252, 200, 255 };
        p->end_color   = (Color){ 242, 74, 28, 255 };
    }

    // 3. Fast glowing sparks
    for (int i = 0; i < 18; i++) {
        SkiParticle *p = AllocParticle(ps);
        if (!p) break;

        Vector3 dir = RandUnitVector();
        dir.y = fabsf(dir.y) * 0.9f + 0.2f;

        p->type = SKI_PARTICLE_SPARK;
        p->pos = origin;
        p->vel = Vector3Scale(dir, RandFloat(6.0f, 12.0f));
        p->lifetime = RandFloat(0.30f, 0.58f);
        p->start_size = 0.045f;
        p->end_size   = 0.01f;
        p->gravity = 16.0f;
        p->drag = 1.6f;
        p->start_color = (Color){ 255, 245, 165, 255 };
        p->end_color   = (Color){ 255, 110, 25, 0 };
    }

    // 4. Lingering cartoon smoke ring
    for (int i = 0; i < 10; i++) {
        SkiParticle *p = AllocParticle(ps);
        if (!p) break;

        Vector3 dir = RandUnitVector();
        dir.y = fabsf(dir.y) * 0.7f + 0.35f;

        p->type = SKI_PARTICLE_SMOKE;
        p->pos = Vector3Add(origin, Vector3Scale(dir, 0.3f));
        p->vel = Vector3Scale(dir, RandFloat(1.8f, 3.8f));
        p->rot_axis = RandUnitVector();
        p->rot_speed = RandFloat(-70.0f, 70.0f);
        p->lifetime = RandFloat(0.85f, 1.45f);
        p->start_size = RandFloat(0.35f, 0.55f);
        p->end_size   = RandFloat(0.75f, 1.15f);
        p->drag = 2.2f;
        p->start_color = (Color){ 95, 92, 102, 255 };
        p->end_color   = (Color){ 198, 202, 212, 255 };
    }

    // 5. Small flying debris chunks
    for (int i = 0; i < 6; i++) {
        SkiParticle *p = AllocParticle(ps);
        if (!p) break;

        Vector3 dir = RandUnitVector();
        dir.y = fabsf(dir.y) + 0.4f;

        p->type = SKI_PARTICLE_DEBRIS;
        p->pos = origin;
        p->vel = Vector3Scale(dir, RandFloat(4.5f, 8.5f));
        p->rot_axis = RandUnitVector();
        p->rot_speed = RandFloat(220.0f, 520.0f);
        p->lifetime = RandFloat(1.1f, 1.8f);
        p->start_size = RandFloat(0.10f, 0.18f);
        p->end_size   = p->start_size;
        p->gravity = 19.0f;
        p->start_color = (Color){ 98, 86, 78, 255 };
        p->end_color   = p->start_color;
    }
}

void SkiParticlesSpawnMuzzleFlash(SkiParticleSystem *ps, Vector3 origin, Vector3 forward) {
    if (!ps || ps->headless) return;

    if (ps->audio && SKI_HANDLE_VALID(ps->sfx.muzzle_flash)) {
        SkiPlayOpts opt = SkiAudioDefaultPlayOpts();
        opt.volume = 0.72f;
        opt.pitch_jitter = 0.10f;
        SkiAudioPlay3D(ps->audio, ps->sfx.muzzle_flash, origin, opt);
    }
    Vector3 dir = SafeNormalize(forward, (Vector3){ 1.0f, 0.0f, 0.0f });
    SkiParticlesAddShake(ps, 0.12f);

    // 1. Directional 3D starburst + forward flame cone
    SkiParticle *flash = AllocParticle(ps);
    if (flash) {
        flash->type = SKI_PARTICLE_MUZZLE_FLASH;
        flash->pos = origin;
        flash->dir = dir;
        flash->lifetime = 0.11f;
        flash->start_size = 0.85f;
        flash->end_size   = 1.15f;
        flash->phase = RandFloat(0.0f, 2.0f * PI);
        flash->start_color = (Color){ 255, 254, 224, 255 };
        flash->end_color   = (Color){ 255, 148, 36, 255 };
    }

    // 2. Forward hot spark spray
    for (int i = 0; i < 10; i++) {
        SkiParticle *p = AllocParticle(ps);
        if (!p) break;

        Vector3 spread = Vector3Add(dir, Vector3Scale(RandUnitVector(), 0.38f));
        p->type = SKI_PARTICLE_SPARK;
        p->pos = Vector3Add(origin, Vector3Scale(dir, 0.15f));
        p->vel = Vector3Scale(SafeNormalize(spread, dir), RandFloat(8.0f, 16.0f));
        p->lifetime = RandFloat(0.14f, 0.28f);
        p->start_size = 0.036f;
        p->end_size   = 0.008f;
        p->gravity = 9.0f;
        p->drag = 2.8f;
        p->start_color = (Color){ 255, 246, 175, 255 };
        p->end_color   = (Color){ 255, 128, 30, 0 };
    }

    // 3. Wispy barrel smoke puffs
    for (int i = 0; i < 4; i++) {
        SkiParticle *p = AllocParticle(ps);
        if (!p) break;

        Vector3 spread = Vector3Add(dir, Vector3Scale(RandUnitVector(), 0.45f));
        p->type = SKI_PARTICLE_SMOKE;
        p->pos = Vector3Add(origin, Vector3Scale(dir, 0.25f));
        p->vel = Vector3Scale(SafeNormalize(spread, dir), RandFloat(1.6f, 3.2f));
        p->vel.y += RandFloat(0.4f, 1.0f);
        p->rot_axis = RandUnitVector();
        p->rot_speed = RandFloat(-60.0f, 60.0f);
        p->lifetime = RandFloat(0.55f, 0.95f);
        p->start_size = 0.12f;
        p->end_size   = 0.36f;
        p->drag = 3.2f;
        p->start_color = (Color){ 205, 208, 216, 255 };
        p->end_color   = (Color){ 238, 240, 245, 255 };
    }
}

void SkiParticlesSpawnBigExplosion(SkiParticleSystem *ps, Vector3 origin) {
    if (!ps || ps->headless) return;

    if (ps->audio && SKI_HANDLE_VALID(ps->sfx.big_explosion)) {
        SkiPlayOpts opt = SkiAudioDefaultPlayOpts();
        opt.volume = 1.0f;
        opt.pitch_jitter = 0.05f;
        opt.max_dist = 65.0f;
        SkiAudioPlay3D(ps->audio, ps->sfx.big_explosion, origin, opt);
    }
    SkiParticlesAddShake(ps, 0.85f);

    // 1. Primary + secondary ground shockwave rings
    for (int r = 0; r < 2; r++) {
        SkiParticle *ring = AllocParticle(ps);
        if (!ring) break;
        ring->type = SKI_PARTICLE_SHOCKWAVE;
        ring->pos = (Vector3){ origin.x, 0.05f + r * 0.02f, origin.z };
        ring->lifetime = (r == 0) ? 0.55f : 0.78f;
        ring->start_size = 0.50f;
        ring->end_size   = (r == 0) ? 7.80f : 5.40f;
        ring->start_color = (r == 0) ? (Color){ 255, 240, 175, 245 } : (Color){ 255, 165, 85, 180 };
        ring->end_color   = (Color){ 255, 100, 35, 0 };
    }

    // 2. White-hot flash core
    SkiParticle *core = AllocParticle(ps);
    if (core) {
        core->type = SKI_PARTICLE_FIRE;
        core->pos = Vector3Add(origin, (Vector3){ 0.0f, 0.9f, 0.0f });
        core->vel = (Vector3){ 0.0f, 1.2f, 0.0f };
        core->lifetime = 0.35f;
        core->start_size = 1.45f;
        core->end_size   = 2.60f;
        core->drag = 2.0f;
        core->start_color = (Color){ 255, 255, 235, 255 };
        core->end_color   = (Color){ 255, 180, 45, 255 };
    }

    // 3. Billowing fireball dome
    for (int i = 0; i < 32; i++) {
        SkiParticle *p = AllocParticle(ps);
        if (!p) break;

        Vector3 dir = RandUnitVector();
        dir.y = fabsf(dir.y) * 1.15f + 0.15f;

        p->type = SKI_PARTICLE_FIRE;
        p->pos = Vector3Add(origin, Vector3Scale(dir, RandFloat(0.2f, 1.0f)));
        p->vel = Vector3Scale(dir, RandFloat(3.8f, 9.2f));
        p->lifetime = RandFloat(0.45f, 0.85f);
        p->start_size = RandFloat(0.65f, 1.15f);
        p->end_size   = RandFloat(1.35f, 2.05f);
        p->drag = 2.6f;
        p->start_color = (Color){ 255, 232, 118, 255 };
        p->end_color   = (Color){ 216, 48, 24, 255 };
    }

    // 4. Towering dark-to-gray cartoon smoke column & mushroom ring
    for (int i = 0; i < 36; i++) {
        SkiParticle *p = AllocParticle(ps);
        if (!p) break;

        bool isColumn = (i < 16);
        Vector3 dir = RandUnitVector();
        if (isColumn) {
            dir.x *= 0.45f;
            dir.z *= 0.45f;
            dir.y = fabsf(dir.y) + 1.1f;
        } else {
            dir.y = fabsf(dir.y) * 0.45f + 0.10f;
        }
        dir = SafeNormalize(dir, (Vector3){ 0.0f, 1.0f, 0.0f });

        p->type = SKI_PARTICLE_SMOKE;
        p->pos = Vector3Add(origin, Vector3Scale(dir, RandFloat(0.4f, 1.4f)));
        p->vel = Vector3Scale(dir, isColumn ? RandFloat(4.0f, 8.2f) : RandFloat(3.5f, 7.5f));
        p->rot_axis = RandUnitVector();
        p->rot_speed = RandFloat(-65.0f, 65.0f);
        p->lifetime = RandFloat(1.8f, 3.2f);
        p->start_size = RandFloat(0.65f, 1.10f);
        p->end_size   = RandFloat(1.55f, 2.40f);
        p->drag = 1.6f;
        p->start_color = (Color){ 64, 60, 72, 255 };
        p->end_color   = (Color){ 176, 180, 192, 255 };
    }

    // 5. High-velocity spark shower
    for (int i = 0; i < 45; i++) {
        SkiParticle *p = AllocParticle(ps);
        if (!p) break;

        Vector3 dir = RandUnitVector();
        dir.y = fabsf(dir.y) * 0.95f + 0.25f;

        p->type = SKI_PARTICLE_SPARK;
        p->pos = Vector3Add(origin, (Vector3){ 0.0f, 0.35f, 0.0f });
        p->vel = Vector3Scale(dir, RandFloat(9.0f, 20.0f));
        p->lifetime = RandFloat(0.55f, 1.15f);
        p->start_size = 0.06f;
        p->end_size   = 0.012f;
        p->gravity = 18.0f;
        p->drag = 1.2f;
        p->start_color = (Color){ 255, 248, 175, 255 };
        p->end_color   = (Color){ 255, 86, 18, 0 };
    }

    // 6. Heavy bouncing debris chunks
    for (int i = 0; i < 20; i++) {
        SkiParticle *p = AllocParticle(ps);
        if (!p) break;

        Vector3 dir = RandUnitVector();
        dir.y = fabsf(dir.y) + 0.55f;

        p->type = SKI_PARTICLE_DEBRIS;
        p->pos = Vector3Add(origin, (Vector3){ RandFloat(-0.6f, 0.6f), 0.35f, RandFloat(-0.6f, 0.6f) });
        p->vel = Vector3Scale(SafeNormalize(dir, (Vector3){ 0.0f, 1.0f, 0.0f }), RandFloat(7.5f, 15.0f));
        p->rot_axis = RandUnitVector();
        p->rot_speed = RandFloat(200.0f, 560.0f);
        p->lifetime = RandFloat(1.8f, 2.8f);
        p->start_size = RandFloat(0.16f, 0.34f);
        p->end_size   = p->start_size;
        p->gravity = 22.0f;
        p->start_color = (i % 3 == 0) ? (Color){ 126, 94, 72, 255 } : (Color){ 78, 76, 84, 255 };
        p->end_color   = p->start_color;
    }
}

void SkiParticlesUpdate(SkiParticleSystem *ps, float dt, Vector3 focusPos, float cameraMoveSpeed) {
    if (!ps) return;
    ps->time += dt;

    if (ps->headless) {
        if (ps->camera_shake > 0.0f) {
            ps->camera_shake = fmaxf(0.0f, ps->camera_shake - dt * 1.9f);
        }
        ps->active_count = 0;
        return;
    }

    // 1. Continuous smoke emitter
    if (ps->smoke_emitter_enabled) {
        ps->smoke_spawn_timer += dt;
        if (ps->smoke_spawn_timer >= 0.14f) {
            ps->smoke_spawn_timer = 0.0f;
            SkiParticlesSpawnSmoke(ps, ps->smoke_origin, 1.0f, (Color){ 214, 218, 226, 255 });
        }
    }

    // 2. Continuous breeze (leaves + wind streaks)
    if (ps->wind_enabled) {
        ps->gust_timer += dt;
        if (ps->gust_timer >= 6.5f) {
            ps->gust_timer = 0.0f;
            // TODO(SFX): Trigger soft wind gust / foliage rustle swell SFX here
        }

        ps->leaf_spawn_timer += dt;
        if (ps->leaf_spawn_timer >= 0.22f) {
            ps->leaf_spawn_timer = 0.0f;
            SpawnWindLeaf(ps, focusPos, false);
        }

        ps->streak_spawn_timer += dt;
        if (ps->streak_spawn_timer >= 0.55f) {
            ps->streak_spawn_timer = 0.0f;
            SpawnWindStreak(ps, focusPos);
        }
    }

    // 3. Speed lines intensity (manual toggle OR fast camera/player velocity)
    float autoSpeed = Clamp((cameraMoveSpeed - 8.5f) / 10.0f, 0.0f, 1.0f);
    float targetSpeedLines = ps->speed_lines_manual ? 1.0f : autoSpeed;
    float prevIntensity = ps->speed_lines_intensity;
    ps->speed_lines_intensity += (targetSpeedLines - ps->speed_lines_intensity) * Clamp(dt * 9.0f, 0.0f, 1.0f);

    if (ps->audio && SKI_HANDLE_VALID(ps->sfx.speed_lines_loop)) {
        if (prevIntensity <= 0.05f && ps->speed_lines_intensity > 0.05f) {
            ps->active_speed_loop = SkiAudioPlayLoop(ps->audio, ps->sfx.speed_lines_loop,
                                                     ps->speed_lines_intensity * 0.45f, 1.0f);
        } else if (prevIntensity > 0.05f && ps->speed_lines_intensity <= 0.05f) {
            SkiAudioStopLoop(ps->audio, ps->active_speed_loop);
            ps->active_speed_loop = SKI_INVALID_LOOP;
        } else if (SKI_HANDLE_VALID(ps->active_speed_loop)) {
            SkiAudioSetLoopVolume(ps->audio, ps->active_speed_loop, ps->speed_lines_intensity * 0.45f);
        }
    }

    if (ps->speed_lines_intensity > 0.01f) {
        ps->speed_lines_tick_timer += dt;
        if (ps->speed_lines_tick_timer >= 0.042f) {
            ps->speed_lines_tick_timer = 0.0f;
            ps->speed_lines_seed = ps->speed_lines_seed * 1664525u + 1013904223u;
        }
    }

    // 4. Camera impact shake decay
    if (ps->camera_shake > 0.0f) {
        ps->camera_shake = fmaxf(0.0f, ps->camera_shake - dt * 1.9f);
    }

    // 5. Simulate active 3D particles
    Vector3 windDir = SafeNormalize(ps->wind_direction, (Vector3){ 1.0f, 0.0f, 0.0f });
    Vector3 activeWind = ps->wind_enabled
        ? Vector3Scale(windDir, ps->wind_strength * (0.85f + 0.35f * sinf(ps->time * 0.9f)))
        : (Vector3){ 0.0f, 0.0f, 0.0f };

    int count = 0;
    for (int i = 0; i < SKI_MAX_PARTICLES; i++) {
        SkiParticle *p = &ps->pool[i];
        if (!p->active) continue;

        p->age += dt;
        if (p->age >= p->lifetime) {
            p->active = false;
            continue;
        }

        count++;
        p->rot_angle += p->rot_speed * dt;

        if (p->type == SKI_PARTICLE_SMOKE) {
            p->vel.x += activeWind.x * 0.45f * dt;
            p->vel.z += activeWind.z * 0.45f * dt;
            p->vel.y += 0.45f * dt;
            p->vel = Vector3Scale(p->vel, expf(-p->drag * dt));
            p->pos = Vector3Add(p->pos, Vector3Scale(p->vel, dt));
        } else if (p->type == SKI_PARTICLE_LEAF) {
            float wave = sinf(ps->time * 2.8f + p->phase);
            float sway = cosf(ps->time * 1.9f + p->phase * 1.7f);
            Vector3 drift = {
                p->vel.x + activeWind.x * 0.25f + sway * 0.65f,
                wave * 0.95f - 0.18f,
                p->vel.z + activeWind.z * 0.25f + wave * 0.55f
            };
            p->pos = Vector3Add(p->pos, Vector3Scale(drift, dt));
            if (p->pos.y < 0.22f) p->pos.y = 0.22f;
        } else if (p->type == SKI_PARTICLE_WIND_STREAK) {
            p->pos = Vector3Add(p->pos, Vector3Scale(p->vel, dt));
            p->pos.y += sinf(ps->time * 4.2f + p->phase) * 0.75f * dt;
        } else if (p->type == SKI_PARTICLE_DEBRIS) {
            p->vel.y -= p->gravity * dt;
            p->pos = Vector3Add(p->pos, Vector3Scale(p->vel, dt));
            float halfH = p->start_size * 0.5f;
            if (p->pos.y < halfH) {
                p->pos.y = halfH;
                if (fabsf(p->vel.y) > 1.8f) {
                    if (ps->audio && SKI_HANDLE_VALID(ps->sfx.debris_bounce)) {
                        SkiPlayOpts opt = SkiAudioDefaultPlayOpts();
                        opt.volume = Clamp(fabsf(p->vel.y) / 14.0f, 0.12f, 0.45f);
                        opt.pitch_jitter = 0.14f;
                        opt.max_dist = 24.0f;
                        SkiAudioPlay3D(ps->audio, ps->sfx.debris_bounce, p->pos, opt);
                    }
                }
                p->vel.y = -p->vel.y * 0.42f;
                p->vel.x *= 0.72f;
                p->vel.z *= 0.72f;
                p->rot_speed *= 0.65f;
            }
        } else if (p->type == SKI_PARTICLE_FIRE || p->type == SKI_PARTICLE_SPARK) {
            p->vel.y -= p->gravity * dt;
            if (p->drag > 0.0f) {
                p->vel = Vector3Scale(p->vel, expf(-p->drag * dt));
            }
            p->pos = Vector3Add(p->pos, Vector3Scale(p->vel, dt));
            if (p->type == SKI_PARTICLE_SPARK && p->pos.y < 0.03f) {
                p->pos.y = 0.03f;
                p->vel.y = -p->vel.y * 0.35f;
            }
        }
    }

    ps->active_count = count;
}

Camera3D SkiParticlesApplyCameraShake(const SkiParticleSystem *ps, Camera3D baseCam) {
    if (!ps || ps->camera_shake <= 0.001f) return baseCam;

    float mag = ps->camera_shake * ps->camera_shake * 0.42f;
    Vector3 jitter = {
        sinf(ps->time * 61.0f) * mag,
        cosf(ps->time * 73.0f) * mag,
        sinf(ps->time * 53.0f + 1.3f) * mag * 0.6f
    };

    baseCam.position = Vector3Add(baseCam.position, jitter);
    baseCam.target   = Vector3Add(baseCam.target, Vector3Scale(jitter, 0.55f));
    return baseCam;
}

void SkiParticlesDrawToon(const SkiParticleSystem *ps, const SkiShaderBundle *shaders) {
    if (!ps || ps->headless || !shaders || !shaders->loaded) return;

    SkiShadersSetMaterialFinish(shaders, 0.0f, 1.0f, 0.14f, 0);

    for (int i = 0; i < SKI_MAX_PARTICLES; i++) {
        const SkiParticle *p = &ps->pool[i];
        if (!p->active) continue;

        float t = Clamp(p->age / p->lifetime, 0.0f, 1.0f);

        if (p->type == SKI_PARTICLE_SMOKE) {
            float popIn = Clamp(t / 0.12f, 0.0f, 1.0f);
            float shrinkOut = (t > 0.68f) ? (1.0f - (t - 0.68f) / 0.32f) : 1.0f;
            float size = Lerp(p->start_size, p->end_size, sqrtf(t)) * popIn * shrinkOut;
            if (size <= 0.005f) continue;

            Color col = LerpColorRGBA(p->start_color, p->end_color, t);
            DrawModelEx(ps->toon_sphere, p->pos, p->rot_axis, p->rot_angle,
                        (Vector3){ size, size * 0.92f, size }, col);
        } else if (p->type == SKI_PARTICLE_DEBRIS) {
            float shrinkOut = (t > 0.78f) ? (1.0f - (t - 0.78f) / 0.22f) : 1.0f;
            float s = p->start_size * shrinkOut;
            if (s <= 0.005f) continue;

            DrawModelEx(ps->toon_cube, p->pos, p->rot_axis, p->rot_angle,
                        (Vector3){ s, s * 0.78f, s * 1.15f }, p->start_color);
        } else if (p->type == SKI_PARTICLE_LEAF) {
            float fadeIn  = Clamp(t / 0.10f, 0.0f, 1.0f);
            float fadeOut = (t > 0.85f) ? (1.0f - (t - 0.85f) / 0.15f) : 1.0f;
            float s = p->start_size * fadeIn * fadeOut;
            if (s <= 0.01f) continue;

            DrawModelEx(ps->toon_cube, p->pos, p->rot_axis, p->rot_angle,
                        (Vector3){ 0.26f * s, 0.02f * s, 0.13f * s }, p->start_color);
        }
    }
}

static void DrawShockwaveRing(Vector3 center, float radius, float thickness, Color color) {
    const int segments = 36;
    float innerR = fmaxf(0.05f, radius - thickness);

    rlDisableBackfaceCulling();
    rlBegin(RL_TRIANGLES);
        rlColor4ub(color.r, color.g, color.b, color.a);
        for (int i = 0; i < segments; i++) {
            float a0 = ((float)i / (float)segments) * 2.0f * PI;
            float a1 = ((float)(i + 1) / (float)segments) * 2.0f * PI;

            float c0 = cosf(a0), s0 = sinf(a0);
            float c1 = cosf(a1), s1 = sinf(a1);

            Vector3 i0 = { center.x + c0 * innerR, center.y, center.z + s0 * innerR };
            Vector3 o0 = { center.x + c0 * radius, center.y, center.z + s0 * radius };
            Vector3 i1 = { center.x + c1 * innerR, center.y, center.z + s1 * innerR };
            Vector3 o1 = { center.x + c1 * radius, center.y, center.z + s1 * radius };

            rlVertex3f(i0.x, i0.y, i0.z);
            rlVertex3f(o0.x, o0.y, o0.z);
            rlVertex3f(o1.x, o1.y, o1.z);

            rlVertex3f(i0.x, i0.y, i0.z);
            rlVertex3f(o1.x, o1.y, o1.z);
            rlVertex3f(i1.x, i1.y, i1.z);
        }
    rlEnd();
    rlEnableBackfaceCulling();
}

static void DrawMuzzleFlash3D(const SkiParticle *p, float t) {
    Vector3 fwd = SafeNormalize(p->dir, (Vector3){ 1.0f, 0.0f, 0.0f });
    Vector3 refUp = (fabsf(fwd.y) < 0.95f) ? (Vector3){ 0.0f, 1.0f, 0.0f } : (Vector3){ 1.0f, 0.0f, 0.0f };
    Vector3 right = SafeNormalize(Vector3CrossProduct(fwd, refUp), (Vector3){ 1.0f, 0.0f, 0.0f });
    Vector3 up    = Vector3CrossProduct(right, fwd);

    float envelope = (t < 0.25f) ? (t / 0.25f) : (1.0f - (t - 0.25f) / 0.75f);
    float s = Lerp(p->start_size, p->end_size, t) * fmaxf(envelope, 0.0f);
    if (s <= 0.01f) return;

    Color outerCol = LerpColorRGBA((Color){ 255, 206, 70, 240 }, p->end_color, t);
    Color coreCol  = (Color){ 255, 255, 232, 255 };

    DrawSphere(p->pos, 0.24f * s, coreCol);
    Vector3 jetTip = Vector3Add(p->pos, Vector3Scale(fwd, 1.35f * s));
    DrawCylinderEx(p->pos, jetTip, 0.24f * s, 0.0f, 8, outerCol);
    DrawCylinderEx(p->pos, Vector3Add(p->pos, Vector3Scale(fwd, 0.85f * s)), 0.14f * s, 0.0f, 6, coreCol);

    const int spikes = 5;
    for (int k = 0; k < spikes; k++) {
        float ang = p->phase + ((float)k / (float)spikes) * 2.0f * PI;
        Vector3 radial = Vector3Add(Vector3Scale(right, cosf(ang)), Vector3Scale(up, sinf(ang)));
        Vector3 spikeDir = SafeNormalize(Vector3Add(radial, Vector3Scale(fwd, 0.28f)), fwd);
        float len = ((k % 2 == 0) ? 0.92f : 0.62f) * s;

        Vector3 tip = Vector3Add(p->pos, Vector3Scale(spikeDir, len));
        DrawCylinderEx(p->pos, tip, 0.13f * s, 0.0f, 5, outerCol);
        DrawCylinderEx(p->pos, Vector3Add(p->pos, Vector3Scale(spikeDir, len * 0.55f)),
                       0.07f * s, 0.0f, 5, coreCol);
    }
}

void SkiParticlesDrawUnlit(const SkiParticleSystem *ps, const SkiEnv *env) {
    if (!ps || ps->headless) return;

    // 1. Opaque unlit fireball spheres
    for (int i = 0; i < SKI_MAX_PARTICLES; i++) {
        const SkiParticle *p = &ps->pool[i];
        if (!p->active || p->type != SKI_PARTICLE_FIRE) continue;

        float t = Clamp(p->age / p->lifetime, 0.0f, 1.0f);
        float shrink = (t > 0.55f) ? (1.0f - (t - 0.55f) / 0.45f) : 1.0f;
        float s = Lerp(p->start_size, p->end_size, sqrtf(t)) * shrink;
        if (s <= 0.01f) continue;

        Color col = LerpColorRGBA(p->start_color, p->end_color, t);
        DrawModel(ps->unlit_sphere, p->pos, s, col);
    }

    // 2. Translucent unlit VFX (shockwaves, muzzle flash, sparks, wind ribbons)
    rlDrawRenderBatchActive();
    rlDisableDepthMask();

    // Harmonize breeze ribbon tint with current environment sun/horizon colors
    Vector3 streakTint = { 1.0f, 1.0f, 1.0f };
    if (env) {
        streakTint = (Vector3){
            Clamp(Lerp(env->horizon_color.x, env->sun_color.x, 0.55f) + 0.18f, 0.35f, 1.0f),
            Clamp(Lerp(env->horizon_color.y, env->sun_color.y, 0.55f) + 0.18f, 0.35f, 1.0f),
            Clamp(Lerp(env->horizon_color.z, env->sun_color.z, 0.55f) + 0.18f, 0.35f, 1.0f)
        };
    }

    for (int i = 0; i < SKI_MAX_PARTICLES; i++) {
        const SkiParticle *p = &ps->pool[i];
        if (!p->active) continue;

        float t = Clamp(p->age / p->lifetime, 0.0f, 1.0f);

        if (p->type == SKI_PARTICLE_SHOCKWAVE) {
            float ease = 1.0f - powf(1.0f - t, 3.0f);
            float radius = Lerp(p->start_size, p->end_size, ease);
            float thickness = Lerp(0.45f, 0.08f, t);
            Color col = LerpColorRGBA(p->start_color, p->end_color, t);
            DrawShockwaveRing(p->pos, radius, thickness, col);
        } else if (p->type == SKI_PARTICLE_MUZZLE_FLASH) {
            DrawMuzzleFlash3D(p, t);
        } else if (p->type == SKI_PARTICLE_SPARK) {
            float radius = Lerp(p->start_size, p->end_size, t);
            Color col = LerpColorRGBA(p->start_color, p->end_color, t);
            Vector3 tail = Vector3Subtract(p->pos, Vector3Scale(p->vel, 0.032f));
            DrawCylinderEx(tail, p->pos, radius * 0.25f, radius, 5, col);
        } else if (p->type == SKI_PARTICLE_WIND_STREAK) {
            float alphaCurve = sinf(t * PI);
            Color col = {
                (unsigned char)(p->start_color.r * streakTint.x),
                (unsigned char)(p->start_color.g * streakTint.y),
                (unsigned char)(p->start_color.b * streakTint.z),
                (unsigned char)(p->start_color.a * alphaCurve)
            };
            if (col.a < 4) continue;

            const int segs = 5;
            float segLen = p->start_size / (float)segs;
            Vector3 pts[6];
            for (int s = 0; s <= segs; s++) {
                float u = (float)s / (float)segs;
                Vector3 base = Vector3Subtract(p->pos, Vector3Scale(p->dir, (float)s * segLen));
                base.y += sinf(ps->time * 5.0f + p->phase - u * 3.8f) * 0.18f;
                pts[s] = base;
            }
            for (int s = 0; s < segs; s++) {
                float w0 = sinf(((float)s / (float)segs) * PI) * p->end_size;
                float w1 = sinf(((float)(s + 1) / (float)segs) * PI) * p->end_size;
                DrawCylinderEx(pts[s], pts[s + 1], fmaxf(w0, 0.004f), fmaxf(w1, 0.004f), 4, col);
            }
        }
    }

    rlDrawRenderBatchActive();
    rlEnableDepthMask();
}

static unsigned int NextHash(unsigned int *state) {
    *state = (*state) * 1664525u + 1013904223u;
    return *state;
}

static float HashFloat(unsigned int *state, float minVal, float maxVal) {
    float u = (float)(NextHash(state) & 0x00FFFFFFu) / (float)0x01000000u;
    return minVal + u * (maxVal - minVal);
}

void SkiParticlesDrawSpeedLines2D(const SkiParticleSystem *ps, const SkiEnv *env,
                                  int screenWidth, int screenHeight) {
    if (!ps || ps->headless || ps->speed_lines_intensity <= 0.01f) return;

    float intensity = ps->speed_lines_intensity;
    float uiScale   = Clamp((float)screenHeight / 720.0f, 0.75f, 3.0f);
    float cx        = (float)screenWidth * 0.5f;
    float cy        = (float)screenHeight * 0.5f;
    float halfW     = cx;
    float halfH     = cy;
    float cornerR   = sqrtf(halfW * halfW + halfH * halfH) + 30.0f * uiScale;

    Color inkBase = (Color){ 24, 34, 62, 255 };
    if (env) {
        inkBase.r = FloatToByte(env->outline_color.x * 1.4f);
        inkBase.g = FloatToByte(env->outline_color.y * 1.4f);
        inkBase.b = FloatToByte(env->outline_color.z * 1.4f);
    }

    unsigned int rng = ps->speed_lines_seed;
    const int rayCount = 68;

    for (int i = 0; i < rayCount; i++) {
        float baseAngle = ((float)i / (float)rayCount) * 2.0f * PI;
        float angle = baseAngle + HashFloat(&rng, -0.032f, 0.032f);
        float dx = cosf(angle);
        float dy = sinf(angle);

        float ellipseEdge = 1.0f / sqrtf((dx * dx) / (halfW * halfW) + (dy * dy) / (halfH * halfH));
        float reach  = Lerp(0.96f, HashFloat(&rng, 0.58f, 0.80f), intensity);
        float innerR = ellipseEdge * reach;
        float outerR = cornerR;

        float gapCenter = Lerp(innerR, outerR, HashFloat(&rng, 0.28f, 0.52f));
        float gapHalf   = HashFloat(&rng, 10.0f, 26.0f) * uiScale;

        float thickness = HashFloat(&rng, 1.5f, 3.8f) * intensity * uiScale;
        unsigned char whiteAlpha = (unsigned char)(HashFloat(&rng, 145.0f, 235.0f) * intensity);
        unsigned char inkAlpha   = (unsigned char)(whiteAlpha * 0.42f);

        Color lineCol   = (Color){ 255, 255, 255, whiteAlpha };
        Color accentCol = (Color){ inkBase.r, inkBase.g, inkBase.b, inkAlpha };

        float s1Start = fminf(outerR, gapCenter + gapHalf);
        Vector2 p1A = { cx + dx * outerR,  cy + dy * outerR };
        Vector2 p1B = { cx + dx * s1Start, cy + dy * s1Start };
        DrawLineEx(p1A, p1B, thickness * 1.45f, (i % 4 == 0) ? accentCol : lineCol);

        float s2End = fmaxf(innerR, gapCenter - gapHalf);
        if (s2End > innerR + 8.0f * uiScale) {
            Vector2 p2A = { cx + dx * s2End,  cy + dy * s2End };
            Vector2 p2B = { cx + dx * innerR, cy + dy * innerR };
            DrawLineEx(p2A, p2B, thickness * 0.72f, lineCol);
        }
    }
}