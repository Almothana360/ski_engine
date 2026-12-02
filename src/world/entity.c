#include "world/entity.h"
#include "raymath.h"
#include "rlgl.h"
#include <math.h>
#include <string.h>

static SkiEntity *LookupRaw(SkiEntityPool *pool, SkiEntityId id) {
    if (!pool || !pool->slots || !SKI_HANDLE_VALID(id)) return NULL;
    uint16_t idx = SkiHandleIndex(id.raw);
    uint16_t gen = SkiHandleGen(id.raw);
    if (idx >= SKI_MAX_ENTITIES) return NULL;

    SkiEntity *e = &pool->slots[idx];
    if (!e->occupied || e->generation != gen) return NULL;
    return e;
}

static const SkiEntity *LookupRawConst(const SkiEntityPool *pool, SkiEntityId id) {
    if (!pool || !pool->slots || !SKI_HANDLE_VALID(id)) return NULL;
    uint16_t idx = SkiHandleIndex(id.raw);
    uint16_t gen = SkiHandleGen(id.raw);
    if (idx >= SKI_MAX_ENTITIES) return NULL;

    const SkiEntity *e = &pool->slots[idx];
    if (!e->occupied || e->generation != gen) return NULL;
    return e;
}

static void ComputeAxisAngle(Vector3 eulerDeg, Vector3 *outAxis, float *outAngleDeg) {
    if (fabsf(eulerDeg.x) < 1e-4f && fabsf(eulerDeg.y) < 1e-4f && fabsf(eulerDeg.z) < 1e-4f) {
        *outAxis     = (Vector3){ 0.0f, 1.0f, 0.0f };
        *outAngleDeg = 0.0f;
        return;
    }

    Quaternion q = QuaternionFromEuler(eulerDeg.x * DEG2RAD,
                                       eulerDeg.y * DEG2RAD,
                                       eulerDeg.z * DEG2RAD);
    Vector3 axis = { 0.0f, 1.0f, 0.0f };
    float angleRad = 0.0f;
    QuaternionToAxisAngle(q, &axis, &angleRad);

    if (Vector3LengthSqr(axis) < 1e-6f) {
        axis = (Vector3){ 0.0f, 1.0f, 0.0f };
        angleRad = 0.0f;
    }

    *outAxis     = axis;
    *outAngleDeg = angleRad * RAD2DEG;
}

static void ComputeInterpolatedTransform(const SkiEntityPool *pool, const SkiEntity *e,
                                         Vector3 *outPos, Vector3 *outAxis, float *outAngleDeg) {
    float alpha = (pool && SKI_HANDLE_VALID(e->body_id))
        ? Clamp(pool->render_alpha, 0.0f, 1.0f)
        : 1.0f;

    if (alpha >= 0.999f) {
        *outPos = e->position;
        ComputeAxisAngle(e->rotation, outAxis, outAngleDeg);
        return;
    }

    *outPos = Vector3Lerp(e->prev_position, e->position, alpha);

    if (Vector3DistanceSqr(e->prev_rotation, e->rotation) < 1e-5f) {
        ComputeAxisAngle(e->rotation, outAxis, outAngleDeg);
    } else {
        Quaternion qPrev = QuaternionFromEuler(e->prev_rotation.x * DEG2RAD,
                                               e->prev_rotation.y * DEG2RAD,
                                               e->prev_rotation.z * DEG2RAD);
        Quaternion qCurr = QuaternionFromEuler(e->rotation.x * DEG2RAD,
                                               e->rotation.y * DEG2RAD,
                                               e->rotation.z * DEG2RAD);
        Quaternion qInterp = QuaternionSlerp(qPrev, qCurr, alpha);
        Vector3 axis = { 0.0f, 1.0f, 0.0f };
        float angleRad = 0.0f;
        QuaternionToAxisAngle(qInterp, &axis, &angleRad);
        if (Vector3LengthSqr(axis) < 1e-6f) {
            axis = (Vector3){ 0.0f, 1.0f, 0.0f };
            angleRad = 0.0f;
        }
        *outAxis     = axis;
        *outAngleDeg = angleRad * RAD2DEG;
    }
}

static void ApplyEntityAnimationPose(const SkiEntity *e, SkiModelAsset *asset) {
    if (!asset || !asset->animations || asset->anim_count <= 0) return;
    if (e->anim_index < 0 || e->anim_index >= asset->anim_count) return;

    const ModelAnimation *anim = &asset->animations[e->anim_index];
    if (anim->frameCount <= 0) return;

    int frame = (int)e->anim_frame % anim->frameCount;
    if (frame < 0) frame += anim->frameCount;
    UpdateModelAnimation(asset->model, *anim, frame);
}

static void ReleaseSlotImmediate(SkiEntityPool *pool, uint16_t idx) {
    SkiEntity *e = &pool->slots[idx];
    if (!e->occupied) return;

    SkiEntityId id    = { SkiHandlePack(idx, e->generation) };
    SkiBodyId body_id = e->body_id;

    // Clear slot before invoking callback so re-entrant lookups see it as dead
    uint16_t next_gen = SkiHandleNextGen(e->generation);
    memset(e, 0, sizeof(*e));
    e->generation = next_gen;

    if (pool->free_top < SKI_MAX_ENTITIES) {
        pool->free_stack[pool->free_top++] = idx;
    }
    pool->active_count--;

    if ((int)idx == pool->highest_used_slot) {
        while (pool->highest_used_slot >= 0 && !pool->slots[pool->highest_used_slot].occupied) {
            pool->highest_used_slot--;
        }
    }

    if (pool->on_destroy) {
        pool->on_destroy(id, body_id, pool->on_destroy_user);
    }
}

SkiEntityPool SkiEntitiesInit(bool headless) {
    SkiEntityPool pool = { 0 };
    pool.headless          = headless;
    pool.render_alpha      = 1.0f;
    pool.slots             = (SkiEntity *)MemAlloc(SKI_MAX_ENTITIES * sizeof(SkiEntity));
    pool.free_stack        = (uint16_t *)MemAlloc(SKI_MAX_ENTITIES * sizeof(uint16_t));
    pool.destroy_queue     = (SkiEntityId *)MemAlloc(SKI_MAX_ENTITIES * sizeof(SkiEntityId));
    pool.highest_used_slot = -1;

    // Push indices in reverse order so initial allocations start cleanly from slot 0
    for (int i = 0; i < SKI_MAX_ENTITIES; i++) {
        pool.slots[i].generation = 1;
        pool.free_stack[i] = (uint16_t)(SKI_MAX_ENTITIES - 1 - i);
    }
    pool.free_top = SKI_MAX_ENTITIES;
    return pool;
}

void SkiEntitiesSetDestroyCallback(SkiEntityPool *pool, SkiEntityDestroyCallback cb, void *user_data) {
    if (!pool) return;
    pool->on_destroy      = cb;
    pool->on_destroy_user = user_data;
}

void SkiEntitiesShutdown(SkiEntityPool *pool) {
    if (!pool) return;
    SkiEntitiesClearAll(pool);

    if (pool->slots)         MemFree(pool->slots);
    if (pool->free_stack)    MemFree(pool->free_stack);
    if (pool->destroy_queue) MemFree(pool->destroy_queue);
    memset(pool, 0, sizeof(*pool));
}

SkiEntitySpawnDesc SkiEntityDefaultSpawnDesc(SkiAssetId model_id) {
    return (SkiEntitySpawnDesc){
        .model_id       = model_id,
        .position       = { 0.0f, 0.0f, 0.0f },
        .rotation       = { 0.0f, 0.0f, 0.0f },
        .scale          = { 1.0f, 1.0f, 1.0f },
        .tint           = WHITE,
        .spec_strength  = 0.24f,
        .spec_shininess = 96.0f,
        .rim_strength   = 0.22f,
        .flags          = SKI_ENTITY_VISIBLE | SKI_ENTITY_CAST_SHADOW | SKI_ENTITY_OUTLINE,
        .tag            = 0u
    };
}

SkiEntityId SkiEntitiesSpawn(SkiEntityPool *pool, SkiEntitySpawnDesc desc) {
    if (!pool || !pool->slots || pool->free_top <= 0) {
        TraceLog(LOG_WARNING, "SKI ENTITIES: Pool full (%d max)", SKI_MAX_ENTITIES);
        return SKI_INVALID_ENTITY;
    }

    uint16_t idx = pool->free_stack[--pool->free_top];
    SkiEntity *e = &pool->slots[idx];
    uint16_t gen = e->generation;

    memset(e, 0, sizeof(*e));
    e->occupied        = true;
    e->pending_destroy = false;
    e->generation      = gen;
    e->model_id        = desc.model_id;
    e->body_id         = SKI_INVALID_BODY;
    e->tag             = desc.tag;
    e->position        = desc.position;
    e->rotation        = desc.rotation;
    e->prev_position   = desc.position;
    e->prev_rotation   = desc.rotation;

    bool zeroScale = (fabsf(desc.scale.x) < 1e-6f &&
                      fabsf(desc.scale.y) < 1e-6f &&
                      fabsf(desc.scale.z) < 1e-6f);
    e->scale = zeroScale ? (Vector3){ 1.0f, 1.0f, 1.0f } : desc.scale;

    bool zeroTint = (desc.tint.r == 0 && desc.tint.g == 0 &&
                     desc.tint.b == 0 && desc.tint.a == 0);
    e->tint = zeroTint ? WHITE : desc.tint;

    e->spec_strength   = (desc.spec_strength < 0.0f)   ? 0.24f : desc.spec_strength;
    e->spec_shininess  = (desc.spec_shininess <= 0.0f) ? 96.0f : desc.spec_shininess;
    e->rim_strength    = (desc.rim_strength < 0.0f)    ? 0.22f : desc.rim_strength;
    e->emissive        = 0.0f;
    e->hit_flash       = 0.0f;
    e->hit_flash_color = (Vector3){ 1.0f, 1.0f, 1.0f };
    e->wind_sway       = 0.0f;
    e->flags           = (desc.flags == 0u)
        ? (SKI_ENTITY_VISIBLE | SKI_ENTITY_CAST_SHADOW | SKI_ENTITY_OUTLINE)
        : desc.flags;

    e->anim_index = -1;
    e->anim_frame = 0.0f;
    e->anim_fps   = 30.0f;

    pool->active_count++;
    if ((int)idx > pool->highest_used_slot) {
        pool->highest_used_slot = (int)idx;
    }

    return (SkiEntityId){ SkiHandlePack(idx, gen) };
}

bool SkiEntitiesDestroy(SkiEntityPool *pool, SkiEntityId id) {
    SkiEntity *e = LookupRaw(pool, id);
    if (!e || e->pending_destroy) return false;

    e->pending_destroy = true;
    if (pool->destroy_count < SKI_MAX_ENTITIES) {
        pool->destroy_queue[pool->destroy_count++] = id;
    }
    return true;
}

void SkiEntitiesFlushDestroy(SkiEntityPool *pool) {
    if (!pool || !pool->slots || pool->destroy_count <= 0) return;

    for (int i = 0; i < pool->destroy_count; i++) {
        SkiEntityId id = pool->destroy_queue[i];
        SkiEntity *e = LookupRaw(pool, id);
        if (e && e->pending_destroy) {
            ReleaseSlotImmediate(pool, SkiHandleIndex(id.raw));
        }
    }
    pool->destroy_count = 0;
}

void SkiEntitiesClearScene(SkiEntityPool *pool) {
    if (!pool || !pool->slots) return;
    SkiEntitiesFlushDestroy(pool);

    for (int i = 0; i <= pool->highest_used_slot; i++) {
        if (pool->slots[i].occupied && !(pool->slots[i].flags & SKI_ENTITY_PERSISTENT)) {
            ReleaseSlotImmediate(pool, (uint16_t)i);
        }
    }
    pool->destroy_count = 0;
}

void SkiEntitiesClearAll(SkiEntityPool *pool) {
    if (!pool || !pool->slots) return;

    for (int i = 0; i <= pool->highest_used_slot; i++) {
        if (pool->slots[i].occupied) {
            ReleaseSlotImmediate(pool, (uint16_t)i);
        }
    }
    pool->destroy_count = 0;
}

bool SkiEntitiesIsValid(const SkiEntityPool *pool, SkiEntityId id) {
    const SkiEntity *e = LookupRawConst(pool, id);
    return (e != NULL && !e->pending_destroy);
}

SkiEntity *SkiEntitiesGet(SkiEntityPool *pool, SkiEntityId id) {
    SkiEntity *e = LookupRaw(pool, id);
    return (e && !e->pending_destroy) ? e : NULL;
}

const SkiEntity *SkiEntitiesGetConst(const SkiEntityPool *pool, SkiEntityId id) {
    const SkiEntity *e = LookupRawConst(pool, id);
    return (e && !e->pending_destroy) ? e : NULL;
}

void SkiEntitiesSnapshotPrevTransforms(SkiEntityPool *pool) {
    if (!pool || !pool->slots) return;
    for (int i = 0; i <= pool->highest_used_slot; i++) {
        SkiEntity *e = &pool->slots[i];
        if (!e->occupied || e->pending_destroy) continue;
        e->prev_position = e->position;
        e->prev_rotation = e->rotation;
    }
}

Vector3 SkiEntitiesGetRenderPosition(const SkiEntityPool *pool, SkiEntityId id) {
    const SkiEntity *e = SkiEntitiesGetConst(pool, id);
    if (!e) return (Vector3){ 0.0f, 0.0f, 0.0f };
    if (!SKI_HANDLE_VALID(e->body_id) || pool->render_alpha >= 0.999f) {
        return e->position;
    }
    return Vector3Lerp(e->prev_position, e->position, Clamp(pool->render_alpha, 0.0f, 1.0f));
}

bool SkiEntitiesSetPosition(SkiEntityPool *pool, SkiEntityId id, Vector3 pos) {
    SkiEntity *e = SkiEntitiesGet(pool, id);
    if (!e) return false;
    e->position      = pos;
    e->prev_position = pos;
    return true;
}

bool SkiEntitiesSetRotation(SkiEntityPool *pool, SkiEntityId id, Vector3 eulerDeg) {
    SkiEntity *e = SkiEntitiesGet(pool, id);
    if (!e) return false;
    e->rotation      = eulerDeg;
    e->prev_rotation = eulerDeg;
    return true;
}

bool SkiEntitiesSetScale(SkiEntityPool *pool, SkiEntityId id, Vector3 scale) {
    SkiEntity *e = SkiEntitiesGet(pool, id);
    if (!e) return false;
    e->scale = scale;
    return true;
}

bool SkiEntitiesSetTint(SkiEntityPool *pool, SkiEntityId id, Color tint) {
    SkiEntity *e = SkiEntitiesGet(pool, id);
    if (!e) return false;
    e->tint = tint;
    return true;
}

bool SkiEntitiesSetMaterialFinish(SkiEntityPool *pool, SkiEntityId id,
                                  float specStrength, float specShininess, float rimStrength) {
    SkiEntity *e = SkiEntitiesGet(pool, id);
    if (!e) return false;
    e->spec_strength  = fmaxf(0.0f, specStrength);
    e->spec_shininess = fmaxf(1.0f, specShininess);
    e->rim_strength   = fmaxf(0.0f, rimStrength);
    return true;
}

bool SkiEntitiesSetEmissive(SkiEntityPool *pool, SkiEntityId id, float strength) {
    SkiEntity *e = SkiEntitiesGet(pool, id);
    if (!e) return false;
    e->emissive = Clamp(strength, 0.0f, 4.0f);
    return true;
}

bool SkiEntitiesSetHitFlash(SkiEntityPool *pool, SkiEntityId id, float amount, Vector3 color) {
    SkiEntity *e = SkiEntitiesGet(pool, id);
    if (!e) return false;
    e->hit_flash       = Clamp(amount, 0.0f, 1.0f);
    e->hit_flash_color = color;
    return true;
}

bool SkiEntitiesSetWindSway(SkiEntityPool *pool, SkiEntityId id, float amount) {
    SkiEntity *e = SkiEntitiesGet(pool, id);
    if (!e) return false;
    e->wind_sway = Clamp(amount, 0.0f, 2.0f);
    return true;
}

bool SkiEntitiesSetFlags(SkiEntityPool *pool, SkiEntityId id, uint32_t flags) {
    SkiEntity *e = SkiEntitiesGet(pool, id);
    if (!e) return false;
    e->flags = flags;
    return true;
}

bool SkiEntitiesSetBody(SkiEntityPool *pool, SkiEntityId id, SkiBodyId body_id) {
    SkiEntity *e = SkiEntitiesGet(pool, id);
    if (!e) return false;
    e->body_id = body_id;
    return true;
}

bool SkiEntitiesPlayAnimationEx(SkiEntityPool *pool, SkiEntityId id, int anim_index,
                                bool loop, float fps, float start_frame) {
    SkiEntity *e = SkiEntitiesGet(pool, id);
    if (!e || anim_index < 0) return false;

    if (start_frame >= 0.0f) {
        e->anim_index = anim_index;
        e->anim_frame = start_frame;
    } else if (e->anim_index != anim_index) {
        e->anim_index = anim_index;
        e->anim_frame = 0.0f;
    }
    e->anim_fps = (fps > 0.1f) ? fps : 30.0f;
    e->flags |= SKI_ENTITY_ANIM_PLAYING;
    if (loop) e->flags |= SKI_ENTITY_ANIM_LOOP;
    else      e->flags &= ~SKI_ENTITY_ANIM_LOOP;
    return true;
}

bool SkiEntitiesPlayAnimation(SkiEntityPool *pool, SkiEntityId id, int anim_index, bool loop, float fps) {
    return SkiEntitiesPlayAnimationEx(pool, id, anim_index, loop, fps, -1.0f);
}

bool SkiEntitiesStopAnimation(SkiEntityPool *pool, SkiEntityId id) {
    SkiEntity *e = SkiEntitiesGet(pool, id);
    if (!e) return false;
    e->flags &= ~SKI_ENTITY_ANIM_PLAYING;
    return true;
}

BoundingBox SkiEntitiesGetWorldBounds(const SkiEntityPool *pool, const SkiAssetCache *assets, SkiEntityId id) {
    BoundingBox box = { 0 };
    const SkiEntity *e = SkiEntitiesGetConst(pool, id);
    if (!e) return box;

    BoundingBox local = { { -0.5f, -0.5f, -0.5f }, { 0.5f, 0.5f, 0.5f } };
    if (assets) {
        const SkiModelAsset *m = SkiAssetsGetModelConst(assets, e->model_id);
        if (m) local = m->local_bounds;
    }

    Vector3 s = { fabsf(e->scale.x), fabsf(e->scale.y), fabsf(e->scale.z) };
    box.min = (Vector3){
        e->position.x + local.min.x * s.x,
        e->position.y + local.min.y * s.y,
        e->position.z + local.min.z * s.z
    };
    box.max = (Vector3){
        e->position.x + local.max.x * s.x,
        e->position.y + local.max.y * s.y,
        e->position.z + local.max.z * s.z
    };
    return box;
}

void SkiEntitiesUpdateAnimations(SkiEntityPool *pool, const SkiAssetCache *assets, float dt) {
    if (!pool || !pool->slots || !assets || dt <= 0.0f) return;

    for (int i = 0; i <= pool->highest_used_slot; i++) {
        SkiEntity *e = &pool->slots[i];
        if (!e->occupied || e->pending_destroy) continue;
        if (!(e->flags & SKI_ENTITY_ANIM_PLAYING) || e->anim_index < 0) continue;

        const SkiModelAsset *asset = SkiAssetsGetModelConst(assets, e->model_id);
        if (!asset || !asset->animations || e->anim_index >= asset->anim_count) continue;

        int frameCount = asset->animations[e->anim_index].frameCount;
        if (frameCount <= 1) continue;

        e->anim_frame += dt * e->anim_fps;
        if (e->flags & SKI_ENTITY_ANIM_LOOP) {
            e->anim_frame = fmodf(e->anim_frame, (float)frameCount);
        } else if (e->anim_frame >= (float)(frameCount - 1)) {
            e->anim_frame = (float)(frameCount - 1);
            e->flags &= ~SKI_ENTITY_ANIM_PLAYING;
        }
    }
}

void SkiEntitiesDrawShadowPass(const SkiEntityPool *pool, SkiAssetCache *assets,
                               const SkiShaderBundle *shaders) {
    if (!pool || pool->headless || !pool->slots || !assets || !shaders || !shaders->loaded) return;

    for (int i = 0; i <= pool->highest_used_slot; i++) {
        const SkiEntity *e = &pool->slots[i];
        if (!e->occupied || e->pending_destroy) continue;
        if (!(e->flags & SKI_ENTITY_VISIBLE) || !(e->flags & SKI_ENTITY_CAST_SHADOW)) continue;

        SkiModelAsset *asset = SkiAssetsGetModel(assets, e->model_id);
        if (!asset || asset->model.meshCount <= 0) continue;

        ApplyEntityAnimationPose(e, asset);

        for (int m = 0; m < asset->model.materialCount; m++) {
            asset->model.materials[m].shader = shaders->shadowDepth;
        }

        Vector3 drawPos, axis;
        float angleDeg;
        ComputeInterpolatedTransform(pool, e, &drawPos, &axis, &angleDeg);
        DrawModelEx(asset->model, drawPos, axis, angleDeg, e->scale, WHITE);
    }
}

void SkiEntitiesDrawToonPass(const SkiEntityPool *pool, SkiAssetCache *assets,
                             const SkiShaderBundle *shaders) {
    if (!pool || pool->headless || !pool->slots || !assets || !shaders || !shaders->loaded) return;

    float lastSpec  = -1.0f;
    float lastShin  = -1.0f;
    float lastRim   = -1.0f;
    float lastEmis  = -1.0f;
    float lastFlash = -1.0f;
    float lastSway  = -1.0f;
    Vector3 lastFlashCol = { -1.0f, -1.0f, -1.0f };

    for (int i = 0; i <= pool->highest_used_slot; i++) {
        const SkiEntity *e = &pool->slots[i];
        if (!e->occupied || e->pending_destroy) continue;
        if (!(e->flags & SKI_ENTITY_VISIBLE)) continue;

        SkiModelAsset *asset = SkiAssetsGetModel(assets, e->model_id);
        if (!asset || asset->model.meshCount <= 0) continue;

        ApplyEntityAnimationPose(e, asset);

        for (int m = 0; m < asset->model.materialCount; m++) {
            asset->model.materials[m].shader = shaders->toon;
        }

        if (fabsf(e->spec_strength - lastSpec) > 1e-4f ||
            fabsf(e->spec_shininess - lastShin) > 1e-4f ||
            fabsf(e->rim_strength - lastRim) > 1e-4f) {
            SkiShadersSetMaterialFinish(shaders, e->spec_strength, e->spec_shininess, e->rim_strength, 0);
            lastSpec = e->spec_strength;
            lastShin = e->spec_shininess;
            lastRim  = e->rim_strength;
        }

        if (fabsf(e->emissive - lastEmis) > 1e-4f ||
            fabsf(e->hit_flash - lastFlash) > 1e-4f ||
            Vector3DistanceSqr(e->hit_flash_color, lastFlashCol) > 1e-5f) {
            SkiShadersSetEntityFx(shaders, e->emissive, e->hit_flash, e->hit_flash_color);
            lastEmis     = e->emissive;
            lastFlash    = e->hit_flash;
            lastFlashCol = e->hit_flash_color;
        }

        if (fabsf(e->wind_sway - lastSway) > 1e-4f) {
            SkiShadersSetWindSway(shaders, e->wind_sway);
            lastSway = e->wind_sway;
        }

        Vector3 drawPos, axis;
        float angleDeg;
        ComputeInterpolatedTransform(pool, e, &drawPos, &axis, &angleDeg);
        DrawModelEx(asset->model, drawPos, axis, angleDeg, e->scale, e->tint);
    }

    // Reset per-entity FX so subsequent toon particle draws stay unaffected
    SkiShadersSetEntityFx(shaders, 0.0f, 0.0f, (Vector3){ 1.0f, 1.0f, 1.0f });
    SkiShadersSetWindSway(shaders, 0.0f);
}

void SkiEntitiesDrawOutlinePass(const SkiEntityPool *pool, SkiAssetCache *assets,
                                const SkiShaderBundle *shaders, const SkiEnv *env) {
    if (!pool || pool->headless || !pool->slots || !assets || !shaders || !shaders->loaded) return;
    if (env && !env->outlines_enabled) return;

    bool batchStarted = false;
    float lastOutSway = -1.0f;

    for (int i = 0; i <= pool->highest_used_slot; i++) {
        const SkiEntity *e = &pool->slots[i];
        if (!e->occupied || e->pending_destroy) continue;
        if (!(e->flags & SKI_ENTITY_VISIBLE) || !(e->flags & SKI_ENTITY_OUTLINE)) continue;

        SkiModelAsset *asset = SkiAssetsGetModel(assets, e->model_id);
        if (!asset || !asset->has_outline) continue;

        bool useAnimatedModel = (asset->animations != NULL && asset->anim_count > 0 && e->anim_index >= 0);
        if (!useAnimatedModel && asset->outline_model.meshCount <= 0) continue;

        if (!batchStarted) {
            rlDrawRenderBatchActive();
            rlSetCullFace(RL_CULL_FACE_FRONT);
            batchStarted = true;
        }

        if (fabsf(e->wind_sway - lastOutSway) > 1e-4f) {
            SkiShadersSetWindSway(shaders, e->wind_sway);
            lastOutSway = e->wind_sway;
        }

        Vector3 drawPos, axis;
        float angleDeg;
        ComputeInterpolatedTransform(pool, e, &drawPos, &axis, &angleDeg);

        if (useAnimatedModel) {
            // Draw the CPU-skinned pose so outlines track moving limbs instead of rest T-pose
            ApplyEntityAnimationPose(e, asset);
            for (int m = 0; m < asset->model.materialCount; m++) {
                asset->model.materials[m].shader = shaders->outline;
            }
            DrawModelEx(asset->model, drawPos, axis, angleDeg, e->scale, e->tint);
            for (int m = 0; m < asset->model.materialCount; m++) {
                asset->model.materials[m].shader = shaders->toon;
            }
        } else {
            asset->outline_model.materials[0].shader = shaders->outline;
            DrawModelEx(asset->outline_model, drawPos, axis, angleDeg, e->scale, e->tint);
        }
    }

    if (batchStarted) {
        rlDrawRenderBatchActive();
        rlSetCullFace(RL_CULL_FACE_BACK);
        SkiShadersSetWindSway(shaders, 0.0f);
    }
}