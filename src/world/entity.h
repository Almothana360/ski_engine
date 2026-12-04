#ifndef SKI_ENTITY_H
#define SKI_ENTITY_H

#include "raylib.h"
#include "core/handles.h"
#include "render/shaders.h"
#include "render/env.h"
#include "render/assets.h"
#include <stdbool.h>
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif

#define SKI_MAX_ENTITIES 4096

typedef enum SkiEntityFlags {
    SKI_ENTITY_NONE         = 0u,
    SKI_ENTITY_VISIBLE      = 1u << 0,
    SKI_ENTITY_CAST_SHADOW  = 1u << 1,
    SKI_ENTITY_OUTLINE      = 1u << 2,
    SKI_ENTITY_PERSISTENT   = 1u << 3, // Survives scene transitions
    SKI_ENTITY_ANIM_PLAYING = 1u << 4,
    SKI_ENTITY_ANIM_LOOP    = 1u << 5
} SkiEntityFlags;

typedef struct SkiEntitySpawnDesc {
    SkiAssetId model_id;
    Vector3 position;
    Vector3 rotation;       // Euler angles in degrees (pitch X, yaw Y, roll Z)
    Vector3 scale;          // Defaults to (1, 1, 1) if all zero
    Color tint;             // Defaults to WHITE if alpha == 0 and rgb == 0
    float spec_strength;    // Negative uses default (0.24)
    float spec_shininess;   // <= 0 uses default (96.0)
    float rim_strength;     // Negative uses default (0.22)
    uint32_t flags;         // 0 uses default (VISIBLE | CAST_SHADOW | OUTLINE)
    uint32_t tag;           // Optional gameplay category tag (player, enemy, projectile, etc.)
} SkiEntitySpawnDesc;

typedef struct SkiEntity {
    bool occupied;
    bool pending_destroy;
    uint16_t generation;

    SkiAssetId model_id;
    SkiBodyId body_id;
    uint32_t flags;
    uint32_t tag;

    Vector3 position;
    Vector3 rotation;       // Euler degrees (pitch, yaw, roll)
    Vector3 prev_position;  // Snapshot before fixed physics tick (for 144 Hz interpolation)
    Vector3 prev_rotation;  // Snapshot before fixed physics tick
    Vector3 scale;
    Color tint;

    // Per-entity toon finish & combat VFX
    float spec_strength;
    float spec_shininess;
    float rim_strength;
    float emissive;         // 0.0 = standard toon, >0 = unshadowed glow boost
    float hit_flash;        // 0.0 - 1.0 post-lighting arcade flash
    Vector3 hit_flash_color;
    float wind_sway;        // 0.0 = rigid, >0 = vertex wind sway amplitude (trees/banners)

    // CPU animation playback state (for rigged .glb models)
    int anim_index;
    float anim_frame;
    float anim_fps;
} SkiEntity;

// Hook invoked when an entity is actually freed (lets Physics detach Jolt bodies cleanly)
typedef void (*SkiEntityDestroyCallback)(SkiEntityId id, SkiBodyId body_id, void *user_data);

typedef struct SkiEntityPool {
    bool headless;
    float render_alpha;            // Fixed-step interpolation factor [0..1]
    SkiEntity *slots;              // Heap-allocated [SKI_MAX_ENTITIES]
    uint16_t *free_stack;          // Heap-allocated O(1) free slot stack
    int free_top;

    SkiEntityId *destroy_queue;    // Heap-allocated deferred destruction queue
    int destroy_count;

    int active_count;
    int highest_used_slot;         // Bounds iteration when pool is sparsely populated

    Vector3 view_pos;              // Camera world position for outline distance culling
    float outline_max_dist;        // >0 culls entity outlines beyond this distance (0 = unlimited)

    SkiEntityDestroyCallback on_destroy;
    void *on_destroy_user;
} SkiEntityPool;

// Lifecycle
SkiEntityPool SkiEntitiesInit(bool headless);
void SkiEntitiesSetDestroyCallback(SkiEntityPool *pool, SkiEntityDestroyCallback cb, void *user_data);
void SkiEntitiesShutdown(SkiEntityPool *pool);

// Spawn & deferred destruction
SkiEntitySpawnDesc SkiEntityDefaultSpawnDesc(SkiAssetId model_id);
SkiEntityId SkiEntitiesSpawn(SkiEntityPool *pool, SkiEntitySpawnDesc desc);
bool SkiEntitiesDestroy(SkiEntityPool *pool, SkiEntityId id);
void SkiEntitiesFlushDestroy(SkiEntityPool *pool);
void SkiEntitiesClearScene(SkiEntityPool *pool); // Destroys all non-persistent entities immediately
void SkiEntitiesClearAll(SkiEntityPool *pool);

// Lookup & validation (returns false/NULL for stale or pending-destroy handles)
bool SkiEntitiesIsValid(const SkiEntityPool *pool, SkiEntityId id);
SkiEntity *SkiEntitiesGet(SkiEntityPool *pool, SkiEntityId id);
const SkiEntity *SkiEntitiesGetConst(const SkiEntityPool *pool, SkiEntityId id);

// Transform interpolation helpers (eliminates 60 Hz physics vs 144 Hz display stutter)
void SkiEntitiesSnapshotPrevTransforms(SkiEntityPool *pool);
Vector3 SkiEntitiesGetRenderPosition(const SkiEntityPool *pool, SkiEntityId id);
void SkiEntitiesSetViewPos(SkiEntityPool *pool, Vector3 view_pos);
void SkiEntitiesSetOutlineMaxDist(SkiEntityPool *pool, float max_dist);

// Convenience transform & appearance setters
bool SkiEntitiesSetPosition(SkiEntityPool *pool, SkiEntityId id, Vector3 pos);
bool SkiEntitiesSetRotation(SkiEntityPool *pool, SkiEntityId id, Vector3 eulerDeg);
bool SkiEntitiesSetScale(SkiEntityPool *pool, SkiEntityId id, Vector3 scale);
bool SkiEntitiesSetTint(SkiEntityPool *pool, SkiEntityId id, Color tint);
bool SkiEntitiesSetMaterialFinish(SkiEntityPool *pool, SkiEntityId id,
                                  float specStrength, float specShininess, float rimStrength);
bool SkiEntitiesSetEmissive(SkiEntityPool *pool, SkiEntityId id, float strength);
bool SkiEntitiesSetHitFlash(SkiEntityPool *pool, SkiEntityId id, float amount, Vector3 color);
bool SkiEntitiesSetWindSway(SkiEntityPool *pool, SkiEntityId id, float amount);
bool SkiEntitiesSetFlags(SkiEntityPool *pool, SkiEntityId id, uint32_t flags);
bool SkiEntitiesSetBody(SkiEntityPool *pool, SkiEntityId id, SkiBodyId body_id);
bool SkiEntitiesPlayAnimation(SkiEntityPool *pool, SkiEntityId id, int anim_index, bool loop, float fps);
bool SkiEntitiesPlayAnimationEx(SkiEntityPool *pool, SkiEntityId id, int anim_index,
                                bool loop, float fps, float start_frame);
bool SkiEntitiesStopAnimation(SkiEntityPool *pool, SkiEntityId id);

// World-space bounding box helper (for debug gizmos & quick checks)
BoundingBox SkiEntitiesGetWorldBounds(const SkiEntityPool *pool, const SkiAssetCache *assets, SkiEntityId id);

// Advances animation frames for active animated entities
void SkiEntitiesUpdateAnimations(SkiEntityPool *pool, const SkiAssetCache *assets, float dt);

// Unified render passes over all active entities (no-op in --headless mode)
void SkiEntitiesDrawShadowPass(const SkiEntityPool *pool, SkiAssetCache *assets,
                               const SkiShaderBundle *shaders);
void SkiEntitiesDrawToonPass(const SkiEntityPool *pool, SkiAssetCache *assets,
                             const SkiShaderBundle *shaders);
void SkiEntitiesDrawOutlinePass(const SkiEntityPool *pool, SkiAssetCache *assets,
                                const SkiShaderBundle *shaders, const SkiEnv *env);

#ifdef __cplusplus
}
#endif
#endif